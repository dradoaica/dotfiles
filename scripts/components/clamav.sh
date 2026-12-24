#!/bin/bash
# ClamAV (from packages/apt.txt): keep its virus definitions up to date. Its daemon, which would hold about 1 GB of
# signatures in memory, is not installed: ClamTk scans on demand with clamscan, without it.
# shellcheck disable=SC2034 # read by component_main in lib/components.sh
TITLE="ClamAV"

set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

on_install() {
  sudo systemctl enable --now clamav-freshclam
}

on_doctor() {
  check "ClamAV virus definitions are kept up to date (clamav-freshclam)" systemctl is-active --quiet clamav-freshclam
}

component_main "$@"
