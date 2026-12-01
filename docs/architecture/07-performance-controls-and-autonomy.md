# 07 — Performance, Controls, Estimation, and Autonomy

## 1. Objective

The competitive architecture is not the number of reusable classes. It is a measured system that converts intent into fast, accurate, reliable physical action under latency, limited power, imperfect sensing, and faults.

This document defines the performance layer and its release evidence. Use vendor estimators, static optimized paths, or simple controllers when measurements show they are best. Do not build a custom EKF, optimizer, or replanner for novelty. Every advanced component must beat a simpler baseline on robot-relevant metrics.

## 2. Performance contract

Every control feature specifies:

```text
Input snapshot and freshness requirements
Reference/goal and valid operating domain
Control law or planner, constraints, and deterministic work bound
Latency compensated and latency not compensated
Readiness and completion criteria
Fallback/degraded behavior
Accuracy, latency, success and timing distributions
Characterization data and validation scenario IDs
```

A boolean `atSetpoint` is not a complete readiness contract. Readiness should expose measured error, tolerance, stable time, predicted time-to-ready, confidence, and limiting reason.

### Initial robot-level release budgets

These are starting competition gates for a 20 ms robot loop, not claims about existing hardware. Tighten them from measurements. A change that loosens one requires an explicit engineering review and a recorded reason.

| Metric | Initial gate | Measurement boundary |
| --- | --- | --- |
| Main-loop CPU duration | p50 ≤ 4 ms; p95 ≤ 8 ms; p99 ≤ 12 ms | BeginCycle through Publish, real roboRIO |
| Main-loop overruns | < 0.1% of enabled cycles; no unexplained repeated bursts | Nominal 20 ms deadline |
| Loop-period jitter | absolute period error p99 ≤ 2 ms; p99.9 ≤ 5 ms, excluding explicitly logged DS startup/mode transitions | Actual BeginCycle timestamps, real roboRIO |
| Long control stall | No enabled stall > 100 ms; every stall has a cause | Runtime/watchdog plus log |
| Control-path allocation | No avoidable steady-state allocation; measured total ≤ 1 KiB/cycle p99 after warmup | BeginCycle through Commit; profiling plus allocation log |
| Heap stability | Post-GC live heap ≤ 60% of configured maximum; < 5% upward drift over 30-minute endurance run | Target JVM, repeated match workload |
| Joystick-to-granted-intent latency | p99 ≤ 25 ms | OI sample timestamp to grant timestamp |
| Joystick-to-output-request latency | p99 ≤ 40 ms | OI sample timestamp to device request commit |
| Vision algorithmic addition | p99 ≤ one control period beyond measured camera transport/processing | Frame receipt to estimator/control availability |
| Target calculation | p99 ≤ 2 ms; deterministic iteration cap | Snapshot in to complete solution |
| Control allocation | p99 ≤ 2 ms | Proposed requests through power/safety allocation |
| Decision replay | 100% cycle-equivalent decisions | Match/test corpus on pinned build/config |
| Logging backpressure | Zero control/decision-record drops; queue depth p99 < 50% capacity; overflow policy tested | WPILOG/NT queues during full-match and fault bursts |
| Communication headroom | CAN utilization p99 < 70% per bus; live NT below 50% of configured bandwidth budget | Worst validated match workload |
| Logging growth | Bounded queues; no sustained live heap growth | Full-match plus endurance runs |

Mechanism accuracy, spin-up, path error and auto time targets are established per physical design in `ControlPerformanceConfig`; no universal number may hide an unmeasured mechanism. Section 9 gives required baseline metrics and suggested starting targets.

## 3. Latency is part of the controls model

### 3.1 Measure the whole chain

For each important action, timestamp:

```text
physical event / controller sample
→ sensor exposure or device sample
→ source result timestamp
→ roboRIO receipt
→ estimator update
→ intent grant
→ controller reference
→ output commit
→ first measured physical response
```

Log both source and receipt timestamps. Report p50/p95/p99 and worst observed values, not only averages. Use external checks where possible: high-speed video for mechanism/shot events and device timestamps/status signals for output response. Software timestamps alone cannot prove physical latency.

### 3.2 Compensation

- Estimate total age at the intended actuation/effect time, not only camera latency.
- Compensate targeting with measured acquisition + transport + compute + actuation latency and projectile/piece time of flight.
- Use timestamped pose history to evaluate measurements at their sample time; do not paste an old camera pose onto the current robot.
- Bound extrapolation. If required extrapolation exceeds a configured limit or motion uncertainty is too high, degrade rather than inventing precision.
- Characterize command-to-motion delay separately for velocity, position and torque/current control. Feedforward and readiness prediction use the appropriate delay.
- Log compensated and uncompensated solutions so regression tests can identify whether error comes from dynamics or timing.

## 4. Drive and path control

### 4.1 State and reference

Drive control consumes a timestamped drive state: pose, robot/field velocity, module positions/angles, gyro rate, acceleration where trustworthy, and estimator integrity. A path/assist supplies continuous references where available:

```text
pose, chassis velocity, chassis acceleration, heading, angular velocity
+ allowed region / event window / terminal conditions
```

Discrete waypoint states are auto structure, not the underlying control reference.

### 4.2 Constraint-aware motion generation

The drive controller and trajectory generator account jointly for:

- Wheel and robot velocity/acceleration/jerk limits.
- Motor voltage, torque/current and thermal limits.
- Steering rate and module optimization while moving.
- Friction/traction limits and measured wheel slip.
- Robot footprint, game-field constraints and collision regions.
- Current power allocation shared with other mechanisms.

A per-wheel force request is limited by motor capability and an available friction envelope; independently saturating chassis translation and rotation is not enough. When demand is infeasible, scale through a documented policy that preserves the most important control objective (for example path normal correction or heading) and logs the limiting wheel/constraint.

Wheel-slip detection compares expected and measured module/chassis behavior with validity gating. Response is bounded torque/acceleration reduction and recovery, not an uncontrolled pose reset. Slip covariance or estimator trust may be degraded while slip is detected.

### 4.3 Tracking and driver assistance

- Use characterized feedforward plus feedback; identify translation, steering, rotation and coupled effects separately.
- Discretize/integrate references using the actual nominal control period and documented approximation; avoid arbitrary timing constants copied from another loop rate.
- Continuously update aim/drive assists from the same snapshot as mechanism control.
- Separate translation and rotation resource ownership so aim assist need not seize the driver's translation.
- Provide smooth handoff on assist acquisition/release: initialize from measured state, limit reference discontinuities, and clear integrators/overrides on exit.
- Expose predicted stopping distance and prohibited-zone approach where game geometry benefits.

### 4.4 Path following versus replanning

Static, optimized, well-characterized paths are the default. Add local replanning only if measured state changes or game objects make it beneficial. Any replanner must have:

- Deterministic iteration/time budget and a last-known feasible trajectory policy.
- Start from the current measured/reference state with continuity limits.
- Hard completion deadline and no allocation/unbounded search in the control loop.
- Clear reason logs and regression scenarios proving improvement over static fallback.

## 5. Mechanism and coupled-motion control

### 5.1 Mechanism contracts

Each controllable mechanism publishes:

```text
measured state + validity + derivatives
continuous target/reference and feasible motion constraints
position/velocity/torque error and limiting constraint
measured readiness window + predicted time-to-ready
thermal/current condition and available authority
safe response and degraded capabilities
```

- Use units at the mechanism boundary and characterized feedforward for gravity, friction, inertia and back-EMF as appropriate.
- Generate feasible position/velocity/acceleration references; do not repeatedly step a position PID across a large travel and call that trajectory control.
- Select control mode deliberately: torque/current for feed or launching dynamics, velocity for flywheels, position trajectories for mechanisms. Document device-loop tuning and units.
- Compensate battery voltage and allocated current without allowing nominal feedforward to defeat safety limits.
- Define readiness over an expected future event window. A shooter can be ready for the solution predicted at release, not merely close to a stale RPM target now.

### 5.2 Coupled motion

Represent geometrically interacting mechanisms as one plant for planning even if IO remains separate.

- Maintain a conservative collision model derived from the same geometry used by safety.
- Plan coordinated motion through safe corridors with velocity/acceleration/current constraints.
- Forbid invalid state pairs and unsafe transition paths, not just unsafe final setpoints.
- Schedule long motions early using predicted readiness and the active behavior's future needs.
- If no feasible transition exists, reject the intent with a reason; never independently clamp two mechanisms into a new collision.
- Validate the collision envelope with swept-volume simulation and slow physical checkout before speed optimization.

Unique mechanisms should have custom controllers. Reuse logging, observation, intent, safety and test contracts—not inheritance that forces every mechanism into roller/pivot/flywheel behavior.

## 6. Localization and estimator integrity

### 6.1 Measurement pipeline

All sources follow:

```text
timestamped observation
→ validity/freshness and physical plausibility
→ source-specific trust model
→ innovation/disagreement testing against pose history
→ fusion, quarantine, or rejection
→ post-fit integrity and uncertainty monitoring
```

The filter logs acceptance/rejection reason, innovation, covariance/trust used, age, and resulting estimator event. `delivered` is not `accepted`. If a vendor estimator does not expose acceptance or covariance, maintain an external integrity monitor and report only the diagnostics actually available; do not fabricate estimator internals or claim vendor acceptance.

### 6.2 Calibrated trust

- Fit camera/Quest/gyro/wheel noise models from stationary, straight, turning, slipping, single-tag, multi-tag and varying-distance datasets.
- Use tag count, geometry, ambiguity, range, incidence angle, motion and measured source health where they add predictive value.
- Validate that reported covariance/std-deviation corresponds to observed error; a numerically stable filter with overconfident covariance is still broken.
- Track innovations and normalized error distributions by source and regime. Detect calibration drift and mount changes.
- Do not blindly copy fixed std-deviations between cameras or robots.

### 6.3 Disagreement, loss, and recovery

- Use innovation and source integrity, not source count or majority vote alone. Two correlated cameras can be wrong together.
- Quarantine a persistently inconsistent source without destroying other localization capability.
- On tracking loss, invalidate immediately. Reacquisition requires fresh stable frames, plausible motion and a bounded pose jump; the first reacquired frame is not automatically high trust.
- If global pose integrity falls below a capability threshold, disable precision shooting/auto guarantees and enter the documented degraded mode while basic safe driving remains available when legal.
- Pose resets/reseeds are atomic logged transactions across all consumers. Preserve uncertainty and prevent an old queued frame from undoing a new seed.

### 6.4 Ground truth and error reporting

Maintain field-measured reference points and, where practical, an independent ground-truth method for test runs. Report translational/heading error by speed, turn rate, tag visibility and source set. Include recovery time after occlusion/tracking loss and the frequency/size of pose jumps.

## 7. Targeting and shot/task solutions

A continuously updated solution should include:

```text
target pose and future intercept time
required drive heading and mechanism references
time of flight and total compensated latency
valid domain and confidence
readiness window and limiting condition
convergence/failure reason and solver work count
```

For a moving shooter, solve intercept with robot translation, rotation, shooter offset, target motion if applicable, and characterized latency. Requirements:

- Fixed maximum iterations and convergence tolerance; deterministic failure behavior.
- Valid-range checks before maps are clamped for output. A clamped solution is not automatically a valid scoring solution.
- Finite checks and tests at zero speed, maximum speed, range boundaries, rotating robot, moving toward/away, and map discontinuities.
- Use derivatives/predicted readiness to coordinate release; firing because all booleans happened to be true in one coarse state is insufficient.
- Gate automatic release on pose/solution integrity and mechanism readiness at the predicted event. Manual degraded operation follows an explicit safety/game policy.
- Log each solution version/cycle ID consumed by each controller so a mechanism cannot act on a different cycle's target.

Generalize this pattern to non-shooter tasks: continuously estimate the task window and act when predicted physical state is inside it.

## 8. Autonomous behavior architecture

### 8.1 Explicit phase contract

An autonomous routine is a bounded behavior graph, not only a sequential list of paths and timeouts. Each phase defines:

```text
required resources and initial conditions
entry action and continuous intent
measured-state success condition
terminal condition and handoff continuity
soft deadline, hard deadline, and total auto time budget
failure classification and bounded recovery policy
abort/safe behavior and cleanup
expected duration and performance evidence
```

Nominal progression uses measured state (piece acquired, launch observed, pose inside window, mechanism ready), not nominal sleep durations. Time remains a deadline and diagnostic, not the primary evidence that a physical action succeeded.

### 8.2 Time and recovery budgets

- Every external wait has a deadline and explicit timeout outcome.
- Recovery has per-attempt and total attempt/time limits and consumes a shared phase/auto budget.
- A recovery may not restart the whole auto indefinitely or acquire unrelated resources without arbitration.
- Define `CONTINUE`, `SKIP`, `RETRY`, `SWITCH_ROUTE`, and `ABORT_TO_SAFE` outcomes explicitly.
- Timeout is not success unless the phase contract says the fallback action is valid.
- At auto end/disable, release owned tokens, clear global path overrides, and leave no latent persistent request.

### 8.3 Adaptive autonomy

Adapt only when expected value exceeds execution risk:

- Route/target changes consume current pose integrity, measured piece availability, remaining time and route feasibility.
- Replanning decisions are deterministic functions of logged inputs and configuration.
- Keep a known feasible fallback route. A planner failure follows it or aborts safely.
- Compare adaptive versus fixed versions on completion time and success distributions across a scenario corpus before competition selection.

### 8.4 Temporal scheduling of existing skills

Before adding route adaptation, remove measured dead time between existing drive and mechanism actions. A skill may expose expected duration, readiness lead time, deadlines, resource/capability needs, measured completion, and safe interruption behavior. An authored temporal template can then request intake deployment or shooter preparation before arrival while retaining measured readiness gates.

Temporal scheduling runs in ProduceIntent and submits ordinary candidates. It does not bypass arbitration, turn predicted readiness into physical readiness, or prove that overlapping motions are collision-free. Start with fixed lead times and a sequential fallback rather than a general planner. Replanning is event-driven and work-bounded; stale plans and delayed callbacks cannot survive preemption or disable.

Promote a temporal template only when it improves phase/cycle time or reliability on the same scenarios without increasing safety interventions or violating runtime gates. The complete minimum contract, fallback semantics, and tests are in [09](09-pragmatic-autonomy-and-match-operations.md#3-temporal-whole-robot-scheduling).

## 9. Required performance scorecard

Every release publishes distributions by robot, configuration, auto and scenario. Suggested initial physical-design targets below are starting points to be validated, not universal constants:

| Area | Required measurements | Suggested initial target |
| --- | --- | --- |
| Drive path tracking | cross-track RMS/p95/max, heading RMS/p95, terminal error, saturation/slip | At design speed: cross-track RMS ≤ 0.04 m, p95 ≤ 0.08 m; heading RMS ≤ 1.5° |
| Drive response | joystick-to-request, reference-to-measured response, stopping distance | Meet Section 2 latency gates; stopping envelope matches model within 10% |
| Pose | translation/heading error, innovation, jump rate, loss detection and recovery | Loss rejected next cycle; no uncommanded pose jump beyond configured safety envelope |
| Flywheel/velocity mechanism | 10–90% spin-up, recovery after launch, steady-state error, readiness false-positive rate | Report p50/p95/p99; zero uncommanded readiness during invalid feedback |
| Position mechanism | move time, overshoot, settling, steady error, current/temperature, feedback-loss response | No travel/collision violation; settling error inside task window |
| Targeting | solver time/iterations/failures, intercept error, latency residual | p99 ≤ 2 ms; bounded iterations; zero invalid-domain auto releases |
| Autonomous | phase and total duration, measured-trigger success, recovery count/outcome | Every selected routine fits auto budget with measured reserve; no unbounded phase |
| Reliability | faults by type, degraded-mode success, overrun and queue-drop rates | Full-match/endurance run without unexplained decision/output discontinuity |

### Competitive comparison

For each major improvement, retain a baseline and compare:

```text
success rate and failure severity
p50/p95/p99 completion time
accuracy and energy/current cost
control-loop timing and allocation cost
recovery behavior under injected faults
```

Promote the simpler system unless the complex one demonstrates a material improvement without violating reliability/timing gates.

## 10. Performance backlog priorities

1. Close timing/freshness instrumentation and establish honest baselines.
2. Characterize drive, mechanisms, actuation latency and estimator sources.
3. Remove avoidable motion discontinuities and readiness false positives.
4. Add shared power/traction/collision constraints and validate degraded behavior.
5. Optimize auto phase transitions and recovery using measured-state triggers.
6. Add continuous targeting/readiness prediction where it improves scoring throughput.
7. Evaluate replanning or advanced estimators only against recorded scenarios that expose limitations of the simpler baseline.

New abstraction is not a backlog item unless it removes measured duplication while preserving these contracts.
