#!/bin/bash
# Remove packages, caches and old snap and Flatpak revisions that are no longer needed.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

apt_get autoremove -y
apt_get autoclean -y
# Keep two revisions of each snap and remove the disabled older ones. Read first, so a failed `snap list` stops here
# instead of looking like there is nothing to remove.
sudo snap set system refresh.retain=2
snaps="$(snap list --all)"
while read -r snap revision; do
  # From /dev/null, so sudo and snap cannot read the rest of the list
  sudo snap remove --revision="$revision" "$snap" < /dev/null
done < <(awk 'NR > 1 && $NF ~ /(^|,)disabled(,|$)/ { print $1, $3 }' <<< "$snaps")
sudo flatpak uninstall --unused -y
