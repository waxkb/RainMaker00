# Card — Verification

**Load when:** writing or reviewing tests, golden scenarios, SystemCheck baselines, named-command
finiteness, CI gates, architecture tests, coverage, or deciding whether a change is done.
**Governing spec:** [`architecture.md`](../../architecture/architecture.md) §14 (all of 14.1–14.6) and
§20; also §12 (`### Simulation with maple-sim`).

## Read in this order

1. `architecture#14-layer-8-verification`.
2. `architecture#141-state-machine-framework-tests`,
   `architecture#142-state-machine-golden-tests`.
3. `architecture#143-systemcheck-gates`, `architecture#144-named-command-finiteness`.
4. `architecture#simulation-with-maple-sim`.
5. `architecture#145-ci-gates`, `architecture#146-architecture-tests`.
6. `architecture#20-definition-of-done`.

## Rules that bite

- **Six gates, all enforced.** A gate that only logs is not a gate.
- **The framework gets the best tests.** `StateMachineTest` covers a blocked guard, a fired timeout
  with logging, `setWanted` during `onEnter`, entry/exit ordering, an unreachable state rejected by
  the builder, `settled()`, and the event drain.
- **Every machine has a golden scenario.** For `SuperStructure`, `ShooterFSM`, `IntakeFSM`,
  `TargetFSM` and each mechanism, a scripted `TransitionContext` drives the machine and the emitted
  `TransitionEvent` trace must match the golden file. Golden files are reviewable diffs.
- **SystemCheck keys are enums** (`StepId` + `MetricId`, never raw strings), and a test asserts the
  factory's key set equals the generated table's key set. The generator must emit enum-keyed tables.
- **SystemCheck's run model is retained:** `CAPTURE`/`CHECK` modes, a step = actuation command +
  settle + sample window + real `connected` supplier, per-metric `Aggregation`
  (`MEAN`/`MAX`/`MIN`/`FINAL`) with a unit-suffixed metric name, result precedence
  `ERROR > FAIL > SKIPPED > PASS`, `NaN` ⇒ `ERROR`, no baseline ⇒ `SKIPPED`.
- **Baselines are generated, never hand-written or read at runtime:**
  `scripts/build_system_check_baselines.py` parses `.wpilog` `CAPTURE` logs (last completed run per
  log) into `SystemCheckBaselines.java` — min runs per metric, range margin fraction, percentile bounds
  at higher counts, outlier trim, unit-aware margin floors — plus a Markdown report. The generated file
  is excluded from formatting. Log fetching is a script; the generator and fetch script are tested in
  `scripts/tests/`.
- **An unevaluated metric raises a Driver Station `Alert`:** `"SystemCheck: N metrics unevaluated"`.
- **Connectivity checks are real**, not a constant `true`; a mechanism that cannot report connectivity
  exposes nothing and its step is `SKIPPED` with `Disconnected`.
- **Baselines have a deadline:** if none exist by the cutoff, the framework is gated behind a feature
  flag and that is documented. The capture workflow is documented in `docs/system-check-baselines.md`
  (including the table's current state) and run at least once per robot before the first event.
- **Every named command (BLine path event trigger) terminates** in simulation, or is declared
  `PERSISTENT` (§14.4).
- **CI runs build, test, format, a non-empty sim auto that fails hard and runs headless, the
  named-command manifest test, the architecture tests, the Python tooling suite, the docs-kit check
  (`scripts/check_agents_docs.sh`), and a real coverage ratchet** (`jacocoTestCoverageVerification`
  limited to `framework/` and `coordination/`, not a report-only JaCoCo). SpotBugs,
  OpenRewrite and AI review are advisory; a pre-commit hook formats; `BuildConstants` is generated.
  The sim auto runs in `SimConfig` on the maple-sim arena: a named non-empty auto must progress ≥ 1 m
  with no exceptions and the Gradle task fails (throw, not log) otherwise.
- **Architecture tests are plain JUnit** reading sources or bytecode. They assert, among others: no
  `getRobotType()` outside `config/`; no `getMaxSpeed()`-style robot-type-switched getter; no
  `subsystems..` import of `generated..`; no drivetrain implementation import outside `config/`; no
  `com.pathplanner..` import (BLine-only autos); `SuperStructure` imports no concrete subsystem; no
  state-enum `switch` outside `framework/`; `MotorIO` has `MotorIONoop` and every vendor adapter has a
  sim counterpart; every `XxxIO` has a `*IONoop` and `*IOSim`; no vendor type in an `XxxIO`/`MotorIO`
  interface signature; `frc.robot.lib..` imports no robot package except `frc.robot.framework..`, no `DriverStation`, no `getRobotType()`;
  no `Notifier`/thread creation in sim IO; every `MechanismConfig` is validated at startup; every
  `StateSpec` declares exactly one of `timeout(...)`/`hold()`; every live tunable is bounded and keyed
  `/Tuning/<Mechanism>/...`; no gain/soft-limit write in `periodic()`/tick; log keys derive from
  `logKey`; every `Tickable` is in `TickOrder.ORDER` and every mechanism in `ControlBus`;
  `robotPeriodic()` is `beforeScheduler()` → scheduler → `afterScheduler()`; `updateInputs` has no
  default implementation; maple-sim (`org.ironmaple..`) is imported only by `*IOSim`,
  `config/SimConfig`, and tests; and `SimulatedArena.getInstance().simulationPeriodic()` appears only
  in `Robot.simulationPeriodic()` (or `LoggedRobot.simulationPeriodic()`).
- **Mechanism behavior is tested at the right layer:** each mechanism's goal machine has a golden
  trace; `MechanismSimTest` is a stepped, fake-clock, headless sim test (no wall-clock sleeps) driving
  goals, homing and stall/disconnect cases; `MechanismConfig` validation throws on a missing required
  field or non-finite value at startup.
- **Retained tests are the model:** `SystemCheckTest`, `AutoChooserTest`, `PositionUtilsTest`,
  `TestWhenCanShootInHubLogic`, `TestShotCalculator`, `TestVision`, `TestShooterStateMachine`,
  `TestIndexer`, `TestTargetSelectionStateMachine`. Keep and expand them; do not rewrite them onto a
  new framework.

## Tests and evidence

Expected locations from `architecture#17-folder-layout`:
`src/test/java/frc/framework/StateMachineTest.java`, `.../framework/TickOrderTest.java`,
`.../coordination/*FSMGoldenTest.java`, `.../scenarios/*.txt`, `.../architecture/*Test.java`,
`SystemCheckKeySetTest.java`, `NamedCommandFinitenessTest.java`, plus the existing tests.

## Checklist

- [ ] New behavior has a test at the right layer (pure, sim, or golden); mechanism goals, homing and
      safety contracts each have one, and `MechanismConfig` validation fails loud in a test.
- [ ] A new state has a golden scenario and, if it commands motion, exactly one of `timeout(...)` or
      `hold()`.
- [ ] A new SystemCheck metric is an enum value, is in the key-set test, and the generated
      `SystemCheckBaselines.java` was regenerated by the script (never hand-edited).
- [ ] A new named command is in the manifest and the finiteness test.
- [ ] A new architectural invariant has an architecture test.
- [ ] CI gates (build, test, format, sim auto, named commands, architecture, Python, docs kit, coverage
      ratchet) pass.
- [ ] The sim auto ran on `SimConfig`/maple-sim and failed hard; the maple-sim import-boundary and
      arena-tick architecture assertions are in place.
- [ ] `architecture#20-definition-of-done` is satisfied, and `./scripts/check_agents_docs.sh` passes.
