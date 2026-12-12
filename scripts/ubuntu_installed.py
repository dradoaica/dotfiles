"""Print, of the APT packages named on stdin (one per line), the ones Ubuntu installed itself, for scripts/drift.sh.

Ubuntu installed a package itself when it is one of these:
- essential, or of priority required or important, and from Ubuntu's archive (a third-party package can claim any
  priority)
- a dependency or recommendation of one of Ubuntu's metapackages that is installed, such as ubuntu-desktop-minimal

Usage: apt-mark showmanual | ubuntu_installed.py
"""

import re
import subprocess
import sys

METAPACKAGES = {"ubuntu-minimal", "ubuntu-standard", "ubuntu-desktop", "ubuntu-desktop-minimal",
                "ubuntu-restricted-addons"}


def run(*command, ok=(0,)):
    """The lines a command prints; fails when it exits with a status not in `ok`."""
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode not in ok:
        sys.exit(f"{' '.join(command)} failed (exit status {result.returncode}): {result.stderr.strip()}")
    return result.stdout.splitlines()


def from_ubuntu_archive(packages):
    """The packages that Ubuntu's archive provides, read from `apt-cache policy`."""
    if not packages:
        return set()
    found, package = set(), None
    for line in run("apt-cache", "policy", *sorted(packages)):
        if line and not line.startswith(" "):
            package = line.rstrip(":")
        elif re.search(r"(archive|security|ports)\.ubuntu\.com", line):
            found.add(package)
    return found


def essential_or_important(manual):
    """The packages among `manual` that are essential, or of priority required or important."""
    found = set()
    for line in run("dpkg-query", "-W", "-f=${Package} ${Priority} ${Essential}\\n"):
        package, priority, essential = (line.split() + ["", ""])[:3]
        if package in manual and (priority in ("required", "important") or essential == "yes"):
            found.add(package)
    return found


def installed_metapackages():
    """The metapackages of Ubuntu itself that are installed."""
    # dpkg-query exits with 1 when no package matches
    lines = run("dpkg-query", "-W", "-f=${db:Status-Status} ${Package}\\n", "ubuntu-*", ok=(0, 1))
    return {line.split()[1] for line in lines if line.startswith("installed ") and line.split()[1] in METAPACKAGES}


def metapackage_dependencies(metapackages):
    """What the metapackages depend on or recommend."""
    if not metapackages:
        return set()
    lines = run("apt-cache", "depends", "--no-pre-depends", "--no-suggests", "--no-conflicts", "--no-breaks",
                "--no-replaces", "--no-enhances", *sorted(metapackages))
    # "  Depends: gnome-shell", "  Recommends: <virtual-package>", or "  |Depends: foo" for one of alternatives
    matches = (re.match(r"\s*\|?(?:Depends|Recommends): (\S+)", line) for line in lines)
    return {match.group(1).strip("<>") for match in matches if match}


def main():
    manual = {line.strip() for line in sys.stdin if line.strip()}
    ubuntu = from_ubuntu_archive(essential_or_important(manual)) | metapackage_dependencies(installed_metapackages())
    for package in sorted(ubuntu):
        print(package)


if __name__ == "__main__":
    main()
