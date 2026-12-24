# shellcheck shell=bash
# Shared by the scripts in scripts/ and scripts/components/: source it. It sets ROOT_DIR to the repository, holds
# the settings below, which are the ones to change, and loads the helpers in scripts/lib/, one file per topic.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# --- Settings ---------------------------------------------------------------------------------------------------------

# The release and architecture this repository is written and tested for. CI runs in a container of the same release,
# and the README names it; tests/release.sh checks both. To move to the next release, change it here, run `make test`
# to find the other places that name it, and run `make sources` on the new release to see what it lacks.
TARGET_RELEASE=26.04
TARGET_ARCHITECTURE=amd64

# What the installer downloads from outside Ubuntu's archive and the PPAs (GitHub releases, nvm, the Homebrew
# installer, Docker Desktop, JetBrains Toolbox) is only installed once it is this many days old. A release published
# from a maintainer's hijacked account then has a week to be noticed and withdrawn before it is installed here.
# Set RELEASE_MIN_AGE_DAYS to change the wait; 0 installs the newest release. It does not apply to what other tools
# install from their own stores, which is always the newest: APT, snap, Flatpak, Homebrew, nvm (Node), rustup, pipx, and
# the GNOME and VS Code extensions.
RELEASE_MIN_AGE_DAYS="${RELEASE_MIN_AGE_DAYS:-7}"

# Installed before anything else: what packages.sh needs to add the other sources
# shellcheck disable=SC2034 # used by the scripts that source this file
PREREQUISITES=(curl flatpak jq software-properties-common stow wget)

# Each tool the installer sets up besides the packages in packages/ (Docker Desktop, Node, IDplug...) is one script
# in scripts/components/, which does everything for it. It sets TITLE, the name its output is headed with, and defines
# a function for each action it has something to do for, leaving out the others:
#   on_install  set it up (packages.sh)
#   on_update   update it (update.sh)
#   on_sources  check, with `check`, that what it downloads can still be found (check-sources.sh)
#   on_doctor   check, with `check`, that this machine is still set up the way on_install left it (doctor.sh)
#   on_tracked  print the packages it installs as <manager>:<name>, so drift.sh does not report them
# A component whose tool the user may have removed also defines is_installed, which succeeds when the tool is there:
# update then skips the component when it fails, saying so, instead of installing the tool again.
# It ends with `component_main "$@"`. Every script in the folder must be listed here (tests/components.sh checks): they
# run in this order, which is also the order they are installed in, so each comes after the ones it needs.
COMPONENTS_DIR="$ROOT_DIR/scripts/components"
COMPONENTS=(
  snaps flatpaks
  rust node homebrew jetbrains-toolbox
  docker-desktop docker-credentials kubernetes
  clamav udev
  openlogi github-debs wayland-scroll-factor craft-apps idplug
  pipx
)
COMPONENT_ACTIONS=(install update sources doctor tracked)

# --- Helpers ----------------------------------------------------------------------------------------------------------

# shellcheck source=scripts/lib/core.sh
source "$ROOT_DIR/scripts/lib/core.sh"
# shellcheck source=scripts/lib/apt.sh
source "$ROOT_DIR/scripts/lib/apt.sh"
# shellcheck source=scripts/lib/downloads.sh
source "$ROOT_DIR/scripts/lib/downloads.sh"
# shellcheck source=scripts/lib/settings.sh
source "$ROOT_DIR/scripts/lib/settings.sh"
# shellcheck source=scripts/lib/components.sh
source "$ROOT_DIR/scripts/lib/components.sh"
