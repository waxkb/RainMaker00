# RainMaker Robot Architecture

This repository contains an architecture extraction of **FRC 360's RainMaker26** and a target design for a deterministic, measurable, fault-tolerant FRC control system. It is an engineering guide and template set, not yet a runnable robot project.

The target is not “a generic framework for every robot.” It is a small, sharp runtime plus season-specific controls that can:

- Make every decision from one timestamped, freshness-checked snapshot.
- Arbitrate driver, auto, assistance, and recovery intents with explicit leases, priorities, and preemption.
- Constrain every output through independent physical, electrical, collision, and feedback-validity safety.
- Degrade capability deliberately instead of treating health as telemetry only.
- Replay match decisions automatically and release against measured latency, accuracy, timing, and reliability gates.

## Source and verification baseline

- Source: `/home/max/RainMaker26`
- Analyzed commit: `fa710eedb31eb53b68883fe2bcc5e54ca36268c5` (`feature/questnav-testing`)
- Scope: 106 production Java files, eight test classes, build configuration, vendor dependencies, deploy assets, dashboard layout, and existing architecture documentation
- Verification: `./gradlew test` passed all **107 tests** on the analyzed source
- Template verification: `templates/verify/` provides boundary checks and a sync script; copy the templates into a WPILib/AdvantageKit project and run `./gradlew compileJava test` with the annotation processor enabled
- The source repository was not modified

Existing RainMaker26 documentation was a starting point. Where current behavior and the target design differ, the documents say **current**, **extract**, or **proposed**. The target contracts are not claims that those capabilities already exist.

## Architecture documents

| Document | Purpose |
| --- | --- |
| [00 — Architecture and Codebase Tier Map](docs/architecture/00-codebase-tier-map.md) | North star, dependency rules, reuse limits, and classification of current assets |
| [01 — Core Framework Spec](docs/architecture/01-core-framework-spec.md) | Hardware IO, simulation, swerve/odometry, path following, deterministic shell, and logging |
| [02 — Mechanism and Vision Blueprints](docs/architecture/02-subsystem-and-vision-blueprints.md) | Physical contracts, mechanism-specific safety, estimation integrity, and hardware/sim parity |
| [03 — Game Intent, OI, Commands, and Autos](docs/architecture/03-game-specific-guidelines.md) | Replaceable game policies, resource intents, command lifecycle, and bounded autonomous behavior |
| [04 — Component Spec Sheets](docs/architecture/04-component-spec-sheets.md) | Component-by-component current responsibilities, extraction decisions, and acceptance gates |
| [05 — Refactoring and Performance Roadmap](docs/architecture/05-refactoring-roadmap.md) | Concrete coupling findings, migration sequence, and foundation/competitive release gates |
| [06 — Deterministic Runtime, Arbitration, and Safety](docs/architecture/06-deterministic-runtime-arbitration-and-safety.md) | **Canonical cycle contract**, snapshots/freshness, intent leases/epochs, independent safety, faults, and degraded operation |
| [07 — Performance, Controls, Estimation, and Autonomy](docs/architecture/07-performance-controls-and-autonomy.md) | Latency compensation, constrained drive/mechanism control, calibrated estimation, continuous targeting, auto budgets, and numerical targets |
| [08 — Verification, Replay Regression, and Release Engineering](docs/architecture/08-verification-replay-and-release.md) | Decision replay, match-log corpus, property/fault tests, performance distributions, and immutable release provenance |
| [09 — Pragmatic Autonomy, Independent Liveness, and Match Operations](docs/architecture/09-pragmatic-autonomy-and-match-operations.md) | Device-level failure containment, match-day preflight, authored temporal skill scheduling, and optional time-synced external perception |

Read **00 → 06 → 07 → 08 → 09** for the target system. Read 01–05 for source-specific extraction and implementation guidance. Document 09 also defines small delivery slices so these capabilities can be adopted without building a general planner or ML platform.

## The runtime in one view

```text
timestamped IO / OI / environment / asynchronous observations
  → immutable per-cycle snapshot
  → state estimation and freshness/integrity validation
  → independent safety and capability assessment
  → OI/auto/recovery intent candidates
  → deterministic resource arbitration (leases + epochs)
  → continuous trajectory/control calculation
  → physical + collision + traction + power + safety constraints
  → one validated output request per actuator
  → complete decision/performance trace
```

The WPILib command scheduler orchestrates intent. It is not the output-safety mechanism. Vision callbacks do not mutate state concurrently, game commands do not write hardware, and an old command's cleanup cannot release a newer owner's lease.

## Three-tier reuse model

1. **Permanent foundation:** deterministic cycle execution, snapshots, arbitration/safety contracts, lifecycle, AdvantageKit setup, replay/decision tracing, swerve/pose/path integration, and vendor-neutral interfaces.
2. **Semi-permanent physical implementation:** mechanism IO/controllers, calibrated localization, drive assistance, robot configuration, and diagnostics. Retain contracts only where physically appropriate; replace geometry, IDs, gains, models, and setpoints.
3. **Volatile game layer:** resources/priorities, targets and zones, game rules, driver/operator intent, bounded behavior graphs, auto routines, and game dashboards.

**Reuse concrete code only when the contract is genuinely stable.** Otherwise reuse interfaces, decision traces, safety rules, tests, and logging conventions. Unique mechanisms deserve custom control; hypothetical future configurability does not justify another abstraction layer.

## Recommended implementation order

1. Adopt the dependency rules and preserve a green behavior/test baseline.
2. Instrument cycle stages, timestamps/freshness, decision/output provenance, latency, and physical performance before optimizing. Establish the device-level liveness baseline and a reporting-only match-day preflight.
3. Establish the explicit runtime and deterministic decision replay, then extract composition/game boundaries.
4. Introduce formal arbitration and independent safety before adding more automatic recovery or driver assistance.
5. Define fault/capability matrices and prove degraded operation through simulation and safe hardware injection.
6. Characterize drive, mechanisms, actuation latency, and estimator trust; implement continuous control and measured-state autos.
7. Run the growing match-log corpus in CI and promote changes using the performance scorecard.
8. Add authored temporal scheduling only where measured waiting exists. Add time-synced external perception as an optional observation source with bounded tracks and a driver/path fallback.
9. Stop generalizing when only hypothetical reuse remains. Spend the effort on control quality, reliability, recovery, and driver assistance.

## Most important architectural decision

**`RobotContainer` is a composition root, and the deterministic runtime—not a superstructure or subsystem `periodic()`—owns the cycle.** Intent decides what is desired; arbitration decides who may request it; safety decides what is legal; controls decide how to execute it; logs prove what happened.
