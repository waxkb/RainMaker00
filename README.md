# RainMaker Robot Architecture

This repository defines a deterministic, measurable, fault-tolerant FRC control system and provides
a template set for implementing it. It is an engineering guide and template set, not yet a runnable
robot project.

The target is not “a generic framework for every robot.” It is a small, sharp runtime plus
season-specific controls that can:

- Make every decision from one timestamped, freshness-checked snapshot.
- Arbitrate driver, auto, assistance, and recovery intents with explicit leases, priorities, and preemption.
- Constrain every output through independent physical, electrical, collision, and feedback-validity safety.
- Degrade capability deliberately instead of treating health as telemetry only.
- Replay match decisions automatically and release against measured latency, accuracy, timing, and reliability gates.

The reusable specification is self-contained. Source-specific extraction notes and refactor plans
are isolated in [`docs/refactor/`](docs/refactor/README.md) and are not dependencies of the target
architecture.

## Architecture documents

| Document | Purpose |
| --- | --- |
| [00 — Architecture Tier Map and Dependency Rules](docs/architecture/00-codebase-tier-map.md) | North star, tier definitions, dependency rules, configuration ownership, and reuse acceptance |
| [01 — Core Framework Spec](docs/architecture/01-core-framework-spec.md) | Hardware IO, simulation, swerve/odometry, BLine path following, deterministic shell, and logging |
| [02 — Mechanism and Vision Blueprints](docs/architecture/02-subsystem-and-vision-blueprints.md) | Physical contracts, mechanism-specific safety, estimation integrity, and hardware/sim parity |
| [03 — Game Intent, OI, Commands, and Autos](docs/architecture/03-game-specific-guidelines.md) | Replaceable game policies, resource intents, command lifecycle, and bounded autonomous behavior |
| [06 — Deterministic Runtime, Arbitration, and Safety](docs/architecture/06-deterministic-runtime-arbitration-and-safety.md) | **Canonical cycle contract**, snapshots/freshness, intent leases/epochs, independent safety, faults, and degraded operation |
| [07 — Performance, Controls, Estimation, and Autonomy](docs/architecture/07-performance-controls-and-autonomy.md) | Latency compensation, constrained drive/mechanism control, calibrated estimation, continuous targeting, auto budgets, and numerical targets |
| [08 — Verification, Replay Regression, and Release Engineering](docs/architecture/08-verification-replay-and-release.md) | Decision replay, match-log corpus, property/fault tests, performance distributions, and immutable release provenance |
| [09 — Pragmatic Autonomy, Independent Liveness, and Match Operations](docs/architecture/09-pragmatic-autonomy-and-match-operations.md) | Device-level failure containment, match-day preflight, authored temporal skill scheduling, and optional time-synced external perception |
| [Refactor and extraction notes](docs/refactor/README.md) | Source-specific asset classification, component sheets, and the isolated extraction roadmap |

Read **00 → 06 → 07 → 08 → 09** for the target system. Read 01–03 for framework, mechanism, and
game implementation guidance. The templates are in [`templates/`](templates/README.md).

## Working with agents

[`AGENTS.md`](AGENTS.md) is the always-loaded router: the nine runtime invariants, the tier rules,
and a task → card table. Per-area cards live in [`docs/agents/`](docs/agents/README.md) and cite spec
sections by anchor, so an agent reads one card and a few sections instead of the whole spec set. The
layout is installable into a robot repository unchanged. `./scripts/check_agents_docs.sh` enforces
file budgets, anchor resolution, and invariant drift against `06 §1`.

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

The WPILib command scheduler orchestrates intent. It is not the output-safety mechanism. Vision
callbacks do not mutate state concurrently, game commands do not write hardware, and an old
command's cleanup cannot release a newer owner's lease.

## Three-tier reuse model

1. **Permanent foundation:** deterministic cycle execution, snapshots, arbitration/safety contracts, lifecycle, AdvantageKit setup, replay/decision tracing, swerve/pose/path integration, and vendor-neutral interfaces.
2. **Semi-permanent physical implementation:** mechanism IO/controllers, calibrated localization, drive assistance, robot configuration, and diagnostics. Retain contracts only where physically appropriate; replace geometry, IDs, gains, models, and setpoints.
3. **Volatile game layer:** resources/priorities, targets and zones, game rules, driver/operator intent, bounded behavior graphs, auto routines, and game dashboards.

**Reuse concrete code only when the contract is genuinely stable.** Otherwise reuse interfaces,
decision traces, safety rules, tests, and logging conventions. Unique mechanisms deserve custom
control; hypothetical future configurability does not justify another abstraction layer.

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
