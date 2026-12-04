# Card — Safety, faults, capability degradation, liveness, preflight

**Load when:** interlocks, limits, `SafeResponse`, disable behavior, fault policy, brownout/power
allocation, `GREEN/YELLOW/RED`, watchdogs, or "what happens if X dies" is involved.
**Governing spec:** [`06 §6–8`](../../architecture/06-deterministic-runtime-arbitration-and-safety.md),
[`09 §2`](../../architecture/09-pragmatic-autonomy-and-match-operations.md).

## Hard rules

- Safety is a separate plane. It consumes the snapshot and proposed requests; it never imports
  `GameCoordinator`, OI, autos, or the arbiter. It runs **after** arbitration and immediately before
  commit, and may modify, defer, or reject.
- Every safety modification logs: original request, final request, limiting constraint/fault ID.
  A silent clamp is a bug.
- `stop()` is not a safety specification. Choose and validate per mechanism: `COAST_NO_TORQUE`,
  `BRAKE_NO_TORQUE`, `ACTIVE_HOLD`, `CONTROLLED_STOP`, `SAFE_RETREAT`, `LIMIT_ONLY`, `NO_OUTPUT`.
  A gravity-loaded arm is not automatically safe at zero duty; `ACTIVE_HOLD` is illegal on stale or
  invalid feedback.
- Evaluation order is fixed: request validity → hardware-independent hard constraints → feedback
  validity → coupled geometry/collision → dynamic/electrical envelope → fault-specific degradation.
- Faults are data-driven policy with executable behavior: ID, scope, affected capabilities,
  detection + debounce + clear, severity (`INFO`/`DEGRADE`/`DISABLE_CAPABILITY`/`SAFE_MECHANISM`/
  `SAFE_ROBOT`), latching/reset authority, allowed intents, response, attempt/time budget, tests.
- Degradation is per capability (`LOCALIZATION_CONFIDENCE`, `ARM_FEEDBACK`, `PIECE_PRESENCE`,
  `SHOOTING`, `VISION_HEADING`, `DRIVE_TRACTION`), not one global `ok` boolean. One dead device does
  not disable the robot.
- Power is a shared robot budget, not a per-motor current limit: reserve steering and controlled
  stop before optional loads; log requested vs. granted and shed reasons.
- An in-process watchdog is diagnostics, not containment. Name the failure domain and the layer that
  handles it (device timeouts, neutral mode, hardware limits, DS/roboRIO lifecycle).
- Construction validates configuration; it never moves or zeroes a mechanism. Preflight never writes
  actuators and never suppresses a safe response.

## Spec sections, in reading order

1. `06#6-safety-and-physical-constraint-resolution`, `#61-independent-safety-authority`,
   `#62-mechanism-specific-safe-responses`, `#63-layered-enforcement`.
2. `06#7-fault-and-capability-management`, `#71-fault-specification`,
   `#72-capability-based-degraded-operation`, `#73-power-as-a-shared-constraint`.
3. `06#8-lifecycle-and-failure-containment`, `#81-independent-liveness`,
   `#82-preflight-and-output-arming`.
4. `09#21-separate-monitoring-from-the-failure-it-detects`,
   `09#22-preflight-is-a-capability-and-output-arming-decision`, `09#23-livenesspreflight-evidence`.
5. `08#5-fault-injection-matrix` before claiming a fault path works.

## Template entry points

`templates/framework/safety/` (`SafetyManager`, `DefaultSafetyManager`, `SafetyState`,
`SafeResponse`, `FaultSpec`, `FaultManager`, `Capability`),
`templates/config/Preflight.java.template`, `templates/framework/mechanism/MechanismConfig.java.template`
(safe/disabled responses live here), `templates/framework/safety/DefaultSafetyManager.java.template`
for the projection order.

## Checklist

- [ ] New actuation path names its hard constraints, its feedback-validity requirement, and its
      configured response for stale/invalid/disconnected feedback.
- [ ] New interlock has an ID, a debounce, a clear condition, a latch decision, and a test.
- [ ] Disable and fault behavior validated on hardware (or explicitly flagged as unvalidated).
- [ ] Nothing in the "relax a limit" direction was added to pass a test or a driver request; test
      -only relaxation is a separate test config with a visible alert and no competition build.
- [ ] New capability added to the capability set, with degraded and unavailable semantics.
- [ ] Logs: `Safety/<fault>/…`, `Liveness/…`, `Preflight/…` names preserved.
- [ ] Docs updated where the response table changed — the table *is* the contract.

## Tests to add or update

Each fault: exact capability change, exact safe response, exact recovery/clear timing on the replay
clock; alternating random request/fault/mode sequences (model-based); power allocation under
worst-case simultaneous demand; stale-feedback-while-moving; process kill / main-loop stall / CAN loss
/ restart at low energy; preflight `RED` blocks only the intended authority.
