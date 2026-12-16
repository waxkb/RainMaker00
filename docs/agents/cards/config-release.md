# Card — Config, release, verification, replay

**Load when:** config records, robot identity, tuning gate, release provenance/preflight, tests,
replay, release gates, or "where does this constant belong?".
**Governing spec:** [`00`](../../architecture/00-codebase-tier-map.md) §3–5,
[`01 §2/§7`](../../architecture/01-core-framework-spec.md),
[`06`](../../architecture/06-verification-replay-and-release.md) whole,
[`07 §2.2`](../../architecture/07-pragmatic-autonomy-and-match-operations.md).

## Read in this order

1. `00#3-configuration-ownership-matrix`, `00#4-reuse-acceptance-rule-for-every-component`,
   `00#5-expiry-and-retirement-rule`.
2. `01#2-composition-root-and-robot-variants`, `01#7-logging-telemetry-and-replay-specification`.
3. `06#2-deterministic-decision-core`, `06#3-match-logs`.
4. `06#4-test-architecture`, `06#5-fault-injection`.
5. `06#1-objective` — including what is deliberately not required; `06#7-release-gates-and-provenance`.
6. `07#22-preflight-is-a-capability-and-output-arming-decision`.

## Rules that bite

- IDs, geometry, gains, transforms and setpoints are constructor-injected config, validated per robot;
  no placeholder calibration or unknown-robot fallback ships.
- Decision code never reads DS/NT/filesystem/wall clock; timers and debounces use the replay-aware
  clock, and external inputs are AutoLogged once per loop.
- Provenance is recorded, not a boot gate; a hash mismatch is a `YELLOW` preflight note.
- Deadlines that can change a decision use the replay-aware clock; WPILib `withTimeout`/`deadlineFor`/
  `raceWith` read wall time (`06 §2.1`). Measured performance read by a decision is logged as an input.
- Replay reproduces decisions, not device or JVM timing (`06 §2.3`); no estimator-acceptance count the
  vendor does not expose.
- Release gates are the short list in `06 §7.2`; measured numbers are reported, not gated.
- Tests assert outcomes at their layer: policy against fake snapshots, controller/estimator across the
  valid domain, fixed-step sim asserting physical outcomes, hardware bring-up ladder low-energy first.
- Fault injection covers the rows someone has a reason to doubt; for each check detection, active
  behavior and clearing.
- Before building an evidence requirement that looks expensive, check `06 §1.1` and build the cheap
  half only.

## Templates and tests

`templates/config/`, `templates/framework/config/`, `templates/verify/check_boundaries.sh`,
`templates/tests/`, `templates/MANIFEST.md`.

## Checklist

- [ ] Config changed → validated at construction, hash/log reflects it; no test-only relaxation in a
      competition build.
- [ ] `./templates/verify/check_boundaries.sh` passes; decision code has no unlogged input.
- [ ] Tests and a replay (if a log matters) pass; divergence explained or trace regenerated.
- [ ] Preflight `GREEN`, or `YELLOW` with the lost capability named and accepted.
