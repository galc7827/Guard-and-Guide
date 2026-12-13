'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const Engine = require('../app/engine.js');
const Render = require('../app/render.js');

const sample = (f) => JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'samples', f), 'utf8'));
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
