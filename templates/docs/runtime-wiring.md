# Runtime wiring

```text
Robot.robotPeriodic()
  -> runtime.run()
       Acquire: environmentIO, participant.acquire, mechanism.io.updateInputs
       Estimate: participant.estimate(builder), safetyManager.assess(snapshot)
       ProduceIntent: submitter.beginCycle; CommandScheduler.run; participant.produceIntent
       Arbitrate: intentArbiter.resolve
       Propose: participant.propose
       ResolveConstraints: safetyManager.resolve
       Commit: participant.commit (only place IO writes)
       Publish: participant.publish, StageTimer
  -> NetworkTableInstance.flush() after the scheduler when a Limelight NoFlush write was issued
```

`Robot.disabledInit()` calls `lifecycle.disabledInit()`, which clears ordinary ownership and runs
each participant's `onDisable`. `autonomousInit`/`teleopInit` start fresh requests; an ended command
has simply stopped submitting, so it cannot restore stale ownership.

Put `SimulationRuntime` last in the participant list. It steps fixed physics after all mechanism
outputs commit.
