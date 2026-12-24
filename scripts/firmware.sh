#!/bin/bash
# Update the firmware from LVFS, with fwupdmgr, which asks before each update and before a restart. Not part of
# `make update`: a firmware update that goes wrong can leave the machine unable to start, so it is better run when you
# can watch it, with the charger plugged in.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

command -v fwupdmgr > /dev/null || die "fwupdmgr is not installed; install it with: sudo apt-get install fwupd"
sudo fwupdmgr refresh --force
# Exit code 2 means there was nothing to update
sudo fwupdmgr update || [ $? -eq 2 ]
