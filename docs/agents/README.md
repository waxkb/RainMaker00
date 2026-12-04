# Agent context kit

A three-layer, token-bounded way to give coding agents the RainMaker architecture without pasting
~80k tokens of specification into every run.

```text
AGENTS.md                    always loaded   ~2k tokens   rules + router only
docs/agents/index.md         on demand       ~1k tokens   task/path/keyword -> card
docs/agents/cards/*.md       on demand       ~0.7-1.5k each, per area
docs/architecture/*.md       cited sections  read by section, never wholesale
```

The specs stay the single source of truth. The kit **routes**; it never restates a threshold, a
range, a budget, or a required API. If you find yourself wanting to explain *why* a rule exists
here, put the explanation in the spec and leave a pointer.

## Install into a robot repository

The layout is identical in both repositories, so installation is a copy — no path rewriting:

```bash
# from the spec repo
cp AGENTS.md                 "$ROBOT/AGENTS.md"          # or append to an existing one
cp -r docs/agents            "$ROBOT/docs/"
cp -r docs/architecture      "$ROBOT/docs/"              # the cited sections must be readable there
cp -r templates              "$ROBOT/"                   # optional, if you use the skeletons
mkdir -p "$ROBOT/scripts" && cp scripts/check_agents_docs.sh "$ROBOT/scripts/"
cd "$ROBOT" && ./scripts/check_agents_docs.sh
```

Then verify the cited paths exist. The cards assume:

- `docs/architecture/NN-*.md` — the specs (numbers 00–09),
- `docs/agents/cards/*.md` — this kit,
- `templates/...` — the skeletons, if you copied them.

If your robot repo keeps code somewhere else, adjust the *path table* in `docs/agents/index.md` — that
table is the only place that knows about `src/main/java/...`.

For a one-off local setup instead, put a three-line pointer in `~/.pi/agent/AGENTS.md`:
"FRC robot work: read `AGENTS.md` in the robot repo root first, then the card named by its routing
table. Do not read `docs/architecture/` wholesale."

## Budgets (enforced by `scripts/check_agents_docs.sh`)

| File | Limit | Why |
| --- | --- | --- |
| `AGENTS.md` | 16 KB (~2.5k tokens) | loaded on every single run |
| `docs/agents/index.md` | 8 KB | loaded for most runs |
| each card | 12 KB | loaded per area, ideally one at a time |

Exceeding a budget is a design signal: the content belongs in a spec section or another card. The
script also fails on broken `NN#anchor` citations and on the invariant block in `AGENTS.md` drifting
from `06 §1`.

## Maintenance rules

1. **Adding an area:** new card in `cards/`, one row in the `AGENTS.md` routing table, one row in each
   relevant `index.md` table. Cards are named by area, not by document: `mechanisms`, not
   `spec-02-4`.
2. **Adding a section to a spec:** add its anchor to the card's reading list if it is likely to be
   cited. Re-run the checker; that is what catches renames.
3. **Changing a spec heading:** run the checker. It resolves the slug, so a renamed heading shows up
   as a broken citation in the exact card that needs updating.
4. **Changing the nine invariants:** update `06 §1` first, then regenerate the block in `AGENTS.md`
   (copy verbatim between the `invariants:sync` markers). Never paraphrase it — the checker diffs it
   against the spec. To regenerate from the spec repo root:

   ```bash
   spec=docs/architecture/06-deterministic-runtime-arbitration-and-safety.md
   body=$(awk '/^### Non-negotiable invariants/{f=1;next} f&&/^#{1,2} /{exit} f' "$spec" | sed '/^$/d')
   python3 - "$body" <<'PY'
   import sys, re, pathlib
   p = pathlib.Path('AGENTS.md'); s = p.read_text()
   s = re.sub(r'(<!-- invariants:sync[^>]*-->\n).*?(\n<!-- /invariants:sync -->)',
              lambda m: m.group(1) + sys.argv[1] + m.group(2), s, flags=re.S)
   p.write_text(s)
   PY
   ./scripts/check_agents_docs.sh
   ```
5. **Never** commit a "summary of the spec". A summary rots silently and produces agents that quote
   the summary instead of the requirement. Pointers and checklists only.
6. **Never** put a number in a card that is not also in the spec or a config record. Use
   "configured" / "cited in X" instead.

## What deliberately is *not* in the kit

- Per-season values (gains, IDs, thresholds). They belong to configuration and calibration.
- The refactor/extraction plan (`docs/refactor/`). Historical; it will be deleted before it is
  useful guidance.
- Anything device- or vendor-specific that only an IO adapter needs.
- A changelog of the architecture. Git does that.
