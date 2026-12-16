# Game layer

This layer answers what the robot wants. It does not write outputs, configure motors or read
hardware.

- `GameModel`, `GameField`, `GameRules`, `GameConfig`: pure, testable season state.
- `GameBehavior`: returns candidates; `GameCoordinator` evaluates them in `decide`.
- `GameCommands`: maps a command lifecycle to one `IntentRequest` candidate.
- `GameOI`: mapping only.
- `autos/`: stable metadata and filtering.

Command composition uses `alongWith`, `andThen`, and a replay-clock deadline for a bounded wait —
never `withTimeout`/`deadlineFor`, which read wall time — not a scheduler. `GameCommands` takes no
`Subsystem`: the arbiter is the only owner of a resource-governed mechanism. The composition root
constructs these with `GameServices`. Nothing below `game` imports it.
