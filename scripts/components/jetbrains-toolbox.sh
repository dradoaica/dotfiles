#!/bin/bash
# JetBrains Toolbox, in /opt/jetbrains-toolbox. Installed once, since it updates itself, from the newest release that
# is at least RELEASE_MIN_AGE_DAYS old (see lib.sh), checked against the SHA-256 file JetBrains publishes next to it.
# shellcheck disable=SC2034 # read by component_main in lib/components.sh
TITLE="JetBrains Toolbox"

set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

# JETBRAINS_TOOLBOX_DIR stands in for it in the tests
INSTALL_DIR="${JETBRAINS_TOOLBOX_DIR:-/opt/jetbrains-toolbox}"
# Toolbox writes this on its first start, which puts it in the app menu
DESKTOP_ENTRY="$HOME/.local/share/applications/jetbrains-toolbox.desktop"

# Print, as JSON, the Linux download (link and checksumLink) of the newest release that is old enough, or nothing.
# JetBrains dates its releases by day, and can publish two on the same day (e.g. 3.9.1 and 3.8.2), so the build
# number breaks the tie.
download() {
  curl -fsS "https://data.services.jetbrains.com/products/releases?code=TBA&type=release" \
    | jq -c --argjson cutoff "$(release_cutoff)" '
      [.TBA[] | select((.date + "T00:00:00Z" | fromdateiso8601) <= $cutoff)]
      | sort_by(.date, (.build | split(".") | map(tonumber))) | last // empty | .downloads.linux'
}

on_install() {
  if [ -x "$INSTALL_DIR/bin/jetbrains-toolbox" ]; then
    echo "JetBrains Toolbox is already installed"
    return
  fi
  local release checksum archive
  release="$(download)"
  [ -n "$release" ] || error "Found no release that is at least $RELEASE_MIN_AGE_DAYS days old" || return
  # "<hash> *<file name>"
  checksum="$(curl -fsSL "$(jq -r '.checksumLink' <<< "$release")" | awk '{ print $1 }')"
  archive="$(mktemp --suffix=.tar.gz)"
  # Expanded now: $archive is local, and gone by the time the trap runs
  # shellcheck disable=SC2064
  trap "rm -f '$archive'" EXIT
  download_verified "$(jq -r '.link' <<< "$release")" "$checksum" "$archive"
  sudo mkdir -p "$INSTALL_DIR"
  sudo tar -xzf "$archive" -C "$INSTALL_DIR" --strip-components=1
  sudo chmod +x "$INSTALL_DIR/bin/jetbrains-toolbox"
  # The first start registers its desktop entry and autostart. Wait for the entry, for up to a minute on a slow first
  # start, then stop it again.
  "$INSTALL_DIR/bin/jetbrains-toolbox" &
  local waited
  for waited in $(seq 60); do
    [ ! -f "$DESKTOP_ENTRY" ] || break
    sleep 1
  done
  pkill jetbrains-toolbox || true
  [ -f "$DESKTOP_ENTRY" ] || error "JetBrains Toolbox did not register itself in $waited seconds; start it once" \
    "from the app menu or with $INSTALL_DIR/bin/jetbrains-toolbox" || return
}

has_download() {
  download | jq -e '(.link | strings) and (.checksumLink | strings)'
}

on_sources() {
  check "the download link and checksum of the release it would install" has_download
}

on_doctor() {
  check "JetBrains Toolbox is installed in $INSTALL_DIR" test -x "$INSTALL_DIR/bin/jetbrains-toolbox"
  check "JetBrains Toolbox is in the app menu (it registers itself on its first start)" test -f "$DESKTOP_ENTRY"
}

component_main "$@"
