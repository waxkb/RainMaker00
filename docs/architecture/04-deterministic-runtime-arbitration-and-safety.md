# 04 — Deterministic Runtime, Intent Arbitration, and Safety

## 1. Purpose

This is the normative runtime contract for the robot. Dependency injection and AdvantageKit IO remain necessary, but they are not sufficient: every actuator command must be explainable from one timestamped input snapshot, one deterministic arbitration trace, and one independent safety decision.

The architecture has three separate planes:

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

The planes have different authority:

- **Intent** chooses what the robot wants. No intent is inherently safe merely because it won arbitration.
- **State** describes what is known, when it was known, and how much it can be trusted.
- **Safety** decides what physical output is legal. It is not a game state, an ordinary high-priority request, or a command that can be interrupted.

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
| Robot control and arbitration | Fixed 20 ms period initially | 10 ms only after on-roboRIO jitter/overrun gates pass |
| Physics simulation | Fixed 1–4 ms integrator where needed | Deterministic substeps per cycle, never variable wall-clock steps |

Camera acquisition and logging are IO-adapter concerns ([01 §3](01-core-framework-spec.md#3-hardware-abstraction-specification),
[§7](01-core-framework-spec.md#7-logging-telemetry-and-replay-specification)): timestamp and enqueue,
never mutate control state concurrently.

The main robot loop is **soft real-time Java**, not a hard real-time OS. Measure deadline misses, bound
blocking calls, and put survival behavior in device limits and mechanism-specific safe responses.

## 3. The per-cycle data contract

The explicit runtime owns ordering. Mechanism `periodic()` methods must not independently choose a different order through `CommandScheduler` registration.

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
   validate finite values, units, granted owner and current cycle ID
   issue one request per actuator; retain intended/proposed/committed values for logging
   log the decision trace, safety transitions, stage durations and queue depths; publish a
   throttled live dashboard
```

Four stages are the whole pipeline. Each boundary exists because it catches a bug class: inputs
frozen once (a supplier cannot re-read a device mid-cycle), one owner per resource (a command cannot
race another), constraints after intent (priority cannot buy off safety), one commit point (the only
place an actuator is written). Splitting a stage internally is allowed where a service needs it; no
service may add a second pipeline, a parallel ordering or a private output path.

There is deliberately no per-service phase interface with one hook per numbered stage. A service
implements the four stages it actually participates in and nothing else.

### Scheduler integration

`CommandScheduler.run()` belongs inside `Decide`, not around an uncontrolled collection of subsystem output writes.

- Subsystem input refresh and state estimation occur before the scheduler.
- Subsystem `periodic()` is presentation, compatibility glue, or empty. It must not produce a second hidden control pipeline.
- Default commands participate in intent production like every other command; they do not bypass resource ownership.
- Path-following commands submit a path/trajectory intent. The path controller evaluates in `Constrain` from the same frozen inputs.

### Atomicity and same-cycle semantics

- All commands see the same frozen cycle inputs and the same safety state.
- All candidates for cycle `N` are collected before ownership for cycle `N` is decided.
- Granted intents and controller outputs from cycle `N` are first consumed by control in cycle `N`; sensor effects caused by those outputs can only appear in later snapshots.
- A vision frame drained in cycle `N` may affect pose and targeting in cycle `N`, but never retroactively modify an earlier decision.
- A request issued by an event marker in the same cycle as driver scoring follows the same priority rules as any other conflict. Scheduler order is not a priority system.
- Output acknowledgements and device health observed in cycle `N+1` are associated with the request's cycle ID where hardware timing permits.
- A logical output batch is not falsely described as physically atomic. Device writes have bounded status handling; a failed write marks the batch incomplete, records which actuators were attempted, and drives the coupled-group fault response. An unacknowledged request is not treated as applied.

## 4. Inputs, time, and freshness

### 4.1 Observation envelope

Every control-relevant value needs metadata, either individually or through a validated signal group:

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

Add `sequence` and `receivedTimestampSeconds` only for a source that can deliver out-of-order frames
or where transport latency is a control term. The exact API is flexible; the information is not. For
a group of simultaneously refreshed motor signals, one sample timestamp/validity envelope may cover
the group. `connected == true` alone does not mean current data is usable.

Required derived values for each consumer:

```text
age = decisionTimestamp - sourceTimestamp
fresh = validity == VALID && age >= -futureTolerance && age <= consumerMaxAge
```

A sensor can be fresh enough for logging but too old for shooting or closed-loop motion, so freshness
belongs to the **consumer**, not to one global timeout. Three classes are enough, and a consumer picks
one instead of inventing and defending a number per signal:

| Consumer class | Freshness |
| --- | --- |
| Closed-loop control, release, or any motion the value permits | An explicit `consumerMaxAge` in the mechanism/control config, sized to what it gates |
| Edge event behind a debounce, or a presence/piece check | The configured sensor-class default; the debounce interval is the number worth defending |
| Logging, dashboard, presentation | Age reported, and never used to permit or refuse an action |

The envelope itself is not optional — a control-relevant value without a timestamp and a validity is
`UNKNOWN` and unusable ([§1](#non-negotiable-invariants)). What is not required is a defended deadline
per signal, which is a number a reviewer can only believe
([06 §1.1](06-verification-replay-and-release.md#11-what-is-deliberately-not-required)).

### 4.2 Time domains

- Use one logged replay-aware robot clock for decisions and durations.
- Preserve source timestamp epoch and units at each IO boundary.
- Convert camera/FPGA time to CTRE time exactly once at the estimator sink.
- Record measured latency compensation separately from timestamp conversion; they solve different problems.
- Reject impossible future timestamps and stale frames, and log the reason.
- Never silently substitute `Timer.getFPGATimestamp()` in replay or a wall clock in simulation.

### 4.3 Frozen cycle inputs

The per-cycle input record is a **narrow, immutable cycle input set**, not a god object every service
receives:

- Cycle ID, decision timestamp, previous cycle timestamp and nominal period.
- The logged environment inputs (DS/mode/alliance/game message/match time) and sampled controller state.
- Drive state (pose, chassis speeds, heading/rate, pose validity and estimator integrity) as one
  typed view, updated once per cycle.
- Mechanism states (position/velocity/current/temperature, feedback validity, limiting reason) keyed
  by mechanism name.
- Power state and connection health.

These holders are written once during `Acquire` and never mutated afterwards. They are reused across
cycles; do **not** allocate a new object graph per cycle ([05 §2](05-performance-controls-and-autonomy.md#2-performance-contract)).

Three things deliberately do **not** live in the cycle inputs:

- **The safety result.** Safety is produced after the inputs are frozen, so a record cannot contain
  the verdict computed from itself. `SafetyState` is passed explicitly to the stages that need it.
- **Vision statistics and piece estimates.** The service that produces them logs them; consumers ask
  it or read the capability/limit entry that the safety plane publishes.
- **Anything a consumer does not need.** A service takes the narrow view it uses (drive signals,
  mechanism state, environment) instead of receiving the whole record.

A derived value may be cached keyed by `cycleId`, but the cache must include every input needed to
reproduce it.

### 4.4 Acquisition bounds

- CAN refreshes have explicit timeouts; no unbounded `waitForAll` or network call in the loop.
- Drain asynchronous observations in `(sourceTimestamp, sourceId)` order, extended by `sequence`
  when the source can deliver duplicates or reordering. Preserve every control-relevant frame unless
  a documented coalescing rule applies.
- If a queue overflows, increment/log a fault and define the estimator consequence. Never silently drop the oldest frame.
- Backlog processing has a deterministic work bound. Deferring optional debug frames is allowed; deferring safety inputs is not.

## 5. Intent arbitration

### 5.1 Requests and resources

A wanted-state enum is not an ownership model, and a second scheduler inside `CommandScheduler` is
not an ownership model either. Use three layers, in this order, and stop as soon as a conflict is
impossible:

1. **WPILib requirements.** A command that requires a subsystem interrupts the command using it and
owns that subsystem until it ends. This is all-or-nothing acquisition for free and stays the default.
2. **Declared resources.** Authority that one subsystem does not isolate — translation versus
   rotation, a feeder shared by two mechanisms — is a `Resource` the command declares.
3. **Published priority.** Only where two commands can legitimately want the same resource in the
   same mode does a priority number exist, and it comes from the season table in §5.4.

All normal behavior submits an intent candidate:

```java
public record IntentRequest(
    String ownerId,
    ResourceSet resources,
    IntentPayload payload,
    int priority) {}
```

Resources represent controllable authority, not hardware objects: for example `DRIVE_TRANSLATION`,
`DRIVE_ROTATION`, `INTAKE`, `FEED`, `SHOOTER`, or `CLIMB`. A season defines the minimum useful set. A
candidate that names several resources is granted all of them or none of them; partial acquisition is
failure, not a partially running behavior.

The payload expresses intent (`score this solution`, `follow this trajectory`, `hold intake
deployed`), not a vendor output. Mechanism control remains below arbitration.

There is no arbiter registry, no registration-time identifier and no incumbency rule. A candidate is
identified by its `ownerId`, which is also what the trace and the commit check use.

### 5.2 Ownership and releases

- A command owns a resource only while it is the winning candidate for that resource in the current cycle. Ownership is recomputed every cycle; there is no standing grant that survives without a candidate.
- An ended, interrupted, or disabled command simply stops submitting. The resource is re-arbitrated in the next cycle — no release call is required, and no stale cleanup can overwrite the new grant.
- **Cleanup never writes state.** `finallyDo`, `onEnd`, an interrupted auto phase or an event-marker
  follow-up may release a resource only by ceasing to submit. It may not set a wanted state, write a
  mechanism, or install a default position. This rule replaces most of an arbiter.
- The commit path verifies the granted owner identity and cycle ID. A displaced or stale command cannot write outputs or overwrite the current owner's request.
- When no candidate owns a resource, the fallback policy produces a defined idle/request-safe intent. Fallback is itself a candidate at the lowest priority, not an unowned write.
- Disable clears all ordinary ownership in one transaction. Device safety responses still execute.

### 5.3 Conflicts, displacement and fallback

For each resource in each cycle:

1. Reject malformed candidates and log why.
2. The highest declared priority wins.
3. Two candidates at the same priority for the same resource are a configuration error: neither is
   granted, the resource falls back, and the conflict is logged with both owner IDs. Fix it by
   declaring a real priority — never by depending on scheduler, submission or registration order.
4. A candidate that names several resources is granted all of them or none of them.
5. Fallback is granted only to resources nothing else claimed.

A higher-priority candidate therefore displaces a lower-priority owner in one rule, and a manual
protective override can cancel a bounded recovery. There is no separate displacement protocol,
transfer transaction or second scheduling pass to debug.

### 5.4 Priority is policy, not an enum substitute

The normal-mode policy is short, published, and lives in configuration
([00 §3](00-codebase-tier-map.md#3-configuration-ownership-matrix)):

| Tier | Examples | Rule |
| --- | --- | --- |
| Manual protective override | operator e-stop-style mechanism stop, explicit eject/manual recovery | Highest ordinary intent; deliberately bounded and logged |
| Bounded automatic recovery | jam clear, failed auto phase recovery | May displace normal actions only in enabled modes and within attempt/time budgets |
| Primary mode action | held driver score/intake or active autonomous phase | Mode policy decides whether driver input or auto is primary |
| Driver assistance and background preparation | heading, alignment, speed shaping, spin-up, stow | Owns only resources explicitly granted; never overtakes a primary action |
| Fallback | no owner | Safe game-level idle subject to independent safety |

Independent safety is **not** a row in this table: it is not an intent, and it always constrains the
winner (§6). Recovery does **not** universally outrank the driver; a manual protective override must
be able to cancel it.

## 6. Safety and physical constraint resolution

### 6.1 Independent safety authority

Safety consumes snapshots and proposed requests but does not depend on `GameCoordinator`, OI commands, auto commands, or the arbiter. It evaluates in this order:

1. Request validity: finite numbers, correct units/range, current cycle, valid owner.
2. Hardware-independent hard constraints: soft limits, direction interlocks, forbidden mechanism combinations.
3. Feedback validity: whether the requested closed-loop/hold action is legal with current sensors.
4. Coupled geometry: configured interlock pairs and transition rules.
5. Dynamic/electrical envelope: speed, acceleration, current, voltage, traction and thermal budgets.
6. Fault-specific degradation and lifecycle restrictions.

Safety may **modify, defer, or reject** a proposed request. Every modification records the original request, final request, limiting constraint and fault/interlock ID. A silent clamp is not sufficient diagnostics.

### 6.2 Mechanism-specific safe responses

`stop()` is not a universal safety specification. Each mechanism declares one of four responses:

| Response | Meaning | Required caution |
| --- | --- | --- |
| `COAST_NO_TORQUE` | Zero commanded output with coast neutral behavior | Can fall or backdrive; not generically safe |
| `BRAKE_NO_TORQUE` | Zero commanded output with neutral brake; dynamic braking may oppose motion | Verify controller and mechanical behavior |
| `ACTIVE_HOLD` | Closed-loop hold at a validated safe reference | Illegal if required feedback is stale/invalid; consider gravity and current |
| `NO_OUTPUT` | No request to a declared absent/nonphysical mechanism | Never use merely to silence a physical actuator; must not imply readiness |

Four responses are the whole vocabulary, and a reviewer can check every mechanism against them.
Two things are deliberately *not* response variants:

- **A decelerating stop or a retreat to a safe region.** Both need valid feedback *and* a
  collision-free path this robot does not have, so they are not selectable responses. A mechanism
  that must stop under load uses `ACTIVE_HOLD` while feedback is valid and its feedback-loss response
  when it is not.
- **A reduced operating region.** Reduced speed, current or travel is a configured limit-table entry
  (§7.2) — a number per condition — not a neutral-mode choice.

For a gravity-loaded arm, active hold is usually safer than zero duty cycle. When its encoder is
stale, active feedback hold is not automatically safe: stop trajectory generation, use the validated
feedback-loss response, and prevent new motion until recovery conditions hold.

Disabled behavior is also mechanism-specific and rule-compliant. Independent/test mode cannot bypass hard limits or collision safety. Any deliberately relaxed test interlock requires an explicit test configuration, visible alert, restricted output, and is excluded from competition builds.

### 6.3 Layered enforcement

- IO/device layer: correct soft limits, current limits, neutral mode, limit switch wiring and request sanity.
- Runtime safety layer: cross-mechanism and data-validity decisions that one device cannot know.
- Motion planner: generates feasible references so safety projection is exceptional rather than the normal controller.
- Game layer: avoids impossible tasks and exposes recovery/manual controls, but has no override authority.

A motion planner and safety filter must use the same validated geometry/configuration source.

## 7. Fault and capability management

### 7.1 Fault specification

A fault is a short data-driven policy in code, not a fault framework. Each actionable fault declares:

```text
Fault ID / scope / affected capabilities
Detection condition, validity requirements, debounce and clear condition
Severity: INFO | DEGRADE | DISABLE_CAPABILITY | SAFE_MECHANISM | SAFE_ROBOT
Latching behavior and reset authority
Allowed intents and required safe response
Telemetry and driver message
```

Six faults with these fields are a table. Sixty are a framework, and the framework is what nobody
maintains. Retry limits and total time budgets belong to the behavior that retries
([05 §8.2](05-performance-controls-and-autonomy.md#82-time-and-recovery-budgets)), not to the fault
record.

Fault transitions use the replay clock and snapshot values. Reset requires the configured clear
condition plus any required explicit operator/test acknowledgement. Code restart or disable does not
silently clear a latched physical fault.

### 7.2 Degraded operation is a limit table

Decisions do not need a capability taxonomy with a fixed name list; they need to know what is still
legal. Keep one table, in validated configuration, mapping a condition to the reduced operation it
permits:

| Condition | Required policy shape |
| --- | --- |
| One vision source disagrees | Reject its observations by the §6 checks; keep fusing the rest while pose integrity permits; disable precision assists if integrity is insufficient |
| Arm encoder stale while moving | Invalidate feedback, stop new references, apply the feedback-loss response, block scoring/motion until revalidated |
| Piece sensor missing | No presence/empty inference; auto-feed may be prohibited; an explicitly timed operator mode may remain if mechanically safe |
| Camera or tagless tracker lost | Mark the source invalid in the next cycle, do not fuse stale poses, require fresh stable frames before trusting it again |
| Brownout/high current | Shed configured optional loads in their fixed order; per-motor limits remain the primary defense; raise a driver-visible fault |
| Main-loop overrun | Preserve acquisition, arbitration, safety and output; shed optional NT/debug work; raise an overrun fault |

A named capability (`SHOOTING`, `LOCALIZATION_CONFIDENCE`) may still be computed for the dashboard and
for game policy, but what safety enforces is the limit-table entry. Exact thresholds and whether a
manual degraded mode is legal are season/mechanism configuration with tests.

### 7.3 Power as a shared constraint

Robot power is shared, but it is not continuously allocated. Use these three layers in order and stop
when brownouts stop happening.

1. **Per-motor limits.** Configured current/voltage limits per device, plus the mechanism config's
   stall and thermal limit. This layer prevents most brownouts on its own and costs nothing.
2. **Fixed-priority shedding.** A configured ordered list of optional loads (second flywheel, intake,
   vision frame rate, LEDs) that drops when measured battery voltage stays below a threshold for a
   configured window. Evaluated once per cycle in `Decide`, deterministic, logged with reason.
3. **Reserves by construction, not by solving.** Cap optional loads' current limits when building the
   robot so steering and controlled-stop authority always remain available.

What this section deliberately does **not** require: a continuous priority-based current/torque
allocator inside the control loop. It needs a measured current draw for every mechanism that is wrong
as soon as a gear ratio changes, it oscillates when two mechanisms contest a moving budget, and it
returns a small fraction of what per-motor limits plus a shed list already give. Revisit only with a
recorded competition failure that those layers did not prevent, and then as a bounded experiment.

## 8. Lifecycle and failure containment

- **Construction:** validate all configuration and resource declarations before enabling outputs. Do not move/zero mechanisms merely because objects were constructed.
- **Disabled:** continue input acquisition, estimation, health evaluation and logging; clear ordinary ownership; commit configured disabled responses.
- **Auto/teleop entry:** start a fresh arbitration pass, clear stale controller integrators/path overrides, seed only through a coordinated estimator reset transaction, and require explicit new intents.
- **Command interruption:** stop submitting its intent, cancel owned recovery/planning state, and never directly assign another behavior's wanted state.
- **Code restart:** reconstruct from configuration and observed hardware state; persistent faults stored externally require an explicit policy and cannot replace live validation.
- **Estimator reset/reseed:** atomic, logged, timestamped, and coordinated across every consumer of pose. An individual vision source cannot reset global pose on its own.
- **Exceptions:** a behavior failure cannot skip safety/output commit. Catch at a defined runtime boundary, drop the failed owner's intent, enter its fault response, log the failure, and keep remaining capabilities alive where safe.

### 8.1 Independent liveness

The runtime records a heartbeat after successful acquisition and output commit, but a monitor in the
same process is diagnostic, not containment. Containment is device-side: supported controller
watchdog/timeout behavior, neutral mode, and hardware limits, verified once the firmware semantics are
known for that controller family. A stale device-side closed-loop request is not assumed safe merely
because the Java loop stopped.

Two rules are worth enforcing:

- A heartbeat means a completed control cycle, never a live helper thread. No background thread may
  keep refreshing a device watchdog while control is stuck.
- Verify the firmware semantics you are relying on instead of trusting a method name.

Process kill, main-loop stall, CAN loss, restart, and optional-compute loss go on the same low-energy
teardown checklist as any other mechanism bring-up. Exact evidence is in
[07 §2.3](07-pragmatic-autonomy-and-match-operations.md#23-livenesspreflight-evidence); do not build
liveness bookkeeping beyond the heartbeat you already log.

### 8.2 Preflight and output arming

Preflight produces capability-specific `GREEN`/`YELLOW`/`RED` findings from the current snapshot and
the deployed configuration; safety consumes them when deciding what may arm, and `RED` never
suppresses acquisition, health reporting or a configured safe response. It never writes actuators, and
no construction-time check may move or zero a mechanism. Content, phases and evidence are specified
once, in [07 §2.2](07-pragmatic-autonomy-and-match-operations.md#22-preflight-is-a-capability-and-output-arming-decision).

## 9. Required decision trace and acceptance gates

Log at least:

```text
Runtime/<cycleId>/timestamps, Acquire/Decide/Constrain/Commit durations, queue depths, overruns
Liveness/heartbeatAge, restart events
Preflight/overallStatus and per-check status/reason/capability
Snapshot/<source>/timestamp, age, validity, freshness failures
Intent/candidates, grants, denials, conflicts and reasons
Safety/<fault>/state, capability, interlock, original/final request, limiting constraint
Control/<mechanism>/reference, proposed request, final request, acknowledgement
Estimator/<source>/innovation, acceptance/reset events, covariance/integrity
Power/voltage, total current, shed events and reason
```

A runtime implementation is complete only when tests demonstrate:

- A command cannot read two different poses or mechanism positions in one cycle.
- No command or asynchronous callback can bypass arbitration/safety and write IO.
- An ended, displaced or stale command cannot overwrite the current owner's request, and cleanup
  never installs a state.
- Two candidates at the same priority deny each other with a logged conflict instead of depending on
  scheduler or submission order.
- Every safety modification or fallback has a logged reason.
- Stale/disconnected/invalid feedback selects the tested mechanism-specific response, and configured
  interlock pairs hold even for invalid game requests.
- Replaying the same observations/config produces the same grants, faults and control requests.
- On-robot timing meets the three runtime gates in [05 §2](05-performance-controls-and-autonomy.md#2-performance-contract).
- Process/main-loop failure has demonstrated device/system-level containment, and preflight findings arm
  or degrade only their intended capabilities.
