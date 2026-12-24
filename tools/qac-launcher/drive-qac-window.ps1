# Guard & Guide (Windows), for development and tests: drives the real app window with
# UI Automation, as clicks would, from a test install, and saves a picture at each step.
# It opens a window on the screen. Pure ASCII. Exits 0 when every step held, 1 on the first failure.
#
#   powershell -File drive-qac-window.ps1 -Exe "<install>\Guard and Guide.exe" -Data <data folder> -Shots <folder>
#
# The data folder must already exist (the installer makes it). The program is started with
# QAC_NO_ELEVATE=1 (no permission prompt), QAC_DATA_DIR and -UpdateDryRun (Updates change nothing).
# A copy installed in Program Files never takes -UpdateDryRun: its updates are real. For that one add
# -RealUpdates, only on a PC made for tests, as administrator and with no saved checks.
# Steps: check -> Overview (real model) -> Update now (choose, confirm, work, done) -> checks again,
# "what changed" -> History and one entry -> Settings (reminder day) -> close, nothing left over.
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [Parameter(Mandatory = $true)][string]$Data,
    [Parameter(Mandatory = $true)][string]$Shots,
    [string]$AssessArgs = '-SkipUpdateScan',
    [string]$TaskPrefix = 'QACTEST-ui ',
    [switch]$RealUpdates
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public class QacShot {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public struct RECT { public int L, T, R, B; }
}
'@
$AE = [Windows.Automation.AutomationElement]
$TS = [Windows.Automation.TreeScope]
New-Item -ItemType Directory -Force $Shots | Out-Null
$script:Launcher = $null
$script:AppPid = 0
$script:N = 0
trap {
    Write-Host ('ERROR: ' + $_.Exception.Message + ' at line ' + $_.InvocationInfo.ScriptLineNumber + ': ' + $_.InvocationInfo.Line.Trim())
    try { Save-Shot 'error' } catch {}
    try { Stop-All } catch {}
    exit 1
}

function Note([string]$T) { Write-Host ('[{0:HH:mm:ss}] {1}' -f (Get-Date), $T) }
function Dump-State {
    try {
        $c = New-Object Windows.Automation.PropertyCondition($AE::ProcessIdProperty, $script:AppPid)
        foreach ($w in $AE::RootElement.FindAll($TS::Children, $c)) { Write-Host ('  window: ' + $w.Current.Name + ' / ' + $w.Current.ControlType.ProgrammaticName) }
        foreach ($t in (Page-Texts | Select-Object -First 12)) { Write-Host ('  text: ' + $t) }
    } catch {}
}
function Fail([string]$Why) {
    Write-Host "FAIL: $Why"
    Dump-State
    try { Save-Shot 'failed' } catch {}
    Stop-All
    exit 1
}
function Stop-All {
    if ($script:AppPid) { Stop-Process -Id $script:AppPid -Force -ErrorAction SilentlyContinue }
    if ($script:Launcher) { Stop-Process -Id $script:Launcher.Id -Force -ErrorAction SilentlyContinue }
}

# The app window: the top-level window named Guard & Guide that belongs to the app's PowerShell.
function Get-Win {
    $c = New-Object Windows.Automation.PropertyCondition($AE::NameProperty, 'Guard & Guide')
    foreach ($w in $AE::RootElement.FindAll($TS::Children, $c)) {
        if ($script:AppPid -and $w.Current.ProcessId -eq $script:AppPid) { return $w }
    }
    return $null
}
# Asks the window to close, as Windows does. (On a screen that is never shown, the window pattern's
# Close does nothing after a list was open.)
function Close-Win {
    $w = Get-Win
    if ($w) { [void][QacShot]::PostMessage([IntPtr]$w.Current.NativeWindowHandle, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) }
}
function Find-Id($Id) {
    $w = Get-Win; if (-not $w) { return $null }
    return $w.FindFirst($TS::Descendants, (New-Object Windows.Automation.PropertyCondition($AE::AutomationIdProperty, $Id)))
}
function Find-Name([string]$Like, [string]$Type = '') {
    $w = Get-Win; if (-not $w) { return $null }
    foreach ($e in $w.FindAll($TS::Descendants, [Windows.Automation.Condition]::TrueCondition)) {
        if ($e.Current.IsOffscreen -and $e.Current.BoundingRectangle.IsEmpty) { continue }
        if ($e.Current.Name -like $Like -and (-not $Type -or $e.Current.ControlType.ProgrammaticName -eq "ControlType.$Type")) { return $e }
    }
    return $null
}
function Wait-For([scriptblock]$Cond, [string]$What, [int]$Sec = 60) {
    $t0 = Get-Date
    while (((Get-Date) - $t0).TotalSeconds -lt $Sec) {
        $r = $null
        try { $r = & $Cond } catch {}
        if ($r) { return $r }
        if ($script:AppPid -and -not (Get-Process -Id $script:AppPid -ErrorAction SilentlyContinue)) { Fail "the window closed while waiting for: $What" }
        Start-Sleep -Milliseconds 400
    }
    Fail "timed out waiting for: $What"
}
function Press($El, [string]$What) {
    if (-not $El) { Fail "nothing to press: $What" }
    $ip = $null
    if ($El.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$ip)) { $ip.Invoke(); Note "pressed $What"; return }
    $sp = $null
    if ($El.TryGetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern, [ref]$sp)) { $sp.Select(); Note "chose $What"; return }
    Fail "cannot press $What"
}
function Save-Shot([string]$Name) {
    $script:N++
    $w = Get-Win
    if (-not $w) { return }
    $h = [IntPtr]$w.Current.NativeWindowHandle
    $r = New-Object QacShot+RECT
    [void][QacShot]::GetWindowRect($h, [ref]$r)
    $bmp = New-Object Drawing.Bitmap(($r.R - $r.L), ($r.B - $r.T))
    $g = [Drawing.Graphics]::FromImage($bmp)
    $dc = $g.GetHdc()
    [void][QacShot]::PrintWindow($h, $dc, 2)
    $g.ReleaseHdc($dc); $g.Dispose()
    $file = Join-Path $Shots ('{0:00}-{1}.png' -f $script:N, $Name)
    $bmp.Save($file, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    Note "picture: $file"
}
function Page-Texts {
    $w = Get-Win
    $out = @()
    foreach ($e in $w.FindAll($TS::Descendants, [Windows.Automation.Condition]::TrueCondition)) {
        if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Text' -and -not $e.Current.IsOffscreen) { $out += $e.Current.Name }
    }
    return $out
}
function Check-Run([string]$Title) {
    Wait-For { (Find-Id 'ChkTitle') -and ((Find-Id 'ChkTitle').Current.Name -like "$Title*") } "the check starts ($Title)" 30 | Out-Null
    Save-Shot 'checking'
    # The check is done when the rail shows a score again and the check page is gone.
    Wait-For { $t = Find-Id 'ChkTitle'; (-not $t) -or $t.Current.IsOffscreen } 'the check finishes' 280 | Out-Null
}

# ---------------------------------------------------------------- start
if (-not (Test-Path -LiteralPath $Data -PathType Container)) { Write-Host "FAIL: the data folder must exist: $Data"; exit 1 }
$installed = $Exe -like ($env:ProgramFiles + '\*')
if ($installed -and -not $RealUpdates) { Write-Host 'FAIL: this installed copy would update the PC for real. See -RealUpdates.'; exit 1 }
$env:QAC_NO_ELEVATE = '1'
$env:QAC_DATA_DIR = $Data
$env:QAC_TASK_PREFIX = $TaskPrefix
if ($AssessArgs) { $env:QAC_ASSESS_ARGS = $AssessArgs }
$script:Launcher = Start-Process -FilePath $Exe -ArgumentList '-UpdateDryRun' -PassThru
$t0 = Get-Date
while (-not $script:AppPid -and ((Get-Date) - $t0).TotalSeconds -lt 40) {
    Start-Sleep -Milliseconds 400
    $kid = Get-CimInstance Win32_Process -Filter ("ParentProcessId=" + $script:Launcher.Id) | Where-Object { $_.Name -eq 'powershell.exe' } | Select-Object -First 1
    if ($kid) { $script:AppPid = [int]$kid.ProcessId }
}
if (-not $script:AppPid) { Fail 'the program did not start the app' }
Wait-For { Find-Id 'NavHome' } 'the window' 40 | Out-Null
Note "window is open (app process $script:AppPid)"
Wait-For { Find-Name 'Check and update this computer' 'Text' } 'the Home page' 15 | Out-Null
Save-Shot 'home'
if (Find-Id 'Btn-report') { Fail 'Home offers a last report before any check' }

# ---------------------------------------------------------------- 1. Start: the check comes first
Press (Find-Id 'Btn-start') 'Start'
Check-Run 'Checking your computer'
if (-not (Find-Name 'Step 1 of 2*' 'Text')) { Note '(the check finished before its words could be read)' }

# ---------------------------------------------------------------- 2. the report, then on to the updates (dry run)
Press (Wait-For { $b = Find-Id 'Btn-next'; if ($b -and -not $b.Current.IsOffscreen) { $b } } 'the report, with Continue to updates' 120) 'Continue to updates'
Wait-For { $b = Find-Id 'BtnMain'; $b -and $b.Current.Name -eq 'Start' -and -not $b.Current.IsOffscreen } 'the Updates choose page' 120 | Out-Null
if (@(Get-ChildItem -LiteralPath (Join-Path $Data 'checks') -Directory).Count -ne 1) { Fail 'one check should be saved before the updates open' }
Save-Shot 'updates-choose'
$row = Find-Name 'Update *' 'RadioButton'
if ($row) { Press $row $row.Current.Name } else { Note 'no program to pick (nothing to update on this computer)' }
Press (Find-Id 'BtnMain') 'Start'
$ask = { $b = Find-Id 'DlgYes'; if ($b -and -not $b.Current.IsOffscreen) { $b } }
$yes = Wait-For $ask 'a question after Start' 60
# Without the internet the app says so first. It offers Check again, and from the second time also Go on anyway.
for ($n = 0; $n -lt 3 -and $yes.Current.Name -eq 'Check again'; $n++) {
    if (-not (Find-Name '*not connected to the internet*')) { Fail 'Check again without a word about the internet' }
    Save-Shot 'updates-offline'
    $go = Find-Id 'DlgGoOn'
    if ($go -and -not $go.Current.IsOffscreen) { Press $go 'Go on anyway' } else { Press $yes 'Check again' }
    Start-Sleep -Seconds 1
    $yes = Wait-For $ask 'the next question' 120
}
if ($yes.Current.Name -ne 'Start') { Fail "the question should be Ready to start?, its button says $($yes.Current.Name)" }
Save-Shot 'updates-confirm'
Press (Find-Id 'DlgYes') 'Start (confirm)'
Wait-For { $b = Find-Id 'WorkScreen'; $b -and -not $b.Current.IsOffscreen } 'the working page' 30 | Out-Null
Save-Shot 'updates-working'
Wait-For { $b = Find-Id 'BtnMain'; $b -and $b.Current.Name -eq 'Continue' -and -not $b.Current.IsOffscreen } 'the Done page' 240 | Out-Null
Save-Shot 'updates-done'
if (-not $installed -and -not (Find-Name '*Dry run: nothing was changed*')) { Fail 'the Done page does not say it was a dry run' }
Press (Find-Id 'BtnMain') 'Continue'

# ---------------------------------------------------------------- 3. checks again, what changed
Check-Run 'Checking your computer again'
Wait-For { Find-Name '* since your check on *' 'Text' } '"What changed" on the report' 30 | Out-Null
$texts = Page-Texts
Save-Shot 'overview-changed'
if (-not ($texts | Where-Object { $_ -match '^Your computer ' })) { Fail 'the report has no headline' }
if (-not ($texts | Where-Object { $_ -eq 'What needs your attention' -or $_ -eq 'Full report' })) { Fail 'the report has no sections' }
if ($texts | Where-Object { $_ -match "Pat.s" }) { Fail "the report shows the sample (made-up) data" }
if (-not ($texts | Where-Object { $_ -match '^Last checked' })) { Fail 'the report does not say when it was checked' }
$gradeText = (Find-Name 'Grade *' 'Text').Current.Name
if (-not $gradeText) { Fail 'the report shows no grade under the score' }
Note "grade: $gradeText"
if (-not (Find-Id 'Btn-saveReport')) { Fail 'the report has no Save report button' }
if (@(Get-ChildItem -LiteralPath (Join-Path $Data 'checks') -Directory).Count -ne 2) { Fail 'two checks should be saved now' }
# Home again: the last report can be opened from it now.
Press (Find-Id 'NavHome') 'Home'
Wait-For { Find-Id 'Btn-report' } 'See the last report on Home' 15 | Out-Null
Save-Shot 'home-after'

# ---------------------------------------------------------------- 4. history, settings
Press (Find-Id 'NavHistory') 'History'
Wait-For { Find-Name 'Every check and update on this computer*' 'Text' } 'the History page' 15 | Out-Null
$w = Get-Win
$entries = @($w.FindAll($TS::Descendants, [Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.AutomationId -like 'History-*' })
Save-Shot 'history'
$want = 2 + [int]$installed   # (a dry run is not kept)
if ($entries.Count -ne $want) { Fail "History should list $want entries, it lists $($entries.Count)" }
Press $entries[0] 'the newest check'
Wait-For { Find-Id 'Btn-history' } 'the check opened' 15 | Out-Null
if (-not (Find-Name 'Your computer *' 'Text')) { Fail 'the opened check has no report' }
Save-Shot 'history-entry'
Press (Find-Id 'Btn-history') 'Back to History'
Wait-For { Find-Name 'Every check and update on this computer*' 'Text' } 'back in History' 15 | Out-Null

Press (Find-Id 'NavSettings') 'Settings'
Wait-For { Find-Id 'DayBox' } 'the Settings page' 15 | Out-Null
$day = Find-Id 'DayBox'
$before = (Get-Content -LiteralPath (Join-Path $Data 'settings.json') -Raw -ErrorAction SilentlyContinue)
$pick = $(if ("$before" -match '"reminderDay":\s*15\b') { '16' } else { '15' })   # (the day that is saved already changes nothing)
$ec = $day.GetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern)
$ec.Expand()
Start-Sleep -Milliseconds 600
$item = $null
foreach ($e in $day.FindAll($TS::Descendants, [Windows.Automation.Condition]::TrueCondition)) { if ($e.Current.Name -eq $pick) { $item = $e; break } }
if (-not $item) {
    $c = New-Object Windows.Automation.PropertyCondition($AE::ProcessIdProperty, $script:AppPid)
    foreach ($e in $AE::RootElement.FindAll($TS::Descendants, $c)) { if ($e.Current.Name -eq $pick -and $e.Current.ControlType.ProgrammaticName -eq 'ControlType.ListItem') { $item = $e; break } }
}
if (-not $item) { Fail "day $pick is not in the list" }
$item.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
Note "chose day $pick"
Wait-For { $n = Find-Id 'ReminderNote'; $n -and $n.Current.Name -like 'Saved*' } 'the reminder note' 30 | Out-Null
Save-Shot 'settings'
$after = Get-Content -LiteralPath (Join-Path $Data 'settings.json') -Raw
if ($after -notmatch ('"reminderDay":\s*' + $pick + '\b')) { Fail "settings.json did not change (was: $before; now: $after)" }
Note "settings.json: $($after.Trim())"
# A person closes the list before the window (the first click on X only closes the list).
try { $ec.Collapse() } catch {}
Start-Sleep -Milliseconds 800

# ---------------------------------------------------------------- 5. close
$cb = Find-Name 'Close' 'Button'
if ($cb) { Press $cb 'Close (title bar)' } else { Close-Win; Note 'closed the window' }
foreach ($try in 1, 2) {
    $t0 = Get-Date
    while (((Get-Date) - $t0).TotalSeconds -lt 12 -and (Get-Process -Id $script:AppPid -ErrorAction SilentlyContinue)) { Start-Sleep -Milliseconds 300 }
    if (-not (Get-Process -Id $script:AppPid -ErrorAction SilentlyContinue)) { break }
    if ($try -eq 1) { Note 'the window did not close; pressing Close again'; Close-Win }
}
if (Get-Process -Id $script:AppPid -ErrorAction SilentlyContinue) { Fail 'the app did not close' }
$script:Launcher.WaitForExit(15000) | Out-Null
if (-not $script:Launcher.HasExited) { Fail 'the program did not exit after the window closed' }
$left = @(Get-Process -Name 'Guard and Guide' -ErrorAction SilentlyContinue | Where-Object { $_.Id -eq $script:Launcher.Id })
if ($left.Count) { Fail 'the program is still running' }
$kids = @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'Assess-Windows\.ps1|QacApp\.ps1|Update-Windows\.ps1' -and $_.CommandLine -match [regex]::Escape((Split-Path -Parent $Exe)) })
if ($kids.Count) { Fail "left-over processes: $($kids.ProcessId -join ', ')" }
if (Get-Win) { Fail 'a window is left' }
Note "closed: program exit code $($script:Launcher.ExitCode), no window or process left"
Write-Host 'PASS'
exit 0
