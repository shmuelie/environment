---
title: Declarative Setup (DSC v3)
description: User-scoped, OS-level workstation, module, and contributor Microsoft DSC v3 configurations for Linux and Windows.
---

# Declarative Setup (DSC v3)

Microsoft DSC v3 (`dsc/`) is the primary cross-platform declarative configuration layer for `shmuelie/environment`. It targets native NativeAOT resource tools from [`shmuelie/Shmuelie.Dsc`](https://github.com/shmuelie/Shmuelie.Dsc) (`shmuelie-dsc-fs`, `shmuelie-dsc-devtools`, and `shmuelie-dsc-store`), distributed as standalone release archives with pre-exported `*.dsc.resource.json` manifests for `linux-x64`, `linux-arm64`, `win-x64`, `win-arm64`, and `osx-arm64`.

## Architecture & privilege boundaries

| Manifest | Scope | Elevation | Purpose |
| --- | --- | --- | --- |
| `dsc/dev-setup.dsc.yaml` | User | Non-elevated | Shared Copilot marketplaces/plugins, `uv` tools, and `gh` CLI preferences/aliases |
| `dsc/linux.dsc.yaml` | User | Non-elevated | Linux/WSL dotfile symlinks (`bash`, `git`, `nano` + `.nano/00-empty.nanorc`, `tmux`, `gh`) composing `dev-setup.dsc.yaml` |
| `dsc/windows.dsc.yaml` | User | Non-elevated | Windows PowerShell profile and Git symlinks composing `dev-setup.dsc.yaml` |
| `dsc/modules.dsc.yaml` | User | Non-elevated | Saves `Shmuelie.*` PowerShell modules into a parameterized `modulePath` |
| `dsc/workstation-linux.dsc.yaml` | OS + User | Elevated (`sudo -E`) | Debian/Ubuntu `DSC.PackageManagement/Apt` packages + `uv`, composing `linux.dsc.yaml` |
| `dsc/workstation-windows.dsc.yaml` | OS + User | Elevated (Admin) | `Microsoft.WinGet/Package`, `Microsoft.Windows.Developer/*`, `Shmuelie.Dsc.Store/AppUpdates`, composing `windows.dsc.yaml` |
| `.configurations/configuration.dsc.yaml` | Contributor (Windows) | Standard / WinGet | Local CI & validation prerequisites (WinGet Configuration auto-discovery) |
| `.configurations/linux.dsc.yaml` | Contributor (Linux) | Elevated (`sudo -E`) | Local CI & validation prerequisites on Debian/Ubuntu |

## User-scoped configurations (non-elevated)

### Linux / WSL

```bash
dsc config test --file ./dsc/linux.dsc.yaml \
    --parameters "{\"parameters\":{\"repoRoot\":\"$(pwd)\",\"homeDir\":\"$HOME\"}}"

dsc config set --file ./dsc/linux.dsc.yaml \
    --parameters "{\"parameters\":{\"repoRoot\":\"$(pwd)\",\"homeDir\":\"$HOME\"}}"
```

### Windows

```powershell
$params = @{
    parameters = @{
        repoRoot   = (Get-Location).Path
        homeDir    = $HOME
        profileDir = (Split-Path $PROFILE -Parent)
    }
} | ConvertTo-Json -Compress

dsc config test --file ./dsc/windows.dsc.yaml --parameters $params
dsc config set --file ./dsc/windows.dsc.yaml --parameters $params
```

### `Shmuelie.*` PowerShell modules

Save the `Shmuelie.*` module suite into a directory on `PSModulePath` (Linux and Windows, PowerShell 7+):

```powershell
$modParams = @{ parameters = @{ modulePath = 'C:\Tools\PowerShell\Modules' } } | ConvertTo-Json -Compress
dsc config test --file ./dsc/modules.dsc.yaml --parameters $modParams
dsc config set --file ./dsc/modules.dsc.yaml --parameters $modParams
```

## OS-level workstation configurations

Workstation manifests layer elevated system packages and OS developer settings on top of the user-scoped manifests via `Microsoft.DSC/Include` without duplicating user declarations.

### Windows (`dsc/workstation-windows.dsc.yaml`)

Configures `Microsoft.Windows.Developer/{DeveloperMode,EnableDarkMode,ShowSecondsInClock,WindowsExplorer}`, installs core CLI tools via `Microsoft.WinGet/Package` (`Git.Git`, `GitHub.cli`, `Microsoft.PowerShell`, `Microsoft.WindowsTerminal`, `astral-sh.uv`, `Microsoft.DSC`), checks Store updates via `Shmuelie.Dsc.Store/AppUpdates`, and includes `dsc/windows.dsc.yaml`. Run from an elevated Administrator prompt:

```powershell
$params = @{
    parameters = @{
        repoRoot   = (Get-Location).Path
        homeDir    = $HOME
        profileDir = (Split-Path $PROFILE -Parent)
    }
} | ConvertTo-Json -Compress

dsc config test --file ./dsc/workstation-windows.dsc.yaml --parameters $params
dsc config set --file ./dsc/workstation-windows.dsc.yaml --parameters $params
```

### Debian / Ubuntu Linux (`dsc/workstation-linux.dsc.yaml`)

Installs core Unix and source-build packages (`bash`, `git`, `gh`, `tmux`, `nano`, `jq`, `curl`, `stow`, `shellcheck`, `htop`, `mc`, `powershell`, `build-essential`, `pkg-config`, `libevent-dev`, `libncurses-dev`, `bison`, `autoconf`, `automake`) via `DSC.PackageManagement/Apt`, ensures `uv`, and includes `dsc/linux.dsc.yaml`.

Before running on a fresh Linux host, install Microsoft `dsc` v3 and extract the matching `shmuelie-dsc-fs-linux-{x64,arm64}.tar.gz` and `shmuelie-dsc-devtools-linux-{x64,arm64}.tar.gz` release archives from [`shmuelie/Shmuelie.Dsc`](https://github.com/shmuelie/Shmuelie.Dsc/releases) (verifying `SHA256SUMS.txt`) onto `PATH`:

```bash
dsc config test --file ./dsc/workstation-linux.dsc.yaml \
    --parameters "{\"parameters\":{\"repoRoot\":\"$(pwd)\",\"homeDir\":\"$HOME\"}}"

sudo -E dsc config set --file ./dsc/workstation-linux.dsc.yaml \
    --parameters "{\"parameters\":{\"repoRoot\":\"$(pwd)\",\"homeDir\":\"$HOME\"}}"
```

For machine-specific packages or private host settings, create an untracked `*.local.dsc.yaml` configuration outside this repository that includes `dsc/workstation-windows.dsc.yaml` or `dsc/workstation-linux.dsc.yaml` via `Microsoft.DSC/Include`.

## Contributor prerequisites (`.configurations/`)

Install local linting and CI validation tools matching `.github/workflows/ci.yml`:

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
