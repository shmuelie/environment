# Copilot Instructions for `shmuelie/environment`

Personal cross-platform environment dotfiles and shell startup configurations (Linux/WSL Bash, tmux, nano, Git, and Windows/cross-platform PowerShell).

## Architecture

### GNU Stow-Compatible Unix Packages
- `bash/`: `.bashrc`, `.bash_aliases`, `.bash_exports`, `.inputrc`, `.profile` (POSIX `sh`-compatible), and `upgrade.sh`. `bash/.bashrc` guards on interactive shells (`case $- in *i*)`), TTY-checks `exec tmux`, normalizes `TERM=tmux-256color`, clears OSC 9;4 progress bars via an idempotent `PROMPT_COMMAND` hook, and conditionally sources `~/.bash_aliases`, `~/.bash_exports` (which loads `~/.bash_exports.local`), Cargo, NVM, and `shmuelie/bash-scripts` (checking `$SOURCE_REPOS/shmuelie/bash-scripts/main`, falling back to `~/.local/share/bash-scripts`).
- `git/`: user-level `.gitconfig` (with `[include] path = ~/.gitconfig.local`) and `.gitattributes`. Distinct from repo-root `.gitattributes`, which governs this repository's own line endings.
- `nano/`: `.nanorc` (expects syntax definitions under `~/.nano/*.nanorc`).
- `tmux/`: `.tmux.conf` targeting `/bin/bash` with `tmux-256color`, single-quoted `RGB`/`Smulx`/`progressbar`/`hyperlinks` overrides, OSC 9;4 tab progress indicators, portable `tmux-tui` popup, `tmux-resurrect` + `tmux-continuum` reboot session preservation (with guarded `@resurrect-hook-post-save-layout` calling `tmux-resurrect-copilot-save`), and guarded `tpm`.
- `systemd/`: portable Linux systemd templates (`tmux@.service`, `tmux-resurrect-shutdown@.service`) and `tmux-graceful-stop` helper (kept outside `tmux/` so `install.sh` / `stow -t ~ tmux` does not link system units into `$HOME`).
- `gh/`: `.config/gh/config.yml` (default Unix package; non-secret CLI defaults only — never track `hosts.yml`).
- `htop/` and `mc/`: opt-in TUI packages (`.config/htop/htoprc`, `.config/mc/ini` with `auto_save_setup=false`).

### PowerShell Environment (`powershell/`)
- `powershell/Test-SshSession.ps1` and `powershell/Test-Interactive.ps1` are standalone `-NoProfile`-safe helpers (`Test-SshSession`, `Assert-CanElevate`, `Clear-StaleSshWtmuxEnvironment`, and `Test-Interactive [-HostUI]`).
- `powershell/Import-EnvironmentProfile.ps1` is the composable profile core:
  1. Anchors non-`AllScope` `$global:PSEnvironmentRoot` (symlink-resolved) and `$global:PSUserRoot` (preserving pre-anchored downstream values).
  2. Exposes `$global:IsSshSession` and clears leaked SSH `WTMUX` state via `Clear-StaleSshWtmuxEnvironment`.
  3. On PowerShell 7.4+ Core, conditionally imports installed `Shmuelie.*` modules in canonical order (`Shmuelie.Utilities`, `Shmuelie.DotNet`, `Shmuelie.PackageManagement`, `Shmuelie.Git`, `Shmuelie.Copilot`, `Shmuelie.DevTunnel`, `Shmuelie.Node`, `Shmuelie.Tui`, `Shmuelie.VisualStudio`, `Shmuelie.WinRT`, `Shmuelie.Windows`, `Shmuelie.Dsc`), optionally enforcing minimum versions and actionable warnings via `-MinimumModuleVersions` / `$EnvironmentMinimumModuleVersions` and `-ModuleRemediationHint` / `$EnvironmentModuleRemediationHint`.
  4. Populates `$global:WTProfile` on local Windows Terminal sessions, loads `Microsoft.PowerShell_aliases.ps1` (guarded shortcuts for optional `Shmuelie.*` commands) and `Microsoft.PowerShell_PSReadLineConfig.ps1` (`IOException`-safe options plus native/cached completions for `dotnet`, `winget`, `uv`, `dotnet-suggest`, Chocolatey, and `vcpkg`), sets UTF-8 console/Out-File defaults and `$global:MaximumHistoryCount = 10000`, initializes `$repos`/`$shmuelie` and optional `Microsoft.PowerShell_paths.ps1`, loads `Microsoft.PowerShell_prompt.ps1`, and enables `$PSStyle.Progress.UseOSCIndicator` on PS 7.2+ unless SSH with `TERM=dumb`.
- `powershell/Microsoft.PowerShell_profile.ps1` is the standalone profile entry point: exits early when `Test-Interactive` is false, loads `PSReadLine`, dot-sources `Import-EnvironmentProfile.ps1`, provides `Set-ProfileVsEnvironment` (honoring `VSDEV_VERSION`/`VSDEV_CHANNEL`/`VSDEV_ARCH`/`VSDEV_HOSTARCH` and `none`/`skip`/`0` opt-out, setting non-`AllScope` `$global:CppSdkIncludes`), defines non-`AllScope` `$global:Paths`, and optionally dot-sources `Microsoft.PowerShell_profile.local.ps1`.
- `powershell/Microsoft.PowerShell_prompt.ps1` exposes extensible `Write-EnvironmentPrompt` (`-RepoDisplayNameResolver`, `-ShowChangeCountsResolver`, `-ExtraRightStatusSegments`; invoked by default `prompt`), caches optional command availability at load time, syncs `WorktreePredictor` CWD, renders `[HOST] ` over SSH, delegates elapsed-time formatting to `Format-Duration` (with fallback), guards Windows Terminal `OSC 9;9` against SSH leakage, wraps `RawUI` calls, moves Git + >3s duration to per-session `wtmux` status options when `Test-WtmuxStatusBarOwner` is `$true` (keeping popup shells inline), suppresses `WindowTitle` updates when `$env:COPILOT_CLI` is set, and skips inline VCS status inside `$env:TMUX`.
- `powershell/wtmux-statusbar.ps1`, `powershell/Start-WtmuxProfile.ps1`, `powershell/Start-WtmuxPopup.ps1`, and opt-in `wtmux/.wtmux.conf` provide portable Windows [`wtmux`](https://github.com/shmuelie/windows-tmux) support (ANSI-to-wtmux status-bar markup with `#`/`%` escaping, mutex-serialized atomic cross-process status deduplication, per-tab launcher with fallback, and status-isolated `-NoProfile` popup bootstrap).
- `copilot/` (`copilot-statusline.cmd`, `copilot-statusline.ps1`, and vendored PS 5.1-safe `copilot-statusline.GitStatusSummary.ps1`) is an opt-in Copilot CLI custom status line package installed into `~/.copilot/` via `./install.ps1 -Packages copilot`, supporting per-session `~/.copilot/statusline-cwd/<session_id>` overrides, generic large-repo hooks (`COPILOT_STATUSLINE_PARENT_NAME_REPOS` / `~/.copilot/statusline.local.ps1`), customizable segment colors (`$CopilotStatuslineColors` / `Get-CopilotStatuslineColors` / `COPILOT_STATUSLINE_COLOR_*`), fault-isolated segments, and `wtmux` status-bar push.

### Installation & Bootstrap
- `.configurations/` provides repo-contributor DSC v3 configurations installing local CI validation prerequisites (`Bash`, `shellcheck`, `jq`, `git`, `gh`, `python3`/`pyyaml`, `pwsh`/`PSScriptAnalyzer`, `dsc`, and `shmuelie-dsc-fs`/`shmuelie-dsc-devtools`): `.configurations/configuration.dsc.yaml` (Windows, WinGet Configuration auto-discovery) and `.configurations/linux.dsc.yaml` (Debian/Ubuntu `DSC.PackageManagement/Apt`).
- `install.sh` idempotently symlinks default Unix packages (`bash`, `git`, `nano`, `tmux`, `gh`) and optional packages (`htop`, `mc`) into `$HOME` (matching `stow -t ~ ...`) with `--target`, `--dry-run`, and `--backup`, plus `--emit-dsc` to emit a resolved DSC v3 `Shmuelie.Dsc.FileSystem/SymbolicLink` manifest (`--emit-dev-setup` and `dev-setup.json` are deprecated; CI no longer enforces 1:1 parity).
- `dsc/` provides user-scoped, non-elevated Microsoft DSC v3 configurations targeting native [`shmuelie/Shmuelie.Dsc`](https://github.com/shmuelie/Shmuelie.Dsc) NativeAOT tools (`shmuelie-dsc-fs`, `shmuelie-dsc-devtools`, `shmuelie-dsc-store`): `dsc/dev-setup.dsc.yaml` (shared Copilot marketplaces/plugins, `uv` tools, and `gh` CLI preferences/aliases), `dsc/linux.dsc.yaml` and `dsc/windows.dsc.yaml` (parameterized dotfile symlinks composing `dev-setup.dsc.yaml` via `Microsoft.DSC/Include`), `dsc/modules.dsc.yaml` (parameterized `modulePath` save via `Microsoft.DSC.Transitional/PowerShellScript`), and OS-level workstation configs `dsc/workstation-linux.dsc.yaml` (Debian/Ubuntu `DSC.PackageManagement/Apt` + `uv`, composing `linux.dsc.yaml`) and `dsc/workstation-windows.dsc.yaml` (`Microsoft.WinGet/Package`, `Microsoft.Windows.Developer/*`, `Shmuelie.Dsc.Store/AppUpdates`, composing `windows.dsc.yaml`) with explicit elevation boundaries.
- `install.ps1` uses `[CmdletBinding(SupportsShouldProcess)]` (`-WhatIf`/`-Confirm`, `-Copy`, `-Backup`) to link or copy `powershell/` into `$PROFILE`'s directory and `git/` into `$HOME`, plus `-EmitDscConfig` to emit a resolved `Shmuelie.Dsc.FileSystem/SymbolicLink` DSC v3 YAML document.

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
