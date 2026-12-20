#!/bin/bash
# nvm, and the newest Node of NODE_MAJOR as the default for new shells (home/bash/.bashrc.d/nvm.sh puts it on PATH).
# nvm comes from its newest release that is at least RELEASE_MIN_AGE_DAYS old (see lib.sh). Updating keeps the global
# npm packages and removes the older releases of NODE_MAJOR; other major versions stay.
# shellcheck disable=SC2034 # read by component_main in lib/components.sh
TITLE="Node"

set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

# The Node major version to keep up to date. To move to another one, change it here and run `make update`.
NODE_MAJOR=24
export NVM_DIR="$HOME/.nvm"

load_nvm() {
  # nvm is not written for `set -u`
  set +u
  . "$NVM_DIR/nvm.sh"
}

# Print the commit of the newest nvm release that is old enough. The release's date does not change when its tag is
# moved to another commit after it is published, so the commit must be old enough too. A commit's date is written by
# whoever makes it, so this stops a tag moved to a new commit, unless that commit's date was forged as well.
nvm_commit() {
  local release tag commit
  release="$(github_release nvm-sh/nvm)" || return 1
  tag="$(jq -r '.tag_name // empty' <<< "$release")"
  [ -n "$tag" ] || error "Found no nvm release that is at least $RELEASE_MIN_AGE_DAYS days old" || return
  commit="$(github_api "repos/nvm-sh/nvm/commits/$tag")" || return 1
  jq -e --argjson cutoff "$(release_cutoff)" '(.commit.committer.date | fromdateiso8601) <= $cutoff' <<< "$commit" \
    > /dev/null || error "nvm $tag points at commit $(jq -r '.sha' <<< "$commit"), made on" \
    "$(jq -r '.commit.committer.date' <<< "$commit"), less than $RELEASE_MIN_AGE_DAYS days ago: the tag may have been" \
    "moved since the release. Check https://github.com/nvm-sh/nvm/releases/tag/$tag" || return
  jq -r '.sha' <<< "$commit"
}

on_install() {
  local commit
  commit="$(nvm_commit)"
  # Downloaded in full before it runs, so a failed or cut-short download stops here instead of running part of it.
  # The installer and the nvm it checks out (NVM_INSTALL_VERSION) both come from that commit, not from the tag, which
  # could be moved in between. PROFILE=/dev/null stops the installer editing ~/.bashrc, since
  # home/bash/.bashrc.d/nvm.sh loads nvm instead. On a machine that has nvm, this updates it.
  local installer
  installer="$(curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$commit/install.sh")"
  NVM_INSTALL_VERSION="$commit" PROFILE=/dev/null bash -c "$installer"
  load_nvm
  nvm install "$NODE_MAJOR"
  nvm alias default "$NODE_MAJOR"
}

is_installed() { [ -s "$NVM_DIR/nvm.sh" ]; }

on_update() {
  # nvm is a Git checkout: move it forward to its newest release tag that is old enough, never back
  local tags newest_tag
  git -C "$NVM_DIR" fetch --tags --quiet
  tags="$(git -C "$NVM_DIR" for-each-ref --sort=-creatordate --format='%(creatordate:unix) %(refname:short)' \
    'refs/tags/v[0-9]*')"
  newest_tag="$(awk -v cutoff="$(release_cutoff)" '$1 <= cutoff { print $2; exit }' <<< "$tags")"
  if [ -n "$newest_tag" ] && git -C "$NVM_DIR" merge-base --is-ancestor HEAD "$newest_tag"; then
    git -C "$NVM_DIR" -c advice.detachedHead=false checkout --quiet "$newest_tag"
  fi
  load_nvm
  local current latest version
  current="$(nvm version default)"
  latest="$(nvm version-remote "$NODE_MAJOR")"
  if [ "$current" = "$latest" ]; then
    # nvm refuses to reinstall packages from the version it is installing, so there is nothing to do
    echo "Node $current is up to date"
  elif [ "$current" = N/A ]; then
    nvm install "$NODE_MAJOR"
  else
    # Carry over the global npm packages
    nvm install "$NODE_MAJOR" --reinstall-packages-from=default
  fi
  nvm alias default "$NODE_MAJOR"
  # nvm refuses to remove the active version, which a parent shell's PATH can make one of the old ones, so switch to
  # the newest first
  nvm use --silent "$latest"
  for version in "$NVM_DIR/versions/node/v$NODE_MAJOR".*; do
    version="${version##*/}"
    [ "$version" = "$latest" ] || nvm uninstall "$version"
  done
}

installer_found() {
  local commit
  commit="$(nvm_commit)" || return 1
  url_exists "https://raw.githubusercontent.com/nvm-sh/nvm/$commit/install.sh" || return 1
  echo "commit $commit"
}

on_sources() {
  check "the nvm installer, at the commit of the release it would install" installer_found
}

default_is_node_major() {
  [ -s "$NVM_DIR/nvm.sh" ] || error "nvm is not installed; install it with: make packages" || return
  local default
  default="$(cat "$NVM_DIR/alias/default" 2> /dev/null)"
  [ "$default" = "$NODE_MAJOR" ] || error "the default is ${default:-not set}; set it with: make update" || return
}

# What the GNOME session and the apps it starts get: a login shell that is not interactive, which finds Node through
# .profile. Started with none of this shell's environment, which may already have Node on PATH.
login_shell_finds_node() {
  local version
  version="$(env -i HOME="$HOME" USER="$USER" bash -lc 'node --version' 2>&1)" \
    || error "a login shell finds no node: $version" || return
  [[ "$version" == "v$NODE_MAJOR."* ]] || error "a login shell runs Node $version" || return
}

on_doctor() {
  check "nvm is installed, with Node $NODE_MAJOR as the default" default_is_node_major
  check "login shells, as the GNOME session starts, find Node $NODE_MAJOR" login_shell_finds_node
}

component_main "$@"
