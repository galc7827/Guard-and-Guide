'use strict';
// One version number for both apps and their installers (VERSION, tools/set-version.js, CHANGELOG.md).
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const V = require('../tools/set-version.js');

test('VERSION is MAJOR.MINOR.PATCH and every place in the repository has it', () => {
  const v = V.readVersion();
  assert.match(v, /^\d+\.\d+\.\d+$/);
  for (const p of V.survey(v)) assert.equal(p.found, p.want, p.file);
  const r = spawnSync(process.execPath, [path.join(ROOT, 'tools', 'set-version.js'), '--check'], { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stdout + r.stderr);
  // Both apps show it from one place each: the Windows app's QacVersion, the Mac app's QAC_VERSION.
  const mac = ['QacMain.m', 'QacPages.m'].map((f) => fs.readFileSync(path.join(ROOT, 'apps', 'mac', 'src', f), 'utf8')).join('\n');
  assert.doesNotMatch(mac, /[Vv]ersion \d+\.\d+/, 'no version typed into the Mac pages');
  assert.match(mac, /@"Version " QAC_VERSION/);
  assert.match(mac, /@"Guard & Guide, version " QAC_VERSION/);
});

test('the built programs carry the version: the Mac app, and the Windows programs built from their sources', () => {
  const v = V.readVersion();
  const plist = fs.readFileSync(path.join(ROOT, 'apps', 'mac', 'bin', 'Guard & Guide.app', 'Contents', 'Info.plist'), 'utf8');
  assert.match(plist, new RegExp('<key>CFBundleShortVersionString</key>\\s*<string>' + v.replace(/\./g, '\\.') + '</string>'), 'rebuild the Mac app (apps/mac/build-app.sh)');
  // Each Windows program's built.sha256 names the source it was built from, which has the version.
  for (const [dir, src] of [['qac-installer', 'Installer.cs'], ['qac-launcher', 'QacLauncher.cs']]) {
    const text = fs.readFileSync(path.join(ROOT, 'tools', dir, src), 'utf8');
    const sum = require('crypto').createHash('sha256').update(Buffer.from(text.replace(/\r/g, ''), 'utf8')).digest('hex');
    const rec = fs.readFileSync(path.join(ROOT, 'tools', dir, 'built.sha256'), 'utf8');
    assert.ok(rec.includes(sum + '  tools/' + dir + '/' + src), dir + ': rebuild it (tools\\' + dir + '\\build.ps1)');
  }
});

test('CHANGELOG.md starts with this version, and versions only go up', () => {
  const v = V.readVersion();
  const log = fs.readFileSync(path.join(ROOT, 'CHANGELOG.md'), 'utf8');
  const heads = [...log.matchAll(/^## (\d+\.\d+\.\d+) - (\d{4}-\d{2}-\d{2})$/gm)];
  assert.ok(heads.length >= 1, 'a "## X.Y.Z - YYYY-MM-DD" heading for each version');
  assert.equal(heads[0][1], v, 'the newest entry is for VERSION');
  const num = (s) => s.split('.').map(Number);
  for (let i = 1; i < heads.length; i++) {
    const [a, b] = [num(heads[i - 1][1]), num(heads[i][1])];
    assert.ok(a[0] > b[0] || (a[0] === b[0] && (a[1] > b[1] || (a[1] === b[1] && a[2] > b[2]))), heads[i - 1][1] + ' is newer than ' + heads[i][1]);
    assert.ok(heads[i - 1][2] >= heads[i][2], 'dates go back in time');
  }
  assert.ok(!/[^\x00-\x7f]/.test(log), 'plain ASCII');
});

// About shows the release date: each app carries the date of this version's CHANGELOG.md heading.
test('both apps carry the release date of this version from CHANGELOG.md', () => {
  const v = V.readVersion();
  const date = V.changelogDate(v);
  assert.match(date || '', /^\d{4}-\d{2}-\d{2}$/, 'CHANGELOG.md gives ' + v + ' a date');
  assert.equal(V.DATE_PLACES.length, 5);
  for (const [file, re, form] of V.DATE_PLACES) {
    const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
    const all = text.match(new RegExp(re.source, 'gm')) || [];
    assert.equal(all.length, 1, file + ' writes the release date once');
    assert.equal(text.match(re)[1], (form || String)(date), file + ' has the release date of ' + v);
  }
  // The copyright line of the Mac installer has its year: a version released in 2031 says 2031.
  assert.equal(V.survey(v, '2031-01-05').find((p) => String(p.re).includes('Copyright') && p.file.endsWith('Info.plist')).want, '2031');
});

test('the copyright line of the Windows programs gets the year of the release', () => {
  const lines = V.survey(V.readVersion(), '2031-01-05').filter((p) => p.file.endsWith('.cs') && String(p.re).includes('Copyright'));
  assert.deepEqual(lines.map((p) => p.file + ' ' + p.want), ['tools/qac-installer/Installer.cs 2031', 'tools/qac-launcher/QacLauncher.cs 2031']);
});

test('set-version refuses what is not a version and changes nothing then', () => {
  for (const bad of ['1.6', 'v1.6.0', '1.6.0-beta', '01.2.3', 'one']) {
    const r = spawnSync(process.execPath, [path.join(ROOT, 'tools', 'set-version.js'), bad], { encoding: 'utf8' });
    assert.equal(r.status, 2, bad);
  }
  assert.equal(fs.readFileSync(path.join(ROOT, 'VERSION'), 'utf8').trim(), V.readVersion());
  const r = spawnSync(process.execPath, [path.join(ROOT, 'tools', 'set-version.js'), '--check'], { encoding: 'utf8' });
  assert.equal(r.status, 0);
});
