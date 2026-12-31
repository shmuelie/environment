<#
.SYNOPSIS
    -NoProfile bootstrap for wtmux PowerShell popups isolated from the parent status bar.
.DESCRIPTION
    Validates inherited WTMUX / WTMUX_PANE environment variables, confirms the
    wtmux server process is live, verifies the popup working directory, and
    launches a profile-enabled child pwsh.exe with child-only WTMUX_POPUP_CONTEXT.
    Supports -WhatIf via SupportsShouldProcess.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$PaneDirectory
)

$testInteractivePath = Join-Path -Path $PSScriptRoot -ChildPath 'Test-Interactive.ps1'
if (Test-Path -LiteralPath $testInteractivePath) {
    . $testInteractivePath
}

function Test-UnsafePopupPath {
    [OutputType([bool])]
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return $false
    }

    if ($Value.IndexOf('"') -ge 0) {
        return $true
    }

    foreach ($ch in $Value.ToCharArray()) {
        $code = [int][char]$ch
        if (($code -ge 0x00 -and $code -le 0x1F) -or ($code -ge 0x7F -and $code -le 0x9F)) {
            return $true
        }
    }

    return $false
}

function Show-PopupStartupFailure {
    param([string]$Message)

    Write-Error -Message $Message -ErrorAction Continue
    $isInteractive = if ($null -ne (Get-Command -Name Test-Interactive -ErrorAction Ignore)) {
        [bool](Test-Interactive -HostUI)
    } else {
        [Environment]::UserInteractive
    }

    if ($isInteractive -and ($null -ne $Host.UI)) {
        try {
            $choices = @(New-Object System.Management.Automation.Host.ChoiceDescription '&Close', 'Close this popup')
            [void]$Host.UI.PromptForChoice('wtmux popup error', $Message, $choices, 0)
        } catch {
            Write-Verbose "Interactive error prompt unavailable: $_"
        }
    }
}

$wtmux = [Environment]::GetEnvironmentVariable('WTMUX')
$wtmuxPane = [Environment]::GetEnvironmentVariable('WTMUX_PANE')
if ([string]::IsNullOrWhiteSpace($wtmux) -or [string]::IsNullOrWhiteSpace($wtmuxPane)) {
    Show-PopupStartupFailure -Message 'Start-WtmuxPopup.ps1 requires inherited WTMUX and WTMUX_PANE environment variables.'
    exit 1
}

if ($wtmuxPane -cnotmatch '^%[1-9]\d*$') {
    Show-PopupStartupFailure -Message "Invalid WTMUX_PANE value: '$wtmuxPane'. Expected format '%<positive-integer>'."
    exit 1
}

# Validate live wtmux server process from WTMUX (<socket>,<pid>,<session> or <pid>,<session>)
$wtmuxParts = $wtmux.Split(',')
$serverPidText = if ($wtmuxParts.Length -ge 3) { $wtmuxParts[1].Trim() } elseif ($wtmuxParts.Length -eq 2) { $wtmuxParts[0].Trim() } else { '' }
$serverPid = 0
$serverLive = $false
if ([int]::TryParse($serverPidText, [ref]$serverPid) -and $serverPid -gt 0) {
    try {
        $serverProc = Get-Process -Id $serverPid -ErrorAction Stop
        $procName = ([System.IO.Path]::GetFileName($serverProc.ProcessName) -replace '\.exe$', '').ToLowerInvariant()
        $serverLive = ($procName -eq 'wtmux')
    } catch {
        $serverLive = $false
    }
}

if (-not $serverLive) {
    Show-PopupStartupFailure -Message "wtmux server process '$serverPidText' from WTMUX is not running."
    exit 1
}

if ($PSBoundParameters.ContainsKey('PaneDirectory') -and (Test-UnsafePopupPath -Value $PaneDirectory)) {
    Show-PopupStartupFailure -Message 'Invalid popup directory: control characters and double quotes are not allowed.'
    exit 1
}

$targetDir = if (-not [string]::IsNullOrWhiteSpace($PaneDirectory)) {
    $PaneDirectory.Trim()
} else {
    $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
}

if (Test-UnsafePopupPath -Value $targetDir) {
    Show-PopupStartupFailure -Message 'Invalid popup directory: control characters and double quotes are not allowed.'
    exit 1
}

if ([string]::IsNullOrWhiteSpace($targetDir) -or
    (-not [System.IO.Path]::IsPathRooted($targetDir)) -or
    (-not (Test-Path -LiteralPath $targetDir -PathType Container))) {
    Show-PopupStartupFailure -Message "Invalid or missing popup directory: '$targetDir'."
    exit 1
}

$pwshCommand = Get-Command -Name 'pwsh.exe' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
if ($null -eq $pwshCommand) {
    $pwshCommand = Get-Command -Name 'pwsh' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
}
if ($null -eq $pwshCommand) {
    Show-PopupStartupFailure -Message 'Unable to locate pwsh executable on PATH.'
    exit 1
}

if (-not $PSCmdlet.ShouldProcess($targetDir, "Launch wtmux popup shell ($($pwshCommand.Source) -NoLogo)")) {
    exit 0
}

$popupContext = "$wtmux|$wtmuxPane"
$childExitCode = 1

try {
    $startProcessParams = (Get-Command -Name Start-Process -ErrorAction Ignore).Parameters
    if (($PSVersionTable.PSVersion.Major -ge 7) -and ($null -ne $startProcessParams) -and $startProcessParams.ContainsKey('Environment')) {
        $childEnv = @{}
        foreach ($entry in [Environment]::GetEnvironmentVariables().GetEnumerator()) {
            $childEnv[[string]$entry.Key] = [string]$entry.Value
        }
        $childEnv['WTMUX_POPUP_CONTEXT'] = $popupContext

        $childProc = Start-Process -FilePath $pwshCommand.Source -ArgumentList @('-NoLogo') -WorkingDirectory $targetDir -NoNewWindow -Wait -PassThru -Environment $childEnv
        if ($null -ne $childProc) {
            $childExitCode = [int]$childProc.ExitCode
        }
    } else {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $pwshCommand.Source
        $psi.Arguments = '-NoLogo'
        $psi.WorkingDirectory = $targetDir
        $psi.UseShellExecute = $false
        $psi.EnvironmentVariables['WTMUX_POPUP_CONTEXT'] = $popupContext

        $childProc = [System.Diagnostics.Process]::Start($psi)
        if ($null -ne $childProc) {
            try {
                $childProc.WaitForExit()
                $childExitCode = [int]$childProc.ExitCode
            } finally {
                $childProc.Dispose()
            }
        }
    }
} catch {
    Show-PopupStartupFailure -Message "Failed to launch popup shell: $_"
    exit 1
}

exit $childExitCode
