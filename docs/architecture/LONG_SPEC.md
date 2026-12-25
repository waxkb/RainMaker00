# Architecture V2 — Long Specification

**Status:** normative target architecture for the 2027 season
**Reference implementation:** 2026 season ("REBUILT")
**Companion:** `SHORT_SPEC.md` is a shorter, higher-level guide to the same architecture that does not enumerate every rule and invariant. This document is the complete normative specification; if the two differ, this document wins.

---

## Table of Contents

1. [Purpose and scope](#1-purpose-and-scope)
2. [Retained baseline contracts](#2-retained-baseline-contracts)
3. [Design constitution](#3-design-constitution)
4. [Architecture at a glance](#4-architecture-at-a-glance)
5. [Layer 0: Robot configuration is data](#5-layer-0-robot-configuration-is-data)
6. [Layer 1: IO layer, hardened](#6-layer-1-io-layer-hardened)
7. [Layer 2: State machine framework](#7-layer-2-state-machine-framework)
8. [Layer 3: Explicit tick orchestration](#8-layer-3-explicit-tick-orchestration)
9. [Layer 4: Coordination](#9-layer-4-coordination)
10. [Layer 5: Commands and bindings](#10-layer-5-commands-and-bindings)
11. [Layer 6: Drivetrain, vision, pose](#11-layer-6-drivetrain-vision-pose)
12. [Layer 7: Autonomous](#12-layer-7-autonomous)
13. [Layer 8: Verification](#13-layer-8-verification)
14. [Layer 9: Observability](#14-layer-9-observability)
15. [Geometry: one source of truth](#15-geometry-one-source-of-truth)
16. [Folder layout](#16-folder-layout)
17. [Conventions](#17-conventions)
18. [Non-goals](#18-non-goals)
19. [Definition of done](#19-definition-of-done)
20. [Open questions](#20-open-questions)

---

## 1. Purpose and scope

**What's new:** four target changes define this architecture: a tested state-machine framework,
explicit sources of truth for order/pose/geometry, robot differences as data, and verification gates
that enforce the constitution.

This specification defines the target architecture through four changes on top of the existing
layering:

1. **Build the missing framework.** The abstraction the design hangs on is a real, tested
   `StateMachine<S>` value, not a one-off base class.
2. **Make the coordinate system explicit.** Execution order, pose fusion, and geometry each have one
   declared source of truth.
3. **Turn hardware differences into data.** Robot differences are `Feature` flags and
   `RobotConfig`s, never robot-type branches in shared logic.
4. **Make verification actually gate.** Tests, manifests, alerts, and CI gates enforce the
   constitution, not document intentions.

This is not a rewrite. The IO layer, the two-layer state system, the coordinator's responsibility, the
command style, logging, and simulation keep the contracts in §2.

---

## 2. Retained baseline contracts

**What's new:** the baseline contracts are stated once here as commitments; the sections below list
the V2 deltas to each.

These baseline contracts remain in force:

- **IO layer pattern.** `XxxIO` interface + `XxxIOInputs` (`@AutoLog`) + per-robot / Sim / Noop
  implementations. FRC 6328 style. Single-actuator mechanisms share one `MotorIO` capability with
  `@AutoLog` inputs and hardware/sim/noop adapters (§6).
- **Mechanism library.** `frc.robot.lib.mechanism` supplies `MechanismConfig` (one immutable record for a
  motor mechanism's per-robot numbers), the `MotorIO` capability, and the `RollerMechanism`,
  `FlywheelMechanism` and `PositionMechanism` bases with named goal enums, bounded live tunables,
  homing and a standard command set (§6).
- **Two-layer state system.** "Wanted" state (what commands and the supervisor ask for) versus
  "internal" state (what the machine resolves to).
- **`ControlState.SUPERSTRUCTURE` / `INDEPENDENT`.** The two control states keep their existing
  semantics and tuning workflow.
- **`SuperStructure` as the coordinator** that owns non-drivetrain mechanisms and holds game logic.
- **Subsystems own hardware; commands request states; the supervisor coordinates.** The task-graph /
  command-composition style, `InstantCommand` fire-and-forget grants, and `runEnd` / `runOnce` idioms
  stay in force.
- **AdvantageKit logging in `Robot.java`**, the replay workflow, `Logger.recordOutput`, and
  `Logger.processInputs`.
- **Simulation architecture.** WPILib mechanism models (`TalonFX` + `SingleJointedArmSim`,
  SparkMax + `FlywheelSim`), PhotonVision simulation, and **maple-sim** for the drivetrain, field and
  game pieces. Maple-sim layers alongside WPILib simulation and AdvantageKit; it replaces only the
  hand-assembled swerve `DCMotorSim` plant. One vendordep, one arena, simulation builds only (§11).
- **Naming conventions.** The existing naming rules remain in force.
- **Mechanism behavior that is not structure.** Shoot-on-the-move shot math, mechanism safety behaviors
  (jam detection with bounded retries, stall backoff, debounce/hysteresis, disconnect fail-safe,
  soft-limit smoothing) and the per-mechanism state enums stay in place; their contracts are written
  down in §9 (shot math) and §6 (mechanism capability contracts); none is left implicit.

The remaining sections specify every V2 delta to these contracts.

---

## 3. Design constitution

**What's new:** the six rules are enforced by architecture tests and CI gates (§13.6), not left to
convention.

Six rules define V2. Every change is judged against them, and they are enforced by tests (§13.6).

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

## 4. Architecture at a glance

**What's new:** execution order and robot features are explicit cross-cutting axes, and the
framework, mechanism library and configuration layers are named explicitly.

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
│  lib/mechanism  MechanismConfig · MotorIO · XxxMechanism │  ← motor mechanisms
├──────────────────────────────────────────────────────────┤
│  framework/   StateMachine · StateSpec · TickOrder       │  ← state-machine framework
├──────────────────────────────────────────────────────────┤
│  IO layer  MotorIO / XxxIO / Inputs (@AutoLog)           │  ← hardware abstraction
│            Sim / Noop adapters                           │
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

Order is declared in `TickOrder` and asserted by a test; this diagram shows it. It is never an
accident of constructor line order.

---

## 5. Layer 0: Robot configuration is data

**What's new:** one config file per robot, a `Feature` set replacing robot-type branches, typed
`RobotData` records, immutable `MechanismConfig` records, and startup `CanMap` validation.

Configuration is an object whose sole job is to produce a fully wired superstructure.

```java
package frc.robot.config;

public interface RobotConfig {
  RobotType type();
  Optional<String> serialAddress();
  Set<Feature> features();

  /** This robot's calibration records: drivetrain, shooting tables, mechanism configs. */
  RobotData data();

  /** Build every mechanism from data() and this robot's IO choices. Absent hardware uses MotorIONoop. */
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

  @Override public RobotData data() { return CompBotData.INSTANCE; }

  @Override public SuperStructure createSuperStructure() { /* consumes data() */ }

  @Override public void validate() { CanMap.validate(); }
}
```

### Rules

| Rule | Rationale |
| --- | --- |
| One file per robot in `frc.robot.config`. Adding a robot = new file + one registry line. | No configuration switch to edit, no merge conflicts during build season. |
| Selection lives in one place: `RobotConfigs.select(Optional<String> serial)`. Unknown serial **throws** with the observed serial in the message. | Eliminates the silent fallback to the wrong robot's CAN IDs and inversions. |
| `Constants.getRobotType()` and `getRobotType() == WOODBOT` are **banned** outside `frc.robot.config`. | Shared code asks `features().contains(Feature.X)`, not "am I a WoodBot". |
| Every config constructs every mechanism. Absent hardware ⇒ a `MotorIONoop` (motor mechanism) or `XxxIONoop` (sensor/vision). No null, no omission. | Makes presence a config fact and makes all configs structurally identical. |
| `validate()` runs at startup: CAN ID uniqueness per bus, required features present, every declared mechanism constructed, every named command registered. | Turns the CAN-ID checklist item into a runtime assertion. |
| `RobotType.REPLAY` is produced during replay, not the serial switch. Or delete it. | An enum value nobody can reach is a lie in the logs. |
| Generated swerve constants are **data only**, in one neutral package. Nothing extends another robot's generated class. | `CommandSwerveDrivetrain` must never import `WoodBotDrivetrain`. |
| Per-robot numbers live in that robot's **data records**, reached through `RobotConfig.data()`. Nested `Constants.<Robot>Constants` classes and robot-type-switched getters (`getMaxSpeed()`, `getMaxAngularVelocity()`) are deleted. | One place per robot for swerve limits, shooting tables, transforms and mechanism configs; shared code receives a record, never asks who the robot is. |
| A motor mechanism's per-robot numbers are its `MechanismConfig` record (§6), held in `RobotData.mechanisms()`. That robot's config file builds it once with `MechanismConfig.builder(...)` (or `.toBuilder()` from another robot's record), registers every CAN ID through `CanMap`, and `validate()` rejects any value the mechanism type requires that was left unset. | The record is the single source for CAN ID, gearing, gains, limits, tolerances, homing and sim plant; no `subsystems/.../XxxConfigs.java` class and no robot-type switch exists. |

### Robot data records

A robot's numbers are immutable records in `config/`, returned by `RobotConfig.data()`:

```java
public record RobotData(DrivetrainData drivetrain, ShootingData shooting) {}

public record DrivetrainData(
    double maxSpeedMetersPerSecond,
    double maxAngularVelocityRadPerSec,
    /* neutral swerve geometry + gains; the same record feeds DrivetrainIOTalonFX and SimConfig */
    Object swerveGeometry) {}

public record ShootingData(
    Transform2d robotToShooter,
    InterpolatingDoubleTreeMap shotHoodAngleMap,
    InterpolatingDoubleTreeMap shotFlywheelSpeedMap,
    InterpolatingDoubleTreeMap shotTimeOfFlightMap,
    InterpolatingDoubleTreeMap passHoodAngleMap,
    InterpolatingDoubleTreeMap passFlywheelSpeedMap,
    InterpolatingDoubleTreeMap passTimeOfFlightMap,
    double minShotDistanceMeters, double maxShotDistanceMeters,
    double minPassDistanceMeters, double maxPassDistanceMeters,
    double velocityCompensationFactor,
    double indexerToFlywheelSeconds,   // feed delay used by the hub lookahead
    double preShotUnjamSeconds) {}     // the pre-shot reverse duration
```

| Rule | Rationale |
| --- | --- |
| Each consumer takes only the record it needs (`ShootingData` into the shot calculators, `DrivetrainData` into the drivetrain and `SimConfig`), never a whole-config grab bag. | Records are testable in isolation and cannot drag hardware wiring into a pure test. |
| Every value is calibrated for **that** robot, with the sources named in a comment or the calibration record. A table entry with no calibration source is a placeholder and must fail `validate()`. | Stops a placeholder number from reaching a match; nothing in the repo may be a silent sample default. |
| Immutable records only; no mutable statics for robot data. `AUTO_WINNER` and friends are gone (§17). | Replay must reproduce from inputs, and mutable statics break that. |

### `CanMap`

```java
public final class CanMap {
  public static CanId of(Bus bus, int id);   // registers
  public static void validate();             // throws on duplicate (bus, id)
}
```

Declare every ID through `CanMap`, including follower motors and encoders. `validate()` fails at first
startup, preventing a brownout.

---

## 6. Layer 1: IO layer, hardened

**What's new:** `updateInputs` is abstract on every IO interface, `isNoop()` is removed,
single-actuator mechanisms share the `MechanismConfig`/`MotorIO` library, safety behavior is a
declared contract, and strategy variants are data-selected.

The IO pattern is used for sensors, vision and the drivetrain; single-actuator mechanisms share one
capability interface. V2 tightens the contract leaks and standardizes the outlier.

| Change | Requirement |
| --- | --- |
| `updateInputs` in the interface | **Abstract** on every `MotorIO` and every `XxxIO`. A new implementation that forgets to override it must not compile. `MotorIONoop` / `XxxIONoop` override it with an explicit empty body. |
| `isNoop()` | **Removed** from IO. Presence is a config fact: `mechanism.isPresent()` or `features().contains(...)`. |
| Single-actuator mechanism IO | One shared `MotorIO` capability for every mechanism with one leader motor (plus followers). Adapters: `MotorIOTalonFX` (hardware), `MotorIOTalonFXSim` (TalonFX sim bridge over a WPILib plant), `MotorIONoop` (absent hardware and replay). The mechanism's numbers come from one `MechanismConfig` record. |
| Sensor / multi-actuator mechanism IO | One `XxxIO` interface per mechanism, plus `DrivetrainIO` and `VisionIONoop`. A vision-less config must be expressible without nulls. |
| `IndexerIOInputs` | Nested `@AutoLog` record like every other subsystem. The top-level marker file and `StateMachineSubsystemIO` are deleted. |
| Control-strategy variants | A mechanism may have more than one implementation when the difference is a control strategy (for example a torque-current PID flywheel and a bang-bang flywheel). The **selection is data** — a `Feature` flag or a field on the robot's data record — never an `if` inside the mechanism or its FSM, and variants nothing selects are deleted. |
| Strategy facts the FSM must know | If a strategy changes what the FSM may tolerate (a bang-bang flywheel oscillates around setpoint), the fact is exposed as data on the injected record (`boolean bangBang`) and read by the `requires` guard — not by importing the IO class. |
| Simulation-only physics | Maple-sim is imported only in `*IOSim` and `config/SimConfig`; hardware IO and shared code never import it (§11). |
| Sim/tunable test hooks in IO | Kept, but **test scenarios** move to `frc.robot.test`; IO contains only physics and injection ports. |

### The IO invariant

`updateInputs` may only read from hardware (or a physics model) and write into `inputs`. `applyOutputs`
may only write to hardware. No logic, no state, no decisions — no clamping, no mode selection, no
soft-limit policy inside IO. This is a review rule and an architecture test (§13.6).

### Single-actuator mechanism library

Every mechanism driven by one leader motor (with any number of followers) uses the vendored
`frc.robot.lib.mechanism` library and its `MechanismConfig` record; there is no hand-written `XxxIO` for it.

| Piece | Contract |
| --- | --- |
| `MechanismConfig` | Immutable record of everything the mechanism needs: CAN ID/bus/followers (IDs from `CanMap`), inversion, brake mode, current limits, `reduction`, `unitsPerRotation` (chosen with `rotations()`, `degrees()` or `meters(drumDiameter)`), gains in mechanism units, gravity type, Motion Magic cruise/acceleration, soft limits, position/velocity tolerance, settle time, starting position, homing volts/position, move timeout, sim plant and its physics parameters. Built once per robot with `MechanismConfig.builder(...)` or derived with `.toBuilder()`. Every field the chosen type requires is set explicitly; `build()` / `RobotConfig.validate()` throws with the field name when one is missing. |
| Units | Every position, velocity, limit, tolerance and gain in `MechanismConfig` is in mechanism units. The IO adapter converts to and from motor rotations; nothing above the IO layer sees motor rotations. |
| `MotorIO` | One `@AutoLog` inputs struct (`connected`, fixed-size `followersConnected`, `position`, `velocity`, `appliedVolts`, stator/supply current, temp) and the output set `setVoltage`, `setPosition`, `setVelocity`, `stop`, `resetPosition`, `setGains`, `setSoftLimitsEnabled`. `updateInputs` is abstract. |
| Adapters | `MotorIOTalonFX` (leader + followers, Slot0/MotionMagic/soft limits from the config), `MotorIOTalonFXSim` (the same TalonFX code over a `SingleJointedArmSim` / `ElevatorSim` / `DCMotorSim` chosen by the config), `MotorIONoop` (absent hardware and replay). The vendor adapter owns unit conversion and status-signal refresh; it makes no decisions. |
| Mechanism bases | `RollerMechanism` (goal = volts), `FlywheelMechanism` (goal = units/s, tolerance on velocity, zero goal coasts), `PositionMechanism` (goal = position, holds position when no goal is set, homing). Each subclass declares a `Goal` enum implementing `Mechanism.Goal` and nothing else; a mechanism with several control phases keeps a richer `StateMachine<XxxState>` and uses goals as setpoint sources (§7). |
| Goal enum | Every enum declares a real rest state (`STOW` / `OFF` / `IDLE`) and marks which goals are steady; every goal's value and tuning range live in that robot's `MechanismConfig`, and the mechanism constructor throws if the enum and config disagree. There is no nullable goal. |
| Homing | A declared `StateSpec` (`HOMING`) with the configured timeout, drive-into-the-hard-stop voltage, home position and stall debounce. A position mechanism with homing configured starts un-homed, raises an `Alert` and refuses motion goals until homed; homing is not a `Commands.print` fallback. |
| Standard commands | `setGoal(G)` (command) and `requestGoal(G)` (allocation-free coordinator/FSM grant), `goToAndWait(G)`, `runGoal(G)`, `stop()`, `runVoltage(supplier)`, and `home()` for position mechanisms. `goToAndWait` and `home` carry the configured move timeout so they always terminate; `runGoal` / `runVoltage` are never registered as named commands. Named-command registration lives in `commands/XxxCommands` through `NamedCommandManifest` (§10). |
| Package boundary | `frc.robot.lib.mechanism` (and `frc.robot.lib.util.LoggedTunableNumber`) imports only `frc.robot.framework..` from robot code — no `config`, no `Constants`, no `subsystems`, no `DriverStation`, no `getRobotType()`. Vendor types appear only in `MotorIOTalonFX` / `MotorIOTalonFXSim`; no `com.pathplanner..` import. The tuning flag is injected (`Feature.TUNING`). |

### Mechanism capability contracts

A mechanism's safety behavior is a declared, tested contract, not an accident of its `onTick`:

| Capability | Contract |
| --- | --- |
| Jam detection | An intake/feeder that can jam detects it from stator current below a speed threshold for a debounce window, enters a reversing state, and retries a **bounded** number of times before latching a stopped state and raising an `Alert`. Attempts are a named constant. |
| Stall / backoff | A position mechanism that hits a hard stop backs off by a configured amount and does not fight the stall; thresholds and the backoff are named constants in that mechanism's data record. |
| Homing | A position mechanism that homes declares a `HOMING` StateSpec: timeout, stall-debounce window, drive voltage and hard-stop position come from its `MechanismConfig`. Success resets the encoder and marks the mechanism homed; failure leaves it un-homed and raises an `Alert`. |
| Debounce and hysteresis | Every edge-triggered condition (ball-fired, underspeed, sensor full/empty) debounces both edges with a named window; a latching sensor is a distinct wanted state from a live-mirroring one, and the difference is in its JavaDoc. |
| Disconnect fail-safe | When `inputs.connected` is false (or a follower reports disconnected) a mechanism resolves to its **safe direction** (sensor: report the state that stops feeding, not the state that keeps feeding) and raises an `Alert`. The fail-safe state is named in the StateSpec, not a default branch. |
| Soft-limit smoothing | Motion near a soft limit may switch to a slower controlled profile; the switch is a StateSpec transition on a configured proximity, never a hidden `if` in the IO. |
| Multi-motor inputs | A mechanism with several motors declares `MAX_MOTORS` / `MAX_FOLLOWERS` and uses fixed-size arrays in its inputs; `updateInputs` allocates nothing. |
| Sensors | A sensor-only mechanism has the same IO pattern and its wanted state is set **only** by the coordinator (or the owning mechanism's FSM); `INDEPENDENT` skips the coordinator's sensor commands too (§9). |
| Evidence | Each of the above has a test at the right layer (pure for debounce/hysteresis, sim for stall/jam) or it is not a contract. |

### Live tuning

Tuning knobs used during practice are `LoggedNetworkNumber` values under `/Tuning/<Mechanism>/<Knob>`,
read by the owning `*TuneCommand` and gated by `Feature.TUNING`. Tunables are logged, replayable and
bounded to a range declared in the mechanism's config/tune command; they are **not** a second
configuration path — once a value is settled it moves into that robot's `MechanismConfig` record and
the tunable is deleted or left at the record's value. A tuning change applies gains or soft limits
from a tuning command or `afterScheduler()`, never from `periodic()` or a tick.

---

## 7. Layer 2: State machine framework

**What's new:** `StateMachine<S>` and `StateSpec<S>` are the single table-driven implementation;
motion states declare `timeout` or `hold`; goal enums are state machines; golden traces replace
switch logic.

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
  Builder<S> hold();                                        // explicit opt-out for indefinite hold states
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

### Mechanism goal states

A single-actuator mechanism's `Goal` enum is its state enum: one `StateSpec` per goal, with `onTick`
applying the goal value. A goal that commands motion (a position target) declares
`.timeout(moveTimeoutSeconds, restGoal)` with the timeout from its `MechanismConfig`; a goal that
intentionally holds a steady output (roller duty, flywheel speed) declares `.hold()`. The enum's rest
goal (`STOW` / `OFF` / `IDLE`) is the initial state, so there is no nullable goal and `stop()` sets
wanted to it. A mechanism with several control phases (for example a bang-bang flywheel's
spinup/hold/underspeed) declares a richer state enum, keeps one `StateMachine<XxxState>`, and
exposes goals as setpoint sources; it obeys the same table and golden-trace rules.

### Framework requirements

| Requirement | Contract |
| --- | --- |
| Pure testability | `fsm.tick(t, fakeCtx)` runs a pure test with a fake clock. |
| Timeouts | `timeout(Duration, safeState)` is **required** for any state that commands motion; the builder enforces it. A state that intentionally holds a setpoint or steady duty indefinitely (a flywheel at setpoint, a roller running) declares `hold()` instead, so the builder can require *exactly one* of the two — an undeclared state does not build. `hold()` is a deliberate declaration, reviewed like a timeout, never a default. |
| Transition visibility | `TransitionEvent` stream (from/to/wanted/reason/time) is logged on change. |
| Guards | A state's stay condition is a declared `requires(Predicate<ctx>)`, not an `if` buried in `applyState`. |
| Adding a state | Add one `StateSpec`; the builder rejects unreachable states. |
| Duplication | There is one `StateMachine` implementation. |
| Scope | No hierarchical states, parallel regions, or history pseudostates. Compose a second `StateMachine` from the coordinator when needed (for example `ShooterFSM` and `TargetFSM`). |
| State enums | No `switch` on a state enum outside `framework/`. |
| Goal states | Every mechanism goal has exactly one `StateSpec` and the enum declares a rest goal; `setGoal` / `stop` are `setWanted` on the machine, never a nullable field. |

### `TransitionContext`

```java
public interface TransitionContext {
  double nowSeconds();
  GamePhase gamePhase();      // AUTO / TELEOP / DISABLED (§14 clock)
  // Mechanism-specific typed views implement this interface:
  // IntakeContext ic = IntakeContext.from(inputs, gamePhase)
}
```

`ctx` is a small, typed, immutable snapshot, so a golden test can replay a whole match offline.

## 8. Layer 3: Explicit tick orchestration

**What's new:** `Robot.robotPeriodic()` has a fixed three-call frame around the scheduler,
`TickOrder.ORDER` is the only execution-order declaration, the coordinator tick is the only
mechanism tick, and per-cycle caches are invalidated once.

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
  public void beginCycle();            // called once per cycle by the scheduler frame
  public double nowSeconds();          // monotonic, injectable in tests
  public double dtSeconds();           // per-cycle dt; mechanism sim IO sub-steps this
}
```

`RobotContainer` owns an ordered `List<Tickable>`. `Robot.robotPeriodic()` has exactly three calls,
with the command scheduler between them:

```java
@Override
public void robotPeriodic() {
  m_robotContainer.beforeScheduler();   // 1. invalidate per-cycle caches, then TickOrder.ORDER
  CommandScheduler.getInstance().run(); // 2. command execution
  m_robotContainer.afterScheduler();    // 3. transition-event drain, NT flush, loop-timing record
}
```

What belongs in each phase:

| Phase | May do | Must not do |
| --- | --- | --- |
| `beforeScheduler()` | Invalidate per-cycle caches **once** (shot calculator cache, drivetrain state cache); refresh inputs; run the `TickOrder.ORDER` ticks (drivetrain, vision fusion, coordination, mechanisms) | Run commands or read command effects from this cycle |
| `CommandScheduler.run()` | Command execution, bindings, `requires()` semantics | Contain state resolution or ticks |
| `afterScheduler()` | Drain and log transition events, flush deferred NetworkTables writes issued with `_NoFlush` during the tick (for example camera orientation), record per-layer loop timing | Set mechanism state or write hardware |

The scheduler boundary is **not** a `TickLayer`: `TickOrder.ORDER` covers phase 1 only, and an
architecture test asserts `robotPeriodic()` contains exactly these three calls.

### Rules

1. **A mechanism's `periodic()` only reads inputs.** It performs `io.updateInputs(inputs)` and logging
   only (`Logger.processInputs(logKey, inputs)`). No state resolution, no output writes. `Mechanism`
   keeps that split: its `tick(nowSeconds)` runs the mechanism's `StateMachine`, applies the resolved
   state's IO, and honors `ControlState.INDEPENDENT` by returning early.
2. **Order lives in `TickOrder.ORDER`** — a single list literal. Order must not depend on construction
   order.
3. **The coordinator tick is the only place a mechanism's state machine is ticked.** A mechanism is a
   `Tickable` on the `MECHANISMS` layer and a member of `ControlBus`; nothing ticks it from
   `periodic()` or a command. Grant to actuation latency is deterministically one cycle.
4. **Per-cycle caches are invalidated once, at the top of `beforeScheduler()`** — never inside a
   mechanism, never by a command. A value that must be refreshed per cycle is cleared in exactly one
   place so a cache cannot outlive its cycle inside the tick order (§9 shot cache, §11 drivetrain
   state cache).
5. **Deferred NetworkTables writes are flushed in `afterScheduler()`.** Any write that must be issued
   but not sent mid-cycle uses the vendor's `_NoFlush` form during the tick and is flushed once in
   phase 3, so the value the camera sees matches the pose used this cycle.
6. **A test asserts the order.** `TickOrderTest` asserts the list equals the expected sequence and
   that every constructed `Tickable` appears in it exactly once; an architecture test asserts the
   three-call shape of `robotPeriodic()`.

### Why keep `SubsystemBase`

Command `requires()` semantics and scheduler interrupts stay in force. Mechanisms stay
`SubsystemBase`s, but do no state work in `periodic()`. `RobotContainer.beforeScheduler()` ticks them
explicitly (`afterScheduler()` drains their events); `periodic()` is input refresh only. This makes
order explicit while preserving command behavior. A `Mechanism` from `frc.robot.lib.mechanism` implements
`Tickable` and `Controllable` directly, so it joins the same tick order and `ControlBus` with no
adapter.

---

## 9. Layer 4: Coordination

**What's new:** `SuperStructure` becomes a `StateMachine<SuperState>` with no switches, `GameState`
owns hub/shift lookahead and grace windows, and `ShotCalculator` has a per-family contract with a
per-cycle cache.

`SuperStructure` is split into four roles, one per file or concern.

| Role | Class | Responsibility |
| --- | --- | --- |
| **Goal selection** | `SuperStructure` | `setWantedSuperState()` / `getCurrentSuperState()`, superstate→grant translation, `ControlBus` propagation. Target ~120 lines; never more than §19's limit. |
| **Game facts** | `GameState` | Hub active **now** and hub active **when a shot lands**, shift phase, alliance, match time, auto winner, countdown. Pure functions; fully unit-tested; one implementation (see `GameState` below). |
| **Shot math** | `ShotCalculator` | One calculator per target family (`hub`, `pass`), fed by that robot's `ShootingData` record, cached per cycle (see `Shot math contract` below). |
| **Actuation grants** | Inside `StateSpec`s | `Indexer` / `HopperRoller` / `ShooterFSM` wanted states are set from `onEnter` / `onTick` of the superstate. |

### Rules

| Rule | Rationale |
| --- | --- |
| `SuperStructure` never reads a child's *internal* state to decide its own transition. It reads *inputs* (via the child's inputs struct) or the child's `settled()`. | Removes the read-back-into-own-decision cycle. |
| Setpoint ownership is explicit: a mechanism owns its setpoint; the coordinator supplies a *setpoint source* (`Supplier<Shot>`) resolved in the coordinator's tick **before** the mechanism ticks. | Removes ownership inversion. |
| No `switch` in `SuperStructure`. Superstate resolution is a `StateMachine<SuperState>` like every other machine. | One mechanism everywhere. |
| `canShootToTarget` is a named `Predicate` on the shooting `StateSpec`, not a callback passed by the coordinator into a child. | Removes the callback cycle. |
| Hub gating applies to **every** state that can fire, including `AUTO_CYCLE_SHOOTING`. `cachedHubActive` defaults to `false` (fail-safe). | A forced shot must not fire at an inactive hub. |
| `DISTURBED` does not feed. Only `FIRING` feeds. | Balls must not keep feeding during a sustained RPM drop. |
| `INDEPENDENT` is honored by the coordinator: it skips the tick for mechanisms in `INDEPENDENT` **and** does not command their sensors. | `INDEPENDENT` must mean independent for the coordinator and sensors too. |
| `ControlState` propagation goes through a `ControlBus` (one list of `Controllable`), not hand-written setter lines. `ControlBusTest` asserts every mechanism is registered. | A new mechanism cannot be forgotten. |
| Shadow states (`DEFENSE`, `X_OUT`, `EJECTING`) either have a `StateSpec` or are removed from the enum. | No silently resolved states that report otherwise. |
| No concrete setpoint literals in `SuperStructure`. Forced-shot setpoints, tolerances and gains come from the robot's records (§5). | Keeps the coordinator pure logic and keeps calibrated numbers in the calibrated place. |
| A pre-shot or between-shots behavior (a short reverse while preparing to fire, a feed only on `FIRING`) is a **grant inside the relevant `StateSpec`**, with its duration a named constant in the robot record. | Coordination behavior is declared, reviewable and golden-tested, not hidden in an `if`. |

### `GameState`

The hub gate is a **lookahead** question, not a snapshot: the shooter needs to know whether our
hub is active when the ball lands, and the dashboard needs the current phase and countdown. Both
read the same cached `GameState` so they cannot disagree.

```java
public final class GameState {
  /** Refreshed once per cycle in the coordinator tick, before any decision uses it. */
  void update(GamePhase phase, double matchTimeSeconds, Optional<Alliance> alliance,
              String gameSpecificMessage, double tofSeconds, double feedDelaySeconds);

  boolean hubActiveNow();                        // fail-safe false until known active
  boolean hubActiveAtShotLanding();              // queued: hub active at now - tof - feedDelay
  Optional<Alliance> autoWinner();
  ShiftPhase shiftPhase();                       // AUTO / TRANSITION / SHIFT_n / ENDGAME / DISABLED
  double secondsLeftInPhase();                   // dashboard countdown reads this, same object

  // Pure, static, table-tested — no DriverStation reads inside (tests drive these with a fake clock):
  static boolean computeHubActive(double landingTimeSeconds, Optional<Alliance> alliance,
      Optional<Alliance> autoWinner);
  static Optional<Alliance> autoWinnerFrom(String gameSpecificMessage);
}

public enum ShiftPhase { AUTO, TRANSITION, SHIFT_1, SHIFT_2, SHIFT_3, SHIFT_4, ENDGAME, DISABLED }
```

| Rule | Contract |
| --- | --- |
| **One schedule** | Shift boundaries live in one table in `RobotUtils`, consumed only by `GameState`. No second copy in the dashboard tracker. |
| **Alternation** | Shifts alternate for auto-winner and auto-loser as a pure function of `(landingTime, alliance, autoWinner)`; the winner is parsed from the game-specific message first character (`'R'` / `'B'`), unknown ⇒ hub inactive. |
| **Landing lookahead** | `hubActiveAtShotLanding` subtracts the shot's time-of-flight **and** the feed delay from match time before classifying the phase, so a shot launched in an active window that lands in an inactive one is gated. |
| **Grace windows** | Each boundary carries a configured grace window (in `seconds`) on both sides where both hubs count as active, so a ball launched just before a boundary is not lost. The grace value lives in the season constants record, never inline. |
| **Alliance cached per cycle** | `DriverStation.getAlliance()` is read once per cycle in `GameState.update`, nowhere else (`shouldFlip()` included). |
| **Dashboard is a reader** | Any shift tracker / SmartDashboard publisher reads `GameState`; it computes no schedule of its own. |
| **Fail-safe** | `hubActiveNow()` and `hubActiveAtShotLanding()` return `false` when the phase is `DISABLED`, the alliance is unknown, or the auto winner is unknown. |

### Shot math contract

`ShotCalculator` is the one implementation of the shooting solution, and its data is robot data
(§5 `ShootingData`). It is not re-derived per target family: construct one instance per target
family (`hub`, `pass`) with that family's tables.

| Element | Contract |
| --- | --- |
| Inputs | Pose supplier (drivetrain), **commanded** field-velocity supplier (not measured — the shot is aimed at what we asked for), target supplier, the robot's `ShootingData`. |
| `Shot` output record | `Shot(Rotation2d targetHeading, double hoodAngle, double flywheelSpeed, double timeOfFlightSeconds, boolean isValid)`. Nothing else is exposed to the coordinator. |
| Shoot-on-the-move | Shooter position = robot pose + `robotToShooter`; shooter velocity = robot field velocity + ω × offset. Time-of-flight is a **bounded fixed-point iteration** (fixed iteration cap) against the time-of-flight map; the effective distance is clamped to that family's `[min, max]` band; heading is `angleToTarget − robotToShooter.getRotation()`. |
| Tables | Hood angle, flywheel speed and time-of-flight are interpolating maps per family, from the robot record. Flywheel speed may carry the configured velocity-compensation term (`currentSpeed / maxSpeed × factor`); the factor is robot data (zero for robots without it). |
| Validity | `isValid` is false when the lookahead distance falls outside the family's band; the coordinator treats `isValid == false` as "do not fire". |
| Caching | The solution is cached for the cycle and cleared **once** in `beforeScheduler()` (§8); the cache cannot outlive its cycle. |
| Setpoint source | The coordinator installs the `Supplier<Shot>` on the mechanism (`flywheel.setShootVelocitySupplier(...)`, `hood.setHoodAngleSupplier(...)`) resolved in its tick before the mechanism ticks; a forced-shot superstate overrides it with values from the robot record, never literals. |
| Target selection | Hub vs pass is a `StateMachine` (`TargetFSM`) resolving `AUTO` from the field zone; the active calculator is `getActiveCalculator()`. Zones come from `PositionUtils` (§15). |
| Evidence | `ShotCalculator` unit tests: static shot, convergence on a moving target, cache invalidation, clamping at both band edges, `isValid` at the edges. `TargetFSM`/`ShooterFSM` have golden traces. |

---

## 10. Layer 5: Commands and bindings

**What's new:** command logic moves into `XxxCommands` factories, bindings stay trivial,
`RobotContainer` has a size limit, named commands go through a manifest with a finiteness test, and
there is one stop path.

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
| Single-actuator mechanisms get their standard command set from `Mechanism`: `setGoal(G)`, `goToAndWait(G)`, `runGoal(G)`, `stop()`, `runVoltage(supplier)`, and `home()` for position mechanisms. `goToAndWait` and `home` carry the configured move timeout so they always terminate; `runGoal` / `runVoltage` are never registered as named commands. Named-command registration lives in `commands/XxxCommands` and goes through `NamedCommandManifest` — never in the mechanism or a vendor library. | One command definition per behavior, bounded by data, and no path-library dependency inside `subsystems/` or `frc.robot.lib`. |
| **Business logic never lives in a binding lambda.** A binding may only call a factory or set a wanted state. | Bindings cannot become the hidden control path. |
| `RobotContainer` targets **≤150 lines**: assembly + `driver.bind()`. Split into `Bindings.java` if needed. | Reviewable in one screen. |
| Every command a BLine path event trigger can invoke goes through `registerNamedCommand(name, cmd)`, which registers the name into a manifest and with BLine's `FollowPath.registerEventTrigger`. | §13.4 asserts every named command terminates. |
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

## 11. Layer 6: Drivetrain, vision, pose

**What's new:** the drivetrain moves behind `DrivetrainIO` with neutral generated constants; vision
acceptance becomes a declared policy with named thresholds and std-dev tables; maple-sim joins as
the arena/swerve simulation layer.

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
| Drivetrain limits are robot data. Max speed and max angular velocity come from `RobotConfig.data().drivetrain()` and are passed to the drivetrain, `SimConfig` and the shot calculators; a robot-type-switched `getMaxSpeed()` is deleted (§5). | One owner for the limits the drivetrain and the shot math must agree on. |
| `DrivetrainIO` exposes only what the coordinator needs (`Pose2d`, velocity, `addVisionMeasurement`, alignment). | `SuperStructure` is testable with a fake pose source and no drivetrain. |
| `SuperStructure` depends on `DrivetrainIO` (or a `PoseSource` interface), never on `CommandSwerveDrivetrain`. | Dependency inversion at the boundary that matters for tests. |
| Vision fusion stays in the drivetrain. `Vision` produces `VisionMeasurement`s; the drivetrain owns the estimator. | The estimator has one owner. |
| **Real rotation std dev.** Use a measured heading and per-camera yaw residual, with a table analogous to the translation table. A camera that cannot see a tag's yaw well has a large rotation std dev — but not infinite. | Heading correction is available when geometry supports it. |
| Vision health: a camera that emits zero measurements for `N` seconds raises an `Alert`. | Silent dead cameras are a common failure and must be visible. |
| `VisionIONoop` exists. | A vision-less robot is expressible without nulls. |
| `FieldConstants` lookups are checked: `requireTagPose(int id)` throws with a clear message at class-init. A unit test asserts every referenced tag ID exists in the WPILib layout for the season. | Turns a match-day NPE into a build failure. |
| `AllianceFlipUtil` is the **only** flip implementation. Hand-rolled flips are deleted. | One implementation of the flip math. |

### Vision acceptance policy

A pose that reaches the estimator is a claim the drivetrain must be able to trust. Rejection is a
declared policy in `Vision`, tested without hardware, not an incidental `if` in a camera adapter.

```java
public record VisionMeasurement(
    double timestampSeconds, Pose2d estimatedPose, Matrix<N3, N1> standardDeviation) {}
```

| Rule | Contract |
| --- | --- |
| Camera capability is explicit on `VisionIO`. | `VisionIO` exposes what the adapter can do (`hasIMU()`, `setThrottle(...)`, IMU-assist configuration) and the manager never casts to a vendor class to find out. A 3G-class camera and an IMU-equipped 4-class camera are two `VisionIO` implementations with the same interface. |
| Pose-estimate flavour is fixed. | MegaTag2 (or the season's equivalent robot-heading-seeded estimate) is required; a single-tag/unseeded estimate is rejected, not blended. Robot orientation is written to the camera every cycle (`_NoFlush` during the tick, flushed in `afterScheduler()`, §8). |
| Rejection rules, each with a named threshold in the season record | No pose estimate; zero visible tags; zero targets; robot angular rate above the configured ceiling; pose heading disagreeing with the gyro/IMU heading beyond the configured angle; pose outside the field bounds. A rejected measurement is counted and logged, never silently dropped. |
| Std-dev source | Translation std dev comes from a distance→std-dev table (interpolated); rotation std dev from the heading table (§ above). Both tables are robot/season data, never constants inlined at the call site. |
| Multi-camera | `Vision` owns a list of `VisionIO` keyed by `getName()`, one measurement stream per camera, and one fused hand-off to the drivetrain. `Vision` logs per-camera detection counts, rejection counts and rejection rate. |
| Throttling | Frame skipping while disabled and enabled is a camera-adapter concern driven by configured skip counts; it never changes the acceptance policy. |
| Vendor helpers | A vendor helper (for example `LimelightHelpers`) is confined to the camera adapter; no shared code, coordinator or test imports it. |
| Simulated camera | The PhotonVision sim adapter takes the **simulated** drivetrain pose as its truth and uses the same acceptance policy; its camera pose/calibration are config data, and any `TODO`/placeholder camera name fails loud at init. |
| Evidence | Pure tests for every rejection rule and for the std-dev tables; a vision test asserts an out-of-bounds or stale pose never reaches `addVisionMeasurement`. |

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
| Mechanism physics | `MotorIOTalonFXSim` swaps the plant for a `SingleJointedArmSim` / `ElevatorSim` / `DCMotorSim` selected by the `MechanismConfig`, keeping the real TalonFX code and its onboard closed loop. It advances the model inside `updateInputs` in sub-steps from the injected per-cycle `RobotClock` dt and writes rotor position/velocity to the `TalonFXSimState`; there is no background thread (`Notifier`) — one deterministic step per cycle. `REPLAY` and absent hardware use `MotorIONoop`; replay constructs no hardware. |
| One flip implementation | `AllianceFlipUtil` stays the only flip math. `FieldMirroringUtils`, if used at the arena boundary, converts an already-flipped pose; it is never a second flip implementation in shared code. |
| Reset | The simulation initializes the field with `SimulatedArena.getInstance().resetFieldForAuto()` once at auto reset/auto init; it is a sim-only call. |
| Observability | Game-piece poses are logged through AdvantageKit: `getGamePiecesArrayByType(type)` → `Logger.recordOutput(...)`, and projectile trajectory callbacks go to the same simulator log prefix. Use AdvantageScope to view the field; no parallel hand-written simulator telemetry. |

---

## 12. Layer 7: Autonomous

**What's new:** BLine becomes the only path library, path names come from manifests, the chooser
filters by alliance and pose-derived zone, broken autos are excluded, and variants are generated.

BLine (`vendordeps/BLine-Lib.json`) is the only autonomous path system; PathPlanner is removed. Path
geometry is authored as BLine deploy assets (`src/main/deploy/autos/paths/*.json`) and loaded by
name; `BLineAutos` composes the routine commands and `AutoChooser` publishes them. No
`com.pathplanner..` import, vendordep, or `AutoBuilder` exists in the repo.

### Rules

| Rule | Contract |
| --- | --- |
| Path names come from a manifest, not string concatenation. | `PathManifest.get("Red Right 2.2")` returns a fresh BLine `Path` (loaded from `deploy/autos/paths/`) or throws at init. |
| A broken auto is **excluded** from the chooser with an `Alert`. | Never offer `"!!!NO PATH!!!"` as a chooser entry. |
| `shootAtHub()` is called **once** per builder. | Do not double the shoot time. |
| `AutoChooser` mutates its options in place and preserves selection by name across rebuilds. | Driver selection survives alliance/zone changes. |
| `AutoChooser` filters options by **alliance** and by **starting zone** (`AutoZone`: `LEFT_TRENCH`, `LEFT_BUMP`, `HUB`, `RIGHT_BUMP`, `RIGHT_TRENCH`), derived from the starting pose against `FieldConstants` (Y mirrored for Red) — never from a name string. | The driver sees only the autos that can legally run from where they are lined up. |
| `autoStartingPoses` is derived only from `NamedAutoWithPose.startingPose`. | There is one copy of the starting poses. |
| `hasAutoRun` is set **and reset** — reset in `disabledInit()` or removed entirely. | State must not stay stuck after the first auto. |
| BLine is the only path library. | No PathPlanner import, vendordep, or auto builder anywhere; `PathProvider`, `AutoBuilder`, and the PathPlanner flip/mirror/audit scripts are deleted in the same change. No dual-stack period. |
| Variants are generated, not hand-authored. | `MASTER Red Right <name>` is the only hand-edited routine; `scripts/generate_bline_variants.py` produces `MIRRORED`, `FLIPPED`, `FLIPPED MIRRORED` for both path JSON and routine name, swapping `Red↔Blue` / `Left↔Right`. Generated files are never hand-edited. |
| Path-generation math is unit-tested in Python. | `scripts/tests/` covers the variant math (mirror/flip identity, rotation wrap, tag rename); the Python suite is a CI gate (§13.5). |
| `BLinePaths` contains only what is used and takes field dimensions from `FieldConstants`. | No unused or hard-coded geometry. |

---

## 13. Layer 8: Verification

**What's new:** six verification gates become mandatory: framework tests, golden traces, enum-keyed
generated SystemCheck baselines, named-command finiteness, a failing headless sim-auto gate, and
architecture tests plus a coverage ratchet.

Six gates, all enforced.

### 13.1 State machine framework tests

`StateMachineTest` covers:

- guard blocks a transition;
- timeout fires and logs;
- `setWanted` during `onEnter`;
- entry/exit ordering;
- unreachable state rejected by the builder;
- `settled()`;
- transition event drain.

The framework gets the best tests in the repo.

### 13.2 State machine golden tests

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

### 13.3 SystemCheck gates

SystemCheck is an enforced pass/fail check, not just a telemetry log.

**Run model.** A run takes a mode and executes each step in order:

| Piece | Contract |
| --- | --- |
| Mode | `CAPTURE` actuates and records but never evaluates; `CHECK` actuates, samples and evaluates. One `SystemCheckMode` enum, no third mode. |
| Step | A step = one actuation command + `settleSeconds` + `sampleSeconds` sampling window + the metrics to read + a real `connected` supplier. Steps are built in `SystemCheckFactory`; the runner takes its subsystems as requirements and holds them for the whole run. |
| Metrics | Each metric has a name, a unit (`deg`, `m`, `RPM`, `A`), an `Aggregation` (`MEAN`/`MAX`/`MIN`/`FINAL`) and a `DoubleSupplier`. Metric names carry the unit as a suffix (`VelocityRpm`, `PositionDegrees`, `StatorCurrentAmps`) so a baseline table is self-describing and the baseline tool can pick a unit-aware margin floor. |
| Result precedence | `ERROR > FAIL > SKIPPED > PASS`. Non-finite measurement ⇒ `ERROR`; no baseline ⇒ `SKIPPED` (never `PASS`); outside the inclusive band ⇒ `FAIL` with a formatted reason. |
| Accumulation | Samples are accumulated into preallocated arrays (`StepAccumulator`), no per-cycle allocation; any `NaN` sample invalidates that metric. |
| Alerts and logs | One `Alert` per step in `CHECK`; keys under `SystemCheck/…` (`Mode`, `RobotType`, `RunId`, `Overall/*`, `Steps/<Step>/Result`, `/Reason`, `/Metrics/<Metric>/Value` + expected band on CHECK). |
| First step | The first step is a step, same as any other, not a special case, and the last behaviour is the same `stopAll()` as `onDisable`. |

**Baselines (the pipeline).** Baselines are **not** hand-written and **not** read at runtime. They are a
generated table produced offline from known-good `CAPTURE` logs:

| Requirement | Contract |
| --- | --- |
| Baseline keys are enums. | `StepId` + `MetricId` (nested per area), never raw strings. The generator emits **enum-keyed** tables, not string maps. |
| Key-set equality is tested. | `SystemCheckFactory`'s key set equals the generated table's key set, per robot. |
| The table is generated. | `scripts/build_system_check_baselines.py` parses AdvantageKit `.wpilog` capture logs, takes the last completed `CAPTURE` run per log, and derives a band per metric (`min runs` per metric, a margin fraction of the observed range, percentile bounds at higher sample counts, outlier trimming, and unit-aware absolute margin floors). It renders `SystemCheckBaselines.java` plus a Markdown report. A generated file is excluded from formatting, not hand-edited. |
| Log retrieval is scripted. | Fetching logs from the roboRIO/USB is a script (non-interactive, resumable), documented in the baseline doc; the generator and the fetch script are tested (`scripts/tests/`). |
| Unevaluated metrics raise an alert. | A `CHECK` run with metrics lacking a baseline raises a Driver Station `Alert`: `"SystemCheck: N metrics unevaluated"`. A SKIPPED-sole run is reported as unevaluated, not as a pass. |
| Connectivity checks are real. | `connectivityUnavailable` is a real per-mechanism supplier, not a constant `true`; a mechanism whose IO cannot report connectivity exposes **nothing** and the step is `SKIPPED` with `Disconnected` reduced to `FAIL` where possible. |
| Capture workflow is documented. | Document end-to-end in `docs/system-check-baselines.md` and run at least once per robot before the first event. The doc also states the current state of the generated table. |
| Baselines have a deadline. | If no baselines exist by the cutoff, gate the framework behind a feature flag and document it. |

### 13.4 Named-command finiteness

Every named command (a BLine path event trigger) is scheduled in simulation and asserted to terminate
(§10).

### 13.5 CI gates

| Gate | Requirement |
| --- | --- |
| Build | `./gradlew build` |
| Test | `./gradlew test` |
| Format | `./gradlew spotlessCheck` |
| Sim test | Runs `SimConfig` on the maple-sim arena with a **named non-empty auto**; asserts pose progressed ≥ 1 m and no exceptions; **fails the Gradle task** (throw, don't just log). Runs headless in CI (xvfb or an offscreen/headless JUnit sim test), never requires a GUI. |
| Named commands | §13.4 manifest test |
| Architecture | §13.6 tests |
| Python tooling | `python -m unittest discover` over `scripts/tests/`, same CI as the Java gates. |
| Docs kit | `./scripts/check_agents_docs.sh` — budgets, citations, links and card coverage. |
| Coverage | Ratchet on `framework/` and `coordination/` only (≥ 70% line), not repo-wide. JaCoCo must have a `jacocoTestCoverageVerification` rule; a report with no threshold is not a gate. |

Advisory checks that run but do not block merging: SpotBugs, OpenRewrite static analysis, and the AI
PR review. A pre-commit hook runs formatting. Version metadata (`BuildConstants`) is generated at
build time and never hand-edited.

### 13.6 Architecture tests

Plain JUnit tests read `.java` sources or bytecode and assert the constitution:

| Assertion |
| --- |
| No class outside `frc.robot.config` calls `Constants.getRobotType()` |
| `subsystems..` does not import `frc.robot.generated..` |
| Nothing imports `WoodBotDrivetrain`, `CompBotDrivetrain`, or `PracticeBotDrivetrain` except `config/` |
| `SuperStructure` does not import any `subsystems.*.Xxx` concrete class — only IO/context types |
| No `switch` on a state enum outside `framework/` (including `case` within `*FSM` files) |
| Every `XxxIO` has a `*IONoop` class and a `*IOSim`; `MotorIO` has `MotorIONoop` and every vendor `MotorIO` adapter (`MotorIOTalonFX`) has a simulation counterpart (`MotorIOTalonFXSim`) |
| No `Logger.recordOutput("` with an inline literal outside the owning class; keys derive from `logKey` |
| Every `Tickable` appears in `TickOrder.ORDER`; every mechanism is registered in `ControlBus` |
| No `default` implementation of `updateInputs` in any `XxxIO` or `MotorIO` |
| `frc.robot.lib..` imports no robot package except `frc.robot.framework..`; no vendor type appears outside the adapter classes; no `DriverStation` or `getRobotType()` appears in `frc.robot.lib..`; no `com.pathplanner..` import appears in `frc.robot.lib..` |
| No `Notifier` or thread creation in any `*IOSim` / `MotorIOTalonFXSim` |
| Every `MechanismConfig` is validated at startup: required fields set, numeric values finite, CAN IDs registered through `CanMap` |
| Maple-sim (`org.ironmaple..`) is imported only by `*IOSim`, `config/SimConfig`, and simulation tests |
| `SimulatedArena.getInstance().simulationPeriodic()` appears only in `Robot.simulationPeriodic()` (or `LoggedRobot.simulationPeriodic()`), never in `robotPeriodic()`/`periodic()` |
| No source imports `com.pathplanner..`; autos use BLine only |
| No `getRobotType()` switched limit getters survive (`getMaxSpeed()`, `getMaxAngularVelocity()`); limits come from `RobotConfig.data()` |
| `Robot.robotPeriodic()` calls exactly `beforeScheduler()`, `CommandScheduler.run()`, `afterScheduler()` in that order |
| Every `StateSpec` in `*FSM`/mechanism sources declares exactly one of `timeout(...)` or `hold()` |
| Every live tunable is bounded and keyed under `/Tuning/<Mechanism>/...`; no `setGains` / configurator write appears in `periodic()` or a tick |
| Every `XxxIO` interface has at most one constraint: no vendor type appears in the interface signature (vendor types are from the adapter only) |

---

## 14. Layer 9: Observability

**What's new:** transition events are logged on change, `logKey` is the single prefix, log roots are
documented, per-layer loop timing is recorded, silent failures raise alerts, and tuning keys are
bounded and replayable.

| Requirement | Contract |
| --- | --- |
| Transition events | Logged on change, not every cycle: `Superstructure/Transitions` → `{from, to, wanted, reason, at}`. Replay debugging reads the event list. |
| Single log prefix | `logKey` is the single prefix. `Logger.processInputs(mech.logKey(), inputs)`; keys derive from `logKey`, never hand-typed. The mechanism base carries it. |
| Key hierarchy is documented | One `docs/LoggingOrganization.md` owns the key hierarchy (`Robot/`, `Swerve/`, `Vision/`, `Superstructure/StateMachines/*`, `Subsystems/*`, `Utils/*`, `Commands/*`, `SystemCheck/*`, `Autos/*`) and is updated in the same change that adds a root. Units live in the key name. |
| Command lifecycle | A command decorated by `CommandLogger` logs `Commands/<name>/Running` false on declare, true on start, false on end. Not every command is wrapped — the ones an auto or an operator sequence relies on. |
| Detection quality | Vision logs per-camera detection count, rejected-measurement count and rejection rate; shot math logs its cached output, virtual target, distance, lookahead pose, heading error and validity under `ShotCalculator/<name>/…`. |
| Alerts for silent failures | Unknown robot serial; unevaluated SystemCheck metrics; vision camera dead > `N` seconds; loop overrun cumulative count (threshold configured, not defaulted); CAN bus utilization / brownout. |
| Per-layer loop timing | Drivetrain / vision / coordination / mechanisms, each in milliseconds, recorded in `afterScheduler()` under `Robot/LoopTiming/*`; loop-overrun count is the sum of cycles over threshold. |
| Log receivers | The `LoggedRobot` runs with the standard AdvantageKit sink order: a `.wpilog` writer to a writable USB stick if present, otherwise the on-robot log directory; the NetworkTables sink; power-distribution logging; and under replay a log reader with a `_sim` output. The power distribution adds real current/brownout data, and an alert fires on a configured brownout threshold. |
| Deferred NT writes | Camera orientation and similar per-cycle writes use the non-flushing form during the tick and are flushed in `afterScheduler()` (§8). |
| Tuning keys | Live-tunable values are bounded `LoggedNetworkNumber` values under `/Tuning/<Mechanism>/<Knob>`, gated by `Feature.TUNING`, and are therefore recorded and replayable. Gains and soft-limit writes are applied from a tuning command or `afterScheduler()`, never `periodic()`/tick; settled values move into the robot's `MechanismConfig`. |
| Injected clock and game phase | `GamePhase` and the clock come from an injected `RobotClock` (with `dtSeconds()` for sim sub-stepping), not `DriverStation.getMatchTime()` read in five places. |
| Auto state logged | `hasAutoRun` and its consequences are logged. |

AdvantageKit logging in `Robot.java`, `Logger.recordOutput`, `Logger.processInputs`, and the replay
workflow stay in place. Any doc that defines a log or workflow contract is owned by this repo and kept
in sync by the change that alters it.

---

## 15. Geometry: one source of truth

**What's new:** field and game geometry, zone predicates, flips, tag poses and the shift schedule
each have one declared home and checks; `FieldConstants` owns season geometry and `PositionUtils`
owns zone predicates.

| Fact | Requirement |
| --- | --- |
| Field dimensions | Derived from the AprilTag layout where possible. Hand-typed values carry a comment and a unit test asserting they are consistent with the layout's geometry. |
| Field elements | `FieldConstants` owns the season's element geometry (hub, bump, trench, tower, passing points) with a comment/unit test per hand-typed value; consumers never re-type a dimension. |
| Zones | Zone predicates (`isInAllianceZone`, `isInOppAllianceZone`, `isInPassingZone`, `isInDuckZone`) live only in `PositionUtils`, derived from `FieldConstants` geometry and unit-tested on both alliances. No zone test is written inline in a coordinator, command or shot calculator. |
| Hub centre | One `hubCenter(Alliance)` — no duplicated `blueHubCenter` / `redHubCenter` expressions. |
| Robot-to-shooter geometry | One `robotToShooter` `Transform2d` per robot, in that robot's `ShootingData`, used by both shot calculators. |
| Flipping | `AllianceFlipUtil` only; delete hand-rolled copies. |
| Tag poses | `requireTagPose(id)` + a test that every referenced ID exists in the season layout. |
| Field length in `BLinePaths` | From `FieldConstants`, never hard-coded. |
| Shift/hub logic | One `GameState`; the dashboard reads it and the shooter gates on it, so they cannot disagree. |
| Alliance reads | Cached per cycle in `GameState`, not `DriverStation.getAlliance()` called twice in `shouldFlip()`. |
| Shift schedule constants | One schedule table in `RobotUtils`, consumed by `GameState`; grace windows and phase boundaries come from the same table. |

---

## 16. Folder layout

**What's new:** `framework/`, `config/`, `drivetrain/` and `commands/` are explicit packages;
scripts, generated baselines and operated docs have named homes.

```text
src/main/java/frc/robot/
├── Robot.java                       # assembly entry point
├── RobotContainer.java              # ≤150 lines: assembly + bindings only
├── config/                          # NEW — one file per robot
│   ├── RobotConfig.java
│   ├── RobotConfigs.java            # serial → config, fail-loud
│   ├── RobotData.java               # data records: DrivetrainData, ShootingData, Mechanisms (§5)
│   ├── CompBotConfig.java           # one file per robot; each holds that robot's data records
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
├── subsystems/                      # mechanism implementations; IO pattern for sensors/vision
│   ├── Intake/{IntakePivot,IntakeRoller}/…   # thin Mechanism<Goal> classes
│   ├── Shooter/{Flywheel,Hood,FlywheelKicker}/…
│   ├── Indexer/…
│   ├── HopperRoller/…
│   ├── HopperSensor/…  (+ XxxIO / Noop / Sim)
│   └── Vision/…  (+ VisionIONoop)
├── lib/                             # vendored mechanism library
│   ├── mechanism/
│   │   ├── Mechanism.java           # base: logKey, tick, tunables, alerts, standard commands
│   │   ├── MechanismConfig.java     # per-robot config record + builder + validation
│   │   ├── MotorIO.java             # @AutoLog inputs + abstract updateInputs + outputs
│   │   ├── MotorIONoop.java         # absent hardware and replay
│   │   ├── MotorIOTalonFX.java      # hardware adapter (units, gains, followers)
│   │   ├── MotorIOTalonFXSim.java   # sim bridge over WPILib plants, stepped per cycle
│   │   ├── RollerMechanism.java
│   │   ├── FlywheelMechanism.java
│   │   └── PositionMechanism.java
│   └── util/
│       └── LoggedTunableNumber.java # bounded, replayable /Tuning number
├── coordination/                    # coordinator state machines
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
├── test/                            # automated test robot (simulation-only, not a second robot)
└── utils/
    ├── AllianceFlipUtil.java        # the only flip implementation
    ├── FieldConstants.java          # checked lookups + season element geometry (§15)
    ├── PositionUtils.java           # the only zone predicates (§15)
    └── RobotUtils.java              # shift schedule table, hub math helpers

src/test/java/frc/
├── framework/StateMachineTest.java
├── framework/TickOrderTest.java
├── coordination/*FSMGoldenTest.java
├── scenarios/*.txt                  # golden traces
├── architecture/*Test.java
├── SystemCheckKeySetTest.java
├── NamedCommandFinitenessTest.java
├── MechanismSimTest.java
└── (existing tests)
```

`vendordeps/maple-sim.json` is installed through the WPILib vendordep mechanism. Maple-sim is a
simulation-only dependency; its imports are confined per §11 and the arena ticks only from
`Robot.simulationPeriodic()`. `vendordeps/BLine-Lib.json` is the only path library; there is no
PathPlanner vendordep. The robot's scripts (`scripts/generate_bline_variants.py`, the baseline
generator, the log fetch script) keep their unit tests in `scripts/tests/`. Operated docs that hold a
contract (`docs/LoggingOrganization.md`, `docs/system-check-baselines.md`) are owned by this repo and
updated with the code that changes them; superseded docs are annotated, not silently left to drift.

---

## 17. Conventions

**What's new:** the additions tighten state-machine representation, motion-state termination,
ordering, IO contracts, the library boundary, data selection, logging and dead-code sweeps.

The existing naming conventions apply, with these additions and changes:

| Topic | Rule |
| --- | --- |
| State machines | A state machine is a `StateMachine<S>` value, not inheritance. No `switch` on a state enum outside `framework/`. |
| Motion states | Every state that commands motion **must** declare a `timeout(...)`, or `hold()` when it is an intentional indefinite hold (setpoint hold, steady duty). The builder requires exactly one of the two; no state builds without one. |
| Ordering | Only `TickOrder.ORDER` may express it; the scheduler frame is `beforeScheduler()` → `CommandScheduler.run()` → `afterScheduler()` (§8). |
| Robot data | Concrete numbers live in robot data records (§5), never as literals in a coordinator or a mechanism class; live tuning is `/Tuning/<Mechanism>/<Knob>`, bounded, gated by `Feature.TUNING`, and replayable. |
| Motor mechanisms | Single-actuator mechanisms use `MechanismConfig` + `MotorIO` + one of `RollerMechanism` / `FlywheelMechanism` / `PositionMechanism`; all numbers (including goal values and their tuning ranges) are in the config's mechanism units and only the IO adapter converts. A `Goal` enum declares a rest goal and which goals are steady; `setGoal` / `stop` are `wanted` states on the mechanism's `StateMachine`. |
| Library boundary | `frc.robot.lib.mechanism` imports only `frc.robot.framework..` from robot code; its hardware/sim/noop adapters own vendor types; it never imports `config`, `Constants`, `com.pathplanner..`, or reads `DriverStation`. |
| Robot differences | `Feature` flags and `RobotConfig`, never `getRobotType()`. A control-strategy difference is data, never a branch inside a mechanism or FSM. |
| `isNoop()` | Not on any IO interface. Config decides whether a mechanism exists. |
| IO contracts | `updateInputs` is abstract on `MotorIO` and every `XxxIO`. Implementations may not contain logic. One shared `MotorIO` for single-actuator mechanisms; one `XxxIO` per sensor/vision mechanism; a strategy variant is a second implementation selected by data. |
| Subsystem `periodic()` | Input refresh and logging only. No state resolution, no output writes. |
| Commands | Business logic lives in `commands/XxxCommands`. A binding may not contain an `if`. Named-command registration goes through `NamedCommandManifest`; a library or subsystem never registers named commands itself. |
| Logging keys | Derived from `logKey`; transitions logged as events; the key hierarchy is documented once in `docs/LoggingOrganization.md`. |
| Simulation | Maple-sim lives only in `*IOSim`, `config/SimConfig`, and tests; the arena ticks only from `Robot.simulationPeriodic()`; mechanism physics steps once per cycle from the injected clock with no background thread; `AllianceFlipUtil` remains the only flip. |
| Paths and baselines | Looked up through a manifest/enum, never concatenated strings. Baselines are generated from capture logs by the script, never hand-edited. |
| Startup | Unknown serial, duplicate CAN ID, missing path, missing baseline, missing required `MechanismConfig` field, or a placeholder camera/calibration value: throw or `Alert`. Never silently default. |
| Dead code | Deleting is part of the PR. `TunerConstants.java`, unused Noops, unused IO impls, unselected control-strategy variants, `PathProvider`, `PathPlanner` scripts, and `REPLAY` are the opening sweep. |
| `Constants.java` | Infrastructure only (CAN buses, log directories, PDH id). No logic, no per-robot numbers, no robot-type switch. `AUTO_WINNER` mutable static is removed. |

---

## 18. Non-goals

**What's new:** the non-goals state explicitly what V2 does not attempt, bounding the change to the
framework, data and verification gaps.

| Not doing | Why |
| --- | --- |
| Behavior trees / ECS / pub-sub messaging | A 12-state FSM table is the right size for eight mechanisms. Abstraction for its own sake is the failure mode being fixed. |
| Replacing AdvantageKit, BLine, or CTRE swerve generation | The architecture depends on these. Keep them. |
| Full IO-ification of the drivetrain | A thin `DrivetrainIO` contract gets the testability win at a fraction of the risk. |
| A code generator for state machines | A hand-written `List.of(StateSpec.of(…))` is readable and greppable. |
| Adding a second path library | BLine is the only auto path system; PathPlanner is removed. |
| Rewriting tests to a new framework | Existing `SystemCheckTest`, `AutoChooserTest`, `PositionUtilsTest`, `TestWhenCanShootInHubLogic`, `TestShotCalculator`, `TestVision`, `TestShooterStateMachine`, `TestIndexer`, and `TestTargetSelectionStateMachine` are the model. Keep and expand them. |
| Re-architecting the shot math or the vision estimator | `ShotCalculator` and the drivetrain-owned estimator keep their algorithms; V2 writes down their contracts (§9, §11) and gives them data and caches, it does not replace the math. |
| A new `SuperStructure` abstraction layer | It stays a class with a `StateMachine`. The change is that it stops being a god object. |

---

## 19. Definition of done

**What's new:** completion is an evidenced checklist tied to the architecture tests, golden
scenarios, generated baselines and CI gates.

- [ ] Every single-actuator mechanism uses `MechanismConfig` + `MotorIO` + one of `RollerMechanism`
      / `FlywheelMechanism` / `PositionMechanism`; its per-robot numbers live in that robot's
      `RobotData.mechanisms()`; no `subsystems/**/XxxConfigs.java` class or robot-type switch exists.
- [ ] `MotorIO.updateInputs` is abstract; `MotorIONoop` exists; `REPLAY` and absent hardware use
      `MotorIONoop`; no `Notifier` or background thread exists in any sim IO.
- [ ] Every mechanism goal is a `StateSpec` with exactly one of `timeout(...)` / `hold()`; `HOMING`
      and `HOLD` are `StateSpec`s; `goToAndWait` and `home` terminate via the configured move timeout;
      every mechanism has a declared rest goal and no nullable goal.
- [ ] Every mechanism is registered in `ControlBus` and `TickOrder.ORDER`; its `tick` honors
      `INDEPENDENT`; named commands are registered in `commands/XxxCommands` through
      `NamedCommandManifest`.
- [ ] `frc.robot.lib.mechanism` imports no robot package except `frc.robot.framework..`, owns no PathPlanner import, and reads no
      `DriverStation`; live tunables are bounded, keyed `/Tuning/<Mechanism>/...`, gated by
      `Feature.TUNING`, and settled values live in the robot's `MechanismConfig`.
- [ ] `StateMachine<S>` + `StateSpec<S>` exist in `framework/` and are the only implementation of a
      state machine in the repo.
- [ ] No mechanism hand-rolls wanted/current/previous; no `switch` on a state enum outside
      `framework/`.
- [ ] Every motion-commanding state declares a timeout **or** `hold()`; the builder enforces exactly one.
- [ ] `TickOrder.ORDER` is the only expression of execution order; a test asserts it; `Robot.robotPeriodic()` is `beforeScheduler()` → scheduler → `afterScheduler()` and per-cycle caches are invalidated once at the top of `beforeScheduler()`.
- [ ] A mechanism's `periodic()` does input refresh and logging only.
- [ ] `SuperStructure` ≤ 150 lines and contains no `switch`.
- [ ] No `getRobotType()` outside `config/`; no `WoodBotDrivetrain` import outside `config/`;
      `TunerConstants.java` is deleted.
- [ ] Every config constructs every mechanism; `isNoop()` is not on any IO interface; `updateInputs`
      is abstract on all of them.
- [ ] `CanMap.validate()` runs at startup and unknown serial throws; `getRobotType()`-switched getters (`getMaxSpeed()`) are gone and limits come from `RobotConfig.data()`; per-robot shot tables and transforms are that robot's `ShootingData` (no literals in the coordinator).
- [ ] One shift/hub implementation and it is a **lookahead** one (`hubActiveAtShotLanding`), with grace windows, auto-winner alternation, dashboard countdown and fail-safe defaults; `DISTURBED` does not feed; the pre-shot behavior is a StateSpec grant.
- [ ] `ShotCalculator` has one instance per target family, a bounded shoot-on-the-move fixed point, clamped distance bands, `isValid`, and a per-cycle cache cleared in `beforeScheduler()`; unit tests cover static shot, moving convergence, clamping and cache invalidation.
- [ ] Vision acceptance policy is a tested, declared policy (MegaTag2 flavour, named thresholds, rejection counters logged); camera capabilities are on `VisionIO`, not casts; vendor helpers are confined to the camera adapter; placeholder sim camera config fails loud.
- [ ] `RobotContainer` ≤ 150 lines; command logic lives in `commands/`; one stop path.
- [ ] Named commands are registered through a manifest and a test proves they terminate.
- [ ] BLine is the only path library (no PathPlanner import or vendordep); path names come from a
      manifest; broken autos are excluded; no `"!!!NO PATH!!!"` path is reachable.
- [ ] SystemCheck keys are enums; a test asserts the factory's key set equals the generated table; unevaluated metrics raise an alert; the baseline table is generated from CAPTURE logs by the script (never hand-edited), the generator emits enum keys, and `docs/system-check-baselines.md` states the table's current state.
- [ ] `AllianceFlipUtil` is the only flip; `FieldConstants` lookups are checked and own the season element geometry; zone predicates live only in `PositionUtils`.
- [ ] Mechanism capability contracts from §6 (jam with bounded retries, stall backoff, homing,
      debounce/hysteresis, disconnect fail-safe, soft-limit smoothing) are each declared in a
      StateSpec and tested at the right layer.
- [ ] Any control-strategy variant (e.g. bang-bang flywheel) is selected by data, the FSM learns the strategy fact from the injected record, and unselected variants are deleted.
- [ ] CI runs build, test, format, a **non-empty** sim auto that fails hard and runs headless, the named-command test, the architecture tests, the Python tooling suite, the docs-kit check, and a real coverage ratchet (`jacocoTestCoverageVerification`).
- [ ] Maple-sim is installed as a vendordep; `SimConfig` owns `DriveTrainSimulationConfig`,
      `DrivetrainIOSim` registers one simulated drivetrain with `SimulatedArena`, and hardware
      IO/shared code import no maple-sim.
- [ ] `SimulatedArena.getInstance().simulationPeriodic()` runs once per cycle from
      `Robot.simulationPeriodic()` only; timings are not overridden under AdvantageKit.
- [ ] Intake/game-piece/projectile simulation lives in the owning `*IOSim`, game pieces are logged
      through AdvantageKit, and the CI sim auto fails hard below 1 m.
- [ ] Every superseded doc section is annotated with a pointer to this file; `docs/LoggingOrganization.md` lists every log root and is updated by the change that adds one.
- [ ] No placeholder calibration, dead code, or unselected IO implementation is left behind; every live tunable either has a range and a replay-visible key or has been folded into the robot's data record.

---

## 20. Open questions

**What's new:** remaining decisions that affect the config shape are listed with proposals; answered
items stay recorded with their resolution.

Answer before the config shape is finalized; they change that shape.

1. **Do we keep `Constants.getRobotType()` at all?** Proposal: keep it as the implementation detail
   inside `config/` (it reads the serial). Every branch outside `config/` uses `Feature`. Is a robot
   ever different in a way a `Feature` cannot express?
2. **Is `Feature` the right granularity?** Candidates: `KICKER`, `DUAL_VISION`, `CLIMBER`, `TURRET`.
   Too coarse and we are back to type checks; too fine and the set becomes the robot.
3. **Vision heading correction.** Is the `999999.0` rotation std dev a deliberate modeling choice
   (believed yaw is unreliable) or a leftover? This determines whether the rotation std dev work is a
   fix or a non-issue. **Answered (2026 reference code):** deliberate — heading comes from the Pigeon 2
   / camera IMU and vision's rotation term is effectively disabled. V2 still requires a real rotation
   table (§11) so heading correction is *available*; the current behaviour is the zero-weight end of
   that table, not a special case.
4. **SystemCheck baselines.** Are we committing to capturing logs for all three robots before the
   first event, or gating the framework behind a flag this season? The answer changes verification
   scope materially.
5. **Where does the `controlState` vocabulary go?** `ControlState.SUPERSTRUCTURE` / `INDEPENDENT` is
   keep the same values. Do we want a third value (for example, `DISABLED_HOLD`), or is `INDEPENDENT` +
   a hold command enough? **Answered (2026 reference code):** two values are enough; a third is not
   needed. A dangling JavaDoc reference to a non-existent `ControlState#COMMAND` is removed, not
   turned into a value.
6. **Who owns `TickOrder`?** Proposal: `RobotContainer`, because it assembles. Alternative: the
   `config/*Config` so each robot can express a different pipeline. Proposal is simpler; confirm.
7. **Maple-sim scope per robot.** Do all three robots get full intake/projectile game-piece
   simulation, or only the competition robot? Proposal: every config gets the drivetrain arena;
   game-piece mechanisms are simulated wherever the mechanism exists (absent hardware uses `MotorIONoop` / `XxxIONoop`).
8. **Where do per-robot numbers live?** Proposal: robot data records returned by `RobotConfig.data()`
   (§5), with shot tables as `ShootingData`. Is there a second data record family (for example a
   mechanism-tuning record per mechanism) or is one `ShootingData` + `DrivetrainData` enough for the
   season?
9. **Which mechanism capability contracts apply?** §6 names jam/stall/debounce/fail-safe/soft-limit as
   the contract set. Confirm each against the 2027 mechanisms so no mechanism ships a safety behavior
   that is neither declared nor tested.
10. **How is the vendored mechanism library synced?** Proposal: `frc.robot.lib.mechanism` and
    `frc.robot.lib.util.LoggedTunableNumber` are vendored from the template repository with the upstream
    commit recorded in a repo note, and any local hardening lives in that copy with a test; upstream
    changes are pulled deliberately, never silently. Confirm the sync rule.
