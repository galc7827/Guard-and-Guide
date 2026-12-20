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
  const c = view(pre).checksPre.find((x) => x.id === 'battery');
  assert.equal(c.status, 'fail');
  assert.match(c.value, /57%/);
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
  for (const [ip, name] of [['8.8.8.8', 'Google'], ['1.1.1.1', 'Cloudflare'], ['9.9.9.9', 'Quad9'], ['208.67.222.222', 'OpenDNS']]) {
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
  // Windows hides Wi-Fi details when location is off.
  s.network.wifi = null;
  s.network.wifiBlocked = 'location';
  assert.equal(view(s).checksPre.find((x) => x.id === 'wifi-security').status, 'unknown');
  s.network.wifiBlocked = null;
  s.network.active = 'Ethernet';
  assert.equal(view(s).checksPre.find((x) => x.id === 'wifi-security').value, 'Not on Wi-Fi (connected by Ethernet)');
});

test('program updates: listed from winget', () => {
  const m = view(sample('windows10-pre.json'), sample('windows10-post.json'));
  const pre = m.checksPre.find((c) => c.id === 'app-updates');
  const post = m.checksPost.find((c) => c.id === 'app-updates');
  // WinRAR 6.02 is an old version with security holes: under Outdated, unsafe software, not here as well.
  assert.deepEqual([pre.area, pre.status, pre.value], ['software', 'warn', '4 programs can be updated: Adobe Acrobat Reader DC (64-bit), iTunes, Spotify and Zoom Workplace']);
  assert.equal(post.value, '3 programs can be updated: Adobe Acrobat Reader DC (64-bit), iTunes and WinRAR 7.13 (64-bit)');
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

test('the report model names the computer', () => {
  assert.equal(view(sample('mac-2011-post.json')).device.name, 'MacBook Pro (13-inch, Early 2011)');
  assert.equal(view(sample('windows10-post.json')).device.name, 'Dell Inspiron 5559');
  assert.equal(view(sample('windows10-post.json')).device.os, 'Windows 10 Home 22H2');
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
