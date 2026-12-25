# Agent context kit

A token-bounded way to give coding agents the RainMaker V2 architecture without pasting the whole spec
into every run.

```text
AGENTS.md                    always loaded   rules + router only
docs/agents/index.md         on demand       task/path/keyword -> card
docs/agents/cards/*.md       on demand       one area at a time
docs/architecture/SHORT_SPEC.md  on demand   higher-level overview
docs/architecture/LONG_SPEC.md   cited sections, read by section, never wholesale
```

The spec stays the single source of truth. The kit **routes**; it never restates a threshold, a
range, a budget, or a required API. If you find yourself wanting to explain *why* a rule exists here,
put the explanation in the spec and leave a pointer.

## Install into a robot repository

```bash
# from the spec repo
cp AGENTS.md                 "$ROBOT/AGENTS.md"          # or append to an existing one
cp -r docs/agents            "$ROBOT/docs/"
cp -r docs/architecture      "$ROBOT/docs/"              # the cited sections must be readable there
cp -r templates              "$ROBOT/"                   # optional, if you use the skeletons
mkdir -p "$ROBOT/scripts" && cp scripts/check_agents_docs.sh "$ROBOT/scripts/"
cd "$ROBOT" && ./scripts/check_agents_docs.sh
```

The cards assume `docs/architecture/LONG_SPEC.md` (with `SHORT_SPEC.md` as its higher-level
companion), `docs/agents/cards/*.md`, and optionally
`templates/...`. If your robot repo keeps code somewhere else, adjust the path table in
`docs/agents/index.md` — that table is the only place that knows about `src/main/java/...`.

For a one-off local setup, put a three-line pointer in `~/.pi/agent/AGENTS.md`:
"FRC robot work: read `AGENTS.md` in the robot repo root first, then the card named by its routing
table. Do not read `docs/architecture/` wholesale."

## Budgets (enforced by `scripts/check_agents_docs.sh`)

| File | Limit | Why |
| --- | --- | --- |
| `AGENTS.md` | 16 KB | loaded on every single run |
| `docs/agents/index.md` | 8 KB | loaded for most runs |
| each card | 12 KB | loaded per area, ideally one at a time |

Exceeding a budget is a design signal: the content belongs in a spec section or another card. The
script also fails on broken `architecture#<slug>` citations, missing markdown link targets, cards not
routed from `AGENTS.md`/`index.md`, and references to removed V1 spec files.

## Maintenance rules

1. **Adding an area:** new card in `cards/`, one row in the `AGENTS.md` routing table, one row in each
   relevant `index.md` table. Cards are named by area, not by section: `framework-runtime`, not
   `spec-8`.
2. **Adding a section to the spec:** add its anchor to the card's reading list if it is likely to be
   cited. Re-run the checker; that is what catches renames.
3. **Changing a spec heading:** run the checker. It resolves the slug, so a renamed heading shows up
   as a broken citation in the exact card that needs updating.
4. **Changing a constitution rule:** edit `architecture#3-design-constitution`; nothing here needs
   syncing because the kit only points at it.
5. **Never** commit a "summary of the spec". A summary rots silently and produces agents that quote
   the summary, not the requirement. Pointers and checklists only.
6. **Never** put a number in a card that is not also in the spec or a config record. Use
   "configured" / "cited in X" instead.

## What deliberately is *not* in the kit

- Per-season values (gains, IDs, thresholds). They belong to configuration and calibration.
- Anything device- or vendor-specific that only an IO adapter needs.
- A changelog of the architecture. Git does that.
