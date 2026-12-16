# Agent context index

Machine-friendly routing for the RainMaker architecture. `AGENTS.md` is the always-loaded router;
this file and `cards/` are loaded on demand. **Nothing here is normative** — every requirement lives
in `docs/architecture/`, and the card only tells you which section to read.

## Entry point 1 — you know what you are doing

| Task | Card | Start with |
| --- | --- | --- |
| Cycle order, frozen inputs, freshness, observation queues | `runtime-safety` | `04#3-the-per-cycle-data-contract` |
| `IntentRequest`, ownership, conflict, fallback | `runtime-safety` | `04#5-intent-arbitration` |
| Interlocks, limits, `SafeResponse`, disable behavior | `runtime-safety` | `04#62-mechanism-specific-safe-responses` |
| Fault policy, capability degradation, brownout behavior | `runtime-safety` | `04#7-fault-and-capability-management` |
| Watchdogs, liveness, preflight `GREEN/YELLOW/RED` | `runtime-safety` | `07#2-independent-liveness-and-match-day-preflight` |
| New motor/sensor mechanism, IO adapter, sim, readiness | `mechanisms-vision` | `02#1-standard-mechanism-anatomy` |
| Vendor adapter (Phoenix/REV) | `mechanisms-vision` | `01#33-phoenix-6-adapter-pattern`, `01#34-revlib-adapter-pattern` |
| Camera source, filtering, distance trust, pose fusion | `mechanisms-vision` | `02#84-filtering-policy`, `05#6-localization-and-estimator-integrity` |
| Swerve config, odometry, drive commands/assists | `drive-autos` | `01#4-swerve-odometry-and-pose-fusion-pipeline` |
| BLine paths, auto selection, path deploy assets | `drive-autos` | `01#5-bline-integration-pipeline` |
| Game rules, targeting, zones | `game-oi` | `03#4-pure-game-model-and-targeting` |
| Coordinator, behaviors, button bindings, recovery | `game-oi` | `03#3-intent-ownership-replaces-wanted-state-writes`, `03#6-operator-interface` |
| Config record, identity, tuning gate, release hash | `config-release` | `00#3-configuration-ownership-matrix` |
| Tests, replay, release gates | `config-release` | `06#4-test-architecture`, `06#7-release-gates-and-provenance` |
| "Where does this constant belong?" | `config-release` | `00#3-configuration-ownership-matrix` |
| "Why did this thing move?" | `runtime-safety` | `04#52-ownership-and-releases` |

## Entry point 2 — you know which files you are touching

| Path you are changing | Card |
| --- | --- |
| `src/main/java/frc/robot/framework/runtime/**`, `.../observation/**`, `.../snapshot/**`, `.../time/**` | `runtime-safety` |
| `.../framework/intent/**`, anything that releases/downgrades a wanted state | `runtime-safety` |
| `.../framework/safety/**`, `.../config/Preflight*`, brownout/shed policy | `runtime-safety` |
| `.../framework/mechanism/**`, `.../mechanisms/**`, any `<Name>IO*` | `mechanisms-vision` |
| `.../vision/**` | `mechanisms-vision` |
| `.../drive/**`, `.../autos/**`, `deploy/autos/**` | `drive-autos` |
| `.../game/**`, `RobotContainer` OI wiring | `game-oi` |
| `.../config/**`, `.../framework/config/**`, `Robot.java`, build/deploy manifests | `config-release` |
| `src/test/**`, replay corpus, CI gates | `config-release` |

If your change spans two rows, read both cards; they are each under ~1k tokens.

## Entry point 3 — you know the rule you are looking for

| Keyword | Where it lives |
| --- | --- |
| `Validity`, `STALE`, `UNKNOWN`, `NaN`, freshness | `04#41-observation-envelope`, `04#42-time-domains` |
| incumbency tie-break, commit gate, stale-write rejection | `04#53-conflicts-displacement-and-fallback`, `04#3-the-per-cycle-data-contract` |
| replay-clock deadline, `withTimeout` in decision code | `06#21-boundary` |
| what is enforceable first, deferred-with-trigger | `06#12-compliance-in-stages`, `06#11-what-is-deliberately-not-required` |
| stale write, displaced owner, cleanup that writes state | `04#52-ownership-and-releases`, `03#33-scoped-commands` |
| two commands want one resource, `CONFLICT` | `04#53-conflicts-displacement-and-fallback` |
| `COAST`, `BRAKE`, `ACTIVE_HOLD`, `NO_OUTPUT` | `04#62-mechanism-specific-safe-responses` |
| brownout, current limit, shed order | `04#73-power-as-a-shared-constraint` |
| jam, stall, retry cap | `02#2-rollerindexer-template` (mechanism), `03#3-intent-ownership-replaces-wanted-state-writes` (policy) |
| single-tag ambiguity, std dev, distance trust | `02#84-filtering-policy`, `05#62-calibrated-trust` |
| latency compensation, timestamp conversion | `04#42-time-domains`, `05#3-latency-is-part-of-the-controls-model` |
| loop time, overrun, GC, allocation (measured, not gated) | `05#2-performance-contract` |
| pinhole: placeholder calibration, unknown robot | `06#7-release-gates-and-provenance`, `07#22-preflight-is-a-capability-and-output-arming-decision` |
| tuning gate | `01#74-deterministic-replay-rules`, `01#7-logging-telemetry-and-replay-specification` |
| dependency direction, tier | `00#1-architectural-objective`, `00#2-tier-definitions` |
| a rule that may have gone stale, an unmeasured budget | `00#5-expiry-and-retirement-rule` |
| an evidence requirement that looks too expensive to run | `06#11-what-is-deliberately-not-required` |

## The spec files

| Doc | File | Read by section? | Typical cost |
| --- | --- | --- | --- |
| 00 | `docs/architecture/00-codebase-tier-map.md` | §0–5, small | whole file is fine (~1.4k tokens) |
| 01 | `docs/architecture/01-core-framework-spec.md` | yes | §3 or §4–5 only |
| 02 | `docs/architecture/02-subsystem-and-vision-blueprints.md` | yes | one blueprint section + §8 for vision |
| 03 | `docs/architecture/03-game-specific-guidelines.md` | yes | §3 + §5 for most game work |
| 04 | `docs/architecture/04-deterministic-runtime-arbitration-and-safety.md` | yes | §3 when touching the cycle |
| 05 | `docs/architecture/05-performance-controls-and-autonomy.md` | yes | §2 for loop numbers, §6 for estimation |
| 06 | `docs/architecture/06-verification-replay-and-release.md` | yes | §4 for tests, §7 for release |
| 07 | `docs/architecture/07-pragmatic-autonomy-and-match-operations.md` | yes | §2 preflight, §3 optional perception |

Line counts, not token guesses: `wc -l docs/architecture/*.md`. Read the section, not the file.

## Resolving a citation

`04#53-conflicts-displacement-and-fallback` means: file `04-*.md`, heading whose slug is
`53-conflicts-displacement-and-fallback`.

```bash
f=$(ls docs/architecture/04-*.md)
rg -n '^#{1,4} ' "$f"            # find the heading line
rg -n -A 40 '^### 5\.3 ' "$f"    # read that section
```

`scripts/check_agents_docs.sh` verifies that every `NN#anchor`
in this directory still resolves and that no file has grown past its budget.
