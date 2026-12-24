'use strict';
// The small Windows programs in front of the app and its installer: "Guard and Guide.exe"
// (tools/qac-launcher/) and the installer exe (tools/qac-installer/), with the messages they share
// (Dialogs.cs). They are compiled here from their sources, so an old build is never what is tested.
// Windows only. More about them: test/qac-windows.test.js and test/qac-install.test.js.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const V = require('../tools/set-version.js');

const ROOT = path.join(__dirname, '..');
const LAUNCHER = path.join(ROOT, 'tools', 'qac-launcher');
const SETUP = path.join(ROOT, 'tools', 'qac-installer');
const skip = process.platform !== 'win32' && 'Windows only';
const read = (...p) => fs.readFileSync(path.join(...p), 'utf8').replace(/\r\n/g, '\n');
const tmpDir = (name) => fs.mkdtempSync(path.join(os.tmpdir(), name));
const rm = (d) => fs.rmSync(d, { recursive: true, force: true });

let made = null;
// Both programs in a temporary folder (the installer without the files it carries).
function programs() {
  if (made) return made;
  const dir = tmpDir('qac-exe-');
  const net = path.join(process.env.SystemRoot, 'Microsoft.NET');
  const csc = ['Framework64', 'Framework'].map((f) => path.join(net, f, 'v4.0.30319', 'csc.exe')).find((f) => fs.existsSync(f));
  const one = (name, folder, source) => {
    const out = path.join(dir, name);
    const r = spawnSync(csc, ['/nologo', '/target:winexe', '/platform:anycpu', '/optimize+', '/warnaserror+', '/out:' + out, '/win32icon:' + path.join(ROOT, 'apps', 'brand', 'qac.ico'),
      '/win32manifest:' + path.join(folder, 'app.manifest'), '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll', path.join(folder, source), path.join(LAUNCHER, 'Dialogs.cs')], { encoding: 'utf8', windowsHide: true });
    assert.equal(r.status, 0, name + ': ' + r.stdout + r.stderr);
    return out;
  };
  made = { dir, app: one('Guard and Guide.exe', LAUNCHER, 'QacLauncher.cs'), setup: one('Setup.exe', SETUP, 'Installer.cs') };
  return made;
}
test.after(() => { if (made) rm(made.dir); });

// Runs a script that can call the programs' own functions: (Call 'Dialogs' 'Ask' @(...)), and read or set
// their fields. Returns what it wrote.
function inside(exe, script, env) {
  const head = "$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.Windows.Forms, System.Drawing\n" +
    "$exe = [Reflection.Assembly]::LoadFile('" + exe + "'); $ns = [Reflection.BindingFlags]'NonPublic,Static'\n" +
    "function Call([string]$Type, [string]$Name, [object[]]$List) { $plain = New-Object object[] $List.Count; for ($i = 0; $i -lt $plain.Count; $i++) { if ($null -ne $List[$i]) { $plain[$i] = $List[$i].PSObject.BaseObject } }; $exe.GetType($Type).GetMethod($Name, $ns).Invoke($null, $plain) }\n" +
    "function Field([string]$Type, [string]$Name) { $exe.GetType($Type).GetField($Name, $ns) }\n";
  const file = path.join(programs().dir, 'run' + Math.random().toString(36).slice(2) + '.ps1');
  fs.writeFileSync(file, head + script);
  const r = spawnSync('powershell.exe', ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', file], { encoding: 'utf8', timeout: 90000, windowsHide: true, env: Object.assign({}, process.env, env) });
  assert.equal(r.status, 0, r.stdout + r.stderr);
  return r.stdout.trim();
}

test('Dialogs.cs is plain ASCII and is compiled into both programs, with no console', () => {
  assert.ok(!/[^\x00-\x7f]/.test(read(LAUNCHER, 'Dialogs.cs')));
  for (const folder of [LAUNCHER, SETUP]) {
    assert.match(read(folder, 'build.ps1'), /Dialogs\.cs/);
    assert.match(read(folder, 'built.sha256') + read(folder, 'build.ps1'), /tools\/qac-launcher\/Dialogs\.cs/, 'a change in it asks for a new build');
  }
  assert.doesNotMatch(read(LAUNCHER, 'Dialogs.cs'), /Console\./);
});

test('both programs compile without a warning and say who made them (Properties, Details)', { skip, timeout: 120000 }, () => {
  const { app, setup } = programs();
  const out = inside(app, "foreach ($f in '" + app + "', '" + setup + "') { $v = [Diagnostics.FileVersionInfo]::GetVersionInfo($f); $v.FileDescription + '|' + $v.ProductName + '|' + $v.CompanyName + '|' + $v.LegalCopyright }").split(/\r?\n/);
  // the year of the release, as the app's sidebar has it
  const year = V.changelogDate(V.readVersion()).slice(0, 4);
  assert.deepEqual(out, ['Guard & Guide', 'Guard & Guide setup'].map((d) => d + '|Guard & Guide|Craft and Logic Studio|Copyright (c) ' + year + ' Craft and Logic Studio. MIT License.'));
  assert.match(read(ROOT, 'LICENSE'), /MIT License[\s\S]*Copyright \(c\) 2026 Craft and Logic Studio/);
  for (const folder of [LAUNCHER, SETUP]) assert.match(read(folder, 'app.manifest'), /<assemblyIdentity version="1\.0\.0\.0" name="GuardAndGuide/, 'the name inside the program is the one people see');
});

// Windows PowerShell puts Documents\WindowsPowerShell\Modules, where any program of the person can write,
// in front of the module folders when it is given exactly the value Windows has.
test('the PowerShell started with administrator rights takes modules only from Windows and Program Files', { skip, timeout: 120000 }, () => {
  const { app, setup } = programs();
  const given = (exe, args) => inside(exe, "$psi = New-Object Diagnostics.ProcessStartInfo\n" + args + "\n$psi.FileName = [Environment]::SystemDirectory + '\\WindowsPowerShell\\v1.0\\powershell.exe'; $psi.Arguments = '-NoProfile -Command \"[Console]::Out.Write($env:PSModulePath)\"'\n" +
    "$psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true\n$p = [Diagnostics.Process]::Start($psi); $p.StandardOutput.ReadToEnd()");
  const seen = [given(app, "[void](Call 'QacLauncher' 'CleanEnvironment' @($psi.EnvironmentVariables, $false))"), given(setup, "[void](Call 'Installer' 'CleanEnvironment' @($psi))")];
  for (const s of seen) {
    const folders = s.trim().split(';').filter(Boolean);
    assert.ok(folders.length >= 2, s);
    for (const f of folders) assert.match(f, /^[A-Z]:\\(Windows|Program Files)\\/i, 'a folder that only administrators can change: ' + s);
  }
});

// .NET loads the DLL that COR_PROFILER names into every program, before the program's own first line.
test('the PowerShell started with administrator rights gets no .NET or test settings from the person\'s own variables', { skip, timeout: 120000 }, () => {
  const { app, setup } = programs();
  const left = (exe, clean) => inside(exe, "$psi = New-Object Diagnostics.ProcessStartInfo\nforeach ($n in 'COR_ENABLE_PROFILING', 'COR_PROFILER', 'COR_PROFILER_PATH', 'COMPLUS_Version', 'DOTNET_STARTUP_HOOKS', 'QAC_DATA_DIR') { $psi.EnvironmentVariables[$n] = 'x' }\n[void](" + clean + ")\n($psi.EnvironmentVariables.Keys | Where-Object { $_ -match '^(cor|complus|dotnet|qac)_' }) -join ','");
  assert.equal(left(app, "Call 'QacLauncher' 'CleanEnvironment' @($psi.EnvironmentVariables, $false)"), '');
  assert.equal(left(setup, "Call 'Installer' 'CleanEnvironment' @($psi)"), '');
});

test('the scripts are started with RemoteSigned, never with Bypass, and no hidden command cleans up', () => {
  for (const cs of [read(LAUNCHER, 'QacLauncher.cs'), read(SETUP, 'Installer.cs')]) {
    assert.match(cs, /-ExecutionPolicy RemoteSigned -File /);
    assert.doesNotMatch(cs, /ExecutionPolicy Bypass|\bping\b|\brd \/s/);
  }
});

test('the messages\' buttons hold their words at every screen scale, also at 250% and 300%', { skip, timeout: 120000 }, () => {
  const out = inside(programs().app, `foreach ($s in 1, 1.5, 2.5, 3) {
  (Field 'Dialogs' 'scale').SetValue($null, [single]$s)
  $f = Call 'Dialogs' 'MakeDialog' @('Permission needed', 'Some words', 'Keep waiting', 'Close', $false)
  foreach ($c in $f.Controls) { if ($c -is [Windows.Forms.Button]) { $t = [Windows.Forms.TextRenderer]::MeasureText($c.Text, $c.Font); '{0};{1};{2};{3};{4};{5}' -f $s, $c.Text, $t.Width, $t.Height, $c.Width, $c.Height } }
  $f.Dispose()
}`).split(/\r?\n/).map((l) => l.split(';'));
  assert.equal(out.length, 8);
  for (const [s, text, w, h, bw, bh] of out) assert.ok(+w + 8 <= +bw && +h + 8 <= +bh, text + ' at ' + s * 100 + '%: ' + [w, h, bw, bh]);
  const [small, large] = ['1', '3'].map((s) => +out.find((l) => l[0] === s)[3]);
  assert.ok(large > small * 2.5, 'the words grow with the screen too');
});

test('a message and the "Starting" window open above the other windows, and do not stay there', { skip, timeout: 120000 }, () => {
  const out = inside(programs().app, `foreach ($f in (Call 'Dialogs' 'MakeDialog' @('Heading', 'Words', 'OK', $null, $false)), (Call 'Dialogs' 'MakeStarting' @('Guard & Guide'))) {
  $before = $f.TopMost
  [Windows.Forms.Form].GetMethod('OnShown', [Reflection.BindingFlags]'NonPublic,Instance').Invoke($f, @([EventArgs]::Empty))
  "$before " + $f.TopMost
  $f.Dispose()
}`).split(/\r?\n/);
  assert.deepEqual(out, ['True False', 'True False']);
});

test('permission: it says what to look for, only a No asks again, once, and nobody is asked twice at the same time', { skip, timeout: 120000 }, () => {
  const text = inside(programs().app, "Call 'Dialogs' 'PermissionText' @('Why.')").replace(/\r/g, '');
  assert.equal(text, 'Why.\n\nWhen Windows asks, check that it says Guard & Guide, then choose Yes. If it shows another name, choose No. Nothing is changed until you press a button.');
  const cs = read(LAUNCHER, 'Dialogs.cs');
  assert.match(cs, /up\.Verb = "runas"/);
  assert.match(cs, /if \(ex\.NativeErrorCode != 1223\)[^\n]*\n\s*\{\n\s*Say\(failed, /, 'another error is not taken for a No');
  assert.match(cs, /if \(refused \|\| !Ask\("Permission needed", [^\n]*"Try again", "Close", false\)\) \{ return 2; \}/, 'after a second No it ends without a word');
  // While one copy asks (it holds this mutex), another one ends at once and starts nothing.
  const name = 'Local\\QacTest' + process.pid;
  const r = inside(programs().app, "$first = $false; $m = New-Object Threading.Mutex($true, '" + name + "', [ref]$first)\n" +
    "$t = [Diagnostics.Stopwatch]::StartNew(); $code = Call 'Dialogs' 'StartAsAdmin' @('C:\\not there\\x.exe', '', '" + name + "', $null, 'Why.', 'Failed.'); \"$first $code \" + ($t.ElapsedMilliseconds -lt 4000)");
  assert.equal(r, 'True 0 True');
});

test('the reminder says when the last check was, by the calendar, and how to turn it off', { skip, timeout: 120000 }, () => {
  const out = inside(programs().app, "foreach ($d in 1, 2, 31, [int]::MaxValue) { (Call 'QacLauncher' 'ReminderText' @($d)).Replace([string][char]10, '|') }").split(/\r?\n/);
  const words = ['Your last check was yesterday.', 'Your last check was 2 days ago.', 'Your last check was 31 days ago.', 'Your computer has not been checked yet.'];
  assert.deepEqual(out, words.map((w) => 'It takes a few minutes. Checking does not change your programs, files or settings.||' + w + '||To change or turn off this reminder, open Settings in the app.'));
});

// Days ago by the calendar, as the app counts them (a day is not always 24 hours: the clocks change).
const ago = (days) => { const d = new Date(); d.setDate(d.getDate() - days); return d; };
const stamp = (daysAgo) => { const d = ago(daysAgo); const p = (n) => String(n).padStart(2, '0'); return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + ' ' + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds()); };
const check = (data, name, daysAgo = 0) => {
  const f = path.join(data, 'checks', name, 'scan.json'), t = ago(daysAgo);
  fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, '{}'); fs.utimesSync(f, t, t);
};

test('a check named for the future or in another calendar counts by its file, never when that is in the future too; yesterday counts by the calendar', { skip, timeout: 120000 }, () => {
  const data = tmpDir('qac-due-');
  try {
    const due = () => inside(programs().app, "Call 'QacLauncher' 'DaysWhenDue' @('" + data + "')");
    check(data, stamp(90));
    assert.equal(due(), '90');
    check(data, stamp(-365), -365);                 // saved while the clock was a year ahead
    check(data, '2569-09-23 101500', 100);          // a Thai calendar
    assert.equal(due(), '90', 'the newest check');
    check(data, '1405-09-30 101500', 40);           // a Persian one
    assert.equal(due(), '40', 'by its file');
    check(data, '2569-12-21 101500', 2);
    assert.equal(due(), '-1', 'checked 2 days ago: nothing yet');
    rm(path.join(data, 'checks', '2569-12-21 101500'));
    check(data, stamp(24));
    assert.equal(due(), '-1', 'checked 24 days ago: nothing yet');
    fs.writeFileSync(path.join(data, 'settings.json'), '{"reminder":true,"reminderEvery":"day"}');
    rm(path.join(data, 'checks'));
    check(data, stamp(1).slice(0, 10) + ' 235959');
    assert.equal(due(), '1', 'yesterday, even when it is less than 24 hours ago');
    rm(path.join(data, 'checks'));
    check(data, stamp(1), 2);
    assert.equal(due(), '2', 'a name later than its file (the clock was set back since): by its file');
  } finally { rm(data); }
});

test('the reminder waits while the app is open, and does not come when a check was made meanwhile', { skip, timeout: 120000 }, () => {
  const data = tmpDir('qac-wait-');
  try {
    check(data, stamp(31));
    const folder = path.join(data, 'checks', stamp(0));
    const out = inside(programs().app, `(Field 'QacLauncher' 'minute').SetValue($null, 100)
$first = $false; $open = New-Object Threading.Mutex($true, 'Local\\QAC.ComputerUpdater.Window', [ref]$first)
$other = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile -Command "Start-Sleep 1; [void](mkdir ''${folder}''); Set-Content -LiteralPath ''${path.join(folder, 'scan.json')}'' -Value 1"'
$code = Call 'QacLauncher' 'Reminder' @('C:\\not there\\x.exe', 'C:\\not there', [string[]]@('--reminder'))
"$code " + (Test-Path -LiteralPath '${path.join(folder, 'scan.json')}')`, { QAC_DATA_DIR: data });
    assert.equal(out, '0 True', 'it ended by itself, after the check was there');
  } finally { rm(data); }
});

test('a notice that stays open says how long ago the last check was as the days go by, and closes itself once the computer was checked', { skip, timeout: 120000 }, () => {
  const data = tmpDir('qac-open-');
  try {
    check(data, stamp(31));
    const now = path.join(data, 'checks', stamp(0));
    const out = inside(programs().app, `(Field 'QacLauncher' 'minute').SetValue($null, 100)
$script:said = @(); $began = Get-Date
$t = New-Object Windows.Forms.Timer; $t.Interval = 50
$t.Add_Tick({ foreach ($f in @([Windows.Forms.Application]::OpenForms)) {
  $words = ($f.Controls | Where-Object { $_ -is [Windows.Forms.Label] } | Select-Object -Last 1).Text.Split([char]10)[2]
  if ($script:said -notcontains $words) {
    $script:said += $words
    if ($script:said.Count -eq 1) { Get-ChildItem -LiteralPath '${path.join(data, 'checks')}' | Rename-Item -NewName '${stamp(40)}' }
    else { [void](mkdir '${now}'); Set-Content -LiteralPath '${path.join(now, 'scan.json')}' -Value 1 }
  }
  if (((Get-Date) - $began).TotalSeconds -gt 20) { $script:said += 'still open'; $f.Close() } } })
$t.Start()
$code = Call 'QacLauncher' 'Reminder' @('C:\\not there\\x.exe', 'C:\\not there', [string[]]@('--reminder'))
"$code " + ($script:said -join ' ')`, { QAC_DATA_DIR: data });
    assert.equal(out, '0 Your last check was 31 days ago. Your last check was 40 days ago.');
  } finally { rm(data); }
});

test('"Starting" never stays for ever: when no window comes it asks, and Close stops the program', { skip, timeout: 120000 }, () => {
  const out = inside(programs().app, `(Field 'Dialogs' 'patience').SetValue($null, 5)
$script:said = @(); $script:press = 'Close'
$t = New-Object Windows.Forms.Timer; $t.Interval = 200
$t.Add_Tick({ foreach ($f in @([Windows.Forms.Application]::OpenForms)) { if ($f.CancelButton) {
  $script:said += ($f.Controls | Where-Object { $_ -is [Windows.Forms.Label] } | Select-Object -First 1).Text
  if ($script:press -eq 'Close') { $f.CancelButton.PerformClick() } else { $f.AcceptButton.PerformClick() } } } })
$t.Start()
# as the programs start it: no console window
function Start-Quiet([string]$Command) { $i = New-Object Diagnostics.ProcessStartInfo('powershell.exe', ('-NoProfile -STA -Command "' + $Command + '"')); $i.UseShellExecute = $false; $i.CreateNoWindow = $true; [Diagnostics.Process]::Start($i) }
$stuck = Start-Quiet 'Start-Sleep 60'
$go = Call 'Dialogs' 'ShowStarting' @((Call 'Dialogs' 'MakeStarting' @('Guard & Guide')), $stuck, 'Guard & Guide')
"$go " + $stuck.HasExited + ' ' + ($script:said | Select-Object -Unique)
$script:press = 'Keep waiting'
$late = Start-Quiet 'Add-Type -AssemblyName System.Windows.Forms; Start-Sleep 3; $f = New-Object Windows.Forms.Form; $f.Text = ''late''; [void]$f.ShowDialog()'
try { $go = Call 'Dialogs' 'ShowStarting' @((Call 'Dialogs' 'MakeStarting' @('Guard & Guide')), $late, 'Guard & Guide'); $late.Refresh(); "$go " + $late.HasExited + ' ' + $late.MainWindowTitle }
finally { if (-not $late.HasExited) { $late.Kill() } }`).split(/\r?\n/);
  assert.equal(out[0], 'False True Guard & Guide is taking longer than usual to open.');
  assert.equal(out[1], 'True False late', 'after "Keep waiting" the window that came late is left alone');
});

test('a second copy brings back the app\'s window, also when it was minimized', { skip, timeout: 120000 }, () => {
  const name = 'Local\\QacTestShow' + process.pid;
  const out = inside(programs().app, `$f = New-Object Windows.Forms.Form; $f.Text = 'qac-test'; $f.Show(); $f.WindowState = 'Minimized'
[Windows.Forms.Application]::DoEvents()
Call 'Dialogs' 'ShowWhenAsked' @('${name}', $PID)
$before = $f.WindowState
Call 'Dialogs' 'AskToShow' @('${name}', 'no such window')
for ($i = 0; $i -lt 50 -and $f.WindowState -eq 'Minimized'; $i++) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
"$before " + $f.WindowState`);
  assert.equal(out, 'Minimized Normal');
  // The app's program does so for its window, and a second start, elevated or not, asks for it.
  const cs = read(LAUNCHER, 'QacLauncher.cs');
  assert.match(cs, /if \(!test\) \{ Dialogs\.ShowWhenAsked\(ShowEvent, p\.Id\); \}/);
  assert.equal((cs.match(/Dialogs\.AskToShow\(ShowEvent, Dialogs\.Title\); return 0;/g) || []).length, 2);
});
