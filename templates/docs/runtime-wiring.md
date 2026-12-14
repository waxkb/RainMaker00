# Runtime wiring

```text
Robot.robotPeriodic()
  -> runtime.run()
       Acquire:   environmentIO.updateInputs; participant.acquire (mechanism io.updateInputs,
                  readiness, vision filter/fuse); CycleInputsBuilder.build()
       Decide:    safetyManager.assess(inputs); submitter.beginCycle; CommandScheduler.run;
                  participant.decide; intentArbiter.resolve
       Constrain: participant.constrain (granted intent -> proposed request);
                  safetyManager.resolve (limits, interlocks, safe responses)
       Commit:    participant.commit (the only place IO writes) + logging; StageTimer
  -> NetworkTableInstance.flush() after the scheduler when a camera NoFlush write was issued
```

The safety verdict is computed at the start of `Decide` and passed explicitly to `decide` and
`constrain`. It is not stored in `CycleInputs`, which is why there is no build → assess → rebuild
cycle.

`Robot.disabledInit()` calls `lifecycle.disabledInit()`, which clears ordinary ownership and runs each
participant's `onDisable`. `autonomousInit`/`teleopInit` start fresh requests; an ended command has
simply stopped submitting, so it cannot restore stale ownership.

Put `SimulationRuntime` last in the participant list. It steps fixed physics after all mechanism
outputs commit.
