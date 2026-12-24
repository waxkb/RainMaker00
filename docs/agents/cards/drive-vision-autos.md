# Card — Drivetrain, vision and autonomous

**Load when:** `DrivetrainIO`, swerve constants, pose estimator, vision measurements, heading trust,
dead cameras, `FieldConstants` tag poses, BLine autos, `AutoChooser`, path manifests, or starting
poses are involved.
**Governing spec:** [`architecture.md`](../../architecture/architecture.md) §12 (including
`### Simulation with maple-sim`), §13, §16; also §17 (folder layout) and §18.

## Read in this order

1. `architecture#4-design-constitution`.
2. `architecture#12-layer-6-drivetrain-vision-pose` and
   `architecture#simulation-with-maple-sim`.
3. `architecture#13-layer-7-autonomous`.
4. `architecture#16-geometry-one-source-of-truth`.
5. `architecture#17-folder-layout` for where drivetrain, vision and autos live.

## Rules that bite

- **Generated swerve constants are data**, in one neutral package. `CommandSwerveDrivetrain` extends
  the CTRE base class directly and takes a config record; `TunerConstants.java` is deleted. Speed and
  angular-rate limits come from `RobotConfig.data().drivetrain()`, not a robot-type switch.
- **Vision acceptance is a declared, tested policy** (§12 `Vision acceptance policy`): robot-heading-seeded
  (MegaTag2-class) estimate required; reject no-estimate / zero-tags / over-rate / heading-disagrees-
  with-gyro / out-of-field poses using **named thresholds**; count and log rejections; std devs from
  distance and heading tables (robot/season data). Camera capability (`hasIMU`, `setThrottle`, IMU
  assist) is on `VisionIO`, never a cast to a vendor class; vendor helpers stay inside the camera
  adapter; a placeholder sim camera config fails loud.
- **`DrivetrainIO` exposes only what the coordinator needs:** pose, velocity, `addVisionMeasurement`,
  alignment.
- **`SuperStructure` depends on `DrivetrainIO` (or a `PoseSource`)**, never on
  `CommandSwerveDrivetrain`.
- **Vision fusion stays in the drivetrain.** `Vision` produces `VisionMeasurement`s; the drivetrain
  owns the estimator.
- **Rotation std dev is real:** a measured heading and per-camera yaw residual with a table analogous
  to the translation table. An unreliable camera gets a large deviation, but not infinite; no
  hard-coded `999999.0` at the call site.
- **Vision health is visible:** a camera that emits zero measurements for `N` seconds raises an
  `Alert`.
- **`VisionIONoop` exists**, so a vision-less config is expressible without nulls.
- **`FieldConstants` lookups are checked:** `requireTagPose(int id)` throws with a clear message at
  class-init, and a test asserts every referenced tag ID exists in the season layout. `FieldConstants`
  also owns the season element geometry (hub, bump, trench, tower, passing points); zone predicates
  live only in `PositionUtils` (§16).
- **`AllianceFlipUtil` is the only flip implementation.** Hand-rolled flips are deleted;
  `FieldMirroringUtils` is only an arena-boundary conversion of already-flipped poses, never a second
  flip implementation.
- **Maple-sim is simulation-only and layered alongside WPILib.** Keep WPILib mechanism plants
  (`SingleJointedArmSim`, `ElevatorSim`, `DCMotorSim`, `FlywheelSim`), PhotonVision simulation and
  AdvantageKit. Maple-sim replaces only the swerve plant and adds the field/game-piece arena. It is
  imported only by `*IOSim`, `config/SimConfig`, and tests — never by hardware IO, shared code, or
  commands.
- **Mechanism physics come from `MotorIOTalonFXSim`.** It selects the plant from the mechanism's
  `MechanismConfig`, keeps the real TalonFX code and onboard closed loop, advances the model inside
  `updateInputs` in sub-steps from the injected per-cycle `RobotClock` dt, and writes rotor
  position/velocity to the `TalonFXSimState`. No `Notifier` or background thread in any sim IO;
  `REPLAY` and absent hardware use `MotorIONoop` (replay constructs no hardware).
- **`config/SimConfig` builds `DriveTrainSimulationConfig` once** from neutral swerve data and
  returns `DrivetrainIOSim`; never construct the sim config in a loop or a subsystem constructor.
- **`DrivetrainIOSim` owns the simulated drivetrain.** It creates a
  `SelfControlledSwerveDriveSimulation` around `SwerveDriveSimulation`, registers it with
  `SimulatedArena` exactly once, reads pose/speeds/gyro into `DrivetrainIOInputs` in `updateInputs`,
  feeds `addVisionEstimation` from `addVisionMeasurement`, and resets via `setSimulationWorldPose` +
  `resetOdometry`. No maple-sim type crosses the `DrivetrainIO` boundary.
- **The arena ticks exactly once per cycle from `Robot.simulationPeriodic()`** (or
  `LoggedRobot.simulationPeriodic()`), never from `periodic()`/`robotPeriodic()` or on a real robot.
  The arena tick is not a `Tickable` layer and default timings stay in place under AdvantageKit.
- **Intake/projectile game-piece simulation lives in the owning `*IOSim` / `SimConfig`**
  (`IntakeSimulation`, season `GamePieceProjectile`/`GamePieceOnFieldSimulation` subclasses; the
  motor itself is simulated by `MotorIOTalonFXSim`). Game-piece type strings and
  all dimensions/speeds come from season constants and the robot config/calibration; log
  `getGamePiecesArrayByType` through AdvantageKit and `resetFieldForAuto()` at auto init.
- **BLine is the only path library:** no `com.pathplanner..` import, vendordep, or `AutoBuilder`;
  paths are deploy assets in `src/main/deploy/autos/paths/*.json` loaded by BLine's `Path`.
- **Path names come from a manifest:** `PathManifest.get(name)` returns a fresh BLine `Path` or
  throws at init; never concatenate strings.
- **A broken auto is excluded from the chooser with an `Alert`.** `"!!!NO PATH!!!"` is never an entry.
- **The chooser is filtered by alliance and starting zone** (`AutoZone`: `LEFT_TRENCH`, `LEFT_BUMP`,
  `HUB`, `RIGHT_BUMP`, `RIGHT_TRENCH`) derived from the starting pose against `FieldConstants` (Y
  mirrored for Red) — never from an auto name string; selection survives rebuilds.
- **Variants are generated, not hand-authored:** `MASTER Red Right <name>` is the only hand-edited
  routine; `scripts/generate_bline_variants.py` produces `MIRRORED`, `FLIPPED`, `FLIPPED MIRRORED`
  for path JSON and routine name, unit-tested in `scripts/tests/` (a Python CI gate). The PathPlanner
  flip/mirror/audit scripts go with PathPlanner and `PathProvider` — no dual-stack period.
- **`shootAtHub()` is called once per builder**; do not double the shoot time.
- **`AutoChooser` mutates options in place** and preserves selection by name across rebuilds.
- **`autoStartingPoses` derives only from `NamedAutoWithPose.startingPose`.**
- **`hasAutoRun` is set and reset** (reset in `disabledInit()` or removed).
- **`PathProvider` is deleted** — `PathManifest` owns path validation.
- **BLine stays in `scripts/generate_bline_variants.py`** (1 MASTER → 4 variants), and `BLinePaths`
  contains only what is used, with field dimensions from `FieldConstants`.

## Tests and evidence

Architecture tests assert that `subsystems..` never imports `frc.robot.generated..`, that no
source imports `com.pathplanner..`, that no drivetrain implementation is imported outside `config/`,
and that maple-sim imports stay in
`*IOSim`/`config/SimConfig`/tests with arena ticking only in `Robot.simulationPeriodic()`. A tag-pose
test covers every referenced AprilTag ID; a hand-typed field dimension needs a consistency test
against the layout. The CI sim test runs in `SimConfig` on the maple-sim arena with a **named
non-empty auto**, asserts pose progressed at least 1 m with no exceptions, and fails the Gradle task
if it does not. `AutoChooserTest` is retained as the model for chooser tests.

## Checklist

- [ ] New swerve data is a neutral constant class; nothing extends another robot's generated class.
- [ ] The coordinator uses `DrivetrainIO`/`PoseSource`, not a concrete drivetrain.
- [ ] A new camera has health alerting, an acceptance-policy entry with a named threshold, and a
      `VisionIONoop` path exists.
- [ ] Heading/yaw trust is table-driven, not a hard-coded infinite deviation.
- [ ] A new auto is in the manifest, reachable from the zone/alliance filter, and any derived variant
      came from the script; a broken auto is excluded with an `Alert`.
- [ ] A new zone predicate lives in `PositionUtils`, derived from `FieldConstants` geometry.
- [ ] A referenced tag ID is in the layout and covered by the test.
- [ ] A new BLine path is in the manifest; a broken auto is excluded with an `Alert`.
- [ ] Chooser selection survives a rebuild; `hasAutoRun` is reset.
- [ ] Maple-sim imports stay in sim IO/config/tests; `DrivetrainIOSim` feeds `DrivetrainIOInputs` and
      registers once with the arena.
- [ ] Mechanism sim physics step inside `updateInputs` from the injected clock; no `Notifier`/thread
      exists in sim IO, and `REPLAY`/absent hardware use `MotorIONoop`.
- [ ] `SimulatedArena.getInstance().simulationPeriodic()` runs only from `Robot.simulationPeriodic()`;
      the arena tick was not added to `periodic()` or a `Tickable`.
- [ ] The named-auto sim test passes on `SimConfig`/maple-sim.
