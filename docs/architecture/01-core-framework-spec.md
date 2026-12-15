# 01 — Core Framework Spec Sheet (Permanent Foundation)

## 1. Scope and technology baseline

The permanent shell owns robot lifecycle, logging/replay, deterministic cycle execution, hardware
abstraction conventions, intent/safety infrastructure, swerve/pose estimation integration, and
path-following adapters. It must not know the game, field landmarks, scoring pieces, or button
assignments. The contracts in [04](04-deterministic-runtime-arbitration-and-safety.md),
[05](05-performance-controls-and-autonomy.md) and
[06](06-verification-replay-and-release.md) are normative parts of this foundation; hardware
abstraction without them is a reusable skeleton, not the complete robot architecture.

| Dependency | Baseline version |
| --- | --- |
| Java | 17 |
| GradleRIO / WPILib | 2026.2.1 |
| AdvantageKit | 26.0.2 |
| Phoenix 6 | 26.1.3 |
| REVLib | 2026.0.5 |
| PhotonLib | 2026.3.3 |
| QuestNavLib | 2026-2.2.0 (optional tagless source) |
| BLine-Lib | 0.8.4 |

Preserve the annotation processor, `BuildConstants` metadata generation, desktop simulation support,
JUnit 5, the simulation smoke-test entry point, formatting/static-analysis tasks, and CI
build/test/simulation gates. Review vendor migration notes each year before upgrading.

## 2. Composition root and robot variants

### Required reusable contract

```java
public record RobotIdentity(String name, String roborioSerial) {}

public interface RobotFactory {
  Drivebase createDrivebase();
  Vision createVision(DriveSignals drive);
  GameCoordinator createGame(RobotServices services);
}
```

The factory API is a design target. The requirements are:

- Construct all services exactly once in the composition root.
- Select configuration before constructing devices.
- Inject control strategy/config rather than letting subsystems query a global robot-type switch.
- Fail loudly for duplicate CAN assignments, missing required calibration, unknown serials, and
  absent path-follower configuration. An explicit development fallback is safer than silently
  treating an unknown robot as a comp robot.
- Every concrete mechanism gets real, simulation, or no-op IO: no nullable subsystems, no conditional
  null checks in game code.
- Keep robot-specific shot maps and placeholder "whole game on a drive-only robot" objects out of the
  drive-only factory; a drive-only robot constructs drive/vision services only.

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

1. IO inputs enter one timestamped snapshot and are the only mechanism sensor state decision logic
   uses; suppliers do not re-read hardware mid-cycle.
2. IO methods express mechanism units (`degrees`, `meters`, `RPM`, duty cycle), not vendor requests.
3. Subsystem code never imports CTRE/REV device classes.
4. Rotor-to-mechanism unit conversion occurs in IO, preferably via controller sensor ratios.
5. `updateInputs()` refreshes bounded signal groups before reading them and fills timestamp,
   connection, health, and validity.
6. Cache vendor control request objects; no periodic device reconfiguration.
7. Output writes go through the cycle's arbitration/constraint/output pipeline; safety can constrain
   or replace any request, and commands and state machines cannot write IO.
8. Public command factories declare subsystem requirements and intent resources. Requirements alone do
   not arbitrate fine-grained drive/mechanism intent or prevent stale writes.

### 3.2 Minimum motor input contract

Use explicit unit suffixes in new code, even though many 2026 fields rely on comments:

```java
@AutoLog
public class MechanismIOInputs {
  public boolean connected = false;
  public String validity = "UNKNOWN";       // VALID/STALE/DISCONNECTED/INVALID/etc.
  public double sampleTimestampSeconds = Double.NaN;
  public long sequence = 0L;                // optional: add when a source can reorder/drop frames
  public double positionDegrees = Double.NaN;       // or positionMeters
  public double velocityDegreesPerSec = Double.NaN; // or metersPerSec / RPM
  public double appliedVolts = 0.0;
  public double statorCurrentAmps = Double.NaN;     // NaN when unavailable
  public double supplyCurrentAmps = Double.NaN;     // never fake an unavailable measurement
  public double temperatureCelsius = Double.NaN;
}
```

Use arrays only when independent motor health/feedback matters; document index 0 as leader and cover
every motor with disconnect alerts. Never fabricate unavailable data: add explicit connection/fault
fields or an availability flag for signals such as supply current.

This is the single canonical inputs contract. Every `updateInputs()` fills `sampleTimestampSeconds`
and `validity`; add `sequence` only for a source that can deliver out-of-order or duplicate frames.
The blueprints in `02 §2–§6` extend it with mechanism-specific fields.

### 3.3 Phoenix 6 adapter pattern

- Cached `DutyCycleOut`, `PositionVoltage`, `MotionMagicVoltage`, `VelocityVoltage`,
  `VelocityDutyCycle`, and `VelocityTorqueCurrentFOC` requests.
- `TalonFXConfiguration` for gains, current limits, inversion, feedback ratio, gravity type, neutral
  mode, and soft limits.
- Cached `StatusSignal<?>` fields, configured update frequencies, `BaseStatusSignal.refreshAll(...)`,
  and `BaseStatusSignal.isAllGood(...)` for connectivity.
- `optimizeBusUtilization()` only after every signal needed by followers/control/telemetry has been
  enabled.
- Closed-loop control on the motor controller where appropriate; mechanism logic selects control mode
  and setpoint, not vendor PID.
- Explicit leader/follower alignment and independent telemetry for every motor.
- Check configuration and `setControl` status during initialization/bring-up; expose persistent
  failures as alerts.
- Prefer `kNoPersistParameters` for runtime tuning changes; permanent known-good config may be
  persisted deliberately during setup.
- Share one hardware config object between real and sim adapters so gains, ratios, and limits cannot
  diverge silently.
- Choose control-critical frequencies deliberately and document them per signal group.

### 3.4 REVLib adapter pattern

The REV pattern uses `SparkMax`/`SparkFlex`, relative encoders, `SparkClosedLoopController`,
`SparkMaxConfig`/`SparkFlexConfig`, encoder conversion factors, smart current limits,
PID/feedforward, leader/followers, and `ResetMode`/`PersistMode` at configuration time.

- A consistent `connected`/fault policy; REV inputs must support meaningful disconnect alerts.
- Separate leader and follower configs before applying follow/inversion, and validate actual mechanism
  direction.
- Avoid repeatedly writing persistent flash from tuning commands.
- Use the same controller family in simulation as on the intended real mechanism where practical.
- Never report unavailable current, temperature, or connection data as a measured zero.

### 3.5 Simulation contract

Use the vendor simulation path matching the real controller:

- **CTRE:** controller output voltage → WPILib physics model → raw rotor position/velocity written to
  `TalonFXSimState` → inputs read from physics.
- **REV:** controller output voltage → WPILib physics model → `Spark*Sim.iterate(...)` → inputs read
  from physics.

Use `FlywheelSim` for rollers/flywheels, `SingleJointedArmSim` for pivots, `ElevatorSim` for linear
elevators. Use deterministic fixed physics substeps (normally 1–4 ms where dynamics require them)
within each robot cycle, never wall-clock-dependent asynchronous stepping. Simulation inputs use the
same units, validity and state transitions as real IO.

One mechanism is simulated by the adapter for the controller family it actually uses. Supporting both
families on one mechanism is optional and only worth it if the team really runs both; two adapters
that simulate the same mechanism differently is the failure to avoid.

- Inject motor model, count, gearing, MOI/mass/length, travel limits, initial position, gravity, and
  sensor model.
- Mirror real control semantics. If real flywheel spinup/hold uses different bang-bang modes but sim
  maps both to one PID request, label that a model limitation and test transitions independently.
- Never let each mechanism overwrite global `RoboRioSim` voltage with only its own current: accumulate
  all mechanism currents once per timestep and call
  `BatterySim.calculateDefaultBatteryLoadedVoltage(totalCurrent)` centrally.
- Make fault/jam/disturbance injection a sim input model, not an alternate production state machine.
- Drive sim-only decision clocks and timers from the logged/replay clock; wall-clock stepping is never
  part of deterministic decisions.

### 3.6 No-op contract

No-op output methods do nothing and `updateInputs()` marks data `NOT_PRESENT` (or another explicit
non-valid state). Choose semantics intentionally:

- Absence differs from connected, healthy, valid data. Suppress false missing-hardware alerts through
  presence configuration rather than fabricating healthy feedback.
- A sensor no-op is `UNKNOWN`/not present, not an accidental Java default or a fabricated
  `FULL`/`EMPTY`. A deliberate degraded-mode interpretation belongs to game/safety policy.
- No-op must never make a coordinator believe a launch occurred, a sensor is valid, or an unsafe
  motion completed physically. For drive-only configurations, prefer not constructing the game at all.

## 4. Swerve, odometry, and pose fusion pipeline

### 4.1 Integration requirements

Use the Tuner-generated Phoenix 6 swerve definition as the mechanical source of truth.

- Tuner-generated classes define gyro/CAN bus, drive/steer motor arrangement, gains, feedback source,
  slip/current limits, gear ratios, wheel radius, module locations/inversions/offsets, and simulation
  friction/inertia.
- Phoenix 6 owns module kinematics and high-rate pose estimation. Treat the vendor odometry rate as an
  input rate, not proof of robot-loop performance.
- Cache one `SwerveDriveState` per cycle so game/control code cannot observe different device reads in
  the same snapshot.
- Log pose, raw heading, measured/target module states, gyro pitch/roll/yaw/yaw rate, heading setpoint,
  and vision status. Publish a `Field2d` for dashboards.
- Apply the driver perspective consistently and clear cached state at the cycle boundary.
- Expose explicit SysId routine selection in the test OI.
- Step simulation from the runtime's fixed clock, not an independent wall-clock notifier.

### 4.2 Drive-facing API

Game code consumes a small interface rather than CTRE types:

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

`DriveSignals` and `DriveCommands` may be implemented by one subsystem; keeping them as conceptual
seams stops game code from constructing `SwerveRequest`, reading gyro signals, or knowing
path-follower static methods. The `Supplier<Rotation2d>` aiming boundary remains.

In the target runtime these factories are lifecycle adapters that submit/renew drive intents; they do
not write CTRE requests. Translation and rotation may be separate resources. `zeroHeading()` is a
coordinated estimator-reset transaction, and alignment is read from the current snapshot. Path and
assist controllers run only after their intent wins arbitration.

### 4.3 Vision-to-odometry data flow

The canonical pipeline — camera adapters → `PoseObservation` → filtering and distance-based standard
deviations → `VisionMeasurement` → `VisionMeasurementSink` → CTRE `addVisionMeasurement` — is in
[02 §8](02-subsystem-and-vision-blueprints.md#8-standard-vision-integration-blueprint).
Drive-facing rules on top of it:

- The estimator consumes the cycle's post-fusion pose; drive and control code never read camera or
  vision objects directly.
- FPGA→CTRE time is converted exactly once, at the sink; `samplePoseAt()` applies the same epoch. Do
  not mix epochs in camera adapters.
- "Delivered" and "accepted" are distinct: a boolean meaning "measurements were delivered this cycle"
  must be named accordingly, and estimator acceptance diagnostics are added where the vendor exposes
  them.

## 5. BLine integration pipeline

BLine is the supported path-following library; PathPlanner is not part of the target. Keep BLine
behind a follow-path adapter so the drive core does not depend on its types.

### 5.1 Vendordep and deploy assets

- Add `vendordeps/BLine-Lib.json` to the robot project.
- Put `config.json` at `src/main/deploy/autos/config.json`: robot geometry, protrusions, and default
  kinematic constraints authored in the BLine GUI.
- Put path files at `src/main/deploy/autos/paths/*.json`. Paths are GUI-authored assets, not Java
  geometry; adding a file is the only step needed to make the path available.
- Keep path names stable and case-sensitive. A missing or corrupt file must fail loudly at startup or
  command construction, never fall back to an empty path.

### 5.2 Adapter contract

The adapter owns `FollowPath.Builder` and injects:

- the drivetrain requirement and the pose/speed suppliers;
- a robot-relative speed consumer that becomes the post-arbitration drive request;
- translation, rotation, and cross-track `PIDController`s;
- a pose-reset consumer for the coordinated estimator reset transaction;
- the flip/mirror policy and the optional `tRatio`-based handoff mode.

Load a path by name from the deploy autos directory (for example, `new Path(autosDir, name)`). BLine
applies flip and mirror during command initialization, so each built command starts from a fresh
`Path`. Do not pre-transform paths in Java.

### 5.3 Alliance and mirroring

Make the transform policy explicit and single-source: alliance flip (`withShouldFlip`) and left/right
mirror (`withShouldMirror`) belong in the adapter. Do not combine pre-flipped path files with runtime
flipping, and do not silently mix mirror and alliance transforms. The chosen policy is part of the
config hash and is logged with the selected auto.

### 5.4 Startup validation

- Load and validate `config.json` before arming autos.
- Scan `deploy/autos/paths` once at startup for the path chooser and missing/orphan reports.
- Require valid endpoints, finite coordinates, and the expected global constraints.
- Measure first-path delay; preloading is not assumed to remove disk I/O.

### 5.5 Output path

A BLine command submits a path/trajectory intent. Its speed consumer is a post-arbitration controller
reference, not a direct device write. Named game commands stay outside the drive package and have
finite lifetimes or explicit interruption semantics.

## 6. Scheduler and lifecycle specification

The target runtime is an explicit ordered pipeline, not an emergent ordering of subsystem `periodic()`
methods:

```text
Acquire   -> sample inputs, validate/fuse, freeze the cycle inputs
Decide    -> faults/capabilities, scheduler, intent candidates, one owner per resource
Constrain -> control references, limits, interlocks, mechanism-specific responses
Commit    -> one request per actuator, owner/cycle checked, logged
```

[04](04-deterministic-runtime-arbitration-and-safety.md) defines same-cycle semantics, asynchronous
queue handling, freshness, arbitration and output provenance; vision accepted during acquisition is
fused before targeting, so all control logic that cycle sees the resulting same pose.

Subsystem `periodic()` input/update/apply behavior must be split into the explicit phases;
`beforeScheduler`/`afterScheduler` hooks alone are not precise enough. Migration sequencing is not
specified here: once the split is complete the runtime has no compatibility path.

- `disabledInit`: clear ordinary intent ownership, clear auto rotation and controller state, enable
  IMU seeding/throttling, and apply each mechanism's configured safe response. "Zero duty cycle" is
  not universally safe.
- `autonomousInit`/`teleopInit`: start a fresh arbitration pass, enable services, select/cancel auto
  as appropriate; fallback intents apply only until a new owner acquires resources.
- `testInit`: cancel coordinated commands and enter restricted independent mode without disabling hard
  safety.
- Vision lifecycle: select external-seed and throttle behavior while disabled, and call the intended
  IMU-assist transition on enable. Verify both transitions on hardware.

A lifecycle interface may delegate ordered service transitions, but output safety does not depend on
every service remembering a cleanup callback: the runtime owns global ownership clearing and final
output enforcement.

## 7. Logging, telemetry, and replay specification

### 7.1 Startup

- Metadata: project name, build date, Git SHA/date/branch/dirty state.
- Real robot: WPILOG to writable `/U`, fallback `/home/lvuser/logs`; NT4 publisher; REV PDH logging on
  the configured CAN ID.
- Simulation: NT4 publisher.
- Replay: disable timing, locate the log with `LogFileUtil`, use `WPILOGReader`, write a suffixed
  output WPILOG.
- `Logger.start()` only after all metadata/receivers/replay sources are configured.
- WebServer on port 5800 for deploy files/Elastic layout.

Brownout voltage is robot electrical policy, not universal framework truth: keep it in validated
config and test it deliberately.

### 7.2 Log namespaces

Mechanism keys use `Mechanisms/<name>/*` as the one canonical convention; any legacy
`Subsystems/<name>/*` keys are consolidated onto it. Standardize the useful hierarchy and eliminate
spacing/casing drift:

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
Mechanisms/<name>/*                AutoLogged IO inputs plus wanted/internal/previous/control/readiness
Commands/<name>/Running
Autos/BLine/*
Tuning/<name>/*
Game/<coordinator>/*               volatile
Dashboard/...                      only if separate presentation is necessary
```

Migrate documentation and dashboards with the code. AutoLogged inputs appear under the logging
framework's input/output areas in AdvantageScope; do not duplicate them manually.

### 7.3 Required outputs

- Per cycle: raw IO inputs with timestamp/validity and connectivity, requested output mode,
  wanted/internal states, readiness gates individually with limiting reason (not one combined
  boolean), measured/target pose and module states, and one committed request per actuator with
  owner and cycle ID.
- Per cycle, numbers only: stage and total loop duration, overrun flag, queue depth/drops, and any
  AutoLogged decision input the cycle actually consumed.
- On change or intervention, not per cycle: intent grants/denials/conflicts and ownership transfers,
  capability/fault/interlock transitions, safety transformations (original/final request and limiting
  constraint), vision accepted/rejected reasons and standard deviations, path current/target poses,
  command initialize/finish/interrupt, auto phase transitions, selected auto/config hash/start pose.
- Auto init durations and the readiness/acceptance inputs a replay needs
  ([06 §2.2](06-verification-replay-and-release.md#22-replay-envelope)) are logged when they change
  or occur; logging every unchanged candidate every cycle is not required.

### 7.4 Deterministic replay rules

AdvantageKit IO logging alone does not make behavior replay-deterministic; the decision-core input
boundary is in [06 §2.1](06-verification-replay-and-release.md#21-boundary). For deterministic replay:

1. Capture alliance, game message, match time, enabled/mode state, and other external decision inputs
   in an AutoLogged `RobotEnvironmentIO` once per loop.
2. Pass those values to game logic; do not query `DriverStation` inside state transitions.
3. Use a replay-aware clock sourced from `Logger.getTimestamp()` for elapsed-time state, including
   custom timers/debounces where necessary.
4. Keep NetworkTables tuning inputs out of competition decisions, or log them and treat them as replay
   inputs.
5. Keep dashboard publication one-way; dashboard values become robot state only through explicit
   logged chooser/tuning inputs.
6. Record the game wanted state and every readiness input so replay mismatches can be localized.

Sequence/receipt ordering, the full replay envelope and cycle-by-cycle comparison rules are specified
once in [06 §2](06-verification-replay-and-release.md#2-deterministic-decision-core).

## 8. Dashboard and telemetry layout

Use AdvantageKit/AdvantageScope logs as the complete record and NetworkTables only for values people
need live; avoid writing every value to both `Logger` and `SmartDashboard`.

- **Drive:** `Field2d`, module states, robot heading/speed, selected auto/start pose, vision connection
  and accepted update count.
- **Health:** loop overruns, PDH/battery, motor/sensor/camera disconnects, stale signals, and any
  tagless tracker's health.
- **Tuning (not competition):** independent-mode indicator, mechanism setpoints/readiness, SysId
  controls, tunable gains.

Game tabs are volatile and belong to the game dashboard package.

## 9. Permanent code review checklist

No separate checklist: review against §3–§7, and the per-change checklist is `AGENTS.md` §6.

## 10. Foundation definition of done

A new project is ready for mechanism work when it can:

1. Build and run a drive-only simulation with no game classes or placeholder shot maps.
2. Select each physical robot config explicitly and validate CAN/module/path geometry.
3. Drive field-centric, face an injected heading, x-out, reset heading, and run selected SysId routines.
4. Fuse simulated vision with correct timestamp/trust behavior and publish Field2d.
5. Run one terminating path-following command and clean up on disable/interruption.
6. Record metadata, IO, commands, pose, path, health, and loop timing to WPILOG; open it in AdvantageScope.
7. Replay a recorded drive/vision segment and compare grants, faults and committed requests without unlogged decision inputs.
8. Demonstrate arbitration ownership-transfer/stale-write protection, safety projection and at least one degraded-mode recovery.
9. Pass build, unit/scenario tests, simulation assertions, replay of a stored scenario, target-hardware loop-timing measurement, and a real-robot drive/vision checkout.
