// Guard & Guide for Mac: the update step's helper on a Mac (no window, changes nothing).
// Runs under macOS JXA (osascript -l JavaScript helper.js [-o FILE] MODE ARGS), in the app's own
// JavaScriptCore (--run-js) and under node (tests). With -o the result is written to FILE as
// UTF-8 instead of printed.
//
//   choices ROOT INPUTS SCAN RULES OUTDATED CASKS SULIST MAULIST INDEX [UPDATEJSON...]
//                         The choices for the update page, as JSON, from the last check
//                         (SCAN), rules.json and what Homebrew, Microsoft AutoUpdate, Apple's
//                         softwareupdate and Homebrew's public cask index said. Every app the
//                         check found that is still there and is not Apple's own, flagged by
//                         the same rules as the report (rules.json comes from app/kb.js; the
//                         logic is app/engine.js appReview).
//   suggested CHOICES     {facts, programs} with only the suggested programs (--list-only)
//   tasks CHOICES PLAN    the plan, checked against the choices, one task per line
//   merge UPDATEJSON RUN  update.json with the run added (fails if UPDATEJSON is unreadable)
//   log UPDATEJSON        update.json on one line, or null if it cannot be read
//   appupdates APPS INDEX OSVERSION [OUTDATED [ARCH [RULES]]]
//                         the check's program updates (Homebrew's, then newer versions of
//                         every other app from Homebrew's public cask index), one per line
//
// Everything read is untrusted: names are cleaned, app paths are only ever built inside the
// Applications folders and checked again by update-mac.sh before anything is removed, and
// nothing here runs a command.
var IS_NODE = (typeof process !== 'undefined') && !!process.versions && !!process.versions.node;
// The Guard & Guide app's own JavaScriptCore (its --run-js mode, see apps/mac/src/QacJsHost.m), for
// Macs where JavaScript for Automation cannot start. It gives QacHost, the file functions below.
var IS_HOST = !IS_NODE && typeof QacHost === 'object' && QacHost !== null;
var readText, exists, plistVersion, writeText;
if (IS_NODE) {
  var fs = require('fs');
  readText = function (p, max) {
    try { if (!p || fs.statSync(p).size > (max || 33554432)) return null; return fs.readFileSync(p, 'utf8'); } catch (e) { return null; }
  };
  exists = function (p) { try { fs.statSync(p); return true; } catch (e) { return false; } };
  // Tests write XML property lists; a real Mac is read by the JXA branch below.
  plistVersion = function (p) {
    try { if (!fs.lstatSync(p).isFile()) return ''; } catch (e) { return ''; }
    var t = readText(p, 4194304), m;
    if (t === null) return '';
    m = /<key>CFBundleShortVersionString<\/key>\s*<string>([^<]*)<\/string>/.exec(t) || /<key>CFBundleVersion<\/key>\s*<string>([^<]*)<\/string>/.exec(t);
    return m ? m[1] : '';
  };
  writeText = function (p, t) { fs.writeFileSync(p, t, 'utf8'); };
} else if (IS_HOST) {
  readText = function (p, max) {
    var s = p ? QacHost.readText(String(p), max || 33554432) : null;
    return typeof s === 'string' ? s : null;
  };
  exists = function (p) { return !!p && QacHost.exists(String(p)) === true; };
  // As below: a regular file of at most 4 MB (links are not followed).
  plistVersion = function (p) {
    var at = p ? QacHost.attrs(String(p)) : null;
    if (!at || at.NSFileType !== 'NSFileTypeRegular' || !(at.NSFileSize <= 4194304)) return '';
    var v = QacHost.plistString(String(p), ['CFBundleShortVersionString', 'CFBundleVersion']);
    return typeof v === 'string' ? v : '';
  };
  writeText = function (p, t) {
    if (QacHost.writeText(String(p), String(t)) !== true) throw new Error('could not write ' + p);
  };
} else {
  ObjC.import('Foundation');
  var attrs = function (p) {
    try { return ObjC.deepUnwrap($.NSFileManager.defaultManager.attributesOfItemAtPathError($(p), $())) || null; } catch (e) { return null; }
  };
  readText = function (p, max) {
    try {
      var at = attrs(p);
      if (!at || typeof at.NSFileSize !== 'number' || at.NSFileSize > (max || 33554432)) return null;
      var s = ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError($(p), $.NSUTF8StringEncoding, $()));
      return typeof s === 'string' ? s : null;
    } catch (e) { return null; }
  };
  exists = function (p) { try { return !!$.NSFileManager.defaultManager.fileExistsAtPath($(p)); } catch (e) { return false; } };
  // An app's version from its Info.plist: a regular file of at most 4 MB (links are not
  // followed).
  plistVersion = function (p) {
    try {
      var at = attrs(p);
      if (!at || at.NSFileType !== 'NSFileTypeRegular' || at.NSFileSize > 4194304) return '';
      var d = $.NSDictionary.dictionaryWithContentsOfFile($(p));
      if (!d || d.isNil()) return '';
      var keys = ['CFBundleShortVersionString', 'CFBundleVersion'], v, i;
      for (i = 0; i < keys.length; i++) {
        v = ObjC.unwrap(d.objectForKey(keys[i]));
        if (typeof v === 'string' && v) return v;
      }
    } catch (e) {}
    return '';
  };
  writeText = function (p, t) {
    if (!$(t).writeToFileAtomicallyEncodingError($(p), true, $.NSUTF8StringEncoding, $())) throw new Error('could not write ' + p);
  };
}

var US = String.fromCharCode(31);
// Between the apps of one task (never in an app path: safePath turns control characters away).
var RS = String.fromCharCode(30);
var KINDS = ['formula', 'cask', 'msupdate', 'app', 'handover', 'maker', 'startup'];

function clean(v, max) {
  if (v === null || v === undefined) return '';
  return String(v).replace(/[\u0000-\u001f\u007f\u2028\u2029]/g, ' ').replace(/^\s+|\s+$/g, '').slice(0, max || 300);
}
function parseJson(t) {
  if (typeof t !== 'string') return null;
  if (t.charCodeAt(0) === 0xFEFF) t = t.slice(1);
  try { return JSON.parse(t); } catch (e) { return null; }
}
function isObj(v) { return v !== null && typeof v === 'object' && Object.prototype.toString.call(v) === '[object Object]'; }
function isArr(v) { return Object.prototype.toString.call(v) === '[object Array]'; }
function arr(v) { return isArr(v) ? v : (v === null || v === undefined ? [] : [v]); }
function obj(v) { return isObj(v) ? v : {}; }
function lc(s) { return String(s === null || s === undefined ? '' : s).toLowerCase(); }
function str(v) { return typeof v === 'string' ? v : (typeof v === 'number' ? String(v) : ''); }
function opt(p) { return p && p !== '-' ? String(p) : ''; }
function oneOf(v, list, dflt) { return list.indexOf(v) >= 0 ? v : dflt; }
function andList(l) { return l.length < 2 ? l.join('') : l.slice(0, -1).join(', ') + ' and ' + l[l.length - 1]; }
// JSON that is safe inside a <script> and in any terminal: everything beyond ASCII, and < > &,
// written as \u escapes.
var NOT_PLAIN = new RegExp('[' + String.fromCharCode(127) + '-' + String.fromCharCode(65535) + '<>&]', 'g');
function safeJson(v, indent) {
  return JSON.stringify(v, null, indent).replace(NOT_PLAIN, function (c) { return '\\u' + ('000' + c.charCodeAt(0).toString(16)).slice(-4); });
}

// The same as app/engine.js.
function cmpVer(a, b) {
  var pa = String(a === null || a === undefined ? '' : a).split(/[^0-9]+/).filter(Boolean).map(Number);
  var pb = String(b === null || b === undefined ? '' : b).split(/[^0-9]+/).filter(Boolean).map(Number);
  var n = Math.max(pa.length, pb.length), i, x, y;
  for (i = 0; i < n; i++) {
    x = pa[i] || 0; y = pb[i] || 0;
    if (x !== y) return x < y ? -1 : 1;
  }
  return 0;
}
// The numbers of a version (the part before a comma, as in Homebrew's "1.2,345"); a newer
// version is compared on only as many parts as the installed app reports, so 159.0 is not "newer" than an app that says 159.
// One more part is read when the app reports two and the third looks like a fix number (under
// 100), not a build number: 162.0.1 is newer than an app that says 162.0; 1.5.4521 is not newer than 1.5.
function verNums(v) { return (String(v || '').split(',')[0].match(/\d+/g) || []).map(Number); }
function tupleCmp(a, b) {
  var n = Math.min(a.length, b.length), i;
  for (i = 0; i < n; i++) if (a[i] !== b[i]) return a[i] < b[i] ? -1 : 1;
  return a.length === b.length ? 0 : (a.length < b.length ? -1 : 1);
}
// A build number beside a small number says nothing (16.115.26112915 and Word's 16.115.1): compared up to there.
function newerThanInstalled(latest, installed) {
  var have = verNums(installed), all = verNums(latest), n = have.length, i;
  if (n === 2 && all.length >= 3 && all[2] < 100) { n = 3; have = have.concat([0]); }
  for (i = 1; i < n && i < all.length; i++) if (all[i] >= 100000 && have[i] < 1000) n = i;
  have = have.slice(0, n);
  var want = all.slice(0, n);
  return have.length > 0 && want.length > 0 && tupleCmp(want, have) > 0;
}
function anyMatch(list, re) {
  var rx = re instanceof RegExp ? re : new RegExp(re, 'i'), i;
  for (i = 0; i < list.length; i++) if (rx.test(String(list[i]))) return list[i];
  return undefined;
}
function find(list, fn) { for (var i = 0; i < list.length; i++) if (fn(list[i])) return list[i]; return undefined; }
var ICON_RX = /^data:image\/png;base64,[A-Za-z0-9+\/]+={0,2}$/;
function safeIcon(v) { return typeof v === 'string' && v.length < 40000 && ICON_RX.test(v) ? v : null; }
// Apple's own apps, and Guard & Guide itself (it updates through its own installer): never listed,
// flagged or removed.
function isSystemApp(a) { return /^com\.apple\./.test(a.bundleId || '') || a.signer === 'Apple' || isQacApp(a); }
// (QAC Mac Guardian: its name from 2.0.0 to 2.6.x; QAC Mac Updater: before 2.0.0.)
function isQacApp(a) { return a.bundleId === 'com.qac.macupdater' && (a.name === 'Guard & Guide' || a.name === 'QAC Mac Guardian' || a.name === 'QAC Mac Updater'); }
function sentence(t) {
  t = clean(t);
  if (!t) return '';
  t = t.charAt(0).toUpperCase() + t.slice(1);
  return /[.!?]$/.test(t) ? t : t + '.';
}

// ----------------------------------------------------------- the review
// app/engine.js appReview, item for item: { app, name, kind: pup|remote|old|flag|unknown,
// verdict: remove|ask|update, why }. app is the scan.json entry, or null when the match
// came from a launch item or a browser plug-in.
// "Uninstall Torch" or "Torch Uninstaller" beside Torch: part of that app, not an app of its own
// (as app/engine.js uninstallerOf).
function uninstallerOf(a, apps) {
  var m = /^(?:uninstall(?:er)?\s+(.+?)|(.+?)\s+uninstall(?:er)?)$/i.exec(String(a.name || '').trim());
  if (!m) return null;
  var base = lc(m[1] || m[2]);
  return find(apps, function (b) { return b !== a && lc(b.name) === base; }) || null;
}

function review(before, rules) {
  var sw = obj(before.software);
  var isMac = before.platform === 'macos';
  var platform = isMac ? 'macos' : 'windows';
  var apps = arr(sw.apps).filter(function (a) { return isObj(a) && a.name; });
  var names = apps.map(function (a) { return a.name; })
    .concat(arr(sw.launchItems).filter(function (x) { return x !== null && x !== undefined; }).map(function (x) { return x.name || x; }))
    .concat(arr(sw.startup).filter(function (x) { return x !== null && x !== undefined; }).map(function (x) { return x.name || ''; }))
    .filter(Boolean);
  var items = [], taken = {};
  // APPS: every app the item stands for (each copy the rule matched); the first is the one named.
  // An old app is only the copy that was found old: Office 2011's Excel beside a current Excel of
  // the same name is not the current one.
  // STARTS: the parts of it that start with the Mac (launch items named by the same rule).
  function startsFor(re) { var rx = new RegExp(re, 'i'); return arr(sw.launchItems).filter(function (x) { return isObj(x) && rx.test(str(x.name)); }); }
  function push(a, name, kind, verdict, why, all, starts) {
    var key = '$' + lc(a ? a.name : name), had = taken[key];
    // (Office 2011's Word and Office 2016's have one name: two old copies, two items.)
    if (had && !(a && kind === 'old' && had.kind === 'old' && had.apps.indexOf(a) < 0)) return;
    items.push(taken[key] = { app: a || null, apps: all || (a ? [a] : []), name: a ? String(a.name) : String(name), kind: kind, verdict: verdict, why: why, starts: starts || [] });
  }
  function appFor(re) { var rx = new RegExp(re, 'i'); return find(apps, function (a) { return rx.test(a.name); }); }
  function appsFor(re) { var rx = new RegExp(re, 'i'); return apps.filter(function (a) { return rx.test(a.name); }); }
  arr(rules.pups).forEach(function (d) { if (anyMatch(names, d.re)) push(appFor(d.re), d.name, 'pup', 'remove', 'Many people do not want this kind of program: it may show ads, change browser settings or push paid upgrades. Keep it if you use it.', appsFor(d.re), startsFor(d.re)); });
  arr(rules.remoteTools).forEach(function (d) { if (anyMatch(names, d.re)) push(appFor(d.re), d.name, 'remote', 'ask', 'Helpers and IT companies use programs like this, and so do scammers. If you do not know who put it there, uninstall it.', appsFor(d.re), startsFor(d.re)); });
  // engine oldSoftware()
  var old = [];
  arr(rules.oldSoftware).forEach(function (def) {
    if (def.platform && def.platform !== platform) return;
    var rx = new RegExp(def.re, 'i');
    var isOld = function (a) { return rx.test(a.name) && (!def.minVersion || (a.version && cmpVer(a.version, def.minVersion) < 0 && (!def.fromVersion || cmpVer(a.version, def.fromVersion) >= 0))); };
    var app = find(apps, isOld);
    if (app) old.push({ name: def.name, app: app.name, why: def.why, found: app, apps: apps.filter(isOld) });
  });
  var plug = arr(sw.plugins).map(String);
  if (anyMatch(plug, /flash player/i) && !find(old, function (f) { return /flash/i.test(f.name); })) old.push({ name: 'Adobe Flash Player', app: 'Flash Player browser plug-in', why: 'discontinued in 2020 and no longer safe' });
  if (anyMatch(plug, /silverlight/i) && !find(old, function (f) { return /silverlight/i.test(f.name); })) old.push({ name: 'Microsoft Silverlight', app: 'Silverlight browser plug-in', why: 'support ended in October 2021' });
  if (anyMatch(plug, /javaappletplugin/i)) old.push({ name: 'Java browser plug-in', app: 'JavaAppletPlugin', why: 'browser Java plug-ins are a common attack route and no browser supports them' });
  old.forEach(function (o) {
    var def = find(arr(rules.oldSoftware), function (d) { return d.name === o.name; });
    push(o.found || find(apps, function (a) { return a.name === o.app; }) || null, o.name, 'old', def && def.update ? 'update' : 'remove', o.why, o.apps);
  });
  var flags = arr(rules.appFlags).map(function (d) { return { rx: new RegExp(d.re, 'i'), verdict: d.verdict, why: d.why }; });
  apps.forEach(function (a) {
    if (isSystemApp(a) || (isMac && uninstallerOf(a, apps))) return;
    var f = find(flags, function (x) { return x.rx.test(a.name); });
    if (f) push(a, a.name, 'flag', f.verdict, f.why);
    else if (isMac && a.signer === 'unsigned') push(a, a.name, 'unknown', 'ask', 'not signed by a known developer, so the Mac cannot check who made it');
    else if (isMac && a.signer === 'Developer build') push(a, a.name, 'unknown', 'ask', 'a test version, not a normal release');
    else if (!isMac && !String(a.publisher || '').trim() && !/^microsoft\b/i.test(a.name)) push(a, a.name, 'unknown', 'ask', 'no maker is listed, so it is not clear where it came from');
  });
  return items;
}

// ------------------------------------------------------------- browsers
// A browser that gets no more updates on this macOS (app/engine.js browserStatus: the report says
// "no longer updated"): Homebrew or the public list may still name a newer version, which does not
// run here. The limits come from app/kb.js (browserLimits, chromiumBrowsers) by way of rules.json.
function browserName(n) {
  var s = lc(n);
  if (/safari/.test(s)) return 'Safari';
  if (/chrome/.test(s)) return 'Google Chrome';
  if (/edge/.test(s)) return 'Microsoft Edge';
  if (/firefox/.test(s)) return 'Mozilla Firefox';
  if (/brave/.test(s)) return 'Brave';
  if (/opera/.test(s)) return 'Opera';
  if (/vivaldi/.test(s)) return 'Vivaldi';
  return String(n);
}
// An app that is that browser itself ("Google Chrome", "Firefox", "Brave Browser"), as engine.js
// isBrowserEntry: not another app with the word in its name ("Chrome Remote Desktop Host").
function isBrowserApp(name, full) {
  var n = lc(name), f = lc(full), s = lc(String(full).replace(/^(Google|Microsoft|Mozilla) /, ''));
  return n === f || n === s || n === s + ' browser' || (n.indexOf(f) === 0 && /^[^a-z0-9]/.test(n.slice(f.length)));
}
function macKey(ver) { var p = String(ver || '').split('.'); if (!p[0]) return null; return p[0] === '10' ? '10.' + (p[1] || '0') : p[0]; }
function endOf(spec) {
  var m = /^(\d{4})-(\d{2})$/.exec(String(spec || ''));
  if (m) return Date.UTC(+m[1], +m[2], 0, 23, 59, 59);
  var t = Date.parse(String(spec || '') + 'T23:59:59Z');
  return isNaN(t) ? null : t;
}
// The last version of this browser for this macOS (its line in browserLimits), or null when the newest one runs here.
function browserLimit(appName, rules, osVersion) {
  var full = browserName(appName), lims = obj(obj(rules.browserLimits).macos), osv = macKey(osVersion), list = lims[full];
  if (full === 'Safari' || !isBrowserApp(appName, full)) return null;
  if (!list && arr(rules.chromiumBrowsers).indexOf(full) >= 0) list = lims['Google Chrome'];
  return osv === null ? null : find(arr(list), function (x) { return isArr(x) && cmpVer(osv, x[0]) <= 0; }) || null;
}
// A browser that gets no more updates on this macOS: what its row says (how), and whether a newer version than
// this one still runs here (newer; unsure: not known). null for one that still gets them.
function frozenBrowser(appName, version, rules, osVersion, ref) {
  var lim = browserLimit(appName, rules, osVersion), extra = obj(lim && lim[3]), full = browserName(appName), last;
  if (!lim) return null;
  // Firefox ESR: still updated (to its ESR line) until the date the KB gives.
  if (extra.esr && ref !== null && endOf(extra.until) !== null && ref <= endOf(extra.until)) return null;
  // (Opera and Vivaldi count their versions in another way than Chrome, whose limits they have)
  last = full === 'Opera' || full === 'Vivaldi' ? undefined : verNums(lim[1])[0];
  if (last === undefined) return { unsure: true, how: 'Its newest versions do not run on this version of macOS.' };
  if (verNums(version)[0] < last) return { newer: true, suggested: true, how: 'A newer version still runs on this version of macOS: open it and choose Check for Updates.' };
  return { how: 'No newer version of it runs on this version of macOS.' };
}
// Brave's file has Chromium's main number in front of its own version (150.1.92.141): without it, as
// Brave's own page and Homebrew's list name it (1.92.141).
function ownVersion(v, bundleId) { return /^com\.brave\.browser/i.test(str(bundleId)) ? str(v).replace(/^\d+\.(?=\d+\.\d+\.\d+$)/, '') : v; }

// ------------------------------------------------------------- app paths
// Where an app from scan.json lives, as the check found it: /Applications/X.app,
// /Applications/Folder/X.app or /Users/<user>/Applications/X.app. null for anything else.
function validName(n) { return typeof n === 'string' && n.length > 0 && n.length <= 255 && n !== '.' && n !== '..' && !/[\/\u0000-\u001f\u007f\u2028\u2029]/.test(n); }
function appPath(a, user) {
  var name = String(a.name || ''), loc = a.location === null || a.location === undefined ? '' : String(a.location), m;
  if (!validName(name)) return null;
  if (loc === '') return '/Applications/' + name + '.app';
  if (loc === 'user') return validName(user) ? '/Users/' + user + '/Applications/' + name + '.app' : null;
  // A folder inside Applications (the check looks one folder deep). In tests the folder
  // starts with the test root; only the part from /Applications on is kept.
  m = /\/Applications\/([^\/]+)$/.exec(loc);
  if (m && validName(m[1]) && !/\.app$/i.test(m[1])) return '/Applications/' + m[1] + '/' + name + '.app';
  return null;
}
var PATH_RX = /^\/(Applications\/([^\/]+\/)?|Users\/[^\/]+\/Applications\/)[^\/]+\.app$/;
function safePath(p, user) {
  if (typeof p !== 'string' || !PATH_RX.test(p) || /[\u0000-\u001f\u007f\u2028\u2029]/.test(p)) return false;
  var parts = p.split('/'), i;
  for (i = 1; i < parts.length; i++) if (parts[i] === '.' || parts[i] === '..' || parts[i] === '') return false;
  if (parts[1] === 'Users' && parts[2] !== user) return false;
  if (parts[1] === 'Applications' && parts.length === 4 && /\.app$/i.test(parts[2])) return false;
  return true;
}
// The files that start a program with the Mac (launchd's own lists), directly in these three folders only, and
// never one of Apple's. USER: the signed-in user, whose own folder it may be.
var START_RX = /^\/(Library|Users\/[^\/]+\/Library)\/(LaunchAgents|LaunchDaemons)\/([A-Za-z0-9][^\/\x00-\x1f\x7f\u2028\u2029]{0,190})\.plist$/;
function startOk(p, user) {
  var m = START_RX.exec(str(p));
  if (!m || /^com\.apple\./i.test(m[3])) return false;
  return m[1] === 'Library' || (!!user && m[1] === 'Users/' + user + '/Library' && m[2] === 'LaunchAgents');
}
// Where the check found it: its scope says which folder.
function startPath(x, user) {
  var scope = str(x.scope), dir = scope === 'user' ? (user ? '/Users/' + user + '/Library/LaunchAgents/' : '') : scope === 'system daemon' ? '/Library/LaunchDaemons/' : '/Library/LaunchAgents/';
  var p = dir + str(x.name) + '.plist';
  return dir && startOk(p, user) ? p : '';
}
// A maker's download as makerDownload gave it, checked again when the plan is carried out.
function makerOk(m) {
  return isObj(m) && MAKER_URL.test(str(m.url)) && str(m.url).length <= 1500 && /^([0-9a-f]{64})?$/.test(str(m.sha)) &&
    (m.kind === 'app' ? /\.app$/i : m.kind === 'pkg' ? /\.pkg$/i : /^\b$/).test(str(m.file)) && !MAKER_BAD.test(str(m.file)) && str(m.file).length <= 200;
}
var MAKER_URL = /^https:\/\/[A-Za-z0-9.-]+\.[A-Za-z]{2,}(:443)?\/[\x21-\x7e]*$/;
var MAKER_BAD = /^\/|(^|\/)\.\.?(\/|$)|\/\/|[\x00-\x1f\x7f*?\[\]\\\u2028\u2029]/;
var TOKEN_RX = /^[A-Za-z0-9][A-Za-z0-9@._+\-]*(\/[A-Za-z0-9][A-Za-z0-9@._+\-]*){0,2}$/;
function safeToken(t) { return typeof t === 'string' && t.length <= 200 && TOKEN_RX.test(t) && t.indexOf('..') < 0; }
function slug(name) { return lc(name).replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, ''); }

// The app names a Homebrew cask puts in /Applications: its "app" artifacts (the target name
// when it renames one) and, for casks that run an installer package, the apps it deletes when
// uninstalled (zoom.us.app, Microsoft Teams.app).
function caskAppFiles(c) {
  var out = [];
  arr(c.artifacts).forEach(function (art) {
    if (!isObj(art)) return;
    var apps = arr(art.app);
    if (apps.length) {
      var target = find(apps, function (v) { return isObj(v) && typeof v.target === 'string'; });
      var n = String(target ? target.target : (typeof apps[0] === 'string' ? apps[0] : '')).replace(/^.*\//, '');
      if (/\.app$/i.test(n) && out.indexOf(n) < 0) out.push(n);
    }
    arr(art.uninstall).forEach(function (u) {
      arr(isObj(u) ? u['delete'] : null).forEach(function (d) {
        if (typeof d === 'string' && /^\/Applications\/[^\/*]+\.app$/.test(d) && out.indexOf(d.slice(14)) < 0) out.push(d.slice(14));
      });
    });
  });
  return out;
}
// Where a cask puts its one app, when that is all it does: its parts are one app, put directly in
// /Applications (the index gives where as "target"), and things that are not run when it is
// installed (what its uninstall removes, command-line links in Homebrew's own folder, help
// files). Returns '' for any other cask: one with an installer package, its own install steps
// (preflight, postflight), other casks or tools it needs, or files elsewhere can ask for the
// administrator's password or change more than the app. The same must hold for every macOS
// the cask has its own parts for (variations), or it is not simple either.
var SIMPLE_PARTS = ['app', 'zap', 'uninstall', 'binary', 'command_wrapper', 'manpage', 'bash_completion', 'zsh_completion', 'fish_completion'];
function caskSimple(c) {
  var base = caskSimpleParts(c.artifacts, c.depends_on), vars = obj(c.variations);
  Object.keys(vars).forEach(function (k) {
    var v = obj(vars[k]);
    if (/linux/.test(k) || (v.artifacts === undefined && v.depends_on === undefined)) return;
    if (caskSimpleParts(v.artifacts !== undefined ? v.artifacts : c.artifacts, v.depends_on !== undefined ? v.depends_on : c.depends_on) !== base) base = '';
  });
  return base;
}
function caskSimpleParts(artifacts, dependsOn) {
  var dest = [], ok = true;
  arr(artifacts).forEach(function (art) {
    if (!isObj(art)) { ok = false; return; }
    var keys = Object.keys(art).filter(function (k) { return k !== 'target'; }), k = keys[0], t = art.target;
    if (keys.length !== 1 || SIMPLE_PARTS.indexOf(k) < 0) { ok = false; return; }
    if (k === 'app') {
      var apps = arr(art.app), name = typeof apps[0] === 'string' ? apps[0] : '';
      var rename = isObj(apps[1]) && typeof apps[1].target === 'string' ? apps[1].target : null;
      if (!name || apps.length > 2 || (apps.length === 2 && rename === null)) { ok = false; return; }
      if (typeof t !== 'string') { ok = false; return; }
      dest.push(t);
    } else if (k !== 'zap' && k !== 'uninstall' && !(typeof t === 'string' && t.indexOf('$HOMEBREW_PREFIX/') === 0 && t.indexOf('..') < 0)) {
      ok = false;
    }
  });
  var dep = obj(dependsOn);
  if (Object.keys(dep).some(function (k) { return k !== 'macos' && k !== 'arch'; })) ok = false;
  return ok && dest.length === 1 && /^\/Applications\/[^\/]+\.app$/.test(dest[0]) ? dest[0] : '';
}
function handoverToken(t) { return typeof t === 'string' && /^[a-z0-9][a-z0-9@.+_-]*$/.test(t) && t.indexOf('..') < 0 && t.length <= 100; }
function caskQuits(c) {
  var out = [];
  arr(c.artifacts).forEach(function (art) {
    if (!isObj(art)) return;
    arr(art.uninstall).forEach(function (u) { arr(isObj(u) ? u.quit : null).forEach(function (q) { if (typeof q === 'string') out.push(lc(q)); }); });
  });
  return out;
}
function caskFloor(c) {
  var m = obj(obj(c.depends_on).macos), f = arr(m['>='])[0];
  return typeof f === 'string' && /^\d+(\.\d+)*$/.test(f) ? f : '';
}
// The version of a cask for this Mac: { version, blocked, unsure }. Its "version" is for Apple silicon; under
// "variations" is what is different, by macOS, on an Intel Mac (big_sur, ...) and on an older macOS with
// Apple silicon (arm64_big_sur, ...): often only the download, sometimes an older version. No macOS before
// 11 is named there. A Mac older than that is blocked, as below a cask's floor, when macOS 11 already needs an
// older version (calibre 9 on macOS 10.12); else nothing says whether the version runs there: unsure.
var MACOS_NAMES = { '11': 'big_sur', '12': 'monterey', '13': 'ventura', '14': 'sonoma', '15': 'sequoia', '26': 'tahoe', '27': 'golden_gate' };
function caskForMac(c, osVersion, arm) {
  var old = cmpVer(osVersion, '11') < 0, floor = caskFloor(c), top = str(c.version).split(',')[0];
  var v = obj(obj(c.variations)[(arm ? 'arm64_' : '') + MACOS_NAMES[old ? '11' : verNums(osVersion)[0]]]), own = str(v.version).split(',')[0];
  function mine(k) { return v[k] !== undefined ? v[k] : c[k]; }
  // Only for Apple silicon: not for an Intel Mac.
  var archs = arr(obj(mine('depends_on')).arch).map(function (x) { return isObj(x) ? str(x.type) : str(x); });
  var chip = !arm && archs.length > 0 && archs.every(function (x) { return /^arm/.test(x); });
  if (!/^\d/.test(own)) own = top;
  return { version: old ? top : own, blocked: chip || (old && own !== top) || !!(floor && cmpVer(osVersion, floor) < 0), chip: chip, unsure: old && !floor && own === top, maker: makerDownload(mine('url'), mine('sha256'), mine('artifacts'), mine('container'), mine('url_specs')) };
}
// The maker's own download of a cask, when it holds one app or one installer package and nothing else has to
// be run: { url, sha ('' when the maker replaces the file under one address), kind: 'app' or 'pkg', file: where
// it is in the download }. Else null.
function makerDownload(url, sha, artifacts, container, specs) {
  // (a download that needs its own request, a page to be read first or a sign-in, is left to the person)
  if (typeof url !== 'string' || obj(container).nested || Object.keys(obj(specs)).some(function (k) { return k !== 'verified'; })) return null;
  var apps = [], pkgs = [], other = false;
  arr(artifacts).forEach(function (art) {
    if (!isObj(art)) { other = true; return; }
    if (art.app !== undefined) apps.push(str(arr(art.app)[0]));
    else if (art.pkg !== undefined) { pkgs.push(str(arr(art.pkg)[0])); if (arr(art.pkg).length > 1) other = true; }
    else if (art.installer !== undefined || art.suite !== undefined || art.artifact !== undefined) other = true;
  });
  var file = apps.length === 1 && !pkgs.length ? apps[0] : pkgs.length === 1 && !apps.length ? pkgs[0] : '', kind = apps.length ? 'app' : 'pkg';
  var m = { url: url, sha: /^[0-9a-f]{64}$/i.test(str(sha)) ? lc(sha) : '', kind: kind, file: file };
  return !other && file && makerOk(m) ? m : null;
}

// The casks that may be app A, from the ones that put an app of its name in /Applications: without "@" (not a
// beta or an old line), then the ones that quit its bundle id when uninstalled, then the ones for it alone
// (microsoft-teams, not the Office package it is in). The ESR line of Firefox and Thunderbird, whose version has a
// second number (153.9.0; 162.0.1 is the usual one), has a cask of its own, and is never compared with another.
function casksFor(a, list) {
  function keep(fn) { var l = list.length > 1 ? list.filter(fn) : []; if (l.length) list = l; }
  var esr = /^(firefox|thunderbird)\.app$/.exec(lc(a.file));
  if (esr && (/esr/i.test(str(a.version)) || verNums(a.version)[1] > 0)) return list.filter(function (x) { return x.token === esr[1] + '@esr'; });
  keep(function (x) { return x.token.indexOf('@') < 0; });
  keep(function (x) { return x.quits.indexOf(lc(a.bundleId)) >= 0; });
  keep(function (x) { return x.alone; });
  return list;
}

// Whether a cask is for another app of the same name (ChatGPT, and the older ChatGPT): it names the apps it quits,
// and nowhere the one that is here. Its version then says nothing about that one.
function otherApp(a, x) { return !!a.bundleId && x.quits.length > 0 && x.says.indexOf(lc(a.bundleId)) < 0; }

// For every app instead of a fixed list: which apps
// Homebrew's public cask index (formulae.brew.sh/api/cask.json) has a newer version of. Used by
// the update step (choices) and the check (appupdates), so both say the same. apps: [{ file: 'Firefox.app', version, bundleId, ... }]. Returns one entry per app that a
// newer version was found for: { app, token, version, floor, blocked, unsure }, where blocked means that
// version needs a newer macOS than osVersion, and unsure that it is not known whether it is one for
// this app and this Mac. When more than one cask is left for an app (Zoom and Zoom for IT admins, two
// LibreOffice lines), the lowest version counts, and it is not known which cask the app is (simple: '').
function indexMatches(apps, index, osVersion, arm) {
  var want = {}, cand = {}, out = [];
  arr(apps).forEach(function (a) { if (isObj(a) && a.file && a.version) { var k = '$' + lc(a.file); (want[k] = want[k] || []).push(a); } });
  arr(index).forEach(function (c) {
    if (!isObj(c) || !safeToken(c.token) || c.deprecated === true || c.disabled === true) return;
    var files = caskAppFiles(c), mac = caskForMac(c, osVersion, arm);
    if (!/^\d/.test(mac.version)) return;
    files.forEach(function (f) {
      var k = '$' + lc(f);
      if (!want[k]) return;
      (cand[k] = cand[k] || []).push({ token: c.token, version: mac.version, floor: caskFloor(c), blocked: mac.blocked, unsure: mac.unsure, chip: mac.chip, maker: mac.maker, alone: files.length === 1, quits: caskQuits(c), says: lc(JSON.stringify(arr(c.artifacts))), simple: caskSimple(c) });
    });
  });
  Object.keys(cand).forEach(function (k) {
    want[k].forEach(function (a) {
      // A build number (5071136) is not comparable with a version (1.0.12): no answer.
      var list = casksFor(a, cand[k]).filter(function (x) { return (str(x.version).indexOf('.') < 0) === (str(a.version).indexOf('.') < 0); });
      list.sort(function (x, y) { return cmpVer(x.version, y.version) || x.token.length - y.token.length; });
      var x = find(list, function (y) { return newerThanInstalled(y.version, a.version); });
      if (!x) return;
      out.push({ app: a, token: x.token, version: clean(x.version, 60), floor: x.floor, blocked: x.blocked, unsure: x.unsure || x !== list[0] || otherApp(a, x), simple: list.length === 1 ? x.simple : '', quits: x.quits, chip: x.chip, maker: x.maker });
    });
  });
  return out;
}

// appupdates APPS INDEX OSVERSION [OUTDATED [ARCH [RULES]]]: the check's program updates.
// APPS is the app scan ([{name, file, version, bundleId, signer}]), INDEX Homebrew's public cask
// index, OUTDATED what `brew outdated --json=v2` said ("-" when missing), ARCH the processor (arm64 or
// x86_64), RULES rules.json. Prints "OK", whether Homebrew's answer and the index could be read (1 or
// 0) and how many apps could not be compared with their newest version, then one line per program:
//   U US kind US name US id US version US available
// kind formula or cask (from Homebrew, which wins for what it installed) or app (from the index,
// id = its cask name). Apple's own apps and App Store apps are left to Apple's updates. A cask
// is named by its app (Google Chrome, not google-chrome) with the app's own version, and left
// out when the app has already updated itself (as the update step does).
function appUpdates(argv) {
  var apps = arr(parseJson(readText(opt(argv[0]), 16777216)));
  var index = parseJson(readText(opt(argv[1]), 134217728));
  var osVersion = String(argv[2] || '');
  var outdated = parseJson(readText(opt(argv[3]), 8388608));
  var rules = obj(parseJson(readText(opt(argv[5]))));
  var brewOk = isObj(outdated) && (isArr(outdated.formulae) || isArr(outdated.casks));
  var indexOk = isArr(index) && index.length > 0;
  var lines = [], brewCasks = {}, brewFiles = {}, n = 0, unsure = 0, byToken = {};
  if (indexOk) index.forEach(function (c) { if (isObj(c) && typeof c.token === 'string') byToken['$' + c.token] = c; });
  apps.forEach(function (a) { if (isObj(a)) a.version = ownVersion(a.version, a.bundleId); });
  // The scanned app a cask installed: by the cask's app files, else by its name.
  function caskApp(token) {
    var c = byToken['$' + token], files = c ? caskAppFiles(c).map(function (x) { return lc(x); }) : [];
    return find(apps, function (a) {
      return isObj(a) && a.name && (files.length ? files.indexOf(lc(str(a.file) || a.name + '.app')) >= 0 : slug(a.name) === token);
    }) || null;
  }
  function line(kind, name, id, version, available) {
    lines.push(['U', kind, clean(name, 200), clean(id, 200), clean(version, 60), clean(available, 60)].join(US));
  }
  if (brewOk) {
    [['formula', outdated.formulae], ['cask', outdated.casks]].forEach(function (pair) {
      arr(pair[1]).forEach(function (x) {
        if (!isObj(x) || n >= 200) return;
        var token = clean(x.name, 200), name = token, version = arr(x.installed_versions).join(', '), app, c;
        if (!token) return;
        if (pair[0] === 'cask') {
          brewCasks[token] = true;
          app = caskApp(token);
          c = byToken['$' + token];
          if (app && app.version) {
            if (!newerThanInstalled(String(x.current_version || '').split(',')[0], str(app.version))) return;
            version = str(app.version);
          }
          name = app ? str(app.name) : (c && typeof arr(c.name)[0] === 'string' ? arr(c.name)[0] : token);
        }
        n++;
        line(pair[0], name, token, version, x.current_version);
      });
    });
  }
  if (indexOk) {
    // The apps of the casks Homebrew already listed.
    index.forEach(function (c) { if (isObj(c) && brewCasks[c.token]) caskAppFiles(c).forEach(function (f) { brewFiles['$' + lc(f)] = true; }); });
    // (A browser with a last version for this macOS is judged by that, under the report's Web browsers.)
    var mine = apps.filter(function (a) {
      return isObj(a) && a.name && a.version && !/^com\.apple\./.test(str(a.bundleId)) && a.signer !== 'Apple' && a.signer !== 'App Store' && validName(str(a.file).replace(/\.app$/i, '')) &&
        /\.app$/i.test(str(a.file)) && !brewFiles['$' + lc(a.file)] && !browserLimit(a.name, rules, osVersion);
    });
    var found = indexMatches(mine, index, osVersion, argv[4] === 'arm64').filter(function (m) { return !m.blocked && !brewCasks[m.token]; });
    unsure = found.filter(function (m) { return m.unsure; }).length;
    found = found.filter(function (m) { return !m.unsure; });
    found.sort(function (a, b) { return lc(a.app.name) < lc(b.app.name) ? -1 : lc(a.app.name) > lc(b.app.name) ? 1 : 0; });
    found.slice(0, 300 - n).forEach(function (m) { line('app', m.app.name, m.token, m.app.version, m.version); });
  }
  return ['OK', brewOk ? '1' : '0', indexOk ? '1' : '0', String(unsure)].join(US) + '\n' + (lines.length ? lines.join('\n') + '\n' : '');
}

// ------------------------------------------------------- Microsoft AutoUpdate
// Microsoft AutoUpdate's ids for the apps it updates, and the app names they belong to. The
// ids come from Microsoft's msupdate documentation. MSau04 is AutoUpdate itself, which updates first when it is listed.
var MAU_APPS = {
  MSWD2019: ['Microsoft Word'], MSWD15: ['Microsoft Word'],
  XCEL2019: ['Microsoft Excel'], XCEL15: ['Microsoft Excel'],
  PPT32019: ['Microsoft PowerPoint'], PPT315: ['Microsoft PowerPoint'],
  OPIM2019: ['Microsoft Outlook'], OPIM15: ['Microsoft Outlook'],
  ONMC2019: ['Microsoft OneNote'], ONMC15: ['Microsoft OneNote'],
  TEAMS21: ['Microsoft Teams', 'Microsoft Teams (work or school)'], TEAMS10: ['Microsoft Teams classic'],
  EDGE01: ['Microsoft Edge'], ONDR18: ['OneDrive'], WDAV00: ['Microsoft Defender', 'Microsoft Defender ATP'],
  MSRD10: ['Windows App', 'Microsoft Remote Desktop'], IMCP01: ['Company Portal']
};
// What `msupdate --list` offers. { ids: [{id, version}], self }
// or null when it gave no answer (it waits for its helper and may time out).
function parseMau(text) {
  if (typeof text !== 'string' || !text) return null;
  var t = text.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, ' ');
  if (/Timeout while waiting/i.test(t)) return null;
  var at = t.indexOf('Updates available:');
  if (at < 0) return /No (new )?updates/i.test(t) ? { ids: [], self: false } : null;
  var listed = t.slice(at + 18), ids = [];
  Object.keys(MAU_APPS).forEach(function (id) {
    var m = new RegExp('\\b' + id + '\\b([^\\n]*)').exec(listed), v;
    if (!m) return;
    v = /\b(\d+\.\d+(?:\.\d+)*)\b/.exec(m[1]);
    ids.push({ id: id, version: v ? v[1] : '' });
  });
  return { ids: ids, self: /\bMSau04\b/.test(listed) };
}

// ------------------------------------------------------------- macOS updates
// softwareupdate --list, old and new layouts: "* Label: X" then "Title: Y, Version: 1.2, Size:
// ..., Action: restart" or "   * X" then
// "\tY (1.2), 1882214K [recommended] [restart]" (before macOS 10.15).
function parseSoftwareUpdate(text) {
  if (typeof text !== 'string' || !text) return null;
  if (/No new software available/i.test(text)) return [];
  if (!/found the following/i.test(text)) return null;
  var out = [], lines = text.split(/\r?\n/), label = null, i, l, t, v;
  for (i = 0; i < lines.length; i++) {
    l = lines[i];
    if (/^\s*\*\s/.test(l)) { label = l.replace(/^\s*\*\s*/, '').replace(/^Label:\s*/, ''); continue; }
    if (label !== null && /\S/.test(l)) {
      t = l.replace(/^\s+/, '').replace(/^Title:\s*/, '');
      v = /Version:\s*([^,]*)/.exec(l) || /\(([0-9][0-9.]*)\)/.exec(l);
      out.push({ label: clean(label, 120), title: titleOf(t) || clean(label, 120), version: v ? clean(v[1], 30) : '', restart: /restart/i.test(l) });
      label = null;
    }
  }
  return out;
}
function titleOf(t) {
  return clean(String(t || '').replace(/,\s*Version:.*$/, '').replace(/,\s*\d+K\b.*$/i, '').replace(/,\s*Size:.*$/, '').replace(/\s*\([0-9][0-9.]*\)\s*$/, ''), 120);
}
// The major version: 26 for macOS 26.x, 10.15 for macOS 10.15.x.
function osKey(v) { var p = String(v || '').split('.'); return p[0] === '10' ? (p[1] ? '10.' + p[1] : '') : (/^\d+$/.test(p[0]) ? p[0] : ''); }
// A new major version of macOS is optional and never part of the
// update step (an unreadable version on a macOS update counts as major, never a guess); otherwise
// note whether it restarts the Mac.
function classifyUpdate(u, os) {
  var system = /^(macOS|OS X|Mac OS X)\b/i.test(u.label || '') || /^(macOS|OS X|Mac OS X)\b/i.test(u.title || '');
  var key = osKey(u.version || (/(\d+(?:\.\d+)+)/.exec(u.title || '') || [])[1]);
  return { title: u.title, version: u.version || '', restart: u.restart === true, major: system && (!key || key !== osKey(os.version)) };
}

function osInfo(ver) {
  var p = String(ver || '').split('.'), major = parseInt(p[0], 10) || 0, minor = parseInt(p[1], 10) || 0;
  // Where macOS updates are installed: System Settings (13+), System Preferences (10.14-12),
  // or the App Store (10.13 and earlier).
  var where = major >= 13 ? 'settings' : (major >= 11 || (major === 10 && minor >= 14)) ? 'preferences' : 'appstore';
  return { version: clean(ver, 40), major: major, minor: minor, where: where };
}

// How an app that this page cannot update gets its updates.
function selfHow(row) {
  if (row.store) return 'Updates from the App Store.';
  if (/^com\.adobe\./i.test(row.bundleId || '') || /^Adobe /i.test(row.name)) return "Adobe's own updater keeps it current: open it, or use Creative Cloud.";
  if (/^com\.microsoft\./i.test(row.bundleId || '')) return 'Microsoft AutoUpdate keeps it current: open it and choose Help > Check for Updates.';
  return 'It updates itself: open it and choose Check for Updates.';
}

// ------------------------------------------------------------- ignored
// The report's rules, as they are (app/engine.js appKey, baseName, sameProgram, verMajor, isIgnored,
// qacIgnored): names are compared without "(64-bit)" and version numbers, a Homebrew name such as
// google-chrome matches Google Chrome, and "Python 2" left alone says nothing about "Python 3".
function appKey(name) { return lc(name).replace(/\s*\(.*?\)\s*/g, ' ').replace(/\s+/g, ' ').trim(); }
function baseName(name) {
  return String(name || '').replace(/\s*\(.*?\)\s*/g, ' ').replace(/\b(version\s+)?v?\d+(\.\d+)+\b/ig, ' ')
    .replace(/\s+\d+\s*$/, ' ').replace(/\s+-\s*$/, ' ').replace(/\s+/g, ' ').trim();
}
function alnum(s) { return lc(s).replace(/[^a-z0-9]+/g, ''); }
function sameProgram(a, p) {
  if (!a || !p || !a.name || !p.name) return false;
  var k = appKey(a.name);
  if (k && k === appKey(p.name)) return true;
  var b = lc(baseName(a.name));
  if (b.length >= 3 && b === lc(baseName(p.name))) return true;
  var n = alnum(a.name);
  if (n.length >= 3 && (n === alnum(p.name) || (p.id && n === alnum(p.id)))) return true;
  return !!(a.id && p.id && lc(a.id) === lc(p.id));
}
function verMajor(name) {
  var t = String(name || '').replace(/\s*\(.*?\)\s*/g, ' ');
  var m = /\b(?:version\s+)?v?(\d+)(?:\.\d+)+\b/i.exec(t) || /\s(\d+)\s*$/.exec(t);
  return m ? m[1] : null;
}
// Whether the program X ({name}) is one of IGNORED.
function isIgnored(ignored, x) {
  return ignored.some(function (i) {
    if (!sameProgram(x, i)) return false;
    if (x.id && i.id && lc(x.id) === lc(i.id)) return true;
    var a = verMajor(x.name), b = verMajor(i.name);
    return a === null || b === null || a === b;
  });
}
// FILES: the update.json files of earlier runs (the arguments after INDEX). Their runs in time order
// (finished, else started); "ignore" done leaves a program alone until a later run does something
// else with it (an update or removal, done or failed; one that was skipped changes nothing). Dry runs
// count for nothing. [{name, id}]
function ignoredPrograms(files) {
  var runs = [], out = [];
  files.forEach(function (file) {
    if (!file) return;
    var d = parseJson(readText(file, 33554432));
    arr(obj(d).runs).forEach(function (run) { if (isObj(run) && run.dryRun !== true) runs.push(run); });
  });
  var when = function (r) { return Date.parse(str(r.finishedAt)) || Date.parse(str(r.startedAt)) || 0; };
  runs.map(function (r, i) { return [when(r), i, r]; }).sort(function (a, b) { return a[0] - b[0] || a[1] - b[1]; }).forEach(function (x) {
    arr(x[2].programs).forEach(function (p) {
      if (!isObj(p) || !p.name) return;
      var item = { name: String(p.name), id: p.id ? String(p.id) : '' };
      var at = -1;
      out.forEach(function (q, i) { if (at < 0 && sameProgram(q, item)) at = i; });
      if (p.action === 'ignore') { if (p.result === 'done' && at < 0) out.push(item); return; }
      if (p.result === 'skipped') return;
      if (at >= 0) out.splice(at, 1);
    });
  });
  return out;
}

// Apps (by their cask) whose makers sell each main version: a licence for version 6 may not open version 7.
var PAID_MAIN = ['a-better-finder-rename', 'ableton-live-suite', 'accordance', 'acorn', 'airfoil', 'alfred', 'audio-hijack', 'banktivity',
  'bartender', 'bbedit', 'beyond-compare', 'bookends', 'camtasia', 'carbon-copy-cloner', 'charles', 'crossover', 'dash', 'default-folder-x',
  'devonagent', 'devonthink', 'dorico', 'downie', 'farrago', 'filemaker-pro', 'fission', 'forklift', 'glyphs', 'graphicconverter', 'hazel',
  'houdahspot', 'hype', 'istat-menus', 'kaleidoscope', 'keyboard-maestro', 'launchbar', 'little-snitch', 'loopback', 'marked-app', 'moneydance',
  'moom', 'mountain-duck', 'navicat-premium', 'nitro-pdf-pro', 'omnifocus', 'omnigraffle', 'omnioutliner', 'omniplan', 'parallels', 'pdf-expert',
  'pdfelement', 'permute', 'piezo', 'postico', 'rapidweaver', 'screenflow', 'scrivener', 'snagit', 'soulver', 'soundsource', 'superduper',
  'surge', 'swinsian', 'transmit', 'typeface', 'typinator', 'yojimbo'];

// ------------------------------------------------------------- the choices
// choices ROOT INPUTS SCAN RULES OUTDATED CASKS SULIST MAULIST INDEX [UPDATEJSON...]: files are given as
// arguments ("-" when missing); INPUTS holds the rest (user, os, dryRun, what each check
// answered, admin: the user is an administrator, and brew_can: Homebrew could be installed on this Mac).
function choices(argv) {
  function file(n, max) { return opt(argv[n]) ? readText(opt(argv[n]), max) : null; }
  var root = opt(argv[0]).replace(/\/+$/, '');
  var inp = obj(parseJson(file(1, 1048576)));
  var before = obj(parseJson(file(2, 67108864)));
  var rules = obj(parseJson(file(3)));
  var outdated = parseJson(file(4, 8388608));
  var caskInfo = parseJson(file(5, 67108864));
  var suText = file(6, 1048576);
  var mauText = file(7, 1048576);
  var index = parseJson(file(8, 134217728));
  var ignored = ignoredPrograms(argv.slice(9));
  var user = clean(inp.user, 255);
  if (!/^[A-Za-z0-9_][A-Za-z0-9._-]*$/.test(user)) user = '';
  var os = osInfo(inp.os);
  var dryRun = inp.dryRun === true;
  // none (not on this Mac), ok, timeout, failed, or root (no one signed in to run it as).
  var brewState = oneOf(inp.brew, ['none', 'ok', 'timeout', 'failed', 'root'], 'none');
  // Homebrew is not here and this Mac can have it (Apple silicon, macOS 15 or later): the page
  // offers to install it.
  var brewCan = brewState === 'none' && inp.brew_can === true;
  var mauState = oneOf(inp.mau_state, ['none', 'ok', 'timeout', 'failed', 'root'], 'none');
  // ok, offline (no connection), failed, or skipped (not asked).
  var indexState = oneOf(inp.index_state, ['ok', 'offline', 'failed', 'skipped'], 'skipped');
  if (before.platform !== 'macos' || !isObj(before.software)) throw new Error('scan.json is not a Mac check');
  var sw = obj(before.software), dev = obj(before.device);
  var apps = arr(sw.apps).filter(function (a) { return isObj(a) && a.name; });
  var rows = [], byName = {}, i;

  var rv = review(before, rules);
  // What the report says of this app: the item that stands for this very app (an old copy is only
  // the copy found old), else one for an app of the same name that is not about its version.
  function reviewOf(a) {
    return find(rv, function (x) { return arr(x.apps).indexOf(a) >= 0; }) ||
      find(rv, function (x) { return x.app && x.kind !== 'old' && lc(x.app.name) === lc(a.name); }) || null;
  }
  var checkedAt = Date.parse(str(before.collectedAt));
  if (isNaN(checkedAt)) checkedAt = null;

  function newRow(o) {
    var row = {
      name: '', version: '', available: '', icon: null, kind: null, verdict: null, why: '', how: '',
      source: 'app', id: null, bundleId: null, path: null, store: false,
      updater: null, brewId: null, brewKind: null, caskId: null, mauId: null, waits: [], also: [],
      newer: false, canUpdate: false, canRemove: false, action: 'keep', suggested: false, extras: [], starts: [], maker: null
    }, k;
    for (k in o) if (Object.prototype.hasOwnProperty.call(o, k)) row[k] = o[k];
    rows.push(row);
    return row;
  }
  // Update is ticked only for what the report says to update (as UpdateCore.ps1 Get-Choices). One
  // the report says to remove is left as it is (Keep) until the person chooses, and so is one it
  // says to ask about (a remote-control app, an unusual one, one from an unknown developer): the
  // report says to remove it if nobody knows it, so updating it is the person's choice too. So is a
  // new main version that may have to be bought.
  function offerUpdate(row, updater, available, token) {
    var main = verNums(available)[0];
    row.updater = updater;
    row.available = available;
    row.newer = true;
    row.canUpdate = true;
    row.suggested = true;
    if (PAID_MAIN.indexOf(token || row.brewId) >= 0 && main !== verNums(row.version)[0]) {
      row.why = (row.why ? row.why + ' ' : '') + 'Version ' + main + ' is a new main version and may need a new licence. Check with its maker first.';
    } else if (row.verdict !== 'remove' && row.verdict !== 'ask') row.action = 'update';
  }
  // An app the report says to remove (unwanted, not needed, or retired: the old Teams, Office 2011)
  // is never offered Update, nor said to update itself, even when Homebrew, Microsoft AutoUpdate or
  // the public index still list a version. Nor is a browser that gets no more updates on this macOS
  // (the report: "no longer updated"): the newer version does not run here. (Office 2016: see Microsoft AutoUpdate, below.)
  function noUpdate(row) { return row.verdict === 'remove' || row.frozen === true; }

  // Every app from the check that is not Apple's own and is still there, with the version it
  // has now (it may have changed since the check).
  // Two apps of the same name in different places (Office 2011's Excel in its own folder beside a
  // current Excel) are two rows: each its own version, verdict and updates.
  var paths = {};
  function startsOf(x) {
    var out = [];
    arr(x.starts).forEach(function (s) { var p = startPath(s, user); if (p && out.length < 40 && out.indexOf(p) < 0 && exists(root + p)) out.push(p); });
    return out;
  }
  apps.forEach(function (a) {
    if (isSystemApp(a)) return;
    var p = appPath(a, user);
    if (!p || !safePath(p, user) || !exists(root + p) || paths['$' + p]) return;
    paths['$' + p] = true;
    var k = '$' + lc(a.name);
    var r = reviewOf(a), version = plistVersion(root + p + '/Contents/Info.plist') || a.version, frozen = frozenBrowser(a.name, version, rules, os.version, checkedAt);
    // Never set to Remove for the person, whatever the rules say: the reason shows, and only they
    // choose Remove.
    var row = newRow({
      name: clean(a.name, 200), version: clean(ownVersion(version, a.bundleId), 60), icon: safeIcon(a.icon),
      kind: r ? r.kind : null, verdict: r ? r.verdict : null, why: r ? sentence(r.why) : '',
      id: clean(a.bundleId, 200) || null, bundleId: clean(a.bundleId, 200) || null, path: p, store: a.signer === 'App Store',
      canRemove: true, action: 'keep', suggested: !!r, frozen: !!frozen, unsigned: a.signer === 'unsigned', starts: r ? startsOf(r) : []
    });
    for (var f in frozen) row[f] = frozen[f];
    if (!byName[k]) byName[k] = row;
  });
  // An app's own uninstaller is shown with that app, not as an app of its own; removing the app
  // removes it too.
  rows.slice().forEach(function (r) {
    var a = find(apps, function (x) { return lc(x.name) === lc(r.name); }), main = a ? uninstallerOf(a, apps) : null;
    var m = main ? byName['$' + lc(main.name)] : null;
    if (!m || m === r || m.extras.length >= 4) return;
    m.extras.push({ name: r.name, path: r.path, bundleId: r.bundleId });
    m.why = (m.why ? m.why + ' ' : '') + 'Its uninstaller, ' + r.name + ', goes with it.';
    rows.splice(rows.indexOf(r), 1);
  });
  // Flagged programs whose app is not there. What starts them with the Mac is often left behind when an app is
  // dragged to the Trash (TeamViewer): that can be removed here. Of a browser plug-in: what can be done about it.
  rv.forEach(function (x) {
    if (x.app) return;
    var k = '$' + lc(x.name), left = startsOf(x);
    if (byName[k]) return;
    if (x.kind !== 'old' && !left.length) return;   // (gone since the check)
    byName[k] = newRow({
      name: clean(x.name, 200), kind: x.kind, verdict: x.verdict, source: left.length ? 'startup' : 'none', suggested: true, canRemove: left.length > 0, starts: left,
      why: sentence(x.kind === 'remote' ? x.why.replace(/ If you do not know who put it there, uninstall it\.$/, '') : x.why) + (x.kind === 'old'
        ? ' It is a browser plug-in, not an app, so it cannot be removed here. Ask someone who knows Macs to remove it.'
        : ' The app itself is not here, but ' + (left.length === 1 ? 'a part of it still starts' : left.length + ' parts of it still start') + ' with the Mac.')
    });
  });

  // Homebrew: which installed casks are which apps, then what is out of date.
  var casks = {};
  if (isObj(caskInfo)) {
    arr(caskInfo.casks).forEach(function (c) {
      if (!isObj(c) || !safeToken(c.token)) return;
      var files = caskAppFiles(c), apps = files.map(function (f) { return lc(f.replace(/\.app$/i, '')); }), suite = false, pkg = false;
      arr(c.artifacts).filter(isObj).forEach(function (x) {
        if (x.pkg) pkg = true;
        if (!x.suite) return;
        // A whole folder (SketchUp 2027), which Homebrew replaces or deletes with everything in it: every app
        // there is the cask's, known by its path.
        suite = true;
        if (/^\/Applications\/[^\/]+$/.test(str(x.target))) rows.forEach(function (r) {
          if (r.path && r.path.indexOf(x.target + '/') === 0) { files.push(r.path.slice(14)); apps.push(r.path); }
        });
      });
      casks[c.token] = { title: clean(arr(c.name)[0], 200), files: files, apps: apps, suite: suite, pkg: pkg };
    });
  }
  // The row of an app of this cask (NAME: of this one of its apps), else the app of the cask's own name (never
  // for a whole folder: it is not there under that name, so it is an older one): one that can be updated before
  // one that cannot, when two apps have the cask's app name, and the app of its own name before its others.
  function rowForCask(token, name) {
    var c = casks[token], names = name ? [name] : c ? c.apps : [];
    function own(r) { return slug(r.name) === token; }
    var list = rows.filter(function (r) { return r.source === 'app' && (names.indexOf(lc(r.name)) >= 0 || names.indexOf(r.path) >= 0 || (!name && !(c && c.suite) && own(r))); });
    return find(list, function (r) { return own(r) && !noUpdate(r); }) || find(list, function (r) { return !noUpdate(r); }) || list[0];
  }
  // (every app of a cask that has several, else the app of its name. Not one with an installer package (Office,
  // Zoom): Homebrew needs the Mac's password to update or remove it, which this step never types, so its apps
  // are updated by themselves and go to the Trash one by one.)
  Object.keys(casks).forEach(function (t) {
    function tie(n) { var r = rowForCask(t, n); if (r && !r.caskId) r.caskId = t; return r; }
    if (!casks[t].pkg && !casks[t].apps.filter(tie).length) tie('');
  });

  var brewChecked = brewState === 'ok' && isObj(outdated) && (isArr(outdated.formulae) || isArr(outdated.casks));
  if (brewChecked) {
    [['formula', outdated.formulae], ['cask', outdated.casks]].forEach(function (pair) {
      arr(pair[1]).slice(0, 300).forEach(function (x) {
        if (!isObj(x) || !safeToken(x.name) || x.pinned === true) return;
        var token = x.name, avail = clean(String(x.current_version || '').split(',')[0], 60), inst = clean(arr(x.installed_versions).join(', '), 60);
        var row = pair[0] === 'cask' ? rowForCask(token) : null;
        // `brew outdated --greedy` also lists apps that update themselves, from the version
        // Homebrew installed; the app may already be newer.
        if (row && row.version && !newerThanInstalled(avail, row.version)) return;
        if (row && noUpdate(row)) return;
        if (row && casks[token] && casks[token].pkg) { row.available = avail; row.newer = row.suggested = true; return; }
        if (!row) {
          row = newRow({
            name: clean(pair[0] === 'cask' && casks[token] && casks[token].title ? casks[token].title : token, 200),
            version: inst, why: pair[0] === 'formula' ? 'A command-line tool from Homebrew.' : '',
            source: pair[0], id: token, caskId: pair[0] === 'cask' ? token : null, canRemove: pair[0] === 'cask'
          });
        }
        row.brewId = token;
        row.brewKind = pair[0];
        if (!row.version) row.version = inst;
        offerUpdate(row, 'brew', avail);
      });
    });
  }

  // Microsoft AutoUpdate: the Microsoft apps it lists. Office from the App Store is updated by
  // the App Store instead.
  var mau = mauState === 'ok' ? parseMau(mauText) : null;
  if (mau) {
    mau.ids.forEach(function (u) {
      // By its names in order, never to an app the report says to remove: the old Teams' id
      // (TEAMS10) is only "Microsoft Teams classic", so it is never given to the new Teams; and the
      // new Teams' id passes over an old Teams named "Microsoft Teams" to "Microsoft Teams (work or
      // school)".
      var row = null;
      // Office 2016 (15 to 16.16) gets no new fixes, but AutoUpdate still gives it the last ones, and a Microsoft 365
      // left at such a version the current one: offered, not ticked. (Never on Office 2011, whose apps have the same names.)
      // Beside a current copy it comes second, and no copy gets a version older than its own.
      MAU_APPS[u.id].some(function (n) {
        var list = rows.filter(function (r) { return r.source === 'app' && !r.store && !r.updater && r.name === n && !(u.version && cmpVer(u.version, r.version) < 0); });
        row = find(list, function (r) { return !noUpdate(r); }) || find(list, function (r) { return r.kind === 'old' && cmpVer(r.version, '15') >= 0; });
        return !!row;
      });
      if (row) { row.mauId = u.id; offerUpdate(row, 'msupdate', clean(u.version, 60)); }
    });
  }

  // The version each app has against Homebrew's public cask index (for every app instead of a
  // fixed list): a newer version exists. Where Homebrew answers here, or can be installed now, an
  // app directly in /Applications whose cask only puts that app in place can be handed over to
  // Homebrew: it installs the newest version in its place (the old one goes to the Trash), and this
  // page updates it with Homebrew from then on (an administrator's account only: others may not
  // change the apps there). needsBrew: only once Homebrew is installed in this run.
  // Other apps update themselves or from their maker. unsure: it could not be compared.
  var indexChecked = indexState === 'ok' && isArr(index);
  var canHandOver = (brewChecked || brewCan) && inp.admin !== false;
  if (indexChecked) {
    var mine = [];
    rows.forEach(function (r) {
      if (r.source === 'app' && r.path && r.version && !r.updater && (!r.caskId || !brewChecked) && !r.store && !noUpdate(r) && !browserLimit(r.name, rules, os.version)) mine.push({ row: r, file: r.path.replace(/^.*\//, ''), version: r.version, bundleId: r.bundleId });
    });
    indexMatches(mine, index, os.version, dev.arch === 'arm64').forEach(function (m) {
      if (m.blocked) { m.app.row.how = 'The newest version (' + m.version + ') needs ' + (m.chip ? 'a Mac with Apple silicon.' : m.floor ? 'macOS ' + m.floor + ' or later.' : 'a newer macOS than this Mac has.'); return; }
      var row = m.app.row;
      if (m.unsure) { row.unsure = true; row.how = 'There may be a newer version. ' + selfHow(row); return; }
      row.available = m.version;
      row.newer = true;
      // The report names it under Program updates: suggested here too, with how it is updated.
      row.suggested = true;
      if (row.verdict === 'remove') return;
      // Handed over only where Homebrew puts the new version exactly where the old one is, under a name of
      // Homebrew's own casks (not another source's, owner/repo/name). update-mac.sh checks that it is the same app
      // (its bundle id) once the new version is in place.
      if (!canHandOver || !m.simple || m.simple !== row.path || !handoverToken(m.token) || !/^\/Applications\/[^\/]+\.app$/.test(row.path)) {
        // Not with Homebrew: with the maker's own download, which update-mac.sh checks against the app that is
        // here (the same company, the same app). asksAdmin: in /Applications only an administrator can change an
        // app; for anyone else macOS asks for an administrator's name and password.
        var own = !!user && row.path.indexOf('/Users/' + user + '/Applications/') === 0;
        if (!m.maker || row.unsigned || (own && m.maker.kind === 'pkg') || !/^(\/Users\/[^\/]+)?\/Applications\/[^\/]+\.app$/.test(row.path)) return;
        row.maker = m.maker;
        if (!own && inp.admin === false) row.asksAdmin = true;
        row.how = selfHow(row);
        offerUpdate(row, 'maker', m.version, m.token);
        return;
      }
      row.brewId = m.token;
      row.brewKind = 'cask';
      row.handover = true;
      row.needsBrew = brewCan;
      if (brewCan && !row.unsigned) row.maker = m.maker;   // (when installing Homebrew is not chosen)
      row.how = selfHow(row);
      offerUpdate(row, 'brew', m.version);
    });
  }
  // The apps each update or removal waits for while they are open: the row's own app and, for
  // a Homebrew cask, the apps the cask puts in the Applications folders (from `brew info`, or
  // else the public index) that are there now. A cask with none of them found is not updated
  // or removed here, as it could not be checked that it is closed.
  var byToken = null;
  function caskFiles(token) {
    if (casks[token]) return casks[token].files;
    if (!byToken) { byToken = {}; arr(index).forEach(function (x) { if (isObj(x) && typeof x.token === 'string') byToken['$' + x.token] = x; }); }
    return byToken['$' + token] ? caskAppFiles(byToken['$' + token]) : [];
  }
  rows.forEach(function (r) {
    var token = r.caskId || (r.brewKind === 'cask' ? r.brewId : null), w = r.path ? [r.path] : [];
    if (token) {
      caskFiles(token).forEach(function (n) {
        ['/Applications/' + n, user ? '/Users/' + user + '/Applications/' + n : ''].forEach(function (p) {
          if (p && safePath(p, user) && w.indexOf(p) < 0 && exists(root + p)) w.push(p);
        });
      });
    }
    r.waits = w;
    // Homebrew removes all the apps of a cask together (Airfoil and Airfoil Satellite).
    if (r.caskId && w.length > 1) w.forEach(function (p) {
      var n = p.replace(/^.*\//, '').replace(/\.app$/i, '');
      if (p !== r.path && lc(n) !== lc(r.name) && r.also.indexOf(n) < 0) r.also.push(n);
    });
    if (r.also.length) r.why = (r.why ? r.why + ' ' : '') + 'Removing it also removes ' + andList(r.also) + ', which came with it.';
    if (r.source !== 'cask' || w.length) return;
    r.canRemove = false;
    if (r.canUpdate) {
      r.canUpdate = false;
      r.updater = null;
      r.suggested = false;
      r.action = 'keep';
      r.how = 'Homebrew has a newer version, but its app was not found, so it cannot be checked that it is closed. Update it from the program itself.';
    }
  });
  rows.forEach(function (r) {
    // (Also a browser that was not compared with the public list: its last version for this macOS.)
    if (r.source === 'app' && !r.canUpdate && !r.how && (r.newer || r.store || browserLimit(r.name, rules, os.version)) && !noUpdate(r)) r.how = selfHow(r);
    if (r.verdict === 'update' && !r.canUpdate) r.why = r.why + ' Update it from the maker\'s website.';
  });
  // Programs an earlier UPDATE of this computer was told to ignore: not suggested again.
  rows.forEach(function (r) {
    // (by its name, as the report: app/engine.js isIgnored)
    if (!isIgnored(ignored, { name: r.name })) return;
    r.action = 'ignore';
    r.ignored = true;
    r.suggested = false;
  });
  function rank(r) { return r.ignored ? 5 : r.action === 'remove' ? 0 : (r.verdict === 'ask' || r.verdict === 'update') ? 1 : r.canUpdate ? 2 : r.newer ? 3 : 4; }
  rows.sort(function (a, b) { return rank(a) - rank(b) || (lc(a.name) < lc(b.name) ? -1 : lc(a.name) > lc(b.name) ? 1 : 0); });
  for (i = 0; i < rows.length; i++) rows[i].key = 'p' + i;

  // macOS updates: asked now, or else what the check found.
  var pending = parseSoftwareUpdate(suText), source = 'now';
  if (pending === null) {
    var bu = obj(before.updates);
    if (bu.scanned === true) {
      source = 'before';
      pending = arr(bu.pending).filter(isObj).map(function (p) {
        return { label: clean(p.label, 120), title: titleOf(p.title || p.label), version: clean(p.version, 30), restart: p.restart === true };
      }).filter(function (p) { return p.title; });
    } else source = null;
  }
  var storeApps = apps.filter(function (a) { return a.signer === 'App Store'; }).length;   // (Pages and iMovie too)
  var label = clean(dev.computerName, 120) || 'this Mac';

  return {
    version: 1,
    label: label,
    os: os.version ? 'macOS ' + os.version : '',
    model: clean(dev.marketingName || dev.model || dev.modelId, 120),
    dryRun: dryRun,
    user: user,
    brew: { found: brewState !== 'none', checked: brewChecked, why: brewChecked ? null : (brewState === 'ok' ? 'failed' : brewState === 'none' ? null : brewState), canInstall: brewCan },
    mau: { found: mauState !== 'none', checked: !!mau, why: mau ? null : (mauState === 'ok' ? 'failed' : mauState === 'none' ? null : mauState), self: !!(mau && mau.self) },
    index: { checked: indexChecked, why: indexChecked ? null : indexState },
    macos: {
      version: os.version, where: os.where, checked: pending !== null, source: pending === null ? null : source,
      pending: (pending || []).slice(0, 20).map(function (p) { return classifyUpdate(p, os); })
    },
    appStore: { apps: storeApps, separate: os.where !== 'appstore' },
    programs: rows
  };
}

function suggested(argv) {
  var c = obj(parseJson(readText(opt(argv[0]), 67108864)));
  var progs = arr(c.programs).filter(function (r) { return isObj(r) && r.suggested; }).map(function (r) {
    var o = {}, k;
    for (k in r) if (Object.prototype.hasOwnProperty.call(r, k) && ['icon', 'key', 'waits', 'maker', 'starts', 'unsigned'].indexOf(k) < 0) o[k] = r[k];
    return o;
  });
  var m = obj(c.macos), b = obj(c.brew);
  return safeJson({
    facts: {
      brew: !!b.found, brewChecked: !!b.checked, microsoftAutoUpdate: !!obj(c.mau).found, microsoftChecked: !!obj(c.mau).checked,
      indexChecked: !!obj(c.index).checked, macos: m.version || null, macosUpdatesIn: m.where || null,
      macosPending: arr(m.pending).map(function (p) { return p && p.title; }), appStoreApps: obj(c.appStore).apps || 0,
      programs: arr(c.programs).length, updatesHere: arr(c.programs).filter(function (r) { return r && r.canUpdate; }).length,
      newerElsewhere: arr(c.programs).filter(function (r) { return r && r.newer && !r.canUpdate; }).length
    },
    programs: progs
  }, 1) + '\n';
}

// ------------------------------------------------------------- the plan
// One line per task, in the order they run: installing Homebrew (when chosen and this Mac can
// have it), removals, Homebrew updates, Microsoft AutoUpdate updates, the App Store, then macOS
// updates. P = do it; X = refused, with the reason; S = a step (homebrew, app-store, macos-updates).
//   P|X US action US kind US name US id US path US version US available US title-or-reason US extra US waits
// action is update or remove and kind is formula, cask, msupdate, app, handover (an app
// Homebrew installs in place of the one there; id is its cask), maker (the maker's own download)
// or startup (only what starts it with the Mac) ('' on a refusal of an unknown
// kind); waits lists the apps to wait for while they are open, separated by character 30.
// extra is "MSau04" on the first Microsoft AutoUpdate task when AutoUpdate must update itself; for
// maker its url, sha256, app or pkg, and the file in it; for a removal the files that start it with the
// Mac (each list separated by character 30).
function tasks(argv) {
  var c = obj(parseJson(readText(opt(argv[0]), 67108864)));
  var plan = obj(parseJson(readText(opt(argv[1]), 8388608)));
  var rows = arr(c.programs).filter(isObj), user = String(c.user || '');
  var seen = {}, removes = [], brews = [], maus = [], ignores = [];
  // Installing Homebrew only where the check said this Mac can have it and it is not here.
  var installBrew = plan.installHomebrew === true && obj(c.brew).canInstall === true;
  // Each field is cleaned (control characters, the separators among them, become spaces) or is
  // one of a few fixed words, so nothing from the plan can start a line of its own.
  function line(type, action, kind, name, id, path, version, available, text, extra, waits) {
    return [oneOf(type, ['P', 'X'], 'X'), oneOf(action, ['update', 'remove'], ''), oneOf(kind, KINDS, ''), clean(name, 200), clean(id, 200),
      clean(path, 1000), clean(version, 60), clean(available, 60), clean(text, 300), isArr(extra) ? extra.map(function (x) { return clean(x, 1500); }).join(RS) : extra === 'MSau04' ? extra : '',
      arr(waits).filter(function (w) { return safePath(w, user); }).join(RS)].join(US);
  }
  function startsOk(r) { return arr(r.starts).filter(function (x) { return startOk(x, user); }); }
  arr(plan.programs).forEach(function (p) {
    if (!isObj(p)) return;
    var action = str(p.action), kind = oneOf(str(p.kind), KINDS, ''), id = str(p.id), path = str(p.path), name = clean(p.name, 200) || clean(id, 200) || clean(path.replace(/^.*\//, ''), 200);
    var row = null, why = '';
    if (action === 'update') {
      if (kind === 'msupdate') {
        if (!/^[A-Za-z0-9]{3,16}$/.test(id) || !MAU_APPS[id]) why = 'Not updated: Microsoft AutoUpdate does not know it by that name.';
        else {
          row = find(rows, function (r) { return r.canUpdate && r.updater === 'msupdate' && r.mauId === id; });
          if (!row) why = 'Not updated: Microsoft AutoUpdate does not list an update for it.';
        }
      } else if (kind === 'maker') {
        row = find(rows, function (r) { return r.canUpdate && r.path === path && safePath(path, user) && (r.updater === 'maker' || (r.needsBrew && !installBrew)) && makerOk(r.maker); });
        if (!row) why = 'Not updated: its maker\'s download is not known here. Open the app and choose Check for Updates.';
      } else if ((kind !== 'formula' && kind !== 'cask') || !safeToken(id)) why = 'Not updated: Homebrew does not know it by that name.';
      else {
        row = find(rows, function (r) { return r.canUpdate && r.updater === 'brew' && r.brewId === id && r.brewKind === kind; });
        if (!row) {
          why = find(rows, function (r) { return r.brewId === id && r.brewKind === kind && r.newer; }) ? 'Not updated: its app was not found, so it could not be checked that it is closed.'
            : 'Not updated: Homebrew does not list an update for it.';
        } else if (row.handover && row.needsBrew && !installBrew) {
          row = null;
          why = 'Not updated: Homebrew is not on this Mac, and installing it was not chosen.';
        }
      }
    } else if (action === 'remove') {
      if (kind === 'cask') {
        if (!safeToken(id)) why = 'Not removed: Homebrew does not know it by that name.';
        else {
          row = find(rows, function (r) { return r.canRemove && r.caskId === id && r.path === path; }) || find(rows, function (r) { return r.canRemove && r.caskId === id; });
          if (!row) {
            why = find(rows, function (r) { return r.caskId === id; }) ? 'Not removed: its app was not found, so it could not be checked that it is closed.'
              : 'Not removed: it is not one of the Homebrew apps on this Mac.';
          }
        }
      } else if (kind === 'app') {
        if (!safePath(path, user)) why = 'Not removed: only apps in the Applications folders can be removed here.';
        else {
          row = find(rows, function (r) { return r.canRemove && r.source === 'app' && r.path === path; });
          // An app's own uninstaller, listed with that app.
          if (!row) {
            rows.forEach(function (r) {
              if (row || !r.canRemove || r.source !== 'app') return;
              var x = find(arr(r.extras), function (e) { return isObj(e) && e.path === path && safePath(e.path, user); });
              if (x) row = { key: r.key + '|' + x.path, name: clean(x.name, 200), bundleId: clean(x.bundleId, 200) || null, path: x.path, version: '', waits: [x.path] };
            });
          }
          if (!row) why = 'Not removed: it is not one of the apps your last check found.';
        }
      } else if (kind === 'startup') {
        row = find(rows, function (r) { return r.canRemove && r.source === 'startup' && r.name === p.name && startsOk(r).length > 0; });
        if (!row) why = 'Not removed: it is not one of the programs your last check found.';
      } else why = 'Not removed: unknown kind of program.';
    } else if (action === 'ignore' || action === 'keep') {
      // Only a program that is in the list: recorded, nothing is done to it. (keep: one that was
      // ignored is suggested again)
      var known = find(rows, function (r) { return path ? r.path === path : r.name === p.name; });
      if (known && (action === 'ignore' || known.ignored) && !seen['i|' + known.key]) {
        seen['i|' + known.key] = true;
        ignores.push(['I', action, '', clean(known.name, 200), clean(known.bundleId || known.brewId || known.caskId || known.mauId || '', 200),
          clean(known.path || '', 1000), clean(known.version, 60), clean(known.available, 60)].join(US));
      }
      return;
    } else return;
    var key = (row ? row.key : kind + '|' + id + '|' + path);
    if (seen[key]) return;
    seen[key] = true;
    if (row && action === 'remove' && kind === 'cask') rows.forEach(function (r) { if (r.caskId === id) seen[r.key] = true; });
    var t;
    if (!row) t = line('X', action, kind, name, id, path, str(p.version), str(p.available), why);
    else if (action === 'remove') t = line('P', action, kind, row.name, kind === 'app' ? row.bundleId || '' : id, row.path || '', row.version, '', 'Remove ' + andList([row.name].concat(arr(row.also))), startsOk(row), row.waits);
    else if (kind === 'maker') t = line('P', action, kind, row.name, row.bundleId || '', row.path, row.version, row.available, 'Update ' + row.name, [row.maker.url, str(row.maker.sha), row.maker.kind, row.maker.file], row.waits);
    // (with its maker's download too, for when Homebrew could not be installed)
    else if (row.handover) t = line('P', action, 'handover', row.name, id, row.path || '', row.version, row.available, 'Update ' + row.name, row.needsBrew && makerOk(row.maker) ? [row.maker.url, str(row.maker.sha), row.maker.kind, row.maker.file] : '', row.waits);
    else t = line('P', action, kind, row.name, id, row.path || '', row.version, row.available, 'Update ' + row.name, kind === 'msupdate' && obj(c.mau).self && !maus.length ? 'MSau04' : '', row.waits);
    (action === 'remove' ? removes : kind === 'msupdate' ? maus : brews).push(t);
  });
  var out = (installBrew ? [['S', 'homebrew'].join(US)] : []).concat(removes, brews, maus);
  if (plan.appStore === true && obj(c.appStore).separate !== false) out.push(['S', 'app-store'].join(US));
  if (plan.macosUpdates === true) out.push(['S', 'macos-updates'].join(US));
  out = out.concat(ignores);
  return out.join('\n') + '\n';
}

function merge(argv) {
  var file = opt(argv[0]), text = file ? readText(file, 33554432) : null, doc = { version: 1, runs: [] };
  if (text !== null) {
    var old = parseJson(text);
    if (!isObj(old) || !isArr(old.runs)) throw new Error('update.json cannot be read');
    doc.runs = old.runs;
  } else if (file && exists(file)) throw new Error('update.json cannot be read');
  var run = parseJson(readText(opt(argv[1]), 8388608));
  if (!isObj(run)) throw new Error('the new run cannot be read');
  doc.runs.push(run);
  return safeJson(doc, 1) + '\n';
}

// update.json on one line, or null when it is not a readable log.
function updateLog(argv) {
  var d = parseJson(readText(opt(argv[0]), 33554432));
  return (isObj(d) && isArr(d.runs) ? safeJson(d) : 'null') + '\n';
}

function main(argv) {
  var a = [], out = '', i, mode;
  for (i = 0; i < argv.length; i++) a.push(String(argv[i]));
  if (a[0] === '-o') { out = a[1] || ''; a = a.slice(2); }
  mode = a.shift();
  var text;
  if (mode === 'choices') text = safeJson(choices(a)) + '\n';
  else if (mode === 'suggested') text = suggested(a);
  else if (mode === 'tasks') text = tasks(a);
  else if (mode === 'merge') text = merge(a);
  else if (mode === 'log') text = updateLog(a);
  else if (mode === 'appupdates') text = appUpdates(a);
  else throw new Error('unknown mode');
  if (!out) return text;
  writeText(out, text);
  return '';
}
// JXA calls run(argv) and prints what it returns.
function run(argv) { var t = main(argv); return t ? t.replace(/\n$/, '') : undefined; }
if (IS_NODE) {
  try { process.stdout.write(main(process.argv.slice(2))); } catch (e) { process.stderr.write(String(e && e.message || e) + '\n'); process.exit(1); }
}
