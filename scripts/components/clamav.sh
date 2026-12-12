#!/bin/bash
# ClamAV (from packages/apt.txt): keep its virus definitions up to date. Its daemon, which would hold about 1 GB of
# signatures in memory, is not installed: ClamTk scans on demand with clamscan, without it. On a machine that has it
# from earlier versions, it is stopped and kept from starting.
# shellcheck disable=SC2034 # read by component_main in lib/components.sh
TITLE="ClamAV"

set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

on_install() {
  sudo systemctl enable --now clamav-freshclam
  # Without the daemon, systemctl fails on its missing units. Its socket would start it again on the first connection.
  if deb_installed clamav-daemon; then
    sudo systemctl disable --now clamav-daemon.socket clamav-daemon.service
  fi
}

disabled() { [ "$(systemctl is-enabled "$1" 2> /dev/null)" != enabled ]; }
daemon_disabled() { disabled clamav-daemon.socket && disabled clamav-daemon.service; }

on_doctor() {
  check "ClamAV virus definitions are kept up to date (clamav-freshclam)" systemctl is-active --quiet clamav-freshclam
  check "the ClamAV daemon does not run in the background" daemon_disabled
}

component_main "$@"
