# 05 — Performance, Controls, Estimation, and Autonomy

## 1. Objective

The competitive architecture is not the number of reusable classes. It is a measured system that converts intent into fast, accurate, reliable physical action under latency, limited power, imperfect sensing, and faults.

This document defines the performance layer and its release evidence. Use vendor estimators, static optimized paths, or simple controllers when measurements show they are best. Every advanced component must beat a simpler baseline on robot-relevant metrics.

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

### The three runtime gates worth writing down

For a 20 ms loop on a real roboRIO, three numbers are worth gating. Everything else on this page was
previously a budget table with a provenance column; that table is gone because nobody re-measures
sixteen numbers, and an unmeasured gate is worse than no gate ([00 §5](00-codebase-tier-map.md#5-expiry-and-retirement-rule)).

| Metric | Starting gate | Measurement boundary |
| --- | --- | --- |
| Main-loop CPU duration | p50 ≤ 4 ms; p95 ≤ 8 ms; p99 ≤ 12 ms | BeginCycle through Publish |
| Main-loop overruns | < 0.1% of enabled cycles; no unexplained repeated bursts | Nominal 20 ms deadline |
| Steady-state control-path allocation | No avoidable allocation; ≤ 1 KiB/cycle p99 after warmup | Acquire through Commit |

These are starting values, not measurements. Replace them with what this robot shows, and treat a
loosening as a decision you can explain to a teammate in one sentence — not a record anyone audits.

The allocation gate covers **new object graphs**: the frozen cycle inputs are built into holders that
are reused every cycle ([04 §4.3](04-deterministic-runtime-arbitration-and-safety.md#43-frozen-cycle-inputs)),
so "immutable per-cycle inputs" and "no per-cycle allocation" are not in conflict. Boxing, lambda
capture and temporary collections in the control path are what the gate is looking for.

Everything measured but not gated — jitter, joystick-to-output latency, CAN utilization, log growth,
heap drift, queue depth — is worth looking at **when you suspect it**, which is what
[06 §6](06-verification-replay-and-release.md#6-performance-verification) is for.

Mechanism accuracy, spin-up, path error and auto time are set per physical design in
`ControlPerformanceConfig`; no universal number may hide an unmeasured mechanism. §9 lists what to
measure.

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
- Configured per-motor limits and the brownout shed order ([04 §7.3](04-deterministic-runtime-arbitration-and-safety.md#73-power-as-a-shared-constraint)).

Saturate the whole chassis request against the configured velocity, acceleration and current limits
before commit and log which limit bound it. A per-wheel force request limited jointly by motor
capability and an available friction envelope, with a documented scaling policy that preserves the
most important control objective when demand is infeasible, is **not required** until a logged run at
the grip limit shows the configured limit set losing path or heading
([06 §1.1](06-verification-replay-and-release.md#11-what-is-deliberately-not-required)).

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
- Compensate battery voltage and the current headroom your limits allow, without letting nominal
  feedforward defeat a safety limit.
- Define readiness over an expected future event window. A shooter can be ready for the solution predicted at release, not merely close to a stale RPM target now.

### 5.2 Coupled motion

Mechanisms that can physically interfere need a shared safety fact, not a shared planner.

- Derive the interlock from the same validated geometry configuration safety already uses, so there
  is one source of truth for "may these two positions coexist".
- Forbid invalid **pairs and transitions** with an explicit table (`arm lower while elevator above X`),
  evaluated in `Constrain` after arbitration. A rejected intent logs the pair and the reason.
- Clamp every target to travel limits inside the mechanism ([02 §4](02-subsystem-and-vision-blueprints.md#4-position-controlled-pivot-template)).
  That cheap half covers the common failure: a target outside the legal band.
- Sequence long motions in the behavior that owns both ([§8.2](#82-time-and-recovery-budgets),
  [§8.4](#84-lead-time-over-existing-skills)),
  so interference is avoided by ordering rather than resolved inside a 20 ms loop.

A costmap or searched corridor planner, swept-volume acceptance evidence, and "no feasible
transition" rejection logic are **not required**. Build them only after a measured near-miss that the
interlock table could not express, and keep the table as the fallback path either way.

Unique mechanisms should have custom controllers. Reuse logging, observation, intent, safety and test
contracts — not inheritance that forces every mechanism into roller/pivot/flywheel behavior.

## 6. Localization and estimator integrity

### 6.1 Measurement pipeline

All sources follow:

```text
timestamped observation
→ validity/freshness and physical plausibility
→ source-specific trust model
→ innovation/disagreement testing against pose history
→ fusion or rejection
→ post-fit integrity and uncertainty monitoring
```

The filter logs acceptance/rejection reason, innovation, covariance/trust used, age, and resulting estimator event. `delivered` is not `accepted`. If a vendor estimator does not expose acceptance or covariance, maintain an external integrity monitor and report only the diagnostics actually available; do not fabricate estimator internals or claim vendor acceptance.

### 6.2 Calibrated trust

- Start with one standard deviation per source, from a distance sweep at three ranges against a tape
  measure. That is about an hour per camera and covers most of the value.
- Distance is the main term. Add tag count, ambiguity, incidence angle or motion terms only when
  measured error says the distance curve is wrong.
- Check that reported covariance is the same order of magnitude as observed error. A numerically stable
  filter with overconfident covariance is still broken.
- Retune a source after a mount change. Never copy std deviations between cameras or robots.
- Full regime datasets (stationary / straight / turning / slipping / varying distance) are a research
  task, not a release gate. Run them when a specific accuracy question needs them.

### 6.3 Loss, rejection, and recovery

- Reject a measurement that fails validity, freshness or plausibility, and log the reason. Source count
  or majority vote is not evidence: two correlated cameras can be wrong together, so a disagreeing
  source is rejected on its own merits.
- On tracking loss, invalidate immediately. Reacquisition requires fresh stable frames and a bounded
  pose jump; the first reacquired frame is not automatically high trust.
- If global pose integrity falls below a capability threshold, disable precision shooting/auto guarantees and enter the documented degraded mode while basic safe driving remains available when legal.
- Pose resets/reseeds are atomic logged transactions across all consumers. Preserve uncertainty and prevent an old queued frame from undoing a new seed.
- Persistent per-source quarantine is optional. Build it when logged innovations show a source that is
  wrong often enough to matter, not because a source could in principle disagree.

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
- Compare adaptive versus fixed versions on completion time and success across a few recorded runs
  before competition selection.

### 8.4 Lead time over existing skills

Before adding route adaptation, remove measured dead time between existing drive and mechanism actions:
start the intake before arrival and spin up before the shot, rather than waiting for one to finish.
That is a handful of lead-time constants inside the command composition that already exists
(`deadlineFor`, `alongWith`, `andThen`) — deploy the intake earlier in the sequence instead of
building a scheduler.

Two rules keep it honest:

- A predicted lead time schedules a request; it never converts into permission to fire, feed or
  declare acquisition. Physical transitions still require measured readiness.
- A background preparation request is an ordinary candidate: it cannot seize the driver's translation
  or ignore a protective override, and it is cancelled when its phase ends.

A whole-robot temporal scheduler that chooses start times across skills is a later, separately
justified step with a deterministic order and a sequential fallback. A scheduler search, a
plan-versioning system or a general skill framework is not part of this architecture until measured
idle time survives the composition fix above.

## 9. Required performance scorecard

Measure these when you are tuning, characterizing, or investigating — not on every release. Targets
live in `ControlPerformanceConfig` next to the characterization data that justifies them.

| Area | Required measurements |
| --- | --- |
| Drive path tracking | cross-track RMS/p95/max, heading RMS/p95, terminal error, saturation/slip |
| Drive response | joystick-to-request, reference-to-measured response, stopping distance |
| Pose | translation/heading error, innovation, jump rate, loss detection and recovery |
| Flywheel/velocity mechanism | 10–90% spin-up, recovery after launch, steady-state error |
| Position mechanism | move time, overshoot, settling, steady error, current/temperature, feedback-loss response |
| Targeting | solver time/iterations/failures, intercept error, latency residual |
| Autonomous | phase and total duration, measured-trigger success, recovery count/outcome |
| Reliability | faults by type, degraded-mode success, overrun and queue-drop rates |

### Competitive comparison

When you consider replacing something that already works, keep a baseline and say what changed in one
or two lines: success rate, p50/p95 completion time, and whether timing, safety interventions or
faults regressed. Promote the simpler system unless the complex one wins on something you can point
at. No formal statistical protocol is required to make that call.
