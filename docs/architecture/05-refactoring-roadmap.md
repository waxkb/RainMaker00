# 05 — Future-Proofing Refactoring Roadmap

## 1. Executive assessment

RainMaker26 already has the right foundational ideas: AdvantageKit AutoLogged IO, constructor injection, physics sim, no-op hardware, CTRE swerve/odometry, source-neutral vision observations, PathPlanner feedforward wiring, and nested coordinator state machines. The main reuse problem is **not absence of abstraction**; it is reusable classes reaching upward into global robot/game state and one oversized composition root.

The safest strategy is a sequence of behavior-preserving extraction PRs, not a clean rewrite. Keep the 107-test baseline green and compare WPILOG state/output streams at each step.

## 2. Prioritized coupling findings and concrete fixes

### P0 — Required before calling the framework reusable

#### F1. `RobotContainer` is simultaneously composition root, game factory, OI, auto sequence, and test sequence

**Evidence:** the 813-line class selects all IO, constructs shot calculators and `SuperStructure`, registers game named commands, configures vision/default drive, binds controllers, implements `shootAtHubCommand`, tracks hopper launches, performs systems tests, and handles lifecycle/cache/NT flushing.

**Refactor:**

1. Create `RobotFactory`/`RobotConfig` composition classes for each physical robot.
2. Move shot calculator creation and maps to game config/factory.
3. Move `SuperStructure` creation to `game/GameCoordinatorFactory`.
4. Move PathPlanner game registration to `game/GameAutoCommands`.
5. Move all controller fields/bindings to `drive/DriverOI` and `game/GameOI`.
6. Move `shootAtHubCommand` and hopper tracking to `game/GameCommands`.
7. Move `runSystemsTest` to test-only command factories.
8. Leave only construction, service lifecycle delegation, auto selection, and post-scheduler NT flush.

**Acceptance:** no `IntakeWantedStates`, `SuperWantedStates`, `ShotCalculator`, or button constants in the final composition root except constructing/passing game factories. Drive-only composition does not construct any game object or placeholder shot map.

#### F2. The shared swerve class is tied to WoodBot and global robot selection

**Evidence:** `CommandSwerveDrivetrain extends WoodBotDrivetrain.TunerSwerveDrivetrain`; `configureAutoBuilder()` branches on `Constants.getRobotType()`; maximum speeds also come from static `Constants`.

**Refactor:**

1. Add a neutral `PhoenixSwerveDrivetrain` base (or directly extend `SwerveDrivetrain<TalonFX,TalonFX,CANcoder>`).
2. Have all generated factories pass only `SwerveDrivetrainConstants` and module constants.
3. Introduce constructor-injected `DriveConfig` with max speeds, drive request type, deadbands, heading/path gains, and `PathFollowerConfig`.
4. Move PathPlanner/BLine setup into adapters constructed with the drive API.
5. Delete or explicitly repurpose the unreferenced `TunerConstants.java` so only one config exists per robot.

**Acceptance:** comp, practice, WoodBot, Drivebase2025, and sim instantiate without importing WoodBot from shared code; all existing drive tests and hardware checkout pass.

#### F3. Game state is embedded in permanent robot/global code

**Evidence:** `Robot.teleopInit()` writes `Constants.AUTO_WINNER`; `teleopPeriodic()` logs/displays it. `Constants` also loads the 2026 field and contains shot maps and game ranges. `SuperStructure` directly reads DS match/alliance/game message.

**Refactor:**

1. Remove all game fields/methods from `Robot` and permanent `Constants`.
2. Add AutoLogged `RobotEnvironmentIO/Inputs` captured once per cycle.
3. Implement `game/GameRules` and `MatchPhaseTracker` against that snapshot.
4. Keep `RobotUtils.isUsbWriteable()` in runtime logging; move auto-winner/hub/checkpoint functions to game rules.
5. Delete static mutable `AUTO_WINNER`; derive it in the game environment/rules service.

**Acceptance:** `Robot` has no REBUILT symbols; replay tests produce identical hub/game decisions; missing alliance/message has a defined default.

#### F4. Generic mechanisms contain robot/game policy

**Evidence:** `Flywheel` and `IntakeRoller` branch on WoodBot; `IntakePivot` implements progressive hopper agitation; `Hood` consumes duck policy; `ShooterStateMachine` also branches on WoodBot; all log under hard-coded `Superstructure` paths.

**Refactor:**

1. Inject mechanism behavior config (`useVelocityIntake`, `coastRPM`, `kickerPreloadStrategy`) rather than query robot type.
2. Extract `Pivot` from `IntakePivot`/`Hood` and `Roller` from indexer/hopper/intake roller.
3. Move agitation, ducking, shooting assistance, unjam attempts, and forced behavior to game controllers.
4. Adopt `StateMachineSubsystem` across mechanisms and inject log names.
5. Define one coordinated/independent ownership manager with safe transitions and disable stop.

**Acceptance:** generic mechanism tests instantiate without `Constants` or `SuperStructure`; state/output behavior matches old code for each robot config; game-only tests own agitation/shooting transitions.

### P1 — Required for robust multi-robot, vision, auto, and replay reuse

#### F5. Vision is structurally reusable but statically bound to 2026/global config

**Evidence:** `Vision` reads `FieldConstants.fieldLength/Width`; Limelight base reads `FieldConstants.FIELD_LAYOUT`; LL4 reads `Constants` throttle; Quest reads `Constants.ROBOT_TO_QUEST`; trust/filter values are static. `VisionSimConstants` has placeholder camera identity/transform.

**Refactor:**

1. Add `VisionConfig` and per-source `CameraConfig`/`QuestConfig` constructor inputs.
2. Inject field layout/dimensions and source-specific filters/trust.
3. Validate unique `VisionIO.getName()` values instead of silently overwriting a map entry.
4. Log accepted measurement poses/std-devs, frame age, and per-reason rejection counts.
5. Replace the default-command measurement drain with a synchronous `VisionMeasurementSink`, or explicitly document synchronous consumption of the mutable list.
6. Separate generic pose service from camera control commands.

**Acceptance:** the same vision package runs against a different field layout by changing config only; multi-camera + Quest sim and replay pass; no camera command interrupts localization.

#### F6. LL4 lifecycle has an integration gap to resolve before extraction

**Evidence:** `Vision.enableIMUAssist()` and `VisionIOLimelight4.enableIMUAssist()` exist, but no production call site was found. `onEnableVision()` only sets throttle; constructor/disable select external seed.

**Refactor:** make the lifecycle table explicit and call `vision.enableIMUAssist()` at the intended enable transition if that is the desired LL4 mode. Test disabled → enabled → disabled and code restart behavior. This is a **verify/fix** finding, not a recommendation to copy current behavior blindly.

**Acceptance:** logs/NT prove external seed while disabled and internal+external assist while enabled, with correct throttle in each mode.

#### F7. Autonomous selection mixes generic registry with game zones and robot-specific names

**Evidence:** `AutoChooser` constructs game autos, knows Drivebase2025, filters by name prefixes, and defines REBUILT trench/bump/hub zones. `BLineAutos` takes concrete `SuperStructure` and a shot command supplier.

**Refactor:**

1. Define `AutoRoutine(name, command, startingPose, supportedRobots, alliances, zone)`.
2. Keep registry/chooser/start-pose lifecycle generic; inject season auto providers and filters.
3. Keep game path compositions in game autos; path libraries expose only path commands.
4. Replace prefix-based exceptions with metadata.
5. Preserve named-command registration ordering and warmup.

**Acceptance:** generic chooser tests use fake routines with no game field classes; season filters are separately tested for both alliances/zones.

#### F8. Path preload and stateful auto completion contain dead/unverified seams

**Evidence:** `PathProvider.fromPathFile()` has no call sites. `hopperEmptyAndNotShooting()` and `resetHopperEmptyAndNotShootingTracker()` have no call sites; the active `shootAtHubCommand()` is timeout-based. `RobotContainer.PRE_SHOT_UNJAM_SECONDS` is unused while `SuperStructure` has a different used value.

**Refactor:**

- Integrate and measure path cache through a supported API or remove it; retain `FollowPathCommand.warmupCommand()`.
- If early auto exit is desired, implement it as a command with tracker initialization in `initialize()`, a timeout, tests, and an explicit timeout outcome. Otherwise remove dead code.
- Remove duplicate/unused timing constants.

**Acceptance:** first-path loading is measured; every auto completion condition has initialization, normal finish, timeout, interruption, and tests.

#### F9. Static/global path controls need command-scoped cleanup

**Evidence:** `PPHolonomicDriveController.overrideRotationFeedback(...)` is static/global; the drive class provides set/clear methods and disable clears it. Correctness depends on every caller clearing it.

**Refactor:** encapsulate override in a command wrapper whose `finallyDo` always calls clear; retain disable cleanup as a second safety net. Log active state and target. Never leave cleanup only to the next auto.

**Acceptance:** normal finish, timeout, interruption, disable, and auto→teleop all restore PathPlanner's normal rotation controller.

#### F10. Replay decisions use unlogged external state and wall-clock timers

**Evidence:** `SuperStructure`, `HubShiftTracker`, `PositionUtils`, `AllianceFlipUtil`, and drive commands query `DriverStation`; shooter/intake/auto classes use `Timer.getFPGATimestamp()` or `Timer`; dashboard/NT values are also read directly.

**Refactor:**

1. Route DS/match data through the environment inputs in F3.
2. Inject a replay-aware seconds supplier and implement state timing from logged time; audit WPILib debouncers/timers for replay behavior rather than assuming they are replay-safe.
3. Treat tuning/chooser inputs as explicit logged inputs.
4. Keep hardware NT reads in IO layers only.
5. Record all wanted/internal states and readiness inputs for diffing.

**Acceptance:** repeated replay of the same WPILOG yields equivalent mechanism requests/state transitions at every logged cycle; no wall-clock dependence in pure game tests.

### P2 — Improve maintainability, diagnostics, and performance

#### F11. Hardware adapters are duplicated and have inconsistent health/sim semantics

**Evidence:** CB/PB/WB classes repeat nearly identical motor configuration with different constants. REV indexer/intake/kicker inputs lack connected health and often set supply current to zero. Sim motor models/gains/limits differ from real classes; several sim methods are TODO or simplified.

**Refactor:**

1. Parameterize one `IOTalonFX`/`IOSpark` implementation per mechanism using hardware config; retain thin robot factory selection instead of full CB/PB clones.
2. Add connection/fault/availability fields consistently and avoid reporting estimated/zero data as measured supply current.
3. Share real/sim configuration records and document any intentional controller approximation.
4. Aggregate simulation battery current globally.
5. Check config status and raise actionable alerts.

**Acceptance:** per-robot configuration tests, no false no-op alerts, real/sim unit parity, sim disconnect/jam tests, battery sag uses total current.

#### F12. Logging namespaces and dashboard publication are inconsistent

**Evidence:** keys contain spaces in some places (`Using Vision`, `Total Detections`) and inconsistent roots (`ShotCalculator`, `Superstructure`, `Subsystems`). Many values are sent to both `Logger` and `SmartDashboard`.

**Refactor:** adopt one schema, cache static keys, migrate Elastic/layout references in the same PR, and publish only live-required values to NT. Add scheduler-wide command lifecycle logging or wrap every command consistently.

**Acceptance:** schema documentation matches actual log; no dashboard topic regressions; loop overrun rate does not increase; every command start/end/interruption is visible.

#### F13. Auto/field scripts and comments can drift from implementation

**Evidence:** some existing docs describe older BLine organization; `TunerConstants` is unused; duplicate `Constants.FIELD_LAYOUT` has no consumers; `VisionSimConstants` contains unused std-dev fields; snapshot timer has no elapsed behavior.

**Refactor:** remove dead code/config or complete the intended feature, generate component inventories from source where possible, and make CI path audits/dependency checks fail on missing references. Treat source and tests as the contract, not stale comments.

**Acceptance:** no unused alternate drivetrain/field config; docs link to current classes; path and package checks run in CI.

## 3. Proposed target package layout

```text
src/main/java/frc/robot/
  Main.java
  Robot.java                       logging + scheduler only
  RobotContainer.java              composition + lifecycle delegation only

  framework/
    logging/                       metadata, environment IO, command instrumentation
    subsystem/                     StateMachineSubsystem, ControlState
    time/                          replay-aware clock/timers
    util/                          generic geometry/alliance utilities

  drive/
    CommandSwerveDrivetrain.java   game-free CTRE integration
    PhoenixSwerveDrivetrain.java   neutral generated-code base
    DriveSignals.java
    DriveCommands.java
    DriveConfig.java
    PathPlannerAdapter.java
    BLineAdapter.java              optional
    generated/                     annual Tuner output

  vision/
    Vision.java
    VisionIO.java
    VisionMeasurement.java
    VisionConfig.java
    limelight/
    photon/
    quest/

  mechanisms/
    roller/
    flywheel/
    pivot/
    linear/
    sensor/

  config/
    RobotIdentity.java
    RuntimeConfig.java
    CompBotFactory.java
    PracticeBotFactory.java
    SimFactory.java

  game/                            replace each season
    GameCoordinator.java
    GameCommands.java
    GameOI.java
    GameConfig.java
    GameField.java
    GameRules.java
    intake/
    scoring/
    autos/

  test/                            framework simulation harness
```

This is a destination, not a recommendation to rename everything in one PR. First split responsibilities, then move packages with compatibility tests.

## 4. Suggested configuration records

These are examples of ownership, not mandatory exact signatures:

```java
public record DriveConfig(
    LinearVelocity maxSpeed,
    AngularVelocity maxAngularSpeed,
    double controllerDeadband,
    DriveRequestType driveRequestType,
    HeadingControllerConfig heading,
    PathFollowerConfig pathPlanner) {}

public record HardwareConfig(
    String canBus,
    int leaderCanId,
    int[] followerCanIds,
    double sensorToMechanismRatio,
    boolean inverted,
    CurrentLimitsConfig currentLimits) {}

public record VisionSourceConfig(
    String name,
    Transform3d robotToSensor,
    boolean acceptMeasurements,
    double latencySeconds,
    SourceTrustConfig trust) {}
```

Validate at construction:

- IDs nonnegative and unique on the same bus.
- Ratios/radii/mass/MOI positive and finite.
- Min < max travel and safe position in range.
- Tolerances/timeouts positive.
- Camera transforms explicitly calibrated on real robots.
- Path module locations/order match Tuner output.
- No missing required interpolation map entries or invalid speed normalization.

## 5. Testing additions needed for modularity

### Pure unit tests

- Generic mechanism state/output/readiness with fake IO.
- Pivot/linear clamping, soft-limit profile, stall and zero timeout.
- Roller jam timing and game retry policy.
- Vision each rejection reason, std-dev selection, duplicate source names, timestamps.
- Game coordinator full transition table using fake readiness and environment.
- Auto metadata filtering and command timeout/cleanup.
- Config validation and CAN uniqueness.

### Simulation tests

The current automated sim runs 2 seconds startup, 10 seconds autonomous, 2 seconds disabled and fails on exceptions. Extend it to assert:

- Finite/bounded poses and mechanism states; no unexpected alerts.
- A drive path changes pose in the expected direction and ends.
- Vision produces accepted measurements and no unbounded list growth.
- State requests reach expected mechanism outputs; disable zeroes them.
- No loop-overrun explosion; no unhandled exception/error.
- Drive-only sim starts without game objects.

### Replay tests

- Log a scripted drive/vision/game scenario.
- Replay twice and compare accepted vision measurements, wanted/internal states, mechanism requests, and auto transitions.
- Treat vendor physics/logging differences intentionally; compare deterministic decision outputs separately from floating-point physics.
- Test missing DS/message and tunables as logged inputs.

### Hardware checkouts

- Every physical robot identity selects the right config; unknown identity is visible.
- CAN health, motor direction, follower alignment, encoder units, soft limits, zeroing, current limits.
- Swerve module offsets/order, driver perspective, SysId, PathPlanner geometry.
- Camera transforms/gyro orientation/LL4 IMU lifecycle/Quest seed and reacquisition.
- Every OI action and disable/interruption at low speed before full power.

## 6. Architecture checks in CI

Without adding a new dependency, a small source-check script can reject forbidden imports. An ArchUnit-style test is another option if the team approves the dependency.

Required rules:

```text
framework/** must not import game/** or frc.robot.Constants
drive/**    must not import game/**, generated/WoodBotDrivetrain, or CommandXboxController
vision/**   must not import game/** or CommandSwerveDrivetrain
mechanisms/** (except IO implementations) must not import com.ctre/com.revrobotics
game/**     must not import com.ctre/com.revrobotics hardware or LimelightHelpers
```

Also run:

- `./gradlew build test spotlessCheck`
- `./gradlew simulateJava -PautomatedTest=true` with assertions
- PathPlanner/BLine missing/orphan path audit
- Optional package-cycle and logging-schema checks

## 7. Migration sequence and acceptance gates

| Stage | Scope | Gate to proceed |
| --- | --- | --- |
| 0. Baseline | Freeze current behavior, retain 107 tests, capture representative logs | Build/test/sim green; reference WPILOG available |
| 1. Dead-code/config inventory | Remove or mark unused config, document actual call sites, add config validation | No behavior diff; all robot variants construct |
| 2. Composition split | Extract factories, game commands, OI, auto providers | `RobotContainer` composition-only; existing bindings/auto compare equal |
| 3. Neutral drive | Neutral CTRE base, injected drive/path config, optional BLine adapter | All drivetrains drive/fuse/follow paths; no WoodBot/global dependency |
| 4. Environment/replay | AutoLogged DS/time inputs, pure game rules | Replay decision diff passes; game removed from `Robot` |
| 5. Generic mechanisms | Roller/pivot/flywheel/sensor extraction and shared base | No game imports; state/output logs match; independent/disable safe |
| 6. Vision config/service | Injected field/source config, lifecycle fix, sink integration | Multi-source sim/replay/hardware vision gates pass |
| 7. Auto/game finalization | Metadata chooser, finite game commands, full cleanup | Both alliances/all autos, timeout/interrupt/disable tests pass |
| 8. Optimization | Logging schema, REV health, sim battery, CI architecture rules | No loop regression; full CI and robot sign-off |

## 8. Definition of true plug-and-play

A future season is plug-and-play when all of the following are true:

1. Starting a drive-only robot requires editing only robot identity/generated drive config and vision calibration—no dummy shooter/game maps.
2. Adding a standard mechanism requires a config plus real/sim IO implementation, not changes to swerve, `Robot`, or game-independent framework code.
3. Replacing field layout, game rules, OI, shot logic, and autos occurs inside `game` and season config only.
4. No permanent/semi-permanent class imports a game class or global mutable game constant.
5. Real, sim, no-op, and replay configurations share mechanism logic and unit contracts.
6. Disabling or interrupting any action leaves mechanisms and global path controls safe.
7. Logs contain enough environment/input/state/output data to reproduce and diagnose behavior.
8. Build, unit, simulation, replay, package-boundary, and physical robot gates all pass.

Until those gates hold, describe assets as “reusable patterns” rather than “zero-change code.”
