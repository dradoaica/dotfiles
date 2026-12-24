# shellcheck shell=bash
# Running apt-get, and what is installed and which repositories there are. Loaded by scripts/lib.sh: source that, not
# this file.

# --- APT --------------------------------------------------------------------------------------------------------------

# apt_get <arguments...>: run apt-get as root without stopping for a question. sudo leaves DEBIAN_FRONTEND out of the
# environment it passes on, so it is given on the command line. dpkg still asks what to do with a config file that was
# changed here when the package brings a new one, even then: keep the changed file, and take the new one only when the
# file was not changed.
apt_get() {
  sudo DEBIAN_FRONTEND=noninteractive apt-get \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
}

# The upgrade that packages.sh and update.sh both run
upgrade_apt() {
  apt_get update
  apt_get upgrade -y --with-new-pkgs
}

# deb_installed <package>: succeed when an APT package is installed
deb_installed() { [ "$(dpkg-query -W -f='${Status}' "$1" 2> /dev/null)" = "install ok installed" ]; }
deb_not_installed() { ! deb_installed "$1"; }
# deb_version <package>: print the version installed, or nothing. dpkg still knows the version of a package that was
# removed but not purged, which must not pass for one that is up to date.
deb_version() { ! deb_installed "$1" || dpkg-query -W -f='${Version}' "$1"; }

# Print "<URI> <suite>" for each repository in system/apt/sources.list.d/
apt_repositories() {
  awk '/^URIs: / { uri = $2 } /^Suites: / { print uri, $2 }' "$ROOT_DIR"/system/apt/sources.list.d/*.sources
}
