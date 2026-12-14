# Deferred and removed designs

Historical record. **Not normative.** Nothing in [`../architecture/`](../architecture/) cites this
file, and nothing here may be re-imported into a spec without the stated trigger.

The target architecture was trimmed in one pass after a review of what each section actually costs.
The pattern was consistent: the pieces that prevent structural mistakes were specified at research
depth, and the pieces that make the robot good were one line. Everything below was removed or reduced
because the simpler rule in the spec buys most of the value. Each entry records what was removed, what
replaced it, and the only evidence that would justify bringing it back.

## 1. Nine-phase runtime and a whole-robot snapshot record

**Removed:** `BeginCycle → AcquireInputs → EstimateState → AssessSafety → ProduceIntent → Arbitrate →
PlanAndControl → ResolveConstraints → CommitOutputs → Publish`, plus a `RobotSnapshot` carrying
environment, drive geometry, every mechanism, piece estimates, power, vision integrity and the
`safety` verdict computed from itself.

**Cost:** 150–300 hours to build, then a permanent per-change tax on every mechanism.

**Kept:** the ordering (four stages: Acquire, Decide, Constrain, Commit), the single commit point, the
same-cycle semantics, and the immutable frozen inputs.

**Why the snapshot went:** a record that contains the safety verdict computed from itself forces a
build → assess → rebuild cycle, and every service receives ten fields it does not read. Replaced by a
narrow `CycleInputs` (cycle identity, environment, drive state, mechanism states, power) plus
explicitly passed `SafetyState`. Domain state stays with the object that produced it.

**Also resolved:** the apparent contradiction between "immutable per-cycle snapshot" and the
≤ 1 KiB/cycle allocation gate. The frozen inputs are refilled into reused holders; the gate is about
new object graphs, boxing and lambda capture in the control path.

**Revisit if:** a class of bug appears that a per-service phase hook would have caught and the four
stages demonstrably did not.

## 2. Arbiter with registry-assigned request IDs, incumbency tie-break, composite transfer

**Removed:** an arbiter-owned monotonic `requestId` registry, incumbency ordering, atomic multi-resource
transfer transactions, and a full grant/deny/transfer trace protocol.

**Replaced by:** WPILib requirements as the ownership mechanism, declared `Resource`s for authority one
subsystem does not isolate, a published priority table, "highest priority wins", "equal priority is a
logged conflict that grants nobody", and one coding rule — **cleanup never writes state**.

**Why:** the bug the arbiter was built for (`finallyDo(() -> setState(DEFAULT))` overwriting the new
owner) is prevented by that one rule, which the game-tier sheet already stated. Everything else was a
second scheduler inside `CommandScheduler`, and debugging scheduling was the real cost.

**Also removed:** the phrase "requestId … stable across robot restarts". An in-memory monotonic
counter cannot be restart-stable, and across-restart replay tie-break is a non-problem.

**Revisit if:** two commands legitimately need the same resource at the same priority and neither can
be given a real priority — a design smell to fix before adding machinery.

## 3. Cycle-by-cycle equivalence tooling and a regression corpus

**Removed:** stored scenario corpora, golden traces, a comparator with documented float tolerances, a
minimization pipeline and a per-pull-request corpus run.

**Kept:** the decision-core boundary rule (no `DriverStation`, wall clock, `Timer`, dashboard state or
unlogged queue reads in decisions), the replay envelope (§2.2), and "replay twice on the same build,
then read the trace from the first divergent cycle".

**Why:** AdvantageKit already gives IO replay. The extra purity tooling pays off for a divergence you
might hit once a season, at 40–100 hours of build cost plus a maintainer.

**Revisit if:** a divergence you actually hit takes more than an afternoon to localize by reading the
log — then build the smallest comparator that answers the three triage questions.

## 4. Multi-source vision: five-part seam, three adapters, ten-step filter, per-tag-count trust

**Removed:** Limelight 3G/4 MegaTag2 *and* PhotonVision *and* QuestNav as required target sources,
gyro-rate/heading-consistency filter steps, innovation quarantine, per-source × per-tag-count trust
calibrated at three ranges, and the multi-source verification matrix.

**Kept:** one camera source (real + sim) behind `VisionIO`, the observation envelope with timestamp and
validity, the six filter steps, distance-interpolated standard deviations from a three-range tape
measure, and exactly one FPGA→CTRE conversion at the sink.

**Why:** one MegaTag2 camera with a distance table gets most of the shooting and alignment value. The
rest is estimator science, and per-source trust calibrated across tag counts is an hour per camera per
mount change that nobody re-does.

**Revisit if:** measured error at a distance or a tag count is bad enough to lose a match, or a second
source has a demonstrated task.

## 5. Temporal whole-robot scheduling

**Removed:** the skill-struct, the authored timing templates, the trigger evaluation contract, the
`Temporal/*` log schema and its evidence requirements.

**Kept:** the observation that dead time between existing skills is removed by lead-time constants
inside command composition (`deadlineFor`, `alongWith`) — now stated in
[05 §8.4](../architecture/05-performance-controls-and-autonomy.md#84-lead-time-over-existing-skills).

**Why:** a few hundred milliseconds per auto, obtainable by deploying the intake earlier in the
sequence. A scheduler that shifts start times is a second system to test for that.

**Revisit if:** a measured autopath still has idle time after the composition fix, and a template beats
the sequential version on completion time with no increase in safety interventions.

## 6. Bounded world model, track lifecycle, deterministic association

**Removed:** track records, TENTATIVE/CONFIRMED/COASTING/EXPIRED lifecycle, association rules,
`WorldModel/*` schemas, capacity/eviction policy and the world-model evidence list.

**Kept:** a coprocessor is an optional observation source with health, time validity, bounded per-cycle
work and no actuator authority (07 §3.2).

**Why:** fully designed with no demonstrated task behind it. A design with no consumer is a liability,
because fully specified things get built.

**Revisit if:** a detector has a measured task result and a consumer that needs more than one frame at a
time.

## 7. Seven-file mechanism package, six phases, shared plant across two vendor sims

**Removed:** the requirement that every mechanism ships `<Name>IO`, real IO, sim IO, no-op IO, config,
mechanism and visualizer; six mandatory lifecycle phases per mechanism; and one physics plant shared by
both vendor simulation adapters.

**Kept:** the IO split (vendor-free mechanism, vendor-only adapter), the config record, limits and safe
responses, and participation in the four runtime stages.

**Why:** four to eight hours per mechanism against about one for a vanilla subsystem is worth it by the
seventh mechanism and crushing for the first. Bring-up friction is the real cost of this architecture,
and making sim/no-op/visualizer optional is the cheapest cut. A mechanism is simulated by the adapter for
the controller family it actually uses; supporting both families on one plant is optional.

**Revisit if:** the same mechanism really runs two controller families across robots, or a mechanism is
absent on half the fleet and the conditional null checks start spreading.

## 8. Six `SafeResponse` variants and a six-name capability taxonomy

**Removed:** `CONTROLLED_STOP`, `SAFE_RETREAT`, `LIMIT_ONLY`, and the fixed capability list
(`LOCALIZATION_CONFIDENCE`, `ARM_FEEDBACK`, `PIECE_PRESENCE`, `SHOOTING`, `VISION_HEADING`,
`DRIVE_TRACTION`) with its three-state values as the mechanism for degraded operation.

**Kept:** `COAST_NO_TORQUE`, `BRAKE_NO_TORQUE`, `ACTIVE_HOLD`, `NO_OUTPUT`, and a configured limit table
mapping a condition to the reduced operation it permits.

**Why:** a decelerating stop and a retreat to a safe region both need pose validity and a collision-free
path the robot does not have, so they are not selectable responses. A reduced operating region is a
number in a table, not a neutral-mode choice. Six named capabilities were a taxonomy nobody could keep
consistent with the limit table that actually constrained the output.

**Revisit if:** a mechanism must decelerate under load for a reason `ACTIVE_HOLD` cannot express, and a
planner produces collision-free paths that safety already trusts.
