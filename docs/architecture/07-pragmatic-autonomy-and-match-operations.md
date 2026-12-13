# 07 — Pragmatic Autonomy, Independent Liveness, and Match Operations

## 1. Purpose and adoption rule

This document adds three capabilities to the target architecture:

1. **Independent liveness and match-day preflight:** a main-loop/JVM failure must not leave motion dependent on that same failed software, and the exact deployed robot must produce an actionable readiness report.
2. **Temporal whole-robot scheduling:** existing drive and mechanism skills should overlap safely instead of waiting for one another unnecessarily.
3. **Time-synced external perception and a bounded world model:** optional coprocessors can contribute useful observations without becoming hidden robot-state writers or single points of failure.

These three capabilities each start with a small vertical slice and retain the existing simpler behavior as their fallback.

| Capability | First useful implementation | Explicit initial non-goal |
| --- | --- | --- |
| Liveness + preflight | Read-only preflight report, validated device timeout behavior, and process-kill/stall tests | Claiming personnel safety or hard real-time guarantees from Java |
| Temporal scheduling | Two or three hand-authored timing templates over existing skills, with sequential fallback | General graph search, whole-robot MPC, or replanning every cycle |
| External perception + world model | One optional coprocessor, one observation type, bounded tracks, and full loss/replay handling | Opponent prediction, learned control, or dependence on ML for basic driving |

All three use the existing [cycle contract](04-deterministic-runtime-arbitration-and-safety.md): observations enter acquisition, decisions consume the immutable snapshot, normal actions submit intents, and only the runtime commits outputs. None creates a second actuator path.

Promotion requires the fault tests here and improvement or preservation of the relevant [physical and runtime scorecards](05-performance-controls-and-autonomy.md).

## 2. Independent liveness and match-day preflight

### 2.1 Separate monitoring from the failure it detects

A watchdog running in the same main loop is useful diagnostics, but it is not independent of a main-loop hang. Likewise, a Java exception handler cannot guarantee a safe result after the JVM exits. The liveness design must name the failure domain and the layer that actually handles it.

| Failure | Required handling layer | Required behavior to validate on hardware |
| --- | --- | --- |
| Main loop stops committing fresh requests | Supported device/controller timeout behavior plus configured mechanism response | No indefinite continuation of an unsafe stale request; a gravity-loaded mechanism follows its validated response rather than an assumed universal coast |
| Robot process crashes or hangs | Device behavior, roboRIO/DS lifecycle, and restart policy; in-process monitors are diagnostic only | Outputs enter the actual configured hardware state, restart does not unexpectedly move/zero a mechanism, and stale intents are not restored |
| CAN refresh or device connection fails | Acquisition validity, runtime fault policy, and device limits | Affected feedback becomes invalid within its consumer deadline; coupled groups execute their tested response |
| Camera/coprocessor crashes or disconnects | Source health and capability manager | Source is invalidated promptly; base drive and explicitly allowed degraded actions continue without rebooting robot code |
| Logging storage fills or becomes unwritable | Logging supervisor and release/preflight policy | Failure is loud and bounded; queues do not grow without limit or block control; competition eligibility follows an explicit team policy |
| Dashboard/driver station disconnects | Independent robot lifecycle and local safety behavior | No dashboard callback is required to reach a safe state |

Requirements:

- Use supported WPILib/vendor watchdog, timeout, neutral-mode, soft-limit, and disable behavior where appropriate. Verify the actual firmware semantics rather than assuming a method name proves the result.
- A control heartbeat represents successful completion of acquisition, arbitration, constraint resolution, and output commit—not merely a live helper thread. A background thread must not keep refreshing a watchdog while control is stuck.
- Record cycle ID, last successful input acquisition, last successful output commit, and the age of each. A monitor distinguishes stale control from stale telemetry.
- Device-side timeouts are a final containment layer, not the normal stopping controller. Normal disable/interruption still uses the mechanism-specific responses in [04](04-deterministic-runtime-arbitration-and-safety.md#62-mechanism-specific-safe-responses).
- No watchdog or preflight result may suppress a required safe response. “Preflight failed” is not a reason to release a brake or command an unsafe retreat.
- Document residual risk. This architecture provides software motion limiting and failure containment; it is not a certified personnel-safety system.

### 2.2 Preflight is a capability and output-arming decision

Preflight evaluates the exact deployed code/config/calibration bundle. It produces a logged report; it does not directly write motors.

```text
GREEN  — required capabilities and release identity are valid
YELLOW — explicitly permitted degraded operation; consequence and acknowledgement are visible
RED    — normal motion/task arming is inhibited for the affected capability or robot
```

`RED` does not prevent input acquisition, logging attempts, health reporting, or configured safe responses. Whether a failure is robot-wide or only disables one capability must come from the fault/capability policy, not a single global `preflightPassed` boolean.

Minimum report fields:

```text
report timestamp and monotonically increasing revision
robot identity and deployed build/config/calibration/asset hashes
overall and per-check status
failed/degraded capability IDs and human-readable reasons
whether the check is boot-only, disabled-only, continuous, or operator-initiated
operator acknowledgement for permitted degraded states, where required
```

Minimum checks:

| Check | Typical GREEN requirement | Typical degradation policy |
| --- | --- | --- |
| Robot/release identity | Known robot; one matched immutable bundle; no unknown-hardware fallback | Unknown identity or mismatched required calibration is RED |
| Required CAN/devices | Required devices present; IDs/configuration/firmware policy validated | Missing optional source degrades its capability; missing required feedback follows mechanism policy |
| Mechanism starting state | Required absolute/limit sensors plausible; no construction-time motion or blind zero | Invalid feedback blocks dependent motion, not unrelated capabilities |
| Vision/external compute | Required sources healthy; calibrated transform and pipeline/model identity present; time quality valid when required | Optional source loss is YELLOW; precision assists become unavailable if integrity is insufficient |
| Auto/OI | Selected assets exist; alliance/start pose policy valid; competition OI and recovery controls present | Invalid auto cannot arm; teleop may remain available when independently valid |
| Logging/runtime | Writable logging destination or tested fallback; no placeholder/test-only configuration; loop health acceptable | Policy explicitly decides whether logging failure blocks competition release, while control queues remain bounded |

Preflight phases:

1. **Construction:** validate immutable configuration and report identity. Never move mechanisms to perform a boot check.
2. **Disabled:** run non-invasive continuous checks and operator-initiated diagnostics. Any active mechanism test requires test mode, explicit controls, progressive energy, and hard safety.
3. **Enable transition:** reevaluate critical checks using the latest snapshot. Start a fresh arbitration pass; an old GREEN report is not a permanent authorization.
4. **Enabled:** run only cheap, non-blocking continuous checks. Fault policy owns new degradation; do not rerun slow pit diagnostics in the control loop.
5. **Pit/test mode:** provide a bounded, ordered diagnostic with clear pass/fail results. It must not run accidentally from competition OI.

Introduce output gating only after a reporting-only period proves there are no false RED results that would unnecessarily brick a match robot. Reporting-only does not mean ignoring existing hard safety or invalid-feedback rules.

### 2.3 Liveness/preflight evidence

Log under stable namespaces such as:

```text
Liveness/cycleId, lastAcquireTimestamp, lastCommitTimestamp, heartbeatAge
Liveness/deviceTimeoutState and restart events
Preflight/revision, overallStatus, robot/config/calibration hashes
Preflight/<check>/status, reason, capability, acknowledgement
```

Acceptance requires:

- Low-energy fault tests precede elevated-energy ones: process kill, main-loop stall, code restart, CAN loss, coprocessor loss.
- A demonstrated hardware result for every mechanism's stale-request and disable behavior; no inferred “safe” checkbox.
- RED blocks only the intended normal authority and never disables safe responses or health reporting.
- YELLOW names exactly what remains available and what is lost.
- Sensor removal, placeholder calibration, missing auto assets, and unknown robot identity produce deterministic reports.
- Disabled preflight completes within the team's operational target, and a RED result is diagnosable from the report alone.
- Reboot/restart cannot resurrect old ownership or intents, active path overrides, or a one-shot diagnostic motion.

## 3. Temporal whole-robot scheduling

### 3.1 Schedule existing skills; do not create another controller

A skill is an existing bounded behavior such as follow a path, deploy intake, acquire a piece, spin up a flywheel, aim, feed, or stow. Temporal scheduling coordinates **when those skills request resources**. It does not replace their feedback controllers, mechanism safety, or completion checks.

Each participating skill publishes a small contract:

```text
stable skill ID and configuration version
required resources and capabilities
entry preconditions and measured success condition
expected duration and valid deadline/timeout
estimated readiness lead time and the state/model used for that estimate
earliest start and latest useful completion, when relevant
safe interruption points and sequential fallback
expected effect used by the next phase
```

Readiness lead time is a prediction for scheduling only. Physical transitions still require measured readiness and valid feedback. A schedule must never convert “should be ready” into permission to fire, feed, or declare acquisition.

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

- Use fixed, configuration-driven lead times or simple characterized duration models.
- Evaluate ordinary triggers without allocation-heavy search. Replan only at declared events such as phase failure, route change, or invalidated readiness.
- Bound every wait, preparation request, and replan. A stale plan cannot keep a mechanism running merely because its original deadline passed.
- Preserve reference continuity and safe handoff when skills start, end, suspend, or are displaced.
- Driver-requested timing changes require explicit intent/policy. The scheduler may prepare mechanisms but may not unexpectedly seize translation or ignore a protective override.
- Collision feasibility remains the responsibility of the coupled-motion planner and safety plane. Temporal overlap is not evidence that two motions can happen together.

Only after authored templates demonstrate value should a bounded scheduler consider shifting start times or selecting among a small set of templates. Any such search has a deterministic candidate order, iteration/work limit, last-known feasible plan, and sequential fallback.

### 3.3 Failure and fallback behavior

Every temporal plan has a sequential equivalent. On invalid pose, invalid readiness prediction, resource denial, missed deadline, planner exception, or excessive replanning:

1. Keep any still-valid safe requests only through their normal ownership/renewal rules.
2. Cancel or expire plan-owned preparation that no longer has a useful purpose.
3. Continue with the sequential template when its preconditions remain valid; otherwise take the phase's declared `SKIP`, `SWITCH_ROUTE`, or `ABORT_TO_SAFE` outcome.
4. Log the reason and never reinterpret timeout as measured success.

Disable invalidates plan ownership exactly like any other intent. No delayed callback may start a skill after the plan or robot mode has changed.

### 3.4 Temporal evidence

Log:

```text
Temporal/planId, templateVersion, phase, planHash
Temporal/<skill>/predictedStart, predictedReady, deadline, actualStart, actualReady
Temporal/<skill>/resourceGrant, measuredCompletion, limitingReason
Temporal/replanReason, workCount, fallbackSelected
Temporal/sequentialWaitSeconds and overlappedWaitSeconds
```

Compare temporal and sequential versions on the same scenario corpus and hardware setup, reporting cycle/phase completion-time distributions, success, false readiness predictions, current/energy cost, safety interventions, and driver overrides. Promotion needs a material time or reliability gain without more safety violations, unbounded recovery, or missed runtime gates; the shared adoption and scorecard rule in [§1](#1-purpose-and-adoption-rule) applies.

Minimum tests:

- Preparation begins at the intended predicted event for early, nominal, and late readiness.
- Delayed readiness cannot trigger feed/score without measured readiness.
- Driver/auto/recovery conflicts produce the documented arbiter winner.
- Displacement, stale plan completion, disable, and auto→teleop cannot launch delayed work.
- Invalid prediction and planner failure select the tested sequential or safe fallback.
- Identical logged inputs and plan configuration produce identical scheduling decisions.

## 4. Time-synced external perception and bounded world model

### 4.1 Use vendor time when it is already correct

A vendor pipeline that supplies a properly documented FPGA timestamp should continue using that path. Do not add a custom synchronization protocol merely for architectural uniformity.

Custom synchronization is required when a source has its own clock and its capture timestamp is used for control. Each adapter documents:

```text
source clock epoch and whether it is monotonic
capture versus publication timestamp meaning
source-to-robot offset estimate and drift behavior
round-trip/sync age and estimated timestamp uncertainty
conversion boundary and any separately measured processing-latency compensation
```

An external observation envelope contains, directly or through its validated source group:

```text
source name and sequence
source capture timestamp
robot/FPGA-equivalent timestamp, if derivable
robot receipt timestamp
timestamp uncertainty and time-validity state
observation payload and source/model/configuration identity
```

Rules:

- Timestamp conversion and latency compensation are separate. Receipt time is not silently presented as capture time.
- Estimate offset only from measured synchronization data; account for round-trip uncertainty and changing offset/drift. A constant measured once at boot is not permanently valid.
- If no defensible robot timestamp exists, mark time validity `UNKNOWN`/`INVALID`. Such data may support explicitly non-precision diagnostics, but not latency-sensitive automatic release or precision motion.
- Reject/quarantine stale, future, duplicated, or time-invalid observations according to consumer policy. A later frame does not repair the timestamp of an older frame.
- Extend the common observation metadata where needed; do not fabricate zero uncertainty.

### 4.2 Coprocessors are optional observation sources

A generic external-compute adapter reports at least:

```text
connected, booted, heartbeat age, restart count
software/firmware/model/pipeline/configuration hashes
clock-sync quality and last sync age
frame sequence, queue depth/drops, capture/inference/receipt timing
temperature/throttling state where available
```

The adapter drains immutable results into acquisition in deterministic `(sourceTimestamp, sourceId, sequence)` order, subject to the existing bounded queue policy. It never mutates the world model or estimator from a callback thread.

The coprocessor has no actuator or arbitration authority. Robot code does not depend on a detector process being alive to construct drive, apply safety, or run a declared degraded mode. Replay logs the external outputs and health/time metadata; replay does not require identical neural-network inference or accelerator timing.

### 4.3 The minimum world model

Start with the static game field and at most one useful dynamic object class, normally game pieces. A generic world model is not required before the first detector has a demonstrated task.

A tracked object exposes:

```text
stable track ID and object type
estimated field position and optional velocity
uncertainty/confidence with source provenance
first/last observation timestamps and last update sequence
TENTATIVE / CONFIRMED / COASTING / EXPIRED state
```

The acquisition/estimation pipeline is:

```text
logged external observations
→ source health + timestamp/freshness validation
→ coordinate transform and physical plausibility checks
→ deterministic data association
→ bounded track creation/update/coasting/expiry
→ immutable WorldSnapshot in RobotSnapshot
→ ordinary task selection and intent production
```

World-model requirements:

- Tracks are estimates, not ground truth. Consumers declare required confidence, freshness, and spatial accuracy.
- Association has deterministic tie-breaking. Ambiguous observations may create no association rather than teleporting an existing track.
- Coasts and prediction horizons are short and configuration-bounded. Expired tracks are removed and cannot be resurrected by an old queued frame.
- Capacity, insertion order, eviction, and ID reuse are deterministic and bounded. A detector burst cannot create unbounded memory or control-loop work.
- Sensor disagreement and occlusion do not automatically delete all knowledge or create duplicate objects; they follow the declared association/coast policy.
- Task selection uses the same cycle's `WorldSnapshot`. It does not poll detector queues or retain a mutable track list independently.
- Simulation can inject raw observations or world-model truth through explicit test adapters. Production decisions use the same observation path and validity rules.
- Opponent tracking, multi-object identity across long occlusion, and automatic collision prediction remain optional research until simpler tracking is calibrated and useful.

### 4.4 External-perception evidence

Log:

```text
Perception/<source>/heartbeat, restartCount, software/model/config hashes
Perception/<source>/clockOffset, drift, syncAge, timestampUncertainty, timeValidity
Perception/<source>/capture/receipt latency, queueDepth, droppedFrames
Perception/<source>/accepted/rejected observations and reasons
WorldModel/trackCountsByState, capacity/evictions, association failures
WorldModel/<track>/pose, uncertainty, age, confidence, state, source
Task/<consumer>/selectedTrack, selectionReason, freshness/confidence gates
```

Acceptance requires:

- Fault tests: disconnect, process restart, heartbeat freeze, clock-sync loss, frame burst/duplicates/stale frames, and malformed or non-finite observations.
- Precision consumers stop using source data within their declared freshness/time-validity deadline.
- Coprocessor loss leaves basic drive and configured degraded behavior operational.
- Track count, association work, and queue use stay bounded under pathological input.
- An old frame cannot undo a newer track expiry, estimator reset, or source restart.
- Replaying the same logged observations and health/time inputs reproduces association, track transitions, and task selection.
- Hardware evaluation reports timestamp error/uncertainty and task-relevant detection/track performance, not only detector confidence.

Promotion requires a measured task result — e.g., successful acquisition of a known game-piece class — with the existing driver/path fallback retained. A camera demo or high detector confidence alone is not evidence.

## 5. Delivery order and definition of done

### Slice A — Operable baseline

1. Add the read-only preflight report and dashboards.
2. Document and test device timeout/disable semantics for every physical mechanism.
3. Add process-kill, stall, restart, and optional-source-loss scenarios to the fault corpus (evidence list: §2.3).
4. Enable only proven capability-specific RED/YELLOW gating.

### Slice B — Faster existing behaviors

1. Choose one routine with measured waiting between drive and mechanism readiness.
2. Add skill timing/readiness telemetry before changing behavior.
3. Implement one authored temporal template and retain its sequential version.
4. Promote only after replay, fault, runtime, and full-speed hardware comparisons show value.

### Slice C — Optional external observation

1. Add one coprocessor health/time adapter with no world model or automatic action.
2. Validate timestamps, disconnect behavior, replay, and bounded queues on hardware.
3. Add one bounded object type and one non-precision consumer.
4. Enable a precision or autonomous consumer only after its own accuracy, freshness, failure, and fallback gates pass.

The additions are delivering value when:

- A failed main loop or optional compute device has a demonstrated, contained hardware outcome, and a technician can explain match eligibility and degraded capabilities from one current preflight report.
- At least one temporal template reduces measured dead time while preserving measured success and all safety/runtime gates.
- External observations have defensible time/health metadata, bounded world-model behavior, deterministic decision replay, and a useful fallback when unavailable.

Until those gates pass, keep the corresponding implementation in reporting, test, or non-precision assist mode rather than making it a dependency of the competition robot. Promotion criteria are the adoption rule in [§1](#1-purpose-and-adoption-rule); shared release gates are [06 §7.2](06-verification-replay-and-release.md#72-required-gates).
