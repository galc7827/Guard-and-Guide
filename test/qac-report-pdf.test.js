'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { spawnSync } = require('child_process');

const root = path.resolve(__dirname, '..');
test('PDF: the offline Windows renderer matches the reviewed NuGet package', () => {
  const lib = fs.readFileSync(path.join(root, 'apps/windows/PdfSharp.dll'));
  assert.equal(crypto.createHash('sha256').update(lib).digest('hex'), '2fa0893c6a1a8e64342e65e5464fad417376bd2cc984e53575f5829b07e6a067');
  const app = fs.readFileSync(path.join(root, 'apps/windows/QacApp.ps1'), 'utf8');
  assert.match(app, /Write-QacReportPdf \$Model \$dlg.FileName/);
  assert.ok(app.includes("$dlg.DefaultExt = '.pdf'"));
});

test('PDF: save and replace, long rows, empty results and locked destination', { skip: process.platform !== 'win32', timeout: 120000 }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gg-pdf-'));
  try {
    const script = `
      $ErrorActionPreference = 'Stop'
      . ./apps/windows/QacCommon.ps1
      . ./apps/windows/QacEngine.ps1
      . ./apps/windows/QacPages.ps1
      . ./apps/windows/QacReportPdf.ps1
      . ./test/fixtures/pats-laptop.ps1
      $m = Get-QacReportModel -Checks @(Get-QacSampleChecks) -Updates @()
      $path = Join-Path $env:GG_TEST_OUT 'sample.pdf'
      [IO.File]::WriteAllText($path, 'old')
      Write-QacReportPdf $m $path
      $from = "$pwd/test/fixtures/samples"
      $checks = @(@{at='2026-12-09T14:10:00Z';scan=Read-QacJsonFile "$from/windows10-pre.json"},
                  @{at='2026-12-10T21:10:00Z';scan=Read-QacJsonFile "$from/windows10-post.json"})
      $runs = (Read-QacJsonFile "$from/windows10-update.json").runs
      $before = Get-QacReportModel -Checks @($checks[0]) -Updates @()
      $after = Get-QacReportModel -Checks $checks -Updates $runs
      $ordinary = Get-QacReportModel -Checks $checks -Updates @()
      foreach ($pair in @(@($before,'Computer Health Before Updates'),@($after,'Computer Health After Updates'),@($ordinary,'Computer Health Report'))) {
        $stamp = (ConvertTo-QacLocal $pair[0].lastChecked).ToString("MMM d, yyyy 'at' h-mm-ss tt", [Globalization.CultureInfo]::InvariantCulture)
        $want = "Guard & Guide - $($pair[1]) - $stamp.pdf"
        if ((Get-QacPdfFileName $pair[0]) -cne $want) { throw "Expected $want" }
      }
      if (!$after.changes.afterUpdate -or !$after.changes.fixed.Count) { throw 'Expected verified improvements' }
      Write-QacReportPdf $after (Join-Path $env:GG_TEST_OUT 'after.pdf')
      $lock = [IO.File]::Open($path,'Open','Read','None')
      $failed = $false
      try { Write-QacReportPdf $m $path } catch { $failed = $true } finally { $lock.Dispose() }
      if (!$failed) { throw 'Locked file was replaced' }
      $m.attention[0].detail = 'A' * 5200 + ' End of long detail'
      $m.computer.name = 'Caf' + [char]233 + ' (A&B)'
      $m.score = 0
      Write-QacReportPdf $m (Join-Path $env:GG_TEST_OUT 'long.pdf')
      $m.attention = @(); $m.score = 100; $m.grade = 'A'; $m.changes = $null
      $m.headline = 'Your computer is in great shape'
      $m.sections = @(@{ title='Protection'; items=@(@{title='Firewall';status='pass';detail='On'}) })
      Write-QacReportPdf $m (Join-Path $env:GG_TEST_OUT 'clear.pdf')
      $failed = $false
      try { Write-QacReportPdf @{score=$null} $path } catch { $failed = $true }
      if (!$failed) { throw 'Missing score must not overwrite an existing report' }
    `;
    const run = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'RemoteSigned', '-Command', script], {
      cwd: root, env: { ...process.env, GG_TEST_OUT: dir }, encoding: 'utf8', timeout: 110000
    });
    assert.equal(run.status, 0, run.stderr + run.stdout);
    assert.deepEqual(fs.readdirSync(dir).sort(), ['after.pdf', 'clear.pdf', 'long.pdf', 'sample.pdf']);
    const pages = {};
    for (const name of fs.readdirSync(dir)) {
      const bytes = fs.readFileSync(path.join(dir,name)).toString('latin1');
      assert.match(bytes, /^%PDF-/);
      assert.match(bytes, /%%EOF\s*$/);
      pages[name] = (bytes.match(/\/Type\s*\/Page\b/g) || []).length;
    }
    assert.equal(pages['clear.pdf'], 1);
    assert.ok(pages['after.pdf'] > 1);
    assert.ok(pages['sample.pdf'] > 1 && pages['long.pdf'] > pages['sample.pdf']);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});
