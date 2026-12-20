#!/bin/bash
# Test which nvm release `make update` moves to (on_update in scripts/components/node.sh): the newest tag that is at
# least RELEASE_MIN_AGE_DAYS old, and never an older one than it has. nvm is a Git checkout; here it is a clone of a
# made-up nvm repository in the test folder, whose nvm.sh records the nvm commands it is given instead of installing
# Node. Then test which commit a fresh install takes nvm from (on_install), with a stand-in for curl serving made-up
# answers from the GitHub API. Nothing is downloaded, and the nvm and Node of the machine it runs on are not touched.
# Needs git; CI runs it, and so does `make test`.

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

echo "== The commit it installs from"
# A stand-in for curl, serving the GitHub API's answers from STATE and an installer that records how it was run
export STATE="$TEST_DIR/state"
mkdir -p "$TEST_DIR/bin" "$STATE"
cat > "$TEST_DIR/bin/curl" << 'STAND_IN'
#!/bin/sh
for url; do :; done
case "$url" in
  https://api.github.com/repos/nvm-sh/nvm/releases*) cat "$STATE/releases.json" ;;
  https://api.github.com/repos/nvm-sh/nvm/commits/*) cat "$STATE/commit.json" ;;
  https://raw.githubusercontent.com/nvm-sh/nvm/*/install.sh)
    commit="${url#https://raw.githubusercontent.com/nvm-sh/nvm/}"
    printf 'echo "installer from %s, NVM_INSTALL_VERSION=$NVM_INSTALL_VERSION PROFILE=$PROFILE" >> "$CALLS"\n' \
      "${commit%/install.sh}"
    ;;
  *) exit 22 ;;
esac
STAND_IN
chmod +x "$TEST_DIR/bin/curl"
# published <tag> <released this many days ago> <its commit, made this many days ago>
published() {
  jq -n --arg tag "$1" --arg date "$(date -u -d "-$2 days" +%Y-%m-%dT%H:%M:%SZ)" \
    '[{tag_name: $tag, draft: false, prerelease: false, published_at: $date}]' > "$STATE/releases.json"
  jq -n --arg date "$(date -u -d "-$3 days" +%Y-%m-%dT%H:%M:%SZ)" \
    '{sha: "0123456789abcdef0123456789abcdef01234567", commit: {committer: {date: $date}}}' > "$STATE/commit.json"
}
install() {
  : > "$CALLS"
  status=0
  output="$(PATH="$TEST_DIR/bin:$PATH" bash "$COMPONENT" install 2>&1)" || status=$?
}

published v0.4.0 10 12
install
sha=0123456789abcdef0123456789abcdef01234567
{ [ "$status" -eq 0 ] && grep -qx "installer from $sha, NVM_INSTALL_VERSION=$sha PROFILE=/dev/null" "$CALLS"; } \
  || fail "the installer did not come from, and check out, the release's commit: $output $(cat "$CALLS")"
ok "the installer, and the nvm it checks out, come from the commit the release's tag points to"

published v0.4.0 10 2
install
{ [ "$status" -ne 0 ] && ! grep -q "^installer" "$CALLS" && grep -q "the tag may have been moved" <<< "$output"; } \
  || fail "a release whose tag points at a 2-day-old commit was installed: $output"
ok "a release whose tag points at a commit newer than the wait is not installed, saying why"
