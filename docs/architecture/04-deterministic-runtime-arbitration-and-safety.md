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

Use device-local control for the fastest servo loops and a deterministic robot loop for coordination:

| Work | Normal execution | Contract |
| --- | --- | --- |
| Motor current/velocity/position servo | CTRE/REV controller | Highest-rate feedback remains on-device; robot sends trajectory/setpoint and limits |
| CTRE odometry and status signals | Vendor high-rate sampling | Timestamped history; nominal 250 Hz on CAN FD is an input rate, not proof of robot-loop performance |
| Robot control and arbitration | Fixed 20 ms period initially | A 10 ms period is permitted only after on-roboRIO jitter/overrun gates pass |
| Physics simulation | Fixed 1–4 ms integrator where needed | Multiple deterministic substeps per robot cycle; never variable wall-clock steps |
| Camera/network acquisition | IO adapters, possibly asynchronous | Timestamp and enqueue immutable observations; never mutate estimator/game state concurrently |
| Logging/dashboard publication | End of cycle | Loss/coalescing policy must not affect control |

The main robot loop is **soft real-time Java**, not a hard real-time operating system. Measure deadline misses, bound blocking calls, and put survival behavior in device limits and mechanism-specific safety responses.

## 3. The per-cycle data contract

The explicit runtime owns ordering. Mechanism `periodic()` methods must not independently choose a different order through `CommandScheduler` registration.

```text
0. BeginCycle
   cycleId++, capture replay clock/cycle start, clear only cycle-scoped caches

1. AcquireInputs
   sample environment + OI; refresh bounded CAN signal groups; drain vision/device queues
   freeze RawObservationBatch; log raw observations and acquisition metadata

2. EstimateState
   validate timestamps/freshness; fuse due observations in deterministic order
   update pose/mechanism/piece estimates; publish immutable RobotSnapshot

3. AssessSafety
   evaluate independent interlocks, faults, capabilities, power and collision state
   produce SafetyState and allowed operating envelope; do not write outputs

4. ProduceIntent
   run scheduler/commands and autonomous behavior evaluation
   commands submit intent candidates only; no actuator writes

5. Arbitrate
   resolve resource ownership atomically by priority
   produce one immutable GrantedIntentFrame plus a complete conflict/transfer trace

6. PlanAndControl
   evaluate trajectories, drive control, targeting and readiness from the same snapshot
   convert granted intents into proposed actuator requests

7. ResolveConstraints
   apply acceleration/current/traction/voltage limits and coupled-motion constraints
   apply safety projection and mechanism-specific fault responses

8. CommitOutputs
   validate finite values, units, granted owner and current cycle ID
   issue one request per actuator; retain intended/proposed/committed values for logging

9. Publish
   log decision trace, estimator integrity, safety transitions, output acknowledgements,
   stage durations and queue depths; publish a throttled live dashboard; flush NT if needed
```

### Scheduler integration

`CommandScheduler.run()` belongs in `ProduceIntent`, not around an uncontrolled collection of subsystem output writes.

- Subsystem input refresh and state estimation occur before the scheduler.
- Subsystem `periodic()` is presentation, compatibility glue, or empty. It must not produce a second hidden control pipeline.
- Default commands participate in intent production like every other command; they do not bypass arbitration.
- Path-following commands submit a path/trajectory intent. The path controller evaluates after arbitration using the cycle snapshot.

### Atomicity and same-cycle semantics

- All commands see the same `RobotSnapshot` and `SafetyState`.
- All candidates for cycle `N` are collected before ownership for cycle `N` is decided.
- Granted intents and controller outputs from cycle `N` are first consumed by control in cycle `N`; sensor effects caused by those outputs can only appear in later snapshots.
- A vision frame drained in cycle `N` may affect pose and targeting in cycle `N`, but never retroactively modify an earlier decision.
- A request issued by an event marker in the same cycle as driver scoring follows the same priority/ownership rules as any other conflict. Scheduler order is not a priority system.
- Output acknowledgements and device health observed in cycle `N+1` are associated with the request's cycle ID where hardware timing permits.
- A logical output batch is not falsely described as physically atomic. Device writes have bounded status handling; a failed write marks the batch incomplete, records which actuators were attempted, and drives the coupled-group fault response. An unacknowledged request is not treated as applied.

## 4. Snapshot, time, and freshness

### 4.1 Observation envelope

Every control-relevant value needs metadata, either individually or through a validated signal group:

```java
public record Observation<T>(
    T value,
    long sequence,
    double sourceTimestampSeconds,
    double receivedTimestampSeconds,
    Validity validity,
    String source) {}

public enum Validity {
  VALID, STALE, DISCONNECTED, INVALID, NOT_PRESENT, UNKNOWN
}
```

The exact API is flexible; the information is not. For a group of simultaneously refreshed motor signals, one sample timestamp/validity envelope may cover the group. `connected == true` alone does not mean current data is usable.

Required derived values for each consumer:

```text
age = decisionTimestamp - sourceTimestamp
transportLatency = receivedTimestamp - sourceTimestamp
fresh = validity == VALID && age >= -futureTolerance && age <= consumerMaxAge
```

A sensor can be fresh enough for logging but too old for shooting or closed-loop motion. Freshness limits therefore belong to the **consumer contract**, not one global timeout.

### 4.2 Time domains

- Use one logged replay-aware robot clock for decisions and durations.
- Preserve source timestamp epoch and units at each IO boundary.
- Convert camera/FPGA time to CTRE time exactly once at the estimator sink.
- Record measured latency compensation separately from timestamp conversion; they solve different problems.
- Reject or quarantine impossible future timestamps and stale frames. Log the reason.
- Never silently substitute `Timer.getFPGATimestamp()` in replay or a wall clock in simulation.

### 4.3 Robot snapshot

The snapshot contains at least:

- Cycle ID, decision timestamp, previous cycle timestamp and nominal period.
- Logged DS/mode/alliance/game message/match time and sampled controller controls.
- Drive pose, chassis speeds, module state, heading/rate, estimator covariance/integrity and source health.
- Mechanism position/velocity/current/temperature, feedback validity and active device limits.
- Piece/presence estimates with confidence and sensor provenance.
- Power state, brownout/current measurements and device connection health.
- Accepted/rejected vision observations and estimator events for this cycle.

It is immutable. Derived services may cache values keyed by `cycleId`, but a cache must include all inputs needed to reproduce the result.

### 4.4 Acquisition bounds

- CAN refreshes have explicit timeouts; no unbounded `waitForAll` or network call in the loop.
- Drain asynchronous observations in `(sourceTimestamp, sourceId, sequence)` order. Preserve every control-relevant frame unless a documented coalescing rule applies.
- If a queue overflows, increment/log a fault and define the estimator consequence. Never silently drop the oldest frame.
- Backlog processing has a deterministic work bound. Deferring optional debug frames is allowed; deferring safety inputs is not.

## 5. Intent arbitration

### 5.1 Requests and resources

A wanted-state enum is not an ownership model. All normal behavior submits an intent candidate:

```java
public record IntentRequest(
    long requestId,
    String ownerId,
    ResourceSet resources,
    IntentPayload payload,
    int priority) {}
```

Resources represent controllable authority, not hardware objects: for example `DRIVE_TRANSLATION`, `DRIVE_ROTATION`, `INTAKE`, `FEED`, `SHOOTER`, or `CLIMB`. A season defines the minimum useful set. Composite behaviors request all required resources atomically; partial acquisition is failure, not a partially running behavior.

The payload expresses intent (`score this solution`, `follow this trajectory`, `hold intake deployed`), not a vendor output. Mechanism control remains below arbitration.

`requestId` is assigned by the arbiter registry, never by the candidate: monotonically increasing at candidate registration, unique per owner, and stable across cycles and robot restarts. Candidates registered within one cycle receive distinct IDs in a deterministic registration order. An ID is never derived from candidate-list position, map iteration order, or callback accident — the tie-break in §5.3 depends on this stability.

### 5.2 Ownership and releases

- A command owns a resource only while it is the winning candidate for that resource in the current cycle. Ownership is recomputed every cycle; there is no standing grant that survives without a candidate.
- An ended, interrupted, or disabled command simply stops submitting. The resource is re-arbitrated in the next cycle — no release call is required, and no stale cleanup can overwrite the new grant.
- The commit path verifies the granted owner identity and cycle ID. A displaced or stale command cannot install `DEFAULT`, write outputs, or overwrite the current owner's request.
- Ownership transfers atomically across a composite resource set, and every transfer is logged with the displaced owner and the reason.
- When no candidate owns a resource, the fallback policy produces a defined idle/request-safe intent. Fallback is itself a candidate subject to arbitration, not an unowned write.
- Disable clears all ordinary ownership in one transaction. Device safety responses still execute.

### 5.3 Deterministic resolution algorithm

For each cycle:

1. Reject malformed or disabled candidates and log why.
2. Evaluate candidates in one global deterministic order: **published mode-specific priority**, then incumbency (the previous cycle's owner of a contested resource), then stable registered request ID. IDs cannot be assigned from candidate list insertion order; never depend on hash-map iteration or callback accident.
3. For each candidate, evaluate its complete resource set against the current provisional grants. A candidate takes a resource only from a strictly lower-priority incumbent; an equal-priority candidate cannot displace an incumbent. A denied displacement is logged with a reason.
4. Grant the complete resource set or deny the entire request. A higher-priority composite request must be able to displace all required lower-priority owners in one transaction; if the complete transfer is not possible, change nothing.
5. Evaluate fallback only for unowned resources.
6. Freeze and log the complete grant/deny/transfer trace before planning starts.

Equal-priority conflicts are normally incumbent-wins. If there is no incumbent, a stable request ID breaks the tie and raises a configuration warning; game-critical actions should instead have an explicitly designed priority.

### 5.4 Priority is policy, not an enum substitute

The initial normal-mode policy is:

| Tier | Examples | Rule |
| --- | --- | --- |
| Independent safety | collision, invalid feedback, hard limit, electrical protection | Not an intent; always constrains the winner |
| Manual protective override | operator e-stop-style mechanism stop, explicit eject/manual recovery | Highest ordinary intent; deliberately bounded and logged |
| Bounded automatic recovery | jam clear, tracking recovery, failed auto phase recovery | May displace normal actions only in enabled modes and within attempt/time budgets |
| Primary mode action | held driver score/intake or active autonomous phase | Mode policy decides whether driver input or auto is primary |
| Driver assistance | heading, alignment, speed shaping | Owns only resources explicitly granted; driver translation may remain separate |
| Background automation | spin-up preparation, stow, target acquisition | Never silently overtakes a primary action |
| Fallback | no owner | Safe game-level idle subject to independent safety |

Recovery does **not** universally outrank the driver. A manual protective override must be able to cancel it. In autonomous, an active recovery can outrank the interrupted phase only if the published mode policy assigns recovery the higher priority.

### 5.5 The motivating conflict, resolved

Given driver scoring, jam recovery, and an auto event marker in one cycle:

1. All three candidates are collected before a winner is selected.
2. Mode/priority policy chooses one owner for each contested resource. Composite scoring can fail atomically if recovery owns only a required feeder resource.
3. The old owner is displaced with a reason in the trace.
4. When its old command exits, it simply stops submitting; the commit path rejects its request because the grant names a different owner, so it cannot install `DEFAULT` over recovery or the marker.
5. If recovery ends and the held driver command is still active, it can re-acquire the resource in the next cycle's arbitration. Otherwise fallback or the marker's mode manager owns the resource according to policy.
6. Safety may still limit or prohibit the winning motion.

Every step appears in `Arbitration/<cycle>` logs, making surprising transitions inspectable rather than emergent.

## 6. Safety and physical constraint resolution

### 6.1 Independent safety authority

Safety consumes snapshots and proposed requests but does not depend on `GameCoordinator`, OI commands, auto commands, or the arbiter. It evaluates in this order:

1. Request validity: finite numbers, correct units/range, current cycle, valid owner.
2. Hardware-independent hard constraints: soft limits, direction interlocks, forbidden mechanism combinations.
3. Feedback validity: whether the requested closed-loop/hold action is legal with current sensors.
4. Coupled geometry: collision envelope and safe transition corridors.
5. Dynamic/electrical envelope: speed, acceleration, current, voltage, traction and thermal budgets.
6. Fault-specific degradation and lifecycle restrictions.

Safety may **modify, defer, or reject** a proposed request. Every modification records the original request, final request, limiting constraint and fault/interlock ID. A silent clamp is not sufficient diagnostics.

### 6.2 Mechanism-specific safe responses

`stop()` is not a universal safety specification. Each mechanism defines and validates responses such as:

| Response | Meaning | Required caution |
| --- | --- | --- |
| `COAST_NO_TORQUE` | Zero commanded output with coast neutral behavior | Can fall or backdrive; not generically safe |
| `BRAKE_NO_TORQUE` | Zero commanded output with neutral brake; dynamic braking may oppose motion | Verify controller and mechanical behavior |
| `ACTIVE_HOLD` | Closed-loop hold at a validated safe reference | Illegal if required feedback is stale/invalid; consider gravity and current |
| `CONTROLLED_STOP` | Feasible deceleration to rest, then configured hold/brake/coast | Needs valid feedback and enough time/space |
| `SAFE_RETREAT` | Constrained trajectory to a known safe region | Needs valid pose and collision-free path; otherwise do not move |
| `LIMIT_ONLY` | Reduced speed/current/operating region | Capability may continue in degraded mode |
| `NO_OUTPUT` | No request to a declared absent/nonphysical mechanism | Never use merely to silence a physical actuator; must not imply readiness |

For a gravity-loaded arm, active hold or controlled retreat may be safer than zero duty cycle. When its encoder is stale, active feedback hold is not automatically safe: stop trajectory generation, use the validated feedback-loss response, and prevent new motion until recovery conditions hold.

Disabled behavior is also mechanism-specific and rule-compliant. Independent/test mode cannot bypass hard limits or collision safety. Any deliberately relaxed test interlock requires an explicit test configuration, visible alert, restricted output, and is excluded from competition builds.

### 6.3 Layered enforcement

- IO/device layer: correct soft limits, current limits, neutral mode, limit switch wiring and request sanity.
- Runtime safety layer: cross-mechanism and data-validity decisions that one device cannot know.
- Motion planner: generates feasible references so safety projection is exceptional rather than the normal controller.
- Game layer: avoids impossible tasks and exposes recovery/manual controls, but has no override authority.

A motion planner and safety filter must use the same validated geometry/configuration source.

## 7. Fault and capability management

### 7.1 Fault specification

Every actionable fault is data-driven policy with executable code, not just an alert:

```text
Fault ID / scope / affected capabilities
Detection expression, validity requirements, debounce and clear expression
Severity: INFO | DEGRADE | DISABLE_CAPABILITY | SAFE_MECHANISM | SAFE_ROBOT
Latching behavior and reset authority
Allowed intents and required safe response
Maximum recovery attempts and total recovery time budget
Telemetry, driver message and test cases
```

Fault transitions use the replay clock and snapshot values. Reset requires the configured clear condition plus any required explicit operator/test acknowledgement. Code restart or disable does not silently clear a latched physical fault.

### 7.2 Capability-based degraded operation

Decisions consume capabilities such as `LOCALIZATION_CONFIDENCE`, `ARM_FEEDBACK`, `PIECE_PRESENCE`, `SHOOTING`, `VISION_HEADING`, and `DRIVE_TRACTION`. Each has `AVAILABLE`, `DEGRADED`, or `UNAVAILABLE` plus reasons and validity. A single disconnected device need not disable the whole robot.

| Condition | Required policy shape |
| --- | --- |
| One vision source disagrees | Reject/quarantine by innovation and integrity checks, not majority vote alone; continue with remaining sources while pose uncertainty permits; disable precision assists if integrity is insufficient |
| Arm encoder becomes stale while moving | Invalidate feedback immediately, stop generating new references, execute the configured feedback-loss response, prohibit scoring/motion until revalidation |
| Piece sensor missing | No autonomous presence/empty inference; auto-feed may be prohibited; an explicit timed operator shooting mode may remain if mechanically safe |
| Camera/Quest tracking lost | Mark that source invalid in the next control cycle; do not fuse stale poses; reacquire through jump/stability checks |
| Brownout/high current | Allocate finite current/torque budgets by configured function priority; shed optional loads before control-critical drive/steering |
| Main-loop overrun | Preserve acquisition, arbitration, safety and output; shed optional NT/debug work and raise an overrun fault |

These are required semantics; exact thresholds and whether a manual degraded mode is legal are season/mechanism configuration with tests.

### 7.3 Power as a shared constraint

Per-motor current limits are not a robot power budget. A central power allocator:

- Uses configured battery/PDP limits and measured voltage/current.
- Reserves essential steering and controlled-stop authority before optional loads.
- Allocates current/torque ceilings deterministically by priority and need.
- Prevents recovery or spin-up from consuming the entire budget at once.
- Logs requested versus granted budget and voltage-limited/shed reasons.
- Interacts with traction and acceleration limits before output commit.

## 8. Lifecycle and failure containment

- **Construction:** validate all configuration and resource declarations before enabling outputs. Do not move/zero mechanisms merely because objects were constructed.
- **Disabled:** continue input acquisition, estimation, health evaluation and logging; clear ordinary ownership; commit configured disabled responses.
- **Auto/teleop entry:** start a fresh arbitration pass, clear stale controller integrators/path overrides, seed only through a coordinated estimator reset transaction, and require explicit new intents.
- **Command interruption:** stop submitting its intent, cancel owned recovery/planning state, and never directly assign another behavior's wanted state.
- **Code restart:** reconstruct from configuration and observed hardware state; persistent faults stored externally require an explicit policy and cannot replace live validation.
- **Estimator reset/reseed:** atomic, logged, timestamped, and coordinated across drive/Quest/consumers. Individual vision sources cannot reset global pose independently.
- **Exceptions:** a behavior failure cannot skip safety/output commit. Catch at a defined runtime boundary, drop the failed owner's intent, enter its fault response, log the failure, and keep remaining capabilities alive where safe.

### 8.1 Independent liveness

The runtime records successful acquisition and output-commit heartbeats, but a monitor in the same process is diagnostic rather than independent protection against a process/main-loop failure. Supported device timeouts, neutral/disable behavior, and hardware limits provide the final containment layer where appropriate. Their actual behavior is validated for each mechanism; a stale device-side closed-loop request is not assumed safe merely because the Java loop stopped.

A heartbeat represents a successful control cycle, not a live helper thread. Background threads must not continue refreshing a device watchdog while control is stuck. Process kill, main-loop stall, CAN loss, restart, and optional-compute loss are required fault scenarios. Exact contracts and tests are defined in [07](07-pragmatic-autonomy-and-match-operations.md#2-independent-liveness-and-match-day-preflight).

### 8.2 Preflight and output arming

Preflight evaluates the current snapshot and deployed identity/config/calibration bundle and produces capability-specific `GREEN`, `YELLOW`, or `RED` findings. Safety consumes those findings when deciding which normal actions may arm. `RED` never suppresses acquisition, health reporting, or a configured safe response.

Preflight does not write actuators, and no construction-time check may move or zero a mechanism. Active diagnostics run only in disabled/test workflows with explicit energy controls. Continuous enabled checks are cheap and non-blocking. Begin with reporting-only integration and enable output gating only after its false-positive behavior and degraded-mode policy are validated; this does not relax existing hard limits or feedback-validity requirements.

## 9. Required decision trace and acceptance gates

Log at least:

```text
Runtime/<cycleId>/timestamps, stage durations, queue depths, overruns
Liveness/lastAcquireTimestamp, lastCommitTimestamp, heartbeatAge, restart events
Preflight/revision, overallStatus, capability-specific findings and acknowledgements
Snapshot/<source>/timestamp, age, validity, freshness failures
Intent/candidates, grants, denials, ownership transfers and reasons
Safety/<fault>/state, capability, interlock, original/final request, limiting constraint
Control/<mechanism>/reference, proposed request, final request, acknowledgement
Estimator/<source>/innovation, acceptance/quarantine/reset events, covariance/integrity
Power/requested, allocated, limited and shed current/torque
```

A runtime implementation is complete only when tests demonstrate:

- [ ] A command cannot read two different poses or mechanism positions in one cycle.
- [ ] No command or asynchronous callback can bypass arbitration/safety and write IO.
- [ ] Two requests arriving in one cycle produce the documented winner independent of scheduler insertion order.
- [ ] Stale writes, command interruption, ownership transfer and disable cannot overwrite the current owner.
- [ ] Composite resource acquisition is atomic.
- [ ] Every safety modification and fallback has a logged reason.
- [ ] Stale/disconnected/invalid feedback selects the tested mechanism-specific response.
- [ ] Collision, power and current constraints hold even for malicious/invalid game requests.
- [ ] Replaying the same observations/config produces the same grants, faults and control requests.
- [ ] On-robot timing meets the numerical budgets in the performance and verification specifications.
- [ ] Process/main-loop failure has demonstrated device/system-level containment, and preflight findings arm or degrade only their intended capabilities.
