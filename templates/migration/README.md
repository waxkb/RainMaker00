# Migration bridge

The old templates wrote motor outputs from `periodic()` and used `ControlState` as a global switch.
That is not the target design. If a team needs that workflow during bring-up, use the mechanism kit
directly in a clearly labelled adapter and remove it before competition.

Rules for the bridge:

- The adapter must be the only class allowed to call `MotorIO` from `periodic()`.
- It must log a visible `MIGRATION_OUTPUT_PATH` alert.
- It cannot be selected by a competition robot factory.
- It cannot bypass hard limits, current limits, feedback validity or the configured safe response.
- Replace it with `MechanismCommands` + `DeterministicRuntime` before the first competition build.
