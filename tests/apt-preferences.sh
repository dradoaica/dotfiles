#!/bin/bash
# Test the APT preferences that scripts/lib/apt.sh writes from packages/ppas.txt and packages/repositories.txt, which
# keep each PPA and repository from replacing a package Ubuntu provides. make doctor compares the files in
# /etc/apt/preferences.d/ with what the same functions print, so a mistake in them would go unnoticed there. Works on a
# copy of the scripts with made-up lists; nothing on the machine it runs on is read. CI runs it, and so does
# `make test`.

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

cat > "$TEST_DIR/repo/packages/repositories.txt" << 'EOF'
vendor https://example.invalid/key AAAA /keyrings/vendor.gpg https://apt.example.invalid/ubuntu/ {codename} main,extra tool tool-*
bare https://example.invalid/key AAAA /keyrings/bare.gpg https://bare.example.invalid stable main other
EOF
expected='# Written by scripts/packages.sh from packages/repositories.txt; changes made here are overwritten

Package: *
Pin: origin "apt.example.invalid"
Pin-Priority: 100

Package: tool tool-*
Pin: origin "apt.example.invalid"
Pin-Priority: 500

Package: *
Pin: origin "bare.example.invalid"
Pin-Priority: 100

Package: other
Pin: origin "bare.example.invalid"
Pin-Priority: 500'

echo "== repository_preferences"
# shellcheck source=scripts/lib.sh
output="$(source "$TEST_DIR/repo/scripts/lib.sh" && repository_preferences)"
if [ "$output" != "$expected" ]; then
  diff <(echo "$expected") <(echo "$output") >&2 || true
  fail "the APT preferences differ from the expected ones"
fi
ok "a repository is known by its server, and ranks below Ubuntu except for the packages listed for it"
