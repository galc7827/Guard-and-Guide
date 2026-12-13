/*
 * Computer Check-Up Kit - knowledge base.
 *
 * Support dates and limits used for recommendations. Dates are 'YYYY-MM' (end of
 * that month) or 'YYYY-MM-DD'. `approx: true` marks a date estimated from the
 * vendor's usual pattern rather than announced.
 *
 * KEEP THIS CURRENT: when a vendor announces new dates, edit them here and bump
 * dataDate. Everything else in the kit reads from this file.
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.CheckupKB = factory();
}(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  return {
    dataDate: '2026-12-13',

    // ---------------------------------------------------------------- macOS
    // end = last month Apple shipped security fixes (or expected end).
    macos: [
      { v: '10.6', name: 'Snow Leopard', end: '2013-09' },
      { v: '10.7', name: 'Lion', end: '2014-10' },
      { v: '10.8', name: 'Mountain Lion', end: '2015-08' },
      { v: '10.9', name: 'Mavericks', end: '2016-12' },
      { v: '10.10', name: 'Yosemite', end: '2017-07' },
      { v: '10.11', name: 'El Capitan', end: '2018-07' },
      { v: '10.12', name: 'Sierra', end: '2019-09' },
      { v: '10.13', name: 'High Sierra', end: '2020-11' },
      { v: '10.14', name: 'Mojave', end: '2021-07' },
      { v: '10.15', name: 'Catalina', end: '2022-07' },
      { v: '11', name: 'Big Sur', end: '2023-09' },
      { v: '12', name: 'Monterey', end: '2024-07' },
      { v: '13', name: 'Ventura', end: '2025-09' },
      { v: '14', name: 'Sonoma', end: '2026-09', approx: true },
      { v: '15', name: 'Sequoia', end: '2027-09', approx: true },
      // Apple: Intel Macs on Tahoe get security updates for about three years.
      { v: '26', name: 'Tahoe', end: '2028-09', approx: true },
      { v: '27', name: 'Golden Gate', end: null }
    ],
    macCurrent: '27',

    // Model identifier -> [marketing name, newest macOS it officially runs].
    // Apple silicon models (M1 and later) are detected separately and run the current macOS.
    macModels: {
      'MacBookPro3,1': ['MacBook Pro (Mid/Late 2007)', '10.11'],
      'MacBookPro4,1': ['MacBook Pro (Early 2008)', '10.11'],
      'MacBookPro5,1': ['MacBook Pro (15-inch, Late 2008)', '10.11'],
      'MacBookPro5,2': ['MacBook Pro (17-inch, Early/Mid 2009)', '10.11'],
      'MacBookPro5,3': ['MacBook Pro (15-inch, Mid 2009)', '10.11'],
      'MacBookPro5,4': ['MacBook Pro (15-inch, Mid 2009)', '10.11'],
      'MacBookPro5,5': ['MacBook Pro (13-inch, Mid 2009)', '10.11'],
      'MacBookPro6,1': ['MacBook Pro (17-inch, Mid 2010)', '10.13'],
      'MacBookPro6,2': ['MacBook Pro (15-inch, Mid 2010)', '10.13'],
      'MacBookPro7,1': ['MacBook Pro (13-inch, Mid 2010)', '10.13'],
      'MacBookPro8,1': ['MacBook Pro (13-inch, Early/Late 2011)', '10.13'],
      'MacBookPro8,2': ['MacBook Pro (15-inch, Early/Late 2011)', '10.13'],
      'MacBookPro8,3': ['MacBook Pro (17-inch, Early/Late 2011)', '10.13'],
      'MacBookPro9,1': ['MacBook Pro (15-inch, Mid 2012)', '10.15'],
      'MacBookPro9,2': ['MacBook Pro (13-inch, Mid 2012)', '10.15'],
      'MacBookPro10,1': ['MacBook Pro (Retina, 15-inch, Mid 2012/Early 2013)', '10.15'],
      'MacBookPro10,2': ['MacBook Pro (Retina, 13-inch, Late 2012/Early 2013)', '10.15'],
      'MacBookPro11,1': ['MacBook Pro (Retina, 13-inch, Late 2013/Mid 2014)', '11'],
      'MacBookPro11,2': ['MacBook Pro (Retina, 15-inch, Late 2013/Mid 2014)', '11'],
      'MacBookPro11,3': ['MacBook Pro (Retina, 15-inch, Late 2013/Mid 2014)', '11'],
      'MacBookPro11,4': ['MacBook Pro (Retina, 15-inch, Mid 2015)', '12'],
      'MacBookPro11,5': ['MacBook Pro (Retina, 15-inch, Mid 2015)', '12'],
      'MacBookPro12,1': ['MacBook Pro (Retina, 13-inch, Early 2015)', '12'],
      'MacBookPro13,1': ['MacBook Pro (13-inch, 2016, Two Thunderbolt 3 ports)', '12'],
      'MacBookPro13,2': ['MacBook Pro (13-inch, 2016, Four Thunderbolt 3 ports)', '12'],
      'MacBookPro13,3': ['MacBook Pro (15-inch, 2016)', '12'],
      'MacBookPro14,1': ['MacBook Pro (13-inch, 2017, Two Thunderbolt 3 ports)', '13'],
      'MacBookPro14,2': ['MacBook Pro (13-inch, 2017, Four Thunderbolt 3 ports)', '13'],
      'MacBookPro14,3': ['MacBook Pro (15-inch, 2017)', '13'],
      'MacBookPro15,1': ['MacBook Pro (15-inch, 2018/2019)', '15'],
      'MacBookPro15,2': ['MacBook Pro (13-inch, 2018/2019, Four Thunderbolt 3 ports)', '15'],
      'MacBookPro15,3': ['MacBook Pro (15-inch, 2019)', '15'],
      'MacBookPro15,4': ['MacBook Pro (13-inch, 2019, Two Thunderbolt 3 ports)', '15'],
      'MacBookPro16,1': ['MacBook Pro (16-inch, 2019)', '26'],
      'MacBookPro16,2': ['MacBook Pro (13-inch, 2020, Four Thunderbolt 3 ports)', '26'],
      'MacBookPro16,3': ['MacBook Pro (13-inch, 2020, Two Thunderbolt 3 ports)', '15'],
      'MacBookPro16,4': ['MacBook Pro (16-inch, 2019)', '26'],

      'MacBookAir2,1': ['MacBook Air (Late 2008/Mid 2009)', '10.11'],
      'MacBookAir3,1': ['MacBook Air (11-inch, Late 2010)', '10.13'],
      'MacBookAir3,2': ['MacBook Air (13-inch, Late 2010)', '10.13'],
      'MacBookAir4,1': ['MacBook Air (11-inch, Mid 2011)', '10.13'],
      'MacBookAir4,2': ['MacBook Air (13-inch, Mid 2011)', '10.13'],
      'MacBookAir5,1': ['MacBook Air (11-inch, Mid 2012)', '10.15'],
      'MacBookAir5,2': ['MacBook Air (13-inch, Mid 2012)', '10.15'],
      'MacBookAir6,1': ['MacBook Air (11-inch, Mid 2013/Early 2014)', '11'],
      'MacBookAir6,2': ['MacBook Air (13-inch, Mid 2013/Early 2014)', '11'],
      'MacBookAir7,1': ['MacBook Air (11-inch, Early 2015)', '12'],
      'MacBookAir7,2': ['MacBook Air (13-inch, Early 2015/2017)', '12'],
      'MacBookAir8,1': ['MacBook Air (Retina, 13-inch, 2018)', '14'],
      'MacBookAir8,2': ['MacBook Air (Retina, 13-inch, 2019)', '14'],
      'MacBookAir9,1': ['MacBook Air (Retina, 13-inch, 2020)', '15'],

      'MacBook5,1': ['MacBook (13-inch, Aluminum, Late 2008)', '10.11'],
      'MacBook5,2': ['MacBook (13-inch, Early/Mid 2009)', '10.11'],
      'MacBook6,1': ['MacBook (13-inch, Late 2009)', '10.13'],
      'MacBook7,1': ['MacBook (13-inch, Mid 2010)', '10.13'],
      'MacBook8,1': ['MacBook (Retina, 12-inch, Early 2015)', '11'],
      'MacBook9,1': ['MacBook (Retina, 12-inch, Early 2016)', '12'],
      'MacBook10,1': ['MacBook (Retina, 12-inch, 2017)', '13'],

      'iMac7,1': ['iMac (Mid 2007)', '10.11'],
      'iMac8,1': ['iMac (Early 2008)', '10.11'],
      'iMac9,1': ['iMac (Early/Mid 2009)', '10.11'],
      'iMac10,1': ['iMac (Late 2009)', '10.13'],
      'iMac11,1': ['iMac (27-inch, Late 2009)', '10.13'],
      'iMac11,2': ['iMac (21.5-inch, Mid 2010)', '10.13'],
      'iMac11,3': ['iMac (27-inch, Mid 2010)', '10.13'],
      'iMac12,1': ['iMac (21.5-inch, Mid 2011)', '10.13'],
      'iMac12,2': ['iMac (27-inch, Mid 2011)', '10.13'],
      'iMac13,1': ['iMac (21.5-inch, Late 2012)', '10.15'],
      'iMac13,2': ['iMac (27-inch, Late 2012)', '10.15'],
      'iMac13,3': ['iMac (21.5-inch, Early 2013)', '10.15'],
      'iMac14,1': ['iMac (21.5-inch, Late 2013)', '10.15'],
      'iMac14,2': ['iMac (27-inch, Late 2013)', '10.15'],
      'iMac14,3': ['iMac (21.5-inch, Late 2013)', '10.15'],
      'iMac14,4': ['iMac (21.5-inch, Mid 2014)', '11'],
      'iMac15,1': ['iMac (Retina 5K, 27-inch, Late 2014/Mid 2015)', '11'],
      'iMac16,1': ['iMac (21.5-inch, Late 2015)', '12'],
      'iMac16,2': ['iMac (Retina 4K, 21.5-inch, Late 2015)', '12'],
      'iMac17,1': ['iMac (Retina 5K, 27-inch, Late 2015)', '12'],
      'iMac18,1': ['iMac (21.5-inch, 2017)', '13'],
      'iMac18,2': ['iMac (Retina 4K, 21.5-inch, 2017)', '13'],
      'iMac18,3': ['iMac (Retina 5K, 27-inch, 2017)', '13'],
      'iMac19,1': ['iMac (Retina 5K, 27-inch, 2019)', '15'],
      'iMac19,2': ['iMac (Retina 4K, 21.5-inch, 2019)', '15'],
      'iMac20,1': ['iMac (Retina 5K, 27-inch, 2020)', '26'],
      'iMac20,2': ['iMac (Retina 5K, 27-inch, 2020)', '26'],
      'iMacPro1,1': ['iMac Pro (2017)', '15'],

      'Macmini3,1': ['Mac mini (Early/Late 2009)', '10.11'],
      'Macmini4,1': ['Mac mini (Mid 2010)', '10.13'],
      'Macmini5,1': ['Mac mini (Mid 2011)', '10.13'],
      'Macmini5,2': ['Mac mini (Mid 2011)', '10.13'],
      'Macmini5,3': ['Mac mini Server (Mid 2011)', '10.13'],
      'Macmini6,1': ['Mac mini (Late 2012)', '10.15'],
      'Macmini6,2': ['Mac mini (Late 2012)', '10.15'],
      'Macmini7,1': ['Mac mini (Late 2014)', '12'],
      'Macmini8,1': ['Mac mini (2018)', '15'],

      'MacPro3,1': ['Mac Pro (Early 2008)', '10.11'],
      'MacPro4,1': ['Mac Pro (Early 2009)', '10.11'],
      'MacPro5,1': ['Mac Pro (Mid 2010/Mid 2012)', '10.13', 'Can run macOS Mojave (10.14) if fitted with a Metal-capable graphics card.'],
      'MacPro6,1': ['Mac Pro (Late 2013)', '12'],
      'MacPro7,1': ['Mac Pro (2019)', '26']
    },

    // Mac models where RAM is user-upgradeable: id -> max GB that works in practice.
    macRamMax: {
      'MacBookPro5,1': 8, 'MacBookPro5,2': 8, 'MacBookPro5,3': 8, 'MacBookPro5,4': 8, 'MacBookPro5,5': 8,
      'MacBookPro6,1': 8, 'MacBookPro6,2': 8, 'MacBookPro7,1': 16,
      'MacBookPro8,1': 16, 'MacBookPro8,2': 16, 'MacBookPro8,3': 16,
      'MacBookPro9,1': 16, 'MacBookPro9,2': 16,
      'MacBook5,1': 8, 'MacBook5,2': 6, 'MacBook6,1': 16, 'MacBook7,1': 16,
      'Macmini3,1': 8, 'Macmini4,1': 16, 'Macmini5,1': 16, 'Macmini5,2': 16, 'Macmini5,3': 16,
      'Macmini6,1': 16, 'Macmini6,2': 16, 'Macmini8,1': 64,
      'iMac10,1': 16, 'iMac11,1': 16, 'iMac11,2': 16, 'iMac11,3': 32, 'iMac12,1': 16, 'iMac12,2': 32,
      'iMac13,2': 32, 'iMac14,2': 32, 'iMac15,1': 32, 'iMac17,1': 64, 'iMac18,3': 64, 'iMac19,1': 128, 'iMac20,1': 128, 'iMac20,2': 128,
      'MacPro5,1': 64, 'MacPro6,1': 128, 'MacPro7,1': 1536
    },

    // How hard it is to fit an SSD.  easy = standard 2.5-inch SATA drive swap.
    macSsdUpgrade: {
      easy: ['MacBookPro5,', 'MacBookPro6,', 'MacBookPro7,', 'MacBookPro8,', 'MacBookPro9,', 'MacBook5,', 'MacBook6,', 'MacBook7,', 'Macmini3,', 'Macmini4,', 'Macmini5,', 'Macmini6,', 'MacPro'],
      involved: ['iMac7,', 'iMac8,', 'iMac9,', 'iMac10,', 'iMac11,', 'iMac12,', 'iMac13,', 'iMac14,', 'iMac15,', 'iMac16,', 'iMac17,', 'iMac18,', 'iMac19,']
    },

    // Known hardware problems worth mentioning.
    macKnownIssues: {
      'MacBookPro8,2': 'The 2011 15-inch and 17-inch MacBook Pro often develop graphics-chip (AMD Radeon) failures: a garbled screen, stripes, or restarts. Apple\'s repair program has ended, but repair shops can disable the faulty chip so the Mac keeps working.',
      'MacBookPro8,3': 'The 2011 15-inch and 17-inch MacBook Pro often develop graphics-chip (AMD Radeon) failures: a garbled screen, stripes, or restarts. Apple\'s repair program has ended, but repair shops can disable the faulty chip so the Mac keeps working.',
      'MacBookPro6,2': 'Some Mid 2010 15-inch MacBook Pros have a failing NVIDIA graphics chip (kernel panics, restarts). Apple\'s repair program has ended.'
    },

    // -------------------------------------------------------------- Windows
    // end = consumer (Home/Pro) end; entEnd = Enterprise/Education; esuEnd = paid/free extended updates.
    windows: [
      { build: 2600, product: 'Windows XP', version: '', end: '2014-04-08' },
      { build: 6002, product: 'Windows Vista', version: '', end: '2017-04-11' },
      { build: 7600, product: 'Windows 7', version: '', end: '2020-01-14' },
      { build: 7601, product: 'Windows 7', version: 'SP1', end: '2020-01-14' },
      { build: 9200, product: 'Windows 8', version: '', end: '2016-01-12' },
      { build: 9600, product: 'Windows 8.1', version: '', end: '2023-01-10' },
      { build: 10240, product: 'Windows 10', version: '1507', end: '2017-05-09' },
      { build: 10586, product: 'Windows 10', version: '1511', end: '2017-10-10' },
      { build: 14393, product: 'Windows 10', version: '1607', end: '2018-04-10', ltscEnd: '2026-10-13' },
      { build: 15063, product: 'Windows 10', version: '1703', end: '2018-10-09' },
      { build: 16299, product: 'Windows 10', version: '1709', end: '2019-04-09' },
      { build: 17134, product: 'Windows 10', version: '1803', end: '2019-11-12' },
      { build: 17763, product: 'Windows 10', version: '1809', end: '2020-11-10', ltscEnd: '2029-01-09' },
      { build: 18362, product: 'Windows 10', version: '1903', end: '2020-12-08' },
      { build: 18363, product: 'Windows 10', version: '1909', end: '2021-05-11', entEnd: '2022-05-10' },
      { build: 19041, product: 'Windows 10', version: '2004', end: '2021-12-14' },
      { build: 19042, product: 'Windows 10', version: '20H2', end: '2022-05-10', entEnd: '2023-05-09' },
      { build: 19043, product: 'Windows 10', version: '21H1', end: '2022-12-13' },
      { build: 19044, product: 'Windows 10', version: '21H2', end: '2023-06-13', entEnd: '2024-06-11', ltscEnd: '2027-01-12' },
      // Consumer ESU was extended in June 2026 to 2027-10-12 (enrolled PCs).
      { build: 19045, product: 'Windows 10', version: '22H2', end: '2025-10-14', esuEnd: '2027-10-12' },
      { build: 22000, product: 'Windows 11', version: '21H2', end: '2023-10-10', entEnd: '2024-10-08' },
      { build: 22621, product: 'Windows 11', version: '22H2', end: '2024-10-08', entEnd: '2025-10-14' },
      { build: 22631, product: 'Windows 11', version: '23H2', end: '2025-11-11', entEnd: '2026-11-10' },
      { build: 26100, product: 'Windows 11', version: '24H2', end: '2026-10-13', entEnd: '2027-10-12', ltscEnd: '2029-10-09' },
      { build: 26200, product: 'Windows 11', version: '25H2', end: '2027-10-12', entEnd: '2028-10-10' },
      { build: 26300, product: 'Windows 11', version: '26H2', end: '2028-10-10', entEnd: '2029-10-09' },
      { build: 28000, product: 'Windows 11', version: '26H1', end: '2028-03', approx: true }
    ],
    winLatest: { product: 'Windows 11', version: '26H2' },

    // ------------------------------------------------------------- Browsers
    // For each browser: rows of [newest OS version it still covers, last browser version].
    // Mac rows use macOS version keys; Windows rows use the build number.
    browserLimits: {
      macos: {
        'Google Chrome': [['10.8', '49'], ['10.9', '65'], ['10.10', '87'], ['10.12', '103'], ['10.14', '116'], ['10.15', '128'], ['11', '138'], ['12', '150']],
        'Microsoft Edge': [['10.11', null], ['10.14', '116', true], ['10.15', '128'], ['11', '138'], ['12', '150']],
        // Firefox ESR 115 keeps getting security fixes on 10.12-10.14 (extended several times).
        'Mozilla Firefox': [['10.8', '45 ESR'], ['10.11', '78 ESR'], ['10.14', '115 ESR', false, { esr: '115', until: '2027-03', approx: true }]]
      },
      windows: {
        'Google Chrome': [[6002, '49'], [9600, '109']],
        'Microsoft Edge': [[6002, null], [9600, '109']],
        'Mozilla Firefox': [[6002, '52 ESR'], [9600, '115 ESR', false, { esr: '115', until: '2027-03', approx: true }]]
      }
    },
    // Chromium-based browsers follow Chrome's OS limits closely.
    chromiumBrowsers: ['Brave', 'Opera', 'Vivaldi'],

    // Rough "current version" estimate so very old browsers can be flagged.
    // Anchors seen on 2026-12-13; 28-day steps undercount on purpose (fewer false alarms).
    browserCadence: {
      'Google Chrome': { version: 158, date: '2026-12-13', days: 28 },
      'Microsoft Edge': { version: 158, date: '2026-12-13', days: 28 },
      'Mozilla Firefox': { version: 160, date: '2026-12-13', days: 28 },
      'Brave': { version: 158, date: '2026-12-13', days: 28, chromium: true },
      'Opera': { version: 140, date: '2026-12-13', days: 35 },
      'Vivaldi': { version: 7, date: '2026-12-13', days: 365, skip: true }
    },

    // Safari's last version on each macOS (Safari follows the OS's support).
    safariLast: { '10.11': '11.1.2', '10.12': '12.1.2', '10.13': '13.1.2', '10.14': '14.1.2', '10.15': '15.6.1', '11': '16.6.1', '12': '17.6', '13': '18.6' },

    // ------------------------------------------------- Software to flag
    // Remote-control tools: legitimate, but a favorite of tech-support scammers.
    remoteTools: [
      ['TeamViewer', 'teamviewer'], ['AnyDesk', 'anydesk'], ['LogMeIn', 'logmein'],
      ['GoTo Resolve / GoToAssist', 'goto ?resolve|gotoassist|goto ?opener'], ['UltraViewer', 'ultraviewer'],
      ['ScreenConnect', 'screenconnect|connectwise control'], ['Splashtop', 'splashtop'], ['RustDesk', 'rustdesk'],
      ['Supremo', '^supremo'], ['Ammyy Admin', 'ammyy'], ['RemotePC', 'remotepc'], ['Zoho Assist', 'zoho assist'],
      ['Chrome Remote Desktop', 'chrome remote desktop'], ['VNC', 'realvnc|tightvnc|ultravnc|tigervnc|vnc (server|viewer|connect)'],
      ['AeroAdmin', 'aeroadmin'], ['DWService', 'dwagent|dwservice'], ['HopToDesk', 'hoptodesk'],
      ['Iperius Remote', 'iperius remote'], ['BeyondTrust / Bomgar', 'bomgar|beyondtrust remote'],
      ['Atera', '^atera'], ['NinjaOne', 'ninjarmm|ninjaone'], ['Action1', 'action1'], ['Getscreen.me', 'getscreen'],
      ['Remote Utilities', 'remote utilities'], ['Microsoft Quick Assist', 'quick assist']
    ],

    // Potentially unwanted programs: "cleaners", fake optimizers, adware browsers.
    pups: [
      ['MacKeeper', 'mackeeper'], ['Advanced Mac Cleaner', 'advanced mac cleaner'], ['Mac Auto Fixer', 'mac auto fixer'],
      ['Mac Cleanup Pro', 'mac cleanup pro'], ['Smart Mac Booster', 'smart mac booster'], ['MacBooster', 'macbooster'],
      ['Mac Mechanic', 'mac mechanic'], ['Advanced Mac Tuneup', 'mac tuneup'], ['Mac Tonic', 'mac tonic'],
      ['Mac Speedup Pro', 'mac speedup'], ['Genieo', 'genieo'],
      ['Reimage', 'reimage'], ['Restoro', 'restoro'], ['PC Optimizer', 'pc optimizer'], ['Driver Booster', 'driver booster'],
      ['Advanced SystemCare', 'advanced systemcare'], ['Driver Support', '^driver support'], ['DriverFix', 'driverfix'],
      ['Driver updater', 'driver ?updater|driver tonic|driver easy|drivermax'], ['Segurazo / SAntivirus', 'segurazo|santivirus'],
      ['Wave Browser', 'wave browser'], ['WebNavigator', 'webnavigator'], ['OneLaunch', 'onelaunch'], ['Shift Browser', 'shift browser'],
      ['Search Protect', 'search protect'], ['Ask Toolbar', 'ask toolbar'], ['Babylon', 'babylon'], ['ByteFence', 'bytefence'],
      ['Total PC Cleaner', 'total pc cleaner'], ['PC Accelerate', 'pc accelerate'], ['MyPC Backup', 'mypc backup'],
      ['SlimCleaner', 'slimcleaner'], ['PC Cleaner Pro', 'pc cleaner pro'], ['Bonzi', 'bonzi'], ['McAfee WebAdvisor', 'webadvisor'],
      ['Hola VPN', '^hola'], ['PC App Store', 'pc app store'], ['Iobit Uninstaller', 'iobit']
    ],

    // Unsupported or vulnerable software. minVersion: flag only versions below it.
    oldSoftware: [
      { name: 'Adobe Flash Player', re: 'flash player', why: 'discontinued in 2020 and no longer safe' },
      { name: 'QuickTime for Windows', re: '^quicktime', platform: 'windows', why: 'abandoned by Apple in 2016 with unfixed security holes' },
      { name: 'Microsoft Silverlight', re: 'silverlight', why: 'support ended in October 2021' },
      { name: 'Adobe Shockwave Player', re: 'shockwave', why: 'discontinued in 2019' },
      { name: 'Old Java runtime', re: '^java(\\(tm\\))? ?(6|7)\\b|^j2se', why: 'Java 6 and 7 stopped getting fixes years ago' },
      { name: 'Python 2', re: '^python 2\\.', why: 'support ended in January 2020' },
      { name: 'Skype (classic)', re: '^skype( version| \\d|$)', why: 'Microsoft shut Skype down in May 2025' },
      { name: 'Microsoft Office 2007', re: 'office.*2007', why: 'support ended in October 2017' },
      { name: 'Microsoft Office 2010', re: 'office.*2010', why: 'support ended in October 2020' },
      { name: 'Microsoft Office 2013', re: 'office.*2013', why: 'support ended in April 2023' },
      { name: 'Microsoft Office 2016', re: 'office.*2016', why: 'support ended in October 2025' },
      { name: 'Microsoft Office 2019', re: 'office.*2019', why: 'support ended in October 2025' },
      { name: 'Microsoft Office 2021', re: 'office.*2021', why: 'support ended in October 2026' },
      { name: 'Microsoft Office 2011 for Mac', re: '^microsoft (word|excel|powerpoint|outlook)$', platform: 'macos', minVersion: '15', why: 'support ended in 2017' },
      { name: 'Adobe Reader (old)', re: '^adobe (acrobat )?reader (9|x|xi)\\b', why: 'no longer supported; replace with the current Acrobat Reader' },
      { name: 'WinRAR (old version)', re: '^winrar', minVersion: '7.13', why: 'older versions have security holes that are actively exploited' },
      { name: '7-Zip (old version)', re: '^7-zip', minVersion: '25.01', why: 'older versions have known security holes' }
    ],

    // Backup software that counts as "backup present".
    backupApps: [
      'backblaze', 'carbonite', 'crashplan', 'idrive', 'acronis', 'macrium', 'veeam', 'easeus todo backup', 'aomei backupper',
      'paragon backup', 'carbon copy cloner', 'superduper', '^arq', 'chronosync', 'synology drive', 'synology active backup',
      'google drive', 'dropbox', 'pcloud', 'sync.com'
    ],

    // Sign-in password checklist in the Report Builder. The technician ticks what is true;
    // the password itself is never stored. core: failing it makes the password weak.
    // label = tick box, short/miss = report check row, problem = recommendation text.
    passwordCriteria: [
      { id: 'length', core: true, label: 'At least 12 characters long, or 3 or more random words',
        short: '12+ characters', miss: 'too short', problem: 'is too short' },
      { id: 'guess', core: true, label: 'Hard to guess: not a name, birthday, pet, address, team, keyboard pattern (qwerty, 1234) or "password"',
        short: 'hard to guess', miss: 'easy to guess', problem: 'is easy to guess' },
      { id: 'unique', label: 'Not used for email, banking or any other account (ask the owner)',
        short: 'not used elsewhere', miss: 'also used for other accounts', problem: 'is also used for other accounts' },
      { id: 'hidden', label: 'Not written on or near the computer (a note kept safely at home, or a password manager, is fine)',
        short: 'not left near the computer', miss: 'written down near the computer', problem: 'is written down near the computer' },
      { id: 'private', label: 'Known only to the people who use this computer (ask the owner)',
        short: 'kept private', miss: 'known to others', problem: 'is known to people who do not use this computer' }
    ],

    // Common hands-on jobs offered as tick boxes in the Report Builder ("What I did").
    commonTasks: [
      'Made a backup or restore point before starting',
      'Cleaned dust out of the vents and fans',
      'Ran a full malware scan',
      'Removed unwanted browser extensions and reset the home page and search engine',
      'Updated drivers and firmware',
      'Reviewed startup programs so the computer starts faster',
      'Set up a password manager',
      'Turned on two-step verification for key accounts',
      'Checked the battery, charger and cables',
      'Showed the owner how to spot scam pop-ups and calls'
    ],
    // Antivirus apps on Mac (for display only).
    macAntivirus: ['malwarebytes', 'intego', 'sophos', 'avast', 'avg', 'bitdefender', 'norton', 'mcafee', 'eset', 'kaspersky', 'trend micro', 'clamxav']
  };
}));
