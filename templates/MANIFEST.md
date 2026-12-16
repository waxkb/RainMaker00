# Template Manifest

| Area | Files | Purpose | Primary spec |
| --- | --- | --- | --- |
| Time | `framework/time/*` | Replay-aware clock and debounce | 04 §4, 06 §2 |
| Observation | `framework/observation/*` | Validity (producer) vs freshness (consumer), timestamp envelope, bounded queue | 04 §4, 01 §3.1 |
| Snapshot | `framework/snapshot/*` | Frozen cycle inputs and environment IO | 04 §3-4, 03 §2 |
| Runtime | `framework/runtime/*` | Four-stage cycle, participants, proposed/committed outputs, commit gate, fixed-step sim | 04 §2-3, 01 §6 |
| Intent | `framework/intent/*` | Resources, priority arbiter, submitter | 04 §5, 03 §3 |
| Safety | `framework/safety/*` | Safe responses, limit-table hooks, short fault policy | 04 §6-8, 07 §2 |
| Lifecycle | `framework/lifecycle/*` | Mode transitions to runtime/services | 01 §6, 04 §8 |
| Config | `config/*` | Runtime policy, identity/factory, CAN registry, startup self-check | 01 §2, 06 §7, 07 §2 |
| Tuning | `framework/config/*` | Competition-gated tunables | 01 §7.4, 06 §2.2 |
| Mechanism | `framework/mechanism/*` | Config, MotorIO, TalonFX and Spark adapters, sim physics, no-op, readiness, replay-clock commands, sensors | 02 §1-6, 01 §3.1-3.6 |
| Examples | `mechanisms/*` | Arm, intake roller, flywheel configs and tiny subclasses | 02 §2-4 |
| Drive | `drive/*` | Per-robot drive config, game-facing contracts, and the BLine path follower | 01 §4-5 |
| Autos | `autos/*` | BLine path chooser, deploy config, and "just add paths" setup | 01 §5, 03 §7 |
| Vendordeps | `vendordeps/*` | Required third-party library descriptors (BLine-Lib, REVLib) | 01 §1, §5 |
| Vision | `vision/*` | Config/filter/trust/service/sink, one source, deterministic batch | 02 §8, 05 §6 |
| Game | `game/*` | Model, rules, services, behaviors, coordinator, OI, autos | 03 §1-7 |
| Migration | `migration/*` | Explicit temporary bridge | 04 §3 |
| Tests | `tests/*` | Fake clock/IO/cycle inputs, arbiter properties, vision filter, sim smoke, config controller-family, REV sim | 06 §4 |
| Verify | `verify/*` | Sync and boundary checks | 06 §7 |
