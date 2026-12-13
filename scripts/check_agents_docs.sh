#!/usr/bin/env bash
# Validates the agent context kit in docs/agents/.
#
# It does not check the architecture itself. It checks that the kit stays a router:
#   * every file stays inside its token budget,
#   * every NN#anchor / #anchor citation resolves to a real heading,
#   * every markdown link target exists,
#   * the invariant block in AGENTS.md is verbatim from spec 04 §1,
#   * restated cycle-pipeline and safe-response names match their canonical 04 definitions,
#   * every card is reachable from AGENTS.md or the index.
#
# Usage: ./scripts/check_agents_docs.sh [--quiet]
set -euo pipefail
export LC_ALL=C

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
specs="$root/docs/architecture"
agents="$root/docs/agents"
cards="$agents/cards"

AGENTS_BUDGET=16384      # bytes; always loaded
INDEX_BUDGET=8192        # bytes; loaded for most tasks
CARD_BUDGET=12288        # bytes; one area at a time

fail=0
quiet=0
[ "${1:-}" = "--quiet" ] && quiet=1

ok()   { [ "$quiet" = 1 ] || printf 'ok:   %s\n' "$*"; }
bad()  { printf 'FAIL: %s\n' "$*"; fail=1; }
need() { [ -e "$1" ] || { bad "missing file: ${1#"$root"/}"; return 1; }; }

headings() { grep -E '^#{1,6}[[:space:]]' "$1" | sed -E 's/^#+[[:space:]]+//'; }
slugs() {
  headings "$1" | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9 _-]//g; s/[[:space:]]+/-/g; s/^-+//; s/-+$//'
}
has_anchor() { slugs "$1" | grep -qxF -- "$2"; }
spec_file_for() { local f; f=$(ls "$specs/$1"-*.md 2>/dev/null | head -1); [ -n "$f" ] && printf '%s' "$f"; }

# ---------------------------------------------------------------- budgets
check_budget() {
  local file="$1" limit="$2" size
  need "$file" || return 0
  size=$(wc -c <"$file")
  if [ "$size" -gt "$limit" ]; then
    bad "${file#"$root"/} is ${size}B, over the ${limit}B budget"
  else
    ok "${file#"$root"/} (${size}B / ${limit}B)"
  fi
}

check_budget "$root/AGENTS.md" "$AGENTS_BUDGET"
check_budget "$agents/index.md" "$INDEX_BUDGET"
for card in "$cards"/*.md; do check_budget "$card" "$CARD_BUDGET"; done

# ---------------------------------------------------------------- citations
# Backticked tokens of the form `04#anchor` or `#anchor` (bare anchors inherit the
# nearest NN# seen earlier on the same line, which keeps card reading lists short).
check_citations() {
  local file="$1" report
  report=$(awk '
    function slug(s) { return s }
    {
      if ($0 ~ /^[[:space:]]*$/ || $0 ~ /^#{1,6}[[:space:]]/) last = ""
      line = $0
      while (match(line, /`[^`]+`/)) {
        tok = substr(line, RSTART + 1, RLENGTH - 2)
        line = substr(line, RSTART + RLENGTH)
        if (tok ~ /^[0-9][0-9]#[a-z0-9-]+$/) {
          nn = substr(tok, 1, 2); anchor = substr(tok, 4)
          print FNR "\t" nn "\t" anchor "\t" tok
          last = nn
        } else if (tok ~ /^#[a-z0-9-]+$/) {
          if (last == "") print FNR "\t?\t" substr(tok, 2) "\t" tok
          else print FNR "\t" last "\t" substr(tok, 2) "\t" tok
        }
      }
    }' "$file")

  [ -n "$report" ] || return 0
  local line nn anchor token spec
  while IFS=$'\t' read -r line nn anchor token; do
    if [ "$nn" = "?" ]; then
      bad "${file#"$root"/}:${line}: '${token}' has no NN# prefix on the line"
      continue
    fi
    spec=$(spec_file_for "$nn")
    if [ -z "$spec" ]; then
      bad "${file#"$root"/}:${line}: no spec file matches '${nn}-*.md' (${token})"
    elif ! has_anchor "$spec" "$anchor"; then
      bad "${file#"$root"/}:${line}: '${token}' does not resolve in $(basename "$spec")"
    fi
  done <<<"$report"
}

check_citations "$root/AGENTS.md"
check_citations "$agents/index.md"
check_citations "$agents/README.md"
for card in "$cards"/*.md; do check_citations "$card"; done

# ---------------------------------------------------------------- links
check_links() {
  local file="$1" dir target path
  dir=$(dirname "$file")
  grep -oE '\]\([^)]+\.md[^)]*\)' "$file" 2>/dev/null | sed -E 's/^\]\(//; s/\)$//' | while IFS= read -r target; do
    target="${target%%#*}"
    [ -n "$target" ] || continue
    case "$target" in http*) continue ;; esac
    path="$dir/$target"
    if [ ! -e "$path" ] && [ ! -e "$root/$target" ]; then
      printf 'FAIL: %s: link target %s does not exist\n' "${file#"$root"/}" "$target"
    fi
  done
}

link_fail=$( { check_links "$root/AGENTS.md"; check_links "$agents/index.md"; check_links "$agents/README.md"; \
  for card in "$cards"/*.md; do check_links "$card"; done; } )
if [ -n "$link_fail" ]; then printf '%s\n' "$link_fail"; fail=1; else ok "markdown link targets"; fi

# ---------------------------------------------------------------- invariant sync
check_invariants() {
  local marker spec expected actual
  marker=$(sed -n 's/.*<!-- invariants:sync[[:space:]]\([^ ]*\)[[:space:]]*-->.*/\1/p' "$root/AGENTS.md" | head -1)
  if [ -z "$marker" ]; then
    bad "AGENTS.md: no '<!-- invariants:sync <spec-path> -->' marker"
    return
  fi
  spec="$root/$marker"
  need "$spec" || return
  expected=$(awk '/^### Non-negotiable invariants/{f=1;next} f&&/^#{1,2} /{exit} f' "$spec" | sed '/^[[:space:]]*$/d')
  actual=$(awk '/<!-- invariants:sync/{f=1;next} /<!-- \/invariants:sync -->/{f=0} f' "$root/AGENTS.md" \
    | sed '/^[[:space:]]*$/d')
  if [ "$expected" = "$actual" ]; then
    ok "AGENTS.md invariants match $marker"
  else
    bad "AGENTS.md invariants have drifted from $marker"
    diff <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") \
      | sed -n '1,40p' | sed 's/^/      /' || true
  fi
}

check_invariants

# ------------------------------------------------------- duplication sync
# The cycle pipeline and safe-response names are restated in other sheets;
# keep them consistent with the canonical definitions in 04 §3 and 04 §6.2.
# A rename or reorder that drifts here fails instead of producing a confident contradiction.
spec01=$(spec_file_for 01)
spec02=$(spec_file_for 02)
spec04=$(spec_file_for 04)

fenced_block() {  # fenced_block <section-start-regex> <section-end-regex> <file>
  awk -v s="$1" -v e="$2" '
    $0 ~ s {sec=1}
    $0 ~ e {sec=0}
    sec && /^```/ {inside=!inside; next}
    sec && inside {print}
  ' "$3"
}

canonical_stages=$(fenced_block '^## 3[.]' '^## 4[.]' "$spec04" \
  | sed -nE 's/^[[:space:]]*[0-9]+\.[[:space:]]+([A-Za-z]+)[[:space:]]*$/\1/p')
if [ -z "$canonical_stages" ]; then
  bad "04 §3: no canonical cycle pipeline found to sync against"
else
  # 01 §6 restates the pipeline: must equal the canonical list exactly.
  restated01=$(fenced_block '^## 6[.]' '^## 7[.]' "$spec01" \
    | sed -nE 's/^[[:space:]]*(→[[:space:]]*)?([A-Z][A-Za-z]*)([[:space:](].*)?$/\2/p')
  c_list=$(printf '%s\n' "$canonical_stages" | awk 'NF')
  r_list=$(printf '%s\n' "$restated01" | awk 'NF')
  if [ "$r_list" = "$c_list" ]; then
    ok "01 §6 pipeline matches the canonical 04 §3 pipeline"
  else
    bad "01 §6 pipeline has drifted from the canonical 04 §3 pipeline"
    diff <(printf '%s\n' "$c_list") <(printf '%s\n' "$r_list") | sed -n '1,20p' | sed 's/^/      /' || true
  fi

  # 02's mechanism lifecycle phases must be an order-preserving subset of the
  # canonical pipeline; only the disable response may sit outside the stage list.
  restated02=$(fenced_block '^### Runtime-participating' '^### Wanted' "$spec02" \
    | sed -nE 's/^[[:space:]]*([A-Z][A-Za-z]*):[[:space:]]+.*/\1/p')
  prev=0; drift=0
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    pos=$(printf '%s\n' "$canonical_stages" | grep -nxF -- "$name" | head -1 | cut -d: -f1 || true)
    if [ -z "$pos" ]; then
      if [ "$name" != "onDisable" ]; then
        bad "02 lifecycle phase '$name' has no canonical 04 §3 definition"
        drift=1
      fi
      continue
    fi
    if [ "$pos" -lt "$prev" ]; then
      bad "02 lifecycle phase '$name' is out of canonical 04 §3 order"
      drift=1
    fi
    prev=$pos
  done <<<"$restated02"
  [ "$drift" = 0 ] && ok "02 lifecycle phases are an order-preserving subset of 04 §3"
fi

# Safe-response names must come from the canonical 04 §6.2 table; no sheet may
# invent or rename a response elsewhere.
canonical_responses=$(awk '/^## 6[.]/ {f=1} /^## 7[.]/ {f=0} f' "$spec04" \
  | sed -nE 's/^\|[[:space:]]*`([A-Z][A-Z_]*)`.*/\1/p')
if [ -z "$canonical_responses" ]; then
  bad "04 §6.2: no canonical safe-response table found to sync against"
else
  resp_fail=0
  for f in "$specs"/*.md; do
    [ "$f" = "$spec04" ] && continue
    for name in $(grep -ohE '`?[A-Z]+(_[A-Z]+)*_(TORQUE|HOLD|STOP|RETREAT|ONLY|OUTPUT)`?' "$f" | tr -d '`' | sort -u || true); do
      if ! printf '%s\n' "$canonical_responses" | grep -qxF -- "$name"; then
        bad "$(basename "$f"): safe-response name '$name' has no canonical 04 §6.2 definition"
        resp_fail=1
      fi
    done
  done
  [ "$resp_fail" = 0 ] && ok "safe-response names match 04 §6.2"
fi

# ---------------------------------------------------------------- coverage
check_coverage() {
  local card name found
  for card in "$cards"/*.md; do
    name=$(basename "$card" .md)
    found=0
    grep -qF "$name" "$root/AGENTS.md" && found=1
    grep -qF "$name" "$agents/index.md" && found=1
    if [ "$found" = 0 ]; then
      bad "card '${name}' is not routed from AGENTS.md or docs/agents/index.md"
    else
      ok "card '${name}' is routed"
    fi
  done
}

check_coverage

if [ "$fail" -ne 0 ]; then
  printf '\nAgent context kit check failed. Fix the paths, budgets, or citations above.\n' >&2
  exit 1
fi
[ "$quiet" = 1 ] || printf '\nAgent context kit is consistent.\n'
