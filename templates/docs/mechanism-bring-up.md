# Mechanism bring-up checklist

1. Declare the controller family: `.controller(MechanismConfig.ControllerType.TALON_FX)` is the
   default; a Spark mechanism declares `SPARK_MAX` or `SPARK_FLEX`. Each adapter reports a
   configuration failure on a mismatch, so a wrong family is loud, not silent.
2. Pick the matching adapter: Phoenix 6 is `MotorIOTalonFX` (sim: `MotorIOSim`), REVLib is
   `MotorIORev` (sim: `MotorIOSimRev`). Both implement `MotorIO` with the same mechanism units, so the
   mechanism kit, commands, safety and sim assertions do not change with the vendor.
3. Add a config factory in `mechanisms/<name>/<Name>Configs.java` with the real CAN ID and bus.
4. Choose units: `rotations()`, `degrees()` or `meters(drumDiameter)`.
5. Set `reduction` to motor rotations per mechanism rotation. Verify by hand-moving the mechanism.
6. Positive direction must be up / out / intaking. If not, set `.inverted(true)` — and confirm the sign
   of every reading afterwards, since an in-place inverted mechanism can make positive motion read
   negative while still moving positively.
7. Set soft limits slightly inside the hard stops.
8. Set `feedbackSource`:
   - `ABSOLUTE` only with a verified absolute sensor;
   - `TRUSTED_START` only if the team has checked the boot position;
   - `HOMING_REQUIRED` otherwise.
9. Set safe responses for disabled, feedback loss and faults. There are four:
   `COAST_NO_TORQUE`, `BRAKE_NO_TORQUE`, `ACTIVE_HOLD`, `NO_OUTPUT`.
   - gravity arm: `ACTIVE_HOLD` when feedback is valid, and a non-hold response when it is not;
   - roller/flywheel: `COAST_NO_TORQUE` or `BRAKE_NO_TORQUE`;
   - never assume zero duty is safe, and there is no decelerating-stop option to reach for.
10. Tune in `/Tuning/<Name>/Gains/` with tuning enabled, then copy the values back into config.
11. Confirm `<Name>/Readiness/Valid` is true only with fresh, connected feedback.
12. Run the sim test and a low-energy real test before enabling competition commands.

Homing drives into a hard stop. Only run it in test mode, with soft limits temporarily disabled by
the kit, a timeout, and a logged success/failure outcome.

## REVLib differences to expect during bring-up

- **Periodic status frames are the connectivity source.** `MotorIORev` reads the REV periodic status
  frames plus the leader heartbeat lock; a missing frame is `DISCONNECTED`, never a healthy zero. If a
  mechanism shows no connectivity, check the CAN link before the mechanism (`01 §5`).
- **Signal periods are configured deliberately.** Status frame 0 carries applied output, bus voltage,
  output current and temperature, and the leader's applied-output frame is also consumed by follower
  mode, so it stays short. Confirm the periods before tuning, not after.
- **Idle mode is configuration, not a request.** Brake versus coast comes from the configured idle
  mode. A safe response that needs the other mode switches it once, on the leader and on every
  follower, at the change — not every cycle. Verify the configured mode against the hardware.
- **REV reports no supply current.** `supplyCurrentAmps` stays `NaN`; use output current, or a
  breaker/PDU measurement, for supply-side limits.
- **Sim advances the device, not a raw rotor.** `MotorIOSimRev` steps the physics model and then
  calls `SparkSim.iterate(...)` with the mechanism-unit velocity. Followers are iterated so their
  telemetry reflects the same motion without double-counting current.

Followers must be the same controller family as the leader on either vendor.