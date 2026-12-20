'use strict';
// The QAC apps' report model: the JavaScript model (apps/core/app/engine.js reportModel, run by the Mac app)
// and its PowerShell port (apps/windows/QacEngine.ps1, run by the Windows app) must give the same
// structure for the same input. The kb.json the port reads must be current.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { spawnSync } = require('child_process');
const Engine = require('../apps/core/app/engine.js');

const ROOT = path.join(__dirname, '..');
const sample = (f) => JSON.parse(fs.readFileSync(path.join(ROOT, 'test', 'fixtures', 'samples', f), 'utf8'));
const PS_FILE = path.join(ROOT, 'apps', 'windows', 'QacEngine.ps1');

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
// Problems whose found words start with "No" as an ordinary word (not the answer to a Yes/No question).
function NO_WORDS(s) {
  s.network.wifi.security = 'Open'; s.security.antivirus = []; s.security.defender = { antivirusEnabled: false, realtime: false };
  s.backup = { oneDriveSignedIn: false, oneDriveFolderBackup: false, fileHistoryConfigured: false };
}
// The Windows 10 sample on a current Windows 11; clean: with nothing left to do.
function WIN11(scan, clean) {
  return mutate(scan, (s) => {
    Object.assign(s.os, { name: 'Windows 11 Home', version: '10.0.26200', build: 26200, displayVersion: '25H2', ubr: 7000 });
    if (!clean) return;
    s.battery.fullChargeCapacity = s.battery.designCapacity; s.network.wifi.signal = 90;
    s.accounts = s.accounts.filter((a) => a.name !== 'Mike');
    s.storage.disks[0].type = 'SSD'; s.storage.system.type = 'SSD';
    s.software.apps = s.software.apps.filter((a) => !/uTorrent|Office/i.test(a.name)); s.software.appUpdates.list = [];
  });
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
    ['mac update that installed Homebrew first', [check(mPre.collectedAt, mPre), check(mPost.collectedAt, mPost)], mUpd.runs.map((r) => Object.assign({}, r, {
      steps: [{ key: 'homebrew', state: 'done', message: 'Installed Homebrew 7.0.21. It keeps the apps it installs up to date.' }].concat(r.steps || []) }))],
    ['mac update where Homebrew was already there', [check(mPost.collectedAt, mPost)], mUpd.runs.map((r) => Object.assign({}, r, {
      steps: [{ key: 'homebrew', state: 'done', message: 'Homebrew is already on this Mac.' }].concat(r.steps || []) }))],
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
    // High scores (the condition and headline follow the grade): A with nothing left, A and B with something left.
    ['windows 11, grade A, nothing left', [check(wPost.collectedAt, WIN11(wPost, true))], []],
    ['windows 11, grade A, things left', [check(wPost.collectedAt, WIN11(wPost, false))], []],
    ['windows 11, grade B, things left', [check(wPost.collectedAt, mutate(WIN11(wPost, false), (s) => { s.network.wifi.security = 'Open'; s.backup = { oneDriveSignedIn: true, oneDriveFolderBackup: false, fileHistoryConfigured: false }; s.updates.pausedUntil = '2027-02-01T00:00:00Z'; }))], []],
    ['unreadable check is left out', [check('not a date', wPre), { at: wPre.collectedAt, scan: null }, check(wPost.collectedAt, wPost)], []],
    ['encryption off on a laptop (an optional step)', [check(wPost.collectedAt, mutate(wPost, (s) => { s.device.chassis = 'laptop'; s.security.encryption = { enabled: false, shellValue: 1 }; }))], []],
    ['mac with FileVault off', [check(mPost.collectedAt, mutate(mPost, (s) => { s.security.encryption = { enabled: false }; }))], []],
    ['update run stopped: no restore point', [check(wPre.collectedAt, wPre), check(wPost.collectedAt, wPost)], [{
      startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T16:13:00Z', restartNeeded: false,
      steps: [{ key: 'restore-point', state: 'failed', message: 'Could not make a restore point (Access is denied), so nothing was updated.' }],
      programs: [{ name: 'Zoom Workplace', id: 'Zoom.Zoom', action: 'update', version: '6.2.11', available: '7.2.51704', result: 'skipped', code: null, message: 'Not started: no restore point could be made' }] }]]
  ];
  // Each kind of problem with its own words (variants), and the checks that changed with them.
  const later = (scan, fn) => mutate(scan, (s) => { s.collectedAt = '2026-12-20T10:00:00Z'; fn(s); });
  const w8 = (s) => { s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; };
  list.push(
    ['a problem appears between two checks', [check(wPost.collectedAt, wPost), check('2026-12-20T10:00:00Z', later(wPost, (s) => {
      s.security.autoLogin = { enabled: true, user: 'pat' }; s.network.hosts = { entries: [{ ip: '203.0.113.5', host: 'www.paypal.com' }] }; s.security.firewall.enabled = false; s.security.firewall.profiles = { Domain: true, Private: false, Public: false };
    }))], []],
    ['windows: firewall off only for workplace networks, password stored, restart, not activated', [check(wPost.collectedAt, mutate(wPost, (s) => {
      s.security.firewall.enabled = false; s.security.firewall.profiles = { Domain: false, Private: true, Public: true };
      s.security.autoLogin = { enabled: true, storedPassword: true }; s.updates.rebootPending = true; s.os.activated = false; s.security.guestEnabled = true;
    }))], []],
    ['windows: firewall off for home networks, legacy BIOS, Home encryption', [check(wPost.collectedAt, mutate(wPost, (s) => {
      w8(s); s.win11.indicators = []; s.security.firewall.enabled = false; s.security.firewall.profiles = { Domain: true, Private: false, Public: true };
      s.device.firmwareMode = 'Legacy BIOS'; s.security.secureBoot = false; s.device.chassis = 'laptop'; s.security.encryption = { enabled: false, status: 'FullyDecrypted', protection: 'Off' };
    }))], []],
    ['windows 11 readiness: newest result by release, TPM turned off', [check(wPre.collectedAt, mutate(wPre, (s) => {
      w8(s); s.security.tpm = { present: false }; s.win11.indicators = [{ key: 'GE25H2', upgEx: 'Green', redReason: 'None' }, { key: 'NI23H2', upgEx: 'Red', redReason: 'TpmVersion UefiSecureBoot' }];
    }))], []],
    ['windows: open Wi-Fi, no backup, no antivirus ("No" kept in the detail)', [check(wPost.collectedAt, mutate(wPost, NO_WORDS))], []],
    ['windows 11 readiness: an old red result the scan rules out', [check(wPre.collectedAt, mutate(wPre, (s) => {
      w8(s); s.security.secureBoot = true; s.win11.indicators = [{ key: 'UNV', upgEx: 'Red', redReason: 'TpmVersion UefiSecureBoot' }, { key: 'NI22H2', upgEx: 'Green', redReason: 'None' }];
    }))], []],
    ['windows: Defender with an old virus list, WEP Wi-Fi, update scan error', [check(wPost.collectedAt, mutate(wPost, (s) => {
      s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true }]; s.security.defender = { antivirusEnabled: true, realtime: true, signatureAgeDays: 30 };
      s.network.wifi.security = 'WEP'; s.updates.scanned = false; s.updates.scanError = 'Windows Update took too long to answer';
    }))], []],
    ['mac: damaged part of macOS, Apple update server, SIP partly off, auto updates off', [check(mPre.collectedAt, mutate(mPre, (s) => {
      s.os.scripting = 'broken'; s.software.appUpdates = { tool: 'index', checked: false, reason: 'parts' }; s.updates.scanned = false;
      s.updates.scanError = 'could not reach Apple (check the internet connection)'; s.security.sip = true;
      s.security.sipStatus = 'System Integrity Protection status: enabled (Custom Configuration).\n\nConfiguration:\n\tKext Signing: disabled'; s.updates.autoUpdate = { check: '0' };
    }))], []],
    ['mac 10.15, up to date for two months, Homebrew answered late', [check('2026-12-16T10:00:00Z', mutate(mPre, (s) => {
      s.collectedAt = '2026-12-16T10:00:00Z'; s.os.version = '10.15.7'; s.os.build = '19H2026'; s.device.modelId = 'MacBookPro15,1';
      s.updates.scanned = true; s.updates.pending = []; s.updates.lastInstalled = '2026-10-25T10:00:00Z'; s.updates.autoUpdate = { check: '1', installSecurity: '0' };
      s.security.sip = null; s.security.sipStatus = 'garbled'; s.software.appUpdates = { tool: 'index', checked: true, list: [], detail: 'Homebrew did not answer in time' };
    }))], []],
    ['defender in use: tamper protection off, unwanted apps not blocked, smartscreen off', [check(wPost.collectedAt, mutate(wPost, (s) => {
      s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true, productState: 397568 }];
      s.security.defender = { serviceEnabled: true, antivirusEnabled: true, realtime: true, signatureAgeDays: 0, runningMode: 'Normal', tamperProtected: false, puaProtection: 2 };
      s.security.smartScreen = 'Off';
    })), check('2026-12-20T10:00:00Z', later(wPost, (s) => {
      s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true, productState: 397568 }];
      s.security.defender = { serviceEnabled: true, antivirusEnabled: true, realtime: true, signatureAgeDays: 1, runningMode: 'Normal', tamperProtected: true, puaProtection: 1 };
      s.security.smartScreen = 'RequireAdmin';
    }))], []],
    ['turkish: remote-control and cleaner programs with a capital I', [check(wPost.collectedAt, mutate(wPost, (s) => {
      s.software.apps = s.software.apps.concat([{ name: 'LogMeIn', version: '4.1.0' }, { name: 'IObit Uninstaller', version: '12.0' }, { name: 'Iperius Remote', version: '4.0' }]);
    }))], []],
    ['mac newer than Apple supports (patched), no updates waiting on an old system', [check(mPost.collectedAt, mutate(mPost, (s) => {
      s.os.version = '15.7.2'; s.os.build = '24G325'; s.updates.scanned = true; s.updates.pending = [];
    })), check('2026-12-20T10:00:00Z', later(mPost, (s) => { s.updates.scanned = true; s.updates.pending = []; }))], []],
    ['mac: an app\'s own uninstaller is part of that app; one without its app is its own', [check(mPost.collectedAt, mutate(mPost, (s) => {
      s.software.apps = s.software.apps.concat([{ name: 'Torch', version: '25.0', bundleId: 'com.torch.browser', signer: 'unsigned', location: null },
        { name: 'Uninstall Torch', version: '1.0', bundleId: 'com.torch.uninstall', signer: 'unsigned', location: null },
        { name: 'Paintbrush Uninstaller', version: '1.0', bundleId: 'com.example.pbu', signer: 'unsigned', location: null }]);
    }))], []],
    // macOS 10.12's awk once turned an empty proxy into " "; QAC Mac Guardian itself (not signed by a known
    // developer) on the Mac; a Time Machine date macOS would not let the check read.
    ['mac: blank proxy values, the QAC Mac Guardian itself, Time Machine date hidden', [check(mPost.collectedAt, mutate(mPost, (s) => {
      s.network = { proxy: { enabled: false, server: ' ', autoConfigUrl: ' ' }, hosts: { total: 0, entries: [] } };
      s.software.apps = s.software.apps.concat([{ name: 'QAC Mac Guardian', version: '1.0.2', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null },
        { name: 'Not QAC', version: '1.0', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null }]);
      s.backup = { timeMachine: { destinations: 1, latest: null, dateUnreadable: true }, iCloudSignedIn: false };
    }))], []]
  );
  fixtures().forEach(([name, scan]) => list.push(['fixture ' + name, [check(scan.collectedAt || '2026-12-10T12:00:00Z', scan)], []]));
  return list;
}
// The scenarios also run with the input as the Windows app reads it: JavaScriptSerializer's own
// types (Dictionary, Int32 and Decimal numbers), not the port's Q-FromJson ones.
const RAW_CASES = ['check, update, check (windows 10)', 'mac check, update, check', 'windows 10 with extended security updates',
  'a problem appears between two checks', 'windows 11 readiness: newest result by release, TPM turned off',
  'defender in use: tamper protection off, unwanted apps not blocked, smartscreen off', 'mac 10.15, up to date for two months, Homebrew answered late'];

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
  assert.doesNotMatch(text, /Prepared (for|by)/);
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

test('JS report model: the condition and the headline follow the grade, never only what is left', () => {
  const HEAD = {
    A: ['Your computer is in great shape', 'Your computer is in great shape: a few things can make it even better'],
    B: ['Your computer is in good shape', 'Your computer is in good shape: a few things can make it better'],
    C: ['Your computer is in fair shape: a few things need attention', 'Your computer is in fair shape: a few things need attention'],
    D: ['Your computer has some important problems', 'Your computer has some important problems'],
    F: ['Your computer has some important problems', 'Your computer has some important problems']
  };
  const COND = { A: 'good', B: 'good', C: 'fair', D: 'poor', F: 'poor' };
  const seen = new Set();
  for (const [name, checks, updates] of scenarios()) {
    const m = Engine.reportModel(checks, updates);
    if (!/^[A-F]$/.test(m.grade || '')) continue;
    const left = m.counts.warn + m.counts.fail > 0;
    seen.add(m.grade + (left ? '+' : ''));
    assert.equal(m.condition, COND[m.grade], name + ': condition for grade ' + m.grade);
    assert.equal(m.headline, HEAD[m.grade][left ? 1 : 0], name + ': headline for grade ' + m.grade + (left ? ' with something left' : ''));
  }
  for (const want of ['A', 'A+', 'B+', 'C+', 'F+']) assert.ok(seen.has(want), want + ' is among the scenarios: ' + [...seen].join(' '));
  // A score in the 90s with things left: great, never fair (as it was when anything left made it fair).
  const w = sample('windows10-post.json');
  const m = Engine.reportModel([check(w.collectedAt, WIN11(w, false))], []);
  assert.ok(m.score >= 90 && m.score < 100 && m.attention.length, m.score + ' ' + m.attention.length);
  assert.equal(m.condition, 'good');
  assert.equal(m.headline, 'Your computer is in great shape: a few things can make it even better');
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
      // As the app reads its files (QacCommon.ps1 Read-QacJsonFile): JavaScriptSerializer's own types.
      '$ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue; $ser.RecursionLimit = 200',
      '$rawNames = @(' + RAW_CASES.map((n) => "'" + n.replace(/'/g, "''") + "'").join(', ') + ')',
      '$raw = New-Object System.Collections.ArrayList',
      'foreach ($c in $ser.DeserializeObject([System.IO.File]::ReadAllText(' + JSON.stringify(input).replace(/^"|"$/g, "'") + ', [System.Text.Encoding]::UTF8))) { if ($rawNames -contains $c["name"]) { [void]$raw.Add([ordered]@{ name = $c["name"]; model = (Get-QacReportModel -Checks $c["checks"] -Updates $c["updates"]) }) } }',
      // On a Turkish Windows "I" lower-cases to a dotless i; the model must not change (regular expressions made afresh).
      '[System.Threading.Thread]::CurrentThread.CurrentCulture = New-Object System.Globalization.CultureInfo "tr-TR"',
      '$RxCache.Clear(); $QacRxs.Clear(); $BrRxCache.Clear(); $QacRepCache.Clear()',
      '$turkish = New-Object System.Collections.ArrayList',
      'foreach ($c in $cases) { if ($c["name"] -like "turkish*" -or $rawNames -contains $c["name"]) { [void]$turkish.Add([ordered]@{ name = $c["name"]; model = (Get-QacReportModel -Checks $c["checks"] -Updates $c["updates"]) }) } }',
      '[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture',
      '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8',
      '[Console]::Out.Write((Q-JsonText ([ordered]@{ cases = $out.ToArray(); raw = $raw.ToArray(); turkish = $turkish.ToArray() })))'
    ].join('\r\n'));
    const r = spawnSync(PS, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', maxBuffer: 512 * 1024 * 1024 });
    assert.equal(r.status, 0, 'PowerShell failed: ' + (r.stderr || '').slice(0, 2000));
    const all = JSON.parse(r.stdout);
    const got = all.cases;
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
    const named = (n) => cases.find((c) => c[0] === n);
    assert.equal(all.raw.length, RAW_CASES.length);
    assert.ok(all.turkish.length > RAW_CASES.length);
    for (const [kind, list] of [['as the app reads it', all.raw], ['on a Turkish Windows', all.turkish]]) {
      for (const x of list) {
        const d = firstDiff(asJson(Engine.reportModel(named(x.name)[1], named(x.name)[2])), x.model);
        if (d) bad.push(x.name + ' (' + kind + ') -> ' + d);
      }
    }
    assert.deepEqual(bad, []);
    t.diagnostic('slowest: ' + slowest + ' ms per check (' + slowName + ')');
    assert.ok(slowest < 2000, 'the slowest model took ' + slowest + ' ms per check');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('reportModel runs in a bare JavaScript context (as the Mac app loads it in JavaScriptCore)', () => {
  // A new context has no require, module, process, Buffer or console: only the language itself.
  const ctx = vm.createContext({});
  vm.runInContext(fs.readFileSync(path.join(ROOT, 'apps', 'core', 'app', 'kb.js'), 'utf8'), ctx, { filename: 'kb.js' });
  vm.runInContext(fs.readFileSync(path.join(ROOT, 'apps', 'core', 'app', 'engine.js'), 'utf8'), ctx, { filename: 'engine.js' });
  assert.equal(vm.runInContext('typeof require + typeof module + typeof process + typeof Buffer', ctx), 'undefinedundefinedundefinedundefined');
  const wPre = sample('windows10-pre.json');
  const wPost = sample('windows10-post.json');
  const checks = [check(wPre.collectedAt, wPre), check(wPost.collectedAt, wPost)];
  const updates = sample('windows10-update.json');
  ctx.__in = JSON.stringify({ checks, updates });
  const got = vm.runInContext('JSON.stringify(QacReportEngine.reportModel(JSON.parse(__in).checks, JSON.parse(__in).updates))', ctx);
  assert.deepEqual(JSON.parse(got), asJson(Engine.reportModel(checks, updates)));
});

test('engine.js, kb.js and password.js avoid syntax that JavaScriptCore on macOS 10.12 cannot load', () => {
  for (const f of ['engine.js', 'kb.js', 'password.js']) {
    const src = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'app', f), 'utf8');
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
  const files = ['engine.js', 'kb.js', 'password.js'].map((f) => path.join(ROOT, 'apps', 'core', 'app', f));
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

test('engine: a blank proxy is no proxy, the QAC Mac Guardian is never an unusual program, a hidden Time Machine date is unknown', () => {
  const s = JSON.parse(JSON.stringify(sample('mac-2011-post.json')));
  s.network = { proxy: { enabled: false, server: ' ', autoConfigUrl: ' \t' }, hosts: { total: 0, entries: [] } };
  s.software.apps = s.software.apps.concat([{ name: 'QAC Mac Guardian', version: '1.0.2', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null },
    { name: 'Not QAC', version: '1.0', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null }]);
  s.backup = { timeMachine: { destinations: 1, latest: null, dateUnreadable: true }, iCloudSignedIn: false };
  const by = (id) => Engine.checks(Engine.prepare(s), new Date(s.collectedAt)).find((c) => c.id === id);
  assert.notEqual(by('web-redirect').status, 'warn', 'a proxy of only spaces is no proxy: ' + by('web-redirect').value);
  assert.doesNotMatch(String(by('web-redirect').value), /proxy/);
  const unusual = String(by('unusual-apps').value);
  assert.doesNotMatch(unusual, /QAC Mac Guardian/);
  assert.match(unusual, /Not QAC/, 'only QAC Mac Guardian itself (its ID and its name) is left out');
  assert.deepEqual([by('backup').status, by('backup').value], ['unknown', 'Time Machine is set up; macOS did not let the check read when it last backed up']);
  // A real proxy is still found, and Time Machine with no destination is still "no backup".
  s.network.proxy = { enabled: true, server: ' 10.0.0.5:3128 ' };
  s.backup.timeMachine = { destinations: 0, latest: null, dateUnreadable: true };
  assert.match(by('web-redirect').value, /a proxy at 10\.0\.0\.5:3128\)/);
  assert.equal(by('backup').status, 'fail');
});

test('QAC model: a check that is not fine is headed by what is wrong (KB.qacProblems), a fine one by its name', () => {
  const KB = require('../apps/core/app/kb.js');
  const mac = sample('mac-2011-pre.json');
  const m = Engine.reportModel([check(mac.collectedAt, mac)], []);
  const byId = (list, id) => list.find((x) => x.id === id);
  assert.equal(byId(m.attention, 'os-support').title, 'System no longer gets security fixes');
  // Safari and Chrome that macOS 10.12 can no longer update: not "out of date" (there is no update).
  assert.equal(byId(m.attention, 'browsers').title, 'Web browsers can no longer be updated');
  assert.equal(byId(m.attention, 'firewall').title, 'Firewall is off');
  const ck = Engine.checks(Engine.prepare(mac), new Date(mac.collectedAt));
  for (const a of m.attention) {
    const k = ck.find((x) => x.id === a.id);
    const p = (k.variant && KB.qacProblems[a.id + '/' + k.variant]) || KB.qacProblems[a.id];
    assert.ok(p, 'no problem heading for ' + a.id);
    assert.equal(a.title, typeof p === 'string' ? p : p[a.status], a.id);
  }
  const items = m.sections.flatMap((s) => s.items);
  for (const k of items.filter((x) => x.status === 'pass')) assert.ok(!Object.values(KB.qacProblems).some((p) => p === k.title || (p && p[k.status] === k.title)), 'a fine check keeps its name: ' + k.id);
  const w = sample('windows10-pre.json');
  const mw = Engine.reportModel([check(w.collectedAt, w)], []);
  assert.equal(byId(mw.attention, 'updates-auto').title, 'Automatic updates are off');
  assert.equal(byId(mw.attention, 'browsers').title, 'A web browser is out of date');
  // Every heading belongs to a real check (and "id/variant" to a variant the engine sets).
  const ids = new Set(items.concat(mw.sections.flatMap((s) => s.items)).map((x) => x.id));
  const src = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'app', 'engine.js'), 'utf8');
  for (const key of Object.keys(KB.qacProblems).concat(Object.keys(KB.qacActions))) {
    const [id, variant] = key.split('/');
    assert.ok(ids.has(id) || src.includes("add('" + id + "'"), 'names an unknown check: ' + key);
    if (variant) assert.ok(src.includes("variant = '" + variant + "'"), 'names a variant the engine never sets: ' + key);
  }
});

// A scan changed for one scenario (a copy).
const wPostWith = (fn) => mutate(sample('windows10-post.json'), fn);
const macWith = (fn) => mutate(sample('mac-2011-pre.json'), fn);
const one = (scan) => Engine.reportModel([check(scan.collectedAt, scan)], []);
const item = (m, id) => m.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === id);

test('QAC model: "what changed" names a new problem by the same heading as "what needs attention"', () => {
  const before = sample('windows10-post.json');
  const after = mutate(before, (s) => {
    s.collectedAt = '2026-12-20T10:00:00Z';
    s.security.autoLogin = { enabled: true, user: 'pat' };
    s.network.hosts = { entries: [{ ip: '203.0.113.5', host: 'www.paypal.com' }] };
  });
  const m = Engine.reportModel([check(before.collectedAt, before), check(after.collectedAt, after)], []);
  assert.ok(m.changes.newProblems.length >= 1, JSON.stringify(m.changes));
  for (const t of m.changes.newProblems) assert.ok(m.attention.some((a) => a.title === t), 'not an attention heading: ' + t);
  assert.ok(m.changes.newProblems.includes('Signs in without a password'), JSON.stringify(m.changes.newProblems));
  assert.ok(!m.changes.newProblems.includes('Password needed to sign in'));
  // Going back the other way: what was fixed keeps the check's name.
  const back = Engine.reportModel([check(after.collectedAt, after), check('2026-12-21T10:00:00Z', mutate(before, (s) => { s.collectedAt = '2026-12-21T10:00:00Z'; }))], []);
  assert.ok(back.changes.fixed.includes('Password needed to sign in'), JSON.stringify(back.changes.fixed));
});

test('QAC model: no detail under a problem heading starts with a Yes or No that would read as denying it', () => {
  const scans = [sample('windows10-pre.json'), sample('mac-2011-pre.json'),
    wPostWith((s) => { s.security.autoLogin = { enabled: true, storedPassword: true }; s.updates.rebootPending = true; s.os.activated = false; })];
  for (const scan of scans) {
    const m = one(scan);
    for (const a of m.attention) assert.doesNotMatch(a.detail, /^(yes|no)(?:[:,]|$)/i, a.id + ': ' + a.detail);
  }
  // "No" as an ordinary word stays: dropping it would say the opposite under the problem heading.
  const bare = one(wPostWith(NO_WORDS));
  assert.equal(item(bare, 'backup').status, 'fail');
  assert.equal(item(bare, 'backup').detail, 'No backup found');
  assert.equal(item(bare, 'antivirus').status, 'fail');
  assert.match(item(bare, 'antivirus').detail, /^No active antivirus/);
  assert.equal(item(bare, 'wifi-security').title, 'Wi-Fi is not protected');
  assert.match(item(bare, 'wifi-security').detail, /^No password/);
  assert.equal(item(one(sample('mac-2011-pre.json')), 'auto-login').detail, 'Signs in automatically as pat');
  assert.match(item(one(sample('mac-2011-pre.json')), 'storage-type').detail, /^Spinning hard drive \(/);
  const w = one(scans[2]);
  assert.equal(item(w, 'auto-login').detail, 'Signs in automatically and the password is stored in plain text');
  assert.equal(item(w, 'reboot').detail, '');
  // Fine checks keep their answer, and the check's own words stay in its value.
  assert.equal(item(one(sample('windows10-post.json')), 'storage-type').status, 'warn');
  assert.match(Engine.checks(Engine.prepare(scans[2]), new Date(scans[2].collectedAt)).find((k) => k.id === 'auto-login').value, /^No: /);
});

test('QAC model: a TPM turned off on a processor Windows 11 supports is in "what needs attention" with the step', () => {
  const byId = (list, id) => list.find((x) => x.id === id);
  const off = one(mutate(sample('windows10-pre.json'), (s) => { s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.security.tpm = { present: false }; }));
  const a = byId(off.attention, 'tpm');
  assert.ok(a, JSON.stringify(off.attention.map((x) => x.id)));
  assert.equal(a.status, 'warn');
  assert.equal(a.title, 'Security chip (TPM) is off or missing');
  assert.equal(a.detail, 'Not found: it may be turned off in the startup settings');
  assert.match(a.action, /Turn on the security chip \(TPM\)/);
  // An older processor: nothing the person can turn on, so it stays a note.
  const old = one(mutate(sample('windows10-pre.json'), (s) => { s.device.cpu = 'Intel(R) Core(TM) i5-6200U CPU @ 2.30GHz'; s.security.tpm = { present: false }; }));
  assert.ok(!byId(old.attention, 'tpm'));
  assert.equal(item(old, 'tpm').action, '');
});

test('QAC model: Mac update steps fit the macOS version (App Store on 10.13 and older, Software Update after)', () => {
  const old = one(sample('mac-2011-pre.json'));
  for (const id of ['updates-pending', 'os-latest']) {
    assert.match(item(old, id).action, /App Store/, id);
    assert.doesNotMatch(item(old, id).action, /Software Update/, id);
  }
  const autoOff = one(macWith((s) => { s.updates.autoUpdate = { check: '0' }; }));
  assert.match(item(autoOff, 'updates-auto').action, /System Preferences, then App Store/);
  const mojave = one(macWith((s) => { s.os.version = '10.15.7'; s.os.build = '19H2026'; s.device.modelId = 'MacBookPro15,1'; s.updates.autoUpdate = { check: '0' }; }));
  assert.match(item(mojave, 'updates-pending').action, /Software Update/);
  assert.match(item(mojave, 'updates-auto').action, /Software Update/);
});

test('QAC model: each kind of problem gets advice that can be followed', () => {
  // A browser that cannot be updated on this macOS: not "update your web browser".
  const mac = one(sample('mac-2011-pre.json'));
  assert.match(item(mac, 'browsers').action, /no longer updated/);
  assert.doesNotMatch(item(mac, 'browsers').action, /^Update your web browser/);
  // An upgrade that is itself out of support says so; a Mac with no supported macOS is not told to move to one.
  assert.match(item(mac, 'os-latest').detail, /no longer gets security fixes either/);
  assert.match(item(mac, 'os-support').action, /No macOS that Apple supports on this Mac/);
  // Part of macOS damaged: what to do, and the program check points at the heading people see.
  const parts = one(macWith((s) => { s.os.scripting = 'broken'; s.software.appUpdates = { tool: 'index', checked: false, reason: 'parts' }; }));
  assert.match(item(parts, 'mac-parts').action, /Recovery/);
  assert.match(item(parts, 'app-updates').detail, /Part of macOS is damaged/);
  // iCloud is not suggested as the fix for "only iCloud".
  assert.doesNotMatch(item(mac, 'backup').action, /iCloud/);
  // Legacy BIOS: never "turn on Secure Boot" (Windows would stop starting).
  const legacy = one(wPostWith((s) => { s.device.firmwareMode = 'Legacy BIOS'; s.security.secureBoot = false; s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.win11.indicators = []; }));
  assert.match(item(legacy, 'secure-boot').action, /Do not change its startup settings yourself/);
  assert.match(item(legacy, 'os-latest').detail, /drive is converted to the newer startup mode/);
  assert.match(item(legacy, 'os-latest').action, /Ask someone who knows computers/);
  // Windows 10 on extended security updates: not "soon".
  const esu = one(sample('windows10-post.json'));
  assert.equal(item(esu, 'os-support').title, 'System only gets extended security fixes');
  // Antivirus on but out of date: not "turn on"; Defender's own steps for Defender.
  const pre = one(sample('windows10-pre.json'));
  assert.match(item(pre, 'antivirus').action, /^Let your virus protection update/);
  const def = one(wPostWith((s) => { s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true }]; s.security.defender = { antivirusEnabled: true, realtime: true, signatureAgeDays: 30 }; }));
  assert.match(item(def, 'antivirus').action, /Protection updates/);
  // Automatic sign-in with the password stored: the real steps, and the stored password named.
  const al = one(wPostWith((s) => { s.security.autoLogin = { enabled: true, storedPassword: true }; }));
  assert.match(item(al, 'auto-login').action, /netplwiz/);
  assert.match(item(al, 'auto-login').action, /saved where other programs can read it/);
  assert.match(one(wPostWith((s) => { s.security.guestEnabled = true; })).attention.find((a) => a.id === 'guest').action, /Account is disabled/);
  // WEP has a password: not "not protected"; and someone else's Wi-Fi gets advice too.
  const wep = one(wPostWith((s) => { s.network.wifi.security = 'WEP'; }));
  assert.equal(item(wep, 'wifi-security').title, 'Wi-Fi protection is easy to break');
  assert.match(item(wep, 'wifi-security').action, /not your own Wi-Fi/);
});

test('QAC model: Mac program updates are described without the tool names (Homebrew)', () => {
  const m = one(macWith((s) => { s.software.appUpdates = { tool: 'index', checked: true, list: [], detail: 'Homebrew did not answer in time' }; }));
  assert.equal(item(m, 'app-updates').detail, 'All up to date. Some programs could not be checked.');
  const t = one(macWith((s) => { s.software.appUpdates = { tool: 'homebrew', checked: false, reason: 'timeout' }; }));
  assert.equal(item(t, 'app-updates').detail, 'Not checked: looking for newer versions took too long');
  const k = Engine.checks(Engine.prepare(macWith((s) => { s.software.appUpdates = { tool: 'homebrew', checked: true, list: [] }; })), new Date());
  assert.equal(k.find((x) => x.id === 'app-updates').value, 'All up to date (checked with Homebrew)', 'the check keeps the tool name');
  assert.doesNotMatch(JSON.stringify(one(macWith((s) => { s.software.appUpdates = { tool: 'homebrew', checked: true, list: [] }; })).sections), /Homebrew/);
});

test('QAC model: Windows Home with encryption off may still have Device Encryption', () => {
  const m = one(wPostWith((s) => { s.device.chassis = 'laptop'; s.os.edition = 'Core'; s.security.encryption = { enabled: false, status: 'FullyDecrypted', protection: 'Off' }; }));
  assert.equal(m.optional.length, 1);
  assert.equal(m.optional[0].detail, 'Off');
  assert.match(m.optional[0].action, /^If this PC has Device Encryption/);
});