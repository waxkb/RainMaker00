# Agent context index

Machine-friendly routing for the RainMaker V2 architecture. `AGENTS.md` is the always-loaded router;
this file and `cards/` are loaded on demand. **Nothing here is normative** — every requirement lives in
`docs/architecture/architecture.md`, and a card only tells you which section to read.

## Entry point 1 — you know what you are doing

| Task | Card | Start with |
| --- | --- | --- |
| Robot config, serial selection, `Feature` flags | `config-io` | `architecture#6-layer-0-robot-configuration-is-data` |
| CAN ID map, duplicate validation | `config-io` | `architecture#canmap` |
| New IO interface, Sim/Noop adapter, `updateInputs` | `config-io` | `architecture#7-layer-1-io-layer-hardened` |
| `MechanismConfig`, `MotorIO`, mechanism I/O adapters | `config-io` | `architecture#single-actuator-mechanism-library` |
| Mechanism class, goal enum, goal `StateSpec`, homing | `framework-runtime` | `architecture#mechanism-goal-states` |
| Where a constant/geometry value belongs | `config-io` | `architecture#16-geometry-one-source-of-truth` |
| `StateMachine`, `StateSpec`, guards, timeouts, transitions | `framework-runtime` | `architecture#8-layer-2-state-machine-framework` |
| Execution order, `Tickable`, `RobotClock`, `periodic()` | `framework-runtime` | `architecture#9-layer-3-explicit-tick-orchestration` |
| Log keys, transition events, alerts, loop timing | `framework-runtime` | `architecture#15-layer-9-observability` |
| `SuperStructure`, `GameState`, hub/shift gating, shot math | `coordination-commands` | `architecture#10-layer-4-coordination` |
| Commands, bindings, named commands, stop path | `coordination-commands` | `architecture#11-layer-5-commands-and-bindings` |
| Drivetrain IO, swerve constants, pose estimator, vision trust | `drive-vision-autos` | `architecture#12-layer-6-drivetrain-vision-pose` |
| Maple-sim simulation, `SimulatedArena` tick, `DrivetrainIOSim`, `SimConfig`, intake/projectiles | `drive-vision-autos` | `architecture#simulation-with-maple-sim` |
| BLine autos, chooser, path manifests | `drive-vision-autos` | `architecture#13-layer-7-autonomous` |
| Writing tests, golden traces, SystemCheck, CI gates | `verification` | `architecture#14-layer-8-verification` |
| Is this change done? | `verification` | `architecture#20-definition-of-done` |

## Entry point 2 — you know which files you are touching

| Path you are changing | Card |
| --- | --- |
| `src/main/java/frc/robot/config/**` | `config-io` |
| `.../subsystems/**/…IO*.java`, any `*IOInputs` (sensor/vision) | `config-io` |
| `.../lib/mechanism/**`, `.../lib/util/LoggedTunableNumber.java` | `config-io` |
| `.../subsystems/**/Xxx.java` (single-actuator mechanism, goal enum) | `framework-runtime` |
| `.../utils/FieldConstants.java`, `.../utils/AllianceFlipUtil.java`, `.../utils/RobotUtils.java` | `config-io` |
| `.../framework/**` (`StateMachine`, `StateSpec`, `Tickable`, `TickOrder`, `RobotClock`, `ControlBus`) | `framework-runtime` |
| `.../coordination/**`, `.../commands/**`, `RobotContainer` bindings | `coordination-commands` |
| `.../drivetrain/**`, `.../subsystems/Vision/**`, `.../autos/**`, `deploy/autos/**` | `drive-vision-autos` |
| `.../config/SimConfig.java` | `config-io` |
| `.../drivetrain/DrivetrainIOSim.java`, `.../subsystems/**/*IOSim.java`, `vendordeps/maple-sim.json` | `drive-vision-autos` |
| `src/test/**`, `src/test/java/frc/scenarios/**`, CI configuration | `verification` |
| `docs/agents/**`, `AGENTS.md`, `scripts/check_agents_docs.sh` | `verification` (kit budgets), otherwise the card the changed text routes to |

If your change spans two rows, read both cards; they are each under 900 words.

## Entry point 3 — you know the rule you are looking for

| Keyword | Where it lives |
| --- | --- |
| one source of truth, data over branching | `architecture#4-design-constitution` |
| what V2 keeps from V1 | `architecture#2-retained-baseline-contracts` |
| V1 name → V2 name | `architecture#3-v1-v2-terminology` |
| `getRobotType`, `Feature`, robot differences | `architecture#6-layer-0-robot-configuration-is-data` |
| duplicate CAN ID, unknown serial, startup failure | `architecture#6-layer-0-robot-configuration-is-data`, `architecture#canmap` |
| `isNoop`, abstract `updateInputs`, IO logic | `architecture#the-io-invariant` |
| `MechanismConfig`, `MotorIO`, `MotorIONoop`, mechanism units, goal enum, homing | `architecture#single-actuator-mechanism-library`, `architecture#mechanism-goal-states` |
| state machine, `StateSpec`, guard, timeout, unreachable state | `architecture#framework-requirements` |
| `TransitionContext`, typed snapshot, golden replay | `architecture#transitioncontext` |
| tick order, one-cycle latency, `periodic()` scope | `architecture#9-layer-3-explicit-tick-orchestration` |
| scheduler frame, `beforeScheduler`/`afterScheduler`, per-cycle cache, NT flush | `architecture#9-layer-3-explicit-tick-orchestration` |
| `SuperStructure` size, coordinator read-back | `architecture#10-layer-4-coordination` |
| `cachedHubActive`, `DISTURBED`, `INDEPENDENT`, `ControlBus` | `architecture#10-layer-4-coordination` |
| hub lookahead, hub active at shot landing, shift phase, grace window | `architecture#gamestate` |
| shot math, `ShootingData`, `isValid`, shoot-on-the-move, shot cache | `architecture#shot-math-contract` |
| per-robot data records, shot tables, swerve limits, transforms | `architecture#robot-data-records` |
| control-strategy variant, bang-bang flywheel, one IO interface | `architecture#7-layer-1-io-layer-hardened` |
| jam, stall backoff, debounce, hysteresis, soft limit, disconnect fail-safe | `architecture#mechanism-capability-contracts` |
| live tuning, `LoggedNetworkNumber`, `/Tuning` | `architecture#live-tuning` |
| vision rejection, MegaTag2, camera capability, std-dev tables | `architecture#vision-acceptance-policy` |
| binding lambda, `RobotContainer` size, one stop path | `architecture#11-layer-5-commands-and-bindings` |
| named command that never finishes | `architecture#named-command-finiteness-contract` |
| swerve constants, `TunerConstants`, `DrivetrainIO` | `architecture#12-layer-6-drivetrain-vision-pose` |
| rotation std dev, dead camera alert, tag pose | `architecture#12-layer-6-drivetrain-vision-pose` |
| maple-sim, `SimulatedArena`, `DrivetrainIOSim`, `SimConfig`, game pieces, arena tick | `architecture#simulation-with-maple-sim` |
| broken auto, chooser selection, `shootAtHub` twice | `architecture#13-layer-7-autonomous` |
| `StateMachineTest`, golden traces | `architecture#141-state-machine-framework-tests`, `architecture#142-state-machine-golden-tests` |
| SystemCheck typed keys, unevaluated metrics | `architecture#143-systemcheck-gates` |
| CI gates, coverage ratchet, sim auto | `architecture#145-ci-gates` |
| maple-sim import boundary, arena tick location | `architecture#146-architecture-tests` |
| architecture tests (imports, switches, log keys) | `architecture#146-architecture-tests` |
| folder layout | `architecture#17-folder-layout` |
| conventions, dead-code sweep | `architecture#18-conventions` |
| open questions | `architecture#21-open-questions` |

## Resolving a citation

`architecture#8-layer-2-state-machine-framework` means: file `docs/architecture/architecture.md`,
heading whose slug is `8-layer-2-state-machine-framework`.

```bash
spec=docs/architecture/architecture.md
rg -n '^#{1,4} ' "$spec"                          # find the heading line
rg -n -A 40 '^## 8\.' "$spec"                     # read that section
```

`scripts/check_agents_docs.sh` verifies that every `architecture#<slug>` citation in this directory still
resolves and that no file has grown past its budget.
