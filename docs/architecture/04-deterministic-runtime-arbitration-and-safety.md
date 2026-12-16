# 04 — Deterministic Runtime, Intent Arbitration, and Safety

## 1. Purpose

The normative runtime contract: every actuator command must be explainable from one timestamped input
snapshot, one deterministic arbitration trace and one independent safety decision.

```text
INTENT PLANE                         SAFETY PLANE
OI / auto / recovery / assists       interlocks / faults / power / collision
          │                                   │
          ▼                                   │
   candidates → arbitration                   │
                     │                        │
                     ▼                        ▼
STATE PLANE      motion planning → constraint resolution → output commit
snapshots → estimation ↑                                      │
          ↑                                                   ▼
          └────────────── timestamped IO ←────────────── physical hardware
```

- **Intent** chooses what the robot wants; winning arbitration does not make it safe.
- **State** says what is known, when, and how far it can be trusted.
- **Safety** decides what output is legal — not a game state, priority request or interruptible
  command.

### Non-negotiable invariants

1. Each control cycle has one immutable decision snapshot. Control logic never observes half-old/half-new values because a supplier read a device again mid-cycle.
2. No game command, subsystem `periodic()`, callback, or vision thread writes an actuator directly.
3. Every actuator receives at most one committed request per control cycle, with a named owner, cycle ID, and safety provenance.
4. Safety and physical limits run after intent arbitration and immediately before output commit.
5. Missing data is `UNKNOWN`/invalid, not a plausible zero, `EMPTY`, `FULL`, or last-known-good value without an explicit freshness policy.
6. Decision logic uses logged time and logged external inputs. Thread scheduling, map iteration, wall-clock time, and dashboard state cannot change a decision.
7. Every ownership change is ownership-checked. An old or displaced command cannot overwrite the current owner's request.
8. Performance degradation reduces telemetry or optional planning work, never input validity checks, safety evaluation, or output control.
9. Behavior required after a main-loop/JVM failure must have a demonstrated device/system-level containment mechanism. An in-process watchdog is not independent of that failure.

## 2. Rate and execution model

Device-local control for the fastest servo loops; one deterministic robot loop for coordination.

| Work | Normal execution | Contract |
| --- | --- | --- |
| Motor servo | CTRE/REV controller | Highest-rate feedback stays on-device; the robot sends references and limits |
| Robot control and arbitration | Fixed 20 ms period initially | 10 ms only after you have measured jitter and overrun on this robot and written down the number you accepted (a decision, not a spec gate) |
| Physics simulation | Fixed 1–4 ms integrator where needed | Deterministic substeps per cycle, never variable wall-clock steps |

Camera acquisition and logging are IO-adapter concerns
([01 §3](01-core-framework-spec.md#3-hardware-abstraction-specification),
[§7](01-core-framework-spec.md#7-logging-telemetry-and-replay-specification)): timestamp and enqueue,
never mutate control state concurrently. The main loop is **soft real-time Java**, not a hard real-time
OS: measure deadline misses, bound blocking calls, and put survival behavior in device limits and
mechanism-specific safe responses.

## 3. The per-cycle data contract

The explicit runtime owns ordering; mechanism `periodic()` methods must not choose a different order
through `CommandScheduler` registration.

```text
1. Acquire
   cycleId++, capture replay clock/cycle start, clear only cycle-scoped caches
   sample environment + OI; refresh bounded CAN signal groups; drain vision/device queues
   validate timestamps/freshness and fuse due observations in deterministic order
   update pose/mechanism/piece estimates; freeze the cycle inputs; log raw acquisition metadata

2. Decide
   evaluate faults, capabilities, power and estimator integrity from the frozen inputs
   run scheduler/commands and autonomous behavior evaluation; commands submit candidates only
   resolve one owner per resource; do not write outputs

3. Constrain
   evaluate trajectories, drive control, targeting and readiness from the same frozen inputs
   convert granted intents into proposed actuator requests
   apply acceleration/current/traction/voltage limits, interlocks, coupled-motion constraints,
   safety projection and mechanism-specific fault responses

4. Commit
   validate finite values, units, granted owner, resource and current cycle ID
   issue one request per actuator; retain intended/proposed/committed values for logging
   log the decision trace, safety transitions, stage durations and queue depths; publish a
   throttled live dashboard
```

Four stages are the whole pipeline: inputs frozen once (no mid-cycle re-read), one owner per resource,
constraints after intent (priority cannot buy off safety), one commit point (the only actuator write). A
service may split a stage internally but not add a second pipeline, parallel ordering or private output
path; there is no per-service phase interface with one hook per stage.

### Scheduler integration

`CommandScheduler.run()` belongs inside `Decide`, not around an uncontrolled collection of subsystem
output writes.

- Subsystem input refresh and state estimation precede the scheduler.
- `periodic()` is presentation, compatibility glue or empty — never a second hidden control pipeline.
- Default commands produce intent like any other command; they do not bypass resource ownership.
- Path-following commands submit a path/trajectory intent; the path controller evaluates in `Constrain`
  from the same frozen inputs.

### Atomicity and same-cycle semantics

- All commands see the same frozen cycle inputs and the same safety state.
- All candidates for cycle `N` are collected before ownership for cycle `N` is decided.
- Intents and controller outputs from cycle `N` are first consumed by control in cycle `N`; sensor
  effects appear only in later snapshots.
- A vision frame drained in cycle `N` may affect pose and targeting in cycle `N`, never retroactively
  modify an earlier decision.
- Requests are **issued**, not acknowledged. Vendor setpoint APIs are cache writes that report no
  per-request accept/reject, and none of them exposes when the device acted on the request; what a
  committed request did is observed in a later snapshot's measured state. Log the issued request
  (mode, value, owner, cycle) and, where the IO contract exposes it, the measured applied value with
  the cycle it was observed in. An issued request is never recorded as applied, and a missing refresh
  is a link fault (§7), not a rejected write.
- A commit issues every request of a coupled group or, when validation rejects one, issues none for
  that group and drives its configured response; it cannot roll back a request already issued. Which
  actuators were issued is recorded by the commit path, not inferred later.
- An event marker's request competes under the same priority rules as any other conflict; scheduler
  order is not a priority system.

## 4. Inputs, time, and freshness

### 4.1 Observation envelope

Every control-relevant value needs metadata, individually or through a validated signal group:

```java
public record Observation<T>(
    T value,
    double sourceTimestampSeconds,
    Validity validity,
    String source) {}

public enum Validity {
  VALID, STALE, DISCONNECTED, INVALID, NOT_PRESENT, UNKNOWN
}
```

Add `sequence` and `receivedTimestampSeconds` only for a source that can deliver out-of-order frames or
where transport latency is a control term. The API is flexible; the information is not. One envelope
may cover a group of simultaneously refreshed motor signals. `connected == true` alone does not mean
current data is usable.

**What the timestamp means.** `sourceTimestampSeconds` has two meanings and the difference is load
bearing. For a *measured* value — a camera frame, an external computer result, a device that exposes a
sample time — it is when the source observed the value, so `age` is measurement staleness. For a
*device-held* value read from a cached status frame, which is the usual case for motor position,
velocity, current, temperature and limit switches, it is the **refresh** timestamp: when the robot last
confirmed the device still reported this value. Nothing on CAN exposes when the physical quantity was
sampled, so age on those values measures link/refresh liveness, not measurement age, and the
consumer's `maxAge` for them is a refresh deadline. Do not read a refresh timestamp as proof of when the
measurement was taken.

**Who decides staleness.** A producer reports only what it can know (`VALID`, `DISCONNECTED`,
`INVALID`, `NOT_PRESENT`, `UNKNOWN`). `STALE` is derived by the consumer from its own limit: a producer
cannot know what is too old for every consumer, and a producer that hard-codes a staleness timeout
recreates the global timeout this section bans.

Required derived values per consumer:

```text
age = decisionTimestamp - sourceTimestamp
fresh = validity == VALID && age >= -futureTolerance && age <= consumerMaxAge
```

A sensor can be fresh enough for logging but too old for shooting or closed-loop motion, so freshness
belongs to the **consumer**, not one global timeout. Three classes are enough; a consumer picks one
instead of defending a number per signal:

| Consumer class | Freshness |
| --- | --- |
| Closed-loop control, release, or any motion the value permits | An explicit `consumerMaxAge` in the mechanism/control config, sized to what it gates |
| Edge event behind a debounce, or a presence/piece check | The configured sensor-class default; the debounce interval is the number worth defending |
| Logging, dashboard, presentation | Age reported, never used to permit or refuse an action |

The envelope is not optional: a control-relevant value without timestamp and validity is `UNKNOWN` and
unusable (invariant 5). What is not required is a defended deadline per signal
([06 §1.1](06-verification-replay-and-release.md#11-what-is-deliberately-not-required)).

### 4.2 Time domains

- One logged replay-aware robot clock for decisions and durations; never substitute
  `Timer.getFPGATimestamp()` in replay or a wall clock in simulation.
- Preserve source timestamp epoch and units at each IO boundary; convert camera/FPGA time to CTRE time
  exactly once, at the estimator sink.
- Record measured latency compensation separately from timestamp conversion; they solve different
  problems.
- Reject impossible future timestamps and stale frames, logging the reason.

### 4.3 Frozen cycle inputs

The per-cycle input record is a **narrow, immutable cycle input set**, not a god object every service
receives:

- Cycle ID, decision timestamp, previous cycle timestamp, nominal period.
- Logged environment inputs (DS/mode/alliance/game message/match time) and sampled controller state.
- Drive state (pose, chassis speeds, heading/rate, pose validity, estimator integrity) as one typed
  view, updated once per cycle.
- Mechanism states (position/velocity/current/temperature, feedback validity, limiting reason) keyed by
  mechanism name; power state and connection health.

The record is filled during `Acquire` and immutable for the rest of the cycle; reusing one holder across
cycles is convenient, not required — nothing may mutate a frozen input mid-cycle. Three things are not
in them:

- **The safety result.** Safety is computed after the inputs are frozen, so the record cannot contain
  the verdict on itself; `SafetyState` is passed explicitly to the stages that need it.
- **Vision statistics and piece estimates.** The producing service logs them; consumers ask it or read
  the capability/limit entry the safety plane publishes.
- **Anything a consumer does not need.** Services take the narrow view they use.

A derived value may be cached keyed by `cycleId`, but the cache must contain every input needed to
reproduce it.

### 4.4 Acquisition bounds

- CAN refreshes have explicit timeouts; no unbounded `waitForAll` or network call in the loop.
- Drain asynchronous observations in `(sourceTimestamp, sourceId)` order, extended by `sequence` where
  the source can duplicate or reorder, preserving every control-relevant frame unless a documented
  coalescing rule applies.
- On queue overflow, increment/log a fault and define the estimator consequence; never silently drop
  the oldest frame.
- Backlog processing has a deterministic work bound: deferring optional debug frames is allowed,
  deferring safety inputs is not.

## 5. Intent arbitration

### 5.1 Requests and resources

Three layers, and one ownership system per authority, stopping as soon as a conflict is impossible:

**One authority has one owner.** A mechanism or drive authority declared as a `Resource` is owned
through the arbiter only: commands for it submit candidates and do **not** also call `requires()` /
`addRequirements()` on the mechanism. The scheduler's requirement interruption is stateful and
time-ordered; the arbiter is a per-cycle function of candidates and priority. Run both on one
authority and they disagree on the cycle a command starts or is interrupted, and the logged denial
reason is a scheduler artifact rather than a priority decision.

1. **WPILib requirements** remain the default and the whole story for commands with no
   runtime-participating actuator: presentation, dashboard and pure game-state commands, where
   all-or-nothing acquisition for free is what you want.
2. **Declared resources.** Authority a WPILib requirement does not isolate — translation versus
   rotation, a feeder shared by two mechanisms, anything a runtime participant writes — is a
   `Resource` the command declares and the arbiter grants. An ended or released command simply stops
   submitting; a stop/eject control is an ordinary candidate at the manual-override tier, so it wins
   by policy instead of cancelling another command by name. There is no `requires()`-based
   cancellation among runtime commands.
3. **Published priority.** A priority number exists only where two commands can legitimately want the
   same resource in the same mode, from the season table in §5.4.

All normal behavior submits an intent candidate:

```java
public record IntentRequest(
    String ownerId,
    ResourceSet resources,
    IntentPayload payload,
    int priority) {}
```

Resources are controllable authority, not hardware objects: `DRIVE_TRANSLATION`, `DRIVE_ROTATION`,
`INTAKE`, `FEED`, `SHOOTER`, `CLIMB`; a season defines the minimum useful set. A candidate naming
several resources is granted all of them or none — partial acquisition is failure. The payload
expresses intent (`score this solution`, `follow this trajectory`, `hold intake deployed`), never a
vendor output; mechanism control stays below arbitration. There is no arbiter registry or
registration-time identity, and no standing incumbency: a candidate is its `ownerId`, which the trace
and the commit check also use, and the only thing carried between cycles is the tie-break of §5.3.

### 5.2 Ownership and releases

- A command owns a resource only while it is the winning candidate for that resource in the current
  cycle. Ownership is recomputed every cycle; no standing grant survives without a candidate. Previous
  ownership is an input to the tie-break (§5.3) and nothing else.
- An ended, interrupted or disabled command simply stops submitting; the resource is re-arbitrated next
  cycle. No release call is required.
- **Cleanup never writes state.** `finallyDo`, `onEnd`, an interrupted auto phase or an event-marker
  follow-up releases a resource only by ceasing to submit — never by setting a wanted state, writing a
  mechanism or installing a default position. This rule replaces most of an arbiter.
- The commit path verifies granted owner identity, resource and cycle ID (a `CommitGate` in the
  runtime, not a per-participant check): a displaced or stale command cannot write outputs or
  overwrite the current owner.
- With no candidate, the mechanism's fallback request (idle or safe response) is produced in
  `Constrain` under the runtime's fallback owner and passes the same commit check as any other
  request: a defined idle intent, not an unowned write, and legal only for a resource with no grant.
- Disable clears all ordinary ownership in one transaction; device safety responses still execute.

### 5.3 Conflicts, displacement and fallback

Per resource, per cycle:

1. Reject malformed candidates and log why.
2. One owner, one bid. An owner that submits twice for the same resource is one candidate at its
   highest priority; two different payloads from one owner at the same priority are a configuration
   error for that resource.
3. The highest declared priority wins.
4. A tie at the top is broken by **incumbency**: the candidate that owned the resource in the previous
   cycle keeps it. Incumbency is a tie-break only — it never grants a resource without a live candidate,
   never survives a cycle in which the owner stops submitting, and is logged with the winner. This is
   what keeps a held driver action or an overlapping assist from dropping the resource to fallback for
   a cycle, which a static priority table alone cannot prevent.
5. A tie between two candidates that are neither the incumbent is a configuration error: neither is
   granted, the resource falls back, and the conflict is logged with both owner IDs. Fix it with a real
   priority — never by depending on scheduler, submission or registration order.
6. A multi-resource candidate is granted all or none.
7. Fallback is granted only to resources nothing else claimed.

### 5.4 Priority is policy, not an enum substitute

Normal-mode policy is short, published and in configuration
([00 §3](00-codebase-tier-map.md#3-configuration-ownership-matrix)):

| Tier | Examples | Rule |
| --- | --- | --- |
| Manual protective override | operator e-stop-style mechanism stop, explicit eject/manual recovery | Highest ordinary intent; deliberately bounded and logged |
| Bounded automatic recovery | jam clear, failed auto phase recovery | May displace normal actions only in enabled modes and within attempt/time budgets |
| Primary mode action | held driver score/intake or active autonomous phase | Mode policy decides whether driver input or auto is primary |
| Driver assistance and background preparation | heading, alignment, speed shaping, spin-up, stow | Owns only resources explicitly granted; never overtakes a primary action |
| Fallback | no owner | Safe game-level idle subject to independent safety |

Independent safety is not a row: it is not an intent and always constrains the winner (§6). Recovery
does not universally outrank the driver; a manual protective override must be able to cancel it.

## 6. Safety and physical constraint resolution

### 6.1 Independent safety authority

Safety consumes snapshots and proposed requests, and depends on no `GameCoordinator`, OI command, auto
command or arbiter. Its input assessment depends only on the frozen inputs and never on the candidate
list, so it yields the same verdict for candidates the scheduler produces later in the same stage. It
evaluates in order:

1. Request validity: finite numbers, correct units/range, current cycle, valid owner.
2. Hardware-independent hard constraints: soft limits, direction interlocks, forbidden combinations.
3. Feedback validity: whether the requested closed-loop/hold action is legal with current sensors.
4. Coupled geometry: configured interlock pairs and transition rules.
5. Dynamic/electrical envelope: speed, acceleration, current, voltage, traction and thermal budgets.
6. Fault-specific degradation and lifecycle restrictions.

Safety may **modify, defer, or reject** a request, recording the original request, final request,
limiting constraint and fault/interlock ID; a silent clamp is not sufficient diagnostics.

### 6.2 Mechanism-specific safe responses

`stop()` is not a universal safety specification. Each mechanism declares one of four responses:

| Response | Meaning | Required caution |
| --- | --- | --- |
| `COAST_NO_TORQUE` | Zero commanded output with coast neutral behavior | Can fall or backdrive; not generically safe |
| `BRAKE_NO_TORQUE` | Zero commanded output with neutral brake; dynamic braking may oppose motion | Verify controller and mechanical behavior |
| `ACTIVE_HOLD` | Closed-loop hold at a validated safe reference | Illegal if required feedback is stale/invalid; consider gravity and current |
| `NO_OUTPUT` | No request to a declared absent/nonphysical mechanism | Never use merely to silence a physical actuator; must not imply readiness |

Four responses are the whole vocabulary. Two things are not response variants:

- **A decelerating stop or a retreat to a safe region** needs valid feedback *and* a collision-free
  path this robot does not have. A mechanism that must stop under load uses `ACTIVE_HOLD` while
  feedback is valid and its feedback-loss response when it is not.
- **A reduced operating region** — reduced speed, current or travel — is a configured limit-table entry
  (§7.2), not a neutral-mode choice.

For a gravity-loaded arm, active hold is usually safer than zero duty cycle; with a stale encoder it is
not automatically safe: stop trajectory generation, use the validated feedback-loss response, and block
new motion until recovery conditions hold.

Disabled behavior is mechanism-specific and rule-compliant. Independent/test mode cannot bypass hard
limits or collision safety. A deliberately relaxed test interlock requires an explicit test
configuration, visible alert, restricted output and exclusion from competition builds.

### 6.3 Layered enforcement

- IO/device: soft limits, current limits, neutral mode, limit switch wiring, request sanity.
- Runtime safety: cross-mechanism and data-validity decisions one device cannot know.
- Motion planner: feasible references, so safety projection is exceptional rather than the normal
  controller.
- Game layer: avoids impossible tasks and exposes recovery/manual controls, with no override authority.

Planner and safety filter use the same validated geometry/configuration source.

## 7. Fault and capability management

### 7.1 Fault specification

A fault is a short data-driven policy in code, not a framework. Each actionable fault declares:

```text
Fault ID / scope / affected capabilities
Detection condition, validity requirements, debounce and clear condition
Severity: INFO | DEGRADE | DISABLE_CAPABILITY | SAFE_MECHANISM | SAFE_ROBOT
Latching behavior and reset authority
Allowed intents and required safe response
Telemetry and driver message
```

Retry limits and total time budgets belong to the behavior that retries
([05 §8.2](05-performance-controls-and-autonomy.md#82-time-and-recovery-budgets)), not the fault record.
Fault transitions use the replay clock and snapshot values. Reset requires the configured clear
condition plus any required explicit operator/test acknowledgement; a code restart or disable does not
silently clear a latched physical fault.

### 7.2 Degraded operation is a limit table

What decisions need is not a capability taxonomy with a fixed name list but what is still legal: one
table, in validated configuration, mapping a condition to the reduced operation it permits.

| Condition | Required policy shape |
| --- | --- |
| One vision source disagrees | Reject its observations by the §6 checks; keep fusing the rest while pose integrity permits; disable precision assists if integrity is insufficient |
| Arm encoder stale while moving | Invalidate feedback, stop new references, apply the feedback-loss response, block scoring/motion until revalidated |
| Piece sensor missing | No presence/empty inference; auto-feed may be prohibited; an explicitly timed operator mode may remain if mechanically safe |
| Camera or tagless tracker lost | Mark the source invalid in the next cycle, do not fuse stale poses, require fresh stable frames before trusting it again |
| Brownout/high current | Shed configured optional loads in their fixed order; per-motor limits remain the primary defense; raise a driver-visible fault |
| Main-loop overrun | Preserve acquisition, arbitration, safety and output; shed optional NT/debug work; raise an overrun fault |

A named capability (`SHOOTING`, `LOCALIZATION_CONFIDENCE`) may still be computed for the dashboard and
game policy, but safety enforces the limit-table entry. Exact thresholds and whether manual degraded
mode is legal are season/mechanism configuration with tests.

### 7.3 Power as a shared constraint

Robot power is shared, not continuously allocated. Use these layers in order and stop when brownouts
stop happening:

1. **Per-motor limits.** Configured current/voltage limits per device plus the mechanism config's stall
   and thermal limit. Prevents most brownouts and costs nothing.
2. **Fixed-priority shedding.** A configured ordered list of optional loads (second flywheel, intake,
   vision frame rate, LEDs) that drops when measured battery voltage stays below a threshold for a
   configured window. Evaluated once per cycle in `Decide`, deterministic, logged with reason.
3. **Reserves by construction.** Cap optional loads' current limits when building the robot so steering
   and controlled-stop authority always remain available.

Not required: a continuous priority-based current/torque allocator in the control loop — its draw
estimate goes wrong the moment a gear ratio changes, it oscillates when two mechanisms contest a moving
budget, and it returns a fraction of what per-motor limits plus a shed list give. Revisit only after a
recorded competition failure those layers did not prevent.

## 8. Lifecycle and failure containment

- **Construction:** validate all configuration and resource declarations before enabling outputs; do
  not move or zero mechanisms merely because objects were constructed.
- **Disabled:** keep input acquisition, estimation, health evaluation and logging; clear ordinary
  ownership; commit configured disabled responses.
- **Auto/teleop entry:** fresh arbitration pass, clear stale controller integrators and path overrides,
  seed only through a coordinated estimator reset transaction, require explicit new intents.
- **Command interruption:** stop submitting, cancel owned recovery/planning state, never assign another
  behavior's wanted state.
- **Code restart:** reconstruct from configuration and observed hardware state; externally stored
  persistent faults need an explicit policy and never replace live validation.
- **Estimator reset/reseed:** atomic, logged, timestamped, coordinated across every pose consumer; a
  single vision source cannot reset global pose alone.
- **Exceptions:** a behavior failure cannot skip safety or output commit. Catch at a defined runtime
  boundary, drop the failed owner's intent, enter its fault response, log, and keep remaining
  capabilities alive where safe.

### 8.1 Independent liveness

The runtime records a heartbeat after successful acquisition and output commit, but a monitor in the
same process is diagnostic, not containment. Containment is device-side: supported controller
watchdog/timeout behavior, neutral mode and hardware limits, verified against that controller family's
firmware semantics. A stale device-side closed-loop request is not safe merely because the Java loop
stopped.

- A heartbeat means a completed control cycle, never a live helper thread; no background thread may
  refresh a device watchdog while control is stuck.
- Verify firmware semantics instead of trusting a method name.

Process kill, main-loop stall, CAN loss, restart and optional-compute loss go on the same low-energy
teardown checklist as any other mechanism bring-up
([07 §2.3](07-pragmatic-autonomy-and-match-operations.md#23-livenesspreflight-evidence)); build no
liveness bookkeeping beyond the heartbeat you already log.

### 8.2 Preflight and output arming

Preflight produces capability-specific `GREEN`/`YELLOW`/`RED` findings from the current snapshot and
deployed configuration; safety consumes them when deciding what may arm, and `RED` never suppresses
acquisition, health reporting or a configured safe response. It never writes actuators, and no
construction-time check may move or zero a mechanism. Content, phases and evidence are specified in
[07 §2.2](07-pragmatic-autonomy-and-match-operations.md#22-preflight-is-a-capability-and-output-arming-decision).

## 9. Required decision trace and acceptance gates

The log already timestamps every record, so write stable keys and let the log hold the history:

```text
Runtime/{AcquireSeconds, DecideSeconds, ConstrainSeconds, CommitSeconds, overrun, queueDepth, drops}
Liveness/heartbeatAge, restartEvents
Preflight/overallStatus and Preflight/<check>/{status, reason, capability}
Snapshot/<source>/{timestamp, age, validity} and freshness failures
Intent/{grants, denials, conflicts, reasons}          when the grant set or a denial changes
Safety/<fault>/{state, capability, interlock, originalRequest, finalRequest, limitingConstraint}
Control/<mechanism>/{reference, proposedRequest, finalRequest, issuedRequest, cycleId, observedApplied}
Estimator/<source>/{delivered, rejected, reasons, reset events, standard deviation}
Power/{voltage, totalCurrent, shed events and reason}
```

`issuedRequest` is the request the commit path issued; `observedApplied` is the readback a later
snapshot saw, stamped with the cycle it came from. They are separate keys because there is no
per-request acknowledgement to log (§3).

Estimator acceptance is vendor-internal when the vendor owns the estimator: log what the source
delivered, what your filter rejected and why, and the standard deviation used. Never record an
acceptance count the vendor does not expose (`05 §6.1`), and never present a delivered measurement as
accepted.

A decision that reads a measured performance input — loop duration, queue depth, backlog, measured
transport latency in a compensation term — logs that measured number as part of the trace. Replay
then sees the logged value instead of re-measuring a quantity the log cannot reproduce.

Values that do not change need not be rewritten every cycle; events are logged when they occur. Two
things are never sampled away: every safety modification records its original request, final request
and limiting constraint, and every denial or fallback records its reason (invariant 3). If an
investigation needs a full cycle-by-cycle view, enable a ring buffer of the last few cycles; there is no
requirement to log every unchanged candidate at loop rate.

A runtime is complete when §5–§8 hold under the tests of
[06 §4.1](06-verification-replay-and-release.md#41-unit-scenario-and-property-tests) and the gates of
[06 §7.2](06-verification-replay-and-release.md#72-required-gates): one snapshot per cycle, no write
outside the pipeline, no stale or cleanup write, a logged reason for every safety modification or
fallback, tested invalid-feedback responses, identical grants/faults/requests on replay, the loop-timing
numbers of [05 §2](05-performance-controls-and-autonomy.md#2-performance-contract) measured, and
device-level containment
([07 §2.3](07-pragmatic-autonomy-and-match-operations.md#23-livenesspreflight-evidence)).
