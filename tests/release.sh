#!/bin/bash
# Test that the Ubuntu release in TARGET_RELEASE (scripts/lib.sh) is the one CI and the README name, and that
# require_target_release only lets the installer run on it. Reads a made-up /etc/os-release, so it passes on any
# release. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
# shellcheck source=scripts/lib.sh
source "$ROOT_DIR/scripts/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

echo "== The release, named everywhere"
ci_release="$(sed -nE 's/^ *container: &release ubuntu:([0-9.]+)$/\1/p' "$ROOT_DIR/.github/workflows/ci.yml")"
[ "$ci_release" = "$TARGET_RELEASE" ] \
  || fail "CI runs in ubuntu:${ci_release:-?}, but TARGET_RELEASE in scripts/lib.sh is $TARGET_RELEASE"
ok "CI runs in a container of TARGET_RELEASE"
other="$(grep -noE 'Ubuntu( Desktop)? [0-9]{2}\.[0-9]{2}' "$ROOT_DIR/README.md" | grep -vF " $TARGET_RELEASE" || true)"
[ -z "$other" ] || fail "the README names another release than TARGET_RELEASE ($TARGET_RELEASE): $other"
ok "the README names TARGET_RELEASE and no other release"

echo "== require_target_release"
# release <ID> <VERSION_ID>: write a made-up os-release and point require_target_release at it
release() {
  printf 'ID=%s\nVERSION_ID="%s"\n' "$1" "$2" > "$TEST_DIR/os-release"
  export OS_RELEASE_FILE="$TEST_DIR/os-release"
}
architecture="$(dpkg --print-architecture)"
if [ "$architecture" != "$TARGET_ARCHITECTURE" ]; then
  echo "skipped: this machine is $architecture, not $TARGET_ARCHITECTURE"
  exit 0
fi

release ubuntu "$TARGET_RELEASE"
require_target_release || fail "TARGET_RELEASE itself was refused"
ok "TARGET_RELEASE is accepted"

release ubuntu 99.04
if output="$(require_target_release 2>&1)"; then
  fail "another release was accepted"
fi
grep -qF "written for Ubuntu $TARGET_RELEASE" <<< "$output" || fail "the refusal does not name the target: $output"
release debian "$TARGET_RELEASE"
! require_target_release 2> /dev/null || fail "another distribution with the same version was accepted"
ok "another release or distribution is refused, naming the one this repository is written for"

release ubuntu 99.04
output="$(DOTFILES_ANY_RELEASE=1 require_target_release 2>&1)" || fail "DOTFILES_ANY_RELEASE=1 did not go on"
grep -q "DOTFILES_ANY_RELEASE=1" <<< "$output" || fail "going on with another release was not reported: $output"
ok "DOTFILES_ANY_RELEASE=1 goes on with another release, saying so"
