# 01 — Core Framework Spec Sheet (Permanent Foundation)

## 1. Scope and technology baseline

The permanent shell owns robot lifecycle, logging/replay, deterministic cycle execution, hardware abstraction conventions, intent/safety infrastructure, swerve/pose estimation integration, and path-following adapters. It must not know the game, field landmarks, scoring pieces, or button assignments.

The detailed contracts in [06 — Deterministic Runtime, Arbitration, and Safety](06-deterministic-runtime-arbitration-and-safety.md), [07 — Performance, Controls, Estimation, and Autonomy](07-performance-controls-and-autonomy.md), and [08 — Verification, Replay Regression, and Release Engineering](08-verification-replay-and-release.md) are normative parts of this foundation. Hardware abstraction without those contracts is only a reusable skeleton, not the complete robot architecture.

Observed RainMaker26 versions are a **historical baseline**, not versions to freeze for future seasons:

| Dependency | Analyzed version |
| --- | --- |
| Java | 17 |
| GradleRIO / WPILib | 2026.2.1 |
| AdvantageKit | 26.0.2 |
| Phoenix 6 | 26.1.3 |
| REVLib | 2026.0.5 |
| PathPlannerLib | 2026.1.2 |
| PhotonLib | 2026.3.3 |
| QuestNavLib | 2026-2.2.0 |
| BLine-Lib | 0.8.4 |

Preserve the annotation processor, `BuildConstants` metadata generation, desktop simulation support, JUnit 5, simulation smoke-test entry point, formatting/static-analysis tasks, and CI build/test/simulation gates. Review vendor migration notes each year before copying code.

## 2. Composition root and robot variants

### Current pattern

`RobotContainer` selects a `Constants.RobotType` from the roboRIO serial number (simulation first, unknown real hardware defaults to comp bot), then constructs one IO implementation per subsystem. Missing mechanisms use no-op IO so all configs construct the same object graph without nullable subsystems. `REPLAY` exists in the enum, although normal non-real detection selects `SIM`; replay selection must be made explicit in the reusable template.

### Required reusable contract

```java
public record RobotIdentity(String name, String roborioSerial) {}

public interface RobotFactory {
  Drivebase createDrivebase();
  Vision createVision(DriveSignals drive);
  GameCoordinator createGame(RobotServices services);
}
```

The exact factory API is proposed; the requirements are not:

- Construct all services exactly once in the composition root.
- Select configuration before constructing devices.
- Do not let individual subsystems query a global robot-type switch to choose behavior. `Flywheel` and `IntakeRoller` currently do this for WoodBot; replace it with injected control strategy/config.
- Fail loudly for duplicate CAN assignments, missing required calibration, unknown serials, and absent PathPlanner configuration. An explicit development fallback is safer than silently treating an unknown robot as a comp bot.
- Every concrete mechanism gets real, simulation, or no-op IO. No nullable subsystems and no conditional null checks in game code.
- Keep robot-specific shot maps and placeholder “construct the whole game on a drive-only bot” objects out of the drive-only factory. A drive-only robot should construct only drive/vision services, not dummy game logic.

## 3. Hardware abstraction specification

### 3.1 Three layers

```text
Mechanism (units, states, readiness, safety, commands)
    │ calls vendor-neutral interface
    ▼
<Mechanism>IO + @AutoLog <Mechanism>IOInputs
    │ implemented by
    ├── <Mechanism>IOTalonFX / IOCB / IOPB
    ├── <Mechanism>IOSpark / alternate robot adapter
    ├── <Mechanism>IOSim
    └── <Mechanism>IONoop
```

Rules:

1. IO inputs enter one timestamped snapshot and are the only mechanism sensor state used by decision logic; suppliers do not re-read hardware mid-cycle.
2. IO methods express mechanism units (`degrees`, `meters`, `RPM`, duty cycle), not vendor requests.
3. Subsystem code never imports CTRE/REV device classes.
4. Conversion from rotor to mechanism units occurs in IO, preferably using controller sensor ratios/conversion factors.
5. `updateInputs()` refreshes bounded signal groups before reading them and fills timestamp, connection, health, and validity state.
6. Control request objects are allocated once and reused; avoid periodic device configuration and allocations.
7. Output writes go through the cycle's arbitration/constraint/output pipeline. Safety can constrain or replace any request; commands and state machines cannot write IO independently.
8. Public command factories declare subsystem requirements and intent resources. Requirements alone do not arbitrate fine-grained drive/mechanism intent or prevent stale releases.

### 3.2 Minimum motor input contract

Use explicit unit suffixes in new code, even though many 2026 fields rely on comments:

```java
@AutoLog
public class MechanismIOInputs {
  public boolean connected = false;
  public String validity = "UNKNOWN";       // VALID/STALE/DISCONNECTED/INVALID/etc.
  public double sampleTimestampSeconds = Double.NaN;
  public long sequence = 0L;
  public double positionDegrees = Double.NaN;       // or positionMeters
  public double velocityDegreesPerSec = Double.NaN; // or metersPerSec / RPM
  public double appliedVolts = 0.0;
  public double statorCurrentAmps = Double.NaN;     // NaN when unavailable
  public double supplyCurrentAmps = Double.NaN;     // never fake an unavailable measurement
  public double temperatureCelsius = Double.NaN;
}
```

Use arrays only when independent motor health/feedback matters; document index 0 as leader. RainMaker26's two-motor `FlywheelIOInputs` is a good example. REV adapters currently omit connection telemetry and often report supply current as zero; the reusable standard should not pretend unavailable data was measured. Add connection/fault fields or an explicit `supplyCurrentAvailable` flag.

### 3.3 Phoenix 6 adapter pattern

Current strong practices to retain:

- Cached `DutyCycleOut`, `PositionVoltage`, `MotionMagicVoltage`, `VelocityVoltage`, `VelocityDutyCycle`, and `VelocityTorqueCurrentFOC` requests.
- `TalonFXConfiguration` for gains, current limits, inversion, feedback ratio, gravity type, neutral mode, and soft limits.
- Cached `StatusSignal<?>` fields, configured update frequencies, `BaseStatusSignal.refreshAll(...)`, and `BaseStatusSignal.isAllGood(...)` for connectivity.
- `optimizeBusUtilization()` only after all signals needed by followers/control/telemetry have been explicitly enabled.
- Closed-loop control on the motor controller where appropriate; mechanism logic selects control mode and setpoint rather than implementing vendor PID.
- Explicit leader/follower alignment and independent telemetry for both motors.

Add to the reusable standard:

- Check configuration and `setControl` status during initialization/bring-up; expose persistent failures as alerts.
- Prefer `kNoPersistParameters` for runtime tuning changes. Permanent known-good config may be persisted deliberately during setup.
- Share one hardware config object between real and sim adapters so gains, ratios, and limits cannot silently diverge.
- Keep control-critical frequencies intentional: RainMaker26 uses 50 Hz for general pivot telemetry, 500 Hz for selected flywheel/follower signals, and 50 Hz for general flywheel telemetry (despite one stale comment saying 200 Hz).

### 3.4 REVLib adapter pattern

Current examples use `SparkMax`/`SparkFlex`, relative encoders, `SparkClosedLoopController`, `SparkMaxConfig`/`SparkFlexConfig`, encoder conversion factors, smart current limits, PID/feedforward, leader/followers, and `ResetMode`/`PersistMode` at configuration time.

Required additions:

- A consistent `connected`/fault policy. Unlike the CTRE adapters, current REV indexer and intake roller inputs cannot support meaningful disconnect alerts.
- Separate leader and follower configs before applying follow/inversion, and validate actual mechanism direction.
- Avoid repeatedly writing persistent flash from tuning commands.
- Use the same controller family in sim as on the intended real mechanism where practical; current `IndexerIOSim` uses `SparkFlex` while comp/practice IO uses `SparkMax`.

### 3.5 Simulation contract

Two working RainMaker26 patterns should remain:

- **CTRE:** controller output voltage → WPILib physics model → raw rotor position/velocity written to `TalonFXSimState` → inputs read from physics.
- **REV:** controller output voltage → WPILib physics model → `Spark*Sim.iterate(...)` → inputs read from physics.

Use `FlywheelSim` for rollers/flywheels, `SingleJointedArmSim` for pivots, and `ElevatorSim` for linear elevators. RainMaker26 currently uses a general 20 ms mechanism timestep and a 4 ms CTRE swerve notifier. The target uses deterministic fixed physics substeps (normally 1–4 ms where dynamics require them) within each robot cycle rather than wall-clock-dependent asynchronous stepping. Simulation inputs use the same units, validity and state transitions as real IO.

Simulation requirements:

- Inject motor model, count, gearing, MOI/mass/length, travel limits, initial position, gravity, and sensor model.
- Mirror real control semantics. If real flywheel spinup/hold uses different bang-bang modes but sim maps both to one PID request, label that as a model limitation and test transitions independently.
- Do not let each mechanism overwrite global `RoboRioSim` voltage with only its own current. Accumulate all mechanism currents once per timestep and call `BatterySim.calculateDefaultBatteryLoadedVoltage(totalCurrent)` centrally.
- Make fault/jam/disturbance injection a sim input model, not an alternate production state machine.
- Drive sim-only decision clocks and timers from the logged/replay clock; wall-clock stepping is never part of deterministic decisions.

### 3.6 No-op contract

No-op output methods do nothing and `updateInputs()` marks data `NOT_PRESENT` (or another explicit non-valid state). Choose semantics intentionally:

- Absence is distinct from connected, healthy, valid data. Suppress false missing-hardware alerts through presence configuration rather than fabricating healthy feedback.
- A sensor no-op is `UNKNOWN`/not present, not an accidental Java default or a fabricated `FULL`/`EMPTY`. A deliberate degraded-mode interpretation belongs to game/safety policy.
- No-op must never make a game coordinator believe a launch occurred, a sensor is valid, or an unsafe motion completed physically. For drive-only configurations, prefer not constructing the game at all.

## 4. Swerve, odometry, and pose fusion pipeline

### 4.1 Current integration to preserve

`CommandSwerveDrivetrain` extends the Tuner-generated Phoenix 6 `SwerveDrivetrain<TalonFX, TalonFX, CANcoder>` and implements `Subsystem`.

- Tuner generated classes define gyro/CAN bus, drive/steer motor arrangements, gains, feedback source, slip/current limits, gear ratios, wheel radius, module locations/inversions/offsets, and simulation friction/inertia.
- Phoenix 6 owns module kinematics and high-rate pose estimation. On CAN FD the generated default odometry rate is 250 Hz; CAN 2.0 is 100 Hz.
- A lazily cached `SwerveDriveState` limits `getStateCopy()` to at most once per scheduler cycle. `RobotContainer.preSchedulerUpdate()` calls `clearCachedState()`.
- `periodic()` logs pose, raw heading, measured/target module states, Pigeon pitch/roll/yaw/yaw rate, heading setpoint, and vision status. A `Field2d` and SwerveDrive `Sendable` provide dashboards.
- Driver perspective is blue-forward/red-180°, applied initially and while disabled. Teleop field-centric and facing-angle requests share the same drivetrain.
- SysId routines exist for translation, steer, and heading rotation. Only translation is currently selected by `m_sysIdRoutineToApply`; expose explicit selection in the future test OI.
- The swerve simulation notifier calls `updateSimState(deltaTime, batteryVoltage)` at 4 ms.

### 4.2 Proposed drive-facing API

The game should consume a small interface rather than CTRE types:

```java
public interface DriveSignals {
  DriveStateSnapshot getSnapshot(); // one cycle's timestamped state, never repeated device reads

  // Convenient accessors all derive from that same snapshot.
  Pose2d getPose();
  Rotation2d getHeading();
  ChassisSpeeds getRobotRelativeSpeeds();
  ChassisSpeeds getCommandedSpeeds();
  double getHeadingDegrees();
  double getAngularRateDegreesPerSec();
}

public interface DriveCommands {
  Command fieldCentricDrive(DoubleSupplier xMps, DoubleSupplier yMps, DoubleSupplier omegaRadPerSec);
  Command faceHeading(DoubleSupplier xMps, DoubleSupplier yMps, Supplier<Rotation2d> heading);
  Command xOut();
  Command zeroHeading();
  boolean isAlignedToTarget();
}

public interface VisionMeasurementSink {
  void addVisionMeasurements(List<VisionMeasurement> measurements);
}
```

`DriveSignals` and `DriveCommands` may be implemented by one subsystem. Keeping them as conceptual seams prevents game code from constructing `SwerveRequest`, reading Pigeon signals, or knowing PathPlanner static methods. The existing `Supplier<Rotation2d>` aiming boundary is good and should remain.

In the target runtime, drive command factories are lifecycle adapters that submit/renew drive intents; they do not write CTRE requests. Translation and rotation may be separate resources. `zeroHeading()` is a coordinated estimator-reset transaction, and alignment is read from the current snapshot. Path and assist controllers run only after their intent wins arbitration.

### 4.3 Vision-to-odometry data flow

```text
Camera/Quest adapter
  → PoseObservation(timestampSeconds, Pose3d, tags, ambiguity, distance, type)
  → Vision filtering and source-specific standard deviations
  → VisionMeasurement(timestampSeconds, Pose2d, [xStd, yStd, thetaStd])
  → VisionMeasurementSink
  → CTRE addVisionMeasurement(pose, Utils.fpgaToCurrentTime(timestamp), stdDevs)
```

The current conversion from FPGA timestamp to CTRE's time domain at the drivetrain boundary is correct architectural placement. Name the record field `timestampSeconds` and document its FPGA epoch. Convert once at the sink; do not mix epochs in camera adapters. `samplePoseAt()` applies the same conversion.

`hasVisionMeasurements` currently means “measurements were delivered this cycle,” not proof that each was accepted by the estimator. Rename it to `visionMeasurementsDelivered` or add estimator acceptance diagnostics.

## 5. PathPlanner/BLine integration pipeline

### 5.1 PathPlanner

Current `AutoBuilder.configure(...)` wiring:

| Callback | Current source |
| --- | --- |
| Pose supplier | `getPosition()` / cached `SwerveDriveState.Pose` |
| Pose reset | `resetPose()` |
| Robot-relative speeds | `getVelocity()` |
| Output | `ApplyRobotSpeeds`, 20 ms `ChassisSpeeds.discretize`, wheel force feedforwards, velocity drive request |
| Holonomic controller | Separate translation and rotation `PIDConstants` |
| Robot config | WoodBot/Drivebase2025 hard-coded factory; other robots GUI settings |
| Flip paths | `() -> false` because alliance-specific variants are used |
| Requirement | Drivetrain subsystem |

PathPlanner logs current pose, target pose, and active path through AdvantageKit. `FollowPathCommand.warmupCommand()` is scheduled at startup. Named commands are registered before `AutoChooser` builds PathPlanner autos.

The reusable pipeline should additionally:

- Adapt PathPlanner's output callback into a path/trajectory intent or post-arbitration controller reference. The current direct `ApplyRobotSpeeds` write is migration behavior, not the final output path.
- Inject one `PathFollowerConfig` rather than branching on global robot type inside the drivetrain.
- Derive/validate PathPlanner module geometry, wheel radius, gearing, and speed against Tuner output. Current values are duplicated in `Constants` and can drift.
- Make alliance path transformation an explicit policy. Do not combine pre-flipped auto variants with `() -> true` or `flipPath` accidentally.
- Ensure `RobotConfig.fromGUISettings()` deploy settings exist and match the selected physical robot.
- Register static `PPHolonomicDriveController` rotation overrides with guaranteed `finallyDo`/`onDisable` cleanup. A stale global override can affect the next auto.
- Keep named game commands outside the drive package and require finite command lifetimes or explicit interruption semantics.

### 5.2 BLine

`createBLinePathBuilder()` injects drivetrain requirement, pose/speed suppliers, robot-relative output, three PID controllers, and pose reset. BLine pose/list/boolean/double callbacks are redirected to `Autos/BLine/`. Treat BLine as an optional adapter behind a `PathFollowerFactory`; the permanent swerve core should not require both path libraries.

### 5.3 Preloading caveat

`PathProvider.initialize()` scans and parses all `.path` files, but `PathProvider.fromPathFile()` has no call sites in the analyzed source. Therefore the cache is not demonstrably used by PathPlanner's own later loads. Keep the warmup command, but either integrate the provider through a supported PathPlanner loading seam and measure the benefit, or remove the unused cache. Do not claim it eliminates auto disk I/O without that verification.

## 6. Scheduler and lifecycle specification

The target runtime is an explicit phase pipeline, not an emergent ordering of subsystem `periodic()` methods:

```text
BeginCycle
  → AcquireInputs (timestamped raw batch)
  → EstimateState (one immutable RobotSnapshot)
  → AssessSafety (faults, capabilities, interlocks)
  → ProduceIntent (CommandScheduler; no output writes)
  → Arbitrate (leases, epochs, priorities, preemption)
  → PlanAndControl
  → ResolveConstraints (physical, electrical, collision, safety)
  → CommitOutputs (one request per actuator)
  → Publish (decision trace, health, timing, throttled dashboard)
```

[06 — Deterministic Runtime, Arbitration, and Safety](06-deterministic-runtime-arbitration-and-safety.md) defines same-cycle semantics, asynchronous queue handling, freshness, arbitration and output provenance. In particular, vision accepted during acquisition is fused before targeting; all control logic in that cycle sees the resulting same pose snapshot.

Current RainMaker26's `preSchedulerUpdate → CommandScheduler.run → postSchedulerUpdate` shell is a useful migration starting point, but its current subsystem `periodic()` input/update/apply behavior must be split into the explicit phases. `RobotService.beforeScheduler/afterScheduler` hooks alone are not a sufficiently precise final contract.

Lifecycle:

- `disabledInit`: invalidate ordinary intent leases, clear auto rotation and controller state, enable IMU seeding/throttling, and apply each mechanism's configured safe response. “Zero duty cycle” is not universally safe.
- `autonomousInit`/`teleopInit`: start a fresh arbitration epoch, enable services and select/cancel auto as appropriate; fallback intents apply only until a new owner acquires resources.
- `testInit`: cancel coordinated commands and enter restricted independent mode without disabling hard safety.
- `onEnableVision()` currently changes throttle only. `Vision.enableIMUAssist()` exists but has no call site; the LL4 constructor/onDisable selects external seed. Verify and explicitly call the intended IMU assist transition on enable before treating the LL4 pipeline as complete.

A lifecycle interface may delegate ordered service transitions, but output safety does not depend on every service remembering a cleanup callback. The runtime owns global lease invalidation and final output enforcement.

## 7. Logging, telemetry, and replay specification

### 7.1 Startup

Retain from `Robot`:

- Metadata: project name, build date, Git SHA/date/branch/dirty state.
- Real robot: WPILOG to writable `/U`, fallback `/home/lvuser/logs`; NT4 publisher; REV PDH logging on configured CAN ID.
- Simulation: NT4 publisher.
- Replay: disable timing, locate log with `LogFileUtil`, use `WPILOGReader`, write suffixed output WPILOG.
- `Logger.start()` only after all metadata/receivers/replay sources are configured.
- WebServer on port 5800 for deploy files/Elastic layout.

Brownout voltage (`6.3 V` currently) is robot electrical policy, not universal framework truth. Move to validated config and require deliberate testing.

### 7.2 Log namespaces

Standardize the existing useful hierarchy and eliminate spacing/casing drift:

```text
Robot/LoopTiming/*
Robot/AutoInitTiming/*
Swerve/CurrentPose
Swerve/ModuleStates/Measured
Swerve/ModuleStates/Target
Swerve/Pigeon/*
Vision/<source>/*                  AutoLogged inputs
Vision/AcceptedMeasurements
Vision/Stats/*
Mechanisms/<name>/*                wanted/internal/previous/control/readiness
Subsystems/<name>/*                AutoLogged IO inputs (or migrate all under Mechanisms)
Commands/<name>/Running
Autos/PathPlanner/*
Autos/BLine/*
Tuning/<name>/*
Game/<coordinator>/*               volatile
Dashboard/...                      only if separate presentation is necessary
```

RainMaker26 currently mixes `Vision/Total Detections` with spaces, `Swerve/Using Vision`, `ShotCalculator/...`, `Superstructure/...`, and `Subsystems/...`. Pick one convention and migrate documentation and dashboards together. AutoLogged inputs appear under the logging framework's input/output areas in AdvantageScope; do not duplicate them manually.

### 7.3 Required outputs per cycle

- All raw IO inputs with timestamps/sequence/validity, connectivity, requested setpoint/output mode, wanted/internal/previous states.
- Readiness gates individually, predicted readiness where available, and limiting reason—not only one combined boolean.
- Pose/module measured/target states, estimator integrity, path current/target poses, vision accepted/rejected reasons and standard deviations.
- Intent candidates/grants/denials, resource epochs, preemptions/stale releases, capability/fault/interlock transitions and safety request transformations.
- Intended, proposed and committed actuator requests with cycle/owner provenance and available output acknowledgements.
- Per-stage and total loop duration, overrun rate, queue depth/drops, auto init durations, selected auto/start pose.
- Command initialize/finish/interrupt and arbitration preemption. Current `CommandLogger` wraps only selected commands; scheduler-wide hooks are preferable for complete coverage.

### 7.4 Deterministic replay rules

AdvantageKit IO logging alone does not make behavior replay-deterministic. Current game code also reads `DriverStation`, `Timer.getFPGATimestamp()`, `SmartDashboard`, and NetworkTables directly.

For deterministic replay:

1. Capture alliance, game message, match time, enabled/mode state, and other external decision inputs in an AutoLogged `RobotEnvironmentIO` once per loop.
2. Pass those values to game logic; do not query `DriverStation` inside state transitions.
3. Use a replay-aware clock sourced from `Logger.getTimestamp()` for elapsed-time state, including custom timers/debounces where necessary.
4. Keep NetworkTables tuning inputs out of competition decisions or log them and treat them as replay inputs.
5. Keep dashboard publication one-way. Dashboard values must not silently become robot state except explicit logged chooser/tuning inputs.
6. Avoid wall-clock time, unseeded randomness, filesystem state, and hardware statics in pure game logic.
7. Record the game wanted state and every readiness input so replay mismatches can be localized.
8. Log asynchronous observation sequence/receipt order and configuration/calibration hashes so queue scheduling and changed tuning cannot masquerade as nondeterminism.
9. Replay and compare arbitration grants, faults, safety decisions and committed requests cycle by cycle using [the replay regression contract](08-verification-replay-and-release.md).

## 8. Dashboard and telemetry layout

Use AdvantageKit/AdvantageScope logs as the complete record and NetworkTables only for values people need live. Avoid writing every value to both `Logger` and `SmartDashboard` as many current state machines do.

Standard semi-permanent tabs:

- **Drive:** `Field2d`, module states, robot heading/speed, selected auto/start pose, vision connection and accepted update count.
- **Health:** loop overruns, PDH/battery, motor/sensor/camera disconnects, stale signals, Quest tracking/battery.
- **Tuning (not competition):** independent-mode indicator, mechanism setpoints/readiness, SysId controls, tunable gains.

Game tabs are volatile. The current Elastic file contains REBUILT-specific “Can Score in Hub” and “Time Left in Phase”; those belong to the game dashboard package.

## 9. Permanent code review checklist

- [ ] No game, field-zone, shot, or OI imports below the composition root.
- [ ] All external sensor values enter through AutoLogged inputs.
- [ ] All robot/season variation is constructor/configuration input.
- [ ] Status signals are refreshed and connection status is real, not hard-coded for physical IO.
- [ ] Mechanism units are explicit and consistent across real/sim/no-op.
- [ ] Requests and log keys are cached; periodic configuration and avoidable allocation are absent.
- [ ] Every command has requirement, resource, lease, finish/interruption, preemption and ownership-checked cleanup semantics.
- [ ] Disable applies validated mechanism-specific safe responses and clears global path overrides; enable starts a fresh arbitration epoch.
- [ ] Every control decision consumes one immutable timestamped snapshot with explicit freshness.
- [ ] Safety, collision, power and traction constraints run after arbitration and before output commit.
- [ ] Pose observation timestamps use one documented epoch and one conversion at the CTRE sink.
- [ ] Replay does not read unlogged wall clock, DS, queue order, config, or dashboard state in decisions.
- [ ] On-robot timing, accuracy and reliability meet numerical release gates.
- [ ] Drive-only and full robots construct without dummy game shot maps.
- [ ] Unit, simulation, replay, and hardware smoke tests cover the contract.

## 10. Copy manifest for a new season

| Source asset | Action |
| --- | --- |
| `Main.java` | Copy; update root package/project metadata if needed |
| `Robot.java` | Extract logging receiver/metadata/scheduler shell; remove REBUILT teleop code and inject runtime config |
| `StateMachineSubsystem.java`, `StateMachineSubsystemIO.java`, `ControlState.java` | Copy then generalize logging prefix/safe lifecycle |
| `CommandLogger.java` | Copy if not replacing with scheduler-wide hooks |
| `build.gradle` metadata/AK annotation/test/sim/JVM patterns | Port selectively after annual WPILib project generation; do not overwrite new build defaults wholesale |
| `.github/workflows/{build,test,sim-test}.yml` | Port and update container/JDK/action versions |
| `CommandSwerveDrivetrain.java` | Extract core; do not copy unchanged until global `Constants`, duplicated config, and optional path adapters are separated |
| `generated/<NewBot>Drivetrain.java` | Generate fresh with Tuner X for every drivetrain |
| `utils/CommandLogger.java` and generic alliance transforms | Copy after removing static game field dependency |
| `PathProvider.java` | Port only after proving integration/use; otherwise rely on supported warmup/preload APIs |
| `Vision*` | Port as the semi-permanent package described in the next guide, not as zero-change constants |
| `RobotContainer.java`, `Constants.java`, `SuperStructure.java`, game state machines, OI, autos | Do not copy as foundation; use their patterns only |

### Foundation definition of done

A new project is ready for mechanism work when it can:

1. Build and run a drive-only simulation with no game classes or placeholder shot maps.
2. Select each physical robot config explicitly and validate CAN/module/path geometry.
3. Drive field-centric, face an injected heading, x-out, reset heading, and run selected SysId routines.
4. Fuse simulated vision with correct timestamp/trust behavior and publish Field2d.
5. Run one terminating path-following command and clean up on disable/interruption.
6. Record metadata, IO, commands, pose, path, health, and loop timing to WPILOG; open it in AdvantageScope.
7. Replay a recorded drive/vision segment and compare grants, faults and committed requests without unlogged decision inputs.
8. Demonstrate arbitration preemption/stale-release protection, safety projection and at least one degraded-mode recovery.
9. Pass build, unit/property tests, simulation assertions, decision-replay corpus, target-hardware timing gates, and a real-robot drive/vision checkout.
