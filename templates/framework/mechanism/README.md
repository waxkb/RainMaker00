# Mechanism kit

This is the package the branch's `frc.lib.mechanism` became: `frc.robot.framework.mechanism`.

It provides:

- `MechanismConfig`: per-robot hardware/units/gains/limits/safe responses/sim model, including the
  controller family (`ControllerType`).
- `MotorIO`: one leader plus followers, with validity/timestamp/sequence.
- `MotorIOTalonFX` + `MotorIOSim` for Phoenix 6; `MotorIORev` + `MotorIOSimRev` for REVLib
  (`SparkMax`/`SparkFlex`); `MotorIONoop` for absent hardware. A mechanism simulates the controller
  family it actually uses; `SimPhysicsModel` is the plant, and supporting both families on one plant is
  optional — two adapters that simulate one mechanism differently is the failure to avoid.
- `SingleMotorMechanism` and the roller/flywheel/position/linear shells.
- `MechanismCommands`: command → intent adapters.
- `SensorIO` and `DebouncedSensor`.

The kit does not own arbitration. `SingleMotorMechanism.acquire()` refreshes inputs and publishes the
frozen mechanism state; `constrain()` reads a granted `MechanismIntent` and produces a
`MechanismRequest` (carrying its `Resource`, owner and cycle ID); `commit()` receives a `CommittedOutputs`
already validated by the runtime's `CommitGate` and is the only place it touches IO. `onDisable()` clears
state and writes nothing; `MechanismCommands` never uses `addRequirements()`/`requires()` on a mechanism
and measures deadlines with the replay-aware clock.

## Picking an adapter

`MechanismConfig.controller(...)` declares the controller family, and each adapter reports a
configuration failure on a mismatch. A `SparkMax`/`SparkFlex` mechanism uses `MotorIORev` (and
`MotorIOSimRev` in simulation) with the same `MotorIO` contract, the same mechanism units and the
same validity semantics as the Phoenix adapter:

| Concern | Phoenix 6 (`MotorIOTalonFX`) | REVLib (`MotorIORev`) |
| --- | --- | --- |
| Units | `SensorToMechanismRatio = reduction`, then IO scales | encoder conversion factors (`unitsPerRotation / reduction`) |
| Connectivity | `refreshAll(...)` / `isAllGood(...)` | heartbeat lock; the sim adapter reports a simulated device as present, since REVLib's simulation does not lock it |
| Supply current | reported | not available; `NaN` |
| Brake vs coast | runtime request (`NeutralOut`/`StaticBrake`) | configured idle mode, switched once on a safe-response change |
| Sim | `TalonFXSimState` raw rotor write | `SparkSim.iterate(velocity, vbus, dt)` |

Followers must be the same controller family as the leader. Verify mechanism direction and travel
limits on the real hardware either way (`../../docs/mechanism-bring-up.md`).

Keep game-specific goal names and shot/zone policy in `frc.robot.game`. Keep unique mechanisms
(turrets, multi-axis arms, coupled plants) as custom controllers with the same observation,
intent, safety and test contracts.
