'use strict';
// The real window (apps/windows/QacApp.ps1) for tests: opened off the screen with made-up saved checks, and used
// as a person would. For qac-windows-app.test.js and qac-windows-fix.test.js. Windows only.
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const WIN = path.join(ROOT, 'apps', 'windows');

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

module.exports = { lab, saved, withDir, iso, ago, stamp };
