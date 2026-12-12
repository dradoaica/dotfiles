#!/bin/bash
# Test which nvm release `make update` moves to (on_update in scripts/components/node.sh): the newest tag that is at
# least RELEASE_MIN_AGE_DAYS old, and never an older one than it has. nvm is a Git checkout; here it is a clone of a
# made-up nvm repository in the test folder, whose nvm.sh records the nvm commands it is given instead of installing
# Node. Nothing is downloaded, and the nvm and Node of the machine it runs on are not touched. Needs git; CI runs it, and
# so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
COMPONENT="$ROOT_DIR/scripts/components/node.sh"
UPSTREAM="$TEST_DIR/nvm-upstream"
export HOME="$TEST_DIR/home" CALLS="$TEST_DIR/calls"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test
export GIT_COMMITTER_EMAIL=test@example.invalid GIT_CONFIG_NOSYSTEM=1
unset RELEASE_MIN_AGE_DAYS NVM_DIR
NVM_DIR="$HOME/.nvm"
mkdir -p "$HOME"

# release <tag> <published this many days ago>: commit a new nvm.sh upstream, and tag it on that day
release() {
  local date
  date="$(date -u -d "-$2 days" +%Y-%m-%dT%H:%M:%SZ)"
  cat > "$UPSTREAM/nvm.sh" << EOF
# nvm $1, made up: record each nvm command, and answer that Node is up to date
nvm() { echo "nvm \$*" >> "\$CALLS"; case "\$1" in version | version-remote) echo v24.1.0 ;; esac; }
EOF
  git -C "$UPSTREAM" add nvm.sh
  GIT_AUTHOR_DATE="$date" GIT_COMMITTER_DATE="$date" git -C "$UPSTREAM" commit -q -m "$1"
  GIT_COMMITTER_DATE="$date" git -C "$UPSTREAM" tag -a -m "$1" "$1"
}
# update: run the component's update, keeping its output and exit status
update() {
  : > "$CALLS"
  status=0
  output="$(bash "$COMPONENT" update 2>&1)" || status=$?
}
at() { git -C "$NVM_DIR" describe --tags --exact-match 2> /dev/null; }

git init -q -b master "$UPSTREAM"
release v0.1.0 40
git clone -q "$UPSTREAM" "$NVM_DIR"
git -C "$NVM_DIR" -c advice.detachedHead=false checkout -q v0.1.0
mkdir -p "$NVM_DIR/versions/node/v24.1.0"
release v0.2.0 10
release v0.3.0 3

echo "== The release it moves to"
update
{ [ "$status" -eq 0 ] && [ "$(at)" = v0.2.0 ]; } || fail "nvm is at $(at), not v0.2.0: $output"
ok "the newest release at least 7 days old, not the newer one"
grep -qx "nvm alias default 24" "$CALLS" || fail "Node 24 was not kept as the default: $(cat "$CALLS")"
ok "Node 24 stays the default"

RELEASE_MIN_AGE_DAYS=0 update
[ "$(at)" = v0.3.0 ] || fail "RELEASE_MIN_AGE_DAYS=0 left nvm at $(at): $output"
ok "RELEASE_MIN_AGE_DAYS=0 moves to the newest release"

update
{ [ "$status" -eq 0 ] && [ "$(at)" = v0.3.0 ]; } || fail "nvm was moved back to $(at): $output"
ok "a newer nvm than the one that is old enough is never moved back"
