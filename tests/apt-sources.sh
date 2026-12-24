#!/bin/bash
# Test how packages.sh adds the repositories in packages/repositories.txt (add_repository in scripts/lib/apt.sh): the
# signing key it saves, only with the fingerprints listed, dearmored only for a .gpg keyring, and the .sources file that
# trusts that key for the repository alone. Also that packages.sh goes on past a source it cannot add. With stand-ins
# for curl (serving made-up keys), sudo, gpg, dpkg and apt-get, which record how they were called, and APT_SOURCES_DIR
# and the keyrings in the test folder, so nothing is downloaded and APT is not changed. CI runs it, and so does
# `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/bin" "$TEST_DIR/sources" "$TEST_DIR/keyrings" "$TEST_DIR/preferences"
export TEST_DIR CALLS="$TEST_DIR/calls"
export APT_SOURCES_DIR="$TEST_DIR/sources"
# shellcheck source=scripts/lib.sh
source "$ROOT_DIR/scripts/lib.sh"

cat > "$TEST_DIR/bin/stand-in" << 'EOF'
#!/bin/sh
name="$(basename "$0")"
echo "$name $*" >> "$CALLS"
case "$name" in
  curl)
    out=""
    url=""
    while [ $# -gt 0 ]; do
      case "$1" in
        -o) out="$2"; shift ;;
        http*) url="$1" ;;
      esac
      shift
    done
    case "$url" in
      */armored.key) printf -- '-----BEGIN PGP PUBLIC KEY BLOCK-----\nmade up\n' > "$out" ;;
      */binary.key) printf 'a binary keyring' > "$out" ;;
      */two.key) printf 'two binary keys' > "$out" ;;
      *) exit 22 ;;
    esac
    ;;
  # What it runs as root on the test folder can run as the user, and what writes the APT preferences runs on a folder in
  # it. Anything else is only recorded; adding a PPA named "broken" fails.
  sudo)
    case "$*" in
      *"$TEST_DIR"*) exec "$@" ;;
      *add-apt-repository*broken*) exit 1 ;;
      *" /etc/apt/preferences.d/"*)
        for last in "$@"; do :; done
        file="$TEST_DIR/preferences/${last##*/}"
        case "$*" in
          tee*) exec tee "$file" ;;
          *) exec install -m 0644 /dev/stdin "$file" ;;
        esac
        ;;
    esac
    ;;
  # Lists the keys of the file: two primary keys, the first with a subkey, for two.key, and otherwise one. To dearmor,
  # writes what it was given, marked as dearmored, to the file after -o.
  gpg)
    case "$*" in
      *--show-keys*)
        printf 'pub:::\nfpr:::::::::AAAA:\nsub:::\nfpr:::::::::SUBKEY:\n'
        for file in "$@"; do :; done
        ! grep -q two "$file" || printf 'pub:::\nfpr:::::::::BBBB:\n'
        exit
        ;;
    esac
    out=""
    while [ $# -gt 1 ]; do
      [ "$1" != -o ] || out="$2"
      shift
    done
    { echo "dearmored:"; cat "$1"; } > "$out"
    ;;
  dpkg) echo amd64 ;;
esac
EOF
chmod +x "$TEST_DIR/bin/stand-in"
for name in curl sudo gpg dpkg apt-get; do
  ln -s stand-in "$TEST_DIR/bin/$name"
done
export PATH="$TEST_DIR/bin:$PATH"

echo "== The signing key"
add_repository "armored https://example.invalid/armored.key AAAA $TEST_DIR/keyrings/armored.gpg \
https://example.invalid/apt stable main" noble
{ grep -q '^gpg .*--dearmor' "$CALLS" && [ "$(head -1 "$TEST_DIR/keyrings/armored.gpg")" = "dearmored:" ]; } \
  || fail "an armored key saved as .gpg was not dearmored: $(cat "$CALLS")"
ok "an armored key saved as a .gpg keyring is dearmored"

: > "$CALLS"
add_repository "asc https://example.invalid/armored.key AAAA $TEST_DIR/keyrings/asc.asc \
https://example.invalid/apt stable main" noble
{ ! grep -q '^gpg .*--dearmor' "$CALLS" && grep -q 'BEGIN PGP PUBLIC KEY BLOCK' "$TEST_DIR/keyrings/asc.asc"; } \
  || fail "a key saved as .asc was not saved as it is published"
add_repository "binary https://example.invalid/binary.key AAAA $TEST_DIR/keyrings/binary.gpg \
https://example.invalid/apt stable main" noble
[ "$(cat "$TEST_DIR/keyrings/binary.gpg")" = "a binary keyring" ] || fail "a binary keyring was changed"
[ "$(stat -c '%a' "$TEST_DIR/keyrings/asc.asc")" = 644 ] || fail "the keyring is not readable by apt"
ok "a key saved as .asc, or one that is binary already, is saved as it is published, readable by apt"

echo "== The .sources file"
add_repository "example https://example.invalid/binary.key AAAA $TEST_DIR/keyrings/example.gpg \
https://example.invalid/apt {codename} stable,extra a-package" noble
expected="Types: deb
URIs: https://example.invalid/apt
Suites: noble
Components: stable extra
Architectures: amd64
Signed-By: $TEST_DIR/keyrings/example.gpg"
[ "$(cat "$TEST_DIR/sources/example.sources")" = "$expected" ] \
  || fail "the .sources file is: $(cat "$TEST_DIR/sources/example.sources")"
ok "the .sources file names the release's code name and trusts the repository's own key"

echo "== A key that cannot be downloaded"
if output="$(add_repository "missing https://example.invalid/gone.key AAAA $TEST_DIR/keyrings/missing.gpg \
https://example.invalid/apt stable main" noble 2>&1)"; then
  fail "a repository whose key could not be downloaded was added"
fi
[ ! -e "$TEST_DIR/sources/missing.sources" ] || fail "a repository was added without its key"
grep -q "signing key of missing" <<< "$output" || fail "the failure does not name the repository: $output"
ok "a repository whose key cannot be downloaded is not added, and the failure names it"

echo "== A key with another fingerprint"
# refused <key> <fingerprints>: adding a repository with that key fails, saying why, and saves neither file
refused() {
  if output="$(add_repository "wrong https://example.invalid/$1.key $2 $TEST_DIR/keyrings/wrong.gpg \
https://example.invalid/apt stable main" noble 2>&1)"; then
    fail "a repository was added with the keys of $1.key, expecting $2"
  fi
  { [ ! -e "$TEST_DIR/sources/wrong.sources" ] && [ ! -e "$TEST_DIR/keyrings/wrong.gpg" ]; } \
    || fail "a key that was refused was saved"
  grep -q "not $2" <<< "$output" || fail "the failure does not name the fingerprint expected: $output"
}
refused binary CCCC
ok "a key with another fingerprint is refused, and nothing is saved"
refused two AAAA
ok "a file with one more key than expected is refused"
add_repository "two https://example.invalid/two.key BBBB,AAAA $TEST_DIR/keyrings/two.gpg https://example.invalid/apt \
stable main" noble || fail "a file with both keys expected was refused"
ok "a file with several keys is accepted when all of them are expected, in any order"

echo "== packages/repositories.txt"
# Each line, with its keyring moved into the test folder and its key served as a binary keyring
while read -r line; do
  read -r name _ fingerprints keyring uri _ _ packages <<< "$line"
  [[ "$fingerprints" =~ ^[0-9A-F]{40}(,[0-9A-F]{40})*$ ]] || fail "$name has no full fingerprint: $fingerprints"
  [ -n "$packages" ] || fail "$name lists no packages wanted from it"
  add_repository "$(awk -v dir="$TEST_DIR/keyrings" -v key=https://example.invalid/binary.key \
    '{ sub(/.*\//, dir "/", $4); $2 = key; $3 = "AAAA"; print }' <<< "$line")" noble
  file="$TEST_DIR/sources/$name.sources"
  for field in Types URIs Suites Components Architectures Signed-By; do
    grep -qE "^$field: [^ ]" "$file" || fail "$name.sources has no $field: $(cat "$file")"
  done
  grep -qx "URIs: $uri" "$file" || fail "$name.sources does not name $uri"
  grep -qx "Signed-By: $TEST_DIR/keyrings/${keyring##*/}" "$file" || fail "$name.sources does not trust its own key"
  ! grep -qF '{codename}' "$file" || fail "$name.sources still has {codename} in it"
done < <(read_list repositories.txt)
ok "every repository in packages/repositories.txt gives a complete .sources file that trusts its own key"

echo "== A source that cannot be added"
# packages.sh, on a copy of the scripts with made-up lists: a PPA and a repository that fail, each before one that works
mkdir -p "$TEST_DIR/repo/packages"
cp -r "$ROOT_DIR/scripts" "$TEST_DIR/repo/"
printf 'ppa:%s/ppa tool\n' broken working > "$TEST_DIR/repo/packages/ppas.txt"
printf "%s https://example.invalid/binary.key %s $TEST_DIR/keyrings/%s.gpg https://example.invalid/apt stable main tool\n" \
  changed CCCC changed after AAAA after > "$TEST_DIR/repo/packages/repositories.txt"
echo tool > "$TEST_DIR/repo/packages/apt.txt"
: > "$CALLS"
if output="$(HOME="$TEST_DIR/home" XDG_STATE_HOME="$TEST_DIR/state" DOTFILES_LOG="" DOTFILES_ANY_RELEASE=1 \
  bash "$TEST_DIR/repo/scripts/packages.sh" --simulate 2>&1)"; then
  fail "packages.sh succeeded though two sources could not be added: $output"
fi
{ grep -q 'add-apt-repository .*ppa:working/ppa' "$CALLS" && [ -f "$TEST_DIR/sources/after.sources" ]; } \
  || fail "a source after one that could not be added was left out: $output"
[ ! -e "$TEST_DIR/sources/changed.sources" ] || fail "a repository whose key was refused was added"
grep -q "Could not add: ppa:broken/ppa changed;" <<< "$output" || fail "the failure does not name both: $output"
ok "packages.sh adds the other sources when one cannot be added, and names the ones that failed"
for list in ppas repositories; do
  grep -q "^sudo .* */etc/apt/preferences.d/dotfiles-$list$" <<< "$(sed '/add-apt-repository/,$d' "$CALLS")" \
    || fail "the preferences for $list.txt were not written before the first source: $(cat "$CALLS")"
done
ok "the preferences that keep the sources to their packages are written before any source is added"

echo "== Running it again"
# The preferences are there from the first run by now, and the lists no longer have a source that fails
echo "ppa:working/ppa tool another" > "$TEST_DIR/repo/packages/ppas.txt"
sed -i '/^changed /d; s/ tool$/ tool another/' "$TEST_DIR/repo/packages/repositories.txt"
output="$(HOME="$TEST_DIR/home" XDG_STATE_HOME="$TEST_DIR/state" DOTFILES_LOG="" DOTFILES_ANY_RELEASE=1 \
  bash "$TEST_DIR/repo/scripts/packages.sh" --simulate 2>&1)" || fail "packages.sh failed the second time: $output"
for list in ppas repositories; do
  grep -qx "Package: tool another" "$TEST_DIR/preferences/dotfiles-$list" \
    || fail "the preferences for $list.txt were not replaced: $(cat "$TEST_DIR/preferences/dotfiles-$list")"
done
ok "running packages.sh again succeeds, and replaces the preferences with what the lists say now"
