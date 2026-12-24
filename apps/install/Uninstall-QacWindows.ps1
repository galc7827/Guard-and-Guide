# Guard & Guide (Windows): removes the app. Started by "Uninstall Guard and Guide.exe" (the list of
# installed apps in Windows Settings), as administrator, from a copy of these scripts in a folder of
# its own, so the install folder can go; that copy is removed at the end. It asks once, in a window
# like the installer's (QacInstallWindow.ps1), then removes the program, the Start menu shortcut, the
# reminder, the saved settings and the entry in the list. The past checks are kept unless the person
# says otherwise.
#
#   -Quiet          no window (tests); the past checks are removed too, except with -KeepChecks
#   -KeepChecks     with -Quiet: keep the past checks
#   -RemoveChecks   in the window, the box that keeps the past checks starts without its tick
#   -AutoStart      development and tests: press Remove by itself and close the window when it is done
#   -Preview <page> development: show one page of the window (ask, working, done, done-left, error)
#   -SavePng <file> with -Preview: save the window as a picture and exit
#
# Exit codes: 0 removed, 2 cancelled, 3 failed or not all of it could be removed (the window said
# why); with -Quiet a failure is 1. Pure ASCII.
param(
    [switch]$KeepChecks,
    [switch]$RemoveChecks,
    [switch]$Quiet,
    [switch]$AutoStart,
    [string]$Preview,
    [string]$SavePng
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'QacInstallCommon.ps1')
$Source = Get-QacSourceRoot $PSScriptRoot
$notRemoved = 'It could not be removed'
$again = 'Restart the computer, then remove it again: open Windows Settings, then Apps, then Installed apps (on Windows 10: Apps & features).'
$code = 1
try {
    if ($Quiet) {
        try {
            $r = Invoke-QacUninstall ([bool]$KeepChecks) $null
            foreach ($w in $r.warnings) { Write-Output ('Warning: ' + $w) }
            if ($r.done) { Write-Output 'Removed.'; $code = 0 } else { Write-Output ('Not fully removed yet. ' + $again) }
        } catch { Write-Output ('Failed: ' + $_.Exception.Message) }
    } else {
        . (Join-Path $PSScriptRoot 'QacInstallWindow.ps1')
        $win.Title = 'Remove Guard & Guide'
        (El 'HeadSub').Text = 'Version ' + $script:QacVersion
        (El 'WelcomeTitle').Text = 'Remove Guard & Guide?'
        (El 'WelcomeIntro').Text = 'This removes the program, its Start menu shortcut and its reminder. Your own files are not touched. Updates and programs that you installed with it stay.'
        $ask = ($Preview -or (Test-QacHasChecks (Get-QacPaths)))
        if ($ask) { (El 'OptionCard').Visibility = 'Visible' }
        (El 'OptionCheck').Content = 'Keep my past checks, in case I install it again'
        (El 'OptionCheck').IsChecked = ($ask -and -not $RemoveChecks)
        Set-QacButtons 'Remove' 'Cancel'
        Show-Page 'Welcome'

        function Show-Removed($result) {
            if ($result.done) {
                Show-QacDone 'done' 'Guard & Guide has been removed' $(if ($result.keptChecks) { 'Your past checks were kept on this computer.' } else { '' }) $result.warnings
                $state.exit = 0
            } else {
                (El 'WarnTitle').Text = 'What is left'
                Show-QacDone 'attention' 'Guard & Guide is not fully removed yet' $again $result.warnings
                $state.exit = 3
            }
            Set-QacButtons '' 'Close'
        }

        function Start-Remove {
            Start-QacWork 'Removing' { Invoke-QacUninstall $a.keep $report } @{ keep = [bool](El 'OptionCheck').IsChecked } { param($result) Show-Removed $result } { param($message) Show-QacError $notRemoved $message } $again
        }

        (El 'BtnPrimary').Add_Click({ Start-Remove })
        if ($AutoStart) { $win.Add_ContentRendered({ if ($state.page -eq 'welcome') { Start-Remove } }) }

        switch ($Preview) {
            'working' { Show-Page 'Working'; (El 'WorkTitle').Text = 'Removing'; (El 'Bar').Value = 40; (El 'WorkStep').Text = 'Removing the program'; Set-QacButtons '' '' }
            'done' { Show-Removed @{ done = $true; keptChecks = $true; warnings = @() } }
            'done-left' { Show-Removed @{ done = $false; warnings = @('Some of the program''s files could not be removed from C:\Program Files\Guard and Guide.') } }
            'error' { Show-QacError $notRemoved 'Guard & Guide is open. Close it, then try again.' }
        }
        if ($Preview -and $SavePng) { Save-QacPicture $SavePng; $code = 0 }
        else { [void]$win.ShowDialog(); $code = $state.exit }
    }
} finally {
    Remove-QacTempCopy $Source
}
exit $code
