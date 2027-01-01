'use strict';
// Guard & Guide on Windows: the buttons in the report that put something right (apps/windows/QacFix.ps1) and
// what does the work (apps/core/collect/Fix-Windows.ps1 and Fix-Browser.ps1). The window is the real one, off the
// screen, with a stand-in for the work; the work itself runs on made-up settings files, and with stand-ins for
// Windows' own commands. No browser, setting or account of this computer is touched. Windows only.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const { lab, saved, withDir } = require('./window-lab.js');

const ROOT = path.join(__dirname, '..');
const COLLECT = path.join(ROOT, 'apps', 'core', 'collect');
const KB = require('../apps/core/app/kb.js');
const W = KB.qacFixes;
const skip = process.platform !== 'win32' && 'Windows only';
const b64 = (o) => Buffer.from(JSON.stringify(o), 'utf8').toString('base64');
const ps = (args, input) => spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass'].concat(args), { encoding: 'utf8', timeout: 100000, windowsHide: true, input });

// ------------------------------------------------------------------ a browser's settings file --

const allowed = (n) => ({ last_modified: '13380000000000000', setting: n });
const SETTINGS = {
  account_info: [{ email: 'pat@example.com', note: 'a "quoted" { [ name \\ with , : everything' }],
  // The same names elsewhere: nothing there may change.
  profile: {
    name: 'Pat \u00e9\u4e2d "notifications":{"https://news.example:443,*":{"setting":1}}',
    content_settings: {
      exceptions: {
        cookies: { 'https://news.example:443,*': allowed(1) },
        notifications: {
          'https://news.example:443,*': allowed(1),
          'https://[*.]news.example:443,https://other.example:443': { expiration: '0', setting: 1, last_modified: '1', extra: { setting: 1, deep: [1, { setting: 1 }] } },
          'https://WIN.example:8443,*': allowed(1),
          'https://blocked.example:443,*': allowed(2),
          'https://keep.example:443,*': allowed(1),
          'https://news.example.evil.example:443,*': allowed(1),
          '*,*': allowed(1)
        }
      }
    }
  },
  notifications: { 'https://news.example:443,*': allowed(1) },
  numbers: [0, -1.5, 1e5, 2.5e-3, true, false, null, '', {}, []]
};

test('a website is blocked in the browser\'s own settings file: only its own numbers change, in every profile asked for', { skip, timeout: 200000 }, () => withDir((dir) => {
  const data = path.join(dir, 'User Data');
  const file = (p) => path.join(data, p, 'Preferences');
  const put = (p, text) => { fs.mkdirSync(path.join(data, p), { recursive: true }); fs.writeFileSync(file(p), text); };
  const run = (block, browser) => ps(['-File', path.join(COLLECT, 'Fix-Browser.ps1'), '-Browser', browser || 'Google Chrome', '-Block', typeof block === 'string' ? block : b64(block), '-DataDir', data, '-Direct']).status;
  const plain = JSON.stringify(SETTINGS);
  const wide = JSON.stringify(SETTINGS, null, '\t').replace(/\n/g, '\r\n').replace('"https://WIN', '"https:\\/\\/W\\u0049N');
  assert.notEqual(wide.indexOf('W\\u0049N'), -1);
  put('Default', plain); put('Profile 1', wide); put('Profile 2', plain); put('Profile 3', plain.slice(0, -40));

  assert.equal(run({ Default: ['news.example', 'win.example', 'blocked.example', 'nowhere.example'], 'Profile 1': ['win.example'] }), 0);
  const want = JSON.parse(plain), n = want.profile.content_settings.exceptions.notifications;
  for (const k of Object.keys(n).slice(0, 3)) n[k].setting = 2;
  assert.deepEqual(JSON.parse(fs.readFileSync(file('Default'), 'utf8')), want);
  assert.equal(fs.statSync(file('Default')).size, Buffer.byteLength(plain));
  const one = fs.readFileSync(file('Profile 1'), 'utf8');
  assert.equal([...one].filter((c, i) => c !== [...wide][i]).length, 1, 'one character');
  assert.equal(JSON.parse(one).profile.content_settings.exceptions.notifications['https://WIN.example:8443,*'].setting, 2);
  assert.equal(fs.readFileSync(file('Profile 2'), 'utf8'), plain, 'another profile is left alone');
  assert.deepEqual(fs.readdirSync(path.join(data, 'Default')), ['Preferences'], 'no other file is left there');

  // Not whole: nothing is written, and it says so. A folder that is not a profile's is never looked in.
  assert.equal(run({ 'Profile 3': ['news.example'] }), 3);
  assert.equal(fs.readFileSync(file('Profile 3'), 'utf8'), plain.slice(0, -40));
  fs.writeFileSync(path.join(dir, 'Preferences'), plain);
  assert.equal(run({ '..': ['news.example'], 'Profile 2': ['news.example'] }), 3);
  assert.equal(fs.readFileSync(path.join(dir, 'Preferences'), 'utf8'), plain);
  assert.notEqual(fs.readFileSync(file('Profile 2'), 'utf8'), plain, 'the other one asked for is done');

  // A profile that is gone has nothing left to block. A browser that still uses the folder: nothing changes.
  assert.equal(run({ 'Profile 9': ['news.example'] }), 0);
  fs.writeFileSync(path.join(data, 'lockfile'), '');
  const before = fs.readFileSync(file('Default'));
  assert.equal(run({ Default: ['keep.example'] }), 2);
  assert.deepEqual(fs.readFileSync(file('Default')), before);
  assert.deepEqual([run({ Default: ['x'] }, 'Mozilla Firefox'), run({ Default: ['x'] }, 'Nothing'), run('not base64!')], [4, 4, 4]);
}));

test('the website of an entry is read as the check reads it; settings that are not whole are refused, and large ones are quick', { skip, timeout: 120000 }, () => withDir((dir) => {
  const keys = ['https://news.example:443,*', 'https://[*.]news.example:443,*', '*,*', 'http://*.a.example/path?x,y', '[*.]b.example', 'HTTPS://C.Example', 'https://[::1]:443,*', 'chrome-extension://abcdefghijklmnop/',
    'https://user@example.com:443,*', 'e.example:8080', '', ',', 'https://', 'https://f.example:443', ' g.example ', 'https://' + 'h'.repeat(254) + ',*'];
  const bad = ['', '[]', '{', '{"a":1}}', '{"a":1,}', '{"a" 1}', "{'a':1}", '{"a":nul}', '{"a":"x}', '{"a":"\\u12"}', '{"a":[1 2]}'];
  const big = JSON.parse(JSON.stringify(SETTINGS));
  big.many = Array.from({ length: 60000 }, (_, i) => ({ url: 'https://site' + i + '.example/a"b', setting: 1, list: [i, i / 3, null] }));
  fs.writeFileSync(path.join(dir, 'in.json'), JSON.stringify({ keys, bad }));
  fs.writeFileSync(path.join(dir, 'big.json'), JSON.stringify(big));
  fs.writeFileSync(path.join(dir, 't.ps1'), [
    ". '" + path.join(COLLECT, 'FixParts.ps1') + "'; Initialize-FixNative",
    "$ast = [Management.Automation.Language.Parser]::ParseFile('" + path.join(COLLECT, 'Assess-Windows.ps1') + "', [ref]$null, [ref]$null)",
    "Invoke-Expression ($ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-NotifHost' }, $true).Extent.Text)",
    "$in = [IO.File]::ReadAllText(\"$PSScriptRoot\\in.json\") | ConvertFrom-Json; $n = 0",
    '$hosts = @($in.keys | ForEach-Object { , @([QacFix.Settings]::HostOf($_), "$(Get-NotifHost $_)") })',
    "$bad = @($in.bad | ForEach-Object { try { [void][QacFix.Settings]::Block($_, @('a'), [ref]$n); 'taken' } catch { 'refused' } })",
    "$t = [IO.File]::ReadAllText(\"$PSScriptRoot\\big.json\"); $c = [Diagnostics.Stopwatch]::StartNew(); $o = [QacFix.Settings]::Block($t, @('news.example'), [ref]$n)",
    'ConvertTo-Json -Compress -Depth 5 @{ hosts = $hosts; bad = $bad; ms = $c.ElapsedMilliseconds; changed = $n; same = ($o.Length -eq $t.Length); size = $t.Length }'
  ].join('\r\n'));
  const r = ps(['-File', path.join(dir, 't.ps1')]);
  assert.equal(r.status, 0, r.stderr);
  const o = JSON.parse(r.stdout);
  for (let i = 0; i < keys.length; i++) assert.equal(o.hosts[i][0] || '', o.hosts[i][1], keys[i]);
  assert.equal(o.hosts[0][0], 'news.example');
  assert.deepEqual(o.bad.map((x, i) => bad[i] + ' ' + x), bad.map((x) => x + ' refused'));
  assert.deepEqual([o.changed, o.same], [2, true]);
  assert.ok(o.size > 4e6 && o.ms < 4000, o.ms + ' ms');
}));

test('protection is turned on with Windows\' own commands, and each setting is read back before it is called on', { skip, timeout: 120000 }, () => {
  const ask = (ids, stand) => {
    const all = ['Set-MpPreference', 'Get-MpPreference', 'Get-MpComputerStatus', 'Update-MpSignature', 'Set-ItemProperty', 'Get-ItemProperty', 'Get-Service', 'Set-Service', 'Start-Service', 'Set-NetFirewallProfile', 'Get-NetFirewallProfile'];
    const code = all.map((n) => 'function ' + n + " { [Console]::Error.WriteLine('" + n + " ' + (@($args | ForEach-Object { $_ }) -join ' ')); " + (stand[n] || '') + ' }').join('\n') +
      "\nfunction Start-Sleep {}\n& '" + path.join(COLLECT, 'Fix-Windows.ps1') + "'";
    const r = ps(['-Command', code], b64({ do: 'settings', ids }) + '\n');
    assert.equal(r.status, 0, r.stderr);
    const out = r.stdout.split(/\r?\n/).filter((l) => l.startsWith('@@QAC@@')).map((l) => JSON.parse(l.slice(7)));
    assert.deepEqual(out.pop(), { t: 'done' });
    return { ok: Object.fromEntries(out.map((x) => [x.id, x.ok])), did: r.stderr.split(/\r?\n/).filter((l) => /^(Set|Start|Update)-/.test(l)).map((l) => l.replace(/:? -ErrorAction:? Stop/, '').replace(/: /g, ' ').trim()) };
  };
  const good = {
    'Get-MpPreference': '@{ PUAProtection = 1 }', 'Get-MpComputerStatus': '@{ AntivirusEnabled = $true; RealTimeProtectionEnabled = $true; AntivirusSignatureAge = 0 }',
    'Get-ItemProperty': "if (\"$args\" -notmatch 'Policies') { @{ SmartScreenEnabled = 'Warn' } }",
    'Get-Service': "@{ Status = 'Running' }", 'Get-NetFirewallProfile': "@{ Name = 'Public'; Enabled = 'True' }"
  };
  const ids = ['pua', 'defender', 'signatures', 'smartscreen', 'firewall'];
  let r = ask(ids.concat(['tamper', 'other']), good);
  assert.deepEqual(r.ok, { pua: true, defender: true, signatures: true, smartscreen: true, firewall: true, tamper: false, other: false });
  assert.deepEqual(r.did, ['Set-MpPreference -PUAProtection Enabled', 'Set-MpPreference -DisableRealtimeMonitoring False', 'Update-MpSignature',
    'Set-ItemProperty -LiteralPath HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Explorer -Name SmartScreenEnabled -Value Warn -Type String', 'Set-NetFirewallProfile -All -Enabled True']);
  // Windows takes the command but does not keep to it (another antivirus, or a work or school in charge): not called on.
  r = ask(ids, Object.assign({}, good, { 'Get-MpPreference': '@{ PUAProtection = 2 }', 'Get-MpComputerStatus': '@{ AntivirusEnabled = $true; RealTimeProtectionEnabled = $false; AntivirusSignatureAge = 30 }',
    'Get-ItemProperty': "if (\"$args\" -match 'Policies') { @{ EnableSmartScreen = 0 } } else { @{ SmartScreenEnabled = 'Warn' } }", 'Get-NetFirewallProfile': "@{ Name = 'Private'; Enabled = 'True' }; @{ Name = 'Public'; Enabled = 'False' }" }));
  assert.deepEqual(r.ok, { pua: false, defender: false, signatures: false, smartscreen: false, firewall: false });
  assert.ok(!r.did.some((l) => /SmartScreenEnabled/.test(l)), 'a policy is left as it is');
  // Refused outright; the firewall's service is stopped.
  r = ask(['pua', 'firewall'], Object.assign({}, good, { 'Set-MpPreference': "throw 'refused'", 'Get-Service': "@{ Status = 'Stopped' }" }));
  assert.deepEqual([r.ok, r.did.slice(1)], [{ pua: false, firewall: true }, ['Set-Service -Name MpsSvc -StartupType Automatic', 'Start-Service -Name MpsSvc', 'Set-NetFirewallProfile -All -Enabled True']]);
});

// ------------------------------------------------------------------------------------ the window --

const ext = (id, name, user, profile, more) => Object.assign({ browser: 'Google Chrome', user, profile, id: id.length === 1 ? id.repeat(32) : id, name, version: '1', enabled: true, overrides: ['search'], icon: null }, more);
const prof = (browser, user, profile, notifications) => ({ browser, user, profile, notifications, search: 'Google', searchHost: 'www.google.com' });
const SCAN = (() => {
  const s = JSON.parse(fs.readFileSync(path.join(ROOT, 'test', 'fixtures', 'samples', 'windows10-post.json'), 'utf8'));
  s.software.browserProfiles = [prof('Google Chrome', 'Pat', 'Default', ['news.example', 'win.example']), prof('Google Chrome', 'Pat', 'Profile 1', ['news.example']),
    prof('Microsoft Edge', 'Pat', 'Default', ['deals.example', 'news.example']), prof('Google Chrome', 'Robin', 'Default', ['robin.example', 'win.example'])];
  s.software.extensions = [ext('a', 'Page Changer', 'Pat', 'Default'), ext('a', 'Page Changer', 'Pat', 'Profile 1'), ext('b', 'Off One', 'Pat', 'Default', { enabled: false, browser: 'Microsoft Edge' }), ext('c', 'Of Robin', 'Robin', 'Default'),
    ext('fast@example', 'Search Manager', 'Pat', 'x1.default', { browser: 'Mozilla Firefox' })];
  s.security.antivirus = [{ name: 'Windows Defender', enabled: true, upToDate: true }];
  Object.assign(s.security.defender, { antivirusEnabled: true, realtime: true, signatureAgeDays: 0, tamperProtected: false, puaProtection: 0 });
  Object.assign(s.security.firewall, { enabled: false, profiles: { Domain: true, Private: true, Public: false }, products: [] });
  return JSON.stringify(s);
})();

test('the report\'s buttons: which websites, extensions and settings, what is asked for, what is said, and what the card says after', { skip, timeout: 300000 }, () => withDir((dir) => {
  saved(dir, [[40, SCAN], [1, SCAN]]);
  const at = (...p) => path.join(dir, ...p);
  const local = at('Pat', 'AppData', 'Local');
  const inChrome = (p) => path.join(local, 'Google', 'Chrome', 'User Data', p, 'Extensions', 'a'.repeat(32));
  for (const d of [inChrome('Default'), inChrome('Profile 1'), path.join(local, 'Microsoft', 'Edge', 'User Data', 'Default', 'Extensions', 'b'.repeat(32))]) fs.mkdirSync(d, { recursive: true });
  const fox = at('Pat', 'AppData', 'Roaming', 'Mozilla', 'Firefox', 'Profiles', 'x1.default');
  fs.mkdirSync(fox, { recursive: true });
  fs.writeFileSync(path.join(fox, 'extensions.json'), JSON.stringify({ addons: [{ id: 'fast@example' }] }));
  // The stand-in for the work: keeps what it was asked for, and answers what answer.txt says ("wait": for go.txt).
  fs.writeFileSync(at('work.ps1'), ['$t = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([Console]::In.ReadLine()))',
    "[IO.File]::AppendAllText('" + at('asked.txt') + "', $t + \"`n\")",
    "foreach ($l in [IO.File]::ReadAllLines('" + at('answer.txt') + "')) { if ($l -eq 'wait') { while (-not [IO.File]::Exists('" + at('go.txt') + "')) { Start-Sleep -Milliseconds 50 } } else { '@@QAC@@' + $l } }"].join('\r\n'));
  const out = lab(dir, 'en-CA', `
    function Get-QacScreenPerson { return @{ sid = 'S-1-5-21-7'; user = 'Pat'; local = '${local}' } }
    $script:openIn = @('Google Chrome', 'Microsoft Edge')
    function Test-QacBrowserOpen([string]$Browser) { return ($script:openIn -contains $Browser) }
    function Answer([string[]]$Lines) { [IO.File]::WriteAllLines('${at('answer.txt')}', $Lines); if ([IO.File]::Exists('${at('go.txt')}')) { [IO.File]::Delete('${at('go.txt')}') } }
    function Go { [IO.File]::WriteAllText('${at('go.txt')}', '') }
    function Get-Box { return [ordered]@{ open = [string]$S.Overlay.Visibility; title = $S.DlgTitle.Text; text = $S.DlgText.Text; items = @(Words $S.DlgItems | Where-Object { $_ -and $_.Length -gt 1 }); yes = $(if ($S.DlgYes.Visibility -eq 'Visible') { "$($S.DlgYes.Content)" } else { '' }); can = $S.DlgYes.IsEnabled; no = $(if ($S.DlgNo.Visibility -eq 'Visible') { "$($S.DlgNo.Content)" } else { '' }) } }
    function Get-Slot([string]$Id) {
        $w = $null; foreach ($x in (Get-All $S.ReportPanel)) { if ($x -is [Windows.Controls.StackPanel] -and $x.Tag -is [hashtable] -and $x.Tag.id -eq $Id -and $x.Tag.fix) { $w = $x } }
        if (-not $w) { return $null }
        $b = Find-Button $w "Fix-$Id"
        return @((@($w.Children | Where-Object { $_ -is [Windows.Controls.Grid] } | ForEach-Object { Words $_ } | Where-Object { $_.Length -gt 1 }) -join ' '), $(if ($b) { "$($b.Content)" } else { '' }))
    }
    # The choices beside the lines, as they are read out: @(the first word and its line, Keep and its line, which one is chosen).
    function Get-Choices { return @(Get-All $S.DlgItems | Where-Object { $_ -is [Windows.Controls.Border] -and $_.Tag -is [hashtable] -and $_.Tag.keep }) }
    function Get-Chosen { return @(Get-Choices | ForEach-Object { , @((Get-Name $_.Tag.act), (Get-Name $_.Tag.keep), $(if ($_.Tag.act.IsChecked -and -not $_.Tag.keep.IsChecked) { 'act' } elseif ($_.Tag.keep.IsChecked) { 'keep' })) }) }
    function Choose([int]$At, [string]$Key) { @(Get-Choices)[$At].Tag[$Key].IsChecked = $true }
    function Get-Kept { $f = '${at('kept.json')}'; if ([IO.File]::Exists($f)) { return [IO.File]::ReadAllText($f) } }
    $S.paths.KeptFile = '${at('kept.json')}'
    function Wait-Work { Wait-For { -not $S.fixBusy } }
    $S.paths.FixScript = '${at('work.ps1')}'
    $S.win.Show(); Update-QacData; Wait-For { -not $S.historyWait -and -not $S.reportWait }
    Show-Page 'overview'; Pump
    $r.slots = [ordered]@{}; foreach ($id in 'browser-notifications', 'browser-addons', 'defender-extras', 'firewall') { $r.slots[$id] = Get-Slot $id }

    # Websites. Two browsers are open. With all of them kept the button says Keep, and no browser has to close. Cancel does nothing.
    Press (Find-Button $S.ReportPanel 'Fix-browser-notifications'); $r.web = Get-Box; $r.webHelp = [Windows.Automation.AutomationProperties]::GetHelpText($S.DlgYes)
    $r.choices = @(Get-Chosen)
    foreach ($i in 0..3) { Choose $i 'keep' }; $r.none = Get-Box; Choose 1 'act'; $r.some = Get-Box; $r.someHelp = [Windows.Automation.AutomationProperties]::GetHelpText($S.DlgYes)
    Press $S.DlgNo; $r.cancelled = @([string]$S.Overlay.Visibility, [bool]$S.fixBusy, [IO.File]::Exists('${at('asked.txt')}'), "$(Get-Kept)")
    # All but one: it says it is at work, with no way out before it has ended; then what was done, here and on the card.
    $script:openIn = @('Google Chrome'); Press (Find-Button $S.ReportPanel 'Fix-browser-notifications'); $r.webOne = (Get-Box).items[0]
    Choose 1 'keep'
    Answer @('{"t":"browser","browser":"Google Chrome","code":0}', 'wait', '{"t":"browser","browser":"Microsoft Edge","code":0}', '{"t":"done"}')
    Press $S.DlgYes; $r.busy = Get-Box; $r.busySaid = $said[-1]; $r.kept1 = Get-Kept
    Send-Key $S.win 'Escape' 'PreviewKeyDownEvent'; Close-QacDialog $false; $S.win.Close(); Pump 50
    $r.stays = @([string]$S.Overlay.Visibility, $S.win.IsVisible, $S.fixBusy); Go; Wait-Work
    $r.webDone = Get-Box; $r.webSaid = $said[-1]; Press $S.DlgYes; $r.webCard = Get-Slot 'browser-notifications'; $r.webFocus = Get-Focus
    # Again, to change what is kept: it is not suggested any more, until the person chooses so. One browser does not close, and
    # the other fails. What was done before stays said.
    Press (Find-Button $S.ReportPanel 'Fix-browser-notifications'); $r.webLeft = @(Get-Chosen); $r.webLeftYes = "$($S.DlgYes.Content)"; Choose 0 'act'; Answer @('{"t":"browser","browser":"Google Chrome","code":2}'); Press $S.DlgYes; Wait-Work
    $r.webStuck = (Get-Box).items; Press $S.DlgYes; $r.webCard2 = Get-Slot 'browser-notifications'; $r.kept2 = Get-Kept
    # The work ends without a word. Then all of it is done: nothing is left for the button.
    Press (Find-Button $S.ReportPanel 'Fix-browser-notifications'); Answer @(''); Press $S.DlgYes; Wait-Work; $r.webNothing = (Get-Box).items; Press $S.DlgYes
    Press (Find-Button $S.ReportPanel 'Fix-browser-notifications'); Answer @('{"t":"browser","browser":"Google Chrome","code":0}'); Press $S.DlgYes; Wait-Work; Press $S.DlgYes; $r.webAll = Get-Slot 'browser-notifications'; $r.allFocus = Get-Name (Get-Focused)

    # Extensions: removal is suggested for all, and one is to be kept. The others one at a time, one place after the other; one that is gone is noticed by itself.
    function Get-Rows { return @($S.fix.rows | ForEach-Object { , @($_.item.name, $_.state, $_.note.Text, [string]$_.btns.Visibility, ((Words $_.end | Where-Object { $_.Length -gt 1 }) -join '')) }) }
    Press (Find-Button $S.ReportPanel 'Fix-browser-addons'); $r.ext = Get-Box
    $r.extChoices = @(Get-Chosen)
    Choose 1 'keep'
    Answer @('wait', '{"t":"shown","ok":true,"window":0}'); Press $S.DlgYes; Pump; $r.opening = @((Get-Rows), $S.DlgYes.IsEnabled, $S.fix.now.btns.IsEnabled); $r.walk = Get-Box
    Go; Wait-Work; $r.shown = @((Get-Rows)[0][2], $S.DlgYes.IsEnabled, $S.fix.now.btns.IsEnabled)
    # Shown again: in the window that is there, when it is the same profile.
    Answer @('{"t":"shown","ok":true,"window":7}'); foreach ($n in 1..2) { Press (Find-Button $S.DlgItems 'Fixagain-0'); Wait-Work }
    # Gone from one profile, still in the other: that one opens by itself.
    Answer @('{"t":"shown","ok":false,"window":0}'); [IO.Directory]::Delete('${inChrome('Default')}'); Wait-For { $S.fix.place.profile -eq 'Profile 1' -and -not $S.fixBusy }; $r.help = Get-Rows
    Answer @(''); [IO.Directory]::Delete('${inChrome('Profile 1')}'); Wait-For { $S.fix.now -and $S.fix.now.item.name -eq 'Search Manager' -and -not $S.fixBusy }; $r.next = Get-Rows
    # Skipped: nothing is left to do, and the button says Done. The card counts what is gone.
    Press (Find-Button $S.DlgItems 'Fixkeep-2'); $r.last = @((Get-Rows), "$($S.DlgYes.Content)", (Get-Focus)); Press $S.DlgYes; $r.extCard = Get-Slot 'browser-addons'
    # Again: the one that is gone is not asked for any more. Stop halfway (Esc) counts too.
    Press (Find-Button $S.ReportPanel 'Fix-browser-addons'); $r.extAgain = @(Get-Chosen); Press $S.DlgYes; Wait-Work
    [IO.File]::WriteAllText('${path.join(fox, 'extensions.json')}', '{"addons":[]}'); Send-Key $S.win 'Escape' 'PreviewKeyDownEvent'; $r.extCard2 = Get-Slot 'browser-addons'; $r.look = $S.fixLook.IsEnabled; $r.extAfter = Get-Focus
    # Only the kept one is left: the button is there to change that. Kept again: no browser opens. A choice that cannot be saved is said.
    $n = @([IO.File]::ReadAllLines('${at('asked.txt')}')).Count
    Press (Find-Button $S.ReportPanel 'Fix-browser-addons'); $r.extKeep = Get-Box; Press $S.DlgYes; $r.extKept = Get-Box; Press $S.DlgYes; $r.kept3 = Get-Kept
    Press (Find-Button $S.ReportPanel 'Fix-browser-addons'); Press $S.DlgNo; $S.paths.KeptFile = '${dir}'; Press (Find-Button $S.ReportPanel 'Fix-browser-addons'); Choose 0 'keep'; Press $S.DlgYes; $r.extNot = (Get-Box).items; Press $S.DlgYes; $r.extNotCard = Get-Slot 'browser-addons'; $S.paths.KeptFile = '${at('kept.json')}'
    $r.extQuiet = @([IO.File]::ReadAllLines('${at('asked.txt')}')).Count - $n
    # The last one was removed by the person in the browser: the button says so, and goes.
    [IO.Directory]::Delete('${path.join(local, 'Microsoft', 'Edge', 'User Data', 'Default', 'Extensions', 'b'.repeat(32))}'); Press (Find-Button $S.ReportPanel 'Fix-browser-addons'); $r.extAll = @((Get-Box).items + (Get-Box).yes); Press $S.DlgYes; $r.extCard3 = Get-Slot 'browser-addons'

    # Protection: what Windows takes, what it does not, and the one that only the person can turn on.
    Press (Find-Button $S.ReportPanel 'Fix-defender-extras'); $r.pua = Get-Box; Answer @('{"t":"setting","id":"pua","ok":true}'); Press $S.DlgYes; Wait-Work; $r.puaDone = Get-Box; Press $S.DlgNo; $r.puaCard = Get-Slot 'defender-extras'
    Press (Find-Button $S.ReportPanel 'Fix-firewall'); $r.fw = Get-Box; Answer @('{"t":"setting","id":"firewall","ok":false}'); Press $S.DlgYes; Wait-Work; $r.fwNot = Get-Box; Press $S.DlgYes; $r.fwCard = Get-Slot 'firewall'
    $p = Get-QacSecurityStart; $r.page = @([IO.Path]::GetFileName($p.FileName), $p.Arguments, $p.UseShellExecute)

    # Not while a check or updates run, nor with files of the app missing; and an older check has no buttons.
    $S.updateBusy = $true; Show-QacFix 'firewall'; $r.updating = $S.DlgText.Text; Press $S.DlgYes; $S.updateBusy = $false
    $S.checking = $true; Show-QacFix 'firewall'; $r.checking = $S.DlgText.Text; Press $S.DlgYes; $S.checking = $false
    $S.paths.FixScript = 'C:\\nothing\\x.ps1'; Show-QacFix 'firewall'; $r.missing = $S.DlgText.Text; Press $S.DlgYes
    # All of the websites were kept before the last check: it is fine, with a way to change that in the full report.
    $S.paths.FixScript = '${at('work.ps1')}'
    $all = @(foreach ($x in @(@($S.model.attention | Where-Object { $_.id -eq 'browser-notifications' })[0].fix.items)) { foreach ($p in $x.places) { @{ kind = 'website'; name = $x.name; id = ''; browser = $p.browser; user = $p.user; at = '2020-01-01T10:00:00Z' } } })
    [IO.File]::WriteAllText('${at('kept.json')}', (ConvertTo-Json -Compress -Depth 5 -InputObject @{ version = 1; kept = $all })); $S.fixDone.Clear()
    Update-QacData; Wait-For { -not $S.historyWait -and -not $S.reportWait }; Show-Page 'home'; Show-Page 'overview'; Pump
    $r.fine = Get-Slot 'browser-notifications'; $r.fineLeft = @($S.model.attention | Where-Object { $_.id -eq 'browser-notifications' }).Count; $r.fineSaid = @($S.model.sections | ForEach-Object { $_.items } | Where-Object { $_.id -eq 'browser-notifications' } | ForEach-Object { $_.detail })[0]
    Press (Find-Button $S.ReportPanel 'Fix-browser-notifications'); $r.fineBox = @((Get-Chosen), "$($S.DlgYes.Content)"); Choose 2 'act'; Answer @('{"t":"browser","browser":"Microsoft Edge","code":0}'); Press $S.DlgYes; Wait-Work; Press $S.DlgYes; $r.fineCard = Get-Slot 'browser-notifications'
    $old = New-Object Windows.Controls.StackPanel; Show-QacCheckDetail $old $S.model
    $r.old = @(Get-All $old | Where-Object { $_ -is [Windows.Controls.Button] -and [Windows.Automation.AutomationProperties]::GetAutomationId($_) -like 'Fix-*' }).Count
    `);
  const asked = fs.readFileSync(at('asked.txt'), 'utf8').trim().split('\n').map((l) => JSON.parse(l));
  const n = W.notifications, e = W.extensions, s = W.settings, fill = (t, o) => t.replace(/\{(\w+)\}/g, (_, k) => o[k]);
  const again = ' Check again to update your score.';
  assert.deepEqual(out.slots, { 'browser-notifications': ['', n.button.many], 'browser-addons': ['', e.button.many], 'defender-extras': ['', s.button.many], firewall: ['', s.button.one] });

  // Websites: another account's are there, without a choice.
  const choice = (first, line, key = 'act') => [first + ' ' + line, 'Keep ' + line, key];
  assert.deepEqual([out.web.open, out.web.title, out.web.text, out.web.yes, out.web.can, out.web.no], ['Visible', n.title, n.text, 'Block', true, 'Cancel']);
  assert.deepEqual(out.choices, ['news.example, Chrome, Pat', 'win.example, Chrome, Pat', 'deals.example, Edge, Pat', 'news.example, Edge, Pat'].map((x) => choice('Block', x)), 'Block is suggested, and each can be kept');
  assert.deepEqual([out.web.items.slice(0, 3), out.web.items.slice(-5)], [[fill(n.words.openMany, { browser: 'Chrome and Edge' }), 'news.example', 'Chrome, Pat'], ['robin.example', 'Chrome, Robin', 'win.example', 'Chrome, Robin', fill(n.words.other, { name: 'Robin' })]]);
  assert.equal(out.webOne, fill(n.words.open, { browser: 'Chrome' }));
  assert.deepEqual(out.webHelp.split('\n').slice(0, 2), [n.title, n.text]);
  assert.ok(out.webHelp.includes('Chrome and Edge are open'));
  assert.deepEqual([[out.none.yes, out.none.can, out.none.items[0]], [out.some.yes, out.some.can, out.some.items[0]], out.cancelled], [['Keep', true, 'news.example'], ['Block', true, fill(n.words.open, { browser: 'Chrome' })], ['Collapsed', false, false, '']]);
  assert.ok(out.someHelp.includes('Chrome is open'));
  assert.deepEqual([out.busy.items, out.busy.yes, out.busy.no, out.busySaid], [[n.words.busy], '', '', n.words.busy]);
  assert.deepEqual(out.stays, ['Visible', true, true]);
  // What was asked for: only this person's, by browser and profile. The same website in two browsers counts once.
  assert.deepEqual(asked[0], { do: 'block', sid: 'S-1-5-21-7', browsers: [{ browser: 'Google Chrome', profiles: { Default: ['news.example'], 'Profile 1': ['news.example'] } }, { browser: 'Microsoft Edge', profiles: { Default: ['deals.example', 'news.example'] } }] });
  const two = fill(n.words.done.many, { n: 2 });
  const one = n.words.keptDone.one, line = { kind: 'website', name: 'win.example', id: '', browser: 'Google Chrome', user: 'Pat' };
  assert.deepEqual([out.webDone.items, out.webDone.yes, out.webDone.no, out.webSaid, out.webCard], [[two, one], 'OK', '', two + ' ' + one, [two + ' ' + one + again, n.words.change]]);
  // What is kept is remembered from the moment the button is pressed, and until the person chooses otherwise.
  const kept1 = JSON.parse(out.kept1), kept2 = JSON.parse(out.kept2), kept3 = JSON.parse(out.kept3);
  assert.deepEqual(kept1, { version: 1, kept: [{ ...line, at: kept1.kept[0].at }] });
  assert.ok(Math.abs(Date.parse(kept1.kept[0].at) - Date.now()) < 300000);
  assert.deepEqual(kept2, { version: 1, kept: [{ ...kept1.kept[0], until: kept2.kept[0].until }] });
  assert.ok(Date.parse(kept2.kept[0].until) >= Date.parse(kept1.kept[0].at));
  assert.deepEqual(kept3.kept.slice(1), [{ kind: 'extension', name: 'Off One', id: 'b'.repeat(32), browser: 'Microsoft Edge', user: 'Pat', at: kept3.kept[1].at }]);
  assert.deepEqual([out.webLeft, out.webLeftYes], [[choice('Block', 'win.example, Chrome, Pat', 'keep')], 'Keep'], 'only what is not done yet, as the person left it');
  assert.deepEqual(out.webStuck, [fill(n.words.stuck, { browser: 'Chrome' })]);
  assert.deepEqual(out.webCard2, [two + again, n.button.many], 'and it is not kept any more');
  assert.deepEqual(out.webNothing, [n.words.failed]);
  assert.deepEqual(out.webAll, [fill(n.words.done.many, { n: 3 }) + again, '']);
  assert.deepEqual([out.webFocus, out.allFocus, out.extAfter], ['Fix-browser-notifications', out.webAll[0], 'Fix-browser-addons'], 'the focus stays on the card');

  // Extensions.
  const why = "changes the web browser's search engine, usually to one that shows more ads";
  const inChrome1 = 'Chrome, Pat: ' + why, other1 = fill(e.words.other, { name: 'Robin' });
  assert.deepEqual([out.ext.title, out.ext.text, out.ext.yes, out.ext.no, out.ext.can], [e.title, e.text, 'Remove', 'Cancel', true]);
  assert.deepEqual(out.ext.items, ['Page Changer', inChrome1, 'Off One', 'Edge, Pat, turned off: ' + why, 'Of Robin', 'Chrome, Robin: ' + why, other1, 'Search Manager', 'Firefox, Pat: ' + why]);
  const page = choice('Remove', 'Page Changer, Chrome, Pat'), off = choice('Remove', 'Off One, Edge, Pat'), search = choice('Remove', 'Search Manager, Firefox, Pat'), stays = [off[0], off[1], 'keep'];
  assert.deepEqual(out.extChoices, [page, off, search], 'removal is suggested, and each can be kept');
  const chrome = (w) => fill(w, { browser: 'Chrome' }), quiet = (name, state, word) => [name, state, '', 'Collapsed', word];
  assert.deepEqual(out.opening, [[['Page Changer', 'now', 'Opening Chrome...', 'Visible', ''], quiet('Off One', 'keep', 'Kept'), quiet('Search Manager', 'wait', '')], false, false]);
  assert.deepEqual([out.walk.yes, out.walk.no, out.shown], ['Stop', '', [chrome(e.words.shown), true, true]]);
  assert.deepEqual(out.help[0], ['Page Changer', 'now', chrome(e.words.help), 'Visible', ''], 'it is still in the second profile');
  assert.deepEqual(out.next, [['Page Changer', 'gone', chrome(e.words.help), 'Collapsed', 'Removed'], quiet('Off One', 'keep', 'Kept'), ['Search Manager', 'now', e.words.helpFirefox, 'Visible', '']]);
  assert.deepEqual([out.last[0][2].slice(0, 2), out.last[0][2][4], out.last[1], out.last[2]], [['Search Manager', 'skip'], e.words.skipped, 'Done', 'DlgYes']);
  assert.deepEqual(asked.filter((x) => x.do === 'show').map((x) => [x.browser, x.profile, x.id, x.window, x.sid, x.local]), [['Google Chrome', 'Default', 'a', 0], ['Google Chrome', 'Default', 'a', 0], ['Google Chrome', 'Default', 'a', 7], ['Google Chrome', 'Profile 1', 'a', 0], ['Mozilla Firefox', 'x1.default', 'fast@example', 0], ['Mozilla Firefox', 'x1.default', 'fast@example', 0]]
    .map(([b, p, i, w]) => [b, p, i.length === 1 ? i.repeat(32) : i, w, 'S-1-5-21-7', local]));
  const oneKept = ' ' + e.words.keptDone.one, twoGone = fill(e.words.done.many, { n: 2 });
  assert.deepEqual([out.extCard, out.extAgain], [[e.words.done.one + oneKept + again, e.button.many], [stays, search]], 'one that is only skipped is suggested again');
  assert.deepEqual([out.extCard2, out.look], [[twoGone + oneKept + again, e.words.change], false]);
  assert.deepEqual([out.extKeep.yes, out.extKeep.items.slice(0, 2), out.extKept.items, out.extKept.yes], ['Keep', ['Off One', 'Edge, Pat, turned off: ' + why], [e.words.keptDone.one], 'OK']);
  assert.deepEqual([out.extNot, out.extNotCard, out.extQuiet], [[e.words.keptNot], [twoGone + again, e.button.many], 0]);
  assert.deepEqual([out.extAll, out.extCard3], [[fill(e.words.done.many, { n: 3 }), 'OK'], [fill(e.words.done.many, { n: 3 }) + again, '']]);

  // All kept: not a problem any more, and still possible to change.
  const names = ['news.example, Chrome, Pat', 'win.example, Chrome, Pat', 'deals.example, Edge, Pat', 'news.example, Edge, Pat'];
  assert.deepEqual([out.fine, out.fineLeft], [['', n.words.change], 0]);
  assert.match(out.fineSaid, /by choice/);
  assert.deepEqual(out.fineBox, [names.map((x) => choice('Block', x, 'keep')), 'Keep']);
  assert.deepEqual(asked[asked.length - 1].browsers, [{ browser: 'Microsoft Edge', profiles: { Default: ['deals.example'] } }]);
  assert.deepEqual(out.fineCard, [n.words.done.one + ' ' + fill(n.words.keptDone.many, { n: 2 }), n.words.change]);

  // Protection.
  assert.deepEqual([out.pua.title, out.pua.text, out.pua.yes], [s.title, '', 'Turn on']);
  assert.deepEqual(out.pua.items, [s.names.pua, s.names.tamper, 'You turn this one on yourself. The next step takes you there.']);
  const on = fill(s.words.done, { names: s.names.pua });
  assert.deepEqual([out.puaDone.items, out.puaDone.yes, out.puaDone.no, out.puaCard], [[on, s.words.tamper], s.words.open, 'Close', [on + again, s.button.many]]);
  assert.deepEqual([out.fw.items, out.fwNot.items, out.fwNot.yes, out.fwCard], [[s.names.firewall], [fill(s.words.failed, { names: s.names.firewall })], 'OK', ['', s.button.one]]);
  assert.deepEqual(asked.filter((x) => x.do === 'settings').map((x) => x.ids), [['pua'], ['firewall']]);
  assert.deepEqual(out.page, ['explorer.exe', '"windowsdefender://threatsettings/"', false]);
  assert.match(out.updating, /^Wait for the updates to finish/);
  assert.match(out.checking, /^Wait for the check to finish/);
  assert.match(out.missing, /^Some of the app's files are missing/);
  assert.equal(out.old, 0);
}));

test('a finished check takes what the buttons did off the cards, and an older list of programs to update with it', { skip, timeout: 300000 }, () => withDir((dir) => {
  saved(dir, [[1, SCAN]]);
  fs.writeFileSync(path.join(dir, 'scan.json'), SCAN);
  fs.writeFileSync(path.join(dir, 'bad.ps1'), 'exit 1');
  fs.writeFileSync(path.join(dir, 'check.ps1'), "param([switch]$Ui, [switch]$NoOpen, [string]$ScanFile)\r\n[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($ScanFile)); [IO.File]::WriteAllText($ScanFile, [IO.File]::ReadAllText('" + path.join(dir, 'scan.json') + "'))\r\n'@@QAC@@{\"t\":\"done\"}'");
  const out = lab(dir, 'en-CA', `
    $S.paths.AssessScript = '${path.join(dir, 'check.ps1')}'
    function Check { Show-Page 'overview'; Start-QacCheck $false; Wait-For { -not $S.checking -and -not $S.reportWait } }
    function Set-List([bool]$Waits) { $S.updatesStarted = $true; $S.updatesAt = Get-Date; $S.UpdatesHost.Content = 'the list'; $script:UW = @{ finished = $Waits } }
    $S.win.Show(); Update-QacData; Wait-For { -not $S.historyWait -and -not $S.reportWait }
    # A list that was made before the check is gone after it.
    Set-List $false; $S.fixDone['firewall'] = @{ text = 'On now: Firewall.'; all = $true }
    Check; $r.after = @($S.updatesStarted, "$($S.UpdatesHost.Content)", $S.fixDone.Count)
    # Its last page waits for an answer (Restart now): it stays.
    Set-List $true; Check; $r.waits = @($S.updatesStarted, "$($S.UpdatesHost.Content)")
    # A check that fails leaves both.
    $S.paths.AssessScript = '${path.join(dir, 'bad.ps1')}'; Set-List $false; $S.fixDone['firewall'] = @{ text = 'x'; all = $true }
    Check; $r.failed = @($S.updatesStarted, $S.fixDone.Count); if ($S.Overlay.Visibility -eq 'Visible') { Press $S.DlgYes }
    `);
  assert.deepEqual(out, { after: [false, '', 0], waits: [true, 'the list'], failed: [true, 1] });
}));
