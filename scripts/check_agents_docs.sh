#!/usr/bin/env bash
# Validates the agent context kit in docs/agents/.
#
# It does not check the architecture itself. It checks that the kit stays a router:
#   * every file stays inside its token budget,
#   * every NN#anchor / #anchor citation resolves to a real heading,
#   * every markdown link target exists,
#   * the invariant block in AGENTS.md is verbatim from spec 06 §1,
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
# Backticked tokens of the form `06#anchor` or `#anchor` (bare anchors inherit the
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
