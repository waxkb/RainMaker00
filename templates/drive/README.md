# Drive contracts

`DriveConfig` is the per-robot configuration record; add one factory per physical drivebase and
select it in the composition root. `DriveSignals` and `DriveCommands` are the only drive surface
game code should see. Implement them in the swerve subsystem, which owns the CTRE/Tuner details.

`BLinePathFollower` adapts the BLine path library to those contracts. `BLinePathFollowerConfig`
supplies the three BLine controllers and the transform policy. Paths and kinematic constraints are
deploy assets, not Java geometry; see [`../autos/README.md`](../autos/README.md) for the vendordep
and "just add paths" setup.

The full swerve implementation is outside this template set. Start from the AdvantageKit swerve
template, then apply these contracts.
