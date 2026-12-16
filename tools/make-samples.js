#!/usr/bin/env node
/*
 * Builds the fictional sample assessments used for demos and tests:
 *   docs/samples/mac-2011-{pre,post,update}.json, docs/samples/windows10-{pre,post,update}.json
 *   (update.json: what the UPDATE step did between BEFORE and AFTER)
 *   kit/app/samples.js (the same data for the Report Builder's "Try a sample" links)
 * Usage: node tools/make-samples.js
 */
'use strict';
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const clone = (o) => JSON.parse(JSON.stringify(o));
const appleApp = (name, version, id) => ({ name, version, bundleId: 'com.apple.' + id, location: null });
// A few real program icons (32x32 PNG) so the sample reports show what icons look like.
const ICONS = JSON.parse(fs.readFileSync(path.join(__dirname, 'sample-icons.json'), 'utf8'));
const iconFor = (set, name) => { const k = Object.keys(set).find((n) => name === n || name.indexOf(n + ' ') === 0); return k ? set[k] : null; };
const addIcons = (list, set) => list.map((a) => Object.assign({}, a, { icon: iconFor(set, a.name) }));

// ------------------------------------------------ 2011 MacBook Pro on Sierra

const macPre = {
  schema: 'checkup/1',
  collector: { name: 'assess-mac.sh', version: '1.0.0' },
  phase: 'pre',
  platform: 'macos',
  collectedAt: '2026-12-13T15:10:00Z',
  elevated: false,
  device: {
    computerName: "Pat's MacBook Pro", manufacturer: 'Apple', model: 'MacBook Pro',
    marketingName: 'MacBook Pro (13-inch, Early 2011)', modelId: 'MacBookPro8,1', serial: 'C02SAMPLE0DH2',
    cpu: 'Intel(R) Core(TM) i5-2415M CPU @ 2.30GHz', cpuCores: 2, arch: 'x86_64', ramGB: 4,
    firmware: 'MBP81.0047.B2C', chassis: 'laptop', activationLock: null
  },
  os: { name: 'Mac OS X', version: '10.12.6', build: '16G1036', installDate: '2011-06-04T18:22:10Z', lastBoot: '2026-10-29T14:03:00Z' },
  storage: { system: { name: 'Hitachi HTS545050B9A302', type: 'HDD', health: 'Verified', fileSystem: 'Journaled HFS+', bus: 'SATA', diskBytes: 500107862016, sizeKB: 487350920, freeKB: 12582912 } },
  battery: { present: true, cycleCount: 812, condition: 'Replace Soon', designCapacity: 5770, maxCapacity: 3580, rawMaxCapacity: null, maxCapacityPct: null, designCycleCount: 1000 },
  updates: {
    autoUpdate: { check: '1', download: '1', installOS: null, installOSLegacy: '0', installSecurity: '1', installConfigData: '1', appStore: '0', appStoreNew: null },
    scanned: true,
    pending: [
      { label: 'SecUpd2019-005-10.12.6', title: 'Security Update 2019-005 (1.0), 1882214K [recommended] [restart]', restart: true },
      { label: 'Safari12.1.2SierraAuto-12.1.2', title: 'Safari (12.1.2), 67221K [recommended]', restart: false }
    ],
    recentInstalls: [
      { title: 'MacKeeper', version: '5.9.2', date: '2022-06-15T21:05:00Z', process: 'installer', contentType: null },
      { title: 'TeamViewer', version: '15.2.2756', date: '2021-02-11T20:45:00Z', process: 'installer', contentType: null },
      { title: 'Adobe Flash Player', version: '32.0.0.465', date: '2020-12-08T19:30:00Z', process: 'installer', contentType: null },
      { title: 'XProtectPlistConfigData', version: '2103', date: '2019-08-20T10:01:00Z', process: 'softwareupdated', contentType: 'config-data' },
      { title: 'Security Update 2018-002', version: '10.12.6', date: '2018-03-30T17:12:00Z', process: 'softwareupdated', contentType: null }
    ]
  },
  security: {
    encryption: { method: 'FileVault', status: 'FileVault is Off.', enabled: false },
    firewall: { status: 'Firewall is disabled. (State = 0)', enabled: false, stealth: false },
    gatekeeper: true,
    sipStatus: 'System Integrity Protection status: enabled.',
    sip: true,
    xprotectVersion: '2103',
    xprotectFileDate: '2019-08-20T10:01:00Z',
    autoLogin: { enabled: true, user: 'pat', storedPassword: true },
    guestEnabled: true,
    remoteAccess: { ssh: false, screenSharing: true, fileSharing: false, remoteManagement: false, remoteAppleEvents: false },
    findMy: null,
    mdmEnrollment: null,
    loginHistorySince: '2025-11-02T09:14:00Z'
  },
  accounts: [{ name: 'pat', admin: true, enabled: true, lastLogon: '2026-12-13T15:10:00Z', created: '2011-06-04T18:25:00Z' }],
  software: {
    apps: [
      appleApp('App Store', '2.2', 'appstore'), appleApp('Calendar', '9.0', 'iCal'), appleApp('GarageBand', '10.1.6', 'garageband10'),
      appleApp('iMovie', '10.1.8', 'iMovieApp'), appleApp('iTunes', '12.8.2', 'iTunes'), appleApp('Mail', '10.3', 'mail'),
      appleApp('Pages', '7.1', 'iWork.Pages'), appleApp('Photos', '2.0', 'Photos'), appleApp('Safari', '12.1.1', 'Safari'),
      { name: 'Adobe Flash Player Install Manager', version: '32.0.0.465', bundleId: 'com.adobe.flashplayer.installmanager', location: '/Applications/Utilities' },
      { name: 'Google Chrome', version: '103.0.5060.134', bundleId: 'com.google.Chrome' },
      { name: 'Kindle', version: '1.23.4', bundleId: 'com.amazon.Kindle' },
      { name: 'MacKeeper', version: '5.9.2', bundleId: 'com.mackeeper.MacKeeper' },
      { name: 'Microsoft Excel', version: '14.7.7', bundleId: 'com.microsoft.Excel', location: '/Applications/Microsoft Office 2011', is32bit: true },
      { name: 'Microsoft Word', version: '14.7.7', bundleId: 'com.microsoft.Word', location: '/Applications/Microsoft Office 2011', is32bit: true },
      { name: 'Skype', version: '8.34.0.78', bundleId: 'com.skype.skype' },
      { name: 'Spotify', version: '1.1.10.546', bundleId: 'com.spotify.client' },
      { name: 'TeamViewer', version: '15.2.2756', bundleId: 'com.teamviewer.TeamViewer' },
      { name: 'VLC', version: '3.0.18', bundleId: 'org.videolan.vlc' }
    ],
    browsers: [{ name: 'Safari', version: '12.1.1' }, { name: 'Google Chrome', version: '103.0.5060.134' }],
    launchItems: [
      { name: 'com.adobe.fpsaud', scope: 'system daemon' },
      { name: 'com.google.keystone.agent', scope: 'system agent' },
      { name: 'com.mackeeper.MacKeeper.Helper', scope: 'system daemon' },
      { name: 'com.teamviewer.teamviewer', scope: 'system agent' },
      { name: 'com.teamviewer.teamviewer_service', scope: 'system daemon' },
      { name: 'com.mackeeper.MacKeeper.Agent', scope: 'user' }
    ],
    plugins: ['Flash Player.plugin', 'JavaAppletPlugin.plugin', 'Quartz Composer.webplugin']
  },
  backup: { timeMachine: { autoBackup: null, destinations: 0, latest: null }, iCloudSignedIn: true },
  errors: []
};

const macPost = clone(macPre);
Object.assign(macPost, { phase: 'post', collectedAt: '2026-12-13T20:40:00Z' });
macPost.accounts[0].lastLogon = '2026-12-13T20:40:00Z';
macPost.os = { name: 'Mac OS X', version: '10.13.6', build: '17G14042', installDate: '2011-06-04T18:22:10Z', lastBoot: '2026-12-13T19:58:00Z' };
macPost.storage.system.freeKB = 93323264;
macPost.updates.pending = [];
macPost.updates.recentInstalls = [
  { title: 'Safari', version: '13.1.2', date: '2026-12-13T19:20:00Z', process: 'softwareupdated', contentType: null },
  { title: 'Security Update 2020-006', version: '10.13.6', date: '2026-12-13T19:18:00Z', process: 'softwareupdated', contentType: null },
  { title: 'macOS High Sierra', version: '10.13.6', date: '2026-12-13T18:05:00Z', process: 'macOS Installer', contentType: null },
  { title: 'XProtectPlistConfigData', version: '2149', date: '2021-06-03T10:00:00Z', process: 'macOS Installer', contentType: 'config-data' }
].concat(macPre.updates.recentInstalls);
Object.assign(macPost.security, {
  firewall: { status: 'Firewall is enabled. (State = 1)', enabled: true, stealth: false },
  xprotectVersion: '2149',
  xprotectFileDate: '2021-06-03T10:00:00Z',
  autoLogin: { enabled: false, user: null, storedPassword: false },
  guestEnabled: false,
  remoteAccess: { ssh: false, screenSharing: false, fileSharing: false, remoteManagement: false, remoteAppleEvents: false },
  findMy: true
});
macPre.software.apps = addIcons(macPre.software.apps.concat([
  { name: 'CleanMyMac X', version: '4.10.2', bundleId: 'com.macpaw.CleanMyMac4', signer: 'Developer ID: MacPaw Inc.' },
  { name: 'Photo Converter Pro', version: '2.1', bundleId: 'com.pcvt.photoconverter', signer: 'unsigned' }
]).sort((a, b) => a.name.localeCompare(b.name)), ICONS.mac);
macPost.software.apps = macPre.software.apps
  .filter((a) => !/MacKeeper|TeamViewer|Flash|Skype|CleanMyMac|Photo Converter/.test(a.name))
  .map((a) => (a.name === 'Safari' ? Object.assign({}, a, { version: '13.1.2' })
    : a.name === 'Google Chrome' ? Object.assign({}, a, { version: '116.0.5845.187' })
      : a.name === 'iTunes' ? Object.assign({}, a, { version: '12.8.3' }) : a))
  .concat(addIcons([{ name: 'Firefox', version: '115.18.0', bundleId: 'org.mozilla.firefox' }], ICONS.mac))
  .sort((a, b) => a.name.localeCompare(b.name));
macPost.software.browsers = [{ name: 'Safari', version: '13.1.2' }, { name: 'Google Chrome', version: '116.0.5845.187' }, { name: 'Mozilla Firefox', version: '115.18.0' }];
macPost.software.launchItems = [{ name: 'com.google.keystone.agent', scope: 'system agent' }];
macPost.software.plugins = ['Quartz Composer.webplugin'];
macPost.backup = { timeMachine: { autoBackup: '1', destinations: 1, latest: '2026-12-13T20:30:00Z' }, iCloudSignedIn: true };

// ---------------------------------------------- Windows 10 laptop (Dell, 2016)

const winPre = {
  schema: 'checkup/1',
  collector: { name: 'Assess-Windows.ps1', version: '1.0.0', psVersion: '5.1.19041.5007' },
  phase: 'pre',
  platform: 'windows',
  collectedAt: '2026-12-10T16:00:00Z',
  elevated: true,
  device: {
    computerName: 'DESKTOP-7K2Q9LM', manufacturer: 'Dell Inc.', model: 'Inspiron 5559', serial: 'SAMPLE7',
    cpu: 'Intel(R) Core(TM) i5-6200U CPU @ 2.30GHz', cpuCores: 2, cpuThreads: 4, arch: 'AMD64', ramGB: 7.9,
    firmware: '1.6.0', firmwareDate: '2018-03-05T00:00:00Z', chassis: 'laptop', firmwareMode: 'UEFI'
  },
  os: {
    name: 'Windows 10 Home', version: '10.0.19045', build: 19045, ubr: 5011, displayVersion: '22H2', edition: 'Core',
    installationType: 'Client', arch: '64-bit', installDate: '2016-08-14T19:02:00Z', lastBoot: '2026-12-01T08:15:00Z',
    language: 'en-US', activated: true, esuLicenses: []
  },
  storage: {
    volumes: [{ name: 'C:', label: 'OS', fileSystem: 'NTFS', sizeGB: 914.3, freeGB: 41.2, system: true }],
    disks: [{ name: 'ST1000LM035-1RK172', type: 'HDD', bus: 'SATA', sizeGB: 931.5, health: 'Healthy', system: true }],
    smartPredictFailure: false,
    system: { name: 'ST1000LM035-1RK172', type: 'HDD', health: 'Healthy', diskSizeGB: 931.5, predictFailure: false, sizeGB: 914.3, freeGB: 41.2, fileSystem: 'NTFS' }
  },
  battery: { present: true, chargePct: 87, designCapacity: 41998, fullChargeCapacity: 23880, manufacturer: 'SMP', chemistry: 'LION' },
  updates: {
    recent: [
      { title: '2024-10 Cumulative Update for Windows 10 Version 22H2 for x64-based Systems', date: '2024-10-09T03:12:00Z' },
      { title: 'Windows Malicious Software Removal Tool x64 - v5.129', date: '2024-10-09T03:05:00Z' }
    ],
    lastInstalled: '2024-10-09T03:12:00Z',
    policyNoAutoUpdate: 1, policyAUOptions: null, pausedUntil: null, serviceStartMode: 'Manual', notificationLevel: 1, rebootPending: false,
    scanned: true,
    pending: [
      { title: '2025-10 Cumulative Update for Windows 10 Version 22H2 for x64-based Systems', categories: 'Security Updates', severity: 'Critical', kb: '', driver: false },
      { title: '2025-10 Cumulative Update for .NET Framework 3.5, 4.8 and 4.8.1 for Windows 10 Version 22H2 for x64', categories: 'Security Updates', severity: 'Important', kb: '', driver: false },
      { title: 'Windows Malicious Software Removal Tool x64 - v5.137', categories: 'Update Rollups', severity: '', kb: '', driver: false }
    ]
  },
  security: {
    antivirus: [
      { name: 'McAfee LiveSafe', enabled: true, upToDate: false, productState: 266256 },
      { name: 'Windows Defender', enabled: false, upToDate: true, productState: 393472 }
    ],
    defender: { serviceEnabled: true, antivirusEnabled: false, realtime: false, signatureAgeDays: 412, quickScanAgeDays: 4294967295, fullScanAgeDays: 4294967295, runningMode: 'Passive Mode', puaProtection: 0 },
    smartScreen: 'Warn',
    firewall: { profiles: { Domain: true, Private: true, Public: false }, products: [{ name: 'McAfee Firewall', enabled: false }], enabled: false },
    encryption: { method: 'BitLocker', enabled: false, status: 'Off' },
    secureBoot: true,
    tpm: { present: true, version: '2.0', enabled: true, activated: true },
    memoryIntegrity: false,
    uac: { enabled: true, consentPromptAdmin: 5, secureDesktop: 1 },
    autoLogin: { enabled: false, user: null, storedPassword: false },
    remoteAccess: { rdp: false, remoteAssistance: true },
    smb1: false,
    guestEnabled: false,
    adminMembers: ['Administrator', 'Robin', 'Mike']
  },
  accounts: [
    { name: 'Robin', enabled: true, admin: true, lastLogon: '2026-12-10T15:40:00Z', profileLastUsed: '2026-12-10T15:40:00Z', passwordLastSet: '2019-02-01T10:00:00Z', passwordRequired: true, source: 'MicrosoftAccount', builtin: false },
    { name: 'Mike', enabled: true, admin: true, lastLogon: '2021-07-18T19:22:00Z', profileLastUsed: '2021-07-18T21:05:00Z', passwordLastSet: '2018-03-11T16:00:00Z', passwordRequired: true, source: 'Local', builtin: false }
  ],
  software: {
    apps: [
      { name: 'Adobe Acrobat Reader DC', version: '23.006.20320', publisher: 'Adobe' },
      { name: 'AnyDesk', version: 'ad 7.1.8', publisher: 'AnyDesk Software GmbH' },
      { name: 'Dell SupportAssist', version: '3.10.4.18', publisher: 'Dell Inc.' },
      { name: 'Driver Booster 9', version: '9.3.0', publisher: 'IObit' },
      { name: 'Google Chrome', version: '128.0.6613.120', publisher: 'Google LLC' },
      { name: 'iTunes', version: '12.12.10.1', publisher: 'Apple Inc.' },
      { name: 'McAfee LiveSafe', version: '16.0 R95', publisher: 'McAfee, LLC' },
      { name: 'McAfee WebAdvisor', version: '4.1.1.816', publisher: 'McAfee, LLC' },
      { name: 'Microsoft Edge', version: '158.0.3912.48', publisher: 'Microsoft Corporation' },
      { name: 'Microsoft Office Home and Student 2016 - en-us', version: '16.0.4266.1001', publisher: 'Microsoft Corporation' },
      { name: 'Microsoft OneDrive', version: '25.180.0914.0001', publisher: 'Microsoft Corporation' },
      { name: 'Realtek High Definition Audio Driver', version: '6.0.1.7541', publisher: 'Realtek Semiconductor Corp.' },
      { name: 'Spotify', version: '1.2.50.335', publisher: 'Spotify AB' },
      { name: 'WinRAR 6.02 (64-bit)', version: '6.02.0', publisher: 'win.rar GmbH' },
      { name: 'Zoom Workplace', version: '6.2.11', publisher: 'Zoom Video Communications, Inc.' }
    ],
    browsers: [{ name: 'Google Chrome', version: '128.0.6613.120', channel: null }, { name: 'Microsoft Edge', version: '158.0.3912.48', channel: null }],
    startup: [
      { name: 'AnyDesk', command: '"C:\\Program Files (x86)\\AnyDesk\\AnyDesk.exe" --tray', location: 'HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Run' },
      { name: 'Driver Booster', command: '"C:\\Program Files (x86)\\IObit\\Driver Booster\\9.3.0\\DriverBooster.exe" /autorun', location: 'HKLM\\SOFTWARE\\WOW6432Node\\Microsoft\\Windows\\CurrentVersion\\Run' },
      { name: 'McAfee WebAdvisor', command: '"C:\\Program Files\\McAfee\\WebAdvisor\\UIHost.exe"', location: 'HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Run' },
      { name: 'OneDrive', command: '"C:\\Users\\Robin\\AppData\\Local\\Microsoft\\OneDrive\\OneDrive.exe" /background', location: 'HKU\\S-1-5-21\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Run' },
      { name: 'Spotify', command: '"C:\\Users\\Robin\\AppData\\Roaming\\Spotify\\Spotify.exe" --autostart', location: 'HKU\\S-1-5-21\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Run' }
    ]
  },
  backup: { oneDriveSignedIn: true, oneDriveFolderBackup: false, fileHistoryConfigured: false, restorePoints: { count: 0, latest: null } },
  win11: { indicators: [{ key: 'GE24H2', upgEx: 'Red', redReason: 'CpuFms' }, { key: 'GE25H2', upgEx: 'Red', redReason: 'CpuFms' }] },
  errors: []
};

const winPost = clone(winPre);
Object.assign(winPost, { phase: 'post', collectedAt: '2026-12-10T21:30:00Z' });
winPost.os.ubr = 6692;
winPost.os.lastBoot = '2026-12-10T21:02:00Z';
winPost.accounts[0].profileLastUsed = '2026-12-10T21:01:00Z';
winPost.storage.volumes[0].freeGB = 96.4;
winPost.storage.system.freeGB = 96.4;
winPost.updates = {
  recent: [
    { title: '2026-12 Cumulative Update for Windows 10 Version 22H2 for x64-based Systems', date: '2026-12-10T20:41:00Z' },
    { title: '2026-12 Cumulative Update for .NET Framework 3.5, 4.8 and 4.8.1 for Windows 10 Version 22H2 for x64', date: '2026-12-10T20:12:00Z' },
    { title: 'Windows 10 Consumer Extended Security Updates enrollment', date: '2026-12-10T18:20:00Z' },
    { title: 'Windows Malicious Software Removal Tool x64 - v5.150', date: '2026-12-10T18:02:00Z' }
  ].concat(winPre.updates.recent),
  lastInstalled: '2026-12-10T20:41:00Z',
  policyNoAutoUpdate: null, policyAUOptions: null, pausedUntil: null, serviceStartMode: 'Manual', notificationLevel: 4, rebootPending: false,
  scanned: true,
  pending: []
};
winPost.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true, productState: 397568 }];
winPost.security.defender = { serviceEnabled: true, antivirusEnabled: true, realtime: true, signatureAgeDays: 0, quickScanAgeDays: 0, fullScanAgeDays: 0, runningMode: 'Normal', tamperProtected: true, puaProtection: 1 };
winPost.security.firewall = { profiles: { Domain: true, Private: true, Public: true }, products: [], enabled: true };
winPre.software.apps = addIcons(winPre.software.apps.concat([
  { name: 'Ask Toolbar', version: '1.15.31.0', publisher: 'APN, LLC' },
  { name: 'CCleaner', version: '6.29.11342', publisher: 'Piriform Software Ltd' },
  { name: 'Wise Registry Cleaner', version: '11.1.5', publisher: 'WiseCleaner.com' },
  { name: 'SysHelper Service', version: '1.0.3', publisher: '' },
  { name: 'uTorrent', version: '3.6.0.46884', publisher: 'BitTorrent Inc.', scope: 'user' }
]).sort((a, b) => a.name.localeCompare(b.name)), ICONS.win);
winPre.software.browsers = addIcons(winPre.software.browsers, ICONS.win);
winPost.software.apps = winPre.software.apps
  .filter((a) => !/AnyDesk|McAfee|Driver Booster|Wise Registry|SysHelper|CCleaner|Ask Toolbar/.test(a.name))
  .map((a) => (a.name === 'Google Chrome' ? Object.assign({}, a, { version: '158.0.8127.109' })
    : /^Microsoft Office/.test(a.name) ? Object.assign({}, a, { version: '16.0.5478.1000' })
    : /^WinRAR/.test(a.name) ? Object.assign({}, a, { name: 'WinRAR 7.13 (64-bit)', version: '7.13.0' })
    : a.name === 'Zoom Workplace' ? Object.assign({}, a, { version: '7.2.51704' })
    : a.name === 'Spotify' ? Object.assign({}, a, { version: '1.2.80.300' }) : a))
  .concat([{ name: 'Malwarebytes version 5.2.10.204', version: '5.2.10.204', publisher: 'Malwarebytes' }])
  .sort((a, b) => a.name.localeCompare(b.name));
winPost.software.browsers = addIcons([{ name: 'Google Chrome', version: '158.0.8127.109', channel: null }, { name: 'Microsoft Edge', version: '158.0.3912.48', channel: null }], ICONS.win);
winPost.software.startup = winPre.software.startup.filter((s) => !/AnyDesk|Driver Booster|McAfee/.test(s.name));
winPost.backup = { oneDriveSignedIn: true, oneDriveFolderBackup: true, fileHistoryConfigured: false, restorePoints: { count: 1, latest: '2026-12-10T16:13:00Z' } };

// Browser add-ons, notification permissions, search engine and redirection (collector 1.4).
const ext = (browser, user, id, name, version, overrides, enabled) => ({ browser, user, profile: 'Default', id, name, version, enabled: enabled !== false, overrides: overrides || [], icon: null });
winPre.software.extensions = [
  ext('Google Chrome', 'Robin', 'ghbmnnjooekpmoecnnnilnnbdlolhkhi', 'Google Docs Offline', '1.97.1'),
  ext('Google Chrome', 'Robin', 'kbfnbcaeplbcioakkpcpgfkobkghlhen', 'Grammarly: AI Writing Assistant', '14.1210.0'),
  ext('Google Chrome', 'Robin', 'sbaronsearchxxxxxxxxxxxxxxxxxxxx', 'Search Baron', '3.2.1', ['search', 'newtab']),
  ext('Microsoft Edge', 'Robin', 'easypdfconverterxxxxxxxxxxxxxxxx', 'Easy PDF Converter Pro', '1.4.0'),
  ext('Google Chrome', 'Mike', 'couponstodayxxxxxxxxxxxxxxxxxxxx', 'Coupons Today', '2.0.7')
];
winPre.software.browserProfiles = [
  { browser: 'Google Chrome', user: 'Robin', profile: 'Default', notifications: ['news-alerts-now.example', 'prize-winner.example', 'mail.google.com'], search: 'Search Baron', searchHost: 'search-baron.example' },
  { browser: 'Microsoft Edge', user: 'Robin', profile: 'Default', notifications: [], search: null, searchHost: null },
  { browser: 'Google Chrome', user: 'Mike', profile: 'Default', notifications: ['streaming-deals.example'], search: null, searchHost: null }
];
winPre.network = { proxy: { enabled: true, server: '127.0.0.1:8877', autoConfigUrl: null }, hosts: { total: 0, entries: [] }, active: 'Wi-Fi',
  wifi: { ssid: 'LeeFamily', security: 'WPA2-Personal', cipher: 'CCMP', signal: 38, rssi: null, noise: null, channel: '6', band: '2.4 GHz', phy: '802.11n', rateMbps: 65 },
  dns: { servers: ['45.77.10.20', '192.168.1.1'], manual: ['45.77.10.20'] }, shares: [{ name: 'Users', path: 'C:\\Users' }] };
winPost.software.extensions = [winPre.software.extensions[0], winPre.software.extensions[1], Object.assign({}, winPre.software.extensions[4], { enabled: false })];
winPost.software.browserProfiles = [
  { browser: 'Google Chrome', user: 'Robin', profile: 'Default', notifications: ['mail.google.com'], search: null, searchHost: null },
  winPre.software.browserProfiles[1],
  { browser: 'Google Chrome', user: 'Mike', profile: 'Default', notifications: [], search: null, searchHost: null }
];
const upd = (name, id, version, available) => ({ name, id, version, available });
winPre.software.appUpdates = { tool: 'winget', checked: true, reason: null, detail: null, list: [
  upd('Adobe Acrobat Reader DC (64-bit)', 'Adobe.Acrobat.Reader.64-bit', '23.006.20320', '25.001.20937'),
  upd('iTunes', 'Apple.iTunes', '12.12.10.1', '12.13.9.1'),
  upd('Spotify', 'Spotify.Spotify', '1.2.50.335', '1.2.80.300'),
  upd('WinRAR 6.02 (64-bit)', 'RARLab.WinRAR', '6.02.0', '7.23.0'),
  upd('Zoom Workplace', 'Zoom.Zoom', '6.2.11', '7.2.51704')] };
winPost.software.appUpdates = { tool: 'winget', checked: true, reason: null, detail: null, list: [
  winPre.software.appUpdates.list[0], winPre.software.appUpdates.list[1], upd('WinRAR 7.13 (64-bit)', 'RARLab.WinRAR', '7.13.0', '7.23.0')] };
winPost.network = { proxy: { enabled: false, server: null, autoConfigUrl: null }, hosts: { total: 0, entries: [] }, active: 'Wi-Fi',
  wifi: winPre.network.wifi, dns: { servers: ['192.168.1.1'], manual: [] }, shares: [] };
macPre.software.extensions = [
  ext('Google Chrome', 'pat', 'ghbmnnjooekpmoecnnnilnnbdlolhkhi', 'Google Docs Offline', '1.40.0'),
  ext('Google Chrome', 'pat', 'weatherforecastnowxxxxxxxxxxxxxx', 'Weather Forecast Now', '5.1.0', ['newtab'])
];
macPre.software.browserProfiles = [
  { browser: 'Google Chrome', user: 'pat', profile: 'Default', notifications: ['you-won-a-prize.example', 'calendar.google.com'], search: null, searchHost: null }
];
macPre.network = { proxy: { enabled: false, server: null, autoConfigUrl: null }, hosts: { total: 0, entries: [] }, active: 'Wi-Fi',
  wifi: { ssid: null, security: 'WPA2 Personal', cipher: null, signal: null, rssi: -58, noise: -91, channel: '44', band: '5 GHz', phy: '802.11n', rateMbps: 144 },
  dns: { servers: ['192.168.0.1'], manual: [] }, shares: [] };
macPost.software.extensions = [macPre.software.extensions[0]];
macPost.software.browserProfiles = [{ browser: 'Google Chrome', user: 'pat', profile: 'Default', notifications: ['calendar.google.com'], search: null, searchHost: null }];
macPost.network = macPre.network;

// ------------------------------------------------- the UPDATE step (update.json)
// What the update step did between BEFORE and AFTER; the AFTER scans above agree with it.
// Windows: two rounds. Spotify was open the first time, so it was updated in a second round
// after the restart. Dell SupportAssist would not uninstall and is still there.
const prog = (name, id, action, version, available, result, code, message) => ({ name, id, action, version, available, result, code, message });
const winUpdates = { version: 1, runs: [
  { startedAt: '2026-12-10T16:12:00Z', finishedAt: '2026-12-10T20:50:00Z', computer: 'DESKTOP-7K2Q9LM', dryRun: false, restartNeeded: true,
    steps: [
      { key: 'restore-point', state: 'done', message: 'Made a restore point' },
      { key: 'office', state: 'done', message: 'Microsoft Office Home and Student 2016 installed version changed from 16.0.4266.1001 to 16.0.5478.1000.' },
      { key: 'windows-updates', state: 'done', message: 'Installed 4 update(s): 2026-12 Cumulative Update for Windows 10 Version 22H2, 2026-12 Cumulative Update for .NET Framework, Windows 10 Consumer ESU enrollment and 1 more. Restart, then run setup again for anything Windows offers next.' }
    ],
    programs: [
      prog('Ask Toolbar', null, 'remove', '1.15.31.0', '', 'done', 0, 'Removed'),
      prog('CCleaner', 'Piriform.CCleaner', 'remove', '6.29.11342', '', 'done', 0, 'Removed'),
      prog('Dell SupportAssist', 'Dell.SupportAssist', 'remove', '3.10.4.18', '', 'failed', 1603, 'Its uninstaller finished (code 1603), but it is still installed. Remove it in Settings > Apps.'),
      prog('Zoom Workplace', 'Zoom.Zoom', 'update', '6.2.11', '7.2.51704', 'done', 0, 'Updated to 7.2.51704'),
      prog('Spotify', 'Spotify.Spotify', 'update', '1.2.50.335', '1.2.80.300', 'failed', -1978335226, 'Its installer could not start (it may have been blocked, or was still being scanned).')
    ] },
  { startedAt: '2026-12-10T21:05:00Z', finishedAt: '2026-12-10T21:12:00Z', computer: 'DESKTOP-7K2Q9LM', dryRun: false, restartNeeded: false,
    steps: [],
    programs: [prog('Spotify', 'Spotify.Spotify', 'update', '1.2.50.335', '1.2.80.300', 'done', 0, 'Updated to 1.2.80.300')] }
] };
// Mac: Chrome updated with Homebrew, MacKeeper removed, and Software Update opened for the
// macOS upgrade, which finished later in the afternoon.
const macUpdates = { version: 1, runs: [
  { startedAt: '2026-12-13T15:35:00Z', finishedAt: '2026-12-13T15:58:00Z', computer: "Pat's MacBook Pro", dryRun: false, restartNeeded: false,
    steps: [{ key: 'macos-updates', state: 'started', message: 'Software Update is open. Install the updates listed there; the Mac restarts on its own.' }],
    programs: [
      prog('google-chrome', 'google-chrome', 'update', '103.0.5060.134', '116.0.5845.187', 'done', 0, 'Updated to 116.0.5845.187'),
      prog('MacKeeper', null, 'remove', '5.9.2', '', 'done', 0, 'Removed')
    ] }
] };

// ------------------------------------------------------------------- write

const samples = {
  mac: {
    pre: macPre, post: macPost, updates: macUpdates,
    meta: {
      client: 'Pat Jones', deviceNickname: "Pat's MacBook Pro",
      tasks: [1, 9],
      otherWork: ['Ran a Malwarebytes scan: removed 2 adware items left behind by MacKeeper', 'Set up Time Machine on a new 1 TB external drive'],
      password: { checked: true, changed: false, crit: { guess: true, unique: true, hidden: true, private: true } },
      note: 'Thanks for letting me take a look! This Mac has served you well for 15 years. It is safer now, but see the first recommendation about what to plan for next.'
    }
  },
  win: {
    pre: winPre, post: winPost, updates: winUpdates,
    meta: {
      client: 'Robin Lee', deviceNickname: "Robin's Dell laptop",
      tasks: [1, 2, 5, 9],
      otherWork: ['Uninstalled AnyDesk: Robin did not recognize it (likely left by a scam call last year)', 'Turned on two-step verification for the Microsoft account', 'Left uTorrent in place: Robin uses it, and we talked about only downloading files from trusted sources'],
      password: { checked: true, changed: true, crit: { length: true, guess: true, unique: true, hidden: true, private: true } },
      note: ''
    }
  }
};

fs.mkdirSync(path.join(root, 'docs', 'samples'), { recursive: true });
const write = (rel, obj) => fs.writeFileSync(path.join(root, rel), JSON.stringify(obj, null, 2) + '\n');
write('docs/samples/mac-2011-pre.json', macPre);
write('docs/samples/mac-2011-post.json', macPost);
write('docs/samples/windows10-pre.json', winPre);
write('docs/samples/windows10-post.json', winPost);
write('docs/samples/mac-2011-update.json', macUpdates);
write('docs/samples/windows10-update.json', winUpdates);
fs.writeFileSync(path.join(root, 'kit/app/samples.js'),
  '/* Fictional sample assessments for the Report Builder. Generated by tools/make-samples.js. */\n' +
  'window.CHECKUP_SAMPLES = ' + JSON.stringify(samples) + ';\n');
console.log('Wrote docs/samples/*.json and kit/app/samples.js');
