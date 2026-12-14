# Card — Drive, odometry, path following, autonomous routines

**Load when:** swerve config/odometry, drive commands and assists, BLine paths, auto selection or
auto phase sequencing is involved.
**Governing spec:** [`01 §4–5`](../../architecture/01-core-framework-spec.md),
[`05 §4`](../../architecture/05-performance-controls-and-autonomy.md), `03 §7`.

## Hard rules

- Drive layer exposes a game-facing contract: state, poses (estimated **and** timestamped), speeds,
  constraint-aware requests. It does not know field landmarks, game targets, or scoring sequences.
- Path following submits a path/trajectory **intent**; the controller evaluates after arbitration
  from the same frozen cycle inputs. Path commands never write module outputs directly.
- BLine only: drive/autos may not import PathPlanner (`templates/verify/check_boundaries.sh`
  enforces this). BLine geometry/constraints come from the per-drivetrain `deploy/autos/config.json`;
  follower gains from `BLinePathFollowerConfig`. No second unrelated constants block.
- Alliance mirroring is explicit and tested; paths, start poses, and field-relative requests are
  defined in one place, not mirrored ad hoc at call sites.
- Startup validation: vendordep present, path assets present, config parsed, geometry sane. Refuse to
  run with a mismatched deploy bundle.
- Autos are bounded phase graphs, not a script of sleeps: each phase declares entry conditions,
  success/completion criteria, time budget, recovery, and what it does when a capability is missing.
  Measured state, not elapsed time, ends a phase where a sensor exists.
- Driver assists own only the resources explicitly granted; driver translation may stay a separate
  resource. Assistance never silently overrides a primary action.
- Constraint-aware motion generation (accel/velocity/traction/current) happens before commit; the
  planner and the safety filter share the same validated geometry/config.
- No per-path hard-coded gains; no absolute field coordinates scattered through commands.

## Spec sections, in reading order

1. `01#41-integration-requirements`, `#42-drive-facing-api`, `#43-vision-to-odometry-data-flow`.
2. `01#51-vendordep-and-deploy-assets`, `#52-adapter-contract`, `#53-alliance-and-mirroring`,
   `#54-startup-validation`, `#55-output-path`.
3. `05#41-state-and-reference`, `#42-constraint-aware-motion-generation`,
   `#43-tracking-and-driver-assistance`, `#44-path-following-versus-replanning`.
4. `03#7-autonomous-behavior-graphs`, `#71-layering`, `#72-phase-requirements`,
   `#73-auto-setup-and-release-checklist`.
5. `templates/autos/README.md` for the "just add paths" deploy layout.

## Template entry points

`templates/drive/` — `DriveConfig`, `DriveSignals`, `DriveCommands`, `BLinePathFollower`,
`BLinePathFollowerConfig`; `templates/autos/` — `BLinePathChooser`, `config.json`, `paths/`;
`templates/game/autos/` — `AutoRoutine`, `AutoRegistry`; `templates/vendordeps/`.

## Checklist

- [ ] New drive request goes through the constraint/commit path, with resource ownership.
- [ ] Any new pose consumer handles stale pose explicitly (fallback or refusal, not last-known pose).
- [ ] Path/auto asset referenced by name exists in `deploy/autos/`; missing asset fails loudly.
- [ ] Alliance handling applied once, at the boundary, with a round-trip test.
- [ ] Auto phase has a time budget and a recovery/abort path; no unbounded wait.
- [ ] Tracking/limit rates/accel numbers come from config, not literals in a command.

## Tests to add or update

Alliance transforms round-trip; path asset presence/parse; drive request constraint projection;
assist vs. driver resource conflict; auto phase success/failure/timeout/recovery; start-pose
validation; pose staleness does not silently feed a path follower; sim path tracking error bounds.
