# QAC Computer Updater (Windows): removes the app. Started by "Uninstall QAC Computer Updater.exe"
# (Apps & features), as administrator, from a temporary copy so the install folder can go.
# It removes the program, the Start menu shortcut, the Apps & features entry, the monthly
# reminder and the saved settings, and asks whether to keep the past checks.
#
#   -KeepChecks     keep the past checks (no question)
#   -RemoveChecks   remove the past checks too (no question)
#   -Quiet          show no windows (tests); without -KeepChecks the checks are removed
#
# Exit codes: 0 removed, 2 cancelled, 3 failed (a message said why); with -Quiet a failure is 1.
# Pure ASCII.
param(
    [switch]$KeepChecks,
    [switch]$RemoveChecks,
    [switch]$Quiet
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'QacInstallCommon.ps1')

if ($Quiet) {
    try {
        $r = Invoke-QacUninstall ([bool]$KeepChecks) $null
        foreach ($w in $r.warnings) { Write-Output ('Warning: ' + $w) }
        Write-Output 'Removed.'
        exit 0
    } catch {
        Write-Output ('Failed: ' + $_.Exception.Message)
        exit 1
    }
}

Add-Type -AssemblyName PresentationFramework
$title = 'Remove QAC Computer Updater'
$keep = [bool]$KeepChecks
if (-not $KeepChecks -and -not $RemoveChecks) {
    $q = [Windows.MessageBox]::Show("This removes QAC Computer Updater from this computer.`n`nDo you want to keep your past computer checks, in case you install it again later?`n`nYes: remove the program but keep my past checks.`nNo: remove everything.", $title, 'YesNoCancel', 'Question')
    if ($q -eq 'Cancel') { exit 2 }
    $keep = ($q -eq 'Yes')
}
try {
    $r = Invoke-QacUninstall $keep $null
    $text = 'QAC Computer Updater has been removed.'
    if ($keep) { $text += "`n`nYour past checks were kept." }
    if ($r.warnings.Count) { $text += "`n`nA few things could not be removed:`n- " + ($r.warnings -join "`n- ") }
    [void][Windows.MessageBox]::Show($text, $title, 'OK', 'Information')
    exit 0
} catch {
    [void][Windows.MessageBox]::Show("It could not be removed.`n`n" + $_.Exception.Message, $title, 'OK', 'Warning')
    exit 3
}
