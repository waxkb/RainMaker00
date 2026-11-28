# RainMaker Reusable Robot Framework

This repository contains an architecture extraction of **FRC 360's RainMaker26** code. It is a reusable engineering guide and template set, not yet a runnable robot project.

## Source and verification baseline

- Source: `/home/max/RainMaker26`
- Analyzed commit: `fa710eedb31eb53b68883fe2bcc5e54ca36268c5` (`feature/questnav-testing`)
- Scope: 106 production Java files, eight test classes, build configuration, vendor dependencies, deploy assets, dashboard layout, and existing architecture documentation
- Verification: `./gradlew test` passed all **107 tests** on the analyzed source
- Template verification: all `.java.template` files compiled with the actual AdvantageKit annotation processor (with only the intentionally season-specific `GameCommands` stub supplied)
- The source repository was not modified

Existing RainMaker26 documentation was used as a guide, but the specifications here are based on the actual source. Where current behavior and the desired reusable design differ, the documents explicitly say **current**, **extract**, or **proposed**.

## Deliverables

| Document | Purpose |
| --- | --- |
| [Codebase Tier Map](docs/architecture/00-codebase-tier-map.md) | Classifies permanent, semi-permanent, and volatile assets and defines dependency rules |
| [Core Framework Spec Sheet](docs/architecture/01-core-framework-spec.md) | Hardware IO, simulation, swerve/odometry, path following, scheduler, logging, and copy manifest |
| [Subsystem and Vision Blueprints](docs/architecture/02-subsystem-and-vision-blueprints.md) | Rollers, flywheels, pivots, linear actuators, sensors, simulation, vision fusion, and telemetry templates |
| [Game-Specific Guidelines](docs/architecture/03-game-specific-guidelines.md) | Game coordinator boundaries, OI template, command rules, autonomous checklist, and new-season workflow |
| [Component Spec Sheets](docs/architecture/04-component-spec-sheets.md) | Component-by-component contracts, annual inputs, reuse decisions, and test requirements |
| [Refactoring Roadmap](docs/architecture/05-refactoring-roadmap.md) | Concrete coupling findings, prioritized extraction steps, target package layout, and acceptance gates |

## Copyable template directories

- [`templates/subsystems/`](templates/subsystems/) — generic state-machine base, roller, and pivot contracts/implementations
- [`templates/vision/`](templates/vision/) — source-neutral observations, filtering/trust service, lifecycle, and pose-estimator sink
- [`templates/game/`](templates/game/) — replaceable game coordinator, OI, logged environment, and auto metadata examples

## Three-tier model

1. **Permanent foundation:** robot lifecycle, AdvantageKit setup, command instrumentation, generic state-machine lifecycle, swerve/pose/path-following integration, and vendor-neutral contracts. “Zero change” applies to structure and API, not library versions or robot calibration.
2. **Semi-permanent shape:** mechanism IO implementations and control wrappers, multi-camera localization, drivetrain driver-assist features, robot configuration records, and standard dashboard diagnostics. Retain the shape; replace dimensions, IDs, gains, setpoints, and device models.
3. **Volatile game layer:** `SuperStructure` policy, game-piece state machines, field landmarks and zones, match-phase rules, shot maps, driver/operator bindings, command sequences, auto routines, and game-specific dashboard widgets.

## Recommended first use

1. Read the [tier map](docs/architecture/00-codebase-tier-map.md) and adopt its dependency rules before copying classes.
2. Create the new season's WPILib project and update vendor dependencies deliberately; do not blindly carry forward 2026 versions.
3. Port the permanent shell using the [copy manifest](docs/architecture/01-core-framework-spec.md#10-copy-manifest-for-a-new-season).
4. Define one validated `RobotConfig`/drivetrain configuration per physical robot and run the swerve, pose, replay, and simulation smoke tests.
5. Instantiate only the mechanism templates needed by the new robot, always including real/sim/no-op implementations as appropriate.
6. Implement the new game in a separate `game` package against mechanism and drivetrain APIs. Do not add game imports to framework, drive, vision, or generic mechanism packages.
7. Use the [refactoring acceptance gates](docs/architecture/05-refactoring-roadmap.md#7-migration-sequence-and-acceptance-gates) to verify that deleting the game package leaves a buildable drive/vision/framework project.

## Most important architectural decision

**`RobotContainer` should be a composition root, not the game.** It selects robot-specific IO implementations, constructs framework services, constructs the game coordinator, and delegates OI/auto registration. Game rules must not migrate into `Robot`, `Constants`, `CommandSwerveDrivetrain`, generic mechanisms, or vision.
