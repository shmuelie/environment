# Copilot Instructions for `shmuelie/environment`

Personal cross-platform environment dotfiles and shell startup configurations (Linux/WSL Bash, tmux, nano, Git, and Windows/cross-platform PowerShell). Files are copied or linked into user home (`~`) and PowerShell `$PROFILE` directories.

## Architecture

### Bash & Linux Environment (`bash/`)
- `bash/.bashrc` is the interactive entry point: it guards on interactive shells (`case $- in *i*)`), auto-attaches or creates a per-user `tmux` session when outside `$TMUX` and `$vscode`, configures the prompt/window title and completion, and sources `~/.bash_aliases` (`bash/.bash_aliases`) and `~/.bash_exports` (`bash/.bash_exports`).
- `bash/.tmux.conf` targets `/bin/bash` and loads plugins via `tpm` (`~/.tmux/plugins/tpm/tpm`).
- `bash/upgrade.sh` is the standalone Linux system upgrade script.

### PowerShell Environment (`powershell/`)
- `powershell/Microsoft.PowerShell_profile.ps1` is the profile entry point and defines the load order:
  1. Exits early when `Test-Interactive` is false.
  2. Ensures `PSReadLine` is loaded and defines the global constant `$PSUserRoot` from `$PROFILE`.
  3. Dot-sources `Scripts/Utilities.ps1`, `Scripts/GitHelpers.ps1`, `Scripts/DotNetHelpers.ps1`, and `Microsoft.PowerShell_PSReadLineConfig.ps1`.
  4. Initializes path constants from `$env:SOURCE_REPOS` (`$repos`, `$shmuelie`, `$Paths`), optionally loads an untracked machine-local `Microsoft.PowerShell_paths.ps1`, initializes VS 2022 (`Set-VS2022` from `PSVSEnv`) when available, and loads optional completions (`chocolateyProfile.psm1`, `posh-vcpkg`).
  5. Dot-sources `Microsoft.PowerShell_prompt.ps1` last.
- `powershell/Microsoft.PowerShell_prompt.ps1` relies on helpers loaded earlier in the profile: `IsElevated` and `GetSessionTitle` (`Scripts/Utilities.ps1`), `Get-RepositoryName` and `Get-CurrentWorktree` (`Scripts/GitHelpers.ps1`), and optional `posh-git` (`Get-GitStatus`, `Write-VcsStatus`).
- `powershell/Scripts/Init-Bins.ps1` and `powershell/Scripts/Install-ModernAlias.ps1` are standalone Windows/Chocolatey shim utilities (not loaded by the profile).

### Root Tool Configs
- `.gitconfig` defines shared Git settings and aliases, sets `core.editor = nano` (matching `EDITOR=nano` in `bash/.bash_exports`), and sets `core.attributesfile = ~/.gitattributes` (paired with root `.gitattributes` LF normalization).
- `.nanorc` expects syntax highlighting definitions under `~/.nano/*.nanorc`.

### Relationship to Sibling Repositories
- Standalone reusable CLI/module suites live in `shmuelie/bash-scripts` and `shmuelie/powershell-modules`. Keep this repository focused on environment configuration, shell startup wiring, and prompts rather than duplicating general-purpose helper libraries.

## Key Conventions

- **Interactive-only guards**: Both `bash/.bashrc` and `powershell/Microsoft.PowerShell_profile.ps1` return immediately for non-interactive shells so automation and subshells are unaffected by `tmux` attach, prompts, or module loads.
- **Guard optional tools and capabilities**: Do not assume optional tools, paths, or shell versions are installed. Follow existing patterns:
  - PowerShell: `TryImportModule`, `CreatePathVariable`, `Get-Command ... -ErrorAction SilentlyContinue`, and capability probing as in `Microsoft.PowerShell_PSReadLineConfig.ps1` (checking `Set-PSReadLineOption` parameters and `$PSVersionTable.PSVersion`).
  - Windows PowerShell 5.1 & PowerShell 7+ compatibility: preserve version/OS checks (e.g., `$PSVersionTable.PSVersion.Major -gt 5 -and -not $IsWindows` in `IsElevated`, `$PSVersionTable.PSVersion -gt 7.2` for `HistoryAndPlugin`).
  - Bash: check file/binary existence (`[ -f ... ]`, `[ -x ... ]`) before sourcing or invoking tools.
- **Cross-file coupling**:
  - `Microsoft.PowerShell_profile.ps1` exports read-only global constants via `CreateGlobalConst` (`$PSUserRoot`, `$repos`, `$shmuelie`, `$CppSdkIncludes`, `$Paths`).
  - `Microsoft.PowerShell_prompt.ps1` explicitly checks for the `.gitconfig` alias `git branch-details` when timing long-running commands.
- **Portability & machine-specific settings**: Keep tracked files free of credentials, private hostnames, and machine-specific paths. Route repo locations through `SOURCE_REPOS` / `$env:SOURCE_REPOS` and keep machine-specific overrides in untracked local files (such as `Microsoft.PowerShell_paths.ps1`).
- **Line endings**: `.gitattributes` enables LF normalization (`* text=auto`); preserve LF line endings in Bash scripts and dotfiles.

## Validation

When editing files in this repository, validate syntax directly:
- Bash scripts/dotfiles: `bash -n <file>` and `shellcheck -s bash <file>`
- Git config: `git config --file .gitconfig --list`
