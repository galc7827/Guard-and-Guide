/*
 * QAC report engine.
 *
 * Turns the check scans saved by the collectors into check results, a score and the report
 * model the QAC apps show (reportModel). Pure functions, no DOM: runs in JavaScriptCore inside
 * the Mac app (QacReportEngine) and in Node (require('./engine.js')).
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory(require('./kb.js'));
  else root.QacReportEngine = factory(root.QacRules);
}(typeof self !== 'undefined' ? self : this, function (KB) {
  'use strict';

  // ------------------------------------------------------------------ utils

  const arr = (x) => (Array.isArray(x) ? x : x == null ? [] : [x]);
  const obj = (x) => (x && typeof x === 'object' && !Array.isArray(x) ? x : {});
  const lc = (s) => String(s == null ? '' : s).toLowerCase();
  const num = (x) => {
    if (x === null || x === undefined || x === '' || typeof x === 'boolean') return null;
    const n = typeof x === 'number' ? x : parseFloat(x);
    return Number.isFinite(n) ? n : null;
  };
  const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  const MON = MONTHS.map((m) => m.slice(0, 3));
  const DAY = 86400000;

  // Dates are shown as they were on the computer's own clock. Scans save times in UTC, so a
  // check at 9 PM must not be dated the next day. A date alone ("2026-08-12") is that day
  // wherever it is read.
  function toDate(s) {
    if (!s) return null;
    let d = s;
    if (!(s instanceof Date)) {
      const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(s));
      d = m ? new Date(+m[1], +m[2] - 1, +m[3]) : new Date(s);
    }
    return isNaN(d.getTime()) ? null : d;
  }
  function endOf(spec) {
    if (!spec) return null;
    if (/^\d{4}-\d{2}$/.test(spec)) {
      const [y, m] = spec.split('-').map(Number);
      return new Date(Date.UTC(y, m, 0, 23, 59, 59));
    }
    return new Date(spec + 'T23:59:59Z');
  }
  function fmtEnd(spec, short) {
    const d = endOf(spec);
    if (!d) return '';
    const names = short ? MON : MONTHS;
    if (/^\d{4}-\d{2}$/.test(spec)) return names[d.getUTCMonth()] + ' ' + d.getUTCFullYear();
    return names[d.getUTCMonth()] + ' ' + d.getUTCDate() + ', ' + d.getUTCFullYear();
  }
  function fmtDay(d) {
    d = toDate(d);
    return d ? MON[d.getMonth()] + ' ' + d.getDate() + ', ' + d.getFullYear() : '';
  }
  // Counted in days on the calendar, not in 24 hours: a restart last night was "yesterday".
  function ago(d, ref) {
    d = toDate(d);
    ref = toDate(ref) || new Date();
    if (!d) return '';
    const day = (x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
    const n = Math.round((day(ref) - day(d)) / DAY);
    if (n < 1) return 'today';
    if (n < 2) return 'yesterday';
    if (n < 45) return n + ' days ago';
    if (n < 548) return Math.round(n / 30.4) + ' months ago';
    return Math.round(n / 365) + ' years ago';
  }
  function cmpVer(a, b) {
    const pa = String(a == null ? '' : a).split(/[^0-9]+/).filter(Boolean).map(Number);
    const pb = String(b == null ? '' : b).split(/[^0-9]+/).filter(Boolean).map(Number);
    const n = Math.max(pa.length, pb.length);
    for (let i = 0; i < n; i++) {
      const x = pa[i] || 0;
      const y = pb[i] || 0;
      if (x !== y) return x < y ? -1 : 1;
    }
    return 0;
  }
  function uniq(items) {
    const seen = new Set();
    return items.filter((x) => {
      const k = lc(x);
      if (!x || seen.has(k)) return false;
      seen.add(k);
      return true;
    });
  }
  function joinList(items, max) {
    items = uniq(items);
    max = max || 5;
    if (items.length > max) return items.slice(0, max).join(', ') + ' and ' + (items.length - max) + ' more';
    if (items.length <= 2) return items.join(' and ');
    return items.slice(0, -1).join(', ') + ' and ' + items[items.length - 1];
  }
  function plural(n, one, many) {
    return n + ' ' + (n === 1 ? one : many || one + 's');
  }
  function gb(x) {
    const n = num(x);
    if (n == null) return '?';
    return n >= 100 ? String(Math.round(n)) : String(Math.round(n * 10) / 10);
  }
  function anyMatch(list, re) {
    const rx = re instanceof RegExp ? re : new RegExp(re, 'i');
    return list.find((x) => rx.test(x));
  }

  // -------------------------------------------------------------- snapshot

  function prepare(raw) {
    if (!raw || typeof raw !== 'object') return null;
    const s = JSON.parse(JSON.stringify(raw));
    s.platform = s.platform === 'macos' ? 'macos' : 'windows';
    s.device = obj(s.device);
    s.os = obj(s.os);
    s.storage = obj(s.storage);
    s.storage.system = obj(s.storage.system);
    s.storage.disks = arr(s.storage.disks);
    s.storage.volumes = arr(s.storage.volumes);
    s.battery = obj(s.battery);
    s.updates = obj(s.updates);
    s.updates.pending = arr(s.updates.pending);
    s.updates.recent = arr(s.updates.recent);
    s.updates.recentInstalls = arr(s.updates.recentInstalls);
    s.updates.autoUpdate = obj(s.updates.autoUpdate);
    s.security = obj(s.security);
    ['encryption', 'firewall', 'autoLogin', 'remoteAccess', 'uac', 'tpm', 'defender'].forEach((k) => { s.security[k] = obj(s.security[k]); });
    s.security.antivirus = arr(s.security.antivirus);
    s.security.firewall.profiles = obj(s.security.firewall.profiles);
    s.security.firewall.products = arr(s.security.firewall.products);
    s.accounts = arr(s.accounts).filter((a) => a && typeof a === 'object' && a.name);
    s.software = obj(s.software);
    ['apps', 'browsers', 'startup', 'launchItems', 'plugins', 'extensions', 'browserProfiles'].forEach((k) => { s.software[k] = arr(s.software[k]); });
    s.software.apps = s.software.apps.filter((a) => a && a.name);
    s.software.extensions = s.software.extensions.filter((e) => e && typeof e === 'object' && e.name);
    s.software.browserProfiles = s.software.browserProfiles.filter((p) => p && typeof p === 'object');
    s.software.appUpdates = s.software.appUpdates && typeof s.software.appUpdates === 'object' ? s.software.appUpdates : null;
    s.backup = obj(s.backup);
    s.backup.timeMachine = obj(s.backup.timeMachine);
    s.network = s.network && typeof s.network === 'object' ? s.network : null;
    s.win11 = obj(s.win11);
    s.win11.indicators = arr(s.win11.indicators);
    s.errors = arr(s.errors);
    s.ignored = []; // set by reportModel from the update log only, never from a scan file
    s.isMac = s.platform === 'macos';

    const st = s.storage.system;
    if (num(st.sizeGB) == null && num(st.sizeKB) != null) st.sizeGB = num(st.sizeKB) / 1048576;
    if (num(st.freeGB) == null && num(st.freeKB) != null) st.freeGB = num(st.freeKB) / 1048576;
    if (num(st.diskSizeGB) == null && num(st.diskBytes) != null) st.diskSizeGB = num(st.diskBytes) / 1e9;

    s.updates.pending = s.updates.pending.map((p) => (typeof p === 'string' ? { title: p } : Object.assign({}, p, { title: p.title || p.label || '' })));
    if (s.isMac) {
      // Older kits kept Apple's whole line: "NAME, Version: 1.2, Size: 123KiB, Recommended: YES".
      s.updates.pending = s.updates.pending.map((p) => {
        const m = /^(?:Title: )?(.+?), Version: ([^,]+)/.exec(p.title);
        return m ? Object.assign({}, p, { title: m[1], version: p.version || m[2].trim() }) : p;
      });
      // A newer major macOS offered in Software Update is the upgrade, which has its own
      // recommendation: it is not counted again as a waiting update.
      const cur = macKey(s.os.version);
      s.updates.pending = s.updates.pending.filter((p) => {
        const v = p.version || (/(\d+(?:\.\d+)+)\s*$/.exec(p.title) || [])[1] || '';
        const k = /^macOS\b/i.test(p.title) && v ? macKey(v) : null;
        return !(k && cur && cmpVer(k, cur) > 0);
      });
    }

    if (s.isMac) {
      const installs = s.updates.recentInstalls.filter((x) => x && x.title);
      const system = installs.filter((x) => lc(x.contentType) !== 'config-data' &&
        (/softwareupdate|software update|installer|storedownload/i.test(x.process || '') || /security update|macos|os x|supplemental|safari/i.test(x.title)));
      let last = null;
      system.forEach((x) => {
        const d = toDate(x.date);
        if (d && /security update|macos|os x|supplemental|combo/i.test(x.title) && (!last || d > last)) last = d;
      });
      if (!s.updates.lastInstalled && last) s.updates.lastInstalled = last.toISOString();
      let xp = toDate(s.security.xprotectFileDate);
      installs.forEach((x) => {
        const d = toDate(x.date);
        if (d && /xprotect/i.test(x.title) && (!xp || d > xp)) xp = d;
      });
      if (xp) s.security.xprotectUpdated = xp.toISOString();
      if (!s.updates.recent.length) {
        s.updates.recent = installs.filter((x) => lc(x.contentType) !== 'config-data')
          .map((x) => ({ title: x.title + (x.version ? ' ' + x.version : ''), date: x.date }));
      }
    }
    return s;
  }

  function allNames(s) {
    return s.software.apps.map((a) => a.name)
      .concat(s.software.launchItems.map((x) => x.name || x))
      .concat(s.software.startup.map((x) => x.name || ''))
      .filter(Boolean);
  }
  function findDefs(s, defs) {
    const names = allNames(s);
    return defs.filter((d) => anyMatch(names, d[1])).map((d) => d[0]);
  }
  // Remote-control apps found, by their KB names, without those the person chose to leave as they
  // are (as appReview: the first installed program the pattern finds, else the KB name).
  // { name, leftover }: leftover when no installed program has it, only items that start with the
  // computer (Windows startup items, Mac launch items).
  function remoteTools(s) {
    const names = allNames(s);
    const out = [];
    KB.remoteTools.forEach((d) => {
      if (!anyMatch(names, d[1])) return;
      const rx = new RegExp(d[1], 'i');
      const app = s.software.apps.find((a) => rx.test(a.name));
      if (!isIgnored(s, { name: app ? app.name : d[0] })) out.push({ name: d[0], leftover: !app });
    });
    return out;
  }

  function oldSoftware(s) {
    const found = [];
    KB.oldSoftware.forEach((def) => {
      if (def.platform && def.platform !== s.platform) return;
      const rx = new RegExp(def.re, 'i');
      const app = s.software.apps.find((a) => rx.test(a.name) &&
        (!def.minVersion || (a.version && cmpVer(a.version, def.minVersion) < 0)));
      if (app) found.push({ name: def.name, app: app.name, version: app.version || '', why: def.why });
    });
    const plug = s.software.plugins.map(String);
    if (anyMatch(plug, /flash player/i) && !found.some((f) => /flash/i.test(f.name))) found.push({ name: 'Adobe Flash Player', app: 'Flash Player browser plug-in', why: 'discontinued in 2020 and no longer safe' });
    if (anyMatch(plug, /silverlight/i) && !found.some((f) => /silverlight/i.test(f.name))) found.push({ name: 'Microsoft Silverlight', app: 'Silverlight browser plug-in', why: 'support ended in October 2021' });
    if (anyMatch(plug, /javaappletplugin/i)) found.push({ name: 'Java browser plug-in', app: 'JavaAppletPlugin', why: 'browser Java plug-ins are a common attack route and no browser supports them' });
    return found.filter((o) => !isIgnored(s, { name: o.app }) && !isIgnored(s, { name: o.name }));
  }
  // Programs the person chose to leave as they are ("Ignore" in the Updates page).
  // The person's "Ignore" choices: the same program, but not another major version under the same
  // base name ("Python 3.12" left as it is says nothing about "Python 2").
  function verMajor(name) {
    const t = String(name || '').replace(/\s*\(.*?\)\s*/g, ' ');
    const m = /\b(?:version\s+)?v?(\d+)(?:\.\d+)+\b/i.exec(t) || /\s(\d+)\s*$/.exec(t);
    return m ? m[1] : null;
  }
  function isIgnored(s, x) {
    return arr(s.ignored).some((i) => {
      if (!sameProgram(x, i)) return false;
      if (x.id && i.id && lc(x.id) === lc(i.id)) return true;
      const a = verMajor(x.name);
      const b = verMajor(i.name);
      return a == null || b == null || a === b;
    });
  }

  function backupApps(s) {
    const names = s.software.apps.map((a) => a.name);
    return KB.backupApps.map((re) => anyMatch(names, re)).filter(Boolean);
  }

  // ---------------------------------------------------------- program review

  // A program's icon as the collector recorded it: only a PNG data URI is accepted, so a
  // tampered file can't put anything else into the app.
  const ICON_RX = /^data:image\/png;base64,[A-Za-z0-9+/]+={0,2}$/;
  function safeIcon(v) { return typeof v === 'string' && v.length < 40000 && ICON_RX.test(v) ? v : null; }
  // Apple's own apps, and Guard & Guide itself (its signature is not a known developer's, so
  // it would otherwise be listed as an unusual program).
  function isSystemApp(a) {
    return /^com\.apple\./.test(a.bundleId || '') || a.signer === 'Apple' || (a.bundleId === 'com.qac.macupdater' && (a.name === 'Guard & Guide' || a.name === 'QAC Mac Guardian' || a.name === 'QAC Mac Updater'));
  }

  // Every program worth a second look: known unwanted programs, remote-control apps, outdated
  // ones, programs matching KB.appFlags, and programs whose maker is unknown (no publisher on
  // Windows; not signed by a known developer on a Mac). Each item:
  // { name, version, icon, kind: pup|remote|old|flag|unknown, verdict: remove|ask|update, why }.
  // "Uninstall Torch" or "Torch Uninstaller" beside Torch: part of that app, not an app of its own.
  function uninstallerOf(a, apps) {
    const m = /^(?:uninstall(?:er)?\s+(.+?)|(.+?)\s+uninstall(?:er)?)$/i.exec(String(a.name || '').trim());
    if (!m) return null;
    const base = lc(m[1] || m[2]);
    return apps.find((b) => b !== a && lc(b.name) === base) || null;
  }
  function appReview(s) {
    const items = [];
    const taken = new Set();
    const apps = s.software.apps;
    // leftover: no installed program was found, only items that start with the computer or a browser plug-in.
    const push = (a, name, kind, verdict, why) => {
      const key = lc(a ? a.name : name);
      if (taken.has(key)) return;
      taken.add(key);
      items.push({ name: a ? a.name : name, version: a && a.version ? String(a.version) : '', icon: safeIcon(a && a.icon), kind, verdict, why, leftover: !a });
    };
    const appFor = (re) => { const rx = new RegExp(re, 'i'); return apps.find((a) => rx.test(a.name)); };
    const names = allNames(s);
    // Other programs that a pattern found here also names ("TeamViewer Host" beside "TeamViewer") are part of it.
    const found = [];
    KB.pups.forEach((d) => { if (anyMatch(names, d[1])) { found.push(new RegExp(d[1], 'i')); push(appFor(d[1]), d[0], 'pup', 'remove', 'slows the computer down, shows ads or pushes paid upgrades'); } });
    KB.remoteTools.forEach((d) => { if (anyMatch(names, d[1])) { found.push(new RegExp(d[1], 'i')); push(appFor(d[1]), d[0], 'remote', 'ask', 'lets someone control the computer from far away. Scammers use these'); } });
    oldSoftware(s).forEach((o) => {
      const def = KB.oldSoftware.find((d) => d.name === o.name);
      // The copy that was found (Office 2011's "Microsoft Excel" 14.7, not a current Excel 16 of the same name).
      push(apps.find((a) => a.name === o.app && String(a.version || '') === String(o.version || '')) || null, o.name, 'old', def && def.update ? 'update' : 'remove', o.why);
    });
    const flags = KB.appFlags.map((d) => ({ rx: new RegExp(d[1], 'i'), verdict: d[2], why: d[3] }));
    // The virus protection Windows Security Center names (Malwarebytes, Norton, ...) is known: not
    // a program to ask about.
    const avNames = s.isMac ? [] : s.security.antivirus.map((v) => lc(v && v.name).trim()).filter((n) => n.length >= 3 && n.indexOf('defender') < 0);
    const isAv = (a) => avNames.some((v) => lc(a.name).indexOf(v) === 0 || sameProgram(a, { name: v }));
    apps.forEach((a) => {
      if (isSystemApp(a) || (s.isMac && uninstallerOf(a, apps)) || isAv(a) || found.some((rx) => rx.test(a.name))) return;
      const f = flags.find((x) => x.rx.test(a.name));
      if (f) push(a, a.name, 'flag', f.verdict, f.why);
      else if (s.isMac && a.signer === 'unsigned') push(a, a.name, 'unknown', 'ask', 'not signed by a known developer, so the Mac cannot check who made it');
      else if (s.isMac && a.signer === 'Developer build') push(a, a.name, 'unknown', 'ask', 'a test version, not a normal release');
      else if (!s.isMac && !String(a.publisher || '').trim() && !/^microsoft\b/i.test(a.name)) push(a, a.name, 'unknown', 'ask', 'no maker is listed, so it is not clear where it came from');
    });
    return items.filter((x) => !isIgnored(s, x));
  }
  const isUnwanted = (x) => x.kind === 'pup' || (x.kind === 'flag' && x.verdict === 'remove');
  // A name that a KB unwanted program or a KB.appFlags program to remove has.
  function unwantedName(n) {
    return KB.pups.some((d) => new RegExp(d[1], 'i').test(String(n || ''))) || KB.appFlags.some((d) => d[2] === 'remove' && new RegExp(d[1], 'i').test(String(n || '')));
  }
  // Whether the update list has an old program (its KB pattern below its minimum version, or the same program).
  function oldListed(o, list) {
    const d = KB.oldSoftware.find((x) => x.name === o.name);
    const rx = d ? new RegExp(d.re, 'i') : null;
    return list.some((x) => (rx && rx.test(x.name) && !(d.minVersion && x.version && cmpVer(x.version, d.minVersion) >= 0)) || sameProgram(x, { name: o.app }));
  }
  const isUnusual = (x) => x.kind === 'unknown' || (x.kind === 'flag' && x.verdict === 'ask');

  // ------------------------------------------------------- browser review

  const BROWSER_SHORT = { 'google chrome': 'Chrome', 'microsoft edge': 'Edge', brave: 'Brave', 'brave browser': 'Brave', 'mozilla firefox': 'Firefox', firefox: 'Firefox' };
  const browserShort = (b) => BROWSER_SHORT[lc(b)] || String(b || 'the browser');
  // Search engines that are fine to use; anything else set as the search engine is questioned.
  // Exact domains only: google.co.uk is fine, google.searchxyz.com is not.
  const GOOD_ENGINE_RX = /(^|\.)((google|yahoo|yandex)\.(com|[a-z]{2}|com?\.[a-z]{2})|bing\.com|duckduckgo\.com|ecosia\.org|startpage\.com|search\.brave\.com|qwant\.com|kagi\.com|baidu\.com|naver\.com|seznam\.cz)$/i;
  const GOOD_ENGINE = { test: (h) => { h = String(h); return h.length <= 253 && /^[a-z0-9.-]+$/i.test(h) && GOOD_ENGINE_RX.test(h); } };
  const ENGINE_NAME = /\b(google|bing|duckduckgo|ecosia|startpage|brave|qwant|kagi)\b/i;
  // When more than one account's browsers were checked, each finding names the account.
  function browserUsers(s) { return uniq(s.software.extensions.concat(s.software.browserProfiles).map((x) => x.user).filter(Boolean)); }
  function whereLabel(s, x) { return browserShort(x.browser) + (browserUsers(s).length > 1 && x.user ? ', ' + x.user : ''); }
  // The same in a sentence: "Robin's Chrome", or just "Chrome".
  function whereText(s, x) { return (browserUsers(s).length > 1 && x.user ? x.user + '\'s ' : '') + browserShort(x.browser); }
  // Programs with newer versions, when the check could ask: from winget (Windows), or on a Mac
  // from Homebrew (tool homebrew) and Homebrew's public list of apps and their newest versions
  // (tool index when Homebrew did not answer). { tool, mac, checked, reason, list: [{ name, id,
  // version, available, kind }] } with kind formula or cask (Homebrew installed it), app (found
  // in the public list; it updates itself, from the App Store or from its maker), or null.
  const APP_UPD_TOOLS = { homebrew: 'Homebrew', index: 'Homebrew\'s public app list', winget: 'winget' };
  function appUpdateReview(s) {
    const u = s.software.appUpdates;
    if (!u) return null;
    const mac = !!s.isMac || u.tool === 'homebrew' || u.tool === 'index';
    const list = arr(u.list).filter((x) => x && typeof x === 'object' && x.name).map((x) => ({
      name: String(x.name).replace(/\u2026$/, '...'), id: String(x.id || x.name), version: String(x.version || ''), available: String(x.available || ''),
      kind: ['formula', 'cask', 'app'].indexOf(x.kind) >= 0 ? x.kind : (mac && u.tool === 'homebrew' ? 'cask' : null)
    })).filter((x) => !isIgnored(s, x));
    const tool = APP_UPD_TOOLS[u.tool] || (mac ? APP_UPD_TOOLS.homebrew : APP_UPD_TOOLS.winget);
    // What was left out of a check that did answer (a Mac where only one of its two sources
    // answered), cleaned and cut short.
    const detail = updText(u.detail, 200);
    return { tool, mac, checked: u.checked === true, reason: u.reason ? String(u.reason) : null, detail, list };
  }
  // Each program is named under one report item only. Unwanted, unusual and outdated programs,
  // remote-control apps and web browsers have items of their own that say what to do with them, so
  // "Program updates" leaves them out, though winget or Homebrew lists a newer version of them.
  // An update entry stands for an installed program with the same name (winget shows the installed
  // name, sometimes cut short with "..."), or the same program at the same installed version (so
  // Python 3's update is not taken for Python 2's), or one the program's KB pattern finds.
  const verParts = (v) => (String(v || '').match(/[0-9]+/g) || []).map(Number);
  function sameVerStart(pa, pb) {
    if (!pa.length || !pb.length) return false;
    for (let i = 0; i < Math.min(pa.length, pb.length); i++) if (pa[i] !== pb[i]) return false;
    return true;
  }
  // The owner's name keys are worked out once; an entry's once for all owners.
  function owner(name, version, rx, min) { return { name, has: !!name, key: name ? appKey({ name }) : '', lname: lc(name), ver: verParts(version), rx, min, browser: null }; }
  function updateOwners(s, review, old) {
    // Outdated programs are owned below, with their minimum version (a current copy is not theirs).
    const owners = review.filter((r) => r.kind !== 'old').map((r) => {
      const defs = r.kind === 'pup' ? KB.pups : r.kind === 'remote' ? KB.remoteTools : [];
      const d = defs.find((x) => x[0] === r.name || new RegExp(x[1], 'i').test(r.name));
      return owner(r.name, r.version, d ? new RegExp(d[1], 'i') : null, null);
    });
    old.forEach((o) => {
      const d = KB.oldSoftware.find((x) => x.name === o.name);
      owners.push(owner(o.app, o.version || '', d ? new RegExp(d.re, 'i') : null, d && d.minVersion ? d.minVersion : null));
    });
    s.software.browsers.forEach((b) => { const name = browserName(b.name); owners.push({ browser: { name, short: shortBrowser(name) } }); });
    return (x) => {
      const xk = appKey(x);
      const xv = verParts(x.version);
      const cut = /\.\.\.$/.test(x.name) ? lc(x.name.slice(0, -3)).trim() : '';
      const newer = (o) => !!(o.min && x.version && cmpVer(x.version, o.min) >= 0);
      const stands = (o) => o.has && !newer(o) && (xk === o.key || (cut.length >= 3 && o.lname.indexOf(cut) === 0) || (sameVerStart(xv, o.ver) && sameProgram(x, { name: o.name })));
      return owners.some((o) => (o.browser ? isBrowserEntry(o.browser, x)
        : stands(o) || (!!o.rx && o.rx.test(x.name) && !newer(o))));
    };
  }
  // A row's text with the check's detail after it, as a sentence.
  const withDetail = (text, detail) => (detail ? text + '. ' + detail.charAt(0).toUpperCase() + detail.slice(1) + (/[.!?]$/.test(detail) ? '' : '.') : text);
  const extKey = (x) => lc([x.browser, x.user, x.profile, x.id || x.name].join('|'));
  const realAddons = (s) => s.software.extensions.filter((e) => KB.builtinExtensions.indexOf(e.id) < 0);

  // Add-ons that change the search engine or home page, or match a junk pattern. Each item:
  // { name, version, icon, kind: 'addon', verdict: remove|ask, why, where, off, key }.
  function addonReview(s) {
    const trusted = new RegExp(KB.trustedAddonMakers, 'i');
    const flags = KB.appFlags.concat(KB.addonFlags).map((d) => ({ label: d[0], rx: new RegExp(d[1], 'i'), why: d[3] }));
    const hard = (f) => f.label === 'Toolbar or search changer' || f.label === 'Crypto miner';
    const items = [];
    const seen = new Set();
    realAddons(s).forEach((e) => {
      const name = String(e.name);
      const ov = arr(e.overrides);
      const f = flags.find((x) => x.rx.test(name));
      let verdict = null;
      let why = '';
      const searchOk = KB.searchAddonIds.indexOf(String(e.id)) >= 0;
      if (ov.indexOf('search') >= 0 && !searchOk && !ENGINE_NAME.test(name)) { verdict = 'remove'; why = 'changes the web browser\'s search engine, usually to one that shows more ads'; }
      else if (ov.indexOf('search') >= 0 && !searchOk) { verdict = 'ask'; why = 'changes the web browser\'s search engine; make sure it is the real one from that search company'; }
      else if (f && hard(f) && !trusted.test(name)) { verdict = 'remove'; why = f.why; }
      else if (ov.indexOf('homepage') >= 0 || ov.indexOf('startup') >= 0) { verdict = 'ask'; why = 'changes the page the web browser opens with'; }
      else if (ov.indexOf('newtab') >= 0) { verdict = 'ask'; why = 'replaces the page that opens with each new tab'; }
      else if (f && !trusted.test(name)) { verdict = 'ask'; why = f.why; }
      if (!verdict) return;
      const where = whereLabel(s, e);
      const k = lc(name + '|' + where);
      if (seen.has(k)) return;
      seen.add(k);
      items.push({ name, version: e.version ? String(e.version) : '', icon: safeIcon(e.icon), kind: 'addon', verdict, why, where, off: e.enabled === false, key: extKey(e) });
    });
    return items;
  }
  // Websites allowed to show notifications: { host, where, browser, known }.
  function notifyReview(s) {
    const known = new RegExp(KB.notifyKnown, 'i');
    const out = [];
    s.software.browserProfiles.forEach((p) => arr(p.notifications).forEach((h) => {
      if (typeof h === 'string' && h) out.push({ host: h, where: whereLabel(s, p), browser: browserShort(p.browser), known: known.test(h) });
    }));
    return out;
  }
  // The search engine of each browser profile: { where, browser, name, ok, key }.
  function searchReview(s) {
    return s.software.browserProfiles.map((p) => {
      const host = lc(p.searchHost || '');
      const name = p.search ? String(p.search) : '';
      const ok = host ? GOOD_ENGINE.test(host) : !name || ENGINE_NAME.test(name);
      return { where: whereText(s, p), browser: browserShort(p.browser), name, ok, key: lc([p.browser, p.user, p.profile].join('|')) };
    });
  }
  // ------------------------------------------------------- network review

  // Well-known DNS services; DNS set by hand to anything else (outside the local network) is questioned.
  const KNOWN_DNS = [
    ['Google', /^(8\.8\.8\.8|8\.8\.4\.4|2001:4860:4860::88(88|44))$/i],
    ['Cloudflare', /^(1\.1\.1\.[123]|1\.0\.0\.[123]|2606:4700:4700::(1111|1001|1112|1002|1113|1003))$/i],
    ['Quad9', /^(9\.9\.9\.(9|10|11)|149\.112\.112\.(112|10|11)|2620:fe::(fe|9|10|11))$/i],
    ['OpenDNS', /^(208\.67\.(222|220)\.(222|220|123)|2620:119:(35|53)::(35|53))$/i],
    ['AdGuard DNS', /^94\.140\.1[45]\.(1[456]|140|141)$/],
    ['CleanBrowsing', /^185\.228\.16[89]\.\d+$/],
    ['NextDNS', /^45\.90\.(28|30)\.\d+$/],
    ['Control D', /^76\.76\.(2|10)\.\d+$/]
  ];
  const LOCAL_IP = /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|169\.254\.|127\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|::1$|fe80:|f[cd][0-9a-f]{2}:)/i;
  function dnsName(ip) {
    const k = KNOWN_DNS.find((d) => d[1].test(ip));
    return k ? k[0] : LOCAL_IP.test(ip) ? 'the local network' : null;
  }
  // Wi-Fi security, signal, DNS set by hand, and shared folders. Null for files without network details.
  function networkReview(s) {
    const n = s.network;
    if (!n) return null;
    const out = { active: n.active ? String(n.active) : null, wifi: null, security: null, signal: null, dns: null, shares: null, wifiBlocked: n.wifiBlocked || null };
    const w = n.wifi && typeof n.wifi === 'object' ? n.wifi : null;
    out.wifi = w;
    if (w && w.security) {
      const raw = String(w.security).replace(/-/g, ' ').replace(/\s+/g, ' ').trim();
      const t = lc(raw + ' ' + (w.cipher || ''));
      let level;
      if (/\b(open|none)\b/.test(t) && !/owe|enhanced/.test(t)) level = 'open';
      else if (/wep|shared/.test(t)) level = 'wep';
      else if (/tkip/.test(t) || (/\bwpa\b/.test(t) && !/wpa[23]/.test(t)) || /wpa\/wpa2/.test(t)) level = 'old';
      else if (/wpa[23]|rsna|owe|enhanced open/.test(t)) level = 'ok';
      else level = 'unknown';
      const value = { open: 'No password (an open network)', wep: 'WEP, an old type that is easy to break', old: raw + (/tkip/.test(t) ? ' with TKIP' : '') + ', an older, weaker type', ok: raw, unknown: raw }[level];
      out.security = { level, raw, value, status: { open: 'fail', wep: 'fail', old: 'warn', ok: 'pass', unknown: 'unknown' }[level] };
    }
    if (w) {
      const rssi = num(w.rssi);
      let pct = num(w.signal);
      if (pct == null && rssi != null) pct = Math.min(100, Math.max(0, 2 * (rssi + 100)));
      let level = null;
      // A Mac reports dBm (its percentage is worked out from it); Windows reports a percentage.
      if (rssi != null) level = rssi >= -67 ? 'strong' : rssi >= -75 ? 'fair' : 'weak';
      else if (pct != null) level = pct >= 60 ? 'strong' : pct >= 40 ? 'fair' : 'weak';
      if (level) {
        const amount = pct != null ? pct + '%' : rssi + ' dBm';
        out.signal = { level, amount, status: { strong: 'pass', fair: 'info', weak: 'warn' }[level],
          value: { strong: 'Strong', fair: 'Fair', weak: 'Weak: can make the internet slow or drop out' }[level] + ' (' + amount + ')' };
      }
    }
    if (n.dns && typeof n.dns === 'object') {
      const manual = uniq(arr(n.dns.manual).map(String).map((x) => x.trim()).filter((x) => x && !/^(::1|127\.0\.0\.1)$/.test(x)));
      out.dns = { servers: uniq(arr(n.dns.servers).map(String)), manual, odd: manual.filter((ip) => !dnsName(ip)), known: manual.filter((ip) => dnsName(ip)) };
    }
    if (!s.isMac && Array.isArray(n.shares)) {
      const shares = n.shares.filter((x) => x && x.name).map((x) => ({ name: String(x.name), path: String(x.path || '') }));
      // A whole drive or the Users folder exposes everyone's files.
      const risky = shares.filter((x) => /^[a-z]:\\?$/i.test(x.path) || /^[a-z]:\\users\\?$/i.test(x.path));
      out.shares = { list: shares, risky };
    }
    return out;
  }

  // Proxy and hosts-file redirection. Hosts lines pointing at this computer (127.x, 0.0.0.0) only
  // block a site, and lines pointing at the local network name a device there (a NAS, a printer);
  // lines pointing at an outside address send a site somewhere else.
  const LOOPBACK = /^(127\.|0\.0\.0\.0$|::1?$|0:0:0:0:0:0:0:[01]$)/;
  function redirectReview(s) {
    if (!s.network) return null;
    const px = obj(s.network.proxy);
    const h = obj(s.network.hosts);
    const entries = arr(h.entries).filter((e) => e && e.host);
    const ip = (e) => String(e.ip || '').trim();
    const redirects = entries.filter((e) => !LOOPBACK.test(ip(e)) && !LOCAL_IP.test(ip(e)));
    const local = entries.filter((e) => !LOOPBACK.test(ip(e)) && LOCAL_IP.test(ip(e))).length;
    const total = num(h.total) != null ? num(h.total) : entries.length;
    // A value of only spaces is no value (macOS 10.12's awk once turned an empty one into " ").
    const pxVal = (v) => (typeof v === 'string' ? v.replace(/^[ \t\r\n]+|[ \t\r\n]+$/g, '') : (v ? String(v) : ''));
    const pxServer = pxVal(px.server), pxPac = pxVal(px.autoConfigUrl);
    const on = px.enabled === true || !!pxPac;
    return {
      proxy: on ? (pxServer || pxPac || 'a proxy') : null,
      known: px.enabled != null || px.autoConfigUrl != null || h.total != null || entries.length > 0,
      redirects, local, blocked: Math.max(0, total - redirects.length - local)
    };
  }

  // ------------------------------------------------------------------ macOS

  function macKey(ver) {
    const p = String(ver || '').split('.');
    if (!p[0]) return null;
    return p[0] === '10' ? '10.' + (p[1] || '0') : p[0];
  }
  function macRel(key) { return KB.macos.find((r) => r.v === key) || null; }
  function macPrefix(key) {
    if (cmpVer(key, '10.12') >= 0) return 'macOS';
    if (cmpVer(key, '10.8') >= 0) return 'OS X';
    return 'Mac OS X';
  }
  function macName(key, version) {
    const r = macRel(key);
    return macPrefix(key) + ' ' + (version || key) + (r ? ' ' + r.name : '');
  }
  function macShort(key) {
    const r = macRel(key);
    return macPrefix(key) + ' ' + (r ? r.name : key);
  }
  function isAppleSilicon(s) {
    const id = s.device.modelId || '';
    return s.device.arch === 'arm64' || /\bApple M\d/i.test(s.device.cpu || '') ||
      /^Mac\d+,\d+$/.test(id) || /^(MacBookAir10|MacBookPro1[78]|iMac21|Macmini9),/.test(id);
  }
  function macModel(s) {
    const id = s.device.modelId || '';
    const m = KB.macModels[id];
    const fallback = s.device.marketingName || s.device.model || 'Mac';
    if (m) return { id, name: s.device.marketingName || m[0], maxOS: m[1], note: m[2] || null, appleSilicon: false };
    if (isAppleSilicon(s)) return { id, name: fallback, maxOS: KB.macCurrent, appleSilicon: true };
    return { id, name: fallback, maxOS: null, appleSilicon: false };
  }

  function supportState(endSpec, ref, approx) {
    if (!endSpec) return { state: 'yes', text: '' };
    const end = endOf(endSpec);
    const text = fmtEnd(endSpec) + (approx ? ' (expected)' : '');
    if (ref > end) return { state: 'no', end, text: fmtEnd(endSpec) };
    return { state: (end - ref) / DAY <= 183 ? 'ending' : 'yes', end, text };
  }

  // ---------------------------------------------------------------- Windows

  function winRel(s) {
    const build = num(s.os.build);
    if (build == null) return null;
    const list = KB.windows.slice().sort((a, b) => a.build - b.build);
    let rel = list.find((r) => r.build === build);
    let newer = false;
    if (!rel) {
      const lower = list.filter((r) => r.build < build);
      rel = lower[lower.length - 1] || list[0];
      if (build > list[list.length - 1].build) newer = true;
    }
    const ed = lc((s.os.edition || '') + ' ' + (s.os.name || ''));
    const ltsc = /ltsc|ltsb|enterprises\b/.test(ed);
    const ent = !ltsc && /enterprise|education/.test(ed);
    const home = /\bhome\b|^core/.test(ed);
    let endSpec = rel.end;
    if (ltsc && rel.ltscEnd) endSpec = rel.ltscEnd;
    else if (ent && rel.entEnd) endSpec = rel.entEnd;
    return { rel, newer, ltsc, ent, home, endSpec, build };
  }

  function cpuWin11(cpu) {
    const c = lc(cpu).replace(/\(r\)|\(tm\)|®|™/g, '').replace(/\s+/g, ' ');
    if (!c) return null;
    if (/core ultra|snapdragon|ryzen ai|qualcomm|apple m\d/.test(c)) return true;
    if (/intel.*core [3579] \d{3}[a-z]/.test(c) || /\b(n100|n200|n95|n97|n150|n250|n300|n305|n355)\b/.test(c)) return true;
    let m = c.match(/core i[3579]-(\d{3,5})/);
    if (m) {
      const n = m[1];
      let gen;
      if (n.length === 3) gen = 1;
      else if (n.length === 5) gen = parseInt(n.slice(0, 2), 10);
      else gen = n[0] === '1' ? parseInt(n.slice(0, 2), 10) : parseInt(n[0], 10);
      return gen >= 8;
    }
    if (/core i[3579] cpu|core2|core 2|pentium (dual|d |4)|celeron m|athlon (ii|64)|phenom|opteron|sempron|turion|\bfx-|\ba\d{1,2}-\d{4}|\be\d-\d{4}/.test(c)) return false;
    m = c.match(/ryzen.*?\b(\d)\d{3}[a-z]*\b/);
    if (m) return parseInt(m[1], 10) >= 2;
    return null;
  }

  const RED_REASONS = {
    tpmversion: 'no TPM 2.0 security chip', tpm: 'no TPM 2.0 security chip',
    cpufms: 'processor is not on Microsoft\'s supported list', cpumodel: 'processor is not on Microsoft\'s supported list',
    cpucores: 'processor has too few cores', cpuspeed: 'processor is too slow', processor: 'processor is not supported',
    uefisecureboot: 'Secure Boot / UEFI not turned on', secureboot: 'Secure Boot / UEFI not turned on',
    securebootcapable: 'Secure Boot / UEFI not turned on', uefi: 'Secure Boot / UEFI not turned on',
    memory: 'less than 4 GB of memory', systemdrivesize: 'drive smaller than 64 GB', directx: 'graphics not supported', wddm: 'graphics not supported'
  };

  // Windows' own readiness results are kept per target release, under codenames (CO21H2, NI22H2,
  // NI23H2, GE24H2, GE25H2, ...; UNV is the newest, release-independent one). Their order is by
  // release, not by name: "NI23H2" sorts after "GE25H2" as text.
  function indicatorRank(key) {
    const k = String(key || '').toUpperCase();
    if (k === 'UNV') return 10000;
    const m = k.match(/^[A-Z]{2}(\d\d)H([12])$/);
    return m ? parseInt(m[1], 10) * 10 + parseInt(m[2], 10) : 0;
  }
  // When the PC's security chip (TPM) is not found but its processor is one Windows 11 supports,
  // the chip is almost always built into the processor and only turned off in the startup settings.
  const TPM_OFF_TEXT = 'no TPM 2.0 security chip found (it may be turned off in the startup settings)';

  // Windows' own readiness result for its newest release, if it ran.
  function win11Latest(s) {
    const ind = s.win11.indicators.filter((i) => i && (i.upgEx || i.redReason));
    return ind.length ? ind.slice().sort((a, b) => indicatorRank(a.key) - indicatorRank(b.key) || String(a.key).localeCompare(String(b.key))).pop() : null;
  }
  // No TPM found on a processor Windows 11 supports (and Windows' own check does not say otherwise):
  // such processors nearly always have one built in, turned off in the startup settings.
  function tpmMaybeOff(s) {
    if (s.security.tpm.present !== false || cpuWin11(s.device.cpu) !== true) return false;
    const latest = win11Latest(s);
    return !(latest && /red/i.test(latest.upgEx) && String(latest.redReason || '').split(/[\s,;]+/).some((r) => /processor/.test(RED_REASONS[lc(r)] || '')));
  }
  function win11Eligibility(s) {
    const blockers = [];
    const fixable = [];
    const notes = [];
    let windowsSays = null;
    const tpm = s.security.tpm;
    const cpu = cpuWin11(s.device.cpu);
    const tpm2 = tpm.present === true && /^2/.test(String(tpm.version || ''));
    const noTpm = tpmMaybeOff(s) ? TPM_OFF_TEXT : 'no TPM 2.0 security chip';
    const latest = win11Latest(s);
    if (latest) {
      if (/red/i.test(latest.upgEx)) windowsSays = 'red';
      else if (/green|yellow/i.test(latest.upgEx)) windowsSays = 'green';
      String(latest.redReason || '').split(/[\s,;]+/).filter((r) => r && lc(r) !== 'none').forEach((r) => {
        let text = RED_REASONS[lc(r)] || r;
        // A reason this check's own findings rule out is from an older run of Windows' check.
        if (/TPM/.test(text)) { if (tpm2) return; text = noTpm; }
        if (/secure boot/i.test(text)) { if (s.security.secureBoot !== true) fixable.push(text); } else blockers.push(text);
      });
    }
    if (tpm.present === false) blockers.push(noTpm);
    else if (tpm.version && !/^2/.test(String(tpm.version))) blockers.push('TPM is version ' + tpm.version + ' (2.0 needed)');
    if (s.device.firmwareMode === 'Legacy BIOS') fixable.push('running in legacy BIOS mode (UEFI with Secure Boot needed)');
    const ram = num(s.device.ramGB);
    if (ram != null && ram < 3.8) blockers.push('less than 4 GB of memory');
    const disk = num(s.storage.system.diskSizeGB) || num(s.storage.system.sizeGB);
    if (disk != null && disk < 60) blockers.push('drive smaller than 64 GB');
    if (cpu === false && !blockers.some((b) => /processor/.test(b))) blockers.push('processor (' + s.device.cpu + ') is not on Microsoft\'s supported list');
    if (cpu === null && windowsSays !== 'green') notes.push('processor support could not be confirmed');

    let verdict = 'unknown';
    if (blockers.length) verdict = 'no';
    else if (fixable.length) verdict = 'fixable';
    else if (windowsSays === 'green' || (cpu === true && tpm.version && /^2/.test(String(tpm.version)))) verdict = 'yes';
    return { verdict, blockers: uniq(blockers), fixable: uniq(fixable), notes };
  }

  // ----------------------------------------------------------- OS overview

  function osInfo(s, ref) {
    if (s.isMac) {
      const key = macKey(s.os.version);
      const rel = macRel(key);
      const label = key ? macName(key, s.os.version) : (s.os.name || 'macOS');
      let support;
      if (rel) support = supportState(rel.end, ref, rel.approx);
      else if (key && cmpVer(key, KB.macCurrent) > 0) support = { state: 'yes', text: '' };
      else support = { state: 'unknown', text: '' };
      const model = macModel(s);
      const up = { known: !!model.maxOS, model };
      if (model.maxOS) {
        up.target = model.maxOS;
        up.targetName = macShort(model.maxOS);
        up.atNewest = cmpVer(key, model.maxOS) >= 0;
        const tr = macRel(model.maxOS);
        up.targetSupport = tr ? supportState(tr.end, ref, tr.approx) : { state: 'yes', text: '' };
      }
      return { family: 'macos', key, label, short: key ? macShort(key) : label, support, upgrade: up };
    }

    const w = winRel(s);
    const name = s.os.name || (w ? w.rel.product : 'Windows');
    const ver = s.os.displayVersion || (w ? w.rel.version : '');
    const label = (name + (ver && name.indexOf(ver) < 0 ? ' ' + ver : '')).trim();
    if (!w) return { family: 'windows', label, short: name, support: { state: 'unknown', text: '' }, upgrade: { known: false } };
    const rel = w.rel;
    let support;
    if (w.newer) support = { state: 'yes', text: '', newer: true };
    else {
      support = supportState(w.endSpec, ref, rel.approx);
      const lic = arr(s.os.esuLicenses).some((l) => l && l.licensed);
      if (support.state === 'no' && rel.esuEnd && ((!w.ent && !w.ltsc) || lic)) {
        const esuEnd = endOf(rel.esuEnd);
        const last = toDate(s.updates.lastInstalled);
        const active = lic || (last && last > endOf(rel.end) && (ref - last) / DAY <= 75);
        if (ref <= esuEnd) support = { state: active ? 'esu' : 'no', text: fmtEnd(rel.end), esuText: fmtEnd(rel.esuEnd), esuAvailable: true };
      }
    }
    const up = { known: true };
    const build = w.build;
    const isWin10 = rel.product === 'Windows 10';
    const isOld = build < 10240;
    if (isOld || isWin10) {
      up.elig = win11Eligibility(s);
      up.target = 'Windows 11';
      up.targetName = 'Windows 11';
      up.atNewest = false;
      up.possible = up.elig.verdict === 'yes' || up.elig.verdict === 'fixable';
    } else {
      const latest = KB.windows.find((r) => r.product === KB.winLatest.product && r.version === KB.winLatest.version);
      up.target = KB.winLatest.product + ' ' + KB.winLatest.version;
      up.targetName = up.target;
      up.atNewest = w.newer || build >= latest.build || rel.version === '26H1';
      up.possible = true;
    }
    return { family: 'windows', label, short: rel.product, rel, edition: w, support, upgrade: up };
  }

  function supportText(o) {
    const sp = o.support;
    switch (sp.state) {
      case 'yes': return sp.newer ? 'newer than this app knows (assumed supported)' : (sp.text ? 'supported until ' + sp.text : 'supported');
      case 'ending': return 'support ends ' + sp.text;
      case 'esu': return 'main support ended ' + sp.text + '; getting extended updates until ' + sp.esuText;
      case 'no': return 'support ended ' + sp.text;
      default: return 'support status unknown';
    }
  }

  // ------------------------------------------------------- how up to date

  // --------------------------------------------------------------- browsers

  function browserName(n) {
    const s = lc(n);
    if (/safari/.test(s)) return 'Safari';
    if (/chrome/.test(s)) return 'Google Chrome';
    if (/edge/.test(s)) return 'Microsoft Edge';
    if (/firefox/.test(s)) return 'Mozilla Firefox';
    if (/brave/.test(s)) return 'Brave';
    if (/opera/.test(s)) return 'Opera';
    if (/vivaldi/.test(s)) return 'Vivaldi';
    return n;
  }
  function shortBrowser(n) { return n.replace(/^(Google|Microsoft|Mozilla) /, ''); }
  function isFirefoxEsr(b) {
    if (lc(b.channel) === 'esr' || /esr/i.test(b.version || '')) return true;
    const p = String(b.version || '').split('.');
    return (parseInt(p[1], 10) || 0) > 0;
  }

  function browserStatus(s, b, ref, os) {
    const name = browserName(b.name);
    const version = String(b.version || '');
    const major = parseInt(version, 10);
    const out = { name, short: shortBrowser(name), version, state: 'ok', note: '', icon: safeIcon(b.icon) };
    if (name === 'Safari') {
      if (os.support.state === 'no') { out.state = 'frozen'; out.note = 'no longer updated on ' + os.short; }
      return out;
    }
    const plat = s.isMac ? 'macos' : 'windows';
    const limits = KB.browserLimits[plat][name] || (KB.chromiumBrowsers.indexOf(name) >= 0 ? KB.browserLimits[plat]['Google Chrome'] : null);
    const osv = s.isMac ? macKey(s.os.version) : num(s.os.build);
    let lim = null;
    if (limits && osv != null) {
      for (const row of limits) {
        if (s.isMac ? cmpVer(osv, row[0]) <= 0 : osv <= row[0]) { lim = row; break; }
      }
    }
    if (lim) {
      const extra = lim[3];
      if (extra && extra.esr) {
        const until = endOf(extra.until);
        if (ref <= until) {
          if (major >= parseInt(extra.esr, 10)) {
            out.state = 'ok';
            out.esr = true;
            out.note = 'last version for this system; security fixes until about ' + fmtEnd(extra.until, true);
          } else {
            out.state = 'old';
            out.note = 'update to Firefox ' + extra.esr + ' ESR, the last version for this system';
          }
          out.until = extra.until;
          return out;
        }
        out.state = 'frozen';
        out.note = 'no security fixes for this system since ' + fmtEnd(extra.until, true);
        return out;
      }
      out.state = 'frozen';
      out.note = lim[1] ? out.short + ' ' + lim[1] + ' was the last version for ' + os.short + '; no more security fixes' : 'not supported on ' + os.short;
      return out;
    }
    const cad = KB.browserCadence[name];
    if (cad && !cad.skip && Number.isFinite(major)) {
      const steps = Math.max(0, Math.floor((ref - endOf(cad.date)) / DAY / cad.days));
      const expected = cad.version + steps;
      const behind = expected - major;
      if (name === 'Mozilla Firefox' && isFirefoxEsr(b)) {
        out.esr = true;
        if (behind > 26) { out.state = 'old'; out.note = 'very old ESR version; update it'; }
      } else if (behind > 3) {
        out.state = 'old';
        out.note = 'about ' + behind + ' versions behind (current is about ' + expected + ')';
      }
    }
    return out;
  }

  // winget or Homebrew may know of a newer version than the app's own list expects yet: then
  // the browser is not called up to date in the same report that lists its update.
  const BROWSER_IDS = { 'Google Chrome': ['google.chrome', 'google-chrome'], 'Microsoft Edge': ['microsoft.edge', 'microsoft-edge'],
    'Mozilla Firefox': ['mozilla.firefox', 'mozilla.firefox.esr', 'firefox', 'firefox@esr'], Brave: ['brave.brave', 'brave-browser'] };
  // After the browser's name only a version, "ESR" or words in brackets: "Mozilla Firefox (x64 en-US)",
  // not "Microsoft Edge WebView2 Runtime" or "Google Chrome Beta", which are other programs.
  const BROWSER_TAIL = /^(\s+(\d[\w.-]*|\([^)]*\)|esr))*\s*$/;
  function isBrowserEntry(b, x) {
    const n = lc(x.name), full = lc(b.name), short = lc(b.short);
    return (BROWSER_IDS[b.name] || []).indexOf(lc(x.id)) >= 0 || n === full || n === short || n === short + ' browser' ||
      (n.indexOf(full) === 0 && BROWSER_TAIL.test(n.slice(full.length)));
  }
  function browserUpdate(b, list) {
    return list.find((x) => isBrowserEntry(b, x) && x.available && /^\d/.test(x.available) && cmpVer(x.available, b.version.split(' ')[0]) > 0) || null;
  }
  // A browser the person chose to leave as it is ("Ignore" in the Updates page) is left as it is, as
  // every other program: ignored (with the state it would have).
  function browserReview(s, ref, os) {
    const au = appUpdateReview(Object.assign({}, s, { ignored: [] }));
    return s.software.browsers.map((b) => {
      const out = browserStatus(s, b, ref, os);
      const up = out.state === 'ok' && au && au.checked ? browserUpdate(out, au.list) : null;
      if (up) { out.state = 'update'; out.note = 'version ' + up.available + ' is ready to install'; }
      if (out.state !== 'ok' && s.ignored.some((i) => isBrowserEntry(out, i))) out.ignored = true;
      return out;
    });
  }

  // --------------------------------------------------------------- battery

  function batteryHealth(b) {
    const design = num(b.designCapacity);
    let full = num(b.fullChargeCapacity);
    if (full == null) {
      const raw = num(b.rawMaxCapacity);
      const mc = num(b.maxCapacity);
      full = raw != null && raw > 100 ? raw : mc != null && mc > 100 ? mc : null;
    }
    let pct = num(b.maxCapacityPct);
    if (pct == null && full != null && design) pct = Math.round((full / design) * 100);
    if (pct == null && num(b.maxCapacity) != null && num(b.maxCapacity) <= 100) pct = num(b.maxCapacity);
    if (pct != null) pct = Math.min(100, Math.max(0, pct));
    return { pct, cycles: num(b.cycleCount), condition: b.condition || null };
  }

  // ----------------------------------------------------------------- checks

  const AREAS = [
    ['system', 'System & updates'],
    ['security', 'Protection'],
    ['access', 'Accounts & remote access'],
    ['network', 'Network & Wi-Fi'],
    ['software', 'Apps & browsers'],
    ['health', 'Hardware health'],
    ['backup', 'Backups']
  ];
  // How much each check counts. Security-critical ones count most.
  const WEIGHTS = { 'os-support': 5, antivirus: 4, 'disk-health': 4, firewall: 3, 'updates-auto': 3, 'updates-recent': 3, backup: 3, browsers: 3,
    gatekeeper: 3, sip: 3, 'web-redirect': 3, 'updates-pending': 2, uac: 2, smb1: 2, 'auto-login': 2, 'disk-space': 2,
    // How most scams start (fake "tech support", fake virus warnings), so they count more.
    'remote-tools': 3, 'browser-notifications': 2, 'defender-extras': 2, smartscreen: 2 };
  // Optional extras: shown, with what to do, but never counted in the score either way.
  const UNSCORED = { encryption: true };
  // Serious problems limit the score however much else is fine: [highest score, in plain words].
  // For os-support the key is the support state. Without words here, checks() gives them (hold).
  const CAPS = {
    'os-support': { no: [35], esu: [69], ending: [84] },
    antivirus: { fail: [39, 'there is no working virus protection'], warn: [64, 'virus protection is out of date'] },
    firewall: { fail: [59] },
    'disk-health': { fail: [39, 'the drive is failing'], warn: [69, 'the drive is showing signs of trouble'] },
    'updates-auto': { fail: [59, 'automatic updates are turned off'] },
    'updates-recent': { fail: [59, 'no system updates have been installed for months'] },
    backup: { fail: [74, 'there is no backup'] },
    uac: { fail: [59, 'a Windows safety prompt (User Account Control) is off'] },
    gatekeeper: { fail: [59, 'the Mac\'s app safety check is off'] },
    sip: { fail: [59, 'the Mac\'s system protection is off'] },
    'auto-login': { fail: [64, 'the sign-in password is stored where others can read it'] },
    browsers: { fail: [64, 'the web browser is out of date'] },
    'web-redirect': { warn: [64, 'internet traffic is being sent somewhere else'] },
    'disk-space': { fail: [69, 'the drive is almost full'] },
    smb1: { fail: [74, 'an old, unsafe kind of file sharing is on'] }
  };

  // Administrator accounts and when each was last used: the later of its last sign-in and
  // (Windows) its profile's last use. One unused for about six months is suggested for
  // removal, but one administrator is always kept: the most recently used, if none is in use.
  const UNUSED_DAYS = 182;
  function adminReview(s, ref) {
    const since = toDate(s.security.loginHistorySince);
    const list = s.accounts.filter((a) => a.admin && a.enabled !== false).map((a) => {
      const times = [toDate(a.lastLogon), toDate(a.profileLastUsed)].filter(Boolean).map((d) => d.getTime());
      const last = times.length ? new Date(Math.max.apply(null, times)) : null;
      const created = toDate(a.created);
      const r = { name: String(a.name), builtin: !!a.builtin, last, state: 'unknown', text: 'last use not recorded' };
      if (last) {
        r.state = (ref - last) / DAY > UNUSED_DAYS ? 'old' : 'used';
        r.text = (ref - last) / DAY < 1 ? 'used today' : 'last used ' + fmtDay(last);
      } else if (a.lastLogon === null && s.isMac) {
        // The Mac's login records only go back so far.
        if (since) {
          r.text = 'no sign-in since ' + fmtDay(since);
          if ((ref - since) / DAY > UNUSED_DAYS) r.state = 'old';
        }
      } else if (a.lastLogon === null) {
        r.state = 'old';
        r.text = 'never signed in';
      }
      // Made recently: not "unused" yet.
      if (r.state === 'old' && created && (ref - created) / DAY <= UNUSED_DAYS) {
        r.state = 'new';
        r.text = 'new account';
      }
      return r;
    });
    const active = list.filter((r) => r.state === 'used' || r.state === 'new');
    let kept = null;
    if (!active.length) {
      const olds = list.filter((r) => r.state === 'old');
      if (olds.length && olds.length === list.length) kept = olds.slice().sort((x, y) => (y.last || 0) - (x.last || 0) || (x.builtin - y.builtin))[0];
    }
    return { list, active, kept, unused: list.filter((r) => r.state === 'old' && r !== kept) };
  }
  const adminLabel = (r) => r.name + ' (' + (r.builtin ? 'built-in, ' : '') + r.text + ')';

  function checks(s, ref) {
    const out = [];
    const add = (id, area, title, status, value, note) => out.push({ id, area, title, status, value: value || '', note: note || '' });
    const os = osInfo(s, ref);
    const sec = s.security;
    const mac = s.isMac;

    // System & updates
    add('os-support', 'system', 'System still gets security fixes',
      { yes: 'pass', ending: 'warn', esu: 'warn', no: 'fail' }[os.support.state] || 'unknown',
      os.label + ': ' + supportText(os));
    // A Windows with a newer release of the same product (Windows 11 24H2 beside 26H2): the release is named.
    const newerRelease = !mac && !!os.rel && os.upgrade.known && !os.upgrade.elig && !os.upgrade.atNewest;
    const sysName = newerRelease ? os.rel.product + ' ' + os.rel.version : (os.rel && os.rel.product) || os.short || os.label;
    out[out.length - 1].level = os.support.state;
    out[out.length - 1].hold = os.support.state === 'no' ? sysName + ' no longer gets security fixes'
      : os.support.state === 'esu' ? sysName + ' only gets extended security fixes, until ' + os.support.esuText
        : os.support.state === 'ending' ? sysName + ' stops getting security fixes on ' + os.support.text : '';
    // The QAC apps head and advise each kind of problem in its own words (KB.qacProblems/qacActions "id/variant").
    if (os.support.state === 'esu') out[out.length - 1].variant = 'esu';
    // A Mac whose newest macOS (as Apple supports it) gets no security fixes either cannot "move to a version that does".
    else if (mac && os.support.state === 'no' && os.upgrade.known && (os.upgrade.atNewest || (os.upgrade.targetSupport && os.upgrade.targetSupport.state === 'no'))) out[out.length - 1].variant = 'last';
    const osLast = out[out.length - 1].variant === 'last';
    // Programs and apps: the check could read the list of installed programs (an empty list, or the
    // collector's error for that part, means it could not).
    const appsRead = s.software.apps.length > 0 && !s.errors.some((e) => /^(installed programs|apps|applications)\b/i.test(String(e)));
    // A program found only in what starts with the computer (not installed): said so, with advice that fits.
    const leftNote = (x) => (appsRead && x.leftover ? ' (not installed, but part of it starts with the ' + (mac ? 'Mac' : 'computer') + ')' : '');
    const leftWords = (list) => {
      if (!appsRead) return;
      if (list.every((x) => x.leftover)) out[out.length - 1].words = 'leftover';
      else if (list.some((x) => x.leftover)) out[out.length - 1].words = 'mixed-leftover';
    };

    if (mac) {
      const up = os.upgrade;
      if (!up.known) add('os-latest', 'system', 'Newest system this computer can run', 'unknown', 'Model ' + (s.device.modelId || '?') + ' is not in this app\'s list');
      // An Apple silicon Mac on a macOS newer than this app knows: not one installed with a patcher.
      else if (isAppleSilicon(s) && os.key && cmpVer(os.key, KB.macCurrent) > 0) add('os-latest', 'system', 'Newest system this computer can run', 'pass', 'Yes: it runs ' + os.label + ' (newer than this app knows)');
      // Past the newest Apple supports on this model: installed with a patcher.
      else if (up.atNewest && cmpVer(os.key, up.target) > 0) add('os-latest', 'system', 'Newest system this computer can run', 'pass', 'Yes: it runs ' + os.label + ', newer than Apple supports on this Mac');
      else if (up.atNewest) add('os-latest', 'system', 'Newest system this computer can run', 'pass', 'Yes: ' + up.targetName + ' is the newest for this Mac');
      // A newer macOS that gets no security fixes either is no fix (os-support says to plan to
      // replace the Mac), so it is a note, not something to do.
      else if (up.targetSupport && up.targetSupport.state === 'no') add('os-latest', 'system', 'Newest system this computer can run', 'info', 'Can upgrade to ' + up.targetName + ' (it no longer gets security fixes either)');
      // As on Windows: while this macOS still gets security fixes, a newer one is a note, not something to do.
      else add('os-latest', 'system', 'Newest system this computer can run', os.support.state === 'yes' ? 'info' : 'warn', 'Can upgrade to ' + up.targetName);
    } else if (os.upgrade.known) {
      const up = os.upgrade;
      if (up.elig) {
        const v = up.elig.verdict;
        if (v === 'yes') add('os-latest', 'system', 'Newest system this computer can run', 'warn', 'Windows 11 upgrade available (free)');
        else if (v === 'fixable') {
          // Leaving legacy BIOS mode needs the drive converted first (or Windows stops starting).
          add('os-latest', 'system', 'Newest system this computer can run', 'warn', s.device.firmwareMode === 'Legacy BIOS'
            ? 'Windows 11 possible after the drive is converted to the newer startup mode (UEFI)'
            : 'Windows 11 possible after a settings change: ' + joinList(up.elig.fixable));
          out[out.length - 1].variant = 'fixable';
        } else if (v === 'no' && up.elig.blockers.every((b) => b === TPM_OFF_TEXT)) add('os-latest', 'system', 'Newest system this computer can run', 'info', 'Windows 11 not possible yet: ' + TPM_OFF_TEXT);
        else if (v === 'no') add('os-latest', 'system', 'Newest system this computer can run', 'info', 'Windows 11 not supported: ' + joinList(up.elig.blockers));
        else add('os-latest', 'system', 'Newest system this computer can run', 'unknown', 'Windows 11 support unclear');
      } else if (up.atNewest) add('os-latest', 'system', 'Newest system this computer can run', 'pass', 'Yes (' + os.label + ')');
      else add('os-latest', 'system', 'Newest system this computer can run', os.support.state === 'yes' ? 'info' : 'warn', 'Newer version available: ' + up.target);
    }

    const u = s.updates;
    if (u.scanned === true) {
      const n = u.pending.length;
      add('updates-pending', 'system', 'Updates waiting to install', n ? 'warn' : 'pass', n ? plural(n, 'update') + ' waiting' : 'None');
    } else {
      const err = String(u.scanError || '');
      // Only what says the computer was offline: a Mac that is online but whose update server did
      // not answer is told so (the collector's words for that also mention the internet).
      const apple = /could not reach apple|apple did not answer/i.test(err);
      const offline = !apple && (/could not be reached|not connected|offline|no internet/i.test(err) || (err.match(/0x[0-9a-f]{8}|-214\d{7}/gi) || []).some(offlineCode));
      add('updates-pending', 'system', 'Updates waiting to install', 'unknown',
        offline ? 'Not checked: the ' + (mac ? 'Mac' : 'PC') + ' was not connected to the internet'
          : apple ? 'Not checked: Apple\'s update server did not answer' : 'Not checked' + (err ? ' (' + err + ')' : ''));
    }

    const last = toDate(u.lastInstalled);
    if (last) {
      const age = (ref - last) / DAY;
      const when = fmtDay(last) + ' (' + ago(last, ref) + ')';
      const waiting = u.scanned === true && u.pending.length > 0;
      // A system that no longer gets updates cannot be brought up to date by updating (os-support
      // says so); one that was just checked and has nothing waiting is up to date, as Apple and
      // Microsoft can go a couple of months between updates.
      // A newer version that still gets fixes can be installed (os-latest says so): then it is this
      // version, not the system, that gets no more updates.
      const canMove = os.upgrade.known && !os.upgrade.atNewest && (mac ? !(os.upgrade.targetSupport && os.upgrade.targetSupport.state === 'no') : !os.upgrade.elig || !!os.upgrade.possible);
      if (os.support.state === 'no' && !waiting) add('updates-recent', 'system', 'Last system update installed', 'info', when + (canMove ? '; this version no longer gets updates' : '; this system no longer gets updates'));
      else {
        const upToDate = u.scanned === true && !waiting && /^(yes|ending|esu)$/.test(os.support.state);
        // Long ago, but the check just asked and nothing is waiting: nothing to run the updater for.
        if (upToDate && age > 120) add('updates-recent', 'system', 'Last system update installed', 'info', when + '; none are waiting');
        else add('updates-recent', 'system', 'Last system update installed', age <= (upToDate ? 120 : 45) ? 'pass' : age <= 120 ? 'warn' : 'fail', when);
      }
    } else add('updates-recent', 'system', 'Last system update installed', 'unknown', 'Unknown');

    if (mac) {
      const a = u.autoUpdate;
      // Nothing read about it is not "On".
      if (a.check == null && a.installSecurity == null && a.installConfigData == null) add('updates-auto', 'system', 'Automatic updates', 'unknown', 'Unknown');
      else if (String(a.check) === '0') add('updates-auto', 'system', 'Automatic updates', 'fail', 'Off');
      else if (String(a.installSecurity) === '0' || String(a.installConfigData) === '0') add('updates-auto', 'system', 'Automatic updates', 'warn', 'Partly on (security updates not installed automatically)');
      else add('updates-auto', 'system', 'Automatic updates', 'pass', 'On');
      // The check found out whether JavaScript for Automation starts, because it uses it: on some
      // older macOS versions it cannot, when Apple's part for iPhones and iPads (MobileDevice) is
      // a copy made for a newer macOS.
      const sc = String(s.os.scripting || '');
      if (sc === 'ok') add('mac-parts', 'system', 'Damaged parts of macOS', 'pass', 'None found');
      else if (sc === 'mobiledevice') add('mac-parts', 'system', 'Damaged parts of macOS', 'warn', 'The part for iPhones and iPads (MobileDevice) does not match this macOS');
      else if (sc === 'broken') add('mac-parts', 'system', 'Damaged parts of macOS', 'warn', 'JavaScript for Automation does not start');
      // Already on the newest macOS for this Mac: installing it again is the reinstall from Recovery.
      if ((sc === 'mobiledevice' || sc === 'broken') && os.upgrade.known && os.upgrade.atNewest) out[out.length - 1].variant = 'newest';
    } else {
      const paused = toDate(u.pausedUntil);
      if (String(u.policyNoAutoUpdate) === '1' || lc(u.serviceStartMode) === 'disabled' || String(u.notificationLevel) === '1') add('updates-auto', 'system', 'Automatic updates', 'fail', 'Turned off');
      else if (paused && paused > ref) {
        // Paused: they are on, and come back by themselves on that day (or with Resume updates).
        add('updates-auto', 'system', 'Automatic updates', 'warn', 'Paused until ' + fmtDay(paused));
        out[out.length - 1].variant = 'paused';
      } else if (u.policyNoAutoUpdate == null && u.serviceStartMode == null && u.notificationLevel == null && u.pausedUntil == null) add('updates-auto', 'system', 'Automatic updates', 'unknown', 'Unknown');
      else add('updates-auto', 'system', 'Automatic updates', 'pass', 'On');
      // Under a problem heading the bare "Yes" or "No" goes (qacDetail), so the QAC words say what was found.
      if (u.rebootPending != null) {
        add('reboot', 'system', 'Restart needed to finish updates', u.rebootPending ? 'warn' : 'pass', u.rebootPending ? 'Yes' : 'No');
        if (u.rebootPending) out[out.length - 1].plain = 'Windows is waiting for a restart to finish installing updates';
      }
      if (s.os.activated != null) {
        add('activation', 'system', 'Windows activated', s.os.activated ? 'pass' : 'warn', s.os.activated ? 'Yes' : 'No');
        if (!s.os.activated) out[out.length - 1].plain = 'Windows reports that it is not activated';
      }
    }

    // Protection
    if (mac) {
      const xp = sec.xprotectVersion;
      const xpd = toDate(sec.xprotectUpdated);
      // Not one of the KB's unwanted programs (McAfee WebAdvisor): that is under "Unwanted programs".
      const av = s.software.apps.map((a) => a.name).filter((n) => KB.macAntivirus.some((k) => lc(n).indexOf(k) >= 0) && !unwantedName(n));
      const extra = av.length ? '; also ' + joinList(av) : '';
      if (!xp) add('antivirus', 'security', 'Built-in malware protection (XProtect)', 'unknown', 'Not found' + extra);
      else if (xpd && (ref - xpd) / DAY > 365) {
        add('antivirus', 'security', 'Built-in malware protection (XProtect)', 'warn', 'Version ' + xp + ', last updated ' + fmtDay(xpd) + extra);
        if (osLast) { out[out.length - 1].variant = 'last'; out[out.length - 1].nocap = true; }
      }
      else add('antivirus', 'security', 'Built-in malware protection (XProtect)', 'pass', 'Version ' + xp + (xpd ? ', updated ' + fmtDay(xpd) : '') + extra);
      if (sec.gatekeeper != null) add('gatekeeper', 'security', 'App safety check (Gatekeeper)', sec.gatekeeper ? 'pass' : 'fail', sec.gatekeeper ? 'On' : 'Off');
      // sipStatus is what macOS said (csrutil status). "Custom Configuration" means parts of it are
      // turned off, also when it starts "enabled"; anything else unexpected is not shown as it is.
      const sipText = String(sec.sipStatus || '');
      if (/custom configuration/i.test(sipText) && sec.sip !== false) add('sip', 'security', 'System Integrity Protection', 'warn', 'Partly turned off');
      else if (sec.sip != null) add('sip', 'security', 'System Integrity Protection', sec.sip ? 'pass' : 'fail', sec.sip ? 'On' : 'Off');
      else if (sipText) add('sip', 'security', 'System Integrity Protection', 'unknown', 'Unknown');
    } else {
      // Virus protection that is itself an unwanted program (a fake antivirus) is not counted.
      const fake = sec.antivirus.filter((a) => unwantedName(a.name));
      const avs = sec.antivirus.filter((a) => fake.indexOf(a) < 0);
      const def = sec.defender;
      const good = avs.filter((a) => a.enabled && a.upToDate);
      const stale = avs.filter((a) => a.enabled && !a.upToDate);
      const off = avs.filter((a) => !a.enabled && !/defender/i.test(a.name));
      const offText = (off.length ? ' (also installed but off/expired: ' + joinList(off.map((a) => a.name)) + ')' : '') +
        (fake.length ? '; ' + joinList(fake.map((a) => a.name)) + ' is not counted: it is a known unwanted program' : '');
      // Defender's own report counts too: Security Center can list it as off or not at all.
      const defOn = !!(def.antivirusEnabled && def.realtime);
      const age = num(def.signatureAgeDays);
      const isDefender = (a) => /defender/i.test(a.name);
      // Defender on with an old virus list is not the same as no protection: it only needs to update.
      const oldList = () => {
        add('antivirus', 'security', 'Antivirus', 'warn', 'Microsoft Defender is on, but ' + (age > 1 ? 'its virus list is ' + age + ' days old' : 'its virus list is out of date') + offText);
        out[out.length - 1].defender = true;
        out[out.length - 1].variant = 'defender';
      };
      if (good.length) {
        if (good.every(isDefender) && age != null && age > 7) oldList();
        else add('antivirus', 'security', 'Antivirus', 'pass', joinList(good.map((a) => a.name.replace(/^Windows Defender$/, 'Microsoft Defender'))) + ' (on, up to date)' + offText);
      } else if (stale.length && stale.every(isDefender)) oldList();
      else if (stale.length) add('antivirus', 'security', 'Antivirus', 'warn', joinList(stale.map((a) => a.name)) + ' is on but out of date' + offText);
      else if (defOn && age != null && age > 7) oldList();
      else if (defOn) add('antivirus', 'security', 'Antivirus', 'pass', 'Microsoft Defender (on)' + offText);
      else if (!sec.antivirus.length && def.antivirusEnabled == null) add('antivirus', 'security', 'Antivirus', 'unknown', 'Could not read antivirus status');
      else add('antivirus', 'security', 'Antivirus', 'fail', 'No active antivirus' + offText);
      // Microsoft Defender's extra protection, when it is the virus protection in use (another one,
      // when on, has its own settings): tamper protection stops other programs from turning it
      // off; blocking unwanted apps stops the adware and fake "PC cleaners" bundled with downloads.
      const third = good.concat(stale).some((a) => !isDefender(a));
      if (!third && (defOn || good.length || stale.length)) {
        const offX = [];
        let known = false;
        if (typeof def.tamperProtected === 'boolean') { known = true; if (!def.tamperProtected) offX.push('tamper protection'); }
        const pua = num(def.puaProtection);
        if (pua != null) { known = true; if (pua !== 1) offX.push('blocking of unwanted apps'); }
        if (known) add('defender-extras', 'security', 'Extra protection in Microsoft Defender', offX.length ? 'warn' : 'pass', offX.length ? 'Off: ' + joinList(offX) : 'On');
      }
      // SmartScreen warns before a downloaded program or file that is unknown or unsafe opens: the
      // usual way scam "support" tools and fake installers get in. Not set means Windows' default (on).
      const ss = lc(sec.smartScreen).trim();
      if (ss === '0' || ss === 'off' || ss === 'false') add('smartscreen', 'security', 'Warnings about unsafe downloads (SmartScreen)', 'warn', 'Off');
      else if (/^(1|on|true|warn|prompt|block|requireadmin)$/.test(ss)) add('smartscreen', 'security', 'Warnings about unsafe downloads (SmartScreen)', 'pass', 'On');
      else if (ss) add('smartscreen', 'security', 'Warnings about unsafe downloads (SmartScreen)', 'unknown', 'Unknown');
    }

    const fw = sec.firewall;
    if (mac) {
      if (fw.enabled === true) add('firewall', 'security', 'Firewall', 'pass', 'On' + (fw.stealth ? ' (stealth mode)' : ''));
      else if (fw.enabled === false) add('firewall', 'security', 'Firewall', 'warn', 'Off');
      else add('firewall', 'security', 'Firewall', 'unknown', 'Unknown');
    } else {
      const third = fw.products.filter((p) => p.enabled && !/windows|microsoft/i.test(p.name));
      // Windows keeps a firewall setting per kind of network. The Domain one is only used on a
      // company network the PC is joined to, so with Private and Public on, a home PC is protected.
      const main = Object.keys(fw.profiles).filter((k) => typeof fw.profiles[k] === 'boolean' && lc(k) !== 'domain');
      const offMain = main.filter((k) => fw.profiles[k] === false);
      const NETS = { private: 'home or work', public: 'public' };
      if (fw.enabled === true) add('firewall', 'security', 'Firewall', 'pass', 'On');
      else if (third.length) add('firewall', 'security', 'Firewall', 'pass', joinList(third.map((p) => p.name)) + ' (on)');
      else if (fw.enabled === false && main.length && !offMain.length) add('firewall', 'security', 'Firewall', 'pass', 'On for home and public networks');
      else if (fw.enabled === false && offMain.length && offMain.length < main.length) {
        add('firewall', 'security', 'Firewall', 'fail', 'Off for ' + joinList(offMain.map((k) => NETS[lc(k)] || k)) + ' networks');
        out[out.length - 1].variant = 'partial';
        out[out.length - 1].hold = 'the firewall is off for some networks';
      } else if (fw.enabled === false) {
        add('firewall', 'security', 'Firewall', 'fail', 'Off');
        out[out.length - 1].hold = 'the firewall is off';
      } else add('firewall', 'security', 'Firewall', 'unknown', 'Unknown');
    }

    const e = sec.encryption;
    const laptop = s.device.chassis === 'laptop';
    const encTitle = 'Disk encryption (' + (mac ? 'FileVault' : 'BitLocker') + ')';
    const winHome = !mac && /\bhome\b|^core/i.test((s.os.edition || '') + ' ' + (s.os.name || ''));
    if (e.enabled === true) add('encryption', 'security', encTitle, 'pass', 'On');
    // Optional: most people never turn it on, so off is not a problem and it is not scored (UNSCORED).
    else if (/decryption ?(in ?progress|paused)|decrypting/i.test(e.status || '')) add('encryption', 'security', encTitle, 'info', 'Being turned off (decrypting)');
    // Encrypting, paused before it finished: like paused protection, an optional step (resume it).
    else if (/encryption ?paused/i.test(e.status || '')) {
      add('encryption', 'security', encTitle, 'info', 'Paused before it finished (not protecting)');
      out[out.length - 1].variant = 'suspended';
    }
    else if (/progress|encrypting/i.test(e.status || '')) add('encryption', 'security', encTitle, 'info', 'Encrypting now');
    // Paused: like off, an optional step (resume it), with its own advice.
    else if (/suspend/i.test(e.status || '') || (lc(e.protection) === 'off' && /fullyencrypted/i.test(e.status || ''))) {
      add('encryption', 'security', encTitle, 'info', 'Suspended (not protecting)');
      out[out.length - 1].variant = 'suspended';
    }
    else if (e.enabled === false) {
      // On Windows Home only some PCs have Device Encryption, and this check cannot tell which:
      // "not available" only when nothing at all was read about the drive.
      if (winHome && !num(e.shellValue) && !e.status) add('encryption', 'security', encTitle, 'info', 'Off (not available on this Windows Home PC)');
      else {
        add('encryption', 'security', encTitle, 'info', 'Off');
        if (winHome) out[out.length - 1].variant = 'home';
      }
    } else add('encryption', 'security', encTitle, 'unknown', mac ? 'Unknown' : 'Not checked (needs administrator)');

    if (!mac) {
      if (sec.secureBoot === true) add('secure-boot', 'security', 'Secure Boot', 'pass', 'On');
      else if (s.device.firmwareMode === 'Legacy BIOS') {
        add('secure-boot', 'security', 'Secure Boot', 'warn', 'Off (legacy BIOS mode)');
        out[out.length - 1].variant = 'legacy';
      } else if (sec.secureBoot === false) add('secure-boot', 'security', 'Secure Boot', 'warn', 'Off');
      else add('secure-boot', 'security', 'Secure Boot', 'unknown', 'Unknown');
      const t = sec.tpm;
      if (t.present === true && /^2/.test(String(t.version || ''))) add('tpm', 'security', 'TPM security chip', 'pass', 'TPM 2.0');
      else if (t.present === true) add('tpm', 'security', 'TPM security chip', 'info', 'TPM ' + (t.version || '(version unknown)'));
      // A processor that Windows 11 supports nearly always has a TPM built in, turned off in the
      // startup settings: something the person can do, so it is a warning with advice.
      else if (tpmMaybeOff(s)) {
        add('tpm', 'security', 'TPM security chip', 'warn', 'Not found: it may be turned off in the startup settings');
        // Legacy BIOS: as Secure Boot, not something to change in the startup settings yourself.
        if (s.device.firmwareMode === 'Legacy BIOS') out[out.length - 1].variant = 'legacy';
      }
      else if (t.present === false) add('tpm', 'security', 'TPM security chip', 'info', 'None found');
      const uac = sec.uac;
      if (uac.enabled === false) add('uac', 'security', 'User Account Control', 'fail', 'Off');
      else if (String(uac.consentPromptAdmin) === '0') add('uac', 'security', 'User Account Control', 'warn', 'Set to never notify');
      else if (uac.enabled === true) add('uac', 'security', 'User Account Control', 'pass', 'On');
      if (sec.smb1 != null) add('smb1', 'security', 'Old SMBv1 file sharing', sec.smb1 ? 'fail' : 'pass', sec.smb1 ? 'On' : 'Off');
    }

    // Accounts & remote access
    const al = sec.autoLogin;
    if (al.storedPassword && !mac && al.enabled) add('auto-login', 'access', 'Password needed to sign in', 'fail', 'No: signs in automatically and the password is stored in plain text');
    else if (al.enabled) add('auto-login', 'access', 'Password needed to sign in', 'warn', 'No: signs in automatically' + (al.user ? ' as ' + al.user : ''));
    // It asks for a password, but an old copy of it (from an earlier automatic sign-in) is still saved.
    else if (al.storedPassword && !mac) {
      add('auto-login', 'access', 'Password needed to sign in', 'warn', 'Yes, but an old copy of the password is stored in plain text');
      out[out.length - 1].variant = 'stored';
      out[out.length - 1].plain = 'An old copy of the sign-in password is saved where other programs can read it';
    }
    else if (al.enabled === false) add('auto-login', 'access', 'Password needed to sign in', 'pass', 'Yes');

    if (sec.guestEnabled != null) add('guest', 'access', 'Guest account', sec.guestEnabled ? 'warn' : 'pass', sec.guestEnabled ? 'On' : 'Off');

    const ra = sec.remoteAccess;
    const on = [];
    if (mac) {
      if (ra.ssh) on.push('Remote Login (SSH)');
      if (ra.screenSharing) on.push('Screen Sharing');
      if (ra.remoteManagement) on.push('Remote Management');
      if (ra.remoteAppleEvents) on.push('Remote Apple Events');
    } else if (ra.rdp) on.push('Remote Desktop');
    // File Sharing is noted, but is not remote access: said so, so that "Off" is not read as all of it.
    const share = mac && ra.fileSharing;
    const raKnown = mac ? ['ssh', 'screenSharing', 'remoteManagement', 'remoteAppleEvents'].some((k) => ra[k] != null) : ra.rdp != null;
    if (Object.keys(ra).length && !raKnown) add('remote-services', 'access', 'Remote access services', 'unknown', 'Unknown');
    else if (Object.keys(ra).length) add('remote-services', 'access', 'Remote access services', on.length ? 'warn' : 'pass',
      on.length ? joinList(on) + ' on' + (share ? '; File Sharing is also on' : '') : share ? 'Remote access is off; File Sharing is on' : 'Off');

    const tools = remoteTools(s);
    const toolsAll = remoteTools(Object.assign({}, s, { ignored: [] }));
    if (tools.length) {
      add('remote-tools', 'access', 'Remote-control apps', 'warn', joinList(tools.map((x) => x.name + leftNote(x))));
      leftWords(tools);
    } else if (!appsRead) add('remote-tools', 'access', 'Remote-control apps', 'unknown', 'Not checked: the list of programs could not be read');
    else add('remote-tools', 'access', 'Remote-control apps', 'pass', toolsAll.length ? 'Nothing to do (left as they are, by choice: ' + joinList(toolsAll.map((x) => x.name)) + ')' : 'None found');

    if (s.accounts.length) {
      const enabled = s.accounts.filter((a) => a.enabled !== false && !a.builtin);
      const admins = enabled.filter((a) => a.admin);
      // A built-in administrator account that is turned on is not one of the person's accounts, but is named.
      const builtin = s.accounts.filter((a) => a.builtin && a.admin && a.enabled !== false);
      add('accounts', 'access', 'User accounts', 'info', plural(enabled.length, 'account') + ', ' + plural(admins.length, 'administrator') +
        (builtin.length ? '; the built-in ' + joinList(builtin.map((a) => String(a.name))) + ' account is also turned on' : ''));
      const adm = adminReview(s, ref);
      if (adm.list.length) {
        const status = adm.unused.length ? 'warn' : adm.list.every((r) => r.state === 'unknown') ? 'info' : 'pass';
        const lab = (rs) => rs.map(adminLabel).join(', ');
        const rest = adm.list.filter((r) => adm.unused.indexOf(r) < 0 && r !== adm.kept);
        const inUse = rest.filter((r) => r.state === 'used' || r.state === 'new');
        const other = rest.filter((r) => inUse.indexOf(r) < 0);
        // Each group under a label that is true of it: the one kept (none is in use) is not "in use".
        const parts = [];
        if (adm.unused.length) parts.push('Not used in over 6 months: ' + lab(adm.unused));
        if (adm.unused.length && inUse.length) parts.push('In use: ' + lab(inUse));
        if (adm.unused.length && other.length) parts.push('Also: ' + lab(other));
        if (adm.kept) parts.push('Kept as the main administrator: ' + adminLabel(adm.kept));
        add('admins', 'access', 'Administrator accounts', status, parts.length ? parts.join('. ') : lab(rest));
        // A built-in administrator account cannot be removed or downgraded, only turned off.
        if (adm.unused.some((r) => r.builtin)) out[out.length - 1].words = 'builtin';
      }
    }
    // Activation Lock is only on when Find My Mac is on (T2 and Apple silicon Macs).
    const findMy = sec.findMy || /activation_lock_enabled/i.test(s.device.activationLock || '');
    if (mac) add('findmy', 'access', 'Find My Mac', findMy ? 'pass' : 'info', findMy ? 'On' : 'Not detected');

    // Apps & browsers
    const bs = browserReview(s, ref, os);
    if (bs.length) {
      const ok = bs.filter((b) => b.state === 'ok' || b.state === 'update');
      const bad = bs.filter((b) => b.state !== 'ok' && !b.ignored);
      const word = (b) => (b.ignored ? 'left as it is, by choice' : b.state === 'frozen' ? 'no longer updated' : b.state === 'update' ? 'update available' : 'out of date');
      const value = bs.map((b) => b.short + ' ' + b.version.split(' ')[0] + (b.esr ? ' ESR' : '') + (b.state !== 'ok' ? ' (' + word(b) + ')' : '')).join(', ');
      add('browsers', 'software', 'Web browsers up to date', !bad.length ? 'pass' : !ok.length ? 'fail' : 'warn', value);
      // Whether it could see that an update is ready (the update list was read), and whether "update
      // available" was the only problem: for the changes card (fixed or only not checked).
      const auNow = appUpdateReview(s);
      out[out.length - 1].unsure = !(auNow && auNow.checked);
      out[out.length - 1].updOnly = bad.length > 0 && bad.every((b) => b.state === 'update');
      // One that can no longer be updated on this system needs other advice than "update it"; when
      // another has an update (or is out of date) as well, advice for both (mixed).
      if (bad.length && bad.every((b) => b.state === 'frozen')) {
        out[out.length - 1].variant = 'frozen';
        out[out.length - 1].hold = 'the web browser can no longer be updated';
      } else if (bad.some((b) => b.state === 'frozen')) out[out.length - 1].variant = 'mixed';
      // A Mac that no macOS with security fixes can run: no "move to a newer macOS".
      if (osLast && out[out.length - 1].variant) out[out.length - 1].words = out[out.length - 1].variant + '-last';
      // Another one is left as it is, by choice: "update the ones marked", not "update your browser".
      else if (!out[out.length - 1].variant && bad.length && bs.some((b) => b.ignored)) out[out.length - 1].words = 'chosen';
    } else add('browsers', 'software', 'Web browsers up to date', 'unknown', 'None found');
    const review = appReview(s);
    // What these lists would also name without the person's "Ignore".
    const all = Object.assign({}, s, { ignored: [] });
    const allReview = appReview(all);
    const found = (list, without, name) => {
      if (list.length) return joinList(list.map(name || ((x) => x.name)));
      const left = without.filter((x) => isIgnored(s, x) || isIgnored(s, { name: x.app }));
      return left.length ? 'Nothing to do (left as they are, by choice: ' + joinList(left.map((x) => x.name)) + ')' : 'None found';
    };
    const notRead = 'Not checked: the list of programs could not be read';
    const unwanted = review.filter(isUnwanted);
    if (unwanted.length) {
      add('pups', 'software', 'Unwanted programs', 'warn', found(unwanted, [], (x) => x.name + leftNote(x)));
      leftWords(unwanted);
    } else add('pups', 'software', 'Unwanted programs', appsRead ? 'pass' : 'unknown', appsRead ? found(unwanted, allReview.filter(isUnwanted)) : notRead);
    const unusual = review.filter(isUnusual);
    if (appsRead) add('unusual-apps', 'software', 'Unusual programs to ask about', unusual.length ? 'warn' : 'pass', found(unusual, allReview.filter(isUnusual)));
    else add('unusual-apps', 'software', 'Unusual programs to ask about', 'unknown', notRead);
    const old = oldSoftware(s);
    const allOld = oldSoftware(all);
    // Advice that fits: old versions that a free update fixes (KB update), retired programs, or both
    // (mixed: the ones an update fixes are marked "old version", as the advice says).
    const canUpdate = (o) => KB.oldSoftware.some((d) => d.name === o.name && d.update);
    const mixedOld = old.some(canUpdate) && !old.every(canUpdate);
    if (old.length || appsRead) add('old-software', 'software', 'Outdated, unsafe software', old.length ? 'warn' : 'pass', found(old, allOld, (o) => o.name + (mixedOld && canUpdate(o) ? ' (old version)' : '')));
    else add('old-software', 'software', 'Outdated, unsafe software', 'unknown', notRead);
    if (old.length && old.every(canUpdate)) out[out.length - 1].variant = 'update';
    else if (mixedOld) out[out.length - 1].variant = 'mixed';
    const au = appUpdateReview(s);
    // "The updater can do it for you" only when the update list (winget) has each one a free update fixes.
    const oldVariant = out[out.length - 1].variant;
    if (oldVariant && !old.filter(canUpdate).every((o) => au && au.checked && oldListed(o, au.list))) out[out.length - 1].words = oldVariant + '-manual';
    // Only browser plug-ins (no installed program): removed in another way.
    else if (!oldVariant && old.length && appsRead && old.every((o) => !s.software.apps.some((a) => a.name === o.app))) out[out.length - 1].words = 'plugin';
    // The words for the people using the computer (the QAC apps): the same, without the names of
    // the tools the check used (Homebrew), which mean nothing to them.
    const plainAs = (text) => { if (text !== out[out.length - 1].value) out[out.length - 1].plain = text; };
    if (au && au.checked) {
      // Programs that another item names (see updateOwners) are left to that item, also in the
      // "left as they are" note.
      const owned = updateOwners(s, review, old);
      const list = au.list.filter((x) => !owned(x));
      const auAll = appUpdateReview(all);
      const ownedAll = list.length ? null : updateOwners(all, allReview, allOld);
      const left = list.length ? [] : auAll.list.filter((x) => !ownedAll(x) && isIgnored(s, x));
      const found = list.length ? plural(list.length, 'program') + ' can be updated: ' + joinList(list.map((x) => x.name), 6)
        : left.length ? 'Nothing to do (left as they are, by choice: ' + joinList(left.map((x) => x.name), 6) + ')' : '';
      // Nothing left to update: "all up to date" only when nothing was left out of the check, and
      // never beside another item that names a program with a newer version.
      const none = auAll.list.length ? 'No other programs to update' : au.detail ? 'No updates found' : 'All up to date';
      // Nothing found, but part of the list could not be checked: not "fine".
      add('app-updates', 'software', 'Program updates', list.length ? 'warn' : au.detail ? 'unknown' : 'pass',
        withDetail(found || (au.tool === APP_UPD_TOOLS.winget ? none : none + ' (checked with ' + au.tool + ')'), au.detail));
      // Advice that fits: a program installed only for one person's account (winget updates it for that
      // person); Homebrew's command-line tools, which have no menu with Check for Updates.
      if (!s.isMac && list.some((x) => s.software.apps.some((a) => a.scope === 'user' && sameProgram(a, x)))) out[out.length - 1].words = 'user';
      else if (s.isMac && list.length && list.every((x) => x.kind === 'formula')) out[out.length - 1].words = 'tools';
      else if (s.isMac && list.some((x) => x.kind === 'formula')) out[out.length - 1].words = 'mixed-tools';
      plainAs(withDetail(found || none, /homebrew/i.test(au.detail) ? 'some programs could not be checked' : au.detail));
    } else if (au && au.reason === 'parts') {
      add('app-updates', 'software', 'Program updates', 'unknown', 'Not checked: a part of macOS that this check uses does not start (see Damaged parts of macOS)');
      plainAs('Not checked: a part of macOS that this check uses does not start (see "Part of macOS is damaged")');
    } else if (au && (au.reason === 'timeout' || au.reason === 'failed')) {
      const winget = au.tool === APP_UPD_TOOLS.winget;
      add('app-updates', 'software', 'Program updates', 'unknown', au.reason === 'timeout' ? (winget ? 'Not checked: looking for newer versions took too long' : 'Not checked: ' + au.tool + ' did not answer in time')
        : au.tool === APP_UPD_TOOLS.index ? 'Not checked: ' + au.tool + ' could not be downloaded (no internet connection?)'
          : winget ? 'Not checked: could not look for newer versions (no internet connection?)'
            : 'Not checked: ' + au.tool + ' could not check (no internet connection?)');
      plainAs(au.reason === 'timeout' ? 'Not checked: looking for newer versions took too long' : 'Not checked: could not look for newer versions (no internet connection?)');
    }
    if (s.software.extensions.length || s.software.browserProfiles.length) {
      const addons = addonReview(s);
      const n = realAddons(s).length;
      add('browser-addons', 'software', 'Browser extensions', addons.some((x) => !x.off) ? 'warn' : addons.length ? 'info' : 'pass',
        addons.length ? joinList(addons.map((x) => x.name + ' (' + x.where + (x.off ? ', turned off' : '') + ')')) : n ? plural(n, 'extension') + ', none look unusual' : 'None');
    }
    if (s.software.browserProfiles.length) {
      const nt = notifyReview(s);
      const odd = uniq(nt.filter((x) => !x.known).map((x) => x.host));
      add('browser-notifications', 'software', 'Websites allowed to show notifications', odd.length ? 'warn' : 'pass',
        odd.length ? plural(odd.length, 'unfamiliar website') + ': ' + joinList(odd, 4) : nt.length ? 'Only familiar ones: ' + joinList(nt.map((x) => x.host), 4) : 'None');
      const se = searchReview(s);
      const bad = se.filter((x) => !x.ok);
      add('browser-search', 'software', 'Search engine', bad.length ? 'warn' : 'pass',
        bad.length ? joinList(bad.map((x) => x.name + ' in ' + x.where)) : joinList(se.map((x) => (x.name || x.browser + '\'s default') + (x.name ? ' (' + x.browser + ')' : ''))));
    }
    const rd = redirectReview(s);
    if (rd && rd.known) {
      const parts = [];
      if (rd.proxy) parts.push('Sent through another program first (a proxy at ' + rd.proxy + ')');
      if (rd.redirects.length) parts.push(plural(rd.redirects.length, 'website address', 'website addresses') + ' redirected in the hosts file: ' + joinList(rd.redirects.map((e) => e.host), 3));
      add('web-redirect', 'network', 'Internet traffic not redirected', parts.length ? 'warn' : rd.blocked ? 'info' : 'pass',
        parts.length ? parts.join('; ') : rd.blocked || rd.local ? 'Yes (the hosts file ' + [rd.blocked ? 'blocks ' + plural(rd.blocked, 'website') : '', rd.local ? 'names ' + plural(rd.local, 'device') + ' on the local network' : ''].filter(Boolean).join(' and ') + ')' : 'Yes');
    }
    const net = networkReview(s);
    if (net) {
      if (net.security) {
        add('wifi-security', 'network', 'Wi-Fi security', net.security.status, net.security.value + (net.wifi.ssid ? ' on "' + net.wifi.ssid + '"' : ''));
        if (net.security.level === 'wep') out[out.length - 1].variant = 'wep';
      }
      else if (net.wifiBlocked && (!net.active || /wi-?fi|wireless|wlan|airport/i.test(net.active))) add('wifi-security', 'network', 'Wi-Fi security', 'unknown', 'Not checked: Windows only shows Wi-Fi details when location is turned on');
      else if (net.active && !net.wifi) add('wifi-security', 'network', 'Wi-Fi security', 'info', 'Not on Wi-Fi (connected by ' + net.active + ')');
      if (net.signal) add('wifi-signal', 'network', 'Wi-Fi signal where the computer is', net.signal.status, net.signal.value);
      if (net.dns) {
        const name = (ip) => dnsName(ip) + ' (' + ip + ')';
        add('dns', 'network', 'Website address lookup (DNS)', net.dns.odd.length ? 'warn' : 'pass',
          net.dns.odd.length ? 'Set by hand to ' + joinList(net.dns.odd, 3) + ', which is not a well-known service'
            : net.dns.known.length ? 'Set by hand to ' + joinList(net.dns.known.map(name), 3) : 'Automatic');
      }
      if (net.shares) {
        const sh = net.shares;
        const label = (x) => x.name + (x.path ? ' (' + x.path + ')' : '');
        add('shares', 'network', 'Folders shared on the network', sh.risky.length ? 'warn' : sh.list.length ? 'info' : 'pass',
          sh.list.length ? joinList(sh.list.map(label), 4) : 'None');
      }
    }

    // Hardware health
    const st = s.storage.system;
    if (mac) {
      const h = st.health || '';
      if (/verified/i.test(h)) add('disk-health', 'health', 'Drive health', 'pass', 'Verified (no problems reported)');
      else if (/fail/i.test(h)) add('disk-health', 'health', 'Drive health', 'fail', 'Failing');
      else add('disk-health', 'health', 'Drive health', 'unknown', h ? 'Not reported by this drive' : 'Unknown');
    } else {
      const sysDisk = s.storage.disks.find((d) => d.system) || {};
      const wear = num(sysDisk.wearPct);
      if (st.predictFailure === true || s.storage.smartPredictFailure === true) add('disk-health', 'health', 'Drive health', 'fail', 'Drive is warning that it may fail');
      else if (/unhealthy|pred ?fail|bad/i.test(st.health || '')) add('disk-health', 'health', 'Drive health', 'fail', st.health);
      else if (/warning|degraded/i.test(st.health || '') || (wear != null && wear >= 90)) add('disk-health', 'health', 'Drive health', 'warn', wear != null && wear >= 90 ? 'Worn (' + wear + '% of rated life used)' : st.health);
      else if (/healthy|^ok$/i.test(st.health || '')) add('disk-health', 'health', 'Drive health', 'pass', 'Healthy' + (wear != null ? ' (' + wear + '% wear)' : ''));
      else add('disk-health', 'health', 'Drive health', 'unknown', 'Unknown');
    }
    const free = num(st.freeGB);
    const size = num(st.sizeGB);
    if (free != null && size) {
      const pct = Math.round((free / size) * 100);
      const status = free < 8 || (pct < 3 && free < 20) ? 'fail' : free < 25 || (pct < 10 && free < 60) ? 'warn' : 'pass';
      add('disk-space', 'health', 'Free disk space', status, gb(free) + ' GB free of ' + gb(size) + ' GB (' + pct + '%)');
    } else add('disk-space', 'health', 'Free disk space', 'unknown', 'Unknown');
    const type = lc(st.type);
    if (type === 'ssd' || type === 'scm') add('storage-type', 'health', 'Fast solid-state drive (SSD)', 'pass', 'Yes' + (st.name ? ' (' + st.name + ')' : ''));
    else if (type === 'hdd') add('storage-type', 'health', 'Fast solid-state drive (SSD)', 'warn', 'No, spinning hard drive' + (st.name ? ' (' + st.name + ')' : ''));
    else add('storage-type', 'health', 'Fast solid-state drive (SSD)', 'unknown', 'Unknown');
    const ram = num(s.device.ramGB);
    if (ram != null) add('memory', 'health', 'Memory (RAM)', ram >= 7.5 ? 'pass' : ram >= 3.8 ? 'warn' : 'fail', gb(Math.round(ram)) + ' GB');
    if (s.battery.present) {
      const bh = batteryHealth(s.battery);
      const cond = bh.condition || '';
      const bad = /replace now|service battery|poor|check battery/i.test(cond);
      const meh = /replace soon|service recommended|fair/i.test(cond);
      let status = 'unknown';
      if (bad || (bh.pct != null && bh.pct < 60)) status = 'fail';
      else if (meh || (bh.pct != null && bh.pct < 80)) status = 'warn';
      else if (bh.pct != null || /normal|good/i.test(cond)) status = 'pass';
      const parts = [];
      if (bh.pct != null) parts.push(bh.pct + '% of original capacity');
      if (bh.cycles != null) parts.push(bh.cycles + ' charge cycles');
      if (cond && !/normal|good/i.test(cond)) parts.push((mac ? 'macOS' : 'Windows') + ' says "' + cond + '"');
      add('battery', 'health', 'Battery', status, parts.join(', ') || 'Present');
      // The system says it needs service while it still holds most of its charge: not "worn".
      if ((bad || meh) && (status === 'warn' || status === 'fail') && (bh.pct == null || bh.pct >= 80)) out[out.length - 1].variant = 'service';
    }

    // Backups
    const b = s.backup;
    const apps = backupApps(s);
    const full = apps.filter((n) => !/google drive|dropbox|pcloud|sync\.com|synology drive/i.test(n));
    const sync = apps.filter((n) => /google drive|dropbox|pcloud|sync\.com|synology drive/i.test(n));
    if (mac) {
      const tm = b.timeMachine;
      const latest = toDate(tm.latest);
      const dests = num(tm.destinations) || 0;
      if (latest && (ref - latest) / DAY <= 14) add('backup', 'backup', 'Backups', 'pass', 'Time Machine, last backup ' + fmtDay(latest));
      // A full backup app is a backup (as when there is no Time Machine), whatever Time Machine's state.
      else if (full.length) add('backup', 'backup', 'Backups', 'pass', joinList(full) + ' installed (check it is running)' + (latest ? '; Time Machine last backed up ' + fmtDay(latest) : ''));
      else if (latest) add('backup', 'backup', 'Backups', 'warn', 'Time Machine last backed up ' + fmtDay(latest) + ' (' + ago(latest, ref) + ')');
      // macOS's privacy protection can hide the date (the check is not allowed to read it): that is
      // not "no recent backup".
      else if (dests > 0 && tm.dateUnreadable === true) add('backup', 'backup', 'Backups', 'unknown', 'Time Machine is set up; macOS did not let the check read when it last backed up');
      else if (dests > 0) add('backup', 'backup', 'Backups', 'warn', 'Time Machine set up, but no recent backup could be confirmed');
      else if (b.iCloudSignedIn || sync.length) add('backup', 'backup', 'Backups', 'warn', 'Only cloud sync (' + joinList((b.iCloudSignedIn ? ['iCloud'] : []).concat(sync)) + '), not a full backup');
      else add('backup', 'backup', 'Backups', 'fail', 'No backup found');
      // Time Machine is set up but has not backed up lately: the drive needs connecting, not setting up.
      if (out[out.length - 1].status === 'warn' && /^Time Machine/.test(out[out.length - 1].value)) out[out.length - 1].variant = 'stale';
    } else {
      if (b.fileHistoryConfigured) add('backup', 'backup', 'Backups', 'pass', 'File History set up');
      else if (b.oneDriveFolderBackup) add('backup', 'backup', 'Backups', 'pass', 'OneDrive backs up Desktop/Documents');
      else if (full.length) add('backup', 'backup', 'Backups', 'pass', joinList(full) + ' installed (check it is running)');
      else if (b.oneDriveSignedIn || sync.length) add('backup', 'backup', 'Backups', 'warn', 'Only cloud sync (' + joinList((b.oneDriveSignedIn ? ['OneDrive'] : []).concat(sync)) + '); Desktop/Documents not backed up');
      else add('backup', 'backup', 'Backups', 'fail', 'No backup found');
    }
    return out;
  }

  function score(list) {
    if (!list) return null;
    let got = 0;
    let max = 0;
    const counts = { pass: 0, warn: 0, fail: 0, info: 0, unknown: 0 };
    list.forEach((c) => {
      counts[c.status] = (counts[c.status] || 0) + 1;
      if (c.status !== 'pass' && c.status !== 'warn' && c.status !== 'fail') return;
      if (UNSCORED[c.id]) return;
      const w = WEIGHTS[c.id] || 1;
      max += w;
      got += c.status === 'pass' ? w : c.status === 'warn' ? w / 2 : 0;
    });
    const caps = [];
    list.forEach((c) => {
      const hit = (CAPS[c.id] || {})[c.id === 'os-support' ? c.level : c.status];
      // A check's own words (hold) when it has them: they fit its kind of problem.
      if (hit && !c.nocap && (c.status === 'warn' || c.status === 'fail')) caps.push({ cap: hit[0], text: c.hold || hit[1] });
    });
    caps.sort((a, b) => a.cap - b.cap);
    let pct = max ? Math.round((got / max) * 100) : null;
    // The lowest limit applies, and each further serious problem takes 5 more off it.
    if (pct != null && caps.length) pct = Math.min(pct, Math.max(0, caps[0].cap - 5 * (caps.length - 1)));
    const grade = pct == null ? '-' : pct >= 90 ? 'A' : pct >= 80 ? 'B' : pct >= 65 ? 'C' : pct >= 50 ? 'D' : 'F';
    return Object.assign({ pct, grade, issues: counts.warn + counts.fail, holds: caps.map((x) => x.text).filter(Boolean) }, counts);
  }

  // ------------------------------------------------------------------ diff

  function appKey(a) { return lc(a.name).replace(/\s*\(.*?\)\s*/g, ' ').replace(/\s+/g, ' ').trim(); }
  // Name without version numbers, for matching renamed installs (e.g. "WinRAR 6.02" -> "WinRAR 7.13").
  function baseName(name) {
    return String(name || '').replace(/\s*\(.*?\)\s*/g, ' ').replace(/\b(version\s+)?v?\d+(\.\d+)+\b/ig, ' ')
      .replace(/\s+\d+\s*$/, ' ').replace(/\s+-\s*$/, ' ').replace(/\s+/g, ' ').trim();
  }
  function vendor(m) {
    const v = String(m || '').trim();
    const known = [[/^dell/i, 'Dell'], [/hewlett|^hp\b/i, 'HP'], [/lenovo/i, 'Lenovo'], [/asus/i, 'ASUS'], [/^acer/i, 'Acer'],
      [/micro-star|^msi\b/i, 'MSI'], [/^microsoft/i, 'Microsoft'], [/samsung/i, 'Samsung'], [/toshiba/i, 'Toshiba'], [/gigabyte/i, 'Gigabyte']];
    for (const [re, name] of known) if (re.test(v)) return name;
    if (/system manufacturer|to be filled|default string|^o\.?e\.?m/i.test(v)) return '';
    return v.replace(/,?\s+(inc\.?|corporation|corp\.?|co\.,? ?ltd\.?|ltd\.?|llc)$/i, '').trim();
  }

  // ------------------------------------------------------- update log

  function updText(v, max) {
    max = max || 300;
    if (typeof v !== 'string' && !(typeof v === 'number' && Number.isFinite(v))) return '';
    // Control characters, invisible and direction-changing characters become spaces.
    return String(v).slice(0, max * 4).replace(/[\u0000-\u001f\u007f-\u009f\u00ad\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]/g, ' ')
      .replace(/\s+/g, ' ').trim().slice(0, max).trim();
  }
  const alnum = (s) => lc(s).replace(/[^a-z0-9]+/g, '');
  // Whether two programs are the same: an installed one, one from the update log (with its winget
  // or Homebrew id), or one from winget's list. Names are compared without "(64-bit)" and version
  // numbers, and a Homebrew name such as google-chrome matches Google Chrome.
  function sameProgram(a, p) {
    if (!a || !p || !a.name || !p.name) return false;
    const k = appKey(a);
    if (k && k === appKey(p)) return true;
    const b = lc(baseName(a.name));
    if (b.length >= 3 && b === lc(baseName(p.name))) return true;
    const n = alnum(a.name);
    if (n.length >= 3 && (n === alnum(p.name) || (p.id && n === alnum(p.id)))) return true;
    return !!(a.id && p.id && lc(a.id) === lc(p.id));
  }
  // Error codes (hex, or winget's negative decimals) that mean the internet could not be reached.
  const OFFLINE_CODES = /^(8024402c|80072ee7|80072efd|80072ee2|80072efe|80072f8f|80240438|80244007|80244010|80244016|80244017|8024401b|8024401c|80244022|8024402f)$/;
  function offlineCode(tok) {
    const n = /^0x/i.test(tok) ? parseInt(tok, 16) : Number(tok) >>> 0;
    return OFFLINE_CODES.test(n.toString(16));
  }
  // ---------------------------------------------------------------- device

  // The computer's name for people ("Dell Inspiron 15", "MacBook Air (2020)") and its model id.
  function deviceSummary(s, ref) {
    const os = osInfo(s, ref);
    const mk = vendor(s.device.manufacturer);
    const md = String(s.device.model || '').trim();
    const name = s.isMac ? os.upgrade.model.name : (mk && lc(md).indexOf(lc(mk)) !== 0 ? mk + ' ' + md : md || mk).trim() || 'PC';
    return { name, modelId: s.device.modelId || '' };
  }

  // ------------------------------------------------------------- report model
  // Everything the QAC apps show about one computer, as plain data in personal wording ("your
  // computer"). The Windows app gets
  // the identical structure from apps/windows/QacEngine.ps1 (Get-QacReportModel); the Mac app runs
  // this function in JavaScriptCore. Documented in apps/shared/MODEL.md.
  // checks: [{ at, scan }] oldest first (the scan JSON as saved by the collectors);
  // updates: the update runs ([run, ...] or { runs: [...] }), oldest first.

  // The headline, by grade (great for A, good for B, else the condition) and, for A and B, whether
  // anything is left to do.
  const QAC_HEADLINE = {
    great: 'Your computer is in great shape', greatLeft: 'Your computer is in great shape: a few things can make it even better',
    good: 'Your computer is in good shape', goodLeft: 'Your computer is in good shape: a few things can make it better',
    fair: 'Your computer is in fair shape: a few things need attention', poor: 'Your computer has some important problems',
    // With one thing left to do.
    greatOne: 'Your computer is in great shape: one thing can make it even better', goodOne: 'Your computer is in good shape: one thing can make it better',
    fairOne: 'Your computer is in fair shape: one thing needs attention', poorOne: 'Your computer has an important problem'
  };
  const QAC_BAD = (st) => st === 'warn' || st === 'fail';
  // The QAC model's words for a check come from KB.qacProblems (heading) and KB.qacActions (what to
  // do). An entry is found under "id/variant" when the check has a variant (a kind of problem with
  // its own words), else under its id. It is text, or an object keyed by platform (windows, mac,
  // and macOld for macOS 10.13 and older, which have no Software Update settings) and/or by status
  // (fail, warn). where = { mac, old }.
  // k.words, when set, names words that fit better than the variant's (the variant stays what the pages
  // read): "id/words" first, when they have words for this platform.
  function qacText(table, k, where) {
    if (k.words && table[k.id + '/' + k.words] != null) {
      const w = qacText(table, { id: k.id + '/' + k.words, status: k.status }, where);
      if (w) return w;
    }
    let e = k.variant && table[k.id + '/' + k.variant] != null ? table[k.id + '/' + k.variant] : table[k.id];
    for (let i = 0; i < 4 && e && typeof e === 'object'; i++) {
      e = where.mac && where.old && e.macOld != null ? e.macOld : where.mac && e.mac != null ? e.mac : !where.mac && e.windows != null ? e.windows : e[k.status];
    }
    return typeof e === 'string' ? e : '';
  }
  function qacWhere(s) {
    const key = s.isMac ? macKey(s.os.version) : '';
    return { mac: !!s.isMac, old: !!key && cmpVer(key, '10.14') < 0 };
  }
  // A check's heading: when it is not fine, what is wrong, else its name.
  const qacTitle = (k, where) => (QAC_BAD(k.status) && qacText(KB.qacProblems, k, where)) || k.title;
  const qacAction = (k, where) => (QAC_BAD(k.status) ? qacText(KB.qacActions, k, where) : '');
  // What was found, in the people's words (k.plain when it differs from value). Under a problem
  // heading a leading "Yes"/"No" (the answer to the check's name) would read as denying it. Only
  // a bare answer word ("No", "No: ...", "No, ...") goes; "No backup found" keeps its "No".
  function qacDetail(k) {
    let v = String(k.plain != null ? k.plain : k.value || '');
    const m = QAC_BAD(k.status) ? v.match(/^(yes|no)(?:[:,]\s*|$)/i) : null;
    if (m) {
      v = v.slice(m[0].length);
      v = v.charAt(0).toUpperCase() + v.slice(1);
    }
    return v;
  }
  // variant: the kind of problem (KB "id/variant"), for the pages' own words; '' when none.
  const qacItem = (k, where) => ({ id: k.id, status: k.status, title: qacTitle(k, where), detail: qacDetail(k), explain: KB.checkHelp[k.id] || '', action: qacAction(k, where), variant: k.variant || '' });

  function qacTime(v) { const d = toDate(v); return d ? d.getTime() : null; }
  function qacRunTime(r) { return qacTime(r.finishedAt) || qacTime(r.startedAt) || 0; }
  function qacRuns(updates) {
    const list = Array.isArray(updates) ? updates : obj(updates).runs;
    return arr(list).filter((r) => r && typeof r === 'object' && !Array.isArray(r) && r.dryRun !== true);
  }
  // Programs the person chose to leave alone: "ignore" done, until a later run does something else with it.
  function qacIgnored(runs, upTo) {
    const out = [];
    runs.filter((r) => (qacTime(r.startedAt) || 0) <= upTo).forEach((r) => arr(r.programs).forEach((p) => {
      if (!p || !p.name) return;
      const item = { name: String(p.name), id: p.id ? String(p.id) : '' };
      const at = out.findIndex((q) => sameProgram(q, item));
      if (p.action === 'ignore') { if (p.result === 'done' && at < 0) out.push(item); return; }
      if (p.result === 'skipped') return;
      if (at >= 0) out.splice(at, 1);
    }));
    return out;
  }
  // A step that found nothing to do (already up to date, nothing installed): not an update. The same
  // words as the Windows updater's (UpdateCore.ps1 NoopPattern) and more.
  const QAC_NOOP = /^bypassed\b|already (up to date|there|on the newest)|no (office )?change was needed|found no (\w+ )*updates|found nothing|nothing to (do|install|download)|had started no update|no install(ation)? was started|^no updates|none were/i;
  const QAC_STEP = { 'restore-point': 'a restore point', winget: 'programs', office: 'Microsoft Office', 'windows-updates': 'Windows updates', drivers: 'drivers', win11: 'Windows 11', 'macos-updates': 'macOS updates', 'app-store': 'App Store apps', homebrew: 'Homebrew' };
  // What an update run did, in a few plain lines: { summary, updated: [text], failed: n }.
  function qacRunLines(run) {
    const lines = [];
    let updated = 0;
    let removed = 0;
    let failed = 0;
    arr(run.programs).forEach((p) => {
      if (!p || !p.name) return;
      if (p.action === 'update' && p.result === 'done') { updated += 1; lines.push('Updated ' + p.name); }
      else if (p.action === 'remove' && p.result === 'done') { removed += 1; lines.push('Removed ' + p.name); }
      else if (p.result === 'failed' && p.action !== 'ignore') failed += 1;
    });
    const steps = [];
    arr(run.steps).forEach((st) => {
      if (!st || !QAC_STEP[st.key] || st.state !== 'done') return;
      const noop = QAC_NOOP.test(String(st.message || ''));
      if (st.key === 'restore-point') lines.push('Made a restore point');
      else if (st.key === 'windows-updates' || st.key === 'macos-updates' || st.key === 'win11') {
        if (!noop && !/nothing/i.test(String(st.message || ''))) { steps.push(st.key === 'macos-updates' ? 'macOS' : st.key === 'win11' ? 'Windows 11' : 'Windows'); lines.push('Installed ' + QAC_STEP[st.key]); }
      } else if ((st.key === 'office' || st.key === 'drivers') && !noop) lines.push('Updated ' + QAC_STEP[st.key]);
      else if (st.key === 'homebrew' && /^Installed /.test(String(st.message || ''))) lines.push('Installed Homebrew');
    });
    const parts = [];
    if (updated) parts.push('updated ' + plural(updated, 'program'));
    if (removed) parts.push('removed ' + plural(removed, 'program'));
    steps.forEach((x) => parts.push('installed ' + x + ' updates'));
    const text = parts.join(', ');
    // No restore point, so nothing else ran.
    if (!text && arr(run.steps).some((st) => st && st.key === 'restore-point' && st.state === 'failed')) return { summary: 'Nothing was updated: no restore point could be made', updated: lines, failed: 1 };
    return { summary: (text ? text.charAt(0).toUpperCase() + text.slice(1) : 'Ran the updater') + (failed ? ' (' + plural(failed, 'thing') + ' could not be finished)' : ''), updated: lines, failed };
  }

  function reportModel(checksIn, updatesIn, opts) {
    opts = obj(opts);
    const runs = qacRuns(updatesIn).slice().sort((a, b) => qacRunTime(a) - qacRunTime(b));
    const list = arr(checksIn).filter((c) => c && c.scan && typeof c.scan === 'object' && qacTime(c.at) != null);
    list.sort((a, b) => qacTime(a.at) - qacTime(b.at));
    const done = list.map((c) => {
      const s = prepare(c.scan);
      const t = qacTime(c.at);
      const ref = toDate(s.collectedAt) || toDate(c.at);
      s.ignored = qacIgnored(runs, t);
      const cks = checks(s, ref);
      return { at: c.at, t, s, ref, cks, sc: score(cks) };
    });
    const history = [];
    done.forEach((c, i) => {
      const prevT = i ? done[i - 1].t : null;
      const between = i ? runs.filter((r) => qacRunTime(r) > prevT && qacRunTime(r) <= c.t) : [];
      const bad = c.cks.filter((k) => QAC_BAD(k.status)).length;
      history.push({ kind: 'check', at: c.at, score: c.sc.pct, grade: c.sc.grade, summary: (bad ? plural(bad, 'thing') + ' to look at' : 'Nothing to look at') + (between.length ? ' (after an update)' : ''), t: c.t, rank: 0 });
    });
    runs.forEach((r) => {
      const at = r.finishedAt || r.startedAt;
      history.push({ kind: 'update', at, summary: qacRunLines(r).summary, t: qacRunTime(r), rank: 1 });
    });
    history.forEach((h, i) => { h.i = i; });
    history.sort((a, b) => b.t - a.t || a.rank - b.rank || a.i - b.i);
    const hist = history.map((h) => (h.kind === 'check' ? { kind: 'check', at: h.at, score: h.score, grade: h.grade, summary: h.summary } : { kind: 'update', at: h.at, summary: h.summary }));
    if (!done.length) return { version: 1, platform: '', score: null, grade: '', headline: 'No check yet', condition: '', heldDownBy: [], lastChecked: null, computer: null, counts: null, attention: [], optional: [], sections: [], programs: null, changes: null, history: hist };

    const cur = done[done.length - 1];
    const prev = done.length > 1 ? done[done.length - 2] : null;
    const s = cur.s;
    const t = { two: false, left: cur.cks.filter((k) => QAC_BAD(k.status)).length };
    const g = cur.sc.grade;
    // The condition (its headline and the word beside the score) follows the grade: A or B good,
    // C fair, D or F poor. Without a score, fair while something is left to do.
    const condition = g === 'A' || g === 'B' ? 'good' : g === 'C' ? 'fair' : g === 'D' || g === 'F' ? 'poor' : t.left ? 'fair' : 'good';
    const headKey = (condition === 'good' ? (g === 'A' ? 'great' : 'good') + (t.left > 1 ? 'Left' : '') : condition) + (t.left === 1 ? 'One' : '');
    const os = osInfo(s, cur.ref);
    const dev = deviceSummary(s, cur.ref);
    const where = qacWhere(s);
    const order = cur.cks.map((k, i) => ({ k, i })).filter((x) => QAC_BAD(x.k.status))
      .sort((a, b) => (a.k.status === b.k.status ? 0 : a.k.status === 'fail' ? -1 : 1) || (WEIGHTS[b.k.id] || 1) - (WEIGHTS[a.k.id] || 1) || a.i - b.i);
    const attention = order.map((x) => qacItem(x.k, where));
    // Extra steps that can be taken but are not expected (and not scored): encryption that is off or paused.
    const optional = cur.cks.filter((k) => UNSCORED[k.id] && k.status === 'info' && (/^off$/i.test(k.value) || k.variant === 'suspended'))
      .map((k) => ({ id: k.id, title: k.title, detail: qacDetail(k), explain: KB.checkHelp[k.id] || '', action: qacText(KB.qacActions, k, where) }));
    const sections = [];
    AREAS.forEach((a) => {
      const items = cur.cks.filter((k) => k.area === a[0]).map((k) => qacItem(k, where));
      if (items.length) sections.push({ key: a[0], title: a[1], items });
    });
    const review = appReview(s);
    const programs = {
      total: s.software.apps.filter((a) => !isSystemApp(a)).length,
      flagged: review.map((x) => ({ name: x.name, version: x.version, kind: x.kind, verdict: x.verdict, why: x.why })),
      leftAlone: s.ignored.map((x) => x.name)
    };
    let changes = null;
    if (prev) {
      const between = runs.filter((r) => qacRunTime(r) > prev.t && qacRunTime(r) <= cur.t);
      const was = {};
      prev.cks.forEach((k) => { was[k.id] = k; });
      const now = {};
      cur.cks.forEach((k) => { now[k.id] = k; });
      const updated = [];
      between.forEach((r) => qacRunLines(r).updated.forEach((x) => updated.push(x)));
      // Every change that moves the score is named, in one list each:
      // fixed: a problem that is now fine. Not one that is fine only because the person chose "Ignore"
      // (leftAlone: it is still there without that choice), and not a browser whose only problem was
      // an update that this check could not look for (notCounted).
      const bare = s.ignored.length ? checks(Object.assign({}, s, { ignored: [] }), cur.ref) : cur.cks;
      const still = {};
      bare.forEach((k) => { if (QAC_BAD(k.status)) still[k.id] = true; });
      const scored = (k) => !UNSCORED[k.id] && (k.status === 'pass' || QAC_BAD(k.status));
      // The same browsers at the same versions, but their update could not be looked for this time.
      const unsure = (k) => k.id === 'browsers' && was[k.id].updOnly && now[k.id].unsure && String(was[k.id].value).split(' (update available)').join('') === now[k.id].value;
      const toPass = prev.cks.filter((k) => QAC_BAD(k.status) && now[k.id] && now[k.id].status === 'pass');
      // A worse or better kind of the same problem (warn to fail, or a lower or higher score limit).
      const limit = (k) => { const h = (CAPS[k.id] || {})[k.id === 'os-support' ? k.level : k.status]; return h && !k.nocap ? h[0] : 101; };
      const rank = (k) => (k.status === 'fail' ? 2 : 1);
      const moved = cur.cks.filter((k) => QAC_BAD(k.status) && was[k.id] && QAC_BAD(was[k.id].status));
      changes = {
        from: prev.at, afterUpdate: between.length > 0,
        scoreBefore: prev.sc.pct, scoreAfter: cur.sc.pct, gradeBefore: prev.sc.grade, gradeAfter: cur.sc.grade,
        fixed: toPass.filter((k) => !still[k.id] && !unsure(k)).map((k) => k.title),
        // Anything that is a problem now and was not one before (fine, a note, unknown or not checked),
        // under the same heading as in "what needs attention": the check's name says what is wanted.
        newProblems: cur.cks.filter((k) => QAC_BAD(k.status) && !(was[k.id] && QAC_BAD(was[k.id].status))).map((k) => qacTitle(k, where)),
        worse: moved.filter((k) => rank(k) > rank(was[k.id]) || (rank(k) === rank(was[k.id]) && limit(k) < limit(was[k.id]))).map((k) => qacTitle(k, where)),
        better: moved.filter((k) => rank(k) < rank(was[k.id]) || (rank(k) === rank(was[k.id]) && limit(k) > limit(was[k.id]))).map((k) => qacTitle(k, where)),
        leftAlone: toPass.filter((k) => still[k.id]).map((k) => k.title),
        // Counted in the score before (fine or a problem), not this time: unknown, only a note now (info),
        // or not part of this check; and a browser whose update could not be looked for.
        notCounted: prev.cks.filter((k) => scored(k) && !(now[k.id] && scored(now[k.id]))).map((k) => k.title)
          .concat(toPass.filter((k) => !still[k.id] && unsure(k)).map((k) => k.title)),
        // Not counted before (unknown, a note, or not part of that check), and fine this time.
        nowCounted: cur.cks.filter((k) => k.status === 'pass' && !UNSCORED[k.id] && !(was[k.id] && scored(was[k.id]))).map((k) => k.title),
        stillOpen: t.left,
        updated
      };
    }
    return {
      version: 1, platform: s.isMac ? 'mac' : 'windows',
      score: cur.sc.pct, grade: g, headline: QAC_HEADLINE[headKey], condition,
      heldDownBy: cur.sc.holds, lastChecked: cur.at,
      computer: { name: dev.name, model: dev.modelId, os: os.label },
      counts: { pass: cur.sc.pass, warn: cur.sc.warn, fail: cur.sc.fail, info: cur.sc.info, unknown: cur.sc.unknown },
      attention, optional, sections, programs, changes, history: hist
    };
  }

  return {
    reportModel, prepare, checks, score, osInfo, appReview, adminReview, addonReview, searchReview, safeIcon,
    win11Eligibility, cpuWin11, fmtDay
  };
}));
