# 00 — Architecture Tier Map and Dependency Rules

## 0. North star

Build a **measurable, deterministic, fault-tolerant control system**, not a universal robot
framework. Every spec below assigns its state, intent, control, safety, or evidence to the layer
that owns it; reuse rules are in §4.

The canonical specifications are:

1. [Core framework and hardware integration](01-core-framework-spec.md).
2. [Mechanism and vision integration](02-subsystem-and-vision-blueprints.md).
3. [Game intent and autonomous behavior](03-game-specific-guidelines.md).
4. [Deterministic runtime, arbitration and safety](04-deterministic-runtime-arbitration-and-safety.md).
5. [Performance, controls, estimation and autonomy](05-performance-controls-and-autonomy.md).
6. [Verification, replay and release engineering](06-verification-replay-and-release.md).
7. [Independent liveness, optional perception and match operations](07-pragmatic-autonomy-and-match-operations.md).

**Tier boundary:** the target architecture is self-contained. Source-specific extraction notes and refactor plans live in [`../refactor/`](../refactor/README.md); they are not dependencies of the reusable layers.

## 1. Architectural objective

Hardware is injected through AdvantageKit IO interfaces, and high-level coordination is separated from individual motor controllers. The dependency direction is explicit so reusable code never imports a game:

```text
                       composition only
              Robot / RobotContainer / RobotConfig
                  │            │             │
                  ▼            ▼             ▼
          framework services  drive + vision  game package
                  ▲            ▲             │
                  │            │             ▼
                  └──── generic mechanisms ◀─┘
                               ▲
                               │
                    mechanism IO interfaces
                               ▲
                               │
                 CTRE / REV / sim / no-op IO
```

Allowed dependencies:

- `game` → generic mechanisms, drive commands/signals, vision services, framework utilities, and game configuration.
- `drive` and `vision` → WPILib math, framework contracts, their own configuration, and their vendor adapters.
- generic mechanisms → their own IO interface and framework lifecycle.
- IO implementations → vendor libraries and injected hardware configuration.
- `RobotContainer` → every layer, solely to construct and connect them.

Forbidden dependencies:

- framework/drive/vision/generic mechanism → game coordinators, field landmarks, shot maps, match rules, or operator controllers.
- subsystem logic → concrete `TalonFX`, `SparkMax`, `SparkFlex`, `CANrange`, or NetworkTables camera objects.
- IO implementations → game state machines or operator input.
- autonomous path-following infrastructure → a particular scoring sequence.

A useful build test is: **delete the game, OI, and game-auto packages; the drive, vision, framework, mechanisms, simulation, and their tests must still compile.**

## 2. Tier definitions

Change policy describes expected edits across WPILib/vendor and game-year releases, not literal
immutability. Generated Tuner constants, CAN IDs, PID gains, camera transforms, wheel dimensions,
and shot maps are configuration wherever they live.

| Tier | Owns | Change policy |
| --- | --- | --- |
| Permanent framework | Runtime phases, snapshots, observations, intent/ownership mechanics, safety/constraints, lifecycle, logging/replay hooks | No game or mechanical calibration edits; API and dependency migrations are expected |
| Semi-permanent physical | Drive/odometry integration, mechanism IO/controllers, vision/fusion, robot configuration, diagnostics | Keep the contract and data flow; replace IDs, geometry, gains, models, and setpoints per robot |
| Volatile game | Resources/priorities, targets and zones, rules, OI bindings, behaviors, autos, game dashboards | Rewrite or replace per season without touching lower tiers |
| Configuration | CAN IDs, generated drivetrain definitions, gains, camera transforms, path assets, calibration bundles | Constructor-injected, hash-provenanced, and validated per robot/release |
| Evidence | Tests, replay corpus, performance distributions, release provenance | Retained across seasons and compared against measured gates |

A component belongs in the lowest tier that can own it without game or mechanical knowledge. When a class mixes tiers, split it rather than adding a conditional for the current game.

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

A component counts as permanent or semi-permanent only if it passes both gates:

1. **Boundary gate — mechanical.** It compiles with the `game`, OI and game-auto packages deleted, and
   it can be constructed without a game coordinator, a field landmark, or a season shot map.
   `templates/verify/check_boundaries.sh` is the enforcement; do not argue with it.
2. **Contract gate — judgement.** It has a named, vendor-neutral input/output contract that has
   already survived a season unchanged, or it is infrastructure whose entire purpose is to be stable
   (clock, snapshot, arbiter, safety projection, logging hooks).

If it passes neither, reuse its interface, its tests and its logging conventions — not its
implementation. That is the whole rule; anything more specific belongs to the component's own
section.

Design-time review questions (contract / ownership / timing / configuration / lifecycle / safety /
performance / verification) were how these documents were derived. They are not a per-change
interview: applying them component by component produces documentation and no robot improvement,
and the boundary script already catches the failure mode they were aimed at.

## 5. Expiry and retirement rule

Anything in these specifications that has to be refreshed to stay true, and has not been refreshed in
one season, moves to `docs/refactor/` and stops being cited.

This applies to measured budgets, release records, scorecards, fault tables, log-name tables, replay
goldens and calibration provenance. A stale normative sentence is worse than no sentence: `AGENTS.md`
tells a reader — human or agent — to trust what is here, so a rotted rule manufactures confident wrong
answers.

Corollaries:

- Prefer a rule that cannot rot (*missing data is `UNKNOWN`*) over one that must be maintained
  (*p99 ≤ 12 ms, measured once on a build nobody has any more*).
- An unmeasured number is a starting value, not a gate. Keep it where the code reads it, labelled a
  starting value, not in a status column here.
- When a rule expires, retire its citations and its card reference in the same change.
