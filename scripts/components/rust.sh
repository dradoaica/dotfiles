#!/bin/bash
# The stable Rust toolchain, installed with rustup (a snap, from packages/snap.txt).
# shellcheck disable=SC2034 # read by component_main in lib/components.sh
TITLE="Rust"

set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

on_install() {
  rustup install stable
}

is_installed() { command -v rustup > /dev/null; }

on_update() {
  rustup update
}

# What on_install leaves: the stable toolchain, which rustup makes the default when there is none yet
stable_installed() {
  local toolchains
  toolchains="$(rustup toolchain list)" || return 1
  grep -q '^stable-' <<< "$toolchains" || error "install it with: rustup install stable" || return
  rustup default > /dev/null || error "set the default with: rustup default stable" || return
}

on_doctor() {
  check "the stable Rust toolchain is installed, and a toolchain is the default" stable_installed
}

component_main "$@"
