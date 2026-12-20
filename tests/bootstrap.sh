#!/bin/bash
# Test scripts/bootstrap.sh, which a fresh machine runs straight from GitHub: it clones the repository where
# DOTFILES_DIR says, or updates a clone that is there already, then runs the installer from it. With a stand-in for git,
# which records how it was called and clones a made-up repository whose installer only records that it ran, so nothing
# is downloaded or installed. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/bin" "$TEST_DIR/home"
export CALLS="$TEST_DIR/calls" HOME="$TEST_DIR/home"

cat > "$TEST_DIR/bin/git" << 'EOF'
#!/bin/sh
echo "git $*" >> "$CALLS"
if [ "$1" = clone ]; then
  mkdir -p "$3/.git" "$3/scripts"
  printf '#!/bin/bash\necho "installer ran from $(cd "$(dirname "$0")/.." && pwd)" >> "$CALLS"\n' \
    > "$3/scripts/install.sh"
fi
EOF
chmod +x "$TEST_DIR/bin/git"
export PATH="$TEST_DIR/bin:$PATH"

# bootstrap [DOTFILES_DIR]: run bootstrap.sh with no calls recorded yet
bootstrap() {
  : > "$CALLS"
  DOTFILES_DIR="${1:-}" bash "$ROOT_DIR/scripts/bootstrap.sh" > /dev/null 2>&1 \
    || fail "bootstrap.sh failed: $(cat "$CALLS")"
}

echo "== A fresh machine"
bootstrap
[ "$(head -1 "$CALLS")" = "git clone https://github.com/dradoaica/dotfiles.git $HOME/Projects/dotfiles" ] \
  || fail "the repository was not cloned to ~/Projects/dotfiles: $(cat "$CALLS")"
grep -qx "installer ran from $HOME/Projects/dotfiles" "$CALLS" || fail "the installer did not run from the clone"
ok "the repository is cloned to ~/Projects/dotfiles, and its installer runs"

bootstrap "$TEST_DIR/elsewhere/dotfiles"
grep -qx "git clone https://github.com/dradoaica/dotfiles.git $TEST_DIR/elsewhere/dotfiles" "$CALLS" \
  || fail "DOTFILES_DIR was not cloned to: $(cat "$CALLS")"
grep -qx "installer ran from $TEST_DIR/elsewhere/dotfiles" "$CALLS" \
  || fail "the installer did not run from DOTFILES_DIR"
ok "DOTFILES_DIR clones it somewhere else, creating the folders on the way"

echo "== A machine that has the clone"
bootstrap
[ "$(head -1 "$CALLS")" = "git -C $HOME/Projects/dotfiles pull --ff-only" ] \
  || fail "the clone was not updated: $(cat "$CALLS")"
! grep -q '^git clone' "$CALLS" || fail "the repository was cloned again"
grep -qx "installer ran from $HOME/Projects/dotfiles" "$CALLS" || fail "the installer did not run"
ok "the clone is updated, only by fast-forward, and its installer runs"
