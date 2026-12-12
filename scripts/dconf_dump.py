"""Read the dumps `dconf dump <folder>` prints, for scripts/gnome.sh.

A dump lists the keys of the folder under [/], and those of each folder below it under [<folder below>]:

    [/]
    show-apps=true

    [panel]
    position='LEFT'

Usage, with the dump of <folder> (e.g. /org/gnome/mutter/) on stdin:
    dconf_dump.py without-volatile <folder> <volatile keys file>
        print the dump without the keys listed in the file (gnome/volatile-keys.txt), runtime state such as a
        window size rather than a preference
    dconf_dump.py stale <folder> <saved dump> <volatile keys file>
        print the keys set in the dump that the saved dump no longer has, leaving out the volatile ones, relative to
        <folder> (e.g. panel/position): what `gnome.sh load` resets
"""

import sys


def keys(lines):
    """Yield (index, key relative to the dumped folder) for each key line of a dump."""
    section = "/"
    for index, line in enumerate(lines):
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
        elif "=" in line:
            key = line.split("=", 1)[0]
            yield index, key if section == "/" else f"{section}/{key}"


def volatile_keys(path):
    """The full key paths listed in a volatile keys file, without its comments and blank lines."""
    with open(path) as file:
        return {line.split("#", 1)[0].strip() for line in file} - {""}


def main(command, folder, *files):
    dump = sys.stdin.read().splitlines()
    volatile = volatile_keys(files[-1])
    if command == "without-volatile":
        skip = {index for index, key in keys(dump) if folder + key in volatile}
        for index, line in enumerate(dump):
            if index not in skip:
                print(line)
    elif command == "stale":
        with open(files[0]) as file:
            saved = {key for _, key in keys(file.read().splitlines())}
        for key in sorted({key for _, key in keys(dump)} - saved):
            if folder + key not in volatile:
                print(key)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    if len(sys.argv) not in (4, 5):
        sys.exit(__doc__)
    main(*sys.argv[1:])
