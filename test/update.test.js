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
    '3 upgrades available.\r\n', 'utf8');
  fs.writeFileSync(path.join(tmp, 'export.json'), JSON.stringify({ Sources: [{ Packages: [{ PackageIdentifier: 'Git.Git' }, { PackageIdentifier: 'Microsoft.VCRedist.2015+.x64' }, { PackageIdentifier: 'tailscale.tailscale' }] }] }));
  fs.writeFileSync(path.join(tmp, 'winget.cmd'), '@echo off\r\nif "%1"=="upgrade" type "%~dp0table.txt"\r\nif "%1"=="export" copy /y "%~dp0export.json" %3 >nul\r\n');
  const script = path.join(tmp, 'run.ps1');
  fs.writeFileSync(script, [
    '. "' + path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1') + '"',
    "Initialize-Upd @{ Quiet = $true; Winget = '" + path.join(tmp, 'winget.cmd') + "' }",
    '$u = Get-WingetUpdates',
    '$out = @([string]@($u.list).Count)',
    'foreach ($x in $u.list) { $out += ($x.name + "|" + $x.id + "|" + $x.version + "|" + $x.available) }',
    '[Console]::Out.Write(($out -join [char]10))', ''].join('\r\n'), 'utf8');
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', timeout: 60000 });
  assert.equal(r.stderr.trim(), '');
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), ['3',
    'Git|Git.Git|2.55.0.3|2.56.1.2',
    'Tailscale|tailscale.tailscale|1.104.5|1.106.4',
    'Visual C++ x64|Microsoft.VCRedist.2015+.x64|14.50.0|14.52.0']);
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
    assert.match(out, /winget uninstall --id "Piriform\.CCleaner" --exact --silent --disable-interactivity/, 'winget knows CCleaner (it lists an update)');
    assert.ok(!/Evil|calc/.test(out), 'nothing from the plan is run');
    assert.match(out, /Remove jq\s+Dry run: would run winget uninstall --product-code "jqlang\.jq_Microsoft\.Winget\.Source_8wekyb3d8bbwe" --silent --disable-interactivity --accept-source-agreements\n/, 'a winget portable program: quietly, by its id');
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
    assert.match(out, /would run windows_update\.ps1 -Mode Install -BypassWsus(?! -IncludeDrivers)/);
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
const win = { skip: !onWindows && 'Windows only', timeout: 150000 };
const RUN = "$U.Run = @{ id = 'r'; steps = @(); programs = @(); restartNeeded = $false; finishedAt = '' }";

test('internet: checked with Windows\' test page, and connection error codes are said in words', win, () => {
  assert.deepEqual(core(['Test-Internet', "$env:QAC_NET_URL = '" + OFFLINE + "'", 'Test-Internet']), ['True', 'False']);
  const codes = ['0x8024402C', '0x80072EE7', '0x80072EFD', '0x80072EE2', '0x80072F8F', '0x80240438', '0x80244010', '0x80244016', '0x80244017', '0x8024401C', '0x80244022', '-2147012889'];
  const got = core(codes.map((c) => '(Get-ExitMeaning ([int]' + (c[0] === '-' ? c : "'" + c + "'") + ')).message'));
  assert.deepEqual(got, codes.map(() => LOST));
  // The Windows Update script says the same.
  const wu = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'windows_update.ps1');
  const said = core(["$ast = [Management.Automation.Language.Parser]::ParseFile('" + wu + "', [ref]$null, [ref]$null)",
    "$fn = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-WuaFailureReason' }, $true)",
    'Invoke-Expression $fn.Extent.Text',
    "Get-WuaFailureReason @{ Exception = @{ HResult = [int]'0x80072EE7' } }"]);
  assert.deepEqual(said, [LOST]);
});

// Offers only Windows Settings lists, with Windows' update engine stood in for: what the person
// sees is plain words (never an ID or Windows' own reason names), an offer Windows holds with no
// progress, or whose percentage stops moving, is left after a while so the step finishes, and one
// whose download keeps moving is not.
test('Windows Settings offers: plain words, a held or frozen offer does not hold up the step, a moving download is waited for', win, () => {
  const wu = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'windows_update.ps1').replace(/'/g, "''");
  const r = psFile([
    "$ast = [Management.Automation.Language.Parser]::ParseFile('" + wu + "', [ref]$null, [ref]$null)",
    "foreach ($n in 'Get-UpdateShortTitle', 'Get-SettingsReasonText', 'Get-SettingsProgressMessage', 'Get-SettingsOfferTitle', 'Get-SettingsUpdateState', 'Watch-SettingsOffers') {",
    "  Invoke-Expression ($ast.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)).Extent.Text }",
    '$global:said = New-Object Collections.ArrayList',
    'function Write-StepProgress { param($State, $Progress, $Message) [void]$global:said.Add($Message) }',
    '$m = New-Object PSObject',
    '$m | Add-Member ScriptMethod GetApplicableUpdates { , @($global:offer) }',
    '$m | Add-Member ScriptMethod GetMostRecentCompletedUpdates { param($n) , @() }',
    'function New-Outcome { @{ Installed = New-Object Collections.Generic.List[string]; Pending = New-Object Collections.Generic.List[string]; Failed = New-Object Collections.Generic.List[string]; Restart = $false } }',
    // 1. Held: Windows says someone is using the PC, the name has not loaded, nothing moves.
    "$global:offer = [pscustomobject]@{ UpdateId = 'a6bcbeb7-f8b5-434c-a241-e582334d25fe:200'; Title = ''; AttentionRequiredInfo = [pscustomobject]@{ Reason = 'UserEngaged' }; CurrentAction = ''; ActionResult = $null; ActionProgress = $null }",
    '$o = New-Outcome; $t0 = Get-Date',
    'Watch-SettingsOffers -Manager $m -Administrator $null -Offers @($global:offer) -Deadline ([DateTime]::UtcNow.AddMinutes(5)) -Outcome $o -PollSeconds 1 -StallSeconds 3',
    "'held secs ok=' + ((((Get-Date) - $t0).TotalSeconds -ge 3) -and (((Get-Date) - $t0).TotalSeconds -lt 30))",
    "foreach ($s in $global:said) { 'said: ' + $s }",
    "foreach ($p in $o.Pending) { 'pending: ' + $p }",
    // 2. Downloading, stuck at the same percentage for longer than the stall time: left then, not at the deadline.
    "$global:said.Clear(); $global:offer = [pscustomobject]@{ UpdateId = 'b1:1'; Title = '2026-12 Cumulative Update Preview for Windows 11'; AttentionRequiredInfo = [pscustomobject]@{ Reason = 'None' }; CurrentAction = 'Download'; ActionResult = $null; ActionProgress = [pscustomobject]@{ Action = 'Download'; Progress = 0.4 } }",
    '$o = New-Outcome; $t0 = Get-Date',
    'Watch-SettingsOffers -Manager $m -Administrator $null -Offers @($global:offer) -Deadline ([DateTime]::UtcNow.AddMinutes(5)) -Outcome $o -PollSeconds 1 -StallSeconds 3',
    // A percentage on screen: Windows may still be working, so it is given twice the stall time.
    "'frozen secs ok=' + ((((Get-Date) - $t0).TotalSeconds -ge 6) -and (((Get-Date) - $t0).TotalSeconds -lt 30))",
    "foreach ($p in $o.Pending) { 'pending: ' + ($p -replace 'for \\d+ seconds', 'for N seconds') }",
    // 3. Downloading and moving every poll: waited for until the deadline, longer than the stall time.
    "$global:offer = [pscustomobject]@{ UpdateId = 'b1:1'; Title = '2026-12 Cumulative Update Preview for Windows 11'; AttentionRequiredInfo = [pscustomobject]@{ Reason = 'None' }; CurrentAction = 'Download'; ActionResult = $null; ActionProgress = [pscustomobject]@{ Action = 'Download'; Progress = 0.1 } }",
    "$m | Add-Member -Force ScriptMethod GetApplicableUpdates { $global:offer.ActionProgress.Progress = [math]::Min(0.99, $global:offer.ActionProgress.Progress + 0.01); , @($global:offer) }",
    '$o = New-Outcome; $t0 = Get-Date',
    'Watch-SettingsOffers -Manager $m -Administrator $null -Offers @($global:offer) -Deadline ([DateTime]::UtcNow.AddSeconds(7)) -Outcome $o -PollSeconds 1 -StallSeconds 2',
    "'download waited=' + (((Get-Date) - $t0).TotalSeconds -ge 6)",
    "foreach ($p in $o.Pending) { 'pending: ' + ($p -replace '\\d+%', 'N%') }",
    // 4. Every reason Windows can give is said in words, never by its own name.
    "$names = 'None','SeekerUpdate','ReadyToReboot','NeedNonMeteredNetwork','NeedUserAgreementForMeteredNetwork','NeedNetwork','NeedMoreSpace','BatterySaverEnabled','NeedUserInteraction','NeedUserAgreementForPolicy','CompatibilityError','NeedUserInteractionForEula','NeedUserInteractionForCta','Regulated','ExternalReboot','OtherUpdate','BlockedByProvider','BlockedByPostRebootFailure','UserEngaged','BlockedByBattery','Exclusivity','BlockedBySerialization','ConflictClass','BlockedByAdminApproval','BlockedByTooManyAttempts','BlockedByFailure','Demotion','BlockedByActiveHours','ScheduledForMaintenance','PolicyScheduledInstallTime','BlockedByOobe','DeferredDuringOobe','DeferredForSustainableTime','BlockedByAppClose','BlockedByAppRestart','OtherUpdateReverting','RepairInProgress','WaitingForLeadingUpdate','Undefined','SomethingNew'",
    "'raw reasons=' + @($names | Where-Object { (Get-SettingsReasonText $_) -cmatch '[a-z][A-Z]' }).Count",
  ].join('\r\n'));
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const out = r.stdout.trim().split(/\r?\n/);
  assert.deepEqual(out, [
    'held secs ok=True',
    'said: Windows Settings: An optional Windows update (Windows waits until it thinks nobody is using the computer).',
    'pending: An optional Windows update (Windows did not start it: Windows waits until it thinks nobody is using the computer. Install it later from Settings > Windows Update > Download & install)',
    'frozen secs ok=True',
    'pending: 2026-12 Cumulative Update Preview for Windows 11 (its download stayed at 40% for N seconds; Windows may finish it by itself, or install it later from Settings > Windows Update)',
    'download waited=True',
    'pending: 2026-12 Cumulative Update Preview for Windows 11 (still downloading in Windows Update, N%; it continues in the background)',
    'raw reasons=0']);
  assert.doesNotMatch(r.stdout, /a6bcbeb7|UserEngaged/, 'no IDs or Windows\' own names');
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

test('skip: the running program is stopped with what it started; waiting ones are recorded as chosen', win, () => {
  const got = core([
    // Running: a stand-in that starts another process and waits.
    "$t = @{ stage = ''; skip = ''; newsAt = $null }",
    "$rs = [runspacefactory]::CreateRunspace(); $rs.Open(); $k = [powershell]::Create(); $k.Runspace = $rs",
    "[void]$k.AddScript({ param($t) Start-Sleep -Seconds 4; $t.skip = 'skip' }).AddArgument($t); [void]$k.BeginInvoke()",
    "$t0 = Get-Date",
    "$r = Invoke-Watched $t (Join-Path $env:SystemRoot 'System32\\cmd.exe') '/c ping -n 87 127.0.0.1' 120",
    "'skipped={0} quick={1}' -f $r.skipped, (((Get-Date) - $t0).TotalSeconds -lt 60)",
    'Start-Sleep -Seconds 2',
    "'left=' + @(Get-CimInstance Win32_Process -Filter \"Name='PING.EXE'\" | Where-Object { $_.CommandLine -match '-n 87 ' }).Count",
    // Waiting: skipped and ignored before their turn; "Ignore" chosen on the first screen.
    "$U.Ignores = @(@{ name = 'Three'; id = 'x.Three'; version = '1'; available = '2' })",
    "$plan = @{ programs = @(@{ name = 'One'; id = 'x.One'; action = 'update' }, @{ name = 'Two'; id = 'x.Two'; action = 'update' }) }",
    "function New-VerifiedRestorePoint($D) { @{ ok = $true; message = 'Made a restore point'; help = '' } }",
    '$tasks = Get-PlanTasks $plan @{}',
    "$tasks[1].skip = 'skip'; $tasks[2].skip = 'ignore'",
    '[void](Invoke-Plan $tasks @{} $null)',
    "foreach ($x in $tasks) { $x.state + '|' + $x.detail }",
    "(Get-Content (Join-Path $U.DataDir 'update.json') -Raw | ConvertFrom-Json).runs[0].programs | ForEach-Object { $_.name + '|' + $_.action + '|' + $_.result + '|' + $_.message }",
    "(New-Object Collections.ArrayList) | Out-Null"]);
  assert.deepEqual(got, ['skipped=True quick=True', 'left=0', 'done|Made a restore point', 'skipped|Skipped', 'skipped|Ignored: not suggested again',
    'Three|ignore|done|Ignored: not suggested again', 'One|update|skipped|Skipped', 'Two|ignore|done|Ignored: not suggested again']);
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
    "Set-Content -Path (Join-Path $dir 'err.cmd') -Value '@exit /b 1' -Encoding ascii",
    "Set-Content -Path (Join-Path $dir 'none.cmd') -Value '@echo No installed package found matching input criteria.', '@exit /b 0' -Encoding ascii",
    "foreach ($n in 'bad', 'err', 'none') { $U.Winget = Join-Path $dir ($n + '.cmd'); [string](Get-WingetUpdates).ok }",
    "$apps = @(@{ name = 'Microsoft Windows Application Compatibility Fix Database'; publisher = ''; canRemove = $true; scope = 'machine' },",
    "  @{ name = 'Some Fix'; publisher = ''; canRemove = $true; scope = 'machine'; system = (Test-SystemPart '%windir%\\System32\\sdbinst.exe -u \"x.sdb\"' '{1}.sdb') })",
    "foreach ($r in (Get-Choices $apps @() (Get-ProgramReview $apps))) { '{0}|{1}|{2}|{3}|{4}' -f $r.name, $r.canRemove, $r.suggested, $r.system, $r.lock }"]);
  assert.deepEqual(got, ['False', 'False', 'True',
    'Microsoft Windows Application Compatibility Fix Database|False|False|True|Windows and other programs need it.',
    'Some Fix|False|False|True|Windows and other programs need it.']);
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
  assert.deepEqual(by.AnyDesk, { kind: 'remote', verdict: 'ask', canUpdate: 'True', action: 'keep' }, 'a remote-control app: the person decides');
  assert.deepEqual(by['Mystery Tool'], { kind: 'unknown', verdict: 'ask', canUpdate: 'True', action: 'keep' }, 'no maker listed: the person decides');
  assert.deepEqual(by['Free VPN Pro'], { kind: 'flag', verdict: 'ask', canUpdate: 'True', action: 'keep' }, 'an unusual program: the person decides');
  assert.deepEqual(by.CCleaner, { kind: 'flag', verdict: 'remove', canUpdate: 'True', action: 'keep' }, 'suggested for removal: nothing is done unless chosen');
  assert.deepEqual(by['WinRAR 5.00 (64-bit)'], { kind: 'old', verdict: 'update', canUpdate: 'True', action: 'update' }, 'old software an update fixes: ticked, as the report says "update"');
  assert.deepEqual(by['Teams Machine-Wide Installer'], { kind: 'old', verdict: 'remove', canUpdate: 'False', action: 'keep' }, 'retired: never offered an update');
  assert.deepEqual(by.Git, { kind: '', verdict: '', canUpdate: 'True', action: 'update' });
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
  assert.match(uw, /if \(\$Facts\.support -eq 'no'\) \{ \$wuDesc = 'Updates and drivers from Microsoft\. This Windows no longer gets security fixes\.' \}/, 'no security fixes promised by a Windows that gets none');
  assert.match(uw, /if \(\$Facts\.office -and \$Facts\.officeRetired\) \{[^}]*'Microsoft Office' 'This version no longer gets security fixes, so there is nothing to update\.[^']*' \$false \$true/, 'a retired Office\'s step starts off and says why');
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

test('open programs: only the program\'s own processes count, and "Close it for me" closes them', win, () => {
  const got = core([
    "$mk = { param($id, $n, $s) [pscustomobject]@{ ProcessId = $id; Name = $n; SessionId = $s; ExecutablePath = 'C:\\Apps\\EA\\' + $n } }",
    "$all = @((& $mk 11 'EADesktop.exe' 1), (& $mk 12 'EABackgroundService.exe' 0), (& $mk 13 'EACefSubProcess.exe' 1), (& $mk 14 'EALocalHostSvc.exe' 1), (& $mk 15 'Link2EA.exe' 0))",
    "@(Select-AppProcesses $all 'C:\\Apps\\EA' @{ 12 = $true } | ForEach-Object { $_.Name }) -join ','",
    // A real program in its own folder, with a helper beside it.
    "$app = Join-Path $dir 'app'; [void](New-Item -ItemType Directory $app)",
    "Copy-Item (Join-Path $env:SystemRoot 'System32\\PING.EXE') (Join-Path $app 'MyApp.exe')",
    "Copy-Item (Join-Path $env:SystemRoot 'System32\\PING.EXE') (Join-Path $app 'MyAppHelper.exe')",
    "$a = Start-Process (Join-Path $app 'MyApp.exe') '-n 60 127.0.0.1' -WindowStyle Hidden -PassThru",
    "$h = Start-Process (Join-Path $app 'MyAppHelper.exe') '-n 60 127.0.0.1' -WindowStyle Hidden -PassThru",
    'function Get-ProgramFolder($E) { $app }',
    "$t = @{ skip = ''; canClose = $false; closeRequest = $true; detail = ''; percent = $null; newsAt = $null }",
    "Wait-ProgramClosed $t @{} 'My app'",
    "'{0} {1} {2}' -f $a.HasExited, $h.HasExited, $t.detail",
    'Stop-Process -Id $h.Id -Force; $h.WaitForExit(5000) | Out-Null']);
  assert.deepEqual(got, ['EADesktop.exe', 'True False Closing My app.']);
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
    'attention|Its installer ran, but the version did not change. Open Other Tool and let it finish updating, or update it from inside the program.']);
});

test('Windows 11: the same answer as the app\'s engine, and an unsupported PC is labelled', win, () => {
  const E = require('../apps/core/app/engine.js');
  const cases = [['Intel(R) Core(TM) i7-7700HQ CPU @ 2.80GHz', true, '2.0', 16, 500, false],
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 8, 250, false], ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', false, '', 8, 250, false],
    ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '1.2', 8, 250, false], ['Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz', true, '2.0', 2, 32, true],
    ['AMD Ryzen 5 1600 Six-Core Processor', true, '2.0', 16, 500, false], ['AMD Ryzen 7 5800X', true, '2.0', 16, 500, false],
    ['Intel(R) Xeon(R) CPU E5-1650', true, '2.0', 16, 500, false], ['Intel(R) Core(TM)2 Duo CPU E8400', true, '2.0', 8, 500, false]];
  const want = cases.map(([cpu, present, version, ramGB, diskSizeGB, legacy]) => E.win11Eligibility({
    win11: { indicators: [] }, security: { tpm: { present, version } }, device: { cpu, ramGB, firmwareMode: legacy ? 'Legacy BIOS' : 'UEFI' }, storage: { system: { diskSizeGB } } }).verdict);
  const got = core(cases.map(([cpu, present, version, ram, disk, legacy]) => "(Get-Win11Eligibility '" + cpu + "' $" + present + " '" + version + "' " + ram + ' ' + disk + ' $' + legacy + ' @()).verdict'));
  assert.deepEqual(got, want);
  assert.equal(got[0], 'no', 'the 7th-generation laptop');
  const titles = core(["foreach ($v in 'no', 'yes') { @((Get-PlanTasks @{ win11 = $true; programs = @() } @{ windows10 = $true; win11 = @{ label = 'x' }; win11Verdict = $v }) | Where-Object { $_.kind -ne 'restore' })[0].title }"]);
  assert.deepEqual(titles, ['Start the upgrade to Windows 11 (not officially supported on this PC, but it will be installed)', 'Start the upgrade to Windows 11']);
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
$w.Width = 1100; $w.Height = 760; $w.WindowStartupLocation = 'Manual'; $w.Left = -20000; $w.Top = -20000; $w.ShowInTaskbar = $false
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
Check 'returns at once' ($back -lt 3) ('' + [int]$back + ' s')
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
    Check 'OnFinished with run and restart' ($script:finished -and $script:finished.run -and $script:finished.ContainsKey('restart')) ($script:finished.Keys -join ',')
    $file = [IO.Path]::Combine($DataDir, 'update.json')
    $doc = [IO.File]::ReadAllText($file) | ConvertFrom-Json
    Check 'update.json in the data folder' ([IO.File]::Exists($file) -and @($doc.runs).Count -eq 2) ('runs=' + @($doc.runs).Count)
    Check 'no top-level window besides the host' ($app.Windows.Count -eq 1) (@($app.Windows | ForEach-Object { $_.GetType().Name + ':' + $_.Title + ':' + $_.Content }) -join ';')
    Check 'done text names the app' ($S.NextText.Text -notmatch '${OLD_UI_PHRASES}' -and $S.NextText.Text -match 'checks your computer|press Check again') $S.NextText.Text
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
        Check 'QAC look: a firmware update that may be running: leave the PC on, no Restart now' ($all -contains 'Leave this PC on' -and $all -notcontains 'Restart to finish' -and $S.BtnMain.Content -eq 'Continue' -and -not $S.BtnSecond.IsVisible -and $S.NextText.Text -notmatch 'Restart the PC') ($all -join ' | ')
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

test('embedded mode: the update screens run inside another window (choose, confirm, work, done), nothing opens on its own', { skip: !onWindows && 'Windows only', timeout: 400000 }, async () => {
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
    for (const n of ['loading', 'choose', 'confirm', 'work', 'done', 'risk', 'win11', 'open', 'offline', 'qac-choose', 'qac-work', 'qac-done', 'qac-norestore']) {
      const b = fs.readFileSync(path.join(shots, 'embed-' + n + '.png'));
      assert.equal(b.subarray(1, 4).toString(), 'PNG', n);
      assert.ok(b.length > 8000, n + ' picture is not blank');
    }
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
    put('changed.ps1', [{ state: 'done', message: 'Microsoft 365 Apps installed version changed from 16.0.1 to 16.0.2. No restart is currently required.', progress: 1 }]);
    put('firmware.ps1', [{ state: 'attention', message: 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.' }]);
    put('installed.ps1', [{ state: 'attention', message: 'Installed 2 update(s); 1 need attention: Preview (Windows did not start it). Restart, then run setup again for anything Windows offers next.', restart_required: true }]);
    put('other.ps1', [{ state: 'attention', message: 'Dell driver updates ended with exit 3. Review them in Dell Command Update.' }]);
    put('flashing.ps1', [{ state: 'running', message: 'Applying Dell BIOS, firmware, and driver updates; required vendor dependencies may also be installed.' }], ['exit 1']);
    // Still flashing when the step's time limit stops it.
    put('slowflash.ps1', [{ state: 'running', message: 'Applying Dell BIOS, firmware, and driver updates; required vendor dependencies may also be installed.' }], ['Start-Sleep -Seconds 60']);
    const run = (file, key, limit) => [
      "$t = @{ kind = 'office'; title = 'x'; state = 'running'; detail = ''; noop = $false }",
      "Invoke-QacCoreScript $t '" + key + "' '" + file + "' '' " + (limit || 60),
      "$s = $U.Run.steps[-1]",
      "'" + file + "|' + $s.state + '|' + $s.message + '|' + $t.state + '|' + $t.detail + '|' + $t.noop + '|' + [bool]$U.PowerHold"];
    const r = psFile(coreInit(dir, dir) + [
      RUN, '$U.PowerHold = $false']
      .concat(run('stale.ps1', 'windows-updates'), run('flashing.ps1', 'drivers'), '$U.PowerHold = $false', run('slowflash.ps1', 'drivers', 3), '$U.PowerHold = $false', run('noop.ps1', 'windows-updates'), run('current.ps1', 'office'), run('changed.ps1', 'office'),
        ["$env:QAC_NET_URL = '" + OFFLINE + "'"],
        run('installed.ps1', 'windows-updates'), run('other.ps1', 'drivers'), run('firmware.ps1', 'drivers')).join('\r\n'));
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const got = Object.fromEntries(r.stdout.trim().split(/\r?\n/).map((l) => l.split('|')).map((p) => [p[0], p.slice(1)]));
    const STOPPED = 'It stopped before it finished. Restart the PC, then run the update step again.';
    assert.deepEqual(got['stale.ps1'], ['failed', STOPPED, 'failed', STOPPED, 'False', 'False'], 'never its last progress line as the result');
    // Stopped while BIOS or firmware work may have been going on: no "restart", and nothing offers one.
    assert.equal(got['flashing.ps1'][0], 'attention');
    assert.match(got['flashing.ps1'][3], /^A firmware update may still be finishing/);
    assert.equal(got['flashing.ps1'][5], 'True');
    assert.equal(got['slowflash.ps1'][0], 'attention');
    assert.match(got['slowflash.ps1'][1], /^Firmware update status is uncertain\. Do not restart or turn off this PC\. The update tool was stopped part-way\.$/);
    assert.match(got['slowflash.ps1'][3], /^A firmware update may still be finishing/);
    assert.equal(got['slowflash.ps1'][5], 'True', 'stopped at the time limit mid-flash: nothing offers a restart');
    // Found nothing to do: done, marked as no change; update.json keeps the script's words, the window says them plainly.
    assert.deepEqual(got['noop.ps1'], ['done', 'Bypassed - Windows found no updates for this PC, including optional, Preview and Windows version updates.', 'done',
      'Windows found no updates for this PC, including optional, Preview and Windows version updates.', 'True', 'False']);
    assert.equal(got['current.ps1'][4], 'True', 'already up to date is no change');
    assert.equal(got['changed.ps1'][4], 'False', 'a new version is a change');
    // Offline at the end: installed updates and the firmware warning are kept; anything else is put down to the connection.
    assert.match(got['installed.ps1'][1], /^Installed 2 update\(s\); 1 need attention/);
    assert.equal(got['installed.ps1'][3], 'Installed 2 updates; 1 needs attention: Preview (Windows did not start it). Restart, then run the updates again for anything Windows offers next.');
    assert.equal(got['other.ps1'][1], LOST);
    assert.equal(got['other.ps1'][5], 'False');
    assert.match(got['firmware.ps1'][1], /^Firmware update status is uncertain/);
    assert.match(got['firmware.ps1'][3], /^A firmware update may still be finishing\. Leave this PC on and plugged in/);
    assert.equal(got['firmware.ps1'][5], 'True', 'nothing offers a restart afterwards');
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
    'Dell Command | Update needs the Microsoft .NET 8 Desktop Runtime first; install it and recheck.'];
  const out = core([].concat(msgs.map((m) => "Get-TaskText '" + m.replace(/'/g, "''") + "'"), [
    "Get-TaskText 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'",
    "Get-TaskText 'Updated to 2.56.1.2'"]));
  assert.equal(out.length, msgs.length + 2);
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
  assert.equal(said(msgs[26]), 'Dell Command | Update needs the Microsoft .NET 8 Desktop Runtime first; install it and run the updates again.');
  assert.equal(out[1], 'Installed 1 update; 1 needs attention: 2026-12 Cumulative Update (Download failed). Restart, then run the updates again for anything Windows offers next.');
  assert.match(out[msgs.length], /^A firmware update may still be finishing\. Leave this PC on and plugged in for at least an hour before you restart it or turn it off\.$/);
  assert.equal(out[msgs.length + 1], 'Updated to 2.56.1.2');
});

// Functions from a file, loaded by name (the file itself is not run).
const fnsFrom = (file, names) => [
  "$ast = [Management.Automation.Language.Parser]::ParseFile('" + file.replace(/'/g, "''") + "', [ref]$null, [ref]$null)",
  "foreach ($n in '" + names.join("', '") + "') {",
  "  Invoke-Expression ($ast.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)).Extent.Text }"];

test('QAC done card: "installed" only for what changed; nothing to do says it was already up to date', win, () => {
  const ui = path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1');
  const r = psFile(fnsFrom(ui, ['Get-Plural', 'Get-QacDoneLine']).concat([
    "function T($kind, $state, $noop, $action) { @{ kind = $kind; state = $state; noop = $noop; item = @{ action = $action } } }",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'office' 'done' $true ''), (T 'windows' 'done' $true ''))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'program' 'done' $false 'update'), (T 'windows' 'done' $true ''))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'program' 'done' $false 'remove'), (T 'program' 'done' $true 'update'), (T 'windows' 'done' $false ''), (T 'office' 'done' $false ''))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''), (T 'program' 'done' $true 'remove'))",
    "Get-QacDoneLine @((T 'restore' 'done' $false ''))"]).join('\r\n'));
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), ['Everything was already up to date', '1 update installed', '2 updates installed and 1 program removed',
    'Everything was already up to date', 'Everything you chose is done']);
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

test('Windows Update: whatever stops it part-way, its last line is a plain result, said once', win, () => {
  const wu = path.join(ROOT, 'apps', 'core', 'collect', 'update', 'windows_update.ps1');
  const r = psFile(fnsFrom(wu, ['Get-WuaFailureReason', 'Get-WuaStopText']).concat([
    "function E($msg, $hr) { @{ Exception = @{ Message = $msg; HResult = $(if ($hr) { $hr } else { -2146233087 }) } } }",
    "Get-WuaStopText (E 'Windows Update download failed (result code 4). Retry to process remaining updates.')",
    "Get-WuaStopText (E 'Windows Update installation exceeded its protected time limit and was asked to stop.')",
    "Get-WuaStopText (E 'Windows Update installation failed (result code 4).')",
    "Get-WuaStopText (E 'x' ([int]'0x80072EE7'))",
    "Get-WuaStopText (E 'Something odd')"]).join('\r\n'));
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(r.stdout.trim().split(/\r?\n/), [
    'Windows Update could not download the updates. Restart the PC, then run the update step again.',
    'Windows Update took too long and was stopped. Restart the PC, then run the update step again.',
    'Windows Update could not install the updates. Restart the PC, then run the update step again.',
    LOST,
    'Windows Update stopped before it finished. Restart the PC, then run the update step again.']);
  const src = fs.readFileSync(wu, 'utf8');
  assert.match(src, /\} catch \{\r?\n(?:\s+#.*\r?\n)+\s+Write-Output \("Stopped: \{0\}" -f \$_\.Exception\.Message\)\r?\n\s+if \(-not \$script:ResultWritten\) \{\r?\n\s+try \{ Write-StepProgress -State 'attention'[^\n]*Get-WuaStopText[^\n]*\r?\n\s+\}\r?\n\s+throw\r?\n\} finally \{/);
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
