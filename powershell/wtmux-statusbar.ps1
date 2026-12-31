$script:WtmuxPendingUpdates = New-Object 'System.Collections.Generic.List[object]'

function Get-GitAnsiSegment {
    <#
    .SYNOPSIS
        Build an ANSI-colored Git status segment from a Get-GitStatusSummary object.
    .DESCRIPTION
        Pure-ASCII, Windows PowerShell 5.1 and PowerShell 7.4 compatible renderer
        matching the Shmuelie.Git prompt color and symbol conventions.
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Summary,

        [string]$DisplayName,

        [bool]$IncludeCounts = $true,

        [switch]$CwdOverridden
    )

    if ($null -eq $Summary -or (-not $Summary.IsGitRepo)) {
        return ''
    }

    $esc = [string][char]0x1B
    $reset = "${esc}[0m"
    $cCyan = "${esc}[36m"
    $cGreen = "${esc}[32m"
    $cRed = "${esc}[31m"
    $cBrightRed = "${esc}[91m"
    $cBrightGreen = "${esc}[92m"
    $cBrightYellow = "${esc}[93m"
    $cBrightBlue = "${esc}[94m"
    $cBrightMagenta = "${esc}[95m"
    $cBrightCyan = "${esc}[96m"

    $symUp = [string][char]0x2191
    $symDown = [string][char]0x2193
    $symIdent = [string][char]0x2261
    $symGone = [string][char]0x00D7
    $symOverride = [string][char]0x21AA

    $ahead = [int]$Summary.AheadBy
    $behind = [int]$Summary.BehindBy
    $upstreamGone = [bool]$Summary.UpstreamGone
    $upstream = $Summary.Upstream

    $branchColor = if ($upstreamGone) {
        $cCyan
    } elseif ($ahead -gt 0 -and $behind -gt 0) {
        $cBrightYellow
    } elseif ($ahead -gt 0) {
        $cBrightGreen
    } elseif ($behind -gt 0) {
        $cBrightRed
    } else {
        $cBrightCyan
    }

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

    $repoLabel = if ($PSBoundParameters.ContainsKey('DisplayName')) {
        $DisplayName
    } else {
        $Summary.RepoName
    }

    $sb = New-Object System.Text.StringBuilder
    if ($CwdOverridden) {
        [void]$sb.Append("${cBrightMagenta}${symOverride} ")
    }
    if (-not [string]::IsNullOrWhiteSpace($repoLabel)) {
        [void]$sb.Append("${cBrightBlue}${repoLabel} ")
    }

    [void]$sb.Append("${cBrightYellow}[")
    [void]$sb.Append("${branchColor}$($Summary.Branch)")
    if (-not [string]::IsNullOrWhiteSpace($Summary.Operation)) {
        [void]$sb.Append("${cBrightMagenta}|$($Summary.Operation)")
    }
    if ($relation) {
        [void]$sb.Append("${branchColor} ${relation}")
    }

    if ($IncludeCounts) {
        $idxA = [int]$Summary.IndexAdded
        $idxM = [int]$Summary.IndexModified
        $idxD = [int]$Summary.IndexDeleted
        $wrkA = [int]$Summary.WorkingAdded + [int]$Summary.Untracked
        $wrkM = [int]$Summary.WorkingModified
        $wrkD = [int]$Summary.WorkingDeleted
        $conflicts = [int]$Summary.Conflicts

        $hasIndex = ($idxA + $idxM + $idxD) -gt 0
        $hasWorking = ($wrkA + $wrkM + $wrkD) -gt 0

        if ($hasIndex) {
            [void]$sb.Append("${cGreen} +${idxA} ~${idxM} -${idxD}")
        }
        if ($hasIndex -or $hasWorking) {
            [void]$sb.Append("${cBrightYellow} |")
        }
        if ($hasWorking) {
            [void]$sb.Append("${cRed} +${wrkA} ~${wrkM} -${wrkD}")
        }
        if ($conflicts -gt 0) {
            [void]$sb.Append("${cBrightRed} !${conflicts}")
        }
    }

    [void]$sb.Append("${cBrightYellow}]${reset}")
    return $sb.ToString()
}

function ConvertTo-WtmuxMarkup {
    <#
    .SYNOPSIS
        Convert ANSI SGR sequences into wtmux status-bar markup safely.
    .DESCRIPTION
        Escapes literal '#' as '##' and '%' as '%%' (for strftime safety) before
        generating #[fg=colourN] / #[default] directives, and strips unknown OSC
        and CSI escape sequences.
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return ''
    }

    $esc = [string][char]0x1B
    $bel = [string][char]0x07

    # Escape literal '#' and '%' before emitting wtmux format directives
    $escaped = $Text.Replace('#', '##').Replace('%', '%%')

    # Strip OSC sequences (ESC ] ... BEL or ESC \)
    $oscPattern = [regex]::Escape($esc) + '\][^\x07\x1B]*(?:' + [regex]::Escape($bel) + '|' + [regex]::Escape($esc) + '\\)'
    $escaped = [regex]::Replace($escaped, $oscPattern, '')

    # Map ANSI SGR sequences (ESC [ ... m) to wtmux #[...] markup
    $sgrPattern = [regex]::Escape($esc) + '\[([0-9;]*)m'
    $converted = [regex]::Replace($escaped, $sgrPattern, {
        param($match)
        $rawParams = $match.Groups[1].Value
        if ([string]::IsNullOrEmpty($rawParams)) {
            return '#[default]'
        }

        $codes = $rawParams.Split(';')
        $tokens = New-Object 'System.Collections.Generic.List[string]'
        $i = 0
        while ($i -lt $codes.Length) {
            $parsed = 0
            if (-not [int]::TryParse($codes[$i], [ref]$parsed)) {
                $i++
                continue
            }

            if ($parsed -eq 0) {
                $tokens.Add('default')
            } elseif ($parsed -eq 1) {
                $tokens.Add('bold')
            } elseif ($parsed -eq 2) {
                $tokens.Add('dim')
            } elseif ($parsed -eq 22) {
                $tokens.Add('nobold')
                $tokens.Add('nodim')
            } elseif ($parsed -ge 30 -and $parsed -le 37) {
                $tokens.Add("fg=colour$($parsed - 30)")
            } elseif ($parsed -eq 39) {
                $tokens.Add('fg=default')
            } elseif ($parsed -ge 40 -and $parsed -le 47) {
                $tokens.Add("bg=colour$($parsed - 40)")
            } elseif ($parsed -eq 49) {
                $tokens.Add('bg=default')
            } elseif ($parsed -ge 90 -and $parsed -le 97) {
                $tokens.Add("fg=colour$($parsed - 90 + 8)")
            } elseif ($parsed -ge 100 -and $parsed -le 107) {
                $tokens.Add("bg=colour$($parsed - 100 + 8)")
            } elseif (($parsed -eq 38 -or $parsed -eq 48) -and ($i + 2 -lt $codes.Length)) {
                $target = if ($parsed -eq 38) { 'fg' } else { 'bg' }
                $mode = 0
                if ([int]::TryParse($codes[$i + 1], [ref]$mode)) {
                    if ($mode -eq 5) {
                        $colorIdx = 0
                        if ([int]::TryParse($codes[$i + 2], [ref]$colorIdx) -and $colorIdx -ge 0 -and $colorIdx -le 255) {
                            $tokens.Add("${target}=colour${colorIdx}")
                        }
                        $i += 2
                    } elseif ($mode -eq 2 -and ($i + 4 -lt $codes.Length)) {
                        $r = 0; $g = 0; $b = 0
                        if ([int]::TryParse($codes[$i + 2], [ref]$r) -and
                            [int]::TryParse($codes[$i + 3], [ref]$g) -and
                            [int]::TryParse($codes[$i + 4], [ref]$b)) {
                            $r = [Math]::Max(0, [Math]::Min(255, $r))
                            $g = [Math]::Max(0, [Math]::Min(255, $g))
                            $b = [Math]::Max(0, [Math]::Min(255, $b))
                            $tokens.Add(('{0}=#{1:x2}{2:x2}{3:x2}' -f $target, $r, $g, $b))
                        }
                        $i += 4
                    }
                }
            }
            $i++
        }

        if ($tokens.Count -eq 0) {
            return ''
        }
        return '#[' + ($tokens -join ',') + ']'
    })

    # Strip any remaining unknown CSI sequences and stray ESC bytes
    $csiPattern = [regex]::Escape($esc) + '\[[0-9;?]*[ -/]*[@-~]'
    $converted = [regex]::Replace($converted, $csiPattern, '')
    $converted = $converted.Replace($esc, '')

    return $converted
}

function Test-WtmuxStatusBarOwner {
    <#
    .SYNOPSIS
        Returns $true when the current shell owns its wtmux session status bar.
    .DESCRIPTION
        Returns $true only when WTMUX is set and the process is not a descendant
        of a wtmux popup bound to the same WTMUX|WTMUX_PANE identity.
    #>
    [OutputType([bool])]
    [CmdletBinding()]
    param()

    $wtmux = [Environment]::GetEnvironmentVariable('WTMUX')
    if ([string]::IsNullOrWhiteSpace($wtmux)) {
        return $false
    }

    $pane = [Environment]::GetEnvironmentVariable('WTMUX_PANE')
    $popupContext = [Environment]::GetEnvironmentVariable('WTMUX_POPUP_CONTEXT')
    if ($popupContext -ceq "$wtmux|$pane") {
        return $false
    }

    return $true
}

function Get-WtmuxSessionIdentity {
    [OutputType([string])]
    [CmdletBinding()]
    param()

    $wtmux = [Environment]::GetEnvironmentVariable('WTMUX')
    if ([string]::IsNullOrWhiteSpace($wtmux)) {
        return $null
    }

    $parts = $wtmux.Split(',')
    $serverPid = '0'
    $sessionId = '0'
    if ($parts.Length -ge 3) {
        $serverPid = $parts[1].Trim()
        $sessionId = $parts[2].Trim()
    } elseif ($parts.Length -eq 2) {
        $serverPid = $parts[0].Trim()
        $sessionId = $parts[1].Trim()
    } else {
        $sessionId = $parts[0].Trim()
    }

    $startTicks = '0'
    $pidInt = 0
    if ([int]::TryParse($serverPid, [ref]$pidInt) -and $pidInt -gt 0) {
        try {
            $proc = Get-Process -Id $pidInt -ErrorAction Stop
            $startTicks = [string]$proc.StartTime.ToUniversalTime().Ticks
        } catch {
            $startTicks = '0'
        }
    }

    $rawIdentity = "${serverPid}-${startTicks}-${sessionId}"
    return ($rawIdentity -replace '[^A-Za-z0-9_.-]', '_')
}

function Read-WtmuxStatusCache {
    [OutputType([hashtable])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$CacheFile
    )

    $state = @{}
    if (-not (Test-Path -LiteralPath $CacheFile)) {
        return $state
    }

    try {
        $raw = [System.IO.File]::ReadAllText($CacheFile, [System.Text.Encoding]::UTF8)
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $parsed = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
            if ($null -ne $parsed) {
                if ($parsed.PSObject.Properties['Left']) {
                    $state['Left'] = [string]$parsed.Left
                }
                if ($parsed.PSObject.Properties['Right']) {
                    $state['Right'] = [string]$parsed.Right
                }
            }
        }
    } catch {
        Write-Verbose "Failed to read wtmux status cache '$CacheFile': $_"
    }

    return $state
}

function Write-WtmuxStatusCacheAtomic {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$CacheFile,

        [Parameter(Mandatory)]
        [hashtable]$State
    )

    $dir = Split-Path -Path $CacheFile -Parent
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }

    $json = ConvertTo-Json -InputObject $State -Compress
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $tmpFile = "$CacheFile.$PID.$([Guid]::NewGuid().ToString('N')).tmp"
    $backupFile = "$CacheFile.$PID.$([Guid]::NewGuid().ToString('N')).bak"

    try {
        [System.IO.File]::WriteAllText($tmpFile, $json, $utf8NoBom)
        if (Test-Path -LiteralPath $CacheFile) {
            # PS 5.1-safe non-null backup path for [IO.File]::Replace
            [System.IO.File]::Replace($tmpFile, $CacheFile, $backupFile)
        } else {
            [System.IO.File]::Move($tmpFile, $CacheFile)
        }
    } finally {
        if (Test-Path -LiteralPath $tmpFile) {
            Remove-Item -LiteralPath $tmpFile -Force -ErrorAction Ignore
        }
        if (Test-Path -LiteralPath $backupFile) {
            Remove-Item -LiteralPath $backupFile -Force -ErrorAction Ignore
        }
    }
}

function Invoke-WithWtmuxCacheMutex {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Identity,

        [Parameter(Mandatory)]
        [scriptblock]$Action
    )

    $mutexName = "Local\WtmuxStatus.$Identity"
    $mutex = $null
    $acquired = $false
    try {
        $mutex = New-Object System.Threading.Mutex($false, $mutexName)
        try {
            $acquired = $mutex.WaitOne(2000)
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
        if ($acquired) {
            & $Action
        }
    } catch {
        Write-Verbose "wtmux status mutex operation failed: $_"
    } finally {
        if ($acquired -and ($null -ne $mutex)) {
            try { $mutex.ReleaseMutex() } catch { Write-Verbose "Mutex release failed: $_" }
        }
        if ($null -ne $mutex) {
            $mutex.Dispose()
        }
    }
}

function Complete-WtmuxPendingUpdate {
    [CmdletBinding()]
    param()

    if ($null -eq $script:WtmuxPendingUpdates -or $script:WtmuxPendingUpdates.Count -eq 0) {
        return
    }

    for ($i = $script:WtmuxPendingUpdates.Count - 1; $i -ge 0; $i--) {
        $entry = $script:WtmuxPendingUpdates[$i]
        $proc = $entry.Process
        if ($null -eq $proc) {
            $script:WtmuxPendingUpdates.RemoveAt($i)
            continue
        }

        if (-not $proc.HasExited) {
            continue
        }

        $exitCode = $proc.ExitCode
        $proc.Dispose()
        $script:WtmuxPendingUpdates.RemoveAt($i)

        if ($exitCode -eq 0) {
            Invoke-WithWtmuxCacheMutex -Identity $entry.Identity -Action {
                $state = Read-WtmuxStatusCache -CacheFile $entry.CacheFile
                foreach ($key in $entry.Updates.Keys) {
                    $state[$key] = $entry.Updates[$key]
                }
                Write-WtmuxStatusCacheAtomic -CacheFile $entry.CacheFile -State $state
            }
        }
    }
}

function Set-WtmuxStatusBar {
    <#
    .SYNOPSIS
        Push per-session status-left and/or status-right values to wtmux.
    .DESCRIPTION
        Deduplicates writes across processes using a mutex-serialized atomic
        cache keyed by server PID, server start ticks, and session ID. Skips all
        work when Test-WtmuxStatusBarOwner is $false, and never caches failed
        synchronous or asynchronous writes. Returns $true when the update
        succeeded (or matched the cache / launched asynchronously) and $false
        when the update could not run, failed, or timed out.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Status-bar updates are non-destructive UI refreshes invoked per prompt.')]
    [OutputType([bool])]
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$Left,

        [AllowEmptyString()]
        [string]$Right,

        [switch]$Async
    )

    if (-not (Test-WtmuxStatusBarOwner)) {
        return $false
    }

    $hasLeft = $PSBoundParameters.ContainsKey('Left')
    $hasRight = $PSBoundParameters.ContainsKey('Right')
    if ((-not $hasLeft) -and (-not $hasRight)) {
        return $false
    }

    # Reap any finished async children before comparing cached state
    Complete-WtmuxPendingUpdate

    $wtmuxExe = Get-Command -Name 'wtmux' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if ($null -eq $wtmuxExe) {
        return $false
    }

    $identity = Get-WtmuxSessionIdentity
    if ([string]::IsNullOrWhiteSpace($identity)) {
        return $false
    }

    $cacheDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'wtmux-statusbar'
    $cacheFile = Join-Path -Path $cacheDir -ChildPath "$identity.json"

    $pendingUpdates = @{}
    $cacheState = @{ Checked = $false }
    Invoke-WithWtmuxCacheMutex -Identity $identity -Action {
        $cacheState['Checked'] = $true
        $cached = Read-WtmuxStatusCache -CacheFile $cacheFile
        if ($hasLeft) {
            $leftVal = if ($null -eq $Left) { '' } else { $Left }
            if ((-not $cached.ContainsKey('Left')) -or ($cached['Left'] -cne $leftVal)) {
                $pendingUpdates['Left'] = $leftVal
            }
        }
        if ($hasRight) {
            $rightVal = if ($null -eq $Right) { '' } else { $Right }
            if ((-not $cached.ContainsKey('Right')) -or ($cached['Right'] -cne $rightVal)) {
                $pendingUpdates['Right'] = $rightVal
            }
        }
    }

    if (-not $cacheState['Checked']) {
        if ($hasLeft) {
            $pendingUpdates['Left'] = if ($null -eq $Left) { '' } else { $Left }
        }
        if ($hasRight) {
            $pendingUpdates['Right'] = if ($null -eq $Right) { '' } else { $Right }
        }
    }

    if ($pendingUpdates.Count -eq 0) {
        return $true
    }

    # Build per-session set-option arguments (never -g)
    $argParts = New-Object 'System.Collections.Generic.List[string]'
    if ($pendingUpdates.ContainsKey('Left')) {
        $argParts.Add('set-option')
        $argParts.Add('status-left')
        $argParts.Add($pendingUpdates['Left'])
    }
    if ($pendingUpdates.ContainsKey('Right')) {
        if ($argParts.Count -gt 0) {
            $argParts.Add(';')
        }
        $argParts.Add('set-option')
        $argParts.Add('status-right')
        $argParts.Add($pendingUpdates['Right'])
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $wtmuxExe.Source
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    if ($psi.PSObject.Properties['ArgumentList'] -and $null -ne $psi.ArgumentList) {
        foreach ($arg in $argParts) {
            [void]$psi.ArgumentList.Add($arg)
        }
    } else {
        $quotedArgs = foreach ($arg in $argParts) {
            if ($arg -eq '') {
                '""'
            } elseif ($arg -match '[\s"]') {
                '"' + ($arg -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
            } else {
                $arg
            }
        }
        $psi.Arguments = $quotedArgs -join ' '
    }

    $proc = $null
    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
    } catch {
        Write-Verbose "Failed to start wtmux for status update: $_"
        return $false
    }

    if ($null -eq $proc) {
        return $false
    }

    try {
        $proc.BeginOutputReadLine()
        $proc.BeginErrorReadLine()
    } catch {
        Write-Verbose "Async stream drain setup skipped: $_"
    }

    if ($Async) {
        $script:WtmuxPendingUpdates.Add([PSCustomObject]@{
            Process   = $proc
            Identity  = $identity
            CacheFile = $cacheFile
            Updates   = $pendingUpdates
        })
        return $true
    }

    $succeeded = $false
    try {
        if ($proc.WaitForExit(3000)) {
            $succeeded = ($proc.ExitCode -eq 0)
        } else {
            try { $proc.Kill() } catch { Write-Verbose "Failed to stop timed-out wtmux process: $_" }
        }
    } finally {
        $proc.Dispose()
    }

    if ($succeeded) {
        Invoke-WithWtmuxCacheMutex -Identity $identity -Action {
            $state = Read-WtmuxStatusCache -CacheFile $cacheFile
            foreach ($key in $pendingUpdates.Keys) {
                $state[$key] = $pendingUpdates[$key]
            }
            Write-WtmuxStatusCacheAtomic -CacheFile $cacheFile -State $state
        }
    }

    return $succeeded
}
