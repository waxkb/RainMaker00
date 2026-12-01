# 03 — Game Intent, OI, Commands, and Autonomous Behavior

## 1. The game is a replaceable client, not an output controller

The permanent and semi-permanent layers provide snapshots, motion, sensing, localization, path following, arbitration, safety, and lifecycle. The volatile layer answers:

- What is the robot trying to do?
- Which target, piece, zone, or task is relevant?
- Which capabilities and readiness conditions are required?
- How long should the intent own resources, and what may preempt it?
- What measured condition means success, failure, or recovery?

It does not configure motor controllers, read camera NetworkTables directly, fuse vision, or commit mechanism outputs.

```text
frc.robot
  framework/                    runtime, snapshots, arbitration, safety, time, logging
  drive/                        drive state, controllers, path adapters, annual config
  vision/                       source adapters and estimator integration
  mechanisms/                   physical controls and mechanism-specific safety
  config/                       validated robot composition/calibration
  game/
    GameModel.java              pure game state derived from snapshots
    GameField.java              landmarks, zones, geometry
    GameRules.java              match/game-piece rules
    GameConfig.java             setpoints, priorities, maps, timing, performance gates
    intents/                    season intent/resource payloads
    behaviors/                  scoring, intake, climb, recovery policies
    GameCommands.java           command-to-lease lifecycle adapters
    GameOI.java                 physical controls → intent-producing commands
    autos/                      bounded behavior graphs and route assets
```

`RobotContainer` may import `config` and `game` solely to construct and connect them. No lower package imports `game`.

## 2. Small services and immutable inputs

Prefer explicit dependencies over a service locator or `RobotContainer` reference:

```java
public record GameServices(
    DriveSignals drive,
    DriveIntentSink driveIntents,
    IntakeMechanism intake,
    ScoringMechanism scoring,
    GamePieceSensors sensors,
    IntentSubmitter intents,
    CapabilityReader capabilities) {}
```

These are conceptual roles, not mandatory class names. Game logic consumes the current `RobotSnapshot`, `SafetyState`, and `RobotEnvironmentInputs`; it does not poll hardware or read a different time/pose halfway through evaluation.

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

Unknown alliance/game data is an explicit state with tested behavior. `Robot` and static `Constants` do not own game-message interpretation.

## 3. Intent ownership replaces wanted-state writes

### 3.1 Coordinator responsibilities

A game coordinator may organize pure policies, but it is not a giant state enum with privileged output access. It:

- Derives game state and target/task solutions from the immutable snapshot.
- Converts behaviors into resource-scoped intent candidates.
- Declares priority, lease, preemption and recovery policy in one visible place.
- Reads mechanism state/capabilities through vendor-neutral interfaces.
- Logs every candidate, readiness gate, target solution and behavior transition.
- Contains no motor objects, CAN IDs, direct camera objects, `SwerveRequest`, controllers, or filesystem paths.

The runtime arbiter, not the coordinator, owns lease/epoch mechanics. The safety plane independently constrains the granted result.

Split independent policies into small pure components such as `IntakeBehavior`, `ScoringBehavior`, `TargetSelection`, and `RecoveryBehavior`. They should be testable without constructing a coordinator or hardware.

### 3.2 Candidate, not side effect

A behavior evaluation conceptually returns:

```text
resources requested
payload (goal/trajectory/target, not motor output)
priority for this robot mode
renewal/expiry policy
preemption and release behavior
reason and diagnostic metadata
```

All candidates are evaluated before grants. `GameCoordinator.setWantedState(...)` as an unscoped persistent side effect is not the target design. A thin compatibility implementation may exist during migration, but it cannot provide the required ownership guarantees.

### 3.3 Scoped commands

Commands adapt WPILib lifecycle to lease lifecycle:

- On initialize/execute, submit or renew a request and retain the granted `OwnerToken`.
- On normal end/interruption, release only that token.
- Release is idempotent; a stale token cannot install `DEFAULT` or clear a newer owner.
- If preempted, the command follows its declared policy: end, wait/suspend and renew, or request reacquisition. It never continues writing outputs.
- A persistent auto mode has an explicit mode-manager owner and renewal/expiry policy. It is not a fire-and-forget global write.

Conceptual shape:

```java
public Command holdIntent(IntentRequest request) {
  return Commands.runEnd(
      () -> currentToken = intents.submitOrRenew(request, currentToken),
      () -> intents.releaseIfOwned(currentToken),
      this);
}
```

The real adapter must store tokens per command instance and handle initialization, denied grants, epoch 0 acquisition, token changes, preemption and exact renewal timing; this snippet is not a complete arbiter implementation.

### 3.4 Default and manual behavior

- Fallback applies when no request owns a resource; it is not an old command's cleanup write.
- Driver release normally ends renewal. The resulting fallback or still-active higher-priority owner wins according to policy.
- Manual protective override has explicit resource scope and priority. It can cancel automatic recovery but cannot suppress independent safety.
- Simultaneous operator requests follow a documented priority/tie rule. Test the combination rather than relying on binding order.

## 4. Pure game model and targeting

### Game model

A pure `GameModel` derives:

- Match phase and rule-dependent legal actions.
- Piece acquisition/presence estimates with confidence and validity.
- Field zone, target candidates and prohibited regions.
- Task completion and launch/score events from mechanism/sensor observations.
- Available/degraded game capabilities and why actions are unavailable.

Do not infer a physical event directly from motor hardware in an auto command. Use a tested mechanism/game event detector with timestamp and validity.

### Targeting

Where shooting applies, retain the useful dependency inversion of `ShotCalculator`: pose, velocity and target enter through data/suppliers; maps and offsets enter through configuration. The target architecture additionally requires:

- Continuously updated solutions from the cycle snapshot.
- Iterative time-of-flight plus characterized sensing/actuation latency.
- Configured iteration cap, convergence tolerance, range/domain checks and failure reason.
- Predicted readiness at the release/intercept event, not only current boolean readiness.
- A solution cycle ID consumed consistently by drive and mechanism controllers.
- No automatic release on invalid pose integrity or stale feedback.

See [the performance specification](07-performance-controls-and-autonomy.md#7-targeting-and-shottask-solutions).

## 5. Command composition contract

Commands orchestrate intent; they never create a second output path. WPILib composition semantics remain important:

| Composition | Ends when | Typical use |
| --- | --- | --- |
| `a.andThen(b)` | Both complete in order | Path phase, then scoring phase |
| `a.alongWith(b)` | **All** commands complete | Two finite actions together |
| `a.raceWith(b)` | **Any** command completes | Wait versus competing condition |
| `a.deadlineFor(b)` | **`a` (the deadline)** completes; interrupts `b` | Path drives while a scoped intake request runs |
| `a.withTimeout(t)` | `a` ends or timeout expires | Bounded readiness wait |
| `runOnce` | Immediately | Submit a transaction to an explicit mode manager |
| `run`/`runEnd`/`startEnd` | Not on its own | Continuous intent renewal; needs ownership and exit semantics |

Every composed action documents:

- Resources requested and whether acquisition is atomic.
- Requirements and the fact that subsystem requirements alone do not arbitrate fine-grained intent.
- Normal measured-state finish condition.
- Soft/hard timeout and whether timeout means `RETRY`, `SKIP`, `SWITCH_ROUTE`, or `ABORT_TO_SAFE`.
- Interruption, preemption, token release and fallback behavior.
- Cleanup of static/global controls, especially PathPlanner rotation overrides.
- Sensor-invalid/no-data behavior and recovery budget.
- Log name, request owner ID and key transition reasons.

### Anti-patterns

- `finallyDo(() -> game.setState(DEFAULT))` after another behavior may have acquired the same resource.
- An auto event marker making an unowned permanent state change.
- A recovery routine writing a mechanism directly while normal arbitration continues.
- `stop()` cleanup that assumes zero duty cycle is universally safe.
- A command reading live time, pose or sensors through ad hoc suppliers while other logic uses the snapshot.

## 6. Operator interface

### 6.1 Responsibilities

`GameOI` translates physical controls into intent-producing commands and exposes sampled drive-axis requests. It does not calculate shots, infer game state, perform recovery, or change motor configuration.

- Controller state enters the cycle's logged snapshot. Command decisions use that sample.
- Default field-centric driving submits ordinary drive intents and remains independent of game policy where possible.
- Held actions renew leases; release stops renewal. Toggles are owned by an explicit mode manager.
- Driver translation and rotation/aim assistance can request separate resources.
- Test/direct-output controls are isolated in a non-competition configuration and still obey hard safety.
- Driver feedback exposes arbitration denial/degraded reasons when an action cannot run; a nonfunctional button should not be mysterious.

### 6.2 Define behavior before buttons

- [ ] List driver intent (`intake`, `score`, `eject`, `climb`, `defense`) and operator intent separately.
- [ ] Mark each as momentary, toggle, held, automatic, or manual protective override.
- [ ] Define resource set, priority, preemption, release/fallback and manual override behavior.
- [ ] Define simultaneous-button behavior and recovery cancellation.
- [ ] Define which actions require aim, pose integrity, piece confidence, or mechanism readiness.
- [ ] Decide what remains available in each degraded mode.

### 6.3 Wiring and lifecycle

- [ ] Controller ports and response configuration live in OI/drive config.
- [ ] Axis signs, deadbands, response curves, alliance perspective and units are tested.
- [ ] Test bindings are excluded or visibly gated in competition.
- [ ] Assist acquisition/release initializes from measured state and clears stale PID/global overrides.
- [ ] Disable invalidates leases; auto/teleop entry requires fresh requests.
- [ ] Accessible stop/eject/recovery controls use the arbitration policy rather than fighting it.
- [ ] Dashboard shows active owner, requested action, readiness limiter and critical capability/fault reasons.

### 6.4 OI verification

Test every press, hold, release, toggle and simultaneous-button combination in simulation and on hardware. For each, test interruption, disable, stale sensor, missing alliance, recovery preemption and auto↔teleop transition. Verify the actual winner and committed output, not only the command's running flag.

## 7. Autonomous behavior graphs

### 7.1 Layering

```text
Path library adapter
  → trajectory/path intent and path-following control; knows no scoring

Game behaviors
  → finite measured-state actions and resource intents

Season auto behavior graph
  → phases, success/failure conditions, deadlines, recovery and route choices

Auto registry/chooser
  → stable metadata, selection, preview and validated start-pose seeding
```

A phase is not complete merely because a timer elapsed. Use measured state and explicit deadlines as described in [the autonomy specification](07-performance-controls-and-autonomy.md#8-autonomous-behavior-architecture).

### 7.2 Phase requirements

Every phase declares:

- Entry assumptions, required capabilities/resources and initial controller state.
- Continuous intent and measured-state success condition.
- Expected duration, soft deadline, hard deadline and shared auto time-budget consumption.
- Recovery attempt/time limits and route alternatives.
- Terminal handoff, interruption cleanup and safe abort behavior.
- Scenario tests and historical performance distribution.

Event markers submit intents through the same arbiter as OI and recovery. They do not have hidden write authority.

### 7.3 Auto setup and release checklist

- [ ] Validate physical drivetrain/path geometry, mass, MOI, friction/current and module ordering against one configuration source.
- [ ] Choose runtime alliance transformation or pre-generated variants, never both accidentally.
- [ ] Register named behaviors before constructing path autos; every one has ownership and bounded lifetime.
- [ ] Validate missing/orphan paths and warm up supported path-following code; measure first-path delay.
- [ ] Give routines stable metadata (`name`, `command/graph`, `startingPose`, supported robots/alliances/zones), not name-prefix behavior.
- [ ] Seed/reset pose through one coordinated estimator transaction; do not continually reset after auto starts.
- [ ] Use measured acquisition/launch/readiness/pose conditions with explicit timeout outcomes.
- [ ] Bound every recovery and the complete routine; retain a known feasible fallback.
- [ ] On end/interruption, release owned tokens, clear rotation overrides and stop/retain mechanisms according to safety policy.
- [ ] Log selected auto/config hash, phase transitions, time budget, path errors and recovery outcomes.
- [ ] Pass both alliances, all zones, invalid selection/start, early disable and the fault-injection matrix.
- [ ] Meet full-speed hardware success/time gates before competition selection.

## 8. RainMaker26 migration guidance

Move current game behavior without preserving its hidden writers:

- `SuperStructure`, `IntakeStateMachine`, `ShooterStateMachine`, and `TargetSelectionStateMachine` become pure policies producing candidates and game state.
- `shootAtHubCommand()` becomes a bounded behavior with explicit drive/feeder/shooter resources and measured completion/failure outcomes.
- Hopper-empty/launch tracking becomes an initialized game event/completion service with replay tests, not composition-root state.
- Hub/outpost/passing/trench logic stays in `game`; generic field/vision/alliance utilities receive geometry and alliance as inputs.
- `PRE_SHOT_UNJAM_SECONDS` and similar timings live with the policy using them; duplicate unused constants are removed.
- Existing scoped commands are migrated to ownership-checked leases before adding new recovery or assist behavior.

## 9. Volatile-layer definition of done

- [ ] Replacing `game` requires no edits below composition/config.
- [ ] Pure game policies run against fake snapshots with no hardware/DS/clock access.
- [ ] All OI, auto, background and recovery actions use the same arbitration and safety planes.
- [ ] No stale release can overwrite a newer request; all conflict/tie/preemption cases are tested.
- [ ] Every auto phase has measured completion, bounded timeout/recovery and explicit cleanup.
- [ ] All decisions, candidates, readiness gates and target solutions are replayable.
- [ ] Degraded-mode legality is explicit and useful driver feedback exists.
- [ ] Drive-only simulation and hardware configurations construct without dummy game objects.
