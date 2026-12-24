# shellcheck shell=bash
# Running apt-get, the APT preferences that keep each PPA and repository to its packages, and adding the
# repositories with their own signing key. Loaded by scripts/lib.sh: source that, not this file.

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

# prefer_only <release selector> <packages>: print the APT preferences that keep a source to its own packages.
# Everything it offers gets priority 100, below the 500 of Ubuntu's archive: it can still be installed when nothing else
# provides it, but never replaces a package from Ubuntu. Only the packages named keep priority 500.
prefer_only() {
  printf '\nPackage: *\nPin: %s\nPin-Priority: 100\n' "$1"
  [ -z "$2" ] || printf '\nPackage: %s\nPin: %s\nPin-Priority: 500\n' "$2" "$1"
}

# Print the APT preferences for the PPAs in packages/ppas.txt, each with the packages listed after it
ppa_preferences() {
  local ppa packages origin
  echo "# Written by scripts/packages.sh from packages/ppas.txt; changes made here are overwritten"
  while read -r ppa packages; do
    # Launchpad names the origin LP-PPA-<owner>-<name>, without the name when it is "ppa"
    origin="${ppa#ppa:}"
    origin="LP-PPA-${origin%/ppa}"
    prefer_only "release o=${origin//\//-}" "$packages"
  done < <(read_list ppas.txt)
}

# Print the APT preferences for the repositories in packages/repositories.txt, by the server each comes from
repository_preferences() {
  local uri packages host
  echo "# Written by scripts/packages.sh from packages/repositories.txt; changes made here are overwritten"
  while read -r _ _ _ _ uri _ _ packages; do
    host="${uri#*://}"
    prefer_only "origin \"${host%%/*}\"" "$packages"
  done < <(read_list repositories.txt)
}

# --- APT repositories -------------------------------------------------------------------------------------------------

# Where the repositories' .sources files go; APT_SOURCES_DIR stands in for it in the tests
APT_SOURCES_DIR="${APT_SOURCES_DIR:-/etc/apt/sources.list.d}"

# add_repository <line of packages/repositories.txt> <code name of the release>: save the repository's signing key and
# add the repository, trusting that key for it alone. {codename} in the line stands for the release's code name.
add_repository() {
  local name key_url fingerprints keyring uri suite components
  read -r name key_url fingerprints keyring uri suite components _ <<< "${1//"{codename}"/$2}"
  save_signing_key "$key_url" "$fingerprints" "$keyring" \
    || error "Could not save the signing key of $name from $key_url" || return
  write_sources "$name" "$uri" "$suite" "${components//,/ }" "$keyring"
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

# download_signing_key <URL> <fingerprints> <file>: download a repository's signing key, and check that the file holds
# the primary keys with those fingerprints (separated by commas) and no other, since apt trusts every key in it
download_signing_key() {
  local keys found wanted
  curl -fsSL "$1" -o "$3" || return
  keys="$(gpg --batch --show-keys --with-colons "$3")" || error "$1 is not a signing key" || return
  # The first fingerprint after each primary key; the ones after its subkeys are theirs
  found="$(awk -F: '$1 == "pub" { primary = 1 } $1 == "fpr" && primary { print $10; primary = 0 }' <<< "$keys" | sort)"
  wanted="$(tr ',' '\n' <<< "$2" | sort)"
  [ "$found" = "$wanted" ] || error "The keys at $1 are ${found//$'\n'/,}, not $2. If the vendor announced a new" \
    "key, update packages/repositories.txt; otherwise do not trust it." || return
}

# save_signing_key <URL> <fingerprints> <keyring file>: download a repository's signing key and check it. apt reads a
# .asc file as it is published, but a .gpg file must be a binary keyring, so an armored key saved as .gpg is dearmored
# first. Each command is checked by hand, since add_repository calls this as a condition, where `set -e` does not apply.
save_signing_key() {
  local key status=0
  key="$(mktemp)"
  if ! download_signing_key "$1" "$2" "$key"; then
    status=1
  elif [[ "$3" == *.gpg ]] && grep -q -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' "$key"; then
    sudo gpg --batch --yes --dearmor -o "$3" "$key" || status=1
  else
    sudo install -m 0644 "$key" "$3" || status=1
  fi
  rm -f "$key"
  [ "$status" -eq 0 ] || return 1
  sudo chmod a+r "$3"
}
