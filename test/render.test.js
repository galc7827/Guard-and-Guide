'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const Engine = require('../kit/app/engine.js');
const Render = require('../kit/app/render.js');

const sample = (f) => JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'docs', 'samples', f), 'utf8'));
const EVIL = '<script>alert(1)</script><img src=x onerror=alert(2)>';

function build(pre, post, meta) {
  const m = Engine.analyze(pre, post);
  return Render.renderReport(m, {
    meta: Object.assign({ client: 'Pat Jones', technician: 'Tech', reportDate: '2026-12-13' }, meta || {}),
    actions: m.changes.map((c) => c.text),
    recs: m.recs,
    options: { tips: true, appendix: true, serial: true }
  });
}

test('report is a complete, script-free HTML document', () => {
  const html = build(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  assert.match(html, /^<!DOCTYPE html>/i);
  assert.match(html, /<\/html>\s*$/);
  assert.doesNotMatch(html, /<script/i);
  assert.match(html, /December 13, 2026/);
  for (const h of ['The short version', 'Is it up to date?', 'What I did', 'Recommendations', 'What I checked', 'Programs to look at', 'Staying safe', 'Computer details']) assert.ok(html.includes('>' + h + '<'), 'section ' + h);
});

test('values from the computer and the form are escaped', () => {
  const pre = sample('windows10-pre.json');
  const post = sample('windows10-post.json');
  pre.device.computerName = EVIL;
  post.device.computerName = EVIL;
  post.software.apps.push({ name: EVIL, version: '1"2', publisher: 'x' });
  const html = build(pre, post, { client: EVIL, deviceNickname: EVIL, note: EVIL, contact: EVIL });
  assert.doesNotMatch(html, /<script/i);
  assert.doesNotMatch(html, /<img src=x/i);
  assert.ok(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
});

test('serial number can be left out', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'));
  const html = Render.renderReport(m, { meta: {}, actions: [], recs: m.recs, options: { serial: false } });
  assert.ok(!html.includes('C02SAMPLE0DH2'));
  const withSerial = Render.renderReport(m, { meta: {}, actions: [], recs: m.recs, options: { serial: true } });
  assert.ok(withSerial.includes('C02SAMPLE0DH2'));
});

test('esc handles all special characters', () => {
  assert.equal(Render.esc(`<a href="x" title='y'>&</a>`), '&lt;a href=&quot;x&quot; title=&#39;y&#39;&gt;&amp;&lt;/a&gt;');
  assert.equal(Render.esc(null), '');
});

test('statuses read without color: each has its own icon shape and a word', () => {
  const html = build(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  for (const w of ['Good', 'Needs attention', 'Problem', 'Note', 'Not checked']) assert.ok(html.includes('<b>' + w + '</b>'), 'word ' + w);
  assert.ok(html.includes('class="st st-pass"><svg'), 'icon with each status');
  assert.ok(html.includes('stroke-dasharray'), 'not checked is a dashed circle');
  // Printing turns every status color to black; the shapes carry the meaning.
  assert.match(html, /@media print\{[^]*\.st-pass,\.st-warn,\.st-fail,\.st-info,h3\.rg\{color:#000!important\}/);
  assert.ok(html.includes('<span class="tag tag-fixed">Fixed</span>'));
});

test('the up-to-date part answers both questions and shows the system logo', () => {
  const html = build(sample('windows10-pre.json'), sample('windows10-post.json'));
  assert.ok(html.includes('Was everything updated as far as this computer allows?'));
  assert.ok(html.includes('Is that as up to date as a new computer?'));
  assert.ok(html.includes('What new PCs run'));
  assert.ok(html.includes('M3 3h8.4v8.4H3z'), 'Windows logo');
  const mac = build(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  assert.ok(mac.includes('What new Macs run'));
  assert.ok(!mac.includes('M3 3h8.4v8.4H3z'), 'no Windows logo on a Mac report');
});

test('program icons from the computer are shown; anything but a PNG data URI is dropped', () => {
  const pre = sample('windows10-pre.json');
  const post = sample('windows10-post.json');
  const html = build(pre, post);
  assert.match(html, /<img class="appic[^"]*" src="data:image\/png;base64,[A-Za-z0-9+\/=]+" alt="">/);
  const evil = JSON.parse(JSON.stringify(post));
  evil.software.apps.find((a) => a.name === 'uTorrent').icon = 'data:image/png;base64,AAAA" onerror="alert(1)';
  evil.software.browsers[0].icon = 'javascript:alert(2)';
  evil.device.image = 'data:image/svg+xml;base64,PHN2Zz4=';
  const out = build(pre, evil);
  assert.doesNotMatch(out, /onerror|javascript:|svg\+xml/);
});

test('several computers: a cover page that compares them, then each report', () => {
  const items = [['mac-2011-pre.json', 'mac-2011-post.json'], ['windows10-pre.json', 'windows10-post.json']].map(([a, b]) => {
    const input = Engine.reportInput(Engine.analyze(sample(a), sample(b)), { fields: { client: 'Pat Jones' } });
    return { model: input.model, input };
  });
  const html = Render.renderCombined(items, { client: 'Pat Jones', technician: 'Tech', reportDate: '2026-12-13' });
  assert.match(html, /^<!DOCTYPE html>/i);
  assert.doesNotMatch(html, /<script/i);
  assert.ok(html.includes('>Pat Jones: 2 computers<'));
  assert.ok(html.includes('All computers at a glance'));
  assert.equal((html.match(/<main class="page/g) || []).length, 3);
  assert.ok(html.includes('MacBook Pro (13-inch, Early 2011)') && html.includes('Dell Inspiron 5559'));
  assert.match(html, /\.page\+\.page\{break-before:page/);
  const evil = Render.renderCombined(items, { client: EVIL });
  assert.doesNotMatch(evil, /<script|<img src=x/i);
});

test('browser add-ons appear with the programs, and the next check-up is suggested', () => {
  const input = Engine.reportInput(Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json')), { fields: { reportDate: '2026-12-13' } });
  const html = Render.renderReport(input.model, input);
  assert.ok(html.includes('and its web browser extensions for ones that are unwanted'));
  assert.ok(html.includes('Extension in Chrome, Robin: changes the web browser&#39;s search engine') || html.includes('Extension in Chrome, Robin: changes the web browser&#039;s search engine') || html.includes("Extension in Chrome, Robin: changes the web browser's search engine"));
  assert.ok(html.includes('<b>Turned off</b>'));
  assert.match(html, /<b>Next check-up:<\/b> around (March|June) 2027/);
  const noNext = Render.renderReport(Engine.analyze(sample('windows10-pre.json')), Engine.reportInput(Engine.analyze(sample('windows10-pre.json')), { fields: { optNext: false } }));
  assert.ok(!noNext.includes('Next check-up'));
});

test('since the last check-up: what slipped is shown, and can be left out', () => {
  const done = sample('windows10-post.json');
  const later = JSON.parse(JSON.stringify(done));
  later.collectedAt = '2026-12-20T15:00:00Z';
  later.security.firewall = { profiles: { Domain: false, Private: false, Public: false }, products: [], enabled: false };
  later.software.apps.push({ name: 'Coupon <b>Hero</b>', version: '2.3', publisher: 'x' });
  const m = Engine.analyze(later, null);
  const input = Engine.reportInput(m, null, { previous: { snapshot: done } });
  const html = Render.renderReport(input.model, input);
  assert.ok(html.includes('>Since the last check-up<'));
  assert.ok(html.includes('The last check-up was on December 10, 2026.'));
  assert.ok(html.includes('<th>Slipped since then</th>'));
  assert.ok(html.includes('<b>Firewall</b>'));
  assert.ok(html.includes('Coupon &lt;b&gt;Hero&lt;/b&gt;'));
  assert.ok(html.indexOf('Since the last check-up') < html.indexOf('>Recommendations<'));
  const off = Engine.reportInput(m, { fields: { optSince: false } }, { previous: { snapshot: done } });
  assert.ok(!Render.renderReport(off.model, off).includes('Since the last check-up'));
  // The network area has its own heading and icon in "What I checked".
  assert.ok(html.includes('Network &amp; Wi-Fi'));
});

test('computer details list every browser extension, by browser and account', () => {
  const s = JSON.parse(JSON.stringify(sample('windows10-pre.json')));
  s.software.extensions.push({ browser: 'Google Chrome', user: 'Robin', profile: 'Default', id: 'x1', name: 'Tab <Saver>', version: '1', enabled: true, overrides: [], icon: null });
  const input = Engine.reportInput(Engine.analyze(s, null), null, {});
  const html = Render.renderReport(input.model, input);
  const ex = Engine.analyze(s, null).device.extensions;
  assert.ok(!ex.some((e) => e.name === 'Google Docs Offline'), "the browsers' own extensions are left out");
  assert.ok(html.includes('<h3>Browser extensions</h3>'));
  assert.ok(html.includes('<dt>Chrome, Robin</dt><dd>Grammarly: AI Writing Assistant, Search Baron, Tab &lt;Saver&gt;</dd>'), 'grouped by browser and account, names escaped');
  assert.ok(html.includes('<dt>Chrome, Mike</dt><dd>Coupons Today</dd>'));
  assert.ok(html.includes('<dt>Browser extensions</dt><dd>5</dd>'));
  // Older check-up files without browser details get no list.
  const old = JSON.parse(JSON.stringify(sample('windows10-pre.json')));
  delete old.software.extensions; delete old.software.browserProfiles;
  const o = Engine.reportInput(Engine.analyze(old, null), null, {});
  assert.ok(!Render.renderReport(o.model, o).includes('Browser extensions'));
});

test('computer details show free space and Wi-Fi signal as percentages too', () => {
  const input = Engine.reportInput(Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json')), null, {});
  const html = Render.renderReport(input.model, input);
  assert.ok(html.includes('<dt>Free space</dt><dd>96.4 GB (11%)</dd>'));
  assert.ok(html.includes('<dt>Wi-Fi signal</dt><dd>38%</dd>'));
  assert.ok(html.includes('now 96.4 GB free (11%), up from 41.2 GB (5%)'));
});

const withLog = (pre, post, updates) => {
  const m = Engine.analyze(pre, post, { updates });
  return Render.renderReport(m, { meta: { client: 'Pat Jones', reportDate: '2026-12-13' }, actions: m.changes.map((c) => c.text), recs: m.recs, options: {} });
};
const section = (html, title) => { const i = html.indexOf('>' + title + '<'); return i < 0 ? '' : html.slice(i, html.indexOf('</section>', i)); };

test('updates and clean-up: each program and system step with its result, next to the programs', () => {
  const html = withLog(sample('windows10-pre.json'), sample('windows10-post.json'), sample('windows10-update.json'));
  const s = section(html, 'Updates and clean-up');
  assert.ok(s, 'the section is there');
  assert.ok(html.indexOf('>Updates and clean-up<') < html.indexOf('>Programs to look at<'));
  assert.match(s, /on December 10, 2026, in 2 rounds/);
  assert.match(s, /<b>Zoom Workplace<\/b>.*?<b>Updated<\/b><\/span><span class="val">6\.2\.11 &rarr; 7\.2\.51704</);
  assert.match(s, /<b>CCleaner<\/b>.*?<b>Removed<\/b>/);
  assert.match(s, /<b>Dell SupportAssist<\/b>.*?st-warn.*?<b>Could not remove<\/b><\/span><span class="val">Its uninstaller finished, but it is still installed\. Remove it in Settings &gt; Apps\./);
  assert.match(s, /<b>Restore point<\/b><span class="help">A snapshot Windows/);
  assert.match(s, /<b>Windows updates<\/b>.*?<b>Done<\/b>/);
  // Without the update log, or with it turned off, there is no section.
  assert.equal(section(build(sample('windows10-pre.json'), sample('windows10-post.json')), 'Updates and clean-up'), '');
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'), { updates: sample('windows10-update.json') });
  assert.ok(!Render.renderReport(m, { meta: {}, actions: [], recs: [], options: { updateLog: false } }).includes('Updates and clean-up'));
});

test('updates and clean-up: Mac names and icons come from the scan; started steps and a pending restart', () => {
  const html = withLog(sample('mac-2011-pre.json'), sample('mac-2011-post.json'), sample('mac-2011-update.json'));
  const s = section(html, 'Updates and clean-up');
  assert.match(s, /<img class="appic sm" src="data:image\/png;base64,[A-Za-z0-9+\/=]+" alt=""><b>Google Chrome<\/b>/);
  assert.doesNotMatch(s, /google-chrome/);
  assert.match(s, /<b>macOS updates<\/b>.*?<b>Started<\/b><\/span><span class="val">Software Update is open/);
  const u = sample('windows10-update.json');
  u.runs[1].restartNeeded = true;
  const one = withLog(sample('windows10-pre.json'), null, u);
  assert.match(section(one, 'Updates and clean-up'), /A restart is still needed/);
  assert.ok(one.includes('>Restart to finish installing updates<'));
});

test('updates and clean-up: everything from the file is escaped', () => {
  const u = sample('windows10-update.json');
  u.runs[0].computer = EVIL;
  u.runs[0].programs.push({ name: EVIL, id: EVIL, action: 'remove', version: EVIL, available: EVIL, result: 'failed', code: 1, message: EVIL });
  u.runs[0].programs.push({ name: 'Paint"><b>x', id: null, action: 'update', version: '1<i>', available: '2</td>', result: 'done', code: 0, message: 'Updated' });
  u.runs[0].steps.push({ key: 'drivers', state: 'attention', message: EVIL });
  const pre = sample('windows10-pre.json');
  pre.software.apps.push({ name: EVIL, version: '1', publisher: 'x', icon: 'data:image/png;base64,AAAA" onerror="alert(3)' });
  const html = withLog(pre, sample('windows10-post.json'), u);
  assert.doesNotMatch(html, /<script|<img src=x|onerror="|<i>|"><b>x/i);
  const s = section(html, 'Updates and clean-up');
  assert.ok(s.includes('<b>&lt;script&gt;alert(1)&lt;/script&gt;&lt;img src=x onerror=alert(2)&gt;</b>'));
  assert.ok(s.includes('1&lt;i&gt; &rarr; 2&lt;/td&gt;'));
  assert.match(s, /<b>Needs a second look<\/b><\/span><span class="val">&lt;script&gt;/);
});

test('the short version: honest when nothing, or everything, was fixed', () => {
  // AFTER run with no work done in between: not "better", no score "raised" from 10 to 10.
  const same = build(sample('windows10-pre.json'), sample('windows10-pre.json'));
  assert.match(same, />Some important problems remain</);
  assert.doesNotMatch(same, /Better, but/);
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-pre.json'));
  assert.match(m.summary, /found 24 things that needed attention\. None of them are fixed yet\. 24 items still need attention/);
  assert.doesNotMatch(m.summary, /raising|%/);
  // Real work: the score goes up, in the same "out of 100" the score boxes use.
  const done = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  assert.match(done.summary, /found 24 things that needed attention\. I fixed 16 of them, raising its check-up score from 10 to 69 out of 100\. 8 items still need attention/, '16 + 8 = 24: the extension turned off counts as fixed');
  assert.match(build(sample('windows10-pre.json'), sample('windows10-post.json')), />Better, but some important problems remain</);
});

// The report page itself (app/builder.js), with a small stand-in for the browser.
test('report page: notes from AFTER show even after an earlier blank auto-save', async () => {
  const vm = require('node:vm');
  const els = {};
  const el = () => ({ value: '', checked: true, hidden: false, innerHTML: '', textContent: '', style: {}, dataset: {},
    classList: { add() {}, remove() {}, toggle() {} }, addEventListener() {}, removeAttribute() {}, querySelector: () => el(), appendChild() {} });
  const before = sample('windows10-pre.json');
  const after = sample('windows10-post.json');
  before.visit = { owner: '', nickname: '', notes: [] };
  after.visit = { owner: 'Robin Lee', nickname: 'Den laptop', notes: ['Cleaned the fan'] };
  const store = { 'checkup.work.pc/visit': JSON.stringify({ kind: 'checkup-work', fields: { client: '', nickname: '', otherWork: '' } }) };
  const window = { CheckupEngine: Engine, CheckupRender: Render, CheckupKB: require('../kit/app/kb.js'), addEventListener() {} };
  const document = {
    getElementById: (id) => (els[id] = els[id] || el()), querySelector: () => el(), querySelectorAll: () => [], addEventListener() {},
    createElement: () => el(),
    body: { appendChild(s) { s.parentNode = { removeChild() {} }; if (/index\.js/.test(s.src)) window.CHECKUP_INDEX = []; else window.CHECKUP_CASE = { before, after }; setImmediate(s.onload); } }
  };
  const context = { window, document, localStorage: { getItem: (k) => store[k] || null, setItem: (k, v) => { store[k] = v; } },
    location: { hash: '#case=pc%2Fvisit' }, history: { replaceState() {} }, setTimeout, clearTimeout };
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, '..', 'kit', 'app', 'builder.js'), 'utf8'), context);
  for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r));
  assert.deepEqual([els.client.value, els.nickname.value, els.otherWork.value], ['Robin Lee', 'Den laptop', 'Cleaned the fan']);
  assert.match(els.frame.srcdoc, /What I did[\s\S]*Cleaned the fan/);
});

// Safari before 14.1 (the newest Safari on macOS 10.12 to 10.15 is older) ignores "gap" on flex
// rows, so the report's spacing must not depend on it; grids also carry the old "grid-gap" name.
test('report spacing does not rely on flex gap, which old Safari ignores', () => {
  const html = build(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  const css = html.slice(html.indexOf('<style>') + 7, html.indexOf('</style>'));
  const rules = [];
  css.replace(/([^{}]+)\{([^{}]*)\}/g, (m, sel, body) => { rules.push({ sel: sel.trim(), body }); return m; });
  assert.ok(rules.length > 50, 'CSS rules read');
  for (const r of rules) {
    if (/display:(inline-)?flex/.test(r.body)) assert.doesNotMatch(r.body, /(^|;)\s*(row-|column-)?gap:/, 'flex rule uses gap: ' + r.sel);
    if (/display:grid/.test(r.body) && /(^|;)\s*gap:/.test(r.body)) assert.match(r.body, /grid-gap:/, 'grid rule without grid-gap: ' + r.sel);
    if (/(^|[\s,}])(\.answers|\.st|\.hero|\.answer|\.prog)\s*$/.test(r.sel)) assert.doesNotMatch(r.body, /(^|;)gap:/, r.sel);
  }
  const has = (sel, decl) => assert.ok(rules.some((r) => r.sel.split(',').map((x) => x.trim()).indexOf(sel) >= 0 && r.body.indexOf(decl) >= 0), sel + ' {' + decl + '}');
  has('.st>.ic', 'margin-right:.35em');
  has('.hero-pic', 'margin-right:22px');
  has('.answer>*+*', 'margin-left:12px');
  has('.answers>*+*', 'margin-top:10px');
  has('.prog>*+*', 'margin-left:12px');
  has('h2>.ic', 'margin-right:10px');
  has('.tips li>*+*', 'margin-left:12px');
});
