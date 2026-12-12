#!/bin/bash
# Wayland Scroll Factor's settings: slower touchpad scrolling, from the next login. The app itself comes from
# packages/github-debs.txt; remove this component too if you remove it from there.
# shellcheck disable=SC2034 # read by component_main in lib/components.sh
TITLE="Wayland Scroll Factor"

set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

# The factors it applies, for scrolling (both directions) and for pinching (zoom and rotate); 1 leaves them as they are
SCROLL_FACTOR=0.30
PINCH_FACTOR=1.00

on_install() {
  wsf set --scroll-vertical "$SCROLL_FACTOR" --scroll-horizontal "$SCROLL_FACTOR" \
    --pinch-zoom "$PINCH_FACTOR" --pinch-rotate "$PINCH_FACTOR"
  wsf enable
}

enabled() {
  local status
  status="$(wsf status --json)" || return 1
  jq -e '.enabled' <<< "$status" > /dev/null || error "not enabled; enable it with: wsf enable" || return
}

factors_applied() {
  local factors
  factors="$(wsf get --json)" || return 1
  jq -e --argjson scroll "$SCROLL_FACTOR" --argjson pinch "$PINCH_FACTOR" '
    .scroll_vertical_factor == $scroll and .scroll_horizontal_factor == $scroll
      and .pinch_zoom_factor == $pinch and .pinch_rotate_factor == $pinch' <<< "$factors" > /dev/null \
    || error "the factors are $factors; set them again with \`make packages\`" || return
}

on_doctor() {
  check "Wayland Scroll Factor is enabled" enabled
  check "Wayland Scroll Factor scrolls at $SCROLL_FACTOR and pinches at $PINCH_FACTOR" factors_applied
}

component_main "$@"
