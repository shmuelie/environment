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

function Resolve-StatuslineColorValue {
    param([AllowNull()]$Value)

    if ($null -eq $Value -or (-not ($Value -is [string]))) {
        return $null
    }

    $trimmed = $Value.Trim()
    if ([string]::IsNullOrEmpty($trimmed)) {
        return $null
    }

    # Normalize common text escape notations (useful in environment variables)
    $normalized = $trimmed -replace '(?i)\\(?:e|x1b|033)\[', "${esc}["

    # Accept bare SGR parameter lists such as "94", "2", "1;32", "38;5;208"
    if ($normalized -match '^[0-9]+(?:;[0-9]+)*$') {
        return "${esc}[${normalized}m"
    }

    # Accept one or more valid ANSI SGR sequences (ESC [ ... m)
    $sgrExactPattern = '^(?:' + [regex]::Escape($esc) + '\[[0-9;]*m)+$'
    if ($normalized -match $sgrExactPattern) {
        return $normalized
    }

    return $null
}

function Merge-StatuslineColorTable {
    param(
        [Parameter(Mandatory)]
        [hashtable]$Target,

        [AllowNull()]
        $Source
    )

    if ($null -eq $Source) {
        return
    }

    $validKeys = @{
        context       = 'Context'
        contextlow    = 'ContextLow'
        contextmedium = 'ContextMedium'
        contexthigh   = 'ContextHigh'
        cost          = 'Cost'
        linesadded    = 'LinesAdded'
        linesremoved  = 'LinesRemoved'
        aicredits     = 'AiCredits'
        separator     = 'Separator'
        errormarker   = 'ErrorMarker'
    }

    if ($Source -is [System.Collections.IDictionary]) {
        foreach ($entry in $Source.GetEnumerator()) {
            $keyName = "$($entry.Key)".ToLowerInvariant()
            if ($validKeys.ContainsKey($keyName)) {
                $resolved = Resolve-StatuslineColorValue -Value $entry.Value
                if ($null -ne $resolved) {
                    $Target[$validKeys[$keyName]] = $resolved
                }
            }
        }
    } elseif (-not ($Source -is [string]) -and (-not ($Source -is [ValueType]))) {
        foreach ($prop in $Source.PSObject.Properties) {
            $keyName = "$($prop.Name)".ToLowerInvariant()
            if ($validKeys.ContainsKey($keyName)) {
                $resolved = Resolve-StatuslineColorValue -Value $prop.Value
                if ($null -ne $resolved) {
                    $Target[$validKeys[$keyName]] = $resolved
                }
            }
        }
    }
}

function Resolve-StatuslineLabelValue {
    param([AllowNull()]$Value)

    if ($null -eq $Value -or (-not ($Value -is [string]))) {
        return $null
    }

    $trimmed = $Value.Trim()
    if ([string]::IsNullOrEmpty($trimmed)) {
        return $null
    }

    foreach ($ch in $trimmed.ToCharArray()) {
        $code = [int][char]$ch
        if (($code -ge 0x00 -and $code -le 0x1F) -or ($code -ge 0x7F -and $code -le 0x9F)) {
            return $null
        }
    }

    return $trimmed
}

function Resolve-StatuslineBoolValue {
    param([AllowNull()]$Value)

    if ($null -eq $Value) {
        return $null
    }
    if ($Value -is [bool]) {
        return $Value
    }
    if ($Value -is [string]) {
        $trimmed = $Value.Trim().ToLowerInvariant()
        if ($trimmed -in @('true', '1', 'yes', 'on')) {
            return $true
        }
        if ($trimmed -in @('false', '0', 'no', 'off')) {
            return $false
        }
    }
    return $null
}

function Resolve-StatuslineTokenFormat {
    param([AllowNull()]$Value)

    if ($null -eq $Value -or (-not ($Value -is [string]))) {
        return $null
    }

    $trimmed = $Value.Trim()
    if ($trimmed.Equals('compact', [System.StringComparison]::OrdinalIgnoreCase)) {
        return '0.#'
    }
    if ($trimmed.Equals('fixed', [System.StringComparison]::OrdinalIgnoreCase)) {
        return '0.0'
    }
    if ($trimmed.Equals('adaptive', [System.StringComparison]::OrdinalIgnoreCase)) {
        return 'adaptive'
    }
    if ($trimmed -cmatch '^0(?:\.[#0]{1,2})?$') {
        return $trimmed
    }

    return $null
}

function Merge-StatuslineOptionTable {
    param(
        [Parameter(Mandatory)]
        [hashtable]$Target,

        [AllowNull()]
        $Source
    )

    if ($null -eq $Source) {
        return
    }

    $entries = New-Object 'System.Collections.Generic.List[object]'
    if ($Source -is [System.Collections.IDictionary]) {
        foreach ($entry in $Source.GetEnumerator()) {
            $entries.Add([PSCustomObject]@{ Key = "$($entry.Key)".ToLowerInvariant(); Value = $entry.Value })
        }
    } elseif (-not ($Source -is [string]) -and (-not ($Source -is [ValueType]))) {
        foreach ($prop in $Source.PSObject.Properties) {
            $entries.Add([PSCustomObject]@{ Key = "$($prop.Name)".ToLowerInvariant(); Value = $prop.Value })
        }
    }

    $explicitTokenFormat = $false
    foreach ($item in $entries) {
        switch ($item.Key) {
            'contextlayout' {
                if ($item.Value -is [string]) {
                    $v = $item.Value.Trim().ToLowerInvariant()
                    if ($v -in @('bar-first', 'label-first')) {
                        $Target['ContextLayout'] = $v
                    }
                }
            }
            'contextpercentmode' {
                if ($item.Value -is [string]) {
                    $v = $item.Value.Trim().ToLowerInvariant()
                    if ($v -in @('round', 'floor')) {
                        $Target['ContextPercentMode'] = $v
                    }
                }
            }
            'contextbarfillmode' {
                if ($item.Value -is [string]) {
                    $v = $item.Value.Trim().ToLowerInvariant()
                    if ($v -in @('round', 'floor')) {
                        $Target['ContextBarFillMode'] = $v
                    }
                }
            }
            'tokenformat' {
                $fmt = Resolve-StatuslineTokenFormat -Value $item.Value
                if ($null -ne $fmt) {
                    $Target['TokenFormat'] = $fmt
                    $explicitTokenFormat = $true
                }
            }
            'fixedtokendecimals' {
                if (-not $explicitTokenFormat) {
                    $b = Resolve-StatuslineBoolValue -Value $item.Value
                    if ($null -ne $b) {
                        $Target['TokenFormat'] = if ($b) { '0.0' } else { '0.#' }
                    }
                }
            }
            'inlinewidthmargin' {
                $parsedInt = 0
                if ($item.Value -is [int] -and $item.Value -ge 0) {
                    $Target['InlineWidthMargin'] = $item.Value
                } elseif ($item.Value -is [string] -and [int]::TryParse($item.Value.Trim(), [ref]$parsedInt) -and $parsedInt -ge 0) {
                    $Target['InlineWidthMargin'] = $parsedInt
                }
            }
            'rightalignrightonly' {
                $b = Resolve-StatuslineBoolValue -Value $item.Value
                if ($null -ne $b) {
                    $Target['RightAlignRightOnly'] = $b
                }
            }
            'padwtmuxstatus' {
                $b = Resolve-StatuslineBoolValue -Value $item.Value
                if ($null -ne $b) {
                    $Target['PadWtmuxStatus'] = $b
                }
            }
            'aicreditslabel' {
                $lbl = Resolve-StatuslineLabelValue -Value $item.Value
                if ($null -ne $lbl) {
                    $Target['AiCreditsLabel'] = $lbl
                }
            }
            'aicreditserrorlabel' {
                $lbl = Resolve-StatuslineLabelValue -Value $item.Value
                if ($null -ne $lbl) {
                    $Target['AiCreditsErrorLabel'] = $lbl
                }
            }
            'contexterrorlabel' {
                $lbl = Resolve-StatuslineLabelValue -Value $item.Value
                if ($null -ne $lbl) {
                    $Target['ContextErrorLabel'] = $lbl
                }
            }
            'costerrorlabel' {
                $lbl = Resolve-StatuslineLabelValue -Value $item.Value
                if ($null -ne $lbl) {
                    $Target['CostErrorLabel'] = $lbl
                }
            }
            'giterrorlabel' {
                $lbl = Resolve-StatuslineLabelValue -Value $item.Value
                if ($null -ne $lbl) {
                    $Target['GitErrorLabel'] = $lbl
                }
            }
        }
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

# Resolve segment colors: defaults < $CopilotStatuslineColors < Get-CopilotStatuslineColors < env vars
$colors = @{
    Context       = $null
    ContextLow    = $cGreen
    ContextMedium = $cYellow
    ContextHigh   = $cRed
    Cost          = $cCyan
    LinesAdded    = $null
    LinesRemoved  = $null
    AiCredits     = $cMagenta
    Separator     = $cDim
    ErrorMarker   = $cRed
}

try {
    $localColorVar = Get-Variable -Name CopilotStatuslineColors -ErrorAction Ignore
    if ($null -ne $localColorVar -and $null -ne $localColorVar.Value) {
        Merge-StatuslineColorTable -Target $colors -Source $localColorVar.Value
    }
} catch {
    Write-Verbose "Failed to apply CopilotStatuslineColors overrides: $_"
}

try {
    if ($null -ne (Get-Command -Name Get-CopilotStatuslineColors -ErrorAction Ignore)) {
        $hookColors = Get-CopilotStatuslineColors
        Merge-StatuslineColorTable -Target $colors -Source $hookColors
    }
} catch {
    Write-Verbose "Get-CopilotStatuslineColors hook failed: $_"
}

$colorEnvMap = @{
    COPILOT_STATUSLINE_COLOR_CONTEXT        = 'Context'
    COPILOT_STATUSLINE_COLOR_CONTEXT_LOW    = 'ContextLow'
    COPILOT_STATUSLINE_COLOR_CONTEXT_MEDIUM = 'ContextMedium'
    COPILOT_STATUSLINE_COLOR_CONTEXT_HIGH   = 'ContextHigh'
    COPILOT_STATUSLINE_COLOR_COST           = 'Cost'
    COPILOT_STATUSLINE_COLOR_LINES_ADDED    = 'LinesAdded'
    COPILOT_STATUSLINE_COLOR_LINES_REMOVED  = 'LinesRemoved'
    COPILOT_STATUSLINE_COLOR_AI_CREDITS     = 'AiCredits'
    COPILOT_STATUSLINE_COLOR_SEPARATOR      = 'Separator'
    COPILOT_STATUSLINE_COLOR_ERROR_MARKER   = 'ErrorMarker'
}
foreach ($envEntry in $colorEnvMap.GetEnumerator()) {
    $envVal = [Environment]::GetEnvironmentVariable($envEntry.Key)
    $resolvedEnv = Resolve-StatuslineColorValue -Value $envVal
    if ($null -ne $resolvedEnv) {
        $colors[$envEntry.Value] = $resolvedEnv
    }
}
$cErrorMarker = $colors['ErrorMarker']

# Resolve layout & formatting options: defaults < $CopilotStatuslineOptions < Get-CopilotStatuslineOptions < env vars
$options = @{
    ContextLayout       = 'bar-first'
    ContextPercentMode  = 'round'
    ContextBarFillMode  = 'round'
    TokenFormat         = '0.#'
    InlineWidthMargin   = 0
    RightAlignRightOnly = $false
    PadWtmuxStatus      = $false
    AiCreditsLabel      = 'AI Credits'
    AiCreditsErrorLabel = $null
    ContextErrorLabel   = 'ctx: ?'
    CostErrorLabel      = 'cost: ?'
    GitErrorLabel       = 'git: ?'
}

try {
    $localOptVar = Get-Variable -Name CopilotStatuslineOptions -ErrorAction Ignore
    if ($null -ne $localOptVar -and $null -ne $localOptVar.Value) {
        Merge-StatuslineOptionTable -Target $options -Source $localOptVar.Value
    }
} catch {
    Write-Verbose "Failed to apply CopilotStatuslineOptions overrides: $_"
}

try {
    if ($null -ne (Get-Command -Name Get-CopilotStatuslineOptions -ErrorAction Ignore)) {
        $hookOptions = Get-CopilotStatuslineOptions
        Merge-StatuslineOptionTable -Target $options -Source $hookOptions
    }
} catch {
    Write-Verbose "Get-CopilotStatuslineOptions hook failed: $_"
}

$envOptions = @{}
$optionEnvMap = @{
    COPILOT_STATUSLINE_CONTEXT_LAYOUT         = 'ContextLayout'
    COPILOT_STATUSLINE_CONTEXT_PERCENT_MODE   = 'ContextPercentMode'
    COPILOT_STATUSLINE_CONTEXT_BAR_FILL_MODE  = 'ContextBarFillMode'
    COPILOT_STATUSLINE_FIXED_TOKEN_DECIMALS   = 'FixedTokenDecimals'
    COPILOT_STATUSLINE_TOKEN_FORMAT           = 'TokenFormat'
    COPILOT_STATUSLINE_INLINE_WIDTH_MARGIN    = 'InlineWidthMargin'
    COPILOT_STATUSLINE_RIGHT_ALIGN_RIGHT_ONLY = 'RightAlignRightOnly'
    COPILOT_STATUSLINE_PAD_WTMUX_STATUS       = 'PadWtmuxStatus'
    COPILOT_STATUSLINE_AI_CREDITS_LABEL       = 'AiCreditsLabel'
    COPILOT_STATUSLINE_AI_CREDITS_ERROR_LABEL = 'AiCreditsErrorLabel'
    COPILOT_STATUSLINE_CONTEXT_ERROR_LABEL    = 'ContextErrorLabel'
    COPILOT_STATUSLINE_COST_ERROR_LABEL       = 'CostErrorLabel'
    COPILOT_STATUSLINE_GIT_ERROR_LABEL        = 'GitErrorLabel'
}
foreach ($optEnvEntry in $optionEnvMap.GetEnumerator()) {
    $optEnvVal = [Environment]::GetEnvironmentVariable($optEnvEntry.Key)
    if (-not [string]::IsNullOrWhiteSpace($optEnvVal)) {
        $envOptions[$optEnvEntry.Value] = $optEnvVal
    }
}
if ($envOptions.Count -gt 0) {
    # Apply FixedTokenDecimals before TokenFormat so explicit TokenFormat wins
    if ($envOptions.ContainsKey('FixedTokenDecimals')) {
        Merge-StatuslineOptionTable -Target $options -Source @{ FixedTokenDecimals = $envOptions['FixedTokenDecimals'] }
        $envOptions.Remove('FixedTokenDecimals')
    }
    Merge-StatuslineOptionTable -Target $options -Source $envOptions
}

function Get-VisibleLength {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return 0 }
    $stripped = [regex]::Replace($Text, [regex]::Escape($esc) + '\[[0-9;?]*[ -/]*[@-~]', '')
    return $stripped.Length
}

function Format-CompactTokenCount {
    param(
        [double]$Tokens,
        [string]$NumberFormat = '0.#'
    )
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    if ($NumberFormat -eq 'adaptive') {
        if ($Tokens -ge 1000000.0) {
            return ($Tokens / 1000000.0).ToString('0.0', $inv) + 'M'
        }
        if ($Tokens -ge 100000.0) {
            $kRounded = [Math]::Round($Tokens / 1000.0)
            if ($kRounded -ge 1000.0) {
                return ($Tokens / 1000000.0).ToString('0.0', $inv) + 'M'
            }
            return $kRounded.ToString('0', $inv) + 'k'
        }
        if ($Tokens -ge 1000.0) {
            $kOneDec = [Math]::Round($Tokens / 1000.0, 1)
            if ($kOneDec -ge 100.0) {
                return '100k'
            }
            return $kOneDec.ToString('0.0', $inv) + 'k'
        }
        return ([Math]::Round($Tokens)).ToString('0', $inv)
    }
    if ($Tokens -ge 1000000.0) {
        return ($Tokens / 1000000.0).ToString($NumberFormat, $inv) + 'M'
    }
    if ($Tokens -ge 1000.0) {
        return ($Tokens / 1000.0).ToString($NumberFormat, $inv) + 'k'
    }
    return ([Math]::Round($Tokens)).ToString('0', $inv)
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
    $gitSegment = "${cErrorMarker}$($options['GitErrorLabel'])${reset}"
}

# Segment 2: Context window usage bar (fault-isolated)
$ctxSegment = ''
if ($null -ne $payload -and $payload.PSObject.Properties['context_window'] -and $null -ne $payload.context_window) {
    try {
        $cw = $payload.context_window
        $pct = $null
        $hasCurrentTokens = $cw.PSObject.Properties['current_context_tokens'] -and
            $null -ne $cw.current_context_tokens -and
            $cw.PSObject.Properties['displayed_context_limit'] -and
            $null -ne $cw.displayed_context_limit -and
            ([double]$cw.displayed_context_limit -gt 0)

        if ($cw.PSObject.Properties['current_context_used_percentage'] -and $null -ne $cw.current_context_used_percentage) {
            $pct = [double]$cw.current_context_used_percentage
        } elseif ($hasCurrentTokens) {
            $pct = ([double]$cw.current_context_tokens / [double]$cw.displayed_context_limit) * 100.0
        } elseif ($cw.PSObject.Properties['used_percentage'] -and $null -ne $cw.used_percentage) {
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
        $filledCount = if ($options['ContextBarFillMode'] -eq 'floor') {
            [int][Math]::Floor($clamped / 10.0)
        } else {
            [int][Math]::Round($clamped / 10.0)
        }
        $emptyCount = 10 - $filledCount
        $barColor = if ($null -ne $colors['Context']) {
            $colors['Context']
        } elseif ($clamped -ge 85.0) {
            $colors['ContextHigh']
        } elseif ($clamped -ge 60.0) {
            $colors['ContextMedium']
        } else {
            $colors['ContextLow']
        }
        $bar = ($symFull * $filledCount) + ($symEmpty * $emptyCount)
        $pctDisplay = if ($options['ContextPercentMode'] -eq 'floor') {
            [Math]::Floor($clamped)
        } else {
            $clamped
        }
        $pctText = '{0:0}%' -f $pctDisplay
        if ($hasCurrentTokens) {
            $usedCompact = Format-CompactTokenCount -Tokens ([double]$cw.current_context_tokens) -NumberFormat $options['TokenFormat']
            $limitCompact = Format-CompactTokenCount -Tokens ([double]$cw.displayed_context_limit) -NumberFormat $options['TokenFormat']
            $ctxLabel = "ctx: ${usedCompact}/${limitCompact}"
            if ($options['ContextLayout'] -eq 'label-first') {
                $ctxSegment = "${barColor}${ctxLabel} ${bar} ${pctText}${reset}"
            } else {
                $ctxSegment = "${barColor}${bar} ${pctText} ${ctxLabel}${reset}"
            }
        } else {
            $ctxSegment = "${barColor}${bar} ${pctText}${reset}"
        }
    } catch {
        $ctxSegment = "${cErrorMarker}$($options['ContextErrorLabel'])${reset}"
    }
}

# Segment 3: Session cost (fault-isolated)
$costSegment = ''
if ($null -ne $payload -and $payload.PSObject.Properties['cost'] -and $null -ne $payload.cost) {
    try {
        $costObj = $payload.cost
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $cCost = $colors['Cost']
        if ($costObj -is [ValueType] -or $costObj -is [string]) {
            $costUsd = [double]$costObj
            if ($costUsd -gt 0) {
                $costSegment = "${cCost}`$$($costUsd.ToString('0.00', $inv))${reset}"
            }
        } else {
            $recognized = $false
            $costParts = New-Object 'System.Collections.Generic.List[string]'

            if ($costObj.PSObject.Properties['total_cost_usd'] -and $null -ne $costObj.total_cost_usd) {
                $recognized = $true
                $costUsd = [double]$costObj.total_cost_usd
                if ($costUsd -gt 0) {
                    $costParts.Add("`$$($costUsd.ToString('0.00', $inv))")
                }
            }

            if ($costObj.PSObject.Properties['total_premium_requests'] -and $null -ne $costObj.total_premium_requests) {
                $recognized = $true
                $prem = [double]$costObj.total_premium_requests
                if ($prem -gt 0) {
                    $reqUnit = if ($prem -eq 1.0) { 'req' } else { 'reqs' }
                    $costParts.Add("$($prem.ToString('0.##', $inv)) $reqUnit")
                }
            }

            $hasAdded = $costObj.PSObject.Properties['total_lines_added'] -and $null -ne $costObj.total_lines_added
            $hasRemoved = $costObj.PSObject.Properties['total_lines_removed'] -and $null -ne $costObj.total_lines_removed
            $lineSegment = $null
            if ($hasAdded -or $hasRemoved) {
                $recognized = $true
                $added = if ($hasAdded) { [int][Math]::Round([double]$costObj.total_lines_added) } else { 0 }
                $removed = if ($hasRemoved) { [int][Math]::Round([double]$costObj.total_lines_removed) } else { 0 }
                if (($added + $removed) -gt 0) {
                    if ($null -ne $colors['LinesAdded'] -or $null -ne $colors['LinesRemoved']) {
                        $cAdded = if ($null -ne $colors['LinesAdded']) { $colors['LinesAdded'] } else { $cCost }
                        $cRemoved = if ($null -ne $colors['LinesRemoved']) { $colors['LinesRemoved'] } else { $cCost }
                        $lineSegment = "${cAdded}+${added}${reset}/${cRemoved}-${removed}${cCost} lines"
                    } else {
                        $costParts.Add("+${added}/-${removed} lines")
                    }
                }
            }

            if (-not $recognized) {
                throw 'Unrecognized cost payload'
            }

            if ($null -ne $lineSegment) {
                if ($costParts.Count -gt 0) {
                    $costSegment = "${cCost}$($costParts -join ', '), ${lineSegment}${reset}"
                } else {
                    $costSegment = "${lineSegment}${reset}"
                }
            } elseif ($costParts.Count -gt 0) {
                $costSegment = "${cCost}$($costParts -join ', ')${reset}"
            }
        }
    } catch {
        $costSegment = "${cErrorMarker}$($options['CostErrorLabel'])${reset}"
    }
}

# Segment 4: AI credits / AIU usage (fault-isolated)
$aiSegment = ''
if ($null -ne $payload -and $payload.PSObject.Properties['ai_used'] -and $null -ne $payload.ai_used) {
    try {
        $aiVal = $payload.ai_used
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $aiText = $null
        if ($aiVal -is [ValueType] -or $aiVal -is [string]) {
            $aiNum = [double]$aiVal
            $aiText = $aiNum.ToString('0.##', $inv)
        } elseif ($aiVal.PSObject.Properties['formatted'] -and (-not [string]::IsNullOrWhiteSpace("$($aiVal.formatted)"))) {
            $aiText = "$($aiVal.formatted)".Trim()
        } elseif ($aiVal.PSObject.Properties['used'] -and $null -ne $aiVal.used) {
            $aiNum = [double]$aiVal.used
            $aiText = $aiNum.ToString('0.##', $inv)
        } elseif ($aiVal.PSObject.Properties['total_nano_aiu'] -and $null -ne $aiVal.total_nano_aiu) {
            $aiNum = [double]$aiVal.total_nano_aiu / 1000000000.0
            $aiText = $aiNum.ToString('0.##', $inv)
        } else {
            throw 'Unrecognized ai_used payload'
        }
        $aiSegment = "$($colors['AiCredits'])$($options['AiCreditsLabel']): ${aiText}${reset}"
    } catch {
        $aiErrLabel = if ($null -ne $options['AiCreditsErrorLabel']) {
            $options['AiCreditsErrorLabel']
        } else {
            "$($options['AiCreditsLabel']): ?"
        }
        $aiSegment = "${cErrorMarker}${aiErrLabel}${reset}"
    }
}

$rightItems = New-Object 'System.Collections.Generic.List[string]'
foreach ($item in @($ctxSegment, $costSegment, $aiSegment)) {
    if (-not [string]::IsNullOrWhiteSpace($item)) {
        $rightItems.Add($item)
    }
}
$separator = " $($colors['Separator'])${symDot}${reset} "
$rightSegment = if ($rightItems.Count -gt 0) { $rightItems -join $separator } else { '' }

$ownsWtmux = ($null -ne (Get-Command -Name Test-WtmuxStatusBarOwner -ErrorAction Ignore)) -and [bool](Test-WtmuxStatusBarOwner)
if ($ownsWtmux -and
    ($null -ne (Get-Command -Name ConvertTo-WtmuxMarkup -ErrorAction Ignore)) -and
    ($null -ne (Get-Command -Name Set-WtmuxStatusBar -ErrorAction Ignore))) {
    $leftMarkup = ConvertTo-WtmuxMarkup -Text $gitSegment
    $rightMarkup = ConvertTo-WtmuxMarkup -Text $rightSegment
    if ($options['PadWtmuxStatus']) {
        if (-not [string]::IsNullOrEmpty($leftMarkup)) {
            $leftMarkup = "  $leftMarkup "
        }
        if (-not [string]::IsNullOrEmpty($rightMarkup)) {
            $rightMarkup = " $rightMarkup  "
        }
    }
    if (Set-WtmuxStatusBar -Left $leftMarkup -Right $rightMarkup) {
        Write-Output ''
        exit 0
    }
}

# Inline ANSI footer rendering (non-wtmux or popup shell)
if ([string]::IsNullOrEmpty($gitSegment) -and [string]::IsNullOrEmpty($rightSegment)) {
    Write-Output ''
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
$effectiveWidth = if ($width -gt 0) {
    [Math]::Max(0, $width - [int]$options['InlineWidthMargin'])
} else {
    0
}

if ([string]::IsNullOrEmpty($gitSegment)) {
    if ($options['RightAlignRightOnly'] -and $effectiveWidth -gt 0) {
        $rightOnlyLen = Get-VisibleLength -Text $rightSegment
        $rightOnlyPad = $effectiveWidth - $rightOnlyLen
        if ($rightOnlyPad -gt 0) {
            Write-Output ((' ' * $rightOnlyPad) + $rightSegment)
            exit 0
        }
    }
    Write-Output $rightSegment
    exit 0
}

if ([string]::IsNullOrEmpty($rightSegment)) {
    Write-Output $gitSegment
    exit 0
}

$leftLen = Get-VisibleLength -Text $gitSegment
$rightLen = Get-VisibleLength -Text $rightSegment
$padLen = $effectiveWidth - $leftLen - $rightLen
if ($padLen -ge 2) {
    Write-Output ($gitSegment + (' ' * $padLen) + $rightSegment)
} else {
    Write-Output ($gitSegment + $separator + $rightSegment)
}
