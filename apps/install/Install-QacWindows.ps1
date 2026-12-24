# Guard & Guide (Windows): the installer window. Started by
# "Install Guard and Guide <version>.exe" (no console window), as administrator.
# It installs or upgrades the app into C:\Program Files\Guard and Guide, keeping the
# person's settings and past checks. The steps themselves are in QacInstallCommon.ps1, the window
# (shared with the uninstaller) in QacInstallWindow.ps1.
#
#   -Unattended         no window: install now (tests, and a quiet install)
#   -CopyWindows11      with -Unattended: also copy the Windows 11 files beside the installer (Windows 10 only)
#   -Source <folder>    the folder with the files to install (default: two folders above this script)
#   -From <folder>      where the installer exe was started from: the Windows 11 files are looked for
#                       there and one folder up (default: beside -Source)
#   -Preview <page>     development: show one page of the window (welcome, working, done, error)
#   -SavePng <file>     with -Preview: save the window as a picture and exit
#   -AutoStart          development and tests: press Install by itself and close the window when it is done (the exit code says how it went)
#                       (or at once when a newer version is already installed: exit 2, nothing changed)
#
# Exit codes: 0 installed, 2 cancelled (or closed after it said a newer version is already here),
# 3 failed (the window said why); with -Unattended a failure is 1, and 4 when a newer version is
# already installed (nothing is changed). Pure ASCII.
param(
    [switch]$Unattended,
    [switch]$CopyWindows11,
    [string]$Source,
    [string]$From,
    [string]$Preview,
    [string]$SavePng,
    [switch]$AutoStart
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
. (Join-Path $here 'QacInstallCommon.ps1')
if (-not $Source) { $Source = Get-QacSourceRoot $here }
$Source = [IO.Path]::GetFullPath($Source)
if ($From) { $From = [IO.Path]::GetFullPath($From) }
$near = $Source
if ($From) { $near = $From }

if ($Unattended) {
    $newer = Get-QacNewerInstalled
    if ($newer) {
        Write-Output (Get-QacNewerText $newer)
        exit 4
    }
    try {
        $r = Invoke-QacInstall $Source ([bool]$CopyWindows11) $null $From
        foreach ($w in $r.warnings) { Write-Output ('Warning: ' + $w) }
        Write-Output 'Installed.'
        exit 0
    } catch {
        Write-Output ('Failed: ' + $_.Exception.Message)
        exit 1
    }
}

. (Join-Path $here 'QacInstallWindow.ps1')

$paths = Get-QacPaths
$installedVersion = Get-QacInstalledVersion
# The earlier name of the installed copy (QAC Computer Guardian or older), or $null.
$oldName = Get-QacOldName $paths
$askReminder = -not (Test-QacHasSettings $paths)
$win11 = $null
if (Test-QacWindows10) { $win11 = Find-QacWindows11 $near }
$free = Get-QacFreeBytes $paths.Install
$win11Room = $false
if ($win11) { $win11Room = ($free -ge ($win11.Bytes + 1GB)) }

$win.Title = 'Install Guard & Guide'
$dot = ' ' + [char]0xB7 + ' '
(El 'HeadSub').Text = 'Version ' + $script:QacVersion + $dot + 'Made by Craft and Logic Studio' + $dot + 'Free'
(El 'WelcomeTitle').Text = 'Ready to install'
(El 'WelcomeIntro').Text = 'Guard & Guide checks this computer, helps keep it up to date, and teaches how to stay safe online. It is free, with no ads and nothing to buy.'
Set-QacButtons 'Install' 'Cancel'
(El 'BtnPrimary').IsDefault = $true

$showInstalled = $installedVersion
if ($Preview -like 'welcome*') { $askReminder = ($Preview -eq 'welcome' -or $Preview -eq 'welcome-plain') }
if ($Preview -eq 'welcome-upgrade') { $showInstalled = 'an earlier version'; $oldName = $null }
if ($Preview -eq 'welcome-rename') { $showInstalled = '2.6.3'; $oldName = 'QAC Computer Guardian' }
if ($Preview -eq 'welcome-same') { $showInstalled = $script:QacVersion }
if ($Preview -eq 'welcome-newer') { $showInstalled = '99.0.0' }
# Compared with this installer's version: an older installer never quietly puts an older version back.
$versionCmp = $null
if ($showInstalled) { $versionCmp = Compare-QacVersion $showInstalled $script:QacVersion }
$newerInstalled = ($versionCmp -eq 1)
if ($newerInstalled) {
    (El 'WelcomeTitle').Text = 'A newer version is already here'
    (El 'WelcomeIntro').Visibility = 'Collapsed'
    (El 'UpgradeNote').Visibility = 'Visible'
    (El 'UpgradeText').Text = (Get-QacNewerText $showInstalled) + ' You can close this window.'
    Set-QacButtons '' 'Close'
} elseif ($versionCmp -eq 0) {
    (El 'WelcomeTitle').Text = 'Ready to install again'
    (El 'UpgradeNote').Visibility = 'Visible'
    (El 'UpgradeText').Text = 'This version of Guard & Guide is already on this computer. This will install it again. Your settings and past checks are kept.'
    Set-QacButtons 'Install again' 'Cancel'
} elseif ($showInstalled) {
    (El 'WelcomeTitle').Text = 'Ready to update'
    (El 'UpgradeNote').Visibility = 'Visible'
    (El 'UpgradeText').Text = 'Guard & Guide is already on this computer. This will update it. Your settings and past checks are kept.'
    if ($oldName) { (El 'UpgradeText').Text = $oldName + ' is on this computer. This will update it to Guard & Guide, its new name. Your settings and past checks are kept.' }
    Set-QacButtons 'Update' 'Cancel'
} else {
    foreach ($b in @(
        'It adds the program and a Start menu shortcut. You can remove them any time in Windows Settings, under Apps.',
        'Windows asks for permission, because checking and updating need it.',
        'Your check results stay on this computer. They are never sent anywhere.'
    )) { [void](El 'Bullets').Children.Add((New-Bullet $b)) }
    (El 'SmallPrint').Visibility = 'Visible'
    (El 'SmallPrint').Text = 'Free to use and share, under the MIT License.'
}
# The settings of an earlier install are kept, so then there is nothing to ask.
if ($askReminder -and -not $newerInstalled) {
    (El 'OptionCard').Visibility = 'Visible'
    (El 'OptionCheck').Content = 'Remind me once a month to check this computer'
    (El 'OptionText').Visibility = 'Visible'
    (El 'OptionText').Text = 'Everyone who uses this computer sees it. You can change this or turn it off in Settings.'
}

$sampleWin11 = ($Preview -like 'welcome*' -and $Preview -ne 'welcome-plain')
if ($sampleWin11 -and -not $win11) { $win11 = @{ Dir = 'sample'; Bytes = [long]8.5GB }; $win11Room = $true; $free = [long]120GB }
if ($win11 -and -not $newerInstalled) {
    (El 'Win11Card').Visibility = 'Visible'
    if ($win11Room) {
        (El 'Win11Check').Content = 'Also copy the Windows 11 files found next to the installer (' + (Format-QacSize $win11.Bytes) + ')'
        (El 'Win11Text').Text = 'Only needed if you want to upgrade this computer to Windows 11 later. This computer has ' + (Format-QacSize $free) + ' free.'
    } else {
        (El 'Win11Check').Content = 'Copy the Windows 11 files found next to the installer (' + (Format-QacSize $win11.Bytes) + ')'
        (El 'Win11Check').IsEnabled = $false
        (El 'Win11Text').Text = 'There is not enough room on this computer: it has ' + (Format-QacSize $free) + ' free, and these files need ' + (Format-QacSize ($win11.Bytes + 1GB)) + '.'
    }
}

Show-Page 'Welcome'
if ($newerInstalled) { $state.page = 'newer' }

function Show-Done($result) {
    $word = $(if ($result.reinstalled) { 'installed again' } elseif ($result.upgraded) { 'updated' } else { 'installed' })
    $text = 'You can find it in the Start menu.'
    if ($result.oldName) { $text = $result.oldName + ' is now called Guard & Guide. ' + $text + ' If ' + $result.oldName + ' is pinned to your taskbar or is on your desktop, remove that old icon and pin Guard & Guide instead.' }
    Show-QacDone 'done' ('Guard & Guide is ' + $word) $text $result.warnings
    Set-QacButtons 'Open Guard & Guide' 'Close'
    $state.exit = 0
}

$notInstalled = 'It could not be installed'
function Start-Install {
    Start-QacWork $(if ($versionCmp -eq 0 -or -not $installedVersion) { 'Installing' } else { 'Updating' }) {
        Invoke-QacInstall $a.source $a.win11 $report $a.from $a.remind $stop
    } @{
        source = $Source; from = [string]$From; remind = [bool](El 'OptionCheck').IsChecked
        win11 = [bool]((El 'Win11Check').IsChecked -and (El 'Win11Check').IsEnabled)
    } { param($result) Show-Done $result } { param($message) Show-QacError $notInstalled $message } 'The installer could not finish. Restart the computer, then try again.'
}

(El 'BtnPrimary').Add_Click({
    switch ($state.page) {
        'welcome' { Start-Install }
        'error' { Start-Install }
        'done' {
            try {
                # (Started directly: Start-Process goes by Windows' file types, which any program can change.)
                $start = New-Object Diagnostics.ProcessStartInfo $paths.Exe
                $start.UseShellExecute = $false; $start.WorkingDirectory = $paths.Install
                [void][Diagnostics.Process]::Start($start)
            } catch { }
            $win.Close()
        }
    }
})

if ($Preview) {
    switch ($Preview) {
        'working' { Show-Page 'Working'; (El 'WorkTitle').Text = 'Installing'; (El 'Bar').Value = 55; (El 'WorkStep').Text = 'Adding it to the Start menu'; Set-QacButtons '' '' }
        'done' { Show-Done @{ upgraded = $false; warnings = @() } }
        'done-rename' { Show-Done @{ upgraded = $true; oldName = 'QAC Computer Guardian'; warnings = @() } }
        'done-warn' { Show-Done @{ upgraded = $true; warnings = @('The reminder could not be set up. You can turn it on later in the app''s Settings.') } }
        'error' { Show-QacError $notInstalled 'Guard & Guide is open. Close it, then try again.' }
    }
    if ($SavePng) { Save-QacPicture $SavePng; exit 0 }
}

if ($AutoStart) { $win.Add_ContentRendered({ if ($state.page -eq 'welcome') { Start-Install } elseif ($state.page -eq 'newer') { $win.Close() } }) }
[void]$win.ShowDialog()
exit $state.exit
