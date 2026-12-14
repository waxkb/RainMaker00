# 02 — Mechanism, Vision, and Physical-Control Blueprints

The reusable value here is the physical contract: units, timestamped validity, control/readiness semantics, independent safety, and verification. Copyable Java skeletons live under [`../../templates/`](../../templates/); start with [`../../templates/README.md`](../../templates/README.md). They are secondary to this specification.

Do not force a unique mechanism into a generic state machine. Use a custom controller with the same observation, intent, safety, trace and test contracts when that is more faithful. The cross-cutting requirements are defined in [04](04-deterministic-runtime-arbitration-and-safety.md) and [05](05-performance-controls-and-autonomy.md).

## 1. Standard mechanism anatomy

Every motor/sensor mechanism needs five files. Sim and no-op adapters are added only when that
mechanism is simulated or absent, and the visualizer only when someone actually watches it:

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

Filling in seven files is four to eight hours per mechanism, and it is worth it by the third
mechanism of a season and painful on the first. If a design only needs the IO split, the config and
the limits, ship that and add the sim adapter when a sim test actually needs it.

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
applies the configured safe response. Jam detection and other timers update in `Acquire` and are
logged as cached results.

### Wanted versus internal states

- **Wanted state:** externally requested behavior (`IDLE`, `RUNNING`, `HOLDING_POSITION`).
- **Internal state:** sensed execution phase (`OFF`, `MOVING`, `AT_SETPOINT`, `RECOVERING`, `FAULTED`).
- Do not duplicate wanted/internal enums unless the mechanism is simple; simple rollers may use one state enum.
- Use `AT_SETPOINT` only when measured/debounced feedback supports it. No-op or disconnected IO must not fabricate physical readiness.

### Control ownership

Coordinated and independent tuning modes must make ownership explicit:

| Mode | Wanted-state writer | Output writer | Intended use |
| --- | --- | --- | --- |
| Coordinated | Intent arbiter grants resource ownership | Runtime control/output pipeline | Auto and teleop competition |
| Independent | Restricted test owner through same arbiter | Runtime control/output pipeline with hard safety | Test mode only |
| Disabled | Lifecycle clears ordinary ownership | Mechanism-specific safe response | Disabled |

Requirements:

- A higher-priority owner displaces a lower-priority one in the next cycle; stale cleanup
  cannot change the new owner, because cleanup only stops submitting (04 §5.2).
- Entering independent mode revokes coordinated ownership. Leaving it revokes direct-control ownership before normal requests resume.
- Independent mode cannot bypass hard travel, collision, validity or electrical safety.
- Direct-output requests have finite scope and validated exit responses; a persistent device-side closed loop is explicitly owned and cleaned up.
- Disable applies a validated response for each mechanism, which may be brake, coast, controlled stop or active hold rather than universally zero duty cycle.

## 2. Roller/indexer template

**Use for:** intake rollers, hopper rollers, indexers, conveyors, simple feeders.

**Contract:** the inputs class extends the shared contract in
[01 §3.2 minimum motor input contract](01-core-framework-spec.md#32-minimum-motor-input-contract);
only the multi-motor delta is shown here:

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

- States such as `IDLE`, `RUNNING`, `REVERSING`; optional `UNJAMMING` belongs in a separate game/mechanism recovery policy.
- Configures forward/reverse RPM or duty cycle and at-speed tolerance.
- Exposes intent-producing `runCommand`, `reverseCommand`, `stopCommand`, and snapshot-derived `atSpeed(rpm, tolerance)` without naming a game piece or bypassing arbitration.
- Implements jam detection from a snapshot of current/velocity with one replay-aware timer. Return a `JAMMED` status; the game decides whether/how to reverse and how many attempts are allowed.
- Supports one or multiple motors with independent health. If followers share a shaft, velocity checks may use the leader but disconnect alerts must cover every motor.

**Do not embed:** game-piece-specific assist/prevent-jam modes, unjam attempts, or robot-type switches. Inject a control config instead.

**Tests:** state→correct setpoint, configured safe response on end/disable, jam enters after exact debounce duration, jam recovery, retry cap in game policy, no-op safety, real/sim units.

## 3. Velocity flywheel template

**Use for:** shooter flywheels or other high-inertia velocity mechanisms.

`FlywheelIO` already provides a useful three-mode contract:

- `setSpinupVelocityControl(rpm)` — aggressive acceleration;
- `setHoldVelocityControl(rpm)` — bounded/smooth holding;
- `setCoastVelocityControl(rpm)` — low-power or PID hold;
- `setDutyCycle(duty)` — restricted direct test control; shutdown uses an explicit configured safe response.

Retain the state shape when appropriate:

```text
OFF → SPINNING_UP → AT_SETPOINT → RECOVERING → AT_SETPOINT
                           │             │
                           │             └→ UNDER_SPEED on sustained drop
                           └→ inferred launch edge
```

Annual configuration:

- Target RPM supplier and valid range.
- Velocity tolerance and debounce durations.
- Spinup/hold/coast controller mapping and gains.
- Motor count, inversion, gearing, current/torque limits.
- Whether velocity dips are a valid launch sensor. If the new game/mechanism does not support that inference, use a real beam-break/time-of-flight sensor instead.

Put coast behavior in the mechanism config, not in a robot-type switch. If simulation maps multiple velocity modes to one PID request, unit-test launch/recovery logic separately and document that controller dynamics are not equivalent.

**Readiness outputs:** `targetRPM`, measured RPM per motor, tolerance, `atSetpoint`, `underSpeed`, `launchCount`, current state, and each readiness gate. Never let game auto logic infer launches directly from motor hardware.

## 4. Position-controlled pivot template

**Use for:** intake pivots, arms, hoods, wrists, turrets (with additional continuous-rotation rules).

### IO contract

The inputs class extends [01 §3.2 minimum motor input contract](01-core-framework-spec.md#32-minimum-motor-input-contract);
only the mechanism-specific delta is shown here:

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

This profile enum simplifies the separate set-position methods. Keep separate methods if call-site profiling is clearer, but do not leak CTRE request types.

### Pivot configuration record

```java
public record PivotConfig(
    double minDegrees,
    double maxDegrees,
    double toleranceDegrees,
    double softLimitProximityDegrees,
    double stallCurrentAmps,
    double stallVelocityDegreesPerSec,
    double safeDegrees,
    SafeResponse feedbackLossResponse,
    SafeResponse disabledResponse) {}
```

### Subsystem behavior

- Wanted states: `IDLE`, `HOLDING_POSITION`; target supplied in degrees.
- Internal states: `OFF`, `MOVING`, `AT_SETPOINT`, optional `FAULTED`.
- Validate/clamp every target to travel limits and log any modification. Select smooth/aggressive profile near limits if useful; coupled-motion safety still validates the complete transition.
- `atSetpoint()` uses position tolerance and, where needed, low velocity. Add debounce for readiness used by firing/scoring.
- Detect high current + low velocity as `STALLED`; generic pivot reports the condition while game policy decides whether to back off.
- Zeroing is an explicit command with timeout, cleanup, and a known hard-stop/absolute-sensor strategy. Do not zero blindly on enable.
- Publish target, measured position/velocity, error, profile, at-setpoint, stall, connection, and Mechanism2d pose.

**Keep in the generic pivot:** soft-limit profiles, stall detection, position readiness, and a zeroing command shape. Keep agitation, progressive cycles, duck zones, and game alerts as game targets/state machines above the pivot.

## 5. Linear actuator/elevator template

The linear actuator is a sibling of the pivot template, not a renamed pivot.

The inputs class extends [01 §3.2 minimum motor input contract](01-core-framework-spec.md#32-minimum-motor-input-contract)
with position/velocity in meters; only the mechanism-specific delta is shown here:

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

Additional linear-mechanism requirements:

- Config: drum radius, gearing, carriage mass, min/max height, tolerance, gravity feedforward, safe height, limit-switch polarity.
- Use `ElevatorSim` in simulation and convert drum rotations to carriage meters in IO.
- Hard-stop zeroing must drive toward the verified lower switch/hard stop at a safe output, require a stable stall/switch condition, time out, stop, then zero.
- Limit switches and software limits are independent layers; test both.
- Multi-stage elevators require a clear definition of carriage versus stage position and height-to-motor conversion.
- Game code requests named goals (`STOWED`, `SCORE_HIGH`) mapped to meters in game/mechanism config; it never sends motor rotations.

## 6. Sensor template

**Use for:** CANrange, beam breaks, limit switches, distance/proximity sensors.

The inputs class carries the shared timestamp/validity/sequence fields of
[01 §3.2 minimum motor input contract](01-core-framework-spec.md#32-minimum-motor-input-contract)
(sensors have no applied/stator/supply current); only the mechanism-specific fields are shown:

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

- IO performs hardware threshold/hysteresis only if using a hardware feature such as CANrange; otherwise subsystem performs it.
- Debounce once in the mechanism using a replay-aware clock.
- Expose `rawActivated`, `debouncedActivated`, `connected`, timestamp/age, and `dataValid` separately. A consumer that gates automatic action declares its freshness limit; one behind a debounce, or feeding presentation only, uses the sensor-class default ([04 §4.1](04-deterministic-runtime-arbitration-and-safety.md#41-observation-envelope)).
- Represent disconnected/no-op as `UNKNOWN`/not present. `FULL`, `EMPTY`, or unsafe-to-fire is an explicit downstream capability/game policy, never disguised as a valid sensor measurement.
- Latching behavior is game policy above the sensor, not part of a generic distance sensor.

## 7. Mechanism simulation and visualization checklist

- [ ] Same IO methods, units, states, and readiness logic as real hardware.
- [ ] Realistic motor model/count, gear ratio, mass/MOI/length, gravity, limits, and initial state.
- [ ] Controller feedback synchronized from physics after every fixed timestep.
- [ ] Inputs read from physics truth; applied output and current are not fabricated from setpoints.
- [ ] Battery current aggregated globally, not overwritten per mechanism.
- [ ] Sim fault injection logged and replay-aware.
- [ ] Mechanism2d is presentation only; no control decision depends on it.
- [ ] Real and sim gains/config are compared or shared; any divergence is a recorded, deliberate decision rather than drift.
- [ ] Sim tests assert bounded positions, finite values, stop behavior, and expected state transitions rather than only “no exception.”

## 8. Standard vision integration blueprint

Start with **one** camera source. Multi-source fusion, per-source trust policies, tagless tracking
sources and quarantine logic are estimator science: add them when a measured accuracy or reliability
problem requires it, not before ([05 §6.2](05-performance-controls-and-autonomy.md#62-calibrated-trust)).

### 8.1 Source-neutral seam

The localization boundary has four parts, and it is the same four parts for one source or five:

1. `VisionIO` implementations produce `PoseObservation[]` and generic camera/device inputs.
2. `Vision` updates, filters observations, computes `Matrix<N3,N1>` standard deviations, and accumulates `VisionMeasurement`s.
3. A consumer passes accepted measurements to the drivetrain.
4. `VisionMeasurementSink.addVisionMeasurements()` converts FPGA time with `Utils.fpgaToCurrentTime()` and updates the estimator.

One real adapter (PhotonVision is the reference; Limelight 3G/4 MegaTag2 is the same contract) plus
its simulation adapter covers the shooting and alignment value. A second source — including a QuestNav
tagless source — is optional and reuses this seam.

### 8.2 Injected configuration

Replace static game and global constants with constructor configuration:

```java
public record VisionConfig(
    AprilTagFieldLayout tagLayout,
    double fieldLengthMeters,
    double fieldWidthMeters,
    FilterConfig filter,
    VisionTrustModel trustModel,
    double maxObservationAgeSeconds,
    int disabledThrottleSkipFrames,
    int enabledThrottleSkipFrames) {}

public record FilterConfig(
    double maxSingleTagAmbiguity,
    double maxAbsZMeters,
    double fieldMarginMeters,
    double futureToleranceSeconds) {}

public interface VisionTrustModel {
  Matrix<N3, N1> standardDeviations(PoseObservation observation);
}
```

`Robot-to-camera` transform, camera latency and per-camera enablement belong in each source adapter's
config. Simulation camera config must be validated; a placeholder camera name, transform or zero
value is not calibrated hardware config.

### 8.3 Source-neutral records

Use the two-record split:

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
frames; a camera whose results are drained in order does not need them. Keep raw observations in
AutoLogged inputs; accepted measurements are outputs.

### 8.4 Filtering policy

Apply in this order and log a reason for every rejection:

1. Source connected and observation finite (pose and timestamp).
2. Tags present; single-tag ambiguity below the configured threshold.
3. Reasonable tag-solve Z.
4. Field bounds with configurable margin.
5. Age/future-timestamp check against the consumer's freshness limit.
6. Compute calibrated distance-based standard deviations; reject non-finite or negative ones; fuse.

Starting filter values are max ambiguity `0.3` and max |Z| `0.75 m`. They require validation on the
robot.

Trust policy:

- One standard deviation per source per axis, interpolated by tag distance from a tape-measure sweep
  at three ranges. That is about an hour per camera and covers most of the value.
- Set theta high for a gyro-constrained MegaTag2 solve; the heading comes from the gyro.
- Check that the reported covariance is the same order of magnitude as the observed error. A
  numerically stable filter with overconfident covariance is still broken.
- Retune a source after a mount change. Never copy standard deviations between cameras or robots.
- Reject a measurement that is inconsistent with the current estimate, and log the innovation. Only
  build persistent quarantine or multi-source disagreement logic once logged innovations show a
  source that is wrong often enough to matter.

Do not describe a delivered measurement as accepted by the estimator unless CTRE confirms that distinction.

### 8.5 Pose-consumer integration

Pose fusion is an always-running `Acquire` stage service, not a game command or an unordered
subsystem `periodic()` side effect. Camera control cannot interrupt it.

- Adapters timestamp and enqueue immutable observations; asynchronous callbacks never mutate estimator/game state.
- At the cycle boundary, drain in deterministic `(sourceTimestamp, sourceId)` order (plus `sequence`
  when the source provides it) with a documented overflow/backlog policy.
- Filter/fuse all due measurements before the cycle inputs are frozen; targeting therefore uses
  post-fusion pose from that same cycle.
- The sink consumes an immutable batch synchronously and converts FPGA→CTRE time exactly once.
- `Vision` depends only on `VisionMeasurementSink`, never a concrete drivetrain class.

A default-command consumer and retained mutable list are not part of the target architecture.

### 8.6 Camera adapter contract

A real camera adapter owns:

- Named NetworkTables source, connection/heartbeat discovery, and its configured transform.
- `SetRobotOrientation_NoFlush` once per loop (when the camera consumes the gyro), with one framework
  `NetworkTableInstance.flush()` after the scheduler.
- Result conversion: multi-tag estimate first, single-tag fallback with ambiguity; tag IDs, closest
  distance, timestamp, pose and observation type populated; process all unread results or document
  latest-only drops.
- LED/pipeline/snapshot controls, generic target telemetry, and the enabled/disabled throttle hooks.
- Lifecycle: seed from the drivetrain while disabled, assist while enabled, back to seeding on disable.
  Verify both transitions on hardware.

The simulation adapter uses true drivetrain pose, `VisionSystemSim`, real camera calibration, latency,
FPS and sight range, and the same field layout. Never feed the estimate back as the simulator's true
pose.

### 8.7 Vision verification matrix

| Test | Required assertion |
| --- | --- |
| Pure filter unit tests | Each rejection reason, field edges/margin, non-finite values, tag count/ambiguity |
| Timestamp tests | Old/future frames handled; exactly one FPGA→CTRE conversion at the sink |
| Trust tests | Standard deviation rises with distance and matches measured error at three ranges |
| Simulation | Camera produces measurements with the expected timestamp, validity and fusion effect |

## 9. Telemetry/dashboard blueprint

The log hierarchy is defined once in [01 §7.2](01-core-framework-spec.md#72-log-namespaces). Publish each value once to AdvantageKit under it; do not mirror AutoLogged inputs by hand.

Per mechanism, the `Mechanisms/<name>/*` keys expose wanted/internal/previous/control state, the numeric target and error in their declared units, each readiness gate with its limiting reason, and fault/degraded status. One combined `AtSetpoint` boolean is not sufficient.

Per vision source, publish connection, observations, accepted/rejected counts and reasons, latency, camera transform, and accepted pose/std-dev arrays. Publish Field2d, module states, and health to the generic dashboard. Keep game readiness and match-phase widgets in the game layout.

Live tunables are the logged tuning inputs of [01 §7.4](01-core-framework-spec.md#74-deterministic-replay-rules); no competition path may enable them silently.
