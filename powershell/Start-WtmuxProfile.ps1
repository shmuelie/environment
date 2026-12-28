<#
.SYNOPSIS
    Per-tab wtmux launcher for Windows Terminal profiles.
.DESCRIPTION
    Reads WTMUX_PROFILE_SESSION, WTMUX_PROFILE_COMMAND, and
    WTMUX_PROFILE_NOFALLBACK (overridable via parameters), expands %VAR%
    references, starts a tab-unique '<base>-<pid>' wtmux session, and falls
    back to running the raw command if wtmux is missing or fails fast to start
    (unless -NoFallback is specified).
#>
[CmdletBinding()]
param(
    [string]$Session,
    [string]$Command,
    [string]$Directory,
    [switch]$NoFallback
)

$effectiveSession = if (-not [string]::IsNullOrWhiteSpace($Session)) {
    $Session
} else {
    [Environment]::GetEnvironmentVariable('WTMUX_PROFILE_SESSION')
}

$effectiveCommand = if (-not [string]::IsNullOrWhiteSpace($Command)) {
    $Command
} else {
    [Environment]::GetEnvironmentVariable('WTMUX_PROFILE_COMMAND')
}

$effectiveNoFallback = [bool]$NoFallback
if (-not $PSBoundParameters.ContainsKey('NoFallback')) {
    $envNoFallback = [Environment]::GetEnvironmentVariable('WTMUX_PROFILE_NOFALLBACK')
    if (-not [string]::IsNullOrWhiteSpace($envNoFallback)) {
        $trimmed = $envNoFallback.Trim()
        if ($trimmed -eq '1' -or $trimmed.Equals('true', [System.StringComparison]::OrdinalIgnoreCase)) {
            $effectiveNoFallback = $true
        }
    }
}

if (-not [string]::IsNullOrWhiteSpace($effectiveSession)) {
    $effectiveSession = [Environment]::ExpandEnvironmentVariables($effectiveSession).Trim()
    $effectiveSession = $effectiveSession -replace '[^A-Za-z0-9_.-]', '_'
}
if ([string]::IsNullOrWhiteSpace($effectiveSession)) {
    $effectiveSession = 'pwsh'
}

if (-not [string]::IsNullOrWhiteSpace($effectiveCommand)) {
    $effectiveCommand = [Environment]::ExpandEnvironmentVariables($effectiveCommand).Trim()
}

if (-not [string]::IsNullOrWhiteSpace($Directory)) {
    $expandedDir = [Environment]::ExpandEnvironmentVariables($Directory).Trim()
    if (Test-Path -LiteralPath $expandedDir -PathType Container) {
        Set-Location -LiteralPath $expandedDir
    }
}
$workingDir = (Get-Location).Path

function Invoke-RawProfileCommand {
    param([string]$RawCommand)

    if (-not [string]::IsNullOrWhiteSpace($RawCommand)) {
        if (($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows) {
            & $env:ComSpec /c $RawCommand
        } else {
            & /bin/sh -c $RawCommand
        }
        [Environment]::Exit([int]$LASTEXITCODE)
    }

    $shellExe = if ($null -ne (Get-Command -Name 'pwsh' -CommandType Application -ErrorAction Ignore | Select-Object -First 1)) {
        'pwsh'
    } else {
        'powershell.exe'
    }
    & $shellExe -NoLogo
    [Environment]::Exit([int]$LASTEXITCODE)
}

$alreadyInWtmux = -not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable('WTMUX'))
$wtmuxExe = if (-not $alreadyInWtmux) {
    Get-Command -Name 'wtmux' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
} else {
    $null
}

if ($alreadyInWtmux -or ($null -eq $wtmuxExe)) {
    if ($effectiveNoFallback) {
        return
    }
    Invoke-RawProfileCommand -RawCommand $effectiveCommand
}

$sessionName = "$effectiveSession-$PID"
$wtmuxArgs = @('new-session', '-s', $sessionName)
if (-not [string]::IsNullOrWhiteSpace($effectiveCommand)) {
    $wtmuxArgs += @('-c', $effectiveCommand)
}
if (-not [string]::IsNullOrWhiteSpace($workingDir)) {
    $wtmuxArgs += @('-d', $workingDir)
}

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
& $wtmuxExe.Source @wtmuxArgs
$wtmuxExitCode = $LASTEXITCODE
$stopwatch.Stop()

if (($wtmuxExitCode -eq 0) -or ($stopwatch.Elapsed.TotalSeconds -ge 1)) {
    [Environment]::Exit(0)
}

if ($effectiveNoFallback) {
    return
}

Invoke-RawProfileCommand -RawCommand $effectiveCommand
