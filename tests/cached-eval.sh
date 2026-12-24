#!/bin/bash
# Test cached_eval in home/bash/.bashrc.d/00-cache.sh, which every new shell loads its completions and PATH through: it
# runs the program once, then loads the cache, until the program changes, also to one with an older modification time,
# as an upgraded package has. In bash and in sh, which .profile can run in, with a made-up program and a cache in the
# test folder. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/bin"
export CALLS="$TEST_DIR/calls"

# program <version> <modification time>: install a program that prints shell code setting VERSION
program() {
  # The $CALLS is for the program
  # shellcheck disable=SC2016
  printf '#!/bin/sh\necho called >> "$CALLS"\necho VERSION=%s\n' "$1" > "$TEST_DIR/bin/program"
  chmod +x "$TEST_DIR/bin/program"
  touch -d "$2" "$TEST_DIR/bin/program"
}
# loaded <shell>: print the VERSION a new shell gets
loaded() {
  # shellcheck disable=SC2016 # for the shell it starts
  XDG_CACHE_HOME="$TEST_DIR/cache-$1" PATH="$TEST_DIR/bin:$PATH" "$1" -c \
    '. "$1"; cached_eval program program program; echo "$VERSION"' "$1" "$ROOT_DIR/home/bash/.bashrc.d/00-cache.sh"
}

for shell in bash sh; do
  echo "== $shell"
  : > "$CALLS"
  program 1 2020-03-01
  { [ "$(loaded "$shell")" = 1 ] && [ "$(loaded "$shell")" = 1 ]; } || fail "what the program prints was not loaded"
  [ "$(wc -l < "$CALLS")" -eq 1 ] || fail "the program ran $(wc -l < "$CALLS") times for two shells, not once"
  ok "the program runs once, and later shells load the cache"
  program 2 2020-04-01
  [ "$(loaded "$shell")" = 2 ] || fail "the cache was not rebuilt for a newer program"
  # Newer than the version before it, or older when it is a downgrade, but in both cases older than the cache file
  program 3 2020-02-01
  [ "$(loaded "$shell")" = 3 ] || fail "the cache was not rebuilt for a program with an older modification time"
  ok "the cache is rebuilt when the program changes, whatever its modification time"
done
