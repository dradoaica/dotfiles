# shellcheck shell=bash
# Errors, the release check, the lists in packages/, checks, steps and logs. Loaded by scripts/lib.sh: source that,
# not this file.

# --- Errors -----------------------------------------------------------------------------------------------------------

# error <message>: print the message to stderr and fail. In a function, `<condition> || error "..." || return` fails
# the function with the message, with or without `set -e` (inside `check`, it is off).
error() {
  echo "$*" >&2
  return 1
}

# die <message>: print the message to stderr and exit with an error
die() {
  echo "$*" >&2
  exit 1
}

# --- The Ubuntu release -----------------------------------------------------------------------------------------------

# require_target_release: fail, saying why, unless this machine runs the release and architecture above, so the
# installer does not add sources made for another release. Set DOTFILES_ANY_RELEASE=1 to go on anyway, while
# preparing the move to a new release. OS_RELEASE_FILE stands in for /etc/os-release in the tests.
require_target_release() {
  local release architecture
  # shellcheck source=/dev/null
  release="$(. "${OS_RELEASE_FILE:-/etc/os-release}" && echo "${ID:-} ${VERSION_ID:-}")"
  architecture="$(dpkg --print-architecture)"
  [ "$release $architecture" != "ubuntu $TARGET_RELEASE $TARGET_ARCHITECTURE" ] || return 0
  if [ "${DOTFILES_ANY_RELEASE:-}" = 1 ]; then
    echo "Going on with $release on $architecture, though this repository is written for Ubuntu $TARGET_RELEASE" \
      "on $TARGET_ARCHITECTURE (DOTFILES_ANY_RELEASE=1)" >&2
    return 0
  fi
  error "This is $release on $architecture, but this repository is written for Ubuntu $TARGET_RELEASE on" \
    "$TARGET_ARCHITECTURE. To move it to this release, see \"Move to a new Ubuntu release\" in the README; set" \
    "DOTFILES_ANY_RELEASE=1 to go on anyway."
}

# require_not_root: fail unless the script runs as the user it sets up. Run with sudo, it would link the dotfiles into
# /root and install nvm, Homebrew and the user's settings for root; it calls sudo itself where it needs to.
require_not_root() {
  [ "$(id -u)" -ne 0 ] || error "Run this as the user to set up, not as root or with sudo: it asks for sudo itself" \
    "where it needs to."
}

# --- Lists in packages/ -----------------------------------------------------------------------------------------------

# list_entries <file>: print the entries of a list, without comments and blank lines. A list with no entries left is
# not an error (grep fails with 1 when it prints nothing), but a file that cannot be read is.
list_entries() {
  { grep -vE '^[[:space:]]*(#|$)' "$1" || [ $? -eq 1 ]; } | sed -E 's/[[:space:]]+#.*$//'
}

# Print the entries of a list in packages/
read_list() {
  list_entries "$ROOT_DIR/packages/$1"
}

# install_each <list in packages/> <command...>: run the command once for each entry of the list, with the words of
# the entry after it (an entry can carry options, such as `code --classic`). Carries on past an entry that fails, and
# fails at the end, naming them.
install_each() {
  local list="$1" entry words missing=()
  shift
  while read -r entry; do
    read -r -a words <<< "$entry"
    # From /dev/null, so the command cannot read the rest of the list
    "$@" "${words[@]}" < /dev/null || missing+=("$entry")
  done < <(read_list "$list")
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "Could not install: ${missing[*]}" >&2
    return 1
  fi
}

# Put Homebrew on PATH for this script; fails if it is not installed
load_homebrew() {
  # Homebrew 7 asks before `brew install` and `brew upgrade` by default; scripts must not stop for that.
  # (Older versions ignore the variable, but would reject a --yes flag.)
  export HOMEBREW_NO_ASK=1
  # The shell that started this script may have loaded it already
  ! command -v brew > /dev/null || return 0
  local brew
  for brew in /home/linuxbrew/.linuxbrew/bin/brew ~/.linuxbrew/bin/brew; do
    if [ -x "$brew" ]; then
      eval "$("$brew" shellenv)"
      return 0
    fi
  done
  return 1
}

# --- Checks -----------------------------------------------------------------------------------------------------------

failed_checks=0
# check <description> <command...>: run the command quietly and print "ok" or "FAIL" for it, with the command's
# output indented below a failure so it says why. Count failures in failed_checks instead of stopping, so every
# check runs.
check() {
  local description="$1" output
  shift
  if output="$("$@" 2>&1)"; then
    echo "ok    $description"
  else
    echo "FAIL  $description"
    [ -z "$output" ] || echo "        ${output//$'\n'/$'\n'        }"
    failed_checks=$((failed_checks + 1))
  fi
}

# all_installed <list in packages/> <command printing what is installed>: every entry of the list must be among
# them. The first word of an entry is its name, without the options before it or the tap it comes from.
all_installed() {
  local list="$1" installed_names name status=0
  shift
  installed_names="$("$@")" || return 1
  while read -r name; do
    grep -qxF "$name" <<< "$installed_names" || {
      echo "not installed: $name" >&2
      status=1
    }
  done < <(read_list "$list" | sed -E 's/^--[a-z]+[[:space:]]+//' | awk '{ print $1 }' | sed 's|.*/||')
  return "$status"
}

# finish_checks <message>: print the message, or how many checks failed and exit with an error
finish_checks() {
  if [ "$failed_checks" -gt 0 ]; then
    die "$failed_checks check(s) failed"
  fi
  echo "$1"
}

# --- Steps and logs ---------------------------------------------------------------------------------------------------

failed_steps=()
# step <name> <function>: run a step in a subshell with `set -e` in force (it would be ignored if the step
# ran as an `if` or `||` condition), and remember it if it fails instead of stopping
step() {
  local name="$1" status
  shift
  echo "== $name"
  set +e
  (
    set -e
    "$@"
  )
  status=$?
  set -e
  if [ "$status" -ne 0 ]; then
    echo "!! $name failed (exit code $status)" >&2
    failed_steps+=("$name")
  fi
}

# start_log <name>: also write everything the script prints to ~/.local/state/dotfiles/<name>-<time>.log, so the
# errors of a long run can still be read after they scroll away. A script started by one that already logs, like
# packages.sh by install.sh, writes to the same log. Keeps the 10 newest logs of each name.
log_started=false
start_log() {
  [ -z "${DOTFILES_LOG:-}" ] || return 0
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
  install -d -m 0700 "$dir"
  find "$dir" -maxdepth 1 -name "$1-*.log" -printf '%f\n' | sort -r | tail -n +10 | sed "s|^|$dir/|" \
    | xargs -r rm -f --
  DOTFILES_LOG="$dir/$1-$(date +%Y%m%d-%H%M%S).log"
  export DOTFILES_LOG
  exec > >(tee -a "$DOTFILES_LOG") 2>&1
  log_pid=$!
  log_started=true
  # Wait for tee to write the last lines, so the log is complete and the prompt does not come back before them
  trap 'exec >&- 2>&-; wait "$log_pid"' EXIT
}

# finish <message>: print the message, or list the failed steps and exit with an error
finish() {
  if [ "${#failed_steps[@]}" -gt 0 ]; then
    echo "Done, but these steps failed: ${failed_steps[*]}. Scroll up for their errors." >&2
    [ "$log_started" = false ] || echo "The whole output is saved in $DOTFILES_LOG" >&2
    exit 1
  fi
  echo "$1"
  [ "$log_started" = false ] || echo "The whole output is saved in $DOTFILES_LOG"
}
