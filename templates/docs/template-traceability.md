# Template traceability

| Contract | Template | Test/gate |
| --- | --- | --- |
| One immutable snapshot per cycle | `framework/snapshot/RobotSnapshot`, `framework/runtime/SnapshotBuilder` | fake participant reads same instance twice |
| No direct output writes | `framework/runtime/ControlParticipant`, `framework/mechanism/SingleMotorMechanism` | grep for `setVoltage`/`setPosition` outside `commit` |
| Stale write cannot win | `framework/intent/IntentArbiter`, commit owner/cycle check | `tests/ArbiterPropertyTest` |
| Composite acquisition is atomic | `ResourceSet`, `IntentArbiter` | property test with overlapping sets |
| Safety dominates | `framework/safety/SafetyManager`, `DefaultSafetyManager` | invalid feedback becomes safe response |
| Replay-aware timing | `ReplayClock`, `ReplayDebouncer` | `tests/FakeClock` debounce test |
| No-op is not readiness | `MotorIONoop`, `Validity` | readiness valid false |
| Deterministic sim | `MotorIOSim`, `SimulationRuntime` | fixed steps, shared battery |
| Vision rejection reasons | `VisionFilter`, `VisionService` | `tests/VisionFilterTest` |
| BLine paths are assets | `drive/BLinePathFollower`, `autos/BLinePathChooser` | path scan/validation; no PathPlanner imports |
| Config drift is loud | `ConfigRegistry`, `Preflight` | duplicate CAN ID throws; hash logged |
