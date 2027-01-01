'use strict';
// QAC installers (apps/install, apps/brand, tools/qac-installer, tools/qac-build): the icon, the
// Windows installer exe and its scripts (install, upgrade, uninstall into test folders), the Mac
// installer app and scripts (run with bash and a stand-in prebuilt app), and the folder the build makes.
// Nothing here touches the real Program Files, ProgramData, Start menu, Apps & features, Task
// Scheduler, /Applications or LaunchAgents: every test moves them with the QAC_* variables.
// Split into 6 parts under npm test (tools/test-split.js).
const test = require('../tools/test-split.js')(6);
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { spawnSync, spawn } = require('child_process');

const ROOT = path.join(__dirname, '..');
const INSTALL = path.join(ROOT, 'apps', 'install');
const BRAND = path.join(ROOT, 'apps', 'brand');
const onWindows = process.platform === 'win32';
// The version (VERSION): both apps and their installers carry it.
const APP_VERSION = fs.readFileSync(path.join(ROOT, 'VERSION'), 'utf8').trim();
const KV = APP_VERSION.split('.').map(Number);
const KV_RX = APP_VERSION.replace(/\./g, '\\.');
const RELEASE_YEAR = require('../tools/set-version.js').changelogDate(APP_VERSION).slice(0, 4);
// The Windows installer's file name carries the version.
const INSTALLER = 'Install Guard and Guide ' + APP_VERSION + ' (not signed).exe';   // the signed one, for people, has the plain name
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
    path.join(ROOT, 'tools', 'qac-installer', 'Installer.cs'),
  ];
  assert.ok(files.length >= 6);
  for (const f of files) assert.ok(!read(f).some((x) => x > 127), path.basename(f) + ' has non-ASCII bytes');
});

test('the built installer matches its source: after a change, run tools/qac-installer/build.ps1', () => {
  const lines = read(path.join(ROOT, 'tools', 'qac-installer', 'built.sha256')).toString().trim().split(/\r?\n/);
  const files = lines.map((l) => l.slice(66));
  assert.deepEqual(files.slice(0, 3), ['tools/qac-installer/Installer.cs', 'tools/qac-installer/app.manifest', 'apps/brand/qac.ico']);
  assert.equal(files[files.length - 1], 'apps/install/' + INSTALLER);
  assert.deepEqual(fs.readdirSync(INSTALL).filter((n) => /^Install (Guard and Guide|QAC Computer Guardian).*\.exe$/i.test(n)), [INSTALLER], 'one Windows installer, named with this version');
  assert.ok(files.length >= 30, 'every file built into the installer is listed');
  for (const l of lines) {
    const file = l.slice(66);
    let b = read(path.join(ROOT, file));
    if (/\.(cs|manifest|ps1|json)$|^LICENSE$/.test(file)) b = Buffer.from(b.filter((x) => x !== 13));
    assert.equal(sha(b), l.slice(0, 64), file + ' changed: run tools/qac-installer/build.ps1');
  }
});

test('the installer exe asks for permission, shows no console, and starts the install script hidden', () => {
  const cs = ['qac-installer/Installer.cs', 'qac-launcher/Dialogs.cs'].map((f) => read(path.join(ROOT, 'tools', f)).toString()).join('\n');
  assert.match(cs, /up\.Verb = "runas"/);
  assert.match(cs, /psi\.UseShellExecute = false;\s*psi\.CreateNoWindow = true;/);
  assert.match(cs, /Install-QacWindows\.ps1/);
  assert.match(cs, /Uninstall-QacWindows\.ps1/);
  assert.match(cs, /-STA/);
  assert.match(read(path.join(ROOT, 'tools', 'qac-installer', 'app.manifest')).toString(), /level="asInvoker"/);
  const exe = read(path.join(INSTALL, INSTALLER));
  assert.equal(exe.slice(0, 2).toString(), 'MZ');
  const pe = exe.readUInt32LE(0x3c);
  assert.equal(exe.readUInt16LE(pe + 24 + 68), 2, 'Windows GUI subsystem: no console window');
  assert.ok(exe.includes(Buffer.from('Guard & Guide setup', 'utf16le')), 'the name Windows shows in the permission prompt');
  assert.ok(exe.includes(Buffer.from('--uninstall', 'utf16le')));
});

// ---- Windows: the built folder, install, upgrade, uninstall in test folders ---------------------------------

const BUILD = path.join(ROOT, 'tools', 'qac-build', 'build.ps1');
const PAYLOAD = path.join(ROOT, 'tools', 'qac-build', 'windows-payload.ps1');
let builtCache = null;
// The build's folder (out), with the files the Windows installer exe unpacks in a folder in it (win), so
// the Windows 11 files are one folder up from them, as they are from the exe.
function built() {
  if (builtCache) return builtCache;
  const out = tmpdir('qac-built');
  const r = ps(['-File', BUILD, '-Out', out, '-AllowMissingApp']);
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const win = path.join(out, 'unpacked');
  const p = ps(['-File', PAYLOAD, '-Out', win]);
  assert.equal(p.status, 0, p.stdout + p.stderr);
  // The exe carries the uninstaller too: the same program with no files in it. Its name makes it one.
  fs.copyFileSync(path.join(INSTALL, INSTALLER), path.join(win, 'Uninstall Guard and Guide.exe'));
  builtCache = { out, win, mac: path.join(out, 'Guard and Guide'), log: r.stdout };
  return builtCache;
}
test.after(() => { if (builtCache) rm(builtCache.out); });

test('the build puts the two installers in its Guard and Guide folder, each one whole, with nothing beside them', { skip: !onWindows && 'Windows only' }, () => {
  const s = built();
  assert.match(s.log, /every copy matches its source/);
  const has = (base, rels) => { for (const r of rels) assert.ok(fs.existsSync(path.join(base, r)), 'missing ' + r); };
  assert.deepEqual(fs.readdirSync(s.mac).sort(), ['Install Guard & Guide.app', INSTALLER]);
  assert.equal(sha(read(path.join(s.mac, INSTALLER))), sha(read(path.join(INSTALL, INSTALLER))));
  // The Mac installer app holds its scripts and the prebuilt app, so it can be copied on its own.
  const macApp = path.join(s.mac, 'Install Guard & Guide.app');
  has(macApp, ['Contents/MacOS/Install Guard and Guide', 'Contents/Info.plist', 'Contents/Resources/AppIcon.icns',
    'Contents/Resources/qac/install/install-qac-mac.sh', 'Contents/Resources/qac/install/uninstall-qac-mac.sh']);
  if (fs.existsSync(path.join(ROOT, 'apps', 'mac', 'bin', 'Guard & Guide.app'))) has(macApp, ['Contents/Resources/qac/mac/bin/Guard & Guide.app/Contents/Info.plist']);
  assert.ok(!fs.existsSync(path.join(macApp, 'Contents', 'Resources', 'qac', 'mac', 'src')), 'the prebuilt app holds what it needs: nothing is built on the Mac');
  // What the Windows installer exe carries and unpacks (windows-payload.ps1).
  has(s.win, ['Guard and Guide.exe', 'qac.ico', 'LICENSE.txt', 'collect/Assess-Windows.ps1', 'collect/WindowParts.ps1',
    'collect/Update-Windows.ps1', 'collect/UpdateCore.ps1', 'collect/UpdateWindow.ps1', 'collect/FixParts.ps1', 'collect/Fix-Windows.ps1', 'collect/Fix-Browser.ps1', 'collect/rules.json', 'collect/update/windows_update.ps1',
    'qac/shared/kb.json', 'qac/shared/password.json', 'qac/shared/lessons.json', 'qac/windows/QacApp.ps1', 'qac/windows/QacAiPage.ps1', 'qac/install/Install-QacWindows.ps1', 'qac/install/Uninstall-QacWindows.ps1', 'qac/install/QacInstallCommon.ps1', 'qac/install/QacInstallWindow.ps1']);
  for (const gone of ['app', 'lib', 'WebView2', 'qac/windows/bin', 'collect/StartWindow.ps1', 'qac/install/install-qac-mac.sh']) assert.ok(!fs.existsSync(path.join(s.win, gone)), gone + ' is not installed on Windows');
  assert.equal(sha(read(path.join(s.win, 'qac.ico'))), sha(read(path.join(BRAND, 'qac.ico'))));
  // The "Need a hand?" file is the owner's own: the build never makes or copies it.
  for (const d of [s.out, s.win, s.mac]) assert.ok(!fs.existsSync(path.join(d, 'QAC helper.json')), 'the build made a helper file in ' + d);
  for (const f of [BUILD, PAYLOAD]) assert.doesNotMatch(read(f).toString(), /helper/i);
  assert.ok(!fs.existsSync(path.join(ROOT, 'QAC helper.json')), 'no helper file in the repository');
});

test('the Windows installer exe carries every file it installs', () => {
  const exe = read(path.join(INSTALL, INSTALLER));
  for (const r of ['Guard and Guide.exe', 'Uninstall Guard and Guide.exe', 'qac.ico', 'collect/Assess-Windows.ps1', 'collect/update/windows_update.ps1', 'qac/shared/kb.json', 'qac/shared/password.json',
    'qac/shared/lessons.json', 'qac/windows/QacApp.ps1', 'qac/install/Install-QacWindows.ps1', 'qac/install/QacInstallCommon.ps1', 'qac/install/QacInstallWindow.ps1', 'qac/install/Uninstall-QacWindows.ps1']) {
    assert.ok(exe.includes(Buffer.from('payload/' + r)), 'not inside the installer: ' + r);
  }
  assert.ok(!exe.includes(Buffer.from('payload/qac/install/install-qac-mac.sh')));
  // Each built-in file is listed in built.sha256, so a changed one means the exe must be built again.
  const listed = read(path.join(ROOT, 'tools', 'qac-installer', 'built.sha256')).toString();
  for (const f of ['apps/windows/QacApp.ps1', 'apps/core/collect/Assess-Windows.ps1', 'apps/install/Install-QacWindows.ps1', 'apps/shared/kb.json', 'apps/windows/bin/Guard and Guide.exe']) {
    assert.match(listed, new RegExp('  ' + f.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\r?\\n'), f + ' is not in built.sha256');
  }
});

test('the build leaves files it does not make (such as a note) alone and replaces old ones', { skip: winOnly }, () => {
  const s = built();
  const out = tmpdir('qac-built2');
  try {
    const q = path.join(out, 'Guard and Guide');
    fs.mkdirSync(path.join(q, 'app'), { recursive: true });
    fs.writeFileSync(path.join(q, 'note.txt'), 'stand-in');
    fs.writeFileSync(path.join(q, 'app', 'old-file.js'), 'old');
    // What 1.9.0 kept beside the installers: gone, now that each installer is whole.
    fs.mkdirSync(path.join(q, 'qac', 'shared'), { recursive: true });
    fs.mkdirSync(path.join(q, 'collect'), { recursive: true });
    for (const f of ['qac/shared/kb.json', 'collect/Assess-Windows.ps1', 'qac.ico', 'Guard and Guide.exe']) fs.writeFileSync(path.join(q, f), 'old');
    // Windows installers an earlier build put there: before 2.4.0 (no version in the name), and other versions.
    for (const f of ['Install Guard and Guide.exe', 'Install Guard and Guide 2.3.9.exe', 'Install Guard and Guide 2.3.9 (not signed).exe']) fs.writeFileSync(path.join(q, f), 'old');
    // A "Need a hand?" file, at the top of the folder and in the installers' folder: left alone.
    fs.writeFileSync(path.join(out, 'QAC helper.json'), '{"name":"Alex Example","contact":"alex@example.com"}');
    fs.writeFileSync(path.join(q, 'QAC helper.json'), '{"name":"Sam","contact":"sam@example.com"}');
    const r = ps(['-File', BUILD, '-Out', out, '-AllowMissingApp']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(path.join(q, 'note.txt'), 'utf8'), 'stand-in');
    assert.equal(fs.readFileSync(path.join(out, 'QAC helper.json'), 'utf8'), '{"name":"Alex Example","contact":"alex@example.com"}');
    assert.equal(fs.readFileSync(path.join(q, 'QAC helper.json'), 'utf8'), '{"name":"Sam","contact":"sam@example.com"}');
    assert.deepEqual(fs.readdirSync(q).sort(), ['Install Guard & Guide.app', INSTALLER, 'QAC helper.json', 'note.txt']);
    // -Apps: only that installer; the other one goes, the note and the helper stay.
    const r2 = ps(['-File', BUILD, '-Out', out, '-Apps', 'Mac', '-AllowMissingApp']);
    assert.equal(r2.status, 0, r2.stdout + r2.stderr);
    assert.deepEqual(fs.readdirSync(q).sort(), ['Install Guard & Guide.app', 'QAC helper.json', 'note.txt']);
    const r3 = ps(['-File', BUILD, '-Out', out, '-Apps', 'Windows', '-AllowMissingApp']);
    assert.equal(r3.status, 0, r3.stdout + r3.stderr);
    assert.deepEqual(fs.readdirSync(q).sort(), [INSTALLER, 'QAC helper.json', 'note.txt']);
    assert.ok(s);
  } finally { rm(out); }
});

// Built here in a copy of the files it needs. Signing is a stand-in: it needs the studio's own account.
test('the Windows installer: one that is not signed says so in its name, only a signed one has the name people download', { skip: winOnly, timeout: 240000 }, () => {
  const dir = tmpdir('qac-make');
  try {
    for (const f of ['VERSION', 'LICENSE', 'apps/brand/qac.ico', 'apps/core/collect', 'apps/shared', 'apps/windows', 'tools/qac-build', 'tools/qac-installer', 'tools/qac-launcher']) fs.cpSync(path.join(ROOT, f), path.join(dir, f), { recursive: true });
    const out = path.join(dir, 'apps', 'install');
    fs.mkdirSync(out);
    for (const f of fs.readdirSync(INSTALL).filter((n) => n.endsWith('.ps1'))) fs.copyFileSync(path.join(INSTALL, f), path.join(out, f));
    for (const f of ['Install Guard and Guide 2.3.9.exe', 'Install Guard and Guide 2.3.9 (not signed).exe']) fs.writeFileSync(path.join(out, f), 'old');
    const exes = () => fs.readdirSync(out).filter((n) => n.endsWith('.exe'));
    const make = path.join(dir, 'tools', 'qac-installer', 'build.ps1');
    const r = ps(['-File', make]);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.deepEqual(exes(), [INSTALLER]);
    assert.ok(read(path.join(out, INSTALLER)).includes(Buffer.from('payload/LICENSE.txt')), 'the licence is inside');
    fs.mkdirSync(path.join(dir, 'tools', 'signing'));
    fs.writeFileSync(path.join(dir, 'tools', 'signing', 'sign-windows.ps1'), 'param([string[]]$Files)\r\n');
    const s = psCmd("function Get-AuthenticodeSignature { @{ Status = 'Valid' } }; & '" + make + "' -Sign");
    assert.equal(s.status, 0, s.stdout + s.stderr);
    assert.deepEqual(exes(), [INSTALLER.replace(' (not signed)', '')]);
  } finally { rm(dir); }
  assert.ok(read(path.join(ROOT, 'tools', 'qac-build', 'release-windows.ps1')).toString().includes("$name = 'Install Guard and Guide ' + $version + '.exe'"), 'a release takes the signed one');
});

// A set of test folders and the variables that point the installer at them.
function sandbox() {
  const dir = tmpdir('qac-win');
  const id = crypto.randomBytes(4).toString('hex');
  const env = {
    QAC_INSTALL_DIR: path.join(dir, 'Program Files', 'Guard and Guide'),
    QAC_DATA_DIR: path.join(dir, 'ProgramData', 'Guard and Guide'),
    QAC_STARTMENU_DIR: path.join(dir, 'Programs'),
    QAC_UNINSTALL_KEY: 'HKCU:\\Software\\QacTest' + id + '\\Uninstall\\QACComputerUpdater',
    QAC_TASK_PREFIX: 'QACTEST-' + id + ' ',
    QAC_NO_ELEVATE: '1',
  };
  const clean = () => {
    psCmd("Remove-Item -Recurse -Force 'HKCU:\\Software\\QacTest" + id + "' -ErrorAction SilentlyContinue; Get-ScheduledTask -TaskName 'QACTEST-" + id + "*' -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue");
    rm(dir);
  };
  return { dir, env, id, clean, install: path.join(dir, 'Program Files', 'Guard and Guide'), data: path.join(dir, 'ProgramData', 'Guard and Guide') };
}
const runInstall = (sb, extra, env) => ps(['-File', path.join(built().win, 'qac', 'install', 'Install-QacWindows.ps1'), '-Unattended'].concat(extra || []), Object.assign({}, sb.env, env));

test('Windows: install lays out the files, data folder permissions, shortcut identity, uninstall entry', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /Installed\./);
    const i = sb.install;
    for (const f of ['Guard and Guide.exe', 'Uninstall Guard and Guide.exe', 'qac.ico', 'collect/Assess-Windows.ps1', 'collect/UpdateWindow.ps1', 'collect/rules.json',
      'collect/update/windows_update.ps1', 'qac/shared/kb.json', 'qac/shared/password.json', 'qac/shared/lessons.json', 'qac/windows/QacPassword.ps1', 'qac/windows/QacPasswordPage.ps1', 'qac/windows/QacAiPage.ps1', 'qac/install/Uninstall-QacWindows.ps1', 'qac/install/QacInstallCommon.ps1', 'qac/install/QacInstallWindow.ps1']) assert.ok(fs.existsSync(path.join(i, f)), 'missing ' + f);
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
    const lnk = path.join(sb.dir, 'Programs', 'Guard & Guide.lnk');
    assert.ok(fs.existsSync(lnk));
    const q = psCmd(". '" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'; Get-QacShortcutAppId; $s = (New-Object -ComObject WScript.Shell).CreateShortcut('" + lnk + "'); $s.TargetPath; $s.IconLocation", sb.env).stdout.split(/\r?\n/).filter(Boolean);
    assert.equal(q[0], 'QAC.ComputerUpdater');
    assert.equal(q[1], path.join(i, 'Guard and Guide.exe'));
    assert.equal(q[2], path.join(i, 'qac.ico') + ',0');
    // Apps & features entry.
    const reg = JSON.parse(psCmd("Get-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' | Select-Object DisplayName,DisplayVersion,Publisher,InstallLocation,UninstallString,QuietUninstallString,InstallDate,Comments,NoModify,EstimatedSize | ConvertTo-Json -Compress").stdout);
    assert.equal(reg.DisplayName, 'Guard & Guide');
    assert.equal(reg.Publisher, 'Craft and Logic Studio');
    assert.equal(reg.DisplayVersion, APP_VERSION);
    assert.equal(reg.UninstallString, '"' + path.join(i, 'Uninstall Guard and Guide.exe') + '" --uninstall');
    assert.equal(reg.QuietUninstallString, null, 'the uninstaller asks, so it is not listed as a quiet one');
    assert.equal(reg.InstallLocation, i);
    assert.match(reg.InstallDate, /^20\d{6}$/);
    assert.equal(reg.Comments, 'Checks this computer, helps keep it up to date, and teaches how to stay safe online.');
    assert.ok(reg.EstimatedSize > 0);
  } finally { sb.clean(); }
});

test('Windows: the reminder task XML runs the app with --reminder, monthly by default, or every day or week, not elevated, for any user', { skip: winOnly }, () => {
  const r = psCmd(". '" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'; Get-QacTaskXml 'C:\\Program Files\\A & B\\Guard and Guide.exe' 40");
  const xml = r.stdout;
  assert.match(xml, /<Command>C:\\Program Files\\A &amp; B\\Guard and Guide\.exe<\/Command>/);
  assert.match(xml, /<Arguments>--reminder<\/Arguments>/);
  assert.match(xml, /<ScheduleByMonth>\s*<DaysOfMonth><Day>28<\/Day><\/DaysOfMonth>/, 'the day is kept within 1-28');
  assert.match(xml, /<January \/>.*<December \/>/);
  assert.match(xml, /T10:00:00/);
  assert.match(xml, /<StartWhenAvailable>true<\/StartWhenAvailable>/, 'runs if missed');
  assert.match(xml, /<GroupId>S-1-5-32-545<\/GroupId>/, 'any signed-in user');
  assert.match(xml, /<RunLevel>LeastPrivilege<\/RunLevel>/, 'not elevated');
  assert.match(xml, /<ExecutionTimeLimit>P3D<\/ExecutionTimeLimit>/, 'a notice that nobody answers is there for days: Windows does not close it after an hour');
  assert.match(xml, /<Author>Craft and Logic Studio<\/Author>/);
  assert.match(xml, /<Description>Shows the reminder you chose in Guard &amp; Guide\. It never starts a check by itself\. To turn it off, open Guard &amp; Guide, then Settings\.<\/Description>/);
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
    psCmd("Set-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' -Name QuietUninstallString -Value 'from an earlier version'");
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8'), '{"reminder":false,"reminderDay":15}');
    assert.equal(fs.readFileSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json'), 'utf8'), '{"x":1}');
    assert.ok(fs.existsSync(path.join(sb.data, 'update.json')));
    assert.equal(fs.readFileSync(path.join(sb.install, 'Windows 11', 'setup.exe'), 'utf8'), 'keep me');
    assert.ok(!fs.existsSync(path.join(sb.install, 'app', 'old-file.js')));
    assert.equal(sha(read(path.join(sb.install, 'collect', 'Assess-Windows.ps1'))), sha(read(path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'))));
    assert.equal(psCmd("$e = Get-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "'; $e.DisplayVersion + '|' + $e.QuietUninstallString").stdout.trim(), APP_VERSION + '|');
    assert.deepEqual(fs.readdirSync(sb.install).filter((n) => n.startsWith('.')), [], 'nothing is left of the change-over');
  } finally { sb.clean(); }
});

// Holds a file open, sharing it for reading only, as a virus scan or a backup does. Returns what lets it go.
function holdOpen(sb, file) {
  const ready = path.join(sb.dir, 'held.txt');
  const child = spawn('powershell.exe', ['-NoProfile', '-Command', "$f = [IO.File]::Open('" + file + "', 'Open', 'Read', 'Read'); Set-Content -LiteralPath '" + ready + "' 'x'; Start-Sleep -Seconds 200"], { stdio: 'ignore', windowsHide: true });
  const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
  for (let i = 0; i < 300 && !fs.existsSync(ready); i++) sleep(200);
  assert.ok(fs.existsSync(ready), 'the file is held open');
  return () => {
    child.kill();
    for (let i = 0; i < 100; i++) { try { fs.closeSync(fs.openSync(file, 'r+')); break; } catch (e) { if (e.code === 'ENOENT') break; sleep(200); } }
    fs.rmSync(ready, { force: true });
  };
}
const everyFile = (dir) => fs.readdirSync(dir, { recursive: true, withFileTypes: true }).filter((e) => e.isFile()).map((e) => { const f = path.join(e.parentPath || e.path, e.name); return path.relative(dir, f) + ' ' + sha(read(f)); }).sort();

test('Windows: an update that cannot finish (a file of the program is in use) leaves the program that was there whole', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  let release = null;
  try {
    assert.equal(runInstall(sb).status, 0);
    // As if it were an earlier version: other files, one that the new one does not have.
    fs.writeFileSync(path.join(sb.install, 'collect', 'Assess-Windows.ps1'), 'earlier');
    fs.writeFileSync(path.join(sb.install, 'qac', 'windows', 'Earlier.ps1'), 'earlier');
    const before = everyFile(sb.install);
    // (in a folder that is changed over after another one)
    release = holdOpen(sb, path.join(sb.install, 'qac', 'shared', 'kb.json'));
    let r = runInstall(sb);
    assert.equal(r.status, 1, r.stdout + r.stderr);
    assert.match(r.stdout, /Failed: The program files could not be copied\. A file is in use by another program\. Restart the computer, then try again\./);
    assert.deepEqual(everyFile(sb.install), before, 'every file is as it was, and nothing else is there');
    release(); release = null;
    r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(path.join(sb.install, 'qac', 'windows', 'Earlier.ps1')));
    assert.equal(sha(read(path.join(sb.install, 'collect', 'Assess-Windows.ps1'))), sha(read(path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'))));
  } finally { if (release) release(); sb.clean(); }
});

// A virus scan or a backup can hold a file just when the old program goes back. Small stand-ins for the files, and a
// wait between two tries that takes no time: one file is in use from the start of the change-over, another from the
// first wait until wait number $free (0: all the time).
test('Windows: when an update fails, the old program goes back whole, or what could not go back is kept; a first install takes back what it put there', { skip: winOnly, timeout: 120000 }, () => {
  const dir = tmpdir('qac-back');
  try {
    const r = psCmd('. ' + COMMON + "; $inst = '" + dir + "\\pf'" + `
function Write-Set([string]$To, [string]$Word) { foreach ($f in 'collect\\rules.json', 'collect\\update\\x.ps1', 'qac\\kb.json', $script:QacExeName) { $t = Join-Path $To $f; [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($t)); [IO.File]::WriteAllText($t, $Word) } }
function Hold([string]$File) { [IO.File]::Open((Join-Path $inst $File), 'Open', 'Read', 'Read') }
function Copy-QacNewFiles([string]$Source, [string]$Install) { if (-not $first) { throw 'no room' }; Write-Set $Install 'new'; if ($first -ne 'none') { $script:held += Hold $first } }
function Start-Sleep { $script:waits++; if ($waits -eq 1) { $script:held += Hold $second }; if ($waits -eq $free) { $held[1].Dispose() } }
function Try-It([string]$Case, [string]$first, [string]$second, [int]$free) {
    $script:waits = 0; $script:held = @()
    $how = $(try { Copy-QacProgramFiles '' $inst; 'copied' } catch { 'failed' })
    $there = @(Get-ChildItem -LiteralPath $inst -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($inst.Length + 1) + '=' + [IO.File]::ReadAllText($_.FullName) } | Sort-Object)
    $Case + ': ' + $how + ': ' + ($there -join ' ')
    foreach ($h in $held) { $h.Dispose() }
}
Write-Set $inst 'old'
Try-It 'old, a while' 'qac\\kb.json' '.old\\collect\\rules.json' 12
Try-It 'old, all the time' 'qac\\kb.json' '.old\\collect\\rules.json'
Try-It 'then no room'
Try-It 'new, a while' '.new\\qac\\kb.json' 'collect\\rules.json' 12
Try-It 'new, all the time' '.new\\qac\\kb.json' 'collect\\rules.json'
Try-It 'then no room too'
Try-It 'nothing in use' 'none'
Remove-QacTree $inst
Try-It 'first install' '.new\\qac\\kb.json' 'collect\\rules.json' 12
Try-It 'first install, then no room'
'folder: ' + (Test-Path -LiteralPath $inst)`);
    const said = Object.fromEntries(r.stdout.trim().split(/\r?\n/).map((l) => [l.slice(0, l.indexOf(': ')), l.slice(l.indexOf(': ') + 2)]));
    const rest = (word) => ' Guard and Guide.exe=' + word + ' qac\\kb.json=' + word;
    const collect = (word, where) => (where || '') + 'collect\\rules.json=' + word + ' ' + (where || '') + 'collect\\update\\x.ps1=' + word;
    assert.deepEqual(said, {
      'old, a while': 'failed: ' + collect('old') + rest('old'),
      'old, all the time': 'failed: ' + collect('old', '.old\\') + rest('old'),
      'then no room': 'failed: ' + collect('old') + rest('old'),
      'new, a while': 'failed: .new\\qac\\kb.json=new ' + collect('old') + rest('old'),
      'new, all the time': 'failed: .new\\qac\\kb.json=new ' + collect('old', '.old\\') + ' ' + collect('new') + rest('old'),
      'then no room too': 'failed: ' + collect('old', '.old\\') + ' ' + collect('new') + rest('old'),
      'nothing in use': 'copied: ' + collect('new') + rest('new'),
      'first install': 'failed: .new\\qac\\kb.json=new',
      'first install, then no room': 'failed: ',
      folder: 'False',
    }, r.stderr);
  } finally { rm(dir); }
});

test('Windows: when a program of an earlier name cannot be updated, it keeps its past checks and settings', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  let release = null;
  try {
    const oldInst = path.join(sb.dir, 'Program Files', 'QAC Computer Guardian');
    const oldData = path.join(sb.dir, 'ProgramData', 'QAC Computer Guardian');
    fs.mkdirSync(oldInst, { recursive: true });
    fs.writeFileSync(path.join(oldInst, 'QAC Computer Guardian.exe'), 'old');
    fs.mkdirSync(path.join(oldData, 'checks', '2026-12-01 100000'), { recursive: true });
    fs.writeFileSync(path.join(oldData, 'checks', '2026-12-01 100000', 'scan.json'), '{"old":2}');
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{"reminder":true,"reminderDay":5}');
    // Something in the new folder that cannot go.
    const stuck = path.join(sb.install, '.new', 'stuck.txt');
    fs.mkdirSync(path.dirname(stuck), { recursive: true });
    fs.writeFileSync(stuck, 'x');
    release = holdOpen(sb, stuck);
    const r = runInstall(sb);
    assert.equal(r.status, 1, r.stdout + r.stderr);
    assert.match(r.stdout, /The program files could not be copied\./);
    assert.equal(fs.readFileSync(path.join(oldData, 'checks', '2026-12-01 100000', 'scan.json'), 'utf8'), '{"old":2}', 'back where the program that is still there reads them');
    assert.equal(JSON.parse(fs.readFileSync(path.join(oldData, 'settings.json'), 'utf8')).reminderDay, 5);
    assert.ok(!fs.existsSync(sb.data));
    assert.ok(fs.existsSync(path.join(oldInst, 'QAC Computer Guardian.exe')));
  } finally { if (release) release(); sb.clean(); }
});

test('Windows: the installer says in plain words why it stopped, and nothing is changed', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const src = built().win.replace(/'/g, "''");
    const said = (pre, env) => psCmd('. ' + COMMON + '; ' + pre + "; try { [void](Invoke-QacInstall '" + src + "'); 'installed' } catch { Get-QacErrorText $_ 'something else' }", Object.assign({}, sb.env, env)).stdout.trim();
    const old = 'Guard & Guide needs Windows 10 or 11 (64-bit). This computer has an older kind of Windows, so it cannot be installed here.';
    assert.equal(said('$null', { QAC_FAKE_BUILD: '9600' }), old, 'Windows 8.1');
    assert.equal(said('$null', { QAC_FAKE_BUILD: '7601' }), old, 'Windows 7');
    assert.equal(said('$null', { QAC_FAKE_FREE_BYTES: '1000' }), 'There is not enough room on this computer: Guard & Guide needs about 50 MB. Free up some space, then try again.');
    assert.equal(said("function Initialize-QacDataFolder { throw (New-Object IO.IOException 'raw words of Windows') }"), 'The folder for your checks could not be set up. Run the installer again.');
    assert.equal(said("function Copy-QacNewFiles { throw (New-Object IO.IOException 'raw words of Windows', 0x80070070) }"), 'The program files could not be copied. This computer\'s disk is full. Free up some space, then try again.');
    assert.equal(said("function Get-QacNewerInstalled { throw (New-Object IO.IOException 'raw words of Windows') }"), 'something else', 'Windows\' own words are never shown');
    assert.ok(!fs.existsSync(sb.install) && !fs.existsSync(sb.data), 'no program was installed, and no folder for its checks stays');
    assert.ok(!fs.existsSync(path.join(sb.dir, 'Programs', 'Guard & Guide.lnk')));
  } finally { sb.clean(); }
});

test('Windows: the box on the installer\'s first page decides about the reminder; the settings of an earlier install are kept', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const src = built().win.replace(/'/g, "''");
    const has = () => psCmd('. ' + COMMON + '; Test-QacHasSettings (Get-QacPaths)', sb.env).stdout.trim();
    assert.equal(has(), 'False', 'nothing is known yet: the box is shown');
    const r = psCmd('. ' + COMMON + "; (Invoke-QacInstall '" + src + "' $false $null '' $false).warnings -join '|'", sb.env);
    assert.equal(r.stdout.trim(), '', 'without the reminder nothing was asked of the Task Scheduler: ' + r.stdout + r.stderr);
    const settings = () => JSON.parse(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8'));
    assert.deepEqual(settings(), { reminder: false, reminderDay: 1 });
    assert.equal(has(), 'True', 'chosen before: not asked again');
    psCmd('. ' + COMMON + "; [void](Invoke-QacInstall '" + src + "' $false $null '' $true)", sb.env);
    assert.deepEqual(settings(), { reminder: false, reminderDay: 1 }, 'an update does not turn it on');
  } finally { sb.clean(); }
  const w = read(path.join(INSTALL, 'Install-QacWindows.ps1')).toString();
  assert.ok(w.includes("(El 'OptionCheck').Content = 'Remind me once a month to check this computer'"));
  assert.ok(w.includes("(El 'OptionText').Text = 'Everyone who uses this computer sees it. You can change this or turn it off in Settings.'"));
});

test('Windows: the installer says plainly when its files are missing or the app is open', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const bad = tmpdir('qac-bad');
  try {
    fs.mkdirSync(path.join(bad, 'qac', 'install'), { recursive: true });
    for (const f of ['Install-QacWindows.ps1', 'QacInstallCommon.ps1', 'QacInstallWindow.ps1']) fs.copyFileSync(path.join(INSTALL, f), path.join(bad, 'qac', 'install', f));
    const r = ps(['-File', path.join(bad, 'qac', 'install', 'Install-QacWindows.ps1'), '-Unattended'], sb.env);
    assert.equal(r.status, 1);
    assert.match(r.stdout, /Some of the installer's files are missing/);
    assert.ok(!fs.existsSync(sb.install), 'nothing was installed');
  } finally { rm(bad); sb.clean(); }
});

test('Windows: on Windows 10 the Windows 11 files are copied only when asked and when there is room', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const s = built();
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
    r = runInstall(sb, ['-CopyWindows11'], { QAC_FAKE_BUILD: '19045', QAC_FAKE_FREE_BYTES: '600000000', QAC_W11_ANY_DRIVE: '1' });
    assert.equal(r.status, 0, r.stdout);
    assert.match(r.stdout, /not enough room on this computer for the Windows 11 files/);
    assert.ok(!fs.existsSync(path.join(sb.install, 'Windows 11')));
    // Windows 10, asked, room: copied (without the note), and kept by the next upgrade.
    r = runInstall(sb, ['-CopyWindows11'], { QAC_FAKE_BUILD: '19045', QAC_W11_ANY_DRIVE: '1' });
    assert.equal(r.status, 0, r.stdout);
    assert.equal(fs.readFileSync(path.join(sb.install, 'Windows 11', 'sources', 'install.wim'), 'utf8'), 'wim');
    assert.ok(fs.existsSync(path.join(sb.install, 'Windows 11', 'setup.exe')));
    assert.ok(!fs.existsSync(path.join(sb.install, 'Windows 11', 'README.txt')));
    r = runInstall(sb, ['-CopyWindows11'], { QAC_FAKE_BUILD: '19045', QAC_W11_ANY_DRIVE: '1' });
    assert.match(r.stdout, /The Windows 11 files were already on this computer, so they were not copied again\./);
  } finally { rm(w11); sb.clean(); }
});

test('Windows: a copy of the Windows 11 files that was cut off or stopped never counts as a whole one', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const s = built();
  const w11 = path.join(s.out, 'Windows 11');
  const dest = path.join(sb.install, 'Windows 11');
  const on10 = Object.assign({}, sb.env, { QAC_FAKE_BUILD: '19045', QAC_W11_ANY_DRIVE: '1' });
  try {
    fs.mkdirSync(path.join(w11, 'sources'), { recursive: true });
    fs.writeFileSync(path.join(w11, 'setup.exe'), 'setup');
    // As large as the real one (over 2 GB). A sparse file: it takes no room on the disk.
    const wim = path.join(w11, 'sources', 'install.wim');
    fs.writeFileSync(wim, '');
    spawnSync('fsutil.exe', ['sparse', 'setflag', wim], { windowsHide: true });
    fs.truncateSync(wim, 2200 * 1024 * 1024);
    // Stopped by the person after its first part: nothing of it stays.
    const src = s.win.replace(/'/g, "''");
    const run = (pre, stop) => psCmd("$ErrorActionPreference = 'Stop'; . " + COMMON + '; $n = 0; $said = New-Object Collections.Generic.List[string]; ' + pre + "; $r = Invoke-QacInstall '" + src + "' $true { param($p, $t) if ($t -match 'Windows 11') { $said.Add($t) } } '' $false { $script:n++; $script:n -gt " + stop + ' }; $said; $r.warnings', on10).stdout.trim().split(/\r?\n/);
    const said = run('$null', 2);
    assert.match(said[0], /^Copying the Windows 11 files \(2.1 GB\)\. This can take a while$/, said.join('|'));
    assert.match(said[2], /^Copying the Windows 11 files \(4 MB of 2.1 GB\)$/, said.join('|'));
    assert.deepEqual(said.slice(3), ['You stopped the copying, so the Windows 11 files next to the installer were not copied.']);
    assert.deepEqual(fs.readdirSync(sb.install).filter((n) => /Windows 11/.test(n)), []);
    // The program is installed by then: a problem with these files is only something to know.
    assert.deepEqual(run("function Find-QacWindows11 { throw 'raw words' }", 0), ['The Windows 11 files could not be copied. Run the installer again to try once more.']);
    fs.writeFileSync(wim, 'the whole wim');
    const size = () => Number(psCmd("(Get-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "').EstimatedSize").stdout);
    const before = size();
    // The computer was switched off while an earlier version copied them (setup.exe is there, the big
    // file only in part), and while this one did (.part).
    fs.mkdirSync(path.join(dest, 'sources'), { recursive: true });
    fs.writeFileSync(path.join(dest, 'setup.exe'), 'setup');
    fs.writeFileSync(path.join(dest, 'sources', 'install.wim'), 'the wh');
    fs.mkdirSync(dest + '.part');
    fs.writeFileSync(path.join(dest + '.part', 'install.wim'), Buffer.alloc(5 * 1024 * 1024));
    const r2 = runInstall(sb, ['-CopyWindows11'], on10);
    assert.equal(r2.status, 0, r2.stdout + r2.stderr);
    assert.doesNotMatch(r2.stdout, /already on this computer/);
    assert.equal(fs.readFileSync(path.join(dest, 'sources', 'install.wim'), 'utf8'), 'the whole wim');
    assert.deepEqual(fs.readdirSync(sb.install).filter((n) => /Windows 11/.test(n)), ['Windows 11']);
    assert.equal(size(), before, 'neither they nor what was left count as the size of the app in the list of installed apps');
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
      fs.writeFileSync(path.join(sb.data, 'contact.json'), '{"name":"Pat Smith","email":"pat@example.com"}');
      // The way Apps & features starts it (one round without --uninstall: the file name alone means uninstall): the installed Uninstall exe, whose work goes on in a copy of the scripts elsewhere after it has ended.
      const exe = path.join(sb.install, 'Uninstall Guard and Guide.exe');
      const run = psCmd("$p = Start-Process -FilePath '" + exe + "' -ArgumentList " + (keep ? "'-KeepChecks'" : "'--uninstall','-RemoveChecks'") + ",'-Quiet' -PassThru -Wait; $p.ExitCode; Start-Sleep 1", sb.env);
      assert.equal(run.stdout.trim().split(/\r?\n/)[0], '0', run.stdout + run.stderr);
      // (the entry in the list goes last)
      psCmd("for ($i = 0; $i -lt 120 -and ((Test-Path -LiteralPath '" + sb.install + "') -or (Test-Path -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "')); $i++) { Start-Sleep -Milliseconds 500 }");
      assert.ok(!fs.existsSync(sb.install), 'program folder removed');
      assert.ok(!fs.existsSync(path.join(sb.dir, 'Programs', 'Guard & Guide.lnk')), 'shortcut removed');
      assert.equal(psCmd("Test-Path -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "'").stdout.trim(), 'False', 'Apps and features entry removed');
      assert.ok(!fs.existsSync(path.join(sb.data, 'settings.json')));
      assert.ok(!fs.existsSync(path.join(sb.data, 'lessons-progress.json')), 'lesson progress goes with the settings');
      assert.ok(!fs.existsSync(path.join(sb.data, 'contact.json')), 'who to ask for help goes too');
      if (keep) assert.ok(fs.existsSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json')), 'past checks kept');
      else assert.ok(!fs.existsSync(sb.data), 'past checks removed too');
    } finally { sb.clean(); }
  }
});

const COMMON = "'" + path.join(INSTALL, 'QacInstallCommon.ps1') + "'";

// "Need a hand?" is gone (2.6.3): versions before it could copy "QAC helper.json" (a name and a phone or
// email) into the install folder. An upgrade removes that file; a "QAC helper.json" beside the
// installer or in the folder above it is never read or copied, and is left as it is.
test('Windows: an install over an older version removes its "QAC helper.json"; one beside or above the installer is never copied', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const s = built();
  const beside = path.join(s.win, 'QAC helper.json');
  const top = path.join(s.out, 'QAC helper.json');
  const dest = path.join(sb.install, 'QAC helper.json');
  const json = '{"name":"Alex Example","contact":"alex@example.com"}';
  try {
    let r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    // What an older version left, and the owner's files beside and above the installer.
    fs.writeFileSync(dest, json);
    fs.writeFileSync(beside, json);
    fs.writeFileSync(top, json);
    r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(dest), 'the old helper file is removed from the install folder');
    assert.equal(fs.readFileSync(beside, 'utf8'), json, 'the file beside the installer is left as it is');
    assert.equal(fs.readFileSync(top, 'utf8'), json, 'the file above the installer is left as it is');
    assert.ok(fs.existsSync(path.join(sb.install, 'Guard and Guide.exe')), 'the install itself went on');
  } finally { rm(beside); rm(top); sb.clean(); }
});

test('Windows: removing the old helper file never follows a link, and nothing there is fine', { skip: winOnly, timeout: 120000 }, () => {
  const dir = tmpdir('qac-oldhelper');
  try {
    const inst = path.join(dir, 'inst');
    fs.mkdirSync(inst);
    const f = path.join(inst, 'QAC helper.json');
    fs.writeFileSync(f, '{"name":"Alex Example","contact":"alex@example.com"}');
    let r = psCmd('. ' + COMMON + "; Remove-QacOldHelper '" + inst + "'; Remove-QacOldHelper '" + inst + "'; 'done'");
    assert.match(r.stdout, /done/, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(f), 'removed; a second time, with nothing there, is fine');
    // A link in its place is removed itself, never what it points to.
    const target = path.join(dir, 'elsewhere.json');
    fs.writeFileSync(target, 'keep me');
    const mk = spawnSync('cmd.exe', ['/c', 'mklink', f, target], { encoding: 'utf8' });
    if (mk.status === 0) {
      r = psCmd('. ' + COMMON + "; Remove-QacOldHelper '" + inst + "'; 'done'");
      assert.match(r.stdout, /done/, r.stdout + r.stderr);
      assert.ok(!fs.existsSync(f), 'the link is gone');
      assert.equal(fs.readFileSync(target, 'utf8'), 'keep me', 'what it pointed to is left alone');
    }
  } finally { rm(dir); }
  // The installer reads no helper file any more, and the old program folder's one is not moved over.
  const common = read(path.join(INSTALL, 'QacInstallCommon.ps1')).toString();
  assert.doesNotMatch(common, /Read-QacHelper|Copy-QacHelper|ConvertTo-QacHelperText/);
  assert.match(common, /try \{ Remove-QacOldHelper \$p\.Install \} catch \{ \}/, 'quietly, never stopping the install');
  assert.doesNotMatch(common, /foreach \(\$n in 'Windows 11', \$script:QacOldHelperName\)/);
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
  assert.equal(l[0], path.join(process.env.ProgramFiles || 'C:\\Program Files', 'Guard and Guide'), r.stdout + r.stderr);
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
    assert.ok(fs.existsSync(path.join(sb.install, 'Guard and Guide.exe')));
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
  assert.match(t, /a2\.Append\(" -From "\)\.Append\(Quote\(dir\)\)/, 'the Windows 11 files are looked for where the exe was started from');
});

test('Windows: the installer exe copied on its own (renamed, nothing beside it) installs, and removes what it unpacked', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  const lone = path.join(sb.dir, 'Downloads');
  try {
    fs.mkdirSync(lone, { recursive: true });
    const exe = path.join(lone, 'setup copy.exe');
    fs.copyFileSync(path.join(INSTALL, INSTALLER), exe);
    // C:\Windows\Temp cannot be listed by an ordinary user: the folder is read from the running
    // install script's command line, then checked by its exact path.
    const script = "$p = Start-Process -FilePath '" + exe.replace(/'/g, "''") + "' -ArgumentList '-Unattended' -PassThru; $seen = ''; $from = $false\n" +
      "while (-not $p.HasExited) { foreach ($c in @(Get-CimInstance Win32_Process -Filter \"ParentProcessId = $($p.Id)\" -ErrorAction SilentlyContinue)) { if (-not $seen -and $c.CommandLine -match '-File \"?(.:\\\\Windows\\\\Temp\\\\GuardAndGuide-install-[0-9a-f]{32})\\\\qac\\\\install\\\\Install-QacWindows\\.ps1') { $seen = $Matches[1]; $from = $c.CommandLine.Contains('-From') } }; Start-Sleep -Milliseconds 100 }\n" +
      "$p.WaitForExit(); Start-Sleep -Milliseconds 500; 'exit=' + $p.ExitCode; 'seen=' + $seen; 'from=' + $from; 'left=' + [bool]($seen -and (Test-Path -LiteralPath $seen))";
    const r = psCmd(script, sb.env);
    assert.match(r.stdout, /exit=0/, r.stdout + r.stderr);
    assert.match(r.stdout, /seen=.:\\Windows\\Temp\\GuardAndGuide-install-[0-9a-f]{32}/i, 'it ran from a folder it unpacked');
    assert.match(r.stdout, /from=True/);
    assert.match(r.stdout, /left=False/, 'the unpacked folder is gone');
    for (const f of ['Guard and Guide.exe', 'Uninstall Guard and Guide.exe', 'qac/windows/QacApp.ps1', 'collect/Assess-Windows.ps1', 'qac/shared/kb.json']) assert.ok(fs.existsSync(path.join(sb.install, f)), f);
    assert.deepEqual(fs.readdirSync(lone).sort(), ['setup copy.exe'], 'nothing written beside the exe');
  } finally { sb.clean(); }
});

test('Windows: the installer exe works out "uninstall" from its own file name, and cleans up only its own temporary copy', () => {
  const t = read(path.join(ROOT, 'tools', 'qac-installer', 'Installer.cs')).toString();
  assert.match(t, /StartsWith\("Uninstall"/, 'a file named Uninstall... means uninstall');
  assert.doesNotMatch(t, /from-temp|\bself, Path\.Combine/, 'the exe takes no folder to clean up from outside, and no copy of itself runs');
  assert.match(t, /UninstallPrefix = "GuardAndGuide-uninstall-";/, 'the name that Remove-QacTempCopy looks for (the next test)');
  assert.match(t, /Directory\.CreateDirectory\(temp, LockedDown\(\)\)/, 'the temporary copy is made in one step with its final, locked-down permissions');
  assert.doesNotMatch(t, /GetTempPath/, 'the temporary copy is not in a folder an ordinary user can write to');
  assert.match(t, /Windows[\s\S]{0,80}Temp|SpecialFolder\.Windows/, 'the temporary copy is under the Windows folder');
});

test('Windows: the uninstaller removes its temporary copy itself, only a folder with exactly such a name, directly in C:\\Windows\\Temp', { skip: winOnly, timeout: 120000 }, () => {
  const dir = tmpdir('qac-tempcopy');
  const id = crypto.randomBytes(16).toString('hex');
  const right = path.join(process.env.SystemRoot, 'Temp', 'GuardAndGuide-uninstall-' + id);
  const others = [path.join(dir, 'ordinary'), path.join(dir, 'GuardAndGuide-uninstall-' + id), right + '-other', path.join(process.env.SystemRoot, 'Temp', 'GuardAndGuide-uninstall-' + id.slice(1)), path.join(right + 'x', 'GuardAndGuide-uninstall-' + id)];
  try {
    for (const d of [right].concat(others)) { fs.mkdirSync(d, { recursive: true }); fs.writeFileSync(path.join(d, 'note.txt'), 'x'); }
    // An ordinary user cannot list C:\Windows\Temp, but can look at a folder they made there.
    const r = psCmd('. ' + COMMON + '; ' + [right].concat(others).map((d) => "Remove-QacTempCopy '" + d + "'").join('; ') + "; 'done'");
    assert.match(r.stdout, /done/, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(right), 'its own copy is gone');
    for (const d of others) assert.ok(fs.existsSync(path.join(d, 'note.txt')), 'left alone: ' + d);
  } finally { rm(dir); for (const d of [right].concat(others.slice(2, 4), right + 'x')) rm(d); }
});

test('Windows: the uninstaller never cleans up an ordinary folder it is started from', { skip: winOnly, timeout: 120000 }, () => {
  const sb = sandbox();
  const scratch = tmpdir('qac-scratch');
  try {
    assert.equal(runInstall(sb).status, 0);
    // A copy of the uninstaller exe in a scratch folder, started the way the temporary copy would be.
    fs.copyFileSync(path.join(sb.install, 'Uninstall Guard and Guide.exe'), path.join(scratch, 'Uninstall Guard and Guide.exe'));
    fs.mkdirSync(path.join(scratch, 'qac', 'install'), { recursive: true });
    for (const f of fs.readdirSync(INSTALL).filter((x) => x.endsWith('.ps1'))) fs.copyFileSync(path.join(INSTALL, f), path.join(scratch, 'qac', 'install', f));
    fs.writeFileSync(path.join(scratch, 'note.txt'), 'still here');
    const run = psCmd("$p = Start-Process -FilePath '" + path.join(scratch, 'Uninstall Guard and Guide.exe') + "' -ArgumentList '--uninstall','-RemoveChecks','-Quiet' -PassThru -Wait; for ($i = 0; $i -lt 60 -and (Test-Path -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "'); $i++) { Start-Sleep -Milliseconds 500 }; Start-Sleep 2; $p.ExitCode", sb.env);
    assert.ok(!fs.existsSync(sb.install), 'it did its work: ' + run.stdout + run.stderr);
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
      assert.equal(psCmd("[IO.File]::GetLastWriteTime('" + path.join(t, 'scan.json') + "').Year").stdout.trim(), String(new Date().getFullYear()), 'and when it was saved, for a name in another calendar');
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

test('Windows: the uninstaller also removes what the updates from the PC maker downloaded, only from a folder that nobody else can change', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  let release = null;
  try {
    assert.equal(runInstall(sb).status, 0);
    const pd = path.dirname(sb.data);
    const own = path.join(pd, 'QacCoreLenovo'), open = path.join(pd, 'QacCoreDell'), link = path.join(pd, 'QacCoreHP'), target = path.join(sb.dir, 'elsewhere');
    for (const d of [path.join(own, 'PayloadCache'), open, target]) { fs.mkdirSync(d, { recursive: true }); fs.writeFileSync(path.join(d, 'driver.exe'), 'x'); }
    // The permissions the app gives it (lenovo_client_update.ps1: others may read and start what is in it), and in a test this person's own.
    const acl = psCmd("$me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value; icacls.exe '" + own + "' /inheritance:r /grant '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' ('*' + $me + ':(OI)(CI)F') | Out-Null; $LASTEXITCODE; New-Item -ItemType Junction -Path '" + link + "' -Target '" + target + "' | Out-Null");
    assert.equal(acl.stdout.trim(), '0', acl.stdout + acl.stderr);
    const uninstall = (keep) => psCmd('. ' + COMMON + '; $r = Invoke-QacUninstall ' + keep + "; @([string]$r.done; $r.warnings) -join '|'", sb.env).stdout.trim();
    // Also when the past checks are kept. One that is in use is for the next time.
    release = holdOpen(sb, path.join(own, 'PayloadCache', 'driver.exe'));
    assert.equal(uninstall('$true'), 'False|Some of the downloaded updates could not be removed from ' + own + '.');
    release(); release = null;
    assert.equal(uninstall('$true'), 'True');
    assert.ok(!fs.existsSync(own), 'the packages are gone');
    assert.ok(fs.existsSync(path.join(open, 'driver.exe')), 'a folder that others can change is left as it is');
    assert.ok(!fs.existsSync(link) && fs.existsSync(path.join(target, 'driver.exe')), 'a link goes, never what it points to');
  } finally { if (release) release(); sb.clean(); }
});

test('Windows: an uninstall that a file in use stops keeps its place in the list of installed apps, and finishes when it is run again', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  let release = null;
  try {
    assert.equal(runInstall(sb).status, 0);
    release = holdOpen(sb, path.join(sb.install, 'collect', 'UpdateCore.ps1'));
    const exe = path.join(sb.install, 'Uninstall Guard and Guide.exe');
    const un = (q) => ps(['-File', path.join(sb.install, 'qac', 'install', 'Uninstall-QacWindows.ps1')].concat(q), sb.env);
    const listed = () => psCmd("Test-Path -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "'").stdout.trim();
    let r = un(['-Quiet']);
    assert.equal(r.status, 1, r.stdout + r.stderr);
    assert.match(r.stdout, /Warning: Some of the program's files could not be removed from /);
    assert.match(r.stdout, /Not fully removed yet\. Restart the computer, then remove it again: open Windows Settings, then Apps, then Installed apps \(on Windows 10: Apps & features\)\./);
    assert.equal(listed(), 'True', 'it can be removed again from Windows Settings');
    assert.ok(fs.existsSync(exe) && fs.existsSync(path.join(sb.install, 'qac', 'install', 'QacInstallWindow.ps1')), 'with an uninstaller that still works');
    // One file in use does not stop the rest.
    for (const gone of ['Guard and Guide.exe', 'qac/windows', 'qac/shared', 'collect/Assess-Windows.ps1', 'collect/WindowParts.ps1']) assert.ok(!fs.existsSync(path.join(sb.install, gone)), gone + ' is still there');
    release(); release = null;
    r = un(['-Quiet']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(sb.install) && !fs.existsSync(sb.data));
    assert.equal(listed(), 'False');
  } finally { if (release) release(); sb.clean(); }
});

test('Windows: the uninstaller asks about the past checks only when there are some, keeps them unless told otherwise, and says "kept" only when some are left', { skip: winOnly, timeout: 240000 }, () => {
  for (const checks of [true, false]) {
    const sb = sandbox();
    try {
      assert.equal(runInstall(sb).status, 0);
      if (checks) { fs.mkdirSync(path.join(sb.data, 'checks', '2026-12-01 100000')); fs.writeFileSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json'), '{}'); }
      assert.equal(psCmd('. ' + COMMON + '; Test-QacHasChecks (Get-QacPaths)', sb.env).stdout.trim(), checks ? 'True' : 'False');
      if (checks) {
        // The window as it opens, Remove pressed (-AutoStart): the box is ticked.
        const w = ps(['-File', path.join(sb.install, 'qac', 'install', 'Uninstall-QacWindows.ps1'), '-AutoStart'], sb.env);
        assert.equal(w.status, 0, w.stdout + w.stderr);
        assert.ok(fs.existsSync(path.join(sb.data, 'checks', '2026-12-01 100000', 'scan.json')));
      } else {
        const r = psCmd('. ' + COMMON + '; $r = Invoke-QacUninstall $true; [string]$r.done + $r.keptChecks', sb.env);
        assert.equal(r.stdout.trim(), 'TrueFalse', r.stdout + r.stderr);
        assert.ok(!fs.existsSync(sb.data), 'no empty folder stays');
      }
      assert.ok(!fs.existsSync(sb.install));
    } finally { sb.clean(); }
  }
  const t = read(path.join(INSTALL, 'Uninstall-QacWindows.ps1')).toString();
  assert.doesNotMatch(t, /MessageBox/, 'no Yes/No box where No deletes');
  assert.ok(t.includes("(El 'OptionCheck').Content = 'Keep my past checks, in case I install it again'"));
});

test('Windows: when elevated, the install, data and Start menu folders do not come from environment variables', { skip: !onWindows && 'Windows only' }, () => {
  const evil = { ProgramFiles: 'C:\\evil\\pf', ProgramW6432: 'C:\\evil\\pf64', ProgramData: 'C:\\evil\\pd' };
  const r = psCmd(". " + COMMON + "; $script:QacIsAdmin = $true; $p = Get-QacPaths; $p.Install; $p.Data; $p.StartMenuDir", evil);
  const l = r.stdout.split(/\r?\n/).filter(Boolean);
  assert.ok(l.length === 3 && l.every((x) => !/evil/i.test(x)), r.stdout + r.stderr);
  assert.match(l[0], /^[A-Za-z]:\\Program Files\\Guard and Guide$/);
  assert.match(l[1], /ProgramData\\Guard and Guide$/i);
  assert.match(l[2], /Start Menu\\Programs$/i);
  const src = read(path.join(INSTALL, 'QacInstallCommon.ps1')).toString();
  assert.doesNotMatch(src, /\$env:(ProgramFiles|ProgramW6432|ProgramData|SystemRoot|windir)/i, 'no environment variable for those folders');
});

test('Windows: the installer exe starts an elevated PowerShell with a clean environment', () => {
  const t = read(path.join(ROOT, 'tools', 'qac-installer', 'Installer.cs')).toString();
  assert.match(t, /if \(IsAdmin\(\)\) \{ CleanEnvironment\(psi\); \}\s*using \(Process p = Process\.Start\(psi\)\)/);
  // The only programs it starts: that PowerShell, and itself again for the permission.
  assert.equal((t.match(/Process\.Start\(/g) || []).length, 1);
  assert.deepEqual(read(path.join(ROOT, 'tools', 'qac-launcher', 'Dialogs.cs')).toString().match(/Process\.Start\(.*/g).map((l) => l.trim()), ['Process.Start(up);']);
  assert.match(t, /StartsWith\("QAC_"\)/, 'every QAC_ setting is dropped');
  for (const v of ['SystemRoot', 'windir', 'ProgramFiles', 'ProgramData', 'Path', 'PSModulePath']) assert.match(t, new RegExp('env\\["' + v + '"\\]'), v);
});

test('Windows: the data folder is set up before the program is copied', () => {
  const t = read(path.join(INSTALL, 'QacInstallCommon.ps1')).toString();
  const at = ['Initialize-QacDataFolder $p.Data (', 'Copy-QacProgramFiles $Source $p.Install }'].map((x) => t.indexOf(x));
  assert.ok(at[0] > 0 && at[0] < at[1], 'data folder first');
});

test('Windows: the install window and uninstall window code have no console and no network', () => {
  for (const f of ['Install-QacWindows.ps1', 'Uninstall-QacWindows.ps1', 'QacInstallCommon.ps1', 'QacInstallWindow.ps1']) {
    const t = read(path.join(INSTALL, f)).toString();
    assert.doesNotMatch(t, /Invoke-WebRequest|Invoke-RestMethod|WebClient|curl |Read-Host|Write-Host/, f);
  }
  const w = read(path.join(INSTALL, 'Install-QacWindows.ps1')).toString();
  assert.match(read(path.join(INSTALL, 'QacInstallWindow.ps1')).toString(), /WindowParts\.ps1/, 'uses the shared window parts');
  assert.match(w, /Open Guard & Guide/);
  assert.match(w, /ProcessStartInfo \$paths\.Exe\r?\n\s+\$start\.UseShellExecute = \$false/, 'it opens the app directly, never by Windows\' file types, which any program can change');
  assert.ok(w.includes("'Guard & Guide checks this computer, helps keep it up to date, and teaches how to stay safe online. It is free, with no ads and nothing to buy.'"));
  // Esc closes both windows, Enter installs; removing needs a click (or Tab and Space).
  assert.match(read(path.join(INSTALL, 'QacInstallWindow.ps1')).toString(), /x:Name="BtnSecondary"[^>]* IsCancel="True"/);
  assert.match(w, /\(El 'BtnPrimary'\)\.IsDefault = \$true/);
  assert.doesNotMatch(read(path.join(INSTALL, 'Uninstall-QacWindows.ps1')).toString(), /IsDefault/);
});

test('Windows: pictures of the pages of the installer and the uninstaller can be made', { skip: winOnly, timeout: 240000 }, () => {
  const dir = tmpdir('qac-shot');
  try {
    const pages = ['welcome', 'welcome-plain', 'welcome-upgrade', 'welcome-rename', 'welcome-same', 'welcome-newer', 'working', 'done', 'done-rename', 'done-warn', 'error'].map((p) => ['Install', p, ['-Source', ROOT]])
      .concat(['ask', 'working', 'done', 'done-left', 'error'].map((p) => ['Uninstall', p, []]));
    for (const [which, page, more] of pages) {
      const png = path.join(dir, which + '-' + page + '.png');
      const r = ps(['-File', path.join(INSTALL, which + '-QacWindows.ps1'), '-Preview', page, '-SavePng', png].concat(more));
      assert.equal(r.status, 0, which + ' ' + page + r.stdout + r.stderr);
      const b = read(png);
      assert.equal(b.slice(1, 4).toString(), 'PNG');
      assert.ok(b.readUInt32BE(16) >= 500 && b.readUInt32BE(20) >= 250, page + ' size');
    }
  } finally { rm(dir); }
});

// ---- Mac ------------------------------------------------------------------------------------------------

const MAC_FILES = ['install-qac-mac.sh', 'uninstall-qac-mac.sh'].map((f) => path.join(INSTALL, f))
  .concat([path.join(INSTALL, 'Install Guard & Guide.app', 'Contents', 'MacOS', 'Install Guard and Guide'), path.join(INSTALL, 'Install Guard & Guide.app', 'Contents', 'Info.plist')]);

test('Mac installer files are plain ASCII, LF line endings, no tabs', () => {
  for (const f of MAC_FILES) {
    const b = read(f);
    assert.ok(!b.some((x) => x > 127), path.basename(f) + ' has non-ASCII bytes');
    assert.ok(!b.includes(13), path.basename(f) + ' has carriage returns');
    assert.ok(!b.includes(9), path.basename(f) + ' has tabs');
  }
});

test('the Mac installer app opens with no Terminal and the right icon', () => {
  const app = path.join(INSTALL, 'Install Guard & Guide.app', 'Contents');
  assert.equal(sha(read(path.join(app, 'Resources', 'AppIcon.icns'))), sha(read(path.join(BRAND, 'QAC.icns'))));
  const plist = read(path.join(app, 'Info.plist')).toString();
  assert.match(plist, /<key>CFBundleExecutable<\/key>\s*<string>Install Guard and Guide<\/string>/);
  assert.match(plist, /<key>CFBundleName<\/key>\s*<string>Install Guard &amp; Guide<\/string>/);
  assert.ok(!/&(?!amp;|lt;|gt;)/.test(plist), 'every & in the Info.plist is written &amp;');
  assert.match(plist, /<key>CFBundleIconFile<\/key>\s*<string>AppIcon<\/string>/);
  assert.match(plist, /com\.qac\.macupdater\.installer/);
  const launcher = read(path.join(app, 'MacOS', 'Install Guard and Guide')).toString();
  assert.match(launcher, /^#!\/bin\/bash/);
  assert.match(launcher, /qac\/install\/install-qac-mac\.sh/);
  assert.ok(!fs.existsSync(path.join(ROOT, 'apps', 'install', 'Install Guard & Guide.command')), 'no Terminal launcher');
  const sh = read(path.join(INSTALL, 'install-qac-mac.sh')).toString();
  assert.doesNotMatch(sh, /open -a Terminal|tell application "Terminal"/);
  assert.match(sh, /qac\/mac\/bin\/\$APP_NAME/);
  assert.match(sh, /ditto/);
  // The download mark goes only when the Mac's own check accepts the app, and nothing is signed again.
  assert.match(sh, /if \/usr\/sbin\/spctl --assess --type execute "\$NEW" > \/dev\/null 2>&1; then\n  \/usr\/bin\/xattr -dr com\.apple\.quarantine "\$NEW"/);
  assert.equal((sh.match(/xattr/g) || []).length, 1);
  assert.doesNotMatch(sh, /codesign [^\n]*--(force|sign)/);
  assert.doesNotMatch(sh, /build-app\.sh|osacompile/, 'nothing is built on the Mac');
  assert.match(sh, /com\.qac\.macupdater\.reminder/);
  assert.match(plist, new RegExp('<key>NSHumanReadableCopyright</key>\\s*<string>Copyright \\(c\\) ' + RELEASE_YEAR + ' Craft and Logic Studio\\. MIT License\\.</string>'));
  // The dialogs show the logo in the installer app (in the uninstaller a copy, because the app goes), and
  // the names of their buttons are apart at |, because one of them has a comma.
  assert.ok(sh.includes('"$SRC/AppIcon.icns"'));
  const un = read(path.join(INSTALL, 'uninstall-qac-mac.sh')).toString();
  assert.ok(un.indexOf('cp "$APP/Contents/Resources/AppIcon.icns" "$QAC_UNINSTALL_COPY/"') < un.indexOf('rm -rf "$APP"') && un.includes('"$QAC_UNINSTALL_COPY/AppIcon.icns"'));
  assert.ok(un.includes('"Cancel|Remove everything|Remove, keep my checks" "Remove, keep my checks"'));
});

test('Mac scripts have valid bash syntax', { skip: bashOnly }, () => {
  for (const f of MAC_FILES.slice(0, 3)) {
    const r = spawnSync('bash', ['-n', f], { encoding: 'utf8' });
    assert.equal(r.status, 0, path.basename(f) + ': ' + r.stderr);
  }
});

function macSandbox() {
  const dir = tmpdir('qac-macinst');   // (never qac-mac-...: the app clears left work folders of that name when it starts)
  const src = path.join(dir, 'Guard and Guide');
  fs.mkdirSync(path.join(src, 'qac', 'install'), { recursive: true });
  for (const f of ['install-qac-mac.sh', 'uninstall-qac-mac.sh']) fs.copyFileSync(path.join(INSTALL, f), path.join(src, 'qac', 'install', f));
  // A stand-in for the prebuilt app (apps/mac/bin/Guard & Guide.app).
  const pre = path.join(src, 'qac', 'mac', 'bin', 'Guard & Guide.app', 'Contents');
  fs.mkdirSync(path.join(pre, 'MacOS'), { recursive: true });
  fs.mkdirSync(path.join(pre, 'Resources', 'collect'), { recursive: true });
  fs.writeFileSync(path.join(pre, 'MacOS', 'Guard and Guide'), '#!/bin/bash\nexit 0\n');
  fs.writeFileSync(path.join(pre, 'Resources', 'collect', 'assess-mac.sh'), '# stand-in\n');
  fs.writeFileSync(path.join(pre, 'Info.plist'), '<plist/>\n');
  fs.mkdirSync(path.join(pre, 'Resources', 'qac', 'mac'), { recursive: true });
  fs.copyFileSync(path.join(ROOT, 'apps', 'mac', 'reminder.sh'), path.join(pre, 'Resources', 'qac', 'mac', 'reminder.sh'));
  // On a Mac the installer looks at the app's signature: sign it, and again after a change.
  const seal = () => { if (process.platform === 'darwin') assert.equal(spawnSync('/usr/bin/codesign', ['--force', '--deep', '--sign', '-', path.dirname(pre)]).status, 0); };
  seal();
  const env = { QAC_APPS_DIR: path.join(dir, 'Applications'), QAC_AGENTS_DIR: path.join(dir, 'LaunchAgents'), QAC_DATA_DIR: path.join(dir, 'Support', 'Guard and Guide'), QAC_NO_GUI: '1' };
  return { dir, src, pre: path.dirname(pre), seal, env, app: path.join(dir, 'Applications', 'Guard & Guide.app'), plist: path.join(dir, 'LaunchAgents', 'com.qac.macupdater.reminder.plist'), uninstall: path.join(dir, 'Support', 'Guard and Guide', 'uninstall-qac-mac.sh') };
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
  assert.match(read(path.join(ROOT, 'apps', 'mac', 'bin', 'Guard & Guide.app', 'Contents', 'Info.plist')).toString(), new RegExp('<key>CFBundleVersion</key>\\s*<string>' + KV_RX + '</string>'));
});

test('Mac: on a Mac older than 10.12 the installer stops and says why; 10.12 and newer install', { skip: bashOnly }, () => {
  for (const [osv, ok] of [['10.11.6', false], ['10.9', false], ['10.8.5', false], ['10.12.6', true], ['10.15.7', true], ['26.1', true]]) {
    const m = macSandbox();
    try {
      const r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], Object.assign({ QAC_MACOS_VERSION: osv }, m.env));
      if (ok) {
        assert.equal(r.status, 0, osv + ': ' + r.stdout + r.stderr);
        assert.ok(fs.existsSync(m.app), osv + ': installed');
      } else {
        assert.equal(r.status, 1, osv);
        assert.ok(r.stderr.includes('Guard & Guide needs macOS Sierra (10.12) or newer. This Mac has ' + osv + ', so it cannot be installed here.'), osv + ': ' + r.stderr);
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
    assert.deepEqual(fs.readdirSync(path.join(m.app, 'Contents', 'Resources')).sort(), ['collect', 'qac'], 'nothing was added inside the app');
    assert.ok(!fs.readdirSync(m.env.QAC_APPS_DIR).some((n) => n.startsWith('.')), 'no half-copied leftovers');
    assert.ok(fs.existsSync(m.uninstall), 'the uninstaller is in the data folder');
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), 'utf8')), { reminder: true, reminderDay: 1 });
    assert.ok(fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'checks')));
    const plist = fs.readFileSync(m.plist, 'utf8');
    assert.match(plist, /<string>com\.qac\.macupdater\.reminder<\/string>/);
    assert.match(plist, /<string>--reminder<\/string>/);
    assert.match(plist, /<key>Day<\/key>\s*<integer>1<\/integer>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.match(plist, /<string>[^<]*\/Guard &amp; Guide\.app(\/Contents\/MacOS\/Guard and Guide)?<\/string>/);

    // Upgrade in place: old program replaced, settings and checks kept, reminder day honoured.
    fs.writeFileSync(path.join(m.app, 'Contents', 'Resources', 'old-file'), 'old');
    fs.writeFileSync(path.join(m.pre, 'Contents', 'Resources', 'collect', 'assess-mac.sh'), '# newer\n');
    m.seal();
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

    // Who to ask for help (Settings): an install over this one leaves it as it is.
    const contact = path.join(m.env.QAC_DATA_DIR, 'contact.json');
    fs.writeFileSync(contact, '{"name":"Pat Smith","email":"pat@example.com"}');
    assert.equal(bash(inst, [], m.env).status, 0);
    assert.equal(fs.readFileSync(contact, 'utf8'), '{"name":"Pat Smith","email":"pat@example.com"}');

    // Uninstall with the one in the data folder (as Settings does), keeping the checks.
    fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'lessons-progress.json'), '{"done":["voice"]}');
    r = bash(m.uninstall, ['--quiet', '--keep-checks'], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(r.stderr, 'Guard & Guide has been removed. Your past checks were kept on this Mac.\n');
    assert.ok(!fs.existsSync(m.app) && !fs.existsSync(m.plist));
    assert.ok(fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'checks', '2026-12-01 100000', 'scan.json')), 'past checks kept');
    assert.ok(!fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'settings.json')) && !fs.existsSync(m.uninstall));
    assert.ok(!fs.existsSync(path.join(m.env.QAC_DATA_DIR, 'lessons-progress.json')), 'lesson progress goes with the settings');
    assert.ok(!fs.existsSync(contact), 'who to ask for help goes too');
    // And once more, removing everything, with a copy that an update had to leave in Applications (hidden).
    assert.equal(bash(inst, [], m.env).status, 0);
    fs.mkdirSync(path.join(m.env.QAC_APPS_DIR, '.Guard & Guide.old-1766500000-123.app', 'Contents'), { recursive: true });
    r = bash(m.uninstall, ['--quiet'], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(r.stderr, 'Guard & Guide has been removed.\n');
    assert.ok(!fs.existsSync(m.env.QAC_DATA_DIR), 'everything removed');
    assert.deepEqual(fs.readdirSync(m.env.QAC_APPS_DIR), []);
    // Nothing is said to be kept when there was no check.
    assert.equal(bash(inst, [], m.env).status, 0);
    r = bash(m.uninstall, ['--quiet', '--keep-checks'], m.env);
    assert.equal(r.stderr, 'Guard & Guide has been removed.\n');
    assert.ok(!fs.existsSync(m.env.QAC_DATA_DIR), 'no empty folder stays');
    // An app that was moved out of Applications is still there, and the message says so.
    assert.equal(bash(inst, [], m.env).status, 0);
    fs.renameSync(m.app, path.join(m.dir, 'Guard & Guide.app'));
    r = bash(m.uninstall, ['--quiet'], m.env);
    assert.equal(r.status, 0);
    assert.equal(r.stderr, 'The reminder and settings of Guard & Guide have been removed. The app itself is not in your Applications folder: to finish, drag it to the Trash.\n');
  } finally { rm(m.dir); }
});

// What each dialog says: with no dialogs (QAC_NO_GUI) the words go to the error output.
test('Mac: the installer says what it does, by the name the person knows, and why it stopped', { skip: bashOnly }, () => {
  const m = macSandbox();
  const inst = path.join(m.src, 'qac', 'install', 'install-qac-mac.sh');
  const by = '\n\nVersion ' + APP_VERSION + '. Made by Craft and Logic Studio.\n';
  try {
    let r = bash(inst, [], m.env);
    assert.equal(r.stderr, 'Guard & Guide checks this Mac, helps keep it up to date, and teaches how to stay safe online. It is free, with no ads and nothing to buy.\n\n' +
      '- It adds the app and a reminder. You can remove them any time in the app, under Settings.\n' +
      '- Once a month, it reminds you to check this Mac. You can change this or turn it off in Settings.\n' +
      '- Your check results stay on this Mac. They are never sent anywhere.\n\n' +
      'Free to use and share, under the MIT License.' + by +
      'Guard & Guide is installed. You can find it in your Applications folder.\n');
    const info = (id, v) => '<plist><dict><key>CFBundleIdentifier</key><string>' + id + '</string><key>CFBundleShortVersionString</key><string>' + v + '</string></dict></plist>\n';
    fs.writeFileSync(path.join(m.app, 'Contents', 'Info.plist'), info('com.qac.macupdater', '1.0.0'));
    r = bash(inst, [], m.env);
    assert.equal(r.stderr, 'Guard & Guide is already on this Mac. This will update it. Your settings and past checks are kept.' + by + 'Guard & Guide is updated. You can find it in your Applications folder.\n');
    // Only an earlier name is there: nobody has seen "Guard & Guide" yet.
    rm(m.app);
    fs.mkdirSync(path.join(m.env.QAC_APPS_DIR, 'QAC Mac Guardian.app', 'Contents'), { recursive: true });
    fs.writeFileSync(path.join(m.env.QAC_APPS_DIR, 'QAC Mac Guardian.app', 'Contents', 'Info.plist'), info('com.qac.macupdater', '2.6.3'));
    r = bash(inst, [], m.env);
    assert.equal(r.stderr, 'QAC Mac Guardian is on this Mac. This will update it to Guard & Guide, its new name. Your settings and past checks are kept.' + by +
      'QAC Mac Guardian is now called Guard & Guide. You can find it in your Applications folder. If QAC Mac Guardian is in your Dock, drag that old icon out and put Guard & Guide there instead.\n');
    // The disk is full (the copy fails, and df says there is no room); then another reason.
    const bin = path.join(m.dir, 'fullbin');
    fs.mkdirSync(bin);
    const tool = (name, text) => { fs.writeFileSync(path.join(bin, name), '#!/bin/bash\n' + text + '\n'); fs.chmodSync(path.join(bin, name), 0o755); };
    const env = Object.assign({}, m.env, { PATH: bin + path.delimiter + process.env.PATH });
    tool('ditto', 'exit 1');
    tool('df', 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"; echo "/dev/disk1 1000000 990000 10000 99% /"');
    r = bash(inst, [], env);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /Failed: There is not enough room on this Mac: Guard & Guide needs about 50 MB\. Free up some space, then open the installer again\./);
    tool('df', 'echo "/dev/disk1 1000000 1000 999000 1% /"');
    r = bash(inst, [], env);
    assert.match(r.stderr, /Failed: The app could not be put in [^\n]*Applications\. Make sure you are signed in as an administrator of this Mac, then open the installer again\./);
    assert.ok(fs.existsSync(path.join(m.app, 'Contents', 'MacOS', 'Guard and Guide')), 'the app that was there stays');
    // macOS did not take the reminder: the app is installed all the same, and its Settings show the reminder as off.
    fs.writeFileSync(path.join(m.pre, 'Contents', 'Resources', 'qac', 'mac', 'reminder.sh'), 'exit 1\n');
    m.seal();
    const settings = path.join(m.env.QAC_DATA_DIR, 'settings.json');
    fs.writeFileSync(settings, '{"reminder":true,"reminderEvery":"week","reminderDay":5,"reminderWeekday":3}\n');
    r = bash(inst, [], m.env);
    assert.equal(r.status, 0);
    assert.match(r.stderr, /Applications folder\.\n\nThe reminder could not be set up\. You can turn it on later in the app's Settings\.\n$/);
    assert.equal(fs.readFileSync(settings, 'utf8'), '{"reminder":false,"reminderEvery":"week","reminderDay":5,"reminderWeekday":3}\n');
    assert.deepEqual(fs.readdirSync(m.env.QAC_DATA_DIR).sort(), ['checks', 'settings.json', 'uninstall-qac-mac.sh']);
  } finally { rm(m.dir); }
});

test('Mac: an app that was changed inside the installer is not installed, and not signed again', { skip: process.platform !== 'darwin' && 'Mac only' }, () => {
  const m = macSandbox();
  try {
    const inst = path.join(m.src, 'qac', 'install', 'install-qac-mac.sh');
    assert.equal(bash(inst, [], m.env).status, 0);
    fs.writeFileSync(path.join(m.app, 'Contents', 'old-marker'), 'old');
    fs.appendFileSync(path.join(m.pre, 'Contents', 'Resources', 'collect', 'assess-mac.sh'), '# changed\n');
    // (with the mark of a download)
    assert.equal(spawnSync('/usr/bin/xattr', ['-rw', 'com.apple.quarantine', '0083;00000000;Safari;', m.pre]).status, 0);
    let r = bash(inst, [], m.env);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /Failed: The app inside the installer looks damaged, so it was not installed\. Download the installer again, then try once more\./);
    assert.ok(fs.existsSync(path.join(m.app, 'Contents', 'old-marker')), 'the app that was there stays');
    assert.deepEqual(fs.readdirSync(m.env.QAC_APPS_DIR), ['Guard & Guide.app'], 'no copy is left');
    // Whole again, but not an app that Apple knows: it is installed, and the Mac still checks it when it is opened.
    m.seal();
    r = bash(inst, [], m.env);
    assert.equal(r.status, 0, r.stderr);
    assert.match(spawnSync('/usr/bin/xattr', ['-p', 'com.apple.quarantine', m.app], { encoding: 'utf8' }).stdout, /^0083;/);
  } finally { rm(m.dir); }
});

// An app that another account on the Mac installed cannot be deleted without a password (it can be
// renamed). An app nobody may write in acts like one here.
const ownFolders = bashOnly || (process.platform === 'win32' && 'needs real folder permissions') || (process.getuid && process.getuid() === 0 && 'root ignores folder permissions');
const lock = (app, on) => assert.equal(spawnSync('chmod', ['-R', on ? 'a-w' : 'u+rwX', app]).status, 0);

test('Mac: every account on the Mac can open the app, and only the one that installed it can change it', { skip: ownFolders }, () => {
  const m = macSandbox();
  try {
    // As in a release: put together on Windows, its folders are closed to all but their owner.
    assert.equal(spawnSync('chmod', ['-R', 'go=', path.join(m.src, 'qac', 'mac')]).status, 0);
    const r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const mode = (f) => (fs.statSync(path.join(m.app, f)).mode & 0o777).toString(8);
    for (const f of ['', ...fs.readdirSync(m.app, { recursive: true })]) {
      assert.equal(mode(f), fs.statSync(path.join(m.app, f)).isDirectory() || /MacOS\/|\.sh$/.test(f) ? '755' : '644', f || 'the app');
    }
  } finally { rm(m.dir); }
});

test('Mac: an app that another account installed can be updated again and again; an old one that stays is named', { skip: ownFolders }, () => {
  const m = macSandbox();
  const apps = m.env.QAC_APPS_DIR;
  const inst = path.join(m.src, 'qac', 'install', 'install-qac-mac.sh');
  try {
    assert.equal(bash(inst, [], m.env).status, 0);
    // A set-aside copy of an earlier version of this installer, and the app itself, are the other account's.
    fs.mkdirSync(path.join(apps, '.Guard & Guide.old.app', 'Contents', 'MacOS'), { recursive: true });
    lock(path.join(apps, '.Guard & Guide.old.app'), true);
    for (let i = 0; i < 3; i++) {
      fs.writeFileSync(path.join(m.app, 'Contents', 'old-marker'), 'old');
      lock(m.app, true);
      if (i === 1) fs.chmodSync(m.app, 0);   // closed to this account, as releases up to 2.8.3 are
      const r = bash(inst, [], m.env);
      assert.equal(r.status, 0, 'update ' + (i + 1) + ': ' + r.stderr);
      assert.ok(!fs.existsSync(path.join(m.app, 'Contents', 'old-marker')), 'the new app is in place');
    }
    const old = path.join(apps, 'QAC Mac Guardian.app');
    fs.mkdirSync(path.join(old, 'Contents'), { recursive: true });
    fs.writeFileSync(path.join(old, 'Contents', 'Info.plist'), '<plist><dict><key>CFBundleIdentifier</key><string>com.qac.macupdater</string></dict></plist>\n');
    lock(old, true);
    // (and once closed to this account, as the releases of that name are)
    for (const closed of [false, true]) {
      if (closed) fs.chmodSync(old, 0);
      const r = bash(inst, [], m.env);
      assert.equal(r.status, 0, r.stderr);
      assert.match(r.stderr, /\n\nQAC Mac Guardian could not be removed, because another account on this Mac installed it\. You can drag it from your Applications folder to the Trash\.\n$/);
    }
    // When that account installs, what was left goes.
    for (const n of fs.readdirSync(apps)) lock(path.join(apps, n), false);
    assert.equal(bash(inst, [], m.env).status, 0);
    assert.deepEqual(fs.readdirSync(apps), ['Guard & Guide.app']);
  } finally { for (const n of fs.readdirSync(apps)) lock(path.join(apps, n), false); rm(m.dir); }
});

test('Mac: when the app cannot be removed, the uninstaller says so and keeps everything else', { skip: ownFolders }, () => {
  const m = macSandbox();
  const old = path.join(m.env.QAC_APPS_DIR, 'QAC Mac Guardian.app');
  try {
    assert.equal(bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env).status, 0);
    const scan = path.join(m.env.QAC_DATA_DIR, 'checks', '2026-12-01 100000', 'scan.json');
    fs.mkdirSync(path.dirname(scan));
    fs.writeFileSync(scan, '{}');
    lock(m.app, true);
    let r = bash(m.uninstall, ['--quiet', '--remove-checks'], m.env);
    assert.equal(r.status, 1, r.stdout + r.stderr);
    assert.match(r.stderr, /^Failed: Guard & Guide could not be removed, because another account on this Mac installed it\. Nothing was changed\. /);
    assert.doesNotMatch(r.stdout, /Removed/);
    for (const f of [scan, m.plist, m.uninstall, path.join(m.env.QAC_DATA_DIR, 'settings.json'), path.join(m.app, 'Contents', 'MacOS', 'Guard and Guide')]) assert.ok(fs.existsSync(f), f);
    lock(m.app, false);
    r = bash(m.uninstall, ['--quiet', '--remove-checks'], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.app) && !fs.existsSync(m.env.QAC_DATA_DIR) && !fs.existsSync(m.plist));
    // When only one under an earlier name cannot be removed, all the rest goes, and the message names it
    // (once more when it is closed to this account, as the releases of that name are).
    fs.mkdirSync(path.join(old, 'Contents'), { recursive: true });
    fs.writeFileSync(path.join(old, 'Contents', 'Info.plist'), '<plist><dict><key>CFBundleIdentifier</key><string>com.qac.macupdater</string></dict></plist>\n');
    lock(old, true);
    for (const closed of [false, true]) {
      if (closed) fs.chmodSync(old, 0);
      assert.equal(bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env).status, 0);
      r = bash(m.uninstall, ['--quiet'], m.env);
      assert.equal(r.status, 0, r.stdout + r.stderr);
      assert.equal(r.stderr, 'Guard & Guide has been removed.\n\nQAC Mac Guardian could not be removed, because another account on this Mac installed it. You can drag it from your Applications folder to the Trash.\n');
      assert.deepEqual(fs.readdirSync(m.env.QAC_APPS_DIR), ['QAC Mac Guardian.app']);
      assert.ok(!fs.existsSync(m.env.QAC_DATA_DIR) && !fs.existsSync(m.plist));
    }
  } finally { for (const a of [m.app, old]) if (fs.existsSync(a)) lock(a, false); rm(m.dir); }
});

test('Mac: an app that was locked in the Finder is updated and removed like any other', { skip: process.platform !== 'darwin' && 'Mac only' }, () => {
  const m = macSandbox();
  const apps = m.env.QAC_APPS_DIR;
  const inst = path.join(m.src, 'qac', 'install', 'install-qac-mac.sh');
  const marker = path.join(m.app, 'Contents', 'old-marker');
  const old = path.join(apps, 'QAC Mac Guardian.app');
  const locked = (...f) => assert.equal(spawnSync('/usr/bin/chflags', ['uchg', ...f]).status, 0);
  try {
    assert.equal(bash(inst, [], m.env).status, 0);
    fs.writeFileSync(marker, 'old');
    fs.mkdirSync(path.join(old, 'Contents'), { recursive: true });
    fs.writeFileSync(path.join(old, 'Contents', 'Info.plist'), '<plist><dict><key>CFBundleIdentifier</key><string>com.qac.macupdater</string></dict></plist>\n');
    locked(marker, m.app, old);
    let r = bash(inst, [], m.env);
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stderr, /\nGuard & Guide is updated\. You can find it in your Applications folder\.\n$/);
    assert.deepEqual(fs.readdirSync(apps), ['Guard & Guide.app']);
    assert.ok(!fs.existsSync(marker), 'the new app is in place');
    locked(path.join(m.app, 'Contents', 'Info.plist'), m.app);
    r = bash(m.uninstall, ['--quiet'], m.env);
    assert.equal(r.status, 0, r.stderr);
    assert.equal(r.stderr, 'Guard & Guide has been removed.\n');
    assert.deepEqual(fs.readdirSync(apps), []);
  } finally { spawnSync('/usr/bin/chflags', ['-R', 'nouchg', m.dir]); rm(m.dir); }
});

test('Mac: when the app is open in another account, the installer and the uninstaller say so and change nothing', { skip: bashOnly }, () => {
  const m = macSandbox();
  const scripts = path.join(m.src, 'qac', 'install');
  const inst = path.join(scripts, 'install-qac-mac.sh');
  const bin = path.join(m.dir, 'openbin');
  let app = null;
  try {
    // Nothing real is asked to quit, and nobody waits.
    for (const f of fs.readdirSync(scripts)) fs.writeFileSync(path.join(scripts, f), fs.readFileSync(path.join(scripts, f), 'utf8').replaceAll('/usr/bin/osascript', '/usr/bin/true'));
    fs.mkdirSync(bin);
    const tool = (name, text) => { fs.writeFileSync(path.join(bin, name), '#!/bin/bash\n' + text + '\n'); fs.chmodSync(path.join(bin, name), 0o755); };
    tool('sleep', 'exit 0');
    const env = Object.assign({}, m.env, { PATH: bin + path.delimiter + process.env.PATH });
    assert.equal(bash(inst, [], env).status, 0);
    const marker = path.join(m.app, 'Contents', 'old-marker');
    fs.writeFileSync(marker, 'old');
    // A stand-in "ps": the notice of the reminder waits in another account.
    tool('ps', 'printf "%5d %s\\n" $(($(id -u) + 1)) "$QAC_APPS_DIR/Guard & Guide.app/Contents/MacOS/Guard and Guide --reminder"');
    let r = bash(inst, [], env);
    assert.equal(r.status, 1, r.stderr);
    assert.match(r.stderr, /Failed: Guard & Guide is open in another account on this Mac\. Close it there, or restart the Mac, then open the installer again\.\n/);
    r = bash(m.uninstall, ['--quiet'], env);
    assert.equal(r.status, 1, r.stderr);
    assert.match(r.stderr, /^Failed: Guard & Guide is open in another account on this Mac\. Close it there, or restart the Mac, then choose Uninstall again\.\n/);
    for (const f of [marker, m.plist, m.uninstall, path.join(m.env.QAC_DATA_DIR, 'settings.json')]) assert.ok(fs.existsSync(f), f);
    fs.unlinkSync(path.join(bin, 'ps'));
    // Really open in this account (on Windows its processes look different): this person can close it.
    if (!onWindows) {
      fs.writeFileSync(path.join(m.app, 'Contents', 'MacOS', 'Guard and Guide'), '#!/bin/bash\n/bin/sleep 60\n');
      app = spawn(path.join(m.app, 'Contents', 'MacOS', 'Guard and Guide'), ['--reminder'], { stdio: 'ignore', detached: true });
      r = bash(inst, [], env);
      assert.equal(r.status, 1, r.stderr);
      assert.match(r.stderr, /Failed: Guard & Guide is open\. Close it, then open the installer again\.\n/);
      assert.ok(fs.existsSync(marker));
      process.kill(-app.pid);
      app = null;
    }
    assert.equal(bash(inst, [], env).status, 0);
    assert.ok(!fs.existsSync(marker), 'closed: it is updated');
  } finally { if (app) process.kill(-app.pid); rm(m.dir); }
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
    assert.deepEqual(fs.readdirSync(m.env.QAC_APPS_DIR), ['Guard & Guide.app'], 'no half-made copy left');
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

test('Mac: an older installer never replaces a newer installed app; the same version installs again', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    const inst = path.join(m.src, 'qac', 'install', 'install-qac-mac.sh');
    assert.equal(bash(inst, [], m.env).status, 0);
    const info = path.join(m.app, 'Contents', 'Info.plist');
    const plist = (v) => '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n\t<key>CFBundleShortVersionString</key>\n\t<string>' + v + '</string>\n</dict>\n</plist>\n';
    // Installed version, and whether this installer (APP_VERSION) must stop.
    const [a, b, c] = KV;
    for (const [v, stops] of [[a + '.' + b + '.' + (c + 1), true], [a + '.' + b + '.' + (c + 10), true], [a + '.' + (b + 1), true], [String(a + 1), true],
      [APP_VERSION, false], [APP_VERSION + '.0', false], [a + '.' + b, false], ['1.0.3', false], ['1.0', false], ['0.9.9', false], ['1.0.0', false], ['', false], [a + '.' + b + '.' + (c + 1) + ' beta', false]]) {
      fs.writeFileSync(info, plist(v));
      fs.writeFileSync(path.join(m.app, 'Contents', 'marker'), 'installed');
      fs.writeFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), '{"reminder":false,"reminderDay":15}');
      const r = bash(inst, [], m.env);
      if (stops) {
        assert.equal(r.status, 3, v + ': ' + r.stdout + r.stderr);
        assert.ok(r.stderr.includes('This Mac already has a newer version of Guard & Guide (' + v + '). This installer has an older one (' + APP_VERSION + '), so nothing was changed.'), v + ': ' + r.stderr);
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

test('Mac: the installer app copied on its own works: its files are inside it', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    // As build.ps1 makes it: the scripts and the prebuilt app in the installer app's Contents/Resources/qac.
    const inst = path.join(m.dir, 'Downloads', 'Guard and Guide', 'Install Guard & Guide.app');
    const res = path.join(inst, 'Contents', 'Resources');
    fs.mkdirSync(path.join(inst, 'Contents', 'MacOS'), { recursive: true });
    fs.copyFileSync(path.join(INSTALL, 'Install Guard & Guide.app', 'Contents', 'MacOS', 'Install Guard and Guide'), path.join(inst, 'Contents', 'MacOS', 'Install Guard and Guide'));
    fs.mkdirSync(res);
    fs.renameSync(path.join(m.src, 'qac'), path.join(res, 'qac')); // nothing beside the app
    const r = bash(path.join(inst, 'Contents', 'MacOS', 'Install Guard and Guide'), [], Object.assign({ TMPDIR: m.dir }, m.env));
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(fs.existsSync(m.app));
    assert.match(fs.readFileSync(path.join(m.dir, 'qac-install.log'), 'utf8'), new RegExp('Installed ' + KV_RX));
  } finally { rm(m.dir); }
});

test('Mac: the installer app launcher finds its script beside it (an installer made before 1.9.1)', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    // The app beside qac/, as installers made before 1.9.1 have it.
    const appDir = path.join(m.src, 'Install Guard & Guide.app', 'Contents', 'MacOS');
    fs.mkdirSync(appDir, { recursive: true });
    fs.copyFileSync(path.join(INSTALL, 'Install Guard & Guide.app', 'Contents', 'MacOS', 'Install Guard and Guide'), path.join(appDir, 'Install Guard and Guide'));
    const r = bash(path.join(appDir, 'Install Guard and Guide'), [], Object.assign({ TMPDIR: m.dir }, m.env));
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

test('Windows: an older installer never replaces a newer installed version; the same version installs again', { skip: winOnly, timeout: 240000 }, () => {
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
    assert.ok(r.stdout.includes('This computer already has a newer version of Guard & Guide (' + newer + '). This installer has an older one (' + APP_VERSION + '), so nothing was changed.'), r.stdout);
    assert.equal(fs.readFileSync(marker, 'utf8'), 'newer', 'nothing was replaced');
    assert.equal(psCmd("(Get-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "').DisplayVersion").stdout.trim(), newer);
    // The window says so and closes with nothing changed (-AutoStart closes it at once).
    r = ps(['-File', path.join(built().win, 'qac', 'install', 'Install-QacWindows.ps1'), '-AutoStart'], sb.env);
    assert.equal(r.status, 2, r.stdout + r.stderr);
    assert.equal(fs.readFileSync(marker, 'utf8'), 'newer', 'nothing was replaced by the window');
    // And the install steps themselves refuse too.
    r = psCmd(". '" + path.join(built().win, 'qac', 'install', 'QacInstallCommon.ps1') + "'; try { [void](Invoke-QacInstall '" + built().win + "' $false $null); 'installed' } catch { $_.Exception.Message }", sb.env);
    assert.match(r.stdout, /already has a newer version/);
    assert.equal(fs.readFileSync(marker, 'utf8'), 'newer');
    // The same version (or an older one, or one that cannot be read) installs as before.
    for (const v of [APP_VERSION, '1.0.0', '0.9', 'an earlier version']) {
      setVersion(v);
      fs.writeFileSync(marker, 'old');
      r = runInstall(sb);
      assert.equal(r.status, 0, v + ': ' + r.stdout + r.stderr);
      assert.equal(sha(read(marker)), sha(read(path.join(ROOT, 'apps', 'core', 'collect', 'Assess-Windows.ps1'))), v + ': replaced');
    }
    r = psCmd(". '" + path.join(built().win, 'qac', 'install', 'QacInstallCommon.ps1') + "'; $x = Invoke-QacInstall '" + built().win + "' $false $null; [string]$x.upgraded + ' ' + [string]$x.reinstalled", sb.env);
    assert.equal(r.stdout.trim(), 'True True', r.stdout + r.stderr);
  } finally { sb.clean(); }
});

test('Windows: the installer window itself installs (Install pressed by -AutoStart) into test folders', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const r = ps(['-File', path.join(built().win, 'qac', 'install', 'Install-QacWindows.ps1'), '-AutoStart'], sb.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(fs.existsSync(path.join(sb.install, 'Guard and Guide.exe')));
    assert.ok(fs.existsSync(path.join(sb.dir, 'Programs', 'Guard & Guide.lnk')));
    assert.ok(fs.existsSync(path.join(sb.data, 'settings.json')));
    // And when it cannot install (files missing) the window says so and exits 3.
    const bad = tmpdir('qac-bad');
    try {
      fs.mkdirSync(path.join(bad, 'qac', 'install'), { recursive: true });
      for (const f of ['Install-QacWindows.ps1', 'QacInstallCommon.ps1', 'QacInstallWindow.ps1']) fs.copyFileSync(path.join(INSTALL, f), path.join(bad, 'qac', 'install', f));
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
    want.push(['apps/shared/kb.json', 'qac/shared/kb.json'], ['apps/shared/password.json', 'qac/shared/password.json'], ['apps/shared/lessons.json', 'qac/shared/lessons.json'], ['apps/brand/qac.ico', 'qac.ico'], ['LICENSE', 'LICENSE.txt']);
    for (const f of ['Assess-Windows.ps1', 'WindowParts.ps1', 'Update-Windows.ps1', 'UpdateCore.ps1', 'UpdateWindow.ps1', 'FixParts.ps1', 'Fix-Windows.ps1', 'Fix-Browser.ps1', 'rules.json']) want.push(['apps/core/collect/' + f, 'collect/' + f]);
    for (const f of fs.readdirSync(path.join(ROOT, 'apps', 'core', 'collect', 'update'))) want.push(['apps/core/collect/update/' + f, 'collect/update/' + f]);
    if (fs.existsSync(path.join(ROOT, 'apps', 'windows', 'bin', 'Guard and Guide.exe'))) want.push(['apps/windows/bin/Guard and Guide.exe', 'Guard and Guide.exe']);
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
    const allowed = new Set(want.map((w) => w[1]).concat(['Uninstall Guard and Guide.exe', 'Guard and Guide.exe', 'qac/install/QacInstallCommon.ps1', 'qac/install/QacInstallWindow.ps1', 'qac/install/Install-QacWindows.ps1', 'qac/install/Uninstall-QacWindows.ps1']));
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
    assert.match(r.stdout, /Guard & Guide is open/);
    r = ps(['-File', path.join(sb.install, 'qac', 'install', 'Uninstall-QacWindows.ps1'), '-Quiet'], sb.env);
    assert.equal(r.status, 1, r.stdout);
    assert.match(r.stdout, /is open/);
    assert.ok(fs.existsSync(sb.install), 'nothing was removed');
    child.kill();
    spawnSync('powershell.exe', ['-NoProfile', '-Command', 'Start-Sleep 2']);
    r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout);
    // The program of an earlier name is called by that name: nobody knows another one yet.
    const old = path.join(sb.dir, 'Program Files', 'QAC Computer Guardian', 'qac', 'windows', 'hold.ps1');
    fs.mkdirSync(path.dirname(old), { recursive: true });
    fs.writeFileSync(old, 'Start-Sleep 120\r\n');
    child = spawn('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', old], { stdio: 'ignore', windowsHide: true });
    spawnSync('powershell.exe', ['-NoProfile', '-Command', 'Start-Sleep 3']);
    r = runInstall(sb);
    assert.match(r.stdout, /Failed: QAC Computer Guardian is open\. Close it, then try again\./);
    child.kill();
    // In another account nobody can see or close it from here.
    const other = psCmd('. ' + COMMON + "; $me = [Diagnostics.Process]::GetCurrentProcess().SessionId; Get-QacOpenText 'Guard & Guide' $me; Get-QacOpenText 'Guard & Guide' ($me + 1)").stdout.trim().split(/\r?\n/);
    assert.deepEqual(other, ['Guard & Guide is open. Close it, then try again.', 'Guard & Guide is open in another account on this computer. Close it there, or restart the computer, then try again.']);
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
    assert.ok(fs.existsSync(path.join(sb.install, 'Guard and Guide.exe')));
    assert.equal(fs.readFileSync(path.join(sb.install, 'Windows 11', 'setup.exe'), 'utf8'), 'w11', 'the Windows 11 files moved, not copied again');
    assert.equal(fs.readFileSync(path.join(sb.data, check), 'utf8'), '{"old":1}');
    assert.equal(JSON.parse(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8')).reminder, false, 'the settings are kept');
    assert.ok(!fs.existsSync(path.join(sb.dir, 'Programs', 'QAC Computer Updater.lnk')), 'the old shortcut is gone');
    assert.ok(fs.existsSync(path.join(sb.dir, 'Programs', 'Guard & Guide.lnk')));
    assert.equal(psCmd("@(Get-ScheduledTask -TaskName '" + oldTask + "' -ErrorAction SilentlyContinue).Count").stdout.trim(), '0', 'the old reminder is gone');
    assert.equal(psCmd("(Get-Acl -LiteralPath '" + sb.data + "').AreAccessRulesProtected").stdout.trim(), 'True', 'the moved folder gets the data folder permissions again');
  } finally { sb.clean(); }
});
test('Windows: an install of 2.0.0 to 2.6.x (QAC Computer Guardian) becomes Guard and Guide: checks, settings, reminder and Windows 11 files kept; the old program, shortcut and reminder go; the uninstaller removes any left', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  try {
    const oldInst = path.join(sb.dir, 'Program Files', 'QAC Computer Guardian');
    const oldData = path.join(sb.dir, 'ProgramData', 'QAC Computer Guardian');
    const oldLnk = path.join(sb.dir, 'Programs', 'QAC Computer Guardian.lnk');
    const check = path.join('checks', '2026-12-01 100000', 'scan.json');
    fs.mkdirSync(path.join(oldInst, 'Windows 11'), { recursive: true });
    fs.writeFileSync(path.join(oldInst, 'QAC Computer Guardian.exe'), 'old');
    fs.writeFileSync(path.join(oldInst, 'Windows 11', 'setup.exe'), 'w11');
    fs.mkdirSync(path.dirname(path.join(oldData, check)), { recursive: true });
    fs.writeFileSync(path.join(oldData, check), '{"old":2}');
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{"reminder":true,"reminderDay":5}');
    fs.mkdirSync(path.join(sb.dir, 'Programs'), { recursive: true });
    fs.writeFileSync(oldLnk, 'old');
    const oldTask = sb.env.QAC_TASK_PREFIX + 'QAC Computer Guardian reminder';
    const newTask = sb.env.QAC_TASK_PREFIX + 'Guard and Guide reminder';
    const count = (name) => psCmd("@(Get-ScheduledTask -TaskName '" + name + "' -ErrorAction SilentlyContinue).Count").stdout.trim();
    const oldReminder = "Register-ScheduledTask -TaskName '" + oldTask + "' -Action (New-ScheduledTaskAction -Execute 'cmd.exe') -Trigger (New-ScheduledTaskTrigger -Once -At '2030-01-01T10:00:00') | Out-Null";
    const setup = psCmd("New-Item -Path '" + sb.env.QAC_UNINSTALL_KEY + "' -Force | Out-Null; Set-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' -Name DisplayVersion -Value '2.6.3'; " +
      "Set-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' -Name DisplayName -Value 'QAC Computer Guardian'; Set-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' -Name Publisher -Value 'QAC'; " + oldReminder);
    assert.equal(setup.status, 0, setup.stderr);
    const r = runInstall(sb);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.doesNotMatch(r.stdout, /old version|earlier version|past checks/, 'no warning about the earlier version');
    assert.ok(!fs.existsSync(oldInst), 'the old program folder is gone');
    assert.ok(!fs.existsSync(oldData), 'the old data folder became the new one');
    assert.ok(fs.existsSync(path.join(sb.install, 'Guard and Guide.exe')));
    assert.equal(fs.readFileSync(path.join(sb.install, 'Windows 11', 'setup.exe'), 'utf8'), 'w11', 'the Windows 11 files moved, not copied again');
    assert.equal(fs.readFileSync(path.join(sb.data, check), 'utf8'), '{"old":2}', 'the past checks are kept');
    assert.equal(JSON.parse(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8')).reminderDay, 5, 'the settings are kept');
    assert.ok(!fs.existsSync(oldLnk), 'the old shortcut is gone');
    assert.ok(fs.existsSync(path.join(sb.dir, 'Programs', 'Guard & Guide.lnk')), 'the new shortcut is there');
    assert.equal(count(oldTask), '0', 'the old reminder is gone');
    // The reminder is made again (under "Guard and Guide reminder", Get-QacPaths). Windows lets only an
    // administrator make one for every user, and these tests run without that: the install says so and carries on.
    assert.equal(count(newTask), '0');
    assert.match(r.stdout, /The reminder could not be set up/, r.stdout);
    const reg = JSON.parse(psCmd("Get-ItemProperty -LiteralPath '" + sb.env.QAC_UNINSTALL_KEY + "' | Select-Object DisplayName,DisplayVersion,Publisher | ConvertTo-Json -Compress").stdout);
    assert.equal(reg.DisplayName, 'Guard & Guide');
    assert.equal(reg.Publisher, 'Craft and Logic Studio');
    assert.equal(reg.DisplayVersion, APP_VERSION);
    // Leftovers of the earlier name (as if removing them had failed): the uninstaller removes them too.
    fs.mkdirSync(oldInst, { recursive: true });
    fs.writeFileSync(path.join(oldInst, 'QAC Computer Guardian.exe'), 'old');
    fs.writeFileSync(oldLnk, 'old');
    // The old data folder as its installer left it (locked down), and an even older one that others
    // can change (a plain folder): only the locked-down one is removed.
    const olderData = path.join(sb.dir, 'ProgramData', 'QAC Computer Updater');
    assert.equal(psCmd(". " + COMMON + "; Initialize-QacDataFolder '" + oldData + "' '{}'", sb.env).status, 0);
    fs.mkdirSync(olderData, { recursive: true });
    fs.writeFileSync(path.join(olderData, 'settings.json'), '{}');
    assert.equal(psCmd(oldReminder).status, 0);
    const u = psCmd(". " + COMMON + "; $r = Invoke-QacUninstall $false; @($r.warnings) -join ' | '", sb.env);
    assert.equal(u.status, 0, u.stdout + u.stderr);
    assert.match(u.stdout.trim(), /^An earlier version's folder was left as it is, because others can change it: .*QAC Computer Updater\.$/, 'only that warning: ' + u.stdout);
    assert.ok(fs.existsSync(path.join(olderData, 'settings.json')), 'a folder others can change is left alone');
    assert.ok(!fs.existsSync(sb.install), 'the program is gone');
    assert.ok(!fs.existsSync(oldInst), 'the old program folder is gone');
    assert.ok(!fs.existsSync(oldLnk), 'the old shortcut is gone');
    assert.ok(!fs.existsSync(oldData), 'the old data folder is gone');
    assert.equal(count(oldTask), '0', 'the old reminder is gone');
    assert.equal(count(newTask), '0', 'the reminder is gone');
  } finally { sb.clean(); }
});

test('Windows: when the past checks cannot be moved (a file in the old folder is held open), the install stops and changes nothing; once it is free, installing again moves them', { skip: winOnly, timeout: 240000 }, () => {
  const sb = sandbox();
  let holder = null;
  const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
  try {
    const oldInst = path.join(sb.dir, 'Program Files', 'QAC Computer Guardian');
    const oldData = path.join(sb.dir, 'ProgramData', 'QAC Computer Guardian');
    fs.mkdirSync(oldInst, { recursive: true });
    fs.writeFileSync(path.join(oldInst, 'QAC Computer Guardian.exe'), 'old');
    fs.mkdirSync(path.join(oldData, 'checks'), { recursive: true });
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{"reminder":false,"reminderDay":5}');
    // Another program holds the settings file open (sharing only reading), as a standard user could.
    const ready = path.join(sb.dir, 'held.txt');
    holder = spawn('powershell.exe', ['-NoProfile', '-Command', "$f = [IO.File]::Open('" + path.join(oldData, 'settings.json') + "', 'Open', 'Read', 'Read'); Set-Content -LiteralPath '" + ready + "' 'x'; Start-Sleep -Seconds 120"], { stdio: 'ignore' });
    for (let i = 0; i < 100 && !fs.existsSync(ready); i++) sleep(200);
    assert.ok(fs.existsSync(ready), 'the file is held open');
    const r = runInstall(sb);
    assert.equal(r.status, 1, r.stdout + r.stderr);
    assert.match(r.stdout, /Your past checks could not be moved from the earlier version's folder, because a file in it is in use\. Nothing was changed\./);
    assert.ok(!fs.existsSync(sb.data), 'no fresh data folder was made');
    assert.ok(!fs.existsSync(sb.install), 'nothing was installed');
    assert.ok(fs.existsSync(path.join(oldInst, 'QAC Computer Guardian.exe')), 'the old program is still there');
    holder.kill();
    holder = null;
    let r2 = null;
    for (let i = 0; i < 10; i++) { sleep(500); if (!fs.existsSync(ready)) break; try { fs.renameSync(oldData, oldData + '.t'); fs.renameSync(oldData + '.t', oldData); break; } catch (e) { /* still held */ } }
    r2 = runInstall(sb);
    assert.equal(r2.status, 0, r2.stdout + r2.stderr);
    assert.ok(!fs.existsSync(oldData), 'the old data folder became the new one');
    assert.equal(JSON.parse(fs.readFileSync(path.join(sb.data, 'settings.json'), 'utf8')).reminderDay, 5, 'the settings are kept');
  } finally { if (holder) holder.kill(); sb.clean(); }
});

test('Mac: an install from before 2.0.0 (QAC Mac Updater) is moved over: its checks and settings kept, the old app gone', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    const oldApp = path.join(m.env.QAC_APPS_DIR, 'QAC Mac Updater.app');
    fs.mkdirSync(path.join(oldApp, 'Contents', 'MacOS'), { recursive: true });
    fs.writeFileSync(path.join(oldApp, 'Contents', 'Info.plist'), '<plist><dict><key>CFBundleIdentifier</key><string>com.qac.macupdater</string><key>CFBundleShortVersionString</key><string>1.10.0</string></dict></plist>\n');
    const oldData = path.join(path.dirname(m.env.QAC_DATA_DIR), 'QAC Mac Updater');
    const check = path.join('checks', '2026-11-01 100000', 'scan.json');
    fs.mkdirSync(path.dirname(path.join(oldData, check)), { recursive: true });
    fs.writeFileSync(path.join(oldData, check), '{"old":1}');
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{"reminder":false,"reminderDay":1}\n');
    // The old app's version counts: a newer one is never replaced.
    const plist = (v) => fs.writeFileSync(path.join(oldApp, 'Contents', 'Info.plist'), '<plist><dict><key>CFBundleIdentifier</key><string>com.qac.macupdater</string><key>CFBundleShortVersionString</key><string>' + v + '</string></dict></plist>\n');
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

test('Mac: an install of 2.0.0 to 2.6.x (QAC Mac Guardian) becomes Guard & Guide: checks, settings and reminder kept, the old app gone only when it is this app; the uninstaller removes what is left', { skip: bashOnly }, () => {
  const m = macSandbox();
  try {
    const apps = m.env.QAC_APPS_DIR;
    const info = (id, v) => '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n  <key>CFBundleIdentifier</key>\n  <string>' + id + '</string>\n  <key>CFBundleShortVersionString</key>\n  <string>' + v + '</string>\n</dict>\n</plist>\n';
    const makeApp = (name, id, v) => {
      fs.mkdirSync(path.join(apps, name + '.app', 'Contents', 'MacOS'), { recursive: true });
      fs.writeFileSync(path.join(apps, name + '.app', 'Contents', 'Info.plist'), info(id, v));
    };
    makeApp('QAC Mac Guardian', 'com.qac.macupdater', '2.6.3');
    // Someone else's app that happens to have the oldest name: never touched.
    makeApp('QAC Mac Updater', 'com.example.other', '1.0');
    // A half-made copy an earlier installer left.
    fs.mkdirSync(path.join(apps, '.QAC Mac Guardian.installing.app', 'Contents'), { recursive: true });
    const support = path.dirname(m.env.QAC_DATA_DIR);
    const oldData = path.join(support, 'QAC Mac Guardian');
    const older = path.join(support, 'QAC Mac Updater');
    const check = path.join('checks', '2026-12-01 100000', 'scan.json');
    fs.mkdirSync(path.dirname(path.join(oldData, check)), { recursive: true });
    fs.writeFileSync(path.join(oldData, check), '{"old":2}');
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{"reminder":true,"reminderEvery":"week","reminderDay":5,"reminderWeekday":3}');
    fs.writeFileSync(path.join(oldData, 'uninstall-qac-mac.sh'), '# the old uninstaller\n');
    // An even older data folder too: the newest one is the one moved over.
    fs.mkdirSync(path.join(older, 'checks'), { recursive: true });
    fs.writeFileSync(path.join(older, 'settings.json'), '{"reminder":false,"reminderDay":1}');
    // The old reminder, opening the old app.
    fs.mkdirSync(path.dirname(m.plist), { recursive: true });
    fs.writeFileSync(m.plist, '<plist><dict><key>Label</key><string>com.qac.macupdater.reminder</string><key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>' + path.join(apps, 'QAC Mac Guardian.app') + '</string></array></dict></plist>\n');

    let r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(fs.existsSync(m.app), 'the app is there under its new name');
    assert.ok(!fs.existsSync(path.join(apps, 'QAC Mac Guardian.app')), 'the old app is gone');
    assert.ok(fs.existsSync(path.join(apps, 'QAC Mac Updater.app', 'Contents', 'Info.plist')), 'another app of an old name is left alone');
    assert.ok(!fs.existsSync(path.join(apps, '.QAC Mac Guardian.installing.app')), 'the half-made copy is gone');
    assert.ok(!fs.existsSync(oldData), 'the old data folder became the new one');
    assert.equal(fs.readFileSync(path.join(m.env.QAC_DATA_DIR, check), 'utf8'), '{"old":2}', 'the past checks are kept');
    assert.match(fs.readFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), 'utf8'), /"reminderWeekday":3/, 'the settings are kept');
    assert.doesNotMatch(fs.readFileSync(m.uninstall, 'utf8'), /the old uninstaller/, 'the uninstaller is the new one');
    assert.ok(fs.existsSync(path.join(older, 'settings.json')), 'the older data folder is left for the uninstaller');
    const plist = fs.readFileSync(m.plist, 'utf8');
    assert.match(plist, /<string>com\.qac\.macupdater\.reminder<\/string>/, 'the same reminder label');
    assert.match(plist, /<string>[^<]*\/Guard &amp; Guide\.app(\/Contents\/MacOS\/Guard and Guide)?<\/string>/, 'the reminder opens the new app (its & written &amp;)');
    assert.doesNotMatch(plist, /QAC Mac Guardian/, 'and no longer the old one');
    assert.match(plist, /<key>Weekday<\/key>\s*<integer>3<\/integer>/, 'on the same day as before');
    assert.match(r.stdout, /Installed .*Guard & Guide\.app/);

    // An installed app counts with its new name too: installing the same version again is fine.
    assert.equal(bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env).status, 0);

    // Leftovers under the old name (as if removing them had failed): the uninstaller removes them.
    makeApp('QAC Mac Guardian', 'com.qac.macupdater', '2.6.3');
    fs.mkdirSync(path.join(oldData, 'checks'), { recursive: true });
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{}');
    r = bash(m.uninstall, ['--quiet'], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(m.app) && !fs.existsSync(m.plist), 'the app and its reminder are gone');
    assert.ok(!fs.existsSync(path.join(apps, 'QAC Mac Guardian.app')), 'the old app is gone');
    assert.ok(!fs.existsSync(m.env.QAC_DATA_DIR) && !fs.existsSync(oldData) && !fs.existsSync(older), 'every data folder is gone');
    assert.ok(fs.existsSync(path.join(apps, 'QAC Mac Updater.app', 'Contents', 'Info.plist')), 'another app of an old name is still left alone');
  } finally { rm(m.dir); }
});

test('Mac: when the past checks cannot be moved over, the installer stops before making a fresh data folder, never moves an older one instead, and moves them on the next run', { skip: bashOnly || (process.platform === 'win32' && 'needs real folder permissions') || (process.getuid && process.getuid() === 0 && 'root ignores folder permissions') }, () => {
  const m = macSandbox();
  const support = path.dirname(m.env.QAC_DATA_DIR);
  try {
    const oldData = path.join(support, 'QAC Mac Guardian');
    const older = path.join(support, 'QAC Mac Updater');
    fs.mkdirSync(path.join(oldData, 'checks'), { recursive: true });
    fs.writeFileSync(path.join(oldData, 'settings.json'), '{"reminder":true,"reminderDay":5}');
    fs.mkdirSync(path.join(older, 'checks'), { recursive: true });
    fs.writeFileSync(path.join(older, 'settings.json'), '{"reminder":false,"reminderDay":1}');
    // The folder that holds them cannot be changed, so the move fails.
    fs.chmodSync(support, 0o555);
    let r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env);
    fs.chmodSync(support, 0o755);
    assert.equal(r.status, 1, r.stdout + r.stderr);
    assert.match(r.stderr, /Your past checks could not be moved over from the earlier version\. Restart the Mac, then run the installer again\./);
    assert.ok(!fs.existsSync(m.env.QAC_DATA_DIR), 'no fresh data folder was made');
    assert.ok(fs.existsSync(path.join(oldData, 'settings.json')) && fs.existsSync(path.join(older, 'settings.json')), 'both old folders are still there');
    r = bash(path.join(m.src, 'qac', 'install', 'install-qac-mac.sh'), [], m.env);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!fs.existsSync(oldData), 'the newest old folder became the new one');
    assert.equal(JSON.parse(fs.readFileSync(path.join(m.env.QAC_DATA_DIR, 'settings.json'), 'utf8')).reminderDay, 5, 'its settings are kept');
    assert.ok(fs.existsSync(path.join(older, 'settings.json')), 'the older one is left as it was');
  } finally { try { fs.chmodSync(support, 0o755); } catch (e) { /* gone */ } rm(m.dir); }
});
