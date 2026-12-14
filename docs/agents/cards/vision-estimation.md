# Card — Vision and pose estimation

**Load when:** the camera source, AprilTag filtering, distance std devs, pose fusion, estimator
resets, out-of-order or stale frames, or a localization capability is involved.
**Governing spec:** [`02 §8`](../../architecture/02-subsystem-and-vision-blueprints.md),
[`05 §6`](../../architecture/05-performance-controls-and-autonomy.md).

## Hard rules

- Four-part seam: `VisionIO` → `PoseObservation[]`; `Vision` (filter, trust, std devs, logging);
  consumer → `VisionMeasurementSink.addVisionMeasurements()`; the sink converts FPGA/FPGA-time once
  (`Utils.fpgaToCurrentTime()`) and updates the estimator. Sources never touch the estimator.
- Start with **one** camera source (real + sim). A second source is added behind the same seam only
  when a measured task needs it; do not pre-build multi-source fusion or quarantine.
- Sources are observations, not authority: no vision callback mutates pose, game state, or outputs.
  Drain in `(sourceTimestamp, sourceId)` order (plus `sequence` when provided); preserve every frame.
- Timestamps: preserve source epoch/units at the IO boundary, convert exactly once at the sink,
  reject impossible future/stale stamps and log the reason. Never substitute wall-clock time.
- Filtering before fusion, in this order: finite pose/timestamp, tags present, single-tag ambiguity,
  max |Z|, field bounds, consumer freshness. Log a reason for every rejection.
- Trust is one std dev per source per axis, interpolated by tag distance from a three-range tape
  measure and checked against measured error. Freshness limits are per consumer — a pose good enough
  for logging may be too old for shooting.
- Estimator reset/reseed is atomic, timestamped, logged, and coordinated. A single camera cannot reset
  global pose. Tracking loss invalidates that source in the next cycle; reacquisition needs fresh
  stable frames and a bounded pose jump.
- Degradation goes through the limit table: losing the camera disables precision assists while drive
  and bounded actions continue. Never fuse a stale pose.
- Config is injected (`VisionConfig`, camera transforms, latency, pipeline/model identity), not
  static fields; a missing/placeholder transform must fail preflight, not run.

## Spec sections, in reading order

1. `02#81-source-neutral-seam`, `#82-injected-configuration`, `#83-source-neutral-records`.
2. `02#84-filtering-policy`, `#85-pose-consumer-integration`.
3. `05#61-measurement-pipeline`, `#62-calibrated-trust`, `#63-loss-rejection-and-recovery`,
   `#64-ground-truth-and-error-reporting`.
4. `02#86-camera-adapter-contract` for the adapter you are touching (real and simulation).
5. `02#87-vision-verification-matrix` before claiming it works.

## Template entry points

`templates/vision/` — `VisionIO`, `PoseObservation`, `VisionMeasurement`, `VisionMeasurementSink`,
`VisionFilter`, `VisionTrustModel`, `VisionConfig`, `VisionService`; consumer side
`templates/drive/DriveSignals.java.template`; test `templates/tests/VisionFilterTest.java.template`.

## Checklist

- [ ] New source implements `VisionIO`, exposes disconnect/health and throttle hooks.
- [ ] Frame timestamps converted once, at the sink; transport latency vs. compensation kept separate.
- [ ] Rejection reason logged for every dropped frame, including queue overflow consequence.
- [ ] Std devs reflect distance and match measured error at the ranges you shoot from.
- [ ] Any consumer that gates automatic action states its freshness class and its behavior at that limit.
- [ ] Reset path is coordinated and cannot be triggered by one source.
- [ ] Simulation uses the same filter/trust code as real, with injected ground truth.

## Tests to add or update

Freshness and age math; out-of-order and duplicate frames; future timestamps; single-tag ambiguity
rejection; field/margin edges; distance std-dev monotonicity against measured error; exactly one
timestamp conversion; reset ordering; filter determinism.
