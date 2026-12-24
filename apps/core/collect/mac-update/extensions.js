// Guard & Guide for Mac: reads browser extension details (read-only).
// Runs under macOS JXA (osascript -l JavaScript FILE ARGS), in the app's own
// JavaScriptCore (its --run-js mode, for Macs where JXA cannot start) and under node (tests).
// collect/assess-mac.sh runs it.
// Args come in threes: kind (chromium|firefox), browser name, folder. Prints one record per line,
// fields separated by character 31, values cleaned of tabs, newlines and control characters.
var IS_NODE = (typeof process !== 'undefined') && !!process.versions && !!process.versions.node;
var IS_HOST = !IS_NODE && typeof QacHost === 'object' && QacHost !== null;
var readText, listDir, exists;
if (IS_NODE) {
  var fs = require('fs');
  readText = function (p, max) { try { if (fs.statSync(p).size > (max || 1048576)) return null; return fs.readFileSync(p, 'utf8'); } catch (e) { return null; } };
  listDir = function (p) { try { return fs.readdirSync(p); } catch (e) { return []; } };
  exists = function (p) { try { fs.statSync(p); return true; } catch (e) { return false; } };
} else if (IS_HOST) {
  readText = function (p, max) {
    var s = p ? QacHost.readText(String(p), max || 1048576) : null;
    return typeof s === 'string' ? s : null;
  };
  listDir = function (p) {
    var a = p ? QacHost.listDir(String(p)) : [];
    return Object.prototype.toString.call(a) === '[object Array]' ? a : [];
  };
  exists = function (p) { return !!p && QacHost.exists(String(p)) === true; };
} else {
  ObjC.import('Foundation');
  readText = function (p, max) {
    try {
      var at = ObjC.deepUnwrap($.NSFileManager.defaultManager.attributesOfItemAtPathError($(p), $()));
      if (!at || typeof at.NSFileSize !== 'number' || at.NSFileSize > (max || 1048576)) return null;
      var s = ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError($(p), $.NSUTF8StringEncoding, $()));
      return typeof s === 'string' ? s : null;
    } catch (e) { return null; }
  };
  listDir = function (p) {
    try {
      var a = ObjC.deepUnwrap($.NSFileManager.defaultManager.contentsOfDirectoryAtPathError($(p), $()));
      return Object.prototype.toString.call(a) === '[object Array]' ? a : [];
    } catch (e) { return []; }
  };
  exists = function (p) { try { return !!$.NSFileManager.defaultManager.fileExistsAtPath($(p)); } catch (e) { return false; } };
}

var US = String.fromCharCode(31);
var MAX_TOTAL = 200, MAX_PER_PROFILE = 60, MAX_HOSTS = 50;

function clean(v) {
  if (v === null || v === undefined) return '';
  return String(v).replace(/[\u0000-\u001f\u007f\u2028\u2029]/g, ' ').replace(/^\s+|\s+$/g, '').slice(0, 300);
}
function parseJson(t) {
  if (typeof t !== 'string') return null;
  if (t.charCodeAt(0) === 0xFEFF) t = t.slice(1);
  try { return JSON.parse(t); } catch (e) { return null; }
}
function isObj(v) { return v !== null && typeof v === 'object' && Object.prototype.toString.call(v) === '[object Object]'; }
function isArr(v) { return Object.prototype.toString.call(v) === '[object Array]'; }
function get(o, k) { return isObj(o) && Object.prototype.hasOwnProperty.call(o, k) ? o[k] : undefined; }
function getPath(o, keys) {
  for (var i = 0; i < keys.length; i++) { o = get(o, keys[i]); if (o === undefined) return undefined; }
  return o;
}
function join(a, b) { return a.replace(/\/+$/, '') + '/' + b; }
function lastPart(p) { var n = p.replace(/\/+$/, ''); return n.slice(n.lastIndexOf('/') + 1); }
function outPath(p) { return (IS_NODE && process.platform === 'win32') ? p.replace(/\\/g, '/') : p; }

function verCmp(a, b) {
  var pa = a.split(/[._\-]/), pb = b.split(/[._\-]/), n = Math.max(pa.length, pb.length), i, x, y;
  for (i = 0; i < n; i++) {
    x = parseInt(pa[i], 10); y = parseInt(pb[i], 10);
    if (isNaN(x)) x = 0;
    if (isNaN(y)) y = 0;
    if (x > y) return 1;
    if (x < y) return -1;
  }
  return 0;
}

function resolveName(manifest, verDir) {
  var name = get(manifest, 'name');
  if (typeof name !== 'string') return '';
  var m = /^__MSG_(.+)__$/.exec(name);
  if (!m) return name;
  var key = m[1].toLowerCase(), locs = [], dl = get(manifest, 'default_locale'), i, k, msgs, msg;
  if (typeof dl === 'string' && dl) locs.push(dl);
  locs.push('en');
  locs.push('en_US');
  for (i = 0; i < locs.length; i++) {
    if (/[\/\\:]|\.\./.test(locs[i])) continue;
    msgs = parseJson(readText(join(verDir, '_locales/' + locs[i] + '/messages.json')));
    if (!isObj(msgs)) continue;
    for (k in msgs) {
      if (Object.prototype.hasOwnProperty.call(msgs, k) && k.toLowerCase() === key) {
        msg = get(msgs[k], 'message');
        if (typeof msg === 'string' && clean(msg)) return msg;
      }
    }
  }
  return name;
}

function pickIcon(manifest, verDir) {
  var icons = get(manifest, 'icons');
  if (!isObj(icons)) return '';
  var pairs = [], order = [], k, i, j, rel, full;
  for (k in icons) {
    if (Object.prototype.hasOwnProperty.call(icons, k) && /^\d{1,5}$/.test(k) && typeof icons[k] === 'string') pairs.push({ size: parseInt(k, 10), rel: icons[k] });
  }
  var wants = [32, 48];
  for (i = 0; i < wants.length; i++) for (j = 0; j < pairs.length; j++) if (pairs[j].size === wants[i]) order.push(pairs[j]);
  var big = pairs.filter(function (p) { return p.size >= 16 && p.size !== 32 && p.size !== 48; }).sort(function (a, b) { return a.size - b.size; });
  var small = pairs.filter(function (p) { return p.size < 16; }).sort(function (a, b) { return b.size - a.size; });
  order = order.concat(big, small);
  for (i = 0; i < order.length; i++) {
    rel = order[i].rel;
    if (/(^|[\/\\])\.\.([\/\\]|$)/.test(rel) || rel.indexOf(':') >= 0) continue;
    full = join(verDir, rel.replace(/\\/g, '/').replace(/^\/+/, ''));
    if (exists(full)) return full;
  }
  return '';
}

function enabledOf(settingsList, id) {
  var found = false, off = false, i, e, st, dr;
  for (i = 0; i < settingsList.length; i++) {
    e = get(settingsList[i], id);
    if (!isObj(e)) continue;
    found = true;
    st = get(e, 'state');
    if (st !== undefined && st !== null && String(st) === '0') off = true;
    dr = get(e, 'disable_reasons');
    if (isArr(dr)) { if (dr.length > 0) off = true; }
    else if (typeof dr === 'number') { if (dr !== 0) off = true; }
  }
  if (!found) return '';
  return off ? '0' : '1';
}

function overridesOf(manifest) {
  var o = [], cso = get(manifest, 'chrome_settings_overrides'), hp, sp, nt;
  if (isObj(cso)) {
    if (isObj(get(cso, 'search_provider'))) o.push('search');
    hp = get(cso, 'homepage');
    if (typeof hp === 'string' && clean(hp)) o.push('homepage');
    sp = get(cso, 'startup_pages');
    if (isArr(sp) && sp.length > 0) o.push('startup');
  }
  nt = getPath(manifest, ['chrome_url_overrides', 'newtab']);
  if (nt !== undefined && nt !== null && nt !== '') o.push('newtab');
  return o.join(',');
}

function notifHost(key) {
  var k = String(key).split(',')[0];
  k = k.replace(/^[A-Za-z][A-Za-z0-9+.\-]*:\/\//, '').replace(/^\[\*\.\]/, '').replace(/^\*\./, '').replace(/[\/?#].*$/, '').replace(/:\d+$/, '');
  k = k.replace(/^\s+|\s+$/g, '').toLowerCase();
  if (k === '' || k.length > 253 || !/^[^\s:\/\\*,\[\]@]+$/.test(k)) return '';
  return k;
}
function urlHost(u) {
  var m = /^[A-Za-z][A-Za-z0-9+.\-]*:\/\/(?:[^\/@?#\\\s]*@)?([^\/:?#\[\]{}\\@\s]{1,253})(?:[\/:?#\\]|$)/.exec(String(u));
  return m ? m[1].toLowerCase() : '';
}

function profileOrder(a, b) {
  if (a === 'Default') return b === 'Default' ? 0 : -1;
  if (b === 'Default') return 1;
  return parseInt(a.slice(8), 10) - parseInt(b.slice(8), 10);
}

function doChromium(browser, dir, out, state) {
  var profs = listDir(dir).filter(function (n) { return /^(Default|Profile \d+)$/.test(n); }).sort(profileOrder);
  var pi, p, pdir, prefs, sprefs, settings, notif, seen, ex, key, e, h, td, sn, su, extRoot, ids, ii, id, idDir, vers, vi, best, manifest, name, ver, icon, per;
  for (pi = 0; pi < profs.length; pi++) {
    p = profs[pi];
    pdir = join(dir, p);
    prefs = parseJson(readText(join(pdir, 'Preferences'), 33554432));
    sprefs = parseJson(readText(join(pdir, 'Secure Preferences'), 33554432));
    if (isObj(prefs)) {
      notif = []; seen = {};
      ex = getPath(prefs, ['profile', 'content_settings', 'exceptions', 'notifications']);
      if (isObj(ex)) {
        for (key in ex) {
          if (notif.length >= MAX_HOSTS) break;
          if (!Object.prototype.hasOwnProperty.call(ex, key)) continue;
          e = ex[key];
          if (!isObj(e) || e.setting !== 1) continue;
          h = notifHost(key);
          if (h && !seen['$' + h]) { seen['$' + h] = true; notif.push(h); }
        }
      }
      // On most Macs the browser keeps it in Secure Preferences, where other programs cannot change it unseen.
      td = getPath(sprefs, ['default_search_provider_data', 'template_url_data']) || getPath(prefs, ['default_search_provider_data', 'template_url_data']);
      sn = get(td, 'short_name');
      su = get(td, 'url');
      out.push(['P', browser, p, typeof sn === 'string' ? clean(sn) : '', typeof su === 'string' ? urlHost(su) : '', notif.join(',')].join(US));
    }
    settings = [getPath(sprefs, ['extensions', 'settings']), getPath(prefs, ['extensions', 'settings'])];
    extRoot = join(pdir, 'Extensions');
    ids = listDir(extRoot).sort();
    per = 0;
    for (ii = 0; ii < ids.length; ii++) {
      if (per >= MAX_PER_PROFILE || state.total >= MAX_TOTAL) break;
      id = ids[ii];
      if (!/^[a-z]{32}$/.test(id)) continue;
      idDir = join(extRoot, id);
      vers = listDir(idDir);
      best = null;
      for (vi = 0; vi < vers.length; vi++) {
        if (!exists(join(join(idDir, vers[vi]), 'manifest.json'))) continue;
        if (best === null || verCmp(vers[vi], best) > 0) best = vers[vi];
      }
      if (best === null) continue;
      manifest = parseJson(readText(join(join(idDir, best), 'manifest.json')));
      if (!isObj(manifest)) continue;
      name = clean(resolveName(manifest, join(idDir, best))) || clean(id);
      if (!name) continue;
      ver = get(manifest, 'version');
      ver = (typeof ver === 'string' && clean(ver)) ? clean(ver) : clean(best);
      icon = pickIcon(manifest, join(idDir, best));
      out.push(['X', browser, p, id, name, ver, enabledOf(settings, id), overridesOf(manifest), outPath(icon)].join(US));
      per++;
      state.total++;
    }
  }
}

function doFirefox(browser, dir, out, state) {
  var profs = listDir(dir).sort(), pi, data, addons, ai, a, per, name, id, act;
  for (pi = 0; pi < profs.length; pi++) {
    data = parseJson(readText(join(join(dir, profs[pi]), 'extensions.json'), 16777216));
    addons = get(data, 'addons');
    if (!isArr(addons)) continue;
    per = 0;
    for (ai = 0; ai < addons.length; ai++) {
      if (per >= MAX_PER_PROFILE || state.total >= MAX_TOTAL) break;
      a = addons[ai];
      if (!isObj(a) || a.type !== 'extension' || a.location !== 'app-profile') continue;
      // Firefox's own hidden add-ons (New Tab is kept in the profile since Firefox 140) are
      // part of Firefox: not shown under Add-ons, and not the user's to remove.
      if (a.hidden === true || a.isSystem === true) continue;
      name = clean(getPath(a, ['defaultLocale', 'name']));
      id = clean(a.id);
      if (!id) continue;
      if (!name) name = id;
      act = a.active === true ? '1' : (a.active === false ? '0' : '');
      out.push(['X', browser, profs[pi], id, name, clean(a.version), act, '', ''].join(US));
      per++;
      state.total++;
    }
  }
}

function run(argv) {
  var out = [], state = { total: 0 }, i;
  for (i = 0; i + 2 < argv.length; i += 3) {
    try {
      if (String(argv[i]) === 'chromium') doChromium(String(argv[i + 1]), String(argv[i + 2]), out, state);
      else if (String(argv[i]) === 'firefox') doFirefox(String(argv[i + 1]), String(argv[i + 2]), out, state);
    } catch (e) {}
  }
  return out.join('\n') + '\n';
}
if (IS_NODE) process.stdout.write(run(process.argv.slice(2)));
