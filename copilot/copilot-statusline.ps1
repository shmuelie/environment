<#
.SYNOPSIS
    Fast, PS 5.1-compatible Copilot CLI custom status line renderer.
.DESCRIPTION
    Reads Copilot CLI JSON payload from stdin and renders Git status (honoring
    optional ~/.copilot/statusline-cwd/<session_id> overrides and generic
    large-repo parent-name hooks), context-window usage bar, session cost, and
    AI credit usage. Pushes to per-session wtmux status-left/status-right when
    Test-WtmuxStatusBarOwner is $true; otherwise renders a padded inline ANSI
    footer line.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# Force UTF-8 stdout encoding without BOM
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch [System.IO.IOException] {
    Write-Verbose "Console OutputEncoding update skipped: $_"
}

# Resolve real script directory across symlinks (PS 5.1 and PS 7.4 compatible)
$scriptItem = Get-Item -LiteralPath $PSCommandPath -Force -ErrorAction Ignore
$resolvedScriptPath = if ($null -ne $scriptItem -and $scriptItem.PSObject.Properties['ResolvedTarget'] -and $scriptItem.ResolvedTarget) {
    $scriptItem.ResolvedTarget
} elseif ($null -ne $scriptItem -and $scriptItem.PSObject.Properties['Target'] -and $scriptItem.Target) {
    $rawTarget = @($scriptItem.Target)[0]
    if ([System.IO.Path]::IsPathRooted($rawTarget)) {
        $rawTarget
    } else {
        [System.IO.Path]::GetFullPath((Join-Path -Path (Split-Path -Path $PSCommandPath -Parent) -ChildPath $rawTarget))
    }
} else {
    $PSCommandPath
}
$realScriptDir = Split-Path -Path $resolvedScriptPath -Parent

# Load vendored PS 5.1-safe Get-GitStatusSummary
$gitSummaryCandidates = @(
    (Join-Path -Path $PSScriptRoot -ChildPath 'copilot-statusline.GitStatusSummary.ps1'),
    (Join-Path -Path $realScriptDir -ChildPath 'copilot-statusline.GitStatusSummary.ps1')
)
foreach ($candidate in $gitSummaryCandidates) {
    if (Test-Path -LiteralPath $candidate) {
        . $candidate
        break
    }
}

# Load shared wtmux status-bar helper if available
$wtmuxCandidates = @(
    (Join-Path -Path (Split-Path -Path $realScriptDir -Parent) -ChildPath 'powershell' | Join-Path -ChildPath 'wtmux-statusbar.ps1'),
    (Join-Path -Path (Split-Path -Path $PROFILE -Parent) -ChildPath 'wtmux-statusbar.ps1'),
    (Join-Path -Path $PSScriptRoot -ChildPath 'wtmux-statusbar.ps1')
)
foreach ($candidate in $wtmuxCandidates) {
    if ($candidate -and (Test-Path -LiteralPath $candidate)) {
        . $candidate
        break
    }
}

# Load optional per-user local statusline hook (untracked)
$copilotHomeDir = Join-Path -Path $HOME -ChildPath '.copilot'
$localHookPath = Join-Path -Path $copilotHomeDir -ChildPath 'statusline.local.ps1'
if (Test-Path -LiteralPath $localHookPath) {
    try {
        . $localHookPath
    } catch {
        Write-Verbose "Local statusline hook failed to load: $_"
    }
}

$esc = [string][char]0x1B
$reset = "${esc}[0m"
$cDim = "${esc}[90m"
$cGreen = "${esc}[92m"
$cYellow = "${esc}[93m"
$cRed = "${esc}[91m"
$cCyan = "${esc}[96m"
$cMagenta = "${esc}[95m"
$symDot = [string][char]0x00B7
$symFull = [string][char]0x2588
$symEmpty = [string][char]0x2591
$symOverride = [string][char]0x21AA

function Get-VisibleLength {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return 0 }
    $stripped = [regex]::Replace($Text, [regex]::Escape($esc) + '\[[0-9;?]*[ -/]*[@-~]', '')
    return $stripped.Length
}

function Format-GitSegmentFallback {
    param(
        $Summary,
        [string]$DisplayName,
        [bool]$IncludeCounts,
        [switch]$CwdOverridden
    )

    if ($null -ne (Get-Command -Name Get-GitAnsiSegment -ErrorAction Ignore)) {
        return (Get-GitAnsiSegment -Summary $Summary -DisplayName $DisplayName -IncludeCounts $IncludeCounts -CwdOverridden:$CwdOverridden)
    }

    $prefix = if ($CwdOverridden) { "${cMagenta}${symOverride} " } else { '' }
    $label = if (-not [string]::IsNullOrWhiteSpace($DisplayName)) { "${esc}[94m${DisplayName} " } else { '' }
    return "${prefix}${label}${cYellow}[${cCyan}$($Summary.Branch)${cYellow}]${reset}"
}

# Read JSON payload from redirected stdin
$payload = $null
try {
    $rawJson = if ([Console]::IsInputRedirected) {
        [Console]::In.ReadToEnd()
    } else {
        ''
    }
    if (-not [string]::IsNullOrWhiteSpace($rawJson)) {
        $payload = ConvertFrom-Json -InputObject $rawJson -ErrorAction Stop
    }
} catch {
    $payload = $null
}

$isWindowsHost = ($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows
$pathComparison = if ($isWindowsHost) {
    [System.StringComparison]::OrdinalIgnoreCase
} else {
    [System.StringComparison]::Ordinal
}

# Segment 1: Git status (fault-isolated)
$gitSegment = ''
try {
    $targetCwd = $null
    if ($null -ne $payload) {
        if ($payload.PSObject.Properties['cwd'] -and (-not [string]::IsNullOrWhiteSpace("$($payload.cwd)"))) {
            $targetCwd = "$($payload.cwd)".Trim()
        } elseif ($payload.PSObject.Properties['workspace'] -and
            $null -ne $payload.workspace -and
            $payload.workspace.PSObject.Properties['current_dir'] -and
            (-not [string]::IsNullOrWhiteSpace("$($payload.workspace.current_dir)"))) {
            $targetCwd = "$($payload.workspace.current_dir)".Trim()
        }
    }

    $cwdOverridden = $false
    $sessionId = if ($null -ne $payload -and $payload.PSObject.Properties['session_id'] -and (-not [string]::IsNullOrWhiteSpace("$($payload.session_id)"))) {
        "$($payload.session_id)".Trim()
    } else {
        $null
    }

    # Honor per-session CWD override file ~/.copilot/statusline-cwd/<session_id>
    if ($sessionId -and ($sessionId -match '^[A-Za-z0-9._-]+$') -and ($sessionId -notmatch '\.\.')) {
        $overrideFile = Join-Path -Path $copilotHomeDir -ChildPath 'statusline-cwd' | Join-Path -ChildPath $sessionId
        if (Test-Path -LiteralPath $overrideFile -PathType Leaf) {
            $overrideRaw = ([System.IO.File]::ReadAllText($overrideFile, [System.Text.Encoding]::UTF8)).Trim()
            if ((-not [string]::IsNullOrWhiteSpace($overrideRaw)) -and (Test-Path -LiteralPath $overrideRaw -PathType Container)) {
                $resolvedOverride = (Resolve-Path -LiteralPath $overrideRaw -ErrorAction Stop | Select-Object -First 1).ProviderPath
                $resolvedOriginal = if ($targetCwd -and (Test-Path -LiteralPath $targetCwd -PathType Container)) {
                    (Resolve-Path -LiteralPath $targetCwd -ErrorAction Ignore | Select-Object -First 1).ProviderPath
                } else {
                    $targetCwd
                }
                if ([string]::IsNullOrEmpty($resolvedOriginal) -or (-not $resolvedOverride.Equals($resolvedOriginal, $pathComparison))) {
                    $targetCwd = $resolvedOverride
                    $cwdOverridden = $true
                }
            }
        }
    }

    if ($targetCwd -and (Test-Path -LiteralPath $targetCwd -PathType Container)) {
        $summary = Get-GitStatusSummary -Path $targetCwd
        if ($null -ne $summary -and $summary.IsGitRepo) {
            $displayName = $summary.RepoName
            $includeCounts = $true

            # Generic parent-name / count-suppression config via COPILOT_STATUSLINE_PARENT_NAME_REPOS
            $parentReposEnv = [Environment]::GetEnvironmentVariable('COPILOT_STATUSLINE_PARENT_NAME_REPOS')
            if (-not [string]::IsNullOrWhiteSpace($parentReposEnv)) {
                $parentRepoList = @($parentReposEnv.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                foreach ($repoMatch in $parentRepoList) {
                    if ($summary.RepoName -and $summary.RepoName.Equals($repoMatch, [System.StringComparison]::OrdinalIgnoreCase)) {
                        if ($summary.WorktreePath) {
                            $enclosing = Split-Path -Path $summary.WorktreePath -Parent
                            if ($enclosing) {
                                $enclosingLeaf = Split-Path -Path $enclosing -Leaf
                                if (-not [string]::IsNullOrWhiteSpace($enclosingLeaf)) {
                                    $displayName = $enclosingLeaf
                                }
                            }
                        }
                        $includeCounts = $false
                        break
                    }
                }
            }

            # Optional local hook override
            if ($null -ne (Get-Command -Name Resolve-CopilotStatuslineRepo -ErrorAction Ignore)) {
                $hookResult = Resolve-CopilotStatuslineRepo -Summary $summary
                if ($null -ne $hookResult) {
                    if ($hookResult -is [hashtable]) {
                        if ($hookResult.ContainsKey('DisplayName') -and (-not [string]::IsNullOrWhiteSpace("$($hookResult['DisplayName'])"))) {
                            $displayName = "$($hookResult['DisplayName'])"
                        }
                        if ($hookResult.ContainsKey('IncludeCounts')) {
                            $includeCounts = [bool]$hookResult['IncludeCounts']
                        }
                    } else {
                        if ($hookResult.PSObject.Properties['DisplayName'] -and (-not [string]::IsNullOrWhiteSpace("$($hookResult.DisplayName)"))) {
                            $displayName = "$($hookResult.DisplayName)"
                        }
                        if ($hookResult.PSObject.Properties['IncludeCounts']) {
                            $includeCounts = [bool]$hookResult.IncludeCounts
                        }
                    }
                }
            }

            $gitSegment = Format-GitSegmentFallback -Summary $summary -DisplayName $displayName -IncludeCounts $includeCounts -CwdOverridden:$cwdOverridden
        }
    }
} catch {
    $gitSegment = "${cRed}git: ?${reset}"
}

# Segment 2: Context window usage bar (fault-isolated)
$ctxSegment = ''
if ($null -ne $payload -and $payload.PSObject.Properties['context_window'] -and $null -ne $payload.context_window) {
    try {
        $cw = $payload.context_window
        $pct = $null
        if ($cw.PSObject.Properties['used_percentage'] -and $null -ne $cw.used_percentage) {
            $pct = [double]$cw.used_percentage
        } elseif ($cw.PSObject.Properties['used_tokens'] -and $cw.PSObject.Properties['total_tokens'] -and ([double]$cw.total_tokens -gt 0)) {
            $pct = ([double]$cw.used_tokens / [double]$cw.total_tokens) * 100.0
        } elseif ($cw.PSObject.Properties['context_window_size'] -and ([double]$cw.context_window_size -gt 0)) {
            $usedTokens = 0.0
            if ($cw.PSObject.Properties['current_usage'] -and $null -ne $cw.current_usage) {
                $cu = $cw.current_usage
                foreach ($field in @('input_tokens', 'output_tokens', 'cache_creation_input_tokens', 'cache_read_input_tokens')) {
                    if ($cu.PSObject.Properties[$field] -and $null -ne $cu.$field) {
                        $usedTokens += [double]$cu.$field
                    }
                }
            } elseif ($cw.PSObject.Properties['total_input_tokens'] -or $cw.PSObject.Properties['total_output_tokens']) {
                if ($cw.PSObject.Properties['total_input_tokens'] -and $null -ne $cw.total_input_tokens) { $usedTokens += [double]$cw.total_input_tokens }
                if ($cw.PSObject.Properties['total_output_tokens'] -and $null -ne $cw.total_output_tokens) { $usedTokens += [double]$cw.total_output_tokens }
            } else {
                throw 'Missing token usage fields'
            }
            $pct = ($usedTokens / [double]$cw.context_window_size) * 100.0
        } else {
            throw 'Unrecognized context_window payload'
        }

        $clamped = [Math]::Max(0.0, [Math]::Min(100.0, $pct))
        $filledCount = [int][Math]::Round($clamped / 10.0)
        $emptyCount = 10 - $filledCount
        $barColor = if ($clamped -ge 85.0) { $cRed } elseif ($clamped -ge 60.0) { $cYellow } else { $cGreen }
        $bar = ($symFull * $filledCount) + ($symEmpty * $emptyCount)
        $pctText = '{0:0}%' -f $clamped
        $ctxSegment = "${barColor}${bar} ${pctText}${reset}"
    } catch {
        $ctxSegment = "${cRed}ctx: ?${reset}"
    }
}

# Segment 3: Session cost (fault-isolated)
$costSegment = ''
if ($null -ne $payload -and $payload.PSObject.Properties['cost'] -and $null -ne $payload.cost) {
    try {
        $costObj = $payload.cost
        $costUsd = $null
        if ($costObj -is [ValueType] -or $costObj -is [string]) {
            $costUsd = [double]$costObj
        } elseif ($costObj.PSObject.Properties['total_cost_usd'] -and $null -ne $costObj.total_cost_usd) {
            $costUsd = [double]$costObj.total_cost_usd
        } elseif ($costObj.PSObject.Properties['total_premium_requests'] -and $null -ne $costObj.total_premium_requests) {
            $prem = [double]$costObj.total_premium_requests
            $costSegment = "${cCyan}$('{0:0.##}' -f $prem) req${reset}"
        } else {
            throw 'Unrecognized cost payload'
        }

        if ($null -ne $costUsd) {
            $costSegment = "${cCyan}`$$('{0:0.00}' -f $costUsd)${reset}"
        }
    } catch {
        $costSegment = "${cRed}cost: ?${reset}"
    }
}

# Segment 4: AI credits / AIU usage (fault-isolated)
$aiSegment = ''
if ($null -ne $payload -and $payload.PSObject.Properties['ai_used'] -and $null -ne $payload.ai_used) {
    try {
        $aiVal = $payload.ai_used
        $aiNum = if ($aiVal -is [ValueType] -or $aiVal -is [string]) {
            [double]$aiVal
        } elseif ($aiVal.PSObject.Properties['used'] -and $null -ne $aiVal.used) {
            [double]$aiVal.used
        } else {
            throw 'Unrecognized ai_used payload'
        }
        $aiSegment = "${cMagenta}AIU: $('{0:0.##}' -f $aiNum)${reset}"
    } catch {
        $aiSegment = "${cRed}AIU: ?${reset}"
    }
}

$rightItems = New-Object 'System.Collections.Generic.List[string]'
foreach ($item in @($ctxSegment, $costSegment, $aiSegment)) {
    if (-not [string]::IsNullOrWhiteSpace($item)) {
        $rightItems.Add($item)
    }
}
$separator = " ${cDim}${symDot}${reset} "
$rightSegment = if ($rightItems.Count -gt 0) { $rightItems -join $separator } else { '' }

$ownsWtmux = ($null -ne (Get-Command -Name Test-WtmuxStatusBarOwner -ErrorAction Ignore)) -and [bool](Test-WtmuxStatusBarOwner)
if ($ownsWtmux -and
    ($null -ne (Get-Command -Name ConvertTo-WtmuxMarkup -ErrorAction Ignore)) -and
    ($null -ne (Get-Command -Name Set-WtmuxStatusBar -ErrorAction Ignore))) {
    $leftMarkup = ConvertTo-WtmuxMarkup -Text $gitSegment
    $rightMarkup = ConvertTo-WtmuxMarkup -Text $rightSegment
    Set-WtmuxStatusBar -Left $leftMarkup -Right $rightMarkup
    Write-Output ''
    exit 0
}

# Inline ANSI footer rendering (non-wtmux or popup shell)
if ([string]::IsNullOrEmpty($gitSegment) -and [string]::IsNullOrEmpty($rightSegment)) {
    Write-Output ''
    exit 0
}

if ([string]::IsNullOrEmpty($gitSegment)) {
    Write-Output $rightSegment
    exit 0
}

if ([string]::IsNullOrEmpty($rightSegment)) {
    Write-Output $gitSegment
    exit 0
}

$width = 0
try {
    if ($null -ne $Host.UI -and $null -ne $Host.UI.RawUI -and $Host.UI.RawUI.WindowSize.Width -gt 0) {
        $width = [int]$Host.UI.RawUI.WindowSize.Width
    }
} catch {
    $width = 0
}
if ($width -le 0) {
    $colsEnv = [Environment]::GetEnvironmentVariable('COLUMNS')
    $parsedCols = 0
    if ([int]::TryParse($colsEnv, [ref]$parsedCols) -and $parsedCols -gt 0) {
        $width = $parsedCols
    }
}

$leftLen = Get-VisibleLength -Text $gitSegment
$rightLen = Get-VisibleLength -Text $rightSegment
$padLen = $width - $leftLen - $rightLen
if ($padLen -ge 2) {
    Write-Output ($gitSegment + (' ' * $padLen) + $rightSegment)
} else {
    Write-Output ($gitSegment + $separator + $rightSegment)
}
