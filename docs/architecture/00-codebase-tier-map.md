# 00 — Architecture Tier Map and Dependency Rules

## 0. North star

Build a **measurable, deterministic, fault-tolerant control system**, not a universal robot framework.
Each spec assigns state, intent, control, safety and evidence to the layer that owns it; reuse rules are
in §4.

Specs: [01 core framework](01-core-framework-spec.md) ·
[02 mechanisms and vision](02-subsystem-and-vision-blueprints.md) ·
[03 game intent and autonomy](03-game-specific-guidelines.md) ·
[04 runtime, arbitration and safety](04-deterministic-runtime-arbitration-and-safety.md) ·
[05 performance and controls](05-performance-controls-and-autonomy.md) ·
[06 verification and release](06-verification-replay-and-release.md) ·
[07 liveness and match operations](07-pragmatic-autonomy-and-match-operations.md).

**Tier boundary:** this tree is self-contained; history lives in git, and no reusable layer depends on
it.

## 1. Architectural objective

Hardware is injected through AdvantageKit IO interfaces; coordination is separated from motor
controllers, so reusable code never imports a game. Dependency direction:
`Robot/RobotContainer/RobotConfig` (composition only) → framework services, drive, vision, game →
generic mechanisms → mechanism IO interfaces → CTRE/REV/sim/no-op IO.

Allowed: `game` → generic mechanisms, drive commands/signals, vision services, framework utilities,
game config. `drive`/`vision` → WPILib math, framework contracts, own config, own vendor adapters.
Generic mechanisms → their IO interface and framework lifecycle. IO → vendor libraries and injected
hardware config. `RobotContainer` → every layer, solely to construct and connect them.

Forbidden: framework/drive/vision/generic mechanism → game coordinators, field landmarks, shot maps,
match rules, operator controllers. Subsystem logic → concrete `TalonFX`, `SparkMax`, `SparkFlex`,
`CANrange` or NetworkTables camera objects. IO → game state machines or operator input. Autonomous
path-following infrastructure → a particular scoring sequence.

Build test: **delete the game, OI and game-auto packages; drive, vision, framework, mechanisms,
simulation and their tests must still compile.**

## 2. Tier definitions

Change policy describes expected edits across WPILib/vendor and game-year releases, not literal
immutability: generated Tuner constants, CAN IDs, PID gains, camera transforms, wheel dimensions and
shot maps are configuration wherever they live.

| Tier | Owns | Change policy |
| --- | --- | --- |
| Permanent framework | Runtime phases, snapshots, observations, intent/ownership mechanics, safety/constraints, lifecycle, logging/replay hooks | No game/mechanical calibration edits; API and dependency migrations expected |
| Semi-permanent physical | Drive/odometry, mechanism IO/controllers, vision/fusion, robot config, diagnostics | Keep contract and data flow; replace IDs, geometry, gains, models, setpoints per robot |
| Volatile game | Resources/priorities, targets and zones, rules, OI bindings, behaviors, autos, game dashboards | Rewrite per season without touching lower tiers |
| Configuration | CAN IDs, generated drivetrain definitions, gains, camera transforms, path assets, calibration bundles | Constructor-injected, hash-provenanced, validated per robot/release |
| Evidence | Tests, replay corpus, performance distributions, release provenance | Retained across seasons, compared against measured gates |

A component belongs in the lowest tier that can own it without game or mechanical knowledge; a class
that mixes tiers is split, not made conditional on the current game.

## 3. Configuration ownership matrix

| Configuration | Owner | Must not be hard-coded in |
| --- | --- | --- |
| CAN IDs, buses, motor model, inversion, follower wiring | Per-robot `HardwareConfig` | Generic subsystem/coordinator |
| PID/feedforward/current limits | Per-mechanism config, validated per robot | Game commands/OI |
| Wheel radius, module/encoder offsets, gyro ID | Generated drivetrain definition | Path auto commands, global shot constants |
| BLine robot geometry, default kinematic constraints | Per-drivetrain `deploy/autos/config.json`; gains in `BLinePathFollowerConfig` | A second unrelated constants block |
| Camera (and optional tagless tracker) transforms, latency, trust, pipelines | Per-robot `VisionConfig` / source adapter | `Vision` static fields |
| Field tag layout and dimensions | Season `FieldConfig` | `Robot`, mechanism IO, drivetrain |
| Mechanism travel limits and safe positions | Mechanism config | Game coordinator |
| Game landmarks, zones, piece rules, match timeline | Season game config/state machines | Framework, drive, vision, generic mechanisms |
| Resources, mode priorities, recovery budgets | Season arbitration/behavior config | IO adapters, individual commands as hidden defaults |
| Freshness limits, interlocks, safe responses, collision and power budgets | Validated physical safety config | Game wanted states, a universal `stop()` |
| Loop/latency/accuracy/reliability gates, characterization results | Versioned performance/release config | Dashboard-only notes, undocumented tuning |
| Controller ports and button mapping | Season OI | Drive and mechanism classes |
| Log paths, PDH ID, brownout threshold | Robot runtime config | Game logic |

## 4. Reuse acceptance rule for every component

A component counts as permanent or semi-permanent only if it passes both gates.

1. **Boundary gate — mechanical.** It compiles with the `game`, OI and game-auto packages deleted and
   constructs without a game coordinator, field landmark or season shot map.
   `templates/verify/check_boundaries.sh` is the enforcement; do not argue with it.
2. **Contract gate — judgement.** It has a named, vendor-neutral input/output contract that survived a
   season unchanged, or it is infrastructure whose purpose is stability (clock, snapshot, arbiter,
   safety projection, logging hooks).

Passing neither means reuse its interface, tests and logging conventions — not its implementation. The
design-time review questions (contract / ownership / timing / configuration / lifecycle / safety /
performance / verification) produced these documents; they are not a per-change interview.

## 5. Expiry and retirement rule

Anything here that must be refreshed to stay true, and has not been refreshed in one season, is deleted
and stops being cited: measured budgets, release records, scorecards, fault tables, log-name tables,
replay goldens, calibration provenance. A stale normative sentence is worse than none: a rotted rule
manufactures confident wrong answers.

- Prefer a rule that cannot rot (*missing data is `UNKNOWN`*) over one that must be maintained
  (*p99 ≤ 12 ms, measured once on a build nobody has any more*).
- An unmeasured number is a starting value, not a gate: keep it where the code reads it, labelled as
  such, not in a status column here.
- Retiring an expired rule retires its citations and card reference in the same change.
