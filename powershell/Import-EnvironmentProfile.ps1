# Resolve environment script directory (following directory symlinks) and user profile directory
$existingEnvRoot = Get-Variable -Name 'PSEnvironmentRoot' -Scope Global -ErrorAction Ignore
if ($null -eq $existingEnvRoot) {
    $envRootItem = Get-Item -LiteralPath $PSScriptRoot -Force -ErrorAction Ignore
    $resolvedEnvRoot = if ($null -ne $envRootItem -and $envRootItem.PSObject.Properties['ResolvedTarget'] -and $envRootItem.ResolvedTarget) {
        $envRootItem.ResolvedTarget
    } elseif ($null -ne $envRootItem -and $envRootItem.PSObject.Properties['Target'] -and $envRootItem.Target) {
        $rawTarget = @($envRootItem.Target)[0]
        if ([System.IO.Path]::IsPathRooted($rawTarget)) {
            $rawTarget
        } else {
            [System.IO.Path]::GetFullPath((Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath $rawTarget))
        }
    } else {
        $PSScriptRoot
    }
    New-Variable -Name 'PSEnvironmentRoot' -Value $resolvedEnvRoot -Option ReadOnly -Scope Global
    $envRoot = $resolvedEnvRoot
} else {
    $envRoot = $existingEnvRoot.Value
}

$profileRoot = Split-Path -Path $PROFILE -Parent
$existingUserRoot = Get-Variable -Name 'PSUserRoot' -Scope Global -ErrorAction Ignore
if ($null -eq $existingUserRoot) {
    New-Variable -Name 'PSUserRoot' -Value $profileRoot -Option ReadOnly -Scope Global
    $userRoot = $profileRoot
} else {
    $userRoot = $existingUserRoot.Value
}

# Load SSH session helper and clear leaked WTMUX state when inherited through sshd
$sshHelperScript = Join-Path -Path $envRoot -ChildPath 'Test-SshSession.ps1'
if (Test-Path -LiteralPath $sshHelperScript) {
    . $sshHelperScript
}

$sshSessionDetected = ($null -ne (Get-Command -Name Test-SshSession -ErrorAction Ignore)) -and [bool](Test-SshSession)
if (-not (Get-Variable -Name 'IsSshSession' -Scope Global -ErrorAction Ignore)) {
    New-Variable -Name 'IsSshSession' -Value $sshSessionDetected -Option ReadOnly -Scope Global
}

if ($sshSessionDetected -and ($null -ne (Get-Command -Name Clear-StaleSshWtmuxEnvironment -ErrorAction Ignore))) {
    [void](Clear-StaleSshWtmuxEnvironment)
}

# Import installed Shmuelie.* modules on PowerShell 7.4+ Core in canonical order
# (Shmuelie.DotNet immediately follows Shmuelie.Utilities so canonical .NET tool commands win)
if (($PSVersionTable.PSEdition -eq 'Core') -and ($PSVersionTable.PSVersion -ge [version]'7.4')) {
    $shmuelieModules = @(
        'Shmuelie.Utilities',
        'Shmuelie.DotNet',
        'Shmuelie.PackageManagement',
        'Shmuelie.Git',
        'Shmuelie.Copilot',
        'Shmuelie.DevTunnel',
        'Shmuelie.Node',
        'Shmuelie.Tui',
        'Shmuelie.VisualStudio',
        'Shmuelie.WinRT',
        'Shmuelie.Windows',
        'Shmuelie.Dsc'
    )
    foreach ($moduleName in $shmuelieModules) {
        if ($null -eq (Get-Module -Name $moduleName) -and $null -ne (Get-Module -ListAvailable -Name $moduleName)) {
            Import-Module -Name $moduleName -ErrorAction Ignore
        }
    }
}

# Populate current Windows Terminal profile metadata on local Windows sessions
$isWindowsHost = ($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows
if ($isWindowsHost -and
    (-not $sshSessionDetected) -and
    (-not [string]::IsNullOrWhiteSpace($env:WT_PROFILE_ID)) -and
    (-not (Get-Variable -Name 'WTProfile' -Scope Global -ErrorAction Ignore)) -and
    ($null -ne (Get-Command -Name 'Shmuelie.Windows\Get-WindowsTerminalProfile' -ErrorAction Ignore))) {
    try {
        $wtProfileValue = Shmuelie.Windows\Get-WindowsTerminalProfile -Id $env:WT_PROFILE_ID -ErrorAction Ignore
        if ($null -ne $wtProfileValue) {
            New-Variable -Name 'WTProfile' -Value $wtProfileValue -Option ReadOnly -Scope Global
        }
    } catch {
        Write-Verbose "Windows Terminal profile lookup unavailable: $_"
    }
}

# Load aliases and PSReadLine configuration
foreach ($companionName in @('Microsoft.PowerShell_aliases.ps1', 'Microsoft.PowerShell_PSReadLineConfig.ps1')) {
    $companionPath = Join-Path -Path $envRoot -ChildPath $companionName
    if (-not (Test-Path -LiteralPath $companionPath)) {
        $companionPath = Join-Path -Path $userRoot -ChildPath $companionName
    }
    if (Test-Path -LiteralPath $companionPath) {
        . $companionPath
    }
}

# Produce UTF-8 by default
# https://news.ycombinator.com/item?id=12991690
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
try {
    $utf8NoBom = [System.Text.UTF8Encoding]::new()
    [Console]::InputEncoding = $utf8NoBom
    [Console]::OutputEncoding = $utf8NoBom
} catch [System.IO.IOException] {
    Write-Verbose "Console encoding update skipped for redirected/headless handle: $_"
}

# https://technet.microsoft.com/en-us/magazine/hh241048.aspx
Set-Variable -Name 'MaximumHistoryCount' -Value 10000 -Scope Global

# Common Paths
if ($null -ne (Get-Command -Name New-PathVariable -ErrorAction Ignore)) {
    if (-not (Get-Variable -Name 'repos' -Scope Global -ErrorAction Ignore)) {
        New-PathVariable -Name 'repos' -Path $env:SOURCE_REPOS
    }
    if ((Get-Variable -Name 'repos' -Scope Global -ErrorAction Ignore) -and
        -not (Get-Variable -Name 'shmuelie' -Scope Global -ErrorAction Ignore)) {
        New-PathVariable -Name 'shmuelie' -Path (Join-Path -Path $repos -ChildPath 'shmuelie')
    }
}

$localPathsScript = Join-Path -Path $userRoot -ChildPath 'Microsoft.PowerShell_paths.ps1'
if (Test-Path -LiteralPath $localPathsScript) {
    . $localPathsScript
}

# Load custom prompt
$promptScript = Join-Path -Path $envRoot -ChildPath 'Microsoft.PowerShell_prompt.ps1'
if (-not (Test-Path -LiteralPath $promptScript)) {
    $promptScript = Join-Path -Path $userRoot -ChildPath 'Microsoft.PowerShell_prompt.ps1'
}
if (Test-Path -LiteralPath $promptScript) {
    . $promptScript
}

# Enable OSC 9;4 progress indicators on PS 7.2+ unless running over SSH with TERM=dumb
if (($PSVersionTable.PSVersion -ge [version]'7.2') -and
    ($null -ne (Get-Variable -Name 'PSStyle' -ErrorAction Ignore)) -and
    ($null -ne $PSStyle.Progress)) {
    $isDumbSshTerm = $sshSessionDetected -and ($env:TERM -eq 'dumb')
    if (-not $isDumbSshTerm) {
        $PSStyle.Progress.UseOSCIndicator = $true
    }
}
