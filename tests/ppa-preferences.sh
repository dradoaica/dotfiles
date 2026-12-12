#!/bin/bash
# Test the APT preferences that ppa_preferences in scripts/lib/apt.sh writes from packages/ppas.txt, which keep each PPA
# from replacing a package Ubuntu provides. make doctor compares /etc/apt/preferences.d/dotfiles-ppas with what the
# function prints, so a mistake in the function itself would go unnoticed there. Works on a copy of the scripts with a
# made-up ppas.txt; nothing on the machine it runs on is read. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/repo/packages"
cp -r "$ROOT_DIR/scripts" "$TEST_DIR/repo/"

cat > "$TEST_DIR/repo/packages/ppas.txt" << 'EOF'
# A PPA named "ppa", one named otherwise with several packages, and one with none
ppa:owner/ppa tool
ppa:team/name-stable app-* python3-app  # a comment
ppa:other/extras
EOF

expected="# Written by scripts/packages.sh from packages/ppas.txt; changes made here are overwritten

Package: *
Pin: release o=LP-PPA-owner
Pin-Priority: 100

Package: tool
Pin: release o=LP-PPA-owner
Pin-Priority: 500

Package: *
Pin: release o=LP-PPA-team-name-stable
Pin-Priority: 100

Package: app-* python3-app
Pin: release o=LP-PPA-team-name-stable
Pin-Priority: 500

Package: *
Pin: release o=LP-PPA-other-extras
Pin-Priority: 100"

echo "== ppa_preferences"
# shellcheck source=scripts/lib.sh
output="$(source "$TEST_DIR/repo/scripts/lib.sh" && ppa_preferences)"
if [ "$output" != "$expected" ]; then
  diff <(echo "$expected") <(echo "$output") >&2 || true
  fail "the APT preferences differ from the expected ones"
fi
ok "everything a PPA offers ranks below Ubuntu (100), except the packages listed for it (500)"
ok "the origin is LP-PPA-<owner>-<name>, without the name when it is \"ppa\", as Launchpad names it"
