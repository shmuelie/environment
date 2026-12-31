# Dot-source companion SSH and wtmux status-bar helpers when available alongside this script
if ($null -eq (Get-Command -Name Test-SshSession -ErrorAction Ignore)) {
    $sshHelperPath = Join-Path -Path $PSScriptRoot -ChildPath 'Test-SshSession.ps1'
    if (Test-Path -LiteralPath $sshHelperPath) {
        . $sshHelperPath
    }
}

if ($null -eq (Get-Command -Name Test-WtmuxStatusBarOwner -ErrorAction Ignore)) {
    $wtmuxHelperPath = Join-Path -Path $PSScriptRoot -ChildPath 'wtmux-statusbar.ps1'
    if (Test-Path -LiteralPath $wtmuxHelperPath) {
        . $wtmuxHelperPath
    }
}

# Cache optional command availability once at load time to avoid per-prompt discovery overhead
$script:PromptHasIsElevated = $null -ne (Get-Command -Name Test-IsElevated -ErrorAction Ignore)
$script:PromptHasSessionTitle = $null -ne (Get-Command -Name Get-SessionTitle -ErrorAction Ignore)
$script:PromptHasFormatDuration = $null -ne (Get-Command -Name Format-Duration -ErrorAction Ignore)
$script:PromptHasGitSummary = $null -ne (Get-Command -Name Get-GitStatusSummary -ErrorAction Ignore)
$formatGitCmd = Get-Command -Name Format-GitStatusSegment -ErrorAction Ignore
$script:PromptHasFormatGitSegment = $null -ne $formatGitCmd
$script:PromptFormatGitHasShowCounts = $script:PromptHasFormatGitSegment -and ($null -ne $formatGitCmd.Parameters) -and $formatGitCmd.Parameters.ContainsKey('ShowChangeCounts')
$script:PromptHasGitAnsiSegment = $null -ne (Get-Command -Name Get-GitAnsiSegment -ErrorAction Ignore)
$script:PromptHasPoshGit = ($null -ne (Get-Module -Name posh-git)) -or ($null -ne (Get-Module -ListAvailable -Name posh-git))
$script:PromptHasGit = $null -ne (Get-Command -Name git -CommandType Application -ErrorAction Ignore)
$script:PromptIsWindows = ($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows
$script:PromptLastHistoryId = 0

function Format-WtOsc99Sequence {
    <#
    .SYNOPSIS
        Build a validated Windows Terminal OSC 9;9 directory-reporting sequence.
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [string]$ProviderName,
        [string]$ProviderPath,
        [bool]$IsOutputRedirected,
        [ValidateSet('BEL', 'ST')]
        [string]$Terminator = 'BEL'
    )

    if ($IsOutputRedirected -or $ProviderName -ne 'FileSystem') {
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($ProviderPath) -or
        $ProviderPath -match '^\\\\[?.]\\' -or
        $ProviderPath -notmatch '^(?:[A-Za-z]:\\|\\\\[^\\]+\\[^\\]+(?:\\|$))') {
        return $null
    }

    if ($ProviderPath.IndexOf('"') -ge 0) {
        return $null
    }

    foreach ($ch in $ProviderPath.ToCharArray()) {
        $code = [int][char]$ch
        if (($code -ge 0x00 -and $code -le 0x1F) -or
            ($code -ge 0x7F -and $code -le 0x9F)) {
            return $null
        }
    }

    $terminatorSeq = if ($Terminator -eq 'ST') {
        ([string][char]27) + '\'
    } else {
        [string][char]7
    }

    return ([string][char]27) + ']9;9;"' + $ProviderPath + '"' + $terminatorSeq
}

function Get-SanitizedSshHostPrefix {
    [OutputType([string])]
    [CmdletBinding()]
    param()

    $rawHost = if (-not [string]::IsNullOrWhiteSpace($env:COMPUTERNAME)) {
        $env:COMPUTERNAME
    } else {
        [Environment]::MachineName
    }

    if ([string]::IsNullOrWhiteSpace($rawHost)) {
        return ''
    }

    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $rawHost.ToCharArray()) {
        $code = [int][char]$ch
        if (($code -ge 0x00 -and $code -le 0x1F) -or ($code -ge 0x7F -and $code -le 0x9F)) {
            continue
        }
        [void]$sb.Append($ch)
        if ($sb.Length -ge 63) {
            break
        }
    }

    $clean = $sb.ToString().Trim()
    if ([string]::IsNullOrWhiteSpace($clean)) {
        return ''
    }

    return "[$clean] "
}

function Write-EnvironmentPrompt {
    <#
    .SYNOPSIS
        Renders the environment shell prompt with optional resolver hooks.
    .DESCRIPTION
        Supports SSH host prefixing, WorktreePredictor CWD synchronization,
        guarded Windows Terminal OSC 9;9 directory reporting, wtmux status-bar
        ownership (moving Git and >3s command timing into per-session wtmux
        status options while keeping popup shells inline), and customizable
        repo display names, change-count gating, and extra right-status segments.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Prompt functions intentionally write colored segments directly to the host.')]
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [scriptblock]$RepoDisplayNameResolver,
        [scriptblock]$ShowChangeCountsResolver,
        [scriptblock]$ExtraRightStatusSegments,
        [AllowEmptyString()]
        [string]$WtmuxDurationPrefix = '',
        [scriptblock]$WtmuxDurationFormatter,
        [AllowEmptyString()]
        [string]$RightStatusSeparator = '  ',
        [ValidateSet('DurationFirst', 'ExtraFirst')]
        [string]$RightStatusOrder = 'DurationFirst',
        [switch]$PadWtmuxStatus,
        [string[]]$ExcludedTimingCommands,
        [ValidateSet('BEL', 'ST')]
        [string]$Osc99Terminator = 'BEL'
    )

    $inSsh = ($null -ne (Get-Command -Name Test-SshSession -ErrorAction Ignore)) -and [bool](Test-SshSession)
    $inWtmux = -not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable('WTMUX'))
    $ownsWtmuxStatus = ($null -ne (Get-Command -Name Test-WtmuxStatusBarOwner -ErrorAction Ignore)) -and [bool](Test-WtmuxStatusBarOwner)
    $sshPrefix = if ($inSsh) { Get-SanitizedSshHostPrefix } else { '' }

    $formattedDuration = $null
    $lastCommandElapsedTime = $null
    $historyItem = Get-History -Count 1
    if ($historyItem -and ($script:PromptLastHistoryId -lt $historyItem.Id)) {
        $timingExcluded = $false
        if (($null -ne $ExcludedTimingCommands) -and ($ExcludedTimingCommands.Count -gt 0) -and (-not [string]::IsNullOrWhiteSpace($historyItem.CommandLine))) {
            $trimmedCmd = $historyItem.CommandLine.Trim()
            $firstToken = ($trimmedCmd -split '\s+', 2)[0]
            foreach ($pattern in $ExcludedTimingCommands) {
                if ([string]::IsNullOrWhiteSpace($pattern)) {
                    continue
                }
                if (($trimmedCmd -ilike $pattern) -or ($firstToken -ilike $pattern)) {
                    $timingExcluded = $true
                    break
                }
            }
        }

        if (-not $timingExcluded) {
            $lastCommandElapsedTime = $historyItem.EndExecutionTime - $historyItem.StartExecutionTime

            if ($lastCommandElapsedTime.TotalSeconds -gt 3) {
                $formattedDuration = if ($script:PromptHasFormatDuration) {
                    Format-Duration -TimeSpan $lastCommandElapsedTime
                } elseif ($lastCommandElapsedTime.TotalSeconds -ge 3600) {
                    '{0:#0}:{1:00}:{2:00}.{3:000}' -f (($lastCommandElapsedTime.Days * 24) + $lastCommandElapsedTime.Hours), $lastCommandElapsedTime.Minutes, $lastCommandElapsedTime.Seconds, $lastCommandElapsedTime.Milliseconds
                } elseif ($lastCommandElapsedTime.TotalSeconds -ge 60) {
                    '{0:#0}:{1:00}.{2:000}' -f $lastCommandElapsedTime.Minutes, $lastCommandElapsedTime.Seconds, $lastCommandElapsedTime.Milliseconds
                } else {
                    '{0:0.###} seconds' -f $lastCommandElapsedTime.TotalSeconds
                }

                if (-not $ownsWtmuxStatus) {
                    Write-Host -ForegroundColor Yellow ("`nCommand Time: $formattedDuration.")
                }
            }
        }

        $script:PromptLastHistoryId = $historyItem.Id
    }

    $currentLocation = $ExecutionContext.SessionState.Path.CurrentLocation

    # Sync WorktreePredictor working directory when loaded (bundled in Shmuelie.Git)
    $worktreePredictorType = 'WorktreePredictor.WorktreeCommandPredictor' -as [type]
    if ($null -ne $worktreePredictorType) {
        try {
            $worktreePredictorType::UpdateWorkingDirectory($currentLocation.Path)
        } catch {
            Write-Verbose "WorktreePredictor CWD sync skipped: $_"
        }
    }

    # Guarded Windows Terminal OSC 9;9 directory reporting (avoid leaking over SSH outside wtmux)
    if ($script:PromptIsWindows -and ($inWtmux -or ($env:WT_SESSION -and (-not $inSsh)))) {
        try {
            $osc99 = Format-WtOsc99Sequence -ProviderName $currentLocation.Provider.Name -ProviderPath $currentLocation.ProviderPath -IsOutputRedirected ([Console]::IsOutputRedirected) -Terminator $Osc99Terminator
            if ($null -ne $osc99) {
                [Console]::Write($osc99)
            }
        } catch {
            Write-Verbose "Windows Terminal CWD report skipped: $_"
        }
    }

    if ($sshPrefix) {
        Write-Host -ForegroundColor Magenta -NoNewline $sshPrefix
    }

    if ($script:PromptHasIsElevated -and (Test-IsElevated)) {
        Write-Host -ForegroundColor Green -NoNewline '^'
    }

    $dirSep = [string][System.IO.Path]::DirectorySeparatorChar
    $pathComparison = if ($script:PromptIsWindows) {
        [System.StringComparison]::OrdinalIgnoreCase
    } else {
        [System.StringComparison]::Ordinal
    }

    $sessionTitle = if ($script:PromptHasSessionTitle) {
        Get-SessionTitle
    } else {
        "PowerShell $($PSVersionTable.PSVersion)"
    }

    $gitSummary = $null
    $gitStatus = $null
    $isGitRepo = $false

    if ($script:PromptHasGitSummary) {
        $gitSummary = Get-GitStatusSummary
        $isGitRepo = ($null -ne $gitSummary) -and $gitSummary.IsGitRepo
    } elseif ($script:PromptHasPoshGit -and ($null -ne (Get-Command -Name Get-GitStatus -ErrorAction Ignore))) {
        $gitStatus = Get-GitStatus
        $isGitRepo = $null -ne $gitStatus
    }

    $currentPath = $currentLocation.Path
    $gitDisplayName = $null
    $gitWorktreePath = $null
    $gitBranch = $null
    $showChangeCounts = $true

    if ($isGitRepo) {
        if ($null -ne $gitSummary) {
            $gitDisplayName = if ($null -ne $RepoDisplayNameResolver) {
                [string](& $RepoDisplayNameResolver $gitSummary)
            } else {
                $gitSummary.RepoName
            }
            if ([string]::IsNullOrWhiteSpace($gitDisplayName)) {
                $gitDisplayName = $gitSummary.RepoName
            }
            if ($null -ne $ShowChangeCountsResolver) {
                $showChangeCounts = [bool](& $ShowChangeCountsResolver $gitSummary)
            }
            $gitWorktreePath = $gitSummary.WorktreePath
            $gitBranch = $gitSummary.Branch
        } else {
            $gitDisplayName = if ($null -ne (Get-Command -Name Get-RepositoryName -ErrorAction Ignore)) {
                Get-RepositoryName
            } else {
                Split-Path -Path (Split-Path -Path $gitStatus.GitDir -Parent) -Leaf
            }
            $gitWorktreePath = if ($null -ne (Get-Command -Name Get-CurrentWorktree -ErrorAction Ignore)) {
                (Get-CurrentWorktree).Path
            } else {
                Split-Path -Path $gitStatus.GitDir -Parent
            }
            $gitBranch = $gitStatus.Branch
        }

        if (-not $env:COPILOT_CLI) {
            try {
                $Host.UI.RawUI.WindowTitle = "${sshPrefix}${gitBranch} [${gitDisplayName}]"
            } catch {
                Write-Verbose "WindowTitle update skipped: $_"
            }
        }
    } elseif (-not $env:COPILOT_CLI) {
        try {
            $Host.UI.RawUI.WindowTitle = "${sshPrefix}${sessionTitle}"
        } catch {
            Write-Verbose "WindowTitle update skipped: $_"
        }
    }

    # Push Git + timing/extra segments to per-session wtmux status bar when owned
    if ($ownsWtmuxStatus -and ($null -ne (Get-Command -Name Set-WtmuxStatusBar -ErrorAction Ignore))) {
        $statusLeft = ''
        if ($isGitRepo -and ($null -ne $gitSummary) -and $script:PromptHasGitAnsiSegment) {
            $gitAnsi = Get-GitAnsiSegment -Summary $gitSummary -DisplayName $gitDisplayName -IncludeCounts $showChangeCounts
            $statusLeft = ConvertTo-WtmuxMarkup -Text $gitAnsi
            if ($PadWtmuxStatus -and (-not [string]::IsNullOrEmpty($statusLeft))) {
                $statusLeft = " $statusLeft "
            }
        }

        $durationSegment = $null
        if ($formattedDuration) {
            $esc = [string][char]0x1B
            $durationText = if ($null -ne $WtmuxDurationFormatter) {
                try {
                    [string](& $WtmuxDurationFormatter $formattedDuration $lastCommandElapsedTime)
                } catch {
                    Write-Verbose "WtmuxDurationFormatter evaluation failed: $_"
                    "${WtmuxDurationPrefix}${formattedDuration}"
                }
            } else {
                "${WtmuxDurationPrefix}${formattedDuration}"
            }
            if (-not [string]::IsNullOrWhiteSpace($durationText)) {
                $durationSegment = "${esc}[93m${durationText}${esc}[0m"
            }
        }

        $extraParts = New-Object 'System.Collections.Generic.List[string]'
        if ($null -ne $ExtraRightStatusSegments) {
            try {
                foreach ($seg in @(& $ExtraRightStatusSegments)) {
                    if (-not [string]::IsNullOrWhiteSpace("$seg")) {
                        $extraParts.Add("$seg")
                    }
                }
            } catch {
                Write-Verbose "ExtraRightStatusSegments evaluation failed: $_"
            }
        }

        $rightParts = New-Object 'System.Collections.Generic.List[string]'
        if ($RightStatusOrder -eq 'ExtraFirst') {
            foreach ($seg in $extraParts) { $rightParts.Add($seg) }
            if ($null -ne $durationSegment) { $rightParts.Add($durationSegment) }
        } else {
            if ($null -ne $durationSegment) { $rightParts.Add($durationSegment) }
            foreach ($seg in $extraParts) { $rightParts.Add($seg) }
        }

        $statusRight = if ($rightParts.Count -gt 0) {
            ConvertTo-WtmuxMarkup -Text ($rightParts -join $RightStatusSeparator)
        } else {
            ''
        }
        if ($PadWtmuxStatus -and (-not [string]::IsNullOrEmpty($statusRight))) {
            $statusRight = " $statusRight "
        }

        $null = Set-WtmuxStatusBar -Left $statusLeft -Right $statusRight -Async
    }

    $pathVariables = @()
    if ($isGitRepo -and $gitDisplayName -and $gitWorktreePath) {
        $pathVariables += [PSCustomObject]@{
            Name      = $gitDisplayName
            Value     = $gitWorktreePath
            IsGitRoot = $true
        }
    }
    $pathVariables += [PSCustomObject]@{
        Name      = '~'
        Value     = $HOME
        IsGitRoot = $false
    }

    foreach ($pathVariable in $pathVariables) {
        $resolvedVar = Resolve-Path -LiteralPath $pathVariable.Value -ErrorAction Ignore
        if ($null -eq $resolvedVar) {
            continue
        }
        $pathVariableValue = $resolvedVar.Path
        $trimmedBase = $pathVariableValue.TrimEnd($dirSep)
        $isExactMatch = $currentPath.Equals($pathVariableValue, $pathComparison) -or $currentPath.Equals($trimmedBase, $pathComparison)
        $isPrefixMatch = $currentPath.StartsWith($trimmedBase + $dirSep, $pathComparison)

        if ($isExactMatch -or $isPrefixMatch) {
            $remainder = if ($isExactMatch) {
                ''
            } else {
                $currentPath.Substring($trimmedBase.Length)
            }

            if ($ownsWtmuxStatus -and $pathVariable.IsGitRoot) {
                # Repo name is already in wtmux status-left; render worktree-relative path ('\' at root)
                $currentPath = if ([string]::IsNullOrEmpty($remainder)) { $dirSep } else { $remainder }
            } else {
                Write-Host -ForegroundColor Blue -NoNewline ($pathVariable.Name)
                $currentPath = $remainder
                if (($currentPath -ne '') -and (-not $currentPath.StartsWith($dirSep))) {
                    Write-Host -ForegroundColor DarkBlue -NoNewline $dirSep
                }
            }
            break
        }
    }

    Write-Host -ForegroundColor DarkBlue -NoNewline $currentPath

    if ($isGitRepo -and (-not $ownsWtmuxStatus) -and (-not $env:TMUX)) {
        if (($null -ne $gitSummary) -and $script:PromptHasFormatGitSegment) {
            $gitSegmentText = if ($script:PromptFormatGitHasShowCounts) {
                Format-GitStatusSegment -Status $gitSummary -ShowChangeCounts $showChangeCounts
            } else {
                Format-GitStatusSegment -Status $gitSummary
            }
            Write-Host -NoNewline " $gitSegmentText"
        } elseif (($null -ne $gitSummary) -and $script:PromptHasGitAnsiSegment) {
            Write-Host -NoNewline (" " + (Get-GitAnsiSegment -Summary $gitSummary -DisplayName '' -IncludeCounts $showChangeCounts))
        } elseif ($script:PromptHasGit -and ($null -ne (Get-Command -Name Write-VcsStatus -ErrorAction Ignore))) {
            Write-Host -NoNewline (Write-VcsStatus)
        }
    }

    try {
        $bufferWidth = $Host.UI.RawUI.BufferSize.Width
        $cursorX = $Host.UI.RawUI.CursorPosition.X
        if (($bufferWidth -gt 0) -and ($cursorX -ge ($bufferWidth / 2))) {
            Write-Host -ForegroundColor Yellow " $([char]0x23CE)"
        }
    } catch {
        Write-Verbose "RawUI cursor wrap check skipped: $_"
    }

    Write-Host -ForegroundColor DarkBlue -NoNewline '$'
    return ' '
}

function prompt {
    Write-EnvironmentPrompt
}
