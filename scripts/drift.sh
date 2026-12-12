#!/bin/bash
# Report what is installed on this machine but not listed in packages/, so a fresh install would miss it.
# Add each one to the matching list in packages/, or to packages/ignore.txt to stop reporting it.
# Covers APT packages you installed (not the ones Ubuntu installed), snaps, Flatpak apps and Homebrew.

set -euo pipefail
export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

# Print "<manager>:<name>" for everything tracked in packages/
tracked() {
  read_list apt.txt | sed 's/^/apt:/'
  printf 'apt:%s\n' "${PREREQUISITES[@]}"
  # What the components install: the snaps, Flatpak apps and formulae in their lists, Docker Desktop...
  run_components tracked
}

# APT packages that were installed on request, minus the ones Ubuntu installed itself
apt_installed() {
  local manual
  # Without the architecture suffix of foreign packages, e.g. steam:i386
  manual="$(apt-mark showmanual | sed 's/:[a-z0-9]*$//' | sort -u)"
  comm -23 <(echo "$manual") <(python3 -I "$SCRIPT_DIR/ubuntu_installed.py" <<< "$manual" | sort -u) | sed 's/^/apt:/'
}

# Print "<manager>:<name>" for everything installed that drift can compare
installed() {
  apt_installed
  if command -v snap > /dev/null; then
    snap list | awk 'NR > 1 { print "snap:" $1 }'
  fi
  if command -v flatpak > /dev/null; then
    flatpak list --app --columns=application | sed 's/^/flatpak:/'
  fi
  if load_homebrew; then
    {
      brew leaves --installed-on-request
      brew list --cask
    } | sed 's/^/brew:/'
  fi
}

ignored='^('"$(read_list ignore.txt | paste -sd'|')"')$'
mapfile -t untracked < <(comm -23 <(installed | sort -u) <(tracked | sort -u) | grep -vE "$ignored" || true)

if [ "${#untracked[@]}" -eq 0 ]; then
  echo "Everything installed is listed in packages/"
  exit 0
fi
echo "Installed but not listed in packages/ (add to the matching list, or to packages/ignore.txt):"
printf '  %s\n' "${untracked[@]}"
