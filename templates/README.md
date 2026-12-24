# RainMaker V2 templates

Copy-ready skeletons for implementing the Architecture V2 spec in a robot repository. The single
normative source is [`docs/architecture/architecture.md`](../docs/architecture/architecture.md);
these files are **starting points**, not a second spec. If a template and a spec section disagree,
the spec wins and the template is wrong.

Templates exist for the things a robot repo repeatedly creates:

- the framework layer (built once per repo);
- a new robot config and its data;
- the mechanism library (vendored once) and a new mechanism (config record + Goal enum + state
  machine), plus the sensor/vision IO slice;
- coordination machines, game facts, commands, and manifests;
- drivetrain/vision boundaries and checked geometry;
- the maple-sim simulation layer (drivetrain/arena config, game-piece sim, sim-auto test);
- SystemCheck keys and the verification templates the spec requires.

Templates deliberately contain **no robot calibration or tuning numbers**. Every concrete number
(CAN ID, gain, limit, timeout, threshold, tolerance) must come from that robot's configuration
record or calibration run. Do not copy one from this repo, a template default, or another robot.

## Placeholder convention

| Token | Replace with | Example |
| --- | --- | --- |
| `Xxx` | PascalCase name (mechanism, machine, or robot in `*Config` templates); also used in package names | `HopperRoller`, `ShooterFSM`, `CompBotConfig` |
| `xxx` | camelCase name segment (fields, keys, manifest names) | `hopperRoller`, `shooter` |
| `XxxState` / `XxxFSMState` | the mechanism / coordinator state enum name | `HopperRollerState` |
| `/* configured ... */` | a value sourced from the robot config record or calibration | `/* configured CAN ID */` |
| `GUIDE:` | instructions to adapt; remove once the file is real | — |
| `TODO` | unfinished implementation — not shippable as a placeholder default | — |

Every `.java.template` begins with a header stating its target path, governing spec section, and
what to adapt. Copy the file to its target path and drop `.template`; then replace `Xxx`/`xxx` and
delete the header before review.

## Copy order

### 0 — Framework (once)

Implement the framework before any mechanism uses it, and write `StateMachineTest` first. The
`framework/` skeletons are contract shells: the public API is specified, the resolution/validation
bodies are `TODO`s proven by tests.

```text
framework/StateMachine.java.template   -> src/main/java/frc/robot/framework/StateMachine.java
framework/StateSpec.java.template      -> src/main/java/frc/robot/framework/StateSpec.java
framework/TransitionEvent.java.template -> src/main/java/frc/robot/framework/TransitionEvent.java
framework/TransitionContext.java.template -> src/main/java/frc/robot/framework/TransitionContext.java
framework/GamePhase.java.template      -> src/main/java/frc/robot/framework/GamePhase.java
framework/Feature.java.template        -> src/main/java/frc/robot/framework/Feature.java
framework/ControlState.java.template   -> src/main/java/frc/robot/framework/ControlState.java
framework/Controllable.java.template   -> src/main/java/frc/robot/framework/Controllable.java
framework/ControlBus.java.template     -> src/main/java/frc/robot/framework/ControlBus.java
framework/Tickable.java.template       -> src/main/java/frc/robot/framework/Tickable.java
framework/TickLayer.java.template      -> src/main/java/frc/robot/framework/TickLayer.java
framework/TickOrder.java.template      -> src/main/java/frc/robot/framework/TickOrder.java
framework/RobotClock.java.template     -> src/main/java/frc/robot/framework/RobotClock.java
```

Governing spec: §8 (Layer 2), §9 (Layer 3), §14.1. Then copy
`tests/framework/StateMachineTest.java.template` and `TickOrderTest.java.template`.

> If an existing repo already keeps `ControlState` under `frc.robot.subsystems`, keep it there and
> update the imports; the retained value names `SUPERSTRUCTURE`/`INDEPENDENT` do not change.

### 1 — New robot configuration

```text
config/RobotType.java.template     -> src/main/java/frc/robot/config/RobotType.java  (once)
config/RobotConfig.java.template   -> src/main/java/frc/robot/config/RobotConfig.java (once)
config/RobotData.java.template     -> src/main/java/frc/robot/config/RobotData.java   (once)
config/CanMap.java.template        -> src/main/java/frc/robot/config/CanMap.java      (once)
config/XxxConfig.java.template     -> src/main/java/frc/robot/config/<Robot>Config.java
config/RobotConfigs.java.template  -> src/main/java/frc/robot/config/RobotConfigs.java (once)
```

Adding a robot is **one new `*Config.java` plus one line in `RobotConfigs`**. Every config builds
every mechanism; absent hardware gets `MotorIONoop` (motor mechanism) or `XxxIONoop` (sensor/vision).
`validate()` and `RobotConfigs.select()` fail loud. Per-robot numbers live in that robot's
`RobotData` records (`DrivetrainData`, `ShootingData`, `Mechanisms`), reached through
`RobotConfig.data()` — no nested `Constants.<Robot>Constants` classes and no robot-type-switched
getters. Empty/placeholder tables and incomplete `MechanismConfig`s fail construction. Governing
spec: §6 (`architecture#robot-data-records`).

### 2 — Mechanism library and a new mechanism

Vendor the mechanism library once, then each single-actuator mechanism is a `MechanismConfig`
record in `config/` plus a tiny `Mechanism<Goal>` class:

```text
lib/mechanism/MechanismConfig.java.template    -> .../lib/mechanism/MechanismConfig.java   (once)
lib/mechanism/Mechanism.java.template          -> .../lib/mechanism/Mechanism.java          (once)
lib/mechanism/MotorIO.java.template            -> .../lib/mechanism/MotorIO.java            (once)
lib/mechanism/MotorIONoop.java.template        -> .../lib/mechanism/MotorIONoop.java        (once)
lib/mechanism/MotorIOTalonFX.java.template     -> .../lib/mechanism/MotorIOTalonFX.java     (once)
lib/mechanism/MotorIOTalonFXSim.java.template  -> .../lib/mechanism/MotorIOTalonFXSim.java  (once)
lib/mechanism/RollerMechanism.java.template    -> .../lib/mechanism/RollerMechanism.java    (once)
lib/mechanism/FlywheelMechanism.java.template  -> .../lib/mechanism/FlywheelMechanism.java  (once)
lib/mechanism/PositionMechanism.java.template  -> .../lib/mechanism/PositionMechanism.java  (once)
lib/util/LoggedTunableNumber.java.template     -> .../lib/util/LoggedTunableNumber.java     (once)

subsystems/Xxx.java.template                   -> .../subsystems/Xxx/Xxx.java        (thin Mechanism<Goal>)
subsystems/XxxContext.java.template            -> .../subsystems/Xxx/XxxContext.java (rich multi-phase FSM only)
```

Every per-robot number for a single-actuator mechanism lives in that robot's `MechanismConfig`
under `RobotData.mechanisms()`: CAN IDs/bus/followers (IDs through `CanMap`), gearing,
`rotations()`/`degrees()`/`meters(drumDiameter)`, gains, Motion Magic, soft limits, tolerances,
settle time, move timeout, homing voltage/position/timeout/stall, goal values and their tuning
ranges, and the sim plant. `MechanismConfig.build()` throws naming any field the chosen type still
needs — no sample defaults. Pick the base: `RollerMechanism` (volts), `FlywheelMechanism` (units/s),
`PositionMechanism` (position units, homing). A mechanism with several control phases (bang-bang
flywheel spinup/hold/underspeed, intake interlock) keeps its own `StateMachine<XxxState>` and
`XxxContext` and uses goals as setpoint sources.

Rules baked into the templates (spec §7–§9): `updateInputs` is abstract on `MotorIO` and every
`XxxIO`; no `isNoop()`; no logic or clamping in IO; `periodic()` only refreshes inputs and logs
(`Logger.processInputs(logKey, inputs)`); the mechanism's `tick(now)` ticks its `StateMachine`,
applies the resolved state's IO, honors `ControlState.INDEPENDENT`, and is registered in
`ControlBus` and `TickOrder`; transitions are logged as events in `afterScheduler()`; a `Goal` enum
declares a rest goal and which goals are steady, with every goal's value in the robot's config
record (no nullable goal); every goal `StateSpec` declares exactly one of `timeout(...)` / `hold()`;
homing and hold are `StateSpec`s with thresholds from the config record.

**Sensor and multi-actuator mechanisms** keep the per-mechanism IO slice:

```text
subsystems/SensorXxxIO.java.template            -> .../subsystems/SensorXxx/SensorXxxIO.java
subsystems/SensorXxxIOHardware.java.template    -> .../subsystems/SensorXxx/SensorXxxIOHardware.java
subsystems/SensorXxxIOSim.java.template         -> .../subsystems/SensorXxx/SensorXxxIOSim.java
subsystems/SensorXxxIONoop.java.template        -> .../subsystems/SensorXxx/SensorXxxIONoop.java
```

**Control-strategy variants** (spec §7): a second IO implementation (e.g. bang-bang flywheel) is
selected by a `Feature` flag or a robot-data field, never an `if` inside the mechanism/FSM. Strategy
facts the FSM needs (`bangBang` oscillation tolerance) come in through the injected record. Delete
variants nothing selects.

**Mechanism capability contracts** (spec §7 `architecture#mechanism-capability-contracts`): jam
detection with bounded retries, stall backoff, homing, debounced edges, disconnect fail-safe to the
safe direction, soft-limit smoothing, fixed-size multi-motor inputs — each a declared StateSpec/data
fact with a test.

**Named commands** are registered in `commands/XxxCommands` through `NamedCommandManifest` (never in
the mechanism or library, never PathPlanner); `goToAndWait` and `home` carry the configured move
timeout, and `runGoal`/`runVoltage` are not named commands. **Tuning** is bounded
`LoggedNetworkNumber` under `/Tuning/<Mechanism>/...`, gated by `Feature.TUNING`; gain/soft-limit
writes apply from a tuning command or `afterScheduler()`, never `periodic()`/tick; settled values
move into the robot's `MechanismConfig`.

### 3 — Coordination, game facts, commands

```text
coordination/XxxFSM.java.template      -> src/main/java/frc/robot/coordination/XxxFSM.java
coordination/GameState.java.template   -> src/main/java/frc/robot/coordination/GameState.java (once)
coordination/SuperStructure.java.template -> src/main/java/frc/robot/coordination/SuperStructure.java
commands/XxxCommands.java.template     -> src/main/java/frc/robot/commands/XxxCommands.java
```

`SuperStructure` target ≤150 lines, no `switch` on a state enum, no concrete `subsystems.*`
imports, and one stop path (`stopAll()`). `GameState` is the one pure hub/shift implementation: it
answers `hubActiveNow()` and the lookahead `hubActiveAtShotLanding()` (match time minus time of flight
minus feed delay), carries the shift phase, auto-winner alternation, grace windows and the dashboard
countdown; unknown alliance/auto-winner ⇒ inactive. `ShotCalculator` has a written contract (§10
`architecture#shot-math-contract`): one calculator per target family (`hub`, `pass`) fed by the robot's
`ShootingData`, `Shot(targetHeading, hoodAngle, flywheelSpeed, timeOfFlight, isValid)`, bounded
shoot-on-the-move fixed point, distance clamped to the family band, per-cycle cache cleared in
`beforeScheduler()`. Business logic lives in `commands/XxxCommands`; bindings only call a factory or
set a wanted state. No setpoint literals in the coordinator — values come from `RobotData`. Governing
spec: §10, §11.

### 4 — Drivetrain, vision, geometry, maple-sim

```text
config/SimConfig.java.template             -> src/main/java/frc/robot/config/SimConfig.java
drivetrain/DrivetrainIO.java.template     -> src/main/java/frc/robot/drivetrain/DrivetrainIO.java
drivetrain/DrivetrainIONoop.java.template -> src/main/java/frc/robot/drivetrain/DrivetrainIONoop.java
drivetrain/DrivetrainIOSim.java.template  -> src/main/java/frc/robot/drivetrain/DrivetrainIOSim.java
subsystems/Vision/VisionIO.java.template  -> .../subsystems/Vision/VisionIO.java
subsystems/Vision/VisionIONoop.java.template -> .../subsystems/Vision/VisionIONoop.java
subsystems/Vision/VisionMeasurement.java.template -> .../subsystems/Vision/VisionMeasurement.java
utils/FieldConstants.java.template        -> .../utils/FieldConstants.java
```

Maple-sim is installed as `vendordeps/maple-sim.json` from the upstream vendordep URL; it layers
alongside WPILib simulation and AdvantageKit, keeping WPILib mechanism plants (`SingleJointedArmSim`,
`ElevatorSim`, `DCMotorSim`, `FlywheelSim`) and PhotonVision simulation. `config/SimConfig` builds the robot's
`DriveTrainSimulationConfig` once with neutral swerve data and returns `DrivetrainIOSim`;
`DrivetrainIOSim` registers one `SelfControlledSwerveDriveSimulation` with `SimulatedArena` and
exposes the sim controls. `Robot.simulationPeriodic()` is the one arena tick (never in
`periodic()`/`robotPeriodic()`, never on a real robot):

```java
@Override
public void simulationPeriodic() {
  SimulatedArena.getInstance().simulationPeriodic();
}
```

Mechanism physics (motor mechanisms) lives in `MotorIOTalonFXSim`: it selects the WPILib plant
from the `MechanismConfig`, keeps the real TalonFX onboard closed loop, and steps the model inside
`updateInputs` in sub-steps from the injected per-cycle `RobotClock` dt — no `Notifier`/thread. An
intake/projectile game-piece simulation lives in the owning `*IOSim` (see the GUIDE in
`subsystems/SensorXxxIOSim.java.template`), and `resetFieldForAuto()` runs at auto init. `REPLAY`
and absent hardware use `MotorIONoop`/`SensorXxxIONoop`; replay constructs no hardware. Maple-sim
imports stay in `*IOSim`, `config/SimConfig`, and tests.

The real drivetrain hardware adapter (`DrivetrainIOTalonFX`) and per-camera `VisionIO`
implementations follow the vendor wiring in the reference project; generated swerve constants are
neutral data, never a superclass to extend. `VisionIONoop` is required so a vision-less robot config
is expressible without nulls. The **vision acceptance policy** is a tested, declared policy in
`Vision` (MegaTag2-class seeded estimate only; reject no-estimate / zero-tags / over-rate /
heading-disagrees-with-gyro / out-of-field with named thresholds; count and log rejections; std dev
from distance and heading tables; camera capability on `VisionIO`, vendor helpers confined to the
adapter; placeholder sim camera config fails loud). All flips stay in `AllianceFlipUtil` (retained
from the reference; the only flip implementation); `FieldMirroringUtils` is only an arena-boundary
conversion. Checked tag lookups throw at class init and are covered by a tag test; `FieldConstants`
owns the season element geometry and `PositionUtils` the zone predicates. Governing spec: §12
(including `Simulation with maple-sim`, `architecture#vision-acceptance-policy`), §16.

### 5 — Autonomous manifests

```text
autos/PathManifest.java.template          -> .../autos/PathManifest.java
autos/NamedCommandManifest.java.template  -> .../autos/NamedCommandManifest.java
autos/NamedAutoWithPose.java.template     -> .../autos/NamedAutoWithPose.java
```

BLine is the only path library (install the `BLine-Lib` vendordep; there is no PathPlanner vendordep
or import). Path files live in `src/main/deploy/autos/paths/*.json`; path names come from
`PathManifest`, never string concatenation. Broken autos are excluded from the chooser with an
`Alert`; `"!!!NO PATH!!!"` is never a chooser entry. `autoStartingPoses` derives only from
`NamedAutoWithPose.startingPose`. Every command a BLine path event trigger can invoke goes through
`registerNamedCommand`, and a non-terminating command is explicitly `PERSISTENT`. Governing spec:
§11, §13.

### 6 — SystemCheck keys

```text
SystemCheck/StepId.java.template   -> src/main/java/frc/robot/SystemCheck/StepId.java
SystemCheck/MetricId.java.template -> src/main/java/frc/robot/SystemCheck/MetricId.java
```

Baseline keys are enums, never raw strings; the key-set test is mandatory. Unevaluated metrics raise
a Driver Station alert. The table itself is **generated** by `scripts/build_system_check_baselines.py`
from `.wpilog` `CAPTURE` runs (last completed run per log; min runs per metric, range margin fraction,
percentile bounds, outlier trim, unit-aware margin floors) into `SystemCheckBaselines.java` — excluded
from formatting, never hand-edited. The generator must emit enum-keyed tables. Log fetching is a
script; both are tested in `scripts/tests/`. Governing spec: §14.3 (`architecture#143-systemcheck-gates`).

### 7 — Verification templates

```text
tests/framework/StateMachineTest.java.template    -> src/test/java/frc/framework/StateMachineTest.java
tests/framework/TickOrderTest.java.template       -> src/test/java/frc/framework/TickOrderTest.java
tests/coordination/XxxFSMGoldenTest.java.template -> src/test/java/frc/coordination/XxxFSMGoldenTest.java
tests/coordination/GameStateTest.java.template    -> src/test/java/frc/coordination/GameStateTest.java
tests/architecture/ArchitectureTest.java.template -> src/test/java/frc/architecture/ArchitectureTest.java
tests/SimulationAutoTest.java.template            -> src/test/java/frc/SimulationAutoTest.java
tests/MechanismSimTest.java.template              -> src/test/java/frc/MechanismSimTest.java
tests/NamedCommandFinitenessTest.java.template    -> src/test/java/frc/NamedCommandFinitenessTest.java
tests/SystemCheckKeySetTest.java.template         -> src/test/java/frc/SystemCheckKeySetTest.java
scenarios/xxx_fsm.txt.template                    -> src/test/java/frc/scenarios/xxx_fsm.txt
```

Every state machine gets a golden trace (including each mechanism's goal machine); `MechanismSimTest`
is a stepped, fake-clock, headless test of goals, homing, stall and disconnect; every test in
§14.1–§14.6 is a gate, not a log line. The architecture tests read sources/bytecode and enforce the
constitution (including the mechanism library's import boundary, abstract `updateInputs`, no
threads in sim IO, `MechanismConfig` built only in `config/`, and no configurator writes in
`periodic()`/tick). Governing spec: §14, §20.

## Template map (what checks what)

| Template | Governing spec | Verified by |
| --- | --- | --- |
| `framework/StateMachine`, `StateSpec`, `TransitionEvent`, `TransitionContext` | §8, §14.1 | `StateMachineTest` |
| `framework/Tickable`, `TickLayer`, `TickOrder`, `RobotClock` | §9 | `TickOrderTest`, architecture tests |
| `framework/Feature`, `ControlState`, `Controllable`, `ControlBus` | §6, §10 | `ControlBusTest`, architecture tests |
| `config/RobotData`, `config/*` | §6 (`architecture#robot-data-records`) | uncalibrated value fails construction, architecture tests |
| `config/SimConfig` | §6, §12 | `CanMap.validate()` at startup, architecture tests |
| `lib/mechanism/*`, `lib/util/LoggedTunableNumber` | §7 (`architecture#single-actuator-mechanism-library`), §15 | architecture tests (import boundary, abstract `updateInputs`, no sim threads), `MechanismSimTest`, config-validation tests |
| `subsystems/Xxx` (mechanism) | §7–§9 (`architecture#mechanism-goal-states`) | goal golden trace, `MechanismSimTest`, `ControlBusTest`, `TickOrderTest` |
| `subsystems/SensorXxxIO*` | §7–§9 | IO-shape architecture assertions |
| `coordination/XxxFSM`, `SuperStructure` | §8, §10 | golden traces, `ControlBusTest` |
| `coordination/GameState` | §10, §16 | `GameStateTest` |
| `commands/XxxCommands` | §11 | `NamedCommandFinitenessTest` |
| `autos/*Manifest`, `NamedAutoWithPose` | §13 | `NamedCommandFinitenessTest`, chooser test |
| `drivetrain/*`, `subsystems/Vision/*` | §12 (`architecture#vision-acceptance-policy`) | vision rejection and std-dev tests, architecture import assertions |
| `tests/SimulationAutoTest` | §12, §14.5 | CI sim gate (named auto ≥ 1 m, fails hard) |
| `SystemCheck/StepId`, `MetricId` | §14.3 | `SystemCheckKeySetTest` |
| `utils/FieldConstants` | §12, §16 | tag-pose/geometry consistency test |
| `tests/*` | §14 | CI gates (§14.5) |

## Deliberately not templated

The spec keeps these from the existing reference code; there is nothing new to skeleton:
`ShotCalculator` (it has a written contract in §10 but its equations stay in the reference),
`PositionUtils`, `AllianceFlipUtil`, `AutoChooser` (fix in place), the existing `SystemCheck` runner,
and retained vendor wiring (`TalonFX`/`SparkFlex`/PhotonVision setup) beyond the IO contracts. The
mechanism library templates (`lib/mechanism/*`, `lib/util/LoggedTunableNumber`) carry the contract
shells for the vendored copy; keep the upstream commit and any local delta in a repo note. Season
geometry (`FieldConstants` values), per-camera adapters, and `BLine` path generation stay in their
existing owner files, not in this template tree. The maple-sim vendordep JSON
(`vendordeps/maple-sim.json`, installed from upstream) and season game-piece subclasses stay in the
robot repo's own configuration/wiring. The scheduler frame (`beforeScheduler()` → `CommandScheduler.run()`
→ `afterScheduler()`) is a change to the repo's existing `Robot` wiring, not a new skeleton.

## Checklist when adapting a template

- [ ] Replace every `Xxx`/`xxx`, drop `.template`, delete `GUIDE:` comments.
- [ ] Every concrete number came from this robot's configuration record or calibration.
- [ ] `updateInputs` stays abstract on `MotorIO` and `XxxIO`; no `isNoop()`; no logic/state/outputs
      in `periodic()`; no clamping/mode selection in IO.
- [ ] A single-actuator mechanism has its `MechanismConfig` in the robot's `RobotData.mechanisms()`
      (built in `config/`), uses `MotorIO` + `RollerMechanism`/`FlywheelMechanism`/`PositionMechanism`,
      declares a rest goal and a `StateSpec` per goal with exactly one of `timeout(...)`/`hold()`, and
      has a golden trace + `MechanismSimTest` coverage.
- [ ] Homing and hold are `StateSpec`s with thresholds from the config record; `goToAndWait`/`home`
      are bounded by the configured move timeout; named commands are registered in
      `commands/XxxCommands` through `NamedCommandManifest`.
- [ ] Sim IO steps physics inside `updateInputs` from the injected clock dt with no `Notifier`/thread;
      `REPLAY` and absent hardware use `MotorIONoop`.
- [ ] Every motion-commanding state has exactly one of `timeout(Duration, safeState)` or `hold()`.
- [ ] Per-robot numbers came from that robot's `RobotData` record, not a literal or a robot-type switch.
- [ ] Any control-strategy variant is data-selected; strategy facts the FSM needs come via the record.
- [ ] No `switch` on a state enum outside `framework/`.
- [ ] No `getRobotType()` outside `config/`; robot differences are `Feature` + `RobotConfig`.
- [ ] Log keys derive from `logKey`; transitions logged as events, not every cycle.
- [ ] New tickable registered once in `TickOrder.ORDER`/sorting.
- [ ] New named command registered in `NamedCommandManifest` and covered by the finiteness test.
- [ ] No `com.pathplanner..` import; BLine is the only path library.
- [ ] `frc.robot.lib..` imports no robot package except `frc.robot.framework..`, no `DriverStation`,
      no `getRobotType()`, and no vendor type outside its adapters.
- [ ] Maple-sim imports live only in `*IOSim`/`config/SimConfig`/tests; `DrivetrainIOSim` registers
      one simulated drivetrain with `SimulatedArena`; the arena ticks only from
      `Robot.simulationPeriodic()`; the named-auto sim test fails hard below 1 m.
- [ ] Dead V1 files are deleted in the same PR (no placeholder defaults, no dead Noop/IO impls).
- [ ] `./scripts/check_agents_docs.sh` still passes.

The authoritative completion list is
[`architecture#20-definition-of-done`](../docs/architecture/architecture.md#20-definition-of-done).
