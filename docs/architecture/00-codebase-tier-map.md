# 00 — Architecture Tier Map and Dependency Rules

## 0. North star

Build a **measurable, deterministic, fault-tolerant control system**, not a universal robot framework. The desired robot can explain every action from a timestamped snapshot, resolve competing driver/auto/recovery intents without stale transitions, remain useful through partial failures, and improve against numerical latency/accuracy/reliability gates.

The architecture separates:

- **State:** timestamped observations, freshness, estimation and integrity.
- **Intent:** resource-scoped requests, priorities and deterministic ownership resolution.
- **Control:** continuous references, characterized dynamics and constrained trajectories.
- **Safety:** independent interlocks, collision/power limits, capability degradation and mechanism-specific safe responses.
- **Evidence:** complete decision traces, automated replay regression and hardware performance distributions.

The canonical specifications are:

1. [Core framework and hardware integration](01-core-framework-spec.md).
2. [Mechanism and vision integration](02-subsystem-and-vision-blueprints.md).
3. [Game intent and autonomous behavior](03-game-specific-guidelines.md).
4. [Deterministic runtime, arbitration and safety](04-deterministic-runtime-arbitration-and-safety.md).
5. [Performance, controls, estimation and autonomy](05-performance-controls-and-autonomy.md).
6. [Verification, replay and release engineering](06-verification-replay-and-release.md).
7. [Pragmatic autonomy, independent liveness and match operations](07-pragmatic-autonomy-and-match-operations.md).

**Reuse constraint:** reuse concrete code only when its contract is demonstrably stable. Otherwise reuse observations, ownership, safety, logging and test contracts. A unique mechanism gets a custom controller; it is not distorted to fit a generic base class. New abstraction must remove real duplication or enable a measured capability.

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

## 2. What “zero change” means

No FRC source is literally immutable across WPILib and vendor releases. Definitions:

- **Permanent** means no game-specific edits and no mechanical calibration edits. API migrations and annual dependency updates are expected.
- **Semi-permanent** means retain the class contract and data flow, but inject new IDs, geometry, tuning, device models, and mechanism states.
- **Volatile** means expected to be rewritten or replaced for each game without modifying lower tiers.

Generated Tuner constants, CAN IDs, PID gains, camera transforms, wheel dimensions, and shot maps are **configuration**, even when they live beside permanent code.

## 3. Tier definitions

| Tier | Owns | Change policy |
| --- | --- | --- |
| Permanent framework | Runtime phases, snapshots, observations, intent/ownership mechanics, safety/constraints, lifecycle, logging/replay hooks | No game or mechanical calibration edits; API and dependency migrations are expected |
| Semi-permanent physical | Drive/odometry integration, mechanism IO/controllers, vision/fusion, robot configuration, diagnostics | Keep the contract and data flow; replace IDs, geometry, gains, models, and setpoints per robot |
| Volatile game | Resources/priorities, targets and zones, rules, OI bindings, behaviors, autos, game dashboards | Rewrite or replace per season without touching lower tiers |
| Configuration | CAN IDs, generated drivetrain definitions, gains, camera transforms, path assets, calibration bundles | Constructor-injected, hash-provenanced, and validated per robot/release |
| Evidence | Tests, replay corpus, performance distributions, release provenance | Retained across seasons and compared against measured gates |

A component belongs in the lowest tier that can own it without game or mechanical knowledge. When a class mixes tiers, split it rather than adding a conditional for the current game.

## 4. Configuration ownership matrix

| Configuration | Owner | Must not be hard-coded in |
| --- | --- | --- |
| CAN IDs, buses, motor model, inversion, follower wiring | Per-robot `HardwareConfig` | Generic subsystem or coordinator |
| PID/feedforward/current limits | Per-mechanism config, validated on each robot | Game commands/OI |
| Wheel radius, module offsets, encoder offsets, gyro ID | Generated drivetrain definition | Path auto commands or global shot constants |
| BLine robot geometry and default kinematic constraints | Per-drivetrain `deploy/autos/config.json`; controller gains in `BLinePathFollowerConfig` | A second unrelated constants block |
| Camera/Quest transforms, latency, trust, pipelines | Per-robot `VisionConfig` | `Vision` static fields |
| Field tag layout and dimensions | Season `FieldConfig` | `Robot`, mechanism IO, drivetrain |
| Mechanism travel limits and safe positions | Mechanism config | Game coordinator |
| Game landmarks, zones, piece rules, match timeline | Season game config/state machines | Framework, drive, vision, generic mechanisms |
| Resources, mode-specific priorities and recovery budgets | Season arbitration/behavior config | IO adapters or individual commands as hidden defaults |
| Freshness limits, interlocks, safe responses, collision and power budgets | Validated physical safety config | Game wanted states or a universal `stop()` implementation |
| Loop/latency/accuracy/reliability gates and characterization results | Versioned performance/release config | Dashboard-only notes or undocumented tuning |
| Controller ports and button mapping | Season OI | Drive and mechanism classes |
| Log paths, PDH ID, brownout threshold | Robot runtime config | Game logic |

## 5. Reuse acceptance rule for every component

Before calling a component permanent or semi-permanent, answer all nine questions:

1. **Contract:** What vendor-neutral inputs and outputs does it expose?
2. **Ownership:** Which resources does it request, and how does priority-based ownership prevent conflicting or stale writes?
3. **Timing:** What timestamps, freshness limits, latency and execution budget does it require?
4. **Configuration:** Which values vary by robot or season, and are they constructor-injected and hash-provenanced?
5. **Lifecycle:** What happens on construction, disable, enable, interruption, ownership transfer, and destruction?
6. **Safety:** Which independent interlocks and mechanism-specific degraded/safe responses apply?
7. **Performance:** What accuracy, response, recovery and resource metrics define success?
8. **Verification:** Which pure/property test, replay check, simulation assertion, fault injection and hardware validation prove the contract?
9. **Reuse evidence:** Is this a genuinely stable repeated contract, or should only its interfaces/tests/conventions be reused?

If a reusable class cannot be instantiated without constructing a game coordinator, reading a field landmark, or selecting a season shot map, it has not passed the boundary test.
