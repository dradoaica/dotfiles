# How It Works

The five mechanisms that are not obvious from reading one script, and what to do when a step fails. The
[README](../README.md) says how to use the repository and [CONTRIBUTING.md](../CONTRIBUTING.md) how to change it.

## Components, Steps and Checks

[`scripts/lib.sh`](../scripts/lib.sh) lists the components in `COMPONENTS`. Each is a script in
[`scripts/components/`](../scripts/components) that sets `TITLE`, defines a function for each action it has something to
do for (`on_install`, `on_update`, `on_sources`, `on_doctor`, `on_tracked`) and ends with `component_main "$@"`.

```
packages.sh, update.sh,          run_components <action>         bash node.sh describe → "Node", then its actions
doctor.sh, check-sources.sh ───► (scripts/lib/components.sh) ──► bash node.sh <action> → component_main → on_<action>
```

`run_components` first asks each script what it defines (`describe`), and skips it for the actions it does not.
Then it runs the action in a new bash process, one way or the other:

- **install and update run as a step.** `step` (in [`scripts/lib/core.sh`](../scripts/lib/core.sh)) prints
  `== <title>`, runs the command with `set -e`, and when it fails, prints `!! <title> failed` and adds it to
  `failed_steps` instead of stopping. `finish` lists the failed steps at the end.
- **sources and doctor run checks.** Each `check <description> <command>` prints `ok` or `FAIL`, with the command's
  output indented below a failure, and counts the failures. The component exits with that count, which
  `run_components` adds to the script's own; `finish_checks` fails when it is not zero.

A component that defines `is_installed` is skipped by update when it says the tool is not there, so `make update`
does not install again what you removed.

## Logs

`install.sh`, `packages.sh` and `update.sh` call `start_log <name>` first. It sends everything the script prints
through `tee` into `~/.local/state/dotfiles/<name>-<time>.log`, keeping the 10 newest of each name, and sets
`DOTFILES_LOG`. A script started by one that logs already (`packages.sh` from `install.sh`) sees `DOTFILES_LOG` and
writes into the same log. When the script exits, it waits for `tee` to write the last lines, so the log is complete.

## GNOME Settings

Each file in [`gnome/dconf/`](../gnome/dconf) is the `dconf dump` of one settings folder, named in
[`gnome/dconf-paths.txt`](../gnome/dconf-paths.txt). [`scripts/gnome.sh`](../scripts/gnome.sh):

- **dump** saves each folder, without the keys in [`gnome/volatile-keys.txt`](../gnome/volatile-keys.txt) (runtime
  state such as a window size), and the enabled extensions that do not come with a package.
- **load** first resets the keys that are set on this machine but no longer saved, since `dconf load` only adds and
  changes keys: [`scripts/dconf_dump.py`](../scripts/dconf_dump.py) finds them. Then it loads each file.
- **check** dumps this machine's settings into a temporary copy of `gnome/` and compares it with the saved one.

Dash to Panel keeps some settings per monitor, under the monitor's ID (e.g. `DEL-ABC1234`). They are saved with
`{primary-monitor}` in its place, and load puts the ID of this machine's primary monitor there, asked from GNOME over
D-Bus. Without a GNOME session to ask, load leaves those settings as they are, and says so.

## App Settings

Apps that rewrite their files, or keep machine-specific names in them, are copied rather than linked, by
[`scripts/app-settings.sh`](../scripts/app-settings.sh), which has a `save_<app>` and `load_<app>` for each app in
`APPS`. Each copies in its own way: the OpenLogi config as it is; from Claude Code's settings only the keys in
`CLAUDE_SAVED_KEYS`, with the home folder saved as `{home}`; the default apps as patterns, since JetBrains IDEs put an
ID per installation in theirs; the VS Code extensions and Helm repositories as lists. Its dump, load and check work
like the GNOME ones, and `make doctor` runs both checks.

## Links

[`scripts/link.sh`](../scripts/link.sh) links each folder of [`home/`](../home) into `~` with GNU Stow, file by file
(`--no-folding`), so an app that writes a new file next to a linked one writes it in `~`, not in the repository. A
file it would replace goes to `~/.dotfiles-backup/<time>/` first.

Stow only knows the files that are in the repository, so it cannot remove a link to one that was deleted from it.
link.sh looks for those itself: links in `~` whose target is under `home/` in the repository and does not exist.
`make link` removes them, and `make link-status` and `make doctor` report them.

`make unlink` puts back the newest backup of each file it unlinks, or Ubuntu's own from `/etc/skel` when there is none.

## When a Step Fails

1. **Read the end of the output.** `Done, but these steps failed: ...` names them, and the line after it the log with
   everything the run printed. Search the log for `!!` (a failed step) or `FAIL` (a failed check).
2. **Run the one component again**, alone: `bash scripts/components/<name>.sh install`, or `update`, `doctor` or
   `sources`. The other scripts run alone too: `bash scripts/gnome.sh load`, `bash scripts/link.sh --check`.
3. **Trace it**: `bash -x scripts/components/<name>.sh doctor 2>&1 | less` prints each command as it runs.
4. **A download that waits** prints how old the release is. `RELEASE_MIN_AGE_DAYS=0` installs it now; use it only
   for a release you have reason to trust.
5. **After a fix**, run that area's test alone (`bash tests/<name>.sh`), then `make lint test`.

For problems with the hardware or GNOME itself, see [troubleshooting.md](troubleshooting.md).
