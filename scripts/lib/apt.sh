# shellcheck shell=bash
# Running apt-get, and the APT preferences that keep each PPA to its own packages. Loaded by scripts/lib.sh: source
# that, not this file.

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

# Print the APT preferences that keep each PPA in packages/ppas.txt to its own packages. Everything a PPA offers
# gets priority 100, below the 500 of Ubuntu's archive: it can still be installed when nothing else provides it,
# but never replaces a package from Ubuntu. Only the packages listed after the PPA keep priority 500.
ppa_preferences() {
  local ppa packages origin
  echo "# Written by scripts/packages.sh from packages/ppas.txt; changes made here are overwritten"
  while read -r ppa packages; do
    # Launchpad names the origin LP-PPA-<owner>-<name>, without the name when it is "ppa"
    origin="${ppa#ppa:}"
    origin="LP-PPA-${origin%/ppa}"
    origin="${origin//\//-}"
    printf '\nPackage: *\nPin: release o=%s\nPin-Priority: 100\n' "$origin"
    [ -z "$packages" ] || printf '\nPackage: %s\nPin: release o=%s\nPin-Priority: 500\n' "$packages" "$origin"
  done < <(read_list ppas.txt)
}
