# Card — Runtime, snapshots, and intent arbitration

**Load when:** the cycle order, `RobotSnapshot`, observation/freshness plumbing, `IntentRequest`,
ownership, fallback, or `CommandScheduler` wiring is involved.
**Governing spec:** [`04`](../../architecture/04-deterministic-runtime-arbitration-and-safety.md)
(also `01 §6–7`, `03 §3`).

## Hard rules

- The runtime owns the nine phase order. Subsystems and commands do not get to choose a different
  order or add a second hidden pipeline in `periodic()`.
- One immutable snapshot per cycle. Acquisition happens before estimation; estimation before safety;
  safety before intent; **all** candidates collected before any grant; grants before control;
  constraints before output commit.
- Same-cycle semantics: cycle `N` outputs can only cause sensor effects in `N+1`. A vision frame
  drained in `N` may affect pose in `N`, never an earlier decision.
- Grants are all-or-nothing per resource set. A partially-granted composite behavior is a failure,
  not a half-running behavior.
- Ordering is deterministic: mode priority → incumbency → stable registered request ID. Never list
  insertion order, hash iteration, callback order, or `CommandScheduler` registration order.
- Ownership is recomputed every cycle; an ended command simply stops submitting. Stale and
  displaced writes must fail by construction because commit checks the granted owner and cycle.
- Held behaviors submit a candidate every cycle. A persistent mode is owned by an explicit mode
  manager, not an unowned write that survives forever.
- Disable clears ordinary ownership in one transaction. Device safety responses still execute.
- Acquisition is bounded: no unbounded `waitForAll`, no network call in the loop, explicit CAN
  timeouts, deterministic queue drain order, overflow = fault + logged consequence (never silent
  drop of control-relevant frames).
- Duplicate the *information*, not the API: timestamp, sequence, validity and source must exist for
  every control-relevant value even if the record shape differs.

## Spec sections, in reading order

1. `04#1-purpose` — invariants (also in `AGENTS.md`).
2. `04#2-rate-and-execution-model` — what runs on-device vs. on the loop, 20 ms default.
3. `04#3-the-per-cycle-data-contract` — the 9 phases; `#scheduler-integration`,
   `#atomicity-and-same-cycle-semantics`.
4. `04#41-observation-envelope`, `#42-time-domains`, `#43-robot-snapshot`, `#44-acquisition-bounds`.
5. `04#51-requests-and-resources`, `#52-ownership-and-releases`, `#53-deterministic-resolution-algorithm`,
   `#54-priority-is-policy-not-an-enum-substitute`.
6. `04#52-ownership-and-releases` — displacement leaves a reason in the trace; read this before "fixing" a conflict by hand.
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
- [ ] Fallback for the resource is defined as a candidate subject to arbitration.
- [ ] Trace logging added under `Runtime/`, `Intent/`, `Snapshot/` as in `04#9-…`.
- [ ] No allocation or blocking call added in the steady-state control path.
- [ ] Replay: the decision is reproducible from logged inputs and config alone.

## Tests to add or update

Permutation-invariant arbitration outcome; stale write cannot change ownership; composite grant
atomicity; ownership transfer/fallback at exact logged times; same-cycle visibility; queue overflow
consequence; timing of submission vs. displacement (replay clock, not wall clock).
