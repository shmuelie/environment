# Copilot Instructions for `shmuelie/environment`

Personal cross-platform environment dotfiles and shell startup configurations (Linux/WSL Bash, tmux, nano, Git, and Windows/cross-platform PowerShell).

## Architecture

### GNU Stow-Compatible Unix Packages
- `bash/`: `.bashrc`, `.bash_aliases`, `.bash_exports`, `.inputrc`, `.profile` (POSIX `sh`-compatible), and `upgrade.sh`. `bash/.bashrc` guards on interactive shells (`case $- in *i*)`), TTY-checks `exec tmux`, normalizes `TERM=tmux-256color`, clears OSC 9;4 progress bars via an idempotent `PROMPT_COMMAND` hook, and conditionally sources `~/.bash_aliases`, `~/.bash_exports` (which loads `~/.bash_exports.local`), Cargo, NVM, and `shmuelie/bash-scripts` (checking `$SOURCE_REPOS/shmuelie/bash-scripts/main`, falling back to `~/.local/share/bash-scripts`).
- `git/`: user-level `.gitconfig` (with `[include] path = ~/.gitconfig.local`) and `.gitattributes`. Distinct from repo-root `.gitattributes`, which governs this repository's own line endings.
- `nano/`: `.nanorc` (expects syntax definitions under `~/.nano/*.nanorc`).
- `tmux/`: `.tmux.conf` targeting `/bin/bash` with `tmux-256color`, single-quoted `RGB`/`Smulx`/`progressbar`/`hyperlinks` overrides, OSC 9;4 tab progress indicators, portable `tmux-tui` popup, and guarded `tpm`.
- `gh/`: `.config/gh/config.yml` (default Unix package; non-secret CLI defaults only — never track `hosts.yml`).
- `htop/` and `mc/`: opt-in TUI packages (`.config/htop/htoprc`, `.config/mc/ini` with `auto_save_setup=false`).

### PowerShell Environment (`powershell/`)
- `powershell/Microsoft.PowerShell_profile.ps1` is the profile entry point:
  1. Exits early when `Test-Interactive` is false (checks `[Environment]::UserInteractive`, `-NonI*`, and `[Console]::IsInputRedirected`).
  2. Ensures `PSReadLine` is loaded and defines the reload-safe global constant `$PSUserRoot`.
  3. On PowerShell 7.4+ Core, conditionally imports installed modules from `shmuelie/powershell-modules` (`Shmuelie.Utilities`, `Shmuelie.Git`, `Shmuelie.DotNet`, `Shmuelie.VisualStudio`, `Shmuelie.Dsc`).
  4. Dot-sources `Microsoft.PowerShell_PSReadLineConfig.ps1`, initializes path constants from `$env:SOURCE_REPOS` (`$repos`, `$shmuelie`, `$Paths`), optionally loads untracked `Microsoft.PowerShell_paths.ps1`, initializes Visual Studio via `Shmuelie.VisualStudio\Set-VS<year>` honoring `Start-DevShell` handoff variables (`VSDEV_VERSION`, `VSDEV_CHANNEL`, `VSDEV_ARCH`, `VSDEV_HOSTARCH`), loads optional completions (`chocolateyProfile.psm1`, `posh-vcpkg`), and loads `Microsoft.PowerShell_prompt.ps1`.
- `powershell/Microsoft.PowerShell_prompt.ps1` caches optional command availability at load time, delegates elapsed-time formatting to `Format-Duration` (with fallback), emits validated Windows Terminal `OSC 9;9` CWD sequences on Windows, uses `Get-GitStatusSummary` + `Format-GitStatusSegment` from `Shmuelie.Git` (falling back to `posh-git` if present), suppresses `WindowTitle` updates when `$env:COPILOT_CLI` is set, and skips VCS status output inside `$env:TMUX`.

### Installation & Bootstrap
- `install.sh` idempotently symlinks default Unix packages (`bash`, `git`, `nano`, `tmux`, `gh`) and optional packages (`htop`, `mc`) into `$HOME` (matching `stow -t ~ ...`) with `--target`, `--dry-run`, and `--backup`, plus `--emit-dev-setup` to emit a resolved v1 `dev-setup` JSON combining `dev-setup.json` with literal dotfile symlink resources.
- `dev-setup.json` declares portable v1 resources (`copilotMarketplace`, `copilotPlugin`, `uvTool`) for `shmuelie/bash-scripts`'s `dev-setup check|apply` (no literal host paths).
- `dsc/dev-setup.dsc.yaml` (zero-arg) and `dsc/modules.dsc.yaml` (parameterized `modulePath`) provide matching `Shmuelie.Dsc` v3 configurations; CI enforces 1:1 parity between `dev-setup.json` and `dsc/dev-setup.dsc.yaml`.
- `install.ps1` uses `[CmdletBinding(SupportsShouldProcess)]` (`-WhatIf`/`-Confirm`, `-Copy`, `-Backup`) to link or copy `powershell/` into `$PROFILE`'s directory and `git/` into `$HOME`, plus `-EmitDscConfig` to emit a resolved `Shmuelie.Dsc/SymbolicLinkList` YAML document.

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
- Bash/sh syntax & lint: `bash -n bash/.bashrc bash/.bash_aliases bash/.bash_exports bash/upgrade.sh install.sh && shellcheck -s bash bash/.bashrc bash/.bash_aliases bash/.bash_exports bash/upgrade.sh install.sh && sh -n bash/.profile && shellcheck -s sh bash/.profile`
- PowerShell parse & lint: `Invoke-ScriptAnalyzer -Path powershell -Recurse -Severity Error, Warning` and `Invoke-ScriptAnalyzer -Path install.ps1 -Severity Error, Warning`
- Git config syntax: `git config --file git/.gitconfig --list`
