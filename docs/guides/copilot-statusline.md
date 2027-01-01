---
title: Copilot CLI Status Line
description: Configure and customize the fast, PS 5.1-compatible Copilot CLI custom status line package (copilot/).
---

# Copilot CLI Status Line

The opt-in `copilot/` package provides a fast, Windows PowerShell 5.1 and PowerShell 7.4+ compatible custom status line renderer (`copilot-statusline.cmd`, `copilot-statusline.ps1`, and vendored `copilot-statusline.GitStatusSummary.ps1`).

## Features

- **Fault-isolated segments** — Git status, context-window usage bar, session cost/line counts, and AI credit usage each fail gracefully without breaking the remaining segments.
- **`wtmux` status-bar push with inline fallback** — pushes formatted segments to per-session `wtmux` `status-left` and `status-right` when `Test-WtmuxStatusBarOwner` is `$true`, falling back to a width-aware inline ANSI footer otherwise (and inside popup shells).
- **Per-session CWD overrides** — write an alternate directory path to `~/.copilot/statusline-cwd/<session_id>` to override the Git working directory displayed for an active session.
- **Large-repo hooks** — customize repo display names and change-count suppression via `COPILOT_STATUSLINE_PARENT_NAME_REPOS` or a `Resolve-CopilotStatuslineRepo` function in `~/.copilot/statusline.local.ps1`.

## Installation

Install the package into `~/.copilot/`:

```powershell
./install.ps1 -Packages copilot -Backup
```

Then enable it in `~/.copilot/settings.json`:

```json
{
  "statusLine": {
    "command": "statusline.cmd"
  }
}
```

## Customizing segment colors

Configure segment colors via `$CopilotStatuslineColors` or `Get-CopilotStatuslineColors` in an untracked `~/.copilot/statusline.local.ps1`, or via `COPILOT_STATUSLINE_COLOR_*` environment variables (highest precedence).

Supported keys: `Context` (optional fixed color across all percentages), `ContextLow`, `ContextMedium`, `ContextHigh`, `Cost`, `LinesAdded`, `LinesRemoved` (defaults to `Cost` when unset), `AiCredits`, `Separator`, and `ErrorMarker`.

Values accept ANSI SGR escape sequences (`"$([char]0x1B)[94m"`), escaped `\e[...m` strings, or bare SGR parameter lists (`'94'`, `'2'`, `'32'`, `'31'`). Invalid or missing entries fall back safely to defaults:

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

## Customizing layout and formatting

Configure layout and formatting via `$CopilotStatuslineOptions` or `Get-CopilotStatuslineOptions` in `~/.copilot/statusline.local.ps1`, or via `COPILOT_STATUSLINE_*` environment variables (highest precedence). Invalid values fall back safely to defaults.

| Option Key | Environment Variable | Default | Supported Values |
| --- | --- | --- | --- |
| `ContextLayout` | `COPILOT_STATUSLINE_CONTEXT_LAYOUT` | `'bar-first'` | `'bar-first'`, `'label-first'` |
| `ContextPercentMode` | `COPILOT_STATUSLINE_CONTEXT_PERCENT_MODE` | `'round'` | `'round'`, `'floor'` |
| `ContextBarFillMode` | `COPILOT_STATUSLINE_CONTEXT_BAR_FILL_MODE` | `'round'` | `'round'`, `'floor'` (10-cell progress bar fill count, independent of `ContextPercentMode`) |
| `TokenFormat` | `COPILOT_STATUSLINE_TOKEN_FORMAT` | `'0.#'` | `'0.#'`, `'0.0'`, `'0.##'`, `'0.00'`, `'compact'`, `'fixed'`, or `'adaptive'` (`<100k` → `42.1k`, `100k..999k` → `200k`, `>=1M` → `1.2M`) |
| `FixedTokenDecimals` | `COPILOT_STATUSLINE_FIXED_TOKEN_DECIMALS` | `$false` | `$true` (`'0.0'`), `$false` (`'0.#'`); overridden when `TokenFormat` is explicitly set |
| `InlineWidthMargin` | `COPILOT_STATUSLINE_INLINE_WIDTH_MARGIN` | `0` | Non-negative integer subtracted from inline terminal width |
| `RightAlignRightOnly` | `COPILOT_STATUSLINE_RIGHT_ALIGN_RIGHT_ONLY` | `$false` | `$true`, `$false` |
| `PadWtmuxStatus` | `COPILOT_STATUSLINE_PAD_WTMUX_STATUS` | `$false` | `$true`, `$false` (wraps non-empty `wtmux` `status-left` as `"  <left> "` and `status-right` as `" <right>  "`) |
| `AiCreditsLabel` | `COPILOT_STATUSLINE_AI_CREDITS_LABEL` | `'AI Credits'` | Any single-line display string |
| `AiCreditsErrorLabel`, `ContextErrorLabel`, `CostErrorLabel`, `GitErrorLabel` | `COPILOT_STATUSLINE_*_ERROR_LABEL` | `'AI Credits: ?'`, `'ctx: ?'`, `'cost: ?'`, `'git: ?'` | Custom fault-isolation placeholder labels |

Example local configuration:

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

## Per-repo display hooks

Set `$env:COPILOT_STATUSLINE_PARENT_NAME_REPOS` to a comma-separated list of repository names that should display their enclosing folder name and omit working-tree change counts, or define `Resolve-CopilotStatuslineRepo` in `~/.copilot/statusline.local.ps1`:

```powershell
function Resolve-CopilotStatuslineRepo {
    param($Summary)
    if ($Summary.RepoName -eq 'main') {
        return @{
            DisplayName   = Split-Path -Path (Split-Path -Path $Summary.WorktreePath -Parent) -Leaf
            IncludeCounts = $false
        }
    }
}
```
