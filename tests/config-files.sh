#!/bin/bash
# Test that every config file in the repository parses: JSON, YAML, TOML and desktop entries. The settings in home/
# and app-settings/ are read by apps (VS Code, Ulauncher, K9s, OpenLogi, GNOME's autostart) that ignore or reset a
# file they cannot read, often without saying so. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"

# config_files <name pattern...>: print, NUL-separated, the files in the repository matching any of the patterns
config_files() {
  local names=() pattern
  for pattern in "$@"; do
    [ "${#names[@]}" -eq 0 ] || names+=(-o)
    names+=(-name "$pattern")
  done
  find "$ROOT_DIR" \( -path "$ROOT_DIR/.git" -o -path "$ROOT_DIR/.idea" \) -prune -o -type f \( "${names[@]}" \) -print0
}

# check_files <format> <command...> -- <name pattern...>: run the command on each matching file, which must succeed
check_files() {
  local format="$1" command=() file count=0
  shift
  while [ "$1" != -- ]; do
    command+=("$1")
    shift
  done
  shift
  echo "== $format"
  while IFS= read -r -d '' file; do
    "${command[@]}" "$file" > /dev/null 2>&1 \
      || fail "${file#"$ROOT_DIR"/} is not valid $format: $("${command[@]}" "$file" 2>&1)"
    count=$((count + 1))
  done < <(config_files "$@")
  [ "$count" -gt 0 ] || fail "found no $format files to check"
  ok "the $count $format files parse"
}

# Python in isolated mode (-I), so nothing in the working directory can stand in for the module it imports
check_files JSON jq empty -- '*.json'
check_files YAML python3 -I -c 'import sys, yaml; yaml.safe_load(open(sys.argv[1]))' -- '*.yml' '*.yaml'
check_files TOML python3 -I -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' -- '*.toml'
# Also checks the keys GNOME reads, such as Exec and Type, not only the syntax
check_files "desktop entry" desktop-file-validate -- '*.desktop'
