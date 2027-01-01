'use strict';
// The Windows update step (collect/Update-Windows.ps1, UpdateCore.ps1, UpdateWindow.ps1) and the
// program rules it shares with the app's check (collect/rules.json from apps/core/app/kb.js).
// Split into 4 parts under npm test (tools/test-split.js).
const test = require('../tools/test-split.js')(4);
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync, spawn } = require('child_process');

const ROOT = path.join(__dirname, '..');
const UPDATE = path.join(ROOT, 'apps', 'core', 'collect', 'Update-Windows.ps1');
const onWindows = process.platform === 'win32';
// The old product's folder names, not written out (this file is public): the SHA-256 of each one's
// letters and digits, lowercase, with its length. A text names one when a run of its letters and
// digits (lowercase, nothing else between) of that length has that hash.
const OLD_NAMES = [[16, '0c2e85272d5ec45ef153c0bb19612e105e0322b715209d5fe68a7ddc96fa32b1'], [7, '54154cf39dc7794862fcd626333ae99be7b7346c09b3b0c72c8cc8850b0b203e'], [9, '4852857c3137daa632253d2302441a07f90067163b378b30c6f81d33a4f7b097']];
const namesOldProduct = (t) => {
  const s = t.toLowerCase().replace(/[^a-z0-9]/g, '');
  const sha = (x) => require('crypto').createHash('sha256').update(x).digest('hex');
  return OLD_NAMES.some(([n, h]) => { for (let i = 0; i + n <= s.length; i++) if (sha(s.slice(i, i + n)) === h) return true; return false; });
};

test('apps/core/collect/rules.json matches apps/core/app/kb.js (run node tools/make-rules.js after changing the lists)', () => {
  const { text } = require('../tools/make-rules.js');
  assert.equal(fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), 'utf8').replace(/\r\n/g, '\n'), text());
});

test('update scripts are plain ASCII (Windows PowerShell reads files without a BOM as ANSI)', () => {
  const dir = path.join(ROOT, 'apps', 'core', 'collect');
  const files = fs.readdirSync(dir).filter((x) => x.endsWith('.ps1')).concat(fs.readdirSync(path.join(dir, 'update')).map((x) => 'update/' + x));
  assert.ok(files.length >= 9);
  for (const f of files) {
    const b = fs.readFileSync(path.join(dir, f));
    assert.ok(!b.some((x) => x > 127), f + ' has non-ASCII bytes');
  }
});

test('the update folder holds only the four vendor and Windows scripts, each with its purpose noted', () => {
  const dir = path.join(ROOT, 'apps', 'core', 'collect', 'update');
  assert.deepEqual(fs.readdirSync(dir).sort(), ['lenovo_client_update.ps1', 'office_update.ps1', 'vendor_driver_update.ps1', 'windows_update.ps1']);
  for (const f of fs.readdirSync(dir)) {
    const t = fs.readFileSync(path.join(dir, f), 'utf8');
    assert.match(t, /^# Guard & Guide: /);
    assert.ok(!namesOldProduct(t), f + ' still names the old product folders');
  }
});

test('winget itself: each program keeps its own update, and a cut-short id gets its full one', { skip: !onWindows }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-wg-'));
  // A stand-in for winget: "upgrade" prints a table (one id cut short with an ellipsis, as winget
  // does in a narrow console), "export" writes the full ids.
  const cut = String.fromCharCode(0x2026);
  fs.writeFileSync(path.join(tmp, 'table.txt'), 'Name                 Id                       Version  Available Source\r\n' + '-'.repeat(80) + '\r\n' +
    'Git                  Git.Git                  2.55.0.3 2.56.1.2  winget\r\n' +
    'Tailscale            tailscale.tailscale      1.104.5  1.106.4   winget\r\n' +
    'Visual C++ x64       Microsoft.VCRedist.2015+' + cut + ' 14.50.0  14.52.0   winget\r\n' +
    // A version with its build number has a space in it.
    'Zoom Workplace       Zoom.Zoom                6.0.4 (38135) 6.0.38135 winget\r\n' +
    '4 upgrades available.\r\n2 package(s) have version numbers that cannot be determined. Use --include-unknown to see all results.\r\n', 'utf8');
  fs.writeFileSync(path.join(tmp, 'export.json'), JSON.stringify({ Sources: [{ Packages: [{ PackageIdentifier: 'Git.Git' }, { PackageIdentifier: 'Microsoft.VCRedist.2015+.x64' }, { PackageIdentifier: 'tailscale.tailscale' }] }] }));
  fs.writeFileSync(path.join(tmp, 'winget.cmd'), '@echo off\r\nif "%1"=="upgrade" type "%~dp0table.txt"\r\nif "%1"=="export" copy /y "%~dp0export.json" %3 >nul\r\n');
  const script = path.join(tmp, 'run.ps1');
  fs.writeFileSync(script, [
    '. "' + path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1') + '"',
    "Initialize-Upd @{ Quiet = $true; Winget = '" + path.join(tmp, 'winget.cmd') + "' }",
    '$u = Get-WingetUpdates',
    '$out = @([string]@($u.list).Count + " and " + $u.unknown)',
    'foreach ($x in $u.list) { $out += ($x.name + "|" + $x.id + "|" + $x.version + "|" + $x.available) }',
    '[Console]::Out.Write(($out -join [char]10))', ''].join('\r\n'), 'utf8');
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', timeout: 60000 });
  assert.equal(r.stderr.trim(), '');
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), ['4 and 2',
    'Git|Git.Git|2.55.0.3|2.56.1.2',
    'Tailscale|tailscale.tailscale|1.104.5|1.106.4',
    'Visual C++ x64|Microsoft.VCRedist.2015+.x64|14.50.0|14.52.0',
    'Zoom Workplace|Zoom.Zoom|6.0.4 (38135)|6.0.38135']);
});

function fixtures() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-upd-'));
  const winget = path.join(tmp, 'winget.txt');
  fs.writeFileSync(winget, 'Name                                   Id                    Version  Available\r\n' + '-'.repeat(80) + '\r\n' +
    'Git                                    Git.Git               2.55.0.3 2.56.1.2\r\n' +
    'CCleaner                               Piriform.CCleaner     6.10     6.40\r\n' +
    'Zoom Workplace                         Zoom.Zoom             6.1      7.2.5\r\n' +
    'Microsoft Teams                        Microsoft.Teams       24.1     25.1\r\n' +
    '4 upgrades available.\r\n', 'utf8');
  const apps = path.join(tmp, 'apps.json');
  // Each program's own uninstall entry, as the registry has it: Inno Setup, NSIS-style and
  // Chromium-style uninstallers, a quiet uninstall command, a Windows Installer (MSI) product,
  // one with no uninstaller, and one installed for another account that is not signed in.
  fs.writeFileSync(apps, JSON.stringify([
    { name: 'Git', version: '2.55.0.3', publisher: 'The Git Development Community', scope: 'machine', uninstall: '"C:\\Program Files\\Git\\unins000.exe"' },
    { name: 'CCleaner', version: '6.10', publisher: 'Piriform', scope: 'machine', uninstall: '"C:\\Program Files\\CCleaner\\uninst.exe"' },
    { name: 'Zoom Workplace (64-bit)', version: '6.1', publisher: 'Zoom', scope: 'user', quiet: '"C:\\Users\\Pat\\AppData\\Roaming\\Zoom\\uninstall\\Installer.exe" /uninstall /silent' },
    { name: 'TeamViewer', version: '15.1', publisher: 'TeamViewer', scope: 'machine', uninstall: 'C:\\Program Files\\TeamViewer\\uninstall.exe', quiet: 'C:\\Program Files\\TeamViewer\\uninstall.exe /S' },
    { name: 'Wave Browser', version: '1.5', publisher: 'Wavesor', scope: 'user', uninstall: '"C:\\Users\\Pat\\AppData\\Local\\WaveBrowser\\Application\\1.5\\Installer\\setup.exe" --uninstall --channel=stable' },
    { name: 'Mystery Tool', version: '1.0', publisher: '', scope: 'machine', msi: '{12345678-1234-1234-1234-123456789ABC}', uninstall: 'MsiExec.exe /I{12345678-1234-1234-1234-123456789ABC}' },
    { name: 'Notepad++', version: '8.6', publisher: 'Notepad++ Team', scope: 'machine', uninstall: '"C:\\Program Files\\Notepad++\\uninstall.exe"' },
    { name: 'jq', version: '1.8.2', publisher: 'jqlang', scope: 'machine', uninstall: 'winget uninstall --product-code jqlang.jq_Microsoft.Winget.Source_8wekyb3d8bbwe' },
    { name: 'Odd Portable', version: '1.0', publisher: 'Odd Co', scope: 'machine', uninstall: 'winget uninstall --product-code "x" & notepad.exe' },
    { name: 'Old Viewer', version: '2.0', publisher: 'Viewer Co', scope: 'machine' },
    { name: 'Greenshot', version: '1.3', publisher: 'Greenshot', scope: 'machine', uninstall: '"C:\\Program Files\\Greenshot\\unins000.exe"', quiet: '"C:\\Program Files\\Greenshot\\unins000.exe" /SILENT' },
    { name: 'Microsoft Edge', version: '131.0', publisher: 'Microsoft Corporation', scope: 'machine', uninstall: '"C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\131.0\\Installer\\setup.exe" --uninstall --system-level' },
    { name: 'Microsoft Visual C++ 2015-2022 Redistributable (x64) - 14.40', version: '14.40', publisher: 'Microsoft Corporation', scope: 'machine', uninstall: '"C:\\ProgramData\\Package Cache\\{x}\\VC_redist.x64.exe" /uninstall' },
    { name: 'Coupon Helper', version: '3.0', publisher: 'Deals Inc', scope: 'user', account: 'Sam', uninstall: '"C:\\Users\\Sam\\AppData\\Local\\Coupon Helper\\uninstall.exe"' },
    // winget's "Microsoft Teams" is not this add-in, whose name merely starts the same way.
    { name: 'Microsoft Teams Meeting Add-in for Microsoft Office', version: '1.0.24', publisher: 'Microsoft', scope: 'machine', msi: '{AAAAAAAA-1234-1234-1234-123456789ABC}' },
    // Edge under another language's name: known by its uninstall entry's name.
    { name: 'Navigateur Microsoft Edge', version: '131.0', publisher: 'Microsoft Corporation', scope: 'machine', keyName: 'Microsoft Edge', uninstall: '"C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\131.0\\Installer\\setup.exe" --uninstall --system-level' }
  ]), 'utf8');
  fs.mkdirSync(path.join(tmp, 'app', 'Windows 11'), { recursive: true });
  return { tmp, winget, apps, app: path.join(tmp, 'app') };
}
// The internet check reads a local file here: "online" without touching the network.
const netDir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-net-'));
const fileUrl = (p) => 'file:///' + p.replace(/\\/g, '/');
fs.writeFileSync(path.join(netDir, 'ok.txt'), 'Microsoft Connect Test');
const ONLINE = fileUrl(path.join(netDir, 'ok.txt'));
const OFFLINE = fileUrl(path.join(netDir, 'not-there.txt'));
process.env.QAC_NET_URL = ONLINE;
test.after(() => fs.rmSync(netDir, { recursive: true, force: true }));
const ps = (args, net) => spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', UPDATE].concat(args), { encoding: 'utf8', timeout: 120000, env: Object.assign({}, process.env, { QAC_NET_URL: net || ONLINE }) });

test('update step: the choices offered, with the app\'s rules and winget\'s updates', { skip: !onWindows && 'Windows only', timeout: 150000 }, () => {
  const f = fixtures();
  try {
    const r = ps(['-ListOnly', '-AppUpdatesFile', f.winget, '-AppsFile', f.apps, '-AppRoot', f.app, '-PretendWindows10']);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const j = JSON.parse(r.stdout);
    const all = Object.fromEntries(j.programs.map((p) => [p.name, p]));
    const by = Object.fromEntries(j.programs.filter((p) => p.suggested).map((p) => [p.name, p]));
    assert.deepEqual(Object.keys(by).sort(), ['CCleaner', 'Coupon Helper', 'Git', 'Microsoft Teams', 'Mystery Tool', 'TeamViewer', 'Wave Browser', 'Zoom Workplace (64-bit)']);
    // Every installed program is listed (All programs), whatever it is, plus winget's Teams.
    assert.equal(j.programs.length, 17);
    // A winget id is only given to the program it is for: it is also used to remove it.
    const addin = all['Microsoft Teams Meeting Add-in for Microsoft Office'];
    assert.deepEqual([addin.id, addin.canUpdate, addin.canRemove], [null, false, true]);
    assert.deepEqual([by['Microsoft Teams'].id, by['Microsoft Teams'].canUpdate, by['Microsoft Teams'].canRemove], ['Microsoft.Teams', true, false]);
    assert.deepEqual([all['Navigateur Microsoft Edge'].canRemove, all['Navigateur Microsoft Edge'].lock], [false, 'Windows and other programs need it.']);
    assert.deepEqual([all['Old Viewer'].canRemove, all['Old Viewer'].action, all['Old Viewer'].lock], [false, 'keep', 'It has no uninstaller.'], 'no uninstaller: nothing to choose');
    assert.deepEqual([all['Microsoft Edge'].canRemove, all['Microsoft Edge'].action], [false, 'keep'], 'Windows needs Edge');
    const vc = all['Microsoft Visual C++ 2015-2022 Redistributable (x64) - 14.40'];
    assert.deepEqual([vc.canRemove, vc.kind, vc.action], [true, 'needed', 'keep'], 'runtimes can be removed, with a warning');
    const other = by['Coupon Helper'];
    assert.deepEqual([other.canRemove, other.action], [false, 'keep'], 'another account\'s program is not changed from this one');
    assert.match(other.lock, /^Installed for Sam only: sign in as Sam/);
    assert.deepEqual([by.CCleaner.action, by.CCleaner.kind, by.CCleaner.id, by.CCleaner.canUpdate], ['keep', 'flag', 'Piriform.CCleaner', true], 'suggested for removal, but Remove (or Update) is never set for the person');
    assert.deepEqual([by['Wave Browser'].action, by['Wave Browser'].kind, by['Wave Browser'].canUpdate], ['keep', 'pup', false], 'suggested for removal, but Remove is never set for the person');
    assert.deepEqual([by.TeamViewer.action, by.TeamViewer.kind], ['keep', 'remote']);
    assert.deepEqual([by['Mystery Tool'].action, by['Mystery Tool'].kind], ['keep', 'unknown']);
    assert.deepEqual([by.Git.action, by.Git.available], ['update', '2.56.1.2']);
    assert.deepEqual([by['Zoom Workplace (64-bit)'].action, by['Zoom Workplace (64-bit)'].id, by['Zoom Workplace (64-bit)'].scope], ['update', 'Zoom.Zoom', 'user']);
    assert.equal(j.facts.windows10, true);
    assert.match(j.facts.win11Block || '', /Windows 11|30 GB|processor/, 'no Windows 11 files with the app, so the upgrade is not offered');
  } finally { fs.rmSync(f.tmp, { recursive: true, force: true }); }
});

test('update step: a dry run of a plan says what it would run and saves nothing', { skip: !onWindows && 'Windows only', timeout: 150000 }, () => {
  const f = fixtures();
  try {
    const dataDir = path.join(f.tmp, 'data');
    fs.mkdirSync(dataDir);
    const plan = path.join(f.tmp, 'plan.json');
    // "false" as text turns nothing on.
    fs.writeFileSync(plan, JSON.stringify({ restorePoint: true, windowsUpdates: true, includeDrivers: 'false', office: false, vendor: false, win11: false,
      // What runs comes from this PC's own entries: ids and commands in a plan are ignored.
      programs: [{ name: 'CCleaner', id: 'Evil" & calc', action: 'remove', scope: 'machine' },
        { name: 'Wave Browser', action: 'remove', uninstall: 'calc.exe' },
        { name: 'Mystery Tool', action: 'remove' },
        { name: 'TeamViewer', action: 'remove' },
        { name: 'Notepad++', action: 'remove' },
        { name: 'jq', action: 'remove' },
        { name: 'Odd Portable', action: 'remove' },
        { name: 'Greenshot', action: 'remove' },
        { name: 'Coupon Helper', action: 'remove' },
        { name: 'Not On This PC', action: 'remove' },
        { name: 'Microsoft Edge', action: 'remove' },
        { name: 'Git', id: 'Git.Git', action: 'update', scope: 'machine', version: '2.55.0.3', available: '2.56.1.2' }] }), 'utf8');
    const r = ps(['-DryRun', '-PlanFile', plan, '-AppUpdatesFile', f.winget, '-AppsFile', f.apps, '-AppRoot', f.app, '-DataDir', dataDir]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const out = r.stdout;
    const order = ['Make a restore point', 'Remove CCleaner', 'Remove Wave Browser', 'Update Git', 'Install Windows updates'].map((s) => out.indexOf('  ' + s));
    assert.ok(order.every((i) => i > 0) && order.join() === order.slice().sort((a, b) => a - b).join(), 'tasks run in a safe order:\n' + out);
    assert.match(out, /winget uninstall --id "Piriform\.CCleaner" --exact --silent --disable-interactivity --scope machine\n/, 'winget knows CCleaner (it lists an update); as administrator, never by an entry that one account can change');
    assert.ok(!/Evil|calc/.test(out), 'nothing from the plan is run');
    assert.match(out, /Remove jq\s+Dry run: would run winget uninstall --product-code "jqlang\.jq_Microsoft\.Winget\.Source_8wekyb3d8bbwe" --silent --disable-interactivity --accept-source-agreements --scope machine\n/, 'a winget portable program: quietly, by its id');
    assert.match(out, /Remove Odd Portable\s+Dry run: would open its uninstaller on screen/, 'anything else after the id is not taken for a winget command');
    assert.match(out, /would run setup\.exe --uninstall --channel=stable --force-uninstall/, 'Chromium-style uninstaller, silently');
    assert.match(out, /would run msiexec\.exe \/x \{12345678-1234-1234-1234-123456789ABC\} \/qn \/norestart/, 'Windows Installer product, silently');
    assert.match(out, /would run uninstall\.exe \/S/, 'its own quiet uninstall command');
    assert.match(out, /Remove Greenshot\s+Dry run: would run unins000\.exe \/VERYSILENT \/SUPPRESSMSGBOXES \/NORESTART\n/, 'Inno Setup: fully silent, not its own /SILENT');
    assert.match(out, /would open its uninstaller on screen \(uninstall\.exe\)/, 'an uninstaller with no known silent switch opens on screen');
    assert.match(out, /Remove Coupon Helper\s+It cannot be changed here\. Installed for Sam only: sign in as Sam to change it\./);
    assert.match(out, /Remove Not On This PC\s+It is not installed on this PC\./);
    assert.match(out, /Remove Microsoft Edge\s+It cannot be changed here\. Windows and other programs need it\./);
    assert.match(out, /winget upgrade --id "Git\.Git" --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity/);
    assert.match(out, /would run windows_update\.ps1 -Mode Install\r?\n/, 'no drivers, and the update server setting is not touched');
    assert.match(out, /Dry run: nothing was changed/);
    assert.deepEqual(fs.readdirSync(dataDir), [], 'a dry run saves no update.json');
  } finally { fs.rmSync(f.tmp, { recursive: true, force: true }); }
});

const CORE = path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1');
const psFile = (body, timeout) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-ps-'));
  const file = path.join(dir, 'run.ps1');
  fs.writeFileSync(file, body, 'utf8');
  try { return spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', file], { encoding: 'utf8', timeout: timeout || 120000 }); }
  finally { fs.rmSync(dir, { recursive: true, force: true }); }
};
const coreInit = (dataDir, scriptDir) => ". '" + CORE + "'\r\nInitialize-Upd @{ ScriptDir = '" + (scriptDir || path.join(ROOT, 'apps', 'core', 'collect')) + "'; AppRoot = '" + dataDir + "'; DataDir = '" + dataDir + "'; DryRun = $false; Quiet = $true; Windowed = $false; Winget = $null }\r\n$U = $global:QacCoreUpd\r\n";

// ------------------------------------------------------------------ the restore point --

// Windows' restore point commands, stood in for: Checkpoint-Computer behaves as $mode says.
const rpMocks = (mode) => [
  "$global:Points = @(@{ SequenceNumber = 40; Description = 'Before Guard & Guide updates' })",
  "$global:Freq = 1440; $global:FreqLog = @(); $global:Enabled = $false; $global:Calls = @()",
  'function Get-ComputerRestorePoint { [CmdletBinding()] param() foreach ($p in $global:Points) { New-Object PSObject -Property $p } }',
  'function Get-RestoreFrequency { return $global:Freq }',
  'function Set-RestoreFrequency($Minutes) { $global:FreqLog += [string]$Minutes; $global:Freq = $Minutes }',
  "function Enable-ComputerRestore { [CmdletBinding()] param($Drive) if ('" + mode + "' -eq 'never') { throw 'Access is denied' }; $global:Enabled = $true }",
  'function Checkpoint-Computer { [CmdletBinding()] param($Description, $RestorePointType)',
  "  $m = '" + mode + "'",
  "  if ($m -eq 'never' -or ($m -eq 'off' -and -not $global:Enabled)) { throw 'The service cannot be started because it is disabled.' }",
  "  if ($m -eq 'silent') { return }",
  "  if ($m -eq 'daily' -and $global:Freq -ne 0) { return }",
  '  $global:Points += @{ SequenceNumber = 41; Description = $Description } }',
  // The tasks after it only say that they ran.
  "function Invoke-ProgramAction($T) { $global:Calls += $T.title; Set-Task $T 'done' 'ran' }",
  "function Invoke-QacCoreScript($T) { $global:Calls += $T.title; Set-Task $T 'done' 'ran' }",
  'function Remove-StaleTasks {}', ''].join('\r\n');

test('restore point: made fresh and confirmed by Windows, with its daily limit lifted only for the moment', { skip: !onWindows && 'Windows only', timeout: 120000 }, () => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-rp-'));
  try {
    const run = (mode) => {
      const r = psFile(coreInit(dataDir) + rpMocks(mode) + [
        "$r = New-VerifiedRestorePoint 'Before Guard & Guide updates'",
        "[Console]::Out.Write(([string]$r.ok) + '|' + $r.message + '|' + $r.help + '|' + ($global:FreqLog -join ','))", ''].join('\r\n'));
      assert.equal(r.status, 0, r.stderr + r.stdout);
      assert.equal(r.stderr.trim(), '');
      return r.stdout.split('|');
    };
    let [ok, msg, help, freq] = run('works');
    assert.equal(ok, 'True'); assert.equal(msg, 'Made a restore point'); assert.equal(help, '');
    assert.equal(freq, '0,1440', 'the once-a-day limit is lifted, then put back as it was');
    [ok, msg] = run('daily');
    assert.equal(ok, 'True', 'Windows\'s once-a-day limit does not stop it');
    [ok, msg, help, freq] = run('silent');
    assert.equal(ok, 'False', 'a command that finishes without a new restore point is not taken for one (an older one does not count)');
    assert.match(msg, /^Could not make a restore point \(Windows did not make it\)$/);
    assert.match(help, /System Protection is on for drive/);
    assert.equal(freq, '0,1440');
    [ok, msg] = run('off');
    assert.equal(ok, 'True');
    assert.match(msg, /^Turned on System Restore for drive .+ and made a restore point$/);
    [ok, msg, help, freq] = run('never');
    assert.equal(ok, 'False');
    assert.match(msg, /^Could not make a restore point \(Access is denied\)$/);
    assert.equal(freq, '0,1440', 'put back even when it fails');
    // A long reason of Windows' is shortened, never the advice after it.
    const long = psFile(coreInit(dataDir) + rpMocks('never').replace('Access is denied', 'The service cannot be started. '.repeat(20)) + "$t = @{}; New-QacCoreRestorePoint $t; [Console]::Out.Write($t.detail)");
    assert.match(long.stdout, /^Could not make a restore point \(The service .*, so nothing was updated\. .*then try again\.$/, long.stderr);
  } finally { fs.rmSync(dataDir, { recursive: true, force: true }); }
});

test('restore point: without one nothing else runs, whatever the plan says; with one the rest goes ahead', { skip: !onWindows && 'Windows only', timeout: 120000 }, () => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-rp-'));
  try {
    const run = (mode) => {
      const r = psFile(coreInit(dataDir) + rpMocks(mode) + [
        // The plan asks for no restore point: one is made all the same, first.
        "$plan = @{ restorePoint = $false; windowsUpdates = $true; includeDrivers = $false; office = $false; vendor = $false; win11 = $false; programs = @(@{ name = 'Git'; id = 'Git.Git'; action = 'update'; scope = 'machine'; version = '1'; available = '2' }, @{ name = 'Toolbar'; id = 'Bad.Toolbar'; action = 'remove'; scope = 'machine' }) }",
        '$tasks = Get-PlanTasks $plan @{}',
        '$run = Invoke-Plan $tasks @{} $null',
        "$out = @($tasks | ForEach-Object { $_.kind + ':' + $_.state + ':' + $_.detail })",
        "$out += 'calls:' + ($global:Calls -join ',')",
        "$out += 'step:' + (@($run.steps | ForEach-Object { $_.key + '=' + $_.state }) -join ',')",
        "$out += 'programs:' + (@($run.programs | ForEach-Object { $_.name + '=' + $_.result }) -join ',')",
        "[Console]::Out.Write($out -join [char]10)", ''].join('\r\n'));
      assert.equal(r.status, 0, r.stderr + r.stdout);
      return r.stdout.split('\n');
    };
    let out = run('never');
    assert.match(out[0], /^restore:failed:Could not make a restore point \(Access is denied\), so nothing was updated\. Check that System Protection/);
    assert.deepEqual(out.slice(1, 4), ['program:skipped:Not started: no restore point could be made', 'program:skipped:Not started: no restore point could be made', 'windows:skipped:Not started: no restore point could be made']);
    assert.equal(out[4], 'calls:', 'nothing else ran');
    assert.equal(out[5], 'step:restore-point=failed');
    assert.equal(out[6], 'programs:Toolbar=skipped,Git=skipped');
    out = run('works');
    assert.equal(out[0], 'restore:done:Made a restore point');
    assert.equal(out[4], 'calls:Remove Toolbar,Update Git,Install Windows updates', 'the restore point first, then the rest');
  } finally { fs.rmSync(dataDir, { recursive: true, force: true }); }
});

test('restore point: a dry run told it cannot be made runs nothing and says so', { skip: !onWindows && 'Windows only', timeout: 150000 }, () => {
  const f = fixtures();
  try {
    const dataDir = path.join(f.tmp, 'data');
    fs.mkdirSync(dataDir);
    const plan = path.join(f.tmp, 'plan.json');
    fs.writeFileSync(plan, JSON.stringify({ restorePoint: false, windowsUpdates: true, includeDrivers: false, office: false, vendor: false, win11: false,
      programs: [{ name: 'Git', id: 'Git.Git', action: 'update', scope: 'machine', version: '2.55.0.3', available: '2.56.1.2' }] }), 'utf8');
    const r = ps(['-DryRun', '-PretendNoRestorePoint', '-PlanFile', plan, '-AppUpdatesFile', f.winget, '-AppsFile', f.apps, '-AppRoot', f.app, '-DataDir', dataDir]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.match(r.stdout, /Make a restore point\s+Making a restore point\.\s+Dry run: pretended that no restore point could be made, so nothing was updated\./);
    assert.match(r.stdout, /Nothing was updated, because no restore point could be made\./);
    assert.match(r.stdout, /Update Git\s+Not started: no restore point could be made/);
    assert.match(r.stdout, /Install Windows updates\s+Not started: no restore point could be made/);
    assert.ok(!/would run/.test(r.stdout), 'nothing would have run:\n' + r.stdout);
  } finally { fs.rmSync(f.tmp, { recursive: true, force: true }); }
});

test('update.json: saved after each task, each run added, a damaged file kept aside', { skip: !onWindows && 'Windows only', timeout: 60000 }, () => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-log-'));
  try {
    fs.writeFileSync(path.join(dataDir, 'update.json'), '{"version":1,"runs":[{"startedAt":"2026-01-01T00:00:00Z"', 'utf8');
    const r = psFile(coreInit(dataDir) + [
      "$U.Run = @{ id = 'a'; startedAt = '2026-12-10T20:00:00Z'; finishedAt = ''; computer = 'PC'; steps = @(); programs = @(@{ name = 'One'; result = 'done' }); restartNeeded = $false; dryRun = $false }",
      'Save-Progress',
      "$U.Run.programs += @{ name = 'Two'; result = 'done' }",
      'Save-Progress',
      "$U.Run = @{ id = 'b'; startedAt = '2026-12-10T21:00:00Z'; finishedAt = ''; computer = 'PC'; steps = @(); programs = @(); restartNeeded = $false; dryRun = $false }",
      'Save-Progress'].join('\r\n'));
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const names = fs.readdirSync(dataDir).sort();
    assert.equal(names.length, 2, names.join());
    assert.match(names[0], /^update \(unreadable \d{4}-\d\d-\d\d \d{6}\)\.json$/, 'the damaged file is kept');
    const j = JSON.parse(fs.readFileSync(path.join(dataDir, 'update.json'), 'utf8').replace(/^\uFEFF/, ''));
    assert.deepEqual(j.runs.map((x) => x.id), ['a', 'b'], 'one entry per run');
    assert.deepEqual(j.runs[0].programs.map((x) => x.name), ['One', 'Two'], 'the run is saved as it goes');
    assert.ok(j.runs.every((x) => x.finishedAt));
  } finally { fs.rmSync(dataDir, { recursive: true, force: true }); }
});

test('update step: a copied script that runs too long is stopped, with what it started', { skip: !onWindows && 'Windows only', timeout: 90000 }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-care-'));
  try {
    fs.mkdirSync(path.join(dir, 'update'));
    const pidFile = path.join(dir, 'child.txt');
    fs.writeFileSync(path.join(dir, 'update', 'slow.ps1'), [
      "$c = Start-Process powershell.exe -ArgumentList '-NoProfile -Command Start-Sleep -Seconds 120' -WindowStyle Hidden -PassThru",
      "Set-Content -Path '" + pidFile + "' -Value $c.Id",
      "Write-Output ('@@QAC_CORE_STEP@@' + '{\"state\":\"running\",\"message\":\"Working\"}')",
      'Start-Sleep -Seconds 120'].join('\r\n'), 'utf8');
    const t0 = Date.now();
    const r = psFile(coreInit(dir, dir) + [
      "$U.Run = @{ steps = @(); programs = @() }",
      "$task = @{ kind = 'office'; title = 'Slow'; state = 'running'; detail = '' }",
      "Invoke-QacCoreScript $task 'office' 'slow.ps1' '' 8",
      "'STATE=' + $U.Run.steps[0].state + '|' + $U.Run.steps[0].message",
      'Start-Sleep -Seconds 2',
      "$id = [int](Get-Content '" + pidFile + "')",
      "'CHILD=' + [bool](Get-Process -Id $id -ErrorAction SilentlyContinue)"].join('\r\n'));
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.ok(Date.now() - t0 < 60000, 'it did not wait for the script');
    assert.match(r.stdout, /STATE=attention\|It did not finish within 8 seconds and was stopped/);
    assert.match(r.stdout, /CHILD=False/, 'what the script started is stopped too');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('update step: who made the PC (for its drivers card), and the Windows 11 files found unzipped one folder down', { skip: !onWindows && 'Windows only', timeout: 180000 }, () => {
  const appRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-maker-'));
  try {
    const w11 = path.join(appRoot, 'Windows 11');
    fs.mkdirSync(path.join(w11, 'Win11_26H2_English_x64', 'sources'), { recursive: true });
    fs.writeFileSync(path.join(w11, 'Win11_26H2_English_x64', 'setup.exe'), '');
    fs.writeFileSync(path.join(w11, 'Win11_25H2_English_x64.iso'), '');
    const makers = ['ASUSTeK COMPUTER INC.', 'Acer', 'Micro-Star International Co., Ltd.', 'Microsoft Corporation', 'System manufacturer', 'To Be Filled By O.E.M.', 'Framework', 'Dell Inc.', 'HP', 'Hewlett-Packard', 'LENOVO'];
    const r = psFile(coreInit(appRoot) + makers.map((m) => "$U.PretendMaker = '" + m + "'; $f = Get-Facts; Write-Output ('M|" + m + "|' + $f.vendor + '|' + $f.maker)").join('\r\n') +
      "\r\n$s = Get-Windows11Source; Write-Output ('W11|' + $s.kind + '|' + $s.label)", 180000);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const got = Object.fromEntries(r.stdout.split(/\r?\n/).filter((l) => l.startsWith('M|')).map((l) => { const p = l.split('|'); return [p[1], p[2] + '|' + p[3]]; }));
    assert.deepEqual(got, {
      'ASUSTeK COMPUTER INC.': '|ASUS', Acer: '|Acer', 'Micro-Star International Co., Ltd.': '|MSI', 'Microsoft Corporation': '|Microsoft',
      'System manufacturer': '|', 'To Be Filled By O.E.M.': '|', Framework: '|Framework',
      'Dell Inc.': 'Dell|', HP: 'HP|', 'Hewlett-Packard': 'HP|', LENOVO: 'Lenovo|'
    }, 'a maker with its own tool is updated by it; any other is named plainly, or left blank when the PC does not say');
    assert.match(r.stdout, /W11\|folder\|Win11_26H2_English_x64\r?\n/, 'the unzipped files are used before an ISO');
  } finally { fs.rmSync(appRoot, { recursive: true, force: true }); }
});

// ------------------------------------------------------------ the fixes --

// Runs PowerShell with the core loaded (a fresh folder as the dataDir); returns its lines.
function core(lines, env) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-core-'));
  const file = path.join(dir, 'run.ps1');
  fs.writeFileSync(file, coreInit(dir) + "$dir = '" + dir + "'\r\n" + lines.join('\r\n'), 'utf8');
  try {
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', file], { encoding: 'utf8', timeout: 120000, env: Object.assign({}, process.env, env || {}) });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.equal(r.stderr.trim(), '', r.stderr);
    return r.stdout.trim().split(/\r?\n/);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
}
const LOST = 'This PC lost its internet connection. Connect it and run the update step again.';
const CLOCK = 'The date or time on this PC looks wrong. Set it in Settings, under Time & language, then run the updates again.';
const win = { skip: !onWindows && 'Windows only', timeout: 150000 };
const RUN = "$U.Run = @{ id = 'r'; steps = @(); programs = @(); restartNeeded = $false; finishedAt = '' }";

test('internet: checked with Windows\' test page, and connection error codes are said in words', win, () => {
  assert.deepEqual(core(['Test-Internet', "$env:QAC_NET_URL = '" + OFFLINE + "'", 'Test-Internet']), ['True', 'False']);
  const codes = ['0x8024402C', '0x80072EE7', '0x80072EFD', '0x80072EE2', '0x80240438', '0x8024401C', '-2147012889'];
  // An answer of Microsoft's server, and a wrong clock, are no lost connection.
  const server = ['0x80244010', '0x80244016', '0x80244017', '0x80244022'];
  const got = core(codes.concat(server, '0x80072F8F').map((c) => '(Get-ExitMeaning ([int]' + (c[0] === '-' ? c : "'" + c + "'") + ')).message'));
  assert.deepEqual(got, codes.map(() => LOST).concat(server.map((c) => 'It did not finish (code ' + c + ').'), CLOCK));
  // The Windows Update script says the same.
  const wu = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'windows_update.ps1');
  const said = core(["$ast = [Management.Automation.Language.Parser]::ParseFile('" + wu + "', [ref]$null, [ref]$null)",
    "$fn = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-WuaCause' }, $true)",
    'Invoke-Expression $fn.Extent.Text',
    "'0x80072EE7', '0x8024001F', '0x80246005', '0x80072F8F', '" + server.join("', '") + "' | ForEach-Object { '[' + (Get-WuaCause ([int]$_)) + ']' }"]);
  assert.deepEqual(said, [LOST, LOST, LOST, CLOCK].concat(server.map(() => '')).map((x) => '[' + x + ']'));
});

// The Windows Update script, run whole with Windows Update stood in for: what it searches for, installs
// and leaves alone, and its last line. $o: the updates on offer (after: offered once that one is in).
const WU_MOCKS = String.raw`
Add-Type -TypeDefinition 'namespace WtsPostImage { public class WuaCallback { } public static class Pc { public static double AwakeSeconds = 1000; public static bool Enrolled; } }'
$global:server = $null; $global:domain = $false
function global:U([string]$Title, [int]$Type = 1, [bool]$Browse = $false, [bool]$Auto = $true, [string]$Category = 'other', [string]$Fails = '', [string]$After = '') {
    $u = [pscustomobject]@{ Title = $Title; Type = $Type; BrowseOnly = $Browse; AutoSelectOnWebSites = $Auto; Categories = @([pscustomobject]@{ CategoryID = $Category }); Identity = [pscustomobject]@{ UpdateID = $Title }
        IsDownloaded = $false; EulaAccepted = $false; InstallationBehavior = [pscustomobject]@{ Impact = 0 }; Fails = $Fails; After = $After }
    $u | Add-Member ScriptMethod AcceptEula { $this.EulaAccepted = $true } -PassThru
}
function global:Coll($Items) {
    $c = [pscustomobject]@{ L = New-Object System.Collections.ArrayList }
    $c | Add-Member ScriptProperty Count { $this.L.Count }
    $c | Add-Member ScriptMethod Item { param($i) $this.L[$i] }
    $c | Add-Member ScriptMethod Add { param($x) $this.L.Add($x) }
    foreach ($x in @($Items)) { if ($x) { [void]$c.L.Add($x) } }
    return $c
}
function global:Job {
    $j = [pscustomobject]@{ IsCompleted = (-not $global:stuck) }
    $j | Add-Member ScriptMethod GetProgress { [WtsPostImage.Pc]::AwakeSeconds += 9000; [pscustomobject]@{ PercentComplete = 1; CurrentUpdateIndex = 0 } }
    $j | Add-Member ScriptMethod RequestAbort { $global:aborted = $true }
    $j | Add-Member ScriptMethod CleanUp { }
    return $j
}
$global:session = [pscustomobject]@{ x = 0 }
$global:session | Add-Member ScriptMethod CreateUpdateSearcher {
    $global:searcher = [pscustomobject]@{ ServerSelection = 0 }
    $global:searcher | Add-Member ScriptMethod Search { param($c)
        $global:criteria = $c
        if ($global:searchError) { throw (New-Object System.Runtime.InteropServices.COMException 'Exception from HRESULT', ([int]$global:searchError)) }
        [pscustomobject]@{ ResultCode = 2; Warnings = @(); Updates = (Coll @($global:o | Where-Object { $global:in -notcontains $_.Title -and (-not $_.After -or $global:in -contains $_.After) })) } }
    return $global:searcher
}
$global:session | Add-Member ScriptMethod CreateUpdateDownloader {
    $d = [pscustomobject]@{ Updates = $null }
    $d | Add-Member ScriptMethod BeginDownload { param($a, $b, $c) Job }
    $d | Add-Member ScriptMethod EndDownload { param($j) foreach ($x in $this.Updates.L) { $x.IsDownloaded = $true }; [pscustomobject]@{ ResultCode = 2; HResult = 0 } }
    return $d
}
$global:session | Add-Member ScriptMethod CreateUpdateInstaller {
    $d = [pscustomobject]@{ Updates = $null }
    $d | Add-Member ScriptMethod BeginInstall { param($a, $b, $c) Job }
    $d | Add-Member ScriptMethod EndInstall { param($j)
        $r = [pscustomobject]@{ ResultCode = 2; RebootRequired = $false; U = $this.Updates }
        foreach ($x in $this.Updates.L) { if ($x.Fails) { $r.ResultCode = 4 } else { $global:in += $x.Title } }
        $r | Add-Member ScriptMethod GetUpdateResult { param($i) $f = $this.U.Item($i).Fails; [pscustomobject]@{ ResultCode = $(if ($f) { 4 } else { 2 }); HResult = [int]$(if ($f) { $f } else { 0 }) } }
        return $r }
    return $d
}
function global:New-Object {
    [CmdletBinding()] param([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)][object[]]$ArgumentList, [string]$ComObject)
    if ($ComObject -eq 'Microsoft.Update.UpdateColl') { return (Coll @()) }
    if ($ComObject -eq 'Microsoft.Update.Session') { return $global:session }
    Microsoft.PowerShell.Utility\New-Object @PSBoundParameters
}
function global:Get-ItemProperty { param($LiteralPath, $Name, $ErrorAction) if ($null -eq $global:server) { throw 'no such value' }; [pscustomobject]@{ UseWUServer = $global:server } }
function global:Get-CimInstance { param($ClassName, $ErrorAction) [pscustomobject]@{ PartOfDomain = $global:domain } }
function global:Get-ChildItem { param($LiteralPath, $ErrorAction) }
function global:Run([string]$Name, $Offers, [switch]$Drivers) {
    $global:o = $Offers; $global:in = @(); $global:criteria = ''; $global:searcher = $null; $last = $null
    $lines = @(); try { & $wu -Mode Install -IncludeDrivers:$Drivers | ForEach-Object { $lines += $_ } } catch { }
    foreach ($l in $lines) { if ("$l".StartsWith('@@QAC_CORE_STEP@@')) { $last = $l.Substring(17) | ConvertFrom-Json } }
    ConvertTo-Json -Compress @{ name = $Name; in = @($global:in); criteria = $global:criteria; server = $(if ($global:searcher) { $global:searcher.ServerSelection } else { 'none' }); state = $last.state; message = $last.message; restart = $last.restart_required }
}
`;
test('Windows Update: only what Windows recommends is installed, drivers only when chosen, never a new Windows version; a work or school keeps its update server', win, () => {
  const wu = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'windows_update.ps1');
  const offers = "@((U '2026-12 Cumulative Update for Windows 11 (KB5071234)'), (U 'Later Update' -After '2026-12 Cumulative Update for Windows 11 (KB5071234)'), (U '2026-12 Preview' -Browse $true), (U 'Not picked by Windows' -Auto $false), " +
    "(U 'Realtek - MEDIA' -Type 2), (U 'Old optional driver' -Type 2 -Auto $false), (U 'Later driver' -Type 2 -After '2026-12 Cumulative Update for Windows 11 (KB5071234)'), (U 'Windows 11, version 26H2' -Category '3689bdc8-b205-4af4-8d4a-a63924c5e9d5'))";
  const long = "(U '2026-12 Cumulative Update for Windows 11, version 26H2 for x64-based Systems (KB5071234)' -Fails ";
  const r = psFile("$wu = '" + wu.replace(/'/g, "''") + "'\r\n" + WU_MOCKS + [
    "Run 'plain' " + offers,
    "Run 'drivers' " + offers + ' -Drivers',
    "Run 'version' @(U 'Feature update to Windows 11, version 26H2')",
    "Run 'nothing' @()",
    "Run 'full' @((U 'One'), " + long + "'0x80070070'))",
    "Run 'restart' @(" + long + "'0x80240016'))",
    "Run 'unknown' @(" + long + "'0x80070643'))",
    "$global:searchError = '0x80070422'; Run 'off' @(U 'One')",
    "$global:searchError = '0x80240016'; Run 'restart first' @(U 'One')",
    "$global:searchError = '0x80072EE7'; Run 'offline' @(U 'One'); $global:searchError = ''",
    // A download that never ends, with the PC awake: the time awake counts, not the clock on the wall.
    "$global:stuck = $true; $global:aborted = $false; Run 'stuck' @(U 'One'); $global:stuck = $false; 'aborted=' + $global:aborted",
    // An update server set by policy.
    "$global:server = 1; $global:domain = $true; Run 'domain' @(U 'One')",
    "$global:domain = $false; [WtsPostImage.Pc]::Enrolled = $true; Run 'enrolled' @(U 'One')",
    "[WtsPostImage.Pc]::Enrolled = $false; Run 'left behind' @(U 'One')",
    "$global:server = 0; $global:domain = $true; Run 'no server' @(U 'One')"].join('\r\n'));
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.equal(r.stderr.trim(), '');
  const lines = r.stdout.trim().split(/\r?\n/);
  const got = Object.fromEntries(lines.filter((l) => l[0] === '{').map((l) => JSON.parse(l)).map((x) => [x.name, x]));
  const CU = '2026-12 Cumulative Update for Windows 11 (KB5071234)';
  assert.deepEqual(got.plain.in, [CU, 'Later Update'], 'no Preview, optional, driver or version update, also not in the later round');
  assert.equal(got.plain.criteria, "(IsInstalled=0 and Type='Software' and IsHidden=0)", 'drivers are not even searched for');
  assert.equal(got.plain.state, 'done');
  assert.equal(got.plain.message, 'Installed 2 update(s): ' + CU + '; Later Update. Windows 11, version 26H2 is also available, in Settings > Windows Update.');
  assert.deepEqual(got.drivers.in, [CU, 'Realtek - MEDIA', 'Later Update', 'Later driver'], 'only the drivers Windows recommends');
  assert.match(got.drivers.criteria, /Type='Driver'/);
  assert.deepEqual([got.version.in, got.version.state, got.version.message], [[], 'bypassed', 'Bypassed - Windows found no updates for this PC. Windows 11, version 26H2 is available, in Settings > Windows Update.']);
  assert.deepEqual([got.nothing.state, got.nothing.message], ['bypassed', 'Bypassed - Windows found no updates for this PC.']);
  // What did not install: a short name, then the reason and the next step in full.
  assert.deepEqual([got.full.state, got.full.message, got.full.restart], ['attention', 'Installed 1 update(s); 1 need attention. 2026-12 Cumulative Update for Windows...: The drive is too full. Free up some space, then run the updates again.', false]);
  assert.deepEqual([got.restart.message, got.restart.restart], ['No update was installed. 2026-12 Cumulative Update for Windows...: Windows needs a restart first. Restart the PC, then run the updates again.', true]);
  assert.equal(got.unknown.message, 'No update was installed. 2026-12 Cumulative Update for Windows...: It did not install. Restart the PC, then run the updates again.');
  assert.equal(got.off.message, 'Windows Update could not check for updates. The Windows Update service is switched off on this PC. Ask someone you trust to switch it on, then run the updates again.');
  assert.deepEqual([got['restart first'].message, got['restart first'].restart], ['Windows Update could not check for updates. Windows needs a restart first. Restart the PC, then run the updates again.', true]);
  assert.equal(got.offline.message, LOST);
  assert.match(got.stuck.message, /^No update was installed\. Windows Update took too long and was stopped\./);
  assert.ok(lines.includes('aborted=True'));
  for (const n of ['domain', 'enrolled']) assert.deepEqual([got[n].in, got[n].server, got[n].state, got[n].message], [[], 'none', 'bypassed', 'Bypassed - Updates on this computer are managed by your work or school, so this app leaves Windows updates to them.'], n);
  assert.deepEqual([got['left behind'].in, got['left behind'].server], [['One'], 2], 'nobody manages this PC: Microsoft is asked, for this search only');
  assert.deepEqual([got['no server'].in, got['no server'].server], [['One'], 0], 'managed, but with no server of its own: Windows Update as usual');
  // The setting itself is never written, so there is nothing to put back after a crash.
  assert.doesNotMatch(fs.readFileSync(wu, 'utf8'), /(Set|New|Remove)-ItemProperty|(Restart|Stop)-Service|UtcNow/);
});

test('progress: winget\'s output gives the stage and how far the download is; news is dated', win, () => {
  const got = core([
    "$t = @{ stage = 'Download'; percent = $null }",
    "Read-WingetNews $t 'Downloading https://x/y.exe   5.00 MB / 20.0 MB'; '{0} {1}' -f $t.stage, $t.percent",
    "Read-WingetNews $t 'Successfully verified installer hash'; '{0} [{1}]' -f $t.stage, $t.percent",
    "Read-WingetNews $t 'Starting package install...'; '{0}' -f $t.stage",
    // A real run of a stand-in: the output is read as it comes.
    "Set-Content -Path (Join-Path $dir 'w.cmd') -Value '@echo off', 'echo Downloading x 1 MB / 4 MB', 'echo Starting package install...', 'exit /b 5' -Encoding ascii",
    "$t = @{ stage = 'Download'; percent = $null; skip = ''; newsAt = $null }",
    "$r = Invoke-Watched $t (Join-Path $dir 'w.cmd') '' 60",
    "'{0} {1} {2}' -f $r.code, $t.stage, [bool]$t.newsAt"]);
  assert.deepEqual(got, ['Download 0.25', 'Prepare []', 'Install', '5 Install True']);
});

// Sets a task's skip, as a click in the window does, as soon as "ping -n <N>" is running (the stand-in
// for a download or an installer), with $Gone once it has ended again, or for 0 two seconds from now.
const SKIP_SOON = "function Skip-Soon($Task, [int]$N, [bool]$Gone) { $k = [powershell]::Create(); [void]$k.AddScript({ param($t, $n, $gone)\r\n" +
  "    $runs = { @(Get-CimInstance Win32_Process -Filter \"Name='PING.EXE'\" | Where-Object { $_.CommandLine -match ('-n ' + $n + ' ') }).Count -gt 0 }\r\n" +
  "    if ($n -eq 0) { Start-Sleep -Seconds 2 } else { while (-not (& $runs)) { Start-Sleep -Milliseconds 200 } }\r\n" +
  "    while ($gone -and (& $runs)) { Start-Sleep -Milliseconds 200 }\r\n" +
  "    $t.skip = 'skip' }).AddArgument($Task).AddArgument($N).AddArgument($Gone); [void]$k.BeginInvoke() }\r\n" +
  "function Left([int]$N) { Start-Sleep -Seconds 1; @(Get-CimInstance Win32_Process -Filter \"Name='PING.EXE'\" | Where-Object { $_.CommandLine -match ('-n ' + $N + ' ') }).Count }\r\n" +
  "$ping = Join-Path $env:SystemRoot 'System32\\PING.EXE'; $cmd = Join-Path $env:SystemRoot 'System32\\cmd.exe'\r\n" +
  "function T { @{ stage = 'Download'; skip = ''; newsAt = $null } }";

test('skip: a download is stopped at once; an installer at work may finish, for a while; waiting ones are recorded as chosen', win, () => {
  const got = core([SKIP_SOON,
    "$t = T; Skip-Soon $t 87; $r = Invoke-Watched $t $ping '-n 87 127.0.0.1' 120",
    "'download: skipped={0} left={1}' -f $r.skipped, (Left 87)",
    // A program it started: an installer, which is not cut off.
    "$t = T; Skip-Soon $t 8; $r = Invoke-Watched $t $cmd '/c ping -n 8 127.0.0.1 & exit 5' 120",
    "'installer: skipped={0} code={1}' -f $r.skipped, $r.code",
    "$t = T; Skip-Soon $t 9; $r = Invoke-Watched $t $ping '-n 9 127.0.0.1' 120 $true",
    "'uninstaller: skipped={0} code={1}' -f $r.skipped, $r.code",
    '$FinishSec = 3',
    "$t = T; Skip-Soon $t 88; $r = Invoke-Watched $t $cmd '/c ping -n 88 127.0.0.1' 120",
    "'too long: skipped={0} left={1}' -f $r.skipped, (Left 88)",
    "'version: ' + (Wait-NewVersion @{ skip = 'skip' } @{ test = @{ DisplayVersion = '1' } } '1')",
    // Waiting: skipped and ignored before their turn; "Ignore" chosen on the first screen, and too late to stop the update.
    "$U.Ignores = @(@{ name = 'Three'; id = 'x.Three'; version = '1'; available = '2' })",
    "$plan = @{ programs = @(@{ name = 'One'; id = 'x.One'; action = 'update' }, @{ name = 'Two'; id = 'x.Two'; action = 'update' }, @{ name = 'Four'; id = 'x.Four'; action = 'update' }) }",
    "function New-VerifiedRestorePoint($D) { @{ ok = $true; message = 'Made a restore point'; help = '' } }",
    "function Invoke-ProgramAction($Task) { $Task.rec = @{ name = $Task.item.name; id = $Task.item.id; action = 'update'; result = ''; code = 0; message = '' }; $U.Run.programs += $Task.rec; $Task.skip = 'ignore'; Complete-Program $Task $Task.rec 'done' 'Updated' }",
    '$tasks = Get-PlanTasks $plan @{}',
    "$tasks[1].skip = 'skip'; $tasks[2].skip = 'ignore'",
    '[void](Invoke-Plan $tasks @{} $null)',
    "foreach ($x in $tasks) { $x.state + '|' + $x.detail }",
    "(Get-Content (Join-Path $U.DataDir 'update.json') -Raw | ConvertFrom-Json).runs[0].programs | ForEach-Object { $_.name + '|' + $_.action + '|' + $_.result + '|' + $_.message }",
    "(New-Object Collections.ArrayList) | Out-Null"]);
  assert.deepEqual(got, ['download: skipped=True left=0', 'installer: skipped=False code=5', 'uninstaller: skipped=False code=0', 'too long: skipped=True left=0', 'version: True',
    'done|Made a restore point', 'skipped|Skipped', 'skipped|Ignored: not suggested again', 'done|Updated',
    'Three|ignore|done|Ignored: not suggested again', 'One|update|skipped|Skipped', 'Two|ignore|done|Ignored: not suggested again', 'Four|update|done|Updated', 'Four|ignore|done|Ignored: not suggested again']);
});

// A program of one account runs through a scheduled task. Here the task commands are stand-ins that
// start its program directly, and its folder is in the test's own. (Their module is loaded first:
// loading it later would put the real commands back.)
test('skip and time limit for a program of one account: winget is stopped with its hidden start, an installer may finish, an open uninstaller is left open', win, () => {
  const got = core([SKIP_SOON,
    'Import-Module ScheduledTasks',
    '$env:ProgramData = $dir',
    "function Register-ScheduledTask { param($TaskName, $Description, $Action, $Principal, $Settings, $ErrorAction) $script:task = $Action; 'limit=' + $Settings.ExecutionTimeLimit + ' ' + $Description | Out-File (Join-Path $dir 'task.txt') }",
    'function Start-ScheduledTask { param($TaskName, $ErrorAction) $script:proc = Start-Process $script:task.Execute $script:task.Arguments -PassThru; [void]$script:proc.Handle; $script:at = Get-Date }',
    '$slow = 0; function Ended { $script:proc.HasExited -and [DateTime]::Now -ge $script:proc.ExitTime.AddSeconds($script:slow) }',
    "function Get-ScheduledTaskInfo { param($TaskName, $ErrorAction) @{ LastRunTime = $script:at; LastTaskResult = $(if (Ended) { $script:proc.ExitCode } else { 267009 }) } }",
    "function Get-ScheduledTask { param($TaskName, $ErrorAction) @{ State = $(if (Ended) { 'Ready' } else { 'Running' }) } }",
    'function Unregister-ScheduledTask { [CmdletBinding(SupportsShouldProcess)] param($TaskName) }; function Stop-ScheduledTask { param($TaskName, $ErrorAction) Stop-Process -Id $script:proc.Id -Force -ErrorAction $ErrorAction }',
    "foreach ($c in 'Register', 'Start', 'Get', 'Unregister', 'Stop') { if ((Get-Command ($c + '-ScheduledTask')).Source) { throw 'a real task command' } }",
    "$t = T; Skip-Soon $t 81; $r = Invoke-AsUser $ping '-n 81 127.0.0.1' 120 '' $t",
    "'download: skipped={0} left={1}' -f $r.skipped, (Left 81)",
    // (Skipped when its installer has ended and it only finishes up itself, on a busy PC: the task still runs 12 seconds after its program ended.)
    "$slow = 12; $t = T; Skip-Soon $t 11 $true; $r = Invoke-AsUser (Join-Path $PSHOME 'powershell.exe') '-NoProfile -Command \"ping -n 11 127.0.0.1; Start-Sleep 6; exit 5\"' 120 '' $t; $slow = 0",
    "'installer: skipped={0} code={1}' -f $r.skipped, $r.code",
    "$r = Invoke-AsUser $cmd '/c ping -n 82 127.0.0.1' 15 '' (T)",
    "'limit: timedOut={0} code=[{1}] left={2}' -f $r.timedOut, $r.code, (Left 82)",
    // A program with windows of its own (here a script that only waits): not started hidden.
    "Set-Content (Join-Path $dir 'wait.vbs') 'WScript.Sleep 60000'",
    "$t = T; Skip-Soon $t 0; $r = Invoke-AsUser (Join-Path $env:SystemRoot 'System32\\wscript.exe') ('//B \"' + (Join-Path $dir 'wait.vbs') + '\"') 120 '' $t",
    "'on screen: skipped={0} open={1}' -f $r.skipped, (-not $script:proc.HasExited)",
    'Stop-Process -Id $script:proc.Id -Force',
    "'folders left: ' + @(Get-ChildItem $dir -Directory -Filter 'GuardAndGuide-update-*').Count",
    "Get-Content (Join-Path $dir 'task.txt')"]);
  assert.deepEqual(got, ['download: skipped=True left=0', 'installer: skipped=False code=5', 'limit: timedOut=True code=[] left=0', 'on screen: skipped=True open=True', 'folders left: 0',
    'limit=PT0S One update, started by Guard & Guide. It is removed when the update is done.']);
});

test('time limits and sleep: the hours a PC slept do not count, and it stays awake while the updates run', win, () => {
  // Windows' own calls stood in for: a processor that lacks everything, and the awake requests noted.
  const r = psFile("Add-Type -TypeDefinition 'namespace QacCore { public static class Native { public static string Asked = \"\"; public static bool IsProcessorFeaturePresent(uint f) { return false; } public static uint SetThreadExecutionState(uint f) { Asked += f.ToString(\"X\") + \" \"; return 1; } public static void StayAwakeFor(int m) { Asked += \"for \" + m; } } }'\r\n" +
    coreInit(os.tmpdir()) + ['$U.DataDir = $null; $U.SignedIn = @{}',
    // The clock jumps three hours ahead a moment after the start, as after a sleep.
    '$script:looks = 0',
    'function Get-Date { $script:looks++; [DateTime]::Now.AddHours($(if ($script:looks -gt 8) { 3 } else { 0 })) }',
    "$t = @{ stage = 'Download'; skip = ''; newsAt = $null }",
    "$r = Invoke-Watched $t (Join-Path $env:SystemRoot 'System32\\PING.EXE') '-n 5 127.0.0.1' 60",
    "'timedOut={0} code={1} later={2}' -f $r.timedOut, $r.code, ($script:looks -gt 8)",
    'function Remove-StaleTasks {}',
    "function New-VerifiedRestorePoint($D) { @{ ok = $true; message = 'Made during ' + [QacCore.Native]::Asked; help = '' } }",
    "$tasks = Get-PlanTasks @{ restorePoint = $true } @{}; [void](Invoke-Plan $tasks @{} $null)",
    "$tasks[0].detail; 'after: ' + [QacCore.Native]::Asked.Trim()",
    "function Test-FirmwareHold { $true }; [QacCore.Native]::Asked = ''; [void](Invoke-Plan $tasks @{} $null); 'firmware: ' + [QacCore.Native]::Asked",
    "'processor: {0} {1}' -f (Test-Sse42 17763), (Test-Sse42 19045)"].join('\r\n'));
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), ['timedOut=False code=0 later=True', 'Made during 80000001', 'after: 80000001 80000000',
    'firmware: 80000001 80000000 for 60', 'processor: True False'], 'a Windows 10 before version 2004 cannot say what its processor has, so nothing is held against it');
});

test('skip menu: the two choices for a program, one for a system step', win, () => {
  const got = core(['Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase',
    ". '" + path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1') + "'",
    "foreach ($k in 'program', 'office') { @((New-SkipMenu @{ kind = $k }).Items | ForEach-Object { $_.Header + '=' + $_.Tag.how }) -join ', ' }"]);
  assert.deepEqual(got, ['Skip this one=skip, Skip and ignore from now on=ignore', 'Skip this one=skip']);
});

test('program check: a failed check is never "up to date"; parts of Windows are not offered for removal', win, () => {
  const got = core([
    "Set-Content -Path (Join-Path $dir 'bad.cmd') -Value '@echo Failed when searching source; results will not be included: winget', '@exit /b 0' -Encoding ascii",
    "Set-Content -Path (Join-Path $dir 'shut.cmd') -Value \"@echo Failed when opening source(s); try the 'source reset' command if the problem persists.\", '@exit /b -1978335212' -Encoding ascii",
    "Set-Content -Path (Join-Path $dir 'de.cmd') -Value '@echo Fehler beim Durchsuchen der Quelle. Ergebnisse werden nicht einbezogen: winget', '@exit /b 0' -Encoding ascii",
    "Set-Content -Path (Join-Path $dir 'err.cmd') -Value '@exit /b 1' -Encoding ascii",
    "Set-Content -Path (Join-Path $dir 'none.cmd') -Value '@echo No installed package found matching input criteria.', '@exit /b 0' -Encoding ascii",
    "foreach ($n in 'bad', 'shut', 'de', 'err', 'none') { $U.Winget = Join-Path $dir ($n + '.cmd'); [string](Get-WingetUpdates).ok }",
    "$apps = @(@{ name = 'Microsoft Windows Application Compatibility Fix Database'; publisher = ''; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Some Fix'; publisher = ''; canRemove = $true; scope = 'machine'; system = (Test-SystemPart '%windir%\\System32\\sdbinst.exe -u \"x.sdb\"' '{1}.sdb') })",
    "foreach ($r in (Get-Choices $apps @() (Get-ProgramReview $apps))) { '{0}|{1}|{2}|{3}|{4}' -f $r.name, $r.canRemove, $r.suggested, $r.system, $r.lock }"]);
  assert.deepEqual(got, ['False', 'False', 'False', 'False', 'True',
    'Microsoft Windows Application Compatibility Fix Database|False|False|True|Windows and other programs need it.',
    'Some Fix|False|False|True|Windows and other programs need it.']);
});

test('a winget from before 1.4 does not know --disable-interactivity: it lists and installs updates without it', win, () => {
  const got = core([
    "$U.Winget = Join-Path $dir 'old.cmd'",
    "Set-Content $U.Winget '@echo off', ('echo %*>>\"' + $dir + '\\asked.txt\"'), 'set \"a=%*\"', 'if not \"%a:--disable-interactivity=%\"==\"%a%\" exit /b -1978335230', 'echo Name  Id       Version  Available', 'echo ----------------------------------', 'echo Git   Git.Git  2.55     2.56' -Encoding ascii",
    "$r = Get-WingetUpdates; '{0}|{1}|{2}' -f $r.ok, $r.list[0].id, $r.list[0].available",
    "'code ' + (Invoke-Winget @{ stage = 'Download'; skip = ''; newsAt = $null } 'upgrade --id Git.Git --silent --disable-interactivity' @{ asUser = $false } 60).code",
    "Get-Content (Join-Path $dir 'asked.txt')"]);
  const list = 'upgrade --source winget --accept-source-agreements', update = 'upgrade --id Git.Git --silent', quiet = ' --disable-interactivity';
  assert.deepEqual(got, ['True|Git.Git|2.56', 'code 0', list + quiet, list, update + quiet, update]);
});

// The old Teams: Microsoft took its downloads away, but winget's catalog still lists 1.8, so its
// update can only fail (winget gives the web status, 404, as 0x80190194). It is suggested for
// removal and never offered that update; the new Teams is left alone. Web errors are said in words.
test('the old Teams and old Office: never set to Remove for the person, Office said to still work; no dead update; web errors in words', win, () => {
  const got = core([
    "$apps = @(@{ name = 'Teams Machine-Wide Installer'; publisher = 'Microsoft Corporation'; version = '1.5.0.30767'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Microsoft Teams'; publisher = 'Microsoft Corporation'; version = '25290.205.4069.4894'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Microsoft Office Home and Student 2021 - en-us'; publisher = 'Microsoft Corporation'; version = '16.0.19725.20126'; canRemove = $true; scope = 'machine' })",
    "$upd = @(@{ name = 'Teams Machine-Wide Installer'; id = 'Microsoft.Teams.Classic'; version = '1.5.0.30767'; available = '1.8.00.27654' })",
    "foreach ($r in (Get-Choices $apps $upd (Get-ProgramReview $apps))) { '{0}|{1}|{2}|{3}|{4}' -f $r.name, $r.kind, $r.canUpdate, $r.action, $r.why }",
    "foreach ($c in '0x80190194', '0x801901F7', '0x80190193') { $m = Get-ExitMeaning ([int]$c); $m.kind + '|' + $m.message }"]);
  assert.deepEqual(got, [
    'Microsoft Office Home and Student 2021 - en-us|old|False|keep|Support ended in October 2026, so it gets no more security fixes. It still works; a newer Office or Microsoft 365 is safer.',
    'Teams Machine-Wide Installer|old|False|keep|Microsoft retired the old Teams in 2025. This only installs the old Teams; the new Teams does not need it.',
    'Microsoft Teams||False|keep|',
    'fail|Its maker no longer offers this download. Update it from the maker\'s website, or remove it.',
    'retry|Its maker\'s download site is busy. Try again later.',
    'fail|Its download could not be reached. Try again later.']);
});

// Update is ticked for the person only where the report says "update": a program the report asks
// about (a remote-control app, one with no maker, an unusual one) or suggests removing stays Keep
// until the person chooses; old software an update fixes stays ticked (the report says to update
// it); retired old software is never offered an update. Whatever the rules, nothing is set to Remove.
test('Microsoft\'s one-time upgrade tools: suggested for removal, never an update, and not listed when only winget knows of one', win, () => {
  const got = core([
    '$U.AntivirusNames = @()',
    "$apps = @(@{ name = 'Windows 10 Update Assistant'; publisher = 'Microsoft Corporation'; version = '1.4.9200.22206'; canRemove = $true; scope = 'machine' },",
    // The same one under another language's name: known by winget's id.
    "  @{ name = 'Windows 10-Updateassistent'; publisher = 'Microsoft Corporation'; version = '1.4.9200.23367'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Git'; publisher = 'The Git Development Community'; version = '2.40.0'; canRemove = $true; scope = 'machine' })",
    "function W($n, $id, $v) { @{ name = $n; id = $id; version = $v; available = '99.0' } }",
    "$w = @((W 'Windows 10 Update Assistant' 'Microsoft.UpdateAssistant' '1.4.9200.22206'), (W 'Windows 10-Updateassistent' 'Microsoft.UpdateAssistant' '1.4.9200.23367'), (W 'Windows 11 Installation Assistant' 'Microsoft.WindowsInstallationAssistant' '1.4.19041.5003'),",
    "  (W ('Windows 11 Installa' + [char]0x2026) 'Microsoft.WindowsInstallationAssistant' '1.4.19041.5003'), (W 'Git' 'Git.Git' '2.40.0'))",
    "foreach ($r in (Get-Choices $apps $w (Get-ProgramReview $apps))) { '{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}' -f $r.name, $r.kind, $r.verdict, $r.canUpdate, $r.canRemove, $r.suggested, $r.action, $r.why }"]);
  const why = 'A one-time tool from Microsoft for moving to another Windows. Windows gets its updates without it, so it can go.';
  assert.deepEqual(got, ['Windows 10 Update Assistant|flag|remove|False|True|True|keep|' + why, 'Windows 10-Updateassistent|flag|remove|False|True|True|keep|' + why, 'Git|||True|True|True|update|']);
});

test('the Updates page\'s ticks follow the report: Update only for what it says to update; asked-about and unwanted programs stay Keep; retired programs get no update', win, () => {
  const got = core([
    "$apps = @(@{ name = 'AnyDesk'; publisher = 'AnyDesk Software GmbH'; version = '8.0.0'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Mystery Tool'; publisher = ''; version = '1.0'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Free VPN Pro'; publisher = 'VPN Co'; version = '2.0'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'CCleaner'; publisher = 'Piriform'; version = '6.0'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'WinRAR 5.00 (64-bit)'; publisher = 'win.rar GmbH'; version = '5.0.0'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Teams Machine-Wide Installer'; publisher = 'Microsoft Corporation'; version = '1.5.0.30767'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Git'; publisher = 'The Git Development Community'; version = '2.40.0'; canRemove = $true; scope = 'machine' })",
    "$upd = @(@{ name = 'AnyDesk'; id = 'AnyDesk.AnyDesk'; version = '8.0.0'; available = '9.0.0' }, @{ name = 'Mystery Tool'; id = 'Mystery.Tool'; version = '1.0'; available = '2.0' },",
    "  @{ name = 'Free VPN Pro'; id = 'FreeVpn.Pro'; version = '2.0'; available = '3.0' }, @{ name = 'CCleaner'; id = 'Piriform.CCleaner'; version = '6.0'; available = '6.30' },",
    "  @{ name = 'WinRAR 5.00 (64-bit)'; id = 'RARLab.WinRAR'; version = '5.0.0'; available = '7.13.0' }, @{ name = 'Teams Machine-Wide Installer'; id = 'Microsoft.Teams.Classic'; version = '1.5.0.30767'; available = '1.8.00.27654' },",
    "  @{ name = 'Git'; id = 'Git.Git'; version = '2.40.0'; available = '2.56.1' })",
    "foreach ($r in (Get-Choices $apps $upd (Get-ProgramReview $apps))) { '{0}|{1}|{2}|{3}|{4}' -f $r.name, $r.kind, $r.verdict, $r.canUpdate, $r.action }"]);
  const by = Object.fromEntries(got.map((l) => { const [n, kind, verdict, canUpdate, action] = l.split('|'); return [n, { kind, verdict, canUpdate, action }]; }));
  // The rule, for every program: ticked Update exactly when it can be updated and the report says neither "ask" nor "remove".
  for (const [n, r] of Object.entries(by)) {
    assert.equal(r.action === 'update', r.canUpdate === 'True' && r.verdict !== 'ask' && r.verdict !== 'remove', n + ': ' + JSON.stringify(r));
    assert.notEqual(r.action, 'remove', n + ': never set to Remove for the person');
  }
  const why = core(["$apps = @(@{ name = 'AnyDesk'; publisher = 'x'; version = '8' }, @{ name = 'Wave Browser'; publisher = 'x'; version = '1' })", "$r = Get-ProgramReview $apps; $r['anydesk'].why; $r['wave browser'].why"]);
  assert.deepEqual(why, ['Helpers and IT companies use programs like this, and so do scammers. If you do not know who put it there, uninstall it.',
    'Many people do not want this kind of program: it may show ads, change browser settings or push paid upgrades. Keep it if you use it.']);
  assert.deepEqual(by.AnyDesk, { kind: 'remote', verdict: 'ask', canUpdate: 'True', action: 'keep' }, 'a remote-control app: the person decides');
  assert.deepEqual(by['Mystery Tool'], { kind: 'unknown', verdict: 'ask', canUpdate: 'True', action: 'keep' }, 'no maker listed: the person decides');
  assert.deepEqual(by['Free VPN Pro'], { kind: 'flag', verdict: 'ask', canUpdate: 'True', action: 'keep' }, 'an unusual program: the person decides');
  assert.deepEqual(by.CCleaner, { kind: 'flag', verdict: 'remove', canUpdate: 'True', action: 'keep' }, 'suggested for removal: nothing is done unless chosen');
  assert.deepEqual(by['WinRAR 5.00 (64-bit)'], { kind: 'old', verdict: 'update', canUpdate: 'True', action: 'update' }, 'old software an update fixes: ticked, as the report says "update"');
  assert.deepEqual(by['Teams Machine-Wide Installer'], { kind: 'old', verdict: 'remove', canUpdate: 'False', action: 'keep' }, 'retired: never offered an update');
  assert.deepEqual(by.Git, { kind: '', verdict: '', canUpdate: 'True', action: 'update' });
});

// Every program a rule finds is marked, as in the report, not only the first.
test('the Updates page marks every program of a kind the report asks about', win, () => {
  const names = ['IObit Malware Fighter 11', 'IObit Uninstaller 13', 'PDF Hub', 'PDF Spark', 'TeamViewer', 'TeamViewer Host', 'Git'];
  const got = core(["$apps = @(" + names.map((n) => "@{ name = '" + n + "'; publisher = 'x'; version = '1.0'; canRemove = $true; scope = 'machine' }").join(', ') + ")",
    "$upd = @(@{ name = 'IObit Uninstaller 13'; id = 'IObit.Uninstaller'; version = '1.0'; available = '2.0' }, @{ name = 'TeamViewer Host'; id = 'TeamViewer.TeamViewer.Host'; version = '1.0'; available = '2.0' })",
    "foreach ($r in (Get-Choices $apps $upd (Get-ProgramReview $apps))) { '{0}|{1}|{2}|{3}' -f $r.name, $r.kind, $r.verdict, $r.action }"]);
  assert.deepEqual(got.sort(), ['Git|||keep', 'IObit Malware Fighter 11|pup|remove|keep', 'IObit Uninstaller 13|pup|remove|keep', 'PDF Hub|pup|remove|keep', 'PDF Spark|pup|remove|keep',
    'TeamViewer Host|remote|ask|keep', 'TeamViewer|remote|ask|keep'].sort());
});

// The Updates page and the report agree on a program winget names differently: a name winget cut
// short ("...2016 - e...") is the installed program it starts with (never a second row with Update
// ticked), a program only winget knows still gets the report's rules by its name (the old Teams:
// no update), and the virus protection Windows Security Center names is not "Unknown maker".
test('the Updates page and the report agree: cut-short winget names, rules by winget\'s name, antivirus known', win, () => {
  const got = core([
    "$U.AntivirusNames = @('Malwarebytes')",
    "$apps = @(@{ name = 'Microsoft Office Professional Plus 2016 - en-us'; publisher = 'Microsoft Corporation'; version = '16.0.4266.1001'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Adobe Flash Player 32 NPAPI'; publisher = 'Adobe'; version = '32.0.0.465'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Malwarebytes version 4.6.1.280'; publisher = ''; version = '4.6.1.280'; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Mystery Tool'; publisher = ''; version = '1.0'; canRemove = $true; scope = 'machine' })",
    "$cut = [string][char]0x2026",
    "$upd = @(@{ name = 'Microsoft Office Professional Plus 2016 - e' + $cut; id = 'Microsoft.Office'; version = '16.0.4266.1001'; available = '16.0.5000.1000' },",
    "  @{ name = 'Adobe Flash Player 32 N...'; id = 'Adobe.FlashPlayer'; version = '32.0.0.465'; available = '32.0.0.500' },",
    "  @{ name = 'Microsoft Teams classic'; id = 'Microsoft.Teams.Classic'; version = '1.6'; available = '1.8' })",
    "$rows = Get-Choices $apps $upd (Get-ProgramReview $apps)",
    "[string]@($rows).Count",
    "foreach ($r in $rows) { '{0}|{1}|{2}|{3}|{4}' -f $r.name, $r.kind, $r.verdict, $r.canUpdate, $r.action }"]);
  assert.equal(got[0], '5', 'one row for each program: a cut-short winget name is never a second row: ' + got.join(' / '));
  const by = Object.fromEntries(got.slice(1).map((l) => { const [n, kind, verdict, canUpdate, action] = l.split('|'); return [n, { kind, verdict, canUpdate, action }]; }));
  assert.deepEqual(by['Microsoft Office Professional Plus 2016 - en-us'], { kind: 'old', verdict: 'remove', canUpdate: 'False', action: 'keep' }, 'retired Office (winget\'s name cut short): no update');
  assert.deepEqual(by['Adobe Flash Player 32 NPAPI'], { kind: 'old', verdict: 'remove', canUpdate: 'False', action: 'keep' }, 'Flash ("..."): no update');
  assert.deepEqual(by['Microsoft Teams classic'], { kind: 'old', verdict: 'remove', canUpdate: 'False', action: 'keep' }, 'only winget knows it: the rules still apply');
  assert.deepEqual(by['Malwarebytes version 4.6.1.280'], { kind: '', verdict: '', canUpdate: 'False', action: 'keep' }, 'the antivirus Windows names is known, not "Unknown maker"');
  assert.deepEqual(by['Mystery Tool'], { kind: 'unknown', verdict: 'ask', canUpdate: 'False', action: 'keep' });
});

// Two programs whose winget ids are cut short the same way (Visual C++ x64 and x86) are each given
// their own full id, told apart by their names; one that still cannot be told is kept, without an id.
test('winget: two cut-short ids with one start are told apart by name, and none is dropped', { skip: !onWindows }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-wg2-'));
  const cut = String.fromCharCode(0x2026);
  try {
    fs.writeFileSync(path.join(tmp, 'table.txt'), 'Name                                        Id                          Version       Available     Source\r\n' + '-'.repeat(100) + '\r\n' +
      'Microsoft Visual C++ 2015-2022 Redistributable (x64) - 14.40.33810 Microsoft.VCRedist.2015+.' + cut + ' 14.40.33810.0 14.44.35211.0 winget\r\n' +
      'Microsoft Visual C++ 2015-2022 Redistributable (x86) - 14.40.33810 Microsoft.VCRedist.2015+.' + cut + ' 14.40.33810.0 14.44.35211.0 winget\r\n' +
      'Contoso Tool                                Contoso.Tool.' + cut + '              1.0           2.0           winget\r\n' +
      '3 upgrades available.\r\n', 'utf8');
    fs.writeFileSync(path.join(tmp, 'export.json'), JSON.stringify({ Sources: [{ Packages: [{ PackageIdentifier: 'Microsoft.VCRedist.2015+.x64' }, { PackageIdentifier: 'Microsoft.VCRedist.2015+.x86' }, { PackageIdentifier: 'Contoso.Tool.Pro' }, { PackageIdentifier: 'Contoso.Tool.Lite' }] }] }));
    fs.writeFileSync(path.join(tmp, 'winget.cmd'), '@echo off\r\nif "%1"=="upgrade" type "%~dp0table.txt"\r\nif "%1"=="export" copy /y "%~dp0export.json" %3 >nul\r\n');
    const script = path.join(tmp, 'run.ps1');
    fs.writeFileSync(script, [
      '. "' + path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1') + '"',
      "Initialize-Upd @{ Quiet = $true; Winget = '" + path.join(tmp, 'winget.cmd') + "' }",
      '$u = Get-WingetUpdates',
      '$out = @([string]@($u.list).Count)',
      'foreach ($x in $u.list) { $out += ($x.name + "|" + $x.id) }',
      '[Console]::Out.Write(($out -join [char]10))', ''].join('\r\n'), 'utf8');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', timeout: 60000 });
    assert.equal(r.stderr.trim(), '');
    assert.deepEqual(r.stdout.trim().split(/\r?\n/), ['3',
      'Microsoft Visual C++ 2015-2022 Redistributable (x64) - 14.40.33810|Microsoft.VCRedist.2015+.x64',
      'Microsoft Visual C++ 2015-2022 Redistributable (x86) - 14.40.33810|Microsoft.VCRedist.2015+.x86',
      'Contoso Tool|']);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
  // A program with no id it can be updated by: still listed, with what to do instead.
  const got = core([
    "$apps = @(@{ name = 'Contoso Tool'; publisher = 'Contoso'; version = '1.0'; canRemove = $true; scope = 'machine' })",
    "foreach ($r in (Get-Choices $apps @(@{ name = 'Contoso Tool'; id = ''; version = '1.0'; available = '2.0' }) (Get-ProgramReview $apps))) { '{0}|{1}|{2}' -f $r.canUpdate, $r.action, $r.why }"]);
  assert.equal(got.length, 1);
  assert.match(got[0], /^False\|keep\|A newer version \(2\.0\) is out, but winget could not tell which program it is for here\. Update it from the maker's website\.$/);
});

// The Updates page's system steps say what the report says: a Windows that no longer gets security
// fixes is not promised them by the Windows updates step; an Office the report calls outdated and
// unsafe (Office 2016) has its step start off, saying why (a Microsoft 365 beside it keeps it on);
// the Windows 11 card follows the report's verdict, passed in by the app.
test('Updates page system steps follow the report: Windows updates words, a retired Office, the Windows 11 verdict', win, () => {
  const got = core([
    "$o16 = @{ name = 'Microsoft Office Professional Plus 2016 - en-us'; kind = 'old'; verdict = 'remove' }",
    "$m365 = @{ name = 'Microsoft 365 Apps for business - en-us'; kind = $null; verdict = $null }",
    "$teams = @{ name = 'Teams Machine-Wide Installer'; kind = 'old'; verdict = 'remove' }",
    "'office|' + (Test-OfficeRetired @($o16)) + '|' + (Test-OfficeRetired @($o16, $m365)) + '|' + (Test-OfficeRetired @($teams)) + '|' + (Test-OfficeRetired @())",
    "$U.PretendWindows10 = $true",
    "foreach ($v in 'yes', 'no|processor is not on Microsoft''s supported list', 'fixable|running in legacy BIOS mode (UEFI with Secure Boot needed)', 'unknown') { $U.Windows11 = $v; $U.WindowsSupport = 'no'; $f = Get-Facts; 'w11|' + $f.win11Verdict + '|' + (@($f.win11Reasons) -join ';') + '|' + $f.support }",
    "$U.Windows11 = ''; $U.WindowsSupport = ''; $f = Get-Facts; 'own|' + [string](@('yes', 'no', 'fixable', 'unknown') -contains $f.win11Verdict) + '|' + $f.support"]);
  assert.deepEqual(got, ['office|True|False|False|False',
    'w11|yes||no',
    'w11|no|processor is not on Microsoft\'s supported list|no',
    'w11|fixable|running in legacy BIOS mode (UEFI with Secure Boot needed)|no',
    'w11|unknown||no',
    'own|True|']);
  const uw = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1'), 'utf8');
  assert.match(uw, /\$wuDesc = 'Security fixes and other updates Microsoft recommends for this PC\.'/);
  assert.match(uw, /if \(\$Facts\.support -eq 'no'\) \{ \$wuDesc = 'Updates and drivers from Microsoft\. This Windows no longer gets security fixes\.' \}/, 'no security fixes promised by a Windows that gets none');
  assert.match(uw, /if \(\$Facts\.office -and \$Facts\.officeRetired\) \{[^}]*'Microsoft Office' 'This version no longer gets security fixes, so there is nothing to update\. It still works: keep it until you move to a newer Office or Microsoft 365\.' \$false \$true/, 'a retired Office\'s step starts off and says why; nobody is told to remove what they paid for');
  assert.match(uw, /\$facts\.officeRetired = Test-OfficeRetired \$rows/);
  const run = fs.readFileSync(UPDATE, 'utf8');
  assert.match(run, /\$facts\.officeRetired = Test-OfficeRetired \$rows/);
  assert.match(run, /\[string\]\$Windows11 = ''/);
  const app = fs.readFileSync(path.join(ROOT, 'apps', 'windows', 'QacApp.ps1'), 'utf8');
  assert.match(app, /\$ua\.Windows11 = Get-QacWindows11 \$script:QS\.model/, 'the app passes the report\'s Windows 11 verdict');
});

// The Windows 11 card's reason says what the report's check "System still gets security fixes"
// says: only a Windows 10 that no longer gets fixes is told so (one with extended updates still
// gets them), and in the report's words ("security fixes").
test('Windows 10 on the Updates page: "no longer gets security fixes" only when the report says so', win, () => {
  const got = core(["foreach ($s in 'no', 'esu|13 October 2026', 'esu', 'ending|14 October 2025', 'yes', '') { Get-Windows10Words $s }",
    "$U.WindowsSupport = 'esu|13 October 2026'; $f = Get-Facts; 'facts|' + $f.why10"]);
  assert.deepEqual(got, [
    'Windows 10 no longer gets security fixes.',
    'Windows 10 only gets extended security fixes, until 13 October 2026.',
    'Windows 10 only gets extended security fixes.',
    'Windows 10 stops getting security fixes on 14 October 2025.',
    'Windows 10 still gets security fixes. Windows 11 is the newer Windows.',
    'Windows 11 is the newer Windows.',
    'facts|Windows 10 only gets extended security fixes, until 13 October 2026.']);
  for (const l of got) assert.doesNotMatch(l, /security updates/, 'the report\'s words: "security fixes"');
  const uw = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1'), 'utf8');
  assert.doesNotMatch(uw, /no longer gets security updates/, 'no fixed sentence for every Windows 10');
  assert.match(uw, /\$why10 = "\$\(\$Facts\.why10\)"/, 'the card uses the words from the report\'s state');
  // The app passes the state its last check found.
  const app = fs.readFileSync(path.join(ROOT, 'apps', 'windows', 'QacApp.ps1'), 'utf8');
  assert.match(app, /\$ua\.WindowsSupport = Get-QacWindowsSupport \$script:QS\.model/);
});

test('technical log: each command of a run, as whom, how it ended and what it printed, with winget\'s own log; the newest 30 kept', win, () => {
  const got = core([
    "$wl = Join-Path $dir 'diag'; [void](New-Item -ItemType Directory $wl); $U.WingetLogDir = $wl",
    "$logs = Join-Path $dir 'logs'; [void](New-Item -ItemType Directory $logs)",
    "foreach ($i in 1..31) { Set-Content -Path (Join-Path $logs ('update 2026-01-{0:D2} 100000.log' -f $i)) -Value 'old' }",
    "Set-Content -Path (Join-Path $logs 'notes.txt') -Value 'not a log'",
    // winget, stood in for: says what it found, fails with a 404 on stderr, and its own log has the address.
    "Set-Content -Path (Join-Path $dir 'winget.cmd') -Encoding ascii -Value '@echo off',",
    "  'if \"%1\"==\"upgrade\" (echo Downloading https://cdn.example/teams.msi)> \"%~dp0diag\\WinGet-2026-12-17-10-00-00.000.log\"',",
    "  'if \"%1\"==\"upgrade\" (echo Download failed: 404)>> \"%~dp0diag\\WinGet-2026-12-17-10-00-00.000.log\"',",
    "  'echo Found Teams [Microsoft.Teams.Classic]', 'echo 0x80190194 : Not found 1>&2', 'exit /b -2145844844'",
    "Set-Content -Path (Join-Path $wl 'WinGet-2026-12-17-09-00-00.000.log') -Value 'an earlier run'",
    "(Get-Item (Join-Path $wl 'WinGet-2026-12-17-09-00-00.000.log')).LastWriteTime = (Get-Date).AddHours(-1)",
    "$U.Winget = Join-Path $dir 'winget.cmd'; $U.SignedIn = @{}",
    "function Test-Internet { $true }; function Wait-InstallerIdle {}; function Remove-StaleTasks {}",
    "function New-VerifiedRestorePoint($D) { @{ ok = $true; message = 'Made a restore point'; help = '' } }",
    "$plan = @{ programs = @(@{ name = 'Teams Machine-Wide Installer'; id = 'Microsoft.Teams.Classic'; action = 'update'; version = '1.5.0'; available = '1.8.0'; scope = 'machine' }) }",
    '[void](Invoke-Plan (Get-PlanTasks $plan @{}) @{} $null)',
    "$name = (Get-Content (Join-Path $dir 'update.json') -Raw | ConvertFrom-Json).runs[0].log",
    "'NAME=' + $name",
    "'LOGGING=' + [bool]$U.LogFile",
    "'FILES=' + ((Get-ChildItem $logs | ForEach-Object Name | Sort-Object) -join ',')",
    "Get-Content -LiteralPath (Join-Path $logs $name) -Encoding UTF8",
    // Output as it was left on screen: redrawn progress keeps its last state; spinners, colour codes and repeats go.
    "$cr = [string][char]13; $lf = [string][char]10; $esc = [string][char]27",
    "'CLEAN=' + ((Format-UpdLogOutput ('Found x' + $cr + $lf + $cr + '  -' + $cr + '  \\' + $cr + '  10%' + $cr + '  100%' + $lf + 'Done' + $lf + 'Done' + $lf + $esc + '[32mok' + $esc + '[0m')) -replace $cr, '' -replace $lf, '|')",
    "'LONG=' + (Format-UpdLogOutput ('x' * 50) 20).Replace($cr + $lf, '|')",
    "'CODES=' + (Format-UpdCode -1978335189) + ',' + (Format-UpdCode 3010) + ',' + (Format-UpdCode $null)"]);
  const at = (p) => got.findIndex((l) => p.test(l));
  const name = (got.find((l) => l.startsWith('NAME=')) || '').slice(5);
  assert.match(name, /^update \d{4}-\d\d-\d\d \d{6}\.log$/, 'update.json names the run\'s log');
  assert.ok(got.includes('LOGGING=False'), 'logging stops with the run');
  const files = got.find((l) => l.startsWith('FILES=')).slice(6).split(',');
  assert.equal(files.filter((f) => f.startsWith('update ')).length, 30, 'the newest 30 logs are kept');
  assert.ok(!files.includes('update 2026-01-01 100000.log') && !files.includes('update 2026-01-02 100000.log') && files.includes('update 2026-01-03 100000.log'), files.join());
  assert.ok(files.includes(name) && files.includes('notes.txt'), 'only old logs are removed');
  assert.match(got[at(/^Guard & Guide: technical log/) + 4], /^winget +.+winget\.cmd$/);
  assert.ok(at(/^Plan +Make a restore point; Update Teams Machine-Wide Installer$/) > 0);
  const head = at(/^\d\d:\d\d:\d\d  == Update Teams Machine-Wide Installer ==$/);
  assert.ok(head > 0, got.join('\n'));
  const tail = got.slice(head);
  const find = (p) => tail.findIndex((l) => p.test(l));
  assert.ok(find(/  Program: update "Teams Machine-Wide Installer", winget id Microsoft\.Teams\.Classic, version 1\.5\.0 to 1\.8\.0, installed for the whole PC$/) > 0);
  const run = find(/  Run: ".+winget\.cmd" upgrade --id "Microsoft\.Teams\.Classic" --exact --source winget --silent/);
  assert.ok(run > 0, tail.join('\n'));
  assert.match(tail[run + 1], /  Exit code -2145844844 \(0x80190194\), after \d+ s$/);
  assert.deepEqual(tail.slice(run + 2, run + 5).map((l) => l.trim()), ['Output:', '| Found Teams [Microsoft.Teams.Classic]', '| 0x80190194 : Not found']);
  assert.equal(tail[run + 5].trim(), 'winget\'s own log, WinGet-2026-12-17-10-00-00.000.log:', 'winget\'s log from this command, not an earlier one');
  assert.deepEqual(tail.slice(run + 6, run + 8).map((l) => l.trim()), ['| Downloading https://cdn.example/teams.msi', '| Download failed: 404']);
  assert.ok(find(/  Result: failed - Its maker no longer offers this download\..* \(exit code -2145844844 \(0x80190194\)\)$/) > run);
  assert.ok(find(/  Finished\. Restart needed: no$/) > run);
  assert.ok(got.includes('CLEAN=Found x|  100%|Done|ok'), got.find((l) => l.startsWith('CLEAN=')));
  assert.ok(got.includes('LONG=(the start is left out)|' + 'x'.repeat(20)));
  assert.ok(got.includes('CODES=-1978335189 (0x8A15002B),3010,none'));
});

test('technical log: History links an update run to its log only by its own name, in the data folder\'s logs', win, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-hlog-'));
  try {
    fs.mkdirSync(path.join(dir, 'logs'));
    fs.writeFileSync(path.join(dir, 'logs', 'update 2026-12-17 101500.log'), 'log');
    fs.writeFileSync(path.join(dir, 'secret.log'), 'not a run log');
    const r = psFile([
      "$ast = [Management.Automation.Language.Parser]::ParseFile('" + path.join(ROOT, 'apps', 'windows', 'QacApp.ps1') + "', [ref]$null, [ref]$null)",
      "$fn = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-QacUpdateLogPath' }, $true)",
      '. ([scriptblock]::Create($fn.Extent.Text))',
      "$script:QS = @{ paths = @{ DataDir = '" + dir + "' }; data = @{ updates = @(",
      "  @{ startedAt = '2026-12-17T15:15:00Z'; finishedAt = '2026-12-17T15:40:00Z'; log = 'update 2026-12-17 101500.log' },",
      "  @{ startedAt = '2026-12-16T15:15:00Z'; finishedAt = ''; log = 'update 2026-12-16 101500.log' },",
      "  @{ startedAt = '2026-12-15T15:15:00Z'; finishedAt = '2026-12-15T15:40:00Z'; log = '..\\secret.log' },",
      "  @{ startedAt = '2026-12-14T15:15:00Z'; finishedAt = '2026-12-14T15:40:00Z' }) } }",
      "foreach ($a in '2026-12-17T15:40:00Z', '2026-12-16T15:15:00Z', '2026-12-15T15:40:00Z', '2026-12-14T15:40:00Z', '2026-12-17T15:15:00Z') { 'AT ' + $a + '=' + (Get-QacUpdateLogPath $a) }"].join('\r\n'));
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.deepEqual(r.stdout.trim().split(/\r?\n/), [
      'AT 2026-12-17T15:40:00Z=' + path.join(dir, 'logs', 'update 2026-12-17 101500.log'),
      'AT 2026-12-16T15:15:00Z=', // its log is no longer kept
      'AT 2026-12-15T15:40:00Z=', // not a log name: never a path elsewhere
      'AT 2026-12-14T15:40:00Z=', // a run from before logs
      'AT 2026-12-17T15:15:00Z=']); // History shows a finished run at its finish
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('ignore: what an earlier run ignored is preselected, and not suggested', win, () => {
  const f = fixtures();
  try {
    const run = (programs) => JSON.stringify({ version: 1, runs: [{ id: 'a', dryRun: false, programs }] });
    // One update.json in the data folder holds every run, oldest first.
    fs.mkdirSync(path.join(f.tmp, 'data'), { recursive: true });
    fs.writeFileSync(path.join(f.tmp, 'data', 'update.json'), JSON.stringify({ version: 1, runs: [
      { id: 'a', dryRun: false, programs: [{ name: 'Git', id: 'Git.Git', action: 'ignore', result: 'done' }, { name: 'CCleaner', action: 'ignore', result: 'done' }] },
      { id: 'b', dryRun: false, programs: [{ name: 'CCleaner', action: 'remove', result: 'failed' }] }] }));
    const r = ps(['-ListOnly', '-AppUpdatesFile', f.winget, '-AppsFile', f.apps, '-AppRoot', f.app, '-DataDir', path.join(f.tmp, 'data')]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const all = Object.fromEntries(JSON.parse(r.stdout).programs.map((p) => [p.name, p]));
    assert.deepEqual([all.Git.action, all.Git.suggested], ['ignore', false]);
    assert.deepEqual([all.CCleaner.action, all.CCleaner.suggested], ['keep', true], 'chosen for removal later: no longer ignored, still suggested, but Remove is never set for the person');
  } finally { fs.rmSync(f.tmp, { recursive: true, force: true }); }
});

test('"Don\'t suggest it again" and "Suggest it again" are kept at once, before any run and after one; a dry run keeps nothing', win, () => {
  const got = core([
    "function State { (@((Get-IgnoredPrograms).Keys) | Sort-Object) -join ',' }",
    "function Saved { $j = Get-Content (Join-Path $dir 'update.json') -Raw | ConvertFrom-Json; ($j.runs | ForEach-Object { ('' + $_.id -replace '^[0-9a-f]{32}', 'run') + ':' + $_.dryRun + ':' + $(if ($_.id -eq 'choices') { $_.startedAt }) + ':' + (@($_.programs | ForEach-Object { $_.name + '=' + $_.action }) -join ',') }) -join ' ; ' }; $U.CheckedAt = '2026-12-10T10:00:00Z'",
    "$git = @{ name = 'Git'; id = 'Git.Git' }; $vlc = @{ name = 'VLC'; id = '' }",
    "$U.DryRun = $true; Save-Choice $git 'ignore'; 'dry: ' + [IO.File]::Exists((Join-Path $dir 'update.json')); $U.DryRun = $false",
    "Save-Choice $git 'ignore'; Save-Choice $vlc 'ignore'; 'both: ' + (State)",
    "Save-Choice $git 'keep'; 'one: ' + (State); Saved",
    // A run is saved after them, and a choice made after it is an entry of its own again: the report counts each from the check it was made on.
    "function New-VerifiedRestorePoint($D) { @{ ok = $true; message = 'Made a restore point'; help = '' } }; function Remove-StaleTasks {}; $U.SignedIn = @{}",
    "[void](Invoke-Plan (Get-PlanTasks @{ restorePoint = $true } @{}) @{} $null)",
    "'run: ' + (State); Saved",
    "Save-Choice $git 'ignore'; Save-Choice $vlc 'keep'; 'after: ' + (State); Saved"]);
  const first = 'choices:True:2026-12-10T10:00:00Z:Git=ignore,VLC=ignore,Git=keep';
  assert.deepEqual(got, ['dry: False', 'both: git,git.git,vlc', 'one: vlc', first,
    'run: vlc', first + ' ; run:False::', 'after: git,git.git', first + ' ; run:False:: ; choices:True:2026-12-10T10:00:00Z:Git=ignore,VLC=keep']);
});

test('dates in update.json and the log are the same whatever the PC\'s calendar and time format', win, () => {
  for (const culture of ['th-TH', 'fi-FI', 'ar-SA']) {
    const got = core([
      "[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]'" + culture + "'",
      "'own: ' + ((Get-Date).ToString('yyyy-MM-ddTHH:mm:ssZ') -match ('^' + [DateTime]::Now.Year + '-\\d\\d-\\d\\dT\\d\\d:'))",
      "function New-VerifiedRestorePoint($D) { @{ ok = $true; message = 'Made a restore point'; help = '' } }; function Remove-StaleTasks {}; $U.SignedIn = @{}",
      "$r = Invoke-Plan (Get-PlanTasks @{ restorePoint = $true } @{}) @{} $null",
      '$r.startedAt; $r.finishedAt; $r.log']);
    const y = new Date().getUTCFullYear();
    assert.equal(got[0], 'own: False', culture + ' writes dates its own way');
    assert.match(got[1], new RegExp('^' + y + '-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\dZ$'), culture);
    assert.match(got[2], /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/, culture);
    assert.match(got[3], /^update \d{4}-\d\d-\d\d \d{6}\.log$/, culture);
  }
});

test('"Restart now" says why Windows did not restart, and who else is signed in', win, () => {
  // Nothing here can restart this PC: the command is a stand-in, and Windows' folder is another.
  const got = core(['$here = [Diagnostics.Process]::GetCurrentProcess().SessionId',
    '$env:SystemRoot = $dir',
    'function Invoke-Quiet($Exe, $Arguments, $TimeoutSec) { @{ code = $script:code } } # stand-in',
    "function Get-CimInstance { foreach ($x in $script:sessions) { [pscustomobject]@{ ProcessId = $x[0]; SessionId = $x[1] } } }",
    "function Get-ProcessUser($Id) { @{ 1 = 'Pat'; 2 = 'Sam'; 3 = 'Alex' }[$Id] }",
    "if ((Get-Command Invoke-Quiet).Definition -notmatch 'script:code') { throw 'not the stand-in' }",
    '$sessions = @(@(1, $here), @(2, 99)); foreach ($code in 0, 1191, 5) { "[" + (Restart-QacCorePC) + "]" }',
    '$code = 1191; $sessions = @(@(1, $here), @(2, 99), @(3, 98)); Restart-QacCorePC; $sessions = @(); Restart-QacCorePC']);
  const ask = ' also signed in to this PC. Ask them to save their work and sign out, then press Restart now again. Or restart from the Start menu.';
  assert.deepEqual(got, ['[]', '[Sam is' + ask + ']', '[Windows did not restart. Restart it from the Start menu.]', 'Sam and Alex are' + ask, 'Someone else is' + ask]);
});

// Programs without a working uninstaller are tried out in throwaway places only: two "Program Files" and a Start menu in the
// test's folder, a key of its own in this account's part of the registry (deleted again), and stand-ins for services and tasks.
function hands(lines) {
  const key = 'QacTest' + require('crypto').randomBytes(12).toString('hex');
  try {
    return core([String.raw`
$U.Managed = $false; $U.AntivirusNames = @('Example Antivirus'); $U.MySid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value; $U.SignedIn = @{ $U.MySid = $true }
$pf = $dir + '\PF'; $pf86 = $dir + '\PF86'; $menu = $dir + '\Menu'; $reg = 'HKCU:\Software\' + '${key}'; $cv = '\Microsoft\Windows\CurrentVersion'; $un = $reg + $cv + '\Uninstall'
foreach ($x in $pf, $pf86, $menu) { [void][IO.Directory]::CreateDirectory($x) }
function Get-RemovalPlaces([string]$Sid) {
    $r = @{ sid = $Sid; programs = @($pf, $pf86); links = @($menu); starts = @(($menu + '\Startup'), ($dir + '\Pat')); installer = $reg + $cv + '\Installer\Folders'; registry = $reg; services = $reg + '\Services'; users = @(($reg + '\Pat'), ($reg + '\Robin')) }
    if ($Sid) { $r.registry = ''; $r.services = ''; $r.links = @(); $r.starts = @($dir + '\Pat'); $r.users = @($reg + '\Pat') }
    $r
}
function Get-UninstallRoots { foreach ($x in '', '\WOW6432Node') { @{ path = $reg + $x + $cv + '\Uninstall'; scope = 'machine'; sid = $null } } }
function Test-UninstallKey([string]$Key) { $Key.StartsWith($reg + '\') }
function Test-OpenToOthers($File) { $false }
$openKey = 'function Test-KeyOpenToOthers {' + (Get-Item function:Test-KeyOpenToOthers).Definition + '}'
function Test-KeyOpenToOthers($Key) { $false }
# (The Temp folder is never a program's, but the test's folder is in it.)
Set-Item function:Get-NamedFolders ([scriptblock]::Create((Get-Item function:Get-NamedFolders).Definition.Replace('|Temp)', ')')))
function File([string]$Path) { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path)); [IO.File]::WriteAllText($Path, 'x') }
# (A key that is there starts again without values, unless they are added.)
function Entry([string]$Key, $Values, [switch]$Add) {
    if (-not $Add -or -not (Test-Path -LiteralPath $Key)) { [void](New-Item -Path $Key -Force) }
    foreach ($n in $Values.Keys) { Set-ItemProperty -LiteralPath $Key -Name $n -Value $Values[$n] }
}
function Short($Text) { ("$Text").Replace($dir + '\', '') }
$services = @(); $tasks = @(); $calls = @()
function Get-CimInstance { param($ClassName, $Property, $Filter, $ErrorAction) if ($ClassName -eq 'Win32_Service') { $services } else { CimCmdlets\Get-CimInstance @PSBoundParameters } }
function Invoke-CimMethod { param($InputObject, $MethodName, $ErrorAction) $script:calls += $MethodName + ' ' + $InputObject.DisplayName; [pscustomobject]@{ ReturnValue = 0 } }
function Get-ScheduledTask { param($TaskName, $ErrorAction) $tasks }
function Unregister-ScheduledTask { [CmdletBinding(SupportsShouldProcess = $true)] param($InputObject) $script:calls += 'Unregister ' + $InputObject.TaskName; $script:tasks = @($script:tasks | Where-Object { $_ -ne $InputObject }) }
function Export-ScheduledTask { param($TaskName, $TaskPath, $ErrorAction) if (-not @($tasks | Where-Object { $_.TaskName -eq $TaskName -and $_.TaskPath -eq $TaskPath }).Count) { throw 'There is no such task.' }; '<Task>' + $TaskPath + $TaskName + '</Task>' }
function Remove-NetFirewallRule { param($Name, $ErrorAction) $script:calls += 'Remove rule ' + $Name }
function Service([string]$Name, [string]$Shown, [string]$State, [string]$Exe) { Entry ($reg + '\Services\' + $Name) @{ ImagePath = $Exe; DisplayName = $Shown }; [pscustomobject]@{ Name = $Name; DisplayName = $Shown; State = $State; PathName = $Exe } }
# All of the test's part of the registry, as Windows' own tool writes it down.
function Get-Registry { $f = $dir + '\all.reg'; [void](& reg.exe export $reg.Replace('HKCU:', 'HKCU') $f /y); [IO.File]::ReadAllText($f) }
# What is in the Recycle Bin from here: beside each item an $I file says where it was.
function Get-FromBin([switch]$Clear) {
    $bin = [IO.Path]::GetPathRoot($dir) + '$Recycle.Bin\' + $U.MySid
    if (-not [IO.Directory]::Exists($bin)) { return }
    foreach ($i in [IO.Directory]::GetFiles($bin, '$I*')) {
        $b = [IO.File]::ReadAllBytes($i)
        if ($b.Length -lt 30) { continue }
        $was = [Text.Encoding]::Unicode.GetString($b, 28, $b.Length - 28).TrimEnd([char]0)
        if (-not $was.StartsWith($dir + '\')) { continue }
        if ($Clear) { Remove-Item -LiteralPath ($bin + '\$R' + [IO.Path]::GetFileName($i).Substring(2)) -Recurse -Force; [IO.File]::Delete($i) } else { Short $was }
    }
}
function Remove-One([string]$Name, [string]$Key) {
    $U.Run = @{ id = 'r'; steps = @(); programs = @(); restartNeeded = $false; finishedAt = '' }
    $task = @((Get-PlanTasks @{ programs = @(@{ name = $Name; action = 'remove'; scope = 'machine'; key = $Key }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]
    Invoke-ProgramAction $task
    $task.state + '|' + $task.detail.Replace($dir + '\removed', '(copy)')
}
try {`].concat(lines, ['} finally { Get-FromBin -Clear; if (Test-Path $reg) { Remove-Item -LiteralPath $reg -Recurse -Force } }']));
  } finally { spawnSync('reg.exe', ['delete', 'HKCU\\Software\\' + key, '/f'], { windowsHide: true }); }
}

test('a program without a working uninstaller: with its own when that is found, else by hand, but never what others need, a driver, virus protection or a shared folder', win, () => {
  const got = hands([String.raw`
function Way([string]$Case, [string]$Name, $Values = @{}, [string]$Scope = 'machine') {
    $key = $un + '\Case'
    $v = @{ DisplayName = $Name; Publisher = 'Example Co' }; foreach ($n in $Values.Keys) { $v[$n] = $Values[$n] }
    Entry $key $v
    $p = @{ name = $Name; scope = $Scope; sid = $null; key = $key; test = $null }
    $o = Get-OtherRemoval $p (Read-UninstallEntry $p)
    Remove-Item -LiteralPath $key -Recurse
    $said = 'as usual'
    if ($o -and -not $o.how) { $said = 'no: ' + $o.lock }
    elseif ($o) { $said = (@($o.how) + @($o.folders | ForEach-Object { Short $_ }) + $(if ($o.exe) { (Short $o.exe) + ' ' + $o.args })) -join ' > ' }
    $Case + ': ' + $said
}
function Other($Values) { Entry ($reg + '\WOW6432Node' + $cv + '\Uninstall\Other') $Values }
$app = $pf + '\Example\Browser\Application'; $browser = @{ InstallLocation = $app; DisplayIcon = $app + '\browser.exe,0' }
File ($app + '\browser.exe'); File ($pf86 + '\Example\Browser\Update\update.exe'); File ($pf + '\Example\Antivirus\av.exe')
Other @{ DisplayName = 'Example Antivirus'; InstallLocation = $pf + '\Example\Antivirus'; UninstallString = '"' + $pf + '\Example\Antivirus\setup\un.exe"' }
Way 'names none' 'Example Browser' $browser
Way 'its file is gone' 'Example Browser' ($browser + @{ UninstallString = '"' + $app + '\1.0\Installer\setup.exe" --uninstall' })
$U.AntivirusNames = @(); Way 'no virus protection but Windows'' own' 'Example Browser' $browser; $U.AntivirusNames = @('Example Antivirus')
Way 'of one account' 'Example Browser' $browser 'user'
$U.Managed = $true; Way 'looked after by a work or school' 'Example Browser' $browser; $U.Managed = $false
& { function Test-OpenToOthers($File) { $true }; Way 'others can change it' 'Example Browser' $browser }
File ($app + '\9.0\Installer\setup.exe'); File ($app + '\10.0.1.2\Installer\setup.exe'); File ($app + '\Installer\setup.exe')
Way 'a browser''s own uninstaller' 'Example Browser' $browser
& { function Test-OpenToOthers($File) { $File -like '*setup.exe' }; Way 'which others can change' 'Example Browser' $browser }
File ($pf + '\Example Notes\unins000.exe'); $notes = @{ InstallLocation = $pf + '\Example Notes\'; UninstallString = $pf + '\Example Notes\remove.exe /x' }
Way 'an uninstaller without its list' 'Example Notes' $notes
File ($pf + '\Example Notes\unins000.dat')
Way 'Inno Setup''s own uninstaller' 'Example Notes' $notes
$env:QacTestPrograms = $pf; Way 'its folder written with a variable' 'Example Notes' @{ InstallLocation = '%QacTestPrograms%\Example Notes' }
Way 'half a path' 'Example Notes' @{ InstallLocation = 'Example Notes'; DisplayIcon = 'notes.exe' }
Other @{ DisplayName = 'Broken "one"'; InstallLocation = 'C:\a"b'; DisplayIcon = 'C:\a"b\c.exe,0'; UninstallString = '"C:\a|b\c.exe" /x' }
Way 'beside a broken entry' 'Example Notes' $notes
# Used by another program, or not only its own.
foreach ($x in @('folder', @{ InstallLocation = $pf + '\Example Notes\Reader' }), @('folder, with double backslashes', @{ InstallLocation = $pf + '\\Example Notes\\Reader' }), @('icon, with double backslashes', @{ DisplayIcon = $pf + '\\Example Notes\\reader.ico' }),
        @('icon', @{ DisplayIcon = $pf + '\Example Notes\reader.ico' }), @('uninstaller', @{ UninstallString = 'rundll32.exe "' + $pf + '\Example Notes\r.dll",Remove' }),
        @('same folder', @{ InstallLocation = '"' + $pf + '\Example Notes"' }), @('folder above', @{ InstallLocation = $pf + '\Example Notes\' }), @('uninstaller above', @{ UninstallString = $pf + '\Example Notes\uninstall\un.exe' })) {
    Other (@{ DisplayName = 'Example Reader'; SystemComponent = 1 } + $x[1])
    $where = $notes; if ($x[0] -match 'above') { File ($pf + '\Example Notes\Part\p.exe'); $where = @{ InstallLocation = $pf + '\Example Notes\Part' } }
    Way ('another program''s ' + $x[0]) 'Example Notes' $where
    Remove-Item -LiteralPath ($reg + '\WOW6432Node' + $cv + '\Uninstall\Other') -Recurse
}
Entry ($reg + $cv + '\Installer\Folders') @{ ($pf + '\Example Notes\Reader\') = '' }
Way 'Windows Installer put another in it' 'Example Notes' $notes
Remove-Item -LiteralPath ($reg + $cv + '\Installer') -Recurse
File ($pf86 + '\Example Notes\n.exe'); Other @{ DisplayName = 'Example Notes 32'; InstallLocation = $pf86 + '\Example Notes' }
Way 'the other Program Files'' is another program''s' 'Example Notes' ($notes + @{ NoRemove = 1 })
Remove-Item -LiteralPath ($reg + '\WOW6432Node' + $cv + '\Uninstall\Other') -Recurse
# A folder of their maker's: another program that names no folder may be in it.
File ($pf + '\Sample\tool.exe'); $tool = @{ DisplayIcon = $pf + '\Sample\tool.exe' }
Way 'alone in a folder of its maker''s name' 'Sample Tool' $tool
Other @{ DisplayName = 'Sample Reader' }; Way 'maybe not alone there' 'Sample Tool' $tool
Remove-Item -LiteralPath ($reg + '\WOW6432Node' + $cv + '\Uninstall\Other') -Recurse
File ($pf + '\Sample\bin\tool.exe'); Way 'its icon in a part of its folder' 'Sample Tool' @{ DisplayIcon = $pf + '\Sample\bin\tool.exe'; UninstallString = $pf + '\Sample\remove.exe' }
$was = $U.ScriptDir; $U.ScriptDir = $pf + '\Sample\core'; Way 'this app''s own folder' 'Sample Tool' $tool; $U.ScriptDir = $was
Way 'a word only inside another' 'Pool Ample' $tool
# Where it is.
foreach ($x in 'PF\Common Files\Example App', 'PF\Microsoft Example\App', 'PF\dotnet\Example App', 'PF86\InstallShield Installation Information\Example App', 'PF', 'PF\Example App\Uninstall', 'Elsewhere\Example App', 'PF\Other Viewer') {
    File ($dir + '\' + $x + '\app.exe'); Way $x 'Example App' @{ DisplayIcon = $dir + '\' + $x + '\app.exe' }
}
File ($dir + '\Real\Tool\app.exe'); [void](New-Item -ItemType Junction -Path ($pf + '\Example Link') -Value ($dir + '\Real'))
Way 'a link' 'Example Link' @{ InstallLocation = $pf + '\Example Link' }
Way 'below a link' 'Example Link' @{ InstallLocation = $pf + '\Example Link\Tool' }
[IO.Directory]::Delete($pf + '\Example Link')
# What it is.
File ($pf + '\Example VPN\vpn.exe'); $vpn = @{ InstallLocation = $pf + '\Example VPN' }
Way 'nothing special' 'Example VPN' $vpn
File ($pf86 + '\Example VPN\Net\net.sys'); Way 'a driver in the other Program Files' 'Example VPN' $vpn
File ($pf + '\Example VPN\Net\net.sys'); Way 'a driver' 'Example VPN' $vpn
Way 'virus protection' 'Example Antivirus Free' $vpn
Way 'a device''s' 'Example VPN Bluetooth Driver' $vpn
Way 'from Microsoft' 'Example VPN' ($vpn + @{ Publisher = 'Microsoft Corporation' })
Way 'Windows Installer''s' 'Example VPN' ($vpn + @{ WindowsInstaller = 1 })
Way 'Windows Installer''s, by its command' 'Example VPN' ($vpn + @{ UninstallString = $pf + '\gone.exe'; QuietUninstallString = 'MsiExec.exe /X{12345678-1234-1234-1234-123456789ABC} /qn' })
Way 'its uninstaller works' 'Example VPN' @{ UninstallString = '"' + $pf + '\Example VPN\vpn.exe" /u' }
Way 'started without its folder' 'Example Notes' @{ InstallLocation = $pf + '\Example Notes'; UninstallString = 'example-remove.exe /x' }
$help = Join-Path $env:SystemRoot 'System32\rundll32.exe'
Way 'through a helper of Windows' 'Example Notes' @{ UninstallString = $help + ' "' + $pf + '\Example Notes\unins000.dat",Remove' }
Way 'through a helper, its file gone' 'Example Notes' @{ InstallLocation = $pf + '\Example Notes'; UninstallString = $help + ' "' + $dir + '\Gone\r.dll",Remove' }
# Windows offers no Remove for it.
Way 'not offered, a driver' 'Example VPN' ($vpn + @{ NoRemove = 1; UninstallString = '"' + $pf + '\Example VPN\vpn.exe" /u' })
$tool = @{ NoRemove = 1; InstallLocation = $pf + '\Example Notes'; UninstallString = $pf + '\Example Notes\n.exe /u' }; File ($pf + '\Example Notes\n.exe')
Way 'not offered' 'Example Notes' $tool
Way 'not offered, from Microsoft' 'Example Notes' ($tool + @{ Publisher = 'Microsoft Corporation' })
Way 'not offered, virus protection' 'Example Antivirus' $tool
# Its files are gone.
$was = $pf + '\Example Gone'; $gone = @{ InstallLocation = $was; DisplayIcon = $was + '\g.exe,0'; UninstallString = '"' + $was + '\un.exe" /S' }
Way 'all gone' 'Example Gone' $gone
# (Closed to this app is not gone.)
$shut = $pf + '\Shut'; [void][IO.Directory]::CreateDirectory($shut); $acl = [IO.Directory]::GetAccessControl($shut)
$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule([Security.Principal.WindowsIdentity]::GetCurrent().User, 'ListDirectory', 'Deny'))); [IO.Directory]::SetAccessControl($shut, $acl)
Way 'closed to this app' 'Example Gone' @{ InstallLocation = $shut + '\Example Gone' }
$acl = [IO.Directory]::GetAccessControl($shut); foreach ($x in @($acl.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier]))) { if ($x.AccessControlType -eq 'Deny') { [void]$acl.RemoveAccessRule($x) } }; [IO.Directory]::SetAccessControl($shut, $acl); [IO.Directory]::Delete($shut)
Way 'gone from elsewhere' 'Example Gone' @{ UninstallString = '"' + $dir + '\Elsewhere\Gone\un.exe"' }
# (It lived in C:\Windows10Upgrade: beside Windows, not in it.)
$tool = $env:SystemRoot + '10UpgradeExample\up.exe'; Way 'the upgrade tool, gone' 'Windows 10 Update Assistant' @{ Publisher = 'Microsoft Corporation'; DisplayIcon = $tool; UninstallString = '"' + $tool + '" /Uninstall' }
Way 'Microsoft''s, gone' 'Example Gone' ($gone + @{ Publisher = 'Microsoft Corporation' })
File ($dir + '\Icons\g.ico'); $gone.DisplayIcon = $dir + '\Icons\g.ico'; Way 'its icon is there' 'Example Gone' $gone
$letter = @('Q', 'W', 'Y', 'X', 'V' | Where-Object { -not [IO.Directory]::Exists($_ + ':\') })[0]
Way 'on a drive that is not there' 'Example Gone' @{ InstallLocation = $letter + ':\Example Gone'; UninstallString = $letter + ':\Example Gone\un.exe' }
Way 'names nothing' 'Example Gone'`]);
  const no = 'no: It has no uninstaller.';
  const maker = "no: Remove it with its maker's own removal tool.";
  assert.deepEqual(got, [
    'names none: folder > PF\\Example\\Browser > PF86\\Example\\Browser',
    'its file is gone: folder > PF\\Example\\Browser > PF86\\Example\\Browser',
    "no virus protection but Windows' own: folder > PF\\Example\\Browser > PF86\\Example\\Browser",
    'of one account: as usual',
    'looked after by a work or school: ' + no,
    'others can change it: ' + no,
    "a browser's own uninstaller: own > PF\\Example\\Browser > PF86\\Example\\Browser > PF\\Example\\Browser\\Application\\10.0.1.2\\Installer\\setup.exe --uninstall --force-uninstall --system-level",
    'which others can change: folder > PF\\Example\\Browser > PF86\\Example\\Browser',
    'an uninstaller without its list: folder > PF\\Example Notes > PF86\\Example Notes',
    "Inno Setup's own uninstaller: own > PF\\Example Notes > PF86\\Example Notes > PF\\Example Notes\\unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART",
    "its folder written with a variable: own > PF\\Example Notes > PF86\\Example Notes > PF\\Example Notes\\unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART",
    'half a path: ' + no,
    "beside a broken entry: own > PF\\Example Notes > PF86\\Example Notes > PF\\Example Notes\\unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART",
    "another program's folder: " + no, "another program's folder, with double backslashes: " + no, "another program's icon, with double backslashes: " + no, "another program's icon: " + no, "another program's uninstaller: " + no,
    "another program's same folder: " + no, "another program's folder above: " + no, "another program's uninstaller above: " + no,
    'Windows Installer put another in it: ' + no,
    "the other Program Files' is another program's: own > PF\\Example Notes > PF\\Example Notes\\unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART",
    "alone in a folder of its maker's name: folder > PF\\Sample > PF86\\Sample", 'maybe not alone there: ' + no, 'its icon in a part of its folder: folder > PF\\Sample > PF86\\Sample',
    "this app's own folder: " + no, 'a word only inside another: ' + no,
    'PF\\Common Files\\Example App: ' + no, 'PF\\Microsoft Example\\App: ' + no, 'PF\\dotnet\\Example App: ' + no, 'PF86\\InstallShield Installation Information\\Example App: ' + no,
    'PF: ' + no, 'PF\\Example App\\Uninstall: ' + no, 'Elsewhere\\Example App: ' + no, 'PF\\Other Viewer: ' + no,
    'a link: ' + no, 'below a link: ' + no,
    'nothing special: folder > PF\\Example VPN > PF86\\Example VPN',
    'a driver in the other Program Files: ' + maker, 'a driver: ' + maker, 'virus protection: ' + maker,
    "a device's: " + no, 'from Microsoft: ' + no,
    "Windows Installer's: as usual", "Windows Installer's, by its command: as usual", 'its uninstaller works: as usual',
    'started without its folder: as usual', 'through a helper of Windows: as usual',
    "through a helper, its file gone: own > PF\\Example Notes > PF86\\Example Notes > PF\\Example Notes\\unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART",
    'not offered, a driver: ' + maker, 'not offered: named', 'not offered, from Microsoft: ' + no, 'not offered, virus protection: ' + maker,
    'all gone: entry > PF\\Example Gone > PF86\\Example Gone', 'closed to this app: ' + no, 'gone from elsewhere: entry', 'the upgrade tool, gone: entry', "Microsoft's, gone: " + no,
    'its icon is there: ' + no, 'on a drive that is not there: ' + no, 'names nothing: ' + no]);
});

test('removed by hand: what runs from its folders ends, they go to the Recycle Bin, then what led to them and its entry; nothing of another program', win, () => {
  const got = hands([String.raw`
$app = $pf + '\Example\Browser\Application'; $up = $pf86 + '\Example\Browser\Update'; $other = $pf + '\Other\Browser\other.exe'
File ($app + '\browser.exe'); File ($app + '\My notes.txt'); File ($pf + '\Example\Antivirus\av.exe'); File $other; [void][IO.Directory]::CreateDirectory($up)
# Its updater runs in the background, as a service would.
Copy-Item (Join-Path $env:SystemRoot 'System32\PING.EXE') ($up + '\ExampleUpdate.exe')
$run = Start-Process ($up + '\ExampleUpdate.exe') '-n 90 127.0.0.1' -WindowStyle Hidden -PassThru
$services = @((Service 'exampleupdate' 'Example Update Service' 'Running' ('"' + $up + '\ExampleUpdate.exe" /svc')), (Service 'ExampleElevation' 'Example Elevation Service' 'Stopped' ($app + '\1.0\elevation_service.exe')),
    (Service 'ExampleAv' 'Example Antivirus Service' 'Running' ('"' + $pf + '\Example\Antivirus\av.exe"')), (Service 'Other' 'Other Service' 'Running' ($env:SystemRoot + '\System32\svchost.exe -k Example')))
function Act([string]$Exe) { [pscustomobject]@{ Execute = $Exe } }
$tasks = @([pscustomobject]@{ TaskName = 'ExampleUpdateTask'; TaskPath = '\Example\'; Actions = @((Act ('"' + $up + '\ExampleUpdate.exe"'))) }, [pscustomobject]@{ TaskName = 'ExampleUpdateTask'; TaskPath = '\Example\Two\'; Actions = @((Act ($app + '\browser.exe'))) }, [pscustomobject]@{ TaskName = 'Other Task'; Actions = @((Act $other)) },
    [pscustomobject]@{ TaskName = 'Two things'; Actions = @((Act ($app + '\browser.exe')), (Act $other)) }, [pscustomobject]@{ TaskName = 'No program'; Actions = @([pscustomobject]@{ ClassId = 'x' }) },
    [pscustomobject]@{ TaskName = 'Also something else'; Actions = @((Act ($app + '\browser.exe')), [pscustomobject]@{ ClassId = 'x' }) }, [pscustomobject]@{ TaskName = 'Nothing'; Actions = $null })
Entry ($reg + $cv + '\Run') @{ 'Example [Browser]*' = '"' + $app + '\browser.exe" --hidden'; 'Example Antivirus' = $pf + '\Example\Antivirus\av.exe'; 'Example Browser Two' = $other }
Entry ($reg + '\WOW6432Node' + $cv + '\Run') @{ 'ExampleUpdate' = $up + '\ExampleUpdate.exe /c' }
Entry ($reg + $cv + '\App Paths\browser.exe') @{ '(default)' = $app + '\browser.exe' }
Entry ($reg + $cv + '\App Paths\other.exe') @{ '(default)' = $other }
foreach ($x in @('Example Browser', ($app + '\browser.exe')), @('Example Browser Two', $other)) {
    Entry ($reg + '\Clients\StartMenuInternet\' + $x[0] + '\shell\open\command') @{ '(default)' = '"' + $x[1] + '"' }
    Entry ($reg + '\RegisteredApplications') @{ $x[0] = 'Software\Clients\StartMenuInternet\' + $x[0] + '\Capabilities' } -Add
}
# What starts it for one account, and the first time each account signs in; firewall rules; its own key, and its neighbour's.
Entry ($reg + '\Pat' + $cv + '\Run') @{ 'ExampleAutoLaunch_1' = '"' + $app + '\browser.exe" --no-startup-window'; 'Other' = $other }
Entry ($reg + '\Pat\Example\Browser') @{ Home = 'https://example.com' }
foreach ($x in @('{1}', $app), @('{2}', ($pf + '\Other'))) { Entry ($reg + '\WOW6432Node\Microsoft\Active Setup\Installed Components\' + $x[0]) @{ StubPath = '"' + $x[1] + '\1.0\Installer\setup.exe" --configure' } }
Entry ($reg + '\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules') @{ '{A}' = 'v2.30|Action=Allow|Active=TRUE|Dir=In|Protocol=17|App=' + $app + '\browser.exe|Name=Example Browser (mDNS-In)|'; '{B}' = 'v2.30|Action=Allow|App=' + $other + '|Name=Example Browser Two|'; '{C}' = 'v2.30|Action=Allow|Name=Example|' }
Entry ($reg + '\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules') @{ 'Example [1]*' = 'v2.30|Action=Allow|App=' + $app + '\browser.exe|Name=Example Browser (Out)|' } -Add
Entry ($reg + '\WOW6432Node\Example\Browser\Update\Clients') @{ pv = '1.0' }; Entry ($reg + '\Example\Antivirus') @{ x = '1' }
$mine = $reg + '\Example\Browser\Kinds'; Entry $mine @{ '(default)' = 'its "own" ' + $app + '\' ; 'two\"lines"' = 'one' + [char]13 + [char]10 + 'two'; none = '' }
foreach ($x in @('DWord', -2), @('QWord', 1234567890123), @('Binary', [byte[]](1..120)), @('MultiString', [string[]]('a', 'b c')), @('ExpandString', '%SystemRoot%\x')) { [void](New-ItemProperty -LiteralPath $mine -Name $x[0] -PropertyType $x[0] -Value $x[1]) }
[void](New-ItemProperty -LiteralPath $mine -Name 'NoBytes' -PropertyType Binary -Value ([byte[]]@()))
# The kinds of files and addresses it said it can open: with classes of its own, one that is another program's, and Windows' own.
$can = $reg + '\Clients\StartMenuInternet\Example Browser\Capabilities'
Entry ($can + '\FileAssociations') @{ '.htm' = 'ExampleHTML'; '.html' = 'ExampleHTML'; '.txt' = 'txtfile'; '.pdf' = 'OtherPDF' }; Entry ($can + '\URLAssociations') @{ 'http' = 'ExampleHTML'; 'mailto' = 'mailto' }
foreach ($x in @('ExampleHTML', ($app + '\browser.exe')), @('txtfile', ($app + '\browser.exe')), @('mailto', ($app + '\browser.exe')), @('OtherPDF', $other), @('Applications\browser.exe', ($app + '\browser.exe')), @('Applications\other.exe', $other)) {
    Entry ($reg + '\Classes\' + $x[0] + '\shell\open\command') @{ '(default)' = '"' + $x[1] + '" "%1"' }
}
foreach ($x in '.htm', '.html') { Entry ($reg + '\Classes\' + $x + '\OpenWithProgids') @{ 'ExampleHTML' = ''; 'OtherHTML' = '' } }
# A program that is registered with a key of its own; another one's registration names a class that opens in it.
Entry ($reg + '\Other\Reader\Capabilities\FileAssociations') @{ '.pdf' = 'OtherPDF'; '.htm' = 'ExampleHTML' }; Entry ($reg + '\RegisteredApplications') @{ 'Other Reader' = 'SOFTWARE\Other\Reader\Capabilities' } -Add
[void][IO.Directory]::CreateDirectory($menu + '\Example'); $shell = New-Object -ComObject WScript.Shell
foreach ($x in @('Example\Example Browser', ($app + '\browser.exe')), @('Other Browser', $other)) { $s = $shell.CreateShortcut($menu + '\' + $x[0] + '.lnk'); $s.TargetPath = $x[1]; $s.Save() }
Entry ($un + '\Example Browser') @{ DisplayName = 'Example Browser'; Publisher = 'Example Co'; InstallLocation = $app; DisplayIcon = $app + '\browser.exe,0' }
Entry ($un + '\Example Antivirus') @{ DisplayName = 'Example Antivirus'; InstallLocation = $pf + '\Example\Antivirus' }
$U.LogFile = $dir + '\log.txt'
$before = Get-Registry
Remove-One 'Example Browser' ($un + '\Example Browser')
'updater ended: ' + $run.HasExited
'services and tasks: ' + ($calls -join ', ')
'in the Recycle Bin: ' + ((Get-FromBin | Sort-Object) -join ', ')
'folders left: ' + ((Get-ChildItem $pf, $pf86 -Recurse -Directory | ForEach-Object { Short $_.FullName } | Sort-Object) -join ', ')
'shortcuts left: ' + ((Get-ChildItem $menu -Recurse -File | ForEach-Object { $_.BaseName }) -join ', ')
'start-up left: ' + (((Get-Item ($reg + $cv + '\Run')).GetValueNames() + (Get-Item ($reg + '\WOW6432Node' + $cv + '\Run')).GetValueNames() + (Get-Item ($reg + '\Pat' + $cv + '\Run')).GetValueNames() | Sort-Object) -join ', ') + ', ' + (@(Get-ChildItem ($reg + '\WOW6432Node\Microsoft\Active Setup\Installed Components') | ForEach-Object { $_.PSChildName }) -join ', ')
'browsers left: ' + ((@(Get-ChildItem ($reg + '\Clients\StartMenuInternet') | ForEach-Object { $_.PSChildName }) + (Get-Item ($reg + '\RegisteredApplications')).GetValueNames()) -join ', ')
'by file name left: ' + (@(Get-ChildItem ($reg + $cv + '\App Paths') | ForEach-Object { $_.PSChildName }) -join ', ')
'entries left: ' + (@(Get-ChildItem $un | ForEach-Object { $_.PSChildName }) -join ', ')
'classes left: ' + ((@(Get-ChildItem ($reg + '\Classes'), ($reg + '\Classes\Applications') | ForEach-Object { $_.PSChildName } | Sort-Object) + (Get-Item ($reg + '\Classes\.html\OpenWithProgids')).GetValueNames()) -join ', ')
'own keys left: ' + ((@(Get-ChildItem ($reg + '\Example'), ($reg + '\WOW6432Node\Example'), ($reg + '\Pat\Example')) | ForEach-Object { $_.Name.Replace('HKEY_CURRENT_USER', 'HKCU:').Replace($reg + '\', '') }) -join ', ')
# The copy puts all of it back.
$copy = @([IO.Directory]::GetFiles($dir + '\removed') | Sort-Object); $after = Get-Registry
'the copy: ' + ((@($copy | ForEach-Object { [IO.Path]::GetFileName($_) -replace '^\d{4}-\d\d-\d\d \d{6} ', '' }) + @($copy -like '*.xml' | ForEach-Object { [IO.File]::ReadAllText($_) } | Sort-Object)) -join ', ')
[void](& reg.exe import @($copy -like '*.reg')[0] 2>&1)
$sorted = { param($Text) (@([regex]::Split(($Text -replace '\\\r\n  ', ''), '\r\n(?=\[)') | ForEach-Object { @($_.Split([char]10) | Sort-Object) -join '|' }) | Sort-Object) -join '|' }
'as it was: ' + ((& $sorted (Get-Registry)) -ceq (& $sorted $before)) + ', ' + ($after.Length -lt $before.Length)
$log = [IO.File]::ReadAllText($U.LogFile)
'in the log: ' + (@('How it goes: folder', 'Stopping its service "Example Update Service"', 'Ending ExampleUpdate.exe', 'To the Recycle Bin: "', '": kept', 'Deleted its service "Example Elevation Service"', 'Deleted its task "ExampleUpdateTask"', 'Deleted its shortcut "Example Browser"', 'Deleted its firewall rule "Example Browser (mDNS-In)"', 'Deleted its uninstall entry', 'Saved a copy of what is taken out', 'Left alone, because it also leads elsewhere: the value "Other Reader"', 'Left alone, because it also leads elsewhere: the task "Two things"' | Where-Object { -not $log.Contains($_) }).Count) + ' missing'
# A second look: nothing is left to do.
Remove-Item -LiteralPath ($un + '\Example Browser') -Recurse
Remove-One 'Example Browser' ($un + '\Example Browser')`]);
  assert.deepEqual(got, [
    'done|Removed. It had no uninstaller, so its folder is in the Recycle Bin. A copy of its registry entries is in (copy).',
    'updater ended: True',
    'services and tasks: StopService Example Update Service, Delete Example Update Service, Delete Example Elevation Service, Unregister ExampleUpdateTask, Unregister ExampleUpdateTask, Remove rule {A}, Remove rule Example `[1`]`*',
    'in the Recycle Bin: PF\\Example\\Browser, PF86\\Example\\Browser',
    'folders left: PF\\Example, PF\\Example\\Antivirus, PF\\Other, PF\\Other\\Browser, PF86\\Example',
    'shortcuts left: Other Browser',
    'start-up left: Example Antivirus, Example Browser Two, Other, {2}',
    'browsers left: Example Browser Two, Example Browser Two, Other Reader',
    'by file name left: other.exe',
    'entries left: Example Antivirus',
    'classes left: .htm, .html, Applications, mailto, other.exe, OtherPDF, txtfile, OtherHTML',
    'own keys left: Example\\Antivirus, WOW6432Node\\Example\\Browser, Pat\\Example\\Browser',
    'the copy: Example Browser, shortcut Example Browser.lnk, Example Browser, task ExampleUpdateTask (2).xml, Example Browser, task ExampleUpdateTask.xml, Example Browser.reg, <Task>\\Example\\ExampleUpdateTask</Task>, <Task>\\Example\\Two\\ExampleUpdateTask</Task>',
    'as it was: True, True',
    'in the log: 0 missing',
    'done|It was already removed.']);
});

test('removed by hand: a folder in use or too large for the Recycle Bin stays, with all that belongs to it; its own uninstaller first; only a name left', win, () => {
  const got = hands([String.raw`
function Start-Sleep {}
function Wait-EntryGone($P, [int]$Seconds) { -not (Test-Path -LiteralPath $P.key) }
function Left([string]$Name) { [string][IO.Directory]::Exists($pf + '\' + $Name) + ' ' + (Test-Path -LiteralPath ($un + '\' + $Name)) + ' ' + [IO.File]::Exists($menu + '\' + $Name + '.lnk') + ' [' + ($calls -join ', ') + '] ' + (@(Get-FromBin) -join ', ') }
function App([string]$Name, $More = @{}) {
    $f = $pf + '\' + $Name; File ($f + '\app.exe')
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($menu + '\' + $Name + '.lnk'); $s.TargetPath = $f + '\app.exe'; $s.Save()
    Entry ($un + '\' + $Name) (@{ DisplayName = $Name; InstallLocation = $f } + $More)
    $script:services = @(Service $Name ($Name + ' Service') 'Running' ($f + '\app.exe')); $script:calls = @()
}
# The copy cannot be saved: a file is in its folder's place.
App 'Example Held'; File ($dir + '\removed'); Remove-One 'Example Held' ($un + '\Example Held'); Left 'Example Held'; [IO.File]::Delete($dir + '\removed')
$h = [IO.File]::Open($pf + '\Example Held\app.exe', 'Open', 'Read', 'Read')
Remove-One 'Example Held' ($un + '\Example Held'); Left 'Example Held'
$h.Dispose(); Remove-One 'Example Held' ($un + '\Example Held'); Left 'Example Held'; Get-FromBin -Clear
# Eight terabytes on paper, nothing on the disk.
App 'Example Large'; $big = $pf + '\Example Large\big.bin'; File $big; [void](& fsutil.exe sparse setflag $big); $h = [IO.File]::OpenWrite($big); $h.SetLength(8TB); $h.Dispose()
Remove-One 'Example Large' ($un + '\Example Large'); Left 'Example Large'
# Its own uninstaller: this one writes down how it was started, and deletes the key named beside it.
$exe = $dir + '\setup.exe'
Add-Type -OutputType WindowsApplication -OutputAssembly $exe -TypeDefinition 'static class P { static void Main(string[] a) { string me = System.Reflection.Assembly.GetExecutingAssembly().Location; if (System.IO.File.Exists(me + ".key")) { string[] k = System.IO.File.ReadAllLines(me + ".key"); System.IO.File.WriteAllText(k[0], string.Join(" ", a)); Microsoft.Win32.Registry.CurrentUser.DeleteSubKeyTree(k[1]); } } }'
foreach ($x in 'Example Own', 'Example Lazy') {
    App $x; $script:services = @(); $to = $pf + '\' + $x + '\Application\1.0\Installer'; [void][IO.Directory]::CreateDirectory($to); Copy-Item $exe ($to + '\setup.exe')
    if ($x -eq 'Example Own') { [IO.File]::WriteAllLines($to + '\setup.exe.key', @(($dir + '\said.txt'), ($un + '\' + $x).Replace('HKCU:\', ''))) }
    Remove-One $x ($un + '\' + $x); Left $x; Get-FromBin -Clear
}
[IO.File]::ReadAllText($dir + '\said.txt')
# Someone deleted its folder: only its name is left (and a service that cannot start any more).
App 'Example Gone'; [IO.Directory]::Delete($pf + '\Example Gone', $true)
Remove-One 'Example Gone' ($un + '\Example Gone'); Left 'Example Gone'
# Not removed at all when it is not to be, and when an administrator who is not signed in here only approved the prompt, the Recycle Bin is theirs.
App 'Example VPN'; File ($pf + '\Example VPN\vpn.sys'); Remove-One 'Example VPN' ($un + '\Example VPN'); Left 'Example VPN'
$U.SignedIn = @{ 'S-1-5-21-0-0-0-1001' = $true }; function Get-AccountName($Sid) { 'Pat' }; App 'Example Notes'; Remove-One 'Example Notes' ($un + '\Example Notes')
# A key that others can change stays, and it says so. (A key with a single name is never its own.)
function Test-KeyOpenToOthers($Key) { $Key.Name -like '*\Sample\Example Pad' }
[void][IO.Directory]::CreateDirectory($menu + '\Sample'); App 'Sample\Example Pad'; Entry ($un + '\Example Pad') @{ DisplayName = 'Example Pad'; InstallLocation = $pf + '\Sample\Example Pad' }; foreach ($x in 'Sample\Example Pad', 'Example Pad') { Entry ($reg + '\' + $x) @{ x = $pf + '\Sample\Example Pad\' } }
Remove-Item -LiteralPath ($un + '\Sample') -Recurse; Remove-One 'Example Pad' ($un + '\Example Pad'); [string](Test-Path ($reg + '\Sample\Example Pad')) + ' ' + (Test-Path ($reg + '\Example Pad'))
# Whose keys are whose: Windows' own, and this account's.
Remove-Item function:Test-KeyOpenToOthers; . ([scriptblock]::Create($openKey))
'open: ' + (Test-KeyOpenToOthers (Get-Item 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run')) + ' ' + (Test-KeyOpenToOthers (Get-Item $un))
# Two copies in the same second.
function Format-Stamp { 'now' }
foreach ($x in 1, 2) { [void](Save-RemovedCopy @(@{ kind = 'key'; name = 'x'; path = $un }) 'Twice') }
'two at once: ' + (([IO.Directory]::GetFiles($dir + '\removed', 'now*') | ForEach-Object { [IO.Path]::GetFileName($_) } | Sort-Object) -join ', ')
# Made-up keys: one below a key that others can change, one that is not (whoever makes a key, and a right that does nothing by itself, do not count),
# and one with such a key in it.
$rights = @{ SOFTWARE = '(A;;KA;;;CO)(A;;KR;;;BU)'; Open = '(A;;0x4;;;BU)'; Own = '(A;;0x20;;;WD)(A;;KA;;;S-1-5-13)'; Inside = '(A;;KW;;;BU)' }
function Key([string]$Name) {
    $x = [pscustomobject]@{ Name = $Name }
    $x | Add-Member ScriptMethod GetAccessControl { $s = New-Object Security.AccessControl.RegistrySecurity; $s.SetSecurityDescriptorSddlForm('O:SYD:(A;;KA;;;BA)' + $rights[$this.Name.Split('\')[-1]]); $s }
    $x | Add-Member ScriptMethod GetSubKeyNames { if ($this.Name -like '*\Deep') { 'Inside' } }
    $x | Add-Member ScriptMethod OpenSubKey { param($Sub) Key ($this.Name + '\' + $Sub) }
    $x | Add-Member ScriptMethod Dispose {} -PassThru
}
function Get-Item([string]$LiteralPath, $ErrorAction) { Key $LiteralPath.Replace('Registry::', '') }
'made up: ' + (@('Open\App', 'Own\App', 'Own\Deep' | ForEach-Object { Test-KeyOpenToOthers (Key ('HKEY_LOCAL_MACHINE\SOFTWARE\' + $_)) }) -join ' ')`]);
  const copy = ' A copy of its registry entries is in (copy).';
  assert.deepEqual(got, [
    'failed|A copy of its registry entries could not be saved first, so it was left as it is.',
    'True True True [] ',
    'failed|Something in its folder is still in use. Restart this PC, then remove it again.',
    'True True True [StopService Example Held Service] ',
    'done|Removed. It had no uninstaller, so its folder is in the Recycle Bin.' + copy,
    'False False False [StopService Example Held Service, StopService Example Held Service, Delete Example Held Service] PF\\Example Held',
    'failed|The Recycle Bin on this PC cannot take its folder, so it was left as it is.',
    'True True True [StopService Example Large Service] ',
    'done|Removed. What its uninstaller left is in the Recycle Bin.',
    'False False False [] PF\\Example Own',
    'done|Removed. Its uninstaller did not finish, so its folder is in the Recycle Bin.' + copy,
    'False False False [] PF\\Example Lazy',
    '--uninstall --force-uninstall --system-level',
    'done|Removed from the list of programs.' + copy,
    'False False False [StopService Example Gone Service, Delete Example Gone Service] ',
    "failed|Remove it with its maker's own removal tool.",
    'True True True [] ',
    'done|Removed. It had no uninstaller, so its folder is in the Recycle Bin of Pat.' + copy,
    'done|Removed. It had no uninstaller, so its folder is in the Recycle Bin of Pat. What could not be removed: Sample\\Example Pad.' + copy,
    'True True',
    'open: False True',
    'two at once: now Twice (2).reg, now Twice.reg',
    'made up: True False True']);
});

test('removed by hand: an entry that also leads elsewhere stays, and so does one that is only named like the program', win, () => {
  const got = hands([String.raw`
$f = $pf + '\Example\Tool'; $exe = $f + '\tool.exe'; File $exe; File ($f + '\tool.dll'); $else = 'C:\Scripts\start.js'
Entry ($un + '\Example Tool') @{ DisplayName = 'Example Tool'; InstallLocation = $f }
Entry ($reg + $cv + '\Run') @{ 'goes' = '"' + $exe + '" --tray'; 'goes, by a helper of Windows' = 'rundll32.exe "' + $f + '\tool.dll",Start'; 'stays, a script' = '"' + $exe + '" ' + $else; 'stays, on the network' = '"' + $exe + '" \\server\share\x.js'; 'stays, as Linux writes it' = '"' + $exe + '" /c/scripts/x.sh'
    'stays, only names it' = 'D:\Other\other.exe "' + $f + '"'; 'stays, two things' = 'cmd.exe /c "' + $exe + '" & notepad.exe'; 'stays, a folder like it' = $f + ' Two\tool.exe'; 'stays, a way back up' = $f + '\..\Other\other.exe'; 'stays, an unknown place' = '"' + $exe + '" "%EXAMPLE_FILES%\x.js"' }
Entry ($reg + '\Pat' + $cv + '\RunOnce') @{ 'goes too' = $exe; 'stays too' = $exe + ' D:\x' }
function Act([string]$Exe, [string]$Arguments, [string]$In) { [pscustomobject]@{ Execute = $Exe; Arguments = $Arguments; WorkingDirectory = $In } }
$tasks = @(foreach ($x in @('goes', '--check', $f), @('stays, a script', $else, ''), @('stays, in another folder', 'start.js', 'C:\Scripts')) { [pscustomobject]@{ TaskName = $x[0]; TaskPath = '\'; Actions = @(Act $exe $x[1] $x[2]) } })
# A service that only keeps another program running: it is stopped, as its file goes, but it stays.
$services = @((Service 'ToolOwn' 'Own Service' 'Running' ('"' + $exe + '" /svc')), (Service 'ToolKeeps' 'Service that runs another' 'Running' ('"' + $exe + '" /svc')))
Entry ($reg + '\Services\ToolKeeps\Parameters') @{ Application = 'C:\Other\server.exe' }
$rules = $reg + '\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules'; $rule = 'v2.30|Action=Allow|App=' + $exe + '|Name='
Entry $rules @{ '{own}' = $rule + 'Example Tool|'; '{file}' = $rule + 'tool.exe|'; '{person}' = $rule + 'Classroom transfer|' }
foreach ($x in @('Example Tool', ''), @('Example Tool with my file', ('"C:\Users\Public\my file.txt"'))) { $s = (New-Object -ComObject WScript.Shell).CreateShortcut($menu + '\' + $x[0] + '.lnk'); $s.TargetPath = $exe; $s.Arguments = $x[1]; $s.Save() }
# Kinds of files: one of its own, and one to which another program added something.
foreach ($x in 'ExampleOne', 'ExampleTwo') { Entry ($reg + '\Classes\' + $x + '\shell\open\command') @{ '(default)' = '"' + $exe + '" "%1"' } }
Entry ($reg + '\Classes\ExampleTwo\shell\edit\command') @{ '(default)' = '"C:\Other\editor.exe" "%1"' }
Entry ($reg + '\Example\Tool Suite\Capabilities\FileAssociations') @{ '.one' = 'ExampleOne'; '.two' = 'ExampleTwo' }
Entry ($reg + '\RegisteredApplications') @{ 'Example Tool' = 'SOFTWARE\Example\Tool Suite\Capabilities' }
foreach ($x in 'One', 'Two') { Entry ($reg + '\Classes\.' + $x.ToLower() + '\OpenWithProgids') @{ ('Example' + $x) = '' } }
# Its own key: other programs are registered in it. The 32-bit one is another version's, and the one above is its maker's.
Entry ($reg + '\Example\Tool') @{ Path = $f }; Entry ($reg + '\Example\Tool\NativeMessagingHosts\other') @{ x = '1' }
Entry ($reg + '\WOW6432Node\Example\Tool') @{ Path = 'D:\Old\Example\Tool' }; Entry ($reg + '\Example') @{ Path = $f } -Add
Entry ($reg + $cv + '\App Paths\tool.exe') @{ '(default)' = $exe; Path = $f + ';C:\Other' }
$U.LogFile = $dir + '\log.txt'
Remove-One 'Example Tool' ($un + '\Example Tool')
'start-up left: ' + (@((Get-Item ($reg + $cv + '\Run')).GetValueNames() + (Get-Item ($reg + '\Pat' + $cv + '\RunOnce')).GetValueNames() | Sort-Object) -join '; ')
'services, tasks and rules: ' + ($calls -join ', ')
'shortcuts left: ' + (@(Get-ChildItem $menu -Filter *.lnk | ForEach-Object { $_.BaseName }) -join ', ')
'kinds left: ' + (@('Classes\ExampleOne', 'Classes\ExampleTwo' | Where-Object { Test-Path ($reg + '\' + $_) }) + @((Get-Item ($reg + '\RegisteredApplications')).GetValueNames()) + @('one', 'two' | Where-Object { (Get-Item ($reg + '\Classes\.' + $_ + '\OpenWithProgids')).ValueCount }) -join ', ')
'keys left: ' + (@('Example\Tool', 'WOW6432Node\Example\Tool', ('Microsoft\Windows\CurrentVersion\App Paths\tool.exe') | Where-Object { Test-Path ($reg + '\' + $_) }) -join ', ')
$log = [IO.File]::ReadAllText($U.LogFile)
'left alone, says the log: ' + ([regex]::Matches($log, 'Left alone, because it also leads elsewhere').Count)
# Its own key with other data: a path in it that leads elsewhere counts too.
foreach ($x in @('its own', $exe), @('elsewhere', 'C:\Other\x.exe')) { $k = $reg + '\Data'; Entry $k @{ '(default)' = $f }; [void](New-ItemProperty -LiteralPath $k -Name 'd' -PropertyType Binary -Value ([byte[]]([Text.Encoding]::Unicode.GetBytes('ab' + [char]0 + $x[1] + [char]0) + 7, 0, 255))); 'data, ' + $x[0] + ': ' + (Get-KeyLeads (Get-Item $k) @($f)) }
# A link in the registry is not the key it leads to: Windows keeps one here in every account.
'a link: ' + (Test-TrueKey (Get-Item 'HKCU:\Software\Classes')) + ' ' + (Get-KeyLeads (Get-Item 'HKCU:\Software\Classes') @($f)) + ', a key: ' + (Test-TrueKey (Get-Item 'HKCU:\Software\Microsoft'))
# Only what was saved is deleted: this one changes meanwhile.
File $exe; Entry ($un + '\Example Tool') @{ DisplayName = 'Example Tool'; InstallLocation = $f }; Entry ($reg + $cv + '\Run') @{ 'changed' = $exe; 'as it was' = $exe }; $services = @(); $tasks = @()
function Stop-FolderPrograms { Entry ($reg + $cv + '\Run') @{ 'changed' = $exe + ' C:\Now\this.js' } -Add }
Remove-One 'Example Tool' ($un + '\Example Tool')
'left: ' + ((Get-Item ($reg + $cv + '\Run')).GetValueNames() -join ', ')`]);
  assert.deepEqual(got, [
    'done|Removed. It had no uninstaller, so its folder is in the Recycle Bin. A copy of its registry entries is in (copy).',
    'start-up left: stays too; stays, a folder like it; stays, a script; stays, a way back up; stays, an unknown place; stays, as Linux writes it; stays, on the network; stays, only names it; stays, two things',
    'services, tasks and rules: StopService Own Service, StopService Service that runs another, Delete Own Service, Unregister goes, Remove rule {file}, Remove rule {own}',
    'shortcuts left: Example Tool with my file',
    'kinds left: Classes\\ExampleTwo, Example Tool, two',
    'keys left: Example\\Tool, WOW6432Node\\Example\\Tool, Microsoft\\Windows\\CurrentVersion\\App Paths\\tool.exe',
    'left alone, says the log: 14',
    'data, its own: 1', 'data, elsewhere: 3',
    'a link: False 3, a key: True',
    'done|Removed. It had no uninstaller, so its folder is in the Recycle Bin. What could not be removed: changed. A copy of its registry entries is in (copy).',
    'left: changed']);
});

test('after a program\'s own uninstaller: what still starts it with Windows or at a sign-in goes too, never what another program needs', win, () => {
  const got = hands([String.raw`
function Start-Sleep {}
# An uninstaller: it deletes the first key named beside it, a Run value of its own, and leaves something to be done after a restart.
$un1 = $dir + '\unins000.exe'
Add-Type -OutputType WindowsApplication -OutputAssembly $un1 -TypeDefinition 'using Microsoft.Win32; static class P { static void Main() { string me = System.Reflection.Assembly.GetExecutingAssembly().Location; string[] k = System.IO.File.ReadAllLines(me + ".key"); RegistryKey run = Registry.CurrentUser.OpenSubKey(k[1], true); run.DeleteValue("takes out itself", false); run.SetValue("after a restart", k[2]); Registry.CurrentUser.DeleteSubKeyTree(k[0]); } }'
function Act([string]$Exe) { [pscustomobject]@{ Execute = $Exe } }
function App([string]$Folder, [string]$Name, $More = @{}) {
    $script:exe = $Folder + '\app.exe'; File $exe; Copy-Item $un1 ($Folder + '\unins000.exe')
    [IO.File]::WriteAllLines($Folder + '\unins000.exe.key', @(($un + '\App').Replace('HKCU:\', ''), ($reg + $cv + '\Run').Replace('HKCU:\', ''), $exe))
    foreach ($x in $reg + $cv + '\Run', ($reg + '\Pat' + $cv + '\Run')) { if (Test-Path $x) { Remove-Item $x -Recurse } }
    Entry ($un + '\App') (@{ DisplayName = $Name; InstallLocation = $Folder + '\'; UninstallString = '"' + $Folder + '\unins000.exe"' } + $More)
    Entry ($reg + $cv + '\Run') @{ 'takes out itself' = $exe; 'machine' = '"' + $exe + '" -tray'; 'with a script' = '"' + $exe + '" C:\Scripts\x.js'; 'another' = $pf + '\Other\other.exe' }
    Entry ($reg + '\Pat' + $cv + '\Run') @{ 'pat' = '"' + $exe + '"' }
    Entry ($reg + '\Microsoft\Active Setup\Installed Components\{1}') @{ StubPath = '"' + $exe + '" --first' }
    foreach ($x in @(($menu + '\Startup'), 'all'), @(($dir + '\Pat'), 'pat'), @($menu, 'menu')) { [void][IO.Directory]::CreateDirectory($x[0]); $s = (New-Object -ComObject WScript.Shell).CreateShortcut($x[0] + '\' + $x[1] + '.lnk'); $s.TargetPath = $exe; $s.Save() }
    $script:services = @(Service 'App' 'App Service' 'Stopped' $exe); $script:tasks = @([pscustomobject]@{ TaskName = 'App Task'; TaskPath = '\'; Actions = @(Act $exe); Principal = [pscustomobject]@{ UserId = $env:USERDOMAIN + '\' + $env:USERNAME } }, [pscustomobject]@{ TaskName = 'System Task'; TaskPath = '\'; Actions = @(Act $exe); Principal = [pscustomobject]@{ UserId = 'SYSTEM' } })
    $script:calls = @()
}
function Left {
    'left: ' + (@((Get-Item ($reg + $cv + '\Run')).GetValueNames() + (Get-Item ($reg + '\Pat' + $cv + '\Run')).GetValueNames() | Sort-Object) -join ', ') + ' | ' + (@(Get-ChildItem $menu, ($dir + '\Pat') -Recurse -Filter *.lnk | ForEach-Object { $_.BaseName } | Sort-Object) -join ', ') +
        ' | ' + (Test-Path ($reg + '\Microsoft\Active Setup\Installed Components\{1}')) + ' | ' + ($calls -join ', ')
}
$f = $pf + '\Example\Player'
App $f 'Example Player'; Remove-One 'Example Player' ($un + '\App'); Left
'folder left as its uninstaller left it: ' + [IO.File]::Exists($exe)
$copy = @([IO.Directory]::GetFiles($dir + '\removed') | ForEach-Object { [IO.Path]::GetFileName($_) -replace '^\d{4}-\d\d-\d\d \d{6} ', '' } | Sort-Object); 'the copy: ' + ($copy -join ', ')
# What is left needs its folder's name: another program's is in it, or Windows Installer still has something there.
App $f 'Example Player'; Entry ($un + '\Other') @{ DisplayName = 'Example Codec'; DisplayIcon = $f + '\codec\c.ico' }; Remove-One 'Example Player' ($un + '\App'); Left; Remove-Item ($un + '\Other')
App $f 'Example Player'; [void][IO.Directory]::CreateDirectory($f + '\kept'); Entry ($reg + $cv + '\Installer\Folders') @{ ($f + '\kept\') = ''; ($f + '\gone\') = '' }; Remove-One 'Example Player' ($un + '\App'); Left
[IO.Directory]::Delete($f + '\kept')
# A folder that is not only its own: a shared one, or one without a word of its name.
App ($pf + '\Common Files\Example Player') 'Example Player'; Remove-One 'Example Player' ($un + '\App'); Left
App ($pf + '\Viewer') 'Example Player'; Remove-One 'Example Player' ($un + '\App'); Left
# No copy, no change.
App $f 'Example Player'; Remove-Item ($dir + '\removed') -Recurse; File ($dir + '\removed'); Remove-One 'Example Player' ($un + '\App'); Left; [IO.File]::Delete($dir + '\removed')
# A program of one account, in its own folder: only what is that account's.
$mine = $dir + '\Users\Pat\AppData\Local\Programs\Example Player\app'; App $mine 'Example Player'
$p = @{ name = 'Example Player'; scope = 'user'; sid = $U.MySid; key = $un + '\App' }; $was = Get-ProgramStarts $p (Read-UninstallEntry $p)
'folders: ' + (Short $was.folders); 'found: ' + (@($was.found | ForEach-Object { $_.kind + ' ' + $_.name }) -join ', ')
Remove-Item ($un + '\App'); (Remove-LeftStarts @{ state = '' } $p $was).Replace($dir + '\removed', '(copy)'); Left
# Nothing of it, once it is all gone.
[string](Remove-LeftStarts @{ state = '' } $p $was).Length
# One that does not say where it is: what starts a file that its uninstaller deletes, when it has a word of its name.
$at = $pf + '\Maker\Meetings'; foreach ($x in 'meet.exe', 'kept.exe', 'other.exe') { File ($at + '\' + $x) }
Entry ($un + '\App') @{ DisplayName = 'Example Meetings'; UninstallString = 'MsiExec.exe /X{1}' }; $services = @(); $tasks = @()
Entry ($reg + $cv + '\Run') @{ 'its file goes' = '"' + $at + '\meet.exe" -silent'; 'its file stays' = $at + '\kept.exe'; 'with a script' = '"' + $at + '\meet.exe" C:\Scripts\x.js' }
# (Another program's, beside a file with the name of its folder that goes; and a task that does two things.)
foreach ($x in 'Example Meetings Backup.exe', 'Example Meetings Backup\back.exe') { File ($pf + '\Maker\' + $x) }; Entry ($reg + $cv + '\Run') @{ 'the folder beside it' = '"' + $pf + '\Maker\Example Meetings Backup\back.exe"' } -Add
$tasks = @([pscustomobject]@{ TaskName = 'Two things'; TaskPath = '\'; Actions = @((Act ($at + '\meet.exe')), (Act ($at + '\kept.exe'))); Principal = [pscustomobject]@{ UserId = 'SYSTEM' } })
$at = $pf + '\Maker\Pictures'; File ($at + '\show.exe'); Entry ($reg + $cv + '\Run') @{ 'another that goes too' = $at + '\show.exe' } -Add
# Nor one in a folder that a person may use for other things as well: only for its own file that is gone.
$at = $dir + '\Example Meetings'; foreach ($x in 'gone.exe', 'mine.exe') { File ($at + '\' + $x) }; Entry ($un + '\App') @{ InstallLocation = $at } -Add; Entry ($reg + $cv + '\Run') @{ 'elsewhere, gone' = $at + '\gone.exe'; 'elsewhere, mine' = $at + '\mine.exe' } -Add; [IO.File]::Delete($at + '\none')
$p = @{ name = 'Example Meetings'; scope = 'machine'; sid = $null; key = $un + '\App' }; $was = Get-ProgramStarts $p (Read-UninstallEntry $p)
'folders: ' + $was.folders.Count + ', found: ' + (@($was.found | ForEach-Object { $_.name } | Sort-Object) -join ', ')
# With another program of that maker in the list, only the word that is this one's alone counts.
Entry ($un + '\Other') @{ DisplayName = 'Example Player' }; 'beside another: ' + (@((Get-ProgramStarts $p (Read-UninstallEntry $p)).found | ForEach-Object { $_.name } | Sort-Object) -join ', '); Remove-Item ($un + '\Other')
Remove-Item ($un + '\App'); foreach ($x in ($pf + '\Maker\Example Meetings Backup.exe'), ($pf + '\Maker\Meetings\meet.exe'), ($pf + '\Maker\Pictures\show.exe'), ($at + '\gone.exe')) { [IO.File]::Delete($x) }
(Remove-LeftStarts @{ state = '' } $p $was).Replace($dir + '\removed', '(copy)'); 'left: ' + (((Get-Item ($reg + $cv + '\Run')).GetValueNames() | Sort-Object) -join ', ')`]);
  const all = 'left: after a restart, another, machine, pat, with a script | all, menu, pat | True | ';
  assert.deepEqual(got, [
    'done|Removed. What still started it with Windows was removed too. A copy of it is in (copy).',
    'left: after a restart, another, with a script | menu | False | Delete App Service, Unregister App Task, Unregister System Task',
    'folder left as its uninstaller left it: True',
    'the copy: Example Player, shortcut all.lnk, Example Player, shortcut pat.lnk, Example Player, task App Task.xml, Example Player, task System Task.xml, Example Player.reg',
    'done|Removed', all, 'done|Removed', all, 'done|Removed', all, 'done|Removed', all,
    'done|Removed. What still starts it with Windows was left as it is, because a copy of it could not be saved first.', all,
    'folders: Users\\Pat\\AppData\\Local\\Programs\\Example Player', 'found: task App Task, value pat, shortcut pat',
    'What still started it with Windows was removed too. A copy of it is in (copy).',
    'left: another, machine, takes out itself, with a script | all, menu | True | Unregister App Task',
    '0',
    'folders: 0, found: {1}, all, elsewhere, gone, elsewhere, mine, its file goes, its file stays, the folder beside it',
    'beside another: elsewhere, gone, elsewhere, mine, its file goes, its file stays, the folder beside it',
    'What still started it with Windows was removed too. A copy of it is in (copy).', 'left: another that goes too, elsewhere, mine, its file stays, the folder beside it, with a script']);
});

test('a file is a program\'s by a word that only its name has, and never when it is Microsoft\'s', win, () => {
  assert.deepEqual(core([String.raw`
$others = @(@{ DisplayName = 'Dell SupportAssist' }, @{ DisplayName = 'Zooming Client' }, @{ DisplayName = '' })
foreach ($n in 'Zoom Workplace (64-bit)', 'Dell SupportAssist OS Recovery Plugin for Dell Update', 'Microsoft Windows Application Service', 'Microsoft Teams', 'Python 3.14 Test Suite', '7-Zip 26.01 (x64)', 'TeamViewer', '2020 (3D)') { $n + ': ' + (@(Get-OwnWords $n $others) -join ', ') }
$places = @{ programs = @('C:\Program Files') }
foreach ($x in @('C:\Program Files\Example\ExampleUpdater.exe', 'Example'), @('C:\Program Files\Examples\x.exe', 'Example'), @('C:\Program Files\Maker\x.exe', 'Example'), @('C:\Users\Pat\AppData\Local\Example\x.exe', 'Example'), @('C:\Users\Example\x.exe', 'Example'),
    @('C:\Program Files\Microsoft Example\x.exe', 'Example'), @('C:\ProgramData\Microsoft\Windows Defender\Platform\x.exe', 'Platform'), @('C:\Program Files\Common Files\Microsoft Shared\Example\x.exe', 'Example'), @('C:\Program Files\Common Files\Example\x.exe', 'Example'), @('C:\Windows\explorer.exe', 'explorer')) { $x[0] + ': ' + (Test-OwnFile $x[0] $null @($x[1]) '' $places) }
$x = 'C:\Program Files\Maker\x.exe'
'by the name of what starts it: ' + (Test-OwnFile $x $null @('Example') 'Example start' $places) + '; by itself: ' + (Test-OwnFile $x @{ ProductName = 'The Example' } @('Example') '' $places) + '; no words: ' + (Test-OwnFile $x $null @() 'x' $places) + '; Microsoft: ' + (Test-OwnFile $x @{ CompanyName = 'Microsoft Corporation'; ProductName = 'Example' } @('Example') 'Example' $places)`]),
  ['Zoom Workplace (64-bit): Workplace', 'Dell SupportAssist OS Recovery Plugin for Dell Update: Recovery', 'Microsoft Windows Application Service: ', 'Microsoft Teams: ', 'Python 3.14 Test Suite: Python', '7-Zip 26.01 (x64): Zip', 'TeamViewer: TeamViewer', '2020 (3D): ',
    'C:\\Program Files\\Example\\ExampleUpdater.exe: True', 'C:\\Program Files\\Examples\\x.exe: False', 'C:\\Program Files\\Maker\\x.exe: False', 'C:\\Users\\Pat\\AppData\\Local\\Example\\x.exe: True', 'C:\\Users\\Example\\x.exe: False',
    'C:\\Program Files\\Microsoft Example\\x.exe: False', 'C:\\ProgramData\\Microsoft\\Windows Defender\\Platform\\x.exe: False', 'C:\\Program Files\\Common Files\\Microsoft Shared\\Example\\x.exe: False', 'C:\\Program Files\\Common Files\\Example\\x.exe: True', 'C:\\Windows\\explorer.exe: False',
    'by the name of what starts it: True; by itself: True; no words: False; Microsoft: False']);
});

test('what someone else wrote is only looked at on this PC\'s own drives, and never through a link; an account that signed out is not an uninstall', win, () => {
  assert.deepEqual(core([String.raw`
foreach ($x in 'My App', 'Real') { [void][IO.Directory]::CreateDirectory($dir + '\' + $x) }; foreach ($x in 'My App\my tool.exe', 'Real\x.exe') { [IO.File]::WriteAllText($dir + '\' + $x, 'x') }
[void](New-Item -ItemType Junction -Path ($dir + '\Link') -Value ($dir + '\Real'))
function Short($Text) { ("$Text").Replace($dir + '\', '') }
'folder: ' + (@($dir, ($dir + '\My App'), ($dir + '\Link'), ($dir + '\None'), ($dir + '\Real\x.exe'), '\\127.0.0.1\none\x', '\\?\C:\Windows', 'x') | ForEach-Object { Test-LocalFolder $_ }) + ' ' + (Test-LocalFolder 'C:\')
foreach ($x in 'My App.exe', 'My.exe', 'My App\my.exe', 'My App\my tool.exe.cmd', 'My App\run it.cmd') { [IO.File]::WriteAllText($dir + '\' + $x, 'x') }
$q = '"' + $dir + '\My App\my tool.exe"'; $r = $env:SystemRoot + '\System32\rundll32.exe'; $w = $env:SystemRoot + '\System32\wscript.exe'
foreach ($x in $q, ($q + ' -silent /log:C:\x'), ($dir + '\My App\my tool.exe -silent'), ($dir + '\My App\my tool.exe -in a\b'), ($dir + '\My App\my tool -silent'), ('"' + $dir + '\My App\my"'), ('"' + $dir + '\My App"'), ('"' + $dir + '\My App\none.exe"'),
    ('"' + $dir + '\My None\x.exe"'), ($dir + '\My None\x.cmd'), ($dir + '\My App\run it.cmd'), ('"' + $dir + '\My App\run it.cmd"'), ('"' + $dir + '\Real\..\Real\x.exe"'), ('"' + $dir + '\Link\x.exe"'), '"\\127.0.0.1\none\x.exe"', '"%NONE%\x.exe"', 'x.exe', '',
    ($r + ' ' + $q + ',Start'), ($r + ' ' + $dir + '\Real\x.exe,Start 1'), ($w + ' //B ' + $q + ' C:\x.exe'), ($r + ' shell32.dll,Start')) { 'file: ' + (Short (Find-StartedFile $x '')) }
'short name through a link: ' + (Get-NamedPlaces ($dir + '\Link\ANY~1\x.exe') '')
[void](New-Item -ItemType SymbolicLink -Path ($dir + '\Real\none.lnk') -Value ($dir + '\Real\x.exe') -ErrorAction SilentlyContinue)
$s = (New-Object -ComObject WScript.Shell).CreateShortcut($dir + '\Real\a.lnk'); $s.TargetPath = $dir + '\Real\x.exe'; $s.Save()
'shortcuts: ' + (@(Get-ShortcutEntries @(($dir + '\Real'), ($dir + '\Link'), $dir, $null) | ForEach-Object { $_.name }) -join ', ') + '; deep: ' + (@(Get-ShortcutEntries @($dir) -Deep | ForEach-Object { $_.name } | Select-Object -Unique) -join ', ')
$k = 'Registry::HKEY_USERS\' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value + '\Software\QacTestNone'
'gone: ' + (Test-EntryGone @{ key = $k }) + ' ' + (Test-EntryGone @{ key = 'Registry::HKEY_USERS\S-1-5-21-1-2-3-4\Software\QacTestNone' }) + ' ' + (Test-EntryGone @{ key = 'HKLM:\SOFTWARE\Microsoft' }) + ' ' + (Test-EntryGone @{ key = 'HKLM:\SOFTWARE\QacTestNone' })
'deleted: ' + (@(($dir + '\Real\x.exe'), ($dir + '\Real\none.exe'), ($dir + '\None\x.exe'), ($dir + '\Link\none.exe'), 'Q:\none.exe') | ForEach-Object { Test-FileGone $_ })
$no = New-Object Security.AccessControl.DirectorySecurity; $no.SetAccessRuleProtection($true, $false); [IO.Directory]::SetAccessControl($dir + '\My App', $no)
'may not look: ' + (Test-FileGone ($dir + '\My App\my tool.exe')); $no.SetAccessRuleProtection($false, $false); [IO.Directory]::SetAccessControl($dir + '\My App', $no)
[IO.Directory]::Delete($dir + '\Link')`]),
  ['folder: True True False False False False False False True',
    // Only the very file that is written there; never My App.exe, my.exe or another one with a similar name.
    ...['My App\\my tool.exe', 'My App\\my tool.exe', 'My App\\my tool.exe', '', '', '', '', '', '', '', '', 'My App\\run it.cmd', '', '', '', '', '', '', 'My App\\my tool.exe', 'Real\\x.exe', 'My App\\my tool.exe', ''].map((f) => 'file: ' + f),
    'short name through a link: ?', 'shortcuts: a; deep: a', 'gone: True False False True', 'deleted: False True True False False', 'may not look: False']);
  const code = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1'), 'utf8');
  assert.doesNotMatch(/\nfunction Get-ProgramStarts[\s\S]*?\n\}\r?\n/.exec(code)[0], /Get-NamedFiles|\[IO\.File\]::Exists/, 'nothing that follows a path to the network');
});

test('removed by hand: with the Recycle Bin switched off a folder is left as it is, never deleted for good', win, () => {
  // This process sees the test's key as its account's part of the registry, and there the Recycle Bin is off.
  const key = 'QacTest' + require('crypto').randomBytes(12).toString('hex');
  try {
    assert.deepEqual(core([
      "[Microsoft.Win32.Registry]::SetValue('HKEY_CURRENT_USER\\Software\\" + key + "\\Software\\Microsoft\\Windows\\CurrentVersion\\Policies\\Explorer', 'NoRecycleFiles', 1, 'DWord')",
      "Add-Type -Namespace QacTest -Name Reg -MemberDefinition '[DllImport(\"advapi32.dll\")] public static extern int RegOverridePredefKey(IntPtr key, Microsoft.Win32.SafeHandles.SafeRegistryHandle other);'",
      "$k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\\" + key + "', $true)",
      "[QacTest.Reg]::RegOverridePredefKey([IntPtr](-2147483647), $k.Handle)",
      "foreach ($f in 'Example\\a.txt', 'Example\\Sub\\b.txt') { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dir + '\\' + $f)); [IO.File]::WriteAllText($dir + '\\' + $f, 'x') }",
      "$r = Remove-ProgramByHand @($dir + '\\Example') 'HKCU:\\Software\\None' @{ programs = @($dir); links = @($dir); starts = @(); installer = 'HKCU:\\Software\\None'; services = 'HKCU:\\Software\\None'; registry = 'HKCU:\\Software\\None' }",
      "[string]$r.ok + ' ' + $r.moved + ' ' + $r.text",
      "[IO.File]::Exists($dir + '\\Example\\a.txt') -and [IO.File]::Exists($dir + '\\Example\\Sub\\b.txt')"]),
    ['0', 'False 0 The Recycle Bin on this PC cannot take its folder, so it was left as it is.', 'True']);
  } finally { spawnSync('reg.exe', ['delete', 'HKCU\\Software\\' + key, '/f'], { windowsHide: true }); }
});

test('update step: programs whose uninstaller is missing, in the list and in a dry run', win, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-gone-'));
  try {
    const winget = path.join(tmp, 'winget.txt');
    fs.writeFileSync(winget, 'Name                                   Id                    Version  Available\r\n' + '-'.repeat(80) + '\r\n' +
      'Example Gone                           Example.Gone          1.0      2.0\r\nMozilla Firefox                        Mozilla.Firefox       50.0     146.0\r\n2 upgrades available.\r\n', 'utf8');
    const apps = path.join(tmp, 'apps.json');
    const none = 'C:\\Program Files\\No Such Example Program';
    fs.writeFileSync(apps, JSON.stringify([
      { name: 'Example Gone', version: '1.0', publisher: 'Example Co', real: true, location: none, icon: none + '\\gone.exe,0', uninstall: '"' + none + '\\un.exe" /S' },
      // Outdated by the rules, but there is nothing left to update.
      { name: 'Mozilla Firefox', version: '50.0', publisher: 'Mozilla', real: true, location: none, icon: none + '\\firefox.exe', uninstall: none + '\\helper.exe' },
      { name: 'Example Hidden', version: '1.0', publisher: 'Example Co', real: true, noRemove: true, uninstall: path.join(process.env.SystemRoot, 'System32', 'where.exe') + ' /x' },
      { name: 'Example Elsewhere', version: '1.0', publisher: 'Example Co', real: true, location: tmp, icon: path.join(tmp, 'x.exe') }]), 'utf8');
    const common = ['-AppUpdatesFile', winget, '-AppsFile', apps, '-AppRoot', tmp, '-PretendWindows10'];
    const r = ps(['-ListOnly'].concat(common));
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const by = Object.fromEntries(JSON.parse(r.stdout).programs.map((p) => [p.name, [p.canRemove, p.canUpdate, p.action, p.lock, p.note]]));
    const only = 'Only its name is left in the list of programs.';
    assert.deepEqual(by, { 'Example Gone': [true, false, 'keep', '', only], 'Mozilla Firefox': [true, false, 'keep', '', only],
      'Example Hidden': [true, false, 'keep', '', 'Windows does not offer to remove it, but its uninstaller is there.'], 'Example Elsewhere': [false, false, 'keep', 'It has no uninstaller.', ''] });
    const plan = path.join(tmp, 'plan.json');
    fs.writeFileSync(plan, JSON.stringify({ programs: Object.keys(by).map((name) => ({ name, action: 'remove' })) }), 'utf8');
    const d = ps(['-DryRun', '-PlanFile', plan].concat(common));
    assert.equal(d.status, 0, d.stderr + d.stdout);
    assert.match(d.stdout, /Make a restore point[\s\S]*Remove Example Gone\s+Dry run: would take its name out of the list of programs\r?\n/, 'never before the restore point');
    assert.match(d.stdout, /Remove Example Hidden\s+Dry run: would open its uninstaller on screen \(where\.exe \/x\)/);
    assert.match(d.stdout, /Remove Example Elsewhere\s+It cannot be changed here\. It has no uninstaller\./);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('an uninstaller other people could change is never run as administrator, also not through winget or another program', win, () => {
  const got = core([
    "Set-Content -Path (Join-Path $dir 'w.cmd') -Value ('@echo x>>\"' + $dir + '\\ran.txt\"'), '@exit /b 0' -Encoding ascii",
    "$U.Winget = Join-Path $dir 'w.cmd'; Copy-Item (Join-Path $env:SystemRoot 'System32\\where.exe') (Join-Path $dir 'uninstall.exe')",
    "'windows: ' + (Test-OpenToOthers (Join-Path $env:SystemRoot 'System32\\rundll32.exe')); 'own folder: ' + (Test-OpenToOthers (Join-Path $dir 'uninstall.exe'))",
    "function Read-UninstallEntry($P) { @{ UninstallString = $script:line; QuietUninstallString = $script:quiet; InstallLocation = ''; DisplayIcon = ''; DisplayVersion = '1' } }",
    "function Invoke-Watched { throw 'it ran' }; function Wait-InstallerIdle($a, $b) {}",
    RUN,
    "$env:QAC_OPEN = $dir; [void](New-Item -ItemType Directory (Join-Path $dir 'a b')); Copy-Item (Join-Path $dir 'uninstall.exe') (Join-Path $dir 'a b\\un.exe'); 'un2.bat', 'lib.dll' | ForEach-Object { Set-Content (Join-Path $dir $_) 'x' }",
    "foreach ($x in @(('\"' + $dir + '\\uninstall.exe\" /S'), ('rundll32.exe \"' + $dir + '\\uninstall.exe\",Uninstall'), ('cmd.exe /c ' + $dir + '\\uninstall.exe'),",
    // Named in another way: a variable, other slashes, right behind a switch, spaces without quotes, inside a command, without .exe.
    "    'cmd.exe /c %QAC_OPEN%\\uninstall.exe', ('cmd.exe /c \"' + $dir.Replace('\\', '/') + '/uninstall.exe /S\"'), ('rundll32.exe -f' + $dir + '\\uninstall.exe'), ('rundll32.exe ' + $dir + '\\a b\\un.exe,Uninstall'), ('powershell.exe -Command \"& ''' + $dir + '\\uninstall.exe''\"'), ($dir + '\\uninstall /S'),",
    // winget would run its quiet command.
    "    'rundll32.exe|\"%QAC_OPEN%\\uninstall.exe\" /S',",
    // Without its folder (Windows then looks for it in others), without another ending, or not there now.
    "    'toolremover.exe /S', 'rundll32.exe|toolremover /quiet', ('cmd.exe /c \"' + $dir + '\\un2\"'), ('rundll32.exe \"' + $dir + '\\lib\",Uninstall'), ('\"' + $dir + '\\gone\\uninstall.exe\" /S'))) {",
    "  $script:line, $script:quiet = $x.Split('|'); $task = @((Get-PlanTasks @{ programs = @(@{ name = 'X'; id = 'x.y'; action = 'remove'; scope = 'machine'; key = 'k' }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]",
    "  Invoke-ProgramAction $task; $task.state + '|' + $task.detail",
    '}',
    // An update may run the old version's uninstaller too.
    "$task = @((Get-PlanTasks @{ programs = @(@{ name = 'X'; id = 'x.y'; action = 'update'; scope = 'machine'; key = 'k'; available = '2' }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]; Invoke-ProgramAction $task; $task.state + '|' + $task.detail",
    "'winget ran: ' + [IO.File]::Exists((Join-Path $dir 'ran.txt'))",
    // Windows' own programs, one that is gone from where only administrators can put it back, and winget's command, which this app starts from winget's own folder.
    "foreach ($x in 'MsiExec.exe /X{12345678-1234-1234-1234-123456789ABC}', ('\"' + $env:ProgramFiles + '\\No Such Program\\uninstall.exe\" /S'), ('\"' + $env:SystemRoot + '\\System32\\where.exe\" steam://uninstall/1'), 'winget uninstall --product-code x.y') { Test-OpenUninstaller @{ UninstallString = $x } }",
    "$U.Winget = $null; 'no winget: ' + (Test-OpenUninstaller @{ UninstallString = $x })"]);
  const no = 'failed|Anyone on this PC could change its uninstaller, so this app does not run it. Remove it in Settings > Apps.';
  assert.deepEqual(got, ['windows: False', 'own folder: True'].concat(Array(15).fill(no),
    'attention|Anyone on this PC could change its uninstaller, which an update may run, so this app does not update it. Update it from inside the program, or from its maker\'s website.',
    'winget ran: False', Array(4).fill('False'), 'no winget: True'));
});

// A made-up program without a window: it writes down where it was started and with what.
const NOTES = "Add-Type -OutputType WindowsApplication -OutputAssembly $exe -TypeDefinition 'static class P { static void Main(string[] a) { System.IO.File.WriteAllText(System.Reflection.Assembly.GetExecutingAssembly().Location + \".txt\", string.Join(\"|\", a) + \"|\" + System.Environment.CurrentDirectory); } }'";

test('an uninstaller on screen and Windows 11 setup are started directly: a program without administrator rights can change what Windows\' file types start', win, () => {
  const got = core(["$exe = Join-Path $dir 'setup.exe'", NOTES,
    "function Said { for ($i = 0; $i -lt 100 -and -not (Test-Path ($exe + '.txt')); $i++) { Start-Sleep -Milliseconds 100 }; Start-Sleep -Milliseconds 200; [IO.File]::ReadAllText($exe + '.txt').Replace($dir, 'DIR'); Remove-Item ($exe + '.txt') }",
    "function Read-UninstallEntry($P) { @{ UninstallString = '\"' + $exe + '\" /remove \"a b\"'; QuietUninstallString = ''; InstallLocation = ''; DisplayIcon = ''; DisplayVersion = '1' } }",
    'function Test-OpenToOthers($File) { $false }; function Wait-InstallerIdle($a, $b) {}; Set-Location $dir; [Environment]::CurrentDirectory = $dir',
    RUN,
    "$task = @((Get-PlanTasks @{ programs = @(@{ name = 'X'; action = 'remove'; scope = 'machine'; key = 'k' }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]",
    "Invoke-ProgramAction $task; $task.state + '|' + $task.detail; Said",
    "[Environment]::CurrentDirectory = $env:SystemRoot",
    "foreach ($skip in $true, $false) { $t = @{ kind = 'win11'; title = 'x'; state = 'running'; detail = '' }; Start-Windows11Setup $t @{ kind = 'folder'; path = $dir; label = 'x' } $skip; $t.state + '|' + $t.opened; Said }"]);
  assert.deepEqual(got, ['done|Removed', '/remove|a b|DIR', 'done|True', '/product|server|DIR', 'done|True', '|DIR']);
  const update = path.join(path.dirname(CORE), 'update');
  for (const f of [CORE].concat(fs.readdirSync(update).map((n) => path.join(update, n)))) {
    const src = fs.readFileSync(f, 'utf8');
    assert.doesNotMatch(src, /UseShellExecute = \$true|Start-Process/, f);
    assert.equal((src.match(/UseShellExecute = \$false/g) || []).length, (src.match(/\[(System\.)?Diagnostics\.Process\]::Start\(|New-Object (System\.)?Diagnostics\.Process\r?\n/g) || []).length, f + ': every start');
  }
});

test('open programs: only the program\'s own processes count, and "Close it for me" closes them', win, () => {
  const got = core([
    "$mk = { param($id, $n, $s) [pscustomobject]@{ ProcessId = $id; Name = $n; SessionId = $s; ExecutablePath = 'C:\\Apps\\EA\\' + $n } }",
    "$all = @((& $mk 11 'EADesktop.exe' 1), (& $mk 12 'EABackgroundService.exe' 0), (& $mk 13 'EACefSubProcess.exe' 1), (& $mk 14 'EALocalHostSvc.exe' 1), (& $mk 15 'Link2EA.exe' 0), (& $mk 16 'msedgewebview2.exe' 1))",
    "@(Select-AppProcesses $all 'C:\\Apps\\EA' @{ 12 = $true } | ForEach-Object { $_.Name }) -join ','",
    // A real program in its own folder, with a helper beside it.
    "$app = Join-Path $dir 'app'; [void](New-Item -ItemType Directory $app)",
    "Copy-Item (Join-Path $env:SystemRoot 'System32\\PING.EXE') (Join-Path $app 'MyApp.exe')",
    "Copy-Item (Join-Path $env:SystemRoot 'System32\\PING.EXE') (Join-Path $app 'MyAppHelper.exe')",
    "$a = Start-Process (Join-Path $app 'MyApp.exe') '-n 60 127.0.0.1' -WindowStyle Hidden -PassThru",
    "$h = Start-Process (Join-Path $app 'MyAppHelper.exe') '-n 60 127.0.0.1' -WindowStyle Hidden -PassThru",
    'function Get-ProgramFolder($E) { $app }',
    // A request left from an earlier question does nothing; the button works while it is offered.
    "$t = @{ skip = ''; canClose = $false; closeRequest = $true; detail = ''; percent = $null; newsAt = $null }",
    '$said = @()',
    'function Set-TaskProgress($Task, $Detail, $Percent) { $script:said += $Detail; if ($Task.canClose) { $Task.closeRequest = $true } }',
    "'[' + (Wait-ProgramClosed $t @{} 'My app') + ']'",
    "'{0} {1} {2} {3}' -f $a.HasExited, $h.HasExited, ($said[0] -match '^My app is running'), $said[-1]",
    'Stop-Process -Id $h.Id -Force; $h.WaitForExit(5000) | Out-Null']);
  assert.deepEqual(got, ['EADesktop.exe', '[]', 'True False True Closing My app...']);
});

// A stand-in for the Start menu, in the test's folder, and a shortcut in it. (Its program need not exist, only its folder.)
const MENU = "$env:ProgramData = $dir; $chat = $env:ProgramFiles + '\\WindowsPowerShell\\Modules'\r\n" +
  "function Add-Shortcut([string]$Name, [string]$Target, [string]$Data = $dir) { $m = $Data + '\\Microsoft\\Windows\\Start Menu\\Programs\\Chat'; [void][IO.Directory]::CreateDirectory($m)\r\n" +
  "    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($m + '\\' + $Name + '.lnk'); $s.TargetPath = $Target; $s.Save() }";

test('a program whose uninstall entry names no folder is found by its Start menu shortcut, also one of a single account', win, () => {
  const got = core([MENU,
    "function Get-ItemProperty($LiteralPath) { if ($LiteralPath -match 'ProfileList') { @{ ProfileImagePath = Join-Path $dir 'pat' } } else { [pscustomobject]@{ DisplayName = $script:name; UninstallString = 'MsiExec.exe /X{12345678-1234-1234-1234-123456789ABC}' } } }",
    // The longest name first: the shorter one leads into Windows' own folder, which is never a program's.
    "Add-Shortcut 'Chat' (Join-Path $env:SystemRoot 'System32\\chat.exe'); Add-Shortcut 'Chat App' ($chat + '\\chat.exe'); Add-Shortcut 'Notes' (($env:ProgramFiles + '\\WindowsPowerShell\\notes.exe')) (Join-Path $dir 'pat\\AppData\\Roaming')",
    "foreach ($sid in $null, 'S-1-5-21-1-2-3-1001') { foreach ($name in 'Chat App (64-bit)', 'Chat Apple', 'Notes 2') {",
    "  $key = $(if ($sid) { 'Registry::HKEY_USERS\\' + $sid } else { 'HKLM:' }) + '\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\x'",
    "  $name + ' [' + \"$(Get-ProgramFolder (Read-UninstallEntry @{ key = $key; sid = $sid }))\".Replace($env:ProgramFiles, 'PF') + ']' } }"]);
  assert.deepEqual(got, ['Chat App (64-bit) [PF\\WindowsPowerShell\\Modules]', 'Chat Apple []', 'Notes 2 []', 'Chat App (64-bit) []', 'Chat Apple []', 'Notes 2 [PF\\WindowsPowerShell]']);
});

test('open programs: left alone, tried once more, then said so; another account\'s is never closed; browsers that update beside the running copy are not waited for', win, () => {
  const got = core([
    "Set-Content -Path (Join-Path $dir 'w.cmd') -Value ('@echo x>>\"' + $dir + '\\ran.txt\"'), '@exit /b 0' -Encoding ascii",
    "$U.Winget = Join-Path $dir 'w.cmd'; $U.VersionWaitSec = 0",
    // Its folder is known from its Start menu shortcut; the last one's from its entry, directly on the drive.
    MENU, "Add-Shortcut 'Chat App' ($chat + '\\x.exe'); $where = ''",
    "function Read-UninstallEntry($P) { @{ DisplayVersion = $script:v; InstallLocation = $script:where; DisplayIcon = ''; UninstallString = 'MsiExec.exe /X{12345678-1234-1234-1234-123456789ABC}'; DisplayName = 'Chat App (64-bit)' } }",
    "function Get-ProcessUser($Id) { 'Sam' }; function Wait-InstallerIdle($a, $b) {}",
    // The two minutes have passed.
    'function Get-AwakeSeconds($Clock) { 500 }',
    'function Get-AppProcesses($Folder) { if ($Folder -eq $chat) { $script:open } }',
    'function Close-AppProcesses($Folder) { throw "closed" }',
    '$here = [Diagnostics.Process]::GetCurrentProcess().SessionId',
    RUN,
    'function Attempt([string]$Action, [string]$Name, [int]$Session) {',
    "  $script:v = '1'; $script:open = [pscustomobject]@{ ProcessId = 1; Name = $Name; SessionId = $Session }",
    "  $task = @((Get-PlanTasks @{ programs = @(@{ name = 'X'; id = 'x.y'; action = $Action; scope = 'machine'; key = 'k'; available = '2' }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]",
    '  Invoke-ProgramAction $task',
    "  $line = $task.state + '|' + $task.detail",
    "  if ($task.retry) { $task.retried = $true; $task.closeRequest = $true; Invoke-ProgramAction $task; $line += ' > ' + $task.state + '|' + $task.detail + '|' + $task.rec.result }",
    "  $line + '|ran=' + [IO.File]::Exists((Join-Path $dir 'ran.txt'))",
    '}',
    "Attempt 'update' 'x.exe' $here",
    "Attempt 'update' 'x.exe' 99",
    "Attempt 'remove' 'chrome.exe' $here",
    "Attempt 'update' 'chrome.exe' 99",
    "Remove-Item (Join-Path $dir 'ran.txt'); $chat = $env:SystemDrive + '\\System Volume Information'; $where = $chat.Replace('\\', '/') + '/'; Attempt 'update' 'x.exe' $here"]);
  const again = ' It is tried again after the other programs. > attention|';
  assert.deepEqual(got, [
    'pending|It is open.' + again + 'It is open, so it was not updated. Quit it (it may be hidden next to the clock), then try again.|failed|ran=False',
    'pending|It is open for Sam.' + again + 'It is open for Sam, so it was not updated. Ask them to close it, then try again.|failed|ran=False',
    'pending|It is open.' + again + 'It is open, so it was not removed. Quit it (it may be hidden next to the clock), then try again.|failed|ran=False',
    'attention|Its installer ran, but the version did not change. Try it again and answer anything it asks, or get the new version from its maker\'s website.|ran=True',
    'pending|It is open.' + again + 'It is open, so it was not updated. Quit it (it may be hidden next to the clock), then try again.|failed|ran=False']);
});

test('while a program waits for its second try, its line does not also tell the person to try again; an unexpected error says what to do first', win, () => {
  const got = core([RUN, '$U.RestoreOk = $true',
    "foreach ($m in $NetLostWords, $WG_MESSAGES['-1978335226'], $WG_MESSAGES['-1978335224'], 'It is open for J. Smith.') { $t = @{ kind = 'program'; state = 'running' }; $rec = @{}; [void](Request-Retry $t $rec 1 $m); $t.state + '|' + $t.detail; $rec.message -eq $m }",
    "function Invoke-ProgramAction($Task) { $Task.rec = @{}; throw (New-Object Exception 'Outer', (New-Object Exception 'Out of memory')) }",
    "$t = @{ kind = 'program'; title = 'Update X'; state = 'pending'; skip = '' }; Invoke-PlanTask $t @{}; $t.state + '|' + $t.detail; $t.rec.message -eq $t.detail"]);
  const again = ' It is tried again after the other programs.';
  assert.deepEqual(got, ['pending|This PC lost its internet connection.' + again, 'True', 'pending|Its installer reported an error.' + again, 'True', 'pending|The download failed.' + again, 'True',
    'pending|It is open for J. Smith.' + again, 'True', 'failed|Something unexpected went wrong, so it was stopped. Run the updates again. Technical details: Out of memory', 'True']);
});

test('an installer that leaves the version unchanged asks for attention with a next step, not a restart', win, () => {
  const got = core([
    "Set-Content -Path (Join-Path $dir 'w.cmd') -Value '@exit /b 0' -Encoding ascii",
    "$U.Winget = Join-Path $dir 'w.cmd'; $U.VersionWaitSec = 0",
    "function Read-UninstallEntry($P) { @{ DisplayVersion = '13.841.0.6354'; InstallLocation = ''; DisplayIcon = ''; UninstallString = '' } }",
    'function Get-InstalledPrograms { @() }',
    'function Wait-InstallerIdle($a, $b) {}',
    RUN,
    "foreach ($n in 'EA app', 'Other Tool') {",
    "  $task = @((Get-PlanTasks @{ programs = @(@{ name = $n; id = 'x.y'; action = 'update'; scope = 'machine'; key = 'k'; available = '13.841.1.6356' }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]",
    '  Invoke-ProgramAction $task',
    "  $task.state + '|' + $task.detail",
    '}']);
  assert.deepEqual(got, ['attention|EA app updates itself: open it and let it finish updating.',
    'attention|Its installer ran, but the version did not change. Try it again and answer anything it asks, or get the new version from its maker\'s website.']);
});

test('the window helper is told the folder of a program that is updated, never a whole drive or Windows\' own', win, () => {
  const got = core([
    "Set-Content -Path (Join-Path $dir 'w.cmd') -Value '@exit /b 0' -Encoding ascii",
    "$U.Winget = Join-Path $dir 'w.cmd'; $U.VersionWaitSec = 0",
    "function Read-UninstallEntry($P) { @{ DisplayVersion = '1'; InstallLocation = $script:x[0]; DisplayIcon = ''; UninstallString = $script:x[1] } }",
    'function Get-InstalledPrograms { @() }; function Get-AppProcesses($Folder) { @() }; function Wait-InstallerIdle($a, $b) {}',
    RUN,
    // A folder directly on the drive that every PC has; with other slashes; from its uninstaller; none.
    "$one = $env:SystemDrive + '\\System Volume Information'",
    "foreach ($x in @(('\"' + $one + '\\\"'), ''), @($one.Replace('\\', '/'), ''), @('D:\\', ('\"' + $env:ProgramFiles + '\\WindowsPowerShell\\Modules\\unins000.exe\"')), @(($env:SystemDrive + '\\Users\\'), 'MsiExec.exe /X{12345678-1234-1234-1234-123456789ABC}')) {",
    "  $task = @((Get-PlanTasks @{ programs = @(@{ name = 'X'; id = 'x.y'; action = 'update'; scope = 'machine'; key = 'k'; available = '2' }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]",
    '  [QacCore.Front]::End(); Invoke-ProgramAction $task',
    "  '[' + [QacCore.Front].GetField('homes', 'NonPublic,Static').GetValue($null).Replace($env:ProgramFiles.ToLowerInvariant(), 'PF').Replace($one.ToLowerInvariant(), 'ONE') + ']'",
    '}']);
  assert.deepEqual(got, ['[ONE\\|]', '[ONE\\|]', '[PF\\windowspowershell\\modules\\|]', '[]']);
});

test('winget says there is nothing to install: up to date only when it is; an installer\'s own error is said as one', win, () => {
  const got = core([
    "$U.Winget = Join-Path $dir 'w.cmd'",
    "function Read-UninstallEntry($P) { @{ DisplayVersion = $script:v; InstallLocation = ''; DisplayIcon = ''; UninstallString = '' } }",
    'function Wait-InstallerIdle($a, $b) {}',
    RUN,
    "foreach ($x in @(@('1.0', '-1978335189'), @('2.0', '-1978335189'), @('1.0', '-1978335090'), @('1.0', '-1978335226'))) {",
    "  $script:v = $x[0]; Set-Content -Path $U.Winget -Value ('@exit /b ' + $x[1]) -Encoding ascii",
    "  $task = @((Get-PlanTasks @{ programs = @(@{ name = 'X'; id = 'x.y'; action = 'update'; scope = 'machine'; key = 'k'; version = '1.0'; available = '2.0' }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]",
    '  $task.retried = $true; Invoke-ProgramAction $task',
    "  $task.state + '|' + $task.detail + '|' + $task.noop + '|' + $task.rec.result",
    '}']);
  const not = 'It cannot be updated from here. Update it from inside the program, or from its maker\'s website.';
  assert.deepEqual(got, ['attention|' + not + '|False|failed', 'done|Already up to date|True|not-needed', 'attention|' + not + '|False|failed',
    'failed|Its installer reported an error. Restart the PC and try again, or update it from its maker\'s website.|False|failed']);
});

test('winget and several accounts: an update goes to the copy winget looked at; another account\'s programs are marked as not checked', win, () => {
  const got = core([
    "$U.MySid = 'S-1-5-21-1'; $U.SignedIn = @{ 'S-1-5-21-1' = $true; 'S-1-5-21-2' = $true }",
    "function A($name, $version, $sid) { @{ name = $name; version = $version; publisher = 'P'; scope = $(if ($sid) { 'user' } else { 'machine' }); sid = $sid; owner = $sid; canRemove = $true } }",
    "$apps = @((A 'Discord' '1.0.9200' 'S-1-5-21-2'), (A 'Discord' '1.0.9000' 'S-1-5-21-1'), (A 'Tool' '1.0' 'S-1-5-21-1'), (A 'Tool' '2.0' $null), (A 'Long Name Editor' '5' 'S-1-5-21-2'), (A 'Long Name Editor' '5' $null), (A 'Notes' '1' 'S-1-5-21-2'))",
    "$upd = @(@{ name = 'Discord'; id = 'D.D'; version = '1.0.9000'; available = '1.0.9300' }, @{ name = 'Tool'; id = 'T.T'; version = '2.0'; available = '3.0' }, @{ name = 'Long Name E...'; id = 'L.L'; version = '5'; available = '6' })",
    "foreach ($r in (Get-Choices $apps $upd (Get-ProgramReview $apps))) { '{0}|{1}|{2}|{3}|{4}|{5}' -f $r.name, $r.version, $r.sid, $r.action, $r.available, $r.unchecked }"]);
  assert.deepEqual(got.sort(), ['Discord|1.0.9000|S-1-5-21-1|update|1.0.9300|False', 'Discord|1.0.9200|S-1-5-21-2|keep||True', 'Long Name Editor|5|S-1-5-21-2|keep||True',
    'Long Name Editor|5||update|6|False', 'Notes|1|S-1-5-21-2|keep||True', 'Tool|1.0|S-1-5-21-1|keep||False', 'Tool|2.0||update|3.0|False']);
});

test('App Installer, which is winget itself, is updated last, and winget is found again when its folder changed', win, () => {
  const got = core([RUN, '$U.RestoreOk = $true; $U.Refreshed = $true',
    "$plan = @{ programs = @(@{ name = 'App Installer'; id = 'Microsoft.AppInstaller'; action = 'update' }, @{ name = 'Chrome'; id = 'Google.Chrome'; action = 'update' }, @{ name = 'VLC'; id = 'VideoLAN.VLC'; action = 'update' }) }",
    '$tasks = Get-PlanTasks $plan @{}',
    "($tasks | ForEach-Object { $_.title }) -join ', '",
    "function Find-Winget { 'C:\\New\\winget.exe' }",
    "function Invoke-ProgramAction($Task) { Set-Task $Task 'done' $U.Winget }",
    "$U.Winget = Join-Path $dir 'gone\\winget.exe'; Invoke-PlanTask $tasks[1] @{}; $tasks[1].detail",
    "Set-Content (Join-Path $dir 'here.cmd') ''; $U.Winget = Join-Path $dir 'here.cmd'; Invoke-PlanTask $tasks[2] @{}; $tasks[2].detail -eq $U.Winget"]);
  assert.deepEqual(got, ['Make a restore point, Update Chrome, Update VLC, Update App Installer', 'C:\\New\\winget.exe', 'True']);
});

test('Windows 11: the same answer as the app\'s engine, and an unsupported PC is labelled', win, () => {
  const E = require('../apps/core/app/engine.js');
  const cases = [['Intel(R) Core(TM) i7-7700HQ CPU @ 2.80GHz', true, '2.0', 16, 500, false],
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 8, 250, false], ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', false, '', 8, 250, false],
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '1.2', 8, 250, false], ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 2, 32, true],
    ['AMD Ryzen 5 1600 Six-Core Processor', true, '2.0', 16, 500, false], ['AMD Ryzen 7 5800X', true, '2.0', 16, 500, false],
    ['Intel(R) Xeon(R) CPU E5-1650', true, '2.0', 16, 500, false], ['Intel(R) Core(TM)2 Duo CPU E8400', true, '2.0', 8, 500, false],
    // Celerons and Pentiums that Windows 11 supports; Windows' own answers, one for each release: the newest release counts.
    ['Intel(R) Celeron(R) CPU 4205U @ 1.80GHz', true, '2.0', 4, 128, false, 'GE25H2=Green'], ['Intel(R) Pentium(R) CPU 5405U @ 2.30GHz', true, '2.0', 8, 128, false, 'GE25H2=Green'],
    ['Intel(R) Celeron(R) CPU 4205U @ 1.80GHz', true, '2.0', 4, 128, false],
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 8, 250, false, 'NI23H2=Red:CpuFms', 'GE25H2=Green'], ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 8, 250, false, 'NI23H2=Green', 'GE25H2=Red:Memory'],
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 8, 250, false, 'UNV=Red:CpuFms', 'GE25H2=Green'],
    // One from before the security chip (TPM) was turned on; and one that is still so.
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 8, 250, false, 'NI23H2=Red:TpmVersion'], ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '1.2', 8, 250, false, 'NI23H2=Red:TpmVersion'],
    // The same for Secure Boot, off and on now.
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 8, 250, false, 'NI23H2=Red:UefiSecureBoot'], ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 8, 250, 'secure', 'NI23H2=Red:UefiSecureBoot'],
    // No security chip found: turned off on a processor Windows 11 supports, unless Windows says otherwise.
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', false, '', 8, 250, false, 'NI23H2=Red:TpmVersion'], ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', false, '', 8, 250, false, 'GE25H2=Red:Tpm,CpuFms'],
    ['Intel(R) Core(TM) i7-7700HQ CPU @ 2.80GHz', false, '', 16, 500, false]];
  const parts = (x) => x.split(/[=:]/).concat('None');
  // The verdict, then the reasons.
  const said = (e) => [e.verdict].concat(e.blockers, e.fixable).join('; ');
  const want = cases.map(([cpu, present, version, ramGB, diskSizeGB, boot, ...own]) => said(E.win11Eligibility({
    win11: { indicators: own.map(parts).map(([key, upgEx, redReason]) => ({ key, upgEx, redReason })) }, security: { tpm: { present, version }, secureBoot: boot === 'secure' }, device: { cpu, ramGB, firmwareMode: boot === true ? 'Legacy BIOS' : 'UEFI' }, storage: { system: { diskSizeGB } } })));
  const ask = ([cpu, present, version, ram, disk, boot, ...own]) => "$e = Get-Win11Eligibility '" + cpu + "' $" + present + " '" + version + "' " + ram + ' ' + disk + ' $' + (boot === true) +
    ' @(' + own.map(parts).map(([key, upgEx, red]) => "@{ key = '" + key + "'; upgEx = '" + upgEx + "'; redReason = '" + red + "' }").join(', ') + ') $' + (boot === 'secure') + "; (@($e.verdict) + $e.reasons) -join '; '";
  const answers = core(cases.map(ask)), got = answers.map((x) => x.split(';')[0]);
  assert.deepEqual(answers, want);
  assert.equal(answers.filter((x) => x === 'no; no TPM 2.0 security chip found (it may be turned off in the startup settings)').length, 2);
  assert.equal(got[0], 'no', 'the 7th-generation laptop');
  assert.deepEqual(got.slice(9), ['yes', 'yes', 'unknown', 'yes', 'no', 'no', 'yes', 'no', 'fixable', 'yes', 'no', 'no', 'no']);
  // The finer points of Microsoft's list of processors, a drive sold as 64 GB, and Windows' own "ready" before both.
  const good = ['Intel(R) Core(TM) i7-7820X CPU @ 3.60GHz', 'Intel(R) Core(TM) i9-7900X CPU @ 3.30GHz', 'AMD Ryzen 7 2700X Eight-Core Processor', 'Snapdragon (TM) 850 @ 2.96 GHz'];
  const bad = ['Intel(R) Core(TM) i7-7700K CPU @ 4.20GHz', 'AMD Ryzen 5 2400G with Radeon Vega Graphics', 'AMD Ryzen 5 2500U with Radeon Vega Mobile Gfx', 'AMD Ryzen 7 2800H with Radeon Vega Mobile Gfx', 'Snapdragon (TM) 835 @ 2.21 GHz'];
  const finer = [].concat(good, bad).map((cpu) => [cpu, true, '2.0', 8, 250, false]).concat([[good[2], true, '2.0', 8, 57.6, false], [good[2], true, '2.0', 8, 50, false],
    [good[2], true, '2.0', 8, 50, false, 'GE25H2=Green'], ['AMD Ryzen 5 1600 Six-Core Processor', true, '2.0', 8, 250, false, 'GE25H2=Green']]);
  assert.deepEqual(core(finer.map(ask)).map((x) => x.split(';')[0]), [].concat(good.map(() => 'yes'), bad.map(() => 'no'), 'yes', 'no', 'yes', 'yes'));
  const titles = core(["foreach ($v in 'no', 'yes') { @((Get-PlanTasks @{ win11 = $true; programs = @() } @{ windows10 = $true; win11 = @{ label = 'x' }; win11Verdict = $v }) | Where-Object { $_.kind -ne 'restore' })[0].title }"]);
  assert.deepEqual(titles, ['Start the upgrade to Windows 11 (not officially supported on this PC, but it will be installed)', 'Start the upgrade to Windows 11']);
});

test('HP\'s update tool is installed where only administrators can change it, the place the driver step looks', win, () => {
  const got = core(["$exe = Join-Path $dir 'winget.exe'", NOTES,
    "$env:ProgramFiles = Join-Path $dir 'Program Files'; [Environment]::SetEnvironmentVariable('ProgramFiles(x86)', $env:ProgramFiles); $U.Winget = $exe; function Add-WingetLogs($a) {}",
    "$t = @{ detail = ''; percent = $null }; Install-HpImageAssistant $t; [IO.File]::ReadAllText($exe + '.txt').Replace($dir, 'DIR').Split('|')[0..12]; $t.detail; Remove-Item ($exe + '.txt')",
    "$tool = Join-Path $env:ProgramFiles 'HP\\HP Image Assistant'; [void][IO.Directory]::CreateDirectory($tool); Set-Content (Join-Path $tool 'HPImageAssistant.exe') ''",
    "Install-HpImageAssistant $t; 'again: ' + [IO.File]::Exists($exe + '.txt')"]);
  assert.deepEqual(got, ['install', '--id', 'HP.ImageAssistant', '--exact', '--source', 'winget', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity',
    '--override', '/s /e /f "DIR\\Program Files\\HP\\HP Image Assistant"', process.cwd(), 'Installing HP Image Assistant from HP.', 'again: False']);
  assert.ok(fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'update', 'vendor_driver_update.ps1'), 'utf8').includes("'HP\\HP Image Assistant\\HPImageAssistant.exe'"));
});

test('Windows 11 setup, which restarts the PC, is not started while a firmware update may still be finishing, also not by the next run', win, () => {
  const got = core([RUN, '$U.RestoreOk = $true',
    "function Start-Windows11Setup($Task) { Set-Task $Task 'done' 'started' }",
    "foreach ($hold in $true, $false) { $U.PowerHold = $hold; $t = @{ kind = 'win11'; title = 'Start the upgrade'; state = 'pending'; skip = '' }; Invoke-PlanTask $t @{}; $t.state + '|' + $t.detail }",
    "($U.Run.steps | ForEach-Object { $_.key + '=' + $_.state }) -join ','",
    // The next run: how many minutes ago the one before ended, and Windows started.
    "$U.SignedIn = @{}; function Remove-StaleTasks {}; function New-VerifiedRestorePoint($D) { @{ ok = $true; message = 'Made'; help = '' } }",
    "function Get-CimInstance { @{ LastBootUpTime = (Get-Date).AddMinutes(-$script:up) } }",
    "foreach ($x in @(10, 300), @(70, 300), @(10, 5)) {",
    "  $up = $x[1]; Write-SavedRuns @(@{ id = 'before'; finishedAt = (Format-Stamp ([DateTime]::UtcNow.AddMinutes(-$x[0])) 'yyyy-MM-ddTHH:mm:ssZ'); steps = @(@{ key = 'drivers'; state = 'attention'; message = 'Firmware update status is uncertain. Do not restart or turn off this PC. The update tool is still working.' }) })",
    "  $facts = @{ windows10 = $true; win11 = @{ label = 'x' } }; $tasks = Get-PlanTasks @{ win11 = $true } $facts; $sync = @{}; [void](Invoke-Plan $tasks $facts $sync); $tasks[1].state + ' ' + $sync.powerHold",
    '}']);
  assert.deepEqual(got, ['attention|Not started: a firmware update may still be finishing. Leave this PC on for at least an hour, restart it, then start the upgrade again.', 'done|Started', 'win11=attention',
    'attention True', 'done False', 'done False']);
});

test('a network that blocks the first address is not called offline; a public network\'s sign-in page is', win, () => {
  const page = path.join(netDir, 'signin.txt');
  fs.writeFileSync(page, '<html>Sign in to use this Wi-Fi</html>');
  const got = core([].concat(...[[OFFLINE, ONLINE], [OFFLINE, OFFLINE], [fileUrl(page)], [fileUrl(page), ONLINE]].map((u) => ["$env:QAC_NET_URL = '" + u.join('|') + "'; Test-Internet"])));
  assert.deepEqual(got, ['True', 'False', 'False', 'True']);
  const src = fs.readFileSync(CORE, 'utf8');
  assert.match(src, /\$urls = @\('http:\/\/www\.msftconnecttest\.com\/connecttest\.txt', 'https:\/\/www\.microsoft\.com\/'\)/);
});

test('gone on anyway, on a network that blocks only the check: what fails keeps its own reason, is not tried again for nothing, and still asks for a restart', win, () => {
  const OFFICE = 'Office did not start its update within 15 minutes. Close all Office apps (including Outlook), then run the updates again.';
  const got = core([RUN, "$env:QAC_NET_URL = '" + OFFLINE + "'; $U.NetAnyway = $true",
    "$U.ScriptDir = $dir; [void][IO.Directory]::CreateDirectory(\"$dir\\update\")",
    // (A connection error that a step names is still said to be one.)
    "foreach ($m in '" + OFFICE + "', 'The download failed (0x80072EE7).') {",
    "  Set-Content \"$dir\\update\\step.ps1\" (\"Write-Output '@@QAC_CORE_STEP@@\" + (ConvertTo-Json -Compress @{ state = 'attention'; message = $m }) + \"'\")",
    "  $t = @{ kind = 'office' }; Invoke-QacCoreScript $t 'office' 'step.ps1' ''; $t.state + '|' + $t.detail + '|' + $U.Run.steps[-1].message",
    '}',
    "$U.Winget = Join-Path $dir 'w.cmd'",
    "function Read-UninstallEntry($P) { @{ DisplayVersion = '1.0'; InstallLocation = ''; DisplayIcon = ''; UninstallString = '' } }",
    'function Wait-InstallerIdle($a, $b) {}',
    "foreach ($code in '-1978335215', '-1978334966') {",
    "  Set-Content -Path $U.Winget -Value ('@exit /b ' + $code) -Encoding ascii",
    "  $task = @((Get-PlanTasks @{ programs = @(@{ name = 'X'; id = 'x.y'; action = 'update'; scope = 'machine'; key = 'k'; version = '1.0'; available = '2.0' }) } @{}) | Where-Object { $_.kind -ne 'restore' })[0]",
    "  Invoke-ProgramAction $task; $task.state + '|' + $task.detail + '|' + $task.retry + '|' + $U.Run.restartNeeded",
    '}']);
  assert.deepEqual(got, ['attention|' + OFFICE + '|' + OFFICE, 'attention|' + LOST + '|' + LOST,
    'failed|The download was not the one expected, so it was not run. Get it from its maker\'s website, or try again in a few days.|False|False',
    'failed|Windows needs a restart first. Restart, then try again.|False|True']);
});

test('Guard & Guide does not list itself among the programs', win, () => {
  const key = fs.readFileSync(path.join(ROOT, 'apps', 'install', 'QacInstallCommon.ps1'), 'utf8').match(/Uninstall\\(QAC\w+)/)[1];
  const got = core([
    "function Get-UninstallRoots { @{ path = 'X:\\list'; sid = $null; scope = 'machine' } }",
    'function Test-Path { $true }',
    "function Get-ChildItem { foreach ($n in '" + key + "', 'Other') { [pscustomobject]@{ PSPath = $n; PSChildName = $n } } }",
    "function Get-ItemProperty($LiteralPath) { [pscustomobject]@{ DisplayName = 'Program ' + $LiteralPath; DisplayVersion = '1'; Publisher = 'P'; UninstallString = 'x.exe'; QuietUninstallString = ''; SystemComponent = 0; ParentKeyName = ''; ReleaseType = ''; NoRemove = 0 } }",
    'foreach ($p in Get-InstalledPrograms) { $p.name }']);
  assert.deepEqual(got, ['Program Other']);
});

test('updates of other programs are not listed as programs, except from one account\'s own list: winget counts them, and that account can write there what it likes', win, () => {
  const got = core([
    "function Get-UninstallRoots { @{ path = 'X:\\list'; sid = $null; scope = 'machine' }; @{ path = 'X:\\list'; sid = 'S-1-5-21-1'; scope = 'user' } }",
    "function Test-Path { $true }; function Get-AccountName($Sid) { 'Pat' }",
    "function Get-ChildItem { foreach ($n in 'Tool', 'Part', 'Fix', 'Hidden', 'QACComputerUpdater') { [pscustomobject]@{ PSPath = $n; PSChildName = $n } } }",
    "function Get-ItemProperty($LiteralPath) { [pscustomobject]@{ DisplayName = $LiteralPath; ParentKeyName = $(if ($LiteralPath -eq 'Part') { 'Tool' }); ReleaseType = $(if ($LiteralPath -eq 'Fix') { 'Hotfix' }); SystemComponent = [int]($LiteralPath -eq 'Hidden') } }",
    "foreach ($p in Get-InstalledPrograms) { $p.name + ' ' + $p.owner }"]);
  assert.deepEqual(got.map((l) => l.trim()).sort(), ['Fix Pat', 'Part Pat', 'QACComputerUpdater Pat', 'Tool', 'Tool Pat']);
});

// Reading a whole registry key fails when one number in it has the wrong size (regedit: "invalid DWORD value").
test('a damaged number in one program\'s entry loses neither the list of programs nor that program\'s own uninstaller', win, () => {
  const got = core([
    "$entries = [ordered]@{ First = @{ DisplayName = 'First App'; UninstallString = 'a.exe' }; Damaged = @{ DisplayName = 'Damaged App'; UninstallString = 'b.exe'; EstimatedSize = [long]5; 'Inno Setup: App Path' = 'x' }; Last = @{ DisplayName = 'Last App'; UninstallString = 'c.exe'; 'Inno Setup: App Path' = 'x' } }",
    "function Get-UninstallRoots { @{ path = 'HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall'; sid = $null; scope = 'machine' } }",
    'function Test-Path { $true }',
    'function Key($Name) { $k = [pscustomobject]@{ PSPath = $Name; PSChildName = $Name; Values = $entries[$Name] }',
    '  $k | Add-Member ScriptMethod GetValueNames { @($this.Values.Keys) }; $k | Add-Member ScriptMethod GetValue { param($Name) $this.Values[$Name] } -PassThru }',
    'function Get-ChildItem { foreach ($n in $entries.Keys) { Key $n } }',
    "function Get-Item($LiteralPath) { $n = $LiteralPath.Split('\\')[-1]; if (-not $entries[$n]) { throw 'gone' }; Key $n }",
    "function Get-ItemProperty($LiteralPath) { $n = $LiteralPath.Split('\\')[-1]; if ($n -eq 'Damaged' -or -not $entries[$n]) { throw (New-Object InvalidCastException 'Specified cast is not valid.') }; [pscustomobject]$entries[$n] }",
    "foreach ($p in Get-InstalledPrograms) { $e = Read-UninstallEntry $p; $p.name + '|' + $e.UninstallString + '|' + $e.Inno }",
    "$entries.Remove('Damaged'); 'gone: ' + ($null -eq (Read-UninstallEntry @{ key = 'HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Damaged' }))"]);
  assert.deepEqual(got, ['Damaged App|b.exe|True', 'First App|a.exe|False', 'Last App|c.exe|True', 'gone: True']);
});

test('the internet check does not hold up the window while an address is looked up', win, () => {
  const got = core(["$env:QAC_NET_URL = 'http://no-such-host.invalid/'",
    '$w = [Diagnostics.Stopwatch]::StartNew(); $c = Start-NetCheck; $ms = $w.ElapsedMilliseconds',
    "'started at once: ' + ($ms -lt 1500)",
    'while ($null -eq ($ok = Get-NetCheck $c)) { Start-Sleep -Milliseconds 100 }',
    "'online: ' + $ok; 'in time: ' + ($w.Elapsed.TotalSeconds -lt 12)"]);
  assert.deepEqual(got, ['started at once: True', 'online: False', 'in time: True']);
});

test('Windows 11 setup opened: the window says it is still running, not "All done"', win, () => {
  const [plain, server] = core(['Get-Win11OpenText $false', 'Get-Win11OpenText $true']);
  assert.match(plain, /^Windows 11 setup is open in its own window\. Follow it to the end/);
  assert.doesNotMatch(plain, /Server/);
  assert.match(server, /called Windows Server Setup: this is normal here, and it installs Windows 11/, 'the unsupported route names the window it opens');
  const ui = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1'), 'utf8');
  assert.match(ui, /\$state -eq 'done' -and \$t\.opened\) \{ \$state = 'opened' \}/, 'its row is not shown as finished');
  assert.match(ui, /WorkTitle\.Text = 'Windows 11 setup is still running'/);
  const start = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1'), 'utf8');
  assert.match(start, /\$Task\.opened = \$true/, 'set only once setup.exe has really been started');
});

test('no console window: a console program run as another account goes through a hidden start', win, () => {
  const got = core([
    "Test-ConsoleExe (Join-Path $env:SystemRoot 'System32\\cmd.exe')",
    "Test-ConsoleExe (Join-Path $env:SystemRoot 'System32\\notepad.exe')",
    "$h = Get-HiddenCommand (Join-Path $env:SystemRoot 'System32\\cmd.exe') '/c exit 7'",
    "$p = Start-Process $h.exe $h.args -PassThru -Wait; $p.ExitCode",
    'Remove-Item $h.dir -Recurse -Force']);
  assert.deepEqual(got, ['True', 'False', '7']);
});

// The QAC app turns its look on (Set-QacTheme 'qac'); with no theme the screens keep their plain look.
test('update window look: plain with no theme; the QAC theme reshapes it and it still parses', { skip: !onWindows && 'Windows only', timeout: 120000 }, () => {
  const body = [
    "$ErrorActionPreference = 'Stop'",
    ". '" + path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1') + "'",
    '$plain = Get-UpdateWindowXaml',
    '$same = ($plain -ceq $script:WindowXaml) -and -not (Test-QacLook) -and ((Get-QacThemeColor \'#2563EB\') -eq \'#2563EB\')',
    // The theme alone is not the QAC look: its pages' parts must be there too.
    "Set-QacTheme 'qac'",
    '$noParts = -not (Test-QacLook)',
    ". '" + path.join(ROOT, 'apps', 'windows', 'QacPages.ps1') + "'",
    '$q = Get-UpdateWindowXaml',
    '$w = [Windows.Markup.XamlReader]::Parse($q)',
    "$names = @('HeadBar', 'HeadTitle', 'FootBar', 'HeroCard', 'HeroActions', 'ProgressCard', 'ProgTitle', 'ProgNow', 'TaskList', 'BtnMain') | Where-Object { $null -eq $w.FindName($_) }",
    "Set-QacTheme ''",
    '$back = (Get-UpdateWindowXaml) -ceq $script:WindowXaml',
    "[Console]::Out.WriteLine((ConvertTo-Json -Compress @{ same = $same; noParts = $noParts; missing = @($names); blue = $q.Contains('#2563EB'); teal = $q.Contains('#0F766E'); back = $back }))",
  ].join('\r\n');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-look-'));
  try {
    fs.writeFileSync(path.join(dir, 'run.ps1'), body, 'utf8');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(dir, 'run.ps1')], { encoding: 'utf8', timeout: 100000 });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.equal(r.stderr.trim(), '', r.stderr);
    const j = JSON.parse(r.stdout.trim().split(/\r?\n/).pop());
    assert.equal(j.same, true, 'with no theme the window\'s XAML and colours are untouched');
    assert.equal(j.noParts, true, 'the theme without the QAC page parts does not reshape the window');
    assert.deepEqual(j.missing, [], 'the QAC look has its parts');
    assert.equal(j.blue, false, 'no plain blue left in the QAC look');
    assert.equal(j.teal, true, 'the QAC teal is used');
    assert.equal(j.back, true, 'turning the theme off gives the plain window back');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

// ---- embedded mode: the update UI inside another WPF window (Guard & Guide) ----
// Words and phrases of the old tool that no screen may show (written in pieces, so this file does not name it).
const OLD_UI_WORDS = ['ow' + 'ner', 'k' + 'it', 'sti' + 'ck', 'u' + 'sb', 'techni' + 'cian'].join('|');
const OLD_UI_PHRASES = ['AF' + 'TER', 'Start Chec' + 'k-Up'].join('|');
// What the screens do beyond the usual flow, in the app's look, on made-up programs of two signed-in
// accounts (Pat runs the app; Sam is signed in too).
const EMBED_RULES = String.raw`
    $U = $global:QacCoreUpd
    $U.SignedIn = @{ $U.MySid = $true; 'S-1-5-21-0-0-0-1001' = $true }
    function App($Name, $Owner) { @{ name = $Name; version = '1.0'; publisher = 'P'; scope = $(if ($Owner) { 'user' } else { 'machine' }); sid = $(if ($Owner -eq 'Pat') { $U.MySid } elseif ($Owner) { 'S-1-5-21-0-0-0-1001' } else { $null }); owner = $Owner; canRemove = $true } }
    function Rows($Apps, $Updates) { Get-Choices $Apps @($Updates | ForEach-Object { @{ name = $_; id = ($_ + '.' + $_); version = '1.0'; available = '2.0' } }) (Get-ProgramReview $Apps) }
    # Each text as it is read (a line in parts, bold and not, is one line).
    function Lines($El) {
        if ($El -is [Windows.Controls.TextBlock]) { return (@($El.Inlines | ForEach-Object { $_.Text }) -join '') }
        if ($El -is [Windows.DependencyObject]) { foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($El)) { Lines $c } }
    }
    function Texts($El) { return ((@(Lines $El) | Where-Object { $_ }) -join ' / ') }
    function Pick($Name, $Owner) { @($S.rows | Where-Object { $_.data.name -eq $Name -and "$($_.data.owner)" -eq "$Owner" })[0] }
    function MenuClick($Menu, [int]$N = 0) { $i = $Menu.Items[$N]; $i.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.MenuItem]::ClickEvent))) }
    $two = @((App 'Discord' 'Pat'), (App 'Discord' 'Sam'), (App 'Git' ''))

    # Nothing to suggest: only what was looked at is called up to date.
    $S.filter = 'updates'
    Set-ProgramRows (Rows @((App 'Git' '')) @())
    Check 'all looked at: up to date' ($S.EmptyTitle.Text -eq 'Everything is up to date' -and $S.EmptyText.Text -eq 'winget found no newer versions of the programs on this PC.') $S.EmptyText.Text
    $S.unknown = 2
    Set-ProgramRows (Rows $two @())
    Check 'some not looked at: said so, never up to date' ($S.EmptyTitle.Text -eq 'No updates found' -and $S.EmptyText.Text -eq 'winget found no newer versions of the programs on this PC. 2 programs could not be checked. 1 program of another account was not checked.') $S.EmptyText.Text
    $S.filter = 'suggested'; Update-Filter
    Check 'suggested: the same' ($S.EmptyText.Text -like 'No updates were found and nothing looks out of place. 2 programs*') $S.EmptyText.Text
    Check 'another account''s row says so' ((Pick 'Discord' 'Sam').info.Text -eq 'Installed for Sam only, and not checked for updates.' -and (Pick 'Discord' 'Pat').info.Text -eq '') (Pick 'Discord' 'Sam').info.Text
    $S.unknown = 0

    # A program whose uninstaller is missing: its row says what Remove does, whatever else is said about it.
    $r = Rows @((App 'CCleaner' '')) @(); $r[0].note = 'It has no uninstaller, so Remove moves its folder to the Recycle Bin.'
    Set-ProgramRows $r
    $row = Pick 'CCleaner' ''; $tip = "$($row.info.Parent.Parent.ToolTip)"
    Check 'what Remove does without an uninstaller' ($row.info.Text -eq $r[0].note -and $tip.Contains($r[0].note) -and $r[0].why -and $tip.Contains($r[0].why) -and $row.data.action -eq 'keep') ($row.info.Text + ' / ' + $tip)
    Set-ProgramRows (Rows $two @())

    # A choice is kept for that one program when the list is looked up again.
    $sam = Pick 'Discord' 'Sam'; $sam.data.action = 'remove'; $sam.touched = $true
    $git = Pick 'Git' ''; $git.data.action = 'update'; $git.touched = $true
    Set-ProgramRows (Rows $two @())
    Check 'choices kept by program and account' ((Pick 'Discord' 'Sam').data.action -eq 'remove' -and (Pick 'Discord' 'Pat').data.action -eq 'keep' -and (Pick 'Git' '').data.action -eq 'keep') (($S.rows | ForEach-Object { $_.data.owner + ':' + $_.data.action }) -join ',')

    # While programs are looked up, Start waits, whatever is clicked.
    $S.refresh = @{}
    Click $S.sys.windows.switch; Update-Summary
    $off = -not $S.BtnMain.IsEnabled
    $S.BtnMain.IsEnabled = $false; $S.sys.windows.switch.IsChecked = $false; $S.sys.windows.switch.IsChecked = $true
    Check 'Start waits for the list' (-not $S.BtnMain.IsEnabled)
    $S.refresh = $null; Update-Summary
    Check 'and works after it' $S.BtnMain.IsEnabled

    # A screen reader says what each switch, tab, box and button is for.
    function Heard($El) { [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($El).GetName() }
    function Controls($El) { foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($El)) { if ($c -is [Windows.Controls.Primitives.ButtonBase] -or $c -is [Windows.Controls.TextBox]) { $c } elseif ($c -is [Windows.DependencyObject]) { Controls $c } } }
    $names = @(Controls $S.win | ForEach-Object { Heard $_ })
    $without = @('Windows updates', 'Include drivers', 'Microsoft Office', 'Dell drivers and BIOS', 'Updates, 0', 'All programs, 3', 'Search programs', 'Remove Discord', 'Keep Git', 'More for Git' | Where-Object { $names -notcontains $_ })
    Check 'a screen reader says what each control is for' ($names -notcontains '' -and -not $without.Count) (($without -join ', ') + ' not in: ' + ($names -join ', '))

    # A question has the keyboard, first on the button that changes nothing; Tab stays in it, a screen
    # reader says all of it, and Esc is its "No" or its only button. Then the keyboard goes back.
    function Key($K) { $a = New-Object Windows.Input.KeyEventArgs ([Windows.Input.Keyboard]::PrimaryDevice, [Windows.PresentationSource]::FromVisual($w), 0, [Windows.Input.Key]$K); $a.RoutedEvent = [Windows.Input.Keyboard]::PreviewKeyDownEvent; [Windows.Input.Keyboard]::FocusedElement.RaiseEvent($a) }
    function HasKeyboard($El) { [object]::ReferenceEquals([Windows.Input.Keyboard]::FocusedElement, $El) }
    $risk = $S.sys.win11.switch; $risk.IsEnabled = $true; [void]$risk.Focus(); $risk.IsChecked = $true
    Show-Dialog 'Sure?' @('One.', (New-ConfirmLine '#667085' 'Two.' 'Three.')) 'Turn it on' 'Go back' 'win11risk'
    Check 'the question has the keyboard, on its No' (HasKeyboard $S.DlgNo) "$([Windows.Input.Keyboard]::FocusedElement)"
    Check 'the button with the keyboard shows it' ($S.DlgNo.FocusVisualStyle -and $S.DlgYes.FocusVisualStyle)
    Check 'a screen reader says the question' ([Windows.Automation.AutomationProperties]::GetHelpText($S.DlgNo) -eq ('Sure?' + [char]10 + 'One.' + [char]10 + 'Two. Three.')) ([Windows.Automation.AutomationProperties]::GetHelpText($S.DlgNo) -replace '\s+', ' ')
    $in = @(1..5 | ForEach-Object { [void][Windows.Input.Keyboard]::FocusedElement.MoveFocus((New-Object Windows.Input.TraversalRequest([Windows.Input.FocusNavigationDirection]::Next))); $S.Overlay.IsKeyboardFocusWithin })
    Check 'Tab stays in the question' ($in -notcontains $false) ($in -join ',')
    Show-StartDialog
    Check 'a question that is open is not replaced by another' ($S.DlgTitle.Text -eq 'Sure?') $S.DlgTitle.Text
    $cc.Visibility = 'Collapsed'; Pump 0.2; $cc.Visibility = 'Visible'
    Check 'back from another page, the question has the keyboard again' (WaitFor { HasKeyboard $S.DlgNo } 5) "$([Windows.Input.Keyboard]::FocusedElement)"
    Key 'Escape'
    Check 'Esc is No, and the keyboard goes back' ($S.Overlay.Visibility -eq 'Collapsed' -and -not $risk.IsChecked -and (HasKeyboard $risk)) "$([Windows.Input.Keyboard]::FocusedElement)"
    $risk.IsEnabled = $false; Update-Summary
    # A long one shows its whole title and, while there is room, all its words; in a low window the keys
    # scroll them, and its buttons stay in sight.
    Show-Dialog ('Close ' + ('a program with a long name ' * 3) + '?') @(1..10 | ForEach-Object { 'Line ' + $_ + ': words that take the whole width of the question, and then one more line of it after that.' }) 'Yes' 'Go back' 'x'
    Pump 0.1; $sv = $S.DlgScroll
    Check 'a long question is whole' ($S.DlgTitle.ActualHeight -gt 40 -and $sv.ExtentHeight -gt 360 -and $sv.ScrollableHeight -eq 0) ('' + $S.DlgTitle.ActualHeight + ' ' + $sv.ExtentHeight + ' ' + $sv.ScrollableHeight)
    $w.Height = 480; Pump 0.3
    $at = @(foreach ($k in 'Down', 'PageDown', 'End', 'Up', 'PageUp', 'Home') { Key $k; Pump 0.1; $sv.VerticalOffset })
    $end = $S.DlgYes.TranslatePoint((New-Object Windows.Point 0, $S.DlgYes.ActualHeight), $S.win).Y
    Check 'in a low window the keys scroll it, and its buttons stay' ($at[0] -gt 0 -and $at[1] -gt $at[0] -and $at[2] -eq $sv.ScrollableHeight -and $at[3] -lt $at[2] -and $at[4] -lt $at[3] -and $at[5] -eq 0 -and $end -lt $S.win.ActualHeight -and (HasKeyboard $S.DlgNo)) (($at -join ',') + ' of ' + $sv.ScrollableHeight + ', ' + $end + ' of ' + $S.win.ActualHeight)
    Click $S.DlgNo; $w.Height = 760; Pump 0.2

    # The question names whose program it is, and what else the run does.
    Set-ProgramRows (Rows $two @('Git'))
    $f = $S.facts; $was = $f.vendor, $S.sys.vendor
    $f.vendor = 'Dell'; $S.sys.vendor = @{ switch = @{ IsChecked = $true } }
    Show-StartDialog
    $said = Texts $S.DlgBody
    foreach ($must in @('Make a restore point first. If System Restore is off, it is turned on. If the restore point cannot be made, nothing is changed.', 'Remove 1 program: Discord (Sam)', 'Update 1 program: Git',
            'Update Dell drivers, BIOS and firmware. This installs Dell Command | Update from Dell, and the Microsoft .NET it needs, if they are missing, and replaces an older edition. Keep the PC plugged in.',
            'A program that is open is not updated: close it first, and do not open it while it is being updated.', 'When you press Start, you also accept the licence terms of the updates listed here.')) { Check ('the question says: ' + $must.Replace('|','/')) ($said.Contains($must)) $said }
    $f.vendor = $was[0]; $S.sys.vendor = $was[1]
    # Start does what was listed, also when the list has changed since.
    Set-ProgramRows (Rows @($two + (App 'VLC' '')) @('Git', 'VLC'))
    # Start uses Get-PlanTasks to order removals before updates, independently of the rows' display order.
    $scheduled = @((Get-PlanTasks $S.plan $S.facts) | Where-Object { $_.kind -eq 'program' } | ForEach-Object { $_.item.action + ' ' + $_.item.name })
    Check 'the plan is the one shown' (($scheduled -join ', ') -eq 'remove Discord, update Git') ($scheduled -join ', ')
    $S.Overlay.Visibility = 'Collapsed'

    # "Don't suggest it again" is saved as it is chosen, and taken back the same way.
    $file = [IO.Path]::Combine($DataDir, 'update.json')
    $m = New-ProgramMenu (Pick 'Git' ''); MenuClick $m
    $a1 = @(([IO.File]::ReadAllText($file) | ConvertFrom-Json).runs[-1].programs)[-1].action
    $m = New-ProgramMenu (Pick 'Git' ''); $h = $m.Items[0].Header; MenuClick $m
    $a2 = @(([IO.File]::ReadAllText($file) | ConvertFrom-Json).runs[-1].programs)[-1].action
    Check 'the row''s menu saves at once' ($a1 -eq 'ignore' -and $h -eq 'Suggest it again' -and $a2 -eq 'keep') "$a1,$h,$a2"

    # "Check again" pressed while Start is looking for the internet: Start still works after it.
    $on = $env:QAC_NET_URL; $env:QAC_NET_URL = $on + '.none'
    Click $S.BtnMain; Click $S.BtnNet
    Check 'still offline: said so, and Start can be pressed again' ((WaitFor { $S.BtnNet.IsEnabled } 30) -and $S.NetBanner.Visibility -eq 'Visible' -and $S.BtnMain.IsEnabled) ($S.programCheck + ' ' + $S.BtnMain.IsEnabled)
    # The question about Windows 11 opens while Start is looking: it stays, and its No turns the upgrade off.
    Click $S.BtnMain; $risk.IsChecked = $true; Show-Dialog 'Sure?' @('One.') 'Turn it on' 'Go back' 'win11risk'
    [void](WaitFor { $S.BtnMain.IsEnabled } 30); $asked = $S.DlgTitle.Text; Click $S.DlgNo
    Check 'nor by the one that says it is not connected' ($asked -eq 'Sure?' -and -not $risk.IsChecked) ($asked + ' ' + $risk.IsChecked)
    $env:QAC_NET_URL = $on

    # Offline, then connected: programs are looked up before the question.
    $S.filter = 'updates'; Set-ProgramRows (Rows $two @()); $S.NetBanner.Visibility = 'Visible'
    Check 'offline: nothing was checked' ($S.EmptyTitle.Text -eq 'Updates not checked' -and $S.EmptyText.Text -like '*connected to the internet.' -and $S.WingetNote.Visibility -eq 'Visible') $S.EmptyText.Text
    Click $S.BtnMain
    Check 'connected again: while it looks, nothing says it is offline' ((WaitFor { $S.refresh } 30) -and $S.Summary.Text -eq 'Connected. Looking for program updates...' -and $S.WingetNote.Visibility -eq 'Collapsed' -and $S.EmptyTitle.Text -eq 'Looking for updates') ($S.EmptyTitle.Text + ' / ' + $S.WingetText.Text)
    Check 'connected again: the list first, then the question' ((WaitFor { $S.Overlay.Visibility -eq 'Visible' } 60) -and $S.dialogMode -eq 'start' -and $S.programCheck -eq 'ok' -and $S.NetBanner.Visibility -eq 'Collapsed' -and [bool](Pick 'CCleaner' '')) ($S.dialogMode + ' ' + $S.programCheck)
    $S.Overlay.Visibility = 'Collapsed'
    # The check may be all that is blocked: the second time in a row the person can go on without it.
    $env:QAC_NET_URL = $on + '.none'
    Click $S.BtnMain; [void](WaitFor { $S.Overlay.Visibility -eq 'Visible' } 30)
    $a1 = $S.dialogMode + ' ' + $S.DlgGoOn.Visibility
    Click $S.DlgYes; [void](WaitFor { $S.Overlay.Visibility -eq 'Visible' } 30)
    $a2 = $S.dialogMode + ' ' + $S.DlgGoOn.Visibility
    Check 'no internet twice: Go on anyway is offered, and Cancel still has the keyboard' ($a1 -eq 'offline Collapsed' -and $a2 -eq 'offline Visible' -and (Texts $S.DlgBody) -like '*Then press Go on anyway.' -and (HasKeyboard $S.DlgNo)) ($a1 + ', ' + $a2 + ' ' + (Texts $S.DlgBody))
    Pump 0.3; Shot 'goon'
    Click $S.DlgGoOn
    Check 'it looks programs up first, and does not say it is connected' ($S.refresh -and $S.Summary.Text -eq 'Looking for program updates...' -and $S.NetBanner.Visibility -eq 'Collapsed') $S.Summary.Text
    Check 'then the question, as with the internet' ((WaitFor { $S.Overlay.Visibility -eq 'Visible' } 60) -and $S.dialogMode -eq 'start' -and $S.DlgGoOn.Visibility -eq 'Collapsed' -and $S.programCheck -eq 'ok') ($S.dialogMode + ' ' + $S.programCheck)
    Click $S.DlgNo; Click $S.BtnMain
    Check 'after Go back, Start asks it at once: no new look at the internet or the programs' ($S.Overlay.Visibility -eq 'Visible' -and $S.dialogMode -eq 'start' -and -not $S.refresh) ('' + $S.Overlay.Visibility + ' ' + $S.dialogMode)
    $env:QAC_NET_URL = $on
    $S.Overlay.Visibility = 'Collapsed'
    # Everything was switched off meanwhile: nothing to ask.
    foreach ($e in $S.rows) { $e.data.action = 'keep' }
    $S.sys.windows.switch.IsChecked = $false; $S.sys.office.switch.IsChecked = $false
    Show-StartDialog
    Check 'nothing is chosen any more: no question' ($S.Overlay.Visibility -eq 'Collapsed' -and $S.Summary.Text -eq 'Nothing is chosen yet.') $S.Summary.Text

    # The work screen.
    $S.working = $true
    $plan = @{ restorePoint = $true; windowsUpdates = $true; programs = @(@{ name = 'Git'; id = 'Git.Git'; action = 'update'; version = '1.0'; available = '2.0' }, @{ name = 'VLC'; id = 'V.V'; action = 'update'; version = '1.0'; available = '2.0' }) }
    $tasks = Get-PlanTasks $plan $S.facts
    Check 'restore, both program updates and Windows are scheduled in order' (($tasks.kind -join ',') -eq 'restore,program,program,windows' -and $tasks[1].item.name -eq 'Git' -and $tasks[2].item.name -eq 'VLC') ($tasks.kind -join ',')
    Show-WorkScreen $tasks
    Check 'the restore point cannot be skipped' ($S.taskRows[0].more.Visibility -eq 'Hidden' -and $S.taskRows[1].more.Visibility -eq 'Visible')
    Check 'getting ready at first' ($S.ProgTitle.Text -eq 'Getting ready') $S.ProgTitle.Text
    Check 'a laptop''s lid' ($S.HeadSub.Text -eq 'You can keep using your computer while this runs. Please leave it plugged in. If it is a laptop, keep the lid open.') $S.HeadSub.Text
    $m = New-SkipMenu $tasks[3]
    $tasks[0].state = 'done'; $tasks[1].state = 'running'; $tasks[1].stage = 'Download'; $tasks[1].percent = 0.99; Update-TaskRows
    $share = @($S.best)
    $tasks[1].stage = 'Install'; $tasks[1].percent = $null; Update-TaskRows; $share += $S.best
    $tasks[1].state = 'pending'; $tasks[1].retry = $true; Update-TaskRows; $share += $S.best
    Check 'the share done never goes back' ($share[0] -gt 0.3 -and $share[0] -lt 0.4 -and $share[1] -ge $share[0] -and $share[2] -ge $share[1]) ($share -join ',')
    Check 'the pause before a second try says so' ($S.ProgTitle.Text -eq 'Trying again...') $S.ProgTitle.Text
    # A skipped step says so once, before and after the work has passed over it.
    $row = $S.taskRows[1]; $seen = @()
    foreach ($how in @('skip', 'Skipped'), @('ignore', 'Ignored: not suggested again')) {
        $tasks[1].skip = $how[0]; $tasks[1].state = 'pending'; $tasks[1].detail = ''; Update-TaskRows; $seen += ($row.word.Text + ': ' + $row.detail.Text)
        $tasks[1].state = 'skipped'; $tasks[1].detail = $how[1]; Update-TaskRows; $seen += ($row.word.Text + ': ' + $row.detail.Text)
    }
    Check 'a skipped step says so once' (($seen -join ' / ') -eq 'Skipped: Version 1.0 to 2.0 / Skipped: Version 1.0 to 2.0 / Ignored: Not suggested again / Ignored: Not suggested again') ($seen -join ' / ')
    $tasks[1].skip = ''; $tasks[1].detail = ''
    $tasks[3].state = 'running'; MenuClick $m; Update-TaskRows
    Check 'a menu left open does not skip a system step that has begun' (-not $tasks[3].skip) "$($tasks[3].skip)"
    # Closing a program: the question goes with the wait it belongs to.
    $t = $tasks[2]; $t.state = 'running'; $t.canClose = $true
    Show-CloseDialog $t; Update-TaskRows
    $open = $S.Overlay.Visibility
    $t.canClose = $false; Update-TaskRows
    Check 'the close question ends with the wait' ("$open" -eq 'Visible' -and $S.Overlay.Visibility -eq 'Collapsed')
    Show-CloseDialog $t; Click $S.DlgYes
    Check 'too late to close it: nothing is remembered' (-not $t.closeRequest)

    # Everything skipped: no tick, no confetti, no "done".
    foreach ($t in $tasks) { $t.state = 'skipped'; $t.retry = $false; $t.detail = 'Skipped' }; $tasks[0].state = 'done'
    $S.working = $false; $S.workStartedAt = Get-Date
    Show-DoneScreen
    Check 'all skipped: nothing was updated' ($S.WorkTitle.Text -eq 'Nothing was updated' -and $S.WorkSub.Text -like 'You skipped everything you chose. Press Continue*') ($S.WorkTitle.Text + ' / ' + $S.WorkSub.Text)
    Shot 'skipped'
    # Nothing here can restart this PC: the command is a stand-in.
    function Restart-QacCorePC { 'Sam is also signed in to this PC.' } # stand-in
    if ((Get-Command Complete-Embedded).ScriptBlock.Module -or (Get-Command Restart-QacCorePC).Definition -notmatch 'Sam is also') { throw 'not the stand-in' }
    $U.DryRun = $false; Complete-Embedded $true; $U.DryRun = $true
    Check 'it says why the PC did not restart' ($S.Overlay.Visibility -eq 'Visible' -and $S.DlgNo.Visibility -eq 'Collapsed' -and (Texts $S.DlgBody) -eq 'Sam is also signed in to this PC.' -and $null -eq $script:finished) (Texts $S.DlgBody)
    Check 'its only button has the keyboard' (HasKeyboard $S.DlgYes)
    Key 'Escape'
    Check 'and OK, or Esc, goes back' ($S.Overlay.Visibility -eq 'Collapsed')

    # How a run ends: the real screens, with a stand-in for UpdateCore.ps1 that only says how each step went.
    function Invoke-QacSay($Text) { $script:said = $Text }
    function Play([string]$How) {
        $f = [IO.Path]::Combine($DataDir, 'play.ps1')
        [IO.File]::WriteAllText($f, 'function Initialize-Upd { }; function Invoke-Plan($T, $Facts, $Sync) { try { $T[0].state = "done"; ' + $How + ' } finally { $Sync.done = $true } }')
        $P = Show-UpdateWindow @(Rows $two @()) $S.facts @{} 'x' $true $f $S.embed
        $P.plan = $plan; $script:busyLog = @(); [void](Start-Work)
        [void](WaitFor { $P.finished } 30)
        return $P
    }
    $lost = 'This PC lost its internet connection. Connect it and run the update step again.'
    $P = Play ('$T[1].state = "done"; $T[1].detail = "Updated to 2.0"; $T[2].state = "failed"; $T[2].detail = "' + $lost + '"; $T[3].state = "done"')
    Check 'one failed, the others worked' ($P.WorkTitle.Text -eq 'Done, with 1 thing to check' -and $P.WorkSub.Text -like 'Everything else finished. Needs a look: Update VLC. It is marked below*' -and (Texts $P.TaskList) -like ('What was updated / *Update VLC / ' + $lost + ' / Did not work / *')) ($P.WorkSub.Text + ' // ' + (Texts $P.TaskList))
    Check 'a screen reader hears how it ended' ($script:said -eq ($P.WorkTitle.Text + '. ' + $P.WorkSub.Text)) $script:said
    Check 'the run knows that the person went on without the internet check' ($P.settings.NetAnyway -eq $true)
    Pump 0.3; Shot 'failed1'
    $P = Play ('$T[1..3] | ForEach-Object { $_.state = "failed"; $_.detail = "' + $lost + '" }')
    Check 'the connection was lost: nothing is called finished or updated' ($P.WorkTitle.Text -eq 'Done, with 3 things to check' -and $P.WorkSub.Text -like 'Needs a look: Update Git, Update VLC, Install Windows updates. Each is marked below*' -and (Texts $P.TaskList) -like 'What happened / *') ($P.WorkSub.Text + ' // ' + (Texts $P.TaskList))
    Pump 0.3; Shot 'lost'
    $P = Play '$T[1].state = "failed"; $T[2].skip = "skip"; $T[2].state = "skipped"; $T[2].detail = "Skipped"; $T[3].state = "done"'
    Check 'one failed, one skipped: not "everything else finished"' ($P.WorkSub.Text -like 'Needs a look: Update Git. It is marked below*') $P.WorkSub.Text
    $P = Play '$T[1].state = "failed"; $T[2..3] | ForEach-Object { $_.state = "done"; $_.noop = $true; $_.detail = "Already up to date" }'
    Check 'one failed, the others had nothing to do: they are finished, not updated' ($P.WorkSub.Text -like 'Everything else finished. Needs a look: Update Git. *' -and (Texts $P.TaskList) -like 'What happened / *') ($P.WorkSub.Text + ' // ' + (Texts $P.TaskList))
    $P = Play '$T[1..2] | ForEach-Object { $_.state = "skipped"; $_.detail = "Skipped" }; $T[3].kind = "win11"; $T[3].state = "done"; $T[3].opened = $true'
    Check 'only Windows 11 setup is still going: nothing else is called finished' ($P.WorkTitle.Text -eq 'Windows 11 setup is still running' -and $P.WorkSub.Text -like 'Windows 11 setup is open in its own window. Follow it to the end*') $P.WorkSub.Text
    $P = Play '$T[1].state = "running"; throw "Out of memory (x)"'
    Check 'the run stopped: what to do, then the computer''s own words' ($P.tasks[1].detail -eq 'Something unexpected went wrong, so it was stopped. Run the updates again. Technical details: Out of memory (x)' -and $P.tasks[2].detail -eq 'It did not run. Run the updates again.' -and $P.WorkTitle.Text -eq 'Done, with 3 things to check') (($P.tasks | ForEach-Object { $_.detail }) -join ' / ')
    Check 'and the app is free again' (($script:busyLog -join ',') -eq 'True,False') ($script:busyLog -join ',')
    Pump 0.3; Shot 'stopped'
    $same = '; $T[1..3] | ForEach-Object { $_.state = "done"; $_.noop = $true }; $T[1..2] | ForEach-Object { $_.detail = "Already up to date" }; $T[3].detail = '
    $P = Play ('$T[3].leftAlone = $true' + $same + '"Nothing was installed: updates on this computer are managed by your work or school."')
    Check 'left to the work or school, nothing changed: no tick, no "done"' ($P.WorkTitle.Text -eq 'Nothing was updated' -and $P.WorkSub.Text -like 'Below is why. Press Continue*' -and (Texts $P.TaskList) -like 'What happened / *') ($P.WorkTitle.Text + ' / ' + $P.WorkSub.Text + ' // ' + (Texts $P.TaskList))
    Pump 0.3; Shot 'leftalone'
    $P = Play ('$T[3].kind = "vendor"; $T[3].leftAlone = $true; $T[3].restart = $true' + $same + '"Dell found no driver updates. After the restart, run the updates again to look for BIOS updates."')
    Check 'BIOS updates not looked for yet: not called up to date' ($P.WorkTitle.Text -eq 'Nothing was updated' -and -not $P.WorkSub.Text.Contains('up to date')) ($P.WorkTitle.Text + ' / ' + $P.WorkSub.Text)
    $P = Play ('$T[3].leftAlone = $false' + $same + '"Already up to date"')
    Check 'nothing was needed: said so, and nothing is called updated' ($P.WorkTitle.Text -eq 'Your updates are done' -and $P.WorkSub.Text -like 'Everything was already up to date. *' -and (Texts $P.TaskList) -like 'What happened / *') ($P.WorkSub.Text + ' // ' + (Texts $P.TaskList))

    # The maker's program is named on its card, and the step starts off while it is not here.
    foreach ($x in @(@('Dell', $false, 'Uses Dell''s own free update program, Dell Command | Update. If it is not on this PC, it is installed and stays here. An older edition is replaced.'),
            @('HP', $true, 'Uses HP''s own free update program, HP Image Assistant. If it is not on this PC, it is installed and stays here.'), @('Lenovo', $true, 'Uses Lenovo''s own update tool. If it is missing, it is downloaded.'))) {
        $f = @{}; foreach ($k in $S.facts.Keys) { $f[$k] = $S.facts[$k] }
        $f.vendor = $x[0]; $f.vendorReady = $x[1]
        $new = Show-UpdateWindow @(Rows $two @()) $f @{} 'x' $true $S.corePath $S.embed
        Check ('the maker''s program: ' + $x[0]) ((Texts $new.sys.vendor.card).Contains($x[2]) -and $new.sys.vendor.switch.IsChecked -eq $x[1]) (Texts $new.sys.vendor.card)
    }

    # Looking for updates failed: what to do first, the computer's own words last; it can be tried again from there.
    $before = $script:UW; $real = $S.embed.corePath
    $S.embed.corePath = [IO.Path]::Combine($DataDir, 'gone.ps1')
    Start-EmbeddedUpdate $S.embed
    [void](WaitFor { $script:UWE.again } 60)
    $heard = $script:said -replace '\s+', ' '
    $said = (Texts $cc.Content) -replace '\s+', ' '
    Check 'could not look: what to do, then why' ($said -like 'Could not look for updates / Try again. If it keeps happening, restart the computer first. Technical details: *gone.ps1*' -and $heard -like 'Could not look for updates. Try again. *') ($said + ' // ' + $heard)
    $S.embed.corePath = $real
    Pump 0.3; Shot 'again'
    Click $script:UWE.again
    $heard = $script:said
    Check 'Try again looks again' ((Texts $cc.Content) -match 'Looking for updates' -and (WaitFor { -not [object]::ReferenceEquals($script:UW, $before) } 120)) (Texts $cc.Content)
    Pump 0.3
    Check 'a screen reader hears that it looks, and that the list is ready' ($heard -like 'Looking for updates. Checking your programs*' -and $script:said -like 'Choose your updates. *') ($heard + ' // ' + $script:said)
`;
const EMBED_HOST = `
param([string]$Update, [string]$Apps, [string]$Winget, [string]$AppRoot, [string]$DataDir, [string]$Out, [string]$Mode, [string]$Look)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$Prefix = ''
if ($Look -eq 'qac') {
    # As Guard & Guide does: the window parts, its theme on, and its pages' parts.
    $collect = Split-Path $Update
    . ([IO.Path]::Combine($collect, 'WindowParts.ps1'))
    Set-QacTheme 'qac'
    . ([IO.Path]::Combine((Split-Path (Split-Path (Split-Path $collect))), 'apps', 'windows', 'QacPages.ps1'))
    $Prefix = 'qac-'
}
$app = New-Object Windows.Application
$app.ShutdownMode = 'OnExplicitShutdown'
$w = New-Object Windows.Window
$w.Width = 1100; $w.Height = 760; $w.WindowStartupLocation = 'Manual'; $w.Left = -20000; $w.Top = -20000; $w.ShowInTaskbar = $false; $w.ShowActivated = $false
$cc = New-Object Windows.Controls.ContentControl
$w.Content = $cc
$w.Show()
function Pump([double]$Sec) {
    $end = (Get-Date).AddSeconds($Sec)
    do {
        $f = New-Object Windows.Threading.DispatcherFrame
        [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::ApplicationIdle, [Action]{ $f.Continue = $false }.GetNewClosure())
        [Windows.Threading.Dispatcher]::PushFrame($f)
        Start-Sleep -Milliseconds 40
    } while ((Get-Date) -lt $end)
}
function WaitFor([scriptblock]$Cond, [double]$Sec) {
    $end = (Get-Date).AddSeconds($Sec)
    while (-not (& $Cond) -and (Get-Date) -lt $end) { Pump 0.15 }
    return [bool](& $Cond)
}
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') { [Console]::Out.WriteLine('CHECK|' + $Name + '|' + $Ok + '|' + $Detail) }
function Shot([string]$Name) {
    Pump 0.4
    $w.UpdateLayout()
    $root = $cc
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$root.ActualWidth, [int]$root.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create([IO.Path]::Combine($Out, 'embed-' + $Prefix + $Name + '.png'))
    try { $enc.Save($fs) } finally { $fs.Dispose() }
}
function Collect($El, $List) {
    if ($null -eq $El) { return }
    if ($El -is [string]) { [void]$List.Add($El); return }
    if ($El -isnot [Windows.DependencyObject]) { return }
    if ($El -is [Windows.Controls.TextBlock]) { [void]$List.Add($El.Text) }
    if ($El -is [Windows.FrameworkElement] -and $El.ToolTip -is [string]) { [void]$List.Add($El.ToolTip) }
    foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($El)) { Collect $c $List }
}
# Every text a screen can show: none may speak of the old tool (its words are built in the test).
function Scan([string]$Name) {
    $list = New-Object System.Collections.ArrayList
    Collect $S.win $list
    foreach ($t in @($S.tasks)) { [void]$list.Add("$($t.title)"); [void]$list.Add("$($t.detail)") }
    foreach ($r in @($S.rows)) { [void]$list.Add("$($r.data.why)"); [void]$list.Add("$($r.data.lock)") }
    $bad = @($list | Where-Object { $_ -imatch '(^|[^a-z])(${OLD_UI_WORDS})([^a-z]|$)' -or $_ -cmatch '${OLD_UI_PHRASES}' })
    Check ('plain words only: ' + $Name) ($bad.Count -eq 0) (($bad | Select-Object -First 3) -join ' // ')
    Check ('texts were found: ' + $Name) ($list.Count -gt 20) ('' + $list.Count)
}
function Click($Button) { $Button.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
$script:busyLog = @()
$script:finished = $null
$t0 = Get-Date
. $Update -EmbedIn $cc -OwnerWindow $w -DataDir $DataDir -AppRoot $AppRoot -ComputerName "Pat's laptop" -AppUpdatesFile $Winget -AppsFile $Apps -PretendWindows10 -PretendCpu 'Intel(R) Core(TM) i7-7700HQ CPU @ 2.80GHz' -DryRun -SaveDryRun -OnFinished { param($r) $script:finished = $r } -OnBusy { param([bool]$b) $script:busyLog += $b }
$back = ((Get-Date) - $t0).TotalSeconds
# (On a busy PC a little later, but always before the look for updates has ended.)
Check 'returns at once' ($back -lt 3 -or ($back -lt 15 -and -not $script:UWE.async.IsCompleted)) ('' + [int]$back + ' s')
Pump 0.3
$txt = ''
if ($cc.Content -is [Windows.Controls.Grid]) { foreach ($c in $cc.Content.Children) { foreach ($d in $c.Children) { if ($d -is [Windows.Controls.TextBlock]) { $txt += $d.Text + ' ' } } } }
Check 'shows Looking for updates while gathering' ($txt -match 'Looking for updates') $txt
Shot 'loading'
Check 'gathers in the background' (WaitFor { $script:UW -and $script:UW.rows.Count -gt 0 } 120)
$S = $script:UW
if ($Mode -eq 'flow') {
    $git = @($S.rows | Where-Object { $_.data.name -eq 'Git' })[0]
    $cc2 = @($S.rows | Where-Object { $_.data.name -eq 'CCleaner' })[0]
    Check 'update chosen for Git' ($git.data.action -eq 'update')
    Check 'earlier ignore preselected (CCleaner)' ($cc2.data.action -eq 'ignore')
    Shot 'choose'
    Scan 'choose'
    Click $S.BtnMain
    Check 'confirm dialog opens in the page' (WaitFor { $S.Overlay.Visibility -eq 'Visible' } 30) $S.dialogMode
    Shot 'confirm'
    Scan 'confirm'
    Click $S.DlgYes
    Check 'OnBusy true at work start' (WaitFor { $script:busyLog.Count -ge 1 -and $script:busyLog[0] -eq $true } 20)
    Pump 0.5
    Shot 'work'
    Scan 'work'
    if ($Look -eq 'qac') {
        $heads = @($S.TaskList.Children | Where-Object { $_ -is [Windows.Controls.StackPanel] } | ForEach-Object { $_.Children[0].Text })
        Check 'QAC look: the steps in groups, restore point first' ($S.qac -and $heads[0] -eq 'Safety first' -and $heads -contains 'Programs') ($heads -join ',')
        Check 'QAC look: page heading and progress card' ($S.HeadTitle.Text -eq 'Updating your computer' -and $S.ProgressCard.Visibility -eq 'Visible' -and $S.FootBar.Visibility -eq 'Collapsed') $S.HeadTitle.Text
        Check 'QAC look: every step has its row' (@($S.taskRows | Where-Object { $_.qac }).Count -eq @($S.tasks).Count) ('' + @($S.taskRows).Count)
    } else {
        Check 'plain look: no QAC parts' (-not $S.qac -and $null -eq $S.ProgressCard -and $null -eq $S.HeroCard)
    }
    Check 'a screen reader says which step the dots skip' (@($S.taskRows | Where-Object { [Windows.Automation.AutomationProperties]::GetName($_.more) -ne ('Skip: ' + $_.task.title) }).Count -eq 0)
    Check 'work finishes' (WaitFor { $S.finished -and $script:busyLog.Count -ge 2 } 240)
    Check 'OnBusy false at the end' ($script:busyLog[-1] -eq $false) ($script:busyLog -join ',')
    Shot 'done'
    Scan 'done'
    if ($Look -eq 'qac') {
        Pump 0.3
        Check 'QAC look: the end in a card, its button with it' ($S.HeroCard.Visibility -eq 'Visible' -and $S.HeadBar.Visibility -eq 'Collapsed' -and $S.FootBar.Visibility -eq 'Collapsed' -and $S.BtnMain.IsVisible) $S.WorkTitle.Text
    }
    Check 'OnFinished not called yet' ($null -eq $script:finished)
    Click $S.BtnMain
    Pump 0.3
    if ($S.BtnMain.Content -eq 'Restart now') { Click $S.BtnSecond; Pump 0.3 }
    Check 'OnFinished with run, restart and powerHold' ($script:finished -and $script:finished.run -and $script:finished.ContainsKey('restart') -and $script:finished.powerHold -eq $false) ($script:finished.Keys -join ',')
    $file = [IO.Path]::Combine($DataDir, 'update.json')
    $doc = [IO.File]::ReadAllText($file) | ConvertFrom-Json
    Check 'update.json in the data folder' ([IO.File]::Exists($file) -and @($doc.runs).Count -eq 2) ('runs=' + @($doc.runs).Count)
    Check 'no top-level window besides the host' ($app.Windows.Count -eq 1) (@($app.Windows | ForEach-Object { $_.GetType().Name + ':' + $_.Title + ':' + $_.Content }) -join ';')
    Check 'done text names the app' ($S.NextText.Text -notmatch '${OLD_UI_PHRASES}' -and $S.NextText.Text -match 'checks your computer|press Check again') $S.NextText.Text
} elseif ($Mode -eq 'rules') {
${EMBED_RULES}
} else {
    Set-PreviewState $Mode
    Pump 0.5
    if ($Look -eq 'qac' -and $Mode -eq 'norestore') {
        $all = New-Object System.Collections.ArrayList
        Collect $S.win $all
        Check 'QAC look: nothing was updated, why, and what to do' ($S.WorkTitle.Text -eq 'Nothing was updated' -and $all -contains 'What to do' -and $all -contains 'Could not be made' -and @($all | Where-Object { $_ -eq 'Not started' }).Count -ge 3 -and $S.BtnMain.IsVisible) ($all -join ' | ')
    }
    if ($Look -eq 'qac' -and $Mode -eq 'done') {
        $all = New-Object System.Collections.ArrayList
        Collect $S.win $all
        Check 'QAC look: the restart card has the restart buttons' ($all -contains 'Restart to finish' -and $S.BtnMain.Content -eq 'Restart now' -and $S.BtnSecond.Content -eq 'Later' -and $S.BtnSecond.IsVisible) ($all -join ' | ')
    }
    if ($Look -eq 'qac' -and $Mode -eq 'hold') {
        $all = New-Object System.Collections.ArrayList
        Collect $S.win $all
        Check 'QAC look: a firmware update that may be running: leave the PC on, no Restart now' ($all -contains 'Leave this PC on' -and $all -notcontains 'Restart to finish' -and $S.BtnMain.Content -eq 'Continue' -and -not $S.BtnSecond.IsVisible -and $S.NextText.Text -notmatch 'Restart the PC' -and $S.WorkSub.Text -match 'If the report asks for a restart, wait until that hour has passed') ($all -join ' | ')
        Click $S.BtnMain
        Check 'and the app hears of it' ($script:finished.powerHold -eq $true -and $script:finished.restart) ($script:finished.Keys -join ',')
    }
    Check 'no top-level window besides the host' ($app.Windows.Count -eq 1) (@($app.Windows | ForEach-Object { $_.GetType().Name + ':' + $_.Title + ':' + $_.Content }) -join ';')
    Shot $Mode
    Scan $Mode
}
$app.Shutdown()
[Console]::Out.WriteLine('DONE')
`;

// Following the work (2.6.3, collect\WindowParts.ps1): a screen that shows work as it happens keeps the
// step being worked on in view, but never fights the person. A hand scroll (the wheel, the scroll bar,
// the keys) stops it; scrolling back to the bottom or to that step, or 15 seconds without scrolling,
// starts it again. The screen's own scrolls are never taken for the person's.
const FOLLOW_LAB = String.raw`param([string]$Parts)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
. $Parts
$w = New-Object Windows.Window
$w.Width = 500; $w.Height = 400; $w.WindowStartupLocation = 'Manual'; $w.Left = -20000; $w.Top = -20000; $w.ShowInTaskbar = $false; $w.ShowActivated = $false
$sv = New-Object Windows.Controls.ScrollViewer
$sv.VerticalScrollBarVisibility = 'Auto'
$list = New-Object Windows.Controls.StackPanel
$rows = @()
for ($i = 0; $i -lt 30; $i++) { $b = New-Object Windows.Controls.Border; $b.Height = 50; $t = New-Object Windows.Controls.TextBlock; $t.Text = "Row $i"; $b.Child = $t; [void]$list.Children.Add($b); $rows += $b }
$sv.Content = $list
$w.Content = $sv
$w.Show()
function Pump([double]$Sec) {
    $end = (Get-Date).AddSeconds($Sec)
    do {
        $f = New-Object Windows.Threading.DispatcherFrame
        [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::ApplicationIdle, [Action]{ $f.Continue = $false }.GetNewClosure())
        [Windows.Threading.Dispatcher]::PushFrame($f)
        Start-Sleep -Milliseconds 30
    } while ((Get-Date) -lt $end)
}
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') { [Console]::Out.WriteLine('CHECK|' + $Name + '|' + $Ok + '|' + $Detail) }
function Shown($el) { $r = $el.TransformToAncestor($sv).TransformBounds((New-Object Windows.Rect 0, 0, $el.ActualWidth, $el.ActualHeight)); return ($r.Top -ge -1 -and $r.Bottom -le $sv.ViewportHeight + 1) }
function Bottom($el) { return $el.TransformToAncestor($sv).TransformBounds((New-Object Windows.Rect 0, 0, $el.ActualWidth, $el.ActualHeight)).Bottom }
# The person's mouse wheel, as Windows sends it: first down through the screen, then back up to it.
function Wheel([int]$Delta) {
    foreach ($ev in @([Windows.UIElement]::PreviewMouseWheelEvent, [Windows.UIElement]::MouseWheelEvent)) {
        $a = New-Object Windows.Input.MouseWheelEventArgs ([Windows.Input.Mouse]::PrimaryDevice, 0, $Delta)
        $a.RoutedEvent = $ev
        $rows[3].RaiseEvent($a)
    }
}
function Mouse($El, $Ev) { $a = New-Object Windows.Input.MouseButtonEventArgs ([Windows.Input.Mouse]::PrimaryDevice, 0, [Windows.Input.MouseButton]::Left); $a.RoutedEvent = $Ev; $El.RaiseEvent($a) }
function Key([string]$K) { $a = New-Object Windows.Input.KeyEventArgs ([Windows.Input.Keyboard]::PrimaryDevice, [Windows.PresentationSource]::FromVisual($w), 0, [Windows.Input.Key]$K); $a.RoutedEvent = [Windows.UIElement]::PreviewKeyDownEvent; $rows[3].RaiseEvent($a) }
Pump 0.3
$f = New-QacFollow $sv
# The working row changes: it is scrolled into view, just enough (to the bottom edge, not past it).
Invoke-QacFollow $f $rows[20]; Pump 0.3
Check 'follows the working row' ((Shown $rows[20]) -and $sv.VerticalOffset -gt 0) $sv.VerticalOffset
Check 'just enough: the row sits at the bottom edge' ([Math]::Abs((Bottom $rows[20]) - $sv.ViewportHeight) -lt 2) (Bottom $rows[20])
Invoke-QacFollow $f $rows[21]; Pump 0.3
Check 'follows the next row' (Shown $rows[21])
# The person scrolls up with the wheel: following stops, and the next row change leaves the screen alone.
for ($i = 0; $i -lt 6; $i++) { Wheel 120; Pump 0.05 }
Pump 0.3
$at = $sv.VerticalOffset
Check 'the wheel scrolled the screen' ($at -lt 600 -and -not (Shown $rows[21])) $at
Check 'a hand scroll pauses following' $f.paused
Invoke-QacFollow $f $rows[22]; Pump 1.2
Invoke-QacFollow $f $rows[22]; Pump 0.3
Check 'paused: no auto-scroll' ($sv.VerticalOffset -eq $at -and -not (Shown $rows[22])) $sv.VerticalOffset
# 15 seconds without scrolling: it follows again by itself.
$f.lastHand = [DateTime]::UtcNow.AddSeconds(-16); Pump 1
Check 'after 15 s without scrolling it follows again' ((Shown $rows[22]) -and -not $f.paused) $sv.VerticalOffset
# Scrolled away, then back to the bottom by hand: it follows again.
for ($i = 0; $i -lt 6; $i++) { Wheel 120; Pump 0.05 }
Pump 0.3
Check 'paused again' $f.paused
for ($i = 0; $i -lt 40; $i++) { Wheel -120; Pump 0.03 }
Pump 0.3
Check 'scrolled back to the bottom: following again' (-not $f.paused) $sv.VerticalOffset
Pump 1.1
Invoke-QacFollow $f $rows[12]; Pump 0.3
Check 'and it follows the next change' (Shown $rows[12]) $sv.VerticalOffset
# Scrolled away, then back to the working row by hand (not the bottom): it follows again.
for ($i = 0; $i -lt 8; $i++) { Wheel 120; Pump 0.05 }
Pump 0.3
$p1 = $f.paused
Wheel -120; $sv.ScrollToVerticalOffset($rows[12].TranslatePoint((New-Object Windows.Point 0, 0), $list).Y - 20); Pump 0.3
Check 'scrolled back to the working row: following again' ($p1 -and -not $f.paused) $sv.VerticalOffset
# Holding the scroll bar: no auto-scroll meanwhile; dragging it away pauses.
Pump 1.1
$bar = $sv.Template.FindName('PART_VerticalScrollBar', $sv)
Mouse $bar ([Windows.UIElement]::PreviewMouseDownEvent)
$before = $sv.VerticalOffset
Invoke-QacFollow $f $rows[29]; Pump 0.3
Check 'holding the scroll bar: no auto-scroll' ($sv.VerticalOffset -eq $before -and $f.dragging) $sv.VerticalOffset
$sv.ScrollToTop(); Pump 0.3
Mouse $bar ([Windows.UIElement]::PreviewMouseUpEvent)
Check 'dragging the bar away pauses' ($f.paused -and -not $f.dragging)
# The keys (Page Up and so on) count as the person's too.
Reset-QacFollow $f; Pump 0.6
Invoke-QacFollow $f $rows[25]; Pump 0.3
Key 'PageUp'; $sv.ScrollToTop(); Pump 0.3
Check 'a key scroll pauses following' $f.paused
# The screen's own scroll (no hand on it) never counts as the person's.
Reset-QacFollow $f; Pump 1.1
$sv.ScrollToTop(); Pump 0.3
Check 'the screen''s own scroll is not taken for the person''s' (-not $f.paused)
Invoke-QacFollow $f $rows[27]; Pump 0.3
Check 'so it keeps following' (Shown $rows[27])
# Done: nothing is followed any more, and the result shows at the top.
Reset-QacFollow $f; $sv.ScrollToTop(); Pump 0.3
Check 'reset: nothing followed or paused' (($null -eq $f.target) -and -not $f.paused -and $sv.VerticalOffset -eq 0)
$w.Close()
[Console]::Out.WriteLine('DONE')
`;

test('following the work: the working row is scrolled into view; a hand scroll (wheel, scroll bar, keys) pauses it; back at the bottom or the row, or 15 s later, it follows again', { skip: !onWindows && 'Windows only', timeout: 120000 }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-follow-'));
  try {
    const script = path.join(dir, 'follow.ps1');
    fs.writeFileSync(script, FOLLOW_LAB, 'utf8');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script, '-Parts', path.join(path.dirname(UPDATE), 'WindowParts.ps1')], { encoding: 'utf8', timeout: 100000 });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.equal(r.stderr.trim(), '', r.stderr);
    const lines = r.stdout.split(/\r?\n/).filter((l) => l.startsWith('CHECK|'));
    assert.equal(lines.length, 17, r.stdout);
    for (const l of lines) { const p = l.split('|'); assert.equal(p[2], 'True', p[1] + ' ' + (p[3] || '')); }
    assert.match(r.stdout, /DONE/);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('following the work: the update work screen follows the running step and stops at the end, with the result at the top', () => {
  const uw = fs.readFileSync(path.join(path.dirname(UPDATE), 'UpdateWindow.ps1'), 'utf8');
  assert.match(uw, /\$S\.workFollow = New-QacFollow \$S\.WorkScreen/, 'set up once the screens are built (the window, and inside the app)');
  assert.match(uw, /\$S\.WorkScreen\.Visibility = 'Visible'\r?\n\s*Reset-QacFollow \$S\.workFollow/, 'a new run starts afresh');
  const rows = uw.match(/function Update-TaskRows \{[\s\S]*?\r?\n\}/)[0];
  assert.match(rows, /if \(\$current -and -not \$S\.finished\) \{ Invoke-QacFollow \$S\.workFollow \$S\.taskRows\[\$current - 1\]\.el \}/, 'every refresh follows the running step');
  assert.ok(!/BringIntoView/.test(rows), 'no scrolling of its own that would fight the person');
  assert.equal((uw.match(/Reset-QacFollow \$S\.workFollow\r?\n\s*\$S\.WorkScreen\.ScrollToTop\(\)/g) || []).length, 2, 'done (both looks): no more following, the result at the top');
});

// Runs a program without blocking, so several can run at once; resolves to what spawnSync returns.
const runAsync = (cmd, args, opts) => new Promise((resolve) => {
  const child = spawn(cmd, args, Object.assign({ windowsHide: true }, opts));
  const out = [], err = [];
  child.stdout.on('data', (d) => out.push(d));
  child.stderr.on('data', (d) => err.push(d));
  child.on('error', (e) => resolve({ status: null, stdout: '', stderr: String(e) }));
  child.on('close', (status) => resolve({ status, stdout: Buffer.concat(out).toString('utf8'), stderr: Buffer.concat(err).toString('utf8') }));
});
// Runs the jobs (functions that return a promise), at most n at a time; the results in job order.
const atMost = async (n, jobs) => {
  const results = new Array(jobs.length);
  let next = 0;
  const worker = async () => { while (next < jobs.length) { const i = next++; results[i] = await jobs[i](); } };
  await Promise.all(Array.from({ length: Math.min(n, jobs.length) }, worker));
  return results;
};

test('embedded mode: the update screens run inside another window (choose, confirm, work, done), nothing opens on its own', { skip: !onWindows && 'Windows only', timeout: 400000 }, async (t) => {
  const f = fixtures();
  try {
    fs.writeFileSync(path.join(f.app, 'Windows 11', 'Win11_25H2_English_x64.iso'), '');
    const dir = path.join(f.tmp, 'host');
    fs.mkdirSync(dir);
    fs.writeFileSync(path.join(dir, 'host.ps1'), EMBED_HOST, 'utf8');
    const shots = process.env.QAC_SHOTS || f.tmp;
    // The flow runs first and on its own (it times how fast the window answers); the other runs are
    // independent and then run a few at a time. Each saves its pictures in a folder of its own (every
    // run takes a "loading" picture, under the same name); they are copied into shots afterwards in the
    // order the runs are listed, so a later run's picture wins, as one after another.
    const runs = [];
    const host = (label, mode, dataDir, net, appRoot, look) => {
      const out = path.join(f.tmp, 'shots-' + runs.length);
      fs.mkdirSync(out);
      const start = () => runAsync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(dir, 'host.ps1'), '-Update', UPDATE, '-Apps', f.apps, '-Winget', f.winget, '-AppRoot', appRoot || f.app, '-DataDir', dataDir, '-Out', out, '-Mode', mode].concat(look ? ['-Look', look] : []),
        { timeout: 200000, env: Object.assign({}, process.env, { QAC_NET_URL: net || ONLINE }) });
      runs.push({ label, out, start });
    };
    const dataDir = path.join(f.tmp, 'data');
    fs.mkdirSync(dataDir);
    fs.writeFileSync(path.join(dataDir, 'update.json'), JSON.stringify({ version: 1, runs: [{ id: 'a', dryRun: false, programs: [{ name: 'CCleaner', id: 'Piriform.CCleaner', action: 'ignore', result: 'done' }] }] }));
    const check = (r, mode) => {
      assert.equal(r.status, 0, mode + ': ' + r.stderr + r.stdout);
      assert.equal(r.stderr.trim(), '', mode + ' printed errors: ' + r.stderr);
      const lines = r.stdout.split(/\r?\n/).filter((l) => l.startsWith('CHECK|'));
      assert.ok(lines.length >= 3, mode + ' ran its checks: ' + r.stdout);
      for (const l of lines) { const p = l.split('|'); assert.equal(p[2], 'True', mode + ': ' + p[1] + ' ' + (p[3] || '')); }
      assert.match(r.stdout, /DONE/);
    };
    host('flow', 'flow', dataDir);
    for (const [screen, net] of [['risk'], ['win11'], ['open'], ['offline', OFFLINE]]) {
      const v = path.join(f.tmp, 'data-' + screen);
      fs.mkdirSync(v);
      host(screen, screen, v, net);
    }
    // No Windows 11 files installed: the card says so in the app's words.
    fs.mkdirSync(path.join(f.tmp, 'data-nofiles'));
    fs.mkdirSync(path.join(f.tmp, 'app2', 'Windows 11'), { recursive: true });
    host('no Windows 11 files', 'choose', path.join(f.tmp, 'data-nofiles'), ONLINE, path.join(f.tmp, 'app2'));
    // The same screens in the QAC app's look: the flow, the restart card, and nothing was updated.
    for (const mode of ['flow', 'done', 'norestore', 'hold']) {
      const v = path.join(f.tmp, 'data-qac-' + mode);
      fs.mkdirSync(v);
      if (mode === 'flow') fs.writeFileSync(path.join(v, 'update.json'), JSON.stringify({ version: 1, runs: [{ id: 'a', dryRun: false, programs: [{ name: 'CCleaner', id: 'Piriform.CCleaner', action: 'ignore', result: 'done' }] }] }));
      host('QAC look ' + mode, mode, v, ONLINE, null, 'qac');
    }
    const results = [await runs[0].start()].concat(await atMost(3, runs.slice(1).map((r) => r.start)));
    check(results[0], 'flow');
    // The window's background worker writes the run's technical log, and the saved run names it.
    const saved = JSON.parse(fs.readFileSync(path.join(dataDir, 'update.json'), 'utf8').replace(/^\uFEFF/, '')).runs.filter((x) => x.dryRun);
    assert.equal(saved.length, 1, 'the dry run was saved');
    assert.match(saved[0].log || '', /^update \d{4}-\d\d-\d\d \d{6}\.log$/);
    const logText = fs.readFileSync(path.join(dataDir, 'logs', saved[0].log), 'utf8');
    assert.match(logText, /^\uFEFFGuard & Guide: technical log of one update run\r\n/, 'it starts with a byte order mark, so Notepad reads it as UTF-8');
    assert.match(logText, /\r\nDry run  nothing is changed\r\n/);
    assert.match(logText, /  Result: done - Dry run: would run winget /);
    assert.match(logText, /  Finished\. Restart needed: (yes|no)\r\n$/);
    runs.forEach((r, i) => {
      if (r.label === 'flow') return;
      check(results[i], r.label);
      if (r.label.startsWith('QAC look ')) assert.match(results[i].stdout, /CHECK\|QAC look: /, r.label + ' checked its look');
    });
    for (const r of runs) for (const n of fs.readdirSync(r.out)) fs.copyFileSync(path.join(r.out, n), path.join(shots, n));
    // (Connected from a phone, or not connected: the window is smaller, and its pictures can be blank.)
    if (fs.readFileSync(path.join(shots, 'embed-loading.png')).readUInt32BE(16) < 1000) return t.skip('this screen is too small');
    for (const n of ['loading', 'choose', 'confirm', 'work', 'done', 'risk', 'win11', 'open', 'offline', 'qac-choose', 'qac-work', 'qac-done', 'qac-norestore']) {
      const b = fs.readFileSync(path.join(shots, 'embed-' + n + '.png'));
      assert.equal(b.subarray(1, 4).toString(), 'PNG', n);
      assert.ok(b.length > 8000, n + ' picture is not blank');
    }
  } finally { fs.rmSync(f.tmp, { recursive: true, force: true }); }
});

test('update screens: the question lists exactly what runs, choices stay with their program, nothing unchecked is called up to date, progress never goes back', { skip: !onWindows && 'Windows only', timeout: 300000 }, () => {
  const f = fixtures();
  try {
    const dir = path.join(f.tmp, 'host'), out = path.join(f.tmp, 'out'), data = path.join(f.tmp, 'data');
    for (const d of [dir, out, data]) fs.mkdirSync(d);
    fs.writeFileSync(path.join(dir, 'host.ps1'), EMBED_HOST, 'utf8');
    const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(dir, 'host.ps1'), '-Update', UPDATE, '-Apps', f.apps, '-Winget', f.winget, '-AppRoot', f.app, '-DataDir', data, '-Out', out, '-Mode', 'rules', '-Look', 'qac'],
      { encoding: 'utf8', timeout: 280000, env: Object.assign({}, process.env, { QAC_NET_URL: ONLINE }) });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.equal(r.stderr.trim(), '', r.stderr);
    const lines = r.stdout.split(/\r?\n/).filter((l) => l.startsWith('CHECK|'));
    assert.ok(lines.length >= 63, 'all checks ran: ' + lines.length + '\n' + lines.join('\n'));
    assert.deepEqual(lines.filter((l) => l.split('|')[2] !== 'True'), []);
    assert.match(r.stdout, /DONE/);
    if (process.env.QAC_SHOTS) for (const n of fs.readdirSync(out)) fs.copyFileSync(path.join(out, n), path.join(process.env.QAC_SHOTS, 'rules-' + n));
  } finally { fs.rmSync(f.tmp, { recursive: true, force: true }); }
});

// ------------------------------------------------------------ the audit's fixes (update step) --

// A stand-in for one of the update scripts: each line is a result line (@@QAC_CORE_STEP@@ and its JSON).
const stepScript = (lines, tail) => lines.map((l) => "Write-Output ('@@QAC_CORE_STEP@@' + '" + JSON.stringify(l).replace(/'/g, "''") + "')").concat(tail || []).join('\r\n');

test('update step: what a copied script says is true (stopped part-way, nothing to do, offline, firmware still running)', win, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-care-'));
  try {
    fs.mkdirSync(path.join(dir, 'update'));
    const put = (name, lines, tail) => fs.writeFileSync(path.join(dir, 'update', name), stepScript(lines, tail), 'utf8');
    // Stopped part-way: its last line is progress, then it throws (its error text is not shown).
    put('stale.ps1', [{ state: 'downloading', message: 'Downloading 2 of 5: 2026-12 Cumulative Update (40% of all)', progress: 0.4 }], ["throw 'Windows Update download failed (result code 4).'"]);
    put('noop.ps1', [{ state: 'running', message: 'Searching' }, { state: 'bypassed', message: 'Bypassed - Windows found no updates for this PC, including optional, Preview and Windows version updates.', progress: 1 }]);
    put('current.ps1', [{ state: 'done', message: 'Microsoft 365 Apps 16.0.1 is already up to date; Click-to-Run checked and found no newer version.', progress: 1 }]);
    put('nothing.ps1', [{ state: 'done', message: 'Lenovo: nothing was installed.' }]);
    // Only the drivers were looked for.
    put('later-bios.ps1', [{ state: 'bypassed', message: 'Bypassed - Dell found no driver updates. After the restart, run the updates again to look for BIOS updates.', restart_required: true }]);
    put('changed.ps1', [{ state: 'done', message: 'Microsoft 365 Apps installed version changed from 16.0.1 to 16.0.2. No restart is currently required.', progress: 1 }]);
    put('firmware.ps1', [{ state: 'attention', message: 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.' }]);
    put('installed.ps1', [{ state: 'attention', message: 'Installed 2 update(s); 1 need attention: Preview (Windows did not start it). Restart, then run setup again for anything Windows offers next.', restart_required: true }]);
    put('other.ps1', [{ state: 'attention', message: 'Dell driver updates ended with exit 3. Review them in Dell Command Update.' }]);
    const PARTLY = ['Dell driver updates are installed. The check for Dell BIOS updates did not finish. Run the updates again later.', 'HP installed eligible SoftPaqs, but other driver recommendations remain for later review.',
      'Lenovo: 2 installed, 1 need review. Run the updates again later.'];
    const NONE = ['Dell found no driver updates. The check for Dell BIOS updates did not finish. Run the updates again later.', 'Lenovo: 0 installed, 1 need review. Run the updates again later.'];
    PARTLY.concat(NONE).forEach((message, i) => put('partly' + i + '.ps1', [{ state: 'attention', message }]));
    // (After ten minutes the maker's script adds the second line, which does not name what it is about.)
    const FLASH = [{ state: 'running', message: 'Installing Dell BIOS, firmware and driver updates. This can take a while: leave the PC on and plugged in.' },
      { state: 'running', message: 'Dell update is taking longer than expected; still monitoring the vendor process. Do not interrupt or restart.' }];
    put('flashing.ps1', FLASH, ['exit 1']);
    put('later.ps1', FLASH.concat({ state: 'running', message: 'Installing Lenovo driver Audio.' }), ['exit 1']);
    // Still flashing at the step's time limit: left to finish.
    const pidFile = path.join(dir, 'flash.txt');
    put('slowflash.ps1', FLASH, ["Set-Content -Path '" + pidFile + "' -Value $PID", 'Start-Sleep -Seconds 120']);
    const run = (file, key, limit) => [
      "$t = @{ kind = 'office'; title = 'x'; state = 'running'; detail = ''; noop = $false }",
      "Invoke-QacCoreScript $t '" + key + "' '" + file + "' '' " + (limit || 60),
      "$s = $U.Run.steps[-1]",
      "'" + file + "|' + $s.state + '|' + $s.message + '|' + $t.state + '|' + $t.detail + '|' + $t.noop + '|' + [bool]$U.PowerHold + '|' + [bool]$t.leftAlone"];
    const r = psFile(coreInit(dir, dir) + [
      RUN, '$U.PowerHold = $false']
      .concat(run('stale.ps1', 'windows-updates'), run('later.ps1', 'drivers'), run('flashing.ps1', 'drivers'), '$U.PowerHold = $false', run('slowflash.ps1', 'drivers', 15),
        ["$id = [int](Get-Content '" + pidFile + "'); 'alive|' + [bool](Get-Process -Id $id -ErrorAction SilentlyContinue); Stop-Process -Id $id -Force"], '$U.PowerHold = $false', run('noop.ps1', 'windows-updates'), "'words|' + $s.words + '|' + ($s.words -ceq $t.detail)", run('current.ps1', 'office'), run('nothing.ps1', 'drivers'), run('later-bios.ps1', 'drivers'), run('changed.ps1', 'office'),
        ["$env:QAC_NET_URL = '" + OFFLINE + "'"],
        run('installed.ps1', 'windows-updates'), run('other.ps1', 'drivers'), ...PARTLY.concat(NONE).map((m, i) => run('partly' + i + '.ps1', 'drivers')), run('firmware.ps1', 'drivers')).join('\r\n'));
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const got = Object.fromEntries(r.stdout.trim().split(/\r?\n/).map((l) => l.split('|')).map((p) => [p[0], p.slice(1)]));
    const STOPPED = 'It stopped before it finished. Restart the PC, then run the update step again.';
    assert.deepEqual(got.words, ['Windows found no updates for this PC, including optional, Preview and Windows version updates.', 'True'], 'the words on screen are saved for History');
    assert.deepEqual(got['stale.ps1'], ['failed', STOPPED, 'failed', STOPPED, 'False', 'False', 'False'], 'never its last progress line as the result');
    // Stopped while BIOS or firmware work may have been going on: no "restart", and nothing offers one.
    assert.equal(got['flashing.ps1'][0], 'attention');
    assert.match(got['flashing.ps1'][3], /^A firmware update may still be finishing/);
    assert.equal(got['flashing.ps1'][5], 'True');
    assert.deepEqual(got['later.ps1'], got['stale.ps1'], 'stopped in a driver after it: only the work going on counts');
    assert.equal(got['slowflash.ps1'][0], 'attention');
    assert.match(got['slowflash.ps1'][1], /^Firmware update status is uncertain\. Do not restart or turn off this PC\. The update tool is still working\.$/);
    assert.deepEqual(got.alive, ['True'], 'a BIOS or firmware update is never cut off');
    assert.match(got['slowflash.ps1'][3], /^A firmware update may still be finishing/);
    assert.equal(got['slowflash.ps1'][5], 'True', 'still flashing at the time limit: nothing offers a restart');
    // Found nothing to do: done, marked as no change; update.json keeps the script's words, the window says them plainly.
    assert.deepEqual(got['noop.ps1'], ['done', 'Bypassed - Windows found no updates for this PC, including optional, Preview and Windows version updates.', 'done',
      'Windows found no updates for this PC, including optional, Preview and Windows version updates.', 'True', 'False', 'False']);
    assert.equal(got['current.ps1'][4], 'True', 'already up to date is no change');
    assert.equal(got['nothing.ps1'][4], 'True', 'nor is a run that installed nothing');
    assert.deepEqual(got['later-bios.ps1'].slice(4), ['True', 'False', 'True'], 'and BIOS updates that were not looked for are not called up to date');
    assert.equal(got['changed.ps1'][4], 'False', 'a new version is a change');
    // Offline at the end: installed updates and the firmware warning are kept; anything else is put down to the connection.
    assert.match(got['installed.ps1'][1], /^Installed 2 update\(s\); 1 need attention/);
    assert.equal(got['installed.ps1'][3], 'Installed 2 updates; 1 needs attention: Preview (Windows did not start it). Restart, then run the updates again for anything Windows offers next.');
    PARTLY.forEach((m, i) => assert.equal(got['partly' + i + '.ps1'][1], m));
    NONE.forEach((m, i) => assert.equal(got['partly' + (PARTLY.length + i) + '.ps1'][1], LOST, m));
    assert.equal(got['other.ps1'][1], LOST);
    assert.equal(got['other.ps1'][5], 'False');
    assert.match(got['firmware.ps1'][1], /^Firmware update status is uncertain/);
    assert.match(got['firmware.ps1'][3], /^A firmware update may still be finishing\. Leave this PC on and plugged in/);
    assert.equal(got['firmware.ps1'][5], 'True', 'nothing offers a restart afterwards');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

// The step for the PC maker's updates, run whole: the maker's tool and every contact with this PC are
// stood in for, so nothing is looked for, downloaded or installed.
const MAKER = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'vendor_driver_update.ps1');
const MAKER_MOCKS = '. \'' + CORE + '\'\r\n. \'' + MAKER + '\'\r\n' + String.raw`
$writeStep = ${'$'}{function:Write-DriverStep}
function Write-DriverStep { param($State, $Message, $RestartRequired = $false)
    & $writeStep -State $State -Message $Message -RestartRequired $RestartRequired
    if ($State -eq 'running') { $global:running += ,@([bool]$script:ApplyAttempted, $Message) }
    $global:last = @{ state = $State; text = (Get-PlainStepText $Message); restart = $RestartRequired } }
function Get-CurrentVendor { $global:maker }
function Get-VendorPower { $global:power }
function Get-PendingRestart { $global:pending }
function Get-OsBitLockerProtection { $global:lock }
function Start-Sleep { param($Seconds) }
`;
test('Dell and HP updates: what each answer of the maker\'s tool means, BIOS updates held back for a reason, and words that tell when BIOS work may be running', win, () => {
  const r = psFile(MAKER_MOCKS + String.raw`
function Invoke-DellToolPrepare { $true }
function Resolve-VendorExecutable { param($Vendor) if ($Vendor -eq 'HP') { 'C:\none\HPImageAssistant.exe' } else { 'C:\none\dcu-cli.exe' } }
function Assert-TrustedVendorExecutable { param($Vendor, $Path) }
function Test-DellSupportedVersion { param($Path) $true }
function Test-HpSupportedVersion { param($Path) $true }
function Get-VendorToolVersion { param($Path) [version]$global:tool }
function Remove-StaleDellInstallFolders { param($Vendor) }
function New-DellReportDirectory { param($Prefix, $Vendor) if ($Vendor -eq 'HP') { 'C:\none\QacCoreHP\Install-1' } else { throw 'no folder here' } }
function Remove-DellReportDirectory { param($Directory) if ($Directory) { $global:gone += $Directory } }
function Invoke-VendorProcess { param($Path, $Arguments, [switch]$Apply)
    $global:calls += $(if ($Apply) { 'apply ' } else { 'scan ' }) + ($Arguments -join ' ')
    $code, $global:codes = $global:codes
    [int]$code }
function Run($Name, $Maker, $Codes, $Lock = 'Off', $Pending = $false, $Power = 'ready', $Tool = '5.3.7') {
    $global:maker = $Maker; $global:codes = $Codes; $global:lock = $Lock; $global:pending = $Pending; $global:power = $Power; $global:tool = $Tool
    $global:calls = @(); $global:running = @(); $global:gone = @(); $script:ApplyAttempted = $false; $script:ScanStoppedCleanly = $false
    $exit = Invoke-DriverUpdate
    ConvertTo-Json -Compress -Depth 4 @{ name = $Name; exit = $exit; last = $global:last; calls = $global:calls; running = $global:running; gone = $global:gone; left = @($global:codes | Where-Object { $null -ne $_ }).Count } }
Run 'nothing' Dell @(500, 500)
Run 'installed' Dell @(0, 1)
Run 'all in' Dell @(0, 0, 500, 500)
Run 'busy afterwards' Dell @(0, 0, 3005, 500, 500)
Run 'restart first' Dell @(5)
Run 'restart first, at the install' Dell @(0, 5)
Run 'not covered' Dell @(7)
Run 'busy' Dell @(3005, 3005, 3005, 3005)
Run 'failed' Dell @(3000)
Run 'unplugged' Dell @(0) -Power unplugged
Run 'encrypted, nothing' Dell @(500, 500) -Lock On
Run 'encrypted, BIOS' Dell @(0, 0, 500, 0) -Lock On
Run 'encrypted, BIOS only' Dell @(500, 0) -Lock On
Run 'encrypted, not checked' Dell @(500, 3000) -Lock Unknown
Run 'encrypted, Dell at work' Dell @(500, 6, 6, 6, 6) -Lock On
Run 'encrypted, Dell at work at the install' Dell @(0, 3005) -Lock On
Run 'encrypted, Dell at work afterwards' Dell @(0, 0, 3005, 3005, 3005, 3005) -Lock On
Run 'Windows restart, nothing' Dell @(500, 500) -Pending $true
Run 'Windows restart, not checked' Dell @(500, 5) -Pending $true
Run 'Windows restart, BIOS' Dell @(500, 0) -Pending $true
Run 'Windows restart, Dell at work' Dell @(500, 3005, 3005, 3005, 3005) -Pending $true
Run 'battery' Dell @(0, 1) -Power battery
Run 'battery, BIOS' Dell @(500, 0) -Power battery
Run 'unplugged, BIOS' Dell @(500, 0) -Power unplugged
Run 'other maker' Unknown @()
Run 'HP nothing' HP @(256)
Run 'HP installed' HP @(0, 3010)
Run 'HP all in, older tool' HP @(0, 0, 256) -Tool '5.1.10'
Run 'HP not covered' HP @(4096)
Run 'HP encrypted, BIOS' HP @(0, 0, 256, 0) -Lock On
Run 'HP unplugged, BIOS' HP @(256, 0) -Power unplugged
Run 'HP uncertain' HP @(0, 3020)
'report=' + (@(Get-DellScanArguments -Types driver -ReportDirectory 'C:\ProgramData\QacCoreDell\Scan-1')[-1])
`);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.equal(r.stderr.trim(), '');
  const lines = r.stdout.trim().split(/\r?\n/);
  const got = Object.fromEntries(lines.filter((l) => l.startsWith('{')).map((l) => JSON.parse(l)).map((x) => [x.name, x]));
  const HOLD = 'A firmware update may still be finishing. Leave this PC on and plugged in for at least an hour before you restart it or turn it off.';
  const FIRST = 'An earlier Dell update needs a restart first. Restart the PC, then run the updates again.';
  // name: exit code, state, whether a restart is offered, the words.
  const want = {
    nothing: [0, 'bypassed', false, 'Dell found no BIOS, firmware or driver updates for this PC.'],
    installed: [0, 'done', true, 'Dell updates are installed. Restart the PC to finish them.'],
    'all in': [0, 'done', false, 'Dell ran its updates; a fresh Dell scan finds no BIOS, firmware, or driver updates left.'],
    'busy afterwards': [0, 'done', false, 'Dell ran its updates; a fresh Dell scan finds no BIOS, firmware, or driver updates left.'],
    'restart first': [2, 'attention', true, FIRST],
    'restart first, at the install': [2, 'attention', true, FIRST],
    'not covered': [0, 'bypassed', false, 'The Dell update tool does not cover this model. Its drivers come through Windows Update.'],
    busy: [70, 'attention', false, HOLD],
    failed: [2, 'attention', false, 'The Dell update tool could not look for updates. Check the internet connection, restart the PC, then run the updates again.'],
    unplugged: [2, 'attention', false, 'Dell updates need the PC to be plugged in. Plug it in, then run the updates again.'],
    'encrypted, nothing': [0, 'bypassed', false, 'Dell found no updates for this PC.'],
    'encrypted, BIOS': [2, 'attention', false, "Dell driver updates are installed. A BIOS or firmware update is also available. To be safe with drive encryption, get it with Dell Command | Update or from Dell's website."],
    'encrypted, BIOS only': [2, 'attention', false, "Dell found no driver updates. A BIOS or firmware update is also available. To be safe with drive encryption, get it with Dell Command | Update or from Dell's website."],
    'encrypted, not checked': [2, 'attention', false, 'Dell found no driver updates. The check for Dell BIOS updates did not finish. Run the updates again later.'],
    'encrypted, Dell at work': [70, 'attention', false, HOLD],
    'encrypted, Dell at work at the install': [70, 'attention', false, HOLD],
    'encrypted, Dell at work afterwards': [70, 'attention', false, HOLD],
    'Windows restart, nothing': [0, 'bypassed', true, 'Dell found no updates for this PC.'],
    'Windows restart, not checked': [0, 'bypassed', true, 'Dell found no driver updates. After the restart, run the updates again to look for BIOS updates.'],
    'Windows restart, BIOS': [2, 'attention', true, 'Dell found no driver updates. A BIOS or firmware update can be installed after a restart. Restart the PC, then run the updates again.'],
    'Windows restart, Dell at work': [70, 'attention', false, HOLD],
    battery: [0, 'done', true, 'Dell driver updates are installed. Restart the PC to finish them, then run the updates again to look for BIOS updates.'],
    'battery, BIOS': [2, 'attention', false, 'Dell found no driver updates. BIOS updates wait until the battery is at least half full. Leave the PC plugged in and run the updates again later.'],
    'unplugged, BIOS': [2, 'attention', false, 'Dell found no driver updates. A BIOS or firmware update needs the PC to be plugged in. Plug it in, then run the updates again.'],
    'other maker': [0, 'bypassed', false, "The maker's update tool does not cover this model. Its drivers come through Windows Update."],
    'HP nothing': [0, 'bypassed', false, 'HP found no BIOS, firmware or driver updates for this PC.'],
    'HP installed': [0, 'done', true, 'HP updates are installed. Restart the PC to finish them.'],
    'HP all in, older tool': [0, 'done', false, 'HP reports installation succeeded and no BIOS, firmware, or driver updates remain.'],
    'HP not covered': [0, 'bypassed', false, 'The HP update tool does not cover this model. Its drivers come through Windows Update.'],
    'HP encrypted, BIOS': [2, 'attention', false, "HP driver updates are installed. A BIOS or firmware update is also available. To be safe with drive encryption, get it with HP Image Assistant or from HP's website."],
    'HP unplugged, BIOS': [2, 'attention', false, 'HP found no driver updates. A BIOS or firmware update needs the PC to be plugged in. Plug it in, then run the updates again.'],
    'HP uncertain': [70, 'attention', false, HOLD]
  };
  assert.deepEqual(Object.keys(got), Object.keys(want));
  for (const [n, w] of Object.entries(want)) {
    const g = got[n];
    assert.deepEqual([g.exit, g.last.state, g.last.restart, g.last.text], w, n);
    assert.equal(g.left, 0, n + ': the tool is started as often as expected');
    // The caller goes by the last line: BIOS or firmware is named from an install that can include one on, never before.
    for (const [bios, text] of g.running) assert.equal(/BIOS|firmware/i.test(text), bios, n + ': ' + text);
    const applies = g.calls.filter((c) => c.startsWith('apply '));
    for (const c of applies) {
      if (n.startsWith('HP')) continue;
      assert.match(c, /-reboot=disable -autoSuspendBitLocker=disable -silent$/, n);
      assert.match(c, /encrypted|battery/.test(n) ? /-updateType=driver / : /-updateType=bios,firmware,driver /, n);
    }
  }
  assert.equal(got.unplugged.calls.length, 1, 'nothing is installed on battery');
  assert.equal(got['encrypted, BIOS'].calls[3], 'scan /scan -updateType=bios,firmware -silent', 'only looked for');
  assert.ok(lines.includes('report=-report=C:\\ProgramData\\QacCoreDell\\Scan-1\\DCUApplicableUpdates.xml'));
  // HP's tool downloads and runs its files in a folder of administrators only, deleted afterwards unless it may still be in use.
  const own = 'C:\\none\\QacCoreHP\\Install-1';
  for (const n of Object.keys(got).filter((x) => x.startsWith('HP'))) {
    for (const c of got[n].calls) {
      assert.ok(c.includes('/ReportFolder:' + own + ' /SoftPaqDownloadFolder:' + own + ' '), c);
      assert.equal(c.includes('/IgnoreGenericOsError'), n !== 'HP all in, older tool', c);
      assert.equal(/ \/InstallType:AutoInstallable \/Action:Install \/AutoCleanup/.test(c), c.startsWith('apply '), c);
    }
    assert.deepEqual(got[n].gone, n === 'HP uncertain' ? [] : [own], n);
  }
  assert.match(got['HP encrypted, BIOS'].calls[1], /\/Category:Drivers /);
  assert.match(got['HP encrypted, BIOS'].calls[3], /^scan .*\/Category:BIOS,Firmware .*\/Action:List/);
});

test('Dell\'s update tool: Microsoft .NET first, nothing removed or run before it is checked, and an older 5.x tool is used when that fails', win, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-dell-'));
  try {
    const r = psFile(MAKER_MOCKS + "$tmp = '" + dir + "'\r\n" + String.raw`
$testInstaller = ${'$'}{function:Test-DellToolInstaller}; $saveInstaller = ${'$'}{function:Save-DellToolInstaller}; $dotNet = ${'$'}{function:Test-DotNetDesktopRuntime}; $remove = ${'$'}{function:Remove-DellReportDirectory}
function Remove-StaleDellInstallFolders { param($Vendor) }
function New-DellReportDirectory { param($Prefix) $tmp }
function Remove-DellReportDirectory { param($Directory) }
function Resolve-VendorExecutable { param($Vendor) if ($global:have) { 'C:\none\dcu-cli.exe' } }
function Get-VendorToolVersion { param($Path) $global:have }
function Test-DellSupportedVersion { param($Path) $global:have.Major -eq 5 }
function Test-DellToolFilePresent { $false }
function Test-DellUniversalEdition { $global:universal }
function Test-DellToolRunning { $false }
$global:processor = 9
function Get-CimInstance { param($ClassName, $Property, $ErrorAction) if ($ClassName -ne 'Win32_Processor') { throw $ClassName }; [pscustomobject]@{ Architecture = [uint16]$global:processor } }
function Test-DotNetDesktopRuntime { $global:net }
function Remove-DellUniversalEdition { $global:did += 'remove the old edition'; 'removed' }
function Save-DellToolInstaller { param($Directory, $Maker = 'Dell') $global:did += "get $Maker"; if ($global:fails -eq "get $Maker") { throw 'no' }; $f = Join-Path $tmp "$Maker.exe"; Set-Content -LiteralPath $f -Value 'x'; $f }
function Test-DellToolInstaller { param($Path, $Stream, $Maker = 'Dell') $global:did += "check $Maker"; $global:fails -ne "check $Maker" }
function Invoke-DellToolInstaller { param($Path, $Lock, $Maker = 'Dell') $global:did += "run $Maker"; $Lock.Dispose()
    if ($global:fails -eq "run $Maker") { return 1603 }
    if ($Maker -eq 'Dell') { $global:have = [version]'5.7.2.0' } else { $global:net = $true }
    0 }
function Run($Name, $Have, $Net, $Universal, $Fails) {
    $global:have = $(if ($Have) { [version]$Have }); $global:net = $Net; $global:universal = $Universal; $global:fails = $Fails; $global:did = @(); $global:running = @(); $global:last = @{ state = ''; text = '' }
    $ok = Invoke-DellToolPrepare
    ConvertTo-Json -Compress @{ name = $Name; ok = $ok; did = $global:did; state = $global:last.state; text = $global:last.text } }
Run 'new PC' '' $false $true ''
Run 'current' '5.7.2.0' $false $false ''
Run 'no .NET, older tool' '5.4.0.0' $false $false 'get Microsoft'
Run 'no .NET' '' $false $true 'check Microsoft'
Run 'no download' '' $true $true 'get Dell'
Run 'wrong file' '' $true $true 'check Dell'
Run 'wrong file, older tool' '5.4.0.0' $true $false 'check Dell'
Run 'does not install, older tool' '5.4.0.0' $true $false 'run Dell'
Run 'does not install, 4.x tool' '4.9.0.0' $true $false 'run Dell'
$global:processor = 12
Run 'ARM' '' $false $true ''
Run 'ARM, with its own tool' '5.7.1.0' $false $false ''
# The real checks. A file that is not the pinned one, or not signed by its maker, never passes.
$f = Join-Path $tmp 'x.exe'; Set-Content -LiteralPath $f -Value 'x'
foreach ($maker in 'Dell', 'Microsoft') {
    $pin = $script:DellToolInstallers[$maker]
    "pin|$maker|$($pin.Url)|$($pin.Host)|$($pin.Sha256)|$($pin.Arguments)"
    $s = [IO.File]::OpenRead($f)
    "hash|$maker|" + (& $testInstaller -Path $f -Stream $s -Maker $maker)
    $pin.Sha256 = (Get-FileHash -LiteralPath $f).Hash
    "signature|$maker|" + (& $testInstaller -Path $f -Stream $s -Maker $maker)
    $s.Dispose()
    foreach ($url in "http://$($pin.Host)/x.exe", 'https://example.com/x.exe') { $pin.Url = $url; try { & $saveInstaller -Directory $tmp -Maker $maker; 'fetched' } catch { "address|$maker|refused" } }
}
foreach ($v in 'shared\Microsoft.WindowsDesktop.App\8.0.20', 'shared\Microsoft.WindowsDesktop.App\10.0.7', 'shared\Microsoft.NETCore.App\10.0.16', 'x64\shared\Microsoft.WindowsDesktop.App\10.0.10') {
    [void](New-Item -ItemType Directory -Path (Join-Path $tmp "dotnet\$v")); "net|$v|" + (& $dotNet -ProgramFiles $tmp) }
# Its own folders are deleted, read-only files too, with the folder around them once that is empty; no other folder is.
$root = Join-Path $tmp 'QacCoreHP'; $id = 'Install-' + ('0a' * 16)
[void](New-Item -ItemType Directory -Path "$root\$id\sp1", "$root\mine"); Set-Content -LiteralPath "$root\$id\sp1\a.txt" -Value 'x'; (Get-Item -LiteralPath "$root\$id\sp1\a.txt").IsReadOnly = $true
foreach ($d in "$root\mine", "$root\$id") { & $remove -Directory $d; "folders|" + ((Get-ChildItem -LiteralPath $root).Name -join ',') }
Remove-Item -LiteralPath "$root\mine"; [void](New-Item -ItemType Directory -Path "$root\$id"); & $remove -Directory "$root\$id"; "folders|" + (Test-Path -LiteralPath $root)
`);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.equal(r.stderr.trim(), '');
    const lines = r.stdout.trim().split(/\r?\n/);
    const got = Object.fromEntries(lines.filter((l) => l.startsWith('{')).map((l) => JSON.parse(l)).map((x) => [x.name, x]));
    const net = ['get Microsoft', 'check Microsoft', 'run Microsoft'], dell = ['get Dell', 'check Dell', 'run Dell'];
    assert.deepEqual([got['new PC'].ok, got['new PC'].did], [true, net.concat(['get Dell', 'check Dell', 'remove the old edition', 'run Dell'])]);
    assert.deepEqual([got.current.ok, got.current.did], [true, []]);
    assert.deepEqual([got['no .NET, older tool'].ok, got['no .NET, older tool'].did, got['no .NET, older tool'].state], [true, ['get Microsoft'], 'running'], 'the older tool does the job');
    assert.deepEqual([got['no .NET'].ok, got['no .NET'].did, got['no .NET'].state, got['no .NET'].text], [false, net.slice(0, 2), 'attention', 'Microsoft .NET, which Dell Command | Update needs, could not be installed. Check the internet connection, then run the updates again.']);
    assert.deepEqual([got['no download'].ok, got['no download'].did, got['no download'].text], [false, dell.slice(0, 1), 'Dell Command | Update could not be downloaded. Check the internet connection, then run the updates again.']);
    assert.deepEqual([got['wrong file'].ok, got['wrong file'].did, got['wrong file'].state], [false, dell.slice(0, 2), 'attention']);
    assert.match(got['wrong file'].text, /could not be confirmed that it is the right file from Dell, so it was not installed\. Run the updates again later\.$/);
    assert.deepEqual([got['wrong file, older tool'].ok, got['wrong file, older tool'].did], [true, dell.slice(0, 2)]);
    assert.deepEqual([got['does not install, older tool'].ok, got['does not install, older tool'].did], [true, dell]);
    assert.deepEqual([got['does not install, 4.x tool'].ok, got['does not install, 4.x tool'].state], [false, 'attention']);
    // The pinned files are for Intel and AMD processors.
    assert.deepEqual([got.ARM.ok, got.ARM.did, got.ARM.state, got.ARM.text], [false, [], 'attention', "This PC has an ARM processor. Dell has its own version of Dell Command | Update for it: get it from Dell's website, then run the updates again."]);
    assert.deepEqual([got['ARM, with its own tool'].ok, got['ARM, with its own tool'].did], [true, []]);
    const rows = (k) => lines.filter((l) => l.startsWith(k + '|')).map((l) => l.split('|').slice(1));
    for (const [maker, url, host, sha, args] of rows('pin')) {
      assert.equal(new URL(url).protocol + '//' + host, 'https://' + { Dell: 'dl.dell.com', Microsoft: 'download.microsoft.com' }[maker]);
      assert.equal(new URL(url).host, host);
      assert.match(sha, /^[0-9A-F]{64}$/);
      assert.match(args, /norestart$/, maker + ' never restarts the PC');
    }
    assert.deepEqual(rows('hash').concat(rows('signature')), [['Dell', 'False'], ['Microsoft', 'False'], ['Dell', 'False'], ['Microsoft', 'False']]);
    assert.deepEqual(rows('address'), [['Dell', 'refused'], ['Dell', 'refused'], ['Microsoft', 'refused'], ['Microsoft', 'refused']]);
    assert.deepEqual(rows('net').map((x) => x[1]), ['False', 'False', 'False', 'True'], '.NET Desktop Runtime 10.0.8 or later');
    assert.deepEqual(rows('folders'), [['Install-' + '0a'.repeat(16) + ',mine'], ['mine'], ['False']]);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('Dell\'s older edition is found and removed also when another program\'s entry has a damaged number; whatever cannot be read counts as there', win, () => {
  const r = psFile(MAKER_MOCKS + String.raw`
# Reading all entries at once fails then.
function Get-ItemProperty { throw (New-Object InvalidCastException 'Specified cast is not valid.') }
function Get-ChildItem { param($LiteralPath, $ErrorAction) if ($LiteralPath -like '*WOW6432Node*') { return }
    foreach ($e in $global:entries) { $k = [pscustomobject]@{ PSChildName = $e.Key; Values = $e }; $k | Add-Member ScriptMethod GetValue { param($Name) if ($this.Values['Broken']) { throw 'gone' }; $this.Values[$Name] } -PassThru } }
function Get-AppxPackage { param([switch]$AllUsers, $Name, $ErrorAction) }
function Get-AppxProvisionedPackage { param([switch]$Online, $ErrorAction) }
function Invoke-DellMsiRemove { param($ProductCode) $global:did += $ProductCode; $global:entries = @($global:entries | Where-Object { $_.Key -ne $ProductCode }); 0 }
$id = '{01234567-89AB-CDEF-0123-456789ABCDEF}'
$other = @{ Key = 'Other'; DisplayName = 'Other App'; EstimatedSize = [long]5 }
function Dell($Version, $Publisher = 'Dell Inc.') { @{ Key = $id; DisplayName = 'Dell Command | Update for Windows Universal'; Publisher = $Publisher; DisplayVersion = $Version; WindowsInstaller = 1 } }
foreach ($x in @('none', @($other)), @('old', @($other, (Dell '4.9.0'))), @('new', @((Dell '99.0'), $other)), @('not from Dell', @($other, (Dell '4.9.0' 'Someone'))), @('unreadable', @(@{ Key = 'x'; Broken = $true }))) {
    $global:entries = $x[1]; $global:did = @()
    $x[0] + '|' + (Test-DellUniversalEdition) + '|' + (Remove-DellUniversalEdition) + '|' + ($global:did -join ',')
}`);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), ['none|False|removed|', 'old|True|removed|{01234567-89AB-CDEF-0123-456789ABCDEF}', 'new|True|newer|', 'not from Dell|True|failed|', 'unreadable|True|failed|']);
});

test('a long BIOS or driver install: the words after ten minutes still tell whether BIOS work may be running', win, () => {
  const r = psFile(MAKER_MOCKS + String.raw`
$script:VendorApplyNoticeSeconds = 0
$ping = Join-Path $env:SystemRoot 'System32\PING.EXE'
function Get-CimInstance { param($ClassName, $Filter, $OperationTimeoutSec, $ErrorAction) if (-not $global:asked) { $global:asked = $true; throw 'busy' } }
foreach ($bios in $true, $false) {
    $script:ApplyAttempted = $bios; $global:asked = $false; $global:running = @()
    'exit=' + (Invoke-VendorProcess -Path $ping -Arguments '-n', '3', '127.0.0.1' -Apply)
    Wait-ForPossibleVendorProcess -Path 'C:\none\HPImageAssistant.exe'
    $global:running | ForEach-Object { 'said=' + $_[1] }
}`);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(r.stdout.trim().split(/\r?\n/).filter((l) => /^(exit|said)=/.test(l)), [
    'exit=0', 'said=Still installing Dell BIOS, firmware or driver updates. This can take a while: leave the PC on and plugged in.',
    'said=Making sure that the HP BIOS, firmware or driver updates have ended. Leave the PC on and plugged in.',
    'exit=0', 'said=Still installing Dell driver updates. This can take a while: leave the PC on and plugged in.',
    'said=Making sure that the HP driver updates have ended. Leave the PC on and plugged in.']);
});

test('Lenovo updates: BIOS updates are installed or named, a stop part-way keeps the count and the restart, and nothing downloaded is left behind', win, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-lenovo-'));
  try {
    const r = psFile(MAKER_MOCKS + ". '" + path.join(path.dirname(MAKER), 'lenovo_client_update.ps1') + "'\r\n$cache = '" + dir + "'\r\n" + String.raw`
$global:maker = 'Lenovo'
function Resolve-LenovoModule { 'C:\none\1.0.6\none.psd1' }
function Get-LenovoPayloadCacheRoot { $cache }
function Assert-LenovoProtectedDirectory { param($Path) }
function Test-ProtectedVendorTree { param($Directory) $true }
function Import-Module { param($Name, [switch]$Force) }
function Set-LnvUpdateConfiguration { param($MaxInstallerRuntime) $global:limit = $MaxInstallerRuntime.TotalMinutes }
function Get-LnvUpdate { [CmdletBinding()] param($ScratchDirectory, [switch]$FailUnsupportedDependencies)
    $global:warn | ForEach-Object { Write-Warning $_ }; if ($global:fault) { throw $global:fault }; $global:offer }
function Save-LnvUpdate { param($Package, $Path)
    $global:cached += @(Get-ChildItem -LiteralPath $Path).Count
    [void](New-Item -ItemType Directory -Path "$Path\$($Package.ID)"); Set-Content -LiteralPath "$Path\$($Package.ID)\a.exe" -Value 'x'; (Get-Item -LiteralPath "$Path\$($Package.ID)\a.exe").IsReadOnly = $true }
function Install-LnvUpdate { param($Package, $Path)
    $global:in += $Package.ID; if ($Package.Then) { $global:power = $Package.Then }
    [pscustomobject]@{ ID = $Package.ID; Success = ($Package.Why -eq ''); ExitCode = $Package.Code; PendingAction = $Package.Pending; FailureReason = $Package.Why } }
function P($Id, $Title, $Type, [int]$Reboot, $Pending = 'NONE', $Why = '', $Code = 0, $Then = '') {
    [pscustomobject]@{ ID = $Id; Title = $Title; Type = $Type; Category = 'x'; RebootType = $Reboot; IsApplicable = $true; IsInstalled = $false; Pending = $Pending; Why = $Why; Code = $Code; Then = $Then
        Installer = [pscustomobject]@{ Unattended = $true; Command = 'setup.exe -s' }; Files = @([pscustomobject]@{ Name = "$Id.exe"; AbsoluteLocation = "https://download.lenovo.com/pccbbs/mobiles/$Id.exe" }) } }
function Run($Name, $Offer, $Lock = 'Off', $Power = 'ready', $Warn = @(), $Fault = '') {
    $global:offer = $Offer; $global:lock = $Lock; $global:power = $Power; $global:warn = $Warn; $global:fault = $Fault; $global:pending = $false; $global:in = @(); $global:cached = @(); $global:running = @(); $script:ApplyAttempted = $false
    [void](New-Item -ItemType Directory -Force -Path "$cache\PayloadCache\left from before")
    $exit = Invoke-LenovoClientUpdate
    ConvertTo-Json -Compress -Depth 4 @{ name = $Name; exit = $exit; last = $global:last; in = $global:in; cached = $global:cached; left = @(Get-ChildItem -LiteralPath "$cache\PayloadCache").Count; running = @($global:running | ForEach-Object { $_[1] }) } }
$audio = P n3aaudio01 'Audio Driver' Driver 3
$video = P n3avideo02 'Video Driver' Driver 0
$bios = P n3auj37w 'BIOS Update Utility' BIOS 5 REBOOT_MANDATORY
Run 'BIOS' @($audio, $bios)
Run 'BIOS first' @($bios, $audio, $video)
Run 'encrypted' @($audio, $bios) -Lock On
Run 'restarts by itself' @((P tbt4dkkp2fw1014 'Dock Firmware' Firmware 1))
Run 'many by hand' @(1..9 | ForEach-Object { P "dock$_" "Thunderbolt Workstation Dock Firmware Update Utility $_" Firmware 1 })
Run 'only an app' @((P app01 'Hotkey Settings' Application 0))
Run 'battery' @($audio, $bios) -Power battery
Run 'driver needs a restart' @((P n3aaudio01 'Audio Driver' Driver 3 REBOOT_SUGGESTED), $video, $bios)
Run 'unplugged' @((P n3aaudio01 'Audio Driver' Driver 3 REBOOT_SUGGESTED '' 0 unplugged), $video)
Run 'unclear' @((P n3aaudio01 'Audio Driver' Driver 3 REBOOT_SUGGESTED), (P n3avideo02 'Video Driver' Driver 0 NONE RUNSPACE_DIED $null))
Run 'hung' @((P n3aaudio01 'Audio Driver' Driver 3 NONE PROCESS_KILLED_TIMELIMIT -1), $video)
Run 'full shutdown' @((P m4akt01 'Flash BIOS' BIOS 5 SHUTDOWN))
Run 'BIOS fails' @((P n3auj37w 'BIOS Update Utility' BIOS 5 NONE INSTALLER_FAILURE 1))
Run 'the longest result' @((P n3aaudio01 'Audio Driver' Driver 3 NONE INSTALLER_FAILURE 1), (P m4akt01 'Flash BIOS' BIOS 5 SHUTDOWN), $video) -Warn 'One package could not be read.'
# Lenovo's list for a model: its module warns when there is none, and may throw when nothing came of it.
$none = "No packages for computer model '80E5' could be retrieved from repository 'https://download.lenovo.com/catalog'"
$missing = 'WebException: The remote server returned an error: (404) Not Found.'
function Warnings($Why) { 'The repository did not contain either a ''80E5_Win11.xml'' or ''database.xml'' file to get packages from'
    "Could not get 80E5_Win11.xml: URL https://download.lenovo.com/catalog/80E5_Win11.xml is not reachable: $Why"; "Could not get database.xml: URL https://download.lenovo.com/catalog/database.xml is not reachable: $missing" }
Run 'no list' @() -Warn (Warnings $missing)
Run 'no list, thrown' @() -Warn (Warnings $missing) -Fault $none
Run 'an empty list' @() -Fault $none
Run 'list out of reach' @() -Warn (Warnings 'WebException: The operation has timed out.') -Fault $none
Run 'another fault' @() -Fault 'Something odd'
"limit=$global:limit"
`);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.equal(r.stderr.trim(), '');
    const lines = r.stdout.trim().split(/\r?\n/);
    const got = Object.fromEntries(lines.filter((l) => l.startsWith('{')).map((l) => JSON.parse(l)).map((x) => [x.name, x]));
    const VANTAGE = " Still to do in Lenovo Vantage, Lenovo's own app: ";
    const NONE = [0, 'bypassed', false, 'The Lenovo update tool does not cover this model. Its drivers come through Windows Update.', 0];
    const NOT_STARTED = [2, 'attention', false, 'The Lenovo updates could not start, so nothing was installed. Check the internet connection, restart the PC, then run the updates again.', 0];
    // name: exit code, state, whether a restart is offered, the words, how many were installed or tried.
    const want = {
      BIOS: [0, 'done', true, 'Lenovo: 2 installed. Restart the PC to finish.', 2],
      'BIOS first': [2, 'attention', true, 'Lenovo: 1 installed, 2 waiting. Restart the PC, then run the updates again.', 1],
      encrypted: [2, 'attention', false, 'Lenovo: 1 installed.' + VANTAGE + 'BIOS Update Utility.', 1],
      'restarts by itself': [2, 'attention', false, 'Lenovo: nothing was installed.' + VANTAGE + 'Dock Firmware.', 0],
      'many by hand': [2, 'attention', false, 'Lenovo: nothing was installed.' + VANTAGE + 'Thunderbolt Workstation Dock Firmware Update Utility 1 and 8 more.', 0],
      'only an app': [0, 'bypassed', false, 'Lenovo found no updates for this PC.', 0],
      battery: [2, 'attention', false, 'Lenovo: 1 installed, 1 waiting. Leave the PC plugged in until the battery is at least half full, then run the updates again.', 1],
      'driver needs a restart': [2, 'attention', true, 'Lenovo: 2 installed, 1 waiting. Restart the PC, then run the updates again.', 2],
      unplugged: [2, 'attention', true, 'Lenovo: 1 installed. The updates that are left need the PC to be plugged in. Plug it in, then run the updates again.', 1],
      unclear: [2, 'attention', true, 'Lenovo: 1 installed. One Lenovo driver gave no clear result, so the rest were not installed. Restart the PC, then run the updates again.', 2],
      hung: [2, 'attention', false, 'Lenovo: 1 installed, 1 did not install. Run the updates again later.', 2],
      'full shutdown': [2, 'attention', false, 'Lenovo: 1 installed. When the updates are done, shut the PC down from the Start menu, then turn it on again.', 1],
      'BIOS fails': [70, 'attention', false, 'A firmware update may still be finishing. Leave this PC on and plugged in for at least an hour before you restart it or turn it off.', 1],
      'the longest result': [2, 'attention', false, 'Lenovo: 1 installed, 1 did not install, 1 waiting, 1 could not be checked. When all is done, shut the PC down from the Start menu, turn it on again and run the updates again.', 2],
      'no list': NONE,
      'no list, thrown': NONE,
      'an empty list': NONE,
      'list out of reach': NOT_STARTED,
      'another fault': NOT_STARTED
    };
    assert.deepEqual(Object.keys(got), Object.keys(want));
    for (const [n, w] of Object.entries(want)) {
      const g = got[n];
      assert.deepEqual([g.exit, g.last.state, g.last.restart, g.last.text, g.in.length], w, n);
      assert.ok(g.cached.every((x) => x === 0), n + ': the files of the update before are gone');
      assert.equal(g.running[1], 'Looking for Lenovo updates. This can take a few minutes.');
      // As for Dell and HP: BIOS or firmware is named while one is installed, never while it is only fetched.
      for (const text of g.running) assert.equal(/BIOS|firmware/i.test(text), text.startsWith('Applying '), n + ': ' + text);
    }
    for (const n of ['encrypted', 'battery', 'driver needs a restart', 'hung', 'only an app']) assert.equal(got[n].left, 0, n + ': nothing is left behind');
    assert.equal(got.BIOS.left, 1, 'a staged BIOS update keeps its files until the restart');
    assert.ok(lines.includes('limit=30'), 'a driver installer that hangs is ended after half an hour');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('plain words: what Guard & Guide shows has no codes, package ids or specialist words', win, () => {
  const msgs = [
    'Bypassed - Windows found no updates for this PC, including optional, Preview and Windows version updates.',
    'Installed 1 update(s); 1 need attention: 2026-12 Cumulative Update (Download failed, 0x80070643). Restart, then run setup again for anything Windows offers next.',
    'No installed version change after 45 minutes while Office was updating (Office 16.0.1). Restart if needed; verify before handoff.',
    'HP installed eligible SoftPaqs, but other driver recommendations remain for later review.',
    'HP found recommendations but none qualified for AutoInstallable application (exit 256). Review manually.',
    'HP reports eligible SoftPaqs installed; restart is required. Recheck remaining recommendations afterward.',
    'Lenovo package n2ixr23w requests a full shutdown, not a restart. Inspect the vendor result before any power action.',
    'It did not finish (code 0x80070643).',
    'Its uninstaller finished (code -2147024891), but it is still installed. Remove it in Settings > Apps.',
    'Dell Command | Update is installed but its version or location could not be confirmed; review it manually and recheck.',
    'Dell driver updates ended with exit 3. Review them in Dell Command Update.',
    'Dell update operation ended (exit 1) and requires a restart to complete. Restart, then recheck.',
    'Lenovo driver r1abc23 failed (exit 5, the installer said no); continuing.',
    'Lenovo n2ixr23w needs AC power and a safe battery reserve; review manually.',
    'Dell Command | Update installer ended with exit code 1603. Recheck or update it manually.',
    'Dell Command Update is not a verified 5.x CLI. Update the utility before automatic servicing.',
    'Windows Update search was incomplete (result code 4). Check the network and Windows Update service, then retry.',
    'Windows Update could not search (0x80070422): the Windows Update service is switched off.',
    'Lenovo package n2ixr23w reported success with exit 0 but no restart action; verify in the vendor tool.',
    'Microsoft 365 Apps 16.0.1 is already up to date; Click-to-Run checked and found no newer version.',
    'Lenovo: 3 installed, 1 need review, 2 BIOS/firmware wait, 2 not eligible. Review: n2ixr23w, r1abc23.',
    'Lenovo driver r1abc23 failed (exit 5, INSTALLER_FAILURE); continuing.',
    'Lenovo update n2ixr23w did not start (DOWNLOAD_FAILED); nothing installed, continuing.',
    'Bypassed - Click-to-Run Office (Microsoft 365, 2021 or later) is not installed, so no Office change was needed.',
    "The Dell scan didn't finish, so nothing was installed. Run setup again to retry.",
    'Lenovo BIOS/firmware update n2ixr23w waits for BitLocker to be off; run setup again afterwards.',
    'Microsoft .NET, which Dell Command | Update needs, could not be installed. Check the internet connection, then run the updates again.'];
  const out = core([].concat(msgs.map((m) => "Get-TaskText '" + m.replace(/'/g, "''") + "'"), [
    "Get-TaskText 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'",
    "Get-TaskText 'Updated to 2.56.1.2'", "Get-TaskText 'iTunes is running (it may be hidden in the tray).'"]));
  assert.equal(out.length, msgs.length + 3);
  for (const s of out.slice(0, msgs.length + 1)) {
    assert.doesNotMatch(s, /Bypassed|handoff|SoftPaq|AutoInstallable|Click-to-Run|\bexit\b|code|0x[0-9a-f]|-214\d{7}|n2ixr23w|r1abc23|setup again|manually|recheck|\(s\)|vendor (tool|result)|  /i, s);
    assert.match(s, /^[A-Z]/, s);
    assert.doesNotMatch(s, /\. [a-z]/, 'every sentence starts with a capital: ' + s);
    assert.doesNotMatch(s, /Office Office|[A-Z]{3,}_[A-Z_]+|need review|not eligible|Review:/, s);
  }
  const said = (m) => out[msgs.indexOf(m)];
  assert.equal(said(msgs[6]), 'A Lenovo update needs a full shutdown instead of a restart. When the updates are done, shut the PC down from the Start menu, then turn it on again.');
  assert.equal(said(msgs[20]), 'Lenovo: 3 installed, 1 did not install, 2 BIOS or firmware updates waiting, 2 skipped.');
  assert.equal(said(msgs[21]), 'A Lenovo driver failed; continuing.');
  assert.equal(said(msgs[22]), 'A Lenovo update did not start; nothing installed, continuing.');
  assert.equal(said(msgs[23]), 'Office (Microsoft 365, 2021 or later) is not installed, so no Office change was needed.');
  assert.equal(said(msgs[24]), "The Dell scan didn't finish, so nothing was installed. Run the updates again.");
  assert.equal(said(msgs[25]), 'A Lenovo BIOS/firmware update waits for BitLocker to be off. Run the updates again afterwards.');
  assert.equal(said(msgs[26]), msgs[26]);
  assert.equal(out[1], 'Installed 1 update; 1 needs attention: 2026-12 Cumulative Update (Download failed). Restart, then run the updates again for anything Windows offers next.');
  assert.match(out[msgs.length], /^A firmware update may still be finishing\. Leave this PC on and plugged in for at least an hour before you restart it or turn it off\.$/);
  assert.equal(out[msgs.length + 1], 'Updated to 2.56.1.2');
  assert.equal(out[msgs.length + 2], 'iTunes is running (it may be hidden in the tray).', 'a name keeps its small letter');
});

// Functions from a file, loaded by name (the file itself is not run).
const fnsFrom = (file, names) => [
  "$ast = [Management.Automation.Language.Parser]::ParseFile('" + file.replace(/'/g, "''") + "', [ref]$null, [ref]$null)",
  "foreach ($n in '" + names.join("', '") + "') {",
  "  Invoke-Expression ($ast.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)).Extent.Text }"];

test('QAC done card: "installed" only for what changed; nothing to do says it was already up to date', win, () => {
  const ui = path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1');
  const r = psFile(["$ErrorActionPreference = 'Stop'", '. "' + CORE + '"'].concat(fnsFrom(ui, ['Get-Plural', 'Get-QacDoneLine', 'Get-NothingDone', 'Test-AnyDone'])).concat([
    "function T($kind, $state, $noop, $action) { @{ kind = $kind; state = $state; noop = $noop; item = @{ action = $action } } }",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'office' 'done' $true ''), (T 'windows' 'done' $true ''))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'program' 'done' $false 'update'), (T 'windows' 'done' $true ''))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'program' 'done' $false 'remove'), (T 'program' 'done' $true 'update'), (T 'windows' 'done' $false ''), (T 'office' 'done' $false ''))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'program' 'done' $true 'remove'))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'program' 'done' $false 'update'), (T 'program' 'skipped' $false 'update')) ' in 3 minutes'",
    "Get-QacDoneLine @((T 'program' 'skipped' $false 'update'), (T 'windows' 'done' $true '')) ' in 3 minutes'",
    // The updates are counted, not the steps: the scripts' own words, as the page shows them.
    "foreach ($x in 'Installed 5 update(s): A, B and C.', 'Installed 1 update(s): A.', 'Dell installed 3 updates; a fresh Dell scan finds no BIOS, firmware, or driver updates left.', 'Lenovo: 2 installed.', 'HP driver updates are installed.') { $t = T 'drivers' 'done' $false ''; $t.detail = Get-PlainStepText $x; Get-QacDoneLine @($t, (T 'program' 'done' $false 'update')) }",
    // Left to the work or school that manages the PC: never "up to date", nor "your updates are done".
    "$m = T 'windows' 'done' $true ''; $m.leftAlone = $true",
    "Get-NothingDone @((T 'office' 'done' $true ''), $m)",
    "Get-NothingDone @((T 'restore' 'done' $false ''), (T 'office' 'skipped' $false ''))",
    "'[' + (Get-NothingDone @((T 'program' 'done' $false 'update'), $m)) + (Get-NothingDone @((T 'office' 'done' $true ''), (T 'program' 'skipped' $false 'update'))) + (Get-NothingDone @((T 'restore' 'done' $false ''))) + ']'"]).join('\r\n'));
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), ['Everything was already up to date', '1 update installed', '2 updates installed and 1 program removed',
    'Everything was already up to date', 'Everything you chose is done', '1 update installed in 3 minutes, 1 skipped', 'Everything else was already up to date, 1 skipped',
    '6 updates installed', '2 updates installed', '4 updates installed', '3 updates installed', '2 updates installed', 'Below is why.', 'You skipped everything you chose.', '[]']);
  const src = fs.readFileSync(ui, 'utf8');
  assert.match(src, /\$S\.result\.restart -and -not \$win11 -and -not \$hold\) \{\r?\n\s+\$S\.BtnMain\.Content = 'Restart now'/, 'no "Restart now" while a firmware update may be running');
  assert.doesNotMatch(src, /This app then checks your computer again by itself/, 'nothing reopens the app after a restart, so it does not say so');
  // Opened again after a restart (or Windows 11 setup), the app checks only when asked.
  const reopen = src.split(/\r?\n/).filter((l) => /open this app again/.test(l));
  assert.ok(reopen.length >= 2, 'the restart and Windows 11 lines are found');
  for (const l of reopen) {
    assert.doesNotMatch(l, /checks your computer (again )?by itself|open this app again: it checks/, l);
    assert.match(l, /press Check again/, l);
  }
});

test('Office: open Office apps are named and asked to be closed; its words are plain and its last line is always a result', win, () => {
  const office = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'office_update.ps1');
  const r = psFile(fnsFrom(office, ['Get-OpenOfficeApps', 'Join-OfficeAppNames', 'Get-OfficeAppsOpenText']).concat([
    "$script:OfficeAppNames = [ordered]@{ WINWORD = 'Word'; EXCEL = 'Excel'; OUTLOOK = 'Outlook'; POWERPNT = 'PowerPoint' }",
    "function Get-Process { param([string[]]$Name, $ErrorAction) foreach ($n in 'OUTLOOK', 'WINWORD', 'notepad') { if ($Name -contains $n) { [pscustomobject]@{ ProcessName = $n } } } }",
    "(Get-OpenOfficeApps) -join ','",
    "Get-OfficeAppsOpenText -Names @('Word') -MinutesLeft 1",
    "Get-OfficeAppsOpenText -Names @(Get-OpenOfficeApps) -MinutesLeft 30",
    "Get-OfficeAppsOpenText -Names @('Word', 'Excel', 'Outlook') -MinutesLeft 0"]).join('\r\n'));
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), ['Word,Outlook',
    'Word is open. Save your work and close it so Office can finish updating. Waiting up to 1 more minute.',
    'Word and Outlook are open. Save your work and close them so Office can finish updating. Waiting up to 30 more minutes.',
    'Word, Excel and Outlook are open. Save your work and close them so Office can finish updating.']);
  const src = fs.readFileSync(office, 'utf8');
  assert.doesNotMatch(src, /handoff|retry the finishing step/, 'no specialist words');
  assert.match(src, /^trap \{/m, 'whatever stops it, its last line says so');
  assert.doesNotMatch(src, /\bthrow "\$officeName Click-to-Run/, 'a failed request ends with a result line, not an exception');
});

test('Office: a finished check is enough to be called up to date, an update gets its time, and a client that hangs holds nothing up', win, () => {
  const office = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'office_update.ps1');
  // This PC's own Office must never be started: the script starts it in the one way that is stood in for below.
  assert.doesNotMatch(fs.readFileSync(office, 'utf8'), /::Start|Start-Process|Invoke-Item|^\s*& /m);
  const r = psFile("$office = '" + office + "'\r\n" + String.raw`
# Office and the clock are stood in for: $c says at which second what happens.
function global:Test-Path { param($LiteralPath, $PathType) "$LiteralPath" -like '*OfficeC2RClient.exe' }
function global:Get-Process { param($Name, $ErrorAction) }
function global:Start-Sleep { param($Seconds) $global:t += $Seconds }
function global:New-Object {
    [CmdletBinding()] param([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)][object[]]$ArgumentList)
    if ($TypeName -like '*Process') {
        $p = [pscustomobject]@{ StartInfo = @{}; ExitCode = $global:c.exit }
        $p | Add-Member ScriptMethod Start { $i = $this.StartInfo; $global:client = (Split-Path -Leaf $i.FileName) + ' ' + $i.Arguments + '|' + $i.UseShellExecute + '|' + $i.CreateNoWindow }
        $p | Add-Member ScriptMethod WaitForExit { param($Milliseconds) $null -ne $global:c.exit } -PassThru
    } else { Microsoft.PowerShell.Utility\New-Object @PSBoundParameters } }
if ((New-Object Diagnostics.Process) -is [Diagnostics.Process]) { throw 'not the stand-in' }
function global:Get-ItemProperty { param($LiteralPath, $ErrorAction)
    $c = $global:c; $t = $global:t
    [pscustomobject]@{ ProductReleaseIds = 'O365ProPlusRetail'; OfficePackageVersion = $(if ($t -ge $c.done) { '16.0.2.2' } else { '16.0.1.1' })
        UpdateToVersion = $(if ($t -ge $c.found) { '16.0.2.2' }); ExecutingScenario = $(if ($t -ge $c.busyFrom -and $t -lt $c.busyTo) { 'UPDATE' })
        UpdateDetectionLastRunTime = $(if ($t -ge $c.checked) { '200' } else { $c.before }) } }
function Run($Name, $Case) {
    $global:c = @{ exit = 0; done = 99999; found = 99999; busyFrom = 0; busyTo = 0; checked = 99999; before = '100' }
    foreach ($k in $Case.Keys) { $global:c[$k] = $Case[$k] }
    $global:t = 0; $last = $null
    foreach ($l in @(& $office)) { if ("$l".StartsWith('@@QAC_CORE_STEP@@')) { $last = $l.Substring(17) | ConvertFrom-Json } }
    '{0}|{1}|{2}|{3}' -f $Name, [math]::Floor($global:t / 60), $last.state, $last.message }
Run 'current' @{ checked = 5 }
Run 'never checked before' @{ checked = 5; before = '' }
Run 'its check takes a while' @{ busyTo = 40; checked = 40 }
Run 'a late check' @{ busyFrom = 800; busyTo = 1000; checked = 1000 }
Run 'an update' @{ checked = 20; found = 30; done = 1500 }
Run 'an update that never ends' @{ checked = 20; found = 30 }
Run 'no check' @{ }
Run 'the client hangs' @{ exit = $null; found = 30; done = 600 }
Run 'the client fails' @{ exit = 5 }
$global:client
`);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.equal(r.stderr.trim(), '');
  const current = 'done|Microsoft 365 Apps 16.0.1.1 is already up to date; Click-to-Run checked and found no newer version.';
  const updated = 'done|Microsoft 365 Apps installed version changed from 16.0.1.1 to 16.0.2.2. No restart is currently required.';
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), [
    'current|2|' + current, 'never checked before|2|' + current, 'its check takes a while|2|' + current, 'a late check|18|' + current,
    'an update|25|' + updated,
    'an update that never ends|45|attention|Office did not finish updating within 45 minutes. Restart the PC, then run the updates again.',
    'no check|15|attention|Office did not start its update within 15 minutes. Close all Office apps (including Outlook), then run the updates again.',
    'the client hangs|10|' + updated,
    'the client fails|0|attention|Office could not start its update. Close all Office apps (including Outlook), check the internet connection, then run the updates again.',
    'OfficeC2RClient.exe /update user displaylevel=false forceappshutdown=false|False|True']);
});

test('Windows Update: whatever stops it part-way, its last line is a plain result, said once', win, () => {
  const wu = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'windows_update.ps1');
  const r = psFile(fnsFrom(wu, ['Get-WuaCause', 'Get-WuaStopText']).concat([
    "function E($msg, $hr) { @{ Exception = @{ Message = $msg; HResult = $(if ($hr) { $hr } else { -2146233087 }) } } }",
    "$script:Doing = 'download the updates'; Get-WuaStopText (E 'Exception from HRESULT')",
    "$script:Doing = 'install the updates'; Get-WuaStopText (E 'Windows Update installation exceeded its protected time limit and was asked to stop.')",
    "Get-WuaStopText (E 'Exception from HRESULT')",
    "Get-WuaStopText (E 'x' ([int]'0x80072EE7'))",
    "Get-WuaStopText (E 'x' ([int]'0x80070070'))",
    "Get-WuaStopText (E 'x' ([int]'0x80072F8F'))",
    "$script:Doing = 'check for updates'; Get-WuaStopText (E 'Something odd')"]).join('\r\n'));
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), [
    'Windows Update could not download the updates. Restart the PC, then run the updates again.',
    'Windows Update took too long and was stopped. Restart the PC, then run the updates again.',
    'Windows Update could not install the updates. Restart the PC, then run the updates again.',
    LOST,
    'Windows Update could not install the updates. The drive is too full. Free up some space, then run the updates again.',
    'Windows Update could not install the updates. ' + CLOCK,
    'Windows Update could not check for updates. Restart the PC, then run the updates again.']);
  const src = fs.readFileSync(wu, 'utf8');
  assert.match(src, /\} catch \{\r?\n(?:\s+#.*\r?\n)+\s+Write-Output \("Stopped: \{0\}" -f \$_\.Exception\.Message\)\r?\n\s+if \(-not \$script:ResultWritten\) \{\r?\n\s+try \{ Write-StepProgress -State 'attention'[^\n]*Get-WuaStopText[^\n]*\r?\n\s+\}\r?\n\s+throw\r?\n\}/);
});

test('hidden start: its folder is locked to SYSTEM, Administrators and this account; the account it runs as can only read it', win, () => {
  const got = core([
    "$h = Get-HiddenCommand (Join-Path $env:SystemRoot 'System32\\cmd.exe') '/c exit 0' 'S-1-5-19'",
    '$acl = Get-Acl -LiteralPath $h.dir',
    "'protected=' + $acl.AreAccessRulesProtected",
    "$me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value",
    "foreach ($rule in $acl.Access) { $sid = $rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value; if ($sid -eq $me) { $sid = 'ME' }; 'rule=' + $sid + ':' + $rule.FileSystemRights + ':' + $rule.AccessControlType }",
    "'vbs=' + (Test-Path -LiteralPath (Join-Path $h.dir 'run.vbs'))",
    'Remove-Item $h.dir -Recurse -Force']);
  assert.equal(got[0], 'protected=True', 'nothing is inherited from ProgramData');
  const rules = got.filter((l) => l.startsWith('rule=')).sort();
  assert.deepEqual(rules, ['rule=ME:FullControl:Allow', 'rule=S-1-5-19:ReadAndExecute, Synchronize:Allow', 'rule=S-1-5-18:FullControl:Allow', 'rule=S-1-5-32-544:FullControl:Allow'].sort());
  assert.ok(!rules.some((l) => /S-1-5-32-545|S-1-1-0|S-1-3-0/.test(l)), 'no rule for Users, Everyone or CREATOR OWNER');
  assert.equal(got[got.length - 1], 'vbs=True');
  const src = fs.readFileSync(CORE, 'utf8');
  assert.match(src, /\[IO\.FileMode\]::CreateNew/, 'run.vbs is made new, never one already there');
});
