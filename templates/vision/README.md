# Vision contracts

`VisionService` is an `Acquire`-stage service, not a default command. It updates the source, filters
in the documented order, computes distance-based trust, and hands the estimator one immutable batch
per cycle so that targeting in the same cycle sees the fused pose.

**Start with one camera.** The service takes a list of `VisionIO`s, so a second source is a
constructor argument later — but a second source, per-source trust policies, tagless tracking and
quarantine are estimator science to add when a measured accuracy or reliability problem needs them.

Implement the real adapter plus its simulation adapter against the same pipeline:

- All unread results, or document latest-only drops.
- Multi-tag estimate first, single-tag fallback with ambiguity.
- Connection/target telemetry, tag IDs, timestamp, pose and observation type.
- Orientation write once per loop (no flush), one framework flush after the scheduler.
- Seed from the drivetrain while disabled, assist while enabled, back to seeding on disable.

`VisionConfig` holds field/filter/trust policy. Camera transform, latency and mounting belong in the
per-source adapter configuration — they are properties of one mount on one robot.

Trust is one standard deviation per axis, interpolated by tag distance from a three-range tape
measure, and re-measured after a mount change. Never copy it between cameras or robots.
