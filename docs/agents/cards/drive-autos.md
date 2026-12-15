# Card — Drive, path following, autos

**Load when:** swerve config, odometry/pose fusion, drive commands and assists, BLine paths, auto
selection, auto behavior graphs, phase deadlines and recovery.
**Governing spec:** [`01 §4–5`](../../architecture/01-core-framework-spec.md),
[`05 §4`](../../architecture/05-performance-controls-and-autonomy.md),
[`05 §7–8`](../../architecture/05-performance-controls-and-autonomy.md), also `03 §7`.

## Read in this order

1. `01#4-swerve-odometry-and-pose-fusion-pipeline`, `01#5-bline-integration-pipeline`.
2. `05#4-drive-and-path-control`.
3. `05#7-targeting-and-shottask-solutions`, `05#8-autonomous-behavior-architecture`.
4. `03#7-autonomous-behavior-graphs`, `03#73-auto-setup-and-release-checklist`.

## Rules that bite

- The Tuner-generated swerve definition is the mechanical source of truth; one cached drive snapshot
  per cycle.
- Vision time is converted FPGA→CTRE once, at the sink; `samplePoseAt` uses the same epoch.
- BLine stays behind an adapter; the flip/mirror policy is single-source and part of the config hash.
- Static paths are the default; a replanner needs a deterministic budget, a feasible fallback and
  evidence it beats the static path.
- Path-following and assists submit intents; the controller evaluates in `Constrain`, never a direct
  device write.
- Auto phases finish on measured state with explicit soft/hard deadlines and a bounded recovery
  policy; a timeout is not success unless the phase contract says the fallback is valid.
- Lead time (start the intake before arrival, spin up before the shot) goes in the command composition
  you already have, before any scheduler.
- Cleanup clears path-follower rotation overrides by stopping submission.

## Templates and tests

`templates/drive/`, `templates/autos/`, `templates/game/autos/`, `templates/tests/`.

## Checklist

- [ ] New path/asset validated at startup; missing or orphan files fail loudly.
- [ ] Auto metadata (name, start pose, robots/alliances) present; start pose seeded through the
      coordinated estimator reset.
- [ ] Timeout outcomes explicit (`CONTINUE`/`SKIP`/`RETRY`/`SWITCH_ROUTE`/`ABORT_TO_SAFE`).
- [ ] Selected autos ran on hardware for both alliances once (`06 §7.2`).
