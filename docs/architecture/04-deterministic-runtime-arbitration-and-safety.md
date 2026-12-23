# 04 — Deterministic Runtime, Intent Arbitration, and Safety

## 1. Purpose

The normative runtime contract: every actuator command is explainable from one timestamped input
snapshot, one deterministic arbitration decision and one independent safety check. Intent chooses what
the robot wants, state says what is known and how current it is, safety decides what output is legal.
Winning arbitration does not make a request safe.

### Non-negotiable invariants

1. Each control cycle has one immutable snapshot of inputs.
2. Only the commit stage writes an actuator; no command, `periodic()`, callback or vision thread writes
   hardware.
3. Every actuator gets at most one committed request per cycle, with an owner, cycle ID and safety
   provenance.
4. Safety and physical limits run after arbitration, immediately before commit.
5. Missing data is `UNKNOWN`/invalid, never a plausible zero, `EMPTY`, `FULL` or last-known-good value.
6. Decision logic reads logged time and logged inputs; thread scheduling, map order and wall clock time
   cannot change a decision.
7. Behaviour that must survive a main-loop or JVM failure relies on a device-side mechanism, not
   in-process code.

## 2. Rate and execution model

- Motor servo loops stay on the motor controller; the robot sends references and limits.
- One deterministic robot control loop at a fixed 20 ms period. 10 ms only after measured loop jitter on
  this robot justifies it.
- Physics simulation uses fixed 1–4 ms substeps per cycle, never wall-clock steps.
- The loop is soft real-time Java: bound every blocking call (CAN refresh timeouts, no network calls)
  and put survival behaviour in device limits and safe responses, not in timing assumptions.

## 3. The per-cycle data contract

```text
1. Acquire
   capture the clock and inputs: environment, OI, motor signals, vision frames
   validate timestamps and freshness, update pose and mechanism estimates, freeze the inputs
2. Decide
   evaluate faults and power from frozen inputs; run commands; they submit intent candidates only
   resolve one owner per resource
3. Constrain
   turn granted intents into proposed actuator requests; apply limits, interlocks, coupled-motion
   constraints and fault responses
4. Commit
   validate value, unit, owner, resource and cycle ID; issue one request per actuator; log the trace
```

Four stages are the whole pipeline: inputs frozen once, one owner per resource, constraints after
intent, one commit point. A service may split a stage internally but never adds a second pipeline or
another path to the hardware.

### Scheduler integration

`CommandScheduler.run()` belongs inside `Decide`; it is not a second pipeline around subsystem output
writes. Subsystem `periodic()` is presentation or compatibility glue and never controls an actuator.
Default commands submit intent like any other command, and a path-following command submits a
trajectory intent that the path controller evaluates in `Constrain` from the same frozen inputs.

### Same-cycle semantics

- All commands in cycle `N` see the same frozen inputs and safety state. All candidates for cycle `N`
  are collected before ownership is decided, and intents first act in cycle `N`.
- A vision frame drained in cycle `N` may change pose in cycle `N`, never an earlier decision.
- A request is **issued, not acknowledged**: vendor setpoint APIs are cache writes with no per-request
  accept signal. Log the issued request, and treat missing refreshed feedback as a link fault (§7), not
  a rejected write.
- Requests that must move together (coupled geometry) are issued together or not at all, and the trace
  records what was issued. An event marker's request competes like any other candidate; scheduler order
  is not priority.

## 4. Inputs, time, and freshness

### 4.1 Observation envelope

Every control-relevant value carries a value, a source timestamp, a validity and a source. `Validity` is
`VALID`, `STALE`, `DISCONNECTED`, `INVALID`, `NOT_PRESENT` or `UNKNOWN`; a value without timestamp and
validity is `UNKNOWN` and unusable. One envelope may cover a group of signals refreshed together.

- For a measured value, the timestamp is when the source observed it, so age is measurement staleness.
- For a device-held value (motor position, velocity, current, temperature) it is when the robot last
  refreshed it, so age is link liveness. `connected == true` alone is not usable data.
- The producer reports only what it can know. `STALE` is decided by the **consumer** from its own limit;
  a producer that hard-codes a timeout recreates the global timeout this section exists to prevent.

```text
age = decisionTimestamp - sourceTimestamp
fresh = validity == VALID && age <= consumerMaxAge
```

Freshness belongs to the consumer, and three classes cover every case:

| Consumer | Freshness |
| --- | --- |
| Closed-loop control, release, or any motion the value permits | explicit `consumerMaxAge` in the mechanism config, sized to what it gates |
| Edge event behind a debounce, or a presence/piece check | the configured sensor-class default |
| Logging, dashboard, presentation | age reported, never used to permit or refuse an action |

### 4.2 Time domains

- Decisions and durations use the logged, replay-aware robot clock, never `Timer` or a wall clock.
- Convert camera/FPGA time to robot time exactly once, at the estimator sink, keeping measured latency
  compensation separate from timestamp conversion.
- Reject impossible future timestamps and stale frames, logging the reason.
- Drain asynchronous inputs in deterministic order and preserve every control-relevant frame. On queue
  overflow raise a fault and drop optional debug frames, never a safety input.

### 4.3 Frozen cycle inputs

The cycle input record is narrow and immutable for the cycle: cycle ID and timestamps, logged
environment and controller state, drive state (pose, speed, validity, estimator integrity), mechanism
states by name (position, velocity, current, validity, limiting reason), power and connection health.
It does not contain the safety verdict — safety is computed after the inputs are frozen and passed
explicitly to the stages that need it — nor anything a consumer does not read. Services take the narrow
view they use.

## 5. Intent arbitration

### 5.1 Resources and one owner

One authority, one owner. A `Resource` is a controllable authority — `DRIVE_TRANSLATION`,
`DRIVE_ROTATION`, `INTAKE`, `FEED`, `SHOOTER`, `CLIMB` — not a hardware object.

1. WPILib requirements remain fine for commands that write no runtime actuator (presentation, dashboard,
   pure game state).
2. Anything a runtime participant writes, or authority WPILib requirements cannot isolate (translation
   versus rotation, a feeder shared by two mechanisms), is a `Resource` the command declares and the
   arbiter grants. No `requires()`-based cancellation among runtime commands.
3. A command on a `Resource`-governed authority is owned through the arbiter only and never also calls
   `addRequirements()` on that mechanism: running both makes ownership stateful and time-ordered when
   it must be a per-cycle function of priority.

Normal behaviour submits a candidate each cycle: `ownerId`, `resources`, `payload` (the intent, e.g.
"score this solution" or "hold intake deployed", never a vendor output), and `priority`. A candidate
naming several resources is granted all of them or none. There is no registration or standing
incumbency: a candidate is its `ownerId`, and the only state carried between cycles is the §5.3
tie-break.

### 5.2 Ownership and releases

- Ownership is recomputed every cycle. An ended, interrupted or disabled command simply stops
  submitting; no release call is needed, and the next cycle re-arbitrates.
- **Cleanup never writes state.** `finallyDo`, `onEnd`, an interrupt or a mode hook only stops
  submitting; it never sets a wanted state, writes a mechanism or installs a default position.
- The commit path verifies owner, resource and cycle ID once (`CommitGate`), so a displaced or stale
  command cannot write an output.
- A resource with no candidate gets the mechanism's configured fallback (idle or safe response), issued
  under the runtime's fallback owner through the same commit check.
- Disable clears all ordinary ownership in one transaction; device safe responses still execute.

### 5.3 Conflicts and fallback

Per resource, per cycle:

1. Reject malformed candidates and log why.
2. One owner, one bid: the same owner submitting twice is one candidate at its highest priority; two
   payloads at the same priority from one owner is a configuration error.
3. Highest declared priority wins.
4. A tie at the top goes to the previous cycle's owner (incumbent). The tie-break never grants without a
   live candidate, never survives a cycle of no submission, and is always logged.
5. A tie between two non-incumbents is a configuration error: neither is granted, the resource falls
   back, both owner IDs are logged. Fix it with a real priority, not with scheduler order.
6. Fallback goes only to resources nothing claimed.

### 5.4 Priority policy

Priority is short, published mode policy in configuration, not an enum:

| Tier | Examples | Rule |
| --- | --- | --- |
| Manual protective override | operator mechanism stop, explicit eject or manual recovery | highest ordinary intent, deliberately bounded and logged |
| Primary mode action | held driver score/intake, active auto phase | mode policy decides driver versus auto |
| Driver assistance and preparation | heading, alignment, speed shaping, spin-up, stow | owns only granted resources, never overtakes a primary action |
| Fallback | no candidate | safe game-level idle, still subject to safety |

Safety is not a row: it is not an intent and always constrains the winner (§6). A jam clear or retry is
either a bounded step inside the phase that already owns the resource or an operator command at the
manual-override tier.

## 6. Safety and physical constraint resolution

### 6.1 Independent safety

Safety consumes frozen inputs and the proposed request and depends on no command, coordinator or
arbiter. It may **modify, defer or reject** a request and always logs the original request, the final
request, the limiting constraint and the fault or interlock ID — a silent clamp is not enough. It
evaluates, in order:

1. Request validity: finite values, correct units and range, current cycle, valid owner.
2. Hard constraints: soft limits, direction interlocks, forbidden combinations.
3. Feedback validity: whether the requested closed-loop or hold action is legal with current sensors.
4. Coupled geometry: configured interlock pairs and transition rules.
5. Envelope: speed, acceleration, current, voltage, traction and thermal limits.
6. Fault-specific degradation (§7.2).

### 6.2 Mechanism-specific safe responses

`stop()` is not a safety specification. Each mechanism declares one of four responses:

| Response | Meaning | Caution |
| --- | --- | --- |
| `COAST_NO_TORQUE` | zero output, coast neutral | can fall or back-drive |
| `BRAKE_NO_TORQUE` | zero output, brake neutral | dynamic braking may oppose motion; verify the controller |
| `ACTIVE_HOLD` | closed-loop hold at a validated reference | illegal with stale or invalid feedback; mind gravity and current |
| `NO_OUTPUT` | no request to an absent or non-physical mechanism | never a way to silence a real actuator |

A decelerating stop or retreat to a safe region needs valid feedback and a collision-free path; a
mechanism that must stop under load uses `ACTIVE_HOLD` while feedback is valid and its feedback-loss
response otherwise. Reduced speed, current or travel is a §7.2 limit-table entry, not a response.
Disabled and test behaviour is mechanism-specific: a relaxed interlock needs explicit test
configuration, a visible alert and exclusion from competition builds.

### 6.3 Layered enforcement

IO and device: soft limits, current limits, neutral mode, limit switches. Runtime safety:
cross-mechanism and data-validity decisions a device cannot make. Motion planner: feasible references,
so safety projection is the exception; planner and safety use the same validated geometry and
configuration. Game layer: avoid impossible tasks and expose manual recovery.

## 7. Fault and capability management

### 7.1 Faults

A fault is a short data-driven policy, not a framework. Each actionable fault declares its ID and scope,
affected capabilities, detection condition and debounce, the mechanism's configured safe response,
which intents are blocked, latching and reset authority, and the driver message. Reset needs the
configured clear condition plus explicit acknowledgement where required; disable and re-enable does not
clear a latched fault. Retry limits and time budgets belong to the behaviour that retries
([05 §8.2](05-performance-controls-and-autonomy.md#82-time-and-recovery-budgets)). A code restart
discards fault state and rebuilds from configuration and observed hardware.

### 7.2 Degraded operation is a limit table

What matters is what is still legal, so one table in validated configuration maps a condition to the
reduced operation it permits:

| Condition | Permitted operation |
| --- | --- |
| One vision source disagrees | reject its observations, keep fusing the rest, disable precision assists if pose integrity is insufficient |
| Arm encoder stale while moving | invalidate feedback, stop new references, apply the feedback-loss response, block scoring until revalidated |
| Piece sensor missing | no presence inference; auto-feed prohibited; an explicitly timed operator mode may remain |
| Camera lost | mark the source invalid next cycle, never fuse stale poses, require fresh stable frames before trusting it |
| Brownout or high current | per-motor limits remain the defence; cap optional loads in configuration so steering and controlled stop stay available; raise a driver-visible fault |
| Main-loop overrun | keep acquisition, arbitration, safety and commit; shed optional debug work; raise an overrun fault |

Exact thresholds, and whether a manual degraded mode is legal, are configuration with tests.

### 7.3 Power reserves

Power is shared, not continuously allocated. Apply in order and stop when brownouts stop:

1. Per-motor configured current and voltage limits plus the mechanism's stall and thermal limits.
2. Optional loads capped at build time, so steering and controlled-stop authority are always available.

A fixed-priority shed list or a continuous current/torque allocator is not part of this architecture:
its draw model goes wrong when gearing changes, and it buys little over per-motor limits and reserves.

## 8. Lifecycle and failure containment

- **Construction:** validate configuration and resource declarations before enabling outputs; do not
  move or zero a mechanism because objects were constructed.
- **Disabled:** keep acquisition, estimation and logging; clear ordinary ownership; commit the configured
  disabled responses.
- **Auto/teleop entry:** fresh arbitration, clear stale integrators and path overrides, seed only through
  a coordinated estimator reset, require new intents.
- **Command interruption:** stop submitting, cancel owned planning state, never touch another
  behaviour's wanted state.
- **Code restart:** rebuild from configuration and observed hardware; no fault state persists.
- **Estimator reset:** atomic, logged, timestamped, coordinated across pose consumers; one vision source
  cannot reset global pose alone.
- **Exceptions:** catch at a defined runtime boundary, drop the failed owner's intent, enter its fault
  response, log, and keep the rest alive. A failure never skips safety or commit.

### 8.1 Liveness and containment

The runtime logs a heartbeat after a successful acquire and commit, but an in-process monitor is
diagnostic, not containment. Containment is device-side — controller watchdogs, neutral mode and
hardware limits — and its firmware semantics must be verified, because a stale closed-loop request is
not safe just because the Java loop stopped. A heartbeat means a completed cycle, never a live helper
thread, and no background thread may refresh a device watchdog.

### 8.2 Readiness report

The readiness report is derived from validated configuration and current safety and capability state. It
never writes actuators, never suppresses a safe response, and no construction-time check may move a
mechanism. Content and evidence are in
[07 §2.2](07-pragmatic-autonomy-and-match-operations.md#22-readiness-report-not-a-separate-gate).

## 9. Required decision trace and acceptance gates

Write stable keys and let the log hold the history:

```text
Runtime/{stage durations, overrun, queueDepth, drops}
Snapshot/<source>/{timestamp, age, validity} and freshness failures
Intent/{grants, denials, conflicts, reasons}          when the grant set or a denial changes
Safety/<fault>/{state, capability, interlock, originalRequest, finalRequest, limitingConstraint}
Control/<mechanism>/{reference, proposedRequest, finalRequest, issuedRequest, cycleId, observedApplied}
Estimator/<source>/{delivered, rejected, reasons, resets}
Power/{voltage, totalCurrent}
```

`issuedRequest` is what commit issued; `observedApplied` is the readback a later snapshot saw, stamped
with its cycle — separate keys because requests are issued, not acknowledged. A decision that reads a
measured performance input (loop duration, queue depth, latency) logs it so replay reads the logged
value. Unchanged values need not be rewritten every cycle, but every safety modification records its
original request, final request and limiting constraint, and every denial or fallback records its
reason.

The runtime is complete when the tests of
[06 §4.1](06-verification-replay-and-release.md#41-unit-scenario-and-property-tests) and the gates of
[06 §7.2](06-verification-replay-and-release.md#72-required-gates) hold: one snapshot per cycle, no write
outside the pipeline, no cleanup write, a logged reason for every safety modification or fallback,
tested invalid-feedback responses, identical grants and requests on replay, and device-level
containment.
