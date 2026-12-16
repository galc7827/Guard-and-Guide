'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const Engine = require('../apps/core/app/engine.js');
const Render = require('../apps/core/app/render.js');

const sample = (f) => JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'test', 'fixtures', 'samples', f), 'utf8'));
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
  assert.match(t, /Freed up 77 GB of disk space: now 89 GB free \(19%\), up from 12 GB \(3%\)/);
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

test('a damaged part of macOS (JavaScript for Automation cannot start): a check, a repair to do, and work done once fixed', () => {
  const pre = clone(sample('mac-2011-pre.json'));
  const post = clone(sample('mac-2011-post.json'));
  // Older scans did not look: no row at all.
  assert.ok(!Engine.analyze(pre).checksPre.some((c) => c.id === 'mac-parts'));
  pre.os.scripting = 'mobiledevice';
  pre.os.scriptingSaid = 'dyld: Symbol not found: __os_crash_fmt';
  pre.software.appUpdates = { tool: 'index', checked: false, reason: 'parts', detail: '', list: [] };
  const m1 = Engine.analyze(pre);
  const row = m1.checksPre.find((c) => c.id === 'mac-parts');
  assert.deepEqual([row.area, row.title, row.status, row.value], ['system', 'Damaged parts of macOS', 'warn', 'The part for iPhones and iPads (MobileDevice) does not match this macOS']);
  const rec = m1.recs.find((r) => r.id === 'mac-parts');
  assert.equal(rec.title, 'Repair a damaged part of macOS');
  assert.match(rec.body, /^This Mac's part for connecting iPhones and iPads \(MobileDevice\) is a copy made for a newer macOS/);
  assert.match(rec.body, /could not read browser extensions or look for program updates, and the update step could not run\.$/);
  assert.equal(rec.steps.length, 2);
  assert.match(rec.tech, /__os_crash_fmt .*MobileDevice\.framework/);
  assert.equal(m1.checksPre.find((c) => c.id === 'app-updates').value, 'Not checked: a part of macOS that this check uses does not start (see Damaged parts of macOS)');
  // Some other reason it does not start: said without naming MobileDevice.
  pre.os.scripting = 'broken';
  const m3 = Engine.analyze(pre);
  assert.equal(m3.checksPre.find((c) => c.id === 'mac-parts').value, 'JavaScript for Automation does not start');
  assert.ok(!/MobileDevice/.test(m3.recs.find((r) => r.id === 'mac-parts').body));
  // Repaired by AFTER: a pass, no repair left, and listed as work done.
  pre.os.scripting = 'mobiledevice';
  post.os.scripting = 'ok';
  const m2 = Engine.analyze(pre, post);
  assert.equal(m2.checksPost.find((c) => c.id === 'mac-parts').status, 'pass');
  assert.equal(m2.checksPost.find((c) => c.id === 'mac-parts').value, 'None found');
  assert.ok(!m2.recs.some((r) => r.id === 'mac-parts'));
  assert.match(texts(m2), /Repaired a damaged part of macOS/);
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
    ['AMD A10-9600P RADEON R5', false],
    ['Intel(R) Celeron(R) CPU J4125 @ 2.00GHz', null],
    ['Intel Celeron CPU J4125 @ 2.00GHz', null],
    ['Intel Pentium CPU J5005 @ 1.50GHz', null],
    ['Intel(R) Pentium(R) Silver J5005 CPU @ 1.50GHz', null]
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
  assert.equal(pre.pups.value, 'Driver Booster 9, Ask Toolbar, McAfee WebAdvisor, CCleaner and Wise Registry Cleaner');
  assert.equal(pre['unusual-apps'].value, 'SysHelper Service and uTorrent');
  assert.equal(post.pups.status, 'pass');
  assert.equal(post['unusual-apps'].value, 'uTorrent');
  assert.match(texts(m), /Removed unwanted software: Ask Toolbar, CCleaner, Driver Booster 9, McAfee WebAdvisor and Wise Registry Cleaner/);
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
  // Three programs still have a newer version after the visit, so not everything is up to date.
  assert.equal(u.furthest, 'no');
  assert.equal(u.furthestText, 'Not yet: 3 programs have a newer version.');
  assert.equal(u.modern, 'no');
  assert.match(u.modernText, /but the newest this computer can run is Windows 10 22H2, which only gets extended security updates, until October 12, 2027\./);
  const single = Engine.analyze(sample('windows10-pre.json')).updates;
  assert.equal(single.first, null);
  assert.match(single.furthestText, /3 updates are still waiting to install, Chrome is out of date, WinRAR 6\.02 \(64-bit\) can be updated and 4 other programs have a newer version\.$/);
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
  w11.software.appUpdates.list = [];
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
  assert.deepEqual(d.options, { tips: true, appendix: true, serial: true, next: true, since: true });
  const first = m.recs[0].id;
  const w = Engine.reportInput(m, {
    seen: Engine.visitAnswers(pre, post),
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

// ------------------------------------------------------------- browsers

test('browsers: add-ons, notifications and search engine for each account, and what the visit fixed', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  const pre = Object.fromEntries(m.checksPre.map((c) => [c.id, c]));
  const post = Object.fromEntries(m.checksPost.map((c) => [c.id, c]));
  assert.equal(pre['browser-addons'].value, 'Search Baron (Chrome, Robin), Easy PDF Converter Pro (Edge, Robin) and Coupons Today (Chrome, Mike)');
  assert.equal(post['browser-addons'].status, 'info', 'only a turned-off add-on is left');
  assert.equal(pre['browser-notifications'].value, '3 unfamiliar websites: news-alerts-now.example, prize-winner.example and streaming-deals.example');
  assert.deepEqual([post['browser-notifications'].status, post['browser-notifications'].value], ['pass', 'Only familiar ones: mail.google.com']);
  assert.deepEqual([pre['browser-search'].status, pre['browser-search'].value], ['warn', "Search Baron in Robin's Chrome"]);
  assert.equal(post['browser-search'].status, 'pass');
  assert.deepEqual([pre['web-redirect'].status, pre['web-redirect'].value], ['warn', 'Sent through another program first (a proxy at 127.0.0.1:8877)']);
  assert.equal(post['web-redirect'].status, 'pass');
  const done = texts(m);
  assert.match(done, /Removed browser extensions: Search Baron \(Chrome, Robin\) and Easy PDF Converter Pro \(Edge, Robin\)/);
  assert.match(done, /Turned off browser extensions: Coupons Today \(Chrome, Mike\)/);
  assert.match(done, /Stopped 3 websites from showing notifications/);
  assert.match(done, /Set the search engine in Robin's Chrome back to its usual one \(it was Search Baron\)/);
  assert.match(done, /Turned off a setting that sent web traffic through another program first \(a proxy at 127\.0\.0\.1:8877\)/);
  const rec = m.recs.find((r) => r.id === 'browser-addons');
  assert.deepEqual([rec.priority, rec.title], ['optional', 'Remove the browser extension "Coupons Today" unless someone uses it']);
  for (const id of ['browser-notifications', 'browser-search', 'web-redirect']) assert.ok(!m.recs.some((r) => r.id === id), id + ' fixed');
  const states = Object.fromEntries(m.programs.list.filter((x) => x.kind === 'addon').map((x) => [x.name, x.state]));
  assert.deepEqual(states, { 'Search Baron': 'removed', 'Easy PDF Converter Pro': 'removed', 'Coupons Today': 'off' });
  // Before the visit, each problem has its own recommendation with steps for that browser.
  const first = Engine.analyze(sample('windows10-pre.json'));
  const r = Object.fromEntries(first.recs.map((x) => [x.id, x]));
  assert.equal(r['browser-addons'].title, 'Remove browser extensions that change the browser or show ads');
  assert.match(r['browser-addons'].steps.join('\n'), /In Chrome: .*Manage Extensions[^]*In Edge: .*Manage extensions/);
  assert.match(r['browser-notifications'].body, /news-alerts-now\.example, prize-winner\.example and streaming-deals\.example/);
  assert.match(r['browser-search'].steps[0], /^In Chrome: three dots > Settings > Search engine/);
  assert.match(r['web-redirect'].steps[0], /^Proxy: Settings > Network & internet > Proxy/);
});

test('browsers: which add-ons are questioned', () => {
  const s = clone(sample('windows10-pre.json'));
  const ext = (name, overrides, extra) => Object.assign({ browser: 'Google Chrome', user: 'Robin', profile: 'Default', id: name.toLowerCase().replace(/\W/g, ''), name, version: '1', enabled: true, overrides: overrides || [], icon: null }, extra);
  s.software.extensions = [
    ext('DuckDuckGo Search & Tracker Protection', ['search'], { id: 'bkdgflcldnnnapblkhphbgpggdiikppg' }),
    ext('Google Search Helper', ['search']),
    ext('Momentum', ['newtab']),
    ext('Start Page Pro', ['homepage', 'startup']),
    ext('Adobe Acrobat: PDF edit, convert, sign tools'),
    ext('Video Downloader Plus'),
    ext('Crypto Tab Miner'),
    ext('Shopping Assistant Deals'),
    ext('Google Docs Offline', [], { id: 'ghbmnnjooekpmoecnnnilnnbdlolhkhi' }),
    ext('uBlock Origin', [], { browser: 'Mozilla Firefox' })
  ];
  const r = Object.fromEntries(Engine.addonReview(Engine.prepare(s)).map((x) => [x.name, x.verdict]));
  assert.deepEqual(r, { 'Google Search Helper': 'ask', Momentum: 'ask', 'Start Page Pro': 'ask', 'Video Downloader Plus': 'ask', 'Crypto Tab Miner': 'remove', 'Shopping Assistant Deals': 'ask' });
  const m = Engine.analyze(s);
  assert.equal(m.programs.addons, 9, 'built-in add-ons are not counted');
  // Only the search engines' own domains count as a usual search engine.
  const eng = (host) => { const x = clone(sample('windows10-pre.json')); x.software.browserProfiles = [{ browser: 'Google Chrome', user: 'Robin', profile: 'Default', notifications: [], search: 'X', searchHost: host }]; return Engine.searchReview(Engine.prepare(x))[0].ok; };
  assert.deepEqual(['www.google.com', 'www.google.co.uk', 'search.yahoo.com', 'duckduckgo.com', 'google.searchxyz.com', 'yahoo.evil.net', 'evil.example\\'].map(eng), [true, true, true, true, false, false, false]);
  assert.equal(eng('a.'.repeat(400) + 'google.com'), false, 'over-long host names are not trusted');
  // Old check-up files without browser details get no browser rows.
  const old = clone(sample('windows10-pre.json'));
  delete old.software.extensions; delete old.software.browserProfiles; delete old.network;
  const ids = Engine.analyze(old).checksPre.map((c) => c.id);
  for (const id of ['browser-addons', 'browser-notifications', 'browser-search', 'web-redirect']) assert.ok(!ids.includes(id), id);
});

test('browsers: hosts file entries that redirect, and ones that only block', () => {
  const s = clone(sample('mac-2011-post.json'));
  s.network = { proxy: { enabled: false }, hosts: { total: 3, entries: [{ ip: '0.0.0.0', host: 'ads.example' }, { ip: '127.0.0.1', host: 'tracker.example' }, { ip: '203.0.113.5', host: 'www.bank.example' }] } };
  let m = Engine.analyze(s);
  let c = m.checksPre.find((x) => x.id === 'web-redirect');
  assert.deepEqual([c.status, c.value], ['warn', '1 website address redirected in the hosts file: www.bank.example']);
  assert.match(m.recs.find((x) => x.id === 'web-redirect').steps.join('\n'), /sudo nano \/etc\/hosts and delete the lines for www\.bank\.example/);
  s.network.hosts.entries.pop();
  s.network.hosts.total = 2;
  c = Engine.analyze(s).checksPre.find((x) => x.id === 'web-redirect');
  assert.deepEqual([c.status, c.value], ['info', 'Yes (the hosts file blocks 2 websites)']);
  // Names for devices on the local network (a NAS, a printer) are fine.
  s.network.hosts = { total: 2, entries: [{ ip: '192.168.1.20', host: 'nas' }, { ip: '100.101.5.6', host: 'office-pc' }] };
  c = Engine.analyze(s).checksPre.find((x) => x.id === 'web-redirect');
  assert.deepEqual([c.status, c.value], ['pass', 'Yes (the hosts file names 2 devices on the local network)']);
});

// ------------------------------------------------------------- next check-up and email

test('next check-up: six months, or three when important steps are left', () => {
  assert.deepEqual(Engine.nextCheckup([{ priority: 'soon' }], '2026-12-13'), { months: 6, date: '2027-06', label: 'June 2027', soon: false });
  assert.deepEqual(Engine.nextCheckup([{ priority: 'urgent' }], '2026-12-13'), { months: 3, date: '2027-03', label: 'March 2027', soon: true });
  const input = Engine.reportInput(Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json')), null);
  assert.equal(input.next.label, 'March 2027');
  assert.equal(input.options.next, true);
  assert.equal(Engine.reportInput(Engine.analyze(sample('mac-2011-pre.json')), { fields: { optNext: false } }).options.next, false);
});

test('email text: what was done, what to do next, and the next check-up', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  const input = Engine.reportInput(m, { fields: { client: 'Robin Lee', nickname: "Robin's Dell laptop", tech: 'Sam', reportDate: '2026-12-13' } });
  const e = Engine.emailText([input]);
  assert.equal(e.subject, "Computer check-up report: Robin's Dell laptop (December 13, 2026)");
  const lines = e.body.split('\n');
  assert.equal(lines[0], 'Hi Robin,');
  assert.match(e.body, /check-up of Robin's Dell laptop on December 13, 2026\. In short, it is better, but some important problems remain\. Its check-up score went from \d+ to \d+ out of 100\./);
  assert.match(e.body, /\nWhat I did:\n- Installed Windows updates/);
  assert.match(e.body, /- and \d+ more things, listed in the report\n/);
  assert.match(e.body, /\nWhat to do next:\n1\. Windows 10 updates end October 12, 2027: plan a replacement\n2\. /);
  assert.ok(!/Coupons Today/.test(e.body), 'optional steps are left out of the email');
  assert.match(e.body, /next check-up around (March|June) 2027/);
  assert.equal(lines[lines.length - 1], 'Sam');
  const mac = Engine.reportInput(Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json')), { fields: { nickname: "Pat's MacBook Pro" } });
  const both = Engine.emailText([mac, input], { client: 'Pat Jones', technician: 'Sam', reportDate: '2026-12-13' });
  assert.equal(both.subject, 'Computer check-up report: 2 computers (December 13, 2026)');
  assert.match(both.body, /^Hi Pat,\n\nHere is the report from the check-up of your 2 computers on December 13, 2026\. In short:\n\n- Pat's MacBook Pro: .+ Most important next step: .+\n- Robin's Dell laptop: /);
  assert.match(both.body, /a bit sooner than usual/);
  assert.ok(both.body.includes('Most important next step: Windows 10 updates end'), 'names keep their capital letter');
  // Nothing fixed (the same scan twice): not "better", and no score "going from 69 to 69".
  const same = Engine.reportInput(Engine.analyze(sample('windows10-pre.json'), sample('windows10-pre.json')), { fields: { client: 'Robin Lee' } });
  const s = Engine.emailText([same]).body;
  assert.match(s, /In short, some important problems remain\. Its check-up score is still \d+ out of 100\./);
  assert.ok(!/better|went from/.test(s));
});

// ------------------------------------------------------------- network

test('network: Wi-Fi security and signal, DNS set by hand, shared folders, and what the visit fixed', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  const pre = Object.fromEntries(m.checksPre.map((c) => [c.id, c]));
  const post = Object.fromEntries(m.checksPost.map((c) => [c.id, c]));
  assert.deepEqual([pre['wifi-security'].area, pre['wifi-security'].status, pre['wifi-security'].value], ['network', 'pass', 'WPA2 Personal on "LeeFamily"']);
  assert.deepEqual([pre['wifi-signal'].status, pre['wifi-signal'].value], ['warn', 'Weak: can make the internet slow or drop out (38%)']);
  assert.deepEqual([pre.dns.status, pre.dns.value], ['warn', 'Set by hand to 45.77.10.20, which is not a well-known service']);
  assert.deepEqual([post.dns.status, post.dns.value], ['pass', 'Automatic']);
  assert.deepEqual([pre.shares.status, pre.shares.value], ['warn', 'Users (C:\\Users)']);
  assert.deepEqual([post.shares.status, post.shares.value], ['pass', 'None']);
  assert.equal(pre['web-redirect'].area, 'network');
  assert.match(texts(m), /Set website address lookup \(DNS\) back to automatic \(it had been set by hand to 45\.77\.10\.20\)/);
  assert.match(texts(m), /Stopped sharing 1 folder on the network: Users/);
  assert.equal(m.recs.find((r) => r.id === 'wifi-signal').priority, 'optional');
  const first = Object.fromEntries(Engine.analyze(sample('windows10-pre.json')).recs.map((r) => [r.id, r]));
  assert.match(first.dns.steps[0], /DNS server assignment > Edit, and choose Automatic \(DHCP\)/);
  assert.equal(first.shares.title, 'Stop sharing whole drives or the Users folder');
  const mac = Engine.analyze(sample('mac-2011-pre.json')).checksPre;
  assert.equal(mac.find((c) => c.id === 'wifi-signal').value, 'Strong (84%)', 'a Mac reports dBm; it is shown as a percentage');
  assert.ok(!mac.some((c) => c.id === 'shares'), 'no shared-folder row on a Mac');
});

test('network: how Wi-Fi security, signal and DNS servers are judged', () => {
  const s = clone(sample('windows10-post.json'));
  const sec = (security, cipher) => {
    s.network.wifi = { ssid: null, security, cipher: cipher || null, signal: 70 };
    const c = Engine.analyze(s).checksPre.find((x) => x.id === 'wifi-security');
    return c.status + ' | ' + c.value;
  };
  assert.equal(sec('Open', 'None'), 'fail | No password (an open network)');
  assert.equal(sec('Shared', 'WEP'), 'fail | WEP, an old type that is easy to break');
  assert.equal(sec('WPA-Personal', 'TKIP'), 'warn | WPA Personal with TKIP, an older, weaker type');
  assert.equal(sec('WPA/WPA2 Personal'), 'warn | WPA/WPA2 Personal, an older, weaker type');
  assert.equal(sec('WPA2-Personal', 'TKIP'), 'warn | WPA2 Personal with TKIP, an older, weaker type');
  assert.equal(sec('WPA3-Personal', 'GCMP'), 'pass | WPA3 Personal');
  assert.equal(sec('WPA2/WPA3 Personal'), 'pass | WPA2/WPA3 Personal');
  assert.equal(sec('WPA2-Enterprise', 'CCMP'), 'pass | WPA2 Enterprise');
  s.network.wifi = { security: 'Open', cipher: 'None', signal: 70 };
  const r = Engine.analyze(s).recs.find((x) => x.id === 'wifi-security');
  assert.deepEqual([r.priority, r.title], ['urgent', 'Put a password on the Wi-Fi']);
  for (const [ip, name] of [['8.8.8.8', 'Google'], ['1.1.1.1', 'Cloudflare'], ['9.9.9.9', 'Quad9'], ['208.67.222.222', 'OpenDNS'], ['192.168.1.1', 'the local network'], ['fd00::1', 'the local network'], ['45.77.10.20', null]]) {
    assert.equal(Engine.dnsName(ip), name, ip);
  }
  s.network.dns = { servers: ['1.1.1.1'], manual: ['1.1.1.1', '1.0.0.1'] };
  assert.equal(Engine.analyze(s).checksPre.find((x) => x.id === 'dns').value, 'Set by hand to Cloudflare (1.1.1.1) and Cloudflare (1.0.0.1)');
  // Windows hides Wi-Fi details when location is off.
  s.network.wifi = null;
  s.network.wifiBlocked = 'location';
  assert.equal(Engine.analyze(s).checksPre.find((x) => x.id === 'wifi-security').status, 'unknown');
  s.network.wifiBlocked = null;
  s.network.active = 'Ethernet';
  assert.equal(Engine.analyze(s).checksPre.find((x) => x.id === 'wifi-security').value, 'Not on Wi-Fi (connected by Ethernet)');
});

// ------------------------------------------------------------- several scans

test('several scans: what was fixed, what is new, what is left, and what slipped since the last visit', () => {
  const done = sample('windows10-post.json');
  const later = clone(done);
  later.collectedAt = '2026-12-20T15:00:00Z';
  later.security.firewall = { profiles: { Domain: false, Private: false, Public: false }, products: [], enabled: false };
  later.software.apps.push({ name: 'Coupon Hero', version: '2.3', publisher: 'Coupon Hero LLC' });
  later.software.apps = later.software.apps.filter((a) => a.name !== 'Spotify');
  const d = Engine.scanDiff(done, later);
  assert.deepEqual(d.worse.map((r) => r.id), ['firewall', 'pups']);
  assert.equal(d.worse[0].before, 'On');
  assert.deepEqual(d.added, ['Coupon Hero']);
  assert.deepEqual(d.removed, ['Spotify']);
  assert.ok(d.left.some((r) => r.id === 'os-support'), 'problems that were already there are "left", not "worse"');
  assert.equal(d.sameComputer, true);
  const back = Engine.scanDiff(later, done);
  assert.deepEqual(back.fixed.map((r) => r.id), ['firewall', 'pups']);
  assert.deepEqual(back.worse, []);
  // Checks an older kit did not have count as "left", not as new problems.
  const old = clone(sample('windows10-pre.json'));
  delete old.software.extensions; delete old.software.browserProfiles; delete old.network;
  assert.ok(!Engine.scanDiff(old, sample('windows10-pre.json')).worse.some((r) => r.id === 'browser-addons'));
  // The report input carries what slipped since the last visit, for the same computer only.
  const input = Engine.reportInput(Engine.analyze(later, null), null, { previous: { snapshot: done } });
  assert.deepEqual(input.sinceLast.worse.map((r) => r.id), ['firewall', 'pups']);
  const other = clone(done);
  other.device.serial = 'SOMEONE-ELSE';
  assert.equal(Engine.reportInput(Engine.analyze(later, null), null, { previous: { snapshot: other } }).sinceLast, null);
});

// ------------------------------------------------------------- program updates

test('program updates: listed from winget, what was updated, and the recommendation', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  const pre = m.checksPre.find((c) => c.id === 'app-updates');
  const post = m.checksPost.find((c) => c.id === 'app-updates');
  assert.deepEqual([pre.area, pre.status, pre.value], ['software', 'warn', '5 programs can be updated: Adobe Acrobat Reader DC (64-bit), iTunes, Spotify, WinRAR 6.02 (64-bit) and Zoom Workplace']);
  assert.equal(post.value, '3 programs can be updated: Adobe Acrobat Reader DC (64-bit), iTunes and WinRAR 7.13 (64-bit)');
  // One line for programs updated, whether seen from versions or from winget's list: each named once.
  assert.match(texts(m), /Updated 5 programs: Google Chrome .+, Spotify 1\.2\.50\.335 to 1\.2\.80\.300, Zoom Workplace 6\.2\.11 to 7\.2\.51704 and WinRAR/);
  assert.equal((texts(m).match(/Spotify/g) || []).length, 1);
  const wg = clone(sample('windows10-post.json'));
  wg.software.apps.find((a) => a.name === 'Spotify').version = '1.2.50.335';
  const t2 = texts(Engine.analyze(sample('windows10-pre.json'), wg));
  assert.match(t2, /^Updated 5 programs: .*\bSpotify(,| and|$)/m, 'updated but the scan shows no new version: named from winget\'s list');
  assert.equal((t2.match(/Spotify/g) || []).length, 1);
  const rec = m.recs.find((r) => r.id === 'app-updates');
  assert.deepEqual([rec.priority, rec.title], ['soon', 'Update 3 programs']);
  assert.match(rec.body, /^Newer versions are available for: Adobe Acrobat Reader DC \(64-bit\), iTunes and WinRAR 7\.13 \(64-bit\)\. /, 'names only, no version numbers');
  assert.match(rec.steps[1], /winget upgrade --all/);
  // Up to date, not checked, and older files.
  const s = clone(sample('windows10-post.json'));
  s.software.appUpdates = { tool: 'homebrew', checked: true, list: [] };
  assert.equal(Engine.analyze(s).checksPre.find((c) => c.id === 'app-updates').value, 'All up to date (checked with Homebrew)');
  s.software.appUpdates = { tool: 'winget', checked: false, reason: 'timeout', list: [] };
  assert.equal(Engine.analyze(s).checksPre.find((c) => c.id === 'app-updates').status, 'unknown');
  s.software.appUpdates = { tool: 'winget', checked: false, reason: 'skipped', list: [] };
  assert.ok(!Engine.analyze(s).checksPre.some((c) => c.id === 'app-updates'), 'a skipped check gets no row');
  delete s.software.appUpdates;
  assert.ok(!Engine.analyze(s).checksPre.some((c) => c.id === 'app-updates'), 'no row without winget or Homebrew');
});

test('a browser that winget has a newer version of is not called up to date', () => {
  const s = clone(sample('windows10-post.json'));
  s.software.appUpdates.list.push({ name: 'Google Chrome', id: 'Google.Chrome', version: '158.0.8127.109', available: '158.0.8200.5' },
    { name: 'Microsoft Edge', id: 'Microsoft.Edge', version: '158.0.3912.48', available: '158.0.3912.48' });
  const m = Engine.analyze(s);
  const chrome = m.updates.browsers.find((b) => b.name === 'Google Chrome');
  assert.deepEqual([chrome.state, chrome.note], ['update', 'version 158.0.8200.5 is ready to install']);
  assert.equal(m.updates.browsers.find((b) => b.name === 'Microsoft Edge').state, 'ok', 'the same version is no update');
  const row = m.checksPre.find((c) => c.id === 'browsers');
  assert.deepEqual([row.status, row.value], ['warn', 'Chrome 158.0.8127.109 (update available), Edge 158.0.3912.48']);
  // Chrome is named once: as a program with a newer version, not again as an out-of-date browser.
  assert.equal(m.updates.furthestText, 'Not yet: Chrome is out of date and 3 other programs have a newer version.');
  assert.ok(!ids(m.recs).includes('browser-update'));
  // Without the winget list the kit's own release cadence decides, as before.
  delete s.software.appUpdates;
  assert.equal(Engine.analyze(s).updates.browsers.find((b) => b.name === 'Google Chrome').state, 'ok');
});
test('program updates on a Mac: Homebrew\'s public app list, steps by kind, never winget', () => {
  const pre = clone(sample('mac-2011-pre.json'));
  const app = (name, id, version, available) => ({ name, id, version, available, kind: 'app' });
  pre.software.appUpdates = { tool: 'index', checked: true, reason: null, detail: null, list: [
    app('Google Chrome', 'google-chrome', '103.0.5060.134', '131.0.6778.86'), app('VLC', 'vlc', '3.0.18', '3.0.21'), app('Spotify', 'spotify', '1.1.10.546', '1.2.50.335')] };
  let m = Engine.analyze(pre);
  assert.equal(m.checksPre.find((c) => c.id === 'app-updates').value, '3 programs can be updated: Google Chrome, VLC and Spotify');
  let rec = m.recs.find((r) => r.id === 'app-updates');
  assert.deepEqual(rec.steps, [
    'Open Google Chrome, VLC and Spotify one at a time, and in each choose Check for Updates (in the app\'s own menu next to the Apple menu, or under Help).',
    'An app without that option is updated in the App Store (Updates), or by downloading the newest version from its maker\'s website.']);
  // Homebrew answered too: its programs with brew upgrade, the other apps as before.
  const both = clone(pre);
  both.software.appUpdates.tool = 'homebrew';
  both.software.appUpdates.list.unshift({ name: 'git', id: 'git', version: '2.40.0', available: '2.47.1', kind: 'formula' });
  rec = Engine.analyze(both).recs.find((r) => r.id === 'app-updates');
  assert.equal(rec.steps[0], 'git was installed with Homebrew, a tool for installing programs. I can update it for you, or: open Terminal, type brew upgrade and press Enter.');
  assert.match(rec.steps[1], /^Open Google Chrome, VLC and Spotify one at a time/);
  // Only Homebrew's: one step for everything.
  const brewOnly = clone(both);
  brewOnly.software.appUpdates.list = brewOnly.software.appUpdates.list.slice(0, 1);
  assert.deepEqual(Engine.analyze(brewOnly).recs.find((r) => r.id === 'app-updates').steps, ['These programs were installed with Homebrew, a tool for installing programs. I can update them for you, or: open Terminal, type brew upgrade and press Enter.']);
  for (const s of [pre, both, brewOnly]) {
    const all = JSON.stringify(Engine.analyze(s).recs) + JSON.stringify(Engine.analyze(s).checksPre);
    assert.ok(!/winget/i.test(all), 'a Mac report never mentions winget');
  }
  // Up to date, and offline.
  const s = clone(pre);
  s.software.appUpdates = { tool: 'index', checked: true, reason: null, detail: null, list: [] };
  assert.equal(Engine.analyze(s).checksPre.find((c) => c.id === 'app-updates').value, 'All up to date (checked with Homebrew\'s public app list)');
  s.software.appUpdates = { tool: 'index', checked: false, reason: 'failed', detail: null, list: [] };
  const off = Engine.analyze(s).checksPre.find((c) => c.id === 'app-updates');
  assert.deepEqual([off.status, off.value], ['unknown', 'Not checked: Homebrew\'s public app list could not be downloaded (no internet connection?)']);

  // Updated during the visit: gone from the AFTER list. An app must still be installed (VLC was
  // removed, so it was not updated); Homebrew's own tools have no app to look for.
  const post = clone(sample('mac-2011-post.json'));
  post.software.apps = post.software.apps.filter((a) => a.name !== 'VLC');
  post.software.appUpdates = { tool: 'index', checked: true, reason: null, detail: null, list: [app('Spotify', 'spotify', '1.1.10.546', '1.2.50.335')] };
  const pre2 = clone(both);
  m = Engine.analyze(pre2, post);
  const updated = m.changes.map((c) => c.text).find((x) => /^Updated \d+ program/.test(x)) || '';
  assert.match(updated, /Google Chrome/);
  assert.match(updated, /\bgit\b/);
  assert.ok(!/VLC/.test(updated), 'a removed app is not counted as updated');
  assert.ok(!/Spotify/.test(updated), 'still has an update');
});

test('program updates: what a partly answered check left out is shown; a Windows scan reads as before', () => {
  const row = (s) => Engine.analyze(s).checksPre.find((c) => c.id === 'app-updates');
  // A Mac where only Homebrew answered: "All up to date" says what was not checked.
  const mac = clone(sample('mac-2011-pre.json'));
  mac.software.appUpdates = { tool: 'homebrew', checked: true, reason: null,
    detail: 'Homebrew\'s public app list could not be downloaded, so only Homebrew\'s programs were checked', list: [] };
  assert.deepEqual([row(mac).status, row(mac).value], ['pass',
    'All up to date (checked with Homebrew). Homebrew\'s public app list could not be downloaded, so only Homebrew\'s programs were checked.']);
  mac.software.appUpdates = { tool: 'index', checked: true, reason: null, detail: 'Homebrew did not answer in time',
    list: [{ name: 'VLC', id: 'vlc', version: '3.0.18', available: '3.0.21', kind: 'app' }] };
  assert.equal(row(mac).value, '1 program can be updated: VLC. Homebrew did not answer in time.');
  // The detail is cleaned and cut short.
  mac.software.appUpdates.detail = 'Bad‮\u0007 ' + 'x'.repeat(500);
  const v = row(mac).value;
  assert.ok(!/[\u0000-\u001f‮]/.test(v));
  assert.ok(v.length < 260, 'cut short: ' + v.length);
  mac.software.appUpdates.detail = { toString: () => 'not text' };
  assert.equal(row(mac).value, '1 program can be updated: VLC');
  // Windows: no detail, so the same words as before.
  const win = sample('windows10-pre.json');
  assert.equal(win.software.appUpdates.detail, null);
  assert.equal(row(win).value, '5 programs can be updated: Adobe Acrobat Reader DC (64-bit), iTunes, Spotify, WinRAR 6.02 (64-bit) and Zoom Workplace');
  const upToDate = clone(win);
  upToDate.software.appUpdates = { tool: 'winget', checked: true, reason: null, detail: null, list: [] };
  assert.equal(row(upToDate).value, 'All up to date');
  delete upToDate.software.appUpdates.detail;
  assert.equal(row(upToDate).value, 'All up to date');
});

// ------------------------------------------------------- update step log (update.json)
const winLog = () => sample('windows10-update.json');
const macLog = () => sample('mac-2011-update.json');
const winVisit = (updates, post) => Engine.analyze(sample('windows10-pre.json'), post === undefined ? sample('windows10-post.json') : post, { updates });

test('update log: each program once, later runs win, and the after scan settles what failed', () => {
  const log = Engine.updateLogReview(winLog());
  assert.equal(log.runs, 2);
  assert.equal(log.date, 'December 10, 2026');
  const p = Object.fromEntries(log.programs.map((x) => [x.name, x]));
  assert.deepEqual(Object.keys(p), ['Ask Toolbar', 'CCleaner', 'Dell SupportAssist', 'Zoom Workplace', 'Spotify']);
  assert.equal(p.Spotify.result, 'done', 'the second run updated Spotify after the first failed');
  assert.equal(p.Spotify.version, '1.2.50.335');
  assert.equal(p['Dell SupportAssist'].result, 'failed');
  assert.deepEqual(log.steps.map((s) => s.key), ['restore-point', 'office', 'windows-updates']);
  assert.equal(log.restartNeeded, false, 'the last run decides');
  // The same file as the visit's "updates" or on its own.
  assert.deepEqual(Engine.updateLogReview({ updates: winLog() }).programs.map((x) => x.name), log.programs.map((x) => x.name));
  // A later "already up to date" keeps the earlier update.
  const u = winLog();
  u.runs.push({ startedAt: '2026-12-10T21:30:00Z', steps: [], programs: [{ name: 'Zoom Workplace', id: 'Zoom.Zoom', action: 'update', version: '7.2.51704', available: '', result: 'not-needed', message: 'Already up to date' }] });
  assert.equal(Engine.updateLogReview(u).programs.find((x) => x.name === 'Zoom Workplace').result, 'done');
});

test('update log: "what I did" names each program once, with the log first and hand updates kept', () => {
  const m = winVisit(winLog());
  const t = texts(m);
  assert.equal(m.changes[0].text, 'Made a restore point before changing anything');
  assert.doesNotMatch(t, /Created a Windows restore point/, 'the restore point is said once');
  assert.match(t, /Removed unwanted software: Ask Toolbar, CCleaner, Driver Booster 9, McAfee WebAdvisor and Wise Registry Cleaner/);
  assert.match(t, /^Updated 4 programs: Zoom Workplace 6\.2\.11 to 7\.2\.51704, Spotify 1\.2\.50\.335 to 1\.2\.80\.300, Google Chrome .+ and WinRAR 6\.02\.0 to 7\.13\.0$/m);
  for (const n of ['Spotify', 'Zoom Workplace', 'CCleaner', 'Ask Toolbar']) assert.equal(t.split(n).length - 1, 1, n + ' once');
  // Office: the log's line, not its version change in the program list.
  assert.match(t, /^Updated Microsoft Office$/m);
  assert.doesNotMatch(t, /Microsoft Office Home and Student 2016 - en-us 16/);
  // Windows updates: the scans' own lines are more specific than the log's.
  assert.doesNotMatch(t, /^Installed Windows updates$/m);
  assert.match(t, /Installed Windows updates \(build/);
  // Dell SupportAssist did not uninstall and is still there: left to do.
  const f = m.recs.find((r) => r.id === 'update-followup');
  assert.deepEqual(f.steps, ['Could not remove Dell SupportAssist: its uninstaller finished, but it is still installed. Remove it in Settings > Apps.']);
  assert.equal(m.updateLog.afterScan, true);
  assert.ok(!m.recs.some((r) => r.id === 'reboot' && /finish installing/.test(r.title)));
});

test('update log: dry runs and broken files are ignored', () => {
  const u = winLog();
  u.runs.forEach((r) => { r.dryRun = true; });
  assert.equal(Engine.updateLogReview(u), null);
  for (const bad of [null, 'x', 42, [], {}, { runs: 'x' }, { runs: [null, 1, 'x', [], { steps: 'x', programs: {} }] }]) assert.equal(Engine.updateLogReview(bad), null);
  // With nothing real, the report is as without the file.
  assert.deepEqual(texts(winVisit(u)), texts(winVisit(null)));
  assert.deepEqual(ids(winVisit(u).recs), ids(winVisit(null).recs));
  // A dry run among real ones is skipped.
  const v = winLog();
  v.runs.push({ startedAt: '2026-12-10T22:00:00Z', dryRun: true, steps: [], programs: [{ name: 'Zoom Workplace', id: 'Zoom.Zoom', action: 'remove', result: 'dry-run', message: '' }] });
  assert.equal(Engine.updateLogReview(v).programs.find((x) => x.name === 'Zoom Workplace').action, 'update');
});

test('update log: tampered fields are checked, cut short and capped', () => {
  const big = 'A'.repeat(100000);
  const html = '<script>alert(1)</script>';
  const u = { version: 1, runs: [{ startedAt: { x: 1 }, finishedAt: big, computer: ['x'], restartNeeded: 'yes',
    steps: [
      { key: 'windows-updates', state: 'done', message: big },
      { key: 'format-c', state: 'done', message: 'x' },
      { key: 'office', state: 'exploded', message: 'x' },
      { key: 'drivers', state: 'failed', message: { toString: 'x' } },
      'not a step', null
    ],
    programs: [
      { name: html + ' \u202e\u0007Tool\u200b', id: 7, action: 'remove', result: 'done', code: '0', message: 'Removed', extra: 'x' },
      { name: big, action: 'update', version: big, available: 3.5, result: 'done', code: 1.5 },
      { name: 'Bad', action: 'format', result: 'done' },
      { name: 'Bad2', action: 'remove', result: 'dry-run' },
      { name: '', action: 'remove', result: 'done' },
      { name: ['x'], action: 'remove', result: 'done' },
      { name: 'Many', action: 'remove', result: 'failed', message: big }
    ].concat(Array.from({ length: 1000 }, (_, i) => ({ name: 'P' + i, action: 'update', result: 'done' }))) }] };
  const log = Engine.updateLogReview(u);
  assert.equal(log.startedAt, null);
  assert.equal(log.finishedAt, null);
  assert.equal(log.computer, '');
  assert.equal(log.restartNeeded, false);
  assert.deepEqual(log.steps.map((s) => s.key + ':' + s.state), ['windows-updates:done', 'drivers:failed']);
  assert.equal(log.steps[0].message.length, 300);
  assert.equal(log.steps[1].message, '');
  assert.equal(log.programs.length, 300, 'the list is capped');
  const [a, b] = log.programs;
  assert.equal(a.name, html + ' Tool', 'control and direction characters are dropped (escaping is the report\'s job)');
  assert.equal(a.id, '7');
  assert.equal(a.code, null);
  assert.equal(b.name.length, 200);
  assert.equal(b.version.length, 60);
  assert.equal(b.available, '3.5');
  assert.equal(b.code, null);
  assert.ok(!log.programs.some((p) => /^Bad/.test(p.name)));
  const many = log.programs.find((p) => p.name === 'Many');
  assert.ok(many.message.length <= 300);
  assert.ok(log.todo.every((t) => t.text.length < 700));
  // The whole report still builds.
  const m = winVisit(u);
  assert.ok(m.changes.length && m.recs.length);
});

test('update log: before the after scan, the report shows the update step\'s work and what is left', () => {
  const u = winLog();
  u.runs[1].restartNeeded = true;
  const m = Engine.analyze(sample('windows10-pre.json'), null, { updates: u });
  const t = texts(m);
  assert.equal(m.updateLog.afterScan, false);
  assert.equal(m.updateLog.restartPending, true);
  assert.match(t, /^Made a restore point before changing anything$/m);
  assert.match(t, /^Installed Windows updates$/m);
  assert.match(t, /^Updated Microsoft Office$/m);
  assert.match(t, /^Removed unwanted software: Ask Toolbar and CCleaner$/m);
  assert.match(t, /^Updated 2 programs: Zoom Workplace 6\.2\.11 to 7\.2\.51704 and Spotify 1\.2\.50\.335 to 1\.2\.80\.300$/m);
  // The recommendations start from the computer as the update step left it.
  const pups = m.recs.find((r) => r.id === 'pups');
  assert.doesNotMatch(pups.title, /CCleaner|Ask Toolbar/);
  assert.ok(!m.recs.some((r) => r.id === 'updates-install'), 'Windows updates were installed');
  const restart = m.recs.find((r) => r.id === 'reboot');
  assert.ok(restart, 'a restart is still needed');
  assert.ok(m.recs.find((r) => r.id === 'update-followup').steps.some((s) => /Could not remove Dell SupportAssist/.test(s)));
  const prog = Object.fromEntries(m.programs.list.map((x) => [x.name, x.state]));
  assert.equal(prog.CCleaner, 'removed');
  assert.equal(prog['Ask Toolbar'], 'removed');
  assert.equal(prog['Driver Booster 9'], 'now');
  // With no log, the single scan is as before.
  assert.ok(Engine.analyze(sample('windows10-pre.json'), null).recs.find((r) => r.id === 'pups').title.includes('CCleaner'));
});

test('update log: an after scan from before the update step does not count as after it', () => {
  const post = clone(sample('windows10-post.json'));
  post.collectedAt = '2026-12-10T16:00:00Z';
  const log = Engine.updateLogReview(winLog(), { pre: Engine.prepare(sample('windows10-pre.json')), post: Engine.prepare(post) });
  assert.equal(log.afterScan, false);
});

test('update log: a failed item fixed by hand before the after scan is not left to do', () => {
  const u = winLog();
  const post = clone(sample('windows10-post.json'));
  post.software.apps = post.software.apps.filter((a) => a.name !== 'Dell SupportAssist');
  const m = winVisit(u, post);
  assert.equal(m.updateLog.programs.find((p) => p.name === 'Dell SupportAssist').resolved, true);
  assert.ok(!m.recs.some((r) => r.id === 'update-followup'));
  // A failed update that the after scan shows at the new version is settled too.
  delete u.runs[1];
  u.runs.length = 1;
  const l2 = Engine.updateLogReview(u, { pre: Engine.prepare(sample('windows10-pre.json')), post: Engine.prepare(sample('windows10-post.json')) });
  assert.equal(l2.programs.find((p) => p.name === 'Spotify').resolved, true);
});

test('update log: failures that a recommendation already covers are added to it; system steps', () => {
  // Without an after scan, the failed removal of an unwanted program joins "Remove unwanted programs".
  const u = winLog();
  u.runs[0].programs.push({ name: 'Wise Registry Cleaner', id: 'WiseCleaner.WiseRegistryCleaner', action: 'remove', version: '11.1.5', result: 'failed', code: 1, message: 'winget could not find it. Remove it in Settings > Apps instead.' });
  u.runs[0].steps.push({ key: 'win11', state: 'started', message: 'Windows 11 setup is open. Follow it to the end; it restarts the PC.' });
  u.runs[0].steps[2] = { key: 'windows-updates', state: 'failed', message: 'Windows Update could not install 1 update.' };
  const m = Engine.analyze(sample('windows10-pre.json'), null, { updates: u });
  const pups = m.recs.find((r) => r.id === 'pups');
  assert.ok(pups.steps.some((s) => /^I could not remove Wise Registry Cleaner automatically: winget could not find it/.test(s)));
  assert.ok(!m.recs.find((r) => r.id === 'update-followup').steps.some((s) => /Wise/.test(s)), 'said once');
  const t = texts(m);
  assert.match(t, /^Started the upgrade to Windows 11$/m);
  assert.doesNotMatch(t, /^Installed Windows updates$/m);
  // The failed Windows updates join the recommendation to install them.
  const wu = m.recs.find((r) => r.id === 'updates-install');
  assert.ok(wu && wu.steps.some((s) => /Windows Update could not install 1 update/.test(s)));
  assert.ok(m.recs.find((r) => r.id === 'update-followup').steps.some((s) => /^Let the upgrade to Windows 11 finish: Windows 11 setup is open/.test(s)));
  assert.equal(m.updateLog.win11Started, true);
});

test('update log: Mac sample with Homebrew names and macOS updates started', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json'), { updates: macLog() });
  const log = m.updateLog;
  assert.deepEqual(log.programs.map((p) => p.name + ':' + p.result), ['Google Chrome:done', 'MacKeeper:done']);
  assert.ok(log.programs[0].icon && log.programs[0].icon.startsWith('data:image/png;base64,'), 'icon from the scan');
  assert.equal(log.steps[0].state, 'started');
  assert.equal(log.steps[0].resolved, true, 'the after scan checked for updates');
  const t = texts(m);
  assert.equal(t.split('Google Chrome').length - 1, 1);
  assert.match(t, /Removed unwanted software: MacKeeper/);
  assert.ok(!m.recs.some((r) => r.id === 'update-followup'));
  // Before the after scan: the macOS updates are still to finish.
  const one = Engine.analyze(sample('mac-2011-pre.json'), null, { updates: macLog() });
  assert.match(texts(one), /^Started installing macOS updates$/m);
  assert.ok(one.recs.some((r) => r.id === 'updates-install' && r.steps.some((s) => /^Started during the visit: Software Update is open/.test(s))));
});

test('update log: a winget repair is listed in "what I did"', () => {
  const u = winLog();
  u.runs.unshift({ id: 'w', startedAt: '2026-12-10T19:55:00Z', finishedAt: '2026-12-10T19:58:00Z', computer: 'DESKTOP-7K2Q9LM', dryRun: false, restartNeeded: false,
    steps: [{ key: 'winget', state: 'done', message: 'Repaired winget (Microsoft\'s app installer) so programs can be updated.' }], programs: [] });
  assert.ok(Engine.updateLogReview(u).steps.some((s) => s.key === 'winget' && s.state === 'done'));
  assert.match(texts(winVisit(u)), /^Repaired winget, Windows' app installer, so programs can be updated$/m);
  // A failed repair is not something done.
  u.runs[0].steps[0].state = 'failed';
  assert.doesNotMatch(texts(winVisit(u)), /Repaired winget/);
});

test('removed Mac startup items are named by their program, not their internal label', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  const line = m.changes.map((c) => c.text).find((t) => /startup item/.test(t));
  assert.equal(line, 'Removed 5 startup items (from Adobe, MacKeeper and TeamViewer)');
  // On Windows an uninstaller takes its startup item with it: AnyDesk, Driver Booster and McAfee
  // WebAdvisor were uninstalled, so their startup items are not listed again.
  const w = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  assert.ok(!w.changes.some((c) => /startup item/.test(c.text)));
  // A startup item removed by itself, whose program stays, is listed.
  const pre = sample('windows10-pre.json');
  pre.software.startup.push({ name: 'Spotify Web Helper', command: 'C:\\Users\\Robin\\AppData\\Roaming\\Spotify\\SpotifyWebHelper.exe' });
  assert.ok(Engine.analyze(pre, sample('windows10-post.json')).changes.some((c) => c.text === 'Removed 1 startup item: Spotify Web Helper'));
});

test('dates are on the computer\'s own clock: an evening check-up is not dated the next day', () => {
  const old = process.env.TZ;
  process.env.TZ = 'America/New_York';
  try {
    // Scans save times in UTC: 01:30 UTC on Dec 14 is 8:30 PM on Dec 13 in New York.
    assert.equal(Engine.localDay('2026-12-14T01:30:00Z'), '2026-12-13');
    assert.equal(Engine.fmtDay('2026-12-14T01:30:00Z'), 'Dec 13, 2026');
    // A date alone is that day wherever it is read.
    assert.equal(Engine.fmtDay('2026-08-12'), 'Aug 12, 2026');
    const s = sample('windows10-post.json');
    s.collectedAt = '2026-12-14T01:30:00Z';
    s.os.lastBoot = '2026-12-13T15:00:00Z'; // 10 AM the same day
    assert.equal(Engine.analyze(s).device.lastBoot, 'Dec 13, 2026 (today)');
    s.os.lastBoot = '2026-12-13T04:30:00Z'; // 11:30 PM the day before: under 24 hours, but yesterday
    assert.equal(Engine.analyze(s).device.lastBoot, 'Dec 12, 2026 (yesterday)');
  } finally {
    if (old === undefined) delete process.env.TZ; else process.env.TZ = old;
  }
});

test('removed programs: "other" only when other kinds were removed too', () => {
  const pre = sample('windows10-post.json');
  const post = sample('windows10-post.json');
  post.software.apps = post.software.apps.filter((a) => !/^Spotify/.test(a.name));
  assert.ok(Engine.analyze(pre, post).changes.some((c) => /^Uninstalled a program: Spotify/.test(c.text)));
});

test('a Mac on a supported macOS: the upgrade is optional, not counted twice, with System Settings steps', () => {
  const s = sample('mac-2011-pre.json');
  s.device.modelId = 'Mac16,11';
  s.device.marketingName = 'Mac mini (2024)';
  s.device.arch = 'arm64';
  s.device.cpu = 'Apple M4';
  s.os.version = '26.7.2';
  s.os.build = '25H123';
  s.security.firewall = { enabled: false };
  // Software Update offers a minor update and the next major macOS; an older kit kept Apple's whole line.
  s.updates.pending = [
    { label: 'macOS Tahoe 26.7.3-25H200', title: 'macOS Tahoe 26.7.3, Version: 26.7.3, Size: 3107325KiB, Recommended: YES, Action: restart,' },
    { label: 'macOS Golden Gate 27.2.1-27C77', title: 'macOS Golden Gate 27.2.1', version: '27.2.1' }
  ];
  const m = Engine.analyze(s);
  const recs = Object.fromEntries(m.recs.map((r) => [r.id, r]));
  assert.equal(recs['updates-install'].title, 'Install the waiting update');
  assert.match(recs['updates-install'].body, /waiting: macOS Tahoe 26\.7\.3\.$/);
  assert.equal(recs['updates-install'].steps[0], 'Apple menu > System Settings > General > Software Update.');
  const up = recs['mac-upgrade'];
  assert.equal(up.priority, 'optional', 'Tahoe still gets security fixes');
  assert.match(up.body, /macOS Tahoe still gets security fixes, so there is no rush/);
  assert.ok(!/no longer does/.test(up.body));
  assert.match(up.steps[1], /^Apple menu > System Settings > General > Software Update, and choose macOS Golden Gate\./);
  assert.match(recs.firewall.steps[0], /^System Settings > Network > Firewall/);
  assert.ok(!m.recs.some((r) => /System Preferences/.test((r.steps || []).join(' '))), 'no System Preferences on macOS 13 and later');
});

test('update log: Homebrew\'s own words are left out of the report', () => {
  const u = Engine.updateLogReview({ runs: [{ startedAt: '2026-12-10T10:00:00Z', steps: [], programs: [
    { name: 'Google Chrome', action: 'update', result: 'failed', message: 'Could not update it (Homebrew stopped with code 1). Homebrew said: Error: Download failed' }] }] }, {});
  assert.equal(u.programs[0].message, 'Could not update it.');
});

// ------------------------------------------------------------- the score

const check = (id, status, extra) => Object.assign({ id, status }, extra);
const passes = ['memory', 'storage-type', 'encryption', 'secure-boot', 'tpm', 'guest', 'activation', 'reboot', 'accounts-ok', 'backup', 'firewall', 'browsers', 'disk-health', 'updates-recent', 'updates-auto', 'uac', 'smb1', 'disk-space', 'updates-pending', 'auto-login', 'dns', 'shares'];

test('score: serious problems limit it, each further one takes 5 more off', () => {
  const rest = passes.map((id) => check(id, 'pass'));
  const s = (...bad) => Engine.score(bad.concat(rest.filter((r) => !bad.some((b) => b.id === r.id))));
  assert.equal(s().pct, 100);
  assert.equal(s(check('os-support', 'warn', { level: 'ending', hold: 'x' })).pct, 84);
  assert.equal(s(check('os-support', 'warn', { level: 'esu', hold: 'x' })).pct, 69);
  assert.equal(s(check('os-support', 'fail', { level: 'no', hold: 'x' })).pct, 35);
  assert.equal(s(check('antivirus', 'fail')).grade, 'F');
  assert.equal(s(check('disk-health', 'warn')).pct, 69);
  assert.equal(s(check('antivirus', 'warn'), check('os-support', 'warn', { level: 'esu', hold: 'x' })).pct, 59);
  assert.equal(s(check('antivirus', 'fail'), check('firewall', 'fail'), check('backup', 'fail')).pct, 29);
  assert.deepEqual(s(check('memory', 'warn')).holds, []);
});

// Windows 10 on extended updates that can't run Windows 11, antivirus out of date, 7 warnings.
function esuPc() {
  const s = sample('windows10-post.json');
  s.security.antivirus = [{ name: 'Norton', enabled: true, upToDate: false }];
  return s;
}

test('score: an extended-updates PC with stale antivirus is a D, and says why', () => {
  const m = Engine.analyze(esuPc());
  assert.equal(m.scorePre.grade, 'D');
  assert.equal(m.scorePre.pct, 59);
  assert.deepEqual(m.scorePre.holds, ['virus protection is out of date', 'Windows 10 only gets extended security fixes, until October 12, 2027']);
  const html = Render.renderReport(m, { actions: [], recs: m.recs });
  assert.match(html, /<b>Held down by:<\/b> virus protection is out of date; Windows 10 only gets extended security fixes, until October 12, 2027\./);
  assert.match(html, />Some important problems remain<|>Has some important problems</);
  assert.equal(Engine.condition(m).overall, 'fail');
});

// ------------------------------------------------------- ignore and skipped

const upd = (programs) => ({ runs: [{ startedAt: '2026-12-13T19:00:00Z', finishedAt: '2026-12-13T19:30:00Z', steps: [], programs }] });
const act = (name, action, result, message, code) => ({ name, id: '', action, version: '1', available: '2', result, code: code == null ? null : code, message });

test('ignored programs need no attention and are listed; skipped ones are not work done', () => {
  const s = sample('windows10-pre.json');
  const plain = Engine.analyze(s);
  const names = plain.programs.list.filter((x) => x.kind !== 'addon').map((x) => x.name);
  const apps = plain.latest.software.appUpdates.list.map((x) => x.name);
  const updates = upd(names.concat(apps).map((n) => act(n, 'ignore', 'done', 'Ignored: not suggested again')));
  const m = Engine.analyze(s, null, { updates });
  const c = Object.fromEntries(m.checksPre.map((x) => [x.id, x]));
  for (const id of ['app-updates', 'pups', 'unusual-apps', 'old-software']) assert.equal(c[id].status, 'pass', id);
  assert.match(c.pups.value, /left as they are, by choice/);
  assert.ok(!m.recs.some((r) => ['app-updates', 'pups', 'unusual-apps', 'old-software', 'update-followup'].includes(r.id)));
  assert.doesNotMatch(texts(m), /Removed|Updated/);
  const html = Render.renderReport(m, { actions: [], recs: m.recs });
  assert.match(html, /<b>Left as they are, by choice:<\/b> /);
  assert.equal(m.updateLog.programs.length, 0);

  const k = Engine.analyze(s, null, { updates: upd([act(apps[0], 'update', 'skipped', 'Skipped'), act(names[0], 'remove', 'skipped', 'Skipped')]) });
  assert.equal(k.updateLog.programs.length, 0);
  assert.equal(k.updateLog.todo.length, 0);
  assert.equal(k.checksPre.find((x) => x.id === 'app-updates').status, 'warn');
  assert.doesNotMatch(texts(k), /Removed|Updated/);
});

// ------------------------------------------------------------- no internet

test('no internet: error codes and a failed update scan are said in plain words', () => {
  const log = Engine.updateLogReview({ runs: [{ startedAt: '2026-12-13T19:00:00Z', steps: [{ key: 'windows-updates', state: 'failed', message: 'Windows Update failed (error 0x8024402C).' }, { key: 'winget', state: 'failed', message: 'winget stopped: -2147012889' }],
    programs: [act('Zoom', 'update', 'failed', 'Could not update it (exit code -2147012889)', -2147012889), act('VLC', 'update', 'failed', 'Its installer failed', -2147012867), act('Git', 'update', 'failed', 'Disk full (0x80070070)')] }] });
  const said = log.todo.map((t) => t.text).join('\n');
  assert.equal((said.match(/the PC was not connected to the internet/gi) || []).length, 4, said);
  assert.doesNotMatch(said, /0x|-214/);
  assert.match(said, /Could not update Git: disk full\./i);

  const s = sample('windows10-pre.json');
  s.updates.scanned = false;
  s.updates.scanError = 'Windows Update could not be reached; is the internet connected?';
  const row = Engine.analyze(s).checksPre.find((x) => x.id === 'updates-pending');
  assert.equal(row.value, 'Not checked: the PC was not connected to the internet');
});


// ------------------------------------------------- Defender on, old virus list

test('Defender that is on is never reported as off; an old virus list says to update it', () => {
  const run = (antivirus, defender) => {
    const s = sample('windows10-post.json');
    s.security.antivirus = antivirus;
    s.security.defender = defender;
    const m = Engine.analyze(s);
    return { row: m.checksPre.find((x) => x.id === 'antivirus'), rec: m.recs.find((r) => r.id === 'antivirus'), m };
  };
  const on = { antivirusEnabled: true, realtime: true, signatureAgeDays: 124 };
  // Offline: Security Center says on but out of date.
  for (const list of [[{ name: 'Windows Defender', enabled: true, upToDate: false }], [{ name: 'Windows Defender', enabled: false, upToDate: false }], []]) {
    const r = run(list, on);
    assert.deepEqual([r.row.status, r.row.value], ['warn', 'Microsoft Defender is on, but its virus list is 124 days old']);
    assert.equal(r.rec.body, 'Microsoft Defender is on, but its virus list is 124 days old. Connect to the internet so it updates.');
    assert.doesNotMatch(JSON.stringify(r.m.recs) + r.m.summary, /turn it on|get virus protection working/i);
  }
  const fine = run([{ name: 'Windows Defender', enabled: false, upToDate: false }], { antivirusEnabled: true, realtime: true, signatureAgeDays: 1 });
  assert.equal(fine.row.status, 'pass');
  assert.equal(fine.rec, undefined);
  const off = run([{ name: 'Windows Defender', enabled: false, upToDate: false }], { antivirusEnabled: true, realtime: false });
  assert.equal(off.row.status, 'fail');
  assert.equal(off.rec.title, 'Get virus protection working');
});

// ------------------------------------------------- answers typed at the computer

test('typed answers: a newer scan wins over older saved form fields', () => {
  const pre = { visit: { owner: 'Pat', nickname: '', notes: [] } };
  const post = { visit: { owner: '', nickname: 'Den PC', notes: ['Cleaned the fan'] } };
  const answers = Engine.visitAnswers(pre, post);
  assert.deepEqual(answers, { client: 'Pat', nickname: 'Den PC', otherWork: 'Cleaned the fan' });
  const blank = { client: '', nickname: '', otherWork: '' };
  assert.deepEqual(Engine.savedFields({ fields: blank }, answers), answers);
  assert.deepEqual(Engine.savedFields({ fields: blank, seen: { client: 'Pat', nickname: '', otherWork: '' } }, answers), { client: '', nickname: 'Den PC', otherWork: 'Cleaned the fan' }, 'a field you cleared stays cleared');
  assert.equal(Engine.savedFields({ fields: { client: 'Patricia' }, seen: answers }, answers).client, 'Patricia');
});

// ------------------------------------------------- audit fixes: checks that say what is true

const rowOf = (s, id, ref) => Engine.checks(Engine.prepare(s), ref || new Date(s.collectedAt)).find((k) => k.id === id);
const win10With = (fn) => { const s = clone(sample('windows10-pre.json')); s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.security.tpm = { present: true, version: '2.0' }; s.security.secureBoot = true; s.win11 = { indicators: [] }; fn(s); return s; };

test('Windows 11 readiness: Windows\' newest result counts (by release, not by name), and the scan can rule out an old red mark', () => {
  // NI23H2 (2023) sorts after GE25H2 as text, but GE25H2 is the newer result.
  const greenNow = win10With((s) => { s.win11.indicators = [{ key: 'GE25H2', upgEx: 'Green', redReason: 'None' }, { key: 'NI23H2', upgEx: 'Red', redReason: 'TpmVersion UefiSecureBoot' }]; });
  assert.equal(Engine.win11Eligibility(Engine.prepare(greenNow)).verdict, 'yes');
  const redNow = win10With((s) => { s.win11.indicators = [{ key: 'NI23H2', upgEx: 'Green', redReason: 'None' }, { key: 'GE24H2', upgEx: 'Red', redReason: 'CpuFms' }]; });
  assert.equal(Engine.win11Eligibility(Engine.prepare(redNow)).verdict, 'no', 'the newer red result is the one that counts');
  // UNV is the newest of all; its TPM and Secure Boot reasons are wrong when the scan finds both on.
  const ruledOut = win10With((s) => { s.win11.indicators = [{ key: 'UNV', upgEx: 'Red', redReason: 'TpmVersion UefiSecureBoot' }, { key: 'GE25H2', upgEx: 'Green', redReason: 'None' }]; });
  const e = Engine.win11Eligibility(Engine.prepare(ruledOut));
  assert.deepEqual([e.verdict, e.blockers, e.fixable], ['yes', [], []]);
  assert.equal(rowOf(ruledOut, 'tpm').value, 'TPM 2.0');
  assert.equal(rowOf(ruledOut, 'os-latest').value, 'Windows 11 upgrade available (free)');
});

test('Windows 11 readiness: no TPM found on a supported processor says it may be turned off, not that there is none', () => {
  const s = win10With((x) => { x.security.tpm = { present: false }; });
  assert.equal(rowOf(s, 'tpm').value, 'Not found: it may be turned off in the startup settings');
  assert.equal(rowOf(s, 'tpm').status, 'warn', 'something the person can do, so it gets advice');
  assert.equal(rowOf(s, 'os-latest').value, 'Windows 11 not possible yet: no TPM 2.0 security chip found (it may be turned off in the startup settings)');
  const old = win10With((x) => { x.security.tpm = { present: false }; x.device.cpu = 'Intel(R) Core(TM) i5-6200U CPU @ 2.30GHz'; });
  assert.equal(rowOf(old, 'tpm').value, 'None found');
  assert.equal(rowOf(old, 'tpm').status, 'info');
  // Legacy BIOS: the drive must be converted first, which is not "a settings change".
  const legacy = win10With((x) => { x.device.firmwareMode = 'Legacy BIOS'; x.security.secureBoot = false; });
  assert.equal(rowOf(legacy, 'os-latest').value, 'Windows 11 possible after the drive is converted to the newer startup mode (UEFI)');
  assert.equal(rowOf(legacy, 'os-latest').variant, 'fixable');
  assert.equal(rowOf(legacy, 'secure-boot').variant, 'legacy');
});

test('Windows firewall: the workplace (Domain) setting alone is not "off"; one kind of network off is said in plain words', () => {
  const fw = (profiles) => { const s = clone(sample('windows10-pre.json')); s.security.firewall = { profiles, products: [], enabled: !Object.keys(profiles).some((k) => profiles[k] === false) }; return rowOf(s, 'firewall'); };
  const dom = fw({ Domain: false, Private: true, Public: true });
  assert.deepEqual([dom.status, dom.value], ['pass', 'On for home and public networks']);
  const pub = fw({ Domain: true, Private: true, Public: false });
  assert.deepEqual([pub.status, pub.value, pub.variant, pub.hold], ['fail', 'Off for public networks', 'partial', 'the firewall is off for some networks']);
  assert.equal(fw({ Domain: false, Private: false, Public: true }).value, 'Off for home or work networks');
  const all = fw({ Domain: false, Private: false, Public: false });
  assert.deepEqual([all.status, all.value, all.hold], ['fail', 'Off', 'the firewall is off']);
  assert.deepEqual([fw({ Domain: true, Private: false, Public: false }).value], ['Off'], 'off wherever a home PC goes');
  const s = clone(sample('windows10-pre.json'));
  assert.ok(Engine.score(Engine.checks(Engine.prepare(s), new Date(s.collectedAt))).holds.includes('the firewall is off for some networks'));
});

test('System Integrity Protection: a custom configuration is partly off, and macOS\'s own words are never shown', () => {
  const sip = (sipOn, text) => { const s = clone(sample('mac-2011-post.json')); s.security.sip = sipOn; s.security.sipStatus = text; return rowOf(s, 'sip'); };
  const custom = sip(true, 'System Integrity Protection status: enabled (Custom Configuration).\n\nConfiguration:\n\tKext Signing: disabled');
  assert.deepEqual([custom.status, custom.value], ['warn', 'Partly turned off']);
  const oclp = sip(null, 'System Integrity Protection status: unknown (Custom Configuration).\n\nConfiguration:\n\tKext Signing: disabled\n\nThis is an unsupported configuration');
  assert.deepEqual([oclp.status, oclp.value], ['warn', 'Partly turned off']);
  const odd = sip(null, 'csrutil: something unexpected');
  assert.deepEqual([odd.status, odd.value], ['unknown', 'Unknown']);
  assert.deepEqual([sip(true, 'System Integrity Protection status: enabled.').value, sip(false, 'System Integrity Protection status: disabled.').status], ['On', 'fail']);
});

test('update checks: Apple\'s server not answering is not "offline", and a system with no more updates is not told to update', () => {
  const s = clone(sample('mac-2011-pre.json'));
  s.updates.scanned = false;
  s.updates.scanError = 'could not reach Apple (check the internet connection)';
  assert.equal(rowOf(s, 'updates-pending').value, 'Not checked: Apple\'s update server did not answer');
  s.updates.scanError = 'Not connected to the internet';
  assert.equal(rowOf(s, 'updates-pending').value, 'Not checked: the Mac was not connected to the internet');
  // Sierra gets no more updates: nothing waiting (or not checked) means there is nothing to install.
  const r = rowOf(s, 'updates-recent');
  assert.equal(r.status, 'info');
  assert.match(r.value, /^Mar 30, 2018 \(.+\); this system no longer gets updates$/);
  s.updates.scanned = true;
  s.updates.pending = [{ name: 'Security Update 2019-006' }];
  assert.equal(rowOf(s, 'updates-recent').status, 'fail', 'updates still waiting can be installed');
});

test('update checks: a supported Mac with nothing waiting is up to date, even two months after the last update', () => {
  const s = clone(sample('mac-2011-pre.json'));
  Object.assign(s.os, { version: '15.7.2', build: '24G325' });
  s.device.modelId = 'MacBookPro15,1';
  s.collectedAt = '2026-12-16T10:00:00Z';
  s.updates.lastInstalled = '2026-10-25T10:00:00Z';
  s.updates.scanned = true;
  s.updates.pending = [];
  assert.equal(rowOf(s, 'updates-recent').status, 'pass');
  s.updates.scanned = false;
  assert.equal(rowOf(s, 'updates-recent').status, 'warn', 'not checked: the age alone decides');
});

test('newest macOS for this Mac: a patched Mac running a newer one, and an upgrade that is itself out of support', () => {
  const s = clone(sample('mac-2011-post.json'));
  Object.assign(s.os, { version: '15.7.2', build: '24G325' });
  assert.match(rowOf(s, 'os-latest').value, /^Yes: it runs macOS .*15\.7\.2.*, newer than Apple supports on this Mac$/);
  assert.equal(rowOf(sample('mac-2011-post.json'), 'os-latest').value, 'Yes: macOS High Sierra is the newest for this Mac');
  assert.equal(rowOf(sample('mac-2011-pre.json'), 'os-latest').value, 'Can upgrade to macOS High Sierra (it no longer gets security fixes either)');
});

test('Windows Home with encryption off: "not available" only when nothing was read about the drive', () => {
  const s = clone(sample('windows10-post.json'));
  s.security.encryption = { enabled: false, status: 'FullyDecrypted', protection: 'Off' };
  const r = rowOf(s, 'encryption');
  assert.deepEqual([r.value, r.variant], ['Off', 'home']);
  s.security.encryption = { enabled: false };
  assert.equal(rowOf(s, 'encryption').value, 'Off (not available on this Windows Home PC)');
});

test('update log: Windows Update\'s result numbers and "review update history" are said in plain words', () => {
  const log = Engine.updateLogReview({ runs: [{ startedAt: '2026-12-13T19:00:00Z', finishedAt: '2026-12-13T19:30:00Z', programs: [], steps: [
    { key: 'windows-updates', state: 'attention', message: 'Installed 2 update(s); 2 need attention: 2026-11 Cumulative Update (KB5068781) (result 4, 0x80070002); Security Intelligence Update (KB2267602) (Install failed, 0x800F0922); Driver (Install failed, no error code); Feature update (result 4, 0x80072EE7).' },
    { key: 'drivers', state: 'failed', message: 'Windows Update installation did not complete (result code 4). Review update history, then retry.' }] }] }, {});
  const said = JSON.stringify(log);
  assert.doesNotMatch(said, /0x[0-9a-f]{8}|result \d|result code|no error code|Install failed|Review update history/i);
  assert.match(said, /Cumulative Update \(KB5068781\);/);
  assert.match(said, /Feature update \(the PC was not connected to the internet\)/, 'an offline code still becomes plain words');
  assert.match(said, /Try Windows Update again after a restart\./);
});

// ---- Protection against scams: Defender's extra protection, SmartScreen, and scam routes weighing more

const defenderPc = (def, smart) => {
  const s = clone(sample('windows10-pre.json'));
  s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true, productState: 397568 }];
  s.security.defender = Object.assign({ serviceEnabled: true, antivirusEnabled: true, realtime: true, signatureAgeDays: 0, runningMode: 'Normal' }, def);
  s.security.smartScreen = smart === undefined ? 'Warn' : smart;
  return s;
};

test('Defender\'s extra protection: tamper protection and blocking unwanted apps, only when Defender is the protection in use', () => {
  assert.deepEqual([rowOf(defenderPc({ tamperProtected: true, puaProtection: 1 }), 'defender-extras')].map((r) => [r.status, r.value]), [['pass', 'On']]);
  const off = rowOf(defenderPc({ tamperProtected: false, puaProtection: 0 }), 'defender-extras');
  assert.deepEqual([off.status, off.value], ['warn', 'Off: tamper protection and blocking of unwanted apps']);
  assert.equal(rowOf(defenderPc({ tamperProtected: true, puaProtection: 2 }), 'defender-extras').value, 'Off: blocking of unwanted apps', 'audit mode only watches');
  assert.equal(rowOf(defenderPc({ tamperProtected: true }), 'defender-extras').status, 'pass', 'one known setting is enough');
  assert.equal(rowOf(defenderPc({}), 'defender-extras'), undefined, 'nothing known, nothing said');
  // Another virus protection that is on has its own settings.
  const other = defenderPc({ tamperProtected: false, puaProtection: 0 });
  other.security.antivirus.push({ name: 'Norton 360', enabled: true, upToDate: true });
  assert.equal(rowOf(other, 'defender-extras'), undefined);
  assert.equal(rowOf(sample('windows10-pre.json'), 'defender-extras'), undefined, 'McAfee is the one in use there');
  // What to do: in the report and in the QAC apps.
  const recs = Engine.analyze(defenderPc({ tamperProtected: false, puaProtection: 0 })).recs;
  const r = recs.find((x) => x.id === 'defender-extras');
  assert.equal(r.priority, 'soon');
  assert.match(r.body, /^Microsoft Defender has tamper protection and blocking of unwanted apps turned off\./);
  assert.ok(r.steps.some((t) => /Tamper Protection on/.test(t)) && r.steps.some((t) => /Potentially unwanted app blocking on/.test(t)));
  const m = Engine.reportModel([{ at: '2026-12-16T10:00:00Z', scan: defenderPc({ tamperProtected: false, puaProtection: 0 }) }], []);
  const a = m.attention.find((x) => x.id === 'defender-extras');
  assert.equal(a.title, 'Some of Microsoft Defender\'s protection is off');
  assert.match(a.action, /Tamper protection is under Virus & threat protection/);
});

test('SmartScreen: off is flagged, on or a policy that turns it on passes, unknown says nothing', () => {
  const row = (v) => rowOf(defenderPc({ tamperProtected: true, puaProtection: 1 }, v), 'smartscreen');
  for (const v of ['Off', 'off', '0']) assert.deepEqual([row(v).status, row(v).value], ['warn', 'Off'], v);
  for (const v of ['Warn', 'RequireAdmin', 'Prompt', '1']) assert.equal(row(v).status, 'pass', v);
  assert.equal(row(''), undefined);
  assert.equal(row(null), undefined);
  const r = Engine.analyze(defenderPc({ tamperProtected: true, puaProtection: 1 }, 'Off')).recs.find((x) => x.id === 'smartscreen');
  assert.equal(r.priority, 'soon');
  assert.match(r.steps[0], /Check apps and files on/);
});

test('scam routes weigh more: remote-control apps and websites allowed to show notifications', () => {
  const base = [check('antivirus', 'pass'), check('firewall', 'pass'), check('backup', 'pass')];
  const with1 = (id) => Engine.score(base.concat([check(id, 'warn')])).pct;
  // Weight 3: a warning costs half of 3 out of 3+4+3+3.
  assert.equal(with1('remote-tools'), Math.round((10 + 1.5) / 13 * 100));
  assert.equal(with1('browser-notifications'), Math.round((10 + 1) / 12 * 100));
  assert.equal(with1('defender-extras'), Math.round((10 + 1) / 12 * 100));
  assert.equal(with1('smartscreen'), Math.round((10 + 1) / 12 * 100));
});
