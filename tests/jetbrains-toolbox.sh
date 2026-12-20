#!/bin/bash
# Test which release scripts/components/jetbrains-toolbox.sh installs: the newest one that is at least
# RELEASE_MIN_AGE_DAYS old, the higher build when two came out the same day, and only when the download matches its
# SHA-256, and that it waits for Toolbox to register itself. With stand-ins for curl (serving made-up releases and a
# made-up archive), sudo, sleep and pkill, which record how they were called, a home directory in the test folder and
# JETBRAINS_TOOLBOX_DIR in place of /opt, so nothing is downloaded and no running Toolbox is stopped. CI runs it, and
# so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/bin" "$TEST_DIR/state" "$TEST_DIR/archive/jetbrains-toolbox-1/bin"
COMPONENT="$ROOT_DIR/scripts/components/jetbrains-toolbox.sh"
export CALLS="$TEST_DIR/calls" STATE="$TEST_DIR/state" JETBRAINS_TOOLBOX_DIR="$TEST_DIR/opt/jetbrains-toolbox"
export HOME="$TEST_DIR/home"
DESKTOP_ENTRY="$HOME/.local/share/applications/jetbrains-toolbox.desktop"
unset RELEASE_MIN_AGE_DAYS

# The archive JetBrains publishes: one folder, with the program in bin/, which here records that it started and
# registers itself, unless $STATE/no-register says it should not
cat > "$TEST_DIR/archive/jetbrains-toolbox-1/bin/jetbrains-toolbox" << 'EOF'
#!/bin/sh
echo "jetbrains-toolbox started" >> "$CALLS"
[ -e "$STATE/no-register" ] && exit 0
mkdir -p "$HOME/.local/share/applications"
echo '[Desktop Entry]' > "$HOME/.local/share/applications/jetbrains-toolbox.desktop"
EOF
tar -czf "$STATE/archive.tar.gz" -C "$TEST_DIR/archive" jetbrains-toolbox-1
sha256sum "$STATE/archive.tar.gz" | cut -d' ' -f1 > "$STATE/checksum"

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
      https://data.services.jetbrains.com/products/releases*) cat "$STATE/releases.json" ;;
      *.tar.gz.sha256) echo "$(cat "$STATE/checksum") *jetbrains-toolbox.tar.gz" ;;
      *.tar.gz) cp "$STATE/archive.tar.gz" "$out" ;;
      *) exit 22 ;;
    esac
    ;;
  # The paths are in the test folder, so what it runs as root can run as the user
  sudo) exec "$@" ;;
  # Short, so waiting for Toolbox to register itself takes a moment rather than a minute
  sleep) exec /usr/bin/sleep 0.05 ;;
esac
EOF
chmod +x "$TEST_DIR/bin/stand-in"
for name in curl sudo sleep pkill; do
  ln -s stand-in "$TEST_DIR/bin/$name"
done
export PATH="$TEST_DIR/bin:$PATH"

# release <build> <released this many days ago>: one release, as JetBrains lists it (dated by day)
release() {
  jq -n --arg build "$1" --arg date "$(date -u -d "-$2 days" +%F)" \
    '{date: $date, build: $build, downloads: {linux: {
       link: "https://example.invalid/\($build).tar.gz", checksumLink: "https://example.invalid/\($build).tar.gz.sha256"}}}'
}
releases() { jq -s '{TBA: .}' <<< "$*" > "$STATE/releases.json"; }
# install: run the component's install on a machine without Toolbox, keeping its output and exit status
install() {
  rm -rf "$TEST_DIR/opt" "$HOME"
  : > "$CALLS"
  status=0
  output="$(bash "$COMPONENT" install 2>&1)" || status=$?
}
downloaded() { grep -qE "^curl .*https://example\.invalid/$1\.tar\.gz -o" "$CALLS"; }

echo "== The release it picks"
releases "$(release 3.8.1.1 20)" "$(release 3.9.1.100 10)" "$(release 3.8.2.200 10)" "$(release 3.10.0.5 3)"
install
{ [ "$status" -eq 0 ] && downloaded 3.9.1.100; } || fail "3.9.1.100 was not the release downloaded: $output"
ok "the newest release at least 7 days old, and of two from the same day, the higher build"
[ -x "$JETBRAINS_TOOLBOX_DIR/bin/jetbrains-toolbox" ] || fail "the archive was not unpacked into the install folder"
{ grep -qx "jetbrains-toolbox started" "$CALLS" && [ -f "$DESKTOP_ENTRY" ]; } \
  || fail "Toolbox was not started to register itself: $output"
grep -q '^pkill ' "$CALLS" || fail "Toolbox was left running after it registered itself"
ok "the archive is unpacked into the install folder, and Toolbox is started once to register itself, then stopped"

touch "$STATE/no-register"
install
{ [ "$status" -ne 0 ] && grep -q "did not register itself" <<< "$output"; } \
  || fail "a Toolbox that did not register itself was not reported: $output"
rm "$STATE/no-register"
ok "a Toolbox that does not register itself fails the install, saying how to start it"

releases "$(release 3.9.1.1 10)" "$(release 3.10.0.1 10)"
install
downloaded 3.10.0.1 || fail "the builds were compared as text, not as numbers: $output"
ok "builds are compared as numbers: 3.10 is newer than 3.9"

releases "$(release 3.8.1.1 20)" "$(release 3.10.0.5 3)"
RELEASE_MIN_AGE_DAYS=0 install
downloaded 3.10.0.5 || fail "RELEASE_MIN_AGE_DAYS=0 did not install the newest release: $output"
ok "RELEASE_MIN_AGE_DAYS=0 installs the newest release"

echo "== The download"
releases "$(release 3.9.1.100 10)"
cp "$STATE/checksum" "$STATE/checksum.real"
echo 0000000000000000000000000000000000000000000000000000000000000000 > "$STATE/checksum"
install
{ [ "$status" -ne 0 ] && [ ! -e "$JETBRAINS_TOOLBOX_DIR/bin/jetbrains-toolbox" ]; } \
  || fail "a download that does not match its checksum was unpacked: $output"
ok "a download that does not match its checksum is not unpacked"
cp "$STATE/checksum.real" "$STATE/checksum"

echo "== Installed already"
install
: > "$CALLS"
output="$(bash "$COMPONENT" install 2>&1)"
grep -q "already installed" <<< "$output" || fail "an installed Toolbox was installed again: $output"
! grep -q '^curl ' "$CALLS" || fail "an installed Toolbox was downloaded again"
ok "an installed Toolbox, which updates itself, is left alone"
