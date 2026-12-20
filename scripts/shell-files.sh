#!/bin/bash
# Print the shell scripts in the repository, for `make lint`: every file that starts with a bash or sh shebang, or
# names its shell for shellcheck in its first two lines (the files in home/bash/.bashrc.d/, which are sourced). A new
# script is linted without being listed anywhere. Ubuntu's own .bashrc has neither, so it is left as Ubuntu ships it.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
find . \( -path ./.git -o -path ./.idea -o -path ./.vscode \) -prune -o -type f -print0 \
  | xargs -0 awk 'FNR == 1 && /^#!.*[\/ ](ba)?sh$/ { print FILENAME; nextfile }
                  FNR <= 2 && /shellcheck shell=/ { print FILENAME; nextfile }
                  FNR > 2 { nextfile }' \
  | sed 's|^\./||' | sort
