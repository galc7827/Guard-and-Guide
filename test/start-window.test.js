'use strict';
// The start window on Windows (collect/StartWindow.ps1, opened by "Start Check-Up (Windows).cmd"):
// the launcher, the progress lines the check-up writes for the window (Assess-Windows.ps1 -Ui),
// and pictures of every screen. Driving the real window with clicks (tools/drive-start-window.ps1)
// opens windows on the screen, so it runs only with CHECKUP_UI_TESTS=1.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const COLLECT = path.join(ROOT, 'collect');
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

test('Start Check-Up (Windows).cmd asks for administrator permission and opens the window with no console left', () => {
  const t = fs.readFileSync(path.join(ROOT, 'Start Check-Up (Windows).cmd'), 'utf8');
  assert.match(t, /^powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command /m, 'the launcher\'s own window is hidden at once');
  assert.match(t, /-File \\"' \+ \$env:CHECKUP_SCRIPT \+ '\\" -Start'/, 'the path goes through the environment, so any folder name works');
  assert.match(t, /try \{ Start-Process -FilePath powershell\.exe -ArgumentList \$a -Verb RunAs -WindowStyle Hidden -ErrorAction Stop \}/);
  assert.match(t, /catch \{ Start-Process -FilePath powershell\.exe -ArgumentList \$a -WindowStyle Hidden \}/, 'with No at the prompt it still opens, with fewer checks');
  assert.ok(!/\bpause\b/i.test(t), 'nothing waits for a key');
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

    // Every screen of the window, with this BEFORE check-up on the "stick".
    for (const screen of ['choose', 'after', 'update', 'scan', 'done', 'updated', 'error']) {
      const png = path.join(k.tmp, screen + '.png');
      const p = assess(['-Start', '-DataDir', k.data, '-BackupDir', k.bk, '-Preview', png, '-PreviewScreen', screen], { timeout: 120000 });
      assert.equal(p.status, 0, screen + ': ' + p.stderr + p.stdout);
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
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(ROOT, 'tools', 'drive-start-window.ps1'), '-Kit', ROOT, '-Work', k.tmp],
      { encoding: 'utf8', timeout: 880000 });
    assert.match(r.stdout, /ALL OK\s*$/, r.stdout + r.stderr);
  } finally { fs.rmSync(k.tmp, { recursive: true, force: true }); }
});
