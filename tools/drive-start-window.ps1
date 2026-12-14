# Computer Check-Up Kit, for development: drives the real start window on Windows with UI
# Automation (as clicks would) and prints what it saw. Flows: before, after, stop (Stop while
# checking), closex (closing the window while checking) and update (opens the update window as a
# dry run, closes it). It opens windows on the screen. Exits 1 on the first failure.
#   powershell -File tools\drive-start-window.ps1 -Kit <kit folder> -Work <empty temp folder> [-Flows before,after]
param([string]$Kit, [string]$Work, [string]$Flows = 'before,after,stop,closex,update')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$AE = [Windows.Automation.AutomationElement]
$Data = Join-Path $Work 'data'
$Backup = Join-Path $Work 'bk'
$script:Seen = New-Object Collections.ArrayList

function Fail([string]$Why) { Write-Host "FAIL: $Why"; Get-Process -Id $script:WinPid -ErrorAction SilentlyContinue | Stop-Process -Force; exit 1 }
function Note([string]$T) { Write-Host ("[{0:HH:mm:ss}] {1}" -f (Get-Date), $T) }

function Start-Win([string]$Extra = '') {
    $a = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $Kit 'collect\Assess-Windows.ps1') + '" -Start -SkipUpdateScan -DataDir "' + $Data + '" -BackupDir "' + $Backup + '" ' + $Extra
    $p = Start-Process powershell.exe -ArgumentList $a -PassThru -WindowStyle Hidden
    $script:WinPid = $p.Id
    $script:WinProc = $p
    $t0 = Get-Date
    while (((Get-Date) - $t0).TotalSeconds -lt 40) {
        $w = $AE::RootElement.FindFirst([Windows.Automation.TreeScope]::Children, (New-Object Windows.Automation.PropertyCondition($AE::ProcessIdProperty, $p.Id)))
        if ($w -and (Find-Id $w 'BtnMain')) { Note ("window ready after {0:N1} s: {1}" -f ((Get-Date) - $t0).TotalSeconds, $w.Current.Name); return $w }
        Start-Sleep -Milliseconds 250
    }
    Fail 'the start window did not open'
}
function Find-Id($Root, [string]$Id) { return $Root.FindFirst([Windows.Automation.TreeScope]::Descendants, (New-Object Windows.Automation.PropertyCondition($AE::AutomationIdProperty, $Id))) }
function Get-Text($Root, [string]$Id) { $e = Find-Id $Root $Id; if ($e -and -not $e.Current.IsOffscreen) { return $e.Current.Name } return $null }
function Click($Root, [string]$Id) {
    $e = Find-Id $Root $Id
    if (-not $e) { Fail "no $Id to click" }
    if (-not $e.Current.IsEnabled) { Fail "$Id is not enabled" }
    $e.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
}
function Set-Val($Root, [string]$Id, [string]$Text) { (Find-Id $Root $Id).GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).SetValue($Text) }
function Pick($Root, [string]$Id) { (Find-Id $Root $Id).GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select() }
function Is-Picked($Root, [string]$Id) { return (Find-Id $Root $Id).GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Current.IsSelected }
function Wait-Text($Root, [string]$Id, [string]$Want, [int]$Sec) {
    $t0 = Get-Date
    $last = ''
    while (((Get-Date) - $t0).TotalSeconds -lt $Sec) {
        $t = Get-Text $Root $Id
        $o = Get-Text $Root 'OverallText'
        $line = "$t | $o"
        if ($line -ne $last -and $o -notmatch 'seconds so far$|minutes? so far$' ) { Note "  $Id = $t   [$o]"; $last = $line }
        if ($t -and $t -match $Want) { return $t }
        if ($script:WinProc.HasExited) { Fail "window closed while waiting for $Id ~ $Want" }
        Start-Sleep -Milliseconds 400
    }
    Fail "timed out waiting for $Id ~ $Want (last: $(Get-Text $Root $Id))"
}
function Close-Win($Root) {
    Click $Root 'BtnClose'
    if (-not $script:WinProc.WaitForExit(15000)) { Fail 'window did not close' }
    Note ("closed, exit code {0}" -f $script:WinProc.ExitCode)
}
function Get-Visits { $c = @(Get-ChildItem -LiteralPath $Data -Directory -ErrorAction SilentlyContinue); if (-not $c) { return @() }; return @(Get-ChildItem -LiteralPath $c[0].FullName -Directory) }
function Get-Children([int]$ParentId) { return @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$ParentId" | Where-Object { $_.Name -ne 'conhost.exe' }) }

try {
foreach ($flow in $Flows.Split(',')) {
    Note "=== $flow"
    switch ($flow) {
        'before' {
            $w = Start-Win
            Note ('status: ' + (Get-Text $w 'StatusText'))
            if (-not (Is-Picked $w 'ChoicePre')) { Fail 'BEFORE is not picked at the start' }
            Set-Val $w 'OwnerBox' 'Pat Test'
            Set-Val $w 'NickBox' "Pat's test PC"
            Note ('button: ' + (Get-Text $w 'BtnMain'))
            Click $w 'BtnMain'
            [void](Wait-Text $w 'WorkTitle' 'saved|could not|stopped' 300)
            if ((Get-Text $w 'WorkTitle') -ne 'BEFORE check-up saved') { Fail ('result: ' + (Get-Text $w 'WorkTitle') + ' / ' + (Get-Text $w 'WorkSub')) }
            Note ('sub: ' + (Get-Text $w 'WorkSub'))
            Note ('next: ' + (Get-Text $w 'NextText'))
            Note ('main: ' + (Get-Text $w 'BtnMain') + ' / second: ' + (Get-Text $w 'BtnSecond'))
            $v = @(Get-Visits)
            if ($v.Count -ne 1) { Fail "expected 1 visit, found $($v.Count)" }
            $j = Get-Content -LiteralPath (Join-Path $v[0].FullName 'before.json') -Raw | ConvertFrom-Json
            if ($j.visit.owner -ne 'Pat Test' -or $j.visit.nickname -ne "Pat's test PC") { Fail ('owner/nickname not saved: ' + ($j.visit | ConvertTo-Json -Compress)) }
            Note 'before.json has the owner and nickname'
            Close-Win $w
        }
        'after' {
            $w = Start-Win
            Note ('status: ' + (Get-Text $w 'StatusText'))
            if (-not (Is-Picked $w 'ChoicePost') -and -not (Is-Picked $w 'ChoiceUpdate')) { Fail 'neither UPDATE nor AFTER is picked once BEFORE is done' }
            if ((Get-Text $w 'OwnerBox') -ne $null) { }
            Pick $w 'ChoicePost'
            Set-Val $w 'NotesBox' "Cleaned the fans`r`nShowed Pat how to spot scam calls"
            Note ('button: ' + (Get-Text $w 'BtnMain'))
            Click $w 'BtnMain'
            [void](Wait-Text $w 'WorkTitle' 'saved|could not|stopped' 300)
            if ((Get-Text $w 'WorkTitle') -ne 'AFTER check-up saved') { Fail ('result: ' + (Get-Text $w 'WorkTitle') + ' / ' + (Get-Text $w 'WorkSub')) }
            $v = @(Get-Visits)
            $j = Get-Content -LiteralPath (Join-Path $v[0].FullName 'after.json') -Raw | ConvertFrom-Json
            if (@($j.visit.notes).Count -ne 2 -or $j.visit.owner -ne 'Pat Test') { Fail ('notes/owner: ' + ($j.visit | ConvertTo-Json -Compress)) }
            Note ('after.json notes: ' + (@($j.visit.notes) -join ' | '))
            Close-Win $w
        }
        'stop' {
            $before = @(Get-Visits).Count
            $w = Start-Win
            Pick $w 'ChoicePre'
            Click $w 'BtnMain'
            Start-Sleep -Seconds 4
            $kids = @(Get-Children $script:WinPid)
            Note ('running under the window: ' + (($kids | ForEach-Object { $_.Name + ' ' + $_.ProcessId }) -join ', '))
            Click $w 'BtnSecond'
            Start-Sleep -Milliseconds 500
            Note ('dialog: ' + (Get-Text $w 'DlgTitle') + ' / ' + (Get-Text $w 'DlgYes') + ' / ' + (Get-Text $w 'DlgNo'))
            Click $w 'DlgYes'
            [void](Wait-Text $w 'Summary' 'stopped' 30)
            Start-Sleep -Seconds 1
            foreach ($k in $kids) { if (Get-Process -Id $k.ProcessId -ErrorAction SilentlyContinue) { Fail ('still running after Stop: ' + $k.Name + ' ' + $k.ProcessId) } }
            if (@(Get-Visits).Count -ne $before) { Fail 'Stop left a new visit folder' }
            Note 'stopped: nothing saved, nothing left running'
            Close-Win $w
        }
        'closex' {
            $w = Start-Win
            Pick $w 'ChoicePre'
            Click $w 'BtnMain'
            Start-Sleep -Seconds 3
            $kids = @(Get-Children $script:WinPid)
            $w.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern).Close()
            Start-Sleep -Milliseconds 600
            Note ('dialog: ' + (Get-Text $w 'DlgTitle') + ' / ' + (Get-Text $w 'DlgYes'))
            if ($script:WinProc.HasExited) { Fail 'closed at once while checking' }
            Click $w 'DlgYes'
            if (-not $script:WinProc.WaitForExit(15000)) { Fail 'did not close after Stop and close' }
            Start-Sleep -Seconds 1
            foreach ($k in $kids) { if (Get-Process -Id $k.ProcessId -ErrorAction SilentlyContinue) { Fail ('still running after closing: ' + $k.Name) } }
            Note ("closed while checking, exit code {0}; nothing left running" -f $script:WinProc.ExitCode)
        }
        'update' {
            $w = Start-Win '-UpdateDryRun'
            Pick $w 'ChoiceUpdate'
            Note ('button: ' + (Get-Text $w 'BtnMain'))
            Click $w 'BtnMain'
            [void](Wait-Text $w 'WorkTitle' 'update window is open|could not|stopped' 300)
            if ((Get-Text $w 'WorkTitle') -ne 'The update window is open') { Fail ('result: ' + (Get-Text $w 'WorkTitle') + ' / ' + (Get-Text $w 'WorkSub')) }
            $kid = @(Get-Children $script:WinPid | Where-Object { $_.Name -eq 'powershell.exe' })[0]
            $uw = $AE::RootElement.FindFirst([Windows.Automation.TreeScope]::Children, (New-Object Windows.Automation.PropertyCondition($AE::ProcessIdProperty, [int]$kid.ProcessId)))
            if (-not $uw) { Fail 'no update window found' }
            $fg = $null
            try { $fg = [Windows.Automation.AutomationElement]::FocusedElement.Current.ProcessId } catch {}
            Note ('update window: ' + $uw.Current.Name + '; focus is in process ' + $fg + ' (update window process ' + $kid.ProcessId + ')')
            $uw.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern).Close()
            [void](Wait-Text $w 'WorkTitle' 'closed|finished|stopped' 60)
            Note ('sub: ' + (Get-Text $w 'WorkSub') + ' / main: ' + (Get-Text $w 'BtnMain'))
            Click $w 'BtnMain'
            Start-Sleep -Milliseconds 500
            if (-not (Find-Id $w 'ChoicePre')) { Fail 'Back to start did not show the choices' }
            Note 'back at the choices'
            Close-Win $w
        }
    }
}
Write-Output 'ALL OK'
} finally { if ($script:WinProc -and -not $script:WinProc.HasExited) { Stop-Process -Id $script:WinProc.Id -Force } }
