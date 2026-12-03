# Game-Layer Templates

These are intentionally incomplete `.template` skeletons. `GameOI` references a season-specific `GameCommands` class that each game must implement; see `docs/architecture/03-game-specific-guidelines.md` for its command-factory pattern and semantics.

Do not move these classes into drive, vision, framework, or generic mechanism packages. Capture `RobotEnvironmentInputs` through a real IO adapter once per loop before the coordinator uses it.
