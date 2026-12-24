#!/bin/bash
# Test that the Ubuntu release in TARGET_RELEASE (scripts/lib.sh) is the one CI and the README name, that
# require_target_release only lets the installer run on it (from a made-up /etc/os-release), and that the linked
# .bashrc and .profile are still the ones that release ships, with additions only after them, and that
# require_not_root refuses root. CI runs it in a container of TARGET_RELEASE, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
# shellcheck source=scripts/lib.sh
source "$ROOT_DIR/scripts/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

echo "== The release, named everywhere"
for workflow in "$ROOT_DIR"/.github/workflows/*.yml; do
  # Each workflow names the release once, as &release, if it runs in a container at all
  grep -q 'container:' "$workflow" || continue
  ci_release="$(sed -nE 's/^ *container: &release ubuntu:([0-9.]+)$/\1/p' "$workflow")"
  [ "$ci_release" = "$TARGET_RELEASE" ] \
    || fail "${workflow##*/} runs in ubuntu:${ci_release:-?}, but TARGET_RELEASE in scripts/lib.sh is $TARGET_RELEASE"
done
ok "every workflow runs in a container of TARGET_RELEASE"
other="$(grep -noE 'Ubuntu( Desktop)? [0-9]{2}\.[0-9]{2}' "$ROOT_DIR/README.md" | grep -vF " $TARGET_RELEASE" || true)"
[ -z "$other" ] || fail "the README names another release than TARGET_RELEASE ($TARGET_RELEASE): $other"
ok "the README names TARGET_RELEASE and no other release"

# The code name is only known on the release itself
if [ "$(. /etc/os-release && echo "$ID $VERSION_ID")" = "ubuntu $TARGET_RELEASE" ]; then
  codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"
  grep -qx "Suites: $codename" "$ROOT_DIR/system/apt/sources.list.d/docker.sources" \
    || fail "system/apt/sources.list.d/docker.sources is for another release than TARGET_RELEASE ($codename)"
  ok "the Docker repository is the one for TARGET_RELEASE"
fi

echo "== Files as Ubuntu ships them"
# starts_as_shipped <file in home/bash> <lines before Ubuntu's>: the file holds Ubuntu's copy in /etc/skel unchanged,
# after that many lines (a shellcheck directive), with only additions after it
starts_as_shipped() {
  local shipped="/etc/skel/${1##*/}" lines
  lines="$(wc -l < "$shipped")"
  tail -n "+$(($2 + 1))" "$ROOT_DIR/$1" | head -n "$lines" | cmp -s - "$shipped" \
    || fail "$1 differs from Ubuntu's $shipped; keep Ubuntu's lines as they are and add only after them:
$(tail -n "+$(($2 + 1))" "$ROOT_DIR/$1" | head -n "$lines" | diff "$shipped" - || true)"
}
# Ubuntu's own copies only match on the release they come from
if [ "$(. /etc/os-release && echo "$ID $VERSION_ID")" = "ubuntu $TARGET_RELEASE" ]; then
  starts_as_shipped home/bash/.bashrc 0
  starts_as_shipped home/bash/.profile 1
  ok ".bashrc and .profile are Ubuntu's, with additions only after them"
else
  echo "skipped: this machine does not run Ubuntu $TARGET_RELEASE"
fi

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

echo "== require_not_root"
# A stand-in for id, so this runs the same as root (in CI's container) and as a user
mkdir -p "$TEST_DIR/bin"
# shellcheck disable=SC2016 # $TEST_UID is for the stand-in to expand
printf '#!/bin/sh\necho "$TEST_UID"\n' > "$TEST_DIR/bin/id"
chmod +x "$TEST_DIR/bin/id"
TEST_UID=1000 PATH="$TEST_DIR/bin:$PATH" require_not_root || fail "a user was refused"
if output="$(TEST_UID=0 PATH="$TEST_DIR/bin:$PATH" require_not_root 2>&1)"; then
  fail "root was accepted"
fi
grep -q "not as root or with sudo" <<< "$output" || fail "the refusal does not say why: $output"
ok "a user is accepted, and root is refused, saying to run it as the user"
