# Card — Game model, OI, behaviors, coordinator, auto routines, temporal skills

**Load when:** the season game layer is involved — rules, targeting/zones, button bindings,
coordinator/behaviors, recovery policy, auto routine composition, or skill scheduling.
**Governing spec:** [`03`](../../architecture/03-game-specific-guidelines.md), `05 §7–8`,
[`07 §3`](../../architecture/07-pragmatic-autonomy-and-match-operations.md).

## Hard rules

- The game is a **replaceable client**: no motor objects, CAN IDs, `SwerveRequest`, camera objects,
  controllers, or filesystem paths in game code. It reads mechanism/drive state through vendor-neutral
  interfaces only.
- `GameCoordinator` derives state/targets from the snapshot and converts behaviors into resource-scoped
  candidates. It does not own lease/epoch mechanics and does not write wanted-state as an unscoped
  persistent side effect.
- Behaviors are small pure components (`IntakeBehavior`, `ScoringBehavior`, `TargetSelection`,
  `RecoveryBehavior`) testable without hardware or a coordinator.
- A candidate declares: resources, payload (goal/trajectory/target — never a motor output), priority
  for this mode, renewal/expiry, preemption, release behavior, reason metadata.
- Commands adapt WPILib lifecycle to lease lifecycle: submit/renew on initialize/execute, release
  **only own token** on end/interruption; preempted commands follow their declared policy and never
  keep writing.
- Priority is published policy per mode (manual protective override > bounded recovery > primary
  action > assist > background > fallback). Recovery does not universally outrank the driver.
- OI: define behavior before buttons; one visible mapping table; simultaneous operator requests have
  a documented and tested priority/tie rule. Default commands participate in intent production like
  everything else.
- Targeting is a pure function of snapshot + config; shot/task solutions carry validity, range,
  and a fallback when out of domain. No magic numbers in call sites.
- Auto routines: bounded phases with explicit success/failure, measured-state transitions, recovery
  budgets. No `Timer`/`DriverStation`/NT reads inside state transitions — use logged environment input.
- Temporal scheduling (07 §3) schedules **existing skills**; it is not another controller and must not
  replace mechanism feedback control or completion checks.

## Spec sections, in reading order

1. `03#1-the-game-is-a-replaceable-client-not-an-output-controller`,
   `#2-small-services-and-immutable-inputs`.
2. `03#3-intent-ownership-replaces-wanted-state-writes`, `#31-coordinator-responsibilities`,
   `#34-default-and-manual-behavior`.
3. `03#4-pure-game-model-and-targeting`, `#5-command-composition-contract` (and its anti-patterns).
4. `03#6-operator-interface`, `#63-wiring-and-lifecycle`, `#64-oi-verification`.
5. `03#7-autonomous-behavior-graphs`; `05#7-targeting-and-shottask-solutions`,
   `05#8-autonomous-behavior-architecture`.
6. `07#3-temporal-whole-robot-scheduling` only if scheduling is actually being changed.

## Template entry points

`templates/game/` — `GameModel`, `GameRules`, `GameField`, `GameConfig`, `GameServices`,
`GameCoordinator`, `GameBehavior`, `GameCommands`, `GameOI`; `templates/game/behaviors/`;
`templates/game/autos/`; `templates/game/skills/SkillContract.java.template`;
`templates/framework/intent/IntentCollector.java.template`.

## Checklist

- [ ] New game logic is pure and unit-testable; inputs are the snapshot + game config.
- [ ] Each new behavior declares its resources and priority in the visible policy table.
- [ ] No `DriverStation`/`Timer`/`SmartDashboard`/NT read added to decision code.
- [ ] New button/trigger has: conflict review, interruption behavior, and an operator-visible state.
- [ ] Target solution reports validity/range and a degraded fallback.
- [ ] Auto routine lists phases, budgets, and recovery; assets exist and are validated.
- [ ] Nothing below `game` gained an import of `game`.

## Tests to add or update

Behavior → candidate mapping under each mode; driver vs. auto vs. recovery conflicts (all
permutations); button double-press/interrupt/disable; targeting validity at domain edges; auto phase
success/failure/timeout/recovery; coordinator contains no direct hardware access (boundary script).
