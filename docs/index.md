---
_layout: landing
title: shmuelie/environment
description: Cross-platform dotfiles, shell profiles, Microsoft DSC v3 configurations, and developer tool setups for Linux/WSL and Windows.
---

# shmuelie/environment

Cross-platform dotfiles, shell startup configurations, prompt integrations, and declarative workstation bootstrap manifests for Linux, WSL, and Windows.

## Highlights

- **GNU Stow-compatible Unix packages** — Bash, Git, nano (with zero-error glob syntax includes), tmux with reboot session preservation via `systemd`, GitHub CLI, plus opt-in `htop` and `mc`.
- **Composable PowerShell environment** — Windows PowerShell 5.1 and PowerShell 7.4+ profile core (`Import-EnvironmentProfile.ps1`), extensible Git/timing prompt (`Write-EnvironmentPrompt`), PSReadLine completions, SSH-aware guards, and portable [`wtmux`](https://github.com/shmuelie/windows-tmux) status-bar integration.
- **Declarative Microsoft DSC v3 setup** — user-scoped and OS-level workstation configurations (`dsc/`) using native [`shmuelie/Shmuelie.Dsc`](https://github.com/shmuelie/Shmuelie.Dsc) NativeAOT resources, plus contributor `.configurations/` manifests.
- **Copilot CLI custom status line** — fast, PS 5.1-safe status line renderer (`copilot/`) with fault-isolated segments, customizable colors and layout options, per-session CWD overrides, and `wtmux` status-bar push.
- **Strict portability** — tracked files stay free of credentials, private hostnames, and machine-specific paths via `*.local` overrides and `SOURCE_REPOS`.

## Quick start

### Linux / WSL / macOS

```bash
# Preview planned links for default Unix packages (bash, git, nano, tmux, gh)
./install.sh --dry-run

# Link default Unix packages, backing up existing conflicts
./install.sh --backup
```

### Windows / PowerShell

```powershell
# Preview planned links
./install.ps1 -WhatIf

# Link PowerShell profile and Git configs, backing up existing conflicts
./install.ps1 -Backup

# Include optional wtmux and Copilot CLI status line packages
./install.ps1 -Packages powershell,git,wtmux,copilot -Backup
```

## Documentation

- [Guides Overview](guides/index.md) — complete map of packages, architecture, and companion repositories
- [Installation & Bootstrap](guides/installation.md) — `install.sh`, GNU Stow, and `install.ps1`
- [Declarative Setup (DSC v3)](guides/dsc.md) — user-scoped, workstation, module, and contributor DSC v3 manifests
- [Unix Packages & Upgrade Script](guides/unix.md) — Bash, Git, nano, tmux, systemd reboot preservation, and `upgrade.sh`
- [PowerShell & wtmux](guides/powershell.md) — composable profile core, extensible prompt, PSReadLine, and `wtmux` integration
- [Copilot CLI Status Line](guides/copilot-statusline.md) — setup, segment colors, layout/formatting options, and session overrides
- [Overrides & Validation](guides/customization.md) — machine-local overrides, companion repos, and CI checks
