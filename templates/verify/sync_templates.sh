#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
target="${1:-}"
force="${2:-}"
if [[ -z "$target" ]]; then
  echo "usage: $0 <target-src-main-java> [--force]" >&2
  exit 2
fi
mkdir -p "$target"
while IFS= read -r -d '' template; do
  relative="${template#"$root"/}"
  destination="$target/${relative%.template}"
  mkdir -p "$(dirname "$destination")"
  if [[ -e "$destination" && "$force" != "--force" ]]; then
    echo "skip existing: $destination"
    continue
  fi
  cp "$template" "$destination"
  echo "wrote $destination"
done < <(find "$root" -name '*.java.template' -not -path "$root/_archive/*" -print0)
