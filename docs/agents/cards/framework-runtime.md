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
   `architecture#transitioncontext`, `architecture#migration-mechanics`.
4. `architecture#9-layer-3-explicit-tick-orchestration`,
   `architecture#why-keep-subsystembase`.
5. `architecture#15-layer-9-observability`.
6. `architecture#simulation-with-maple-sim` for the sim tick boundary (arena is not a `Tickable`).

## Rules that bite

- **`StateMachine<S>` is a plain object**, not a subsystem, and there is exactly one implementation.
- **`tick` is pure:** no hardware, no I/O, no scheduler, no allocation. It resolves `current` toward
  `wanted`, runs entry/exit actions, and enforces timeouts.
- **Every motion-commanding state declares `timeout(Duration, safeState)`.** The builder enforces it.
- **A stay condition is a declared `requires(Predicate)`**, not an `if` buried in an action.
- **Adding a state is adding one `StateSpec`.** The builder rejects unreachable states.
- **No `switch` on a state enum outside `framework/`.**
- **Transition events are logged on change**, not every cycle: from/to/wanted/reason/time.
- **`periodic()` only refreshes inputs and logs.** It calls `io.updateInputs(inputs)` and logging only;
  no state resolution and no output writes.
- **Execution order lives in `TickOrder.ORDER`** as a single list literal. It never depends on
  constructor line order.
- **The coordinator tick is the only place a mechanism's state machine ticks.** Grant-to-actuation
  latency is deterministically one cycle.
- **`SubsystemBase` is retained** for `requires()` semantics and scheduler interrupts, but does no
  state work in `periodic()`.
- **Logging has one prefix:** `logKey`. Keys derive from it; `Logger.processInputs(mech.logKey(),
  inputs)`; never hand-type a key prefix.
- **Silent failures alert:** unknown robot serial, unevaluated SystemCheck metrics, a vision camera
  dead for the configured window, loop overrun count, CAN utilization / brownout.
- **The clock and game phase are injected** through `RobotClock`/`GamePhase`, not read from
  `DriverStation` in several places.
- **The maple-sim arena is not a `Tickable`.** `SimulatedArena.getInstance().simulationPeriodic()` is
  called once per cycle from `Robot.simulationPeriodic()` (or `LoggedRobot.simulationPeriodic()`),
  never from `periodic()`/`robotPeriodic()` and never on a real robot. It adds no `TickLayer` and
  does not change `TickOrder`; keep default arena timings under AdvantageKit.

## Tests and evidence

`architecture#141-state-machine-framework-tests` requires `StateMachineTest` to cover a blocked
guard, a fired timeout, `setWanted` during `onEnter`, entry/exit ordering, builder rejection of an
unreachable state, `settled()`, and the event drain. `TickOrderTest` asserts `TickOrder.ORDER` equals
the expected sequence and that every constructed `Tickable` appears exactly once. Architecture tests
assert every `Tickable` is in the order and that no state-enum `switch` exists outside `framework/`.

## Checklist

- [ ] A new state is a `StateSpec`; a motion state has a timeout.
- [ ] No state resolution or output write was added to `periodic()`.
- [ ] A new `Tickable` is added to `TickOrder.ORDER` and covered by `TickOrderTest`.
- [ ] The arena tick was not added to `periodic()`, `robotPeriodic()`, or a `Tickable`; it stays in
      `Robot.simulationPeriodic()` only.
- [ ] No `switch` on a state enum was added outside `framework/`.
- [ ] New log keys derive from `logKey`; transitions are events, not per-cycle logs.
- [ ] A new silent-failure mode raises an `Alert`.
- [ ] `StateMachineTest` and the architecture tests pass.
