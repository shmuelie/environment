---
title: Unix Packages & Upgrade Script
description: Bash, Git, nano, tmux with systemd reboot preservation, GitHub CLI, optional TUI configs, and bash/upgrade.sh.
---

# Unix Packages & Upgrade Script

All default Unix packages (`bash`, `git`, `nano`, `tmux`, `gh`) and opt-in TUI packages (`htop`, `mc`) follow a GNU Stow-compatible layout targeting `$HOME`.

## Bash (`bash/`)

- **`.bashrc`** — guards on interactive shells (`case $- in *i*)`), TTY-checks `exec tmux`, normalizes `TERM=tmux-256color`, clears OSC 9;4 progress bars via an idempotent `PROMPT_COMMAND` hook, and conditionally sources `~/.bash_aliases`, `~/.bash_exports`, Cargo, NVM, and [`shmuelie/bash-scripts`](https://github.com/shmuelie/bash-scripts) (checking `$SOURCE_REPOS/shmuelie/bash-scripts/main`, falling back to `~/.local/share/bash-scripts`).
- **`.profile`** — POSIX `sh`-compatible login profile.
- **`.bash_exports`** — portable environment exports that also source `~/.bash_exports.local` when present.
- **`.bash_aliases`** and **`.inputrc`** — interactive shell aliases and Readline bindings.

## Git (`git/`)

- **`.gitconfig`** — portable Git defaults that include `~/.gitconfig.local` for machine-specific `[user]` identity and credentials (run `gh auth setup-git` for HTTPS credentials via GitHub CLI).
- **`.gitattributes`** — user-level attributes file (separate from this repository's root `.gitattributes`).

## nano (`nano/`)

`nano/.nanorc` configures editor behavior and color settings and uses a single glob directive:

```text
include "~/.nano/*.nanorc"
```

Because GNU nano reports startup errors when an `include` glob matches zero files, the `nano/` package also ships a comment-only placeholder at `nano/.nano/00-empty.nanorc` (installed automatically by `install.sh`, `stow -t ~ nano`, and `dsc/linux.dsc.yaml`). Add extra syntax definitions under `~/.nano/` using [`scopatz/nanorc`](https://github.com/scopatz/nanorc) or by symlinking `/usr/share/nano/*.nanorc`.

## tmux & reboot preservation (`tmux/`, `systemd/`)

`tmux/.tmux.conf` targets `/bin/bash` with `tmux-256color`, single-quoted `RGB`/`Smulx`/`progressbar`/`hyperlinks` terminal overrides, OSC 9;4 tab progress indicators, a portable `prefix + O` popup for `tmux-tui` (`PATH` or `$HOME/go/bin/tmux-tui`), and guarded [TPM (`tmux-plugins/tpm`)](https://github.com/tmux-plugins/tpm) integration.

After installing TPM into `~/.tmux/plugins/tpm`, press `prefix + I` to install:

- `tmux-prefix-highlight`
- `tmux-resurrect` (pane scrollback capture, `vim`/`nvim` session strategy, TUI restore allowlist, and a guarded `@resurrect-hook-post-save-layout` hook for `tmux-resurrect-copilot-save`)
- `tmux-continuum` (`@continuum-restore 'on'`, `@continuum-save-interval '0'` for shutdown-only and manual `prefix + Ctrl-s` saves)

### Portable Linux `systemd` units (`systemd/`)

Keep `systemd/` outside `tmux/` so `install.sh` / `stow -t ~ tmux` never links system units into `$HOME`. Install the templates to automatically save and restore tmux sessions across reboots:

```bash
sudo install -m 0755 systemd/tmux-graceful-stop /usr/local/bin/tmux-graceful-stop
sudo install -m 0644 systemd/tmux@.service systemd/tmux-resurrect-shutdown@.service /etc/systemd/system/
sudo systemctl daemon-reload

# Enable boot-time tmux server + pre-reboot save for the current user
sudo systemctl enable --now "tmux@${USER}.service"

# Also enable shutdown fallback for ad-hoc tmux servers started outside tmux@.service
sudo systemctl enable --now "tmux-resurrect-shutdown@${USER}.service"
```

## GitHub CLI & opt-in TUI configs (`gh/`, `htop/`, `mc/`)

- **`gh/.config/gh/config.yml`** — non-secret CLI defaults only (never tracks `hosts.yml`).
- **`htop/.config/htop/htoprc`** — opt-in because `htop` rewrites `htoprc` on UI settings changes.
- **`mc/.config/mc/ini`** — opt-in with `auto_save_setup=false`.

## Linux upgrade script (`bash/upgrade.sh`)

Run `~/upgrade.sh` (or `./bash/upgrade.sh`) to refresh `shmuelie/bash-scripts`, update installed ecosystems (APT, `zfleet`, `package-update` when available — covering `npm`, `pip`, `dotnet`, `uv`, `vscode`, and `psresource` — with built-in `npm`/`pip3` fallback, `rustup`/`cargo`, and Copilot CLI + `copilot-plugin update --all`), and update cloned from-source release worktrees:

```bash
./bash/upgrade.sh --help
./bash/upgrade.sh --system-only
./bash/upgrade.sh --helpers-only
./bash/upgrade.sh --sources-only [PROJECT]
```

Optional environment overrides: `SOURCE_REPOS` (default `$HOME/sources/repos`), `COPILOT_UPDATE_CHANNEL` (default stable, e.g. `prerelease`), and `UPGRADE_CMAKE` (default `cmake`).
