#!/bin/bash
# Test that scripts/components/snaps.sh and flatpaks.sh install what is listed even when refreshing what is already
# installed fails, and still report that failure. With a stand-in for sudo, which records what it was to run, and
# made-up lists, so nothing is installed or changed. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/repo/packages" "$TEST_DIR/bin"
cp -r "$ROOT_DIR/scripts" "$TEST_DIR/repo/"
printf '%s\n' first "second --classic" > "$TEST_DIR/repo/packages/snap.txt"
printf '%s\n' org.example.First org.example.Second > "$TEST_DIR/repo/packages/flatpak.txt"
export CALLS="$TEST_DIR/calls"

cat > "$TEST_DIR/bin/sudo" << 'EOF'
#!/bin/sh
echo "$*" >> "$CALLS"
case "$*" in "snap refresh" | "flatpak update -y") exit 1 ;; esac
EOF
chmod +x "$TEST_DIR/bin/sudo"
export PATH="$TEST_DIR/bin:$PATH"

# installs <component> <the calls that install what is listed...>: they are made though the refresh fails, which the
# component then fails with
installs() {
  local component="$1" call
  shift
  : > "$CALLS"
  if bash "$TEST_DIR/repo/scripts/components/$component.sh" install > /dev/null 2>&1; then
    fail "$component.sh succeeded though the refresh failed"
  fi
  for call in "$@"; do
    grep -qxF -- "$call" "$CALLS" || fail "$component.sh did not run \`$call\`, but: $(cat "$CALLS")"
  done
}

echo "== A refresh that fails"
installs snaps "snap install first" "snap install second --classic" "snap refresh"
ok "every snap listed is installed, and the failed refresh is reported"
installs flatpaks "flatpak install -y flathub org.example.First" "flatpak install -y flathub org.example.Second" \
  "flatpak update -y"
ok "every Flatpak app listed is installed, and the failed update is reported"
