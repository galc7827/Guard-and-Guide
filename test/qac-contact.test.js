'use strict';
// "Need a hand?" (docs/DESIGN.md): someone to ask for help, a name and an email address that a person
// adds in Settings and the sidebar shows as plain text. It stays on that computer: nothing ships with
// one, no installer or report reads it, and uninstalling deletes it. Both apps clean and check what is
// typed in exactly the same way (the real code of each, run here on its own system).
// The same file has the words both apps share at the foot of Settings and in About.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const read = (f) => fs.readFileSync(path.join(ROOT, f), 'utf8').replace(/\r\n/g, '\n');
const DESIGN = read('docs/DESIGN.md');
const flat = DESIGN.replace(/\s*\n\s*/g, ' ');
const winOnly = process.platform !== 'win32' && 'Windows only';
const macOnly = process.platform !== 'darwin' && 'needs a Mac (clang)';
const tmpDir = (n) => fs.mkdtempSync(path.join(os.tmpdir(), n));
const between = (s, from, to) => { const i = s.indexOf(from), j = s.indexOf(to, i + from.length); assert.ok(i >= 0 && j > i, from); return s.slice(i, j); };

// Every source file of both apps and their installers (not the built programs).
function sources() {
  const out = [];
  const walk = (d) => {
    for (const e of fs.readdirSync(path.join(ROOT, d), { withFileTypes: true })) {
      const p = d + '/' + e.name;
      if (e.isDirectory()) { if (e.name !== 'bin' && !e.name.endsWith('.app')) walk(p); }
      else if (/\.(ps1|m|h|sh|js|cs|json|plist)$/i.test(e.name)) out.push(p);
    }
  };
  for (const d of ['apps/windows', 'apps/mac/src', 'apps/mac', 'apps/install', 'apps/core', 'apps/shared', 'tools/qac-build', 'tools/qac-installer', 'tools/qac-launcher']) {
    if (fs.existsSync(path.join(ROOT, d))) walk(d);
  }
  return [...new Set(out)];
}
const noComments = (f, s) => (/\.ps1$|\.sh$/.test(f) ? s.replace(/<!--[\s\S]*?-->/g, '').replace(/^\s*#.*$/gm, '') : s.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:"'])\/\/.*$/gm, '$1'));

// ------------------------------------------------------------------ the words

const WORDS = ['Who to ask for help', 'Add someone you trust to help with this computer. Their name and email address then show at the bottom of the sidebar.',
  'Name', 'Email address', 'Save', 'Remove', 'Saved. It now shows in the sidebar.', 'Removed. The sidebar no longer shows anyone to ask.', 'Enter both a name and an email address.',
  'That does not look like an email address. It should look like name@example.com.', 'It could not be saved. Please try again.', 'It could not be removed. Please try again.'];

test('Need a hand?: docs/DESIGN.md gives its words, and both apps say exactly them', () => {
  const win = read('apps/windows/QacWindow.xaml.ps1') + read('apps/windows/QacApp.ps1');
  const mac = read('apps/mac/src/QacContact.m');
  for (const w of WORDS) {
    assert.ok(flat.includes('"' + w + '"'), 'DESIGN.md says: ' + w);
    assert.ok(win.includes('"' + w + '"') || win.includes("'" + w + "'"), 'Windows says: ' + w);
    assert.ok(mac.includes('@"' + w.replace('this computer', 'this Mac') + '"'), 'the Mac says: ' + w);
  }
  // Where it is kept: on Windows the data folder is shared by all accounts, on the Mac each has its own.
  const kept = { Windows: 'Kept only on this computer, where everyone who uses it can see it. It is never added to the installer or to a saved report.', 'the Mac': 'Kept only on this Mac. It is never added to the installer or to a saved report.' };
  for (const [n, s] of [['Windows', win], ['the Mac', mac]]) {
    assert.ok(s.includes('NEED A HAND?') && s.includes('Need a hand? '), n + ': the card and the small sign');
    assert.ok(flat.includes('"' + kept[n] + '"') && s.includes('"' + kept[n] + '"'), n + ' and DESIGN.md say: ' + kept[n]);
  }
});

test('Need a hand?: Settings has it after "Save a report" and before Privacy, in both apps', () => {
  const xaml = read('apps/windows/QacWindow.xaml.ps1');
  const at = (t) => { const i = xaml.indexOf('Text="' + t + '"'); assert.ok(i > 0, t); return i; };
  assert.ok(at('Save a report') < at('Who to ask for help') && at('Who to ask for help') < at('Privacy'));
  const mac = between(read('apps/mac/src/QacPages.m'), '- (void)buildSettings {', '// ------------------------------------------------------------------ Checking');
  assert.ok(mac.indexOf('@"Save a report"') < mac.indexOf('[self buildContactSettings:y]') && mac.indexOf('[self buildContactSettings:y]') < mac.indexOf('@"Privacy"'));
});

// ------------------------------------------------------------------ it stays on that computer

test('Need a hand?: only the app itself reads or writes contact.json; the uninstallers delete it, and nothing else names it', () => {
  const may = { 'apps/windows/QacCommon.ps1': 1, 'apps/mac/src/QacContact.m': 1, 'apps/install/QacInstallCommon.ps1': 1, 'apps/install/uninstall-qac-mac.sh': 1 };
  const seen = [];
  for (const f of sources()) if (/contact\.json/.test(noComments(f, read(f)))) { assert.ok(may[f], f + ' names contact.json'); seen.push(f); }
  assert.deepEqual(seen.sort(), Object.keys(may).sort());
  // The installers: once each, where the uninstaller deletes it even when the past checks are kept.
  assert.match(read('apps/install/QacInstallCommon.ps1'), /\} elseif \(\$KeepChecks\) \{\n\s+foreach \(\$n in 'settings\.json', 'lessons-progress\.json', 'contact\.json'\) \{ Remove-QacTree \(Join-Path \$p\.Data \$n\) \}/);
  assert.equal(read('apps/install/QacInstallCommon.ps1').split('contact.json').length, 2);
  assert.match(read('apps/install/uninstall-qac-mac.sh'), /if \[ "\$KEEP" = "yes" \]; then\n\s+rm -f "\$D\/settings\.json" "\$D\/lessons-progress\.json" "\$D\/contact\.json"/);
  // No contact file is kept with the sources (so none can be packed into an installer).
  const git = spawnSync('git', ['ls-files'], { cwd: ROOT, encoding: 'utf8' });
  if (git.status === 0) assert.deepEqual(git.stdout.split('\n').filter((f) => /(^|\/)contact\.json$/i.test(f)), []);
});

test('Need a hand?: reports, checks and logs never have the contact', () => {
  const winUi = { 'apps/windows/QacApp.ps1': 1, 'apps/windows/QacCommon.ps1': 1, 'apps/windows/QacWindow.xaml.ps1': 1 };
  const macUi = { 'apps/mac/src/QacContact.m': 1, 'apps/mac/src/Qac.h': 1, 'apps/mac/src/QacMain.m': 1, 'apps/mac/src/QacPages.m': 1 };
  for (const f of sources()) {
    if (winUi[f] || macUi[f]) continue;
    assert.doesNotMatch(noComments(f, read(f)), /QacContact|contactInfo|ContactFile|ContactName|ContactEmail/, f + ' uses the contact');
  }
  // Windows: the saved report, the pages and the update log are made in files that never see it; in
  // QacApp.ps1 only its own functions read it.
  const app = read('apps/windows/QacApp.ps1');
  const readers = [...app.matchAll(/Read-QacContact|Save-QacContact |Remove-QacContact /g)].map((m) => app.slice(0, m.index).match(/^function ([\w-]+)[^\n]*\{$/gm).pop().match(/function ([\w-]+)/)[1]);
  assert.deepEqual([...new Set(readers)].sort(), ['Remove-QacContactChoice', 'Save-QacContactChoice', 'Update-QacContactBoxes', 'Update-QacContactCard']);
  // Mac: the report is made in QacModel.m and QacPages.m; the latter only asks for the Settings card.
  assert.deepEqual((noComments('x.m', read('apps/mac/src/QacPages.m')).match(/\[self [a-zA-Z]*[cC]ontact[^\]]*\]/g) || []), ['[self buildContactSettings:y]']);
});

test('Need a hand?: plain text, never a link', () => {
  const app = read('apps/windows/QacApp.ps1'), mac = read('apps/mac/src/QacContact.m');
  const win = between(app, '# ------------------------------------------------------------ need a hand --', '# The sidebar in a smaller window') + between(read('apps/windows/QacCommon.ps1'), '# --------------------------------------------------------- need a hand --', '# ------------------------------------------------------- checks and runs --');
  for (const [n, s] of [['Windows', win], ['the Mac', mac]]) assert.doesNotMatch(s.replace(/never (as )?a link/g, ''), /mailto|Hyperlink|NSLinkAttributeName|openURL|NSDataDetector|Start-Process|explorer/i, n);
  assert.match(mac, /t\.selectable = NO; t\.allowsEditingTextAttributes = NO;/);
});

test('"QAC helper.json" (kept by versions before 2.6.3) is named only by the installers and uninstallers, to delete it', () => {
  assert.ok(flat.includes('Installing over an older version still deletes the `QAC helper.json`'));
  for (const f of sources()) if (/QAC helper\.json/.test(read(f))) assert.match(f, /^apps\/install\//, f + ' names the old helper file: only the installers may, to delete it');
});

// ------------------------------------------------------------------ what may be kept: the same on both

const X = (n) => 'x'.repeat(n);
const at = (a, b) => a + '@' + b;
const NAMES = [
  ['Pat Smith', 'Pat Smith'],
  ['  Pat \t  Smith\r\n', 'Pat Smith'],
  ['Pat\nSmith', 'Pat Smith'],
  ['Pat\u0007 Sm\u202eith\u200b\ufeff', 'Pat Smith'],                  // a control character, a right-to-left override, invisible ones
  ['Pat\u{e0041} Smith', 'Pat Smith'],                                 // an invisible "tag" letter beyond the first plane
  ['Pat\u00a0\u2003Smith', 'Pat Smith'],
  ['Zo\u00eb \u00c9xample', 'Zo\u00eb \u00c9xample'],
  ['Sam "IT" O\'Brien \\ <b>', 'Sam "IT" O\'Brien \\ <b>'],
  ['\u0001\u200b \t', ''],
  ['', ''],
  [X(70), X(60)],
  [X(59) + '\u{1F600}yz', X(59)],                                      // never cut inside a character
  [X(59) + 'e\u0301zz', X(59)],
  [X(59) + ' yz', X(59)],
];
const EMAILS = [
  ['pat@example.com', true], ['Pat.Smith+pc@example.org', true], ["o'brien_x-1@example.com", true], [at('a', 'b.co'), true], [at('pat', 'mail.example.com'), true],
  ['zo\u00eb@b\u00fccher.example', true], [at(X(64), 'example.com'), true], [at(X(64), X(63) + '.' + X(63) + '.' + X(61)), true],
  ['', false], ['pat', false], ['555-0100', false], [at('pat', ''), false], ['@example.com', false], [at('pat', 'example'), false], [at('pat', 'example.'), false], [at('pat', '.com'), false],
  [at('pat@', 'example.com'), false], ['pat @example.com', false], [at('pat', ' example.com'), false], [at('pat', 'example..com'), false], ['Pat <pat@example.com>', false],
  ['mailto:pat@example.com', false], ['pat@example.com, sam@example.com', false], [at('pat', 'exa_mple.com'), false], ['pat@example.com\n', false], ['(pat)@example.com', false],
  [at(X(65), 'example.com'), false], [at(X(64), X(63) + '.' + X(63) + '.' + X(62)), false],
];

test('Need a hand? on Windows: what is typed is cleaned and checked (the real functions)', { skip: winOnly, timeout: 120000 }, () => {
  const dir = tmpDir('qac-contact-');
  try {
    fs.writeFileSync(path.join(dir, 'in.json'), JSON.stringify({ names: NAMES.map((x) => x[0]), emails: EMAILS.map((x) => x[0]) }));
    const out = winRun(dir, `$in = Read-QacJsonFile (Join-Path $dir 'in.json')
      Out-Result @{ names = @($in['names'] | ForEach-Object { ConvertTo-QacContactName $_ }); emails = @($in['emails'] | ForEach-Object { Test-QacEmail $_ })
        broken = (ConvertTo-QacPlainLine ('Pat' + [char]0xD83D + ' ' + [char]0xDE00 + 'S' + [char]0xFFFD)) }`);
    NAMES.forEach(([t, want], i) => assert.equal(out.names[i], want, JSON.stringify(t)));
    EMAILS.forEach(([t, want], i) => assert.equal(out.emails[i], want, JSON.stringify(t)));
    assert.equal(out.broken, 'Pat S', 'half characters dropped');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('Need a hand? on the Mac: what is typed is cleaned and checked exactly as on Windows (the real functions, compiled)', { skip: macOnly, timeout: 120000 }, () => {
  const dir = tmpDir('qac-contact-');
  try {
    fs.writeFileSync(path.join(dir, 'in.json'), JSON.stringify({ names: NAMES.map((x) => x[0]), emails: EMAILS.map((x) => x[0]) }));
    const out = macRun(dir, `NSDictionary *in = QParseJSON(QReadFile([dir stringByAppendingPathComponent:@"in.json"]));
      NSMutableArray *names = [NSMutableArray array], *emails = [NSMutableArray array];
      for (NSString *s in in[@"names"]) [names addObject:QContactName(s) ?: @""];
      for (NSString *s in in[@"emails"]) [emails addObject:@(QIsEmail(s))];
      unichar half[] = {'P', 'a', 't', 0xD83D, ' ', 0xDE00, 'S', 0xFFFD};
      result = @{@"names": names, @"emails": emails, @"broken": QPlainLine([NSString stringWithCharacters:half length:8]), @"none": @(QContactName(@1) == nil && QContactName(nil) == nil)};`);
    NAMES.forEach(([t, want], i) => assert.equal(out.names[i], want, JSON.stringify(t)));
    EMAILS.forEach(([t, want], i) => assert.equal(!!out.emails[i], want, JSON.stringify(t)));
    assert.equal(out.broken, 'Pat S', 'half characters dropped');
    assert.ok(out.none);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

// ------------------------------------------------------------------ the file

// Files that are not a contact: nobody is shown.
const NOT = {
  huge: JSON.stringify({ name: 'Pat Smith', email: 'pat@example.com', pad: X(5000) }), number: '{"name":"Pat Smith","email":12345}', list: '["Pat Smith","pat@example.com"]',
  empty: '{"name":"\\u0001","email":"pat@example.com"}', noEmail: '{"name":"Pat Smith"}', badEmail: '{"name":"Pat Smith","email":"555-0100"}', broken: '{"name": "Pat Smith", "email": ', nothing: '',
};

// Runs PowerShell with the app's helpers and its data folder at DIR\\data; the body calls Out-Result.
function winRun(dir, body) {
  const q = (s) => "'" + s.replace(/'/g, "''") + "'";
  fs.mkdirSync(path.join(dir, 'data'), { recursive: true });
  const script = path.join(dir, 'run.ps1');
  fs.writeFileSync(script, `$ErrorActionPreference = 'Stop'
. ${q(path.join(ROOT, 'apps', 'windows', 'QacCommon.ps1'))}
$dir = ${q(dir)}
$P = Get-QacPaths ${q(path.join(ROOT, 'apps', 'windows'))}
function Out-Result($o) { [IO.File]::WriteAllText((Join-Path $dir 'out.json'), (ConvertTo-Json -Depth 6 -Compress -InputObject $o), (New-Object Text.UTF8Encoding($false))) }
${body}
`);
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', timeout: 110000, env: Object.assign({}, process.env, { QAC_DATA_DIR: path.join(dir, 'data') }) });
  assert.equal(r.status, 0, r.stdout + r.stderr);
  return JSON.parse(fs.readFileSync(path.join(dir, 'out.json'), 'utf8'));
}

test('Need a hand? on Windows: Save writes one small file whole, or nothing; Remove deletes it; only a valid file is shown', { skip: winOnly, timeout: 120000 }, () => {
  const dir = tmpDir('qac-contact-');
  try {
    fs.mkdirSync(path.join(dir, 'not'));
    for (const [k, t] of Object.entries(NOT)) fs.writeFileSync(path.join(dir, 'not', k + '.json'), t);
    const out = winRun(dir, `$f = $P.ContactFile; $r = [ordered]@{ file = $f; none = Read-QacContact $P }
      $r.saved = Save-QacContact $P '  Pat   Smith ' ' pat@example.com '; $r.text = [IO.File]::ReadAllText($f); $r.first = [int][IO.File]::ReadAllBytes($f)[0]; $r.read = Read-QacContact $P
      $r.again = Save-QacContact $P ('Zo' + [char]0x00EB + ' "Q" Example') 'zoe@example.org'; $r.readAgain = Read-QacContact $P; $before = [IO.File]::ReadAllText($f)
      $r.refused = @((Save-QacContact $P '' 'x@example.com'), (Save-QacContact $P ([string][char]1) 'x@example.com'), (Save-QacContact $P 'Pat' '  '), (Save-QacContact $P 'Pat' 'pat at example.com'))
      $r.kept = ([IO.File]::ReadAllText($f) -eq $before)
      [IO.File]::SetAttributes($f, 'ReadOnly'); $r.locked = Save-QacContact $P 'Pat' 'pat@example.com'; [IO.File]::SetAttributes($f, 'Normal'); $r.lockedKept = ([IO.File]::ReadAllText($f) -eq $before)
      $r.removed = Remove-QacContact $P; $r.gone = -not (Test-Path -LiteralPath $f); $r.removedNone = Remove-QacContact $P
      $r.not = [ordered]@{}; foreach ($x in Get-ChildItem -LiteralPath (Join-Path $dir 'not')) { Copy-Item -LiteralPath $x.FullName -Destination $f -Force; $r.not[$x.BaseName] = ($null -eq (Read-QacContact $P)) }
      Remove-Item -LiteralPath $f -Force
      [void][IO.Directory]::CreateDirectory($f); $r.folder = @((Save-QacContact $P 'Pat' 'pat@example.com'), (Remove-QacContact $P), ($null -eq (Read-QacContact $P)), [IO.Directory]::Exists($f)); [IO.Directory]::Delete($f)
      $r.left = @(Get-ChildItem -LiteralPath $P.DataDir -Force | ForEach-Object { $_.Name })
      Out-Result $r`);
    assert.equal(out.file, path.join(dir, 'data', 'contact.json'));
    assert.equal(out.none, null);
    assert.equal(out.saved, 'saved');
    assert.equal(out.text, '{"name":"Pat Smith","email":"pat@example.com"}', 'the two cleaned texts and nothing else');
    assert.equal(out.first, 0x7B, 'no byte order mark');
    assert.deepEqual(out.read, { name: 'Pat Smith', email: 'pat@example.com' });
    assert.equal(out.again, 'saved');
    assert.deepEqual(out.readAgain, { name: 'Zo\u00eb "Q" Example', email: 'zoe@example.org' });
    assert.deepEqual(out.refused, ['missing', 'missing', 'missing', 'email']);
    assert.ok(out.kept, 'nothing is written when something is missing or wrong');
    assert.equal(out.locked, 'failed'); assert.ok(out.lockedKept, 'a file that cannot be replaced stays as it was');
    assert.deepEqual([out.removed, out.gone, out.removedNone], ['removed', true, 'removed']);
    for (const k of Object.keys(NOT)) assert.equal(out.not[k], true, k + ': nobody is shown');
    assert.deepEqual(out.folder, ['failed', 'failed', true, true], 'a folder in its place is left alone');
    assert.deepEqual(out.left, [], 'no temporary file is left');
    // A link in its place (making one needs a privilege on Windows: tried when possible).
    const target = path.join(dir, 'elsewhere.json');
    fs.writeFileSync(target, '{"name":"Linked","email":"linked@example.com"}');
    let linked = false;
    try { fs.symlinkSync(target, out.file, 'file'); linked = true; } catch (e) { /* not allowed here */ }
    if (linked) {
      const l = winRun(dir, `Out-Result @{ read = Read-QacContact $P; save = Save-QacContact $P 'Pat' 'pat@example.com'; remove = Remove-QacContact $P }`);
      assert.deepEqual(l, { read: null, save: 'failed', remove: 'removed' }, 'not read or written through; removed itself');
      assert.equal(fs.readFileSync(target, 'utf8'), '{"name":"Linked","email":"linked@example.com"}', 'what it pointed to is untouched');
    }
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

// Compiles the Mac app's own code (its functions for the words, and those for the file in a small
// class) around BODY, runs it with its data folder at DIR/data, and returns what it put in "result".
function macRun(dir, body) {
  const src = read('apps/mac/src/QacContact.m'), model = read('apps/mac/src/QacModel.m');
  const words = between(src, 'static BOOL IsSpace(', "// ------------------------------------------------------------------ Settings' boxes");
  const file = between(model, '- (BOOL)saveDataFile:', '// The websites and extensions the person chose to keep') + between(src, '- (NSString *)contactFile {', '// ------------------------------------------------------------------ the sidebar\n- (QCard *)contactCardView');
  fs.mkdirSync(path.join(dir, 'data'), { recursive: true });
  fs.writeFileSync(path.join(dir, 't.m'), ['#import <Foundation/Foundation.h>', '#include <errno.h>', '#include <fcntl.h>', '#include <stdio.h>', '#include <sys/stat.h>', '#include <unistd.h>',
    between(model, 'NSString *QReadFile(', 'BOOL QWriteFile('), between(model, 'id QParseJSON(', 'NSString *QJSON('), words,
    '@interface T : NSObject', '@property (copy) NSString *dataDir;', '@end', '@implementation T', file, '@end',
    'int main(int argc, char **argv) { @autoreleasepool {', '  NSString *dir = [NSString stringWithUTF8String:argv[1]]; id result = @{};',
    '  T *t = [T new]; t.dataDir = [dir stringByAppendingPathComponent:@"data"]; NSString *f = [t contactFile];', body,
    '  [[NSJSONSerialization dataWithJSONObject:result options:0 error:nil] writeToFile:[dir stringByAppendingPathComponent:@"out.json"] atomically:NO];', '} return 0; }'].join('\n'));
  const cc = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Wno-unused-variable', '-Wno-objc-method-access', '-mmacosx-version-min=10.12', '-Werror=unguarded-availability', '-framework', 'Foundation', '-o', path.join(dir, 't'), path.join(dir, 't.m')], { encoding: 'utf8' });
  assert.equal(cc.status, 0, cc.stderr);
  const r = spawnSync(path.join(dir, 't'), [dir], { encoding: 'utf8', timeout: 60000 });
  assert.equal(r.status, 0, r.stderr);
  return JSON.parse(fs.readFileSync(path.join(dir, 'out.json'), 'utf8'));
}

test('Need a hand? on the Mac: Save writes one small file whole, for this user only, or nothing; Remove deletes it; only a valid file is shown', { skip: macOnly, timeout: 120000 }, () => {
  const dir = tmpDir('qac-contact-');
  try {
    fs.mkdirSync(path.join(dir, 'not'));
    for (const [k, s] of Object.entries(NOT)) fs.writeFileSync(path.join(dir, 'not', k + '.json'), s);
    const out = macRun(dir, `NSMutableDictionary *r = [NSMutableDictionary dictionary]; NSFileManager *fm = [NSFileManager defaultManager]; struct stat st;
      r[@"none"] = @([t readContact] == nil);
      r[@"saved"] = [t saveContact:@"  Pat   Smith " email:@" pat@example.com "]; r[@"text"] = QReadFile(f); r[@"read"] = [t readContact];
      lstat(f.fileSystemRepresentation, &st); r[@"mode"] = @(st.st_mode & 0777);
      r[@"again"] = [t saveContact:@"Zo\\u00eb \\"Q\\" Example" email:@"zoe@example.org"]; r[@"readAgain"] = [t readContact]; NSString *before = QReadFile(f);
      r[@"refused"] = @[[t saveContact:@"" email:@"x@example.com"], [t saveContact:@"\\u200b" email:@"x@example.com"], [t saveContact:@"Pat" email:@"  "], [t saveContact:@"Pat" email:nil], [t saveContact:@"Pat" email:@"pat at example.com"]];
      r[@"kept"] = @([QReadFile(f) isEqualToString:before]);
      chmod(t.dataDir.fileSystemRepresentation, 0500); r[@"locked"] = [t saveContact:@"Pat" email:@"pat@example.com"]; chmod(t.dataDir.fileSystemRepresentation, 0700); r[@"lockedKept"] = @([QReadFile(f) isEqualToString:before]);
      r[@"removed"] = @[@([t removeContact]), @(![fm fileExistsAtPath:f]), @([t removeContact])];
      NSMutableDictionary *not = [NSMutableDictionary dictionary]; NSString *nd = [dir stringByAppendingPathComponent:@"not"];
      for (NSString *n in [fm contentsOfDirectoryAtPath:nd error:nil]) { [fm removeItemAtPath:f error:nil]; [fm copyItemAtPath:[nd stringByAppendingPathComponent:n] toPath:f error:nil]; not[n.stringByDeletingPathExtension] = @([t readContact] == nil); }
      r[@"not"] = not; [fm removeItemAtPath:f error:nil];
      mkdir(f.fileSystemRepresentation, 0700); BOOL isDir = NO; NSString *fs1 = [t saveContact:@"Pat" email:@"pat@example.com"]; BOOL fr = [t removeContact]; [fm fileExistsAtPath:f isDirectory:&isDir];
      r[@"folder"] = @[fs1, @(fr), @([t readContact] == nil), @(isDir)]; rmdir(f.fileSystemRepresentation);
      NSString *other = [dir stringByAppendingPathComponent:@"elsewhere.json"]; [@"{\\"name\\":\\"Linked\\",\\"email\\":\\"linked@example.com\\"}" writeToFile:other atomically:NO encoding:NSUTF8StringEncoding error:nil];
      symlink(other.fileSystemRepresentation, f.fileSystemRepresentation);
      r[@"link"] = @[@([t readContact] == nil), [t saveContact:@"Pat" email:@"pat@example.com"], @([t removeContact]), QReadFile(other)];
      r[@"left"] = [fm contentsOfDirectoryAtPath:t.dataDir error:nil]; result = r;`);
    // (Objective-C writes some yes-or-no answers as 1 and 0)
    const yn = (a) => a.map((x) => (typeof x === 'string' ? x : !!x));
    assert.ok(out.none);
    assert.equal(out.saved, 'saved');
    assert.deepEqual(JSON.parse(out.text), { name: 'Pat Smith', email: 'pat@example.com' }, 'the two cleaned texts and nothing else');
    assert.equal(out.mode, 0o600);
    assert.deepEqual(out.read, { name: 'Pat Smith', email: 'pat@example.com' });
    assert.equal(out.again, 'saved');
    assert.deepEqual(out.readAgain, { name: 'Zo\u00eb "Q" Example', email: 'zoe@example.org' });
    assert.deepEqual(out.refused, ['missing', 'missing', 'missing', 'missing', 'email']);
    assert.ok(out.kept, 'nothing is written when something is missing or wrong');
    assert.equal(out.locked, 'failed'); assert.ok(out.lockedKept, 'what was there stays');
    assert.deepEqual(yn(out.removed), [true, true, true]);
    for (const k of Object.keys(NOT)) assert.ok(out.not[k], k + ': nobody is shown');
    assert.deepEqual(yn(out.folder), ['failed', false, true, true], 'a folder in its place is left alone');
    assert.deepEqual(yn(out.link), [true, 'failed', true, '{"name":"Linked","email":"linked@example.com"}'], 'a link: not read or written through; removed itself, never what it points to');
    assert.deepEqual(out.left, [], 'no temporary file is left');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

// ------------------------------------------------------------------ the foot of Settings, and About

test('the Settings footer suits anyone who shares the app: it names no street or neighbourhood', () => {
  const win = fs.readFileSync(path.join(ROOT, 'apps/windows/QacWindow.xaml.ps1'), 'utf8');
  const mac = fs.readFileSync(path.join(ROOT, 'apps/mac/src/QacPages.m'), 'utf8');
  assert.ok(win.includes('Text="Made to help keep your computer safe and up to date"'));
  assert.ok(mac.includes('@"Made to help keep your Mac safe and up to date"'));
  for (const [n, s] of [['Windows', win], ['Mac', mac]]) {
    const shown = s.replace(/<!--[\s\S]*?-->/g, '').replace(/\/\/.*$/gm, '');
    assert.doesNotMatch(shown, /\b(Circle|Crescent|Street|Avenue|Road|Boulevard|Court)\b|neighbou?rs?\b/, n + ' shows a street name');
  }
});

// About (docs/DESIGN.md): a button at the end of Settings' footer, the same words in both apps, and
// no email, phone or web address in it.
const ABOUT = {
  Windows: { files: ['apps/windows/QacWindow.xaml.ps1', 'apps/windows/QacApp.ps1', 'apps/windows/QacPages.ps1'], words: ['Guard & Guide for Windows', 'Checks this computer, helps keep it up to date, and teaches how to stay safe online.', 'Your checks stay on this computer. They are never sent anywhere.', 'It has no ads and nothing to buy. No one from Guard & Guide will ever call you.', 'It works with the protection this computer already has. It is not an antivirus, and it is not made by Microsoft.', 'Free to use and share, under the MIT License.', 'Made by ColinG', 'Craft and Logic Studio'] },
  Mac: { files: ['apps/mac/src/QacPages.m', 'apps/mac/src/QacMain.m'], words: ['Guard & Guide for Mac', 'Checks this Mac, helps keep it up to date, and teaches how to stay safe online.', 'Your checks stay on this Mac. They are never sent anywhere.', 'It has no ads and nothing to buy. No one from Guard & Guide will ever call you.', 'It works with the protection this Mac already has. It is not an antivirus, and it is not made by Apple.', 'Free to use and share, under the MIT License.', 'Made by ColinG', 'Craft and Logic Studio'] },
};
test('About: docs/DESIGN.md gives its words', () => {
  assert.ok(flat.includes('**About.**'));
  for (const a of Object.values(ABOUT)) for (const w of a.words) assert.ok(flat.includes('"' + w + '"'), 'DESIGN.md says: ' + w);
});
// The sidebar's line, Settings > Privacy and "How the score works": the words of docs/DESIGN.md.
test('Windows: the sidebar line, Privacy and "How the score works" say the words of docs/DESIGN.md', () => {
  const xaml = read('apps/windows/QacWindow.xaml.ps1').replace(/&amp;/g, '&');
  assert.ok(flat.includes('"Helps keep this PC (or Mac) up to date and teaches you to stay safe online"'));
  assert.ok(xaml.includes('Text="Helps keep this PC up to date and teaches you to stay safe online"'));
  // Who made it, just below the name, and the line on what it does under both.
  const brand = between(xaml, '<Grid x:Name="BrandRow"', '<ScrollViewer x:Name="NavScroll"');
  assert.deepEqual([...brand.matchAll(/Text="([^"]+)"/g)].map((m) => m[1]), ['Guard & Guide', 'by ColinG', 'Helps keep this PC up to date and teaches you to stay safe online']);
  // The last two lines of the sidebar: the studio, then the version.
  assert.ok(flat.includes('("2026 Craft and Logic Studio") and under it the version'));
  assert.match(xaml, /<TextBlock x:Name="RailStudio" Text="Craft and Logic Studio"[^>]*>\s*<TextBlock x:Name="RailVersion"/);
  const privacy = [...between(DESIGN, 'Privacy\'s words, exact (on Windows):', 'On the Mac:').matchAll(/^\s+- "(.+)"$/gm)].map((m) => m[1]);
  assert.equal(privacy.length, 3);
  const card = between(xaml, 'Text="Privacy"', 'Text="Uninstall"');
  assert.deepEqual([...card.matchAll(/Text="([^"]+)"/g)].map((m) => m[1]).slice(1), privacy, 'the three paragraphs, and nothing else');
  const score = [...between(DESIGN, 'Under the grade, the small text button "How the score works"', '**The app icon').matchAll(/^- "(.+)"$/gm)].map((m) => m[1]);
  assert.equal(score.length, 3);
  const pages = between(read('apps/windows/QacPages.ps1'), '$script:QacScoreWords = @(', 'function Add-QacHero').replace(/''/g, "'");
  for (const w of score) assert.ok(pages.includes("'" + w + "'"), 'the app says: ' + w);
});
test('Mac: the top of the sidebar says who made it just below the name, then the line of docs/DESIGN.md', () => {
  assert.ok(flat.includes('and just below it "by ColinG"'));
  const main = read('apps/mac/src/QacMain.m');
  assert.ok(main.includes('static NSString *const kName = @"Guard & Guide";'));
  const brand = between(main, '- (void)makeRail:(CGFloat)h {', '  self.railTraining = nil;');
  assert.deepEqual([...brand.matchAll(/QLine\(rail, (?:(kName)|@"([^"]+)")|initWithString:@"([^"]+)"/g)].map((m) => m[1] || m[2] || m[3]),
    ['kName', 'by ColinG', 'Helps keep this Mac up to date and teaches you to stay safe online']);
});
for (const [name, a] of Object.entries(ABOUT)) {
  test(name + ': About says the words of docs/DESIGN.md, with a Close button', () => {
    const text = a.files.filter((f) => fs.existsSync(path.join(ROOT, f))).map((f) => fs.readFileSync(path.join(ROOT, f), 'utf8')).join('\n').replace(/&amp;/g, '&');
    for (const w of a.words.slice(1)) assert.ok(text.includes(w), name + ' is missing: ' + w);
    assert.match(text, /About/);
    assert.match(text, /Close/);
  });
}
