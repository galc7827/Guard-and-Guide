'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const zlib = require('zlib');
const { spawnSync } = require('child_process');

const root = path.resolve(__dirname, '..');
test('PDF: the offline Windows renderer matches the reviewed NuGet package', () => {
  const lib = fs.readFileSync(path.join(root, 'apps/windows/PdfSharp.dll'));
  assert.equal(crypto.createHash('sha256').update(lib).digest('hex'), '2fa0893c6a1a8e64342e65e5464fad417376bd2cc984e53575f5829b07e6a067');
  const app = fs.readFileSync(path.join(root, 'apps/windows/QacApp.ps1'), 'utf8');
  assert.match(app, /Write-QacReportPdf \$Model \$dlg.FileName/);
  assert.ok(app.includes("$dlg.DefaultExt = '.pdf'"));
});

// The pages' drawing, and their lines of text in the order they are drawn. A letter its font does not have is '?'.
const read = (bytes) => {
  const parts = [...bytes.matchAll(/stream\r?\n([\s\S]*?)\r?\nendstream/g)].map((m) => {
    try { return zlib.inflateSync(Buffer.from(m[1], 'latin1')).toString('latin1'); } catch (e) { return ''; }
  });
  const letters = {};
  for (const m of parts.join('\n').matchAll(/^<(\w{4})><\1><(\w{4})>/gm)) letters[m[1]] = m[1] === '0000' ? '?' : String.fromCharCode(parseInt(m[2], 16));
  const drawing = parts.filter((p) => / Tj/.test(p)).join('\n');
  return { drawing, lines: [...drawing.matchAll(/<([\s\w]+)> Tj/g)].map((m) => m[1].replace(/\s/g, '').replace(/\w{4}/g, (g) => letters[g])) };
};

const show = (x) => x.join(' | ');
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
      $after.attention = @(@{id='os-support';status='fail';title='System no longer gets security fixes'},
                           @{id='disk-health';status='fail';title='Drive may be failing';action='Back up your files now.'},
                           @{id='browsers';status='fail';variant='frozen';title='Web browsers can no longer be updated'},
                           @{id='wifi-signal';status='warn';title='Weak Wi-Fi'},
                           @{id='battery';status='fail';title='Battery is worn'}, @{id='storage-type';status='warn';title='Slow drive'})
      $after.programs.flagged = @(@{verdict='ask';name=(-join [char[]](0x5fae,0x4fe1,0x628,0x631,0xd83c,0xdfe0)) + ' WeChat'},
                                  @{verdict='ask';name="One$([char]0)two Caf$([char]233)"},
                                  @{verdict='ask';name="Tie$([char]0x302)$([char]0x301)ng Vie$([char]0x323)$([char]0x302)t"}, @{verdict='ask';name="Half $([char]0xd83c)letter"})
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
    const pages = {}, text = {};
    for (const name of fs.readdirSync(dir)) {
      const bytes = fs.readFileSync(path.join(dir,name)).toString('latin1');
      assert.match(bytes, /^%PDF-/);
      assert.match(bytes, /%%EOF\s*$/);
      assert.ok(bytes.includes('/Lang(en-CA)') && bytes.includes('/DisplayDocTitle true'), 'its language and title, for screen readers');
      text[name] = read(bytes);
      assert.ok(!text[name].lines.some((l) => l.includes('?')), name + ': an empty box in place of a letter');
      pages[name] = (bytes.match(/\/Type\s*\/Page\b/g) || []).length;
    }
    assert.equal(pages['clear.pdf'], 1);
    assert.ok(pages['after.pdf'] > 1);
    assert.ok(pages['sample.pdf'] > 1 && pages['long.pdf'] > pages['sample.pdf']);
    // After updates: a drive that may be failing is the first step, never a limit, and each item keeps its own mark.
    const { lines, drawing } = text['after.pdf'];
    const from = (heading, n) => lines.slice(lines.indexOf(heading) + 1).slice(0, n);
    assert.deepEqual([from('What improved', 2), from('Work completed', 2)], [['Good', 'Fixed'], ['Note', 'Done on the Updates page']], 'the words of the Mac app');
    assert.equal(from('What can still improve', 1)[0], 'To fix');
    assert.deepEqual(from('Next steps', 9), ['To fix', '1. Drive may be failing', 'Back up your files now.', 'To fix', '2. System no longer gets security fixes', 'To fix', '3. Web browsers can no longer be updated', 'Review', '4. Weak Wi-Fi']);
    assert.deepEqual(from('Hardware and support limits', 6), ['To fix', 'Battery is worn', 'Review', 'Slow drive', 'Note', 'Windows 11 is not supported on this computer']);
    assert.match(from('Windows 11 is not supported on this computer', 1)[0], /^[A-Z]/, 'why, as a sentence');
    // Letters PDFsharp cannot write (Chinese, Arabic, emoji) are drawn as shapes; a control character is a space.
    // Accents stored apart from their letters are put together: a search and a screen reader find the name.
    assert.deepEqual(from('Programs to review', 12).filter((l) => l !== 'Review' && l !== 'Check that you want it.'), ['WeChat', 'One two Caf\u00e9', 'Ti\u1ebfng Vi\u1ec7t', 'Half letter']);
    assert.ok((drawing.match(/ l\r?\n/g) || []).length > 200, 'the shapes');
    // An optional step, apart from what needs attention; a heading that says it all, once; what changed; whose score it is.
    assert.deepEqual(from('Optional steps that do not affect your score', 3), ['Optional', 'Disk encryption (BitLocker)', 'Off']);
    const report = text['sample.pdf'].lines, at = (l) => report.slice(report.indexOf(l) + 1);
    assert.deepEqual(at('What to do first').slice(0, 3), ['To fix', '1. No backup found', 'A copy of the files kept somewhere else, in case the computer breaks or is lost.']);
    assert.deepEqual(at(report.find((l) => /^Changes since /.test(l))).slice(0, 6), ['Note', 'Fixed', 'Firewall', 'Note', 'Improved', 'Low on disk space']);
    assert.ok(report.includes('The score is Guard & Guide\'s own. A result marked "Not known" could not be verified.'), show(report));
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});
