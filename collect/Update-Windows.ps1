<#
.SYNOPSIS
    Computer Check-Up Kit: update and clean up this PC (the UPDATE step).

.DESCRIPTION
    Opens the update window: it lists every program with a newer version (from winget) and
    every program the check-up would question, each with a choice (Update, Remove, Keep or Ignore),
    plus Windows updates, Office, Dell/HP/Lenovo drivers and firmware, and the Windows 11
    upgrade on Windows 10. Then it does what was chosen, shows each step as it goes, and saves
    what happened in the visit's update.json for the report. It never restarts the PC without
    asking.

    Start Check-Up runs this when you choose UPDATE. The Windows, Office and driver steps are
    WTS PC Care's own scripts (in the update folder).

.PARAMETER Visit
    The visit folder on the stick; update.json is saved there, and program icons are read from
    its before.json.

.PARAMETER Nickname
    The computer's name in the check-up, shown in the window.

.PARAMETER KitRoot
    The kit folder on the stick, where the "Windows 11" folder is. Default: the folder above this one.

.PARAMETER PlanFile
    For tests and automation: a JSON plan to carry out with no window.

.PARAMETER ListOnly
    For tests: print every program's choices (suggested ones marked) as JSON and stop.

.PARAMETER DryRun
    Show everything but change nothing and save nothing.

.PARAMETER AppUpdatesFile
    For tests: a text file of winget output, read instead of running winget.

.PARAMETER AppsFile
    For tests: a JSON list of installed programs ({name, version, publisher, scope, and its
    uninstall, quiet or msi entry; account for a program of another account}).

.PARAMETER Preview
    For development: save a picture of one screen (PreviewScreen: choose, confirm, work, done,
    offline, open, risk or win11) and stop.

.PARAMETER EmbedIn
    For the QAC Computer Updater window: a Windows.Controls.ContentControl to build the whole
    update UI in. Dot-source this script with it; it returns at once and the UI gathers in the
    background. Also give -Owner (the window), -Visit (the data folder; update.json is
    $Visit\update.json), -KitRoot, -OnFinished { param($result) } (called with @{ run; restart }
    when the done screen's main button is pressed) and -OnBusy { param([bool]$busy) }.

.PARAMETER SaveDryRun
    For tests: save update.json even in a dry run (the run is marked dryRun).

.PARAMETER PretendCpu
    For tests: the processor's name as Windows would give it.

.PARAMETER PretendMaker
    For tests: the PC's maker as Windows would give it (e.g. "ASUSTeK COMPUTER INC.").

.PARAMETER PretendNoRestorePoint
    For tests, in a dry run only: the restore point cannot be made (so nothing else may run).
#>
param(
    [string]$Visit = '',
    [string]$Nickname = '',
    [string]$KitRoot = '',
    [string]$PlanFile = '',
    [switch]$ListOnly,
    [switch]$DryRun,
    [string]$AppUpdatesFile = '',
    [string]$AppsFile = '',
    [string]$Preview = '',
    [ValidateSet('choose', 'confirm', 'work', 'done', 'hold', 'offline', 'open', 'risk', 'win11', 'norestore')]
    [string]$PreviewScreen = 'choose',
    [string]$PretendCpu = '',
    [switch]$PretendWindows10,
    [string]$PretendMaker = '',
    [object]$EmbedIn = $null,
    [object]$Owner = $null,
    [scriptblock]$OnFinished = $null,
    [scriptblock]$OnBusy = $null,
    [switch]$SaveDryRun,
    [switch]$PretendNoRestorePoint
)

$ErrorActionPreference = 'Continue'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
if (-not $KitRoot) { $KitRoot = Split-Path -Parent $ScriptDir }
$CorePath = [IO.Path]::Combine($ScriptDir, 'UpdateCore.ps1')
. $CorePath

# The test files stand in for this PC's programs and winget: nothing is ever run with them.
if (($AppsFile -or $AppUpdatesFile) -and -not $ListOnly -and -not $Preview) { $DryRun = [switch]$true }
Initialize-Upd @{
    ScriptDir = $ScriptDir; KitRoot = $KitRoot; Visit = $Visit; DryRun = [bool]($DryRun -or $Preview); Quiet = [bool]$ListOnly; SaveDryRun = [bool]$SaveDryRun; IgnoreFileOnly = [bool]$EmbedIn; Personal = [bool]$EmbedIn
    AppUpdatesFile = $AppUpdatesFile; AppsFile = $AppsFile; PretendWindows10 = [bool]$PretendWindows10; PretendMaker = $PretendMaker; PretendCpu = $PretendCpu; Windowed = [bool]$EmbedIn; Winget = $null
    PretendNoRestore = [bool]($PretendNoRestorePoint -and ($DryRun -or $Preview))
}

# Inside the QAC Computer Updater window: build the update UI in its ContentControl and return
# at once (this script must be dot-sourced so the window's handlers can find the functions).
if ($EmbedIn) {
    . ([IO.Path]::Combine($ScriptDir, 'UpdateWindow.ps1'))
    $embedLabel = $Nickname
    if (-not $embedLabel) { $embedLabel = $env:COMPUTERNAME }
    Start-EmbeddedUpdate @{ host = $EmbedIn; owner = $Owner; onFinished = $OnFinished; onBusy = $OnBusy; corePath = $CorePath; label = $embedLabel }
    return
}

# For the start window (Start Check-Up): a line it reads, "@@CHECKUP@@" and a JSON object.
function Send-StartWindow($Message) {
    if (-not $global:CheckupUi) { return }
    [Console]::Out.WriteLine('@@CHECKUP@@' + (ConvertTo-Json -InputObject $Message -Compress -Depth 4))
    [Console]::Out.Flush()
}

if (-not $ListOnly -and -not $DryRun -and -not $Preview -and -not (Test-Admin)) {
    Send-StartWindow @{ t = 'refused'; message = 'The update step needs administrator permission. Close the check-up window, open Start Check-Up again and click Yes when Windows asks.' }
    Say '  The update step needs administrator rights. Run Start Check-Up again and click Yes when Windows asks.' 'Yellow'
    exit 1
}

Say ''
Say '  Computer Check-Up Kit - update and clean up' 'Cyan'
Say '  Looking at this PC...'
$global:CheckupUpd.MySid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$global:CheckupUpd.SignedIn = Get-SignedInSids
if ($AppUpdatesFile) { $global:CheckupUpd.Winget = 'winget.exe' }
else {
    $w = Find-Winget
    # winget that is missing or does not answer can be repaired the way WTS PC Care does it,
    # when you say so (it installs Microsoft's App Installer); the repair is recorded.
    if (-not (Test-WingetWorks $w)) {
        $w = $null
        if (-not $DryRun -and -not $Preview -and -not $ListOnly -and -not $PlanFile -and (Test-Admin)) {
            Say ''
            Say '  winget (Microsoft''s app installer) is missing or not working, so programs cannot be updated.' 'Yellow'
            Say '  Programs can still be removed without it.'
            if ($global:CheckupUi) {
                # The start window asks, and answers on this PowerShell's input.
                Send-StartWindow @{ t = 'ask'; title = 'Repair winget?'; text = 'winget, Microsoft''s app installer, is missing or not working on this PC, so programs cannot be updated (they can still be removed). Repairing it installs Microsoft''s App Installer from Microsoft. It takes a few minutes.'; yes = 'Repair winget'; no = 'Not now' }
                $ans = 'n'
                if ("$([Console]::In.ReadLine())".Trim() -eq 'yes') { $ans = 'y' }
            } else {
                $ans = Read-Host '  Repair winget now? It installs Microsoft''s App Installer from Microsoft (Y/n)'
            }
            if ($ans -notmatch '^\s*[nN]') {
                # A restore point first, as before any update: no restore point, no repair.
                Send-StartWindow @{ t = 'status'; text = 'Making a restore point first.' }
                Say '  Making a restore point first...'
                $rp = New-VerifiedRestorePoint (Get-RestorePointName)
                if (-not $rp.ok) {
                    Say ('  ' + $rp.message + ', so winget was not repaired. ' + $rp.help) 'Yellow'
                } else {
                    Send-StartWindow @{ t = 'status'; text = 'Repairing winget, Microsoft''s app installer. This takes a few minutes.' }
                    Say '  Repairing winget (a few minutes)...'
                    $w = Repair-Winget
                    Save-WingetRepair ([bool]$w)
                    if ($w) { Say '  winget works now.' 'Green' } else { Say '  winget still does not work; program updates are left out.' 'Yellow' }
                }
            }
        }
    }
    $global:CheckupUpd.Winget = $w
}
$hasWinget = [bool]$global:CheckupUpd.Winget
$apps = @(Get-InstalledPrograms)
$updates = Get-WingetUpdates
$global:CheckupUpd.CheckOk = [bool]$updates.ok
$review = Get-ProgramReview $apps
$rows = Get-Choices $apps $updates.list $review
$facts = Get-Facts

if ($ListOnly) {
    $out = @{ facts = @{ windows10 = $facts.windows10; office = $facts.office; vendor = $facts.vendor; win11Block = $facts.win11Block; win11Verdict = $facts.win11Verdict; winget = $hasWinget }; programs = @($rows) }
    ConvertTo-Json -InputObject $out -Depth 6
    exit 0
}

if ($PlanFile) {
    $pj = [IO.File]::ReadAllText($PlanFile, $global:CheckupUpd.Utf8) | ConvertFrom-Json
    # Each program in the plan is looked up in this PC's list by name: what is run comes from
    # this PC's own entries, never from the plan.
    $progs = @()
    $ignores = @()
    foreach ($x in @($pj.programs)) {
        if (-not $x) { continue }
        $n = "$($x.name)".Trim()
        $act = "$($x.action)"
        $row = $rows | Where-Object { $_.name -ieq $n } | Select-Object -First 1
        if ($act -eq 'ignore' -and $row) { $ignores += @{ name = $row.name; id = $row.id; version = $row.version; available = $row.available }; continue }
        if ($act -ne 'update' -and $act -ne 'remove') { continue }
        if ($row -and (($act -eq 'remove' -and $row.canRemove) -or ($act -eq 'update' -and $row.canUpdate))) {
            $p = @{}
            foreach ($k in $row.Keys) { $p[$k] = $row[$k] }
            $p.action = $act
            $progs += $p
        } else {
            $why = ''
            if ($row) {
                $why = "$($row.lock)".Trim()
                if (-not $why -and $act -eq 'update') { $why = 'winget does not list an update for it.' }
            }
            $progs += @{ name = $n; id = $null; action = $act; scope = 'machine'; version = ''; available = ''; missing = $true; blocked = $why }
        }
    }
    # Only true itself turns a step on ("false" as text does not).
    $on = { param($v) ($v -is [bool]) -and $v }
    $plan = @{ restorePoint = (& $on $pj.restorePoint); windowsUpdates = (& $on $pj.windowsUpdates); includeDrivers = (& $on $pj.includeDrivers); office = (& $on $pj.office); vendor = (& $on $pj.vendor); win11 = (& $on $pj.win11); programs = $progs }
    $global:CheckupUpd.Ignores = $ignores
    $tasks = Get-PlanTasks $plan $facts
    $run = Invoke-Plan $tasks $facts $null
    $bad = @($tasks | Where-Object { $_.state -eq 'failed' -or $_.state -eq 'attention' }).Count
    Say ''
    if (@($tasks | Where-Object { $_.kind -eq 'restore' -and $_.state -ne 'done' }).Count) { Say '  Nothing was updated, because no restore point could be made.' 'Yellow' }
    elseif ($bad -eq 1) { Say '  Finished, with 1 item to look at above.' 'Yellow' } elseif ($bad -gt 1) { Say ('  Finished, with {0} items to look at above.' -f $bad) 'Yellow' } else { Say '  Finished.' 'Green' }
    if ($global:CheckupUpd.PowerHold) { Say ('  ' + $FirmwareHoldWords) 'Yellow' }
    if ($DryRun) { Say '  Dry run: nothing was changed.' }
    exit 0
}

. ([IO.Path]::Combine($ScriptDir, 'UpdateWindow.ps1'))
$label = $Nickname
if (-not $label) { $label = $env:COMPUTERNAME }
$icons = Get-SavedIcons
Say '  The update window is open.'
$result = Show-UpdateWindow $rows $facts $icons $label $hasWinget $CorePath $Preview $PreviewScreen
if ($Preview) {
    Say ('  Saved ' + $Preview)
    if ($script:UW.finished) { Say ('  Its button: ' + $script:UW.BtnMain.Content) }
    exit 0
}
$global:CheckupUpdateStarted = [bool]$result.started
# A firmware update that may still be running: nothing after this says to restart.
$global:CheckupRestartNeeded = ([bool]$result.restart -and -not [bool]$result.powerHold)
if (-not $result.started) { Say '  Closed without changes.'; exit 0 }
$run = $result.run
if ($run) {
    $nDone = @($run.programs | Where-Object { $_.result -eq 'done' }).Count
    if ($DryRun) { Say '  Dry run finished; nothing was changed.' } else { Say ('  Finished: {0} program change(s). Details are in the window and the report.' -f $nDone) 'Green' }
}
if ($result.powerHold) { Say ('  ' + $FirmwareHoldWords) 'Yellow' }
if ($script:UW.restartNow -and -not $DryRun) {
    # Started from Start Check-Up: it restarts after adding the update log to the report data.
    if ($global:CheckupRestartByCaller) { $global:CheckupRestartRequested = $true }
    else { Restart-CheckupPC }
}
exit 0
