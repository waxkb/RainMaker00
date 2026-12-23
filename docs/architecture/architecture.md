# Architecture V2 — Spec Sheet

**Status:** normative target architecture for the 2027 season
**Reference implementation:** 2026 season ("REBUILT")
**Audience:** anyone who knows V1 — read this once and keep most of the mental model

---

## Table of Contents

1. [Purpose and scope](#1-purpose-and-scope)
2. [Retained baseline contracts](#2-retained-baseline-contracts)
3. [V1 → V2 terminology](#3-v1--v2-terminology)
4. [Design constitution](#4-design-constitution)
5. [Architecture at a glance](#5-architecture-at-a-glance)
6. [Layer 0: Robot configuration is data](#6-layer-0-robot-configuration-is-data)
7. [Layer 1: IO layer, hardened](#7-layer-1-io-layer-hardened)
8. [Layer 2: State machine framework](#8-layer-2-state-machine-framework)
9. [Layer 3: Explicit tick orchestration](#9-layer-3-explicit-tick-orchestration)
10. [Layer 4: Coordination](#10-layer-4-coordination)
11. [Layer 5: Commands and bindings](#11-layer-5-commands-and-bindings)
12. [Layer 6: Drivetrain, vision, pose](#12-layer-6-drivetrain-vision-pose)
13. [Layer 7: Autonomous](#13-layer-7-autonomous)
14. [Layer 8: Verification](#14-layer-8-verification)
15. [Layer 9: Observability](#15-layer-9-observability)
16. [Geometry: one source of truth](#16-geometry-one-source-of-truth)
17. [Folder layout](#17-folder-layout)
18. [Conventions](#18-conventions)
19. [Migration plan](#19-migration-plan)
20. [Non-goals](#20-non-goals)
21. [Definition of done](#21-definition-of-done)
22. [Open questions](#22-open-questions)

---

## 1. Purpose and scope

V2 fixes V1's missing enforcement without replacing its successful layering. It is defined by four
changes:

1. **Build the missing framework.** The abstraction the design hangs on is a real, tested
   `StateMachine<S>` value, not a one-off base class.
2. **Make the coordinate system explicit.** Execution order, pose fusion, and geometry each have one
   declared source of truth.
3. **Turn hardware differences into data.** Robot differences are `Feature` flags and
   `RobotConfig`s, never robot-type branches in shared logic.
4. **Make verification actually gate.** Tests, manifests, alerts, and CI gates enforce the
   constitution instead of documenting intentions.

V2 is not a rewrite. The IO layer, the two-layer state system, the coordinator's responsibility, the
command style, logging, and simulation keep the contracts in §2.

---

## 2. Retained baseline contracts

These contracts are unchanged. Do not relearn or re-litigate them.

- **IO layer pattern.** `XxxIO` interface + `XxxIOInputs` (`@AutoLog`) + per-robot / Sim / Noop
  implementations. FRC 6328 style.
- **Two-layer state system.** "Wanted" state (what commands and the supervisor ask for) versus
  "internal" state (what the machine resolves to).
- **`ControlState.SUPERSTRUCTURE` / `INDEPENDENT`.** Same enum, same meaning, same tuning workflow.
- **`SuperStructure` as the coordinator** that owns non-drivetrain mechanisms and holds game logic.
  Same responsibility; smaller body.
- **Subsystems own hardware; commands request states; the supervisor coordinates.** The task-graph /
  command-composition style, `InstantCommand` fire-and-forget grants, and `runEnd` / `runOnce` idioms
  are retained.
- **AdvantageKit logging in `Robot.java`**, the replay workflow, `Logger.recordOutput`, and
  `Logger.processInputs`.
- **Simulation architecture.** WPILib mechanism models (`TalonFX` + `SingleJointedArmSim`,
  SparkMax + `FlywheelSim`), PhotonVision simulation, and **maple-sim** for the drivetrain, field and
  game pieces. Maple-sim layers alongside WPILib simulation and AdvantageKit; it replaces only the
  hand-assembled swerve `DCMotorSim` plant. One vendordep, one arena, simulation builds only (§12).
- **Naming conventions.** The existing naming rules remain in force.

§3 and later sections specify every V2 delta to these contracts.

---

## 3. V1 → V2 terminology

One row per retained V1 concept. "Same" means do not change your habits.

| V1 thing | V2 | Change? |
| --- | --- | --- |
| `XxxIO` / `XxxIOInputs` / `XxxIOSim` / `XxxIONoop` | identical | **Same** |
| `Xxx` subsystem with wanted/internal enums | identical enums; transitions move into a `StateMachine` table | **Same idea, new home** |
| `ControlState.SUPERSTRUCTURE` / `INDEPENDENT` | identical, propagated by one `ControlBus` instead of seven manual lines | **Same enum** |
| `StateMachineSubsystem<I, IO>` | deleted, replaced by `SubsystemBase` + composed `StateMachine<S>` | **Removed** |
| `updateState()` / `applyState()` switches | `StateSpec` table entries | **Rewritten** |
| `SuperStructure` | same role, split into `SuperStructure` (logic) + `SuperStructureLoop` (tick) + grants in `StateSpec`s | **Same class, smaller** |
| `ShooterStateMachine` / `IntakeStateMachine` / `TargetSelectionStateMachine` | renamed `*FSM`, same states, table-driven | **Same states** |
| `ShotCalculator` | identical | **Same** |
| `CommandSwerveDrivetrain` | identical internals, behind a `DrivetrainIO` contract and no longer extending `WoodBotDrivetrain` | **Same class, decoupled** |
| Swerve sim assembled from per-module `DCMotorSim`s | `DrivetrainIOSim` drives `SelfControlledSwerveDriveSimulation` (maple-sim) | **Replaced** |
| No field or game-piece simulation | `SimulatedArena` + season game pieces registered in sim IO | **Added** |
| `RobotContainer` config switch | replaced by `config/*Config.java`, one file per robot | **Rewritten** |
| `Constants.getRobotType()` | `features.contains(Feature.X)` in shared code; `getRobotType()` banned outside `config/` | **Changed** |
| `Constants.java` CAN IDs | stay in `Constants.java`, now validated at startup | **Same + validated** |
| `AutoChooser` | same idea, rebuilds options in place instead of recreating the chooser | **Same, fixed** |
| `BLineAutos` / PathPlanner autos | same dual system | **Same** |
| `SystemCheck` | same framework, baselines now typed and CI-gated | **Same, activated** |
| `utils/AllianceFlipUtil` | the only flip implementation | **Same, enforced** |
| `FieldConstants` | generated from the AprilTag layout + checked lookups | **Same, hardened** |
| `Logger.recordOutput("Subsystem/Value", …)` | same, with a transition event stream added | **Same + events** |

---

## 4. Design constitution

Six rules define V2. Every change is judged against them, and they are enforced by tests (§14.6).

1. **One source of truth per fact.** Ordering, geometry, robot configuration, and state transitions
   each live in exactly one declared place and are derived, never re-implemented.
2. **Data over branching.** A robot difference is a value (`Feature`, `RobotConfig`) or a table entry,
   never an `if (getRobotType() == …)` in shared code.
3. **No work where it cannot be tested.** Anything that can be computed from inputs and time must be
   computable without hardware or a scheduler.
4. **Fail loud, at startup, not at 2am in a match.** Unknown serial, duplicate CAN ID, missing
   baseline, or missing path file raises an error with a message at init, never a silent fallback.
5. **Every declared thing is checked by something.** A state, baseline key, named command, or log key
   has a test or assertion that fails when it drifts.
6. **Boring inside the loop.** No allocation, no blocking, no unbounded waiting, no recursion, and no
   dynamic dispatch surprises in `periodic()`.

---

## 5. Architecture at a glance

```text
┌──────────────────────────────────────────────────────────┐
│  Robot / RobotContainer          assembly + bindings     │  ← ≤150 lines, no logic
├──────────────────────────────────────────────────────────┤
│  config/  RobotConfigs → RobotConfig → IO impls          │  ← one file per robot
├──────────────────────────────────────────────────────────┤
│  coordination/  SuperStructure + *FSM  (table-driven)    │  ← game logic
├──────────────────────────────────────────────────────────┤
│  subsystems/  Xxx  +  composed StateMachine<S>           │  ← behavior
├──────────────────────────────────────────────────────────┤
│  framework/   StateMachine · StateSpec · TickOrder       │  ← the missing layer
├──────────────────────────────────────────────────────────┤
│  IO layer  XxxIO / Inputs (@AutoLog) / Sim / Noop        │  ← hardware abstraction
├──────────────────────────────────────────────────────────┤
│  Hardware                                                │
└──────────────────────────────────────────────────────────┘
```

Two orthogonal axes cut across the stack:

- **Tick order** — declared once in `TickOrder`, executed once by `Robot`, asserted by a test.
- **Features** — `Set<Feature>` resolved at config time, replacing every robot-type branch.

```mermaid
flowchart TD
    R[Robot.robotPeriodic] --> D[drivetrain]
    D -->|pose, velocity| V[vision fusion]
    V --> S[coordination: SuperStructure tick]
    S -->|grant| M1[mechanism A]
    S -->|grant| M2[mechanism B]
    M1 --> IO1[IO : hardware / sim]
    M2 --> IO2[IO : hardware / sim]
    S --> L[AdvantageKit: state + transitions]
```

Order exists in this diagram, in `TickOrder`, and in a test. It is never an accident of constructor
line order.

---

## 6. Layer 0: Robot configuration is data

Configuration is an object whose sole job is to produce a fully wired superstructure.

```java
package frc.robot.config;

public interface RobotConfig {
  RobotType type();
  Optional<String> serialAddress();
  Set<Feature> features();

  /** Build every mechanism. Absent hardware MUST return a Noop-backed mechanism. */
  SuperStructure createSuperStructure();

  DrivetrainIO createDrivetrain();

  /** Throws on any invalid configuration. Called from the constructor. */
  void validate();
}
```

```java
public final class CompBotConfig implements RobotConfig {
  @Override public Set<Feature> features() {
    return EnumSet.of(Feature.KICKER, Feature.DUAL_VISION);
  }

  @Override public SuperStructure createSuperStructure() { /* … */ }

  @Override public void validate() { CanMap.validate(); }
}
```

### Rules

| Rule | Rationale |
| --- | --- |
| One file per robot in `frc.robot.config`. Adding a robot = new file + one registry line. | No configuration switch to edit, no merge conflicts during build season. |
| Selection lives in one place: `RobotConfigs.select(Optional<String> serial)`. Unknown serial **throws** with the observed serial in the message. | Eliminates the silent fallback to the wrong robot's CAN IDs and inversions. |
| `Constants.getRobotType()` and `getRobotType() == WOODBOT` are **banned** outside `frc.robot.config`. | Shared code asks `features().contains(Feature.X)`, not "am I a WoodBot". |
| Every config constructs every mechanism. Absent hardware ⇒ a Noop IO impl. No null, no omission. | Makes `isNoop()` a config fact and makes all configs structurally identical. |
| `validate()` runs at startup: CAN ID uniqueness per bus, required features present, every declared mechanism constructed, every named command registered. | Turns the CAN-ID checklist item into a runtime assertion. |
| `RobotType.REPLAY` is produced by the replay harness, not the serial switch. Or delete it. | An enum value nobody can reach is a lie in the logs. |
| Generated swerve constants are **data only**, in one neutral package. Nothing extends another robot's generated class. | `CommandSwerveDrivetrain` must never import `WoodBotDrivetrain`. |

### `CanMap`

```java
public final class CanMap {
  public static CanId of(Bus bus, int id);   // registers
  public static void validate();             // throws on duplicate (bus, id)
}
```

Declare every ID through `CanMap`. `validate()` fails at first startup instead of causing a brownout.

---

## 7. Layer 1: IO layer, hardened

The V1 pattern is retained. V2 tightens two contract leaks and standardizes one outlier.

| Change | Requirement |
| --- | --- |
| `updateInputs` in the interface | **Abstract** on every `XxxIO`. A new implementation that forgets to override it must not compile. `XxxIONoop` overrides it with an explicit empty body. |
| `isNoop()` | **Removed** from IO. Presence is a config fact: `mechanism.isPresent()` or `features().contains(...)`. |
| `IndexerIOInputs` | Nested `@AutoLog` record like every other subsystem. The top-level marker file and `StateMachineSubsystemIO` are deleted. |
| One `XxxIO` per mechanism | Plus `DrivetrainIO` and `VisionIONoop`. A vision-less config must be expressible without nulls. |
| Simulation-only physics | Maple-sim is imported only in `*IOSim` and `config/SimConfig`; hardware IO and shared code never import it (§12). |
| Sim/tunable test hooks in IO | Kept, but **test scenarios** move to `frc.robot.test`; IO contains only physics and injection ports. |

### The IO invariant

`updateInputs` may only read from hardware (or a physics model) and write into `inputs`. `applyOutputs`
may only write to hardware. No logic, no state, no decisions. This is a review rule and an
architecture test (§14.6).

---

## 8. Layer 2: State machine framework

`StateMachine<S>` is a plain object, not a subsystem.

```java
package frc.robot.framework;

public final class StateMachine<S extends Enum<S>> {

  public StateMachine(Class<S> type, S initial, List<StateSpec<S>> specs);

  /** Fire-and-forget. Records the wanted state and when it was set. */
  public void setWanted(S want);

  /**
   * Pure resolution step. No hardware, no I/O, no scheduler, no allocation.
   * Advances current -> wanted when the current state's guard has elapsed
   * and the transition is legal; applies entry/exit actions; enforces timeouts.
   */
  public void tick(double nowSeconds, TransitionContext ctx);

  public S current();
  public S wanted();
  public S previous();
  public double timeInStateSeconds(double nowSeconds);
  public boolean settled();                      // current == wanted
  public List<TransitionEvent> drainEvents();    // for logging
}
```

```java
public final class StateSpec<S extends Enum<S>> {
  public static <S extends Enum<S>> Builder<S> of(S state);

  Builder<S> onEnter(Consumer<TransitionContext> action);
  Builder<S> onTick(Consumer<TransitionContext> action);
  Builder<S> onExit(Consumer<TransitionContext> action);
  Builder<S> requires(Predicate<TransitionContext> guard);   // may we STAY in this state
  Builder<S> transitionsTo(S next, Predicate<TransitionContext> when);
  Builder<S> timeout(Duration after, S safeState);           // mandatory for motion states
  StateSpec<S> build();
}
```

```java
public record TransitionEvent<S extends Enum<S>>(
    S from, S to, S wanted, String reason, double atSeconds) {}
```

### How a machine is written

```java
private final StateMachine<IntakeState> fsm;

public IntakeFSM(/* … */) {
  this.fsm = new StateMachine<>(
      IntakeState.class, IntakeState.STOWED,
      List.of(
          StateSpec.of(IntakeState.STOWED)
              .onTick(c -> {
                IntakeContext ic = (IntakeContext) c;
                intakePivot.setTarget(ic.inputs.pivotAngle);
                intakeRoller.setDuty(0);
              })
              .transitionsTo(IntakeState.DEPLOYING,
                  c -> fsm.wanted() == IntakeState.DEPLOYING)
              .build(),

          StateSpec.of(IntakeState.DEPLOYING)
              .onEnter(c -> intakePivot.setTarget(DEPLOY_ANGLE))
              .onTick(c -> intakeRoller.setDuty(0))
              .transitionsTo(IntakeState.INTAKING,
                  c -> ((IntakeContext) c).inputs.pivotAtSetpoint)
              .timeout(Duration.ofSeconds(DEPLOY_TIMEOUT_SECONDS), IntakeState.STOWED)
              .build(),

          StateSpec.of(IntakeState.INTAKING)
              .onTick(c -> {
                intakeRoller.setDuty(INTAKE_DUTY);
                /* … */
              })
              .transitionsTo(IntakeState.STOWED,
                  c -> fsm.wanted() == IntakeState.STOWED)
              .build()));
}
```

The `switch` is gone. Transitions are data. State names and enums stay the same.

### Framework requirements

| Requirement | Contract |
| --- | --- |
| Pure testability | `fsm.tick(t, fakeCtx)` runs a pure test with a fake clock. |
| Timeouts | `timeout(Duration, safeState)` is **required** for any state that commands motion; the builder enforces it. |
| Transition visibility | `TransitionEvent` stream (from/to/wanted/reason/time) is logged on change. |
| Guards | A state's stay condition is a declared `requires(Predicate<ctx>)`, not an `if` buried in `applyState`. |
| Adding a state | Add one `StateSpec`; the builder rejects unreachable states. |
| Duplication | There is one `StateMachine` implementation. |
| Scope | No hierarchical states, parallel regions, or history pseudostates. Want those? Compose a second `StateMachine` from the coordinator, as V1 already does with `ShooterStateMachine` / `TargetSelectionStateMachine`. |
| State enums | No `switch` on a state enum outside `framework/`. |

### `TransitionContext`

```java
public interface TransitionContext {
  double nowSeconds();
  GamePhase gamePhase();      // AUTO / TELEOP / DISABLED (§15 clock)
  // Mechanism-specific typed views implement this interface:
  // IntakeContext ic = IntakeContext.from(inputs, gamePhase)
}
```

`ctx` is a small, typed, immutable snapshot, so a golden test can replay a whole match offline.

### Migration mechanics

Every `updateState()` becomes a set of `StateSpec`s; every `applyState()` case becomes `onTick`. States,
enums, and names stay the same.

---

## 9. Layer 3: Explicit tick orchestration

Execution order has one declaration and one executor.

```java
package frc.robot.framework;

public enum TickLayer implements Comparable<TickLayer> {
  DRIVETRAIN, VISION_FUSION, COORDINATION, MECHANISMS, LOGGING
}

public interface Tickable {
  TickLayer layer();

  /** Reads inputs and applies IO. Must be allocation-free. */
  void tick(double nowSeconds);
}
```

```java
public final class RobotClock {
  public double nowSeconds();          // monotonic, injectable in tests
}
```

`RobotContainer` owns an ordered `List<Tickable>`. `Robot.robotPeriodic()` calls exactly one method:

```java
m_robotContainer.update();   // one call, one order, declared in TickOrder.ORDER
```

### Rules

1. **A mechanism's `periodic()` only reads inputs.** It performs `io.updateInputs(inputs)` and logging
   only. No state resolution, no output writes.
2. **Order lives in `TickOrder.ORDER`** — a single list literal. Order must not depend on construction
   order.
3. **The coordinator tick is the only place a mechanism's state machine is ticked.** Grant to
   actuation latency is deterministically one cycle.
4. **A test asserts the order.** `TickOrderTest` asserts the list equals the expected sequence and
   that every constructed `Tickable` appears in it exactly once.

### Why keep `SubsystemBase`

Command `requires()` semantics and scheduler interrupts are retained. Mechanisms stay
`SubsystemBase`s, but do no state work in `periodic()`. `RobotContainer.update()` ticks them
explicitly; `periodic()` is input refresh only. This makes order explicit while preserving command
behavior.

---

## 10. Layer 4: Coordination

`SuperStructure` is split into four roles, one per file or concern.

| Role | Class | Responsibility |
| --- | --- | --- |
| **Goal selection** | `SuperStructure` | `setWantedSuperState()` / `getCurrentSuperState()`, superstate→grant translation, `ControlBus` propagation. Target ~120 lines; never more than §21's limit. |
| **Game facts** | `GameState` | Hub active, shift phase, alliance, match time, auto winner. Pure functions of `(time, alliance, gameSpecificMessage)`. Fully unit-tested; one implementation. |
| **Shot math** | `ShotCalculator` | Unchanged. |
| **Actuation grants** | Inside `StateSpec`s | `Indexer` / `HopperRoller` / `ShooterFSM` wanted states are set from `onEnter` / `onTick` of the superstate. |

### Rules

| Rule | Rationale |
| --- | --- |
| `SuperStructure` never reads a child's *internal* state to decide its own transition. It reads *inputs* (via the child's inputs struct) or the child's `settled()`. | Removes the read-back-into-own-decision cycle. |
| Setpoint ownership is explicit: a mechanism owns its setpoint; the coordinator supplies a *setpoint source* (`Supplier<Shot>`) resolved in the coordinator's tick **before** the mechanism ticks. | Removes ownership inversion. |
| No `switch` in `SuperStructure`. Superstate resolution is a `StateMachine<SuperState>` like every other machine. | One mechanism everywhere. |
| `canShootToTarget` is a named `Predicate` on the shooting `StateSpec`, not a callback passed by the coordinator into a child. | Removes the callback cycle. |
| Hub gating applies to **every** state that can fire, not just `AUTO_CYCLE_SHOOTING`. `cachedHubActive` defaults to `false` (fail-safe), not `true`. | A forced shot must not fire at an inactive hub. |
| `DISTURBED` does not feed. Only `FIRING` feeds. | Balls must not keep feeding during a sustained RPM drop. |
| `INDEPENDENT` is honored by the coordinator: it skips the tick for mechanisms in `INDEPENDENT` **and** does not command their sensors. | `INDEPENDENT` must mean independent for the coordinator and sensors too. |
| `ControlState` propagation goes through a `ControlBus` (one list of `Controllable`), not hand-written setter lines. `ControlBusTest` asserts every mechanism is registered. | A new mechanism cannot be forgotten. |
| Shadow states (`DEFENSE`, `X_OUT`, `EJECTING`) either have a `StateSpec` or are removed from the enum. | No silently resolved states that report otherwise. |

---

## 11. Layer 5: Commands and bindings

Command logic lives in command factories; bindings stay trivial.

```java
package frc.robot.commands;

public final class IntakeCommands {
  public static Command toggle()     { /* … */ }
  public static Command deploy()     { /* … */ }
  public static Command stow()       { /* … */ }
}

public final class ShootingCommands {
  public static Command shootAtHub() { /* the one shared definition */ }
  public static Command stopShooting();
}
```

### Rules

| Rule | Rationale |
| --- | --- |
| One `XxxCommands` factory class per subsystem or concern. | The command surface becomes discoverable and testable. |
| **Business logic never lives in a binding lambda.** A binding may only call a factory or set a wanted state. | Bindings cannot become the hidden control path. |
| `RobotContainer` targets **≤150 lines**: assembly + `driver.bind()`. Split into `Bindings.java` if needed. | Reviewable in one screen. |
| Every command PathPlanner can invoke goes through `registerNamedCommand(name, cmd)`, which registers the name into a manifest. | §14.4 asserts every named command terminates. |
| One stop path. `onDisable` calls `superStructure.stopAll()`; `SystemCheck` calls the same method. | No second stop implementation to drift. |
| Bindings are **guarded** by `ControlState` at bind time, not by asking every subsystem. | Removes leaky `INDEPENDENT` behavior. |

### Named-command finiteness contract

```java
public static void registerNamedCommand(String name, Command cmd);   // into NamedCommandManifest
public static List<String> validateAll();                            // called from a test
```

A test schedules each command in simulation with a fake clock and asserts it reaches `isFinished()`
within a bound. A command that intentionally does not terminate must be declared `PERSISTENT`; no auto
may then use it in a sequence.

---

## 12. Layer 6: Drivetrain, vision, pose

```text
DrivetrainIO  (pose, velocity, module state, addVisionMeasurement, isAligned)
├── DrivetrainIOTalonFX      (CTRE/Tuner X code — only place importing generated constants)
├── DrivetrainIOSim
└── DrivetrainIONoop         (a config with no drivetrain — SystemCheck / test robot)
```

### Rules

| Rule | Rationale |
| --- | --- |
| Generated swerve constants are **data**, in one neutral package. `CommandSwerveDrivetrain` extends the CTRE base class directly and takes a config record. `TunerConstants.java` is deleted. | Cross-config coupling dies. |
| `DrivetrainIO` exposes only what the coordinator needs (`Pose2d`, velocity, `addVisionMeasurement`, alignment). | `SuperStructure` is testable with a fake pose source and no drivetrain. |
| `SuperStructure` depends on `DrivetrainIO` (or a `PoseSource` interface), never on `CommandSwerveDrivetrain`. | Dependency inversion at the boundary that matters for tests. |
| Vision fusion stays in the drivetrain. `Vision` produces `VisionMeasurement`s; the drivetrain owns the estimator. | The estimator has one owner. |
| **Real rotation std dev.** Use a measured heading and per-camera yaw residual, with a table analogous to the translation table. A camera that cannot see a tag's yaw well has a large rotation std dev — but not infinite. | Heading correction is available when geometry supports it. |
| Vision health: a camera that emits zero measurements for `N` seconds raises an `Alert`. | Silent dead cameras are a common failure and must be visible. |
| `VisionIONoop` exists. | A vision-less robot is expressible without nulls. |
| `FieldConstants` lookups are checked: `requireTagPose(int id)` throws with a clear message at class-init. A unit test asserts every referenced tag ID exists in the WPILib layout for the season. | Turns a match-day NPE into a build failure. |
| `AllianceFlipUtil` is the **only** flip implementation. Hand-rolled flips are deleted. | One implementation of the flip math. |

### Simulation with maple-sim

Maple-sim is the simulation physics layer. It is **alongside** WPILib simulation and AdvantageKit,
not a replacement for them: WPILib mechanism plants (`TalonFX`/`SparkMax` +
`SingleJointedArmSim`/`FlywheelSim`), PhotonVision simulation, logging and replay all stay.
Maple-sim replaces only the swerve plant and adds the field/game-piece world.

| Rule | Contract |
| --- | --- |
| Dependency boundary | Maple-sim is installed as the `vendordeps/maple-sim.json` vendordep and imported only by `*IOSim` implementations, `config/SimConfig`, and simulation tests. Hardware IO, shared coordination and `commands/` never import `org.ironmaple`. |
| One arena, one tick | `SimulatedArena.getInstance().simulationPeriodic()` is called **exactly once per robot cycle**, from `Robot.simulationPeriodic()` (or `LoggedRobot.simulationPeriodic()` under AdvantageKit), which WPILib runs only in simulation. Never call it from `robotPeriodic()`/`periodic()` or on a real robot. The arena tick is not a `Tickable` layer and does not change `TickOrder`. |
| Timings | Keep the arena defaults (5 sub-ticks per 50 Hz period). Do not call `overrideSimulationTimings` when AdvantageKit is in use: it assumes 50 Hz. |
| Config data | `DriveTrainSimulationConfig` is robot data built once in `config/SimConfig` with the same neutral swerve data the hardware drivetrain uses. Never construct it in a loop or in a subsystem constructor. |
| Ownership | `DrivetrainIOSim` owns the `SwerveDriveSimulation`/`SelfControlledSwerveDriveSimulation` and registers the drivetrain with the arena exactly once. Drive commands forward chassis speeds/module states to it as they do to hardware; `updateInputs` reads simulated pose, measured speeds and gyro into `DrivetrainIOInputs`; `addVisionMeasurement` calls `addVisionEstimation(...)`; `resetPose` calls `setSimulationWorldPose(...)` then `resetOdometry(...)`. No maple-sim type crosses the `DrivetrainIO` boundary. |
| Game pieces and mechanisms | An intake is an `IntakeSimulation` attached to the simulated drivetrain from its `*IOSim`; a shooter launches season `GamePieceProjectile`s from its `*IOSim`; a game piece on the field is a season `GamePieceOnFieldSimulation`. All numbers (dimensions, launch speed, RPM mapping) come from the robot config/calibration. Game-piece type strings are declared once in the season constants, never inlined. |
| One flip implementation | `AllianceFlipUtil` stays the only flip math. `FieldMirroringUtils`, if used at the arena boundary, converts an already-flipped pose; it is never a second flip implementation in shared code. |
| Reset | The simulation initializes the field with `SimulatedArena.getInstance().resetFieldForAuto()` once at auto reset/auto init; it is a sim-only call. |
| Observability | Game-piece poses are logged through AdvantageKit: `getGamePiecesArrayByType(type)` → `Logger.recordOutput(...)`, and projectile trajectory callbacks go to the same simulator log prefix. Use AdvantageScope to view the field; no parallel hand-written simulator telemetry. |

---

## 13. Layer 7: Autonomous

Both autonomous systems are retained: PathPlanner for time-parameterized autos and BLine for robust
polyline autos.

### Rules

| Rule | Contract |
| --- | --- |
| Path names come from a manifest, not string concatenation. | `PathManifest.get("Red Right 2.2")` returns a `Path` or throws at init. |
| A broken auto is **excluded** from the chooser with an `Alert`. | Never offer `"!!!NO PATH!!!"` as a chooser entry. |
| `shootAtHub()` is called **once** per builder. | Do not double the shoot time. |
| `AutoChooser` mutates its options in place and preserves selection by name across rebuilds. | Driver selection survives alliance/zone changes. |
| `autoStartingPoses` is derived only from `NamedAutoWithPose.startingPose`. | There is one copy of the starting poses. |
| `hasAutoRun` is set **and reset** — reset in `disabledInit()` or removed entirely. | State must not stay stuck after the first auto. |
| `PathProvider.initialize()` either gets a caller or is deleted. | No dead preload path. |
| BLine path generation stays in `scripts/generate_bline_variants.py`. | Keep the 1 MASTER → 4 variants workflow. |
| `BLinePaths` contains only what is used and takes field dimensions from `FieldConstants`. | No unused or hard-coded geometry. |

---

## 14. Layer 8: Verification

Six gates, all enforced.

### 14.1 State machine framework tests

`StateMachineTest` covers:

- guard blocks a transition;
- timeout fires and logs;
- `setWanted` during `onEnter`;
- entry/exit ordering;
- unreachable state rejected by the builder;
- `settled()`;
- transition event drain.

The framework gets the best tests in the repo.

### 14.2 State machine golden tests

For every machine (`SuperStructure`, `ShooterFSM`, `IntakeFSM`, `TargetFSM`, each mechanism), a
golden scenario drives the machine with a scripted `TransitionContext` and asserts the emitted
`TransitionEvent` trace matches.

```text
src/test/java/frc/scenarios/shooter_fires_on_setpoint.txt

t=0.00  want=SHOOTING   atSetpoint=false  -> PREPARING_TO_FIRE
t=0.60  atSetpoint=true                   -> FIRING
t=1.20  rpm drops below threshold         -> DISTURBED
t=2.00  rpm recovers                      -> FIRING
```

Golden files are reviewable diffs.

### 14.3 SystemCheck gates

The SystemCheck framework is retained and made capable of failing:

| Requirement | Contract |
| --- | --- |
| Baseline keys are enums. | `StepId` + `MetricId`, never raw strings. |
| Key-set equality is tested. | `SystemCheckFactory`'s key set equals the generated table's key set. |
| Unevaluated metrics raise an alert. | A `CHECK` run with unevaluated metrics raises a Driver Station `Alert`: `"SystemCheck: N metrics unevaluated"`. |
| Connectivity checks are real. | `connectivityUnavailable` is a real per-mechanism check, not a constant `true`. |
| Capture workflow is documented. | Document end-to-end in `docs/system-check-baselines.md` and run at least once per robot before the first event. |
| Baselines have a deadline. | If no baselines exist by the cutoff, gate the framework behind a feature flag and document it. |

### 14.4 Named-command finiteness

Every PathPlanner named command is scheduled in simulation and asserted to terminate (§11).

### 14.5 CI gates

| Gate | Requirement |
| --- | --- |
| Build | `./gradlew build` |
| Test | `./gradlew test` |
| Format | `./gradlew spotlessCheck` |
| Sim test | Runs `SimConfig` on the maple-sim arena with a **named non-empty auto**; asserts pose progressed ≥ 1 m and no exceptions; **fails the Gradle task** (throw, don't just log). |
| Named commands | §14.4 manifest test |
| Architecture | §14.6 tests |
| Coverage | Ratchet on `framework/` and `coordination/` only (≥ 70% line), not repo-wide. |

### 14.6 Architecture tests

Plain JUnit tests read `.java` sources or bytecode and assert the constitution:

| Assertion |
| --- |
| No class outside `frc.robot.config` calls `Constants.getRobotType()` |
| `subsystems..` does not import `frc.robot.generated..` |
| Nothing imports `WoodBotDrivetrain`, `CompBotDrivetrain`, or `PracticeBotDrivetrain` except `config/` |
| `SuperStructure` does not import any `subsystems.*.Xxx` concrete class — only IO/context types |
| No `switch` on a state enum outside `framework/` (including `case` within `*FSM` files) |
| Every `XxxIO` has a `*IONoop` class and a `*IOSim` |
| No `Logger.recordOutput("` with an inline literal outside the owning class; keys derive from `logKey` |
| Every `Tickable` appears in `TickOrder.ORDER` |
| No `default` implementation of `updateInputs` in any `XxxIO` |
| Maple-sim (`org.ironmaple..`) is imported only by `*IOSim`, `config/SimConfig`, and simulation tests |
| `SimulatedArena.getInstance().simulationPeriodic()` appears only in `Robot.simulationPeriodic()` (or `LoggedRobot.simulationPeriodic()`), never in `robotPeriodic()`/`periodic()` |

---

## 15. Layer 9: Observability

| Requirement | Contract |
| --- | --- |
| Transition events | Logged on change, not every cycle: `Superstructure/Transitions` → `{from, to, wanted, reason, at}`. Replay debugging reads the event list. |
| Single log prefix | `logKey` is the single prefix. `Logger.processInputs(mech.logKey(), inputs)`; keys derive from `logKey`, never hand-typed. The mechanism base carries it. |
| Alerts for silent failures | Unknown robot serial; unevaluated SystemCheck metrics; vision camera dead > `N` seconds; loop overrun cumulative count; CAN bus utilization / brownout. |
| Per-layer loop timing | Drivetrain / vision / coordination / mechanisms, each in milliseconds. |
| Injected clock and game phase | `GamePhase` and the clock come from an injected `RobotClock`, not `DriverStation.getMatchTime()` read in five places. |
| Auto state logged | `hasAutoRun` and its consequences are logged. |

AdvantageKit logging in `Robot.java`, `Logger.recordOutput`, `Logger.processInputs`, and the replay
workflow are retained.

---

## 16. Geometry: one source of truth

| Fact | Requirement |
| --- | --- |
| Field dimensions | Derived from the AprilTag layout where possible. Hand-typed values carry a comment and a unit test asserting they are consistent with the layout's geometry. |
| Hub centre | One `hubCenter(Alliance)` — no duplicated `blueHubCenter` / `redHubCenter` expressions. |
| Flipping | `AllianceFlipUtil` only; delete hand-rolled copies. |
| Tag poses | `requireTagPose(id)` + a test that every referenced ID exists in the season layout. |
| Field length in `BLinePaths` | From `FieldConstants`, never hard-coded. |
| Shift/hub logic | One `GameState`; the dashboard reads it and the shooter gates on it, so they cannot disagree. |
| Alliance reads | Cached per cycle in `GameState`, not `DriverStation.getAlliance()` called twice in `shouldFlip()`. |
| Shift schedule constants | One schedule table in `RobotUtils`, consumed by `GameState`. |

---

## 17. Folder layout

```text
src/main/java/frc/robot/
├── Robot.java                       # unchanged shape
├── RobotContainer.java              # ≤150 lines: assembly + bindings only
├── config/                          # NEW — one file per robot
│   ├── RobotConfig.java
│   ├── RobotConfigs.java            # serial → config, fail-loud
│   ├── CompBotConfig.java
│   ├── PracticeBotConfig.java
│   ├── WoodBotConfig.java
│   └── SimConfig.java               # simulation-only config: maple-sim drivetrain/arena data
├── framework/                       # NEW — the missing layer
│   ├── StateMachine.java
│   ├── StateSpec.java
│   ├── TransitionEvent.java
│   ├── TransitionContext.java
│   ├── Tickable.java
│   ├── TickOrder.java
│   ├── RobotClock.java
│   ├── ControlBus.java
│   └── Feature.java
├── subsystems/                      # same names, IO pattern retained
│   ├── Intake/{IntakePivot,IntakeRoller}/…
│   ├── Shooter/{Flywheel,Hood,FlywheelKicker}/…
│   ├── Indexer/…
│   ├── HopperRoller/…
│   ├── HopperSensor/…
│   └── Vision/…  (+ VisionIONoop)
├── coordination/                    # renamed from scattered state machines
│   ├── SuperStructure.java
│   ├── GameState.java
│   ├── ShooterFSM.java
│   ├── IntakeFSM.java
│   ├── TargetFSM.java
│   ├── ShotCalculator.java
│   └── HubShiftTracker.java         # dashboard only — reads GameState
├── drivetrain/                      # NEW — out of subsystems
│   ├── DrivetrainIO.java
│   ├── DrivetrainIOTalonFX.java
│   ├── DrivetrainIOSim.java         # maple-sim swerve + estimator owner
│   ├── DrivetrainIONoop.java
│   ├── CommandSwerveDrivetrain.java
│   └── generated/                   # data only: *DrivetrainConstants
├── commands/                        # NEW factories
│   ├── IntakeCommands.java
│   ├── ShootingCommands.java
│   ├── DriveCommands.java
│   └── …                            # existing *TuneCommand classes stay
├── autos/
│   ├── AutoChooser.java
│   ├── PathManifest.java            # NEW
│   ├── NamedCommandManifest.java    # NEW
│   ├── BLineAutos.java
│   └── BLinePaths.java              # trimmed to what is used
├── SystemCheck/                     # same framework, typed keys
├── test/                            # automated test robot
└── utils/
    ├── AllianceFlipUtil.java        # the only flip implementation
    ├── FieldConstants.java          # checked lookups
    ├── PositionUtils.java
    ├── PathProvider.java            # used or deleted
    └── RobotUtils.java

src/test/java/frc/
├── framework/StateMachineTest.java
├── framework/TickOrderTest.java
├── coordination/*FSMGoldenTest.java
├── scenarios/*.txt                  # golden traces
├── architecture/*Test.java
├── SystemCheckKeySetTest.java
├── NamedCommandFinitenessTest.java
└── (existing tests retained)
```

`vendordeps/maple-sim.json` is installed through the WPILib vendordep mechanism. Maple-sim is a
simulation-only dependency; its imports are confined per §12 and the arena ticks only from
`Robot.simulationPeriodic()`.

---

## 18. Conventions

The retained naming conventions apply. Additions and changes:

| Topic | Rule |
| --- | --- |
| State machines | A state machine is a `StateMachine<S>` value, not inheritance. No `switch` on a state enum outside `framework/`. |
| Motion states | Every state that commands motion **must** declare a `timeout(...)`. |
| Robot differences | `Feature` flags and `RobotConfig`, never `getRobotType()`. |
| `isNoop()` | Not on the IO interface. Config decides whether a mechanism exists. |
| IO contracts | `updateInputs` is abstract. Implementations may not contain logic. |
| Subsystem `periodic()` | Input refresh and logging only. No state resolution, no output writes. |
| Ordering | Only `TickOrder.ORDER` may express it. |
| Commands | Business logic lives in `commands/XxxCommands`. A binding may not contain an `if`. |
| Logging keys | Derived from `logKey`; transitions logged as events. |
| Simulation | Maple-sim lives only in `*IOSim`, `config/SimConfig`, and tests; the arena ticks only from `Robot.simulationPeriodic()`; `AllianceFlipUtil` remains the only flip. |
| Paths and baselines | Looked up through a manifest/enum, never concatenated strings. |
| Startup | Unknown serial, duplicate CAN ID, missing path, or missing baseline set: throw or `Alert`. Never silently default. |
| Dead code | Deleting is part of the PR. `TunerConstants.java`, unused Noops, unused IO impls, `PathProvider`, and `REPLAY` are the opening sweep. |
| `Constants.java` | Infrastructure only. No logic. `AUTO_WINNER` mutable static is removed. |

---

## 19. Migration plan

Each phase is independently shippable and leaves the robot working. Order is by leverage and
dependency.

### Phase 0 — The framework (highest leverage, lowest risk)

- Add `framework/`: `StateMachine`, `StateSpec`, `TransitionEvent`, `TransitionContext`, `RobotClock`,
  `Tickable`, `TickOrder`, `ControlBus`, `Feature`.
- Write `StateMachineTest` first.
- No behavior change; nothing uses it yet.

**Done when:** `StateMachineTest` passes and the framework is reviewable by two people.

### Phase 1 — Migrate mechanisms to the table

- Migrate one mechanism (`HopperRoller`, simplest) end-to-end and review it as the template.
- Then migrate `Indexer`, `IntakeRoller`, `IntakePivot`, `Flywheel`, `FlywheelKicker`, and `Hood`.
- Delete the hand-rolled `wanted` / `current` / `previous` / `controlState` /
  `if (controlState == …)` blocks.
- Delete `StateMachineSubsystem` and `StateMachineSubsystemIO`.
- Move all state resolution out of `periodic()`.

**Done when:** every mechanism is a `StateMachine<S>`; no `switch` on a state enum in `subsystems/`;
a mechanism's `periodic()` contains only input refresh.

**Risk:** behavior change; mitigated by golden tests written from V1's current behavior before each
migration.

### Phase 2 — Explicit tick order and coordinator split

- Add `TickOrder.ORDER`, `RobotContainer.update()`, and `TickOrderTest`.
- Split `SuperStructure` into `SuperStructure` / `GameState` / `ShotCalculator` / grants-in-`StateSpec`.
- Fix the two-cycle latency and stale-target read.
- Fix hub gating (default `cachedHubActive = false`, gate every firing state), `DISTURBED` feeding,
  `ControlBus` completeness (including `HopperSensor`), and `INDEPENDENT` handling.
- Remove shadow states (`DEFENSE` / `X_OUT` / `EJECTING`) or implement them.
- Make `GameState` the single shift-logic implementation; delete `HubShiftTracker`'s duplicate math.

**Done when:** `TickOrderTest` passes; `SuperStructure` ≤ 150 lines; one shift-logic implementation;
golden tests show the intended latency.

### Phase 3 — Config data and drivetrain decoupling

- Add `config/*Config.java` and `RobotConfigs.select()` with fail-loud unknown serial.
- Add `CanMap` and `validate()`.
- Replace every `getRobotType()` branch in shared code with a `Feature`.
- Add `DrivetrainIO`; make `CommandSwerveDrivetrain` stop extending `WoodBotDrivetrain`; move generated
  constants to neutral data classes; delete `TunerConstants.java`.
- Wire unused Noops; add `VisionIONoop`.

**Done when:** `grep -rn "getRobotType" src/main/java` matches only `config/`; every config constructs
every mechanism; the architecture test for generated imports passes.

### Phase 3.5 — Maple-sim simulation layer (simulation builds only)

- Install the maple-sim vendordep; keep WPILib mechanism physics (`SingleJointedArmSim`,
  `FlywheelSim`) and PhotonVision simulation as they are.
- Add `config/SimConfig` with the robot's `DriveTrainSimulationConfig` built once from neutral swerve
  data, and construct `DrivetrainIOSim` with a `SelfControlledSwerveDriveSimulation` registered once
  with `SimulatedArena`.
- Implement `DrivetrainIOSim`: `updateInputs` reads simulated pose/speeds/gyro into
  `DrivetrainIOInputs`; `addVisionMeasurement` feeds `addVisionEstimation`; `resetPose` sets the
  simulated pose and resets odometry. Delete any hand-rolled `DCMotorSim` swerve plant.
- Call `SimulatedArena.getInstance().simulationPeriodic()` once from `Robot.simulationPeriodic()` and
  `resetFieldForAuto()` at auto init; never from `robotPeriodic()`/`periodic()`.
- Move intake and projectile hooks into the owning `*IOSim` (`IntakeSimulation`, season
  `GamePieceProjectile`s, field pieces) and log game-piece pose arrays via AdvantageKit.
- Add the §14.6 architecture assertions for the maple-sim import boundary and arena tick location.

**Done when:** `SimConfig` runs a named auto end-to-end on the maple-sim arena, the sim test asserts
pose progression, no maple-sim import exists outside simulation code, and the arena is never ticked
on a real robot.

### Phase 4 — Commands, autos, manifests

- Add `commands/XxxCommands` factories; `RobotContainer` ≤ 150 lines; delete unused controllers.
- One stop path.
- Add `PathManifest` + `NamedCommandManifest`; exclude broken autos; fix the double `shootAtHub()`;
  preserve chooser selection; reset `hasAutoRun`; delete or use `PathProvider`; trim `BLinePaths`.
- Add `NamedCommandFinitenessTest`.

**Done when:** the finiteness test passes for every named command; no `"!!!NO PATH!!!"` entry can
exist.

### Phase 5 — Verification and observability

- Add the state machine golden test harness and scenarios for the coordinator and every FSM.
- SystemCheck: typed keys, key-set test, unevaluated alert, real connectivity checks; capture
  baselines per robot.
- Add transition events, alerts, and per-layer timing.
- CI: the sim test runs a named auto and fails hard; coverage ratchet; architecture tests.

**Done when:** the architecture tests are the CI gate and the sim test fails if you break a named
command.

### Phase 6 — Geometry and hygiene

- `FieldConstants` checked lookups + consistency test; single `AllianceFlipUtil`; delete hand-rolled
  flips; `GameState` owns the clock and alliance cache.
- Delete the dead sweep; run SpotBugs `UPM` / `URF` / `UUF` as a CI stage on `main` only.
- Fix the `FieldConstants` NPEs.
- Re-verify every retained V1 doc against V2 and annotate the superseded sections
  (`SubsystemPatterns.md` §4; `SubsystemArchitecture.md` "State Machine Pattern" and "Dual Control
  Modes" wiring).

---

## 20. Non-goals

| Not doing | Why |
| --- | --- |
| Behavior trees / ECS / pub-sub messaging | A 12-state FSM table is the right size for eight mechanisms. Abstraction for its own sake is the failure mode being fixed. |
| Replacing AdvantageKit, PathPlanner, or CTRE swerve generation | These are load-bearing and support the architecture. Keep them. |
| Full IO-ification of the drivetrain | A thin `DrivetrainIO` contract gets the testability win at a fraction of the risk. |
| A code generator for state machines | A hand-written `List.of(StateSpec.of(…))` is readable and greppable. |
| Killing the dual auto system | PathPlanner-for-speed and BLine-for-robustness are both genuine capabilities. Keep both; fix the coupling. |
| Rewriting tests to a new framework | Existing `SystemCheckTest`, `AutoChooserTest`, `PositionUtilsTest`, and `TestWhenCanShootInHubLogic` are the model. Keep and expand them. |
| A new `SuperStructure` abstraction layer | It stays a class with a `StateMachine`. The change is that it stops being a god object. |

---

## 21. Definition of done

- [ ] `StateMachine<S>` + `StateSpec<S>` exist in `framework/` and are the only implementation of a
      state machine in the repo.
- [ ] No mechanism hand-rolls wanted/current/previous; no `switch` on a state enum outside
      `framework/`.
- [ ] Every motion-commanding state declares a timeout.
- [ ] `TickOrder.ORDER` is the only expression of execution order; a test asserts it.
- [ ] A mechanism's `periodic()` does input refresh and logging only.
- [ ] `SuperStructure` ≤ 150 lines and contains no `switch`.
- [ ] No `getRobotType()` outside `config/`; no `WoodBotDrivetrain` import outside `config/`;
      `TunerConstants.java` is deleted.
- [ ] Every config constructs every mechanism; `isNoop()` is not on any IO interface; `updateInputs`
      is abstract on all of them.
- [ ] `CanMap.validate()` runs at startup and unknown serial throws.
- [ ] One shift/hub implementation; `cachedHubActive` defaults false; `DISTURBED` does not feed.
- [ ] `RobotContainer` ≤ 150 lines; command logic lives in `commands/`; one stop path.
- [ ] Named commands are registered through a manifest and a test proves they terminate.
- [ ] Path names come from a manifest; broken autos are excluded; no `"!!!NO PATH!!!"` path is
      reachable.
- [ ] SystemCheck keys are enums; a test asserts the factory's key set equals the generated table;
      unevaluated metrics raise an alert.
- [ ] `AllianceFlipUtil` is the only flip; `FieldConstants` lookups are checked.
- [ ] CI runs build, test, format, a **non-empty** sim auto that fails hard, the architecture tests,
      and the coverage ratchet.
- [ ] Maple-sim is installed as a vendordep; `SimConfig` owns `DriveTrainSimulationConfig`,
      `DrivetrainIOSim` registers one simulated drivetrain with `SimulatedArena`, and hardware
      IO/shared code import no maple-sim.
- [ ] `SimulatedArena.getInstance().simulationPeriodic()` runs once per cycle from
      `Robot.simulationPeriodic()` only; timings are not overridden under AdvantageKit.
- [ ] Intake/game-piece/projectile simulation lives in the owning `*IOSim`, game pieces are logged
      through AdvantageKit, and the CI sim auto fails hard below 1 m.
- [ ] Every superseded V1 doc section is annotated with a pointer to this file.

---

## 22. Open questions

Answer before Phase 3; they change the config shape.

1. **Do we keep `Constants.getRobotType()` at all?** Proposal: keep it as the implementation detail
   inside `config/` (it reads the serial). Every branch outside `config/` uses `Feature`. Is a robot
   ever different in a way a `Feature` cannot express?
2. **Is `Feature` the right granularity?** Candidates: `KICKER`, `DUAL_VISION`, `CLIMBER`, `TURRET`.
   Too coarse and we are back to type checks; too fine and the set becomes the robot.
3. **Vision heading correction.** Is the `999999.0` rotation std dev a deliberate modeling choice
   (believed yaw is unreliable) or a leftover? This determines whether the rotation std dev work is a
   fix or a non-issue.
4. **SystemCheck baselines.** Are we committing to capturing logs for all three robots before the
   first event, or gating the framework behind a flag this season? The answer changes Phase 5 scope
   materially.
5. **Where does the `controlState` vocabulary go?** `ControlState.SUPERSTRUCTURE` / `INDEPENDENT` is
   retained verbatim. Do we want a third value (for example, `DISABLED_HOLD`), or is `INDEPENDENT` +
   a hold command enough?
6. **Who owns `TickOrder`?** Proposal: `RobotContainer`, because it assembles. Alternative: the
   `config/*Config` so each robot can express a different pipeline. Proposal is simpler; confirm.
7. **Maple-sim scope per robot.** Do all three robots get full intake/projectile game-piece
   simulation, or only the competition robot? Proposal: every config gets the drivetrain arena;
   game-piece mechanisms are simulated wherever the mechanism exists (absent hardware is Noop IO).
