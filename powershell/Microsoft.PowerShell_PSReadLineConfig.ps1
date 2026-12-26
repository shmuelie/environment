# Check that options are available before setting them.
$psReadLineOptions = (Get-Command -Name Set-PSReadLineOption -ErrorAction Ignore).Parameters
if ($null -ne $psReadLineOptions) {
    if ($psReadLineOptions.ContainsKey('PredictionViewStyle')) {
        Set-PSReadLineOption -PredictionViewStyle ListView -ErrorAction Ignore
    }
    if ($psReadLineOptions.ContainsKey('PredictionSource')) {
        # Check that plugins are supported
        if (([System.Enum]::GetNames([Microsoft.PowerShell.PredictionSource]) -contains 'HistoryAndPlugin') -and
            ($PSVersionTable.PSVersion -gt [version]'7.2')) {
            Set-PSReadLineOption -PredictionSource HistoryAndPlugin -ErrorAction Ignore
        } else {
            Set-PSReadLineOption -PredictionSource History -ErrorAction Ignore
        }
    }
    if ($psReadLineOptions.ContainsKey('ShowToolTips')) {
        Set-PSReadLineOption -ShowToolTips -ErrorAction Ignore
    }
}

# Load completion plugins (skip when expensive predictors are disabled)
if ((-not $env:DISABLE_EXPENSIVE_PREDICTORS) -and ($null -eq (Get-Module -Name CompletionPredictor))) {
    Import-Module -Name CompletionPredictor -ErrorAction Ignore
}
