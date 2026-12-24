'use strict';
/*
 * Collector tests.
 *  - Mac: copies the scripts to a fake app folder and runs collect/assess-mac.sh under bash with stub
 *    versions of the macOS tools (system_profiler, defaults, diskutil, ...) and a fake file system,
 *    checking the saved check and the progress lines the app reads.
 *    On Windows this needs Git Bash. It proves the parsing and file handling, not real macOS behavior.
 *  - Windows: runs collect/Assess-Windows.ps1 for real on this PC, saving one check into a temp
 *    folder (Windows only; it only reads system settings; no update scan).
 */
// Split into 4 parts under npm test (tools/test-split.js).
const test = require('../tools/test-split.js')(4);
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { spawnSync } = require('child_process');
const Engine = require('../apps/core/app/engine.js');
const checksOf = (s) => Engine.checks(Engine.prepare(s), new Date(s.collectedAt));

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

// Oldest first, as in the real file. 69 entries: the 2018 security update is outside the newest 60
// but must still be reported (macOS updates are kept even when other installs push them out).
const FILLERS = Array.from({ length: 65 }, (_, i) => ({ date: 'Mon Jan 03 10:00:00 UTC 2022', displayName: 'Filler App ' + i, displayVersion: '1.' + i, processName: 'installer' }));
const HISTORY = [
  { date: 'Fri Mar 30 17:12:00 UTC 2018', displayName: 'Security Update 2018-002', displayVersion: '10.12.6', processName: 'softwareupdated' }
].concat(FILLERS, [
  { date: 'Tue Aug 20 10:01:00 UTC 2022', displayName: 'XProtectPlistConfigData', displayVersion: '2103', processName: 'softwareupdated', contentType: 'config-data' },
  { date: 'Wed Jun 15 21:05:00 UTC 2022', displayName: 'MacKeeper', processName: 'installer' },
  { date: 'Thu Jun 16 09:00:00 UTC 2022', displayName: 'Pat\'s "Odd"\tTool \\ v2', displayVersion: '1.0', processName: 'installer' }
]);
const dirs = (p) => fs.readdirSync(p).filter((d) => fs.statSync(path.join(p, d)).isDirectory());
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const DATA_URI_RE = /^data:image\/png;base64,[A-Za-z0-9+/=]+$/;
const TINY_PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==', 'base64');

// A Chrome "User Data" folder with a Default profile: three extensions (one with an older version
// folder, one with a translated name, one overriding search and the new tab), one disabled in
// Secure Preferences, two allowed and one blocked notification site, and a custom search engine (Chrome
// keeps it in Secure Preferences).
const EXT_UBLOCK = 'cjpalhdlnbpafiamejdnhcphjbkeiagm';
const EXT_MSG = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const EXT_OVR = 'dddddddddddddddddddddddddddddddd';
function buildChromeFixture(userData) {
  const def = path.join(userData, 'Default');
  const json = (file, obj) => write(file, JSON.stringify(obj));
  json(path.join(def, 'Preferences'), {
    profile: { content_settings: { exceptions: { notifications: {
      'https://news-alerts.example:443,*': { setting: 1, last_modified: '1' },
      'https://[*.]shop.example:443,*': { setting: 1 },
      'https://blocked.example:443,*': { setting: 2 }
    } } } }
  });
  json(path.join(def, 'Secure Preferences'), {
    default_search_provider_data: { template_url_data: { short_name: 'Search Baron', url: 'https://search-baron.example/?q={searchTerms}' } },
    extensions: { settings: { [EXT_UBLOCK]: { state: 1 }, [EXT_OVR]: { state: 0 } } }
  });
  const ext = (id, ver, manifest) => json(path.join(def, 'Extensions', id, ver, 'manifest.json'), Object.assign({ manifest_version: 3, version: ver.replace(/_\d+$/, '') }, manifest));
  ext(EXT_UBLOCK, '1.49.0_0', { name: 'uBlock Old' });
  ext(EXT_UBLOCK, '1.50.0_0', { name: 'uBlock Origin', icons: { 16: 'img/icon16.png', 32: 'img/icon32.png', 128: 'img/icon128.png' } });
  fs.mkdirSync(path.join(def, 'Extensions', EXT_UBLOCK, '1.50.0_0', 'img'), { recursive: true });
  fs.writeFileSync(path.join(def, 'Extensions', EXT_UBLOCK, '1.50.0_0', 'img', 'icon32.png'), TINY_PNG);
  ext(EXT_MSG, '2.0_0', { name: '__MSG_appName__', default_locale: 'en' });
  json(path.join(def, 'Extensions', EXT_MSG, '2.0_0', '_locales', 'en', 'messages.json'), { APPNAME: { message: 'Tab Helper' } });
  ext(EXT_OVR, '3.1_0', { name: 'Search Baron Helper', chrome_settings_overrides: { search_provider: { name: 'Search Baron' } }, chrome_url_overrides: { newtab: 'newtab.html' } });
  // Not profiles, and not extensions: must be ignored.
  json(path.join(userData, 'Guest Profile', 'Preferences'), { profile: { content_settings: { exceptions: { notifications: { 'https://guest.example:443,*': { setting: 1 } } } } } });
}
// The last one is Firefox's own New Tab, kept in the profile as a hidden add-on (as Firefox 163 does).
function buildFirefoxFixture(profilesDir) {
  const mk = (id, location, active, name) => ({ id, type: 'extension', location, active, version: '1.2', defaultLocale: { name } });
  write(path.join(profilesDir, 'abc123.default-release', 'extensions.json'), JSON.stringify({ schemaVersion: 35, addons: [
    mk('helper@example.org', 'app-profile', true, 'Firefox Helper'), mk('builtin@mozilla.org', 'app-builtin', true, 'Built In'), mk('theme@example.org', 'app-profile', true, 'x'), mk('newtab@mozilla.org', 'app-profile', true, 'New Tab')
  ].map((a, i) => (i === 2 ? Object.assign(a, { type: 'theme' }) : i === 3 ? Object.assign(a, { hidden: true }) : a)) }));
}
const EXPECT_EXTENSIONS = [
  { browser: 'Google Chrome', user: 'pat', profile: 'Default', id: EXT_MSG, name: 'Tab Helper', version: '2.0', enabled: null, overrides: [], icon: null },
  { browser: 'Google Chrome', user: 'pat', profile: 'Default', id: EXT_UBLOCK, name: 'uBlock Origin', version: '1.50.0', enabled: true, overrides: [], icon: 'PNG' },
  { browser: 'Google Chrome', user: 'pat', profile: 'Default', id: EXT_OVR, name: 'Search Baron Helper', version: '3.1', enabled: false, overrides: ['search', 'newtab'], icon: null }
];
const EXPECT_FIREFOX = { browser: 'Mozilla Firefox', user: 'pat', profile: 'abc123.default-release', id: 'helper@example.org', name: 'Firefox Helper', version: '1.2', enabled: true, overrides: [], icon: null };
// A second browser that has its search engine in Preferences (as Chrome has on some work computers).
function buildEdgeFixture(userData) {
  write(path.join(userData, 'Default', 'Preferences'), JSON.stringify({ default_search_provider_data: { template_url_data: { short_name: 'DuckDuckGo', url: 'https://duckduckgo.com/?q={searchTerms}' } } }));
}
const EXPECT_EDGE = { browser: 'Microsoft Edge', user: 'pat', profile: 'Default', notifications: [], search: 'DuckDuckGo', searchHost: 'duckduckgo.com' };
const EXPECT_PROFILE = { browser: 'Google Chrome', user: 'pat', profile: 'Default', notifications: ['news-alerts.example', 'shop.example'], search: 'Search Baron', searchHost: 'search-baron.example' };
// Compares extensions with what the fixture should give; icon 'PNG' means "a PNG data URI".
function assertExtensions(list, expected) {
  assert.equal(list.length, expected.length, JSON.stringify(list.map((e) => e.name)));
  list.forEach((e, i) => {
    const x = expected[i];
    if (x.icon === 'PNG') { assert.match(e.icon, DATA_URI_RE, x.name + ' icon'); assert.ok(e.icon.length < 20000); } else assert.equal(e.icon, null, x.name + ' icon');
    assert.deepEqual(Object.assign({}, e, { icon: null }), Object.assign({}, x, { icon: null }));
  });
}

function buildMacFixture(dir, opts) {
  const stub = path.join(dir, 'stub');
  const bin = path.join(dir, 'bin');
  const root = path.join(dir, 'root');
  const home = path.join(dir, 'home');
  const S = (name, body) => write(path.join(bin, name), '#!/bin/bash\n' + body + '\n', 0o755);
  const D = posix(stub);

  // --- canned command output
  write(path.join(stub, 'hw.xml'), plist([['boot_rom_version', 'MBP81.0047.B2C'], ['cpu_type', 'Intel Core i5'], ['machine_model', 'MacBookPro8,1'],
    ['machine_name', 'MacBook Pro'], ['serial_number', opts.serial || 'C02TEST0DH2'], ['activation_lock_status', '']]));
  write(path.join(stub, 'name.txt'), (opts.name || 'Pat\u2019s MacBook Pro') + '\n');
  write(path.join(stub, 'power.xml'), plist([['sppower_battery_cycle_count', 812], ['sppower_battery_health', 'Replace Soon']]));
  write(path.join(stub, 'di-root.xml'), dictPlist([['FilesystemName', 'Journaled HFS+'], ['ParentWholeDisk', 'disk0'], ['SolidState', false], ['SMARTStatus', 'Verified']]));
  write(path.join(stub, 'di-disk0.xml'), dictPlist([['BusProtocol', 'SATA'], ['MediaName', 'Hitachi HTS545050B9A302'], ['SMARTStatus', 'Verified'], ['SolidState', false], ['TotalSize', 500107862016]]));
  write(path.join(stub, 'df.txt'), 'Filesystem    1024-blocks      Used Available Capacity  Mounted on\n/dev/disk0s2    487350920 474768008  12582912    98%    /\n');
  write(path.join(stub, 'ioreg.txt'), '+-o AppleSmartBattery  <class AppleSmartBattery, id 0x100000254, registered, matched, active, busy 0 (0 ms), retain 7>\n    {\n' +
    '      "BatteryInstalled" = Yes\n      "AppleRawMaxCapacity" = 3601\n      "MaxCapacity" = 3580\n      "CycleCount" = 812\n      "DesignCapacity" = 5770\n      "DesignCycleCount9C" = 1000\n    }\n');
  // What softwareupdate -l says: this is how OS X 10.14 and earlier write it (see SU_NEW for later).
  write(path.join(stub, 'su.txt'), opts.suText || 'Software Update Tool\n\nFinding available software\nSoftware Update found the following new or updated software:\n' +
    '   * SecUpd2019-005-10.12.6\n\tSecurity Update 2019-005 (1.0), 1882214K [recommended] [restart]\n   * Safari12.1.2SierraAuto-12.1.2\n\tSafari (12.1.2), 67221K [recommended]\n');
  write(path.join(stub, 'netstat.txt'), 'Active Internet connections (including servers)\nProto Recv-Q Send-Q  Local Address          Foreign Address        (state)\n' +
    'tcp4       0      0  *.5900                 *.*                    LISTEN\ntcp4       0      0  127.0.0.1.631          *.*                    LISTEN\n' +
    'tcp4       0      0  192.168.1.20.49512     17.57.146.20.5223      ESTABLISHED\n');
  // What "PlistBuddy -c Print InstallHistory.plist" prints: fields 8 spaces in, nested arrays deeper.
  write(path.join(stub, 'ih.txt'), 'Array {\n' + HISTORY.map((h) => '    Dict {\n' + Object.keys(h).map((k) => '        ' + k + ' = ' + h[k] + '\n').join('') +
    '        packageIdentifiers = Array {\n            com.example.pkg\n        }\n    }\n').join('') + '}\n');

  // --- defaults: <stub>/defaults/<domain>/<key>, or <path>.d/<key> for path domains
  const def = (domain, key, value) => write(path.join(stub, 'defaults', domain, key), value + '\n');
  // (The first one is of the Mac this person had before.)
  def('com.apple.SystemProfiler', 'CPU Names', '{\n    "0P1-en-US_US" = "MacBook (13-inch, Aluminum, Late 2008)";\n    "DH2-en-US_US" = "MacBook Pro (13-inch, Early 2011)";\n}');
  def('com.apple.SoftwareUpdate', 'AutomaticCheckEnabled', '1');
  def('com.apple.SoftwareUpdate', 'AutomaticDownload', '1');
  def('com.apple.SoftwareUpdate', 'CriticalUpdateInstall', '1');
  def('com.apple.SoftwareUpdate', 'ConfigDataInstall', '1');
  def('com.apple.commerce', 'AutoUpdate', '0');
  def('com.apple.commerce', 'AutoUpdateRestartRequired', '0');
  def('com.apple.loginwindow', 'autoLoginUser', 'pat');
  def('com.apple.loginwindow', 'GuestEnabled', '1');
  def('MobileMeAccounts', 'Accounts', '(\n        {\n        AccountID = "someone@example.com";\n        DisplayName = "Pat";\n    }\n)');
  // Two backup disks, each with its own dates.
  if (opts.tmDisks) def('com.apple.TimeMachine', 'Destinations', '(\n        {\n        SnapshotDates =         (\n            "2026-11-02 08:00:00 +0000",\n            "2026-12-12 08:30:00 +0000"\n        );\n    },\n' +
    '        {\n        SnapshotDates =         (\n            "2026-03-01 08:00:00 +0000"\n        );\n    }\n)');

  // --- tool stubs
  write(path.join(stub, 'proxy.txt'), '<dictionary> {\n  ExceptionsList : <array> {\n    0 : *.local\n  }\n  HTTPEnable : 1\n  HTTPPort : 8888\n  HTTPProxy : 127.0.0.1\n  HTTPSEnable : 0\n  ProxyAutoConfigEnable : 0\n}\n');
  write(path.join(stub, 'dns.txt'), 'DNS configuration\n\nresolver #1\n  search domain[0] : lan\n  nameserver[0] : 192.168.1.1\n  nameserver[1] : 45.77.10.20\n  nameserver[2] : 192.168.1.1\n  if_index : 14 (en0)\n\nresolver #2\n  domain   : local\n  nameserver[0] : 8.8.8.8\n');
  write(path.join(stub, 'airport.txt'), 'Wi-Fi:\n\n      Software Versions:\n          CoreWLAN: 16.0\n      Interfaces:\n        en0:\n          Card Type: Wi-Fi\n          Status: Connected\n          Current Network Information:\n            HomeNet:\n              PHY Mode: 802.11ac\n              Channel: 36 (5GHz, 80MHz)\n              Country Code: US\n              Network Type: Infrastructure\n              Security: WPA2 Personal\n              Signal / Noise: -71 dBm / -92 dBm\n              Transmit Rate: 866\n              MCS Index: 9\n          Other Local Wi-Fi Networks:\n            Neighbor:\n              PHY Mode: 802.11n\n              Channel: 6 (2GHz, 20MHz)\n              Security: WPA2 Personal\n              Signal / Noise: -50 dBm / -90 dBm\n');
  write(path.join(stub, 'hwports.txt'), 'Hardware Port: Ethernet\nDevice: en1\nEthernet Address: aa:bb\n\nHardware Port: Wi-Fi\nDevice: en0\nEthernet Address: cc:dd\n');
  S('scutil', 'case "$1" in --proxy) cat "' + D + '/proxy.txt" ;; --dns) cat "' + D + '/dns.txt" ;; *) cat "' + D + '/name.txt" ;; esac');
  S('route', 'echo "   route to: default"; echo "  interface: ' + (opts.vpn ? 'utun4' : 'en0') + '"');
  S('ipconfig', '[ "$1 $2" = "getifaddr en0" ] && echo 192.168.1.20');
  // Apple's "are you online" page; with proxyOnly it is reached only through the proxy of the network settings.
  S('curl', (opts.proxyOnly ? '[ "$http_proxy" = http://127.0.0.1:8888 ] || exit 7\n' : '') + 'echo "<HTML><BODY>Success</BODY></HTML>"');
  // Only the Wi-Fi has an address. The others that hold DNS servers are not in use, switched off, or a VPN's.
  write(path.join(stub, 'services.txt'), 'An asterisk (*) denotes that a network service is disabled.\n' + [['1', 'Ethernet', 'en1'], ['2', 'Wi-Fi', 'en0'], ['3', 'Wi-Fi (work) 2', 'en0'], ['*', 'Old Wi-Fi', 'en0'], ['4', 'Home VPN', '']]
    .map(([n, name, dev]) => '(' + n + ') ' + name + '\n(Hardware Port: ' + name + ', Device: ' + dev + ')\n').join('\n'));
  S('networksetup', 'case "$1" in\n  -listallhardwareports) cat "' + D + '/hwports.txt" ;;\n  -listnetworkserviceorder) cat "' + D + '/services.txt" ;;\n' +
    '  -getdnsservers) case "$2" in Wi-Fi) echo 45.77.10.20 ;; "Wi-Fi (work) 2") echo "There aren\'t any DNS Servers set on $2." ;; *) echo 198.51.100.7 ;; esac ;;\nesac');
  // JXA is not available off a Mac: run the program under node instead.
  S('osascript', 'if [ "$1" = -l ] && [ "$2" = JavaScript ]; then f="$3"; shift 3; exec "' + posix(process.execPath) + '" "$f" "$@"; fi\nexit 1');
  S('sw_vers', 'case "$1" in -productVersion) echo 10.12.6 ;; -productName) echo "Mac OS X" ;; -buildVersion) echo 16G1036 ;; esac');
  S('uname', 'echo x86_64');
  // The groups of the account: 80 is the administrators'.
  S('id', 'case "$*" in -G) echo "${CK_GROUPS:-20 12 80}" ;; -u) echo 501 ;; *) exit 1 ;; esac');
  S('sysctl', 'case "$2" in hw.model) echo MacBookPro8,1 ;; machdep.cpu.brand_string) echo "Intel(R) Core(TM) i5-2415M CPU @ 2.30GHz" ;;\n' +
    '  hw.memsize) echo 4294967296 ;; hw.physicalcpu) echo 2 ;; kern.boottime) echo "{ sec = 1764000000, usec = 0 } Mon Nov 24 16:00:00 2025" ;; *) exit 1 ;; esac');
  S('system_profiler', '[ "$1" = SPAirPortDataType ] && { cat "' + D + '/airport.txt"; exit 0; }\ncase "$2" in SPHardwareDataType) cat "' + D + '/hw.xml" ;; SPPowerDataType) cat "' + D + '/power.xml" ;; esac');
  if (opts.coreStorage) {
    // The startup disk is a Core Storage volume (disk2) on real disks: FileVault on one disk
    // (Sierra), or a Fusion Drive made of an SSD (disk0) and a hard disk (disk1). Or that in APFS.
    const fusion = opts.coreStorage !== 'filevault';
    write(path.join(stub, 'di-root.xml'), dictPlist([['FilesystemName', 'Journaled HFS+'], ['ParentWholeDisk', 'disk2'], ['SolidState', false], ['SMARTStatus', 'Not Supported']])
      .replace('<dict>', opts.coreStorage === 'apfs' ? '<dict>\n\t<key>APFSPhysicalStores</key>\n\t<array>\n' + ['disk0s2', 'disk1s2'].map((d) => '\t\t<dict>\n\t\t\t<key>APFSPhysicalStore</key>\n\t\t\t<string>' + d + '</string>\n\t\t</dict>\n').join('') + '\t</array>' : '<dict>'));
    write(path.join(stub, 'di-disk0.xml'), dictPlist([['BusProtocol', 'PCI'], ['MediaName', 'APPLE SSD SM0128F'], ['SMARTStatus', 'Verified'], ['SolidState', true], ['TotalSize', 121332826112]]));
    write(path.join(stub, 'di-disk1.xml'), dictPlist([['BusProtocol', 'SATA'], ['MediaName', 'APPLE HDD ST1000DM003'], ['SMARTStatus', opts.failing ? 'Failing' : 'Verified'], ['SolidState', false], ['TotalSize', 1000204886016]]));
    write(path.join(stub, 'dl-disk2.txt'), '/dev/disk2 (internal, virtual):\n   #:                       TYPE NAME                    SIZE       IDENTIFIER\n' +
      '   0:                  Apple_HFS Macintosh HD           +1.1 TB     disk2\n                                 Logical Volume on ' + (fusion ? 'disk0s2, disk1s2' : 'disk1s2') + '\n' +
      '                                 8A1B2C3D-0000-1111-2222-333344445555\n                                 ' + (fusion ? 'Unencrypted Fusion Drive' : 'Unlocked Encrypted') + '\n');
    S('diskutil', 'case "$1 $2 $3" in "info -plist /") cat "' + D + '/di-root.xml" ;; "info -plist disk0") ' + (fusion ? 'cat "' + D + '/di-disk0.xml"' : 'exit 1') + ' ;;\n' +
      '  "info -plist disk1") cat "' + D + '/di-disk1.xml" ;; "list disk2 ") cat "' + D + '/dl-disk2.txt" ;; *) exit 1 ;; esac');
  } else S('diskutil', 'case "$3" in /) cat "' + D + '/di-root.xml" ;; disk0) cat "' + D + '/di-disk0.xml" ;; *) exit 1 ;; esac');
  S('df', 'cat "' + D + '/df.txt"');
  S('ioreg', 'case "$*" in *IOPlatformExpertDevice*) echo \'    "IOPlatformUUID" = "ABCD1234-EF56-7890-ABCD-1234567890AB"\' ;; *AppleSmartBattery*) cat "' + D + '/ioreg.txt" ;; esac');
  S('softwareupdate', (opts.slowUpdates ? 'sleep 20\n' : '') + 'cat "' + D + '/su.txt"');
  S('netstat', 'cat "' + D + '/netstat.txt"');
  S('fdesetup', 'echo "FileVault is Off."');
  S('spctl', 'echo "assessments enabled"');
  S('csrutil', 'echo "System Integrity Protection status: enabled."');
  S('nvram', 'exit 1');
  S('pgrep', 'exit 1');
  // Without Full Disk Access (macOS 10.14 and later) tmutil names the destination but not the backups.
  S('tmutil', opts.tmBlocked ? 'case "$1" in destinationinfo) printf "====================================================\\nName          : Backup Disk\\nKind          : Local\\nMount Point   : /Volumes/Backup Disk\\nID            : 1234\\n" ;;\n' +
    '  *) echo "tmutil: $1 requires Full Disk Access privileges." >&2; exit 1 ;; esac' : 'exit 1');
  S('profiles', 'echo "Enrolled via DEP: No"; echo "MDM enrollment: No"');
  S('file', 'case "$2" in *"Microsoft Word"*) echo "Mach-O executable i386" ;; *) echo "Mach-O 64-bit executable x86_64" ;; esac');
  S('dscl', 'case "$*" in\n' +
    '  ". -read /Groups/admin GroupMembership") echo "GroupMembership: root pat helper" ;;\n' +
    '  ". -list /Users UniqueID") printf "_amavisd 83\\ndaemon 1\\nGuest 201\\nhelper 503\\nnobody -2\\npat 501\\nroot 0\\nsam 502\\n" ;;\n' +
    '  ". -read /Users/pat AuthenticationAuthority"|". -read /Users/helper AuthenticationAuthority") echo "AuthenticationAuthority: ;ShadowHash;HASHLIST:<SALTED-SHA512-PBKDF2>" ;;\n' +
    '  ". -read /Users/sam AuthenticationAuthority") echo "AuthenticationAuthority: ;DisabledUser;;ShadowHash;" ;;\n' +
    '  ". -read /Users/pat accountPolicyData") printf "dsAttrTypeNative:accountPolicyData:\\n <dict>\\n\\t<key>creationTime</key>\\n\\t<real>1307212000.5</real>\\n </dict>\\n" ;;\n' +
    '  *) exit 1 ;;\nesac');
  // Login records: pat is signed in now, sam signed in over the network in March, helper never.
  const WTMP = '\\nwtmp begins Mon Dec  1 09:00:00 UTC 2025\\n';
  S('last', 'case "$*" in\n' +
    '  "-y pat") printf "pat        ttys001                   Sun Dec 13 2026 15:02 - 15:03  (00:01)\\npat        console                   Fri Jan  2 2026 08:10   still logged in' + WTMP + '" ;;\n' +
    '  "-y sam") printf "sam        ttys000  10.0.0.5         Tue Mar  3 2026 10:15 - 10:20  (00:05)\\nsam        console                   Mon Feb  2 2026 09:00 - 17:00  (08:00)' + WTMP + '" ;;\n' +
    '  *) printf "' + WTMP + '" ;;\nesac');
  S('defaults', '[ "$1" = read ] || exit 1\ndom="$2"; key="${3:-_all}"\n' +
    'if [ -d "$dom.d" ]; then d="$dom.d"; else d="' + D + '/defaults/${dom##*/}"; fi\n[ -f "$d/$key" ] || exit 1\ncat "$d/$key"');
  S('PlistBuddy', 'case "$2" in Print) cat "' + D + '/ih.txt" ;; *) exit 1 ;; esac');
  // sips writes a tiny valid PNG to the --out path; plutil just prints the (already XML) plist.
  S('sips', 'out=""; while [ $# -gt 0 ]; do [ "$1" = --out ] && out="$2"; shift; done\n[ -n "$out" ] || exit 1\n' +
    'echo "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==" | base64 -d > "$out"');
  S('plutil', 'cat "$5"');
  S('codesign', 'last="${@: -1}"\ncase "$last" in\n' +
    '  *Safari.app) echo "Authority=Software Signing" >&2; echo "Authority=Apple Code Signing Certification Authority" >&2 ;;\n' +
    '  *"Google Chrome.app") echo "Authority=Developer ID Application: Google LLC (EQHXZ8M8AV)" >&2; echo "Authority=Developer ID Certification Authority" >&2 ;;\n' +
    '  *MacKeeper.app) echo "$last: code object is not signed at all" >&2; exit 1 ;;\n' +
    '  *TeamViewer.app) echo "Authority=Apple Mac OS Application Signing" >&2 ;;\n' +
    '  *"Microsoft Word.app") echo "Signature=adhoc" >&2 ;;\n' +
    '  *Spotify.app) echo "Authority=Mac Developer: Someone (ABCDE12345)" >&2 ;;\n' +
    'esac');
  S('socketfilterfw', 'case "$1" in --getglobalstate) echo "Firewall is disabled. (State = 0)" ;; --getstealthmode) echo "Stealth mode disabled" ;; esac');

  // --- fake file system
  write(path.join(root, 'var', 'db', '.AppleSetupDone'), '');
  stamp(path.join(root, 'var', 'db', '.AppleSetupDone'), '2011-06-04T18:22:10Z');
  write(path.join(root, 'etc', 'kcpassword'), 'x');
  write(path.join(root, 'etc', 'hosts'), '##\n# Host Database\n##\n127.0.0.1\tlocalhost\n255.255.255.255\tbroadcasthost\n::1             localhost\nfe80::1%lo0\tlocalhost\n\n0.0.0.0 ads.example\n100.101.102.3 nas.example\n203.0.113.5 www.bank.example # bank?\n');
  const appSupport = path.join(home, 'Library', 'Application Support');
  buildChromeFixture(path.join(appSupport, 'Google', 'Chrome'));
  buildFirefoxFixture(path.join(appSupport, 'Firefox', 'Profiles'));
  write(path.join(root, 'Library', 'Receipts', 'InstallHistory.plist'), '<plist/>');
  const xp = path.join(root, 'System', 'Library', 'CoreServices', 'CoreTypes.bundle', 'Contents', 'Resources', 'XProtect.meta');
  write(xp + '.plist', '<plist/>');
  stamp(xp + '.plist', '2019-08-20T10:01:00Z');
  write(path.join(xp + '.d', 'Version'), '2103\n');
  const app = (base, name, id, ver, exe, icon) => {
    const c = path.join(base, name + '.app', 'Contents');
    write(path.join(c, 'Info.d', '_all'), '{\n    CFBundleExecutable = "' + exe + '";\n    CFBundleIdentifier = "' + id + '";\n' +
      '    CFBundleShortVersionString = "' + ver + '";\n    CFBundleVersion = "9999";\n' + (icon ? '    CFBundleIconFile = "' + icon + '";\n' : '') + '}\n');
    write(path.join(c, 'MacOS', exe), 'bin');
    if (icon) write(path.join(c, 'Resources', icon.indexOf('.') < 0 ? icon + '.icns' : icon), 'icns');
  };
  const apps = path.join(root, 'Applications');
  app(apps, 'Safari', 'com.apple.Safari', '12.1.1', 'Safari', 'Safari');
  app(apps, 'Google Chrome', 'com.google.Chrome', '103.0.5060.134', 'Google Chrome', 'app.icns');
  app(apps, 'MacKeeper', 'com.mackeeper.MacKeeper', '5.9.2', 'MacKeeper', 'AppIcon.icns');
  app(apps, 'TeamViewer', 'com.teamviewer.TeamViewer', '15.2.2756', 'TeamViewer');
  app(path.join(apps, 'Microsoft Office 2011'), 'Microsoft Word', 'com.microsoft.Word', '14.7.7', 'Microsoft Word');
  app(path.join(home, 'Applications'), 'Spotify', 'com.spotify.client', '1.1.10.546', 'Spotify');
  // This model's own picture: a declaration in a CoreTypes sub-bundle matching hw.model.
  const ctb = path.join(root, 'System', 'Library', 'CoreServices', 'CoreTypes.bundle', 'Contents', 'Library', 'CoreTypes-0001.bundle', 'Contents');
  write(path.join(ctb, 'Info.plist'), '<?xml version="1.0"?>\n<plist version="1.0">\n<dict>\n\t<key>UTExportedTypeDeclarations</key>\n\t<array>\n' +
    '\t\t<dict>\n\t\t\t<key>UTTypeConformsTo</key>\n\t\t\t<string>com.apple.macbookpro-13-unibody</string>\n\t\t\t<key>UTTypeIcons</key>\n\t\t\t<dict>\n' +
    '\t\t\t\t<key>UTTypeIconFile</key>\n\t\t\t\t<string>com.apple.macbookpro-13-early-2011.icns</string>\n\t\t\t</dict>\n' +
    '\t\t\t<key>UTTypeIdentifier</key>\n\t\t\t<string>com.apple.macbookpro-13-early-2011</string>\n\t\t\t<key>UTTypeTagSpecification</key>\n\t\t\t<dict>\n' +
    '\t\t\t\t<key>com.apple.device-model-code</key>\n\t\t\t\t<array>\n\t\t\t\t\t<string>MacBookPro8,1</string>\n\t\t\t\t</array>\n\t\t\t</dict>\n\t\t</dict>\n\t</array>\n</dict>\n</plist>\n');
  write(path.join(ctb, 'Resources', 'com.apple.macbookpro-13-early-2011.icns'), 'icns');
  write(path.join(root, 'Library', 'LaunchDaemons', 'com.mackeeper.MacKeeper.Helper.plist'), '');
  write(path.join(root, 'Library', 'LaunchAgents', 'com.teamviewer.teamviewer.plist'), '');
  write(path.join(home, 'Library', 'LaunchAgents', 'com.mackeeper.MacKeeper.Agent.plist'), '');
  fs.mkdirSync(path.join(root, 'Library', 'Internet Plug-Ins', 'Flash Player.plugin'), { recursive: true });
  fs.mkdirSync(path.join(root, 'Library', 'Internet Plug-Ins', 'JavaAppletPlugin.plugin'), { recursive: true });
  // Homebrew's public list of apps and their newest versions (formulae.brew.sh/api/cask.json),
  // a few entries: Spotify is newer there; Chrome 103 is the last one for this macOS, whatever the list
  // says; Word is newer too, but not said to run on a macOS this old; TeamViewer came from the App
  // Store; the newest MacKeeper needs a newer macOS; zoom is Homebrew's own (it answers for it).
  write(path.join(stub, 'cask-index.json'), JSON.stringify([
    { token: 'google-chrome', version: '131.0.6778.86', artifacts: [{ app: ['Google Chrome.app'] }], depends_on: { macos: { '>=': ['10.12'] } } },
    { token: 'spotify', version: '1.2.50.335,abc123', artifacts: [{ app: ['Spotify.app'] }], depends_on: { macos: { '>=': ['10.12'] } } },
    { token: 'microsoft-word', version: '16.104.25120811', artifacts: [{ app: ['Microsoft Word.app'] }] },
    { token: 'teamviewer', version: '15.60.3', artifacts: [{ pkg: ['TeamViewer.pkg'] }, { uninstall: [{ delete: ['/Applications/TeamViewer.app'] }] }] },
    { token: 'mackeeper', version: '6.0', artifacts: [{ app: ['MacKeeper.app'] }], depends_on: { macos: { '>=': ['13'] } } },
    { token: 'zoom', version: '7.2.0', artifacts: [{ app: ['zoom.us.app'] }] },
    { token: 'firefox', version: '133.0', artifacts: [{ app: ['Firefox.app'] }] }
  ]));
  // Homebrew: brew outdated --json=v2 (warnings go to stderr and must not spoil the JSON).
  if (!opts.noBrew) write(path.join(root, 'opt', 'homebrew', 'bin', 'brew'), '#!/bin/bash\n[ "$1 $2" = "outdated --json=v2" ] || exit 1\necho "Warning: something" >&2\n' +
    'cat <<\'EOF\'\n' + JSON.stringify({ formulae: [{ name: 'git', installed_versions: ['2.40.0'], current_version: '2.56.1', pinned: false }],
      casks: [{ name: 'zoom', installed_versions: ['5.17.0'], current_version: '7.2.0' }, { name: 'evil\u2028name\u0007', installed_versions: [], current_version: '1' }] }) + '\nEOF\n', 0o755);
  return { bin, root, home, stub };
}

// The scripts in a fake app folder, plus the stub Mac. run() runs the Mac script; scan() runs a
// check and returns the saved JSON.
function makeMac(opts) {
  opts = opts || {};
  const bash = findBash();
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-collectors-'));
  const fx = buildMacFixture(dir, opts);
  const res = path.join(dir, 'res');
  write(path.join(res, 'collect', 'assess-mac.sh'), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'assess-mac.sh'), 'utf8'));
  for (const n of ['rules.json', 'mac-update/helper.js', 'mac-update/jxa-check.js', 'mac-update/extensions.js']) {
    write(path.join(res, 'collect', n), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', n), 'utf8'));
  }
  const env = Object.assign({}, process.env, {
    CK_BIN: posix(fx.bin), CK_HOME: posix(fx.home), CK_SCRIPT: posix(path.join(res, 'collect', 'assess-mac.sh')),
    QAC_ROOT: posix(fx.root), QAC_PLISTBUDDY: posix(path.join(fx.bin, 'PlistBuddy')),
    QAC_SOCKETFILTERFW: posix(path.join(fx.bin, 'socketfilterfw')), QAC_UPDATE_TIMEOUT: opts.timeout || '30',
    QAC_USER: 'pat', TZ: 'UTC', LC_ALL: 'C',
    // Never downloaded in tests.
    QAC_INDEX_FILE: posix(path.join(fx.stub, 'cask-index.json'))
  });
  const run = (args, input, more) => spawnSync(bash, ['-c', 'export PATH="$CK_BIN:$PATH" HOME="$CK_HOME"; bash "$CK_SCRIPT" "$@"', 'bash'].concat(args),
    // A whole check through the stub Mac starts thousands of small programs: slow under Git for Windows'
    // bash, and slower still while the other tests run at the same time.
    { env: Object.assign({}, env, more || {}), encoding: 'utf8', timeout: 300000, input: input || '' });
  let n = 0;
  const scan = (more, args) => {
    const file = path.join(dir, 'scan-' + (++n) + '.json');
    const r = run(['--scan-file', posix(file)].concat(args || []), '', more);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    return readJson(file);
  };
  return { dir, fx, res, run, scan, scanFile: path.join(dir, 'scan-0.json'), cleanup: () => fs.rmSync(dir, { recursive: true, force: true }) };
}

const bashPath = findBash();

test('Mac collector: stubbed Sierra MacBook Pro, saved as one JSON file, with the progress lines the app reads', { skip: !bashPath && 'bash not found' }, () => {
  const mac = makeMac();
  try {
    const r = mac.run(['--scan-file', posix(mac.scanFile)]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    // Nothing but progress lines is printed, one JSON object after the marker each; the last one
    // names the saved file.
    const lines = r.stdout.split('\n').filter(Boolean);
    assert.ok(lines.length > 5 && lines.every((l) => l.startsWith('@@QAC@@{')), r.stdout);
    const prog = lines.map((l) => JSON.parse(l.slice('@@QAC@@'.length)));
    assert.equal(prog[0].t, 'start');
    assert.ok(prog[0].total > 10);
    const steps = prog.filter((p) => p.t === 'step').map((p) => p.name);
    assert.deepEqual([steps[0], steps[1], steps[steps.length - 1]], ['Computer', 'macOS version', 'Saving']);
    assert.deepEqual(prog[prog.length - 1], { t: 'done', file: posix(mac.scanFile) });
    assert.ok(!prog.some((p) => p.t === 'fatal'));
    const beforeText = fs.readFileSync(mac.scanFile, 'utf8');
    const j = JSON.parse(beforeText);
    // The shape every saved check has (older checks on people's Macs are read the same way).
    assert.deepEqual(Object.keys(j), ['schema', 'collector', 'phase', 'platform', 'collectedAt', 'elevated', 'device', 'os', 'storage', 'battery',
      'updates', 'security', 'accounts', 'software', 'network', 'backup', 'visit', 'errors']);
    assert.equal(j.schema, 'checkup/1');
    assert.equal(j.platform, 'macos');
    assert.equal(j.phase, 'pre');
    assert.deepEqual(j.errors, []);
    assert.deepEqual(j.visit, { owner: null, nickname: null, notes: [] });

    assert.equal(j.device.computerName, 'Pat\u2019s MacBook Pro');
    assert.equal(j.device.key, 'C02TEST0DH2');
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
    assert.deepEqual(j.updates.pending, [
      { label: 'SecUpd2019-005-10.12.6', title: 'Security Update 2019-005', version: '1.0', restart: true },
      { label: 'Safari12.1.2SierraAuto-12.1.2', title: 'Safari', version: '12.1.2', restart: false }]);
    assert.equal(j.updates.autoUpdate.check, '1');
    const inst = j.updates.recentInstalls;
    assert.equal(inst.length, 61, 'newest 60, plus the older macOS security update');
    assert.equal(inst[0].title, HISTORY[68].displayName.replace('\t', ' '), 'newest first, special characters survive');
    assert.equal(inst[0].version, '1.0');
    assert.equal(inst[1].title, 'MacKeeper');
    assert.equal(inst[2].contentType, 'config-data');
    assert.equal(inst[59].title, 'Filler App 8', 'entry 9 of 69 is the 60th newest');
    assert.equal(inst[60].title, 'Security Update 2018-002');
    assert.equal(inst[60].date, '2018-03-30T17:12:00Z');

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
    assert.equal(s.loginHistorySince, '2025-12-01T09:00:00Z');
    assert.equal(s.findMy, null);
    assert.equal(s.mdmEnrollment, 'No');

    assert.deepEqual(j.accounts, [
      { name: 'helper', admin: true, enabled: true, lastLogon: null, created: null },
      { name: 'pat', admin: true, enabled: true, lastLogon: j.collectedAt, created: '2011-06-04T18:26:40Z' },
      { name: 'sam', admin: false, enabled: false, lastLogon: '2026-03-03T10:15:00Z', created: null }
    ], 'a session still open counts as now; else the newest; no record means null');

    const apps = Object.fromEntries(j.software.apps.map((a) => [a.name, a]));
    assert.deepEqual(Object.keys(apps).sort(), ['Google Chrome', 'MacKeeper', 'Microsoft Word', 'Safari', 'Spotify', 'TeamViewer']);
    assert.equal(apps['Microsoft Word'].is32bit, true);
    assert.match(apps['Microsoft Word'].location, /Microsoft Office 2011$/);
    assert.equal(apps.Safari.is32bit, false);
    assert.equal(apps.Spotify.location, 'user');
    assert.equal(apps['Google Chrome'].version, '103.0.5060.134');
    const DATA_URI = /^data:image\/png;base64,[A-Za-z0-9+/=]+$/;
    for (const n of ['Safari', 'Google Chrome', 'MacKeeper']) assert.match(apps[n].icon, DATA_URI, n + ' icon');
    for (const n of ['TeamViewer', 'Microsoft Word', 'Spotify']) assert.equal(apps[n].icon, null, n + ' has no icon file');
    assert.ok(apps.Safari.icon.length < 20000);
    assert.deepEqual(Object.keys(apps).map((n) => [n, apps[n].signer]).sort(), [['Google Chrome', 'Developer ID: Google LLC'], ['MacKeeper', 'unsigned'],
      ['Microsoft Word', 'unsigned'], ['Safari', 'Apple'], ['Spotify', 'Developer build'], ['TeamViewer', 'App Store']]);
    assert.match(j.device.image, DATA_URI, 'device picture found through the CoreTypes sub-bundle');
    assert.deepEqual(j.software.browsers, [{ name: 'Google Chrome', version: '103.0.5060.134' }, { name: 'Safari', version: '12.1.1' }]);
    assert.deepEqual(j.software.launchItems.map((x) => x.scope).sort(), ['system agent', 'system daemon', 'user']);
    assert.deepEqual(j.software.plugins, ['Flash Player.plugin', 'JavaAppletPlugin.plugin']);

    // Browser extensions, profile settings and network settings (read through the JavaScript helper).
    assertExtensions(j.software.extensions, EXPECT_EXTENSIONS.concat([EXPECT_FIREFOX]));
    assert.deepEqual(j.software.browserProfiles, [EXPECT_PROFILE]);
    assert.deepEqual(j.network, {
      active: 'Wi-Fi',
      proxy: { enabled: true, server: '127.0.0.1:8888', autoConfigUrl: null },
      hosts: { total: 3, entries: [{ ip: '203.0.113.5', host: 'www.bank.example' }, { ip: '0.0.0.0', host: 'ads.example' }, { ip: '100.101.102.3', host: 'nas.example' }] },
      wifi: { ssid: 'HomeNet', security: 'WPA2 Personal', cipher: null, signal: 58, rssi: -71, noise: -92, channel: '36', band: '5 GHz', phy: '802.11ac', rateMbps: 866 },
      wifiBlocked: null,
      dns: { servers: ['192.168.1.1', '45.77.10.20'], manual: ['45.77.10.20'] },
      shares: []
    });
    assert.ok(!/guest\.example|blocked\.example/.test(beforeText), 'blocked and guest sites are not stored');
    assert.deepEqual(j.software.appUpdates, { tool: 'homebrew', checked: true, reason: null, detail: 'some programs could not be compared with their newest version', list: [
      { name: 'git', id: 'git', version: '2.40.0', available: '2.56.1', kind: 'formula' },
      { name: 'zoom', id: 'zoom', version: '5.17.0', available: '7.2.0', kind: 'cask' },
      { name: 'evil name', id: 'evil name', version: null, available: '1', kind: 'cask' },
      // Apps Homebrew did not install, from its public list.
      { name: 'Spotify', id: 'spotify', version: '1.1.10.546', available: '1.2.50.335', kind: 'app' }] });

    assert.equal(j.backup.iCloudSignedIn, true);
    assert.equal(j.backup.timeMachine.destinations, 0);
    assert.equal(j.backup.timeMachine.latest, null);

    // The engine understands it.
    const os = Engine.osInfo(Engine.prepare(j), new Date(j.collectedAt));
    assert.equal(os.support.state, 'no');
    assert.equal(os.upgrade.target, '10.13');
    const rows = checksOf(j);
    const bad = rows.filter((x) => x.status === 'warn' || x.status === 'fail').map((x) => x.id);
    for (const id of ['os-support', 'firewall', 'auto-login', 'guest', 'remote-services', 'remote-tools', 'pups', 'backup', 'admins']) {
      assert.ok(bad.includes(id), 'check not raised: ' + id);
    }
    assert.match(rows.find((x) => x.id === 'admins').value, /helper \(no sign-in since Dec 1, 2025\)\. In use: pat/);

  } finally {
    mac.cleanup();
  }
});

test('Mac collector: --scan-file is required, and --quick skips the online look for system updates', { skip: !bashPath && 'bash not found' }, () => {
  const mac = makeMac();
  try {
    const r = mac.run([]);
    assert.equal(r.status, 2);
    assert.match(r.stderr, /Usage: bash assess-mac\.sh --scan-file FILE/);
    const j = mac.scan({}, ['--quick']);
    assert.equal(j.updates.scanned, false);
    assert.equal(j.updates.scanError, 'Skipped (--quick)');
    assert.deepEqual(j.updates.pending, []);
    // Nothing is left behind in the scratch folder or beside the saved check.
    assert.deepEqual(fs.readdirSync(mac.dir).filter((x) => /^scan-/.test(x)), ['scan-1.json']);
  } finally {
    mac.cleanup();
  }
});

// softwareupdate -l on macOS 10.15 and later (as on a real Mac running macOS 26).
const SU_NEW = 'Software Update Tool\n\nFinding available software\nSoftware Update found the following new or updated software:\n' +
  '* Label: macOS Tahoe 26.7.3-25G342\n\tTitle: macOS Tahoe 26.7.3, Version: 26.7.3, Size: 3107325KiB, Recommended: YES, Action: restart, \n' +
  '* Label: Command Line Tools for Xcode-16.4\n\tTitle: Command Line Tools for Xcode, Version: 16.4, Size: 912345KiB, Recommended: YES, \n';

test('Mac collector: waiting updates from macOS 10.15 and later are read by name and counted in the report', { skip: !bashPath && 'bash not found' }, () => {
  const mac = makeMac({ suText: SU_NEW });
  try {
    const j = mac.scan();
    assert.deepEqual(j.updates.pending, [
      { label: 'macOS Tahoe 26.7.3-25G342', title: 'macOS Tahoe 26.7.3', version: '26.7.3', restart: true },
      { label: 'Command Line Tools for Xcode-16.4', title: 'Command Line Tools for Xcode', version: '16.4', restart: false }]);
    // This fake Mac is on Sierra, so macOS Tahoe is the upgrade, not a waiting update.
    assert.equal(checksOf(j).find((x) => x.id === 'updates-pending').value, '1 update waiting');
  } finally {
    mac.cleanup();
  }
});

// Core Storage (FileVault on Sierra, Fusion Drives): the startup disk is virtual and has no health
// status, so health and type come from the real disks under it. Without Full Disk Access the date of
// the last Time Machine backup cannot be read, and the collector says so instead of leaving it blank.
// Three separate scans, so three tests (which npm test can run at the same time).
const scanMac = (opts) => {
  const mac = makeMac(opts);
  try {
    return mac.scan();
  } finally { mac.cleanup(); }
};

test('Mac collector: drive health on a FileVault Core Storage drive; Time Machine with no answer is not "blocked"', { skip: !bashPath && 'bash not found' }, () => {
  const fv = scanMac({ coreStorage: 'filevault' });
  assert.deepEqual(fv.storage.system, { name: 'APPLE HDD ST1000DM003', type: 'HDD', health: 'Verified', fileSystem: 'Journaled HFS+', bus: 'SATA',
    diskBytes: 1000204886016, sizeKB: 487350920, freeKB: 12582912 });
  assert.equal(fv.backup.timeMachine.dateUnreadable, false, 'tmutil gave no answer, but was not blocked');
});

test('Mac collector: drive health on a Fusion Drive; Time Machine without Full Disk Access', { skip: !bashPath && 'bash not found' }, () => {
  const fusion = scanMac({ coreStorage: 'fusion', tmBlocked: true });
  assert.deepEqual(fusion.storage.system, { name: 'Fusion Drive', type: 'HDD', health: 'Verified', fileSystem: 'Journaled HFS+', bus: 'PCI',
    diskBytes: 1121537712128, sizeKB: 487350920, freeKB: 12582912 });
  assert.deepEqual(fusion.backup.timeMachine, { autoBackup: null, destinations: 1, latest: null, dateUnreadable: true });
});

test('Mac collector: a failing disk inside a Fusion Drive is reported', { skip: !bashPath && 'bash not found' }, () => {
  const failing = scanMac({ coreStorage: 'fusion', failing: true });
  assert.equal(failing.storage.system.health, 'Failing', 'a failing disk inside a Fusion Drive is reported');
  assert.equal(checksOf(failing).find((x) => x.id === 'disk-health').status, 'fail');
});

test('Mac collector: a failing disk inside an APFS Fusion Drive, the Wi-Fi under a VPN, and the newest date of two backup disks', { skip: !bashPath && 'bash not found' }, () => {
  const j = scanMac({ coreStorage: 'apfs', failing: true, vpn: true, tmDisks: true });
  assert.deepEqual(j.storage.system, { name: 'Fusion Drive', type: 'HDD', health: 'Failing', fileSystem: 'Journaled HFS+', bus: 'PCI', diskBytes: 1121537712128, sizeKB: 487350920, freeKB: 12582912 });
  assert.equal(j.network.active, 'Wi-Fi');
  assert.equal(j.network.wifi.ssid, 'HomeNet');
  assert.equal(j.backup.timeMachine.latest, '2026-12-12T08:30:00Z');
});

test('Mac collector: hung update check times out; a junk serial falls back to the hardware ID', { skip: !bashPath && 'bash not found' }, () => {
  const mac = makeMac({ slowUpdates: true, timeout: '2', serial: '0000000000' });
  try {
    const j = mac.scan();
    assert.equal(j.device.key, 'ABCD1234EF56');
    assert.equal(j.updates.scanned, false);
    assert.match(j.updates.scanError, /Timed out/);
    assert.deepEqual(j.updates.pending, []);
  } finally {
    mac.cleanup();
  }
});

test('Mac collector: without Homebrew, newer versions come from Homebrew\'s public app list; offline it says so', { skip: !bashPath && 'bash not found' }, () => {
  // This network reaches the internet only through its proxy.
  const mac = makeMac({ noBrew: true, proxyOnly: true });
  try {
    const j = mac.scan();
    assert.equal(j.updates.scanned, true);
    assert.deepEqual(j.software.appUpdates, { tool: 'index', checked: true, reason: null, detail: 'some programs could not be compared with their newest version', list: [
      { name: 'Spotify', id: 'spotify', version: '1.1.10.546', available: '1.2.50.335', kind: 'app' }] });

    // Offline: the list cannot be downloaded, and the report says the check could not be made. Homebrew is there now, but
    // counts as not there for an account that is not an administrator, as for the updates.
    write(path.join(mac.fx.root, 'opt', 'homebrew', 'bin', 'brew'), '#!/bin/bash\necho \'{"formulae":[{"name":"git","installed_versions":["2.40.0"],"current_version":"2.56.1"}],"casks":[]}\'\n', 0o755);
    const off = mac.scan({ CK_GROUPS: '20 12 61', QAC_INDEX_FILE: posix(path.join(mac.dir, 'no-such-file.json')) });
    assert.deepEqual(off.software.appUpdates, { tool: 'index', checked: false, reason: 'failed', detail: null, list: [] });
    assert.deepEqual(checksOf(off).find((c) => c.id === 'app-updates').value,
      'Not checked: Homebrew\'s public app list could not be downloaded (no internet connection?)');
  } finally {
    mac.cleanup();
  }
});

test('Windows collector: a real check on this PC, saved as one file, with its progress lines', { skip: process.platform !== 'win32' && 'Windows only', timeout: 300000 }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-win-'));
  const scan = path.join(tmp, 'checks', 'scan.json');
  const run = (args) => spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'),
    '-Ui', '-NoOpen', '-SkipUpdateScan', '-ScanFile', scan].concat(args), { encoding: 'utf8', timeout: 140000, cwd: tmp });
  try {
    const r = run([]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    // The app reads progress lines: "@@QAC@@" and a JSON object, from start to done.
    const msgs = r.stdout.split(/\r?\n/).filter((l) => l.startsWith('@@QAC@@')).map((l) => JSON.parse(l.slice(7)));
    assert.equal(msgs[0].t, 'start');
    assert.ok(msgs[0].total > 20);
    assert.ok(msgs.filter((m) => m.t === 'step').length >= msgs[0].total - 2, 'a line for each step');
    assert.deepEqual(msgs[msgs.length - 1], { t: 'done', file: scan });
    assert.ok(!r.stdout.includes('@@CHECK' + 'UP@@'), 'the old marker is gone');
    // Only the check's own file is written: no folders, backup copies or lists.
    assert.deepEqual(fs.readdirSync(tmp), ['checks']);
    assert.deepEqual(fs.readdirSync(path.dirname(scan)), ['scan.json']);
    const raw = fs.readFileSync(scan);
    assert.notEqual(raw[0], 0xEF, 'no UTF-8 BOM');
    const j = JSON.parse(raw.toString('utf8'));
    // Saved checks must keep loading in the app's History: the top-level shape does not change.
    assert.deepEqual(Object.keys(j).sort(), ['accounts', 'backup', 'battery', 'collectedAt', 'collector', 'device', 'elevated', 'errors', 'network', 'os', 'phase', 'platform', 'schema', 'security', 'software', 'storage', 'updates', 'visit', 'win11']);
    assert.equal(j.schema, 'checkup/1');
    assert.equal(j.platform, 'windows');
    assert.equal(j.phase, 'pre');
    assert.ok(j.device.key);
    assert.deepEqual(j.visit, { owner: null, nickname: null, notes: [] });
    assert.ok(j.os.build > 0);
    assert.ok(j.software.apps.length > 0);
    for (const app of j.software.apps) {
      assert.ok(app.scope === 'user' || app.scope === 'machine', 'scope of ' + app.name);
      assert.ok('location' in app && 'icon' in app, 'location and icon keys on ' + app.name);
      if (app.icon !== null) { assert.match(app.icon, /^data:image\/png;base64,[A-Za-z0-9+/=]+$/); assert.ok(app.icon.length < 20000); }
    }
    assert.ok(j.software.apps.some((x) => x.icon), 'at least one program has an icon');
    for (const b of j.software.browsers) {
      assert.ok('icon' in b, 'icon key on browser ' + b.name);
      if (b.icon !== null) assert.match(b.icon, /^data:image\/png;base64,[A-Za-z0-9+/=]+$/);
    }
    assert.ok(j.storage.system && j.storage.system.sizeGB > 0);
    // Memory is what is installed (the chips), not what Windows can use after built-in graphics
    // takes its share: an 8 GB PC must not read 7 GB.
    const mem = spawnSync('powershell.exe', ['-NoProfile', '-Command',
      '$s = 0; foreach ($m in @(Get-CimInstance Win32_PhysicalMemory)) { $s += [double]$m.Capacity }; $u = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory; "$s $u"'],
    { encoding: 'utf8', timeout: 60000 });
    const [chips, usable] = mem.stdout.trim().split(/\s+/).map(Number);
    assert.equal(j.device.ramGB, Math.round(Math.max(chips || 0, usable) / 1073741824 * 10) / 10, 'installed memory');
    assert.ok(j.device.ramGB >= Math.floor(usable / 1073741824 * 10) / 10, 'never less than usable memory');
    assert.ok(Array.isArray(j.software.extensions) && Array.isArray(j.software.browserProfiles));
    for (const e of j.software.extensions) {
      assert.deepEqual(Object.keys(e).sort(), ['browser', 'enabled', 'icon', 'id', 'name', 'overrides', 'profile', 'user', 'version']);
      assert.ok(Array.isArray(e.overrides) && e.overrides.every((o) => ['search', 'homepage', 'startup', 'newtab'].includes(o)));
      assert.ok(e.enabled === null || typeof e.enabled === 'boolean');
      if (e.icon !== null) { assert.match(e.icon, DATA_URI_RE); assert.ok(e.icon.length < 20000); }
    }
    assert.ok(j.software.extensions.length <= 200);
    for (const b of j.software.browserProfiles) {
      assert.deepEqual(Object.keys(b).sort(), ['browser', 'notifications', 'profile', 'search', 'searchHost', 'user']);
      assert.ok(Array.isArray(b.notifications) && b.notifications.length <= 50);
      for (const n of b.notifications) assert.ok(typeof n === 'string' && !n.includes('://') && !n.includes(':') && !n.includes('*'), 'host only: ' + n);
    }
    assert.ok(j.network.active === null || typeof j.network.active === 'string');
    if (j.network.wifi !== null) {
      assert.deepEqual(Object.keys(j.network.wifi).sort(), ['band', 'channel', 'cipher', 'noise', 'phy', 'rateMbps', 'rssi', 'security', 'signal', 'ssid']);
      assert.notEqual(j.network.active, 'Ethernet');
    }
    // Windows' own functions (QacCoreNative) could be asked.
    assert.match(String(j.device.firmwareMode), /^(UEFI|Legacy BIOS)$/);
    assert.equal(typeof j.security.autoLogin.storedPassword, 'boolean');
    assert.ok(j.network.wifiBlocked === null || j.network.wifiBlocked === 'location');
    for (const k of ['servers', 'manual']) {
      assert.ok(Array.isArray(j.network.dns[k]) && j.network.dns[k].length <= 20 && j.network.dns[k].every((s) => typeof s === 'string'), 'dns ' + k);
    }
    assert.ok(Array.isArray(j.network.shares) && j.network.shares.length <= 30);
    for (const s of j.network.shares) { assert.deepEqual(Object.keys(s).sort(), ['name', 'path']); assert.ok(!s.name.endsWith('$')); }
    assert.equal(typeof j.network.proxy, 'object');
    assert.ok(j.network.proxy.enabled === null || typeof j.network.proxy.enabled === 'boolean');
    assert.ok(j.network.hosts && Array.isArray(j.network.hosts.entries) && j.network.hosts.entries.length <= 50);
    for (const h of j.network.hosts.entries) assert.deepEqual(Object.keys(h).sort(), ['host', 'ip']);
    assert.deepEqual(j.errors, [], 'no collection errors');
    // Accounts carry when they were last used (null when never), and the review reads them.
    assert.ok(j.accounts.length > 0);
    for (const acc of j.accounts) {
      assert.ok('lastLogon' in acc && 'profileLastUsed' in acc, 'last-use fields for ' + acc.name);
      for (const k of ['lastLogon', 'profileLastUsed']) if (acc[k] !== null) assert.match(acc[k], /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
    }
    const rows = checksOf(j);
    assert.ok(rows.length > 15);
    if (j.accounts.some((acc) => acc.admin && acc.enabled)) assert.ok(rows.find((c) => c.id === 'admins'), 'administrator accounts row');
    assert.ok(typeof Engine.score(rows).pct === 'number');

  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('Windows collector: extensions and browser settings from a fixture profile folder', { skip: process.platform !== 'win32' && 'Windows only', timeout: 300000 }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-winx-'));
  const scan = path.join(tmp, 'scan.json');
  const profiles = path.join(tmp, 'Users');
  buildChromeFixture(path.join(profiles, 'pat', 'AppData', 'Local', 'Google', 'Chrome', 'User Data'));
  buildFirefoxFixture(path.join(profiles, 'pat', 'AppData', 'Roaming', 'Mozilla', 'Firefox', 'Profiles'));
  buildEdgeFixture(path.join(profiles, 'pat', 'AppData', 'Local', 'Microsoft', 'Edge', 'User Data'));
  fs.mkdirSync(path.join(profiles, 'sam'), { recursive: true });
  // winget upgrade output: progress spinner, a truncated name, an unknown version, the footer, and a
  // second table of packages that need explicit targeting.
  const wingetFile = path.join(tmp, 'winget.txt');
  fs.writeFileSync(wingetFile, '   - \r   \\ \r' + 'Name                                   Id                    Version  Available\r\n' + '-'.repeat(80) + '\r\n' +
    'Git                                    Git.Git               2.55.0.3 2.56.1.2\r\n' +
    'Microsoft Visual C++ v14 Redistributa\u2026 Microsoft.VCRedist.2015+.x64 14.50.35719.0 14.52.37029.0\r\n' +
    'Python Launcher                        Python.Launcher       < 3.14.7 3.15.3\r\n' +
    'Zoom Workplace (64-bit)                Zoom.Zoom             6.0.4 (38135) 7.2.0 (41234)\r\n' +
    '4 upgrades available.\r\n\r\n1 package(s) have version numbers that cannot be determined. Use --include-unknown to see all results.\r\n' +
    'The following packages have an upgrade available, but require explicit targeting for upgrade:\r\n' +
    'Name    Id          Version Available\r\n' + '-'.repeat(40) + '\r\n' + 'Node.js OpenJS.NodeJS 24.18.0 24.22.3\r\n', 'utf8');
  try {
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'),
      '-Ui', '-NoOpen', '-ScanFile', scan, '-SkipUpdateScan', '-ProfilesDir', profiles, '-AppUpdatesFile', wingetFile], { encoding: 'utf8', timeout: 140000, cwd: tmp });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const j = readJson(scan);
    assert.equal(j.collector.version, fs.readFileSync(path.join(__dirname, '..', 'VERSION'), 'utf8').trim(), 'the app\'s version');
    assert.deepEqual(j.software.appUpdates, { tool: 'winget', checked: true, reason: null, detail: null, list: [
      { name: 'Git', id: 'Git.Git', version: '2.55.0.3', available: '2.56.1.2' },
      { name: 'Microsoft Visual C++ v14 Redistributa\u2026', id: 'Microsoft.VCRedist.2015+.x64', version: '14.50.35719.0', available: '14.52.37029.0' },
      { name: 'Python Launcher', id: 'Python.Launcher', version: '< 3.14.7', available: '3.15.3' },
      { name: 'Zoom Workplace (64-bit)', id: 'Zoom.Zoom', version: '6.0.4 (38135)', available: '7.2.0 (41234)' },
      { name: 'Node.js', id: 'OpenJS.NodeJS', version: '24.18.0', available: '24.22.3' }] });
    assertExtensions(j.software.extensions, EXPECT_EXTENSIONS.concat([EXPECT_FIREFOX]));
    assert.deepEqual(j.software.browserProfiles, [EXPECT_PROFILE, EXPECT_EDGE]);
    assert.ok(!JSON.stringify(j).includes('guest.example') && !JSON.stringify(j).includes('blocked.example'));
    assert.deepEqual(j.errors, []);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

// Runs parts of the Windows check with stand-ins for what it asks Windows: all functions of the script and
// its empty results, then the stand-ins, then the named sections, then `print` (a PowerShell expression),
// whose value comes back read from JSON. With cases (each a list of lines to run first) the sections run
// once for each, and a list comes back.
const WIN_CHECK = path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1');
function winSections(standIns, sections, print, cases) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-part-'));
  const once = (lines) => ['foreach ($r in $reset) { . $r }'].concat(lines, sections.map((s) => ". $parts['" + s + "'] 6>$null"),
    ["if ($script:Errors.Count) { throw ($script:Errors -join '; ') }", '[void]$results.Add((' + print + '))']);
  try {
    const script = path.join(tmp, 'run.ps1');
    fs.writeFileSync(script, [
      '$dir = $PSScriptRoot; $script:Errors = New-Object System.Collections.ArrayList; $IsAdmin = $true; $HasCim = $true; $Ui = $false',
      '$ast = [Management.Automation.Language.Parser]::ParseFile($env:QAC_T_CHECK, [ref]$null, [ref]$null)',
      '$parts = @{}; $reset = @(); $results = New-Object System.Collections.ArrayList',
      'foreach ($s in $ast.EndBlock.Statements) {',
      '  $code = [scriptblock]::Create($s.Extent.Text)',
      '  if ($s -is [Management.Automation.Language.FunctionDefinitionAst]) { . $code }',
      "  elseif ($s.Extent.Text -match '^\\$(device|osInfo|storage|battery|updates|security|accounts|software|network|backup|win11) = ') { $reset += $code }",
      "  elseif ($s.Extent.Text -match \"^Invoke-Section '([^']+)'\") { $parts[$Matches[1]] = $code }",
      '}'].concat(sections.map((s) => "if (-not $parts['" + s + "']) { throw 'no section " + s + "' }"),
      cases ? standIns.concat(...cases.map(once)) : once(standIns),
      "'RESULT ' + [regex]::Replace(((ConvertTo-QacCoreJson $results) -replace '\\r?\\n *', ''), '[^ -~]', { param($c) '\\u{0:x4}' -f [int][char]$c.Value })", '').join('\r\n'), 'utf8');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', timeout: 100000, env: Object.assign({}, process.env, { QAC_T_CHECK: WIN_CHECK }) });
    const line = r.stdout.split(/\r?\n/).find((l) => l.startsWith('RESULT '));
    assert.ok(line, r.stderr + r.stdout);
    const got = JSON.parse(line.slice(7));
    return cases ? got : got[0];
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}
const winOnly = { skip: process.platform !== 'win32' && 'Windows only', timeout: 120000 };

// Regions that count years from another start (Thai, Persian, Arabic) or write the time as 19.05.09 (Finnish).
test('Windows collector: dates are saved in one form, whatever the region of the PC', winOnly, () => {
  const got = winSections([
    '$dates = @{}',
    "$standIn = { param($Culture) [Threading.Thread]::CurrentThread.CurrentCulture = New-Object Globalization.CultureInfo($Culture)",
    "  $when = [datetime]::SpecifyKind([datetime]'2026-12-21T19:05:09', 'Utc')",
    '  $dates[$Culture] = @((Format-IsoDate $when), (ConvertTo-IsoDate $when), (ConvertTo-QacCoreJson $when).Trim(\'"\')) }',
    "foreach ($c in 'en-CA', 'th-TH', 'fa-IR', 'ar-SA', 'fi-FI', 'en-DK') { & $standIn $c }",
    "[Threading.Thread]::CurrentThread.CurrentCulture = New-Object Globalization.CultureInfo('en-CA')"], [], '$dates');
  assert.deepEqual(Object.keys(got).sort(), ['ar-SA', 'en-CA', 'en-DK', 'fa-IR', 'fi-FI', 'th-TH']);
  for (const c of Object.keys(got)) assert.deepEqual(got[c], ['2026-12-21T19:05:09Z', '2026-12-21T19:05:09Z', '2026-12-21T19:05:09Z'], c);
  // Every date of the script goes through that one function.
  assert.equal(fs.readFileSync(WIN_CHECK, 'utf8').split("ToString('yyyy").length, 2);
});

// While another program reads the licence, Windows answers with nothing, and no error.
test('Windows collector: "not activated" is saved only when Windows says so, not when it gives no answer', winOnly, () => {
  const got = winSections([
    'function Start-Sleep { }',
    'function L($Name, $Status) { New-Object psobject -Property @{ Name = $Name; LicenseStatus = $Status } }',
    'function Get-Wmi { $script:asked++; if ($asked -gt $busy) { & $licences } }'], ['Activation'], '@{ os = $osInfo; asked = $asked }', [
    ["$asked = 0; $busy = 2; $licences = { L 'Windows(R), Core edition' 1; L 'Windows(R), Client-ESU-Year1 add-on for Core' 1 }"],
    ['$asked = 0; $busy = 99'], ["$asked = 0; $busy = 0; $licences = { L 'Windows(R), Core edition' 5 }"]]);
  assert.deepEqual(got, [{ asked: 3, os: { activated: true, esuLicenses: [{ licensed: true, name: 'Windows(R), Client-ESU-Year1 add-on for Core' }] } },
    { asked: 5, os: {} }, { asked: 1, os: { activated: false, esuLicenses: [] } }]);
});

// Get-HotFix has no titles, so the .NET update is known there by its KB number. Windows' own record of its
// packages (name, state, time) says more than both when it has the monthly update.
test('Windows collector: updates of .NET and Office are not taken for Windows updates', winOnly, () => {
  const pkg = (name, state, iso) => {
    const t = iso && BigInt(Date.parse(iso)) * 10000n + 116444736000000000n;
    return "'Package_for_" + name + "' = @{ CurrentState = " + state + (iso ? '; InstallTimeHigh = ' + (t >> 32n) + '; InstallTimeLow = ' + BigInt.asIntN(32, t) : '') + ' }';
  };
  const [titles, record] = winSections([
    "function Upd($Title, $Date, $Code = 2) { New-Object psobject -Property @{ Title = $Title; Date = [datetime]$Date; ResultCode = $Code } }",
    '$hist = @(',
    "  (Upd '2026-12 Extended Security Updates (ESU) Licensing Preparation Package for Windows 10 Version 22H2 for x64-based Systems (KB5126256)' '2026-12-17'),",
    "  (Upd '2026-12 Servicing Stack Update for Windows 10 Version 22H2 for x64-based Systems (KB5070004)' '2026-12-16'),",
    "  (Upd '2026-12 .NET 10.0.2 Security Update for x64 Client (KB5070001)' '2026-12-15'),",
    "  (Upd '.NET Framework Security Update (KB5070002)' '2026-12-14'),",
    "  (Upd 'Security Update for Microsoft Office 2016 (KB5002001) 32-Bit Edition' '2026-12-13'),",
    "  (Upd 'Security Update for Microsoft Excel 2016 (KB5002002) 32-Bit Edition' '2026-12-12'),",
    "  (Upd '2026-12 Cumulative Update for Windows 11 (KB5070003)' '2026-12-11' 4),",
    "  (Upd 'Security Update (KB5060001) (26200.7462)' '2026-04-14'),",
    "  (Upd '2026-03 Cumulative Update for Windows 11, version 25H2 for x64-based Systems (KB5050001)' '2026-03-10'))",
    'function New-Object { param($ComObject)',
    '  $s = Microsoft.PowerShell.Utility\\New-Object psobject',
    "  $s | Add-Member ScriptMethod CreateUpdateSearcher { $this }",
    '  $s | Add-Member ScriptMethod GetTotalHistoryCount { $hist.Count }',
    '  $s | Add-Member ScriptMethod QueryHistory { , $hist }',
    '  return $s }',
    "function Get-HotFix { $updates.asked = $true; foreach ($h in @('KB5126256', '2026-12-17'), @('KB5070004', '2026-12-16'), @('KB5070002', '2026-12-14'), @('KB5060001', '2026-04-14'), @('KB5050001', '2026-03-10')) { Microsoft.PowerShell.Utility\\New-Object psobject -Property @{ HotFixID = $h[0]; InstalledOn = [datetime]$h[1] } } }",
    "function Get-Item { if (-not $packages) { throw 'no record' }",
    '  $s = Microsoft.PowerShell.Utility\\New-Object psobject',
    '  $s | Add-Member ScriptMethod GetSubKeyNames { @($packages.Keys) }',
    '  $s | Add-Member ScriptMethod OpenSubKey { param($Name) $k = Microsoft.PowerShell.Utility\\New-Object psobject',
    '    $k | Add-Member NoteProperty Values $packages[$Name]; $k | Add-Member ScriptMethod GetValue { param($Name) $this.Values[$Name] } -PassThru }',
    '  return $s }'],
  ['Update history'], '$updates', [['$packages = $null'], ['$packages = @{ ' + [
    pkg('RollupFix~31bf3856ad364e35~amd64~~19041.6332.1.4', 80, '2026-09-08T18:00:00Z'), pkg('RollupFix~31bf3856ad364e35~amd64~~19041.6456.1.10', 112, '2026-05-12T17:00:00Z'),
    pkg('RollupFix~31bf3856ad364e35~amd64~~19041.6466.1.2', 96, '2026-12-18T10:00:00Z'), pkg('RollupFix~31bf3856ad364e35~amd64~~19041.1.1.0', 112),
    pkg('KB5126256~31bf3856ad364e35~amd64~~19041.6500.1.1', 112, '2026-12-17T10:00:00Z'), pkg('DotNetRollup_481~31bf3856ad364e35~amd64~~10.0.9344.1', 112, '2026-12-14T10:00:00Z')].join('; ') + ' }']]);
  assert.equal(titles.lastInstalled.slice(0, 10), '2026-04-14');
  assert.equal(titles.recent.length, 8, 'the list of recent updates still has them');
  assert.equal(record.lastInstalled, '2026-05-12T17:00:00Z', 'the newest one that is in use');
  assert.deepEqual([titles.asked, record.asked], [true, undefined], 'the slow list of hotfixes is only asked when it is needed');
});

test('Windows collector: the firewall is off when its service is stopped or gone, whatever its settings say', winOnly, () => {
  const [off, gone, on, noAnswer] = winSections([
    "function Get-Wmi($Class) { if ($Class -eq 'Win32_Service') { & $state } }",
    "function Get-NetFirewallProfile { throw 'the service does not answer' }",
    'function Get-RegValue { 1 }'], ['Firewall'], '$security.firewall',
  [["$state = { @{ State = 'Stopped' } }"], ['$state = { }'], ["$state = { @{ State = 'Running' } }"], ["$state = { throw 'no answer' }"]]);
  for (const s of [off, gone]) assert.deepEqual([s.enabled, s.profiles], [false, { Domain: false, Private: false, Public: false }]);
  for (const s of [on, noAnswer]) assert.deepEqual([s.enabled, s.profiles], [true, { Domain: true, Private: true, Public: true }]);
});

// Three drives: the warning belongs to the one it names ("<device id>_0"), not to the Windows drive.
test('Windows collector: a drive that warns it may fail is saved with its own name', winOnly, () => {
  const [s, lost] = winSections([
    'function P($h) { New-Object psobject -Property $h }',
    'function Get-Wmi($Class) { switch ($Class) {',
    "  'Win32_LogicalDisk' { P @{ DeviceID = $env:SystemDrive; Size = 500GB; FreeSpace = 200GB; FileSystem = 'NTFS' } }",
    "  'Win32_DiskDrive' { P @{ Index = 0; PNPDeviceID = 'SCSI\\DISK&VEN_NVME&PROD_FAST\\5&1&0&000000' }; P @{ Index = 1; PNPDeviceID = 'SCSI\\DISK&VEN_WDC&PROD_OLD\\4&2&0&010000' } }",
    "  'MSStorageDriver_FailurePredictStatus' { P @{ InstanceName = 'SCSI\\Disk&Ven_NVMe&Prod_Fast\\5&1&0&000000_0'; PredictFailure = $false }; P @{ InstanceName = $warns; PredictFailure = $true } } } }",
    'function Get-Partition { P @{ DiskNumber = 0 } }',
    "function Get-PhysicalDisk { foreach ($i in 0, 1) { P @{ DeviceId = \"$i\"; FriendlyName = @('Fast SSD', 'Old Drive')[$i]; MediaType = @('SSD', 'HDD')[$i]; BusType = 'SATA'; HealthStatus = 'Healthy'; Size = 1TB } } }",
    'function Get-StorageReliabilityCounter { process { P @{ Wear = 1 } } }'], ['Storage'], '$storage',
  [["$warns = 'SCSI\\Disk&Ven_WDC&Prod_Old\\4&2&0&010000_0'"], ["$warns = 'USBSTOR\\Disk&Ven_Other\\7&9_0'"]]);
  assert.deepEqual(s.disks.map((d) => [d.name, d.system, d.predictFailure]), [['Fast SSD', true, false], ['Old Drive', false, true]]);
  assert.equal(s.system.predictFailure, false);
  assert.ok(!('smartPredictFailure' in s));
  // A warning from a drive that is not in the list still counts.
  assert.deepEqual([lost.disks.map((d) => d.predictFailure), lost.smartPredictFailure], [[false, null], true]);
});

test('Windows collector: of two batteries the one that holds the least is saved, and no count of 0 charges', winOnly, () => {
  const pack = (name, design, full, cycles) => '<Battery><Manufacturer>' + name + '</Manufacturer><DesignCapacity>' + design + '</DesignCapacity><FullChargeCapacity>' + full + '</FullChargeCapacity><CycleCount>' + cycles + '</CycleCount></Battery>';
  const [two, one] = winSections([
    'function Get-Wmi { New-Object psobject -Property @{ EstimatedChargeRemaining = 80 } }',
    "function powercfg.exe { [IO.File]::WriteAllText($args[-1], '<BatteryReport><Batteries>' + $xml + '</Batteries></BatteryReport>') }"], ['Battery'], '$battery',
  [["$xml = '" + pack('Good', 23940, 21100, 41) + pack('Worn', 23760, 5200, 700) + "'"], ["$xml = '" + pack('Only', 50000, 36000, 0) + "'"]]);
  assert.deepEqual([two.manufacturer, two.designCapacity, two.fullChargeCapacity, two.cycleCount, two.batteries], ['Worn', 23760, 5200, 700, 2]);
  assert.deepEqual([one.manufacturer, one.fullChargeCapacity, one.batteries, 'cycleCount' in one], ['Only', 36000, 1, false]);
});

// The search for waiting updates, with something else in place of Windows Update's answer. It runs in a
// process of its own, so the stand-in goes into the script's text.
function waitingUpdates(answer) {
  const src = fs.readFileSync(WIN_CHECK, 'utf8').replace(/\r\n/g, '\n');
  const block = /\nif \(\$SkipUpdateScan\) \{\n[\s\S]*?\n\}\n(?=\n# -+ security --)/.exec(src);
  assert.ok(block, 'the waiting updates part');
  const ask = "$searcher.Search('IsInstalled=0 and IsHidden=0')";
  assert.ok(block[0].includes(ask));
  return '. { ' + block[0].replace(ask, () => answer).replace(/\n/g, '\r\n') + ' } 6>$null';
}

test('Windows collector: only updates that Windows itself would install count as waiting', winOnly, () => {
  const upd = (title, more) => Object.assign({ Title: title, Type: 1, BrowseOnly: false, AutoSelectOnWebSites: true, MsrcSeverity: '', KBArticleIDs: ['5070001'], Categories: [{ Name: 'Security Updates', CategoryID: '0fa1201d-4330-4fa8-8ae9-b877473b6441' }] }, more);
  const list = [upd('Security Update (KB5070001) (26200.7462)'), upd('Contoso - Net - 1.2.3.4', { Type: 2, KBArticleIDs: [] }),
    upd('Preview Update (KB5070009) (26200.7500)', { BrowseOnly: true }), upd('Contoso - Firmware - 2.0', { Type: 2, AutoSelectOnWebSites: false }),
    upd('Windows 11, version 26H2'), upd('Feature update', { Categories: [{ Name: 'Upgrades', CategoryID: '3689BDC8-B205-4AF4-8D4A-A63924C5E9D5' }] }),
    upd('Security Intelligence-Update f\\u00fcr Microsoft Defender Antivirus \\u2013 KB2267602 (Version 1.443.12.0)'),
    upd('Virus list', { Categories: [{ Name: 'Definition Updates', CategoryID: 'E0789628-CE08-4437-BE74-2495B842F43B' }] })];
  const got = winSections(['$SkipUpdateScan = $false; $UpdateScanTimeoutSec = 60', waitingUpdates("(New-Object psobject -Property @{ ResultCode = 2; Updates = @(ConvertFrom-Json '" + JSON.stringify(list) + "') | ForEach-Object { $_ } })")], [], '$updates');
  assert.equal(got.scanned, true, got.scanError);
  assert.deepEqual(got.pending.map((p) => [p.title, p.kb, p.driver]), [['Security Update (KB5070001) (26200.7462)', 'KB5070001', false], ['Contoso - Net - 1.2.3.4', '', true]]);
});

// An answer is the result code of the search (2: it all went well, 3: only partly) with the titles found, or an
// error. An update server that is gone gives an error, unless Microsoft is asked in its place.
test('Windows collector: a search for updates that went wrong is not "none waiting"; a former work PC asks Microsoft', winOnly, () => {
  const found = (code, title) => '(New-Object psobject -Property @{ ResultCode = ' + code + '; Updates = @(' + (title ? "(New-Object psobject -Property @{ Title = '" + title + "'; AutoSelectOnWebSites = $true })" : '') + ') })';
  const error = (code) => "(& { throw (New-Object Runtime.InteropServices.COMException('Exception from HRESULT: " + code + "', [int]'" + code + "')) })";
  const gone = '$(if ($searcher.ServerSelection -eq 2) { ' + found(2, 'From Microsoft') + ' } else { ' + error('0x8024402C') + ' })';
  const pc = (server, domain, entra, enrolled) => '$server = ' + server + '; $domain = $' + !!domain + '; $entra = $' + !!entra + '; [QacCoreNative]::Enrolled = $' + !!enrolled;
  const cases = [[found(2)], [found(3)], [found(3, 'One')], [error('0x80244022')], [error('0x80240438')], [gone, 1], [gone, 1, true], [error('0x80072F8F')]];
  const got = winSections(['$SkipUpdateScan = $false; $UpdateScanTimeoutSec = 60',
    'function Start-Sleep { Microsoft.PowerShell.Utility\\Start-Sleep -Milliseconds 100 }',
    "Add-Type -TypeDefinition 'public static class QacCoreNative { public static bool Enrolled; }'",
    "function Get-RegValue($Path, $Name) { if ($Name -eq 'UseWUServer') { $server } }",
    "function Get-Wmi { if ($domain -eq 'no answer') { throw 'no answer' }; New-Object psobject -Property @{ PartOfDomain = $domain } }",
    "function Get-ChildItem($LiteralPath, $ErrorAction) { if ($entra -and $LiteralPath -like '*\\CloudDomainJoin\\JoinInfo') { 'joined' } }"], [],
  '@{ scanned = $updates.scanned; titles = @($updates.pending | ForEach-Object { $_.title }); error = $updates.scanError; detail = $updates.scanDetail; rule = @($rule) }',
  cases.map(([answer, server, domain], i) => ['$rule = @()'].concat(i ? [] : [
    ...[[], [1, true], [1, false, true], [1, false, false, true]].map((p) => pc(p[0] || '$null', ...p.slice(1)) + '; $rule += Test-ManagedPc'), "$domain = 'no answer'; $rule += Test-ManagedPc"],
  pc(server || '$null', domain), waitingUpdates(answer))));
  assert.deepEqual(got[0].rule, [false, true, true, true, true], 'nobody; a domain, Entra, device management; no answer');
  const ERROR = 'Windows Update gave an error';
  const OFFLINE = 'This PC is not connected to the internet';
  assert.deepEqual(got.map((u) => [u.scanned, u.titles, u.error]), [[true, [], null], [false, [], ERROR], [true, ['One'], null], [false, [], ERROR], [false, [], OFFLINE],
    [true, ['From Microsoft'], null], [false, [], OFFLINE], [false, [], 'The date or time on this PC looks wrong']]);
  assert.equal(got[1].detail, 'The search was only partly done (result code 3)');
});

test('Windows collector: a Windows Update search that hangs is ended at the time limit', winOnly, () => {
  const got = winSections(['$SkipUpdateScan = $false; $UpdateScanTimeoutSec = 6; $sw = [Diagnostics.Stopwatch]::StartNew()',
    'function Stop-Process($Id, [switch]$Force, $ErrorAction) { $script:ended = $Id; Microsoft.PowerShell.Management\\Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue }',
    waitingUpdates('[Threading.Thread]::Sleep(60000)'), '$sw.Stop(); Start-Sleep -Milliseconds 500'],
  [], '@{ seconds = $sw.Elapsed.TotalSeconds; error = $updates.scanError; scanned = $updates.scanned; left = [bool](Get-Process -Id $ended -ErrorAction SilentlyContinue) }');
  assert.ok(got.seconds < 40, 'done in ' + got.seconds + ' s');
  assert.deepEqual([got.error, got.scanned, got.left], ['Windows Update took too long to answer', false, false]);
});

test('Windows collector: winget that cannot read its list was not checked; one from before 1.4 is asked its own way', winOnly, () => {
  const cmd = (name, lines) => "[IO.File]::WriteAllText((Join-Path $dir '" + name + ".cmd'), (@('" + lines.join("', '") + "') -join \"`r`n\"))";
  const got = winSections([
    cmd('bad0', ['@echo Failed when searching source: winget', '@exit /b 0']),
    cmd('bad1', ['@echo Failed when opening source(s); try the source reset command if the problem persists.', '@exit /b -1978335212']),
    cmd('bad2', ['@echo Fehler beim Durchsuchen der Quelle. Ergebnisse werden nicht einbezogen: winget', '@exit /b 0']),
    cmd('none', ['@echo No installed package found matching input criteria.', '@exit /b -1978335212']),
    cmd('old', ['@if "%4"=="--disable-interactivity" (echo Windows Package Manager v1.2.10271& exit /b -1978335230)', '@echo Name Id Version Available', '@echo ------------------------------', '@echo Git Git.Git 2.40 2.41', '@exit /b 0']),
    '$out = @{}', "foreach ($n in 'bad0', 'bad1', 'bad2', 'none', 'old') { $out[$n] = Invoke-WingetUpgrade (Join-Path $dir ($n + '.cmd')) }"], [], '$out');
  for (const n of ['bad0', 'bad1', 'bad2']) assert.deepEqual([got[n].checked, got[n].reason, got[n].list], [false, 'failed', []], n);
  assert.deepEqual([got.none.checked, got.none.reason, got.none.list], [true, null, []]);
  assert.deepEqual([got.old.checked, got.old.reason, got.old.list], [true, null, [{ name: 'Git', id: 'Git.Git', version: '2.40', available: '2.41' }]]);
});

test('Windows collector: a proxy in any signed-in account is seen, and a redirected website after a long block list', winOnly, () => {
  const got = winSections([
    "function Get-UserHives { 'Registry::HKEY_USERS\\ADMIN', 'Registry::HKEY_USERS\\ROBIN', 'Registry::HKEY_USERS\\PAT', 'Registry::HKEY_USERS\\SAM' }",
    'function Get-ItemProperty($LiteralPath, $ErrorAction) { $script:asked += @($LiteralPath)',
    "  if ($LiteralPath -match 'PAT') { New-Object psobject -Property @{ ProxyEnable = 1; ProxyServer = '203.0.113.7:8080'; AutoConfigURL = '' } }",
    // Switched on, but without an address: it does nothing.
    "  elseif ($LiteralPath -match 'ADMIN') { New-Object psobject -Property @{ ProxyEnable = 1; ProxyServer = ''; AutoConfigURL = '' } }",
    '  else { New-Object psobject -Property @{ ProxyEnable = 0; ProxyServer = \'old.example:80\'; AutoConfigURL = $null } } }',
    "$env:SystemRoot = $dir; [void][IO.Directory]::CreateDirectory((Join-Path $dir 'System32\\drivers\\etc'))",
    '$lines = @(\'# hosts\', "127.0.0.1`tlocalhost", \'::1 localhost\', \'192.168.1.20 printer.home # upstairs\') + @(1..60 | ForEach-Object { "100.101.102.$_ device$_" }) + @(1..20000 | ForEach-Object { "0.0.0.0 ads$_.example" }) + @(\'  203.0.113.9   www.bank.example login.bank.example\', \'#203.0.113.9 off.example\')',
    "[IO.File]::WriteAllLines((Join-Path $dir 'System32\\drivers\\etc\\hosts'), [string[]]$lines); $sw = [Diagnostics.Stopwatch]::StartNew()"],
  ['Network settings'], '@{ proxy = $network.proxy; hosts = $network.hosts; asked = $asked.Count; seconds = $sw.Elapsed.TotalSeconds }');
  assert.deepEqual(got.proxy, { enabled: true, server: '203.0.113.7:8080', autoConfigUrl: null });
  assert.equal(got.asked, 3, 'stops at the first account with a proxy');
  assert.equal(got.hosts.total, 20063);
  assert.equal(got.hosts.entries.length, 50);
  assert.deepEqual(got.hosts.entries.slice(0, 4), [{ ip: '203.0.113.9', host: 'www.bank.example' }, { ip: '203.0.113.9', host: 'login.bank.example' },
    { ip: '192.168.1.20', host: 'printer.home' }, { ip: '100.101.102.1', host: 'device1' }]);
  assert.ok(got.seconds < 15, 'a long hosts file is read in ' + got.seconds + ' s');
});

// Reading a whole registry key fails when one number in it has the wrong size (regedit: "invalid DWORD value").
test('Windows collector: a damaged number in one program\'s entry does not lose the list of programs', winOnly, () => {
  const got = winSections([
    "$entries = [ordered]@{ First = @{ DisplayName = 'First App'; DisplayVersion = '1.0' }; Damaged = @{ DisplayName = 'Damaged App'; DisplayVersion = '2.0'; EstimatedSize = [long]5 }",
    "  '{01234567-89AB-CDEF-0123-456789ABCDEF}' = @{ DisplayName = 'Last App'; DisplayVersion = '3.0' } }",
    'function Get-UserHives { }',
    "function Test-Path($Path) { $Path -notlike '*WOW6432Node*' }",
    'function Get-ChildItem { foreach ($n in $entries.Keys) { $k = New-Object psobject -Property @{ PSPath = $n; PSChildName = $n; Values = $entries[$n] }',
    '  $k | Add-Member ScriptMethod GetValueNames { @($this.Values.Keys) }; $k | Add-Member ScriptMethod GetValue { param($Name) $this.Values[$Name] } -PassThru } }',
    "function Get-ItemProperty($LiteralPath, $Path, $Name, $ErrorAction) { if ($LiteralPath -eq 'Damaged') { throw (New-Object InvalidCastException 'Specified cast is not valid.') }",
    "  if ($LiteralPath) { New-Object psobject -Property $entries[$LiteralPath] } elseif ($Path -like '*\\Installer\\Products\\76543210BA98FEDC1032547698BADCFE') { New-Object psobject -Property @{ ProductIcon = 'C:\\last.ico' } } }",
    'function Get-AppIconUri($File) { $File }'], ['Installed programs'], '$software.apps');
  assert.deepEqual(got.map((a) => [a.name, a.version, a.icon]), [['Damaged App', '2.0', null], ['First App', '1.0', null], ['Last App', '3.0', 'C:\\last.ico']]);
});

// The connection in use, its Wi-Fi and its DNS, with made-up network cards: one result for each case
// [cards, wifi, dns]. wifi: Windows' answer (WLAN_CONNECTION_ATTRIBUTES, 604 bytes) as [auth, cipher], or
// Windows' error number.
function winNetwork(...cases) {
  const ps = (o) => '@{ ' + Object.entries(o).map(([k, v]) => k + ' = ' + (Array.isArray(v) ? '@(' + v.map((x) => "'" + x + "'").join(', ') + ')' : v === null ? '$null' : typeof v === 'number' ? v : "'" + v + "'")).join('; ') + ' }';
  return winSections([
    'Add-Type -TypeDefinition \'public static class QacCoreNative { public static byte[] Raw; public static uint Code; public static int Asked; public static byte[] WifiConnection(out uint error) { Asked++; error = Code; return Raw; } }\'',
    'function Set-Wifi($Kind, $Cipher) {',
    '  $raw = New-Object byte[] 604; $name = [Text.Encoding]::UTF8.GetBytes("Caf$([char]0xE9) Wi-Fi")',
    '  foreach ($p in @(0, 1), @(520, $name.Length), @(576, 82), @(588, 1), @(596, $Kind), @(600, $Cipher)) { [BitConverter]::GetBytes([int]$p[1]).CopyTo($raw, $p[0]) }',
    '  $name.CopyTo($raw, 524); [QacCoreNative]::Raw = $raw; [QacCoreNative]::Code = 0 }',
    'function Get-Wmi($Class, $Namespace, $Filter) { switch ($Class) {',
    "  'Win32_NetworkAdapterConfiguration' { foreach ($c in $cards) { New-Object psobject -Property $c } }",
    "  'Win32_NetworkAdapter' { $i = [int]($Filter -replace '\\D', ''); New-Object psobject -Property @{ NetConnectionID = $cards[$i].Name; Name = $cards[$i].Description; AdapterType = 'Ethernet 802.3'; PNPDeviceID = $(if ($cards[$i].Name -match 'VPN') { 'ROOT\\NET\\0000' } else { 'PCI\\VEN_8086&DEV_06F0' }) } } } }",
    "function Get-RegValue($Path, $Name) { $dns[($Path -replace '.*\\\\Services\\\\(\\w+)\\\\.*\\{(.*)\\}$', '$1_$2_') + $Name] }"],
  ['Network connection'], '@{ net = $network; asked = [QacCoreNative]::Asked }', cases.map(([cards, wifi, dns]) => [
    '[QacCoreNative]::Asked = 0; ' + (typeof wifi === 'number' ? '[QacCoreNative]::Raw = $null; [QacCoreNative]::Code = ' + wifi : 'Set-Wifi ' + wifi.join(' ')),
    '$cards = @(' + cards.map((c, i) => ps({ Index: i, SettingID: '{card' + i + '}', Description: c.desc || c.name, DefaultIPGateway: c.gw, IPConnectionMetric: c.metric, DNSServerSearchOrder: ['192.168.1.1'], Name: c.name })).join(', ') + ')',
    '$dns = ' + ps(dns || {})]));
}
const WIFI_CARD = { name: 'Wi-Fi', desc: 'Intel(R) Wi-Fi 6 AX201', gw: ['192.168.1.1'], metric: 35 };

test('Windows collector: Wi-Fi security in any language, and under a VPN', winOnly, () => {
  // A VPN before it: one that shows 0.0.0.0 as its gateway is not the connection in use; under another
  // one the Wi-Fi is still looked at. 5: location is turned off. On a cable the Wi-Fi beside it does not matter.
  const [open, wep, wpa3, wire, vpn, no, cable] = winNetwork([[WIFI_CARD], [1, 0]], [[WIFI_CARD], [1, 1]], [[WIFI_CARD], [9, 4]],
    [[WIFI_CARD, { name: 'HomeVPN', desc: 'WireGuard Tunnel', gw: ['0.0.0.0'], metric: 5 }], [7, 4]],
    [[WIFI_CARD, { name: 'WorkVPN', gw: ['10.8.0.1'], metric: 5 }], [1, 0]],
    [[WIFI_CARD], 5],
    [[WIFI_CARD, { name: 'Ethernet 2', desc: 'Intel(R) Ethernet', gw: ['192.168.1.1'], metric: 5 }], [1, 0]]);
  assert.equal(open.net.active, 'Wi-Fi');
  assert.deepEqual(open.net.wifi, { ssid: 'Caf\u00e9 Wi-Fi', security: 'Open', cipher: 'None', signal: 82, rssi: null, noise: null, channel: null, band: null, phy: null, rateMbps: null });
  assert.equal(wep.net.wifi.security, 'WEP', 'which Windows calls "Open", with a WEP password');
  assert.equal(wpa3.net.wifi.security, 'WPA3-Personal');
  assert.deepEqual([wire.net.active, wire.net.wifi.security], ['Wi-Fi', 'WPA2-Personal']);
  assert.deepEqual([vpn.net.active, vpn.net.wifi.security], ['WorkVPN', 'Open']);
  assert.deepEqual([no.net.active, no.net.wifi, no.net.wifiBlocked], ['Wi-Fi', null, 'location']);
  assert.deepEqual([cable.net.active, cable.net.wifi, cable.asked], ['Ethernet', null, 0]);
});

test('Windows collector: DNS set by hand is read for the connections in use only, also when set for one network, and not a VPN\'s own', winOnly, () => {
  const [{ net }] = winNetwork([[WIFI_CARD, { name: 'HomeVPN', gw: ['10.8.0.1'], metric: 5 }], [7, 4],
    { Tcpip_card0_NameServer: '', Tcpip_card0_ProfileNameServer: '203.0.113.53,203.0.113.54', Tcpip6_card0_NameServer: '2001:db8::53', Tcpip_card1_NameServer: '203.0.113.99', Tcpip_card9_NameServer: '103.86.96.100' }]);
  assert.deepEqual(net.dns, { servers: ['192.168.1.1'], manual: ['203.0.113.53', '203.0.113.54', '2001:db8::53'] });
});

test('Windows collector: a backup counts only while it runs: OneDrive with a sign-in, File History that is on, with its last date', winOnly, () => {
  // [signed in to OneDrive, [account, File History's state, its last save] ...]; 'pictures': only those are in OneDrive.
  const cases = [[false], [true], ['pictures'], [false, ['pat', 'Enabled', '2026-12-10 08:00']], [false, ['pat', 'Disabled', '2024-03-02 08:00']], [false, ['pat', 'Enabled', '']],
    [false, ['pat', 'Disabled', '2026-12-20'], ['robin', 'Enabled', '2026-12-01'], ['sam', 'Enabled', '2026-12-05']]];
  const got = winSections([
    '$IsAdmin = $false',
    "function Get-UserHives { 'Registry::HKEY_USERS\\S-1-5-21-1' }",
    "function Test-Path($LiteralPath, $ErrorAction) { if ($LiteralPath -like '*\\OneDrive\\Accounts') { return $true }; [IO.File]::Exists($LiteralPath) }",
    "function Get-ChildItem($LiteralPath, $ErrorAction) { New-Object psobject -Property @{ PSPath = 'account' } }",
    'function Get-ItemProperty($LiteralPath, $ErrorAction) {',
    "  if ($LiteralPath -eq 'account') { New-Object psobject -Property @{ UserFolder = $(if ($hasOneDrive) { 'C:\\Users\\pat\\OneDrive' }) } }",
    "  else { New-Object psobject -Property @{ Personal = ('C:\\Users\\pat\\' + $(if (-not $onlyPictures) { 'OneDrive\\' }) + 'Documents'); Desktop = ''; 'My Pictures' = 'C:\\Users\\pat\\OneDrive\\Pictures' } } }",
    'function Add-History($User, $Status, $Date) {',
    "  $p = Join-Path $home2 ($User + '\\AppData\\Local\\Microsoft\\Windows\\FileHistory\\Configuration'); [void][IO.Directory]::CreateDirectory($p); $users[$User] = $Date",
    '  [IO.File]::WriteAllText((Join-Path $p \'Config1.xml\'), "<DataProtectionUserConfig><DPFrequency>3600</DPFrequency><DPStatus>$Status</DPStatus></DataProtectionUserConfig>") }',
    "function Get-Wmi { foreach ($u in @($users.Keys) + 'none') { New-Object psobject -Property @{ Special = $false; LocalPath = (Join-Path $home2 $u); SID = $u } } }",
    "function Get-RegValue($Path, $Name) { $d = $users[($Path -replace '.*HKEY_USERS\\\\(\\w+)\\\\.*', '$1')]; if ($Name -eq 'ProtectedUpToTime' -and $d) { ([datetime]::SpecifyKind([datetime]$d, 'Utc')).ToFileTimeUtc() } }"],
  ['Backup'], '$backup', cases.map(([signedIn, ...history], i) => ['$hasOneDrive = $' + !!signedIn + '; $onlyPictures = $' + (signedIn === 'pictures') + "; $users = @{}; $home2 = Join-Path $dir 'case" + i + "'"]
    .concat(history.map((h) => "Add-History '" + h.join("' '") + "'"))));
  const none = { oneDriveSignedIn: false, oneDriveFolderBackup: false, fileHistoryConfigured: false };
  assert.deepEqual(got.slice(0, 3), [none, { oneDriveSignedIn: true, oneDriveFolderBackup: true, fileHistoryConfigured: false }, { oneDriveSignedIn: true, oneDriveFolderBackup: false, fileHistoryConfigured: false }]);
  assert.deepEqual(got.slice(3).map((b) => [b.fileHistoryConfigured, b.fileHistoryOn, b.fileHistoryLast]), [
    [true, true, '2026-12-10T08:00:00Z'], [true, false, '2024-03-02T08:00:00Z'], [true, true, null],
    [true, true, '2026-12-05T00:00:00Z']], 'of three accounts: one where it is on, with the latest save');
});

// (a damaged or very slow Windows Management service)
test('Windows collector: what Windows gave no answer about is not saved as "none"', winOnly, () => {
  const got = winSections(['$IsAdmin = $false', 'function Get-UserHives { }', "function Get-Wmi { if ($broken) { throw 'Timed out' } }"], ['Network connection', 'Backup'],
    '@{ dns = $network.dns; shares = $network.shares; fileHistory = $backup.fileHistoryConfigured }', [['$broken = $true'], ['$broken = $false']]);
  assert.deepEqual(got, [{ dns: null, shares: null, fileHistory: null }, { dns: { servers: [], manual: [] }, shares: [], fileHistory: false }]);
});

// Its folder was on a second drive that was taken out, or has failed; Windows still lists the account.
test('Windows collector: an account on a drive that is gone hides neither the backup of the others nor when they were last used', winOnly, () => {
  const got = winSections([
    "$IsAdmin = $false; $day = [datetime]::SpecifyKind([datetime]'2026-12-20', 'Utc').ToFileTimeUtc()",
    "$folders = @{ 1009 = 'NoDrive:\\Users\\Old'; 1001 = (Join-Path $dir 'pat') }",
    "$config = Join-Path $dir 'pat\\AppData\\Local\\Microsoft\\Windows\\FileHistory\\Configuration'; [void][IO.Directory]::CreateDirectory($config)",
    'function Get-UserHives { }',
    'function Get-LocalUser { foreach ($n in 1009, 1001) { New-Object psobject -Property @{ Name = "$n"; Enabled = $true; SID = "S-1-5-21-1-2-3-$n"; PasswordRequired = $true } } }',
    'function Get-ChildItem { foreach ($n in 1009, 1001) { New-Object psobject -Property @{ PSChildName = "S-1-5-21-1-2-3-$n"; PSPath = $n } } }',
    'function Get-ItemProperty($LiteralPath) { $p = @{ ProfileImagePath = $folders[$LiteralPath] }',
    '  if ($LiteralPath -eq 1001) { $b = [BitConverter]::GetBytes($day); $p.LocalProfileLoadTimeHigh = [BitConverter]::ToInt32($b, 4); $p.LocalProfileLoadTimeLow = [BitConverter]::ToInt32($b, 0) }; New-Object psobject -Property $p }',
    'function Get-Wmi { foreach ($n in 1009, 1001) { New-Object psobject -Property @{ Special = $false; LocalPath = $folders[$n]; SID = "$n" } } }',
    'function Get-RegValue { $day }'], ['User accounts', 'Backup'],
  '@{ used = @($accounts | ForEach-Object { $_.profileLastUsed }); set = $backup.fileHistoryConfigured; last = $backup.fileHistoryLast }',
  [[], ["[IO.File]::WriteAllText((Join-Path $config 'Config1.xml'), '<DPStatus>Enabled</DPStatus>')"]]);
  const day = '2026-12-20T00:00:00Z';
  assert.deepEqual(got, [{ used: [null, day], set: false, last: null }, { used: [null, day], set: true, last: day }]);
});

test('Windows collector: a new account that was never used is saved with the day its password was set', winOnly, () => {
  const list = winSections([
    'function Get-LocalUser { foreach ($u in @(@(\'Pat\', \'2026-12-20\', \'2020-01-05\', 1001), @(\'Pat spare\', $null, \'2026-12-19\', 1002), @(\'Administrator\', $null, \'2026-12-18\', 500))) {',
    "  New-Object psobject -Property @{ Name = $u[0]; Enabled = $true; SID = \"S-1-5-21-1-2-3-$($u[3])\"; LastLogon = $(if ($u[1]) { [datetime]$u[1] }); PasswordLastSet = [datetime]$u[2]; PasswordRequired = $true; PrincipalSource = 'Local' } } }"],
  ['User accounts'], '$accounts');
  assert.deepEqual(list.map((a) => [a.name, a.created && a.created.slice(0, 10), a.lastLogon && a.lastLogon.slice(0, 10)]), [['Pat', null, '2026-12-20'], ['Pat spare', '2026-12-19', null], ['Administrator', null, null]]);
});

test('Windows collector: the saved sign-in password is never read, and a policy decides about Remote Desktop', winOnly, () => {
  const got = winSections([
    'function Get-RegValue($Path, $Name) { $script:asked += @($Name); if ($Name -eq \'fDenyTSConnections\') { if ($Path -match \'Policies\') { 0 } else { 1 } } }',
    'Add-Type -TypeDefinition \'public static class QacCoreNative { public static bool HasText(string path, string name) { return name == "DefaultPassword" && path.EndsWith("Winlogon"); } }\''],
  ['Sign-in and sharing settings'], '@{ login = $security.autoLogin; rdp = $security.remoteAccess.rdp; asked = $asked }');
  assert.deepEqual([got.login.enabled, got.login.storedPassword, got.rdp], [false, true, true]);
  assert.ok(got.asked.includes('AutoAdminLogon') && !got.asked.includes('DefaultPassword'));
});

// It runs as administrator, and any program can put a module of its own in the person's Documents folder.
test('Windows collector: only Windows\' own modules are used, also in the PowerShell that looks for updates', winOnly, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-mod-'));
  try {
    const src = fs.readFileSync(WIN_CHECK, 'utf8');
    const start = src.slice(0, src.indexOf("$ErrorActionPreference = 'Continue'"));
    assert.match(start, /\n\)\r?\n(\s*(#.*)?\r?\n)*\$env:PSModulePath = /, 'the first thing after the parameters');
    fs.writeFileSync(path.join(tmp, 'start.ps1'), start + '\r\n$env:PSModulePath; Start-Job { $env:PSModulePath } | Wait-Job | Receive-Job; $PSHOME; [Environment]::GetFolderPath(\'ProgramFiles\')\r\n');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(tmp, 'start.ps1')], { encoding: 'utf8', timeout: 100000 });
    const [here, job, home, files] = r.stdout.trim().split(/\r?\n/);
    assert.deepEqual([here, job].map((x) => String(x).toLowerCase()), Array(2).fill((home + '\\Modules;' + files + '\\WindowsPowerShell\\Modules').toLowerCase()), r.stdout + r.stderr);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('Windows collector: parts of the script itself', winOnly, () => {
  const src = fs.readFileSync(WIN_CHECK, 'utf8');
  // Registry keys can have [ and ] in their name ("My App [x64]_is1"), which -Path takes for a pattern.
  assert.doesNotMatch(src, /-Path \$[\w.]+\.PSPath/);
  // Windows Update's codes for "no internet": each is one of the engine's too, and none is an answer of the server
  // (a fault it reports, too many questions, HTTP 400, 401 and 503).
  const codes = (text, rx) => rx.exec(text)[1].toLowerCase().split('|');
  const offline = codes(src, /'\^0x\(([0-9A-F|]+)\)\$'\) \{ \$updates\.scanError = 'This PC is not connected/);
  const known = codes(fs.readFileSync(path.join(ROOT, 'apps', 'core', 'app', 'engine.js'), 'utf8'), /OFFLINE_CODES = \/\^\(([0-9a-f|]+)\)/);
  assert.deepEqual(offline.filter((c) => !known.includes(c)), []);
  assert.deepEqual(['80244007', '80244010', '80244016', '80244017', '80244022'].filter((c) => offline.includes(c)), []);
  // Windows' own functions: the type compiles, tells a text from none, and asking for the Wi-Fi or who manages the PC does not fail.
  const type = /\ntry \{\r?\n {4}Add-Type -ErrorAction Stop -TypeDefinition @'[\s\S]*?\n'@\r?\n\} catch \{\}/.exec(src);
  assert.ok(type);
  const got = winSections([type[0], '$cv = \'SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\'; $code = [uint32]0; $raw = [QacCoreNative]::WifiConnection([ref]$code)'], [],
    "@([QacCoreNative]::HasText($cv, 'EditionID'), [QacCoreNative]::HasText($cv, 'NoSuchValueHere'), ($null -eq $raw -or $raw.Length -eq 604), ([QacCoreNative]::Enrolled -is [bool]))");
  assert.deepEqual(got, [true, false, true, true]);
});

// The running circle is drawn from numbers: with a comma in them (French, German) nothing was drawn.
test('Windows running circle: drawn in every region', winOnly, () => {
  const got = winSections(['Add-Type -AssemblyName PresentationFramework', '. "$([IO.Path]::GetDirectoryName($env:QAC_T_CHECK))\\WindowParts.ps1"', '$out = @{}',
    "foreach ($c in 'en-CA', 'fr-CA', 'de-DE') { [Threading.Thread]::CurrentThread.CurrentCulture = New-Object Globalization.CultureInfo($c); $out[$c] = @(18, 22 | ForEach-Object { $b = (New-StatusIcon 'running' $_).Children[1].Data.Bounds; \"$([Math]::Round($b.Width, 2)) $([Math]::Round($b.Height, 2))\" }) }"], [], '$out');
  assert.match(got['en-CA'].join(), /^7\.75 7\.75,9\.75 9\.75$/);
  assert.deepEqual([got['fr-CA'], got['de-DE']], [got['en-CA'], got['en-CA']]);
});

test('Windows program icons: an .ico that keeps its sizes as PNG pictures is read as a picture, not noise', { skip: process.platform !== 'win32' && 'Windows only' }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-ico-'));
  try {
    const ico = path.join(tmp, 'app.ico');
    const out = path.join(tmp, 'out.txt');
    const script = path.join(tmp, 'run.ps1');
    // The function as the check has it, run on an .ico with one 48x48 PNG entry, solid red.
    const src = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'), 'utf8');
    const fn = /\$script:iconCache = @\{\}\r?\nfunction Get-AppIconUri[\s\S]*?\r?\n\}\r?\n/.exec(src);
    assert.ok(fn, 'Get-AppIconUri is in Assess-Windows.ps1');
    fs.writeFileSync(path.join(tmp, 'fn.ps1'), fn[0], 'utf8');
    fs.writeFileSync(script, [
      'Add-Type -AssemblyName System.Drawing',
      '. "' + path.join(tmp, 'fn.ps1') + '"',
      '$bmp = New-Object System.Drawing.Bitmap(48, 48)',
      '$g = [System.Drawing.Graphics]::FromImage($bmp); $g.Clear([System.Drawing.Color]::FromArgb(255, 220, 20, 30)); $g.Dispose()',
      '$ms = New-Object System.IO.MemoryStream; $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $png = $ms.ToArray()',
      '$h = New-Object byte[] 22',
      '[BitConverter]::GetBytes([uint16]1).CopyTo($h, 2); [BitConverter]::GetBytes([uint16]1).CopyTo($h, 4)',
      '$h[6] = 48; $h[7] = 48; [BitConverter]::GetBytes([uint16]1).CopyTo($h, 10); [BitConverter]::GetBytes([uint16]32).CopyTo($h, 12)',
      '[BitConverter]::GetBytes([uint32]$png.Length).CopyTo($h, 14); [BitConverter]::GetBytes([uint32]22).CopyTo($h, 18)',
      '[IO.File]::WriteAllBytes("' + ico + '", [byte[]]($h + $png))',
      // An icon on another computer is not even asked for.
      'function Test-Path($LiteralPath) { $script:asked += @($LiteralPath); Microsoft.PowerShell.Management\\Test-Path -LiteralPath $LiteralPath }',
      'foreach ($far in "\\\\oldserver\\software\\app.ico", "//oldserver/software/app.ico", "\\\\?\\UNC\\oldserver\\software\\app.ico", "app.ico") { if (Get-AppIconUri $far) { throw "opened $far" } }',
      'if ($asked) { throw "asked for $asked" }',
      '$uri = Get-AppIconUri "' + ico + '"',
      '$img = [System.Drawing.Image]::FromStream((New-Object System.IO.MemoryStream(, [Convert]::FromBase64String($uri.Substring($uri.IndexOf(",") + 1)))))',
      '$c = $img.GetPixel(16, 16)',
      '[IO.File]::WriteAllText("' + out + '", ("{0}x{1} {2},{3},{4}" -f $img.Width, $img.Height, $c.R, $c.G, $c.B))', ''].join('\r\n'), 'utf8');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', timeout: 60000 });
    assert.equal(r.status, 0, r.stderr);
    assert.equal(fs.readFileSync(out, 'utf8'), '32x32 220,20,30');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

// The check runs as administrator. A winget.exe in the person's own AppData (or anywhere on Path)
// can be swapped by any program they run, so as administrator it must never be the one started.
test('Windows winget: as administrator only the signed App Installer under Program Files is used', { skip: process.platform !== 'win32' && 'Windows only' }, () => {
  const src = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'), 'utf8');
  const fn = /\r?\nfunction Find-Winget \{[\s\S]*?\r?\n\}\r?\n/.exec(src);
  assert.ok(fn, 'Find-Winget is in Assess-Windows.ps1');
  const body = fn[0];
  const stop = body.indexOf('if ($IsAdmin) { return $null }');
  assert.ok(stop > 0, 'administrator stops before the per-user lookups');
  for (const s of ['LOCALAPPDATA', 'Get-Command']) assert.ok(body.indexOf(s) > stop, s + ' only when not administrator');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-wg-'));
  try {
    // A planted winget.exe in a fake AppData that is also on Path; Program Files has no App Installer.
    const local = path.join(tmp, 'Local');
    const planted = path.join(local, 'Microsoft', 'WindowsApps', 'winget.exe');
    fs.mkdirSync(path.dirname(planted), { recursive: true });
    fs.copyFileSync(path.join(process.env.SystemRoot, 'System32', 'whoami.exe'), planted);
    fs.mkdirSync(path.join(tmp, 'PF', 'WindowsApps'), { recursive: true });
    fs.writeFileSync(path.join(tmp, 'fn.ps1'), body, 'utf8');
    const script = path.join(tmp, 'run.ps1');
    fs.writeFileSync(script, [
      '. "' + path.join(tmp, 'fn.ps1') + '"',
      '$env:LOCALAPPDATA = "' + local + '"; $env:ProgramFiles = "' + path.join(tmp, 'PF') + '"; $env:Path = "' + path.dirname(planted) + ';" + $env:Path',
      '$IsAdmin = $true; $a = Find-Winget',
      '$IsAdmin = $false; $u = Find-Winget',
      '"admin=[$a]"; "user=[$u]"', ''].join('\r\n'), 'utf8');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', timeout: 60000 });
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /admin=\[\]/, 'administrator: the planted winget is not used');
    assert.ok(r.stdout.toLowerCase().includes('user=[' + planted.toLowerCase() + ']'), 'not administrator: the person\'s own winget\n' + r.stdout);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

// Windows 10's PowerShell 5.1 may offer only TLS 1.0, which the PowerShell Gallery refuses: the
// Lenovo helper adds TLS 1.2 before it downloads or loads Lenovo's module.
test('Lenovo driver helper turns on TLS 1.2 before any download', { skip: process.platform !== 'win32' && 'Windows only' }, () => {
  const src = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'update', 'lenovo_client_update.ps1'), 'utf8');
  const fn = /\r?\nfunction Enable-LenovoTls12 \{[\s\S]*?\r?\n\}\r?\n/.exec(src);
  assert.ok(fn, 'Enable-LenovoTls12 is in lenovo_client_update.ps1');
  for (const entry of ['Invoke-LenovoClientUpdate']) {
    const body = new RegExp('\\nfunction ' + entry + ' \\{[\\s\\S]*?\\r?\\n\\}\\r?\\n').exec(src);
    assert.ok(body, entry);
    const on = body[0].indexOf('Enable-LenovoTls12');
    assert.ok(on > 0 && on < body[0].indexOf('Resolve-LenovoModule') && on < body[0].indexOf('Import-Module'), entry + ' turns on TLS 1.2 first');
  }
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-tls-'));
  try {
    fs.writeFileSync(path.join(tmp, 'fn.ps1'), fn[0], 'utf8');
    const script = path.join(tmp, 'run.ps1');
    fs.writeFileSync(script, [
      '. "' + path.join(tmp, 'fn.ps1') + '"',
      '[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls; Enable-LenovoTls12',
      '"old=" + [int][Net.ServicePointManager]::SecurityProtocol',
      '[Net.ServicePointManager]::SecurityProtocol = 0; Enable-LenovoTls12',
      '"default=" + [int][Net.ServicePointManager]::SecurityProtocol', ''].join('\r\n'), 'utf8');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', timeout: 60000 });
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /old=3264\b/, 'TLS 1.0 kept and TLS 1.2 added\n' + r.stdout);
    assert.match(r.stdout, /default=0\b/, 'the system default is left alone');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});
