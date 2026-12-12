# shellcheck shell=bash
# Comparing the saved GNOME and app settings with this machine's. Loaded by scripts/lib.sh: source that, not this file.

# --- Saved settings ---------------------------------------------------------------------------------------------------

# replace <text> <replacement>: copy stdin to stdout with every <text> replaced, both taken literally
replace() {
  local text
  # The x keeps the newlines at the end, which $(...) would drop
  text="$(
    cat
    printf x
  )"
  text="${text%x}"
  printf '%s' "${text//"$1"/"$2"}"
}

# differences <saved folder> <folder>: print what differs between the saved files and the same files as they are
# on this machine now, as a diff without the lines around each change; fails when there are differences
differences() {
  local changes links
  links="$(mktemp -d)"
  # Through links, so the diff names the files saved/... and now/... instead of by their full paths
  ln -s "$1" "$links/saved"
  ln -s "$2" "$links/now"
  if changes="$(cd "$links" && diff -r -U0 saved now)"; then
    rm -rf "$links"
    return 0
  fi
  rm -rf "$links"
  # Without the command diff prints for each file, and the time after each file name
  sed -E '/^diff /d; s/^((---|\+\+\+) [^\t]*)\t.*/\1/' <<< "$changes"
  echo "Save these changes with \`make dump\`, or undo them with \`make load\`" >&2
  return 1
}
