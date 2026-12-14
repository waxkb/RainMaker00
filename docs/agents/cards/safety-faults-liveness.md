# Card — Safety, faults, capability degradation, liveness, preflight

**Load when:** interlocks, limits, `SafeResponse`, disable behavior, fault policy, brownout behavior,
`GREEN/YELLOW/RED`, wiring watchdogs, or "what happens if X dies" is involved.
**Governing spec:** [`04 §6–8`](../../architecture/04-deterministic-runtime-arbitration-and-safety.md),
[`07 §2`](../../architecture/07-pragmatic-autonomy-and-match-operations.md).

## Hard rules

- Safety is a separate plane. It consumes the frozen cycle inputs and proposed requests; it never imports
  `GameCoordinator`, OI, autos, or the arbiter. It runs **after** arbitration and immediately before
  commit, and may modify, defer, or reject.
- Every safety modification logs: original request, final request, limiting constraint/fault ID.
  A silent clamp is a bug.
- `stop()` is not a safety specification. Four responses exist: `COAST_NO_TORQUE`,
  `BRAKE_NO_TORQUE`, `ACTIVE_HOLD`, `NO_OUTPUT`. A gravity-loaded arm is not automatically safe at
  zero duty; `ACTIVE_HOLD` is illegal on stale or invalid feedback. There is no decelerating-stop or
  retreat variant — those need pose validity and a collision-free path you do not have.
- Evaluation order is fixed: request validity → hardware-independent hard constraints → feedback
  validity → configured interlock pairs → dynamic/electrical envelope → fault degradation.
- Faults are a short table in code, not a framework: ID, scope, affected capabilities, detection +
  debounce + clear, severity (`INFO`/`DEGRADE`/`DISABLE_CAPABILITY`/`SAFE_MECHANISM`/`SAFE_ROBOT`),
  latch/reset authority, allowed intents, response. Retry limits live in the behavior that retries.
- Degradation is a configured **limit table**: condition → reduced speed/current/region. Not one
  global `ok` boolean, and not a fixed capability-name taxonomy. A named capability may be logged for
  the dashboard; what safety enforces is the table entry. One dead device does not disable the robot.
- Power: per-motor limits first, then a configured fixed-order shed list on measured voltage sag.
  There is no continuous allocator in the loop. Do not add one without a recorded failure that
  per-motor limits plus shedding did not prevent.
- An in-process watchdog is diagnostics, not containment. Containment is device-side: controller
  timeout/neutral behavior and hardware limits, checked once for the controller family. A background
  thread must never refresh a watchdog while control is stuck.
- Construction validates configuration; it never moves or zeroes a mechanism. Preflight never writes
  actuators and never suppresses a safe response. Only hard safety facts produce `RED`.

## Spec sections, in reading order

1. `04#6-safety-and-physical-constraint-resolution`, `#61-independent-safety-authority`,
   `#62-mechanism-specific-safe-responses`, `#63-layered-enforcement`.
2. `04#7-fault-and-capability-management`, `#71-fault-specification`,
   `#72-degraded-operation-is-a-limit-table`, `#73-power-as-a-shared-constraint`.
3. `04#8-lifecycle-and-failure-containment`, `#81-independent-liveness`,
   `#82-preflight-and-output-arming`.
4. `07#21-separate-monitoring-from-the-failure-it-detects`,
   `07#22-preflight-is-a-capability-and-output-arming-decision`, `07#23-livenesspreflight-evidence`.
5. `06#5-fault-injection` before claiming a fault path works.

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
- [ ] Disable behavior seen once on hardware at low energy (or explicitly flagged as unvalidated);
      failure-mode evidence is sampled per `06#11-what-is-deliberately-not-required`.
- [ ] Nothing in the "relax a limit" direction was added to pass a test or a driver request; test-only
      relaxation is a separate test configuration with a visible alert and no competition build.
- [ ] New degradation mode added as a limit-table entry (condition, allowed region), not a new state.
- [ ] Logs: `Safety/<fault>/…`, `Liveness/…`, `Preflight/…` names preserved.
- [ ] Docs updated where the response table changed — the table *is* the contract.

## Tests to add or update

Each fault: exact capability change, exact safe response, exact clear timing on the replay clock;
stale-feedback-while-moving; brownout shed order under simultaneous demand; process kill / main-loop
stall / CAN loss / restart at low energy; preflight `RED` blocks only the intended authority.
