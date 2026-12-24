#!/bin/bash
# Check that this machine is still set up the way the installer left it, without changing anything: the checks below,
# then each tool's own in scripts/components/ (their on_doctor). Exits with an error if any check fails.

# No `set -e`: a check that fails must not stop the checks after it
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

# Lets Homebrew's commands (gitleaks) be found below
load_homebrew || true

secrets_hook_enabled() {
  [ "$(git -C "$ROOT_DIR" config --get core.hooksPath)" = .githooks ] \
    || error "enable it with: git -C $ROOT_DIR config core.hooksPath .githooks" || return
  command -v gitleaks > /dev/null || error "gitleaks is not installed: brew install gitleaks" || return
}
commits_signed() {
  if [ "$(git config --global --includes --get commit.gpgsign)" != true ] \
    || [ ! -f "$(git config --global --includes --get user.signingkey)" ]; then
    echo "set it up with: make signing" >&2
    return 1
  fi
}
# The preferences that keep each PPA and repository to the packages listed for it in packages/
sources_pinned() {
  { ppa_preferences | cmp -s - /etc/apt/preferences.d/dotfiles-ppas \
    && repository_preferences | cmp -s - /etc/apt/preferences.d/dotfiles-repositories; } \
    || error "write them with: make packages" || return
}
# Every PPA and repository in packages/ is one apt reads. A release upgrade disables them, and their packages then stay
# installed but stop getting updates, without an error.
sources_enabled() {
  local policy codename ppa name uri suite status=0
  policy="$(apt-cache policy)" || return 1
  codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"
  # apt-cache policy lists each source as "<priority> <URI> <suite>/<component> <architecture> Packages"
  while read -r ppa _; do
    grep -qF " https://ppa.launchpadcontent.net/${ppa#ppa:}/ubuntu $codename/" <<< "$policy" \
      || error "not enabled: $ppa" || status=1
  done < <(read_list ppas.txt)
  while read -r name _ _ _ uri suite _; do
    grep -qF " ${uri%/} ${suite//"{codename}"/$codename}/" <<< "$policy" \
      || error "not enabled: $name ($uri)" || status=1
  done < <(read_list repositories.txt)
  [ "$status" -eq 0 ] || error "add them again with: make packages"
}
apt_installed() { dpkg-query -W -f='${db:Status-Status} ${Package}\n' | awk '$1 == "installed" { print $2 }'; }
extensions_enabled() {
  local enabled uuid
  enabled="$(gnome-extensions list --enabled)"
  while read -r uuid; do
    grep -qxF "$uuid" <<< "$enabled" || error "not enabled: $uuid" || return
  done < <(list_entries "$ROOT_DIR/gnome/extensions.txt")
}

echo "== Dotfiles"
check "every dotfile is linked" bash "$SCRIPT_DIR/link.sh" --check

# After a release upgrade, the repository has to be moved to the new release before a fresh install would work
echo "== Release"
check "this machine runs Ubuntu $TARGET_RELEASE on $TARGET_ARCHITECTURE, which the repository is written for" \
  require_target_release

echo "== Security"
check "GitHub CLI is logged in" gh auth status
check "Git signs commits and tags with an SSH key" commits_signed
check "commits to this repository are checked for secrets first (gitleaks pre-commit hook)" secrets_hook_enabled

echo "== Packages"
check "every package in packages/apt.txt is installed" all_installed apt.txt apt_installed
check "every PPA and repository in packages/ is enabled, so their packages get updates" sources_enabled
check "the PPAs and repositories can only replace the packages listed for them in packages/" sources_pinned

run_components doctor

echo "== GNOME"
check "every extension in gnome/extensions.txt is enabled" extensions_enabled

# Settings changed on this machine and not saved, which a fresh install would not get
echo "== Settings"
check "the GNOME extensions and settings are the ones saved in gnome/" bash "$SCRIPT_DIR/gnome.sh" check
check "the app settings are the ones saved in app-settings/" bash "$SCRIPT_DIR/app-settings.sh" check

finish_checks "Everything checks out"
