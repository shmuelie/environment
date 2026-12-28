# Check that options are available before setting them, guarding against redirected/headless handles.
$psReadLineOptions = (Get-Command -Name Set-PSReadLineOption -ErrorAction Ignore).Parameters
if ($null -ne $psReadLineOptions) {
    if ($psReadLineOptions.ContainsKey('PredictionViewStyle')) {
        try {
            Set-PSReadLineOption -PredictionViewStyle ListView -ErrorAction Ignore
        } catch [System.IO.IOException] {
            Write-Verbose "PSReadLine PredictionViewStyle skipped: $_"
        } catch [System.NotSupportedException] {
            Write-Verbose "PSReadLine PredictionViewStyle unsupported: $_"
        } catch [System.ArgumentException] {
            Write-Verbose "PSReadLine PredictionViewStyle redirected/non-VT: $_"
        }
    }
    if ($psReadLineOptions.ContainsKey('PredictionSource')) {
        try {
            # Check that plugins are supported
            if (([System.Enum]::GetNames([Microsoft.PowerShell.PredictionSource]) -contains 'HistoryAndPlugin') -and
                ($PSVersionTable.PSVersion -gt [version]'7.2')) {
                Set-PSReadLineOption -PredictionSource HistoryAndPlugin -ErrorAction Ignore
            } else {
                Set-PSReadLineOption -PredictionSource History -ErrorAction Ignore
            }
        } catch [System.IO.IOException] {
            Write-Verbose "PSReadLine PredictionSource skipped: $_"
        } catch [System.NotSupportedException] {
            Write-Verbose "PSReadLine PredictionSource unsupported: $_"
        } catch [System.ArgumentException] {
            Write-Verbose "PSReadLine PredictionSource redirected/non-VT: $_"
        }
    }
    if ($psReadLineOptions.ContainsKey('ShowToolTips')) {
        try {
            Set-PSReadLineOption -ShowToolTips -ErrorAction Ignore
        } catch [System.IO.IOException] {
            Write-Verbose "PSReadLine ShowToolTips skipped: $_"
        } catch [System.NotSupportedException] {
            Write-Verbose "PSReadLine ShowToolTips unsupported: $_"
        } catch [System.ArgumentException] {
            Write-Verbose "PSReadLine ShowToolTips redirected/non-VT: $_"
        }
    }
}

# Load completion plugins (skip when expensive predictors are disabled)
if ((-not $env:DISABLE_EXPENSIVE_PREDICTORS) -and ($null -eq (Get-Module -Name CompletionPredictor))) {
    Import-Module -Name CompletionPredictor -ErrorAction Ignore
}

function Test-ProfileCompletionCacheStale {
    [OutputType([bool])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$CachePath,

        [Parameter(Mandatory)]
        [string]$ExecutablePath,

        [int]$MaxAgeDays = 7
    )

    if (-not (Test-Path -LiteralPath $CachePath)) {
        return $true
    }

    try {
        $cacheItem = Get-Item -LiteralPath $CachePath -Force -ErrorAction Stop
        if ($cacheItem.Length -le 0) {
            return $true
        }
        if (([datetime]::UtcNow - $cacheItem.LastWriteTimeUtc).TotalDays -ge $MaxAgeDays) {
            return $true
        }
        if (Test-Path -LiteralPath $ExecutablePath) {
            $exeItem = Get-Item -LiteralPath $ExecutablePath -Force -ErrorAction Stop
            if ($cacheItem.LastWriteTimeUtc -lt $exeItem.LastWriteTimeUtc) {
                return $true
            }
        }
        return $false
    } catch {
        return $true
    }
}

$hasRegisterCompleter = $null -ne (Get-Command -Name Register-ArgumentCompleter -ErrorAction Ignore)
$completionCacheDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'PowerShellProfileCache'
$isWindowsHost = ($PSVersionTable.PSVersion.Major -le 5) -or $IsWindows

# Native argument completer: dotnet
if ($hasRegisterCompleter -and ($null -ne (Get-Command -Name 'dotnet' -CommandType Application -ErrorAction Ignore))) {
    Register-ArgumentCompleter -Native -CommandName 'dotnet' -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        $null = $wordToComplete
        dotnet complete --position $cursorPosition "$commandAst" | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
        }
    }
}

# Native argument completer: winget (Windows)
if ($hasRegisterCompleter -and $isWindowsHost -and ($null -ne (Get-Command -Name 'winget' -CommandType Application -ErrorAction Ignore))) {
    Register-ArgumentCompleter -Native -CommandName 'winget' -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        $previousEncoding = $null
        try {
            $previousEncoding = [Console]::OutputEncoding
            [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
        } catch [System.IO.IOException] {
            Write-Verbose "Console encoding update skipped: $_"
        }
        try {
            $localWord = $wordToComplete.Replace('"', '""')
            $localAst = $commandAst.ToString().Replace('"', '""')
            winget complete --word="$localWord" --commandline "$localAst" --position $cursorPosition | ForEach-Object {
                [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
            }
        } finally {
            if ($null -ne $previousEncoding) {
                try {
                    [Console]::OutputEncoding = $previousEncoding
                } catch [System.IO.IOException] {
                    Write-Verbose "Console encoding restore skipped: $_"
                }
            }
        }
    }
}

# Cached shell completion: uv
$uvCommand = Get-Command -Name 'uv' -CommandType Application -ErrorAction Ignore
if ($null -ne $uvCommand) {
    $uvCachePath = Join-Path -Path $completionCacheDir -ChildPath 'uv-completion.ps1'
    if (Test-ProfileCompletionCacheStale -CachePath $uvCachePath -ExecutablePath $uvCommand.Source) {
        try {
            if (-not (Test-Path -LiteralPath $completionCacheDir)) {
                New-Item -ItemType Directory -Path $completionCacheDir -Force | Out-Null
            }
            $uvOutput = & $uvCommand.Source generate-shell-completion powershell 2>$null
            if ($LASTEXITCODE -eq 0 -and $uvOutput) {
                $uvContent = ($uvOutput -join "`n") + "`n"
                [System.IO.File]::WriteAllText($uvCachePath, $uvContent, [System.Text.UTF8Encoding]::new($false))
            }
        } catch {
            Write-Verbose "uv completion cache refresh failed: $_"
        }
    }
    if (Test-Path -LiteralPath $uvCachePath) {
        try {
            . $uvCachePath
        } catch {
            Write-Verbose "uv completion load failed: $_"
        }
    }
}

# Cached native argument completer: dotnet-suggest
$dotnetSuggestCommand = Get-Command -Name 'dotnet-suggest' -CommandType Application -ErrorAction Ignore
if ($hasRegisterCompleter -and ($null -ne $dotnetSuggestCommand)) {
    $suggestCachePath = Join-Path -Path $completionCacheDir -ChildPath 'dotnet-suggest-list.txt'
    if (Test-ProfileCompletionCacheStale -CachePath $suggestCachePath -ExecutablePath $dotnetSuggestCommand.Source) {
        try {
            if (-not (Test-Path -LiteralPath $completionCacheDir)) {
                New-Item -ItemType Directory -Path $completionCacheDir -Force | Out-Null
            }
            $suggestList = & $dotnetSuggestCommand.Source list 2>$null
            if ($LASTEXITCODE -eq 0) {
                $suggestContent = (@($suggestList | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n")
                if ($suggestContent.Length -gt 0) {
                    $suggestContent += "`n"
                }
                [System.IO.File]::WriteAllText($suggestCachePath, $suggestContent, [System.Text.UTF8Encoding]::new($false))
            }
        } catch {
            Write-Verbose "dotnet-suggest cache refresh failed: $_"
        }
    }

    if (Test-Path -LiteralPath $suggestCachePath) {
        try {
            $suggestCommands = @(Get-Content -LiteralPath $suggestCachePath -ErrorAction Stop |
                ForEach-Object { $_.Trim() } |
                Where-Object { $_ })
            if ($suggestCommands.Count -gt 0) {
                $env:DOTNET_SUGGEST_SCRIPT_VERSION = '1.0.2'
                Register-ArgumentCompleter -Native -CommandName $suggestCommands -ScriptBlock {
                    param($wordToComplete, $commandAst, $cursorPosition)
                    $null = $wordToComplete
                    $fullPath = (Get-Command -Name $commandAst.CommandElements[0].Value -ErrorAction Ignore).Source
                    if (-not $fullPath) {
                        return
                    }
                    $arguments = $commandAst.Extent.ToString().Replace('"', '\"')
                    dotnet-suggest get -e $fullPath --position $cursorPosition -- "$arguments" | ForEach-Object {
                        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
                    }
                }
            }
        } catch {
            Write-Verbose "dotnet-suggest completion registration failed: $_"
        }
    }
}

# Optional completion modules: Chocolatey and vcpkg
$hasImportModuleSafe = $null -ne (Get-Command -Name Import-ModuleSafe -ErrorAction Ignore)
if (-not [string]::IsNullOrWhiteSpace($env:ChocolateyInstall)) {
    $chocoProfile = Join-Path -Path $env:ChocolateyInstall -ChildPath 'helpers' | Join-Path -ChildPath 'chocolateyProfile.psm1'
    if ($hasImportModuleSafe) {
        Import-ModuleSafe -Path $chocoProfile
    } elseif (Test-Path -LiteralPath $chocoProfile) {
        Import-Module -Name $chocoProfile -ErrorAction Ignore
    }
}

$vcpkgRoot = if (-not [string]::IsNullOrWhiteSpace($env:VCPKG_ROOT)) {
    $env:VCPKG_ROOT
} else {
    $reposVar = Get-Variable -Name 'repos' -Scope Global -ErrorAction Ignore
    $reposBase = if ($null -ne $reposVar -and $reposVar.Value) {
        $reposVar.Value
    } elseif (-not [string]::IsNullOrWhiteSpace($env:SOURCE_REPOS)) {
        $env:SOURCE_REPOS
    } else {
        $null
    }
    if ($reposBase) {
        Join-Path -Path $reposBase -ChildPath 'microsoft' | Join-Path -ChildPath 'vcpkg'
    }
}

if (-not [string]::IsNullOrWhiteSpace($vcpkgRoot)) {
    $vcpkgCompletion = Join-Path -Path $vcpkgRoot -ChildPath 'scripts' | Join-Path -ChildPath 'posh-vcpkg'
    if ($hasImportModuleSafe) {
        Import-ModuleSafe -Path $vcpkgCompletion
    } elseif (Test-Path -LiteralPath $vcpkgCompletion) {
        Import-Module -Name $vcpkgCompletion -ErrorAction Ignore
    }
}
