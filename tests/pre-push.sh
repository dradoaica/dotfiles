#!/bin/bash
# Test .githooks/pre-push: it refuses a push of unsigned commits to main, as the ruleset on GitHub would, looking only
# at the commits being pushed, and otherwise runs `make lint test`. In a made-up repository with a stand-in for make,
# and a made-up signature, since the hook only looks for one. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
# When the hook itself runs this, Git may have set variables that point at the repository being pushed
# shellcheck disable=SC2046 # one word per variable
unset $(git rev-parse --local-env-vars)
export HOME="$TEST_DIR/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
mkdir -p "$HOME" "$TEST_DIR/bin"
export CALLS="$TEST_DIR/calls"
# The $... are for the stand-in
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "make $*" >> "$CALLS"\n' > "$TEST_DIR/bin/make"
chmod +x "$TEST_DIR/bin/make"
export PATH="$TEST_DIR/bin:$PATH"

git init --quiet --initial-branch=main "$TEST_DIR/repo"
cd "$TEST_DIR/repo"
none=0000000000000000000000000000000000000000
tree="$(git mktree < /dev/null)"
# commit <message> <signed or unsigned> [parent]: make a commit and print its ID
commit() {
  {
    echo "tree $tree"
    [ -z "${3:-}" ] || echo "parent $3"
    echo "author test <test@example.invalid> 1700000000 +0000"
    echo "committer test <test@example.invalid> 1700000000 +0000"
    [ "$2" = unsigned ] || printf 'gpgsig -----BEGIN SSH SIGNATURE-----\n made up\n -----END SSH SIGNATURE-----\n'
    # Named like the header, in the message, where it does not count
    printf '\n%s\n\ngpgsig in the message\n' "$1"
  } | git hash-object -t commit -w --stdin
}
# push <local ID> <remote branch> <remote ID>: run the hook as Git does, keeping its output and exit status
push() {
  : > "$CALLS"
  status=0
  output="$(bash "$ROOT_DIR/.githooks/pre-push" origin https://example.invalid/repo.git \
    <<< "refs/heads/main $1 refs/heads/$2 $3" 2>&1)" || status=$?
}
allowed() { [ "$status" -eq 0 ] && grep -qx "make .*lint test" "$CALLS"; }

old="$(commit "Old and unsigned" unsigned)"
signed="$(commit "Signed" signed "$old")"
unsigned="$(commit "Left unsigned" unsigned "$signed")"
last="$(commit "Signed again" signed "$unsigned")"

echo "== Pushing to main"
push "$signed" main "$old"
allowed || fail "a signed commit was refused, for an unsigned one that is on GitHub already: $output"
ok "signed commits are pushed, once lint and the tests pass"
push "$last" main "$old"
{ [ "$status" -ne 0 ] && grep -q "Left unsigned" <<< "$output"; } || fail "an unsigned commit was not refused: $output"
! grep -qE "Signed again|Old and unsigned" <<< "$output" || fail "other commits were reported too: $output"
[ ! -s "$CALLS" ] || fail "lint and the tests ran before the unsigned commit was refused"
ok "an unsigned commit is refused, and named, before lint and the tests run"
push "$old" main "$none"
[ "$status" -ne 0 ] || fail "an unsigned commit was pushed to a new main"
git update-ref refs/remotes/origin/main "$old"
push "$signed" main 1111111111111111111111111111111111111111
allowed || fail "a remote commit that was never fetched stopped a signed commit: $output"
ok "main can be new on the remote, or have commits that were not fetched"

echo "== Other pushes"
push "$last" topic "$none"
allowed || fail "an unsigned commit on another branch was refused: $output"
push "$none" main "$old"
allowed || fail "deleting main was refused by this hook: $output"
ok "other branches, which the ruleset does not cover, are not checked"
