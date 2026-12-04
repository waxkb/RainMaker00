# Source analysis

Source-specific notes moved out of the canonical architecture documents. These notes describe the
analyzed implementation and its extraction. They are not target contracts.

## Source asset map

### Permanent foundation

| Current asset | Reusable responsibility | Extraction decision |
| --- | --- | --- |
| `Main.java` | Robot entry point | Copy structurally |
| `Robot.java` | `LoggedRobot`, metadata, WPILOG/NT4/replay receivers, scheduler lifecycle, loop timings | Keep shell; remove game logic and evolve pre/scheduler/post into the explicit deterministic cycle pipeline |
| `subsystems/StateMachineSubsystem.java` | Input refresh → state update → output apply → logging lifecycle | Reuse only where this lifecycle genuinely fits; split input/decision/output phases and add mechanism-specific safe responses |
| `subsystems/StateMachineSubsystemIO.java` | Generic IO update contract | Keep where useful; add timestamp/validity metadata and do not force unique mechanisms into it |
| `subsystems/ControlState.java` | Coordinated versus independent mechanism control | Replace global propagation with resource arbitration and restricted test ownership |
| `utils/CommandLogger.java` | Command start/end telemetry | Keep or replace with scheduler-wide command hooks |
| AdvantageKit annotation processor and `BuildConstants` generation | AutoLogged inputs and build provenance | Preserve pattern; update versions annually |
| `Robot.robotPeriodic()` pre/scheduler/post phases | Deterministic service ordering and loop timing | Preserve as a migration seam; final contract is acquire → estimate → safety → intent → arbitrate → control → constraints → commit → publish |
| `CommandSwerveDrivetrain` pose, module telemetry, CTRE odometry, simulation loop, SysId, path adapter concepts | Swerve and localization foundation | Extract into a game-free drive package; do not copy the current 1,040-line class unchanged |

### Semi-permanent structural blueprint

| Current asset | Reusable shape | Annual replacement/configuration |
| --- | --- | --- |
| `CommandSwerveDrivetrain.java` | CTRE swerve subsystem, driver requests, heading controller, auto builders, pose consumers, BLine adapter, module/gyro logging | Gains, speed limits, path controllers, controller response, optional path library |
| `generated/*Drivetrain.java` and `TunerConstants.java` | Tuner X generated mechanical definition | Regenerate per drivetrain; never treat current offsets/gains as permanent |
| `subsystems/*/*IO.java` | AutoLogged input and output contracts | Signals and control modes needed by the mechanism |
| `*IOCB`, `*IOPB`, `*IOWB` | Phoenix 6 and REV hardware adapters | CAN IDs, motor types, inversion, gearing, limits, gains, followers |
| `*IOSim` | WPILib physics plus CTRE/REV controller simulation | Mass, MOI, length, gearing, motor model, limits, sensor behavior |
| `*IONoop` | Uniform construction when hardware is absent | Presence and safe sensor defaults |
| `IntakePivot`, `Hood` | Position-controlled pivot shape with tolerance, smooth/aggressive requests, soft-limit behavior | Genericize names/states; move agitation and ducking policy upward |
| `IntakeRoller`, `Indexer`, `HopperRoller`, `FlywheelKicker` | Roller/indexer velocity and duty-cycle state wrappers | Setpoints, jam rules, motor count, control strategy |
| `Flywheel` | Velocity mechanism with spinup/hold/recovery phases and launch detection | Gains, tolerances, debounce, whether launch inference is appropriate |
| `HopperSensor` | Debounced/latching sensor shape | Fail-safe value and latch policy |
| `VisionIO`, `VisionMeasurement` | Vendor-neutral observation and fused-measurement records | Timestamp contract and observation metadata should remain stable |
| `Vision`, `VisionIOLimelightBase`, LL3G/LL4 adapters | Multi-source filtering, trust assignment, alerts, MegaTag2 orientation | Field layout/dimensions, thresholds, std-dev strategy, IMU/throttle policy |
| `VisionIOPhotonSim` | PhotonVision camera/field simulation | Camera name, transform, calibration, latency, sight range |
| `VisionIOQuestNav` | Tagless continuous pose-source adapter | Robot-to-Quest transform, latency, trust, battery/tracking policy |
| `ShotCalculator` | Pose/velocity/target suppliers, interpolation, iterative time-of-flight lookahead, per-cycle cache | Remove Hub-specific logging; use only in seasons with this targeting shape |
| `AllianceFlipUtil` | Blue-origin coordinate transforms | Inject field dimensions/alliance rather than reading static game geometry |
| `AutoChooser` registry and `NamedAutoWithPose` | Named command plus starting pose and chooser lifecycle | Game-specific alliance/zone filters belong in a plugin |
| `XOutWhileAligningCommand` | Generic face-heading then brake state machine | Heading source and tolerances |
| `*TuneCommand` | Independent mechanism tuning commands | Bind only in test/tuning OI |
| `elastic-layout.json` | Deployable dashboard artifact | Keep generic Field/Swerve/health/auto tabs; rebuild game widgets |

### Volatile game logic

| Current asset | Why it is volatile | Required destination |
| --- | --- | --- |
| `SuperStructure.java` | Hub/outpost/forced-shot policy, trench behavior, hopper sequencing, match-dependent firing | `game/GameCoordinator.java` plus smaller game state machines |
| `IntakeStateMachine.java` | REBUILT intake/agitation coordination and hopper-full behavior | `game/intake/` |
| `ShooterStateMachine.java` | Fuel launch readiness and disturbance sequencing | `game/scoring/`; retain generic readiness primitives below if useful |
| `TargetSelectionStateMachine.java` | Hub versus passing target selection | `game/targeting/` |
| `HubShiftTracker.java`, game-phase parts of `RobotUtils.java` | REBUILT match timeline and auto-winner rules | `game/MatchPhaseTracker.java` |
| `FieldConstants.java` | 2026 tag layout, Hub/Bump/Trench/Tower geometry | `game/FieldConstants2026.java`; only generic field dimensions/layout loader belongs lower |
| `PositionUtils.java` | Alliance, passing, trench, and no-fly-zone rules | `game/FieldZones.java` |
| `ShooterConstants.java` and shot maps in `Constants.java` | Shooter placement and empirically tuned REBUILT shots | Mechanical offset in robot config; shot maps in game config |
| `RobotContainer.configureBindings()` and `shootAtHubCommand()` | Current driver controls and scoring sequence | `game/GameOI.java` and `game/GameCommands.java` |
| `RobotContainer` hopper-empty/launch tracking | Current auto completion policy | Game auto command factory |
| `AutoChooser.AutoZone` and zone filtering | REBUILT trench/bump/hub zones | Game auto metadata/filter |
| `autos/BLineAutos.java`, `DrivebaseAutos.java`, `BLinePaths.java` | Current path and scoring compositions | Season auto package |
| `src/main/deploy/autos`, `pathplanner`, auto generation scripts | Current field paths and routines | Season deploy assets/scripts |
| `Robot.teleopInit()` auto-winner update and `teleopPeriodic()` | REBUILT match data | Game match-service update called from lifecycle |

### Mixed classes that must be split

| Class | Permanent/semi-permanent part | Volatile part to remove |
| --- | --- | --- |
| `RobotContainer` | Robot-type IO selection, service construction, NT flush, auto warmup | Shot calculators, superstructure construction details, named game commands, all bindings, hopper tracking, systems-test sequence |
| `Constants` | Robot-type detection concept and logging/PDH configuration | 2026 field layout selection, auto winner, all shot maps, game ranges, game timing |
| `Robot` | Logging and command scheduler | Auto winner parsing/logging and dashboard output |
| `CommandSwerveDrivetrain` | Swerve control, pose, vision sink, path adapters, SysId | Global `Constants` selection, duplicated robot config, game comments/assumptions; keep aiming generic via `Supplier<Rotation2d>` |
| `IntakePivot` | Generic position mechanism | `AGITATE_*`, progressive hopper behavior, game-specific state names |
| `Hood` | Generic position mechanism | Duck-zone supplier policy and hood-up game alert |
| `Vision` | Source-agnostic localization | Static `FieldConstants` field dimensions and fixed Quest/camera trust |
| `ShotCalculator` | General moving-target solution | `FieldConstants.Hub.topCenterPoint` log |
| `AutoChooser` | Auto registry, selected start pose, alliance updates | Hard-coded REBUILT zones and robot-specific auto families |

## Framework source notes

### Composition root

`RobotContainer` selects a `Constants.RobotType` from the roboRIO serial number (simulation first,
unknown real hardware defaults to comp bot), then constructs one IO implementation per subsystem.
Missing mechanisms use no-op IO so all configs construct the same object graph without nullable
subsystems. `REPLAY` exists in the enum, although normal non-real detection selects `SIM`; replay
selection must be made explicit in the reusable template.

### IO adapters

- A two-motor `FlywheelIOInputs` is a good example of array-based independent motor health.
- REV adapters omit connection telemetry and often report supply current as zero. The reusable
  standard should not pretend unavailable data was measured; add connection/fault fields or an
  explicit `supplyCurrentAvailable` flag.
- Phoenix 6 practices to retain: cached request objects and `StatusSignal` fields, configured
  update frequencies, `BaseStatusSignal.refreshAll(...)`, `isAllGood(...)` connectivity checks,
  `optimizeBusUtilization()` only after required signals are enabled, and explicit leader/follower
  telemetry.
- REV examples use `SparkMax`/`SparkFlex`, relative encoders, `SparkClosedLoopController`,
  encoder conversion factors, smart current limits, PID/feedforward, leader/followers, and
  `ResetMode`/`PersistMode`. Current REV inputs cannot support meaningful disconnect alerts.
- The current `IndexerIOSim` uses `SparkFlex` while comp/practice IO uses `SparkMax`.
- Control-critical frequencies are inconsistent: 50 Hz for general pivot telemetry, 500 Hz for
  selected flywheel/follower signals, and 50 Hz for general flywheel telemetry, with one stale
  comment saying 200 Hz.

### Simulation

The working patterns are:

- **CTRE:** controller output voltage → WPILib physics model → raw rotor position/velocity written
  to `TalonFXSimState` → inputs read from physics.
- **REV:** controller output voltage → WPILib physics model → `Spark*Sim.iterate(...)` → inputs
  read from physics.

The source uses a general 20 ms mechanism timestep and a 4 ms CTRE swerve notifier. The target uses
deterministic fixed substeps within each robot cycle.

### Swerve and odometry integration

`CommandSwerveDrivetrain` extends the Tuner-generated Phoenix 6
`SwerveDrivetrain<TalonFX, TalonFX, CANcoder>` and implements `Subsystem`.

- Tuner-generated classes define gyro/CAN bus, drive/steer motor arrangements, gains, feedback
  source, slip/current limits, gear ratios, wheel radius, module locations/inversions/offsets, and
  simulation friction/inertia.
- Phoenix 6 owns module kinematics and high-rate pose estimation. On CAN FD the generated default
  odometry rate is 250 Hz; CAN 2.0 is 100 Hz.
- A lazily cached `SwerveDriveState` limits `getStateCopy()` to at most once per scheduler cycle.
  `RobotContainer.preSchedulerUpdate()` calls `clearCachedState()`.
- `periodic()` logs pose, raw heading, measured/target module states, Pigeon pitch/roll/yaw/yaw
  rate, heading setpoint, and vision status. A `Field2d` and SwerveDrive `Sendable` provide
  dashboards.
- Driver perspective is blue-forward/red-180°, applied initially and while disabled.
- SysId routines exist for translation, steer, and heading rotation. Only translation is currently
  selected by `m_sysIdRoutineToApply`.
- The swerve simulation notifier calls `updateSimState(deltaTime, batteryVoltage)` at 4 ms.

### Path preloading (PathPlanner era)

`PathProvider.initialize()` scans and parses all `.path` files, but `PathProvider.fromPathFile()`
has no call sites in the analyzed source. The cache is not demonstrably used by PathPlanner's own
later loads. Keep the warmup command, but either integrate the provider through a supported loading
seam and measure the benefit, or remove the unused cache. The cache does not demonstrably eliminate
auto disk I/O.

The source also configured PathPlanner directly inside the drivetrain with a hard-coded
WoodBot/Drivebase2025 robot config, `ApplyRobotSpeeds`, 20 ms `ChassisSpeeds.discretize`, and
`() -> false` path flipping because alliance-specific variants were used.

### Scheduler shell

The source used `preSchedulerUpdate → CommandScheduler.run → postSchedulerUpdate`. That shell is a
useful migration starting point, but subsystem `periodic()` input/update/apply behavior must be
split into the explicit phases. `RobotService.beforeScheduler/afterScheduler` hooks alone are not a
sufficiently precise final contract.

### Logging and lifecycle

- `Robot` owns metadata, WPILOG/NT4/replay receivers, scheduler lifecycle, and loop timings.
- Brownout voltage is currently `6.3 V`.
- The source mixes log namespaces such as `Vision/Total Detections` (with spaces),
  `Swerve/Using Vision`, `ShotCalculator/...`, `Superstructure/...`, and `Subsystems/...`.
- `CommandLogger` wraps only selected commands; scheduler-wide hooks would give complete coverage.
- Game code reads `DriverStation`, `Timer.getFPGATimestamp()`, `SmartDashboard`, and NetworkTables
  directly, which prevents deterministic replay.
- The Elastic layout contains REBUILT-specific "Can Score in Hub" and "Time Left in Phase"
  widgets.
- `onEnableVision()` changes throttle only. `Vision.enableIMUAssist()` exists but has no call site;
  the LL4 constructor/onDisable selects external seed.

### Copy manifest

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

## Mechanism and vision source notes

### Mechanism lifecycle

`StateMachineSubsystem<I, IO>` is used only by `Indexer`; other mechanisms repeat similar logic.
`IntakeRoller.isJammed()` mutates a timer and is also called during logging; move that calculation
into the update phase and log the cached result.

The `SUPERSTRUCTURE`/`INDEPENDENT` switch is useful for tuning but does not provide explicit
ownership. The target replaces it with coordinated/independent/disabled ownership through the same
arbiter and hard safety.

### Mechanism specifics

- `Flywheel` reads `Constants.getRobotType()` to disable coast on WoodBot. Replace with a
  `coastStrategy` in config.
- The flywheel simulation maps all three velocity methods to the same PID request, so launch and
  recovery logic must be unit-tested separately and the model difference documented.
- `IntakePivot` contributes soft-limit profiles and stall detection; `Hood` contributes position
  readiness and a zeroing command shape. Remove `AGITATE_*`, progressive hopper cycles, duck zones,
  and hood-up game alerts from the generic pivot.
- The source has no elevator implementation; the linear-actuator template is a new sibling, not
  extracted behavior.
- Latching behavior such as the hopper `AGITATING` mode is game policy above the sensor.
- Real and sim pivot/hood gains, travel limits, and controller mappings differ in some adapters.
  Differences must be deliberate.

### Vision

The source has a vendor-neutral localization seam:

1. `VisionIO` implementations produce `PoseObservation[]` and generic camera/device inputs.
2. `Vision` updates and logs all sources, filters observations, computes `Matrix<N3,N1>` standard
   deviations, and accumulates `VisionMeasurement`s.
3. A consumer passes accepted measurements to the drivetrain.
4. `CommandSwerveDrivetrain.addVisionMeasurements()` converts FPGA time with
   `Utils.fpgaToCurrentTime()` and calls CTRE `addVisionMeasurement`.

Supported adapters are Limelight 3G/4 MegaTag2, PhotonVision simulation (multi-tag then
lowest-ambiguity fallback), and QuestNav continuous tagless poses. Disconnect/tracking/battery
alerts and enabled/disabled throttling hooks are present.

- `VisionSimConstants` contains a placeholder camera name/transform and unused single/multi-tag
  std-dev fields.
- `Constants.ROBOT_TO_QUEST` is a zero TODO and is not calibrated hardware config.
- Camera filters use max ambiguity `0.3`, max |Z| `0.75 m`, gyro rate `720°/s`, and heading mismatch
  `120°` as starting values.
- Quest trust starts at `0.02 m`, `0.02 m`, `5°`, which is not calibrated truth.
- The source only implements PhotonVision simulation; a real adapter must process all unread
  results, use multi-tag first with single-tag fallback, and validate closest distance against real
  camera metadata.
- The analyzed `RobotContainer.onEnableVision()` does not call `enableIMUAssist()` even though the
  method exists.
- `hasVisionMeasurements` means measurements were delivered this cycle, not that the estimator
  accepted them.

## Game source notes

Move current game behavior without preserving its hidden writers:

- `SuperStructure`, `IntakeStateMachine`, `ShooterStateMachine`, and `TargetSelectionStateMachine`
  become pure policies producing candidates and game state.
- `shootAtHubCommand()` becomes a bounded behavior with explicit drive/feeder/shooter resources and
  measured completion/failure outcomes.
- Hopper-empty/launch tracking becomes an initialized game event/completion service with replay
  tests, not composition-root state.
- Hub/outpost/passing/trench logic stays in `game`; generic field/vision/alliance utilities receive
  geometry and alliance as inputs.
- `PRE_SHOT_UNJAM_SECONDS` and similar timings live with the policy using them; duplicate unused
  constants are removed.
- Existing scoped commands are migrated to ownership-checked leases before adding new recovery or
  assist behavior.
