#!/bin/bash
# Check that every outside source the installer downloads from still works for this Ubuntu release: the PPAs and APT
# repositories, what everything in scripts/components/ downloads (their on_sources), from the snaps and Flathub to
# Docker Desktop, and that every GNOME extension in gnome/extensions.txt has a version for the release's GNOME Shell.
# Installs nothing, and needs no root. CI runs it every week, next to `packages.sh --simulate`, which asks apt itself
# whether these sources still offer every package in packages/apt.txt.

# No `set -e`: a source that fails must not stop the checks after it
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
source /etc/os-release

signing_key="$(mktemp)"
trap 'rm -f "$signing_key"' EXIT

echo "== PPAs for Ubuntu $VERSION_ID ($VERSION_CODENAME)"
# The lists packages.sh adds the sources from
mapfile -t ppas < <(read_list ppas.txt | awk '{ print $1 }' | sed 's/^ppa://')
mapfile -t repositories < <(read_list repositories.txt | sed "s/{codename}/$VERSION_CODENAME/g")
for ppa in "${ppas[@]}"; do
  owner="${ppa%%/*}"
  name="${ppa#*/}"
  check "ppa:$ppa" url_exists "https://ppa.launchpadcontent.net/$owner/$name/ubuntu/dists/$VERSION_CODENAME/Release"
done

echo "== APT repositories"
for repository in "${repositories[@]}"; do
  read -r name key_url fingerprints _ uri suite _ <<< "$repository"
  check "$name ($suite)" url_exists "${uri%/}/dists/$suite/Release"
  check "$name signing key, and its fingerprint" download_signing_key "$key_url" "$fingerprints" "$signing_key"
done

run_components sources

# GNOME extensions often lag a new GNOME Shell, and gnome.sh installs them from extensions.gnome.org for the one this
# release ships
shell_major="$(apt-cache show --no-all-versions gnome-shell 2> /dev/null | sed -n 's/^Version: \([0-9]*\).*/\1/p')"
echo "== GNOME extensions for GNOME Shell ${shell_major:-?}"
# extension_supports <UUID>: the extension has a version for shell_major. Without one, the site answers with its
# newest version anyway, so this reads the versions it lists.
extension_supports() {
  local info
  [ -n "$shell_major" ] || error "apt knows no gnome-shell package to read the version from; run apt-get update" \
    || return
  info="$(curl -fsSL --retry 3 --max-time 60 \
    "https://extensions.gnome.org/extension-info/?uuid=$1&shell_version=$shell_major")" || return 1
  jq -e --arg shell "$shell_major" '.shell_version_map | has($shell)' <<< "$info" > /dev/null \
    || error "no version for GNOME Shell $shell_major; the newest supports up to" \
      "$(jq -r '[.shell_version_map | keys[] | split(".")[0] | tonumber] | max' <<< "$info")" || return
}
while read -r uuid; do
  check "$uuid" extension_supports "$uuid"
done < <(list_entries "$ROOT_DIR/gnome/extensions.txt")

finish_checks "Every source and package works"
