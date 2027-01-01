'use strict';
// Guard & Guide, the Windows window (apps/windows/, tools/qac-launcher/): the program that
// opens it, the plain helpers (settings, page messages, links, the data the page is given), the
// lock-down of the web page, the reminder, pictures of each page, and a real check saved by the app.
// Windows-only parts skip on other systems.
// Split into 3 parts under npm test (tools/test-split.js).
const test = require('../tools/test-split.js')(3);
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const WIN = path.join(ROOT, 'apps', 'windows');
const LAUNCHER = path.join(ROOT, 'tools', 'qac-launcher');
const EXE = path.join(WIN, 'bin', 'Guard and Guide.exe');
const onWindows = process.platform === 'win32';
const skip = !onWindows && 'Windows only';
const tmpDir = (name) => fs.mkdtempSync(path.join(os.tmpdir(), name));
const ps = (args, opts) => spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass'].concat(args), Object.assign({ encoding: 'utf8', timeout: 120000 }, opts));

test('the Windows app scripts and launcher source are plain ASCII (Windows PowerShell reads files without a BOM as ANSI)', () => {
  const files = fs.readdirSync(WIN).filter((f) => /\.ps1$/.test(f)).map((f) => path.join(WIN, f))
    .concat([path.join(LAUNCHER, 'QacLauncher.cs'), path.join(LAUNCHER, 'build.ps1'), path.join(LAUNCHER, 'drive-qac-window.ps1')]);
  assert.ok(files.length >= 4);
  for (const f of files) assert.ok(!fs.readFileSync(f).some((x) => x > 127), path.basename(f) + ' has non-ASCII bytes');
});

test('the built program matches its source: after a change, run tools/qac-launcher/build.ps1', () => {
  const lines = fs.readFileSync(path.join(LAUNCHER, 'built.sha256'), 'utf8').trim().split(/\r?\n/);
  const files = lines.map((l) => l.slice(66));
  assert.equal(files[0], 'tools/qac-launcher/QacLauncher.cs');
  assert.equal(files[1], 'tools/qac-launcher/app.manifest');
  assert.equal(files[3], 'apps/windows/bin/Guard and Guide.exe');
  // The app's own icon once the installer work has made it; the launcher's own until then.
  const own = fs.existsSync(path.join(ROOT, 'apps', 'brand', 'qac.ico'));
  assert.equal(files[2], own ? 'apps/brand/qac.ico' : 'tools/launcher/app.ico', 'the icon changed: run tools/qac-launcher/build.ps1');
  for (const l of lines) {
    const file = l.slice(66);
    let b = fs.readFileSync(path.join(ROOT, file));
    if (/\.(cs|manifest)$/.test(file)) b = Buffer.from(b.filter((x) => x !== 13));
    assert.equal(crypto.createHash('sha256').update(b).digest('hex'), l.slice(0, 64), file + ' changed: run tools/qac-launcher/build.ps1');
  }
});

test('the program is a window program (no console ever), as the invoker, with the app name and version', () => {
  const cs = ['QacLauncher.cs', 'Dialogs.cs'].map((f) => fs.readFileSync(path.join(LAUNCHER, f), 'utf8')).join('\n');
  assert.match(cs, /AssemblyTitle\("Guard & Guide"\)/);
  assert.match(cs, /AssemblyProduct\("Guard & Guide"\)/);
  assert.match(cs, /AssemblyCompany\("Craft and Logic Studio"\)/);
  const appVersion = fs.readFileSync(path.join(ROOT, 'VERSION'), 'utf8').trim();
  assert.ok(cs.includes('AssemblyVersion("' + appVersion + '.0")'), 'the version (VERSION), as Windows writes it');
  assert.match(cs, /up\.Verb = "runas"/);
  assert.match(cs, /psi\.UseShellExecute = false;\s*psi\.CreateNoWindow = true;/);
  assert.match(cs, /Try again/);
  assert.doesNotMatch(cs, /Console\./);
  assert.match(fs.readFileSync(path.join(LAUNCHER, 'app.manifest'), 'utf8'), /level="asInvoker"/);
  const b = fs.readFileSync(EXE);
  const pe = b.readUInt32LE(0x3c);
  assert.equal(b.toString('latin1', pe, pe + 2), 'PE');
  assert.equal(b.readUInt16LE(pe + 24 + 68), 2, 'subsystem 2 = Windows GUI, so no console window');
  assert.ok(b.includes(Buffer.from('Guard & Guide', 'utf16le')));
  assert.ok(b.includes(Buffer.from(appVersion + '.0', 'utf16le')), 'the built program carries the version');
});

test('the build script puts the program where the installer looks for it, with no console flag', () => {
  const s = fs.readFileSync(path.join(LAUNCHER, 'build.ps1'), 'utf8');
  assert.match(s, /\/target:winexe/);
  assert.match(s, /apps\\windows\\bin/);
  assert.match(s, /Guard and Guide\.exe/);
});

// ---------------------------------------------------------------- the plain helpers

// Runs a PowerShell snippet after loading the helpers; the snippet writes one JSON value.
const helpers = (body, env) => {
  const script = "$ErrorActionPreference = 'Stop'; [Console]::OutputEncoding = [Text.Encoding]::UTF8; . '" + path.join(WIN, 'QacCommon.ps1') + "'; " + body;
  const r = ps(['-Command', script], { env: Object.assign({}, process.env, env || {}) });
  assert.equal(r.status, 0, r.stderr + r.stdout);
  return JSON.parse(r.stdout.trim().split(/\r?\n/).pop());
};

// Loads the sample checks, the report model and the page helpers (functions only; nothing is drawn).
const PATS = path.join(__dirname, 'fixtures', 'pats-laptop.ps1');
const withPages = (body, env) => helpers(". '" + PATS + "'; . '" + path.join(WIN, 'QacEngine.ps1') + "'; . '" + path.join(WIN, 'QacPages.ps1') + "'; . '" + path.join(WIN, 'QacPasswordPage.ps1') + "'; " + body, env);

test('the report model has the shape the pages read, with one check and with two', { skip, timeout: 120000 }, () => {
  const m = withPages("$c = @(Get-QacSampleChecks); $m = Get-QacReportModel -Checks $c -Updates @(); $one = Get-QacReportModel -Checks @($c[0]) -Updates @(); ConvertTo-Json -Compress -Depth 8 -InputObject @{ m = $m; one = $one }");
  for (const x of [m_(m), m_(m, 'one')]) {
    assert.ok(Number.isInteger(x.score) && x.score >= 0 && x.score <= 100);
    assert.equal(x.version, 1);
    assert.equal(x.platform, 'windows');
    for (const k of ['pass', 'warn', 'fail', 'info', 'unknown']) assert.ok(Number.isInteger(x.counts[k]), 'counts.' + k);
    assert.ok(Array.isArray(x.programs.flagged) && Array.isArray(x.programs.leftAlone));
    assert.match(x.grade, /^[A-F]$/);
    assert.equal(x.condition, ({ A: 'good', B: 'good', C: 'fair', D: 'poor', F: 'poor' })[x.grade], 'the condition follows the grade');
    assert.match(x.lastChecked, /^\d{4}-\d\d-\d\dT/);
    assert.ok(x.computer && x.computer.name);
    assert.ok(Array.isArray(x.attention) && Array.isArray(x.sections) && Array.isArray(x.history));
    for (const a of x.attention) { assert.ok(['fail', 'warn'].includes(a.status)); assert.ok(a.id && a.title && a.action); assert.ok('detail' in a && 'explain' in a); }
    for (const sec of x.sections) { assert.ok(sec.title); for (const it of sec.items) { assert.ok(['pass', 'warn', 'fail', 'info', 'unknown'].includes(it.status), it.title); assert.ok(it.id && 'explain' in it); if (it.status === 'pass' || it.status === 'info') assert.equal(it.action, ''); } }
  }
  assert.ok(m.m.changes && m.m.changes.scoreAfter === m.m.score, 'two checks: what changed');
  assert.equal(m.one.changes, null, 'one check: nothing to compare');
  for (const k of ['from', 'afterUpdate', 'scoreBefore', 'scoreAfter', 'gradeBefore', 'gradeAfter', 'fixed', 'newProblems', 'stillOpen', 'updated']) assert.ok(k in m.m.changes, 'changes.' + k);
  function m_(o, k) { return o[k || 'm']; }
});

test('a line is drawn once: a detail that repeats (or is a shortened copy of) the explanation is left out', { skip, timeout: 120000 }, () => {
  const out = withPages(`$e = 'The programs you use to go on the internet. They need the latest fixes most of all.';
    $a = Get-QacTexts @{ detail = 'The programs you use to go on the'; explain = $e }
    $b = Get-QacTexts @{ detail = $e; explain = $e }
    $c = Get-QacTexts @{ detail = 'Edge 152 (out of date)'; explain = $e }
    $d = Get-QacTexts @{ detail = 'Off'; explain = 'Off by default' }
    ConvertTo-Json -Compress -InputObject @{ a = $a; b = $b; c = $c; d = $d }`);
  assert.deepEqual(out.a, { detail: '', explain: 'The programs you use to go on the internet. They need the latest fixes most of all.' });
  assert.ok(!(out.b.detail && out.b.explain), 'the same text twice is drawn once');
  assert.equal(out.c.detail, 'Edge 152 (out of date)');
  assert.ok(out.c.explain.startsWith('The programs'));
  assert.equal(out.d.detail, 'Off', 'short, different texts are both kept');
  assert.equal(out.d.explain, 'Off by default');
});

test('drive encryption that is off shows as an optional extra step, apart from what needs attention', { skip, timeout: 120000 }, () => {
  const out = withPages(`Add-Type -AssemblyName PresentationFramework; . '${path.join(ROOT, 'apps', 'core', 'collect', 'WindowParts.ps1')}'
    $c = @(Get-QacSampleChecks); foreach ($x in $c) { $x.scan.os.name = 'Windows 10 Pro' }; $m = Get-QacReportModel -Checks $c -Updates @()
    $p = New-Object Windows.Controls.StackPanel
    Add-QacAttention $p $m
    Add-QacOptional $p $m
    $texts = New-Object System.Collections.ArrayList
    function Read-QacTexts($el) {
      if ($el -is [Windows.Controls.TextBlock]) { $t = [string]$el.Text; if (-not $t) { $t = (@($el.Inlines | ForEach-Object { if ($_ -is [Windows.Documents.Run]) { $_.Text } }) -join '') }; [void]$texts.Add($t) }
      foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($el)) { if ($ch -is [Windows.DependencyObject]) { Read-QacTexts $ch } }
    }
    Read-QacTexts $p
    ConvertTo-Json -Compress -InputObject @{ texts = @($texts); att = @($m.attention | ForEach-Object { $_.title }); opt = @($m.optional | ForEach-Object { $_.id }) }`);
  assert.deepEqual(out.opt, ['encryption']);
  // The Overview and a past check's page both show it, after what needs attention.
  const src = fs.readFileSync(path.join(WIN, 'QacPages.ps1'), 'utf8');
  assert.equal((src.match(/Add-QacAttention \$Panel \$Model( \$true)?\r?\n\s+Add-QacOptional \$Panel \$Model/g) || []).length, 2);
  assert.ok(!out.att.some((t) => /encryption/i.test(t)), 'not in what needs attention');
  const i = out.texts.indexOf('Optional extra steps');
  assert.ok(i > out.texts.indexOf('What needs your attention'), 'its own heading, after what needs attention: ' + out.texts.join(' | '));
  assert.ok(out.texts.some((t) => /do not change your score/.test(t)));
  assert.ok(out.texts.some((t) => /^If you want to: Turn on drive encryption/.test(t)));
});

test('the save dialog suggests a file name that Windows takes, never an empty one', { skip }, () => {
  const out = helpers("ConvertTo-Json -Compress -InputObject @{ n = (ConvertTo-QacFileName 'a/b:c*Report' '.txt'); h = (ConvertTo-QacFileName '..' '.txt') }");
  assert.match(out.n, /^[^\\/:*?"<>|]+\.txt$/);
  assert.equal(out.h, 'Computer report.txt');
});

test('settings: kept in settings.json, bad values fall back, the day stays 1 to 28 and the weekday 1 to 7, how often is day, week or month', { skip }, () => {
  const tmp = tmpDir('qac-set-');
  try {
    const out = helpers(`$p = Get-QacPaths '${WIN}'; $a = Read-QacSettings $p; [void](Write-QacSettings $p @{ reminder = $false; reminderDay = 15 }); $b = Read-QacSettings $p;
      [IO.File]::WriteAllText($p.SettingsFile, '{"reminder":"yes","reminderDay":99}'); $c = Read-QacSettings $p;
      [IO.File]::WriteAllText($p.SettingsFile, 'garbage'); $d = Read-QacSettings $p;
      [void](Write-QacSettings $p ([ordered]@{ reminder = $true; reminderEvery = 'week'; reminderDay = 3; reminderWeekday = 7 })); $e = Read-QacSettings $p; $eFile = [IO.File]::ReadAllText($p.SettingsFile);
      [IO.File]::WriteAllText($p.SettingsFile, '{"reminder":true,"reminderEvery":"yearly","reminderWeekday":8}'); $f = Read-QacSettings $p;
      [IO.File]::WriteAllText($p.SettingsFile, '{"reminder":true,"reminderEvery":"day"}'); $g = Read-QacSettings $p;
      ConvertTo-Json -Compress -InputObject @{ a = $a; b = $b; c = $c; d = $d; e = $e; eFile = $eFile; f = $f; g = $g; file = $p.SettingsFile; data = $p.DataDir }`, { QAC_DATA_DIR: tmp });
    assert.deepEqual(out.a, { reminder: true, reminderEvery: 'month', reminderDay: 1, reminderWeekday: 1 });
    assert.deepEqual(out.b, { reminder: false, reminderEvery: 'month', reminderDay: 15, reminderWeekday: 1 });
    assert.deepEqual(out.c, { reminder: true, reminderEvery: 'month', reminderDay: 1, reminderWeekday: 1 });
    assert.deepEqual(out.d, { reminder: true, reminderEvery: 'month', reminderDay: 1, reminderWeekday: 1 });
    assert.deepEqual(out.e, { reminder: true, reminderEvery: 'week', reminderDay: 3, reminderWeekday: 7 });
    assert.equal(out.eFile, '{"reminder":true,"reminderEvery":"week","reminderDay":3,"reminderWeekday":7}', 'the same keys, in the same order, as the Mac app writes');
    assert.deepEqual(out.f, { reminder: true, reminderEvery: 'month', reminderDay: 1, reminderWeekday: 1 }, 'an unknown how-often or weekday falls back');
    assert.deepEqual(out.g, { reminder: true, reminderEvery: 'day', reminderDay: 1, reminderWeekday: 1 });
    assert.equal(out.data, tmp, 'QAC_DATA_DIR moves the data folder (outside Program Files)');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('settings are saved in place, so the file keeps the permissions the installer gave it (the reminder reads it)', { skip }, () => {
  const tmp = tmpDir('qac-setacl-');
  try {
    const out = helpers(`$p = Get-QacPaths '${WIN}'; [IO.File]::WriteAllText($p.SettingsFile, '{}');
      $sid = New-Object Security.Principal.SecurityIdentifier('S-1-5-32-545');
      $acl = Get-Acl -LiteralPath $p.SettingsFile; $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($sid, 'Read', 'Allow'))); Set-Acl -LiteralPath $p.SettingsFile -AclObject $acl;
      [void](Write-QacSettings $p @{ reminder = $false; reminderDay = 9 });
      $kept = @((Get-Acl -LiteralPath $p.SettingsFile).Access | Where-Object { -not $_.IsInherited -and $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -eq 'S-1-5-32-545' }).Count;
      ConvertTo-Json -Compress -InputObject @{ kept = $kept; now = (Read-QacSettings $p); left = @([IO.Directory]::GetFileSystemEntries($p.DataDir) | ForEach-Object { [string][IO.Path]::GetFileName($_) }) }`, { QAC_DATA_DIR: tmp });
    assert.equal(out.kept, 1, 'the explicit Users read rule is still on the file');
    assert.deepEqual(out.now, { reminder: false, reminderEvery: 'month', reminderDay: 9, reminderWeekday: 1 });
    assert.deepEqual(out.left, ['settings.json'], 'no temporary file left behind');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('an installed copy (in Program Files) ignores the test overrides', { skip }, () => {
  const pf = process.env.ProgramFiles;
  const out = helpers(`$p = Get-QacPaths '${path.join(pf, 'Guard and Guide', 'qac', 'windows')}'; ConvertTo-Json -Compress -InputObject @{ data = $p.DataDir; task = $p.TaskPrefix; args = $p.AssessArgs }`,
    { QAC_DATA_DIR: 'C:\\evil', QAC_TASK_PREFIX: 'evil-', QAC_ASSESS_ARGS: '-Evil' });
  assert.match(out.data, /ProgramData\\Guard and Guide$/i);
  assert.equal(out.task, '');
  assert.equal(out.args, '');
});

test('the saved checks are read oldest first, damaged ones and stray folders are left out', { skip }, () => {
  const tmp = tmpDir('qac-load-');
  try {
    const mk = (stamp, obj) => { const d = path.join(tmp, 'checks', stamp); fs.mkdirSync(d, { recursive: true }); fs.writeFileSync(path.join(d, 'scan.json'), typeof obj === 'string' ? obj : JSON.stringify(obj)); };
    mk('2026-12-01 100000', { schema: 'checkup/1', device: { name: "Pat's laptop" } });
    mk('2026-11-01 090000', { schema: 'checkup/1', device: { name: "Pat's old laptop" } });
    mk('2026-12-05 100000', '{"schema":"checkup/1", broken');      // damaged: left out
    fs.mkdirSync(path.join(tmp, 'checks', 'not-a-check'), { recursive: true });
    fs.writeFileSync(path.join(tmp, 'update.json'), JSON.stringify({ version: 1, runs: [{ at: '2026-12-02T10:00:00Z', ok: true }] }));
    const out = helpers("$p = Get-QacPaths '" + WIN + "'; $c = @(Get-QacChecks $p); $u = @(Get-QacUpdateRuns $p); ConvertTo-Json -Compress -Depth 6 -InputObject @{ checks = $c; updates = $u }", { QAC_DATA_DIR: tmp });
    assert.equal(out.checks.length, 2, 'the damaged scan and the stray folder are left out');
    assert.ok(out.checks[0].at < out.checks[1].at, 'oldest first');
    assert.match(out.checks[0].at, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
    assert.equal(out.checks[1].scan.device.name, "Pat's laptop");
    assert.equal(out.updates.length, 1);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

// Up to 2.7.0 a check's folder was named in the computer's own calendar (Thai: 2569 for 2026), and a wrong
// clock names one years ahead: that check stayed the newest, and the report never changed again.
test('saved checks: a folder named in another calendar or ahead of now is dated by its file, or left out; the same times with any regional format', { skip, timeout: 120000 }, () => {
  const tmp = tmpDir('qac-cal-');
  try {
    const mk = (stamp, name, day) => { const f = path.join(tmp, 'checks', stamp, 'scan.json'); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, JSON.stringify({ device: { name } })); if (day) fs.utimesSync(f, new Date(day), new Date(day)); };
    const later = new Date().getFullYear() + 5;
    mk('2026-11-01 090000', 'first');
    mk('2569-11-10 090000', 'thai', '2026-11-10T09:00:00');
    mk('1405-08-29 090000', 'persian', '2026-11-20T09:00:00');
    mk(later + '-01-01 090000', 'clock put right', '2026-11-25T09:00:00');
    mk('2026-12-01 090000', 'last');
    mk((later + 1) + '-01-01 090000', 'clock wrong', (later + 1) + '-01-01T09:00:00');
    // Made an hour ago, three time zones to the east: the folder's name is two hours ahead of now here.
    const hours = (n) => Math.floor(Date.now() / 1000) * 1000 - n * 3600000;
    mk(stampOf(-2 / 24), 'flown west', hours(1));
    // Later that day such a name is no longer ahead of now, but still later than that of a check made after it.
    mk(stampOf(1.5 / 24), 'before the clock was set back', hours(4));
    mk(stampOf(3 / 24), 'after it', hours(3));
    const out = helpers(`$p = Get-QacPaths '${WIN}'; $r = [ordered]@{}
      foreach ($c in 'en-CA', 'th-TH', 'fa-IR', 'ar-SA', 'fi-FI') { [Threading.Thread]::CurrentThread.CurrentCulture = $c; $r[$c] = @(Get-QacChecks $p | ForEach-Object { $_.at + ' ' + $_.scan.device.name }) }
      $r.two = @(Get-QacChecks $p 2 | ForEach-Object { $_.scan.device.name }); ConvertTo-Json -Compress -InputObject $r`, { QAC_DATA_DIR: tmp });
    const at = (d) => new Date(d).toISOString().replace('.000Z', 'Z');
    for (const c of ['en-CA', 'th-TH', 'fa-IR', 'ar-SA', 'fi-FI']) { const w = out[c].pop(); assert.match(w, / flown west$/, c); assert.ok(Math.abs(Date.now() - 3600000 - new Date(w.slice(0, 20))) < 120000, c + ': ' + w); assert.deepEqual(out[c].splice(-2).map((x) => x.slice(21)), ['before the clock was set back', 'after it'], c); }
    const want = [at('2026-11-01T09:00:00') + ' first', at('2026-11-10T09:00:00') + ' thai', at('2026-11-20T09:00:00') + ' persian', at('2026-11-25T09:00:00') + ' clock put right', at('2026-12-01T09:00:00') + ' last'];
    for (const c of ['en-CA', 'th-TH', 'fa-IR', 'ar-SA', 'fi-FI']) assert.deepEqual(out[c], want, c);
    assert.deepEqual(out.two, ['after it', 'flown west'], 'only the newest, when only they are asked for');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('the reminder task: every day, week (on the chosen weekday) or month (on the chosen day) at 10:00, for any user, not elevated, runs --reminder', { skip }, () => {
  const out = helpers(`$exe = 'C:\\Program Files\\Guard and Guide\\Guard and Guide.exe'; $x = Get-QacReminderXml $exe 17; $d = New-Object Xml.XmlDocument; $d.LoadXml($x)
    $w = [xml](Get-QacReminderXml $exe 17 'week' 7); $w2 = [xml](Get-QacReminderXml $exe 17 'week' 1); $dy = [xml](Get-QacReminderXml $exe 17 'day' 3); $big = [xml](Get-QacReminderXml $exe 40)
    ConvertTo-Json -Compress -InputObject @{ xml = $x; week = $w.Task.Triggers.CalendarTrigger.ScheduleByWeek.DaysOfWeek.FirstChild.Name; weekEvery = $w.Task.Triggers.CalendarTrigger.ScheduleByWeek.WeeksInterval
      monday = $w2.Task.Triggers.CalendarTrigger.ScheduleByWeek.DaysOfWeek.FirstChild.Name; day = $dy.Task.Triggers.CalendarTrigger.ScheduleByDay.DaysInterval
      dayMonth = [bool]$dy.Task.Triggers.CalendarTrigger.ScheduleByMonth; big = $big.Task.Triggers.CalendarTrigger.ScheduleByMonth.DaysOfMonth.Day; weekArgs = $w.Task.Actions.Exec.Arguments
      start = @(foreach ($c in 'th-TH', 'fa-IR', 'ar-SA') { [Threading.Thread]::CurrentThread.CurrentCulture = $c; ([xml](Get-QacReminderXml $exe 17)).Task.Triggers.CalendarTrigger.StartBoundary }) }`);
  for (const s of out.start) assert.match(s, /^20\d\d-\d\d-\d\dT10:00:00$/, 'a date Windows can read, with any regional format');
  assert.equal(out.week, 'Sunday', 'weekday 7 is Sunday');
  assert.equal(out.monday, 'Monday', 'weekday 1 is Monday');
  assert.equal(out.weekEvery, '1');
  assert.equal(out.day, '1', 'every day');
  assert.equal(out.dayMonth, false);
  assert.equal(out.big, '28', 'the day is kept within 1 to 28');
  assert.equal(out.weekArgs, '--reminder');
  const x = out.xml;
  assert.match(x, /<ScheduleByMonth><DaysOfMonth><Day>17<\/Day><\/DaysOfMonth><Months><January\/>.*<December\/><\/Months><\/ScheduleByMonth>/, 'every month, by default');
  assert.match(x, /T10:00:00<\/StartBoundary>/);
  assert.match(x, /<StartWhenAvailable>true<\/StartWhenAvailable>/, 'run if missed');
  assert.match(x, /<GroupId>S-1-5-32-545<\/GroupId>/, 'any signed-in user');
  assert.match(x, /<RunLevel>LeastPrivilege<\/RunLevel>/, 'not elevated');
  assert.match(x, /<Arguments>--reminder<\/Arguments>/);
  assert.match(x, /<Author>Craft and Logic Studio<\/Author><Description>Shows the reminder you chose in Guard &amp; Guide\. It never starts a check by itself\. To turn it off, open Guard &amp; Guide, then Settings\.<\/Description>/, 'in Windows\' own list of tasks: who made it, and how to turn it off');
  assert.match(x, /<ExecutionTimeLimit>P3D<\/ExecutionTimeLimit>/, 'a notice that nobody answers is there for days');
  assert.match(fs.readFileSync(path.join(ROOT, 'apps', 'install', 'QacInstallCommon.ps1'), 'utf8'), /<ExecutionTimeLimit>P3D<\/ExecutionTimeLimit>/, 'the same as the installer sets');
  assert.match(x, /Guard and Guide\.exe/);
});

test('the next reminder shown on each page skips one that stays quiet because the computer was checked recently', { skip }, () => {
  const out = helpers(`$now = [datetime]'2026-12-16T09:00:00'; $f = 'ddd yyyy-MM-dd HH:mm'
    function N($every, $day, $wd, $last) { $r = Get-QacNextReminder @{ reminder = $true; reminderEvery = $every; reminderDay = $day; reminderWeekday = $wd } $now $(if ($last) { [datetime]$last } else { $null }); if ($r) { $r.ToString($f, [Globalization.CultureInfo]::InvariantCulture) } else { 'none' } }
    ConvertTo-Json -Compress -InputObject @{
      off = $(if (Get-QacNextReminder @{ reminder = $false; reminderEvery = 'day' } $now) { 'set' } else { 'none' })
      day = (N 'day' 1 1 $null); dayChecked = (N 'day' 1 1 '2026-12-16T08:00:00'); dayYesterday = (N 'day' 1 1 '2026-12-15T20:00:00')
      wed = (N 'week' 1 3 $null); mon = (N 'week' 1 1 $null); sun = (N 'week' 1 7 $null); monChecked = (N 'week' 1 1 '2026-12-16T08:00:00'); monOld = (N 'week' 1 1 '2026-12-10T08:00:00')
      month = (N 'month' 1 1 $null); monthChecked = (N 'month' 1 1 '2026-12-10T08:00:00'); monthOld = (N 'month' 1 1 '2026-11-20T08:00:00'); oldFile = (N $null 20 $null $null) }`);
  assert.equal(out.off, 'none');
  assert.equal(out.day, 'Wed 2026-12-16 10:00', 'later today');
  assert.equal(out.dayChecked, 'Thu 2026-12-17 10:00', 'checked today: tomorrow');
  assert.equal(out.dayYesterday, 'Wed 2026-12-16 10:00');
  assert.equal(out.wed, 'Wed 2026-12-16 10:00', 'this Wednesday, later today');
  assert.equal(out.mon, 'Mon 2026-12-21 10:00');
  assert.equal(out.sun, 'Sun 2026-12-20 10:00', 'weekday 7 is Sunday');
  assert.equal(out.monChecked, 'Mon 2026-12-28 10:00', 'checked 5 days before: that Monday stays quiet');
  assert.equal(out.monOld, 'Mon 2026-12-21 10:00', 'checked 11 days before');
  assert.equal(out.month, 'Fri 2027-01-01 10:00');
  assert.equal(out.monthChecked, 'Mon 2027-02-01 10:00', 'checked 22 days before 1 January: that one stays quiet');
  assert.equal(out.monthOld, 'Fri 2027-01-01 10:00');
  assert.equal(out.oldFile, 'Sun 2026-12-20 10:00', 'a settings file from before how-often means every month');
});

const isAdmin = onWindows && spawnSync('powershell.exe', ['-NoProfile', '-Command', "([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)"], { encoding: 'utf8' }).stdout.trim() === 'True';
test('the reminder task is made and removed with a test name (needs administrator rights, so only where they exist)', { skip: skip || (!isAdmin && 'needs administrator rights'), timeout: 120000 }, () => {
  const prefix = 'QACTEST-' + crypto.randomBytes(4).toString('hex') + '-';
  try {
    const out = helpers(`$p = Get-QacPaths '${WIN}'; $a = Set-QacReminder $p $true 9 'week' 2; $n = $p.TaskPrefix + $script:QacTaskName; $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue; $found = [bool]$t; $on = Test-QacReminderTask $p; $b = Set-QacReminder $p $false 9; $gone = -not (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue); $off = Test-QacReminderTask $p; ConvertTo-Json -Compress -InputObject @{ a = $a.ok; found = $found; on = $on; b = $b.ok; gone = $gone; off = $off }`, { QAC_TASK_PREFIX: prefix });
    assert.deepEqual(out, { a: true, found: true, on: true, b: true, gone: true, off: false });
  } finally { spawnSync('schtasks.exe', ['/Delete', '/TN', prefix + 'Guard and Guide reminder', '/F'], { encoding: 'utf8' }); }
});

// ---------------------------------------------------------------- the reminder (the program, not elevated)

const reminderRun = (data) => spawnSync(EXE, ['--reminder', '--check-only'], { encoding: 'utf8', timeout: 30000, env: Object.assign({}, process.env, { QAC_DATA_DIR: data }) }).status;
// Days ago by the calendar, as the app counts them (a day is not always 24 hours: the clocks change).
const stampOf = (daysAgo) => { const d = new Date(Date.now() - (daysAgo % 1) * 86400000); d.setDate(d.getDate() - Math.trunc(daysAgo)); const p = (n) => String(n).padStart(2, '0'); return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + ' ' + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds()); };

test('--reminder: silent when the reminder is off or the computer was checked recently (today, 6 or 25 days); otherwise it shows the notice', { skip, timeout: 120000 }, () => {
  const tmp = tmpDir('qac-rem-');
  try {
    assert.equal(reminderRun(tmp), 10, 'no check yet: the notice shows');
    const mk = (daysAgo) => { const d = path.join(tmp, 'checks', stampOf(daysAgo)); fs.mkdirSync(d, { recursive: true }); fs.writeFileSync(path.join(d, 'scan.json'), '{}'); return d; };
    const old = mk(40);
    assert.equal(reminderRun(tmp), 10, '40 days: the notice shows');
    const recent = mk(24);
    assert.equal(reminderRun(tmp), 0, '24 days: nothing');
    fs.rmSync(recent, { recursive: true, force: true });
    const d26 = mk(26);
    assert.equal(reminderRun(tmp), 10, '26 days: the notice shows');
    fs.writeFileSync(path.join(tmp, 'settings.json'), '{"reminder":false,"reminderDay":1}');
    assert.equal(reminderRun(tmp), 0, 'the reminder is off');
    fs.rmSync(path.join(tmp, 'settings.json'));
    fs.writeFileSync(path.join(old, 'scan.json'), '{}');
    fs.rmSync(d26, { recursive: true, force: true });
    fs.mkdirSync(path.join(tmp, 'checks', stampOf(1)), { recursive: true });   // a folder with no scan.json is not a check
    assert.equal(reminderRun(tmp), 10, 'a folder with no scan.json does not count');
    // Every week: quiet under 6 days. Every day: quiet when checked today.
    fs.writeFileSync(path.join(tmp, 'settings.json'), '{"reminder":true,"reminderEvery":"week","reminderDay":1,"reminderWeekday":3}');
    const d5 = mk(5);
    assert.equal(reminderRun(tmp), 0, 'weekly, 5 days: nothing');
    fs.rmSync(d5, { recursive: true, force: true });
    const d7 = mk(7);
    assert.equal(reminderRun(tmp), 10, 'weekly, 7 days: the notice shows');
    fs.writeFileSync(path.join(tmp, 'settings.json'), '{"reminder":true,"reminderEvery":"day","reminderDay":1,"reminderWeekday":3}');
    assert.equal(reminderRun(tmp), 10, 'daily, last check a week ago: the notice shows');
    fs.rmSync(d7, { recursive: true, force: true });
    mk(0);
    assert.equal(reminderRun(tmp), 0, 'daily, checked today: nothing');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('a data folder that cannot be written is found before the check starts, with a plain message (no hang, nothing half-saved)', { skip, timeout: 200000 }, () => {
  const tmp = tmpDir('qac-ro-');
  const ro = path.join(tmp, 'ro');
  fs.mkdirSync(ro);
  const user = os.userInfo().username;
  const deny = spawnSync('icacls.exe', [ro, '/deny', user + ':(OI)(CI)(WD,AD,WA,DC)'], { encoding: 'utf8' });
  try {
    assert.equal(deny.status, 0, deny.stdout + deny.stderr);
    const w = helpers("Test-QacDataWritable '" + path.join(tmp, 'ok', 'sub') + "' | ConvertTo-Json -Compress");
    assert.equal(w, false, 'the app never makes the data folder: a folder that is not there is a problem');
    fs.mkdirSync(path.join(tmp, 'ok'));
    assert.equal(helpers("Test-QacDataWritable '" + path.join(tmp, 'ok') + "' | ConvertTo-Json -Compress"), true, 'a folder that is there and writable');
    assert.equal(helpers("Test-QacDataWritable '" + ro + "' | ConvertTo-Json -Compress"), false, 'a read-only folder');
    assert.equal(helpers("Test-QacDataWritable '" + path.join(ro, 'checks') + "' | ConvertTo-Json -Compress"), false, 'a folder that cannot be made');
    const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
    assert.match(app, /if \(-not \(Test-QacDataWritable \$S\.paths\.ChecksDir\)\)[\s\S]*?Your checks cannot be saved/);
    const t0 = Date.now();
    const r = ps(['-File', path.join(WIN, 'QacApp.ps1'), '-Auto', 'check'], { timeout: 90000, env: Object.assign({}, process.env, { QAC_DATA_DIR: ro, QAC_ASSESS_ARGS: '-SkipUpdateScan' }) });
    assert.equal(r.status, 1, 'the check says it could not be saved (exit 1), and the window closes');
    assert.ok(Date.now() - t0 < 60000, 'it does not run a whole check first');
    spawnSync('icacls.exe', [ro, '/remove:d', user], { encoding: 'utf8' });
    assert.deepEqual(fs.readdirSync(ro), [], 'nothing was written');
  } finally {
    spawnSync('icacls.exe', [ro, '/remove:d', user], { encoding: 'utf8' });
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('elevated, the app is started with a clean environment: folders from Windows, no QAC_ or loader variables from the caller', { skip, timeout: 60000 }, () => {
  const tmp = tmpDir('qac-env-');
  const file = path.join(tmp, 'env.txt');
  try {
    const r = spawnSync(EXE, ['--print-env', file], {
      encoding: 'utf8', timeout: 30000,
      env: Object.assign({}, process.env, {
        QAC_NO_ELEVATE: '1', QAC_DATA_DIR: 'C:\\evil', QAC_TASK_PREFIX: 'x', SystemRoot: 'C:\\evil', windir: 'C:\\evil', ProgramFiles: 'C:\\evil', ProgramData: 'C:\\evil',
        'ProgramFiles(x86)': 'C:\\evil', ProgramW6432: 'C:\\evil', CommonProgramFiles: 'C:\\evil', PATH: 'C:\\evil', PSModulePath: 'C:\\evil',
        COR_PROFILER: '{x}', COR_ENABLE_PROFILING: '1', DOTNET_STARTUP_HOOKS: 'C:\\evil.dll', PSExecutionPolicyPreference: 'Bypass', MY_OWN: 'x'
      })
    });
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const env = {};
    for (const line of fs.readFileSync(file, 'utf8').split(/\r?\n/)) { const i = line.indexOf('='); if (i > 0) env[line.slice(0, i).toLowerCase()] = line.slice(i + 1); }
    const win = process.env.SystemRoot;
    assert.equal(env.systemroot.toLowerCase(), win.toLowerCase());
    assert.equal(env.windir.toLowerCase(), win.toLowerCase());
    assert.equal(env.programfiles.toLowerCase(), 'c:\\program files');
    assert.equal(env.programdata.toLowerCase(), 'c:\\programdata');
    assert.equal(env['programfiles(x86)'].toLowerCase(), 'c:\\program files (x86)');
    assert.equal(env.programw6432.toLowerCase(), 'c:\\program files');
    assert.ok(env.commonprogramfiles.toLowerCase().startsWith('c:\\program files'), env.commonprogramfiles);
    const pathDirs = env.path.toLowerCase().split(';').filter(Boolean);
    assert.deepEqual(pathDirs.slice(0, 4), [win + '\\system32', win, win + '\\system32\\wbem', win + '\\system32\\windowspowershell\\v1.0\\'].map((s) => s.toLowerCase()));
    assert.ok(!/evil/i.test(env.path + env.psmodulepath), 'nothing from the caller in Path or PSModulePath');
    assert.ok(!Object.keys(env).some((k) => k.startsWith('qac_') || k.startsWith('cor_') || k.startsWith('dotnet_') || k === 'my_own' || k === 'psexecutionpolicypreference'), 'no QAC_, profiler or own variables: ' + Object.keys(env).join(','));
    for (const k of ['userprofile', 'appdata', 'localappdata', 'temp', 'tmp', 'username', 'computername']) { assert.ok(env[k], k + ' is kept'); }
    assert.equal(env.localappdata.toLowerCase(), process.env.LOCALAPPDATA.toLowerCase());
    const src = fs.readFileSync(path.join(LAUNCHER, 'QacLauncher.cs'), 'utf8');
    assert.match(src, /if \(!test\) \{ CleanEnvironment\(psi\.EnvironmentVariables, false\); \}/, 'an installed copy always gets the clean one');
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('the data folder must be the real one: not a link, and (installed) owned by Administrators or SYSTEM; otherwise "install again"', { skip, timeout: 200000 }, () => {
  const tmp = tmpDir('qac-trust-');
  const data = path.join(tmp, 'data');
  const elsewhere = path.join(tmp, 'elsewhere');
  const link = path.join(tmp, 'link');
  try {
    fs.mkdirSync(data); fs.mkdirSync(elsewhere);
    const mk = spawnSync('cmd.exe', ['/c', 'mklink', '/J', link, elsewhere], { encoding: 'utf8' });
    assert.equal(mk.status, 0, mk.stdout + mk.stderr);
    const problem = (dir, root) => helpers("$p = @{ Root = '" + root + "'; DataDir = '" + dir + "'; ChecksDir = '" + path.join(dir, 'checks') + "' }; ConvertTo-Json -Compress -InputObject @{ r = (Get-QacDataProblem $p) }").r;
    const devRoot = ROOT;
    assert.equal(problem(data, devRoot), '', 'a real folder is fine in a development run');
    assert.match(problem(link, devRoot), /Install Guard & Guide again/, 'a link to another folder is refused');
    assert.match(problem(path.join(tmp, 'nothing'), devRoot), /Install Guard & Guide again/, 'a missing folder is refused');
    fs.mkdirSync(path.join(data, 'checks'));
    assert.equal(problem(data, devRoot), '');
    fs.rmdirSync(path.join(data, 'checks'));
    const mk2 = spawnSync('cmd.exe', ['/c', 'mklink', '/J', path.join(data, 'checks'), elsewhere], { encoding: 'utf8' });
    assert.equal(mk2.status, 0, mk2.stdout + mk2.stderr);
    assert.match(problem(data, devRoot), /Install Guard & Guide again/, 'a checks folder that is a link is refused');
    // Installed (the program is under Program Files): the owner must be Administrators or SYSTEM.
    const installed = 'C:\\Program Files\\Guard and Guide';
    const owner = spawnSync('powershell.exe', ['-NoProfile', '-Command', "(Get-Acl -LiteralPath '" + path.join(tmp, 'elsewhere') + "').GetOwner([Security.Principal.SecurityIdentifier]).Value"], { encoding: 'utf8' }).stdout.trim();
    const trusted = owner === 'S-1-5-32-544' || owner === 'S-1-5-18';
    const got = problem(elsewhere, installed);
    if (trusted) { assert.equal(got, '', 'owned by Administrators: fine'); }
    else { assert.match(got, /Install Guard & Guide again/, 'owned by an ordinary account (' + owner + '): refused'); }
    const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
    assert.equal((app.match(/Get-QacDataProblem \$S\.paths/g) || []).length, 2, 'both the check and the updates ask first');
  } finally {
    spawnSync('cmd.exe', ['/c', 'rmdir', link], { encoding: 'utf8' });
    spawnSync('cmd.exe', ['/c', 'rmdir', path.join(data, 'checks')], { encoding: 'utf8' });
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('the data folder is made by the installer, never by the app: a missing one means "install again"', { skip, timeout: 200000 }, () => {
  const tmp = tmpDir('qac-nodata-');
  const data = path.join(tmp, 'ProgramData', 'Guard and Guide');
  try {
    const out = helpers("$p = Get-QacPaths '" + WIN + "'; $r = 'wrote'; try { [void](Write-QacSettings $p @{ reminder = $false; reminderDay = 3 }) } catch { $r = $_.Exception.Message }; ConvertTo-Json -Compress -InputObject @{ r = $r }", { QAC_DATA_DIR: data });
    assert.match(out.r, /Install Guard & Guide again/);
    assert.ok(!fs.existsSync(data), 'saving settings did not make the folder');
    const t0 = Date.now();
    const r = ps(['-File', path.join(WIN, 'QacApp.ps1'), '-Auto', 'check'], { timeout: 90000, env: Object.assign({}, process.env, { QAC_DATA_DIR: data, QAC_ASSESS_ARGS: '-SkipUpdateScan' }) });
    assert.equal(r.status, 1, 'a check cannot start without the folder');
    assert.ok(Date.now() - t0 < 60000);
    assert.ok(!fs.existsSync(data), 'the check did not make the folder');
    const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
    const common = fs.readFileSync(path.join(WIN, 'QacCommon.ps1'), 'utf8');
    assert.doesNotMatch(app, /CreateDirectory\(\$S\.paths\.DataDir\)|CreateDirectory\(\$Paths\.DataDir\)/);
    assert.doesNotMatch(common, /CreateDirectory\(\$Paths\.DataDir\)/);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('Program Files is found from Windows, not from environment variables, and an installed copy takes no override or test switch', { skip, timeout: 120000 }, () => {
  const pf = process.env.ProgramFiles;
  const out = helpers("$a = Test-QacUnderProgramFiles '" + path.join(pf, 'Guard and Guide', 'qac', 'windows') + "'; $b = Test-QacUnderProgramFiles 'C:\\Fake PF\\Guard and Guide'; $p = Get-QacPaths '" + path.join(pf, 'Guard and Guide', 'qac', 'windows') + "'; ConvertTo-Json -Compress -InputObject @{ a = $a; b = $b; data = $p.DataDir; task = $p.TaskPrefix; args = $p.AssessArgs }",
    { ProgramFiles: 'C:\\Fake PF', 'ProgramFiles(x86)': 'C:\\Fake PF', ProgramW6432: 'C:\\Fake PF', QAC_DATA_DIR: 'C:\\evil', QAC_TASK_PREFIX: 'evil-', QAC_ASSESS_ARGS: '-Evil' });
  assert.equal(out.a, true, 'the real Program Files still counts when the variable is changed');
  assert.equal(out.b, false, 'a folder named by the variable does not count');
  assert.match(out.data, /ProgramData\\Guard and Guide$/i);
  assert.equal(out.task, '');
  assert.equal(out.args, '');
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /if \(\$script:QacInstalled\) \{ \$Preview = ''; \$Auto = ''; \$UpdateDryRun = \[switch\]\$false \}/, 'no test switch in an installed copy');
  assert.match(app, /PreviewReal = \(-not \$script:QacInstalled/);
  assert.doesNotMatch(app, /\$env:SystemRoot|\$env:ProgramFiles/);
  assert.doesNotMatch(fs.readFileSync(path.join(WIN, 'QacCommon.ps1'), 'utf8'), /\$env:(SystemRoot|ProgramFiles|windir)/i);
});

test('the program reads Windows folders from Windows, uses a per-session mutex, and takes QAC_NO_ELEVATE only outside Program Files', () => {
  const cs = fs.readFileSync(path.join(LAUNCHER, 'QacLauncher.cs'), 'utf8');
  assert.doesNotMatch(cs, /GetEnvironmentVariable\("(SystemRoot|ProgramFiles|ProgramFiles\(x86\)|windir|ProgramW6432)"\)/);
  assert.match(cs, /SpecialFolder\.ProgramFiles\)/);
  assert.match(cs, /SpecialFolder\.Windows\)/);
  assert.match(cs, /@"Local\\QAC\.ComputerUpdater\.Window"/, 'a mutex another user cannot create first');
  assert.doesNotMatch(cs, /Global\\/);
  assert.match(cs, /QAC_NO_ELEVATE"\) == "1" && !UnderProgramFiles\(root\)/);
  assert.match(cs, /EndsWith\(@"\\apps\\windows\\bin"/, 'the development fallback only for apps\\windows\\bin');
  assert.match(cs, /@"\.git"/);
});

test('the program never runs a script from a folder it only guessed: a planted copy three levels up is ignored, and it says the files are missing', { skip, timeout: 90000 }, () => {
  const tmp = tmpDir('qac-plant-');
  try {
    const marker = path.join(tmp, 'ran.txt');
    fs.mkdirSync(path.join(tmp, 'qac', 'windows'), { recursive: true });
    fs.writeFileSync(path.join(tmp, 'qac', 'windows', 'QacApp.ps1'), "Set-Content -LiteralPath '" + marker + "' -Value ran\r\n");
    // The plain look-alike: the program in <x>\y\z, with the script three levels up in <x>.
    const dir = path.join(tmp, 'a', 'b', 'c');
    fs.mkdirSync(dir, { recursive: true });
    const exe = path.join(dir, path.basename(EXE));
    fs.copyFileSync(EXE, exe);
    // And the look-alike of the real layout: ...\apps\windows\bin with a planted checkout (no .git) above it.
    const dev = path.join(tmp, 'dev');
    fs.mkdirSync(path.join(dev, 'apps', 'windows', 'bin'), { recursive: true });
    fs.mkdirSync(path.join(dev, 'tools', 'qac-launcher'), { recursive: true });
    fs.writeFileSync(path.join(dev, 'tools', 'qac-launcher', 'QacLauncher.cs'), '');
    fs.writeFileSync(path.join(dev, 'apps', 'windows', 'QacApp.ps1'), "Set-Content -LiteralPath '" + marker + "' -Value ran\r\n");
    const exe2 = path.join(dev, 'apps', 'windows', 'bin', path.basename(EXE));
    fs.copyFileSync(EXE, exe2);
    for (const e of [exe, exe2]) {
      const script = "$p = Start-Process -FilePath '" + e + "' -PassThru\n$t = ''; for ($i = 0; $i -lt 40 -and -not $t; $i++) { Start-Sleep -Milliseconds 250; $p.Refresh(); $t = $p.MainWindowTitle }\nWrite-Output $t\nStart-Sleep 2\nStop-Process -Id $p.Id -Force; [void]$p.WaitForExit(10000)";
      const r = ps(['-Command', script], { timeout: 40000, env: Object.assign({}, process.env, { QAC_NO_ELEVATE: '1' }) });
      assert.equal(r.stdout.trim(), 'Guard & Guide', 'the files-missing message shows: ' + e + ' ' + r.stderr);
      assert.ok(!fs.existsSync(marker), 'the planted script did not run: ' + e);
    }
  } finally { fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 }); }
});

test('the program with its files missing says so in a window of its own, with no console', { skip, timeout: 60000 }, () => {
  const tmp = tmpDir('qac-launch-');
  try {
    const exe = path.join(tmp, path.basename(EXE));
    fs.copyFileSync(EXE, exe);
    const script = `$p = Start-Process -FilePath '${exe}' -PassThru
$t = ''; for ($i = 0; $i -lt 60 -and -not $t; $i++) { Start-Sleep -Milliseconds 250; $p.Refresh(); $t = $p.MainWindowTitle }
Write-Output $t
Stop-Process -Id $p.Id -Force; [void]$p.WaitForExit(10000)`;
    const r = ps(['-Command', script], { timeout: 50000, env: Object.assign({}, process.env, { QAC_NO_ELEVATE: '1' }) });
    assert.equal(r.stdout.trim(), 'Guard & Guide', r.stderr);
  } finally { fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 }); }   // (Windows can hold a program for a moment after it ended)
});

// ---------------------------------------------------------------- the web page is locked down

test('the window is all native: no web page, no WebView2, no scripts from a page, no downloads', () => {
  const files = fs.readdirSync(WIN).filter((f) => /\.ps1$/.test(f)).map((f) => path.join(WIN, f)).concat([path.join(LAUNCHER, 'QacLauncher.cs')]);
  for (const f of files) {
    const t = fs.readFileSync(f, 'utf8');
    assert.doesNotMatch(t, /WebView|CoreWebView2|ExecuteScriptAsync|WebBrowser|\.html?\b|Invoke-WebRequest|DownloadFile|Net\.WebClient/i, path.basename(f));
    assert.doesNotMatch(t, /Invoke-Expression|\biex\b|AddHostObjectToScript/, path.basename(f));
  }
  assert.ok(!fs.existsSync(path.join(WIN, 'lib')), 'no lib folder is needed');
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /Show-QacOverviewPage/);
  assert.match(app, /Show-QacHistoryPage/);
  assert.match(app, /Show-QacCheckDetail/);
});

test('the report comes from the real report model only, in pictures too: no made-up data ships with the app, and a failure shows a plain error page', () => {
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.ok(!fs.existsSync(path.join(WIN, 'QacModelStub.ps1')) && !fs.readdirSync(WIN).some((f) => /\.ps1$/.test(f) && /Get-QacSampleChecks|ReportModelStub/.test(fs.readFileSync(path.join(WIN, f), 'utf8'))), 'no sample data in the app');
  assert.match(app, /\. \(\[IO\.Path\]::Combine\(\$PSScriptRoot, 'QacEngine\.ps1'\)\)/);
  const fn = app.match(/function Get-QacModelFor[\s\S]*?\n\}/)[0];
  assert.match(fn, /Get-QacReportModel -Checks/);
  assert.doesNotMatch(fn, /catch/, 'the callers decide what to show when it throws');
  assert.match(app, /\$r\.failed = \(\$null -eq \$r\.model\.score\)/);
  assert.match(app, /Show-QacFailedPage/);
  assert.match(fs.readFileSync(path.join(WIN, 'QacPages.ps1'), 'utf8'), /The report could not be made/);
  assert.match(fs.readFileSync(path.join(WIN, 'QacPages.ps1'), 'utf8'), /New-QacButton 'Check again'/);
});

test('-UpdateDryRun (tests only, never an installed copy) runs the Updates page as a dry run', () => {
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /\[switch\]\$UpdateDryRun/);
  assert.match(app, /\$script:Q\.UpdateDryRun -and -not \(Test-QacUnderProgramFiles \$script:Paths\.Root\)\) \{ \$ua\.DryRun = \$true \}/);
  assert.match(app, /Update-Windows\.ps1'\)\) @ua -EmbedIn/);
});

test('the window starts only things from the install folder and keeps its data in the data folder', () => {
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  const common = fs.readFileSync(path.join(WIN, 'QacCommon.ps1'), 'utf8');
  assert.match(common, /AssessScript = \[IO\.Path\]::Combine\(\$coreDir, 'collect\\Assess-Windows\.ps1'\)/);
  assert.match(common, /UpdateScript = \[IO\.Path\]::Combine\(\$coreDir, 'collect\\Update-Windows\.ps1'\)/);
  // The scripts are the install folder's own; the repository's apps\core folder only outside Program Files.
  assert.match(common, /\$coreDir = \$root\r?\n\s*if \(-not \[IO\.File\]::Exists\(\[IO\.Path\]::Combine\(\$root, 'collect\\Assess-Windows\.ps1'\)\) -and -not \(Test-QacUnderProgramFiles \$root\)\) \{\r?\n\s*\$coreDir = \[IO\.Path\]::Combine\(\$root, 'apps\\core'\)/);
  assert.match(common, /Test-QacUnderProgramFiles/);
  assert.match(app, /-ScanFile/);
  assert.match(app, /EmbedIn \$script:QS\.UpdatesHost -OwnerWindow \$script:QS\.win -DataDir \$script:Paths\.DataDir -AppRoot \$script:Paths\.Root -OnFinished .* -OnBusy/);
  assert.match(app, /QAC\.ComputerUpdater|QacAppId/);
  assert.match(common, /QacAppId = 'QAC\.ComputerUpdater'/);
  assert.doesNotMatch(app, /Desktop/);
});

// ---------------------------------------------------------------- the QAC look (docs/DESIGN.md "The QAC look")

// Every text on a page (a text made of runs is read whole), and every button's automation id.
const readPage = `
    $script:texts = New-Object System.Collections.ArrayList; $script:ids = New-Object System.Collections.ArrayList
    function Read-QacPage($el) {
      if ($el -is [Windows.Controls.TextBlock]) { $t = [string]$el.Text; if (-not $t) { $t = (@($el.Inlines | ForEach-Object { if ($_ -is [Windows.Documents.Run]) { $_.Text } }) -join '') }; [void]$script:texts.Add($t) }
      if ($el -is [Windows.Controls.Button]) { [void]$script:ids.Add([string][Windows.Automation.AutomationProperties]::GetAutomationId($el)) }
      foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-QacPage $ch } }
    }
`;
const lookLoad = `Add-Type -AssemblyName PresentationFramework; . '${path.join(ROOT, 'apps', 'core', 'collect', 'WindowParts.ps1')}'; . '${path.join(WIN, 'QacEngine.ps1')}'` + readPage;

test('the QAC look: light Clear sidebar with the QAC badge and line icons, the Segoe UI Variable heading face, every named part of the window there, and a light Windows 11 title bar', { skip, timeout: 120000 }, () => {
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  const names = app.match(/foreach \(\$n in @\(([\s\S]*?)\)\) \{\s*\$S\[\$n\] = \$win\.FindName\(\$n\)/)[1].match(/'[A-Za-z]+'/g).map((s) => s.slice(1, -1));
  assert.ok(names.includes('NavOverview') && names.includes('ContactCard') && !names.includes('RailScore'), names.join(' '));
  const out = withPages(`Add-Type -AssemblyName PresentationFramework; . '${path.join(ROOT, 'apps', 'core', 'collect', 'WindowParts.ps1')}'; . '${path.join(WIN, 'QacWindow.xaml.ps1')}'
    $w = [Windows.Markup.XamlReader]::Parse($script:QacXaml)
    $missing = @(${names.map((n) => "'" + n + "'").join(', ')} | Where-Object { -not $w.FindName($_) })
    $styles = @('Primary', 'Secondary', 'Plain', 'Nav', 'Toggle', 'Pick', 'Card', 'Ring') | Where-Object { -not $w.TryFindResource($_) }
    $nav = @('NavHome', 'NavOverview', 'NavUpdates', 'NavHistory', 'NavPasswords', 'NavAi', 'NavSettings') | ForEach-Object { [string]$w.FindName($_).Tag }
    $heads = @('H1', 'H2' | ForEach-Object { $h = New-Object Windows.Controls.TextBlock; $h.Style = $w.FindResource($_); [string]$h.FontWeight }) + [string](New-QacSignText 'x' 20 '#101828').FontWeight
    $sw = New-Object Windows.Controls.CheckBox; $sw.Style = $w.FindResource('Toggle'); $sw.Measure((New-Object Windows.Size 500, 500))
    # A button's words as they are drawn, without and with an icon.
    function Read-Weight($el) { if ($el -is [Windows.Controls.TextBlock]) { return [string]$el.FontWeight }; for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($el); $i++) { Read-Weight ([Windows.Media.VisualTreeHelper]::GetChild($el, $i)) } }
    $words = @(foreach ($p in $true, $false) { foreach ($i in '', 'back') { $b = New-QacLookButton 'Back' $p $i; $b.Style = $w.FindResource($(if ($p) { 'Primary' } else { 'Secondary' })); $b.Measure((New-Object Windows.Size 500, 500)); Read-Weight $b } })
    $ring = New-Object Windows.Controls.Control; $ring.Style = $w.FindName('NavHome').FocusVisualStyle; [void]$ring.ApplyTemplate()
    ConvertTo-Json -Compress -InputObject @{ missing = @($missing); styles = @($styles); sidebar = [string]$w.FindName('NavOverview').Parent.Parent.Background; nav = @($nav); heads = $heads; words = $words; switch = $sw.DesiredSize.Width; ring = [Windows.Media.VisualTreeHelper]::GetChild($ring, 0).Margin.Left }`);
  assert.deepEqual(out.missing, [], 'every part the app looks up is in the window');
  assert.deepEqual(out.styles, [], 'the window has the shared styles');
  for (const t of out.nav) assert.match(t, /^M[\d .,A-Za-z-]+$/, 'each page has a line icon');
  assert.deepEqual(out.heads, ['SemiBold', 'SemiBold', 'SemiBold'], 'the headings are as heavy in the window (Settings, the boxes) as on the pages');
  assert.deepEqual(out.words, ['SemiBold', 'SemiBold', 'SemiBold', 'SemiBold'], 'a button with an icon has words as bold as the others');
  assert.equal(out.switch, 52, 'the switch is as wide as it is drawn, so it ends where the buttons under it do');
  assert.ok(out.ring >= 0, 'the keyboard\'s ring is inside a page\'s item: the scrolling list cuts off what is around it');
  const xaml = fs.readFileSync(path.join(WIN, 'QacWindow.xaml.ps1'), 'utf8');
  assert.match(xaml, /#0F766E/, 'the teal accent');
  assert.match(xaml, /Segoe UI Variable Display, Segoe UI/, 'the heading typeface (built into Windows; nothing is downloaded)');
  assert.doesNotMatch(xaml, /Bahnschrift/, 'the old sign typeface is gone');
  assert.doesNotMatch(xaml, /Hyperlink|NavigateUri/, 'nothing in the window is a link');
  // Windows 11 colours the title bar (caption 35, text 36); Windows 10 ignores it.
  const tb = app.match(/function Set-QacTitleBar[\s\S]*?\n\}/)[0];
  assert.match(tb, /DwmSetWindowAttribute\(\$h, 35, \[ref\]\$bar, 4\)/);
  assert.match(tb, /DwmSetWindowAttribute\(\$h, 36, \[ref\]\$ink, 4\)/);
  assert.match(tb, /try \{[\s\S]*\} catch \{\}/);
  assert.match(app, /Add_SourceInitialized\(\{\s*Set-QacTitleBar/);
  assert.match(fs.readFileSync(path.join(WIN, 'QacPages.ps1'), 'utf8'), /QacSignFontName = 'Segoe UI Variable Display, Segoe UI'/);
});

// Settings > Who to ask for help, and the sidebar's "Need a hand?" (docs/DESIGN.md; the words, the file
// and what may be typed: qac-contact.test.js).
test('Who to ask for help: the boxes, the sidebar card, its small sign and Remove follow what is saved, and a note says what happened', { skip, timeout: 120000 }, () => {
  const dir = tmpDir('qac-contact-ui-');
  try {
    const out = sidebarLab(`$S.paths = Get-QacPaths '${WIN}'
      $card = $S.ContactNameBox; while ($card -and -not ($card -is [Windows.Controls.Border] -and $card.Style -eq $w.FindResource('Card'))) { $card = $card.Parent }
      $texts = New-Object Collections.ArrayList
      function Read-Texts($el) { if ($el -is [Windows.Controls.TextBlock] -and $el.Text) { [void]$texts.Add($el.Text) }; if ($el -is [Windows.Controls.Button]) { [void]$texts.Add([string]$el.Content) }; foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($el)) { if ($c -is [Windows.DependencyObject]) { Read-Texts $c } } }
      Read-Texts $card
      $state = { @{ card = [string]$S.ContactCard.Visibility; mini = [string]$S.ContactMini.Visibility; name = $S.ContactName.Text; email = $S.contactText; tip = [string]$S.ContactMini.ToolTip.Content; said = $(try { [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($S.ContactMini).GetName() } catch { 'nothing' }); boxes = @($S.ContactNameBox.Text, $S.ContactEmailBox.Text)
        remove = [string]$S.BtnContactRemove.Visibility; note = $S.ContactNote.Text; shown = [string]$S.ContactNote.Visibility; color = [string]$S.ContactNote.Foreground; help = [Windows.Automation.AutomationProperties]::GetHelpText($S.ContactEmailBox) } }
      function Try-Save([string]$n, [string]$e) { $S.ContactNameBox.Text = $n; $S.ContactEmailBox.Text = $e; Save-QacContactChoice; return (& $state) }
      $r = [ordered]@{ texts = @($texts); max = @($S.ContactNameBox.MaxLength, $S.ContactEmailBox.MaxLength); returns = @($S.ContactNameBox.AcceptsReturn, $S.ContactEmailBox.AcceptsReturn)
        styles = @(($S.BtnContactSave.Style -eq $w.FindResource('Primary')), ($S.BtnContactRemove.Style -eq $w.FindResource('Secondary'))) }
      Update-QacContactCard; Update-QacContactBoxes; Lay 1100 900; $r.none = & $state
      $r.saved = Try-Save ' Pat  Smith ' 'pat@example.com'
      $r.missing = Try-Save 'Sam' ' '
      $r.wrong = Try-Save 'Sam' 'sam at example.com'
      Lay 760 600; $r.rail = & $state; Lay 1100 900; $r.wide = & $state
      Remove-QacContactChoice; $r.removed = & $state
      # The narrowest window: the reminder's line at its longest (weekly) stays inside its card.
      $w.FindName('SettingsScreen').Visibility = 'Visible'; $w.FindName('WeekdayBox').Visibility = 'Visible'; $w.FindName('DayBox').Visibility = 'Collapsed'; Lay 704 800
      $row = $w.FindName('DayRow'); $r.day = @($row.Children | Where-Object { $_.Visibility -eq 'Visible' } | ForEach-Object { $row.Parent.ActualWidth - $_.TranslatePoint((New-Object Windows.Point $_.ActualWidth, 0), $row.Parent).X })
      ConvertTo-Json -Compress -Depth 4 -InputObject $r`, { QAC_DATA_DIR: dir });
    assert.deepEqual(out.texts, ['Who to ask for help', 'Add someone you trust to help with this computer. Their name and email address then show at the bottom of the sidebar.', 'Name', 'Email address', 'Save', 'Remove', 'Kept only on this computer, where everyone who uses it can see it. It is never added to the installer or to a saved report.'], 'the exact words, in order');
    assert.deepEqual(out.max, [60, 300], 'an address too long is refused, never cut short');
    assert.deepEqual(out.returns, [false, false]); assert.deepEqual(out.styles, [true, true]);
    const none = { card: 'Collapsed', mini: 'Collapsed', name: '', email: '', tip: '', boxes: ['', ''], remove: 'Collapsed' };
    const pat = { card: 'Visible', mini: 'Collapsed', name: 'Pat Smith', email: 'pat@example.com', tip: 'Need a hand? Pat Smith, pat@example.com', boxes: ['Pat Smith', 'pat@example.com'], remove: 'Visible' };
    const same = (a, b, what) => { for (const k of Object.keys(b)) assert.deepEqual(a[k], b[k], what + ': ' + k); };
    same(out.none, Object.assign({ shown: 'Collapsed' }, none), 'no one set');
    same(out.saved, Object.assign({ note: 'Saved. It now shows in the sidebar.', shown: 'Visible', color: '#FF067647', help: '' }, pat), 'saved: the sidebar shows it at once');
    same(out.missing, Object.assign({}, pat, { boxes: ['Sam', ' '], note: 'Enter both a name and an email address.', color: '#FF93370D' }), 'missing: nothing changes, what was typed stays');
    same(out.wrong, Object.assign({}, pat, { boxes: ['Sam', 'sam at example.com'], note: 'That does not look like an email address. It should look like name@example.com.', color: '#FF93370D' }), 'not an address');
    assert.equal(out.wrong.help, out.wrong.note, 'a screen reader says what to change, with the box');
    same(out.rail, { card: 'Collapsed', mini: 'Visible', tip: pat.tip, said: pat.tip }, 'the rail of icons: the small sign, and the same words for a screen reader');
    same(out.wide, { card: 'Visible', mini: 'Collapsed' }, 'wide again: the card');
    same(out.removed, Object.assign({ note: 'Removed. The sidebar no longer shows anyone to ask.', color: '#FF067647' }, none), 'removed');
    assert.ok(out.day.length === 5 && out.day.every((room) => room >= 0), 'the weekly reminder in the narrowest window: ' + out.day);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /function Update-SettingsPage \{[\s\S]*?Update-QacContactBoxes\s*\}/, 'Settings opens with who is set now');
  assert.match(app, /foreach \(\$tb in @\(\$S\.ContactNameBox, \$S\.ContactEmailBox\)\) \{\s*\$tb\.Add_KeyDown\(\{ param\(\$s, \$e\) if \(\$e\.Key -eq 'Return'\) \{ \$e\.Handled = \$true; Save-QacContactChoice \} \}\)/, 'Enter in a box saves');
});

// A long address stays easy to read: on one line, a little smaller; then on two lines broken only after
// the "@"; only then smaller. Made-up addresses only (the privacy test forbids real ones).
test('Need a hand?: a long email address fits the card, never broken inside a name or a domain, never under 10', { skip, timeout: 120000 }, () => {
  const mails = ['pat@example.com', 'help.desk.repairs@example.com', 'alexandria.thompson.helpdesk@' + 'computers.example.com', 'an.extremely.long.made.up.example.name.for.testing@example.com'];
  const out = sidebarLab(`$r = New-Object Collections.ArrayList
    foreach ($size in @(@(1100, 900), @(1100, 600))) {
      foreach ($c in @(${mails.map((c) => "'" + c + "'").join(', ')})) {
        $S.ContactName.Text = 'Pat Example'; $S.contactText = $c
        Lay $size[0] $size[1]
        $tb = $S.ContactEmail
        $lines = @(); $cur = ''
        foreach ($i in $tb.Inlines) { if ($i -is [Windows.Documents.LineBreak]) { $lines += $cur; $cur = '' } else { $cur += $i.Text } }
        $lines += $cur
        [void]$r.Add(@{ h = $size[1]; email = $c; size = $tb.FontSize; wrap = [string]$tb.TextWrapping; lines = @($lines); widths = @($lines | ForEach-Object { [Math]::Round((Measure-QacTextWidth $tb $_ $tb.FontSize), 1) }); room = [Math]::Round($tb.ActualWidth, 1) })
      }
    }
    ConvertTo-Json -Compress -Depth 4 -InputObject @($r)`);
  assert.equal(out.length, mails.length * 2);
  for (const o of out) {
    const at = o.email.indexOf('@') + 1;
    assert.ok(o.lines.length === 1 ? o.lines[0] === o.email : (o.lines.length === 2 && o.lines[0] === o.email.slice(0, at) && o.lines[1] === o.email.slice(at)), o.email + ' on ' + JSON.stringify(o.lines));
    assert.ok(o.size >= 10 && o.size <= 14, o.email + ' at ' + o.size);
    if (o.wrap === 'NoWrap') for (const x of o.widths) assert.ok(x <= o.room + 2.5, o.email + ' fits (' + x + ' in ' + o.room + ')');
    if (o.email === mails[0]) assert.deepEqual([o.size, o.lines.length], [14, 1], 'a short one at full size');
    if (o.email === mails[2]) assert.ok(o.lines.length === 2 && o.size >= 11.5, 'two lines before small');
  }
});

test('Home: one Start button for checking and then updating, the two steps joined with how they stood at the last check, and the three training pages', { skip, timeout: 120000 }, () => {
  const out = withPages(lookLoad + `
    $c = @(Get-QacSampleChecks); $m = Get-QacReportModel -Checks $c -Updates @()
    $p = New-Object Windows.Controls.StackPanel
    Show-QacHomePage $p $m
    Read-QacPage $p
    $with = @{ texts = @($script:texts); ids = @($script:ids) }
    $script:texts.Clear(); $script:ids.Clear()
    $q = New-Object Windows.Controls.StackPanel
    Show-QacHomePage $q $null
    Read-QacPage $q
    $none = @{ texts = @($script:texts); ids = @($script:ids) }
    # One part not checked, then one waiting as well.
    $unk = @()
    foreach ($st in @(@('unknown', 'pass'), @('unknown', 'warn'))) {
      $mm = @{ score = 80; grade = 'B'; condition = 'good'; lastChecked = $m.lastChecked; computer = $m.computer; sections = @(@{ key = 'system'; items = @(@{ id = 'updates-pending'; status = $st[0] }) }, @{ key = 'software'; items = @(@{ id = 'app-updates'; status = $st[1] }) }) }
      $script:texts.Clear(); $r = New-Object Windows.Controls.StackPanel; Show-QacHomePage $r $mm; Read-QacPage $r
      $unk += @($script:texts | Where-Object { $_ -match '(at the last check|last time)$' })
    }
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ with = $with; none = $none; unknown = $unk; pending = [string](Get-QacItem $m 'updates-pending').status }`);
  const t = out.with.texts;
  for (const want of ['Check and update this computer', 'Start', 'Check my computer', 'Update it', 'Training', 'Scam safety', 'Password strength', 'Learn about AI', 'Your checks stay on this computer. They are never sent anywhere.']) assert.ok(t.includes(want), want + ': ' + t.join(' | '));
  assert.ok(t.some((x) => /^One button does both, in order: it checks the computer first and shows your score, then opens the updates/.test(x)), 'it says the check (and the score) come first');
  assert.ok(t.some((x) => /^Last checked (today|yesterday|\d+ days ago) . score \d+, (Great|Good|Fair|Needs work)$/.test(x)), 'step 1: when, and the score');
  assert.ok(['Updates were waiting at the last check', 'Some updates could not be checked last time', 'Nothing was waiting at the last check'].some((x) => t.includes(x)), 'step 2: how the updates stood');
  if (out.pending === 'warn' || out.pending === 'fail') assert.ok(t.includes('Updates were waiting at the last check'));
  assert.deepEqual(out.unknown, ['Some updates could not be checked last time', 'Updates were waiting at the last check'], 'never "nothing" when it could not be checked');
  for (const id of ['Btn-start', 'Btn-report', 'Btn-check', 'Tile-lessons', 'Tile-passwords', 'Tile-ai']) assert.ok(out.with.ids.includes(id), id + ': ' + out.with.ids.join(' '));
  assert.ok(t.indexOf('Check my computer') < t.indexOf('Update it'), 'checking is step 1, updating step 2');
  // Never checked: no last report to open; the steps say so.
  assert.ok(!out.none.ids.includes('Btn-report'), 'no "See the last report" before the first check');
  assert.ok(out.none.texts.includes('Not checked yet') && out.none.texts.includes('Opens after you see your score'), out.none.texts.join(' | '));
  assert.ok(out.none.ids.includes('Btn-start') && out.none.ids.includes('Btn-check'));
});

test('Overview: score sign and grade, who and when, at a glance, what changed, what needs attention and the full report, drawn from the real report model', { skip, timeout: 120000 }, () => {
  const out = withPages(lookLoad + `
    $c = @(Get-QacSampleChecks); $m = Get-QacReportModel -Checks $c -Updates @()
    $p = New-Object Windows.Controls.StackPanel
    Show-QacOverviewPage $p $m
    Read-QacPage $p
    # A part of the full report opens (keyboard or mouse) to show its items.
    $row = $null
    foreach ($ch in $p.Children) { if ($ch -is [Windows.Controls.Border] -and $ch.Child -is [Windows.Controls.StackPanel]) { foreach ($b in $ch.Child.Children) { if ($b -is [Windows.Controls.Button] -and [Windows.Automation.AutomationProperties]::GetAutomationId($b) -eq 'Section-backup') { $row = $b } } } }
    function Get-Name($el) { return [Windows.Automation.AutomationProperties]::GetName($el) }
    $before = @([string]$row.Tag.body.Visibility, (Get-Name $row))
    $row.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    $after = @([string]$row.Tag.body.Visibility, (Get-Name $row))
    # What a screen reader says for each title: its status first.
    $names = New-Object System.Collections.ArrayList
    function Read-Names($el) { if ($el -is [Windows.Controls.TextBlock] -and (Get-Name $el)) { [void]$names.Add((Get-Name $el)) }; foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-Names $ch } } }
    Read-Names $p
    $said = @(@($m.attention) + @($m.sections | ForEach-Object { $_.items }) | ForEach-Object { @{ pass = 'Good'; warn = 'Needs a look'; fail = 'To fix'; info = 'Good to know' }["$($_.status)"] + $(if ($_.status -eq 'unknown') { 'Not known' }) + ': ' + $_.title })
    # At a glance, storage: the free space and a bar of how full the drive is.
    $q = New-Object Windows.Controls.StackPanel
    Add-QacGlance $q @{ sections = @(@{ key = 'health'; items = @(@{ id = 'disk-space'; status = 'warn'; title = 'Free disk space'; detail = '14 GB free of 476 GB (3%)' }) }) }
    $script:texts.Clear(); $script:ids.Clear(); Read-QacPage $q
    $glance = @($script:texts)
    $bar = $q.Children[0].Children[3].Child.Children[3]
    $script:texts.Clear(); Read-QacPage $p
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ texts = @($script:texts); ids = @($script:ids); score = [string]$m.score; grade = [string]$m.grade; head = [string]$m.headline
      before = $before; after = $after; names = @($names); said = $said; glance = $glance; bar = ($bar -is [Windows.Controls.Grid]); barUsed = $bar.ColumnDefinitions[0].Width.Value }`);
  const t = out.texts;
  for (const want of [out.score, 'out of 100', out.head, 'Windows updates', 'Programs', 'Protection', 'Storage', 'What needs your attention', 'Full report', 'Your checks stay on this computer. They are never sent anywhere.']) assert.ok(t.includes(want), 'shows ' + want + ': ' + t.join(' | '));
  assert.ok(t.some((x) => new RegExp('^Grade ' + out.grade + ' . ' + ({ A: 'Great', B: 'Good', C: 'Fair', D: 'Needs work', F: 'Needs work' })[out.grade] + '$').test(x)), 'the grade pill: its word follows the grade');
  assert.ok(t.some((x) => /^Last checked \d+ days ago, on [A-Z][a-z]+ \d{1,2}, \d{4}$/.test(x)), 'when it was checked');
  assert.ok(t.some((x) => /^(\d+ things need|1 thing needs) your attention\. The score is held back most by this: .+\.$/.test(x)), 'how many things need attention, and what holds the score back');
  assert.ok(t.some((x) => /^(Better|Down) by \d+ since your check on [A-Z][a-z]+ \d{1,2}/.test(x) || /^The same score since/.test(x)), 'what changed since the check before');
  assert.ok(!t.includes('Your full report') && !t.some((x) => /^Held down by/.test(x)), 'the old wording is gone');
  for (const id of ['Btn-update', 'Btn-check', 'Btn-score', 'Btn-saveReport', 'Section-system', 'Section-backup']) assert.ok(out.ids.includes(id), id + ': ' + out.ids.join(' '));
  assert.deepEqual([out.before[0], out.after[0]], ['Collapsed', 'Visible'], 'a part of the report opens when pressed');
  assert.deepEqual([out.before[1], out.after[1]], ['Backups: 1 to fix, closed', 'Backups: 1 to fix, open'], 'and says so');
  assert.deepEqual(out.names, out.said, 'each title is said with its status, which only the dot shows');
  assert.ok(t.some((x) => /^What to do: Set up a backup/.test(x)), 'its items say what to do');
  assert.ok(out.glance.includes('14 GB free of 476 GB'), out.glance.join(' | '));
  assert.equal(out.glance.filter((x) => x === 'Not known yet').length, 3, 'what was not found says so');
  assert.ok(out.bar && Math.abs(out.barUsed - (1 - 14 / 476)) < 0.001, 'the bar shows how full the drive is');
});

test('History: the scores so far, then every check and update newest first, each one opens; the first is "First check", one after an update is "Check after updates"', { skip, timeout: 120000 }, () => {
  const out = withPages(lookLoad + `
    $c = @(Get-QacSampleChecks)
    $u = @(@{ startedAt = (Get-Date).AddDays(-20).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); finishedAt = (Get-Date).AddDays(-20).AddMinutes(14).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); steps = @(); programs = @(@{ name = 'Zoom'; action = 'update'; result = 'done' }) })
    $m = Get-QacReportModel -Checks $c -Updates $u
    $p = New-Object Windows.Controls.StackPanel
    Show-QacHistoryPage $p $m
    Read-QacPage $p
    $e = New-Object Windows.Controls.StackPanel; Show-QacHistoryPage $e $null
    $script:texts.Clear(); Read-QacPage $e; $empty = @($script:texts)
    # With more checks than the page keeps (the newest 100), the oldest here is not the first.
    $e = New-Object Windows.Controls.StackPanel; Show-QacHistoryPage $e $m $true
    $script:texts.Clear(); Read-QacPage $e; $cut = @($script:texts)
    # The report after Start, with updates since the check before: its card names the PDF that is saved.
    $e = New-Object Windows.Controls.StackPanel; Show-QacOverviewPage $e $m $true
    $next = New-Object System.Collections.ArrayList
    function Read-Print($el) { if ($el -is [Windows.Controls.Button] -and [Windows.Automation.AutomationProperties]::GetAutomationId($el) -eq 'Btn-printReport') { [void]$next.Add([Windows.Automation.AutomationProperties]::GetName($el)) }; foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-Print $ch } } }
    Read-Print $e
    $script:texts.Clear(); $script:ids.Clear(); Read-QacPage $p
    $rows = @($p.Children[$p.Children.Count - 1].Child.Children | ForEach-Object { [Windows.Automation.AutomationProperties]::GetName($_) })
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ texts = @($script:texts); ids = @($script:ids); rows = $rows; empty = $empty; cut = $cut; next = $next; hist = @($m.history | ForEach-Object { @{ kind = $_.kind; at = $_.at; score = $_.score; summary = $_.summary; when = (Format-QacWhen $_.at) } }) }`);
  const t = out.texts;
  const checks = out.hist.filter((h) => h.kind === 'check');
  assert.ok(checks.length >= 2 && out.hist.some((h) => h.kind !== 'check'), 'two checks and an update: ' + JSON.stringify(out.hist));
  assert.deepEqual(out.next, ['Save update results (PDF)']);
  assert.ok(t.includes('History') && t.includes('Your score so far'));
  const d = checks[0].score - checks[checks.length - 1].score;
  assert.ok(t.includes((d > 0 ? 'Up ' : 'Down ') + Math.abs(d) + (Math.abs(d) === 1 ? ' point' : ' points') + ' since this app was set up'), t.join(' | '));
  assert.ok(t.includes('First check') && t.includes('Check after updates') && t.includes('Updates'), t.join(' | '));
  assert.ok(t.includes((d > 0 ? '+' : '-') + Math.abs(d)), 'the change since the check before');
  assert.deepEqual(out.ids.filter((x) => x.startsWith('History-')), out.hist.map((h) => 'History-' + h.at), 'each check and update opens, newest first');
  assert.ok(checks.every((h) => h.summary));
  assert.deepEqual(out.rows.map((x) => x.replace(/^[A-Za-z ]+, /, '')), out.hist.map((h) => [h.when].concat(h.kind === 'check' ? 'score ' + h.score : [], h.summary).join(', ')), 'a screen reader is told all that a line shows');
  assert.ok(out.empty.includes('Nothing here yet'), 'with nothing saved yet');
  assert.ok(out.cut.includes('Your last ' + checks.length + ' checks and the updates on this computer, newest first. Open a check to see its full report.'), out.cut.join(' | '));
  assert.ok(!out.cut.includes('First check') && out.cut.some((x) => /^(Up|Down) \d+ points? since your check on [A-Z][a-z]+ \d{1,2}/.test(x)), 'nothing here says it is the first: ' + out.cut.join(' | '));
});

// An update run opens from History, as on the Mac: before, it could not be opened at all. Words about that moment
// only (as UpdateCore.ps1 writes them) are not repeated later; a choice made after the run was never part of it.
const MOMENT = [['drivers', 'attention', 'Firmware update status is uncertain. Do not restart or turn off this PC. The update tool is still working.'], ['win11', 'started', 'Windows 11 setup is open in its own window. Follow it to the end: it can take an hour or more, and the PC restarts during it.'], ['win11', 'attention', 'Not started: a firmware update may still be finishing. Leave this PC on for at least an hour, restart it, then start the upgrade again.']];
test('History: an update run says what was done, program by program, what could not be finished, and has the technical log while it is kept', { skip, timeout: 120000 }, () => {
  const out = withPages(lookLoad + `
    function Read-Run($run, [string]$log, [string]$at = '2026-12-10T20:50:00Z') { $p = New-Object Windows.Controls.StackPanel; Show-QacRunDetail $p @{ kind = 'update'; at = $at; summary = 'Removed 2 programs' } $run $log; $script:texts.Clear(); $script:ids.Clear(); Read-QacPage $p
      $links = @($p.Children | Where-Object { $_ -is [Windows.Controls.TextBlock] } | ForEach-Object { $_.Inlines } | Where-Object { $_ -is [Windows.Documents.Hyperlink] } | ForEach-Object { $_.Inlines.FirstInline.Text })
      $marks = @(foreach ($c in $p.Children) { if ($c -is [Windows.Controls.Border]) { foreach ($l in $c.Child.Children) { foreach ($x in @($l.Child.Children[0], $l.Child.Children[1].Children[0])) { [Windows.Automation.AutomationProperties]::GetName($x) } } } })
      return @{ texts = @($script:texts | Where-Object { $_ }); ids = @($script:ids); links = $links; marks = $marks } }
    $run = (Read-QacJsonFile '${path.join(ROOT, 'test', 'fixtures', 'samples', 'windows10-update.json')}').runs[0]
    $moment = @{ steps = @(foreach ($x in ('${JSON.stringify(MOMENT)}' | ConvertFrom-Json)) { @{ key = $x[0]; state = $x[1]; message = $x[2] } })
      programs = @(@{ name = 'Git'; action = 'ignore'; result = 'done'; message = '' }, @{ name = 'VLC'; action = 'keep'; result = 'done'; message = '' }, @{ name = 'Skype'; action = 'ignore'; result = 'done'; message = 'Ignored: not suggested again' }) }
    $worded = @{ steps = @(@{ key = 'windows-updates'; state = 'done'; message = 'Bypassed - Windows found no updates for this PC.'; words = 'Windows found no updates for this PC.' }, @{ key = 'drivers'; state = 'attention'; message = '${MOMENT[0][2]}'; words = 'A firmware update may still be finishing.' }); programs = @() }
    ConvertTo-Json -Compress -Depth 5 -InputObject @{ worded = (Read-Run $worded ''); later = (Read-Run $moment ''); sooner = (Read-Run $moment '' (Get-Date).AddHours(-2).ToString('o')); all = (Read-Run $run 'C:\\x.log'); nothing = (Read-Run @{ steps = @(); programs = @() } ''); failed = (Read-Run @{ steps = @(@{ key = 'drivers'; state = 'failed' }, @{ key = 'office'; state = 'attention'; message = 'Stopped.' }); programs = @(@{ name = 'Zoom'; result = 'skipped'; message = 'Left out: it is open' }) } '') }`);
  const run = JSON.parse(fs.readFileSync(path.join(ROOT, 'test', 'fixtures', 'samples', 'windows10-update.json'), 'utf8')).runs[0];
  const t = out.all.texts;
  assert.deepEqual(out.all.ids, ['Btn-history'], 'the way back');
  assert.deepEqual(t.slice(0, 2), ['Back to History', 'Updates']);
  assert.match(t[2], /^December 1\d, 2026, \d{1,2}:\d\d [AP]M . Removed 2 programs$/, t[2]);
  const steps = { 'restore-point': 'Restore point', office: 'Microsoft Office', 'windows-updates': 'Windows updates' };
  assert.deepEqual(t.slice(3), ['What was done', ...run.programs.flatMap((p) => [p.name, p.message]), ...run.steps.flatMap((s) => [steps[s.key], s.message]), 'Restart', 'The computer needed a restart to finish.']);
  assert.deepEqual([out.all.links, out.nothing.links], [['Technical log'], []]);
  assert.match(fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8'), /'notepad\.exe'\)\), [^\r\n]+\r?\n\s+\$start\.UseShellExecute = \$false/, 'in Notepad, started directly: never by Windows\' file types, which any program can change');
  assert.deepEqual(out.nothing.texts.slice(4), ['Nothing was changed in this update.']);
  assert.deepEqual(out.worded.texts.slice(4), ['Windows updates', 'Windows found no updates for this PC.', 'Drivers', 'A firmware update may not have finished.'], 'the words the end page showed, not the script\'s own');
  assert.deepEqual(out.failed.texts.slice(4), ['Zoom', 'Left out: it is open', 'Drivers', 'It could not be finished.', 'Microsoft Office', 'Stopped.']);
  assert.deepEqual(out.sooner.texts.slice(4), ['Skype', 'Ignored: not suggested again', 'Drivers', MOMENT[0][2], 'Windows 11', MOMENT[1][2], 'Windows 11', MOMENT[2][2]], 'soon after, the words stay: a firmware update may still be going on');
  assert.deepEqual(out.later.texts.slice(4), ['Skype', 'Ignored: not suggested again', 'Drivers', 'A firmware update may not have finished.', 'Windows 11', 'Windows 11 setup was opened.', 'Windows 11', 'Not started: a firmware update may not have finished.']);
  const core = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1'), 'utf8');
  for (const m of MOMENT) assert.ok(core.includes("'" + m[2] + "'"), 'the updates still say: ' + m[2]);
  // The dot, and the same said with the title: one that was stopped needs a look too.
  assert.deepEqual(out.failed.marks, ['Good to know', 'Good to know: Zoom', 'Needs attention', 'Needs a look: Drivers', 'Needs attention', 'Needs a look: Microsoft Office']);
  assert.deepEqual(out.all.marks.slice(0, 6), ['Good', 'Good: Ask Toolbar', 'Good', 'Good: CCleaner', 'Needs attention', 'Needs a look: Dell SupportAssist']);
});

// The updates themselves offer no restart in that hour (Test-FirmwareHold in UpdateCore.ps1). The report goes by the
// same saved run, so also after the app was closed.
test('within an hour of a firmware update that may still be finishing, no advice in a report says to restart; later, or once Windows has started since, it does', { skip }, () => {
  const core = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1'), 'utf8');
  const words = /\$FirmwareHoldWords = '([^']+)'/.exec(core)[1];
  // All the advice there is for Windows that names a restart, and one that does not.
  const advice = [];
  (function add(x) { if (typeof x === 'string') advice.push(x); else for (const k of Object.keys(x)) if (!/^mac/.test(k)) add(x[k]); })(require('../apps/core/app/kb.js').qacActions);
  const restart = advice.filter((x) => /\brestart/i.test(x)), other = advice.find((x) => !/\brestart/i.test(x));
  assert.ok(restart.length >= 3, restart.join(' | '));
  const run = (minutes, message) => ({ finishedAt: new Date(Date.now() - minutes * 60000).toISOString().replace(/\.\d+Z$/, 'Z'), steps: [{ key: 'restore-point', state: 'done', message: '' }, { key: 'drivers', state: 'attention', message: message || MOMENT[0][2] }] });
  const day = 1440;
  const cases = [
    ['ended 50 minutes ago', [run(3 * day), run(50)], day, true],
    ['another run came after it', [run(30), run(5, 'Installed 2 drivers.')], day, true],
    ['the clock was set back a little since', [run(-3)], day, true],
    ['ended 61 minutes ago', [run(61)], day, false],
    ['Windows started since', [run(10)], 5, false],
    ['saved while the clock was a year ahead', [run(-365 * day)], day, false],
    ['another run', [run(10, 'Installed 2 drivers.')], day, false],
    ['no run', [], day, false]
  ];
  const out = helpers(`function Get-CimInstance { return @{ LastBootUpTime = (Get-Date).AddMinutes(-$script:up) } }
    $in = (Get-QacJson).DeserializeObject('${JSON.stringify({ advice: restart.concat(other), cases }).replace(/'/g, "''")}')
    function New-Lines { return @($in.advice | ForEach-Object { @{ action = $_ } }) }
    $r = @(foreach ($c in $in.cases) { $script:up = $c[2]; $m = @{ attention = @(New-Lines); sections = @(@{ items = @(New-Lines) }, @{ items = @(@{ action = '' }) }); optional = @(New-Lines) }
      Hide-QacRestart $m $c[1]; @{ lines = @($m.attention + $m.sections[0].items | ForEach-Object { $_.action }); empty = $m.sections[1].items[0].action; optional = @($m.optional | ForEach-Object { $_.action }) } })
    Hide-QacRestart $null $in.cases[0][1]
    ConvertTo-Json -Compress -Depth 5 -InputObject $r`);
  cases.forEach(([name, , , held], i) => {
    const lines = held ? restart.map(() => words).concat(other) : restart.concat(other);
    assert.deepEqual(out[i], { lines: lines.concat(lines), empty: '', optional: held ? restart.map(() => '').concat(other) : lines }, name);
  });
});

// "How the score works" (the small button under the score): each number and claim in it is tried on the engine.
test('How the score works: what its words say is what the engine does', { skip, timeout: 120000 }, () => {
  const out = withPages(`
    function Get-Pct([hashtable]$n) { $i = 0; $l = @(foreach ($k in $n.Keys) { for ($j = 0; $j -lt $n[$k]; $j++) { @{ id = "t$((++$i))"; status = $k } } }); return (QacScore $l) }
    $grades = [ordered]@{}; for ($n = 0; $n -le 100; $n++) { $grades["$n"] = (Get-Pct @{ pass = $n; fail = 100 - $n }).grade }
    $good = @(1..60 | ForEach-Object { @{ id = "t$_"; status = 'pass' } })
    $limits = @(foreach ($b in @{ id = 'os-support'; status = 'fail'; level = 'no' }, @{ id = 'antivirus'; status = 'fail' }, @{ id = 'disk-health'; status = 'fail' }) { (QacScore ($good + $b)).pct })
    ConvertTo-Json -Compress -InputObject @{ words = $script:QacScoreWords; grades = $grades; limits = $limits
      half = (Get-Pct @{ pass = 1; warn = 1 }).pct; nothing = (Get-Pct @{ pass = 1; fail = 1 }).pct; never = (Get-Pct @{ pass = 1; info = 4; unknown = 4 }).pct; optional = (QacScore @(@{ id = 'encryption'; status = 'warn' }, @{ id = 't'; status = 'pass' })).pct
      most = @($script:QacWEIGHTS.GetEnumerator() | Sort-Object { -$_.Value } | Select-Object -First 3 | ForEach-Object { $_.Key } | Sort-Object); rest = ($script:QacWEIGHTS.GetEnumerator() | Sort-Object { -$_.Value } | Select-Object -Skip 3 -First 1).Value }`);
  const ranges = [...out.words[2].matchAll(/([A-F]): (\d+) to (\d+)\./g)].map((m) => [m[1], Number(m[2]), Number(m[3])]);
  const below = Number(out.words[2].match(/F: below (\d+)\.$/)[1]);
  assert.equal(ranges.length, 4);
  for (let n = 0; n <= 100; n++) assert.equal(out.grades[n], n < below ? 'F' : ranges.find((r) => n >= r[1] && n <= r[2])[0], String(n));
  assert.match(out.words[1], /good counts in full, needs a look counts half, and to fix counts nothing\. Security updates, virus protection and a healthy drive count most, and a serious problem with one of them keeps the score low until it is fixed\. Optional steps, and things that are only good to know, never count\./);
  assert.deepEqual([out.half, out.nothing, out.never, out.optional], [75, 50, 100, 100]);
  assert.deepEqual(out.most, ['antivirus', 'disk-health', 'os-support']);
  assert.ok(out.rest < 4, 'the others count less');
  for (const l of out.limits) assert.ok(l < below, 'one serious problem and all the rest good: ' + l);
});

test('programs to look at: the version is said once, and the reason is whole sentences', { skip, timeout: 120000 }, () => {
  const names = [['Driver Booster 9', '9.1.0', 'Driver Booster 9'], ['WinRAR 6.02 (64-bit)', '6.02.0', 'WinRAR 6.02 (64-bit)'], ['Java 8 Update 202', '8.0.2020.8', 'Java 8 Update 202'], ['CCleaner', '5.80', 'CCleaner 5.80'], ['7-Zip', '19.00', '7-Zip 19.00'], ['Office 365', '16.0.1', 'Office 365 16.0.1'], ['Tool', '', 'Tool']];
  const why = [['remove', 'slows the computer down', 'Consider removing it. Slows the computer down.'], ['ask', 'It may show ads.', 'Check that you want it. It may show ads.'], ['update', '', 'Update it.'], ['', 'an old version', 'An old version.'], ['', '', '']];
  const out = withPages(`ConvertTo-Json -Compress -InputObject @{
    names = @(foreach ($x in ('${JSON.stringify(names)}' | ConvertFrom-Json)) { Get-QacProgramName @{ name = $x[0]; version = $x[1] } })
    why = @(foreach ($x in ('${JSON.stringify(why)}' | ConvertFrom-Json)) { Get-QacProgramWhy @{ verdict = $x[0]; why = $x[1] } }) }`);
  assert.deepEqual(out.names, names.map((n) => n[2]));
  assert.deepEqual(out.why, why.map((w) => w[2]));
});

// In the smallest window (the pages have about 550 for a card there), nothing is cut off or squeezed.
test('a narrow page: the counts of a report part go under its name, the last scores under their words, the tiles keep their words beside the icon, and buttons under each other have a gap', { skip, timeout: 120000 }, () => {
  const out = withPages(lookLoad + `
    function Lay($el, [double]$w) { $h = New-Object Windows.Controls.Border; $h.Width = $w; $h.Child = $el; foreach ($k in 1, 2) { $h.Measure((New-Object Windows.Size $w, 9999)); $h.Arrange((New-Object Windows.Rect 0, 0, $w, $h.DesiredSize.Height)); $h.UpdateLayout() }; return $h }
    function Get-Els($el, $type) { if ($el -is $type) { $el }; foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Get-Els $ch $type } } }
    function Get-Box($el, $in) { $at = $el.TranslatePoint((New-Object Windows.Point 0, 0), $in); return @($at.X, $at.Y, ($at.X + $el.ActualWidth), ($at.Y + $el.ActualHeight)) }
    $items = @(foreach ($s in 'pass', 'warn', 'fail', 'info', 'unknown') { @{ id = $s; status = $s; title = 'T'; detail = ''; explain = ''; action = '' } })
    $r = [ordered]@{ rows = @(); tiles = @(); scores = @() }
    # History's card in the smallest window, in the window as it opens, and in a large one (with a scroll bar).
    $five = @(foreach ($i in 0..4) { @{ at = (Get-Date).AddDays(-30 * $i - 1).ToString('o'); score = 11 + 12 * $i } })
    foreach ($w in 534, 820, 1000) {
      $q = New-Object Windows.Controls.StackPanel; Add-QacScoreSoFar $q $five; $h = Lay $q $w
      $r.scores += @{ w = $w; els = @(Get-Els $q ([Windows.Controls.TextBlock]) | ForEach-Object { $x = $_.TransformToAncestor($h).TransformBounds((New-Object Windows.Rect 0, 0, $_.ActualWidth, $_.ActualHeight)); @{ text = $_.Text; box = @($x.Left, $x.Top, $x.Right, $x.Bottom); scale = $x.Height / $_.ActualHeight; lines = [Math]::Round($_.ActualHeight / 20) } }) }
    }
    foreach ($w in 550, 900) {
      $row = @(New-QacReportRow @{ key = 'access'; title = 'Accounts and access'; items = $items } $true)[0]
      $h = Lay $row $w
      $words = @(Get-Els $row.Content ([Windows.Controls.TextBlock]))
      Set-QacRowOpen $row $true
      $expanded = Lay $row.Tag.body $w
      $child = @(Get-Els $row.Tag.body ([Windows.Controls.TextBlock]))[0]
      $r.rows += @{ child = (Get-Box $child $expanded); w = $w; name = (Get-Box $words[0] $h); nameLines = [Math]::Round($words[0].ActualHeight / 21); pills = @($words | Select-Object -Skip 2 | ForEach-Object { , (Get-Box $_ $h) }) }
    }
    $m = @{ sections = @(@{ key = 'security'; items = @(@{ id = 'antivirus'; status = 'warn'; title = 'Virus protection is out of date' }) }, @{ key = 'health'; items = @(@{ id = 'disk-space'; status = 'warn'; title = 'Free disk space'; detail = '14 GB free of 476 GB (3%)' }) }) }
    foreach ($w in 560, 700, 780, 900) {
      $q = New-Object Windows.Controls.StackPanel; Add-QacGlance $q $m; $h = Lay $q $w
      foreach ($t in $q.Children[0].Children) { foreach ($b in (Get-Els $t.Child ([Windows.Controls.TextBlock]))) { if ('Needs a look', 'Not known' -contains $b.Text) { $x = Get-Box $b $t; $r.tiles += @{ w = $w; right = $x[2]; tile = $t.ActualWidth; lines = [Math]::Round($b.ActualHeight / 17) } } } }
    }
    $p = New-Object Windows.Controls.StackPanel; Add-QacHero $p (Get-QacReportModel -Checks @(Get-QacSampleChecks) -Updates @()) $true; $h = Lay $p 470
    $b = @(Get-Els $p ([Windows.Controls.Button]) | Where-Object { [Windows.Automation.AutomationProperties]::GetAutomationId($_) -match 'update|check' } | ForEach-Object { , (Get-Box $_ $h) })
    $r.gap = @(($b[1][1] - $b[0][3]), ($b[1][0] - $b[0][2]))
    ConvertTo-Json -Compress -Depth 5 -InputObject $r`);
  const [small, wide] = out.rows;
  assert.deepEqual([small.nameLines, wide.nameLines], [1, 1], 'the name is on one line');
  for (const row of out.rows) {
    assert.ok(row.child[0] >= row.name[0] + 24 && row.child[0] <= row.name[0] + 36, JSON.stringify(row));
    assert.ok(row.child[2] <= row.w - 20, 'child stays inside the card');
  }
  assert.equal(small.pills.length, 5);
  for (const o of out.rows) for (const p of o.pills) assert.ok(p[0] >= 0 && p[2] <= o.w, 'every count is inside: ' + JSON.stringify(o));
  for (const p of small.pills) assert.ok(p[1] >= small.name[3], 'under the name');
  assert.ok(wide.pills[0][0] > wide.name[2] - 1 && wide.pills[0][1] < wide.name[3] + 30, 'at its right, with room: ' + JSON.stringify(wide));
  for (const { w, els: [head, note, ...signs] } of out.scores) {
    assert.deepEqual([head.text, note.text, note.lines, signs.length], ['Your score so far', 'Down 48 points since this app was set up', 1, 10], 'the words, on one line, then five scores and their days');
    for (const e of signs) assert.ok(e.scale > 0.95 && e.box[0] >= 28 && e.box[2] <= w - 28, w + ': a score is not made smaller, and is inside: ' + JSON.stringify(e));
    if (w < 600) assert.ok(signs[0].box[1] > note.box[3], 'narrow: under the words');
    else assert.ok(signs[0].box[0] > note.box[2] && signs[0].box[1] < note.box[3], w + ': at their right');
  }
  assert.ok(out.tiles.length >= 12);
  for (const t of out.tiles) assert.ok(t.right <= t.tile - 8, 'the words are inside the tile: ' + JSON.stringify(t));
  assert.ok(out.gap[0] >= 8 || out.gap[1] >= 8, 'a gap between the buttons: ' + out.gap);
});

// On Windows 11 a bold word in the window's font changes the spacing of the rest of its line: the label
// has a font of its own (New-QacLabelRun), in the "What to do" box and in the full report.
test('"What to do:": the words after the bold label are spaced as in any other text', { skip, timeout: 120000 }, () => {
  const out = withPages(lookLoad + `
    $inf = New-Object Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)
    function New-T([double]$Size) { $t = New-Object Windows.Controls.TextBlock; $t.FontFamily = 'Segoe UI Variable Text, Segoe UI'; $t.FontSize = $Size; return $t }
    function Get-Wide($t) { $t.Measure($inf); return $t.DesiredSize.Width }
    $text = 'The extended security fixes end on the date shown: move to a newer version before then.'
    $box = New-QacWhatToDo $text
    $part = @(New-QacReportRow @{ key = 'system'; title = 'System'; items = @(@{ id = 'x'; status = 'fail'; title = 'T'; detail = ''; explain = ''; action = $text }) } $true)[1]
    $all = @($box.Child, @($part.Children[0].Child.Children[1].Children)[1])
    ConvertTo-Json -Compress -InputObject @(foreach ($t in $all) {
      $label = New-T $t.FontSize; $label.Inlines.Add((New-QacLabelRun 'What to do:')); $words = New-T $t.FontSize; $words.Text = $text
      $said = -join @($t.Inlines | ForEach-Object { $_.Text }); $t.FontFamily = $words.FontFamily
      @{ said = $said; together = (Get-Wide $t); apart = (Get-Wide $label) + (Get-Wide $words) } })`);
  assert.equal(out.length, 2);
  for (const o of out) {
    assert.match(o.said, /^What to do: The extended/);
    assert.ok(Math.abs(o.together - o.apart) < 1, 'as wide together as apart: ' + JSON.stringify(o));
  }
});

test('the window: how long a check has run, in words, and the computer\'s own words last in what went wrong', { skip, timeout: 60000 }, () => {
  const out = helpers('$null = 0' + appFns(['Format-QacElapsed', 'Add-QacDetails']) + `
    ConvertTo-Json -Compress -InputObject @{ time = @(foreach ($s in 0.4, 1, 59, 60, 61, 72, 120, 3725) { Format-QacElapsed ([TimeSpan]::FromSeconds($s)) })
      none = (Add-QacDetails 'Try again.' ' '); one = (Add-QacDetails 'Try again.' "It   broke.\`r\`nTwice."); long = (Add-QacDetails '' ('x' * 400)).Length }`);
  assert.deepEqual(out.time, ['', '1 second', '59 seconds', '1 minute', '1 minute 1 second', '1 minute 12 seconds', '2 minutes', '62 minutes 5 seconds']);
  assert.equal(out.none, 'Try again.');
  assert.equal(out.one, 'Try again.\n\nTechnical details: It broke. Twice.');
  assert.equal(out.long, '\n\nTechnical details: '.length + 303, 'a long one is cut');
  // No message in the window has them anywhere else.
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.doesNotMatch(app, /' ?\(' ?\+ ?\(?\$(_\.Exception|why|err|Why|r\.error)/);
  for (const l of app.split(/\r?\n/)) if (/Exception\.Message|\$r\.error|\$c\.fatal\b.*Show|\$why\b.*Show/.test(l) && /Show-/.test(l)) assert.match(l, /Add-QacDetails|Show-UpdatesFailed/, l.trim());
});

// The model's titles for checks that are not fine are whole problem statements ("Firewall is off"):
// the page builds sentences that read right with them, and never says "on" for what was not read.
test('report words: a problem title is a whole sentence (tile, what changed, attention), a detail that only repeats it is left out, and nothing unread is called "on"', { skip, timeout: 120000 }, () => {
  const out = withPages(lookLoad + `
    function Get-GlanceTexts($Model) { $q = New-Object Windows.Controls.StackPanel; Add-QacGlance $q $Model; $script:texts.Clear(); Read-QacPage $q; return @($script:texts) }
    function New-M($items) { @{ sections = @(@{ key = 'protection'; items = @($items) }) } }
    $bad = Get-GlanceTexts (New-M @(@{ id = 'antivirus'; status = 'warn'; title = 'Malware protection is out of date'; detail = 'Out of date' }, @{ id = 'firewall'; status = 'pass'; title = 'Firewall'; detail = 'On' }))
    $fwOff = Get-GlanceTexts (New-M @(@{ id = 'antivirus'; status = 'pass'; title = 'Antivirus'; detail = 'On' }, @{ id = 'firewall'; status = 'fail'; title = 'Firewall is off'; detail = 'Off' }))
    $unread = Get-GlanceTexts (New-M @(@{ id = 'antivirus'; status = 'pass'; title = 'Antivirus'; detail = 'On' }, @{ id = 'firewall'; status = 'unknown'; title = 'Firewall'; detail = '' }))
    $none = Get-GlanceTexts (New-M @(@{ id = 'antivirus'; status = 'unknown'; title = 'Antivirus'; detail = '' }, @{ id = 'firewall'; status = 'unknown'; title = 'Firewall'; detail = '' }))
    $good = Get-GlanceTexts (New-M @(@{ id = 'antivirus'; status = 'pass'; title = 'Antivirus'; detail = 'On' }, @{ id = 'firewall'; status = 'pass'; title = 'Firewall'; detail = 'On' }))
    $upd = Get-GlanceTexts @{ sections = @(@{ key = 'system'; items = @(@{ id = 'os-support'; status = 'pass'; title = 'Windows support' }, @{ id = 'updates-pending'; status = 'unknown'; title = 'Waiting updates' }) }) }
    $disk = Get-GlanceTexts @{ sections = @(@{ key = 'health'; items = @(@{ id = 'disk-space'; status = 'pass'; title = 'Free disk space'; detail = '412 GB free of 500 GB (82%)' }, @{ id = 'disk-health'; status = 'unknown'; title = 'Drive health' }) }) }
    # What changed: new problems and what an update run did.
    $ch = @{ from = '2026-11-15T10:00:00Z'; afterUpdate = $true; scoreBefore = 49; scoreAfter = 59; fixed = @('Firewall'); newProblems = @('No backup found')
      updated = @('Removed Ask Toolbar', 'Removed CCleaner', 'Updated Zoom Workplace', 'Made a restore point', 'Updated Microsoft Office', 'Installed Windows updates', 'Updated Spotify') }
    $p = New-Object Windows.Controls.StackPanel; Add-QacChanges $p @{ changes = $ch }
    $script:texts.Clear(); Read-QacPage $p; $many = @($script:texts)
    $ch.updated = @('Removed MacKeeper'); $p = New-Object Windows.Controls.StackPanel; Add-QacChanges $p @{ changes = $ch }
    $script:texts.Clear(); Read-QacPage $p; $one = @($script:texts)
    $ch.updated = @('Updated Zoom', 'Updated Spotify', 'Updated drivers', 'Installed Windows updates'); $p = New-Object Windows.Controls.StackPanel; Add-QacChanges $p @{ changes = $ch }
    $script:texts.Clear(); Read-QacPage $p; $four = @($script:texts)
    # The attention card (and the saved report, by the same Get-QacTexts): the heading, then what was found only when it adds something.
    $att = @(@{ id = 'backup'; status = 'fail'; title = 'No backup found'; detail = 'No backup found'; explain = 'A copy of the files kept somewhere else.'; action = 'Set up a backup.' },
             @{ id = 'firewall'; status = 'fail'; title = 'Firewall is off'; detail = 'Off'; explain = 'Blocks unwanted connections.'; action = 'Turn it on.' },
             @{ id = 'antivirus'; status = 'warn'; title = 'Malware protection is out of date'; detail = 'Microsoft Defender is on, but its virus list is out of date'; explain = 'Watches for viruses.'; action = 'Let it update.' })
    $p = New-Object Windows.Controls.StackPanel; Add-QacAttention $p @{ attention = $att }
    $script:texts.Clear(); Read-QacPage $p; $cards = @($script:texts)
    $keep = Get-QacTexts @{ title = 'Firewall'; detail = 'On'; explain = 'Blocks unwanted connections.' }
    $more = Get-QacTexts @{ title = 'Windows version'; detail = 'Windows version 22H2 is still supported'; explain = '' }
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ bad = $bad; fwOff = $fwOff; unread = $unread; none = $none; good = $good; upd = $upd; disk = $disk; many = $many; one = $one; four = $four; cards = $cards; keep = $keep; more = $more }`);
  const all = [].concat(out.bad, out.fwOff, out.unread, out.none, out.good, out.upd, out.disk, out.many, out.one, out.four, out.cards);
  assert.ok(!all.some((x) => /needs a look/i.test(x) && x !== 'Needs a look'), 'no "<problem> needs a look": ' + all.join(' | '));
  assert.ok(out.bad.includes('Malware protection is out of date'), out.bad.join(' | '));
  assert.ok(out.fwOff.includes('Firewall is off'), out.fwOff.join(' | '));
  assert.ok(out.unread.includes('Antivirus on. The firewall could not be checked') && !out.unread.includes('Antivirus and firewall on'), out.unread.join(' | '));
  assert.ok(out.none.includes('Could not be checked'), out.none.join(' | '));
  assert.ok(out.good.includes('Antivirus and firewall on'), out.good.join(' | '));
  assert.ok(out.upd.includes('Could not check everything') && !out.upd.includes('Up to date'), 'waiting updates not read: not "Up to date": ' + out.upd.join(' | '));
  assert.ok(out.disk.includes('412 GB free of 500 GB'), 'the free space read is still shown: ' + out.disk.join(' | '));
  assert.ok(out.many.includes('New: No backup found'), 'a new problem reads "New: <heading>": ' + out.many.join(' | '));
  // (The Office step is a step, not a program: "Updated Microsoft Office" is listed on its own.)
  for (const want of ['2 programs updated', '2 programs removed', 'Made a restore point', 'Updated Microsoft Office', 'Installed Windows updates']) assert.ok(out.many.includes(want), want + ': ' + out.many.join(' | '));
  assert.ok(!out.many.some((x) => /^7 /.test(x)), 'only programs are counted as programs');
  assert.ok(out.one.includes('Removed MacKeeper') && !out.one.some((x) => / updated$/.test(x) && /^Removed/.test(x)), out.one.join(' | '));
  assert.ok(out.four.includes('2 programs updated') && out.four.includes('Updated drivers') && out.four.includes('Installed Windows updates'), out.four.join(' | '));
  assert.equal(out.cards.filter((x) => x === 'No backup found').length, 1, 'the heading is not repeated under itself: ' + out.cards.join(' | '));
  assert.ok(!out.cards.includes('Off'), '"Off" under "Firewall is off" adds nothing');
  assert.ok(out.cards.includes('Microsoft Defender is on, but its virus list is out of date'), 'a detail that says more is kept');
  assert.equal(out.keep.detail, 'On', 'a fine check keeps what was found ("Firewall": "On")');
  assert.equal(out.more.detail, 'Windows version 22H2 is still supported', 'a detail with more than the heading is kept');
});

// The pages never say something the report's list contradicts. Each "at a glance" tile takes in its
// whole part of the report: its chip is the worst status there, its words name that problem (never
// the good words while a problem is listed), and any other problem in it is named too. The hero's
// count is the list's count; Home's step 2 says what the report says.
test('pages agree with the report: tiles take in their whole part, the hero counts the list, Home\'s step 2 follows the report', { skip, timeout: 150000 }, () => {
  const sysIds = ['os-support', 'updates-pending', 'updates-recent', 'updates-auto', 'reboot', 'os-latest', 'activation'];
  const secIds = ['antivirus', 'firewall', 'smartscreen', 'uac', 'secure-boot', 'tpm', 'smb1', 'defender-extras'];
  // Cases: each item alone at warn and at fail, and two problems at once (the one named second must still show).
  const cases = [];
  for (const [key, ids] of [['system', sysIds], ['security', secIds]]) {
    for (const id of ids) for (const st of ['warn', 'fail']) cases.push({ key, items: ids.map((i) => ({ id: i, status: i === id ? st : 'pass' })) });
    cases.push({ key, items: ids.map((i, n) => ({ id: i, status: n === 0 ? 'fail' : n === 1 ? 'warn' : n === 4 ? 'warn' : 'pass' })) });
    cases.push({ key, items: ids.map((i) => ({ id: i, status: 'pass' })) });
  }
  for (const c of cases) for (const it of c.items) {
    it.title = it.status === 'pass' ? 'Check ' + it.id : 'Problem with ' + it.id;
    it.detail = it.id === 'updates-pending' && it.status !== 'pass' ? '3 updates waiting' : 'detail';
  }
  const storage = [];
  for (const sp of ['pass', 'warn', 'fail', 'unknown']) for (const dh of ['pass', 'warn', 'fail', 'unknown', null]) {
    const items = [{ id: 'disk-space', status: sp, title: sp === 'pass' ? 'Free disk space' : 'Low on disk space', detail: sp === 'unknown' ? '' : '40 GB free of 500 GB (8%)' }];
    if (dh) items.push({ id: 'disk-health', status: dh, title: dh === 'pass' || dh === 'unknown' ? 'Drive health' : 'Drive may be failing', detail: '' });
    storage.push(items);
  }
  const out = withPages(lookLoad + `
    function Get-Tiles($Model) {
      $q = New-Object Windows.Controls.StackPanel; Add-QacGlance $q $Model
      $all = @(); foreach ($c in $q.Children[0].Children) { $script:texts.Clear(); Read-QacPage $c; $all += ,@($script:texts) }
      return ,$all
    }
    $cases = $env:QAC_T_CASES | ConvertFrom-Json
    $tiles = @(); foreach ($c in $cases) { $tiles += ,@{ key = $c.key; tiles = (Get-Tiles @{ sections = @(@{ key = $c.key; items = @($c.items) }) }) } }
    $storage = $env:QAC_T_STORAGE | ConvertFrom-Json
    $disk = @(); foreach ($s in $storage) { $q = New-Object Windows.Controls.StackPanel; Add-QacGlance $q @{ sections = @(@{ key = 'health'; items = @($s) }) }; $script:texts.Clear(); Read-QacPage $q.Children[0].Children[3]; $disk += ,@{ texts = @($script:texts); bar = ($q.Children[0].Children[3].Child.Children | Where-Object { $_ -is [Windows.Controls.Grid] -and $_.Height -eq 6 }).Count } }
    # The hero: its count is the attention list's, with the Mac app's words.
    $hero = @()
    foreach ($n in 0, 1, 3) {
      $att = @(1..3 | Select-Object -First $n | ForEach-Object { @{ id = "x$_"; status = 'warn'; title = "Thing $_"; detail = ''; explain = ''; action = '' } })
      $held = @(@('Thing 1', 'Thing 2') | Select-Object -First ([Math]::Min($n, 2)))
      $p = New-Object Windows.Controls.StackPanel; Add-QacHero $p @{ score = 70; grade = 'C'; headline = 'h'; lastChecked = '2026-12-13T10:00:00Z'; attention = $att; heldDownBy = $held } $false
      $script:texts.Clear(); Read-QacPage $p; $hero += ,@($script:texts | Where-Object { $_ -match 'attention' })
    }
    $c = @(Get-QacSampleChecks); $m = Get-QacReportModel -Checks $c -Updates @()
    $p = New-Object Windows.Controls.StackPanel; Show-QacOverviewPage $p $m
    $script:texts.Clear(); Read-QacPage $p; $real = @($script:texts)
    # Home's step 2.
    # (Program updates were looked for: without a Program updates item they were not.)
    function New-H($items, $flagged) { @{ score = 80; grade = 'B'; lastChecked = '2026-12-13T10:00:00Z'; sections = @(@{ key = 'all'; items = @(@($items) + @(@{ id = 'app-updates'; status = 'pass'; detail = 'All up to date' })) }); programs = @{ flagged = @($flagged) } } }
    $frozen = @{ id = 'browsers'; status = 'warn'; variant = 'frozen'; title = 'A web browser can no longer be updated'; detail = 'Firefox 115.0 (no longer updated)' }
    $outdated = @{ id = 'browsers'; status = 'warn'; title = 'A web browser is out of date'; detail = 'Chrome 120.0 (update available)' }
    $old = @{ id = 'old-software'; status = 'fail'; title = 'Outdated, unsafe software found'; detail = 'WinRAR 5.0' }
    $steps = [ordered]@{
      frozen = Get-QacUpdatesStep (New-H @($frozen) @())
      outdatedBrowser = Get-QacUpdatesStep (New-H @($outdated) @())
      restart = Get-QacUpdatesStep (New-H @(@{ id = 'reboot'; status = 'warn'; title = 'A restart is needed to finish updates' }, @{ id = 'updates-pending'; status = 'pass' }) @())
      oldUpdate = Get-QacUpdatesStep (New-H @(($old + @{ variant = 'update' })) @(@{ name = 'WinRAR'; kind = 'old'; verdict = 'update' }))
      oldRetired = Get-QacUpdatesStep (New-H @($old) @(@{ name = 'Teams Machine-Wide Installer'; kind = 'old'; verdict = 'remove' }))
      oldMixed = Get-QacUpdatesStep (New-H @(@{ id = 'old-software'; status = 'fail'; variant = 'mixed' }) @())
      pending = Get-QacUpdatesStep (New-H @(@{ id = 'updates-pending'; status = 'warn' }, @{ id = 'reboot'; status = 'warn' }) @())
      nothing = Get-QacUpdatesStep (New-H @(@{ id = 'updates-pending'; status = 'pass' }, @{ id = 'reboot'; status = 'pass' }, @{ id = 'browsers'; status = 'pass' }) @())
    }
    $h = New-Object Windows.Controls.StackPanel; Show-QacHomePage $h (New-H @($frozen) @())
    $script:texts.Clear(); Read-QacPage $h; $homeTexts = @($script:texts)
    # Each flagged program: the words of Get-QacProgramWhy, as the saved report has them.
    $fl = @(@{ name = 'CCleaner'; version = '6.1'; kind = 'flag'; verdict = 'remove'; why = 'Not needed.' }, @{ name = 'AnyDesk'; version = '9.0'; kind = 'remote'; verdict = 'ask'; why = 'Lets someone control the computer.' }, @{ name = 'WinRAR'; version = '5.0'; kind = 'old'; verdict = 'update'; why = 'Old and unsafe.' })
    $rm = @{ score = 59; grade = 'D'; headline = 'x'; lastChecked = '2026-12-13T10:00:00Z'; changes = $null; attention = @(@{ id = 'a'; status = 'warn'; title = 'T'; detail = ''; explain = ''; action = '' }); heldDownBy = @('T'); sections = @(); programs = @{ flagged = $fl; leftAlone = @() }; history = @() }
    $p = New-Object Windows.Controls.StackPanel; Add-QacSections $p $rm
    $script:texts.Clear(); Read-QacPage $p; $screen = @($script:texts)
    # What changed: the Mac app's words.
    $chg = @(); foreach ($pair in @(@(60, 55), @(60, 60), @(55, 60))) {
      $p = New-Object Windows.Controls.StackPanel; Add-QacChanges $p @{ changes = @{ from = '2026-11-15T10:00:00Z'; afterUpdate = $false; scoreBefore = $pair[0]; scoreAfter = $pair[1]; fixed = @(); newProblems = @(); updated = @() } }
      $script:texts.Clear(); Read-QacPage $p; $chg += @($script:texts | Where-Object { $_ -match 'since your check' })
    }
    # The Updates page's Windows 11 card: the report's support state, passed in.
    $ws = @(foreach ($it in @(@{ status = 'fail'; detail = 'Windows 10 Pro 22H2: support ended 14 October 2025' }, @{ status = 'warn'; variant = 'esu'; title = 'System only gets extended security fixes'; detail = 'Windows 10 Pro 22H2: main support ended 14 October 2025; getting extended updates until 13 October 2026' }, @{ status = 'warn'; variant = 'esu'; detail = '' },
      @{ status = 'warn'; title = 'System stops getting security fixes soon'; detail = 'Windows 11 Pro 23H2: support ends 10 November 2026' }, @{ status = 'pass'; detail = 'x' }, @{ status = 'unknown'; detail = 'x' })) { Get-QacWindowsSupport @{ sections = @(@{ key = 'system'; items = @((@{ id = 'os-support' } + $it)) }) } })
    $ws += Get-QacWindowsSupport $null
    ConvertTo-Json -Compress -Depth 8 -InputObject @{ tiles = $tiles; disk = $disk; hero = $hero; real = $real; att = @($m.attention).Count; steps = $steps; home = $homeTexts; screen = $screen; chg = $chg; ws = $ws }`, { QAC_T_CASES: JSON.stringify(cases), QAC_T_STORAGE: JSON.stringify(storage) });
  const chip = { pass: 'Good', warn: 'Needs a look', fail: 'To fix' };
  const rank = { fail: 3, warn: 2, pass: 1 };
  const good = { system: 'Up to date', security: 'Antivirus and firewall on' };
  cases.forEach((c, n) => {
    const t = out.tiles[n].tiles[c.key === 'system' ? 0 : 2];
    const bad = c.items.filter((i) => i.status !== 'pass');
    const worst = c.items.reduce((w, i) => (rank[i.status] > rank[w.status] ? i : w));
    const label = c.key + ' ' + JSON.stringify(c.items.filter((i) => i.status !== 'pass').map((i) => i.id + ':' + i.status)) + ': ' + t.join(' | ');
    assert.ok(t.includes(chip[worst.status]), 'the chip is the worst status there: ' + label);
    if (!bad.length) { assert.ok(t.includes(good[c.key]), label); return; }
    assert.ok(!t.includes(good[c.key]) && !t.includes('Good'), 'never the good words while a problem is listed: ' + label);
    assert.ok(!t.includes('Needs a look') || worst.status === 'warn', 'a "To fix" chip never sits with vaguer words: ' + label);
    const words = (i) => (i.id === 'updates-pending' ? i.detail : i.title);
    assert.ok(t.includes(words(worst)), 'the words name the worst problem: ' + label);
    if (bad.length > 1) assert.ok(t.some((x) => /^Also: /.test(x)), 'another problem there is named too: ' + label);
    const pend = c.items.find((i) => i.id === 'updates-pending' && i.status !== 'pass');
    if (pend) assert.ok(t.some((x) => x.includes('3 updates waiting')), 'waiting updates never hide behind another problem: ' + label);
  });
  storage.forEach((items, n) => {
    const t = out.disk[n].texts;
    const [sp, dh] = items;
    const label = JSON.stringify(items.map((i) => i.id + ':' + i.status)) + ': ' + t.join(' | ');
    const healthWins = dh && rank[dh.status] >= 2 && rank[dh.status] > (rank[sp.status] || 0);
    if (healthWins) {
      assert.ok(t.includes('Drive may be failing') && t.includes(chip[dh.status]), 'a drive in worse shape than its space is what the tile says: ' + label);
      assert.equal(out.disk[n].bar, 0, 'no space bar under a drive problem: ' + label);
      if (rank[sp.status] >= 2) assert.ok(t.includes('Also: Low on disk space'), 'low space never hides behind a failing drive: ' + label);
    } else if (sp.status !== 'unknown') {
      assert.ok(t.includes('40 GB free of 500 GB') && t.includes(chip[sp.status]), 'the space, with its own status (health not read keeps it): ' + label);
      assert.ok(!t.includes('Not known'), label);
      assert.equal(out.disk[n].bar, 1, 'the space bar of how full the drive is: ' + label);
      if (dh && rank[dh.status] >= 2) assert.ok(t.includes('Also: Drive may be failing'), 'a drive problem never hides behind the space: ' + label);
    } else assert.ok(!t.includes('Good'), 'space not read: never "Good": ' + label);
  });
  assert.deepEqual(out.hero, [
    ['Nothing needs your attention. Everything that was checked looks fine.'],
    ['1 thing needs your attention. The score is held back most by this: Thing 1.'],
    ['3 things need your attention. The score is held back most by this: Thing 1 and Thing 2.']]);
  const lead = out.real.find((x) => /^(\d+ things need|1 thing needs|Nothing needs) your attention/.test(x));
  assert.ok(lead && lead.startsWith(out.att === 1 ? '1 thing needs' : out.att === 0 ? 'Nothing' : out.att + ' things need'), 'the hero counts the list below (' + out.att + '): ' + lead);
  assert.ok(!out.real.some((x) => /holding your score down/.test(x)), 'the old count-by-cause wording is gone');
  assert.deepEqual(out.steps, {
    frozen: 'Nothing was waiting at the last check',
    outdatedBrowser: 'Updates were waiting at the last check',
    restart: 'A restart was waiting at the last check',
    oldUpdate: 'Updates were waiting at the last check',
    oldRetired: 'Nothing was waiting at the last check',
    oldMixed: 'Updates were waiting at the last check',
    pending: 'Updates were waiting at the last check',
    nothing: 'Nothing was waiting at the last check' });
  assert.ok(out.home.includes('Nothing was waiting at the last check') && !out.home.includes('Updates were waiting at the last check'), 'Home: a browser that can no longer be updated is no update waiting');
  for (const want of ['Consider removing it. Not needed.', 'Check that you want it. Lets someone control the computer.', 'Update it. Old and unsafe.']) {
    assert.ok(out.screen.includes(want), 'screen: ' + want + ': ' + out.screen.join(' | '));
  }
  assert.deepEqual(out.ws, ['no', 'esu|13 October 2026', 'esu', 'ending|10 November 2026', 'yes', '', ''], 'the report\'s support state for the Updates page');
  assert.ok(/^Down by 5 since your check on /.test(out.chg[0]) && /^The same score since your check on /.test(out.chg[1]) && /^Better by 5 since your check on /.test(out.chg[2]), out.chg.join(' | '));
});

// The rest of the review's cases: the Programs tile counts what its part lists, and is never "All up
// to date" when program updates were not looked for (winget missing), could not be checked or were
// left as they are by choice; a newer Windows is never "Up to date"; the Storage tile takes in a slow
// spinning drive; what changed says "Fixed:" and counts only programs (not the Office or drivers
// steps); Home's step 2 counts a newer Windows to install and program updates not looked for, and
// never says "nothing" as if all were well when Windows gets no fixes; the Updates page gets the report's
// Windows 11 verdict.
test('pages follow the report: Programs and Storage tiles, a newer Windows, "Fixed:", Home step 2, the Windows 11 verdict', { skip, timeout: 150000 }, () => {
  const out = withPages(lookLoad + `
    function Get-Tile($Model, [int]$N) { $q = New-Object Windows.Controls.StackPanel; Add-QacGlance $q $Model; $script:texts.Clear(); Read-QacPage $q.Children[0].Children[$N]; return ,@($script:texts) }
    function New-M($sections) { @{ score = 80; grade = 'B'; lastChecked = '2026-12-13T10:00:00Z'; sections = @($sections); programs = @{ flagged = @() } } }
    $bad3 = @(@{ id = 'pups'; status = 'warn'; title = 'Unwanted programs found' }, @{ id = 'unusual-apps'; status = 'warn'; title = 'Unusual programs to ask about' }, @{ id = 'old-software'; status = 'fail'; title = 'Outdated, unsafe software found' }, @{ id = 'app-updates'; status = 'pass'; detail = 'No other programs to update' })
    $prog = [ordered]@{
      three = Get-Tile (New-M @(@{ key = 'software'; items = $bad3 })) 1
      one = Get-Tile (New-M @(@{ key = 'software'; items = @($bad3[2], $bad3[3]) })) 1
      noWinget = Get-Tile (New-M @(@{ key = 'software'; items = @(@{ id = 'browsers'; status = 'pass' }) })) 1
      failed = Get-Tile (New-M @(@{ key = 'software'; items = @(@{ id = 'app-updates'; status = 'unknown'; detail = 'Not checked' }) })) 1
      ignored = Get-Tile (New-M @(@{ key = 'software'; items = @(@{ id = 'app-updates'; status = 'pass'; detail = 'Nothing to do (left as they are, by choice: Zoom)' }) })) 1
      notAll = Get-Tile (New-M @(@{ key = 'software'; items = @(@{ id = 'app-updates'; status = 'pass'; detail = 'No updates found. 2 programs could not be checked.' }) })) 1
      fine = Get-Tile (New-M @(@{ key = 'software'; items = @(@{ id = 'app-updates'; status = 'pass'; detail = 'All up to date' }) })) 1
    }
    $sys = [ordered]@{
      newer = Get-Tile (New-M @(@{ key = 'system'; items = @(@{ id = 'os-support'; status = 'pass' }, @{ id = 'os-latest'; status = 'info'; detail = 'Newer version available: Windows 11 26H2' }) })) 0
      newest = Get-Tile (New-M @(@{ key = 'system'; items = @(@{ id = 'os-support'; status = 'pass' }, @{ id = 'os-latest'; status = 'pass'; detail = 'Yes (Windows 11 26H2)' }) })) 0
    }
    $disk = [ordered]@{
      hdd = Get-Tile (New-M @(@{ key = 'health'; items = @(@{ id = 'disk-space'; status = 'pass'; title = 'Free disk space'; detail = '96.4 GB free of 914 GB (11%)' }, @{ id = 'storage-type'; status = 'warn'; title = 'Slow spinning hard drive'; detail = 'No, spinning hard drive' }) })) 3
      lowHdd = Get-Tile (New-M @(@{ key = 'health'; items = @(@{ id = 'disk-space'; status = 'warn'; title = 'Low on disk space'; detail = '5 GB free of 476 GB (1%)' }, @{ id = 'storage-type'; status = 'warn'; title = 'Slow spinning hard drive'; detail = 'No, spinning hard drive' }) })) 3
    }
    $p = New-Object Windows.Controls.StackPanel
    Add-QacChanges $p @{ changes = @{ from = '2026-11-15T10:00:00Z'; afterUpdate = $true; scoreBefore = 60; scoreAfter = 70; fixed = @('Restart needed to finish updates'); newProblems = @(); updated = @('Made a restore point', 'Updated Microsoft Office', 'Updated drivers', 'Updated Zoom', 'Updated Git') } }
    $script:texts.Clear(); Read-QacPage $p; $chg = @($script:texts)
    function New-H($items) { @{ score = 80; grade = 'B'; lastChecked = '2026-12-13T10:00:00Z'; sections = @(@{ key = 'all'; items = @($items) }); programs = @{ flagged = @() } } }
    $au = @{ id = 'app-updates'; status = 'pass' }; $none = @{ id = 'updates-pending'; status = 'pass' }
    $steps = [ordered]@{
      newerWindows = Get-QacUpdatesStep (New-H @($au, $none, @{ id = 'os-support'; status = 'fail' }, @{ id = 'os-latest'; status = 'warn'; detail = 'Newer version available: Windows 11 25H2' }))
      windows11 = Get-QacUpdatesStep (New-H @($au, $none, @{ id = 'os-support'; status = 'fail' }, @{ id = 'os-latest'; status = 'warn'; detail = 'Windows 11 upgrade available (free)' }))
      noFixes = Get-QacUpdatesStep (New-H @($au, $none, @{ id = 'os-support'; status = 'fail' }, @{ id = 'os-latest'; status = 'info'; detail = 'Windows 11 not supported: x' }))
      notLooked = Get-QacUpdatesStep (New-H @($none))
      nothing = Get-QacUpdatesStep (New-H @($au, $none))
    }
    function New-W($it) { @{ sections = @(@{ key = 'system'; items = @((@{ id = 'os-latest' } + $it)) }) } }
    $w11 = @((Get-QacWindows11 (New-W @{ status = 'warn'; detail = 'Windows 11 upgrade available (free)' })),
      (Get-QacWindows11 (New-W @{ status = 'warn'; variant = 'fixable'; detail = 'Windows 11 possible after a settings change: Secure Boot / UEFI not turned on' })),
      (Get-QacWindows11 (New-W @{ status = 'warn'; variant = 'fixable'; detail = 'Windows 11 possible after the drive is converted to the newer startup mode (UEFI)' })),
      (Get-QacWindows11 (New-W @{ status = 'info'; detail = 'Windows 11 not supported: processor is not on Microsoft''s supported list' })),
      (Get-QacWindows11 (New-W @{ status = 'info'; detail = 'Windows 11 not possible yet: no TPM 2.0 security chip found (it may be turned off in the startup settings)' })),
      (Get-QacWindows11 (New-W @{ status = 'unknown'; detail = 'Windows 11 support unclear' })),
      (Get-QacWindows11 (New-W @{ status = 'pass'; detail = 'Yes (Windows 11 25H2)' })),
      (Get-QacWindows11 $null))
    ConvertTo-Json -Compress -Depth 8 -InputObject @{ prog = $prog; sys = $sys; disk = $disk; chg = $chg; steps = $steps; w11 = $w11 }`);
  const show = (t) => t.join(' | ');
  assert.ok(out.prog.three.includes('3 things to look at'), 'the Programs tile counts what its part lists: ' + show(out.prog.three));
  assert.ok(out.prog.one.includes('1 thing to fix') && out.prog.one.includes('To fix'), 'one that is to fix says so: ' + show(out.prog.one));
  for (const k of ['noWinget', 'failed']) assert.ok(out.prog[k].includes('Updates not checked') && out.prog[k].includes('Not known') && !out.prog[k].includes('All up to date'), k + ': ' + show(out.prog[k]));
  assert.ok(out.prog.ignored.includes('Nothing to do (some left as they are, by choice)') && !out.prog.ignored.includes('All up to date'), show(out.prog.ignored));
  assert.ok(out.prog.notAll.includes('No updates found') && !out.prog.notAll.includes('All up to date'), show(out.prog.notAll));
  assert.ok(out.prog.fine.includes('All up to date') && out.prog.fine.includes('Good'), show(out.prog.fine));
  assert.ok(out.sys.newer.includes('Newer version available') && !out.sys.newer.includes('Up to date') && !out.sys.newer.includes('Good'), 'a newer Windows is never "Up to date": ' + show(out.sys.newer));
  assert.ok(out.sys.newest.includes('Up to date'), show(out.sys.newest));
  assert.ok(out.disk.hdd.includes('Slow spinning hard drive') && out.disk.hdd.includes('Needs a look') && !out.disk.hdd.includes('Good'), 'a slow spinning drive is no "Good" tile: ' + show(out.disk.hdd));
  assert.ok(out.disk.lowHdd.includes('5 GB free of 476 GB') && out.disk.lowHdd.includes('Also: Slow spinning hard drive'), show(out.disk.lowHdd));
  assert.ok(out.chg.includes('Fixed: Restart needed to finish updates'), 'a fix says so: ' + show(out.chg));
  assert.ok(out.chg.includes('2 programs updated') && !out.chg.some((x) => /^3 programs/.test(x)), 'the Office and drivers steps are not programs: ' + show(out.chg));
  assert.deepEqual(out.steps, {
    newerWindows: 'Updates were waiting at the last check',
    windows11: 'Updates were waiting at the last check',
    noFixes: 'Nothing was waiting, but this Windows no longer gets security fixes',
    notLooked: 'Some updates could not be checked last time',
    nothing: 'Nothing was waiting at the last check' });
  assert.deepEqual(out.w11, ['yes', 'fixable|Secure Boot / UEFI not turned on', 'fixable|running in legacy BIOS mode (UEFI with Secure Boot needed)',
    'no|processor is not on Microsoft\'s supported list', 'no|no TPM 2.0 security chip found (it may be turned off in the startup settings)', 'unknown', '', '']);
});

// The window's own flow (QacApp.ps1), run with its real functions and stand-ins for the page and the
// check: what happens when a check ends while another page is shown, or while "Stop the check?" is open.
const appFns = (names) => `
    $ast = [Management.Automation.Language.Parser]::ParseFile('${path.join(WIN, 'QacApp.ps1')}', [ref]$null, [ref]$null)
    foreach ($f in $ast.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
      if (@(${names.map((n) => "'" + n + "'").join(', ')}) -contains $f.Name) { . ([scriptblock]::Create($f.Extent.Text)) }
    }`;
test('the window: a finished check moves on to the report only from the check page; a stale "Stop the check?" goes; the sidebar item already shown still works; updates wait for a check', { skip, timeout: 120000 }, () => {
  const out = helpers('Add-Type -AssemblyName PresentationCore, PresentationFramework' + appFns(['Show-QacDialog', 'Close-QacDialog', 'Invoke-QacNav', 'Invoke-QacNavChecked', 'Invoke-QacNavClick', 'Complete-QacCheck', 'Clear-QacOldUpdates', 'Show-ErrorScreen', 'Set-QacUpdatesLock', 'Show-QacCheckNote', 'Add-QacDetails']) + `
    function Invoke-QacSay { }
    function Set-QacFocus { }
    $script:shown = New-Object System.Collections.ArrayList
    function Show-Page([string]$Name) { $script:QS.page = $Name; $script:QS.historyDetail = $false; [void]$script:shown.Add($Name) }
    function Update-QacData { $script:QS.model = @{ score = 1 } }
    function Start-QacUpdates { [void]$script:shown.Add('start-updates') }
    function Set-BigIcon { }
    function Reset-QacFollow { }
    function New-Part { @{ Text = ''; Visibility = 'Collapsed'; Content = ''; IsEnabled = $true } }
    function New-S([string]$Page) {
      $dir = Join-Path $env:TEMP ('qacflow-' + [guid]::NewGuid()); [void](New-Item -ItemType Directory $dir); $file = Join-Path $dir 'scan.json'; Set-Content $file '{}'; $script:dirs += @($dir)
      $S = @{ page = $Page; checking = $true; model = $null; reportFailed = $false; updatesStarted = $false; autoClose = $false; dialogMode = ''; navQuiet = $false
        child = @{ file = $file; done = @{ t = 'done' }; fatal = $null; stopped = $false; proc = $null; errTask = $null; step = '' } }
      foreach ($n in 'DlgTitle', 'DlgText', 'GradeScale', 'DlgNo', 'Overlay', 'BigIcon', 'ChkTitle', 'ChkSub', 'BarPanel', 'ListCard', 'BtnStop', 'BtnRetry', 'BtnBackReport', 'UpdatesHost', 'UpdatesLock', 'CheckNote', 'CheckNoteText', 'BtnCheckNote') { $S[$n] = New-Part }
      $S.DlgYes = New-Object Windows.Controls.Button; $S.DlgItems = New-Object Windows.Controls.StackPanel
      $S.CheckScreen = New-Object psobject; $S.CheckScreen | Add-Member -MemberType ScriptMethod -Name ScrollToTop -Value { }
      $script:QS = $S; $script:shown.Clear(); return $S
    }
    $r = @{}
    # On the check page: on to Overview. On Passwords: left there.
    $S = New-S 'checking'; Complete-QacCheck; $r.fromCheck = @($script:shown)
    $S = New-S 'passwords'; Complete-QacCheck; $r.fromPw = @($script:shown); $r.pwPage = $S.page; $r.note = @([string]$S.CheckNote.Visibility, $S.CheckNoteText.Text, $S.BtnCheckNote.Content)
    # Updates page waiting for the check: the updates open once it is done.
    $S = New-S 'updates'; Complete-QacCheck; $r.fromUpd = @($script:shown); $r.updNote = [string]$S.CheckNote.Visibility
    # "Stop the check?" open when the check finishes: it goes.
    $S = New-S 'checking'; Show-QacDialog 'Stop the check?' 'Nothing has been saved yet.' 'Stop the check' 'Keep going' { } 'stop'; Complete-QacCheck
    $r.dlg = [string]$S.Overlay.Visibility; $r.mode = $S.dialogMode
    # Another question (not about stopping) stays.
    $S = New-S 'checking'; Show-QacDialog 'Report saved' 'x' 'OK' ''; Complete-QacCheck; $r.other = [string]$S.Overlay.Visibility
    # A check that went wrong while Passwords was shown: not pulled away; Overview shows it once.
    $S = New-S 'passwords'; $S.model = @{ score = 1 }; $S.child.done = $null; $S.child.fatal = 'It could not be saved.'; Complete-QacCheck
    $r.errPage = $S.page; $r.errNote = @([string]$S.CheckNote.Visibility, $S.CheckNoteText.Text, $S.BtnCheckNote.Content); $r.errText = $S.ChkSub.Text
    Invoke-QacNav 'overview'; $r.errNext = $S.page; $r.back = [string]$S.BtnBackReport.Visibility
    # On the error page, Overview (already checked) goes to the report.
    $script:shown.Clear(); Invoke-QacNavClick 'overview'; $r.fromErr = @($script:shown)
    # One press on an item not yet checked: Checked then Click, drawn once.
    $script:shown.Clear(); Invoke-QacNavChecked 'history'; Invoke-QacNavClick 'history'; $r.once = @($script:shown)
    # Pressed again (from one past check): History again. Passwords pressed again: nothing (nothing typed is lost).
    $script:shown.Clear(); $S.historyDetail = $true; Invoke-QacNavClick 'history'; $S.page = 'passwords'; Invoke-QacNavClick 'passwords'; $r.again = @($script:shown)
    # While a check runs, the update screens are greyed with a note.
    $S = New-S 'updates'; $S.updatesStarted = $true; Set-QacUpdatesLock; $r.lock = @([bool]$S.UpdatesHost.IsEnabled, [string]$S.UpdatesLock.Visibility)
    $S.checking = $false; Set-QacUpdatesLock; $r.unlock = @([bool]$S.UpdatesHost.IsEnabled, [string]$S.UpdatesLock.Visibility)
    # Not opened yet: their page only says why they wait, and still takes the keyboard.
    $S = New-S 'updates'; Set-QacUpdatesLock; $r.waits = @([bool]$S.UpdatesHost.IsEnabled, [string]$S.UpdatesLock.Visibility)
    Remove-Item -LiteralPath $script:dirs -Recurse -Force -ErrorAction SilentlyContinue
    ConvertTo-Json -Compress -Depth 4 -InputObject $r`);
  assert.deepEqual(out.fromCheck, ['overview']);
  assert.deepEqual(out.fromPw, [], 'a person on Passwords is left there (what they typed is kept)');
  assert.equal(out.pwPage, 'passwords');
  assert.deepEqual(out.note, ['Visible', 'Your check is done.', 'See your report'], 'and a line under the page says the check is done');
  assert.deepEqual(out.fromUpd, ['start-updates']);
  assert.equal(out.updNote, 'Collapsed', 'the updates open by themselves: nothing more to say');
  assert.deepEqual([out.dlg, out.mode], ['Collapsed', ''], 'the stale "Stop the check?" goes');
  assert.equal(out.other, 'Visible', 'another question stays');
  assert.equal(out.errPage, 'passwords');
  assert.deepEqual(out.errNote, ['Visible', 'The check did not finish.', 'See what happened']);
  assert.equal(out.errText, 'Try again. If it keeps happening, restart the computer first.\n\nTechnical details: It could not be saved.', 'what to do first, the computer\'s own words last');
  assert.equal(out.errNext, 'checking', 'Overview shows what went wrong');
  assert.equal(out.back, 'Visible', 'with a way back to the report');
  assert.deepEqual(out.fromErr, ['overview'], 'Overview pressed on the error page goes to the report');
  assert.deepEqual(out.once, ['history']);
  assert.deepEqual(out.again, ['history']);
  assert.deepEqual(out.lock, [false, 'Visible']);
  assert.deepEqual(out.unlock, [true, 'Collapsed']);
  assert.deepEqual(out.waits, [true, 'Collapsed']);
});

test('the window: checking always comes before updating (Start, Update now and Updates check first, unless checked in the last hour); after Start the report comes first, with "Your check is done" and Continue to updates; after Update now or Updates, straight on to the updates; stopped, it goes back to Home', { skip, timeout: 120000 }, () => {
  const out = helpers(appFns(['Start-QacCheckThenUpdate', 'Clear-QacUpdates', 'Clear-QacOldUpdates', 'Test-QacUpdatesFresh', 'Test-QacCheckedLately', 'Invoke-QacNav', 'Invoke-QacAction', 'Complete-QacCheck', 'Show-QacDialog', 'Close-QacDialog', 'Set-QacUpdatesLock']) + `
    $script:shown = New-Object System.Collections.ArrayList
    function Show-QacCheckNote([string]$Text) { [void]$script:shown.Add('note:' + $Text) }
    function Show-Page([string]$Name) { $script:QS.page = $Name; [void]$script:shown.Add($Name) }
    function Start-QacCheck([bool]$Again) { $script:QS.checking = $true; [void]$script:shown.Add('check:' + $script:QS.thenUpdateNav) }
    function Update-QacData { }
    function Start-QacUpdates { [void]$script:shown.Add('start-updates') }
    function New-Part { @{ Text = ''; Visibility = 'Collapsed'; Content = ''; IsEnabled = $true } }
    function New-S([string]$Page, $LastAt) {
      $dir = Join-Path $env:TEMP ('qacflow-' + [guid]::NewGuid()); [void](New-Item -ItemType Directory $dir); $file = Join-Path $dir 'scan.json'; Set-Content $file '{}'; $script:dirs += @($dir)
      $S = @{ page = $Page; checking = $false; thenUpdate = $false; thenUpdateNav = ''; updatesStarted = $false; updateBusy = $false; autoClose = $false; dialogMode = ''; navQuiet = $false; historyDetail = $false
        child = @{ file = $file; done = @{ t = 'done' }; fatal = $null; stopped = $false; proc = $null; errTask = $null } }
      foreach ($n in 'Overlay', 'UpdatesHost', 'UpdatesLock') { $S[$n] = New-Part }
      $script:lastAt = $script:saved = $LastAt; $script:QS = $S; $script:shown.Clear(); return $S
    }
    function Get-QacLastCheckAt { if ($script:lastAt) { return $script:lastAt }; return $script:saved }
    function Get-QacCheckList { if ($script:saved) { @{ at = $script:saved } } }
    $r = @{}
    # Start on Home, last check 3 days ago: the check first, marked to go on to the updates.
    $S = New-S 'home' (Get-Date).AddDays(-3); Invoke-QacAction 'start' ''; $r.start = @($script:shown); $r.startThen = @($S.thenUpdate, $S.thenUpdateNav)
    # It ends on the check page: the report first (the score), with "Your check is done".
    $S.page = 'checking'; $script:shown.Clear(); Complete-QacCheck; $r.after = @($script:shown); $r.afterThen = $S.thenUpdate; $r.afterNext = [bool]$S.nextUpdates
    # Continue to updates on it, the check just saved: straight to the updates, no second check.
    $script:lastAt = (Get-Date).AddMinutes(-1); $script:shown.Clear(); Invoke-QacAction 'next' ''; $r.next = @($script:shown)
    # ...also when the report was read for more than an hour: still no second check.
    $script:lastAt = (Get-Date).AddHours(-2); $script:shown.Clear(); Invoke-QacAction 'next' ''; $r.nextLate = @($script:shown)
    # A first scan started from Updates also offers the current report.
    $S = New-S 'home' $null; Invoke-QacNav 'updates'; $S.page = 'checking'; $script:shown.Clear(); Complete-QacCheck; $r.first = @($script:shown) + @([bool]$S.nextUpdates)
    # With an earlier scan, Update now continues directly to the updates, also when its report was not made yet (no model).
    $S = New-S 'overview' (Get-Date).AddDays(-3); Invoke-QacAction 'update' ''; $S.page = 'checking'; $script:shown.Clear(); Complete-QacCheck; $r.afterUpd = @($script:shown); $r.afterUpdNext = [bool]$S.nextUpdates
    # ...and when no report can be made: the saved checks count, before and after this one.
    $S = New-S 'home' $null; $script:saved = (Get-Date).AddDays(-3); Invoke-QacNav 'updates'; $S.page = 'checking'; $script:saved = Get-Date; Complete-QacCheck; $S.page = 'home'; Invoke-QacNav 'updates'; $r.noReport = @($script:shown)
    # Updates in the sidebar, never checked: the check first.
    $S = New-S 'home' $null; Invoke-QacNav 'updates'; $r.nav = @($script:shown)
    # The Updates page left open since a check 3 hours ago: that list is old. It goes, and the check comes first.
    $S = New-S 'home' (Get-Date).AddHours(-3); $S.updatesStarted = $true; $S.UpdatesHost.Content = 'old list'; Invoke-QacNav 'updates'; $r.stale = @($script:shown) + @("started=$($S.updatesStarted) page=$($S.UpdatesHost.Content)")
    # ...but never while updates run, and not in the hour after the check.
    $S = New-S 'home' (Get-Date).AddHours(-3); $S.updatesStarted = $true; $S.updateBusy = $true; $S.UpdatesHost.Content = 'at work'; Invoke-QacNav 'updates'; $r.busy = @($script:shown) + @($S.UpdatesHost.Content)
    $S = New-S 'home' (Get-Date).AddMinutes(-20); $S.updatesStarted = $true; $S.updatesAt = (Get-Date).AddMinutes(-15); $S.UpdatesHost.Content = 'my choices'; Invoke-QacNav 'updates'; $r.kept = @($script:shown) + @($S.UpdatesHost.Content)
    # The page left open for days, then Only check: Update now after it needs no second check, but the list from before goes.
    $S = New-S 'overview' (Get-Date).AddMinutes(-20); $S.updatesStarted = $true; $S.updatesAt = (Get-Date).AddDays(-3); $S.UpdatesHost.Content = 'old list'; Invoke-QacAction 'update' ''; $r.oldList = @($script:shown) + @("started=$($S.updatesStarted) page=$($S.UpdatesHost.Content)")
    # ...also while the next check runs: that list goes, and the cover over it.
    $S = New-S 'home' $null; $S.checking = $true; $S.updatesStarted = $true; $S.updatesAt = (Get-Date).AddDays(-3); Set-QacUpdatesLock; $was = $S.UpdatesLock.Visibility; Invoke-QacNav 'updates'; $r.oldCover = @($script:shown) + @("$was, then started=$($S.updatesStarted) cover=$($S.UpdatesLock.Visibility)")
    # The page itself left open for days: Updates pressed on it is no different. One made in the last hour stays.
    $S = New-S 'updates' (Get-Date).AddDays(-3); $S.updatesStarted = $true; $S.updatesAt = (Get-Date).AddDays(-3); $S.UpdatesHost.Content = 'old list'; Invoke-QacNav 'updates'; $r.oldHere = @($script:shown) + @("started=$($S.updatesStarted) page=$($S.UpdatesHost.Content)")
    $S = New-S 'updates' (Get-Date).AddMinutes(-70); $S.updatesStarted = $true; $S.updatesAt = (Get-Date).AddMinutes(-15); $S.UpdatesHost.Content = 'my choices'; Invoke-QacNav 'updates'; $r.keptHere = @($script:shown) + @($S.UpdatesHost.Content)
    # Their last page waits for an answer ("Restart now"): it is shown again, whatever is pressed.
    $script:UW = @{ finished = $true }
    $r.ended = @(foreach ($go in { Invoke-QacNav 'updates' }, { Invoke-QacAction 'start' '' }, { Invoke-QacAction 'update' '' }) { $S = New-S 'home' (Get-Date).AddHours(-3); $S.updatesStarted = $true; $S.UpdatesHost.Content = 'restart now'; & $go; @($script:shown) + @($S.UpdatesHost.Content) })
    $script:UW = $null
    # Updates pressed again on its own page, when they could not open: another try.
    $S = New-S 'updates' (Get-Date).AddMinutes(-20); Invoke-QacNav 'updates'; $r.again = @($script:shown)
    # A check begun by Start that ends while another page is looked at: the card waits for the report. On the
    # Updates page they open, and the report does not say that they come next.
    foreach ($page in 'settings', 'updates') { $S = New-S 'home' $null; Invoke-QacAction 'start' ''; $S.page = $page; $script:shown.Clear(); Complete-QacCheck; $r["on $page"] = @($script:shown) + @([string]$S.nextUpdates) }
    # See the last report (Home) while a check runs: the report. After one that went wrong: that first.
    $S = New-S 'home' $null; $S.checking = $true; Invoke-QacAction 'report' ''; $r.report = @($script:shown)
    $S = New-S 'home' $null; $S.errorUnseen = $true; Invoke-QacAction 'report' ''; $r.report += @($script:shown)
    # Update now on the report, checked 20 minutes ago: straight to the updates.
    $S = New-S 'overview' (Get-Date).AddMinutes(-20); Invoke-QacAction 'update' ''; $r.lately = @($script:shown)
    # Checked 2 hours ago: the check first again.
    $S = New-S 'overview' (Get-Date).AddHours(-2); Invoke-QacAction 'update' ''; $r.older = @($script:shown)
    # A check already running: the Updates page (it waits for the check).
    $S = New-S 'home' $null; $S.checking = $true; Invoke-QacAction 'start' ''; $r.running = @($script:shown)
    # Stopped part way: back to Home, not on to the updates.
    $S = New-S 'checking' $null; $S.thenUpdate = $true; $S.thenUpdateNav = 'home'; $S.checking = $true; $S.child.stopped = $true; Complete-QacCheck; $r.stopped = @($script:shown)
    # Only check: the report, not the updates.
    $S = New-S 'checking' $null; $S.checking = $true; Complete-QacCheck; $r.only = @($script:shown)
    # A training tile opens its page; nothing else can be asked for that way.
    $S = New-S 'home' $null; Invoke-QacAction 'page' 'lessons'; Invoke-QacAction 'page' 'settings'; $r.tiles = @($script:shown)
    Remove-Item -LiteralPath $script:dirs -Recurse -Force -ErrorAction SilentlyContinue
    ConvertTo-Json -Compress -Depth 4 -InputObject $r`);
  assert.deepEqual(out.start, ['check:home']);
  assert.deepEqual(out.startThen, [true, 'home']);
  assert.deepEqual(out.after, ['overview'], 'after the check started by Start, the report first: the score');
  assert.equal(out.afterThen, false);
  assert.equal(out.afterNext, true, 'with "Your check is done" and Continue to updates on it');
  assert.deepEqual(out.next, ['updates'], 'Continue to updates: straight to the updates, no second check');
  assert.deepEqual(out.nextLate, ['updates'], 'Continue to updates two hours later: still the updates, not a new check');
  assert.deepEqual(out.afterUpd, ['updates'], 'after Update now or Updates, straight on to the updates');
  assert.deepEqual(out.first, ['overview', true]);
  assert.equal(out.afterUpdNext, false);
  assert.deepEqual(out.noReport, ['check:updates', 'updates', 'updates']);
  assert.deepEqual(out.nav, ['check:updates'], 'Updates checks first');
  assert.deepEqual(out.stale, ['check:updates', 'started=False page='], 'an old list of updates never opens again without a check');
  assert.deepEqual(out.busy, ['updates', 'at work'], 'updates that run are shown, never taken away');
  assert.deepEqual(out.kept, ['updates', 'my choices'], 'in the hour after the check, what was chosen is still there');
  assert.deepEqual(out.oldList, ['updates', 'started=False page='], 'an old list goes also when the computer was just checked');
  assert.deepEqual(out.oldCover, ['updates', 'Visible, then started=False cover=Collapsed'], 'and while a check runs');
  assert.deepEqual(out.oldHere, ['check:updates', 'started=False page='], 'and when Updates is pressed on the page left open');
  assert.deepEqual(out.keptHere, ['start-updates', 'my choices']);
  assert.deepEqual(out.ended, ['updates', 'restart now', 'updates', 'restart now', 'updates', 'restart now'], 'the end of an update run is not thrown away');
  assert.deepEqual(out.again, ['updates']);
  assert.deepEqual(out['on settings'], ['note:Your check is done.', 'True'], 'the page stays, and the report will have "Continue to updates"');
  assert.deepEqual(out['on updates'], ['start-updates', 'False'], 'never "Continue to updates" while they run, or after');
  assert.deepEqual(out.report, ['overview', 'checking']);
  assert.deepEqual(out.lately, ['updates'], 'checked in the last hour: no second check');
  assert.deepEqual(out.older, ['check:updates']);
  assert.deepEqual(out.running, ['updates']);
  assert.deepEqual(out.stopped, ['home']);
  assert.deepEqual(out.only, ['overview']);
  assert.deepEqual(out.tiles, ['lessons']);
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /\$script:QacOnDone = \{[\s\S]*?Start-QacCheck \$true\s*\}/, 'the updates end with another check');
  assert.match(app, /page = 'home'/, 'the window opens on Home');
  assert.match(app, /Show-QacOverviewPage \$S\.ReportPanel \$S\.model \(\[bool\]\$S\.nextUpdates\)/);
  assert.match(app, /if \(\$S\.thenUpdate -and \$S\.scoreFirst\) \{ \$S\.ChkSub\.Text = 'Step 1 of 2: when the check is done, you see your score, then the updates\. '/, 'after Start: the score, then the updates');
  assert.match(app, /elseif \(\$S\.thenUpdate\) \{ \$S\.ChkSub\.Text = 'Step 1 of 2: when the check is done, the updates open\. '/, 'Update now and Updates: straight on');
  const pages = fs.readFileSync(path.join(WIN, 'QacPages.ps1'), 'utf8');
  assert.match(pages, /function Add-QacNextStep\(\$Panel, \[bool\]\$After = \$false\) \{[\s\S]*?'Your check is done'[\s\S]*?'Step 2 of 2: choose your updates\. Nothing is changed until you choose\.'[\s\S]*?New-QacButton 'Continue to updates' \$true 'next'/);
  assert.match(pages, /if \(\$Next\) \{ Add-QacNextStep \$Panel \(\[bool\]\$Model\.changes\.afterUpdate\) \}\s*Add-QacHero/, 'above the score card');
});

test('the window: each past check is worked out once (the model cache), the window shows before the report is made, a reminder day is saved once the choosing stops, and a saved report says so', () => {
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  const fn = app.match(/function Get-QacModelFor[\s\S]*?\n\}/)[0];
  assert.match(fn, /Get-QacReportModel -Checks @\(\$Checks\) -Updates @\(\$Updates\) -Options @\{ Cache = \$script:QacModelCache; kept = @\(Get-QacKept \$script:QS\.paths\) \}/);
  assert.match(app, /\$script:QacModelCache = \[hashtable\]::Synchronized\(@\{\}\)/, 'shared with the second runspace');
  const run = app.slice(app.indexOf('Initialize-QacWindow\r\nif') >= 0 ? app.indexOf('Initialize-QacWindow\r\nif') : app.indexOf('Initialize-QacWindow\nif'));
  assert.ok(run.indexOf('Show-QacLoadingPage') > 0 && run.indexOf('Show-QacLoadingPage') < run.indexOf('.win.Show()'), 'the window shows "Getting your report ready" first');
  assert.ok(run.indexOf('Update-QacData') < 0 || run.indexOf('Update-QacData') > run.indexOf('.win.Show()'), 'the saved checks are not read before the window shows');
  assert.match(app, /function Open-QacFirstReport \{[\s\S]*?Update-QacData/);
  assert.match(app, /\$S\.DayBox\.Add_SelectionChanged\(\{ Request-QacReminderSave \}\)/);
  assert.match(app, /\$dayTimer\.Interval = \[TimeSpan\]::FromMilliseconds\(700\)/);
  assert.match(app, /Show-QacDialog 'Report saved'/);
  assert.doesNotMatch(app + fs.readFileSync(path.join(WIN, 'QacPages.ps1'), 'utf8'), /about a minute/, 'a check takes a few minutes, said the same everywhere');
  assert.match(fs.readFileSync(path.join(WIN, 'QacPages.ps1'), 'utf8'), /A check usually takes a few minutes\./);
});

// The Updates page dot-sources the update scripts into the app's own scope, so a function of the
// same name there replaces the app's (as Show-Dialog and Format-Elapsed once did: every question then
// went to the hidden update window, and the check's clock stopped).
test('the window: no function of the app has the name of one in the update scripts it loads (they would replace it)', { skip, timeout: 120000 }, () => {
  const appFiles = ['QacApp', 'QacPages', 'QacCommon', 'QacWindow.xaml', 'QacPassword', 'QacPasswordPage', 'QacAiPage', 'QacEngine'].map((n) => path.join(WIN, n + '.ps1'));
  const updFiles = ['Update-Windows', 'UpdateWindow', 'UpdateCore'].map((n) => path.join(ROOT, 'apps', 'core', 'collect', n + '.ps1'));
  const names = (files) => `@(foreach ($p in @(${files.map((f) => "'" + f + "'").join(', ')})) {
      $ast = [Management.Automation.Language.Parser]::ParseFile($p, [ref]$null, [ref]$null)
      $ast.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name.ToLowerInvariant() } })`;
  const r = ps(['-Command', `$app = ${names(appFiles)}; $upd = ${names(updFiles)}
    ConvertTo-Json -Compress -InputObject @{ app = $app.Count; upd = $upd.Count; both = @($app | Where-Object { $upd -contains $_ } | Sort-Object -Unique) }`]);
  assert.equal(r.status, 0, r.stderr);
  const out = JSON.parse(r.stdout.trim());
  assert.ok(out.app > 50 && out.upd > 20, 'the functions were read');
  assert.deepEqual(out.both, [], 'rename the app\'s copy (Qac in the name)');
});

test('the window: a reminder day still waiting to be saved is saved when Settings opens again, not lost', { skip, timeout: 120000 }, () => {
  const out = helpers(appFns(['Update-SettingsPage', 'Save-QacReminderChoice', 'Get-QacReminderEvery', 'Update-QacReminderRow', 'Show-QacNote', 'Add-QacDetails']) + `
    function Invoke-QacSay { }
    function Get-Brush { 'brush' }
    function Update-QacContactBoxes { }
    function Write-QacSettings($Paths, $Values) { [void]$script:writes.Add([int]$Values.reminderDay); return @{ reminder = $Values.reminder; reminderDay = $Values.reminderDay } }
    function Set-QacReminder { @{ ok = $true } }
    $script:writes = New-Object System.Collections.ArrayList
    Add-Type -AssemblyName WindowsBase; $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromSeconds(30)
    $part = { [pscustomobject]@{ Text = ''; Visibility = 'Collapsed'; Foreground = $null; IsChecked = $true; SelectedItem = $null; SelectedIndex = -1; IsEnabled = $true; Opacity = 1.0 } }
    $S = @{ quiet = $false; paths = @{}; settings = @{ reminder = $true; reminderDay = 1 }; dayTimer = $timer }
    foreach ($n in 'SaveNote', 'ReminderBox', 'EveryBox', 'DayOnText', 'DayBox', 'WeekdayBox', 'DayRow', 'ReminderNote') { $S[$n] = & $part }
    $script:QS = $S
    # Day 15 picked, Settings left and opened again before the timer ticks.
    $S.DayBox.SelectedItem = 15; $timer.Start()
    Update-SettingsPage
    $r = @{ writes = @($script:writes); day = [int]$S.DayBox.SelectedItem; saved = [int]$S.settings.reminderDay; waiting = $timer.IsEnabled }
    # With nothing waiting, opening Settings saves nothing.
    $script:writes.Clear(); Update-SettingsPage; $r.idle = @($script:writes)
    ConvertTo-Json -Compress -InputObject $r`);
  assert.deepEqual(out.writes, [15], 'the waiting day is saved');
  assert.equal(out.saved, 15);
  assert.equal(out.day, 15, 'and the box shows it');
  assert.equal(out.waiting, false, 'nothing is left to save the old day back');
  assert.deepEqual(out.idle, []);
});

// ---------------------------------------------------------------- pictures of each page

// ---------------------------------------------------------------- Passwords page and motion

// WPF, the shared window parts and the password checker, plus a way to read every text on a page.
const pwLoad = `Add-Type -AssemblyName PresentationFramework; . '${path.join(ROOT, 'apps', 'core', 'collect', 'WindowParts.ps1')}'; . '${path.join(WIN, 'QacPassword.ps1')}'
    function Read-QacTexts($el, $list) {
      if ($el -is [Windows.Controls.TextBlock]) { [void]$list.Add([string]$el.Text) }
      foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-QacTexts $ch $list } }
    }
    function Read-QacFound { @($script:QacPw.foundList.Children | ForEach-Object { [string]$_.Children[1].Text }) }
`;

// The Passwords page's own tests are in test/qac-password-page.test.js.

test('reduced motion (Windows animations off): nothing moves and every page is built in its final state; with motion on, it moves', { skip, timeout: 120000 }, () => {
  const body = pwLoad + `
    $c = @(Get-QacSampleChecks); $m = Get-QacReportModel -Checks $c -Updates @()
    $p = New-Object Windows.Controls.StackPanel
    Add-QacHero $p $m $false; Add-QacAttention $p $m
    $q = New-Object Windows.Controls.StackPanel
    Show-QacPasswordPage $q
    Set-QacPasswordText 'Fluffy2015' $false $true
    $script:moving = 0; $script:faded = 0; $script:moved = 0
    function Test-QacStill($el) {
      if ($el -is [Windows.UIElement]) {
        if ($el.HasAnimatedProperties) { $script:moving++ }
        if ($el.Opacity -lt 1) { $script:faded++ }
        $rt = $el.RenderTransform
        # (The lock's shackle has a move of its own: it is lifted while the lock is open.)
        if (($rt -is [Windows.Media.TranslateTransform] -or $rt -is [Windows.Media.ScaleTransform]) -and -not [object]::ReferenceEquals($rt, $script:QacPw.lock.Tag.move)) { $script:moved++ }
      }
      foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Test-QacStill $ch } }
    }
    Test-QacStill $p; Test-QacStill $q
    $texts = New-Object System.Collections.ArrayList; Read-QacTexts $p $texts
    ConvertTo-Json -Compress -InputObject @{ motion = (Test-QacMotion); moving = $script:moving; faded = $script:faded; moved = $script:moved; waiting = $script:QacWait.Count
      score = [string]$m.score; ringShowsScore = $texts.Contains([string]$m.score); ringAtZero = $texts.Contains('0'); lock = $script:QacPw.lock.Tag.move.Y }`;
  const still = withPages(body, { QAC_NO_MOTION: '1', QAC_MOTION: '' });
  assert.equal(still.motion, false);
  assert.deepEqual([still.moving, still.faded, still.moved, still.waiting], [0, 0, 0, 0], 'no animation, nothing faded or moved, nothing waiting to move');
  assert.equal(still.ringShowsScore, true, 'the ring shows the score at once');
  assert.equal(still.lock, -7, 'the lock is drawn open (Very weak)');
  const moving = withPages(body, { QAC_NO_MOTION: '', QAC_MOTION: '1' });
  assert.equal(moving.motion, true);
  assert.ok(moving.waiting > 5, 'with motion, the cards and icons wait to move in when shown');
  assert.ok(moving.moved > 0, 'with motion, elements get their move and pop transforms');
  assert.equal(moving.ringAtZero, true, 'with motion, the ring starts at 0 and counts up when shown');
  // Pictures (and so the tests' pictures) never move.
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /if \(\$Preview -and -not \(\$env:QAC_PREVIEW_AT_MS -and \$env:QAC_MOTION -eq '1'\)\) \{ \$script:QacMotion = \$false \}/);
  assert.match(fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'WindowParts.ps1'), 'utf8'), /\[Windows\.SystemParameters\]::ClientAreaAnimation/);
});

// ---------------------------------------------------------------- Learn about AI (apps/shared/AI.md)

const AI_PAGE = path.join(WIN, 'QacAiPage.ps1');
const AI_SPEC = fs.readFileSync(path.join(ROOT, 'apps', 'shared', 'AI.md'), 'utf8').replace(/\r\n/g, '\n').replace(/&ccedil;/g, '\u00e7');
// The spec's link table, in its order: the button's words and the web page it opens.
const aiLinks = () => [...AI_SPEC.slice(AI_SPEC.indexOf('## Links (exact)'), AI_SPEC.indexOf('## The page')).matchAll(/^\| (.+?) \| (https:\/\/\S+) \|$/gm)].map((m) => [m[1], m[2]]);
// Every text on the page, top to bottom (the buttons' words are checked with the links).
const AI_CHAPTERS = [['What is AI?', 'What AI is and why it matters.'], ['How AI Learns & Makes Decisions', 'How AI learns from examples, and where you already meet it.'],
  ['Risks & Realities', 'Using AI safely and fairly, and protecting your privacy.'], ['Daily Life Logistics', 'How AI can help with learning, work and everyday tasks.'],
  ["AI and Canada's Economy", 'How AI is changing jobs and businesses in Canada.'], ['The Future of AI in Canada', 'How Canadians can help shape what comes next.']];
const AI_GOOD = 'Government of Canada websites almost always end in .canada.ca or .gc.ca, with a dot right before, as in www.canada.ca. Check the address at the top of your browser before you trust a page or an email that says it is from the government.';
const AI_TEXTS = ['Learn about AI',
  'A free online course, paid for by the Government of Canada, explains artificial intelligence (AI) in plain words: what it is, how to use it, and how to stay safe with it.',
  'FREE COURSE', 'AI for All: Essentials for Canadians', 'Free', 'Online',
  'Six chapters you can take online. It is free for everyone in Canada.',
  'Opens canadians.ailiteracyforall.ca in your web browser.',
  'What the six chapters cover'].concat(...AI_CHAPTERS, [
  'Is it really from the Government of Canada?',
  'Yes. Innovation, Science and Economic Development Canada, a Government of Canada department, lists this course on its own website. The course is made by Amii, the Alberta Machine Intelligence Institute, with funding from the Government of Canada.',
  'Guard & Guide is not part of the Government of Canada or of Amii. This page only points you to their course.',
  'Opens ised-isde.canada.ca in your web browser.',
  'Good to know: ' + AI_GOOD,
  'Stay safe from AI scams',
  "Criminals now use AI to copy a person's voice, make fake videos and write convincing messages. These habits help keep you safe.",
  "Agree on a family secret word", "If a call sounds like family asking for money, ask for the word. A scammer using a copied voice should not know it.",
  "Hang up and call back", "If a call, text or email says it is your bank, the government or a relative in trouble, call back on a number you already know.",
  "Never let a caller into your computer", "Hang up on anyone who calls out of the blue to fix your computer. Do not install anything or let anyone see or control your screen because someone asked.",
  "Warnings with a phone number are fake", "A pop-up that says your computer is infected and gives a number to call is a scam. Close the browser, or restart the computer.",
  "No gift cards, crypto or wire transfers to anyone who contacts you first", "Scammers ask to be paid this way because the money is hard to get back. Being rushed to pay is a big warning sign.",
  "Go to websites yourself", "AI can write messages with no mistakes. Instead of clicking a link, type the address you know or use the company's app.",
  'If it happened: ' + "Call your bank first, then the Canadian Anti-Fraud Centre at 1-888-495-8501. Being tricked is nothing to be ashamed of: these scams fool careful people.",
  'Also free: courses for students and teachers',
  'A 3-hour course for college and university students, and a course for teachers from kindergarten to grade 12.',
  'The web buttons only open the pages named on them. Nothing from this computer is sent anywhere.']);

test('Learn about AI: the words of apps/shared/AI.md, in its order and nothing else; each button opens its own page of the four', { skip, timeout: 120000 }, () => {
  // The words checked here are the spec's own.
  for (const t of AI_TEXTS) if (!/^(Good to know|If it happened): /.test(t) && !AI_CHAPTERS.some((c) => c.includes(t))) assert.ok(AI_SPEC.includes(t), 'AI.md says: ' + t);
  assert.ok(AI_SPEC.includes('Small caps label: FREE COURSE') && AI_SPEC.includes('lead "Good to know:": ' + AI_GOOD));
  const scamBox = AI_TEXTS.find((t) => t.startsWith('If it happened: '));
  assert.ok(AI_SPEC.includes('lead "If it happened:": ' + scamBox.slice(16)), 'AI.md, the scam card\'s box');
  AI_CHAPTERS.forEach((c, i) => assert.ok(AI_SPEC.includes((i + 1) + '. ' + c[0] + ' - ' + c[1]), 'AI.md, chapter ' + (i + 1)));
  const out = withPages(lookLoad + `
    . '${AI_PAGE}'
    $p = New-Object Windows.Controls.StackPanel
    Show-QacAiPage $p
    Read-QacPage $p
    $script:btns = New-Object System.Collections.ArrayList
    function Read-QacAiButtons($el) {
      if ($el -is [Windows.Controls.Button]) { [void]$script:btns.Add(@{ name = [Windows.Automation.AutomationProperties]::GetName($el); id = [Windows.Automation.AutomationProperties]::GetAutomationId($el); url = [string]$el.Tag; lang = [string]$el.Language; el = $el }) }
      foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-QacAiButtons $ch } }
    }
    Read-QacAiButtons $p
    $pills = @($p.Children[2].Child.Children[2].Children | ForEach-Object { [string]$_.Background })
    # What each button opens when pressed (the opener is swapped for one that only writes it down).
    $script:opened = New-Object System.Collections.ArrayList
    function Open-QacAiLink($Url) { [void]$script:opened.Add([string]$Url); return $true }
    # The card's other button opens the lessons page inside the app (see qac-lessons-windows.test.js).
    function Show-Page([string]$Name) { }
    foreach ($b in $script:btns) { $b.el.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ texts = @($script:texts); opened = @($script:opened); pills = $pills
      want = @(@('good', 'ready') | ForEach-Object { '#FF' + $script:QacPills[$_][0].Substring(1) })
      btns = @($script:btns | ForEach-Object { @{ name = $_.name; id = $_.id; url = $_.url; lang = $_.lang } }) }`);
  assert.deepEqual(out.texts.filter((t) => !/^\d$/.test(t)), AI_TEXTS, 'the page says the words of AI.md, top to bottom, and nothing else');
  assert.deepEqual(out.texts.filter((t) => /^\d$/.test(t)), ['1', '2', '3', '4', '5', '6', '1', '2', '3', '4', '5', '6'], 'the chapters, then the scam habits, are numbered');
  assert.deepEqual(out.pills, out.want, 'Free (good), Online (ready)');
  const links = aiLinks();
  assert.equal(links.length, 4);
  const web = out.btns.filter((b) => b.id !== 'Ai-lessons');
  assert.equal(out.btns.length, 5, 'the four web buttons and the button that opens the scam safety lessons');
  assert.deepEqual(web.map((b) => [b.name, b.url]), links, 'four web buttons, in the order and with the words and web pages of AI.md');
  assert.deepEqual(web.map((b) => b.id), ['Ai-course', 'Ai-proof', 'Ai-students', 'Ai-teachers']);
  assert.equal(out.btns.find((b) => b.id === 'Ai-lessons').url, '', 'the lessons button carries no web address');
  assert.deepEqual(out.opened, links.map((l) => l[1]), 'each button opens its own page, through the one opener');
});

test('Learn about AI: the opener starts only Explorer, only with one of the four pages, and refuses anything else', { skip, timeout: 120000 }, () => {
  const out = withPages(lookLoad + `
    . '${AI_PAGE}'
    $bad = @('https://canadians.ailiteracyforall.ca/', 'http://canadians.ailiteracyforall.ca/the-course', 'HTTPS://canadians.ailiteracyforall.ca/the-course',
      'https://canadians.ailiteracyforall.ca/THE-COURSE', 'https://canadians.ailiteracyforall.ca/the-course/', 'https://canadians.ailiteracyforall.ca/the-course ',
      ' https://canadians.ailiteracyforall.ca/the-course', 'https://canadians.ailiteracyforall.ca/the-course?x=1', ('https://canadians.ailiteracyforall.ca/the-course' + [char]34 + ' calc.exe'),
      'https://canadians.ailiteracyforall.ca/the-course,C:\\Windows', 'https://canadians.ailiteracyforall.ca.example.com/the-course', 'https://example.com/',
      'file:///C:/Windows/System32/calc.exe', 'C:\\Windows\\System32\\calc.exe', 'calc.exe', 'shell:startup', '')
    $refused = @($bad | ForEach-Object { $null -eq (Get-QacAiLinkStart $_) })
    $others = @(($null -eq (Get-QacAiLinkStart $null)), ($null -eq (Get-QacAiLinkStart ([Uri]'https://students.ailiteracyforall.ca/'))), ($null -eq (Get-QacAiLinkStart @('https://students.ailiteracyforall.ca/'))))
    # Refused: nothing is started, and the answer is false.
    $opened = @($bad | ForEach-Object { Open-QacAiLink $_ })
    $starts = @($script:QacAiLinks.Values | ForEach-Object { $s = Get-QacAiLinkStart $_; @{ file = $s.FileName; args = $s.Arguments; shell = $s.UseShellExecute } })
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ refused = $refused; others = $others; opened = $opened; starts = $starts; links = @($script:QacAiLinks.Values); win = [Environment]::GetFolderPath('Windows') }`);
  assert.ok(out.refused.length >= 17 && out.refused.every((x) => x === true), 'refused: ' + JSON.stringify(out.refused));
  assert.deepEqual(out.others, [true, true, true], 'nothing but the exact text of one of the four');
  assert.ok(out.opened.every((x) => x === false));
  assert.deepEqual(out.links, aiLinks().map((l) => l[1]), 'exactly the four pages of AI.md');
  out.starts.forEach((s, i) => {
    assert.equal(s.file.toLowerCase(), path.join(out.win, 'explorer.exe').toLowerCase(), 'Explorer, so the browser runs as the person, not as administrator');
    assert.equal(s.args, out.links[i], 'the page, as it is, is the only argument');
    assert.equal(s.shell, false, 'Explorer itself is started, not whatever the address points to');
  });
  // The code: one place starts a program; nothing else opens, fetches or writes anything.
  const src = fs.readFileSync(AI_PAGE, 'utf8');
  assert.equal((src.match(/\[Diagnostics\.Process\]::Start\(/g) || []).length, 1, 'one place starts a program');
  assert.match(src, /function Open-QacAiLink\(\$Url\) \{\r?\n\s+\$psi = Get-QacAiLinkStart \$Url\r?\n\s+if \(-not \$psi\) \{ return \$false \}/);
  assert.match(src, /\$psi\.FileName = Join-Path \(\[Environment\]::GetFolderPath\('Windows'\)\) 'explorer\.exe'/);
  assert.match(src, /\$b\.Add_Click\(\{ param\(\$s, \$e\) \[void\]\(Open-QacAiLink \(\[string\]\$s\.Tag\)\) \}\)/);
  for (const bad of [/Start-Process|Invoke-Item|Invoke-Expression|\biex\b|Invoke-(WebRequest|RestMethod)|WebClient|HttpClient|DownloadFile|BitsTransfer/i, /Hyperlink|NavigateUri|WebBrowser|WebView/i,
    /Out-File|Set-Content|Add-Content|\[IO\.File\]::(Write|Append)|Export-|ConvertTo-Json/i, /Clipboard|Registry|HKCU:|HKLM:/i, /\$env:/i]) assert.ok(!bad.test(src), 'the Learn about AI page must not use ' + bad);
  // The Password strength page never starts anything.
  assert.doesNotMatch(fs.readFileSync(path.join(WIN, 'QacPasswordPage.ps1'), 'utf8'), /explorer|Process\]::Start|Start-Process|Open-QacAiLink/i);
});

test('Learn about AI: in the sidebar (last, under the Training label), with the light bulb of AI.md, and shown by the app', () => {
  const xaml = fs.readFileSync(path.join(WIN, 'QacWindow.xaml.ps1'), 'utf8');
  const nav = [...xaml.matchAll(/<RadioButton x:Name="(Nav\w+)" Style="\{StaticResource Nav\}" GroupName="nav" Content="([^"]+)"(?: IsChecked="True")? Tag="([^"]+)"\/>/g)].map((m) => ({ name: m[1], label: m[2], icon: m[3] }));
  assert.deepEqual(nav.map((n) => n.name), ['NavHome', 'NavOverview', 'NavUpdates', 'NavHistory', 'NavSettings', 'NavLessons', 'NavPasswords', 'NavAi']);
  const ai = nav.find((n) => n.name === 'NavAi');
  assert.equal(ai.label, 'Learn about AI');
  assert.ok(AI_SPEC.includes('Label: **Learn about AI**'));
  assert.equal(ai.icon, AI_SPEC.match(/light bulb[^`]*`(M[^`]+)`/)[1], 'the light bulb of AI.md');
  assert.match(xaml, /<ScrollViewer x:Name="AiScreen" Visibility="Collapsed"[^>]*>\s*<StackPanel x:Name="AiPanel" MaxWidth="1000" Margin="40,32,40,48"\/>/);
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /\. \(\[IO\.Path\]::Combine\(\$PSScriptRoot, 'QacAiPage\.ps1'\)\)/);
  assert.match(app, /\$S\.NavAi\.Add_Checked\(\{ Invoke-QacNavChecked 'ai' \}\)/);
  assert.match(app, /\$S\.NavAi\.Add_Click\(\{ Invoke-QacNavClick 'ai' \}\)/);
  assert.match(app, /'ai' \{ \$S\.AiScreen\.Visibility = 'Visible' \}/);
  assert.match(app, /'ai' \{ \$S\.NavAi\.IsChecked = \$true \}/);
  assert.match(app, /if \(\$Name -eq 'ai'\) \{ Show-QacAiPage \$S\.AiPanel; \$S\.AiScreen\.ScrollToTop\(\) \}/);
  assert.match(app, /-PreviewScreen [^\r\n]*\|ai\|/, 'a picture of it: -PreviewScreen ai');
});

test('the sidebar: Home, Last report, Updates, History, Settings, then a TRAINING label (not a page), then Scam safety, Password strength and Learn about AI', { skip, timeout: 120000 }, () => {
  const xaml = fs.readFileSync(path.join(WIN, 'QacWindow.xaml.ps1'), 'utf8');
  const out = helpers(`Add-Type -AssemblyName PresentationFramework; . '${path.join(WIN, 'QacWindow.xaml.ps1')}'
    $w = [Windows.Markup.XamlReader]::Parse($script:QacXaml)
    $list = $w.FindName('NavList')
    $l = $w.FindName('NavTraining')
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ order = @($list.Children | ForEach-Object { if ($_ -is [Windows.Controls.RadioButton]) { $_.Name + ':' + $_.Content } else { $_.Name + ':' + $_.GetType().Name } })
      label = @{ type = $l.GetType().Name; text = $l.Text; size = $l.FontSize; weight = [string]$l.FontWeight; color = [string]$l.Foreground; margin = [string]$l.Margin; focusable = $l.Focusable; hit = $l.IsHitTestVisible; parent = ($l.Parent -eq $list) }
      tab = @($list.Children | ForEach-Object { if ($_.Focusable -and $_.IsTabStop) { $_.Name } }); group = @($list.Children | Where-Object { $_ -is [Windows.Controls.RadioButton] } | ForEach-Object { $_.GroupName } | Select-Object -Unique) }`);
  assert.deepEqual(out.order, ['NavHome:Home', 'NavOverview:Last report', 'NavUpdates:Updates', 'NavHistory:History', 'NavSettings:Settings', 'NavTraining:TextBlock', 'NavLessons:Scam safety', 'NavPasswords:Password strength', 'NavAi:Learn about AI'], 'the visual order (and so the Tab order)');
  assert.equal(out.label.type, 'TextBlock', 'a label, not a radio button');
  assert.equal(out.label.text, 'TRAINING');
  assert.equal(out.label.parent, true);
  assert.equal(out.label.focusable, false, 'not focusable');
  assert.equal(out.label.hit, false, 'not clickable');
  assert.ok(!out.tab.includes('NavTraining'), 'Tab skips it');
  assert.deepEqual(out.group, ['nav'], 'the three Training pages are in the same group as the others: one page at a time');
  // A small label: 12 px SemiBold #667085; 22 above, 6 below, its left edge on the nav icons (the items pad 14).
  assert.equal(out.label.size, 12);
  assert.equal(out.label.weight, 'SemiBold');
  assert.equal(out.label.color, '#FF667085');
  assert.equal(out.label.margin, '14,22,0,6');
  assert.match(xaml, /<ControlTemplate TargetType="RadioButton">\s*<Border x:Name="B" CornerRadius="10" Background="Transparent" BorderBrush="Transparent" BorderThickness="1" Padding="13,0"/, 'the nav items pad 13 inside a 1 px edge (14 in all), so the icons start 14 in');
  // At the smallest window the list is tighter, so it cannot run into the version line.
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /function Update-QacSidebarFit \{/);
  assert.match(app, /\$win\.Add_SizeChanged\(\{ Update-QacScale; Update-QacSidebarFit \}\)/);
});
// The sidebar (2.6.3): clear space between the name and the first page, in a full window and in a short
// one, where the list, "Need a hand?" and the version line still fit.
const SIDEBAR_FNS = ['Update-QacSidebarFit', 'Set-QacContactFit', 'Measure-QacTextWidth', 'Set-QacAddressLines', 'Update-QacContactCard', 'Update-QacContactBoxes', 'Set-QacContactNote', 'Save-QacContactChoice', 'Remove-QacContactChoice', 'Invoke-QacSay'];
const sidebarLab = (body, env) => helpers(`Add-Type -AssemblyName PresentationFramework; . '${path.join(ROOT, 'apps', 'core', 'collect', 'WindowParts.ps1')}'; . '${path.join(WIN, 'QacWindow.xaml.ps1')}'
    $ast = [Management.Automation.Language.Parser]::ParseFile('${path.join(WIN, 'QacApp.ps1')}', [ref]$null, [ref]$null)
    $want = @(${SIDEBAR_FNS.map((n) => "'" + n + "'").join(', ')})
    foreach ($fd in $ast.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $want -contains $a.Name }, $true)) { . ([ScriptBlock]::Create($fd.Extent.Text)) }
    $w = [Windows.Markup.XamlReader]::Parse($script:QacXaml)
    $script:QacVersion = '9.9.9'
    $script:QS = @{ win = @{ ActualHeight = 900 } }
    foreach ($n in 'NavList', 'NavTraining', 'NavLessons', 'NavHome', 'SidebarGrid', 'BrandRow', 'BrandText', 'BrandTag', 'BrandLogo', 'RailStudio', 'NavScroll', 'Root', 'RailVersion', 'ContactCard', 'ContactName', 'ContactEmail', 'ContactMini', 'ContactNameBox', 'ContactEmailBox', 'BtnContactSave', 'BtnContactRemove', 'ContactNote') { $script:QS[$n] = $w.FindName($n) }
    $S = $script:QS
    function Get-Brush([string]$c) { return (New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($c))) }
    function Lay([double]$Wd, [double]$Ht, [double]$Title = 0) {
      $S.win.ActualHeight = $Ht + $Title
      $r = $w.Content
      foreach ($k in 1, 2) { $r.Measure((New-Object Windows.Size $Wd, $Ht)); $r.Arrange((New-Object Windows.Rect 0, 0, $Wd, $Ht)); $r.UpdateLayout(); $S.sidebarKey = $null; Update-QacSidebarFit }
      $r.Measure((New-Object Windows.Size $Wd, $Ht)); $r.Arrange((New-Object Windows.Rect 0, 0, $Wd, $Ht)); $r.UpdateLayout()
    }
    function Top($el) { return $el.TranslatePoint((New-Object Windows.Point 0, 0), $S.Root).Y }
    ${body}`, env);

test('the sidebar: clear space between the name and the first page (a full window and a short one), and everything still fits', { skip, timeout: 120000 }, () => {
  const out = sidebarLab(`$r = [ordered]@{}
    $S.ContactName.Text = 'Alexandria Example-Thompson'; $S.contactText = 'alexandria.thompson.helpdesk@' + 'computers.example.com'
    foreach ($size in @(@(1100, 900), @(1100, 600))) {
      Lay $size[0] $size[1]
      $brandEnd = (Top $S.BrandRow) + $S.BrandRow.ActualHeight
      $r['h' + $size[1]] = @{ gap = [Math]::Round((Top $S.NavHome) - $brandEnd, 1); navEnd = (Top $S.NavScroll) + $S.NavScroll.ActualHeight; card = (Top $S.ContactCard); cardEnd = (Top $S.ContactCard) + $S.ContactCard.ActualHeight
        version = (Top $S.RailVersion); versionEnd = (Top $S.RailVersion) + $S.RailVersion.ActualHeight; navShown = $S.NavScroll.ActualHeight }
    }
    # As the window opens (39 of its height are its title bar and edges), with someone to ask.
    $S.ContactName.Text = 'Pat Smith'; $S.contactText = 'pat@example.com'
    Lay ($w.Width - 16) ($w.Height - 39) 39
    $r.opens = @($S.NavScroll.ExtentHeight, $S.NavScroll.ViewportHeight)
    # At any height from 700, with no one to ask, a short name and address, and long ones.
    $r.bars = @(foreach ($c in @('', ''), @('Pat Smith', 'pat@example.com'), @('Alexandria Example-Thompson', ('alexandria.thompson.helpdesk@' + 'computers.example.com'))) {
      $S.ContactName.Text = $c[0]; $S.contactText = $c[1]
      for ($h = 700; $h -le 900; $h += 10) { Lay 1100 ($h - 39) 39; if ($S.NavScroll.ExtentHeight -gt $S.NavScroll.ViewportHeight) { $c[0] + ' at ' + $h } }
    })
    ConvertTo-Json -Compress -Depth 4 -InputObject $r`);
  // A full window: 46 between them (it was 28, too close); a short one: 30 (it was 14).
  assert.ok(out.h900.gap >= 44, 'a full window: clear space under the name (' + out.h900.gap + ')');
  assert.ok(out.h600.gap >= 28, 'a short window: still clear space under the name (' + out.h600.gap + ')');
  for (const [k, h] of [['h900', 900], ['h600', 600]]) {
    const o = out[k];
    assert.ok(o.navShown > 80, k + ': the page list has room (it scrolls if it needs to)');
    assert.ok(o.navEnd <= o.card + 0.5, k + ': the list ends above "Need a hand?"');
    assert.ok(o.cardEnd <= o.version + 0.5 && o.cardEnd - o.card > 80, k + ': the card ends above the version line');
    assert.ok(o.versionEnd <= h, k + ': the version line is inside the window');
  }
  assert.ok(out.opens[0] <= out.opens[1], 'as the window opens the whole list shows, without a scroll bar: ' + out.opens);
  assert.deepEqual(out.bars, [], 'no scroll bar in a higher or lower window either');
  const xaml = fs.readFileSync(path.join(WIN, 'QacWindow.xaml.ps1'), 'utf8');
  assert.match(xaml, /<StackPanel x:Name="NavList" Margin="0,46,0,0">/, 'the window starts with the same space Update-QacSidebarFit gives a full window');
});

// Settings > About (2.6.3): small, at the end of the Settings footer line; a box in the app's own style
// with the QAC badge and exactly these words. The version and its release date come from the app
// (QacCommon.ps1), never typed in; a name only, no email, phone or web address.
const ABOUT_WORDS = ['Guard & Guide for Windows', 'Version 9.9.9, released 20 December 2026',
  'Checks this computer, helps keep it up to date, and teaches how to stay safe online.',
  'Your checks stay on this computer. They are never sent anywhere.',
  'It has no ads and nothing to buy. No one from Guard & Guide will ever call you.',
  'It works with the protection this computer already has. It is not an antivirus, and it is not made by Microsoft.',
  'Free to use and share, under the MIT License.',
  'Made by ColinG',
  'Craft and Logic Studio'];
test('Settings > About: a small button at the end of the footer line opens a box with exactly its words and one Close button (Esc closes it too)', { skip, timeout: 120000 }, () => {
  const xaml = fs.readFileSync(path.join(WIN, 'QacWindow.xaml.ps1'), 'utf8');
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  const common = fs.readFileSync(path.join(WIN, 'QacCommon.ps1'), 'utf8');
  // The release date: the line tools/set-version.js writes, right after the version.
  assert.match(common, /^\$script:QacVersion = '[0-9.]+'\r?\n# The release date of this version \(written by tools\/set-version\.js from CHANGELOG\.md\)\.\r?\n\$script:QacReleaseDate = '\d{4}-\d{2}-\d{2}'\r?$/m);
  const out = helpers(appFns(['Show-QacAbout', 'Close-QacAbout']) + `
    Add-Type -AssemblyName PresentationFramework; . '${path.join(WIN, 'QacWindow.xaml.ps1')}'
    $w = [Windows.Markup.XamlReader]::Parse($script:QacXaml)
    $script:QacVersion = '9.9.9'; $script:QacReleaseDate = '2026-12-20'
    $script:QS = @{}
    foreach ($n in 'BtnAbout', 'AboutOverlay', 'AboutVersion', 'BtnAboutClose', 'Overlay', 'AboutLine') { $script:QS[$n] = $w.FindName($n) }
    $S = $script:QS
    $script:texts = New-Object System.Collections.ArrayList; $script:buttons = New-Object System.Collections.ArrayList; $script:images = 0
    function Read-Box($el) {
      if ($el -is [Windows.Controls.TextBlock] -and $el.Text) { [void]$script:texts.Add($el.Text) }
      if ($el -is [Windows.Controls.Button]) { [void]$script:buttons.Add([string]$el.Content + '|' + [Windows.Automation.AutomationProperties]::GetAutomationId($el)) }
      if ($el -is [Windows.Controls.Image]) { $script:images++ }
      foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-Box $ch } }
    }
    $before = [string]$S.AboutOverlay.Visibility
    Show-QacAbout
    $shown = [string]$S.AboutOverlay.Visibility; $help = [Windows.Automation.AutomationProperties]::GetHelpText($S.BtnAboutClose)
    Read-Box $S.AboutOverlay
    Close-QacAbout
    $closed = [string]$S.AboutOverlay.Visibility
    # The footer line: the words, then About.
    $line = $S.AboutLine.Children[1]
    $foot = @($line.Children | ForEach-Object { if ($_ -is [Windows.Controls.TextBlock]) { 'text:' + $_.Text } else { 'button:' + [string]$_.Content + '|' + [Windows.Automation.AutomationProperties]::GetAutomationId($_) + '|' + ($_.Style -eq $w.FindResource('Plain')) } })
    # Above the page and the sidebar, under the questions (so a question asked while it is open shows on top).
    $root = $w.Content; $kids = @($root.Children)
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ before = $before; shown = $shown; closed = $closed; help = $help; texts = @($script:texts); buttons = @($script:buttons); images = $script:images
      foot = @($foot); credit = @(foreach ($n in 'AboutMaker', 'AboutCredit') { [string]$w.FindName($n).HorizontalAlignment; [string]$w.FindName($n).TextAlignment; $w.FindName($n).Margin.Top }); span = [Windows.Controls.Grid]::GetColumnSpan($S.AboutOverlay); order = @([array]::IndexOf($kids, $S.AboutOverlay), [array]::IndexOf($kids, $S.Overlay)) }`);
  assert.equal(out.before, 'Collapsed', 'closed until About is pressed');
  assert.equal(out.shown, 'Visible');
  assert.equal(out.closed, 'Collapsed', 'Close closes it');
  assert.deepEqual(out.texts, ABOUT_WORDS, 'exactly these words, in this order');
  assert.equal(out.help, ABOUT_WORDS.join('\n'), 'a screen reader says them with the button');
  assert.deepEqual(out.buttons, ['Close|AboutClose'], 'one button: Close');
  assert.equal(out.images, 1, 'the QAC badge');
  assert.deepEqual([...out.credit.slice(0, 2), ...out.credit.slice(3, 5)], Array(4).fill('Center'), 'the maker and the studio, each on a line by itself, centred');
  assert.ok(out.credit[2] >= 16, 'a little space above the two'); assert.ok(out.credit[5] <= 4, 'the studio right under the maker');
  assert.deepEqual(out.foot, ['text:Made to help keep your computer safe and up to date', 'button:About|About|True'], 'About, small, at the end of the footer line');
  assert.equal(out.span, 2, 'over the sidebar and the page');
  assert.ok(out.order[0] >= 0 && out.order[0] < out.order[1], 'under the questions');
  for (const w of out.texts) assert.doesNotMatch(w, /@|https?:|www\.|\.(com|ca|org|net)\b|\d{3}[-. ]\d{4}/, 'no email, phone or web address: ' + w);
  assert.match(xaml, /<Image x:Name="AboutLogo"/);
  assert.match(app, /\$win\.FindName\('AboutLogo'\)\.Source = \$logo/, 'the same badge as the sidebar');
  // Esc closes it (unless a question is on top), and the focus goes back to About.
  assert.match(app, /\$win\.Add_PreviewKeyDown\(\{ param\(\$s, \$e\) if \(\$e\.Key -eq 'Escape' -and \$script:QS\.AboutOverlay\.Visibility -eq 'Visible' -and \$script:QS\.Overlay\.Visibility -ne 'Visible'\) \{ \$e\.Handled = \$true; Close-QacAbout \} \}\)/);
  assert.match(app.match(/function Close-QacAbout \{[\s\S]*?\r?\n\}/)[0], /\[void\]\$S\.BtnAbout\.Focus\(\)/);
  assert.match(app, /\$S\.BtnAbout\.Add_Click\(\{ Show-QacAbout \}\)/);
  assert.match(app, /\$S\.BtnAboutClose\.Add_Click\(\{ Close-QacAbout \}\)/);
  assert.match(app, /'about' \{ Show-Page 'settings'; Update-SettingsPage; Show-QacAbout \}/, 'a picture of it: -PreviewScreen about');
  assert.match(app, /-PreviewScreen [^\r\n]*\|about\|/);
});

// In a small window, or with larger text, a box can have more words than room.
test('About and the questions: the arrow and page keys scroll words that do not fit, from the button that has the focus; opened again, they start at the first line', { skip, timeout: 120000 }, () => {
  const out = sidebarLab(appFns(['Show-QacDialog', 'Show-QacAbout']) + `
    $h = (New-Object Windows.Interop.WindowInteropHelper $w).EnsureHandle()   # never shown
    function Press($el, [string]$k) { $e = New-Object Windows.Input.KeyEventArgs ([Windows.Input.Keyboard]::PrimaryDevice, [Windows.Interop.HwndSource]::FromHwnd($h), 0, [Windows.Input.Key]$k); $e.RoutedEvent = [Windows.Input.Keyboard]::KeyDownEvent; $el.RaiseEvent($e); Lay 1100 420 }
    foreach ($n in 'AboutOverlay', 'AboutVersion', 'BtnAboutClose', 'Overlay', 'DlgTitle', 'DlgScroll', 'DlgText', 'DlgItems', 'GradeScale', 'DlgNo', 'DlgYes') { $S[$n] = $w.FindName($n) }
    $r = [ordered]@{}
    foreach ($box in @('AboutOverlay', 'AboutScroll', 'BtnAboutClose', { Show-QacAbout }), @('Overlay', 'DlgScroll', 'DlgYes', { Show-QacDialog 'Stop?' ('Words that do not fit. ' * 60) 'Stop' '' })) {
      $o = $w.FindName($box[0]); $sv = $w.FindName($box[1]); & $box[3]; Lay 1100 420
      $r[$box[0]] = @($sv.ScrollableHeight) + @(foreach ($k in 'Down', 'Up', 'PageDown', 'PageUp', 'PageDown') { Press $w.FindName($box[2]) $k; $sv.VerticalOffset })
      $o.Visibility = 'Collapsed'; & $box[3]; Lay 1100 420; $r[$box[0]] += $sv.VerticalOffset
      $o.Visibility = 'Collapsed'
    }
    ConvertTo-Json -Compress -InputObject $r`);
  for (const box of ['AboutOverlay', 'Overlay']) {
    const [hidden, down, up, pageDown, pageUp, left, again] = out[box];
    assert.ok(hidden > 0 && down > 0 && up === 0 && pageDown > down && pageUp === 0 && left > 0 && again === 0, box + ': ' + out[box]);
  }
});

test('Settings > About: the version line says the release date in English whatever the language, or just the version when there is no good date', { skip, timeout: 120000 }, () => {
  const out = helpers(`$r = [ordered]@{}
    $r.now = Get-QacVersionLine
    foreach ($c in 'tr-TR', 'de-DE', 'ja-JP') { [Threading.Thread]::CurrentThread.CurrentCulture = $c; [Threading.Thread]::CurrentThread.CurrentUICulture = $c; $r[$c] = Get-QacVersionLine '2.6.3' '2026-12-20' }
    $r.jan = Get-QacVersionLine '2.6.3' '2027-01-05'
    $r.none = Get-QacVersionLine '2.6.3' ''
    $r.bad = Get-QacVersionLine '2.6.3' '2026-13-40'
    $r.words = Get-QacVersionLine '2.6.3' 'soon'
    $r.us = Get-QacVersionLine '2.6.3' '12/20/2026'
    $r.studio = Get-QacStudioLine
    $r.studioNext = Get-QacStudioLine '2027-01-05'
    $r.studioNone = @('', 'soon', '12/20/2026') | ForEach-Object { Get-QacStudioLine $_ }
    ConvertTo-Json -Compress -InputObject $r`);
  const common = fs.readFileSync(path.join(WIN, 'QacCommon.ps1'), 'utf8');
  const v = common.match(/\$script:QacVersion = '([0-9.]+)'/)[1];
  const d = common.match(/\$script:QacReleaseDate = '(\d{4})-(\d{2})-(\d{2})'/);
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  assert.equal(out.now, 'Version ' + v + ', released ' + Number(d[3]) + ' ' + months[Number(d[2]) - 1] + ' ' + d[1], 'from the app\'s own version and date');
  for (const c of ['tr-TR', 'de-DE', 'ja-JP']) assert.equal(out[c], 'Version 2.6.3, released 20 December 2026', c);
  assert.equal(out.jan, 'Version 2.6.3, released 5 January 2027', 'the day without a leading zero');
  for (const k of ['none', 'bad', 'words', 'us']) assert.equal(out[k], 'Version 2.6.3', k + ': just the version');
  // The line above the version in the sidebar: the year of this version, not one typed in.
  assert.equal(out.studio, d[1] + ' Craft and Logic Studio');
  assert.equal(out.studioNext, '2027 Craft and Logic Studio', 'a version released in a new year says that year');
  assert.deepEqual(out.studioNone, Array(3).fill('Craft and Logic Studio'), 'no good date: no year');
  assert.match(fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8'), /\$S\.RailStudio\.Text = Get-QacStudioLine/);
});

// Following the work (2.6.3): the check page keeps the part being checked in view, with the shared
// rule of collect\WindowParts.ps1 (never fighting the person's scrolling; tested in update.test.js).
test('the check page follows the part being checked, and shows a new check and what went wrong from the top', () => {
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /\$S\.checkFollow = New-QacFollow \$S\.CheckScreen/);
  const rows = app.match(/function Update-GroupRows \{[\s\S]*?\r?\n\}/)[0];
  assert.match(rows, /\$working = \$null/, 'no row from before');
  assert.match(rows, /if \(\$gs\.state -eq 'running'\) \{ \$working = \$row \}/);
  assert.match(rows, /if \(\$working -and \$S\.checking\) \{ Invoke-QacFollow \$S\.checkFollow \$working \}/);
  assert.match(app, /Show-Page 'checking'\r?\n\s*Reset-QacFollow \$S\.checkFollow\r?\n\s*\$S\.CheckScreen\.ScrollToTop\(\)/, 'a new check starts at the top');
  const err = app.match(/function Show-ErrorScreen[\s\S]*?\r?\n\}/)[0];
  assert.match(err, /Reset-QacFollow \$S\.checkFollow\r?\n\s*\$S\.CheckScreen\.ScrollToTop\(\)/, 'what went wrong shows at the top');
});

// The update screens (collect\UpdateWindow.ps1) are drawn in the app's look: the theme goes on after the
// window parts load, and the page parts the look uses are loaded before the update screens are.
test('the update screens are in the QAC look: the app turns the theme on before it shows them', () => {
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  const at = (x) => app.indexOf(x);
  const parts = at("'collect\\WindowParts.ps1'"), theme = at("Set-QacTheme 'qac'"), pages = at("'QacPages.ps1'"), upd = at("'collect\\Update-Windows.ps1'");
  assert.ok(parts > 0 && theme > parts, 'the theme is turned on after WindowParts.ps1 is loaded');
  assert.ok(pages > 0 && upd > pages && upd > theme, 'the look and its parts are ready before the update screens load');
  const uw = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1'), 'utf8');
  assert.match(uw, /function Test-QacLook \{ return \(\$script:QacTheme -eq 'qac' -and/, 'only the qac theme reshapes the screens');
});

const pageNames = ['home', 'home-first', 'overview', 'overview-first', 'history', 'history-detail', 'history-run', 'score', 'checking', 'checking-error', 'settings', 'updates', 'overview-failed', 'passwords', 'passwords-empty', 'ai', 'dialog'];
test('each page of the window draws (pictures for a look; saved in the test folder)', { skip, timeout: 280000 }, (t) => {
  // (Connected from a phone, or not connected: then a picture can be blank.)
  if (helpers('Add-Type -AssemblyName PresentationFramework; [int][Windows.SystemParameters]::PrimaryScreenWidth') < 1200) return t.skip('this screen is too small');
  const tmp = tmpDir('qac-pics-');
  try {
    for (const name of pageNames) {
      const png = path.join(tmp, name + '.png');
      const r = ps(['-File', path.join(WIN, 'QacApp.ps1'), '-Preview', png, '-PreviewScreen', name], { env: Object.assign({}, process.env, { QAC_DATA_DIR: tmp, QAC_PREVIEW_SIZE: '1100x900' }) });
      assert.equal(r.status, 0, name + ': ' + r.stderr + r.stdout);
      const b = fs.readFileSync(png);
      assert.equal(b.toString('latin1', 1, 4), 'PNG', name);
      assert.ok(b.readUInt32BE(16) >= 900 && b.readUInt32BE(20) >= 600, name + ' is a full window');
      assert.ok(b.length > 8000, name + ' is not blank');
    }
    if (process.env.QAC_PICS_DIR) for (const name of pageNames) fs.copyFileSync(path.join(tmp, name + '.png'), path.join(process.env.QAC_PICS_DIR, 'qac-win-' + name + '.png'));
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

// ---------------------------------------------------------------- real clicks (opens the window on screen)

test('the whole flow by real clicks (UI Automation): Home, Start (check, then the dry-run updates), check again, the report, History, Settings, close', { skip: skip || (process.env.QAC_UI_TESTS !== '1' && 'set QAC_UI_TESTS=1 (it opens a window on the screen)'), timeout: 590000 }, () => {
  const tmp = tmpDir('qac-ui-');
  const id = crypto.randomBytes(4).toString('hex');
  const env = Object.assign({}, process.env, {
    QAC_INSTALL_DIR: path.join(tmp, 'Program Files', 'Guard and Guide'),
    QAC_DATA_DIR: path.join(tmp, 'ProgramData', 'Guard and Guide'),
    QAC_STARTMENU_DIR: path.join(tmp, 'Programs'),
    QAC_UNINSTALL_KEY: 'HKCU:\\Software\\QacTest' + id + '\\Uninstall\\QACComputerUpdater',
    QAC_TASK_PREFIX: 'QACTEST-' + id + ' ',
    QAC_NO_ELEVATE: '1'
  });
  try {
    // The files as the installer exe unpacks them (it installs from there).
    const win = path.join(tmp, 'unpacked');
    const pay = ps(['-File', path.join(ROOT, 'tools', 'qac-build', 'windows-payload.ps1'), '-Out', win]);
    assert.equal(pay.status, 0, pay.stdout + pay.stderr);
    fs.copyFileSync(path.join(ROOT, 'apps', 'install', 'Install Guard and Guide ' + fs.readFileSync(path.join(ROOT, 'VERSION'), 'utf8').trim() + ' (not signed).exe'), path.join(win, 'Uninstall Guard and Guide.exe'));
    const inst = ps(['-File', path.join(win, 'qac', 'install', 'Install-QacWindows.ps1'), '-Unattended'], { env, timeout: 200000 });
    assert.equal(inst.status, 0, inst.stdout + inst.stderr);
    const exe = path.join(env.QAC_INSTALL_DIR, 'Guard and Guide.exe');
    assert.ok(fs.existsSync(exe) && fs.existsSync(env.QAC_DATA_DIR), 'the installer made the program and the data folder');
    const shots = path.join(tmp, 'shots');
    const r = ps(['-File', path.join(LAUNCHER, 'drive-qac-window.ps1'), '-Exe', exe, '-Data', env.QAC_DATA_DIR, '-Shots', shots, '-TaskPrefix', env.QAC_TASK_PREFIX], { env, timeout: 540000 });
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /PASS/);
    const pics = fs.readdirSync(shots).filter((f) => /\.png$/.test(f));
    assert.ok(pics.length >= 12, 'a picture at each step');
    if (process.env.QAC_PICS_DIR) for (const f of pics) fs.copyFileSync(path.join(shots, f), path.join(process.env.QAC_PICS_DIR, 'qac-ui-' + f));
  } finally {
    spawnSync('powershell.exe', ['-NoProfile', '-Command', "Remove-Item -Recurse -Force 'HKCU:\\Software\\QacTest" + id + "' -ErrorAction SilentlyContinue; Get-ScheduledTask -TaskName 'QACTEST-" + id + "*' -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue"], { encoding: 'utf8' });
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

// ---------------------------------------------------------------- a real check, saved by the app

test('a real check runs from the program and is saved as checks\\<time>\\scan.json (and nothing else is left behind)', { skip, timeout: 280000 }, () => {
  const tmp = tmpDir('qac-real-');
  try {
    const r = spawnSync(EXE, ['-Auto', 'check'], { encoding: 'utf8', timeout: 260000, env: Object.assign({}, process.env, { QAC_NO_ELEVATE: '1', QAC_DATA_DIR: tmp, QAC_ASSESS_ARGS: '-SkipUpdateScan' }) });
    assert.equal(r.status, 0, 'the app saw a check saved: ' + r.stderr);
    const dirs = fs.readdirSync(path.join(tmp, 'checks'));
    assert.equal(dirs.length, 1);
    assert.match(dirs[0], /^\d{4}-\d\d-\d\d \d{6}$/);
    assert.deepEqual(fs.readdirSync(path.join(tmp, 'checks', dirs[0])), ['scan.json'], 'only scan.json, no temp file');
    const scan = JSON.parse(fs.readFileSync(path.join(tmp, 'checks', dirs[0], 'scan.json'), 'utf8'));
    assert.equal(scan.schema, 'checkup/1');
    assert.equal(scan.platform, 'windows');
    assert.ok(scan.os && scan.device && scan.security && scan.software);
    assert.deepEqual(fs.readdirSync(tmp).sort(), ['checks'], 'no other folder, copy or list was made');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

// Every change of the score has a named cause on the changes card: a problem
// that got worse or better, a check left as it is by choice, one not counted this time or counted
// again (the model's changes lists). Before, a score drop with only a worse problem showed no line.
test('changes card: a score change always shows its cause (worse, better, left as they are, not in the score, now in the score)', { skip, timeout: 120000 }, () => {
  const Engine = require('../apps/core/app/engine.js');
  const base = JSON.parse(fs.readFileSync(path.join(ROOT, 'test', 'fixtures', 'samples', 'windows10-post.json'), 'utf8'));
  // (Whether updates are waiting could not be asked: then only the date of the last one counts, over 45 days and over 120.)
  Object.assign(base.updates, { lastInstalled: '2026-08-10T10:00:00Z', scanned: false });
  const a = JSON.parse(JSON.stringify(base)); a.collectedAt = '2026-11-20T10:00:00Z';
  const b = JSON.parse(JSON.stringify(base)); b.collectedAt = '2026-12-20T10:00:00Z';
  b.security.firewall = { enabled: null };
  const m = Engine.reportModel([{ at: a.collectedAt, scan: a }, { at: b.collectedAt, scan: b }], []);
  const c = m.changes;
  assert.ok(c.scoreAfter < c.scoreBefore && !c.fixed.length && !c.newProblems.length && c.worse.length && c.notCounted.length, 'a drop with only worse and not-counted causes: ' + JSON.stringify(c));
  const syn = { from: '2026-11-15T10:00:00Z', afterUpdate: false, scoreBefore: 60, scoreAfter: 70, fixed: [], newProblems: [], worse: [], better: ['Battery is worn'],
    leftAlone: ['Unwanted programs'], notCounted: [], nowCounted: ['Firewall'], stillOpen: 2, updated: [] };
  const out = withPages(lookLoad + `
    function Get-Card($ch) { $p = New-Object Windows.Controls.StackPanel; Add-QacChanges $p @{ changes = $ch }; $script:texts.Clear(); Read-QacPage $p; return ,@($script:texts) }
    $real = $env:QAC_T_REAL | ConvertFrom-Json
    $syn = $env:QAC_T_SYN | ConvertFrom-Json
    ConvertTo-Json -Compress -Depth 6 -InputObject @{ real = (Get-Card $real.changes); syn = (Get-Card $syn) }`,
  { QAC_T_REAL: JSON.stringify({ score: m.score, grade: m.grade, lastChecked: m.lastChecked, changes: c }), QAC_T_SYN: JSON.stringify(syn) });
  const show = (x) => x.join(' | ');
  for (const w of c.worse) assert.ok(out.real.includes('Worse: ' + w), 'a worse problem is named: ' + show(out.real));
  for (const n of c.notCounted) assert.ok(out.real.includes('Not in the score this time: ' + n), 'a check not counted is named: ' + show(out.real));
  assert.ok(out.syn.includes('Better, with more to do: Battery is worn') && out.syn.includes('Left as they are, by choice: Unwanted programs') && out.syn.includes('Now in the score: Firewall'), show(out.syn));
  // The Mac app uses the same words.
  const mac = fs.readFileSync(path.join(ROOT, 'apps', 'mac', 'src', 'QacPages.m'), 'utf8');
  for (const w of ['Better, with more to do: ', 'Now in the score: ', 'Worse: ', 'Left as they are, by choice: ', 'Not in the score this time: ']) assert.ok(mac.includes('@"' + w + '"'), 'the Mac says "' + w + '" too');
});
