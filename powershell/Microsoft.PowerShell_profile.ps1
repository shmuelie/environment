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

# Resolve profile directory (preserving the profile folder alongside symlinks)
$profileRoot = Split-Path -Path $PROFILE -Parent
if (-not (Get-Variable -Name 'PSUserRoot' -Scope Global -ErrorAction Ignore)) {
    New-Variable -Name 'PSUserRoot' -Value $profileRoot -Option Constant,AllScope -Scope Global
}

# Import Shmuelie PowerShell modules when installed (see shmuelie/powershell-modules)
foreach ($moduleName in @('Shmuelie.Utilities', 'Shmuelie.Git', 'Shmuelie.DotNet', 'Shmuelie.VisualStudio')) {
    if ($null -eq (Get-Module -Name $moduleName) -and $null -ne (Get-Module -ListAvailable -Name $moduleName)) {
        Import-Module -Name $moduleName -ErrorAction Ignore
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

# Enable VS environment on Windows when installed (via Shmuelie.VisualStudio)
$isWindowsHost = ($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows
if ($isWindowsHost -and ($null -ne (Get-Command -Name Set-VS2022 -ErrorAction Ignore))) {
    try {
        Set-VS2022 -Architecture amd64 -HostArchitecture amd64
        if (($null -ne (Get-Command -Name New-GlobalConstant -ErrorAction Ignore)) -and
            $env:INCLUDE -and
            -not (Get-Variable -Name 'CppSdkIncludes' -Scope Global -ErrorAction Ignore)) {
            $sdkIncludes = @($env:INCLUDE -split [regex]::Escape($pathSep) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Resolve-Path)
            if ($sdkIncludes.Count -gt 0) {
                New-GlobalConstant -Name 'CppSdkIncludes' -Value $sdkIncludes
            }
        }
    } catch {
        Write-Verbose "Visual Studio 2022 environment unavailable: $_"
    }
}

if (($null -ne (Get-Command -Name New-GlobalConstant -ErrorAction Ignore)) -and
    -not (Get-Variable -Name 'Paths' -Scope Global -ErrorAction Ignore)) {
    $resolvedPaths = @($env:Path -split [regex]::Escape($pathSep) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Resolve-Path)
    if ($resolvedPaths.Count -gt 0) {
        New-GlobalConstant -Name 'Paths' -Value $resolvedPaths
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
