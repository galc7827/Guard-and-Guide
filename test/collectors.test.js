'use strict';
/*
 * Collector tests.
 *  - Mac: runs collect/assess-mac.sh under bash with stub versions of the macOS tools
 *    (system_profiler, defaults, diskutil, ...) and a fake file system, then checks the JSON.
 *    On Windows this needs Git Bash. It proves the parsing and JSON output, not real macOS behavior.
 *  - Windows: runs collect/Assess-Windows.ps1 for real on this PC (Windows only, read-only, no update scan).
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const Engine = require('../app/engine.js');

const ROOT = path.join(__dirname, '..');

function findBash() {
  if (process.platform !== 'win32') return '/bin/bash';
  const cands = [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Programs')]
    .filter(Boolean).map((d) => path.join(d, 'Git', 'bin', 'bash.exe'));
  return cands.find((p) => fs.existsSync(p)) || null;
}
// Path as bash sees it (C:\x\y -> /c/x/y under Git Bash).
const posix = (p) => (process.platform === 'win32' ? p.replace(/\\/g, '/').replace(/^([A-Za-z]):/, (m, d) => '/' + d.toLowerCase()) : p);

function write(file, text, mode) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text.replace(/\r\n/g, '\n'), mode ? { mode } : undefined);
}
const stamp = (file, iso) => { const t = new Date(iso); fs.utimesSync(file, t, t); };

const plist = (pairs) => '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<array>\n\t<dict>\n\t\t<key>_items</key>\n\t\t<array>\n\t\t\t<dict>\n' +
  pairs.map(([k, v]) => '\t\t\t\t<key>' + k + '</key>\n\t\t\t\t' + (v === true ? '<true/>' : v === false ? '<false/>' : typeof v === 'number' ? '<integer>' + v + '</integer>' : '<string>' + v + '</string>')).join('\n') +
  '\n\t\t\t</dict>\n\t\t</array>\n\t</dict>\n</array>\n</plist>\n';
const dictPlist = (pairs) => '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n' +
  pairs.map(([k, v]) => '\t<key>' + k + '</key>\n\t' + (v === true ? '<true/>' : v === false ? '<false/>' : typeof v === 'number' ? '<integer>' + v + '</integer>' : '<string>' + v + '</string>')).join('\n') + '\n</dict>\n</plist>\n';

const HISTORY = [
  { date: 'Fri Mar 30 17:12:00 UTC 2018', displayName: 'Security Update 2018-002', displayVersion: '10.12.6', processName: 'softwareupdated' },
  { date: 'Tue Aug 20 10:01:00 UTC 2019', displayName: 'XProtectPlistConfigData', displayVersion: '2103', processName: 'softwareupdated', contentType: 'config-data' },
  { date: 'Wed Jun 15 21:05:00 UTC 2022', displayName: 'MacKeeper', processName: 'installer' },
  { date: 'Thu Jun 16 09:00:00 UTC 2022', displayName: 'Pat\'s "Odd"\tTool \\ v2', displayVersion: '1.0', processName: 'installer' }
];

function buildMacFixture(dir, opts) {
  const stub = path.join(dir, 'stub');
  const bin = path.join(dir, 'bin');
  const root = path.join(dir, 'root');
  const home = path.join(dir, 'home');
  const S = (name, body) => write(path.join(bin, name), '#!/bin/bash\n' + body + '\n', 0o755);
  const D = posix(stub);

  // --- canned command output
  write(path.join(stub, 'hw.xml'), plist([['boot_rom_version', 'MBP81.0047.B2C'], ['cpu_type', 'Intel Core i5'], ['machine_model', 'MacBookPro8,1'],
    ['machine_name', 'MacBook Pro'], ['serial_number', 'C02TEST0DH2'], ['activation_lock_status', '']]));
  write(path.join(stub, 'power.xml'), plist([['sppower_battery_cycle_count', 812], ['sppower_battery_health', 'Replace Soon']]));
  write(path.join(stub, 'di-root.xml'), dictPlist([['FilesystemName', 'Journaled HFS+'], ['ParentWholeDisk', 'disk0'], ['SolidState', false], ['SMARTStatus', 'Verified']]));
  write(path.join(stub, 'di-disk0.xml'), dictPlist([['BusProtocol', 'SATA'], ['MediaName', 'Hitachi HTS545050B9A302'], ['SMARTStatus', 'Verified'], ['SolidState', false], ['TotalSize', 500107862016]]));
  write(path.join(stub, 'df.txt'), 'Filesystem    1024-blocks      Used Available Capacity  Mounted on\n/dev/disk0s2    487350920 474768008  12582912    98%    /\n');
  write(path.join(stub, 'ioreg.txt'), '+-o AppleSmartBattery  <class AppleSmartBattery, id 0x100000254, registered, matched, active, busy 0 (0 ms), retain 7>\n    {\n' +
    '      "BatteryInstalled" = Yes\n      "AppleRawMaxCapacity" = 3601\n      "MaxCapacity" = 3580\n      "CycleCount" = 812\n      "DesignCapacity" = 5770\n      "DesignCycleCount9C" = 1000\n    }\n');
  write(path.join(stub, 'su.txt'), 'Software Update Tool\n\nFinding available software\nSoftware Update found the following new or updated software:\n' +
    '   * SecUpd2019-005-10.12.6\n\tSecurity Update 2019-005 (1.0), 1882214K [recommended] [restart]\n   * Safari12.1.2SierraAuto-12.1.2\n\tSafari (12.1.2), 67221K [recommended]\n');
  write(path.join(stub, 'netstat.txt'), 'Active Internet connections (including servers)\nProto Recv-Q Send-Q  Local Address          Foreign Address        (state)\n' +
    'tcp4       0      0  *.5900                 *.*                    LISTEN\ntcp4       0      0  127.0.0.1.631          *.*                    LISTEN\n' +
    'tcp4       0      0  192.168.1.20.49512     17.57.146.20.5223      ESTABLISHED\n');
  const ihAll = 'Array {\n' + HISTORY.map(() => '    Dict {\n    }\n').join('') + '}\n';
  write(path.join(stub, 'ih', 'all'), ihAll);
  HISTORY.forEach((h, i) => write(path.join(stub, 'ih', String(i)), 'Dict {\n' + Object.keys(h).map((k) => '    ' + k + ' = ' + h[k] + '\n').join('') + '    packageIdentifiers = Array {\n        com.example.pkg\n    }\n}\n'));

  // --- defaults: <stub>/defaults/<domain>/<key>, or <path>.d/<key> for path domains
  const def = (domain, key, value) => write(path.join(stub, 'defaults', domain, key), value + '\n');
  def('com.apple.SystemProfiler', 'CPU Names', '{\n    "DH2-en-US_US" = "MacBook Pro (13-inch, Early 2011)";\n}');
  def('com.apple.SoftwareUpdate', 'AutomaticCheckEnabled', '1');
  def('com.apple.SoftwareUpdate', 'AutomaticDownload', '1');
  def('com.apple.SoftwareUpdate', 'CriticalUpdateInstall', '1');
  def('com.apple.SoftwareUpdate', 'ConfigDataInstall', '1');
  def('com.apple.commerce', 'AutoUpdate', '0');
  def('com.apple.commerce', 'AutoUpdateRestartRequired', '0');
  def('com.apple.loginwindow', 'autoLoginUser', 'pat');
  def('com.apple.loginwindow', 'GuestEnabled', '1');
  def('MobileMeAccounts', 'Accounts', '(\n        {\n        AccountID = "someone@example.com";\n        DisplayName = "Pat";\n    }\n)');

  // --- tool stubs
  S('scutil', 'echo "Pat\'s MacBook Pro"');
  S('sw_vers', 'case "$1" in -productVersion) echo 10.12.6 ;; -productName) echo "Mac OS X" ;; -buildVersion) echo 16G1036 ;; esac');
  S('uname', 'echo x86_64');
  S('sysctl', 'case "$2" in hw.model) echo MacBookPro8,1 ;; machdep.cpu.brand_string) echo "Intel(R) Core(TM) i5-2415M CPU @ 2.30GHz" ;;\n' +
    '  hw.memsize) echo 4294967296 ;; hw.physicalcpu) echo 2 ;; kern.boottime) echo "{ sec = 1764000000, usec = 0 } Mon Nov 24 16:00:00 2025" ;; *) exit 1 ;; esac');
  S('system_profiler', 'case "$2" in SPHardwareDataType) cat "' + D + '/hw.xml" ;; SPPowerDataType) cat "' + D + '/power.xml" ;; esac');
  S('diskutil', 'case "$3" in /) cat "' + D + '/di-root.xml" ;; disk0) cat "' + D + '/di-disk0.xml" ;; *) exit 1 ;; esac');
  S('df', 'cat "' + D + '/df.txt"');
  S('ioreg', 'cat "' + D + '/ioreg.txt"');
  S('softwareupdate', (opts.slowUpdates ? 'sleep 20\n' : '') + 'cat "' + D + '/su.txt"');
  S('netstat', 'cat "' + D + '/netstat.txt"');
  S('fdesetup', 'echo "FileVault is Off."');
  S('spctl', 'echo "assessments enabled"');
  S('csrutil', 'echo "System Integrity Protection status: enabled."');
  S('nvram', 'exit 1');
  S('pgrep', 'exit 1');
  S('tmutil', 'exit 1');
  S('profiles', 'echo "Enrolled via DEP: No"; echo "MDM enrollment: No"');
  S('file', 'case "$2" in *"Microsoft Word"*) echo "Mach-O executable i386" ;; *) echo "Mach-O 64-bit executable x86_64" ;; esac');
  S('dscl', 'case "$*" in\n' +
    '  ". -read /Groups/admin GroupMembership") echo "GroupMembership: root pat" ;;\n' +
    '  ". -list /Users UniqueID") printf "_amavisd 83\\ndaemon 1\\nGuest 201\\nnobody -2\\npat 501\\nroot 0\\nsam 502\\n" ;;\n' +
    '  ". -read /Users/pat AuthenticationAuthority") echo "AuthenticationAuthority: ;ShadowHash;HASHLIST:<SALTED-SHA512-PBKDF2>" ;;\n' +
    '  ". -read /Users/sam AuthenticationAuthority") echo "AuthenticationAuthority: ;DisabledUser;;ShadowHash;" ;;\n' +
    '  *) exit 1 ;;\nesac');
  S('defaults', '[ "$1" = read ] || exit 1\ndom="$2"; key="${3:-_all}"\n' +
    'if [ -d "$dom.d" ]; then d="$dom.d"; else d="' + D + '/defaults/${dom##*/}"; fi\n[ -f "$d/$key" ] || exit 1\ncat "$d/$key"');
  S('PlistBuddy', 'case "$2" in Print) cat "' + D + '/ih/all" ;; "Print :"*) f="' + D + '/ih/${2#Print :}"; [ -f "$f" ] || exit 1; cat "$f" ;; esac');
  S('socketfilterfw', 'case "$1" in --getglobalstate) echo "Firewall is disabled. (State = 0)" ;; --getstealthmode) echo "Stealth mode disabled" ;; esac');

  // --- fake file system
  write(path.join(root, 'var', 'db', '.AppleSetupDone'), '');
  stamp(path.join(root, 'var', 'db', '.AppleSetupDone'), '2011-06-04T18:22:10Z');
  write(path.join(root, 'etc', 'kcpassword'), 'x');
  write(path.join(root, 'Library', 'Receipts', 'InstallHistory.plist'), '<plist/>');
  const xp = path.join(root, 'System', 'Library', 'CoreServices', 'CoreTypes.bundle', 'Contents', 'Resources', 'XProtect.meta');
  write(xp + '.plist', '<plist/>');
  stamp(xp + '.plist', '2019-08-20T10:01:00Z');
  write(path.join(xp + '.d', 'Version'), '2103\n');
  const app = (base, name, id, ver, exe) => {
    const c = path.join(base, name + '.app', 'Contents');
    write(path.join(c, 'Info.d', '_all'), '{\n    CFBundleExecutable = "' + exe + '";\n    CFBundleIdentifier = "' + id + '";\n' +
      '    CFBundleShortVersionString = "' + ver + '";\n    CFBundleVersion = "9999";\n}\n');
    write(path.join(c, 'MacOS', exe), 'bin');
  };
  const apps = path.join(root, 'Applications');
  app(apps, 'Safari', 'com.apple.Safari', '12.1.1', 'Safari');
  app(apps, 'Google Chrome', 'com.google.Chrome', '103.0.5060.134', 'Google Chrome');
  app(apps, 'MacKeeper', 'com.mackeeper.MacKeeper', '5.9.2', 'MacKeeper');
  app(apps, 'TeamViewer', 'com.teamviewer.TeamViewer', '15.2.2756', 'TeamViewer');
  app(path.join(apps, 'Microsoft Office 2011'), 'Microsoft Word', 'com.microsoft.Word', '14.7.7', 'Microsoft Word');
  app(path.join(home, 'Applications'), 'Spotify', 'com.spotify.client', '1.1.10.546', 'Spotify');
  write(path.join(root, 'Library', 'LaunchDaemons', 'com.mackeeper.MacKeeper.Helper.plist'), '');
  write(path.join(root, 'Library', 'LaunchAgents', 'com.teamviewer.teamviewer.plist'), '');
  write(path.join(home, 'Library', 'LaunchAgents', 'com.mackeeper.MacKeeper.Agent.plist'), '');
  fs.mkdirSync(path.join(root, 'Library', 'Internet Plug-Ins', 'Flash Player.plugin'), { recursive: true });
  fs.mkdirSync(path.join(root, 'Library', 'Internet Plug-Ins', 'JavaAppletPlugin.plugin'), { recursive: true });
  return { bin, root, home, stub };
}

function runMac(opts) {
  const bash = findBash();
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-mac-'));
  const fx = buildMacFixture(dir, opts || {});
  const out = path.join(dir, 'out');
  const env = Object.assign({}, process.env, {
    CK_BIN: posix(fx.bin), CK_HOME: posix(fx.home), CK_OUT: posix(out), CK_SCRIPT: posix(path.join(ROOT, 'collect', 'assess-mac.sh')),
    CHECKUP_ROOT: posix(fx.root), CHECKUP_PLISTBUDDY: posix(path.join(fx.bin, 'PlistBuddy')),
    CHECKUP_SOCKETFILTERFW: posix(path.join(fx.bin, 'socketfilterfw')), CHECKUP_UPDATE_TIMEOUT: (opts && opts.timeout) || '30',
    TZ: 'UTC', LC_ALL: 'C'
  });
  const r = spawnSync(bash, ['-c', 'export PATH="$CK_BIN:$PATH" HOME="$CK_HOME"; bash "$CK_SCRIPT" pre --out "$CK_OUT"'], { env, encoding: 'utf8', timeout: 120000 });
  const files = fs.existsSync(out) ? fs.readdirSync(out).filter((f) => f.endsWith('.json')) : [];
  const result = { r, files, json: files.length ? JSON.parse(fs.readFileSync(path.join(out, files[0]), 'utf8')) : null };
  fs.rmSync(dir, { recursive: true, force: true });
  return result;
}

const bashPath = findBash();

test('Mac collector: stubbed Sierra MacBook Pro produces correct JSON', { skip: !bashPath && 'bash not found' }, () => {
  const { r, files, json: j } = runMac();
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.equal(files.length, 1);
  assert.match(files[0], /^Pat_s_MacBook_Pro-pre-\d{8}-\d{4}\.json$/);
  assert.equal(j.schema, 'checkup/1');
  assert.equal(j.platform, 'macos');
  assert.equal(j.phase, 'pre');
  assert.deepEqual(j.errors, []);

  assert.equal(j.device.computerName, "Pat's MacBook Pro");
  assert.equal(j.device.modelId, 'MacBookPro8,1');
  assert.equal(j.device.marketingName, 'MacBook Pro (13-inch, Early 2011)');
  assert.equal(j.device.serial, 'C02TEST0DH2');
  assert.equal(j.device.ramGB, 4);
  assert.equal(j.device.cpuCores, 2);
  assert.equal(j.device.chassis, 'laptop');

  assert.equal(j.os.version, '10.12.6');
  assert.equal(j.os.build, '16G1036');
  assert.equal(j.os.installDate, '2011-06-04T18:22:10Z');
  assert.equal(j.os.lastBoot, '2025-11-24T16:00:00Z');

  assert.deepEqual(j.storage.system, { name: 'Hitachi HTS545050B9A302', type: 'HDD', health: 'Verified', fileSystem: 'Journaled HFS+', bus: 'SATA', diskBytes: 500107862016, sizeKB: 487350920, freeKB: 12582912 });
  assert.equal(j.battery.present, true);
  assert.equal(j.battery.cycleCount, 812);
  assert.equal(j.battery.condition, 'Replace Soon');
  assert.equal(j.battery.designCapacity, 5770);
  assert.equal(j.battery.maxCapacity, 3580);

  assert.equal(j.updates.scanned, true);
  assert.deepEqual(j.updates.pending.map((p) => [p.label, p.restart]), [['SecUpd2019-005-10.12.6', true], ['Safari12.1.2SierraAuto-12.1.2', false]]);
  assert.equal(j.updates.autoUpdate.check, '1');
  const inst = j.updates.recentInstalls;
  assert.equal(inst.length, HISTORY.length);
  assert.equal(inst[0].title, HISTORY[3].displayName.replace('\t', ' '), 'newest first, special characters survive');
  assert.equal(inst[0].version, '1.0');
  assert.equal(inst[3].title, 'Security Update 2018-002');
  assert.equal(inst[3].date, '2018-03-30T17:12:00Z');
  assert.equal(inst[2].contentType, 'config-data');

  const s = j.security;
  assert.equal(s.encryption.enabled, false);
  assert.equal(s.firewall.enabled, false);
  assert.equal(s.firewall.stealth, false);
  assert.equal(s.gatekeeper, true);
  assert.equal(s.sip, true);
  assert.equal(s.xprotectVersion, '2103');
  assert.equal(s.xprotectFileDate, '2019-08-20T10:01:00Z');
  assert.deepEqual(s.autoLogin, { enabled: true, user: 'pat', storedPassword: true });
  assert.equal(s.guestEnabled, true);
  assert.deepEqual(s.remoteAccess, { ssh: false, screenSharing: true, fileSharing: false, remoteManagement: false, remoteAppleEvents: false });
  assert.equal(s.findMy, null);
  assert.equal(s.mdmEnrollment, 'No');

  assert.deepEqual(j.accounts, [{ name: 'pat', admin: true, enabled: true }, { name: 'sam', admin: false, enabled: false }]);

  const apps = Object.fromEntries(j.software.apps.map((a) => [a.name, a]));
  assert.deepEqual(Object.keys(apps).sort(), ['Google Chrome', 'MacKeeper', 'Microsoft Word', 'Safari', 'Spotify', 'TeamViewer']);
  assert.equal(apps['Microsoft Word'].is32bit, true);
  assert.match(apps['Microsoft Word'].location, /Microsoft Office 2011$/);
  assert.equal(apps.Safari.is32bit, false);
  assert.equal(apps.Spotify.location, 'user');
  assert.equal(apps['Google Chrome'].version, '103.0.5060.134');
  assert.deepEqual(j.software.browsers, [{ name: 'Google Chrome', version: '103.0.5060.134' }, { name: 'Safari', version: '12.1.1' }]);
  assert.deepEqual(j.software.launchItems.map((x) => x.scope).sort(), ['system agent', 'system daemon', 'user']);
  assert.deepEqual(j.software.plugins, ['Flash Player.plugin', 'JavaAppletPlugin.plugin']);

  assert.equal(j.backup.iCloudSignedIn, true);
  assert.equal(j.backup.timeMachine.destinations, 0);
  assert.equal(j.backup.timeMachine.latest, null);

  // The engine understands it.
  const m = Engine.analyze(j);
  assert.equal(m.os.support.state, 'no');
  assert.equal(m.os.upgrade.target, '10.13');
  const recs = m.recs.map((x) => x.id);
  for (const id of ['mac-unsupported', 'mac-upgrade', 'firewall', 'auto-login', 'guest', 'remote-services', 'remote-tools', 'pups', 'ssd-upgrade', 'battery', 'backup']) {
    assert.ok(recs.includes(id), 'missing rec ' + id);
  }
});

test('Mac collector: a hung update check times out instead of hanging', { skip: !bashPath && 'bash not found' }, () => {
  const { r, json: j } = runMac({ slowUpdates: true, timeout: '2' });
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.equal(j.updates.scanned, false);
  assert.match(j.updates.scanError, /Timed out/);
  assert.deepEqual(j.updates.pending, []);
});

test('Windows collector: real run on this PC', { skip: process.platform !== 'win32' && 'Windows only', timeout: 300000 }, () => {
  const out = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-win-'));
  try {
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(ROOT, 'collect', 'Assess-Windows.ps1'),
      '-Phase', 'pre', '-OutDir', out, '-SkipUpdateScan'], { encoding: 'utf8', timeout: 280000 });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const files = fs.readdirSync(out).filter((f) => f.endsWith('.json'));
    assert.equal(files.length, 1);
    const raw = fs.readFileSync(path.join(out, files[0]));
    assert.notEqual(raw[0], 0xEF, 'no UTF-8 BOM');
    const j = JSON.parse(raw.toString('utf8'));
    assert.equal(j.schema, 'checkup/1');
    assert.equal(j.platform, 'windows');
    assert.equal(j.phase, 'pre');
    assert.ok(j.os.build > 0);
    assert.ok(j.software.apps.length > 0);
    assert.ok(j.storage.system && j.storage.system.sizeGB > 0);
    const m = Engine.analyze(j);
    assert.ok(m.checksPre.length > 15);
    assert.ok(typeof m.scorePre.pct === 'number');
  } finally {
    fs.rmSync(out, { recursive: true, force: true });
  }
});
