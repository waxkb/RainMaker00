# Template traceability

| Contract | Template | Test/gate |
| --- | --- | --- |
| Four stages, inputs frozen once | `framework/snapshot/CycleInputs`, `framework/runtime/CycleInputsBuilder`, `DeterministicRuntime` | a participant reads the same instance twice |
| No direct output writes | `framework/runtime/ControlParticipant`, `framework/mechanism/SingleMotorMechanism` | grep for `setVoltage`/`setPosition` outside `commit` |
| Stale write cannot win | `framework/intent/IntentArbiter`, `framework/runtime/CommitGate` | `tests/ArbiterPropertyTest`, `tests/MechanismSimTest` (ungranted owner and stale cycle rejected) |
| Equal priority: incumbent keeps it, two non-incumbents grant nothing | `IntentArbiter` | property tests for the tie-break, the conflict and same-owner duplicates |
| Freshness is the consumer's; `STALE` is derived | `Freshness.evaluate`, `Validity`, `Observation` | producer cannot construct an observation with `STALE` |
| Replay-clock deadlines | `IntentSubmitter#time`, `MechanismCommands`, `GameCommands` | `verify/check_boundaries.sh` bans `withTimeout`/`deadlineFor`/`raceWith` in game and mechanism code |
| One ownership system per authority | `MechanismCommands` (no `addRequirements`) | `verify/check_boundaries.sh` ban on requirement ownership in `framework/mechanism` |
| Multi-resource candidate is all or nothing | `ResourceSet`, `IntentArbiter` | property test with overlapping sets |
| Safety dominates | `framework/safety/SafetyManager`, `DefaultSafetyManager` | invalid feedback becomes the configured response |
| Replay-aware timing | `ReplayClock`, `ReplayDebouncer` | `tests/FakeClock` debounce test |
| No-op is not readiness | `MotorIONoop`, `Validity` | readiness valid false |
| Deterministic sim | `MotorIOSim` or `MotorIOSimRev`, `SimPhysicsModel`, `SimulationRuntime` | fixed steps, battery aggregated centrally |
| Vendor stays below IO | `MotorIOTalonFX`, `MotorIORev` | `verify/check_boundaries.sh` named-file vendor-import check |
| Vision rejection reasons | `VisionFilter`, `VisionService` | `tests/VisionFilterTest` |
| BLine paths are assets | `drive/BLinePathFollower`, `autos/BLinePathChooser` | path scan/validation; no PathPlanner imports |
| Config drift is loud | `ConfigRegistry`, `Preflight` | duplicate CAN ID throws; hash logged |
