'use strict';
// The QAC apps' report model: the JavaScript model (app/engine.js reportModel, run by the Mac app)
// and its PowerShell port (qac/windows/QacEngine.ps1, run by the Windows app) must give the same
// structure for the same input. The kb.json the port reads must be current.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { spawnSync } = require('child_process');
const Engine = require('../app/engine.js');

const ROOT = path.join(__dirname, '..');
const sample = (f) => JSON.parse(fs.readFileSync(path.join(ROOT, 'samples', f), 'utf8'));
const PS_FILE = path.join(ROOT, 'qac', 'windows', 'QacEngine.ps1');

function findPowerShell() {
  // Windows PowerShell 5.1 only: it is what the app runs on (QacEngine.ps1 reads JSON with .NET
  // Framework's serializer, which PowerShell 7 does not have), so the parity is checked there.
  const names = process.platform === 'win32' ? ['powershell'] : [];
  for (const n of names) {
    const r = spawnSync(n, ['-NoProfile', '-Command', '$PSVersionTable.PSVersion.Major'], { encoding: 'utf8' });
    if (r.status === 0) return n;
  }
  return null;
}
const PS = findPowerShell();

// ---- the scenarios: [name, checks, updates]
function check(at, scan) { return { at, scan }; }
function mutate(scan, fn) { const s = JSON.parse(JSON.stringify(scan)); fn(s); return s; }
function fixtures() {
  const dir = path.join(__dirname, 'fixtures', 'qac-model');
  if (!fs.existsSync(dir)) return [];
  return fs.readdirSync(dir).filter((f) => /\.json$/.test(f)).sort().map((f) => [f.replace(/\.json$/, ''), JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'))]);
}
function scenarios() {
  const wPre = sample('windows10-pre.json');
  const wPost = sample('windows10-post.json');
  const wUpd = sample('windows10-update.json');
  const mPre = sample('mac-2011-pre.json');
  const mPost = sample('mac-2011-post.json');
  const mUpd = sample('mac-2011-update.json');
  const old = mutate(wPre, (s) => { s.collectedAt = '2026-11-12T10:20:00Z'; });
  const list = [
    ['no checks, no updates', [], []],
    ['no checks, update runs only', [], wUpd.runs],
    ['one check (windows 10 before)', [check(wPre.collectedAt, wPre)], []],
    ['one check (windows 10 after)', [check(wPost.collectedAt, wPost)], []],
    ['check, update, check (windows 10)', [check(wPre.collectedAt, wPre), check(wPost.collectedAt, wPost)], wUpd],
    ['three checks, newest first in the input', [check(wPost.collectedAt, wPost), check(old.collectedAt, old), check(wPre.collectedAt, wPre)], wUpd.runs],
    ['two checks, no update between', [check(old.collectedAt, old), check(wPre.collectedAt, wPre)], []],
    ['mac one check (before)', [check(mPre.collectedAt, mPre)], []],
    ['mac check, update, check', [check(mPre.collectedAt, mPre), check(mPost.collectedAt, mPost)], mUpd],
    ['mac after only, with the update', [check(mPost.collectedAt, mPost)], mUpd.runs],
    ['ignored programs', [check(wPre.collectedAt, wPre), check(wPost.collectedAt, wPost)], wUpd.runs.concat([{
      startedAt: '2026-12-10T21:13:00Z', finishedAt: '2026-12-10T21:14:00Z', steps: [],
      programs: [{ name: 'uTorrent', id: 'BitTorrent.uTorrent', action: 'ignore', version: '', available: '', result: 'done', code: 0, message: '' },
        { name: 'Microsoft Office Home and Student 2016', id: '', action: 'ignore', version: '', available: '', result: 'done', code: 0, message: '' }] }])],
    ['ignored then updated again (no longer ignored)', [check(wPost.collectedAt, wPost)], [
      { startedAt: '2026-12-10T21:00:00Z', finishedAt: '2026-12-10T21:01:00Z', steps: [], programs: [{ name: 'uTorrent', id: 'BitTorrent.uTorrent', action: 'ignore', result: 'done', code: 0, message: '' }] },
      { startedAt: '2026-12-10T21:05:00Z', finishedAt: '2026-12-10T21:06:00Z', steps: [], programs: [{ name: 'uTorrent', id: 'BitTorrent.uTorrent', action: 'remove', result: 'failed', code: 1603, message: 'x' }] }]],
    ['offline errors in an update run', [check(wPre.collectedAt, wPre), check(wPost.collectedAt, wPost)], [{
      startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T16:40:00Z', restartNeeded: false,
      steps: [{ key: 'windows-updates', state: 'failed', message: 'Windows Update failed (0x80072ee7).' }, { key: 'restore-point', state: 'done', message: 'Made a restore point' }],
      programs: [{ name: 'Zoom Workplace', id: 'Zoom.Zoom', action: 'update', version: '6.2.11', available: '7.2.51704', result: 'failed', code: -1978335189, message: 'No internet' },
        { name: 'CCleaner', id: 'Piriform.CCleaner', action: 'remove', version: '6.29', available: '', result: 'done', code: 0, message: 'Removed' }] }]],
    ['dry run only is ignored', [check(wPre.collectedAt, wPre)], [{ startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T16:20:00Z', dryRun: true, steps: [], programs: [{ name: 'X', action: 'remove', result: 'done' }] }]],
    ['failing disk', [check(wPre.collectedAt, mutate(wPre, (s) => { s.storage.system.health = 'Unhealthy'; s.storage.system.predictFailure = true; s.storage.system.freeGB = 3; }))], []],
    ['windows 10 with extended security updates', [check(wPost.collectedAt, wPost)], []],
    ['unreadable check is left out', [check('not a date', wPre), { at: wPre.collectedAt, scan: null }, check(wPost.collectedAt, wPost)], []],
    ['encryption off on a laptop (an optional step)', [check(wPost.collectedAt, mutate(wPost, (s) => { s.device.chassis = 'laptop'; s.security.encryption = { enabled: false, shellValue: 1 }; }))], []],
    ['mac with FileVault off', [check(mPost.collectedAt, mutate(mPost, (s) => { s.security.encryption = { enabled: false }; }))], []],
    ['update run stopped: no restore point', [check(wPre.collectedAt, wPre), check(wPost.collectedAt, wPost)], [{
      startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T16:13:00Z', restartNeeded: false,
      steps: [{ key: 'restore-point', state: 'failed', message: 'Could not make a restore point (Access is denied), so nothing was updated.' }],
      programs: [{ name: 'Zoom Workplace', id: 'Zoom.Zoom', action: 'update', version: '6.2.11', available: '7.2.51704', result: 'skipped', code: null, message: 'Not started: no restore point could be made' }] }]]
  ];
  fixtures().forEach(([name, scan]) => list.push(['fixture ' + name, [check(scan.collectedAt || '2026-12-10T12:00:00Z', scan)], []]));
  return list;
}

const asJson = (v) => JSON.parse(JSON.stringify(v));
function firstDiff(a, b, p) {
  p = p || '$';
  if (a === b || (a == null && b == null)) return null;
  if (typeof a === 'number' && typeof b === 'number' && Math.abs(a - b) < 1e-9) return null;
  if (a == null || b == null || typeof a !== typeof b || Array.isArray(a) !== Array.isArray(b)) return p + ': ' + JSON.stringify(a) + ' vs ' + JSON.stringify(b);
  if (Array.isArray(a)) {
    if (a.length !== b.length) return p + ': length ' + a.length + ' vs ' + b.length;
    for (let i = 0; i < a.length; i++) { const d = firstDiff(a[i], b[i], p + '[' + i + ']'); if (d) return d; }
    return null;
  }
  if (typeof a === 'object') {
    for (const k of new Set(Object.keys(a).concat(Object.keys(b)))) { const d = firstDiff(a[k], b[k], p + '.' + k); if (d) return d; }
    return null;
  }
  return p + ': ' + JSON.stringify(a) + ' vs ' + JSON.stringify(b);
}

test('kb.json is current', () => {
  const r = spawnSync(process.execPath, [path.join(ROOT, 'tools', 'export-kb.js'), '--check'], { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
});

test('JS report model: shape, wording and plain content', () => {
  const wPre = sample('windows10-pre.json');
  const wPost = sample('windows10-post.json');
  const m = Engine.reportModel([check(wPre.collectedAt, wPre), check(wPost.collectedAt, wPost)], sample('windows10-update.json'));
  assert.deepEqual(Object.keys(m), ['version', 'platform', 'score', 'grade', 'headline', 'condition', 'heldDownBy', 'lastChecked', 'computer', 'counts', 'attention', 'optional', 'sections', 'programs', 'changes', 'history']);
  assert.equal(m.platform, 'windows');
  assert.equal(m.score, 69);
  assert.equal(m.grade, 'C');
  assert.match(m.headline, /^Your computer /);
  assert.equal(m.lastChecked, wPost.collectedAt);
  assert.ok(m.attention.length > 0 && m.attention[0].status === 'fail');
  assert.ok(m.attention.every((a) => (a.status === 'fail' || a.status === 'warn') && a.title && a.action));
  assert.ok(m.sections.length >= 5 && m.sections.every((s) => s.items.length));
  assert.equal(m.changes.afterUpdate, true);
  assert.equal(m.changes.gradeBefore, 'F');
  assert.equal(m.changes.gradeAfter, 'C');
  assert.ok(m.changes.fixed.length > 0 && m.changes.updated.some((t) => /Windows updates/.test(t)));
  assert.deepEqual(m.history.map((h) => h.kind), ['check', 'update', 'update', 'check']);
  const text = JSON.stringify(m);
  assert.doesNotMatch(text, /Prepared (for|by)|[Nn]ickname|technician|\bthe owner\b/);
  assert.doesNotMatch(text, /\bI (checked|fixed|did|could|can)\b|call me|ask me/);
});

test('JS report model: disk encryption is an optional extra step, never needing attention and never scored', () => {
  const w = sample('windows10-post.json');
  const on = mutate(w, (s) => { s.device.chassis = 'laptop'; s.security.encryption = { enabled: true }; });
  const off = mutate(on, (s) => { s.security.encryption = { enabled: false, shellValue: 1 }; });
  const mOn = Engine.reportModel([check(w.collectedAt, on)], []);
  const mOff = Engine.reportModel([check(w.collectedAt, off)], []);
  assert.equal(mOff.score, mOn.score, 'on or off, the score is the same');
  assert.ok(!mOff.attention.some((a) => a.id === 'encryption'), 'not something that needs attention');
  assert.deepEqual(mOff.optional.map((o) => o.id), ['encryption']);
  assert.match(mOff.optional[0].action, /BitLocker|Device Encryption/);
  assert.deepEqual(mOn.optional, []);
  const home = mutate(off, (s) => { s.security.encryption = { enabled: false }; s.os.edition = 'Core'; });
  assert.deepEqual(Engine.reportModel([check(w.collectedAt, home)], []).optional, [], 'not offered where Windows Home has no encryption');
  const m = sample('mac-2011-post.json');
  const mac = Engine.reportModel([check(m.collectedAt, mutate(m, (s) => { s.security.encryption = { enabled: false }; }))], []);
  assert.match(mac.optional[0].action, /FileVault/);
});

test('JS report model: an update run stopped for want of a restore point says nothing was updated', () => {
  const w = sample('windows10-post.json');
  const m = Engine.reportModel([check(w.collectedAt, w)], [{ startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T16:13:00Z', steps: [{ key: 'restore-point', state: 'failed', message: 'x' }],
    programs: [{ name: 'Zoom Workplace', action: 'update', result: 'skipped', message: 'Not started: no restore point could be made' }] }]);
  assert.equal(m.history.find((h) => h.kind === 'update').summary, 'Nothing was updated: no restore point could be made');
});

test('JS report model: first run, one check, ignored programs', () => {
  assert.deepEqual(Engine.reportModel([], []).headline, 'No check yet');
  assert.equal(Engine.reportModel([], []).score, null);
  const w = sample('windows10-post.json');
  assert.equal(Engine.reportModel([check(w.collectedAt, w)], []).changes, null);
  const ig = [{ startedAt: '2026-12-10T21:13:00Z', finishedAt: '2026-12-10T21:14:00Z', steps: [], programs: [{ name: 'uTorrent', id: 'BitTorrent.uTorrent', action: 'ignore', result: 'done', code: 0, message: '' }] }];
  const m = Engine.reportModel([check(w.collectedAt, w)], ig);
  assert.deepEqual(m.programs.leftAlone, ['uTorrent']);
  assert.ok(!m.programs.flagged.some((x) => /utorrent/i.test(x.name)));
});

test('PowerShell model equals the JavaScript model on every scenario', { skip: PS ? false : 'needs Windows PowerShell 5.1, which the app runs on' }, (t) => {
  const cases = scenarios();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-model-'));
  try {
    const input = path.join(tmp, 'cases.json');
    fs.writeFileSync(input, JSON.stringify(cases.map(([name, checks, updates]) => ({ name, checks, updates }))));
    const script = path.join(tmp, 'run.ps1');
    fs.writeFileSync(script, [
      '$ErrorActionPreference = "Stop"',
      '. ' + JSON.stringify(PS_FILE).replace(/^"|"$/g, "'"),
      '$cases = Q-FromJson ([System.IO.File]::ReadAllText(' + JSON.stringify(input).replace(/^"|"$/g, "'") + ', [System.Text.Encoding]::UTF8))',
      '$out = New-Object System.Collections.ArrayList',
      '$null = Get-QacReportModel -Checks $cases[3]["checks"] -Updates $cases[3]["updates"]   # warm-up: the first call compiles the regular expressions',
      '$sw = [System.Diagnostics.Stopwatch]::StartNew()',
      'foreach ($c in $cases) { $t0 = $sw.ElapsedMilliseconds; $m = Get-QacReportModel -Checks $c["checks"] -Updates $c["updates"]; [void]$out.Add([ordered]@{ name = $c["name"]; ms = ($sw.ElapsedMilliseconds - $t0); model = $m }) }',
      '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8',
      '[Console]::Out.Write((Q-JsonText $out.ToArray()))'
    ].join('\r\n'));
    const r = spawnSync(PS, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', maxBuffer: 512 * 1024 * 1024 });
    assert.equal(r.status, 0, 'PowerShell failed: ' + (r.stderr || '').slice(0, 2000));
    const got = JSON.parse(r.stdout);
    assert.equal(got.length, cases.length);
    const bad = [];
    let slowest = 0, slowName = '';
    cases.forEach(([name, checks, updates], i) => {
      const want = asJson(Engine.reportModel(checks, updates));
      const d = firstDiff(want, got[i].model);
      if (d) bad.push(name + ' -> ' + d);
      // The app keeps each check's result (Options.Cache), so what counts is the time for one check.
      const n = Math.max(1, checks.filter((c) => c.scan && !isNaN(Date.parse(c.at))).length);
      if (got[i].ms / n > slowest) { slowest = got[i].ms / n; slowName = name; }
    });
    assert.deepEqual(bad, []);
    t.diagnostic('slowest: ' + slowest + ' ms per check (' + slowName + ')');
    assert.ok(slowest < 2000, 'the slowest model took ' + slowest + ' ms per check');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('reportModel runs in a bare JavaScript context (as the Mac app loads it in JavaScriptCore)', () => {
  // A new context has no require, module, process, Buffer or console: only the language itself.
  const ctx = vm.createContext({});
  vm.runInContext(fs.readFileSync(path.join(ROOT, 'app', 'kb.js'), 'utf8'), ctx, { filename: 'kb.js' });
  vm.runInContext(fs.readFileSync(path.join(ROOT, 'app', 'engine.js'), 'utf8'), ctx, { filename: 'engine.js' });
  assert.equal(vm.runInContext('typeof require + typeof module + typeof process + typeof Buffer', ctx), 'undefinedundefinedundefinedundefined');
  const wPre = sample('windows10-pre.json');
  const wPost = sample('windows10-post.json');
  const checks = [check(wPre.collectedAt, wPre), check(wPost.collectedAt, wPost)];
  const updates = sample('windows10-update.json');
  ctx.__in = JSON.stringify({ checks, updates });
  const got = vm.runInContext('JSON.stringify(CheckupEngine.reportModel(JSON.parse(__in).checks, JSON.parse(__in).updates))', ctx);
  assert.deepEqual(JSON.parse(got), asJson(Engine.reportModel(checks, updates)));
});

test('engine.js, kb.js and password.js avoid syntax that JavaScriptCore on macOS 10.12 cannot load', () => {
  for (const f of ['engine.js', 'kb.js', 'password.js']) {
    const src = fs.readFileSync(path.join(ROOT, 'app', f), 'utf8');
    assert.doesNotMatch(src, /\(\?<[=!]/, f + ': regular expression look-behind');
    assert.doesNotMatch(src, /\(\?<[A-Za-z]/, f + ': named groups');
    assert.doesNotMatch(src, /\?\?|\?\.[A-Za-z(\[]/, f + ': ?? or ?.');
    assert.doesNotMatch(src, /\.matchAll\(|\.replaceAll\(|\.flatMap\(|\.flat\(|Object\.fromEntries|\.finally\(|globalThis|trimStart|trimEnd|\.at\(|Object\.hasOwn\b|Promise\.(allSettled|any)\b|findLast|structuredClone/, f + ': newer library calls');
  }
});

// The oldest JavaScriptCore the Mac app meets is macOS 10.12.6's (Safari 10.1): ES2017. Node's own
// copy of the acorn parser, held to ES2017, must read all three files (no object spread, optional
// catch, newer regular expressions, ...). Skipped if this Node does not carry acorn.
test('engine.js, kb.js and password.js parse as ES2017 (JavaScriptCore of macOS 10.12)', (t) => {
  const code = 'const a = require("internal/deps/acorn/acorn/dist/acorn");'
    + 'const fs = require("fs"), out = [];'
    + 'for (const f of process.argv.slice(1)) { try { a.parse(fs.readFileSync(f, "utf8"), { ecmaVersion: 2017, sourceType: "script" }); out.push("ok"); } catch (e) { out.push(f + ": " + e.message); } }'
    + 'for (const s of ["({...x})", "try {} catch {}", "/(?<=a)b/"]) { try { a.parse(s, { ecmaVersion: 2017 }); out.push("accepted " + s); } catch (e) { out.push("ok"); } }'
    + 'console.log(JSON.stringify(out));';
  const files = ['engine.js', 'kb.js', 'password.js'].map((f) => path.join(ROOT, 'app', f));
  const r = require('child_process').spawnSync(process.execPath, ['--expose-internals', '-e', code].concat(files), { encoding: 'utf8' });
  if (r.status !== 0 && /Cannot find module/.test(r.stderr)) return t.skip('this Node has no acorn inside');
  assert.equal(r.status, 0, r.stderr);
  assert.deepEqual(JSON.parse(r.stdout), ['ok', 'ok', 'ok', 'ok', 'ok', 'ok'], 'each file parses, and newer syntax is refused');
});

test('actions fit the platform: no Windows steps on a Mac, no Apple steps on Windows', () => {
  const mac = Engine.reportModel([check(sample('mac-2011-pre.json').collectedAt, sample('mac-2011-pre.json'))], []);
  const win = Engine.reportModel([check(sample('windows10-pre.json').collectedAt, sample('windows10-pre.json'))], []);
  const acts = (m) => m.sections.reduce((a, s) => a.concat(s.items.map((i) => i.action)), []).filter(Boolean);
  assert.ok(acts(mac).length > 3 && acts(win).length > 3);
  acts(mac).forEach((a) => assert.doesNotMatch(a, /Windows|Start,|Recycle Bin|BitLocker|Defender|File History|OneDrive/, a));
  acts(win).forEach((a) => assert.doesNotMatch(a, /Apple menu|macOS|Time Machine|FileVault|Trash|iCloud|Gatekeeper/, a));
});

test('QAC model: a check that is not fine is headed by what is wrong (KB.qacProblems), a fine one by its name', () => {
  const KB = require('../app/kb.js');
  const mac = sample('mac-2011-pre.json');
  const m = Engine.reportModel([check(mac.collectedAt, mac)], []);
  const byId = (list, id) => list.find((x) => x.id === id);
  assert.equal(byId(m.attention, 'os-support').title, 'System no longer gets security fixes');
  assert.equal(byId(m.attention, 'browsers').title, 'Web browsers are out of date');
  assert.equal(byId(m.attention, 'firewall').title, 'Firewall is off');
  for (const a of m.attention) {
    const p = KB.qacProblems[a.id];
    assert.ok(p, 'no problem heading for ' + a.id);
    assert.equal(a.title, typeof p === 'string' ? p : p[a.status], a.id);
  }
  const items = m.sections.flatMap((s) => s.items);
  for (const k of items.filter((x) => x.status === 'pass')) assert.ok(!Object.values(KB.qacProblems).some((p) => p === k.title || (p && p[k.status] === k.title)), 'a fine check keeps its name: ' + k.id);
  const w = sample('windows10-pre.json');
  const mw = Engine.reportModel([check(w.collectedAt, w)], []);
  assert.equal(byId(mw.attention, 'updates-auto').title, 'Automatic updates are off');
  assert.equal(byId(mw.attention, 'browsers').title, 'A web browser is out of date');
  // Every heading belongs to a real check.
  const ids = new Set(items.concat(mw.sections.flatMap((s) => s.items)).map((x) => x.id));
  const src = fs.readFileSync(path.join(ROOT, 'app', 'engine.js'), 'utf8');
  for (const id of Object.keys(KB.qacProblems)) assert.ok(ids.has(id) || src.includes("add('" + id + "'"), 'qacProblems names an unknown check: ' + id);
});