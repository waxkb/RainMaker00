# 06 — Verification, Replay Regression, and Release Engineering

## 1. Objective

Correct state transitions are the floor; beyond them a release must demonstrate timing, accuracy and
recovery. The weight of evidence scales with how often the thing fails, not with how impressive the
matrix looks.

```text
unit and scenario tests over the decision tables
→ controller / estimator tests across the valid domain
→ fixed-step simulation asserting physical outcomes
→ decision replay of a log from a real failure
→ hardware bring-up ladder, low energy first
```

No layer substitutes for the next: simulation success is not hardware evidence, and replaying a log
localizes where a decision changed rather than proving the original one correct. A breadth-first
regression corpus, statistical release gate, sixteen-row fault matrix and waiver process are not part of
this spec ([00 §5](00-codebase-tier-map.md#5-expiry-and-retirement-rule)).

### 1.1 What is deliberately not required

These requirements are out of the mandatory set: their cost scales with mechanisms × modes × hardware
sessions while their yield appears only in a failure nobody can rehearse — or, for the last four rows,
in a quantity the hardware or the vendor does not actually expose. The cheap half of each stays; the
expensive half is gated on an observation, so a team that hits the failure has a written reason to
build it.

| Not required until the trigger | Cheap half that stays |
| --- | --- |
| Per-wheel force allocation against a friction envelope with a heading-preserving scaling policy ([05 §4.2](05-performance-controls-and-autonomy.md#42-constraint-aware-motion-generation)) — trigger: a logged grip-limit run where configured limits lost path or heading | Configured per-wheel and chassis velocity/acceleration/current limits applied before commit, with the binding limit logged |
| Liveness evidence as mechanisms × failure modes × low-energy sessions ([07 §2.3](07-pragmatic-autonomy-and-match-operations.md#23-livenesspreflight-evidence)) — trigger: a mechanism whose stale-request or restart behavior is still unclear after its configured response has been seen once | Device timeout/neutral mode configured and checked, `Liveness/*` and `deviceTimeoutState` logged, one low-energy observation of the configured response |
| OI and auto evidence as a press × mode × sensor × field cross-product ([03 §6.4](03-game-specific-guidelines.md#64-oi-verification)) — trigger: a binding or auto path that changed a committed output without being in the sampled set | The contending bindings and pairs, the interruption/disable/boundary paths, and one hardware pass over the selected autos |
| A defended freshness budget per motor and sensor signal ([04 §4.1](04-deterministic-runtime-arbitration-and-safety.md#41-observation-envelope)) — trigger: a consumer whose `consumerMaxAge` guess let a stale value decide an action | Timestamp and validity on every control-relevant input, three freshness classes with a configured default, an explicit number wherever the value gates motion or release |
| A per-request write acknowledgement or applied-state verification loop ([04 §3](04-deterministic-runtime-arbitration-and-safety.md#3-the-per-cycle-data-contract)) — trigger: a fault that the issued request plus the next snapshot's readback cannot explain | Issued request logged with owner and cycle, next snapshot's measured applied value logged with the cycle it came from, never logged as "applied" from the write alone |
| Vendor estimator acceptance/covariance logging ([04 §9](04-deterministic-runtime-arbitration-and-safety.md#9-required-decision-trace-and-acceptance-gates)) — trigger: a vendor estimator that exposes acceptance and covariance | Delivered, forwarded and rejected counts with reasons and the standard deviation your filter used |
| Replay as a gate for decisions that read measured performance ([§2.1](#21-boundary)) — trigger: a divergence you can trace to a timing input | The measured number logged as a decision input so replay consumes the logged value |
| Repeating the whole §4.4 ladder on every physical robot — trigger: a second robot whose build differs mechanically, not just in CAN IDs | The full ladder on the robot the routine was developed on; on a copy, the config/calibration audit plus one full run of each selected auto |

§4.4's low-energy ladder is *not* on this list — it is the cheapest evidence in the corpus.

### 1.2 Compliance in stages

The invariants in [04 §1](04-deterministic-runtime-arbitration-and-safety.md#1-purpose) are not a
launch checklist for an existing robot; attempting all of them at once is how a season gets spent on
infrastructure. Enforce these from the first commit, because everything else is built on them and
retrofitting them costs a rewrite:

- one frozen input snapshot per cycle, with timestamp and validity on every control-relevant value;
- one commit point that validates owner, resource and cycle ID, with no write from `periodic()`, a
  callback, a cleanup handler or a mode-transition hook;
- safety runs after arbitration and records original request, final request and limiting constraint;
- missing data is `UNKNOWN`/`NaN`, never a plausible default;
- one ownership system per authority ([04 §5.1](04-deterministic-runtime-arbitration-and-safety.md#5-intent-arbitration)).

Then add the rest in the order the season's failures ask for it, using the deferred-with-trigger rows
of §1.1: per-consumer freshness numbers, the full replay gate, sensor-calibrated vision trust, interlock
pairs, preflight phases, fault injection. A half-implemented invariant list is normal; an unenforced
commit point or a stale-write path is not.

## 2. Deterministic decision core

### 2.1 Boundary

The decision core includes environment/game rules, arbitration, fault transitions, target selection,
autonomous behavior decisions and mechanism request selection. It consumes only:

- The immutable cycle snapshot.
- Explicit logged configuration/calibration.
- Previous deterministic state.
- The replay-aware clock and cycle ID.
- Explicit seeded random input if a future feature truly needs randomness.

It must not read `DriverStation`, `Timer`, wall-clock time, unlogged NetworkTables, mutable hardware
statics, filesystem contents or asynchronous queues directly. Vendor devices and physics remain outside
this boundary.

**WPILib's own clock is part of this boundary problem.** `CommandScheduler`, `Command` timeouts,
`Commands.withTimeout`, `Commands.deadlineFor`/`raceWith` and `Trigger` debounce read
`Timer.getFPGATimestamp()` inside WPILib, not your `TimeSource`. The boundary script cannot see that
read because it is not in your source. The rules that follow:

- a deadline, timeout or debounce that can change a committed decision is expressed against the
  replay-aware clock (`IntentSubmitter#time()`, `ReplayDebouncer`, the `TimeSource` passed to the
  runtime); `templates/verify/check_boundaries.sh` fails `withTimeout`/`deadlineFor`/`raceWith` in game
  and mechanism code;
- a WPILib wall-clock timeout is acceptable only where it cannot change a decision (presentation, a
  non-decision wait, a log flush);
- **measured performance is a decision input.** If a decision reads loop duration, queue depth, backlog
  or a measured latency compensation term, that measured value is logged as part of the trace and
  replay consumes the logged number ([04 §9](04-deterministic-runtime-arbitration-and-safety.md#9-required-decision-trace-and-acceptance-gates)).
  Re-measuring it in replay would make the gate pass by measuring a different robot.

### 2.2 Replay envelope

Record enough to reproduce a decision, and no more:

- Build SHA/dirty state and dependency versions.
- The immutable configuration the run used (robot identity, game config, calibration, assets).
- Raw AutoLogged IO, environment, OI and chooser/tuning inputs.
- Intent candidates, grants/denials and conflicts.
- Fault/capability/interlock transitions and safety transformations.
- Proposed and committed actuator requests with owner and cycle ID.

That list is the working set for bisecting a divergence. Configuration is recorded so you can tell a
changed decision from a changed input; a log from an old configuration is not replayable under the new
one, and no migration maps are required for it.

### 2.3 When a replay diverges

Replay twice on the same build to separate nondeterminism from a changed decision; if they differ, read
the logged traces side by side from the first differing cycle (candidate, grant, fault or request). A
dedicated comparator, minimized reproduction, golden trace per scenario and cycle-by-cycle diff tool are
**not** required; build one only if a divergence you actually hit takes more than an afternoon to
localize by reading the log. Regenerate a saved trace only after reviewing the divergence and deciding it
is intended.

**What replay does and does not show.** Replay reproduces decisions, not device or JVM timing. It cannot
reproduce: a wall-clock timeout (the §2.1 ban exists so those decisions are not in the replayed set at
all), a GC pause or loop overrun whose effect was not logged as an input, a device's own internal state
ahead of your readback, or the physical response of the mechanism. A divergence that traces back to one
of those is a defect in the logged inputs, not in replay, and the fix is to log the quantity.

## 3. Match logs

Keep the logs that earned their place — every failure that cost a match, a practice run or an hour of
debugging, plus the fault cases a mechanism's safe response depends on — each with its log file, one
line of description and the correct outcome. There is no corpus requirement, no nightly suite and no analyzer. Before a competition, replay the two
or three that matter; after an event, keep what taught you something and delete the rest.

Three questions, always the same, needing no bespoke script per incident:

- Did anything commit an obviously wrong output — multiple owners, a stale write, a non-finite value?
- Which fault, safety or arbitration decision fired first, and from which inputs?
- Did the loop miss its deadline in that cycle?

## 4. Test architecture

### 4.1 Unit, scenario and property tests

Test the transitions you can actually reach, driven by fake snapshots: every fault → capability →
safe-response row and every clear/reset condition; arbitration priority displacement, equal-priority
conflict denial, stale release, fallback; disable / enable / auto↔teleop boundaries, including a queued
intent that must not survive them; and readiness never true on invalid or stale feedback.

Use property tests where a property is cheap and genuinely order-dependent — arbitration determinism
under candidate permutation is a five-line test worth writing. A model-based harness over randomized
request/fault/mode sequences is optional; if built, keep the failing seeds.

### 4.2 Controller and estimator tests

- Controller convergence over the entire valid domain, not one setpoint; saturation, anti-windup, sign
  conventions, discontinuity and handoff behavior.
- Target solver convergence, iteration cap, invalid domain and non-finite handling.
- Vision freshness, timestamp conversion, out-of-order frames, distance-based standard deviations
  and reset ordering.
- Interlock-pair tables: legal and illegal pairs, transition rules, the logged rejection reason.
- Reference continuity when OI, assist, auto and recovery ownership changes.

### 4.3 Simulation assertions

Simulation uses fixed steps and the same decision code and configuration as production, and asserts
outcomes, not merely absence of exceptions:

- Pose and mechanism values stay finite and within physical and safety limits.
- A requested resource produces the expected committed output and measured response.
- Paths complete with bounded tracking error and time.
- Fault injection produces the exact capability degradation and safe response expected.
- No queue grows without bound and no latent global override survives a scenario.

Where sim controller semantics differ from firmware, write down the gap and test it on hardware.

### 4.4 Hardware verification

Use progressive energy and explicit instrumentation:

1. Config/CAN/ID/calibration audit with actuators disabled.
2. Direction, units, limits, neutral mode, sensor validity and safe-response checkout.
3. Low-energy single mechanism and drive tests.
4. Characterization and latency measurements.
5. Interlock-pair and brownout-shed tests at constrained output.
6. Full-energy mechanisms, driver assists and paths.
7. Full autos, full matches and endurance/fault recovery runs.

Compare actual robot/config/calibration hashes and reject missing or placeholder transforms/gains. The
robot the routine was developed on gets the whole ladder. A second physical robot that only differs in
CAN IDs gets the config/calibration audit and one full run of each selected auto; a robot whose
mechanics, gearing or mounts differ gets the ladder for the changed mechanism and the interlock/brownout
rungs again. Whether any of it leaves a written record is the team's call.

## 5. Fault injection

Inject the faults this robot can plausibly have, and for each check detection, behavior while active, and
whether clearing it restores the capability.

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

A row belongs here when someone has a reason to doubt it.

## 6. Performance verification

### 6.1 Runtime instrumentation

Measure each runtime stage separately and together: input acquisition and per-bus wait time; estimator
and vision processing; scheduler/intent production and arbitration; planning/target solving;
constraint/power/safety resolution; output commit and logging/NT publication; and allocation rate, live
heap, GC pauses, queue depth/drops and CAN utilization.

Use low-overhead preallocated counters/histograms for per-cycle data and richer logs at a controlled
rate. Any telemetry shedding must be recorded and must not remove the decision trace needed for replay.

### 6.2 Distributions and comparisons

Report sample count, p50/p95/p99 and max, plus overrun rate: those five numbers answer almost every
real question, while p99.9 needs a thousand samples to mean anything on a 50 Hz loop. Compare like with
like — same robot, path, speed, battery condition and configuration. For an optimization, keep the
before/after traces from the same scenario and check that nothing else regressed.

### 6.3 Does it actually work

A single successful auto is a smoke test. The honest question is not how many times you ran it but what
happened the last few times and why.

- Record the number of full-speed runs and the outcome of each. **You do not have to observe a failure.**
  A failure rate you cannot schedule is not evidence you can collect: a one-in-two-hundred decision
  defect needs hundreds of runs on a field you do not have. What is worth having is a handful of runs at
  full energy with no unexplained variation, plus a cause for every failure you did see. Run until a
  gross failure (worse than roughly one in five) would have shown up, then stop spending field time.
- Track failures by cause: physical (battery, piece, field, driver) versus decision defect. Reproduce
  decision defects in replay before changing policy.
- A hard number of consecutive successes is not a gate, and "we ran it until it failed" is not an
  instruction anyone can follow.

Selection of the primary auto is a judgement call by the people who watched the runs. Write down what
you observed.

## 7. Release gates and provenance

Provenance answers "what was actually on the robot?", not "may it run?": record it, do not gate on it.

```text
build SHA + dirty state and dependency versions
robot identity
configuration/calibration/asset identifiers as deployed
log schema version
```

Deploy code, configuration and assets together. If a log's hashes disagree with what a reviewer expects,
that is a conversation and a `YELLOW` preflight note — not a robot that refuses to boot fifteen minutes
before a match. Keep the previous known-good deploy for rollback, and keep the failed run's logs.

### 7.1 Match-day preflight

One current preflight report from the deployed robot: `GREEN`, `YELLOW` with the lost capability named,
or `RED` that inhibits normal motion for the affected capability. Content and phases are in
[07 §2.2](07-pragmatic-autonomy-and-match-operations.md#22-preflight-is-a-capability-and-output-arming-decision);
preflight never moves mechanisms during construction and never suppresses a safe response.

### 7.2 Required gates

These block a competition deploy. The list is short on purpose: one person can check all of it in an
afternoon, and none of it needs a record anyone audits.

- [ ] Build passes, the boundary script passes, no vendor import outside an IO adapter.
- [ ] Decision code does not read `DriverStation`, wall clock, or dashboard state.
- [ ] Unit/scenario/simulation tests pass; a replay of any log you are keeping reproduces its decisions
      (grants, faults, issued requests), or the divergence is explained. A divergence caused by an
      unlogged wall-clock or performance input is a defect in the log, not a pass.
- [ ] The selected autos, and the OI conflict/interrupt/disable paths sampled by
      [03 §6.4](03-game-specific-guidelines.md#64-oi-verification), have run on hardware.
- [ ] Each mechanism's configured disable response has been seen at low energy, and the failure cases in
      [§1.1](#11-what-is-deliberately-not-required) have one observed representative per controller
      family.
- [ ] No placeholder calibration, no unknown-robot fallback, no test-only interlock relaxation in the
      competition build.
- [ ] Preflight is `GREEN`, or `YELLOW` with the lost capability named and accepted by the drive team.

### 7.3 Measured numbers are reported, not gated

Loop timing, accuracy and auto success numbers go in the release note so the team can see the trend; they
do not block a deploy, and there is no waiver form — if something is bad enough to block, it belongs in
§7.2 as a fact someone can check. Re-measure before the next competition
([00 §5](00-codebase-tier-map.md#5-expiry-and-retirement-rule)).

## 8. Definition of done

A surprising match decision localizes to a cycle with its inputs, owner, safety state and outputs; the
failures this team has actually had run again on demand; faults produce tested capability-specific
degradation; and engineering time goes into characterization, control quality, recovery and driver
assistance. §7.2 is the release gate; this section adds no further list.
