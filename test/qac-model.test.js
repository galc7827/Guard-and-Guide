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
const { spawnSync, spawn } = require('child_process');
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
// ---- programs the KB knows, put on a scan one at a time (the KB-wide test) or a few at a time (scenarios)
const KB = require('../apps/core/app/kb.js');
const alnumOf = (t) => String(t).toLowerCase().replace(/[^a-z0-9]+/g, '');
// Each KB pattern's sample installed name, where the KB name itself does not fit its pattern.
const KB_SAMPLE = {
  pups: {},
  remoteTools: { VNC: 'RealVNC Server' },
  appFlags: {
    'Cleaner or speed-up program': 'CCleaner', 'Driver updater': 'Driver Reviver', 'Toolbar or search changer': 'Yahoo Toolbar',
    'Shopping add-on': 'Coupon Assistant', 'Crypto miner': 'NiceHash Miner', 'Free VPN': 'Betternet', 'File-sharing (torrent) program': 'uTorrent',
    'Mac cleaner': 'CleanMyMac X', 'Extra that came with the computer': 'WildTangent Games'
  }
};
// Each outdated program as installed: [name, version] (older than its minVersion where it has one).
const OLD_SAMPLE = {
  'Adobe Flash Player': ['Adobe Flash Player 32 NPAPI', '32.0.0.465'], 'QuickTime for Windows': ['QuickTime 7', '7.79.80.95'],
  'Microsoft Silverlight': ['Microsoft Silverlight', '5.1.50918.0'], 'Adobe Shockwave Player': ['Adobe Shockwave Player 12.3', '12.3.5.205'],
  'Old Java runtime': ['Java 7 Update 80', '7.0.800'], 'Python 2': ['Python 2.7.18', '2.7.18150'], 'Skype (classic)': ['Skype version 8.29', '8.29'],
  'Teams Machine-Wide Installer': ['Teams Machine-Wide Installer', '1.7.0.1864'], 'Microsoft Teams classic': ['Microsoft Teams', '1.6.00.4472'],
  'Microsoft Office 2003 or older': ['Microsoft Office Professional Edition 2003', '11.0.8173.0'], 'Older Microsoft Visio': ['Microsoft Visio Professional 2016 - en-us', '16.0.4266.1001'],
  'Older Microsoft Project': ['Microsoft Project Standard 2019 - en-us', '16.0.10417.20030'], 'Older Microsoft Word': ['Microsoft Word 2016 - en-us', '16.0.4266.1001'], 'Older Microsoft Excel': ['Microsoft Excel 2010', '14.0.7015.1000'],
  'Older Microsoft PowerPoint': ['Microsoft PowerPoint 2013', '15.0.4569.1506'], 'Older Microsoft Outlook': ['Microsoft Outlook 2016 - en-us', '16.0.4266.1001'], 'Older Microsoft Access': ['Microsoft Access 2010', '14.0.7015.1000'],
  'Microsoft Publisher': ['Microsoft Publisher 2016 - en-us', '16.0.4266.1001'],
  'Microsoft Office 2007': ['Microsoft Office Home and Student 2007', '12.0.6612.1000'], 'Microsoft Office 2010': ['Microsoft Office Home and Business 2010', '14.0.7015.1000'],
  'Microsoft Office 2013': ['Microsoft Office Professional Plus 2013', '15.0.4569.1506'], 'Microsoft Office 2016': ['Microsoft Office Home and Student 2016 - en-us', '16.0.4266.1001'],
  'Microsoft Office 2019': ['Microsoft Office Home and Student 2019 - en-us', '16.0.10417.20030'], 'Microsoft Office 2021': ['Microsoft Office Home and Business 2021 - en-us', '16.0.14332.20145'],
  'Microsoft Office 2011 for Mac': ['Microsoft Word', '14.7.7'], 'Microsoft Office 2016 for Mac': ['Microsoft Word', '16.16.27'],
  'Adobe Acrobat XI or older': ['Adobe Acrobat Pro', '11.0.23'], 'Adobe Acrobat 2020 or older': ['Adobe Acrobat', '20.005.30803'], 'Adobe Reader (old)': ['Adobe Reader XI (11.0.23)', '11.0.23'], 'Adobe Acrobat (old)': ['Adobe Acrobat XI Pro', '11.0.23'],
  'WinRAR (old version)': ['WinRAR 6.02 (64-bit)', '6.02.0'], '7-Zip (old version)': ['7-Zip 19.00 (x64)', '19.00']
};
// Every program the KB names: { list, label, re, name, version, verdict, def, platform }.
function kbPrograms() {
  const out = [];
  KB.pups.forEach((d) => out.push({ list: 'pups', label: d[0], re: d[1], name: KB_SAMPLE.pups[d[0]] || d[0], version: '5.2.1' }));
  KB.remoteTools.forEach((d) => out.push({ list: 'remoteTools', label: d[0], re: d[1], name: KB_SAMPLE.remoteTools[d[0]] || d[0], version: '15.2.4' }));
  KB.appFlags.forEach((d) => out.push({ list: 'appFlags', label: d[0], re: d[1], verdict: d[2], name: KB_SAMPLE.appFlags[d[0]] || d[0], version: '3.1.0' }));
  KB.oldSoftware.forEach((d) => {
    const o = OLD_SAMPLE[d.name] || [d.name, '1.0'];
    out.push({ list: 'oldSoftware', label: d.name, re: d.re, def: d, name: o[0], version: o[1], platform: d.platform });
  });
  return out;
}
// A scan with no programs or browsers of its own: the Windows 10 sample, or the Mac sample (a 2011
// MacBook Pro on its newest macOS, 10.13).
function bareScan(mac, fn) {
  return mutate(sample(mac ? 'mac-2011-post.json' : 'windows10-post.json'), (s) => {
    Object.assign(s.software, { apps: [], browsers: [], startup: [], launchItems: [], plugins: [], extensions: [], browserProfiles: [] });
    s.software.appUpdates = { tool: mac ? 'homebrew' : 'winget', checked: true, list: [] };
    if (fn) fn(s);
  });
}
const newerThan = (v) => (parseInt(String(v), 10) + 1) + '.0.1';
// The program installed (with a known maker) and, unless listed is false, listed by winget (Windows)
// or Homebrew (Mac) with a newer version, under its installed name.
function addProgram(s, mac, name, version, listed) {
  s.software.apps.push(mac ? { name, version, bundleId: 'com.example.' + alnumOf(name), signer: 'Developer ID Application: Example Maker (ABCDE12345)', location: null, icon: null }
    : { name, version, publisher: 'Example Maker Inc.', icon: null });
  if (listed === false) return;
  const x = { name, id: mac ? alnumOf(name) : 'Example.' + alnumOf(name), version, available: newerThan(version) };
  if (mac) x.kind = 'cask';
  s.software.appUpdates.list.push(x);
}
// [name, maker, winget id, Homebrew token]
const BROWSERS = [['Google Chrome', 'Google LLC', 'Google.Chrome', 'google-chrome'], ['Microsoft Edge', 'Microsoft Corporation', 'Microsoft.Edge', 'microsoft-edge'],
  ['Mozilla Firefox', 'Mozilla', 'Mozilla.Firefox', 'firefox'], ['Brave', 'Brave Software Inc', 'Brave.Brave', 'brave-browser']];
const browserShortName = (n) => n.replace(/^(Google|Microsoft|Mozilla) /, '');
function addBrowser(s, mac, b, version) {
  s.software.browsers.push({ name: b[0], version, channel: null, icon: null });
  s.software.apps.push(mac ? { name: b[0], version, bundleId: 'com.example.' + alnumOf(b[0]), signer: 'Developer ID Application: ' + b[1], location: null, icon: null }
    : { name: b[0], version, publisher: b[1], icon: null });
  const x = { name: b[0], id: mac ? b[3] : b[2], version, available: newerThan(version) };
  if (mac) x.kind = 'cask';
  s.software.appUpdates.list.push(x);
}
// A Mac on a current macOS (where the browsers are still updated); Windows 7 (where they are not).
function MAC_NEW(s) { s.os.version = '26.1'; s.os.build = '25B78'; s.device.modelId = 'MacBookPro16,1'; }
function WIN7(s) { Object.assign(s.os, { name: 'Windows 7 Professional', version: '6.1.7601', build: 7601, displayVersion: null, ubr: 0 }); }
// The KB's programs and the report's problems, a few at a time (also run on the PowerShell port).
function kbScenarios() {
  const w = (fn) => bareScan(false, fn);
  const m = (fn) => bareScan(true, fn);
  const one = (scan) => [check(scan.collectedAt, scan)];
  const ignore = (names) => [{ startedAt: '2026-12-09T10:00:00Z', finishedAt: '2026-12-09T10:01:00Z', steps: [],
    programs: names.map((n) => ({ name: n, id: '', action: 'ignore', version: '', available: '', result: 'done', code: 0, message: '' })) }];
  const wPost = sample('windows10-post.json');
  const mPost = sample('mac-2011-post.json');
  const DAY = 86400000;
  // Things the app can fix itself, in two profiles and for two people; Microsoft's one-time upgrade tools.
  const fixable = mutate(wPost, (s) => {
    const ext = (name, user, profile, id, more) => Object.assign({ browser: 'Google Chrome', user, profile, id: id.repeat(32), name, version: '1', enabled: true, overrides: ['newtab'], icon: null }, more);
    s.software.extensions = [ext('Page Changer', 'Pat', 'Default', 'a'), ext('Page Changer', 'Pat', 'Profile 1', 'a'), ext('Page Changer', 'Robin', 'Default', 'a'), ext('Off One', 'Pat', 'Default', 'b', { enabled: false })];
    const prof = (user, profile, notifications) => ({ browser: 'Google Chrome', user, profile, notifications, search: 'Google', searchHost: 'www.google.com' });
    s.software.browserProfiles = [prof('Pat', 'Default', ['news.example', 'www.facebook.com']), prof('Pat', 'Profile 1', ['news.example', 'win.example']), prof('Robin', 'Default', ['news.example'])];
    s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true }];
    Object.assign(s.security.defender, { antivirusEnabled: true, realtime: true, signatureAgeDays: 0, tamperProtected: false, puaProtection: 2 });
    Object.assign(s.security.firewall, { enabled: false, profiles: { Domain: false, Private: false, Public: true }, products: [] });
    s.security.smartScreen = 'Off';
    s.software.appUpdates = { tool: 'winget', checked: true, list: [{ name: 'Windows 10 Update Assistant', id: 'Microsoft.UpdateAssistant', version: '1.4.1', available: '1.4.2' }, { name: 'Setup tool', id: 'Microsoft.WindowsInstallationAssistant', version: '1', available: '2' }] };
  });
  // The same, checked ten days before too, and what the person chose to keep on the days between (kept.json).
  const day = (n) => new Date(Date.parse(fixable.collectedAt) - n * DAY).toISOString();
  const twice = [check(day(10), mutate(fixable, (s) => { s.collectedAt = day(10); })), check(fixable.collectedAt, fixable)];
  const site = (name, user, at, until) => Object.assign({ kind: 'website', name, browser: 'Google Chrome', user, at: day(at) }, until == null ? {} : { until: day(until) });
  const addon = (id, name, user, at) => ({ kind: 'extension', name, id: id.repeat(32), browser: 'Google Chrome', user, at: day(at) });
  return [
    ['windows: some websites and extensions are kept, by choice', twice, [], { kept: [site('news.example', 'Pat', 5), site('win.example', 'PAT', 5, 3), addon('a', 'Page Changer', 'Pat', 5), site('news.example', 'Robin', 12, 11)] }],
    ['windows: every website and extension is kept, by choice', twice, [], { kept: [site('news.example', 'Pat', 5), site('win.example', 'Pat', 5), site('news.example', 'Robin', 5), addon('a', 'x', 'Pat', 5), addon('a', 'x', 'Robin', 5), addon('b', 'x', 'Pat', 5)] }],
    ['windows: what is kept only after the check, and things that are no choice', twice, [], { kept: [site('news.example', 'Pat', -1), addon('b', 'Off One', 'Pat', -1), null, 'x', {}, { kind: 'website', name: 'win.example' }, { kind: 'website', name: 'win.example', at: 'x' }, { kind: 'extension', name: 'Page Changer', browser: 'Google Chrome', user: 'Pat', at: day(5) }] }],
    ['kb: windows programs each named once (cleaner, remote tool, torrent, unknown maker, Python 2 and 3, old WinRAR, Office 2016, Teams)', one(w((s) => {
      addProgram(s, false, 'CCleaner', '6.29.11342'); addProgram(s, false, 'AnyDesk', '8.0.9'); addProgram(s, false, 'uTorrent', '3.6.0');
      addProgram(s, false, 'Mystery Tool', '2.1'); s.software.apps[s.software.apps.length - 1].publisher = '';
      addProgram(s, false, 'Python 2.7.18', '2.7.18150'); addProgram(s, false, 'Python 3.12.5 (64-bit)', '3.12.5150');
      addProgram(s, false, 'WinRAR 6.02 (64-bit)', '6.02.0');
      addProgram(s, false, 'Microsoft Office Home and Student 2016 - en-us', '16.0.4266.1001', false);
      s.software.appUpdates.list.push({ name: 'Microsoft Office Home and Student 2016', id: 'Microsoft.Office', version: '16.0.4266.1001', available: '16.0.5000.1000' });
      addProgram(s, false, 'Teams Machine-Wide Installer', '1.7.0.1864'); addProgram(s, false, 'Zoom Workplace', '6.2.11');
    })), []],
    ['kb: windows old WinRAR and 7-Zip only (an update fixes both)', one(w((s) => { addProgram(s, false, 'WinRAR 6.02 (64-bit)', '6.02.0'); addProgram(s, false, '7-Zip 19.00 (x64)', '19.00'); })), []],
    ['kb: windows 7, Chrome can no longer be updated, Firefox ESR has an update', one(w((s) => { WIN7(s); addBrowser(s, false, BROWSERS[0], '109.0.5414.120'); addBrowser(s, false, BROWSERS[2], '115.18.0'); })), []],
    ['kb: windows 7, only Chrome, which can no longer be updated', one(w((s) => { WIN7(s); addBrowser(s, false, BROWSERS[0], '109.0.5414.120'); })), []],
    ['kb: windows, Chrome with an update, a remote tool and a cleaner, all left as they are', one(w((s) => {
      addBrowser(s, false, BROWSERS[0], '999.0'); addProgram(s, false, 'AnyDesk', '8.0.9'); addProgram(s, false, 'CCleaner', '6.29.11342'); addProgram(s, false, 'Zoom Workplace', '6.2.11');
    })), ignore(['Google Chrome', 'AnyDesk', 'CCleaner', 'Zoom Workplace'])],
    ['kb: mac programs each named once (MacKeeper, TeamViewer, Word 2011, CleanMyMac, Chrome)', one(m((s) => {
      MAC_NEW(s); addProgram(s, true, 'MacKeeper', '5.1'); addProgram(s, true, 'TeamViewer', '15.40.1'); addProgram(s, true, 'Microsoft Word', '14.7.7');
      addProgram(s, true, 'CleanMyMac X', '4.15.1'); addBrowser(s, true, BROWSERS[0], '999.0'); addProgram(s, true, 'Zoom', '6.2.11');
    })), []],
    ['kb: mac 10.13, Chrome and Edge can no longer be updated, Firefox ESR has an update', one(m((s) => {
      addBrowser(s, true, BROWSERS[0], '116.0.5845.187'); addBrowser(s, true, BROWSERS[1], '116.0.1938.81'); addBrowser(s, true, BROWSERS[2], '115.18.0');
    })), []],
    ['windows 11: nothing waiting, last update 200 days ago', one(mutate(WIN11(wPost, true), (s) => {
      s.updates.scanned = true; s.updates.pending = []; s.updates.lastInstalled = new Date(Date.parse(s.collectedAt) - 200 * DAY).toISOString();
    })), []],
    ['windows: websites, extensions and protection the app can fix', one(fixable), []],
    ['windows: no virus protection, Microsoft Defender is off', one(mutate(wPost, (s) => { s.security.antivirus = []; Object.assign(s.security.defender, { antivirusEnabled: false, realtime: false }); })), []],
    ['windows: an old virus list', one(mutate(wPost, (s) => { s.security.antivirus = []; Object.assign(s.security.defender, { antivirusEnabled: true, realtime: true, signatureAgeDays: 30 }); })), []],
    ['mac: firewall, Gatekeeper and automatic updates off', one(mutate(sample('mac-2011-post.json'), (s) => { s.security.gatekeeper = false; Object.assign(s.security.firewall, { enabled: false }); s.updates.autoUpdate = Object.assign({}, s.updates.autoUpdate, { check: '1', installSecurity: '0' }); })), []],
    ['windows: winget answered with nothing, some programs not checked', one(mutate(wPost, (s) => { s.software.appUpdates = { tool: 'winget', checked: true, list: [], detail: '2 programs could not be checked' }; })), []],
    ['windows 11: BitLocker paused on a clean PC', one(mutate(WIN11(wPost, true), (s) => { s.device.chassis = 'laptop'; s.os.edition = 'Professional'; s.os.name = 'Windows 11 Pro'; s.security.encryption = { enabled: false, status: 'FullyEncrypted', protection: 'Off' }; })), []],
    ['windows: legacy BIOS with the TPM turned off', one(mutate(sample('windows10-pre.json'), (s) => {
      s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.security.tpm = { present: false }; s.win11.indicators = []; s.device.firmwareMode = 'Legacy BIOS'; s.security.secureBoot = false;
    })), []],
    ['mac on its newest macOS with a damaged part', one(mutate(mPost, (s) => { s.os.scripting = 'broken'; })), []],
    ['windows: every administrator unused for years (one kept)', one(mutate(wPost, (s) => {
      s.accounts = [{ name: 'Robin', enabled: true, admin: true, lastLogon: '2019-05-01T10:00:00Z', profileLastUsed: '2019-05-01T10:00:00Z', builtin: false },
        { name: 'Mike', enabled: true, admin: true, lastLogon: '2021-07-18T19:22:00Z', profileLastUsed: '2021-07-18T21:05:00Z', builtin: false },
        { name: 'Pat', enabled: true, admin: false, lastLogon: '2026-12-10T15:40:00Z', builtin: false }];
    })), []],
    ['mac: Time Machine last backed up months ago', one(mutate(mPost, (s) => { s.backup.timeMachine = { autoBackup: '1', destinations: 1, latest: '2026-08-01T10:00:00Z' }; })), []],
    ['mac: Time Machine set up, no recent backup confirmed', one(mutate(mPost, (s) => { s.backup.timeMachine = { autoBackup: '1', destinations: 1, latest: null }; })), []],
    ['windows: Malwarebytes is the virus protection (no maker listed)', one(mutate(wPost, (s) => {
      s.security.antivirus = [{ name: 'Malwarebytes', enabled: true, upToDate: true, productState: 266240 }];
      s.software.apps.push({ name: 'Malwarebytes version 4.6.14.326', version: '4.6.14.326', publisher: '', icon: null });
    })), []],
    ['mac: battery says Replace Soon at 99%', one(mutate(mPost, (s) => { s.battery = { present: true, cycleCount: 300, condition: 'Replace Soon', maxCapacityPct: 99 }; })), []],
    ['mac: File Sharing on, no remote access', one(mutate(mPost, (s) => { s.security.remoteAccess = { ssh: false, screenSharing: false, fileSharing: true, remoteManagement: false, remoteAppleEvents: false }; })), []],
    ['changes: antivirus could not be read, then is off', [check(wPost.collectedAt, mutate(wPost, (s) => { s.security.antivirus = []; s.security.defender = {}; })),
      check('2026-12-20T10:00:00Z', mutate(wPost, (s) => { s.collectedAt = '2026-12-20T10:00:00Z'; s.security.antivirus = []; s.security.defender = { antivirusEnabled: false, realtime: false }; }))], []]
  ];
}
// What an update run is called: [its steps as [key, state, the script's own message], its programs as [name, action, result], History's words, the lines of what was updated].
const RUN_WORDS = [
  [[['windows-updates', 'attention', 'Installed 2 update(s); 1 need attention. Restart, then run setup again.']], [], 'Installed Windows updates (1 thing needs attention)', ['Installed Windows updates']],
  [[['windows-updates', 'attention', 'No update was installed. 2 update(s) did not finish downloading.'], ['office', 'failed', 'It stopped before it finished. Restart the PC, then run the update step again.']], [],
    'Ran the updates (1 thing could not be finished, 1 thing needs attention)', []],
  [[['office', 'done', 'Microsoft 365 installed version changed from 16.0.1.1 to 16.0.2.2. A restart is required.'], ['drivers', 'done', 'HP reports eligible installation succeeded and no BIOS, firmware, or driver recommendations remain.']], [],
    'Updated Microsoft Office, updated drivers', ['Updated Microsoft Office', 'Updated drivers']],
  // Only a restart is left: not something that needs attention.
  [[['restore-point', 'done', 'Made a restore point'], ['drivers', 'attention', 'HP reports eligible SoftPaqs installed; restart is required. Recheck remaining recommendations afterward.']], [],
    'Updated drivers', ['Made a restore point', 'Updated drivers']],
  [[['drivers', 'attention', 'Dell update operation ended (exit 1) and requires a restart to complete. Restart, then recheck.']], [], 'Updated drivers', ['Updated drivers']],
  [[['drivers', 'done', 'HP driver updates are installed. Restart the PC to finish them, then run the updates again to look for BIOS updates.']], [], 'Updated drivers', ['Updated drivers']],
  // More than a restart is left; and (exit 5) an earlier restart was waiting, so nothing was installed.
  [[['drivers', 'attention', 'Dell driver updates are installed. A BIOS or firmware update can be installed after a restart. Restart the PC, then run the updates again.']], [], 'Updated drivers (1 thing needs attention)', ['Updated drivers']],
  [[['drivers', 'attention', 'Lenovo: 3 installed, 1 need review. Restart the PC to finish. Review: n2ixr23w.']], [], 'Updated drivers (1 thing needs attention)', ['Updated drivers']],
  [[['drivers', 'attention', 'Dell update operation ended (exit 5) and requires a restart to complete. Restart, then recheck.']], [], 'Ran the updates (1 thing needs attention)', []],
  [[['drivers', 'attention', 'Lenovo: 3 installed, 1 need review. Review: n2ixr23w.']], [['Zoom Workplace', 'update', 'done'], ['CCleaner', 'remove', 'failed']],
    'Updated 1 program, updated drivers (1 thing could not be finished, 1 thing needs attention)', ['Updated Zoom Workplace', 'Updated drivers']],
  [[['drivers', 'attention', 'Lenovo: 0 installed, 2 need review.'], ['windows-updates', 'attention', 'Windows Update could search only partly.']], [], 'Ran the updates (2 things need attention)', []],
  // Nothing to do.
  [[['office', 'done', 'Bypassed - Click-to-Run Office (Microsoft 365, 2021 or later) is not installed, so no Office change was needed.'], ['drivers', 'done', 'Surface drivers are serviced by the separate Windows Update step.'],
    ['windows-updates', 'done', 'Bypassed - Windows found no updates for this PC.']], [], 'Ran the updates', []],
  // Every part skipped: no update.
  [[['restore-point', 'done', 'Made a restore point']], [['Git', 'update', 'skipped'], ['VLC', 'update', 'skipped']], 'Nothing was updated', ['Made a restore point']],
  // Started or opened: the rest is done in its own window.
  [[['win11', 'started', 'Windows 11 setup is open in its own window. Follow it to the end: it can take an hour or more, and the PC restarts during it.']], [], 'Started the Windows 11 upgrade', []],
  [[['win11', 'failed', 'Windows 11 setup could not start.']], [], 'Ran the updates (1 thing could not be finished)', []],
  [[['homebrew', 'done', 'Installed Homebrew 7.0.21. It keeps the apps it installs up to date.'], ['macos-updates', 'started', 'Opened Software Update in System Settings. Install the updates there; it may ask for the Mac\'s password, and the Mac may restart.'],
    ['app-store', 'started', 'Opened the App Store\'s Updates page. Click Update All there.']], [], 'Installed Homebrew, opened Software Update, opened the App Store', ['Installed Homebrew']],
  [[['homebrew', 'done', 'Homebrew is already on this Mac.'], ['macos-updates', 'started', 'Opened the App Store\'s Updates page, where this Mac gets macOS updates. Install them there; the Mac may restart.'],
    ['app-store', 'started', 'Opened the App Store\'s Updates page. Click Update All there.']], [], 'Opened the App Store', []]
];
const runOf = (steps, programs, i) => {
  const at = '2026-12-10T17:' + (10 + (i || 0)) + ':00Z';
  return { startedAt: at, finishedAt: at, steps: steps.map((x) => ({ key: x[0], state: x[1], message: x[2] })), programs: programs.map((x) => ({ name: x[0], id: '', action: x[1], result: x[2], message: '' })) };
};
// Programs left alone before there was any update run (UpdateCore.ps1, Save-Choice).
const CHOICES = { id: 'choices', dryRun: true, programs: [{ name: 'uTorrent', id: 'BitTorrent.uTorrent', action: 'ignore', result: 'done', message: '' }] };
// Only choices, saved like a run (the Mac's update-mac.sh).
const ONLY_CHOICES = { startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T16:12:00Z', steps: [], programs: [{ name: 'uTorrent', id: '', action: 'ignore', result: 'done', message: 'Ignored: not suggested again' },
  { name: 'CCleaner', id: '', action: 'keep', result: 'done', message: 'Suggested again' }] };
// A choice made on the report of the check of SCAN (its startedAt is that check's time), and an update run after it.
const LATER_CHOICES = (scan) => [Object.assign({}, CHOICES, { startedAt: scan.collectedAt, finishedAt: '2026-12-20T09:00:00Z' }),
  { startedAt: '2026-12-20T10:00:00Z', finishedAt: '2026-12-20T10:05:00Z', steps: [{ key: 'restore-point', state: 'done', message: 'Made a restore point' }], programs: [] }];
// The reviewed contradictions, one scenario each (also run on the PowerShell port and the invariants).
function findingScenarios() {
  const w = (fn) => bareScan(false, fn);
  const m = (fn) => bareScan(true, fn);
  const one = (scan) => [check(scan.collectedAt, scan)];
  const ignore = (names) => [{ startedAt: '2026-12-09T10:00:00Z', finishedAt: '2026-12-09T10:01:00Z', steps: [],
    programs: names.map((n) => ({ name: n, id: '', action: 'ignore', version: '', available: '', result: 'done', code: 0, message: '' })) }];
  const wPre = sample('windows10-pre.json');
  const wPost = sample('windows10-post.json');
  const mPost = sample('mac-2011-post.json');
  const later = (scan, fn) => mutate(scan, (s) => { s.collectedAt = '2026-12-20T10:00:00Z'; fn(s); });
  const two = (a, b) => [check(a.collectedAt, a), check(b.collectedAt, b)];
  const ESU_TITLE = '2026-12 Cumulative Update for Windows 10 Version 22H2 for x64-based Systems (KB5143583)';
  // A long-term Windows 10 on a PC that can run Windows 11.
  const ltsc = (s, edition) => {
    Object.assign(s.os, { name: 'Windows 10 Enterprise LTSC', edition, version: '10.0.19044', build: 19044, displayVersion: '21H2' });
    s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.device.firmwareMode = 'UEFI'; s.security.tpm = { present: true, version: '2.0' }; s.security.secureBoot = true; s.win11.indicators = [];
  };
  const battery = (pct) => (s) => { s.battery = { present: true, designCapacity: 50000, fullChargeCapacity: 500 * pct, cycleCount: 400 }; };
  const macOn = (s) => { MAC_NEW(s); s.security.xprotectFileDate = '2026-12-01T10:00:00Z'; };
  const brave = (s, version) => { addBrowser(s, true, BROWSERS[3], version); Object.assign(s.software.appUpdates.list[0], { name: 'Brave Browser', version: version.replace(/^\d+\./, ''), available: '1.101.68.0', kind: 'app' }); };
  const iobit = (s) => { addProgram(s, false, 'IObit Malware Fighter 11', '11.2.0', false); addProgram(s, false, 'IObit Uninstaller 13', '13.6.0'); };
  const browsersOn = (scan, at, list) => mutate(scan, (s) => { s.collectedAt = at; s.software.browsers = list.map((b) => ({ name: b[0], version: b[1], channel: null, icon: null })); });
  const catalina = m((s) => { s.os.version = '10.15.7'; s.os.build = '19H2026'; s.device.modelId = 'MacBookPro11,1'; });
  const OLD_MAC = (s) => { addProgram(s, true, 'Microsoft Word', '14.7.7', false); addProgram(s, true, 'Adobe Acrobat Pro', '11.0.23', false); };
  const fileHistory = (last, more) => (s) => { s.backup = Object.assign({ oneDriveSignedIn: false, oneDriveFolderBackup: false, fileHistoryConfigured: true, fileHistoryOn: true, fileHistoryLast: last }, more); };
  const bitLocker = (more) => (s) => { s.device.chassis = 'laptop'; s.security.encryption = Object.assign({ enabled: false, status: 'FullyEncrypted', protection: 'Off', protectors: [] }, more); };
  // 200 programs: some listed with an update, some unwanted or old, some only at startup.
  const many = w((s) => {
    for (let i = 0; i < 200; i++) addProgram(s, false, 'Example Program ' + i + ' ' + (1 + (i % 7)) + '.' + (i % 10), (1 + (i % 7)) + '.' + (i % 10) + '.0', i % 3 === 0);
    addProgram(s, false, 'CCleaner', '6.29.11342'); addProgram(s, false, 'WinRAR 6.02 (64-bit)', '6.02.0'); addProgram(s, false, 'Python 2.7.18', '2.7.18150', false);
    addBrowser(s, false, BROWSERS[0], '999.0'); addBrowser(s, false, BROWSERS[1], '158.0.3912.48');
    s.software.startup = [{ name: 'AnyDesk', command: 'AnyDesk.exe --tray', location: 'Run' }, { name: 'OneDrive', command: 'OneDrive.exe', location: 'Run' }];
  });
  return [
    // Engine review 1 and Mac review 8: every change of the score is named.
    ['finding: battery worn further (warn, then fail)', two(mutate(wPost, battery(70)), later(wPost, battery(55))), []],
    // Every drive in the computer, not only the one with Windows; the weaker of two batteries.
    ['finding: a second drive warns, a third is worn, a USB drive is left out', two(mutate(wPost, (s) => {
      s.storage.disks.push({ name: 'Example Disk 2TB', type: 'HDD', bus: 'SATA', health: 'Healthy', system: false, predictFailure: true }, { name: '', type: 'SSD', bus: 'NVMe', health: 'Healthy', system: false, wearPct: 96 },
        { name: 'Example Stick', type: 'Unspecified', bus: 'USB', health: 'Unhealthy', system: false });
    }), later(wPost, (s) => { s.storage.disks[0].wearPct = 93; s.storage.disks.push({ name: 'Example Disk 2TB', type: 'HDD', bus: 'SATA', health: 'Warning', system: false }); })), []],
    ['finding: a drive not in the list warns, then no drive is marked as the one with Windows', two(mutate(wPost, (s) => { s.storage.smartPredictFailure = true; }), later(wPost, (s) => {
      s.storage.disks = [{ name: 'A', bus: 'RAID', health: 'Unhealthy' }, { name: 'B', health: 'Unhealthy' }, null]; s.storage.system.health = 'Unhealthy';
    })), []],
    ['finding: two batteries and no count of charges, then one charge', two(mutate(wPost, (s) => { battery(70)(s); s.battery.batteries = 2; s.battery.cycleCount = 0; }), later(wPost, (s) => { battery(85)(s); s.battery.batteries = 1; s.battery.cycleCount = 1; })), []],
    // File History by its last copy (not known with a date since July 2026); OneDrive's folders only while signed in.
    ['finding: File History with a copy last week, then none for months', two(mutate(wPost, fileHistory('2026-12-07T10:00:00Z')), later(wPost, fileHistory('2026-08-01T10:00:00Z'))), []],
    ['finding: File History with no copy for years', one(mutate(wPost, fileHistory('2024-03-04T10:00:00Z'))), []],
    ['finding: File History with a date in the future, then turned off', two(mutate(wPost, fileHistory('2027-06-01T10:00:00Z')), later(wPost, fileHistory('2026-12-07T10:00:00Z', { fileHistoryOn: false }))), []],
    ['finding: File History with no date, then OneDrive folders without a sign-in', two(mutate(wPost, fileHistory(null, { fileHistoryOn: null })), later(wPost, fileHistory(null, { fileHistoryConfigured: false, oneDriveFolderBackup: true }))), []],
    // On Wi-Fi, but it could not be read; Wi-Fi under a VPN.
    ['finding: Wi-Fi in use but not read, then hidden by Windows under a VPN', two(mutate(wPost, (s) => { s.network.wifi = null; }), later(wPost, (s) => { Object.assign(s.network, { wifi: null, active: 'Example VPN', wifiBlocked: 'location' }); })), []],
    ['finding: Wi-Fi read without its security, then a cable', two(mutate(wPost, (s) => { s.network.wifi.security = null; }), later(wPost, (s) => { Object.assign(s.network, { wifi: null, active: 'Ethernet' }); })), []],
    // Encrypted when Windows was set up, but never turned on.
    ['finding: encrypted when Windows was set up, never turned on (Home, then Pro)', two(mutate(wPost, bitLocker()), later(wPost, (s) => { s.os.name = 'Windows 10 Pro'; s.os.edition = 'Professional'; bitLocker()(s); })), []],
    ['finding: BitLocker with its keys but paused', one(mutate(wPost, bitLocker({ protectors: ['Tpm', 'RecoveryPassword'] }))), []],
    ['finding: Defender never updated its virus list', one(mutate(wPost, (s) => { s.security.antivirus = []; s.security.defender = { antivirusEnabled: true, realtime: true, signatureAgeDays: 65535 }; })), []],
    ['finding: an administrator made this week, from a check that did not save when', one(mutate(wPost, (s) => {
      s.accounts.push({ name: 'Pat', enabled: true, admin: true, lastLogon: null, passwordLastSet: '2026-12-08T10:00:00Z', builtin: false }, { name: 'Administrator', enabled: true, admin: true, lastLogon: null, passwordLastSet: '2026-12-08T10:00:00Z', builtin: true });
    })), []],
    ['finding: a PC put together from parts, its model and maker placeholders', two(mutate(wPost, (s) => { Object.assign(s.device, { manufacturer: 'ASUSTeK COMPUTER INC.', model: 'System Product Name' }); }),
      later(wPost, (s) => { Object.assign(s.device, { manufacturer: '', model: 'To be filled by O.E.M.' }); })), []],
    ['finding: a PC whose maker is "None"', one(mutate(wPost, (s) => { Object.assign(s.device, { manufacturer: 'None', model: 'N/A' }); })), []],
    ['finding: firewall could not be read the second time', two(wPost, later(wPost, (s) => { s.security.firewall = {}; })), []],
    ['finding: mac browser update, then the update list could not be checked', two(m((s) => { macOn(s); addBrowser(s, true, BROWSERS[0], '999.0'); }),
      later(m((s) => { macOn(s); addBrowser(s, true, BROWSERS[0], '999.0'); s.software.appUpdates = { tool: 'homebrew', checked: false, reason: 'failed', list: [] }; }), () => {})), []],
    ['finding: mac browser updated, then the update list could not be checked', two(m((s) => { macOn(s); addBrowser(s, true, BROWSERS[0], '999.0'); }),
      later(m((s) => { macOn(s); addBrowser(s, true, BROWSERS[0], '1000.5'); s.software.appUpdates = { tool: 'homebrew', checked: false, reason: 'failed', list: [] }; }), () => {})), []],
    // Brave's file has Chromium's main number in front of its own version; Homebrew's list has only its own.
    ['finding: mac Brave with an update in the list from Homebrew, then with that version', two(m((s) => { macOn(s); brave(s, '158.1.100.120'); }), later(m((s) => { macOn(s); brave(s, '159.1.101.68'); }), () => {})), []],
    // Engine review 2: 200 programs (timing).
    ['finding: 200 programs', one(many), []],
    // Engine review 3: Windows 11 24H2 after its support ended, with 26H2 available.
    ['finding: windows 11 24H2 after its support ended', one(mutate(wPost, (s) => {
      Object.assign(s.os, { name: 'Windows 11 Home', version: '10.0.26100', build: 26100, displayVersion: '24H2', ubr: 7000 });
    })), []],
    // Support dates by edition.
    ['finding: windows 11 Pro Education 24H2', one(mutate(wPost, (s) => {
      Object.assign(s.os, { name: 'Windows 11 Pro Education', edition: 'ProfessionalEducation', version: '10.0.26100', build: 26100, displayVersion: '24H2', ubr: 7000 });
    })), []],
    ['finding: windows 10 IoT Enterprise LTSC 2021', one(mutate(wPost, (s) => {
      Object.assign(s.os, { name: 'Windows 10 IoT Enterprise LTSC', edition: 'IoTEnterpriseS', version: '10.0.19044', build: 19044, displayVersion: '21H2' });
    })), []],
    ['finding: windows 10 LTSC that can run Windows 11, supported until 2032', one(mutate(wPost, (s) => { ltsc(s, 'IoTEnterpriseS'); })), []],
    ['finding: windows 10 LTSC that can run Windows 11, support ends soon', one(mutate(wPost, (s) => { ltsc(s, 'EnterpriseS'); })), []],
    // Not signed up for the extended updates, with a new date; a virus list, a driver and the removal tool waiting.
    ['finding: windows 10 not on extended updates, no system update waiting', two(wPost, later(wPre, (s) => {
      s.os.ubr = 6466; s.updates.lastInstalled = '2026-12-19T10:00:00Z';
      s.updates.pending = ['Security Intelligence Update - KB2267602 (Version 1.441.210.0)', { title: 'List', categories: 'Definition Updates', kb: '', driver: false },
        { title: 'Intel - System - 10.1.1.42', categories: 'Drivers', kb: '', driver: true }, { title: 'Windows Malicious Software Removal Tool x64 - v5.137', categories: 'Update Rollups', kb: 'KB890830', driver: false },
        { title: 'Package de preparation des licences ESU pour Windows 10', categories: '', kb: 'KB5072653', driver: false }];
    })), []],
    // Signed up for them: not used for three months; then just now, with the first one waiting and then waiting for the restart.
    ['finding: windows 10 on extended updates, off for three months, a .NET update waiting', one(mutate(wPost, (s) => {
      s.os.ubr = 7663; s.updates.lastInstalled = '2026-09-01T10:00:00Z'; s.updates.pending = [{ title: '2026-12 .NET 10.0.16 Security Update for x64 Client (KB5137383)', kb: 'KB5137383', driver: false }];
    })), []],
    ['finding: windows 10 just signed up for extended updates, the first one waits, then waits for the restart', two(mutate(wPost, (s) => {
      s.collectedAt = '2026-12-10T19:00:00Z'; s.os.ubr = 6466; s.updates.lastInstalled = '2025-11-12T10:00:00Z'; s.updates.recent = []; s.updates.pending = [{ title: ESU_TITLE, kb: 'KB5143583', driver: false }];
    }), mutate(wPost, (s) => { s.os.ubr = 6466; s.updates.rebootPending = true; s.updates.recent = [{ title: ESU_TITLE, date: s.collectedAt }]; })), []],
    ['finding: windows 10 Pro with only the first year of extended updates, which is over', one(mutate(wPost, (s) => {
      Object.assign(s.os, { name: 'Windows 10 Pro', edition: 'Professional', ubr: 7807, esuLicenses: [{ name: 'Windows(R), Client-ESU-Year1 add-on', licensed: true }] }); s.updates.lastInstalled = '2026-10-14T10:00:00Z';
    })), []],
    ['finding: windows 10 Education on the second year of extended updates, no licence in the list', one(mutate(wPost, (s) => {
      Object.assign(s.os, { name: 'Windows 10 Education', edition: 'Education', ubr: 7943, esuLicenses: [] });
    })), []],
    // An old check with Windows' own error in it: the update server answered with an error; then no internet.
    ['finding: looking for updates failed, an error from the server, then no internet', two(mutate(wPost, (s) => { s.updates.scanned = false; s.updates.scanError = 'Exception from HRESULT: 0x80244022'; }),
      later(wPost, (s) => { s.updates.scanned = false; s.updates.scanError = 'Exception from HRESULT: 0x8024402C'; })), []],
    // Windows 11 on a 64 GB drive, by processor, with and without Windows' own result.
    ['finding: windows 11 readiness, 64 GB drive and Core X', one(mutate(wPre, (s) => {
      s.device.cpu = 'Intel(R) Core(TM) i9-7980XE CPU @ 2.60GHz'; s.storage.system.diskSizeGB = 58.2; s.security.tpm = { present: true, version: '2.0' }; s.security.secureBoot = true; s.win11.indicators = [];
    })), []],
    ['finding: windows 11 readiness, Snapdragon 835', one(mutate(wPre, (s) => {
      s.device.cpu = 'Snapdragon (TM) 835 @ 2.21 GHz'; s.security.tpm = { present: true, version: '2.0' }; s.security.secureBoot = true; s.win11.indicators = [];
    })), []],
    ['finding: windows 11 readiness, Ryzen 2500U', one(mutate(wPre, (s) => {
      s.device.cpu = 'AMD Ryzen 5 2500U with Radeon Vega Mobile Gfx'; s.storage.system.diskSizeGB = 29.1; s.security.tpm = { present: true, version: '2.0' }; s.security.secureBoot = true; s.win11.indicators = [];
    })), []],
    ['finding: windows 11 readiness, Windows says ready for a 7820HQ on a small drive', one(mutate(wPre, (s) => {
      s.device.cpu = 'Intel(R) Core(TM) i7-7820HQ CPU @ 2.90GHz'; s.storage.system.diskSizeGB = 54; s.security.tpm = { present: true, version: '2.0' }; s.security.secureBoot = true;
      s.win11.indicators = [{ key: 'GE25H2', upgEx: 'Green', redReason: 'None' }];
    })), []],
    // Engine review 4: a Mac on its newest macOS (no supported one), browsers no longer updated, XProtect old.
    ['finding: mac on its last macOS, browsers no longer updated, old XProtect', one(mutate(mPost, (s) => {
      s.software.browsers = [{ name: 'Google Chrome', version: '116.0.5845.187', channel: null, icon: null }]; s.security.xprotectFileDate = '2021-06-03T10:00:00Z';
    })), []],
    ['finding: mac that can only move to a macOS without fixes, a browser no longer updated, old XProtect', one(m((s) => {
      s.os.version = '12.7.6'; s.os.build = '21H1320'; s.device.modelId = 'MacBookPro14,1'; s.security.xprotectFileDate = '2025-06-03T10:00:00Z'; addBrowser(s, true, BROWSERS[0], '150.0.7871.115');
    })), []],
    // Browsers from before the last version for this system, then that one (Opera and Vivaldi count theirs in another way).
    ['finding: mac 10.15, browsers from before their last versions for it, then those', two(browsersOn(catalina, '2026-12-13T10:00:00Z', [['Safari', '15.6'], ['Google Chrome', '100.0.4896.60'],
      ['Microsoft Edge', '100.0.1185.36'], ['Brave Browser', '100.1.37.109'], ['Opera', '96.0.4693.31'], ['Vivaldi', '6.2.3105.58']]),
      browsersOn(catalina, '2026-12-20T10:00:00Z', [['Safari', '15.6'], ['Google Chrome', '128.0.6613.138'], ['Microsoft Edge', '128.0.2739.42'], ['Brave Browser', '128.1.69.153']])), []],
    ['finding: windows 7 after its last Firefox ended, browsers from before their last versions for it, then those', two(browsersOn(w(WIN7), '2027-05-01T10:00:00Z', [['Google Chrome', '100.0.4896.60'], ['Mozilla Firefox', '102.0.1']]),
      browsersOn(w(WIN7), '2027-05-08T10:00:00Z', [['Google Chrome', '109.0.5414.120'], ['Mozilla Firefox', '115.36.0']])), []],
    // Engine review 5: updates paused.
    ['finding: windows updates paused', one(mutate(wPost, (s) => { s.updates.pausedUntil = '2027-01-04T00:00:00Z'; })), []],
    ['finding: windows only tells about updates', one(mutate(wPost, (s) => { s.updates.policyAUOptions = 3; })), []],
    ['finding: windows updates turned off by a policy option', one(mutate(wPost, (s) => { s.updates.policyAUOptions = 1; })), []],
    // Engine review 6: automatic sign-in off, an old password still stored.
    ['finding: automatic sign-in off, an old password stored', one(mutate(wPost, (s) => { s.security.autoLogin = { enabled: false, storedPassword: true }; })), []],
    // Engine review 7: the built-in Administrator turned on and never used.
    ['finding: the built-in Administrator turned on, never used', one(mutate(wPost, (s) => {
      s.accounts = [{ name: 'Administrator', enabled: true, admin: true, builtin: true, lastLogon: null }, { name: 'Robin', enabled: true, admin: true, lastLogon: '2026-12-10T15:40:00Z' }];
    })), []],
    // Engine review 8: Python 3 left as it is says nothing about Python 2.
    ['finding: Python 3 left as it is, Python 2 installed', one(w((s) => {
      addProgram(s, false, 'Python 2.7.18', '2.7.18150', false); addProgram(s, false, 'Python 3.12.5 (64-bit)', '3.12.5150');
    })), ignore(['Python 3.12.5 (64-bit)'])],
    // Engine review 9: a browser left as it is (Mac).
    ['finding: mac browser with an update, left as it is', one(m((s) => { macOn(s); addBrowser(s, true, BROWSERS[0], '999.0'); })), ignore(['Google Chrome'])],
    ['finding: two browsers, the one with an update left as it is', one(w((s) => { addBrowser(s, false, BROWSERS[0], '999.0'); addBrowser(s, false, BROWSERS[2], '120.0'); })), ignore(['Google Chrome'])],
    // Engine review 10: a fake antivirus; Dell Optimizer; a Mac cleaner with antivirus in its name.
    ['finding: a fake antivirus is on, Dell Optimizer installed', one(mutate(wPost, (s) => {
      s.security.antivirus = [{ name: 'PC Protect', enabled: true, upToDate: false }]; s.security.defender = { antivirusEnabled: false, realtime: false };
      s.software.apps.push({ name: 'PC Protect', version: '1.0', publisher: 'PC Protect Ltd', icon: null }, { name: 'Dell Optimizer', version: '4.0', publisher: 'Dell Inc.', icon: null });
    })), []],
    // Makers' own tools, other makers' Office and small parts of Office: none is a cleaner, a remote-control app or an old Office.
    ['finding: programs named like a cleaner, a remote-control app or an old Office', one(w((s) => {
      ['HP Connection Optimizer', 'Dell Precision Optimizer', 'ASUS DriverHub', 'EverythingToolbar', 'LogMeIn Hamachi', 'Splashtop Wired XDisplay Agent', 'com.logmein.GoToMeeting.G2MUpdate', 'GoTo Opener', 'WordPerfect Office 2021',
        'SoftMaker FreeOffice 2021', 'WPS Office (12.2.0.20190)', 'Microsoft Office 2010 Primary Interop Assemblies', 'Microsoft Office Proofing Tools 2016 - English', 'Microsoft Visio Viewer 2016',
        'Microsoft Office Professional Plus 2024 - en-us'].forEach((n) => addProgram(s, false, n, '4.0', false));
    })), []],
    // Paid for and still working: replaced in time, never uninstalled.
    ['finding: only old programs that still work (Office, Visio, Project, Acrobat)', one(w((s) => {
      ['Microsoft Office Home and Business 2021 - en-us', 'Microsoft Project Professional 2013', 'Microsoft Visio Professional 2016 - en-us', 'Adobe Acrobat XI Pro'].forEach((n) => addProgram(s, false, n, '16.0', false));
    })), []],
    // Office 2011 and Acrobat XI are 32-bit: macOS 10.15 and later do not open them.
    ['finding: mac Office 2011 and Acrobat XI on macOS 10.14', one(m((s) => { s.os.version = '10.14.6'; OLD_MAC(s); })), []],
    ['finding: mac Office 2011 and Acrobat XI on macOS 10.15', one(m((s) => { s.os.version = '10.15.7'; OLD_MAC(s); })), []],
    ['finding: mac Office 2016', one(m((s) => { macOn(s); addProgram(s, true, 'Microsoft Word', '16.16.27', false); })), []],
    // An old version an update fixed (or left as it is): never as a program that no longer gets fixes.
    ['finding: old WinRAR, then the newest', two(w((s) => addProgram(s, false, 'WinRAR 6.02 (64-bit)', '6.02.0')), later(w((s) => addProgram(s, false, 'WinRAR 7.30 (64-bit)', '7.30.0', false)), () => {})), []],
    ['finding: old WinRAR, then left as it is', two(w((s) => addProgram(s, false, 'WinRAR 6.02 (64-bit)', '6.02.0')), later(w((s) => addProgram(s, false, 'WinRAR 6.02 (64-bit)', '6.02.0')), () => {})),
      [Object.assign(ignore(['WinRAR 6.02 (64-bit)'])[0], { startedAt: '2026-12-15T10:00:00Z', finishedAt: '2026-12-15T10:01:00Z' })]],
    // Firefox ESR: the 140 line got its last fixes in September 2026, the 153 line still gets them.
    ['finding: Firefox ESR 140, then ESR 153', two(w((s) => { addBrowser(s, false, BROWSERS[2], '140.15.0'); s.software.appUpdates.list = []; }),
      later(w((s) => { addBrowser(s, false, BROWSERS[2], '153.9.0'); s.software.appUpdates.list = []; }), () => {})), []],
    // Well-known address services set by hand, and a proxy switched on without an address.
    ['finding: well-known DNS services set by hand, a proxy without an address', one(mutate(wPost, (s) => {
      const ips = ['149.112.121.10', '149.112.122.30', '2620:10A:80BB::20', '103.86.96.100', '103.86.99.100', '9.9.9.12', '2620:fe::fe:10', '2a10:50c0::ad1:ff', '2A10:50C0::BAD2:FF', '2620:119:35::123', '2620:0:ccc::2',
        '8.26.56.26', '8.20.247.20', '4.2.2.2', '162.252.172.57', '2a09:a707:169::',
        '2a0d:2a00:1::', '2A0D:2A00:2::1', '2606:1a40::5', '2606:1A40:1::32', '2606:1a40:0:6:7:8:9:0', '2a07:a8c0::', '2A07:A8C1::AB:CDEF'];
      s.network.dns = { servers: ips, manual: ips }; s.network.proxy = { enabled: true, server: null, autoConfigUrl: null };
    })), []],
    ['finding: mac cleaner named like an antivirus', one(m((s) => { macOn(s); addProgram(s, true, 'Avast Cleanup Pro', '1.2', false); })), []],
    // Engine review 11: a full backup app beside an old Time Machine backup.
    ['finding: mac Backblaze beside an old Time Machine backup', one(mutate(mPost, (s) => {
      s.backup.timeMachine = { autoBackup: '1', destinations: 1, latest: '2024-08-01T10:00:00Z' };
      s.software.apps.push({ name: 'Backblaze', version: '9.0', bundleId: 'com.backblaze.bzbmenu', signer: 'Developer ID Application: Backblaze Inc', location: null, icon: null });
    })), []],
    // Engine review 12: the list of programs could not be read (once, and after a check that could).
    ['finding: the list of programs could not be read', one(mutate(wPre, (s) => { s.software.apps = []; s.errors = ['Installed programs: Access is denied']; })), []],
    ['finding: programs read, then not', two(wPre, later(wPre, (s) => { s.software.apps = []; })), []],
    // Engine review 13: BitLocker turning off, and paused while encrypting.
    ['finding: BitLocker decrypting', one(mutate(wPost, (s) => { s.os.name = 'Windows 10 Pro'; s.os.edition = 'Professional'; s.security.encryption = { enabled: false, status: 'DecryptionInProgress', protection: 'Off' }; })), []],
    ['finding: BitLocker paused while encrypting', one(mutate(wPost, (s) => { s.os.name = 'Windows 10 Pro'; s.os.edition = 'Professional'; s.security.encryption = { enabled: false, status: 'EncryptionPaused', protection: 'Off' }; })), []],
    // Engine review 14: Apple silicon on a macOS newer than this app knows.
    ['finding: Apple silicon on a macOS newer than this app knows', one(mutate(mPost, (s) => {
      s.device.modelId = 'Mac14,2'; s.device.cpu = 'Apple M2'; s.device.arch = 'arm64'; s.os.version = '28.0'; s.os.build = '27A100'; s.security.xprotectFileDate = '2026-12-01T10:00:00Z';
    })), []],
    ['finding: mac pro from 2010 on Mojave', one(mutate(mPost, (s) => { s.device.modelId = 'MacPro5,1'; s.os.version = '10.14.6'; s.os.build = '18G9323'; })), []],
    ['finding: mac on its last macOS, only the Command Line Tools waiting', one(mutate(mPost, (s) => {
      s.updates.scanned = true; s.updates.pending = [{ label: 'Command Line Tools (macOS High Sierra version 10.13) for Xcode-10.1', title: 'Command Line Tools (macOS High Sierra version 10.13) for Xcode', version: '10.1', restart: false }];
    })), []],
    // Safari got its last fixes there in August.
    ['finding: mac whose macOS gets its last fixes this month, in August and now', ['2026-08-25T10:00:00Z', mPost.collectedAt].map((at) => check(at, mutate(mPost, (s) => { s.collectedAt = at; s.device.modelId = 'MacBookAir8,1'; s.os.version = '14.8.10'; s.os.build = '23J800'; }))), []],
    // Engine review 15: nothing read is not "fine".
    ['finding: nothing read about automatic updates, remote access, SmartScreen, File History, DNS or shared folders', one(mutate(wPost, (s) => {
      s.backup = { oneDriveSignedIn: true, oneDriveFolderBackup: false }; Object.assign(s.network, { dns: null, shares: null });
      Object.assign(s.updates, { policyNoAutoUpdate: null, policyAUOptions: null, pausedUntil: null, serviceStartMode: null, notificationLevel: null });
      s.security.remoteAccess = { rdp: null, remoteAssistance: null }; s.security.smartScreen = 'Unreadable';
    })), []],
    ['finding: mac, nothing read about automatic updates or remote access', one(mutate(mPost, (s) => {
      s.updates.autoUpdate = {}; s.security.remoteAccess = { ssh: null, screenSharing: null, fileSharing: null, remoteManagement: null, remoteAppleEvents: null };
    })), []],
    // Engine review 16: other programs named like a browser; TeamViewer Host beside TeamViewer.
    ['finding: WebView2 runtime and Chrome Beta listed, TeamViewer Host installed', one(w((s) => {
      addBrowser(s, false, BROWSERS[0], '999.0'); addBrowser(s, false, BROWSERS[1], '999.0'); s.software.appUpdates.list = [];
      s.software.appUpdates.list.push({ name: 'Microsoft Edge WebView2 Runtime', id: 'Microsoft.EdgeWebView2Runtime', version: '140.0.1', available: '141.0.2' },
        { name: 'Google Chrome Beta', id: 'Google.Chrome.Beta', version: '999.1', available: '1000.0' });
      addProgram(s, false, 'TeamViewer', '15.40.1', false); s.software.apps.push({ name: 'TeamViewer Host', version: '15.40.1', publisher: '', icon: null });
    })), []],
    // Two unwanted programs of one kind are both named; a part of one is not, nor a second name of a remote-control app.
    ['finding: two driver updaters, parts of unwanted programs and two VNC programs, all without a maker', one(w((s) => {
      ['Avast Driver Updater', 'Avast Driver Updater Service', 'WinZip Driver Updater', 'Wave Browser Helper', 'Wave Browser', 'TightVNC', 'UltraVNC'].forEach((n) => addProgram(s, false, n, '5.1', false));
      s.software.apps.forEach((a) => { a.publisher = ''; });
    })), []],
    ['finding: two IObit programs, one with an update, PDF Hub and PDF Spark without a maker', one(w((s) => {
      iobit(s); ['PDF Hub', 'PDF Spark'].forEach((n) => s.software.apps.push({ name: n, version: '2.1', publisher: '', icon: null }));
    })), []],
    ['finding: two IObit programs, one with an update, the other left as it is', one(w(iobit)), ignore(['IObit Malware Fighter 11'])],
    ['finding: mac unwanted apps with their own uninstallers', one(m((s) => {
      ['Uninstall MacKeeper', 'MacKeeper', 'Genieo', 'Genieo Uninstaller'].forEach((n) => addProgram(s, true, n, '5.1', false));
    })), []],
    // The dotted capital I lower-cases as in JavaScript.
    ['turkish: an app named with a dotted capital I, left as it is', one(w((s) => {
      addProgram(s, false, 'Notepad++', '8.6', false); s.software.apps.push({ name: '\u0130stanbul Maps', version: '2.0', publisher: '', icon: null });
    })), ignore(['Istanbul Maps'])],
    ['finding: update runs with every kind of step', two(wPre, wPost), RUN_WORDS.map((r, i) => runOf(r[0], r[1], i))],
    ['finding: a program left alone before the first update run', one(wPost), { version: 1, runs: [CHOICES] }],
    ['finding: only choices of what to leave alone between two checks', two(wPre, wPost), [ONLY_CHOICES]],
    ['finding: a program left alone at the last check, then an update run', two(wPre, wPost), { version: 1, runs: LATER_CHOICES(wPost) }],
    ['finding: checks of another computer in between', [[wPre, 'pc-1'], [wPost, 'pc-2'], [later(wPost, () => {}), 'pc-1']].map((x) => check(x[0].collectedAt, mutate(x[0], (s) => { s.device.key = x[1]; }))), []],
    ['finding: only checks of another computer before this one', [[wPre, 'pc-2'], [wPost, 'pc-1']].map((x) => check(x[0].collectedAt, mutate(x[0], (s) => { s.device.key = x[1]; }))), []],
    // Windows review 3: "Updated" only for real updates.
    ['finding: an update run where Office and drivers had nothing to do', two(wPre, wPost), [{
      startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T16:40:00Z', restartNeeded: false,
      steps: [{ key: 'restore-point', state: 'done', message: 'Made a restore point' },
        { key: 'office', state: 'done', message: 'Microsoft Office is already up to date; Click-to-Run checked and found no newer version.' },
        { key: 'drivers', state: 'done', message: 'Dell found no driver updates.' },
        { key: 'windows-updates', state: 'done', message: 'Installed 2 updates.' }],
      programs: [] }]],
    // Windows review 9: "the Updates page can do it" only where it can.
    ['finding: old WinRAR not in the update list, a program installed for one account', one(w((s) => {
      addProgram(s, false, 'WinRAR 6.02 (64-bit)', '6.02.0', false);
      s.software.apps.push({ name: 'Spotify', version: '1.2.40', publisher: 'Spotify AB', icon: null, scope: 'user' });
      s.software.appUpdates.list.push({ name: 'Spotify', id: 'Spotify.Spotify', version: '1.2.40', available: '1.2.50' });
    })), []],
    // Windows review 18 and Mac review 7: found only among what starts with the computer.
    ['finding: a remote tool and an unwanted program only at startup', one(w((s) => {
      addProgram(s, false, 'Notepad++', '8.6', false);
      s.software.startup = [{ name: 'AnyDesk', command: 'AnyDesk.exe --tray', location: 'Run' }, { name: 'Driver Booster', command: 'DriverBooster.exe', location: 'Run' }];
    })), []],
    ['finding: one remote tool installed, another only at startup', one(w((s) => {
      addProgram(s, false, 'TeamViewer', '15.40.1', false); s.software.startup = [{ name: 'AnyDesk', command: 'AnyDesk.exe --tray', location: 'Run' }];
    })), []],
    ['finding: mac launch item left by a removed remote tool', one(m((s) => { macOn(s); addProgram(s, true, 'Pages', '14.0', false); s.software.launchItems = ['com.teamviewer.service']; })), []],
    // Mac review 1: a newer macOS while this one is supported.
    ['finding: mac on a supported macOS with a newer one available', one(mutate(mPost, (s) => {
      s.os.version = '15.7.2'; s.os.build = '24G325'; s.device.modelId = 'MacBookPro16,1'; s.security.xprotectFileDate = '2026-12-01T10:00:00Z';
    })), []],
    // Mac review 3: one thing left.
    ['finding: windows 11 with one thing left', one(mutate(WIN11(wPost, true), (s) => { s.security.guestEnabled = true; })), []],
    // Mac review 4: part of the update check failed and nothing was found.
    ['finding: mac Homebrew answered, its app list did not, nothing found', one(m((s) => {
      macOn(s); s.software.appUpdates = { tool: 'homebrew', checked: true, reason: null, list: [], detail: 'Homebrew\'s public app list could not be downloaded, so only Homebrew\'s programs were checked' };
    })), []],
    // Mac review 5: Office 2011's Word beside a current Word.
    ['finding: mac Word 2011 beside a current Word with an update', one(m((s) => {
      macOn(s); addProgram(s, true, 'Microsoft Word', '14.7.7', false); addProgram(s, true, 'Microsoft Word', '16.80');
    })), []],
    ['finding: mac Word 2011 beside Word 2016', one(m((s) => { macOn(s); addProgram(s, true, 'Microsoft Word', '14.7.7', false); addProgram(s, true, 'Microsoft Word', '16.16.27', false); })), []],
    // Mac: Homebrew's command-line tools have no menu.
    ['finding: mac Homebrew command-line tools with updates', one(m((s) => {
      macOn(s); addProgram(s, true, 'Pages', '14.0', false);
      s.software.appUpdates.list.push({ name: 'wget', id: 'wget', version: '1.21.4', available: '1.24.5', kind: 'formula' }, { name: 'node', id: 'node', version: '20.1.0', available: '22.2.0', kind: 'formula' });
    })), []]
  ];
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
    // A retired program that winget still lists with a newer version: only under old programs.
    ['windows: old Teams installer and Office 2021 retired, winget lists the Teams installer', [check(wPost.collectedAt, mutate(wPost, (s) => {
      s.software.apps.push({ name: 'Teams Machine-Wide Installer', version: '1.7.0.1864', publisher: 'Microsoft Corporation', icon: null }, { name: 'Microsoft Office Home and Business 2021 - en-us', version: '16.0.14332.20145', publisher: 'Microsoft Corporation', icon: null });
      s.software.appUpdates.list.push({ name: 'Teams Machine-Wide Installer', id: 'Microsoft.Teams.Classic', version: '1.7.0.1864', available: '1.8.0.1000' });
    }))], []],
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
    // macOS 10.12's awk once turned an empty proxy into " "; Guard & Guide itself on the Mac, signed and
    // not; a Time Machine date macOS would not let the check read.
    ['mac: blank proxy values, Guard & Guide itself (signed, and an unsigned copy), Time Machine date hidden', [check(mPost.collectedAt, mutate(mPost, (s) => {
      s.network = { proxy: { enabled: false, server: ' ', autoConfigUrl: ' ' }, hosts: { total: 0, entries: [] } };
      s.software.apps = s.software.apps.concat([{ name: 'Guard & Guide', version: '2.8.4', bundleId: 'com.qac.macupdater', signer: 'Developer ID Application: Example Maker (ABCDE12345)', location: null },
        { name: 'QAC Mac Guardian', version: '1.0.2', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null }]);
      s.backup = { timeMachine: { destinations: 1, latest: null, dateUnreadable: true }, iCloudSignedIn: false };
    }))], []]
  );
  findingScenarios().forEach((c) => list.push(c));
  kbScenarios().forEach((c) => list.push(c));
  fixtures().forEach(([name, scan]) => list.push(['fixture ' + name, [check(scan.collectedAt || '2026-12-10T12:00:00Z', scan)], []]));
  return list;
}
// The scenarios also run with the input as the Windows app reads it: JavaScriptSerializer's own
// types (Dictionary, Int32 and Decimal numbers), not the port's Q-FromJson ones.
const RAW_CASES = ['check, update, check (windows 10)', 'windows: some websites and extensions are kept, by choice', 'mac check, update, check', 'windows 10 with extended security updates',
  'a problem appears between two checks', 'windows 11 readiness: newest result by release, TPM turned off',
  'defender in use: tamper protection off, unwanted apps not blocked, smartscreen off', 'mac 10.15, up to date for two months, Homebrew answered late',
  'finding: a second drive warns, a third is worn, a USB drive is left out',
  'finding: encrypted when Windows was set up, never turned on (Home, then Pro)', 'finding: update runs with every kind of step'];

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
  assert.equal(m.history[0].summary, m.counts.fail + ' to fix, ' + m.counts.warn + ' to look at (after an update)');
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
  // The check after a run that did nothing is not "after an update", nor when a choice was saved with that run later.
  const after = (steps, programs) => {
    const x = Engine.reportModel([check('2026-12-10T16:00:00Z', w), check('2026-12-10T16:20:00Z', w)], [{ startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T16:13:00Z', steps, programs }]);
    assert.equal(/ \(after an update\)$/.test(x.history[0].summary), x.changes.afterUpdate);
    return x.changes.afterUpdate;
  };
  const point = (state) => ({ key: 'restore-point', state, message: '' });
  const zoom = (action, result) => ({ name: 'Zoom Workplace', action, result });
  assert.deepEqual([after([point('failed')], [zoom('update', 'skipped')]), after([point('done')], [zoom('update', 'skipped'), zoom('ignore', 'done')]), after([point('failed')], [zoom('keep', 'done')])], [false, false, false]);
  assert.deepEqual([after([point('done')], [zoom('update', 'failed')]), after([point('done')], [zoom('remove', 'done')]), after([{ key: 'macos-updates', state: 'started', message: '' }], [])], [true, true, true]);
});

test('JS report model: History says what each update run did and what it left', () => {
  const a = sample('windows10-pre.json');
  const b = sample('windows10-post.json');
  for (const [steps, programs, words, updated] of RUN_WORDS) {
    const m = Engine.reportModel([check(a.collectedAt, a), check(b.collectedAt, b)], [runOf(steps, programs)]);
    assert.equal(m.history.find((h) => h.kind === 'update').summary, words);
    assert.deepEqual(m.changes.updated, updated, words);
  }
});

test('JS report model: the condition and the headline follow the grade, never only what is left', () => {
  const HEAD = {
    A: ['Your computer is in great shape', 'Your computer is in great shape: a few things can make it even better'],
    B: ['Your computer is in good shape', 'Your computer is in good shape: a few things can make it better'],
    C: ['Your computer is in fair shape: a few things need attention', 'Your computer is in fair shape: a few things need attention'],
    D: ['Your computer needs a few important fixes', 'Your computer needs a few important fixes'],
    F: ['Your computer needs a few important fixes', 'Your computer needs a few important fixes']
  };
  // With exactly one thing left: said as one.
  const ONE = {
    A: 'Your computer is in great shape: one thing can make it even better', B: 'Your computer is in good shape: one thing can make it better',
    C: 'Your computer is in fair shape: one thing needs attention', D: 'Your computer needs one important fix', F: 'Your computer needs one important fix'
  };
  const COND = { A: 'good', B: 'good', C: 'fair', D: 'poor', F: 'poor' };
  const seen = new Set();
  for (const [name, checks, updates] of scenarios()) {
    const m = Engine.reportModel(checks, updates);
    if (!/^[A-F]$/.test(m.grade || '')) continue;
    const n = m.counts.warn + m.counts.fail;
    const left = n > 0;
    seen.add(m.grade + (n === 1 ? '1' : left ? '+' : ''));
    assert.equal(m.condition, COND[m.grade], name + ': condition for grade ' + m.grade);
    assert.equal(m.headline, n === 1 ? ONE[m.grade] : HEAD[m.grade][left ? 1 : 0], name + ': headline for grade ' + m.grade + (n === 1 ? ' with one thing left' : left ? ' with something left' : ''));
  }
  for (const want of ['A', 'A1', 'A+', 'B+', 'C+', 'F+']) assert.ok(seen.has(want), want + ' is among the scenarios: ' + [...seen].join(' '));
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
  // Chosen before there was any update run: left alone at once, and not a run in History.
  const early = Engine.reportModel([check(w.collectedAt, w)], { version: 1, runs: [CHOICES] });
  assert.deepEqual(early.programs.leftAlone, ['uTorrent']);
  assert.deepEqual(early.history.map((h) => h.kind), ['check']);
  // Only choices, saved like a run: no update ran.
  const pair = [check(sample('windows10-pre.json').collectedAt, sample('windows10-pre.json')), check(w.collectedAt, w)];
  const only = Engine.reportModel(pair, [ONLY_CHOICES]);
  assert.deepEqual([only.programs.leftAlone, only.changes.afterUpdate, only.history.map((h) => h.kind)], [['uTorrent'], false, ['check', 'check']]);
  assert.doesNotMatch(only.history[0].summary, /after an update/);
  // A choice made on the last check's report counts from that check on, also once an update ran after it; the check before it stays as it was.
  const last = Engine.reportModel(pair, { version: 1, runs: LATER_CHOICES(w) });
  assert.deepEqual([last.programs.leftAlone, last.history.map((h) => h.kind)], [['uTorrent'], ['update', 'check', 'check']]);
  assert.deepEqual(last.history[2], Engine.reportModel(pair, []).history[1]);
});

// Runs a program without blocking, so several can run at once; resolves to what spawnSync returns.
const run = (cmd, args, opts) => new Promise((resolve) => {
  const child = spawn(cmd, args, Object.assign({ windowsHide: true }, opts));
  const out = [], err = [];
  child.stdout.on('data', (d) => out.push(d));
  child.stderr.on('data', (d) => err.push(d));
  child.on('error', (e) => resolve({ status: null, stdout: '', stderr: String(e) }));
  child.on('close', (status) => resolve({ status, stdout: Buffer.concat(out).toString('utf8'), stderr: Buffer.concat(err).toString('utf8') }));
});

test('PowerShell model equals the JavaScript model on every scenario', { skip: PS ? false : 'needs Windows PowerShell 5.1, which the app runs on' }, async (t) => {
  const cases = scenarios();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-model-'));
  try {
    // The scenarios are shared out over a few PowerShell processes that run at once (the slowest
    // part of the suite when one process made them all); each makes every model for its share.
    const parts = Math.max(1, Math.min(4, Math.ceil(cases.length / 8)));
    const shares = [];
    for (let p = 0; p < parts; p++) shares.push(cases.filter((_, i) => i % parts === p));
    const scriptFor = (p) => {
    const input = path.join(tmp, 'cases-' + p + '.json');
    fs.writeFileSync(input, JSON.stringify(shares[p].map(([name, checks, updates, opts]) => ({ name, checks, updates, opts: opts || null }))));
    const script = path.join(tmp, 'run-' + p + '.ps1');
    fs.writeFileSync(script, [
      '$ErrorActionPreference = "Stop"',
      '. ' + JSON.stringify(PS_FILE).replace(/^"|"$/g, "'"),
      '$cases = Q-FromJson ([System.IO.File]::ReadAllText(' + JSON.stringify(input).replace(/^"|"$/g, "'") + ', [System.Text.Encoding]::UTF8))',
      '$out = New-Object System.Collections.ArrayList',
      '$null = Get-QacReportModel -Checks $cases[3]["checks"] -Updates $cases[3]["updates"]   # warm-up: the first call compiles the regular expressions',
      // The processor time of the thread that makes each model (not the time on the clock, which the
      // other tests running at the same time stretch, nor .NET's own memory clean-up threads): what the
      // model itself costs.
      'function CpuMs { $id = [AppDomain]::GetCurrentThreadId(); foreach ($th in [System.Diagnostics.Process]::GetCurrentProcess().Threads) { if ($th.Id -eq $id) { return $th.TotalProcessorTime.TotalMilliseconds } }; throw "no thread $id" }',
      'foreach ($c in $cases) { $t0 = CpuMs; $m = Get-QacReportModel -Checks $c["checks"] -Updates $c["updates"] -Options $c["opts"]; [void]$out.Add([ordered]@{ name = $c["name"]; ms = [math]::Round((CpuMs) - $t0); model = $m }) }',
      // As the app reads its files (QacCommon.ps1 Read-QacJsonFile): JavaScriptSerializer's own types.
      '$ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue; $ser.RecursionLimit = 200',
      '$rawNames = @(' + RAW_CASES.map((n) => "'" + n.replace(/'/g, "''") + "'").join(', ') + ')',
      '$raw = New-Object System.Collections.ArrayList',
      'foreach ($c in $ser.DeserializeObject([System.IO.File]::ReadAllText(' + JSON.stringify(input).replace(/^"|"$/g, "'") + ', [System.Text.Encoding]::UTF8))) { if ($rawNames -contains $c["name"]) { [void]$raw.Add([ordered]@{ name = $c["name"]; model = (Get-QacReportModel -Checks $c["checks"] -Updates $c["updates"] -Options $c["opts"]) }) } }',
      // On a Turkish Windows "I" lower-cases to a dotless i; the model must not change (regular expressions made afresh).
      '[System.Threading.Thread]::CurrentThread.CurrentCulture = New-Object System.Globalization.CultureInfo "tr-TR"',
      '$RxCache.Clear(); $QacRxs.Clear(); $BrRxCache.Clear(); $QacRepCache.Clear()',
      '$turkish = New-Object System.Collections.ArrayList',
      'foreach ($c in $cases) { if ($c["name"] -like "turkish*" -or $rawNames -contains $c["name"]) { [void]$turkish.Add([ordered]@{ name = $c["name"]; model = (Get-QacReportModel -Checks $c["checks"] -Updates $c["updates"] -Options $c["opts"]) }) } }',
      '[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture',
      '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8',
      '[Console]::Out.Write((Q-JsonText ([ordered]@{ cases = $out.ToArray(); raw = $raw.ToArray(); turkish = $turkish.ToArray() })))'
    ].join('\r\n'));
    return script;
    };
    const results = await Promise.all(shares.map((_, p) => run(PS, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', scriptFor(p)])));
    const all = { cases: [], raw: [], turkish: [] };
    for (const r of results) {
      assert.equal(r.status, 0, 'PowerShell failed: ' + (r.stderr || '').slice(0, 2000));
      const one = JSON.parse(r.stdout);
      all.cases.push(...one.cases);
      all.raw.push(...one.raw);
      all.turkish.push(...one.turkish);
    }
    // Back in the scenarios' own order.
    const order = new Map(cases.map((c, i) => [c[0], i]));
    all.cases.sort((a, b) => order.get(a.name) - order.get(b.name));
    const got = all.cases;
    assert.equal(got.length, cases.length);
    assert.deepEqual(got.map((g) => g.name), cases.map((c) => c[0]));
    const bad = [];
    let slowest = 0, slowName = '';
    cases.forEach(([name, checks, updates, opts], i) => {
      const want = asJson(Engine.reportModel(checks, updates, opts));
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
        const d = firstDiff(asJson(Engine.reportModel(...named(x.name).slice(1))), x.model);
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

test('engine: a blank proxy is no proxy, Guard & Guide itself is listed like any other app, a hidden Time Machine date is unknown', () => {
  const s = JSON.parse(JSON.stringify(sample('mac-2011-post.json')));
  s.network = { proxy: { enabled: false, server: ' ', autoConfigUrl: ' \t' }, hosts: { total: 0, entries: [] } };
  s.software.apps = s.software.apps.concat([{ name: 'Guard & Guide', version: '2.8.4', bundleId: 'com.qac.macupdater', signer: 'Developer ID Application: Example Maker (ABCDE12345)', location: null },
    { name: 'QAC Mac Guardian', version: '1.0.2', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null }]);
  s.backup = { timeMachine: { destinations: 1, latest: null, dateUnreadable: true }, iCloudSignedIn: false };
  const by = (id) => Engine.checks(Engine.prepare(s), new Date(s.collectedAt)).find((c) => c.id === id);
  assert.notEqual(by('web-redirect').status, 'warn', 'a proxy of only spaces is no proxy: ' + by('web-redirect').value);
  assert.doesNotMatch(String(by('web-redirect').value), /proxy/);
  const unusual = String(by('unusual-apps').value);
  assert.doesNotMatch(unusual, /Guard & Guide/, 'signed, as every release is');
  assert.match(unusual, /QAC Mac Guardian/, 'a copy that is not signed is listed: no exception for this app');
  assert.deepEqual([by('backup').status, by('backup').value], ['unknown', 'Time Machine is set up; macOS did not let the check read when it last backed up']);
  // Switched on without an address: nothing is redirected.
  s.network.proxy = { enabled: true, server: null, autoConfigUrl: null };
  assert.equal(by('web-redirect').status, 'pass', by('web-redirect').value);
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
  assert.doesNotMatch(byId(m.attention, 'os-support').explain, /still sends/, 'the explanation does not say the opposite');
  // Safari and Chrome that macOS 10.12 can no longer update: not "out of date" (there is no update).
  assert.equal(byId(m.attention, 'browsers').title, 'Web browsers can no longer be updated');
  assert.equal(byId(m.attention, 'firewall').title, 'Firewall is off');
  const ck = Engine.checks(Engine.prepare(mac), new Date(mac.collectedAt));
  for (const a of m.attention) {
    const k = ck.find((x) => x.id === a.id);
    const p = (k.words && KB.qacProblems[a.id + '/' + k.words]) || (k.variant && KB.qacProblems[a.id + '/' + k.variant]) || KB.qacProblems[a.id];
    assert.ok(p, 'no problem heading for ' + a.id);
    assert.equal(a.title, typeof p === 'string' ? p : p[a.status], a.id);
  }
  const items = m.sections.flatMap((s) => s.items);
  for (const k of items.filter((x) => x.status === 'pass')) assert.equal(k.title, ck.find((x) => x.id === k.id).title, 'a fine check keeps its name: ' + k.id);
  const w = sample('windows10-pre.json');
  const mw = Engine.reportModel([check(w.collectedAt, w)], []);
  assert.equal(byId(mw.attention, 'updates-auto').title, 'Automatic updates are off');
  assert.equal(byId(mw.attention, 'browsers').title, 'A web browser is out of date');
  // Every heading belongs to a real check (and "id/variant" to a variant the engine sets).
  const ids = new Set(items.concat(mw.sections.flatMap((s) => s.items)).map((x) => x.id));
  const src = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'app', 'engine.js'), 'utf8');
  for (const key of Object.keys(KB.qacProblems).concat(Object.keys(KB.qacActions))) {
    const [id, variant] = key.split('/');
    assert.doesNotMatch(JSON.stringify(KB.qacActions[key] || ''), /the updater/i, 'nothing in the apps has that name: ' + key);
    assert.ok(ids.has(id) || src.includes("add('" + id + "'"), 'names an unknown check: ' + key);
    // "id/words": words the engine sets itself, or a variant it sets with a suffix it adds ("frozen-last").
    const suffix = /^(\w+)-(last|manual)$/.exec(variant || '');
    if (variant) {
      assert.ok(src.includes("variant = '" + variant + "'") || src.includes("words = '" + variant + "'") ||
        (suffix && src.includes("variant = '" + suffix[1] + "'") && src.includes("'-" + suffix[2] + "'")), 'names a variant the engine never sets: ' + key);
    }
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
  assert.ok(!m.changes.newProblems.includes('Automatic sign-in'));
  // Going back the other way: what was fixed keeps the check's name.
  const back = Engine.reportModel([check(after.collectedAt, after), check('2026-12-21T10:00:00Z', mutate(before, (s) => { s.collectedAt = '2026-12-21T10:00:00Z'; }))], []);
  assert.ok(back.changes.fixed.includes('Automatic sign-in'), JSON.stringify(back.changes.fixed));
});

test('QAC model: a check is compared with the one before it of the same computer', () => {
  const on = (day, key) => check('2026-12-' + day + 'T10:00:00Z', wPostWith((s) => { s.collectedAt = '2026-12-' + day + 'T10:00:00Z'; if (key) s.device.key = key; }));
  const from = (...checks) => { const m = Engine.reportModel(checks, []); assert.equal(m.history.length, checks.length, 'History keeps them all'); return m.changes && m.changes.from; };
  assert.equal(from(on(11, 'pc-1'), on(12, 'pc-2'), on(13, 'pc-1')), '2026-12-11T10:00:00Z');
  assert.equal(from(on(12, 'pc-2'), on(13, 'pc-1')), null, 'nothing to compare with');
  // Older checks did not save which computer they are of.
  assert.equal(from(on(11), on(12, 'pc-2'), on(13, 'pc-1')), '2026-12-11T10:00:00Z');
  assert.equal(from(on(11, 'pc-1'), on(12)), '2026-12-11T10:00:00Z');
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
  assert.equal(item(w, 'reboot').detail, 'Windows is waiting for a restart to finish installing updates');
  assert.equal(item(w, 'activation').detail, 'Windows reports that it is not activated');
  // Fine checks keep their answer, and the check's own words stay in its value.
  assert.equal(item(one(sample('windows10-post.json')), 'storage-type').status, 'warn');
  assert.match(Engine.checks(Engine.prepare(scans[1]), new Date(scans[1].collectedAt)).find((k) => k.id === 'storage-type').value, /^No, /);
});

test('QAC model: a TPM turned off on a processor Windows 11 supports is in "what needs attention" with the step', () => {
  const byId = (list, id) => list.find((x) => x.id === id);
  const off = one(mutate(sample('windows10-pre.json'), (s) => { s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.security.tpm = { present: false }; s.win11.indicators = []; }));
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
  // Windows' own check says the processor is not supported (as os-latest says): not "turned off" either.
  const red = one(mutate(sample('windows10-pre.json'), (s) => { s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.security.tpm = { present: false }; }));
  assert.ok(!byId(red.attention, 'tpm'));
  assert.doesNotMatch(item(red, 'os-latest').detail, /turned off/);
  // Legacy BIOS: the same "do not change the startup settings yourself" as Secure Boot.
  const legacy = one(mutate(sample('windows10-pre.json'), (s) => { s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.security.tpm = { present: false }; s.win11.indicators = []; s.device.firmwareMode = 'Legacy BIOS'; s.security.secureBoot = false; }));
  assert.match(byId(legacy.attention, 'tpm').action, /Do not change its startup settings yourself/);
  assert.match(byId(legacy.attention, 'secure-boot').action, /Do not change its startup settings yourself/);
});

test('QAC model: Mac update steps fit the macOS version (App Store on 10.13 and older, Software Update after)', () => {
  // A 2018 Mac left on 10.13: its newer macOS (Sequoia) still gets fixes, so os-latest is something to do.
  const old = one(macWith((s) => { s.os.version = '10.13.6'; s.os.build = '17G14042'; s.device.modelId = 'MacBookPro15,1'; }));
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
  // The last macOS for this Mac, while it still gets fixes: when to replace the Mac, not "move to a version".
  const soon = one(macWith((s) => { s.device.modelId = 'MacBookAir8,1'; s.os.version = '14.8.10'; s.os.build = '23J800'; }));
  assert.equal(item(soon, 'os-support').title, 'System stops getting security fixes soon');
  assert.match(item(soon, 'os-support').action, /^Apple has no newer macOS for this Mac\. Plan to replace it around the date shown/);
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
  // A long-term Windows 10 (LTSC) near its end: Windows Update does not offer it Windows 11.
  const ltsc = one(wPostWith((s) => {
    Object.assign(s.os, { name: 'Windows 10 Enterprise LTSC', edition: 'EnterpriseS', build: 19044, displayVersion: '21H2' });
    s.device.cpu = 'Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz'; s.win11.indicators = [];
  }));
  assert.match(item(ltsc, 'os-latest').action, /^Windows Update does not offer Windows 11 on this long-term version/);
  // Windows 10 on extended security updates: not "soon".
  const esu = one(sample('windows10-post.json'));
  assert.equal(item(esu, 'os-support').title, 'System only gets extended security fixes');
  // Not on them yet: how to sign up, with the day they end as the rules have it.
  const pre = one(sample('windows10-pre.json'));
  assert.equal(item(pre, 'os-support').variant, 'enroll');
  assert.match(item(pre, 'os-support').action, /then Enroll now/);
  assert.match(item(pre, 'os-support').action, /If your work or school looks after this PC, ask them instead\.$/, 'Microsoft does not offer it there');
  const end = new Date(KB.windows.find((r) => r.build === 19045).esuEnd + 'T12:00:00Z');
  assert.ok(item(pre, 'os-support').action.includes(end.toLocaleDateString('en-US', { year: 'numeric', month: 'long', day: 'numeric', timeZone: 'UTC' })), item(pre, 'os-support').action);
  // Antivirus on but out of date: not "turn on"; Defender's own steps for Defender.
  assert.match(item(pre, 'antivirus').action, /^Let your virus protection update/);
  const def = one(wPostWith((s) => { s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true }]; s.security.defender = { antivirusEnabled: true, realtime: true, signatureAgeDays: 30 }; }));
  assert.match(item(def, 'antivirus').action, /Protection updates/);
  // No updates for a long time, or only told about them: where in this app to get them.
  assert.match(item(pre, 'updates-recent').action, /^Open Updates in this app and press Start/);
  // On extended updates, none for months and none waiting: the updater finds nothing, so check the sign-up.
  const lapsed = one(wPostWith((s) => { s.updates.lastInstalled = '2026-09-01T10:00:00Z'; }));
  assert.match(item(lapsed, 'updates-recent').action, /Check that it is still signed up: Start, then Settings, then Update & Security, then Windows Update\./);
  assert.match(item(one(wPostWith((s) => { s.updates.notificationLevel = 2; })), 'updates-auto').action, /^Windows waits for you to install each update/);
  // Automatic sign-in with the password stored: the real steps, and the stored password named.
  const al = one(wPostWith((s) => { s.security.autoLogin = { enabled: true, storedPassword: true }; }));
  assert.match(item(al, 'auto-login').action, /netplwiz/);
  assert.match(item(al, 'auto-login').action, /saved where other programs can read it/);
  assert.match(one(wPostWith((s) => { s.security.guestEnabled = true; })).attention.find((a) => a.id === 'guest').action, /Account is disabled/);
  // File History that shows no new copies: see that it still runs, not "set up a backup".
  const fh = one(wPostWith((s) => { s.backup = { fileHistoryConfigured: true, fileHistoryOn: true, fileHistoryLast: '2026-03-04T10:00:00Z' }; }));
  assert.match(item(fh, 'backup').action, /^Check that File History is still saving your files/);
  // WEP has a password: not "not protected"; and someone else's Wi-Fi gets advice too.
  const wep = one(wPostWith((s) => { s.network.wifi.security = 'WEP'; }));
  assert.equal(item(wep, 'wifi-security').title, 'Wi-Fi protection is easy to break');
  assert.match(item(wep, 'wifi-security').action, /not your own Wi-Fi/);
});

test('QAC model: Mac program updates are described without the tool names (Homebrew)', () => {
  const m = one(macWith((s) => { s.software.appUpdates = { tool: 'index', checked: true, list: [], detail: 'Homebrew did not answer in time' }; }));
  // Some programs were not checked: not "all up to date".
  assert.equal(item(m, 'app-updates').detail, 'No updates found. Some programs could not be checked.');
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
  // Encrypted but never turned on: the same extra step. Really paused: Windows Home has no Manage BitLocker page.
  const home = (protectors) => one(wPostWith((s) => { s.security.encryption = { enabled: false, status: 'FullyEncrypted', protection: 'Off', protectors }; })).optional;
  assert.deepEqual(home([]).map((o) => [o.detail, o.action]), [['Not turned on yet (encrypted, but not protecting)', m.optional[0].action]]);
  assert.match(home(['Tpm'])[0].action, /On Windows Home, look in Settings, .*Device encryption\.$/);
});
// ---- one owner per program, advice that fits, and no item contradicting another

// Whether an item's detail names one of these (a whole name, not part of a longer word).
const escRx = (t) => String(t).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const namesAny = (item, list) => list.some((n) => n && new RegExp('(^|[^a-z0-9])' + escRx(n) + '([^a-z0-9]|$)', 'i').test(item.detail));
const REMOVE_WORDS = /uninstall|Trash|remove/i;
const UPDATE_FIRST = /^Update /;
// The item a KB program belongs under. In the program review the KB's unwanted programs come first,
// then the patterns of KB.appFlags, so a name both match is an unwanted program.
function ownerOf(p) {
  if (p.list === 'oldSoftware') return 'old-software';
  if (p.list === 'remoteTools') return 'remote-tools';
  if (p.list === 'pups' || KB.pups.some((d) => new RegExp(d[1], 'i').test(p.name))) return 'pups';
  return p.verdict === 'remove' ? 'pups' : 'unusual-apps';
}
function programAdvice(a, p) {
  if (p.list === 'oldSoftware' && p.def.update) {
    return UPDATE_FIRST.test(a.action) && !REMOVE_WORDS.test(a.action) && a.variant === 'update' ? '' : 'an update fixes it, but the advice is: ' + a.action;
  }
  if (p.list === 'oldSoftware' && p.def.keep) return a.variant === '' && !UPDATE_FIRST.test(a.action) && !REMOVE_WORDS.test(a.action) ? '' : 'it still works, but the advice is: ' + a.action;
  if (p.list === 'oldSoftware') return !UPDATE_FIRST.test(a.action) && a.variant === '' ? '' : 'it gets no more fixes, but the advice is: ' + a.action;
  return REMOVE_WORDS.test(a.action) && !UPDATE_FIRST.test(a.action) ? '' : 'the advice does not fit: ' + a.action;
}
function browserAdvice(a) {
  if (/no longer updated/.test(a.detail)) return a.variant === 'frozen' && /can no longer be updated/.test(a.title) && /no longer updated/.test(a.action) ? '' : 'cannot be updated, but: ' + a.title + ' / ' + a.action;
  return a.variant === '' && /^Update your web browser/.test(a.action) && !/can no longer/.test(a.title) ? '' : 'has an update, but: ' + a.title + ' / ' + a.action;
}

test('KB: every program the KB names has a sample installed name its own pattern finds', () => {
  for (const p of kbPrograms()) {
    if (p.list === 'oldSoftware') assert.ok(OLD_SAMPLE[p.label], 'add a sample to OLD_SAMPLE for ' + p.label);
    assert.match(p.name, new RegExp(p.re, 'i'), p.list + ' ' + p.label + ': add a sample name to KB_SAMPLE');
    if (p.def && p.def.minVersion) assert.ok(cmpVersion(p.version, p.def.minVersion) < 0, p.label + ': the sample version must be older than ' + p.def.minVersion);
  }
  // Old versions that an update fixes say so in their name, as the advice for a mix of both points at them.
  for (const d of KB.oldSoftware) assert.equal(/\(old version\)$/.test(d.name), !!d.update, d.name);
});

test('KB: no two lists name the same program, nor a web browser (each program has one report item)', () => {
  // KB.pups and the patterns of KB.appFlags are one review: the first that
  // matches names the program (the KB-wide test below shows it is named once). Any other pair of
  // lists naming one program would put it under two items.
  const ROUTE = { oldSoftware: 'old', remoteTools: 'remote', pups: 'review', appFlags: 'review', browser: 'browser' };
  const progs = kbPrograms();
  const samples = progs.concat(BROWSERS.map((b) => ({ list: 'browser', label: b[0], name: b[0] })));
  const overlaps = [];
  for (const p of samples) {
    for (const q of progs) {
      if (q === p || ROUTE[q.list] === ROUTE[p.list] || (q.platform && p.platform && q.platform !== p.platform)) continue;
      for (const n of uniqList([p.name, p.label])) if (new RegExp(q.re, 'i').test(n)) overlaps.push(p.list + ' "' + n + '" is also ' + q.list + ' ' + q.label);
    }
  }
  assert.deepEqual(overlaps, []);
});
function uniqList(a) { return a.filter((x, i) => a.indexOf(x) === i); }

test('KB-wide: every program the KB names, also listed with a newer version, is named under exactly one item, with advice that fits', () => {
  const bad = [];
  const one = (what, scan, names, want, fits) => {
    const m = Engine.reportModel([check(scan.collectedAt, scan)], []);
    const hits = m.attention.filter((a) => namesAny(a, names));
    if (hits.length !== 1) return bad.push(what + ': named under ' + (hits.map((a) => a.id).join(' and ') || 'nothing'));
    if (hits[0].id !== want) bad.push(what + ': under ' + hits[0].id + ', not ' + want);
    const why = fits(hits[0]);
    if (why) bad.push(what + ': ' + why);
    return hits[0];
  };
  for (const p of kbPrograms()) {
    for (const mac of [false, true]) {
      if (p.platform && p.platform !== (mac ? 'macos' : 'windows')) continue;
      const where = p.list + ' ' + p.label + (mac ? ' (Mac)' : ' (Windows)');
      one(where, bareScan(mac, (s) => addProgram(s, mac, p.name, p.version)), [p.name, p.label], ownerOf(p), (a) => programAdvice(a, p));
      // The same with the KB's "update" the other way round: the advice follows it.
      if (p.def) {
        p.def.update = !p.def.update;
        try { one(where + ' with update ' + p.def.update, bareScan(mac, (s) => addProgram(s, mac, p.name, p.version)), [p.name, p.label], 'old-software', (a) => programAdvice(a, p)); }
        finally { p.def.update = !p.def.update; }
      }
    }
  }
  // Each web browser: up to date (with a newer version listed), out of date, and on a system where it can no longer be updated.
  const seen = new Set();
  for (const mac of [false, true]) {
    for (const b of BROWSERS) {
      for (const [kind, version] of [['current', '999.0'], ['out of date', '1.0'], ['old system', b[0] === 'Mozilla Firefox' ? '100.0' : mac ? '116.0.5845.187' : '109.0.5414.120']]) {
        const scan = bareScan(mac, (s) => { if (kind !== 'old system') { if (mac) MAC_NEW(s); } else if (!mac) WIN7(s); addBrowser(s, mac, b, version); });
        const a = one(b[0] + ' ' + kind + (mac ? ' (Mac)' : ' (Windows)'), scan, [b[0], browserShortName(b[0])], 'browsers', browserAdvice);
        if (a && typeof a === 'object') seen.add((/no longer updated/.test(a.detail) ? 'frozen' : /update available/.test(a.detail) ? 'update' : 'old') + (mac ? ' mac' : ' windows'));
      }
    }
  }
  assert.deepEqual(bad, []);
  for (const want of ['frozen mac', 'frozen windows', 'update mac', 'update windows', 'old mac', 'old windows']) assert.ok(seen.has(want), want + ': ' + [...seen].join(', '));
});

// The update-list entries named under "Program updates" that another item names too.
function sharedPrograms(m, scan) {
  const at = (id) => m.attention.find((a) => a.id === id);
  const upd = at('app-updates');
  const u = scan.software && scan.software.appUpdates;
  if (!upd || !u || !Array.isArray(u.list)) return [];
  const out = [];
  for (const x of u.list.filter((e) => e && e.name && namesAny(upd, [e.name]))) {
    const key = String(x.name).replace(/\s*\(.*?\)\s*/g, ' ').trim();
    for (const id of ['pups', 'unusual-apps', 'remote-tools']) { const a = at(id); if (a && namesAny(a, [x.name, key])) out.push(x.name + ' under ' + id); }
    const rt = at('remote-tools');
    if (rt) KB.remoteTools.forEach((d) => { if (new RegExp(d[1], 'i').test(x.name) && namesAny(rt, [d[0]])) out.push(x.name + ' under remote-tools'); });
    const old = at('old-software');
    if (old) KB.oldSoftware.forEach((d) => { if (namesAny(old, [d.name]) && new RegExp(d.re, 'i').test(x.name) && !(d.minVersion && x.version && cmpVersion(x.version, d.minVersion) >= 0)) out.push(x.name + ' under old-software'); });
    const br = at('browsers');
    if (br) BROWSERS.forEach((b) => { if ((x.name.toLowerCase() === b[0].toLowerCase() || String(x.id).toLowerCase() === b[2].toLowerCase() || String(x.id).toLowerCase() === b[3]) && namesAny(br, [browserShortName(b[0])])) out.push(x.name + ' under browsers'); });
  }
  return out;
}
function cmpVersion(a, b) {
  const pa = String(a).split(/[^0-9]+/).filter(Boolean).map(Number);
  const pb = String(b).split(/[^0-9]+/).filter(Boolean).map(Number);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) if ((pa[i] || 0) !== (pb[i] || 0)) return (pa[i] || 0) < (pb[i] || 0) ? -1 : 1;
  return 0;
}
const RANK = { warn: 1, fail: 2 };

test('QAC model invariants on every scenario: one item per program, advice that fits, no item contradicting another', () => {
  const bad = [];
  const say = (name, text) => bad.push(name + ': ' + text);
  for (const [name, checks, updates] of scenarios()) {
    const m = Engine.reportModel(checks, updates);
    if (!m.sections.length) continue;
    const valid = checks.filter((c) => c && c.scan && !isNaN(Date.parse(c.at))).sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
    const scan = valid[valid.length - 1].scan;
    const items = m.sections.reduce((a, s) => a.concat(s.items), []);
    const it = (id) => items.find((x) => x.id === id);
    // What needs attention counts toward the score; the optional steps never do.
    m.attention.forEach((a) => { if (a.id === 'encryption') say(name, 'disk encryption needs attention, but is never scored'); });
    m.optional.forEach((o) => { if (o.id !== 'encryption') say(name, 'optional ' + o.id); });
    if (it('encryption') && /suspend/i.test(it('encryption').detail) && !m.optional.some((o) => o.id === 'encryption')) say(name, 'paused encryption is not offered as a step');
    // One item per program.
    sharedPrograms(m, scan).forEach((x) => say(name, x + ' and under app-updates'));
    // Advice that fits.
    const old = m.attention.find((a) => a.id === 'old-software');
    if (old && old.variant === 'update' && REMOVE_WORDS.test(old.action)) say(name, 'old versions an update fixes are told to be removed');
    if (old && old.variant === '' && UPDATE_FIRST.test(old.action)) say(name, 'retired programs are told to update');
    const br = it('browsers');
    if (br && br.variant === 'frozen' && /\((update available|out of date)\)/.test(br.detail)) say(name, 'browsers headed "can no longer be updated" while one can');
    if (br && /no longer updated/.test(br.detail) && /\((update available|out of date)\)/.test(br.detail) && br.variant !== 'mixed') say(name, 'browsers with both kinds are not "mixed"');
    if (br && br.variant === 'frozen' && m.heldDownBy.some((h) => /web browser is out of date/.test(h))) say(name, 'held down by "out of date" beside "can no longer be updated"');
    if (it('os-support') && it('os-support').variant === 'last' && m.attention.some((a) => a.id === 'os-latest')) say(name, 'told to install a newer macOS beside "no macOS that Apple supports"');
    const up = it('updates-pending');
    if (up && up.status === 'pass' && it('os-support') && it('os-support').status !== 'fail' && m.attention.some((a) => a.id === 'updates-recent' && /press Start/.test(a.action))) say(name, 'told to open Updates with nothing waiting');
    const au = it('app-updates');
    const listed = scan.software && scan.software.appUpdates && Array.isArray(scan.software.appUpdates.list) ? scan.software.appUpdates.list.filter((x) => x && x.name && KB.upgradeTools.ids.indexOf(x.id) < 0).length : 0;
    if (au && /^All up to date/.test(au.detail) && (/could not/i.test(au.detail) || listed > 0)) say(name, 'app-updates says all up to date: ' + au.detail);
    const tpm = m.attention.find((a) => a.id === 'tpm');
    const sb = it('secure-boot');
    if (tpm && sb && sb.variant === 'legacy' && !/Do not change its startup settings yourself/.test(tpm.action)) say(name, 'TPM advice changes the startup settings of a legacy BIOS PC');
    if (tpm && it('os-latest') && /processor/.test(it('os-latest').detail) && !/turned off/.test(it('os-latest').detail)) say(name, 'TPM "turned off" while Windows says the processor is not supported');
    const mp = m.attention.find((a) => a.id === 'mac-parts');
    if (mp && it('os-latest') && it('os-latest').status === 'pass' && /Install the newest macOS/.test(mp.action)) say(name, 'told to install the macOS it already has');
    const adm = it('admins');
    if (adm && /In use: [^.]*(never signed in|not recorded|no sign-in since)/.test(adm.detail)) say(name, 'admins "in use" that are not: ' + adm.detail);
    const bk = m.attention.find((a) => a.id === 'backup');
    if (bk && /^Time Machine/.test(bk.detail) && /^Set up Time Machine/.test(bk.action)) say(name, 'told to set up the Time Machine that is set up');
    const bat = m.attention.find((a) => a.id === 'battery');
    if (bat && /worn/.test(bat.title) && /(\d+)% of original capacity/.test(bat.detail) && Number(/(\d+)% of original/.exec(bat.detail)[1]) >= 80) say(name, 'battery "worn" at ' + bat.detail);
    ['reboot', 'activation'].forEach((id) => { const a = m.attention.find((x) => x.id === id); if (a && !a.detail) say(name, id + ' has no detail'); });
    const rs = it('remote-services');
    if (rs && /^Off \(/.test(rs.detail)) say(name, 'remote-services "Off (...)": ' + rs.detail);
    // Programs the virus protection is are known, not unusual.
    const ua = m.attention.find((a) => a.id === 'unusual-apps');
    if (ua && !scan.isMac) ((scan.security && scan.security.antivirus) || []).forEach((v) => { if (v && v.name && !/defender/i.test(v.name) && namesAny(ua, [v.name])) say(name, v.name + ' is the virus protection and an unusual program'); });
    // One thing left: the headline says one, not "a few".
    if (m.attention.length === 1 && /a few things|a few important fixes/.test(m.headline)) say(name, 'one thing left, headline: ' + m.headline);
    // A system that still gets fixes: a newer one is a note, not a problem (Windows and Mac alike).
    if (it('os-support') && it('os-support').status === 'pass' && it('os-latest') && RANK[it('os-latest').status]) say(name, 'a newer system is a problem while this one is supported');
    // Held down by "<product> no longer gets security fixes" beside a newer release of that product.
    const nv = it('os-latest') && /^Newer version available: (.+)$/.exec(it('os-latest').detail);
    if (nv) m.heldDownBy.forEach((h) => { const p = /^(.+?) (no longer gets|only gets extended|stops getting)/.exec(h); if (p && nv[1] !== p[1] && nv[1].indexOf(p[1] + ' ') === 0) say(name, 'held by "' + h + '" beside "' + it('os-latest').detail + '"'); });
    // "This system no longer gets updates" while a newer version is offered.
    if (it('updates-recent') && /this system no longer gets updates/.test(it('updates-recent').detail) && it('os-latest') && /^(Newer version available|Can upgrade to [^(]*$|Windows 11 (upgrade available|possible))/.test(it('os-latest').detail)) say(name, '"no longer gets updates" beside a newer version');
    // A Mac on its last macOS is never told to move to another, nor, once that gets no more fixes, to keep it up to date.
    const last = it('os-support') && it('os-support').variant === 'last' && (it('os-support').status === 'fail' ? /Move to a (newer macOS|version that still)|keep macOS up to date/i : /Move to a version that still/i);
    if (last) m.attention.forEach((a) => { if (last.test(a.action)) say(name, a.id + ' says to move to a newer macOS, which this Mac cannot run'); });
    // Paused automatic updates are not "turned off".
    const ua2 = m.attention.find((a) => a.id === 'updates-auto');
    if (ua2 && /^Paused until/.test(ua2.detail) && /back on/.test(ua2.action)) say(name, 'paused updates told to be turned back on');
    // A built-in administrator account can only be turned off.
    const ad2 = m.attention.find((a) => a.id === 'admins');
    if (ad2 && /Not used in over 6 months: [^.]*\(built-in/.test(ad2.detail) && !/cannot be removed/.test(ad2.action)) say(name, 'the built-in administrator is told to be removed');
    // Something not installed, only starting with the computer, is not told only to uninstall.
    ['pups', 'remote-tools'].forEach((id) => { const a = m.attention.find((x) => x.id === id); if (a && /not installed/.test(a.detail) && !/not installed|not in the Applications folder/.test(a.action)) say(name, id + ' not installed, told to uninstall'); });
    // A browser left as it is: never told to update it, and not a problem by itself.
    const br2 = it('browsers');
    if (br2 && /left as it is, by choice/.test(br2.detail) && !/\((update available|out of date|no longer updated)\)/.test(br2.detail) && br2.status !== 'pass') say(name, 'only browsers left as they are, but ' + br2.status);
    if (br2 && RANK[br2.status] && /left as it is, by choice/.test(br2.detail) && /^Update your web browser/.test(br2.action)) say(name, '"update your web browser" beside one left as it is');
    // A check that found nothing because part of it could not be done is not "fine".
    if (au && au.status === 'pass' && /could not|did not answer/i.test(au.detail)) say(name, 'app-updates fine though part of it could not be checked: ' + au.detail);
    if (it('encryption') && scan.security && scan.security.encryption && /decrypt/i.test(scan.security.encryption.status || '') && /^Encrypting/.test(it('encryption').detail)) say(name, 'decrypting called encrypting');
    // What changed: only real fixes; every new problem named; a lower score has a reason.
    if (m.changes && valid.length > 1) {
      const last = valid.findIndex((c) => c.at === m.changes.from);   // of the same computer
      const before = Engine.reportModel(valid.slice(0, last + 1), updates);
      const was = {};
      before.sections.forEach((s) => s.items.forEach((x) => { was[x.id] = x; }));
      const names = {};
      Engine.checks(Engine.prepare(scan), new Date(scan.collectedAt)).forEach((k) => { names[k.title] = k.id; });
      Engine.checks(Engine.prepare(valid[last].scan), new Date(valid[last].scan.collectedAt)).forEach((k) => { names[k.title] = k.id; });
      if (was['old-software']) names[was['old-software'].title] = 'old-software';
      m.changes.fixed.forEach((t) => {
        const id = names[t];
        if (!id) return say(name, 'fixed names no check: ' + t);
        if (!it(id) || it(id).status !== 'pass') say(name, 'fixed but now ' + (it(id) ? it(id).status : 'missing') + ': ' + t);
        if (!was[id] || !RANK[was[id].status]) say(name, 'fixed but was not a problem: ' + t);
        if (m.attention.some((a) => a.id === id) || m.optional.some((o) => o.id === id)) say(name, 'fixed and still listed: ' + t);
        if (it(id) && /left as (they are|it is), by choice/.test(it(id).detail)) say(name, 'fixed only by "Ignore": ' + t);
      });
      items.filter((x) => RANK[x.status] && !(was[x.id] && RANK[was[x.id].status])).forEach((x) => { if (m.changes.newProblems.indexOf(x.title) < 0) say(name, 'new problem not named: ' + x.title); });
      m.changes.newProblems.forEach((t) => { if (!m.attention.some((a) => a.title === t)) say(name, 'new problem not in attention: ' + t); });
      // Every change of the score has a named cause (never "Nothing changed" beside "Better by 3").
      const lists = ['fixed', 'newProblems', 'worse', 'better', 'leftAlone', 'notCounted', 'nowCounted'];
      lists.forEach((k) => { if (!Array.isArray(m.changes[k])) say(name, 'changes.' + k + ' is not a list'); });
      if (m.changes.scoreAfter !== m.changes.scoreBefore && !lists.some((k) => m.changes[k].length)) say(name, 'the score changed with no named cause');
      m.changes.worse.concat(m.changes.better).forEach((t) => { if (!m.attention.some((a) => a.title === t)) say(name, 'worse or better, but not in attention: ' + t); });
      m.changes.fixed.forEach((t) => { if (m.changes.notCounted.indexOf(t) >= 0 || m.changes.leftAlone.indexOf(t) >= 0) say(name, 'fixed and also not counted or left alone: ' + t); });
      if (m.changes.scoreAfter < m.changes.scoreBefore) {
        const worse = items.some((x) => (RANK[x.status] || 0) > ((was[x.id] && RANK[was[x.id].status]) || 0)) || Object.keys(was).some((id) => !it(id));
        if (!worse) say(name, 'the score went down with nothing worse');
      }
    }
  }
  assert.deepEqual(bad, []);
});

// One check per reviewed contradiction (each fails on the engine before these fixes).
test('QAC model: the reviewed contradictions are gone', () => {
  const cases = new Map(findingScenarios().map((c) => [c[0], c]));
  const model = (n) => { const c = cases.get(n); assert.ok(c, n); return Engine.reportModel(c[1], c[2]); };
  const item = (mm, id) => mm.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === id);
  const fails = [];
  const expect = (finding, ok) => { if (!ok) fails.push(finding); };
  let m;
  // Engine 1: every change of the score is named.
  m = model('finding: battery worn further (warn, then fail)');
  expect('engine 1: warn to fail is named as worse', m.changes && Array.isArray(m.changes.worse) && m.changes.worse.indexOf('Battery is worn') >= 0);
  m = model('finding: firewall could not be read the second time');
  expect('engine 1: pass to unknown is named as not counted', m.changes && Array.isArray(m.changes.notCounted) && m.changes.notCounted.indexOf('Firewall') >= 0);
  // Mac 8: a browser update that could not be looked for again is not fixed; one that was updated is.
  m = model('finding: mac browser update, then the update list could not be checked');
  expect('mac 8: not fixed when its update could not be looked for', m.changes.fixed.indexOf('Web browsers up to date') < 0 && (m.changes.notCounted || []).indexOf('Web browsers up to date') >= 0);
  m = model('finding: mac browser updated, then the update list could not be checked');
  expect('mac 8: fixed when its version moved on', m.changes.fixed.indexOf('Web browsers up to date') >= 0);
  // Brave: its own version against the one in Homebrew's list.
  const brave = cases.get('finding: mac Brave with an update in the list from Homebrew, then with that version')[1];
  m = Engine.reportModel(brave.slice(0, 1), []);
  expect('mac: Brave has an update: ' + item(m, 'browsers').detail, item(m, 'browsers').status === 'warn' && /update available/.test(item(m, 'browsers').detail));
  m = Engine.reportModel(brave, []);
  expect('mac: Brave is up to date: ' + item(m, 'browsers').detail, item(m, 'browsers').status === 'pass' && m.changes.fixed.indexOf('Web browsers up to date') >= 0);
  // A browser from before the last version for this system can still get that one, as the Mac's Updates page says.
  const behind = cases.get('finding: mac 10.15, browsers from before their last versions for it, then those')[1];
  m = Engine.reportModel(behind.slice(0, 1), []);
  expect('browsers: ' + item(m, 'browsers').detail, item(m, 'browsers').variant === 'mixed' && /^Update the browsers marked/.test(item(m, 'browsers').action) && item(m, 'browsers').detail === 'Safari 15.6 (no longer updated), Chrome 100.0.4896.60 (out of date), ' +
    'Edge 100.0.1185.36 (out of date), Brave 100.1.37.109 (out of date), Opera 96.0.4693.31 (no longer updated), Vivaldi 6.2.3105.58 (no longer updated)');
  m = Engine.reportModel(behind, []);
  expect('browsers: the last versions for it: ' + item(m, 'browsers').detail, item(m, 'browsers').variant === 'frozen' && m.changes.newProblems.length === 0);
  const ended = cases.get('finding: windows 7 after its last Firefox ended, browsers from before their last versions for it, then those')[1];
  m = Engine.reportModel(ended.slice(0, 1), []);
  expect('browsers: ' + item(m, 'browsers').detail, item(m, 'browsers').variant === '' && item(m, 'browsers').detail === 'Chrome 100.0.4896.60 (out of date), Firefox 102.0.1 (out of date)');
  m = Engine.reportModel(ended, []);
  expect('browsers: the last versions for it: ' + item(m, 'browsers').detail, item(m, 'browsers').variant === 'frozen');
  // Engine 3: the hold names the release (26H2 is offered); this version, not the system, gets no updates.
  m = model('finding: windows 11 24H2 after its support ended');
  expect('engine 3: held by the release', m.heldDownBy.indexOf('Windows 11 24H2 no longer gets security fixes') >= 0);
  expect('engine 3: this version no longer gets updates', /; this version no longer gets updates$/.test(item(m, 'updates-recent').detail));
  // Engine 4: no "newer macOS" for a Mac that cannot run one; XProtect not a second limit.
  m = model('finding: mac on its last macOS, browsers no longer updated, old XProtect');
  expect('engine 4: browsers advice fits', !/newer macOS/.test(item(m, 'browsers').action) && /cannot run one that still gets security fixes/.test(item(m, 'browsers').action));
  expect('engine 4: XProtect advice fits', item(m, 'antivirus').variant === 'last' && !/keep macOS up to date/i.test(item(m, 'antivirus').action));
  expect('engine 4: not held by "virus protection is out of date"', m.heldDownBy.indexOf('virus protection is out of date') < 0);
  m = model('finding: mac that can only move to a macOS without fixes, a browser no longer updated, old XProtect');
  expect('engine 4: a newer macOS, but none with fixes', /^Can upgrade to macOS Ventura/.test(item(m, 'os-latest').detail) && ['browsers', 'antivirus'].every((id) => /cannot run one that still gets security fixes/.test(item(m, id).action)));
  // Engine 5: paused updates.
  m = model('finding: windows updates paused');
  expect('engine 5: paused, resume advice', item(m, 'updates-auto').variant === 'paused' && /Resume updates/.test(item(m, 'updates-auto').action) && !/back on/.test(item(m, 'updates-auto').action));
  // Looking for updates failed: only a lost connection is said to be one, and no error code is shown.
  const failed = cases.get('finding: looking for updates failed, an error from the server, then no internet')[1];
  const looked = (checks) => item(Engine.reportModel(checks, []), 'updates-pending').detail;
  expect('updates: ' + looked(failed.slice(0, 1)), looked(failed.slice(0, 1)) === 'Not checked (Windows Update gave an error)');
  expect('updates: ' + looked(failed), looked(failed) === 'Not checked: the PC was not connected to the internet');
  // Engine 6: an old stored password without automatic sign-in.
  m = model('finding: automatic sign-in off, an old password stored');
  expect('engine 6: a warning, not "signs in without a password"', item(m, 'auto-login').status === 'warn' && item(m, 'auto-login').variant === 'stored' && !/without a password/.test(item(m, 'auto-login').title));
  // Engine 7: the built-in Administrator.
  m = model('finding: the built-in Administrator turned on, never used');
  expect('engine 7: accounts names the built-in account', /built-in Administrator account is also turned on/.test(item(m, 'accounts').detail));
  expect('engine 7: it can only be turned off', /cannot be removed/.test(item(m, 'admins').action));
  // Engine 8: Python 3 left as it is says nothing about Python 2.
  m = model('finding: Python 3 left as it is, Python 2 installed');
  expect('engine 8: Python 2 still named', item(m, 'old-software').status === 'warn' && /Python 2/.test(item(m, 'old-software').detail));
  // Engine 9: browsers honour Ignore.
  m = model('finding: mac browser with an update, left as it is');
  expect('engine 9: a browser left as it is is fine', item(m, 'browsers').status === 'pass' && /left as it is, by choice/.test(item(m, 'browsers').detail));
  m = model('finding: two browsers, the one with an update left as it is');
  expect('engine 9: advice for the others only', /marked "left as it is, by choice"/.test(item(m, 'browsers').action));
  // Engine 10: a fake antivirus, Dell Optimizer, a Mac cleaner named like an antivirus.
  m = model('finding: a fake antivirus is on, Dell Optimizer installed');
  expect('engine 10: a fake antivirus is no protection', item(m, 'antivirus').status === 'fail' && /PC Protect is not counted: it is a program you may not want$/.test(item(m, 'antivirus').detail));
  expect('engine 10: Dell Optimizer is not a cleaner', !/Dell Optimizer/.test(item(m, 'pups').detail) && !/Dell Optimizer/.test(item(m, 'unusual-apps').detail));
  m = model('finding: programs named like a cleaner, a remote-control app or an old Office');
  for (const id of ['pups', 'unusual-apps', 'remote-tools', 'old-software']) expect('programs: ' + id + ' says ' + item(m, id).detail, item(m, id).status === 'pass');
  m = model('finding: only old programs that still work (Office, Visio, Project, Acrobat)');
  expect('programs: old ones that still work are named', item(m, 'old-software').detail === 'Microsoft Office 2021, Older Microsoft Visio, Older Microsoft Project and Adobe Acrobat (old)');
  expect('programs: they are kept until replaced', /still work/.test(item(m, 'old-software').action) && !REMOVE_WORDS.test(item(m, 'old-software').action) && m.programs.flagged.every((x) => x.verdict === 'keep'));
  m = Engine.reportModel(scenarios().find((c) => c[0] === 'windows: old Teams installer and Office 2021 retired, winget lists the Teams installer')[1], []);
  expect('programs: an old Office beside a retired program', /^Uninstall these programs, or replace them .* \(such as an old Microsoft Office\) can stay until then\.$/.test(item(m, 'old-software').action));
  m = model('finding: mac Office 2011 and Acrobat XI on macOS 10.14');
  expect('programs: Office 2011 is kept where it opens', m.programs.flagged.length === 2 && m.programs.flagged.every((x) => x.verdict === 'keep') && /keep them until then/.test(item(m, 'old-software').action));
  m = model('finding: mac Office 2011 and Acrobat XI on macOS 10.15');
  expect('programs: not where it does not open', m.programs.flagged.length === 2 && m.programs.flagged.every((x) => x.verdict === 'remove' && /opens only on macOS 10\.14 and older/.test(x.why)) && /^Drag these apps to the Trash, or replace them/.test(item(m, 'old-software').action));
  m = model('finding: mac Office 2016');
  expect('programs: Office 2016 for Mac is never said to still work', m.programs.flagged[0].verdict === 'keep' && !/still works/.test(m.programs.flagged[0].why) && /if they still work/.test(item(m, 'old-software').action));
  m = model('finding: old WinRAR, then the newest');
  expect('programs: an update that was made, by its problem', m.changes.fixed.join() === 'Old versions that need an update');
  m = model('finding: old WinRAR, then left as it is');
  expect('programs: an old version left as it is, by its problem', m.changes.leftAlone.join() === 'Old versions that need an update');
  // Firefox ESR: each line until its fixes end.
  const esr = cases.get('finding: Firefox ESR 140, then ESR 153')[1];
  m = Engine.reportModel(esr.slice(0, 1), []);
  expect('browsers: ESR 140 gets no more fixes', item(m, 'browsers').status !== 'pass' && /Firefox 140\.15\.0/.test(item(m, 'browsers').detail));
  m = Engine.reportModel(esr, []);
  expect('browsers: ESR 153 is current', item(m, 'browsers').status === 'pass' && m.changes.fixed.indexOf('Web browsers up to date') >= 0);
  // Network: known services and a proxy without an address are fine.
  m = model('finding: well-known DNS services set by hand, a proxy without an address');
  expect('network: ' + item(m, 'dns').detail, item(m, 'dns').status === 'pass');
  expect('network: ' + item(m, 'web-redirect').detail, item(m, 'web-redirect').status === 'pass');
  m = model('finding: mac cleaner named like an antivirus');
  expect('engine 10: a Mac cleaner is not protection', !/Avast Cleanup/.test(item(m, 'antivirus').detail));
  // Engine 11: a full backup app beside an old Time Machine backup.
  m = model('finding: mac Backblaze beside an old Time Machine backup');
  expect('engine 11: a backup', item(m, 'backup').status === 'pass' && /Backblaze/.test(item(m, 'backup').detail));
  // Engine 12: the list of programs could not be read.
  m = model('finding: the list of programs could not be read');
  expect('engine 12: not "none found"', ['unusual-apps', 'old-software'].every((id) => item(m, id).status === 'unknown'));
  m = model('finding: programs read, then not');
  expect('engine 12: never "fixed"', m.changes.fixed.indexOf('Programs that no longer get security fixes') < 0 && m.changes.fixed.indexOf('Unusual programs to ask about') < 0);
  // Engine 13: BitLocker turning off; paused while encrypting.
  m = model('finding: BitLocker decrypting');
  expect('engine 13: decrypting', /decrypting/.test(item(m, 'encryption').detail));
  m = model('finding: BitLocker paused while encrypting');
  expect('engine 13: paused, an optional step', item(m, 'encryption').variant === 'suspended' && m.optional.some((o) => o.id === 'encryption'));
  // Engine 14: Apple silicon on a macOS newer than this app knows.
  m = model('finding: Apple silicon on a macOS newer than this app knows');
  expect('engine 14: not "newer than Apple supports"', /newer than this app knows/.test(item(m, 'os-latest').detail));
  // Engine 15: nothing read is not "fine".
  m = model('finding: nothing read about automatic updates, remote access, SmartScreen, File History, DNS or shared folders');
  expect('engine 15: unknown, not fine (Windows)', ['updates-auto', 'remote-services', 'smartscreen', 'backup', 'dns', 'shares'].every((id) => item(m, id).status === 'unknown'));
  m = model('finding: mac, nothing read about automatic updates or remote access');
  expect('engine 15: unknown, not fine (Mac)', ['updates-auto', 'remote-services'].every((id) => item(m, id).status === 'unknown'));
  // Engine 16: other programs named like a browser; TeamViewer Host is part of TeamViewer.
  m = model('finding: WebView2 runtime and Chrome Beta listed, TeamViewer Host installed');
  expect('engine 16: WebView2 and Chrome Beta are program updates', /WebView2 Runtime and Google Chrome Beta/.test(item(m, 'app-updates').detail));
  expect('engine 16: TeamViewer Host is not unusual', !/TeamViewer Host/.test(item(m, 'unusual-apps').detail));
  m = model('finding: two driver updaters, parts of unwanted programs and two VNC programs, all without a maker');
  expect('programs: ' + item(m, 'pups').detail, item(m, 'pups').detail === 'Avast Driver Updater, WinZip Driver Updater and Wave Browser Helper');
  expect('programs: ' + item(m, 'unusual-apps').detail, item(m, 'unusual-apps').status === 'pass' && item(m, 'remote-tools').detail === 'VNC');
  m = model('finding: two IObit programs, one with an update, PDF Hub and PDF Spark without a maker');
  expect('programs: ' + item(m, 'pups').detail, item(m, 'pups').detail === 'IObit Malware Fighter 11, IObit Uninstaller 13, PDF Hub and PDF Spark' && item(m, 'unusual-apps').status === 'pass');
  m = model('finding: two IObit programs, one with an update, the other left as it is');
  expect('programs: the second is still named: ' + item(m, 'pups').detail, item(m, 'pups').detail === 'IObit Uninstaller 13' && item(m, 'app-updates').detail === 'No other programs to update');
  m = model('finding: mac unwanted apps with their own uninstallers');
  expect('programs: an uninstaller is part of its app: ' + item(m, 'pups').detail, item(m, 'pups').detail === 'MacKeeper and Genieo' && item(m, 'unusual-apps').status === 'pass');
  // Windows 3: "Updated" only for real updates.
  m = model('finding: an update run where Office and drivers had nothing to do');
  expect('windows 3: no "Updated Microsoft Office" or "Updated drivers"', !m.changes.updated.some((x) => /Office|drivers/.test(x)) && m.changes.updated.indexOf('Installed Windows updates') >= 0);
  // Windows 9: "the Updates page can do it" only where it can.
  m = model('finding: old WinRAR not in the update list, a program installed for one account');
  expect('windows 9: old WinRAR, how to update it', !/Updates page/.test(item(m, 'old-software').action) && /maker's website/.test(item(m, 'old-software').action));
  expect('windows 9: another account', /another person's account/.test(item(m, 'app-updates').action));
  // Windows 18 and Mac 7: found only among what starts with the computer.
  m = model('finding: a remote tool and an unwanted program only at startup');
  expect('windows 18: remote tool at startup', /not installed/.test(item(m, 'remote-tools').detail) && /Task Manager/.test(item(m, 'remote-tools').action) && !/uninstall/.test(item(m, 'remote-tools').action));
  // The list of programs says the same as the check: there is nothing to uninstall.
  const partOnly = () => m.programs.flagged.filter((x) => x.kind === 'remote').map((x) => x.why).join(' ');
  expect('windows 18: ' + partOnly(), /^It is not installed, but part of it still starts with the computer\. .* ask someone who knows computers to remove what is left\.$/.test(partOnly()));
  expect('windows 18: unwanted program at startup', /not installed/.test(item(m, 'pups').detail) && /Task Manager/.test(item(m, 'pups').action));
  m = model('finding: mac launch item left by a removed remote tool');
  expect('mac 7: launch item', /not in the Applications folder/.test(item(m, 'remote-tools').action));
  expect('mac 7: ' + partOnly(), /^It is not installed, but part of it still starts with the Mac\. .* ask someone who knows Macs to remove what is left\.$/.test(partOnly()));
  // Mac 1: a newer macOS while this one is supported is a note.
  m = model('finding: mac on a supported macOS with a newer one available');
  expect('mac 1: os-latest info', item(m, 'os-latest').status === 'info');
  // Mac 3: one thing left.
  m = model('finding: windows 11 with one thing left');
  expect('mac 3: singular headline', m.attention.length === 1 && /one thing/.test(m.headline));
  // Mac 4: part of the update check failed and nothing was found.
  m = model('finding: mac Homebrew answered, its app list did not, nothing found');
  expect('mac 4: unknown, not fine', item(m, 'app-updates').status === 'unknown');
  // Mac 5: Office 2011's Word never claims a current Word.
  m = model('finding: mac Word 2011 beside a current Word with an update');
  expect('mac 5: the current Word is a program update', item(m, 'app-updates').status === 'warn' && /Microsoft Word/.test(item(m, 'app-updates').detail));
  m = model('finding: mac Word 2011 beside Word 2016');
  expect('mac 5: both old copies are in the list of programs', item(m, 'old-software').detail === 'Microsoft Office 2011 for Mac and Microsoft Office 2016 for Mac' && m.programs.flagged.map((x) => x.version).join() === '14.7.7,16.16.27');
  // Homebrew's command-line tools have no menu.
  m = model('finding: mac Homebrew command-line tools with updates');
  expect('mac: command-line tools, advice that fits', !/Check for Updates/.test(item(m, 'app-updates').action) && /command-line tools that Homebrew installed/.test(item(m, 'app-updates').action));
  // The dotted capital I: as in JavaScript (the PowerShell port is compared on this scenario).
  m = model('turkish: an app named with a dotted capital I, left as it is');
  expect('turkish: left as it is', !/stanbul/.test(item(m, 'unusual-apps').detail) || /left as they are/.test(item(m, 'unusual-apps').detail));
  assert.deepEqual(fails, []);
});

test('QAC model: each audit case reads as one story', () => {
  const by = (n) => { const c = scenarios().find((x) => x[0] === n); assert.ok(c, n); return Engine.reportModel(c[1], c[2]); };
  const at = (m, id) => m.attention.find((a) => a.id === id);
  // Programs: the cleaner, remote tool, torrent program, unknown maker, Python 2 and Office are
  // each under their own item; Python 3 and Zoom are the program updates.
  let m = by('kb: windows programs each named once (cleaner, remote tool, torrent, unknown maker, Python 2 and 3, old WinRAR, Office 2016, Teams)');
  assert.equal(at(m, 'app-updates').detail, '2 programs can be updated: Python 3.12.5 (64-bit) and Zoom Workplace');
  assert.equal(at(m, 'old-software').variant, 'mixed');
  assert.match(at(m, 'old-software').action, /^Update the ones marked "old version"/);
  assert.equal(at(m, 'old-software').detail, 'Python 2, Teams Machine-Wide Installer, Microsoft Office 2016 and WinRAR (old version)');
  assert.match(at(m, 'pups').detail, /CCleaner/);
  assert.match(at(m, 'unusual-apps').detail, /uTorrent/);
  assert.match(at(m, 'unusual-apps').detail, /Mystery Tool/);
  assert.match(at(m, 'remote-tools').detail, /AnyDesk/);
  m = by('kb: windows old WinRAR and 7-Zip only (an update fixes both)');
  assert.equal(at(m, 'old-software').variant, 'update');
  assert.equal(at(m, 'old-software').title, 'Old versions that need an update');
  assert.doesNotMatch(at(m, 'old-software').explain, /no longer get/, 'WinRAR and 7-Zip still get fixes');
  assert.match(at(m, 'old-software').action, /The Updates page in this app can do it for you/);
  assert.ok(!at(m, 'app-updates'));
  assert.equal(m.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === 'app-updates').detail, 'No other programs to update');
  // Browsers: frozen only when every one that is not fine is frozen.
  m = by('kb: windows 7, Chrome can no longer be updated, Firefox ESR has an update');
  assert.equal(at(m, 'browsers').variant, 'mixed');
  assert.equal(at(m, 'browsers').title, 'A web browser is out of date');
  assert.match(at(m, 'browsers').action, /^Update the browsers marked/);
  assert.ok(!at(m, 'app-updates'));
  m = by('kb: windows 7, only Chrome, which can no longer be updated');
  assert.equal(at(m, 'browsers').variant, 'frozen');
  assert.ok(m.heldDownBy.indexOf('the web browser can no longer be updated') >= 0, m.heldDownBy.join('; '));
  assert.ok(!at(m, 'app-updates'));
  // Left as they are: each named once, by the item that owns it.
  m = by('kb: windows, Chrome with an update, a remote tool and a cleaner, all left as they are');
  const item2 = (id) => m.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === id);
  assert.equal(item2('remote-tools').status, 'pass');
  assert.equal(item2('remote-tools').detail, 'Nothing to do (left as they are, by choice: AnyDesk)');
  assert.equal(item2('pups').detail, 'Nothing to do (left as they are, by choice: CCleaner)');
  assert.equal(item2('app-updates').detail, 'Nothing to do (left as they are, by choice: Zoom Workplace)');
  assert.equal(item2('browsers').status, 'pass');
  assert.equal(item2('browsers').detail, 'Chrome 999.0 (left as it is, by choice)');
  assert.ok(!at(m, 'browsers'));
  // A Mac with no supported macOS: not told to install the newer one.
  m = Engine.reportModel([check(sample('mac-2011-pre.json').collectedAt, sample('mac-2011-pre.json'))], []);
  assert.ok(!at(m, 'os-latest'));
  // Saving only what to leave alone is no update: History names just the one that ran, and never "the updater".
  const told = by('ignored programs').history.filter((h) => h.kind === 'update').map((h) => h.summary);
  assert.equal(told.length, 2, told.join('; '));
  assert.ok(told.every((x) => !/Ran the|updater/.test(x)), told.join('; '));
  // Nothing waiting: not "open Updates".
  m = by('windows 11: nothing waiting, last update 200 days ago');
  assert.ok(!at(m, 'updates-recent'));
  assert.match(m.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === 'updates-recent').detail, /; no system updates are waiting$/);
  m = by('windows: winget answered with nothing, some programs not checked');
  assert.equal(m.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === 'app-updates').detail, 'No updates found. 2 programs could not be checked.');
  // Encryption paused: an optional step with its own advice, never in attention or the score.
  m = by('windows 11: BitLocker paused on a clean PC');
  assert.ok(!at(m, 'encryption'));
  assert.equal(m.optional.length, 1);
  assert.match(m.optional[0].action, /Resume protection/);
  assert.equal(m.score, by('windows 11, grade A, nothing left').score);
  // Legacy BIOS: TPM advice the same as Secure Boot's.
  m = by('windows: legacy BIOS with the TPM turned off');
  assert.equal(at(m, 'tpm').variant, 'legacy');
  assert.match(at(m, 'tpm').action, /Do not change its startup settings yourself/);
  m = by('mac on its newest macOS with a damaged part');
  assert.equal(at(m, 'mac-parts').variant, 'newest');
  assert.doesNotMatch(at(m, 'mac-parts').action, /^Install the newest macOS/);
  m = by('windows: every administrator unused for years (one kept)');
  assert.match(at(m, 'admins').detail, /^Not used in over 6 months: Robin \(last used May 1, 2019\)\. Kept as the main administrator: Mike \(last used Jul 18, 2021\)$/);
  for (const n of ['mac: Time Machine last backed up months ago', 'mac: Time Machine set up, no recent backup confirmed']) {
    m = by(n);
    assert.equal(at(m, 'backup').variant, 'stale', n);
    assert.match(at(m, 'backup').action, /^Connect the backup drive/, n);
  }
  m = by('windows: Malwarebytes is the virus protection (no maker listed)');
  assert.doesNotMatch(m.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === 'unusual-apps').detail, /Malwarebytes/);
  m = by('mac: battery says Replace Soon at 99%');
  assert.equal(at(m, 'battery').title, 'Battery needs service');
  m = by('mac: File Sharing on, no remote access');
  assert.equal(m.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === 'remote-services').detail, 'Remote access is off; File Sharing is on');
  m = by('changes: antivirus could not be read, then is off');
  assert.deepEqual(m.changes.newProblems, ['No antivirus is on']);
  // Left as it is by choice is not fixed.
  m = by('ignored programs');
  assert.ok(m.changes.fixed.indexOf('Unusual programs to ask about') < 0, JSON.stringify(m.changes.fixed));
  // The pages get each item's kind of problem.
  assert.ok(m.sections.every((s) => s.items.every((x) => typeof x.variant === 'string')) && m.attention.every((x) => typeof x.variant === 'string'));
});
