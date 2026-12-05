# Mechanism kit

This is the package the branch's `frc.lib.mechanism` became: `frc.robot.framework.mechanism`.

It provides:

- `MechanismConfig`: per-robot hardware/units/gains/limits/safe responses/sim model.
- `MotorIO`: one leader plus followers, with validity/timestamp/sequence.
- `MotorIOTalonFX`, `MotorIOSim`, `MotorIONoop`.
- `SingleMotorMechanism` and the roller/flywheel/position/linear shells.
- `MechanismCommands`: command → intent adapters.
- `SensorIO` and `DebouncedSensor`.

The kit does not own arbitration. `SingleMotorMechanism.propose()` reads a granted
`MechanismIntent` and produces a `MechanismRequest`; `commit()` is the only place it touches IO.

Keep game-specific goal names and shot/zone policy in `frc.robot.game`. Keep unique mechanisms
(turrets, multi-axis arms, coupled plants) as custom controllers with the same observation,
intent, safety and test contracts.
