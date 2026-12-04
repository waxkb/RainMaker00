# Agent context index

Machine-friendly routing for the RainMaker architecture. `AGENTS.md` is the always-loaded router;
this file and `cards/` are loaded on demand. **Nothing here is normative** — every requirement lives
in `docs/architecture/`, and the card only tells you which section to read.

## Entry point 1 — you know what you are doing

| Task | Card | Start with |
| --- | --- | --- |
| Cycle order, snapshot, freshness, observation queues | `runtime-arbitration` | `06#3-the-per-cycle-data-contract` |
| `IntentRequest`, leases, epochs, preemption, fallback | `runtime-arbitration` | `06#5-intent-arbitration` |
| Interlocks, limits, `SafeResponse`, disable behavior | `safety-faults-liveness` | `06#62-mechanism-specific-safe-responses` |
| Fault policy, capability degradation, power budget | `safety-faults-liveness` | `06#7-fault-and-capability-management` |
| Watchdogs, liveness, preflight `GREEN/YELLOW/RED` | `safety-faults-liveness` | `09#2-independent-liveness-and-match-day-preflight` |
| New motor/sensor mechanism, IO adapter, sim, readiness | `mechanisms` | `02#1-standard-mechanism-anatomy` |
| Vendor adapter (Phoenix/REV) | `mechanisms` | `01#33-phoenix-6-adapter-pattern`, `01#34-revlib-adapter-pattern` |
| Camera source, filtering, trust, pose fusion | `vision-estimation` | `02#84-filtering-policy`, `07#6-localization-and-estimator-integrity` |
| Swerve config, odometry, drive commands/assists | `drive-paths-autos` | `01#4-swerve-odometry-and-pose-fusion-pipeline` |
| BLine paths, auto selection, path deploy assets | `drive-paths-autos` | `01#5-bline-integration-pipeline` |
| Game rules, targeting, zones | `game-oi-behaviors` | `03#4-pure-game-model-and-targeting` |
| Coordinator, behaviors, button bindings, recovery | `game-oi-behaviors` | `03#3-intent-ownership-replaces-wanted-state-writes`, `03#6-operator-interface` |
| Config record, identity, tuning gate, release hash | `config-release` | `00#4-configuration-ownership-matrix` |
| Tests, replay corpus, performance gates, release | `verification-replay` | `08#4-test-architecture`, `08#7-release-gates-and-provenance` |
| "Where does this constant belong?" | `config-release` | `00#4-configuration-ownership-matrix` |
| "Why did this thing move?" | `runtime-arbitration` then `safety-faults-liveness` | `06#55-the-motivating-conflict-resolved` |

## Entry point 2 — you know which files you are touching

| Path you are changing | Card |
| --- | --- |
| `src/main/java/frc/robot/framework/runtime/**`, `.../observation/**`, `.../snapshot/**`, `.../time/**` | `runtime-arbitration` |
| `.../framework/intent/**`, anything that releases/downgrades a wanted state | `runtime-arbitration` |
| `.../framework/safety/**`, `.../config/Preflight*`, power/current allocation | `safety-faults-liveness` |
| `.../framework/mechanism/**`, `.../mechanisms/**`, any `<Name>IO*` | `mechanisms` |
| `.../vision/**` | `vision-estimation` |
| `.../drive/**`, `.../autos/**`, `deploy/autos/**` | `drive-paths-autos` |
| `.../game/**`, `RobotContainer` OI wiring | `game-oi-behaviors` |
| `.../config/**`, `.../framework/config/**`, `Robot.java`, build/deploy manifests | `config-release` |
| `src/test/**`, replay corpus, CI gates | `verification-replay` |

If your change spans two rows, read both cards; they are each under ~1.5k tokens.

## Entry point 3 — you know the rule you are looking for

| Keyword | Where it lives |
| --- | --- |
| `Validity`, `STALE`, `UNKNOWN`, `NaN`, freshness | `06#41-observation-envelope`, `06#42-time-domains` |
| `OwnerToken`, epoch, stale release, `DEFAULT` | `06#52-leases-and-epochs`, `03#33-scoped-commands` |
| tie-break, insertion order, hash iteration | `06#53-deterministic-resolution-algorithm` |
| `uniformity`, `COAST`, `BRAKE`, `ACTIVE_HOLD` | `06#62-mechanism-specific-safe-responses` |
| brownout, current limit, allocation | `06#73-power-as-a-shared-constraint` |
| jam, stall, retry cap | `02#2-rollerindexer-template` (mechanism), `03#3-intent-ownership-replaces-wanted-state-writes` (policy) |
| single-tag ambiguity, std dev, innovation | `02#84-filtering-policy`, `07#62-calibrated-trust` |
| latency compensation, timestamp conversion | `06#42-time-domains`, `07#3-latency-is-part-of-the-controls-model` |
| loop time, overrun, allocation, GC | `07#2-performance-contract` |
| pinhole: placeholder calibration, unknown robot | `08#7-release-gates-and-provenance`, `09#22-preflight-is-a-capability-and-output-arming-decision` |
| tuning gate | `01#74-deterministic-replay-rules`, `01#7-logging-telemetry-and-replay-specification` |
| dependency direction, tier | `00#1-architectural-objective`, `00#3-tier-definitions` |

## The spec files

| Doc | File | Read by section? | Typical cost |
| --- | --- | --- | --- |
| 00 | `docs/architecture/00-codebase-tier-map.md` | §0–5, small | whole file is fine (~1.4k tokens) |
| 01 | `docs/architecture/01-core-framework-spec.md` | yes | §3 or §4–5 only |
| 02 | `docs/architecture/02-subsystem-and-vision-blueprints.md` | yes | one blueprint section + §8 for vision |
| 03 | `docs/architecture/03-game-specific-guidelines.md` | yes | §3 + §5 for most game work |
| 06 | `docs/architecture/06-deterministic-runtime-arbitration-and-safety.md` | yes | §3 when touching the cycle |
| 07 | `docs/architecture/07-performance-controls-and-autonomy.md` | yes | §2 for budgets, §6 for estimation |
| 08 | `docs/architecture/08-verification-replay-and-release.md` | yes | §4 for tests, §7 for release |
| 09 | `docs/architecture/09-pragmatic-autonomy-and-match-operations.md` | yes | §2 preflight, §3 scheduling |
| — | `docs/refactor/*` | avoid unless asked | historical, not normative |

Line counts, not token guesses: `wc -l docs/architecture/*.md`. Read the section, not the file.

## Resolving a citation

`06#53-deterministic-resolution-algorithm` means: file `06-*.md`, heading whose slug is
`53-deterministic-resolution-algorithm`.

```bash
f=$(ls docs/architecture/06-*.md)
rg -n '^#{1,4} ' "$f"            # find the heading line
rg -n -A 40 '^### 5\.3 ' "$f"    # read that section
```

`scripts/check_agents_docs.sh` verifies that every `NN#anchor`
in this directory still resolves and that no file has grown past its budget.
