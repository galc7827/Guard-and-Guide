// Blocking the notifications of websites in a browser's own settings file (apps/core/app/browserfix.js): only the
// digit of "setting" changes, only for the websites asked for, and nothing at all in a text that is not as expected.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const FILE = path.join(__dirname, '..', 'apps', 'core', 'app', 'browserfix.js');
const { blockNotifications } = require(FILE);
const entry = (setting, more) => Object.assign({ last_modified: '13380000000000000', setting }, more);
// A profile's file, with what else is in one.
const prefs = (notifications, more) => ({
  account_info: [], browser: { window_placement: { bottom: 900, maximized: false } },
  profile: Object.assign({ avatar_index: 26, content_settings: { enable_quiet_permission_ui: { notifications: true }, exceptions: {
    clipboard: { 'https://news.example:443,*': entry(1) },
    geolocation: { 'https://news.example:443,*': entry(1) },
    notifications,
    popups: { 'https://news.example:443,*': entry(1) } }, pref_version: 1 }, name: 'Pat' }, more),
  zoom: { 'news.example': 1 }
});
const text = (notifications, more) => JSON.stringify(prefs(notifications, more));
const SITES = { 'https://news.example:443,*': entry(1), 'https://mail.example:443,*': entry(1), 'https://games.example:443,*': entry(2) };

// The only difference: these digits, 1 to 2.
function differ(a, b) {
  assert.equal(a.length, b.length, 'the same length');
  const at = [];
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) { assert.equal(a[i] + b[i], '12'); at.push(i); }
  return at.length;
}

test('browserfix: the website asked for is blocked, nothing else changes', () => {
  const t = text(SITES), r = blockNotifications(t, ['news.example']);
  assert.equal(r.changed, 1);
  assert.equal(differ(t, r.text), 1);
  const want = prefs(Object.assign({}, SITES, { 'https://news.example:443,*': entry(2) }));
  assert.deepEqual(JSON.parse(r.text), want, 'the same website in clipboard, geolocation, popups and zoom stays as it is');
  // spaces and line ends stay too
  for (const gap of [1, '\t', 4]) {
    const p = JSON.stringify(prefs(SITES), null, gap), q = blockNotifications(p.replace(/\n/g, '\r\n'), ['news.example', 'mail.example']);
    assert.equal(q.changed, 2);
    assert.equal(differ(p.replace(/\n/g, '\r\n'), q.text), 2);
  }
});

test('browserfix: every line of a website, whatever its address looks like; capital letters; no website by half its name', () => {
  const list = {
    'https://news.example:443,*': entry(1), 'http://news.example:80,*': entry(1), 'https://[*.]news.example:443,*': entry(1), 'news.example,*': entry(1), 'https://NEWS.example:8443,*': entry(1),
    'https://my.news.example:443,*': entry(1), 'https://news.example.org:443,*': entry(1), 'https://oldnews.example:443,*': entry(1), '*,*': entry(1), 'https://other.example:443,https://news.example:443': entry(1)
  };
  const t = text(list), r = blockNotifications(t, ['News.Example']);
  assert.equal(r.changed, 5);
  assert.equal(differ(t, r.text), 5);
  const now = JSON.parse(r.text).profile.content_settings.exceptions.notifications;
  assert.deepEqual(Object.keys(now).filter((k) => now[k].setting === 2), Object.keys(list).slice(0, 5));
});

test('browserfix: blocked already, asked for but not there, no websites at all: nothing to change', () => {
  const t = text(SITES);
  for (const hosts of [['games.example'], ['nowhere.example'], [], ['']]) assert.deepEqual(blockNotifications(t, hosts), { text: t, changed: 0 });
  for (const x of ['{}', '{"profile":{}}', '{"profile":{"content_settings":{"exceptions":{}}}}', text({}), ' \r\n{ "a" : [ ] }\n']) assert.deepEqual(blockNotifications(x, ['news.example']), { text: x, changed: 0 }, x);
  // once done, there is nothing left to do
  const once = blockNotifications(t, ['news.example', 'mail.example']);
  assert.deepEqual(blockNotifications(once.text, ['news.example', 'mail.example']), { text: once.text, changed: 0 });
});

test('browserfix: quotes, backslashes, braces and look-alikes inside texts do not lead it astray', () => {
  const odd = 'a \\ "quoted" } ] { [ , : "setting":1 \\" \u2028 \ud83d\ude00 \u00e9', nasty = '"notifications":{"https://news.example:443,*":{"setting":1}}';
  const o = {
    'first "one" \\': odd, nested: [[{ profile: { content_settings: { exceptions: { notifications: SITES } } } }], '}', ']', '\\', '\\\\', '\\"'],
    profile: { 'content_settings"': nasty, name: odd, content_settings: { exceptions: { notifications: {
      'https://news.example:443,*': { extra: { setting: 1, text: '}{"setting":1' }, last_modified: '1', 'set"ting': 1, setting: 1, setting2: 1 },
      'https://mail.example:443,*': { setting: 1, model: [1, { setting: 1 }] } }, z: nasty } } }
  };
  for (const s of [JSON.stringify(o), JSON.stringify(o, null, 2), JSON.stringify(o).replace(/[\u0080-\uffff]/g, (c) => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'))]) {
    const r = blockNotifications(s, ['news.example']);
    assert.equal(r.changed, 1);
    assert.equal(differ(s, r.text), 1);
    const w = JSON.parse(s);
    w.profile.content_settings.exceptions.notifications['https://news.example:443,*'].setting = 2;
    assert.deepEqual(JSON.parse(r.text), w);
  }
  // names written with escapes are the same names
  const esc = text(SITES).replace('"notifications":{"https', '"notif\\u0069cations":{"https');
  assert.equal(blockNotifications(esc, ['mail.example']).changed, 1);
  assert.equal(blockNotifications(text({ 'https://news.example:443,*': entry(1) }).replace(/https:\/\/news/g, 'https:\\/\\/n\\u0065ws'), ['news.example']).changed, 1);
});

test('browserfix: only allow (1) becomes block (2); any other value is left', () => {
  for (const v of [0, 2, 3, 11, -1, '1', null, true, [1], { setting: 1 }]) {
    const t = text({ 'https://news.example:443,*': entry(v) });
    assert.deepEqual(blockNotifications(t, ['news.example']), { text: t, changed: 0 }, JSON.stringify(v));
  }
  for (const e of ['1', '"x"', '[]', 'null', '{}']) {
    const t = text({ 'https://news.example:443,*': 0 }).replace('"https://news.example:443,*":0', '"https://news.example:443,*":' + e);
    assert.deepEqual(blockNotifications(t, ['news.example']), { text: t, changed: 0 }, e);
  }
});

test('browserfix: a text that is not as expected gives nothing to write', () => {
  const t = text(SITES), from = t.indexOf('"notifications":{"https'), there = (a, b) => t.slice(0, from) + t.slice(from).replace(a, b);
  for (const cut of [0, 1, 40, t.indexOf('mail.example'), t.length - 1]) assert.equal(blockNotifications(t.slice(0, cut), ['news.example']), null, 'cut at ' + cut);
  for (const x of [t + '}', '\ufeff' + t, there('"setting":1', '"setting":1.0'), there('"setting":1', '"setting":1,"setting":1'), there('"setting":1', '"setting":1,"setting":2'), t.replace('"zoom"', '"profile":{},"zoom"'), "{'profile':{}}",
    '[]', '"text"', '1', 'null', '{"profile":[]}', '{"profile":{"content_settings":5}}', there('{"https://news', '[{"https://news').replace(',"popups"', '],"popups"')])
    assert.equal(blockNotifications(x, ['news.example']), null, x.slice(0, 60));
  for (const x of [null, undefined, 5, {}, Buffer.from(t)]) assert.equal(blockNotifications(x, ['news.example']), null);
  for (const h of [null, undefined, 'news.example', {}]) assert.equal(blockNotifications(t, h), null);
});

test('browserfix: a big file is quick', () => {
  const o = prefs({}), n = o.profile.content_settings.exceptions.notifications;
  for (let i = 0; i < 3000; i++) n['https://site' + i + '.example:443,*'] = entry(1 + (i % 2));
  o.big = Array.from({ length: 30000 }, (x, i) => ({ id: i, text: 'words "in quotes" and \\ slashes { [ '.repeat(8), list: [i, i + 1, { a: '}' }] }));
  const t = JSON.stringify(o);
  assert.ok(t.length > 8e6);
  const at = Date.now(), r = blockNotifications(t, ['site0.example', 'site2998.example', 'site1.example']);
  const took = Date.now() - at;
  assert.equal(r.changed, 2);
  assert.equal(differ(t, r.text), 2);
  assert.ok(took < 5000, took + ' ms');
  const back = '{"a":"' + '\\\\'.repeat(400000) + '","profile":{}}', bt = Date.now();
  assert.deepEqual(blockNotifications(back, ['a.example']), { text: back, changed: 0 });
  assert.ok(Date.now() - bt < 2000);
});

test('browserfix: plain ES5 and ASCII, one name for the app, and the check\'s own rule for a website', () => {
  const src = fs.readFileSync(FILE, 'utf8').replace(/\r\n/g, '\n');
  assert.match(src, /^[\x0a\x20-\x7e]*$/);
  const code = src.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '');
  assert.ok(!/=>|\b(let|const|class|async)\b|`|\.\.\./.test(code), 'nothing newer than ES5');
  assert.ok(!/require\(|QacHost|ObjC/.test(code), 'it reads and writes no file');
  const g = {};
  new Function('module', src.replace(/typeof self !== 'undefined' \? self : this/, 'arguments[1]')).call(null, undefined, g);
  assert.deepEqual(Object.keys(g), ['QacBrowserFix']);
  const rule = (f) => { const s = fs.readFileSync(f, 'utf8').replace(/\r\n/g, '\n'), a = s.search(/^ *function notifHost\(key\) \{/m); return s.slice(a, s.indexOf('return k;', a)).replace(/^ +/gm, ''); };
  assert.equal(rule(FILE), rule(path.join(__dirname, '..', 'apps', 'core', 'collect', 'mac-update', 'extensions.js')));
});

test('browserfix: what the check reads as allowed is what this blocks', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-browserfix-'));
  try {
    const list = Object.assign({}, SITES, { 'https://[*.]shop.example:443,*': entry(1), 'http://[::1]:80,*': entry(1) });
    const file = path.join(dir, 'Default', 'Preferences');
    fs.mkdirSync(path.dirname(file));
    fs.writeFileSync(file, text(list));
    const allowed = () => {
      const r = spawnSync(process.execPath, [path.join(__dirname, '..', 'apps', 'core', 'collect', 'mac-update', 'extensions.js'), 'chromium', 'Google Chrome', dir], { encoding: 'utf8' });
      assert.equal(r.status, 0, r.stderr);
      return r.stdout.split('\n')[0].split('\x1f')[5].split(',').filter(Boolean);
    };
    const before = allowed();
    assert.deepEqual(before, ['news.example', 'mail.example', 'shop.example']);
    fs.writeFileSync(file, blockNotifications(fs.readFileSync(file, 'utf8'), before.slice(0, 2)).text);
    assert.deepEqual(allowed(), ['shop.example']);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});
