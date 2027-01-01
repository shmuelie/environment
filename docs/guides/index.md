---
title: Guides Overview
description: Repository layout, package targets, and guide index for shmuelie/environment.
---

# Guides Overview

`shmuelie/environment` organizes dotfiles and shell startup configurations into modular, platform-appropriate packages so you can adopt only the pieces you need on Linux, WSL, macOS, or Windows.

## Repository layout

Unix packages follow a GNU Stow-compatible directory layout mirroring `$HOME`:

| Directory | Contents | Target | Notes |
| --- | --- | --- | --- |
| `bash/` | `.bashrc`, `.bash_aliases`, `.bash_exports`, `.inputrc`, `.profile`, `upgrade.sh` | `$HOME` | Default Unix package |
| `git/` | `.gitconfig`, `.gitattributes` | `$HOME` | Default package (Unix & Windows) |
| `nano/` | `.nanorc`, `.nano/00-empty.nanorc` | `$HOME` | Default Unix package |
| `tmux/` | `.tmux.conf` | `$HOME` | Default Unix package |
| `systemd/` | `tmux@.service`, `tmux-resurrect-shutdown@.service`, `tmux-graceful-stop` | `/etc/systemd/system`, `/usr/local/bin` | Portable Linux systemd templates for tmux reboot preservation |
| `gh/` | `.config/gh/config.yml` | `$HOME` | Default Unix package (non-secret CLI prefs; never `hosts.yml`) |
| `htop/` | `.config/htop/htoprc` | `$HOME` | Opt-in (`htop` rewrites `htoprc` on UI settings changes) |
| `mc/` | `.config/mc/ini` | `$HOME` | Opt-in (`auto_save_setup=false`) |
| `powershell/` | Profile entry point, composable core, aliases, prompt, PSReadLine, SSH/interactive helpers, and `wtmux` scripts | `Split-Path $PROFILE -Parent` | Default Windows/PowerShell package |
| `wtmux/` | `.wtmux.conf` | `$HOME` | Opt-in Windows [`wtmux`](https://github.com/shmuelie/windows-tmux) package |
| `copilot/` | `copilot-statusline.cmd`, `copilot-statusline.ps1`, `copilot-statusline.GitStatusSummary.ps1` | `$HOME/.copilot` | Opt-in Copilot CLI custom status line |
| `dsc/` | `dev-setup.dsc.yaml`, `linux.dsc.yaml`, `windows.dsc.yaml`, `modules.dsc.yaml`, `workstation-linux.dsc.yaml`, `workstation-windows.dsc.yaml` | — | User-scoped and OS-level workstation Microsoft DSC v3 configurations |
| `.configurations/` | `configuration.dsc.yaml`, `linux.dsc.yaml` | — | Contributor DSC v3 / WinGet configurations for local CI prerequisites |

## Companion repositories

Reusable command-line utilities and PowerShell module suites live in sibling repositories rather than being duplicated here:

- **[`shmuelie/powershell-modules`](https://github.com/shmuelie/powershell-modules)** — `Shmuelie.*` PowerShell modules automatically discovered and imported on PowerShell 7.4+ Core when installed.
- **[`shmuelie/bash-scripts`](https://github.com/shmuelie/bash-scripts)** — reusable Bash Git, Copilot, and developer helper scripts sourced automatically by `bash/.bashrc` and updated by `bash/upgrade.sh`.
- **[`shmuelie/Shmuelie.Dsc`](https://github.com/shmuelie/Shmuelie.Dsc)** — NativeAOT Microsoft DSC v3 resource tools (`shmuelie-dsc-fs`, `shmuelie-dsc-devtools`, `shmuelie-dsc-store`) used by `dsc/`.

## Next steps

- Start with [Installation & Bootstrap](installation.md) for quick symlink installation.
- Use [Declarative Setup (DSC v3)](dsc.md) for reproducible user and workstation provisioning.
- Explore platform guides for [Unix Packages & Upgrade](unix.md), [PowerShell & wtmux](powershell.md), and [Copilot CLI Status Line](copilot-statusline.md).
