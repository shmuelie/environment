---
title: Installation & Bootstrap
description: Install dotfiles idempotently on Linux, WSL, macOS, and Windows using install.sh, GNU Stow, or install.ps1.
---

# Installation & Bootstrap

Both Unix and Windows installers are idempotent, skip untracked `*.local` override files, support dry-run / `-WhatIf` previews, and can back up existing files before replacing them.

## Linux, WSL, and macOS

### Built-in symlink installer (`install.sh`)

`install.sh` requires only standard POSIX utilities and Bash — no external tools needed:

```bash
# Preview planned links for default packages (bash, git, nano, tmux, gh)
./install.sh --dry-run

# Link default Unix packages, backing up conflicting files
./install.sh --backup

# Also install optional TUI configs (htop, mc)
./install.sh --backup htop mc

# Install into a custom target directory instead of $HOME
./install.sh --target /path/to/home --backup
```

`install.sh` can also emit a standalone Microsoft DSC v3 YAML manifest for any package combination:

```bash
./install.sh --emit-dsc bash git nano tmux gh htop mc > dotfiles.dsc.yaml
```

> [!NOTE]
> `dev-setup.json` and `./install.sh --emit-dev-setup` remain available for legacy [`shmuelie/bash-scripts`](https://github.com/shmuelie/bash-scripts) `dev-setup` workflows, but are deprecated in favor of `dsc/*.dsc.yaml` and `./install.sh --emit-dsc`.

### GNU Stow

Every Unix package directory mirrors `$HOME`, so you can alternatively install with [GNU Stow](https://www.gnu.org/software/stow/):

```bash
stow -t ~ bash git nano tmux gh

# Optional TUI packages
stow -t ~ htop mc
```

## Windows and PowerShell

`install.ps1` implements `[CmdletBinding(SupportsShouldProcess)]` with native `-WhatIf` and `-Confirm` support:

```powershell
# Preview planned links (defaults to powershell and git packages)
./install.ps1 -WhatIf

# Link PowerShell profile scripts and Git dotfiles, backing up conflicts
./install.ps1 -Backup

# Also install optional Windows wtmux (~/.wtmux.conf) and Copilot CLI status line (~/.copilot/)
./install.ps1 -Packages powershell,git,wtmux,copilot -Backup

# Copy instead of symlinking (when Developer Mode / elevation is unavailable)
./install.ps1 -Copy -Backup

# Emit a resolved DSC v3 Shmuelie.Dsc.FileSystem/SymbolicLink manifest
./install.ps1 -Packages powershell,git,wtmux,copilot -EmitDscConfig > dotfiles.dsc.yaml
```

### Package updates on Windows

When [`Shmuelie.PackageManagement`](https://github.com/shmuelie/powershell-modules) is installed, update `PSResourceGet`, `DotNet`, `Npm`, `Pip`, `Uv`, `VSCode`, `WinGet`, and `AppInstaller` packages together:

```powershell
Update-AllPackages -WhatIf
Update-AllPackages
```
