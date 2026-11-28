# Vision Java Templates

These `.template` files implement a proposed game-independent, multi-source localization service. They are not copied unchanged from RainMaker26 and are not part of a build.

Required season/robot work:

1. Implement Limelight/PhotonVision/QuestNav `VisionIO` adapters and their transforms, gyro suppliers, latency, source-specific filtering, and telemetry.
2. Implement `VisionTrustModel` (for example, distance-interpolated tag trust plus independent Quest trust).
3. Implement `VisionMeasurementSink` in the drivetrain. Convert FPGA timestamps to the estimator's clock exactly once at that boundary.
4. Call `Vision.onDisable()`/`onEnable()` from robot lifecycle and keep the post-scheduler NetworkTables flush required by Limelight `NoFlush` orientation writes.
5. Add filter, trust, timestamp, replay, simulation, and hardware tests listed in `docs/architecture/02-subsystem-and-vision-blueprints.md`.

The measurement list is a read-only view consumed synchronously. The sink must not retain it because the underlying list is reused on the next loop.
