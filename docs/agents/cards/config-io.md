# Card — Configuration, IO and geometry

**Load when:** robot configuration, serial selection, `Feature` flags, `RobotConfig`, `CanMap`, IO
interfaces and adapters, Sim/Noop implementations, `FieldConstants`, `AllianceFlipUtil`, or "where
does this constant belong?" is involved.
**Governing spec:** [`architecture.md`](../../architecture/architecture.md) §6, §7, §16;
also §17 (folder layout) and §18 (conventions).

## Read in this order

1. `architecture#4-design-constitution` — one source of truth, data over branching, fail loud.
2. `architecture#6-layer-0-robot-configuration-is-data` and `architecture#canmap`.
3. `architecture#7-layer-1-io-layer-hardened` and `architecture#the-io-invariant`.
4. `architecture#16-geometry-one-source-of-truth`.
5. `architecture#simulation-with-maple-sim` for the sim contract and maple-sim import boundary.
6. `architecture#17-folder-layout`, `architecture#18-conventions`.

## Rules that bite

- **One file per robot** in `frc.robot.config`. Adding a robot is a new file plus one registry line;
  there is no configuration switch to edit.
- **Selection lives in one place:** `RobotConfigs.select(Optional<String> serial)`. An unknown serial
  **throws** with the observed serial in the message. Never fall back silently to another robot.
- **`getRobotType()` is banned outside `frc.robot.config`.** Shared code asks
  `features().contains(Feature.X)`, never `getRobotType() == WOODBOT`.
- **Every config constructs every mechanism.** Absent hardware returns a Noop-backed mechanism. No
  null, no omission.
- **`validate()` runs at startup:** CAN ID uniqueness per bus, required features present, every
  declared mechanism constructed, every named command registered.
- **`CanMap` owns every CAN ID.** Declare IDs through `CanMap.of(bus, id)`; `CanMap.validate()` throws
  on a duplicate `(bus, id)`.
- **Per-robot numbers live in that robot's data records** (`RobotConfig.data()` — `DrivetrainData`,
  `ShootingData`; §6 `Robot data records`): swerve limits, shot/pass tables, `robotToShooter`,
  tolerances. No nested `Constants.<Robot>Constants` classes, no `getMaxSpeed()` switch; each consumer
  takes only the record it needs; an uncalibrated value fails `validate()`.
- **A control-strategy variant is data.** One `XxxIO` interface per mechanism; a second implementation
  (e.g. bang-bang flywheel) is selected by a `Feature` or a data-record field, never by an `if` inside
  the mechanism/FSM, and unselected variants are deleted. Strategy facts the FSM needs (`bangBang`)
  come through the injected record.
- **Mechanism safety is a declared contract** (§7 `Mechanism capability contracts`): jam detection with
  bounded retries, stall backoff, debounced edges and latching sensors, disconnect fail-safe to the
  safe direction, soft-limit smoothing, fixed-size multi-motor inputs, sensor wanted states commanded
  only by the coordinator. Each is a `StateSpec`/data fact with a test.
- **Live tuning is `/Tuning/<Mechanism>/<Knob>`** (`LoggedNetworkNumber`, bounded, replayable); it is
  not a second config path — settled values move into the data record.
- **Generated swerve constants are data only**, in one neutral package. Nothing extends another
  robot's generated class.
- **IO contains no logic.** `updateInputs` reads hardware (or a physics model) into `inputs`;
  `applyOutputs` only writes hardware. No state, no decisions.
- **`updateInputs` is abstract** on every `XxxIO`; `XxxIONoop` overrides it with an explicit empty body.
- **`isNoop()` is not on IO.** Presence is a config fact (`mechanism.isPresent()` or a `Feature`).
- **One `XxxIO` per mechanism**, plus `DrivetrainIO` and `VisionIONoop`. A vision-less robot must be
  expressible without nulls.
- **`config/SimConfig` owns the simulation data**: the robot's `DriveTrainSimulationConfig` built
  once from neutral swerve data, and `DrivetrainIOSim` for simulation builds. Maple-sim is imported
  only by `*IOSim`, `config/SimConfig`, and tests — never by hardware IO or shared code. Absent
  hardware in `SimConfig` still gets a Noop IO, same as every other config.
- **Geometry has one source:** field dimensions derive from the AprilTag layout where possible;
  `FieldConstants` owns the season element geometry (hub, bump, trench, tower, passing points) and
  `PositionUtils` the zone predicates (`isInAllianceZone`, `isInPassingZone`, `isInDuckZone`, …);
  there is one `hubCenter(Alliance)`; `AllianceFlipUtil` is the only flip; tag poses come from
  `requireTagPose(id)`; `robotToShooter` is one transform in that robot's `ShootingData`; shift/hub
  logic lives in one `GameState`; alliance is cached per cycle; the shift schedule is one table in
  `RobotUtils`.

## Tests and evidence

`architecture#146-architecture-tests` asserts the structural half: no `getRobotType()` call outside
`config/`, no `subsystems..` import of `generated..`, no drivetrain implementation import outside
`config/`, every `XxxIO` has a `*IONoop` and a `*IOSim`, no default `updateInputs`, and maple-sim
imports stay in `*IOSim`/`config/SimConfig`/tests with the arena tick only in
`Robot.simulationPeriodic()`. A tag-pose test asserts every referenced AprilTag ID exists in the
season layout, and hand-typed geometry needs a consistency test against the layout.

## Checklist

- [ ] A new robot is one `*Config.java` plus one registry line, and `validate()` covers it.
- [ ] Every new CAN ID goes through `CanMap`; no duplicate `(bus, id)`.
- [ ] A new IO interface has an abstract `updateInputs`, a `*IONoop`, and a `*IOSim`.
- [ ] Per-robot numbers are records reached through `RobotConfig.data()`; a consumer takes only the
      record it needs; an uncalibrated value fails `validate()`.
- [ ] A control-strategy variant is `Feature`/data-selected, not branched on inside the mechanism.
- [ ] New safety behavior (jam, stall, debounce, disconnect fail-safe, soft-limit smoothing) is a
      declared contract with a test.
- [ ] A new robot/config has a `SimConfig`/`DrivetrainIOSim` path whose maple-sim import stays out of
      hardware IO and shared code, and whose arena tick lives only in `Robot.simulationPeriodic()`.
- [ ] No logic, state or decision lives in an IO implementation.
- [ ] No `getRobotType()` outside `config/`; a robot difference is a `Feature`.
- [ ] New geometry comes from `FieldConstants`/`AllianceFlipUtil`, not a hand-rolled duplicate.
- [ ] The architecture tests for imports and IO shape pass.
