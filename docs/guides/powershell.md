---
title: PowerShell & wtmux
description: Composable PowerShell profile core, extensible prompt, PSReadLine completions, SSH helpers, and portable Windows wtmux integration.
---

# PowerShell & wtmux

All scripts under `powershell/` are pure ASCII, reload-safe (safe to dot-source repeatedly in one session), and compatible with both Windows PowerShell 5.1 and PowerShell 7.4+ Core.

## Profile architecture (`powershell/`)

| Script | Role |
| --- | --- |
| `Test-SshSession.ps1` | `-NoProfile`-safe helpers: `Test-SshSession`, `Assert-CanElevate`, and `Clear-StaleSshWtmuxEnvironment` |
| `Test-Interactive.ps1` | `-NoProfile`-safe `Test-Interactive [-HostUI]` guard |
| `Import-EnvironmentProfile.ps1` | Composable profile core (module loading, aliases, PSReadLine, UTF-8 defaults, paths, prompt, OSC progress) |
| `Microsoft.PowerShell_profile.ps1` | Standalone entry point: exits early for non-interactive hosts, dot-sources `Import-EnvironmentProfile.ps1`, provides `Set-ProfileVsEnvironment`, defines `$global:Paths`, and loads optional `Microsoft.PowerShell_profile.local.ps1` |
| `Microsoft.PowerShell_aliases.ps1` | Guarded shortcuts for optional `Shmuelie.*` commands |
| `Microsoft.PowerShell_PSReadLineConfig.ps1` | `IOException`-safe PSReadLine options plus native/cached completions for `dotnet`, `winget`, `uv`, `dotnet-suggest`, Chocolatey, and `vcpkg` |
| `Microsoft.PowerShell_prompt.ps1` | Extensible `Write-EnvironmentPrompt` and `Format-WtOsc99Sequence` |
| `wtmux-statusbar.ps1` | ANSI-to-wtmux status-bar markup with `#`/`%` escaping and mutex-serialized cross-process deduplication |
| `Start-WtmuxProfile.ps1` | Per-tab `wtmux` launcher with fallback |
| `Start-WtmuxPopup.ps1` | Status-isolated `-NoProfile` popup bootstrap |

## Composable profile core (`Import-EnvironmentProfile.ps1`)

`Import-EnvironmentProfile.ps1` performs startup initialization in deterministic order:

1. Anchors non-`AllScope` `$global:PSEnvironmentRoot` (symlink-resolved) and `$global:PSUserRoot` (preserving pre-anchored downstream values).
2. Exposes `$global:IsSshSession` and clears leaked SSH `WTMUX` state via `Clear-StaleSshWtmuxEnvironment`.
3. On PowerShell 7.4+ Core, conditionally imports installed [`Shmuelie.*`](https://github.com/shmuelie/powershell-modules) modules in canonical order (`Shmuelie.Utilities`, `Shmuelie.DotNet`, `Shmuelie.PackageManagement`, `Shmuelie.Git`, `Shmuelie.Copilot`, `Shmuelie.DevTunnel`, `Shmuelie.Node`, `Shmuelie.Tui`, `Shmuelie.VisualStudio`, `Shmuelie.WinRT`, `Shmuelie.Windows`, `Shmuelie.Dsc`).
   - Downstream profile overlays can pass `-MinimumModuleVersions` and `-ModuleRemediationHint` (or set `$EnvironmentMinimumModuleVersions` / `$EnvironmentModuleRemediationHint`) to enforce minimum module versions with actionable warnings.
4. Populates `$global:WTProfile` on local Windows Terminal sessions, loads aliases and PSReadLine configuration, configures UTF-8 console/Out-File defaults and `$global:MaximumHistoryCount = 10000`, initializes `$repos`/`$shmuelie` and optional `Microsoft.PowerShell_paths.ps1`, loads the prompt, and enables `$PSStyle.Progress.UseOSCIndicator` on PS 7.2+ (unless SSH with `TERM=dumb`).

### Visual Studio developer environment

`Microsoft.PowerShell_profile.ps1` exposes `Set-ProfileVsEnvironment`, honoring `VSDEV_VERSION`, `VSDEV_CHANNEL`, `VSDEV_ARCH`, and `VSDEV_HOSTARCH` and setting non-`AllScope` `$global:CppSdkIncludes`. Set `$env:VSDEV_VERSION = 'none'` (or `'skip'` / `'0'`) to opt out of automatic Visual Studio initialization.

## Extensible prompt (`Write-EnvironmentPrompt`)

`Microsoft.PowerShell_prompt.ps1` exposes `Write-EnvironmentPrompt` (invoked by the default `prompt` function) with customization hooks for downstream profiles:

- `-RepoDisplayNameResolver` and `-ShowChangeCountsResolver`
- `-ExtraRightStatusSegments`, `-RightStatusSeparator`, and `-RightStatusOrder`
- `-WtmuxDurationPrefix`, `-WtmuxDurationFormatter`, `-PadWtmuxStatus`, and `-ExcludedTimingCommands`
- `-Osc99Terminator` (`BEL` or `ST`) via `Format-WtOsc99Sequence`

Built-in safety and terminal behavior:

- Syncs `WorktreePredictor` CWD and renders `[HOST] ` over SSH.
- Guards Windows Terminal `OSC 9;9` CWD reporting against SSH leakage and wraps `RawUI` calls safely.
- Moves Git status and `>3s` command duration to per-session `wtmux` status options when `Test-WtmuxStatusBarOwner` is `$true` (keeping popup shells inline).
- Suppresses `WindowTitle` updates when `$env:COPILOT_CLI` is set and skips inline VCS status inside `$env:TMUX`.

## Portable Windows `wtmux` (`wtmux/`)

Install the opt-in `wtmux` package with `./install.ps1 -Packages wtmux -Backup` to link `wtmux/.wtmux.conf` to `~/.wtmux.conf`.

- Provides baseline [`wtmux`](https://github.com/shmuelie/windows-tmux) options and status-bar defaults.
- Ends with `source-file ~/.wtmux.local.conf` (silently skipped by `wtmux` when absent) for per-machine `status-style`, `history-limit`, or keybinding overrides.
