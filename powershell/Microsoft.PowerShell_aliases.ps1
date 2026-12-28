# Guarded aliases for optional public Shmuelie.* PowerShell modules.
# Safe to dot-source multiple times and silent when target commands are not installed.
$aliasEntries = @(
    @{ Name = 'cw'; Value = 'Set-Worktree' }
    @{ Name = 'lw'; Value = 'Get-Worktrees' }
    @{ Name = 'mw'; Value = 'Move-Worktree' }
    @{ Name = 'rw'; Value = 'Remove-Worktree' }
    @{ Name = 'mkw'; Value = 'New-Worktree' }
    @{ Name = 'cr'; Value = 'Set-Repository' }
    @{ Name = 'mkr'; Value = 'New-Repository' }
    @{ Name = 'copilot'; Value = 'Start-Copilot' }
    @{ Name = 'code'; Value = 'Start-VsCode' }
)

foreach ($entry in $aliasEntries) {
    if ($null -ne (Get-Command -Name $entry.Value -ErrorAction Ignore)) {
        Set-Alias -Name $entry.Name -Value $entry.Value -Scope Global
    }
}
