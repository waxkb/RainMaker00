# Drive contracts

`DriveConfig` is the per-robot configuration record; add one factory per physical drivebase and
select it in the composition root. `DriveSignals` and `DriveCommands` are the only drive surface
game code should see. Implement them in the swerve subsystem, which owns the CTRE/Tuner details.

The full swerve implementation is intentionally not copied here. Start from the AdvantageKit swerve
template or RainMaker26's extracted drive package, then apply these contracts.
