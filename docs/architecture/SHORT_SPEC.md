# Architecture V2 — Short Specification

**Status:** target architecture for the 2027 season
**Reference implementation:** 2026 season ("REBUILT")
**Companion:** `LONG_SPEC.md` is the complete normative specification: every rule, invariant and edge
case lives there. This document is a shorter, higher-level guide to the same architecture. It
describes the layers, the data flow, and the properties each part of the system should have, and
links to the matching `LONG_SPEC.md` sections for exact requirements. Where the two differ,
`LONG_SPEC.md` is authoritative.

---

## Table of Contents

1. [Architecture at a glance](#1-architecture-at-a-glance)
2. [The design principles](#2-the-design-principles)
3. [Baseline and what is new](#3-baseline-and-what-is-new)
4. [Layer 0 — Robot configuration is data](#4-layer-0-robot-configuration-is-data)
5. [Layer 1 — IO and the mechanism library](#5-layer-1-io-and-the-mechanism-library)
6. [Layer 2 — State machines](#6-layer-2-state-machines)
7. [Layer 3 — Tick orchestration](#7-layer-3-tick-orchestration)
8. [Layer 4 — Coordination](#8-layer-4-coordination)
9. [Layer 5 — Commands and bindings](#9-layer-5-commands-and-bindings)
10. [Layer 6 — Drivetrain, vision and simulation](#10-layer-6-drivetrain-vision-and-simulation)
11. [Layer 7 — Autonomous](#11-layer-7-autonomous)
12. [Layer 8 — Verification](#12-layer-8-verification)
13. [Layer 9 — Observability](#13-layer-9-observability)
14. [Geometry and data ownership](#14-geometry-and-data-ownership)
15. [Folder layout](#15-folder-layout)
16. [Definition of done in brief](#16-definition-of-done-in-brief)
17. [Where to find the exact rules](#17-where-to-find-the-exact-rules)

---

## 1. Architecture at a glance

The robot is built from a small number of clear responsibilities. Configuration says what exists
and what numbers this robot uses. IO adapters say what the hardware is doing and accept commands.
State machines decide what each subsystem should do next. The coordinator decides what the whole
robot should do. Commands and bindings are the thin interface between drivers/autos and those
wanted states. A single declared tick order runs the whole loop.

```text
                    ┌────────────────────────────────────────────────────────┐
                    │ Robot / RobotContainer                                 │
                    │ assemble the graph, bind buttons, run the frame        │
                    └───────────────────────────┬────────────────────────────┘
                                                │ built from
                    ┌───────────────────────────▼────────────────────────────┐
                    │ config/                                                │
                    │ RobotConfigs → RobotConfig → RobotData + IO choices    │
                    │ one config file per robot, validated at startup        │
                    └───────────────────────────┬────────────────────────────┘
                                                │ produces
                    ┌───────────────────────────▼────────────────────────────┐
                    │ coordination/                                          │
                    │ SuperStructure + *FSM + GameState + ShotCalculator     │
                    │ decides wanted states, grants and shot setpoints       │
                    └───────────────────────────┬────────────────────────────┘
                                                │ grants / setpoint sources
                    ┌───────────────────────────▼────────────────────────────┐
                    │ subsystems/   mechanisms and sensors                   │
                    │ lib/mechanism MechanismConfig + MotorIO + bases        │
                    │ framework/    StateMachine + StateSpec + TickOrder     │
                    └───────────────────────────┬────────────────────────────┘
                                                │ reads / writes through
                    ┌───────────────────────────▼────────────────────────────┐
                    │ IO layer: XxxIO / MotorIO                              │
                    │   Hardware adapter   |   Sim adapter   |   Noop        │
                    └────────────────────────────────────────────────────────┘
```

| Layer | Main question | Lives in | Signature property |
| --- | --- | --- | --- |
| 0 Configuration | What exists, and what numbers does this robot use? | `config/` | Data, validated at startup |
| 1 IO and mechanisms | What is the hardware doing, and how do we command it? | `*IO`, `lib/mechanism` | IO holds no logic; mechanisms are data-driven |
| 2 State machines | What should each part do next? | `framework/`, `*FSM` | Transitions are data, not switches |
| 3 Tick orchestration | In what order does a cycle run? | `TickOrder`, `Robot` | One declared order and one scheduler frame |
| 4 Coordination | What should the whole robot do? | `coordination/` | Coordinator reads inputs/settled, not internals |
| 5 Commands | How do drivers and autos ask for it? | `commands/` | Logic in factories; bindings stay trivial |
| 6 Drivetrain, vision, pose | Where are we and what do we trust? | `drivetrain/`, `Vision` | One estimator owner; declared vision policy |
| 7 Autonomous | What path do we drive? | `autos/` | BLine only, names and poses from manifests |
| 8 Verification | How do we know it still works? | `src/test`, CI | Every declared thing is checked by something |
| 9 Observability | What happened, and why? | logging, alerts | Transition events, one log prefix, visible failures |

Two axes cut across every layer:

```text
  Tick order — the fixed sequence a cycle runs in, declared once in TickOrder.
  Features   — Set<Feature> resolved at config time, replacing robot-type branches.
```

A useful mental model for reading the rest of this document:

```text
  Configuration   → what is installed and calibrated
  IO              → what the hardware is doing / what we send to it
  State machines  → what each subsystem has resolved to do
  Coordinator     → what the whole robot wants
  Verification    → proof that the statements above stay true
```

**Complete rules:** [LONG_SPEC §4](LONG_SPEC.md#4-architecture-at-a-glance).

---

## 2. The design principles

Six rules drive every design decision. They are not style suggestions; tests and CI check them.
Exact wording and enforcement live in
[LONG_SPEC §3](LONG_SPEC.md#3-design-constitution).

| Principle | What it means in practice |
| --- | --- |
| **One source of truth per fact** | Geometry lives in `FieldConstants`/`PositionUtils`; order lives in `TickOrder`; robot numbers live in data records; transitions live in `StateSpec`s. Never re-type a fact in a second place. |
| **Data over branching** | Robot differences are `Feature` flags or `RobotConfig`/data-record values. A mechanism difference is a data-selected variant, not an `if` inside shared logic. |
| **No work where it cannot be tested** | Anything computable from inputs and time must be computable with no hardware and no scheduler: pure state-machine ticks, fake clocks, pure `GameState` functions, golden traces. |
| **Fail loud, at startup** | Unknown serial, duplicate CAN ID, missing calibration, missing path, missing required config field, placeholder camera value: throw or raise an `Alert` at init, never a silent fallback. |
| **Every declared thing is checked by something** | A new state, baseline key, named command, log key or invariant comes with a test, manifest assertion or architecture test. |
| **Boring inside the loop** | No allocation, blocking, unbounded waits, recursion or hidden dispatch in `periodic()`/`tick()`. Fixed-size inputs, preallocated arrays, cached per-cycle values. |

A small example of **data over branching**:

```java
// Avoid: shared behavior asks "which robot am I?"
if (Constants.getRobotType() == RobotType.WOODBOT) {
  // special behavior
}

// Prefer: the difference is data, asked for by capability
if (features().contains(Feature.TURRET)) {
  // turret behavior
}
```

What this buys you when reviewing code: each rule gives a concrete question to ask. Does this new
number belong in a data record? Is this new behavior a `StateSpec` transition instead of an `if`?
Would this still work with a fake clock and no hardware?

---

## 3. Baseline and what is new

V2 is an evolution of the existing robot architecture, not a rewrite. The retained baseline is:

- The IO pattern: interface + `@AutoLog` inputs + per-robot / Sim / Noop implementations.
- Wanted state versus resolved/internal state, with `ControlState.SUPERSTRUCTURE` / `INDEPENDENT`.
- `SuperStructure` as the coordinator that owns non-drivetrain mechanisms and game logic.
- Subsystems owning hardware; commands requesting wanted states; the task-graph/composition style.
- AdvantageKit logging, replay and simulation, plus WPILib mechanism simulation and PhotonVision.
- The existing naming conventions and the existing safety behaviors (jam, stall backoff,
  debounce/hysteresis, disconnect fail-safe, soft-limit smoothing, shooting math).

The main things V2 adds on top:

| New in V2 | What it gives you | Long spec |
| --- | --- | --- |
| `StateMachine<S>` + `StateSpec<S>` framework | One table-driven state machine, timeout/hold enforcement, typed context, golden traces | [§7](LONG_SPEC.md#7-layer-2-state-machine-framework) |
| Explicit tick order and scheduler frame | Deterministic order, one place to invalidate per-cycle caches, clear boundary for NT flush and loop timing | [§8](LONG_SPEC.md#8-layer-3-explicit-tick-orchestration) |
| Robot configuration as data | One config file per robot; `Feature` flags; `RobotData` records; `CanMap` validation | [§5](LONG_SPEC.md#5-layer-0-robot-configuration-is-data) |
| Shared single-actuator mechanism library | `MechanismConfig` + `MotorIO` + `RollerMechanism`/`FlywheelMechanism`/`PositionMechanism` | [§6](LONG_SPEC.md#6-layer-1-io-layer-hardened) |
| Written contracts for coordination | `GameState` hub lookahead, `ShotCalculator` contract, per-cycle cache, grants in `StateSpec`s | [§9](LONG_SPEC.md#9-layer-4-coordination) |
| Declared vision acceptance policy | Camera capability interface, named rejection rules, std-dev tables, rejection logging | [§11](LONG_SPEC.md#11-layer-6-drivetrain-vision-pose) |
| Maple-sim arena simulation | One arena tick from `Robot.simulationPeriodic()`, swerve/game-piece/field simulation | [§11](LONG_SPEC.md#11-layer-6-drivetrain-vision-pose) |
| BLine-only autonomous | `PathManifest`, `NamedCommandManifest`, pose-derived auto filtering, generated variants | [§12](LONG_SPEC.md#12-layer-7-autonomous) |
| Verification and architecture gates | Framework tests, golden traces, generated SystemCheck baselines, CI gates, architecture tests | [§13](LONG_SPEC.md#13-layer-8-verification) |
| Observable failures and bounded tuning | Transition events, documented log roots, alerts, loop timing, `/Tuning` keys | [§14](LONG_SPEC.md#14-layer-9-observability) |

**Complete baseline contract list:** [LONG_SPEC §2](LONG_SPEC.md#2-retained-baseline-contracts).

---

## 4. Layer 0 — Robot configuration is data

A robot is described by one config file that answers: which robot is this, which features does it
have, what are its calibrated numbers, and how is the superstructure wired. Shared code never asks
"which robot is this?"; it asks for a feature or receives the record it needs.

```text
Optional<String> serial / selected robot
            │
            ▼
      RobotConfigs.select(serial)
            │  unknown serial ⇒ throw with the observed serial
            ├───────────────┬───────────────────────────┐
            ▼               ▼                           ▼
       features()        data()             createSuperStructure() / createDrivetrain()
    Set<Feature>       RobotData            build every mechanism / IO choice
                         │
        ┌────────────────┼─────────────────────────────┐
        ▼                ▼                             ▼
  DrivetrainData    ShootingData               Mechanisms (MechanismConfig)
  drivetrain, sim,  hub/pass shot and           per-mechanism numbers in
  shot limits       pass tables, transforms     mechanism units
```

```java
public interface RobotConfig {
  RobotType type();
  Optional<String> serialAddress();
  Set<Feature> features();

  /** This robot's calibration records: drivetrain, shooting tables, mechanism configs. */
  RobotData data();

  /** Build every mechanism from data() and this robot's IO choices. Absent hardware uses Noop IO. */
  SuperStructure createSuperStructure();

  DrivetrainIO createDrivetrain();

  /** Throws on any invalid configuration; called at startup. */
  void validate();
}
```

```java
public final class CompBotConfig implements RobotConfig {
  @Override public Set<Feature> features() {
    return EnumSet.of(Feature.KICKER, Feature.DUAL_VISION);
  }

  @Override public RobotData data() { return CompBotData.INSTANCE; }

  @Override public SuperStructure createSuperStructure() {
    // Build each mechanism from data().mechanisms(); absent hardware gets MotorIONoop.
    ...
  }

  @Override public void validate() {
    CanMap.validate();
    // also: required features present, every declared mechanism built,
    // every path and named command registered
  }
}
```

Every CAN ID, including followers and encoders, is declared through `CanMap`:

```java
CanId intakeRoller = CanMap.of(Bus.RIO, /* configured CAN ID */);
...
CanMap.validate(); // throws on a duplicate (bus, id) at startup
```

**Properties a robot config should have**

- Adding a robot is one new `*Config.java` plus one line in the registry; no configuration switch
  to edit.
- Unknown serial throws; there is no silent fallback to another robot's configuration.
- Every config constructs every mechanism. Absent hardware becomes `MotorIONoop`/`XxxIONoop`; no
  nulls or omissions.
- Shared code asks `features().contains(Feature.X)` or consumes a data record; `getRobotType()` is
  confined to `config/`.
- Data records are immutable and robot-specific. Each consumer takes only the record it needs
  (`DrivetrainData` for the drivetrain/sim, `ShootingData` for the shot calculators). Every value
  has a calibration source; missing or placeholder values fail `validate()`.
- `CanMap.validate()` and config validation run at startup and fail loud on duplicates, missing
  features, missing mechanisms, missing paths or missing named commands.

**Complete rules:** [LONG_SPEC §5](LONG_SPEC.md#5-layer-0-robot-configuration-is-data),
[robot data records](LONG_SPEC.md#robot-data-records),
[`CanMap`](LONG_SPEC.md#canmap), and [§3](LONG_SPEC.md#3-design-constitution).

---

## 5. Layer 1 — IO and the mechanism library

The IO layer is deliberately thin. `updateInputs` reads hardware or a physics model into a plain
`@AutoLog` inputs object. Output methods write hardware. Nothing else lives there: no clamping, no
mode selection, no state, no decisions. Those belong in a `StateSpec`, a `MechanismConfig` or the
coordinator.

```text
      subsystem / mechanism / coordinator
                     │ depends on the interface only
                     ▼
              XxxIO (or MotorIO)
       ┌─────────────┼─────────────────┐
       ▼             ▼                 ▼
  XxxIOHardware   XxxIOSim          XxxIONoop
  real devices    WPILib /          absent hardware
                  maple-sim physics or replay
```

Every IO interface declares `updateInputs` as abstract, so a new implementation cannot forget it.
Presence is a configuration fact (a `Feature`, an `MechanismConfig`, or `mechanism.isPresent()`);
there is no `isNoop()` method on an IO interface. A control-strategy variant (for example a
bang-bang flywheel) is a second implementation selected by data, never an `if` inside the mechanism
or its state machine.

### Single-actuator mechanism library

Any mechanism driven by one leader motor (plus configured followers) uses the shared library in
`frc.robot.lib.mechanism`:

```text
MechanismConfig (per-robot record in RobotData.mechanisms())
  CAN IDs/bus/followers, inversion, brake, current limits, gearing,
  units, gains, gravity, Motion Magic, limits, tolerances, settle time,
  starting position / homing, move timeout, sim plant
        │
        ▼
MotorIO (interface + @AutoLog inputs + outputs)
  ├── MotorIOTalonFX       leader + followers, unit conversion, status signals
  ├── MotorIOTalonFXSim    same code over a WPILib plant, stepped per cycle
  └── MotorIONoop          absent hardware and replay
        │
        ▼
RollerMechanism | FlywheelMechanism | PositionMechanism
        │  each declares a Goal enum implementing Mechanism.Goal
        └── Goal values + tuning ranges live in MechanismConfig
```

All positions, velocities, limits, tolerances and gains in `MechanismConfig` are in **mechanism
units** (chosen with `rotations()`, `degrees()` or `meters(drumDiameter)`). Only the IO adapter
converts to and from motor rotations.

```java
MechanismConfig elevator = MechanismConfig.builder(
        "Elevator", CanMap.of(Bus.RIO, /* configured CAN ID */))
    .follower(CanMap.of(Bus.RIO, /* configured CAN ID */), /* opposeLeader */ false)
    .reduction(/* configured */)
    .meters(/* configured drum diameter */)
    .kP(/* configured */).kD(/* configured */).kG(/* configured */)
    .gravity(GravityType.ELEVATOR)
    .softLimits(/* configured min */, /* configured max */)
    .tolerance(/* configured position */, /* configured velocity */)
    .settleTime(/* configured seconds */)
    .moveTimeout(/* configured seconds */)
    .homing(/* configured volts */, /* configured home position */,
            /* configured timeout */, /* configured stall debounce */)
    .simElevator(/* configured motor */, /* configured carriage mass */,
                 /* configured drum diameter */)
    .build();
```

A mechanism's goal enum is its state enum. The enum declares a real rest goal (`STOW` / `OFF` /
`IDLE`) and marks which goals are steady; every goal has a value and tuning range in that robot's
`MechanismConfig`, and the mechanism constructor throws if the enum and config disagree. There is
no nullable goal. Standard commands are provided by the library: `setGoal`, `requestGoal`,
`goToAndWait`, `runGoal`, `stop`, `runVoltage`, and `home()` for position mechanisms.

### Mechanism safety is a declared contract

Each of these is a named, tested behavior, not an incidental branch:

| Behavior | Property |
| --- | --- |
| Jam detection | Detect from current below the configured speed threshold for a debounce window; enter a reversing state; retry a bounded number of times, then latch a stopped state and raise an `Alert`. |
| Stall / backoff | A position mechanism that hits a hard stop backs off by a configured amount and does not fight the stall. |
| Homing | A `HOMING` `StateSpec` with configured timeout, stall debounce, drive voltage and home position; success resets the encoder and marks homed, failure stays un-homed and raises an `Alert`, and an un-homed position mechanism refuses motion goals. |
| Debounce and hysteresis | Both edges of every edge-triggered condition are debounced with a named window; a latching sensor is a distinct wanted state from a live-mirroring one. |
| Disconnect fail-safe | A disconnected leader/follower resolves to the named safe direction and raises an `Alert`. |
| Soft-limit smoothing | Near a soft limit, the switch to a slower profile is a `StateSpec` transition on a configured proximity, never a hidden `if` in IO. |
| Multi-motor inputs | Fixed `MAX_MOTORS` / `MAX_FOLLOWERS` arrays; `updateInputs` allocates nothing. |
| Sensors | A sensor-only mechanism uses the same IO pattern; its wanted state is set only by the coordinator or owning FSM, and `INDEPENDENT` skips the coordinator's sensor commands too. |

Live tuning uses bounded `LoggedNetworkNumber` values under `/Tuning/<Mechanism>/<Knob>`, gated by
`Feature.TUNING` and therefore logged and replayable. It is not a second configuration path: once a
value is settled it moves into that robot's `MechanismConfig` and the tunable is removed. Gains and
soft limits apply from a tuning command or `afterScheduler()`, never from `periodic()` or a tick.

**Properties this layer should have**

- IO implementations contain no logic, state, clamping or mode selection; `updateInputs` is abstract
  on every IO, and every IO has hardware, Sim and Noop counterparts.
- Single-actuator mechanisms use the shared library; no hand-written per-mechanism `XxxIO` or
  `XxxConfigs` survives outside `config/`.
- Every number is in `MechanismConfig`, in mechanism units, with a calibration source; the config
  builder fails loudly naming a missing or non-finite field.
- Strategy variants and safety thresholds are data-driven; unused variants are deleted.
- Vendor types appear only in adapter classes; `frc.robot.lib.mechanism` imports only
  `frc.robot.framework..` from robot code (no `DriverStation`, no `getRobotType()`, no PathPlanner).
- Sim IO steps deterministically from the injected clock; no background `Notifier` or thread.

**Complete rules:** [LONG_SPEC §6](LONG_SPEC.md#6-layer-1-io-layer-hardened),
[the IO invariant](LONG_SPEC.md#the-io-invariant),
[single-actuator mechanism library](LONG_SPEC.md#single-actuator-mechanism-library),
[mechanism capability contracts](LONG_SPEC.md#mechanism-capability-contracts),
[live tuning](LONG_SPEC.md#live-tuning).

---

## 6. Layer 2 — State machines

Every mode-based behavior is a `StateMachine<S>` value driven by a list of `StateSpec<S>` entries.
There is exactly one implementation of `StateMachine` in the repo, and there is no `switch` on a
state enum outside `framework/`.

```text
current = A, time in state = elapsed
wanted = B (set by a command, coordinator grant, or another machine)

        requires(A) asks: may we stay in A?
        transitionsTo(B) asks: is B legal/ready now?
        has current's guard elapsed and timeout/hold requirement been met?
                     │
                     ├─ no transition yet: stay in A (run onTick)
                     │
                     └─ transition: onExit(A) → current = B → onEnter(B)
                                     record TransitionEvent(from, to, wanted, reason, at)
```

A `StateSpec` declares its behavior as data: entry action, tick action, exit action, stay guard
(`requires`), transition predicates (`transitionsTo`), and exactly one termination clause:

- `.timeout(duration, safeState)` for any state that commands motion; or
- `.hold()` for a state that intentionally holds a setpoint or steady output indefinitely.

The builder rejects a state with neither or both. `TransitionContext` is a small immutable typed
snapshot (`nowSeconds`, `gamePhase`, and mechanism-specific inputs) so a pure test can drive the
machine with a fake clock, and a golden file can replay a whole match offline.

```mermaid
stateDiagram-v2
    [*] --> STOWED
    STOWED --> DEPLOYING: wanted == DEPLOYING
    DEPLOYING --> INTAKING: pivot at setpoint
    DEPLOYING --> STOWED: timeout
    INTAKING --> STOWED: wanted == STOWED
```

The same idea in a table-driven Java machine:

```java
this.fsm = new StateMachine<>(
    IntakeState.class, IntakeState.STOWED,
    List.of(
        StateSpec.of(IntakeState.STOWED)
            .onTick(c -> roller.setDuty(0))
            .transitionsTo(IntakeState.DEPLOYING,
                c -> fsm.wanted() == IntakeState.DEPLOYING)
            .build(),

        StateSpec.of(IntakeState.DEPLOYING)
            .onEnter(c -> pivot.setTarget(/* configured deploy angle */))
            .onTick(c -> roller.setDuty(0))
            .transitionsTo(IntakeState.INTAKING,
                c -> ((IntakeContext) c).inputs.pivotAtSetpoint())
            .timeout(/* configured timeout */, IntakeState.STOWED)
            .build(),

        StateSpec.of(IntakeState.INTAKING)
            .onTick(c -> roller.setDuty(/* configured intake duty */))
            .transitionsTo(IntakeState.STOWED,
                c -> fsm.wanted() == IntakeState.STOWED)
            .hold()
            .build()));
```

For a single-actuator mechanism, the mechanism's `Goal` enum is its state enum: one `StateSpec` per
goal, a rest goal declared by the enum, and `setGoal`/`stop` call `setWanted` on the machine. A
mechanism with several control phases keeps a richer `StateMachine<XxxState>` and uses goals as
setpoint sources.

**Properties this subsystem should have**

- `StateMachine<S>` is a plain value, not inheritance; `tick(now, ctx)` is pure (no hardware, no
  I/O, no scheduler, no allocation).
- Transitions and stay conditions are declared in `StateSpec`s; adding a state is adding one spec;
  unreachable states are rejected by the builder.
- Exactly one of `timeout(...)` / `hold()` on every state; motion states are always bounded.
- Every goal enum declares a rest state; every goal's value and tuning range live in the robot's
  record; the constructor fails if enum and config disagree.
- Transition events are emitted on change (from/to/wanted/reason/time) for logging.
- Every machine has a golden scenario; the framework tests cover guards, timeouts, entry/exit order,
  `setWanted` during `onEnter`, rejection of unreachable states, `settled()` and event draining.

**Complete rules:** [LONG_SPEC §7](LONG_SPEC.md#7-layer-2-state-machine-framework),
[how a machine is written](LONG_SPEC.md#how-a-machine-is-written),
[mechanism goal states](LONG_SPEC.md#mechanism-goal-states),
[framework requirements](LONG_SPEC.md#framework-requirements),
[`TransitionContext`](LONG_SPEC.md#transitioncontext).

---

## 7. Layer 3 — Tick orchestration

A robot cycle has a fixed three-part frame around the command scheduler. Execution order within
the first part is a single list literal, `TickOrder.ORDER`; it never depends on constructor line
order.

```text
  one robot cycle: Robot.robotPeriodic()

  ┌────────────────────────────────────────────────────────────────────────┐
  │ 1. beforeScheduler()                                                   │
  │    ├─ invalidate per-cycle caches once                                │
  │    │    (shot solution, drivetrain state)                              │
  │    └─ run TickOrder.ORDER ticks:                                       │
  │         DRIVETRAIN → VISION_FUSION → COORDINATION → MECHANISMS        │
  ├────────────────────────────────────────────────────────────────────────┤
  │ 2. CommandScheduler.run()                                              │
  │       command execution; bindings request wanted states               │
  ├────────────────────────────────────────────────────────────────────────┤
  │ 3. afterScheduler()                                                    │
  │    ├─ drain / log transition events                                    │
  │    ├─ flush deferred NetworkTables writes (_NoFlush during the tick)   │
  │    └─ record per-layer loop timing                                     │
  └────────────────────────────────────────────────────────────────────────┘
```

```java
public final class TickOrder {
  // The only declaration of execution order.
  public static final List<TickLayer> ORDER = List.of(
      TickLayer.DRIVETRAIN,
      TickLayer.VISION_FUSION,
      TickLayer.COORDINATION,
      TickLayer.MECHANISMS,
      TickLayer.LOGGING);
}

// Robot.robotPeriodic() has exactly these three calls.
@Override
public void robotPeriodic() {
  robotContainer.beforeScheduler();
  CommandScheduler.getInstance().run();
  robotContainer.afterScheduler();
}
```

A mechanism's `periodic()` only refreshes inputs and logs
(`Logger.processInputs(logKey, inputs)`). State resolution and output application happen in its
`tick(now)`, which is called only from the coordinator/mechanism tick path. A grant takes effect at
most one cycle later because the coordinator ticks before the mechanisms, and nothing else ticks a
mechanism machine.

`RobotClock` supplies `nowSeconds()` and `dtSeconds()`; it is injectable so tests and simulation do
not depend on wall-clock time. `SubsystemBase` stays for command `requires()` semantics and
scheduler interrupts, but does no state work in `periodic()`.

**Properties this layer should have**

- One declared tick order; every constructed `Tickable` appears in it exactly once.
- The scheduler frame is always `beforeScheduler()` → `CommandScheduler.run()` →
  `afterScheduler()`; the scheduler boundary is not a `TickLayer`.
- Per-cycle caches are invalidated once, at the top of `beforeScheduler()`, and never inside a
  command or mechanism.
- `periodic()` does input refresh and logging only; no state resolution, no output writes, no
  `DriverStation` reads.
- Deferred NT writes use the non-flushing form during the tick and flush once in `afterScheduler()`.
- Everything in the tick path is deterministic and allocation-free.

**Complete rules:** [LONG_SPEC §8](LONG_SPEC.md#8-layer-3-explicit-tick-orchestration),
[why keep `SubsystemBase`](LONG_SPEC.md#why-keep-subsystembase).

---

## 8. Layer 4 — Coordination

`SuperStructure` decides what the whole robot should do, but it does so as a state machine over
inputs, not as a god object reading every child's internals. Coordination is split into four
concerns:

| Role | Class / place | Responsibility |
| --- | --- | --- |
| Goal selection | `SuperStructure` | Wanted superstate, superstate→grant translation, `ControlBus` propagation; ~120 lines target, no switches |
| Game facts | `GameState` | Hub active now and at shot landing, shift phase, alliance, auto winner, countdown; pure tested functions |
| Shot math | `ShotCalculator` | One calculator per target family (hub, pass), fed by that robot's `ShootingData`, cached per cycle |
| Actuation grants | `StateSpec`s | Wanted states for indexer/hopper/flywheel/etc. set from coordinator transitions |

```text
                 ┌────────────────────────┐
  game message ─►│       GameState        │─► hubActiveNow(), hubActiveAtShotLanding()
  clock/phase  ─►│  one shift schedule    │─► shiftPhase(), autoWinner(), countdown
                 └──────────┬─────────────┘
                            │
  pose/velocity ─►┌─────────▼───────────┐
  robot record  ─►│    ShotCalculator    │──► Shot {heading, hood, flywheel,
                  │  hub / pass instances│           timeOfFlight, isValid}
                  └─────────┬───────────┘
                            │ setpoint source
                 ┌──────────▼──────────────────┐
                 │ SuperStructure              │
                 │ StateMachine<SuperState>    │
                 └──────────┬──────────────────┘
                            │ grants / wanted states
                 ┌──────────▼──────────────────┐
                 │ subsystems (via ControlBus) │
                 └─────────────────────────────┘
```

### Hub lookahead

The hub gate is a lookahead question, not a snapshot. The shooter asks whether our hub will be
active **when the ball lands**, not when it is fired:

```text
  t_fire                                        t_land
    │──────────────── t_of_flight + feed_delay ───────│
    ▼                                                ▼
  shot leaves                                  ball reaches hub
                                              │
               GameState.hubActiveAtShotLanding() asks:
               "is our hub active at t_land, including shift grace windows?"
               unknown alliance / unknown auto winner / disabled ⇒ false (fail-safe)
```

Shifts alternate for the auto-winner and auto-loser, derived from the game-specific message. Grace
windows on both sides of every boundary are configured in the season record. Both the shooter gate
and any dashboard publisher read the same cached `GameState`; the shift schedule lives in one table
in `RobotUtils`, and `DriverStation.getAlliance()` is read once per cycle in `GameState.update`.

### Shot math

`ShotCalculator` is the one shooting implementation, instantiated per target family with that
family's tables. Inputs are the current pose, the **commanded** field velocity (not the measured
one), the target supplier, and that robot's `ShootingData`. Shoot-on-the-move uses a bounded
fixed-point iteration for time of flight, clamps effective distance to the family's `[min, max]`
band, and exposes a `Shot`:

```java
Shot shot = activeCalculator().solve(robotPose, commandedFieldVelocity, targetPose);
if (shot.isValid()) {
  flywheel.setShootVelocitySupplier(shot::flywheelSpeed);
  hood.setHoodAngleSupplier(shot::hoodAngle);
}
```

The coordinator resolves setpoint suppliers in its tick before the mechanism ticks. A forced shot
overrides them with values from the robot record, never literals.

**Properties this layer should have**

- `SuperStructure` never reads a child's internal state; it reads inputs or `settled()`.
- No `switch` in `SuperStructure`; superstate resolution is a `StateMachine<SuperState>`.
- No setpoint literal lives in the coordinator; forced-shot values, tolerances, and behavior
  durations come from the robot's data records, and pre-shot/feed behavior is a grant inside a
  `StateSpec`.
- Hub gating applies to every state that can fire; `cachedHubActive` defaults to `false`; only
  `FIRING` feeds, not `DISTURBED`.
- `INDEPENDENT` is honored: skip that mechanism's tick and do not command its sensors.
- `ControlBus` propagates `ControlState` and every mechanism is registered; a mechanism tick honors
  `INDEPENDENT` by returning early.
- Shadow states either have a `StateSpec` or are removed from the enum.
- `GameState` and `ShotCalculator` caches cannot outlive a cycle; `isValid == false` means do not
  fire; the shot tables and distance bands come from that robot's `ShootingData`.

**Complete rules:** [LONG_SPEC §9](LONG_SPEC.md#9-layer-4-coordination),
[`GameState`](LONG_SPEC.md#gamestate),
[shot math contract](LONG_SPEC.md#shot-math-contract).

---

## 9. Layer 5 — Commands and bindings

Command behavior lives in `commands/XxxCommands` factories. Bindings are thin: they call a factory
or set a wanted state, and nothing else. This keeps the operator interface readable and the
behavior testable/reusable from autos.

```java
public final class IntakeCommands {
  public static Command toggle() { ... }
  public static Command deploy() { ... }
  public static Command stow() { ... }
}

// RobotContainer: binding only
driver.a().onTrue(IntakeCommands.toggle());
```

Named commands — the commands BLine event triggers can invoke — are registered through a manifest
from `commands/XxxCommands`:

```text
commands/XxxCommands
        │  registerNamedCommand(name, command)
        ▼
NamedCommandManifest
        ├── BLine FollowPath.registerEventTrigger(name, ...)
        └── NamedCommandFinitenessTest: schedule each command in simulation,
            assert it reaches isFinished() within a bound
            (an intentionally non-terminating command must be declared PERSISTENT)
```

Single-actuator mechanisms get a standard command set from the library: `setGoal(G)`,
`requestGoal(G)` (allocation-free grant), `goToAndWait(G)`, `runGoal(G)`, `stop()`,
`runVoltage(supplier)`, and `home()` for position mechanisms. `goToAndWait` and `home` carry the
configured move timeout so they always terminate. `runGoal` and `runVoltage` are never registered
as named commands, and a library or subsystem never registers named commands itself.

**Properties this layer should have**

- One `XxxCommands` factory class per subsystem/concern; business logic never lives in a binding
  lambda.
- `RobotContainer` targets ≤150 lines: assembly plus `driver.bind()`; split out `Bindings.java` if
  needed.
- Bindings are guarded by `ControlState` at bind time.
- There is one stop path: `superStructure.stopAll()`, called by disable and by SystemCheck.
- Every named command goes through `NamedCommandManifest` and the finiteness test; `PERSISTENT` is
  an explicit declaration, and no auto may use a persistent command in a sequence.
- PathPlanner is absent; BLine is the only path system in the repo.

**Complete rules:** [LONG_SPEC §10](LONG_SPEC.md#10-layer-5-commands-and-bindings),
[named-command finiteness contract](LONG_SPEC.md#named-command-finiteness-contract).

---

## 10. Layer 6 — Drivetrain, vision and simulation

### Drivetrain and pose

The drivetrain leaves `subsystems/` behind a thin `DrivetrainIO` boundary. Coordinators and shot
math depend on the interface (pose, velocity, `addVisionMeasurement`, alignment), never on the
concrete `CommandSwerveDrivetrain` class. The drivetrain owns the pose estimator; vision produces
measurements, and the estimator decides how to fuse them.

```text
  SuperStructure / ShotCalculator / commands
        │ depends on DrivetrainIO (or PoseSource), never a concrete drivetrain
        ▼
     DrivetrainIO
     ├── DrivetrainIOTalonFX   real hardware; only place importing generated constants
     ├── DrivetrainIOSim       maple-sim swerve plant + estimator owner
     └── DrivetrainIONoop      a config with no drivetrain
```

Generated swerve constants are data in one neutral package. `CommandSwerveDrivetrain` extends the
CTRE base directly and takes a config record. Speed and angular-velocity limits come from
`DrivetrainData`, so the drivetrain, simulation and shot calculators agree on the same limits.

### Vision acceptance policy

A pose that reaches the estimator is a claim the drivetrain must be able to trust. Rejection is a
declared, tested policy in `Vision`, not an incidental `if` in a camera adapter.

```text
  VisionIO adapters (one per camera, keyed by name)
     │ measurements + capabilities (hasIMU, throttle settings, ...)
     ▼
  Vision acceptance policy
     ├─ reject: no pose estimate | zero tags | zero targets
     │          angular rate above ceiling | heading disagrees with gyro | outside field
     ├─ translation std dev ← distance table
     ├─ rotation std dev    ← heading residual table
     └─ log per-camera detections, rejections, rejection rate
     │ accepted VisionMeasurement
     ▼
  Drivetrain estimator (single owner) ← gyro / robot pose
```

**Properties vision should have**

- Camera capability is exposed on `VisionIO`; shared code never casts to a vendor class to discover
  capabilities.
- Pose-estimate flavour is fixed: a robot-heading-seeded estimate (MegaTag2 or equivalent) is
  required; unseeded/single-tag estimates are rejected, not blended. Robot orientation is written to
  cameras every cycle using the non-flushing form and flushed in `afterScheduler()`.
- Every rejection rule has a named threshold in the season record; rejected measurements are
  counted and logged.
- Translation and rotation std-dev tables are robot/season data; vendor helpers are confined to the
  camera adapter; placeholder camera configuration fails at init.
- A camera that emits no measurements for `N` seconds raises an `Alert`; `VisionIONoop` exists so a
  vision-less robot is expressible without nulls.
- `FieldConstants` lookups are checked (`requireTagPose(id)` throws with a clear message), and a
  test asserts every referenced tag exists in the season layout.

### Simulation with maple-sim

Maple-sim is layered alongside WPILib simulation and AdvantageKit, not replacing them: WPILib
mechanism plants, PhotonVision simulation, logging and replay stay. Maple-sim replaces the
hand-assembled swerve plant and adds the field/game-piece world.

```text
  Robot.simulationPeriodic()          (WPILib calls this only in simulation)
        │ exactly once per cycle
        ▼
  SimulatedArena.getInstance().simulationPeriodic()
        │
        ├── DrivetrainIOSim: owns swerve simulation, registered with arena once;
        │     updateInputs reads simulated pose/speeds/gyro; addVisionEstimation; resetPose
        ├── Intake/projectile simulation attached to arena from the owning *IOSim
        └── Game pieces logged through AdvantageKit (getGamePiecesArrayByType → recordOutput)

  Mechanism simulation: MotorIOTalonFXSim swaps the plant for SingleJointedArmSim /
  ElevatorSim / DCMotorSim chosen by MechanismConfig, steps once per cycle from RobotClock.dt,
  no background thread. REPLAY and absent hardware use MotorIONoop (no hardware constructed).
```

**Properties simulation should have**

- Maple-sim imports (`org.ironmaple..`) appear only in `*IOSim`, `config/SimConfig`, and simulation
  tests; hardware IO, shared coordination and commands never import it.
- `SimulatedArena` is ticked exactly once per cycle from `Robot.simulationPeriodic()` (or
  `LoggedRobot.simulationPeriodic()`), never from `robotPeriodic()`/`periodic()` and never on a real
  robot. Keep default arena timings; do not override them under AdvantageKit.
- `DriveTrainSimulationConfig` is built once in `config/SimConfig` from the same neutral swerve data
  the hardware drivetrain uses; `DrivetrainIOSim` owns the simulated drivetrain and registers it
  once.
- Game-piece dimensions, launch speeds and RPM mappings come from robot config/calibration; game
  piece type strings are declared once in season constants.
- `AllianceFlipUtil` remains the only flip implementation; `resetFieldForAuto()` runs once at auto
  reset/init.
- The sim auto test runs a named non-empty auto in `SimConfig` on the arena, asserts ≥1 m pose
  progress and no exceptions, and fails the Gradle task (throw, not log); it runs headless in CI.

**Complete rules:** [LONG_SPEC §11](LONG_SPEC.md#11-layer-6-drivetrain-vision-pose),
[vision acceptance policy](LONG_SPEC.md#vision-acceptance-policy),
[simulation with maple-sim](LONG_SPEC.md#simulation-with-maple-sim).

---

## 11. Layer 7 — Autonomous

BLine is the only autonomous path library; PathPlanner is removed (no import, vendordep, or
`AutoBuilder`). Path geometry is authored as BLine deploy assets and looked up by name through
`PathManifest`, which returns a fresh `Path` or throws at init. `BLineAutos` composes the routine
commands, `AutoChooser` publishes the selectable options.

```text
  deploy/autos/paths/*.json
        │ PathManifest.get("Red Right 2.2") -> Path or throw at init
        ▼
  BLineAutos.compose(...)  (shootAtHub() called once per builder)
        │ NamedAutoWithPose(name, startingPose, command)
        ├── path event triggers -> NamedCommandManifest -> commands/XxxCommands
        ▼
  AutoChooser
        ├── filters options by alliance and AutoZone derived from starting pose
        │    (geometry from FieldConstants; Y mirrored for Red — never from the name)
        ├── rebuilds options in place, preserves selection by name across rebuilds
        ├── excludes broken autos with an Alert (never "!!!NO PATH!!!" as an option)
        └── starting poses only from NamedAutoWithPose.startingPose
```

**Properties this layer should have**

- No `com.pathplanner..` import, vendordep or script exists; BLine is the only path system.
- Path names come from a manifest, never string concatenation; a missing path throws at init.
- `AutoChooser` filters by alliance and starting zone derived from the starting pose; a broken auto
  is excluded from the chooser with an `Alert`.
- Starting poses are derived only from `NamedAutoWithPose.startingPose`.
- `shootAtHub()` is called once per builder; `hasAutoRun` is set and reset (or removed) and logged.
- Variants are generated, not hand-authored: the master `Red Right <name>` is the only hand-edited
  routine; the script produces `MIRRORED`, `FLIPPED`, `FLIPPED MIRRORED` path JSON and routine names
  (swapping Red↔Blue / Left↔Right). Generated files are never hand-edited.
- Variant-generation math has Python unit tests in `scripts/tests/` and is a CI gate.
- `BLinePaths` contains only what is used and takes field dimensions from `FieldConstants`.

**Complete rules:** [LONG_SPEC §12](LONG_SPEC.md#12-layer-7-autonomous).

---

## 12. Layer 8 — Verification

Every declared thing has evidence at the right layer. The test pyramid for this architecture is:

| Layer | Style | What it proves | Examples |
| --- | --- | --- | --- |
| Pure | Plain JUnit with fake clock/context | Transitions, math, acceptance rules, debounce | `StateMachineTest`, `GameStateTest`, `ShotCalculator` tests, vision rejection tests |
| Golden | Scripted inputs/context → expected transition trace | State machine behavior over time | `SuperStructure`, `ShooterFSM`, `IntakeFSM`, `TargetFSM`, each mechanism goal machine |
| Simulation | Stepped headless sim with fake clock, no wall-clock sleeps | Mechanism goals/homing/stall/disconnect, intake/projectiles, auto path | `MechanismSimTest`, vision sim, `SimulationAutoTest` |
| Architecture | JUnit reading sources/bytecode | The constitution itself: imports, boundaries, required shapes, keys | `TickOrderTest`, architecture import/switch/log-key tests |

### SystemCheck

SystemCheck has two modes: `CAPTURE` actuates and records without evaluating, `CHECK` actuates,
samples and evaluates. Metrics have a unit-suffixed name, an aggregation (`MEAN`/`MAX`/`MIN`/
`FINAL`) and a `DoubleSupplier`; result precedence is `ERROR > FAIL > SKIPPED > PASS` (non-finite ⇒
`ERROR`, no baseline ⇒ `SKIPPED`).

```text
  CAPTURE run on robot ──► .wpilog capture logs
                                  │
                                  ▼  scripts/build_system_check_baselines.py
                          SystemCheckBaselines.java (enum-keyed bands + report)
                                  │  generated, never hand-edited
                                  ▼
  CHECK run on robot ──► compare each metric to its band
      result precedence: ERROR > FAIL > SKIPPED > PASS
      unevaluated metrics ──► Alert "SystemCheck: N metrics unevaluated"
```

**Properties verification should have**

- `StateMachineTest` covers blocked guards, timeout firing, `setWanted` during `onEnter`, entry/exit
  ordering, unreachable-state rejection, `settled()`, and transition-event drain.
- Every state machine has a golden scenario file; a golden trace diff is a reviewable change.
- SystemCheck keys are enums (`StepId` + `MetricId`), never raw strings; a test asserts the factory
  key set equals the generated table's key set. Connectivity checks use real suppliers; baselines are
  generated from capture logs by the script, the generator and log-fetch script are tested, and the
  capture workflow is documented and run at least once per robot before the first event.
- Unevaluated metrics raise an alert; a `SKIPPED`-only run is reported as unevaluated, not a pass.
  If no baselines exist by the deadline, the framework is gated behind a feature flag and documented.
- Every named command is scheduled in simulation and asserted to terminate; `PERSISTENT` is explicit.
- CI gates are enforced, not advisory: build, test, format, a non-empty headless sim auto that fails
  hard (≥1 m progress, no exceptions), the named-command manifest test, architecture tests, the
  Python tooling suite, the docs-kit check, and a real coverage ratchet
  (`jacocoTestCoverageVerification`, ≥70% line on `framework/` and `coordination/`). SpotBugs,
  OpenRewrite and AI review are advisory.
- Architecture tests assert the constitution in sources/bytecode: robot-type branches and forbidden
  imports are absent; IO and library boundaries and interface shapes hold; no state-enum switches
  live outside `framework/`; every `StateSpec` has exactly one `timeout`/`hold`; every mechanism is
  in `ControlBus` and every `Tickable` in `TickOrder.ORDER`; log keys derive from `logKey`; the three-
  call `robotPeriodic()` frame holds; and maple-sim imports and the arena tick stay confined. See
  the full assertion list in [architecture tests](LONG_SPEC.md#136-architecture-tests).

**Complete rules:** [LONG_SPEC §13](LONG_SPEC.md#13-layer-8-verification),
[framework tests](LONG_SPEC.md#131-state-machine-framework-tests),
[golden tests](LONG_SPEC.md#132-state-machine-golden-tests),
[SystemCheck gates](LONG_SPEC.md#133-systemcheck-gates),
[named-command finiteness](LONG_SPEC.md#134-named-command-finiteness),
[CI gates](LONG_SPEC.md#135-ci-gates),
[architecture tests](LONG_SPEC.md#136-architecture-tests).

---

## 13. Layer 9 — Observability

Observation is more than printing the current state: transitions are recorded as events, every log
key comes from a documented hierarchy, silent failures raise alerts, and loop timing is visible.

```text
  StateMachines ── TransitionEvent stream ──► drained/logged in afterScheduler()
  Mechanisms    ── Logger.processInputs(logKey, inputs) ──► key hierarchy from logKey
  ShotCalculator / Vision / GameState / Commands / SystemCheck ──► documented roots
        │
        ▼
  LoggedRobot sinks: .wpilog (USB if present, else on-robot directory),
  NetworkTables sink, power-distribution logging, replay log reader (+ _sim output)
```

**Properties observability should have**

- Transition events are logged on change (`Superstructure/Transitions`: from, to, wanted, reason, at),
  not every cycle.
- `logKey` is the single prefix for a mechanism; keys derive from it and are never hand-typed. Units
  live in the key name. The full key hierarchy is documented once in `docs/LoggingOrganization.md`
  and updated in the same change that adds a root.
- Commands an auto or operator sequence relies on log lifecycle through `CommandLogger`
  (`Commands/<name>/Running` true/false on start/end).
- Vision logs per-camera detections, rejections and rejection rate; shot math logs cached output,
  virtual target, distance, lookahead pose, heading error and validity under
  `ShotCalculator/<name>/…`.
- Silent failures raise alerts: unknown serial, unevaluated SystemCheck metrics, dead camera, loop
  overrun count, CAN bus utilization / brownout.
- Per-layer loop timing is recorded in `afterScheduler()` under `Robot/LoopTiming/*` (ms), with a
  configured overrun count.
- Live tunables are bounded `LoggedNetworkNumber` values under `/Tuning/<Mechanism>/<Knob>`, gated
  by `Feature.TUNING`; gains and soft limits apply from a tuning command or `afterScheduler()`, never
  `periodic()`/tick; settled values move into the robot's `MechanismConfig`.
- Game phase and time come from an injected `RobotClock`, not repeated `DriverStation` reads.
  Auto state (`hasAutoRun` and its consequences) is logged.

**Complete rules:** [LONG_SPEC §14](LONG_SPEC.md#14-layer-9-observability).

---

## 14. Geometry and data ownership

Before adding a number, transform or condition, ask: **who owns this fact?** The answer should be
one of these places, and it should already be there or be added in exactly one place.

| Fact | Owner | Property / check |
| --- | --- | --- |
| Field dimensions and AprilTag layout | WPILib AprilTag layout / `FieldConstants` | Derived where possible; hand-typed values carry a comment and a consistency unit test |
| Season element geometry (hub, bump, trench, tower, passing points) | `FieldConstants` | One home; consumers never re-type a dimension |
| Zone predicates (`isInAllianceZone`, `isInOppAllianceZone`, `isInPassingZone`, `isInDuckZone`) | `PositionUtils` | Derived from `FieldConstants`; unit-tested on both alliances; never an inline rectangle check |
| Hub centre | `hubCenter(Alliance)` | One function; no duplicated blue/red expressions |
| Flipping / mirroring | `AllianceFlipUtil` | The only flip implementation; hand-rolled flips deleted |
| Tag poses | `requireTagPose(id)` + `FieldConstants` | Throws clearly on missing ID; test asserts every referenced tag exists in layout |
| Robot-to-shooter geometry | `ShootingData.robotToShooter` | One `Transform2d` per robot, shared by both shot calculators |
| Shot/pass tables, distance bands, velocity compensation, feed delay, pre-shot duration | `ShootingData` | Robot data; no literals in coordinator or calculators; uncalibrated values fail validation |
| Drivetrain limits + neutral swerve geometry | `DrivetrainData` | One record feeds drivetrain, `SimConfig` and calculators |
| CAN IDs | `CanMap` | Every ID registered; `validate()` fails on duplicate `(bus, id)` |
| Motor mechanism numbers | `MechanismConfig` in `RobotData.mechanisms()` | Immutable per-robot record in mechanism units; builder/validation names missing fields |
| Shift schedule + grace windows | `RobotUtils` (one table) | Consumed only by `GameState`; dashboard readers compute no schedule of their own |
| Hub/shift answers | `GameState` | Pure functions cached per cycle; shooter gate and dashboard read the same object; unknown/disabled ⇒ inactive |
| Vision thresholds + std-dev tables | Robot/season record | Named thresholds, distance→std-dev and heading→std-dev tables; never inlined at call sites |
| Path names | `PathManifest` | Looked up by name, throws at init if missing |
| Named commands | `NamedCommandManifest` | Registered from `commands/XxxCommands`; finiteness-tested |
| Starting poses | `NamedAutoWithPose.startingPose` | Only copy; chooser filters from geometry |
| Log key hierarchy | `docs/LoggingOrganization.md` | Updated by the change that adds a log root |

**Properties geometry should have**

- Every fact above has one owner, and every consumer reads it from that owner or receives it as
  data; duplication is treated as a bug.
- No zone test is written inline in a coordinator, command or shot calculator.
- `FieldConstants` lookups are checked and tested against the season layout; `PositionUtils` zone
  predicates are unit-tested on both alliances.
- `AllianceFlipUtil` is the only flip implementation.

**Complete rules:** [LONG_SPEC §15](LONG_SPEC.md#15-geometry-one-source-of-truth).

---

## 15. Folder layout

```text
src/main/java/frc/robot/
├── Robot.java                       # assembly entry point; periodic frame + simulationPeriodic
├── RobotContainer.java              # ≤150 lines: assembly + bindings only
├── config/                          # one file per robot + shared config shell
│   ├── RobotConfig.java
│   ├── RobotConfigs.java            # serial → config, fail-loud
│   ├── RobotData.java               # DrivetrainData, ShootingData, Mechanisms
│   ├── CompBotConfig.java           # each robot's config and data
│   ├── PracticeBotConfig.java
│   ├── WoodBotConfig.java
│   └── SimConfig.java               # maple-sim drivetrain/arena data
├── framework/                       # the behavior framework
│   ├── StateMachine.java
│   ├── StateSpec.java
│   ├── TransitionEvent.java
│   ├── TransitionContext.java
│   ├── Tickable.java / TickLayer.java / TickOrder.java
│   ├── RobotClock.java
│   ├── ControlBus.java / Controllable.java / ControlState.java
│   └── Feature.java / GamePhase.java
├── subsystems/                      # mechanism implementations and sensor/vision IO
├── lib/
│   ├── mechanism/                   # MechanismConfig, MotorIO + adapters, mechanism bases
│   └── util/                        # LoggedTunableNumber
├── coordination/                    # SuperStructure, *FSM, GameState, ShotCalculator
├── drivetrain/                      # DrivetrainIO + hardware/sim/noop, CommandSwerveDrivetrain
├── commands/                        # XxxCommands factories (+ tuning commands)
├── autos/                           # AutoChooser, manifests, BLineAutos, BLinePaths
├── SystemCheck/                     # typed StepId/MetricId, runner, generated baselines
├── test/                            # automated simulation-only test robot
└── utils/                           # FieldConstants, PositionUtils, AllianceFlipUtil, RobotUtils

src/test/java/frc/
├── framework/                       # StateMachineTest, TickOrderTest
├── coordination/                    # *FSM golden tests
├── scenarios/                       # golden trace text files
├── architecture/                    # architecture tests
├── SystemCheckKeySetTest.java
├── NamedCommandFinitenessTest.java
├── MechanismSimTest.java
└── (existing tests)

scripts/                             # variant generator, baseline builder, log fetch (+ tests/)
docs/LoggingOrganization.md          # log key hierarchy
docs/system-check-baselines.md       # capture workflow + baseline table state
vendordeps/maple-sim.json            # simulation-only dependency
vendordeps/BLine-Lib.json            # the only path library (no PathPlanner)
```

**Properties the layout should have**

- Each layer has a discoverable home; a mechanism never imports a generated class or a concrete
  drivetrain class, and `SuperStructure` imports only IO/context types.
- `commands/XxxCommands` owns the command surface; a library/subsystem never registers named
  commands.
- Scripts that generate contracts (BLine variants, SystemCheck baselines) keep their unit tests
  under `scripts/tests/` and are CI-gated.
- Operated docs that hold a contract (`docs/LoggingOrganization.md`,
  `docs/system-check-baselines.md`) are owned by the repo and updated with the code that changes
  them.

**Complete layout and conventions:** [LONG_SPEC §16](LONG_SPEC.md#16-folder-layout) and
[§17](LONG_SPEC.md#17-conventions).

---

## 16. Definition of done in brief

Before calling a change complete, verify the properties for the layer you touched:

- **Layer fit:** IO has no logic; a single-actuator mechanism uses `MechanismConfig` + `MotorIO` +
  one mechanism base; its per-robot numbers live in that robot's records; no `XxxConfigs` class
  outside `config/`.
- **State machines:** a new/changed state is a `StateSpec` with exactly one of `timeout(...)` /
  `hold()`; the state enum has a rest goal and no nullable goal; a golden scenario covers it; no
  switch on a state enum outside `framework/`.
- **Order:** `TickOrder.ORDER` is the only order declaration; every `Tickable` appears in it; the
  `beforeScheduler()` → scheduler → `afterScheduler()` frame and one-place cache invalidation are
  unchanged; every mechanism is in `ControlBus` and honors `INDEPENDENT`.
- **Data:** no new literal entered a coordinator or mechanism class; every CAN ID goes through
  `CanMap`; per-robot numbers come from a record with a calibration source; an uncalibrated value
  fails validation.
- **IO/simulation:** every IO implementation has a Sim and Noop counterpart (or `MotorIONoop`);
  `updateInputs` is abstract; no `isNoop()`; no `Notifier` or thread in sim IO; maple-sim imports
  stay in `*IOSim`/`config/SimConfig`/tests; the arena tick stays in `Robot.simulationPeriodic()`.
- **Commands/autos:** business logic is in `commands/XxxCommands`, bindings are trivial,
  `RobotContainer` stays within its line limit, new named commands are in the manifest and pass the
  finiteness test, broken autos are excluded, and BLine remains the only path library.
- **Verification:** new behavior has a test at the right layer; new invariants have an architecture
  test; SystemCheck keys are enum values and the generated baseline table is regenerated by script,
  never hand-edited; CI gates pass.
- **Observability:** log keys derive from `logKey`; a new root is documented in
  `docs/LoggingOrganization.md`; transitions are logged as events, not every cycle; new live
  tunables are bounded, gated, and eventually folded into the configuration record.
- **Hygiene:** no placeholder calibration, dead code, unused Noop/IO implementation, or unselected
  control-strategy variant remains; `./scripts/check_agents_docs.sh` passes.

The authoritative, exhaustive list is
[LONG_SPEC §19](LONG_SPEC.md#19-definition-of-done).

---

## 17. Where to find the exact rules

| Topic | Short guide | Complete normative reference |
| --- | --- | --- |
| Purpose, baseline, design constitution | [§1–§2](#1-architecture-at-a-glance) | [LONG_SPEC §1–§3](LONG_SPEC.md#1-purpose-and-scope) |
| Architecture and layers | [§1](#1-architecture-at-a-glance) | [LONG_SPEC §4](LONG_SPEC.md#4-architecture-at-a-glance) |
| Configuration, features, data records, `CanMap` | [§4](#4-layer-0-robot-configuration-is-data) | [LONG_SPEC §5](LONG_SPEC.md#5-layer-0-robot-configuration-is-data) |
| IO, mechanism library, safety contracts, tuning | [§5](#5-layer-1-io-and-the-mechanism-library) | [LONG_SPEC §6](LONG_SPEC.md#6-layer-1-io-layer-hardened) |
| State machines, goals, context, tests | [§6](#6-layer-2-state-machines) | [LONG_SPEC §7](LONG_SPEC.md#7-layer-2-state-machine-framework) |
| Tick order, scheduler frame, caches, `RobotClock` | [§7](#7-layer-3-tick-orchestration) | [LONG_SPEC §8](LONG_SPEC.md#8-layer-3-explicit-tick-orchestration) |
| `SuperStructure`, `GameState`, shot math | [§8](#8-layer-4-coordination) | [LONG_SPEC §9](LONG_SPEC.md#9-layer-4-coordination) |
| Command factories, bindings, named commands | [§9](#9-layer-5-commands-and-bindings) | [LONG_SPEC §10](LONG_SPEC.md#10-layer-5-commands-and-bindings) |
| Drivetrain, vision policy, maple-sim | [§10](#10-layer-6-drivetrain-vision-and-simulation) | [LONG_SPEC §11](LONG_SPEC.md#11-layer-6-drivetrain-vision-pose) |
| BLine autos and chooser | [§11](#11-layer-7-autonomous) | [LONG_SPEC §12](LONG_SPEC.md#12-layer-7-autonomous) |
| Tests, SystemCheck, CI, architecture tests | [§12](#12-layer-8-verification) | [LONG_SPEC §13](LONG_SPEC.md#13-layer-8-verification) |
| Logging, alerts, loop timing, tunables | [§13](#13-layer-9-observability) | [LONG_SPEC §14](LONG_SPEC.md#14-layer-9-observability) |
| Geometry and data ownership | [§14](#14-geometry-and-data-ownership) | [LONG_SPEC §15](LONG_SPEC.md#15-geometry-one-source-of-truth) |
| Folder layout | [§15](#15-folder-layout) | [LONG_SPEC §16](LONG_SPEC.md#16-folder-layout) |
| Conventions and non-goals | — | [LONG_SPEC §17–§18](LONG_SPEC.md#17-conventions) |
| Definition of done | [§16](#16-definition-of-done-in-brief) | [LONG_SPEC §19](LONG_SPEC.md#19-definition-of-done) |
| Open questions | — | [LONG_SPEC §20](LONG_SPEC.md#20-open-questions) |
