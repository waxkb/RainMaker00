# 00 — Architecture Tier Map and Dependency Rules

## 0. North star

Build a **measurable, deterministic, fault-tolerant control system**, not a universal robot
framework. Each specification assigns state, intent, control, safety and evidence to the layer that
owns it; reuse rules are in §4.

Canonical specifications: [01 core framework](01-core-framework-spec.md) ·
[02 mechanisms and vision](02-subsystem-and-vision-blueprints.md) ·
[03 game intent and autonomy](03-game-specific-guidelines.md) ·
[04 runtime, arbitration and safety](04-deterministic-runtime-arbitration-and-safety.md) ·
[05 performance and controls](05-performance-controls-and-autonomy.md) ·
[06 verification and release](06-verification-replay-and-release.md) ·
[07 liveness and match operations](07-pragmatic-autonomy-and-match-operations.md).

**Tier boundary:** the target architecture is self-contained. Source-specific extraction notes and
refactor plans live in [`../refactor/`](../refactor/README.md) and are not dependencies of the
reusable layers.

## 1. Architectural objective

Hardware is injected through AdvantageKit IO interfaces; coordination is separated from motor
controllers, so reusable code never imports a game. Dependency direction is
`Robot/RobotContainer/RobotConfig` (composition only) → framework services, drive, vision, game →
generic mechanisms → mechanism IO interfaces → CTRE/REV/sim/no-op IO.

Allowed: `game` → generic mechanisms, drive commands/signals, vision services, framework utilities,
game configuration. `drive` and `vision` → WPILib math, framework contracts, own configuration, own
vendor adapters. Generic mechanisms → their IO interface and framework lifecycle. IO → vendor
libraries and injected hardware configuration. `RobotContainer` → every layer, solely to construct
and connect them.

Forbidden: framework/drive/vision/generic mechanism → game coordinators, field landmarks, shot maps,
match rules, operator controllers. Subsystem logic → concrete `TalonFX`, `SparkMax`, `SparkFlex`,
`CANrange`, or NetworkTables camera objects. IO → game state machines or operator input. Autonomous
path-following infrastructure → a particular scoring sequence.

Build test: **delete the game, OI and game-auto packages; drive, vision, framework, mechanisms,
simulation and their tests must still compile.**

## 2. Tier definitions

Change policy describes expected edits across WPILib/vendor and game-year releases, not literal
immutability: generated Tuner constants, CAN IDs, PID gains, camera transforms, wheel dimensions and
shot maps are configuration wherever they live.

| Tier | Owns | Change policy |
| --- | --- | --- |
| Permanent framework | Runtime phases, snapshots, observations, intent/ownership mechanics, safety/constraints, lifecycle, logging/replay hooks | No game or mechanical calibration edits; API and dependency migrations are expected |
| Semi-permanent physical | Drive/odometry integration, mechanism IO/controllers, vision/fusion, robot configuration, diagnostics | Keep the contract and data flow; replace IDs, geometry, gains, models, and setpoints per robot |
| Volatile game | Resources/priorities, targets and zones, rules, OI bindings, behaviors, autos, game dashboards | Rewrite or replace per season without touching lower tiers |
| Configuration | CAN IDs, generated drivetrain definitions, gains, camera transforms, path assets, calibration bundles | Constructor-injected, hash-provenanced, and validated per robot/release |
| Evidence | Tests, replay corpus, performance distributions, release provenance | Retained across seasons and compared against measured gates |

A component belongs in the lowest tier that can own it without game or mechanical knowledge; a class
that mixes tiers is split, not made conditional on the current game.

## 3. Configuration ownership matrix

| Configuration | Owner | Must not be hard-coded in |
| --- | --- | --- |
| CAN IDs, buses, motor model, inversion, follower wiring | Per-robot `HardwareConfig` | Generic subsystem or coordinator |
| PID/feedforward/current limits | Per-mechanism config, validated on each robot | Game commands/OI |
| Wheel radius, module offsets, encoder offsets, gyro ID | Generated drivetrain definition | Path auto commands or global shot constants |
| BLine robot geometry and default kinematic constraints | Per-drivetrain `deploy/autos/config.json`; controller gains in `BLinePathFollowerConfig` | A second unrelated constants block |
| Camera (and optional tagless tracker) transforms, latency, trust, pipelines | Per-robot `VisionConfig` / source adapter | `Vision` static fields |
| Field tag layout and dimensions | Season `FieldConfig` | `Robot`, mechanism IO, drivetrain |
| Mechanism travel limits and safe positions | Mechanism config | Game coordinator |
| Game landmarks, zones, piece rules, match timeline | Season game config/state machines | Framework, drive, vision, generic mechanisms |
| Resources, mode-specific priorities and recovery budgets | Season arbitration/behavior config | IO adapters or individual commands as hidden defaults |
| Freshness limits, interlocks, safe responses, collision and power budgets | Validated physical safety config | Game wanted states or a universal `stop()` implementation |
| Loop/latency/accuracy/reliability gates and characterization results | Versioned performance/release config | Dashboard-only notes or undocumented tuning |
| Controller ports and button mapping | Season OI | Drive and mechanism classes |
| Log paths, PDH ID, brownout threshold | Robot runtime config | Game logic |

## 4. Reuse acceptance rule for every component

A component counts as permanent or semi-permanent only if it passes both gates.

1. **Boundary gate — mechanical.** It compiles with the `game`, OI and game-auto packages deleted and
   constructs without a game coordinator, a field landmark, or a season shot map.
   `templates/verify/check_boundaries.sh` is the enforcement; do not argue with it.
2. **Contract gate — judgement.** It has a named, vendor-neutral input/output contract that already
   survived a season unchanged, or it is infrastructure whose purpose is stability (clock, snapshot,
   arbiter, safety projection, logging hooks).

Passing neither means reuse its interface, tests and logging conventions — not its implementation.
Design-time review questions (contract / ownership / timing / configuration / lifecycle / safety /
performance / verification) produced these documents; they are not a per-change interview, since
applying them component by component yields documentation and no robot improvement, and the boundary
script already catches the failure mode they targeted.

## 5. Expiry and retirement rule

Anything here that must be refreshed to stay true, and has not been refreshed in one season, moves to
`docs/refactor/` and stops being cited. This covers measured budgets, release records, scorecards,
fault tables, log-name tables, replay goldens and calibration provenance. A stale normative sentence
is worse than none: `AGENTS.md` tells readers to trust what is here, so a rotted rule manufactures
confident wrong answers.

Corollaries:

- Prefer a rule that cannot rot (*missing data is `UNKNOWN`*) over one that must be maintained
  (*p99 ≤ 12 ms, measured once on a build nobody has any more*).
- An unmeasured number is a starting value, not a gate. Keep it where the code reads it, labelled a
  starting value, not in a status column here.
- Retiring an expired rule retires its citations and its card reference in the same change.
