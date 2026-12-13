# Card — Verification, replay regression, performance gates

**Load when:** writing tests, adding a replay corpus entry, measuring/judging performance, fixing a
replay divergence, or preparing a release.
**Governing spec:** [`06`](../../architecture/06-verification-replay-and-release.md),
`05 §2/§9`, `04 §9`.

## Hard rules

- The deterministic decision core (acquisition → estimation → safety → intent → arbitration →
  constraints → committed requests) must be reproducible from logged observations + config alone.
  Anything outside the envelope (vendor control loops, wall clock, dashboard writes) is declared.
- Replay comparison is cycle-by-cycle over grants, faults, safety decisions, and committed requests;
  configuration and calibration hashes are part of the input set, so a hash change cannot masquerade
  as nondeterminism.
- Tests assert outcomes, not absence of exceptions. Fixed-step simulation, same decision code and
  config as production.
- Test at the right layer: pure/property/model-based for policy, controller/estimator tests over the
  whole valid domain, sim assertions for physical outcomes, hardware checkout for the rest.
- Required properties include: deterministic arbitration under permutation; stale write never
  changes ownership; atomic composite grants; exact ownership-transfer/fallback times; safety always
  dominates; finite/unit-valid/within-envelope requests; invalid sensor never yields readiness;
  alliance round-trip; debounce/latch/recovery on replay time; no hash-iteration/wall-clock/unseeded
  randomness dependence.
- Persist failing seeds and minimized traces in the corpus. A fixed bug gets a corpus entry, not just
  a unit test.
- Performance is a gate, not a vibe: p50/p95/p99 loop duration, overruns, jitter, allocation, GC,
  OI→grant→output latency, queue depth/drops, CAN utilization. Tightening is free; loosening needs a
  recorded engineering reason.
- "The robot looked fine" is not a waiver. A failed numerical gate blocks promotion.

## Spec sections, in reading order

1. `06#21-boundary`, `#22-replay-envelope`, `#23-equivalence-rules`.
2. `06#31-corpus-contents`, `#32-execution-cadence`, `#33-automated-triage`.
3. `06#41-pure-unit-and-property-tests`, `#42-controller-and-estimator-tests`,
   `#43-simulation-assertions`, `#44-hardware-verification`.
4. `06#5-fault-injection-matrix`, `06#61-runtime-instrumentation`, `#62-distributions-and-comparisons`.
5. `05#2-performance-contract` (budgets table), `05#9-required-performance-scorecard`.
6. `06#72-required-gates`, `#73-scorecard-reporting-gates`, `#8-definition-of-done`, `04#9-required-decision-trace-and-acceptance-gates`.

## Template entry points

`templates/tests/` — `FakeClock`, `FakeSnapshot`, `FakeMotorIO`, `ArbiterPropertyTest`,
`VisionFilterTest`, `MechanismSimTest`, `ReplayDebouncerTest`; `templates/framework/runtime/StageTimer`,
`templates/verify/check_boundaries.sh`.

## Checklist

- [ ] New decision logic has a property/model-based test, not only a happy-path example.
- [ ] Every cited threshold in a test comes from config or a spec citation, not a literal guess.
- [ ] New log names are stable and covered by the replay comparison.
- [ ] Performance-sensitive change measured before/after on target hardware or an explicit note.
- [ ] Fault path added to the injection matrix, not just unit-tested in isolation.
- [ ] Failing seed/trace preserved if a randomized test found the bug.

## Tests to add or update

Permutation determinism; stale-write and displacement races; simultaneous request conflicts;
queue overflow and backlog bounds; sim physical bounds and path tracking error; fault injection →
exact capability/response/recovery; replay corpus entry for any decision divergence.
