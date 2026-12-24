# Card — Coordination and commands

**Load when:** `SuperStructure`, `GameState`, hub/shift logic, shot calculation, actuator grants,
`ControlBus`, `ControlState`, command factories, button bindings, the stop path, or named commands are
involved.
**Governing spec:** [`architecture.md`](../../architecture/architecture.md) §10, §11; also §5
(architecture at a glance), §12 (`### Simulation with maple-sim`), §15 and §18.

## Read in this order

1. `architecture#4-design-constitution`.
2. `architecture#5-architecture-at-a-glance`.
3. `architecture#10-layer-4-coordination`.
4. `architecture#11-layer-5-commands-and-bindings` and
   `architecture#named-command-finiteness-contract`.
5. `architecture#15-layer-9-observability` for the transition and game-state logging.

## Rules that bite

- **`SuperStructure` never reads a child's internal state** to decide its own transition. It reads the
  child's inputs struct or `settled()`.
- **`GameState` is a lookahead**, not a snapshot: it answers `hubActiveNow()` **and**
  `hubActiveAtShotLanding()` (match time minus time-of-flight minus feed delay), carries the shift
  phase, auto-winner alternation, grace windows, alliance (read once per cycle) and the dashboard
  countdown. The shooter gate and the dashboard read the same object; the shift schedule is one table
  in `RobotUtils`; unknown alliance/auto-winner/disabled ⇒ inactive (fail-safe).
- **Shot math has a written contract** (§10 `Shot math contract`): one `ShotCalculator` per target
  family (`hub`, `pass`) fed by that robot's `ShootingData`; `Shot(targetHeading, hoodAngle,
  flywheelSpeed, timeOfFlightSeconds, isValid)`; bounded shoot-on-the-move fixed point; distance
  clamped to that family's band; cache cleared once in `beforeScheduler()`; `isValid == false` means do
  not fire.
- **No setpoint literals in the coordinator.** Forced-shot setpoints, tolerances and durations come
  from the robot's data records; the pre-shot reverse and the "only `FIRING` feeds" rule are grants
  inside the relevant `StateSpec`.
- **Setpoint ownership is explicit:** a mechanism owns its setpoint; the coordinator supplies a
  setpoint source (`Supplier<Shot>`), resolved in the coordinator tick **before** the mechanism ticks.
- **No `switch` in `SuperStructure`.** Superstate resolution is a `StateMachine<SuperState>`.
- **`canShootToTarget` is a named `Predicate` on the shooting `StateSpec`**, not a callback handed to a
  child.
- **Hub gating applies to every state that can fire.** `cachedHubActive` defaults to
  `false` (fail-safe). Only `FIRING` feeds; `DISTURBED` does not.
- **`INDEPENDENT` is honored:** the coordinator skips the tick for those mechanisms **and** does not
  command their sensors.
- **`ControlState` propagates through a `ControlBus`** (one list of `Controllable`), not hand-written
  setter lines. `ControlBusTest` asserts every mechanism is registered. A `Mechanism` from
  `frc.robot.lib.mechanism` is `Controllable`/`Tickable` directly and returns early on `INDEPENDENT`.
- **Shadow states (`DEFENSE`, `X_OUT`, `EJECTING`) have a `StateSpec` or are removed** from the enum.
- **`GameState` is pure and single:** hub/shift facts are pure functions tested with a fake clock, and
  both consumers (shooter gate, dashboard) read the one cached instance.
- **Zone questions go to `PositionUtils`** (§16), never an inline rectangle test in a coordinator,
  command or calculator.
- **Command logic lives in `commands/XxxCommands` factories**, one per subsystem or concern. A
  single-actuator mechanism uses the library's standard command set (`setGoal`, `goToAndWait`,
  `runGoal`, `stop`, `runVoltage`, `home`); `goToAndWait` and `home` are bounded by the configured move
  timeout, and `runGoal`/`runVoltage` are never registered as named commands.
- **A binding lambda contains no business logic.** A binding may only call a factory or set a wanted
  state, and is guarded by `ControlState` at bind time.
- **`RobotContainer` is ≤150 lines:** assembly plus `driver.bind()`; split out `Bindings.java` if
  needed.
- **Every BLine event-trigger command is registered** through `registerNamedCommand(name, cmd)` into
  the manifest, from `commands/XxxCommands` — never from a mechanism or library constructor
  (`com.pathplanner..` does not appear anywhere).
- **One stop path:** `onDisable` calls `superStructure.stopAll()`; `SystemCheck` calls the same method.
- **Commands and the coordinator never import maple-sim.** Game-piece collection and launching are
  mechanism IO concerns inside `*IOSim`; the coordinator and command factories only set wanted
  states. `Robot.simulationPeriodic()` is the only arena tick.

## Tests and evidence

`ControlBusTest` proves every mechanism is registered. `GameState` needs unit tests for the hub/shift
functions. Every coordinator and FSM machine needs a golden test
(`architecture#142-state-machine-golden-tests`) that asserts its emitted `TransitionEvent` trace.
`architecture#144-named-command-finiteness` requires the manifest test: each named command is
scheduled in simulation with a fake clock and must reach `isFinished()` within a bound; a
non-terminating command must be declared `PERSISTENT`, and no auto may then use it.

## Checklist

- [ ] The coordinator reads inputs or `settled()`, never a child's internal state.
- [ ] A new grant lives in a `StateSpec`, not a callback or a setter line; no setpoint literal was
      added to the coordinator.
- [ ] A new setpoint is in that robot's data record, and the FSM's guard tolerances come from it.
- [ ] A new hub/shift rule is in `GameState` (pure, tested) and the dashboard still only reads it.
- [ ] A new mechanism is registered in `ControlBus` and has a guard for `INDEPENDENT`.
- [ ] Firing states all gate on hub activity; the default is inactive.
- [ ] A new command is a factory method; the binding only calls it or sets a wanted state.
- [ ] `RobotContainer` stayed within its line limit.
- [ ] A new named command is registered in `commands/XxxCommands` through `NamedCommandManifest` and
      passes the finiteness test, or is `PERSISTENT`; `goToAndWait`/`home` carry a configured timeout
      and `runGoal`/`runVoltage` are not registered.
- [ ] `stopAll()` is still the only stop implementation.
- [ ] No maple-sim import, arena tick, or game-piece type string lives in the coordinator or
      commands; intake/projectile simulation stays in `*IOSim`.
