$testInteractivePath = Join-Path -Path $PSScriptRoot -ChildPath 'Test-Interactive.ps1'
if (Test-Path -LiteralPath $testInteractivePath) {
    . $testInteractivePath
}

if (($null -ne (Get-Command -Name Test-Interactive -ErrorAction Ignore)) -and (-not (Test-Interactive))) {
    return
}

# Force loading PSReadLine
if ($null -eq (Get-Module -Name PSReadLine)) {
    Import-Module -Name PSReadLine -ErrorAction Ignore
}

# Import composable core profile setup
$coreProfilePath = Join-Path -Path $PSScriptRoot -ChildPath 'Import-EnvironmentProfile.ps1'
if (Test-Path -LiteralPath $coreProfilePath) {
    . $coreProfilePath
}

function Set-ProfileVsEnvironment {
    <#
    .SYNOPSIS
        Initializes a Visual Studio developer environment for the current session.
    .DESCRIPTION
        Honors Start-DevShell handoff variables (VSDEV_VERSION, VSDEV_CHANNEL,
        VSDEV_ARCH, VSDEV_HOSTARCH) and skips initialization when version is
        'none', 'skip', or '0'. Sets non-AllScope $global:CppSdkIncludes.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$Version,
        [string]$Architecture,
        [string]$HostArchitecture
    )

    $isWindowsHost = ($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows
    if (-not $isWindowsHost) {
        return
    }

    if ($null -eq (Get-Module -Name 'Shmuelie.VisualStudio')) {
        return
    }

    $requestedVersion = if (-not [string]::IsNullOrWhiteSpace($Version)) {
        $Version.Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($env:VSDEV_VERSION)) {
        "$($env:VSDEV_VERSION)".Trim()
    } else {
        $null
    }

    if ($requestedVersion -and ($requestedVersion.ToLowerInvariant() -in @('none', 'skip', '0'))) {
        return
    }

    $pathSep = [System.IO.Path]::PathSeparator
    try {
        $vsYear = if ($requestedVersion) {
            $requestedVersion
        } elseif ($null -ne (Get-Command -Name 'Shmuelie.VisualStudio\Get-InstalledVsVersion' -ErrorAction Ignore)) {
            $installedYears = @(Shmuelie.VisualStudio\Get-InstalledVsVersion)
            if ($installedYears.Count -gt 0) {
                "$($installedYears[-1])"
            }
        }

        if ($vsYear -in @('2017', '2019', '2022', '2026')) {
            $vsCmdName = "Shmuelie.VisualStudio\Set-VS$vsYear"
            if ($null -ne (Get-Command -Name $vsCmdName -ErrorAction Ignore)) {
                $vsArch = if (-not [string]::IsNullOrWhiteSpace($Architecture)) {
                    $Architecture
                } elseif (-not [string]::IsNullOrWhiteSpace($env:VSDEV_ARCH)) {
                    $env:VSDEV_ARCH
                } else {
                    'amd64'
                }
                $vsHostArch = if (-not [string]::IsNullOrWhiteSpace($HostArchitecture)) {
                    $HostArchitecture
                } elseif (-not [string]::IsNullOrWhiteSpace($env:VSDEV_HOSTARCH)) {
                    $env:VSDEV_HOSTARCH
                } else {
                    'amd64'
                }

                if ($PSCmdlet.ShouldProcess("Visual Studio $vsYear ($vsArch/$vsHostArch)", 'Initialize developer environment')) {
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
        }
    } catch {
        Write-Verbose "Visual Studio environment unavailable: $_"
    }
}

# Initialize VS environment on Windows unless opted out via VSDEV_VERSION=none|skip|0
$vsOptOut = if (-not [string]::IsNullOrWhiteSpace($env:VSDEV_VERSION)) {
    "$($env:VSDEV_VERSION)".Trim().ToLowerInvariant() -in @('none', 'skip', '0')
} else {
    $false
}
if (-not $vsOptOut) {
    Set-ProfileVsEnvironment
}

$pathSep = [System.IO.Path]::PathSeparator
if (-not (Get-Variable -Name 'Paths' -Scope Global -ErrorAction Ignore)) {
    $pathEnv = [Environment]::GetEnvironmentVariable('PATH')
    $resolvedPaths = @($pathEnv -split [regex]::Escape($pathSep) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Resolve-Path)
    if ($resolvedPaths.Count -gt 0) {
        New-Variable -Name 'Paths' -Value $resolvedPaths -Option Constant -Scope Global
    }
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

# Optional per-machine local profile overrides (untracked)
$userRootVar = Get-Variable -Name 'PSUserRoot' -Scope Global -ErrorAction Ignore
if ($null -ne $userRootVar -and $userRootVar.Value) {
    $localProfileScript = Join-Path -Path $userRootVar.Value -ChildPath 'Microsoft.PowerShell_profile.local.ps1'
    if (Test-Path -LiteralPath $localProfileScript) {
        . $localProfileScript
    }
}
