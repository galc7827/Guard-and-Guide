'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const Engine = require('../apps/core/app/engine.js');
const sample = (f) => JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'test', 'fixtures', 'samples', f), 'utf8'));
const clone = (o) => JSON.parse(JSON.stringify(o));
const ids = (list) => list.map((x) => x.id);

// The checks of one scan (or of two, an earlier and a later one), with the same field names the
// tests below read: checksPre/checksPost, scores, the system's support state and the device name.
function view(preRaw, postRaw) {
  const when = (s) => new Date(s.collectedAt);
  const pre = Engine.prepare(preRaw);
  const post = postRaw ? Engine.prepare(postRaw) : null;
  const latest = post || pre;
  const checksPre = Engine.checks(pre, when(pre));
  const checksPost = post ? Engine.checks(post, when(post)) : null;
  const rows = [];
  const byId = (list) => Object.fromEntries((list || []).map((c) => [c.id, c]));
  const a = byId(checksPre);
  const b = byId(checksPost);
  Object.keys(Object.assign({}, a, b)).forEach((id) => rows.push({ id, pre: a[id] || null, post: b[id] || null }));
  const model = Engine.reportModel([{ at: latest.collectedAt, scan: postRaw || preRaw }], []);
  return { checksPre, checksPost, rows, scorePre: Engine.score(checksPre), scorePost: checksPost ? Engine.score(checksPost) : null,
    os: Engine.osInfo(latest, when(latest)), osPre: Engine.osInfo(pre, when(pre)), device: model.computer };
}

test('2011 MacBook Pro: Sierra is unsupported and High Sierra is the ceiling', () => {
  const m = view(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  assert.equal(m.osPre.support.state, 'no');
  assert.equal(m.osPre.upgrade.target, '10.13');
  assert.equal(m.osPre.upgrade.atNewest, false);
  assert.equal(m.os.upgrade.atNewest, true);
  assert.equal(m.os.support.state, 'no');
  assert.equal(m.device.name, 'MacBook Pro (13-inch, Early 2011)');
});

test('Windows 10 laptop: unsupported, then on extended updates, not Windows 11 capable', () => {
  const m = view(sample('windows10-pre.json'), sample('windows10-post.json'));
  assert.equal(m.osPre.support.state, 'no');
  assert.equal(m.os.support.state, 'esu');
  assert.equal(m.os.upgrade.elig.verdict, 'no');
  assert.equal(m.device.name, 'Dell Inspiron 5559');
  const post = Object.fromEntries(m.checksPost.map((c) => [c.id, c]));
  assert.equal(post.antivirus.status, 'pass', 'Defender is working');
  assert.equal(post['disk-space'].status, 'pass', '96 GB free is plenty');
});

const DEC_ESU = '2026-12 Cumulative Update for Windows 10 Version 22H2 for x64-based Systems (KB5143583)';

test('extended updates on Windows 10: the build or the licence tells, not the date of just any update', () => {
  // Microsoft also gives PCs that are not signed up an update that prepares for signing up (KB5126256).
  const s = clone(sample('windows10-post.json'));
  for (const ubr of [6456, 6466, null]) {
    s.os.ubr = ubr;
    const r = rowOf(s, 'os-support');
    assert.deepEqual([r.status, r.variant], ['fail', 'enroll'], 'build 19045.' + ubr);
    assert.match(r.value, /support ended October 14, 2025$/);
  }
  s.os.esuLicenses = [{ name: 'Windows(R), Client-ESU-Year1 add-on', licensed: true }];
  assert.equal(rowOf(s, 'os-support').variant, 'esu', 'its licence is there');
  // The program itself ends: nothing left to sign up for.
  assert.equal(rowOf(sample('windows10-pre.json'), 'os-support', new Date('2027-10-20T12:00:00Z')).variant, undefined);
  // Signed up, but not used for three months: the build still tells, with its next update waiting or not.
  const off = clone(sample('windows10-post.json'));
  off.os.ubr = 7663;
  off.updates.lastInstalled = '2026-09-01T10:00:00Z';
  assert.equal(rowOf(off, 'os-support').variant, 'esu', 'nothing waiting');
  // They come every month: with none waiting, the last one says to check that it is still signed up.
  const last = () => { const r = rowOf(off, 'updates-recent'); return [r.status, r.words, r.value]; };
  assert.deepEqual(last(), ['warn', 'esu', 'Sep 1, 2026 (3 months ago); no system updates are waiting']);
  off.updates.pending = [{ title: DEC_ESU, categories: 'Security Updates', kb: 'KB5143583', driver: false }];
  assert.equal(rowOf(off, 'os-support').variant, 'esu', 'an extended update waiting');
  assert.deepEqual(last(), ['warn', undefined, 'Sep 1, 2026 (3 months ago)']);
  Object.assign(off.updates, { pending: [], rebootPending: true });
  assert.deepEqual(last(), ['pass', undefined, 'Sep 1, 2026 (3 months ago)'], 'its next one waits for the restart');
});

test('extended updates on Windows 10: signed up, while the first one waits, or is installed and waits for the restart', () => {
  const on = (pending, installed, rebootPending) => {
    const s = clone(sample('windows10-post.json'));
    s.os.ubr = 6466;
    const list = (titles) => titles.map((title) => ({ title, date: s.collectedAt, categories: 'Security Updates', kb: '', driver: false }));
    Object.assign(s.updates, { lastInstalled: '2025-11-12T10:00:00Z', pending: list(pending), recent: list(installed), rebootPending: !!rebootPending });
    return rowOf(s, 'os-support').variant;
  };
  assert.equal(on([DEC_ESU], []), 'esu');
  assert.equal(on([], [DEC_ESU], true), 'esu');
  // As Windows Update names them, also in French.
  assert.equal(on(['2026-12 Security Update (KB5143583) (19045.7943)'], []), 'esu');
  assert.equal(on(['2026-12 Mise \u00e0 jour de s\u00e9curit\u00e9 (KB5143583) (19045.7943)'], []), 'esu');
  // PCs that are not signed up get these too.
  const others = ['2026-09 Extended Security Updates (ESU) Licensing Preparation Package for Windows 10 Version 22H2 for x64-based Systems (KB5126256)',
    '2025-11 Cumulative Update for Windows 10 Version 22H2 for x64-based Systems (KB5071959)', '2025-11 Security Update (KB5071959) (19045.6466)',
    '2026-12 Cumulative Update for .NET Framework 3.5, 4.8 and 4.8.1 for Windows 10 Version 22H2 for x64', '2026-12 .NET 10.0.16 Security Update for x64 Client (KB5137383)'];
  assert.equal(on(others, []), 'enroll');
  assert.equal(on([], others, true), 'enroll');
});

test('extended updates on Windows 10: a company\'s licence is for one year, not until the program ends', () => {
  const on = (years, ubr, at, pending) => {
    const s = clone(sample('windows10-post.json'));
    Object.assign(s.os, { name: 'Windows 10 Pro', edition: 'Professional', ubr, esuLicenses: years.map((y) => ({ name: 'Windows(R), Client-ESU-Year' + y + ' add-on for Enterprise,Professional', licensed: true })) });
    s.updates.pending = (pending || []).map((title) => ({ title, driver: false }));
    return rowOf(s, 'os-support', new Date(at));
  };
  // Only the first year's: October 2026's update was its last. The sign-up for homes is not for it.
  const over = on([1], 7807, '2027-02-10T18:00:00Z');
  assert.deepEqual([over.status, over.variant], ['fail', undefined]);
  assert.match(over.value, /support ended October 14, 2025$/);
  assert.match(on([1], 7058, '2026-03-20T18:00:00Z').value, /getting extended updates until October 13, 2026$/, 'a check from that year');
  // The second year's licence, or an update that only comes with it.
  for (const r of [on([1, 2], 7807, '2026-12-23T18:00:00Z'), on([1], 7943, '2026-12-23T18:00:00Z'), on([1], 7807, '2026-12-23T18:00:00Z', [DEC_ESU])]) {
    assert.match(r.value, /getting extended updates until October 12, 2027$/);
  }
  assert.match(on([1, 2, 3], 9000, '2027-11-20T18:00:00Z').value, /getting extended updates until October 10, 2028$/);
  // A school's PC with no licence in the list: its build tells too.
  const school = (ubr) => { const s = clone(sample('windows10-post.json')); Object.assign(s.os, { name: 'Windows 10 Education', edition: 'Education', ubr, esuLicenses: [] }); return rowOf(s, 'os-support'); };
  assert.match(school(7943).value, /getting extended updates until October 12, 2027$/);
  for (const ubr of [6466, 7807]) assert.deepEqual([school(ubr).status, school(ubr).variant], ['fail', undefined], String(ubr));
});

test('support dates follow the edition: Pro Education has those of Pro, IoT Enterprise LTSC its own', () => {
  const on = (build, displayVersion, edition, name) => { const s = clone(sample('windows10-post.json')); Object.assign(s.os, { build, displayVersion, edition, name }); return rowOf(s, 'os-support'); };
  assert.match(on(26100, '24H2', 'ProfessionalEducation', 'Windows 11 Pro Education').value, /support ended October 13, 2026$/);
  assert.match(on(26100, '24H2', 'Education', 'Windows 11 Education').value, /supported until October 12, 2027$/);
  assert.equal(on(19045, '22H2', 'ProfessionalEducation', 'Windows 10 Pro Education').variant, 'esu');
  assert.equal(on(19045, '22H2', 'Education', 'Windows 10 Education').status, 'fail');
  assert.match(on(19044, '21H2', 'IoTEnterpriseS', 'Windows 10 IoT Enterprise LTSC').value, /supported until January 13, 2032$/);
  assert.match(on(26100, '24H2', 'IoTEnterpriseS', 'Windows 11 IoT Enterprise LTSC').value, /supported until October 10, 2034$/);
  const ltsc = on(19044, '21H2', 'EnterpriseS', 'Windows 10 Enterprise LTSC');
  assert.match(ltsc.value, /support ends January 12, 2027$/);
  assert.equal(ltsc.hold, 'Windows 10 stops getting security fixes on January 12, 2027');
});

test('a damaged part of macOS (JavaScript for Automation cannot start): a check, and a pass once fixed', () => {
  const pre = clone(sample('mac-2011-pre.json'));
  const post = clone(sample('mac-2011-post.json'));
  // Older scans did not look: no row at all.
  assert.ok(!view(pre).checksPre.some((c) => c.id === 'mac-parts'));
  pre.os.scripting = 'mobiledevice';
  pre.os.scriptingSaid = 'dyld: Symbol not found: __os_crash_fmt';
  pre.software.appUpdates = { tool: 'index', checked: false, reason: 'parts', detail: '', list: [] };
  const m1 = view(pre);
  const row = m1.checksPre.find((c) => c.id === 'mac-parts');
  assert.deepEqual([row.area, row.title, row.status, row.value], ['system', 'Damaged parts of macOS', 'warn', 'The part for iPhones and iPads (MobileDevice) does not match this macOS']);
  assert.equal(m1.checksPre.find((c) => c.id === 'app-updates').value, 'Not checked: a part of macOS that this check uses does not start (see Damaged parts of macOS)');
  // Some other reason it does not start: said without naming MobileDevice.
  pre.os.scripting = 'broken';
  const m3 = view(pre);
  assert.equal(m3.checksPre.find((c) => c.id === 'mac-parts').value, 'JavaScript for Automation does not start');
  // Repaired later: a pass.
  pre.os.scripting = 'mobiledevice';
  post.os.scripting = 'ok';
  const m2 = view(pre, post);
  assert.equal(m2.checksPost.find((c) => c.id === 'mac-parts').status, 'pass');
  assert.equal(m2.checksPost.find((c) => c.id === 'mac-parts').value, 'None found');
});

test('free space thresholds scale with drive size', () => {
  const base = sample('windows10-post.json');
  const status = (free, size) => {
    const s = clone(base);
    s.storage.system.freeGB = free;
    s.storage.system.sizeGB = size;
    s.storage.volumes[0].freeGB = free;
    s.storage.volumes[0].sizeGB = size;
    return view(s).checksPre.find((c) => c.id === 'disk-space').status;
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
    ['Snapdragon (TM) 835 @ 2.21 GHz', false],
    ['Snapdragon (TM) 850 @ 2.96 GHz', true],
    ['AMD Ryzen 5 1600 Six-Core Processor', false],
    ['AMD Ryzen 7 3700X 8-Core Processor', true],
    ['AMD Ryzen 5 2600X Six-Core Processor', true],
    ['AMD Ryzen 5 2400G with Radeon Vega Graphics', false],
    ['AMD Ryzen 5 PRO 2400GE w/ Radeon Vega Graphics', false],
    ['AMD Ryzen 5 2500U with Radeon Vega Mobile Gfx', false],
    ['AMD Ryzen 5 3500U with Radeon Vega Mobile Gfx', true],
    ['Intel(R) Core(TM) i7-7800X CPU @ 3.50GHz', true],
    ['Intel(R) Core(TM) i9-7980XE CPU @ 2.60GHz', true],
    ['Intel(R) Core(TM) i7-7820HQ CPU @ 2.90GHz', false],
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
  const c = view(pre).checksPre.find((x) => x.id === 'battery');
  assert.equal(c.status, 'fail');
  assert.match(c.value, /57%/);
  // The weaker of two is the one saved; Windows writes 0 when the battery does not count its charges.
  const value = (more) => {
    const s = clone(sample('windows10-post.json'));
    s.battery = Object.assign({ present: true, designCapacity: 50000, fullChargeCapacity: 35000 }, more);
    return view(s).checksPre.find((x) => x.id === 'battery').value;
  };
  assert.equal(value({ batteries: 2, cycleCount: 0 }), '70% of original capacity (the weaker of 2 batteries)');
  assert.equal(value({ batteries: 1, cycleCount: 1 }), '70% of original capacity, 1 charge cycle');
  assert.equal(value({ cycleCount: 412 }), '70% of original capacity, 412 charge cycles');
});

test('drive health: every drive in the computer counts, by its name; one on USB does not', () => {
  const row = (fn) => {
    const s = clone(sample('windows10-post.json'));
    fn(s.storage.disks, s.storage);
    const c = view(s).checksPre.find((x) => x.id === 'disk-health');
    return [c.status, c.value];
  };
  const other = (more) => Object.assign({ name: 'Example Disk 2TB', type: 'HDD', bus: 'SATA', health: 'Healthy', system: false }, more);
  assert.deepEqual(row((d) => d.push(other())), ['pass', 'Healthy']);
  assert.deepEqual(row((d) => d.push(other({ predictFailure: true }))), ['fail', 'Another drive (Example Disk 2TB) is warning that it may fail']);
  assert.deepEqual(row((d) => d.push(other({ health: 'Unhealthy' }))), ['fail', 'Another drive (Example Disk 2TB): Unhealthy']);
  assert.deepEqual(row((d) => d.push(other({ health: 'Warning' }))), ['warn', 'Another drive (Example Disk 2TB): Warning']);
  assert.deepEqual(row((d) => d.push(other({ health: 'Unhealthy', bus: 'USB' }))), ['pass', 'Healthy']);
  assert.deepEqual(row((d) => { d[0].wearPct = 95; d.push(other({ name: '', predictFailure: true })); }), ['fail', 'Worn (95% of rated life used); Another drive is warning that it may fail']);
  // A warning from a drive that is not in Windows' list.
  assert.deepEqual(row((d, st) => { st.smartPredictFailure = true; }), ['fail', 'Drive is warning that it may fail']);
});

test('backups on Windows: File History by its last copy, OneDrive only while signed in to it', () => {
  const row = (more) => {
    const s = clone(sample('windows10-post.json'));
    s.backup = Object.assign({ oneDriveSignedIn: false, oneDriveFolderBackup: false, fileHistoryConfigured: true, fileHistoryOn: true, fileHistoryLast: null }, more);
    const c = view(s).checksPre.find((x) => x.id === 'backup');
    return [c.status, c.value];
  };
  assert.deepEqual(row({ fileHistoryLast: '2026-12-09T15:00:00Z' }), ['pass', 'File History, last backup Dec 9, 2026']);
  assert.deepEqual(row({ fileHistoryLast: '2026-03-04T15:00:00Z' }), ['warn', 'File History: Windows shows no backup since Mar 4, 2026']);
  // Since the updates of July 2026 the date can stand still while files are still copied: not known, not a warning.
  assert.deepEqual(row({ fileHistoryLast: '2026-08-01T15:00:00Z' }), ['unknown', 'File History is set up; Windows shows no backup since Aug 1, 2026']);
  assert.deepEqual(row({ fileHistoryOn: false, fileHistoryLast: '2026-12-09T15:00:00Z' }), ['fail', 'File History is turned off']);
  // Set up, with no date, one that cannot be right, or from a check that did not save more.
  for (const b of [{}, { fileHistoryLast: '2027-06-01T15:00:00Z' }, { fileHistoryOn: undefined }]) assert.deepEqual(row(b), ['pass', 'File History set up (check it is running)']);
  const oneDrive = (signedIn) => row({ fileHistoryConfigured: false, oneDriveFolderBackup: true, oneDriveSignedIn: signedIn });
  assert.deepEqual(oneDrive(true), ['pass', 'OneDrive backs up Desktop/Documents']);
  assert.deepEqual(oneDrive(false), ['fail', 'No backup found']);
  // Windows did not say whether File History is set up: no backup is not "found" missing, unless there is another one.
  for (const signedIn of [true, false]) assert.deepEqual(row({ fileHistoryConfigured: undefined, oneDriveSignedIn: signedIn }), ['unknown', 'Not checked: Windows did not answer']);
  assert.equal(row({ fileHistoryConfigured: undefined, oneDriveSignedIn: true, oneDriveFolderBackup: true })[0], 'pass');
});

const winWith = (accounts) => { const s = clone(sample('windows10-post.json')); s.accounts = accounts; return s; };
const acct = (name, lastLogon, more) => Object.assign({ name, enabled: true, admin: true, lastLogon, profileLastUsed: null, builtin: false }, more || {});

test('admin accounts: an unused administrator is flagged and the one in use is kept', () => {
  const m = view(sample('windows10-pre.json'), sample('windows10-post.json'));
  const row = m.rows.find((r) => r.id === 'admins');
  assert.equal(row.post.status, 'warn');
  assert.equal(row.post.value, 'Not used in over 6 months: Mike (last used Jul 18, 2021). In use: Robin (used today)');
});

test('admin accounts: when none is in use, the most recently used one is kept', () => {
  const s = winWith([acct('Robin', '2025-03-01T10:00:00Z'), acct('Mike', '2021-07-18T19:22:00Z'), acct('Setup', null)]);
  const adm = Engine.adminReview(Engine.prepare(s), new Date(s.collectedAt));
  assert.deepEqual(adm.unused.map((r) => r.name), ['Mike', 'Setup']);
  assert.equal(adm.kept.name, 'Robin');
});

test('admin accounts: the profile date counts; missing data is not flagged', () => {
  const s = winWith([acct('Robin', '2026-12-10T15:00:00Z'), acct('Mike', '2021-07-18T19:22:00Z', { profileLastUsed: '2026-12-03T08:00:00Z' })]);
  const row = view(s).checksPre.find((c) => c.id === 'admins');
  assert.deepEqual([row.status, row.value], ['pass', 'Robin (used today), Mike (last used Dec 3, 2026)']);
  const m = view(winWith([{ name: 'Robin', enabled: true, admin: true }]));
  assert.equal(m.checksPre.find((c) => c.id === 'admins').status, 'info', 'older files without dates are listed, not judged');
  // They have no date an account was made either: one never used counts from when its password was set.
  const never = (set, more) => view(winWith([acct('Robin', '2026-12-10T15:00:00Z'), acct('Pat', null, Object.assign({ passwordLastSet: set }, more))])).checksPre.find((c) => c.id === 'admins').status;
  assert.equal(never('2026-12-08T10:00:00Z'), 'pass', 'made this week');
  assert.equal(never('2018-03-11T16:00:00Z'), 'warn');
  assert.equal(never('2026-12-08T10:00:00Z', { builtin: true }), 'warn', 'the built-in one came with Windows');
});

test('admin accounts: Mac records only go back so far; the built-in Windows Administrator is named', () => {
  const mac = clone(sample('mac-2011-post.json'));
  mac.accounts.push({ name: 'helper', admin: true, enabled: true, lastLogon: null, created: null });
  const admins = (s) => view(s).checksPre.find((c) => c.id === 'admins');
  assert.deepEqual([admins(mac).status, admins(mac).value], ['warn', 'Not used in over 6 months: helper (no sign-in since Nov 2, 2025). In use: pat (used today)']);
  mac.security.loginHistorySince = '2026-10-01T00:00:00Z';
  assert.equal(admins(mac).status, 'pass', 'history too short to tell');
  mac.security.loginHistorySince = '2025-11-02T09:14:00Z';
  mac.accounts[1].created = '2026-11-20T00:00:00Z';
  assert.match(admins(mac).value, /helper \(new account\)/);
  assert.equal(admins(mac).status, 'pass', 'created recently');

  const win = admins(winWith([acct('Robin', '2026-12-10T15:00:00Z'), acct('Administrator', null, { builtin: true })]));
  assert.equal(win.value, 'Not used in over 6 months: Administrator (built-in, never signed in). In use: Robin (used today)');
});

const flagged = (s) => Engine.appReview(Engine.prepare(s));
const byName = (list) => Object.fromEntries(list.map((x) => [x.name, x]));

test('programs: an app\'s own uninstaller is part of that app, on a Mac', () => {
  const mac = clone(sample('mac-2011-pre.json'));
  mac.software.apps.push({ name: 'Torch', version: '25.0', bundleId: 'com.torch.browser', signer: 'unsigned' },
    { name: 'Uninstall Torch', version: '1.0', bundleId: 'com.torch.uninstall', signer: 'unsigned' },
    { name: 'Paintbrush Uninstaller', version: '1.0', bundleId: 'com.example.pbu', signer: 'unsigned' });
  const m = byName(flagged(mac));
  assert.equal(m.Torch.kind, 'unknown');
  assert.ok(!m['Uninstall Torch'], 'not listed on its own');
  assert.equal(m['Paintbrush Uninstaller'].kind, 'unknown', 'no Paintbrush here, so it is an app of its own');
});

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
  assert.equal(m['Microsoft Excel'].verdict, 'keep', 'Office 2011 was paid for and still works: no free update, and never "remove"');
  for (const n of ['Kindle', 'Spotify', 'VLC', 'Safari']) assert.ok(!m[n], n + ' is normal');
  // Apple's own apps and Microsoft's unnamed components are never "unknown maker".
  const s = clone(sample('windows10-pre.json'));
  s.software.apps.push({ name: 'Microsoft Windows Application Compatibility Fix Database', version: '1', publisher: '' });
  assert.ok(!byName(flagged(s))['Microsoft Windows Application Compatibility Fix Database']);
  const mac = clone(sample('mac-2011-pre.json'));
  mac.software.apps.push({ name: 'Chess', version: '3', bundleId: 'com.apple.Chess', signer: 'unsigned' });
  assert.ok(!byName(flagged(mac)).Chess);
});

test('programs: which names are an old Office, Acrobat, Skype, WinRAR or 7-Zip', () => {
  const s = clone(sample('windows10-post.json'));
  const old = (name, version) => {
    s.software.apps = [{ name, version: version || '1.0', publisher: 'Example Maker Inc.' }];
    return view(s).checksPre.find((c) => c.id === 'old-software').value;
  };
  for (const [name, want] of [['Microsoft Office Professional Edition 2003', 'Microsoft Office 2003 or older'], ['Microsoft Office XP Professional', 'Microsoft Office 2003 or older'],
    ['Microsoft Office LTSC Professional Plus 2021 - en-us', 'Microsoft Office 2021'], ['Microsoft Office Visio Professional 2007', 'Microsoft Office 2007'],
    ['Microsoft Project Professional 2013', 'Older Microsoft Project'], ['Microsoft Word 2016 - en-us', 'Older Microsoft Word'], ['Microsoft Access 2019 - en-us', 'Older Microsoft Access'],
    ['Microsoft Publisher 2016 - en-us', 'Microsoft Publisher'], ['Adobe Reader 8.3.1', 'Adobe Reader (old)'], ['Adobe Acrobat Reader 2020', 'Adobe Reader (old)'],
    ['Adobe Acrobat 9 Pro', 'Adobe Acrobat (old)'], ['Adobe Acrobat X Pro', 'Adobe Acrobat (old)'], ['Adobe Acrobat 2017', 'Adobe Acrobat (old)'], ['Skype\u2122 7.41', 'Skype (classic)'], ['Skype(TM) 7.41', 'Skype (classic)']]) {
    assert.equal(old(name), want, name);
  }
  for (const name of ['WordPerfect Office 2021', 'WPS Office (12.2.0.20190)', 'Microsoft Office 2010 Primary Interop Assemblies', 'Microsoft Office Professional Plus 2024 - en-us', 'Microsoft 365 - en-us',
    'Microsoft Visio Viewer 2016', 'Microsoft Project Professional 2024 - en-us', 'Microsoft Project MUI (English) 2010', 'Microsoft Access database engine 2010 (English)', 'Microsoft Access Runtime 2016',
    'Microsoft Outlook 2024 - en-us', 'Adobe Acrobat (64-bit)', 'Adobe Acrobat Reader DC (64-bit)', 'Skype for Business Basic 2016 - en-us']) assert.equal(old(name), 'None found', name);
  for (const [name, below, first] of [['WinRAR (64-bit)', '7.23.0', '7.30.0'], ['7-Zip (x64)', '26.05', '26.06']]) {
    assert.match(old(name, below), /\(old version\)$/, name + ' ' + below);
    assert.equal(old(name, first), 'None found', name + ' ' + first);
  }
  // On a Mac the version tells.
  const mac = clone(sample('mac-2011-post.json'));
  for (const [name, version, want] of [['Microsoft Word', '14.7.7', 'Microsoft Office 2011 for Mac'], ['Microsoft Word', '15.41', 'Microsoft Office 2016 for Mac'], ['Microsoft Excel', '16.16.27', 'Microsoft Office 2016 for Mac'],
    ['Microsoft Word', '16.17', 'None found'], ['Adobe Reader', '11.0.23', 'Adobe Reader (old)'], ['Adobe Acrobat Pro', '11.0.23', 'Adobe Acrobat XI or older'], ['Adobe Acrobat', '20.005.30803', 'Adobe Acrobat 2020 or older'],
    ['Adobe Acrobat', '24.001.30159', 'None found'], ['Adobe Acrobat Reader', '25.001.20844', 'None found']]) {
    mac.software.apps = [{ name, version, bundleId: 'com.example.app', signer: 'Developer ID Application: Example Maker (ABCDE12345)' }];
    mac.software.plugins = [];
    assert.equal(view(mac).checksPre.find((c) => c.id === 'old-software').value, want, name + ' ' + version);
  }
});

test('backup: which programs count as one', () => {
  const s = clone(sample('windows10-post.json'));
  s.backup = { fileHistoryConfigured: false };
  const row = (name) => {
    s.software.apps = [{ name, version: '1.0', publisher: 'Example Maker Inc.' }];
    return view(s).checksPre.find((c) => c.id === 'backup').status;
  };
  for (const name of ['Duplicati', 'Cobian Reflector', 'SyncBackFree', 'Hasleo Backup Suite', 'WD Backup', 'Toolkit', 'Seagate Toolkit', 'NovaBACKUP', 'IDrive']) assert.equal(row(name), 'pass', name);
  for (const name of ['STRATO HiDrive', 'NVIDIA CUDA Toolkit']) assert.equal(row(name), 'fail', name);
  // The check cannot see every kind of backup, so it says that none was found.
  const m = Engine.reportModel([{ at: s.collectedAt, scan: s }], []);
  assert.ok(m.heldDownBy.includes('no backup was found'), m.heldDownBy.join('; '));
});

test('programs: check rows before and after', () => {
  const m = view(sample('windows10-pre.json'), sample('windows10-post.json'));
  const pre = Object.fromEntries(m.checksPre.map((c) => [c.id, c]));
  const post = Object.fromEntries(m.checksPost.map((c) => [c.id, c]));
  assert.equal(pre.pups.value, 'Driver Booster 9, Ask Toolbar, McAfee WebAdvisor, CCleaner and Wise Registry Cleaner');
  assert.equal(pre['unusual-apps'].value, 'SysHelper Service and uTorrent');
  assert.equal(post.pups.status, 'pass');
  assert.equal(post['unusual-apps'].value, 'uTorrent');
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
});

test('browsers: add-ons, notifications and search engine for each account, before and after', () => {
  const m = view(sample('windows10-pre.json'), sample('windows10-post.json'));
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
  // Only the search engines' own domains count as a usual search engine.
  const eng = (host) => { const x = clone(sample('windows10-pre.json')); x.software.browserProfiles = [{ browser: 'Google Chrome', user: 'Robin', profile: 'Default', notifications: [], search: 'X', searchHost: host }]; return Engine.searchReview(Engine.prepare(x))[0].ok; };
  assert.deepEqual(['www.google.com', 'www.google.co.uk', 'search.yahoo.com', 'duckduckgo.com', 'google.searchxyz.com', 'yahoo.evil.net', 'evil.example\\'].map(eng), [true, true, true, true, false, false, false]);
  assert.equal(eng('a.'.repeat(400) + 'google.com'), false, 'over-long host names are not trusted');
  // Older scans without browser details get no browser rows.
  const old = clone(sample('windows10-pre.json'));
  delete old.software.extensions; delete old.software.browserProfiles; delete old.network;
  const ids = view(old).checksPre.map((c) => c.id);
  for (const id of ['browser-addons', 'browser-notifications', 'browser-search', 'web-redirect']) assert.ok(!ids.includes(id), id);
});

test('what the app can fix itself: websites, extensions and protection settings, with their places', () => {
  const s = clone(sample('windows10-pre.json'));
  const ext = (name, profile, extra) => Object.assign({ browser: 'Google Chrome', user: 'Pat', profile, id: 'a'.repeat(32), name, version: '1', enabled: true, overrides: ['newtab'], icon: null }, extra);
  s.software.extensions = [ext('Page Changer', 'Default'), ext('Page Changer', 'Profile 1'), ext('Off One', 'Default', { id: 'b'.repeat(32), enabled: false }), ext('uBlock Origin', 'Default', { id: 'c'.repeat(32), overrides: [] })];
  const prof = (profile, notifications) => ({ browser: 'Google Chrome', user: 'Pat', profile, notifications, search: 'Google', searchHost: 'www.google.com' });
  s.software.browserProfiles = [prof('Default', ['news.example', 'www.facebook.com']), prof('Profile 1', ['news.example', 'win.example'])];
  s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true }];
  Object.assign(s.security.defender, { antivirusEnabled: true, realtime: true, signatureAgeDays: 0, tamperProtected: false, puaProtection: 0 });
  Object.assign(s.security.firewall, { enabled: false, profiles: { Private: false, Public: false }, products: [] });
  s.security.smartScreen = 'Off';
  const fixes = (scan) => Object.fromEntries(Engine.reportModel([{ at: scan.collectedAt, scan }], []).attention.map((a) => [a.id, a.fix]));
  let f = fixes(s);
  const at = (profile, id) => Object.assign({ browser: 'Google Chrome', user: 'Pat', profile }, id ? { id } : {});
  // The same website or extension in two profiles is one line, with both places; a familiar website is not listed.
  assert.deepEqual(f['browser-notifications'].items, [{ name: 'news.example', where: 'Chrome', places: [at('Default'), at('Profile 1')] }, { name: 'win.example', where: 'Chrome', places: [at('Profile 1')] }]);
  assert.deepEqual([f['browser-notifications'].kind, f['browser-notifications'].button], ['notifications', 'Block these websites']);
  assert.deepEqual(f['browser-addons'].items.map((x) => [x.name, x.off, x.places]), [['Page Changer', false, [at('Default', 'a'.repeat(32)), at('Profile 1', 'a'.repeat(32))]], ['Off One', true, [at('Default', 'b'.repeat(32))]]]);
  assert.deepEqual(f['defender-extras'].items.map((x) => x.id), ['tamper', 'pua']);
  assert.deepEqual([f.firewall.items.map((x) => x.id), f.smartscreen.items.map((x) => x.id), f.firewall.button], [['firewall'], ['smartscreen'], 'Turn it on']);
  // Every name and word is there.
  for (const x of Object.values(f)) if (x) { assert.ok(x.button && x.title && x.yes && x.words, x.kind); x.items.forEach((i) => assert.ok(i.name, x.kind + ' item')); }
  // What the person keeps (kept.json) is not asked for again: by the check's own time, so an older report stays as it was.
  const later = (n) => new Date(Date.parse(s.collectedAt) + n * 60000).toISOString();
  const keep = (kind, name, more) => Object.assign({ kind, name, browser: 'Google Chrome', user: 'Pat', at: later(-60) }, more);
  const report = (kept) => Engine.reportModel([{ at: s.collectedAt, scan: s }], [], { kept });
  const row = (m, id) => m.sections.flatMap((x) => x.items).find((x) => x.id === id);
  let m = report([keep('website', 'news.example'), keep('extension', 'Another name', { id: 'a'.repeat(32) })]);
  let web = m.attention.find((x) => x.id === 'browser-notifications');
  assert.deepEqual([web.detail, web.fix.button], ['1 unfamiliar website: win.example', 'Block this website'], 'only the other one is asked for');
  assert.deepEqual(web.fix.items.map((x) => [x.name, x.kept]), [['news.example', true], ['win.example', undefined]], 'it stays in the list, so that the choice can be changed');
  assert.deepEqual([row(m, 'browser-addons').status, row(m, 'browser-addons').detail], ['info', 'Off One (Chrome, turned off)']);
  const all = [keep('website', 'news.example'), keep('website', 'win.example'), keep('extension', 'x', { id: 'a'.repeat(32) }), keep('extension', 'x', { id: 'b'.repeat(32) })];
  m = report(all);
  assert.ok(!m.attention.some((x) => /^browser-(addons|notifications)$/.test(x.id)), 'nothing is left to ask for');
  // Fine, with a button to change what is kept.
  assert.deepEqual(['browser-notifications', 'browser-addons'].map((id) => [row(m, id).status, row(m, id).detail, row(m, id).fix.button, row(m, id).fix.items.map((x) => x.kept)]),
    [['pass', 'Nothing to do (left as they are, by choice: news.example and win.example)', 'Change what you keep', [true, true]], ['pass', 'Nothing to do (left as they are, by choice: Page Changer (Chrome) and Off One (Chrome, turned off))', 'Change what you keep', [true, true]]]);
  // Chosen after the check, or taken back: that report still asks. Chosen now: on Keep when its list opens.
  web = report([keep('website', 'news.example', { at: later(5) }), keep('website', 'win.example', { until: later(-5) })]).attention.find((x) => x.id === 'browser-notifications');
  assert.deepEqual([web.detail, web.fix.items.map((x) => x.kept)], ['2 unfamiliar websites: news.example and win.example', [true, undefined]]);
  // Another person's, or in another browser, is another choice.
  for (const other of [{ user: 'Robin' }, { browser: 'Microsoft Edge' }, { kind: 'extension' }]) assert.equal(report([keep('website', 'win.example', other)]).attention.find((x) => x.id === 'browser-notifications').fix.items.some((x) => x.kept), false);
  // Fine only by choice is not "fixed since the last check".
  const before = clone(s); before.collectedAt = later(-1440);
  const both = Engine.reportModel([{ at: before.collectedAt, scan: before }, { at: s.collectedAt, scan: s }], [], { kept: all }).changes;
  assert.ok(both.leftAlone.includes('Websites allowed to show notifications') && both.leftAlone.includes('Browser extensions') && !both.fixed.length, JSON.stringify(both));
  // One website: "this". Nothing the app can do about it: null.
  s.software.browserProfiles = [prof('Default', ['news.example'])];
  f = fixes(s);
  assert.equal(f['browser-notifications'].button, 'Block this website');
  assert.ok(Object.values(f).some((x) => x === null));
  // No virus protection at all, with Microsoft Defender there; an old virus list.
  s.security.antivirus = []; Object.assign(s.security.defender, { antivirusEnabled: false, realtime: false });
  assert.deepEqual(fixes(s).antivirus.items.map((x) => x.id), ['defender']);
  Object.assign(s.security.defender, { antivirusEnabled: null, realtime: null });
  s.security.antivirus = [{ name: 'Old Antivirus', enabled: false, upToDate: false }];
  assert.equal(fixes(s).antivirus, null);
  Object.assign(s.security.defender, { antivirusEnabled: true, realtime: true, signatureAgeDays: 40 });
  assert.deepEqual(fixes(s).antivirus.items.map((x) => x.id), ['signatures']);
});

test('Microsoft\'s one-time tools for moving to another Windows are never an update', () => {
  const s = clone(sample('windows10-pre.json'));
  s.software.appUpdates = { tool: 'winget', checked: true, list: [
    { name: 'Windows 10 Update Assistant', id: 'Microsoft.UpdateAssistant', version: '1.4.19041.1', available: '1.4.9200.23367' },
    { name: 'Windows 11 Installation Assistant', id: 'Microsoft.WindowsInstallationAssistant', version: '1.4.1', available: '1.4.2' },
    { name: 'Windows 10 Update Assistant', id: 'x', version: '1', available: '2' }] };
  const c = view(s).checksPre.find((x) => x.id === 'app-updates');
  assert.deepEqual([c.status, c.value], ['pass', 'All up to date']);
  s.software.appUpdates.list.push({ name: 'Example Reader', id: 'Example.Reader', version: '1.0', available: '2.0' });
  assert.equal(view(s).checksPre.find((x) => x.id === 'app-updates').value, '1 program can be updated: Example Reader');
});

test('browsers: hosts file entries that redirect, and ones that only block', () => {
  const s = clone(sample('mac-2011-post.json'));
  s.network = { proxy: { enabled: false }, hosts: { total: 3, entries: [{ ip: '0.0.0.0', host: 'ads.example' }, { ip: '127.0.0.1', host: 'tracker.example' }, { ip: '203.0.113.5', host: 'www.bank.example' }] } };
  let m = view(s);
  let c = m.checksPre.find((x) => x.id === 'web-redirect');
  assert.deepEqual([c.status, c.value], ['warn', '1 website address redirected in the hosts file: www.bank.example']);
  s.network.hosts.entries.pop();
  s.network.hosts.total = 2;
  c = view(s).checksPre.find((x) => x.id === 'web-redirect');
  assert.deepEqual([c.status, c.value], ['info', 'Yes (the hosts file blocks 2 websites)']);
  // Names for devices on the local network (a NAS, a printer) are fine.
  s.network.hosts = { total: 2, entries: [{ ip: '192.168.1.20', host: 'nas' }, { ip: '100.101.5.6', host: 'office-pc' }] };
  c = view(s).checksPre.find((x) => x.id === 'web-redirect');
  assert.deepEqual([c.status, c.value], ['pass', 'Yes (the hosts file names 2 devices on the local network)']);
});

test('network: Wi-Fi security and signal, DNS set by hand and shared folders, before and after', () => {
  const m = view(sample('windows10-pre.json'), sample('windows10-post.json'));
  const pre = Object.fromEntries(m.checksPre.map((c) => [c.id, c]));
  const post = Object.fromEntries(m.checksPost.map((c) => [c.id, c]));
  assert.deepEqual([pre['wifi-security'].area, pre['wifi-security'].status, pre['wifi-security'].value], ['network', 'pass', 'WPA2 Personal on "LeeFamily"']);
  assert.deepEqual([pre['wifi-signal'].status, pre['wifi-signal'].value], ['warn', 'Weak: can make the internet slow or drop out (38%)']);
  assert.deepEqual([pre.dns.status, pre.dns.value], ['warn', 'Set by hand to 45.77.10.20, which is not a well-known service']);
  assert.deepEqual([post.dns.status, post.dns.value], ['pass', 'Automatic']);
  assert.deepEqual([pre.shares.status, pre.shares.value], ['warn', 'Users (C:\\Users)']);
  assert.deepEqual([post.shares.status, post.shares.value], ['pass', 'None']);
  assert.equal(pre['web-redirect'].area, 'network');
  const mac = view(sample('mac-2011-pre.json')).checksPre;
  assert.equal(mac.find((c) => c.id === 'wifi-signal').value, 'Strong (84%)', 'a Mac reports dBm; it is shown as a percentage');
  assert.ok(!mac.some((c) => c.id === 'shares'), 'no shared-folder row on a Mac');
});

test('network: how Wi-Fi security, signal and DNS servers are judged', () => {
  const s = clone(sample('windows10-post.json'));
  const sec = (security, cipher) => {
    s.network.wifi = { ssid: null, security, cipher: cipher || null, signal: 70 };
    const c = view(s).checksPre.find((x) => x.id === 'wifi-security');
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
  for (const [ip, name] of [['8.8.8.8', 'Google'], ['1.1.1.1', 'Cloudflare'], ['9.9.9.9', 'Quad9'], ['208.67.222.222', 'OpenDNS'],
    ['149.112.121.20', 'CIRA Canadian Shield'], ['2620:10a:80bc::30', 'CIRA Canadian Shield'], ['103.86.96.100', 'NordVPN'], ['2a10:50c0::ad1:ff', 'AdGuard DNS'],
    ['2a0d:2a00:1::', 'CleanBrowsing'], ['2a0d:2a00:2::2', 'CleanBrowsing'], ['2606:1a40::2', 'Control D'], ['2606:1a40:1::39', 'Control D'], ['2a07:a8c0::12:3456', 'NextDNS'], ['2A07:A8C1::', 'NextDNS']]) {
    s.network.dns = { servers: [ip], manual: [ip] };
    assert.equal(view(s).checksPre.find((x) => x.id === 'dns').value, 'Set by hand to ' + name + ' (' + ip + ')', ip);
  }
  s.network.dns = { servers: ['45.77.10.20'], manual: ['45.77.10.20'] };
  assert.equal(view(s).checksPre.find((x) => x.id === 'dns').status, 'warn', 'an unknown service is questioned');
  for (const ip of ['192.168.1.1', 'fd00::1']) {
    s.network.dns = { servers: [ip], manual: [ip] };
    assert.equal(view(s).checksPre.find((x) => x.id === 'dns').status, 'pass', ip + ' is on the local network');
  }
  s.network.dns = { servers: ['1.1.1.1'], manual: ['1.1.1.1', '1.0.0.1'] };
  assert.equal(view(s).checksPre.find((x) => x.id === 'dns').value, 'Set by hand to Cloudflare (1.1.1.1) and Cloudflare (1.0.0.1)');
  // Windows gave no answer: not "Automatic" or "None". An older check that did not look at them has no such lines.
  const rows = (value) => { Object.assign(s.network, { dns: value, shares: value }); return view(s).checksPre.filter((x) => /^(dns|shares)$/.test(x.id)).map((x) => x.status + ' | ' + x.value); };
  assert.deepEqual(rows(null), Array(2).fill('unknown | Not checked: Windows did not answer'));
  assert.deepEqual(rows(undefined), []);
  // Windows hides Wi-Fi details when location is off.
  s.network.wifi = null;
  s.network.wifiBlocked = 'location';
  assert.equal(view(s).checksPre.find((x) => x.id === 'wifi-security').status, 'unknown');
  s.network.wifiBlocked = null;
  s.network.active = 'Ethernet';
  assert.equal(view(s).checksPre.find((x) => x.id === 'wifi-security').value, 'Not on Wi-Fi (connected by Ethernet)');
  // On Wi-Fi, but its details could not be read; on Wi-Fi with a VPN over it.
  const wifi = (n) => { Object.assign(s.network, n); const c = view(s).checksPre.find((x) => x.id === 'wifi-security'); return [c.status, c.value]; };
  assert.deepEqual(wifi({ active: 'Wi-Fi' }), ['unknown', 'Not checked: the details of this Wi-Fi could not be read']);
  assert.deepEqual(wifi({ active: 'Example VPN', wifiBlocked: 'location' }), ['unknown', 'Not checked: Windows only shows Wi-Fi details when location is turned on']);
});

test('program updates: listed from winget', () => {
  const m = view(sample('windows10-pre.json'), sample('windows10-post.json'));
  const pre = m.checksPre.find((c) => c.id === 'app-updates');
  const post = m.checksPost.find((c) => c.id === 'app-updates');
  // WinRAR 6.02 is an old version with security holes: under old programs, not here as well.
  assert.deepEqual([pre.area, pre.status, pre.value], ['software', 'warn', '4 programs can be updated: Adobe Acrobat Reader DC (64-bit), iTunes, Spotify and Zoom Workplace']);
  assert.equal(post.value, '3 programs can be updated: Adobe Acrobat Reader DC (64-bit), iTunes and WinRAR 7.30 (64-bit)');
  // Up to date, not checked, and older files.
  const s = clone(sample('windows10-post.json'));
  s.software.appUpdates = { tool: 'homebrew', checked: true, list: [] };
  assert.equal(view(s).checksPre.find((c) => c.id === 'app-updates').value, 'All up to date (checked with Homebrew)');
  s.software.appUpdates = { tool: 'winget', checked: false, reason: 'timeout', list: [] };
  assert.equal(view(s).checksPre.find((c) => c.id === 'app-updates').status, 'unknown');
  s.software.appUpdates = { tool: 'winget', checked: false, reason: 'skipped', list: [] };
  assert.ok(!view(s).checksPre.some((c) => c.id === 'app-updates'), 'a skipped check gets no row');
  delete s.software.appUpdates;
  assert.ok(!view(s).checksPre.some((c) => c.id === 'app-updates'), 'no row without winget or Homebrew');
});

test('a browser that winget has a newer version of is not called up to date', () => {
  const s = clone(sample('windows10-post.json'));
  s.software.appUpdates.list.push({ name: 'Google Chrome', id: 'Google.Chrome', version: '158.0.8127.109', available: '158.0.8200.5' },
    { name: 'Microsoft Edge', id: 'Microsoft.Edge', version: '158.0.3912.48', available: '158.0.3912.48' });
  const m = view(s);
  const row = m.checksPre.find((c) => c.id === 'browsers');
  assert.deepEqual([row.status, row.value], ['warn', 'Chrome 158.0.8127.109 (update available), Edge 158.0.3912.48']);
  // Without the winget list the app's own release cadence decides.
  delete s.software.appUpdates;
  assert.equal(view(s).checksPre.find((c) => c.id === 'browsers').status, 'pass');
});

test('program updates on a Mac: Homebrew\'s public app list, never winget', () => {
  const pre = clone(sample('mac-2011-pre.json'));
  const app = (name, id, version, available) => ({ name, id, version, available, kind: 'app' });
  pre.software.appUpdates = { tool: 'index', checked: true, reason: null, detail: null, list: [
    app('Google Chrome', 'google-chrome', '103.0.5060.134', '131.0.6778.86'), app('VLC', 'vlc', '3.0.18', '3.0.21'), app('Spotify', 'spotify', '1.1.10.546', '1.2.50.335')] };
  // Chrome can no longer be updated on this macOS: it is under Web browsers, not here as well.
  assert.equal(view(pre).checksPre.find((c) => c.id === 'app-updates').value, '2 programs can be updated: VLC and Spotify');
  assert.match(view(pre).checksPre.find((c) => c.id === 'browsers').value, /Chrome 103\.0\.5060\.134 \(no longer updated\)/);
  // Homebrew answered too.
  const both = clone(pre);
  both.software.appUpdates.tool = 'homebrew';
  both.software.appUpdates.list.unshift({ name: 'git', id: 'git', version: '2.40.0', available: '2.47.1', kind: 'formula' });
  // Only Homebrew's.
  const brewOnly = clone(both);
  brewOnly.software.appUpdates.list = brewOnly.software.appUpdates.list.slice(0, 1);
  for (const s of [pre, both, brewOnly]) {
    assert.ok(!/winget/i.test(JSON.stringify(view(s).checksPre)), 'a Mac report never mentions winget');
  }
  // Up to date, and offline.
  const s = clone(pre);
  s.software.appUpdates = { tool: 'index', checked: true, reason: null, detail: null, list: [] };
  assert.equal(view(s).checksPre.find((c) => c.id === 'app-updates').value, 'All up to date (checked with Homebrew\'s public app list)');
  s.software.appUpdates = { tool: 'index', checked: false, reason: 'failed', detail: null, list: [] };
  const off = view(s).checksPre.find((c) => c.id === 'app-updates');
  assert.deepEqual([off.status, off.value], ['unknown', 'Not checked: Homebrew\'s public app list could not be downloaded (no internet connection?)']);
});

test('program updates: what a partly answered check left out is shown; a Windows scan reads as before', () => {
  const row = (s) => view(s).checksPre.find((c) => c.id === 'app-updates');
  // A Mac where only Homebrew answered: not "all up to date", and it says what was not checked. With
  // nothing found, part of it unchecked is not "fine" either: not known.
  const mac = clone(sample('mac-2011-pre.json'));
  mac.software.appUpdates = { tool: 'homebrew', checked: true, reason: null,
    detail: 'Homebrew\'s public app list could not be downloaded, so only Homebrew\'s programs were checked', list: [] };
  assert.deepEqual([row(mac).status, row(mac).value], ['unknown',
    'No updates found (checked with Homebrew). Homebrew\'s public app list could not be downloaded, so only Homebrew\'s programs were checked.']);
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
  assert.equal(row(win).value, '4 programs can be updated: Adobe Acrobat Reader DC (64-bit), iTunes, Spotify and Zoom Workplace');
  const upToDate = clone(win);
  upToDate.software.appUpdates = { tool: 'winget', checked: true, reason: null, detail: null, list: [] };
  assert.equal(row(upToDate).value, 'All up to date');
  delete upToDate.software.appUpdates.detail;
  assert.equal(row(upToDate).value, 'All up to date');
});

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

test('Windows 11 readiness: on a long-term Windows 10 (LTSC) it is only a note while that gets fixes, and never "free"', () => {
  const on = (edition, more) => rowOf(win10With((s) => { Object.assign(s.os, { name: 'Windows 10 Enterprise LTSC', edition, build: 19044, displayVersion: '21H2' }); Object.assign(s.device, more); }), 'os-latest');
  const iot = on('IoTEnterpriseS');
  assert.deepEqual([iot.status, iot.value], ['info', 'Windows 11 upgrade available'], 'supported until 2032');
  const legacy = on('IoTEnterpriseS', { firmwareMode: 'Legacy BIOS' });
  assert.deepEqual([legacy.status, legacy.variant], ['info', 'fixable']);
  const ends = on('EnterpriseS');
  assert.deepEqual([ends.status, ends.value], ['warn', 'Windows 11 upgrade available'], 'support ends in January 2027');
});

test('Windows 11 readiness: a 64 GB drive is big enough, and Windows\' own "ready" goes before the processor and size rules', () => {
  const on = (gb, cpu, upgEx) => rowOf(win10With((s) => {
    s.storage.system.diskSizeGB = gb;
    if (cpu) s.device.cpu = cpu;
    if (upgEx) s.win11.indicators = [{ key: 'GE25H2', upgEx, redReason: 'None' }];
  }), 'os-latest').value;
  // Drives sold as 64 GB, in units of 1024.
  for (const gb of [58.2, 59.6]) assert.equal(on(gb), 'Windows 11 upgrade available (free)', String(gb));
  assert.equal(on(29.1), 'Windows 11 not supported: drive smaller than 64 GB');
  assert.equal(on(54, null, 'Green'), 'Windows 11 upgrade available (free)');
  // A few 7th generation laptops are supported: only Windows' own check knows which.
  const hq = 'Intel(R) Core(TM) i7-7820HQ CPU @ 2.90GHz';
  assert.match(on(238, hq), /^Windows 11 not supported: processor \(/);
  assert.equal(on(238, hq, 'Green'), 'Windows 11 upgrade available (free)');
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

test('update checks: a Defender virus list is not a waiting update; a driver does not make an old Windows "not updated"', () => {
  const list = { title: 'Security Intelligence Update for Microsoft Defender Antivirus - KB2267602 (Version 1.441.210.0)', categories: 'Definition Updates, Microsoft Defender Antivirus', kb: '', driver: false };
  const s = clone(sample('windows10-post.json'));
  // In another language only its number tells.
  s.updates.pending = [list, { title: 'KB2267602 (Version 1.441.210.0)', categories: 'Mises a jour de definitions', kb: '', driver: false }];
  assert.deepEqual([rowOf(s, 'updates-pending').status, rowOf(s, 'updates-pending').value], ['pass', 'None']);
  // Windows 10 that gets no more updates: a driver or the monthly removal tool changes nothing about that.
  const old = clone(sample('windows10-pre.json'));
  assert.equal(rowOf(old, 'updates-recent').status, 'fail', 'one of its last updates is still waiting');
  old.updates.pending = [list, { title: 'Intel - System - 10.1.1.42', categories: 'Drivers', kb: '', driver: true },
    { title: 'Windows Malicious Software Removal Tool x64 - v5.137', categories: 'Update Rollups', kb: 'KB890830', driver: false }];
  assert.equal(rowOf(old, 'updates-pending').value, '2 updates waiting');
  assert.equal(rowOf(old, 'updates-recent').status, 'info');
  assert.match(rowOf(old, 'updates-recent').value, /^Oct [89], 2024 \(2 years ago\); this system no longer gets updates$/);
});

test('update checks: a waiting update of another program (.NET, Office, Apple\'s tools) does not make an old system "not updated"', () => {
  const recent = (file, title) => { const s = clone(sample(file)); s.updates.scanned = true; s.updates.pending = [{ title, kb: '', driver: false }]; return rowOf(s, 'updates-recent'); };
  for (const title of ['2026-12 .NET 10.0.16 Security Update for x64 Client (KB5137383)', '2026-12 .NET Framework Security Update (KB5140000)',
    'Security Update for Microsoft Office 2016 (KB5002800) 64-Bit Edition', 'Security Update for Microsoft Visual C++ 2010 Service Pack 1 Redistributable Package (KB2565063)',
    '2026-09 Extended Security Updates (ESU) Licensing Preparation Package for Windows 10 Version 22H2 for x64-based Systems (KB5126256)',
    // In another language only its number tells.
    'Package de preparation des licences ESU pour Windows 10 (KB5072653)', 'Package de preparation des licences ESU pour Windows 10 (KB5126256)']) {
    const r = recent('windows10-pre.json', title);
    assert.deepEqual([r.status, /; this system no longer gets updates$/.test(r.value)], ['info', true], title);
  }
  assert.equal(recent('windows10-pre.json', '2025-10 Cumulative Update for Windows 10 Version 22H2 for x64-based Systems (KB5066791)').status, 'fail');
  assert.equal(recent('mac-2011-pre.json', 'Command Line Tools for Xcode').status, 'info');
  assert.equal(recent('mac-2011-pre.json', 'Security Update 2019-006').status, 'fail');
  // A supported Windows last updated long ago: a driver waits, but nothing for Windows itself.
  const s = clone(sample('windows10-post.json'));
  Object.assign(s.os, { name: 'Windows 11 Home', build: 26200, displayVersion: '25H2' });
  Object.assign(s.updates, { lastInstalled: '2026-08-01T10:00:00Z', pending: [{ title: 'Intel - System - 10.1.1.42', categories: 'Drivers', kb: '', driver: true }] });
  assert.equal(rowOf(s, 'updates-pending').value, '1 update waiting');
  assert.match(rowOf(s, 'updates-recent').value, /; no system updates are waiting$/);
});

test('update checks: a Windows that only tells about updates is not "On"', () => {
  const auto = (more) => { const s = clone(sample('windows10-post.json')); Object.assign(s.updates, more); const r = rowOf(s, 'updates-auto'); return [r.status, r.value, r.variant]; };
  const tells = ['warn', 'Windows only tells you about updates; it does not install them', 'notify'];
  for (const more of [{ notificationLevel: 2 }, { notificationLevel: 3 }, { policyAUOptions: 2 }, { policyAUOptions: 3 }]) assert.deepEqual(auto(more), tells, JSON.stringify(more));
  assert.deepEqual(auto({ policyAUOptions: 1 }), ['fail', 'Turned off', undefined]);
  assert.deepEqual(auto({ policyAUOptions: 4 }), ['pass', 'On', undefined]);
  assert.equal(auto({ notificationLevel: 2, pausedUntil: '2027-01-04T00:00:00Z' })[2], 'paused');
});

test('newest macOS for this Mac: a patched Mac running a newer one, and an upgrade that is itself out of support', () => {
  const s = clone(sample('mac-2011-post.json'));
  Object.assign(s.os, { version: '15.7.2', build: '24G325' });
  assert.match(rowOf(s, 'os-latest').value, /^Yes: it runs macOS .*15\.7\.2.*, newer than Apple supports on this Mac$/);
  assert.equal(rowOf(sample('mac-2011-post.json'), 'os-latest').value, 'Yes: macOS High Sierra is the newest for this Mac');
  assert.equal(rowOf(sample('mac-2011-pre.json'), 'os-latest').value, 'Can upgrade to macOS High Sierra (it no longer gets security fixes either)');
  // A Mac Pro from 2010 runs Mojave with another graphics card; on High Sierra it is not told to install it.
  const pro = (version) => { const x = clone(sample('mac-2011-post.json')); x.device.modelId = 'MacPro5,1'; x.os.version = version; return rowOf(x, 'os-latest').value; };
  assert.equal(pro('10.14.6'), 'Yes: macOS Mojave is the newest for this Mac');
  assert.equal(pro('10.13.6'), 'Yes: macOS High Sierra is the newest for this Mac');
  assert.match(pro('10.15.7'), /newer than Apple supports on this Mac$/);
});

test('macOS support: Sonoma got a security fix in December 2026; an end date with only a month is "in" it', () => {
  const mac = (version, modelId, ref) => { const s = clone(sample('mac-2011-post.json')); s.os.version = version; s.device.modelId = modelId; return rowOf(s, 'os-support', new Date(ref)); };
  const r = mac('14.8.10', 'MacBookAir8,1', '2026-12-22T12:00:00Z');
  assert.deepEqual([r.status, r.value], ['warn', 'macOS 14.8.10 Sonoma: support ends December 2026']);
  // It cannot run a newer one, so it is not told to move to one; a 2020 MacBook Air can.
  assert.equal(r.variant, 'last');
  assert.equal(mac('14.8.10', 'MacBookAir10,1', '2026-12-22T12:00:00Z').variant, undefined);
  assert.equal(mac('15.8.5', 'MacBookPro15,1', '2027-04-10T12:00:00Z').hold, 'macOS Sequoia stops getting security fixes in September 2027 (expected)');
  // Its last Safari is from August 2026: Safari 27 and later are for Sequoia and newer.
  const safari = (version, os, ref) => { const s = clone(sample('mac-2011-post.json')); s.os.version = os; s.software.browsers = [{ name: 'Safari', version }]; const c = rowOf(s, 'browsers', new Date(ref)); return [c.status, c.value]; };
  assert.deepEqual(safari('26.6.1', '14.8.10', '2026-08-25T12:00:00Z'), ['pass', 'Safari 26.6.1']);
  assert.deepEqual(safari('26.6.1', '14.8.10', '2026-12-22T12:00:00Z'), ['fail', 'Safari 26.6.1 (no longer updated)']);
  assert.deepEqual(safari('27.3.1', '15.8.5', '2026-12-22T12:00:00Z'), ['pass', 'Safari 27.3.1']);
});

test('Windows Home with encryption off: "not available" only when nothing was read about the drive', () => {
  const s = clone(sample('windows10-post.json'));
  s.security.encryption = { enabled: false, status: 'FullyDecrypted', protection: 'Off' };
  const r = rowOf(s, 'encryption');
  assert.deepEqual([r.value, r.variant], ['Off', 'home']);
  s.security.encryption = { enabled: false };
  assert.equal(rowOf(s, 'encryption').value, 'Off (not available on this Windows Home PC)');
  // Encrypted when Windows was set up, but never turned on: nothing to resume.
  s.security.encryption = { enabled: false, status: 'FullyEncrypted', protection: 'Off', protectors: [] };
  const waiting = rowOf(s, 'encryption');
  assert.deepEqual([waiting.value, waiting.variant], ['Not turned on yet (encrypted, but not protecting)', 'home']);
  s.security.encryption.protectors = ['Tpm', 'RecoveryPassword'];
  assert.equal(rowOf(s, 'encryption').variant, 'suspended');
});


function esuPc() {
  const s = sample('windows10-post.json');
  s.security.antivirus = [{ name: 'Norton', enabled: true, upToDate: false }];
  return s;
}

test('score: an extended-updates PC with stale antivirus is a D, and says why', () => {
  const m = view(esuPc());
  assert.equal(m.scorePre.grade, 'D');
  assert.equal(m.scorePre.pct, 59);
  assert.deepEqual(m.scorePre.holds, ['virus protection is out of date', 'Windows 10 only gets extended security fixes, until October 12, 2027']);
});

test('dates are on the computer\'s own clock: an evening check is not dated the next day', () => {
  const old = process.env.TZ;
  process.env.TZ = 'America/New_York';
  try {
    // Scans save times in UTC: 01:30 UTC on Dec 14 is 8:30 PM on Dec 13 in New York.
    assert.equal(Engine.fmtDay('2026-12-14T01:30:00Z'), 'Dec 13, 2026');
    // A date alone is that day wherever it is read.
    assert.equal(Engine.fmtDay('2026-08-12'), 'Aug 12, 2026');
    const s = winWith([acct('Robin', '2026-12-13T15:00:00Z'), acct('Mike', '2026-12-12T03:00:00Z')]);
    // 03:00 UTC on Dec 12 is 10 PM on Dec 11 in New York.
    s.collectedAt = '2026-12-14T01:30:00Z';
    assert.match(view(s).checksPre.find((c) => c.id === 'admins').value, /^Robin \(used today\), Mike \(last used Dec 11, 2026\)$/);
  } finally {
    if (old === undefined) delete process.env.TZ; else process.env.TZ = old;
  }
});

test('how long ago is said in months and years only: a report is read later too, when "yesterday" is wrong', () => {
  const before = (s, days) => new Date(Date.parse(s.collectedAt) - days * 86400000).toISOString();
  const win = (days) => { const s = clone(sample('windows10-post.json')); s.updates.lastInstalled = before(s, days); return rowOf(s, 'updates-recent').value; };
  for (const days of [0, 1, 20, 45]) assert.match(win(days), /^[A-Z][a-z]{2} \d{1,2}, 2026$/, String(days));
  assert.match(win(46), /^[A-Z][a-z]{2} \d{1,2}, 2026 \(2 months ago\)$/);
  const mac = (days) => { const s = clone(sample('mac-2011-post.json')); s.backup.timeMachine = { autoBackup: '1', destinations: 1, latest: before(s, days) }; return rowOf(s, 'backup').value; };
  assert.match(mac(20), /^Time Machine last backed up [A-Z][a-z]{2} \d{1,2}, 2026$/);
  assert.match(mac(800), /^Time Machine last backed up [A-Z][a-z]{2} \d{1,2}, 2024 \(2 years ago\)$/);
});

test('the report model names the computer', () => {
  assert.equal(view(sample('mac-2011-post.json')).device.name, 'MacBook Pro (13-inch, Early 2011)');
  assert.equal(view(sample('windows10-post.json')).device.name, 'Dell Inspiron 5559');
  assert.equal(view(sample('windows10-post.json')).device.os, 'Windows 10 Home 22H2');
  // A PC put together from parts: the maker's placeholder is not a name.
  const named = (manufacturer, model) => { const s = clone(sample('windows10-post.json')); Object.assign(s.device, { manufacturer, model }); return view(s).device.name; };
  for (const model of ['System Product Name', 'To be filled by O.E.M.', 'Default string', 'O.E.M.']) assert.equal(named('ASUSTeK COMPUTER INC.', model), named('ASUSTeK COMPUTER INC.', ''), model);
  assert.equal(named('', 'System Product Name'), 'PC');
  for (const none of ['None', 'N/A']) assert.deepEqual([named(none, none), named(none, 'Example 100')], ['PC', 'Example 100'], none);
  assert.equal(named('Nonesuch Computers', 'Example 100'), 'Nonesuch Computers Example 100');
});

// ------------------------------------------------------- ignored programs

const upd = (programs) => ({ runs: [{ startedAt: '2026-12-13T19:00:00Z', finishedAt: '2026-12-13T19:30:00Z', steps: [], programs }] });
const act = (name, action, result, message, code) => ({ name, id: '', action, version: '1', available: '2', result, code: code == null ? null : code, message });

test('ignored programs need no attention and are listed as left alone; skipped ones are not', () => {
  const s = sample('windows10-pre.json');
  const flaggedNames = Engine.appReview(Engine.prepare(s)).map((x) => x.name);
  const apps = s.software.appUpdates.list.map((x) => x.name);
  const at = '2026-12-16T10:00:00Z';
  const updates = upd(flaggedNames.concat(apps).map((n) => act(n, 'ignore', 'done', 'Ignored: not suggested again')));
  const m = Engine.reportModel([{ at, scan: s }], updates);
  const attention = ids(m.attention);
  for (const id of ['app-updates', 'pups', 'unusual-apps', 'old-software']) assert.ok(!attention.includes(id), id);
  assert.match(m.sections.flatMap((x) => x.items).find((x) => x.id === 'pups').detail, /left as they are, by choice/);
  assert.ok(m.programs.leftAlone.length > 0);
  assert.deepEqual(m.programs.flagged, []);

  const k = Engine.reportModel([{ at, scan: s }], upd([act(apps[0], 'update', 'skipped', 'Skipped'), act(flaggedNames[0], 'remove', 'skipped', 'Skipped')]));
  assert.deepEqual(k.programs.leftAlone, []);
  assert.ok(ids(k.attention).includes('app-updates'));
});

test('no internet: a failed update scan is said in plain words', () => {
  const s = sample('windows10-pre.json');
  s.updates.scanned = false;
  s.updates.scanError = 'Windows Update could not be reached; is the internet connected?';
  const row = view(s).checksPre.find((x) => x.id === 'updates-pending');
  assert.equal(row.value, 'Not checked: the PC was not connected to the internet');
});

test('Defender that is on is never reported as off; an old virus list says to update it', () => {
  const run = (antivirus, defender) => {
    const s = sample('windows10-post.json');
    s.security.antivirus = antivirus;
    s.security.defender = defender;
    return view(s).checksPre.find((x) => x.id === 'antivirus');
  };
  const on = { antivirusEnabled: true, realtime: true, signatureAgeDays: 124 };
  // Offline: Security Center says on but out of date.
  for (const list of [[{ name: 'Windows Defender', enabled: true, upToDate: false }], [{ name: 'Windows Defender', enabled: false, upToDate: false }], []]) {
    const r = run(list, on);
    assert.deepEqual([r.status, r.value], ['warn', 'Microsoft Defender is on, but its virus list is 124 days old']);
  }
  const fine = run([{ name: 'Windows Defender', enabled: false, upToDate: false }], { antivirusEnabled: true, realtime: true, signatureAgeDays: 1 });
  assert.equal(fine.status, 'pass');
  // 65535 days: a list that was never updated.
  assert.equal(run([], Object.assign({}, on, { signatureAgeDays: 65535 })).value, 'Microsoft Defender is on, but its virus list is out of date');
  const off = run([{ name: 'Windows Defender', enabled: false, upToDate: false }], { antivirusEnabled: true, realtime: false });
  assert.equal(off.status, 'fail');
});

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
  // What to do, in the QAC apps.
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

// The Windows engine (QacEngine.ps1) joins each list of the knowledge base's patterns into one
// (QacAnyRx) to find the few programs worth testing one by one. That gives the same answer only while
// no pattern refers back to a group of its own (\\1, \\k<name>): joined, the group numbers change.
test('knowledge base: no pattern uses a back-reference (the Windows engine joins them into one)', () => {
  const kb = require('fs').readFileSync(require('path').join(__dirname, '..', 'apps', 'shared', 'kb.json'), 'utf8');
  assert.ok(!/\\\\[1-9]|\\\\k</.test(kb), 'a pattern with a back-reference: QacAnyRx would join it wrongly');
});
