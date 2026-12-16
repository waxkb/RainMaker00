# 03 — Game Intent, OI, Commands, and Autonomous Behavior

## 0. Binding vs pointer map

This sheet is binding where a rule exists only here (§1, §2, §3, §5, §6, §7.3); §4 and §7.1–§7.2 point
at [05 §7](05-performance-controls-and-autonomy.md#7-targeting-and-shottask-solutions) and
[05 §8](05-performance-controls-and-autonomy.md#8-autonomous-behavior-architecture), which govern. A
pointer is not a relaxation: a card citing this sheet still requires the cited sections.

## 1. The game is a replaceable client, not an output controller

The permanent and semi-permanent layers provide snapshots, motion, sensing, localization, path
following, arbitration, safety and lifecycle. The volatile layer answers what the robot is trying to do:
which target, piece, zone or task matters, which capabilities and readiness are required, which intents
own a resource and what may displace them, and what measured condition means success, failure or
recovery. It does not configure motor controllers, read camera NetworkTables directly, fuse vision or
commit mechanism outputs.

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
    GameCommands.java           command-to-intent lifecycle adapters
    GameOI.java                 physical controls → intent-producing commands
    autos/                      bounded behavior graphs and route assets
```

`RobotContainer` may import `config` and `game` solely to construct and connect them; no lower package
imports `game`.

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

These are conceptual roles, not mandatory names. Game logic consumes the frozen cycle inputs,
`SafetyState` and `RobotEnvironmentInputs`; it does not poll hardware or read a different time or pose
halfway through evaluation.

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

Unknown alliance/game data is an explicit state with tested behavior. `Robot` and static `Constants` do
not own game-message interpretation.

## 3. Intent ownership replaces wanted-state writes

### 3.1 Coordinator responsibilities

A coordinator organizes pure policies; it is not a giant state enum with privileged output access. It:

- Derives game state and target/task solutions from the immutable snapshot.
- Converts behaviors into resource-scoped intent candidates, with priority and recovery policy declared
  in one visible place.
- Reads mechanism state/capabilities through vendor-neutral interfaces and logs every candidate,
  readiness gate, target solution and behavior transition.
- Contains no motor objects, CAN IDs, camera objects, `SwerveRequest`, controllers or filesystem paths.

The runtime arbiter, not the coordinator, resolves ownership; the safety plane independently constrains
the granted result. Split independent policies into small pure components (`IntakeBehavior`,
`ScoringBehavior`, `TargetSelection`, `RecoveryBehavior`), testable without a coordinator or hardware.

### 3.2 Candidate, not side effect

A behavior evaluation conceptually returns:

```text
resources requested
payload (goal/trajectory/target, not motor output)
priority for this robot mode
reason and diagnostic metadata
```

All candidates are evaluated before grants. `GameCoordinator.setWantedState(...)` as an unscoped
persistent side effect is not the target design: an unscoped grant cannot provide the ownership
guarantees of [04 §5](04-deterministic-runtime-arbitration-and-safety.md#5-intent-arbitration).

### 3.3 Scoped commands

- On initialize/execute the command submits its intent candidate and owns the resource while
  arbitration grants it.
- On normal end/interruption it simply stops submitting: no release call is required, and stale
  cleanup cannot overwrite the new grant.
- The commit path verifies granted owner and cycle, so a displaced or stale command can never install
  `DEFAULT`, overwrite the current owner or keep writing outputs; it ends or re-submits per its policy.
- A persistent auto mode has an explicit mode-manager owner that submits candidates every cycle — never
  a fire-and-forget global write.

```java
public Command holdIntent(IntentRequest request) {
  return Commands.runEnd(
      () -> intents.submit(request),
      () -> {}, // stop submitting; ownership is re-arbitrated next cycle
      this);
}
```

The real adapter must handle initialization, denied grants and displacement reasons in the trace; this
snippet is not a complete arbiter implementation.

### 3.4 Default and manual behavior

- Fallback applies when no request owns a resource; it is not an old command's cleanup write.
- Driver release normally ends the command; the resulting fallback or still-active higher-priority
  owner wins by policy.
- Manual protective override has explicit resource scope and priority: it can cancel automatic
  recovery but cannot suppress independent safety.
- Simultaneous operator requests follow a documented priority/tie rule; test the combination instead of
  relying on binding order.

## 4. Pure game model and targeting

A pure `GameModel` derives match phase and rule-dependent legal actions; piece acquisition/presence
estimates with confidence and validity; field zone, target candidates and prohibited regions; task
completion and launch/score events from mechanism/sensor observations; and available/degraded
capabilities with the reason actions are unavailable.

Do not infer a physical event directly from motor hardware in an auto command: use a tested
mechanism/game event detector with timestamp and validity. Targeting requirements — continuously
updated solutions from the cycle snapshot, iterative time-of-flight plus characterized latency,
configured convergence caps and failure reasons, predicted readiness at the release event, one solution
cycle ID consumed by every controller, no release on invalid pose integrity or stale feedback — are
specified once in
[05 §7](05-performance-controls-and-autonomy.md#7-targeting-and-shottask-solutions).

## 5. Command composition contract

Commands orchestrate intent; they never create a second output path. WPILib composition semantics
matter:

| Composition | Ends when | Typical use |
| --- | --- | --- |
| `a.andThen(b)` | Both complete in order | Path phase, then scoring phase |
| `a.alongWith(b)` | **All** commands complete | Two finite actions together |
| `a.raceWith(b)` | **Any** command completes | Wait versus competing condition (state-driven, not clock-driven) |
| `a.deadlineFor(b)` | **`a` (the deadline)** completes; interrupts `b` | Path drives while a scoped intake request runs |
| `a.withTimeout(t)` | `a` ends or timeout expires | Bounded readiness wait — see the clock rule below |
| `runOnce` | Immediately | Submit a transaction to an explicit mode manager |
| `run`/`runEnd`/`startEnd` | Not on its own | Continuous intent renewal; needs ownership and exit semantics |

The three clock-driven helpers (`raceWith` only when one side is a timer, `deadlineFor`, `withTimeout`)
read `Timer.getFPGATimestamp()` inside WPILib, which is wall-clock and not replayed. They are fine where
the timeout only affects presentation or a non-decision wait; a timeout that can change a committed
output — a bounded readiness wait, an auto phase deadline, a bounded recovery — is written against the
runtime's replay-aware clock (`04 §9`, `06 §2.1`). `templates/verify/check_boundaries.sh` fails a
`withTimeout`/`deadlineFor`/`raceWith` call in game or mechanism code for this reason.

A composed action needs no separate documentation block: [§3.3](#33-scoped-commands) is the code shape,
measured-state finish conditions and timeout outcomes are in
[05 §8.2](05-performance-controls-and-autonomy.md#82-time-and-recovery-budgets), and the resource set,
priority and fallback are stated once in the season priority table
([04 §5.4](04-deterministic-runtime-arbitration-and-safety.md#54-priority-is-policy-not-an-enum-substitute)),
not re-declared per call site.

### Anti-patterns

- `finallyDo(() -> game.setState(DEFAULT))` after another behavior may have acquired the resource.
- An auto event marker making an unowned permanent state change.
- A recovery routine writing a mechanism directly while normal arbitration continues.
- `stop()` cleanup that assumes zero duty cycle is universally safe.
- A command reading live time, pose or sensors through ad hoc suppliers while other logic uses the
  snapshot.
- `requires(mechanism)` on a command whose mechanism authority is a declared `Resource`: that is a
  second ownership system, and it decides interruption by scheduler state instead of the priority table
  (`04 §5.1`).

## 6. Operator interface

### 6.1 Responsibilities

`GameOI` translates physical controls into intent-producing commands and exposes sampled drive-axis
requests; it does not calculate shots, infer game state, perform recovery, or change motor
configuration.

- Controller state enters the cycle's logged snapshot; command decisions use that sample.
- Default field-centric driving submits ordinary drive intents and stays independent of game policy
  where possible.
- Held actions submit every cycle while held and stop submitting on release; toggles are owned by an
  explicit mode manager.
- Driver translation and rotation/aim assistance can request separate resources.
- Test/direct-output controls are isolated in a non-competition configuration and still obey hard
  safety.
- Driver feedback exposes denial/degraded reasons when an action cannot run; a nonfunctional button
  should not be mysterious.

### 6.2 Define behavior before buttons

Design order, derived from §6.1 and [04 §5.4](04-deterministic-runtime-arbitration-and-safety.md#54-priority-is-policy-not-an-enum-substitute):
list driver and operator intents separately with each one's mode; then its resource set, priority,
release/fallback, manual override, simultaneous-button behavior and recovery cancellation; then which
actions require aim, pose integrity, piece confidence or readiness, and what each degraded mode leaves
available.

### 6.3 Wiring and lifecycle

Binding configuration, assist acquisition/release, disable/entry semantics, arbitration-respecting
stop controls and dashboard owner/limiter reporting follow §6.1, [05 §4.3](05-performance-controls-and-autonomy.md#43-tracking-and-driver-assistance)
and [04 §8](04-deterministic-runtime-arbitration-and-safety.md#8-lifecycle-and-failure-containment);
no separate wiring checklist is kept.

### 6.4 OI verification

Verify the paths that can change a committed output, not a cross-product of every button state: each
binding's own semantics (momentary, toggle, held, manual override) including what the resource falls
back to on release; each pair of bindings that contends for one resource, where a tie or displacement
is actually decided; and interruption, disable, stale sensor, missing alliance and auto↔teleop
boundaries, driven from the snapshot rather than a scripted button sequence.

Do it in simulation and once on hardware, checking the actual winner and committed output rather than
the command's running flag. The press × mode × sensor cross-product is not required
([06 §1.1](06-verification-replay-and-release.md#11-what-is-deliberately-not-required)).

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

A phase is not complete merely because a timer elapsed; use measured state and explicit deadlines as
described in
[the autonomy specification](05-performance-controls-and-autonomy.md#8-autonomous-behavior-architecture).

### 7.2 Phase requirements

Every phase declares the fields listed in
[the autonomy specification](05-performance-controls-and-autonomy.md#81-explicit-phase-contract), plus
the route alternatives its recovery policy may choose and the scenario tests and historical
distribution that justify it. Event markers submit intents through the same arbiter as OI and recovery;
they have no hidden write authority.

### 7.3 Auto setup and release checklist

- [ ] Validate physical drivetrain/path geometry, BLine robot dimensions, mass, MOI,
      friction/current and module ordering against one configuration source; choose runtime alliance
      transformation or pre-generated variants, never both accidentally.
- [ ] Register named behaviors before constructing BLine autos; each has ownership and bounded
      lifetime. Validate missing/orphan path files at startup and measure first-path delay.
- [ ] Give routines stable metadata (`name`, `command/graph`, `startingPose`, supported
      robots/alliances/zones), not name-prefix behavior.
- [ ] Seed/reset pose through one coordinated estimator transaction; do not keep resetting after auto
      starts.
- [ ] Use measured acquisition/launch/readiness/pose conditions with explicit timeout outcomes; bound
      every recovery and the complete routine; retain a known feasible fallback.
- [ ] On end/interruption, clear rotation overrides and stop/retain mechanisms per safety policy.
- [ ] Log selected auto/config hash, phase transitions, time budget, path errors and recovery outcomes.
- [ ] Invalid selection/start and early disable have been run; the selected autos have run on hardware
      for both alliances once, and for the [06 §5](06-verification-replay-and-release.md#5-fault-injection)
      fault rows they depend on.
- [ ] Record how many full-speed runs the routine has had and what failed in each, with a cause; a
      failure you can explain is worth more than a run count ([06 §6.3](06-verification-replay-and-release.md#63-does-it-actually-work)).

## 8. Volatile-layer definition of done

The build test and tier rules of [00 §1](00-codebase-tier-map.md#1-architectural-objective) and §2 are
that definition: replacing `game` needs no edits below composition/config, pure policies run against
fake snapshots with no hardware/DS/clock access, all OI/auto/background/recovery actions use the same
arbitration and safety planes, and drive-only configs construct without dummy game objects. Stale-write,
phase-timeout, replay and degraded-mode criteria are the shared gates in
[06 §7.2](06-verification-replay-and-release.md#72-required-gates).
