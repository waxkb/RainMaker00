# Robot Templates

These templates implement the architecture in [`../docs/architecture/`](../docs/architecture/). The
spec is the design intent; the templates are the concrete starting point. They are `.java.template`
files because a real robot project supplies the year-specific configuration, vendor versions and
generated classes.

## Three layers

| Layer | Package | Owns |
| --- | --- | --- |
| Runtime | `frc.robot.framework.*` | time, observations, snapshots, intent ownership, safety, lifecycle, mechanism kit |
| Physical | `frc.robot.drive.*`, `frc.robot.vision.*`, `frc.robot.mechanisms.*`, `frc.robot.autos.*` | drive config/signals, BLine path chooser, pose fusion, single-motor mechanisms |
| Game | `frc.robot.game.*` | pure rules/behaviors, OI mapping, autonomous metadata |

The mechanism kit lives in **`frc.robot.framework.mechanism`** so the base classes, IO contract,
config and sim are shared without importing game code.

## Copy order

1. `framework/` first: observation envelope, time, snapshot, runtime, intent, safety; then top-level `config/` for identity/factory/preflight.
2. `framework/mechanism/` and the examples in `mechanisms/`.
3. `drive/` and `vision/` contracts, then bind them to the concrete swerve/photon/Quest adapters. Add `vendordeps/` and `autos/` for BLine path following. Add `vendordeps/REVLib.json` only for a Spark robot.
4. `game/` last. Nothing below `game` may import it.
5. `tests/` alongside the components they test.

## The most important rules

- `periodic()` on a `SubsystemBase` does not write outputs. The four-stage runtime commits through
  `CommitGate`, which validates owner, resource and cycle ID before any participant touches IO.
- Commands submit an `IntentRequest` every cycle they run; when one ends it simply stops submitting.
  A `Resource`-governed mechanism has one owner — the arbiter — so commands do not `requires()` it.
- Cleanup never writes state: no `finallyDo`-installed default position, and no write in `onDisable`.
- Every motor/sensor input has a timestamp and a `Validity`; `STALE` is derived by the consumer. For a
  device-held value the timestamp is the refresh time (link liveness), not a measurement time.
- Deadlines that can change a decision use the replay-aware clock, not `withTimeout`/`deadlineFor`.
- Disable is committed like any other request: the configured safe response, not a universal zero duty
  cycle.
- Named goals are physical presets. Game rules map game intent to them.
- Simulation is fixed-step with one battery model; no `Notifier` wall-clock physics.
- Tuning is disabled in competition and logged as a replay input when enabled.

## Build recipes

- **Drive only:** `framework/{time,observation,snapshot,runtime,intent,safety,lifecycle}` + `config/` + `drive/`. Add `vendordeps/BLine-Lib.json` and `autos/` for path following. Do not construct a game object.
- **One roller:** add `framework/mechanism` + `mechanisms/intake`. Sim and no-op adapters are optional;
  add them when a sim test or an absent mechanism needs one.
- **One position mechanism:** add `framework/mechanism` + `mechanisms/arm`; set
  `feedbackSource(HOMING_REQUIRED)` until the homing/absolute-encoder choice is proven.
- **REV hardware instead of Phoenix:** keep the same mechanism kit; set
  `.controller(MechanismConfig.ControllerType.SPARK_MAX)` (or `SPARK_FLEX`), add
  `vendordeps/REVLib.json`, and use `MotorIORev` with `MotorIOSimRev` in simulation. The mechanism,
  commands, safety and sim assertions are unchanged.
- **Full robot:** add `vision/` (one camera first) and `game/`; keep `RobotContainer` composition-only.

## Migration

BLine path setup, including the vendordep and "just add paths" deploy layout, is documented in
[`autos/README.md`](autos/README.md).

`migration/` documents the temporary direct-output bridge. Do not use it in a competition recipe.
Run `verify/check_boundaries.sh` before merging templates into a project.
