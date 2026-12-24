# Card — Framework, tick order and observability

**Load when:** `StateMachine`, `StateSpec`, guards, timeouts, transition events, `TransitionContext`,
`Tickable`, `TickOrder`, `RobotClock`, `periodic()` scope, log keys, alerts, or loop timing is
involved.
**Governing spec:** [`architecture.md`](../../architecture/architecture.md) §8, §9, §15; also §4,
§12 (`### Simulation with maple-sim`) and §18.

## Read in this order

1. `architecture#4-design-constitution`.
2. `architecture#8-layer-2-state-machine-framework`.
3. `architecture#how-a-machine-is-written`, `architecture#framework-requirements`,
   `architecture#transitioncontext`.
4. `architecture#9-layer-3-explicit-tick-orchestration`,
   `architecture#why-keep-subsystembase`.
5. `architecture#15-layer-9-observability`.
6. `architecture#simulation-with-maple-sim` for the sim tick boundary (arena is not a `Tickable`).

## Rules that bite

- **`StateMachine<S>` is a plain object**, not a subsystem, and there is exactly one implementation.
- **Single-actuator mechanisms use the shared library.** `MechanismConfig` + `MotorIO` + one of
  `RollerMechanism` / `FlywheelMechanism` / `PositionMechanism` (`frc.robot.lib.mechanism`). A simple
  mechanism's `Goal` enum is its state enum: a declared rest goal (`STOW`/`OFF`/`IDLE`), one
  `StateSpec` per goal, `setGoal`/`stop` are `setWanted`. A multi-phase mechanism keeps a richer
  `StateMachine<XxxState>` and uses goals as setpoint sources. `HOMING` and `HOLD` are `StateSpec`s
  with data-driven thresholds.
- **Multi-phase mechanisms use the shared library too.** `Mechanism` is a `SubsystemBase`, `Tickable`
  on the `MECHANISMS` layer and `Controllable` (registered in `ControlBus`); its `tick(now)` is the
  only place its state machine resolves and IO is applied, and it returns early on `INDEPENDENT`.
- **`tick` is pure:** no hardware, no I/O, no scheduler, no allocation. It resolves `current` toward
  `wanted`, runs entry/exit actions, and enforces timeouts.
- **Every motion-commanding state declares `timeout(Duration, safeState)`**; an intentional
  indefinite hold (flywheel at setpoint, roller at steady duty) declares `hold()` instead. The builder
  requires **exactly one** of the two — no state builds without one.
- **The scheduler frame is part of the tick contract:** `Robot.robotPeriodic()` is
  `beforeScheduler()` → `CommandScheduler.run()` → `afterScheduler()`. Per-cycle caches (shot math,
  drivetrain state) are invalidated **once** at the top of `beforeScheduler()`; transition-event drain,
  deferred NetworkTables flushes (`_NoFlush` during the tick) and loop timing live in `afterScheduler()`.
  The scheduler boundary is not a `TickLayer`.
- **A stay condition is a declared `requires(Predicate)`**, not an `if` buried in an action.
- **Adding a state is adding one `StateSpec`.** The builder rejects unreachable states.
- **No `switch` on a state enum outside `framework/`.**
- **Transition events are logged on change**, not every cycle: from/to/wanted/reason/time.
- **`periodic()` only refreshes inputs and logs.** `Mechanism.periodic()` calls `io.updateInputs(inputs)`
  and `Logger.processInputs(logKey, inputs)` only; no state resolution, no output writes, no
  `DriverStation` reads. Output application lives in `tick(now)` (the `StateSpec`'s `onTick`/`onEnter`).
- **Execution order lives in `TickOrder.ORDER`** as a single list literal. It never depends on
  constructor line order.
- **The coordinator tick is the only place a mechanism's state machine ticks.** Grant-to-actuation
  latency is deterministically one cycle.
- **`SubsystemBase` is retained** for `requires()` semantics and scheduler interrupts, but does no
  state work in `periodic()`.
- **Logging has one prefix:** `logKey`. Keys derive from it; `Logger.processInputs(mech.logKey(),
  inputs)`; never hand-type a key prefix. The key hierarchy is documented once in
  `docs/LoggingOrganization.md` and updated by the change that adds a root; units in the key name;
  `Commands/<name>/Running` for decorated commands; vision logs rejection counts and rate; camera
  orientation writes use the non-flushing form during the tick and flush in `afterScheduler()`.
- **Silent failures alert:** unknown robot serial, unevaluated SystemCheck metrics, a vision camera
  dead for the configured window, loop overrun count, CAN utilization / brownout.
- **The clock and game phase are injected** through `RobotClock`/`GamePhase`, not read from
  `DriverStation` in several places.
- **The maple-sim arena is not a `Tickable`.** `SimulatedArena.getInstance().simulationPeriodic()` is
  called once per cycle from `Robot.simulationPeriodic()` (or `LoggedRobot.simulationPeriodic()`),
  never from `periodic()`/`robotPeriodic()` and never on a real robot. It adds no `TickLayer` and
  does not change `TickOrder`; keep default arena timings under AdvantageKit.
- **Simulation boundary:** mechanism physics (`MotorIOTalonFXSim`) advances inside `updateInputs` in
  sub-steps from the injected per-cycle `RobotClock` dt; no `Notifier`/thread in any sim IO; `REPLAY`
  and absent hardware use `MotorIONoop`.
- **Live tuning:** bounded `LoggedNetworkNumber` under `/Tuning/<Mechanism>/<Knob>`, gated by
  `Feature.TUNING`; gains/soft limits apply from a tuning command or `afterScheduler()`, never
  `periodic()`/tick; settled values move into the robot's `MechanismConfig`.

## Tests and evidence

`architecture#141-state-machine-framework-tests` requires `StateMachineTest` to cover a blocked
guard, a fired timeout, `setWanted` during `onEnter`, entry/exit ordering, builder rejection of an
unreachable state, `settled()`, and the event drain. `TickOrderTest` asserts `TickOrder.ORDER` equals
the expected sequence and that every constructed `Tickable` appears exactly once. Architecture tests
assert every `Tickable` is in the order and that no state-enum `switch` exists outside `framework/`.

## Checklist

- [ ] A new state is a `StateSpec` with exactly one of `timeout(...)` or `hold()`.
- [ ] A mechanism goal is a declared `Goal` enum value with a rest goal; no nullable goal, no switch.
- [ ] No state resolution or output write was added to `periodic()`; the mechanism's `tick` is the only
      place it resolves and applies IO, and `INDEPENDENT` returns early.
- [ ] Mechanism physics step from the injected clock with no background thread; `REPLAY`/absent
      hardware use `MotorIONoop`.
- [ ] A new tunable is bounded, keyed `/Tuning/<Mechanism>/...`, gated by `Feature.TUNING`, and no
      gain/soft-limit write was added to `periodic()`/tick.
- [ ] A new `Tickable` is added to `TickOrder.ORDER` and covered by `TickOrderTest`.
- [ ] No per-cycle cache survives the cycle; it is cleared once at the top of `beforeScheduler()`, not
      in a mechanism or command.
- [ ] Deferred NetworkTables writes (`_NoFlush`) were flushed in `afterScheduler()`.
- [ ] A new log root was added to `docs/LoggingOrganization.md`; tunables are `/Tuning/...`, bounded
      and replayable.
- [ ] The arena tick was not added to `periodic()`, `robotPeriodic()`, or a `Tickable`; it stays in
      `Robot.simulationPeriodic()` only.
- [ ] No `switch` on a state enum was added outside `framework/`.
- [ ] New log keys derive from `logKey`; transitions are events, not per-cycle logs.
- [ ] A new silent-failure mode raises an `Alert`.
- [ ] `StateMachineTest` and the architecture tests pass.
