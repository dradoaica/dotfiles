#!/bin/bash
# Add the APT sources and install the APT packages listed in packages/, then set up everything in scripts/components/
# (see COMPONENTS in lib.sh), from the snaps and Flatpak apps to Docker Desktop. Every step runs even if an earlier one
# failed; the failed steps are listed at the end, so one broken source does not stop the rest of a fresh install.
# Usage: packages.sh [--simulate]
#   --simulate  only add the APT sources and check that apt can install every package in packages/apt.txt
#               together, without installing them. CI runs this in a container of the release.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

simulate=false
case "${1:-}" in
  --simulate) simulate=true ;;
  "") ;;
  *) die "Usage: $(basename "$0") [--simulate]" ;;
esac

# CI simulates the install in a container, where it runs as root and installs nothing for a user
[ "$simulate" = true ] || require_not_root
start_log packages
require_target_release
source /etc/os-release
# Snaps install their commands here, and this shell started before they existed
export PATH="$PATH:/snap/bin"

prerequisites() {
  apt_get update
  apt_get install -y "${PREREQUISITES[@]}"
}

apt_sources() {
  # Steam needs 32-bit libraries
  sudo dpkg --add-architecture i386

  # Keep each PPA and repository to the packages listed for it, so it cannot replace a package from Ubuntu's archive.
  # Written first, so none is ever in use without them. With tee, since the `install` of Ubuntu 26.04 (uutils) cannot
  # replace a file that is already there with what is piped into it.
  ppa_preferences | sudo tee /etc/apt/preferences.d/dotfiles-ppas > /dev/null
  repository_preferences | sudo tee /etc/apt/preferences.d/dotfiles-repositories > /dev/null

  # One that cannot be added, such as when its vendor changed the signing key, does not keep out the ones after it
  local ppas ppa repositories repository failed=()
  # The first word of each line; the rest are the packages wanted from the PPA
  mapfile -t ppas < <(read_list ppas.txt | awk '{ print $1 }')
  # Without the apt-get update add-apt-repository runs after each one: every update fetches all the PPAs added so far,
  # which takes minutes when Launchpad is slow. The step after this one updates once.
  for ppa in "${ppas[@]}"; do
    sudo add-apt-repository -y --no-update "$ppa" || failed+=("$ppa")
  done

  # The repositories with their own signing key
  sudo install -m 0755 -d /usr/share/keyrings /etc/apt/keyrings
  mapfile -t repositories < <(read_list repositories.txt)
  for repository in "${repositories[@]}"; do
    add_repository "$repository" "$VERSION_CODENAME" || failed+=("${repository%% *}")
  done
  [ "${#failed[@]}" -eq 0 ] || error "Could not add: ${failed[*]}; see the errors above"
}

apt_packages() {
  local packages
  mapfile -t packages < <(read_list apt.txt)
  # One apt-get call is much faster, but fails as a whole if a single package cannot be installed. Then install them
  # one by one, so the rest still get installed, and report the ones that could not be.
  apt_get install -y "${packages[@]}" || install_each apt.txt apt_get install -y
}

# Check that apt can install every package in apt.txt together from the sources above, without installing them: a
# package that the sources still offer stops being installable when one of its dependencies is renamed or removed.
# The simulation lists every package it would install; show its output only when it fails, without that list.
simulate_apt_packages() {
  local packages simulation
  mapfile -t packages < <(read_list apt.txt)
  apt_get update
  if ! simulation="$(apt-get install --simulate "${packages[@]}" 2>&1)"; then
    grep -vE '^(Inst|Conf) ' <<< "$simulation" >&2
    return 1
  fi
  echo "apt can install the ${#packages[@]} packages in apt.txt together"
}

if [ "$simulate" = true ]; then
  step Prerequisites prerequisites
  step "APT sources" apt_sources
  step "APT packages (simulated)" simulate_apt_packages
  finish "Done."
  exit 0
fi

step Prerequisites prerequisites
step Migrations bash "$SCRIPT_DIR/migrations.sh"
step "APT sources" apt_sources
step "APT upgrade" upgrade_apt
step "APT packages" apt_packages
run_components install
step Cleanup bash "$SCRIPT_DIR/cleanup.sh"

finish "Done."
