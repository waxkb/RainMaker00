# Card — Configuration, identity, tuning, release bundle

**Load when:** adding a config record or field, robot identity/variants, tuning gates, hash
provenance, deploy bundle, or "where does this constant belong" is involved.
**Governing spec:** [`00 §3`](../../architecture/00-codebase-tier-map.md),
[`01 §2/§7`](../../architecture/01-core-framework-spec.md),
[`06 §7`](../../architecture/06-verification-replay-and-release.md).

## Hard rules

- Configuration ownership is fixed by `00#3-configuration-ownership-matrix`. Put the value where the
  matrix says; do not add a second constants block for the same concept.
- Everything that changes per robot or per season is constructor-injected: CAN IDs, buses, motor model,
  inversion, followers, geometry, limits, gains, camera transforms, latency, trust, field layout,
  landmarks, priorities, freshness limits, budgets, ports.
- Generated drivetrain constants, tuning values, and calibration counts as configuration even when
  they live next to permanent code.
- Validate at construction: ranges, units, non-null, non-placeholder, required assets present. Fail
  loudly; never fall back to a guessed value or an "unknown robot" default in competition.
- Record provenance so a log answers "what was on the robot?": build SHA + dirty state, robot
  identity, deployed configuration/calibration/asset identifiers, log schema version. Record it; do not
  gate on it. A mismatch is a `YELLOW` preflight note and a conversation, never a boot refusal.
- Tuning is competition-gated: disabled in competition builds, and when enabled it is logged and
  treated as a replay input. Never let a tunable quietly shadow a config value.
- `RobotContainer` is composition only: construct, validate, wire. No logic, no hardware reads.
- Configuration changes that alter a decision must be visible in the log for that cycle.

## Spec sections, in reading order

1. `00#3-configuration-ownership-matrix`, `00#2-tier-definitions`.
2. `01#2-composition-root-and-robot-variants`, `01#74-deterministic-replay-rules`.
3. `06#7-release-gates-and-provenance`, `#71-match-day-preflight`, `#72-required-gates`,
   `#73-measured-numbers-are-reported-not-gated`.
4. `07#22-preflight-is-a-capability-and-output-arming-decision` (how config failure becomes `RED`).

## Template entry points

`templates/config/` — `RuntimeConfig`, `ConfigRegistry`, `RobotIdentity`, `RobotFactory`,
`Preflight`; `templates/framework/config/` — `TuningConfig`, `LoggedTunableNumber`;
`templates/drive/DriveConfig.java.template`, `templates/vision/VisionConfig.java.template`,
`templates/framework/mechanism/MechanismConfig.java.template`, `templates/game/GameConfig.java.template`.
The per-mechanism config records in `templates/mechanisms/*/*Configs.java.template` are the pattern to
copy.

## Checklist

- [ ] New value classified (permanent / semi-permanent / volatile / configuration) and placed per the
      ownership matrix.
- [ ] Validation exists at construction, with a specific failure message.
- [ ] Hash/provenance recorded for whatever registry covers it (no boot-time refusal).
- [ ] Tuning path (if any) is gated, logged, and does not bypass limits or safety.
- [ ] Nobody below `game` reads game config; game config does not leak hardware objects.
- [ ] `RobotContainer` still only composes.
- [ ] Doc/manifest pointer updated if a template or config file was added (`templates/MANIFEST.md`).

## Tests to add or update

Config validation rejects out-of-range/placeholder/missing fields; identity mismatch produces a visible
preflight finding; tuning is disabled in the competition configuration; constructor-injected values
actually reach the device adapter (not shadowed by a static default).
