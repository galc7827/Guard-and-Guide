// Computer Check-Up Kit: the update step's helper on a Mac (no window, changes nothing).
// Runs under macOS JXA (osascript -l JavaScript helper.js [-o FILE] MODE ARGS) and under node
// (tests). With -o the result is written to FILE as UTF-8 instead of printed.
//
//   choices ROOT INPUTS BEFORE RULES OUTDATED CASKS SULIST MAULIST INDEX
//                         The choices for the update window, as JSON, from the BEFORE scan,
//                         rules.json and what Homebrew, Microsoft AutoUpdate, Apple's
//                         softwareupdate and Homebrew's public cask index said. Every app the BEFORE check-up found that is still there and
//                         is not Apple's own, flagged by the same rules as the report (rules.json
//                         comes from app/kb.js; the logic is app/engine.js appReview).
//   suggested CHOICES     {facts, programs} with only the suggested programs (--list-only)
//   tasks CHOICES PLAN    the plan, checked against the choices, one task per line
//   merge UPDATEJSON RUN  update.json with the run added (fails if UPDATEJSON is unreadable)
//   log UPDATEJSON        update.json on one line, safe inside a script, or null if unreadable
//   state UPDATEJSON      how its latest run went: {"state":"done|problems|stopped","bad":N,"at":...}
//   appupdates APPS INDEX OSVERSION [OUTDATED]
//                         the check-ups' program updates (Homebrew's, then newer versions of
//                         every other app from Homebrew's public cask index), one per line
//
// Ported from Mac Care (the author's earlier Mac tool, in Python), noted at each place: version checks
// (casks.py is_newer, apply.py pkg_action), the installed-version versus cask-index check that
// works without Homebrew (casks.py compare_installed), softwareupdate parsing and sorting
// (updates.py parse_softwareupdate, macos.py classify) and Microsoft AutoUpdate's list
// (apply.py office_updates).
//
// Everything read is untrusted: names are cleaned, app paths are only ever built inside the
// Applications folders and checked again by update-mac.sh before anything is removed, and
// nothing here runs a command.
var IS_NODE = (typeof process !== 'undefined') && !!process.versions && !!process.versions.node;
// The QAC Mac Guardian app's own JavaScriptCore (its --run-js mode, see apps/mac/src/QacJsHost.m), for
// Macs where JavaScript for Automation cannot start. It gives QacHost, the file functions below.
var IS_HOST = !IS_NODE && typeof QacHost === 'object' && QacHost !== null;
var readText, exists, plistVersion, writeText;
// The QAC Mac Guardian app sets CHECKUP_QAC: the same steps, in its own plain words.
function qacMode() {
  try {
    if (IS_NODE) return !!process.env.CHECKUP_QAC;
    if (IS_HOST) return !!QacHost.env('CHECKUP_QAC');
    ObjC.import('Foundation');
    return !!ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('CHECKUP_QAC'));
  } catch (e) { return false; }
}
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
  // An app's version from its Info.plist: a regular file of at most 4 MB, as Mac Care's
  // casks.py installed_version reads it (links are not followed).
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
var KINDS = ['formula', 'cask', 'msupdate', 'app'];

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
// Mac Care casks.py _numbers / is_newer and apply.py pkg_action: the numbers of a version (the
// part before a comma, as in Homebrew's "1.2,345"); a newer version is compared on only as many
// parts as the installed app reports, so 159.0 is not "newer" than an app that says 159.
function verNums(v) { return (String(v || '').split(',')[0].match(/\d+/g) || []).map(Number); }
function tupleCmp(a, b) {
  var n = Math.min(a.length, b.length), i;
  for (i = 0; i < n; i++) if (a[i] !== b[i]) return a[i] < b[i] ? -1 : 1;
  return a.length === b.length ? 0 : (a.length < b.length ? -1 : 1);
}
function newerThanInstalled(latest, installed) {
  var have = verNums(installed), want = verNums(latest).slice(0, have.length);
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
// Apple's own apps, and this kit's own QAC Mac Guardian (it is updated from the USB stick, and its
// signature is not a known developer's): never listed, flagged or removed.
function isSystemApp(a) { return /^com\.apple\./.test(a.bundleId || '') || a.signer === 'Apple' || isQacApp(a); }
// (QAC Mac Updater: its name before 2.0.0.)
function isQacApp(a) { return a.bundleId === 'com.qac.macupdater' && (a.name === 'QAC Mac Guardian' || a.name === 'QAC Mac Updater'); }
function sentence(t) {
  t = clean(t);
  if (!t) return '';
  t = t.charAt(0).toUpperCase() + t.slice(1);
  return /[.!?]$/.test(t) ? t : t + '.';
}

// ----------------------------------------------------------- the review
// app/engine.js appReview, item for item: { app, name, kind: pup|remote|old|flag|unknown,
// verdict: remove|ask|update, why }. app is the before.json entry, or null when the match
// came from a launch item or a browser plug-in.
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
  function push(a, name, kind, verdict, why) {
    var key = '$' + lc(a ? a.name : name);
    if (taken[key]) return;
    taken[key] = true;
    items.push({ app: a || null, name: a ? String(a.name) : String(name), kind: kind, verdict: verdict, why: why });
  }
  function appFor(re) { var rx = new RegExp(re, 'i'); return find(apps, function (a) { return rx.test(a.name); }); }
  arr(rules.pups).forEach(function (d) { if (anyMatch(names, d.re)) push(appFor(d.re), d.name, 'pup', 'remove', 'slows the computer down, shows ads or pushes paid upgrades'); });
  arr(rules.remoteTools).forEach(function (d) { if (anyMatch(names, d.re)) push(appFor(d.re), d.name, 'remote', 'ask', 'lets someone control the computer from far away. Scammers use these'); });
  // engine oldSoftware()
  var old = [];
  arr(rules.oldSoftware).forEach(function (def) {
    if (def.platform && def.platform !== platform) return;
    var rx = new RegExp(def.re, 'i');
    var app = find(apps, function (a) { return rx.test(a.name) && (!def.minVersion || (a.version && cmpVer(a.version, def.minVersion) < 0)); });
    if (app) old.push({ name: def.name, app: app.name, why: def.why });
  });
  var plug = arr(sw.plugins).map(String);
  if (anyMatch(plug, /flash player/i) && !find(old, function (f) { return /flash/i.test(f.name); })) old.push({ name: 'Adobe Flash Player', app: 'Flash Player browser plug-in', why: 'discontinued in 2020 and no longer safe' });
  if (anyMatch(plug, /silverlight/i) && !find(old, function (f) { return /silverlight/i.test(f.name); })) old.push({ name: 'Microsoft Silverlight', app: 'Silverlight browser plug-in', why: 'support ended in October 2021' });
  if (anyMatch(plug, /javaappletplugin/i)) old.push({ name: 'Java browser plug-in', app: 'JavaAppletPlugin', why: 'browser Java plug-ins are a common attack route and no browser supports them' });
  old.forEach(function (o) {
    var def = find(arr(rules.oldSoftware), function (d) { return d.name === o.name; });
    push(find(apps, function (a) { return a.name === o.app; }) || null, o.name, 'old', def && def.update ? 'update' : 'remove', o.why);
  });
  var flags = arr(rules.appFlags).map(function (d) { return { rx: new RegExp(d.re, 'i'), verdict: d.verdict, why: d.why }; });
  apps.forEach(function (a) {
    if (isSystemApp(a)) return;
    var f = find(flags, function (x) { return x.rx.test(a.name); });
    if (f) push(a, a.name, 'flag', f.verdict, f.why);
    else if (isMac && a.signer === 'unsigned') push(a, a.name, 'unknown', 'ask', 'not signed by a known developer, so the Mac cannot check who made it');
    else if (isMac && a.signer === 'Developer build') push(a, a.name, 'unknown', 'ask', 'a test version, not a normal release');
    else if (!isMac && !String(a.publisher || '').trim() && !/^microsoft\b/i.test(a.name)) push(a, a.name, 'unknown', 'ask', 'no maker is listed, so it is not clear where it came from');
  });
  return items;
}

// ------------------------------------------------------------- app paths
// Where an app from before.json lives, as the BEFORE check-up found it: /Applications/X.app,
// /Applications/Folder/X.app or /Users/<user>/Applications/X.app. null for anything else.
function validName(n) { return typeof n === 'string' && n.length > 0 && n.length <= 255 && n !== '.' && n !== '..' && !/[\/\u0000-\u001f\u007f\u2028\u2029]/.test(n); }
function appPath(a, user) {
  var name = String(a.name || ''), loc = a.location === null || a.location === undefined ? '' : String(a.location), m;
  if (!validName(name)) return null;
  if (loc === '') return '/Applications/' + name + '.app';
  if (loc === 'user') return validName(user) ? '/Users/' + user + '/Applications/' + name + '.app' : null;
  // A folder inside Applications (the check-up looks one folder deep). In tests the folder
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
      if (/\.app$/i.test(n)) out.push(n);
    }
    arr(art.uninstall).forEach(function (u) {
      arr(isObj(u) ? u['delete'] : null).forEach(function (d) {
        if (typeof d === 'string' && /^\/Applications\/[^\/*]+\.app$/.test(d)) out.push(d.slice(14));
      });
    });
  });
  return out;
}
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
// Homebrew names older macOS versions in a cask's "variations" (big_sur, arm64_monterey, ...) when
// they need an older version of the app. The version for this Mac: { version, held }, or null
// when there are none. A Mac older than every macOS named there gets none of them, and the newest
// version is held back: it needs a newer macOS (calibre 9 offers nothing for macOS 10.12).
var MACOS_NAMES = { el_capitan: '10.11', sierra: '10.12', high_sierra: '10.13', mojave: '10.14', catalina: '10.15',
  big_sur: '11', monterey: '12', ventura: '13', sonoma: '14', sequoia: '15', tahoe: '26' };
function macosName(v) {
  var n = verNums(v), k;
  if (!n.length) return '';
  for (k in MACOS_NAMES) {
    if (!Object.prototype.hasOwnProperty.call(MACOS_NAMES, k)) continue;
    var m = verNums(MACOS_NAMES[k]);
    if (m[0] === n[0] && (m.length < 2 || m[1] === n[1])) return k;
  }
  return '';
}
function caskForMac(c, osVersion) {
  var vars = obj(c.variations), named = {}, oldest = '', k, here;
  for (k in vars) {
    if (!Object.prototype.hasOwnProperty.call(vars, k)) continue;
    var name = k.replace(/^(arm64|x86_64)_/, '');
    if (!Object.prototype.hasOwnProperty.call(MACOS_NAMES, name)) continue;
    if (!named[name] || k === name) named[name] = obj(vars[k]);
    if (!oldest || cmpVer(MACOS_NAMES[name], MACOS_NAMES[oldest]) < 0) oldest = name;
  }
  if (!oldest || !verNums(osVersion).length) return null;
  here = macosName(osVersion);
  if (here && named[here]) return { version: str(named[here].version).split(',')[0], held: false };
  if (cmpVer(osVersion, MACOS_NAMES[oldest]) < 0) return { version: str(c.version).split(',')[0], held: true };
  return null;
}

// Mac Care casks.py compare_installed, for every app instead of a fixed list: which apps
// Homebrew's public cask index (formulae.brew.sh/api/cask.json) has a newer version of. Used by
// the update step (choices) and the BEFORE and AFTER check-ups (appupdates), so both say the
// same. apps: [{ file: 'Firefox.app', version, bundleId, ... }]. Returns one entry per app with
// exactly one matching cask that is newer: { app, token, version, floor, blocked }, where blocked
// means the newest version needs a newer macOS than osVersion. When several casks put an app of
// that name in /Applications, ones without "@" (not a beta or old line) are preferred, then the
// one that quits the app's bundle id when uninstalled; still more than one means no answer.
function indexMatches(apps, index, osVersion) {
  var want = {}, cand = {}, out = [];
  arr(apps).forEach(function (a) { if (isObj(a) && a.file && a.version) want['$' + lc(a.file)] = a; });
  arr(index).forEach(function (c) {
    if (!isObj(c) || !safeToken(c.token) || c.deprecated === true || c.disabled === true) return;
    var v = str(c.version).split(',')[0], forMac = caskForMac(c, osVersion), floor = caskFloor(c), held = false;
    if (forMac) {
      held = forMac.held;
      if (/^\d/.test(forMac.version)) v = forMac.version;
    }
    if (!/^\d/.test(v)) return;
    caskAppFiles(c).forEach(function (f) {
      var k = '$' + lc(f);
      if (!want[k]) return;
      (cand[k] = cand[k] || []).push({ token: c.token, version: v, floor: floor, held: held, quits: caskQuits(c) });
    });
  });
  Object.keys(cand).forEach(function (k) {
    var a = want[k], list = cand[k], plain = list.filter(function (x) { return x.token.indexOf('@') < 0; });
    if (plain.length) list = plain;
    if (list.length > 1 && a.bundleId) {
      var same = list.filter(function (x) { return x.quits.indexOf(lc(a.bundleId)) >= 0; });
      if (same.length) list = same;
    }
    if (list.length !== 1) return;
    var x = list[0];
    // A build number (5071136) is not comparable with a version (1.0.12): no answer.
    if ((str(x.version).indexOf('.') < 0) !== (str(a.version).indexOf('.') < 0)) return;
    if (!newerThanInstalled(x.version, a.version)) return;
    out.push({ app: a, token: x.token, version: clean(x.version, 60), floor: x.held ? '' : x.floor, blocked: x.held || !!(x.floor && cmpVer(osVersion, x.floor) < 0) });
  });
  return out;
}

// appupdates APPS INDEX OSVERSION [OUTDATED]: the BEFORE and AFTER check-ups' program updates.
// APPS is the app scan ([{name, file, version, bundleId, signer}]), INDEX Homebrew's public cask
// index, OUTDATED what `brew outdated --json=v2` said ("-" when missing). Prints "OK", whether
// Homebrew's answer and the index could be read (1 or 0), then one line per program:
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
  var brewOk = isObj(outdated) && (isArr(outdated.formulae) || isArr(outdated.casks));
  var indexOk = isArr(index) && index.length > 0;
  var lines = [], brewCasks = {}, brewFiles = {}, n = 0, byToken = {};
  if (indexOk) index.forEach(function (c) { if (isObj(c) && typeof c.token === 'string') byToken['$' + c.token] = c; });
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
    var mine = apps.filter(function (a) {
      return isObj(a) && a.name && a.version && !/^com\.apple\./.test(str(a.bundleId)) && a.signer !== 'Apple' && a.signer !== 'App Store' && validName(str(a.file).replace(/\.app$/i, '')) &&
        /\.app$/i.test(str(a.file)) && !brewFiles['$' + lc(a.file)];
    });
    var found = indexMatches(mine, index, osVersion).filter(function (m) { return !m.blocked && !brewCasks[m.token]; });
    found.sort(function (a, b) { return lc(a.app.name) < lc(b.app.name) ? -1 : lc(a.app.name) > lc(b.app.name) ? 1 : 0; });
    found.slice(0, 300 - n).forEach(function (m) { line('app', m.app.name, m.token, m.app.version, m.version); });
  }
  return ['OK', brewOk ? '1' : '0', indexOk ? '1' : '0'].join(US) + '\n' + (lines.length ? lines.join('\n') + '\n' : '');
}

// ------------------------------------------------------- Microsoft AutoUpdate
// Microsoft AutoUpdate's ids for the apps it updates, and the app names they belong to. The
// Office ids are Mac Care's (apply.py OFFICE_IDS); the others come from Microsoft's msupdate
// documentation. MSau04 is AutoUpdate itself, which updates first when it is listed.
var MAU_APPS = {
  MSWD2019: ['Microsoft Word'], MSWD15: ['Microsoft Word'],
  XCEL2019: ['Microsoft Excel'], XCEL15: ['Microsoft Excel'],
  PPT32019: ['Microsoft PowerPoint'], PPT315: ['Microsoft PowerPoint'],
  OPIM2019: ['Microsoft Outlook'], OPIM15: ['Microsoft Outlook'],
  ONMC2019: ['Microsoft OneNote'], ONMC15: ['Microsoft OneNote'],
  TEAMS21: ['Microsoft Teams', 'Microsoft Teams (work or school)'], TEAMS10: ['Microsoft Teams classic', 'Microsoft Teams'],
  EDGE01: ['Microsoft Edge'], ONDR18: ['OneDrive'], WDAV00: ['Microsoft Defender', 'Microsoft Defender ATP'],
  MSRD10: ['Windows App', 'Microsoft Remote Desktop'], IMCP01: ['Company Portal']
};
// Mac Care apply.py office_updates: what `msupdate --list` offers. { ids: [{id, version}], self }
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
// ..., Action: restart" (Mac Care updates.py parse_softwareupdate) or "   * X" then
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
// Mac Care macos.py classify: a new major version of macOS is optional and never part of the
// visit (an unreadable version on a macOS update counts as major, never a guess); otherwise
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

// How an app that this window cannot update gets its updates.
function selfHow(row) {
  if (row.store) return 'Updates from the App Store.';
  if (/^com\.adobe\./i.test(row.bundleId || '') || /^Adobe /i.test(row.name)) return "Adobe's own updater keeps it current: open it, or use Creative Cloud.";
  if (/^com\.microsoft\./i.test(row.bundleId || '')) return 'Microsoft AutoUpdate keeps it current: open it and choose Help > Check for Updates.';
  return 'It updates itself: open it and choose Check for Updates.';
}

// ------------------------------------------------------------- ignored
// FILES: the update.json files of this computer's visits, oldest first (the arguments after
// INDEX). A program is ignored when the latest thing done about it was "ignore".
function ignoredPrograms(files) {
  var out = {};
  files.forEach(function (file) {
    if (!file) return;
    var d = parseJson(readText(file, 33554432));
    arr(obj(d).runs).forEach(function (run) {
      arr(obj(run).programs).forEach(function (p) {
        if (!isObj(p)) return;
        var on = p.action === 'ignore';
        if (!on && p.result !== 'done') return;
        if (p.name) out['n:' + lc(p.name)] = on;
        if (p.id) out['i:' + lc(p.id)] = on;
      });
    });
  });
  return out;
}

// How the latest run in update.json went, for the start window.
function runState(argv) {
  var d = parseJson(readText(opt(argv[0]), 33554432));
  var runs = arr(obj(d).runs).filter(function (r) { return isObj(r) && r.dryRun !== true; });
  if (!runs.length) return 'null\n';
  var run = runs[runs.length - 1], ok = 0, bad = 0, skipped = 0, ignored = 0;
  arr(run.programs).forEach(function (p) {
    if (!isObj(p)) return;
    if (p.action === 'ignore') ignored++;
    else if (p.result === 'failed') bad++;
    else if (p.result === 'done' || p.result === 'not-needed') ok++;
    else if (p.result === 'skipped') skipped++;
  });
  arr(run.steps).forEach(function (s) {
    if (!isObj(s)) return;
    if (s.state === 'failed' || s.state === 'attention') bad++;
    else if (s.state === 'done' || s.state === 'started') ok++;
  });
  var state = bad ? 'problems' : ok ? 'done' : skipped ? 'stopped' : ignored ? 'done' : 'stopped';
  return safeJson({ state: state, bad: bad, at: clean(run.finishedAt || run.startedAt, 40) }) + '\n';
}

// ------------------------------------------------------------- the choices
// choices ROOT INPUTS BEFORE RULES OUTDATED CASKS SULIST MAULIST INDEX [UPDATEJSON...]: files are given as
// arguments ("-" when missing); INPUTS holds the rest (user, os, nickname, dryRun and what each
// check answered).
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
  var nickname = clean(inp.nickname, 120);
  var dryRun = inp.dryRun === true;
  // none (not on this Mac), ok, timeout, failed, or root (no one signed in to run it as).
  var brewState = oneOf(inp.brew, ['none', 'ok', 'timeout', 'failed', 'root'], 'none');
  var mauState = oneOf(inp.mau_state, ['none', 'ok', 'timeout', 'failed', 'root'], 'none');
  // ok, offline (no connection), failed, or skipped (not asked).
  var indexState = oneOf(inp.index_state, ['ok', 'offline', 'failed', 'skipped'], 'skipped');
  if (before.platform !== 'macos' || !isObj(before.software)) throw new Error('before.json is not a Mac check-up');
  var sw = obj(before.software), dev = obj(before.device);
  var apps = arr(sw.apps).filter(function (a) { return isObj(a) && a.name; });
  var rows = [], byName = {}, i;

  var rv = review(before, rules), rvBy = {};
  rv.forEach(function (x) { rvBy['$' + lc(x.name)] = x; });

  function newRow(o) {
    var row = {
      name: '', version: '', available: '', icon: null, kind: null, verdict: null, why: '', how: '',
      source: 'app', id: null, bundleId: null, path: null, store: false,
      updater: null, brewId: null, brewKind: null, caskId: null, mauId: null, waits: [],
      newer: false, canUpdate: false, canRemove: false, action: 'keep', suggested: false
    }, k;
    for (k in o) if (Object.prototype.hasOwnProperty.call(o, k)) row[k] = o[k];
    rows.push(row);
    return row;
  }
  function offerUpdate(row, updater, available) {
    row.updater = updater;
    row.available = available;
    row.newer = true;
    row.canUpdate = true;
    row.suggested = true;
    if (row.verdict !== 'remove') row.action = 'update';
  }

  // Every app from BEFORE that is not Apple's own and is still there, with the version it has
  // now (it may have changed since the BEFORE check-up).
  apps.forEach(function (a) {
    if (isSystemApp(a)) return;
    var p = appPath(a, user);
    if (!p || !safePath(p, user) || !exists(root + p)) return;
    var k = '$' + lc(a.name);
    if (byName[k]) return;
    var r = rvBy[k] && rvBy[k].app ? rvBy[k] : null;
    byName[k] = newRow({
      name: clean(a.name, 200), version: clean(plistVersion(root + p + '/Contents/Info.plist') || a.version, 60), icon: safeIcon(a.icon),
      kind: r ? r.kind : null, verdict: r ? r.verdict : null, why: r ? sentence(r.why) : '',
      id: clean(a.bundleId, 200) || null, bundleId: clean(a.bundleId, 200) || null, path: p, store: a.signer === 'App Store',
      canRemove: true, action: r && r.verdict === 'remove' ? 'remove' : 'keep', suggested: !!r
    });
  });
  // Flagged programs with no app to remove (found as a launch item or a browser plug-in).
  rv.forEach(function (x) {
    if (x.app) return;
    var k = '$' + lc(x.name);
    if (byName[k]) return;
    byName[k] = newRow({
      name: clean(x.name, 200), kind: x.kind, verdict: x.verdict, source: 'none', suggested: true,
      why: sentence(x.why) + ' It is not in the Applications folder, so remove it by hand.'
    });
  });

  // Homebrew: which installed casks are which apps, then what is out of date.
  var casks = {};
  if (isObj(caskInfo)) {
    arr(caskInfo.casks).forEach(function (c) {
      if (!isObj(c) || !safeToken(c.token)) return;
      casks[c.token] = { title: clean(arr(c.name)[0], 200), files: caskAppFiles(c), apps: caskAppFiles(c).map(function (f) { return lc(f.replace(/\.app$/i, '')); }) };
    });
  }
  function rowForCask(token) {
    var c = casks[token];
    return find(rows, function (r) { return r.source === 'app' && ((c && c.apps.indexOf(lc(r.name)) >= 0) || slug(r.name) === token); });
  }
  Object.keys(casks).forEach(function (t) { var r = rowForCask(t); if (r && !r.caskId) r.caskId = t; });

  var brewChecked = brewState === 'ok' && isObj(outdated) && (isArr(outdated.formulae) || isArr(outdated.casks));
  if (brewChecked) {
    [['formula', outdated.formulae], ['cask', outdated.casks]].forEach(function (pair) {
      arr(pair[1]).slice(0, 300).forEach(function (x) {
        if (!isObj(x) || !safeToken(x.name) || x.pinned === true) return;
        var token = x.name, avail = clean(String(x.current_version || '').split(',')[0], 60), inst = clean(arr(x.installed_versions).join(', '), 60);
        var row = pair[0] === 'cask' ? rowForCask(token) : null;
        // `brew outdated --greedy` also lists apps that update themselves, from the version
        // Homebrew installed; the app may already be newer (Mac Care apply.py pkg_action).
        if (row && row.version && !newerThanInstalled(avail, row.version)) return;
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
  // the App Store instead (Mac Care office.py).
  var mau = mauState === 'ok' ? parseMau(mauText) : null;
  if (mau) {
    mau.ids.forEach(function (u) {
      var row = find(rows, function (r) { return r.source === 'app' && !r.store && !r.updater && MAU_APPS[u.id].indexOf(r.name) >= 0; });
      if (row) { row.mauId = u.id; offerUpdate(row, 'msupdate', clean(u.version, 60)); }
    });
  }

  // Without Homebrew: the version each app has against Homebrew's public cask index (Mac Care
  // casks.py compare_installed, for every app instead of a fixed list). Only says that a newer
  // version exists; such apps update themselves or from their maker.
  var indexChecked = indexState === 'ok' && isArr(index);
  if (indexChecked) {
    var mine = [];
    rows.forEach(function (r) {
      if (r.source === 'app' && r.path && r.version && !r.updater && !r.caskId && !r.store) mine.push({ row: r, file: r.path.replace(/^.*\//, ''), version: r.version, bundleId: r.bundleId });
    });
    indexMatches(mine, index, os.version).forEach(function (m) {
      if (m.blocked) { m.app.row.how = 'The newest version (' + m.version + ') needs ' + (m.floor ? 'macOS ' + m.floor + ' or later.' : 'a newer macOS than this Mac has.'); return; }
      m.app.row.available = m.version;
      m.app.row.newer = true;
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
    if (r.source !== 'cask' || w.length) return;
    r.canRemove = false;
    if (r.canUpdate) {
      r.canUpdate = false;
      r.updater = null;
      r.suggested = false;
      r.action = 'keep';
      r.how = qacMode() ? 'Homebrew has a newer version, but its app was not found, so it cannot be checked that it is closed. Update it from the program itself.' : 'Homebrew has a newer version, but its app was not found, so this step cannot check that it is closed. Quit it, then run brew upgrade --cask ' + token + ' in Terminal.';
    }
  });
  rows.forEach(function (r) {
    if (r.source === 'app' && !r.canUpdate && !r.how && (r.newer || r.store)) r.how = selfHow(r);
    if (r.verdict === 'update' && !r.canUpdate) r.why = r.why + ' Update it from the maker\'s website.';
  });
  // Programs an earlier UPDATE of this computer was told to ignore: not suggested again.
  rows.forEach(function (r) {
    var ids = [r.bundleId, r.brewId, r.caskId, r.mauId].filter(Boolean);
    if (!ignored['n:' + lc(r.name)] && !ids.some(function (id) { return ignored['i:' + lc(id)]; })) return;
    r.action = 'ignore';
    r.ignored = true;
    r.suggested = false;
  });
  function rank(r) { return r.ignored ? 5 : r.action === 'remove' ? 0 : (r.verdict === 'ask' || r.verdict === 'update') ? 1 : r.canUpdate ? 2 : r.newer ? 3 : 4; }
  rows.sort(function (a, b) { return rank(a) - rank(b) || (lc(a.name) < lc(b.name) ? -1 : lc(a.name) > lc(b.name) ? 1 : 0); });
  for (i = 0; i < rows.length; i++) rows[i].key = 'p' + i;

  // macOS updates: asked now, or else what the BEFORE check-up found.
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
  var storeApps = apps.filter(function (a) { return a.signer === 'App Store' && !isSystemApp(a); }).length;
  var label = nickname || clean(obj(before.visit).nickname, 120) || clean(dev.computerName, 120) || 'this Mac';

  return {
    version: 1,
    label: label,
    os: os.version ? 'macOS ' + os.version : '',
    model: clean(dev.marketingName || dev.model || dev.modelId, 120),
    dryRun: dryRun,
    user: user,
    brew: { found: brewState !== 'none', checked: brewChecked, why: brewChecked ? null : (brewState === 'ok' ? 'failed' : brewState === 'none' ? null : brewState) },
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
    for (k in r) if (Object.prototype.hasOwnProperty.call(r, k) && k !== 'icon' && k !== 'key' && k !== 'waits') o[k] = r[k];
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
// One line per task, in the order they run: removals, Homebrew updates, Microsoft AutoUpdate
// updates, the App Store, then macOS updates. P = do it; X = refused, with the reason; S = a step.
//   P|X US action US kind US name US id US path US version US available US title-or-reason US extra US waits
// action is update or remove and kind is formula, cask, msupdate or app ('' on a refusal of an
// unknown kind); waits lists the apps to wait for while they are open, separated by character 30.
// extra is "MSau04" on the first Microsoft AutoUpdate task when AutoUpdate must update itself.
function tasks(argv) {
  var c = obj(parseJson(readText(opt(argv[0]), 67108864)));
  var plan = obj(parseJson(readText(opt(argv[1]), 8388608)));
  var rows = arr(c.programs).filter(isObj), user = String(c.user || '');
  var seen = {}, removes = [], brews = [], maus = [], ignores = [];
  // Each field is cleaned (control characters, the separators among them, become spaces) or is
  // one of a few fixed words, so nothing from the plan can start a line of its own.
  function line(type, action, kind, name, id, path, version, available, text, extra, waits) {
    return [oneOf(type, ['P', 'X'], 'X'), oneOf(action, ['update', 'remove'], ''), oneOf(kind, KINDS, ''), clean(name, 200), clean(id, 200),
      clean(path, 1000), clean(version, 60), clean(available, 60), clean(text, 300), extra === 'MSau04' ? extra : '',
      arr(waits).filter(function (w) { return safePath(w, user); }).join(RS)].join(US);
  }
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
      } else if ((kind !== 'formula' && kind !== 'cask') || !safeToken(id)) why = 'Not updated: Homebrew does not know it by that name.';
      else {
        row = find(rows, function (r) { return r.canUpdate && r.updater === 'brew' && r.brewId === id && r.brewKind === kind; });
        if (!row) {
          why = find(rows, function (r) { return r.brewId === id && r.brewKind === kind && r.newer; }) ? 'Not updated: its app was not found, so it could not be checked that it is closed.'
            : 'Not updated: Homebrew does not list an update for it.';
        }
      }
    } else if (action === 'remove') {
      if (kind === 'cask') {
        if (!safeToken(id)) why = 'Not removed: Homebrew does not know it by that name.';
        else {
          row = find(rows, function (r) { return r.canRemove && r.caskId === id; });
          if (!row) {
            why = find(rows, function (r) { return r.caskId === id; }) ? 'Not removed: its app was not found, so it could not be checked that it is closed.'
              : 'Not removed: it is not one of the Homebrew apps on this Mac.';
          }
        }
      } else if (kind === 'app') {
        if (!safePath(path, user)) why = 'Not removed: only apps in the Applications folders can be removed here.';
        else {
          row = find(rows, function (r) { return r.canRemove && r.source === 'app' && r.path === path; });
          if (!row) why = qacMode() ? 'Not removed: it is not one of the apps your last check found.' : 'Not removed: it is not one of the apps the BEFORE check-up found.';
        }
      } else why = 'Not removed: unknown kind of program.';
    } else if (action === 'ignore') {
      // Only a program that is in the list: recorded, nothing is done to it.
      var known = find(rows, function (r) { return path ? r.path === path : r.name === p.name; });
      if (known && !seen['i|' + known.key]) {
        seen['i|' + known.key] = true;
        ignores.push(['I', 'ignore', '', clean(known.name, 200), clean(known.bundleId || known.brewId || known.caskId || known.mauId || '', 200),
          clean(known.path || '', 1000), clean(known.version, 60), clean(known.available, 60)].join(US));
      }
      return;
    } else return;
    var key = (row ? row.key : kind + '|' + id + '|' + path);
    if (seen[key]) return;
    seen[key] = true;
    var t;
    if (!row) t = line('X', action, kind, name, id, path, str(p.version), str(p.available), why);
    else if (action === 'remove') t = line('P', action, kind, row.name, kind === 'app' ? row.bundleId || '' : id, row.path || '', row.version, '', 'Remove ' + row.name, '', row.waits);
    else t = line('P', action, kind, row.name, id, row.path || '', row.version, row.available, 'Update ' + row.name, kind === 'msupdate' && obj(c.mau).self && !maus.length ? 'MSau04' : '', row.waits);
    (action === 'remove' ? removes : kind === 'msupdate' ? maus : brews).push(t);
  });
  var out = removes.concat(brews, maus);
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

// update.json for the report page's script: one line, or null when it is not a readable log.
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
  else if (mode === 'state') text = runState(a);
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
