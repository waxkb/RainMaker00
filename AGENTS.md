# AGENTS.md — FRC robot work under the RainMaker V2 architecture

This file is a **router, not a spec**: the rules that apply to every change, plus where to read the
rest. The one normative specification is `docs/architecture/LONG_SPEC.md` (the higher-level
companion is `docs/architecture/SHORT_SPEC.md`). Do not read either wholesale; read the named
sections.

## How to use this file

1. Classify the task with the routing table in §3 or with `docs/agents/index.md`.
2. Read that area's card: `docs/agents/cards/<area>.md` (300–900 words).
3. Open **only** the spec sections the card cites. Get anchors with
   `rg -n '^#{1,4} ' docs/architecture/LONG_SPEC.md`.
4. Stop when the card + cited sections answer the question. If they do not, say what is missing instead
   of inventing a requirement, limit or number.
5. Concrete numbers (gains, CAN IDs, travel limits, budgets, thresholds, tolerances) come from this
   robot's configuration records and calibration. Never copy one from another robot, a template
   default or a spec example without a cited source.

Reading the whole `docs/` or `templates/` tree is a failure mode, not thoroughness: the spec repeats
itself deliberately, and loading it all produces confident contradictions.

## 1. Design constitution

`architecture#3-design-constitution` defines six rules; every change is judged against them and
§13.6 tests enforce them. In short:

1. **One source of truth per fact** — ordering, geometry, robot configuration, state transitions are
   declared once and derived, never re-implemented.
2. **Data over branching** — a robot difference is a `Feature`, a `RobotConfig` or a table entry,
   never an `if (getRobotType() == …)` in shared code.
3. **No work where it cannot be tested** — anything computable from inputs and time must be
   computable without hardware or a scheduler.
4. **Fail loud, at startup** — unknown serial, duplicate CAN ID, missing baseline or path throws at
   init; never a silent fallback.
5. **Every declared thing is checked by something** — a state, baseline key, named command or log key
   has a test or assertion that fails when it drifts.
6. **Boring inside the loop** — no allocation, blocking, unbounded waiting, recursion or dynamic
   dispatch surprises in `periodic()`.

## 2. Retained baseline

`architecture#2-retained-baseline-contracts` lists what V2 does **not** change: the IO pattern
(`XxxIO` + `XxxIOInputs` + per-robot/Sim/Noop, and the shared `MotorIO` capability for
single-actuator mechanisms), the two-layer wanted/internal state system,
`ControlState.SUPERSTRUCTURE`/`INDEPENDENT`, `SuperStructure` as coordinator, subsystems owning
hardware, the command style, AdvantageKit logging/replay, simulation, and naming conventions. Do not
relearn or re-litigate them. Each `LONG_SPEC.md` section opens with a short **What's new** note for its V2 changes.

## 3. Routing table

| Task | Card | Minimum spec sections |
| --- | --- | --- |
| Robot config, serial selection, `Feature`, `CanMap`, robot data records, `MechanismConfig`, `MotorIO` adapters, Noop/Sim, strategy variants, geometry, `FieldConstants`, flipping | `config-io` | `architecture#5-layer-0-robot-configuration-is-data`, `architecture#robot-data-records`, `architecture#6-layer-1-io-layer-hardened`, `architecture#single-actuator-mechanism-library`, `architecture#mechanism-capability-contracts`, `architecture#15-geometry-one-source-of-truth` |
| State machine, `StateSpec`, mechanism goal states, transition events, tick order and the scheduler frame, `Tickable`, clock, logging, alerts | `framework-runtime` | `architecture#7-layer-2-state-machine-framework`, `architecture#mechanism-goal-states`, `architecture#8-layer-3-explicit-tick-orchestration`, `architecture#14-layer-9-observability` |
| Coordinator, `SuperStructure`, `GameState` hub/shift lookahead, shot math, grants, `ControlBus`, commands, bindings, named commands | `coordination-commands` | `architecture#9-layer-4-coordination`, `architecture#gamestate`, `architecture#shot-math-contract`, `architecture#10-layer-5-commands-and-bindings` |
| Drivetrain IO, swerve constants, vision acceptance policy, pose estimator, heading trust, BLine autos, chooser | `drive-vision-autos` | `architecture#11-layer-6-drivetrain-vision-pose`, `architecture#vision-acceptance-policy`, `architecture#12-layer-7-autonomous`, `architecture#15-geometry-one-source-of-truth` |
| Maple-sim simulation, `SimulatedArena`, `DrivetrainIOSim`, `SimConfig`, intake/projectiles, sim test | `drive-vision-autos` | `architecture#simulation-with-maple-sim`, `architecture#11-layer-6-drivetrain-vision-pose` |
| Tests, golden scenarios, SystemCheck baselines, named-command finiteness, CI gates, architecture tests, definition of done | `verification` | `architecture#13-layer-8-verification`, `architecture#133-systemcheck-gates`, `architecture#19-definition-of-done` |

## 4. Cross-cutting rules that bite in every change

- **One source of truth.** Execution order is only `TickOrder.ORDER` inside the fixed frame
  `beforeScheduler()` → `CommandScheduler.run()` → `afterScheduler()`; geometry is only
  `FieldConstants` + `AllianceFlipUtil` (+ the zone predicates in `PositionUtils`); robot differences
  are only `RobotConfig` + `Feature`; per-robot numbers are only that robot's data records; state
  transitions are only `StateMachine`/`StateSpec`.
- **No `getRobotType()` outside `frc.robot.config`.** Shared code asks
  `features().contains(Feature.X)`. Likewise no `WoodBotDrivetrain`/`CompBotDrivetrain`/
  `PracticeBotDrivetrain` import outside `config/`, and no `subsystems.*` import of `generated.*`.
- **`periodic()` is input refresh and logging only.** No state resolution, no output writes. The
  coordinator tick is the only place a mechanism's state machine ticks; a `Mechanism`'s `tick`
  honors `INDEPENDENT` and joins `ControlBus`/`TickOrder`.
- **Motor mechanisms are the shared library.** `MechanismConfig` + `MotorIO` + one of
  `RollerMechanism`/`FlywheelMechanism`/`PositionMechanism` (`frc.robot.lib.mechanism`); a `Goal` enum
  declares a rest goal and each goal is a `StateSpec`; `frc.robot.lib..` imports only `frc.robot.framework..` from robot code.
- **No `switch` on a state enum outside `framework/`.** Transitions are `StateSpec` data.
- **Every motion-commanding state declares a `timeout(...)`** — or `hold()` when it intentionally
  holds a setpoint/steady duty (the builder requires exactly one).
- **Numbers are data, behavior is contract.** Per-robot numbers live in the robot's data records
  (`RobotConfig.data()`); a control-strategy variant is data-selected; mechanism safety (jam, stall,
  debounce, fail-safe, soft limit) and vision acceptance are declared, tested policies; `GameState`
  and shot math are written contracts (§9, §11), never "unchanged" footnotes.
- **IO contains no logic.** `updateInputs` reads hardware/physics into `inputs`; `applyOutputs` only
  writes hardware. `updateInputs` is abstract on `MotorIO` and every `XxxIO`; `isNoop()` is not on IO.
  `REPLAY`/absent hardware use `MotorIONoop`; no `Notifier`/thread in sim IO.
- **Fail loud, never default.** Unknown serial, duplicate CAN ID, missing path, missing baseline set:
  throw or raise an `Alert` at startup.
- **Business logic never lives in a binding lambda.** It lives in `commands/XxxCommands`.
- **Every declared thing is checked.** A new state, command, log key or baseline needs its test or
  manifest assertion.
- **Autos are BLine-only.** No `com.pathplanner..` import or PathPlanner vendordep; BLine paths
  load through `PathManifest`, event triggers through `NamedCommandManifest`.
- **Maple-sim lives in simulation code only.** Imports belong in `*IOSim`, `config/SimConfig` and
  tests; `SimulatedArena` ticks once from `Robot.simulationPeriodic()`, never from `periodic()` or
  on a real robot. Keep WPILib mechanism physics, PhotonVision and AdvantageKit.

## 5. Small-change protocol (bugfixes, tuning, one-file patches)

Most bugfixes are **local**. Do not refactor toward the spec inside a bugfix.

1. Read the governing card's *Rules that bite* and *Checklist* only.
2. Reproduce with a test at the same layer: a pure test for a state-machine/coordinator decision, a
   sim test for control or mechanism behavior, a golden trace for an FSM divergence.
3. Fix the input, the policy or the configuration — **never** relax limits, guards, timeouts,
   validation or a test to make the robot pass. If the fix genuinely requires changing a spec
   invariant, stop and escalate; that is an architecture change.
4. Do not alter a logged name, unit or ordering silently: update the owning code, test and card
   citation in the same change.

## 6. Before you call it done

- [ ] Build, tests, format and the architecture tests pass (`architecture#135-ci-gates`).
- [ ] Every `Tickable` appears exactly once in `TickOrder.ORDER`; `TickOrderTest` passes.
- [ ] New states are `StateSpec`s with exactly one of `timeout(...)`/`hold()`, and a golden scenario
      covers them; mechanism goals declare a rest state and no nullable goal exists.
- [ ] Per-robot numbers came from that robot's data record; no setpoint literal entered a coordinator.
- [ ] The scheduler frame and per-cycle cache invalidation are unchanged; no cache outlives its cycle.
- [ ] A new log root is in `docs/LoggingOrganization.md`; a new baseline came from the generator script.
- [ ] New IO implementations have a `*IONoop` and a `*IOSim`, and no logic; `MotorIO` has
      `MotorIONoop` and every vendor adapter has a sim counterpart.
- [ ] New single-actuator mechanisms use `MechanismConfig` in the robot's `RobotData.mechanisms()` and
      `MotorIO`; no `XxxConfigs` class outside `config/`; every number came from the robot record.
- [ ] New CAN IDs/features go through `CanMap`/`validate()`; no `getRobotType()` outside `config/`.
- [ ] New named commands are registered in `commands/XxxCommands` through the manifest and pass the
      finiteness test; no `com.pathplanner..` import.
- [ ] Maple-sim simulation: vendordep installed, arena ticked only from `Robot.simulationPeriodic()`,
      no maple-sim imports outside sim IO/config/tests, and the sim auto test passes; mechanism
      physics step once per cycle from the injected clock with no background thread.
- [ ] Log keys derive from `logKey`; transitions are logged as events, not every cycle.
- [ ] No placeholder calibration, dead code or unused Noop/IO implementation is left behind.
- [ ] `./scripts/check_agents_docs.sh` passes.

The authoritative completion list is `architecture#19-definition-of-done`.

## 7. Where things are

| Path | Contents |
| --- | --- |
| `docs/architecture/LONG_SPEC.md` | The one normative V2 spec, read by section |
| `docs/architecture/SHORT_SPEC.md` | Shorter, higher-level guide to the same architecture |
| `docs/agents/index.md` | Task / path / keyword → card map |
| `docs/agents/cards/` | Five area cards (300–900 words each) |
| `docs/agents/README.md` | How the kit is maintained |
| `templates/` | `.java.template` skeletons; copy order in `templates/README.md` |
| `scripts/check_agents_docs.sh` | Validates budgets, citations, links and card coverage |
| `vendordeps/maple-sim.json` | Simulation-only vendordep (maple-sim); keep alongside WPILib/AdvantageKit vendordeps |
| `src/main/java/frc/robot/` | Robot code; folder layout is `architecture#16-folder-layout` |
| `src/test/java/frc/` | Tests; verification layout is `architecture#13-layer-8-verification` |
