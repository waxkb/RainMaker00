# Vision contracts

`VisionService` is an estimation-stage service, not a default command. It updates every source,
filters in a documented order, computes source-specific trust, and hands the estimator one immutable
batch per cycle.

Implement the vendor adapters separately:

- Limelight: NetworkTables source, MegaTag2, orientation write/flush ordering, IMU lifecycle.
- PhotonVision: all unread results, multi-tag first, single-tag fallback with ambiguity.
- QuestNav: command periodic, all unread tracking-valid frames, one latency application.

`VisionConfig` holds field/filter/trust policy. Camera transforms, Quest mount and latency belong in
the per-source adapter configuration.
