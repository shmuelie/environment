$sshHelperPath = Join-Path -Path $PSScriptRoot -ChildPath 'Test-SshSession.ps1'
if (Test-Path -LiteralPath $sshHelperPath) {
    . $sshHelperPath
}

function Test-Interactive {
    <#
    .SYNOPSIS
        Determines whether both the user and process are interactive.
    .DESCRIPTION
        Honors explicit -NonInteractive flags, POWERSHELL_NONINTERACTIVE, and
        redirected stdin. Recognizes interactive SSH PTY sessions even when
        [Environment]::UserInteractive is $false, and supports -HostUI for
        custom console-less hosts.
    #>
    [OutputType([bool])]
    [CmdletBinding()]
    param(
        [switch]$HostUI
    )

    $nonInteractiveEnv = [Environment]::GetEnvironmentVariable('POWERSHELL_NONINTERACTIVE')
    if (-not [string]::IsNullOrWhiteSpace($nonInteractiveEnv)) {
        $trimmed = $nonInteractiveEnv.Trim()
        if ($trimmed -eq '1' -or $trimmed.Equals('true', [System.StringComparison]::OrdinalIgnoreCase)) {
            return $false
        }
    }

    if ([Environment]::GetCommandLineArgs() | Where-Object { $_ -ilike '-NonI*' }) {
        return $false
    }

    if ($HostUI -and ($Host.Name -ne 'ConsoleHost') -and ($null -ne $Host.UI)) {
        return $true
    }

    try {
        if ([Console]::IsInputRedirected) {
            return $false
        }
    } catch {
        Write-Verbose "Console input redirection check unavailable: $_"
    }

    if ([Environment]::UserInteractive) {
        return $true
    }

    if (($null -ne (Get-Command -Name Test-SshSession -ErrorAction Ignore)) -and (Test-SshSession)) {
        return $true
    }

    return $false
}
