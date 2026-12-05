# Game layer

This layer answers what the robot wants. It does not write outputs, configure motors or read
hardware.

- `GameModel`, `GameField`, `GameRules`, `GameConfig`: pure, testable season state.
- `GameBehavior`: returns candidates; `GameCoordinator` evaluates them in `produceIntent`.
- `GameCommands`: maps a command lifecycle to one `IntentRequest` candidate.
- `GameOI`: mapping only.
- `autos/`: stable metadata and filtering.
- `skills/`: bounded timing contracts for authored temporal scheduling.

The composition root constructs these with `GameServices`. Nothing below `game` imports it.
