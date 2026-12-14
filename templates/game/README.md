# Game layer

This layer answers what the robot wants. It does not write outputs, configure motors or read
hardware.

- `GameModel`, `GameField`, `GameRules`, `GameConfig`: pure, testable season state.
- `GameBehavior`: returns candidates; `GameCoordinator` evaluates them in `decide`.
- `GameCommands`: maps a command lifecycle to one `IntentRequest` candidate.
- `GameOI`: mapping only.
- `autos/`: stable metadata and filtering.

Dead time between behaviors is removed with lead-time constants inside command composition
(`deadlineFor`, `alongWith`), not with a scheduler. The composition root constructs these with
`GameServices`. Nothing below `game` imports it.
