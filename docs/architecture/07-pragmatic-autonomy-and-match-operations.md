# 07 — Independent Liveness, Optional Perception, and Match Operations

## 1. Purpose and adoption rule

This document adds two capabilities to the target architecture:

1. **Independent liveness and match-day preflight:** a main-loop/JVM failure must not leave motion dependent on that same failed software, and the exact deployed robot must produce an actionable readiness report.
2. **Optional external perception:** a coprocessor may contribute observations without becoming a hidden robot-state writer or a single point of failure.

Each starts with a small vertical slice and keeps the existing simpler behavior as the fallback.

| Capability | First useful implementation | Explicit initial non-goal |
| --- | --- | --- |
| Liveness + preflight | Read-only preflight report, validated device timeout behavior, and process-kill/stall tests | Claiming personnel safety or hard real-time guarantees from Java |
| External perception | One optional coprocessor, one observation type, full loss and replay handling | Object tracks, opponent prediction, learned control, or dependence on ML for basic driving |

Two designs that used to live here are deliberately absent: a temporal whole-robot scheduler and a
bounded world model with track lifecycle and deterministic association. Both were fully specified with
no task behind them. Lead time belongs inside command composition you already have
([05 §8.4](05-performance-controls-and-autonomy.md#84-lead-time-over-existing-skills)), and a detector
does not need a track manager until something consumes tracks. The removed material is preserved as
history in [`../refactor/06-deferred-designs.md`](../refactor/06-deferred-designs.md).

Both capabilities use the existing [cycle contract](04-deterministic-runtime-arbitration-and-safety.md):
observations enter `Acquire`, decisions consume the frozen cycle inputs, normal actions submit intents,
and only the runtime commits outputs. Neither creates a second actuator path, and neither is worth
building before the simpler thing it replaces is working.

## 2. Independent liveness and match-day preflight

### 2.1 Separate monitoring from the failure it detects

A watchdog in the same main loop is diagnostics, not protection against that loop hanging; a Java
exception handler cannot guarantee anything after the JVM exits. Name the failure domain and the layer
that actually handles it:

| Failure | Handled by | Verified once |
| --- | --- | --- |
| Main loop stops committing requests | Device timeout behavior + the mechanism's configured response | No stale request continues indefinitely; a gravity-loaded mechanism follows its configured response, not an assumed coast |
| Process crash or hang | Device behavior, roboRIO/DS lifecycle, restart policy | Outputs reach the real hardware state; restart does not drop or zero a mechanism; no stale intent restored |
| CAN or device connection fails | Acquisition validity, fault policy, device limits | Feedback invalidates within its consumer deadline; the mechanism's tested response runs |
| Camera/coprocessor dies | Source health + capability manager | Source invalidated promptly; base drive continues without a robot-code reboot |
| Logging storage fills | Logging supervisor, preflight policy | Loud and bounded; queues never block control |
| Dashboard disconnects | Robot lifecycle | No dashboard callback is needed to reach a safe state |

One representative device per controller family is enough evidence for a row. The
mechanism × failure-mode matrix is not required
([06 §1.1](06-verification-replay-and-release.md#11-what-is-deliberately-not-required)).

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

- Stale-request and disable behavior observed once at low energy on a representative device. No inferred
  "safe" checkbox.
- A `RED` blocks only the intended authority and never disables safe responses or health reporting.
- A `YELLOW` names what is lost, in words a driver can act on.
- A restart cannot resurrect old ownership, an active path override, or a one-shot diagnostic motion.

## 3. Optional external perception

### 3.1 Use vendor time when it is already correct

A vendor pipeline that supplies a properly documented FPGA timestamp keeps using that path. Do not add
a custom synchronization protocol for architectural uniformity. The whole rule set is four lines:

- Receipt time is not capture time. Convert once, at the sink, and never present a receipt timestamp as
  a capture timestamp.
- If a source has its own clock and its capture timestamp is used for control, estimate the offset from
  measured data and account for drift. A constant measured at boot is not permanently valid. Document
  what the source's clock epoch and its capture/publication timestamps mean.
- If no defensible robot timestamp exists, mark time validity `UNKNOWN`/`INVALID`. Such data may support
  diagnostics, never latency-sensitive automatic release or precision motion.
- Reject stale, future, duplicated and time-invalid observations per consumer policy. A later frame does
  not repair an older frame's timestamp.

Capture timestamp plus time validity is the standard envelope; a source whose results can arrive out of
order adds `receivedTimestampSeconds` and `sequence`. Nothing further about timing needs standardizing
before a source actually demands it.

### 3.2 A coprocessor is an optional observation source

An external-compute adapter reports: connected/booted, heartbeat age, restart count, the
software/model identity, clock-sync quality, frame sequence, queue depth/drops, and
capture/inference/receipt timing. It drains immutable results into `Acquire` in deterministic
`(sourceTimestamp, sourceId)` order under the existing bounded-queue policy, and never mutates the
estimator from a callback thread.

The coprocessor has no actuator or arbitration authority, and robot code never depends on a detector
process being alive to drive, apply safety, or run a degraded mode. Replay logs the outputs and health
metadata; it does not need identical neural-network inference.

A detector result is an observation with provenance, not a fact. The consumer that acts on it declares
the confidence, freshness and spatial accuracy it needs, and must also have a fallback that works when
the detector is absent.

### 3.3 Evidence

```text
Perception/<source>/{heartbeat, restartCount, syncAge, timeValidity, droppedFrames}
Perception/<source>/accepted, rejected, reasons
Task/<consumer>/<what it consumed>, selectionReason
```

Acceptance:

- Fault tests: disconnect, restart, heartbeat freeze, sync loss, duplicates/stale frames, non-finite payloads.
- Precision consumers stop using a source within their declared deadline.
- Queue use and per-cycle work stay bounded under pathological input.
- Replaying the same logged observations reproduces the accepted set and the consumer decision.

Promotion needs a measured task result — acquiring a known game-piece class, for example — with the
driver/path fallback retained. A camera demo or a high detector confidence is not evidence.

## 4. Definition of done

The additions are delivering value when:

- A failed main loop or optional compute device has a demonstrated, contained hardware outcome, and a technician can explain match eligibility and degraded capabilities from one current preflight report.
- External observations have defensible time/health metadata, bounded per-cycle work, deterministic decision replay, and a useful fallback when unavailable.

Until those gates pass, keep the corresponding implementation in reporting, test, or non-precision assist mode rather than making it a dependency of the competition robot. Promotion criteria are the adoption rule in [§1](#1-purpose-and-adoption-rule); shared release gates are [06 §7.2](06-verification-replay-and-release.md#72-required-gates).
