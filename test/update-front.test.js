'use strict';
// While the Windows app updates or removes programs, the windows that installers and uninstallers open
// come to the front instead of opening behind the app: QacCore.Front (compiled by
// collect/UpdateCore.ps1) and its use in collect/UpdateWindow.ps1. What to bring forward is decided from
// made-up processes and windows, and the update screens stay unshown. Only one test opens windows, of a
// made-up installer: far off every screen, without a taskbar button, and they never take the keyboard.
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

// A process: id, who started it, when (in seconds after the run began), name, its file. These always run: the
// app is 100, Explorer 80, the Task Scheduler 90, and a letter that the person writes is in 110.
const USUAL = [[4, 0, -900, 'System'], [70, 4, -890, 'services.exe'], [80, 60, -800, 'explorer.exe'], [90, 70, -880, 'svchost.exe'], [100, 99, -50, 'powershell.exe'], [110, 80, -40, 'letters.exe']];
// The windows of one look, the highest first: the app's is 1, the letter's is 5; w(handle, process).
const w = (Handle, Process, more) => Object.assign({ Handle, Process, Visible: true, Left: 200, Top: 200, Right: 700, Bottom: 500 }, more);
const APP = w(1, 100, { Left: 0, Top: 0, Right: 1000, Bottom: 700 });
const LETTER = w(5, 110);
// One look: the window in front, the windows, the processes besides the usual ones; also whether the step
// updates a program, what a scheduled task was asked to start, and the folders of the programs updated.
const look = (front, windows, processes, more) => Object.assign({ front, windows, processes, step: 1 }, more);
const LOCAL = 'C:\\Users\\pat\\AppData\\Local\\', TEMP = LOCAL + 'Temp\\', UPDATE = { updating: true };
const OWN = { homes: 'e:\\other\\|d:\\chat\\|' };
const setup = [300, 100, 1, 'setup.exe'];
const winget = [200, 100, 1, 'winget.exe', LOCAL + 'Microsoft\\WindowsApps\\winget.exe'];
const chat = (id, by) => [id, by, 5, 'chat.exe', LOCAL + 'Chat\\app-2.0\\chat.exe'];
const opened = look(1, [APP, w(11, 300)], [setup]);          // behind the app, which is in front
const answered = look(11, [w(11, 300), APP], [setup]);       // the person uses it

// Each case: its looks, and for each one how many windows the installer of this step has open and what
// is done with which window ("focus": to the front, with the keyboard; "show": without it; "lift":
// above the app again).
const CASES = {
  'winget, its installer, and the copy that this one starts in Temp': [
    [look(1, [APP], [winget], UPDATE), 0, {}],
    [look(1, [APP, w(11, 201)], [winget, [201, 200, 2, 'ExampleApp.exe', TEMP + 'WinGet\\ExampleApp.exe']], UPDATE), 1, { 11: 'focus' }],
    [look(1, [APP, w(12, 202)], [winget, [202, 201, 3, 'ExampleApp.tmp', TEMP + 'is-1\\ExampleApp.tmp']], UPDATE), 1, { 12: 'focus' }],
    [look(12, [w(12, 202), APP], [winget, [202, 201, 3, 'ExampleApp.tmp', TEMP + 'is-1\\ExampleApp.tmp']], UPDATE), 1, {}],
    [look(1, [APP, w(13, 203)], [winget, [203, 202, 4, 'wizard.exe', TEMP + 'is-2\\wizard.exe']], UPDATE), 1, { 13: 'focus' }]],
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
    [look(1, [APP, w(11, 321)], [[320, 90, 1, 'wscript.exe'], [322, 320, 1, 'winget.exe', LOCAL + 'Microsoft\\WindowsApps\\winget.exe'], [321, 322, 2, 'ExampleApp.exe', TEMP + 'ExampleApp.exe']], { updating: true, asked: 'wscript' }), 1, { 11: 'focus' }]],
  'what any other scheduled task starts is not of the run': [
    [look(1, [APP, w(11, 323), w(12, 324)], [[323, 90, 1, 'cleaner64.exe'], [324, 90, 1, 'backup setup.exe']], { asked: 'wscript' }), 0, {}]],
  'what the person opens (from Explorer), also an installer of their own, is left alone': [
    [look(1, [APP, w(11, 330), w(12, 331), w(13, 332)], [[330, 80, 1, 'photos.exe'], [331, 330, 2, 'setup.exe'], [332, 80, 1, 'msiexec.exe']]), 0, {}]],
  'an updated program that starts again is left alone, in its step and later, whoever started it': [
    [look(1, [APP, w(12, 341), w(13, 342), w(14, 343)], [setup, chat(341, 300), chat(342, 299), [310, 70, 1, 'msiexec.exe'], chat(343, 310)], UPDATE), 0, {}],
    [look(5, [LETTER, APP, w(15, 341), w(16, 344)], [setup, chat(341, 300), [344, 341, 9, 'update.exe', LOCAL + 'Chat\\update.exe']], { step: 2 }), 0, {}],
    [look(1, [APP, w(17, 345)], [setup, chat(345, 300)], { step: 2 }), 0, {}]],
  'the same in a folder of its own, which the run names; its installer, and one in a folder that only starts the same way, are not it': [
    [look(1, [APP, w(12, 341), w(13, 342)], [setup, [341, 300, 5, 'chat.exe', 'D:\\Chat\\app-2.0\\chat.exe'], [342, 299, 5, 'chat.exe', 'D:\\Chat\\app-2.0\\chat.exe']], Object.assign({ updating: true }, OWN)), 0, {}],
    [look(1, [APP, w(14, 343)], [setup, [343, 299, 9, 'chat.exe', 'd:\\chat\\chat.exe']], Object.assign({ step: 2 }, OWN)), 0, {}],
    [look(1, [APP, w(15, 344)], [setup, [344, 300, 10, 'chat-setup.exe', 'D:\\Chat\\chat-setup.exe']], Object.assign({ updating: true }, OWN)), 1, { 15: 'focus' }],
    [look(1, [APP, w(16, 345)], [setup, [345, 300, 11, 'wizard.exe', 'D:\\Chat Files\\wizard.exe']], Object.assign({ updating: true }, OWN)), 1, { 16: 'focus' }]],
  'but not what an uninstaller starts from the program\'s folder: it may ask something': [
    [look(1, [APP, w(12, 341)], [setup, chat(341, 300)]), 1, { 12: 'focus' }]],
  'one in a folder that is not known is shown once, and does not stay above the app': [
    [opened, 1, { 11: 'focus' }],
    [look(1, [APP, w(12, 341)], [[341, 300, 5, 'chat.exe']], { step: 2 }), 0, { 12: 'focus' }],
    [look(1, [APP, w(12, 341)], [[341, 300, 5, 'chat.exe']], { step: 2 }), 0, {}]],
  'a web app, whose uninstaller is the browser itself, which the app, a scheduled task or winget starts': [
    [look(1, [APP, w(11, 355)], [[355, 100, 1, 'msedge.exe', 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe']]), 1, { 11: 'focus' }],
    [look(1, [APP, w(12, 356)], [[356, 90, 2, 'chrome.exe']], { asked: 'chrome' }), 1, { 12: 'focus' }],
    [look(1, [APP, w(13, 357)], [winget, [357, 200, 3, 'opera.exe', LOCAL + 'Programs\\Opera\\opera.exe']]), 1, { 13: 'focus' }]],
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
  'the PC\'s clock is set back an hour during the run': [
    [look(1, [APP], [winget]), 0, {}],
    [look(1, [APP, w(11, 371)], [winget, [371, 200, -3600, 'setup.exe']]), 1, { 11: 'focus' }]],
  'what ran or was open before the run is not of it (the app\'s own windows neither)': [
    [look(1, [w(2, 100), APP, w(11, 370), w(12, 300, { Old: true })], [[370, 100, -10, 'setup.exe'], setup]), 0, {}],
    [look(1, [w(2, 100), APP, w(11, 370), w(12, 300)], [[370, 100, -10, 'setup.exe'], setup]), 0, {}]],
};

test('which windows come to the front while programs are updated or removed, and how', win, () => {
  const cases = Object.entries(CASES).map(([name, looks]) => ({ name, looks: looks.map(([l]) => Object.assign({}, l, { processes: USUAL.concat(l.processes).map(([Id, Parent, at, Name, File]) => ({ Id, Parent, at, Name, File: File || '' })) })) }));
  const got = run(`. '${CORE}'
$out = foreach ($c in (ConvertFrom-Json ([IO.File]::ReadAllText("$PSScriptRoot\\cases.json")))) {
    $before = $null
    $looks = foreach ($l in $c.looks) {
        $v = New-Object QacCore.FrontView
        $v.App = 100; $v.Scheduler = 90; $v.AppWindow = 1; $v.InFront = $l.front; $v.Step = $l.step; $v.Typing = [bool]$l.typing; $v.Updating = [bool]$l.updating; $v.Asked = " $($l.asked) "; $v.Homes = "$($l.homes)"; $v.Since = 1e17
        $v.InFrontProcess = @($l.windows | Where-Object { $_.Handle -eq $l.front })[0].Process
        $v.Processes = @(foreach ($p in $l.processes) { $x = New-Object QacCore.FrontProcess; $x.Id = $p.Id; $x.Parent = $p.Parent; $x.Name = $p.Name; $x.File = $p.File; $x.Start = 1e17 + 1e7 * $p.at; $x })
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
[QacCore.Native]::StayAwakeFor(0)
[QacCore.Front]::Begin($h)
[QacCore.Front]::Step($false)
# (Its own processor time, the best of three rounds: other tests keep the computer busy.)
$me = [Diagnostics.Process]::GetCurrentProcess()
foreach ($round in 1..3) {
    $me.Refresh(); $cpu = $me.TotalProcessorTime
    foreach ($i in 1..20) { $out.looks += [QacCore.Front]::Look() }
    $me.Refresh(); $out.ms = [Math]::Min($out.ms, ($me.TotalProcessorTime - $cpu).TotalMilliseconds / 20)
}
$last = [QacCore.Front].GetField('last', 'NonPublic,Static').GetValue($null)
$out.me = @($last.Processes | Where-Object { $_.Id -eq $PID -and $_.Start -gt 0 -and $_.File -eq (Get-Process -Id $PID).Path }).Count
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
  assert.equal(got.me, 1, 'it sees what is running, from which file and since when');
  assert.deepEqual(got.scheduler, ['svchost.exe'], 'and which one is the Task Scheduler');
});

// The made-up installer: a window to answer, one of another kind (a notification), one that stays hidden.
// "busy": it does nothing for 4 seconds once its window is open, so it does not answer Windows.
const EXAMPLE = `using System; using System.Drawing; using System.Threading; using System.Windows.Forms;
class Far : Form {
    readonly int style;
    public Far(string text, int extra) { style = extra; Text = text; StartPosition = FormStartPosition.Manual; Location = new Point(-20000, -20000); Size = new Size(400, 300); ShowInTaskbar = false; }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { CreateParams p = base.CreateParams; p.ExStyle |= style; return p; } }
}
static class Example {
    [STAThread] static void Main(string[] a) {
        Far ask = new Far("ask", 0), note = new Far("note", 0x80), hidden = new Far("hidden", 0);
        IntPtr made = hidden.Handle;
        ask.Shown += delegate {
            if (a[0] == "all") { note.Show(); }
            if (a[0] == "busy") { System.Windows.Forms.Timer t = new System.Windows.Forms.Timer(); t.Interval = 50; t.Tick += delegate { t.Stop(); Thread.Sleep(4000); }; t.Start(); }
        };
        System.Windows.Forms.Timer end = new System.Windows.Forms.Timer(); end.Interval = 40000; end.Tick += delegate { Application.Exit(); }; end.Start();
        Application.Run(ask);
    }
}`;
const EYES = `using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class Eyes {
    delegate bool Each(IntPtr h, IntPtr x);
    [DllImport("user32.dll")] static extern bool EnumWindows(Each each, IntPtr x);
    [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h, out int process);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder text, int size);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int what);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, int flags);
    static List<IntPtr> All() { List<IntPtr> all = new List<IntPtr>(); EnumWindows(delegate(IntPtr h, IntPtr x) { all.Add(h); return true; }, IntPtr.Zero); return all; }
    public static IntPtr Find(int process, string title, bool visible) {
        foreach (IntPtr h in All()) {
            int p; StringBuilder s = new StringBuilder(50);
            GetWindowThreadProcessId(h, out p);
            if (p == process && IsWindowVisible(h) == visible && GetWindowText(h, s, 50) > 0 && s.ToString() == title) { return h; }
        }
        return IntPtr.Zero;
    }
    public static bool Above(IntPtr a, IntPtr b) { List<IntPtr> all = All(); return all.IndexOf(a) >= 0 && all.IndexOf(a) < all.IndexOf(b); }
    public static bool Kept(IntPtr h) { return (GetWindowLong(h, -20) & 8) != 0; }        // above the others for good
    public static int InFront() { int p; GetWindowThreadProcessId(GetForegroundWindow(), out p); return p; }
    public static void Raise(IntPtr h, bool keep) { SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x4013); if (!keep) { SetWindowPos(h, new IntPtr(-2), 0, 0, 0, 0, 0x4013); } }
}`;

test('with real windows: an installer\'s window rises above the others without the keyboard and is not kept there; nothing waits for a busy one', win, () => {
  const got = run(`. '${CORE}'
Add-Type -AssemblyName PresentationFramework
Add-Type -TypeDefinition ([IO.File]::ReadAllText("$PSScriptRoot\\eyes.cs"))
$exe = "$PSScriptRoot\\example-setup.exe"
Add-Type -OutputAssembly $exe -OutputType WindowsApplication -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition ([IO.File]::ReadAllText("$PSScriptRoot\\example.cs"))
$h = (New-Object Windows.Interop.WindowInteropHelper((New-Object Windows.Window))).EnsureHandle()   # never shown
$field = [QacCore.Front].GetField('last', 'NonPublic,Static')
$started = New-Object Collections.ArrayList
function Until([scriptblock]$What, [int]$Seconds = 15) { $end = (Get-Date).AddSeconds($Seconds); while (-not (& $What)) { if ((Get-Date) -gt $end) { return $false }; Start-Sleep -Milliseconds 20 }; return $true }
function Open([string]$How) {
    $p = [Diagnostics.Process]::Start($exe, $How); [void]$started.Add($p)
    if (-not (Until { [Eyes]::Find($p.Id, 'ask', $true) -ne [IntPtr]::Zero })) { throw 'the window did not open' }
    return @{ id = $p.Id; h = [Eyes]::Find($p.Id, 'ask', $true) }
}
function Done([IntPtr]$Handle) { return "$(@($field.GetValue($null).Windows | Where-Object { $_.Handle -eq $Handle })[0].Do)" }
$out = @{}
try {
    $other = Open 'one'                  # another program's, open before the run
    [QacCore.Front]::Begin($h); [QacCore.Front]::Step($false)
    $ask = Open 'all'
    $out.note = Until { [Eyes]::Find($ask.id, 'note', $true) -ne [IntPtr]::Zero }
    $note = [Eyes]::Find($ask.id, 'note', $true); $hidden = [Eyes]::Find($ask.id, 'hidden', $false)
    [Eyes]::Raise($other.h, $false)
    $out.behind = Until { [Eyes]::Above($other.h, $ask.h) }
    $out.open = [QacCore.Front]::Look()
    $out.does = @((Done $ask.h), (Done $note), (Done $hidden), (Done $other.h))
    $out.above = Until { [Eyes]::Above($ask.h, $other.h) }
    $out.kept = [Eyes]::Kept($ask.h)
    $out.hidden = $hidden -ne [IntPtr]::Zero -and [Eyes]::Find($ask.id, 'hidden', $true) -eq [IntPtr]::Zero
    $out.keyboard = @($ask.id, $other.id) -contains [Eyes]::InFront()
    $out.again = [QacCore.Front]::Look(); $out.nothing = Done $ask.h
    # One that keeps itself above the others stays so, and one that has just stopped it does not start again.
    $top = Open 'one'; [Eyes]::Raise($top.h, $true); $out.top = Until { [Eyes]::Kept($top.h) }
    [void][QacCore.Front]::Look(); Start-Sleep -Milliseconds 100; $out.topKept = "$(Done $top.h) $([Eyes]::Kept($top.h))"
    # One that is busy: a look does not wait for it.
    $busy = Open 'busy'; Start-Sleep -Milliseconds 300
    $sw = [Diagnostics.Stopwatch]::StartNew(); $out.all = [QacCore.Front]::Look(); $out.ms = $sw.Elapsed.TotalMilliseconds; $out.busy = Done $busy.h
} finally {
    [QacCore.Front]::End()
    foreach ($p in $started) { try { $p.Kill(); [void]$p.WaitForExit(5000) } catch {} }
}
ConvertTo-Json $out -Compress`, { 'eyes.cs': EYES, 'example.cs': EXAMPLE });
  assert.deepEqual([got.note, got.behind, got.hidden, got.top], [true, true, true, true], 'the windows are as they should be before the look');
  assert.equal(got.open, 1, 'one window to answer: not the notification, not the hidden one');
  assert.deepEqual(got.does, ['show', '', '', ''], 'the app is not in front, so the keyboard stays where it is');
  assert.deepEqual([got.above, got.kept, got.keyboard], [true, false, false], 'above the others, not kept there, without the keyboard');
  assert.deepEqual([got.again, got.nothing], [1, ''], 'once');
  assert.equal(got.topKept, 'show True');
  assert.deepEqual([got.all, got.busy], [3, 'show']);
  assert.ok(got.ms < 1500, 'a look took ' + got.ms.toFixed(0) + ' ms while the installer was busy for 4000');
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
    public static void Step(bool updates) { Note(updates ? "update" : "step"); }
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
# The keyboard stays in the app for 3 seconds after a key there, whatever has the focus.
function Press { $e = New-Object Windows.Input.KeyEventArgs([Windows.Input.Keyboard]::PrimaryDevice, [Windows.Interop.HwndSource]::FromHwnd($h), 0, [Windows.Input.Key]::Enter); $e.RoutedEvent = [Windows.Input.Keyboard]::PreviewKeyDownEvent; $app.RaiseEvent($e) }
Watch-Front; $out.keys = @($Front::Typing); Press; Watch-Front; $out.keys += $Front::Typing
$script:UpdFront.pressed = @{ Elapsed = [TimeSpan]::FromSeconds(3) }; Watch-Front; $out.keys += $Front::Typing
$F = $script:UpdFront; Stop-FrontWatch; $script:UpdFront = @{ task = $null; pressed = $null }; Press; $out.keys += $null -eq $script:UpdFront.pressed; $script:UpdFront = $null
$Front::Log.Clear(); $global:QacCoreUpd.DryRun = $true; Start-FrontWatch; Watch-Front; $out.dry = "$($Front::Log -join ',') $($null -eq $script:UpdFront)"
$Front::Log.Clear(); $global:QacCoreUpd.DryRun = $false; $script:UW.win = New-Object Windows.Controls.Grid; Start-FrontWatch; Watch-Front; $out.noWindow = "$($Front::Log -join ',') $($null -eq $script:UpdFront)"
# Whatever fails in it, the run goes on.
$Front::Broken = $true; Start-FrontWatch; $script:UpdFront = @{ task = $null; open = 1 }; Watch-Front; $out.broken = $script:UpdFront.open; Stop-FrontWatch
ConvertTo-Json $out -Depth 4 -Compress`, { 'front.cs': STAND_IN, 'standin.ps1': RUN });
  assert.deepEqual(got.runs.map((r) => r.qac), [false, true], 'the plain look and the app\'s');
  for (const r of got.runs) {
    // (On a busy PC a look can come before the first step.)
    assert.equal(r.log.replace(/(begin \d+),look/, '$1'), 'end,begin ' + got.handle + ',step,look,step,look,update,look,step,look', 'from the start of the run, a step for each task (it knows which one updates a program) and one after the last');
    assert.deepEqual([r.last, r.more], ['end', 0], 'after two minutes it ends');
    assert.deepEqual(r.seen.filter((x) => x.endsWith(WORDS)), ['Remove Example Editor: ' + WORDS, 'Update Sample Player: ' + WORDS]);
    assert.ok(r.seen.some((x) => x.startsWith('Make a restore point: ')), 'not under a step of the app itself');
    assert.ok(r.end.every((x) => x !== WORDS), 'and not once the program is done: ' + r.end.join(' / '));
    assert.deepEqual(r.said.slice(0, 2), [WORDS, WORDS], 'a screen reader says it once for each program');
    assert.match(r.said.slice(2).join('|'), /^(All done|Your updates are done)\. [^|]+$/, 'and then how the run ended');
  }
  assert.deepEqual(got.words, [true, false, false, false, false, false]);
  assert.equal(got.again, 'end,begin ' + got.handle + ',end,begin ' + got.handle);
  assert.deepEqual(got.keys, [false, true, false, true], 'no key yet; a key; 3 seconds later; and nothing listens after the watch');
  assert.equal(got.dry, 'end True');
  assert.equal(got.noWindow, 'end True');
  assert.equal(got.broken, 0);
});

test('the words are the ones in the design, and the keyboard stays with the person who types in the app', () => {
  const src = fs.readFileSync(WINDOW, 'utf8');
  assert.ok(src.includes("$script:WindowOpenWords = '" + WORDS + "'"));
  assert.ok(fs.readFileSync(path.join(ROOT, 'docs', 'DESIGN.md'), 'utf8').includes('"' + WORDS + '"'));
  assert.match(src, /FocusedElement\r?\n\s+\[QacCore\.Front\]::Typing = \$at -is \[Windows\.Controls\.Primitives\.TextBoxBase\] -or \$at -is \[Windows\.Controls\.PasswordBox\] -or\r?\n\s+\(\$F\.pressed -and \$F\.pressed\.Elapsed\.TotalSeconds -lt 3\)\r?\n\s+\$F\.open = \[QacCore\.Front\]::Look\(\)/);
  const core = fs.readFileSync(CORE, 'utf8');
  assert.deepEqual(core.match(/.*SetForegroundWindow\(.*/g).map((x) => x.trim()), ['if (what == "focus") { SetForegroundWindow(w.Handle); }', '[DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);'], 'the keyboard is given in one place only');
  assert.match(core, /try \{ \[QacCore\.Front\]::Asked\(\$Exe\) \} catch \{\}.*\r?\n\s+Start-ScheduledTask /, 'a scheduled task of the run says what it starts');
});
