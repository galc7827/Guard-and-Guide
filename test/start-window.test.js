'use strict';
// The start window on Windows (kit/collect/StartWindow.ps1, opened by "Start Check-Up (Windows).exe" in the stick's Computer Check-Up folder):
// the launcher, the progress lines the check-up writes for the window (Assess-Windows.ps1 -Ui),
// and pictures of every screen. Driving the real window with clicks (tools/drive-start-window.ps1)
// opens windows on the screen, so it runs only with CHECKUP_UI_TESTS=1.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const crypto = require('crypto');
const { spawn, spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const COLLECT = path.join(ROOT, 'kit', 'collect');
const onWindows = process.platform === 'win32';
const read = (f) => fs.readFileSync(path.join(COLLECT, f), 'utf8');
const assess = (args, opts) => spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(COLLECT, 'Assess-Windows.ps1')].concat(args),
  Object.assign({ encoding: 'utf8', timeout: 240000 }, opts));

test('start window scripts are plain ASCII (Windows PowerShell reads files without a BOM as ANSI)', () => {
  for (const f of ['StartWindow.ps1', 'WindowParts.ps1', 'Assess-Windows.ps1']) {
    const b = fs.readFileSync(path.join(COLLECT, f));
    assert.ok(!b.some((x) => x > 127), f + ' has non-ASCII bytes');
  }
});

const EXE = path.join(ROOT, 'kit', 'Computer Check-Up', 'Start Check-Up (Windows).exe');
const LAUNCHER = path.join(ROOT, 'tools', 'launcher');

test('the built launcher matches its source: after a change, run tools/launcher/build.ps1', () => {
  const lines = fs.readFileSync(path.join(LAUNCHER, 'built.sha256'), 'utf8').trim().split(/\r?\n/);
  const files = lines.map((l) => l.slice(66));
  assert.deepEqual(files, ['tools/launcher/Launcher.cs', 'tools/launcher/app.manifest', 'tools/launcher/app.ico', 'kit/Computer Check-Up/Start Check-Up (Windows).exe']);
  for (const l of lines) {
    const file = l.slice(66);
    let b = fs.readFileSync(path.join(ROOT, file));
    if (/\.(cs|manifest)$/.test(file)) b = Buffer.from(b.filter((x) => x !== 13));
    assert.equal(crypto.createHash('sha256').update(b).digest('hex'), l.slice(0, 64), file + ' changed: run tools/launcher/build.ps1');
  }
  assert.ok(!fs.existsSync(path.join(ROOT, 'kit', 'Computer Check-Up', 'Start Check-Up (Windows).cmd')), 'no .cmd launcher, so no black window');
  assert.match(fs.readFileSync(path.join(ROOT, '.gitattributes'), 'utf8'), /^\*\.exe binary/m);
});

test('the launcher asks for permission as "Computer Check-Up" and shows no console', () => {
  const cs = fs.readFileSync(path.join(LAUNCHER, 'Launcher.cs'), 'utf8');
  assert.match(cs, /AssemblyTitle\("Computer Check-Up"\)/);
  assert.match(cs, /up\.Verb = "runas"/);
  assert.match(cs, /catch \(Win32Exception\) \{ \}/, 'with No at the prompt it still opens');
  assert.match(cs, /psi\.UseShellExecute = false;\s*psi\.CreateNoWindow = true;/);
  assert.match(fs.readFileSync(path.join(LAUNCHER, 'app.manifest'), 'utf8'), /level="asInvoker"/);
  // The file description Windows shows in the permission prompt is in the built program.
  assert.ok(fs.readFileSync(EXE).includes(Buffer.from('Computer Check-Up', 'utf16le')));
});

test('the launcher with part of the kit missing says so in a message box', { skip: !onWindows && 'Windows only', timeout: 60000 }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-launch-'));
  try {
    // In the Computer Check-Up folder, as on the stick, with nothing of the kit one folder up.
    fs.mkdirSync(path.join(tmp, 'Computer Check-Up'));
    const exe = path.join(tmp, 'Computer Check-Up', path.basename(EXE));
    fs.copyFileSync(EXE, exe);
    const script = `$p = Start-Process -FilePath '${exe}' -PassThru
$t = ''; for ($i = 0; $i -lt 60 -and -not $t; $i++) { Start-Sleep -Milliseconds 250; $p.Refresh(); $t = $p.MainWindowTitle }
Write-Output $t
Stop-Process -Id $p.Id -Force`;
    const r = spawnSync('powershell.exe', ['-NoProfile', '-Command', script], { encoding: 'utf8', timeout: 50000, env: Object.assign({}, process.env, { CHECKUP_NO_ELEVATE: '1' }) });
    assert.equal(r.stdout.trim(), 'Computer Check-Up', r.stderr);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

// The window's own functions, without the window.
const inWindowScript = (body, env) => new Promise((resolve, reject) => {
  const script = "$ErrorActionPreference = 'Stop'; . '" + path.join(COLLECT, 'StartWindow.ps1') + "'; " + body;
  const p = spawn('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script], { env: Object.assign({}, process.env, env) });
  let out = '';
  let err = '';
  p.stdout.on('data', (d) => { out += d; });
  p.stderr.on('data', (d) => { err += d; });
  p.on('error', reject);
  p.on('close', (code) => (code === 0 ? resolve(out.trim()) : reject(new Error(err || out))));
});

test('the internet check: only the Microsoft test text counts, and it gives up after 5 seconds', { skip: !onWindows && 'Windows only', timeout: 90000 }, async () => {
  const server = http.createServer((q, res) => {
    if (q.url === '/slow') return;
    res.end(q.url === '/ok' ? 'Microsoft Connect Test' : '<html>Sign in to the hotel Wi-Fi</html>');
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const base = 'http://127.0.0.1:' + server.address().port;
  const body = '$j = New-NetCheck; $t = Get-Date; do { $a = Get-NetAnswer $j; Start-Sleep -Milliseconds 100 } while ($null -eq $a); Write-Output ("{0} {1}" -f $a, [int]((Get-Date) - $t).TotalSeconds)';
  try {
    assert.match(await inWindowScript(body, { CHECKUP_NET_URL: base + '/ok' }), /^True /);
    assert.match(await inWindowScript(body, { CHECKUP_NET_URL: base + '/portal' }), /^False /);
    assert.match(await inWindowScript(body, { CHECKUP_NET_URL: 'http://127.0.0.1:1/' }), /^False /);
    assert.match(await inWindowScript(body, { CHECKUP_NET_URL: base + '/slow' }), /^False [45]$/);
  } finally { server.closeAllConnections(); server.close(); }
});

const runOf = (steps, programs, at = '2026-12-14T19:53:00Z') => ({ id: 'r' + at, startedAt: at, finishedAt: at, steps, programs, restartNeeded: false });
const STEP = (key, state, message = '') => ({ key, state, message });
const PROG = (name, result, action = 'update') => ({ name, result, action, message: result === 'failed' ? 'It could not be downloaded.' : '' });
const RUNS = {
  done: [runOf([STEP('restore-point', 'done'), STEP('windows-updates', 'done')], [PROG('7-Zip', 'not-needed'), PROG('VLC', 'skipped')])],
  failed: [runOf([STEP('windows-updates', 'attention', 'Windows Update could not be reached.')], [PROG('Zoom', 'failed'), PROG('7-Zip', 'done')])],
  stopped: [runOf([STEP('restore-point', 'done')], [PROG('Zoom', 'skipped'), PROG('Old game', 'done', 'ignore')])],
  repairOnly: [runOf([STEP('winget', 'done')], [])],
};

test('how the update step went: done, something failed, or nothing changed', { skip: !onWindows && 'Windows only', timeout: 60000 }, async () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-outcome-'));
  try {
    for (const [name, runs] of Object.entries(RUNS)) {
      fs.mkdirSync(path.join(tmp, name));
      fs.writeFileSync(path.join(tmp, name, 'update.json'), JSON.stringify({ version: 1, runs }));
    }
    const out = await inWindowScript(`foreach ($n in 'done','failed','stopped','repairOnly') { $r = Read-UpdateRun ('${tmp}\\' + $n); if (-not $r) { "$n none"; continue }; $o = Get-UpdateOutcome $r; "$n $($o.kind) $(@($o.failed | ForEach-Object { $_.title }) -join ', ')" }`);
    assert.deepEqual(out.split(/\r?\n/).map((l) => l.trim()), ['done done', 'failed failed Windows updates, Update Zoom', 'stopped stopped', 'repairOnly none']);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('without administrator permission it says how to get it, and Next step skips the update', () => {
  const win = read('StartWindow.ps1');
  assert.ok(win.includes("'Needs administrator permission. Close this window and open Start Check-Up again, then press Yes when Windows asks for permission.'"));
  assert.match(win, /if \(\$toDo -and -not \$blockUpdate\) \{ \$next = 'update' \}/);
});

test('the windows use the kit\'s icon and their own place on the taskbar', { skip: !onWindows && 'Windows only', timeout: 60000 }, async () => {
  const out = await inWindowScript("$i = New-KitIcon; $id = ''; [void][CheckupKit.Taskbar]::GetCurrentProcessExplicitAppUserModelID([ref]$id); Write-Output \"$id $($i.Decoder.Frames.Count)\"");
  assert.equal(out, 'ComputerCheckUpKit.CheckUp 7');
});

test('the offline wording and buttons', () => {
  const win = read('StartWindow.ps1');
  for (const s of ['This PC is not connected to the internet',
    "The check-up still works, but without the internet it can''t look for system and program updates. Connect to Wi-Fi first (click the network icon at the bottom right of the screen), then press Check again.",
    'Updates need the internet. Connect to Wi-Fi first (click the network icon at the bottom right of the screen), then press Check again.',
    "'Check again' 'Continue without internet'", "'Check again' 'Cancel'", 'http://www.msftconnecttest.com/connecttest.txt', 'CHECKUP_NET_URL']) assert.ok(win.includes(s), s);
  assert.ok(read('Assess-Windows.ps1').includes("'This PC is not connected to the internet'"));
});

test('every step of the Windows check-up has a group and plain words in the start window', () => {
  const steps = [...read('Assess-Windows.ps1').matchAll(/^Invoke-Section '([^']+)'/gm)].map((m) => m[1]);
  assert.ok(steps.length > 15);
  steps.push('Waiting updates', 'Saving');
  const win = read('StartWindow.ps1');
  const groups = [...win.matchAll(/@\{ title = '[^']+'; steps = @\(([^)]*)\) \}/g)].map((m) => [...m[1].matchAll(/'([^']+)'/g)].map((x) => x[1]));
  assert.equal(groups.length, 6);
  const words = new Set([...win.matchAll(/^    '([^']+)' = '/gm)].map((m) => m[1]));
  for (const s of steps) {
    assert.equal(groups.filter((g) => g.includes(s)).length, 1, s + ' is in one group');
    assert.ok(words.has(s), s + ' has plain words');
  }
  assert.deepEqual(groups.flat().sort(), [...steps].sort(), 'no group lists a step the check-up does not have');
});

const tmpKit = () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-start-'));
  return { tmp, data: path.join(tmp, 'Check-Ups'), bk: path.join(tmp, 'backup') };
};

test('Assess-Windows.ps1 -Ui: a line for each step, the answers typed in the window saved, then every screen pictured', { skip: !onWindows && 'Windows only', timeout: 600000 }, () => {
  const k = tmpKit();
  try {
    const typed = ['Zoë Ñandú', 'Zoë\'s laptop', 'Cleaned the fans', '', '  Showed Zoë how to spot scam calls  '].join('\n');
    const r = assess(['-Phase', 'pre', '-Ui', '-NoOpen', '-SkipUpdateScan', '-DataDir', k.data, '-BackupDir', k.bk, '-Answers', Buffer.from(typed, 'utf8').toString('base64')]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.equal(r.stderr.trim(), '');
    const lines = r.stdout.split(/\r?\n/).filter((l) => l.startsWith('@@CHECKUP@@'));
    for (const l of lines) assert.ok(!/[^\x00-\x7e]/.test(l), 'progress lines are ASCII: ' + l);
    const msgs = lines.map((l) => JSON.parse(l.slice(11)));
    assert.equal(msgs[0].t, 'start');
    assert.equal(msgs[0].phase, 'pre');
    const steps = msgs.filter((m) => m.t === 'step');
    assert.equal(steps.length, msgs[0].total, 'the total is the number of steps');
    assert.equal(steps[steps.length - 1].name, 'Saving');
    const done = msgs[msgs.length - 1];
    assert.equal(done.t, 'done');
    assert.equal(done.phase, 'pre');
    assert.equal(done.onStick, true);
    assert.equal(done.backedUp, true);
    assert.ok(fs.existsSync(done.page), 'the report page is there');
    assert.ok(fs.existsSync(done.file));
    assert.ok(done.quick.length >= 4);
    for (const q of done.quick) {
      assert.ok(q.label && q.value, JSON.stringify(q));
      assert.ok(['good', 'warn', ''].includes(q.tone), JSON.stringify(q));
    }
    const labels = done.quick.map((q) => q.label);
    assert.ok(labels.includes('Windows') && labels.includes('Waiting updates'));
    assert.equal(done.quick.find((q) => q.label === 'Waiting updates').value, 'Not checked');
    assert.ok(!labels.some((l) => /BitLocker|winget|build/i.test(l)), 'plain labels');
    const before = JSON.parse(fs.readFileSync(done.file, 'utf8'));
    assert.deepEqual(before.visit, { owner: 'Zoë Ñandú', nickname: 'Zoë\'s laptop', notes: ['Cleaned the fans', 'Showed Zoë how to spot scam calls'] });

    // Every screen of the window, with this BEFORE check-up on the "stick"; then the screens
    // after an update step that partly failed, and one that was stopped.
    const shots = ['choose', 'after', 'update', 'scan', 'done', 'updated', 'error', 'offline', 'offline-update', 'offline-banner', 'done-noadmin']
      .map((s) => [s, s]).concat([['failed-updated', 'updated'], ['failed-choose', 'after'], ['stopped-updated', 'updated'], ['stopped-choose', 'after']]);
    for (const [name, screen] of shots) {
      const state = name.split('-')[0];
      if (name.includes('-') && RUNS[state]) fs.writeFileSync(path.join(path.dirname(done.file), 'update.json'), JSON.stringify({ version: 1, runs: RUNS[state] }));
      const png = path.join(process.env.CHECKUP_SHOTS || k.tmp, name + '.png');
      const p = assess(['-Start', '-DataDir', k.data, '-BackupDir', k.bk, '-Preview', png, '-PreviewScreen', screen], { timeout: 120000 });
      assert.equal(p.status, 0, name + ': ' + p.stderr + p.stdout);
      assert.equal(p.stderr.trim(), '', screen + ' printed errors: ' + p.stderr);
      const b = fs.readFileSync(png);
      assert.equal(b.subarray(1, 4).toString(), 'PNG', screen);
      assert.ok(b.length > 20000, screen + ' picture is not blank');
    }
  } finally { fs.rmSync(k.tmp, { recursive: true, force: true }); }
});

test('the start window driven by clicks: BEFORE, AFTER, Stop, closing while checking, and the update window', {
  skip: !(onWindows && process.env.CHECKUP_UI_TESTS === '1') && 'opens windows on the screen: set CHECKUP_UI_TESTS=1 on a Windows PC',
  timeout: 900000,
}, () => {
  const k = tmpKit();
  try {
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(ROOT, 'tools', 'drive-start-window.ps1'), '-Kit', path.join(ROOT, 'kit'), '-Work', k.tmp],
      { encoding: 'utf8', timeout: 880000 });
    assert.match(r.stdout, /ALL OK\s*$/, r.stdout + r.stderr);
  } finally { fs.rmSync(k.tmp, { recursive: true, force: true }); }
});
