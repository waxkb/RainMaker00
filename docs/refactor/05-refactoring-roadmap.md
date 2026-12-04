# 05 — Future-Proofing Refactoring Roadmap

## 1. Executive assessment

RainMaker26 already has the right foundational ideas: AdvantageKit AutoLogged IO, constructor injection, physics sim, no-op hardware, CTRE swerve/odometry, source-neutral vision observations, PathPlanner feedforward wiring, and nested coordinator state machines. The main reuse problem is **not absence of abstraction**; it is reusable classes reaching upward into global robot/game state and one oversized composition root.

The safest strategy is a sequence of behavior-preserving extraction PRs, not a clean rewrite. Keep the 107-test baseline green and compare WPILOG state/output streams at each step.

**Extraction is only the entry ticket.** The roadmap is not complete when code is reusable. It must then deliver the canonical [runtime/arbitration/safety](../architecture/04-deterministic-runtime-arbitration-and-safety.md), [controls/autonomy performance](../architecture/05-performance-controls-and-autonomy.md), and [replay/release](../architecture/06-verification-replay-and-release.md) capabilities. Start timing/accuracy instrumentation before optimization and stop adding generic mechanism abstractions once existing behavior is isolated.

### Priority order for competitive value

1. Establish cycle timestamps, freshness, full decision/output tracing and honest on-robot performance baselines.
2. Establish the deterministic runtime seam and automated decision replay while extracting current behavior.
3. Replace unscoped wanted-state writes with formal arbitration and make safety independent of game states.
4. Implement capability-specific degraded modes and validate them through fault injection.
5. Characterize and improve drive, estimator, mechanism, targeting and auto performance against numerical gates.
6. Build the match-log corpus into routine CI and promote changes by measured outcomes.

These workstreams can overlap after their contracts are stable; they do not require a universal mechanism framework first.

## 2. Prioritized coupling findings and concrete fixes

### P0 — Required before calling the framework reusable

#### F1. `RobotContainer` is simultaneously composition root, game factory, OI, auto sequence, and test sequence

**Evidence:** the 813-line class selects all IO, constructs shot calculators and `SuperStructure`, registers game named commands, configures vision/default drive, binds controllers, implements `shootAtHubCommand`, tracks hopper launches, performs systems tests, and handles lifecycle/cache/NT flushing.

**Refactor:**

1. Create `RobotFactory`/`RobotConfig` composition classes for each physical robot.
2. Move shot calculator creation and maps to game config/factory.
3. Move `SuperStructure` creation to `game/GameCoordinatorFactory`.
4. Move path-following game registration to `game/GameAutoCommands`.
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
3. Introduce constructor-injected `DriveConfig` with max speeds, drive request type, deadbands, heading gains, and `BLinePathFollowerConfig`.
4. Move BLine setup into an adapter constructed with the drive API.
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
2. Extract `Pivot` from `IntakePivot`/`Hood` and `Roller` from indexer/hopper/intake roller only where measured contracts actually match; retain custom mechanisms otherwise.
3. Move agitation, ducking, shooting assistance, unjam attempts, and forced behavior to game policies producing intents.
4. Split acquisition, decision, control and output phases; reuse `StateMachineSubsystem` only where it fits and inject log names.
5. Route coordinated/independent ownership through resource leases and define mechanism-specific disabled/fault responses.

**Acceptance:** generic mechanism tests instantiate without `Constants` or `SuperStructure`; state/output behavior matches old code for each robot config; stale releases cannot write; disabled/fault responses are validated; game-only tests own agitation/shooting transitions.

### P1 — Required for robust multi-robot, vision, auto, and replay reuse

#### F5. Vision is structurally reusable but statically bound to 2026/global config

**Evidence:** `Vision` reads `FieldConstants.fieldLength/Width`; Limelight base reads `FieldConstants.FIELD_LAYOUT`; LL4 reads `Constants` throttle; Quest reads `Constants.ROBOT_TO_QUEST`; trust/filter values are static. `VisionSimConstants` has placeholder camera identity/transform.

**Refactor:**

1. Add `VisionConfig` and per-source `CameraConfig`/`QuestConfig` constructor inputs.
2. Inject field layout/dimensions and source-specific filters/trust.
3. Validate unique `VisionIO.getName()` values instead of silently overwriting a map entry.
4. Log accepted measurement poses/std-devs, frame age, and per-reason rejection counts.
5. Replace the default-command measurement drain with deterministic acquisition-stage delivery through an immutable `VisionMeasurementSink` batch, including source/sequence ordering and queue-overflow policy.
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

**Acceptance:** normal finish, timeout, interruption, disable, and auto→teleop all restore the path follower's normal rotation controller.

#### F10. Replay decisions use unlogged external state and wall-clock timers

**Evidence:** `SuperStructure`, `HubShiftTracker`, `PositionUtils`, `AllianceFlipUtil`, and drive commands query `DriverStation`; shooter/intake/auto classes use `Timer.getFPGATimestamp()` or `Timer`; dashboard/NT values are also read directly.

**Refactor:**

1. Route DS/match data through the environment inputs in F3.
2. Inject a replay-aware seconds supplier and implement state timing from logged time; audit WPILib debouncers/timers for replay behavior rather than assuming they are replay-safe.
3. Treat tuning/chooser inputs as explicit logged inputs.
4. Keep hardware NT reads in IO layers only.
5. Record all wanted/internal states and readiness inputs for diffing.

**Acceptance:** repeated replay of the same WPILOG yields equivalent mechanism requests/state transitions at every logged cycle; no wall-clock dependence in pure game tests.

### P2 — Existing hygiene follow-ups (not competitive completion)

These remain useful, but none substitutes for measured controls, independent safety, fault recovery or performance verification.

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
    runtime/                       explicit cycle phases, immutable snapshots, output commit
    arbitration/                   resources, candidates, leases/epochs, grant trace
    safety/                        interlocks, faults, capabilities, power/collision constraints
    logging/                       metadata, environment IO, command/decision instrumentation
    subsystem/                     small lifecycle contracts, optional stable base classes
    time/                          replay-aware clock/timers
    util/                          generic geometry/alliance utilities

  drive/
    CommandSwerveDrivetrain.java   game-free CTRE integration
    PhoenixSwerveDrivetrain.java   neutral generated-code base
    DriveSignals.java
    DriveCommands.java
    DriveConfig.java
    BLinePathFollower.java
    BLinePathFollowerConfig.java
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

  performance/                     scorecards, budgets, characterization result readers

  test/                            deterministic simulation/fault-injection harness
  replay/                          decision replay runner and corpus tooling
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
    BLinePathFollowerConfig pathFollower) {}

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
- Arbitration candidate permutation, atomic resources, priority/lease/epoch, preemption and stale-release properties.
- Safety/fault/capability tables, stale feedback, safe responses and collision/power constraints.
- Auto metadata filtering, measured-state completion and command timeout/cleanup.
- Config validation and CAN uniqueness.

### Simulation tests

The current automated sim runs 2 seconds startup, 10 seconds autonomous, 2 seconds disabled and fails on exceptions. Extend it to assert:

- Finite/bounded poses and mechanism states; no unexpected alerts.
- A drive path changes pose in the expected direction and ends.
- Vision produces accepted measurements and no unbounded list growth.
- Granted intents reach expected committed mechanism outputs; disable/faults apply the configured safe responses.
- No loop-overrun explosion; no unhandled exception/error.
- Drive-only sim starts without game objects.

### Replay and performance tests

- Log scripted and real-match drive/vision/game scenarios with config/calibration hashes and async sequence ordering.
- Replay twice and compare accepted vision measurements, intent grants/epochs, faults, safety transformations, mechanism requests, and auto transitions at the first divergent cycle.
- Treat vendor physics/logging differences intentionally; compare deterministic decision outputs separately from floating-point physics.
- Test missing DS/message, tunables, queue bursts, stale observations and injected faults as logged inputs.
- Maintain a versioned full-match regression corpus in routine CI; never automatically bless changed golden outputs.
- Measure p50/p95/p99/p99.9/max stage and total loop duration, overrun/GC/queue rates and physical latency/accuracy distributions on the roboRIO and hardware.
- Publish per-auto phase/total time, tracking error, mechanism readiness, target convergence/failure and recovery scorecards.

### Hardware checkouts

- Every physical robot identity selects the right config; unknown identity is visible.
- CAN health, motor direction, follower alignment, encoder units, soft limits, zeroing, current limits.
- Swerve module offsets/order, driver perspective, SysId, BLine geometry and constraints.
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
- `./gradlew simulateJava -PautomatedTest=true` with physical/fault assertions
- Full deterministic decision-replay corpus and randomized arbitration/fault sequences
- BLine missing/orphan path audit
- Package-cycle, forbidden-clock/DS/dashboard-read and logging-schema checks
- Algorithmic allocation/work-budget regression checks; absolute timing gates on target hardware

## 7. Migration sequence and acceptance gates

| Stage | Scope | Gate to proceed |
| --- | --- | --- |
| 0. Baseline and measurement | Freeze behavior/tests; capture match logs; instrument cycle stages, freshness, latency, accuracy and current behavior | Reference WPILOG/corpus and numerical baseline available; no unexplained timing blind spots |
| 1. Config/dead-code inventory | Validate configuration, hashes and actual call sites; remove unused alternates | No behavior diff; all robot variants construct with explicit identity/calibration |
| 2. Composition split | Extract factories, game commands, OI and auto providers | Composition-only root; existing bindings/auto compare equal; no new generic mechanism hierarchy |
| 3. Deterministic runtime seam | Explicit acquire/estimate/intent/control/commit phases; neutral drive; logged environment/time/queue order | Same-cycle consistency; all drivetrains operate; decision replay matches baseline |
| 4. Formal arbitration | Resource candidates, priorities, leases/epochs, atomic grants and token cleanup | Permutation/preemption/stale-release/disable tests pass; OI/auto/recovery conflict scenarios replay exactly |
| 5. Independent safety and faults | Mechanism safe responses, interlocks, collision/power policy, capabilities and degraded modes | Full fault matrix, stale feedback, collision/power and reset/recovery tests pass |
| 6. Physical control extraction | Extract only stable mechanism contracts; continuous references, readiness, real/sim health parity | No game imports; output traces match or approved improvements are measured; custom mechanisms remain custom |
| 7. Estimation and vision integrity | Injected config, calibrated trust, innovation/quarantine/reset transactions and lifecycle fix | Multi-source sim/replay/hardware, loss/reacquisition and covariance/error gates pass |
| 8. Bounded autonomous behavior | Metadata chooser, measured-state phase triggers, deadlines and bounded recovery | Both alliances/all autos; timeout/fault/interrupt/disable; auto time/success gates pass |
| 9. Performance optimization | Drive traction/power, coupled motion, latency compensation, targeting/readiness and measured replanning only where justified | Candidate beats baseline on accuracy/time/reliability without timing or safety regression |
| 10. Competition release system | Full corpus CI, endurance/resource tests, hardware scorecards and immutable release provenance | All numerical gates and physical robot sign-off pass for the exact deployed hashes |

## 8. Definition of done: foundation and competitive system

The **foundation** is reusable when:

1. Drive-only startup needs only robot identity/generated drive config and vision calibration—no dummy game maps.
2. Adding a standard mechanism does not require changes to swerve, `Robot`, or unrelated framework code; unique mechanisms need no artificial template.
3. Replacing field layout, rules, OI, targeting and autos occurs inside `game` and season config only.
4. No lower class imports game/global mutable state; real, sim, no-op and replay share explicit unit/validity contracts.
5. Dependency, build, simulation and basic hardware gates pass.

The **competitive system** is complete only when additionally:

1. Every cycle has an immutable timestamped snapshot and every output has arbitration/control/safety provenance.
2. OI, auto, assistance and recovery coexist through tested leases/epochs without stale releases or ambiguous conflicts.
3. Disabling/interruption/faults select validated mechanism-specific responses, and partial failures retain explicitly legal capabilities.
4. Match/test logs automatically regression-test decisions, with configuration/calibration provenance and first-divergence diagnostics.
5. Runtime latency/jitter/resource use, drive/pose/mechanism/target accuracy, auto time/success and recovery meet numerical gates on hardware.
6. Power, traction, collision and feedback-validity constraints hold independently of game requests.
7. Performance work is promoted against a simpler measured baseline; abstraction growth alone earns no release credit.

Until the first group holds, describe assets as “reusable patterns.” Until both groups hold, do not describe the result as an elite robot architecture.
