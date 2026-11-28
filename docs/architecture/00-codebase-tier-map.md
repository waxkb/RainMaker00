# 00 — Codebase Tier Map

## 1. Architectural objective

RainMaker26 already uses the most important reuse pattern: hardware is injected through AdvantageKit IO interfaces, and high-level coordination is separated from individual motor controllers. The next step is to make the **direction of dependencies** explicit so reusable code never imports the current game.

```text
                       composition only
              Robot / RobotContainer / RobotConfig
                  │            │             │
                  ▼            ▼             ▼
          framework services  drive + vision  game package
                  ▲            ▲             │
                  │            │             ▼
                  └──── generic mechanisms ◀─┘
                               ▲
                               │
                    mechanism IO interfaces
                               ▲
                               │
                 CTRE / REV / sim / no-op IO
```

Allowed dependencies:

- `game` → generic mechanisms, drive commands/signals, vision services, framework utilities, and game configuration.
- `drive` and `vision` → WPILib math, framework contracts, their own configuration, and their vendor adapters.
- generic mechanisms → their own IO interface and framework lifecycle.
- IO implementations → vendor libraries and injected hardware configuration.
- `RobotContainer` → every layer, solely to construct and connect them.

Forbidden dependencies:

- framework/drive/vision/generic mechanism → `SuperStructure`, `FieldConstants.Hub`, `IntakeWantedStates`, shot maps, match rules, or operator controllers.
- subsystem logic → concrete `TalonFX`, `SparkMax`, `SparkFlex`, `CANrange`, or NetworkTables camera objects.
- IO implementations → game state machines or operator input.
- autonomous path-following infrastructure → a particular scoring sequence.

A useful build test is: **delete the game, OI, and game-auto packages; the drive, vision, framework, mechanisms, simulation, and their tests must still compile.**

## 2. What “zero change” means

No FRC source is literally immutable across WPILib and vendor releases. In this guide:

- **Permanent** means no game-specific edits and no mechanical calibration edits. API migrations and annual dependency updates are expected.
- **Semi-permanent** means retain the class contract and data flow, but inject new IDs, geometry, tuning, device models, and mechanism states.
- **Volatile** means expected to be rewritten or replaced for each game without modifying lower tiers.

Generated Tuner constants, CAN IDs, PID gains, camera transforms, wheel dimensions, and shot maps are **configuration**, even when they live beside permanent code.

## 3. Current asset classification

### 3.1 Permanent foundation

| Current asset | Reusable responsibility | Extraction decision |
| --- | --- | --- |
| `Main.java` | Robot entry point | Copy structurally |
| `Robot.java` | `LoggedRobot`, metadata, WPILOG/NT4/replay receivers, scheduler lifecycle, loop timings | Keep shell; remove `AUTO_WINNER`/REBUILT teleop logic and make brownout/logging paths configuration |
| `subsystems/StateMachineSubsystem.java` | Input refresh → state update → output apply → logging lifecycle | Keep and adopt consistently; inject log prefix and add explicit safe-stop lifecycle |
| `subsystems/StateMachineSubsystemIO.java` | Generic IO update contract | Keep |
| `subsystems/ControlState.java` | Coordinated versus independent mechanism control | Keep, but replace stringly/global propagation with a clear owner |
| `utils/CommandLogger.java` | Command start/end telemetry | Keep or replace with scheduler-wide command hooks |
| AdvantageKit annotation processor and `BuildConstants` generation in `build.gradle` | AutoLogged inputs and build provenance | Preserve pattern; update versions annually |
| `Robot.robotPeriodic()` pre/scheduler/post phases | Deterministic service ordering and loop timing | Preserve; move game cache invalidation out of the permanent shell |
| `CommandSwerveDrivetrain` pose, module telemetry, CTRE odometry, simulation loop, SysId, PathPlanner adapter concepts | Swerve and localization foundation | Extract into a game-free drive package; do not copy the current 1,040-line class unchanged |

### 3.2 Semi-permanent structural blueprint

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

### 3.3 Volatile game logic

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

## 4. Mixed classes that must be split

These are the principal barriers to true plug-and-play reuse:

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

## 5. Configuration ownership matrix

| Configuration | Owner | Must not be hard-coded in |
| --- | --- | --- |
| CAN IDs, buses, motor model, inversion, follower wiring | Per-robot `HardwareConfig` | Generic subsystem or coordinator |
| PID/feedforward/current limits | Per-mechanism config, validated on each robot | Game commands/OI |
| Wheel radius, module offsets, encoder offsets, gyro ID | Generated drivetrain definition | Path auto commands or global shot constants |
| PathPlanner mass/MOI/COF/module geometry | Per-drivetrain `PathFollowerConfig` | A second unrelated constants block |
| Camera/Quest transforms, latency, trust, pipelines | Per-robot `VisionConfig` | `Vision` static fields |
| Field tag layout and dimensions | Season `FieldConfig` | `Robot`, mechanism IO, drivetrain |
| Mechanism travel limits and safe positions | Mechanism config | Game coordinator |
| Game landmarks, zones, piece rules, match timeline | Season game config/state machines | Framework, drive, vision, generic mechanisms |
| Controller ports and button mapping | Season OI | Drive and mechanism classes |
| Log paths, PDH ID, brownout threshold | Robot runtime config | Game logic |

## 6. Reuse acceptance rule for every component

Before calling a component permanent or semi-permanent, answer all five questions:

1. **Contract:** What vendor-neutral inputs and outputs does it expose?
2. **Ownership:** Which single class writes its outputs or wanted state?
3. **Configuration:** Which values vary by robot or season, and are they constructor-injected?
4. **Lifecycle:** What happens on construction, disable, enable, interruption, and destruction?
5. **Verification:** Which pure unit test, replay check, simulation assertion, and hardware validation prove the contract?

If a reusable class cannot be instantiated without constructing `SuperStructure`, reading `FieldConstants.Hub`, or selecting a REBUILT shot map, it has not passed the boundary test.
