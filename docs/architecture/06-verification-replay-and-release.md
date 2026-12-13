# 06 — Verification, Replay Regression, and Release Engineering

## 1. Objective

Correct state transitions are the floor. Beyond them a release must demonstrate timing, accuracy and
recovery — but the weight of evidence should scale with how often the thing fails, not with how
impressive the matrix looks.

```text
unit and scenario tests over the decision tables
→ controller / estimator tests across the valid domain
→ fixed-step simulation asserting physical outcomes
→ decision replay of a log from a real failure
→ hardware bring-up ladder, low energy first
```

No layer substitutes for the next. Simulation success is not hardware evidence, and replaying a log
does not prove the original decision was correct — it localizes where the decision changed.

This document previously specified a breadth-first regression corpus, a statistical release gate, a
sixteen-row fault-injection matrix and a waiver process wrapped around all of it. Those were removed:
they cost a season of infrastructure and would not have been re-run. What is left is what gets used
([00 §5](00-codebase-tier-map.md#5-expiry-and-retirement-rule)).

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

Record enough to reproduce a decision, and no more:

- Build SHA/dirty state and dependency versions.
- The immutable configuration the run used (robot identity, game config, calibration, assets).
- Raw AutoLogged IO, environment, OI and chooser/tuning inputs.
- Observation source and receipt timestamps, sequence numbers, and queue drop/coalescing events.
- Cycle ID and replay timestamp.
- Intent candidates, grants/denials, ownership transfers and stale writes.
- Fault/capability/interlock transitions and safety transformations.
- Proposed and committed actuator requests with owner and cycle ID.

That list is the working set for bisecting a divergence. Configuration is recorded so you can tell a
changed decision from a changed input; a log from an old configuration is simply not replayable under
the new one, and there is no requirement to write migration maps for it.

### 2.3 Equivalence rules

Compare structured decisions cycle by cycle:

- Discrete state, grant, fault, safety and command transitions must match exactly.
- Floating-point control/target outputs use tight documented tolerances only where platform or library
  differences require them; a broad tolerance that hides a changed decision is not a tolerance.
- Report the first divergent cycle with the input/state diffs that led to it. That diff is the product.
- Replay twice on the same build to distinguish nondeterminism from a changed decision.

Regenerate a saved trace only after you have reviewed the divergence and decided it is intended.

## 3. Match logs and stored regressions

### 3.1 What to keep

Keep logs that earned their place. A scenario belongs in the set because it happened, not because a
checklist imagined it:

- every failure that cost a match, a practice run, or an hour of debugging — minimized when that is quick;
- every auto that has actually run in competition, once per starting position you use;
- the fault cases you have hit, plus the ones a mechanism's safe response depends on.

Store each with its log file, one line of description and the correct outcome. That is enough for the
next person to run it and see the same thing.

There is no requirement to cover every alliance × auto × zone × vision combination. If a combination
has never run on this robot, its log does not exist and neither does the scenario.

### 3.2 Execution cadence

- **Every change:** the tests that touch what you changed, plus the fast decision traces.
- **Before a competition:** replay the stored scenarios and run the hardware bring-up ladder (§4.4).
- **After an event:** open the logs that matter, promote the failures worth keeping, delete scenarios
  that no longer describe the robot.

No nightly suite and no full-corpus run per pull request. A gate that costs ten minutes per push gets
bypassed, and a bypassed gate teaches the team to bypass gates.

### 3.3 Triage

The three questions you ask when you open a log are always the same, so they should not need a bespoke
script per incident:

- Did anything commit an obviously wrong output — multiple owners, a stale write, a non-finite value?
- Which fault, safety or arbitration decision fired first, and from which inputs?
- Did the loop miss its deadline in that cycle?

A small analyzer that prints those three answers pays for itself. A triage pipeline that recomputes a
scorecard, minimizes reproducing scenarios and cross-links video does not: it is a project with a
maintainer, and the maintainer is you.

## 4. Test architecture

### 4.1 Unit, scenario and property tests

Test the transitions you can actually reach, driven by fake snapshots:

- every fault → capability → safe-response row, and every clear/reset condition;
- arbitration: two candidates in one cycle, displacement, stale release, composite grant;
- disable / enable / auto↔teleop boundaries, including a queued intent that must not survive them;
- readiness is never true on invalid or stale feedback.

Use property tests where a property is cheap and genuinely order-dependent. Arbitration determinism
under candidate permutation is worth writing and is a five-line test.

A model-based harness that explores randomized request/fault/mode sequences is optional. If you build
one, keep the failing seeds. Do not make "we have model-based tests" a requirement of the test layer;
the scenarios above catch more of this team's real bugs than a harness nobody extends.

### 4.2 Controller and estimator tests

- Controller convergence over the entire valid domain, not just one setpoint.
- Saturation, anti-windup, sign conventions, discontinuity and handoff behavior.
- Target solver convergence, iteration cap, invalid domain and non-finite handling.
- Vision freshness, timestamp conversion, out-of-order frames, innovation gating, covariance calibration and reset ordering.
- Interlock-pair tables: legal and illegal pairs, transition rules, and the logged rejection reason.
- Reference continuity when OI, assist, auto and recovery ownership changes.

### 4.3 Simulation assertions

Simulation uses fixed steps and the same decision code and configuration as production. It must assert
outcomes, not merely absence of exceptions:

- Pose and mechanism values stay finite and within physical and safety limits.
- A requested resource produces the expected committed output and measured response.
- Paths complete with bounded tracking error and time.
- Fault injection produces the exact capability degradation and safe response expected.
- No queue grows without bound and no latent global override survives a scenario.

Where sim controller semantics differ from firmware, write down the gap and test the missing behavior
on hardware.

### 4.4 Hardware verification

Use progressive energy and explicit instrumentation:

1. Config/CAN/ID/calibration audit with actuators disabled.
2. Direction, units, limits, neutral mode, sensor validity and safe-response checkout.
3. Low-energy single mechanism and drive tests.
4. Characterization and latency measurements.
5. Interlock-pair and brownout-shed tests at constrained output.
6. Full-energy mechanisms, driver assists and paths.
7. Full autos, full matches and endurance/fault recovery runs.

Record actual robot/config/calibration hashes and reject missing or placeholder transforms/gains. Each physical robot requires its own acceptance record.

## 5. Fault injection

Fault injection is a cheap way to test a mechanism and an expensive way to fill a spreadsheet. Inject
the faults this robot can plausibly have, and for each one check detection, behavior while active, and
whether clearing it actually restores the capability.

| Injected condition | What to check |
| --- | --- |
| Camera disconnect / no tags / ambiguous tags | Rejection, capability impact, no stale fusion, recovery needs stable frames |
| Encoder stale or disconnected during motion | No fabricated readiness; the mechanism's configured feedback-loss response |
| Piece sensor disconnected or noisy | No false empty/acquired inference; the legal degraded behavior |
| CAN slow or partial refresh | Acquisition stays bounded; group validity is correct |
| Jam or stall | Detection bound, bounded retry, no endless unsafe reversal |
| Main-loop stall or process kill | Outputs reach their configured hardware state; no stale intent restored on restart |
| NaN / non-finite / invalid target | Request rejected with a reason; nothing escapes validation |
| Disable at any phase | Configured safe response; no stale request or override survives |

A row belongs in this table when someone has a reason to doubt it. Enumerating sixteen conditions as
required evidence — including several that can only be produced in simulation — is how the table stops
being read.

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

Report sample count, p50/p95/p99 and max, plus overrun rate. Those five numbers answer almost every
real question; p99.9 needs a thousand samples to mean anything on a 50 Hz loop and is a way to feel
rigorous without learning more. Compare like with like — same robot, path, speed, battery condition and
configuration.

For an optimization, keep the before/after traces from the same scenario and check that nothing else
regressed. That is the whole protocol.

### 6.3 Does it actually work

A single successful auto is a smoke test. Beyond that, the honest question is not how many times you
ran it, but what happened the last few times and why.

- Run a routine enough times at full speed that you have seen it fail — or that you would be surprised
  if it did.
- Track failures by cause: physical (battery, piece, field, driver) versus decision defect. Reproduce
  the decision defects in replay before changing policy.
- A hard number of consecutive successes is not a gate. It is a number people quote, then round, then
  waive.

Selection of the primary auto is a judgement call by the people who watched the runs. Write down what
you observed, not a tally that will be reinterpreted.

## 7. Release gates and provenance

Provenance exists to answer "what was actually on the robot?", not to authorize it. Record it; do not
gate on it:

```text
build SHA + dirty state and dependency versions
robot identity
configuration/calibration/asset identifiers as deployed
log schema version
```

Deploy code, configuration and assets together. If a log's hashes disagree with what a reviewer
expects, that is a conversation and a `YELLOW` preflight note — not a robot that refuses to boot
fifteen minutes before a match. Keep the previous known-good deploy for rollback, and keep the failed
run's logs.

### 7.1 Match-day preflight

One current preflight report from the deployed robot: `GREEN`, `YELLOW` with the lost capability
named, or `RED` that inhibits normal motion for the affected capability. Content and phases are in
[07 §2.2](07-pragmatic-autonomy-and-match-operations.md#22-preflight-is-a-capability-and-output-arming-decision);
preflight never moves mechanisms during construction and never suppresses a safe response.

### 7.2 Required gates

These block a competition deploy. The list is short on purpose: one person can check all of it in an
afternoon, and none of it needs a record anyone audits.

- [ ] Build passes, the boundary script passes, no vendor import outside an IO adapter.
- [ ] Decision code does not read `DriverStation`, wall clock, or dashboard state.
- [ ] Unit/scenario/simulation tests pass; every stored replay scenario reproduces, or its divergence
      is explained.
- [ ] Every selected auto and every OI conflict/interrupt/disable path has run on hardware.
- [ ] Each mechanism's stale-feedback and disable response has been seen on hardware at low energy.
- [ ] No placeholder calibration, no unknown-robot fallback, no test-only interlock relaxation in the
      competition build.
- [ ] Preflight is `GREEN`, or `YELLOW` with the lost capability named and accepted by the drive team.

### 7.3 Measured numbers are reported, not gated

Loop timing, accuracy and auto success numbers go in the release note so the team can see the trend.
They do not block a deploy by themselves, and there is no waiver form: if something is bad enough to
block, it belongs in §7.2 as a fact someone can check. Re-measure before the next competition instead
of trusting a number from last season ([00 §5](00-codebase-tier-map.md#5-expiry-and-retirement-rule)).

## 8. Definition of done

A surprising match decision localizes to a cycle with its inputs, owner, safety state and outputs; the
failures this team has actually had run again on demand; faults produce tested capability-specific
degradation instead of ad hoc special cases or total failure. Engineering time goes into
characterization, control quality, recovery and driver assistance — not into hypothetical reuse, and
not into maintaining evidence nobody reads.
