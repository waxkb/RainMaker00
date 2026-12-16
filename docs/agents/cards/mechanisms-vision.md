# Card — Mechanisms and vision

**Load when:** adding or changing a motor/sensor mechanism, its IO adapter, config, simulation,
readiness, commands; or a camera source, filtering/trust, pose fusion.
**Governing spec:** [`02`](../../architecture/02-subsystem-and-vision-blueprints.md) §1–8,
[`01 §3`](../../architecture/01-core-framework-spec.md), `05 §5–6`.

## Read in this order

1. `02#1-standard-mechanism-anatomy`, `02#runtime-participating-lifecycle`,
   `02#wanted-versus-internal-states`, `02#control-ownership`.
2. `01#31-three-layers`, `01#32-minimum-motor-input-contract`, then `01#33-phoenix-6-adapter-pattern`
   or `01#34-revlib-adapter-pattern`, `01#35-simulation-contract`, `01#36-no-op-contract`.
3. The matching blueprint only: `02#2-rollerindexer-template`, `02#3-velocity-flywheel-template`,
   `02#4-position-controlled-pivot-template`, `02#5-linear-actuatorelevator-template`,
   `02#6-sensor-template`.
4. `02#8-standard-vision-integration-blueprint`, `05#6-localization-and-estimator-integrity`.
5. `05#5-mechanism-control-and-interference-safety`.

## Rules that bite

- Four core files: `<Name>`, `<Name>IO` (+ `@AutoLog` inputs), `<Name>IO<Robot>`, `<Name>Config`. Sim and
  no-op only when simulated or absent; the generic roller/flywheel/pivot bases are optional starting
  points, not a required class per mechanism kind.
- IO speaks mechanism units and never leaks vendor request types; subsystem/mechanism code imports no
  vendor classes.
- Every input has timestamp + validity; unavailable values are `NaN`. No-op is `NOT_PRESENT` and never
  looks ready. A device-held value's timestamp is its refresh time; `STALE` is the consumer's call.
- `commit()` receives gate-validated requests and is the only IO write; `onDisable` clears state only.
- `AT_SETPOINT`/readiness need measured or debounced feedback; expose error, tolerance, stable time,
  limiting reason.
- Jam/stall is a reported condition; retry counts and reversing are game policy above the mechanism.
- Targets clamp to travel limits and the clamp is logged; interlocks and transition rules live in
  safety, keyed to the same validated geometry.
- Start vision with one camera: adapter → filter (validity, plausibility, distance-based std dev) →
  sink. Multi-source fusion, innovation gating and quarantine only when a measured problem needs them.
  Log delivered/forwarded/rejected; estimator acceptance is vendor-internal.

## Templates and tests

`templates/framework/mechanism/`, `templates/mechanisms/`, `templates/vision/`,
`templates/tests/FakeMotorIO.java.template`, `templates/tests/MechanismSimTest.java.template`,
`templates/tests/MotorIORevSimTest.java.template`, `templates/tests/VisionFilterTest.java.template`.

## Checklist

- [ ] Config record holds IDs, geometry, limits, gains, safe/disabled responses.
- [ ] Sim and real adapters share one config; battery current aggregated centrally.
- [ ] Safe response configured and tested for disable, fault and feedback loss.
- [ ] Hardware bring-up order followed (config audit → direction/limits → low energy → full).
