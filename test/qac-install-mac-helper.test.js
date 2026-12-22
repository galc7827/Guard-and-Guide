'use strict';
// The Mac installer and "QAC helper.json", where versions before 2.6.3 kept who to ask for help: the
// installer never reads or copies one from beside it, an install over an earlier version removes the
// one left in the data folder (quietly, never stopping the install), and the uninstaller still
// removes it. (Today's contact.json: qac-contact.test.js.) Runs the real scripts in test folders with bash.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const INSTALL = path.join(ROOT, 'apps', 'install');
const bashOk = (() => { try { return spawnSync('bash', ['-c', 'exit 0']).status === 0; } catch (e) { return false; } })();
const skip = !bashOk && 'needs bash';
const onWindows = process.platform === 'win32';

function sandbox() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-mac-helper-'));
  const src = path.join(dir, 'Guard and Guide');            // the folder the installer is in
  fs.mkdirSync(path.join(src, 'qac', 'install'), { recursive: true });
  for (const f of ['install-qac-mac.sh', 'uninstall-qac-mac.sh']) fs.copyFileSync(path.join(INSTALL, f), path.join(src, 'qac', 'install', f));
  const pre = path.join(src, 'qac', 'mac', 'bin', 'Guard & Guide.app', 'Contents');
  fs.mkdirSync(path.join(pre, 'MacOS'), { recursive: true });
  fs.writeFileSync(path.join(pre, 'MacOS', 'Guard and Guide'), '#!/bin/bash\nexit 0\n');
  fs.writeFileSync(path.join(pre, 'Info.plist'), '<plist/>\n');
  // On a Mac the installer looks at the app's signature.
  if (process.platform === 'darwin') assert.equal(spawnSync('/usr/bin/codesign', ['--force', '--deep', '--sign', '-', path.dirname(pre)]).status, 0);
  const data = path.join(dir, 'Support', 'Guard and Guide');
  const env = { QAC_APPS_DIR: path.join(dir, 'Applications'), QAC_AGENTS_DIR: path.join(dir, 'LaunchAgents'), QAC_DATA_DIR: data, QAC_NO_GUI: '1' };
  const run = (script, args) => spawnSync('bash', [path.join(src, 'qac', 'install', script)].concat(args || []),
    { encoding: 'utf8', timeout: 60000, env: Object.assign({}, process.env, env) });
  return { dir, src, data, env, helper: path.join(data, 'QAC helper.json'), top: path.join(dir, 'QAC helper.json'), inFolder: path.join(src, 'QAC helper.json'),
    install: () => run('install-qac-mac.sh'), uninstall: (args) => run('uninstall-qac-mac.sh', args) };
}
const done = (m) => fs.rmSync(m.dir, { recursive: true, force: true });
const GOOD = '{ "name": "Alex Example", "contact": "alex@example.com" }\n';

test('Mac installer: an install over an earlier version removes the "QAC helper.json" it left in the data folder', { skip }, () => {
  const m = sandbox();
  try {
    let r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    fs.writeFileSync(path.join(m.data, 'checks', 'keep.txt'), 'kept');
    fs.writeFileSync(m.helper, GOOD);                       // as an earlier version left it
    r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.helper), 'the old helper file is removed');
    assert.doesNotMatch(r.stdout + r.stderr, /Alex|example\.com/, 'its contents are never printed');
    assert.equal(fs.readFileSync(path.join(m.data, 'checks', 'keep.txt'), 'utf8'), 'kept', 'the past checks stay');
    assert.ok(fs.existsSync(path.join(m.data, 'settings.json')), 'the settings stay');

    // A link of that name goes, and what it pointed at is left alone.
    if (!onWindows) {
      const elsewhere = path.join(m.dir, 'elsewhere.json');
      fs.writeFileSync(elsewhere, GOOD);
      fs.symlinkSync(elsewhere, m.helper);
      assert.equal(m.install().status, 0);
      assert.throws(() => fs.lstatSync(m.helper), /ENOENT/, 'the link is removed');
      assert.equal(fs.readFileSync(elsewhere, 'utf8'), GOOD, 'its target is untouched');
    }
    // Something of that name that cannot be removed this way (a folder) never stops the install.
    fs.mkdirSync(m.helper);
    r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
  } finally { done(m); }
});

test('Mac installer: a "QAC helper.json" beside the installer, or in the folder above it, is never copied', { skip }, () => {
  const m = sandbox();
  try {
    fs.writeFileSync(m.top, GOOD);
    fs.writeFileSync(m.inFolder, GOOD);
    const r = m.install();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.helper), 'nothing is copied into the data folder');
    assert.doesNotMatch(r.stdout + r.stderr, /Alex|example\.com/, 'never printed');
    assert.equal(fs.readFileSync(m.top, 'utf8'), GOOD, 'the file above is left as it is');
    assert.equal(fs.readFileSync(m.inFolder, 'utf8'), GOOD, 'the file beside it is left as it is');
    assert.deepEqual(fs.readdirSync(m.data).filter((n) => n.startsWith('.')), [], 'no temporary leftovers');
  } finally { done(m); }
});

test('Mac uninstaller still removes a "QAC helper.json", also when keeping the past checks', { skip }, () => {
  const m = sandbox();
  try {
    assert.equal(m.install().status, 0);
    fs.writeFileSync(m.helper, GOOD);
    fs.mkdirSync(path.join(m.data, 'checks', '2026-12-01 100000'), { recursive: true });
    fs.writeFileSync(path.join(m.data, 'checks', '2026-12-01 100000', 'scan.json'), '{}');
    let r = spawnSync('bash', [path.join(m.data, 'uninstall-qac-mac.sh'), '--quiet', '--keep-checks'],
      { encoding: 'utf8', timeout: 60000, env: Object.assign({}, process.env, { QAC_APPS_DIR: m.env.QAC_APPS_DIR, QAC_AGENTS_DIR: m.env.QAC_AGENTS_DIR, QAC_DATA_DIR: m.data }) });
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.helper), 'removed');
    assert.ok(fs.existsSync(path.join(m.data, 'checks', '2026-12-01 100000', 'scan.json')), 'past checks kept');
    assert.equal(m.install().status, 0);
    fs.writeFileSync(m.helper, GOOD);
    r = m.uninstall(['--quiet']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.data), 'everything removed');
  } finally { done(m); }
});

test('Mac installer source: no helper file is read from beside the installer; the old one is removed quietly', () => {
  const sh = fs.readFileSync(path.join(INSTALL, 'install-qac-mac.sh'), 'utf8');
  assert.doesNotMatch(sh, /helper_ok|\$FROM|"\$\(dirname "\$FROM"\)/, 'nothing looks for a helper file beside the installer');
  assert.equal((sh.match(/QAC helper\.json/g) || []).length, 1, 'the file is named once: where it is removed');
  assert.match(sh, /\nrm -f "\$DATA\/QAC helper\.json" > \/dev\/null 2>&1 \|\| true\n/);
  const un = fs.readFileSync(path.join(INSTALL, 'uninstall-qac-mac.sh'), 'utf8');
  // each data folder (the current one, then any under an earlier name) in turn
  assert.match(un, /DATAS=\("\$DATA"\)[\s\S]*for D in "\$\{DATAS\[@\]\}"; do/);
  assert.match(un, /rm -f "\$D\/settings\.json" "\$D\/lessons-progress\.json" "\$D\/contact\.json" "\$D\/uninstall-qac-mac\.sh" "\$D\/QAC helper\.json"/);
});
