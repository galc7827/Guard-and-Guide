'use strict';
// QAC installers (apps/install, apps/brand, tools/qac-installer, tools/qac-build): the icon, the
// Windows installer exe and its scripts (install, upgrade, uninstall into test folders), the Mac
// installer app and scripts (run with bash and a stand-in prebuilt app), and the stick folders.
// Nothing here touches the real Program Files, ProgramData, Start menu, Apps & features, Task
// Scheduler, /Applications or LaunchAgents: every test moves them with the QAC_* variables.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const INSTALL = path.join(ROOT, 'apps', 'install');
const BRAND = path.join(ROOT, 'apps', 'brand');
const onWindows = process.platform === 'win32';
// The kit's version (VERSION): both apps and their installers carry it.
const KIT_VERSION = fs.readFileSync(path.join(ROOT, 'VERSION'), 'utf8').trim();
const KV = KIT_VERSION.split('.').map(Number);
const KV_RX = KIT_VERSION.replace(/\./g, '\\.');
const psRaw = (cmd) => spawnSync('powershell.exe', ['-NoProfile', '-Command', cmd], { encoding: 'utf8', timeout: 60000 });
const isAdmin = onWindows && psRaw('([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)').stdout.trim() === 'True';
// An elevated installer ignores every QAC_* test override (on purpose), so these tests would touch
// the real Program Files: they run only in a session that is not elevated.
const winOnly = (!onWindows && 'Windows only') || (isAdmin && 'not in an elevated session: the installer ignores the test overrides there');
const bashOk = (() => { try { return spawnSync('bash', ['-c', 'exit 0']).status === 0; } catch (e) { return false; } })();
const bashOnly = !bashOk && 'needs bash';

const read = (p) => fs.readFileSync(p);
const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');
const tmpdir = (n) => fs.mkdtempSync(path.join(os.tmpdir(), n + '-'));
const rm = (d) => fs.rmSync(d, { recursive: true, force: true });
const ps = (args, env, extra) => spawnSync('powershell.exe', ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass'].concat(args),
  Object.assign({ encoding: 'utf8', timeout: 240000, env: Object.assign({}, process.env, env) }, extra));
const psCmd = (cmd, env) => ps(['-Command', cmd], env);

// ---- Icon ---------------------------------------------------------------------------------------

test('the icon: qac.ico has 16 to 256 px frames, qac-256.png is 256 px, QAC.icns is a Mac icon', () => {
  const ico = read(path.join(BRAND, 'qac.ico'));
  assert.equal(ico.readUInt16LE(0), 0);
  assert.equal(ico.readUInt16LE(2), 1);
  const n = ico.readUInt16LE(4);
  const sizes = [];
  for (let i = 0; i < n; i++) {
    const e = 6 + 16 * i;
    sizes.push(ico[e] === 0 ? 256 : ico[e]);
    const len = ico.readUInt32LE(e + 8), off = ico.readUInt32LE(e + 12);
    assert.equal(ico.slice(off, off + 8).toString('hex'), '89504e470d0a1a0a', 'a PNG frame');
    assert.equal(ico.readUInt32BE(off + 16), sizes[i], 'frame width');
    assert.ok(off + len <= ico.length);
  }
  for (const s of [16, 24, 32, 48, 64, 128, 256]) assert.ok(sizes.includes(s), s + ' px frame');
  const png = read(path.join(BRAND, 'qac-256.png'));
  assert.equal(png.slice(1, 4).toString(), 'PNG');
  assert.equal(png.readUInt32BE(16), 256);
  assert.equal(png.readUInt32BE(20), 256);
  const icns = read(path.join(BRAND, 'QAC.icns'));
  assert.equal(icns.slice(0, 4).toString(), 'icns');
  assert.equal(icns.readUInt32BE(4), icns.length);
  assert.ok(icns.length > 20000, 'has the large sizes');
  assert.ok(fs.existsSync(path.join(BRAND, 'make-icon.ps1')), 'the script that redraws it is kept');
});

// ---- Windows files --------------------------------------------------------------------------------

test('Windows install scripts are plain ASCII (Windows PowerShell reads files without a BOM as ANSI)', () => {
  const files = [
    ...fs.readdirSync(INSTALL).filter((f) => f.endsWith('.ps1')).map((f) => path.join(INSTALL, f)),
    path.join(ROOT, 'tools', 'qac-installer', 'build.ps1'), path.join(ROOT, 'tools', 'qac-build', 'build.ps1'), path.join(BRAND, 'make-icon.ps1'),
    path.join(ROOT, 'tools', 'qac-installer', 'Installer.cs'), path.join(ROOT, 'tools', 'qac-build', 'make-stick.ps1'),
  ];
  assert.ok(files.length >= 7);
  for (const f of files) assert.ok(!read(f).some((x) => x > 127), path.basename(f) + ' has non-ASCII bytes');
});

test('the built installer matches its source: after a change, run tools/qac-installer/build.ps1', () => {
  const lines = read(path.join(ROOT, 'tools', 'qac-installer', 'built.sha256')).toString().trim().split(/\r?\n/);
  const files = lines.map((l) => l.slice(66));
  assert.deepEqual(files.slice(0, 3), ['tools/qac-installer/Installer.cs', 'tools/qac-installer/app.manifest', 'apps/brand/qac.ico']);
  assert.equal(files[files.length - 1], 'apps/install/Install QAC Computer Guardian.exe');
  assert.ok(files.length >= 30, 'every file built into the installer is listed');
  for (const l of lines) {
    const file = l.slice(66);
    let b = read(path.join(ROOT, file));
    if (/\.(cs|manifest|ps1|json)$/.test(file)) b = Buffer.from(b.filter((x) => x !== 13));
    assert.equal(sha(b), l.slice(0, 64), file + ' changed: run tools/qac-installer/build.ps1');
  }
});

test('the installer exe asks for permission, shows no console, and starts the install script hidden', () => {
  const cs = read(path.join(ROOT, 'tools', 'qac-installer', 'Installer.cs')).toString();
  assert.match(cs, /up\.Verb = "runas"/);
  assert.match(cs, /psi\.UseShellExecute = false;\s*psi\.CreateNoWindow = true;/);
  assert.match(cs, /Install-QacWindows\.ps1/);
  assert.match(cs, /Uninstall-QacWindows\.ps1/);
  assert.match(cs, /-STA/);
  assert.match(read(path.join(ROOT, 'tools', 'qac-installer', 'app.manifest')).toString(), /level="asInvoker"/);
  const exe = read(path.join(INSTALL, 'Install QAC Computer Guardian.exe'));
  assert.equal(exe.slice(0, 2).toString(), 'MZ');
  const pe = exe.readUInt32LE(0x3c);
  assert.equal(exe.readUInt16LE(pe + 24 + 68), 2, 'Windows GUI subsystem: no console window');
  assert.ok(exe.includes(Buffer.from('QAC Computer Guardian setup', 'utf16le')), 'the name Windows shows in the permission prompt');
  assert.ok(exe.includes(Buffer.from('--uninstall', 'utf16le')));
});

// ---- Windows: stick folders, install, upgrade, uninstall in test folders ---------------------------------

const BUILD = path.join(ROOT, 'tools', 'qac-build', 'build.ps1');
const PAYLOAD = path.join(ROOT, 'tools', 'qac-build', 'windows-payload.ps1');
let stickCache = null;
// A built stick (out), with the files the Windows installer exe unpacks in a folder on it (win), so
// the helper file and the Windows 11 files are one folder up from them, as they are from the exe.
function stick() {
  if (stickCache) return stickCache;
  const out = tmpdir('qac-stick');
  const r = ps(['-File', BUILD, '-Out', out, '-AllowMissingApp']);
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const win = path.join(out, 'unpacked');
  const p = ps(['-File', PAYLOAD, '-Out', win]);
  assert.equal(p.status, 0, p.stdout + p.stderr);
  // The exe puts a copy of itself there too: the installer installs it as the uninstaller.
  fs.copyFileSync(path.join(INSTALL, 'Install QAC Computer Guardian.exe'), path.join(win, 'Install QAC Computer Guardian.exe'));
  stickCache = { out, win, mac: path.join(out, 'QAC Guardian'), log: r.stdout };
  return stickCache;
}
test.after(() => { if (stickCache) rm(stickCache.out); });

test('the build puts the two installers in the stick\'s QAC Guardian folder, each one whole, with nothing beside them', { skip: !onWindows && 'Windows only' }, () => {
  const s = stick();
  assert.match(s.log, /every copy matches its source/);
  const has = (base, rels) => { for (const r of rels) assert.ok(fs.existsSync(path.join(base, r)), 'missing ' + r); };
  assert.deepEqual(fs.readdirSync(s.mac).sort(), ['Install QAC Computer Guardian.exe', 'Install QAC Mac Guardian.app']);
  assert.equal(sha(read(path.join(s.mac, 'Install QAC Computer Guardian.exe'))), sha(read(path.join(INSTALL, 'Install QAC Computer Guardian.exe'))));
  // The Mac installer app holds its scripts and the prebuilt app, so it can be copied on its own.
  const macApp = path.join(s.mac, 'Install QAC Mac Guardian.app');
  has(macApp, ['Contents/MacOS/Install QAC Mac Guardian', 'Contents/Info.plist', 'Contents/Resources/AppIcon.icns',
    'Contents/Resources/qac/install/install-qac-mac.sh', 'Contents/Resources/qac/install/uninstall-qac-mac.sh']);
  if (fs.existsSync(path.join(ROOT, 'apps', 'mac', 'bin', 'QAC Mac Guardian.app'))) has(macApp, ['Contents/Resources/qac/mac/bin/QAC Mac Guardian.app/Contents/Info.plist']);
  assert.ok(!fs.existsSync(path.join(macApp, 'Contents', 'Resources', 'qac', 'mac', 'src')), 'the prebuilt app holds what it needs: nothing is built on the Mac');
  // What the Windows installer exe carries and unpacks (windows-payload.ps1).
  has(s.win, ['QAC Computer Guardian.exe', 'qac.ico', 'collect/Assess-Windows.ps1', 'collect/WindowParts.ps1',
    'collect/Update-Windows.ps1', 'collect/UpdateCore.ps1', 'collect/UpdateWindow.ps1', 'collect/rules.json', 'collect/update/windows_update.ps1',
    'qac/shared/kb.json', 'qac/shared/password.json', 'qac/shared/lessons.json', 'qac/windows/QacApp.ps1', 'qac/windows/QacAiPage.ps1', 'qac/install/Install-QacWindows.ps1', 'qac/install/Uninstall-QacWindows.ps1', 'qac/install/QacInstallCommon.ps1']);
  for (const gone of ['app', 'lib', 'WebView2', 'qac/windows/bin', 'collect/StartWindow.ps1', 'qac/install/install-qac-mac.sh']) assert.ok(!fs.existsSync(path.join(s.win, gone)), gone + ' is not installed on Windows');
  assert.equal(sha(read(path.join(s.win, 'qac.ico'))), sha(read(path.join(BRAND, 'qac.ico'))));
  // The "Need a hand?" file is the owner's own: the build never makes or copies it.
  for (const d of [s.out, s.win, s.mac]) assert.ok(!fs.existsSync(path.join(d, 'QAC helper.json')), 'the build made a helper file in ' + d);
  for (const f of [BUILD, PAYLOAD]) assert.doesNotMatch(read(f).toString(), /helper/i);
  assert.ok(!fs.existsSync(path.join(ROOT, 'QAC helper.json')), 'no helper file in the repository');
});

test('the Windows installer exe carries every file it installs', () => {
  const exe = read(path.join(INSTALL, 'Install QAC Computer Guardian.exe'));
  for (const r of ['QAC Computer Guardian.exe', 'qac.ico', 'collect/Assess-Windows.ps1', 'collect/update/windows_update.ps1', 'qac/shared/kb.json', 'qac/shared/password.json',
    'qac/shared/lessons.json', 'qac/windows/QacApp.ps1', 'qac/install/Install-QacWindows.ps1', 'qac/install/QacInstallCommon.ps1', 'qac/install/Uninstall-QacWindows.ps1']) {
    assert.ok(exe.includes(Buffer.from('payload/' + r)), 'not inside the installer: ' + r);
  }
  assert.ok(!exe.includes(Buffer.from('payload/qac/install/install-qac-mac.sh')));
  // Each built-in file is listed in built.sha256, so a changed one means the exe must be built again.
  const listed = read(path.join(ROOT, 'tools', 'qac-installer', 'built.sha256')).toString();
  for (const f of ['apps/windows/QacApp.ps1', 'apps/core/collect/Assess-Windows.ps1', 'apps/install/Install-QacWindows.ps1', 'apps/shared/kb.json', 'apps/windows/bin/QAC Computer Guardian.exe']) {
    assert.match(listed, new RegExp('  ' + f.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\r?\\n'), f + ' is not in built.sha256');
  }
});

test('the build leaves files it does not make (such as a note) alone and replaces old ones', { skip: winOnly }, () => {
  const s = stick();
  const out = tmpdir('qac-stick2');
  try {
    const q = path.join(out, 'QAC Guardian');
    fs.mkdirSync(path.join(q, 'app'), { recursive: true });
    fs.writeFileSync(path.join(q, 'note.txt'), 'stand-in');
    fs.writeFileSync(path.join(q, 'app', 'old-file.js'), 'old');
    // What 1.9.0 kept beside the installers: gone, now that each installer is whole.
    fs.mkdirSync(path.join(q, 'qac', 'shared'), { recursive: true });
    fs.mkdirSync(path.join(q, 'collect'), { recursive: true });
    for (const f of ['qac/shared/kb.json', 'collect/Assess-Windows.ps1', 'qac.ico', 'QAC Computer Guardian.exe']) fs.writeFileSync(path.join(q, f), 'old');
    // The owner's "Need a hand?" file, at the top of the stick and in the app's folder: theirs, left alone.
    fs.writeFileSync(path.join(out, 'QAC helper.json'), '{"name":"Alex Example","contact":"alex@example.com"}');
    fs.writeFileSync(path.join(q, 'QAC helper.json'), '{"name":"Sam","contact":"sam@example.com"}');
    const r = ps(['-File', BUILD, '-Out', out, '-AllowMissingApp']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(path.join(q, 'note.txt'), 'utf8'), 'stand-in');
    assert.equal(fs.readFileSync(path.join(out, 'QAC helper.json'), 'utf8'), '{"name":"Alex Example","contact":"alex@example.com"}');
    assert.equal(fs.readFileSync(path.join(q, 'QAC helper.json'), 'utf8'), '{"name":"Sam","contact":"sam@example.com"}');
    assert.deepEqual(fs.readdirSync(q).sort(), ['Install QAC Computer Guardian.exe', 'Install QAC Mac Guardian.app', 'QAC helper.json', 'note.txt']);
    // -Apps: only that installer; the other one goes, the note and the helper stay.
    const r2 = ps(['-File', BUILD, '-Out', out, '-Apps', 'Mac', '-AllowMissingApp']);
    assert.equal(r2.status, 0, r2.stdout + r2.stderr);
    assert.deepEqual(fs.readdirSync(q).sort(), ['Install QAC Mac Guardian.app', 'QAC helper.json', 'note.txt']);
    const r3 = ps(['-File', BUILD, '-Out', out, '-Apps', 'Windows', '-AllowMissingApp']);
    assert.equal(r3.status, 0, r3.stdout + r3.stderr);
    assert.deepEqual(fs.readdirSync(q).sort(), ['Install QAC Computer Guardian.exe', 'QAC helper.json', 'note.txt']);
    assert.ok(s);
  } finally { rm(out); }
});

// ---- The whole stick (make-stick.ps1) ---------------------------------------------------------------

const MAKE_STICK = path.join(ROOT, 'tools', 'qac-build', 'make-stick.ps1');
const hiddenMap = (dir) => {
  const r = psCmd("Get-ChildItem -Force -LiteralPath '" + dir.replace(/'/g, "''") + "' | ForEach-Object { $_.Name + '|' + [int][bool]($_.Attributes -band [IO.FileAttributes]::Hidden) }");
  assert.equal(r.status, 0, r.stderr);
  const m = {};
  for (const l of r.stdout.split(/\r?\n/).filter(Boolean)) { const [n, h] = l.split('|'); m[n] = h === '1'; }
  return m;
};
const shownIn = (m) => Object.keys(m).filter((n) => !m[n]).sort();

test('make-stick: the stick shows only what a person uses, hides the rest, removes old extras and leaves the owner\'s files alone', { skip: !onWindows && 'Windows only', timeout: 240000 }, () => {
  const out = tmpdir('qac-make-stick');
  try {
    const visit = path.join(out, 'Check-Ups', "Pat's laptop - X1");
    fs.mkdirSync(visit, { recursive: true });
    fs.writeFileSync(path.join(visit, 'before.json'), '{"x":1}');
    fs.writeFileSync(path.join(out, 'QAC helper.json'), '{"name":"Pat Smith","contact":"pat@example.com"}');
    fs.mkdirSync(path.join(out, 'tools'));
    fs.writeFileSync(path.join(out, 'tools', 'old.js'), 'old');
    fs.writeFileSync(path.join(out, 'README.md'), 'old');
    fs.writeFileSync(path.join(out, 'Start Check-Up (Windows).cmd'), 'old');
    // The layout before 1.8.0: the start apps at the top, the installers in their own folders.
    fs.writeFileSync(path.join(out, 'Start Check-Up (Windows).exe'), 'old');
    fs.mkdirSync(path.join(out, 'Start Check-Up (Mac).app', 'Contents'), { recursive: true });
    fs.mkdirSync(path.join(out, 'QAC Computer Updater', 'qac'), { recursive: true });
    fs.writeFileSync(path.join(out, 'QAC Computer Updater', 'Install QAC Computer Updater.exe'), 'old');
    fs.mkdirSync(path.join(out, 'QAC Mac Updater', 'qac'), { recursive: true });
    // The layout before 2.0.0: the installers, with their old names, in "QAC Updater".
    fs.mkdirSync(path.join(out, 'QAC Updater', 'Install QAC Mac Updater.app', 'Contents'), { recursive: true });
    fs.writeFileSync(path.join(out, 'QAC Updater', 'Install QAC Computer Updater.exe'), 'old');
    // The 1.8.0 layout: Start Check-Up and the installer side by side in "Windows" and "Mac".
    // What 1.8.0 put there goes, and so does each folder, unless something else is in it.
    fs.mkdirSync(path.join(out, 'Windows', 'qac', 'shared'), { recursive: true });
    for (const f of ['Start Check-Up.exe', 'Install QAC Computer Updater.exe', '.DS_Store', '._qac']) fs.writeFileSync(path.join(out, 'Windows', f), 'old');
    fs.mkdirSync(path.join(out, 'Mac', 'Start Check-Up.app', 'Contents'), { recursive: true });
    fs.mkdirSync(path.join(out, 'Mac', 'qac', 'install'), { recursive: true });
    fs.writeFileSync(path.join(out, 'Mac', 'my notes.txt'), 'mine');
    fs.mkdirSync(path.join(out, 'app'));
    fs.writeFileSync(path.join(out, 'app', 'stale.js'), 'old');
    fs.mkdirSync(path.join(out, 'Windows 11', 'Win11', 'sources'), { recursive: true });
    fs.writeFileSync(path.join(out, 'Windows 11', 'Win11', 'setup.exe'), 'stand-in');
    const r = ps(['-File', MAKE_STICK, '-Out', out, '-AllowMissingApp']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const top = hiddenMap(out);
    assert.deepEqual(shownIn(top), ['Check-Up Reports.html', 'Check-Ups', 'Computer Check-Up', 'Mac', 'QAC Guardian', 'Read Me First.txt']);
    for (const h of ['app', 'collect', 'Windows 11', 'QAC helper.json']) assert.equal(top[h], true, h + ' is hidden');
    for (const gone of ['tools', 'README.md', 'Start Check-Up (Windows).cmd', 'Start Check-Up (Windows).exe', 'Start Check-Up (Mac).app', 'QAC Computer Updater', 'QAC Mac Updater', 'QAC Updater', 'Windows']) assert.ok(!(gone in top), gone + ' is removed');
    assert.deepEqual(fs.readdirSync(path.join(out, 'Mac')), ['my notes.txt'], 'a folder with something else in it stays, with only that');
    assert.match(r.stdout + r.stderr, /Kept the Mac folder: it has other things in it \(my notes\.txt\)/);
    // The check-up apps in one folder, the QAC installers in another.
    assert.deepEqual(Object.keys(hiddenMap(path.join(out, 'Computer Check-Up'))).sort(), ['Start Check-Up (Mac).app', 'Start Check-Up (Windows).exe']);
    assert.deepEqual(shownIn(hiddenMap(path.join(out, 'Computer Check-Up'))), ['Start Check-Up (Mac).app', 'Start Check-Up (Windows).exe']);
    assert.deepEqual(shownIn(hiddenMap(path.join(out, 'QAC Guardian'))), ['Install QAC Computer Guardian.exe', 'Install QAC Mac Guardian.app']);
    assert.deepEqual(shownIn(hiddenMap(path.join(out, 'Windows 11'))), ['README.txt', 'Win11'], 'only the folder itself is hidden');
    // The owner's files stay as they were; the kit's own folders are replaced whole.
    assert.equal(fs.readFileSync(path.join(visit, 'before.json'), 'utf8'), '{"x":1}');
    assert.equal(fs.readFileSync(path.join(out, 'QAC helper.json'), 'utf8'), '{"name":"Pat Smith","contact":"pat@example.com"}');
    assert.equal(fs.readFileSync(path.join(out, 'Windows 11', 'Win11', 'setup.exe'), 'utf8'), 'stand-in');
    assert.ok(!fs.existsSync(path.join(out, 'app', 'stale.js')));
    // The repository's kit folder is laid out as the stick is.
    for (const f of ['Computer Check-Up/Start Check-Up (Windows).exe', 'Check-Up Reports.html', 'app/engine.js', 'collect/assess-mac.sh',
      'Computer Check-Up/Start Check-Up (Mac).app/Contents/MacOS/Start Check-Up', 'Windows 11/README.txt']) {
      assert.equal(sha(read(path.join(out, f))), sha(read(path.join(ROOT, 'kit', f))), f);
    }
    const guide = read(path.join(out, 'Read Me First.txt'));
    assert.ok(!guide.some((x) => x > 127));
    assert.match(guide.toString(), /"Computer Check-Up" folder[\s\S]*"Start Check-Up \(Windows\)"[\s\S]*"Start Check-Up \(Mac\)"[\s\S]*Check-Up Reports[\s\S]*"QAC Guardian" folder[\s\S]*Install QAC Computer Guardian[\s\S]*Install QAC Mac Guardian/);
    assert.match(guide.toString(), /\r\n/, 'Windows line endings, for old Notepad');
    assert.equal(top['.qac-stick'], true, 'the kind of stick is kept in a hidden file');
    assert.equal(fs.readFileSync(path.join(out, '.qac-stick'), 'utf8'), 'for=Me\r\nversion=' + KIT_VERSION + '\r\n');
    assert.match(guide.toString(), new RegExp('Version ' + KV_RX + '\\r\\n$'), 'the guide says which version made the stick');
    // Without the Windows 11 files the folder stays in sight, so they can be put in it; running again is fine.
    rm(path.join(out, 'Windows 11', 'Win11'));
    const r2 = ps(['-File', MAKE_STICK, '-Out', out, '-AllowMissingApp']);
    assert.equal(r2.status, 0, r2.stdout + r2.stderr);
    assert.equal(hiddenMap(out)['Windows 11'], false);
    assert.equal(fs.readFileSync(path.join(visit, 'before.json'), 'utf8'), '{"x":1}');
  } finally { rm(out); }
});

test('make-stick: refuses a folder that is not a check-up stick and changes nothing in it', { skip: !onWindows && 'Windows only' }, () => {
  const out = tmpdir('qac-not-stick');
  try {
    fs.writeFileSync(path.join(out, 'README.md'), 'mine');
    fs.mkdirSync(path.join(out, 'tools'));
    const r = ps(['-File', MAKE_STICK, '-Out', out]);
    assert.notEqual(r.status, 0);
    assert.match(r.stdout + r.stderr, /does not look like a check-up stick/);
    assert.deepEqual(fs.readdirSync(out).sort(), ['README.md', 'tools']);
    assert.equal(fs.readFileSync(path.join(out, 'README.md'), 'utf8'), 'mine');
  } finally { rm(out); }
});

test('make-stick: a helper file in an older stick\'s installer folder moves to the top; a different one at the top stops it before any change', { skip: !onWindows && 'Windows only', timeout: 240000 }, () => {
  const out = tmpdir('qac-old-helper');
  const out2 = tmpdir('qac-old-helper2');
  const helper = '{"name":"Pat Smith","contact":"555-0100"}';
  try {
    fs.mkdirSync(path.join(out, 'Check-Ups'));
    fs.mkdirSync(path.join(out, 'QAC Mac Updater'));
    fs.writeFileSync(path.join(out, 'QAC Mac Updater', 'QAC helper.json'), helper);
    fs.mkdirSync(path.join(out, 'Windows'));                                // 1.8.0
    fs.writeFileSync(path.join(out, 'Windows', 'QAC helper.json'), helper);
    const r = ps(['-File', MAKE_STICK, '-Out', out, '-AllowMissingApp']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(path.join(out, 'QAC helper.json'), 'utf8'), helper);
    assert.ok(!fs.existsSync(path.join(out, 'QAC Mac Updater')) && !fs.existsSync(path.join(out, 'Windows')), 'the old folders are gone');
    // A different one at the top: refused, and nothing on the stick changed.
    fs.mkdirSync(path.join(out2, 'Check-Ups'));
    fs.mkdirSync(path.join(out2, 'QAC Computer Updater'));
    fs.writeFileSync(path.join(out2, 'QAC Computer Updater', 'QAC helper.json'), helper);
    fs.writeFileSync(path.join(out2, 'QAC helper.json'), '{"name":"Sam Lee","contact":"555-0199"}');
    const r2 = ps(['-File', MAKE_STICK, '-Out', out2, '-AllowMissingApp']);
    assert.notEqual(r2.status, 0);
    assert.match(r2.stdout + r2.stderr, /is not the same as/);
    assert.deepEqual(fs.readdirSync(out2).sort(), ['Check-Ups', 'QAC Computer Updater', 'QAC helper.json']);
    assert.equal(fs.readFileSync(path.join(out2, 'QAC Computer Updater', 'QAC helper.json'), 'utf8'), helper);
  } finally { rm(out); rm(out2); }
});

// Your own stick, as a source for the others: check-ups of three people, your helper file and the
// Windows 11 files. Owner names are matched by every name saved with a computer.
function ownStick() {
  const src = tmpdir('qac-own-stick');
  const kase = (folder, ownerTxt, visits) => {
    const c = path.join(src, 'Check-Ups', folder);
    fs.mkdirSync(c, { recursive: true });
    if (ownerTxt !== null) fs.writeFileSync(path.join(c, 'owner.txt'), 'owner=' + ownerTxt + '\nnickname=\n');
    visits.forEach((o, i) => {
      const v = path.join(c, '2026-12-0' + (i + 1) + ' 1000');
      fs.mkdirSync(v);
      fs.writeFileSync(path.join(v, 'summary.json'), JSON.stringify({ id: folder + '/2026-12-0' + (i + 1) + ' 1000', owner: o, name: folder }) + '\n');
      fs.writeFileSync(path.join(v, 'before.json'), '{"owner":' + JSON.stringify(o) + '}');
    });
  };
  kase("Pat's laptop - X1", 'Pat Smith', ['Pat Smith', null]);
  kase("Pat's iMac - Y2", null, ['  pat   SMITH ']);
  kase("Sam's PC - Z3", 'Sam Lee', ['Sam Lee']);
  kase('Sold on - W4', 'Pat Smith', ['Sam Lee', 'Pat Smith']);
  kase('No name - V5', null, [null]);
  fs.writeFileSync(path.join(src, 'Check-Ups', 'index.js'), 'window.CHECKUP_INDEX = [];\n');
  fs.writeFileSync(path.join(src, 'QAC helper.json'), '{ "name": "Alex Example", "contact": "alex@example.com" }');
  fs.mkdirSync(path.join(src, 'Windows 11', 'Win11', 'sources'), { recursive: true });
  fs.writeFileSync(path.join(src, 'Windows 11', 'Win11', 'setup.exe'), 'stand-in setup');
  fs.writeFileSync(path.join(src, 'Windows 11', 'Win11', 'sources', 'install.wim'), 'stand-in wim');
  fs.writeFileSync(path.join(src, 'Windows 11', 'README.txt'), 'note');
  return src;
}
const stickRun = (args) => ps(['-File', MAKE_STICK].concat(args, ['-AllowMissingApp']));

test('make-stick: a stick for another technician has the kit, an empty Check-Ups, their own helper and nothing of yours', { skip: !onWindows && 'Windows only', timeout: 240000 }, () => {
  const src = ownStick();
  const out = tmpdir('qac-tech-stick');
  const out2 = tmpdir('qac-tech-mac');
  try {
    const r = stickRun(['-Out', out, '-For', 'Technician', '-From', src, '-Windows11', '-HelperName', 'Sam Lee', '-HelperContact', 'sam@example.com']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const top = hiddenMap(out);
    assert.deepEqual(shownIn(top), ['Check-Up Reports.html', 'Check-Ups', 'Computer Check-Up', 'QAC Guardian', 'Read Me First.txt']);
    assert.deepEqual(fs.readdirSync(path.join(out, 'Check-Ups')), [], 'none of your check-ups');
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(out, 'QAC helper.json'), 'utf8')), { name: 'Sam Lee', contact: 'sam@example.com' }, 'their name in the apps, not yours');
    for (const h of ['app', 'collect', 'QAC helper.json', 'Windows 11', '.qac-stick']) assert.equal(top[h], true, h + ' is hidden');
    assert.equal(fs.readFileSync(path.join(out, 'Windows 11', 'Win11', 'sources', 'install.wim'), 'utf8'), 'stand-in wim');
    assert.equal(sha(read(path.join(out, 'Windows 11', 'README.txt'))), sha(read(path.join(ROOT, 'kit', 'Windows 11', 'README.txt'))));
    assert.equal(fs.readFileSync(path.join(out, '.qac-stick'), 'utf8'), 'for=Technician\r\nversion=' + KIT_VERSION + '\r\n');
    const guide = read(path.join(out, 'Read Me First.txt')).toString();
    assert.match(guide, /"Computer Check-Up" folder[\s\S]*Start Check-Up \(Windows\)[\s\S]*Start Check-Up \(Mac\)[\s\S]*Check-Up Reports[\s\S]*"QAC Guardian" folder/);
    assert.doesNotMatch(guide, /Who to ask for help/, 'their name is already set');
    // Their own check-ups stay when the stick is updated later.
    fs.mkdirSync(path.join(out, 'Check-Ups', 'Their PC - Q9'));
    fs.writeFileSync(path.join(out, 'Check-Ups', 'Their PC - Q9', 'owner.txt'), 'owner=Kim\n');
    const r2 = stickRun(['-Out', out, '-For', 'Technician']);
    assert.equal(r2.status, 0, r2.stdout + r2.stderr);
    assert.equal(fs.readFileSync(path.join(out, 'Check-Ups', 'Their PC - Q9', 'owner.txt'), 'utf8'), 'owner=Kim\n');
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(out, 'QAC helper.json'), 'utf8')).name, 'Sam Lee');
    // A Mac-only technician: only the Mac things; no name given, so the guide says where to set it.
    const r3 = stickRun(['-Out', out2, '-For', 'Technician', '-Apps', 'Mac']);
    assert.equal(r3.status, 0, r3.stdout + r3.stderr);
    const top3 = hiddenMap(out2);
    assert.deepEqual(shownIn(top3), ['Check-Up Reports.html', 'Check-Ups', 'Computer Check-Up', 'QAC Guardian', 'Read Me First.txt']);
    for (const gone of ['QAC helper.json', 'Windows 11', 'Windows']) assert.ok(!(gone in top3), gone);
    assert.deepEqual(Object.keys(hiddenMap(path.join(out2, 'Computer Check-Up'))), ['Start Check-Up (Mac).app']);
    assert.deepEqual(shownIn(hiddenMap(path.join(out2, 'QAC Guardian'))), ['Install QAC Mac Guardian.app']);
    for (const gone of ['QAC Computer Guardian.exe', 'collect', 'qac/windows']) assert.ok(!fs.existsSync(path.join(out2, 'QAC Guardian', gone)), gone);
    const g3 = read(path.join(out2, 'Read Me First.txt')).toString();
    assert.doesNotMatch(g3, /Windows/i);
    assert.match(g3, /Who to ask for help/);
    // Your own stick is never turned into one for somebody else, and a technician's never into an owner's.
    const r4 = stickRun(['-Out', src, '-For', 'Technician']);
    assert.notEqual(r4.status, 0);
    assert.match(r4.stdout + r4.stderr, /is not empty\. Use an empty stick/);
    assert.ok(!fs.existsSync(path.join(src, 'Computer Check-Up')) && !fs.existsSync(path.join(src, '.qac-stick')), 'nothing changed');
    const r5 = stickRun(['-Out', out, '-For', 'Owner']);
    assert.notEqual(r5.status, 0);
    assert.match(r5.stdout + r5.stderr, /was made for -For Technician/);
  } finally { rm(src); rm(out); rm(out2); }
});

test('make-stick: a stick for a person you help has their app, your helper, and only their own check-ups', { skip: !onWindows && 'Windows only', timeout: 240000 }, () => {
  const src = ownStick();
  const out = tmpdir('qac-owner-stick');
  const out2 = tmpdir('qac-owner-typo');
  try {
    const r = stickRun(['-Out', out, '-For', 'Owner', '-From', src, '-Owner', 'Pat Smith', '-Apps', 'Windows', '-Windows11']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const top = hiddenMap(out);
    assert.deepEqual(shownIn(top), ['Check-Up Reports.html', 'Check-Ups', 'QAC Guardian', 'Read Me First.txt']);
    for (const h of ['app', 'QAC helper.json', 'Windows 11', '.qac-stick']) assert.equal(top[h], true, h + ' is hidden');
    for (const gone of ['collect', 'Computer Check-Up', 'Windows', 'Mac']) assert.ok(!(gone in top), gone + ' is not on an owner\'s stick');
    assert.deepEqual(shownIn(hiddenMap(path.join(out, 'QAC Guardian'))), ['Install QAC Computer Guardian.exe'], 'only their installer');
    assert.equal(fs.readFileSync(path.join(out, 'QAC helper.json'), 'utf8'), '{ "name": "Alex Example", "contact": "alex@example.com" }', 'their app shows you');
    // Only Pat's computers: not Sam's, not one sold on (two owners), not one with no name.
    assert.deepEqual(fs.readdirSync(path.join(out, 'Check-Ups')).sort(), ["Pat's iMac - Y2", "Pat's laptop - X1", 'index.js']);
    const index = fs.readFileSync(path.join(out, 'Check-Ups', 'index.js'), 'utf8');
    assert.match(index, /^window\.CHECKUP_INDEX = \[/);
    const list = JSON.parse(index.replace(/^window\.CHECKUP_INDEX = /, '').replace(/;\s*$/, ''));
    assert.deepEqual(list.map((x) => x.name).sort(), ["Pat's iMac - Y2", "Pat's laptop - X1", "Pat's laptop - X1"]);
    assert.doesNotMatch(index, /Sam|Sold on|No name/);
    assert.equal(fs.readFileSync(path.join(out, 'Check-Ups', "Pat's laptop - X1", '2026-12-01 1000', 'before.json'), 'utf8'), '{"owner":"Pat Smith"}');
    assert.equal(sha(read(path.join(out, 'app', 'open-report.html'))), sha(read(path.join(ROOT, 'apps', 'core', 'app', 'open-report.html'))));
    assert.equal(fs.readFileSync(path.join(out, 'Windows 11', 'Win11', 'setup.exe'), 'utf8'), 'stand-in setup');
    assert.equal(fs.readFileSync(path.join(out, '.qac-stick'), 'utf8'), 'for=Owner\r\nversion=' + KIT_VERSION + '\r\nowner=pat smith\r\n');
    const guide = read(path.join(out, 'Read Me First.txt')).toString();
    assert.match(guide, /"QAC Guardian" folder[\s\S]*ON YOUR WINDOWS PC[\s\S]*Install QAC Computer Guardian[\s\S]*YOUR CHECK-UPS[\s\S]*Check-Up Reports/);
    assert.doesNotMatch(guide, /ON YOUR MAC|Start Check-Up/);
    assert.ok(!read(path.join(out, 'Read Me First.txt')).some((x) => x > 127));
    // The installer is whole, and finds the helper and the Windows 11 files on this stick.
    assert.equal(sha(read(path.join(out, 'QAC Guardian', 'Install QAC Computer Guardian.exe'))), sha(read(path.join(INSTALL, 'Install QAC Computer Guardian.exe'))));
    const chk = psCmd(". '" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'; $s = '" + path.join(out, 'QAC Guardian').replace(/'/g, "''") + "'; " +
      "'helper=' + (Read-QacHelper $s).name; 'win11=' + [bool](Find-QacWindows11 $s)", { QAC_W11_ANY_DRIVE: '1' });
    assert.match(chk.stdout, /helper=Alex Example/);
    assert.match(chk.stdout, /win11=True/);
    // Never another person's check-ups on it, and a name that matches nobody changes nothing.
    const r2 = stickRun(['-Out', out, '-For', 'Owner', '-From', src, '-Owner', 'Sam Lee']);
    assert.notEqual(r2.status, 0);
    assert.match(r2.stdout + r2.stderr, /made for another person's check-ups/);
    assert.ok(!fs.existsSync(path.join(out, 'Check-Ups', "Sam's PC - Z3")));
    const r3 = stickRun(['-Out', out2, '-For', 'Owner', '-From', src, '-Owner', 'Pat Smyth']);
    assert.notEqual(r3.status, 0);
    assert.match((r3.stdout + r3.stderr).replace(/\s+/g, ' '), /No saved check-ups on .* name "Pat Smyth" as the owner\. Owners there: pat smith, sam lee/);
    assert.deepEqual(fs.readdirSync(out2), [], 'nothing written');
    // Without -Owner: just the app (both kinds here), no reports page and no check-ups.
    const r4 = stickRun(['-Out', out2, '-For', 'Owner', '-From', src]);
    assert.equal(r4.status, 0, r4.stdout + r4.stderr);
    assert.deepEqual(shownIn(hiddenMap(out2)), ['QAC Guardian', 'Read Me First.txt']);
    assert.deepEqual(shownIn(hiddenMap(path.join(out2, 'QAC Guardian'))), ['Install QAC Computer Guardian.exe', 'Install QAC Mac Guardian.app']);
    assert.ok(!fs.existsSync(path.join(out2, 'Check-Ups')) && !fs.existsSync(path.join(out2, 'app')) && !fs.existsSync(path.join(out2, 'Windows 11')));
    assert.doesNotMatch(read(path.join(out2, 'Read Me First.txt')).toString(), /YOUR CHECK-UPS/);
  } finally { rm(src); rm(out); rm(out2); }
});

test('make-stick: options that do not fit the kind of stick are refused before anything is written', { skip: !onWindows && 'Windows only' }, () => {
  const out = tmpdir('qac-stick-args');
  try {
    for (const [args, msg] of [
      [['-Owner', 'Pat Smith'], /-Owner is for -For Owner/],
      [['-Apps', 'Mac'], /-Apps is for -For Technician or Owner/],
      [['-For', 'Owner', '-HelperName', 'Sam', '-HelperContact', 'x'], /are for -For Technician/],
      [['-For', 'Technician', '-HelperName', 'Sam'], /Give both -HelperName and -HelperContact/],
      [['-For', 'Technician', '-Windows11'], /Say where your things are with -From/],
      [['-For', 'Owner', '-Apps', 'Mac', '-Windows11', '-From', out], /for a stick with the Windows app/],
      [['-Windows11', '-From', ROOT], /for -For Technician or Owner/],
    ]) {
      const r = ps(['-File', MAKE_STICK, '-Out', out].concat(args));
      assert.notEqual(r.status, 0, args.join(' '));
      assert.match(r.stdout + r.stderr, msg, args.join(' '));
    }
    assert.deepEqual(fs.readdirSync(out), []);
  } finally { rm(out); }
});

// A set of test folders and the variables that point the installer at them.
function sandbox() {
  const dir = tmpdir('qac-win');
  const id = crypto.randomBytes(4).toString('hex');
  const env = {
    QAC_INSTALL_DIR: path.join(dir, 'Program Files', 'QAC Computer Guardian'),
    QAC_DATA_DIR: path.join(dir, 'ProgramData', 'QAC Computer Guardian'),
    QAC_STARTMENU_DIR: path.join(dir, 'Programs'),
    QAC_UNINSTALL_KEY: 'HKCU:\\Software\\QacTest' + id + '\\Uninstall\\QACComputerUpdater',
    QAC_TASK_PREFIX: 'QACTEST-' + id + ' ',
    QAC_NO_ELEVATE: '1',
  };
  const clean = () => {
    psCmd("Remove-Item -Recurse -Force 'HKCU:\\Software\\QacTest" + id + "' -ErrorAction SilentlyContinue; Get-ScheduledTask -TaskName 'QACTEST-" + id + "*' -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue");
    rm(dir);
  };
  return { dir, env, id, clean, install: path.join(dir, 'Program Files', 'QAC Computer Guardian'), data: path.join(dir, 'ProgramData', 'QAC Computer Guardian') };
}
const runInstall = (sb, extra, env) => ps(['-File', path.join(stick().win, 'qac', 'install', 'Install-QacWindows.ps1'), '-Unattended'].concat(extra || []), Object.assign({}, sb.env, env));

test('Windows: install lays out the files, data folder permissions, shortcut identity, uninstall entry', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /Installed\./);
    const i = sb.install;
    for (const f of ['QAC Computer Guardian.exe', 'Uninstall QAC Computer Guardian.exe', 'qac.ico', 'collect/Assess-Windows.ps1', 'collect/UpdateWindow.ps1', 'collect/rules.json',
      'collect/update/windows_update.ps1', 'qac/shared/kb.json', 'qac/shared/password.json', 'qac/shared/lessons.json', 'qac/windows/QacPassword.ps1', 'qac/windows/QacPasswordPage.ps1', 'qac/windows/QacAiPage.ps1', 'qac/install/Uninstall-QacWindows.ps1', 'qac/install/QacInstallCommon.ps1']) assert.ok(fs.existsSync(path.join(i, f)), 'missing ' + f);
    for (const gone of ['app', 'lib', 'WebView2']) assert.ok(!fs.existsSync(path.join(i, gone)), gone + ' is not part of the native app');
    assert.ok(!fs.existsSync(path.join(i, 'Windows 11')), 'no Windows 11 files unless asked');
    // The data folder: Administrators and SYSTEM full, Users read only.
    assert.ok(fs.existsSync(path.join(sb.data, 'checks')));
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8')), { reminder: true, reminderDay: 1 });
    // The data folder: Administrators and SYSTEM full control; ordinary users only list it.
    const dump = (p) => psCmd("$a = Get-Acl -LiteralPath '" + p + "'; $a.AreAccessRulesProtected; $a.Access | ForEach-Object { $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value + ' ' + $_.FileSystemRights + ' ' + $_.InheritanceFlags }").stdout.split(/\r?\n/).filter(Boolean);
    for (const [dir, inh] of [[sb.data, 'None'], [path.join(sb.data, 'checks'), 'ContainerInherit']]) {
      const acl = dump(dir);
      assert.equal(acl[0], 'True', 'does not inherit from the parent: ' + dir);
      assert.ok(acl.includes('S-1-5-32-544 FullControl ContainerInherit, ObjectInherit'), acl.join('|'));
      assert.ok(acl.includes('S-1-5-18 FullControl ContainerInherit, ObjectInherit'), acl.join('|'));
      const users = acl.filter((l) => l.startsWith('S-1-5-32-545'));
      assert.equal(users.length, 1, 'one entry for Users');
      assert.equal(users[0], 'S-1-5-32-545 ReadData, ReadAttributes, Synchronize ' + inh, 'Users may only list the folder' + (inh === 'None' ? '' : ' (and the folders made inside it, so the reminder can see a check)'));
    }
    // settings.json: Users may read it; nothing else in there is readable by them.
    const st = dump(path.join(sb.data, 'settings.json'));
    assert.equal(st[0], 'True');
    assert.ok(st.some((l) => /^S-1-5-32-545 Read, Synchronize/.test(l)), st.join('|'));
    assert.ok(!st.some((l) => /^S-1-5-32-545 .*(Write|Modify|FullControl)/.test(l)), 'Users cannot write');
    fs.writeFileSync(path.join(sb.data, 'update.json'), '{}');
    fs.mkdirSync(path.join(sb.data, 'checks', '2026-12-01 100000'));
    fs.writeFileSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json'), '{}');
    for (const secret of ['update.json', 'checks/2026-12-01 100000/scan.json']) {
      const a = dump(path.join(sb.data, ...secret.split('/')));
      assert.ok(!a.some((l) => l.startsWith('S-1-5-32-545')), secret + ' is not readable by Users: ' + a.join('|'));
    }
    // A folder made inside checks\ inherits the list-only rule for Users (names, not contents).
    const sub = dump(path.join(sb.data, 'checks', '2026-12-01 100000'));
    assert.ok(sub.some((l) => /^S-1-5-32-545 ReadData, ReadAttributes, Synchronize/.test(l)), sub.join('|'));
    assert.ok(!sub.some((l) => /^S-1-5-32-545 .*(Write|Modify|FullControl|Delete)/.test(l)));
    // Start menu shortcut with the app's identity.
    const lnk = path.join(sb.dir, 'Programs', 'QAC Computer Guardian.lnk');
    assert.ok(fs.existsSync(lnk));
    const q = psCmd(". '" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'; Get-QacShortcutAppId; $s = (New-Object -ComObject WScript.Shell).CreateShortcut('" + lnk + "'); $s.TargetPath; $s.IconLocation", sb.env).stdout.split(/\r?\n/).filter(Boolean);
    assert.equal(q[0], 'QAC.ComputerUpdater');
    assert.equal(q[1], path.join(i, 'QAC Computer Guardian.exe'));
    assert.equal(q[2], path.join(i, 'qac.ico') + ',0');
    // Apps & features entry.
    const reg = JSON.parse(psCmd("Get-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' | Select-Object DisplayName,DisplayVersion,Publisher,InstallLocation,UninstallString,NoModify,EstimatedSize | ConvertTo-Json -Compress").stdout);
    assert.equal(reg.DisplayName, 'QAC Computer Guardian');
    assert.equal(reg.DisplayVersion, KIT_VERSION);
    assert.equal(reg.UninstallString, '"' + path.join(i, 'Uninstall QAC Computer Guardian.exe') + '" --uninstall');
    assert.equal(reg.InstallLocation, i);
    assert.ok(reg.EstimatedSize > 0);
  } finally { sb.clean(); }
});

test('Windows: the reminder task XML runs the app with --reminder, monthly by default, or every day or week, not elevated, for any user', { skip: winOnly }, () => {
  const r = psCmd(". '" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'; Get-QacTaskXml 'C:\\Program Files\\A & B\\QAC Computer Guardian.exe' 40");
  const xml = r.stdout;
  assert.match(xml, /<Command>C:\\Program Files\\A &amp; B\\QAC Computer Guardian\.exe<\/Command>/);
  assert.match(xml, /<Arguments>--reminder<\/Arguments>/);
  assert.match(xml, /<ScheduleByMonth>\s*<DaysOfMonth><Day>28<\/Day><\/DaysOfMonth>/, 'the day is kept within 1-28');
  assert.match(xml, /<January \/>.*<December \/>/);
  assert.match(xml, /T10:00:00/);
  assert.match(xml, /<StartWhenAvailable>true<\/StartWhenAvailable>/, 'runs if missed');
  assert.match(xml, /<GroupId>S-1-5-32-545<\/GroupId>/, 'any signed-in user');
  assert.match(xml, /<RunLevel>LeastPrivilege<\/RunLevel>/, 'not elevated');
  const wf = psCmd("[xml]$x = @'\n" + xml + "\n'@; $x.Task.Triggers.CalendarTrigger.ScheduleByMonth.DaysOfMonth.Day");
  assert.equal(wf.stdout.trim(), '28', 'well-formed XML');
  const lib = ". '" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'; ";
  const wk = psCmd(lib + "$x = [xml](Get-QacTaskXml 'C:\\a.exe' 5 'week' 7); $t = $x.Task.Triggers.CalendarTrigger; $t.ScheduleByWeek.DaysOfWeek.FirstChild.Name + ' ' + $t.ScheduleByWeek.WeeksInterval + ' ' + [bool]$t.ScheduleByMonth");
  assert.equal(wk.stdout.trim(), 'Sunday 1 False', 'every week, on Sunday (7)');
  const dy = psCmd(lib + "$x = [xml](Get-QacTaskXml 'C:\\a.exe' 5 'day' 3); $t = $x.Task.Triggers.CalendarTrigger; $t.ScheduleByDay.DaysInterval + ' ' + [bool]$t.ScheduleByMonth + ' ' + $t.StartBoundary");
  assert.equal(dy.stdout.trim(), '1 False 2026-01-01T10:00:00', 'every day at 10:00');
  const st = psCmd(lib + "$d = Join-Path $env:TEMP ('qacset-' + [guid]::NewGuid()); [void](New-Item -ItemType Directory $d); [IO.File]::WriteAllText((Join-Path $d 'settings.json'), '{\"reminder\":true,\"reminderEvery\":\"week\",\"reminderDay\":40,\"reminderWeekday\":9}'); $s = Get-QacSettings $d; [IO.File]::WriteAllText((Join-Path $d 'settings.json'), '{\"reminder\":true,\"reminderEvery\":\"hourly\"}'); $o = Get-QacSettings $d; Remove-Item -Recurse $d; $s.reminderEvery + ' ' + $s.reminderDay + ' ' + $s.reminderWeekday + ' ' + $o.reminderEvery");
  assert.equal(st.stdout.trim(), 'week 28 7 month', 'the installer reads how often, and keeps the days in range');
});

test('Windows: upgrading in place keeps settings, past checks and the Windows 11 files, and replaces old program files', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    assert.equal(runInstall(sb).status, 0);
    fs.writeFileSync(path.join(sb.data, 'settings.json'), '{"reminder":false,"reminderDay":15}');
    fs.mkdirSync(path.join(sb.data, 'checks', '2026-12-01 100000'));
    fs.writeFileSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json'), '{"x":1}');
    fs.writeFileSync(path.join(sb.data, 'update.json'), '{"version":1,"runs":[]}');
    fs.mkdirSync(path.join(sb.install, 'Windows 11'));
    fs.writeFileSync(path.join(sb.install, 'Windows 11', 'setup.exe'), 'keep me');
    fs.mkdirSync(path.join(sb.install, 'app'));   // left by an earlier build that had one
    fs.writeFileSync(path.join(sb.install, 'app', 'old-file.js'), 'old');
    fs.writeFileSync(path.join(sb.install, 'collect', 'Assess-Windows.ps1'), 'old');
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8'), '{"reminder":false,"reminderDay":15}');
    assert.equal(fs.readFileSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json'), 'utf8'), '{"x":1}');
    assert.ok(fs.existsSync(path.join(sb.data, 'update.json')));
    assert.equal(fs.readFileSync(path.join(sb.install, 'Windows 11', 'setup.exe'), 'utf8'), 'keep me');
    assert.ok(!fs.existsSync(path.join(sb.install, 'app', 'old-file.js')));
    assert.equal(sha(read(path.join(sb.install, 'collect', 'Assess-Windows.ps1'))), sha(read(path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'))));
    assert.equal(psCmd("(Get-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "').DisplayVersion").stdout.trim(), KIT_VERSION);
  } finally { sb.clean(); }
});

test('Windows: the installer says plainly when its files are missing or the app is open', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const bad = tmpdir('qac-bad');
  try {
    fs.mkdirSync(path.join(bad, 'qac', 'install'), { recursive: true });
    for (const f of ['Install-QacWindows.ps1', 'QacInstallCommon.ps1']) fs.copyFileSync(path.join(INSTALL, f), path.join(bad, 'qac', 'install', f));
    const r = ps(['-File', path.join(bad, 'qac', 'install', 'Install-QacWindows.ps1'), '-Unattended'], sb.env);
    assert.equal(r.status, 1);
    assert.match(r.stdout, /Some of the installer's files are missing/);
    assert.ok(!fs.existsSync(sb.install), 'nothing was installed');
  } finally { rm(bad); sb.clean(); }
});

test('Windows: on Windows 10 the Windows 11 files are copied only when asked and when there is room', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const s = stick();
  const w11 = path.join(s.out, 'Windows 11');
  try {
    fs.mkdirSync(path.join(w11, 'sources'), { recursive: true });
    fs.writeFileSync(path.join(w11, 'README.txt'), 'note');
    fs.writeFileSync(path.join(w11, 'setup.exe'), 'setup');
    fs.writeFileSync(path.join(w11, 'sources', 'install.wim'), 'wim');
    // Windows 11 already: nothing to copy.
    let r = runInstall(sb, ['-CopyWindows11'], { QAC_FAKE_BUILD: '22631', QAC_W11_ANY_DRIVE: '1' });
    assert.equal(r.status, 0, r.stdout);
    assert.ok(!fs.existsSync(path.join(sb.install, 'Windows 11')));
    // Windows 10, not asked: not copied.
    r = runInstall(sb, [], { QAC_FAKE_BUILD: '19045', QAC_W11_ANY_DRIVE: '1' });
    assert.ok(!fs.existsSync(path.join(sb.install, 'Windows 11')));
    // Windows 10, no room: a plain warning.
    r = runInstall(sb, ['-CopyWindows11'], { QAC_FAKE_BUILD: '19045', QAC_FAKE_FREE_BYTES: '1000', QAC_W11_ANY_DRIVE: '1' });
    assert.equal(r.status, 0, r.stdout);
    assert.match(r.stdout, /not enough room on this computer for the Windows 11 files/);
    assert.ok(!fs.existsSync(path.join(sb.install, 'Windows 11')));
    // Windows 10, asked, room: copied (without the note), and kept by the next upgrade.
    r = runInstall(sb, ['-CopyWindows11'], { QAC_FAKE_BUILD: '19045', QAC_W11_ANY_DRIVE: '1' });
    assert.equal(r.status, 0, r.stdout);
    assert.equal(fs.readFileSync(path.join(sb.install, 'Windows 11', 'sources', 'install.wim'), 'utf8'), 'wim');
    assert.ok(fs.existsSync(path.join(sb.install, 'Windows 11', 'setup.exe')));
    assert.ok(!fs.existsSync(path.join(sb.install, 'Windows 11', 'README.txt')));
  } finally { rm(w11); sb.clean(); }
});

test('Windows: Windows 11 files on the drive Windows is on (an installer copied into Downloads) are not used, and links are never followed', { skip: winOnly, timeout: 120000 }, () => {
  const dir = tmpdir('qac-w11');
  try {
    const dl = path.join(dir, 'Downloads');
    const w11 = path.join(dl, 'Windows 11');
    fs.mkdirSync(path.join(w11, 'sources'), { recursive: true });
    fs.writeFileSync(path.join(w11, 'setup.exe'), 'setup');
    fs.writeFileSync(path.join(w11, 'sources', 'install.wim'), 'wim');
    // A junction inside the folder, to a folder with an .iso in it: neither counted nor copied.
    const far = path.join(dir, 'elsewhere');
    fs.mkdirSync(far);
    fs.writeFileSync(path.join(far, 'secret.iso'), 'not to be copied');
    assert.equal(spawnSync('cmd.exe', ['/c', 'mklink', '/J', path.join(w11, 'linked'), far]).status, 0);
    const lib = "'" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'";
    const find = (env) => psCmd('. ' + lib + "; $w = Find-QacWindows11 '" + dl.replace(/'/g, "''") + "'; if ($w) { 'found ' + $w.Bytes } else { 'none' }", env).stdout.trim();
    assert.equal(find({}), 'none', 'not from the system drive');
    assert.equal(find({ QAC_W11_ANY_DRIVE: '1' }), 'found ' + ('setup'.length + 'wim'.length), 'only the plain files count');
    const dest = path.join(dir, 'copy');
    const c = psCmd('. ' + lib + "; Copy-QacBig '" + w11.replace(/'/g, "''") + "' '" + dest.replace(/'/g, "''") + "' $null; 'copied'");
    assert.match(c.stdout, /copied/, c.stdout + c.stderr);
    assert.ok(fs.existsSync(path.join(dest, 'setup.exe')) && !fs.existsSync(path.join(dest, 'linked')));
    // The "Windows 11" folder itself a junction: not used.
    rm(w11);
    fs.mkdirSync(path.join(far, 'sources'));
    fs.writeFileSync(path.join(far, 'setup.exe'), 'setup');
    assert.equal(spawnSync('cmd.exe', ['/c', 'mklink', '/J', w11, far]).status, 0);
    assert.equal(find({ QAC_W11_ANY_DRIVE: '1' }), 'none');
  } finally { rm(dir); }
});

test('Windows: the uninstaller exe removes everything and can keep the past checks', { skip: winOnly, timeout: 240000 }, () => {
  for (const keep of [true, false]) {
    const sb = sandbox();
    try {
      assert.equal(runInstall(sb).status, 0);
      fs.mkdirSync(path.join(sb.data, 'checks', '2026-12-01 100000'));
      fs.writeFileSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json'), '{}');
      fs.writeFileSync(path.join(sb.data, 'lessons-progress.json'), '{"done":["voice"]}');
      // The way Apps & features starts it (one round without --uninstall: the file name alone means uninstall): the installed Uninstall exe, which carries on from a temporary copy.
      const exe = path.join(sb.install, 'Uninstall QAC Computer Guardian.exe');
      const run = psCmd("$p = Start-Process -FilePath '" + exe + "' -ArgumentList " + (keep ? "'-KeepChecks'" : "'--uninstall','-RemoveChecks'") + ",'-Quiet' -PassThru -Wait; $p.ExitCode; Start-Sleep 1", sb.env);
      assert.equal(run.stdout.trim().split(/\r?\n/)[0], '0', run.stdout + run.stderr);
      for (let i = 0; i < 40 && fs.existsSync(sb.install); i++) spawnSync('powershell.exe', ['-NoProfile', '-Command', 'Start-Sleep -Milliseconds 500']);
      assert.ok(!fs.existsSync(sb.install), 'program folder removed');
      assert.ok(!fs.existsSync(path.join(sb.dir, 'Programs', 'QAC Computer Guardian.lnk')), 'shortcut removed');
      assert.equal(psCmd("Test-Path -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "'").stdout.trim(), 'False', 'Apps and features entry removed');
      assert.ok(!fs.existsSync(path.join(sb.data, 'settings.json')));
      assert.ok(!fs.existsSync(path.join(sb.data, 'lessons-progress.json')), 'lesson progress goes with the settings');
      if (keep) assert.ok(fs.existsSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json')), 'past checks kept');
      else assert.ok(!fs.existsSync(sb.data), 'past checks removed too');
    } finally { sb.clean(); }
  }
});

const COMMON = "'" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'";

test('Windows: "Need a hand?": the helper file at the top of the stick is installed as a clean copy and goes with the uninstall', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const s = stick();
  const top = path.join(s.out, 'QAC helper.json');
  const dest = path.join(sb.install, 'QAC helper.json');
  try {
    // Extra fields, a right-to-left override, a bell and runs of spaces: only the two clean texts are installed.
    fs.writeFileSync(top, '{ "name": "  Alex \\u0007 \\u202eExample  ", "contact": "alex@example.com", "extra": [1, 2] }');
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.deepEqual(JSON.parse(fs.readFileSync(dest, 'utf8')), { name: 'Alex Example', contact: 'alex@example.com' });
    const u = ps(['-File', path.join(sb.install, 'qac', 'install', 'Uninstall-QacWindows.ps1'), '-RemoveChecks', '-Quiet'], sb.env);
    assert.equal(u.status, 0, u.stdout + u.stderr);
    assert.ok(!fs.existsSync(dest), 'removed with the program');
  } finally { rm(top); sb.clean(); }
});

test('Windows: "Need a hand?": a bad, huge or linked helper file is skipped quietly, and an older copy is then removed; with none on the stick the installed one stays', { skip: winOnly, timeout: 120000 }, () => {
  const dir = tmpdir('qac-helper');
  try {
    const src = path.join(dir, 'QAC Guardian');
    const inst = path.join(dir, 'inst');
    fs.mkdirSync(src); fs.mkdirSync(inst);
    const cases = [
      ['{"name":"Alex Example","contact":"alex@example.com"}', { name: 'Alex Example', contact: 'alex@example.com' }],
      [null, 'kept'],                                                 // none on the stick: the installed copy (perhaps set in Settings) stays
      ['not json', null], ['[1,2]', null], ['"text"', null],
      ['{"name":5,"contact":"x"}', null], ['{"name":"Alex"}', null], ['{"name":"","contact":"x"}', null], ['{"name":" \\u0007 ","contact":"x"}', null],
      ['{"name":"x","contact":"y","pad":"' + 'z'.repeat(4096) + '"}', null],   // 4 KB or more
      ['{"name":"' + 'A'.repeat(100) + '","contact":"' + 'b'.repeat(59) + '\\ud83d\\ude00"}', { name: 'A'.repeat(60), contact: 'b'.repeat(59) }],   // 60 characters, never half a character
      ['{"name":"Al\\ud800ex","contact":"<a href=x>&</a>"}', { name: 'Alex', contact: '<a href=x>&</a>' }],
    ];
    const script = ['. ' + COMMON, "$src = '" + src + "'; $inst = '" + inst + "'; $top = Join-Path '" + dir + "' 'QAC helper.json'", '$out = @()'];
    for (const [content] of cases) {
      script.push(content === null ? 'Remove-Item -LiteralPath $top -ErrorAction SilentlyContinue'
        : "[IO.File]::WriteAllText($top, '" + content.replace(/'/g, "''") + "', (New-Object Text.UTF8Encoding($false)))");
      script.push("$ok = Copy-QacHelper $src $inst; $d = Join-Path $inst 'QAC helper.json'; $out += , @($ok, $(if (Test-Path -LiteralPath $d) { [IO.File]::ReadAllText($d) } else { '' }))");
      script.push("[IO.File]::WriteAllText((Join-Path $inst 'QAC helper.json'), 'old')");   // an older copy before the next round
    }
    script.push('ConvertTo-Json -Compress -Depth 3 -InputObject $out');
    const r = psCmd(script.join('\n'));
    const got = JSON.parse(r.stdout);
    cases.forEach(([content, want], i) => {
      const [ok, text] = got[i];
      if (want === 'kept') { assert.equal(ok, false, 'case ' + i); assert.equal(text, 'old', 'case ' + i + ': the installed copy stays'); return; }
      assert.equal(ok, want !== null, 'case ' + i + ': ' + content);
      if (want) assert.deepEqual(JSON.parse(text), want, 'case ' + i);
      else assert.equal(text, '', 'case ' + i + ': nothing installed, the older copy removed');
    });
    // A link in place of the file is not followed.
    const target = path.join(dir, 'elsewhere.json');
    fs.writeFileSync(target, '{"name":"Linked","contact":"x"}');
    const mk = spawnSync('cmd.exe', ['/c', 'mklink', path.join(dir, 'QAC helper.json'), target], { encoding: 'utf8' });
    if (mk.status === 0) {
      const l = psCmd('. ' + COMMON + "; Copy-QacHelper '" + src + "' '" + inst + "'");
      assert.equal(l.stdout.trim(), 'False', 'a symbolic link is skipped');
    }
  } finally { rm(dir); }
});

test('Windows: a junction planted at the data folder path is not followed: the install replaces it and leaves the target alone', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const target = path.join(sb.dir, 'victim');
    fs.mkdirSync(target);
    fs.writeFileSync(path.join(target, 'precious.txt'), 'keep me');
    const before = psCmd("(Get-Acl -LiteralPath '" + target + "').Sddl").stdout.trim();
    fs.mkdirSync(path.dirname(sb.data), { recursive: true });
    const j = psCmd("New-Item -ItemType Junction -Path '" + sb.data + "' -Target '" + target + "' | Out-Null; 'ok'");
    assert.match(j.stdout, /ok/, j.stderr);
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const attrs = fs.lstatSync(sb.data);
    assert.ok(attrs.isDirectory() && !attrs.isSymbolicLink(), 'the data path is now a real folder');
    assert.ok(fs.existsSync(path.join(sb.data, 'checks')) && fs.existsSync(path.join(sb.data, 'settings.json')));
    assert.equal(fs.readFileSync(path.join(target, 'precious.txt'), 'utf8'), 'keep me');
    assert.deepEqual(fs.readdirSync(target), ['precious.txt'], 'nothing was put in the target');
    assert.equal(psCmd("(Get-Acl -LiteralPath '" + target + "').Sddl").stdout.trim(), before, 'the target permissions are untouched');
    // Uninstalling with a junction inside the data folder does not delete what the junction points to.
    const jin = path.join(sb.data, 'checks', 'link');
    assert.match(psCmd("New-Item -ItemType Junction -Path '" + jin + "' -Target '" + target + "' | Out-Null; 'ok'").stdout, /ok/);
    const u = ps(['-File', path.join(sb.install, 'qac', 'install', 'Uninstall-QacWindows.ps1'), '-RemoveChecks', '-Quiet'], sb.env);
    assert.equal(u.status, 0, u.stdout + u.stderr);
    assert.ok(!fs.existsSync(sb.data), 'data folder removed');
    assert.equal(fs.readFileSync(path.join(target, 'precious.txt'), 'utf8'), 'keep me', 'the junction target survived the uninstall');
  } finally { sb.clean(); }
});

test('Windows: a data folder owned by someone untrusted is set aside, not reused', { skip: winOnly, timeout: 120000 }, () => {
  const tmp = tmpdir('qac-own');
  try {
    const r = psCmd(". " + COMMON + "; $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value; " +
      "$d = '" + tmp + "\\mine'; New-Item -ItemType Directory -Path $d | Out-Null; " +
      "$t = Test-QacFolderTrusted $d @('S-1-5-32-544','S-1-5-18'); " +
      "Clear-QacUntrusted $d $true @('S-1-5-32-544','S-1-5-18'); " +
      "'trusted=' + $t; 'exists=' + (Test-Path -LiteralPath $d); 'aside=' + @(Get-ChildItem -LiteralPath '" + tmp + "' -Filter 'mine.rejected-*').Count; " +
      "$d2 = '" + tmp + "\\ok'; New-Item -ItemType Directory -Path $d2 | Out-Null; Clear-QacUntrusted $d2 $true @($me, 'S-1-5-32-544'); 'kept=' + (Test-Path -LiteralPath $d2)");
    assert.match(r.stdout, /trusted=False/, r.stdout + r.stderr);
    assert.match(r.stdout, /exists=False/);
    assert.match(r.stdout, /aside=1/);
    assert.match(r.stdout, /kept=True/);
  } finally { rm(tmp); }
});

test('Windows: when elevated, the test overrides are ignored (so they cannot redirect an installer that runs as administrator)', { skip: !onWindows && 'Windows only' }, () => {
  const sb = sandbox();
  const r = psCmd(". " + COMMON + "; $script:QacIsAdmin = $true; $p = Get-QacPaths; $p.Install; $p.Data; (Get-QacOverride 'QAC_INSTALL_DIR') -eq $null; Get-QacWindowsBuild", Object.assign({}, sb.env, { QAC_FAKE_WINDOWS_BUILD: '19045', QAC_FAKE_FREE_BYTES: '1' }));
  const l = r.stdout.split(/\r?\n/).filter(Boolean);
  assert.equal(l[0], path.join(process.env.ProgramFiles || 'C:\\Program Files', 'QAC Computer Guardian'), r.stdout + r.stderr);
  assert.ok(/ProgramData/i.test(l[1]), l[1]);
  assert.equal(l[2], 'True');
  assert.notEqual(l[3], '19045');
  // Not elevated, the same overrides do apply.
  const n = psCmd(". " + COMMON + "; $script:QacIsAdmin = $false; (Get-QacPaths).Install", sb.env);
  assert.equal(n.stdout.trim(), sb.install);
  rm(sb.dir);
});

test('Windows: the installer refuses to install from the folder it is already installed in', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    assert.equal(runInstall(sb).status, 0);
    const marker = path.join(sb.install, 'qac', 'shared', 'kb.json');
    const before = sha(read(marker));
    const r = ps(['-File', path.join(sb.install, 'qac', 'install', 'Install-QacWindows.ps1'), '-Unattended', '-Source', sb.install], sb.env);
    assert.notEqual(r.status, 0);
    assert.match(r.stdout + r.stderr, /already installed/);
    assert.equal(sha(read(marker)), before, 'files left as they were');
    assert.ok(fs.existsSync(path.join(sb.install, 'QAC Computer Guardian.exe')));
  } finally { sb.clean(); }
});

test('Windows: the installer exe unpacks its files only into a new locked-down folder under C:\\Windows\\Temp, and removes it afterwards', () => {
  const t = read(path.join(ROOT, 'tools', 'qac-installer', 'Installer.cs')).toString();
  assert.match(t, /bool packed = !uninstall && HasPayload\(\);/, 'uninstalling uses the installed files, not the ones inside the exe');
  assert.match(t, /unpacked = Path\.Combine\(TempRoot\(\), InstallPrefix \+ Guid\.NewGuid\(\)/, 'a new folder under C:\\Windows\\Temp, never a user\'s temp folder');
  assert.match(t, /if \(Directory\.Exists\(unpacked\) \|\| File\.Exists\(unpacked\)\) \{ throw/);
  assert.match(t, /Directory\.CreateDirectory\(unpacked, LockedDown\(\)\)/, 'made in one step with its final, locked-down permissions');
  assert.match(t, /new FileStream\(to, FileMode\.CreateNew, FileAccess\.Write\)/, 'files are only created, never overwritten');
  assert.doesNotMatch(t, /File\.Copy\(self, Path\.Combine\(unpacked/, 'its own copy is written fresh, without read-only or downloaded marks');
  assert.match(t, /if \(!to\.StartsWith\(top, StringComparison\.OrdinalIgnoreCase\)\) \{ throw/, 'no file lands outside the folder');
  assert.match(t, /finally\s*\{\s*if \(unpacked != null\) \{ RemoveQuietly\(unpacked\); \}/, 'the folder is removed afterwards');
  assert.match(t, /a2\.Append\(" -Stick "\)\.Append\(Quote\(dir\)\)/, 'the helper file and Windows 11 files are looked for where the exe was started from');
});

test('Windows: the installer exe copied on its own (renamed, nothing beside it) installs, uses a helper file beside it, and removes what it unpacked', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const lone = path.join(sb.dir, 'Downloads');
  try {
    fs.mkdirSync(lone, { recursive: true });
    const exe = path.join(lone, 'setup copy.exe');
    fs.copyFileSync(path.join(INSTALL, 'Install QAC Computer Guardian.exe'), exe);
    fs.writeFileSync(path.join(lone, 'QAC helper.json'), '{"name":"Alex Example","contact":"alex@example.com"}');
    // C:\Windows\Temp cannot be listed by an ordinary user: the folder is read from the running
    // install script's command line, then checked by its exact path.
    const script = "$p = Start-Process -FilePath '" + exe.replace(/'/g, "''") + "' -ArgumentList '-Unattended' -PassThru; $seen = ''; $stick = $false\n" +
      "while (-not $p.HasExited) { foreach ($c in @(Get-CimInstance Win32_Process -Filter \"ParentProcessId = $($p.Id)\" -ErrorAction SilentlyContinue)) { if (-not $seen -and $c.CommandLine -match '-File \"?(.:\\\\Windows\\\\Temp\\\\qac-install-[0-9a-f]{32})\\\\qac\\\\install\\\\Install-QacWindows\\.ps1') { $seen = $Matches[1]; $stick = $c.CommandLine.Contains('-Stick') } }; Start-Sleep -Milliseconds 100 }\n" +
      "$p.WaitForExit(); Start-Sleep -Milliseconds 500; 'exit=' + $p.ExitCode; 'seen=' + $seen; 'stick=' + $stick; 'left=' + [bool]($seen -and (Test-Path -LiteralPath $seen))";
    const r = psCmd(script, sb.env);
    assert.match(r.stdout, /exit=0/, r.stdout + r.stderr);
    assert.match(r.stdout, /seen=.:\\Windows\\Temp\\qac-install-[0-9a-f]{32}/i, 'it ran from a folder it unpacked');
    assert.match(r.stdout, /stick=True/);
    assert.match(r.stdout, /left=False/, 'the unpacked folder is gone');
    for (const f of ['QAC Computer Guardian.exe', 'Uninstall QAC Computer Guardian.exe', 'qac/windows/QacApp.ps1', 'collect/Assess-Windows.ps1', 'qac/shared/kb.json']) assert.ok(fs.existsSync(path.join(sb.install, f)), f);
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(sb.install, 'QAC helper.json'), 'utf8')), { name: 'Alex Example', contact: 'alex@example.com' });
    assert.deepEqual(fs.readdirSync(lone).sort(), ['QAC helper.json', 'setup copy.exe'], 'nothing written beside the exe');
  } finally { sb.clean(); }
});

test('Windows: the installer exe works out "uninstall" from its own file name, and cleans up only its own temporary copy', () => {
  const t = read(path.join(ROOT, 'tools', 'qac-installer', 'Installer.cs')).toString();
  assert.match(t, /StartsWith\("Uninstall"/, 'a file named Uninstall... means uninstall');
  assert.match(t, /IsOurTempCopy/, '--from-temp is honoured only for the exe\'s own temporary folder');
  assert.match(t, /Directory\.CreateDirectory\(temp, LockedDown\(\)\)/, 'the temporary copy is made in one step with its final, locked-down permissions');
  assert.doesNotMatch(t, /GetTempPath/, 'the temporary copy is not in a folder an ordinary user can write to');
  assert.match(t, /Windows[\s\S]{0,80}Temp|SpecialFolder\.Windows/, 'the temporary copy is under the Windows folder');
});

test('Windows: --from-temp does nothing to an ordinary folder', { skip: winOnly, timeout: 120000 }, () => {
  const sb = sandbox();
  const scratch = tmpdir('qac-scratch');
  try {
    assert.equal(runInstall(sb).status, 0);
    // A copy of the uninstaller exe in a scratch folder, started the way the temporary copy would be.
    fs.copyFileSync(path.join(sb.install, 'Uninstall QAC Computer Guardian.exe'), path.join(scratch, 'Uninstall QAC Computer Guardian.exe'));
    fs.mkdirSync(path.join(scratch, 'qac', 'install'), { recursive: true });
    for (const f of fs.readdirSync(INSTALL).filter((x) => x.endsWith('.ps1'))) fs.copyFileSync(path.join(INSTALL, f), path.join(scratch, 'qac', 'install', f));
    fs.writeFileSync(path.join(scratch, 'note.txt'), 'still here');
    const run = psCmd("$p = Start-Process -FilePath '" + path.join(scratch, 'Uninstall QAC Computer Guardian.exe') + "' -ArgumentList '--uninstall','--from-temp','-RemoveChecks','-Quiet' -PassThru -Wait; Start-Sleep 6; $p.ExitCode", sb.env);
    assert.ok(fs.existsSync(path.join(scratch, 'note.txt')), 'the scratch folder was not deleted');
    assert.ok(fs.existsSync(scratch));
  } finally { rm(scratch); sb.clean(); }
});

test('Windows: a standard user (no special rights) can see that a check exists, but cannot read it', { skip: winOnly, timeout: 240000 }, () => {
  // The person running the test is a member of Users; take away the rights the test mode gives them
  // by name, so only what Users get remains. Then File.Exists must still work for the reminder.
  const sb = sandbox();
  try {
    assert.equal(runInstall(sb).status, 0);
    const t = path.join(sb.data, 'checks', '2026-12-01 100000');
    fs.mkdirSync(t);
    fs.writeFileSync(path.join(t, 'scan.json'), '{"secret":true}');
    fs.writeFileSync(path.join(sb.data, 'update.json'), '{}');
    const me = "[Security.Principal.WindowsIdentity]::GetCurrent().User";
    const strip = psCmd("$me = " + me + "; foreach ($p in @('" + sb.data + "', '" + path.join(sb.data, 'checks') + "', '" + t + "', '" + path.join(t, 'scan.json') + "', '" + path.join(sb.data, 'update.json') + "', '" + path.join(sb.data, 'settings.json') + "')) { $i = Get-Item -LiteralPath $p; $a = $i.GetAccessControl('Access'); foreach ($r in @($a.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))) { if ($r.IdentityReference -eq $me) { [void]$a.RemoveAccessRuleSpecific($r) } }; $i.SetAccessControl($a) }; 'stripped'");
    assert.match(strip.stdout, /stripped/, strip.stdout + strip.stderr);
    try {
      assert.ok(fs.existsSync(path.join(t, 'scan.json')), 'the reminder can see that the check is there');
      assert.deepEqual(fs.readdirSync(path.join(sb.data, 'checks')), ['2026-12-01 100000']);
      assert.deepEqual(JSON.parse(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8')), { reminder: true, reminderDay: 1 }, 'settings are readable');
      assert.throws(() => fs.readFileSync(path.join(t, 'scan.json')), /EPERM|EACCES/, 'the check itself is not readable');
      assert.throws(() => fs.readFileSync(path.join(sb.data, 'update.json')), /EPERM|EACCES/, 'update.json is not readable');
      assert.throws(() => fs.writeFileSync(path.join(sb.data, 'checks', 'x.txt'), 'x'), /EPERM|EACCES/, 'nothing can be written');
    } finally {
      // give the person running the test their rights back so the folder can be removed
      psCmd("icacls '" + sb.data + "' /grant:r \"${env:USERNAME}:(OI)(CI)F\" /T /C | Out-Null");
    }
  } finally { sb.clean(); }
});

test('Windows: a stranger\'s folder or link that slips in while the data folder is set up is never adopted', { skip: winOnly, timeout: 120000 }, () => {
  const tmp = tmpdir('qac-race');
  try {
    const target = path.join(tmp, 'victim');
    fs.mkdirSync(target);
    fs.writeFileSync(path.join(target, 'precious.txt'), 'keep me');
    const sddl = () => psCmd("(Get-Acl -LiteralPath '" + target + "').Sddl").stdout.trim();
    const before = sddl();
    // The set-aside step is made to do nothing (as if the stranger re-created the path at once) and
    // the person running the test is not a trusted owner: the folder, and a junction, must be refused.
    const common = ". " + COMMON + "; function Get-QacTrustedOwners { @('S-1-5-32-544','S-1-5-18') }; function Clear-QacUntrusted { $false }; ";
    const own = path.join(tmp, 'theirs');
    fs.mkdirSync(own);
    const mine = psCmd("(Get-Acl -LiteralPath '" + own + "').Sddl").stdout.trim();
    let r = psCmd(common + "try { Initialize-QacFolder '" + own + "' 'list'; 'adopted' } catch { 'refused: ' + $_.Exception.Message }");
    assert.match(r.stdout, /refused: .*could not be made safe/, r.stdout + r.stderr);
    assert.equal(psCmd("(Get-Acl -LiteralPath '" + own + "').Sddl").stdout.trim(), mine, 'its owner and permissions were not touched');
    const jn = path.join(tmp, 'junction');
    assert.match(psCmd("New-Item -ItemType Junction -Path '" + jn + "' -Target '" + target + "' | Out-Null; 'ok'").stdout, /ok/);
    r = psCmd(common + "try { Initialize-QacFolder '" + jn + "' 'list'; 'adopted' } catch { 'refused: ' + $_.Exception.Message }");
    assert.match(r.stdout, /refused: /, r.stdout + r.stderr);
    assert.equal(sddl(), before, 'the junction target was not touched');
    assert.equal(fs.readFileSync(path.join(target, 'precious.txt'), 'utf8'), 'keep me');
  } finally { rm(tmp); }
});

test('Windows: the uninstaller never empties a data folder that a stranger owns, and removes a link without following it', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    assert.equal(runInstall(sb).status, 0);
    fs.writeFileSync(path.join(sb.data, 'checks', 'mine.txt'), 'x');
    // Pretend the current user is not a trusted owner: the data folder counts as a stranger's.
    const r = psCmd(". " + COMMON + "; function Get-QacTrustedOwners { @('S-1-5-32-544','S-1-5-18') }; $x = Invoke-QacUninstall $false $null; $x.warnings -join '|'; 'data=' + (Test-Path -LiteralPath '" + sb.data + "\\checks\\mine.txt')", sb.env);
    assert.match(r.stdout, /not owned by Administrators/, r.stdout + r.stderr);
    assert.match(r.stdout, /data=True/, 'the stranger\'s folder was left alone');
  } finally { sb.clean(); }
  const sb2 = sandbox();
  const tmp = tmpdir('qac-link');
  try {
    fs.mkdirSync(path.join(tmp, 'victim'));
    fs.writeFileSync(path.join(tmp, 'victim', 'precious.txt'), 'keep me');
    fs.mkdirSync(path.dirname(sb2.data), { recursive: true });
    assert.match(psCmd("New-Item -ItemType Junction -Path '" + sb2.data + "' -Target '" + path.join(tmp, 'victim') + "' | Out-Null; 'ok'").stdout, /ok/);
    const r = psCmd(". " + COMMON + "; $x = Invoke-QacUninstall $false $null; 'warn=' + ($x.warnings -join '|')", sb2.env);
    assert.match(r.stdout, /warn=\s*$/m, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(sb2.data), 'the junction is gone');
    assert.equal(fs.readFileSync(path.join(tmp, 'victim', 'precious.txt'), 'utf8'), 'keep me');
  } finally { rm(tmp); sb2.clean(); }
});

test('Windows: when elevated, the install, data and Start menu folders do not come from environment variables', { skip: !onWindows && 'Windows only' }, () => {
  const evil = { ProgramFiles: 'C:\\evil\\pf', ProgramW6432: 'C:\\evil\\pf64', ProgramData: 'C:\\evil\\pd' };
  const r = psCmd(". " + COMMON + "; $script:QacIsAdmin = $true; $p = Get-QacPaths; $p.Install; $p.Data; $p.StartMenuDir", evil);
  const l = r.stdout.split(/\r?\n/).filter(Boolean);
  assert.ok(l.length === 3 && l.every((x) => !/evil/i.test(x)), r.stdout + r.stderr);
  assert.match(l[0], /^[A-Za-z]:\\Program Files\\QAC Computer Guardian$/);
  assert.match(l[1], /ProgramData\\QAC Computer Guardian$/i);
  assert.match(l[2], /Start Menu\\Programs$/i);
  const src = read(path.join(INSTALL, 'QacInstallCommon.ps1')).toString();
  assert.doesNotMatch(src, /\$env:(ProgramFiles|ProgramW6432|ProgramData|SystemRoot|windir)/i, 'no environment variable for those folders');
});

test('Windows: the installer exe starts an elevated PowerShell with a clean environment', () => {
  const t = read(path.join(ROOT, 'tools', 'qac-installer', 'Installer.cs')).toString();
  assert.match(t, /CleanEnvironment\(psi\)/);
  assert.match(t, /CleanEnvironment\(again\)/);
  assert.match(t, /StartsWith\("QAC_"\)/, 'every QAC_ setting is dropped');
  for (const v of ['SystemRoot', 'windir', 'ProgramFiles', 'ProgramData', 'Path', 'PSModulePath']) assert.match(t, new RegExp('env\\["' + v + '"\\]'), v);
});

test('Windows: the data folder is set up before the program is copied', () => {
  const t = read(path.join(INSTALL, 'QacInstallCommon.ps1')).toString();
  assert.ok(t.indexOf("Initialize-QacDataFolder $p.Data '") < t.indexOf('Copy-QacProgramFiles $Source $p.Install }'), 'data folder first');
});

test('Windows: the install window and uninstall window code have no console and no network', () => {
  for (const f of ['Install-QacWindows.ps1', 'Uninstall-QacWindows.ps1', 'QacInstallCommon.ps1']) {
    const t = read(path.join(INSTALL, f)).toString();
    assert.doesNotMatch(t, /Invoke-WebRequest|Invoke-RestMethod|WebClient|curl |Read-Host|Write-Host/, f);
  }
  const w = read(path.join(INSTALL, 'Install-QacWindows.ps1')).toString();
  assert.match(w, /WindowParts\.ps1/, 'uses the kit\'s look');
  assert.match(w, /Open QAC Computer Guardian/);
});

test('Windows: pictures of the installer window pages can be made', { skip: winOnly, timeout: 240000 }, () => {
  const dir = tmpdir('qac-shot');
  try {
    for (const page of ['welcome', 'welcome-upgrade', 'welcome-same', 'welcome-newer', 'working', 'done', 'done-warn', 'error']) {
      const png = path.join(dir, page + '.png');
      const r = ps(['-File', path.join(INSTALL, 'Install-QacWindows.ps1'), '-Source', ROOT, '-Preview', page, '-SavePng', png]);
      assert.equal(r.status, 0, page + r.stdout + r.stderr);
      const b = read(png);
      assert.equal(b.slice(1, 4).toString(), 'PNG');
      assert.ok(b.readUInt32BE(16) >= 500 && b.readUInt32BE(20) >= 250, page + ' size');
    }
  } finally { rm(dir); }
});

// ---- Mac ------------------------------------------------------------------------------------------------

const MAC_FILES = ['install-qac-mac.sh', 'uninstall-qac-mac.sh'].map((f) => path.join(INSTALL, f))
  .concat([path.join(INSTALL, 'Install QAC Mac Guardian.app', 'Contents', 'MacOS', 'Install QAC Mac Guardian'), path.join(INSTALL, 'Install QAC Mac Guardian.app', 'Contents', 'Info.plist')]);

test('Mac installer files are plain ASCII, LF line endings, no tabs', () => {
  for (const f of MAC_FILES) {
    const b = read(f);
    assert.ok(!b.some((x) => x > 127), path.basename(f) + ' has non-ASCII bytes');
    assert.ok(!b.includes(13), path.basename(f) + ' has carriage returns');
    assert.ok(!b.includes(9), path.basename(f) + ' has tabs');
  }
});

test('the Mac installer app opens with no Terminal and the right icon', () => {
  const app = path.join(INSTALL, 'Install QAC Mac Guardian.app', 'Contents');
  assert.equal(sha(read(path.join(app, 'Resources', 'AppIcon.icns'))), sha(read(path.join(BRAND, 'QAC.icns'))));
  const plist = read(path.join(app, 'Info.plist')).toString();
  assert.match(plist, /<key>CFBundleExecutable<\/key>\s*<string>Install QAC Mac Guardian<\/string>/);
  assert.match(plist, /<key>CFBundleIconFile<\/key>\s*<string>AppIcon<\/string>/);
  assert.match(plist, /com\.qac\.macupdater\.installer/);
  const launcher = read(path.join(app, 'MacOS', 'Install QAC Mac Guardian')).toString();
  assert.match(launcher, /^#!\/bin\/bash/);
  assert.match(launcher, /qac\/install\/install-qac-mac\.sh/);
  assert.ok(!fs.existsSync(path.join(ROOT, 'apps', 'install', 'Install QAC Mac Guardian.command')), 'no Terminal launcher');
  const sh = read(path.join(INSTALL, 'install-qac-mac.sh')).toString();
  assert.doesNotMatch(sh, /open -a Terminal|tell application "Terminal"/);
  assert.match(sh, /qac\/mac\/bin\/\$APP_NAME/);
  assert.match(sh, /ditto/);
  assert.match(sh, /xattr -dr com\.apple\.quarantine/);
  assert.doesNotMatch(sh, /build-app\.sh|osacompile/, 'nothing is built on the Mac');
  assert.match(sh, /com\.qac\.macupdater\.reminder/);
});

test('Mac scripts have valid bash syntax', { skip: bashOnly }, () => {
  for (const f of MAC_FILES.slice(0, 3)) {
    const r = spawnSync('bash', ['-n', f], { encoding: 'utf8' });
    assert.equal(r.status, 0, path.basename(f) + ': ' + r.stderr);
  }
});

function macSandbox() {
  const dir = tmpdir('qac-mac');
  const src = path.join(dir, 'QAC Guardian');
  fs.mkdirSync(path.join(src, 'qac', 'install'), { recursive: true });
  for (const f of ['install-qac-mac.sh', 'uninstall-qac-mac.sh']) fs.copyFileSync(path.join(INSTALL, f), path.join(src, 'qac', 'install', f));
  // A stand-in for the prebuilt app (apps/mac/bin/QAC Mac Guardian.app).
  const pre = path.join(src, 'qac', 'mac', 'bin', 'QAC Mac Guardian.app', 'Contents');
  fs.mkdirSync(path.join(pre, 'MacOS'), { recursive: true });
  fs.mkdirSync(path.join(pre, 'Resources', 'collect'), { recursive: true });
  fs.writeFileSync(path.join(pre, 'MacOS', 'QAC Mac Guardian'), '#!/bin/bash\nexit 0\n');
  fs.writeFileSync(path.join(pre, 'Resources', 'collect', 'assess-mac.sh'), '# stand-in\n');
  fs.writeFileSync(path.join(pre, 'Info.plist'), '<plist/>\n');
  const env = { QAC_APPS_DIR: path.join(dir, 'Applications'), QAC_AGENTS_DIR: path.join(dir, 'LaunchAgents'), QAC_DATA_DIR: path.join(dir, 'Support', 'QAC Mac Guardian'), QAC_NO_GUI: '1' };
  return { dir, src, pre: path.dirname(pre), env, app: path.join(dir, 'Applications', 'QAC Mac Guardian.app'), plist: path.join(dir, 'LaunchAgents', 'com.qac.macupdater.reminder.plist'), uninstall: path.join(dir, 'Support', 'QAC Mac Guardian', 'uninstall-qac-mac.sh') };
}
const bash = (script, args, env) => spawnSync('bash', [script].concat(args || []), { encoding: 'utf8', timeout: 60000, env: Object.assign({}, process.env, env) });

test('Mac: after putting the new app in place the installer makes macOS read it again (not for a test folder)', () => {
  const sh = read(path.join(INSTALL, 'install-qac-mac.sh')).toString();
  const swap = sh.indexOf('if ! mv "$NEW" "$APP"; then');
  const refresh = sh.indexOf('/usr/bin/touch "$APP"');
  assert.ok(swap > 0 && refresh > swap, 'touch comes after the swap');
  assert.match(sh.slice(refresh), /^\/usr\/bin\/touch "\$APP" > \/dev\/null 2>&1\nif \[ "\$APPS" = "\/Applications" \]; then\n  LSR=\/System\/Library\/Frameworks\/CoreServices\.framework\/Frameworks\/LaunchServices\.framework\/Support\/lsregister\n  \[ -x "\$LSR" \] && "\$LSR" -f "\$APP" > \/dev\/null 2>&1\nfi\n/);
  // A new version number, so macOS never takes the new app for the old 1.0.0 that needed 10.13.
  assert.match(sh, new RegExp('^VERSION="' + KV_RX + '"$', 'm'));
  assert.match(read(path.join(ROOT, 'apps', 'mac', 'build-app.sh')).toString(), new RegExp('^VERSION="' + KV_RX + '"$', 'm'));
  assert.match(read(path.join(ROOT, 'apps', 'mac', 'bin', 'QAC Mac Guardian.app', 'Contents', 'Info.plist')).toString(), new RegExp('<key>CFBundleVersion</key>\\s*<string>' + KV_RX + '</string>'));
});

test('Mac: on a Mac older than 10.12 the installer stops and says why; 10.12 and newer install', { skip: bashOnly }, () => {
  for (const [osv, ok, hint] of [['10.11.6', false, true], ['10.9', false, true], ['10.8.5', false, false], ['10.12.6', true], ['10.15.7', true], ['26.1', true]]) {
    const m = macSandbox();
    try {
      const r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], Object.assign({ QAC_MACOS_VERSION: osv }, m.env));
      if (ok) {
        assert.equal(r.status, 0, osv + ': ' + r.stdout + r.stderr);
        assert.ok(fs.existsSync(m.app), osv + ': installed');
      } else {
        assert.equal(r.status, 1, osv);
        assert.ok(r.stderr.includes('QAC Mac Guardian needs macOS Sierra (10.12) or newer. This Mac has ' + osv + ', so it cannot be installed here.'), osv + ': ' + r.stderr);
        assert.equal(r.stderr.includes('Start Check-Up'), hint, osv + ': the check-up hint only where Start Check-Up opens (10.9 and newer)');
        assert.ok(!fs.existsSync(m.env.QAC_APPS_DIR) && !fs.existsSync(m.env.QAC_AGENTS_DIR) && !fs.existsSync(m.env.QAC_DATA_DIR), osv + ': nothing was put on the Mac');
      }
    } finally {
      fs.rmSync(m.dir, { recursive: true, force: true });
    }
  }
});

test('Mac: install, upgrade and uninstall in test folders', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    const inst = path.join(m.src, 'qac', 'install', 'install-qac-mac.sh');
    let r = bash(inst, [], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    // The prebuilt app is copied as it is (nothing is built, nothing is added to it).
    assert.equal(fs.readFileSync(path.join(m.app, 'Contents', 'Resources', 'collect', 'assess-mac.sh'), 'utf8'), '# stand-in\n');
    assert.deepEqual(fs.readdirSync(path.join(m.app, 'Contents', 'Resources')), ['collect'], 'nothing was added inside the app');
    assert.ok(!fs.readdirSync(m.env.QAC_APPS_DIR).some((n) => n.startsWith('.')), 'no half-copied leftovers');
    assert.ok(fs.existsSync(m.uninstall), 'the uninstaller is in the data folder');
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), 'utf8')), { reminder: true, reminderDay: 1 });
    assert.ok(fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'checks')));
    const plist = fs.readFileSync(m.plist, 'utf8');
    assert.match(plist, /<string>com\.qac\.macupdater\.reminder<\/string>/);
    assert.match(plist, /<string>--reminder<\/string>/);
    assert.match(plist, /<key>Day<\/key>\s*<integer>1<\/integer>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.match(plist, /<string>-a<\/string>\s*<string>[^<]*QAC Mac Guardian\.app<\/string>/);

    // Upgrade in place: old program replaced, settings and checks kept, reminder day honoured.
    fs.writeFileSync(path.join(m.app, 'Contents', 'Resources', 'old-file'), 'old');
    fs.writeFileSync(path.join(m.pre, 'Contents', 'Resources', 'collect', 'assess-mac.sh'), '# newer\n');
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":true,"reminderDay":15}');
    fs.mkdirSync(path.join(m.env.QAC_DATA_DIR, 'checks', '2026-12-01 100000'));
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'checks', '2026-12-01 100000', 'scan.json'), '{}');
    r = bash(inst, [], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(path.join(m.app, 'Contents', 'Resources', 'old-file')));
    assert.equal(fs.readFileSync(path.join(m.app, 'Contents', 'Resources', 'collect', 'assess-mac.sh'), 'utf8'), '# newer\n');
    assert.ok(fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'checks', '2026-12-01 100000', 'scan.json')));
    assert.equal(fs.readFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), 'utf8'), '{"reminder":true,"reminderDay":15}');
    assert.match(fs.readFileSync(m.plist, 'utf8'), /<key>Day<\/key>\s*<integer>15<\/integer>/);

    // Reminder off in the settings: no agent after an upgrade.
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":false,"reminderDay":15}');
    assert.equal(bash(inst, [], m.env).status, 0);
    assert.ok(!fs.existsSync(m.plist));
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":true,"reminderDay":15}');
    assert.equal(bash(inst, [], m.env).status, 0);
    assert.ok(fs.existsSync(m.plist));
    // Weekly (on the chosen weekday, 7 is Sunday) and daily (the hour alone) are kept on an upgrade.
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":true,"reminderEvery":"week","reminderDay":15,"reminderWeekday":7}');
    assert.equal(bash(inst, [], m.env).status, 0);
    let when = fs.readFileSync(m.plist, 'utf8');
    assert.match(when, /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Weekday<\/key>\s*<integer>7<\/integer>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.doesNotMatch(when, /<key>Day<\/key>/);
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":true,"reminderEvery":"day","reminderDay":15,"reminderWeekday":2}');
    assert.equal(bash(inst, [], m.env).status, 0);
    when = fs.readFileSync(m.plist, 'utf8');
    assert.match(when, /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.doesNotMatch(when, /<key>(Day|Weekday)<\/key>/);
    // A damaged file with huge numbers: only 1 to 28 and 1 to 7 reach the plist.
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":true,"reminderEvery":"week","reminderDay":123456789012345678901,"reminderWeekday":99999999999999999999}');
    assert.equal(bash(inst, [], m.env).status, 0);
    when = fs.readFileSync(m.plist, 'utf8');
    assert.match(when, /<key>Weekday<\/key>\s*<integer>1<\/integer>/, 'a weekday out of range falls back to Monday');
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":true,"reminderDay":123456789012345678901}');
    assert.equal(bash(inst, [], m.env).status, 0);
    assert.match(fs.readFileSync(m.plist, 'utf8'), /<key>Day<\/key>\s*<integer>1<\/integer>/, 'a day out of range falls back to 1');

    // Uninstall with the one in the data folder (as Settings does), keeping the checks.
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'lessons-progress.json'), '{"done":["voice"]}');
    r = bash(m.uninstall, ['--quiet', '--keep-checks'], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.app) && !fs.existsSync(m.plist));
    assert.ok(fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'checks', '2026-12-01 100000', 'scan.json')), 'past checks kept');
    assert.ok(!fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'settings.json')) && !fs.existsSync(m.uninstall));
    assert.ok(!fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'lessons-progress.json')), 'lesson progress goes with the settings');
    // And once more, removing everything.
    assert.equal(bash(inst, [], m.env).status, 0);
    r = bash(m.uninstall, ['--quiet'], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.env.QAC_DATA_DIR), 'everything removed');
    assert.deepEqual(fs.readdirSync(m.env.QAC_APPS_DIR), []);
  } finally { rm(m.dir); }
});

// A stand-in "uname" and "mv" in front of PATH, to act like a Mac and to make the final move fail.
function fakeTools(dir, mvFailsFor) {
  const bin = path.join(dir, 'fakebin');
  fs.mkdirSync(bin);
  fs.writeFileSync(path.join(bin, 'uname'), '#!/bin/bash\necho Darwin\n');
  fs.writeFileSync(path.join(bin, 'mv'), '#!/bin/bash\ncase "$1" in *"' + mvFailsFor + '"*) exit 1 ;; esac\nexec /usr/bin/mv "$@"\n');
  for (const t of ['uname', 'mv']) fs.chmodSync(path.join(bin, t), 0o755);
  return { PATH: bin + path.delimiter + process.env.PATH };
}

test('Mac: if the new app cannot be moved into place, the old app stays', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    assert.equal(bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env).status, 0);
    fs.writeFileSync(path.join(m.app, 'Contents', 'old-marker'), 'old');
    const r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], Object.assign({}, m.env, fakeTools(m.dir, '.installing')));
    assert.notEqual(r.status, 0, 'the install reports failure');
    assert.equal(fs.readFileSync(path.join(m.app, 'Contents', 'old-marker'), 'utf8'), 'old', 'the old app is back where it was');
    assert.ok(!fs.existsSync(path.join(m.dir, 'Applications', '.QAC Mac Guardian.installing.app')), 'no half-made copy left');
  } finally { rm(m.dir); }
});

test('Mac: test folder variables that point outside a temporary folder are refused, and nothing is touched', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    const victim = path.join(m.dir, 'victim');
    fs.mkdirSync(victim);
    fs.writeFileSync(path.join(victim, 'keep.txt'), 'keep');
    const tools = fakeTools(m.dir, 'nothing-matches-this');
    for (const name of ['QAC_APPS_DIR', 'QAC_AGENTS_DIR', 'QAC_DATA_DIR']) {
      for (const script of ['install-qac-mac.sh', 'uninstall-qac-mac.sh']) {
        const env = Object.assign({}, m.env, tools, { [name]: '/Users/someone/Documents' });
        const r = bash(path.join(m.src, 'qac', 'install', script), ['--quiet'], env);
        assert.notEqual(r.status, 0, name + ' ' + script);
        assert.match(r.stderr, /Refusing/, r.stderr);
      }
    }
    assert.ok(!fs.existsSync(m.app));
    assert.equal(fs.readFileSync(path.join(victim, 'keep.txt'), 'utf8'), 'keep');
  } finally { rm(m.dir); }
});

test('Mac: an uninstall copy variable is believed only for the real temporary copy, so it cannot delete another folder', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    assert.equal(bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env).status, 0);
    const victim = path.join(m.dir, 'victim');
    fs.mkdirSync(victim);
    fs.writeFileSync(path.join(victim, 'keep.txt'), 'keep');
    const r = bash(m.uninstall, ['--quiet'], Object.assign({}, m.env, { QAC_UNINSTALL_COPY: victim }));
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(path.join(victim, 'keep.txt'), 'utf8'), 'keep');
    assert.ok(!fs.existsSync(m.app), 'the uninstall itself still worked');
  } finally { rm(m.dir); }
});

test('Mac: an older USB stick never replaces a newer installed app; the same version installs again', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    const inst = path.join(m.src, 'qac', 'install', 'install-qac-mac.sh');
    assert.equal(bash(inst, [], m.env).status, 0);
    const info = path.join(m.app, 'Contents', 'Info.plist');
    const plist = (v) => '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n\t<key>CFBundleShortVersionString</key>\n\t<string>' + v + '</string>\n</dict>\n</plist>\n';
    // Installed version, and whether this installer (KIT_VERSION) must stop.
    const [a, b, c] = KV;
    for (const [v, stops] of [[a + '.' + b + '.' + (c + 1), true], [a + '.' + b + '.' + (c + 10), true], [a + '.' + (b + 1), true], [String(a + 1), true],
      [KIT_VERSION, false], [KIT_VERSION + '.0', false], [a + '.' + b, false], ['1.0.3', false], ['1.0', false], ['0.9.9', false], ['1.0.0', false], ['', false], [a + '.' + b + '.' + (c + 1) + ' beta', false]]) {
      fs.writeFileSync(info, plist(v));
      fs.writeFileSync(path.join(m.app, 'Contents', 'marker'), 'installed');
      fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":false,"reminderDay":15}');
      const r = bash(inst, [], m.env);
      if (stops) {
        assert.equal(r.status, 3, v + ': ' + r.stdout + r.stderr);
        assert.ok(r.stderr.includes('This Mac already has a newer version of QAC Mac Guardian (' + v + '). This USB stick has an older one (' + KIT_VERSION + '), so nothing was changed.'), v + ': ' + r.stderr);
        assert.doesNotMatch(r.stdout, /Installed/, v);
        assert.equal(fs.readFileSync(info, 'utf8'), plist(v), v + ': the newer app is left as it was');
        assert.ok(fs.existsSync(path.join(m.app, 'Contents', 'marker')), v + ': nothing replaced');
        assert.ok(fs.existsSync(m.plist), v + ': the reminder is left as it was');
      } else {
        assert.equal(r.status, 0, v + ': ' + r.stdout + r.stderr);
        assert.match(r.stdout, new RegExp('Installed ' + KV_RX), v);
        assert.ok(!fs.existsSync(path.join(m.app, 'Contents', 'marker')), v + ': replaced');
        assert.ok(!fs.existsSync(m.plist), v + ': the settings were read again');
        fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":true,"reminderDay":1}');
        assert.equal(bash(inst, [], m.env).status, 0);
      }
    }
  } finally { rm(m.dir); }
});

test('Mac: a missing prebuilt app says so and installs nothing', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    const inst = path.join(m.src, 'qac', 'install', 'install-qac-mac.sh');
    rm(path.join(m.src, 'qac', 'mac'));
    const r = bash(inst, [], m.env);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /installer's files are missing/);
    assert.ok(!fs.existsSync(m.plist) && !fs.existsSync(m.app));
  } finally { rm(m.dir); }
});

test('Mac: the installer app copied on its own works: its files are inside it; a helper file at the top of the stick is found', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    // As build.ps1 makes it: the scripts and the prebuilt app in the installer app's Contents/Resources/qac.
    const inst = path.join(m.dir, 'Stick', 'QAC Guardian', 'Install QAC Mac Guardian.app');
    const res = path.join(inst, 'Contents', 'Resources');
    fs.mkdirSync(path.join(inst, 'Contents', 'MacOS'), { recursive: true });
    fs.copyFileSync(path.join(INSTALL, 'Install QAC Mac Guardian.app', 'Contents', 'MacOS', 'Install QAC Mac Guardian'), path.join(inst, 'Contents', 'MacOS', 'Install QAC Mac Guardian'));
    fs.cpSync(path.join(m.src, 'qac'), path.join(res, 'qac'), { recursive: true });
    rm(m.src);                                                     // nothing beside the app
    fs.writeFileSync(path.join(m.dir, 'Stick', 'QAC helper.json'), '{"name":"Alex Example","contact":"alex@example.com"}');
    const r = bash(path.join(inst, 'Contents', 'MacOS', 'Install QAC Mac Guardian'), [], Object.assign({ TMPDIR: m.dir }, m.env));
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(fs.existsSync(m.app));
    assert.match(fs.readFileSync(path.join(m.dir, 'qac-install.log'), 'utf8'), new RegExp('Installed ' + KV_RX));
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(m.dir, 'Support', 'QAC Mac Guardian', 'QAC helper.json'), 'utf8')), { name: 'Alex Example', contact: 'alex@example.com' });
  } finally { rm(m.dir); }
});

test('Mac: the installer app launcher finds its script beside it (an older stick)', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    // The app beside qac/, as sticks made before 1.9.1 have it.
    const appDir = path.join(m.src, 'Install QAC Mac Guardian.app', 'Contents', 'MacOS');
    fs.mkdirSync(appDir, { recursive: true });
    fs.copyFileSync(path.join(INSTALL, 'Install QAC Mac Guardian.app', 'Contents', 'MacOS', 'Install QAC Mac Guardian'), path.join(appDir, 'Install QAC Mac Guardian'));
    const r = bash(path.join(appDir, 'Install QAC Mac Guardian'), [], Object.assign({ TMPDIR: m.dir }, m.env));
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(fs.existsSync(m.app));
    assert.match(fs.readFileSync(path.join(m.dir, 'qac-install.log'), 'utf8'), new RegExp('Installed ' + KV_RX));
  } finally { rm(m.dir); }
});

test('Windows: versions are compared part by part', { skip: !onWindows && 'Windows only' }, () => {
  const cases = [['1.0.1', '1.0.0', '1'], ['1.0.0', '1.0.0', '0'], ['1.0', '1.0.0', '0'], ['1.0.0', '1.0.1', '-1'], ['1.10', '1.9', '1'], ['2', '1.9.9', '1'],
    ['an earlier version', '1.0.0', 'null'], ['1.0.0 beta', '1.0.0', 'null'], ['', '1.0.0', 'null'], ['1..0', '1.0', 'null']];
  const cmd = ". '" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'; " + cases.map(([a, b]) => "$r = Compare-QacVersion '" + a + "' '" + b + "'; if ($null -eq $r) { 'null' } else { [string]$r }").join('; ');
  const r = psCmd(cmd);
  assert.deepEqual(r.stdout.split(/\r?\n/).filter(Boolean), cases.map((c) => c[2]), r.stderr);
});

test('Windows: an older USB stick never replaces a newer installed version; the same version installs again', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    assert.equal(runInstall(sb).status, 0);
    const marker = path.join(sb.install, 'collect', 'Assess-Windows.ps1');
    const setVersion = (v) => psCmd("Set-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' -Name DisplayVersion -Value '" + v + "'");
    const newer = KV[0] + '.' + KV[1] + '.' + (KV[2] + 1);
    setVersion(newer);
    fs.writeFileSync(marker, 'newer');
    let r = runInstall(sb);
    assert.equal(r.status, 4, r.stdout + r.stderr);
    assert.ok(r.stdout.includes('This computer already has a newer version of QAC Computer Guardian (' + newer + '). This USB stick has an older one (' + KIT_VERSION + '), so nothing was changed.'), r.stdout);
    assert.equal(fs.readFileSync(marker, 'utf8'), 'newer', 'nothing was replaced');
    assert.equal(psCmd("(Get-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "').DisplayVersion").stdout.trim(), newer);
    // The window says so and closes with nothing changed (-AutoStart closes it at once).
    r = ps(['-File', path.join(stick().win, 'qac', 'install', 'Install-QacWindows.ps1'), '-AutoStart'], sb.env);
    assert.equal(r.status, 2, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(marker, 'utf8'), 'newer', 'nothing was replaced by the window');
    // And the install steps themselves refuse too.
    r = psCmd(". '" + path.join(stick().win, 'qac', 'install', 'QacInstallCommon.ps1') + "'; try { [void](Invoke-QacInstall '" + stick().win + "' $false $null); 'installed' } catch { $_.Exception.Message }", sb.env);
    assert.match(r.stdout, /already has a newer version/);
    assert.equal(fs.readFileSync(marker, 'utf8'), 'newer');
    // The same version (or an older one, or one that cannot be read) installs as before.
    for (const v of [KIT_VERSION, '1.0.0', '0.9', 'an earlier version']) {
      setVersion(v);
      fs.writeFileSync(marker, 'old');
      r = runInstall(sb);
      assert.equal(r.status, 0, v + ': ' + r.stdout + r.stderr);
      assert.equal(sha(read(marker)), sha(read(path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'))), v + ': replaced');
    }
    r = psCmd(". '" + path.join(stick().win, 'qac', 'install', 'QacInstallCommon.ps1') + "'; $x = Invoke-QacInstall '" + stick().win + "' $false $null; [string]$x.upgraded + ' ' + [string]$x.reinstalled", sb.env);
    assert.equal(r.stdout.trim(), 'True True', r.stdout + r.stderr);
  } finally { sb.clean(); }
});

test('Windows: the installer window itself installs (Install pressed by -AutoStart) into test folders', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const r = ps(['-File', path.join(stick().win, 'qac', 'install', 'Install-QacWindows.ps1'), '-AutoStart'], sb.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(fs.existsSync(path.join(sb.install, 'QAC Computer Guardian.exe')));
    assert.ok(fs.existsSync(path.join(sb.dir, 'Programs', 'QAC Computer Guardian.lnk')));
    assert.ok(fs.existsSync(path.join(sb.data, 'settings.json')));
    // And when it cannot install (files missing) the window says so and exits 3.
    const bad = tmpdir('qac-bad');
    try {
      fs.mkdirSync(path.join(bad, 'qac', 'install'), { recursive: true });
      for (const f of ['Install-QacWindows.ps1', 'QacInstallCommon.ps1']) fs.copyFileSync(path.join(INSTALL, f), path.join(bad, 'qac', 'install', f));
      const e = ps(['-File', path.join(bad, 'qac', 'install', 'Install-QacWindows.ps1'), '-AutoStart'], sb.env);
      assert.equal(e.status, 3, e.stdout + e.stderr);
    } finally { rm(bad); }
  } finally { sb.clean(); }
});

test('Windows: the install copies every file the app needs, identical to the repository', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const want = [];
    for (const f of fs.readdirSync(path.join(ROOT, 'apps', 'windows'))) if (fs.statSync(path.join(ROOT, 'apps', 'windows', f)).isFile()) want.push(['apps/windows/' + f, 'qac/windows/' + f]);
    want.push(['apps/shared/kb.json', 'qac/shared/kb.json'], ['apps/shared/password.json', 'qac/shared/password.json'], ['apps/shared/lessons.json', 'qac/shared/lessons.json'], ['apps/brand/qac.ico', 'qac.ico']);
    for (const f of ['Assess-Windows.ps1', 'WindowParts.ps1', 'Update-Windows.ps1', 'UpdateCore.ps1', 'UpdateWindow.ps1', 'rules.json']) want.push(['apps/core/collect/' + f, 'collect/' + f]);
    for (const f of fs.readdirSync(path.join(ROOT, 'apps', 'core', 'collect', 'update'))) want.push(['apps/core/collect/update/' + f, 'collect/update/' + f]);
    if (fs.existsSync(path.join(ROOT, 'apps', 'windows', 'bin', 'QAC Computer Guardian.exe'))) want.push(['apps/windows/bin/QAC Computer Guardian.exe', 'QAC Computer Guardian.exe']);
    assert.ok(want.some((w) => /QacEngine\.ps1$/.test(w[0])) || !fs.existsSync(path.join(ROOT, 'apps', 'windows', 'QacEngine.ps1')));
    for (const [from, to] of want) {
      const dest = path.join(sb.install, to);
      if (!fs.existsSync(path.join(ROOT, from))) continue;
      assert.ok(fs.existsSync(dest), 'not installed: ' + to);
      assert.equal(sha(read(dest)), sha(read(path.join(ROOT, from))), to + ' differs from ' + from);
    }
    assert.ok(want.length >= 15);
    // Nothing else is installed besides the uninstaller and the install scripts.
    const all = [];
    (function walk(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); if (e.isDirectory()) walk(p); else all.push(path.relative(sb.install, p).split(path.sep).join('/')); } })(sb.install);
    const allowed = new Set(want.map((w) => w[1]).concat(['Uninstall QAC Computer Guardian.exe', 'QAC Computer Guardian.exe', 'qac/install/QacInstallCommon.ps1', 'qac/install/Install-QacWindows.ps1', 'qac/install/Uninstall-QacWindows.ps1']));
    for (const f of all) assert.ok(allowed.has(f), 'unexpected file installed: ' + f);
  } finally { sb.clean(); }
});

test('Windows: install and uninstall refuse while the app window is open (its PowerShell runs from the install folder)', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  let child = null;
  try {
    assert.equal(runInstall(sb).status, 0);
    const hold = path.join(sb.install, 'qac', 'windows', 'hold.ps1');
    fs.writeFileSync(hold, 'Start-Sleep 120\r\n');
    const { spawn } = require('child_process');
    child = spawn('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', hold], { stdio: 'ignore', windowsHide: true });
    spawnSync('powershell.exe', ['-NoProfile', '-Command', 'Start-Sleep 3']);
    let r = runInstall(sb);
    assert.equal(r.status, 1, r.stdout);
    assert.match(r.stdout, /QAC Computer Guardian is open/);
    r = ps(['-File', path.join(sb.install, 'qac', 'install', 'Uninstall-QacWindows.ps1'), '-Quiet'], sb.env);
    assert.equal(r.status, 1, r.stdout);
    assert.match(r.stdout, /is open/);
    assert.ok(fs.existsSync(sb.install), 'nothing was removed');
    child.kill();
    spawnSync('powershell.exe', ['-NoProfile', '-Command', 'Start-Sleep 2']);
    r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout);
  } finally { if (child) child.kill(); sb.clean(); }
});
test('Windows: an install from before 2.0.0 (QAC Computer Updater) is moved over: checks, settings and Windows 11 files kept; the old program, shortcut and reminder go', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const oldInst = path.join(sb.dir, 'Program Files', 'QAC Computer Updater');
    const oldData = path.join(sb.dir, 'ProgramData', 'QAC Computer Updater');
    const check = path.join('checks', '2026-11-01 100000', 'scan.json');
    fs.mkdirSync(path.join(oldInst, 'Windows 11'), { recursive: true });
    fs.writeFileSync(path.join(oldInst, 'QAC Computer Updater.exe'), 'old');
    fs.writeFileSync(path.join(oldInst, 'Windows 11', 'setup.exe'), 'w11');
    fs.mkdirSync(path.dirname(path.join(oldData, check)), { recursive: true });
    fs.writeFileSync(path.join(oldData, check), '{"old":1}');
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{"reminder":false,"reminderDay":1}');
    fs.mkdirSync(path.join(sb.dir, 'Programs'), { recursive: true });
    fs.writeFileSync(path.join(sb.dir, 'Programs', 'QAC Computer Updater.lnk'), 'old');
    const oldTask = sb.env.QAC_TASK_PREFIX + 'QAC Computer Updater reminder';
    const setup = psCmd("New-Item -Path '" + sb.env.QAC_UNINSTALL_KEY + "' -Force | Out-Null; Set-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' -Name DisplayVersion -Value '1.10.0'; " +
      "Register-ScheduledTask -TaskName '" + oldTask + "' -Action (New-ScheduledTaskAction -Execute 'cmd.exe') -Trigger (New-ScheduledTaskTrigger -Once -At '2030-01-01T10:00:00') | Out-Null");
    assert.equal(setup.status, 0, setup.stderr);
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.doesNotMatch(r.stdout, /old version|past checks/, 'no warning about the old version');
    assert.ok(!fs.existsSync(oldInst), 'the old program folder is gone');
    assert.ok(!fs.existsSync(oldData), 'the old data folder became the new one');
    assert.ok(fs.existsSync(path.join(sb.install, 'QAC Computer Guardian.exe')));
    assert.equal(fs.readFileSync(path.join(sb.install, 'Windows 11', 'setup.exe'), 'utf8'), 'w11', 'the Windows 11 files moved, not copied again');
    assert.equal(fs.readFileSync(path.join(sb.data, check), 'utf8'), '{"old":1}');
    assert.equal(JSON.parse(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8')).reminder, false, 'the settings are kept');
    assert.ok(!fs.existsSync(path.join(sb.dir, 'Programs', 'QAC Computer Updater.lnk')), 'the old shortcut is gone');
    assert.ok(fs.existsSync(path.join(sb.dir, 'Programs', 'QAC Computer Guardian.lnk')));
    assert.equal(psCmd("@(Get-ScheduledTask -TaskName '" + oldTask + "' -ErrorAction SilentlyContinue).Count").stdout.trim(), '0', 'the old reminder is gone');
    assert.equal(psCmd("(Get-Acl -LiteralPath '" + sb.data + "').AreAccessRulesProtected").stdout.trim(), 'True', 'the moved folder gets the data folder permissions again');
  } finally { sb.clean(); }
});

test('Mac: an install from before 2.0.0 (QAC Mac Updater) is moved over: its checks and settings kept, the old app gone', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    const oldApp = path.join(m.env.QAC_APPS_DIR, 'QAC Mac Updater.app');
    fs.mkdirSync(path.join(oldApp, 'Contents', 'MacOS'), { recursive: true });
    fs.writeFileSync(path.join(oldApp, 'Contents', 'Info.plist'), '<plist><dict><key>CFBundleShortVersionString</key><string>1.10.0</string></dict></plist>\n');
    const oldData = path.join(path.dirname(m.env.QAC_DATA_DIR), 'QAC Mac Updater');
    const check = path.join('checks', '2026-11-01 100000', 'scan.json');
    fs.mkdirSync(path.dirname(path.join(oldData, check)), { recursive: true });
    fs.writeFileSync(path.join(oldData, check), '{"old":1}');
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{"reminder":false,"reminderDay":1}\n');
    // The old app's version counts: a newer one is never replaced.
    const plist = (v) => fs.writeFileSync(path.join(oldApp, 'Contents', 'Info.plist'), '<plist><dict><key>CFBundleShortVersionString</key><string>' + v + '</string></dict></plist>\n');
    plist('9.0.0');
    let r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env);
    assert.equal(r.status, 3, r.stdout + r.stderr);
    assert.ok(fs.existsSync(oldApp) && !fs.existsSync(m.app), 'nothing changed');
    plist('1.10.0');
    r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(fs.existsSync(m.app));
    assert.ok(!fs.existsSync(oldApp), 'the old app is gone');
    assert.ok(!fs.existsSync(oldData), 'the old data folder became the new one');
    assert.equal(fs.readFileSync(path.join(m.env.QAC_DATA_DIR, check), 'utf8'), '{"old":1}');
    assert.match(fs.readFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), 'utf8'), /"reminder":false/);
    assert.ok(!fs.existsSync(m.plist), 'the reminder stays off, as it was');
  } finally { fs.rmSync(m.dir, { recursive: true, force: true }); }
});
