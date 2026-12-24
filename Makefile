# Shortcuts for the scripts in scripts/. Run `make` to list them.

SHELL := /bin/bash
# Every shell script in the repository, found by its shebang (see scripts/shell-files.sh)
SCRIPTS = $(shell bash scripts/shell-files.sh)

.DEFAULT_GOAL := help
.PHONY: help install update packages link unlink link-status doctor extensions load dump lint test \
	test-install sources drift signing firmware

help: ## List the available targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-12s %s\n", $$1, $$2}'

install: ## Set up everything: packages, links, GNOME extensions and settings
	bash scripts/install.sh

update: ## Update everything the installer set up, then run doctor
	bash scripts/update.sh

firmware: ## Update the firmware, asking before each update (not part of make update)
	bash scripts/firmware.sh

packages: ## Add the repositories and install the packages
	bash scripts/packages.sh

link: ## Symlink the dotfiles in home/ into ~ (backs up replaced files)
	bash scripts/link.sh

unlink: ## Remove the symlinks, putting back the files they replaced
	bash scripts/link.sh --unlink

link-status: ## Report dotfiles that are not linked (make doctor checks this and everything else)
	bash scripts/link.sh --check

doctor: ## Check that this machine is still set up the way the installer left it
	bash scripts/doctor.sh

extensions: ## Install the GNOME extensions in gnome/extensions.txt
	bash scripts/gnome.sh extensions

load: ## Apply the GNOME settings and app settings saved in gnome/ and app-settings/
	bash scripts/gnome.sh load
	bash scripts/app-settings.sh load

dump: ## Save the current GNOME extensions, GNOME settings and app settings into the repository
	bash scripts/gnome.sh dump
	bash scripts/app-settings.sh dump
	bash scripts/drift.sh

drift: ## Report what is installed but not listed in packages/
	bash scripts/drift.sh

sources: ## Check that the PPAs, repositories and downloads the installer uses still work
	bash scripts/check-sources.sh

signing: ## Sign Git commits and tags with an SSH key (creates it and adds it to GitHub)
	bash scripts/git-signing.sh

lint: ## Run shellcheck and shfmt on the scripts, and check them for the pitfalls in CONTRIBUTING.md
	@shellcheck $(SCRIPTS)
	@# shfmt takes its options from .editorconfig. .profile is left in the layout Ubuntu ships it in.
	@shfmt --diff $(filter-out home/bash/.profile,$(SCRIPTS))
	@# Under pipefail, a pipe into `grep -q` can fail: grep stops at the first match, and what writes into it dies
	@! grep -nE '\|[[:space:]]*grep[[:space:]]+-[[:alnum:]]*q' $(SCRIPTS) \
		|| { echo "Pipes into grep -q can fail under pipefail; grep a variable instead (CONTRIBUTING.md)" >&2; exit 1; }

test: ## Run the tests in tests/, which use a private home directory and settings database
	@for test in tests/*.sh; do echo "== $$test"; bash "$$test" || exit 1; done

test-install: ## Run the whole installer in a new virtual machine, then delete it (takes long)
	bash scripts/test-install.sh
