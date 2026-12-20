# shellcheck shell=bash
# Running apt-get, the APT preferences that keep each PPA to its own packages, and adding the repositories with their
# own signing key. Loaded by scripts/lib.sh: source that, not this file.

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

# --- APT repositories -------------------------------------------------------------------------------------------------

# Where the repositories' .sources files go; APT_SOURCES_DIR stands in for it in the tests
APT_SOURCES_DIR="${APT_SOURCES_DIR:-/etc/apt/sources.list.d}"

# add_repository <line of packages/repositories.txt> <code name of the release>: save the repository's signing key and
# add the repository, trusting that key for it alone. {codename} in the line stands for the release's code name.
add_repository() {
  local name key_url keyring uri suite components
  read -r name key_url keyring uri suite components <<< "${1//"{codename}"/$2}"
  save_signing_key "$key_url" "$keyring" || error "Could not save the signing key of $name from $key_url" || return
  write_sources "$name" "$uri" "$suite" "$components" "$keyring"
}

# write_sources <name> <URI> <suite> <components> <keyring file>: write <name>.sources in APT_SOURCES_DIR in the deb822
# format, so apt trusts that key for this repository only
write_sources() {
  local name="$1" uri="$2" suite="$3" components="$4" keyring="$5" architecture
  architecture="$(dpkg --print-architecture)" || return
  sudo tee "$APT_SOURCES_DIR/$name.sources" > /dev/null << SOURCES
Types: deb
URIs: $uri
Suites: $suite
Components: $components
Architectures: $architecture
Signed-By: $keyring
SOURCES
}

# save_signing_key <URL> <keyring file>: download a repository's signing key. apt reads a .asc file as it is
# published, but a .gpg file must be a binary keyring, so an armored key saved as .gpg is dearmored first. Each command
# is checked by hand, since add_repository calls this as a condition, where `set -e` does not apply.
save_signing_key() {
  local key status=0
  key="$(mktemp)"
  if ! curl -fsSL "$1" -o "$key"; then
    status=1
  elif [[ "$2" == *.gpg ]] && grep -q -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' "$key"; then
    sudo gpg --batch --yes --dearmor -o "$2" "$key" || status=1
  else
    sudo install -m 0644 "$key" "$2" || status=1
  fi
  rm -f "$key"
  [ "$status" -eq 0 ] || return 1
  sudo chmod a+r "$2"
}
