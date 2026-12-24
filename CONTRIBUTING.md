# Contributing

How this repository is written, for whoever changes it next. The [README](README.md) says how to use it; this says
how to change it so it stays the way it is, and [docs/how-it-works.md](docs/how-it-works.md) how the scripts work
inside. Claude Code reads this file too, through [`CLAUDE.md`](CLAUDE.md).

## Where a Change Goes

Make the smallest change that fully solves the problem. Before adding a script, option or helper, check whether an
existing one can do it, and remove what the change makes unnecessary.

- **An app** goes in its list in [`packages/`](packages). A tool that needs more than a list entry gets a component
  in [`scripts/components/`](scripts/components): copy one, and read the comment above `COMPONENTS` in
  [`scripts/lib.sh`](scripts/lib.sh) for what it can define.
- **Everything the installer sets up gets a check in `make doctor`** (a component's `on_doctor`), so it is noticed
  when it breaks or is changed by hand (`tests/components.sh` fails a component without one). Everything it
  downloads gets a check in `make sources` (`on_sources`).
- **Removing an app** usually means only deleting it from its list: `make drift` then reports it on the machines
  that still have it, to remove by hand. The installer itself removes an app only when Ubuntu ships it (LibreOffice)
  or when it breaks something this repository installs (Solaar, which stops OpenLogi working); then the component
  purges it in `on_install` and checks in `on_doctor` that it is gone.
- **Undoing what an earlier version set up** goes in [`scripts/migrations.sh`](scripts/migrations.sh).
- **Settings** go in [`gnome/`](gnome) or [`app-settings/`](app-settings) through `make dump`, never by hand.
- **A fix that cannot be automated or checked**, such as for the hardware or the login screen, goes in
  [`docs/troubleshooting.md`](docs/troubleshooting.md).

## Bash

The scripts are bash, formatted with shfmt (its options are in [`.editorconfig`](.editorconfig)), and `make lint`
checks them with shellcheck. When a script needs to parse or build more than a `jq` or `awk` one-liner can handle,
write that part in Python (`python3 -I`), which Ubuntu always has, rather than more bash.

- Scripts start with `set -euo pipefail`. Scripts that run checks (`doctor.sh`, `check-sources.sh`) leave out `-e`,
  so one failed check does not stop the others.
- Fail a function with a message saying what to do: `<condition> || error "install it with: ..." || return`. It
  works with and without `set -e` (see `error` in `scripts/lib/core.sh`).
- **Do not pipe into `grep -q`.** grep stops at the first match, the command writing into it then dies of SIGPIPE,
  and under `pipefail` the whole pipeline fails. Read the output into a variable, then `grep -q ... <<< "$output"`.
  `make lint` rejects the pipe.
- Read what will be saved into a variable before writing it over the saved file, so a command that fails cannot leave
  the saved file empty.
- Download through `download_verified` or `install_deb` in `scripts/lib/downloads.sh`, against a SHA-256, and only
  releases at least `RELEASE_MIN_AGE_DAYS` old. Download an installer script in full before running it.

## Tests

`make lint test` runs before each push (the pre-push hook) and in CI. Each script in [`tests/`](tests) covers one
area, in a temporary home directory and a copy of the repository, never your own. Commands that would reach the
machine or the network (apt, curl, snap, code...) are replaced with a stand-in script put first on `PATH`, which
records how it was called; see [`tests/drift.sh`](tests/drift.sh) for one. A test prints `ok` for each expectation,
or `FAIL` with what it found, and stops.

The stand-ins cannot show that a real install works. `make test-install` does: it installs, installs again and updates
in a new virtual machine, then deletes it. Run it after changing how something is installed or updated. CI runs it every
month.

## Comments and Messages

- Each script starts with a comment saying what it does and why.
- Comments say why, in full sentences: the reason for a choice, or what would go wrong without it. The code says what.
- An error or a failed check tells the user what to run to fix it.
- When a change alters what the README describes, change the README in the same commit.

## Commits

- The subject says what changed, in the imperative, in at most 72 characters.
- The body says why: what was wrong, and how this fixes it.
- Commits to `main` are signed (`make signing`); the pre-push hook and GitHub refuse the others.
- Saved settings: name what changed, e.g. "Save settings: Dash to Panel on the left, G305 at 1600 DPI".
