#!/bin/bash
# Test how packages.sh adds the repositories in packages/repositories.txt (add_repository in scripts/lib/apt.sh): the
# signing key it saves, dearmored only for a .gpg keyring, and the .sources file that trusts that key for the
# repository alone. With stand-ins for curl (serving made-up keys), sudo, gpg and dpkg, which record how they were
# called, and APT_SOURCES_DIR and the keyrings in the test folder, so nothing is downloaded and APT is not changed.
# CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/bin" "$TEST_DIR/sources" "$TEST_DIR/keyrings"
export CALLS="$TEST_DIR/calls"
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
      *) exit 22 ;;
    esac
    ;;
  # The paths are in the test folder, so what it runs as root can run as the user
  sudo) exec "$@" ;;
  # Writes what it was given, marked as dearmored, to the file after -o
  gpg)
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
for name in curl sudo gpg dpkg; do
  ln -s stand-in "$TEST_DIR/bin/$name"
done
export PATH="$TEST_DIR/bin:$PATH"

echo "== The signing key"
add_repository "armored https://example.invalid/armored.key $TEST_DIR/keyrings/armored.gpg https://example.invalid/apt \
stable main" noble
{ grep -q '^gpg .*--dearmor' "$CALLS" && [ "$(head -1 "$TEST_DIR/keyrings/armored.gpg")" = "dearmored:" ]; } \
  || fail "an armored key saved as .gpg was not dearmored: $(cat "$CALLS")"
ok "an armored key saved as a .gpg keyring is dearmored"

: > "$CALLS"
add_repository "asc https://example.invalid/armored.key $TEST_DIR/keyrings/asc.asc https://example.invalid/apt stable \
main" noble
{ ! grep -q '^gpg ' "$CALLS" && grep -q 'BEGIN PGP PUBLIC KEY BLOCK' "$TEST_DIR/keyrings/asc.asc"; } \
  || fail "a key saved as .asc was not saved as it is published"
add_repository "binary https://example.invalid/binary.key $TEST_DIR/keyrings/binary.gpg https://example.invalid/apt \
stable main" noble
[ "$(cat "$TEST_DIR/keyrings/binary.gpg")" = "a binary keyring" ] || fail "a binary keyring was changed"
[ "$(stat -c '%a' "$TEST_DIR/keyrings/asc.asc")" = 644 ] || fail "the keyring is not readable by apt"
ok "a key saved as .asc, or one that is binary already, is saved as it is published, readable by apt"

echo "== The .sources file"
add_repository "example https://example.invalid/binary.key $TEST_DIR/keyrings/example.gpg https://example.invalid/apt \
{codename} stable extra" noble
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
if output="$(add_repository "missing https://example.invalid/gone.key $TEST_DIR/keyrings/missing.gpg \
https://example.invalid/apt stable main" noble 2>&1)"; then
  fail "a repository whose key could not be downloaded was added"
fi
[ ! -e "$TEST_DIR/sources/missing.sources" ] || fail "a repository was added without its key"
grep -q "signing key of missing" <<< "$output" || fail "the failure does not name the repository: $output"
ok "a repository whose key cannot be downloaded is not added, and the failure names it"

echo "== packages/repositories.txt"
# Each line, with its keyring moved into the test folder and its key served as a binary keyring
while read -r line; do
  read -r name _ keyring uri _ <<< "$line"
  add_repository "$(awk -v dir="$TEST_DIR/keyrings" -v key=https://example.invalid/binary.key \
    '{ sub(/.*\//, dir "/", $3); $2 = key; print }' <<< "$line")" noble
  file="$TEST_DIR/sources/$name.sources"
  for field in Types URIs Suites Components Architectures Signed-By; do
    grep -qE "^$field: [^ ]" "$file" || fail "$name.sources has no $field: $(cat "$file")"
  done
  grep -qx "URIs: $uri" "$file" || fail "$name.sources does not name $uri"
  grep -qx "Signed-By: $TEST_DIR/keyrings/${keyring##*/}" "$file" || fail "$name.sources does not trust its own key"
  ! grep -qF '{codename}' "$file" || fail "$name.sources still has {codename} in it"
done < <(read_list repositories.txt)
ok "every repository in packages/repositories.txt gives a complete .sources file that trusts its own key"
