'use strict';
/*
 * Collector tests.
 *  - Mac: copies the kit to a fake USB stick and runs collect/assess-mac.sh under bash with stub
 *    versions of the macOS tools (system_profiler, defaults, diskutil, ...) and a fake file system:
 *    a BEFORE run, then AFTER runs, checking the saved files, the backup copy and the saved list.
 *    On Windows this needs Git Bash. It proves the parsing and file handling, not real macOS behavior.
 *  - Windows: runs collect/Assess-Windows.ps1 for real on this PC, BEFORE then AFTER, into a temp
 *    folder (Windows only; it only reads system settings; no update scan).
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { spawnSync } = require('child_process');
const Engine = require('../apps/core/app/engine.js');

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
// Runs a data file the way the report page loads it. (Copied out so objects compare equal outside the sandbox.)
const loadJs = (file, name) => { const ctx = { window: {} }; vm.runInNewContext(fs.readFileSync(file, 'utf8'), ctx); return JSON.parse(JSON.stringify(ctx.window[name])); };
const dirs = (p) => fs.readdirSync(p).filter((d) => fs.statSync(path.join(p, d)).isDirectory());
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const DATA_URI_RE = /^data:image\/png;base64,[A-Za-z0-9+/=]+$/;
const TINY_PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==', 'base64');

// A Chrome "User Data" folder with a Default profile: three extensions (one with an older version
// folder, one with a translated name, one overriding search and the new tab), one disabled in
// Secure Preferences, two allowed and one blocked notification site, and a custom search engine.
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
    } } } },
    default_search_provider_data: { template_url_data: { short_name: 'Search Baron', url: 'https://search-baron.example/?q={searchTerms}' } }
  });
  json(path.join(def, 'Secure Preferences'), { extensions: { settings: { [EXT_UBLOCK]: { state: 1 }, [EXT_OVR]: { state: 0 } } } });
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
// extra: more add-ons for one collector's test only.
function buildFirefoxFixture(profilesDir, extra) {
  const mk = (id, location, active, name) => ({ id, type: 'extension', location, active, version: '1.2', defaultLocale: { name } });
  write(path.join(profilesDir, 'abc123.default-release', 'extensions.json'), JSON.stringify({ schemaVersion: 35, addons: [
    mk('helper@example.org', 'app-profile', true, 'Firefox Helper'), mk('builtin@mozilla.org', 'app-builtin', true, 'Built In'), mk('theme@example.org', 'app-profile', true, 'x')
  ].map((a, i) => (i === 2 ? Object.assign(a, { type: 'theme' }) : a)).concat(extra || []) }));
}
const EXPECT_EXTENSIONS = [
  { browser: 'Google Chrome', user: 'pat', profile: 'Default', id: EXT_MSG, name: 'Tab Helper', version: '2.0', enabled: null, overrides: [], icon: null },
  { browser: 'Google Chrome', user: 'pat', profile: 'Default', id: EXT_UBLOCK, name: 'uBlock Origin', version: '1.50.0', enabled: true, overrides: [], icon: 'PNG' },
  { browser: 'Google Chrome', user: 'pat', profile: 'Default', id: EXT_OVR, name: 'Search Baron Helper', version: '3.1', enabled: false, overrides: ['search', 'newtab'], icon: null }
];
const EXPECT_FIREFOX = { browser: 'Mozilla Firefox', user: 'pat', profile: 'abc123.default-release', id: 'helper@example.org', name: 'Firefox Helper', version: '1.2', enabled: true, overrides: [], icon: null };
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
  write(path.join(stub, 'proxy.txt'), '<dictionary> {\n  ExceptionsList : <array> {\n    0 : *.local\n  }\n  HTTPEnable : 1\n  HTTPPort : 8888\n  HTTPProxy : 127.0.0.1\n  HTTPSEnable : 0\n  ProxyAutoConfigEnable : 0\n}\n');
  write(path.join(stub, 'dns.txt'), 'DNS configuration\n\nresolver #1\n  search domain[0] : lan\n  nameserver[0] : 192.168.1.1\n  nameserver[1] : 45.77.10.20\n  nameserver[2] : 192.168.1.1\n  if_index : 14 (en0)\n\nresolver #2\n  domain   : local\n  nameserver[0] : 8.8.8.8\n');
  write(path.join(stub, 'airport.txt'), 'Wi-Fi:\n\n      Software Versions:\n          CoreWLAN: 16.0\n      Interfaces:\n        en0:\n          Card Type: Wi-Fi\n          Status: Connected\n          Current Network Information:\n            HomeNet:\n              PHY Mode: 802.11ac\n              Channel: 36 (5GHz, 80MHz)\n              Country Code: US\n              Network Type: Infrastructure\n              Security: WPA2 Personal\n              Signal / Noise: -71 dBm / -92 dBm\n              Transmit Rate: 866\n              MCS Index: 9\n          Other Local Wi-Fi Networks:\n            Neighbor:\n              PHY Mode: 802.11n\n              Channel: 6 (2GHz, 20MHz)\n              Security: WPA2 Personal\n              Signal / Noise: -50 dBm / -90 dBm\n');
  write(path.join(stub, 'hwports.txt'), 'Hardware Port: Ethernet\nDevice: en1\nEthernet Address: aa:bb\n\nHardware Port: Wi-Fi\nDevice: en0\nEthernet Address: cc:dd\n');
  S('scutil', 'case "$1" in --proxy) cat "' + D + '/proxy.txt" ;; --dns) cat "' + D + '/dns.txt" ;; *) cat "' + D + '/name.txt" ;; esac');
  S('route', 'echo "   route to: default"; echo "  interface: en0"');
  S('networksetup', 'case "$1" in\n  -listallhardwareports) cat "' + D + '/hwports.txt" ;;\n' +
    '  -listallnetworkservices) printf "An asterisk (*) denotes that a network service is disabled.\\nEthernet\\nWi-Fi\\n*Thunderbolt Bridge\\n" ;;\n' +
    '  -getdnsservers) case "$2" in Wi-Fi) echo 45.77.10.20 ;; *) echo "There aren\'t any DNS Servers set on $2." ;; esac ;;\nesac');
  // JXA is not available off a Mac: run the program under node instead.
  S('osascript', 'if [ "$1" = -l ] && [ "$2" = JavaScript ]; then f="$3"; shift 3; exec "' + posix(process.execPath) + '" "$f" "$@"; fi\nexit 1');
  S('sw_vers', 'case "$1" in -productVersion) echo 10.12.6 ;; -productName) echo "Mac OS X" ;; -buildVersion) echo 16G1036 ;; esac');
  S('uname', 'echo x86_64');
  S('sysctl', 'case "$2" in hw.model) echo MacBookPro8,1 ;; machdep.cpu.brand_string) echo "Intel(R) Core(TM) i5-2415M CPU @ 2.30GHz" ;;\n' +
    '  hw.memsize) echo 4294967296 ;; hw.physicalcpu) echo 2 ;; kern.boottime) echo "{ sec = 1764000000, usec = 0 } Mon Nov 24 16:00:00 2025" ;; *) exit 1 ;; esac');
  S('system_profiler', '[ "$1" = SPAirPortDataType ] && { cat "' + D + '/airport.txt"; exit 0; }\ncase "$2" in SPHardwareDataType) cat "' + D + '/hw.xml" ;; SPPowerDataType) cat "' + D + '/power.xml" ;; esac');
  if (opts.coreStorage) {
    // The startup disk is a Core Storage volume (disk2) on real disks: FileVault on one disk
    // (Sierra), or a Fusion Drive made of an SSD (disk0) and a hard disk (disk1).
    const fusion = opts.coreStorage === 'fusion';
    write(path.join(stub, 'di-root.xml'), dictPlist([['FilesystemName', 'Journaled HFS+'], ['ParentWholeDisk', 'disk2'], ['SolidState', false], ['SMARTStatus', 'Not Supported']]));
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
  write(path.join(root, 'etc', 'hosts'), '##\n# Host Database\n##\n127.0.0.1\tlocalhost\n255.255.255.255\tbroadcasthost\n::1             localhost\nfe80::1%lo0\tlocalhost\n\n0.0.0.0 ads.example\n203.0.113.5 www.bank.example # bank?\n');
  const appSupport = path.join(home, 'Library', 'Application Support');
  buildChromeFixture(path.join(appSupport, 'Google', 'Chrome'));
  // Firefox's own New Tab, kept in the profile as a hidden add-on (as Firefox 163 does).
  buildFirefoxFixture(path.join(appSupport, 'Firefox', 'Profiles'), [{ id: 'newtab@mozilla.org', type: 'extension', location: 'app-profile', active: true,
    hidden: true, signedState: 3, version: '163.0.20261126.170749', defaultLocale: { name: 'New Tab' } }]);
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
  // a few entries: Chrome and Spotify are newer there; TeamViewer came from the App Store; the
  // newest MacKeeper needs a newer macOS; zoom is Homebrew's own (it answers for it).
  write(path.join(stub, 'cask-index.json'), JSON.stringify([
    { token: 'google-chrome', version: '131.0.6778.86', artifacts: [{ app: ['Google Chrome.app'] }], depends_on: { macos: { '>=': ['10.12'] } } },
    { token: 'spotify', version: '1.2.50.335,abc123', artifacts: [{ app: ['Spotify.app'] }] },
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

// A fake USB stick holding the kit, plus the stub Mac. run() runs the stick's Mac script.
function makeMac(opts) {
  opts = opts || {};
  const bash = findBash();
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-mac-'));
  const fx = buildMacFixture(dir, opts);
  const stick = path.join(dir, 'stick');
  const backup = path.join(dir, 'Shared', 'Check-Up Kit');
  write(path.join(stick, 'collect', 'assess-mac.sh'), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'assess-mac.sh'), 'utf8'));
  write(path.join(stick, 'collect', 'mac-update', 'helper.js'), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', 'helper.js'), 'utf8'));
  write(path.join(stick, 'collect', 'mac-update', 'jxa-check.js'), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', 'jxa-check.js'), 'utf8'));
  write(path.join(stick, 'collect', 'mac-update', 'extensions.js'), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', 'extensions.js'), 'utf8'));
  fs.mkdirSync(path.join(stick, 'app'), { recursive: true });
  fs.copyFileSync(path.join(ROOT, 'apps', 'core', 'app', 'open-report.html'), path.join(stick, 'app', 'open-report.html'));
  fs.copyFileSync(path.join(ROOT, 'kit', 'Check-Up Reports.html'), path.join(stick, 'Check-Up Reports.html'));
  const env = Object.assign({}, process.env, {
    CK_BIN: posix(fx.bin), CK_HOME: posix(fx.home), CK_SCRIPT: posix(path.join(stick, 'collect', 'assess-mac.sh')),
    CHECKUP_ROOT: posix(fx.root), CHECKUP_PLISTBUDDY: posix(path.join(fx.bin, 'PlistBuddy')),
    CHECKUP_SOCKETFILTERFW: posix(path.join(fx.bin, 'socketfilterfw')), CHECKUP_UPDATE_TIMEOUT: opts.timeout || '30',
    CHECKUP_BACKUP_DIR: posix(backup), CHECKUP_USER: 'pat', TZ: 'UTC', LC_ALL: 'C',
    // Never downloaded in tests.
    CHECKUP_INDEX_FILE: posix(path.join(fx.stub, 'cask-index.json'))
  });
  const run = (args, input, more) => spawnSync(bash, ['-c', 'export PATH="$CK_BIN:$PATH" HOME="$CK_HOME"; bash "$CK_SCRIPT" "$@"', 'bash'].concat(args),
    { env: Object.assign({}, env, more || {}), encoding: 'utf8', timeout: 120000, input: input || '' });
  return { dir, fx, stick, data: path.join(stick, 'Check-Ups'), backup, run, cleanup: () => fs.rmSync(dir, { recursive: true, force: true }) };
}

const bashPath = findBash();

test('Mac collector: stubbed Sierra MacBook Pro, BEFORE then AFTER on one stick', { skip: !bashPath && 'bash not found' }, () => {
  const mac = makeMac();
  try {
    // ---- BEFORE
    const r = mac.run(['pre', '--owner', 'Pat Smith', '--nickname', 'Pat\'s laptop']);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const cases = dirs(mac.data);
    assert.deepEqual(cases, ['Pat\u2019s MacBook Pro - C02TEST0DH2'], 'one folder per Mac: name plus serial number');
    const caseDir = path.join(mac.data, cases[0]);
    const visits = dirs(caseDir);
    assert.equal(visits.length, 1);
    assert.match(visits[0], /^\d{4}-\d\d-\d\d \d{4}$/);
    const visitDir = path.join(caseDir, visits[0]);
    assert.deepEqual(fs.readdirSync(visitDir).sort(), ['Open report.html', 'before.json', 'checkup-data.js', 'summary.json']);
    const beforeText = fs.readFileSync(path.join(visitDir, 'before.json'), 'utf8');
    const j = JSON.parse(beforeText);
    assert.equal(j.schema, 'checkup/1');
    assert.equal(j.platform, 'macos');
    assert.equal(j.phase, 'pre');
    assert.deepEqual(j.errors, []);
    assert.deepEqual(j.visit, { owner: 'Pat Smith', nickname: 'Pat\'s laptop', notes: [] });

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
    // The summary in Terminal says On or Off, not the tools' own sentences.
    assert.match(r.stdout, /FileVault: +Off\n +Firewall: +Off\n/);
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
      hosts: { total: 2, entries: [{ ip: '0.0.0.0', host: 'ads.example' }, { ip: '203.0.113.5', host: 'www.bank.example' }] },
      wifi: { ssid: 'HomeNet', security: 'WPA2 Personal', cipher: null, signal: 58, rssi: -71, noise: -92, channel: '36', band: '5 GHz', phy: '802.11ac', rateMbps: 866 },
      wifiBlocked: null,
      dns: { servers: ['192.168.1.1', '45.77.10.20'], manual: ['45.77.10.20'] },
      shares: []
    });
    assert.ok(!/guest\.example|blocked\.example/.test(beforeText), 'blocked and guest sites are not stored');
    assert.deepEqual(j.software.appUpdates, { tool: 'homebrew', checked: true, reason: null, detail: null, list: [
      { name: 'git', id: 'git', version: '2.40.0', available: '2.56.1', kind: 'formula' },
      { name: 'zoom', id: 'zoom', version: '5.17.0', available: '7.2.0', kind: 'cask' },
      { name: 'evil name', id: 'evil name', version: null, available: '1', kind: 'cask' },
      // Apps Homebrew did not install, from its public list.
      { name: 'Google Chrome', id: 'google-chrome', version: '103.0.5060.134', available: '131.0.6778.86', kind: 'app' },
      { name: 'Spotify', id: 'spotify', version: '1.1.10.546', available: '1.2.50.335', kind: 'app' }] });

    assert.equal(j.backup.iCloudSignedIn, true);
    assert.equal(j.backup.timeMachine.destinations, 0);
    assert.equal(j.backup.timeMachine.latest, null);

    // The engine understands it.
    const m = Engine.analyze(j);
    assert.equal(m.os.support.state, 'no');
    assert.equal(m.os.upgrade.target, '10.13');
    const recs = m.recs.map((x) => x.id);
    for (const id of ['mac-unsupported', 'mac-upgrade', 'firewall', 'auto-login', 'guest', 'remote-services', 'remote-tools', 'pups', 'repair-or-replace', 'backup', 'unused-admins']) {
      assert.ok(recs.includes(id), 'missing rec ' + id);
    }
    assert.match(m.recs.find((x) => x.id === 'unused-admins').body, /"helper" \(no sign-in since Dec 1, 2025\)\. Keep "pat", which is in use/);

    // Files the report page reads, and the owner and backup copies.
    const id = cases[0] + '/' + visits[0];
    let kase = loadJs(path.join(visitDir, 'checkup-data.js'), 'CHECKUP_CASE');
    assert.equal(kase.id, id);
    assert.deepEqual(kase.before, j);
    assert.equal(kase.after, null);
    let index = loadJs(path.join(mac.data, 'index.js'), 'CHECKUP_INDEX');
    assert.deepEqual(index, [{ id, key: 'C02TEST0DH2', name: 'Pat\u2019s MacBook Pro', owner: 'Pat Smith', nickname: 'Pat\'s laptop', platform: 'macos',
      model: 'MacBook Pro (13-inch, Early 2011)', os: 'macOS 10.12.6', before: j.collectedAt, after: null, scans: 1 }]);
    assert.deepEqual(readJson(path.join(visitDir, 'summary.json')), index[0]);
    assert.equal(fs.readFileSync(path.join(caseDir, 'owner.txt'), 'utf8'), 'owner=Pat Smith\nnickname=Pat\'s laptop\n');
    assert.equal(fs.readFileSync(path.join(mac.backup, 'C02TEST0DH2-before.json'), 'utf8'), beforeText, 'backup copy kept on the Mac');
    assert.equal(fs.readFileSync(path.join(mac.backup, 'C02TEST0DH2-visit.txt'), 'utf8').trim(), visits[0]);

    // ---- AFTER: the Mac was renamed and before.json went missing from the stick.
    write(path.join(mac.fx.stub, 'name.txt'), 'Pat\'s Renamed Mac\n');
    fs.unlinkSync(path.join(visitDir, 'before.json'));
    const r2 = mac.run(['post', '--note', 'Removed MacKeeper', '--note', 'He said "hi" \\ ok']);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.deepEqual(dirs(mac.data), cases, 'found again by serial number after the rename');
    assert.deepEqual(dirs(caseDir), visits, 'AFTER goes into the same visit');
    assert.equal(fs.readFileSync(path.join(visitDir, 'before.json'), 'utf8'), beforeText, 'restored from the backup copy');
    const a = readJson(path.join(visitDir, 'after.json'));
    assert.equal(a.phase, 'post');
    assert.equal(a.device.computerName, 'Pat\'s Renamed Mac');
    assert.deepEqual(a.visit, { owner: 'Pat Smith', nickname: 'Pat\'s laptop', notes: ['Removed MacKeeper', 'He said "hi" \\ ok'] }, 'owner remembered; notes saved');
    assert.equal(fs.existsSync(mac.backup), false, 'backup copy removed after the AFTER run');
    kase = loadJs(path.join(visitDir, 'checkup-data.js'), 'CHECKUP_CASE');
    assert.deepEqual([kase.before.phase, kase.after.phase], ['pre', 'post']);
    index = loadJs(path.join(mac.data, 'index.js'), 'CHECKUP_INDEX');
    assert.equal(index.length, 1);
    assert.deepEqual([index[0].before, index[0].after, index[0].name], [j.collectedAt, a.collectedAt, 'Pat\'s Renamed Mac']);
    const m2 = Engine.analyze(kase.before, kase.after);
    assert.ok(m2.checksPost.length > 10);

    // ---- Started with no options: after an AFTER, AFTER is the default again; a second AFTER keeps the first.
    const r3 = mac.run([], '\n\n\nCleaned up\n\nn\n');
    assert.equal(r3.status, 0, r3.stderr + r3.stdout);
    assert.match(r3.stdout, /Found this Mac's BEFORE check-up from \d{4}-\d\d-\d\d at \d\d:\d\d/);
    assert.match(r3.stdout, /\[default 3\]/);
    assert.deepEqual(readJson(path.join(visitDir, 'after.json')).visit.notes, ['Cleaned up']);
    assert.equal(readJson(path.join(visitDir, 'after.json')).visit.owner, 'Pat Smith');
    // The first AFTER is kept as a re-check; the newest is "after"; the before, the re-check and the after make 3 scans.
    kase = loadJs(path.join(visitDir, 'checkup-data.js'), 'CHECKUP_CASE');
    assert.equal(kase.rechecks.length, 1);
    assert.equal(kase.rechecks[0].phase, 'post');
    assert.deepEqual(kase.rechecks[0].visit.notes, ['Removed MacKeeper', 'He said "hi" \\ ok']);
    assert.deepEqual(kase.after.visit.notes, ['Cleaned up']);
    assert.ok(kase.rechecks[0].collectedAt <= kase.after.collectedAt);
    assert.equal(readJson(path.join(visitDir, 'summary.json')).scans, 3);
    assert.equal(loadJs(path.join(mac.data, 'index.js'), 'CHECKUP_INDEX')[0].scans, 3);
    assert.equal(fs.readdirSync(visitDir).filter((f) => /^after \(replaced \d{4}-\d\d-\d\d \d{4}\)\.json$/.test(f)).length, 1);
  } finally {
    mac.cleanup();
  }
});

// softwareupdate -l on macOS 10.15 and later (as on a real Mac running macOS 26).
const SU_NEW = 'Software Update Tool\n\nFinding available software\nSoftware Update found the following new or updated software:\n' +
  '* Label: macOS Tahoe 26.7.3-25G342\n\tTitle: macOS Tahoe 26.7.3, Version: 26.7.3, Size: 3107325KiB, Recommended: YES, Action: restart, \n' +
  '* Label: Command Line Tools for Xcode-16.4\n\tTitle: Command Line Tools for Xcode, Version: 16.4, Size: 912345KiB, Recommended: YES, \n';

test('Mac collector: waiting updates from macOS 10.15 and later are named plainly in the report', { skip: !bashPath && 'bash not found' }, () => {
  const mac = makeMac({ suText: SU_NEW });
  try {
    const r = mac.run(['pre']);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const c = dirs(mac.data)[0];
    const j = readJson(path.join(mac.data, c, dirs(path.join(mac.data, c))[0], 'before.json'));
    assert.deepEqual(j.updates.pending, [
      { label: 'macOS Tahoe 26.7.3-25G342', title: 'macOS Tahoe 26.7.3', version: '26.7.3', restart: true },
      { label: 'Command Line Tools for Xcode-16.4', title: 'Command Line Tools for Xcode', version: '16.4', restart: false }]);
    const rec = Engine.analyze(j).recs.find((x) => x.id === 'updates-install');
    // This fake Mac is on Sierra, so macOS Tahoe is the upgrade (its own recommendation), not a waiting update.
    assert.equal(rec.body, 'Updates fix security holes. These were waiting: Command Line Tools for Xcode.');
  } finally {
    mac.cleanup();
  }
});

// Core Storage (FileVault on Sierra, Fusion Drives): the startup disk is virtual and has no health
// status, so health and type come from the real disks under it. Without Full Disk Access the date of
// the last Time Machine backup cannot be read, and the collector says so instead of leaving it blank.
test('Mac collector: drive health on Core Storage and Fusion Drives; Time Machine without Full Disk Access', { skip: !bashPath && 'bash not found' }, () => {
  const one = (opts) => {
    const mac = makeMac(opts);
    try {
      const r = mac.run(['pre']);
      assert.equal(r.status, 0, r.stderr + r.stdout);
      const c = dirs(mac.data)[0];
      return readJson(path.join(mac.data, c, dirs(path.join(mac.data, c))[0], 'before.json'));
    } finally { mac.cleanup(); }
  };
  const fv = one({ coreStorage: 'filevault' });
  assert.deepEqual(fv.storage.system, { name: 'APPLE HDD ST1000DM003', type: 'HDD', health: 'Verified', fileSystem: 'Journaled HFS+', bus: 'SATA',
    diskBytes: 1000204886016, sizeKB: 487350920, freeKB: 12582912 });
  assert.equal(fv.backup.timeMachine.dateUnreadable, false, 'tmutil gave no answer, but was not blocked');
  const fusion = one({ coreStorage: 'fusion', tmBlocked: true });
  assert.deepEqual(fusion.storage.system, { name: 'Fusion Drive', type: 'HDD', health: 'Verified', fileSystem: 'Journaled HFS+', bus: 'PCI',
    diskBytes: 1121537712128, sizeKB: 487350920, freeKB: 12582912 });
  assert.deepEqual(fusion.backup.timeMachine, { autoBackup: null, destinations: 1, latest: null, dateUnreadable: true });
  const failing = one({ coreStorage: 'fusion', failing: true });
  assert.equal(failing.storage.system.health, 'Failing', 'a failing disk inside a Fusion Drive is reported');
  assert.equal(Engine.analyze(failing).checksPre.find((x) => x.id === 'disk-health').status, 'fail');
});

test('Mac collector: hung update check times out; a junk serial falls back to the hardware ID', { skip: !bashPath && 'bash not found' }, () => {
  const mac = makeMac({ slowUpdates: true, timeout: '2', serial: '0000000000' });
  try {
    const r = mac.run(['pre']);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const cases = dirs(mac.data);
    assert.deepEqual(cases, ['Pat\u2019s MacBook Pro - ABCD1234EF56']);
    const visit = dirs(path.join(mac.data, cases[0]))[0];
    const j = readJson(path.join(mac.data, cases[0], visit, 'before.json'));
    assert.equal(j.device.key, 'ABCD1234EF56');
    assert.equal(j.updates.scanned, false);
    assert.match(j.updates.scanError, /Timed out/);
    assert.deepEqual(j.updates.pending, []);
  } finally {
    mac.cleanup();
  }
});

test('Mac collector: without Homebrew, newer versions come from Homebrew\'s public app list; offline it says so', { skip: !bashPath && 'bash not found' }, () => {
  const mac = makeMac({ noBrew: true });
  try {
    const scan = (more) => {
      const seen = new Set(fs.existsSync(mac.data) ? dirs(mac.data).flatMap((c) => dirs(path.join(mac.data, c)).map((v) => c + '/' + v)) : []);
      const r = mac.run(['pre'], '', more);
      assert.equal(r.status, 0, r.stderr + r.stdout);
      const fresh = dirs(mac.data).flatMap((c) => dirs(path.join(mac.data, c)).map((v) => c + '/' + v)).filter((v) => !seen.has(v));
      assert.equal(fresh.length, 1);
      return readJson(path.join(mac.data, fresh[0], 'before.json'));
    };
    const j = scan();
    assert.deepEqual(j.software.appUpdates, { tool: 'index', checked: true, reason: null, detail: null, list: [
      { name: 'Google Chrome', id: 'google-chrome', version: '103.0.5060.134', available: '131.0.6778.86', kind: 'app' },
      { name: 'Spotify', id: 'spotify', version: '1.1.10.546', available: '1.2.50.335', kind: 'app' }] });
    const m = Engine.analyze(j);
    assert.equal(m.checksPre.find((c) => c.id === 'app-updates').value, '2 programs can be updated: Google Chrome and Spotify');
    const rec = m.recs.find((r) => r.id === 'app-updates');
    assert.match(rec.steps.join(' '), /Open Google Chrome and Spotify one at a time.*Check for Updates/);
    assert.ok(!/winget|brew upgrade/.test(rec.steps.join(' ')), 'no winget or Homebrew steps for these apps');

    // Offline: the list cannot be downloaded, and the report says the check could not be made.
    const off = scan({ CHECKUP_INDEX_FILE: posix(path.join(mac.dir, 'no-such-file.json')) });
    assert.deepEqual(off.software.appUpdates, { tool: 'index', checked: false, reason: 'failed', detail: null, list: [] });
    assert.deepEqual(Engine.analyze(off).checksPre.find((c) => c.id === 'app-updates').value,
      'Not checked: Homebrew\'s public app list could not be downloaded (no internet connection?)');
  } finally {
    mac.cleanup();
  }
});

test('Windows collector: real BEFORE and AFTER runs on this PC', { skip: process.platform !== 'win32' && 'Windows only', timeout: 300000 }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-win-'));
  const data = path.join(tmp, 'Check-Ups');
  const bk = path.join(tmp, 'backup');
  const run = (args) => spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'),
    '-DataDir', data, '-BackupDir', bk, '-SkipUpdateScan'].concat(args), { encoding: 'utf8', timeout: 140000, cwd: tmp });
  try {
    const r = run(['-Phase', 'pre', '-Owner', 'Pat Smith', '-Nickname', 'Office PC']);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const cases = dirs(data);
    assert.equal(cases.length, 1);
    const caseDir = path.join(data, cases[0]);
    const visits = dirs(caseDir);
    assert.equal(visits.length, 1);
    assert.match(visits[0], /^\d{4}-\d\d-\d\d \d{4}$/);
    const visitDir = path.join(caseDir, visits[0]);
    const raw = fs.readFileSync(path.join(visitDir, 'before.json'));
    assert.notEqual(raw[0], 0xEF, 'no UTF-8 BOM');
    const j = JSON.parse(raw.toString('utf8'));
    assert.equal(j.schema, 'checkup/1');
    assert.equal(j.platform, 'windows');
    assert.equal(j.phase, 'pre');
    assert.ok(j.device.key);
    assert.ok(cases[0].endsWith(' - ' + j.device.key), 'folder is named by computer and ID');
    assert.deepEqual(j.visit, { owner: 'Pat Smith', nickname: 'Office PC', notes: [] });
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
      assert.equal(j.network.active, 'Wi-Fi');
    }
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
    assert.deepEqual(fs.readdirSync(bk).sort(), [j.device.key + '-before.json', j.device.key + '-visit.txt'], 'backup copy kept on the PC');
    // Accounts carry when they were last used (null when never), and the review reads them.
    assert.ok(j.accounts.length > 0);
    for (const acc of j.accounts) {
      assert.ok('lastLogon' in acc && 'profileLastUsed' in acc, 'last-use fields for ' + acc.name);
      for (const k of ['lastLogon', 'profileLastUsed']) if (acc[k] !== null) assert.match(acc[k], /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
    }
    const m = Engine.analyze(j);
    assert.ok(m.checksPre.length > 15);
    if (j.accounts.some((acc) => acc.admin && acc.enabled)) assert.ok(m.checksPre.find((c) => c.id === 'admins'), 'administrator accounts row');
    assert.ok(typeof m.scorePre.pct === 'number');

    // The update step's log (update.json) goes into the report data with the scans.
    const updLog = { version: 1, runs: [{ startedAt: '2026-12-13T10:00:00Z', finishedAt: '2026-12-13T10:20:00Z', computer: 'PC', dryRun: false, restartNeeded: true,
      steps: [{ key: 'windows-updates', state: 'done', message: 'Installed 3 updates </script>\u2028' }],
      programs: [{ name: 'Zoom Workplace', id: 'Zoom.Zoom', action: 'update', version: '6.1', available: '7.2.5', result: 'done', code: 0, message: 'Updated to 7.2.5' }] }] };
    fs.writeFileSync(path.join(visitDir, 'update.json'), JSON.stringify(updLog), 'utf8');

    // AFTER, with a note holding characters that break JavaScript files if not escaped.
    const note = 'Fixed C:\\Temp\u2028then rebooted';
    const r2 = run(['-Phase', 'post', '-Notes', note]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.deepEqual(dirs(caseDir), visits);
    const a = readJson(path.join(visitDir, 'after.json'));
    assert.deepEqual(a.visit, { owner: 'Pat Smith', nickname: 'Office PC', notes: [note] });
    const jsText = fs.readFileSync(path.join(visitDir, 'checkup-data.js'), 'utf8');
    assert.ok(!jsText.includes('\u2028') && jsText.includes('\\u2028'), 'line separator escaped');
    const kase = loadJs(path.join(visitDir, 'checkup-data.js'), 'CHECKUP_CASE');
    assert.equal(kase.id, cases[0] + '/' + visits[0]);
    assert.equal(kase.after.visit.notes[0], note);
    assert.deepEqual(kase.updates, updLog, 'update log carried into the report data');
    const index = loadJs(path.join(data, 'index.js'), 'CHECKUP_INDEX');
    assert.equal(index.length, 1);
    assert.deepEqual([index[0].platform, index[0].owner, index[0].before, index[0].after], ['windows', 'Pat Smith', j.collectedAt, a.collectedAt]);
    assert.ok(fs.existsSync(path.join(visitDir, 'Open report.html')));
    // A second AFTER keeps the first as a re-check.
    // A damaged or tampered update log is left out rather than written into the page's script.
    fs.writeFileSync(path.join(visitDir, 'update.json'), '{"runs":[]};globalThis.HACKED=1;({"a":1}', 'utf8');
    const r3 = run(['-Phase', 'post', '-Notes', 'Second look']);
    assert.equal(r3.status, 0, r3.stderr + r3.stdout);
    const kase3 = loadJs(path.join(visitDir, 'checkup-data.js'), 'CHECKUP_CASE');
    assert.equal(kase3.rechecks.length, 1);
    assert.equal(kase3.updates, null, 'tampered update log left out');
    assert.ok(!fs.readFileSync(path.join(visitDir, 'checkup-data.js'), 'utf8').includes('HACKED'));
    fs.rmSync(path.join(visitDir, 'update.json'));
    assert.equal(kase3.rechecks[0].visit.notes[0], note);
    assert.deepEqual(kase3.after.visit.notes, ['Second look']);
    assert.equal(readJson(path.join(visitDir, 'summary.json')).scans, 3);
    assert.deepEqual(fs.readdirSync(tmp), ['Check-Ups'], 'backup removed; no stray files');
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('Windows collector: extensions and browser settings from a fixture profile folder', { skip: process.platform !== 'win32' && 'Windows only', timeout: 300000 }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-winx-'));
  const data = path.join(tmp, 'Check-Ups');
  const profiles = path.join(tmp, 'Users');
  buildChromeFixture(path.join(profiles, 'pat', 'AppData', 'Local', 'Google', 'Chrome', 'User Data'));
  buildFirefoxFixture(path.join(profiles, 'pat', 'AppData', 'Roaming', 'Mozilla', 'Firefox', 'Profiles'));
  fs.mkdirSync(path.join(profiles, 'sam'), { recursive: true });
  // winget upgrade output: progress spinner, a truncated name, an unknown version, the footer, and a
  // second table of packages that need explicit targeting.
  const wingetFile = path.join(tmp, 'winget.txt');
  fs.writeFileSync(wingetFile, '   - \r   \\ \r' + 'Name                                   Id                    Version  Available\r\n' + '-'.repeat(80) + '\r\n' +
    'Git                                    Git.Git               2.55.0.3 2.56.1.2\r\n' +
    'Microsoft Visual C++ v14 Redistributa\u2026 Microsoft.VCRedist.2015+.x64 14.50.35719.0 14.52.37029.0\r\n' +
    'Python Launcher                        Python.Launcher       < 3.14.7 3.15.3\r\n' +
    '3 upgrades available.\r\n\r\n1 package(s) have version numbers that cannot be determined. Use --include-unknown to see all results.\r\n' +
    'The following packages have an upgrade available, but require explicit targeting for upgrade:\r\n' +
    'Name    Id          Version Available\r\n' + '-'.repeat(40) + '\r\n' + 'Node.js OpenJS.NodeJS 24.18.0 24.22.3\r\n', 'utf8');
  try {
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'),
      '-DataDir', data, '-BackupDir', path.join(tmp, 'backup'), '-SkipUpdateScan', '-ProfilesDir', profiles, '-AppUpdatesFile', wingetFile, '-Phase', 'pre'], { encoding: 'utf8', timeout: 140000, cwd: tmp });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const caseDir = path.join(data, dirs(data)[0]);
    const j = readJson(path.join(caseDir, dirs(caseDir)[0], 'before.json'));
    assert.equal(j.collector.version, fs.readFileSync(path.join(__dirname, '..', 'VERSION'), 'utf8').trim(), 'the kit\'s version');
    assert.deepEqual(j.software.appUpdates, { tool: 'winget', checked: true, reason: null, detail: null, list: [
      { name: 'Git', id: 'Git.Git', version: '2.55.0.3', available: '2.56.1.2' },
      { name: 'Microsoft Visual C++ v14 Redistributa\u2026', id: 'Microsoft.VCRedist.2015+.x64', version: '14.50.35719.0', available: '14.52.37029.0' },
      { name: 'Python Launcher', id: 'Python.Launcher', version: '< 3.14.7', available: '3.15.3' },
      { name: 'Node.js', id: 'OpenJS.NodeJS', version: '24.18.0', available: '24.22.3' }] });
    assertExtensions(j.software.extensions, EXPECT_EXTENSIONS.concat([EXPECT_FIREFOX]));
    assert.deepEqual(j.software.browserProfiles, [EXPECT_PROFILE]);
    assert.ok(!JSON.stringify(j).includes('guest.example') && !JSON.stringify(j).includes('blocked.example'));
    assert.deepEqual(j.errors, []);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('Windows program icons: an .ico that keeps its sizes as PNG pictures is read as a picture, not noise', { skip: process.platform !== 'win32' && 'Windows only' }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-ico-'));
  try {
    const ico = path.join(tmp, 'app.ico');
    const out = path.join(tmp, 'out.txt');
    const script = path.join(tmp, 'run.ps1');
    // The function as the check-up has it, run on an .ico with one 48x48 PNG entry, solid red.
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
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-wg-'));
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
  for (const entry of ['Invoke-LenovoClientDownload', 'Invoke-LenovoClientUpdate']) {
    const body = new RegExp('\\nfunction ' + entry + ' \\{[\\s\\S]*?\\r?\\n\\}\\r?\\n').exec(src);
    assert.ok(body, entry);
    const on = body[0].indexOf('Enable-LenovoTls12');
    assert.ok(on > 0 && on < body[0].indexOf('Resolve-LenovoModule') && on < body[0].indexOf('Import-Module'), entry + ' turns on TLS 1.2 first');
  }
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-tls-'));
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
