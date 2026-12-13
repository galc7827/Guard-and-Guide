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
  for (const h of ['Summary', 'What I did', 'Check results', 'Recommendations', 'Staying safe', 'Computer details']) assert.ok(html.includes('>' + h + '<'), 'section ' + h);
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
