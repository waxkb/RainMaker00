# Card — Mechanisms (motors, sensors, IO, sim, readiness, commands)

**Load when:** adding or changing a motor/sensor mechanism, its IO adapter, its config record, its
simulation model, its readiness gates, or its commands.
**Governing spec:** [`02 §1–7`](../../architecture/02-subsystem-and-vision-blueprints.md),
[`01 §3`](../../architecture/01-core-framework-spec.md), `05 §5`.

## Hard rules

- Required files: `<Name>` (no vendor imports), `<Name>IO` + `@AutoLog` inputs, `IO<Robot>`,
  `Config`. Sim and no-op adapters are added only when that mechanism is simulated or absent; the
  visualizer only when someone watches it. Missing an adapter is normal; fabricating healthy data is
  not.
- IO methods speak mechanism units (`degrees`, `meters`, `RPM`, duty). Vendor request objects and
  device classes never leave the IO adapter.
- `updateInputs()`: refresh bounded signal groups *before* reading, fill timestamp, validity,
  connection and health (plus `sequence` when the source can reorder). Unavailable values are `NaN`,
  not `0`.
- Reuse cached request objects; no periodic device configuration; no steady-state allocation.
- Subsystem states today: wanted (`IDLE`/`RUNNING`/`HOLDING_POSITION`) vs. internal (`OFF`/`MOVING`/
  `AT_SETPOINT`/`RECOVERING`/`FAULTED`). `AT_SETPOINT` requires measured/debounced feedback; no-op IO
  must never look ready.
- Jam/stall is a *reported condition*. How many retries, and whether to reverse, is game policy
  above the mechanism. Do not embed game-piece logic, unjam attempts, or robot-type switches.
- Position mechanisms: clamp/log every target, treat travel limits as hard, add a zeroing command
  with timeout and cleanup, never zero on enable. Select the feedback-loss response explicitly.
- Simulation: vendor sim path for the controller family actually used, fixed substeps (1–4 ms) inside
  the robot cycle, physics-truth inputs, battery current aggregated centrally, same units/validity as
  real IO. A model gap (e.g. real three-mode flywheel vs. one sim PID) is documented and tested
  separately. One plant shared across two vendor families is optional, not required.
- Custom controller over generic base class when the mechanism is genuinely different — but keep
  the observation, intent, safety, trace and test contracts.

## Spec sections, in reading order

1. `02#1-standard-mechanism-anatomy`, `#runtime-participating-lifecycle`,
   `#wanted-versus-internal-states`, `#control-ownership`.
2. `01#31-three-layers`, `#32-minimum-motor-input-contract`, then `#33-phoenix-6-adapter-pattern` or
   `#34-revlib-adapter-pattern`, `#35-simulation-contract`, `#36-no-op-contract`.
3. The matching blueprint only: `02#2-rollerindexer-template`, `#3-velocity-flywheel-template`,
   `#4-position-controlled-pivot-template`, `#5-linear-actuatorelevator-template`,
   `#6-sensor-template`.
4. `02#7-mechanism-simulation-and-visualization-checklist`, `05#5-mechanism-and-coupled-motion-control`.

## Template entry points

`templates/framework/mechanism/` — `MechanismConfig` (including `ControllerType`), `MotorIO`,
`MotorIOTalonFX` + `MotorIOSim` for Phoenix 6, `MotorIORev` + `MotorIOSimRev` for REVLib,
`SimPhysicsModel`, `MotorIONoop`, `SingleMotorMechanism`, `RollerMechanism`,
`FlywheelMechanism`, `PositionMechanism`, `LinearActuatorMechanism`, `SensorIO`, `DebouncedSensor`,
`MechanismReadiness`, `MechanismRequest`, `MechanismIntent`, `MechanismCommands`.
Concrete examples: `templates/mechanisms/intake/`, `.../launcher/`, `.../arm/`.
Tests: `templates/tests/FakeMotorIO.java.template`, `MechanismSimTest.java.template`,
`ControllerTypeTest.java.template` (controller family is validated and covered by the config hash),
`MotorIORevSimTest.java.template` (the REV sim adapter drives the shared plant and reports VALID).

## Checklist

- [ ] Config record holds IDs, geometry, gearing, limits, tolerances, gains, safe/disabled responses.
- [ ] Every input has timestamp + validity; no unavailable signal reported as `0`.
- [ ] Resource(s) the mechanism needs are requested through intent, not written directly.
- [ ] Readiness exposes error, tolerance, stable time (and limiting reason), not a bare boolean.
- [ ] Sim and real adapters share one hardware config; battery current aggregated centrally.
- [ ] No-op adapter marked `NOT_PRESENT` and cannot fake completion/readiness.
- [ ] Hardware bring-up order followed (config audit → direction/limit checkout → low energy → full).

## Tests to add or update

State → exact setpoint; safe response on end/disable/fault; jam/stall enters after the exact debounce
duration; target clamping and limit behavior; unit/sign/gear-ratio conversion; sim bounds and finite
values; `atSetpoint` not true on stale or no-op feedback.
