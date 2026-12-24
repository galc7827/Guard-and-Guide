'use strict';
// Guard & Guide, the Windows window at work (apps/windows/QacApp.ps1): the real window, opened off the screen
// with made-up saved checks and used as a person would. A check is a small stand-in script; nothing on this
// computer is checked, updated, installed or changed. (The pages, words and plain helpers: qac-windows.test.js.)
// Windows only.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const Engine = require('../apps/core/app/engine.js');

const ROOT = path.join(__dirname, '..');
const WIN = path.join(ROOT, 'apps', 'windows');
const SAMPLES = path.join(ROOT, 'test', 'fixtures', 'samples');
const PRE = fs.readFileSync(path.join(SAMPLES, 'windows10-pre.json'), 'utf8');
const POST = fs.readFileSync(path.join(SAMPLES, 'windows10-post.json'), 'utf8');
const skip = process.platform !== 'win32' && 'Windows only';

// Days ago by the calendar, as the app counts them (a day is not always 24 hours: the clocks change).
const ago = (days) => { const d = new Date(Math.floor(Date.now() / 1000) * 1000 - (days % 1) * 86400000); d.setDate(d.getDate() - Math.trunc(days)); return d; };
const iso = (d) => d.toISOString().replace('.000Z', 'Z');
const p2 = (n) => String(n).padStart(2, '0');
const stamp = (d) => d.getFullYear() + '-' + p2(d.getMonth() + 1) + '-' + p2(d.getDate()) + ' ' + p2(d.getHours()) + p2(d.getMinutes()) + p2(d.getSeconds());
// A data folder with these saved checks ([days ago, the scan as text]) and update runs.
const saved = (dir, checks, runs) => {
  fs.mkdirSync(path.join(dir, 'checks'), { recursive: true });
  for (const [days, scan] of checks) {
    const d = path.join(dir, 'checks', stamp(ago(days)));
    fs.mkdirSync(d);
    fs.writeFileSync(path.join(d, 'scan.json'), scan);
  }
  if (runs) fs.writeFileSync(path.join(dir, 'update.json'), JSON.stringify({ version: 1, runs }));
  return dir;
};

// The app's own script without its last part (which opens the window and waits), then the window made off
// the screen, then the test's own lines: they fill $r, which comes back. culture: the computer's regional
// format. early: lines to run before the window is made.
const START = `
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Initialize-QacWindow
$S = $script:QS
$S.win.WindowStartupLocation = 'Manual'; $S.win.Left = -20000; $S.win.Top = -20000; $S.win.Width = 1180; $S.win.Height = 800; $S.win.ShowInTaskbar = $false; $S.win.ShowActivated = $false
$S.frame = @{ Continue = $true }
$r = [ordered]@{}; $said = New-Object System.Collections.ArrayList
function Invoke-QacSay([string]$Text) { [void]$said.Add($Text) }
function Pump([int]$Ms = 0) { $t = [Diagnostics.Stopwatch]::StartNew(); do { $S.win.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background); if ($Ms) { Start-Sleep -Milliseconds 10 } } while ($t.ElapsedMilliseconds -lt $Ms) }
function Wait-For([scriptblock]$Is) { $t = [Diagnostics.Stopwatch]::StartNew(); while (-not (& $Is)) { if ($t.Elapsed.TotalSeconds -gt 200) { throw "Waited too long for: $Is" }; Pump 20 } }
function Read-All($El, $To) { $To.Add($El) | Out-Null; foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($El)) { if ($c -is [Windows.DependencyObject]) { Read-All $c $To } } }
function Get-All($El) { $l = New-Object System.Collections.ArrayList; Read-All $El $l; return $l }
function Words($El) { return @(Get-All $El | ForEach-Object { if ($_ -is [Windows.Controls.TextBlock]) { if ($_.Text) { $_.Text } else { -join @($_.Inlines | ForEach-Object { $_.Text }) } } }) }
function Find-Button($El, [string]$Id) { return @(Get-All $El | Where-Object { $_ -is [Windows.Controls.Button] -and [Windows.Automation.AutomationProperties]::GetAutomationId($_) -eq $Id })[0] }
function Press($B) { if (-not $B) { throw 'No such button' }; $B.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
function Send-Key($El, [string]$K, [string]$Event = 'KeyDownEvent') { $a = New-Object Windows.Input.KeyEventArgs([Windows.Input.Keyboard]::PrimaryDevice, [Windows.PresentationSource]::FromVisual($S.win), 0, [Windows.Input.Key]$K); $a.RoutedEvent = [Windows.UIElement]::$Event; $El.RaiseEvent($a) }
# (Another program that comes in front takes the keyboard from the window: then the part that gets it back.)
function Get-Focused { if ($S.win.IsActive) { return [Windows.Input.Keyboard]::FocusedElement }; return [Windows.Input.FocusManager]::GetFocusedElement($S.win) }
function Get-Focus { $f = Get-Focused; if ($f -is [Windows.FrameworkElement] -and $f.Name) { return $f.Name }; if ($f -is [Windows.DependencyObject]) { return [Windows.Automation.AutomationProperties]::GetAutomationId($f) } }
function Get-Name($El) { return [Windows.Automation.AutomationProperties]::GetName($El) }
`;
const END = `
$S.closing = $true; $S.win.Close()
ConvertTo-Json -Compress -Depth 6 -InputObject $r
exit 0
`;
const lab = (dir, culture, body, early) => {
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  const cut = app.lastIndexOf('# ---------------------------------------------------------------------- run --');
  assert.ok(cut > 0, 'the last part of QacApp.ps1');
  const file = path.join(dir, 'lab.ps1');
  fs.writeFileSync(file, app.slice(0, cut).split('$PSScriptRoot').join("'" + WIN + "'") + (early || '') + START + body + END);
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-Command',
    "[Threading.Thread]::CurrentThread.CurrentCulture = '" + culture + "'; [Globalization.CultureInfo]::DefaultThreadCurrentCulture = '" + culture + "'; & '" + file + "'; exit $LASTEXITCODE"], {
    encoding: 'utf8', timeout: 290000, windowsHide: true,
    env: Object.assign({}, process.env, { QAC_DATA_DIR: dir, QAC_TASK_PREFIX: 'QACTEST-' + path.basename(dir) + ' ', QAC_NO_MOTION: '1' })
  });
  assert.equal(r.status, 0, r.stdout + r.stderr);
  return JSON.parse(r.stdout.trim().split(/\r?\n/).pop());
};
const withDir = (go) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-app-'));
  try { go(dir); } finally { fs.rmSync(dir, { recursive: true, force: true }); }
};
const show = (x) => x.join(' | ');

// The report is made in a second runspace: with many checks it takes a while, and the window used to stand still.
test('the report: made while the window works, the newest check first, then all of them for History; one that cannot be made says so', { skip, timeout: 300000 }, () => withDir((dir) => {
  const run = JSON.parse(fs.readFileSync(path.join(SAMPLES, 'windows10-update.json'), 'utf8')).runs[0];
  Object.assign(run, { startedAt: iso(ago(10)), finishedAt: iso(new Date(ago(10).getTime() + 1200000)), log: 'update 2026-12-12 100000.log' });
  const good = [[30, PRE], [20, PRE], [3, POST]];
  const three = saved(path.join(dir, 'three'), good, [run]);
  fs.mkdirSync(path.join(three, 'logs')); fs.writeFileSync(path.join(three, 'logs', run.log), 'x');
  const none = saved(path.join(dir, 'none'), []);
  const odd = saved(path.join(dir, 'odd'), [[30, PRE], [1, '{"schema":"checkup/1", broken']]);
  const late = saved(path.join(dir, 'late'), [[30, PRE], [10 / 1440, POST]]);
  const broken = path.join(dir, 'broken');
  fs.mkdirSync(broken); fs.copyFileSync(path.join(WIN, 'QacCommon.ps1'), path.join(broken, 'QacCommon.ps1'));
  fs.writeFileSync(path.join(broken, 'QacEngine.ps1'), "function Get-QacReportModel { throw 'It broke.' }");
  // (A Thai regional format: its calendar is 543 years ahead.)
  const out = lab(dir, 'th-TH', `
    function Use-Data([string]$Dir) { $S.paths.DataDir = $Dir; $S.paths.ChecksDir = "$Dir\\checks"; $S.paths.UpdateFile = "$Dir\\update.json"; Update-QacData }
    $S.win.Show(); Pump
    Use-Data '${none}'
    $r.none = @{ waits = ($S.reportWait -or $S.historyWait); making = [bool]$S.reportJob; words = @(Words $S.ReportPanel) }
    Use-Data '${three}'
    $r.waits = [ordered]@{}
    foreach ($p in 'overview', 'history', 'home') { Show-Page $p; $r.waits[$p] = @(Words $S.ReportPanel)[0] }
    Show-Page 'updates'; $r.waits.updates = @(Words $S.UpdatesHost.Content)[0]
    Show-Page 'settings'; Invoke-QacSaveLatest; $r.waits.save = $S.SaveNote.Text
    Show-Page 'overview'
    Wait-For { -not $S.historyWait }
    $r.model = @{ score = $S.model.score; headline = $S.model.headline; history = @($S.model.history | ForEach-Object { "$($_.kind) $($_.at) $($_.score)" }) }
    $r.overview = @(Words $S.ReportPanel); $r.said = @($said)
    # The second runspace: the same way to write dates, and only Windows' own modules, there and in what it starts.
    $ps = [powershell]::Create(); $ps.Runspace = $S.reportSpace
    $r.second = @($ps.AddScript('[Threading.Thread]::CurrentThread.CurrentCulture.Name; Get-Date -Format yyyy').Invoke() | ForEach-Object { "$_" }); $ps.Dispose()
    $r.modules = @($env:PSModulePath, "$(& "$PSHOME\\powershell.exe" -NoProfile -Command '$env:PSModulePath')")

    # The newest is handed over first; History waits for all of them.
    $all = @{ checks = $S.data.checks; updates = $S.data.updates; model = $S.model; failed = $false; cut = $false; all = $true }
    $two = $all.Clone(); $two.all = $false
    function Set-Made($Report, [bool]$End) { $S.reportJob = @{ ps = $null; out = @{ report = $Report }; async = @{ IsCompleted = $End } } }
    $S.reportWait = $true; $S.historyWait = $true; Set-Made $two $false
    Show-Page 'history'; Watch-QacReport
    $r.first = @([string]$S.reportWait, [string]$S.historyWait, @(Words $S.ReportPanel)[0])
    Set-Made $all $true; Watch-QacReport
    $r.then = @([string]$S.historyWait, [string][bool]$S.reportJob, @(Words $S.ReportPanel)[0])
    # A report read half-way down stays there when a new one of the same check is drawn (updates that ended).
    Show-Page 'overview'; Pump; $S.ReportScroll.ScrollToVerticalOffset(300); Pump
    $S.reportWait = $true; $S.historyWait = $true; Set-Made $all $true; Watch-QacReport; Pump; $r.scroll = $S.ReportScroll.VerticalOffset
    # A check saved while a report is made: that report is left out, and another is made.
    $old = $all.Clone(); $old.model = @{ score = 1; headline = 'Old'; history = @() }
    Set-Made $old $false; Update-QacData; Watch-QacReport; $r.old = @([string]$S.reportWait, [string]$S.model.score)
    $S.reportJob.async.IsCompleted = $true; Watch-QacReport; Wait-For { -not $S.historyWait }; $r.again = $S.model.score
    # A runspace that ends without a report.
    $S.reportWait = $true; $S.historyWait = $true; Set-Made $null $true; Watch-QacReport; $r.ended = @(Words $S.ReportPanel)[0]
    Use-Data '${three}'; Wait-For { -not $S.historyWait }

    # From History: a past check opens after its loading page; an update run opens to what was done.
    $at = @($S.data.checks)[0].at
    Show-Page 'history'; Press (Find-Button $S.ReportPanel "History-$at"); $r.opening = @(Words $S.ReportPanel)[0]
    Wait-For { $S.historyDetail }; $r.opened = @(Words $S.ReportPanel); $r.focus = @(Get-Focus)
    # (A report that is ready now does not take it away.)
    $S.historyWait = $true; Set-Made $all $true; Watch-QacReport; $r.stays = @(Words $S.ReportPanel).Count -eq $r.opened.Count
    Press (Find-Button $S.ReportPanel 'Btn-history'); $r.back = @(Words $S.ReportPanel)[0]
    Press (Find-Button $S.ReportPanel 'History-${run.finishedAt}'); $r.run = @(Words $S.ReportPanel)
    $r.log = @(Get-All $S.ReportPanel | Where-Object { $_ -is [Windows.Documents.Hyperlink] } | ForEach-Object { [Windows.Automation.AutomationProperties]::GetAutomationId($_) })
    # Left before it was ready: nothing is drawn over the page gone to.
    Show-Page 'history'; Invoke-QacAction 'openCheck' $at; Show-Page 'home'; Pump 200; $r.left = @($S.page, [string]$S.historyDetail, [string]((Words $S.ReportPanel) -contains 'Check and update this computer'))

    # The newest saved check is damaged: the report is the one before it. And when none can be made, it says so.
    Use-Data '${odd}'; Show-Page 'overview'; Wait-For { -not $S.historyWait }; $r.odd = @(Words $S.ReportPanel)
    $S.reportSpace.Dispose(); $S.reportSpace = $null; $S.paths.AppDir = '${broken}'
    Use-Data '${three}'; Show-Page 'history'; Wait-For { -not $S.historyWait }; $r.broken = @(@(Words $S.ReportPanel)[0], [string][bool](Find-Button $S.ReportPanel 'Btn-check'))
    Show-Page 'home'; $r.broken += @(Words $S.ReportPanel | Where-Object { $_ -match 'checked' })
    # Then the saved checks say whether one was made in the last hour: Updates opens after it, and does not check again and again.
    $r.lately = @([string](Test-QacCheckedLately)); Use-Data '${late}'; Wait-For { -not $S.historyWait }; $r.lately += @([string](Test-QacCheckedLately), [string]$S.reportFailed)`);
  assert.deepEqual([out.none.waits, out.none.making], [false, false], 'no saved check: nothing to make, nothing to wait for');
  assert.ok(out.none.words.includes('Not checked yet'), show(out.none.words));
  assert.deepEqual(out.waits, { overview: 'Getting your report ready', history: 'Getting your past checks ready', home: 'Getting your report ready', updates: 'Getting your report ready', save: 'Your report is still being made. Try again in a moment.' });
  // What it shows in the end is the report of all the checks, as the shared engine makes it.
  const m = Engine.reportModel(good.map(([days, scan]) => ({ at: iso(ago(days)), scan: JSON.parse(scan) })), [run]);
  assert.equal(out.model.score, m.score); assert.equal(out.model.headline, m.headline);
  assert.equal(out.model.history.length, 4, 'three checks and an update run');
  assert.deepEqual(out.model.history.map((h) => h.split(' ')[0]), m.history.map((h) => h.kind));
  assert.ok(out.overview.includes(m.headline) && out.overview.includes('Full report'), show(out.overview));
  assert.ok(out.said.includes(m.headline + '. Score ' + m.score + ' out of 100.'), 'said to a screen reader when it is ready: ' + show(out.said));
  assert.deepEqual(out.second, ['', String(new Date().getFullYear())], 'dates are written the same way on every computer');
  for (const x of out.modules) assert.deepEqual(x.split(';').filter((d) => !/^C:\\(Windows\\system32\\WindowsPowerShell\\v1\.0|Program Files\\WindowsPowerShell)\\Modules\\?$/i.test(d)), [], 'no modules from the Documents folder: ' + x);
  assert.deepEqual(out.first, ['False', 'True', 'Getting your past checks ready']);
  assert.deepEqual(out.then, ['False', 'False', 'History']);
  assert.equal(out.scroll, 300);
  assert.deepEqual(out.old, ['True', String(m.score)], 'never a report that a newer check has made old');
  assert.equal(out.again, m.score);
  assert.equal(out.ended, 'The report could not be made');
  assert.equal(out.opening, 'Getting your report ready');
  assert.ok(out.opened.includes('Back to History') && out.opened.some((x) => /^Checked on [A-Z][a-z]+ \d{1,2}, 20\d\d at \d{1,2}:\d\d [AP]M$/.test(x)), show(out.opened));
  assert.deepEqual(out.focus, ['ReportScroll'], 'the arrow keys scroll what was opened');
  assert.equal(out.stays, true);
  assert.equal(out.back, 'History');
  for (const w of ['Back to History', 'Updates', 'What was done', ...run.programs.map((p) => p.name)]) assert.ok(out.run.includes(w), w + ': ' + show(out.run));
  assert.deepEqual(out.log, ['Log-' + run.finishedAt], 'its technical log is here');
  assert.deepEqual(out.left, ['home', 'False', 'True']);
  assert.ok(out.odd.some((x) => /^Last checked 30 days ago, on /.test(x)), show(out.odd));
  assert.deepEqual(out.broken, ['The report could not be made', 'True', 'Last checked 3 days ago']);
  assert.deepEqual(out.lately, ['False', 'True', 'True']);
}));

test('the window: keyboard, focus, names for a screen reader, questions, larger text, small windows, and shutting down while updates run', { skip, timeout: 300000 }, (t) => withDir((dir) => {
  saved(dir, [[30, PRE], [3, POST]]);
  // (Installed, with the reminder on in its settings but not in Windows: setting it up failed.)
  fs.writeFileSync(path.join(dir, 'settings.json'), '{"reminder":true,"reminderDay":1}');
  const out = lab(dir, 'fi-FI', `
    $S.win.Show(); if ($S.win.ActualWidth -lt 1180) { '{"tooSmall":true}'; exit 0 }
    Update-QacData; Wait-For { -not $S.historyWait }
    # The page takes the keyboard, unless it is in the sidebar; its name, as a screen reader gets it, is the sidebar's.
    function Get-Given($El) { $peer = [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($El); if ($peer -and $peer.IsControlElement()) { return $peer.GetName() }; return '' }
    $r.pages = [ordered]@{}
    foreach ($p in 'overview', 'updates', 'history', 'settings', 'lessons', 'passwords', 'ai', 'home') { $S.wantUpdates = $false; Show-Page $p; Pump; $f = Get-Focused; $r.pages[$p] = @((Get-Focus), (Get-Given $f)) }
    # A closed box, or another page, is not given to it.
    $r.given = @((Get-Given $S.BtnAboutClose), (Get-Given $S.SettingsScreen)); Show-QacAbout; Pump; $r.given += Get-Given $S.BtnAboutClose; Close-QacAbout
    [void]$S.NavHome.Focus(); Show-Page 'history'; $r.sidebar = Get-Focus
    # Enter in the sidebar opens a page; on the page already shown it goes back to its list.
    Send-Key $S.NavSettings 'Return'; Pump; $r.enter = @($S.page)
    Send-Key $S.NavHistory 'Return'; Pump; $r.enter += $S.page
    Show-QacCheckDetail $S.ReportPanel $S.model; $S.historyDetail = $true; Send-Key $S.NavHistory 'Return'; Pump; $r.enter += [string]$S.historyDetail
    # A question: it has the keyboard, the page cannot take it, Esc is its "No" or its only button, and the focus goes back.
    Show-Page 'overview'; Pump
    $b = Find-Button $S.ReportPanel 'Btn-score'; [void]$b.Focus(); Press $b; Pump
    Set-QacFocus $S.ReportScroll
    $r.score = @{ title = $S.DlgTitle.Text; text = $S.DlgText.Text; scale = @($S.GradeScale.Children | ForEach-Object { [Windows.Automation.AutomationProperties]::GetName($_) }); focus = Get-Focus; help = [Windows.Automation.AutomationProperties]::GetHelpText($S.DlgYes); yes = $S.DlgYes.Content; no = [string]$S.DlgNo.Visibility
      tab = @([string][Windows.Input.KeyboardNavigation]::GetTabNavigation($S.Overlay), [string][Windows.Input.KeyboardNavigation]::GetDirectionalNavigation($S.Overlay)) }
    Send-Key $S.win 'Escape' 'PreviewKeyDownEvent'; Pump; $r.score.after = @([string]$S.Overlay.Visibility, (Get-Focus))
    $script:answer = ''
    Show-QacDialog 'Stop?' 'Really?' 'Stop' 'Keep going' { $script:answer = 'yes' }; Send-Key $S.win 'Escape' 'PreviewKeyDownEvent'; $r.esc = @([string]$S.Overlay.Visibility, $script:answer)
    Show-QacDialog 'Saved' 'It is saved.' 'OK' '' { $script:answer = 'ok' }; Send-Key $S.win 'Escape' 'PreviewKeyDownEvent'; $r.esc += $script:answer
    # A screen reader that asks to be told what the window says by itself (a check that ends) is told.
    Add-Type -AssemblyName UIAutomationTypes
    [void][Windows.UIElement].Assembly.GetType('MS.Internal.Automation.EventMap').GetMethod('AddEvent', [Reflection.BindingFlags]'NonPublic,Static').Invoke($null, @([Windows.Automation.AutomationElementIdentifiers]::NotificationEvent.Id))
    $r.heard = [Windows.Automation.Peers.AutomationPeer]::ListenerExists('Notification')
    # A small window: everything is inside it, and the boxes keep their button.
    function Test-Inside($El) { $r0 = $S.win.Content; $at = $El.TranslatePoint((New-Object Windows.Point 0, 0), $r0); return ($at.X -ge -0.5 -and $at.Y -ge -0.5 -and ($at.X + $El.ActualWidth) -le ($r0.ActualWidth + 0.5) -and ($at.Y + $El.ActualHeight) -le ($r0.ActualHeight + 0.5)) }
    $S.win.Width = 720; $S.win.Height = 480; Show-Page 'settings'; Pump 100
    $r.small = [ordered]@{ window = @($S.win.ActualWidth, $S.win.ActualHeight) }
    $S.DayBox.BringIntoView(); Pump
    $r.small.day = @(foreach ($c in $S.DayRow.Children) { if ($c.Visibility -eq 'Visible') { Test-Inside $c } })
    Show-QacAbout; Pump; $r.small.about = Test-Inside $S.BtnAboutClose; Close-QacAbout
    Invoke-QacAction 'score' ''; Pump; $r.small.question = @((Test-Inside $S.DlgYes), (Test-Inside $S.DlgTitle)); Close-QacDialog $false
    # Windows' "Text size": larger as far as there is room.
    $S.win.Width = 1180; $S.win.Height = 800; Pump 100; $S.textSize = 1.5; Update-QacScale; $r.text = @($S.scale)
    $S.win.Width = 720; Pump 100; $r.text += $S.scale
    $S.win.Width = 1180; $S.textSize = 1.0; Pump 100; Update-QacScale; $r.text += $S.scale
    # While updates run, Windows asks before it shuts down.
    Add-Type -Namespace Lab -Name User -MemberDefinition '[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, IntPtr l); [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool ShutdownBlockReasonQuery(IntPtr h, System.Text.StringBuilder b, ref uint n);'
    $h = (New-Object Windows.Interop.WindowInteropHelper($S.win)).Handle
    function Ask { $b = New-Object Text.StringBuilder 256; $n = [uint32]256; [void][Lab.User]::ShutdownBlockReasonQuery($h, $b, [ref]$n); return @([int][Lab.User]::SendMessage($h, 0x11, [IntPtr]::Zero, [IntPtr]::Zero), "$b") }
    $r.before = @(Ask); & $script:QacOnBusy $true; $r.during = @(Ask) + @([string]$S.updateBusy); $r.historyBefore = [string]$S.historyWait
    & $script:QacOnBusy $false; $r.after = @(Ask) + @([string]$S.updateBusy); $r.historyAfter = [string]$S.historyWait; Wait-For { -not $S.historyWait }
    # The reminder shows as Windows has it.
    Show-Page 'settings'; $r.reminder = [string]$S.ReminderBox.IsChecked; $r.saved = [IO.File]::ReadAllText($S.paths.SettingsFile)
    $r.larger = Get-QacTextSize`, '\n$script:QacInstalled = $true\n');
  // (Connected from a phone, or not connected: Windows makes the window smaller than these checks need.)
  if (out.tooSmall) return t.skip('this screen is too small');
  assert.deepEqual(out.pages, { overview: ['ReportScroll', 'Last report'], updates: ['UpdatesHost', 'Updates'], history: ['ReportScroll', 'History'], settings: ['SettingsScreen', 'Settings'], lessons: ['LessonsScreen', 'Scam safety'], passwords: ['PasswordScreen', 'Password strength'], ai: ['AiScreen', 'Learn about AI'], home: ['ReportScroll', 'Home'] });
  assert.deepEqual(out.given, ['', '', 'Close'], 'only what shows');
  assert.equal(out.sidebar, 'NavHome', 'the arrow keys go on through the sidebar');
  assert.deepEqual(out.enter, ['settings', 'history', 'False']);
  const s = out.score;
  assert.deepEqual([s.title, s.focus, s.yes, s.no], ['How the score works', 'DlgYes', 'Close', 'Collapsed']);
  assert.deepEqual(s.scale, ['A: 90 to 100', 'B: 80 to 89', 'C: 65 to 79', 'D: 50 to 64', 'F: below 50']);
  assert.ok(!s.text.includes('A: 90'), 'no duplicate paragraph of grades');
  assert.equal(s.help, s.title + '\n' + s.text + '\n\n' + s.scale.join('. ') + '.', 'the spoken grade ranges accompany the Close button');
  assert.deepEqual(s.tab, ['Cycle', 'Contained'], 'Tab and the arrow keys stay in the question');
  assert.deepEqual(s.after, ['Collapsed', 'Btn-score'], 'back where it was');
  assert.deepEqual(out.esc, ['Collapsed', '', 'ok']);
  assert.equal(out.heard, true, 'WPF passes on what the window says');
  assert.ok(out.small.window[0] <= 730 && out.small.window[1] <= 620, JSON.stringify(out.small.window));
  assert.ok(out.small.day.length >= 4 && out.small.day.every(Boolean), 'the reminder\'s choices: ' + out.small.day);
  assert.deepEqual([out.small.about, out.small.question], [true, [true, true]]);
  assert.ok(out.text[0] > 1.3 && out.text[0] <= 1.5, 'larger: ' + out.text[0]);
  assert.ok(out.text[1] < 1.05, 'a narrow window has no room for it: ' + out.text[1]);
  assert.ok(out.text[2] <= 1, String(out.text[2]));
  assert.ok(out.larger >= 1 && out.larger <= 2.25);
  assert.deepEqual(out.before, [1, ''], 'no updates: Windows may shut down');
  assert.deepEqual(out.during, [0, 'Updates are still running. Stopping now could leave an update half done.', 'True']);
  assert.deepEqual(out.after, [1, '', 'False']);
  assert.deepEqual([out.historyBefore, out.historyAfter], ['False', 'True'], 'the run that ended is read, for History');
  assert.equal(out.reminder, 'False', 'shown off, so that it can be turned on again');
  assert.match(out.saved, /"reminder":true/, 'what was chosen is not changed by looking');
}));

test('a picture of a page is as large as asked for on any screen, and laid out for that size', { skip, timeout: 120000 }, () => withDir((dir) => {
  const png = path.join(dir, 'home.png');
  // (A window no larger than a phone's screen: the sidebar is its rail of icons.)
  const out = lab(dir, 'en-CA', `
    $S.win.MinWidth = 100; $S.win.MaxWidth = 412; $S.win.MaxHeight = 500
    $S.win.Show(); Show-Page 'home'; Pump; $r.before = @($S.Root.ActualWidth, $S.RailVersion.Text)
    $env:QAC_PREVIEW_SIZE = '1100x900'; $script:Q.Preview = '${png}'; Save-QacPicture; $r.after = @($S.RailVersion.Text)`);
  assert.ok(out.before[0] < 412 && /^\d/.test(out.before[1]), show(out.before));
  assert.match(out.after[0], /^Version /, 'the whole sidebar');
  const b = fs.readFileSync(png), w = b.readUInt32BE(16);
  assert.ok(w > 1060 && w <= 1100 && b.readUInt32BE(20) === 900, w + ' x ' + b.readUInt32BE(20));
}));

test('a check from start to end: Start, the report and the updates; one that fails can be tried again, and one that ends behind another page says so', { skip, timeout: 300000 }, () => withDir((dir) => {
  saved(dir, [[30, PRE]]);
  const how = path.join(dir, 'how.txt');
  const check = path.join(dir, 'check.ps1');
  fs.writeFileSync(path.join(dir, 'sample.json'), POST);
  // The same computer after a firmware update: a restart and an update are waiting, and Windows paused the drive's encryption.
  const firmware = JSON.parse(POST); Object.assign(firmware.updates, { rebootPending: true, scanned: true, pending: [{ title: '2026-12 Cumulative Update for Windows 10' }] }); firmware.security.encryption = { method: 'BitLocker', enabled: false, status: 'Suspended' };
  fs.writeFileSync(path.join(dir, 'firmware.json'), JSON.stringify(firmware));
  // The run it came from, as UpdateCore.ps1 saves one that ended this many minutes ago.
  const uncertain = (minutes) => JSON.stringify({ version: 1, runs: [{ id: 'a', startedAt: iso(ago((minutes + 20) / 1440)), finishedAt: iso(ago(minutes / 1440)), programs: [], restartNeeded: true, dryRun: false,
    steps: [{ key: 'drivers', state: 'attention', message: 'Firmware update status is uncertain. Do not restart or turn off this PC. The update tool is still working.' }] }] });
  // The stand-in: its steps, then the sample as the check (written now, as the real one: a copy keeps its old date), or an error.
  fs.writeFileSync(check, `param([switch]$Ui, [switch]$NoOpen, [string]$ScanFile)
    function Say($o) { '@@QAC@@' + (ConvertTo-Json -Compress $o) }
    Say @{ t = 'start'; total = 2 }; Say @{ t = 'step'; name = 'Storage' }
    if ([IO.File]::ReadAllText('${how}') -eq 'fail') { [Console]::Error.WriteLine('Drive   not found.'); exit 1 }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($ScanFile)); [IO.File]::WriteAllText($ScanFile, [IO.File]::ReadAllText('${path.join(dir, 'sample.json')}'))
    Say @{ t = 'done' }`);
  const out = lab(dir, 'ar-SA', `
    function Set-How([string]$To) { [IO.File]::WriteAllText('${how}', $To) }
    function Get-Note { return @([string]$S.CheckNote.Visibility, $S.CheckNoteText.Text, [string]$S.BtnCheckNote.Content) }
    function Wait-Check { Wait-For { -not $S.checking -and -not $S.reportWait } }
    $S.paths.AssessScript = '${check}'
    $S.win.Show(); Update-QacData; Wait-For { -not $S.historyWait }
    # Start: it fails, says why in plain words, and Try again goes on as Start did: the report, with "Continue to updates".
    Set-How 'fail'; Show-Page 'home'; Press (Find-Button $S.ReportPanel 'Btn-start')
    $r.checking = @($S.page, (Get-Focus), (Get-Name $S.CheckScreen), $S.ChkSub.Text)
    Wait-Check; $r.failed = @($S.page, $S.ChkTitle.Text, $S.ChkSub.Text, (Get-Focus))
    Set-How 'ok'; Press $S.BtnRetry; Wait-Check
    $r.pdf = Get-Name (Find-Button $S.ReportPanel 'Btn-printReport')
    $folder = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders','{374DE290-123F-4565-9164-39C4925E467B}', $null)
    if (!$folder) { $folder = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads' }
    $r.downloads = $true
    foreach ($print in @($false,$true)) {
        $dialog = New-QacReportDialog $S.model $print
        if ($dialog.InitialDirectory -ne $folder -or $dialog.FileName -notlike 'Guard & Guide - Computer Health*.pdf') { $r.downloads = $false }
    }
    # Started with an administrator's account on someone else's desktop: that person's Downloads, also where they moved it.
    foreach ($d in 'theirs\\Downloads', 'moved') { [void][IO.Directory]::CreateDirectory('${dir}\\' + $d) }
    function Get-Process { return @{ UserName = 'NT AUTHORITY\\SYSTEM'; SessionId = [Diagnostics.Process]::GetCurrentProcess().SessionId } }
    function Get-ItemProperty([string]$Path) { if ($Path -like '*\\ProfileList\\S-1-5-18') { return @{ ProfileImagePath = '${dir}\\theirs' } } }
    function Get-Item([string]$Path) {
        if ($Path -notlike 'Registry::HKEY_USERS\\S-1-5-18\\*\\Explorer\\User Shell Folders') { throw 'Not asked for: ' + $Path }
        $key = New-Object psobject; Add-Member -InputObject $key ScriptMethod GetValue { if ($args[2] -eq 'DoNotExpandEnvironmentNames') { $script:set } else { 'C:\\' } }; return $key
    }
    $r.theirs = @(foreach ($to in '%USERPROFILE%\\Downloads', '${dir}\\moved', '${dir}\\not there', '\\\\server.example.com\\pat', '') { $script:set = $to; (New-QacReportDialog $S.model $false).InitialDirectory })
    Remove-Item function:Get-Process, function:Get-ItemProperty, function:Get-Item
    # Saved; then with a name that is no PDF, and over a report that is open.
    function New-QacReportDialog { $d = New-Object psobject -Property @{ FileName = $script:to }; Add-Member -InputObject $d ScriptMethod ShowDialog { $true }; return $d }
    $write = (Get-Item function:Write-QacReportPdf).ScriptBlock
    function Write-QacReportPdf { $script:pointer = [string][Windows.Input.Mouse]::OverrideCursor; & $write @args }
    $r.save = @(foreach ($name in 'a.pdf', 'a.txt', 'a.pdf') {
        $script:to = '${dir}\\' + $name
        [string](Save-QacReportFile $S.model); $S.DlgText.Text
        if ($name -eq 'a.txt') { $open = [IO.File]::Open('${dir}\\a.pdf', 'Open', 'Read', 'None') }
    })
    $open.Dispose(); Close-QacDialog $false; $r.files = @([IO.Directory]::GetFiles('${dir}', 'a.*') | Split-Path -Leaf)
    $r.pointer = @($script:pointer, [string][Windows.Input.Mouse]::OverrideCursor)
    $r.done = @{ page = $S.page; words = @(Words $S.ReportPanel); next = [bool](Find-Button $S.ReportPanel 'Btn-next'); year = [IO.Path]::GetFileName(@([IO.Directory]::GetDirectories($S.paths.ChecksDir) | Sort-Object)[-1]).Substring(0, 4); note = @(Get-Note)[0] }
    # The card stays until the report is left.
    Show-Page 'settings'; Show-Page 'overview'; $r.once = [bool](Find-Button $S.ReportPanel 'Btn-next')
    # A check that ends while Settings is open: a line says so, and opens the report (with the card).
    Start-Sleep -Milliseconds 1100
    $S.thenUpdate = $true; $S.thenUpdateNav = 'home'; Start-QacCheck $false; Show-Page 'settings'; Wait-Check; $r.note = @(Get-Note) + @($S.page)
    Press $S.BtnCheckNote; $r.noteOpens = @($S.page, [string]$S.CheckNote.Visibility, [string][bool](Find-Button $S.ReportPanel 'Btn-next'))
    # The same with one that fails: what went wrong shows once, then the last report again.
    Set-How 'fail'; Start-QacCheck $false; Show-Page 'settings'; Wait-Check; $r.failNote = @(Get-Note)
    Press $S.BtnCheckNote; $r.failOpens = @($S.page, $S.ChkTitle.Text, [string]$S.CheckNote.Visibility); Invoke-QacNav 'overview'; $r.failOnce = $S.page
    # Updates that could not open: Try again.
    Show-Page 'updates'; Show-UpdatesFailed 'Word  one'
    $r.updates = @{ words = @(Words $S.UpdatesHost.Content) }; $S.wantUpdates = $false
    $b = Find-Button $S.UpdatesHost.Content 'Btn-update'; $r.updates.words += $b.Content; Press $b; $r.updates.again = [string]$S.wantUpdates; $S.wantUpdates = $false
    # They opened, but looking for updates failed and their page still says so: Updates pressed again looks once more.
    $page = New-Object Windows.Controls.Grid; $S.UpdatesHost.Content = $page; $S.updatesStarted = $true
    $script:UWE = @{ timer = (New-Object Windows.Threading.DispatcherTimer); loading = $page }
    $script:UWE.timer.Start(); Invoke-QacNav 'updates'; $r.looking = [string]$S.wantUpdates
    $script:UWE.timer.Stop(); Invoke-QacNav 'updates'; $r.lookFailed = [string]$S.wantUpdates; $S.wantUpdates = $false
    # The updates' last button: their page goes, and the computer is checked again.
    Set-How 'ok'; Start-Sleep -Milliseconds 1100; $S.UpdatesHost.Content = $page; $S.updatesStarted = $true
    & $script:QacOnDone $null; $r.after = @($S.ChkTitle.Text, [string]$S.updatesStarted, [string][bool]$S.UpdatesHost.Content); Wait-Check; $r.last = $S.page
    # A firmware update that may still be finishing, as its saved run says: for an hour no report says to restart. It ended
    # 10 minutes ago and Continue was not pressed: the last report, the same check from History, and a new check.
    # (Windows started yesterday, whenever this computer did.)
    $yesterday = 'function global:Get-CimInstance { return @{ LastBootUpTime = [datetime]::Now.AddDays(-1) } }'
    & ([scriptblock]::Create($yesterday)); $ps = [powershell]::Create(); $ps.Runspace = $S.reportSpace; [void]$ps.AddScript($yesterday).Invoke(); $ps.Dispose()
    function Get-Steps($M) { return @(@($M.attention) + @($M.sections | ForEach-Object { $_.items }) + @($M.optional) | Where-Object { @('updates-pending', 'reboot', 'encryption') -contains $_.id } | ForEach-Object { $_.id + ': ' + $_.action }) }
    [IO.File]::Copy('${path.join(dir, 'firmware.json')}', '${path.join(dir, 'sample.json')}', $true); Start-Sleep -Milliseconds 1100
    Start-QacCheck $false; Wait-Check
    [IO.File]::WriteAllText($S.paths.UpdateFile, '${uncertain(10)}'); & $script:QacOnBusy $false; Wait-For { -not $S.historyWait }
    $r.hold = [ordered]@{ last = @(Get-Steps $S.model); past = @(Get-Steps (Get-QacModelAt @($S.data.checks)[-1].at)) }
    Start-Sleep -Milliseconds 1100; Start-QacCheck $false; Wait-Check; $r.hold.again = @(Get-Steps $S.model)
    # Continue pressed the next morning: the hour counts from the end of the run.
    [IO.File]::WriteAllText($S.paths.UpdateFile, '${uncertain(720)}'); Start-Sleep -Milliseconds 1100
    & $script:QacOnDone @{ powerHold = $true }; Wait-Check; $r.over = @(Get-Steps $S.model)
    $S.model.changes = @{ afterUpdate = $true }
    Show-QacOverviewPage $S.ReportPanel $S.model
    $r.afterPdf = Get-Name (Find-Button $S.ReportPanel 'Btn-printReport')`);
  assert.deepEqual(out.checking.slice(0, 3), ['checking', 'CheckScreen', 'Checking your computer']);
  assert.match(out.checking[3], /^Step 1 of 2: when the check is done, you see your score, then the updates\. /);
  assert.deepEqual([out.failed[0], out.failed[1], out.failed[3]], ['checking', 'The check stopped before it finished', 'BtnRetry']);
  assert.match(out.failed[2], /^It stopped while: [^\n]+\. Try again\. If it keeps happening, restart the computer first\.\n\nTechnical details: Drive not found\.$/, 'what to do first; the computer\'s own words last');
  assert.equal(out.downloads, true);
  const own = path.join(dir, 'theirs', 'Downloads');
  assert.deepEqual(out.theirs, [own, path.join(dir, 'moved'), own, own, own], 'theirs, where they moved it; never one on a server');
  assert.deepEqual(out.save.slice(0, 5), ['True', 'It is saved as "a.pdf" in ' + dir + '.', 'False', 'Choose a file name ending in .pdf. Then try again.', 'False']);
  assert.match(out.save[5], /^Close the report if it is open, or choose another folder\. Then try again\.\n\nTechnical details: \S/);
  assert.deepEqual(out.files, ['a.pdf'], 'nothing half-made is left behind');
  assert.deepEqual(out.pointer, ['Wait', ''], 'busy only while it saves');
  assert.equal(out.pdf, 'Save health report (PDF)');
  assert.equal(out.afterPdf, 'Save update results (PDF)');
  assert.equal(out.done.page, 'overview');
  assert.ok(out.done.words.includes('Your check is done') && out.done.next, show(out.done.words));
  assert.equal(out.done.year, String(new Date().getFullYear()), 'saved under a date every computer reads the same');
  assert.equal(out.done.note, 'Collapsed');
  assert.equal(out.once, false);
  assert.deepEqual(out.note, ['Visible', 'Your check is done.', 'See your report', 'settings']);
  assert.deepEqual(out.noteOpens, ['overview', 'Collapsed', 'True']);
  assert.deepEqual(out.failNote, ['Visible', 'The check did not finish.', 'See what happened']);
  assert.deepEqual(out.failOpens, ['checking', 'The check stopped before it finished', 'Collapsed']);
  assert.equal(out.failOnce, 'overview');
  assert.deepEqual(out.updates.words, ['Updates could not open', 'Try again. If it keeps happening, restart the computer first.\n\nTechnical details: Word one', 'Try again']);
  assert.equal(out.updates.again, 'True');
  assert.deepEqual([out.looking, out.lookFailed], ['False', 'True']);
  assert.deepEqual(out.after, ['Checking your computer again', 'False', 'False']);
  assert.equal(out.last, 'overview');
  const words = /\$FirmwareHoldWords = '([^']+)'/.exec(fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateCore.ps1'), 'utf8'))[1];
  const both = ['updates-pending: ' + words, 'reboot: ' + words];
  for (const k of ['last', 'past', 'again']) assert.deepEqual(out.hold[k], [...both, ...both, 'encryption: ', 'encryption: '], k);
  assert.deepEqual(out.over.map((s) => /^\S+: (?:.*(restart (?:the (?:computer|PC)|if it asks)))?/i.exec(s)[1] || ''), ['restart if it asks', 'Restart the computer', 'restart if it asks', 'Restart the computer', '', 'restart the PC'], show(out.over));
}));

test('Updates: a check comes first and says what comes after it; what changes by itself is said, and the page has the keyboard; See the last report still opens the report meanwhile', { skip, timeout: 300000 }, () => withDir((dir) => {
  saved(dir, [[30, PRE]]);
  const wait = path.join(dir, 'wait.txt'), sample = path.join(dir, 'sample.json'), check = path.join(dir, 'check.ps1');
  fs.writeFileSync(sample, POST); fs.writeFileSync(path.join(dir, 'pre.json'), PRE);
  // The stand-in: the sample as the check, once nothing holds it back.
  fs.writeFileSync(check, `param([switch]$Ui, [switch]$NoOpen, [string]$ScanFile)
    while ([IO.File]::Exists('${wait}')) { Start-Sleep -Milliseconds 50 }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($ScanFile)); [IO.File]::WriteAllText($ScanFile, [IO.File]::ReadAllText('${sample}')); '@@QAC@@{"t":"done"}'`);
  const out = lab(dir, 'en-CA', `
    function Start-Held { [IO.File]::WriteAllText('${wait}', ''); Show-Page 'home'; Press (Find-Button $S.ReportPanel 'Btn-check'); Show-Page 'home'; $said.Clear() }
    function Wait-Check { [IO.File]::Delete('${wait}'); Wait-For { -not $S.checking -and -not $S.reportWait }; Pump }
    function Press-Start { $b = Find-Button $S.ReportPanel 'Btn-start'; [void]$b.Focus(); Press $b; Pump; return @($S.page, (Get-Focus), $said[-1]) }
    $S.paths.AssessScript = '${check}'
    # Updates pressed as the app opens, while the report of the last check is still being made.
    $S.win.Show(); Update-QacData; Invoke-QacNav 'updates'; $r.words = $S.ChkSub.Text
    Wait-Check; $r.end = @($S.page, [string]$S.wantUpdates, (Get-Focus)); $r.said = @($said)
    # Start on Home while a check runs: the Updates page waits for it, and they open there.
    Clear-QacUpdates; Start-Held; $r.start = @(Press-Start)
    Wait-Check; $r.opens = @([string]$S.updatesStarted, (Get-Focus), $said[-1])
    # Their screens are open since a moment ago: they are greyed while the next check runs, and cannot take the keyboard.
    Start-Held; $r.greyed = @(Press-Start)
    Wait-Check; $r.free = @([string]$S.UpdatesHost.IsEnabled, (Get-Focus), $said[-1])
    # See the last report while a check runs: that report, and then the new one by itself.
    [IO.File]::WriteAllText('${sample}', [IO.File]::ReadAllText('${path.join(dir, 'pre.json')}')); $last = $S.model.score
    Start-Held; Press (Find-Button $S.ReportPanel 'Btn-report'); Pump; $r.last = @($S.page, [string](@(Words $S.ReportPanel) -contains "$last"))
    Wait-Check; $r.new = @($S.page, [string]($S.model.score -ne $last), [string](@(Words $S.ReportPanel) -contains "$($S.model.score)"), [string]$S.CheckNote.Visibility)`);
  assert.match(out.words, /^Step 1 of 2: when the check is done, the updates open\. /);
  assert.deepEqual(out.end, ['updates', 'True', 'UpdatesHost'], 'and they do');
  assert.match(out.said[0], /^Checking your computer\. Step 1 of 2: /);
  assert.ok(out.said.indexOf('Getting your report ready. The updates open right after. This takes a moment.') > 0, 'the check has ended: ' + show(out.said));
  assert.deepEqual(out.start, ['updates', 'UpdatesHost', 'Your computer is being checked. Updates can start when the check has finished.']);
  assert.deepEqual(out.opens, ['True', 'UpdatesHost', 'Getting your report ready. The updates open right after. This takes a moment.']);
  assert.deepEqual(out.greyed, ['updates', 'NavUpdates', 'Your computer is being checked. Updates can start when the check has finished.']);
  assert.deepEqual(out.free, ['True', 'NavUpdates', 'Your check is done.']);
  assert.deepEqual(out.last, ['overview', 'True']);
  assert.deepEqual(out.new, ['overview', 'True', 'True', 'Collapsed']);
}));

// The program that started it then says so ("Guard & Guide closed unexpectedly"). Before, no window showed at all.
test('a part of the app that is missing or damaged ends it with 3', { skip, timeout: 120000 }, () => withDir((dir) => {
  const win = path.join(dir, 'apps', 'windows');
  fs.mkdirSync(win, { recursive: true });
  for (const f of ['QacApp.ps1', 'QacCommon.ps1']) fs.copyFileSync(path.join(WIN, f), path.join(win, f));
  const start = () => spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(win, 'QacApp.ps1'), '-Preview', path.join(dir, 'x.png')], { encoding: 'utf8', timeout: 60000, windowsHide: true }).status;
  assert.equal(start(), 3, 'missing');
  fs.writeFileSync(path.join(win, 'QacWindow.xaml.ps1'), "$script:QacXaml = @'\r\n<Window");
  assert.equal(start(), 3, 'damaged');
}));
