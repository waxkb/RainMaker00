# Card — Game intent, OI, behaviors

**Load when:** game model/rules, target and zone policy, the coordinator, behaviors, command
composition, button bindings, driver feedback, or recovery policy.
**Governing spec:** [`03`](../../architecture/03-game-specific-guidelines.md) whole;
[`05 §7–8`](../../architecture/05-performance-controls-and-autonomy.md) for targeting and autonomy
mechanics.

## Read in this order

1. `03#1-the-game-is-a-replaceable-client-not-an-output-controller`,
   `03#2-small-services-and-immutable-inputs`.
2. `03#3-intent-ownership-replaces-wanted-state-writes`.
3. `03#4-pure-game-model-and-targeting`, `05#7-targeting-and-shottask-solutions`.
4. `03#5-command-composition-contract`, `03#6-operator-interface`.
5. `03#73-auto-setup-and-release-checklist`, `03#8-volatile-layer-definition-of-done`.

## Rules that bite

- Game code reads the frozen snapshot, `SafetyState` and `RobotEnvironmentInputs`; no hardware, no NT,
  no clock.
- A behavior returns a candidate (resources, payload, priority, reason) — never a wanted-state side
  effect.
- Scoped commands submit while running and stop submitting when they end; persistent modes have an
  explicit mode manager. No `requires()` on a `Resource`-governed mechanism; a stop/eject control is a
  manual-override candidate.
- A timeout that can change a committed output is written against the replay clock, not `withTimeout`.
- Unknown alliance/game data is an explicit state with tested behavior.
- Physical events (acquire, launch, ready) come from measured/timestamped detectors, never inferred
  from motor hardware in an auto.
- Define the priority table and simultaneous-button rule once; test the contending pairs,
  interruption/disable paths and auto↔teleop boundaries.
- Driver feedback names the denial/degraded reason.

## Templates and tests

`templates/game/`, `templates/mechanisms/` for mechanism-facing contracts, `templates/tests/`.

## Checklist

- [ ] New behavior is a small pure policy testable with fake snapshots.
- [ ] Resources, priority and fallback declared in the season table.
- [ ] Any binding or auto path that can change a committed output has a sim test and one hardware pass
      (`03#64-oi-verification`).
