# Card — Vision and pose estimation

**Load when:** camera sources, AprilTag filtering, std-dev/trust models, pose fusion, estimator
resets, out-of-order or stale frames, or a localization capability is involved.
**Governing spec:** [`02 §8`](../../architecture/02-subsystem-and-vision-blueprints.md),
[`07 §6`](../../architecture/07-performance-controls-and-autonomy.md), `01 §4.3`.

## Hard rules

- Four-part seam: `VisionIO` → `PoseObservation[]`; `Vision` (filter, trust, std devs, logging);
  consumer → `VisionMeasurementSink.addVisionMeasurements()`; the sink converts FPGA/FPGA-time once
  (`Utils.fpgaToCurrentTime()`) and updates the estimator. Sources never touch the estimator.
- Sources are observations, not authority: no vision callback mutates pose, game state, or outputs.
  Drain in `(sourceTimestamp, sourceId, sequence)` order; preserve every control-relevant frame.
- Timestamps: preserve source epoch/units at the IO boundary, convert exactly once at the sink,
  reject/quarantine impossible future stamps, log the reason. Never substitute wall-clock time.
- Filtering before fusion: ambiguity, max |Z|, heading error, tag count/distance, innovation gates.
  Disagreement is resolved by innovation + integrity checks, **not** majority vote alone.
- Trust is calibrated and per-context (single vs. multi tag, distance, motion). Freshness limits are
  per consumer — a pose good enough for logging may be too old for shooting.
- Estimator reset/reseed is atomic, timestamped, logged, and coordinated (drive/Quest/consumers).
  A single camera cannot reset global pose. Tracking loss invalidates that source in the next cycle;
  reacquisition goes through jump/stability checks.
- Degradation is capability-based: losing a source may disable precision assists while drive and
  bounded actions continue. Never fuse a stale pose.
- Config is injected (`VisionConfig`, camera transforms, latency, pipeline/model identity), not
  static fields; a missing/placeholder transform must fail preflight, not run.

## Spec sections, in reading order

1. `02#81-source-neutral-seam`, `#82-injected-configuration`, `#83-source-neutral-records`.
2. `02#84-filtering-policy`, `#85-pose-consumer-integration`.
3. `01#43-vision-to-odometry-data-flow`.
4. `07#61-measurement-pipeline`, `#62-calibrated-trust`, `#63-disagreement-loss-and-recovery`,
   `#64-ground-truth-and-error-reporting`.
5. The adapter you are touching: `02#86-limelight-adapter-contract`,
   `#87-photonvision-realsim-contract`, `#88-questnav-adapter-contract`.
6. `02#89-vision-verification-matrix` before claiming it works.

## Template entry points

`templates/vision/` — `VisionIO`, `PoseObservation`, `VisionMeasurement`, `VisionMeasurementSink`,
`VisionFilter`, `VisionTrustModel`, `VisionConfig`, `VisionService`; consumer side
`templates/drive/DriveSignals.java.template`; test `templates/tests/VisionFilterTest.java.template`.

## Checklist

- [ ] New source implements `VisionIO`, exposes disconnect/tracking/health and throttle hooks.
- [ ] Frame timestamps converted once, at the sink; transport latency vs. compensation kept separate.
- [ ] Rejection reason logged for every dropped frame, including queue overflow consequence.
- [ ] Std devs reflect tag count/distance and are calibrated against measured error.
- [ ] Any consumer states its own freshness limit and its behavior at that limit.
- [ ] Reset path is coordinated and cannot be triggered by one source.
- [ ] Simulation uses the same filter/trust code as real, with injected ground truth.

## Tests to add or update

Freshness and age math; out-of-order and duplicate frames; future timestamps; innovation gating;
single-tag ambiguity rejection; disagreement between two sources; tracking loss/reacquire without a
pose jump; std-dev calibration bounds; reset ordering; filter determinism under permuted source order.
