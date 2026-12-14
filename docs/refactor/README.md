# Refactor and extraction notes

This directory isolates source-specific analysis from the reusable architecture in
[`../architecture/`](../architecture/). The material here refers to a concrete robot codebase and
its extraction/refactor plan. It is **not** part of the canonical target specification.

## Source baseline

- Source repository: `RainMaker26` (local extraction source)
- Analyzed commit: `fa710eedb31eb53b68883fe2bcc5e54ca36268c5` (`feature/questnav-testing`)
- Scope: 106 production Java files, eight test classes, build configuration, vendor dependencies,
  deploy assets, dashboard layout, and existing architecture documentation
- Source verification: `./gradlew test` passed 107 tests on the analyzed source
- Dependency baseline: WPILib 2026.2.1, AdvantageKit 26.0.2, Phoenix 6 26.1.3, REVLib 2026.0.5,
  BLine-Lib 0.8.4

The reusable target specification is in [`../architecture/`](../architecture/). Read that first.
Where this directory says **current**, **extract**, or **source**, it is describing the analyzed
implementation, not the target design.

## Recorded migration decisions

Decisions the architecture specifications delegate to this directory:

| Decision | Canonical target | Authority |
| --- | --- | --- |
| Consolidate `Subsystems/<name>/*` log keys (including `Logger.processInputs` paths in the mechanism templates) onto the mechanism namespace | `Mechanisms/<name>/*` | Spec 01 §7.2 |

## Contents

| Document | Purpose |
| --- | --- |
| [Source asset map](source-analysis.md#source-asset-map) | Current asset classification and mixed classes that need splitting |
| [Framework source notes](source-analysis.md#framework-source-notes) | Composition root, IO adapters, drive integration, path preloading, scheduler shell, logging |
| [Mechanism and vision source notes](source-analysis.md#mechanism-and-vision-source-notes) | Existing state-machine lifecycle, flywheel/pivot/vision details, LL4 and Photon gaps |
| [Game source notes](source-analysis.md#game-source-notes) | Migration guidance for game behavior and hidden writers |
| [Component spec sheets](04-component-spec-sheets.md) | File-by-file current responsibilities, extraction decisions, and acceptance gates |
| [Refactoring roadmap](05-refactoring-roadmap.md) | Coupling findings, target package layout, test additions, and migration gates |
| [Deferred and removed designs](06-deferred-designs.md) | Archive of the ceremony the target spec removed, with the evidence that would justify restoring it |
