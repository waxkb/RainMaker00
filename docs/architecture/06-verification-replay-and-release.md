# 06 — Verification, Replay Regression, and Release Engineering

## 1. Objective

Correct state transitions are the floor. A competition release must also demonstrate timing, accuracy, recovery, bounded resource use, and repeatable decisions across a growing corpus of real match and test logs.

Verification is layered so failures are localized:

```text
pure decision/property tests
→ deterministic controller and state-estimator tests
→ fault-injected physics simulation
→ recorded decision replay
→ software-in-the-loop full matches
→ hardware characterization and acceptance
→ measured competition regression corpus
```

No layer substitutes for the next. Simulation success is not hardware evidence; a clean hardware run is not statistical evidence; deterministic replay is not proof that the original decision was correct.

## 2. Deterministic decision core

### 2.1 Boundary

The decision core includes environment/game rules, arbitration, fault transitions, target selection, autonomous behavior decisions, and mechanism request selection. It consumes only:

- The immutable cycle snapshot.
- Explicit logged configuration/calibration.
- Previous deterministic state.
- The replay-aware clock and cycle ID.
- Explicit seeded random input if a future feature truly needs randomness.

It must not read `DriverStation`, `Timer`, wall-clock time, unlogged NetworkTables, mutable hardware statics, filesystem contents, or asynchronous queues directly. Vendor devices and physics remain outside this boundary.

### 2.2 Replay envelope

Every replayable run records:

- Build SHA/dirty state, dependency versions, decision-schema version and replay format version.
- Complete immutable robot/game configuration and a canonical configuration hash.
- Raw AutoLogged IO, environment, OI and chooser/tuning inputs.
- External observation payloads, source/model/configuration identity, time-sync quality/uncertainty, source restarts, and resulting world-model association/track decisions.
- Source and receipt timestamps, asynchronous sequence numbers and queue drop/coalescing events.
- Cycle ID, replay timestamp and nominal period.
- Intent candidates, grants/denials, ownership transfers and stale writes.
- Fault/capability/interlock transitions, preflight findings/acknowledgements, liveness/restart events, and safety transformations.
- Temporal plan/template/version, trigger/readiness predictions, replan/fallback reasons, and plan-owned intent lifecycle.
- Proposed and committed actuator requests, path/target references and solver outcomes.

A configuration mismatch fails replay unless an explicit migration maps the old schema/config. Do not silently replay old logs under new shot maps, priorities or geometry.

### 2.3 Equivalence rules

Compare structured decisions cycle by cycle:

- Discrete state, grant, fault, safety and command transitions must match exactly.
- Floating-point control/target outputs use documented tight tolerances only where platform/library differences require them. Do not use a broad tolerance to hide a changed decision.
- Explain the first divergent cycle and show input/state diffs leading to it.
- Separate deterministic decision replay from physics simulation. CTRE/REV firmware and physics need not reproduce bit-for-bit to prove game/arbitration behavior.
- Replay twice on the same pinned runtime to detect nondeterminism, then run the supported deployment JVM/runtime matrix where practical.

A replay mismatch is a failed regression; regenerate the golden trace only after review.

## 3. Match-log regression corpus

### 3.1 Corpus contents

Retain representative full matches and targeted tests with metadata:

```text
scenario ID and description
robot/config/build/calibration provenance
alliance, auto, game phase and driver action summary
expected critical transitions/outcomes
known faults and environmental conditions
performance baseline and acceptable variance
```

The initial corpus must include:

- Every competition auto on both alliances and every supported starting zone.
- Normal teleop scoring/intake cycles and simultaneous OI combinations.
- All vision-source combinations, occlusion, tracking loss/reacquisition and pose jumps.
- Sensor disconnect/stale data during each moving mechanism's dangerous region.
- Brownout/current saturation, wheel slip and mechanism jam/stall.
- Command interruption, auto↔teleop transition and disable during every resource-owning behavior.
- Loop overruns, asynchronous burst/backlog and malformed/non-finite observations.
- Historical match failures as minimized reproducing scenarios before their fixes are accepted.

### 3.2 Execution cadence

- **Every change:** pure/unit/property tests, architecture checks, fast deterministic decision traces and affected scenarios.
- **Every pull request:** full decision-replay corpus, simulation smoke/fault suite, algorithmic performance microbenchmarks with regression thresholds.
- **Nightly/pre-release:** all autos, long endurance simulation, allocation/GC profiling and broader randomized scenario matrix.
- **On hardware:** loop/latency/resource gates, controls accuracy, fault/degraded-mode acceptance and full-speed auto validation.
- **After events:** import every match, annotate anomalies, promote useful failures to named regressions, and publish the release scorecard.

Desktop benchmark timing is a regression signal, not a substitute for roboRIO timing. Absolute CPU/jitter gates run on the target processor.

### 3.3 Automated triage

Every imported log passes through the same analyzer, which:

- Recomputes the performance scorecard and compares it with that robot/config's release baseline.
- Checks global invariants: multiple owners, stale writes, invalid committed outputs, unbounded queues, unexpected readiness, deadline misses and safety-limit saturation.
- Reports first occurrence and contributing inputs for faults, arbitration denials/transfers, estimator rejection bursts, auto recovery and loop overruns.
- Extracts a minimized reproducing decision scenario when possible and links it to video/external measurements when available.
- Distinguishes an observed physical failure from a reproduced decision defect rather than labeling every unsuccessful match a code bug.

The goal is that every match improves the regression suite without requiring someone to manually rediscover an anomaly.

## 4. Test architecture

### 4.1 Pure unit and property tests

Test the complete transition/arbitration/safety tables with fake snapshots, not only examples of normal operation.

Required properties include:

- Arbitration is deterministic under candidate list permutation.
- A stale release never changes ownership.
- Composite grants are atomic and no resource has multiple owners.
- Ownership transfer and fallback occur at exact logged times.
- Safety always dominates every ordinary intent.
- Output requests are finite, unit-valid and within configured envelopes.
- An invalid/stale required sensor never creates physical readiness.
- Alliance/field transforms round-trip and preserve intended symmetry.
- Debounce, latch, clear and recovery timing use replay time exactly.
- No decision depends on hash iteration, wall time or unseeded randomness.

Use model-based tests for coordinator/arbitration/fault state machines and randomized sequences of requests, faults, mode transitions and scheduler interruption. Persist failing seeds and minimized traces in the corpus.

### 4.2 Controller and estimator tests

- Controller convergence over the entire valid domain, not just one setpoint.
- Saturation, anti-windup, sign conventions, discontinuity and handoff behavior.
- Target solver convergence, iteration cap, invalid domain and non-finite handling.
- Vision freshness, timestamp conversion, out-of-order frames, innovation gating, covariance calibration and reset ordering.
- Slip/traction/power allocation feasibility and deterministic tie-breaking.
- Coupled-motion swept-volume checks and no-feasible-path behavior.
- Reference continuity when OI, assist, auto and recovery ownership changes.

### 4.3 Simulation assertions

Simulation uses fixed steps and the same decision code/configuration as production. It must assert outcomes, not merely absence of exceptions:

- Pose and mechanism values remain finite and within physical/safety limits.
- Requested resource produces the expected committed output and measured response.
- Paths complete with bounded tracking error and time.
- Piece/task triggers occur only under their declared sensor conditions.
- No queue grows without bound and no latent global override survives a scenario.
- Fault injection produces the exact capability degradation, safe response and recovery expected.
- Battery simulation aggregates total current and exercises voltage sag.
- The sim can run faster than real time without changing decisions.

Where sim controller semantics differ from firmware, document the model gap and test the missing behavior on hardware.

### 4.4 Hardware verification

Use progressive energy and explicit instrumentation:

1. Config/CAN/ID/calibration audit with actuators disabled.
2. Direction, units, limits, neutral mode, sensor validity and safe-response checkout.
3. Low-energy single mechanism and drive tests.
4. Characterization and latency measurements.
5. Coupled-motion/collision and power-allocation tests at constrained output.
6. Full-energy mechanisms, driver assists and paths.
7. Full autos, full matches and endurance/fault recovery runs.

Record actual robot/config/calibration hashes and reject missing or placeholder transforms/gains. Each physical robot requires its own acceptance record.

## 5. Fault-injection matrix

Fault injection is a first-class simulation/test input and, where safe, a controlled hardware test. For each fault, test detection latency, behavior while active, latching/reset and recovery.

| Injected condition | Required evidence |
| --- | --- |
| Camera disconnect/no tags/ambiguous tags | Correct rejection, capability impact, no stale fusion, recovery with stable frames |
| Quest tracking loss/reacquisition jump | Next-cycle invalidation, quarantine/reseed policy, no old-frame undo |
| Encoder stale/disconnected during motion | No fabricated readiness; mechanism-specific feedback-loss response; safe reset |
| Piece sensor disconnected/noisy | No false empty/acquired inference; legal degraded/manual policy |
| Motor follower disconnect/overtemperature | Alert and capability/power response; leader/follower assumptions removed safely |
| Output write rejected/unacknowledged | Incomplete commit is traced, no false applied acknowledgement, coupled-group fault response is bounded |
| CAN slow/partial refresh | Bounded acquisition time, correct group validity and no indefinite block |
| High current/brownout | Deterministic allocation/shed order and preserved essential control |
| Jam/stall/backdrive | Detection bounds, limited recovery attempts, no unsafe endless reversal |
| Main-loop/GC stall | Safety/control continuity where possible, overrun logging and no queue corruption |
| Robot process crash/hang or stopped output heartbeat | Demonstrated device/system-level containment, safe restart behavior, and no stale intent restoration; an in-process watchdog alone is insufficient evidence |
| Preflight identity/calibration/device failure | Correct capability-specific RED/YELLOW result, visible reason, and no suppression of safe responses or unrelated healthy capabilities |
| Invalid target/NaN/non-finite input | Request rejection and reason; no actuator request escapes validation |
| Rapid OI/auto/recovery conflicts | Correct priority-ownership behavior and no stale write |
| Disable/restart at every phase | Configured safe responses and no stale request/global override on restart |

## 6. Performance verification

### 6.1 Runtime instrumentation

Measure each runtime stage separately and together:

- Input acquisition and per-bus wait time.
- Estimator and vision processing.
- Scheduler/intent production and arbitration.
- Planning/target solving.
- Constraint/power/safety resolution.
- Output commit and logging/NT publication.
- Allocation rate, live heap, GC pauses, queue depth/drops and CAN utilization.

Use low-overhead preallocated counters/histograms for per-cycle data and richer logs at a controlled rate. Any telemetry shedding must be recorded and must not remove the decision trace needed for replay.

### 6.2 Distributions and comparisons

Report sample count, p50/p95/p99/p99.9/max, overrun rate and confidence/context where useful. Compare like with like: robot, path, speed, battery condition, source set and configuration.

For an optimization, require:

1. A baseline trace and a candidate trace under the same scenario set.
2. Accuracy/success improvement or reduced latency/resource use.
3. No unreviewed regression in faults, safety interventions, output saturation or other phases.
4. A retained reproducible benchmark and a documented decision.

### 6.3 Statistical reliability

A single successful auto is a smoke test. Before competition selection, establish a declared run count and success criterion for each routine at full speed on the actual robot. Include battery range and realistic field variation. Track failures by physical cause versus decision defect, and reproduce decision defects in replay before changing policy.

Initial release target for primary autos, per the provenance markers in [05 §2](05-performance-controls-and-autonomy.md#2-performance-contract): at least 20 consecutive full-speed hardware executions with no software-caused unrecovered failure, plus the complete simulated fault matrix. The count is declared per routine with recorded justification; a lower count is a §7.3 waiver in the release record, not a silent relaxation.

## 7. Release gates and provenance

A competition candidate is immutable and identified by:

```text
build SHA + dependency lock/versions
robot identity + hardware config hash
game/arbitration/fault config hash
mechanism/drive/vision calibration hashes
path/auto asset hashes
decision schema and log schema versions
```

Deploy code, configuration, calibration and auto assets as one validated bundle. Startup refuses a mixed/mismatched bundle rather than running new code against stale maps or paths. Retain the previous known-good bundle and its scorecard for immediate rollback; rollback does not erase the failed run's logs.

### 7.1 Match-day preflight

The gate is a current preflight report from the exact deployed bundle: `GREEN`, explicitly acknowledged/degraded `YELLOW`, or an output-arming-inhibiting `RED` whose affected capability is unused. Report content, adoption order and the reporting-only-first rule are specified in [07](07-pragmatic-autonomy-and-match-operations.md#2-independent-liveness-and-match-day-preflight); preflight never moves mechanisms during construction and never suppresses a safe response.

### 7.2 Required gates

Every gate below blocks promotion when failing. Waivers apply only to the scorecard-reporting gates in §7.3.

- [ ] Build, static analysis, format, dependency-direction and package-cycle checks pass.
- [ ] No forbidden direct hardware/DS/clock/dashboard reads in decision code.
- [ ] Unit/property/model-based and simulation assertion suites pass.
- [ ] Full decision corpus replays without unexplained divergence.
- [ ] All selected autos and OI conflict/interruption/disable scenarios pass.
- [ ] Required fault/degraded-mode tests pass with documented safety responses.
- [ ] Real robot identity and every deployed calibration/config hash match the tested release.
- [ ] Current preflight is GREEN or has an explicitly reviewed YELLOW degraded state; no unresolved RED capability is used, and process/stall/restart containment has hardware evidence.
- [ ] No placeholder calibration, unknown robot fallback, test-only interlock relaxation, stale global path override, or `UNVALIDATED` performance budget ([05 §2](05-performance-controls-and-autonomy.md#2-performance-contract)) remains in the competition bundle.
- [ ] Driver/operator documentation and dashboard agree with actual priority/degraded behavior.

### 7.3 Scorecard-reporting gates

Numerical gates are compared against configured budgets on every release. Each may pass with a recorded reason (“waiver”) visible in the release record and re-tested before the next promotion. A waiver never applies to a §7.2 gate, and an unwritten waiver blocks promotion like a failed gate.

- [ ] Runtime p50/p95/p99, overruns, allocation/GC and queues meet target-hardware budgets.
- [ ] Drive, estimator, mechanism, targeting and auto scorecards meet configured physical gates.
- [ ] Per-routine auto run counts and success criteria (§6.3) are met or waived with a recorded reason.

A failed §7.2 gate blocks promotion; a failed §7.3 gate requires an explicit waiver. “The robot looked fine” is not a waiver. Any exceptional competition override is visible in the release record and re-tested afterward.

## 8. Definition of done

Any surprising match decision localizes to a cycle with its inputs, owner, safety state and outputs; historical failures run automatically as regression scenarios; faults produce tested capability-specific degradation rather than ad hoc special cases or total failure; and at least one season of match/test logs forms a versioned corpus used in routine development. Framework code stays small because engineering effort goes into characterization, control quality, recovery and driver assistance rather than hypothetical reuse.

Release promotion is decided by the gates in [§7.2](#72-required-gates) and the waivers recorded under [§7.3](#73-scorecard-reporting-gates). This section states the outcome those gates exist to produce; it is not a second checklist.
