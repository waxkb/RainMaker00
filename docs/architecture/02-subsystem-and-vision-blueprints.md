# 02 — Subsystem and Vision Template Blueprints (Semi-Permanent Shape)

The templates in this guide preserve mechanism structure while replacing game policy and annual calibration. Copyable Java skeletons are in [`../../templates/subsystems/`](../../templates/subsystems/) and [`../../templates/vision/`](../../templates/vision/). They are marked `.template` intentionally: rename/package them in a robot project and complete configuration before compiling.

## 1. Standard mechanism anatomy

Every motor/sensor mechanism has this package shape:

```text
mechanisms/<name>/
  <Name>.java                 state, readiness, commands; no vendor imports
  <Name>IO.java               output contract + @AutoLog inputs
  <Name>IO<Robot>.java        physical CTRE/REV implementation
  <Name>IOSim.java            physics/controller simulation
  <Name>IONoop.java           absent-hardware implementation
  <Name>Config.java           IDs, geometry, limits, gains, setpoints
  <Name>Visualizer.java       optional Mechanism2d presentation only
```

### Generic base lifecycle

RainMaker26's `StateMachineSubsystem<I, IO>` is currently used only by `Indexer`; all other mechanisms repeat the same lifecycle. Standardize on the base rather than maintaining two patterns.

```text
periodic()
  1. io.updateInputs(inputs)
  2. Logger.processInputs("Subsystems/<Name>", inputs)
  3. if SUPERSTRUCTURE: updateState(); applyState()
  4. log wanted/current/previous/control/readiness/setpoints

onDisable()
  1. invalidate requests as needed
  2. stop() through the same IO boundary
```

`updateState()` reads inputs and computes states; `applyState()` selects outputs; logging has no behavioral side effects. `IntakeRoller.isJammed()` currently mutates a timer and is also called during logging—move that calculation into the update phase and log the cached result.

### Wanted versus internal states

- **Wanted state:** externally requested behavior (`IDLE`, `RUNNING`, `HOLDING_POSITION`).
- **Internal state:** sensed execution phase (`OFF`, `MOVING`, `AT_SETPOINT`, `RECOVERING`, `FAULTED`).
- Do not duplicate wanted=current enums unless the mechanism is simple; simple rollers may use one state enum.
- Use `AT_SETPOINT` only when measured/debounced feedback supports it. No-op or disconnected IO must not fabricate physical readiness.

### Control ownership

RainMaker26's `SUPERSTRUCTURE`/`INDEPENDENT` switch is useful for tuning, but make ownership explicit:

| Mode | Wanted-state writer | Output writer | Intended use |
| --- | --- | --- | --- |
| Coordinated | Game coordinator | Mechanism `applyState()` | Auto and teleop competition |
| Independent | Test/tuning command | Command through mechanism API | Test mode only |
| Disabled | Lifecycle | Zero output | Disabled |

Requirements:

- One coordinator changes all mechanism modes atomically.
- Entering independent mode cancels coordinated commands and sets safe wanted states.
- Leaving independent mode cancels direct-output commands before the state machine resumes.
- Direct-output commands use `runEnd(..., this::stop)` or a persistent closed-loop request with deliberate cleanup.
- A one-shot position request may finish only if controller-side closed-loop control intentionally persists; document this difference from a duty-cycle request.
- Disable always stops physical output regardless of mode.

## 2. Roller/indexer template

**Use for:** intake rollers, hopper rollers, indexers, conveyors, simple feeders.

**Contract:**

```java
public interface RollerIO extends StateMachineSubsystemIO<RollerIOInputsAutoLogged> {
  @AutoLog
  public static class RollerIOInputs {
    public boolean[] connected = new boolean[] {false};
    public double[] velocityRPM = new double[] {0.0};
    public double[] appliedVolts = new double[] {0.0};
    public double[] statorCurrentAmps = new double[] {0.0};
    public double[] supplyCurrentAmps = new double[] {0.0};
  }

  void setDutyCycle(double dutyCycle);
  void setVelocityRPM(double rpm);
  default void stop() { setDutyCycle(0.0); }
}
```

**Subsystem responsibilities:**

- States such as `IDLE`, `RUNNING`, `REVERSING`; optional `UNJAMMING` belongs in a game/mechanism policy subclass or separate controller.
- Configures forward/reverse RPM or duty cycle and at-speed tolerance.
- Exposes `runCommand`, `reverseCommand`, `stopCommand`, and `atSpeed(rpm, tolerance)` without naming a game piece.
- Implements jam detection from a snapshot of current/velocity with one replay-aware timer. Return a `JAMMED` status; the game decides whether/how to reverse and how many attempts are allowed.
- Supports one or multiple motors with independent health. If followers share a shaft, velocity checks may use the leader but disconnect alerts must cover every motor.

**Do not embed:** `ASSIST_SHOOTING`, `PREVENT_JAM`, fuel-specific unjam attempts, or WoodBot robot-type switches. Inject a `RollerControlConfig` instead.

**Tests:** state→correct setpoint, stop on end/disable, jam enters after exact debounce duration, jam recovery, retry cap in game policy, no-op safety, real/sim units.

## 3. Velocity flywheel template

**Use for:** shooter flywheels or other high-inertia velocity mechanisms.

`FlywheelIO` already provides a useful three-mode contract:

- `setSpinupVelocityControl(rpm)` — aggressive acceleration;
- `setHoldVelocityControl(rpm)` — bounded/smooth holding;
- `setCoastVelocityControl(rpm)` — low-power or PID hold;
- `setDutyCycle(duty)` — direct test/stop.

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

Current `Flywheel` reads `Constants.getRobotType()` to disable coast on WoodBot. Replace with `coastStrategy` in config. Current sim maps all three velocity methods to the same PID request, so unit-test launch/recovery logic separately and document that controller dynamics are not equivalent.

**Readiness outputs:** `targetRPM`, measured RPM per motor, tolerance, `atSetpoint`, `underSpeed`, `launchCount`, current state, and each readiness gate. Never let game auto logic infer launches directly from motor hardware.

## 4. Position-controlled pivot template

**Use for:** intake pivots, arms, hoods, wrists, turrets (with additional continuous-rotation rules).

### IO contract

```java
public interface PivotIO extends StateMachineSubsystemIO<PivotIOInputsAutoLogged> {
  @AutoLog
  public static class PivotIOInputs {
    public boolean present = false; // physical presence, distinct from connectivity
    public boolean connected = false;
    public double positionDegrees = 0.0;
    public double velocityDegreesPerSec = 0.0;
    public double appliedVolts = 0.0;
    public double statorCurrentAmps = 0.0;
    public double supplyCurrentAmps = 0.0;
    public boolean brakeMode = true;
  }

  void setPositionDegrees(double degrees, PositionProfile profile);
  void setDutyCycle(double dutyCycle);
  void zeroAtCurrentPosition();
  void setBrakeMode(boolean brake);
  default void stop() { setDutyCycle(0.0); }

  enum PositionProfile { NORMAL, SMOOTH, AGGRESSIVE }
}
```

This is a proposed simplification of the current separate `setPosition`, `setPositionSmooth`, and `setPositionAggressive` methods. Keep separate methods if profiling call sites is clearer, but do not leak CTRE request types.

### Pivot configuration record

```java
public record PivotConfig(
    double minDegrees,
    double maxDegrees,
    double toleranceDegrees,
    double softLimitProximityDegrees,
    double stallCurrentAmps,
    double stallVelocityDegreesPerSec,
    double safeDegrees) {}
```

### Subsystem behavior

- Wanted states: `IDLE`, `HOLDING_POSITION`; target supplied in degrees.
- Internal states: `OFF`, `MOVING`, `AT_SETPOINT`, optional `FAULTED`.
- Clamp every target to travel limits. Select smooth/aggressive profile near limits if that behavior is still useful.
- `atSetpoint()` uses position tolerance and, where needed, low velocity. Add debounce for readiness used by firing/scoring.
- Detect high current + low velocity as `STALLED`; generic pivot reports the condition while game policy decides whether to back off.
- Zeroing is an explicit command with timeout, cleanup, and a known hard-stop/absolute-sensor strategy. Do not zero blindly on enable.
- Publish target, measured position/velocity, error, profile, at-setpoint, stall, connection, and Mechanism2d pose.

**Extract from current classes:** `IntakePivot` contributes soft-limit profiles and stall detection; `Hood` contributes position readiness and a zeroing command shape. Remove `AGITATE_*`, progressive hopper cycles, duck zones, and hood-up game alerts from the generic pivot. Implement those as game targets/state machines above the pivot.

## 5. Linear actuator/elevator template

There is no elevator implementation in RainMaker26; this is a new sibling of the pivot template, not extracted behavior.

```java
public interface LinearActuatorIO
    extends StateMachineSubsystemIO<LinearActuatorIOInputsAutoLogged> {
  @AutoLog
  public static class LinearActuatorIOInputs {
    public boolean connected = false;
    public double positionMeters = 0.0;
    public double velocityMetersPerSec = 0.0;
    public double appliedVolts = 0.0;
    public double statorCurrentAmps = 0.0;
    public double supplyCurrentAmps = 0.0;
    public boolean lowerLimitSwitch = false;
    public boolean upperLimitSwitch = false;
  }

  void setPositionMeters(double meters, MotionProfile profile);
  void setDutyCycle(double dutyCycle);
  void zeroAtCurrentPosition();
  default void stop() { setDutyCycle(0.0); }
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

```java
public interface SensorIO extends StateMachineSubsystemIO<SensorIOInputsAutoLogged> {
  @AutoLog
  public static class SensorIOInputs {
    public boolean connected = false;
    public boolean activated = false;
    public boolean activatedAvailable = true;
    public double distanceMeters = Double.NaN;
    public double signalStrength = Double.NaN;
  }
}
```

- IO performs hardware threshold/hysteresis only if using a hardware feature such as CANrange; otherwise subsystem performs it.
- Debounce once in the mechanism using a replay-aware clock.
- Expose `rawActivated`, `debouncedActivated`, `connected`, and `dataValid` separately.
- Configure disconnected/no-op behavior explicitly (`FULL`, `EMPTY`, `UNKNOWN`, or unsafe-to-fire). Prefer an `UNKNOWN` state over disguising missing data as a valid measurement.
- Latching behavior (current hopper `AGITATING` mode) is game policy above the sensor, not part of a generic distance sensor.

## 7. Mechanism simulation and visualization checklist

- [ ] Same IO methods, units, states, and readiness logic as real hardware.
- [ ] Realistic motor model/count, gear ratio, mass/MOI/length, gravity, limits, and initial state.
- [ ] Controller feedback synchronized from physics after every fixed timestep.
- [ ] Inputs read from physics truth; applied output and current are not fabricated from setpoints.
- [ ] Battery current aggregated globally, not overwritten per mechanism.
- [ ] Sim fault injection logged and replay-aware.
- [ ] Mechanism2d is presentation only; no control decision depends on it.
- [ ] Real and sim gains/config are compared or shared. Current pivot/hood sim values and travel limits differ from some real adapters and should be deliberate, not accidental.
- [ ] Sim tests assert bounded positions, finite values, stop behavior, and expected state transitions rather than only “no exception.”

## 8. Standard vision integration blueprint

### 8.1 Existing design worth retaining

RainMaker26 has a strong vendor-neutral localization seam:

1. `VisionIO` implementations produce `PoseObservation[]` and generic camera/device inputs.
2. `Vision` updates and logs all sources, filters observations, computes `Matrix<N3,N1>` standard deviations, and accumulates `VisionMeasurement`s.
3. A consumer passes accepted measurements to the drivetrain.
4. `CommandSwerveDrivetrain.addVisionMeasurements()` converts FPGA time with `Utils.fpgaToCurrentTime()` and calls CTRE `addVisionMeasurement`.

Supported adapters are Limelight 3G/4 MegaTag2, PhotonVision simulation (multi-tag then lowest-ambiguity fallback), and QuestNav continuous tagless poses. Disconnect/tracking/battery alerts and enabled/disabled throttling hooks are already present.

### 8.2 Injected configuration

Replace static game and global constants with constructor configuration:

```java
public record VisionConfig(
    AprilTagFieldLayout tagLayout,
    double fieldLengthMeters,
    double fieldWidthMeters,
    FilterConfig filter,
    TrustConfig trust,
    int disabledThrottleSkipFrames,
    int enabledThrottleSkipFrames) {}

public record FilterConfig(
    double maxSingleTagAmbiguity,
    double maxAbsZMeters,
    double maxTagHeadingErrorDegrees,
    double maxGyroRateDegreesPerSec,
    double fieldMarginMeters) {}

public record TrustConfig(
    Matrix<N3, N1> questStdDevs,
    InterpolatingMatrixTreeMap<Double, N3, N1> tagStdDevsByDistance) {}
```

`Robot-to-camera`, Quest transform, camera latency, and per-camera enablement belong in each source adapter's config. `VisionSimConstants` currently contains a placeholder camera name/transform and unused single/multi-tag std-dev fields; replace with validated per-camera sim config. `Constants.ROBOT_TO_QUEST` is currently a zero TODO and must not be accepted as calibrated hardware config.

### 8.3 Source-neutral records

Preserve the current two-record split:

```java
public record PoseObservation(
    double timestampSeconds,       // FPGA epoch, seconds
    Pose3d estimatedPose,
    double ambiguity,
    int tagCount,
    double closestTagDistanceMeters,
    PoseObservationType type,
    String sourceName) {}

public record VisionMeasurement(
    double timestampSeconds,
    Pose2d estimatedPose,
    Matrix<N3, N1> standardDeviation,
    String sourceName) {}
```

Adding source names to measurements is proposed for downstream diagnostics. Keep raw observations in AutoLogged inputs; accepted measurements are outputs.

### 8.4 Filtering policy

Apply in a documented order and log a reason for every rejection:

1. Source connected and observation finite.
2. Source-specific validity (Quest tracking; camera has tags).
3. Single-tag ambiguity threshold.
4. Reasonable tag-solve Z.
5. Camera-specific gyro rate and heading consistency (currently in Limelight base).
6. Field bounds with configurable margin.
7. Optional age/future-timestamp check and robot-motion rejection.
8. Compute trust; add to accepted batch.

Current camera filters use max ambiguity `0.3`, max |Z| `0.75 m`, gyro rate `720°/s`, and heading mismatch `120°`. These are starting values, not universal constants.

Trust policy:

- Tag cameras: distance-interpolated x/y standard deviations; current code intentionally sets theta extremely high because MegaTag2 heading is gyro-constrained.
- Quest: independent x/y/theta values; current starting point is `0.02 m`, `0.02 m`, `5°`.
- Consider tag count, ambiguity, camera-specific calibration, update rate, and motion in the trust strategy. A single static map for every camera is simple but not necessarily optimal.
- Reject non-finite distances/poses and invalid standard deviations before fusion.
- Do not describe a delivered measurement as accepted by the estimator unless CTRE confirms that distinction.

### 8.5 Pose-consumer integration

Pose fusion should be an always-running service, not a game command that can be interrupted by a camera LED/pipeline command. Current `Vision` uses a default `consumeVisionMeasurements` command. Prefer constructor injection:

```java
public final class Vision extends SubsystemBase {
  private final VisionMeasurementSink measurementSink;

  @Override
  public void periodic() {
    acceptedMeasurements.clear();
    updateAllInputs();
    filterAndAccumulateAcceptedMeasurements();
    measurementSink.addVisionMeasurements(
        Collections.unmodifiableList(acceptedMeasurements)); // consumed synchronously
    logAcceptedAndRejectedMeasurements();
  }
}
```

If retaining the current command pattern, document that the consumer is synchronous and must not retain the mutable list. A dedicated service call avoids default-command conflicts and makes ordering explicit. Do not have `Vision` import `CommandSwerveDrivetrain`; depend only on `VisionMeasurementSink`.

### 8.6 Limelight adapter contract

`VisionIOLimelightBase` should own:

- Named NetworkTables source and heartbeat/camera-pose discovery.
- External gyro angle/rate suppliers.
- `SetRobotOrientation_NoFlush` once per loop; one framework `NetworkTableInstance.flush()` after the scheduler.
- MegaTag2 result, raw fiducials, tag IDs, closest distance, timestamp, and observation conversion.
- LED/pipeline/snapshot controls and generic target telemetry.
- Configurable accept/reject filters.

`VisionIOLimelight4` adds IMU data, IMU mode, and processing throttle. Define lifecycle explicitly:

- Construct/disabled: external seed mode and disabled throttle.
- Enabled: `enableIMUAssist()` and enabled throttle.
- Disabled again: external seed mode and disabled throttle.

The analyzed `RobotContainer.onEnableVision()` does not call `enableIMUAssist()` even though the method exists. Resolve this before reusing LL4 behavior.

### 8.7 PhotonVision real/sim contract

The current source only implements PhotonVision simulation. For a real adapter, use the same observation pipeline:

- Process **all unread results**, not just the latest, if preserving every pose update matters; if intentionally using latest-only, document dropped frames.
- Use multi-tag estimate first, single-tag fallback with ambiguity.
- Derive closest distance consistently (current sim uses estimated robot-to-tag position rather than target camera transform; validate against real camera metadata).
- Populate connection, raw target telemetry, tag IDs, timestamp, pose, and observation type.
- Simulation uses true drivetrain pose, `VisionSystemSim`, camera calibration, latency/FPS/sight range, and the same field layout. Never feed estimated pose back as the simulator's true pose.

### 8.8 QuestNav adapter contract

- Call `commandPeriodic()` each loop.
- Process all unread tracking-valid `PoseFrame`s.
- Convert Quest pose to robot pose with `robotToQuest.inverse()`; seed with `new Pose3d(robotPose).transformBy(robotToQuest)`.
- Apply measured/configured latency once and preserve timestamp domain.
- Expose tracking, connection, battery, latency, finite-pose validity, and frame rate.
- Treat Quest trust independently from camera trust and define behavior during tracking loss/reacquisition. A pose jump may require rejection/reseeding rather than immediate high-trust fusion.

### 8.9 Vision verification matrix

| Test | Required assertion |
| --- | --- |
| Pure filter unit tests | Each rejection reason, field edges/margin, non-finite values, tag count/ambiguity |
| Trust tests | Monotonic distance behavior where intended, correct Quest/camera theta policy |
| Timestamp tests | Old/future frames handled; exactly one FPGA→CTRE conversion at sink |
| Multi-source sim | Two cameras + Quest produce independent measurements without list/name aliasing |
| Disconnect/tracking loss | Alerts and rejection behavior; safe recovery |
| Replay | Same logged observations produce same accepted measurements |
| Hardware | Camera transform, gyro orientation, tag IDs, latency, field bounds, LL4 IMU mode transitions |
| Stress | High gyro rate, no tags, single ambiguous tag, far tags, pose jump, loop overruns |

## 9. Telemetry/dashboard blueprint

Per mechanism, publish once to AdvantageKit:

```text
Mechanisms/<Name>/WantedState
Mechanisms/<Name>/CurrentState
Mechanisms/<Name>/PreviousState
Mechanisms/<Name>/ControlState
Mechanisms/<Name>/Target<unit>
Mechanisms/<Name>/Error<unit>
Mechanisms/<Name>/AtSetpoint
Mechanisms/<Name>/Faulted
Subsystems/<Name>/*             AutoLogged IO
```

Per vision source, publish connection, observations, accepted/rejected counts and reasons, latency, camera transform, and accepted pose/std-dev arrays. Publish Field2d, module states, and health to the generic dashboard. Keep game readiness and match-phase widgets in the game layout.

Use live tunables under `/Tuning/<Name>/` only in test/tuning contexts. Current sim classes expose useful jam/disturbance injection and PID/setpoint tuning; retain the concept but ensure no competition path silently enables it.
