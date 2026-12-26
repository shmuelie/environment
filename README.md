# Environment

Cross-platform dotfiles, shell profiles, and tool configurations for Linux/WSL and Windows.

## Repository Layout

Unix packages follow a GNU Stow-compatible layout mirroring `$HOME`:

| Directory | Contents | Target |
| --- | --- | --- |
| `bash/` | `.bashrc`, `.bash_aliases`, `.bash_exports`, `upgrade.sh` | `$HOME` |
| `git/` | `.gitconfig`, `.gitattributes` | `$HOME` |
| `nano/` | `.nanorc` | `$HOME` |
| `tmux/` | `.tmux.conf` | `$HOME` |
| `powershell/` | `Microsoft.PowerShell_profile.ps1`, `Microsoft.PowerShell_prompt.ps1`, `Microsoft.PowerShell_PSReadLineConfig.ps1` | `Split-Path $PROFILE -Parent` |

## Prerequisites & Companion Repositories

- **PowerShell modules** ([`shmuelie/powershell-modules`](https://github.com/shmuelie/powershell-modules)): `Shmuelie.Utilities`, `Shmuelie.Git`, `Shmuelie.DotNet`, and `Shmuelie.VisualStudio` (loaded automatically when installed; the profile falls back gracefully if absent).
- **Bash tooling** ([`shmuelie/bash-scripts`](https://github.com/shmuelie/bash-scripts)): reusable Bash Git, Copilot, and developer helper scripts.
- **Optional PowerShell modules**: `PSReadLine`, `CompletionPredictor`, and `posh-git` (fallback when `Shmuelie.Git` is not installed).
- **tmux**: [TPM (`tmux-plugins/tpm`)](https://github.com/tmux-plugins/tpm) installed under `~/.tmux/plugins/tpm`.
- **nano**: syntax highlighting files under `~/.nano/*.nanorc`.

## Installation

### Linux / WSL / macOS

Using the included idempotent symlink script (no external tools required):

```bash
# Preview planned links
./install.sh --dry-run

# Link all Unix packages (bash, git, nano, tmux), backing up conflicts
./install.sh --backup

# Link a subset of packages
./install.sh --backup bash git
```

Or using [GNU Stow](https://www.gnu.org/software/stow/):

```bash
stow -t ~ bash git nano tmux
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

- **PowerShell**: create an untracked `Microsoft.PowerShell_paths.ps1` beside `$PROFILE` (loaded automatically if present) and set `$env:SOURCE_REPOS` for repository roots.
- **Local files**: any `*.local` file is git-ignored and skipped by the install scripts.

## Validation

GitHub Actions (`.github/workflows/ci.yml`) validates every push and pull request:

- **Bash**: `bash -n` and `shellcheck -s bash`
- **PowerShell**: parser check, pure-ASCII check (Windows PowerShell 5.1 compatibility), and `PSScriptAnalyzer`
- **Config & formatting**: `git config --file git/.gitconfig --list`, LF line endings, and trailing newlines

