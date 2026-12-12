# shellcheck shell=bash
# Running the components in scripts/components/, listed in COMPONENTS in scripts/lib.sh. Loaded by scripts/lib.sh:
# source that, not this file.

# --- Components -------------------------------------------------------------------------------------------------------

# run_components <action>: run that action of every component that has one. install and update run as steps; sources
# and doctor add the component's failed checks to failed_checks. A component listed but missing counts as a failure.
run_components() {
  local action="$1" name file description title status
  for name in "${COMPONENTS[@]}"; do
    file="$COMPONENTS_DIR/$name.sh"
    # Its title, then the actions it defines
    if ! description="$(bash "$file" describe 2>&1)"; then
      echo "!! Component $name failed to describe itself: $description" >&2
      failed_steps+=("$name")
      failed_checks=$((failed_checks + 1))
      continue
    fi
    title="$(head -1 <<< "$description")"
    grep -qx "$action" <<< "$(tail -n +2 <<< "$description")" || continue
    case "$action" in
      install | update) step "$title" bash "$file" "$action" ;;
      sources | doctor)
        echo "== $title"
        status=0
        bash "$file" "$action" || status=$?
        failed_checks=$((failed_checks + status))
        ;;
      *) bash "$file" "$action" ;;
    esac
  done
}

# component_main <action>: what every component script ends with: run its on_<action> function. sources and doctor
# run without `set -e`, as doctor.sh does, so a command that fails cannot stop the checks after it, and exit with the
# number of checks that failed, up to 255: exit codes wrap around at 256, which would turn 256 failures into success.
# `describe` prints TITLE, then the actions the script defines, one per line.
component_main() {
  local action actions="${COMPONENT_ACTIONS[*]}"
  case "${1:-}" in
    describe)
      [ -n "${TITLE:-}" ] || die "$0 sets no TITLE"
      echo "$TITLE"
      for action in "${COMPONENT_ACTIONS[@]}"; do
        ! declare -F "on_$action" > /dev/null || echo "$action"
      done
      exit 0
      ;;
    install | update | sources | doctor | tracked) ;;
    *) die "Usage: $(basename "$0") ${actions// /|}" ;;
  esac
  declare -F "on_$1" > /dev/null || exit 0
  case "$1" in
    update)
      if declare -F is_installed > /dev/null && ! is_installed; then
        echo "$TITLE is not installed, skipping"
        exit 0
      fi
      ;;
    sources | doctor)
      set +e
      "on_$1"
      exit "$((failed_checks > 255 ? 255 : failed_checks))"
      ;;
  esac
  "on_$1"
}
