# 05 — Performance, Controls, Estimation, and Autonomy

## 1. Objective

A competitive architecture is a measured system that converts intent into fast, accurate, reliable
physical action under latency, limited power, imperfect sensing and faults. Use vendor estimators,
static optimized paths or simple controllers where measurements show they win: every advanced component
must beat a simpler baseline on robot-relevant metrics.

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

A boolean `atSetpoint` is not a complete readiness contract: readiness exposes measured error,
tolerance, stable time, predicted time-to-ready, confidence and limiting reason.

### The runtime numbers worth writing down

For a 20 ms loop on a real roboRIO two numbers are worth tracking; an unmeasured gate is worse than no
gate ([00 §5](00-codebase-tier-map.md#5-expiry-and-retirement-rule)).

| Metric | Starting value | Measurement boundary |
| --- | --- | --- |
| Main-loop CPU duration | p50 ≤ 6 ms; p95 ≤ 10 ms; p99 ≤ 18 ms | BeginCycle through Publish |
| Main-loop overruns | < 0.5% of enabled cycles; no unexplained repeated bursts | Nominal 20 ms deadline |

These are starting values, not measurements: replace them with what this robot shows, and treat a
loosening as a decision you can explain to a teammate in one sentence. Both are reported, not gated
([06 §7.3](06-verification-replay-and-release.md#73-measured-numbers-are-reported-not-gated)).

**Read the p99 carefully.** It includes whatever logging, NT publication and garbage collection happen
in that cycle, and a Java GC pause of tens of milliseconds on a roboRIO is normal JVM behavior, not a
defect you can design away. Report p50/p95/p99/max with and without GC pauses attributed (the log has
the pause events), and judge the architecture by p50/p95 and by the overrun rate excluding GC. A
number that assumes a pause-free JVM is not a target — it is a wish, and it pushes people into
preallocating everything, which is the wrong trade. Small per-cycle allocations are normal; what
shows up is unbounded growth (a new buffer, log key or collection per cycle) and that is worth
avoiding locally.

Everything else — jitter, GC pauses, joystick-to-output latency, CAN utilization, log growth, heap drift,
queue depth — is worth looking at **when you suspect it**, which is what
[06 §6](06-verification-replay-and-release.md#6-performance-verification) is for. Cached vendor requests
and reused AutoLogged inputs are normal practice
([01 §3.1](01-core-framework-spec.md#31-three-layers)); there is no per-cycle allocation rule, and a few
small objects per cycle are not a defect. Mechanism accuracy, spin-up, path error and auto time live per
physical design in `ControlPerformanceConfig`; no universal number may hide an unmeasured mechanism. §9
lists what to measure.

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

Log source and receipt timestamps; report p50/p95/p99 and worst observed, not only averages. Use
external checks where possible: high-speed video for mechanism/shot events, device
timestamps/status signals for output response. Software timestamps alone cannot prove physical latency.

### 3.2 Compensation

- Estimate total age at the intended actuation/effect time, not only camera latency: compensate
  targeting with measured acquisition + transport + compute + actuation latency and projectile/piece
  time of flight.
- Use timestamped pose history to evaluate measurements at their sample time; do not paste an old
  camera pose onto the current robot.
- Bound extrapolation: if required extrapolation exceeds a configured limit or motion uncertainty is
  too high, degrade rather than inventing precision.
- Characterize command-to-motion delay separately for velocity, position and torque/current control;
  feedforward and readiness prediction use the appropriate delay.
- Log compensated and uncompensated solutions so regression tests can tell dynamics error from timing
  error.

## 4. Drive and path control

### 4.1 State and reference

Drive control consumes a timestamped drive state: pose, robot/field velocity, module positions/angles,
gyro rate, acceleration where trustworthy, and estimator integrity. A path/assist supplies continuous
references where available:

```text
pose, chassis velocity, chassis acceleration, heading, angular velocity
+ allowed region / event window / terminal conditions
```

Discrete waypoint states are auto structure, not the control reference.

### 4.2 Constraint-aware motion generation

Drive controller and trajectory generator account jointly for wheel/robot velocity, acceleration and
jerk limits; motor voltage, torque/current and thermal limits; steering rate and module optimization
while moving; friction/traction limits and measured wheel slip; robot footprint, field constraints and
collision regions; and configured per-motor limits with the brownout shed order
([04 §7.3](04-deterministic-runtime-arbitration-and-safety.md#73-power-as-a-shared-constraint)).

Saturate the whole chassis request against the configured velocity, acceleration and current limits
before commit and log which limit bound it. A per-wheel force request limited jointly by motor
capability and a friction envelope is **not required** until a logged run at the grip limit shows the
configured limits losing path or heading
([06 §1.1](06-verification-replay-and-release.md#11-what-is-deliberately-not-required)).

Wheel-slip detection compares expected and measured module/chassis behavior with validity gating.
Response is bounded torque/acceleration reduction and recovery, not an uncontrolled pose reset; slip
covariance or estimator trust may degrade while slip is detected.

### 4.3 Tracking and driver assistance

- Characterized feedforward plus feedback; identify translation, steering, rotation and coupled effects
  separately.
- Discretize/integrate references using the actual nominal control period, never timing constants
  copied from another loop rate.
- Update aim/drive assists continuously from the same snapshot as mechanism control, with separate
  translation and rotation resource ownership so aim assist need not seize the driver's translation.
- Smooth handoff on assist acquisition/release: initialize from measured state, limit reference
  discontinuities, clear integrators and overrides on exit.
- Expose predicted stopping distance and prohibited-zone approach where game geometry benefits.

### 4.4 Path following versus replanning

Static, optimized, well-characterized paths are the default; add local replanning only if measured
state changes or game objects make it beneficial. Any replanner has a deterministic iteration/time
budget, a last-known feasible trajectory policy, a continuity-limited start from the current
measured/reference state, a hard completion deadline with no allocation or unbounded search in the
control loop, and a logged reason plus regression scenarios proving improvement over the static
fallback.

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

- Units at the mechanism boundary; characterized feedforward for gravity, friction, inertia and
  back-EMF as appropriate.
- Generate feasible position/velocity/acceleration references; do not repeatedly step a position PID
  across a large travel and call that trajectory control.
- Select control mode deliberately — torque/current for feed or launching dynamics, velocity for
  flywheels, position trajectories for mechanisms — and document device-loop tuning and units.
- Compensate battery voltage and the current headroom your limits allow, without letting nominal
  feedforward defeat a safety limit.
- Define readiness over an expected future event window: a shooter is ready for the solution predicted
  at release, not merely close to a stale RPM target now.

### 5.2 Coupled motion

Mechanisms that can physically interfere need a shared safety fact, not a shared planner.

- Derive the interlock from the validated geometry configuration safety already uses: one source of
  truth for "may these two positions coexist".
- Forbid invalid **pairs and transitions** with an explicit table (`arm lower while elevator above X`),
  evaluated in `Constrain` after arbitration; a rejected intent logs the pair and the reason.
- Clamp every target to travel limits inside the mechanism
  ([02 §4](02-subsystem-and-vision-blueprints.md#4-position-controlled-pivot-template)); that cheap
  half covers the common failure of a target outside the legal band.
- Sequence long motions in the behavior that owns both
  ([§8.2](#82-time-and-recovery-budgets), [§8.4](#84-lead-time-over-existing-skills)), so interference
  is avoided by ordering rather than resolved inside a 20 ms loop.

A costmap or searched corridor planner, swept-volume acceptance evidence and "no feasible transition"
rejection logic are **not required**: build them only after a measured near-miss the interlock table
could not express.

Unique mechanisms should have custom controllers: reuse logging, observation, intent, safety and test
contracts, not inheritance that forces every mechanism into roller/pivot/flywheel behavior.

## 6. Localization and estimator integrity

### 6.1 Measurement pipeline

All sources follow:

```text
timestamped observation
→ validity/freshness and physical plausibility
→ distance-based standard deviation (§6.2)
→ fusion or rejection
```

The filter logs its own decision (accepted or rejected, with the reason), the age and the standard
deviation it used; that decision is *forwarded*, not accepted. `delivered` is not `forwarded` and
`forwarded` is not `accepted`: acceptance inside a vendor estimator is not observable unless the vendor
exposes it, so report only the diagnostics actually available — never fabricate an acceptance count,
estimator internals or vendor covariance. Innovation gating against pose history and post-fit integrity
monitoring are optional: add them when a logged rejection pattern causes a real problem.

### 6.2 Calibrated trust

- One standard deviation per source, from a tape-measure sweep over several ranges (three or more) at
  the real mounting position. Build the curve from some of the ranges and check it against the ranges
  held out of the fit: a curve fitted and graded on the same three points proves nothing. Budget a few
  hours per camera including mounting and validation, not one hour.
- Distance is the main term; add tag count, ambiguity, incidence angle or motion terms when error at a
  held-out range (or a turning robot) says the distance curve is wrong.
- Retune a source after a mount change. Never copy standard deviations between cameras or robots.
- Full regime datasets (stationary / straight / turning / slipping / varying distance) are a research
  task, not a release gate; run them when a specific accuracy question needs them.

### 6.3 Loss, rejection, and recovery

- Reject a measurement that fails validity, freshness or plausibility and log the reason. Source count
  or majority vote is not evidence — two correlated cameras can be wrong together, so a disagreeing
  source is rejected on its own merits.
- On tracking loss, invalidate immediately. Reacquisition requires fresh stable frames and a bounded
  pose jump; the first reacquired frame is not automatically high trust.
- If global pose integrity falls below a capability threshold, disable precision shooting/auto
  guarantees and enter the documented degraded mode while basic safe driving remains available when
  legal.
- Pose resets/reseeds are atomic logged transactions across all consumers; preserve uncertainty and
  prevent an old queued frame from undoing a new seed.
- Persistent per-source quarantine is optional: build it when logged innovations show a source wrong
  often enough to matter.

### 6.4 Ground truth and error reporting

Maintain field-measured reference points and, where practical, an independent ground-truth method for
test runs. Report translational/heading error by speed, turn rate, tag visibility and source set,
including recovery time after occlusion/tracking loss and the frequency/size of pose jumps.

## 7. Targeting and shot/task solutions

A continuously updated solution includes:

```text
target pose and future intercept time
required drive heading and mechanism references
time of flight and total compensated latency
valid domain and confidence
readiness window and limiting condition
convergence/failure reason and solver work count
```

For a moving shooter, solve intercept with robot translation, rotation, shooter offset, target motion
if applicable, and characterized latency.

- Fixed maximum iterations and convergence tolerance with deterministic failure behavior.
- Valid-range checks before maps are clamped for output: a clamped solution is not automatically a valid
  scoring solution.
- Finite checks and tests at zero speed, maximum speed, range boundaries, rotating robot, moving
  toward/away, and map discontinuities.
- Use derivatives/predicted readiness to coordinate release; firing because all booleans happened to be
  true in one coarse state is insufficient.
- Gate automatic release on pose/solution integrity and mechanism readiness at the predicted event;
  manual degraded operation follows an explicit safety/game policy.
- Log each solution version/cycle ID consumed by each controller so a mechanism cannot act on a
  different cycle's target.

Generalize the pattern to non-shooter tasks: continuously estimate the task window and act when
predicted physical state is inside it.

## 8. Autonomous behavior architecture

### 8.1 Explicit phase contract

An autonomous routine is a bounded behavior graph, not only a sequential list of paths and timeouts.
Each phase defines:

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

Nominal progression uses measured state (piece acquired, launch observed, pose inside window, mechanism
ready), not nominal sleep durations; time remains a deadline and diagnostic, not the primary evidence
that a physical action succeeded.

### 8.2 Time and recovery budgets

- Every external wait has a deadline and explicit timeout outcome; timeout is not success unless the
  phase contract says the fallback action is valid.
- Recovery has per-attempt and total attempt/time limits and consumes a shared phase/auto budget; it may
  not restart the whole auto indefinitely or acquire unrelated resources without arbitration.
- Define `CONTINUE`, `SKIP`, `RETRY`, `SWITCH_ROUTE` and `ABORT_TO_SAFE` outcomes explicitly.
- At auto end/disable, release owned tokens, clear global path overrides, and leave no latent
  persistent request.

### 8.3 Adaptive autonomy

Adapt only when expected value exceeds execution risk: route/target changes consume current pose
integrity, measured piece availability, remaining time and route feasibility; replanning decisions are
deterministic functions of logged inputs and configuration; keep a known feasible fallback route, and a
planner failure follows it or aborts safely. Compare adaptive versus fixed versions on completion time
and success across a few recorded runs before competition selection.

### 8.4 Lead time over existing skills

Before adding route adaptation, remove measured dead time between existing drive and mechanism actions:
start the intake before arrival and spin up before the shot. That is a handful of lead-time constants
inside the command composition that already exists (`alongWith`, `andThen`, and a replay-clock deadline
for the bounded wait — see `03 §5`), not a new scheduler.

- A predicted lead time schedules a request; it never becomes permission to fire, feed or declare
  acquisition. Physical transitions still require measured readiness.
- A background preparation request is an ordinary candidate: it cannot seize the driver's translation or
  ignore a protective override, and it is cancelled when its phase ends.

A whole-robot temporal scheduler across skills is a later, separately justified step with deterministic
order and a sequential fallback; a scheduler search, plan-versioning system or general skill framework is
not part of this architecture.

## 9. Required performance scorecard

Measure these when tuning, characterizing or investigating — not on every release. Targets live in
`ControlPerformanceConfig` next to the characterization data that justifies them.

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

When considering replacing something that works, keep a baseline and state in two lines what changed:
success rate, p50/p95 completion time, and whether timing, safety interventions or faults regressed.
Promote the simpler system unless the complex one wins on something you can point at.
