# Environment

Cross-platform dotfiles, shell profiles, and tool configurations for Linux/WSL and Windows.

## Repository Layout

Unix packages follow a GNU Stow-compatible layout mirroring `$HOME`:

| Directory | Contents | Target | Notes |
| --- | --- | --- | --- |
| `bash/` | `.bashrc`, `.bash_aliases`, `.bash_exports`, `.inputrc`, `.profile`, `upgrade.sh` | `$HOME` | Default Unix package |
| `git/` | `.gitconfig`, `.gitattributes` | `$HOME` | Default package |
| `nano/` | `.nanorc` | `$HOME` | Default Unix package |
| `tmux/` | `.tmux.conf` | `$HOME` | Default Unix package |
| `gh/` | `.config/gh/config.yml` | `$HOME` | Default Unix package (non-secret CLI prefs; never `hosts.yml`) |
| `htop/` | `.config/htop/htoprc` | `$HOME` | Opt-in (`htop` rewrites `htoprc` on UI settings changes) |
| `mc/` | `.config/mc/ini` | `$HOME` | Opt-in (`auto_save_setup=false`) |
| `powershell/` | `Microsoft.PowerShell_profile.ps1`, `Microsoft.PowerShell_prompt.ps1`, `Microsoft.PowerShell_PSReadLineConfig.ps1` | `Split-Path $PROFILE -Parent` | PowerShell package |

## Prerequisites & Companion Repositories

- **PowerShell modules** ([`shmuelie/powershell-modules`](https://github.com/shmuelie/powershell-modules)): `Shmuelie.Utilities`, `Shmuelie.Git`, `Shmuelie.DotNet`, and `Shmuelie.VisualStudio` (loaded automatically when installed; the profile falls back gracefully if absent).
- **Bash tooling** ([`shmuelie/bash-scripts`](https://github.com/shmuelie/bash-scripts)): reusable Bash Git, Copilot, and developer helper scripts (discovered automatically by `bash/.bashrc` and `bash/upgrade.sh` under `$SOURCE_REPOS/shmuelie/bash-scripts/main`, falling back to `~/.local/share/bash-scripts`).
- **Optional PowerShell modules**: `PSReadLine`, `CompletionPredictor`, and `posh-git` (fallback when `Shmuelie.Git` is not installed).
- **tmux**: [TPM (`tmux-plugins/tpm`)](https://github.com/tmux-plugins/tpm) installed under `~/.tmux/plugins/tpm` (guarded in `tmux/.tmux.conf` if not yet installed); optional `tmux-tui` on `PATH` or `$HOME/go/bin/tmux-tui` for the `prefix + O` popup.
- **nano**: `nano/.nanorc` includes syntax definitions from `~/.nano/*.nanorc`. Populate `~/.nano/` using [`scopatz/nanorc`](https://github.com/scopatz/nanorc) or by symlinking system definitions from `/usr/share/nano/*.nanorc`.

## Installation

### Linux / WSL / macOS

Using the included idempotent symlink script (no external tools required):

```bash
# Preview planned links for default packages (bash, git, nano, tmux, gh)
./install.sh --dry-run

# Link default Unix packages, backing up conflicts
./install.sh --backup

# Also install optional TUI configs (htop, mc)
./install.sh --backup htop mc
```

Or using [GNU Stow](https://www.gnu.org/software/stow/):

```bash
stow -t ~ bash git nano tmux gh
# Optional:
stow -t ~ htop mc
```

### Declarative Tool & Plugin Setup (`dev-setup`)

If [`shmuelie/bash-scripts`](https://github.com/shmuelie/bash-scripts) is installed, `dev-setup.json` declares standard Copilot marketplaces, Copilot plugins, and `uv` tools for `dev-setup`:

```bash
# Check tool/plugin state
dev-setup check dev-setup.json

# Preview or apply tool/plugin setup
dev-setup apply --dry-run dev-setup.json
dev-setup apply dev-setup.json

# Emit a combined manifest including resolved dotfile symlinks for $HOME
./install.sh --emit-dev-setup > /tmp/dev-setup.resolved.json
dev-setup check /tmp/dev-setup.resolved.json
```

### Windows / PowerShell

```powershell
# Preview planned links
./install.ps1 -WhatIf

# Link PowerShell profile and Git configs, backing up conflicts
./install.ps1 -Backup

# Copy instead of symlinking (when Developer Mode / elevation is unavailable)
./install.ps1 -Copy -Backup
```

## Machine-Specific Overrides

Keep host-specific paths, credentials, and environment variables out of tracked files:

- **Git**: `git/.gitconfig` includes `~/.gitconfig.local`. Put per-machine `[user]` identity there, and run `gh auth setup-git` if you use GitHub CLI for HTTPS git credentials.
- **Bash**: `bash/.bash_exports` sources `~/.bash_exports.local` when present (for host-specific variables such as `DISPLAY`).
- **PowerShell**: create an untracked `Microsoft.PowerShell_paths.ps1` beside `$PROFILE` (loaded automatically if present) and set `$env:SOURCE_REPOS` for repository roots.
- **Local files**: any `*.local` file is git-ignored and skipped by the install scripts.

## Linux Upgrade Script (`bash/upgrade.sh`)

Run `~/upgrade.sh` (or `./bash/upgrade.sh`) to refresh `shmuelie/bash-scripts`, update installed ecosystems (APT, `zfleet`, `package-update` when available — covering `npm`, `pip`, `dotnet`, `uv`, `vscode`, and `psresource` — with built-in `npm`/`pip3` fallback, `rustup`/`cargo`, Copilot CLI + `copilot-plugin update --all`), and update any cloned from-source release worktrees:

```bash
./bash/upgrade.sh --help
./bash/upgrade.sh --system-only
./bash/upgrade.sh --helpers-only
./bash/upgrade.sh --sources-only [PROJECT]
```

Optional environment overrides: `SOURCE_REPOS` (default `$HOME/sources/repos`), `COPILOT_UPDATE_CHANNEL` (default stable; e.g. `prerelease`), and `UPGRADE_CMAKE` (default `cmake`).

## Validation

GitHub Actions (`.github/workflows/ci.yml`) validates every push and pull request:

- **Bash**: `bash -n` and `shellcheck -s bash`
- **PowerShell**: parser check, pure-ASCII check (Windows PowerShell 5.1 compatibility), and `PSScriptAnalyzer`
- **Config & formatting**: `git config --file git/.gitconfig --list`, LF line endings, and trailing newlines

