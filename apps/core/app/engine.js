/*
 * Computer Check-Up Kit - assessment engine.
 *
 * Turns collector JSON ("snapshots") into check results, a before/after list of
 * changes, and plain-English recommendations. Pure functions, no DOM: runs in
 * the browser (window.CheckupEngine) and in Node (require('./engine.js')).
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory(require('./kb.js'));
  else root.CheckupEngine = factory(root.CheckupKB);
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

  // Dates are shown as they were on the computer's own clock: the clock of the browser showing
  // the report, which is the computer itself or the technician's next to it. Scans save times in
  // UTC, so a check-up at 9 PM must not be dated the next day. A date alone ("2026-08-12") is
  // that day wherever it is read.
  function toDate(s) {
    if (!s) return null;
    let d = s;
    if (!(s instanceof Date)) {
      const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(s));
      d = m ? new Date(+m[1], +m[2] - 1, +m[3]) : new Date(s);
    }
    return isNaN(d.getTime()) ? null : d;
  }
  // The day, as YYYY-MM-DD, on the computer's clock.
  function localDay(s) {
    const d = toDate(s);
    return d ? d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0') : '';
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
  function fmtLongDay(d) {
    d = toDate(d);
    return d ? MONTHS[d.getMonth()] + ' ' + d.getDate() + ', ' + d.getFullYear() : '';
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
    s.ignored = []; // set by analyze() from the update step's log only, never from a scan file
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
  function remoteTools(s) { return findDefs(s, KB.remoteTools); }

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
  // Programs the owner chose to leave as they are ("Ignore" in the update window).
  function isIgnored(s, x) { return arr(s.ignored).some((i) => sameProgram(x, i)); }

  function backupApps(s) {
    const names = s.software.apps.map((a) => a.name);
    return KB.backupApps.map((re) => anyMatch(names, re)).filter(Boolean);
  }

  // ---------------------------------------------------------- program review

  // A program's icon as the collector recorded it: only a PNG data URI is accepted, so a
  // tampered file can't put anything else into the report.
  const ICON_RX = /^data:image\/png;base64,[A-Za-z0-9+/]+={0,2}$/;
  function safeIcon(v) { return typeof v === 'string' && v.length < 40000 && ICON_RX.test(v) ? v : null; }
  // The icon of the installed app that is this web browser, if the collector found one.
  function browserIcon(s, b) {
    if (b.icon) return b.icon;
    const keys = [lc(b.name), lc(b.short)];
    const a = s.software.apps.find((x) => {
      const n = lc(x.name);
      return safeIcon(x.icon) && !/webview|update/.test(n) && keys.some((k) => n === k || n.indexOf(k + ' ') === 0);
    });
    return a ? safeIcon(a.icon) : null;
  }
  // Apple's own apps, and this kit's own QAC Mac Guardian (updated from the USB stick; its signature is
  // not a known developer's, so it would otherwise be listed as an unusual program).
  function isSystemApp(a) {
    return /^com\.apple\./.test(a.bundleId || '') || a.signer === 'Apple' || (a.bundleId === 'com.qac.macupdater' && (a.name === 'QAC Mac Guardian' || a.name === 'QAC Mac Updater'));
  }

  // Every program worth a second look: known unwanted programs, remote-control apps, outdated
  // ones, programs matching KB.appFlags, and programs whose maker is unknown (no publisher on
  // Windows; not signed by a known developer on a Mac). Each item:
  // { name, version, icon, kind: pup|remote|old|flag|unknown, verdict: remove|ask|update, why }.
  function appReview(s) {
    const items = [];
    const taken = new Set();
    const apps = s.software.apps;
    const push = (a, name, kind, verdict, why) => {
      const key = lc(a ? a.name : name);
      if (taken.has(key)) return;
      taken.add(key);
      items.push({ name: a ? a.name : name, version: a && a.version ? String(a.version) : '', icon: safeIcon(a && a.icon), kind, verdict, why });
    };
    const appFor = (re) => { const rx = new RegExp(re, 'i'); return apps.find((a) => rx.test(a.name)); };
    const names = allNames(s);
    KB.pups.forEach((d) => { if (anyMatch(names, d[1])) push(appFor(d[1]), d[0], 'pup', 'remove', 'slows the computer down, shows ads or pushes paid upgrades'); });
    KB.remoteTools.forEach((d) => { if (anyMatch(names, d[1])) push(appFor(d[1]), d[0], 'remote', 'ask', 'lets someone control the computer from far away. Scammers use these'); });
    oldSoftware(s).forEach((o) => {
      const def = KB.oldSoftware.find((d) => d.name === o.name);
      push(apps.find((a) => a.name === o.app) || null, o.name, 'old', def && def.update ? 'update' : 'remove', o.why);
    });
    const flags = KB.appFlags.map((d) => ({ rx: new RegExp(d[1], 'i'), verdict: d[2], why: d[3] }));
    apps.forEach((a) => {
      if (isSystemApp(a)) return;
      const f = flags.find((x) => x.rx.test(a.name));
      if (f) push(a, a.name, 'flag', f.verdict, f.why);
      else if (s.isMac && a.signer === 'unsigned') push(a, a.name, 'unknown', 'ask', 'not signed by a known developer, so the Mac cannot check who made it');
      else if (s.isMac && a.signer === 'Developer build') push(a, a.name, 'unknown', 'ask', 'a test version, not a normal release');
      else if (!s.isMac && !String(a.publisher || '').trim() && !/^microsoft\b/i.test(a.name)) push(a, a.name, 'unknown', 'ask', 'no maker is listed, so it is not clear where it came from');
    });
    return items.filter((x) => !isIgnored(s, x));
  }
  const isUnwanted = (x) => x.kind === 'pup' || (x.kind === 'flag' && x.verdict === 'remove');
  const isUnusual = (x) => x.kind === 'unknown' || (x.kind === 'flag' && x.verdict === 'ask');

  // The review for the report: what is flagged now and, after a visit, what was removed or
  // updated since the first check. state: now (single check) | still | new | removed | updated.
  function programReview(pre, post) {
    const s = post || pre;
    const now = appReview(s);
    const before = pre && post ? appReview(pre) : null;
    const key = (n) => lc(baseName(n));
    const list = now.map((x) => Object.assign({}, x, {
      state: !before ? 'now' : before.some((b) => key(b.name) === key(x.name)) ? 'still' : 'new'
    }));
    if (before) {
      before.forEach((b) => {
        if (now.some((x) => key(x.name) === key(b.name))) return;
        const kept = s.software.apps.find((a) => key(a.name) === key(b.name));
        list.push(Object.assign({}, b, { state: kept && b.verdict === 'update' ? 'updated' : 'removed' }));
      });
    }
    // Browser add-ons worth a second look, matched by browser, account, profile and add-on id.
    const nowA = addonReview(s);
    const beforeA = pre && post ? addonReview(pre) : null;
    nowA.forEach((x) => {
      const was = beforeA && beforeA.find((b) => b.key === x.key);
      list.push(Object.assign({}, x, { state: !beforeA ? 'now' : !was ? 'new' : x.off && !was.off ? 'off' : 'still' }));
    });
    if (beforeA) beforeA.forEach((b) => { if (!nowA.some((x) => x.key === b.key)) list.push(Object.assign({}, b, { state: 'removed' })); });
    const addons = s.software.extensions.length || s.software.browserProfiles.length ? realAddons(s).length : null;
    return { list, total: s.software.apps.filter((a) => !isSystemApp(a)).length, addons };
  }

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
  // Programs with newer versions, when the check-up could ask: from winget (Windows), or on a Mac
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
  // A row's text with the check's detail after it, as a sentence.
  const withDetail = (text, detail) => (detail ? text + '. ' + detail.charAt(0).toUpperCase() + detail.slice(1) + (/[.!?]$/.test(detail) ? '' : '.') : text);
  // How to update a Mac's programs: Homebrew's with brew upgrade; every other app from inside the
  // app, the App Store or its maker.
  function macUpdateSteps(list) {
    const brew = list.filter((x) => x.kind !== 'app');
    const apps = list.filter((x) => x.kind === 'app');
    const steps = [];
    if (brew.length) {
      steps.push((apps.length ? joinList(brew.map((x) => x.name), 6) + (brew.length === 1 ? ' was' : ' were') : 'These programs were') +
        ' installed with Homebrew, a tool for installing programs. I can update ' + (brew.length === 1 && apps.length ? 'it' : 'them') + ' for you, or: open Terminal, type brew upgrade and press Enter.');
    }
    if (apps.length) {
      steps.push((apps.length === 1 ? 'Open ' + apps[0].name + ' and choose' : 'Open ' + joinList(apps.map((x) => x.name), 6) + ' one at a time, and in each choose') +
        ' Check for Updates (in the app\'s own menu next to the Apple menu, or under Help).');
      steps.push('An app without that option is updated in the App Store (Updates), or by downloading the newest version from its maker\'s website.');
    }
    return steps;
  }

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

  function win11Eligibility(s) {
    const blockers = [];
    const fixable = [];
    const notes = [];
    let windowsSays = null;
    const tpm = s.security.tpm;
    const cpu = cpuWin11(s.device.cpu);
    const tpm2 = tpm.present === true && /^2/.test(String(tpm.version || ''));
    const noTpm = tpm.present === false && cpu === true ? TPM_OFF_TEXT : 'no TPM 2.0 security chip';
    const ind = s.win11.indicators.filter((i) => i && (i.upgEx || i.redReason));
    if (ind.length) {
      const latest = ind.slice().sort((a, b) => indicatorRank(a.key) - indicatorRank(b.key) || String(a.key).localeCompare(String(b.key))).pop();
      if (/red/i.test(latest.upgEx)) windowsSays = 'red';
      else if (/green|yellow/i.test(latest.upgEx)) windowsSays = 'green';
      String(latest.redReason || '').split(/[\s,;]+/).filter((r) => r && lc(r) !== 'none').forEach((r) => {
        let text = RED_REASONS[lc(r)] || r;
        // A reason this check-up's own findings rule out is from an older run of Windows' check.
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
      case 'yes': return sp.newer ? 'newer than this kit knows (assumed supported)' : (sp.text ? 'supported until ' + sp.text : 'supported');
      case 'ending': return 'support ends ' + sp.text;
      case 'esu': return 'main support ended ' + sp.text + '; getting extended updates until ' + sp.esuText;
      case 'no': return 'support ended ' + sp.text;
      default: return 'support status unknown';
    }
  }

  // ------------------------------------------------------- how up to date

  // The newest system any computer of this kind runs today.
  function newestSystem(platform) {
    return platform === 'macos' ? macShort(KB.macCurrent) : KB.winLatest.product + ' ' + KB.winLatest.version;
  }

  // The newest system this computer can run: { name, at (already on it), isNewest (it is the
  // newest for any computer), support } or null when the kit can't tell.
  function osCeiling(s, os, ref) {
    const up = os.upgrade || {};
    if (!up.known) return null;
    if (s.isMac) {
      const st = up.atNewest ? os.support : up.targetSupport || { state: 'unknown', text: '' };
      return { name: up.targetName, at: !!up.atNewest, isNewest: cmpVer(up.target, KB.macCurrent) >= 0, support: st };
    }
    if (up.elig) {
      if (up.possible) return { name: newestSystem('windows'), at: false, isNewest: true, support: { state: 'yes', text: '' } };
      if (up.elig.verdict !== 'no') return null;
      // Can't run Windows 11: the last Windows 10 is as far as it goes.
      const last = KB.windows.filter((r) => r.product === 'Windows 10').sort((a, b) => b.build - a.build)[0];
      const at = os.rel.product === 'Windows 10' && os.edition.build >= last.build;
      return { name: last.product + ' ' + last.version, at, isNewest: false, support: at ? os.support : supportState(last.end, ref) };
    }
    return { name: up.atNewest ? os.label : up.target, at: !!up.atNewest, isNewest: true, support: up.atNewest ? os.support : { state: 'yes', text: '' } };
  }

  // For the report's "Is it up to date?" part: the system and updates at the first check and
  // now, the newest system this computer can run and the newest any computer runs, the web
  // browsers, and two plain answers: furthest (was everything updated as far as this computer
  // allows?) and modern (is that as current as a new computer?).
  function updateReview(m) {
    const s = m.latest;
    const first = m.pre && m.post ? m.pre : null;
    const mac = s.isMac;
    const ceil = osCeiling(s, m.os, m.ref);
    const newest = newestSystem(m.platform);
    const pending = (x) => (x.updates.scanned === true ? x.updates.pending.length : null);
    const snap = (x, os) => ({ label: os.label, support: supportText(os), supportState: os.support.state, date: fmtDay(x.collectedAt),
      pending: pending(x), last: fmtDay(x.updates.lastInstalled), restart: x.updates.rebootPending === true });
    const refFirst = first ? toDate(first.collectedAt) || m.ref : null;
    const bNow = browserReview(s, m.ref, m.os);
    const bFirst = first ? browserReview(first, refFirst, m.osPre) : [];
    const browsers = bNow.map((b) => {
      const was = bFirst.find((x) => x.name === b.name);
      return { name: b.name, short: b.short, icon: browserIcon(s, b), before: was ? was.version : null, beforeState: was ? was.state : null, now: b.version, state: b.state, note: b.note, esr: !!b.esr };
    });
    bFirst.forEach((x) => {
      if (!bNow.some((b) => b.name === x.name)) browsers.push({ name: x.name, short: x.short, icon: browserIcon(first, x), before: x.version, beforeState: x.state, now: null, state: 'removed', note: '', esr: !!x.esr });
    });

    const left = [];
    if (ceil && !ceil.at) left.push(mac ? 'the Mac can be upgraded to ' + ceil.name : m.os.upgrade.elig ? 'it can be upgraded to Windows 11 for free' : 'it can be updated to ' + ceil.name);
    const pn = pending(s);
    if (pn) left.push(plural(pn, 'update') + (pn === 1 ? ' is' : ' are') + ' still waiting to install');
    if (!mac && s.updates.rebootPending === true) left.push('a restart is needed to finish installing updates');
    const oldB = browsers.filter((b) => b.state === 'old' || b.state === 'update');
    if (oldB.length) left.push(joinList(oldB.map((b) => b.short)) + (oldB.length === 1 ? ' is' : ' are') + ' out of date');
    const oldApps = oldSoftware(s).filter((o) => { const d = KB.oldSoftware.find((x) => x.name === o.name); return d && d.update; });
    if (oldApps.length) left.push(joinList(oldApps.map((o) => o.app)) + ' can be updated');
    // Programs winget or Homebrew has a newer version of, not counting those named above.
    const au = appUpdateReview(s);
    const more = au && au.checked ? au.list.filter((x) => !bNow.some((b) => isBrowserEntry(b, x)) && !oldApps.some((o) => lc(o.app) === lc(x.name))) : [];
    if (more.length) left.push(plural(more.length, (oldApps.length || oldB.length ? 'other ' : '') + 'program') + (more.length === 1 ? ' has' : ' have') + ' a newer version');
    const furthest = left.length ? 'no' : ceil ? 'yes' : 'unknown';

    let modern = 'unknown';
    if (ceil) modern = !ceil.isNewest ? 'no' : ceil.at ? 'yes' : 'not-yet';
    const kind = mac ? 'Mac' : 'PC';
    let ceilSupport = '';
    if (ceil) {
      const st = ceil.support;
      if (st.state === 'no') ceilSupport = ', which no longer gets security fixes';
      else if (st.state === 'esu') ceilSupport = ', which only gets extended security updates, until ' + st.esuText;
      else if (st.text) ceilSupport = ', which gets security fixes until ' + st.text.replace(/ \(expected\)$/, '') + (/expected/.test(st.text) ? ' (expected)' : '');
    }
    const texts = {
      furthest: furthest === 'yes' ? 'Yes. Everything that can be updated on this computer is up to date' + (pn == null ? ' (waiting updates were not checked)' : '') + '.'
        : furthest === 'no' ? 'Not yet: ' + joinList(left, 9) + '.'
          : 'Could not tell: this computer model is not in the kit\'s list.',
      modern: modern === 'yes' ? 'Yes. It runs ' + newest + ', the newest system for any ' + kind + '.'
        : modern === 'not-yet' ? 'Not yet, but it can be: this ' + kind + ' can run ' + newest + ', the newest system, once it is upgraded.'
          : modern === 'no' ? 'No. New ' + kind + 's run ' + newest + ', but the newest this computer can run is ' + ceil.name + ceilSupport + '.'
            : 'Could not tell which systems this computer can run.'
    };
    return {
      first: first ? snap(first, m.osPre) : null,
      now: snap(s, m.os),
      ceiling: ceil ? { name: ceil.name, at: ceil.at, isNewest: ceil.isNewest, supportState: ceil.support.state, support: supportText({ support: ceil.support }) } : null,
      newest, browsers, left, furthest, modern, furthestText: texts.furthest, modernText: texts.modern
    };
  }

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

  // winget or Homebrew may know of a newer version than the kit's own list expects yet: then
  // the browser is not called up to date in the same report that lists its update.
  const BROWSER_IDS = { 'Google Chrome': ['google.chrome', 'google-chrome'], 'Microsoft Edge': ['microsoft.edge', 'microsoft-edge'],
    'Mozilla Firefox': ['mozilla.firefox', 'mozilla.firefox.esr', 'firefox', 'firefox@esr'], Brave: ['brave.brave', 'brave-browser'] };
  function isBrowserEntry(b, x) {
    const n = lc(x.name), full = lc(b.name), short = lc(b.short);
    return (BROWSER_IDS[b.name] || []).indexOf(lc(x.id)) >= 0 || n === full || n === short || n === short + ' browser' ||
      (n.indexOf(full) === 0 && /^[^a-z0-9]/.test(n.slice(full.length)));
  }
  function browserUpdate(b, list) {
    return list.find((x) => isBrowserEntry(b, x) && x.available && /^\d/.test(x.available) && cmpVer(x.available, b.version.split(' ')[0]) > 0) || null;
  }
  function browserReview(s, ref, os) {
    const au = appUpdateReview(Object.assign({}, s, { ignored: [] })); // "Ignore" does not make a browser up to date
    return s.software.browsers.map((b) => {
      const out = browserStatus(s, b, ref, os);
      const up = out.state === 'ok' && au && au.checked ? browserUpdate(out, au.list) : null;
      if (up) { out.state = 'update'; out.note = 'version ' + up.available + ' is ready to install'; }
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
    const fresh = arr(s.newAccounts);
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
      // Made during this visit, or recently: not "unused" yet.
      if (r.state === 'old' && (fresh.indexOf(lc(a.name)) >= 0 || (created && (ref - created) / DAY <= UNUSED_DAYS))) {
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
    const sysName = (os.rel && os.rel.product) || os.short || os.label;
    out[out.length - 1].level = os.support.state;
    out[out.length - 1].hold = os.support.state === 'no' ? sysName + ' no longer gets security fixes'
      : os.support.state === 'esu' ? sysName + ' only gets extended security fixes, until ' + os.support.esuText
        : os.support.state === 'ending' ? sysName + ' stops getting security fixes on ' + os.support.text : '';
    // The QAC apps head and advise each kind of problem in its own words (KB.qacProblems/qacActions "id/variant").
    if (os.support.state === 'esu') out[out.length - 1].variant = 'esu';
    // A Mac whose newest macOS (as Apple supports it) gets no security fixes either cannot "move to a version that does".
    else if (mac && os.support.state === 'no' && os.upgrade.known && (os.upgrade.atNewest || (os.upgrade.targetSupport && os.upgrade.targetSupport.state === 'no'))) out[out.length - 1].variant = 'last';

    if (mac) {
      const up = os.upgrade;
      if (!up.known) add('os-latest', 'system', 'Newest system this computer can run', 'unknown', 'Model ' + (s.device.modelId || '?') + ' is not in this kit\'s list');
      // Past the newest Apple supports on this model: installed with a patcher.
      else if (up.atNewest && cmpVer(os.key, up.target) > 0) add('os-latest', 'system', 'Newest system this computer can run', 'pass', 'Yes: it runs ' + os.label + ', newer than Apple supports on this Mac');
      else if (up.atNewest) add('os-latest', 'system', 'Newest system this computer can run', 'pass', 'Yes: ' + up.targetName + ' is the newest for this Mac');
      else add('os-latest', 'system', 'Newest system this computer can run', 'warn', 'Can upgrade to ' + up.targetName + (up.targetSupport && up.targetSupport.state === 'no' ? ' (it no longer gets security fixes either)' : ''));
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
      if (os.support.state === 'no' && !waiting) add('updates-recent', 'system', 'Last system update installed', 'info', when + '; this system no longer gets updates');
      else {
        const upToDate = u.scanned === true && !waiting && /^(yes|ending|esu)$/.test(os.support.state);
        add('updates-recent', 'system', 'Last system update installed', age <= (upToDate ? 120 : 45) ? 'pass' : age <= 120 ? 'warn' : 'fail', when);
      }
    } else add('updates-recent', 'system', 'Last system update installed', 'unknown', 'Unknown');

    if (mac) {
      const a = u.autoUpdate;
      if (String(a.check) === '0') add('updates-auto', 'system', 'Automatic updates', 'fail', 'Off');
      else if (String(a.installSecurity) === '0' || String(a.installConfigData) === '0') add('updates-auto', 'system', 'Automatic updates', 'warn', 'Partly on (security updates not installed automatically)');
      else add('updates-auto', 'system', 'Automatic updates', 'pass', 'On');
      // The kit found out whether JavaScript for Automation starts, because it uses it: on some
      // older macOS versions it cannot, when Apple's part for iPhones and iPads (MobileDevice) is
      // a copy made for a newer macOS.
      const sc = String(s.os.scripting || '');
      if (sc === 'ok') add('mac-parts', 'system', 'Damaged parts of macOS', 'pass', 'None found');
      else if (sc === 'mobiledevice') add('mac-parts', 'system', 'Damaged parts of macOS', 'warn', 'The part for iPhones and iPads (MobileDevice) does not match this macOS');
      else if (sc === 'broken') add('mac-parts', 'system', 'Damaged parts of macOS', 'warn', 'JavaScript for Automation does not start');
    } else {
      const paused = toDate(u.pausedUntil);
      if (String(u.policyNoAutoUpdate) === '1' || lc(u.serviceStartMode) === 'disabled' || String(u.notificationLevel) === '1') add('updates-auto', 'system', 'Automatic updates', 'fail', 'Turned off');
      else if (paused && paused > ref) add('updates-auto', 'system', 'Automatic updates', 'warn', 'Paused until ' + fmtDay(paused));
      else add('updates-auto', 'system', 'Automatic updates', 'pass', 'On');
      if (u.rebootPending != null) add('reboot', 'system', 'Restart needed to finish updates', u.rebootPending ? 'warn' : 'pass', u.rebootPending ? 'Yes' : 'No');
      if (s.os.activated != null) add('activation', 'system', 'Windows activated', s.os.activated ? 'pass' : 'warn', s.os.activated ? 'Yes' : 'No');
    }

    // Protection
    if (mac) {
      const xp = sec.xprotectVersion;
      const xpd = toDate(sec.xprotectUpdated);
      const av = s.software.apps.map((a) => a.name).filter((n) => KB.macAntivirus.some((k) => lc(n).indexOf(k) >= 0));
      const extra = av.length ? '; also ' + joinList(av) : '';
      if (!xp) add('antivirus', 'security', 'Built-in malware protection (XProtect)', 'unknown', 'Not found' + extra);
      else if (xpd && (ref - xpd) / DAY > 365) add('antivirus', 'security', 'Built-in malware protection (XProtect)', 'warn', 'Version ' + xp + ', last updated ' + fmtDay(xpd) + extra);
      else add('antivirus', 'security', 'Built-in malware protection (XProtect)', 'pass', 'Version ' + xp + (xpd ? ', updated ' + fmtDay(xpd) : '') + extra);
      if (sec.gatekeeper != null) add('gatekeeper', 'security', 'App safety check (Gatekeeper)', sec.gatekeeper ? 'pass' : 'fail', sec.gatekeeper ? 'On' : 'Off');
      // sipStatus is what macOS said (csrutil status). "Custom Configuration" means parts of it are
      // turned off, also when it starts "enabled"; anything else unexpected is not shown as it is.
      const sipText = String(sec.sipStatus || '');
      if (/custom configuration/i.test(sipText) && sec.sip !== false) add('sip', 'security', 'System Integrity Protection', 'warn', 'Partly turned off');
      else if (sec.sip != null) add('sip', 'security', 'System Integrity Protection', sec.sip ? 'pass' : 'fail', sec.sip ? 'On' : 'Off');
      else if (sipText) add('sip', 'security', 'System Integrity Protection', 'unknown', 'Unknown');
    } else {
      const avs = sec.antivirus;
      const def = sec.defender;
      const good = avs.filter((a) => a.enabled && a.upToDate);
      const stale = avs.filter((a) => a.enabled && !a.upToDate);
      const off = avs.filter((a) => !a.enabled && !/defender/i.test(a.name));
      const offText = off.length ? ' (also installed but off/expired: ' + joinList(off.map((a) => a.name)) + ')' : '';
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
      else if (!avs.length && def.antivirusEnabled == null) add('antivirus', 'security', 'Antivirus', 'unknown', 'Could not read antivirus status');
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
      const ss = lc(sec.smartScreen);
      if (ss === '0' || ss === 'off') add('smartscreen', 'security', 'Warnings about unsafe downloads (SmartScreen)', 'warn', 'Off');
      else if (ss) add('smartscreen', 'security', 'Warnings about unsafe downloads (SmartScreen)', 'pass', 'On');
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
    else if (/progress|encrypting/i.test(e.status || '')) add('encryption', 'security', encTitle, 'info', 'Encrypting now');
    else if (/suspend/i.test(e.status || '') || (lc(e.protection) === 'off' && /fullyencrypted/i.test(e.status || ''))) add('encryption', 'security', encTitle, 'warn', 'Suspended (not protecting)');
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
      else if (t.present === false && cpuWin11(s.device.cpu) === true) add('tpm', 'security', 'TPM security chip', 'warn', 'Not found: it may be turned off in the startup settings');
      else if (t.present === false) add('tpm', 'security', 'TPM security chip', 'info', 'None found');
      const uac = sec.uac;
      if (uac.enabled === false) add('uac', 'security', 'User Account Control', 'fail', 'Off');
      else if (String(uac.consentPromptAdmin) === '0') add('uac', 'security', 'User Account Control', 'warn', 'Set to never notify');
      else if (uac.enabled === true) add('uac', 'security', 'User Account Control', 'pass', 'On');
      if (sec.smb1 != null) add('smb1', 'security', 'Old SMBv1 file sharing', sec.smb1 ? 'fail' : 'pass', sec.smb1 ? 'On' : 'Off');
    }

    // Accounts & remote access
    const al = sec.autoLogin;
    if (al.storedPassword && !mac) add('auto-login', 'access', 'Password needed to sign in', 'fail', 'No: signs in automatically and the password is stored in plain text');
    else if (al.enabled) add('auto-login', 'access', 'Password needed to sign in', 'warn', 'No: signs in automatically' + (al.user ? ' as ' + al.user : ''));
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
    const shareNote = mac && ra.fileSharing ? ' (File Sharing is on)' : '';
    if (Object.keys(ra).length) add('remote-services', 'access', 'Remote access services', on.length ? 'warn' : 'pass', (on.length ? joinList(on) + ' on' : 'Off') + shareNote);

    const tools = remoteTools(s);
    add('remote-tools', 'access', 'Remote-control apps', tools.length ? 'warn' : 'pass', tools.length ? joinList(tools) : 'None found');

    if (s.accounts.length) {
      const enabled = s.accounts.filter((a) => a.enabled !== false && !a.builtin);
      const admins = enabled.filter((a) => a.admin);
      add('accounts', 'access', 'User accounts', 'info', plural(enabled.length, 'account') + ', ' + plural(admins.length, 'administrator'));
      const adm = adminReview(s, ref);
      if (adm.list.length) {
        const status = adm.unused.length ? 'warn' : adm.list.every((r) => r.state === 'unknown') ? 'info' : 'pass';
        const rest = adm.list.filter((r) => adm.unused.indexOf(r) < 0).map(adminLabel).join(', ');
        add('admins', 'access', 'Administrator accounts', status,
          adm.unused.length ? 'Not used in over 6 months: ' + adm.unused.map(adminLabel).join(', ') + (rest ? '. In use: ' + rest : '') : rest);
      }
    }
    // Activation Lock is only on when Find My Mac is on (T2 and Apple silicon Macs).
    const findMy = sec.findMy || /activation_lock_enabled/i.test(s.device.activationLock || '');
    if (mac) add('findmy', 'access', 'Find My Mac', findMy ? 'pass' : 'info', findMy ? 'On' : 'Not detected');

    // Apps & browsers
    const bs = browserReview(s, ref, os);
    if (bs.length) {
      const ok = bs.filter((b) => b.state === 'ok' || b.state === 'update');
      const bad = bs.filter((b) => b.state !== 'ok');
      const value = bs.map((b) => b.short + ' ' + b.version.split(' ')[0] + (b.esr ? ' ESR' : '') + (b.state !== 'ok' ? ' (' + (b.state === 'frozen' ? 'no longer updated' : b.state === 'update' ? 'update available' : 'out of date') + ')' : '')).join(', ');
      add('browsers', 'software', 'Web browsers up to date', !ok.length ? 'fail' : bad.length ? 'warn' : 'pass', value);
      // One that can no longer be updated on this system needs other advice than "update it".
      if (bs.some((b) => b.state === 'frozen')) out[out.length - 1].variant = 'frozen';
    } else add('browsers', 'software', 'Web browsers up to date', 'unknown', 'None found');
    const review = appReview(s);
    // What these lists would also name without the owner's "Ignore".
    const all = Object.assign({}, s, { ignored: [] });
    const allReview = appReview(all);
    const found = (list, without) => {
      if (list.length) return joinList(list.map((x) => x.name));
      const left = without.filter((x) => isIgnored(s, x) || isIgnored(s, { name: x.app }));
      return left.length ? 'Nothing to do (left as they are, by choice: ' + joinList(left.map((x) => x.name)) + ')' : 'None found';
    };
    const unwanted = review.filter(isUnwanted);
    add('pups', 'software', 'Unwanted programs', unwanted.length ? 'warn' : 'pass', found(unwanted, allReview.filter(isUnwanted)));
    const unusual = review.filter(isUnusual);
    add('unusual-apps', 'software', 'Unusual programs to ask about', unusual.length ? 'warn' : 'pass', found(unusual, allReview.filter(isUnusual)));
    const old = oldSoftware(s);
    add('old-software', 'software', 'Outdated, unsafe software', old.length ? 'warn' : 'pass', found(old, oldSoftware(all)));
    const au = appUpdateReview(s);
    // The words for the people using the computer (the QAC apps): the same, without the names of
    // the tools the check used (Homebrew), which mean nothing to them.
    const plainAs = (text) => { if (text !== out[out.length - 1].value) out[out.length - 1].plain = text; };
    if (au && au.checked) {
      const found = au.list.length ? plural(au.list.length, 'program') + ' can be updated: ' + joinList(au.list.map((x) => x.name), 6)
        : appUpdateReview(all).list.length ? 'Nothing to do (left as they are, by choice: ' + joinList(appUpdateReview(all).list.map((x) => x.name), 6) + ')' : '';
      add('app-updates', 'software', 'Program updates', au.list.length ? 'warn' : 'pass',
        withDetail(found || (au.tool === APP_UPD_TOOLS.winget ? 'All up to date' : 'All up to date (checked with ' + au.tool + ')'), au.detail));
      plainAs(withDetail(found || 'All up to date', /homebrew/i.test(au.detail) ? 'some programs could not be checked' : au.detail));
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
      else if (latest) add('backup', 'backup', 'Backups', 'warn', 'Time Machine last backed up ' + fmtDay(latest) + ' (' + ago(latest, ref) + ')');
      // macOS's privacy protection can hide the date (the check is not allowed to read it): that is
      // not "no recent backup".
      else if (dests > 0 && tm.dateUnreadable === true) add('backup', 'backup', 'Backups', 'unknown', 'Time Machine is set up; macOS did not let the check read when it last backed up');
      else if (dests > 0) add('backup', 'backup', 'Backups', 'warn', 'Time Machine set up, but no recent backup could be confirmed');
      else if (full.length) add('backup', 'backup', 'Backups', 'pass', joinList(full) + ' installed (check it is running)');
      else if (b.iCloudSignedIn || sync.length) add('backup', 'backup', 'Backups', 'warn', 'Only cloud sync (' + joinList((b.iCloudSignedIn ? ['iCloud'] : []).concat(sync)) + '), not a full backup');
      else add('backup', 'backup', 'Backups', 'fail', 'No backup found');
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
      if (hit && (c.status === 'warn' || c.status === 'fail')) caps.push({ cap: hit[0], text: hit[1] || c.hold });
    });
    caps.sort((a, b) => a.cap - b.cap);
    let pct = max ? Math.round((got / max) * 100) : null;
    // The lowest limit applies, and each further serious problem takes 5 more off it.
    if (pct != null && caps.length) pct = Math.min(pct, Math.max(0, caps[0].cap - 5 * (caps.length - 1)));
    const grade = pct == null ? '-' : pct >= 90 ? 'A' : pct >= 80 ? 'B' : pct >= 65 ? 'C' : pct >= 50 ? 'D' : 'F';
    return Object.assign({ pct, grade, issues: counts.warn + counts.fail, holds: caps.map((x) => x.text).filter(Boolean) }, counts);
  }

  // ------------------------------------------------------------------ diff

  const IMPROVED = {
    firewall: 'Turned on the firewall',
    encryption: 'Turned on disk encryption',
    'updates-auto': 'Turned on automatic updates',
    'auto-login': 'Turned off automatic sign-in, so a password is now needed',
    guest: 'Turned off the guest account',
    'remote-services': 'Turned off remote access services that were not needed',
    smb1: 'Turned off the outdated SMBv1 file-sharing protocol',
    'defender-extras': 'Turned on extra protection in Microsoft Defender',
    smartscreen: 'Turned SmartScreen download warnings back on',
    uac: 'Turned User Account Control back on',
    antivirus: 'Got virus protection working and up to date',
    'secure-boot': 'Turned on Secure Boot',
    reboot: 'Restarted to finish installing updates',
    activation: 'Activated Windows',
    sip: 'Turned on System Integrity Protection',
    gatekeeper: 'Turned on Gatekeeper app checks',
    findmy: 'Turned on Find My Mac',
    'mac-parts': 'Repaired a damaged part of macOS',
    'updates-pending': 'Installed all waiting updates'
  };
  const RANK = { fail: 0, warn: 1, info: 2, unknown: 2, pass: 3 };

  function appKey(a) { return lc(a.name).replace(/\s*\(.*?\)\s*/g, ' ').replace(/\s+/g, ' ').trim(); }
  // Name without version numbers, for matching renamed installs (e.g. "WinRAR 6.02" -> "WinRAR 7.13").
  function baseName(name) {
    return String(name || '').replace(/\s*\(.*?\)\s*/g, ' ').replace(/\b(version\s+)?v?\d+(\.\d+)+\b/ig, ' ')
      .replace(/\s+\d+\s*$/, ' ').replace(/\s+-\s*$/, ' ').replace(/\s+/g, ' ').trim();
  }
  function withVer(a) {
    const v = String(a.version || '');
    if (!v) return a.name;
    const short = v.split('.').slice(0, 2).join('.');
    return a.name.indexOf(v) >= 0 || a.name.indexOf(short) >= 0 ? a.name : a.name + ' ' + v;
  }
  function shortUpdate(t) {
    return String(t).replace(/\s*\(KB\d+\)/ig, '').replace(/\s+for (x64|x86|ARM64)-based Systems/ig, '')
      .replace(/\s+for Windows (10|11) Version \w+( for (x64|x86|ARM64))?/ig, '').replace(/\s+/g, ' ').trim();
  }
  function vendor(m) {
    const v = String(m || '').trim();
    const known = [[/^dell/i, 'Dell'], [/hewlett|^hp\b/i, 'HP'], [/lenovo/i, 'Lenovo'], [/asus/i, 'ASUS'], [/^acer/i, 'Acer'],
      [/micro-star|^msi\b/i, 'MSI'], [/^microsoft/i, 'Microsoft'], [/samsung/i, 'Samsung'], [/toshiba/i, 'Toshiba'], [/gigabyte/i, 'Gigabyte']];
    for (const [re, name] of known) if (re.test(v)) return name;
    if (/system manufacturer|to be filled|default string|^o\.?e\.?m/i.test(v)) return '';
    return v.replace(/,?\s+(inc\.?|corporation|corp\.?|co\.,? ?ltd\.?|ltd\.?|llc)$/i, '').trim();
  }

  // Programs removed, installed and updated, from comparing the two scans and from the update
  // step's log (log: from updateLogReview, or null). The log is authoritative and also counts
  // when there is no AFTER scan yet (post null). Each program is named once: what the log removed
  // is sorted under the same headings as what the scans show was removed, and one "Updated" line
  // lists the log's updates, then version changes between the scans (updated by hand), then
  // programs winget or Homebrew no longer offered an update for.
  function programChanges(pre, post, log, add) {
    const logged = (action) => (log ? log.programs.filter((p) => p.action === action && p.result === 'done') : []);
    const preApps = new Map(pre.software.apps.map((a) => [appKey(a), a]));
    const postApps = new Map(post ? post.software.apps.map((a) => [appKey(a), a]) : []);
    const removed = [];
    const added = [];
    const updated = [];
    if (post) {
      preApps.forEach((a, k) => { if (!postApps.has(k)) removed.push(a); });
      postApps.forEach((a, k) => {
        const b = preApps.get(k);
        if (!b) added.push(a);
        else if (a.version && b.version && a.version !== b.version) updated.push({ name: a.name, from: b.version, to: a.version });
      });
      // Second pass: same program under a new versioned name counts as an update, not a removal plus an install.
      added.slice().forEach((a) => {
        const key = lc(baseName(a.name));
        const i = key ? removed.findIndex((b) => lc(baseName(b.name)) === key) : -1;
        if (i < 0) return;
        const b = removed.splice(i, 1)[0];
        added.splice(added.indexOf(a), 1);
        if (a.version !== b.version) updated.push({ name: baseName(a.name), from: b.version || '?', to: a.version || '?' });
      });
    }
    logged('remove').forEach((p) => {
      if (removed.some((a) => sameProgram(a, p))) return;
      removed.push(pre.software.apps.find((a) => sameProgram(a, p)) || { name: p.name });
    });
    const isApple = (a) => /^com\.apple\./.test(a.bundleId || '');
    const rx = (defs) => defs.map((d) => new RegExp(d[1], 'i'));
    const pupRx = rx(KB.pups);
    const toolRx = rx(KB.remoteTools);
    const oldRx = KB.oldSoftware.map((d) => new RegExp(d.re, 'i'));
    const pick = (list, rxs) => list.filter((a) => rxs.some((r) => r.test(a.name)));
    const preReview = appReview(pre);
    const flagged = (test) => new Set(preReview.filter((x) => x.kind === 'flag' || x.kind === 'unknown').filter(test).map((x) => lc(x.name)));
    const flagRemove = flagged(isUnwanted);
    const flagAsk = flagged(isUnusual);
    const rPup = removed.filter((a) => pupRx.some((r) => r.test(a.name)) || flagRemove.has(lc(a.name)));
    const rTool = pick(removed, toolRx).filter((a) => rPup.indexOf(a) < 0);
    const rOld = pick(removed, oldRx).filter((a) => rPup.indexOf(a) < 0 && rTool.indexOf(a) < 0);
    const rOdd = removed.filter((a) => flagAsk.has(lc(a.name)) && rPup.indexOf(a) < 0 && rTool.indexOf(a) < 0 && rOld.indexOf(a) < 0);
    const rOther = removed.filter((a) => rPup.indexOf(a) < 0 && rTool.indexOf(a) < 0 && rOld.indexOf(a) < 0 && rOdd.indexOf(a) < 0 && !isApple(a));
    if (rPup.length) add('removed-pups', 'Removed unwanted software: ' + joinList(rPup.map((a) => a.name), 8));
    if (rTool.length) add('removed-tools', 'Removed remote-control software: ' + joinList(rTool.map((a) => a.name), 8));
    if (rOld.length) add('removed-old', 'Removed outdated, unsafe software: ' + joinList(rOld.map((a) => a.name), 8));
    if (rOdd.length) add('removed-unusual', 'Removed unusual programs nobody used: ' + joinList(rOdd.map((a) => a.name), 8));
    if (rOther.length) add('removed', (rOther.length < removed.length ? 'Uninstalled other programs: ' : 'Uninstalled ' + (rOther.length > 1 ? 'programs: ' : 'a program: ')) + joinList(rOther.map((a) => a.name), 8));
    const newApps = added.filter((a) => !isApple(a));
    if (newApps.length) add('added', 'Installed: ' + joinList(newApps.map(withVer), 8));

    // When the update step updated Office, its version change is not listed again.
    const officeDone = !!log && log.steps.some((s) => s.key === 'office' && s.state === 'done');
    const ups = logged('update').map((p) => ({ name: p.name, id: p.id, from: p.version, to: p.available }));
    const listed = (x) => ups.some((u) => (u.id && x.id && lc(u.id) === lc(x.id)) || sameProgram(u, x));
    updated.forEach((u) => { if (!listed(u) && !(officeDone && /^microsoft (office|365)\b/i.test(u.name))) ups.push(u); });
    // Programs updated: had a newer version at the first check, not any more, and still installed.
    const auPre = appUpdateReview(pre);
    const auPost = post ? appUpdateReview(post) : null;
    if (auPre && auPre.checked && auPost && auPost.checked && auPre.list.length) {
      const still = new Set(auPost.list.map((x) => lc(x.id)));
      const installed = post.software.apps.map((a) => lc(a.name));
      // Homebrew's own packages (command-line tools have no app) count as installed; an app
      // must still be there.
      const has = (x) => (auPost.mac && (x.kind === 'formula' || x.kind === 'cask')) || installed.some((n) => n.indexOf(lc(x.name).replace(/\.\.\.$/, '')) === 0);
      auPre.list.filter((x) => !still.has(lc(x.id)) && has(x)).forEach((x) => { if (!listed(x)) ups.push({ name: x.name, id: x.id }); });
    }
    if (ups.length) add('updated', 'Updated ' + plural(ups.length, 'program') + ': ' + joinList(ups.map((u) => u.name + (u.from && u.to ? ' ' + u.from + ' to ' + u.to : '')), 6));

    // Browsers not listed as apps (Windows per-user installs)
    if (post && !post.isMac) {
      const appNames = [...preApps.keys(), ...postApps.keys()];
      post.software.browsers.forEach((b) => {
        const was = pre.software.browsers.find((x) => browserName(x.name) === browserName(b.name));
        const inList = appNames.some((n) => n.indexOf(lc(shortBrowser(browserName(b.name)))) >= 0);
        if (inList || listed({ name: b.name })) return;
        if (was && was.version !== b.version) add('browser-' + b.name, 'Updated ' + b.name + ' from ' + was.version + ' to ' + b.version);
        else if (!was) add('browser-' + b.name, 'Installed ' + b.name + ' ' + b.version);
      });
    }
  }

  function diff(pre, post, cPre, cPost, log) {
    const out = [];
    const add = (id, text, kind) => out.push({ id, text, kind: kind || 'improved' });

    // Operating system
    if (pre.isMac && post.isMac) {
      const a = macKey(pre.os.version);
      const b = macKey(post.os.version);
      if (a && b && a !== b) add('os', 'Upgraded from ' + macName(a, pre.os.version) + ' to ' + macName(b, post.os.version) + (osInfo(post, new Date()).upgrade.atNewest ? ', the newest version this Mac can run' : ''));
      else if (pre.os.version !== post.os.version || pre.os.build !== post.os.build) add('os', 'Installed macOS updates (' + pre.os.version + ' build ' + pre.os.build + ' to ' + post.os.version + ' build ' + post.os.build + ')');
    } else if (!pre.isMac && !post.isMac) {
      const pb = num(pre.os.build);
      const qb = num(post.os.build);
      if (pb && qb && pb !== qb) add('os', 'Upgraded Windows from ' + (pre.os.name || '') + ' ' + (pre.os.displayVersion || '') + ' to ' + (post.os.name || '') + ' ' + (post.os.displayVersion || ''));
      else if (num(pre.os.ubr) != null && num(post.os.ubr) != null && num(post.os.ubr) > num(pre.os.ubr)) add('os', 'Installed Windows updates (build ' + pb + '.' + pre.os.ubr + ' to ' + qb + '.' + post.os.ubr + ')');
    }

    // Updates installed during the visit
    const since = toDate(pre.collectedAt);
    const known = new Set(pre.updates.recent.map((x) => lc(x.title)));
    const fresh = post.updates.recent.filter((x) => {
      const d = toDate(x.date);
      return x.title && !known.has(lc(x.title)) && (!since || !d || d >= new Date(since.getTime() - DAY));
    }).map((x) => post.isMac ? x.title : shortUpdate(x.title));
    if (fresh.length) add('updates', 'Installed ' + plural(uniq(fresh).length, 'update') + ': ' + joinList(fresh, 6));

    // Check status changes
    const before = {};
    (cPre || []).forEach((c) => { before[c.id] = c; });
    (cPost || []).forEach((c) => {
      const b = before[c.id];
      if (!b || b.status === c.status) return;
      if (b.status === 'unknown' || c.status === 'unknown' || c.status === 'info' && b.status === 'pass') return;
      const better = RANK[c.status] > RANK[b.status];
      if (better && c.status === 'pass' && IMPROVED[c.id]) {
        if (c.id === 'updates-pending' && fresh.length) return;
        if (c.id === 'encryption') add(c.id, 'Turned on disk encryption (' + (post.isMac ? 'FileVault' : 'BitLocker') + ')');
        else if (c.id === 'backup') add(c.id, 'Set up backups (' + c.value + ')');
        else add(c.id, IMPROVED[c.id]);
      } else if (better && c.status === 'pass' && c.id === 'backup') {
        add(c.id, 'Set up backups (' + c.value + ')');
      } else if (!better && ['remote-tools', 'pups', 'unusual-apps', 'old-software', 'browsers', 'os-latest', 'storage-type', 'memory', 'battery', 'disk-space', 'disk-health', 'updates-recent', 'admins'].indexOf(c.id) < 0) {
        add(c.id, 'Changed: ' + c.title + ' went from "' + b.value + '" to "' + c.value + '"', 'worse');
      }
    });

    // Software
    programChanges(pre, post, log, add);

    const prePlug = pre.software.plugins.map(String);
    const postPlug = new Set(post.software.plugins.map(String));
    const goneP = prePlug.filter((p) => !postPlug.has(p));
    if (goneP.length) add('plugins', 'Removed old browser plug-ins: ' + joinList(goneP.map((p) => p.replace(/\.plugin$/, ''))));

    const startKey = (x) => lc(x.name || x);
    // A Mac startup item is named like com.teamviewer.teamviewer_service: say whose it is.
    const startName = (x) => {
      const n = String(x.name || x);
      const m = /^(?:com|org|net|io|de|fr|uk|co|us|ca|ch|nl|se|it|es|jp|me|app)\.([A-Za-z0-9-]+)\.(.+)$/i.exec(n);
      if (!m) return n;
      const vendor = m[1];
      const r0 = m[2].split('.')[0];
      if (lc(r0) === lc(vendor) && /[A-Z]/.test(r0)) return r0;
      const app = pre.software.apps.find((a) => lc(a.name).replace(/[^a-z0-9]/g, '') === lc(vendor));
      return app ? String(app.name) : vendor.charAt(0).toUpperCase() + vendor.slice(1);
    };
    const preStart = pre.software.startup.concat(pre.software.launchItems);
    const postStart = new Set(post.software.startup.concat(post.software.launchItems).map(startKey));
    // On Windows a program's uninstaller takes its startup item with it, so that is not listed again
    // as separate work. (On a Mac, removing an app leaves its startup items: removing them is work.)
    const word1 = (s) => lc(String(s || '')).split(/[^a-z0-9+]+/).filter(Boolean)[0] || '';
    const postApps = new Set(post.software.apps.map((a) => lc(a.name)));
    const goneApps = new Set(pre.isMac ? [] : pre.software.apps.filter((a) => !postApps.has(lc(a.name))).map((a) => word1(a.name)).filter((w) => w.length >= 4));
    const goneS = preStart.filter((x) => !postStart.has(startKey(x)) && !goneApps.has(word1(startName(x))));
    if (goneS.length) {
      const names = [];
      goneS.forEach((x) => { const s = startName(x); if (names.indexOf(s) < 0) names.push(s); });
      add('startup', 'Removed ' + plural(goneS.length, 'startup item') + (names.length < goneS.length ? ' (from ' + joinList(names, 6) + ')' : ': ' + joinList(names, 6)));
    }

    // Browsers: add-ons, notifications, search engine (only when the AFTER check read the browsers)
    if (post.software.extensions.length || post.software.browserProfiles.length) {
      const postExt = new Map(post.software.extensions.map((e) => [extKey(e), e]));
      const label = (e) => e.name + ' (' + whereLabel(pre, e) + ')';
      const goneE = realAddons(pre).filter((e) => !postExt.has(extKey(e)));
      if (goneE.length) add('addons', 'Removed browser extensions: ' + joinList(goneE.map(label), 8));
      const offE = realAddons(pre).filter((e) => e.enabled !== false && postExt.has(extKey(e)) && postExt.get(extKey(e)).enabled === false);
      if (offE.length) add('addons-off', 'Turned off browser extensions: ' + joinList(offE.map(label), 8));
      const sites = (x) => new Set([].concat(...x.software.browserProfiles.map((p) => arr(p.notifications).map((h) => lc([p.browser, p.user, p.profile, h].join('|'))))));
      const postN = sites(post);
      const goneN = [...sites(pre)].filter((k) => !postN.has(k));
      if (goneN.length) add('notifications', 'Stopped ' + plural(goneN.length, 'website') + ' from showing notifications');
      const postS = new Map(searchReview(post).map((x) => [x.key, x]));
      searchReview(pre).filter((x) => !x.ok).forEach((x) => {
        const y = postS.get(x.key);
        if (y && y.ok) add('search-' + x.key, 'Set the search engine in ' + x.where + ' back to ' + (y.name || 'its usual one') + ' (it was ' + x.name + ')');
      });
    }
    const rdPre = redirectReview(pre);
    const rdPost = redirectReview(post);
    if (rdPre && rdPost && rdPost.known) {
      if (rdPre.proxy && !rdPost.proxy) add('proxy', 'Turned off a setting that sent web traffic through another program first (a proxy at ' + rdPre.proxy + ')');
      const still = new Set(rdPost.redirects.map((e) => lc(e.host)));
      const fixedH = rdPre.redirects.filter((e) => !still.has(lc(e.host)));
      if (fixedH.length) add('hosts', 'Removed ' + plural(fixedH.length, 'redirected website address', 'redirected website addresses') + ' from the hosts file: ' + joinList(fixedH.map((e) => e.host), 4));
    }
    const nPre = networkReview(pre);
    const nPost = networkReview(post);
    if (nPre && nPost) {
      if (nPre.security && nPost.security && nPre.security.level !== 'ok' && nPre.security.level !== 'unknown' && nPost.security.level === 'ok') {
        add('wifi', 'Changed the Wi-Fi to ' + nPost.security.raw + ' security (it was ' + (nPre.security.level === 'open' ? 'open, with no password' : nPre.security.raw) + ')');
      }
      if (nPre.dns && nPost.dns && nPre.dns.odd.length && !nPost.dns.odd.length) add('dns', 'Set website address lookup (DNS) back to automatic (it had been set by hand to ' + joinList(nPre.dns.odd, 3) + ')');
      if (nPre.shares && nPost.shares) {
        const still = new Set(nPost.shares.list.map((x) => lc(x.name)));
        const gone = nPre.shares.list.filter((x) => !still.has(lc(x.name)));
        if (gone.length) add('shares', 'Stopped sharing ' + plural(gone.length, 'folder') + ' on the network: ' + joinList(gone.map((x) => x.name), 4));
      }
    }

    // Hardware
    const sp = pre.storage.system;
    const sq = post.storage.system;
    if (sp.name && sq.name && sp.name !== sq.name) add('disk', 'Replaced the drive (' + sp.name + ') with ' + (lc(sq.type) === 'ssd' ? 'a solid-state drive (' + sq.name + ')' : sq.name));
    else if (lc(sp.type) === 'hdd' && lc(sq.type) === 'ssd') add('disk', 'Replaced the hard drive with a solid-state drive (SSD)');
    const fp = num(sp.freeGB);
    const fq = num(sq.freeGB);
    const share = (f, size) => (num(size) ? ' (' + Math.round((f / num(size)) * 100) + '%)' : '');
    if (fp != null && fq != null && fq - fp >= 1 && sp.name === sq.name) add('space', 'Freed up ' + gb(fq - fp) + ' GB of disk space: now ' + gb(fq) + ' GB free' + share(fq, sq.sizeGB) + ', up from ' + gb(fp) + ' GB' + share(fp, sp.sizeGB));
    const rp = num(pre.device.ramGB);
    const rq = num(post.device.ramGB);
    if (rp && rq && rq - rp >= 1) add('ram', 'Upgraded memory from ' + gb(Math.round(rp)) + ' GB to ' + gb(Math.round(rq)) + ' GB');
    const cp = num(pre.battery.cycleCount);
    const cq = num(post.battery.cycleCount);
    if (cp != null && cq != null && cp - cq > 50) add('battery', 'Replaced the battery');

    // Accounts
    const preAcc = new Map(pre.accounts.map((a) => [lc(a.name), a]));
    post.accounts.forEach((a) => {
      const b = preAcc.get(lc(a.name));
      if (b && b.admin && !a.admin) add('acct-' + a.name, 'Changed the "' + a.name + '" account to a standard (non-administrator) account');
      if (b && b.enabled !== false && a.enabled === false) add('acct-off-' + a.name, 'Turned off the user account "' + a.name + '"');
      if (!b && a.enabled !== false) add('acct-' + a.name, 'Added the user account "' + a.name + '"', 'changed');
    });
    pre.accounts.forEach((b) => {
      if (!post.accounts.some((a) => lc(a.name) === lc(b.name)) && b.enabled !== false) add('acct-' + b.name, 'Removed the user account "' + b.name + '"', 'changed');
    });

    // Restore point (Windows)
    const rpPost = toDate(obj(post.backup.restorePoints).latest);
    if (rpPost && since && rpPost >= since) add('restore', 'Created a Windows restore point to undo changes if needed');

    return out;
  }

  // ------------------------------------------------------- update step log

  // The UPDATE step runs between BEFORE and AFTER: it updates and removes the programs the
  // technician picks and installs system updates, and saves what happened in update.json, which
  // reaches the report page as the visit's "updates". The file comes from a USB stick, so every
  // field is checked: unknown keys, states and results are dropped, text is cleaned and cut to a
  // sane length, and the lists are capped. Dry runs are ignored.
  const UPD_STEPS = ['winget', 'restore-point', 'office', 'windows-updates', 'drivers', 'win11', 'macos-updates', 'app-store'];
  const UPD_STEP_STATES = ['done', 'attention', 'failed', 'started'];
  const UPD_RESULTS = ['done', 'not-needed', 'failed', 'skipped'];
  const UPD_ACTIONS = ['update', 'remove', 'ignore'];
  function updText(v, max) {
    max = max || 300;
    if (typeof v !== 'string' && !(typeof v === 'number' && Number.isFinite(v))) return '';
    // Control characters, invisible and direction-changing characters become spaces.
    return String(v).slice(0, max * 4).replace(/[\u0000-\u001f\u007f-\u009f\u00ad\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]/g, ' ')
      .replace(/\s+/g, ' ').trim().slice(0, max).trim();
  }
  function updDate(v) {
    if (typeof v !== 'string' || v.length > 40) return null;
    const d = toDate(v);
    return d ? d.toISOString() : null;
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
  // A step that found nothing to do ("Bypassed - ...", "already up to date").
  const updNoop = (st) => st.state === 'done' && /^bypassed\b|already (up to date|there|on the newest)|no (office )?change was needed|found no updates|nothing to (do|install|download)/i.test(st.message);
  const sentence = (m) => (!m || /[.!?]$/.test(m) ? m : m + '.');

  // What the update step did, from the visit's updates (or the whole visit, { updates }), for the
  // report: each program's final outcome over all runs (a later run wins, but a later "already up
  // to date" keeps an earlier update), each system step, whether a restart is still needed, and
  // what is left to do. ctx: { pre, post } prepared scans, to match programs to their icons and
  // to tell whether a later scan shows a failed item was sorted out afterwards.
  // Returns null when there is nothing real (no file, only dry runs, nothing valid).
  // A message from the update step in plain words for the report: no error codes (update.json
  // keeps them), "update(s)" agrees with its number, and PC Care's "run setup again" names the
  // kit's own update step.
  // Error codes (hex, or winget's negative decimals) that mean the internet could not be reached.
  const OFFLINE_CODES = /^(8024402c|80072ee7|80072efd|80072ee2|80072efe|80072f8f|80240438|80244007|80244010|80244016|80244017|8024401b|8024401c|80244022|8024402f)$/;
  const OFFLINE_TEXT = 'the PC was not connected to the internet';
  function offlineCode(tok) {
    const n = /^0x/i.test(tok) ? parseInt(tok, 16) : Number(tok) >>> 0;
    return OFFLINE_CODES.test(n.toString(16));
  }
  function plainMsg(s) {
    const offline = (m, code) => (offlineCode(code) ? OFFLINE_TEXT : m);
    return String(s || '')
      // Windows Update's per-update results: "KB1 (result 4, 0x80070002)", "KB2 (Install failed, 0x800F0922)".
      .replace(/\s*\((?:result \d+|[A-Za-z]+ failed), (0x[0-9a-f]{8}|-214\d{7}|no error code)\)/gi, (m, code) => (offlineCode(code) ? ' (' + OFFLINE_TEXT + ')' : ''))
      .replace(/\s*\(result code -?\d+\)/gi, '')
      .replace(/Review update history, then retry\.?/gi, 'Try Windows Update again after a restart.')
      .replace(/\((?:(?:exit code|error code|exit|code|error|Windows servicing error)\s+)?(0x[0-9a-f]{8}|-214\d{7})\)/gi, (m, code) => (offlineCode(code) ? '(' + OFFLINE_TEXT + ')' : m))
      .replace(/(?:\b(?:exit code|error code|error|code)\s+)?(0x[0-9a-f]{8}|-214\d{7})\b(?!\))/gi, (m, code, off, str) => (/[\w(]/.test(str.charAt(off + m.length - code.length - 1)) ? m : offline(m, code))) // (no look-behind: older JavaScriptCore cannot load one)
      .replace(/\s*\((?:code|exit code|exit|error code|error|Windows servicing error)\s+(?:0x[0-9a-f]+|-?\d+)\)/gi, '')
      .replace(/\s*\(0x[0-9a-f]{8}\)/gi, '')
      .replace(/\(check the network, proxy or WSUS\)/gi, '(check the internet connection)')
      .replace(/\s*\((?:Homebrew|brew[^()]*) stopped with code -?\d+[^()]*\)/gi, '')
      .replace(/\s*Homebrew said:.*$/i, '')
      .replace(/\b(\d+) ((?:[A-Za-z-]+ )?[A-Za-z-]+)\(s\)/g, (m, n, w) => n + ' ' + (n === '1' ? w : w + 's'))
      .replace(/([A-Za-z])\(s\)/g, '$1s')
      .replace(/\brun setup again\b/gi, 'run the update step again')
      .replace(/\s+([.,;:])/g, '$1').replace(/\s{2,}/g, ' ').trim();
  }
  function updateLogReview(raw, ctx) {
    ctx = obj(ctx);
    let u = obj(raw);
    if (!('runs' in u) && 'updates' in u) u = obj(u.updates);
    const runs = [];
    arr(u.runs).slice(-50).forEach((r) => {
      if (!r || typeof r !== 'object' || Array.isArray(r) || r.dryRun === true) return;
      const run = { startedAt: updDate(r.startedAt), finishedAt: updDate(r.finishedAt), computer: updText(r.computer, 100), restartNeeded: r.restartNeeded === true, steps: [], programs: [] };
      arr(r.steps).slice(0, 50).forEach((x) => {
        if (!x || typeof x !== 'object' || UPD_STEPS.indexOf(x.key) < 0 || UPD_STEP_STATES.indexOf(x.state) < 0) return;
        run.steps.push({ key: x.key, state: x.state, message: plainMsg(updText(x.message)) });
      });
      arr(r.programs).slice(0, 500).forEach((x) => {
        if (!x || typeof x !== 'object' || UPD_ACTIONS.indexOf(x.action) < 0 || UPD_RESULTS.indexOf(x.result) < 0) return;
        const name = updText(x.name, 200);
        if (!name) return;
        run.programs.push({ name, id: updText(x.id, 200), action: x.action, version: updText(x.version, 60), available: updText(x.available, 60),
          result: x.result, code: Number.isSafeInteger(x.code) ? x.code : null, message: plainMsg(updText(x.message)) });
        const p = run.programs[run.programs.length - 1];
        const lost = p.message.indexOf(OFFLINE_TEXT) >= 0 && /^could not (remove|update|uninstall) it\b/i.test(p.message);
        if (p.result === 'failed' && (lost || (p.code != null && p.code < 0 && offlineCode(String(p.code))))) p.message = sentence(OFFLINE_TEXT.charAt(0).toUpperCase() + OFFLINE_TEXT.slice(1));
      });
      if (run.steps.length || run.programs.length) runs.push(run);
    });
    if (!runs.length) return null;

    // Across runs, a program is the same when its id matches (or, without ids, its name).
    const programs = [];
    const same = (q, p) => (q.id && p.id ? lc(q.id) === lc(p.id) : appKey(q) === appKey(p));
    const ignored = [];
    runs.forEach((run, ri) => run.programs.forEach((p) => {
      const was = ignored.findIndex((q) => same(q, p));
      if (p.action === 'ignore') {
        if (p.result !== 'done') return;
        if (was < 0 && ignored.length < 300) ignored.push({ name: p.name, id: p.id });
        // Left as it is, by choice: an earlier failure is no longer something to finish.
        const f = programs.findIndex((q) => same(q, p) && q.result !== 'done');
        if (f >= 0) programs.splice(f, 1);
        return;
      }
      // Skipped: not done and not a failure, so it changes nothing.
      if (p.result === 'skipped') return;
      if (was >= 0) ignored.splice(was, 1);
      const i = programs.findIndex((q) => q.run < ri && same(q, p));
      let next = Object.assign({}, p, { run: ri });
      if (i >= 0) {
        const prev = programs[i];
        if (p.result === 'not-needed' && prev.result === 'done' && prev.action === p.action) next = prev;
        else if (p.result === 'done' && prev.result === 'done' && p.action === 'update' && prev.action === 'update') next.version = prev.version || p.version;
        programs[i] = next;
      } else if (programs.length < 300) programs.push(next);
    }));
    const steps = [];
    runs.forEach((run) => run.steps.forEach((st) => {
      const i = steps.findIndex((x) => x.key === st.key);
      if (i < 0) steps.push(Object.assign({}, st));
      else if (!(updNoop(st) && steps[i].state === 'done' && !updNoop(steps[i]))) steps[i] = Object.assign({}, st);
    }));
    steps.sort((a, b) => UPD_STEPS.indexOf(a.key) - UPD_STEPS.indexOf(b.key));

    // A scan made after the last run shows what the update step left.
    const last = runs[runs.length - 1];
    const end = toDate(last.finishedAt) || toDate(last.startedAt);
    const latest = ctx.post || ctx.pre || null;
    const latestAt = latest ? toDate(latest.collectedAt) : null;
    const after = latest && (end && latestAt ? latestAt >= end : !!ctx.post) ? latest : null;
    const before = ctx.pre && ctx.pre !== after ? ctx.pre : null;
    const findIn = (s, p) => (s ? s.software.apps.find((a) => sameProgram(a, p)) || null : null);
    const auAfter = after ? appUpdateReview(after) : null;
    programs.forEach((p) => {
      delete p.run;
      const app = findIn(ctx.pre, p) || findIn(ctx.post, p);
      p.icon = app ? safeIcon(app.icon) : null;
      // A Homebrew or winget name (google-chrome) reads better as the program's own name.
      if (app && /^[a-z0-9][a-z0-9.+@_-]*$/.test(p.name)) p.name = updText(app.name, 200) || p.name;
      p.resolved = false;
      if (p.result !== 'failed' || !after) return;
      const now = findIn(after, p);
      const had = before && findIn(before, p);
      if (p.action === 'remove') p.resolved = !!had && !now;
      else if (!now) p.resolved = !!had;
      else p.resolved = !!((p.available && now.version && cmpVer(now.version, p.available) >= 0) ||
        (auAfter && auAfter.checked && !auAfter.list.some((x) => (p.id && lc(x.id) === lc(p.id)) || sameProgram(x, p))));
    });
    const mk = vendor(obj(obj(latest).device).manufacturer);
    steps.forEach((st) => {
      const kb = obj(KB.updateSteps)[st.key] || {};
      st.label = st.key === 'drivers' && mk ? mk + ' drivers and firmware' : kb.label || st.key;
      st.help = kb.help || '';
      st.noop = updNoop(st);
      st.resolved = false;
      if (!after) return;
      if (st.key === 'windows-updates' || st.key === 'macos-updates') st.resolved = after.updates.scanned === true;
      else if (st.key === 'app-store') st.resolved = true;
      else if (st.key === 'win11') st.resolved = !after.isMac && num(after.os.build) >= 22000;
    });

    // What is left: failed programs and steps that a later scan does not show as sorted out.
    const todo = [];
    programs.forEach((p) => {
      if (p.result !== 'failed' || p.resolved) return;
      const verb = p.action === 'remove' ? 'remove' : 'update';
      const msg = sentence(p.message.replace(/^could not (remove|update|uninstall) it\b\s*(\([^)]*\))?\s*[.:;,]?\s*/i, '').trim());
      todo.push({ program: p, text: 'Could not ' + verb + ' ' + p.name + (msg ? ': ' + lcFirst(msg) : ''), note: 'I could not ' + verb + ' ' + p.name + ' automatically' + (msg ? ': ' + lcFirst(msg) : '.') });
    });
    steps.forEach((st) => {
      if (st.resolved || st.state === 'done') return;
      const msg = sentence(st.message);
      let text = st.label;
      if (st.state === 'started') {
        if (st.key === 'win11') text = after ? 'The upgrade to Windows 11 was started but has not finished' : 'Let the upgrade to Windows 11 finish';
        else if (st.key === 'macos-updates') text = 'Finish installing the macOS updates';
        else if (st.key === 'app-store') text = 'Finish the App Store updates';
      }
      text += msg ? ': ' + msg : st.state === 'failed' ? ': did not work.' : st.state === 'attention' ? ': needs a second look.' : '';
      // System updates that a recommendation already asks for get the message added there.
      const sys = st.key === 'windows-updates' || st.key === 'macos-updates';
      todo.push({ text, rec: st.key === 'win11' ? 'win11-upgrade' : sys ? 'updates-install' : null, urgent: sys && st.state !== 'started',
        note: st.key === 'win11' ? 'The upgrade was started during the visit' + (after ? ' but has not finished' : '') + (msg ? ': ' + msg : '.')
          : sys ? (st.state === 'started' ? 'Started during the visit' : 'Tried during the visit') + (msg ? ': ' + msg : '.') : '' });
    });
    return {
      runs: runs.length,
      startedAt: runs[0].startedAt, finishedAt: last.finishedAt || last.startedAt,
      date: fmtLongDay(runs[0].startedAt), lastDate: fmtLongDay(last.finishedAt || last.startedAt),
      computer: last.computer,
      restartNeeded: last.restartNeeded,
      restartPending: last.restartNeeded && !after,
      afterScan: !!after,
      win11Started: steps.some((st) => st.key === 'win11' && (st.state === 'started' || st.state === 'done')),
      programs, steps, todo, ignored
    };
  }

  // "What I did" lines for the update step's system steps, merged with the lines from comparing
  // the scans so nothing is said twice: the scans' own lines about Windows and macOS updates are
  // more specific, and the log's restore point replaces the one the scans found.
  function updateStepLines(log, list, s) {
    if (!log) return list;
    const restoreDone = log.steps.some((x) => x.key === 'restore-point' && x.state === 'done');
    const out = list.filter((c) => !(restoreDone && c.id === 'restore'));
    const has = (...ids) => out.some((c) => ids.indexOf(c.id) >= 0);
    const lines = [];
    let restore = null;
    log.steps.forEach((st) => {
      const done = st.state === 'done';
      let text = '';
      if (st.key === 'restore-point') {
        if (done) restore = { id: 'restore', kind: 'improved', text: st.noop ? 'Checked that there was a recent restore point before changing anything' : 'Made a restore point before changing anything' };
      } else if (st.key === 'windows-updates') {
        if (!has('os', 'updates', 'updates-pending')) {
          if (done) text = st.noop ? 'Checked Windows Update: no updates were waiting' : 'Installed Windows updates';
          else if (st.state === 'attention' && /^installed [1-9]/i.test(st.message)) text = 'Installed Windows updates';
        }
      } else if (st.key === 'office') {
        if (done && !(st.noop && /not installed/i.test(st.message))) text = st.noop ? 'Checked Microsoft Office: it was already up to date' : 'Updated Microsoft Office';
      } else if (st.key === 'drivers') {
        const mk = vendor(s.device.manufacturer);
        if (done) text = st.noop ? 'Checked for ' + (mk ? mk + ' ' : '') + 'driver and firmware updates: none were needed' : 'Updated ' + (mk ? mk + ' ' : 'the ') + 'drivers and firmware';
      } else if (st.key === 'win11') {
        if ((done || st.state === 'started') && !out.some((c) => c.id === 'os' && /^Upgraded Windows/.test(c.text))) text = 'Started the upgrade to Windows 11';
      } else if (st.key === 'macos-updates') {
        if (!has('os', 'updates', 'updates-pending')) {
          if (done) text = st.noop ? 'Checked for macOS updates: none were waiting' : 'Installed macOS updates';
          else if (st.state === 'started') text = 'Started installing macOS updates';
        }
      } else if (st.key === 'winget') {
        if (done) text = 'Repaired winget, Windows\' app installer, so programs can be updated';
      } else if (st.key === 'app-store') {
        if (done) text = st.noop ? 'Checked the App Store: no app updates were waiting' : 'Updated apps from the App Store';
        else if (st.state === 'started') text = 'Started the App Store updates';
      }
      if (text) lines.push({ id: 'upd-' + st.key, text, kind: 'improved' });
    });
    let at = 0;
    while (at < out.length && (out[at].id === 'os' || out[at].id === 'updates')) at++;
    out.splice(at, 0, ...lines);
    if (restore) out.unshift(restore);
    return out;
  }

  // The computer as the update step left it, for the recommendations when no scan was made after
  // it: programs it removed are gone, programs it updated have their new version, and system
  // updates it installed are no longer waiting. Nothing else is assumed.
  function afterUpdateStep(s, log) {
    const p = JSON.parse(JSON.stringify(s));
    const done = (action) => log.programs.filter((x) => x.action === action && x.result === 'done');
    const gone = done('remove');
    const upd = done('update');
    // Startup items of a removed program go with it ("Driver Booster", "com.mackeeper.Helper").
    const startOf = (x) => gone.some((g) => sameProgram({ name: x.name || String(x) }, g) || (alnum(baseName(g.name)).length >= 5 && alnum(x.name || x).indexOf(alnum(baseName(g.name))) >= 0));
    p.software.apps = p.software.apps.filter((a) => !gone.some((g) => sameProgram(a, g))).map((a) => {
      const x = upd.find((y) => sameProgram(a, y));
      return x && x.available ? Object.assign({}, a, { version: x.available }) : a;
    });
    p.software.startup = p.software.startup.filter((x) => !startOf(x));
    p.software.launchItems = p.software.launchItems.filter((x) => !startOf(x));
    if (p.software.appUpdates && Array.isArray(p.software.appUpdates.list)) {
      p.software.appUpdates.list = p.software.appUpdates.list.filter((x) => !(x && typeof x === 'object') ||
        !gone.concat(upd).some((y) => (y.id && lc(x.id) === lc(y.id)) || sameProgram({ name: String(x.name || '') }, y)));
    }
    const sys = log.steps.find((x) => x.key === (p.isMac ? 'macos-updates' : 'windows-updates') && x.state === 'done');
    if (sys) p.updates.pending = [];
    return p;
  }

  // Recommendations for what the update step left: one for the failed or unfinished items, and a
  // restart when one is needed and no scan was made after it. A program a recommendation already
  // names (unwanted, outdated, to update) gets the reason added to that one instead.
  function updateRecs(recs, log, s) {
    if (!log) return recs;
    const out = recs.slice();
    const review = appReview(s);
    const au = appUpdateReview(s);
    const recFor = (x) => (isUnwanted(x) ? 'pups' : isUnusual(x) ? 'unusual-apps' : x.kind === 'old' ? 'old-software' : x.kind === 'remote' ? 'remote-tools' : null);
    const steps = [];
    let urgent = false;
    log.todo.forEach((t) => {
      let target = t.rec || null;
      const p = t.program;
      if (p && p.action === 'remove') { const f = review.find((x) => sameProgram(x, p)); target = f ? recFor(f) : null; }
      else if (p && au && au.checked && au.list.some((x) => (p.id && lc(x.id) === lc(p.id)) || sameProgram(x, p))) target = 'app-updates';
      const i = target ? out.findIndex((r) => r.id === target) : -1;
      if (i >= 0) {
        out[i] = Object.assign({}, out[i], { steps: arr(out[i].steps).concat([t.note || t.text]) });
        return;
      }
      steps.push(t.text);
      if (t.urgent) urgent = true;
    });
    if (steps.length) {
      out.push({ id: 'update-followup', priority: urgent ? 'urgent' : 'soon', title: 'Finish the updates and clean-up', tech: '', steps,
        body: (steps.length === 1 ? 'One thing' : 'A few things') + ' did not finish when I updated the computer and removed programs. ' + (steps.length === 1 ? 'It is' : 'They are') + ' worth sorting out:' });
    }
    if (log.restartPending && !out.some((r) => r.id === 'reboot')) {
      out.push({ id: 'reboot', priority: 'soon', title: 'Restart to finish installing updates', tech: '', steps: [],
        body: 'Some of the updates installed during the visit only take effect after a restart. Save any open work, then restart the computer.' });
    }
    const order = { urgent: 0, soon: 1, optional: 2 };
    return out.map((r, i) => [r, i]).sort((a, b) => (order[a[0].priority] - order[b[0].priority]) || a[1] - b[1]).map((x) => x[0]);
  }

  // ------------------------------------------------------- recommendations

  function recommend(s, ref) {
    const recs = [];
    const add = (r) => recs.push(Object.assign({ steps: [], tech: '' }, r));
    const os = osInfo(s, ref);
    const list = checks(s, ref);
    const c = {};
    list.forEach((x) => { c[x.id] = x; });
    const mac = s.isMac;
    const deviceName = mac ? os.upgrade.model.name : 'this PC';
    const laptop = s.device.chassis === 'laptop';
    const bs = browserReview(s, ref, os);
    // Set when the computer's own system is out of (or nearly out of) security updates:
    // { why, now, advised }: now = updates have already stopped; advised = buying advice was already given.
    let retire = null;

    // macOS 13 and later call it System Settings, laid out differently.
    const settings13 = mac && cmpVer(macKey(s.os.version) || '0', '13') >= 0;
    // ---- Operating system
    if (mac) {
      const up = os.upgrade;
      if (up.known) {
        const ts = up.targetSupport || { state: 'yes' };
        if (ts.state === 'no') {
          retire = { why: 'it can no longer get security updates', now: true, advised: true };
          add({
            id: 'mac-unsupported', priority: 'urgent',
            title: 'This Mac can no longer get security updates',
            body: 'The newest system this ' + up.model.name + ' can run is ' + up.targetName + ', and Apple stopped releasing security fixes for it in ' + ts.text + '. The Mac still works, but new security holes will not be fixed, and more websites and apps will stop working on it over time.',
            steps: [
              'Use a web browser that still gets security fixes (see the browser recommendation).',
              'Do banking, shopping and other sensitive tasks on a phone, tablet or newer computer when you can.',
              'Plan to replace it. Any Mac with Apple silicon (M1 or newer) runs the current macOS; a refurbished M1 or M2 MacBook Air is good value.',
              'Other options to ask me about: installing a free, supported system such as Linux Mint, or running a newer macOS with OpenCore Legacy Patcher (unofficial and best for tech-savvy owners).'
            ],
            tech: 'OpenCore Legacy Patcher supports many 2008+ Macs, but 2011-and-older GPUs are non-Metal: expect no graphics acceleration in places and rough edges. Linux Mint runs well on these if an SSD is fitted.'
          });
        } else if (ts.state === 'ending' || (ts.state === 'yes' && ts.end && (ts.end - ref) / DAY < 900)) {
          if (ts.state === 'ending') retire = { why: 'Apple is expected to stop its security updates around ' + ts.text.replace(' (expected)', ''), now: false, advised: false };
          add({
            id: 'mac-support-ending', priority: ts.state === 'ending' ? 'soon' : 'optional',
            title: 'Plan ahead: updates for this Mac end around ' + ts.text.replace(' (expected)', ''),
            body: up.targetName + ' is the newest system this ' + up.model.name + ' can run. Apple is expected to stop its security fixes around ' + ts.text.replace(' (expected)', '') + '. Nothing to do now, but budget for a replacement around then.',
            tech: up.target === '26' ? 'Apple has said Intel Macs on Tahoe will get security updates for at least three years. macOS 27 needs Apple silicon.' : ''
          });
        }
        if (!up.atNewest) {
          const curSupported = os.support.state === 'yes' || os.support.state === 'ending';
          const ver = macKey(s.os.version) || '0';
          const steps = [
            'Back up first (Time Machine to an external drive).',
            cmpVer(ver, '13') >= 0 ? 'Apple menu > System Settings > General > Software Update, and choose ' + up.targetName + '. If it is not offered there, get it from Apple\'s "How to download and install macOS" page (support.apple.com/102662).'
              : cmpVer(ver, '10.14') >= 0 ? 'Apple menu > System Preferences > Software Update, and choose ' + up.targetName + '. If it is not offered there, get it from Apple\'s "How to download and install macOS" page (support.apple.com/102662).'
                : 'Get the installer from Apple\'s "How to download and install macOS" page (support.apple.com/102662).',
            'Allow an hour or two; the Mac restarts several times.'
          ];
          const apps32 = s.software.apps.filter((a) => a.is32bit === true).map((a) => a.name);
          if (apps32.length && cmpVer(up.target, '10.15') >= 0) steps.push('These older 32-bit apps will stop working after the upgrade: ' + joinList(apps32, 8) + '.');
          add({
            // Urgent only when the system it is on no longer gets security fixes.
            id: 'mac-upgrade', priority: curSupported ? (os.support.state === 'ending' ? 'soon' : 'optional') : ts.state === 'no' ? 'soon' : 'urgent',
            title: 'Upgrade to ' + up.targetName,
            body: 'This Mac is on ' + os.short + ' but can run ' + up.targetName + ', which is free from Apple. ' +
              (ts.state === 'no' ? 'It is also past Apple\'s support, but it is newer, safer, and works with more apps and websites.'
                : os.support.state === 'yes' ? os.short + ' still gets security fixes, so there is no rush; the upgrade brings new features and keeps the Mac current for longer.'
                  : os.support.state === 'ending' ? os.short + ' gets security fixes for now, but not for much longer.'
                    : 'It gets security fixes that ' + os.short + ' no longer does.'),
            steps
          });
        }
      }
      if (KB.macKnownIssues[s.device.modelId]) {
        add({ id: 'mac-known-issue', priority: 'optional', title: 'Known issue with this model', body: KB.macKnownIssues[s.device.modelId] + ' Keep backups current.' });
      }
    } else {
      const sup = os.support.state;
      const rel = os.rel;
      const up = os.upgrade;
      const elig = up.elig;
      if (rel && num(s.os.build) < 10240) {
        if (!(elig && up.possible)) retire = { why: rel.product + ' no longer gets security updates', now: true, advised: false };
        add({
          id: 'win-old', priority: 'urgent',
          title: rel.product + ' stopped getting security updates in ' + fmtEnd(rel.end),
          body: rel.product + ' has not had security fixes since ' + fmtEnd(rel.end) + ', and current browsers and apps no longer support it. It should not be used for banking, email or shopping.',
          steps: elig && up.possible
            ? ['This PC appears to meet Windows 11\'s requirements: a clean install of Windows 11 is possible (back up first).']
            : ['Replace this PC, or', 'install a free, supported system such as ChromeOS Flex or Linux Mint to keep using the hardware safely.']
        });
      } else if (rel && rel.product === 'Windows 10') {
        if (!(elig && up.possible)) retire = { why: 'it cannot run Windows 11, and Windows 10 updates end on ' + (os.support.esuText || 'October 12, 2027'), now: false, advised: false };
        if (rel.version !== '22H2') {
          add({ id: 'win10-version', priority: 'urgent', title: 'Update Windows 10 to version 22H2',
            body: 'Version ' + (s.os.displayVersion || rel.version) + ' stopped getting fixes in ' + fmtEnd(rel.end) + '. Version 22H2 is the final Windows 10 release and the only one covered by Extended Security Updates.',
            steps: ['Settings > Update & Security > Windows Update, or use Microsoft\'s Windows 10 Update Assistant.'] });
        }
        if (elig && up.possible) {
          add({
            id: 'win11-upgrade', priority: 'urgent', title: 'Upgrade to Windows 11 (free)',
            body: 'Windows 10 reached the end of support on October 14, 2025. This PC meets Windows 11\'s requirements' + (elig.verdict === 'fixable' ? ' once ' + joinList(elig.fixable) + ' is fixed in the firmware settings' : '') + ', so the upgrade is free and keeps it protected.',
            steps: ['Back up first.', 'Settings > Update & Security > Windows Update > Upgrade to Windows 11, or use the Windows 11 Installation Assistant (microsoft.com/software-download/windows11).'],
            tech: elig.verdict === 'fixable' ? 'Convert the disk to GPT with mbr2gpt /convert /allowFullOS, then switch firmware to UEFI and turn on Secure Boot.' : ''
          });
        } else if (sup === 'esu') {
          add({
            id: 'win10-esu-plan', priority: 'soon',
            title: 'Windows 10 updates end October 12, 2027: plan a replacement',
            body: 'This PC is getting Windows 10 Extended Security Updates, which run until ' + (os.support.esuText || 'October 12, 2027') + '. It cannot run Windows 11' + (elig && elig.blockers.length ? ' (' + joinList(elig.blockers) + ')' : '') + ', so plan to replace it before then, or switch it to a free system such as ChromeOS Flex or Linux Mint.',
            tech: 'Windows 11 can be forced onto unsupported hardware, but Microsoft does not guarantee updates there; not recommended for non-technical owners.'
          });
        } else if (rel.version === '22H2') {
          add({
            id: 'win10-esu', priority: 'urgent',
            title: 'Turn on Windows 10 Extended Security Updates',
            body: 'Windows 10 support ended on October 14, 2025 and this PC is not getting security updates. Enrolling in the free consumer Extended Security Updates program brings back security fixes until October 12, 2027.' + (elig && elig.blockers.length ? ' This PC cannot run Windows 11 (' + joinList(elig.blockers) + '), so plan to replace it before then.' : ''),
            steps: [
              'Settings > Update & Security > Windows Update > "Enroll now" (if the option appears).',
              'It is free when signed in with a Microsoft account and Windows Backup is syncing settings; 1,000 Microsoft Rewards points or a one-time fee also work.',
              'Then run Windows Update until nothing is left.'
            ]
          });
        }
      } else if (rel && rel.product === 'Windows 11' && !up.atNewest && (sup === 'no' || sup === 'ending')) {
        add({
          id: 'win11-feature', priority: sup === 'no' ? 'urgent' : 'soon',
          title: 'Install the latest Windows 11 version',
          body: 'Windows 11 version ' + (s.os.displayVersion || rel.version) + (sup === 'no' ? ' stopped getting security updates on ' : ' stops getting security updates on ') + os.support.text + '. The free update to version ' + KB.winLatest.version + ' is in Windows Update.',
          steps: ['Settings > Windows Update > Check for updates, then install the "Feature update to Windows 11, version ' + KB.winLatest.version + '" (or newer).']
        });
      }
    }

    // ---- Updates
    if (c['updates-pending'] && c['updates-pending'].status === 'warn') {
      const titles = s.updates.pending.map((p) => p.title).filter(Boolean);
      add({ id: 'updates-install', priority: 'urgent', title: titles.length === 1 ? 'Install the waiting update' : 'Install the ' + plural(titles.length, 'waiting update'),
        body: 'Updates fix security holes. These were waiting: ' + joinList(titles, 5) + '.',
        steps: [mac ? 'Apple menu > ' + (settings13 ? 'System Settings > General > Software Update' : cmpVer(macKey(s.os.version), '10.14') >= 0 ? 'System Preferences > Software Update' : 'App Store > Updates') + '.' : 'Settings > Windows Update > Download & install (or Install all). (Windows 10: Settings > Update & Security > Windows Update.)'] });
    }
    if (c['updates-auto'] && c['updates-auto'].status !== 'pass') {
      add({ id: 'updates-auto', priority: 'soon', title: 'Turn automatic updates back on',
        body: 'Automatic updates are ' + lc(c['updates-auto'].value) + '. With them on, security fixes install without anyone having to remember.',
        steps: [mac ? (settings13 ? 'System Settings > General > Software Update > click the (i) next to Automatic Updates and turn on all the options.' : 'Software Update preferences: tick "Automatically keep my Mac up to date" and "Install system data files and security updates".') : 'Settings > Windows Update: resume updates and leave them on (Windows 10: Settings > Update & Security > Windows Update). If Windows Update says some settings are managed, or will not start, ask someone who knows computers.'] });
    }
    if (c.reboot && c.reboot.status === 'warn') add({ id: 'reboot', priority: 'soon', title: 'Restart to finish installing updates', body: 'Some updates only take effect after a restart. Restarting once a week is a good habit.' });

    // ---- Protection
    if (c.antivirus && c.antivirus.defender) {
      const age = num(s.security.defender.signatureAgeDays);
      add({ id: 'antivirus', priority: 'urgent', title: 'Update Microsoft Defender\'s virus list',
        body: 'Microsoft Defender is on, but its virus list is ' + (age > 1 ? age + ' days old' : 'out of date') + '. Connect to the internet so it updates.',
        steps: ['Windows Security > Virus & threat protection > Protection updates > "Check for updates".'] });
      const off = s.security.antivirus.filter((a) => !a.enabled && !/defender/i.test(a.name)).map((a) => a.name);
      if (off.length) add({ id: 'antivirus-leftover', priority: 'optional', title: 'Remove the expired antivirus (' + joinList(off) + ')', body: 'It is no longer protecting the PC and tends to show pop-ups asking for payment. Microsoft Defender is already on.' });
    } else if (c.antivirus && (c.antivirus.status === 'fail' || c.antivirus.status === 'warn') && !mac) {
      const off = s.security.antivirus.filter((a) => (!a.enabled || !a.upToDate) && !/defender/i.test(a.name)).map((a) => a.name);
      add({ id: 'antivirus', priority: 'urgent', title: 'Get virus protection working',
        body: off.length ? joinList(off) + ' looks expired or out of date, so it is not really protecting the PC. Uninstall it so the built-in, free Microsoft Defender takes over automatically.' : 'No up-to-date antivirus was found. Microsoft Defender is built in and free; turn it on in Windows Security.',
        steps: ['Windows Security > Virus & threat protection: make sure real-time protection is on and run "Check for updates".'] });
    } else if (!mac) {
      const off = s.security.antivirus.filter((a) => !a.enabled && !/defender/i.test(a.name)).map((a) => a.name);
      if (off.length) add({ id: 'antivirus-leftover', priority: 'optional', title: 'Remove the expired antivirus (' + joinList(off) + ')', body: 'It is no longer protecting the PC and tends to show pop-ups asking for payment. Microsoft Defender is already active and is enough for most people.' });
    }
    if (mac && c.antivirus && c.antivirus.status === 'warn') {
      add({ id: 'mac-malware', priority: 'soon', title: 'Add a second opinion for malware',
        body: 'Apple\'s built-in malware list on this Mac is no longer updated. Running a free scan now and then with Malwarebytes for Mac (if it still supports this macOS version) helps catch adware and scams.' });
    }
    if (c.firewall && (c.firewall.status === 'fail' || c.firewall.status === 'warn')) {
      add({ id: 'firewall', priority: mac ? 'soon' : 'urgent', title: 'Turn on the firewall',
        body: 'The firewall blocks unwanted incoming connections, which matters most on public Wi-Fi.',
        steps: [mac ? (settings13 ? 'System Settings > Network > Firewall: turn it on.' : 'System Preferences > Security & Privacy > Firewall > Turn On Firewall.') : 'Windows Security > Firewall & network protection: turn it on for all networks.'] });
    }
    if (c.encryption && c.encryption.status === 'warn' && /off|suspend/i.test(c.encryption.value) || (c.encryption && c.encryption.status === 'info' && /^off$/i.test(c.encryption.value))) {
      add({ id: 'encryption', priority: /suspend/i.test(c.encryption.value) ? 'soon' : 'optional', title: 'Turn on disk encryption (' + (mac ? 'FileVault' : 'BitLocker / Device encryption') + ')',
        body: 'Encryption keeps your files private if the computer is lost or stolen. Write down the recovery key and keep it somewhere safe, or save it to your ' + (mac ? 'Apple' : 'Microsoft') + ' account: without it, files cannot be recovered if the password is forgotten.',
        steps: [mac ? (settings13 ? 'System Settings > Privacy & Security > FileVault > Turn On.' : 'System Preferences > Security & Privacy > FileVault > Turn On FileVault.') : 'Settings > Privacy & security > Device encryption (Windows 10: Settings > Update & Security > Device encryption), or Control Panel > BitLocker Drive Encryption.'] });
    }
    if (c['secure-boot'] && c['secure-boot'].status === 'warn') add({ id: 'secure-boot', priority: 'optional', title: 'Turn on Secure Boot', body: 'Secure Boot stops some of the nastiest malware from loading before Windows starts. It is a firmware (BIOS) setting.', tech: c['secure-boot'].value.indexOf('legacy') >= 0 ? 'Needs GPT disk (mbr2gpt) and UEFI mode first.' : '' });
    if (c.uac && c.uac.status !== 'pass') add({ id: 'uac', priority: 'urgent', title: 'Turn User Account Control back on', body: 'It asks before programs make system changes, which helps stop malware.' });
    if (c['defender-extras'] && c['defender-extras'].status === 'warn') {
      add({ id: 'defender-extras', priority: 'soon', title: 'Turn on Microsoft Defender\'s extra protection',
        body: 'Microsoft Defender has ' + lcFirst(c['defender-extras'].value.replace(/^Off: /, '')) + ' turned off. ' +
          'Tamper protection stops harmful programs from switching Defender off; blocking unwanted apps stops the adware and fake "PC cleaners" that come with downloads.',
        steps: ['Windows Security, then Virus & threat protection, then Manage settings: Tamper Protection on.',
          'Windows Security, then App & browser control, then Reputation-based protection settings: Potentially unwanted app blocking on (Block apps and Block downloads).'] });
    }
    if (c.smartscreen && c.smartscreen.status === 'warn') add({ id: 'smartscreen', priority: 'soon', title: 'Turn SmartScreen back on',
      body: 'SmartScreen warns before a downloaded program or file that is unknown or unsafe opens, which helps stop fake installers and scam "support" tools.',
      steps: ['Windows Security, then App & browser control, then Reputation-based protection settings: Check apps and files on.'] });
    if (c.smb1 && c.smb1.status === 'fail') add({ id: 'smb1', priority: 'soon', title: 'Turn off SMBv1', body: 'This decades-old file-sharing protocol was used by the WannaCry ransomware. Nothing at home should need it.', steps: ['Windows Features: untick "SMB 1.0/CIFS File Sharing Support".'] });
    if (c.sip && c.sip.status !== 'pass') add({ id: 'sip', priority: 'urgent', title: 'Turn System Integrity Protection back on', body: 'It protects core macOS files from tampering. It is turned on from Recovery mode (csrutil enable).' });
    if (mac && c['mac-parts'] && c['mac-parts'].status === 'warn') {
      const md = String(s.os.scripting) === 'mobiledevice';
      const said = updText(s.os.scriptingSaid, 200);
      add({ id: 'mac-parts', priority: 'soon', title: 'Repair a damaged part of macOS',
        body: (md ? 'This Mac\'s part for connecting iPhones and iPads (MobileDevice) is a copy made for a newer macOS, most likely put there by a program that works with iPhones. ' +
          'It stops some parts of macOS from starting, and programs that use them can fail.'
          : 'A part of macOS (JavaScript for Automation) does not start on this Mac, so programs that use it can fail.') +
          ' Because of it, this check-up could not read browser extensions or look for program updates, and the update step could not run.',
        steps: ['Install the newest macOS this Mac can run: it brings matching parts.',
          'If it already has the newest: start the Mac from Recovery (hold Command and R while it starts) and choose Reinstall macOS. This keeps files, apps and settings.'],
        tech: 'osascript -l JavaScript does not start' + (said ? ': ' + said : '') + (md ? ' (JavaScriptOSA loads WebInspector, which loads /System/Library/PrivateFrameworks/MobileDevice.framework).' : '.') });
    }
    if (c.gatekeeper && c.gatekeeper.status === 'fail') add({ id: 'gatekeeper', priority: 'urgent', title: 'Turn Gatekeeper back on', body: 'Gatekeeper checks apps before they open. With it off, any downloaded app can run.', steps: [cmpVer(macKey(s.os.version) || '0', '15') >= 0 ? 'System Settings > Privacy & Security > Allow applications from: choose App Store, or App Store and known developers. If that does not fix it, ask someone who knows Macs.' : 'In Terminal: sudo spctl --master-enable'] });

    // ---- Accounts & remote access
    if (c['auto-login'] && c['auto-login'].status !== 'pass') {
      add({ id: 'auto-login', priority: c['auto-login'].status === 'fail' ? 'urgent' : 'soon', title: 'Require a password to sign in',
        body: 'The computer signs in by itself, so anyone who opens it gets straight to your email and files.' + (c['auto-login'].status === 'fail' ? ' The password is also stored in plain text where any program can read it.' : ''),
        steps: [mac ? (settings13 ? 'System Settings > Users & Groups > Automatically log in as: Off.' : 'System Preferences > Users & Groups > Login Options > Automatic login: Off.') : 'Run netplwiz and tick "Users must enter a user name and password" (or remove the auto-logon settings).'] });
    }
    if (c.guest && c.guest.status === 'warn') add({ id: 'guest', priority: 'optional', title: 'Turn off the guest account', body: 'A guest account lets anyone use the computer without a password.' });
    const adm = adminReview(s, ref);
    if (adm.unused.length) {
      const q = (r) => '"' + r.name + '"';
      const one = adm.unused.length === 1;
      const keep = adm.kept ? [adm.kept] : adm.active.filter((r) => r.state === 'used');
      const builtin = adm.unused.filter((r) => r.builtin);
      add({ id: 'unused-admins', priority: 'soon',
        title: one ? 'Remove the unused administrator account ' + q(adm.unused[0]) : 'Remove administrator accounts that are not used',
        body: 'Administrator accounts can install programs and change any setting, so one that nobody uses is an extra way in, especially if its password is old or known to others. ' +
          (one ? 'This one has' : 'These have') + ' not been used in over 6 months: ' + joinList(adm.unused.map((r) => q(r) + ' (' + r.text + ')'), 8) + '.' +
          (keep.length === 1 ? ' Keep ' + q(keep[0]) + (adm.kept ? ', the most recently used,' : ', which is in use,') + ' as the administrator.' :
            keep.length ? ' Keep ' + joinList(keep.map(q), 8) + ', which are in use.' : ''),
        steps: mac ? [
          'Check with the owner that nobody still needs ' + (one ? 'it' : 'them') + '.',
          cmpVer(macKey(s.os.version), '13') >= 0 ? (one ? 'To remove it' : 'To remove one') + ': System Settings > Users & Groups > click (i) next to the account > Delete User. If unsure, choose to save the home folder as a disk image.'
            : (one ? 'To remove it' : 'To remove one') + (settings13 ? ': System Settings > Users & Groups > click (i) next to the account > Delete User. If unsure, choose to save the home folder in a disk image.' : ': System Preferences > Users & Groups > click the lock > select the account > click the minus (-) button. If unsure, choose to save the home folder in a disk image.'),
          (one ? 'To keep it' : 'To keep one') + ' without administrator rights instead: turn off "Allow user to administer this computer" for it.'
        ] : [
          'Check with the owner that nobody still needs ' + (one ? 'it' : 'them') + ', and copy anything wanted from the account\'s folder in C:\\Users.',
          (one ? 'To remove it' : 'To remove one') + ': Settings > Accounts > Other users (Family & other users on Windows 10) > choose the account > Remove.',
          (one ? 'To keep it' : 'To keep one') + ' without administrator rights instead: choose Change account type > Standard User.'
        ].concat(builtin.map((r) => 'The built-in ' + q(r) + ' account is turned off rather than removed: open Command Prompt as administrator and type: net user "' + r.name + '" /active:no')) });
    }
    if (c['remote-services'] && c['remote-services'].status === 'warn') {
      add({ id: 'remote-services', priority: 'soon', title: 'Turn off remote access you do not use',
        body: c['remote-services'].value.replace(/ \(File Sharing is on\)$/, '') + '. This lets others connect to the computer over the network. Turn it off unless you use it.',
        steps: [mac ? (settings13 ? 'System Settings > General > Sharing: turn off the services you do not use.' : 'System Preferences > Sharing: untick the services you do not use.') : 'Settings > System > Remote Desktop: Off.'] });
    }
    const tools = remoteTools(s);
    if (tools.length) {
      add({ id: 'remote-tools', priority: 'soon', title: 'Check the remote-control apps: ' + joinList(tools),
        body: 'These apps let someone control the computer over the internet. They have honest uses, but scammers often install them during fake "tech support" calls. If you do not use them, uninstall them. Remember: Microsoft, Apple and your bank will never call you out of the blue to fix your computer.' });
    }

    // ---- Apps & browsers
    const frozen = bs.filter((b) => b.state === 'frozen');
    const oldB = bs.filter((b) => b.state === 'old');
    const esrInfo = (s.isMac ? KB.browserLimits.macos['Mozilla Firefox'] : KB.browserLimits.windows['Mozilla Firefox']).map((r) => r[3]).find(Boolean);
    const osv = s.isMac ? macKey(s.os.version) : num(s.os.build);
    const esrEra = esrInfo && (s.isMac ? cmpVer(osv, '10.12') >= 0 && cmpVer(osv, '10.14') <= 0 : osv >= 7600 && osv <= 9600);
    if (esrEra) {
      const until = endOf(esrInfo.until);
      const hasEsr = bs.some((b) => b.name === 'Mozilla Firefox' && (b.state === 'ok' || b.state === 'update'));
      if (ref <= until) {
        add({
          id: 'browser-esr', priority: hasEsr && !frozen.length ? 'soon' : 'urgent',
          title: hasEsr ? 'Keep using Firefox ESR and make it the default browser' : 'Use Firefox ESR as the web browser',
          body: (frozen.length ? joinList(frozen.map((b) => b.short + ' ' + b.version.split(' ')[0])) + (frozen.length === 1 ? ' no longer gets' : ' no longer get') + ' security fixes on ' + os.short + '. ' : '') +
            'Firefox ESR ' + esrInfo.esr + ' is the last mainstream browser still being patched for this system. Mozilla currently plans fixes until about ' + fmtEnd(esrInfo.until) + ' (they have extended this several times). After that, no supported browser will be left for this system.',
          steps: (hasEsr ? [] : ['Download Firefox ESR from mozilla.org/firefox/enterprise (choose the ESR version), or install Firefox and let it update to ' + esrInfo.esr + ' ESR.'])
            .concat(frozen.length ? [(function () { const rm = frozen.filter((b) => b.name !== 'Safari').map((b) => b.short); const saf = rm.length < frozen.length; return (rm.length ? 'Uninstall ' + joinList(rm) + (saf ? ', and stop using Safari (it cannot be removed),' : '') : 'Stop using Safari (it cannot be removed)') + ' so an out-of-date browser is not opened by accident.'; })()] : [])
            .concat(['Set Firefox as the default browser.'])
        });
      } else {
        add({ id: 'browser-none', priority: 'urgent', title: 'No web browser still gets security fixes on this system',
          body: 'Firefox ESR ' + esrInfo.esr + ' was the last one, and its fixes ended around ' + fmtEnd(esrInfo.until) + '. Browsing the web on this computer is now risky; see the system recommendation.' });
      }
    } else if (frozen.length) {
      const good = bs.filter((b) => b.state === 'ok' || b.state === 'update');
      add({ id: 'browser-frozen', priority: 'urgent', title: 'Stop using ' + joinList(frozen.map((b) => b.short)) + ' on this computer',
        body: joinList(frozen.map((b) => b.short + ' ' + b.version.split(' ')[0] + ': ' + b.note)) + '.' +
          (good.length ? ' Use ' + joinList(good.map((b) => b.short)) + ' instead.' : (s.isMac && cmpVer(osv, '10.15') >= 0 ? ' The current Firefox still supports this macOS version: install it from mozilla.org and make it the default.' : '')) });
    }
    if (oldB.length) {
      add({ id: 'browser-update', priority: 'soon', title: 'Update ' + joinList(oldB.map((b) => b.short)),
        body: joinList(oldB.map((b) => b.short + ' ' + b.version.split(' ')[0] + ' is ' + b.note)) + '. Browsers are the main way attacks arrive, so keep them current.',
        steps: ['Open the browser\'s menu > Help > About to trigger an update, then restart it.'] });
    }
    const review = appReview(s);
    const howRemove = mac ? 'To remove an app: open Finder > Applications and drag it to the Trash. If it came with its own uninstaller (MacKeeper does), use that instead.'
      : 'To remove a program: Settings > Apps > Installed apps (Apps & features on Windows 10), click the three dots (or the program) and choose Uninstall.';
    const unwanted = review.filter(isUnwanted);
    if (unwanted.length) {
      add({ id: 'pups', priority: 'soon', title: 'Remove unwanted programs: ' + joinList(unwanted.map((x) => x.name)),
        body: 'These "cleaner", "optimizer" or toolbar programs tend to slow the computer down, show scary pop-ups, or push paid upgrades. They are not needed.',
        steps: unwanted.filter((x) => x.kind === 'flag').map((x) => x.name + ': ' + x.why + '.').concat([howRemove]) });
    }
    const unusual = review.filter(isUnusual);
    if (unusual.length) {
      const one = unusual.length === 1;
      add({ id: 'unusual-apps', priority: 'soon',
        title: one ? 'Remove "' + unusual[0].name + '" unless someone uses it' : 'Remove these unusual programs unless someone uses them',
        body: one ? 'This program is not typical for a home computer. If nobody knows what it is or uses it, remove it.'
          : 'These programs are not typical for a home computer. If nobody knows what one is or uses it, remove it.',
        steps: unusual.map((x) => x.name + ': ' + x.why + '.').concat([howRemove]) });
    }
    const old = oldSoftware(s);
    if (old.length) add({ id: 'old-software', priority: 'soon', title: 'Remove or update outdated software', body: 'These programs no longer get security fixes or have known holes:', steps: old.map((o) => o.name + (o.version && /version/i.test(o.why) ? ' (version ' + o.version + ')' : '') + ': ' + o.why + '.') });

    // ---- Browsers
    const HOW_ADDON = {
      Chrome: 'In Chrome: click the three dots at the top right, then Extensions > Manage Extensions, and click Remove.',
      Edge: 'In Edge: click the three dots at the top right, then Extensions > Manage extensions, and click Remove.',
      Brave: 'In Brave: click the menu at the top right, then Extensions, and click Remove.',
      Firefox: 'In Firefox: click the menu (three lines) at the top right, then Add-ons and themes. Click the three dots next to the extension and choose Remove.'
    };
    const HOW_NOTIFY = {
      Chrome: 'In Chrome: three dots > Settings > Privacy and security > Site settings > Notifications. Remove the sites under "Allowed to send notifications".',
      Edge: 'In Edge: three dots > Settings > Cookies and site permissions > Notifications. Remove the sites under "Allow".',
      Brave: 'In Brave: menu > Settings > Privacy and security > Site and Shields Settings > Notifications. Remove the sites under "Allowed".'
    };
    const HOW_SEARCH = {
      Chrome: 'In Chrome: three dots > Settings > Search engine, and choose Google or another well-known one.',
      Edge: 'In Edge: three dots > Settings > Privacy, search, and services > Address bar and search, and choose Bing, Google or another well-known one.',
      Brave: 'In Brave: menu > Settings > Search engine, and choose a well-known one.'
    };
    const how = (map, list) => uniq(list).map((b) => map[b]).filter(Boolean);
    const au = appUpdateReview(s);
    if (au && au.checked && au.list.length) {
      const one = au.list.length === 1;
      add({ id: 'app-updates', priority: 'soon',
        title: one ? 'Update ' + au.list[0].name : 'Update ' + plural(au.list.length, 'program'),
        body: 'Newer versions are available for: ' + joinList(au.list.map((x) => x.name), 12) + '. Updates often fix security holes, so install them unless a program is no longer used (then remove it instead).',
        steps: au.mac ? macUpdateSteps(au.list)
          : ['Open each program and use its own update option (often under Help or Settings), or', 'Right-click the Start button, choose Terminal (Windows 10: Windows PowerShell), type winget upgrade --all and press Enter. It updates them all; some may ask for permission.'] });
    }
    const addons = addonReview(s);
    if (addons.length) {
      const one = addons.length === 1;
      const ask = addons.every((x) => x.verdict === 'ask');
      add({ id: 'browser-addons', priority: addons.every((x) => x.off) ? 'optional' : 'soon',
        title: one ? 'Remove the browser extension "' + addons[0].name + '"' + (ask ? ' unless someone uses it' : '') : 'Remove browser extensions' + (ask ? ' nobody uses' : ' that change the browser or show ads'),
        body: 'Browser extensions can see the websites you visit. These ones change how the browser works or are of a kind often made to show ads, so remove them unless someone knows what they are and uses them.',
        steps: addons.map((x) => x.name + ' (' + x.where + (x.off ? ', turned off' : '') + '): ' + x.why + '.').concat(how(HOW_ADDON, addons.map((x) => browserShort(x.where.split(',')[0])))) });
    }
    if (s.software.browserProfiles.length) {
      const odd = notifyReview(s).filter((x) => !x.known);
      if (odd.length) {
        add({ id: 'browser-notifications', priority: 'soon', title: 'Stop websites from showing pop-up notifications',
          body: 'These websites are allowed to pop up messages in the corner of the screen, even when no web page is open: ' + joinList(uniq(odd.map((x) => x.host)), 6) +
            '. Fake virus warnings and "you have won" messages usually come this way. When a website asks to show notifications, click Block.',
          steps: how(HOW_NOTIFY, odd.map((x) => x.browser)) });
      }
      const bad = searchReview(s).filter((x) => !x.ok);
      if (bad.length) {
        add({ id: 'browser-search', priority: 'soon', title: 'Set the search engine back to a well-known one',
          body: 'The search engine is set to ' + joinList(bad.map((x) => x.name + ' in ' + x.where)) + '. Unfamiliar search engines are usually set by adware and show extra ads or track searches.',
          steps: how(HOW_SEARCH, bad.map((x) => x.browser)).concat(['If it changes back by itself, an extension is doing it: remove that extension first.']) });
      }
    }
    const rd = redirectReview(s);
    if (rd && (rd.proxy || rd.redirects.length)) {
      const steps = [];
      if (rd.proxy) steps.push(mac ? 'Proxy: System Settings > Network > your connection > Details > Proxies. Turn the proxies off unless work or school set them up.'
        : 'Proxy: Settings > Network & internet > Proxy. Turn off "Use a proxy server" and "Use setup script" unless work or school set them up.');
      if (rd.redirects.length) steps.push((mac ? 'Hosts file: in Terminal, type sudo nano /etc/hosts' : 'Hosts file: open Notepad as administrator, then open C:\\Windows\\System32\\drivers\\etc\\hosts') +
        ' and delete the lines for ' + joinList(rd.redirects.map((e) => e.host), 6) + ', unless you added them yourself.');
      steps.push('Then run a full malware scan.');
      add({ id: 'web-redirect', priority: 'soon', title: 'Find out why web traffic is being redirected',
        body: 'Web traffic on this computer ' + (rd.proxy ? 'goes through a proxy (' + rd.proxy + ')' : '') + (rd.proxy && rd.redirects.length ? ' and ' : '') +
          (rd.redirects.length ? 'some website addresses are sent somewhere else by the hosts file' : '') +
          '. Unless a work or school IT department set this up, it can be a sign of adware or a scam, which can watch or change the websites you visit.',
        steps });
    }
    const net = networkReview(s);
    if (net && net.security && (net.security.level === 'open' || net.security.level === 'wep' || net.security.level === 'old')) {
      const open = net.security.level === 'open';
      add({ id: 'wifi-security', priority: net.security.level === 'old' ? 'soon' : 'urgent',
        title: open ? 'Put a password on the Wi-Fi' : 'Change the Wi-Fi to WPA2 or WPA3 security',
        body: open ? 'The Wi-Fi this computer uses' + (net.wifi.ssid ? ' ("' + net.wifi.ssid + '")' : '') + ' has no password, so anyone nearby can use it and may see what is sent over it. If it is the home Wi-Fi, set a password on the router. On public Wi-Fi (a café or hotel), avoid banking and shopping.'
          : 'The Wi-Fi router uses ' + net.security.value.replace(/,.*$/, '') + ', an old type of security that can be broken. Newer types (WPA2 and WPA3) are much safer.',
        steps: ['Sign in to the router: its address and password are usually on a sticker on the router. Find the Wi-Fi (wireless) security settings.',
          'Choose WPA2 Personal or WPA3 Personal (or "WPA2/WPA3"), with a long password of at least 12 characters.',
          'Reconnect each device with the new password. A router too old to offer WPA2 (made before about 2006) should be replaced.'] });
    }
    if (net && net.signal && net.signal.level === 'weak') {
      add({ id: 'wifi-signal', priority: 'optional', title: 'Improve the Wi-Fi signal where this computer is used',
        body: 'The Wi-Fi signal here is weak (' + net.signal.amount + '), which can make the internet slow or cut out.',
        steps: ['Move the router somewhere central and high, out in the open, away from thick walls and the microwave.',
          'In a larger home, a mesh Wi-Fi system or a Wi-Fi extender fills the gaps.'].concat(s.battery.present ? ['Or use the computer closer to the router.'] : []) });
    }
    if (net && net.dns && net.dns.odd.length) {
      add({ id: 'dns', priority: 'soon', title: 'Set website address lookup (DNS) back to automatic',
        body: 'This computer is set by hand to look up website addresses with ' + joinList(net.dns.odd, 3) + ', which is not a well-known service. Adware sometimes does this to send people to fake websites. Unless you or your internet company set it up, change it back.',
        steps: [mac ? 'System Settings > Network > your connection > Details > DNS. Select each server listed and click the minus (-) button, then OK.'
          : 'Settings > Network & internet > Wi-Fi or Ethernet > your connection (Hardware properties) > DNS server assignment > Edit, and choose Automatic (DHCP).',
        'Then run a full malware scan.'] });
    }
    if (net && net.shares && net.shares.risky.length) {
      add({ id: 'shares', priority: 'soon', title: 'Stop sharing whole drives or the Users folder',
        body: 'Other computers on the network can open these: ' + joinList(net.shares.risky.map((x) => x.name + ' (' + x.path + ')'), 4) + '. That exposes everyone\'s files, and viruses on other computers can reach them.',
        steps: ['In File Explorer, right-click the folder or drive > Properties > Sharing > Advanced Sharing, and untick "Share this folder".',
          'If something really needs sharing, share just that one folder.'] });
    }

    // ---- Hardware
    // Repairs are collected first. Usually each becomes its own recommendation, but when an older
    // computer needs several of them, or its system is running out of updates, they are offered
    // together as one "Repair or replace?" recommendation instead.
    const diskFailing = !!(c['disk-health'] && c['disk-health'].status === 'fail');
    if (c['disk-space'] && c['disk-space'].status !== 'pass' && c['disk-space'].status !== 'unknown') {
      add({ id: 'disk-space', priority: c['disk-space'].status === 'fail' ? 'urgent' : 'soon', title: 'Free up disk space (' + c['disk-space'].value.replace(/ free of.*\(/, ' free, ').replace(/\)$/, '') + ')',
        body: 'Nearly full drives make the computer slow and can stop updates from installing.',
        steps: mac ? ['Empty the Trash and Downloads folder.', 'Move old photos/videos to an external drive.', cmpVer(osv, '13') >= 0 ? 'Apple menu > System Settings > General > Storage for suggestions.' : cmpVer(osv, '10.12') >= 0 ? 'Apple menu > About This Mac > Storage > Manage for suggestions.' : 'Remove apps you no longer use.'] : ['Settings > System > Storage: turn on Storage Sense and run Cleanup recommendations (Windows 10: Settings > System > Storage > Storage Sense).', 'Empty Downloads and the Recycle Bin.', 'Uninstall programs you no longer use.'] });
    }
    const fixes = []; // { label, keep, rec }
    if (c['storage-type'] && c['storage-type'].status === 'warn') {
      const id = s.device.modelId || '';
      const easy = mac && KB.macSsdUpgrade.easy.some((pfx) => id.indexOf(pfx) === 0);
      const involved = mac && KB.macSsdUpgrade.involved.some((pfx) => id.indexOf(pfx) === 0);
      fixes.push({
        label: 'a solid-state drive (SSD)',
        keep: 'Replace the hard drive with an SSD, the biggest speed-up for an older computer' + (easy ? ' (a straightforward swap on this model).' : involved ? ' (on this model the screen must come off, so it is a job for someone experienced).' : '.'),
        rec: { id: 'ssd-upgrade', priority: 'soon', title: 'Replace the hard drive with an SSD',
          body: 'This computer uses a spinning hard drive, the most common cause of slowness on older machines. A solid-state drive makes it start and open apps several times faster, and is one of the cheapest, most effective upgrades.' +
            (easy ? ' On this model it is a straightforward swap for a standard 2.5-inch SATA SSD.' : involved ? ' On this model the screen must come off to reach the drive, so it is a job for someone experienced.' : ''),
          tech: easy ? 'Clone with Carbon Copy Cloner/SuperDuper or restore from Time Machine; a 500 GB SATA SSD is plenty.' : '' }
      });
    }
    const ram = num(s.device.ramGB);
    let ramLimit = '';
    if (ram != null && ram < 7.5) {
      const max = mac ? KB.macRamMax[s.device.modelId] : null;
      if (!mac || max) {
        fixes.push({
          label: 'more memory',
          keep: mac ? 'Add memory: this model takes up to ' + max + ' GB.' : 'Add memory to reach 8 GB or more, if it has a free slot (some laptops have memory soldered in).',
          rec: { id: 'ram-upgrade', priority: 'optional', title: 'Add more memory (RAM)',
            body: 'It has ' + gb(Math.round(ram)) + ' GB. ' + (mac ? 'This ' + os.upgrade.model.name + ' takes up to ' + max + ' GB, and' : 'Many PCs can take more (check whether it has a free slot; some laptops have memory soldered in), and') + ' 8 GB or more makes a big difference with a modern web browser.' }
        });
      } else {
        ramLimit = 'only ' + gb(Math.round(ram)) + ' GB of memory, which cannot be upgraded on this model';
      }
    }
    if (c.battery && c.battery.status !== 'pass' && c.battery.status !== 'unknown') {
      fixes.push({
        label: 'a new battery',
        keep: 'Replace the battery (' + c.battery.value + ').',
        rec: { id: 'battery', priority: c.battery.status === 'fail' ? 'soon' : 'optional', title: 'Replace the battery', body: 'The battery is worn: ' + c.battery.value + '. A replacement restores battery life and avoids sudden shutdowns' + (mac ? '; an aging battery can also swell, so watch for a lifting trackpad or case.' : '.') }
      });
    }
    if (diskFailing && !fixes.some((f) => f.rec.id === 'ssd-upgrade')) fixes.unshift({ label: 'a new drive', keep: 'Replace the failing drive, ideally with a solid-state drive (SSD).', rec: null });

    // About how old the computer is: the Mac model's year, or the PC's firmware date (a firmware
    // update makes a PC look newer than it is, so this never overstates its age).
    const year = (() => {
      if (mac) {
        const m = /\b(19[89]\d|20\d\d)\b/.exec(s.device.marketingName || (KB.macModels[s.device.modelId] || [])[0] || '');
        return m ? +m[1] : null;
      }
      const d = toDate(s.device.firmwareDate);
      return d ? d.getFullYear() : null;
    })();
    const age = year != null ? new Date(ref).getFullYear() - year : null;
    const problems = fixes.length + (ramLimit ? 1 : 0);
    const replace = retire
      ? fixes.length > 0
      : (problems >= 2 && (age == null || age >= 6)) || (diskFailing && age != null && age >= 7);

    if (diskFailing) {
      add({ id: 'disk-failing', priority: 'urgent', title: 'The drive is reporting problems: back up now' + (replace ? '' : ' and replace it'),
        body: 'The drive\'s own health check is warning of failure. Copy important files somewhere safe today, then ' + (replace ? 'replace the drive or the computer (see "Repair or replace?").' : 'replace the drive before it dies.') });
    }
    if (!replace) {
      fixes.forEach((f) => { if (f.rec) add(f.rec); });
    } else {
      const needs = joinList(fixes.map((f) => f.label));
      const has = ramLimit ? (needs ? ', and has ' : ' has ') + ramLimit : '';
      const buy = mac
        ? 'any Mac with Apple silicon (M1 or newer) runs the current macOS. ' + (laptop ? 'A refurbished MacBook Air is good value.' : 'A Mac mini is the most affordable if there is already a screen, keyboard and mouse.')
        : 'pick one that comes with Windows 11, with at least 8 GB of memory (16 GB is better) and a solid-state drive (SSD) of 256 GB or more.';
      const steps = [];
      if (!(retire && retire.advised)) steps.push('If you replace it: ' + buy);
      if (fixes.length) steps.push('If you keep it: ' + fixes.map((f) => f.keep).join(' '));
      steps.push('Moving to a new one: ' + (mac
        ? 'Migration Assistant copies everything from the old Mac, or from its Time Machine backup, to the new one.'
        : 'copy files with OneDrive or an external drive; the Windows Backup app can also bring settings and apps over to a new Windows 11 PC.'));
      add({
        id: 'repair-or-replace',
        priority: retire || diskFailing || fixes.some((f) => f.rec && f.rec.priority === 'soon') ? 'soon' : 'optional',
        title: retire ? 'Repair or replace? Put the money toward a new computer' : 'Repair or replace? A new computer may make more sense',
        body: (mac ? 'This ' + os.upgrade.model.name : 'This PC') + (age != null && age >= 3 ? ', about ' + age + ' years old,' : '') +
          (needs ? ' needs ' + needs : '') + has + '. ' +
          (retire
            ? 'Because ' + retire.why + ', repairs are only worth paying for if it will stay in use ' +
              (retire.now ? 'for a while, for example with a free system such as Linux Mint, or for tasks that do not involve banking or email.' : 'after that, for example with a free, supported system such as ' + (mac ? 'Linux Mint.' : 'ChromeOS Flex or Linux Mint.')) +
              ' Otherwise, put the money toward a replacement.'
            : 'Each fix helps on its own, but together they add up, and the result is still an older computer, so a new or refurbished one is often the better buy. If the owner is happy with how it runs, the fixes below will keep it going.'),
        steps,
        tech: fixes.map((f) => f.rec && f.rec.tech).filter(Boolean).join(' ')
      });
    }
    // ---- Backup
    if (c.backup && c.backup.status !== 'pass') {
      const none = c.backup.status === 'fail';
      add({ id: 'backup', priority: none ? 'urgent' : 'soon', title: none ? 'Set up automatic backups' : 'Make backups complete and current',
        body: (none ? 'No backup was found. ' : c.backup.value + '. ') + 'If the drive fails or the computer is lost, files and photos could be gone for good.',
        steps: mac ? ['Plug in an external drive and turn on Time Machine (' + (settings13 ? 'System Settings > General > Time Machine' : 'System Preferences > Time Machine') + '), then leave it connected or plug it in weekly.', 'For extra safety, keep important documents in iCloud Drive or another cloud service too.'] : ['Turn on Windows Backup / OneDrive folder backup for Desktop, Documents and Pictures, or', 'use File History with an external drive (Control Panel > File History).'] });
    }

    if (!mac && s.os.activated === false) add({ id: 'activation', priority: 'optional', title: 'Activate Windows', body: 'Windows is not activated. Some personalization settings are locked and reminders will keep appearing.' });
    if (mac && c.findmy && c.findmy.status === 'info' && os.support.state !== 'no') add({ id: 'findmy', priority: 'optional', title: 'Turn on Find My Mac', body: 'It can locate, lock or erase the Mac if it is lost or stolen.', steps: [settings13 ? 'System Settings > your name > iCloud > Find My Mac.' : 'System Preferences > Apple ID (or iCloud) > Find My Mac.'] });

    const order = { urgent: 0, soon: 1, optional: 2 };
    recs.forEach((r, i) => { r.order = i; });
    recs.sort((a, b) => order[a.priority] - order[b.priority] || a.order - b.order);
    return recs;
  }

  // ---------------------------------------------------------------- summary

  function deviceSummary(s, ref) {
    const os = osInfo(s, ref);
    const mk = vendor(s.device.manufacturer);
    const md = String(s.device.model || '').trim();
    const name = s.isMac ? os.upgrade.model.name : (mk && lc(md).indexOf(lc(mk)) !== 0 ? mk + ' ' + md : md || mk).trim() || 'PC';
    const bh = s.battery.present ? batteryHealth(s.battery) : null;
    return {
      name,
      computerName: s.device.computerName || '',
      modelId: s.device.modelId || '',
      serial: s.device.serial || '',
      cpu: s.device.cpu || '',
      ram: num(s.device.ramGB) != null ? gb(Math.round(num(s.device.ramGB))) + ' GB' : '',
      chassis: s.device.chassis || '',
      firmware: [s.device.firmware, s.device.firmwareMode].filter(Boolean).join(', '),
      os: os.label,
      osBuild: s.os.build ? String(s.os.build) + (s.os.ubr != null ? '.' + s.os.ubr : '') : '',
      osInstalled: fmtDay(s.os.installDate),
      lastBoot: s.os.lastBoot ? fmtDay(s.os.lastBoot) + ' (' + ago(s.os.lastBoot, ref) + ')' : '',
      disk: s.storage.system,
      battery: bh,
      browsers: browserReview(s, ref, os),
      image: safeIcon(s.device.image),
      accounts: s.accounts.filter((a) => a.enabled !== false && !a.builtin),
      remoteTools: remoteTools(s),
      startupCount: s.software.startup.length + s.software.launchItems.length,
      appCount: s.software.apps.filter((a) => !/^com\.apple\./.test(a.bundleId || '')).length,
      restorePoints: s.backup.restorePoints ? Object.assign({}, s.backup.restorePoints, { latestDay: fmtDay(s.backup.restorePoints.latest) }) : null,
      network: networkReview(s),
      // Every browser extension (not the browsers' own), for the computer details.
      extensions: s.software.extensions.length || s.software.browserProfiles.length
        ? realAddons(s).map((e) => ({ where: whereLabel(s, e), name: e.name, off: e.enabled === false }))
        : null,
      activationLock: s.device.activationLock || '',
      elevated: s.elevated,
      errors: s.errors
    };
  }

  // A title in the middle of a sentence: lower-case its first word, unless it is a name.
  function lcFirst(t) {
    t = String(t || '');
    return /^[A-Z][a-z]+\b/.test(t) && !/^(Windows|Mac|Macs|Microsoft|Chrome|Firefox|Edge|Safari|Apple|Google|Time Machine|FileVault|BitLocker|OneDrive|iCloud|Office)\b/.test(t) ? t.charAt(0).toLowerCase() + t.slice(1) : t;
  }
  function summaryText(m) {
    const name = m.meta && m.meta.deviceNickname ? m.meta.deviceNickname : 'the ' + m.device.name;
    const parts = [];
    const sPre = m.scorePre;
    const sPost = m.scorePost;
    if (m.pre && m.post) {
      const preIssues = (m.checksPre || []).filter((c) => c.status === 'warn' || c.status === 'fail');
      const postById = {};
      m.checksPost.forEach((c) => { postById[c.id] = c; });
      // Fixed: now good, or only a note (an extension turned off rather than removed).
      const fixed = preIssues.filter((c) => postById[c.id] && (postById[c.id].status === 'pass' || postById[c.id].status === 'info'));
      const left = m.checksPost.filter((c) => c.status === 'warn' || c.status === 'fail');
      const up = sPre && sPost && sPost.pct > sPre.pct;
      let s = 'I checked ' + name + ' and found ' + plural(preIssues.length, 'thing') + ' that needed attention. ';
      if (!preIssues.length) s = 'I checked ' + name + ' and found nothing that needed attention. ';
      else if (fixed.length) s += 'I fixed ' + (fixed.length === preIssues.length ? (fixed.length === 1 ? 'it' : 'all of them') : fixed.length + ' of them') + (up ? ', raising its check-up score from ' + sPre.pct + ' to ' + sPost.pct + ' out of 100' : '') + '. ';
      else s += 'None of them ' + (preIssues.length === 1 ? 'is' : 'are') + ' fixed yet. ';
      if (sPre && sPost && !up && sPost.pct !== sPre.pct) s += 'Its check-up score is now ' + sPost.pct + ' out of 100 (it was ' + sPre.pct + '). ';
      parts.push(s.trim());
      if (left.length) parts.push(plural(left.length, 'item') + ' still ' + (left.length === 1 ? 'needs' : 'need') + ' attention; the recommendations below explain each one.');
      else parts.push('Everything I checked is now in good shape.');
    } else {
      const s = m.post ? m.checksPost : m.checksPre;
      const issues = s.filter((c) => c.status === 'warn' || c.status === 'fail');
      parts.push('I checked ' + name + ' and found ' + plural(issues.length, 'thing') + ' that ' + (issues.length === 1 ? 'needs' : 'need') + ' attention.');
    }
    const top = m.recs.find((r) => r.priority === 'urgent');
    if (top) parts.push('Most important: ' + lcFirst(top.title) + '.');
    return parts.join(' ');
  }

  // What changed between two scans of the same computer, to catch what was missed: problems fixed,
  // problems that are new or got worse, problems still there, and programs added or removed.
  // Checks that the older scan did not have (an older kit version) count as still there, not new.
  function scanDiff(olderRaw, newerRaw) {
    const a = analyze(olderRaw, null);
    const b = analyze(newerRaw, null);
    if (!a || !b) return null;
    const bad = (c) => c.status === 'warn' || c.status === 'fail';
    const was = {};
    a.checksPre.forEach((c) => { was[c.id] = c; });
    const now = {};
    b.checksPre.forEach((c) => { now[c.id] = c; });
    const row = (c, p) => ({ id: c.id, title: c.title, status: c.status, now: c.value, before: p ? p.value : '' });
    const worse = [];
    const left = [];
    b.checksPre.forEach((c) => {
      if (!bad(c)) return;
      const p = was[c.id];
      if (p && (!bad(p) && p.status !== 'unknown' || RANK[c.status] < RANK[p.status])) worse.push(row(c, p));
      else left.push(row(c, p));
    });
    const fixed = a.checksPre.filter((p) => bad(p) && now[p.id] && !bad(now[p.id]) && now[p.id].status !== 'unknown').map((p) => row(now[p.id], p));
    const pa = prepare(olderRaw);
    const pb = prepare(newerRaw);
    const ka = new Set(pa.software.apps.map((x) => lc(baseName(x.name))));
    const kb = new Set(pb.software.apps.map((x) => lc(baseName(x.name))));
    const added = uniq(pb.software.apps.filter((x) => !isSystemApp(x) && !ka.has(lc(baseName(x.name)))).map((x) => x.name));
    const removed = uniq(pa.software.apps.filter((x) => !isSystemApp(x) && !kb.has(lc(baseName(x.name)))).map((x) => x.name));
    return { from: pa.collectedAt || null, to: pb.collectedAt || null, fixed, worse, left, added, removed,
      sameComputer: !(a.device.serial && b.device.serial && a.device.serial !== b.device.serial) };
  }

  // When to look at the computer again: in 6 months, or 3 when important steps are left.
  function nextCheckup(recs, date) {
    const d = toDate(date) || new Date();
    const urgent = arr(recs).some((r) => r.priority === 'urgent');
    const months = urgent ? 3 : 6;
    const n = new Date(Date.UTC(d.getFullYear(), d.getMonth() + months, 1));
    return { months, date: n.toISOString().slice(0, 7), label: MONTHS[n.getUTCMonth()] + ' ' + n.getUTCFullYear(), soon: urgent };
  }

  // How the computer is doing, in a few words, from the check results.
  function condition(m) {
    const two = !!(m.pre && m.post);
    const now = ((two ? m.checksPost : m.checksPre || m.checksPost) || []).filter((c) => c.status === 'warn' || c.status === 'fail');
    // The words agree with the grade: D or F is always "important problems", A or B never.
    const g = ((two ? m.scorePost : m.scorePre || m.scorePost) || {}).grade;
    const overall = g === 'D' || g === 'F' || (g !== 'A' && g !== 'B' && now.some((c) => c.status === 'fail')) ? 'fail' : now.length ? 'warn' : 'pass';
    // "Better" only when something that needed attention was fixed (as the report counts it).
    const post = {};
    (m.checksPost || []).forEach((c) => { post[c.id] = c; });
    const fixed = two && (m.checksPre || []).some((c) => (c.status === 'warn' || c.status === 'fail') && post[c.id] && (post[c.id].status === 'pass' || post[c.id].status === 'info'));
    const text = overall === 'pass' ? (two ? 'it is in good shape now' : 'it is in good shape')
      : overall === 'warn' ? 'it is in fair shape, with a few things to look at'
        : two ? (fixed ? 'it is better, but some important problems remain' : 'some important problems remain') : 'it has some important problems';
    return { overall, text };
  }

  // A plain-text email to send with the report: one input (from reportInput) or several, for a
  // person with several computers. Returns { subject, body }.
  function emailText(inputs, meta) {
    inputs = arr(inputs).filter(Boolean);
    if (!inputs.length) return { subject: '', body: '' };
    meta = obj(meta || inputs[0].meta);
    const first = String(meta.client || '').trim().split(/\s+/)[0];
    const date = fmtLongDay(meta.reportDate);
    const nameOf = (x) => x.meta.deviceNickname || ('the ' + x.model.device.name);
    const rank = { urgent: 0, soon: 1, optional: 2 };
    const topRecs = (x, n) => x.recs.map((r, i) => [r, i]).sort((a, b) => (rank[a[0].priority] - rank[b[0].priority]) || a[1] - b[1]).map((p) => p[0]).filter((r) => r.priority !== 'optional').slice(0, n);
    const next = nextCheckup([].concat(...inputs.map((x) => x.recs)), meta.reportDate);
    const L = ['Hi' + (first ? ' ' + first : '') + ',', ''];
    if (inputs.length === 1) {
      const x = inputs[0];
      const m = x.model;
      let sc = '';
      if (m.pre && m.post && m.scorePre && m.scorePost) {
        const a = m.scorePre.pct;
        const b = m.scorePost.pct;
        sc = b > a ? ' Its check-up score went from ' + a + ' to ' + b + ' out of 100.'
          : b === a ? ' Its check-up score is still ' + a + ' out of 100.' : ' Its check-up score is now ' + b + ' out of 100 (it was ' + a + ').';
      }
      L.push('Here is the report from the check-up of ' + nameOf(x) + (date ? ' on ' + date : '') + '. In short, ' + condition(m).text + '.' + sc, '');
      if (x.actions.length) {
        L.push('What I did:');
        x.actions.slice(0, 6).forEach((a) => L.push('- ' + a));
        if (x.actions.length > 6) L.push('- and ' + plural(x.actions.length - 6, 'more thing') + ', listed in the report');
        L.push('');
      }
      const recs = topRecs(x, 3);
      if (recs.length) {
        L.push('What to do next:');
        recs.forEach((r, i) => L.push((i + 1) + '. ' + r.title));
        L.push('');
      }
    } else {
      L.push('Here is the report from the check-up of your ' + inputs.length + ' computers' + (date ? ' on ' + date : '') + '. In short:', '');
      inputs.forEach((x) => {
        const r = topRecs(x, 1)[0];
        L.push('- ' + nameOf(x).replace(/^the /, 'The ') + ': ' + condition(x.model).text + '.' + (r ? ' Most important next step: ' + lcFirst(r.title) + '.' : ''));
      });
      L.push('');
    }
    L.push('The full report is attached. It explains everything and has step-by-step help for each recommendation.', '');
    L.push('I suggest the next check-up around ' + next.label + (next.soon ? ', a bit sooner than usual, to make sure the important steps are done' : '') + '.', '');
    L.push('Any questions, just ask.');
    if (meta.technician) L.push(String(meta.technician));
    const what = inputs.length === 1 ? nameOf(inputs[0]).replace(/^the /, '') : inputs.length + ' computers';
    return { subject: 'Computer check-up report: ' + what + (date ? ' (' + date + ')' : ''), body: L.join('\n') };
  }

  // ------------------------------------------------------- password check

  // The technician typed the sign-in password, so they tick which criteria it meets; the
  // password itself is never recorded. pw = { checked, changed, crit: { <criterion id>: true } }.
  // Returns null when not checked, else the check row (and its "before" when it was changed
  // during the visit), a recommendation when it falls short, and a line for "What I did".
  function passwordReview(pw, platform) {
    pw = obj(pw);
    if (!pw.checked) return null;
    const crit = obj(pw.crit);
    const all = KB.passwordCriteria;
    const missing = all.filter((c) => !crit[c.id]);
    const weak = missing.some((c) => c.core);
    const status = !missing.length ? 'pass' : weak ? 'fail' : 'warn';
    const check = { id: 'password', area: 'access', title: 'Sign-in password strength', status,
      value: (missing.length ? 'Not strong enough: ' + joinList(missing.map((c) => c.miss), 9) : 'Strong enough: ' + joinList(all.map((c) => c.short), 9)) + ' (checked by hand)', note: '' };
    const before = pw.changed ? { id: 'password', area: 'access', title: check.title, status: 'warn', value: 'Replaced during the visit', note: '' } : check;
    let rec = null;
    if (missing.length) {
      const mac = platform === 'macos';
      const has = (id) => !!crit[id];
      const change = weak || !has('private');
      const steps = [];
      if (change) {
        steps.push(mac ? 'To change it: System Settings > Users & Groups > click (i) next to the account > Change Password (older macOS: System Preferences > Users & Groups > Change Password). Touch ID can keep unlocking quick.'
          : 'To change it: press Ctrl+Alt+Delete and choose Change a password. If the account signs in with a Microsoft account, this changes that password everywhere. A PIN or fingerprint (Windows Hello) can keep signing in quick.');
      }
      if (!has('unique')) steps.push('Give the other accounts that share it their own passwords, starting with email and banking. A password manager makes this easy.');
      if (!has('hidden')) steps.push('Move the written copy somewhere safe at home, away from the computer.');
      if (!has('private')) steps.push('Share the new one only with the people who use this computer.');
      rec = { id: 'password', priority: 'soon', steps, tech: '',
        title: change ? 'Choose a stronger sign-in password' : !has('unique') ? 'Use a sign-in password that is not used anywhere else' : 'Keep the sign-in password away from the computer',
        body: 'The password used to sign in to this computer ' + joinList(missing.map((c) => c.problem), 9) + '.' +
          (weak ? ' A strong one is long but easy to remember, such as three or four unrelated words with a number between them.' : '') };
    }
    const action = pw.changed ? (status === 'pass' ? 'Changed the sign-in password to a stronger one' : 'Changed the sign-in password') : '';
    return { check, before, rec, action };
  }

  // The model with the password check added to the check results (and the scores).
  function withPassword(m, pw) {
    const r = m && passwordReview(pw, m.platform);
    if (!r) return m;
    const two = !!(m.pre && m.post);
    const out = Object.assign({}, m);
    if (two) {
      out.checksPre = m.checksPre.concat([r.before]);
      out.checksPost = m.checksPost.concat([r.check]);
    } else {
      out.checksPre = (m.checksPre || []).concat([r.check]);
    }
    // Next to "Password needed to sign in" when there is one.
    const at = m.rows.findIndex((x) => x.id === 'auto-login');
    out.rows = m.rows.slice();
    out.rows.splice(at >= 0 ? at + 1 : out.rows.length, 0, { id: 'password', area: 'access', title: r.check.title, help: KB.checkHelp.password, pre: two ? r.before : r.check, post: two ? r.check : null });
    out.scorePre = score(out.checksPre);
    out.scorePost = score(out.checksPost);
    out.password = r;
    out.summary = summaryText(out);
    return out;
  }

  // The owner, nickname and notes typed in the check-up window, the newest scan's first.
  function visitAnswers(pre, post) {
    const v = [post, pre].map((s) => obj(s && s.visit));
    const first = (get) => v.map(get).map((x) => String(x || '').trim()).find(Boolean) || '';
    return { client: first((x) => x.owner), nickname: first((x) => x.nickname), otherWork: first((x) => arr(x.notes).join('\n')) };
  }
  // The form's saved fields, brought up to date with those answers. work.seen holds what had
  // been typed when the form was saved: an answer typed since then (in a newer scan) replaces
  // the saved field, otherwise your own edit stays, even a cleared one. Work saved without
  // work.seen never blanks an answer.
  function savedFields(work, answers) {
    const f = Object.assign({}, obj(obj(work).fields));
    const seen = obj(work).seen;
    Object.keys(answers).forEach((k) => {
      const a = answers[k];
      if (a && (f[k] == null || (seen ? a !== seen[k] : !String(f[k]).trim()))) f[k] = a;
    });
    return f;
  }

  // What a report shows, from the technician's choices in the Report Builder. work is the
  // builder's saved form: { fields, changeSel, taskSel, recSel, recPri, custom, pw }. Choices
  // not made take the builder's defaults: every change except ones that got worse, every
  // recommendation at its own priority, and the owner and notes typed at the computer.
  // opts: { tech, contact, reportDate } for fields the work leaves blank.
  // Returns the input for CheckupRender.renderReport, with the model to render as .model.
  function reportInput(model, work, opts) {
    work = obj(work);
    opts = obj(opts);
    const m = withPassword(model, work.pw);
    const f = savedFields(work, visitAnswers(m.pre, m.post));
    const str = (v) => (v == null ? '' : String(v).trim());
    const meta = {
      client: str(f.client),
      deviceNickname: str(f.nickname),
      technician: str(f.tech) || str(opts.tech),
      contact: str(f.contact) || str(opts.contact),
      reportDate: str(f.reportDate) || str(opts.reportDate),
      note: str(f.note)
    };
    const sel = obj(work.changeSel);
    const tasks = obj(work.taskSel);
    const recSel = obj(work.recSel);
    const recPri = obj(work.recPri);
    const actions = [];
    m.changes.forEach((c) => { if (c.id in sel ? sel[c.id] : c.kind !== 'worse') actions.push(c.text); });
    if (m.password && m.password.action) actions.push(m.password.action);
    KB.commonTasks.forEach((t, i) => { if (tasks[i]) actions.push(t); });
    const other = String(f.otherWork || '');
    other.split(/\r?\n/).map((x) => x.trim()).filter(Boolean).forEach((x) => actions.push(x));
    const recs = m.recs.filter((r) => (r.id in recSel ? recSel[r.id] : true))
      .map((r) => Object.assign({}, r, { priority: recPri[r.id] || r.priority }));
    if (m.password && m.password.rec) recs.push(m.password.rec);
    arr(work.custom).filter((r) => r && r.on !== false && r.title)
      .forEach((r) => recs.push({ id: 'custom', priority: r.priority || 'soon', title: String(r.title), body: String(r.body || ''), steps: [] }));
    const summary = summaryText(Object.assign({}, m, { meta, recs: recs.length ? recs : m.recs }));
    const opt = (k) => (f[k] == null ? true : !!f[k]);
    const latest = m.post || m.pre;
    const next = nextCheckup(recs, meta.reportDate || (latest && latest.collectedAt));
    // The last scan of the previous visit, if the builder found one: what slipped since then.
    const prev = opts.previous && opts.previous.snapshot ? scanDiff(opts.previous.snapshot, m.pre || m.post) : null;
    return { model: m, meta, actions, recs, summary, next, sinceLast: prev && prev.sameComputer ? prev : null,
      options: { tips: opt('optTips'), appendix: opt('optAppendix'), serial: opt('optSerial'), next: opt('optNext'), since: opt('optSince') } };
  }

  function analyze(preRaw, postRaw, opts) {
    opts = opts || {};
    const pre = prepare(preRaw);
    const post = prepare(postRaw);
    const latest = post || pre;
    if (!latest) return null;
    const ref = toDate(opts.refDate) || toDate(latest.collectedAt) || new Date();
    const refPre = pre ? toDate(pre.collectedAt) || ref : null;
    if (pre && post) post.newAccounts = post.accounts.filter((a) => !pre.accounts.some((b) => lc(b.name) === lc(a.name))).map((a) => lc(a.name));
    // What the update step did (opts.updates: the visit's update log). Programs the owner chose
    // to leave as they are don't count as needing attention in either scan.
    const log = updateLogReview(opts.updates, { pre, post });
    if (log) [pre, post].forEach((s) => { if (s) s.ignored = log.ignored; });
    const checksPre = pre ? checks(pre, refPre) : null;
    const checksPost = post ? checks(post, ref) : null;
    const warnings = [];
    if (pre && post) {
      if (pre.platform !== post.platform) warnings.push('The before and after files are from different kinds of computer (Mac vs Windows).');
      else if (pre.device.serial && post.device.serial && pre.device.serial !== post.device.serial) warnings.push('The before and after files have different serial numbers, so they may be from different computers.');
      if (toDate(pre.collectedAt) && toDate(post.collectedAt) && toDate(pre.collectedAt) > toDate(post.collectedAt)) warnings.push('The "before" file is newer than the "after" file. Are they swapped?');
    }
    // The update log is merged into the changes and recommendations. With no scan after it, the recommendations start from the computer
    // as the update step left it, so they do not ask for what it already did.
    let changes = pre && post ? diff(pre, post, checksPre, checksPost, log) : [];
    if (log && !(pre && post)) programChanges(latest, null, log, (id, text, kind) => changes.push({ id, text, kind: kind || 'improved' }));
    changes = updateStepLines(log, changes, latest);
    const recBase = log && !log.afterScan ? afterUpdateStep(latest, log) : latest;
    const rows = [];
    const seen = new Set();
    const byId = (list) => { const o = {}; (list || []).forEach((c) => { o[c.id] = c; }); return o; };
    const a = byId(checksPre);
    const b = byId(checksPost);
    AREAS.forEach(([area]) => {
      (checksPost || checksPre).concat(checksPre && checksPost ? checksPre : []).forEach((c) => {
        if (c.area !== area || seen.has(c.id)) return;
        seen.add(c.id);
        rows.push({ id: c.id, area, title: c.title, help: KB.checkHelp[c.id] || '', pre: a[c.id] || null, post: b[c.id] || null });
      });
    });
    const model = {
      kbDate: KB.dataDate,
      pre, post, latest, ref,
      platform: latest.platform,
      checksPre, checksPost, rows,
      areas: AREAS.map(([id, label]) => ({ id, label })),
      scorePre: score(checksPre),
      scorePost: score(checksPost),
      changes,
      recs: updateRecs(recommend(recBase, ref), log, recBase),
      os: osInfo(latest, ref),
      osPre: pre ? osInfo(pre, refPre) : null,
      device: deviceSummary(latest, ref),
      warnings,
      meta: opts.meta || {}
    };
    model.os.supportText = supportText(model.os);
    if (model.osPre) model.osPre.supportText = supportText(model.osPre);
    model.updates = updateReview(model);
    model.programs = programReview(pre, post);
    model.updateLog = log;
    model.ignored = log ? log.ignored.map((x) => x.name) : [];
    // With no scan after the update step, what it removed or updated is marked so in "Programs to look at".
    if (log && !log.afterScan) {
      model.programs.list = model.programs.list.map((x) => {
        if (x.kind === 'addon' || ['now', 'still', 'new'].indexOf(x.state) < 0) return x;
        const p = log.programs.find((q) => q.result === 'done' && sameProgram(x, q));
        if (p && p.action === 'remove') return Object.assign({}, x, { state: 'removed' });
        if (p && x.verdict === 'update') return Object.assign({}, x, { state: 'updated' });
        return x;
      });
    }
    model.summary = summaryText(model);
    return model;
  }

  // ------------------------------------------------------------- report model
  // Everything the QAC apps show about one computer, as plain data in personal wording ("your
  // computer": no owner, nickname, visit, technician steps or email text). The Windows app gets
  // the identical structure from apps/windows/QacEngine.ps1 (Get-QacReportModel); the Mac app runs
  // this function in JavaScriptCore. Documented in apps/shared/MODEL.md.
  // checks: [{ at, scan }] oldest first (the scan JSON as saved by the collectors);
  // updates: the update runs ([run, ...] or { runs: [...] }), oldest first.

  const QAC_HEADLINE = { good: 'Your computer is in good shape', fair: 'Your computer is in fair shape: a few things need attention', poor: 'Your computer has some important problems' };
  const QAC_BAD = (st) => st === 'warn' || st === 'fail';
  // The QAC model's words for a check come from KB.qacProblems (heading) and KB.qacActions (what to
  // do). An entry is found under "id/variant" when the check has a variant (a kind of problem with
  // its own words), else under its id. It is text, or an object keyed by platform (windows, mac,
  // and macOld for macOS 10.13 and older, which have no Software Update settings) and/or by status
  // (fail, warn). where = { mac, old }.
  function qacText(table, k, where) {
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
  // What was found, in the people's words (k.plain when the technician's differ). Under a problem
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
  const qacItem = (k, where) => ({ id: k.id, status: k.status, title: qacTitle(k, where), detail: qacDetail(k), explain: KB.checkHelp[k.id] || '', action: qacAction(k, where) });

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
  const QAC_STEP = { 'restore-point': 'a restore point', winget: 'programs', office: 'Microsoft Office', 'windows-updates': 'Windows updates', drivers: 'drivers', win11: 'Windows 11', 'macos-updates': 'macOS updates', 'app-store': 'App Store apps' };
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
      if (st.key === 'restore-point') lines.push('Made a restore point');
      else if (st.key === 'windows-updates' || st.key === 'macos-updates' || st.key === 'win11') {
        if (!/^bypassed|no updates|none were|nothing/i.test(String(st.message || ''))) { steps.push(st.key === 'macos-updates' ? 'macOS' : st.key === 'win11' ? 'Windows 11' : 'Windows'); lines.push('Installed ' + QAC_STEP[st.key]); }
      } else if (st.key === 'office' || st.key === 'drivers') lines.push('Updated ' + QAC_STEP[st.key]);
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
    const poor = g === 'D' || g === 'F' || (g !== 'A' && g !== 'B' && cur.cks.some((k) => k.status === 'fail'));
    const condition = poor ? 'poor' : t.left ? 'fair' : 'good';
    const os = osInfo(s, cur.ref);
    const dev = deviceSummary(s, cur.ref);
    const where = qacWhere(s);
    const order = cur.cks.map((k, i) => ({ k, i })).filter((x) => QAC_BAD(x.k.status))
      .sort((a, b) => (a.k.status === b.k.status ? 0 : a.k.status === 'fail' ? -1 : 1) || (WEIGHTS[b.k.id] || 1) - (WEIGHTS[a.k.id] || 1) || a.i - b.i);
    const attention = order.map((x) => qacItem(x.k, where));
    // Extra steps that can be taken but are not expected (and not scored): encryption that is off.
    const optional = cur.cks.filter((k) => UNSCORED[k.id] && k.status === 'info' && /^off$/i.test(k.value))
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
      changes = {
        from: prev.at, afterUpdate: between.length > 0,
        scoreBefore: prev.sc.pct, scoreAfter: cur.sc.pct, gradeBefore: prev.sc.grade, gradeAfter: cur.sc.grade,
        fixed: prev.cks.filter((k) => QAC_BAD(k.status) && now[k.id] && (now[k.id].status === 'pass' || now[k.id].status === 'info')).map((k) => k.title),
        // Under the same heading as in "what needs attention": the check's name says what is wanted.
        newProblems: cur.cks.filter((k) => QAC_BAD(k.status) && was[k.id] && was[k.id].status === 'pass').map((k) => qacTitle(k, where)),
        stillOpen: t.left,
        updated
      };
    }
    return {
      version: 1, platform: s.isMac ? 'mac' : 'windows',
      score: cur.sc.pct, grade: g, headline: QAC_HEADLINE[condition], condition,
      heldDownBy: cur.sc.holds, lastChecked: cur.at,
      computer: { name: dev.name, model: dev.modelId, os: os.label },
      counts: { pass: cur.sc.pass, warn: cur.sc.warn, fail: cur.sc.fail, info: cur.sc.info, unknown: cur.sc.unknown },
      attention, optional, sections, programs, changes, history: hist
    };
  }

  return {
    analyze, reportModel,
    appUpdateReview, prepare, checks, diff, recommend, score, osInfo, supportText, summaryText, adminReview, passwordReview, withPassword,
    appReview, programReview, updateReview, updateLogReview, safeIcon, reportInput, visitAnswers, savedFields,
    addonReview, notifyReview, searchReview, redirectReview, nextCheckup, emailText, condition, networkReview, scanDiff, dnsName,
    win11Eligibility, cpuWin11, browserStatus, batteryHealth, macKey, macModel, cmpVer,
    fmtDay, fmtEnd, localDay, AREAS
  };
}));
