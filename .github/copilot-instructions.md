# Copilot Instructions for `shmuelie/environment`

Personal cross-platform environment dotfiles and shell startup configurations (Linux/WSL Bash, tmux, nano, Git, and Windows/cross-platform PowerShell).

## Architecture

### GNU Stow-Compatible Unix Packages
- `bash/`: `.bashrc`, `.bash_aliases`, `.bash_exports`, and `upgrade.sh`. `bash/.bashrc` guards on interactive shells (`case $- in *i*)`), auto-attaches or creates a per-user `tmux` session when outside `$TMUX` and `$vscode`, configures prompt/completion, and sources `~/.bash_aliases` and `~/.bash_exports`.
- `git/`: user-level `.gitconfig` and `.gitattributes` (paired with `core.attributesfile = ~/.gitattributes` and `core.editor = nano`). Distinct from repo-root `.gitattributes`, which governs this repository's own line endings.
- `nano/`: `.nanorc` (expects syntax definitions under `~/.nano/*.nanorc`).
- `tmux/`: `.tmux.conf` targeting `/bin/bash` with `tpm` (`~/.tmux/plugins/tpm/tpm`).

### PowerShell Environment (`powershell/`)
- `powershell/Microsoft.PowerShell_profile.ps1` is the profile entry point:
  1. Exits early when `Test-Interactive` is false (checks `[Environment]::UserInteractive`, `-NonI*`, and `[Console]::IsInputRedirected`).
  2. Ensures `PSReadLine` is loaded and defines the reload-safe global constant `$PSUserRoot`.
  3. Conditionally imports installed modules from `shmuelie/powershell-modules` (`Shmuelie.Utilities`, `Shmuelie.Git`, `Shmuelie.DotNet`, `Shmuelie.VisualStudio`).
  4. Dot-sources `Microsoft.PowerShell_PSReadLineConfig.ps1`, initializes path constants from `$env:SOURCE_REPOS` (`$repos`, `$shmuelie`, `$Paths`), optionally loads untracked `Microsoft.PowerShell_paths.ps1`, initializes VS 2022 (`Set-VS2022`) and optional completions (`chocolateyProfile.psm1`, `posh-vcpkg`), and loads `Microsoft.PowerShell_prompt.ps1`.
- `powershell/Microsoft.PowerShell_prompt.ps1` caches optional command availability at load time, uses `Get-GitStatusSummary` + `Format-GitStatusSegment` from `Shmuelie.Git` (falling back to `posh-git` if present), suppresses `WindowTitle` updates when `$env:COPILOT_CLI` is set, and skips VCS status output inside `$env:TMUX`.

### Installation & Bootstrap
- `install.sh` idempotently symlinks `bash/`, `git/`, `nano/`, and `tmux/` into `$HOME` (matching `stow -t ~ bash git nano tmux`) with `--dry-run` and `--backup`.
- `install.ps1` uses `[CmdletBinding(SupportsShouldProcess)]` (`-WhatIf`/`-Confirm`, `-Copy`, `-Backup`) to link or copy `powershell/` into `$PROFILE`'s directory and `git/` into `$HOME`.

### Relationship to Sibling Repositories
- Reusable CLI and module suites live in `shmuelie/bash-scripts` and `shmuelie/powershell-modules`. Keep this repository focused on dotfiles, shell startup wiring, prompts, and bootstrap scripts rather than duplicating general-purpose helper libraries.

## Key Conventions

- **Interactive-only guards**: Both `bash/.bashrc` and `powershell/Microsoft.PowerShell_profile.ps1` return immediately for non-interactive shells.
- **Guard optional tools and capabilities**: Probe command/module availability with `-ErrorAction Ignore` (PowerShell) or `[ -f ... ]` / `command -v` (Bash). Preserve Windows PowerShell 5.1 compatibility by keeping `.ps1` files pure ASCII (no raw UTF-8 punctuation) and gating newer APIs on `$PSVersionTable.PSVersion`.
- **Reload safety**: Profile and PSReadLine scripts must be safe to dot-source multiple times in the same session (guard `New-Variable -Option Constant` calls).
- **Portability & machine-specific settings**: Keep tracked files free of credentials, private hostnames, and machine-specific paths. Route repo locations through `SOURCE_REPOS` / `$env:SOURCE_REPOS` and keep overrides in untracked `Microsoft.PowerShell_paths.ps1` or `*.local` files.
- **Formatting & line endings**: Follow `.editorconfig` (LF line endings, trailing newline at EOF, 4-space indentation except tabs in `git/.gitconfig`).

## Validation

Run the same checks enforced by `.github/workflows/ci.yml`:
- Bash syntax & lint: `bash -n bash/.bashrc bash/.bash_aliases bash/.bash_exports bash/upgrade.sh install.sh && shellcheck -s bash bash/.bashrc bash/.bash_aliases bash/.bash_exports bash/upgrade.sh install.sh`
- PowerShell parse & lint: `Invoke-ScriptAnalyzer -Path powershell -Recurse -Severity Error, Warning` and `Invoke-ScriptAnalyzer -Path install.ps1 -Severity Error, Warning`
- Git config syntax: `git config --file git/.gitconfig --list`
