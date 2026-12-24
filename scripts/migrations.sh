#!/bin/bash
# Undo what earlier versions of the installer set up and the current one no longer does, so a machine set up by one of
# them ends up like a fresh install. packages.sh runs this before it adds the sources. Each migration does nothing on a
# machine that never had what it removes, so it is safe to run again. Delete a migration once every machine you use
# has run it (with `make packages`, or `bash scripts/migrations.sh` on its own).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

# Add each as a dated block that does nothing on a machine without what it removes, like this one.

# 2026-12-24: ClamTk scans without the ClamAV daemon, so the daemon, which was only installed to be turned off, is not
# installed any more. Cleanup then removes what only it needed.
if deb_installed clamav-daemon; then
  apt_get purge -y clamav-daemon
fi

# 2026-12-24: the signing keys are in the .sources files in system/apt/, which the next step installs, not in keyrings
sudo rm -f /etc/apt/keyrings/docker.asc /etc/apt/keyrings/githubcli-archive-keyring.gpg
