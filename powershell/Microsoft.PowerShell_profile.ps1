function Test-Interactive {
    <#
    .SYNOPSIS
        Determines whether both the user and process are interactive.
    #>
    [CmdletBinding()]
    param()

    if (-not [Environment]::UserInteractive) {
        return $false
    }
    if ([Environment]::GetCommandLineArgs() | Where-Object { $_ -ilike '-NonI*' }) {
        return $false
    }
    try {
        if ([Console]::IsInputRedirected) {
            return $false
        }
    } catch {
        Write-Verbose "Console input redirection check unavailable: $_"
    }
    return $true
}

if (-not (Test-Interactive)) {
    return
}

# Force loading PSReadLine
if ($null -eq (Get-Module -Name PSReadLine)) {
    Import-Module -Name PSReadLine -ErrorAction Ignore
}

# Resolve environment script directory (following directory symlinks) and user profile directory
if (-not (Get-Variable -Name 'PSEnvironmentRoot' -Scope Global -ErrorAction Ignore)) {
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
}

$profileRoot = Split-Path -Path $PROFILE -Parent
if (-not (Get-Variable -Name 'PSUserRoot' -Scope Global -ErrorAction Ignore)) {
    New-Variable -Name 'PSUserRoot' -Value $profileRoot -Option ReadOnly -Scope Global
}

# Import Shmuelie PowerShell modules on PowerShell 7.4+ Core when installed (see shmuelie/powershell-modules)
if (($PSVersionTable.PSEdition -eq 'Core') -and ($PSVersionTable.PSVersion -ge [version]'7.4')) {
    foreach ($moduleName in @('Shmuelie.Utilities', 'Shmuelie.Git', 'Shmuelie.DotNet', 'Shmuelie.VisualStudio', 'Shmuelie.Dsc')) {
        if ($null -eq (Get-Module -Name $moduleName) -and $null -ne (Get-Module -ListAvailable -Name $moduleName)) {
            Import-Module -Name $moduleName -ErrorAction Ignore
        }
    }
}

# Configure PSReadLine
$psReadLineConfig = Join-Path -Path $PSUserRoot -ChildPath 'Microsoft.PowerShell_PSReadLineConfig.ps1'
if (Test-Path -LiteralPath $psReadLineConfig) {
    . $psReadLineConfig
}

# Produce UTF-8 by default
# https://news.ycombinator.com/item?id=12991690
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'

# https://technet.microsoft.com/en-us/magazine/hh241048.aspx
$MaximumHistoryCount = 10000

# Common Paths
$pathSep = [System.IO.Path]::PathSeparator
if ($null -ne (Get-Command -Name New-PathVariable -ErrorAction Ignore)) {
    if (-not (Get-Variable -Name 'repos' -Scope Global -ErrorAction Ignore)) {
        New-PathVariable -Name 'repos' -Path $env:SOURCE_REPOS
    }
    if ((Get-Variable -Name 'repos' -Scope Global -ErrorAction Ignore) -and
        -not (Get-Variable -Name 'shmuelie' -Scope Global -ErrorAction Ignore)) {
        New-PathVariable -Name 'shmuelie' -Path (Join-Path -Path $repos -ChildPath 'shmuelie')
    }
}

$localPathsScript = Join-Path -Path $PSUserRoot -ChildPath 'Microsoft.PowerShell_paths.ps1'
if (Test-Path -LiteralPath $localPathsScript) {
    . $localPathsScript
}

# Enable VS environment on Windows when installed (via Shmuelie.VisualStudio),
# honoring Start-DevShell handoff variables (VSDEV_VERSION, VSDEV_CHANNEL, VSDEV_ARCH, VSDEV_HOSTARCH).
$isWindowsHost = ($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows
if ($isWindowsHost -and ($null -ne (Get-Module -Name 'Shmuelie.VisualStudio'))) {
    try {
        $vsYear = if ($env:VSDEV_VERSION) {
            "$($env:VSDEV_VERSION)"
        } elseif ($null -ne (Get-Command -Name 'Shmuelie.VisualStudio\Get-InstalledVsVersion' -ErrorAction Ignore)) {
            $installedYears = @(Shmuelie.VisualStudio\Get-InstalledVsVersion)
            if ($installedYears.Count -gt 0) {
                "$($installedYears[-1])"
            }
        }

        if ($vsYear -in @('2017', '2019', '2022', '2026')) {
            $vsCmdName = "Shmuelie.VisualStudio\Set-VS$vsYear"
            if ($null -ne (Get-Command -Name $vsCmdName -ErrorAction Ignore)) {
                $vsArch = if ($env:VSDEV_ARCH) { $env:VSDEV_ARCH } else { 'amd64' }
                $vsHostArch = if ($env:VSDEV_HOSTARCH) { $env:VSDEV_HOSTARCH } else { 'amd64' }
                # Leave -Channel unbound so Set-VS<year> honors VSDEV_CHANNEL when set
                & $vsCmdName -Architecture $vsArch -HostArchitecture $vsHostArch
                if ($env:INCLUDE -and
                    -not (Get-Variable -Name 'CppSdkIncludes' -Scope Global -ErrorAction Ignore)) {
                    $sdkIncludes = @($env:INCLUDE -split [regex]::Escape($pathSep) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Resolve-Path)
                    if ($sdkIncludes.Count -gt 0) {
                        New-Variable -Name 'CppSdkIncludes' -Value $sdkIncludes -Option Constant -Scope Global
                    }
                }
            }
        }
    } catch {
        Write-Verbose "Visual Studio environment unavailable: $_"
    }
}

if (-not (Get-Variable -Name 'Paths' -Scope Global -ErrorAction Ignore)) {
    $pathEnv = [Environment]::GetEnvironmentVariable('PATH')
    $resolvedPaths = @($pathEnv -split [regex]::Escape($pathSep) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Resolve-Path)
    if ($resolvedPaths.Count -gt 0) {
        New-Variable -Name 'Paths' -Value $resolvedPaths -Option Constant -Scope Global
    }
}

# Load custom prompt
$promptScript = Join-Path -Path $PSUserRoot -ChildPath 'Microsoft.PowerShell_prompt.ps1'
if (Test-Path -LiteralPath $promptScript) {
    . $promptScript
}

# Import optional completions
if ($null -ne (Get-Command -Name Import-ModuleSafe -ErrorAction Ignore)) {
    if ($env:ChocolateyInstall) {
        Import-ModuleSafe -Path (Join-Path -Path $env:ChocolateyInstall -ChildPath 'helpers' | Join-Path -ChildPath 'chocolateyProfile.psm1')
    }
    if (Get-Variable -Name 'repos' -Scope Global -ErrorAction Ignore) {
        $vcpkgCompletion = Join-Path -Path $repos -ChildPath 'microsoft' |
            Join-Path -ChildPath 'vcpkg' |
            Join-Path -ChildPath 'scripts' |
            Join-Path -ChildPath 'posh-vcpkg'
        Import-ModuleSafe -Path $vcpkgCompletion
    }
}
