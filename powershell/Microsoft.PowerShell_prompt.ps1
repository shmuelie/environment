# Prints last command length if greater than 3 seconds and then bash styled prompt
function prompt {
	$historyItem = Get-History -Count 1

    if ($historyItem -and ($GLOBAL:LastHistoryItemProcessed -lt $historyItem.Id) -and $historyItem.CommandLine -ne 'git branch-details')
    {
        ## Check if the last command took a long time
        $lastCommandElapsedTime = $historyItem.EndExecutionTime - $historyItem.StartExecutionTime

        if ($lastCommandElapsedTime.TotalSeconds -gt 3)
        {
            if ($lastCommandElapsedTime.TotalSeconds -gt 3600) # greater than one hour
            {
                Write-Host -ForegroundColor Yellow ("`nCommand Time: {0:#0}:{1:00}:{2:00}.{3:000}." -f (($lastCommandElapsedTime.Days * 24) + $lastCommandElapsedTime.Hours), $lastCommandElapsedTime.Minutes, $lastCommandElapsedTime.Seconds, $lastCommandElapsedTime.Milliseconds)
            }
            elseif ($lastCommandElapsedTime.TotalSeconds -gt 60) # greater than one minute
            {
                Write-Host -ForegroundColor Yellow ("`nCommand Time: {0:#0}:{1:00}.{2:000}." -f $lastCommandElapsedTime.Minutes, $lastCommandElapsedTime.Seconds, $lastCommandElapsedTime.Milliseconds)
            }
            else
            {
                Write-Host -ForegroundColor Yellow ("`nCommand Time: {0} seconds." -f $lastCommandElapsedTime.TotalSeconds)
            }
        }

        $GLOBAL:LastHistoryItemProcessed = $historyItem.Id
    }

	if (($null -ne (Get-Command -Name Test-IsElevated -ErrorAction Ignore)) -and (Test-IsElevated)) {
		Write-Host -ForegroundColor Green -NoNewline '^'
	}

    $pathVariables = @()
    $sessionTitle = if ($null -ne (Get-Command -Name Get-SessionTitle -ErrorAction Ignore)) {
        Get-SessionTitle
    } else {
        "PowerShell $($PSVersionTable.PSVersion)"
    }

    $gitSummary = $null
    $gitStatus = $null
    $isGitRepo = $false

    if ($null -ne (Get-Command -Name Get-GitStatusSummary -ErrorAction Ignore)) {
        $gitSummary = Get-GitStatusSummary
        $isGitRepo = ($null -ne $gitSummary) -and $gitSummary.IsGitRepo
    } elseif (($null -ne (Get-Module -ListAvailable posh-git)) -and ($null -ne (Get-Command -Name Get-GitStatus -ErrorAction Ignore))) {
        $gitStatus = Get-GitStatus
        $isGitRepo = $null -ne $gitStatus
    }

    $currentPath = Get-Location | Select-Object -ExpandProperty Path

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
                Split-Path (Split-Path $gitStatus.GitDir -Parent) -Leaf
            }
            $gitWorktreePath = if ($null -ne (Get-Command -Name Get-CurrentWorktree -ErrorAction Ignore)) {
                (Get-CurrentWorktree).Path
            } else {
                Split-Path $gitStatus.GitDir -Parent
            }
            $gitBranch = $gitStatus.Branch
        }

        if ($gitRepositoryName -and $gitWorktreePath) {
            $pathVariables += [PSCustomObject]@{
                Name = $gitRepositoryName
                Value = $gitWorktreePath
            }
        }

        $Host.UI.RawUI.WindowTitle = "$gitBranch [$gitRepositoryName] $sessionTitle"
    }
    else {
        $Host.UI.RawUI.WindowTitle = $sessionTitle
    }

    $pathVariables += [PSCustomObject]@{
        Name = '~'
        Value = $HOME
    }

    foreach ($pathVariable in $pathVariables) {
        $pathVariableValue = Resolve-Path $pathVariable.Value | Select-Object -ExpandProperty Path
        if ($currentPath.StartsWith($pathVariableValue)) {
            Write-Host -ForegroundColor Blue -NoNewline ($pathVariable.Name)
            $currentPath = $currentPath.Substring($pathVariableValue.Length)
            if (($currentPath -ne '') -and ($currentPath.StartsWith('\') -ne $true)) {
                Write-Host -ForegroundColor DarkBlue -NoNewline '\'
            }
            break
        }
    }

    Write-Host -ForegroundColor DarkBlue -NoNewline $currentPath

	if ($isGitRepo) {
        if (($null -ne $gitSummary) -and ($null -ne (Get-Command -Name Format-GitStatusSegment -ErrorAction Ignore))) {
            Write-Host -NoNewline " $(Format-GitStatusSegment -Status $gitSummary)"
        } elseif (($null -ne (Get-Command -Name git -ErrorAction Ignore)) -and
            ($null -ne (Get-Command -Name Write-VcsStatus -ErrorAction Ignore))) {
            Write-Host -NoNewline (Write-VcsStatus)
        }
	}
    if ($Host.UI.RawUI.CursorPosition.X -ge ($Host.UI.RawUI.BufferSize.Width / 2)) {
        Write-Host -ForegroundColor Yellow ' ⏎'
    }
	Write-Host -ForegroundColor DarkBlue -NoNewline '$'
	return ' '
}
