'use strict';
// While the Windows app updates or removes programs, the windows that installers and uninstallers open
// come to the front instead of opening behind the app: QacCore.Front (compiled by
// collect/UpdateCore.ps1) and its use in collect/UpdateWindow.ps1. Nothing here opens a window: what to
// bring forward is decided from made-up processes and windows, and the update screens stay unshown.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const COLLECT = path.join(ROOT, 'apps', 'core', 'collect');
const CORE = path.join(COLLECT, 'UpdateCore.ps1');
const WINDOW = path.join(COLLECT, 'UpdateWindow.ps1');
const WORDS = 'It has a window open. If it asks you something, answer it there.';
const win = { skip: process.platform !== 'win32' && 'Windows only', timeout: 120000 };

// Runs a script in Windows PowerShell 5.1, with files beside it ($PSScriptRoot). Its last line is JSON.
function run(script, files) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-front-'));
  try {
    for (const [name, text] of Object.entries(files || {})) fs.writeFileSync(path.join(dir, name), text);
    fs.writeFileSync(path.join(dir, 'run.ps1'), "$ErrorActionPreference = 'Stop'\r\n" + script);
    const r = spawnSync('powershell.exe', ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', path.join(dir, 'run.ps1')], { encoding: 'utf8', timeout: 100000, windowsHide: true });
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(r.stderr.trim(), '', r.stderr);
    return JSON.parse(r.stdout.trim().split(/\r?\n/).pop());
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
}

// ---- what belongs to the run, and what is done with its windows ----

// A process: id, who started it, when (in seconds after the run began), name. These always run: the
// app is 100, Explorer 80, the Task Scheduler 90, and a letter that the person writes is in 110.
const USUAL = [[4, 0, -900, 'System'], [70, 4, -890, 'services.exe'], [80, 60, -800, 'explorer.exe'], [90, 70, -880, 'svchost.exe'], [100, 99, -50, 'powershell.exe'], [110, 80, -40, 'letters.exe']];
// The windows of one look, the highest first: the app's is 1, the letter's is 5; w(handle, process).
const w = (Handle, Process, more) => Object.assign({ Handle, Process, Visible: true, Left: 200, Top: 200, Right: 700, Bottom: 500 }, more);
const APP = w(1, 100, { Left: 0, Top: 0, Right: 1000, Bottom: 700 });
const LETTER = w(5, 110);
// One look: the window in front, the windows, the processes besides the usual ones.
const look = (front, windows, processes, more) => Object.assign({ front, windows, processes, step: 1 }, more);
const setup = [300, 100, 1, 'setup.exe'];
const opened = look(1, [APP, w(11, 300)], [setup]);          // behind the app, which is in front
const answered = look(11, [w(11, 300), APP], [setup]);       // the person uses it

// Each case: its looks, and for each one how many windows the installer of this step has open and what
// is done with which window ("focus": to the front, with the keyboard; "show": without it; "lift":
// above the app again).
const CASES = {
  'winget, its installer, and the copy that this one starts in Temp': [
    [look(1, [APP], [[200, 100, 1, 'winget.exe']]), 0, {}],
    [look(1, [APP, w(11, 201)], [[200, 100, 1, 'winget.exe'], [201, 200, 2, 'ExampleApp.exe']]), 1, { 11: 'focus' }],
    [look(1, [APP, w(12, 202)], [[200, 100, 1, 'winget.exe'], [202, 201, 3, 'ExampleApp.tmp']]), 1, { 12: 'focus' }],
    [look(12, [w(12, 202), APP], [[200, 100, 1, 'winget.exe'], [202, 201, 3, 'ExampleApp.tmp']]), 1, {}]],
  'an uninstaller whose starter was gone before it was seen': [
    [look(1, [APP, w(11, 301)], [[301, 299, 1, 'Un_A.exe']]), 1, { 11: 'focus' }],
    [look(1, [APP, w(11, 301)], [[301, 299, 1, 'Un_A.exe']]), 1, { 11: 'lift' }]],
  'a program of unknown origin is shown once, no more, and not said to be the installer\'s': [
    [look(1, [APP, w(11, 302)], [[302, 299, 1, 'helper.exe']]), 0, { 11: 'focus' }],
    [look(1, [APP, w(11, 302)], [[302, 299, 1, 'helper.exe']]), 0, {}]],
  'Windows Installer, which a Windows service starts, and what it starts': [
    [look(1, [APP, w(12, 311), w(11, 310)], [[310, 70, 1, 'msiexec.exe'], [311, 310, 2, 'action.exe']]), 2, { 12: 'focus', 11: 'show' }]],
  'another service\'s program is not of the run': [
    [look(1, [APP, w(11, 312)], [[312, 70, 1, 'printer.exe']]), 0, {}]],
  'a program that runs as another account, through a scheduled task': [
    [look(1, [APP, w(11, 321)], [[320, 90, 1, 'winget.exe'], [321, 320, 2, 'ExampleApp.exe']]), 1, { 11: 'focus' }]],
  'what the person opens (from Explorer), also an installer of their own, is left alone': [
    [look(1, [APP, w(11, 330), w(12, 331), w(13, 332)], [[330, 80, 1, 'photos.exe'], [331, 330, 2, 'setup.exe'], [332, 80, 1, 'msiexec.exe']]), 0, {}]],
  'an updated program that starts again at the end is shown once, and does not stay above the app': [
    [opened, 1, { 11: 'focus' }],
    [look(1, [APP, w(12, 341)], [[341, 300, 5, 'chat.exe']], { step: 2 }), 0, { 12: 'focus' }],
    [look(1, [APP, w(12, 341)], [[341, 300, 5, 'chat.exe']], { step: 2 }), 0, {}]],
  'a browser page that an uninstaller opens, and what else is never brought forward': [
    [look(1, [APP, w(12, 351), w(13, 352), w(14, 353), w(15, 354)], [setup, [351, 300, 2, 'chrome.exe'], [352, 300, 2, 'MSEDGE.EXE'], [353, 300, 2, 'explorer.exe'], [354, 100, 2, 'notepad.exe']]), 0, {}]],
  'notifications, hidden and very small windows are not for the person to answer': [
    [look(1, [w(12, 300, { Tool: true }), w(13, 300, { NoActivate: true }), APP, w(14, 300, { Cloaked: true }), w(15, 300, { Visible: false }), w(16, 300, { Right: 250, Bottom: 220 })], [setup]), 0, {}]],
  'a window that is in front already; later the app covers it: above the app again, three times at most': [
    [answered, 1, {}], [opened, 1, { 11: 'lift' }], [answered, 1, {}], [opened, 1, { 11: 'lift' }], [opened, 1, { 11: 'lift' }], [opened, 1, {}]],
  'not lifted while the person works in another program, when most of it shows, or once its step has ended': [
    [answered, 1, {}],
    [look(5, [LETTER, APP, w(11, 300)], [setup]), 1, {}],
    [look(1, [APP, w(11, 300, { Left: 900, Right: 1400 })], [setup]), 1, {}],
    [look(1, [APP, w(11, 300)], [setup], { step: 2 }), 0, {}]],
  'two windows at once: the higher one gets the keyboard': [
    [look(1, [APP, w(12, 300), w(11, 300)], [setup]), 2, { 12: 'focus', 11: 'show' }]],
  'the person is working in another program: shown, but the keyboard stays there': [
    [look(5, [LETTER, APP, w(11, 300)], [setup]), 1, { 11: 'show' }]],
  'the person is typing in the app: the same': [
    [look(1, [APP, w(11, 300)], [setup], { typing: true }), 1, { 11: 'show' }]],
  'a minimized window is left alone': [
    [look(1, [APP, w(11, 300, { Minimized: true })], [setup]), 1, {}],
    [opened, 1, { 11: 'focus' }],
    [look(1, [APP, w(11, 300, { Minimized: true })], [setup]), 1, {}]],
  'a window that does not answer Windows waits until it does': [
    [look(1, [APP, w(11, 300, { Hung: true })], [setup]), 1, {}],
    [opened, 1, { 11: 'focus' }]],
  'a window that was hidden and shows again is new': [
    [opened, 1, { 11: 'focus' }],
    [look(1, [APP, w(11, 300, { Visible: false })], [setup]), 0, {}],
    [opened, 1, { 11: 'focus' }]],
  'an id that Windows gave out again: the new program is not the old one': [
    [opened, 1, { 11: 'focus' }],
    [look(1, [APP, w(12, 300)], [[300, 80, 9, 'photos.exe']]), 0, {}]],
  'a younger process with the starter\'s id did not start it': [
    [look(1, [APP, w(11, 361)], [[360, 80, 9, 'photos.exe'], [361, 360, 2, 'unins000.exe']]), 1, { 11: 'focus' }]],
  'what ran or was open before the run is not of it (the app\'s own windows neither)': [
    [look(1, [w(2, 100), APP, w(11, 370), w(12, 300, { Old: true })], [[370, 100, -10, 'setup.exe'], setup]), 0, {}],
    [look(1, [w(2, 100), APP, w(11, 370), w(12, 300)], [[370, 100, -10, 'setup.exe'], setup]), 0, {}]],
};

test('which windows come to the front while programs are updated or removed, and how', win, () => {
  const cases = Object.entries(CASES).map(([name, looks]) => ({ name, looks: looks.map(([l]) => Object.assign({}, l, { processes: USUAL.concat(l.processes).map(([Id, Parent, at, Name]) => ({ Id, Parent, at, Name })) })) }));
  const got = run(`. '${CORE}'
$out = foreach ($c in (ConvertFrom-Json ([IO.File]::ReadAllText("$PSScriptRoot\\cases.json")))) {
    $before = $null
    $looks = foreach ($l in $c.looks) {
        $v = New-Object QacCore.FrontView
        $v.App = 100; $v.Scheduler = 90; $v.AppWindow = 1; $v.InFront = $l.front; $v.Step = $l.step; $v.Typing = [bool]$l.typing; $v.Since = 1e17
        $v.InFrontProcess = @($l.windows | Where-Object { $_.Handle -eq $l.front })[0].Process
        $v.Processes = @(foreach ($p in $l.processes) { $x = New-Object QacCore.FrontProcess; $x.Id = $p.Id; $x.Parent = $p.Parent; $x.Name = $p.Name; $x.Start = 1e17 + 1e7 * $p.at; $x })
        $v.Windows = @(foreach ($p in $l.windows) { $x = New-Object QacCore.FrontWindow; foreach ($k in $p.PSObject.Properties) { $x.($k.Name) = $k.Value }; $x })
        $given = ConvertTo-Json $v -Depth 4 -Compress
        $before = [QacCore.Front]::Decide($v, $before)
        $do = @{}; foreach ($x in $before.Windows) { if ($x.Do) { $do["$($x.Handle)"] = $x.Do } }
        @{ open = $before.Open; do = $do; same = ($given -ceq (ConvertTo-Json $v -Depth 4 -Compress)) }
    }
    @{ name = $c.name; looks = @($looks) }
}
ConvertTo-Json @($out) -Depth 5 -Compress`, { 'cases.json': JSON.stringify(cases) });
  assert.equal(got.length, cases.length);
  for (const g of got) {
    assert.deepEqual(g.looks.map((l) => [l.open, l.do]), CASES[g.name].map(([, open, does]) => [open, does]), g.name);
    assert.ok(g.looks.every((l) => l.same), 'it changes nothing it is given: ' + g.name);
  }
});

test('it compiles in Windows PowerShell 5.1, a look with nothing open finds nothing and takes a few milliseconds', win, () => {
  const got = run(`. '${CORE}'
Add-Type -AssemblyName PresentationFramework
$h = (New-Object Windows.Interop.WindowInteropHelper((New-Object Windows.Window))).EnsureHandle()   # never shown
$out = @{ version = $PSVersionTable.PSVersion.Major; cpu = (Test-Sse42); early = [QacCore.Front]::Look(); looks = @(); ms = 1e9 }
[QacCore.Front]::Begin($h)
[QacCore.Front]::Step()
# (The best of three rounds: other tests keep the computer busy.)
foreach ($round in 1..3) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    foreach ($i in 1..20) { $out.looks += [QacCore.Front]::Look() }
    $out.ms = [Math]::Min($out.ms, $sw.Elapsed.TotalMilliseconds / 20)
}
$last = [QacCore.Front].GetField('last', 'NonPublic,Static').GetValue($null)
$out.me = @($last.Processes | Where-Object { $_.Id -eq $PID -and $_.Start -gt 0 }).Count
$out.scheduler = @($last.Processes | Where-Object { $_.Id -eq $last.Scheduler } | ForEach-Object { $_.Name })
[QacCore.Front]::End()
$out.late = [QacCore.Front]::Look()
[QacCore.Front]::Begin([IntPtr]::Zero)
$out.none = [QacCore.Front]::Look()
ConvertTo-Json $out -Compress`);
  assert.equal(got.version, 5);
  assert.equal(typeof got.cpu, 'boolean', 'what was compiled with it still works');
  assert.deepEqual([got.early, got.late, got.none], [0, 0, 0], 'nothing before Begin, after End or without a window');
  assert.ok(got.looks.length === 60 && got.looks.every((n) => n === 0), 'nothing is open: ' + got.looks.join(' '));
  assert.ok(got.ms < 40, 'a look takes ' + got.ms.toFixed(1) + ' ms');
  assert.equal(got.me, 1, 'it sees what is running and since when');
  assert.deepEqual(got.scheduler, ['svchost.exe'], 'and which one is the Task Scheduler');
});

test('if it does not compile, the rest of the update step works as before', win, () => {
  const core = fs.readFileSync(CORE, 'utf8');
  const broken = core.replace('public static class Front {', 'public static class Front { broken');
  assert.notEqual(broken, core);
  const got = run(`. "$PSScriptRoot\\core.ps1"
ConvertTo-Json -Compress @{ front = [bool]('QacCore.Front' -as [type]); cpu = [QacCore.Native]::IsProcessorFeaturePresent(10); known = (Test-Sse42) }`, { 'core.ps1': broken });
  assert.deepEqual(got, { front: false, cpu: got.known, known: got.known });
});

// ---- the update screens ----

// The run itself is stood in for (three steps of 0.7 s, on made-up programs), and so is QacCore.Front,
// which notes what it is asked and says that one window is open.
const STAND_IN = `namespace QacCore {
  public static class Native { public static bool IsProcessorFeaturePresent(uint f) { return true; } public static uint SetThreadExecutionState(uint f) { return 0; } }
  public static class Front {
    public static System.Collections.Generic.List<string> Log = new System.Collections.Generic.List<string>();
    public static int Looks; public static bool Typing, Broken;
    static void Note(string s) { if (Broken) { throw new System.Exception("broken"); } Log.Add(s); }
    public static void Begin(System.IntPtr h) { Note("begin " + h); }
    public static void Step() { Note("step"); }
    public static int Look() { Looks++; if (Log.Count == 0 || Log[Log.Count - 1] != "look") { Note("look"); } return 1; }
    public static void End() { Note("end"); }
  }
}`;
const RUN = `function Initialize-Upd($Settings) {}
function Invoke-Plan($Tasks, $Facts, $Sync) {
    foreach ($t in $Tasks) { $t.state = 'running'; Start-Sleep -Milliseconds 700; $t.state = 'done' }
    $Sync.done = $true
}`;

test('the update screens watch for the whole run and two minutes more, and say which program has a window open; nothing of it in a dry run', win, () => {
  const got = run(`Add-Type -TypeDefinition ([IO.File]::ReadAllText("$PSScriptRoot\\front.cs"))
. '${CORE}'
Initialize-Upd @{ ScriptDir = '${COLLECT}'; AppRoot = $PSScriptRoot; DataDir = $PSScriptRoot; DryRun = $false; Quiet = $true; Windowed = $true; Winget = $null }
. '${WINDOW}'
. '${path.join(ROOT, 'apps', 'windows', 'QacPages.ps1')}'
$script:said = @()
function Invoke-QacSay([string]$Text) { $script:said += $Text }
$Front = [QacCore.Front]
$app = New-Object Windows.Window   # never shown
$h = (New-Object Windows.Interop.WindowInteropHelper($app)).EnsureHandle()
$app.Content = New-Object Windows.Controls.ContentControl
function Pump([scriptblock]$Until) {
    $end = (Get-Date).AddSeconds(20)
    while (-not (& $Until)) {
        if ((Get-Date) -gt $end) { throw "waited too long: $Until" }
        $f = New-Object Windows.Threading.DispatcherFrame
        [void]$app.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::ApplicationIdle, [Action]{ $f.Continue = $false }.GetNewClosure())
        [Windows.Threading.Dispatcher]::PushFrame($f)
        Start-Sleep -Milliseconds 30
    }
}
$out = @{ handle = "$h"; runs = @() }
foreach ($look in '', 'qac') {
    Set-QacTheme $look
    $S = Show-UpdateWindow @() @{ osName = 'Windows 11' } @{} "Pat's laptop" $true "$PSScriptRoot\\standin.ps1" @{ host = $app.Content }
    $S.plan = @{ restorePoint = $true; programs = @(@{ name = 'Example Editor'; action = 'remove' }, @{ name = 'Sample Player'; id = 'Sample.Player'; action = 'update'; version = '1.0'; available = '2.0' }) }
    $Front::Log.Clear(); $script:said = @()
    $seen = New-Object Collections.ArrayList
    Start-Work
    Pump {
        foreach ($r in $S.taskRows) { if ($r.shown -eq 'running') { $x = "$($r.task.title): " + $(if ($r.detail.Visibility -eq 'Visible') { $r.detail.Text }); if (-not $seen.Contains($x)) { [void]$seen.Add($x) } } }
        $S.finished
    }
    $end = @($S.taskRows | ForEach-Object { $_.detail.Text })
    # Afterwards, for two minutes.
    $n = $Front::Looks
    Pump { $Front::Looks -gt $n + 1 }
    $log = $Front::Log -join ','
    $script:UpdFront.timer.Tag = @{ Elapsed = [TimeSpan]::FromMinutes(2) }
    Pump { $null -eq $script:UpdFront }
    $n = $Front::Looks; $pause = (Get-Date).AddSeconds(0.7); Pump { (Get-Date) -gt $pause }
    $out.runs += @{ qac = [bool]$S.qac; log = $log; last = $Front::Log[-1]; more = $Front::Looks - $n; seen = @($seen); end = $end; said = @($script:said) }
}
# Its own words stay when an uninstaller is opened on purpose, and the question whether to close a program.
function Ask($More) { $t = @{ kind = 'program'; detail = 'Installing it'; canClose = $false }; foreach ($k in $More.Keys) { $t[$k] = $More[$k] }; $script:UpdFront = @{ task = $t; open = 1 }; [bool](Test-WindowOpen $t) }
$out.words = @((Ask @{}), (Ask @{ detail = 'Its uninstaller is open on screen. Finish it there.' }), (Ask @{ canClose = $true }), (Ask @{ kind = 'windows' }))
$script:UpdFront.open = 0; $out.words += [bool](Test-WindowOpen $script:UpdFront.task)
$script:UpdFront = $null; $out.words += [bool](Test-WindowOpen @{ kind = 'program' })
# A new run ends the watch of the one before; a dry run and a page in no window have none.
$Front::Log.Clear(); Start-FrontWatch; Start-FrontWatch; $out.again = $Front::Log -join ','
$Front::Log.Clear(); $global:QacCoreUpd.DryRun = $true; Start-FrontWatch; Watch-Front; $out.dry = "$($Front::Log -join ',') $($null -eq $script:UpdFront)"
$Front::Log.Clear(); $global:QacCoreUpd.DryRun = $false; $script:UW.win = New-Object Windows.Controls.Grid; Start-FrontWatch; Watch-Front; $out.noWindow = "$($Front::Log -join ',') $($null -eq $script:UpdFront)"
# Whatever fails in it, the run goes on.
$Front::Broken = $true; Start-FrontWatch; $script:UpdFront = @{ task = $null; open = 1 }; Watch-Front; $out.broken = $script:UpdFront.open; Stop-FrontWatch
ConvertTo-Json $out -Depth 4 -Compress`, { 'front.cs': STAND_IN, 'standin.ps1': RUN });
  assert.deepEqual(got.runs.map((r) => r.qac), [false, true], 'the plain look and the app\'s');
  for (const r of got.runs) {
    assert.match(r.log, new RegExp('^end,begin ' + got.handle + '(,step,look){4,}$'), 'from the start of the run, a step for each task and one after the last');
    assert.deepEqual([r.last, r.more], ['end', 0], 'after two minutes it ends');
    assert.deepEqual(r.seen.filter((x) => x.endsWith(WORDS)), ['Remove Example Editor: ' + WORDS, 'Update Sample Player: ' + WORDS]);
    assert.ok(r.seen.some((x) => x.startsWith('Make a restore point: ')), 'not under a step of the app itself');
    assert.ok(r.end.every((x) => x !== WORDS), 'and not once the program is done: ' + r.end.join(' / '));
    assert.deepEqual(r.said, [WORDS, WORDS], 'a screen reader says it once for each program');
  }
  assert.deepEqual(got.words, [true, false, false, false, false, false]);
  assert.equal(got.again, 'end,begin ' + got.handle + ',end,begin ' + got.handle);
  assert.equal(got.dry, 'end True');
  assert.equal(got.noWindow, 'end True');
  assert.equal(got.broken, 0);
});

test('the words are the ones in the design, and the keyboard stays with the person who types in the app', () => {
  const src = fs.readFileSync(WINDOW, 'utf8');
  assert.ok(src.includes("$script:WindowOpenWords = '" + WORDS + "'"));
  assert.ok(fs.readFileSync(path.join(ROOT, 'docs', 'DESIGN.md'), 'utf8').includes('"' + WORDS + '"'));
  assert.match(src, /FocusedElement\r?\n\s+\[QacCore\.Front\]::Typing = \$at -is \[Windows\.Controls\.Primitives\.TextBoxBase\] -or \$at -is \[Windows\.Controls\.PasswordBox\]\r?\n\s+\$F\.open = \[QacCore\.Front\]::Look\(\)/);
});
