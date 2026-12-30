<#
.SYNOPSIS
    Idempotently install environment dotfiles and PowerShell profile scripts.
.DESCRIPTION
    Links (or copies with -Copy) tracked PowerShell profile files into the
    PowerShell profile directory and Git dotfiles into the home directory.
    Supports native -WhatIf and -Confirm via ShouldProcess and preserves
    untracked machine-local override files.
.PARAMETER Packages
    Packages to install. Defaults to @('powershell', 'git'). Optional Windows
    packages: 'wtmux', 'copilot'.
.PARAMETER HomeDir
    Target home directory for Git dotfiles. Defaults to $HOME.
.PARAMETER ProfileDir
    Target directory for PowerShell profile scripts. Defaults to the parent
    directory of $PROFILE.
.PARAMETER Copy
    Copy files instead of creating symbolic links.
.PARAMETER Backup
    Back up conflicting existing files with a timestamped .bak suffix before
    replacing them. Without -Backup, conflicting files are reported as errors
    and left untouched.
.PARAMETER EmitDscConfig
    Emit a resolved DSC v3 YAML document (Shmuelie.Dsc.FileSystem/SymbolicLink)
    to stdout for the selected packages without modifying the filesystem.
.EXAMPLE
    ./install.ps1 -WhatIf
    Preview all link operations without modifying the filesystem.
.EXAMPLE
    ./install.ps1 -Backup
    Link PowerShell and Git configurations, backing up any existing conflicts.
.EXAMPLE
    ./install.ps1 -Packages powershell -Copy
    Copy PowerShell profile files without requiring symlink privileges.
.EXAMPLE
    ./install.ps1 -EmitDscConfig > dotfiles.dsc.yaml
    Generate a DSC v3 configuration for dotfile symlinks targeting $PROFILE and $HOME.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('powershell', 'git', 'wtmux', 'copilot')]
    [string[]]$Packages = @('powershell', 'git'),

    [ValidateNotNullOrEmpty()]
    [string]$HomeDir = $HOME,

    [ValidateNotNullOrEmpty()]
    [string]$ProfileDir = (Split-Path -Path $PROFILE -Parent),

    [switch]$Copy,

    [switch]$Backup,

    [switch]$EmitDscConfig
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = $PSScriptRoot
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'

function Install-DotfileItem {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$Source,

        [Parameter(Mandatory)]
        [string]$Destination,

        [switch]$UseCopy,

        [switch]$CreateBackup
    )

    $resolvedSource = [System.IO.Path]::GetFullPath($Source)
    $existing = Get-Item -LiteralPath $Destination -Force -ErrorAction Ignore

    if ($null -ne $existing) {
        if ((-not $UseCopy) -and ($existing.LinkType -eq 'SymbolicLink')) {
            $linkTarget = @($existing.Target)[0]
            if ($linkTarget) {
                $resolvedTarget = if ([System.IO.Path]::IsPathRooted($linkTarget)) {
                    [System.IO.Path]::GetFullPath($linkTarget)
                } else {
                    [System.IO.Path]::GetFullPath((Join-Path -Path (Split-Path -Path $Destination -Parent) -ChildPath $linkTarget))
                }
                if ($resolvedTarget -eq $resolvedSource) {
                    Write-Verbose "Already linked: $Destination -> $resolvedSource"
                    return $true
                }
            }
        }

        if (-not $CreateBackup) {
            Write-Error "Destination already exists: $Destination (re-run with -Backup to preserve and replace)."
            return $false
        }

        $backupPath = "$Destination.bak.$timestamp"
        if ($PSCmdlet.ShouldProcess($Destination, "Back up existing file to $backupPath")) {
            Move-Item -LiteralPath $Destination -Destination $backupPath -Force
        }
    }

    $destDir = Split-Path -Path $Destination -Parent
    if (-not (Test-Path -LiteralPath $destDir)) {
        if ($PSCmdlet.ShouldProcess($destDir, 'Create parent directory')) {
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        }
    }

    if ($UseCopy) {
        if ($PSCmdlet.ShouldProcess($Destination, "Copy from $resolvedSource")) {
            Copy-Item -LiteralPath $resolvedSource -Destination $Destination -Force
        }
    } else {
        if ($PSCmdlet.ShouldProcess($Destination, "Create symbolic link to $resolvedSource")) {
            New-Item -ItemType SymbolicLink -Path $Destination -Target $resolvedSource | Out-Null
        }
    }

    return $true
}

$mappings = @()

if ($Packages -contains 'powershell') {
    $psSourceDir = Join-Path -Path $repoRoot -ChildPath 'powershell'
    foreach ($file in Get-ChildItem -LiteralPath $psSourceDir -Filter '*.ps1' -File | Sort-Object Name) {
        if ($file.Name -eq 'Microsoft.PowerShell_paths.ps1' -or $file.Name -like '*.local' -or $file.Name -like '*.local.*') {
            continue
        }
        $mappings += [pscustomobject]@{
            Source      = $file.FullName
            Destination = Join-Path -Path $ProfileDir -ChildPath $file.Name
        }
    }
}

if ($Packages -contains 'git') {
    $gitSourceDir = Join-Path -Path $repoRoot -ChildPath 'git'
    foreach ($file in Get-ChildItem -LiteralPath $gitSourceDir -File -Force | Sort-Object Name) {
        if ($file.Name -like '*.local' -or $file.Name -like '*.local.*') {
            continue
        }
        $mappings += [pscustomobject]@{
            Source      = $file.FullName
            Destination = Join-Path -Path $HomeDir -ChildPath $file.Name
        }
    }
}

if ($Packages -contains 'wtmux') {
    $wtmuxSourceDir = Join-Path -Path $repoRoot -ChildPath 'wtmux'
    foreach ($file in Get-ChildItem -LiteralPath $wtmuxSourceDir -File -Force | Sort-Object Name) {
        if ($file.Name -like '*.local' -or $file.Name -like '*.local.*') {
            continue
        }
        $mappings += [pscustomobject]@{
            Source      = $file.FullName
            Destination = Join-Path -Path $HomeDir -ChildPath $file.Name
        }
    }
}

if ($Packages -contains 'copilot') {
    $copilotSourceDir = Join-Path -Path $repoRoot -ChildPath 'copilot'
    $copilotDestDir = Join-Path -Path $HomeDir -ChildPath '.copilot'
    $copilotFileMap = @(
        @{ SourceName = 'copilot-statusline.cmd'; DestName = 'statusline.cmd' }
        @{ SourceName = 'copilot-statusline.ps1'; DestName = 'copilot-statusline.ps1' }
        @{ SourceName = 'copilot-statusline.GitStatusSummary.ps1'; DestName = 'copilot-statusline.GitStatusSummary.ps1' }
    )
    foreach ($entry in $copilotFileMap) {
        $srcPath = Join-Path -Path $copilotSourceDir -ChildPath $entry.SourceName
        if (Test-Path -LiteralPath $srcPath) {
            $mappings += [pscustomobject]@{
                Source      = $srcPath
                Destination = Join-Path -Path $copilotDestDir -ChildPath $entry.DestName
            }
        }
    }
}

if ($EmitDscConfig) {
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('$schema: https://aka.ms/dsc/schemas/v3/bundled/config/document.json')
    $lines.Add('resources:')
    $index = 0
    foreach ($mapping in $mappings) {
        $index++
        $fullDest = [System.IO.Path]::GetFullPath($mapping.Destination)
        $fullSrc = [System.IO.Path]::GetFullPath($mapping.Source)
        $leafName = [System.IO.Path]::GetFileName($fullDest)
        $yamlName = ConvertTo-Json -InputObject ("Symlink $leafName ($index)")
        $yamlPath = ConvertTo-Json -InputObject $fullDest
        $yamlTarget = ConvertTo-Json -InputObject $fullSrc
        $lines.Add("  - name: $yamlName")
        $lines.Add('    type: Shmuelie.Dsc.FileSystem/SymbolicLink')
        $lines.Add('    properties:')
        $lines.Add("      path: $yamlPath")
        $lines.Add("      target: $yamlTarget")
    }
    Write-Output ($lines -join "`n")
    exit 0
}

$allSucceeded = $true
foreach ($mapping in $mappings) {
    $ok = Install-DotfileItem `
        -Source $mapping.Source `
        -Destination $mapping.Destination `
        -UseCopy:$Copy `
        -CreateBackup:$Backup
    if (-not $ok) {
        $allSucceeded = $false
    }
}

if (-not $allSucceeded) {
    exit 1
}
