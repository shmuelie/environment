---
title: Overrides & Validation
description: Keep machine-specific overrides out of tracked files and run local linting, unit tests, and DocFX validation.
---

# Overrides & Validation

## Machine-specific overrides

Keep host-specific paths, credentials, and private hostnames out of tracked files. Any `*.local` or `*.local.*` file is git-ignored and skipped automatically by both `install.sh` and `install.ps1`.

- **Git** — `git/.gitconfig` includes `~/.gitconfig.local`. Put per-machine `[user]` identity there, and run `gh auth setup-git` if you use GitHub CLI for HTTPS credentials.
- **Bash** — `bash/.bash_exports` sources `~/.bash_exports.local` when present (for host-specific variables such as `DISPLAY`).
- **PowerShell** — create untracked `Microsoft.PowerShell_paths.ps1` or `Microsoft.PowerShell_profile.local.ps1` beside `$PROFILE` (loaded automatically when present), route repo roots through `$env:SOURCE_REPOS`, and set `$env:VSDEV_VERSION = 'none'` (or `'skip'`/`'0'`) to skip Visual Studio initialization.
- **`wtmux`** — `wtmux/.wtmux.conf` ends with `source-file ~/.wtmux.local.conf` (silently skipped when absent).
- **Copilot CLI status line** — configure colors, layout options, and repo hooks in untracked `~/.copilot/statusline.local.ps1` or via `COPILOT_STATUSLINE_*` environment variables.
- **DSC v3** — create an untracked `*.local.dsc.yaml` outside this repository that composes `dsc/workstation-windows.dsc.yaml` or `dsc/workstation-linux.dsc.yaml` via `Microsoft.DSC/Include`.

## Local validation & CI checks

GitHub Actions (`.github/workflows/ci.yml` and `.github/workflows/pages.yml`) validates every push and pull request. You can run the same checks locally (install prerequisites via `.configurations/` — see [Declarative Setup (DSC v3)](dsc.md)):

### Bash and POSIX `sh`

```bash
bash -n bash/.bashrc bash/.bash_aliases bash/.bash_exports bash/upgrade.sh install.sh
shellcheck -s bash bash/.bashrc bash/.bash_aliases bash/.bash_exports bash/upgrade.sh install.sh
sh -n bash/.profile
shellcheck -s sh bash/.profile
```

### PowerShell

```powershell
Invoke-ScriptAnalyzer -Path powershell -Recurse -Severity Error, Warning
Invoke-ScriptAnalyzer -Path copilot -Recurse -Severity Error, Warning
Invoke-ScriptAnalyzer -Path install.ps1 -Severity Error, Warning
```

### Git config

```bash
git config --file git/.gitconfig --list
```

### Documentation site (DocFX)

DocFX is pinned in `.config/dotnet-tools.json` so local builds match CI:

```bash
dotnet tool restore
dotnet docfx docs/docfx.json --warningsAsErrors

# Preview locally
dotnet docfx docs/docfx.json --serve
```
