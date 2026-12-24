# .profile also loads this file, possibly from sh, so it is checked as sh; dash and bash both have `local`
# shellcheck shell=sh disable=SC3043
# cached_eval <name> <program> <command...>: load the output of a command that prints shell code (like
# `brew shellenv` or `fzf --bash`), cached in ~/.cache/bashrc/<name>.sh instead of run in every new shell.
# The cache gets the modification time of the program, and is rebuilt when they differ. Newer than the cache would not
# do: packages keep the time a program was built, so an upgrade can bring one older than the cache. Loaded first (00-).
cached_eval() {
  local name="$1" program cache
  program="$(command -v "$2")" || return 0
  shift 2
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/bashrc/$name.sh"
  if [ ! -s "$cache" ] || [ "$program" -nt "$cache" ] || [ "$program" -ot "$cache" ]; then
    mkdir -p "${cache%/*}"
    if ! "$@" > "$cache.tmp" 2> /dev/null; then
      rm -f "$cache.tmp"
      return 0
    fi
    touch -r "$program" "$cache.tmp"
    mv "$cache.tmp" "$cache"
  fi
  # shellcheck source=/dev/null
  . "$cache"
}
