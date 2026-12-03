# Mechanism bring-up checklist

1. Add a config factory in `mechanisms/<name>/<Name>Configs.java` with the real CAN ID and bus.
2. Choose units: `rotations()`, `degrees()` or `meters(drumDiameter)`.
3. Set `reduction` to motor rotations per mechanism rotation. Verify by hand-moving the mechanism.
4. Positive direction must be up / out / intaking. If not, set `.inverted(true)`.
5. Set soft limits slightly inside the hard stops.
6. Set `feedbackSource`:
   - `ABSOLUTE` only with a verified absolute sensor;
   - `TRUSTED_START` only if the team has checked the boot position;
   - `HOMING_REQUIRED` otherwise.
7. Set safe responses for disabled, feedback loss and faults:
   - gravity arm: `ACTIVE_HOLD` when feedback is valid;
   - roller/flywheel: `COAST_NO_TORQUE` or `BRAKE_NO_TORQUE`;
   - never assume zero duty is safe.
8. Tune in `/Tuning/<Name>/Gains/` with tuning enabled, then copy the values back into config.
9. Confirm `<Name>/Readiness/Valid` is true only with fresh, connected feedback.
10. Run the sim test and a low-energy real test before enabling competition commands.

Homing drives into a hard stop. Only run it in test mode, with soft limits temporarily disabled by
the kit, a timeout, and a logged success/failure outcome.
