# Template Manifest

| Area | Files | Purpose | Primary spec |
| --- | --- | --- | --- |
| Time | `framework/time/*` | Replay-aware clock and debounce | 06 §4, 08 §2 |
| Observation | `framework/observation/*` | Validity, timestamp envelope, bounded queue, freshness | 06 §4, 01 §3.1 |
| Snapshot | `framework/snapshot/*` | Immutable cycle snapshot and environment IO | 06 §3-4, 03 §2 |
| Runtime | `framework/runtime/*` | Nine-phase cycle, participants, proposed outputs, fixed-step sim | 06 §2-3, 01 §6 |
| Intent | `framework/intent/*` | Resources, leases, epochs, deterministic arbiter, submitter | 06 §5, 03 §3 |
| Safety | `framework/safety/*` | Safe responses, capabilities, fault policy | 06 §6-8, 07 §6 |
| Lifecycle | `framework/lifecycle/*` | Mode transitions to runtime/services | 01 §6, 06 §8 |
| Config | `config/*` | Runtime policy, identity/factory, CAN/hash registry, preflight | 01 §2, 08 §7 |
| Tuning | `framework/config/*` | Competition-gated tunables | 01 §7.4, 08 §2.2 |
| Mechanism | `framework/mechanism/*` | Config, MotorIO, TalonFX/sim/no-op, readiness, commands, sensors | 02 §1-6, 01 §3 |
| Examples | `mechanisms/*` | Arm, intake roller, flywheel configs and tiny subclasses | 02 §2-4 |
| Drive | `drive/*` | Per-robot drive config, game-facing contracts, and the BLine path follower | 01 §4-5 |
| Autos | `autos/*` | BLine path chooser, deploy config, and "just add paths" setup | 01 §5, 03 §7 |
| Vendordeps | `vendordeps/*` | Required third-party library descriptors | 01 §5 |
| Vision | `vision/*` | Config/filter/trust/service/sink, deterministic batch | 02 §8, 07 §6 |
| Game | `game/*` | Model, rules, services, behaviors, coordinator, OI, autos, skills | 03 §1-7, 09 §3 |
| Migration | `migration/*` | Explicit temporary bridge | 06 §3 |
| Tests | `tests/*` | Fake clock/IO, arbiter properties, vision filter, sim smoke | 08 §4 |
| Verify | `verify/*` | Sync and boundary checks | 08 §7 |
