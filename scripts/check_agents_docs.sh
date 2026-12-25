#!/usr/bin/env bash
# Validates the agent context kit in docs/agents/ against the single V2 spec.
#
# It does not check the architecture itself. It checks that the kit stays a router:
#   * every file stays inside its byte budget,
#   * every `architecture#slug` citation resolves to a heading in the spec,
#   * every markdown link target exists,
#   * every card is reachable from AGENTS.md or the index,
#   * nothing still points at a removed V1 spec file.
#
# Usage: ./scripts/check_agents_docs.sh [--quiet]
set -euo pipefail
export LC_ALL=C

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
spec="$root/docs/architecture/LONG_SPEC.md"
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

if ! need "$spec"; then
  printf '\nAgent context kit check failed: the normative spec is missing.\n' >&2
  exit 1
fi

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
# Only full backticked tokens of the form `architecture#slug` are citations.
check_citations() {
  local file="$1" line token anchor
  [ -e "$file" ] || return 0
  while IFS=: read -r line token; do
    anchor=${token#architecture#}
    if ! has_anchor "$spec" "$anchor"; then
      bad "${file#"$root"/}:${line}: '${token}' does not resolve to a heading in LONG_SPEC.md"
    fi
  done < <(grep -noE '`architecture#[a-z0-9-]+`' "$file" | sed -E 's/`//g' || true)
}

check_citations "$root/AGENTS.md"
check_citations "$agents/index.md"
check_citations "$agents/README.md"
for card in "$cards"/*.md; do check_citations "$card"; done

# ---------------------------------------------------------------- links
check_links() {
  local file="$1" dir target path
  [ -e "$file" ] || return 0
  dir=$(dirname "$file")
  while IFS= read -r target; do
    target="${target%%#*}"
    [ -n "$target" ] || continue
    case "$target" in http*) continue ;; esac
    path="$dir/$target"
    if [ ! -e "$path" ] && [ ! -e "$root/$target" ]; then
      bad "${file#"$root"/}: link target ${target} does not exist"
    fi
  done < <(grep -oE '\]\([^)]+\.md[^)]*\)' "$file" 2>/dev/null | sed -E 's/^\]\(//; s/\)$//' || true)
}

check_links "$root/AGENTS.md"
check_links "$agents/index.md"
check_links "$agents/README.md"
for card in "$cards"/*.md; do check_links "$card"; done
[ "$quiet" = 1 ] || ok "markdown link targets"

# ---------------------------------------------------------------- removed V1 files
# The single spec replaced docs/architecture/00-07 and NewArchitecture.md.
check_removed() {
  local file="$1" hit
  [ -e "$file" ] || return 0
  while IFS= read -r hit; do
    bad "${file#"$root"/}:${hit%%:*}: references a removed V1 spec file: ${hit#*:}"
  done < <(grep -nE 'architecture/0[0-7]-|NewArchitecture\.md|architecture/architecture\.md|architecture/SPEC\.md' "$file" || true)
}

check_removed "$root/AGENTS.md"
check_removed "$agents/index.md"
check_removed "$agents/README.md"
for card in "$cards"/*.md; do check_removed "$card"; done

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
  printf '\nAgent context kit check failed. Fix the paths, budgets, citations or links above.\n' >&2
  exit 1
fi
[ "$quiet" = 1 ] || printf '\nAgent context kit is consistent.\n'
