# Card — Runtime, safety, liveness

**Load when:** the cycle order, frozen cycle inputs, observation/freshness plumbing, `IntentRequest`,
ownership, fallback, `CommandScheduler` wiring, safety projection, faults/capabilities, power
shedding, liveness, or preflight is involved.
**Governing spec:** [`04`](../../architecture/04-deterministic-runtime-arbitration-and-safety.md) whole;
[07 §2](../../architecture/07-pragmatic-autonomy-and-match-operations.md); also `01 §6–7`, `03 §3`.

## Read in this order

1. `04#1-purpose` — the nine invariants (normative only there).
2. `04#3-the-per-cycle-data-contract` — Acquire/Decide/Constrain/Commit, same-cycle semantics.
3. `04#4-inputs-time-and-freshness` — observation envelope, time domains, frozen inputs, acquisition bounds.
4. `04#5-intent-arbitration` — resources, ownership, conflicts, priority policy.
5. `04#6-safety-and-physical-constraint-resolution` — independent safety, four safe responses, layers.
6. `04#7-fault-and-capability-management` — fault records, degraded limit table, power layers.
7. `04#8-lifecycle-and-failure-containment`, `04#9-required-decision-trace-and-acceptance-gates`.
8. `07#2-independent-liveness-and-match-day-preflight` — device containment, preflight GREEN/YELLOW/RED.
9. `01#6-scheduler-and-lifecycle-specification`, `03#33-scoped-commands`.

## Rules that bite

- One ownership system per authority: a `Resource`-governed mechanism is owned by the arbiter only —
  no `requires()`/`addRequirements()` on it. WPILib requirements are for commands with no runtime
  actuator.
- An ended command stops submitting. **Cleanup never writes state** (`finallyDo`/`onEnd`/interrupt,
  `onDisable`, mode hooks); the next cycle commits disabled responses.
- Equal priority: the incumbent keeps the resource. A tie between two non-incumbents is a configuration
  error — nobody wins, log both, fall back.
- Multi-resource candidates are granted all or none.
- Duplicate the information (timestamp, validity, source), not the API shape; freshness is the
  consumer's. `STALE` is derived by the consumer; for a device-held value the timestamp is the refresh
  time, so age is link liveness, not measurement age.
- Requests are issued, not acknowledged: log issued request plus a later snapshot's readback; there is
  no per-request accept/reject on CAN.
- Safety is not an intent: it runs after arbitration, records original/final request and limiting
  constraint, and is never suppressed by preflight or a watchdog. Its `assess` reads frozen inputs only.
- Disable clears ordinary ownership in one transaction; device safety responses still execute.
- No continuous power allocator: per-motor limits, then a fixed-priority shed list.

## Templates and tests

`templates/framework/runtime/`, `templates/framework/observation/`, `templates/framework/snapshot/`,
`templates/framework/time/`, `templates/framework/intent/`, `templates/framework/safety/`,
`templates/framework/lifecycle/`, `templates/config/Preflight.java.template`,
`templates/tests/ArbiterPropertyTest.java.template`, `templates/tests/ReplayDebouncerTest.java.template`.

## Checklist

- [ ] New decision input arrives through the snapshot with timestamp + validity.
- [ ] New behavior submits every cycle, stops submitting on end, and its priority/fallback is in the
      season table.
- [ ] Fault and stale-input response for anything touched has a row in the limit table and a test.
- [ ] `./templates/verify/check_boundaries.sh` passes.
