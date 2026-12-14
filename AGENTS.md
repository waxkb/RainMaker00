# AGENTS.md — FRC robot work under the RainMaker architecture

This file is a **router, not a spec**. It contains the rules that apply to *every* change, plus
where to read the rest. The normative specifications are in `docs/architecture/` (~31k words,
~45k tokens). Do not read them wholesale; read the sections named below.

## How to use this file

1. Classify the task with the routing table in §4, or with `docs/agents/index.md`.
2. Read the card for that area: `docs/agents/cards/<area>.md` (300–900 words).
3. Open **only** the spec sections the card cites. Get anchors with
   `rg -n '^#{1,4} ' docs/architecture/04-*.md`.
4. Stop reading when the card + cited sections answer the question. If they do not, say what is
   missing instead of inventing a requirement, a limit, or a number.
5. Concrete numbers (gains, CAN IDs, travel limits, budgets, thresholds) come from configuration
   records and calibration for *this* robot. Never copy a number from another robot, a template
   default, or a spec example without a cited source.

Reading the whole `docs/` or `templates/` tree is a failure mode, not thoroughness. The specs
duplicate each other deliberately; loading them all produces confident contradictions.

## 1. Non-negotiable runtime invariants (verbatim, `04#1-purpose`)

<!-- invariants:sync docs/architecture/04-deterministic-runtime-arbitration-and-safety.md -->
1. Each control cycle has one immutable decision snapshot. Control logic never observes half-old/half-new values because a supplier read a device again mid-cycle.
2. No game command, subsystem `periodic()`, callback, or vision thread writes an actuator directly.
3. Every actuator receives at most one committed request per control cycle, with a named owner, cycle ID, and safety provenance.
4. Safety and physical limits run after intent arbitration and immediately before output commit.
5. Missing data is `UNKNOWN`/invalid, not a plausible zero, `EMPTY`, `FULL`, or last-known-good value without an explicit freshness policy.
6. Decision logic uses logged time and logged external inputs. Thread scheduling, map iteration, wall-clock time, and dashboard state cannot change a decision.
7. Every ownership change is ownership-checked. An old or displaced command cannot overwrite the current owner's request.
8. Performance degradation reduces telemetry or optional planning work, never input validity checks, safety evaluation, or output control.
9. Behavior required after a main-loop/JVM failure must have a demonstrated device/system-level containment mechanism. An in-process watchdog is not independent of that failure.
<!-- /invariants:sync -->

## 2. Tier and dependency rules (`docs/architecture/00-codebase-tier-map.md`)

```text
Robot / RobotContainer / RobotConfig        composition only
framework  ← drive, vision, mechanisms, tests
game        → framework, drive, vision, mechanisms   (one-way, never reversed)
IO adapters → vendor libraries                        (only layer that may)
```

- A class belongs in the **lowest tier** that can own it without game or mechanical knowledge.
  When a class mixes tiers, split it — do not add a conditional for the current game.
- Forbidden: framework/drive/vision/generic mechanism → game, field landmarks, shot maps, match
  rules, OI. Subsystem logic → `TalonFX`/`SparkMax`/`CANrange`/camera objects. IO → state machines.
  Autos → a specific scoring sequence.
- **Build test:** delete the `game`, OI and game-auto packages; drive, vision, framework,
  mechanisms, simulation and their tests must still compile.
- Reusable code needs a demonstrably stable contract. Otherwise reuse interfaces, decision traces,
  safety rules, tests and logging conventions only. A unique mechanism gets a custom controller.
- Configuration ownership is fixed by the matrix in `00#3-configuration-ownership-matrix`.
  IDs/geometry/gains/camera transforms/setpoints are constructor-injected configuration, never
  constants inside generic code or game logic.

## 3. Rules that bite in every change

- Subsystem `periodic()` is not a control path. The deterministic runtime commits outputs; a
  command submits an `IntentRequest` every cycle and, when it ends, simply stops submitting.
- Nothing outside `Commit` writes an actuator — not a command, callback, vision thread, or
  dashboard.
- **Cleanup never writes state.** `finallyDo`, `onEnd`, an interrupted auto phase or an emergency
  handler may only stop submitting an intent; it may not set a wanted state, install a default
  position, or write a mechanism. This rule is what makes the ownership model safe.
- Every input carries a timestamp and a `Validity`. Missing data is `UNKNOWN`/`NaN`, never a
  plausible `0`, `EMPTY`, `FULL`, or last-known-good without an explicit freshness policy.
- Freshness limits belong to the **consumer**, not one global timeout.
- `stop()` is not a safety specification: disable/fault behavior is a configured, validated
  `SafeResponse` per mechanism (`04#62-mechanism-specific-safe-responses`).
- Decision code never reads `DriverStation`, `Timer`, `SmartDashboard`, NetworkTables, filesystem,
  wall clock, or unseeded randomness. Use the replay-aware clock and logged environment inputs.
- Safety is not an intent. It runs after arbitration and may modify, defer or reject a request, and
  every modification is logged with original request, final request and limiting constraint.
- Readiness is not a boolean: expose measured error, tolerance, stable time and limiting reason.
- Tuning is competition-gated and logged as a replay input when enabled.
- No placeholder calibration, unknown-robot fallback, or test-only interlock relaxation in a
  release bundle.

## 4. Routing table

| Task | Card | Minimum spec sections |
| --- | --- | --- |
| Cycle order, frozen inputs, freshness, ownership, arbitration | `runtime-arbitration` | 04 §2–5, §9 |
| Safety projection, faults, capabilities, power, liveness, preflight | `safety-faults-liveness` | 04 §6–8, 07 §2 |
| Mechanism (motor, sensor, IO, sim, readiness, command) | `mechanisms` | 02 §1–7, 01 §3 |
| Vision sources, filtering, trust, pose fusion | `vision-estimation` | 02 §8, 05 §6 |
| Drive, odometry, path following, autos | `drive-paths-autos` | 01 §4–5, 05 §4 |
| Game model, OI, behaviors, coordinator, auto routines | `game-oi-behaviors` | 03, 05 §8 |
| Config records, identity, tuning gate, release bundle | `config-release` | 01 §2/§7, 06 §7 |
| Tests, replay, release gates | `verification-replay` | 06 §1–6 |

Cross-cutting per-change checklist: §6. Full path/keyword map: `docs/agents/index.md`.

## 5. Small-change protocol (bugfixes, tuning, one-file patches)

Most bugfixes are **local**. Do not refactor toward the spec inside a bugfix.

1. Read the governing card's *Hard rules* and *Checklist* only.
2. Reproduce with a test at the same layer: pure test for a policy/arbitration/safety decision,
   sim test for control or mechanism behavior, a replay of the log that showed the divergence.
3. Fix the input, the policy, or the configuration — **never** relax validity, freshness, limits,
   arbitration or safety to make a test or a robot pass. If the fix genuinely requires changing an
   invariant, stop and ask; that is an architecture change.
4. Check the change cannot alter a decision trace silently: if a logged name, unit, or ordering
   changes, update the spec section and the card citation in the same change.

## 6. Before you call it done

- [ ] `./templates/verify/check_boundaries.sh` passes (dependency direction).
- [ ] Build plus the layer-appropriate tests pass; simulation asserts outcomes, not just no-throw.
- [ ] No new vendor import outside an IO adapter; no game import below `game`.
- [ ] One committed request per actuator per cycle, with owner/cycle/safety provenance.
- [ ] Fault, stale-input and disable behavior for anything touched has a tested response.
- [ ] Log/debug names still emitted; no new control-path read of DS/NT/wall clock.
- [ ] If a component became permanent, it passes the boundary gate in
      `00#4-reuse-acceptance-rule-for-every-component` (`templates/verify/check_boundaries.sh`).
- [ ] Nothing added to the docs can rot silently: no unmeasured budget presented as a gate, no status
      markers, no waiver records (`00#5-expiry-and-retirement-rule`).

## 7. Where things are

| Path | Contents |
| --- | --- |
| `docs/architecture/00–07` | Normative target architecture (read by section) |
| `docs/refactor/` | Historical source extraction notes and the refactor plan. Historical, not normative. |
| `templates/` | `.java.template` skeletons implementing the specs; copy order in `templates/README.md` |
| `templates/MANIFEST.md` | Area → files → purpose → governing spec section |
| `templates/verify/` | Boundary and template-sync scripts |
| `docs/agents/` | This router, its index, and the area cards |

## 8. If you are working in the spec source repository

- `docs/architecture/` is normative and self-contained; `docs/refactor/` is history. Do not make
  the target architecture depend on names or structures that only exist in the refactor notes.
- `templates/` is secondary to the spec. Keep them consistent; `templates/MANIFEST.md` is the link
  between them.
- `docs/agents/*` is a router. It must not become a second spec: no new requirements, no
  paraphrased thresholds, no duplicated tables. Add pointers, not content.
- After editing a heading in `docs/architecture/`, run `./scripts/check_agents_docs.sh` — it fails on
  broken anchors, over-budget files, invariant drift against `04 §1`, and duplication drift of the
  cycle pipeline and safe-response names.
