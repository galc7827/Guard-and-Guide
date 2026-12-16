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
      { v: '13', name: 'Ventura', end: '2025-08' },
      { v: '14', name: 'Sonoma', end: '2026-08' },
      { v: '15', name: 'Sequoia', end: '2027-09', approx: true },
      // Apple has said Intel Macs on Tahoe will get security updates for at least three years.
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
      'MacBookPro6,2': 'Some Mid 2010 15-inch MacBook Pros have a failing NVIDIA graphics chip (kernel panics, restarts). A repair shop may be able to fix it.'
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
      { build: 28000, product: 'Windows 11', version: '26H1', end: '2028-03-14', entEnd: '2029-03-13' }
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
      'Google Chrome': { version: 159, date: '2026-12-13', days: 28 },
      'Microsoft Edge': { version: 158, date: '2026-12-13', days: 28 },
      'Mozilla Firefox': { version: 162, date: '2026-12-13', days: 28 },
      'Brave': { version: 159, date: '2026-12-13', days: 28, chromium: true },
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
      ['Hola VPN', '^hola'], ['PC App Store', 'pc app store'], ['Iobit Uninstaller', 'iobit'],
      ['Fortect', 'fortect'], ['Outbyte', 'outbyte'], ['SpyHunter', 'spyhunter'], ['PC Protect', 'pc ?protect'],
      ['OneStart', 'onestart'], ['PDF Spark / PDF Hub', 'pdf ?(spark|hub)'], ['Manual Finder', 'manual finder'],
      ['Conduit / Mindspark toolbars', 'conduit|mindspark|mywebsearch']
    ],

    // Other programs worth questioning, matched by name: [what it is, pattern, verdict, why].
    // 'remove': suggest removing it. 'ask': ask the owner; remove it if nobody uses it.
    // Programs with no listed maker (Windows) or not signed by a known developer (Mac) are
    // flagged 'ask' as well, in the engine.
    appFlags: [
      ['Cleaner or speed-up program', 'ccleaner|\\b(cleaner|clean ?up|optimi[sz]er|booster|speed ?up|tune ?up|fixer|registry|pc repair)\\b', 'remove', 'a "cleaner" or "speed-up" program. The computer does not need one, and most show scary warnings to sell upgrades'],
      ['Driver updater', 'driver ?(updater|booster|fix|support|easy|genius|reviver|tonic|max|talent|hub)', 'remove', 'a driver updater. Windows Update already does this, and these often install the wrong drivers'],
      ['Toolbar or search changer', 'toolbar|search ?(protect|manager|assistant|bar|helper)|new ?tab', 'remove', 'changes the web browser\'s search or home page to show ads'],
      ['Shopping add-on', 'coupon|shopping ?(assistant|helper)|price ?(comparison|checker|alert)|deals? ?finder', 'remove', 'shows ads and tracks shopping'],
      ['Crypto miner', '\\bminer\\b|nicehash|xmrig|crypto ?tab', 'remove', 'uses the computer to make cryptocurrency, which slows it down and wears it out'],
      ['Free VPN', 'free ?vpn|betternet|urban ?vpn|touch ?vpn|hotspot shield', 'ask', 'free VPN services often sell what you do online'],
      ['File-sharing (torrent) program', 'torrent|vuze|frostwire|limewire|bitcomet', 'ask', 'file-sharing programs often come with adware, and files from them can carry viruses'],
      ['Mac cleaner', 'cleanmymac|^onyx$', 'ask', 'not needed: macOS keeps itself tidy'],
      ['Extra that came with the computer', 'wildtangent|booking\\.com|amazon assistant|dropbox (promotion|offer)', 'ask', 'a trial or extra that came with the computer and is not needed']
    ],

    // Browser add-ons. Add-ons that change the search engine, home page or new tab page are
    // flagged in the engine; these name patterns (and appFlags) catch common junk add-ons.
    addonFlags: [
      ['Free utility add-on', '\\b(pdf|file|video|audio|image) ?(converter|convert|merger|downloader)\\b|video ?download|youtube ?(download|mp3)|\\bweather\\b|manuals? ?(finder|search|online)|package ?track|track ?(my )?package|e-?mail ?(login|access|checker)|maps? (and|&) directions|easy ?(maps|recipes|pdf)|recipes? ?(search|hub|now)|streaming ?(search|plus|guide|hub)|\\b(tv|sports?|games?|movies?|news|lottery|horoscope) ?(search|hub|tab|plus|now)\\b|speed ?test', 'ask', 'a free extension of a kind often made to show ads or collect what you do online']
    ],
    // Add-ons from these makers are not questioned by name (they still are if they take over search).
    trustedAddonMakers: '^(adobe|google|microsoft|grammarly|lastpass|1password|bitwarden|dashlane|keeper|norton|mcafee|avast|avg|bitdefender|malwarebytes|kaspersky|eset|ublock|adblock|duckduckgo|zoom|dropbox|evernote|pinterest|amazon|paypal|apple|icloud)\\b',
    // Add-ons that Chrome and Edge install themselves (Docs Offline, Web Store Payments, Media Router,
    // the old default apps), so they are not counted or questioned.
    // Search add-ons from the search engines themselves (DuckDuckGo for Chrome and Firefox, Ecosia).
    searchAddonIds: ['bkdgflcldnnnapblkhphbgpggdiikppg', 'jid1-ZAdIEUB7XOzOJw@jetpack', 'eedlgdlajadkbbjoobobefphmfkcchfk'],
    builtinExtensions: ['ghbmnnjooekpmoecnnnilnnbdlolhkhi', 'nmmhkkegccagdldgiimedpiccmgmieda', 'pkedcjkdefgpdelpbcmbmeomcjbeemfm',
      'aapocclcgogkmnckokdopfmhonfmgoek', 'aohghmighlieiainnegkcijnfilokake', 'apdfllckaahabafndbhieahigkjlhalf',
      'blpcfgokakmgnkcojhhkbfbldkacnbeo', 'felcaaldnbdncclmgdcncolpebgiejap', 'pjkljhegncpnkpknbcohdijeoejaedia',
      'jmjflgjpcpepeafmmgdpfkogkghcpiha'], // Edge: "Edge relevant text changes"
    // Well-known websites whose notifications people usually want (mail, chat, calendar, social).
    notifyKnown: '(^|\\.)(google\\.com|whatsapp\\.com|facebook\\.com|messenger\\.com|instagram\\.com|live\\.com|outlook\\.com|office\\.com|microsoft\\.com|cloud\\.microsoft|slack\\.com|discord\\.com|zoom\\.us|linkedin\\.com|x\\.com|twitter\\.com|youtube\\.com|icloud\\.com|yahoo\\.com|proton\\.me|telegram\\.org|signal\\.org|skype\\.com)$',

    // Unsupported or vulnerable software. minVersion: flag only versions below it. update: a free
    // update fixes it (otherwise it should be removed or replaced).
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
      { name: 'WinRAR (old version)', re: '^winrar', minVersion: '7.13', update: true, why: 'older versions have security holes that are actively exploited' },
      { name: '7-Zip (old version)', re: '^7-zip', minVersion: '25.01', update: true, why: 'older versions have known security holes' }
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
    // The system steps of the UPDATE step (run between BEFORE and AFTER), with a plain-language
    // explanation shown under each in the report's "Updates and clean-up" part.
    updateSteps: {
      winget: { label: 'winget repair', help: 'Windows\' app installer, which updates the programs; it was missing or not working.' },
      'restore-point': { label: 'Restore point', help: 'A snapshot Windows can go back to if a change causes trouble.' },
      office: { label: 'Microsoft Office updates', help: 'Fixes for Word, Excel, Outlook and the other Office apps.' },
      'windows-updates': { label: 'Windows updates', help: 'Security fixes and improvements from Microsoft.' },
      drivers: { label: 'Drivers and firmware', help: 'The small programs that run the computer\'s parts, and the built-in software (BIOS) that starts it, from its maker.' },
      win11: { label: 'Upgrade to Windows 11', help: 'The free move from Windows 10. Its regular security updates ended on October 14, 2025.' },
      'macos-updates': { label: 'macOS updates', help: 'Security fixes and improvements from Apple.' },
      'app-store': { label: 'App Store updates', help: 'New versions of the apps that came from the App Store.' }
    },
    // Plain-language explanation of each check, shown under its name in the report.
    checkHelp: {
      'os-support': 'The maker still sends fixes for security holes. Without them, the computer gets less safe every month.',
      'os-latest': 'Whether a newer version of the system can be installed on this computer.',
      'updates-pending': 'Updates that have downloaded but are not installed yet.',
      'updates-recent': 'When the last update went in. Regular updates keep the computer safe.',
      'updates-auto': 'Whether the computer installs updates by itself.',
      'mac-parts': 'Parts of macOS that other programs rely on. One that is the wrong version can stop programs from working.',
      reboot: 'Some updates only finish after a restart.',
      activation: 'Whether this copy of Windows is properly licensed.',
      antivirus: 'Watches for viruses and other harmful programs.',
      'defender-extras': 'Tamper protection stops harmful programs from turning Microsoft Defender off. Blocking unwanted apps stops adware and fake "PC cleaners" that come with downloads.',
      smartscreen: 'Warns before a downloaded program or file that is unknown or unsafe opens. It helps stop fake installers and scam "support" tools.',
      gatekeeper: 'Warns before opening apps from unknown makers.',
      sip: 'Stops harmful software from changing the core of macOS.',
      firewall: 'Blocks unwanted connections from the internet and the network.',
      encryption: 'Scrambles the files so nobody can read them if the computer is lost or stolen.',
      'secure-boot': 'Stops harmful software from loading while the computer starts.',
      tpm: 'A security chip that protects passwords and keys. Windows 11 needs it.',
      uac: 'Asks before programs make big changes to the computer.',
      smb1: 'An old, unsafe way of sharing files that viruses have used to spread.',
      'auto-login': 'Whether a password is needed to get into the computer.',
      password: 'Whether the sign-in password is hard to guess. It was checked by hand and is not written down anywhere.',
      guest: 'Lets anyone use the computer without a password.',
      'remote-services': 'Settings that let other computers connect to this one.',
      'remote-tools': 'Apps that let someone control the computer from far away. Scammers use them.',
      accounts: 'The people who can sign in to this computer.',
      admins: 'Accounts that can change anything on the computer. Unused ones are a risk.',
      findmy: 'Helps find the Mac if it is lost. On newer Macs it also stops a thief from erasing and reusing it.',
      browsers: 'The programs you use to go on the internet. They need the latest fixes most of all.',
      pups: 'Programs that slow the computer down, show ads or push paid upgrades.',
      'unusual-apps': 'Programs that are unusual on a home computer and worth asking about.',
      'old-software': 'Programs that no longer get security fixes.',
      'disk-health': 'Whether the drive that holds all the files is working properly.',
      'disk-space': 'Room left for files and updates. A full drive makes the computer slow.',
      'storage-type': 'Solid-state drives (SSDs) are much faster than old spinning hard drives.',
      memory: 'Memory (RAM) lets the computer do several things at once. Too little makes it slow.',
      battery: 'How much charge the battery holds compared with when it was new.',
      backup: 'A copy of the files kept somewhere else, in case the computer breaks or is lost.',
      'app-updates': 'Programs that have a newer version. Updates fix security holes and bugs.',
      'browser-addons': 'Extensions are small extras added to the web browser. Some change the search engine or show ads.',
      'browser-notifications': 'Websites allowed to pop up messages on the screen. Scam sites use this to show fake virus warnings.',
      'browser-search': 'The search engine the browser uses. Adware often changes it to one that shows more ads.',
      'web-redirect': 'Whether web traffic goes straight to the websites you visit, or is sent somewhere else first, as adware and scams sometimes do.',
      'wifi-security': 'The type of lock on the Wi-Fi. Without a good one, people nearby can use it or see what is sent.',
      'wifi-signal': 'How strong the Wi-Fi is where the computer was checked. A weak signal makes the internet slow.',
      dns: 'The service that turns website names into addresses. If someone changes it, they can send you to fake websites.',
      shares: 'Folders that other computers on the network can open.'
    },
    // Antivirus apps on Mac (for display only).
    macAntivirus: ['malwarebytes', 'intego', 'sophos', 'avast', 'avg', 'bitdefender', 'norton', 'mcafee', 'eset', 'kaspersky', 'trend micro', 'clamxav'],
    // The heading of a check that is not fine, saying what is wrong (the QAC apps' "what needs
    // attention", the check list and "what changed"): the check names say what is wanted ("System
    // still gets security fixes"), which beside a red cross reads as the opposite. Text, or { fail,
    // warn } where the two differ. Without one, the check's own name is used. "id/variant" is for one
    // kind of a check's problems that needs its own words (the engine's checks() sets the variant).
    qacProblems: {
      'os-support': { fail: 'System no longer gets security fixes', warn: 'System stops getting security fixes soon' },
      'os-support/esu': 'System only gets extended security fixes',
      'os-latest': 'A newer system is available',
      'updates-pending': 'Updates are waiting to install',
      'updates-recent': 'System not updated recently',
      'updates-auto': { fail: 'Automatic updates are off', warn: 'Automatic updates are not fully on' },
      'mac-parts': 'Part of macOS is damaged',
      reboot: 'A restart is needed to finish updates',
      activation: 'Windows is not activated',
      antivirus: { fail: 'No antivirus is on', warn: 'Malware protection is out of date' },
      'defender-extras': 'Some of Microsoft Defender\'s protection is off',
      smartscreen: 'Warnings about unsafe downloads are off',
      gatekeeper: 'App safety check (Gatekeeper) is off',
      sip: { fail: 'System Integrity Protection is off', warn: 'System Integrity Protection is not fully on' },
      firewall: 'Firewall is off',
      'firewall/partial': 'Firewall is off for some networks',
      encryption: 'Disk encryption is paused',
      'secure-boot': 'Secure Boot is off',
      tpm: 'Security chip (TPM) is off or missing',
      uac: { fail: 'User Account Control is off', warn: 'User Account Control never asks' },
      smb1: 'Old SMBv1 file sharing is on',
      'auto-login': 'Signs in without a password',
      guest: 'Guest account is on',
      'remote-services': 'Remote access is turned on',
      'remote-tools': 'Remote-control apps found',
      admins: 'Unused administrator accounts',
      browsers: { fail: 'Web browsers are out of date', warn: 'A web browser is out of date' },
      'browsers/frozen': { fail: 'Web browsers can no longer be updated', warn: 'A web browser can no longer be updated' },
      pups: 'Unwanted programs found',
      'unusual-apps': 'Unusual programs to ask about',
      'old-software': 'Outdated, unsafe software found',
      'app-updates': 'Programs can be updated',
      'browser-addons': 'Browser extensions to check',
      'browser-notifications': 'Unfamiliar websites can show notifications',
      'browser-search': 'Unusual search engine',
      'web-redirect': 'Internet traffic is redirected',
      'wifi-security': { fail: 'Wi-Fi is not protected', warn: 'Wi-Fi uses old protection' },
      'wifi-security/wep': 'Wi-Fi protection is easy to break',
      'wifi-signal': 'Weak Wi-Fi signal',
      dns: 'Unusual website address lookup (DNS)',
      shares: 'Folders shared on the network',
      'disk-health': { fail: 'Drive may be failing', warn: 'Drive is worn or reports a problem' },
      'disk-space': { fail: 'Almost out of disk space', warn: 'Low on disk space' },
      'storage-type': 'Slow spinning hard drive',
      memory: 'Not much memory (RAM)',
      battery: 'Battery is worn',
      backup: { fail: 'No backup found', warn: 'Backup is incomplete or out of date' }
    },
    // What to do about a check that is not fine, in plain words (the QAC apps' "what needs attention"):
    // text, or { windows, mac, macOld } where the steps differ (macOld: macOS 10.13 and older, which
    // get updates from the App Store, not Software Update), or { fail, warn } (also inside those).
    // "id/variant" as in qacProblems.
    qacActions: {
      'os-support': 'Move to a version that still gets security fixes, or plan to replace the computer. If you are not sure, ask someone who knows computers.',
      'os-support/last': 'No macOS that Apple supports on this Mac still gets security fixes, so plan to replace it, and keep your files backed up until then. If you are not sure, ask someone who knows Macs.',
      'os-support/esu': 'The extended security fixes end on the date shown. Before then, move to a newer system if this computer can run one, or plan to replace the computer. If you are not sure, ask someone who knows computers.',
      'os-latest': { windows: 'Install the newest Windows this computer can run (Start, then Settings, then Windows Update; Windows 10: Settings, then Update & Security, then Windows Update).', mac: 'Install the newest macOS this Mac can run (Apple menu, then System Settings, then General, then Software Update; older macOS: System Preferences, then Software Update).',
        macOld: 'Install the newer macOS named above. Apple\'s web page "How to download and install macOS" has the link (the App Store or a download). If you are not sure, ask someone who knows Macs.' },
      'os-latest/fixable': 'Windows 11 needs a change to the computer\'s startup (BIOS) settings first, so Windows Update does not offer it yet. Ask someone who knows computers to make the change.',
      'updates-pending': { windows: 'Install the waiting updates (Start, then Settings, then Windows Update; Windows 10: Settings, then Update & Security, then Windows Update), then restart if it asks.', mac: 'Install the waiting updates (Apple menu, then System Settings, then General, then Software Update; older macOS: System Preferences, then Software Update), then restart if it asks.',
        macOld: 'Install the waiting updates: open the App Store app, click Updates, then Update All. Restart if it asks.' },
      'updates-recent': { windows: 'Run the updater: no Windows updates have been installed for a long time.', mac: 'Run the updater: no macOS updates have been installed for a long time.' },
      'updates-auto': { windows: 'Turn automatic updates back on (Start, then Settings, then Windows Update; Windows 10: Settings, then Update & Security, then Windows Update) so the computer keeps itself safe. If Windows Update says some settings are managed, or will not start, ask someone who knows computers.', mac: 'Turn automatic updates back on (Apple menu, then System Settings, then General, then Software Update; older macOS: System Preferences, then Software Update) so the Mac keeps itself safe.',
        macOld: 'Turn automatic updates back on (Apple menu, then System Preferences, then App Store, then tick "Automatically check for updates" and the boxes under it) so the Mac keeps itself safe.' },
      'mac-parts': 'Install the newest macOS this Mac can run. If that does not fix it, ask someone who knows Macs to reinstall macOS from Recovery (this keeps your files).',
      reboot: { windows: 'Restart the computer so the updates can finish.', mac: 'Restart the Mac so the updates can finish.' },
      activation: 'Activate Windows: Start, then Settings, then System (Windows 11) or Update & Security (Windows 10), then Activation.',
      antivirus: { windows: { fail: 'Turn on virus protection. Windows Security (Microsoft Defender) is free and built in: open Start and type Windows Security.',
        warn: 'Let your virus protection update: open it and look for Update. If it has run out, renew it or uninstall it; Windows Security (Microsoft Defender) then takes over for free.' }, mac: 'Apple\'s built-in protection (XProtect) updates by itself. Keep automatic updates on and keep macOS up to date. A free scanner such as Malwarebytes is an optional extra.' },
      'antivirus/defender': { windows: 'Let Microsoft Defender update: open Start, type Windows Security, then Virus & threat protection, then Protection updates, then Check for updates.' },
      'defender-extras': 'Turn on what is off: open Start and type Windows Security. Tamper protection is under Virus & threat protection, then Manage settings. Blocking unwanted apps is under App & browser control, then Reputation-based protection settings, then Potentially unwanted app blocking.',
      smartscreen: 'Turn the warnings back on: open Start and type Windows Security, then App & browser control, then Reputation-based protection settings, then turn on Check apps and files.',
      firewall: { windows: 'Turn the firewall on: open Start, type Windows Security, then Firewall and network protection.', mac: 'Turn the firewall on: Apple menu, then System Settings (or System Preferences), then Network (or Security & Privacy), then Firewall.' },
      encryption: { windows: 'Turn on drive encryption so your files stay private if the computer is lost or stolen: Start, then Settings, then Privacy & security (Windows 11) or Update & Security (Windows 10), then Device encryption, or BitLocker in Control Panel. Keep the recovery key somewhere safe.', mac: 'Turn on FileVault (Apple menu, then System Settings or System Preferences, then Privacy & Security or Security & Privacy, then FileVault) so your files stay private if the Mac is lost or stolen. Keep the recovery key somewhere safe.' },
      'encryption/home': { windows: 'If this PC has Device Encryption, turn it on so your files stay private if the computer is lost or stolen: Start, then Settings, then Privacy & security (Windows 11) or Update & Security (Windows 10), then Device encryption. If there is no such page, this PC cannot encrypt its drive, and that is fine. Keep the recovery key somewhere safe.' },
      'secure-boot': 'Turn on Secure Boot in the computer\'s startup (BIOS) settings. If you are not sure how, ask someone who knows computers.',
      'secure-boot/legacy': 'This computer starts in an older way (legacy BIOS). Do not change its startup settings yourself: the drive has to be converted first, or Windows will not start. Ask someone who knows computers.',
      tpm: 'Turn on the security chip (TPM) in the computer\'s startup (BIOS) settings, or ask someone who knows computers.',
      uac: 'Turn User Account Control back on (Start, type Change User Account Control settings) so Windows asks before big changes.',
      smb1: 'Turn off the old SMBv1 file sharing (Start, type Turn Windows features on or off, then untick SMB 1.0).',
      'auto-login': { windows: {
        warn: 'Make the computer ask for a password: press Start, type netplwiz and press Enter, tick "Users must enter a user name and password to use this computer", then OK. If that box is missing, first turn off "only allow Windows Hello sign-in" (Start, then Settings, then Accounts, then Sign-in options).',
        fail: 'Make the computer ask for a password: press Start, type netplwiz and press Enter, tick "Users must enter a user name and password to use this computer", then OK. The password is also saved where other programs can read it: ask someone who knows computers to remove it.' }, mac: 'Make the Mac ask for a password when it starts (Apple menu, then System Settings or System Preferences, then Users & Groups, then turn off automatic login).' },
      guest: { windows: 'Turn off the guest account: press Start, type Computer Management and open it, then Local Users and Groups, then Users. Double-click Guest, tick "Account is disabled", then OK. If Local Users and Groups is not there, ask someone who knows computers.', mac: 'Turn off the guest user (Apple menu, then System Settings or System Preferences, then Users & Groups).' },
      'remote-services': { windows: 'Turn off remote access unless you use it (Start, then Settings, then System, then Remote Desktop).', mac: 'Turn off remote access unless you use it (Apple menu, then System Settings, then General, then Sharing; older macOS: System Preferences, then Sharing).' },
      'remote-tools': { windows: 'If you do not use these remote-control programs, uninstall them (Start, then Settings, then Apps). Scammers use them to take over computers.', mac: 'If you do not use these remote-control apps, drag them to the Trash from the Applications folder. Scammers use them to take over computers.' },
      accounts: '',
      admins: { windows: 'Remove or downgrade administrator accounts that nobody uses (Start, then Settings, then Accounts, then Other users; Family & other users on Windows 10).', mac: 'Remove or downgrade administrator accounts that nobody uses (Apple menu, then System Settings or System Preferences, then Users & Groups).' },
      browsers: { windows: 'Update your web browser (open it, then its menu, then Help or About).', mac: 'Update your web browser (open it, then its menu, then About). Safari updates with macOS.' },
      'browsers/frozen': { windows: 'A browser marked "no longer updated" gets no more fixes on this version of Windows. Move to a newer Windows if this computer can run one. Until then, use a browser that is still updated here, if there is one, and do not use the old one for banking or shopping. Update any other browser from its menu, then Help or About.',
        mac: 'A browser marked "no longer updated" gets no more fixes on this version of macOS. Move to a newer macOS if this Mac can run one. Until then, use a browser that is still updated here, if there is one, and do not use the old one for banking or shopping. Update any other browser from its menu, then About.' },
      pups: { windows: 'Uninstall these unwanted programs (Start, then Settings, then Apps).', mac: 'Remove these unwanted apps: drag them to the Trash from the Applications folder.' },
      'unusual-apps': { windows: 'If nobody knows what these programs are or uses them, uninstall them (Start, then Settings, then Apps).', mac: 'If nobody knows what these apps are or uses them, drag them to the Trash from the Applications folder.' },
      'old-software': { windows: 'Update these programs, or uninstall them if they are not needed: they no longer get security fixes.', mac: 'Update these apps, or drag them to the Trash if they are not needed: they no longer get security fixes.' },
      'app-updates': { windows: 'Update these programs. The updater can do it for you.', mac: 'Update these apps (the App Store, or inside each app under its menu, then Check for Updates).' },
      'browser-addons': 'Remove browser extensions that you do not use or do not recognise.',
      'browser-notifications': 'Remove the websites you do not recognise from the allowed notifications list in your browser\'s settings.',
      'browser-search': 'Set the browser\'s search engine back to a well-known one such as Google or Bing.',
      'web-redirect': 'Remove the programs or browser extensions that send your internet traffic somewhere else, then check again.',
      'wifi-security': 'Set a good password (WPA2 or WPA3) on your Wi-Fi in the router\'s settings. If this is not your own Wi-Fi, do not use it for banking or shopping.',
      'wifi-signal': 'Move the router somewhere central and high, or use the computer closer to it.',
      dns: 'Set the internet address lookup (DNS) back to automatic unless someone set it on purpose.',
      shares: { windows: 'Stop sharing folders on the network that you do not need to share (File Explorer, right-click the folder, then Properties, then Sharing).', mac: 'Stop sharing folders on the network that you do not need to share (Apple menu, then System Settings, then General, then Sharing, then File Sharing; older macOS: System Preferences, then Sharing).' },
      'disk-health': 'Back up your files now and have the drive checked or replaced soon.',
      'disk-space': { windows: 'Free up space: delete files you do not need, empty the Recycle Bin, or move photos to an external drive.', mac: 'Free up space: delete files you do not need, empty the Trash, or move photos to an external drive.' },
      'storage-type': 'A solid-state drive (SSD) would make this computer much faster.',
      memory: 'More memory (RAM) would make the computer faster, if it can take more.',
      battery: 'Replace the battery soon, or keep the computer plugged in.',
      backup: { windows: 'Set up a backup (File History, or an online service such as OneDrive) and check it runs.', mac: 'Set up Time Machine with an external drive (Apple menu, then System Settings, then General, then Time Machine; older macOS: System Preferences, then Time Machine), or a full online backup service, and check it runs.' },
      gatekeeper: 'Turn the Mac\'s app safety check (Gatekeeper) back on (Apple menu, then System Settings or System Preferences, then Privacy & Security or Security & Privacy).',
      sip: 'Turn System Integrity Protection back on (from Recovery mode). Ask someone who knows Macs if unsure.',
      findmy: 'Turn on Find My Mac (Apple menu, then System Settings or System Preferences, then Apple Account or iCloud) so you can find or lock it if it is lost.'
    }
  };
}));
