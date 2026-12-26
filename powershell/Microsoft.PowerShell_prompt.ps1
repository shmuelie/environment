# Cache optional command availability once at load time to avoid per-prompt discovery overhead
$script:PromptHasIsElevated = $null -ne (Get-Command -Name Test-IsElevated -ErrorAction Ignore)
$script:PromptHasSessionTitle = $null -ne (Get-Command -Name Get-SessionTitle -ErrorAction Ignore)
$script:PromptHasFormatDuration = $null -ne (Get-Command -Name Format-Duration -ErrorAction Ignore)
$script:PromptHasGitSummary = $null -ne (Get-Command -Name Get-GitStatusSummary -ErrorAction Ignore)
$script:PromptHasFormatGitSegment = $null -ne (Get-Command -Name Format-GitStatusSegment -ErrorAction Ignore)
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
        [bool]$IsOutputRedirected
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

    return ([string][char]27) + ']9;9;"' + $ProviderPath + '"' + ([string][char]7)
}

# Prints last command length if greater than 3 seconds and then bash-styled prompt
function prompt {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Prompt functions intentionally write colored segments directly to the host.')]
    param()
    $historyItem = Get-History -Count 1

    if ($historyItem -and ($script:PromptLastHistoryId -lt $historyItem.Id)) {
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
            Write-Host -ForegroundColor Yellow ("`nCommand Time: $formattedDuration.")
        }

        $script:PromptLastHistoryId = $historyItem.Id
    }

    if ($script:PromptIsWindows) {
        try {
            $currentLocation = $ExecutionContext.SessionState.Path.CurrentLocation
            $osc99 = Format-WtOsc99Sequence -ProviderName $currentLocation.Provider.Name -ProviderPath $currentLocation.ProviderPath -IsOutputRedirected ([Console]::IsOutputRedirected)
            if ($null -ne $osc99) {
                [Console]::Write($osc99)
            }
        } catch {
            Write-Verbose "Windows Terminal CWD report skipped: $_"
        }
    }

    if ($script:PromptHasIsElevated -and (Test-IsElevated)) {
        Write-Host -ForegroundColor Green -NoNewline '^'
    }

    $dirSep = [string][System.IO.Path]::DirectorySeparatorChar
    $pathVariables = @()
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

    $currentPath = (Get-Location).Path

    # If in a git repo, add its name as a shorthand
    if ($isGitRepo) {
        if ($null -ne $gitSummary) {
            $gitRepositoryName = $gitSummary.RepoName
            $gitWorktreePath = $gitSummary.WorktreePath
            $gitBranch = $gitSummary.Branch
        } else {
            $gitRepositoryName = if ($null -ne (Get-Command -Name Get-RepositoryName -ErrorAction Ignore)) {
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

        if ($gitRepositoryName -and $gitWorktreePath) {
            $pathVariables += [PSCustomObject]@{
                Name = $gitRepositoryName
                Value = $gitWorktreePath
            }
        }

        if (-not $env:COPILOT_CLI) {
            $Host.UI.RawUI.WindowTitle = "$gitBranch [$gitRepositoryName] $sessionTitle"
        }
    } elseif (-not $env:COPILOT_CLI) {
        $Host.UI.RawUI.WindowTitle = $sessionTitle
    }

    $pathVariables += [PSCustomObject]@{
        Name = '~'
        Value = $HOME
    }

    foreach ($pathVariable in $pathVariables) {
        $pathVariableValue = (Resolve-Path -LiteralPath $pathVariable.Value).Path
        if ($currentPath.StartsWith($pathVariableValue)) {
            Write-Host -ForegroundColor Blue -NoNewline ($pathVariable.Name)
            $currentPath = $currentPath.Substring($pathVariableValue.Length)
            if (($currentPath -ne '') -and (-not $currentPath.StartsWith($dirSep))) {
                Write-Host -ForegroundColor DarkBlue -NoNewline $dirSep
            }
            break
        }
    }

    Write-Host -ForegroundColor DarkBlue -NoNewline $currentPath

    if ($isGitRepo -and (-not $env:TMUX)) {
        if (($null -ne $gitSummary) -and $script:PromptHasFormatGitSegment) {
            Write-Host -NoNewline " $(Format-GitStatusSegment -Status $gitSummary)"
        } elseif ($script:PromptHasGit -and ($null -ne (Get-Command -Name Write-VcsStatus -ErrorAction Ignore))) {
            Write-Host -NoNewline (Write-VcsStatus)
        }
    }

    if (($Host.UI.RawUI.BufferSize.Width -gt 0) -and
        ($Host.UI.RawUI.CursorPosition.X -ge ($Host.UI.RawUI.BufferSize.Width / 2))) {
        Write-Host -ForegroundColor Yellow " $([char]0x23CE)"
    }
    Write-Host -ForegroundColor DarkBlue -NoNewline '$'
    return ' '
}
