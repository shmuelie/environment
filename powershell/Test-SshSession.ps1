function Test-SshSession {
    <#
    .SYNOPSIS
        Returns $true when running inside an inbound SSH session.
    .DESCRIPTION
        Checks SSH_CONNECTION, SSH_CLIENT, and SSH_TTY for non-whitespace values.
        Ignores SSH_AUTH_SOCK, which may be set locally for ssh-agent or outbound forwarding.
    #>
    [OutputType([bool])]
    [CmdletBinding()]
    param()

    foreach ($varName in @('SSH_CONNECTION', 'SSH_CLIENT', 'SSH_TTY')) {
        $value = [Environment]::GetEnvironmentVariable($varName)
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            return $true
        }
    }

    return $false
}

function Assert-CanElevate {
    <#
    .SYNOPSIS
        Fails fast when an unelevated SSH session attempts an interactive elevation.
    .DESCRIPTION
        Throws an actionable error when the current process is not elevated and is
        connected over SSH, preventing commands that rely on UAC prompts from hanging
        on an unreachable local desktop.
    #>
    [CmdletBinding()]
    param(
        [string]$Remediation
    )

    $isElevated = $false
    if ($null -ne (Get-Command -Name Test-IsElevated -ErrorAction Ignore)) {
        $isElevated = [bool](Test-IsElevated)
    } elseif (($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows) {
        try {
            $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
            $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
            $isElevated = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
        } catch {
            $isElevated = $false
        }
    } else {
        try {
            $uidOutput = & id -u 2>$null
            $isElevated = ("$uidOutput".Trim() -eq '0')
        } catch {
            $isElevated = $false
        }
    }

    if ((-not $isElevated) -and (Test-SshSession)) {
        $baseMessage = 'Elevation cannot prompt for UAC over an unelevated SSH session.'
        $guidance = if (-not [string]::IsNullOrWhiteSpace($Remediation)) {
            $Remediation.Trim()
        } else {
            'Reconnect with an elevated session or run the command on the local desktop.'
        }
        throw [System.InvalidOperationException]::new("$baseMessage $guidance")
    }
}

function Clear-StaleSshWtmuxEnvironment {
    <#
    .SYNOPSIS
        Clears WTMUX environment variables leaked into an SSH session by sshd.
    .DESCRIPTION
        Walks the parent process chain when running over SSH with WTMUX set.
        Preserves WTMUX when a real wtmux ancestor appears before sshd/ssh-shellhost;
        clears WTMUX, WTMUX_PANE, and any specified popup variables when sshd or
        ssh-shellhost appears first. Conservative on unknown ancestry or cycles.
    #>
    [OutputType([bool])]
    [CmdletBinding()]
    param(
        [int]$ProcessId = $PID,

        [string[]]$PopupVariables = @('WTMUX_POPUP_CONTEXT'),

        [scriptblock]$GetParentProcess
    )

    if (-not (Test-SshSession)) {
        return $false
    }

    if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable('WTMUX'))) {
        return $false
    }

    $defaultGetParent = {
        param([int]$ChildId)
        try {
            $childProc = Get-Process -Id $ChildId -ErrorAction Stop
        } catch {
            return $null
        }

        $childStart = $null
        try { $childStart = $childProc.StartTime } catch { $childStart = $null }

        $parentProc = $null
        if ($childProc.PSObject.Properties['Parent']) {
            try { $parentProc = $childProc.Parent } catch { $parentProc = $null }
        }

        if ($null -eq $parentProc -and (($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows)) {
            try {
                $wmiProc = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $ChildId" -ErrorAction Stop
                if ($null -ne $wmiProc -and $wmiProc.ParentProcessId -gt 0) {
                    $parentProc = Get-Process -Id ([int]$wmiProc.ParentProcessId) -ErrorAction Stop
                }
            } catch {
                $parentProc = $null
            }
        }

        if ($null -eq $parentProc) {
            return $null
        }

        $parentStart = $null
        try { $parentStart = $parentProc.StartTime } catch { $parentStart = $null }

        # Guard against PID reuse: a real parent cannot have started after its child
        if (($null -ne $childStart) -and ($null -ne $parentStart) -and ($parentStart -gt $childStart)) {
            return $null
        }

        return [PSCustomObject]@{
            Id        = [int]$parentProc.Id
            Name      = [string]$parentProc.ProcessName
            StartTime = $parentStart
        }
    }

    $resolver = if ($null -ne $GetParentProcess) { $GetParentProcess } else { $defaultGetParent }
    $visited = New-Object 'System.Collections.Generic.HashSet[int]'
    [void]$visited.Add($ProcessId)

    $currentId = $ProcessId
    $currentStart = $null
    if ($null -eq $GetParentProcess) {
        try { $currentStart = (Get-Process -Id $ProcessId -ErrorAction Stop).StartTime } catch { $currentStart = $null }
    }

    $maxDepth = 64
    for ($depth = 0; $depth -lt $maxDepth; $depth++) {
        $parent = $null
        try {
            $parent = & $resolver $currentId
        } catch {
            return $false
        }

        if ($null -eq $parent) {
            return $false
        }

        $parentIdProp = $null
        foreach ($propName in @('Id', 'ProcessId', 'ParentProcessId')) {
            if ($parent.PSObject.Properties[$propName] -and ($null -ne $parent.$propName)) {
                $parentIdProp = [int]$parent.$propName
                break
            }
        }

        $parentNameRaw = $null
        foreach ($propName in @('Name', 'ProcessName')) {
            if ($parent.PSObject.Properties[$propName] -and (-not [string]::IsNullOrWhiteSpace("$($parent.$propName)"))) {
                $parentNameRaw = "$($parent.$propName)"
                break
            }
        }

        $parentStart = $null
        if ($parent.PSObject.Properties['StartTime'] -and ($null -ne $parent.StartTime)) {
            $parentStart = [datetime]$parent.StartTime
        }

        if (($null -ne $currentStart) -and ($null -ne $parentStart) -and ($parentStart -gt $currentStart)) {
            return $false
        }

        if (-not [string]::IsNullOrWhiteSpace($parentNameRaw)) {
            $normalizedName = ([System.IO.Path]::GetFileName($parentNameRaw) -replace '\.exe$', '').ToLowerInvariant()
            if ($normalizedName -eq 'wtmux') {
                return $false
            }
            if ($normalizedName -in @('sshd', 'ssh-shellhost')) {
                $toClear = @('WTMUX', 'WTMUX_PANE')
                if ($null -ne $PopupVariables) {
                    $toClear += $PopupVariables
                }
                foreach ($varName in $toClear) {
                    if (-not [string]::IsNullOrWhiteSpace($varName)) {
                        [Environment]::SetEnvironmentVariable($varName, $null, [System.EnvironmentVariableTarget]::Process)
                    }
                }
                return $true
            }
        }

        if (($null -eq $parentIdProp) -or ($parentIdProp -le 0)) {
            return $false
        }

        if (-not $visited.Add($parentIdProp)) {
            return $false
        }

        $currentId = $parentIdProp
        $currentStart = $parentStart
    }

    return $false
}
