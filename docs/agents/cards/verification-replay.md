# Card — Verification, replay, release

**Load when:** writing tests, adding a stored replay scenario, investigating a divergence, measuring
performance, or preparing a release.
**Governing spec:** [`06`](../../architecture/06-verification-replay-and-release.md),
`05 §2/§9`, `04 §9`.

## Hard rules

- The deterministic decision core (acquisition → estimation → safety → intent → arbitration →
  constraints → committed requests) must be reproducible from logged observations + configuration
  alone. Anything outside that envelope (vendor control loops, wall clock, dashboard writes) is
  declared, not assumed.
- Replay is a debugging tool, not a gate. It answers "which cycle did the decision change, and from
  what inputs" — it does not prove the original decision was right.
- Replay comparison is cycle-by-cycle over grants, faults, safety decisions and committed requests.
  Configuration is recorded so a changed decision is distinguishable from a changed input.
- Tests assert outcomes, not absence of exceptions. Fixed-step simulation, same decision code and
  configuration as production.
- Test at the layer the bug lives in: pure test for policy/arbitration/safety, controller/estimator
  tests across the valid domain, sim assertions for physical outcomes, hardware bring-up for the rest.
- Property tests only where the property is cheap and genuinely order-dependent. Arbitration
  determinism under candidate permutation is the one that pays; a model-based harness is optional, and
  if you build one its failing seeds are the point.
- Three runtime numbers are gated (main-loop p50/p95/p99, overrun rate, steady-state allocation —
  `05#2-performance-contract`). Everything else is measured when you suspect it. No waiver process: a
  number bad enough to block becomes a checkable fact in `06#72-required-gates`.

## Spec sections, in reading order

1. `06#21-boundary`, `#22-replay-envelope`, `#23-equivalence-rules`.
2. `06#31-what-to-keep`, `#32-execution-cadence`, `#33-triage`.
3. `06#41-unit-scenario-and-property-tests`, `#42-controller-and-estimator-tests`,
   `#43-simulation-assertions`, `#44-hardware-verification`.
4. `06#5-fault-injection`, `06#61-runtime-instrumentation`, `#62-distributions-and-comparisons`,
   `#63-does-it-actually-work`.
5. `05#2-performance-contract`, `05#9-required-performance-scorecard`.
6. `06#72-required-gates`, `#73-measured-numbers-are-reported-not-gated`, `#8-definition-of-done`,
   `04#9-required-decision-trace-and-acceptance-gates`.

## Template entry points

`templates/tests/` — `FakeClock`, `FakeSnapshot`, `FakeMotorIO`, `ArbiterPropertyTest`,
`VisionFilterTest`, `MechanismSimTest`, `ReplayDebouncerTest`; `templates/framework/runtime/StageTimer`,
`templates/verify/check_boundaries.sh`.

## Checklist

- [ ] New decision logic has a test at its own layer, not only a happy-path example.
- [ ] Every threshold in a test comes from config or a spec citation, not a literal guess.
- [ ] New log names are stable and appear in the replay comparison.
- [ ] Performance-sensitive change measured before/after, or explicitly noted as unmeasured.
- [ ] A fault path you touched has a row in `06#5-fault-injection`.
- [ ] A bug that took more than an hour to find left a stored replay scenario behind.

## Tests to add or update

Permutation determinism; stale-write and displacement races; simultaneous request conflicts; queue
overflow and backlog bounds; sim physical bounds and path tracking error; fault → exact
capability/response; a stored log for any decision divergence.
