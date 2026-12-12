#!/bin/bash
# The tools installed with pipx, such as gnome-extensions-cli (which scripts/gnome.sh installs).
# shellcheck disable=SC2034 # read by component_main in lib/components.sh
TITLE="pipx"

set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

is_installed() { command -v pipx > /dev/null; }

on_update() {
  pipx upgrade-all
}

component_main "$@"
