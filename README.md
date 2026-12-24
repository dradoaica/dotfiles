# Dotfiles

[![CI](https://github.com/dradoaica/dotfiles/actions/workflows/ci.yml/badge.svg)](https://github.com/dradoaica/dotfiles/actions/workflows/ci.yml)
[![Sources](https://github.com/dradoaica/dotfiles/actions/workflows/sources.yml/badge.svg)](https://github.com/dradoaica/dotfiles/actions/workflows/sources.yml)

Scripts and settings for turning a fresh **Ubuntu Desktop 26.04 (minimal installation, amd64)** into a complete
development workstation, and for keeping it that way.

- [Before You Run](#before-you-run)
- [Quick Start](#quick-start)
- [What's Included](#whats-included)
- [How It Is Organised](#how-it-is-organised)
- [Day to Day](#day-to-day)
- [Testing](#testing)
- [Post-Install](#post-install)
- [Troubleshooting](#troubleshooting)
- [Further Reading](#further-reading)
- [License](#license)

## Before You Run

`scripts/install.sh` makes system-wide changes and replaces some of your configuration files. It:

- Targets **Ubuntu 26.04 on amd64 only**, and stops on anything else. Run it as yourself, not with `sudo`: it asks for
  `sudo` where it needs it. It runs a full `apt-get upgrade`, and takes a while.
- Adds third-party APT sources: the PPAs in [`packages/ppas.txt`](packages/ppas.txt) and the repositories in
  [`system/apt/sources.list.d/`](system/apt/sources.list.d), each trusted only with the signing key in its own file.
  [`system/apt/preferences.d/`](system/apt/preferences.d) keeps each to the packages wanted from it, so it cannot
  replace one of Ubuntu's.
- Installs apps from downloads outside Ubuntu and the PPAs (GitHub releases, Docker Desktop, JetBrains Toolbox, nvm
  and the Homebrew installer) only once they are **7 days old** (`RELEASE_MIN_AGE_DAYS` in
  [`scripts/lib.sh`](scripts/lib.sh) says why, and how to change it), each checked against a SHA-256 or fetched at a
  fixed commit. IDplug Classic is pinned to one file by its SHA-256.
- Does **not** hold back what the package managers install: the packages from Ubuntu's archive, the PPAs and the
  repositories, the snaps, the Flatpak apps, Homebrew's formulae and casks (Claude Code, gitleaks, Helm, K9s...), Node
  itself (from nvm), the Rust toolchain (from rustup), gnome-extensions-cli (from PyPI), and the GNOME and VS Code
  extensions are installed and updated as their stores publish them, signed or checked by each store's own means.
- Replaces `~/.bashrc`, `~/.profile`, the Git config and the other files under [`home/`](home) with symlinks into this
  repository, moving the files it replaces to `~/.dotfiles-backup/<timestamp>/`. **The Git config holds the author's
  name and email**: if you are not them, put yours in [`home/git/.config/git/config`](home/git/.config/git/config)
  first, or your commits will carry theirs.
- Overwrites your GNOME settings and extensions with the ones saved in [`gnome/`](gnome), and some app settings with
  the ones in [`app-settings/`](app-settings).
- Removes LibreOffice (the Craft apps replace it) and Solaar (OpenLogi does not work alongside it).
- Enables the Git hooks in [`.githooks/`](.githooks): gitleaks checks each commit for secrets, and `make lint test`
  runs before each push, which also refuses unsigned commits to `main`.

It runs in steps. A step that fails does not stop the others: the failed ones are listed at the end, so you can fix
them and run it again, which is safe. The whole output is saved in `~/.local/state/dotfiles/`. Each script starts with
a comment saying what it does and why; read them before you run it.

## Quick Start

On a fresh machine, one command installs Git if needed, clones this repository to `~/Projects/dotfiles` and runs the
installer ([`scripts/bootstrap.sh`](scripts/bootstrap.sh); set `DOTFILES_DIR` to clone elsewhere):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/dradoaica/dotfiles/main/scripts/bootstrap.sh)
```

Or clone it yourself and run the installer:

```bash
git clone https://github.com/dradoaica/dotfiles.git ~/Projects/dotfiles
cd ~/Projects/dotfiles
bash scripts/install.sh
```

Keep the clone where it is afterwards: the symlinks point into it. When the installer finishes, **log out and back
in** so the new group memberships, fonts and GNOME extensions take effect, then work through
[Post-Install](#post-install).

## What's Included

The lists in [`packages/`](packages) are the full, current list; this is an overview.

- **Development**: Python, Go, Rust (rustup), Java, .NET 10, C/C++ (GCC and Clang), PHP, Ruby and Node.js (nvm); VS
  Code, JetBrains Toolbox, GitKraken, the GitHub CLI and Claude Code.
- **Containers and Kubernetes**: Docker Desktop (not started at login: start it from the app menu, and it opens in
  the tray), MicroK8s (stopped until you run `microk8s start`), Multipass, kubectl, Helm and K9s.
- **Apps**: Chrome and Firefox, media and screenshot tools, CD/DVD burning, a BitTorrent client, backups (Déjà Dup),
  antivirus (ClamAV, scanning on demand), Ulauncher, balenaEtcher, ArtCraft Launcher (for the Craft office and image
  editors) and Steam.
- **Hardware**: OpenLogi for Logitech devices, OpenRazer and Polychromatic for Razer, Galaxy Buds Client, Wayland
  Scroll Factor for touchpad scrolling, and udev rules that let the Rapoo and Keychron web drivers reach their devices.
- **Electronic ID**: IDplug Classic for the Romanian electronic identity card, set up in Chrome and Firefox.
- **GNOME**: the extensions in [`gnome/extensions.txt`](gnome/extensions.txt) (ArcMenu, Dash to Panel, Tiling Shell
  and others), the Inter and JetBrains Mono fonts, and the Bibata, Phinger and Breeze cursors.

Not automated, because they need you to answer prompts: proprietary drivers and commit signing (see
[Post-Install](#post-install)).

## How It Is Organised

| Folder                | What it holds                                                                              |
|-----------------------|--------------------------------------------------------------------------------------------|
| `home/`               | Dotfiles, one folder per program, linked into `~` with GNU Stow.                           |
| `packages/`           | What to install: one list per package manager, and the PPAs.                               |
| `gnome/`              | The saved GNOME extensions and settings (`dconf` dumps).                                   |
| `app-settings/`       | App settings that cannot be symlinked: OpenLogi, Claude Code, default apps, VS Code, Helm. |
| `system/`             | Files for `/etc`, which cannot be symlinked from `home/` (APT repositories, udev rules).   |
| `scripts/`            | The installer and the `make` targets. `lib.sh` holds the settings to change.               |
| `scripts/lib/`        | The helpers the scripts share, one file per topic, loaded by `lib.sh`.                     |
| `scripts/components/` | One script per tool beyond the package lists, such as Docker Desktop or Node.              |
| `tests/`              | Tests for the scripts, which never touch your own settings.                                |
| `docs/`               | How the scripts work, what to do when a step fails, and troubleshooting.                   |

Everything about one tool (installing, updating, checking it) is in its component script, so everything about Docker
Desktop, say, is in [`scripts/components/docker-desktop.sh`](scripts/components/docker-desktop.sh). `COMPONENTS` in
[`scripts/lib.sh`](scripts/lib.sh) lists them in the order they run and describes what a component defines.

How the scripts are written, where a change goes and how it is tested are in [CONTRIBUTING.md](CONTRIBUTING.md).
How they work inside, and what to do when a step fails, is in [docs/how-it-works.md](docs/how-it-works.md).

[`scripts/migrations.sh`](scripts/migrations.sh) undoes what earlier versions set up and the current one no longer
does, so an older machine ends up like a fresh install.

## Day to Day

Run `make` to list every target.

| Command             | What it does                                                                                |
|---------------------|---------------------------------------------------------------------------------------------|
| `make update`       | Updates every package, tool and GNOME extension, cleans up, then runs `make doctor`.        |
| `make firmware`     | Updates the firmware, asking before each update.                                            |
| `make doctor`       | Checks, changing nothing, that the machine is as installed and every setting is saved.      |
| `make dump`         | Saves the current GNOME extensions and settings, and the app settings, into the repository. |
| `make load`         | Applies the saved GNOME and app settings.                                                   |
| `make drift`        | Lists what is installed but not in `packages/`, so a fresh install would miss it.           |
| `make link-status`  | Lists the dotfiles that are not linked, or linked to a file no longer in the repository.    |
| `make link`         | Links the dotfiles, fixing what `make link-status` reports.                                 |
| `make unlink`       | Removes the links and puts back the files they replaced.                                    |
| `make packages`     | Adds the sources and installs everything, the first part of `make install`.                 |
| `make sources`      | Checks that every source and download the installer uses still works.                       |
| `make test-install` | Installs, installs again and updates in a new virtual machine, then deletes it.             |
| `make signing`      | Sets up commit signing (see [Post-Install](#post-install)).                                 |

### Changing the Setup

- **Edit a dotfile** in place, in `~` or in the repository: they are the same file. Commit the change.
- **Track another dotfile** by moving it into the matching folder of `home/` (or a new one), then linking it:

  ```bash
  mkdir -p home/k9s/.config/k9s
  mv ~/.config/k9s/views.yaml home/k9s/.config/k9s/
  bash scripts/link.sh k9s
  ```

- **Install an app** by adding it to the matching list in [`packages/`](packages), then running `make packages`. Run
  `make drift` now and then to catch what you installed by hand; add each one to its list, or to
  [`packages/ignore.txt`](packages/ignore.txt) to stop it being reported.
- **Add a PPA or APT repository** in `packages/ppas.txt` or as a `.sources` file in `system/apt/sources.list.d/`, and
  name the packages wanted from it in `system/apt/preferences.d/`. When a vendor changes its signing key, `apt` refuses
  the repository: compare the new key with what the vendor publishes, then replace the one in the file.
- **Add a tool** that needs more than a package list by copying a script in `scripts/components/`, keeping the actions
  it needs, and adding its name to `COMPONENTS` in `scripts/lib.sh`.
- **Change GNOME or app settings** in their own preferences, then run `make dump`, review `git diff` and commit,
  naming in the message what changed (e.g. "Save settings: Dash to Panel on the left, G305 at 1600 DPI"), so
  `git log` can find it later. `make doctor` reports settings that changed and were not saved. To save another GNOME
  settings folder, add it to [`gnome/dconf-paths.txt`](gnome/dconf-paths.txt); for a key that changes on its own,
  such as a window size, add it to [`gnome/volatile-keys.txt`](gnome/volatile-keys.txt).
- **Add to the shell** in a new file in `home/bash/.bashrc.d/`, not in `.bashrc`, which stays as Ubuntu ships it. For a
  program that prints shell code to load (like `fzf --bash`), use `cached_eval` from `00-cache.sh`, which keeps new
  shells fast. `.profile` loads Homebrew and Node for the GNOME session too.
- **Move to a new Ubuntu release** by changing `TARGET_RELEASE` in [`scripts/lib.sh`](scripts/lib.sh). `make test`
  then names the other places to change (CI's container, the Docker repository and this README). Run `make sources` on
  the new release first: it checks the release it runs on, and lists the PPAs, repositories and downloads that release
  lacks. `bash scripts/packages.sh --simulate` then adds the sources and says which packages it lacks.
  `DOTFILES_ANY_RELEASE=1` lets the installer run on a release other than `TARGET_RELEASE` meanwhile.

### Machine-Specific Settings

Keep anything private or specific to one machine out of the repository, which is public:

- **Shell**: put it in an extra file in `~/.bashrc.d/`, for example `~/.bashrc.d/local.sh`. Every `*.sh` file there is
  loaded, but only the ones in `home/bash/.bashrc.d/` are tracked.
- **Git**: put it in `~/.config/git/config.local` (a work email; `make signing` writes its settings there too). The Git
  config includes it. `git config --global` writes through the symlink into the repository, so use
  `git config --file ~/.config/git/config.local` instead.
- **Claude Code**: only the settings listed in `CLAUDE_SAVED_KEYS` in
  [`scripts/app-settings.sh`](scripts/app-settings.sh) are saved; anything else in `~/.claude/settings.json`, such as
  a token, stays on the machine.

### The Shell

<kbd>Ctrl</kbd>+<kbd>R</kbd> searches the history with [fzf](https://github.com/junegunn/fzf),
<kbd>Ctrl</kbd>+<kbd>T</kbd> inserts a file path and <kbd>Alt</kbd>+<kbd>C</kbd> changes into a directory. ↑ and ↓
search the history for what you have typed, and Tab completion ignores case. The history keeps 100,000 commands in
`~/.local/state/bash/history`, and each command is saved as soon as it runs, so new terminals see it.

## Testing

Three workflows run on GitHub, the first two in an Ubuntu 26.04 container:

- [CI](.github/workflows/ci.yml), on every push to `main` and every pull request, checks what depends only on this
  repository: `make lint`, `make test` (the tests in [`tests/`](tests), each saying at its top what it covers) and
  gitleaks over the whole history.
- [Sources](.github/workflows/sources.yml), every Monday and when `packages/`, the GNOME extensions or the scripts that
  use them change, runs `make sources` and checks that apt can install all of `apt.txt` together. It is kept apart, so
  an outage of an outside server cannot fail a push that changed something else, and the weekly run catches a source
  that broke while nothing here changed.
- [Install](.github/workflows/install.yml), every month, runs `make test-install`: the whole installer, for real, on a
  fresh Ubuntu in a virtual machine, then `make packages` and `make update` on top of it. Run it on your own machine before a change to how things are installed.

The pre-push hook runs `make lint test` too, since `main` is pushed to directly, and refuses unsigned commits to
`main` before GitHub does. How the tests keep away from your own settings is in
[CONTRIBUTING.md](CONTRIBUTING.md#tests). Dependabot keeps the pinned GitHub Actions up to date.

`main` is what [`bootstrap.sh`](scripts/bootstrap.sh) installs from, so a ruleset on GitHub ("Protect main", under
**Settings > Rules**) refuses commits that are not signed (see [Commit Signing](#commit-signing)), force pushes, and
deleting the branch. It does not wait for CI, which would refuse the direct pushes: CI only runs once they are
public. Merge pull requests with **Squash and merge** or a merge commit, which GitHub signs; **Rebase and merge** does
not sign the commits, so the ruleset refuses them.

## Post-Install

### GitHub CLI

Sign in once. The Git config already uses the GitHub CLI's credentials for github.com, so `git push` over HTTPS then
works without a separate token, and you do not need `gh auth setup-git`:

```bash
gh auth login
```

### Commit Signing

Sign your commits and tags with an SSH key, so GitHub shows them as Verified. Run this once on each machine, after
signing in to the GitHub CLI:

```bash
make signing
```

It creates `~/.ssh/id_ed25519` if you do not have one (it asks for a passphrase), asks you in the browser to let the
GitHub CLI manage signing keys, adds the key to your GitHub account as a signing key, and writes the Git settings to
`~/.config/git/config.local`. Git signs through GNOME's SSH agent, which asks for the key's passphrase in a dialog the
first time after you log in, so commits from IDEs are signed too. Running it again skips what is already done.

### Ulauncher Hotkey on Wayland

On Wayland, Ulauncher does not receive its hotkey while some windows are focused (e.g. Terminal or Settings), so it
is bound through GNOME instead. `gnome.sh load` restores this as a custom shortcut (<kbd>Ctrl</kbd>+<kbd>Space</kbd> →
`ulauncher-toggle`), and the linked Ulauncher settings move Ulauncher's own hotkey to
<kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>Super</kbd>+<kbd>F12</kbd>, so the two never both fire. To set it up by hand:

1. In Ulauncher Preferences, set the hotkey to something you will never press.
2. Open **Settings > Keyboard > View and Customize Shortcuts > Custom Shortcuts** and click **Add Shortcut**.
3. Set the command to `ulauncher-toggle`, choose a name and shortcut, then click **Add**.

### Proprietary Drivers

```bash
# Show devices that need drivers and the packages that apply
sudo ubuntu-drivers devices

# Show all driver packages that apply to this system
sudo ubuntu-drivers list

# Install a specific driver: driver[:version][,driver[:version]]
sudo ubuntu-drivers install nvidia-driver-595-open
```

## Troubleshooting

Run `make doctor` first: it says what is not set up as the installer left it, and how to fix it. Fixes for the
problems it cannot see (a Flatpak app that does not start, the electronic ID card in the browsers, the login screen's
monitor layout, screen brightness) are in [docs/troubleshooting.md](docs/troubleshooting.md).

## Further Reading

- [Awesome Dotfiles](https://github.com/webpro/awesome-dotfiles): a curated list of dotfiles articles, tools and
  example repositories.
- [Using GNU Stow to manage your dotfiles](https://brandon.invergo.net/news/2012-05-26-using-gnu-stow-to-manage-your-dotfiles.html):
  the approach this repository uses.
- [conf.d like directories for zsh/bash dotfiles](https://chr4.org/posts/2014-09-10-conf-dot-d-like-directories-for-zsh-slash-bash-dotfiles/):
  the idea behind `~/.bashrc.d/`.
- [Shell startup scripts](https://blog.flowblok.id.au/2013-02/shell-startup-scripts.html): what goes in `.profile`
  versus `.bashrc`.
- [XDG Base Directory](https://wiki.archlinux.org/title/XDG_Base_Directory): why configuration belongs in `~/.config`.

## License

The scripts and configuration in this repository are released under the [MIT License](LICENSE.md).
