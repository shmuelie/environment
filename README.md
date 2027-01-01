# Environment

Cross-platform dotfiles, shell profiles, and tool configurations for Linux/WSL and Windows.

**Documentation:** [https://shmuelie.github.io/environment/](https://shmuelie.github.io/environment/)

## Repository Layout

Unix packages follow a GNU Stow-compatible layout mirroring `$HOME`:

| Directory | Contents | Target | Notes |
| --- | --- | --- | --- |
| `bash/` | `.bashrc`, `.bash_aliases`, `.bash_exports`, `.inputrc`, `.profile`, `upgrade.sh` | `$HOME` | Default Unix package |
| `git/` | `.gitconfig`, `.gitattributes` | `$HOME` | Default package |
| `nano/` | `.nanorc`, `.nano/00-empty.nanorc` | `$HOME` | Default Unix package |
| `tmux/` | `.tmux.conf` | `$HOME` | Default Unix package |
| `systemd/` | `tmux@.service`, `tmux-resurrect-shutdown@.service`, `tmux-graceful-stop` | `/etc/systemd/system`, `/usr/local/bin` | Portable Linux systemd templates for tmux session preservation across reboots |
| `gh/` | `.config/gh/config.yml` | `$HOME` | Default Unix package (non-secret CLI prefs; never `hosts.yml`) |
| `htop/` | `.config/htop/htoprc` | `$HOME` | Opt-in (`htop` rewrites `htoprc` on UI settings changes) |
| `mc/` | `.config/mc/ini` | `$HOME` | Opt-in (`auto_save_setup=false`) |
| `powershell/` | `Microsoft.PowerShell_profile.ps1`, `Import-EnvironmentProfile.ps1`, `Microsoft.PowerShell_aliases.ps1`, `Microsoft.PowerShell_prompt.ps1`, `Microsoft.PowerShell_PSReadLineConfig.ps1`, `Test-Interactive.ps1`, `Test-SshSession.ps1`, `wtmux-statusbar.ps1`, `Start-WtmuxProfile.ps1`, `Start-WtmuxPopup.ps1` | `Split-Path $PROFILE -Parent` | PowerShell package |
| `wtmux/` | `.wtmux.conf` | `$HOME` | Opt-in Windows [`wtmux`](https://github.com/shmuelie/windows-tmux) package (`./install.ps1 -Packages wtmux`) |
| `copilot/` | `copilot-statusline.cmd`, `copilot-statusline.ps1`, `copilot-statusline.GitStatusSummary.ps1` | `$HOME/.copilot` | Opt-in Copilot CLI custom status line (`./install.ps1 -Packages copilot`) |
| `dsc/` | `dev-setup.dsc.yaml`, `linux.dsc.yaml`, `windows.dsc.yaml`, `modules.dsc.yaml`, `workstation-linux.dsc.yaml`, `workstation-windows.dsc.yaml` | — | Portable user-scoped and OS-level workstation Microsoft DSC v3 configurations using native [`shmuelie/Shmuelie.Dsc`](https://github.com/shmuelie/Shmuelie.Dsc) tools |
| `.configurations/` | `configuration.dsc.yaml`, `linux.dsc.yaml` | — | Contributor DSC v3 / WinGet configurations installing local CI and validation prerequisites |

## Prerequisites & Companion Repositories

- **PowerShell modules** ([`shmuelie/powershell-modules`](https://github.com/shmuelie/powershell-modules)): `Shmuelie.Utilities`, `Shmuelie.DotNet`, `Shmuelie.PackageManagement`, `Shmuelie.Git`, `Shmuelie.Copilot`, `Shmuelie.DevTunnel`, `Shmuelie.Node`, `Shmuelie.Tui`, `Shmuelie.VisualStudio`, `Shmuelie.WinRT`, `Shmuelie.Windows`, and `Shmuelie.Dsc` (loaded automatically on PowerShell 7.4+ Core when installed; the profile falls back gracefully if absent).
- **Bash tooling** ([`shmuelie/bash-scripts`](https://github.com/shmuelie/bash-scripts)): reusable Bash Git, Copilot, and developer helper scripts (discovered automatically by `bash/.bashrc` and `bash/upgrade.sh` under `$SOURCE_REPOS/shmuelie/bash-scripts/main`, falling back to `~/.local/share/bash-scripts`).
- **Optional PowerShell modules**: `PSReadLine`, `CompletionPredictor`, and `posh-git` (fallback when `Shmuelie.Git` is not installed).
- **tmux**: [TPM (`tmux-plugins/tpm`)](https://github.com/tmux-plugins/tpm) installed under `~/.tmux/plugins/tpm` (guarded in `tmux/.tmux.conf` if not yet installed; run `prefix + I` after installing TPM to fetch `tmux-prefix-highlight`, `tmux-resurrect`, and `tmux-continuum`); optional `tmux-tui` on `PATH` or `$HOME/go/bin/tmux-tui` for the `prefix + O` popup; optional `tmux-resurrect-copilot-save` / `tmux-restore-copilot` from `shmuelie/bash-scripts` for Copilot CLI session restore.
- **nano**: `nano/.nanorc` uses `include "~/.nano/*.nanorc"` and ships a comment-only `nano/.nano/00-empty.nanorc` placeholder so `nano` starts cleanly before custom syntax files are added. Populate additional definitions under `~/.nano/` using [`scopatz/nanorc`](https://github.com/scopatz/nanorc) or by symlinking system definitions from `/usr/share/nano/*.nanorc`.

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

### Declarative User-Scoped Setup (Microsoft DSC v3)

DSC v3 (`dsc/`) is the primary cross-platform declarative format for both Linux and Windows, using the native NativeAOT tools from [`shmuelie/Shmuelie.Dsc`](https://github.com/shmuelie/Shmuelie.Dsc) (`shmuelie-dsc-fs` and `shmuelie-dsc-devtools`, distributed as standalone release archives with pre-exported `*.dsc.resource.json` manifests for `linux-x64`, `linux-arm64`, `win-x64`, `win-arm64`, and `osx-arm64`):

```bash
# Linux / WSL: test or apply user-scoped dotfiles, Copilot marketplaces/plugins, uv tools, and gh CLI prefs
dsc config test --file ./dsc/linux.dsc.yaml \
    --parameters "{\"parameters\":{\"repoRoot\":\"$(pwd)\",\"homeDir\":\"$HOME\"}}"
dsc config set --file ./dsc/linux.dsc.yaml \
    --parameters "{\"parameters\":{\"repoRoot\":\"$(pwd)\",\"homeDir\":\"$HOME\"}}"

# Emit a standalone DSC v3 YAML manifest for custom Unix package selection
./install.sh --emit-dsc bash git nano tmux gh htop mc > dotfiles.dsc.yaml
```

```powershell
# Windows: test or apply user-scoped dotfiles, Copilot marketplaces/plugins, uv tools, and gh CLI prefs
$params = @{ parameters = @{ repoRoot = (Get-Location).Path; homeDir = $HOME; profileDir = (Split-Path $PROFILE -Parent) } } | ConvertTo-Json -Compress
dsc config test --file ./dsc/windows.dsc.yaml --parameters $params
dsc config set --file ./dsc/windows.dsc.yaml --parameters $params

# Save the Shmuelie.* PowerShell modules into a directory on PSModulePath (Linux & Windows, PS 7+)
$modParams = @{ parameters = @{ modulePath = 'C:\Tools\PowerShell\Modules' } } | ConvertTo-Json -Compress
dsc config test --file ./dsc/modules.dsc.yaml --parameters $modParams
dsc config set --file ./dsc/modules.dsc.yaml --parameters $modParams

# Emit a standalone DSC v3 YAML manifest for custom Windows package selection
./install.ps1 -Packages powershell,git,wtmux,copilot -EmitDscConfig > dotfiles.dsc.yaml
```

> **Note (`dev-setup.json` deprecation):** `dev-setup.json` and `./install.sh --emit-dev-setup` remain available for legacy [`shmuelie/bash-scripts`](https://github.com/shmuelie/bash-scripts) `dev-setup` workflows, but are deprecated in favor of `dsc/*.dsc.yaml` and `./install.sh --emit-dsc` and are no longer kept in 1:1 parity by CI.

### OS-Level Workstation DSC v3 Setup (`dsc/workstation-*.dsc.yaml`)

For full workstation bootstrap (system packages and OS developer settings), `dsc/workstation-windows.dsc.yaml` and `dsc/workstation-linux.dsc.yaml` layer elevated OS-level resources on top of the non-elevated user configs via `Microsoft.DSC/Include` without duplicating user-scoped declarations:

- **Windows (`dsc/workstation-windows.dsc.yaml`)**: configures `Microsoft.Windows.Developer/{DeveloperMode,EnableDarkMode,ShowSecondsInClock,WindowsExplorer}`, installs core CLI tools via `Microsoft.WinGet/Package` (`Git.Git`, `GitHub.cli`, `Microsoft.PowerShell`, `Microsoft.WindowsTerminal`, `astral-sh.uv`, `Microsoft.DSC`), checks Store updates via `Shmuelie.Dsc.Store/AppUpdates`, and includes `dsc/windows.dsc.yaml`. Resources requiring elevation (such as `DeveloperMode`) are explicitly annotated with `metadata.winget.securityContext: elevated`; run from an elevated Administrator prompt:

```powershell
$params = @{ parameters = @{ repoRoot = (Get-Location).Path; homeDir = $HOME; profileDir = (Split-Path $PROFILE -Parent) } } | ConvertTo-Json -Compress
dsc config test --file ./dsc/workstation-windows.dsc.yaml --parameters $params
dsc config set --file ./dsc/workstation-windows.dsc.yaml --parameters $params
```

- **Debian / Ubuntu Linux (`dsc/workstation-linux.dsc.yaml`)**: installs core Unix and source-build packages (`bash`, `git`, `gh`, `tmux`, `nano`, `jq`, `curl`, `stow`, `shellcheck`, `htop`, `mc`, `powershell`, `build-essential`, `pkg-config`, `libevent-dev`, `libncurses-dev`, `bison`, `autoconf`, `automake`) via built-in `DSC.PackageManagement/Apt` (marked `metadata.privilege: elevated`), ensures `uv`, and includes `dsc/linux.dsc.yaml`. Before running on a fresh Linux host, install Microsoft `dsc` v3 and extract the matching `shmuelie-dsc-fs-linux-{x64,arm64}.tar.gz` and `shmuelie-dsc-devtools-linux-{x64,arm64}.tar.gz` release archives from [`shmuelie/Shmuelie.Dsc`](https://github.com/shmuelie/Shmuelie.Dsc/releases) (verifying against `SHA256SUMS.txt`) onto `PATH`:

```bash
dsc config test --file ./dsc/workstation-linux.dsc.yaml \
    --parameters "{\"parameters\":{\"repoRoot\":\"$(pwd)\",\"homeDir\":\"$HOME\"}}"
sudo -E dsc config set --file ./dsc/workstation-linux.dsc.yaml \
    --parameters "{\"parameters\":{\"repoRoot\":\"$(pwd)\",\"homeDir\":\"$HOME\"}}"
```

For machine-specific packages or private host settings, create an untracked `*.local.dsc.yaml` configuration outside this repository that includes `dsc/workstation-windows.dsc.yaml` or `dsc/workstation-linux.dsc.yaml` via `Microsoft.DSC/Include`.

### Windows / PowerShell

```powershell
# Preview planned links
./install.ps1 -WhatIf

# Link PowerShell profile and Git configs, backing up conflicts
./install.ps1 -Backup

# Also install optional Windows wtmux (~/.wtmux.conf) and Copilot CLI statusline (~/.copilot/)
./install.ps1 -Packages powershell,git,wtmux,copilot -Backup

# Copy instead of symlinking (when Developer Mode / elevation is unavailable)
./install.ps1 -Copy -Backup

# Emit a resolved DSC v3 Shmuelie.Dsc.FileSystem/SymbolicLink manifest for dotfile symlinks
./install.ps1 -EmitDscConfig > dotfiles.dsc.yaml
```

For Windows/PowerShell package updates, use `Update-AllPackages` from `Shmuelie.PackageManagement` (covers `PSResourceGet`, `DotNet`, `Npm`, `Pip`, `Uv`, `VSCode`, `WinGet`, and `AppInstaller`):

```powershell
Update-AllPackages -WhatIf
Update-AllPackages
```

### Copilot CLI Custom Status Line (`copilot/`)

Install the optional `copilot` package with `./install.ps1 -Packages copilot -Backup` (links `statusline.cmd`, `copilot-statusline.ps1`, and `copilot-statusline.GitStatusSummary.ps1` into `~/.copilot/`), then enable it in `~/.copilot/settings.json`:

```json
{
  "statusLine": {
    "command": "statusline.cmd"
  }
}
```

Optional customization:
- Set `$env:COPILOT_STATUSLINE_PARENT_NAME_REPOS` to a comma-separated list of repository names that should display their enclosing folder name and omit working-tree change counts.
- Create an untracked `~/.copilot/statusline.local.ps1` defining `Resolve-CopilotStatuslineRepo` for custom per-repo display/count rules.
- Customize segment colors via `$CopilotStatuslineColors` or `Get-CopilotStatuslineColors` in `~/.copilot/statusline.local.ps1`, or via `COPILOT_STATUSLINE_COLOR_*` environment variables (higher precedence). Supported keys: `Context` (optional fixed color across all percentages), `ContextLow`, `ContextMedium`, `ContextHigh`, `Cost`, `LinesAdded`, `LinesRemoved` (defaulting to `Cost` when unset), `AiCredits`, `Separator`, and `ErrorMarker`. Values accept ANSI SGR escape sequences (e.g. `"$([char]0x1B)[94m"`), escaped `\e[...m` strings, or bare SGR codes (e.g. `'94'`, `'2'`, `'32'`, `'31'`); invalid or missing entries fall back safely to defaults:

```powershell
# ~/.copilot/statusline.local.ps1
$CopilotStatuslineColors = @{
    Context      = "$([char]0x1B)[94m"
    Cost         = "$([char]0x1B)[93m"
    LinesAdded   = "$([char]0x1B)[32m"
    LinesRemoved = "$([char]0x1B)[31m"
    AiCredits    = "$([char]0x1B)[93m"
    Separator    = "$([char]0x1B)[2m"
    ErrorMarker  = "$([char]0x1B)[2m"
}
```
- Customize layout and formatting via `$CopilotStatuslineOptions` or `Get-CopilotStatuslineOptions` in `~/.copilot/statusline.local.ps1`, or via `COPILOT_STATUSLINE_*` environment variables (higher precedence). Supported keys: `ContextLayout` (`bar-first` default or `label-first`), `ContextPercentMode` (`round` default or `floor`), `ContextBarFillMode` (`round` default or `floor`, controlling the 10-cell progress bar fill count independently of the percentage label), `TokenFormat` (`0.#` default, `0.0`, `0.##`, `0.00`, `compact`, `fixed`, or `adaptive` — which formats `<100k` with 1 decimal like `42.1k`, `100k..999k` as whole thousands like `200k`, and `>=1M` with 1 decimal like `1.2M`) / `FixedTokenDecimals` (`$true`/`$false`), `InlineWidthMargin` (integer `>= 0`, default `0`), `RightAlignRightOnly` (`$false` default), `PadWtmuxStatus` (`$false` default; wraps non-empty `wtmux` `status-left` as `"  <left> "` and `status-right` as `" <right>  "` while leaving empty segments and inline output unchanged), `AiCreditsLabel` (`AI Credits` default), and explicit error-label overrides (`AiCreditsErrorLabel`, `ContextErrorLabel`, `CostErrorLabel`, `GitErrorLabel`). Invalid values fall back safely to defaults:

```powershell
# ~/.copilot/statusline.local.ps1
$CopilotStatuslineOptions = @{
    ContextLayout       = 'label-first'
    ContextPercentMode  = 'floor'
    ContextBarFillMode  = 'floor'
    TokenFormat         = 'adaptive'
    InlineWidthMargin   = 4
    RightAlignRightOnly = $true
    PadWtmuxStatus      = $true
    AiCreditsLabel      = 'AIU'
}
```
- Write an alternate directory path to `~/.copilot/statusline-cwd/<session_id>` to override the Git working directory shown for an active session.

## Machine-Specific Overrides

Keep host-specific paths, credentials, and environment variables out of tracked files:

- **Git**: `git/.gitconfig` includes `~/.gitconfig.local`. Put per-machine `[user]` identity there, and run `gh auth setup-git` if you use GitHub CLI for HTTPS git credentials.
- **Bash**: `bash/.bash_exports` sources `~/.bash_exports.local` when present (for host-specific variables such as `DISPLAY`).
- **PowerShell**: create untracked `Microsoft.PowerShell_paths.ps1` or `Microsoft.PowerShell_profile.local.ps1` beside `$PROFILE` (loaded automatically if present), set `$env:SOURCE_REPOS` for repository roots, and set `$env:VSDEV_VERSION=none` (or `skip`/`0`) to skip automatic Visual Studio initialization. Downstream profile overlays dot-sourcing `powershell/Import-EnvironmentProfile.ps1` can also pass `-MinimumModuleVersions` / `-ModuleRemediationHint` (or set `$EnvironmentMinimumModuleVersions` / `$EnvironmentModuleRemediationHint` beforehand) to enforce minimum `Shmuelie.*` module versions with actionable warnings.
- **wtmux**: `wtmux/.wtmux.conf` ends with `source-file ~/.wtmux.local.conf` (silently skipped by `wtmux` when absent) for per-machine `status-style`, `history-limit`, or keybinding overrides.
- **Local files**: any `*.local` or `*.local.*` file is git-ignored and skipped by the install scripts.

### tmux Session Preservation Across Reboots (`systemd/`)

`tmux/.tmux.conf` configures `tmux-resurrect` (pane scrollback capture, `vim`/`nvim` session strategy, TUI restore allowlist, and a guarded `@resurrect-hook-post-save-layout` hook for `tmux-resurrect-copilot-save`) and `tmux-continuum` (`@continuum-restore 'on'`, `@continuum-save-interval '0'` for shutdown-only/manual saves via `prefix + Ctrl-s`).

To preserve and restore tmux sessions automatically across Linux host reboots, install the portable systemd templates and graceful stop helper from `systemd/`:

```bash
sudo install -m 0755 systemd/tmux-graceful-stop /usr/local/bin/tmux-graceful-stop
sudo install -m 0644 systemd/tmux@.service systemd/tmux-resurrect-shutdown@.service /etc/systemd/system/
sudo systemctl daemon-reload

# Enable automatic boot-time tmux server + pre-reboot save for the current user
sudo systemctl enable --now "tmux@${USER}.service"

# Also enable the shutdown fallback so ad-hoc tmux servers started outside tmux@.service are saved
sudo systemctl enable --now "tmux-resurrect-shutdown@${USER}.service"
```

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

### Contributor Prerequisites (`.configurations/`)

Use the DSC v3 configurations under `.configurations/` to verify or install all local linting and validation prerequisites matching `.github/workflows/ci.yml`:

```powershell
# Windows (WinGet Configuration / DSC v3)
winget configure validate --file .configurations/configuration.dsc.yaml
winget configure test --file .configurations/configuration.dsc.yaml
winget configure --file .configurations/configuration.dsc.yaml
```

```bash
# Debian / Ubuntu Linux (DSC v3)
dsc config test --file .configurations/linux.dsc.yaml
sudo -E dsc config set --file .configurations/linux.dsc.yaml
```

GitHub Actions (`.github/workflows/ci.yml`) validates every push and pull request:

- **Bash**: `bash -n` and `shellcheck -s bash`
- **PowerShell**: parser check, pure-ASCII check (Windows PowerShell 5.1 compatibility), and `PSScriptAnalyzer`
- **Config & formatting**: `git config --file git/.gitconfig --list`, LF line endings, and trailing newlines

