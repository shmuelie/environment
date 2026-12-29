# Self-contained Windows PowerShell 5.1 + PowerShell 7.4 vendored copy of
# Shmuelie.Git\Get-GitStatusSummary (since Shmuelie.Git requires PS 7.4+).
# Pure ASCII; kept in sync with literal paths, linked worktrees, paused
# rebase/merge operations, unborn branches, and tracked 'T' typechanges.

function ConvertTo-NativeGitPath {
    param([AllowNull()][string]$Path)

    if ([System.IO.Path]::DirectorySeparatorChar -eq '\') {
        return $Path -replace '/', '\'
    }

    return $Path
}

function Test-GitOriginConfigEnvOverride {
    foreach ($varName in @('GIT_CONFIG', 'GIT_CONFIG_GLOBAL', 'GIT_CONFIG_SYSTEM', 'GIT_CONFIG_PARAMETERS', 'GIT_CONFIG_COUNT')) {
        if (-not [string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable($varName))) {
            return $true
        }
    }
    return $false
}

function Get-InProgressRebaseBranch {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [string]$GitDir
    )

    $ErrorActionPreference = 'Continue'

    foreach ($stateDir in @('rebase-merge', 'rebase-apply')) {
        $headNamePath = if ($GitDir) {
            [System.IO.Path]::Combine($GitDir, $stateDir, 'head-name')
        } else {
            $resolved = git -C $Path rev-parse --path-format=absolute --git-path "$stateDir/head-name" 2>$null
            if ($LASTEXITCODE -ne 0 -or (-not $resolved)) { continue }
            ConvertTo-NativeGitPath $resolved
        }

        if (-not [System.IO.File]::Exists($headNamePath)) { continue }
        $headName = ([System.IO.File]::ReadAllText($headNamePath)).TrimEnd("`r", "`n")
        if (-not $headName.StartsWith('refs/heads/', [System.StringComparison]::Ordinal)) { continue }

        $branchName = $headName.Substring('refs/heads/'.Length)
        $null = git check-ref-format --branch $branchName 2>$null
        if ($LASTEXITCODE -eq 0) {
            return $branchName
        }
    }

    return $null
}

function Get-GitOriginUrlFast {
    param(
        [Parameter(Mandatory)]
        [string]$TargetPath,

        [string]$GitCommonDir
    )

    if ($GitCommonDir -and (-not (Test-GitOriginConfigEnvOverride))) {
        $configPath = [System.IO.Path]::Combine($GitCommonDir, 'config')
        if ([System.IO.File]::Exists($configPath)) {
            $inOrigin = $false
            $originUrl = $null
            $originUrlCount = 0
            $needsGitFallback = $false

            foreach ($rawLine in [System.IO.File]::ReadLines($configPath)) {
                $line = $rawLine.Trim()
                if ($line.Length -eq 0 -or $line[0] -eq '#' -or $line[0] -eq ';') { continue }

                if ($line[0] -eq '[') {
                    if ($line -match '^\[(?:include|includeif|url)\b') {
                        $needsGitFallback = $true
                        break
                    }
                    $inOrigin = ($line -cmatch '^\[remote\s+"origin"\]\s*$')
                    continue
                }

                if ($inOrigin -and ($line -match '^url\s*=\s*(.+)$')) {
                    $originUrlCount++
                    if ($originUrlCount -gt 1) {
                        $needsGitFallback = $true
                        break
                    }
                    $value = $Matches[1].Trim()
                    if ($value.Length -ge 2 -and $value[0] -eq '"' -and $value[$value.Length - 1] -eq '"') {
                        $needsGitFallback = $true
                        break
                    }
                    $originUrl = $value
                }
            }

            if (-not $needsGitFallback) {
                return $originUrl
            }
        }
    }

    $ErrorActionPreference = 'Continue'
    $remoteUrl = git -C $TargetPath remote get-url origin 2>$null
    if ($LASTEXITCODE -eq 0 -and $remoteUrl) {
        return "$remoteUrl"
    }

    return $null
}

function Get-GitStashCountFast {
    param(
        [Parameter(Mandatory)]
        [string]$TargetPath,

        [string]$GitCommonDir
    )

    if ($GitCommonDir -and (-not [System.IO.Directory]::Exists([System.IO.Path]::Combine($GitCommonDir, 'reftable')))) {
        $stashRef = [System.IO.Path]::Combine($GitCommonDir, 'refs', 'stash')
        $stashLog = [System.IO.Path]::Combine($GitCommonDir, 'logs', 'refs', 'stash')
        if ((-not [System.IO.File]::Exists($stashRef)) -and (-not [System.IO.File]::Exists($stashLog))) {
            $packedRefs = [System.IO.Path]::Combine($GitCommonDir, 'packed-refs')
            $hasPackedStash = $false
            if ([System.IO.File]::Exists($packedRefs)) {
                foreach ($line in [System.IO.File]::ReadLines($packedRefs)) {
                    if ($line.EndsWith(' refs/stash', [System.StringComparison]::Ordinal)) {
                        $hasPackedStash = $true
                        break
                    }
                }
            }
            if (-not $hasPackedStash) {
                return 0
            }
        }
    }

    $ErrorActionPreference = 'Continue'
    $stashOutput = git -C $TargetPath rev-list --walk-reflogs --count refs/stash 2>$null
    if ($LASTEXITCODE -eq 0 -and $stashOutput) {
        return [int]$stashOutput
    }

    return 0
}

function Get-GitStatusSummary {
    <#
    .SYNOPSIS
        Get a summary of the current or specified git repository status.
    #>
    [OutputType('GitStatusSummary')]
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('RepositoryPath', 'RepoPath')]
        [string]$Path
    )

    process {
        $targetPath = if ($Path) {
            (Resolve-Path -LiteralPath $Path -ErrorAction Stop | Select-Object -First 1).ProviderPath
        } else {
            (Get-Location).ProviderPath
        }

        $ErrorActionPreference = 'Continue'
        $revParse = @(git -C $targetPath rev-parse --is-inside-work-tree --path-format=absolute --git-dir --git-common-dir --show-toplevel 2>$null)
        if ($LASTEXITCODE -ne 0 -or $revParse.Count -lt 4 -or $revParse[0] -cne 'true') {
            return [PSCustomObject]@{
                PSTypeName      = 'GitStatusSummary'
                IsGitRepo       = $false
                RepoName        = $null
                Branch          = $null
                Upstream        = $null
                WorktreePath    = $null
                RelativePath    = $null
                AheadBy         = 0
                BehindBy        = 0
                UpstreamGone    = $false
                Operation       = $null
                IndexAdded      = 0
                IndexModified   = 0
                IndexDeleted    = 0
                WorkingAdded    = 0
                WorkingModified = 0
                WorkingDeleted  = 0
                Conflicts       = 0
                Untracked       = 0
                StashCount      = 0
                HasChanges      = $false
                StatusString    = $null
            }
        }

        $gitDir = ConvertTo-NativeGitPath $revParse[1]
        $gitCommonDir = ConvertTo-NativeGitPath $revParse[2]
        $toplevel = ConvertTo-NativeGitPath $revParse[3]

        $lines = @(git -C $targetPath status --porcelain=v1 --branch 2>$null)
        $branch = $null
        $upstream = $null
        $ahead = 0
        $behind = 0
        $upstreamGone = $false
        $idxA = 0
        $idxM = 0
        $idxD = 0
        $wrkA = 0
        $wrkM = 0
        $wrkD = 0
        $untracked = 0
        $conflicts = 0

        foreach ($line in $lines) {
            if ($null -eq $line) { continue }
            if ($line.StartsWith('## ')) {
                $branchLine = $line.Substring(3)
                if ($branchLine -match '^(.+?)\.\.\.(.+?)(?:\s+\[(.+)\])?$') {
                    $branch = $Matches[1]
                    $upstream = $Matches[2]
                    $trackInfo = $Matches[3]
                    if ($trackInfo) {
                        if ($trackInfo -match 'ahead (\d+)') { $ahead = [int]$Matches[1] }
                        if ($trackInfo -match 'behind (\d+)') { $behind = [int]$Matches[1] }
                        if ($trackInfo -match 'gone') { $upstreamGone = $true }
                    }
                } elseif ($branchLine -match '^No commits yet on (.+)$') {
                    $branch = $Matches[1].Trim()
                } elseif ($branchLine -match '^(.+?)$') {
                    $branch = $branchLine.Trim()
                    if ($branch -eq 'HEAD (no branch)') { $branch = 'HEAD' }
                }
                continue
            }

            if ($line.Length -lt 2) { continue }
            $x = $line[0]
            $y = $line[1]

            if ($x -eq '?' -and $y -eq '?') {
                $untracked++
                continue
            }

            if ($x -eq 'U' -or $y -eq 'U' -or ($x -eq 'A' -and $y -eq 'A') -or ($x -eq 'D' -and $y -eq 'D')) {
                $conflicts++
                continue
            }

            switch ($x) {
                'A' { $idxA++ }
                'M' { $idxM++ }
                'T' { $idxM++ }
                'R' { $idxM++ }
                'C' { $idxA++ }
                'D' { $idxD++ }
            }

            switch ($y) {
                'M' { $wrkM++ }
                'T' { $wrkM++ }
                'D' { $wrkD++ }
                'A' { $wrkA++ }
            }
        }

        $operation = if ($gitDir) {
            $rebaseMergePath = [System.IO.Path]::Combine($gitDir, 'rebase-merge')
            $rebaseApplyPath = [System.IO.Path]::Combine($gitDir, 'rebase-apply')
            if ([System.IO.Directory]::Exists($rebaseMergePath)) {
                $msgnumPath = [System.IO.Path]::Combine($rebaseMergePath, 'msgnum')
                $endPath = [System.IO.Path]::Combine($rebaseMergePath, 'end')
                $interactivePath = [System.IO.Path]::Combine($rebaseMergePath, 'interactive')
                $step = if ([System.IO.File]::Exists($msgnumPath)) { ([System.IO.File]::ReadAllText($msgnumPath)).Trim() }
                $total = if ([System.IO.File]::Exists($endPath)) { ([System.IO.File]::ReadAllText($endPath)).Trim() }
                $type = if ([System.IO.File]::Exists($interactivePath)) { 'REBASE-i' } else { 'REBASE-m' }
                if ($step -and $total) { "$type $step/$total" } else { $type }
            } elseif ([System.IO.Directory]::Exists($rebaseApplyPath)) {
                $nextPath = [System.IO.Path]::Combine($rebaseApplyPath, 'next')
                $lastPath = [System.IO.Path]::Combine($rebaseApplyPath, 'last')
                $rebasingPath = [System.IO.Path]::Combine($rebaseApplyPath, 'rebasing')
                $applyingPath = [System.IO.Path]::Combine($rebaseApplyPath, 'applying')
                $step = if ([System.IO.File]::Exists($nextPath)) { ([System.IO.File]::ReadAllText($nextPath)).Trim() }
                $total = if ([System.IO.File]::Exists($lastPath)) { ([System.IO.File]::ReadAllText($lastPath)).Trim() }
                $type = if ([System.IO.File]::Exists($rebasingPath)) {
                    'REBASE'
                } elseif ([System.IO.File]::Exists($applyingPath)) {
                    'AM'
                } else {
                    'AM/REBASE'
                }
                if ($step -and $total) { "$type $step/$total" } else { $type }
            } elseif ([System.IO.File]::Exists([System.IO.Path]::Combine($gitDir, 'MERGE_HEAD'))) {
                'MERGING'
            } elseif ([System.IO.File]::Exists([System.IO.Path]::Combine($gitDir, 'REVERT_HEAD'))) {
                'REVERTING'
            } elseif ([System.IO.File]::Exists([System.IO.Path]::Combine($gitDir, 'CHERRY_PICK_HEAD'))) {
                'CHERRY-PICKING'
            } elseif ([System.IO.File]::Exists([System.IO.Path]::Combine($gitDir, 'BISECT_LOG'))) {
                'BISECTING'
            }
        }

        if (($operation -like 'REBASE*') -and ($branch -eq 'HEAD')) {
            $rebaseBranch = Get-InProgressRebaseBranch -Path $targetPath -GitDir $gitDir
            if ($rebaseBranch) {
                $branch = $rebaseBranch
            }
        }

        $remoteUrl = Get-GitOriginUrlFast -TargetPath $targetPath -GitCommonDir $gitCommonDir
        $repoName = if ($remoteUrl) {
            ($remoteUrl.Substring($remoteUrl.LastIndexOf('/') + 1)) -replace '\.git$', ''
        } elseif ($toplevel) {
            Split-Path -Path $toplevel -Leaf
        } else {
            ''
        }

        $stashCount = Get-GitStashCountFast -TargetPath $targetPath -GitCommonDir $gitCommonDir

        $relativePath = ''
        if ($toplevel -and $targetPath.StartsWith($toplevel, [System.StringComparison]::OrdinalIgnoreCase)) {
            $relativePath = $targetPath.Substring($toplevel.Length)
        }

        $symUp = [string][char]0x2191
        $symDown = [string][char]0x2193
        $symIdent = [string][char]0x2261
        $symGone = [string][char]0x00D7

        $relation = if ($ahead -gt 0 -and $behind -gt 0) {
            "${symDown}${behind} ${symUp}${ahead}"
        } elseif ($ahead -gt 0) {
            "${symUp}${ahead}"
        } elseif ($behind -gt 0) {
            "${symDown}${behind}"
        } elseif ($upstreamGone) {
            $symGone
        } elseif ($upstream) {
            $symIdent
        } else {
            ''
        }

        $hasIndex = ($idxA + $idxM + $idxD) -gt 0
        $hasWorking = ($wrkA + $wrkM + $wrkD) -gt 0
        $hasUntracked = $untracked -gt 0
        $hasConflicts = $conflicts -gt 0

        $sb = New-Object System.Text.StringBuilder('[')
        [void]$sb.Append($branch)
        if ($operation) { [void]$sb.Append("|$operation") }
        if ($relation) { [void]$sb.Append(" $relation") }
        if ($hasIndex) { [void]$sb.Append(" +$idxA ~$idxM -$idxD") }
        if ($hasIndex -or $hasWorking) { [void]$sb.Append(' |') }
        if ($hasWorking) { [void]$sb.Append(" +$wrkA ~$wrkM -$wrkD") }
        if ($hasConflicts) { [void]$sb.Append(" !$conflicts") }
        if ($hasUntracked) { [void]$sb.Append(' ?') }
        [void]$sb.Append(']')

        return [PSCustomObject]@{
            PSTypeName      = 'GitStatusSummary'
            IsGitRepo       = $true
            RepoName        = $repoName
            Branch          = $branch
            Upstream        = $upstream
            WorktreePath    = $toplevel
            RelativePath    = $relativePath
            AheadBy         = $ahead
            BehindBy        = $behind
            UpstreamGone    = $upstreamGone
            Operation       = $operation
            IndexAdded      = $idxA
            IndexModified   = $idxM
            IndexDeleted    = $idxD
            WorkingAdded    = $wrkA
            WorkingModified = $wrkM
            WorkingDeleted  = $wrkD
            Conflicts       = $conflicts
            Untracked       = $untracked
            StashCount      = $stashCount
            HasChanges      = ($hasIndex -or $hasWorking -or $hasUntracked -or $hasConflicts)
            StatusString    = $sb.ToString()
        }
    }
}
