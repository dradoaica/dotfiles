#!/bin/bash
# Test the APT sources: that every PPA in packages/ppas.txt and repository in system/apt/ is kept to its own packages,
# and that packages.sh adds them all, goes on past a PPA it cannot add, and replaces what an earlier run left. With
# stand-ins for sudo and apt-get, which record how they were called, and APT_DIR in the test folder in place of
# /etc/apt, so nothing is downloaded and APT is not changed. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
# shellcheck source=scripts/lib.sh
source "$ROOT_DIR/scripts/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

echo "== Kept to their packages"
PREFERENCES="$ROOT_DIR/system/apt/preferences.d"
# pinned <file> <pin>: everything from there has priority 100, except some packages that are named, which have 500
pinned() {
  awk -v pin="Pin: $2" '
    /^Package: / { package = $0 }
    /^Pin: / { current = $0 }
    /^Pin-Priority: / && current == pin { if (package == "Package: *") all = $2; else named = $2 }
    END { exit !(all == 100 && named == 500) }' "$PREFERENCES/$1"
}
while read -r ppa; do
  origin="${ppa#ppa:}"
  origin="LP-PPA-${origin%/ppa}"
  pinned dotfiles-ppas "release o=${origin//\//-}" || fail "$ppa is not kept to its packages in dotfiles-ppas"
done < <(read_list ppas.txt)
while read -r uri _; do
  host="${uri#*://}"
  pinned dotfiles-repositories "origin \"${host%%/*}\"" || fail "$uri is not kept to its packages"
done < <(apt_repositories)
ok "everything a PPA or repository offers ranks below Ubuntu (100), except the packages named for it (500)"
for file in "$ROOT_DIR"/system/apt/sources.list.d/*.sources; do
  # On one line, as add-apt-repository writes the file again (see packages.sh)
  grep -qx 'Signed-By: -----BEGIN PGP PUBLIC KEY BLOCK-----' "$file" \
    || fail "${file##*/} does not hold its own signing key, starting right after \"Signed-By:\""
done
ok "every repository is trusted with the signing key in its own file"

echo "== packages.sh"
mkdir -p "$TEST_DIR/bin" "$TEST_DIR/repo/packages" "$TEST_DIR/apt/preferences.d" "$TEST_DIR/apt/sources.list.d"
cp -r "$ROOT_DIR/scripts" "$ROOT_DIR/system" "$TEST_DIR/repo/"
printf 'ppa:%s/ppa\n' broken working > "$TEST_DIR/repo/packages/ppas.txt"
echo tool > "$TEST_DIR/repo/packages/apt.txt"
export TEST_DIR CALLS="$TEST_DIR/calls" APT_DIR="$TEST_DIR/apt"
cat > "$TEST_DIR/bin/sudo" << 'EOF'
#!/bin/sh
echo "$*" >> "$CALLS"
case "$*" in
  # What it runs as root on the test folder can run as the user; anything else is only recorded
  *"$TEST_DIR"*) exec "$@" ;;
  *add-apt-repository*broken*) exit 1 ;;
esac
EOF
printf '#!/bin/sh\n' > "$TEST_DIR/bin/apt-get"
chmod +x "$TEST_DIR/bin/sudo" "$TEST_DIR/bin/apt-get"
# add_sources: run packages.sh up to the simulated install, keeping its output and exit status
add_sources() {
  : > "$CALLS"
  status=0
  output="$(PATH="$TEST_DIR/bin:$PATH" HOME="$TEST_DIR/home" XDG_STATE_HOME="$TEST_DIR/state" DOTFILES_LOG="" \
    DOTFILES_ANY_RELEASE=1 bash "$TEST_DIR/repo/scripts/packages.sh" --simulate 2>&1)" || status=$?
}
add_sources
[ "$status" -ne 0 ] || fail "packages.sh succeeded though a PPA could not be added: $output"
grep -q 'add-apt-repository .*ppa:working/ppa' "$CALLS" || fail "the PPA after the broken one was left out: $output"
grep -q "Could not add: ppa:broken/ppa;" <<< "$output" || fail "the failure does not name the PPA: $output"
ok "a PPA that cannot be added does not keep out the ones after it, and is named"
diff -r "$ROOT_DIR/system/apt" "$TEST_DIR/apt" || fail "the files in system/apt/ were not all installed"
[[ "$(grep -m1 -E 'preferences.d|sources.list.d|add-apt' "$CALLS")" == *preferences.d* ]] \
  || fail "a source was added before the preferences: $(cat "$CALLS")"
ok "the preferences and repositories are installed, the preferences first"

echo "ppa:working/ppa" > "$TEST_DIR/repo/packages/ppas.txt"
echo "# by an earlier version" | tee "$TEST_DIR"/apt/*/* > /dev/null
add_sources
[ "$status" -eq 0 ] || fail "packages.sh failed the second time: $output"
changed="$(diff -rq "$ROOT_DIR/system/apt" "$TEST_DIR/apt" || true)"
{ [ "$(wc -l <<< "$changed")" -eq 1 ] && [[ "$changed" == *google-chrome.sources* ]]; } \
  || fail "running it again did not replace every file but Chrome's: $changed"
ok "running it again replaces them, except the repository Chrome's package keeps up to date itself"
