'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const Engine = require('../app/engine.js');
const Render = require('../app/render.js');

const sample = (f) => JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'samples', f), 'utf8'));
const clone = (o) => JSON.parse(JSON.stringify(o));
const ids = (list) => list.map((x) => x.id);
const texts = (m) => m.changes.map((c) => c.text).join('\n');

test('2011 MacBook Pro: Sierra is unsupported and High Sierra is the ceiling', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  assert.equal(m.osPre.support.state, 'no');
  assert.equal(m.osPre.upgrade.target, '10.13');
  assert.equal(m.osPre.upgrade.atNewest, false);
  assert.equal(m.os.upgrade.atNewest, true);
  assert.equal(m.os.support.state, 'no');
  assert.equal(m.device.name, 'MacBook Pro (13-inch, Early 2011)');
  assert.deepEqual(m.warnings, []);
});

test('2011 MacBook Pro: recommendations cover the browser and hardware limits', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  const r = ids(m.recs);
  for (const id of ['mac-unsupported', 'browser-esr', 'repair-or-replace', 'encryption']) assert.ok(r.includes(id), 'missing rec ' + id);
  assert.equal(m.recs[0].id, 'mac-unsupported');
  // An unsupported Mac needing an SSD, memory and a battery gets one repair-or-replace item, not three.
  for (const id of ['ssd-upgrade', 'ram-upgrade', 'battery']) assert.ok(!r.includes(id), 'folded into repair-or-replace: ' + id);
  const rr = m.recs.find((x) => x.id === 'repair-or-replace');
  assert.equal(rr.title, 'Repair or replace? Put the money toward a new computer');
  assert.match(rr.body, /about 15 years old, needs a solid-state drive \(SSD\), more memory and a new battery\. Because it can no longer get security updates/);
  assert.match(rr.body, /banking or email/);
  assert.ok(!rr.steps.some((x) => /^If you replace it/.test(x)), 'buying advice is already in mac-unsupported');
  assert.match(rr.steps.join('\n'), /If you keep it: Replace the hard drive with an SSD.*up to 16 GB.*Replace the battery/);
  const esr = m.recs.find((x) => x.id === 'browser-esr');
  assert.match(esr.body, /Firefox ESR 115/);
  assert.match(esr.body, /March 2027/);
  // Fixed items must not be recommended again.
  for (const id of ['firewall', 'auto-login', 'guest', 'remote-services', 'remote-tools', 'pups', 'backup']) assert.ok(!r.includes(id), 'unexpected rec ' + id);
});

test('2011 MacBook Pro: the "what I did" list reflects the visit', () => {
  const t = texts(Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json')));
  assert.match(t, /Upgraded from macOS 10\.12\.6 Sierra to macOS 10\.13\.6 High Sierra, the newest version this Mac can run/);
  assert.match(t, /Removed unwanted software: MacKeeper/);
  assert.match(t, /Removed remote-control software: TeamViewer/);
  assert.match(t, /Turned on the firewall/);
  assert.match(t, /Turned off automatic sign-in/);
  assert.match(t, /Set up backups \(Time Machine/);
  assert.match(t, /Freed up 77 GB/);
  assert.doesNotMatch(t, /Changed: /, 'nothing got worse');
});

test('2011 MacBook Pro: score improves and summary mentions the key next step', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  assert.ok(m.scorePost.pct > m.scorePre.pct);
  assert.match(m.summary, /can no longer get security updates/);
});

test('Windows 10 laptop: unsupported before, on ESU after, not Windows 11 capable', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  assert.equal(m.osPre.support.state, 'no');
  assert.equal(m.os.support.state, 'esu');
  assert.equal(m.os.upgrade.elig.verdict, 'no');
  assert.equal(m.device.name, 'Dell Inspiron 5559');
  const r = ids(m.recs);
  assert.ok(r.includes('win10-esu-plan'));
  assert.ok(!r.includes('win11-upgrade'));
  const rr = m.recs.find((x) => x.id === 'repair-or-replace');
  assert.ok(rr && !r.includes('ssd-upgrade') && !r.includes('battery'), 'SSD and battery are offered as repair-or-replace');
  assert.match(rr.body, /This PC, about 8 years old, needs a solid-state drive \(SSD\) and a new battery\. Because it cannot run Windows 11, and Windows 10 updates end on October 12, 2027/);
  assert.doesNotMatch(rr.body, /banking/, 'it still gets updates until 2027');
  assert.match(rr.steps[0], /^If you replace it: pick one that comes with Windows 11, with at least 8 GB of memory/);
  assert.ok(!r.includes('antivirus'), 'Defender is working after the visit');
  assert.ok(!r.includes('disk-space'), '96 GB free is plenty');
});

test('Windows 10 laptop: renamed program counts as an update, McAfee removal is listed', () => {
  const t = texts(Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json')));
  assert.match(t, /WinRAR 6\.02\.0 to 7\.13\.0/);
  assert.doesNotMatch(t, /Removed outdated, unsafe software: WinRAR/);
  assert.match(t, /Installed: Malwarebytes version 5\.2\.10\.204(\n|$)/, 'version is not repeated');
  assert.match(t, /McAfee LiveSafe/);
  assert.match(t, /Removed remote-control software: AnyDesk/);
  assert.match(t, /Installed 4 updates: 2026-12 Cumulative Update,/, 'update titles are shortened');
});

test('Windows 10 before ESU: the out-of-date antivirus is flagged', () => {
  const m = Engine.analyze(sample('windows10-pre.json'));
  const av = m.recs.find((x) => x.id === 'antivirus');
  assert.ok(av, 'antivirus rec');
  assert.match(av.body, /McAfee/);
  assert.equal(m.post, null);
});

test('single snapshot produces checks and recommendations without a diff', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'));
  assert.deepEqual(m.changes, []);
  assert.ok(m.recs.length > 5);
  assert.ok(ids(m.recs).includes('mac-upgrade'));
});

test('different computers produce a warning', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('windows10-post.json'));
  assert.ok(m.warnings.length >= 1);
});

test('free space thresholds scale with drive size', () => {
  const base = sample('windows10-post.json');
  const status = (free, size) => {
    const s = clone(base);
    s.storage.system.freeGB = free;
    s.storage.system.sizeGB = size;
    s.storage.volumes[0].freeGB = free;
    s.storage.volumes[0].sizeGB = size;
    return Engine.analyze(s).checksPre.find((c) => c.id === 'disk-space').status;
  };
  assert.equal(status(96.4, 914), 'pass');
  assert.equal(status(41.2, 914), 'warn');
  assert.equal(status(30, 120), 'pass');
  assert.equal(status(15, 120), 'warn');
  assert.equal(status(6, 120), 'fail');
});

test('cpuWin11 recognizes supported and unsupported processors', () => {
  const cases = [
    ['Intel(R) Core(TM) i5-6200U CPU @ 2.30GHz', false],
    ['Intel(R) Core(TM) i7-4790 CPU @ 3.60GHz', false],
    ['Intel(R) Core(TM) i7-8550U CPU @ 1.80GHz', true],
    ['Intel(R) Core(TM) i7-10700 CPU @ 2.90GHz', true],
    ['12th Gen Intel(R) Core(TM) i5-12400', true],
    ['Intel(R) Core(TM) Ultra 7 155H', true],
    ['AMD Ryzen 5 1600 Six-Core Processor', false],
    ['AMD Ryzen 7 3700X 8-Core Processor', true],
    ['AMD A10-9600P RADEON R5', false]
  ];
  for (const [cpu, want] of cases) assert.equal(Engine.cpuWin11(cpu), want, cpu);
});

test('battery health uses design vs full-charge capacity', () => {
  const pre = sample('windows10-pre.json');
  const c = Engine.analyze(pre).checksPre.find((x) => x.id === 'battery');
  assert.equal(c.status, 'fail');
  assert.match(c.value, /57%/);
});

// A supported Windows 11 PC built from the Windows 10 sample, so only the hardware decides.
function win11Pc(opts) {
  const s = clone(sample('windows10-post.json'));
  Object.assign(s.os, { name: 'Windows 11 Pro', version: '10.0.26200', build: 26200, displayVersion: '25H2', edition: 'Professional' });
  s.device.cpu = 'Intel(R) Core(TM) i5-8265U CPU @ 1.60GHz';
  s.win11 = { indicators: [] };
  s.device.firmwareDate = opts.firmware + '-06-01T00:00:00Z';
  if (!opts.hdd) s.storage.system.type = 'SSD';
  if (!opts.battery) s.battery.fullChargeCapacity = s.battery.designCapacity;
  if (opts.failing) s.storage.system.predictFailure = true;
  if (opts.ram) s.device.ramGB = opts.ram;
  return s;
}
const recIds = (s) => ids(Engine.analyze(s).recs);

test('repair or replace: several fixes on an older PC become one recommendation', () => {
  const m = Engine.analyze(win11Pc({ firmware: 2018, hdd: true, battery: true }));
  const r = ids(m.recs);
  assert.ok(r.includes('repair-or-replace'));
  assert.ok(!r.includes('ssd-upgrade') && !r.includes('battery'));
  const rr = m.recs.find((x) => x.id === 'repair-or-replace');
  assert.equal(rr.title, 'Repair or replace? A new computer may make more sense');
  assert.match(rr.body, /^This PC, about 8 years old, needs a solid-state drive \(SSD\) and a new battery\. Each fix helps on its own/);
  assert.equal(rr.priority, 'soon');
  assert.match(rr.steps.join('\n'), /If you replace it:[\s\S]*If you keep it:[\s\S]*Moving to a new one:/);
});

test('repair or replace: a newer PC, or a single fix, keeps the separate repairs', () => {
  let r = recIds(win11Pc({ firmware: 2024, hdd: true, battery: true }));
  assert.ok(!r.includes('repair-or-replace') && r.includes('ssd-upgrade') && r.includes('battery'), 'two fixes on a 2-year-old PC');
  r = recIds(win11Pc({ firmware: 2016, battery: true }));
  assert.ok(!r.includes('repair-or-replace') && r.includes('battery'), 'only a battery on an old PC');
  r = recIds(win11Pc({ firmware: 2016 }));
  assert.ok(!r.includes('repair-or-replace'), 'nothing to fix');
});

test('repair or replace: a failing drive on an old PC; urgent backup stays separate', () => {
  let m = Engine.analyze(win11Pc({ firmware: 2017, failing: true }));
  let r = ids(m.recs);
  assert.ok(r.includes('repair-or-replace') && r.includes('disk-failing'));
  assert.equal(m.recs[0].id, 'disk-failing');
  assert.match(m.recs[0].body, /replace the drive or the computer/);
  assert.match(m.recs.find((x) => x.id === 'repair-or-replace').body, /needs a new drive\./);
  m = Engine.analyze(win11Pc({ firmware: 2023, failing: true }));
  r = ids(m.recs);
  assert.ok(!r.includes('repair-or-replace') && r.includes('disk-failing'), 'a newer PC just needs a new drive');
  assert.match(m.recs[0].title, /back up now and replace it/);
});

// ---- Administrator accounts
const winWith = (accounts) => { const s = clone(sample('windows10-post.json')); s.accounts = accounts; return s; };
const acct = (name, lastLogon, more) => Object.assign({ name, enabled: true, admin: true, lastLogon, profileLastUsed: null, builtin: false }, more || {});

test('admin accounts: an unused administrator is flagged and the one in use is kept', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  const row = m.rows.find((r) => r.id === 'admins');
  assert.equal(row.post.status, 'warn');
  assert.equal(row.post.value, 'Not used in over 6 months: Mike (last used Jul 18, 2021). In use: Robin (used today)');
  const rec = m.recs.find((r) => r.id === 'unused-admins');
  assert.equal(rec.title, 'Remove the unused administrator account "Mike"');
  assert.match(rec.body, /"Mike" \(last used Jul 18, 2021\)\. Keep "Robin", which is in use, as the administrator\./);
  assert.match(rec.steps[1], /^To remove it: Settings > Accounts/);
});

test('admin accounts: when none is in use, the most recently used one is kept', () => {
  const s = winWith([acct('Robin', '2025-03-01T10:00:00Z'), acct('Mike', '2021-07-18T19:22:00Z'), acct('Setup', null)]);
  const adm = Engine.adminReview(Engine.prepare(s), new Date(s.collectedAt));
  assert.deepEqual(adm.unused.map((r) => r.name), ['Mike', 'Setup']);
  assert.equal(adm.kept.name, 'Robin');
  const rec = Engine.analyze(s).recs.find((r) => r.id === 'unused-admins');
  assert.equal(rec.title, 'Remove administrator accounts that are not used');
  assert.match(rec.body, /"Mike" \(last used Jul 18, 2021\) and "Setup" \(never signed in\)\. Keep "Robin", the most recently used, as the administrator\./);
});

test('admin accounts: the profile date counts; new accounts and missing data are not flagged', () => {
  let s = winWith([acct('Robin', '2026-12-10T15:00:00Z'), acct('Mike', '2021-07-18T19:22:00Z', { profileLastUsed: '2026-12-03T08:00:00Z' })]);
  assert.ok(!ids(Engine.analyze(s).recs).includes('unused-admins'), 'profile used last week');
  const pre = winWith([acct('Robin', '2026-12-10T15:00:00Z')]);
  s = winWith([acct('Robin', '2026-12-10T15:00:00Z'), acct('Tech', null)]);
  let m = Engine.analyze(pre, s);
  assert.ok(!ids(m.recs).includes('unused-admins'), 'added during the visit');
  assert.match(m.rows.find((r) => r.id === 'admins').post.value, /Tech \(new account\)/);
  m = Engine.analyze(winWith([{ name: 'Robin', enabled: true, admin: true }]));
  assert.equal(m.checksPre.find((c) => c.id === 'admins').status, 'info', 'older files without dates are listed, not judged');
  assert.ok(!ids(m.recs).includes('unused-admins'));
});

test('admin accounts: Mac records only go back so far; the built-in Windows Administrator is turned off', () => {
  const mac = clone(sample('mac-2011-post.json'));
  mac.accounts.push({ name: 'helper', admin: true, enabled: true, lastLogon: null, created: null });
  const rec = Engine.analyze(mac).recs.find((r) => r.id === 'unused-admins');
  assert.match(rec.body, /"helper" \(no sign-in since Nov 2, 2025\)\. Keep "pat"/);
  assert.match(rec.steps[1], /^To remove it: System Preferences > Users & Groups/, 'High Sierra wording');
  mac.security.loginHistorySince = '2026-10-01T00:00:00Z';
  assert.ok(!ids(Engine.analyze(mac).recs).includes('unused-admins'), 'history too short to tell');
  mac.security.loginHistorySince = '2025-11-02T09:14:00Z';
  mac.accounts[1].created = '2026-11-20T00:00:00Z';
  assert.ok(!ids(Engine.analyze(mac).recs).includes('unused-admins'), 'created recently');

  const win = winWith([acct('Robin', '2026-12-10T15:00:00Z'), acct('Administrator', null, { builtin: true })]);
  const r2 = Engine.analyze(win).recs.find((r) => r.id === 'unused-admins');
  assert.match(r2.body, /"Administrator" \(never signed in\)/);
  assert.match(r2.steps.join('\n'), /net user "Administrator" \/active:no/);
});

test('admin accounts: removing or turning off accounts is listed as work done', () => {
  const pre = winWith([acct('Robin', '2026-12-10T15:00:00Z'), acct('Mike', '2021-07-18T19:22:00Z'), acct('Old', '2020-01-01T00:00:00Z')]);
  const post = winWith([acct('Robin', '2026-12-10T15:00:00Z'), acct('Old', '2020-01-01T00:00:00Z', { enabled: false })]);
  const m = Engine.analyze(pre, post);
  const t = texts(m);
  assert.match(t, /Removed the user account "Mike"/);
  assert.match(t, /Turned off the user account "Old"/);
  assert.equal(m.rows.find((r) => r.id === 'admins').pre.status, 'warn');
  assert.equal(m.rows.find((r) => r.id === 'admins').post.status, 'pass');
  assert.ok(!ids(m.recs).includes('unused-admins'));
});

// ---- Sign-in password checklist
const ALL_OK = { length: true, guess: true, unique: true, hidden: true, private: true };

test('password check: ticked criteria decide the verdict; nothing is added when not checked', () => {
  assert.equal(Engine.passwordReview({ checked: false, crit: ALL_OK }), null);
  let r = Engine.passwordReview({ checked: true, crit: ALL_OK }, 'windows');
  assert.deepEqual([r.check.status, r.rec, r.action], ['pass', null, '']);
  r = Engine.passwordReview({ checked: true, crit: Object.assign({}, ALL_OK, { length: false }) }, 'windows');
  assert.equal(r.check.status, 'fail');
  assert.equal(r.check.value, 'Not strong enough: too short (checked by hand)');
  assert.equal(r.rec.title, 'Choose a stronger sign-in password');
  assert.match(r.rec.steps[0], /Ctrl\+Alt\+Delete/);
  r = Engine.passwordReview({ checked: true, crit: Object.assign({}, ALL_OK, { unique: false, hidden: false }) }, 'macos');
  assert.equal(r.check.status, 'warn');
  assert.equal(r.rec.title, 'Use a sign-in password that is not used anywhere else');
  assert.match(r.rec.body, /is also used for other accounts and is written down near the computer\.$/);
  assert.equal(r.rec.steps.length, 2);
  r = Engine.passwordReview({ checked: true, changed: true, crit: ALL_OK }, 'macos');
  assert.equal(r.before.value, 'Replaced during the visit');
  assert.equal(r.action, 'Changed the sign-in password to a stronger one');
});

test('password check: added to the check results, scores and report without changing the model', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  assert.equal(Engine.withPassword(m, { checked: false }), m);
  const v = Engine.withPassword(m, { checked: true, changed: true, crit: ALL_OK });
  const row = v.rows.find((r) => r.id === 'password');
  assert.deepEqual([row.area, row.pre.status, row.post.status], ['access', 'warn', 'pass']);
  assert.ok(v.scorePost.pct >= m.scorePost.pct);
  assert.ok(!m.rows.some((r) => r.id === 'password') && !m.checksPost.some((c) => c.id === 'password'), 'original model unchanged');
  const html = Render.renderReport(v, { recs: [], actions: [] });
  assert.match(html, /Sign-in password strength/);
  assert.match(html, /Replaced during the visit/);
  const single = Engine.withPassword(Engine.analyze(sample('mac-2011-pre.json')), { checked: true, crit: {} });
  assert.equal(single.rows.find((r) => r.id === 'password').pre.status, 'fail');
});
// ------------------------------------------------------------- programs

const flagged = (s) => Engine.appReview(Engine.prepare(s));
const byName = (list) => Object.fromEntries(list.map((x) => [x.name, x]));

test('programs: unwanted, unusual and unknown-maker programs are flagged; normal ones are not', () => {
  const w = byName(flagged(sample('windows10-pre.json')));
  assert.equal(w['Wise Registry Cleaner'].kind, 'flag');
  assert.equal(w['Wise Registry Cleaner'].verdict, 'remove');
  assert.equal(w.uTorrent.verdict, 'ask');
  assert.equal(w['SysHelper Service'].kind, 'unknown');
  assert.match(w['SysHelper Service'].why, /no maker is listed/);
  assert.equal(w['Driver Booster 9'].kind, 'pup');
  assert.equal(w.AnyDesk.kind, 'remote');
  assert.equal(w['WinRAR 6.02 (64-bit)'].verdict, 'update');
  for (const n of ['Google Chrome', 'Spotify', 'Zoom Workplace', 'Microsoft Edge', 'iTunes']) assert.ok(!w[n], n + ' is normal');
  const m = byName(flagged(sample('mac-2011-pre.json')));
  assert.equal(m['Photo Converter Pro'].kind, 'unknown');
  assert.match(m['Photo Converter Pro'].why, /not signed by a known developer/);
  assert.equal(m['CleanMyMac X'].verdict, 'ask');
  assert.equal(m.MacKeeper.kind, 'pup');
  assert.equal(m['Microsoft Excel'].verdict, 'remove', 'Office 2011 needs replacing, not a free update');
  for (const n of ['Kindle', 'Spotify', 'VLC', 'Safari']) assert.ok(!m[n], n + ' is normal');
  // Apple's own apps and Microsoft's unnamed components are never "unknown maker".
  const s = clone(sample('windows10-pre.json'));
  s.software.apps.push({ name: 'Microsoft Windows Application Compatibility Fix Database', version: '1', publisher: '' });
  assert.ok(!byName(flagged(s))['Microsoft Windows Application Compatibility Fix Database']);
  const mac = clone(sample('mac-2011-pre.json'));
  mac.software.apps.push({ name: 'Chess', version: '3', bundleId: 'com.apple.Chess', signer: 'unsigned' });
  assert.ok(!byName(flagged(mac)).Chess);
});

test('programs: check rows, recommendations and the work done', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  const pre = Object.fromEntries(m.checksPre.map((c) => [c.id, c]));
  const post = Object.fromEntries(m.checksPost.map((c) => [c.id, c]));
  assert.equal(pre.pups.value, 'Driver Booster 9, McAfee WebAdvisor and Wise Registry Cleaner');
  assert.equal(pre['unusual-apps'].value, 'SysHelper Service and uTorrent');
  assert.equal(post.pups.status, 'pass');
  assert.equal(post['unusual-apps'].value, 'uTorrent');
  assert.match(texts(m), /Removed unwanted software: Driver Booster 9, McAfee WebAdvisor and Wise Registry Cleaner/);
  assert.match(texts(m), /Removed unusual programs nobody used: SysHelper Service/);
  const rec = m.recs.find((r) => r.id === 'unusual-apps');
  assert.equal(rec.title, 'Remove "uTorrent" unless someone uses it');
  assert.match(rec.steps.join('\n'), /^uTorrent: file-sharing programs/);
  assert.match(rec.steps.join('\n'), /Settings > Apps > Installed apps/);
  const pre1 = Engine.analyze(sample('windows10-pre.json'));
  assert.match(pre1.recs.find((r) => r.id === 'pups').steps.join('\n'), /Wise Registry Cleaner: a "cleaner" or "speed-up" program/);
  // The report list: what was removed or updated, and what is still there.
  const states = Object.fromEntries(m.programs.list.map((x) => [x.name, x.state]));
  assert.equal(states['Wise Registry Cleaner'], 'removed');
  assert.equal(states['WinRAR 6.02 (64-bit)'], 'updated');
  assert.equal(states.uTorrent, 'still');
  assert.ok(m.programs.total > 10);
});

test('icons: only PNG data URIs are accepted', () => {
  const ok = 'data:image/png;base64,iVBORw0KGgo=';
  assert.equal(Engine.safeIcon(ok), ok);
  for (const bad of ['javascript:alert(1)', 'data:image/svg+xml;base64,PHN2Zz4=', ok + '" onerror="alert(1)', 'data:image/png;base64,' + 'A'.repeat(50000), null, 5]) {
    assert.equal(Engine.safeIcon(bad), null, String(bad).slice(0, 40));
  }
  const s = clone(sample('windows10-pre.json'));
  s.software.apps.find((a) => a.name === 'uTorrent').icon = ok + '"><script>';
  assert.equal(byName(flagged(s)).uTorrent.icon, null);
  assert.ok(Engine.analyze(sample('windows10-pre.json')).updates.browsers.every((b) => /^data:image\/png;base64,/.test(b.icon)));
});

// ------------------------------------------------------------- up to date

test('up to date: the 2011 Mac went as far as it can, which is not as current as a new Mac', () => {
  const u = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json')).updates;
  assert.equal(u.first.label, 'macOS 10.12.6 Sierra');
  assert.equal(u.first.pending, 2);
  assert.equal(u.now.label, 'macOS 10.13.6 High Sierra');
  assert.equal(u.now.pending, 0);
  assert.deepEqual([u.ceiling.name, u.ceiling.at, u.ceiling.isNewest], ['macOS High Sierra', true, false]);
  assert.equal(u.furthest, 'yes');
  assert.equal(u.furthestText, 'Yes. Everything that can be updated on this computer is up to date.');
  assert.equal(u.modern, 'no');
  assert.match(u.modernText, /^No\. New Macs run macOS .+, but the newest this computer can run is macOS High Sierra, which no longer gets security fixes\.$/);
  const chrome = u.browsers.find((b) => b.name === 'Google Chrome');
  assert.deepEqual([chrome.before, chrome.now, chrome.state], ['103.0.5060.134', '116.0.5845.187', 'frozen']);
  assert.equal(u.browsers.find((b) => b.name === 'Mozilla Firefox').before, null);
  // Before the visit there was more to do.
  const first = Engine.analyze(sample('mac-2011-pre.json')).updates;
  assert.equal(first.furthest, 'no');
  assert.match(first.furthestText, /the Mac can be upgraded to macOS High Sierra and 2 updates are still waiting to install/);
});

test('up to date: Windows 10 that cannot run Windows 11, and PCs that can', () => {
  const u = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json')).updates;
  assert.equal(u.ceiling.name, 'Windows 10 22H2');
  assert.equal(u.furthest, 'yes');
  assert.equal(u.modern, 'no');
  assert.match(u.modernText, /but the newest this computer can run is Windows 10 22H2, which only gets extended security updates, until October 12, 2027\./);
  const single = Engine.analyze(sample('windows10-pre.json')).updates;
  assert.equal(single.first, null);
  assert.match(single.furthestText, /3 updates are still waiting to install, Chrome is out of date and WinRAR 6\.02 \(64-bit\) can be updated/);
  // A Windows 11-capable Windows 10 PC can be as current as a new one after an upgrade.
  const cap = clone(sample('windows10-post.json'));
  cap.device.cpu = 'Intel(R) Core(TM) i5-8265U CPU @ 1.60GHz';
  cap.security.tpm = { present: true, version: '2.0' };
  cap.win11 = { indicators: [] };
  const c = Engine.analyze(cap).updates;
  assert.equal(c.modern, 'not-yet');
  assert.match(c.furthestText, /it can be upgraded to Windows 11 for free/);
  // The newest Windows 11.
  const w11 = win11Pc({ firmware: 2023 });
  Object.assign(w11.os, { build: 26300, displayVersion: '26H2', version: '10.0.26300' });
  const n = Engine.analyze(w11).updates;
  assert.deepEqual([n.furthest, n.modern], ['yes', 'yes']);
  assert.match(n.modernText, /^Yes\. It runs Windows 11 26H2, the newest system for any PC\.$/);
});

test('up to date: an Apple silicon Mac one version behind can catch up', () => {
  const s = clone(sample('mac-2011-post.json'));
  Object.assign(s.device, { modelId: 'Mac16,10', marketingName: 'Mac mini (2024)', cpu: 'Apple M4', arch: 'arm64' });
  s.os = { name: 'macOS', version: '26.6.2', build: '25G83' };
  const u = Engine.analyze(s).updates;
  assert.equal(u.modern, 'not-yet');
  assert.match(u.furthestText, /the Mac can be upgraded to macOS/);
  s.os = { name: 'macOS', version: '27.1', build: '26B50' };
  assert.equal(Engine.analyze(s).updates.modern, 'yes');
});

// ------------------------------------------------------------- report input

test('report input: builder defaults, saved choices, and the owner typed at the computer', () => {
  const pre = sample('windows10-pre.json');
  const post = clone(sample('windows10-post.json'));
  post.visit = { owner: 'Robin Lee', nickname: 'Laptop', notes: ['Replaced the charger'] };
  const m = Engine.analyze(pre, post);
  const d = Engine.reportInput(m, null, { tech: 'Sam', reportDate: '2026-12-10' });
  assert.deepEqual([d.meta.client, d.meta.deviceNickname, d.meta.technician, d.meta.reportDate], ['Robin Lee', 'Laptop', 'Sam', '2026-12-10']);
  assert.equal(d.recs.length, m.recs.length);
  assert.ok(d.actions.includes('Replaced the charger'));
  assert.equal(d.actions.length, m.changes.filter((c) => c.kind !== 'worse').length + 1);
  assert.deepEqual(d.options, { tips: true, appendix: true, serial: true });
  const first = m.recs[0].id;
  const w = Engine.reportInput(m, {
    fields: { client: '', nickname: 'Robin\'s laptop', otherWork: 'Cleaned the fan', optSerial: false },
    changeSel: { [m.changes[0].id]: false }, taskSel: { 1: true }, recSel: { [first]: false }, recPri: { [m.recs[1].id]: 'optional' },
    custom: [{ title: 'Buy a surge protector', body: '', priority: 'optional', on: true }, { title: 'Off', on: false }],
    pw: { checked: true, changed: false, crit: { guess: true } }
  });
  assert.equal(w.meta.client, '', 'a cleared field stays cleared');
  assert.ok(!w.actions.includes(m.changes[0].text));
  assert.ok(w.actions.includes('Cleaned dust out of the vents and fans'));
  assert.ok(w.actions.includes('Cleaned the fan') && !w.actions.includes('Replaced the charger'));
  assert.ok(!w.recs.some((r) => r.id === first));
  assert.equal(w.recs.find((r) => r.id === m.recs[1].id).priority, 'optional');
  assert.ok(w.recs.some((r) => r.title === 'Buy a surge protector') && !w.recs.some((r) => r.title === 'Off'));
  assert.ok(w.recs.some((r) => r.id === 'password'));
  assert.ok(w.model.rows.some((r) => r.id === 'password'));
  assert.equal(w.options.serial, false);
});
