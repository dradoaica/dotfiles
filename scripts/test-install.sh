#!/bin/bash
# Run the whole installer on a fresh Ubuntu, in a new virtual machine that is deleted at the end: the tests in tests/
# replace apt, snap and the downloads with stand-ins, so only this shows that a real install works from start to
# finish. Then run packages.sh again and update.sh, which find everything already there, as on a machine in use. It
# installs this working copy, with the changes that are not committed yet. Needs Multipass, about 40 GB of
# disk and a fast connection, and takes long. CI runs it every month (.github/workflows/install.yml).
# Usage: test-install.sh [--keep]
#   --keep  keep the virtual machine, to look into a failure: multipass shell dotfiles-install-test

# The $... in single quotes are for the shell in the virtual machine
# shellcheck disable=SC2016

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

VM=dotfiles-install-test
# Steps that cannot work without someone at the machine: GnuPG asks for the new key's passphrase in a dialog, and
# doctor, which update.sh runs last, fails the checks below
EXPECTED_FAILURES=("Docker credentials" Doctor)
# Those of doctor that need that key, a GitHub login, commit signing, a GNOME session or apps that were opened once
EXPECTED_CHECKS=(
  "GitHub CLI is logged in"
  "Git signs commits and tags with an SSH key"
  "the GPG key Docker Desktop stores credentials with has a passphrase"
  "the GPG key Docker Desktop stores credentials with never expires"
  "every extension in gnome/extensions.txt is enabled"
  "the GNOME extensions and settings are the ones saved in gnome/"
  "the app settings are the ones saved in app-settings/"
)

keep=false
case "${1:-}" in
  --keep) keep=true ;;
  "") ;;
  *) die "Usage: $(basename "$0") [--keep]" ;;
esac

command -v multipass > /dev/null || die "Multipass is not installed; install it with: sudo snap install multipass"
! multipass info "$VM" > /dev/null 2>&1 \
  || die "The virtual machine $VM is still there from an earlier run; delete it with: multipass delete --purge $VM"

work="$(mktemp -d)"
cleanup() {
  rm -rf "$work"
  if [ "$keep" = true ]; then
    echo "Kept the virtual machine. Open it with \`multipass shell $VM\`, delete it with \`multipass delete --purge $VM\`"
  else
    multipass delete --purge "$VM" 2> /dev/null || true
  fi
}
trap cleanup EXIT

# in_vm <script>: run a bash script in the virtual machine, as its user, in a login session. What it reads and prints
# goes through pipes, here and below: the Multipass snap may not open files in /tmp, even ones it is handed.
in_vm() { timeout 120 multipass exec "$VM" -- bash -lc "$1" < /dev/null 2>&1 | cat; }

# copy_to_vm <file> <command>: run a command in the virtual machine with the file as its input
copy_to_vm() {
  # shellcheck disable=SC2002 # not < "$1": see in_vm
  cat "$1" | timeout 300 multipass exec "$VM" -- bash -c "$2" 2>&1 | cat
}

# in_vm_long <name> <script>: the same for one that takes long, printing its output as it comes. It runs detached, with
# its output in ~/<name>.log and its exit status in ~/<name>.status, and is asked about again and again: a service that
# an install starts can hold on to the output, and `multipass exec` would then wait for it forever.
LONG_TIMEOUT=7200
in_vm_long() {
  local name="$1" printed=0 status="" deadline=$((SECONDS + LONG_TIMEOUT))
  printf '%s\n' "$2" > "$work/$name.sh"
  copy_to_vm "$work/$name.sh" "cat > ~/$name.sh" || return
  in_vm "setsid bash -lc 'bash -l ~/$name.sh; echo \$? > ~/$name.status' > ~/$name.log 2>&1 < /dev/null &" || return
  while [ -z "$status" ]; do
    [ "$SECONDS" -lt "$deadline" ] || error "$name did not finish in $((LONG_TIMEOUT / 60)) minutes" || return
    sleep 10
    # The status first, so the output read after it is complete. A call that fails is made again.
    status="$(in_vm "cat ~/$name.status 2> /dev/null || true")" || status=""
    [[ "$status" =~ ^[0-9]+$ ]] || status=""
    in_vm "tail -c +$((printed + 1)) ~/$name.log" > "$work/new" || continue
    cat "$work/new"
    printed=$((printed + $(stat -c %s "$work/new")))
  done
  return "$status"
}

echo "== A new virtual machine with Ubuntu $TARGET_RELEASE"
multipass launch "$TARGET_RELEASE" --name "$VM" --cpus 4 --memory 8G --disk 40G --timeout 900 | cat
in_vm 'timeout 100 cloud-init status --wait > /dev/null || true'
# Multipass offers the server image. The installer expects the minimal desktop; Xvfb stands in for its screen.
in_vm_long desktop 'set -e
export DEBIAN_FRONTEND=noninteractive
sudo -E apt-get -qq update
sudo -E apt-get -qq install -y ubuntu-desktop-minimal xvfb > /dev/null
sudo loginctl enable-linger "$USER"'

echo "== Copying the repository"
# What Git tracks or would, as it is now; a deleted file is still listed until the deletion is committed
git -C "$ROOT_DIR" ls-files -z --cached --others --exclude-standard \
  | (cd "$ROOT_DIR" && while IFS= read -r -d '' file; do [ ! -e "$file" ] || printf '%s\0' "$file"; done) \
  | tar -C "$ROOT_DIR" --null -T - -cf "$work/repo.tar"
copy_to_vm "$work/repo.tar" 'mkdir -p ~/Projects/dotfiles && tar -xf - -C ~/Projects/dotfiles \
  && git -C ~/Projects/dotfiles init --quiet'

# In this order: packages.sh and update.sh find what install.sh left
RUNS=(install packages update)
for run in "${RUNS[@]}"; do
  echo "== Running $run.sh"
  # The newest releases, not the ones a week old: Docker only offers its newest build, which may be younger than that.
  # Its failures are read from its output below.
  in_vm_long "$run" "cd ~/Projects/dotfiles && RELEASE_MIN_AGE_DAYS=0 xvfb-run -a bash scripts/$run.sh" 2>&1 \
    | tee "$work/$run.log" || true
done

echo "== Results"
for run in "${RUNS[@]}"; do
  # step prints "!! <name> failed" for each step that failed, in the scripts install.sh runs too
  mapfile -t failed < <(sed -nE 's/^!! (.*) failed \(exit code [0-9]+\)$/\1/p' "$work/$run.log" | sort -u)
  for name in "${failed[@]}"; do
    # Packages fails when any step in it does, and those are listed themselves
    [ "$name" != Packages ] || continue
    if [[ " ${EXPECTED_FAILURES[*]/#/|} " == *"|$name "* ]]; then
      echo "ok    $run.sh: $name failed, as expected without anyone at the machine"
    else
      check "$run.sh: $name" error "failed; see its output above"
    fi
  done
  check "$run.sh ran to the end" grep -E '^(Done\.|Done, but these steps failed)' "$work/$run.log"
done
while read -r name; do
  check "update.sh: $name" error "doctor failed it; see its output above"
done < <(sed -n 's/^FAIL  //p' "$work/update.log" | grep -vxF "$(printf '%s\n' "${EXPECTED_CHECKS[@]}")")
check "every dotfile is linked" in_vm 'cd ~/Projects/dotfiles && bash scripts/link.sh --check'
check "every package in packages/apt.txt is installed" in_vm 'cd ~/Projects/dotfiles && . scripts/lib.sh
  status=0
  for name in $(read_list apt.txt); do deb_installed "$name" || error "not installed: $name" || status=1; done
  exit "$status"'
check "a new shell starts without errors" in_vm '
  errors="$(bash -ic true 2>&1 | grep -vE "job control|terminal process group" || true)"
  [ -z "$errors" ] || { echo "$errors"; exit 1; }'

finish_checks "Installing, installing again and updating work on a fresh Ubuntu $TARGET_RELEASE"
