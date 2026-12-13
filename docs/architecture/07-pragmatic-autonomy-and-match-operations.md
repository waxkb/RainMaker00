# 07 — Pragmatic Autonomy, Independent Liveness, and Match Operations

## 1. Purpose and adoption rule

This document adds three capabilities to the target architecture:

1. **Independent liveness and match-day preflight:** a main-loop/JVM failure must not leave motion dependent on that same failed software, and the exact deployed robot must produce an actionable readiness report.
2. **Temporal whole-robot scheduling:** existing drive and mechanism skills should overlap safely instead of waiting for one another unnecessarily.
3. **Time-synced external perception and a bounded world model:** optional coprocessors can contribute useful observations without becoming hidden robot-state writers or single points of failure.

These three capabilities each start with a small vertical slice and keep the existing simpler behavior
as the fallback.

| Capability | First useful implementation | Explicit initial non-goal |
| --- | --- | --- |
| Liveness + preflight | Read-only preflight report, validated device timeout behavior, and process-kill/stall tests | Claiming personnel safety or hard real-time guarantees from Java |
| Temporal scheduling | Two or three hand-authored timing templates over existing skills, with sequential fallback | Graph search, whole-robot MPC, or replanning every cycle |
| External perception + world model | One optional coprocessor, one observation type, bounded tracks, and full loss/replay handling | Opponent prediction, learned control, or dependence on ML for basic driving |

All three use the existing [cycle contract](04-deterministic-runtime-arbitration-and-safety.md):
observations enter acquisition, decisions consume the immutable snapshot, normal actions submit
intents, and only the runtime commits outputs. None creates a second actuator path, and none is worth
building before the simpler thing it replaces is working.

## 2. Independent liveness and match-day preflight

### 2.1 Separate monitoring from the failure it detects

A watchdog in the same main loop is diagnostics, not protection against that loop hanging; a Java
exception handler cannot guarantee anything after the JVM exits. Name the failure domain and the layer
that actually handles it:

| Failure | Handled by | Validate on hardware |
| --- | --- | --- |
| Main loop stops committing requests | Device timeout behavior + the mechanism's configured response | No stale request continues indefinitely; a gravity-loaded mechanism follows its configured response, not an assumed coast |
| Process crash or hang | Device behavior, roboRIO/DS lifecycle, restart policy | Outputs reach the real hardware state; restart does not drop or zero a mechanism; no stale intent restored |
| CAN or device connection fails | Acquisition validity, fault policy, device limits | Feedback invalidates within its consumer deadline; the mechanism's tested response runs |
| Camera/coprocessor dies | Source health + capability manager | Source invalidated promptly; base drive continues without a robot-code reboot |
| Logging storage fills | Logging supervisor, preflight policy | Loud and bounded; queues never block control |
| Dashboard disconnects | Robot lifecycle | No dashboard callback is needed to reach a safe state |

Requirements:

- Use supported WPILib/vendor watchdog, timeout, neutral-mode and disable behavior, and verify the
  firmware semantics instead of trusting a method name. That is the containment layer; this document
  does not add a second one.
- A heartbeat means a completed cycle (acquisition → arbitration → constraints → commit), never a live
  helper thread. No background thread may refresh a watchdog while control is stuck.
- No watchdog or preflight result may suppress a required safe response. "Preflight failed" is not a
  reason to release a brake. Say out loud that this is motion limiting, not personnel safety.

### 2.2 Preflight is a capability and output-arming decision

Preflight checks the robot that is actually deployed and prints a short report. It does not write
motors, and it is not a subsystem: it is a list of checks plus a three-state result.

```text
GREEN  — required capabilities and release identity are valid
YELLOW — degraded operation is possible; the report names what is lost
RED    — normal motion/task arming is inhibited for the affected capability
```

Whether a failure is robot-wide or disables one capability comes from the fault/capability policy, not
from a single global `preflightPassed` boolean. `RED` never blocks input acquisition, logging, health
reporting, or a configured safe response.

| Check | `GREEN` requires | Otherwise |
| --- | --- | --- |
| Robot/release identity | Known robot, matching deployed config, no unknown-hardware fallback | `RED` for that robot |
| Required CAN/devices | Required devices present with valid configuration | Missing optional source → `YELLOW`, capability lost |
| Mechanism starting state | Required absolute/limit sensors plausible | Dependent motion blocked; unrelated capabilities untouched |
| Vision/external compute | Calibration and pipeline identity present when required | `YELLOW`; precision assists unavailable |
| Auto/OI | Selected assets exist and the start-pose policy is valid | That auto cannot arm; teleop may remain |
| Logging/runtime | Writable destination or tested fallback | Team policy decides; control queues stay bounded |

Only **hard safety facts** block motion: no gyro, no required feedback, invalid calibration for the
mechanism being armed, missing auto asset. Everything else is a warning with a reason, because a
false `RED` on a competition robot costs more than the failure it was protecting against.

Three phases are enough:

1. **Construction:** validate the immutable configuration and report identity. Never move a mechanism.
2. **Disabled:** run the cheap continuous checks, plus an operator-initiated test mode that has
   explicit energy limits and hard safety. Never reachable from competition OI.
3. **Enable transition:** reevaluate the critical checks from the latest snapshot and start a fresh
   arbitration pass. An old `GREEN` is not a permanent authorization.

Do not run slow diagnostics in the control loop while enabled.

### 2.3 Liveness/preflight evidence

Log two things, under stable names, and stop there:

```text
Liveness/heartbeatAge, deviceTimeoutState, restartEvents
Preflight/overallStatus and Preflight/<check>/{status, reason, capability}
```

Evidence that the section works:

- Each mechanism's stale-request and disable behavior observed once on hardware at low energy. No
  inferred "safe" checkbox.
- A `RED` blocks only the intended authority and never disables safe responses or health reporting.
- A `YELLOW` names what is lost, in words a driver can act on.
- A restart cannot resurrect old ownership, an active path override, or a one-shot diagnostic motion.

## 3. Temporal whole-robot scheduling

### 3.1 Schedule existing skills; do not create another controller

A skill is an existing bounded behavior such as follow a path, deploy intake, acquire a piece, spin up a flywheel, aim, feed, or stow. Temporal scheduling coordinates **when those skills request resources**. It does not replace their feedback controllers, mechanism safety, or completion checks.

Each participating skill publishes a small struct:

```text
skill ID
required resources
measured success condition
expected duration and deadline
readiness lead time and the state used to estimate it
```

That last field is a prediction for scheduling only. Physical transitions still require measured
readiness and valid feedback: a schedule must never convert "should be ready" into permission to
fire, feed, or declare acquisition.

### 3.2 Start with authored temporal templates

The first implementation should not search arbitrary behavior graphs. A routine author declares a small template such as:

```text
Follow acquisition path
  ├─ deploy intake when path progress predicts DEPLOY_LEAD_TIME to arrival
  └─ run acquisition until measured acquisition or deadline

Follow scoring path
  ├─ request shooter preparation when predicted arrival is inside SPINUP_LEAD_TIME
  ├─ aim when pose/target integrity permits
  └─ feed only for a measured valid solution + readiness window
```

The scheduler evaluates these triggers in **ProduceIntent** from the current snapshot. Low-level trajectory generation remains in PlanAndControl. All requests still compete through arbitration; a background preparation request cannot silently overtake driver control or automatic recovery.

Initial rules:

- Fixed, configuration-driven lead times (or one simple characterized duration model). No allocation-heavy
  search in the trigger evaluation.
- Bound every wait, preparation request and replan. A stale plan cannot keep a mechanism running because
  its original deadline passed.
- Preserve reference continuity and safe handoff when skills start, end, or are displaced, and never let
  preparation seize translation or ignore a protective override.
- Collision feasibility stays with the interlocks ([05 §5.2](05-performance-controls-and-autonomy.md#52-coupled-motion)).
  Temporal overlap is not evidence that two motions can happen together.

Two or three templates is the deliverable. A scheduler that shifts start times or chooses among
templates is a later, separately justified step with a deterministic candidate order and a sequential
fallback — not the thing to build first.

### 3.3 Failure and fallback behavior

Every temporal plan has a sequential equivalent. On invalid pose, invalid readiness prediction,
resource denial, missed deadline or planner exception: keep still-valid requests through their normal
ownership rules, cancel plan-owned preparation that no longer has a purpose, then continue sequentially
when its preconditions hold — otherwise take the phase's declared `SKIP`, `SWITCH_ROUTE` or
`ABORT_TO_SAFE` outcome. Log the reason; a timeout is never measured success.

Disable invalidates plan ownership like any other intent. No delayed callback may start a skill after
the plan or robot mode changed.

### 3.4 Temporal evidence

Log the lead time you predicted, when the skill actually started and became ready, and which fallback
ran:

```text
Temporal/<skill>/predictedReady, actualStart, actualReady, limitingReason
Temporal/fallbackSelected, replanReason
```

Compare the template against the sequential version on the same field setup: completion time,
success, and any increase in safety interventions or driver overrides. Keep the template if it is
clearly faster and nothing got worse; delete it if not.

Minimum tests:

- Preparation begins at the intended predicted event for early, nominal and late readiness.
- Delayed readiness cannot trigger feed/score without measured readiness.
- Disable, auto→teleop, and displacement cannot launch delayed work.
- Identical logged inputs and lead times produce identical scheduling decisions.

## 4. Time-synced external perception and bounded world model

### 4.1 Use vendor time when it is already correct

A vendor pipeline that supplies a properly documented FPGA timestamp keeps using that path. Do not add
a custom synchronization protocol for architectural uniformity. The whole rule set is four lines:

- Receipt time is not capture time. Convert once, at the sink, and never present a receipt timestamp as
  a capture timestamp.
- If a source has its own clock and its capture timestamp is used for control, estimate the offset from
  measured data and account for drift. A constant measured at boot is not permanently valid. Document
  what the source's clock epoch and its capture/publication timestamps mean.
- If no defensible robot timestamp exists, mark time validity `UNKNOWN`/`INVALID`. Such data may support
  diagnostics, never latency-sensitive automatic release or precision motion.
- Reject or quarantine stale, future, duplicated and time-invalid observations per consumer policy. A
  later frame does not repair an older frame's timestamp.

The observation envelope carries source name, sequence, capture timestamp, receipt timestamp and time
validity. Nothing further about timing needs standardizing before a source actually demands it.

### 4.2 Coprocessors are optional observation sources

An external-compute adapter reports: connected/booted, heartbeat age, restart count, the
software/model identity, clock-sync quality, frame sequence, queue depth/drops, and
capture/inference/receipt timing. It drains immutable results into acquisition in deterministic
`(sourceTimestamp, sourceId, sequence)` order under the existing bounded-queue policy, and never mutates
the world model or estimator from a callback thread.

The coprocessor has no actuator or arbitration authority, and robot code never depends on a detector
process being alive to drive, apply safety, or run a degraded mode. Replay logs the outputs and health
metadata; it does not need identical neural-network inference.

### 4.3 The minimum world model

Start with the static field and at most one useful dynamic class, normally game pieces. A generic world
model is not required before the first detector has a demonstrated task.

A useful minimum is a bounded list of tracks built from this cycle's observations:

```text
track ID and type
field position, optional velocity
confidence and source provenance
first/last observation timestamps
TENTATIVE / CONFIRMED / COASTING / EXPIRED
```

The properties worth enforcing are all cheap and each prevents a real bug:

- Tracks are estimates, not ground truth. Every consumer states the confidence, freshness and spatial
  accuracy it needs.
- Association is deterministic, and an ambiguous observation may associate with nothing rather than
  teleport an existing track.
- Coasts are short and configured. Expired tracks cannot be resurrected by an old queued frame, and
  capacity/insertion/eviction are bounded so a detector burst cannot create unbounded work.
- Consumers read the same cycle's `WorldSnapshot` and never poll a detector queue or keep their own
  mutable track list.

Opponent tracking, identity across long occlusion and collision prediction stay optional research until
simple tracking is calibrated and actually used.

### 4.4 External-perception evidence

Log source health and time quality, then accepted/rejected observations, then track state:

```text
Perception/<source>/{heartbeat, restartCount, syncAge, timeValidity, droppedFrames}
Perception/<source>/accepted, rejected, reasons
WorldModel/{trackCountsByState, evictions, associationFailures}
Task/<consumer>/selectedTrack, selectionReason
```

Acceptance:

- Fault tests: disconnect, restart, heartbeat freeze, sync loss, duplicates/stale frames, non-finite payloads.
- Precision consumers stop using a source within their declared deadline.
- Track count, association work and queue use stay bounded under pathological input.
- Replaying the same logged observations reproduces association, track transitions and task selection.

Promotion needs a measured task result — acquiring a known game-piece class, for example — with the
driver/path fallback retained. A camera demo or a high detector confidence is not evidence.

## 5. Definition of done

The additions are delivering value when:

- A failed main loop or optional compute device has a demonstrated, contained hardware outcome, and a technician can explain match eligibility and degraded capabilities from one current preflight report.
- At least one temporal template reduces measured dead time while preserving measured success and all safety/runtime gates.
- External observations have defensible time/health metadata, bounded world-model behavior, deterministic decision replay, and a useful fallback when unavailable.

Until those gates pass, keep the corresponding implementation in reporting, test, or non-precision assist mode rather than making it a dependency of the competition robot. Promotion criteria are the adoption rule in [§1](#1-purpose-and-adoption-rule); shared release gates are [06 §7.2](06-verification-replay-and-release.md#72-required-gates).
