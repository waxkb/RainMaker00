# Runtime wiring

```text
Robot.robotPeriodic()
  -> runtime.run()
       Acquire:   environmentIO.updateInputs; participant.acquire (mechanism io.updateInputs,
                  readiness, vision filter/fuse); CycleInputsBuilder.build()
       Decide:    safetyManager.assess(inputs); submitter.beginCycle; CommandScheduler.run;
                  participant.decide; intentArbiter.resolve
       Constrain: participant.constrain (granted intent -> proposed request);
                  safetyManager.resolve (limits, interlocks, safe responses);
                  CommitGate.validate (owner, resource, cycle ID)
       Commit:    participant.commit (the only place IO writes), reading CommittedOutputs;
                  StageTimer
  -> NetworkTableInstance.flush() after the scheduler when a camera NoFlush write was issued
```

The safety verdict is computed at the start of `Decide` and passed explicitly to `decide` and
`constrain`. It is not stored in `CycleInputs`, which is why there is no build → assess → rebuild
cycle.

`Robot.disabledInit()` calls `lifecycle.disabledInit()`, which clears ordinary ownership and runs each
participant's `onDisable`. Those hooks clear state only — they write nothing; the next cycle sees
`enabled == false`, so the candidate set is empty, `Constrain` produces each mechanism's fallback
request, safety replaces it with the configured disabled response, and the normal commit path issues
it. `autonomousInit`/`teleopInit` start fresh requests; an ended command has simply stopped submitting,
so it cannot restore stale ownership.

`CommitGate.validate(cycleId, grants, proposed)` is the runtime's own ownership check: a request passes
only when its cycle ID is current, its resource matches, and its owner is the granted owner for that
resource (or the fallback owner for a resource that has no grant). A rejected request is logged and
never reaches IO, so "one commit point, with provenance" is a property of the code rather than a
review habit. Run the same check in a unit test (`tests/MechanismSimTest`).

Put `SimulationRuntime` last in the participant list. It steps fixed physics after all mechanism
outputs commit.
