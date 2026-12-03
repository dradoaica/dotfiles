#!/bin/bash
# Test that every JSON file in the repository parses. The settings in home/ are linked into apps (VS Code, Ulauncher)
# that ignore or reset a file they cannot read, without saying so. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"

echo "== JSON"
count=0
while IFS= read -r -d '' file; do
  jq empty "$file" 2> /dev/null || fail "${file#"$ROOT_DIR"/} is not valid JSON: $(jq empty "$file" 2>&1)"
  count=$((count + 1))
done < <(find "$ROOT_DIR" \( -path "$ROOT_DIR/.git" -o -path "$ROOT_DIR/.idea" \) -prune -o -name '*.json' -print0)
[ "$count" -gt 0 ] || fail "found no JSON files to check"
ok "the $count JSON files parse"
