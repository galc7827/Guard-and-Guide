'use strict';
// The Mac installer and "QAC helper.json" (the app's "Need a hand?" box): copied from the stick into
// the data folder only when it is the small plain file the app expects, never printed, kept by a
// reinstall without one on the stick (it may have been set in the app's Settings), removed when no
// file on the stick is valid and by the uninstaller. The top of the stick comes first, as on Windows. Runs the real scripts in test folders with bash.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const INSTALL = path.join(ROOT, 'qac', 'install');
const bashOk = (() => { try { return spawnSync('bash', ['-c', 'exit 0']).status === 0; } catch (e) { return false; } })();
const skip = !bashOk && 'needs bash';
const onWindows = process.platform === 'win32';

function sandbox() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-mac-helper-'));
  const src = path.join(dir, 'QAC Mac Updater');           // the stick's QAC Mac Updater folder
  fs.mkdirSync(path.join(src, 'qac', 'install'), { recursive: true });
  for (const f of ['install-qac-mac.sh', 'uninstall-qac-mac.sh']) fs.copyFileSync(path.join(INSTALL, f), path.join(src, 'qac', 'install', f));
  const pre = path.join(src, 'qac', 'mac', 'bin', 'QAC Mac Updater.app', 'Contents');
  fs.mkdirSync(path.join(pre, 'MacOS'), { recursive: true });
  fs.writeFileSync(path.join(pre, 'MacOS', 'QAC Mac Updater'), '#!/bin/bash\nexit 0\n');
  fs.writeFileSync(path.join(pre, 'Info.plist'), '<plist/>\n');
  const data = path.join(dir, 'Support', 'QAC Mac Updater');
  const env = { QAC_APPS_DIR: path.join(dir, 'Applications'), QAC_AGENTS_DIR: path.join(dir, 'LaunchAgents'), QAC_DATA_DIR: data, QAC_NO_GUI: '1' };
  const run = (script, args) => spawnSync('bash', [path.join(src, 'qac', 'install', script)].concat(args || []),
    { encoding: 'utf8', timeout: 60000, env: Object.assign({}, process.env, env) });
  return { dir, src, data, helper: path.join(data, 'QAC helper.json'), top: path.join(dir, 'QAC helper.json'), inFolder: path.join(src, 'QAC helper.json'),
    install: () => run('install-qac-mac.sh'), uninstall: (args) => run('uninstall-qac-mac.sh', args) };
}
const done = (m) => fs.rmSync(m.dir, { recursive: true, force: true });
const GOOD = '{ "name": "Alex Example", "contact": "alex@example.com" }\n';

test('Mac installer: no helper file, no "Need a hand?" file', { skip }, () => {
  const m = sandbox();
  try {
    const r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.helper));
    assert.deepEqual(fs.readdirSync(m.data).filter((n) => n.startsWith('.')), [], 'no temporary leftovers');
  } finally { done(m); }
});

test('Mac installer: a good helper file at the top of the stick is copied as it is, and never printed', { skip }, () => {
  const m = sandbox();
  try {
    fs.writeFileSync(m.top, GOOD);
    const r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(m.helper, 'utf8'), GOOD);
    assert.doesNotMatch(r.stdout + r.stderr, /Alex|example\.com/, 'its contents are not printed');
    if (!onWindows) assert.equal(fs.statSync(m.helper).mode & 0o777, 0o600);
    assert.deepEqual(fs.readdirSync(m.data).filter((n) => n.startsWith('.')), [], 'no temporary leftovers');

    // The one at the top of the stick comes first (as on Windows); one in the QAC Mac Updater folder
    // is used only when the top one is missing or not valid.
    const near = '{"contact":"pat@example.com",\r\n  "name":"Zoë Example"}';
    fs.writeFileSync(m.inFolder, near);
    assert.equal(m.install().status, 0);
    assert.equal(fs.readFileSync(m.helper, 'utf8'), GOOD, 'the top of the stick wins');
    fs.rmSync(m.top);
    assert.equal(m.install().status, 0);
    assert.equal(fs.readFileSync(m.helper, 'utf8'), near, 'either order, any spacing, CRLF and accents are fine');

    // A reinstall without one keeps the copy there (it may have been set in the app's Settings).
    fs.rmSync(m.inFolder);
    assert.equal(m.install().status, 0);
    assert.equal(fs.readFileSync(m.helper, 'utf8'), near, 'kept');
  } finally { done(m); }
});

test('Mac installer: a helper file saved with a byte order mark (as some Windows editors do) is used, without the mark', { skip }, () => {
  const m = sandbox();
  try {
    fs.writeFileSync(m.top, Buffer.concat([Buffer.from([0xef, 0xbb, 0xbf]), Buffer.from(GOOD)]));
    const r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(m.helper, 'utf8'), GOOD, 'copied without the mark');
    assert.deepEqual(fs.readdirSync(m.data).filter((n) => n.startsWith('.')), [], 'no temporary leftovers');
    // Only one mark is left out: a file that is still not plain JSON after it is not used.
    fs.writeFileSync(m.top, Buffer.concat([Buffer.from([0xef, 0xbb, 0xbf, 0xef, 0xbb, 0xbf]), Buffer.from(GOOD)]));
    assert.equal(m.install().status, 0);
    assert.ok(!fs.existsSync(m.helper), 'a doubled mark is not valid');
  } finally { done(m); }
});

test('Mac installer: when the top helper file is not valid, a good one in the QAC Mac Updater folder is used; with none valid the old copy goes', { skip }, () => {
  const m = sandbox();
  try {
    fs.mkdirSync(m.data, { recursive: true });
    fs.writeFileSync(m.helper, '{"name":"Old","contact":"old@example.com"}');
    fs.writeFileSync(m.top, '{"name":"Alex Example"}');
    fs.writeFileSync(m.inFolder, GOOD);
    let r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(m.helper, 'utf8'), GOOD, 'falls through to the next file');
    fs.writeFileSync(m.inFolder, 'not JSON');
    r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.helper), 'no valid file: the older copy is removed');
    assert.deepEqual(fs.readdirSync(m.data).filter((n) => n.startsWith('.')), [], 'no temporary leftovers');
  } finally { done(m); }
});

test('Mac installer: anything but a small plain name-and-contact file is left out, and the install still works', { skip }, () => {
  const bad = {
    'not JSON': 'Alex Example, alex@example.com',
    'empty': '',
    'only a name': '{"name":"Alex Example"}',
    'the same key twice': '{"name":"Alex","name":"Example"}',
    'an extra field': '{"name":"Alex Example","contact":"alex@example.com","link":"https://example.com"}',
    'a number': '{"name":"Alex Example","contact":5551234}',
    'an escaped quote': '{"name":"Alex \\"Ex\\" Example","contact":"alex@example.com"}',
    'a unicode escape': '{"name":"Alex\\u0007","contact":"alex@example.com"}',
    'a control character': '{"name":"Alex\u0007Example","contact":"alex@example.com"}',
    'escape sequences for the terminal': '{"name":"\u001b[31mAlex","contact":"alex@example.com"}',
    'a NUL byte': '{"name":"Alex\u0000Example","contact":"alex@example.com"}',
    'too big': '{"name":"' + 'A'.repeat(5000) + '","contact":"alex@example.com"}',
    'two objects': GOOD + GOOD
  };
  const m = sandbox();
  try {
    for (const [what, text] of Object.entries(bad)) {
      fs.mkdirSync(m.data, { recursive: true });
      fs.writeFileSync(m.helper, GOOD);                     // an older good copy is removed too
      fs.writeFileSync(m.top, text);
      const r = m.install();
      assert.equal(r.status, 0, what + ': ' + r.stdout + r.stderr);
      assert.ok(!fs.existsSync(m.helper), what + ' was copied');
      assert.deepEqual(fs.readdirSync(m.data).filter((n) => n.startsWith('.')), [], what + ': no temporary leftovers');
    }
    if (!onWindows) {
      // A link is not followed.
      fs.writeFileSync(path.join(m.dir, 'elsewhere.json'), GOOD);
      fs.rmSync(m.top);
      fs.symlinkSync(path.join(m.dir, 'elsewhere.json'), m.top);
      assert.equal(m.install().status, 0);
      assert.ok(!fs.existsSync(m.helper), 'a link was followed');
    }
  } finally { done(m); }
});

test('Mac uninstaller removes the helper file, also when keeping the past checks', { skip }, () => {
  const m = sandbox();
  try {
    fs.writeFileSync(m.top, GOOD);
    assert.equal(m.install().status, 0);
    fs.mkdirSync(path.join(m.data, 'checks', '2026-12-01 100000'), { recursive: true });
    fs.writeFileSync(path.join(m.data, 'checks', '2026-12-01 100000', 'scan.json'), '{}');
    let r = spawnSync('bash', [path.join(m.data, 'uninstall-qac-mac.sh'), '--quiet', '--keep-checks'],
      { encoding: 'utf8', timeout: 60000, env: Object.assign({}, process.env, { QAC_APPS_DIR: path.join(m.dir, 'Applications'), QAC_AGENTS_DIR: path.join(m.dir, 'LaunchAgents'), QAC_DATA_DIR: m.data }) });
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.helper), 'removed');
    assert.ok(fs.existsSync(path.join(m.data, 'checks', '2026-12-01 100000', 'scan.json')), 'past checks kept');
    assert.equal(m.install().status, 0);
    r = m.uninstall(['--quiet']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.data), 'everything removed');
  } finally { done(m); }
});
