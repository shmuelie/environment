function Test-Interactive
{
    <#
    .Synopsis
        Determines whether both the user and process are interactive.
    #>

    [CmdletBinding()] Param()
    [Environment]::UserInteractive -and !([Environment]::GetCommandLineArgs() | Where-Object { $_ -ilike '-NonI*' })
}

if ((Test-Interactive) -eq $false) {
    return;
}

# Force loading PSReadLine
if ($null -eq (Get-Module -Name PSReadLine)) {
	Import-Module PSReadLine
}

# Create variable to script's folder
New-Variable -Name 'PSUserRoot' -Value (Split-Path -Path $PROFILE -Parent) -Option Constant,AllScope -Scope Global

# Import Shmuelie PowerShell modules when installed (see shmuelie/powershell-modules)
foreach ($moduleName in @('Shmuelie.Utilities', 'Shmuelie.Git', 'Shmuelie.DotNet', 'Shmuelie.VisualStudio')) {
    if ($null -eq (Get-Module -Name $moduleName) -and $null -ne (Get-Module -ListAvailable -Name $moduleName)) {
        Import-Module -Name $moduleName -ErrorAction Ignore
    }
}

# Configure PSReadLine
. "$PSUserRoot\Microsoft.PowerShell_PSReadLineConfig.ps1"

# Produce UTF-8 by default
# https://news.ycombinator.com/item?id=12991690
$PSDefaultParameterValues["Out-File:Encoding"] = "utf8"

# https://technet.microsoft.com/en-us/magazine/hh241048.aspx
$MaximumHistoryCount = 10000;

# Common Paths
if ($null -ne (Get-Command -Name New-PathVariable -ErrorAction Ignore)) {
    New-PathVariable -Name 'repos' -Path $env:SOURCE_REPOS
    if ($null -ne $repos) {
        New-PathVariable -Name 'shmuelie' -Path "$repos/shmuelie"
    }
}

if (Test-Path "$PSUserRoot\Microsoft.PowerShell_paths.ps1") {
    . "$PSUserRoot\Microsoft.PowerShell_paths.ps1"
}

# Enable VS environment (via Shmuelie.VisualStudio)
if ($null -ne (Get-Command -Name Set-VS2022 -ErrorAction Ignore)) {
    Set-VS2022 -Architecture amd64 -HostArchitecture amd64
    if ($null -ne (Get-Command -Name New-GlobalConstant -ErrorAction Ignore) -and $env:INCLUDE) {
        New-GlobalConstant -Name 'CppSdkIncludes' -Value ($env:INCLUDE -split ';' | Resolve-Path)
    }
}

if ($null -ne (Get-Command -Name New-GlobalConstant -ErrorAction Ignore)) {
    New-GlobalConstant -Name 'Paths' -Value ($env:Path -split ';' | Where-Object -FilterScript {
        ($_ -NE '') -and ((Test-Path -Path $_) -eq $true)
    } | Resolve-Path)
}

# Load custom prompt
. "$PSUserRoot\Microsoft.PowerShell_prompt.ps1"

# Import optional completions
if ($null -ne (Get-Command -Name Import-ModuleSafe -ErrorAction Ignore)) {
    if ($env:ChocolateyInstall) {
        Import-ModuleSafe -Path "$env:ChocolateyInstall\helpers\chocolateyProfile.psm1"
    }
    if ($null -ne $repos) {
        Import-ModuleSafe -Path "$repos\microsoft\vcpkg\scripts\posh-vcpkg"
    }
}
