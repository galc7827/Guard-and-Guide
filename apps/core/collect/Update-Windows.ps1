<#
.SYNOPSIS
    Guard & Guide: the Windows update step.

.DESCRIPTION
    Builds the update screens inside the app's window: every program with a newer version (from
    winget) and every program the app's check would question, each with a choice (Update, Remove,
    Keep or Ignore), plus Windows updates, Office, Dell/HP/Lenovo drivers and firmware, and the
    Windows 11 upgrade on Windows 10. Then it does what was chosen, shows each step as it goes, and
    saves what happened in update.json in the data folder. It never restarts the PC without asking.

    The Windows, Office and driver steps are scripts in the update folder.

.PARAMETER EmbedIn
    A Windows.Controls.ContentControl (the app's) to build the whole update UI in. Dot-source this
    script with it; it returns at once and the UI gathers in the background. Also give -OwnerWindow
    (the app's window), -DataDir (update.json is $DataDir\update.json), -AppRoot,
    -OnFinished { param($result) } (called with @{ run; restart } when the done screen's main
    button is pressed) and -OnBusy { param([bool]$busy) }.

.PARAMETER DataDir
    The app's data folder: update.json is saved there.

.PARAMETER AppRoot
    The app's folder, where the "Windows 11" folder is. Default: the folder above this one.

.PARAMETER ComputerName
    The computer's name, shown in the window. Default: this computer's name.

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
    [string]$DataDir = '',
    [string]$ComputerName = '',
    [string]$AppRoot = '',
    [string]$PlanFile = '',
    [switch]$ListOnly,
    [switch]$DryRun,
    [string]$AppUpdatesFile = '',
    [string]$AppsFile = '',
    [string]$PretendCpu = '',
    [switch]$PretendWindows10,
    [string]$PretendMaker = '',
    [object]$EmbedIn = $null,
    [object]$OwnerWindow = $null,
    [scriptblock]$OnFinished = $null,
    [scriptblock]$OnBusy = $null,
    [switch]$SaveDryRun,
    [switch]$PretendNoRestorePoint,
    # What the app's last check found about Windows 10 support ('no', 'esu|<until>', 'ending|<date>', 'yes').
    [string]$WindowsSupport = '',
    # The last check's Windows 11 verdict ('yes', 'fixable|<what to change>', 'no|<why not>', 'unknown');
    # without one (no check yet) the page works it out itself.
    [string]$Windows11 = '',
    # The time of that check, as the report has it: a choice is saved with it (Save-Choice).
    [string]$CheckedAt = ''
)

$ErrorActionPreference = 'Continue'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
if (-not $AppRoot) { $AppRoot = Split-Path -Parent $ScriptDir }
$CorePath = [IO.Path]::Combine($ScriptDir, 'UpdateCore.ps1')
. $CorePath

# The test files stand in for this PC's programs and winget: nothing is ever run with them.
if (($AppsFile -or $AppUpdatesFile) -and -not $ListOnly) { $DryRun = [switch]$true }
Initialize-Upd @{
    ScriptDir = $ScriptDir; AppRoot = $AppRoot; DataDir = $DataDir; DryRun = [bool]$DryRun; Quiet = [bool]$ListOnly; SaveDryRun = [bool]$SaveDryRun
    AppUpdatesFile = $AppUpdatesFile; AppsFile = $AppsFile; PretendWindows10 = [bool]$PretendWindows10; PretendMaker = $PretendMaker; PretendCpu = $PretendCpu; Windowed = [bool]$EmbedIn; Winget = $null
    PretendNoRestore = [bool]($PretendNoRestorePoint -and $DryRun); WindowsSupport = $WindowsSupport; Windows11 = $Windows11; CheckedAt = $CheckedAt
    Managed = $(if ($AppsFile) { $false })   # (else it is read when it matters: Test-ManagedPc)
}

# Inside the Guard & Guide window: build the update UI in its ContentControl and return
# at once (this script must be dot-sourced so the window's handlers can find the functions).
if ($EmbedIn) {
    . ([IO.Path]::Combine($ScriptDir, 'UpdateWindow.ps1'))
    $embedLabel = $ComputerName
    if (-not $embedLabel) { $embedLabel = $env:COMPUTERNAME }
    Start-EmbeddedUpdate @{ host = $EmbedIn; owner = $OwnerWindow; onFinished = $OnFinished; onBusy = $OnBusy; corePath = $CorePath; label = $embedLabel }
    return
}

# Without the app's window this script only lists the choices (-ListOnly) or carries out a plan
# (-PlanFile); both are for tests and automation.
if (-not $ListOnly -and -not $PlanFile) {
    Write-Host '  Update-Windows.ps1 runs inside the Guard & Guide window (-EmbedIn).' -ForegroundColor Yellow
    exit 2
}

if (-not $ListOnly -and -not $DryRun -and -not (Test-Admin)) {
    Say '  The update step needs administrator rights.' 'Yellow'
    exit 1
}

Say ''
Say '  Guard & Guide - update and clean up' 'Cyan'
Say '  Looking at this PC...'
$global:QacCoreUpd.MySid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$global:QacCoreUpd.SignedIn = Get-SignedInSids
if ($AppUpdatesFile) { $global:QacCoreUpd.Winget = 'winget.exe' }
else {
    $w = Find-Winget
    if (-not (Test-WingetWorks $w)) { $w = $null }
    $global:QacCoreUpd.Winget = $w
}
$hasWinget = [bool]$global:QacCoreUpd.Winget
$apps = @(Get-InstalledPrograms)
$updates = Get-WingetUpdates
$global:QacCoreUpd.CheckOk = [bool]$updates.ok
$review = Get-ProgramReview $apps
$rows = Get-Choices $apps $updates.list $review
$facts = Get-Facts
$facts.officeRetired = Test-OfficeRetired $rows

if ($ListOnly) {
    $out = @{ facts = @{ windows10 = $facts.windows10; office = $facts.office; officeRetired = $facts.officeRetired; vendor = $facts.vendor; win11Block = $facts.win11Block; win11Verdict = $facts.win11Verdict; win11Reasons = @($facts.win11Reasons); why10 = $facts.why10; support = $facts.support; winget = $hasWinget }; programs = @($rows) }
    ConvertTo-Json -InputObject $out -Depth 6
    exit 0
}

if ($PlanFile) {
    $pj = [IO.File]::ReadAllText($PlanFile, $global:QacCoreUpd.Utf8) | ConvertFrom-Json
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
    $global:QacCoreUpd.Ignores = $ignores
    $tasks = Get-PlanTasks $plan $facts
    $run = Invoke-Plan $tasks $facts $null
    $bad = @($tasks | Where-Object { $_.state -eq 'failed' -or $_.state -eq 'attention' }).Count
    Say ''
    if (@($tasks | Where-Object { $_.kind -eq 'restore' -and $_.state -ne 'done' }).Count) { Say '  Nothing was updated, because no restore point could be made.' 'Yellow' }
    elseif ($bad -eq 1) { Say '  Finished, with 1 item to look at above.' 'Yellow' } elseif ($bad -gt 1) { Say ('  Finished, with {0} items to look at above.' -f $bad) 'Yellow' } else { Say '  Finished.' 'Green' }
    if ($global:QacCoreUpd.PowerHold) { Say ('  ' + $FirmwareHoldWords) 'Yellow' }
    if ($DryRun) { Say '  Dry run: nothing was changed.' }
    exit 0
}
