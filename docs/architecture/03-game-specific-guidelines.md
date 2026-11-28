# 03 — Game-Specific Architecture Guidelines (Volatile Logic)

## 1. Boundary: the game is a replaceable client

The permanent and semi-permanent layers provide motion, sensing, localization, path following, logging, and lifecycle. The volatile layer answers only:

- What is the robot trying to do?
- Which game piece/target/zone is relevant?
- Are game rules and mechanism readiness conditions satisfied?
- What should happen next, and when should the action stop?
- Which physical input requests that behavior?

It must not answer how a TalonFX is configured, how a CANrange is read, how CTRE fuses vision, or how PathPlanner applies wheel feedforward.

### Target package boundary

```text
frc.robot
  framework/                    permanent
  drive/                        permanent core + annual drive config
  vision/                       semi-permanent localization
  mechanisms/                   semi-permanent generic hardware wrappers
  config/                       physical robot composition/calibration
  game/
    GameCoordinator.java        volatile wanted/internal states
    GameCommands.java           volatile reusable sequences
    GameOI.java                 volatile controller bindings
    GameField.java              volatile landmarks/zones
    GameRules.java              volatile match/game-piece rules
    GameConfig.java             volatile setpoints/maps/timing
    autos/                      volatile auto compositions
```

`RobotContainer` is allowed to import both `config` and `game` because it is the composition root. No arrow points from framework/drive/vision/mechanisms back into `game`.

## 2. Stable services exposed to the game

Prefer a small set of explicit dependencies over passing the entire `RobotContainer` or a service locator.

```java
// Conceptual API; names may match the new season's mechanisms.
public record GameServices(
    DriveSignals driveSignals,
    DriveCommands driveCommands,
    IntakeMechanism intake,
    ScoringMechanism scoring,
    GamePieceSensors sensors,
    RobotEnvironmentInputs environment) {}

public interface ShotSource {
  ShotSolution calculateShot();
}

public record ShotSolution(
    Rotation2d robotHeading,
    double flywheelRPM,
    double hoodDegrees,
    double timeOfFlightSeconds,
    boolean valid) {}
```

The existing `ShotCalculator` is a good dependency-inversion example: pose, target, and velocity enter through suppliers; maps/offsets/range enter through `RobotShootingInfo`. Remove its Hub-specific log before treating it as generic.

### Game coordinator contract

A coordinator such as the current `SuperStructure` should:

- Extend `SubsystemBase` or be updated by exactly one scheduler service.
- Expose wanted-state requests and read-only internal state/readiness.
- Own all writes to child mechanism **wanted states**.
- Consume generic mechanism state, drive signals, sensor inputs, and an immutable logged match environment.
- Contain no motor objects, CAN IDs, NT camera objects, `SwerveRequest`, controller objects, or filesystem paths.
- Split large independent policies into nested classes like current `IntakeStateMachine`, `ShooterStateMachine`, and `TargetSelectionStateMachine`.
- Run `update` before `apply`, cache each calculated shot once per loop, and log every readiness gate.
- Define `IDLE`/disable/default behavior and reset timers/latches on entry/exit.

A coordinator should not grow into a second hardware layer. If it calls `setDutyCycle`, `setPosition`, `setControl`, or a concrete motor directly, move that behavior into the mechanism.

### Environment input boundary

Replace direct game reads of `DriverStation` with one logged snapshot:

```java
@AutoLog
public class RobotEnvironmentInputs {
  public boolean enabled = false;
  public boolean autonomous = false;
  public boolean teleop = false;
  public boolean dsAttached = false;
  public String alliance = "UNKNOWN";
  public String gameSpecificMessage = "";
  public double matchTimeSeconds = Double.NaN;
  public double timestampSeconds = 0.0;
}
```

A framework IO adapter fills this once per loop. Game rules consume the snapshot. This makes REBUILT-style auto-winner and match-phase rules testable and replayable without embedding them in `Robot` or static `Constants.AUTO_WINNER`.

## 3. Two valid state-request command patterns

RainMaker26 intentionally uses fire-and-forget state transitions. Keep the pattern, but choose explicitly between persistent and scoped requests.

### Persistent wanted-state transition

Use for PathPlanner event markers and mode changes where later game logic owns the next transition:

```java
public Command requestState(GameState state) {
  return Commands.runOnce(() -> setWantedState(state), this);
}
```

This ends immediately; the coordinator's periodic state machine continues. It requires a single state writer and an explicit safe default at the end of auto/disable.

### Scoped request with automatic release

Use for held buttons and command sequences:

```java
public Command holdState(GameState active, GameState released) {
  return Commands.startEnd(
      () -> setWantedState(active),
      () -> setWantedState(released),
      this);
}
```

This runs until interrupted and guarantees release on normal end/interruption. It is preferable to separate `whileTrue` and `onFalse` bindings when the active/released states form one action.

### Direct mechanism commands

Use only in independent/test mode or for mechanisms not owned by a coordinator:

```java
roller.runDutyCycleCommand(() -> 0.4) // requires roller; runEnd stops on exit
pivot-zero command                    // owns pivot; has timeout and stop cleanup
```

Never run direct mechanism output commands while the same mechanism's coordinated `applyState()` is active.

## 4. Command composition contract

Use WPILib composition semantics exactly:

| Composition | Ends when | Typical use |
| --- | --- | --- |
| `a.andThen(b)` | Both complete in order | Path, then score |
| `a.alongWith(b)` | **All** commands complete | Two finite actions together |
| `a.raceWith(b)` | **Any** command completes | Wait versus competing condition |
| `a.deadlineFor(b)` | **`a` (the deadline)** completes; interrupts `b` | Path drives while intake runs |
| `a.withTimeout(t)` | `a` ends or timeout expires | Bounded readiness wait |
| `runOnce` | Immediately | Wanted-state transition |
| `run`/`runEnd`/`startEnd` | Not on its own | Continuous control; needs interruption/deadline |

Every game sequence must document:

- Subsystem requirements and single writer.
- Normal finish condition.
- Timeout for every external readiness wait that could stall auto.
- Interruption and release state.
- Global cleanup (especially `PPHolonomicDriveController.clearRotationFeedbackOverride()`).
- Sensor/no-data behavior and whether a timeout counts as success or failure.
- Logging name and key transitions.

### Proposed game command factory

```java
public final class GameCommands {
  private static final double SCORING_TIMEOUT_SECONDS = 5.0;

  private final GameCoordinator game;
  private final DriveCommands drive;
  private final ShotSource shotSource;

  public Command scoreWhileDriving(DoubleSupplier xMps, DoubleSupplier yMps) {
    return game
        .holdState(GameState.SCORING, GameState.DEFAULT)
        .alongWith(drive.faceHeading(xMps, yMps, () -> shotSource.calculateShot().robotHeading()))
        .withTimeout(SCORING_TIMEOUT_SECONDS)
        .finallyDo(game::stopScoring);
  }

  public Command scoreUntilEmpty(double timeoutSeconds) {
    return Commands.waitUntil(game::scoringContainerEmpty)
        .withTimeout(timeoutSeconds)
        .deadlineFor(game.holdState(GameState.SCORING, GameState.DEFAULT))
        .finallyDo(game::stopScoring);
  }
}
```

In the second example, the wait is the deadline; the continuous scoring request ends when empty or timeout occurs. Check whether timeout should be considered success before advancing the auto.

### Current code to relocate, not generalize blindly

- `RobotContainer.shootAtHubCommand()` combines auto-cycle shooting, heading calculation, intake agitation, and a 5-second deadline. Move to `GameCommands`.
- `hopperEmptyAndNotShooting()` and its launch timestamp tracking belong in a game auto completion policy. Its reset helper currently has no call site; a reusable condition must have explicit initialization on command start.
- `PRE_SHOT_UNJAM_SECONDS` exists separately in `RobotContainer` (`0.05`) and `SuperStructure` (`0.03`). Keep timing with the policy that actually uses it and remove unused duplicates.
- `XOutWhileAligningCommand` is generic drive assistance and may remain below the game; its heading supplier is the game connection.

## 5. Operator interface (OI) template

### OI class responsibilities

`GameOI` should only translate controls into commands and expose drive-axis suppliers. It should not implement scoring transitions, read sensors, calculate shots, or change motor config.

```java
public final class GameOI {
  private final CommandXboxController driver;
  private final CommandXboxController operator;
  private final CommandXboxController testController;

  public GameOI(
      int driverPort,
      int operatorPort,
      int testPort,
      DriveCommands drive,
      GameCommands commands,
      GameCoordinator game,
      BooleanSupplier independentMode) {
    driver = new CommandXboxController(driverPort);
    operator = new CommandXboxController(operatorPort);
    testController = new CommandXboxController(testPort);

    // Default drive is framework-owned and has no game dependency.
    // The composition root sets the actual default command using axis suppliers.

    driver.leftTrigger().whileTrue(commands.intakeWhileHeld());
    driver.rightTrigger().whileTrue(commands.scoreWhileDriving(driverAxesX(), driverAxesY()));
    operator.start().onTrue(commands.toggleIntakeStow());
    driver.back().onTrue(drive.zeroHeading());

    // Every independent binding is explicitly gated to test mode.
    testController.a().and(independentMode).whileTrue(commands.testRoller());
  }

  public DoubleSupplier driverAxesX() { return () -> -driver.getLeftY(); }
  public DoubleSupplier driverAxesY() { return () -> -driver.getLeftX(); }
}
```

The example is structural, not a recommended button map. Scale axes to m/s in the drive layer or a dedicated drive OI adapter; keep units explicit.

### New-game OI checklist

#### A. Define behavior before buttons

- [ ] List driver intent (`intake`, `score`, `eject`, `climb`, `defense`) and operator intent separately.
- [ ] Mark each intent as momentary, toggle, held, or automatic.
- [ ] Define release/default behavior and manual override behavior.
- [ ] Define game-state names and command factories before binding them.
- [ ] Decide which actions require drive aiming and which permit translation.

#### B. Wire controls safely

- [ ] Put controller ports in OI config; current 2026 ports are driver 0, operator 1, test 5.
- [ ] Keep default field-centric driving independent of game state where possible.
- [ ] Gate test/direct-output bindings with independent mode and use a separate test controller where practical.
- [ ] Avoid ungated duplicate bindings. Current 2026 bindings reuse buttons across coordinated/independent modes using triggers; preserve that gating if reused.
- [ ] Use `whileTrue` for continuous actions, `onTrue` for transitions/toggles, and scoped state requests for cleanup.
- [ ] Confirm trigger combination order (`.and(mode)`), axis signs, deadbands, response curves, and alliance perspective.
- [ ] Ensure heading lock/snap/aim commands reset stale PID state on entry/exit.
- [ ] Provide accessible stop/eject/unjam controls without allowing two writers to fight.

#### C. Lifecycle and feedback

- [ ] `onEnable` sets a known default state; `onDisable` requests idle and stops all mechanisms.
- [ ] Test mode cancels coordinated commands before direct control; leaving test mode cancels direct commands.
- [ ] Auto rotation override and other static/global controls clear in `finallyDo` and disable.
- [ ] Show current wanted/internal state, readiness, active control mode, and critical alerts on the dashboard.
- [ ] Keep high-bandwidth/debug values in WPILOG; publish only driver-useful values to NT.

#### D. Verification

- [ ] Test every press, hold, release, toggle, simultaneous-button combination, and mode transition in sim.
- [ ] Verify command interruption and disable with each action active.
- [ ] Verify behavior with disconnected/no-op sensors and no alliance/game message.
- [ ] Run a real-robot controls audit with mechanisms disabled before power-on testing.
- [ ] Confirm operator documentation matches actual bindings.

## 6. Autonomous architecture and checklist

### Layering

```text
Path library adapter (permanent/semi-permanent)
  → follows path and drives robot; knows no scoring

GameCommands (volatile)
  → finite intake/scoring actions; knows no JSON/path parsing

Season auto routines (volatile)
  → compose paths + game commands

Auto registry/chooser (semi-permanent)
  → NamedAutoWithPose(name, command, startingPose, metadata)
  → selection, disabled-time pose preview, start-pose seeding
```

RainMaker26 registers PathPlanner named commands in `RobotContainer`, combines PathPlanner and BLine routines in `AutoChooser`, previews the selected starting pose while disabled until auto has run, and logs path poses. Preserve those concepts after moving game registration and routines out of the composition root.

### New auto setup checklist

- [ ] Select and validate the correct physical drivetrain `RobotConfig`; module order/location, wheel radius, mass, MOI, COF, gearing, and current limit match reality.
- [ ] Decide one alliance strategy: runtime flip **or** pre-generated variants. Document the blue-origin coordinate convention.
- [ ] Configure AutoBuilder before building autos; register all named commands before `AutoBuilder.buildAuto(...)`.
- [ ] Warm up supported path-following code during startup; prove any custom path cache is actually used.
- [ ] Give every routine a stable name, starting pose, command, and optional metadata (`alliance`, `zone`, `robotType`) instead of filtering by name prefixes.
- [ ] Ensure each named command terminates or is explicitly scoped by the path/auto. A bare `run()` command can stall a sequential auto.
- [ ] Give readiness waits and scoring actions bounded timeouts and explicit fallback/continuation behavior.
- [ ] Initialize stateful completion conditions in `initialize()` (launch counts, timers, previous sensor state).
- [ ] Reset only the intended pose source; coordinate drivetrain/Quest seeding and do not continually reset pose after auto has run.
- [ ] On auto end/interruption, clear rotation overrides, stop/release scoring, restore default wanted states, and leave no stale path command.
- [ ] Log selected auto, starting pose, path current/target poses, named command state, and game state.
- [ ] Test both alliances, every zone, missing paths, no selection, invalid start pose, and early disable.
- [ ] Run full simulation and low-speed real-field validation before increasing speed.

### Auto registry improvement

Replace string prefix checks such as `[Drivebase]` with metadata:

```java
public record AutoRoutine(
    String name,
    Command command,
    Pose2d startingPose,
    Set<RobotType> supportedRobots,
    Set<Alliance> supportedAlliances,
    String zone) {}
```

Keep `AutoZone` and its trench/bump/hub boundaries in the season package. The reusable chooser should filter on metadata and not import `FieldConstants.Hub` or `DrivebaseAutos`.

## 7. New-season implementation sequence

1. **Freeze contracts:** create the new WPILib project, port the permanent shell, and establish package dependency checks.
2. **Drive-only bring-up:** generated swerve config, PathPlanner config, field layout, drive/vision simulation, logging, replay, and hardware validation. No game classes needed.
3. **Mechanism inventory:** for each physical mechanism choose roller, flywheel, pivot, linear actuator, sensor, or a justified custom template.
4. **Robot configs:** enter IDs/geometry/gains/limits/camera transforms once; construct real/sim/no-op IO and validate config at startup.
5. **Mechanism tests:** unit state tests, sim bounds/readiness, independent test commands, then hardware characterization.
6. **Game model:** implement field landmarks/zones, game-piece/match rules, and pure target calculations with unit tests.
7. **Coordinator:** implement wanted/internal states and readiness gates against generic mechanism APIs. Keep state transitions pure where possible.
8. **Commands and OI:** add scoped command factories and bindings only after the coordinator works in sim.
9. **Autos:** compose finite game commands with validated paths; test cleanup and alliance behavior.
10. **Replay/competition hardening:** compare logged versus replay outputs, inspect loop overruns, verify disconnect alerts and disable behavior, then lock competition config.

## 8. Volatile-layer definition of done

- [ ] Replacing the game package does not require edits below `RobotContainer`/composition config.
- [ ] Game state machines can be unit-tested with fake mechanism interfaces and logged environment inputs.
- [ ] No game class imports CTRE/REV hardware, `SwerveRequest`, LimelightHelpers, or controller configuration classes.
- [ ] No generic mechanism imports game states or `FieldConstants`.
- [ ] Every OI action has release semantics; every auto action has finish/timeout/interrupt semantics.
- [ ] All game decisions and readiness gates are logged and replayable.
- [ ] Drive-only simulation and hardware configurations compile/run without dummy game objects.
