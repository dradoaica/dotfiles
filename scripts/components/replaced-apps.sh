#!/bin/bash
# The apps that something in packages/github-debs.txt replaces, which are removed. Remove one here too if you remove
# what replaces it from there.
# - Solaar: OpenLogi, for Logitech devices, does not work while it is installed, since both drive the same devices.
# - LibreOffice, which comes with Ubuntu: the Craft apps (document, spreadsheet, presentation, PDF and image editors),
#   which ArtCraft Launcher installs and updates, replace it.
# shellcheck disable=SC2034 # read by component_main in lib/components.sh
TITLE="Replaced apps"

set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

on_install() {
  if deb_installed solaar; then
    apt_get purge -y solaar
  fi
  # Purging these two removes every LibreOffice package, since they all depend on them; `apt-get autoremove`
  # (scripts/cleanup.sh) then removes the libraries they pulled in.
  if deb_installed libreoffice-common; then
    apt_get purge -y libreoffice-common libreoffice-core
  fi
}

on_doctor() {
  check "Solaar is not installed (OpenLogi does not work with it)" deb_not_installed solaar
  check "LibreOffice is not installed (the Craft apps replace it)" deb_not_installed libreoffice-common
}

component_main "$@"
