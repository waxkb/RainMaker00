# Card — Runtime, snapshots, and intent arbitration

**Load when:** the cycle order, the frozen cycle inputs, observation/freshness plumbing,
`IntentRequest`, ownership, fallback, or `CommandScheduler` wiring is involved.
**Governing spec:** [`04`](../../architecture/04-deterministic-runtime-arbitration-and-safety.md)
(also `01 §6–7`, `03 §3`).

## Hard rules

- Four stages, in this order: `Acquire` (sample, validate/fuse, freeze inputs), `Decide` (faults and
  capabilities, scheduler, candidates, one owner per resource), `Constrain` (control references, then
  limits/interlocks/responses), `Commit` (one request per actuator). No second pipeline in `periodic()`.
- The frozen cycle inputs are narrow and reused, never rebuilt per cycle, and they do **not** contain
  the safety verdict computed from them. Domain state stays with the object that produced it.
- Same-cycle semantics: cycle `N` outputs can only cause sensor effects in `N+1`. A vision frame
  drained in `N` may affect pose in `N`, never an earlier decision.
- Ownership is WPILib requirements first, declared resources second, a published priority third. Keep
  that order: it is why the arbiter is small.
- A candidate naming several resources is granted all of them or none.
- Highest priority wins. Two candidates at the **same** priority for one resource are a configuration
  error: neither wins, the resource falls back, and the conflict is logged. Never depend on submission,
  list, hash or `CommandScheduler` order.
- Ownership is recomputed every cycle; an ended command simply stops submitting. Stale and
  displaced writes fail by construction because commit checks the granted owner and cycle.
- **Cleanup never writes state.** `finallyDo`/`onEnd`/interrupt handlers stop submitting; they never
  set a wanted state, a default position, or a mechanism output.
- Held behaviors submit a candidate every cycle. A persistent mode is owned by an explicit mode
  manager, not an unowned write that survives forever.
- Disable clears ordinary ownership in one transaction. Device safety responses still execute.
- Acquisition is bounded: no unbounded `waitForAll`, no network call in the loop, explicit CAN
  timeouts, deterministic queue drain order, overflow = fault + logged consequence (never silent
  drop of control-relevant frames).
- Duplicate the *information*, not the API: timestamp, validity and source must exist for every
  control-relevant value even if the record shape differs. Add `sequence` when a source can reorder.

## Spec sections, in reading order

1. `04#1-purpose` — invariants (also in `AGENTS.md`).
2. `04#2-rate-and-execution-model` — what runs on-device vs. on the loop, 20 ms default.
3. `04#3-the-per-cycle-data-contract` — the four stages; `#scheduler-integration`,
   `#atomicity-and-same-cycle-semantics`.
4. `04#41-observation-envelope`, `#42-time-domains`, `#43-frozen-cycle-inputs`, `#44-acquisition-bounds`.
5. `04#51-requests-and-resources`, `#52-ownership-and-releases`, `#53-conflicts-displacement-and-fallback`,
   `#54-priority-is-policy-not-an-enum-substitute`.
6. `04#52-ownership-and-releases` — read this before "fixing" a conflict by hand: the answer is
   usually declaring a real priority or deleting a cleanup write.
7. `01#6-scheduler-and-lifecycle-specification`, `01#74-deterministic-replay-rules`,
   `03#33-scoped-commands`.

## Template entry points

`templates/framework/runtime/` (`DeterministicRuntime`, `CycleContext`, `SnapshotBuilder`,
`ProposedOutputs`, `ControlParticipant`, `StageTimer`, `SimulationRuntime`),
`templates/framework/observation/`, `templates/framework/snapshot/`, `templates/framework/time/`,
`templates/framework/intent/` (`IntentArbiter`, `IntentRequest`, `IntentSubmitter`,
`ResourceSet`), `templates/framework/lifecycle/`,
`templates/tests/ArbiterPropertyTest.java.template`, `templates/tests/ReplayDebouncerTest.java.template`.

## Checklist

- [ ] New decision input arrives through the snapshot, with timestamp + validity.
- [ ] New behavior submits an intent every cycle and stops submitting when it ends.
- [ ] Any new resource is added to the season resource set and to the priority table explicitly.
- [ ] Priority for the new behavior is stated against the priority table, not defaulted.
- [ ] Fallback for the resource is defined as a candidate at the lowest priority.
- [ ] Cleanup paths release by not submitting; nothing installs a state.
- [ ] Trace logging added under `Runtime/`, `Intent/`, `Snapshot/` as in `04#9-…`.
- [ ] No allocation or blocking call added in the steady-state control path.
- [ ] Replay: the decision is reproducible from logged inputs and config alone.

## Tests to add or update

Permutation-invariant arbitration outcome; equal-priority conflict grants nobody; stale write cannot
change ownership; all-or-nothing multi-resource grant; fallback at the exact logged cycle; same-cycle
visibility; queue overflow consequence; timing of submission vs. displacement (replay clock).
