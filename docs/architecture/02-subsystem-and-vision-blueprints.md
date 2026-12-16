# 02 — Mechanism, Vision, and Physical-Control Blueprints

The reusable value here is the physical contract: units, timestamped validity, control/readiness
semantics, independent safety and verification. Copyable Java skeletons live under
[`../../templates/`](../../templates/); they are secondary to this specification. Cross-cutting
requirements are in [04](04-deterministic-runtime-arbitration-and-safety.md) and
[05](05-performance-controls-and-autonomy.md).

Do not force a unique mechanism into a generic state machine: use a custom controller with the same
observation, intent, safety, trace and test contracts.

## 1. Standard mechanism anatomy

Four files are the core of a mechanism; sim, no-op and visualizer adapters only when the mechanism is
simulated, absent, or actually watched:

```text
mechanisms/<name>/
  <Name>.java                 state, readiness, commands; no vendor imports      (required)
  <Name>IO.java               output contract + @AutoLog inputs                 (required)
  <Name>IO<Robot>.java        physical CTRE/REV implementation                 (required)
  <Name>Config.java           IDs, geometry, limits, gains, setpoints           (required)
  <Name>IOSim.java            physics/controller simulation                    (when simulated)
  <Name>IONoop.java           absent-hardware implementation                   (when absent)
  <Name>Visualizer.java       optional Mechanism2d presentation only           (optional)
```

Ship only what a design needs: without simulation, the IO split, config and limits are enough. The
generic roller/flywheel/pivot bases under `templates/` are starting points for those shapes, not a
required class per mechanism kind.

### Runtime-participating lifecycle

Mechanisms participate in the four runtime stages of
[04 §3](04-deterministic-runtime-arbitration-and-safety.md#3-the-per-cycle-data-contract) and nothing
more:

```text
Acquire:   io.updateInputs(inputs) with timestamp/validity; compute measured state, readiness,
           jam/stall evidence; contribute the frozen mechanism state; process the raw log
Decide:    a coordinated owner submits/renews intent; a mechanism normally submits nothing
Constrain: the granted target becomes a feasible continuous reference, then limits/safety project it
Commit:    one actuator write with cycle/owner/safety provenance, plus its logging
```

Lifecycle hooks (`onDisable`) sit outside the stage list: disable invalidates ordinary ownership and
applies the configured safe response. Jam detection and other timers update in `Acquire` and are logged
as cached results.

### Wanted versus internal states

- **Wanted:** externally requested behavior (`IDLE`, `RUNNING`, `HOLDING_POSITION`).
- **Internal:** sensed execution phase (`OFF`, `MOVING`, `AT_SETPOINT`, `RECOVERING`, `FAULTED`).

Do not duplicate the two enums unless the mechanism is simple. `AT_SETPOINT` requires measured or
debounced feedback; no-op or disconnected IO must not fabricate physical readiness.

### Control ownership

Coordinated and independent tuning modes make ownership explicit:

| Mode | Wanted-state writer | Output writer | Intended use |
| --- | --- | --- | --- |
| Coordinated | Intent arbiter grants resource ownership | Runtime control/output pipeline | Auto and teleop competition |
| Independent | Restricted test owner through same arbiter | Runtime control/output pipeline with hard safety | Test mode only |
| Disabled | Lifecycle clears ordinary ownership | Mechanism-specific safe response | Disabled |

- A higher-priority owner displaces a lower-priority one next cycle; stale cleanup cannot change the
  new owner, because cleanup only stops submitting
  ([04 §5.2](04-deterministic-runtime-arbitration-and-safety.md#52-ownership-and-releases)).
- Independent mode revokes coordinated ownership on entry and direct-control ownership on exit, and
  cannot bypass hard travel, collision, validity or electrical safety.
- Direct-output requests have finite scope and validated exit responses; a persistent device-side
  closed loop is explicitly owned and cleaned up.
- Disable applies a validated response per mechanism — brake, coast, controlled stop or active hold,
  not universally zero duty cycle.

## 2. Roller/indexer template

**Use for:** intake rollers, hopper rollers, indexers, conveyors, simple feeders.

**Contract:** inputs extend the shared contract in
[01 §3.2](01-core-framework-spec.md#32-minimum-motor-input-contract); only the multi-motor delta is
shown:

```java
public interface RollerIO extends StateMachineSubsystemIO<RollerIOInputsAutoLogged> {
  @AutoLog
  public static class RollerIOInputs {
    // Delta from 01 §3.2: connected and the measured fields are per-motor
    // arrays (velocityRPM in RPM units); sequence/timestamp/validity still
    // required on every update.
    public boolean[] connected = new boolean[] {false};
    public double[] velocityRPM = new double[] {Double.NaN};
  }

  void setDutyCycle(double dutyCycle);
  void setVelocityRPM(double rpm);
  void applySafeResponse(SafeResponse response); // explicit coast/brake/hold semantics
}
```

**Subsystem responsibilities:**

- States such as `IDLE`, `RUNNING`, `REVERSING`; optional `UNJAMMING` belongs in a separate
  game/mechanism recovery policy.
- Configures forward/reverse RPM or duty cycle and at-speed tolerance.
- Exposes intent-producing `runCommand`, `reverseCommand`, `stopCommand` and snapshot-derived
  `atSpeed(rpm, tolerance)`, naming no game piece and bypassing no arbitration.
- Jam detection from a snapshot of current/velocity with one replay-aware timer, returning a `JAMMED`
  status; the game decides whether and how often to reverse.
- One or several motors with independent health: followers sharing a shaft may check velocity on the
  leader, but disconnect alerts cover every motor.

**Do not embed** game-piece assist/prevent-jam modes, unjam attempts or robot-type switches; inject a
control config.

**Tests:** state→correct setpoint, configured safe response on end/disable, jam after the exact debounce
duration, jam recovery, retry cap in game policy, no-op safety, real/sim units.

## 3. Velocity flywheel template

**Use for:** shooter flywheels and other high-inertia velocity mechanisms.

`FlywheelIO` provides the three-mode contract plus direct test control:

- `setSpinupVelocityControl(rpm)` — aggressive acceleration;
- `setHoldVelocityControl(rpm)` — bounded/smooth holding;
- `setCoastVelocityControl(rpm)` — low-power or PID hold;
- `setDutyCycle(duty)` — restricted direct test control; shutdown uses an explicit configured safe
  response.

Retain the state shape when appropriate:

```text
OFF → SPINNING_UP → AT_SETPOINT → RECOVERING → AT_SETPOINT
                           │             │
                           │             └→ UNDER_SPEED on sustained drop
                           └→ inferred launch edge
```

Annual configuration: target RPM supplier and valid range; velocity tolerance and debounce durations;
spinup/hold/coast controller mapping and gains; motor count, inversion, gearing, current/torque limits;
and whether velocity dips are a valid launch sensor — if not, use a real beam-break or time-of-flight
sensor.

Coast behavior belongs in the mechanism config, not a robot-type switch. If simulation maps several
velocity modes to one PID request, unit-test launch/recovery logic separately and document that the
controller dynamics are not equivalent.

**Readiness outputs:** `targetRPM`, measured RPM per motor, tolerance, `atSetpoint`, `underSpeed`,
`launchCount`, current state and each readiness gate. Game auto logic never infers launches directly
from motor hardware.

## 4. Position-controlled pivot template

**Use for:** intake pivots, arms, hoods, wrists, turrets (with additional continuous-rotation rules).

### IO contract

Inputs extend [01 §3.2](01-core-framework-spec.md#32-minimum-motor-input-contract); only the
mechanism-specific delta is shown:

```java
public interface PivotIO extends StateMachineSubsystemIO<PivotIOInputsAutoLogged> {
  @AutoLog
  public static class PivotIOInputs {
    // Delta from 01 §3.2:
    public boolean present = false; // physical presence, distinct from connectivity
    public boolean brakeMode = true;
  }

  void setPositionDegrees(double degrees, PositionProfile profile);
  void setDutyCycle(double dutyCycle);
  void zeroAtCurrentPosition();
  void setBrakeMode(boolean brake);
  void applySafeResponse(SafeResponse response); // validated for gravity and feedback loss

  enum PositionProfile { NORMAL, SMOOTH, AGGRESSIVE }
}
```

The profile enum simplifies separate set-position methods; keep separate methods if call-site profiling
is clearer, but never leak CTRE request types.

### Pivot configuration record

The pivot's fields belong in its mechanism config record:

```text
minDegrees, maxDegrees, toleranceDegrees, softLimitProximityDegrees, stallCurrentAmps,
stallVelocityDegreesPerSec, safeDegrees, feedbackLossResponse, disabledResponse
```

### Subsystem behavior

- Wanted states: `IDLE`, `HOLDING_POSITION`, with the target in degrees. Internal states: `OFF`,
  `MOVING`, `AT_SETPOINT`, optional `FAULTED`.
- Validate and clamp every target to travel limits and log any modification; profile selection near
  limits does not skip coupled-motion validation of the complete transition.
- `atSetpoint()` uses position tolerance and, where needed, low velocity; add debounce for readiness
  used by firing/scoring.
- High current with low velocity is `STALLED`; the generic pivot reports it and game policy decides
  whether to back off.
- Zeroing is an explicit command with timeout, cleanup and a known hard-stop/absolute-sensor strategy.
  Never zero blindly on enable.
- Publish target, measured position/velocity, error, profile, at-setpoint, stall, connection and
  Mechanism2d pose.

**Keep in the generic pivot:** soft-limit profiles, stall detection, position readiness and a zeroing
command shape. Agitation, progressive cycles, duck zones and game alerts stay as game targets/state
machines above it.

## 5. Linear actuator/elevator template

The linear actuator is a sibling of the pivot template, not a renamed pivot. Inputs extend
[01 §3.2](01-core-framework-spec.md#32-minimum-motor-input-contract) with position/velocity in meters:

```java
public interface LinearActuatorIO
    extends StateMachineSubsystemIO<LinearActuatorIOInputsAutoLogged> {
  @AutoLog
  public static class LinearActuatorIOInputs {
    // Delta from 01 §3.2:
    public double positionMeters = Double.NaN;       // meters, not degrees
    public double velocityMetersPerSec = Double.NaN;
    public boolean lowerLimitSwitch = false;
    public boolean upperLimitSwitch = false;
    public boolean limitSwitchesValid = false;
  }

  void setPositionMeters(double meters, MotionProfile profile);
  void setDutyCycle(double dutyCycle);
  void zeroAtCurrentPosition();
  void applySafeResponse(SafeResponse response); // no universal zero-duty assumption
}
```

- Config: drum radius, gearing, carriage mass, min/max height, tolerance, gravity feedforward, safe
  height, limit-switch polarity.
- `ElevatorSim` in simulation; convert drum rotations to carriage meters in IO.
- Hard-stop zeroing drives toward the verified lower switch/hard stop at a safe output, requires a
  stable stall/switch condition, times out, stops, then zeroes.
- Limit switches and software limits are independent layers; test both.
- Multi-stage elevators define carriage versus stage position and the height-to-motor conversion.
- Game code requests named goals (`STOWED`, `SCORE_HIGH`) mapped to meters in game/mechanism config,
  never motor rotations.

## 6. Sensor template

**Use for:** CANrange, beam breaks, limit switches, distance/proximity sensors.

Inputs carry the shared timestamp/validity/sequence fields of
[01 §3.2](01-core-framework-spec.md#32-minimum-motor-input-contract) (no current fields):

```java
public interface SensorIO extends StateMachineSubsystemIO<SensorIOInputsAutoLogged> {
  @AutoLog
  public static class SensorIOInputs {
    public boolean present = false;
    public boolean connected = false;
    public boolean rawActivated = false;
    public boolean activatedAvailable = false;
    public double distanceMeters = Double.NaN;
    public double signalStrength = Double.NaN;
  }
}
```

- IO performs hardware threshold/hysteresis only if using a hardware feature such as CANrange;
  otherwise the subsystem does it.
- Debounce once in the mechanism using a replay-aware clock.
- Expose `rawActivated`, `debouncedActivated`, `connected`, timestamp/age and `dataValid` separately. A
  consumer gating automatic action declares its freshness limit; one behind a debounce or feeding
  presentation uses the sensor-class default
  ([04 §4.1](04-deterministic-runtime-arbitration-and-safety.md#41-observation-envelope)).
- Disconnected/no-op is `UNKNOWN`/not present. `FULL`, `EMPTY` or unsafe-to-fire is explicit downstream
  capability/game policy, never disguised as a valid sensor measurement.
- Latching is game policy above the sensor, not part of a generic distance sensor.

## 7. Mechanism simulation and visualization checklist

The simulation contract is [01 §3.5](01-core-framework-spec.md#35-simulation-contract); mechanism sim,
visualizer and sim-test expectations are that contract plus the simulation assertions of
[06 §4.3](06-verification-replay-and-release.md#43-simulation-assertions). No second list is kept here.

## 8. Standard vision integration blueprint

Start with **one** camera source. Multi-source fusion, per-source trust policies, tagless tracking and
quarantine logic are estimator science: add them when a measured accuracy or reliability problem
requires it ([05 §6.2](05-performance-controls-and-autonomy.md#62-calibrated-trust)).

### 8.1 Source-neutral seam

The localization boundary has four parts, the same for one source or five:

1. `VisionIO` implementations produce `PoseObservation[]` and generic camera/device inputs.
2. `Vision` updates, filters observations, computes `Matrix<N3,N1>` standard deviations and accumulates
   `VisionMeasurement`s.
3. A consumer passes accepted measurements to the drivetrain.
4. `VisionMeasurementSink.addVisionMeasurements()` converts FPGA time with `Utils.fpgaToCurrentTime()`
   and updates the estimator.

One real adapter (PhotonVision is the reference; Limelight 3G/4 MegaTag2 is the same contract) plus its
simulation adapter covers the shooting and alignment value. A second source — including a QuestNav
tagless source — is optional and reuses this seam.

### 8.2 Injected configuration

Constructor configuration replaces static game and global constants:

```java
public record VisionConfig(
    AprilTagFieldLayout tagLayout,
    double fieldLengthMeters,
    double fieldWidthMeters,
    double maxSingleTagAmbiguity,
    double maxAbsZMeters,
    double fieldMarginMeters,
    double futureToleranceSeconds,
    double maxObservationAgeSeconds,
    int disabledThrottleSkipFrames,
    int enabledThrottleSkipFrames) {}
```

Standard deviations are a distance curve computed in one place from the calibrated sweep (§8.4,
[05 §6.2](05-performance-controls-and-autonomy.md#62-calibrated-trust)); a curve fit at some ranges is
checked at the ranges held out of the fit, because a three-point fit cannot validate itself. An
interface for trust is optional, added only when several sources need different models.

`Robot-to-camera` transform, camera latency and per-camera enablement belong in each source adapter's
config. Simulation camera config must be validated: a placeholder camera name, transform or zero value
is not calibrated hardware config.

### 8.3 Source-neutral records

```java
public record PoseObservation(
    double timestampSeconds,        // source/FPGA epoch documented by adapter, seconds
    Pose3d estimatedPose,
    double ambiguity,
    int tagCount,
    double closestTagDistanceMeters,
    Type type,                      // MULTI_TAG | SINGLE_TAG
    String sourceName) {}

public record VisionMeasurement(
    double timestampSeconds,
    Pose2d estimatedPose,
    Matrix<N3, N1> standardDeviation,
    String sourceName) {}
```

Add `receivedTimestampSeconds` and `sequence` when the source can deliver out-of-order or duplicated
frames; a camera drained in order does not need them. Keep raw observations in AutoLogged inputs;
accepted measurements are outputs.

### 8.4 Filtering policy

Apply in this order and log a reason for every rejection:

1. Source connected and observation finite (pose and timestamp).
2. Tags present; single-tag ambiguity below the configured threshold.
3. Reasonable tag-solve Z.
4. Field bounds with configurable margin.
5. Age/future-timestamp check against the consumer's freshness limit.
6. Compute calibrated distance-based standard deviations; reject non-finite or negative ones; fuse.

Starting filter values are max ambiguity `0.3` and max |Z| `0.75 m`, validated on the robot. Standard
deviations come from a tape-measure sweep over several ranges, fit on some and checked on the ranges
held out of the fit ([05 §6.2](05-performance-controls-and-autonomy.md#62-calibrated-trust)); theta is
set high for a gyro-constrained MegaTag2 solve, and a source is retuned after a mount change.

Your filter's accept/reject decision is yours to log with its reason; the estimator's internal
acceptance is vendor-internal. Log delivered, forwarded and rejected, never an acceptance count CTRE
does not expose (`05 §6.1`), and never describe a delivered measurement as accepted by the estimator.

### 8.5 Pose-consumer integration

Pose fusion is an always-running `Acquire` service, not a game command or an unordered subsystem
`periodic()` side effect; camera control cannot interrupt it.

- Adapters timestamp and enqueue immutable observations; asynchronous callbacks never mutate
  estimator/game state.
- At the cycle boundary, drain in deterministic `(sourceTimestamp, sourceId)` order (plus `sequence`
  when provided) under a documented overflow/backlog policy.
- Filter and fuse all due measurements before the cycle inputs are frozen, so targeting uses the
  post-fusion pose of that same cycle.
- The sink consumes an immutable batch synchronously and converts FPGA→CTRE time exactly once.
- `Vision` depends only on `VisionMeasurementSink`, never a concrete drivetrain class.

A default-command consumer and retained mutable list are not part of the target architecture.

### 8.6 Camera adapter contract

A real camera adapter owns:

- Named NetworkTables source, connection/heartbeat discovery and its configured transform.
- `SetRobotOrientation_NoFlush` once per loop (when the camera consumes the gyro), with one framework
  `NetworkTableInstance.flush()` after the scheduler.
- Result conversion: multi-tag estimate first, single-tag fallback with ambiguity; tag IDs, closest
  distance, timestamp, pose and observation type populated; process all unread results or document
  latest-only drops.
- The timestamp it reports follows the rule in `04 §4.1`: a camera that exposes a capture time reports
  capture time; a source with no defensible robot timestamp reports `UNKNOWN` time validity and its
  data supports diagnostics only, never precision release or motion.
- LED/pipeline/snapshot controls, generic target telemetry and the enabled/disabled throttle hooks.
- Lifecycle: seed from the drivetrain while disabled, assist while enabled, back to seeding on disable;
  verify both transitions on hardware.

The simulation adapter uses true drivetrain pose, `VisionSystemSim`, real camera calibration, latency,
FPS and sight range, and the same field layout. Never feed the estimate back as the simulated true
pose.

### 8.7 Vision verification matrix

| Test | Required assertion |
| --- | --- |
| Pure filter unit tests | Each rejection reason, field edges/margin, non-finite values, tag count/ambiguity |
| Timestamp tests | Old/future frames handled; exactly one FPGA→CTRE conversion at the sink |
| Trust tests | Standard deviation rises with distance and matches measured error at the ranges held out of the fit |
| Simulation | Camera produces measurements with the expected timestamp, validity and fusion effect |

## 9. Telemetry/dashboard blueprint

The log hierarchy is defined once in
[01 §7.2](01-core-framework-spec.md#72-log-namespaces); publish each value once to AdvantageKit under it
and never mirror AutoLogged inputs by hand.

Per mechanism, the `Mechanisms/<name>/*` keys expose wanted/internal/previous/control state, the numeric
target and error in their declared units, each readiness gate with its limiting reason, and
fault/degraded status — one combined `AtSetpoint` boolean is not sufficient. Per vision source, publish
connection, observations, accepted/rejected counts and reasons, latency, camera transform and accepted
pose/std-dev arrays. Publish Field2d, module states and health to the generic dashboard; keep game
readiness and match-phase widgets in the game layout.

Live tunables are the logged tuning inputs of
[01 §7.4](01-core-framework-spec.md#74-deterministic-replay-rules); no competition path may enable them
silently.
