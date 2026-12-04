# Card — Runtime, snapshots, and intent arbitration

**Load when:** the cycle order, `RobotSnapshot`, observation/freshness plumbing, `IntentRequest`,
leases/epochs, preemption, fallback, or `CommandScheduler` wiring is involved.
**Governing spec:** [`06`](../../architecture/06-deterministic-runtime-arbitration-and-safety.md)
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
- Epoch increments on **every** ownership transfer, including transfer to fallback. Stale renewals
  and stale releases must fail by construction; releases are idempotent.
- Held things renew every cycle and expire after a configured small number of missed renewals. A
  persistent mode is a renewable lease with an owner, not an unowned write that survives forever.
- Disable invalidates ordinary leases in one transaction. Device safety responses still execute.
- Acquisition is bounded: no unbounded `waitForAll`, no network call in the loop, explicit CAN
  timeouts, deterministic queue drain order, overflow = fault + logged consequence (never silent
  drop of control-relevant frames).
- Duplicate the *information*, not the API: timestamp, sequence, validity and source must exist for
  every control-relevant value even if the record shape differs.

## Spec sections, in reading order

1. `06#1-purpose` — invariants (also in `AGENTS.md`).
2. `06#2-rate-and-execution-model` — what runs on-device vs. on the loop, 20 ms default.
3. `06#3-the-per-cycle-data-contract` — the 9 phases; `#scheduler-integration`,
   `#atomicity-and-same-cycle-semantics`.
4. `06#41-observation-envelope`, `#42-time-domains`, `#43-robot-snapshot`, `#44-acquisition-bounds`.
5. `06#51-requests-and-resources`, `#52-leases-and-epochs`, `#53-deterministic-resolution-algorithm`,
   `#54-priority-is-policy-not-an-enum-substitute`.
6. `06#55-the-motivating-conflict-resolved` — read this before "fixing" a conflict by hand.
7. `01#6-scheduler-and-lifecycle-specification`, `01#74-deterministic-replay-rules`,
   `03#33-scoped-commands`.

## Template entry points

`templates/framework/runtime/` (`DeterministicRuntime`, `CycleContext`, `SnapshotBuilder`,
`ProposedOutputs`, `ControlParticipant`, `StageTimer`, `SimulationRuntime`),
`templates/framework/observation/`, `templates/framework/snapshot/`, `templates/framework/time/`,
`templates/framework/intent/` (`IntentArbiter`, `IntentRequest`, `OwnerToken`, `LeasePolicy`,
`PreemptionPolicy`, `ResourceSet`), `templates/framework/lifecycle/`,
`templates/tests/ArbiterPropertyTest.java.template`, `templates/tests/ReplayDebouncerTest.java.template`.

## Checklist

- [ ] New decision input arrives through the snapshot, with timestamp + validity.
- [ ] New behavior submits an intent; it holds a token and releases only that token.
- [ ] Any new resource is added to the season resource set and to the priority table explicitly.
- [ ] Preemption policy (`REJECT`/`PREEMPT`/`SUSPEND`) stated for the new owner, not defaulted.
- [ ] Fallback for the resource is defined and produces a new epoch.
- [ ] Trace logging added under `Runtime/`, `Intent/`, `Snapshot/` as in `06#9-…`.
- [ ] No allocation or blocking call added in the steady-state control path.
- [ ] Replay: the decision is reproducible from logged inputs and config alone.

## Tests to add or update

Permutation-invariant arbitration outcome; stale release cannot change ownership; composite grant
atomicity; lease expiry/fallback at exact logged times; same-cycle visibility; queue overflow
consequence; timing of renewal vs. expiry (replay clock, not wall clock).
