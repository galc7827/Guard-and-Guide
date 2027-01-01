'use strict';
/*
 * Guard & Guide for Mac (apps/mac/): the native app (Objective-C, AppKit, no web pages) that holds the
 * check, the updates, the report and the history in one window. What can be proved off a Mac is
 * proved here: the plain-text rules for the files, that the sources are native (no web view) and
 * use the files and messages the scripts do, that the prebuilt app in apps/mac/bin is the one
 * these sources and the shared files make (a record of their hashes), and the scripts the app runs
 * (qac-check.sh, qac-update.sh with update-mac.sh in its embedded mode, reminder.sh, the data and
 * state files), under bash with a fake Mac, as test/update-mac.test.js does. On a Mac the app is
 * also built and checked. How the window looks and behaves is checked by hand on a real Mac.
 * On Windows this needs Git Bash.
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn, spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const MAC = path.join(ROOT, 'apps', 'mac');

function findBash() {
  if (process.platform !== 'win32') return '/bin/bash';
  const cands = [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Programs')]
    .filter(Boolean).map((d) => path.join(d, 'Git', 'bin', 'bash.exe'));
  return cands.find((p) => fs.existsSync(p)) || null;
}
const bashPath = findBash();
const skip = !bashPath && 'bash not found';
const posix = (p) => (process.platform === 'win32' ? p.replace(/\\/g, '/').replace(/^([A-Za-z]):/, (m, d) => '/' + d.toLowerCase()) : p);
function write(file, text, mode) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text.replace(/\r\n/g, '\n'), mode ? { mode } : undefined);
}
const read = (p) => fs.readFileSync(p, 'utf8');
const lines = (file) => (fs.existsSync(file) ? read(file).split('\n').filter(Boolean) : []);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function waitFor(fn, ms, what) {
  const end = Date.now() + (ms || 30000);
  for (;;) {
    const v = fn();
    if (v) return v;
    if (Date.now() > end) throw new Error('timed out waiting for ' + what);
    await sleep(100);
  }
}

const SCRIPTS = ['build-app.sh', 'qac-check.sh', 'qac-protect.sh', 'qac-update.sh', 'reminder.sh', 'sign-release.sh'];
const SRC = path.join(MAC, 'src');
const SOURCES = fs.readdirSync(SRC).filter((f) => /\.(m|h)$/.test(f)).sort();
const sha = (buf) => require('crypto').createHash('sha256').update(buf).digest('hex');
const lf = (p) => Buffer.from(fs.readFileSync(p).toString('latin1').replace(/\r\n/g, '\n'), 'latin1');

// ------------------------------------------------------------------ the files

test('apps/mac: scripts and sources are plain ASCII with LF line ends and no tabs', () => {
  for (const f of SCRIPTS) {
    const text = read(path.join(MAC, f));
    assert.match(text, /^[\x0a\x20-\x7e]*$/, f + ': plain ASCII, LF only, no tabs');
    assert.ok(text.startsWith('#!/bin/bash\n'), f);
  }
  assert.ok(SOURCES.length >= 5, 'the sources are there');
  for (const f of SOURCES) assert.match(read(path.join(SRC, f)), /^[\x0a\x20-\x7e]*$/, f + ': plain ASCII, LF only, no tabs');
});

test('apps/mac: the app is native (no web view), draws the shared report model and runs only its own scripts', () => {
  const all = SOURCES.map((f) => read(path.join(SRC, f))).join('\n');
  assert.ok(!/WebKit|WKWebView|WebView|loadHTMLString|UIWebView/.test(all), 'no web view anywhere');
  assert.match(all, /JavaScriptCore/);
  assert.match(all, /QacReportEngine\.reportModel\(/, 'the report is the engine reportModel');
  for (const f of ['app/kb.js', 'app/engine.js', 'app/browserfix.js']) assert.ok(all.includes('"' + f + '"') || all.includes('@"' + f + '"'), f);
  // Scripts, and only those, are what it runs.
  for (const sc of ['qac-check.sh', 'qac-update.sh', 'reminder.sh', 'qac-protect.sh']) assert.ok(all.includes('qac/mac/' + sc), sc);
  assert.ok(!/system\(|popen\(|NSAppleScript|\/usr\/bin\/osascript/.test(all), 'no shell commands built from text');
  assert.ok(!/NSTask[\s\S]{0,40}Terminal/.test(all) && !/com\.apple\.Terminal/.test(all), 'never Terminal');
  // The data folder and its files, and the test settings, are the design's.
  for (const part of ['/checks/', 'scan.json', 'update.json', 'settings.json', 'Library/Application Support/Guard and Guide']) assert.ok(all.includes(part), part);
  for (const v of ['QAC_DATA_DIR', 'QAC_AGENTS_DIR', 'QAC_TEST_SAVE_TO', 'QAC_QUICK', 'QAC_UPDATE_DRY_RUN']) assert.ok(all.includes(v), v);
  // The reminder: only with --reminder, only when it is on, and only when the computer was not
  // checked recently (that day, under 6 days or under 25 days, by how often it is set).
  assert.match(all, /if \(argc >= 2 && strcmp\(argv\[1\], "--reminder"\) == 0\) return \[d remind\];/);
  assert.match(all, /uninstall-qac-mac\.sh/, "Settings runs the installer's uninstaller");
  assert.match(all, /historydetail/, "History opens one check or update");
  assert.ok(all.includes('@"The Mac needed a restart to finish."'), 'an update of the past, as on Windows');
  assert.match(all, /return \[st\[@"reminder"\] boolValue\] && !QRecentCheck\(st\[@"reminderEvery"\], \[self lastCheckDate\], \[NSDate date\]\);/);
  assert.match(all, /isDate:last inSameDayAsDate:at/, 'every day: checked that same day');
  assert.match(all, /days < \(\[every isEqualToString:@"week"\] \? 6 : 25\)/, 'every week 6 days, every month 25');
  // The files the app and update-mac.sh talk through are the same ones on both sides.
  const upd = read(path.join(ROOT, 'apps', 'core', 'collect', 'update-mac.sh'));
  for (const f of ['plan.json', 'stop', 'netcheck', 'progress.jsonl', 'choices.json', 'ready']) assert.ok(upd.includes(f), 'update-mac.sh uses ' + f);
  for (const f of ['plan.json', 'stop', 'netcheck', 'progress.jsonl', 'choices.json', 'skip-', 'quit-', 'wrapper.pid']) assert.ok(all.includes(f), 'the app uses ' + f);
  // "Go on anyway", where the internet cannot be tried (a network with an automatic proxy file), is the word go.
  assert.match(all, /addButtonWithTitle:@"Go on anyway"\];[\s\S]{0,400}\[self writeRun:@"netcheck" text:go \? @"go" : @""\]/);
  assert.match(upd, /\[ "\$word" = "go" \]/);
  // Every kind of line the check and the update send is one the app reads.
  for (const t of ['start', 'step', 'done', 'fatal', 'warn', 'end']) assert.ok(all.includes('@"' + t + '"'), 'check line ' + t);
  for (const t of ['check', 'net', 'tasks', 'task', 'end', 'choices']) assert.ok(all.includes('@"' + t + '"'), 'update line ' + t);
});

// The lowest macOS the part of a Mach-O program for cpu (0x01000007 Intel, 0x0100000c Apple
// Silicon) says it runs on ("10.12"), from its LC_VERSION_MIN_MACOSX or LC_BUILD_VERSION.
function machoMinMacOS(buf, cpu) {
  let at = 0;
  if (buf.readUInt32BE(0) === 0xcafebabe) {
    const n = buf.readUInt32BE(4);
    at = -1;
    for (let i = 0; i < n; i++) if (buf.readUInt32BE(8 + i * 20) === cpu) at = buf.readUInt32BE(8 + i * 20 + 8);
    if (at < 0) return null;
  }
  if (buf.readUInt32LE(at) !== 0xfeedfacf || buf.readUInt32LE(at + 4) !== cpu) return null;
  const ncmds = buf.readUInt32LE(at + 16);
  const ver = (v) => (v >>> 16) + '.' + ((v >>> 8) & 0xff) + ((v & 0xff) ? '.' + (v & 0xff) : '');
  for (let i = 0, p = at + 32; i < ncmds; i++) {
    const cmd = buf.readUInt32LE(p);
    if (cmd === 0x24) return ver(buf.readUInt32LE(p + 8));
    if (cmd === 0x32 && buf.readUInt32LE(p + 8) === 1) return ver(buf.readUInt32LE(p + 12));
    p += buf.readUInt32LE(p + 4);
  }
  return null;
}

test('apps/mac: built for macOS 10.12 and later; a call 10.12 lacks stops the build unless it is inside an @available check', () => {
  const build = read(path.join(MAC, 'build-app.sh'));
  assert.match(build, /-mmacosx-version-min=10\.12 /);
  assert.match(build, /-Werror=unguarded-availability -Werror=unguarded-availability-new /);
  assert.match(build, /<key>LSMinimumSystemVersion<\/key>\s*<string>10\.12<\/string>/);
  // NSTask's launchAndReturnError: is macOS 10.13: programs start through QLaunch, which falls back.
  const all = SOURCES.map((f) => read(path.join(SRC, f))).join('\n');
  const q = all.slice(all.indexOf('BOOL QLaunch(NSTask *t, NSString *exe) {'), all.indexOf('\n}\n', all.indexOf('BOOL QLaunch(NSTask *t, NSString *exe) {')));
  assert.match(q, /if \(@available\(macOS 10\.13, \*\)\) \{[\s\S]*launchAndReturnError:[\s\S]*\}\s*t\.launchPath = exe;\s*@try \{ \[t launch\]; return YES; \}\s*@catch/);
  const rest = all.replace(q, '').replace(/\/\/.*$/gm, '');
  assert.doesNotMatch(rest, /launchAndReturnError|executableURL/, 'every program is started through QLaunch');
});

test('apps/mac/bin: the prebuilt app is the one these sources and the shared files make', () => {
  const rec = read(path.join(MAC, 'bin', 'built.sha256')).trim().split(/\r?\n/).map((l) => l.split(/\s{2}/));
  const want = new Map(rec.map(([h, f]) => [f, h]));
  for (const f of SOURCES) assert.equal(want.get('apps/mac/src/' + f), sha(lf(path.join(SRC, f))), f + ' changed since the app was built (run apps/mac/build-app.sh on a Mac)');
  assert.equal([...want.keys()].filter((f) => f.startsWith('apps/mac/src/')).length, SOURCES.length, 'a source was added or removed since the app was built');
  const exe = 'apps/mac/bin/Guard & Guide.app/Contents/MacOS/Guard and Guide';
  assert.equal(want.get(exe), sha(fs.readFileSync(path.join(ROOT, exe))), 'the program is not the one that was built');
  // What is inside it is the shared files as they are now.
  const res = path.join(MAC, 'bin', 'Guard & Guide.app', 'Contents', 'Resources');
  // [inside the app, in the repository]
  const pairs = [['collect/assess-mac.sh', 'apps/core/collect/assess-mac.sh'], ['collect/update-mac.sh', 'apps/core/collect/update-mac.sh'], ['collect/rules.json', 'apps/core/collect/rules.json'],
    ['collect/mac-update/helper.js', 'apps/core/collect/mac-update/helper.js'], ['collect/mac-update/jxa-check.js', 'apps/core/collect/mac-update/jxa-check.js'],
    ['collect/mac-update/extensions.js', 'apps/core/collect/mac-update/extensions.js'],
    ['qac/shared/lessons.json', 'apps/shared/lessons.json'], ['app/kb.js', 'apps/core/app/kb.js'], ['app/engine.js', 'apps/core/app/engine.js'], ['app/password.js', 'apps/core/app/password.js'], ['app/browserfix.js', 'apps/core/app/browserfix.js'],
    ['qac/mac/qac-check.sh', 'apps/mac/qac-check.sh'], ['qac/mac/qac-update.sh', 'apps/mac/qac-update.sh'], ['qac/mac/qac-protect.sh', 'apps/mac/qac-protect.sh'], ['qac/mac/reminder.sh', 'apps/mac/reminder.sh'], ['LICENSE.txt', 'LICENSE']];
  for (const [inside, src] of pairs) assert.equal(sha(lf(path.join(res, inside))), sha(lf(path.join(ROOT, src))), inside + ' in the app is not the current file (rebuild the app)');
  // ...always with LF line ends, whatever checkout it was built from.
  for (const [inside] of pairs) assert.ok(!fs.readFileSync(path.join(res, inside)).includes(13), inside + ' in the app has CR line ends');
  for (const gone of ['collect/mac-update/window.html', 'collect/mac-update/window.js', 'collect/mac-update/start.html']) assert.ok(!fs.existsSync(path.join(res, gone)), gone + ' is not part of the app');
  const info = read(path.join(MAC, 'bin', 'Guard & Guide.app', 'Contents', 'Info.plist'));
  assert.match(info, /com\.qac\.macupdater/);
  // the name people see, with & written &amp;; the program's own name has no &
  assert.match(info, /<key>CFBundleExecutable<\/key>\s*<string>Guard and Guide<\/string>/);
  assert.match(info, /<key>CFBundleName<\/key>\s*<string>Guard &amp; Guide<\/string>/);
  assert.match(info, /<key>CFBundleDisplayName<\/key>\s*<string>Guard &amp; Guide<\/string>/);
  assert.ok(!/&(?!amp;|lt;|gt;)/.test(info), 'every & in the Info.plist is written &amp;');
  assert.match(info, /<key>LSMinimumSystemVersion<\/key>\s*<string>10\.12<\/string>/);
  // The program itself says the same: its Intel part opens on macOS 10.12 (Sierra).
  assert.equal(machoMinMacOS(fs.readFileSync(path.join(ROOT, exe)), 0x01000007), '10.12', 'the Intel program runs on macOS 10.12');
  assert.ok(fs.existsSync(path.join(res, 'AppIcon.icns')));
  assert.equal(sha(fs.readFileSync(path.join(res, 'AppIcon.icns'))), sha(fs.readFileSync(path.join(ROOT, 'apps', 'brand', 'QAC.icns'))), 'the app has the icon');
});

test('apps/mac: the Updates page draws its own choices and tabs, in the QAC look on every macOS (the system control is blue on 10.13 and older)', () => {
  const upd = read(path.join(SRC, 'QacUpdates.m')), ui = read(path.join(SRC, 'QacUI.m'));
  assert.ok(!/\[NSSegmentedControl alloc\]/.test(upd), 'no system segmented control on the Updates page');
  assert.ok(!/selectedSegmentBezelColor/.test(upd), 'no colour that only macOS 10.14 and newer use');
  assert.equal((upd.match(/\[\[QChoices alloc\]|QMakeChoices\(/g) || []).length, 2, 'the tabs and each app\'s choices');
  assert.match(read(path.join(SRC, 'QacFix.m')), /QMakeChoices\(/, 'the same choices for the websites and extensions of the report');
  const impl = ui.slice(ui.indexOf('@implementation QChoices'), ui.indexOf('@end', ui.indexOf('@implementation QChoices')));
  assert.match(impl, /- \(BOOL\)wantsUpdateLayer \{ return NO; \}/, 'drawRect is always used');
  assert.match(impl, /- \(void\)drawRect:/);
  assert.match(impl, /- \(void\)mouseDown:/, 'a click picks the choice drawn under it');
  assert.match(impl, /kQRule/, 'the grey track of the Windows app');
});

test('apps/mac: Updates offers to install Homebrew only where the check says this Mac can have it, first in the plan', () => {
  const upd = read(path.join(SRC, 'QacUpdates.m'));
  // Not "Not on this Mac": a tool this Mac does not have is left out of the list while looking.
  assert.ok(!/Not on this Mac/.test(upd));
  assert.match(upd, /if \(\[Str\(self\.checksState\[r\[0\]\]\) isEqualToString:@"none"\]\) continue;/);
  assert.match(upd, /@"absent": @\[@"skipped", @"Not installed yet"\]/);
  // The card and the plan follow the helper's canInstall; the install is the first task, as in update-mac.sh.
  assert.match(upd, /- \(BOOL\)brewInstallOn \{ return Truthy\(self\.D\[@"brew"\]\[@"canInstall"\]\) && \[self\.sysOn\[@"brew"\] boolValue\]; \}/);
  assert.match(upd, /if \(Truthy\(D\[@"brew"\]\[@"canInstall"\]\)\) \{/);
  assert.match(upd, /@"installHomebrew": @\(\[self brewInstallOn\]\)/);
  const pt = upd.slice(upd.indexOf('- (NSMutableArray *)planTasks:'), upd.indexOf('// ------------------------------------------------------------------ buttons'));
  assert.ok(pt.indexOf('@"Install Homebrew"') > 0 && pt.indexOf('@"Install Homebrew"') < pt.indexOf('@"Remove "'), 'Install Homebrew comes before every other task');
  // Apps that need Homebrew can be updated only while installing it is on.
  assert.match(upd, /- \(void\)applyBrewChoice \{/);
  assert.match(upd, /\[self applyBrewChoice\]; \[self fillPrograms\];/);
});

test('apps/mac: the Passwords page keeps what is typed to itself (shared/PASSWORD.md)', () => {
  const pw = read(path.join(SRC, 'QacPassword.m'));
  const main = read(path.join(SRC, 'QacMain.m'));
  const code = pw.split('\n').filter((l) => !/^\s*\/\//.test(l)).join('\n');
  // The checker is the shared one, run inside the app; the text goes in as a value, not as script.
  assert.match(pw, /@"app\/password\.js"/);
  assert.match(code, /callWithArguments:@\[text/);
  assert.ok(!/evaluateScript:[^\n]*(text|pwText|stringValue)/.test(code), 'what is typed is never pasted into a script');
  // Nothing typed is logged, saved, put on the clipboard or sent.
  assert.ok(!/NSLog|generalPasteboard|pasteboardWithName|pasteboardWithUniqueName|writeObjects|QWriteFile|writeToFile|writeToURL|NSUserDefaults|NSURLSession|NSURLConnection|printf/.test(code), 'no logging, saving, clipboard or network');
  // Hidden (dots) until Show; while hidden, what was found is named without pieces of it.
  assert.match(code, /NSSecureTextField/);
  assert.match(code, /self\.pwShown \? QStr\(f\[@"shown"\]\) : QStr\(f\[@"hidden"\]\)/);
  // The shown box keeps exactly what is typed: no spelling fixes, substitutions, completion or undo.
  for (const k of ['allowsUndo = NO', 'automaticQuoteSubstitutionEnabled = NO', 'automaticTextReplacementEnabled = NO', 'automaticSpellingCorrectionEnabled = NO', 'continuousSpellCheckingEnabled = NO']) assert.ok(code.includes(k), k);
  assert.match(main, /windowWillReturnFieldEditor[\s\S]{0,120}pwFieldEditor/);
  // ...and what it shows cannot be copied, cut, dragged out or handed to a Service.
  assert.match(code, /\[\[QPwEditor alloc\]/);
  for (const k of ['- (void)copy:(id)s { NSBeep(); }', '- (void)cut:(id)s { NSBeep(); }', 'writeSelectionToPasteboard:(NSPasteboard *)pb types:(NSArray *)types { return NO; }', 'dragSelectionWithEvent:']) assert.ok(code.includes(k), k);
  // Cleared when another page is drawn, and when the window closes or the app quits.
  assert.match(main, /if \(!\[p isEqualToString:@"passwords"\]\) \[self pwClear\]/);
  assert.match(main, /windowShouldClose[\s\S]{0,160}\[self pwClear\]/);
  assert.match(main, /applicationShouldTerminate[\s\S]{0,700}\[self pwClear\]/);
  assert.match(code, /- \(void\)pwClear \{[\s\S]{0,700}self\.pwCtx = nil;[\s\S]{0,80}removeAllActions/);
  // Test commands that carry a password are never written to the control log.
  assert.match(main, /\[s hasPrefix:@"pw"\] \? @"> pw \(not logged\)"/);
  // The box takes at most 64 characters: a huge paste is cut there before it is checked.
  assert.match(code, /#define PW_MAX 64\b/);
  assert.match(code, /- \(void\)pwChanged \{\s*\[self pwCap\];\s*if \(gByExample && gAdded && [^\n]*\) \[self pwSetShown:NO\];\s*else \[self pwRender:YES\];/);
  assert.match(code, /- \(void\)pwCap \{[\s\S]{0,200}if \(t\.length <= PW_MAX\) return;[\s\S]{0,300}substringToIndex:keep/);
  // No right-click menu, Look Up, speech, prediction or Writing Tools for the shown box.
  for (const k of ['- (NSMenu *)menuForEvent:(NSEvent *)e { return nil; }', '- (void)quickLookWithEvent:(NSEvent *)e {}', '- (void)startSpeaking:(id)s { NSBeep(); }', '@"setInlinePredictionType:"', '@"setWritingToolsBehavior:"', 'NoAssist(t);']) assert.ok(code.includes(k), k);
  // An example empties both boxes, and what the page said about them, before it goes in (so no
  // piece of a hidden password is ever shown); no typewriter, no bricks; the examples' note shows.
  assert.match(code, /- \(void\)pwUseExample:[\s\S]{0,400}self\.pwSecure\.stringValue = @"";\s*self\.pwPlain\.stringValue = @"";[\s\S]{0,100}self\.pwLast = nil;\s*\[self pwShowBox:YES\];/);
  assert.ok(!/pwTyping|scheduledTimer|QBrick/.test(code), 'no typewriter, no brick wall');
  assert.match(code, /@"examplesNote"/);
});

test('apps/mac: animations are quick and stop when the Mac asks for reduced motion (and in tests)', () => {
  const ui = read(path.join(SRC, 'QacUI.m'));
  const main = read(path.join(SRC, 'QacMain.m'));
  assert.match(ui, /accessibilityDisplayShouldReduceMotion/);
  assert.match(ui, /BOOL QMotion\(void\)/);
  assert.match(main, /QSetMotion\([^;]*!ctl\.length/, 'off when a test drives the window, unless QAC_MOTION asks');
  // Quick: under half a second, but for the score ring's sweep and the confetti, which hold nothing up.
  const longer = { sweep: 0.8, fall: 1.8 };
  for (const m of ui.matchAll(/ctx\.duration = QDur\(([\d.]+)\)|QTween\([^,]+, @"(\w+)", ([\d.]+)/g)) assert.ok(Number(m[1] || m[3]) <= (longer[m[2]] || 0.5), 'short: ' + m[0]);
});

test('apps/mac: the QAC look (docs/DESIGN.md): a soft grey sidebar over the page, the Mac\'s own typeface, a window that does not come back by itself', () => {
  const h = read(path.join(SRC, 'Qac.h'));
  const ui = read(path.join(SRC, 'QacUI.m'));
  const main = read(path.join(SRC, 'QacMain.m'));
  // the colours of the look
  for (const [k, v] of [['kQGreen', '0x0F766E'], ['kQDeep', '0x115E59'], ['kQPaper', '0xF7F8FA'], ['kQInk', '0x101828'], ['kQRailW', '248']]) assert.match(h, new RegExp(`\\b${k}\\b[^\\n]*${v}`), k);
  // the heading typeface is the Mac's own system font, semibold (no font is downloaded or put in the app)
  assert.match(ui, /NSFont \*QSignFont\(CGFloat size\) \{ return \[NSFont systemFontOfSize:size weight:NSFontWeightSemibold\]; \}/);
  assert.ok(!/DIN/.test(ui.slice(ui.indexOf('NSFont *QSignFont('), ui.indexOf('NSColor *QStatusColor('))), 'no road-sign DIN');
  const files = (d) => fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? files(path.join(d, e.name)) : [e.name]));
  assert.ok(!files(MAC).some((f) => /\.(ttf|otf|ttc|woff2?)$/i.test(f)), 'no font files');
  // the window: content under a clear title bar, the sidebar drawn above the page, not reopened by macOS
  assert.match(main, /NSWindowStyleMaskFullSizeContentView/);
  assert.match(main, /self\.win\.titlebarAppearsTransparent = YES;/);
  assert.match(main, /self\.win\.restorable = NO;/);
  assert.match(main, /\[root addSubview:self\.railView positioned:NSWindowAbove relativeTo:nil\];/, 'the scroll view may draw past its edge: the sidebar stays on top');
  assert.match(ui, /@implementation QRail[\s\S]*?- \(NSView \*\)hitTest:[\s\S]*?return v == self \? nil : v;/, 'the bare sidebar lets the window be dragged');
  // A title in the heading typeface (18 points and up) keeps its lines close wherever it is used,
  // also when a label's words change later (never stringValue on a label, only on the boxes people
  // type in) and when it is drawn by hand.
  assert.match(ui, /static BOOL IsTitleFont\(NSFont \*f\) \{ return f && f\.pointSize >= 18 && \[f isEqual:QSignFont\(f\.pointSize\)\]; \}/);
  assert.match(ui, /void QSignLines\(NSMutableParagraphStyle \*ps, NSFont \*f\) \{\s*if \(!IsTitleFont\(f\)\) return;\s*ps\.lineSpacing = 0;\s*ps\.minimumLineHeight = ps\.maximumLineHeight = ceil\(f\.pointSize \* 1\.2\);/);
  for (const fn of ['NSTextField *QAttrText(', 'NSTextField *QLine(', 'void QSetText(']) assert.match(ui.slice(ui.indexOf(fn), ui.indexOf('\n}\n', ui.indexOf(fn))), /QSignLines\(ps, f\);/, fn);
  const inputs = /^(\[self pwField\]|self\.pwSecure|self\.pwPlain|self\.search|self\.contactNameBox|self\.contactEmailBox|was|now|f)$/;
  for (const f of SOURCES) {
    for (const m of read(path.join(SRC, f)).matchAll(/([\w.\]\[ ]+?)\.stringValue = /g)) assert.match(m[1].trim(), inputs, `${f}: ${m[0]} (use QSetText for a label)`);
  }
  const pw = read(path.join(SRC, 'QacPassword.m'));
  assert.match(pw, /SetWrapped\(reason, why, QF\(15, NO\)/, 'the explanation wraps at the available width');
  assert.doesNotMatch(pw, /QPwSign|Time to guess|crackTitle/, 'no time predictions in the password view');
  // 2-step verification (MFA): its own card from app/password.js, framed in teal, before the examples.
  assert.match(pw, /mfa: QacPasswordCheck\.mfa/);
  const at = pw.indexOf('NSDictionary *mfa = ');
  assert.ok(at > 0 && at < pw.indexOf('// ---- examples,'), 'the card comes before the examples');
  assert.match(pw, /QMakeCard\(col, y, QW, 0xFFFFFF, 0x0F766E\)/);
  for (const k of ['title', 'text', 'points', 'note']) assert.ok(pw.includes('mfa[@"' + k + '"]'), 'shows ' + k);
});

// ------------------------------------------------------------------ reminder.sh

function bash(script, args, env) {
  return spawnSync(bashPath, [script].concat(args), { env: Object.assign({}, process.env, env || {}), encoding: 'utf8', timeout: 60000 });
}

test('reminder.sh: writes the LaunchAgent (10:00 daily, weekly or on day 1 to 28), reports it and removes it; never loads it in tests', { skip }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-rem-'));
  try {
    const env = { QAC_AGENTS_DIR: posix(path.join(dir, 'LaunchAgents')) };
    const plist = path.join(dir, 'LaunchAgents', 'com.qac.macupdater.reminder.plist');
    const sh = posix(path.join(MAC, 'reminder.sh'));
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'off');
    const on = bash(sh, ['on', '/Applications/Guard & Guide.app', '15'], env);
    assert.equal(on.status, 0, on.stderr);
    const text = read(plist);
    assert.match(text, /<key>Label<\/key>\s*<string>com\.qac\.macupdater\.reminder<\/string>/);
    // It runs the app's own program: "open" only brings an app that is open to the front, with no notice. It names the
    // app it belongs to, so that macOS lists it (Login Items) as Guard & Guide.
    const build = read(path.join(MAC, 'build-app.sh'));
    assert.ok(build.includes('EXE="Guard and Guide"') && build.includes('<string>com.qac.macupdater</string>'), 'the program and the id that build-app.sh gives the app');
    assert.match(text, /<key>AssociatedBundleIdentifiers<\/key>\s*<string>com\.qac\.macupdater<\/string>/);
    assert.match(text, /<key>ProgramArguments<\/key>\s*<array>\s*<string>\/Applications\/Guard &amp; Guide\.app\/Contents\/MacOS\/Guard and Guide<\/string>\s*<string>--reminder<\/string>\s*<\/array>/);
    assert.match(text, /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Day<\/key>\s*<integer>15<\/integer>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.match(text, /<key>RunAtLoad<\/key>\s*<false\/>/);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on 15');
    // A day outside the month is brought in; the app path is escaped; changing the day replaces the agent.
    bash(sh, ['on', '/Applications/Pat & Co/Guard & Guide.app', '31'], env);
    assert.match(read(plist), /<integer>28<\/integer>/);
    assert.match(read(plist), /Pat &amp; Co/);
    bash(sh, ['on', '/Applications/Guard & Guide.app', '0'], env);
    assert.match(read(plist), /<integer>1<\/integer>/);
    assert.equal(fs.readdirSync(path.join(dir, 'LaunchAgents')).length, 1);
    // Weekly: launchd's Weekday (1 Monday to 7 Sunday), no Day. Daily: the hour alone.
    bash(sh, ['on', '/Applications/Guard & Guide.app', '15', 'week', '7'], env);
    assert.match(read(plist), /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Weekday<\/key>\s*<integer>7<\/integer>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.doesNotMatch(read(plist), /<key>Day<\/key>/);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on week 7');
    bash(sh, ['on', '/Applications/Guard & Guide.app', '15', 'week', '9'], env);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on week 7', 'a weekday outside 1 to 7 is brought in');
    bash(sh, ['on', '/Applications/Guard & Guide.app', '15', 'day'], env);
    assert.match(read(plist), /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.doesNotMatch(read(plist), /<key>(Day|Weekday)<\/key>/);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on day');
    bash(sh, ['on', '/Applications/Guard & Guide.app', '15', 'yearly'], env);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on 15', 'an unknown choice is monthly');
    assert.equal(bash(sh, ['off'], env).status, 0);
    assert.equal(fs.existsSync(plist), false);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'off');
    assert.equal(bash(sh, ['on'], env).status, 2, 'it needs the app');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('reminder.sh: says so when macOS does not take the reminder (launchctl stood in for, never the real one)', { skip }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-rem2-'));
  try {
    const log = path.join(dir, 'log.txt'), agents = path.join(dir, 'Library', 'LaunchAgents');
    fs.mkdirSync(agents, { recursive: true });
    // A shell function stands in for launchctl: found before any program, so the real one is never asked.
    const stub = `launchctl() { echo "$1" >> "$CK_LOG"; case "$1" in print) [ -f "$HOME/loaded" ] ;; bootstrap|load) [ -z "$CK_REFUSE" ] && : > "$HOME/loaded" ;; bootout|unload) [ -f "$HOME/loaded" ] && rm -f "$HOME/loaded" ;; esac; }; export -f launchctl; bash "$0" "$@"`;
    const run = (args, extra) => {
      fs.rmSync(log, { force: true });
      const env = Object.assign({}, process.env, { HOME: posix(dir), CK_LOG: posix(log), CK_REFUSE: '' }, extra);
      delete env.QAC_AGENTS_DIR;
      const r = spawnSync(bashPath, ['-c', stub, posix(path.join(MAC, 'reminder.sh')), ...args], { encoding: 'utf8', timeout: 60000, env });
      return [r.status, lines(log)];
    };
    const file = path.join(agents, 'com.qac.macupdater.reminder.plist');
    let [code, asked] = run(['on', '/Applications/Guard & Guide.app', '1']);
    assert.deepEqual([code, asked.includes('bootstrap'), asked[asked.length - 1]], [0, true, 'print'], 'taken: loaded, and looked for afterwards');
    [code] = run(['on', '/Applications/Guard & Guide.app', '1'], { CK_REFUSE: '1' });
    assert.equal(code, 1, 'refused (the old one is gone): the app is told');
    assert.ok(fs.existsSync(file), 'the file stays, so that it can be allowed in Login Items');
    [code] = run(['off']);
    assert.deepEqual([code, fs.existsSync(file)], [0, false]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// ------------------------------------------------------------------ qac-check.sh

// A stand-in for assess-mac.sh: the same protocol lines, and the saved check at --scan-file.
const FAKE_ASSESS = `#!/bin/bash
echo "$@" > "$CK_OUT/argv.txt"
SCAN=""
while [ $# -gt 0 ]; do case "$1" in --scan-file) shift; SCAN="$1" ;; esac; shift; done
echo "$QAC_SCRATCH|$SCAN|$QAC_QUICK" > "$CK_OUT/args.txt"
printf '%s\\n' '@@QAC@@{"t":"start","total":3}'
printf '%s\\n' '@@QAC@@{"t":"step","name":"Computer"}'
printf '%s\\n' 'noise that is not protocol'
[ -f "$CK_OUT/slow" ] && { echo $$ > "$CK_OUT/pid"; sleep 30; }
printf '%s\\n' '@@QAC@@{"t":"step","name":"Storage"}'
[ -f "$CK_OUT/fail" ] && { echo "Something broke" >&2; exit 1; }
[ -f "$CK_OUT/nospace" ] && { echo "assess-mac.sh: line 812: /x/y: No space left on device" >&2; exit 1; }
[ -f "$CK_OUT/quiet" ] && exit 0
printf '%s\\n' '@@QAC@@{"t":"step","name":"Saving"}'
echo '{"schema":"checkup/1","phase":"pre","platform":"macos"}' > "$SCAN"
printf '%s\\n' '@@QAC@@{"t":"done","file":"x"}'
`;

function makeCheck() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-check-'));
  const res = path.join(dir, 'res');
  write(path.join(res, 'collect', 'assess-mac.sh'), FAKE_ASSESS, 0o755);
  const out = path.join(dir, 'out');
  fs.mkdirSync(out);
  const runDir = path.join(dir, 'run');
  const data = path.join(dir, 'data');
  const env = Object.assign({}, process.env, { CK_OUT: posix(out) });
  const start = (extraEnv, r) => spawn(bashPath, [posix(path.join(MAC, 'qac-check.sh')), posix(r || res), posix(runDir), posix(data)], { env: Object.assign({}, env, extraEnv || {}), stdio: 'ignore' });
  const progress = () => lines(path.join(runDir, 'progress.jsonl')).map((l) => JSON.parse(l));
  return { dir, out, runDir, data, start, progress, cleanup: () => fs.rmSync(dir, { recursive: true, force: true }) };
}
const exited = (p) => new Promise((r) => (p.exitCode !== null ? r(p.exitCode) : p.on('exit', r)));

test('qac-check.sh: passes the check\'s lines on and saves checks/<stamp>/scan.json, with nothing else left', { skip }, async () => {
  const c = makeCheck();
  try {
    const p = c.start({ QAC_QUICK: '1' });
    assert.equal(await exited(p), 0);
    const got = c.progress();
    assert.deepEqual(got.map((l) => l.t), ['start', 'step', 'step', 'step', 'done', 'saved', 'end']);
    assert.deepEqual(got.filter((l) => l.t === 'step').map((l) => l.name), ['Computer', 'Storage', 'Saving']);
    assert.equal(got.at(-1).error, undefined);
    const stamps = fs.readdirSync(path.join(c.data, 'checks'));
    assert.equal(stamps.length, 1);
    assert.match(stamps[0], /^\d{4}-\d\d-\d\d \d{6}$/);
    assert.equal(got.find((l) => l.t === 'saved').stamp, stamps[0]);
    assert.deepEqual(fs.readdirSync(path.join(c.data, 'checks', stamps[0])), ['scan.json'], 'no temporary file is left');
    assert.equal(JSON.parse(read(path.join(c.data, 'checks', stamps[0], 'scan.json'))).platform, 'macos');
    // The check ran in a scratch folder of its own, saved its file there, and asked for the quick
    // check when told to (and not otherwise).
    const [scratch, scanFile, quick] = read(path.join(c.out, 'args.txt')).trim().split('|');
    assert.ok(scratch.includes('/run/check/') && scanFile.includes('/run/check/'));
    assert.equal(quick, '1');
    assert.equal(read(path.join(c.out, 'argv.txt')).trim(), '--scan-file ' + scanFile + ' --quick');
    assert.equal(fs.existsSync(path.join(c.runDir, 'check')), false, 'the scratch folder is removed');
    // A second check is a second folder.
    const p2 = c.start();
    assert.equal(await exited(p2), 0);
    assert.equal(fs.readdirSync(path.join(c.data, 'checks')).length, 2);
    assert.equal(read(path.join(c.out, 'argv.txt')).trim().endsWith('--quick'), false, 'not quick unless asked');
  } finally {
    c.cleanup();
  }
});

const TRY = 'Try again. If it keeps happening, restart your Mac first.';
test('qac-check.sh: when the check fails nothing is saved and the last line says why, in plain words (the raw line is kept aside)', { skip }, async () => {
  const c = makeCheck();
  try {
    write(path.join(c.out, 'fail'), '');
    assert.equal(await exited(c.start()), 1);
    const got = c.progress();
    const last = got.at(-1);
    assert.equal(last.t, 'end');
    assert.equal(last.error, 'The check stopped before it finished. ' + TRY, 'never the raw error line');
    assert.equal(got.filter((l) => l.t === 'end').length, 1, 'one last line');
    assert.equal(fs.existsSync(path.join(c.data, 'checks')), false);
    assert.equal(read(path.join(c.data, 'last-check-error.txt')).trim(), 'Something broke', 'kept for whoever helps');
    // A full disk says so.
    fs.rmSync(path.join(c.out, 'fail'));
    write(path.join(c.out, 'nospace'), '');
    assert.equal(await exited(c.start()), 1);
    assert.equal(c.progress().at(-1).error, "Your Mac's disk is full. Free some space, then try again.");
    // A check that ends without a word still gets its last line.
    fs.rmSync(path.join(c.out, 'nospace'));
    write(path.join(c.out, 'quiet'), '');
    assert.equal(await exited(c.start()), 1);
    assert.deepEqual(c.progress().at(-1), { t: 'end', error: 'The check stopped before it finished. ' + TRY });
  } finally {
    c.cleanup();
  }
});

test('qac-check.sh: it always ends with a last line the app can show: a missing part, or a disk with no room', { skip }, async () => {
  const c = makeCheck();
  try {
    // the app's own files are not all there
    assert.equal(await exited(c.start({}, path.join(c.dir, 'nothing'))), 2);
    assert.deepEqual(c.progress(), [{ t: 'end', error: 'The check could not start because part of the app is missing. Install Guard & Guide again.' }]);
    // the disk is almost full (df says 50 MB free) when the check stops
    const stub = path.join(c.dir, 'stub');
    write(path.join(stub, 'df'), '#!/bin/bash\necho "Filesystem 1024-blocks Used Available Capacity Mounted on"\necho "/dev/disk1 100000000 99948800 51200 100% /"\n', 0o755);
    write(path.join(c.out, 'quiet'), '');
    const p = spawn(bashPath, ['-c', 'export PATH="' + posix(stub) + ':$PATH"; bash "$@"', 'bash', posix(path.join(MAC, 'qac-check.sh')), posix(path.join(c.dir, 'res')), posix(c.runDir), posix(c.data)],
      { env: Object.assign({}, process.env, { CK_OUT: posix(c.out) }), stdio: 'ignore' });
    assert.equal(await exited(p), 1);
    assert.deepEqual(c.progress().at(-1), { t: 'end', error: "Your Mac's disk is full. Free some space, then try again." });
  } finally {
    c.cleanup();
  }
});

test('qac-check.sh: ended from outside (the app quitting), it still writes its last line', { skip: skip || (process.platform === 'win32' && 'signals do not reach Git Bash from node') }, async () => {
  const c = makeCheck();
  try {
    write(path.join(c.out, 'slow'), '');
    const p = c.start();
    await waitFor(() => c.progress().some((l) => l.t === 'step'), 20000, 'the first step');
    p.kill('SIGTERM');
    await exited(p);
    assert.deepEqual(c.progress().at(-1), { t: 'end', stopped: true });
    assert.equal(fs.existsSync(path.join(c.data, 'checks')), false);
  } finally {
    c.cleanup();
  }
});

test('qac-check.sh: Stop (the stop file) ends the check and keeps nothing', { skip }, async () => {
  const c = makeCheck();
  try {
    write(path.join(c.out, 'slow'), '');
    const p = c.start();
    await waitFor(() => c.progress().some((l) => l.t === 'step'), 20000, 'the first step');
    write(path.join(c.runDir, 'stop'), '');
    assert.equal(await exited(p), 0);
    assert.deepEqual(c.progress().at(-1), { t: 'end', stopped: true });
    assert.equal(fs.existsSync(path.join(c.data, 'checks')), false, 'a stopped check is not kept');
    assert.equal(fs.existsSync(path.join(c.runDir, 'check')), false);
  } finally {
    c.cleanup();
  }
});

// ------------------------------------------------------------------ update-mac.sh --embed and qac-update.sh

const infoPlist = (id, ver) => '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n<key>CFBundleIdentifier</key>\n<string>' + id +
  '</string>\n<key>CFBundleShortVersionString</key>\n<string>' + ver + '</string>\n</dict>\n</plist>\n';
const SCAN = {
  schema: 'checkup/1', phase: 'pre', platform: 'macos', collectedAt: '2026-12-01T10:00:00Z',
  device: { computerName: 'Test Mac', marketingName: 'Mac mini (2024)', modelId: 'Mac16,10' },
  os: { name: 'macOS', version: '26.1' },
  updates: { scanned: true, pending: [{ label: 'macOS Tahoe 26.2-25C56', title: 'macOS Tahoe 26.2', version: '26.2', restart: true }] },
  software: { apps: [
    { name: 'Safari', version: '26.1', bundleId: 'com.apple.Safari', signer: 'Apple', location: null, icon: null },
    { name: 'zoom.us', version: '6.4.0', bundleId: 'us.zoom.xos', signer: 'Developer ID: Zoom', location: null, icon: null }
  ], launchItems: [], plugins: [] }
};

// A fake Mac for update-mac.sh (as test/update-mac.test.js makes one, smaller): the app folders,
// stub macOS tools (JavaScript for Automation is run under node), no Homebrew or Microsoft tools.
function makeUpdateMac() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-upd-'));
  const stub = path.join(dir, 'stub');
  const bin = path.join(dir, 'bin');
  const root = path.join(dir, 'root');
  const res = path.join(dir, 'res');
  const D = posix(stub);
  const S = (name, body) => write(path.join(bin, name), '#!/bin/bash\n' + body + '\n', 0o755);
  for (const f of ['update-mac.sh', 'rules.json']) write(path.join(res, 'collect', f), read(path.join(ROOT, 'apps', 'core', 'collect', f)));
  for (const f of fs.readdirSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update'))) {
    if (['helper.js', 'jxa-check.js', 'extensions.js'].includes(f)) write(path.join(res, 'collect', 'mac-update', f), read(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', f)));
  }
  for (const [rel, [id, ver]] of Object.entries({ 'Applications/Safari.app': ['com.apple.Safari', '26.1'], 'Applications/zoom.us.app': ['us.zoom.xos', '6.4.0'] })) {
    write(path.join(root, rel, 'Contents', 'Info.plist'), infoPlist(id, ver));
    write(path.join(root, rel, 'Contents', 'MacOS', 'app'), 'bin');
  }
  fs.mkdirSync(path.join(root, 'Users', 'pat', '.Trash'), { recursive: true });
  write(path.join(stub, 'su.txt'), 'Software Update Tool\n\nFinding available software\nSoftware Update found the following new or updated software:\n* Label: macOS Tahoe 26.2-25C56\n\tTitle: macOS Tahoe 26.2, Version: 26.2, Size: 3000000KiB, Recommended: YES, Action: restart, \n');
  write(path.join(stub, 'ps.txt'), '/sbin/launchd\n');
  S('osascript', 'if [ "$1" = -l ] && [ "$2" = JavaScript ]; then f="$3"; shift 3; "' + posix(process.execPath) + '" "$f" "$@"; exit $?; fi\nexit 1');
  S('sw_vers', 'case "$1" in -productVersion) echo 26.1 ;; -buildVersion) echo 25B78 ;; *) echo macOS ;; esac');
  S('scutil', 'echo "Test Mac"');
  S('system_profiler', 'exit 0');
  S('ioreg', 'echo \'    "IOPlatformUUID" = "ABCD1234-EF56-7890-ABCD-1234567890AB"\'');
  S('id', 'case "$*" in -u|"-u pat") echo 501 ;; -un) echo pat ;; *) exit 1 ;; esac');
  S('softwareupdate', 'cat "' + D + '/su.txt"');
  S('ps', 'case "$*" in *ppid=*) for d in /proc/[0-9]*; do while read -r k v; do [ "$k" = PPid: ] && { echo "${d#/proc/} $v"; break; }; done 2>/dev/null < "$d/status"; done; exit 0 ;; esac\ncat "' + D + '/ps.txt"');
  S('open', 'echo "$*" >> "' + D + '/open.log"');
  S('curl', 'echo Success');
  S('PlistBuddy', 'k="${2#Print :}"; f="$3"; [ -f "$f" ] || exit 1\nv=$(tr -d "\\n" < "$f" | sed -n "s/.*<key>$k<\\/key>[[:space:]]*<string>\\([^<]*\\)<\\/string>.*/\\1/p")\n[ -n "$v" ] || exit 1\necho "$v"');
  const env = Object.assign({}, process.env, {
    CK_STUB: D, QAC_ROOT: posix(root), QAC_USER: 'pat', QAC_PLISTBUDDY: posix(path.join(bin, 'PlistBuddy')),
    QAC_INDEX_FILE: 'none', QAC_NET_URL: 'http://net.test/check', QAC_OPEN_WAIT: '0', QAC_SU_TIMEOUT: '20', TZ: 'UTC', LC_ALL: 'C'
  });
  const data = path.join(dir, 'data');
  write(path.join(data, 'checks', '2026-12-01 100000', 'scan.json'), JSON.stringify(SCAN));
  const runDir = path.join(dir, 'run');
  const spawnBash = (script, args, extraEnv) => spawn(bashPath, ['-c', 'export PATH="' + posix(bin) + ':$PATH"; bash "$@"', 'bash', posix(script)].concat(args), { env: Object.assign({}, env, extraEnv || {}), stdio: 'ignore' });
  return {
    dir, stub, res, data, runDir, bin,
    // (A new run starts with a folder of its own in the app; here the old files are cleared.)
    wrapper: (args, extraEnv) => { for (const n of ['progress.jsonl', 'choices.json', 'plan.json', 'update.done']) fs.rmSync(path.join(runDir, n), { force: true }); return spawnBash(path.join(MAC, 'qac-update.sh'), [posix(res), posix(runDir), posix(data)].concat(args || []), extraEnv); },
    direct: (args, extraEnv) => spawnBash(path.join(res, 'collect', 'update-mac.sh'), args, extraEnv),
    progress: () => lines(path.join(runDir, 'progress.jsonl')).map((l) => { try { return JSON.parse(l); } catch (e) { return null; } }).filter(Boolean),
    log: (n) => lines(path.join(stub, n + '.log')),
    cleanup: () => fs.rmSync(dir, { recursive: true, force: true })
  };
}

// What the app does for the update page: gives the choices to the page and answers with a plan.
async function choose(mac, plan) {
  await waitFor(() => mac.progress().some((l) => l.t === 'choices'), 60000, 'the choices');
  const choices = JSON.parse(read(path.join(mac.runDir, 'choices.json')));
  assert.ok(Array.isArray(choices.programs));
  write(path.join(mac.runDir, 'plan.json'), JSON.stringify(plan));
  return choices;
}

const PLAN = { programs: [{ name: 'zoom.us', id: 'us.zoom.xos', action: 'ignore', kind: '' }], macosUpdates: true, appStore: false };

test('update-mac.sh --embed: the app sends the plan through STATE files and gets the progress lines', { skip }, async () => {
  const mac = makeUpdateMac();
  try {
    const work = path.join(mac.dir, 'work');
    write(path.join(work, 'scan.json'), JSON.stringify(SCAN));
    fs.mkdirSync(mac.runDir, { recursive: true });
    const p = mac.direct(['--embed', posix(mac.runDir), '--data-dir', posix(work)]);
    const choices = await choose(mac, PLAN);
    assert.equal(choices.label, 'Test Mac');
    assert.deepEqual(choices.programs.map((x) => x.name), ['zoom.us'], 'Apple\'s own apps are not listed');
    assert.equal(await exited(p), 0);
    const got = mac.progress();
    assert.deepEqual(got.filter((l) => l.t === 'tasks').map((l) => l.tasks.map((t) => t.title)), [['Open Software Update in System Settings']]);
    const end = got.at(-1);
    assert.deepEqual([end.t, end.saved, end.dryRun, end.error], ['end', true, false, '']);
    assert.equal(fs.existsSync(path.join(mac.dir, 'tmp-window')), false);
    // What it did is in the data folder's update.json: the macOS step and the ignored program.
    const log = JSON.parse(read(path.join(work, 'update.json')));
    assert.equal(log.version, 1);
    assert.equal(log.runs.length, 1);
    assert.deepEqual(log.runs[0].programs.map((x) => [x.name, x.action]), [['zoom.us', 'ignore']]);
    assert.equal(log.runs[0].steps.length, 1);
    assert.equal(mac.log('open').length, 1, 'Software Update was opened once');
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh --embed: a dry run saves nothing and opens nothing', { skip }, async () => {
  const mac = makeUpdateMac();
  try {
    const work = path.join(mac.dir, 'work');
    write(path.join(work, 'scan.json'), JSON.stringify(SCAN));
    fs.mkdirSync(mac.runDir, { recursive: true });
    const p = mac.direct(['--embed', posix(mac.runDir), '--data-dir', posix(work), '--dry-run']);
    const choices = await choose(mac, PLAN);
    assert.equal(choices.dryRun, true);
    assert.equal(await exited(p), 0);
    const end = mac.progress().at(-1);
    assert.deepEqual([end.t, end.saved, end.dryRun], ['end', false, true]);
    assert.equal(fs.existsSync(path.join(work, 'update.json')), false);
    assert.equal(mac.log('open').length, 0);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh --embed: it stops when the app is gone, before the plan', { skip: skip || (process.platform === 'win32' && 'process numbers differ between Windows and Git Bash') }, async () => {
  const mac = makeUpdateMac();
  try {
    const work = path.join(mac.dir, 'work');
    write(path.join(work, 'scan.json'), JSON.stringify(SCAN));
    fs.mkdirSync(mac.runDir, { recursive: true });
    const app = spawn('sleep', ['300'], { stdio: 'ignore' });
    const p = mac.direct(['--embed', posix(mac.runDir), '--watch-pid', String(app.pid), '--data-dir', posix(work)]);
    await waitFor(() => mac.progress().some((l) => l.t === 'choices'), 60000, 'the choices');
    app.kill();
    assert.equal(await exited(p), 0, 'it exits quietly');
    assert.equal(fs.existsSync(path.join(work, 'update.json')), false);
  } finally {
    mac.cleanup();
  }
});

test('qac-update.sh: works on the latest check\'s copy, then keeps the log in DATA/update.json (and not for a dry run)', { skip }, async () => {
  const mac = makeUpdateMac();
  try {
    const p = mac.wrapper();
    await choose(mac, PLAN);
    assert.equal(await exited(p), 0);
    assert.equal(read(path.join(mac.runDir, 'update.done')).trim(), 'saved');
    const log = JSON.parse(read(path.join(mac.data, 'update.json')));
    assert.deepEqual(log.runs.map((r) => r.programs.map((x) => x.name)), [['zoom.us']]);
    assert.ok(fs.existsSync(path.join(mac.data, 'checks', '2026-12-01 100000', 'scan.json')), 'the check is left as it was');
    assert.deepEqual(fs.readdirSync(path.join(mac.data, 'checks')), ['2026-12-01 100000'], 'nothing else is added to the checks');
    assert.deepEqual(mac.progress().at(-1).saved, true);

    // A second run adds to the same log; programs ignored before are chosen as ignored again.
    const p2 = mac.wrapper();
    const choices = await choose(mac, { programs: [], macosUpdates: true, appStore: false });
    assert.equal(choices.programs.find((x) => x.name === 'zoom.us').action, 'ignore', 'an earlier Ignore is remembered');
    assert.equal(await exited(p2), 0);
    assert.equal(JSON.parse(read(path.join(mac.data, 'update.json'))).runs.length, 2);

    // A dry run changes nothing in the data folder.
    const before = read(path.join(mac.data, 'update.json'));
    const p3 = mac.wrapper(['--dry-run']);
    await choose(mac, PLAN);
    assert.equal(await exited(p3), 0);
    assert.equal(read(path.join(mac.runDir, 'update.done')).trim(), '');
    assert.equal(read(path.join(mac.data, 'update.json')), before);
  } finally {
    mac.cleanup();
  }
});

test('qac-update.sh: it works from the check the app shows, not from one saved while the clock was ahead', { skip }, async () => {
  const mac = makeUpdateMac();
  try {
    write(path.join(mac.data, 'checks', '2098-01-02 030405', 'scan.json'), JSON.stringify(Object.assign({}, SCAN, { software: { apps: [], launchItems: [], plugins: [] } })));
    const p = mac.wrapper(['--dry-run', '--check=2026-12-01 100000']);
    assert.deepEqual((await choose(mac, PLAN)).programs.map((x) => x.name), ['zoom.us']);
    assert.equal(await exited(p), 0);
    // no such check any more: the last one by name
    const p2 = mac.wrapper(['--dry-run', '--check=2026-11-01 100000']);
    assert.deepEqual((await choose(mac, PLAN)).programs, []);
    assert.equal(await exited(p2), 0);
    assert.match(read(path.join(SRC, 'QacMain.m')), /@"--check=%@", \[self checkFolders\]\.lastObject\]/, 'the app says which');
  } finally {
    mac.cleanup();
  }
});

test('qac-update.sh: with no check yet it says so and does nothing', { skip }, async () => {
  const mac = makeUpdateMac();
  try {
    fs.rmSync(path.join(mac.data, 'checks'), { recursive: true, force: true });
    const p = mac.wrapper();
    assert.equal(await exited(p), 1);
    assert.ok(fs.existsSync(path.join(mac.runDir, 'update.done')));
    assert.equal(fs.existsSync(path.join(mac.data, 'update.json')), false);
    assert.deepEqual(mac.progress().at(-1), { t: 'end', saved: false, dryRun: false, error: 'Your Mac has not been checked yet. Choose Check my Mac first.' }, 'the app is told, not left waiting');
  } finally {
    mac.cleanup();
  }
});

test('qac-update.sh: when the update step cannot start, the last line says why in plain words', { skip }, async () => {
  const mac = makeUpdateMac();
  try {
    // A Mac whose JavaScript for Automation does not start (as on old Macs with a mismatched part).
    write(path.join(mac.bin, 'osascript'), '#!/bin/bash\nexit 1\n', 0o755);
    assert.equal(await exited(mac.wrapper()), 1);
    const got = mac.progress();
    assert.deepEqual(got.filter((l) => l.t === 'end'), [{ t: 'end', saved: false, dryRun: false, error: 'The update step cannot run on this Mac: a part of macOS it needs does not start. Update your apps by hand for now.' }]);
    assert.ok(!/JavaScript for Automation|osascript|MobileDevice/.test(JSON.stringify(got)), 'no jargon');
  } finally {
    mac.cleanup();
  }
});

test('qac-update.sh: when update-mac.sh stops without its last line, the app is told the step stopped', { skip }, async () => {
  const mac = makeUpdateMac();
  try {
    write(path.join(mac.res, 'collect', 'update-mac.sh'), '#!/bin/bash\nwhile [ $# -gt 0 ]; do [ "$1" = --embed ] && { shift; E="$1"; }; shift; done\nprintf \'%s\\n\' \'{"t":"check","key":"brew","state":"running"}\' >> "$E/progress.jsonl"\nexit 3\n');
    assert.equal(await exited(mac.wrapper()), 3);
    assert.deepEqual(mac.progress().map((l) => l.t), ['check', 'end']);
    assert.deepEqual(mac.progress().at(-1), { t: 'end', saved: false, lost: true });
    assert.equal(read(path.join(mac.runDir, 'update.done')).trim(), '');
  } finally {
    mac.cleanup();
  }
  // ...and one that ends properly gets no second last line
  const ok = makeUpdateMac();
  try {
    const p = ok.wrapper();
    await choose(ok, PLAN);
    assert.equal(await exited(p), 0);
    assert.equal(ok.progress().filter((l) => l.t === 'end').length, 1);
  } finally {
    ok.cleanup();
  }
});

test('update-mac.sh: "still version X" points to App Management only on macOS 13 and later, where it exists; early stops tell the app', () => {
  const upd = read(path.join(ROOT, 'apps', 'core', 'collect', 'update-mac.sh'));
  const i = upd.indexOf('It is still version $v. If macOS showed a message about App Management');
  assert.ok(i > 0);
  assert.match(upd.slice(i - 80, i), /if \[ "\$OS_MAJOR" -ge 13 \]; then finish_program "\$i" failed 0 "$/);
  assert.ok(upd.slice(i, i + 400).includes('else finish_program "$i" failed 0 "It is still version $v. Open the app and let it update itself, or update it from inside the app."; fi'));
  // In the app (--embed), each way the update step stops early writes its last line itself.
  const early = upd.slice(upd.indexOf('# --------------------------------------------------------------------- setup --'), upd.indexOf('# ------------------------------------------------------------ the choices --'));
  assert.ok((early.match(/stop_early "/g) || []).length >= 6, 'every early stop in the app says why');
  const fn = upd.slice(upd.indexOf('stop_early() {'), upd.indexOf('\n}\n', upd.indexOf('stop_early() {')));
  assert.ok(fn.includes('[ -n "$EMBED" ] && [ -d "$EMBED" ]') && fn.includes('>> "$EMBED/progress.jsonl"') && fn.includes('\\"t\\":\\"end\\"'), fn);
});

// ------------------------------------------------------------------ the app, on a Mac

test('build-app.sh: on a Mac it makes a universal native app for macOS 10.12 or later, with the scripts inside, an icon and a seal', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-build-'));
  try {
    const r = spawnSync('/bin/bash', [path.join(MAC, 'build-app.sh'), dir], { encoding: 'utf8', timeout: 300000 });
    assert.equal(r.status, 0, r.stderr);
    const app = path.join(dir, 'Guard & Guide.app');
    assert.equal(r.stdout.trim(), app);
    const exe = path.join(app, 'Contents', 'MacOS', 'Guard and Guide');
    const archs = spawnSync('/usr/bin/lipo', ['-archs', exe], { encoding: 'utf8' }).stdout.trim().split(/\s+/).sort();
    assert.deepEqual(archs, ['arm64', 'x86_64'], 'Intel and Apple Silicon');
    const ver = spawnSync('/usr/bin/otool', ['-arch', 'x86_64', '-l', exe], { encoding: 'utf8' }).stdout;
    assert.match(ver, /LC_VERSION_MIN_MACOSX[\s\S]{0,60}version 10\.12/, 'the Intel program runs on macOS 10.12');
    assert.equal(machoMinMacOS(fs.readFileSync(exe), 0x01000007), '10.12', 'the test\'s own reader agrees with otool');
    const res = path.join(app, 'Contents', 'Resources');
    for (const f of ['collect/assess-mac.sh', 'collect/update-mac.sh', 'collect/rules.json', 'collect/mac-update/helper.js', 'collect/mac-update/jxa-check.js', 'collect/mac-update/extensions.js',
      'app/engine.js', 'app/kb.js', 'app/password.js', 'app/browserfix.js', 'qac/mac/qac-check.sh', 'qac/mac/qac-update.sh', 'qac/mac/qac-protect.sh', 'qac/mac/reminder.sh', 'AppIcon.icns', 'LICENSE.txt']) {
      assert.ok(fs.existsSync(path.join(res, f)), f);
    }
    const year = read(path.join(SRC, 'Qac.h')).match(/^#define QAC_RELEASE_DATE @"(\d{4})-/m)[1];
    assert.ok(read(path.join(app, 'Contents', 'Info.plist')).includes('<string>Copyright (c) ' + year + ' Craft and Logic Studio. MIT License.</string>'), 'the year of the release day');
    assert.equal(spawnSync('/usr/bin/codesign', ['--verify', '--deep', app]).status, 0, 'the seal is good');
    // The reminder, as the LaunchAgent starts it (--check-only: nothing shows; 10 when the notice would).
    const data = path.join(dir, 'data'), agents = path.join(dir, 'agents');
    const remind = () => spawnSync(exe, ['--reminder', '--check-only'], { timeout: 20000, env: Object.assign({}, process.env, { QAC_DATA_DIR: data, QAC_AGENTS_DIR: agents }) }).status;
    assert.equal(remind(), 0, 'off for a person who did not turn it on');
    write(path.join(agents, 'com.qac.macupdater.reminder.plist'), '<plist/>');
    assert.equal(remind(), 10, 'on, and never checked');
    const t = new Date(), p2 = (n) => String(n).padStart(2, '0');
    const check = path.join(data, 'checks', t.getFullYear() + '-' + p2(t.getMonth() + 1) + '-' + p2(t.getDate()) + ' ' + p2(t.getHours()) + p2(t.getMinutes()) + p2(t.getSeconds()));
    write(path.join(check, 'scan.json'), '{}');
    assert.equal(remind(), 0, 'not right after a check');
    fs.rmSync(check, { recursive: true });
    write(path.join(data, 'settings.json'), '{"reminder":false}');
    assert.equal(remind(), 0, 'off');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('build-app.sh: the copyright line has the year of the version\'s release day', { skip }, () => {
  const build = read(path.join(MAC, 'build-app.sh'));
  assert.match(build, /<key>NSHumanReadableCopyright<\/key>\n  <string>Copyright \(c\) \$YEAR Craft and Logic Studio\. MIT License\.<\/string>/);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-year-'));
  try {
    write(path.join(dir, 'src', 'Qac.h'), read(path.join(SRC, 'Qac.h')).replace(/(#define QAC_RELEASE_DATE @")[0-9-]+/, '$12031-01-05'));
    const r = spawnSync(bashPath, ['-c', build.match(/^YEAR=.*$/m)[0] + '\necho "$YEAR"'], { encoding: 'utf8', env: Object.assign({}, process.env, { HERE: posix(dir) }) });
    assert.equal(r.stdout, '2031\n', r.stderr);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('sign-release.sh: the app is signed, notarized and stapled before the installer around it (every signing tool stood in for)', { skip }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-sign-'));
  try {
    const inst = path.join(dir, 'Install Guard & Guide.app'), inner = path.join(inst, 'Contents', 'Resources', 'qac', 'mac', 'bin', 'Guard & Guide.app');
    const log = path.join(dir, 'log.txt'), zip = path.join(dir, 'out.zip');
    for (const a of [inst, inner]) write(path.join(a, 'Contents', 'MacOS', 'x'), '#!/bin/bash\n');
    fs.chmodSync(inner, 0o700);
    // Shell functions stand in for the Mac's tools: found before any program, so nothing is signed or sent anywhere.
    const stub = `say() { echo "$*" >> "$CK_LOG"; }
last() { shift $(($# - 1)); basename "$1"; }
security() { [ "$1" != "find-identity" ] || echo '  1) ${'A'.repeat(40)} "Developer ID Application: Pat Smith (ABCDE12345)"'; }
codesign() { [ "$1" = "--verify" ] || say sign "$(last "$@")"; }
ditto() { [ "$1" != "-c" ] || { basename "$4" > "$5"; say zip "$(basename "$4")"; }; }
xcrun() { case "$1 $2" in
  "notarytool submit") say notarize "$(cat "$3")"; echo "{\\"status\\":\\"$CK_STATUS\\",\\"id\\":\\"1\\"}" ;;
  "stapler staple") say staple "$(basename "$3")" ;;
esac; }
plutil() { :; }; xattr() { :; }; spctl() { :; }
export -f say last security codesign ditto xcrun plutil xattr spctl
bash "$0" "$@"`;
    const run = (status) => {
      for (const f of [log, zip]) fs.rmSync(f, { force: true });
      const env = Object.assign({}, process.env, { HOME: posix(dir), CK_LOG: posix(log), CK_STATUS: status, QAC_NOTARY_PROFILE: 'test' });
      return spawnSync(bashPath, ['-c', stub, posix(path.join(MAC, 'sign-release.sh')), posix(inst), posix(zip)], { encoding: 'utf8', timeout: 60000, env });
    };
    let r = run('Accepted');
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.deepEqual(lines(log), ['sign Guard & Guide.app', 'zip Guard & Guide.app', 'notarize Guard & Guide.app', 'staple Guard & Guide.app',
      'sign Install Guard & Guide.app', 'zip Install Guard & Guide.app', 'notarize Install Guard & Guide.app', 'staple Install Guard & Guide.app', 'zip Install Guard & Guide.app']);
    assert.ok(fs.existsSync(zip));
    if (process.platform !== 'win32') assert.equal(fs.statSync(inner).mode & 0o777, 0o755, 'open to every account');
    r = run('Invalid');
    assert.equal(r.status, 1, 'Apple did not accept it');
    assert.match(r.stderr, /Apple did not accept it \(status: Invalid\)/);
    assert.ok(!fs.existsSync(zip) && !lines(log).some((l) => l.startsWith('staple')), 'nothing to hand out');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// ---------------------------------------------------------------------------------- wording
test('apps/mac: nothing the app says, and none of the Mac scripts, use only the app\'s own words', { skip }, () => {
  const bad = { test: (s) => /\b(owner|stick|usb|technician|start check-up|kit)\b/i.test(s) || /\b(BEFORE|AFTER)\b/.test(s) };
  // 1. The app's own text: every string in the sources.
  for (const f of fs.readdirSync(path.join(MAC, 'src')).filter((n) => n.endsWith('.m'))) {
    for (const line of fs.readFileSync(path.join(MAC, 'src', f), 'utf8').split('\n')) {
      const code = line.replace(/^\s*\/\/.*$/, '');
      for (const m of code.matchAll(/@"((?:[^"\\]|\\.)*)"/g)) assert.ok(!bad.test(m[1]), `${f}: ${m[1]}`);
    }
  }
  // 2. What update-mac.sh says when the app runs it and there is no check yet: plain words.
  assert.match(fs.readFileSync(path.join(MAC, 'qac-update.sh'), 'utf8'), /QAC_HOST="Guard & Guide"/);
  const r = spawnSync(bashPath, [path.join(ROOT, 'apps', 'core', 'collect', 'update-mac.sh'), '--embed', path.join(os.tmpdir(), 'qac-no-such-state'), '--data-dir', path.join(os.tmpdir(), 'qac-no-such-data')], { encoding: 'utf8' });
  assert.equal(r.status, 1);
  assert.match(r.stdout, /Choose Check my Mac first/);
  assert.ok(!bad.test(r.stdout), r.stdout);
  // 3. Nothing in the Mac scripts (words or comments) names the old tool. The saved check keeps its
  //    schema name (checkup/1) and an empty "visit" record, so checks saved earlier load the same way.
  const OLD = /check-?up|\bkit\b|kit's|\bstick\b|\busb\b|technician|\bvisit|nickname|pc care|mac care/i;
  const files = ['apps/core/collect/assess-mac.sh', 'apps/core/collect/update-mac.sh', 'apps/core/collect/mac-update/helper.js', 'apps/core/collect/mac-update/extensions.js',
    'apps/core/collect/mac-update/jxa-check.js', 'apps/mac/qac-check.sh', 'apps/mac/qac-update.sh', 'apps/mac/qac-protect.sh', 'apps/mac/build-app.sh', 'apps/mac/reminder.sh'];
  for (const file of files) {
    fs.readFileSync(path.join(ROOT, file), 'utf8').split('\n').forEach((line, i) => {
      if (/^js schema "checkup\/1"$|^jo visit$|^js nickname ""$/.test(line)) return;
      assert.ok(!OLD.test(line), `${file}:${i + 1} names the old tool: ${line.trim()}`);
    });
  }
});

// ---------------------------------------------------------------------------------- Learn about AI
// The page of apps/shared/AI.md: its words in its order, its four links and no other, opened in one
// place that refuses any other address. (test/qac-ai.test.js checks that both apps say the same.)
const AI_MD = path.join(ROOT, 'apps', 'shared', 'AI.md');
const AI_SRC = path.join(SRC, 'QacAi.m');
const AI_URLS = [
  'https://canadians.ailiteracyforall.ca/the-course',
  'https://ised-isde.canada.ca/site/ised/en/ai-literacy-building-knowledge-and-skills-canadians',
  'https://students.ailiteracyforall.ca/',
  'https://educators.ailiteracyforall.ca/',
];
// Top to bottom, each one Objective-C string as the source writes it (c-cedilla as \u00e7).
const AI_WORDS = [
  'Learn about AI',
  'A free online course, paid for by the Government of Canada, explains artificial intelligence (AI) in plain words: what it is, how to use it, and how to stay safe with it.',
  'FREE COURSE',
  'AI for All: Essentials for Canadians',
  'Free', 'Online',
  'Six chapters you can take online. It is free for everyone in Canada.',
  'Start the course',
  'Opens canadians.ailiteracyforall.ca in your web browser.',
  'What the six chapters cover',
  'What is AI?', 'What AI is and why it matters.',
  'How AI Learns & Makes Decisions', 'How AI learns from examples, and where you already meet it.',
  'Risks & Realities', 'Using AI safely and fairly, and protecting your privacy.',
  'Daily Life Logistics', 'How AI can help with learning, work and everyday tasks.',
  "AI and Canada's Economy", 'How AI is changing jobs and businesses in Canada.',
  'The Future of AI in Canada', 'How Canadians can help shape what comes next.',
  'Is it really from the Government of Canada?',
  'Yes. Innovation, Science and Economic Development Canada, a Government of Canada department, lists this course on its own website. The course is made by Amii, the Alberta Machine Intelligence Institute, with funding from the Government of Canada.',
  'Guard & Guide is not part of the Government of Canada or of Amii. This page only points you to their course.',
  'See the Government of Canada page',
  'Opens ised-isde.canada.ca in your web browser.',
  'Good to know:',
  'Government of Canada websites almost always end in .canada.ca or .gc.ca, with a dot right before, as in www.canada.ca. Check the address at the top of your browser before you trust a page or an email that says it is from the government.',
  'Stay safe from AI scams',
  "Criminals now use AI to copy a person's voice, make fake videos and write convincing messages. These habits help keep you safe.",
  "Agree on a family secret word", "If a call sounds like family asking for money, ask for the word. A scammer using a copied voice should not know it.",
  "Hang up and call back", "If a call, text or email says it is your bank, the government or a relative in trouble, call back on a number you already know.",
  "Never let a caller into your computer", "Hang up on anyone who calls out of the blue to fix your computer. Do not install anything or let anyone see or control your screen because someone asked.",
  "Warnings with a phone number are fake", "A pop-up that says your computer is infected and gives a number to call is a scam. Close the browser, or restart the computer.",
  "No gift cards, crypto or wire transfers to anyone who contacts you first", "Scammers ask to be paid this way because the money is hard to get back. Being rushed to pay is a big warning sign.",
  "Go to websites yourself", "AI can write messages with no mistakes. Instead of clicking a link, type the address you know or use the company's app.",
  'If it happened:',
  "Call your bank first, then the Canadian Anti-Fraud Centre at 1-888-495-8501. Being tricked is nothing to be ashamed of: these scams fool careful people.",
  'Also free: courses for students and teachers',
  'A 3-hour course for college and university students, and a course for teachers from kindergarten to grade 12.',
  'For students', 'For teachers',
  'The web buttons only open the pages named on them. Nothing from this computer is sent anywhere.',
];
const aiLinksBlock = (src) => src.slice(src.indexOf('// ---- the links'), src.indexOf('// ---- end of the links'));

test('apps/mac: the Learn about AI page says the words of apps/shared/AI.md, in its order and its look', () => {
  const spec = read(AI_MD);
  const src = read(AI_SRC);
  let at = -1;
  for (const w of AI_WORDS) {
    assert.ok(spec.includes(w.replace('\\u00e7', '&ccedil;')), 'AI.md says: ' + w);
    const i = src.indexOf('@"' + w + '"', at + 1);
    assert.ok(i > at, 'the page says, in its place: ' + w);
    at = i;
  }
  // the pieces of the look the spec names
  assert.match(src, /@"AI for All: Essentials for Canadians", QSignFont\(/, 'the title in the sign typeface');
  assert.match(src, /@\[@\[@"Free", @"good"\], @\[@"Online", @"ready"\]\]/, 'the pills and their kinds');
  assert.match(src, /QMakeLineIcon\(c3, @"shield"/, 'the shield on the proof card');
  assert.match(src, /QWhatToDo\(c3, @"Good to know:"/, 'the paper box on the proof card');
  assert.match(src, /QMakeLineIcon\(col, @"lock"[^\n]*\n[^\n]*@"The web buttons only open/, 'the privacy line with its lock');
  // the buttons: which is primary, and which link each one opens (its place in the list)
  const buttons = [...src.matchAll(/aiButton:@"([^"]+)" style:(\d) link:(kAi\w+)/g)].map((m) => [m[1], +m[2], m[3]]);
  assert.deepEqual(buttons, [['Start the course', 0, 'kAiCourse'], ['See the Government of Canada page', 1, 'kAiProof'],
    ['For students', 1, 'kAiStudents'], ['For teachers', 1, 'kAiTeachers']]);
  assert.match(src, /enum \{ kAiCourse = 0, kAiProof = 1, kAiStudents = 2, kAiTeachers = 3 \};/);
  assert.equal((src.match(/@selector\(aiLinkPressed:\)/g) || []).length, 1, 'every link button is made by aiButton');
});

test('apps/mac: the Learn about AI page opens its four links and nothing else, through one function', () => {
  const src = read(AI_SRC);
  // the list is the four of AI.md, in its order, and no other address is written in the app
  assert.deepEqual([...aiLinksBlock(src).matchAll(/@"([^"]*)"/g)].map((m) => m[1]), AI_URLS);
  const spec = read(AI_MD);
  assert.deepEqual(spec.slice(spec.indexOf('## Links (exact)'), spec.indexOf('## The page')).match(/https:\/\/\S+(?= \|)/g), AI_URLS);
  const all = SOURCES.map((f) => read(path.join(SRC, f))).join('\n');
  assert.deepEqual([...new Set(all.match(/[a-z][a-z0-9+.-]*:\/\/[^\s"\\)]*/gi))].sort(), [...AI_URLS].sort(), 'no other address in the sources');
  // yes only for one of the list, exactly; the one place that opens a page asks it first
  assert.match(src, /static BOOL QAiLinkAllowed\(id url\) \{\s*return \[url isKindOfClass:\[NSString class\]\] && \[QAiLinks\(\) containsObject:url\];\s*\}/);
  const open = src.slice(src.indexOf('static BOOL QOpenAiLink('), src.indexOf('\n}\n', src.indexOf('static BOOL QOpenAiLink(')));
  assert.match(open, /^static BOOL QOpenAiLink\(NSString \*url\) \{\s*if \(!QAiLinkAllowed\(url\)\) return NO;\s*NSURL \*u = \[NSURL URLWithString:url\];\s*if \(!u\) return NO;\s*return \[\[NSWorkspace sharedWorkspace\] openURL:u\];$/);
  const code = all.split('\n').map((l) => l.replace(/^\s*\/\/.*$/, '')).join('\n');
  const local = '[NSWorkspace.sharedWorkspace openURL:panel.URL]';
  assert.ok(code.includes(local) && code.includes('!panel.URL.isFileURL') && code.includes('![panel.URL.pathExtension.lowercaseString isEqualToString:@"pdf"]'));
  assert.equal((code.replace(local, '').match(/openURL/g) || []).length, 1, 'only the saved PDF and approved web links open');
  assert.equal((code.match(/URLWithString/g) || []).length, 1, 'one place makes an address');
  assert.ok(!/openURLs|openFile|LSOpen|launchApplication|NSWorkspaceOpenConfiguration|NSAppleEventDescriptor/.test(code), 'nothing else opens anything');
  assert.equal((code.match(/QOpenAiLink\(/g) || []).length, 2, 'QOpenAiLink is called once, by the buttons');
  assert.match(src, /- \(void\)aiLinkPressed:\(QButton \*\)b \{\s*NSArray \*l = QAiLinks\(\);\s*if \(b\.tag >= 0 && b\.tag < \(NSInteger\)l\.count\) QOpenAiLink\(l\[b\.tag\]\);\s*\}/, 'a button passes its number, never an address');
});

test('apps/mac: the Learn about AI links refuse any other address (compiled and asked on a Mac; nothing is opened)', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-ai-'));
  try {
    const asks = [...AI_URLS, 'https://canadians.ailiteracyforall.ca/', 'http://canadians.ailiteracyforall.ca/the-course', 'https://canadians.ailiteracyforall.ca/the-course/',
      'HTTPS://canadians.ailiteracyforall.ca/the-course', 'https://Canadians.ailiteracyforall.ca/the-course', 'https://canadians.ailiteracyforall.ca/the-course?x=1',
      'https://canadians.ailiteracyforall.ca/the-course#x', 'https://canadians.ailiteracyforall.ca.example.com/the-course', 'https://students.ailiteracyforall.ca',
      ' https://students.ailiteracyforall.ca/', 'https://students.ailiteracyforall.ca/ ', 'https://educators.ailiteracyforall.ca/\n',
      'https://lescanadiens.litt\u00e9ratieeniapourtous.ca/le-cours', 'https://students.ailiteracyforall.c\u0430/', 'file:///etc/hosts', 'javascript:alert(1)', 'about:blank', ''];
    const block = aiLinksBlock(read(AI_SRC));
    fs.writeFileSync(path.join(dir, 'ask.m'), '#import <Foundation/Foundation.h>\n' + block + '\nint main(void) {\n  @autoreleasepool {\n' +
      '    NSArray *asks = [NSJSONSerialization JSONObjectWithData:[[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile] options:0 error:nil];\n' +
      '    for (id a in asks) printf("%d\\n", QAiLinkAllowed(a) ? 1 : 0);\n' +
      '    printf("%d %d %d\\n", QAiLinkAllowed(nil), QAiLinkAllowed(@1), QAiLinkAllowed([NSURL URLWithString:@"https://students.ailiteracyforall.ca/"]));\n' +
      '  }\n  return 0;\n}\n');
    const c = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Werror', '-framework', 'Foundation', path.join(dir, 'ask.m'), '-o', path.join(dir, 'ask')], { encoding: 'utf8' });
    assert.equal(c.status, 0, c.stderr);
    const r = spawnSync(path.join(dir, 'ask'), [], { input: JSON.stringify(asks), encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const out = r.stdout.trim().split('\n');
    assert.deepEqual(out.slice(0, asks.length).map(Number), asks.map((a) => (AI_URLS.includes(a) ? 1 : 0)));
    assert.equal(out[asks.length], '0 0 0', 'nothing that is not text');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// ------------------------------------------------------------------ what the window says and does (audit)
const between = (src, from, to) => { const i = src.indexOf(from); const j = src.indexOf(to, i + from.length); assert.ok(i >= 0 && j > i, from); return src.slice(i, j); };

test('apps/mac: the window never waits for a script that has stopped, and a bad byte cannot hide the progress', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  // Every tick looks after the running script: if it ended (or never started) without its last
  // line, the page gets a plain "end" of its own, which gives a way back.
  assert.match(main, /- \(void\)tick \{\s*\[self readProgress\];\s*\[self checkRunGone\];/);
  const gone = between(main, '- (void)checkRunGone {', '- (void)tick {');
  assert.match(gone, /if \(!\[self waitingForEnd\] \|\| !_runTask \|\| _runTask\.isRunning\) return;\s*\[self readProgress\];/, 'its own last lines are read first');
  assert.ok(gone.includes('The check stopped before it finished. Try again. If it keeps happening, restart your Mac first.'));
  assert.ok(gone.includes('{\\"t\\":\\"end\\",\\"lost\\":true,\\"saved\\":false}'));
  assert.match(main, /- \(BOOL\)waitingForEnd \{\s*return self\.checkRunning \|\| \(self\.updActive && !self\.updEnded\);/);
  assert.equal((main.match(/_runTask = \[self spawnScript:\[self\.resDir stringByAppendingPathComponent:@"qac\/mac\/qac-(check|update)\.sh"\]/g) || []).length, 2, 'the check and the updates are both watched');
  // progress.jsonl: whole lines from where the last read stopped, each decoded by itself
  const rp = between(main, '- (void)readProgress {', '// Whether the app is waiting');
  assert.match(rp, /NSData dataWithContentsOfFile:/);
  assert.match(rp, /encoding:NSUTF8StringEncoding\]\s*\?: \[\[NSString alloc\] initWithBytes:b \+ at length:len encoding:NSISOLatin1StringEncoding\]/);
  assert.ok(!rp.includes('QReadFile'), 'not the whole file as strict UTF-8');
  // The updates: an end before there was anything to choose is "Could not look for updates".
  const upd = read(path.join(SRC, 'QacUpdates.m'));
  const done = between(upd, '- (void)showDone:', '\n@end');
  assert.match(done, /if \(!self\.D\) \{[\s\S]{0,200}e\[@"early"\] = @YES;/);
  assert.match(done, /BOOL again = !Truthy\(end\[@"lost"\]\) && !Truthy\(end\[@"early"\]\)/);
});

test('apps/mac: the Updates end screen says only what is true; the App Store choice is there only where it is its own step', () => {
  const upd = read(path.join(SRC, 'QacUpdates.m'));
  const work = between(upd, '- (void)buildWork {', '- (void)showDone:');
  assert.ok(!work.includes('Your Mac is up to date'), 'never claimed: other updates may be waiting');
  for (const w of ['Could not look for updates', 'The update step stopped', 'Almost done: finish the macOS updates', 'Almost done: finish the App Store updates', 'All done']) assert.ok(work.includes('@"' + w + '"'), w);
  assert.ok(!work.includes('What was done so far was saved'), 'a step that stopped has not saved its log');
  // opened (not installed) macOS or App Store updates are not "done", and get no celebration
  const opened = work.indexOf('else if (!dryEnd && (opened1 || opened2)) {');
  assert.ok(opened > 0 && opened < work.indexOf('title = @"All done"'));
  assert.match(work, /celebrate = self\.tasks\.count > 0 && !dryEnd; \}/);
  assert.equal((work.match(/celebrate = (?!NO;)/g) || []).length, 1, 'only the all-done branch celebrates');
  assert.match(work, /if \(celebrate && QMotion\(\)\) \{/);
  // where to finish them, on this Mac's own macOS
  assert.ok(!work.includes('in Software Update;'));
  assert.match(upd, /- \(NSString \*\)macosPlace \{[\s\S]{0,300}@"in Software Update in System Settings"[\s\S]{0,100}@"in Software Update in System Preferences"[\s\S]{0,60}@"on the App Store's Updates page"/);
  // macOS 10.12 and 10.13: no hidden App Store switch left on
  assert.match(upd, /- \(BOOL\)storeSeparate \{[\s\S]{0,200}return !\[as\[@"separate"\] isKindOfClass:\[NSNumber class\]\] \|\| \[as\[@"separate"\] boolValue\];/);
  assert.match(upd, /@"store": @\(\[self storeSeparate\] && apps > 0\)/);
  for (const s of ['[sys addObject:@"App Store apps"]', '@"appStore": @(', 'Open the App Store\'s updates. Click Update All there.']) {
    const at = upd.indexOf(s);
    assert.ok(at > 0 && upd.slice(at - 120, at + 120).includes('[self storeSeparate]'), s);
  }
});

test('apps/mac: the Overview says what the model says: its titles, "New: " problems, nothing fine that was not checked', () => {
  const pages = read(path.join(SRC, 'QacPages.m'));
  const tiles = between(pages, '// ---- at a glance: four tiles', '// ---- before and after');
  // what is wrong: the item's own title (already the problem, by status), never a word list by id
  for (const w of ['No longer gets security fixes', 'Automatic updates are off', 'The firewall is off']) assert.ok(!pages.includes(w), w);
  // (the problem in the tile's own words, as Windows: its title, or "3 updates waiting")
  assert.match(tiles, /if \(!\[sysW isEqualToString:@"pass"\]\) \{\s*NSDictionary \*sh = FirstWith\(sys, sysW\);\s*sysV = sh \? TileWords\(sh\) : WorstTitle\(sys, sysW\);/);
  assert.match(tiles, /\} else \{\s*NSDictionary \*sh = FirstWith\(sec, secW\);\s*secV = sh \? TileWords\(sh\) : WorstTitle\(sec, secW\);/);
  // not checked is not fine: a grey mark and words that say so
  for (const [part, w] of [['sys', 'Could not check for updates'], ['sw', 'Updates not checked'], ['sec', 'Some settings not checked']]) {
    assert.ok(tiles.includes('HasUnknown(' + part + ')'), part);
    assert.ok(tiles.includes('@"' + w + '"'), w);
  }
  assert.equal((tiles.match(/W = @"unknown";/g) || []).length, 3);
  // program updates that were not looked for (no Program updates item) are not "All up to date"
  assert.match(tiles, /if \(!swN && \(HasUnknown\(sw\) \|\| !au\)\) \{/);
  assert.match(tiles, /swV = !au \|\| \[QStr\(au\[@"status"\]\) isEqualToString:@"unknown"\] \? @"Updates not checked" : @"Some apps not checked";/);
  // no free space in the report: "Not known" with the grey mark, never a green "Good" beside it
  assert.match(tiles, /NSString \*stW = disk \? QStr\(disk\[@"status"\]\) : @"unknown";/);
  assert.ok(!tiles.includes(': @"info";'), 'a missing item is never shown as fine');
  // the hero counts the things as the list below shows them, one card each
  const hero = between(pages, '- (void)buildOverview', '// ---- at a glance: four tiles');
  assert.match(hero, /NSInteger toLook = \[m\[@"attention"\] isKindOfClass:\[NSArray class\]\] \? \(NSInteger\)\[m\[@"attention"\] count\] : 0;/);
  assert.ok(!hero.includes('@"counts"'), 'not from counts, which could differ from the list');
  // storage: a failing drive comes before the free space
  assert.match(tiles, /ItemOf\(m, @"health", @"disk-health"\)/);
  // ...but only when it is bad (warn/fail): "not reported by this drive" keeps the free space and its bar.
  // Every storage item counts, as on Windows: the free space, the drive's health and a slow
  // spinning drive; the worst wins (the space first at the same level) and the others are named
  // under it ("Also: Low on disk space").
  assert.match(tiles, /\*stt = ItemOf\(m, @"health", @"storage-type"\);/);
  assert.match(tiles, /for \(NSDictionary \*it in @\[disk \?: @\{\}, dh \?: @\{\}, stt \?: @\{\}\]\) if \(StatusRank\(QStr\(it\[@"status"\]\)\) >= 2\) \[stBad addObject:it\];/);
  assert.match(tiles, /if \(!stWorst \|\| StatusRank\(QStr\(it\[@"status"\]\)\) > StatusRank\(QStr\(stWorst\[@"status"\]\)\)\) stWorst = it;/);
  assert.match(tiles, /if \(stWorst != disk\) stV = TileWords\(stWorst\);/);
  assert.match(tiles, /if \(stWorst == dh\) freePct = -1;\s*stMore = AlsoText\(stBad, stWorst\);/);
  assert.match(tiles, /@\[@"drive", @"Storage", stV, stW, stMore\]/);
  assert.match(tiles, /if \(more\.length && StatusRank\(t\[3\]\) >= 2\) b = NSMaxY\(QText\(c, more,/, 'the other problems shown under a problem only');
  const also = between(pages, 'static NSString *AlsoText(', 'static NSArray *ItemsOf(');
  assert.match(also, /if \(rest\.count == 1\) return \[@"Also: " stringByAppendingString:TileWords\(rest\[0\]\)\];/);
  assert.match(also, /\[NSString stringWithFormat:@"Also: %@ and %lu more", TileWords\(rest\[0\]\)/);
  const win = read(path.join(ROOT, 'apps', 'windows', 'QacPages.ps1'));
  assert.ok(win.includes("if ($rest.Count -eq 1) { return 'Also: ' + $first }") && win.includes("return 'Also: ' + $first + ' and ' + ($rest.Count - 1) + ' more'"), 'the Windows words');
  // The model's words for them, on a Mac: a failing drive, low on space and a spinning drive.
  {
    const Engine = require('../apps/core/app/engine.js');
    const s = JSON.parse(read(path.join(ROOT, 'test', 'fixtures', 'samples', 'mac-2011-pre.json')));
    Object.assign(s.storage.system, { health: 'Failing', type: 'hdd', freeGB: 20, sizeGB: 500 });
    const m = Engine.reportModel([{ at: s.collectedAt, scan: s }], []);
    const h = m.sections.find((x) => x.key === 'health').items;
    const by = Object.fromEntries(h.map((x) => [x.id, x]));
    assert.deepEqual(['disk-space', 'disk-health', 'storage-type'].map((k) => by[k] && [by[k].status, by[k].title]),
      [['warn', 'Low on disk space'], ['fail', by['disk-health'].title], ['warn', 'Slow spinning hard drive']]);
  }
  assert.ok(!/if \(StatusRank\(dhW\) > StatusRank\(stW\)\)/.test(tiles));
  // the grade's word follows the grade (as the condition and its headline do), with the same words as Windows
  assert.match(pages, /GradeWords\(grade\)/);
  const gw = between(pages, 'static NSString *GradeWords(', 'static NSString *GradeKind(');
  assert.match(gw, /if \(\[g isEqualToString:@"A"\]\) return @"Great";/);
  assert.match(gw, /if \(\[g isEqualToString:@"B"\]\) return @"Good";/);
  assert.match(gw, /if \(\[g isEqualToString:@"C"\]\) return @"Fair";/);
  assert.match(gw, /if \(\[g isEqualToString:@"D"\] \|\| \[g isEqualToString:@"F"\]\) return @"Needs work";/);
  assert.ok(!gw.includes('condition'), 'never from the condition');
  assert.match(pages, /GradeKind\(grade\)/);
  assert.match(pages, /NSString \*word = GradeWords\(QStr\(m\[@"grade"\]\)\);/);
  // before and after: the model's lines as they are, never "X updated" or "N apps updated"
  const ba = between(pages, '// ---- before and after', '// ---- what needs your attention');
  assert.ok(!ba.includes('@" updated"') && !ba.includes('apps updated'));
  assert.match(ba, /for \(id u in upd\) if \(QStr\(u\)\.length\) \[items addObject:@\[@"pass", QStr\(u\)\]\];/);
  assert.match(ba, /\[@"New: " stringByAppendingString:QStr\(p\)\]/);
});

test('apps/mac: a failed check shows only the plain error of the last line, never the raw "fatal" text (it can hold a path)', () => {
  const pages = read(path.join(SRC, 'QacPages.m'));
  const cl = between(pages, '- (void)checkLine:(NSDictionary *)m {', '// A status line at the right of a row');
  // the fatal line is read but its message is never kept or shown
  assert.match(cl, /else if \(\[t isEqualToString:@"fatal"\]\) \{ \}/);
  const fatal = cl.slice(cl.indexOf('@"fatal"'), cl.indexOf('@"warn"'));
  assert.ok(!fatal.includes('checkErr') && !fatal.includes('m[@"message"]'), 'the fatal message is not kept');
  // the end line's plain error always wins
  assert.match(cl, /else if \(\[t isEqualToString:@"end"\]\) \{ if \(QStr\(m\[@"error"\]\)\.length\) self\.checkErr = QStr\(m\[@"error"\]\); \}/);
  // checkErr is only ever set from the end line (and cleared when a check starts)
  const sets = (pages + read(path.join(SRC, 'QacMain.m')) + read(path.join(SRC, 'QacUpdates.m'))).match(/self\.checkErr = [^;]+;/g) || [];
  assert.deepEqual(sets.sort(), ['self.checkErr = @"";', 'self.checkErr = QStr(m[@"error"]);'].sort());
});

test('apps/mac: small screens, the Updates item, the report, Uninstall and clicked text (audit)', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const ui = read(path.join(SRC, 'QacUI.m'));
  // Small screens (docs/DESIGN.md): the window can be as small as 720 x 560; the column narrows
  // (560 to 820) and the sidebar becomes a rail of icons under 960 wide or 560 high, tighter under 700 high
  // (790 when its card shows someone to ask, so that the card keeps its room).
  // While a page is wider than the room (a hand resize under way) it scrolls sideways, never cut off.
  assert.match(main, /self\.scroll\.hasHorizontalScroller = YES;/);
  assert.match(main, /CGFloat dw = MAX\(floor\(cs\.width\), QW \+ 2 \* 20\);/);
  assert.match(main, /self\.win\.contentMinSize = NSMakeSize\(MIN\(720, w\), MIN\(560, h\)\);/);
  const h = read(path.join(SRC, 'Qac.h'));
  assert.match(h, /#define kQColMax 820\.0\s*#define kQColMin 560\.0\s*#define kQRailWide 248\.0\s*#define kQRailNarrow 76\.0/);
  assert.match(main, /return MAX\(kQColMin, MIN\(kQColMax, floor\(\(width - rail - sbw - 2 \* 20\) \/ 10\) \* 10\)\);/);
  const fit = between(main, '- (void)fitWindow {', '- (void)layoutContent {');
  assert.match(main, /- \(CGFloat\)railFor:\(NSSize\)s \{ return s\.width < 960 \|\| s\.height < 560 \? kQRailNarrow : kQRailWide; \}/);
  assert.match(fit, /CGFloat rw = \[self railFor:s\];\s*BOOL tight = \[self isShort:s\];/);
  assert.match(main, /- \(BOOL\)isShort:\(NSSize\)s \{ return s\.height < \(self\.contactInfo && s\.width >= 960 \? 790 : 700\); \}/);
  assert.match(main, /kQRailW = \[self railFor:NSMakeSize\(w, h\)\];\s*self\.railTight = \[self isShort:NSMakeSize\(w, h\)\];/, 'the same rules as the window opens');
  assert.match(fit, /if \(col != QW && !self\.win\.inLiveResize\) \{\s*QW = col;\s*if \(self\.curPage\.length\) \[self rebuild\];/, 'the page is drawn again at its new width, once a hand resize ends');
  assert.match(fit, /- \(void\)windowDidResize:\(NSNotification \*\)n \{ \[self fitWindow\]; \}\s*- \(void\)windowDidEndLiveResize:\(NSNotification \*\)n \{ \[self fitWindow\]; \}/);
  // in the rail, each page's name is its tooltip
  assert.match(main, /if \(narrow\) b\.toolTip = it\[1\];/);
  assert.match(ui, /BOOL iconOnly = b\.size\.width < 60;/);
  // Updates clicked again while it is open keeps the choices
  // ...only while the run has not ended: on an end screen, Updates again starts a fresh search
  assert.match(main, /if \(\[page isEqualToString:@"updates"\] && self\.updActive && !self\.updEnded && \[self\.curPage isEqualToString:@"updates"\]\) \{ \[self updateRail\]; return; \}\s*if \(\[page isEqualToString:@"updates"\]\) \{ \[self checkThenUpdates:@"updates"\]; return; \}/);
  // another page does not run the engine again unless the saved checks or the log changed
  assert.match(main, /- \(void\)newModelPage \{\s*if \(self\.model && \[\[self modelSignature\] isEqualToString:self\.modelSig\]\) return;\s*\[self loadModel\];/);
  assert.match(read(path.join(SRC, 'QacModel.m')), /- \(void\)loadModel \{\s*self\.modelSig = \[self modelSignature\];/);
  // Uninstall: the whole question is asked here; Cancel leaves everything (and the app) as it was
  const un = between(main, '- (void)uninstallPressed:', '- (void)saveReportNow {');
  assert.ok(!un.includes('You are asked next'));
  for (const b of ['Keep my checks', 'Remove everything', 'Cancel']) assert.ok(un.includes('[a addButtonWithTitle:@"' + b + '"]'), b);
  assert.match(un, /if \(r != NSAlertFirstButtonReturn && r != NSAlertSecondButtonReturn\) return;/);
  assert.match(un, /r == NSAlertFirstButtonReturn \? @"--keep-checks" : @"--remove-checks"/);
  assert.ok(un.indexOf('return;') < un.indexOf('[NSApp terminate:nil]'));
  // a clicked label keeps its styles (it still cannot be edited)
  const at = between(ui, 'NSTextField *QAttrText(', '\n}\n');
  assert.match(at, /t\.selectable = YES;[\s\S]{0,200}t\.allowsEditingTextAttributes = YES;/);
});

test('apps/mac: the sidebar is Home, Last report, Updates, History, Settings, a "Training" label, then Scam safety, Password strength and Learn about AI (the light bulb of apps/shared/AI.md)', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const ui = read(path.join(SRC, 'QacUI.m'));
  assert.match(main, /@\[@"home", @"Home"\], @\[@"overview", @"Last report"\], @\[@"updates", @"Updates"\], @\[@"history", @"History"\], @\[@"settings", @"Settings"\],\s*@\[@"-", @"Training"\], @\[@"lessons", @"Scam safety"\], @\[@"passwords", @"Password strength"\], @\[@"ai", @"Learn about AI"\]\];/);
  // the label is plain text: 12 point semibold, the same grey, in line with the icons, never a button
  assert.match(main, /if \(\[it\[0\] isEqualToString:@"-"\]\) \{[\s\S]*?uppercaseString[\s\S]*?QF\(12, YES\), NSForegroundColorAttributeName: QC\(0x667085\)[\s\S]*?NSTextField \*tl = \[NSTextField labelWithAttributedString:cap\];\s*tl\.frame = NSMakeRect\(30, y \+ \(tight \? 10 : 18\),[\s\S]*?y = NSMaxY\(tl\.frame\) \+ \(tight \? 4 : 6\);\s*continue;/);
  assert.match(main, /else if \(\[p isEqualToString:@"ai"\]\) \[self buildAi\];/, 'the page is drawn by buildAi');
  assert.match(main, /goto home\|overview\|history\|passwords\|ai\|settings/, 'the test control opens it with goto ai');
  assert.match(ui, /@"home": @"home", @"overview": @"report", @"updates": @"refresh"/, 'Home has the house; Last report a page of lines');
  assert.match(read(path.join(SRC, 'Qac.h')), /@interface QApp \(Ai\)\s*- \(void\)buildAi;\s*@end/);
  assert.match(ui, /@"passwords": @"lock", @"ai": @"bulb", @"settings": @"sliders"/);
  const bulb = read(AI_MD).match(/icon: a light bulb[^`]*`([^`]+)`/)[1];
  assert.ok(ui.includes('@"bulb": @[@"' + bulb + '"]'), 'the bulb is the path of AI.md');
});

test('apps/mac: the words match the Windows app: section counts, an app\'s advice, each fix by name, old versions, and nothing to suggest', () => {
  const pages = read(path.join(SRC, 'QacPages.m'));
  const upd = read(path.join(SRC, 'QacUpdates.m'));
  const win = read(path.join(ROOT, 'apps', 'windows', 'QacPages.ps1'));
  // The full report's rows: the Windows app's counts ("All good" only when every check passed).
  const row = between(pages, '// Its counts, in the Windows app\'s words', 'QMakeLineIcon(r, open');
  assert.match(row, /if \(items\.count && nPass == \(NSInteger\)items\.count\) \[pills addObject:@\[@"All good", @"good"\]\];/);
  assert.match(row, /if \(nFail\) \[pills addObject:@\[\[NSString stringWithFormat:@"%ld to fix", \(long\)nFail\], @"problem"\]\];/);
  for (const [w, k] of [['good', 'good'], ['to look at', 'attention'], ['to note', 'neutral'], ['not known', 'neutral']]) {
    assert.ok(row.includes('@"%ld ' + w + '"') && row.includes(', @"' + k + '"]'), w);
    assert.ok(win.includes(') ' + w + '"), \'' + k + '\''), 'Windows: ' + w);
  }
  assert.ok(win.includes("[void]$pills.Add(@('All good', 'good'))"));
  assert.ok(!pages.includes('@"Not all checked"'), 'not a word of its own');
  // A flagged app: the verdict's advice, then why, as Windows (Get-QacProgramWhy), on the page and in the saved report.
  const model = read(path.join(SRC, 'QacModel.m'));
  assert.match(between(model, 'NSString *QAppWhy(', '\n}\n'), /@\{@"remove": @"Consider removing it\.", @"ask": @"Check that you want it\.", @"update": @"Update it\."\}\[QStr\(p\[@"verdict"\]\)\]/);
  for (const w of ["remove = 'Consider removing it", "ask = 'Check that you want it", "update = 'Update it"]) assert.ok(win.includes(w), 'Windows: ' + w);
  assert.ok(pages.includes('QAppName(p)') && pages.includes('QAppWhy(p)') && read(path.join(SRC, 'QacReportPDF.m')).includes('title:QAppName(p) details:@[QAppWhy(p)]'));
  // Something unwanted: calm words, amber as on Windows, never red.
  assert.ok(pages.includes('if ([k isEqualToString:@"pup"]) return @"You may not want this";'));
  assert.ok(upd.includes('if ([k isEqualToString:@"pup"]) return @[@"You may not want this", @"attention"];'));
  assert.ok(!between(upd, 'static NSArray *Badge(', '\n}\n').includes('@"problem"'));
  // What changed: each fix by name ("Fixed: Firewall"), as Windows; never "3 things fixed".
  assert.match(pages, /for \(id fx in fixed\) if \(QStr\(fx\)\.length\) \[items addObject:@\[@"pass", \[@"Fixed: " stringByAppendingString:QStr\(fx\)\]\]\];/);
  assert.ok(!pages.includes('things fixed'));
  assert.ok(win.includes("[void]$rows.Add(@('good', ('Fixed: ' + $x)))"));
  // An old version that a free update fixes (the report: old, update) is "Old version", never the
  // "No security fixes" of a retired app, on the report and on the Updates page.
  assert.match(pages, /if \(\[k isEqualToString:@"old"\]\) return \[verdict isEqualToString:@"update"\] \? @"Old version" : @"No security fixes";/);
  assert.match(upd, /if \(\[k isEqualToString:@"old"\]\) return \[Str\(r\[@"verdict"\]\) isEqualToString:@"update"\] \? @\[@"Old version", @"attention"\] : @\[@"No security fixes", @"attention"\];/);
  assert.ok(read(path.join(ROOT, 'apps', 'core', 'collect', 'UpdateWindow.ps1')).includes("{ 'Old version' } else { 'No security fixes' }"), 'the Windows words');
  // Nothing to suggest, but apps with a newer version under Updates (ignored before): never
  // "Every app is up to date" beside them.
  const empty = between(upd, 'NSString *t = @"Nothing to suggest"', '}');
  assert.match(upd, /for \(NSDictionary \*r in self\.programs\) if \(\[r isKindOfClass:\[NSDictionary class\]\] && HasUpdate\(r\)\) upd\+\+;\s*if \(upd\) x = @"Nothing new to suggest\. The apps with a newer version are under Updates\.";/);
  assert.ok(empty.includes('Every app is up to date'));
  // A new macOS: optional while this one still gets security fixes; when the report says this one
  // gets no more, or soon will not (Newest system: warn), it says to install it (still never part of this step).
  assert.match(upd, /\[Str\(it\[@"id"\]\) isEqualToString:@"os-latest"\] && \[@\[@"warn", @"fail"\] containsObject:Str\(it\[@"status"\]\)\]\) advised = YES;/);
  assert.match(upd, /\[Str\(it\[@"id"\]\) isEqualToString:@"os-support"\] && \[Str\(it\[@"status"\]\) isEqualToString:@"fail"\]\) gone = YES;/);
  assert.match(upd, /advised \? \[what stringByAppendingFormat:@"\. This macOS %@, so install it when there is time: it takes a while and restarts the Mac, so it is not part of this step\.", gone \? @"no longer gets security fixes" : @"stops getting security fixes soon"\]\s*: \[what stringByAppendingString:@": optional, only if you want it\."\]/);
});

test('apps/mac: Home: one Start button checks the Mac first, shows the score, then opens the updates (a check in the last hour is enough); the two steps joined; the three training pages', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const pages = read(path.join(SRC, 'QacPages.m'));
  const home = between(pages, '- (void)buildHome {', '// ------------------------------------------------------------------ Overview');
  for (const t of ['Check and update this Mac', 'One button does both, in order: it checks the Mac first and shows your score, then opens the updates for you to choose.', 'Start', 'See the last report', 'Only check',
    'Check my Mac', 'Update it', 'Not checked yet', 'Opens after you see your score', 'Updates were waiting at the last check', 'Some updates could not be checked last time', 'Nothing was waiting at the last check',
    'Training', 'Scam safety', 'Password strength', 'Learn about AI']) assert.ok(home.includes('@"' + t + '"'), t);
  assert.match(home, /if \(has\) \[side addObject:@\[@"See the last report"/, 'no last report before the first check');
  assert.match(pages, /- \(void\)homeStart:\(id\)s \{ \[self checkThenUpdates:@"home"\]; \}/);
  assert.match(pages, /- \(void\)ovUpdate:\(id\)s \{ \[self checkThenUpdates:@"updates"\]; \}/, 'Update now on the report checks first too');
  assert.match(pages, /NSArray \*p = @\[@"lessons", @"passwords", @"ai"\];/, 'the tiles open only the three training pages');
  const flow = between(main, '- (void)checkThenUpdates:(NSString *)nav {', '- (void)finishCheckAfter {');
  assert.match(flow, /if \(\[self checkedLately\]\) \{ \[self goUpdates\]; return; \}\s*\[self startCheck:NO thenUpdates:YES\];/);
  assert.match(flow, /return m >= -5 && m < 60;/, 'a check in the last hour is enough');
  const finish = between(main, '- (void)finishCheckAfter {', '- (void)goUpdates {');
  assert.match(finish, /BOOL fromHome = \[self\.thenNav isEqualToString:@"home"\];/, 'it knows the check came from Home\'s Start');
  assert.match(finish, /if \(!fromHome && \[self\.model\[@"changes"\] isKindOfClass:NSDictionary\.class\]\) \{ self\.curPage = @"overview"; \[self goUpdates\]; return; \}/, 'Update now and Updates: after the check, straight on to the updates');
  assert.match(finish, /self\.nextUpdates = YES;\s*\}\s*self\.curPage = @"overview";\s*\[self rebuild\];/, 'Start: after the check, the report (the score) first');
  assert.match(main, /if \(!\[p isEqualToString:@"overview"\]\) self\.nextUpdates = NO;/, 'the next-step card goes once another page opens');
  assert.match(pages, /if \(!detail && self\.nextUpdates\) y = \[self nextStepCard:y after:\[delta\[@"afterUpdate"\] boolValue\]\];/, 'the card sits above the score, not on a History report');
  const card = between(pages, '- (CGFloat)nextStepCard:(CGFloat)y after:(BOOL)after {', '\n}');
  assert.ok(card.includes('after ? @"Save update results (PDF)" : @"Save health report (PDF)"'), 'after updates the button names what it saves');
  for (const s of ['Your check is done', 'Step 2 of 2: choose your updates. Nothing is changed until you choose.', 'Continue to updates']) assert.ok(card.includes('@"' + s + '"'), s);
  // Continue to updates opens them: the check was just made, so never a new check, however long
  // the card waited (before, after an hour it started a whole check again).
  assert.match(pages, /- \(void\)ovContinue:\(id\)s \{ self\.nextUpdates = NO; \[self goUpdates\]; \}/, 'Continue to updates opens the updates, never a new check');
  assert.ok(!/- \(void\)ovContinue:[^\n]*checkThenUpdates/.test(pages));
  assert.match(main, /if \(again\) \[self startCheck:YES thenUpdates:NO\];/, 'the updates end with a check');
  assert.match(main, /self\.curPage = then \? @"home" : @"overview";/, 'stopped: back to Home');
  assert.match(pages, /if \(self\.thenUpdates\) sub = \[\(\(\[self\.thenNav isEqualToString:@"home"\] \|\| !\[self\.model\[@"score"\] isKindOfClass:NSNumber\.class\]\) \? @"Step 1 of 2: when the check is done, you see your score, then the updates\. " : @"Step 1 of 2: when the check is done, the updates open\. "\)/);
  assert.match(flow, /self\.thenNav = nav;\s*\[self rebuild\];/, 'the checking page is drawn again once it knows where the check came from');
  assert.match(main, /self\.curPage = @"loading";\s*\[self rebuild\];\s*\[self\.win displayIfNeeded\];/, 'the window shows Getting your report ready at once');
  assert.match(main, /else \{ if \(\[self\.curPage isEqualToString:@"loading"\]\) self\.curPage = @"home"; \[self rebuild\]; \}/, 'then it opens on Home');
  assert.match(main, /if \(\[p isEqualToString:@"home"\]\) \[self buildHome\];/);
});

test('apps/mac: Home\'s "Update it" line says what the report says: a browser that can no longer be updated is not an update waiting, an old app a free update fixes is, and updates not looked for are not "nothing"', () => {
  const Engine = require('../apps/core/app/engine.js');
  const pages = read(path.join(SRC, 'QacPages.m'));
  const home = between(pages, '- (void)buildHome {', '// ------------------------------------------------------------------ Overview');
  // the parts the update step does: macOS updates, program updates, browsers, and a newer macOS
  // when the report says to install it (this one gets no more security fixes)...
  assert.match(home, /if \(!\[@\[@"updates-pending", @"app-updates", @"browsers", @"os-latest"\] containsObject:iid\]\) continue;/);
  assert.match(home, /if \(\[iid isEqualToString:@"os-latest"\] && !\[@\[@"warn", @"fail"\] containsObject:st\]\) continue;/, 'a newer macOS only worth knowing about says nothing either way');
  // ...but a frozen browser only when another one in the list can still be updated
  assert.match(home, /BOOL frozen = \[iid isEqualToString:@"browsers"\] && \[QStr\(it\[@"variant"\]\) isEqualToString:@"frozen"\]\s*&& \[dt rangeOfString:@"\(out of date\)"\]\.location == NSNotFound && \[dt rangeOfString:@"\(update available\)"\]\.location == NSNotFound;/);
  assert.match(home, /if \(\[@\[@"warn", @"fail"\] containsObject:st\]\) \{ if \(!frozen\) waiting = YES; \}/);
  // an old app that a free update fixes (WinRAR, 7-Zip) is an update waiting
  assert.match(home, /\[QStr\(f\[@"kind"\]\) isEqualToString:@"old"\] && \[QStr\(f\[@"verdict"\]\) isEqualToString:@"update"\]\) waiting = YES;/);
  // nothing to install, but never "nothing" as if all were well beside "no longer gets security
  // fixes" (the Windows app's words)
  assert.match(home, /BOOL unsupported = \[QStr\(ItemOf\(m, @"system", @"os-support"\)\[@"status"\]\) isEqualToString:@"fail"\];/);
  assert.match(home, /: unsupported \? @"Nothing was waiting, but this Mac's macOS no longer gets security fixes" : @"Nothing was waiting at the last check";/);
  assert.ok(read(path.join(ROOT, 'apps', 'windows', 'QacPages.ps1')).includes("'Nothing was waiting, but this Windows no longer gets security fixes'"));
  // program updates that were not looked for (no Program updates item) are not "nothing"
  assert.match(home, /if \(\[iid isEqualToString:@"app-updates"\]\) appsChecked = YES;/);
  assert.match(home, /if \(!appsChecked\) unknown = YES;/);

  // The model gives the page what it reads (apps/shared/MODEL.md): the browsers item's variant and
  // the words beside each browser, and an old app's verdict.
  const sample = (f) => JSON.parse(read(path.join(ROOT, 'test', 'fixtures', 'samples', f)));
  const model = (scan) => Engine.reportModel([{ at: scan.collectedAt, scan }], []);
  const itemOf = (m, id) => m.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === id);
  const m11 = model(sample('mac-2011-pre.json'));
  assert.equal(m11.sections.find((x) => x.key === 'system').items.find((x) => x.id === 'os-support').status, 'fail', 'macOS 10.12: no more security fixes');
  const frozen = itemOf(m11, 'browsers');
  assert.deepEqual([frozen.status, frozen.variant], ['fail', 'frozen'], 'Safari and Chrome on macOS 10.12: no longer updated');
  assert.ok(!/\((out of date|update available)\)/.test(frozen.detail), frozen.detail);
  const mixed = sample('mac-2011-pre.json');
  mixed.software.browsers.push({ name: 'Firefox', version: '100.0' });
  const mb = itemOf(model(mixed), 'browsers');
  assert.equal(mb.variant, 'mixed', 'a frozen browser beside one that can be updated: an update is waiting');
  assert.match(mb.detail, /Firefox 100\.0 \(out of date\)/, 'another browser that can still be updated is named so');
  assert.match(read(path.join(ROOT, 'apps', 'core', 'app', 'engine.js')), /b\.state === 'update' \? 'update available' : 'out of date'/, 'the engine\'s words for a browser with an update');
  const old = sample('mac-2011-pre.json');
  old.software.apps.push({ name: '7-Zip', version: '24.00', signer: 'Developer ID: Example' });
  const om = model(old);
  assert.ok(om.programs.flagged.some((f) => f.name === '7-Zip' && f.kind === 'old' && f.verdict === 'update'));
  assert.match(itemOf(om, 'old-software').detail, /7-Zip/);
  // A check made with --quick (the app passes it only for the QAC_QUICK test hook) does not look
  // for program updates: no Program updates item at all.
  const quick = sample('mac-2011-pre.json');
  quick.software.appUpdates = { tool: 'index', checked: false, reason: 'skipped', detail: '', list: [] };
  assert.equal(itemOf(model(quick), 'app-updates'), undefined);
});

// On some older Macs JavaScript for Automation cannot start at all (a newer iPhone and iPad support
// part from a later Apple update, seen on a real macOS 10.12.6 Mac): the update step and parts of the
// check then ran nothing. The app's own JavaScriptCore runs the JavaScript instead.
test('apps/mac: the scripts\' JavaScript runs in the app\'s own engine (--run-js), only its own programs, used by the check and the update step', () => {
  const host = read(path.join(MAC, 'src', 'QacJsHost.m'));
  assert.match(host, /@\{ @"helper": @"collect\/mac-update\/helper\.js",\s*@"extensions": @"collect\/mac-update\/extensions\.js" \}/, 'a fixed list of its own programs');
  assert.match(host, /\[\[NSBundle mainBundle\] resourcePath\]/, 'read from inside the app');
  assert.ok(!/argv\[2\]\]?\s*\]?\s*encoding|contentsOfFile:\s*name|stringByAppendingPathComponent:name/.test(host), 'never a path from the command line');
  assert.match(host, /\^bool\(NSString \*p\)/, 'yes/no reach JavaScript as true/false, not 1/0 (BOOL is a number on Intel Macs)');
  const main = read(path.join(MAC, 'src', 'QacMain.m'));
  const m = main.indexOf('int main(int argc');
  assert.ok(m >= 0 && main.indexOf('"--run-js"', m) > m && main.indexOf('"--run-js"', m) < main.indexOf('NSApplication', m), 'handled before any window starts');
  for (const f of ['helper.js', 'extensions.js']) {
    const t = read(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', f));
    assert.match(t, /var IS_HOST = !IS_NODE && typeof QacHost === 'object' && QacHost !== null;/, f);
    assert.match(t, /\} else if \(IS_HOST\) \{\n  readText = function \(p, max\) \{/, f + ': its own file functions');
  }
  const upd = read(path.join(ROOT, 'apps', 'core', 'collect', 'update-mac.sh'));
  assert.match(upd, /if \[ -z "\$JS_HOST" \] && \[ "\$\(osascript -l JavaScript "\$UI_DIR\/jxa-check\.js"/, 'JXA is needed only without the app\'s engine');
  assert.match(upd, /if \[ -n "\$JS_HOST" \]; then "\$JS_HOST" --run-js helper -o "\$out" "\$@"/);
  const chk = read(path.join(ROOT, 'apps', 'core', 'collect', 'assess-mac.sh'));
  assert.ok(!/osascript -l JavaScript "\$SCRIPT_DIR\/mac-update\/helper\.js"/.test(chk), 'the check runs helper.js through run_js');
  assert.ok(!/JS_END/.test(chk), 'the extension reader is a file of its own (the app can run only its own files)');
  assert.match(chk, /"\$JS_HOST" --run-js extensions "\$\{EXT_ARGS\[@\]\}"/);
  // Where JavaScript for Automation is broken but the app's engine is there, nothing is skipped or
  // reported as impossible: every jxa_bad use outside js_ok also needs no JS_HOST.
  chk.split('\n').forEach((line, i) => {
    if (!/jxa_bad/.test(line) || /^jxa_bad\(\)|^js_ok\(\)/.test(line)) return;
    assert.match(line, /\[ -z "\$JS_HOST" \] && jxa_bad/, 'assess-mac.sh line ' + (i + 1) + ': ' + line.trim());
  });
  assert.match(chk, /if \[ "\$QUICK" = "1" \] \|\| ! js_ok \|\| \[ "\$OFFLINE" = "1" \]; then/, 'program updates are looked up with the app\'s engine');
  for (const f of ['qac-update.sh', 'qac-check.sh']) assert.match(read(path.join(MAC, f)), /JSH="\$\(cd "\$RES\/\.\." 2>\/dev\/null && pwd -P\)\/MacOS\/Guard and Guide"[\s\S]*QAC_JS_HOST="\$JSH"/, f);
});

// macOS 10.12's awk (version 20070501) matches [[:cntrl:]] between every two characters: an empty
// proxy address came out as " " and the report said web traffic was redirected.
test('Mac scripts: no awk program uses [[:cntrl:]] (it is broken in the awk of macOS 10.12)', () => {
  const files = [];
  const walk = (d) => { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); if (e.isDirectory()) { if (e.name !== 'bin') walk(p); } else if (/\.sh$/.test(e.name)) files.push(p); } };
  walk(path.join(ROOT, 'apps', 'core', 'collect')); walk(path.join(ROOT, 'apps')); walk(path.join(ROOT, 'tools'));
  assert.ok(files.length > 5);
  for (const f of files) {
    read(f).split('\n').forEach((l, i) => {
      if (/\[\[:cntrl:\]\]/.test(l) && !/^\s*#/.test(l)) assert.ok(/^\s*\*?\[\[:cntrl:\]\]\*?\)|case |tr /.test(l) || !/gsub|sub\(|match\(|~ \/|split\(/.test(l), path.relative(ROOT, f) + ':' + (i + 1) + ' uses [[:cntrl:]] in awk');
    });
  }
});

test('apps/mac: --login-items finds and takes out only what was asked for (compiled and run on a Mac; only a made-up app)', { skip: process.platform !== 'darwin' && 'needs a Mac' }, () => {
  const src = read(path.join(SRC, 'QacLoginItems.m'));
  assert.match(src, /kLSSharedFileListNoUserInteraction \| kLSSharedFileListDoNotMountVolumes/, 'asks for nothing and connects no disk');
  assert.match(src, /\[args containsObject:ItemMark\(it\)\] && IsGone\(path\)/, 'only one that was found before, and only when its app is gone');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-login-'));
  try {
    write(path.join(dir, 'main.m'), '#import "Qac.h"\nint main(int argc, const char *argv[]) { return QLoginItems(argc, argv); }\n');
    const exe = path.join(dir, 'host');
    const c = spawnSync('clang', ['-fobjc-arc', '-mmacosx-version-min=10.12', '-Werror=unguarded-availability', '-Wno-deprecated-declarations', '-framework', 'Cocoa', '-I', SRC, path.join(SRC, 'QacLoginItems.m'), path.join(dir, 'main.m'), '-o', exe], { encoding: 'utf8' });
    assert.equal(c.status, 0, c.stderr);
    const go = (...args) => { const r = spawnSync(exe, ['--login-items', ...args], { encoding: 'utf8' }); return [r.status, r.stdout]; };
    write(path.join(dir, 'Nobody.app', 'Contents', 'Info.plist'), '');
    assert.deepEqual(go('find', path.join(dir, 'Nobody.app'), '/', '/Applications', ''), [0, ''], 'never a folder that is not an app');
    assert.deepEqual([go('remove', '1 Nobody at all'), go('remove'), go('find'), go('add', '/Applications/Safari.app')], [[0, ''], [2, ''], [2, ''], [2, '']]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('apps/mac: --run-js gives the same answers as node, writes files, and refuses other programs (compiled and run on a Mac)', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-jshost-'));
  try {
    const app = path.join(dir, 'T.app', 'Contents');
    write(path.join(app, 'Info.plist'), '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleExecutable</key><string>T</string><key>CFBundleIdentifier</key><string>test.qac.jshost</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>\n');
    for (const f of ['helper.js', 'extensions.js']) write(path.join(app, 'Resources', 'collect', 'mac-update', f), read(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', f)));
    write(path.join(dir, 'main.m'), '#import <Foundation/Foundation.h>\nint QRunJsHost(int argc, const char *argv[]);\nint main(int argc, const char *argv[]) { return QRunJsHost(argc, argv); }\n');
    fs.mkdirSync(path.join(app, 'MacOS'), { recursive: true });
    const exe = path.join(app, 'MacOS', 'T');
    const c = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Werror', '-mmacosx-version-min=10.12', '-Werror=unguarded-availability', '-framework', 'Foundation', '-framework', 'JavaScriptCore',
      '-arch', 'x86_64', '-arch', 'arm64', path.join(MAC, 'src', 'QacJsHost.m'), path.join(dir, 'main.m'), '-o', exe], { encoding: 'utf8' });
    assert.equal(c.status, 0, c.stderr);
    const runHost = (args, env) => spawnSync(exe, ['--run-js', ...args], { encoding: 'utf8', env: { ...process.env, ...(env || {}) } });
    const runNode = (file, args, env) => spawnSync(process.execPath, [path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', file), ...args], { encoding: 'utf8', env: { ...process.env, ...(env || {}) } });
    assert.equal(runHost(['check']).stdout, 'ok\n');
    if (fs.existsSync('/usr/bin/arch') && spawnSync('/usr/bin/arch', ['-x86_64', '/usr/bin/true']).status === 0) {
      assert.equal(spawnSync('/usr/bin/arch', ['-x86_64', exe, '--run-js', 'check'], { encoding: 'utf8' }).stdout, 'ok\n', 'Intel as well');
    }
    // helper.js: an update log read back (its mode 'log'), and a merge written to a file.
    const upd = path.join(dir, 'update.json');
    fs.writeFileSync(upd, JSON.stringify({ version: 1, runs: [{ startedAt: '2026-12-16T05:00:00Z', programs: [{ name: 'Zoom', action: 'update', result: 'done' }, { name: 'X', action: 'update', result: 'failed' }], steps: [] }] }));
    const st = runHost(['helper', 'log', upd]);
    assert.equal(st.status, 0, st.stderr);
    assert.equal(st.stdout, runNode('helper.js', ['log', upd]).stdout);
    assert.match(st.stdout, /"result":"failed"/);
    const runF = path.join(dir, 'run.json');
    fs.writeFileSync(runF, JSON.stringify({ startedAt: '2026-12-16T06:00:00Z', programs: [] }));
    const out = path.join(dir, 'merged.json');
    const mg = runHost(['helper', '-o', out, 'merge', upd, runF]);
    assert.equal(mg.status, 0, mg.stderr);
    assert.equal(read(out), runNode('helper.js', ['merge', upd, runF]).stdout, 'written as node prints it');
    assert.equal(runHost(['helper', 'log', path.join(dir, 'none.json')]).stdout, 'null\n');
    assert.equal(runHost(['helper', 'nosuchmode']).status, 1, 'a thrown error is exit 1');
    // extensions.js: a Firefox profile.
    const prof = path.join(dir, 'Profiles');
    write(path.join(prof, 'abc.default-release', 'extensions.json'), JSON.stringify({ schemaVersion: 35, addons: [{ id: 'one@example', type: 'extension', location: 'app-profile', active: true, version: '1.2', defaultLocale: { name: 'One' } }] }));
    const ex = runHost(['extensions', 'firefox', 'Mozilla Firefox', prof]);
    assert.equal(ex.status, 0, ex.stderr);
    assert.match(ex.stdout, /one@example/);
    assert.equal(ex.stdout.replace(/\n+$/, ''), runNode('extensions.js', ['firefox', 'Mozilla Firefox', prof]).stdout.replace(/\n+$/, ''));
    // Only its own programs.
    for (const bad of ['../../../etc/hosts', '/etc/hosts', 'helper.js', 'window', '']) {
      const r = runHost([bad]);
      assert.equal(r.status, 2, bad);
      assert.equal(r.stdout, '', bad);
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// Every change of the score has a named cause on the Mac's changes card, with the Windows words; and
// every tile names a second problem in its part ("Also: ..."), as the Windows tiles do.
test('apps/mac: the changes card names every cause of a score change, and every tile names a second problem', () => {
  const pages = read(path.join(SRC, 'QacPages.m'));
  const ba = between(pages, '// ---- before and after', '// ---- what needs your attention');
  for (const [key, dot, words] of [['better', 'pass', 'Better, with more to do: '], ['nowCounted', 'pass', 'Now in the score: '], ['worse', 'warn', 'Worse: '],
    ['leftAlone', 'info', 'Left as they are, by choice: '], ['notCounted', 'info', 'Not in the score this time: ']]) {
    assert.ok(ba.includes('for (id x in list(@"' + key + '")) if (QStr(x).length) [items addObject:@[@"' + dot + '", [@"' + words + '" stringByAppendingString:QStr(x)]]];'), key);
  }
  assert.ok(ba.includes('if (!items.count && sa == sb) [items addObject:@[@"info", @"Nothing changed"]];'), '"Nothing changed" never beside a score change');
  const win = read(path.join(ROOT, 'apps', 'windows', 'QacPages.ps1'));
  for (const w of ['Better, with more to do: ', 'Now in the score: ', 'Worse: ', 'Left as they are, by choice: ', 'Not in the score this time: ']) assert.ok(win.includes("'" + w + "'"), 'the Windows words: ' + w);
  // The model has a cause for every change: a drop with only a worse problem and checks not counted.
  const Engine = require('../apps/core/app/engine.js');
  const base = JSON.parse(read(path.join(ROOT, 'test', 'fixtures', 'samples', 'mac-2011-post.json')));
  const a = JSON.parse(JSON.stringify(base)), b = JSON.parse(JSON.stringify(base));
  b.collectedAt = '2026-12-20T10:00:00Z'; b.security.firewall = { enabled: false };
  const ch = Engine.reportModel([{ at: a.collectedAt, scan: a }, { at: b.collectedAt, scan: b }], []).changes;
  for (const k of ['fixed', 'newProblems', 'worse', 'better', 'leftAlone', 'notCounted', 'nowCounted']) assert.ok(Array.isArray(ch[k]), k);
  if (ch.scoreAfter !== ch.scoreBefore) assert.ok(['fixed', 'newProblems', 'worse', 'better', 'leftAlone', 'notCounted', 'nowCounted'].some((k) => ch[k].length), JSON.stringify(ch));
  // Tiles: the macOS and Protection tiles name the other problems too, as Storage does.
  const tiles = between(pages, '// ---- at a glance: four tiles', '// ---- before and after');
  assert.match(tiles, /sysMore = AlsoText\(BadOf\(sys\), sh\);/);
  assert.match(tiles, /secMore = AlsoText\(BadOf\(sec\), sh\);/);
  assert.match(tiles, /@\[@"monitor", @"macOS updates", sysV, sysW, sysMore\]/);
  assert.match(tiles, /@\[@"shield", @"Protection", secV, secW, secMore\]/);
  // A newer macOS the report calls good to know is not "Up to date" (as Windows: "Newer version available").
  assert.match(tiles, /\[QStr\(ol\[@"status"\]\) isEqualToString:@"info"\] && \[QStr\(ol\[@"detail"\]\) hasPrefix:@"Can upgrade to"\]\) \{ sysW = @"info"; sysV = @"Newer version available"; \}/);
  const s = JSON.parse(JSON.stringify(base)); Object.assign(s.os, { version: '15.1', productVersion: '15.1', build: '24B83' }); s.device.modelId = 'Mac15,3';
  const ol = Engine.reportModel([{ at: s.collectedAt, scan: s }], []).sections.find((x) => x.key === 'system').items.find((x) => x.id === 'os-latest');
  assert.deepEqual([ol.status, /^Can upgrade to/.test(ol.detail)], ['info', true], 'the engine\'s words the tile looks for: ' + ol.detail);
});

// The top of the sidebar (docs/DESIGN.md): the logo, beside it the app's name and just below it who
// made it, and under both, across the sidebar, what the app does. The Windows app's sizes and colours.
test('apps/mac: the top of the sidebar: a larger logo, the name with "by ColinG" just below it, then the line on what it does', () => {
  const rail = between(read(path.join(SRC, 'QacMain.m')), '- (void)makeRail:(CGFloat)h {', '- (void)navClicked:');
  // the logo: 54 points, 46 in a short window, as it was in the rail of icons; under the window's buttons
  assert.match(rail, /NSSize bs = narrow \? \[QBadge sizeFor:18\] : NSMakeSize\(tight \? 46 : 54, tight \? 46 : 54\);/);
  assert.match(rail, /initWithFrame:NSMakeRect\(narrow \? floor\(\(kQRailW - bs\.width\) \/ 2\) : 20, 54, bs\.width, bs\.height\)\];/);
  // the name, and who made it right under it, the two centred on the logo
  assert.match(rail, /NSTextField \*n = QLine\(rail, kName, QF\(19, YES\), QC\(kQInk\), tx, 54, tw, NSTextAlignmentLeft\);/);
  assert.match(rail, /NSTextField \*by = QLine\(rail, @"by ColinG", QF\(13, YES\), QC\(kQGreen\), tx, 54, tw, NSTextAlignmentLeft\);/);
  assert.match(rail, /\[n setFrameOrigin:NSMakePoint\(tx, 54 \+ floor\(\(bs\.height - n\.frame\.size\.height - by\.frame\.size\.height\) \/ 2\)\)\];\s*\[by setFrameOrigin:NSMakePoint\(tx, NSMaxY\(n\.frame\)\)\];/);
  // the line on what it does, under both, across the sidebar
  assert.match(rail, /@"Helps keep this Mac up to date and teaches you to stay safe online" attributes:@\{NSFontAttributeName: QF\(12\.5, NO\), NSForegroundColorAttributeName: QC\(0x667085\)/);
  assert.match(rail, /CGFloat gw = kQRailW - 18 - 12;/);
  assert.match(rail, /tag\.frame = NSMakeRect\(18, 54 \+ bs\.height \+ \(tight \? 8 : 12\), gw, /);
});

test('apps/mac: clear space under the sidebar\'s name and tagline before the pages (as on Windows), still fitting a short window', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const rail = between(main, '- (void)makeRail:(CGFloat)h {', '- (void)navClicked:');
  // 18 points more than before (24) under the tagline; 6 more (14) in a window under 700 high, where
  // the list and the version must still fit in 560
  assert.match(rail, /y = NSMaxY\(tag\.frame\) \+ \(tight \? 20 : 42\);/);
  // the rail of icons (no name or tagline) is as it was
  assert.match(rail, /CGFloat y = 54 \+ bs\.height \+ \(tight \? 14 : 24\);/);
  // the version stays at the foot, whatever the height (nothing else is placed there)
  assert.match(rail, /v\.autoresizingMask = NSViewMinYMargin;\s*self\.railVersion = v;\s*\[self placeContact\];\s*\}\s*$/);
  // Above the version the studio, with the year of this version's release day; not in the rail of icons.
  assert.match(rail, /NSTextField \*st = narrow \? nil : QLine\(rail, QStudioLine\(QAC_RELEASE_DATE\), QF\(12, NO\), QC\(0x667085\), 22, h - 24 - 16 - 18, kQRailW - 44, NSTextAlignmentLeft\);\s*st\.autoresizingMask = NSViewMinYMargin;\s*self\.railStudio = st;/);
  assert.match(main, /BOOL full = words\.length && !self\.railBusy\.hidden && NSMaxY\(r\) \+ 8 > NSMinY\(\(self\.railStudio \?: self\.railVersion\)\.frame\);\s*self\.railStudio\.hidden = full;\s*self\.railVersion\.hidden = full;/, 'the words of a running check take the place of both');
});

// "Need a hand?" (docs/DESIGN.md; the words, the file and what may be typed: qac-contact.test.js).
test('apps/mac: "Need a hand?": the card over the version, or a small sign where it has no room; Settings changes it at once', () => {
  const main = read(path.join(SRC, 'QacMain.m')), c = read(path.join(SRC, 'QacContact.m')), h = read(path.join(SRC, 'Qac.h'));
  // read once as the app starts, before the window is made; the sidebar places it, also when its height changes
  assert.match(main, /self\.contactInfo = \[self readContact\];\s*\[self makeMenus\];\s*\[self makeWindow\];/);
  assert.match(main, /rail\.onLayout = \^\{ \[me placeContact\]; \};/);
  assert.match(main, /QSetText\(self\.railBusy, [^\n]*\);\s*\[self contactBesideBusy\];/, 'the words of a running check come first');
  const place = between(c, '- (void)placeContact {', '\n}\n');
  assert.match(place, /if \(!self\.contactInfo \|\| !self\.railView \|\| !self\.railVersion\) return;/, 'nothing when no one is set');
  assert.match(place, /CGFloat gap = MIN\(24, foot - list - 12 - v\.frame\.size\.height\);\s*if \(gap >= 10\) [^\n]*\n\s*else v = nil;/, 'the card only with room for it under the pages');
  assert.match(place, /if \(!v\) \{\s*v = \[self contactSignView\];/);
  const sign = between(c, '- (QCard *)contactSignView {', '\n}\n');
  for (const s of ['s.toolTip = tip;', '[s setAccessibilityElement:YES];', '[s setAccessibilityRole:NSAccessibilityStaticTextRole];', '[s setAccessibilityLabel:tip];', '[s setAccessibilityChildren:@[]];']) assert.ok(sign.includes(s), s);
  // easy to read before small: one line, then two broken after the "@", at 12 or more; only then down to 10
  const fit = between(c, 'static NSString *EmailFit(', '\n}\n');
  assert.match(fit, /@\[@\[@14, @13\.5, @13, @12\.5, @12\], @\[@11\.5, @11, @10\.5, @10\]\]/);
  assert.ok(fit.indexOf('return mail;') < fit.indexOf('return two;'));
  // Settings: one line of plain text in each box, an address too long is refused rather than cut short
  const box = between(c, '@interface QOneLine', '// ------------------------------------------------------------------ the sidebar');
  for (const s of ['f.allowsEditingTextAttributes = NO;', 'f.importsGraphics = NO;', 'f.cell.usesSingleLineMode = YES;', 'f.cell.sendsActionOnEndEditing = NO;']) assert.ok(box.includes(s), s);
  assert.match(c, /Box\(c, name, @"Name", 60, [\s\S]*Box\(c, email, @"Email address", 300, /);
  assert.match(c, /if \(self\.contactInfo\) QBtn\(c, @"Remove", 1, self, @selector\(contactRemove:\)/, 'Remove only when someone is set');
  assert.match(between(c, '- (void)contactChanged {', '\n}\n'), /self\.contactInfo = \[self readContact\];[\s\S]*\[self placeContact\];\s*\[self fitWindow\];/, 'at once, the list tighter when the card needs the room');
  assert.match(between(c, '- (void)contactSay:', '\n}\n'), /\[self announce:t\];/, 'VoiceOver says the note');
  assert.match(between(main, '- (void)announce:', '\n}\n'), /NSAccessibilityAnnouncementRequestedNotification/);
  assert.match(h, /@interface QApp \(Contact\)/);
  // test control: through the page's own boxes and buttons
  assert.match(main, /if \(\[self contactTest:s\]\) continue;/);
  assert.match(c, /self\.contactEmailBox\.stringValue = p\[1\];\s*\[self contactSave:nil\];/);
});

// About (2.6.3): a small "About" at the end of Settings' footer line, and the app menu's "About Guard
// & Guide", open one sheet: its title the app's name "for Mac" (2.7.0), the app's name, its version and release day, what it does, that
// the checks stay on this Mac, then who made it (names only, centred on two lines of their own), and
// Close. No email, phone or web address.
test('apps/mac: About: a small button at the end of the Settings footer and the app menu open one sheet, with exactly its words', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const pages = read(path.join(SRC, 'QacPages.m'));
  const h = read(path.join(SRC, 'Qac.h'));
  // the release day sits right after the version, written by tools/set-version.js
  assert.match(h, /#define QAC_VERSION @"\d+\.\d+\.\d+"\n\/\/ [^\n]*\n#define QAC_RELEASE_DATE @"\d{4}-\d{2}-\d{2}"\n/);
  // Settings: the footer line, then a small teal word-only "About" at its end
  const foot = between(pages, '  // a small "About" at the end of the footer line', '[self endColumn:');
  assert.match(foot, /NSButton \*ab = WordButton\(col, @"About", self, @selector\(aboutPressed:\), y - 1\);/);
  assert.match(foot, /\[ab setFrameOrigin:NSMakePoint\(QW - ab\.frame\.size\.width, y - 1\)\];/, 'at the end of the line');
  const words = between(pages, 'static NSButton *WordButton(', '\n}\n');
  assert.match(words, /b\.bordered = NO;[\s\S]*initWithString:title attributes:@\{NSFontAttributeName: QF\(13, YES\), NSForegroundColorAttributeName: QC\(kQGreen\)\}\]/);
  assert.match(foot, /QLine\(col, @"Made to help keep your Mac safe and up to date", QF\(13, NO\), QC\(kQText4\), QW - 404 - ab\.frame\.size\.width - 12, y, 400, NSTextAlignmentRight\);/, 'the footer words end before it');
  // the app menu: "About Guard & Guide" first, the same sheet (never the standard panel)
  assert.match(main, /static NSString \*const kName = @"Guard & Guide";/);
  assert.match(main, /\[appMenu addItemWithTitle:\[@"About " stringByAppendingString:kName\] action:@selector\(aboutPressed:\) keyEquivalent:@""\]\.target = self;\s*\[appMenu addItem:\[NSMenuItem separatorItem\]\];\s*self\.settingsItem = /);
  assert.ok(!main.includes('orderFrontStandardAboutPanel'), 'never the standard About panel');
  // the sheet: its own small one (an alert's words are not centred before macOS 11), every line
  // centred, the icon on top, Close (Return or Escape)
  const about = between(main, '- (void)aboutPressed:(id)s {', '\n}\n');
  assert.match(about, /if \(!self\.win \|\| self\.win\.attachedSheet\) return;/, 'never over another question');
  assert.match(about, /NSString \*line = QAboutVersion\(QAC_RELEASE_DATE\);/);
  assert.deepEqual([...between(about, 'NSArray *texts = @[', '];').matchAll(/(line|@"([^"]*)")(?=,|\s*$|\])/g)].map((m) => m[2] || m[1]), [' for Mac', 'line',
    'Checks this Mac, helps keep it up to date, and teaches how to stay safe online.', 'Your checks stay on this Mac. They are never sent anywhere.',
    'It has no ads and nothing to buy. No one from Guard & Guide will ever call you.',
    'It works with the protection this Mac already has. It is not an antivirus, and it is not made by Apple.',
    'Free to use and share, under the MIT License.', 'Made by ColinG', 'Craft and Logic Studio'], 'its words, exactly, in this order');
  assert.match(about, /NSImageView \*icon = \[NSImageView imageViewWithImage:\[NSApp applicationIconImage\]\];/);
  for (let k = 0; k < 9; k++) assert.match(about, new RegExp('NSTextField \\*t' + k + ' = AboutLine\\(v, texts\\[' + k + '\\],'), 'line ' + k + ' is a centred line');
  assert.match(about, /NSTextField \*t6 = AboutLine\(v, texts\[6\], QF\(13, NO\), QC\(kQText3\), NSMaxY\(t5\.frame\) \+ 10, iw\);/, 'the licence: a secondary line under the others');
  assert.match(about, /NSTextField \*t7 = AboutLine\(v, texts\[7\], QF\(14, YES\), QC\(kQText2\), NSMaxY\(t6\.frame\) \+ 20, iw\);/, 'who made it: a line of its own, a little apart, semibold');
  assert.match(about, /NSTextField \*t8 = AboutLine\(v, texts\[8\], QF\(13, NO\), QC\(kQText4\), NSMaxY\(t7\.frame\) \+ 3, iw\);/, 'the credit: just under it');
  assert.match(about, /self\.aboutCredit = t8;/);
  assert.match(about, /QButton \*b = QBtn\(v, @"Close", 0, self, @selector\(aboutClose:\), 0, NSMaxY\(t8\.frame\) \+ 22\);\s*\[b setFrameOrigin:NSMakePoint\(floor\(\(w - b\.frame\.size\.width\) \/ 2\), b\.frame\.origin\.y\)\];\s*b\.keyEquivalent = @"\\r";/);
  assert.equal((about.match(/QBtn\(/g) || []).length, 1, 'one button');
  assert.match(about, /\[self openSheet:v name:/);
  assert.match(between(main, '- (void)openSheet:', '\n}\n'), /\[self\.win beginSheet:p completionHandler:/, 'a sheet on the window');
  const line = between(main, 'static NSTextField *AboutLine(', '\n}\n');
  assert.match(line, /ps\.alignment = NSTextAlignmentCenter;/);
  assert.match(line, /t\.selectable = NO;/);
  assert.match(line, /t\.frame = NSMakeRect\(24, y, w, ceil\(sz\.height\)\);/, 'as wide as the sheet less equal sides (380 - 2 x 24)');
  assert.match(about, /CGFloat w = 380, iw = w - 48;/);
  assert.doesNotMatch(line, /NSLink|allowsEditingTextAttributes = YES/, 'never a link');
  assert.match(main, /@implementation QAboutPanel\s*- \(BOOL\)canBecomeKeyWindow \{ return YES; \}\s*- \(void\)cancelOperation:\(id\)s \{ if \(self\.sheetParent\) \[self\.sheetParent endSheet:self\]; \}/, 'Escape closes it');
  assert.match(main, /- \(void\)aboutClose:\(id\)s \{ if \(self\.aboutSheet\) \[self\.win endSheet:self\.aboutSheet\]; \}/);
  // the version line: "Version X.Y.Z, released 20 December 2026", in English, from the day's text
  const ver = between(main, 'static NSString *QAboutVersion(NSString *day) {', '\n}\n');
  assert.match(ver, /NSString \*v = @"Version " QAC_VERSION;/, 'the app\'s own version, never typed in');
  assert.match(ver, /fi\.locale = \[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"\];/);
  assert.match(ver, /fi\.dateFormat = @"yyyy-MM-dd";\s*fi\.lenient = NO;/);
  assert.match(ver, /if \(!d \|\| !\[\[fi stringFromDate:d\] isEqualToString:day\]\) return v;/, 'not a real day: the version alone');
  assert.match(ver, /fo\.dateFormat = @"d MMMM yyyy";\s*return \[NSString stringWithFormat:@"%@, released %@", v, \[fo stringFromDate:d\]\];/);
  // who made it by name only: no email, phone number or web address, and no link
  for (const s of [about, ver]) assert.doesNotMatch(s.replace(/@"/g, '"'), /https?:|www\.|\.(ca|com|org|net)\b|[\w.-]+@[\w-]+|\d{3}[- .]\d{4}|NSLink|openURL/i);
  // test control: "about" opens it; state shows its words
  assert.match(main, /\/\/   about   open the About sheet/);
  assert.match(main, /else if \(\[s isEqualToString:@"about"\]\) \[self aboutPressed:nil\];/);
  assert.match(main, /\[o appendFormat:@"about=%@ \| Close\\naboutcredit=centred=%d x=%\.0f w=%\.0f sheet=%\.0f\\n", \[self\.aboutTexts componentsJoinedByString:@" \| "\],/);
});

test('apps/mac: About\'s version line: the release day in English, or the version alone when the day is not real (compiled and run on a Mac)', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const fn = between(main, 'static NSString *QAboutVersion(NSString *day) {', '\n}\n') + '\n}\n';
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-about-'));
  try {
    fs.writeFileSync(path.join(dir, 'v.m'), '#import <Foundation/Foundation.h>\n#define QAC_VERSION @"9.8.7"\n' + fn +
      'int main(void) {\n  @autoreleasepool {\n' +
      '    for (NSString *d in @[@"2026-12-20", @"2027-01-05", @"2026-02-30", @"2026-13-01", @"20-12-2026", @"2026-12-2", @"", @"soon"]) printf("%s\\n", QAboutVersion(d).UTF8String);\n' +
      '    printf("%s\\n%s\\n", QAboutVersion(nil).UTF8String, QAboutVersion((NSString *)@1).UTF8String);\n' +
      '  }\n  return 0;\n}\n');
    const c = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Werror', '-mmacosx-version-min=10.12', '-Werror=unguarded-availability', '-framework', 'Foundation', path.join(dir, 'v.m'), '-o', path.join(dir, 'v')], { encoding: 'utf8' });
    assert.equal(c.status, 0, c.stderr);
    for (const lang of ['en_CA.UTF-8', 'fr_CA.UTF-8']) {
      const r = spawnSync(path.join(dir, 'v'), [], { encoding: 'utf8', env: Object.assign({}, process.env, { LANG: lang, AppleLanguages: '(fr)' }) });
      assert.equal(r.status, 0, r.stderr);
      assert.deepEqual(r.stdout.trim().split('\n'), ['Version 9.8.7, released 20 December 2026', 'Version 9.8.7, released 5 January 2027',
        'Version 9.8.7', 'Version 9.8.7', 'Version 9.8.7', 'Version 9.8.7', 'Version 9.8.7', 'Version 9.8.7', 'Version 9.8.7', 'Version 9.8.7'], lang);
    }
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('apps/mac: the studio line above the version has the year of the release day, or no year when the day is not good (compiled and run on a Mac)', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const fn = between(main, 'static NSString *QStudioLine(NSString *day) {', '\n}\n') + '\n}\n';
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-studio-'));
  try {
    fs.writeFileSync(path.join(dir, 's.m'), '#import <Foundation/Foundation.h>\n' + fn +
      'int main(void) {\n  @autoreleasepool {\n' +
      '    for (NSString *d in @[@"2026-12-23", @"2027-01-05", @"", @"soon", @"23-12-2026", @"2026-12-2"]) printf("%s\\n", QStudioLine(d).UTF8String);\n' +
      '    printf("%s\\n%s\\n", QStudioLine(nil).UTF8String, QStudioLine((NSString *)@1).UTF8String);\n' +
      '  }\n  return 0;\n}\n');
    const c = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Werror', '-mmacosx-version-min=10.12', '-Werror=unguarded-availability', '-framework', 'Foundation', path.join(dir, 's.m'), '-o', path.join(dir, 's')], { encoding: 'utf8' });
    assert.equal(c.status, 0, c.stderr);
    const r = spawnSync(path.join(dir, 's'), [], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.stdout.trim().split('\n'), ['2026 Craft and Logic Studio', '2027 Craft and Logic Studio', ...Array(6).fill('Craft and Logic Studio')]);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('apps/mac: work in progress follows itself (Updates, its search, the check), never against the person\'s own scrolling', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const upd = read(path.join(SRC, 'QacUpdates.m'));
  const pages = read(path.join(SRC, 'QacPages.m'));
  // the person's scrolling is seen as it happens: live scrolling (trackpad, scroll bar), the wheel
  // over the page, the keys that scroll (not typing in a box); the app's own scrolling is none of these
  assert.match(main, /@\[NSScrollViewWillStartLiveScrollNotification, NSScrollViewDidLiveScrollNotification, NSScrollViewDidEndLiveScrollNotification\]\)\s*\[\[NSNotificationCenter defaultCenter\] addObserver:self selector:@selector\(followLive:\) name:n object:self\.scroll\];/);
  assert.match(main, /addLocalMonitorForEventsMatchingMask:NSEventMaskScrollWheel \| NSEventMaskKeyDown handler:\^NSEvent \*\(NSEvent \*e\) \{\s*\[fme followSaw:e\];\s*return e;/);
  const f = between(main, 'static const double kQFollowWait = 15;', '// A builder is done: the column is y tall.');
  assert.match(f, /- \(void\)followUserScrolled \{\s*self\.followUserAt = \[\[NSDate date\] timeIntervalSince1970\];\s*self\.followPaused = YES;\s*\}/);
  assert.match(f, /self\.followLiveOn = !\[n\.name isEqualToString:NSScrollViewDidEndLiveScrollNotification\];\s*\[self followUserScrolled\];/);
  assert.match(f, /if \(NSPointInRect\(\[self\.scroll convertPoint:e\.locationInWindow fromView:nil\], self\.scroll\.bounds\)\) \[self followUserScrolled\];/);
  assert.match(f, /if \(\[self\.win\.firstResponder isKindOfClass:\[NSText class\]\]/);
  const ap = between(f, '- (void)followApply {', '\n}\n');
  // nothing moves while they scroll (a scroll bar held still too)
  assert.match(ap, /if \(\(self\.followLiveOn && idle < 30\) \|\| idle < 0\.5\) return;/);
  // after they scrolled away it waits: until the working row is back in view, or 15 s without scrolling
  assert.match(ap, /if \(self\.followPaused && \(idle >= kQFollowWait \|\| \[self followShown\]\)\) self\.followPaused = NO;\s*if \(self\.followPaused \|\| idle < 1\.0 \|\| \(!v && self\.followEndDone\)\) return;/);
  assert.match(f, /return \(NSMinY\(r\) >= NSMinY\(b\) && NSMaxY\(r\) <= NSMaxY\(b\)\) \|\| b\.origin\.y >= maxY - 1;/, 'the whole row in view, or the foot of the page');
  // just enough to show the row (with a little room); at the end the result at the top, once
  assert.match(ap, /if \(NSMaxY\(r\) \+ 16 > y \+ b\.size\.height\) y = NSMaxY\(r\) \+ 16 - b\.size\.height;\s*if \(NSMinY\(r\) - 16 < y\) y = NSMinY\(r\) - 16;/);
  assert.match(ap, /\} else \{\s*y = 0;\s*self\.followEndDone = YES;\s*\}/);
  assert.match(ap, /\[cv scrollToPoint:NSMakePoint\(b\.origin\.x, y\)\];\s*\[self\.scroll reflectScrolledClipView:cv\];/);
  // one helper: each drawing says again what to follow (a new screen starts with nothing waiting on
  // the person), and the page follows after each drawing and every tick
  const rb = between(main, '- (void)rebuild {', '// ---- Work in progress follows itself');
  assert.match(rb, /self\.followView = nil;\s*self\.followKey = nil;\s*if \(self\.entering\) \{ self\.followPaused = NO; self\.followUserAt = 0; self\.followEndDone = NO; \}\s*for \(NSView \*v in \[self\.col\.subviews copy\]\)/);
  assert.match(rb, /\[self followApply\];\s*if \(self\.entering\) QEnterColumn/);
  assert.match(between(main, '- (void)tick {', '\n}\n'), /\[self followApply\];/);
  assert.match(upd, /if \(run && i \+ 1 == current\) \[self followRow:r key:\[NSString stringWithFormat:@"work %ld", \(long\)i\]\];/);
  assert.match(upd, /if \(ended\) \[self followRow:nil key:@"work end"\];/);
  assert.match(upd, /\{ row\.fill = QC\(0xF9FAFB\); \[self followRow:row key:\[NSString stringWithFormat:@"look %ld", \(long\)i\]\]; \}/);
  assert.match(pages, /\{ r\.fill = QC\(0xF9FAFB\); \[self followRow:r key:\[NSString stringWithFormat:@"check %ld", \(long\)i\]\]; \}/);
  assert.match(pages, /\[self followRow:nil key:@"check end"\];/);
  assert.ok(!/scrollToPoint|scrollRectToVisible/.test(upd + pages), 'no copies of the scrolling in the pages');
  // test control: "scroll Y" is the person scrolling; state shows what is followed
  assert.match(main, /\[s hasPrefix:@"scroll "\]\) \{ \[self followUserScrolled\];/);
  assert.match(main, /follow=%@ paused=%d live=%d idle=%\.0f y=%\.0f view=%\.0f-%\.0f row=%@/);
});

// ------------------------------------------------------------------ words, the reminder, the keyboard
test('apps/mac: the exact words of the sidebar, Privacy, How the score works, Homebrew and the Trash', () => {
  const main = read(path.join(SRC, 'QacMain.m')), pages = read(path.join(SRC, 'QacPages.m')), upd = read(path.join(SRC, 'QacUpdates.m'));
  for (const [src, w] of [
    [main, 'by ColinG'],
    [main, 'Helps keep this Mac up to date and teaches you to stay safe online'],
    [pages, 'Your checks stay on this Mac and are never sent anywhere, not even to the makers of this app.'],
    [pages, 'What a check notes: this Mac\'s name, model and serial number; its macOS version, drives, battery and security settings; its accounts and when they were last used; its apps; its Wi-Fi and network settings; its backup; and, from its web browsers, only their add-ons, search engine and the websites allowed to send notifications.'],
    [pages, 'It never reads your documents, photos, email, saved passwords, browsing history or cookies. It uses the internet only to look for the updates and to get the ones you choose, from Apple and the makers of your apps.'],
    [main, 'The score is Guard & Guide\'s own. It does not come from Apple.'],
    [main, 'A: 90 to 100. B: 80 to 89. C: 65 to 79. D: 50 to 64. F: below 50.'],
    [upd, 'Homebrew is a free program that installs and updates apps. It is made by volunteers, not by Apple or by Guard & Guide. This downloads its newest version (about 150 MB) and installs it. macOS asks for the Mac\'s password.'],
    [upd, 'Removed apps go to the Trash, except apps that Homebrew installed: those are deleted.']
  ]) assert.ok(src.includes('@"' + w + '"') || src.includes(w + '"'), w);
  // How the score works: from the report and from the Help menu; its grades are the engine's
  assert.ok(pages.includes('@"How the score works", self, @selector(scorePressed:)') && main.includes('addItemWithTitle:@"How the score works" action:@selector(scorePressed:)'));
  assert.match(main, /QCard \*tile = [\s\S]{0,700}\[tile setAccessibilityElement:YES\];[^\n]*\n[^\n]*NSAccessibilityStaticTextRole\];\n\s*\[tile setAccessibilityValue:grades\[i\]\];\n\s*\[tile setAccessibilityChildren:@\[\]\];/, 'VoiceOver reads each grade with its range');
  assert.ok(read(path.join(ROOT, 'apps', 'core', 'app', 'engine.js')).includes("pct >= 90 ? 'A' : pct >= 80 ? 'B' : pct >= 65 ? 'C' : pct >= 50 ? 'D' : 'F'"), 'when the grades change, the words must too');
});

test('apps/mac: the reminder is a short program of its own: its notice shows over the app that is open, and Check now goes to this copy of it', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const remind = between(main, '- (int)remind {', '\n}\n'), open = between(main, '- (void)openApp:(BOOL)check {', '\n}\n');
  assert.ok(remind.indexOf('return 0;') < remind.indexOf('[NSApplication sharedApplication]'), 'nothing starts when there is nothing to say');
  assert.match(remind, /if \(!\[self remindNow\]\) return 0;/);
  assert.match(main, /- \(BOOL\)remindNow \{[^}]*return \[st\[@"reminder"\] boolValue\] && !QRecentCheck\(/);
  assert.match(remind, /\[NSApp finishLaunching\];[^\n]*\n\s*NSModalResponse r = \[self remindNotice\];/, 'only then VoiceOver can read the notice');
  // while it waits for an answer the app can be opened (macOS takes the notice's process for it), and the Mac can restart
  const notice = between(main, '- (NSModalResponse)remindNotice {', '\n}\n');
  assert.match(notice, /a\.window\.preventsApplicationTerminationWhenModal = NO;[\s\S]*@selector\(reopened:reply:\) forEventClass:kCoreEventClass andEventID:kAEReopenApplication\];[\s\S]*r = \[a runModal\];/);
  // it can stay open for days: once a minute it goes when it is no longer needed (and opens nothing), or its days are put right
  assert.match(notice, /timerWithTimeInterval:60 repeats:YES[\s\S]*gone = !\[self remindNow\];\s*if \(gone\) \[NSApp abortModal\];\s*else if [^\n]* a\.informativeText = \[self remindText\];/);
  assert.match(notice, /addTimer:look forMode:NSModalPanelRunLoopMode\][\s\S]*\[look invalidate\];\s*return gone \? NSAlertSecondButtonReturn : r;/);
  assert.match(main, /- \(void\)reopened:[^\n]*\{ \[NSApp abortModal\]; \}/);
  assert.match(remind, /if \(r == NSAlertFirstButtonReturn \|\| r == NSModalResponseAbort\) \[self openApp:r == NSAlertFirstButtonReturn\];/);
  assert.match(open, /@\[@"-n", @"-a", b\.bundlePath\] arrayByAddingObjectsFromArray:check \? @\[@"--args", @"--check"\] : @\[\]\]/, 'a new copy: open alone would find the notice\'s process again');
  assert.match(open, /bundleURL\.path\.stringByResolvingSymlinksInPath isEqualToString:b\.bundlePath\.stringByResolvingSymlinksInPath/);
  assert.match(open, /postNotificationName:kCheckNow object:b\.bundlePath\.stringByResolvingSymlinksInPath/);
  assert.match(main, /selector:@selector\(checkNow:\) name:kCheckNow object:\[NSBundle mainBundle\]\.bundlePath\.stringByResolvingSymlinksInPath\]/, 'another copy of the app is not told');
  assert.match(between(main, '- (void)checkNow:', '\n}\n'), /if \(!self\.win\.attachedSheet\) \[self startCheck:NO thenUpdates:NO\];/, 'a question on the window is answered first');
  // Settings says when macOS did not take it, and the switch shows what is true
  assert.match(read(path.join(SRC, 'QacPages.m')), /self\.saveFailed/);
});

test('apps/mac: the keyboard and VoiceOver reach what a click does; the Mac stays awake while it works', () => {
  const ui = read(path.join(SRC, 'QacUI.m')), main = read(path.join(SRC, 'QacMain.m'));
  for (const c of ['QRow', 'QButton', 'QNav', 'QSwitch']) {
    const body = between(ui, '@implementation ' + c, '\n@end');
    assert.match(body, /acceptsFirstResponder \{ return self\.(action|isEnabled) && !ByMouse\(\); \}/, c + ': reached with Tab, and a click takes the keyboard from nothing');
    assert.match(body, /KeyRing\(|drawFocusRingMask/, c + ': shows where the keyboard is');
  }
  for (const c of ['QRow', 'QButton', 'QNav']) assert.match(between(ui, '@implementation ' + c, '\n@end'), /- \(void\)keyDown:\(NSEvent \*\)e \{\s*if \([^\n]*!PressKey\(e\)\) \[super keyDown:e\];\s*else if \(!e\.isARepeat\)/, c + ': Space and Return press it once');
  assert.match(main, /\[self\.railBusy\.cell setAccessibilityElement:words\.length > 0\];/, 'the sidebar\'s empty line is no stop for VoiceOver');
  assert.match(between(ui, 'static void RowWords(', '\n}\n'), /x\.isAccessibilityElement \? x\.accessibilityLabel : nil/, 'a plain view asked for its label leaves the row without a name for VoiceOver');
  // a new day (told on any thread) and Increase contrast draw again what they change; the window menu's usual items
  assert.match(main, /selector:@selector\(dayChanged:\) name:NSCalendarDayChangedNotification object:nil\]/);
  assert.match(between(main, '- (void)dayChanged:', '\n}\n'), /dispatch_async\(dispatch_get_main_queue\(\), \^\{\s*if \(!\[self isBusy\] && \[@\[@"home", @"overview", @"history"\] containsObject:self\.curPage\]\) \[self rebuild\];/);
  assert.match(main, /selector:@selector\(contrastChanged:\)\s*name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification/);
  assert.match(main, /- \(void\)contrastChanged:\(NSNotification \*\)n \{ Redraw\(self\.win\.contentView\); \}/);
  assert.match(between(ui, 'Edge(', '\n}\n'), /accessibilityDisplayShouldIncreaseContrast/);
  for (const w of ['@"Hide Others" action:@selector(hideOtherApplications:)', '@"Zoom" action:@selector(performZoom:)']) assert.ok(main.includes(w), w);
  assert.match(between(main, '- (void)keepAwake {', '\n}\n'), /self\.checkRunning \|\| \(self\.updWorking && !self\.updEnded\)[\s\S]*beginActivityWithOptions:NSActivityUserInitiated[\s\S]*endActivity:_awake/);
});

test('apps/mac: a failed check is tried again from its own page; the update step tells when it ended', () => {
  const main = read(path.join(SRC, 'QacMain.m')), pages = read(path.join(SRC, 'QacPages.m')), upd = read(path.join(SRC, 'QacUpdates.m'));
  // (the check can follow updates that were just made, so these words are about the check alone)
  assert.match(pages, /if \(failed\) \[self setBarText:@"The check only looks\. It changed nothing on your Mac\." main:@"Try again" mainOn:YES second:/);
  assert.match(main, /isEqualToString:@"checking"\] && self\.checkFailed\) \{/);
  assert.ok(upd.includes('[@"Finished " stringByAppendingString:Str(end[@"at"])]'), 'the time it ended, not the time it is now');
  // offline, then online: only while the choices are there does the page wait to start them
  assert.match(upd, /self\.updStarting = self\.D != nil;/);
});

// ------------------------------------------------------------------ the app's own code, asked on a Mac
// Its sources are built once with a small program that answers questions (JSON in, JSON out); nothing is shown.
const macOnly = process.platform !== 'darwin' && 'needs a Mac (clang)';
const PROBE = `#undef main
#import "Qac.h"
#import <PDFKit/PDFKit.h>
@interface Presses : NSObject
@property NSInteger n;
@end
@implementation Presses
- (void)press:(id)s { self.n++; }
@end
// A list that counts the times it is opened and does not open: nothing shows.
static int gOpened;
@interface CountCell : NSPopUpButtonCell
@end
@implementation CountCell
- (BOOL)trackMouse:(NSEvent *)e inRect:(NSRect)r ofView:(NSView *)v untilMouseUp:(BOOL)up { gOpened++; return YES; }
@end
static NSTask *Bash(NSString *line) {
  NSTask *t = [[NSTask alloc] init];
  t.launchPath = @"/bin/bash"; t.arguments = @[@"-c", line];
  [t launch];
  return t;
}
@interface QApp (Probe)
- (void)takeOldData;
- (void)updLine:(NSDictionary *)m raw:(NSString *)raw;
- (NSDictionary *)buildPlan;
- (void)applyBrewChoice;
- (NSAlert *)confirmAlert;
- (NSString *)remindText;
- (BOOL)isShort:(NSSize)s;
- (CGFloat)railFor:(NSSize)s;
- (void)makeRail:(CGFloat)h;
- (BOOL)runsIn:(NSString *)dir;
@end
// What each row of a list offers: its choices (the chosen one in brackets), and its buttons.
static void Rows(NSView *v, NSMutableArray *rows) {
  for (NSView *x in v.subviews) {
    if ([x isKindOfClass:[QRow class]]) {
      NSMutableArray *o = [NSMutableArray array];
      for (NSView *y in x.subviews) {
        if ([y isKindOfClass:[QChoices class]]) for (NSInteger k = 0; k < ((QChoices *)y).segmentCount; k++) [o addObject:[NSString stringWithFormat:k == ((QChoices *)y).selectedSegment ? @"(%@)" : @"%@", ((QChoices *)y).names[k]]];
        else if ([y isKindOfClass:[NSButton class]]) [o addObject:[(NSButton *)y accessibilityLabel] ?: ((NSButton *)y).title];
      }
      for (NSMenuItem *it in x.menu.itemArray) [o addObject:[@"menu: " stringByAppendingString:it.title]];
      for (NSView *y in x.subviews) for (NSView *z in x.subviews) if (y != z && [y isKindOfClass:[NSControl class]] && ![y isKindOfClass:[NSTextField class]] && NSIntersectsRect(y.frame, z.frame)) [o addObject:[NSString stringWithFormat:@"OVER %@ %@", y.class, z.class]];
      [rows addObject:o];
    }
    Rows(x, rows);
  }
}
// The words of a page, and those that do not fit in their place.
static void Words(NSView *v, NSMutableArray *all, NSMutableArray *cut) {
  for (NSView *x in v.subviews) {
    if (x.hidden) continue;
    if ([v isKindOfClass:[QCard class]] && (NSMaxY(x.frame) > v.bounds.size.height + 1 || NSMaxX(x.frame) > v.bounds.size.width + 1)) [cut addObject:[NSString stringWithFormat:@"outside its card: %@ %@", x.class, NSStringFromRect(x.frame)]];
    NSTextField *t = [x isKindOfClass:[NSTextField class]] && !((NSTextField *)x).editable ? (NSTextField *)x : nil;
    if (t) {
      NSSize z = [t.cell cellSizeForBounds:NSMakeRect(0, 0, t.cell.wraps ? t.frame.size.width : 100000, 100000)];
      if (z.width > t.frame.size.width + 1 || z.height > t.frame.size.height + 1) [cut addObject:t.stringValue];
      [all addObject:t.stringValue];
    } else if ([x isKindOfClass:[NSButton class]]) [all addObject:[NSString stringWithFormat:@"[%@]", ((NSButton *)x).title]];
    Words(x, all, cut);
  }
}
// Where a part of the sidebar shows: a label only as far as its words go.
static NSRect Shown(NSView *x) {
  NSRect r = x.frame;
  if (![x isKindOfClass:[NSTextField class]]) return r;
  CGFloat w = MIN(r.size.width, ceil([((NSTextField *)x).cell cellSizeForBounds:NSMakeRect(0, 0, r.size.width, 100000)].width));
  if (((NSTextField *)x).alignment == NSTextAlignmentCenter) r.origin.x += floor((r.size.width - w) / 2);
  r.size.width = w;
  return r;
}
int main(int argc, const char *argv[]) {
  @autoreleasepool {
    NSDictionary *in = [NSJSONSerialization JSONObjectWithData:[[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile] options:NSJSONReadingMutableContainers error:nil];
    NSMutableDictionary *out = [@{@"calendar": [NSCalendar currentCalendar].calendarIdentifier} mutableCopy];
    NSArray *(^each)(NSString *, id (^)(id)) = ^(NSString *k, id (^f)(id)) { NSMutableArray *a = [NSMutableArray array]; for (id x in in[k]) [a addObject:f(x)]; return a; };
    out[@"dates"] = each(@"dates", ^id (NSString *d) { return @[QNiceDate(d), QAgo(d), QLastChecked(d), QDayMonth(d), QWhen(d), QShortDay(d)]; });
    out[@"next"] = @[QNextReminder(@"month", 5, 1, nil), QNextReminder(@"day", 5, 1, nil)];
    out[@"items"] = each(@"items", ^id (NSDictionary *i) { return QItemTexts(i); });
    out[@"apps"] = each(@"apps", ^id (NSDictionary *p) { return @[QAppName(p), QAppWhy(p)]; });
    out[@"pdfs"] = each(@"pdfs", ^id (NSDictionary *m) { return [[PDFDocument alloc] initWithData:QReportData(m)].string ?: @""; });
    QApp *a = [[QApp alloc] init];
    a.resDir = in[@"res"];
    a.dataDir = in[@"data"];
    if (in[@"old"]) [a takeOldData];
    out[@"settings"] = [a settingsDict];
    out[@"note"] = a.saveNote ?: @"";
    out[@"notice"] = [a remindText];
    out[@"checks"] = [a checkFolders];
    out[@"last"] = @([a lastCheckDate].timeIntervalSince1970);
    if (in[@"model"]) {
      [a loadModel];
      out[@"model"] = a.model;
      out[@"past"] = [a modelWithChecksUpTo:in[@"model"]];
      a.envText = [@"QAC_TEST_SAVE_TO=" stringByAppendingString:in[@"samplePDF"]];
      [a saveReportNow];
      NSData *pdf = [NSData dataWithContentsOfFile:in[@"samplePDF"]];
      PDFDocument *doc = [[PDFDocument alloc] initWithData:pdf];
      out[@"report"] = doc.string ?: @"";
      out[@"pagesSaved"] = @(doc.pageCount);
      NSSavePanel *save = [a reportPanel:a.model];
      out[@"downloads"] = @([save.directoryURL.path isEqualToString:NSSearchPathForDirectoriesInDomains(NSDownloadsDirectory, NSUserDomainMask, YES).firstObject]);
      out[@"filename"] = save.nameFieldStringValue;
      out[@"afterName"] = QReportFileName(out[@"past"]);
      out[@"beforeName"] = QReportFileName(@{@"changes":NSNull.null});
      out[@"pdfTitle"] = doc.documentAttributes[PDFDocumentTitleAttribute] ?: @"";
      a.curPage = @"historydetail";
      NSArray *events = a.model[@"history"];
      for (NSUInteger i=0; i<events.count; i++) {
        if (![events[i][@"at"] isEqual:in[@"model"]]) continue;
        a.histIndex = (NSInteger)i;
        a.envText = [@"QAC_TEST_SAVE_TO=" stringByAppendingString:in[@"pastPDF"]];
        [a saveReportNow];
        PDFDocument *old = [[PDFDocument alloc] initWithURL:[NSURL fileURLWithPath:in[@"pastPDF"]]];
        out[@"pastReport"] = old.string ?: @"";
        break;
      }
    }
    if (in[@"choices"]) {
      a.D = in[@"choices"]; a.programs = a.D[@"programs"]; a.sysOn = in[@"sysOn"];
      if (a.sysOn[@"brew"]) [a applyBrewChoice];
      out[@"plan"] = [a buildPlan]; out[@"confirm"] = [a confirmAlert].informativeText;
      NSDictionary *s = [a selection]; out[@"chosen"] = @{@"ignore": [s[@"ignores"] valueForKey:@"name"], @"back": [s[@"back"] valueForKey:@"name"]};
    }
    // each page asked for, W wide: the report (of the model given, or the checks'), history, settings or the updates
    if (in[@"pages"]) { [NSApplication sharedApplication]; a.b1 = [[QButton alloc] init]; a.b2 = [[QButton alloc] init]; }
    out[@"pages"] = each(@"pages", ^id (NSDictionary *p) {
      a.curPage = p[@"page"]; a.filter = p[@"filter"] ?: @"suggested"; a.query = @""; a.rowSegs = [NSMutableDictionary dictionary];
      a.openRows = [NSMutableSet setWithArray:p[@"open"] ?: @[]];
      if (p[@"model"]) a.model = p[@"model"]; else if (!p[@"choices"]) [a loadModel];
      if (p[@"choices"]) { a.D = p[@"choices"]; a.programs = a.D[@"programs"]; a.sysOn = [NSMutableDictionary dictionary]; a.updScreen = @"choose"; }
      for (NSDictionary *m in p[@"lines"]) [a updLine:m raw:@""];   // (what the update step has said so far)
      QW = [p[@"width"] doubleValue];
      a.col = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, QW, 100)];
      if ([a.curPage isEqualToString:@"overview"]) [a buildOverview]; else if ([a.curPage isEqualToString:@"history"]) [a buildHistory]; else if ([a.curPage isEqualToString:@"settings"]) [a buildSettings]; else if ([a.curPage isEqualToString:@"home"]) [a buildHome]; else [a buildUpdates];
      NSMutableArray *all = [NSMutableArray array], *cut = [NSMutableArray array];
      Words(a.col, all, cut);
      NSMutableArray *rows = [NSMutableArray array];
      Rows(a.col, rows);
      return @{@"words": all, @"cut": cut, @"rows": rows, @"switch": @(a.remSwitch.on), @"boxes": @[[a.contactNameBox.cell accessibilityLabel] ?: @"", [a.contactEmailBox.cell accessibilityLabel] ?: @""]};
    });
    // the sidebar of a window W x H, with someone to ask or no one: its words, and what is cut or over something else
    if (in[@"rails"]) [NSApplication sharedApplication];
    out[@"rails"] = each(@"rails", ^id (NSDictionary *p) {
      NSSize s = NSMakeSize([p[@"w"] doubleValue], [p[@"h"] doubleValue]);
      a.contactInfo = p[@"ask"];
      kQRailW = [a railFor:s];
      a.railTight = [a isShort:s];
      [a makeRail:s.height];
      NSMutableArray *all = [NSMutableArray array], *cut = [NSMutableArray array];
      Words(a.railView, all, cut);
      NSMutableArray<NSView *> *v = [a.railView.subviews mutableCopy];
      [v removeObject:a.railBusy];   // (no words in it now)
      NSRect logo = NSZeroRect;
      for (NSUInteger i = 0; i < v.count; i++) {
        if ([v[i] isKindOfClass:[QBadge class]]) logo = v[i].frame;
        if (!NSContainsRect(a.railView.bounds, v[i].frame)) [cut addObject:[NSString stringWithFormat:@"outside the sidebar: %@ %@", v[i].class, NSStringFromRect(v[i].frame)]];
        for (NSUInteger j = i + 1; j < v.count; j++) if (NSIntersectsRect(Shown(v[i]), Shown(v[j]))) [cut addObject:[NSString stringWithFormat:@"%@ %@ over %@ %@", v[i].class, NSStringFromRect(Shown(v[i])), v[j].class, NSStringFromRect(Shown(v[j]))]];
      }
      return @{@"words": all, @"cut": cut, @"logo": @[@(logo.origin.x), @(logo.origin.y), @(logo.size.width)], @"tight": @(a.railTight), @"ask": !a.contactView ? @"none" : a.contactView.toolTip.length ? @"sign" : @"card"};
    });
    if (in[@"controls"]) {
      [NSApplication sharedApplication];
      Presses *p = [[Presses alloc] init];
      QFlip *v = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
      QSwitch *sw = [[QSwitch alloc] initWithFrame:NSMakeRect(0, 0, 52, 30)];
      sw.title = @"Remind me"; sw.target = p; sw.action = @selector(press:);
      NSMutableArray *s = [@[[sw.cell accessibilityRole], [sw.cell accessibilityLabel] ?: [sw.cell accessibilityTitle] ?: @"", [sw.cell accessibilityValue]] mutableCopy];
      [sw.cell accessibilityPerformPress];
      [s addObjectsFromArray:@[[sw.cell accessibilityValue], @(sw.on), @(p.n)]];
      out[@"switch"] = s;
      NSWindow *w = [[NSClassFromString(@"QWindow") alloc] initWithContentRect:NSMakeRect(0, 0, 600, 300) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
      w.releasedWhenClosed = NO;
      [w.contentView addSubview:sw];
      BOOL took = [w makeFirstResponder:sw];
      p.n = 0;
      void (^key)(unichar) = ^(unichar c) {
        NSString *t = [NSString stringWithCharacters:&c length:1];
        [w.firstResponder keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:w.windowNumber context:nil characters:t charactersIgnoringModifiers:t isARepeat:NO keyCode:c == ' ' ? 49 : c == NSDownArrowFunctionKey ? 125 : 126]];
      };
      key(' ');
      out[@"space"] = @[@(took), @(sw.on), @(p.n)];
      // the app's page and bar in that window; the keys on a list on the page, then on no control
      a.win = w;
      a.content = [[QContent alloc] initWithFrame:w.contentView.bounds];
      [w.contentView addSubview:a.content];
      a.scroll = [[NSScrollView alloc] initWithFrame:w.contentView.bounds];
      [a.content addSubview:a.scroll];
      a.scroll.documentView = a.doc = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, 600, 2000)];
      [w setValue:a.scroll forKey:@"page"];
      NSPopUpButton *list = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 30) pullsDown:NO];
      list.cell = [[CountCell alloc] initTextCell:@"" pullsDown:NO];
      [a.doc addSubview:list];
      NSMutableArray *keys = [NSMutableArray array];
      for (NSNumber *c in @[@(' '), @(NSDownArrowFunctionKey), @(NSUpArrowFunctionKey), @0]) {
        [w makeFirstResponder:c.intValue ? list : nil];
        [a.scroll.contentView scrollToPoint:NSMakePoint(0, 100)];
        key(c.intValue ? c.unsignedShortValue : NSDownArrowFunctionKey);
        [keys addObject:@[@(gOpened), @(a.scroll.contentView.bounds.origin.y)]];
      }
      out[@"list"] = keys;
      [list removeFromSuperview];
      // Stop has the keyboard while the check's page is drawn again, as at each step
      a.col = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, QW, 100)];
      [a.doc addSubview:a.col];
      a.bar = [[QCard alloc] initWithFrame:NSMakeRect(0, 0, 600, 60)];
      [a.content addSubview:a.bar];
      a.b1 = QBtn(a.bar, @"OK", 0, a, @selector(mainPressed:), 0, 0);
      a.b2 = QBtn(a.bar, @"Stop", 1, a, @selector(secondPressed:), 0, 0);
      a.workDir = [a.dataDir stringByAppendingString:@".work"];
      [a startCheck:NO thenUpdates:NO];   // (there is no script here to run)
      [w makeFirstResponder:a.b2];
      [a rebuild];
      BOOL kept = w.firstResponder == a.b2 && !a.b2.hidden;
      a.checkRunning = NO; a.curPage = @"history";
      [a rebuild];
      out[@"stop"] = @[@(kept), @(a.bar.hidden), @(a.b2.hidden)];
      // the updates left: only a script of this run that still works is ended, never a number it had
      NSTask *work = Bash(@"exec sleep 60"), *ended = Bash(@"exit 0"), *other = Bash(@"exec sleep 60");
      [ended waitUntilExit];
      NSString *run = [a.workDir stringByAppendingPathComponent:@"run-9"];
      [[NSFileManager defaultManager] createDirectoryAtPath:run withIntermediateDirectories:YES attributes:nil error:nil];
      QWriteFile([run stringByAppendingPathComponent:@"wrapper.pid"], [NSString stringWithFormat:@"%d", other.processIdentifier]);
      a.runDir = run;
      NSMutableArray *left = [NSMutableArray array];
      for (NSArray *t in @[@[ended, @YES], @[ended, @NO], @[other, @YES], @[work, @NO]]) {   // the script, and whether its last line came
        [a setValue:t[0] forKey:@"runTask"];
        a.updActive = a.updWorking = YES; a.updEnded = [t[1] boolValue];
        [a cancelUpdates];
        [left addObject:@[@(a.updActive), @(a.updWorking), @(a.updEnded)]];
      }
      [work waitUntilExit];
      [left addObject:@[@(work.terminationStatus), @(other.isRunning), @([a runsIn:a.workDir])]];
      [other terminate];
      [other waitUntilExit];
      [left addObject:@([a runsIn:a.workDir])];
      out[@"left"] = left;
      // the check promised at the end of the updates, and another page opened before it starts
      NSMutableArray *then = [NSMutableArray array];
      for (NSNumber *again in @[@YES, @NO]) {
        a.updActive = a.updWorking = a.updEnded = a.closePending = YES; a.endInfo = @{@"again": again};
        [a show:@"history"];
        [then addObject:@[a.curPage, @(a.checkAgain), @(a.updActive), @(a.closePending)]];
        a.checkRunning = a.checkAgain = NO;
      }
      out[@"then"] = then;
      QRow *row = QMakeRow(v, 0, 64, NO, p, @selector(press:), 1), *still = QMakeRow(v, 64, 64, YES, nil, NULL, 2);
      QMakePill(row, @"1 to fix", @"problem", 400, 20, 13);
      QLine(row, @"Drives and space", QF(14, NO), QC(0), 78, 35, 200, NSTextAlignmentLeft);
      QLine(row, @"Storage", QF(16, YES), QC(0), 78, 13, 200, NSTextAlignmentLeft);
      row.state = @"closed";
      BOOL done = [row accessibilityPerformPress];
      out[@"row"] = @[row.accessibilityRole, row.accessibilityLabel, @(done), @(p.n), @(row.acceptsFirstResponder), @(still.isAccessibilityElement), @(still.acceptsFirstResponder)];
      // (a window far from the pointer: the row was under it, and the page scrolled)
      NSWindow *away = [[NSWindow alloc] initWithContentRect:NSMakeRect(-30000, -30000, 600, 300) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
      away.releasedWhenClosed = NO;
      [away.contentView addSubview:v];
      [row setValue:@YES forKey:@"hover"];
      [row updateTrackingAreas];
      out[@"shade"] = [row valueForKey:@"hover"];
      QNav *nav = [[QNav alloc] initWithFrame:NSMakeRect(0, 0, 200, 44)];
      nav.title = @"History"; nav.selected = YES;
      out[@"nav"] = @[[nav.cell accessibilityRole], [nav.cell accessibilityValue]];
      out[@"score"] = QMakeSign(v, 0, 62, @"", @"out of 100", 60, 0, 0, 120).accessibilityLabel;
    }
    [[NSFileHandle fileHandleWithStandardOutput] writeData:[NSJSONSerialization dataWithJSONObject:out options:0 error:nil]];
  }
  return 0;
}
`;
test('apps/mac: what the app\'s own code answers: dates, words, the reminder\'s default, old data, the plan, controls (compiled and asked on a Mac)', { skip: macOnly, timeout: 300000 }, () => {
  const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'qac-probe-')));
  try {
    write(path.join(dir, 'probe.m'), PROBE);
    const exe = path.join(dir, 'probe');
    const c = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Werror', '-Wno-deprecated-declarations', '-mmacosx-version-min=10.12', '-Dmain=qac_main', '-I', SRC,
      ...SOURCES.filter((f) => f.endsWith('.m')).map((f) => path.join(SRC, f)), path.join(dir, 'probe.m'), '-framework', 'Cocoa', '-framework', 'JavaScriptCore', '-framework', 'QuartzCore', '-framework', 'PDFKit', '-o', exe], { encoding: 'utf8' });
    assert.equal(c.status, 0, c.stderr);
    const res = path.join(dir, 'res'), agents = path.join(dir, 'agents'), data = path.join(dir, 'Support', 'Guard and Guide');
    for (const [from, to] of [['apps/core/app/engine.js', 'app/engine.js'], ['apps/core/app/kb.js', 'app/kb.js'], ['apps/mac/reminder.sh', 'qac/mac/reminder.sh']]) {
      fs.mkdirSync(path.dirname(path.join(res, to)), { recursive: true });
      fs.copyFileSync(path.join(ROOT, from), path.join(res, to));
    }
    const ask = (q, args, env) => {
      const r = spawnSync(exe, args || [], { input: JSON.stringify(Object.assign({ res, data }, q)), encoding: 'utf8', timeout: 60000, env: Object.assign({}, process.env, { QAC_AGENTS_DIR: agents }, env), maxBuffer: 1 << 26 });
      assert.equal(r.status, 0, r.stderr);
      return JSON.parse(r.stdout);
    };

    // ---- dates: month first, in English, with the day's own year, on a Mac set to another language and calendar
    const now = new Date(), back = (days, h) => new Date(now.getFullYear(), now.getMonth(), now.getDate() - days, h, 5);
    const days = [new Date(now.getTime() - 1000), back(1, 9), back(12, 15), back(100, 15), back(400, 10)];
    const day = (d, o) => d.toLocaleDateString('en-US', Object.assign({ month: 'long', day: 'numeric' }, o)), y = { year: 'numeric' };
    const time = (d) => d.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' }).replace(/\u202f/g, ' ');
    const want = days.map((d, i) => {
      const own = d.getFullYear() === now.getFullYear(), ago = ['today', 'yesterday', '12 days ago'][i];
      return [day(d, y) + ' at ' + time(d), ago || day(d, y), i === 0 ? 'Last checked today, at ' + time(d) : ago ? 'Last checked ' + ago + ', on ' + day(d, y) : 'Last checked on ' + day(d, y),
        own ? day(d) : day(d, y), (['Today', 'Yesterday'][i] || day(d, y)) + ', ' + time(d), i === 0 ? 'Today' : own ? d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' }) : d.toLocaleDateString('en-US', { month: 'short', year: 'numeric' })];
    });
    const thai = ask({ dates: days.map((d) => d.toISOString().replace(/\.\d+/, '')) }, ['-AppleLocale', 'th_TH@calendar=buddhist', '-AppleLanguages', '(th)']);
    assert.equal(thai.calendar, 'buddhist', 'the test is about another calendar');
    assert.deepEqual(thai.dates, want);
    const fifth = new Date(now.getFullYear(), now.getMonth() + (now.getDate() > 5 || (now.getDate() === 5 && now.getHours() >= 10) ? 1 : 0), 5);
    assert.equal(thai.next[0], day(fifth, y), 'the next reminder on day 5');

    // ---- the report's words: nothing said twice, whole sentences
    const words = ask({
      items: [{ title: 'Firewall is off', detail: 'Off', explain: 'Keeps strangers out.' }, { title: 'Battery', detail: 'Replace the battery soon.', explain: 'Replace the battery soon' },
        { title: 'Backups', detail: 'Never backed up', explain: 'Keeps a copy of your files.' }, { title: 'Storage', detail: '', explain: 'Space.' }],
      apps: [{ name: 'MacKeeper', version: '6.1.2', verdict: 'remove', why: 'shows alarming messages' }, { name: 'WinZip 9', version: '9.0', verdict: 'ask', why: 'Old. Is it used?' }, { name: 'Paint 3', version: '30.1', verdict: 'update', why: '' }]
    });
    assert.deepEqual(words.items, [['', 'Keeps strangers out.'], ['Replace the battery soon.', ''], ['Never backed up', 'Keeps a copy of your files.'], ['', 'Space.']]);
    assert.deepEqual(words.apps, [['MacKeeper 6.1.2', 'Consider removing it. Shows alarming messages.'], ['WinZip 9', 'Check that you want it. Old. Is it used?'], ['Paint 3 30.1', 'Update it.']]);

    // ---- the reminder: on only where this person has its LaunchAgent, or chose it
    const on = () => ask({}).settings.reminder;
    assert.ok(!on(), 'another person on the Mac: off until they turn it on');
    write(path.join(agents, 'com.qac.macupdater.reminder.plist'), '<plist/>');
    assert.ok(on(), 'the person who installed it: on');
    write(path.join(data, 'settings.json'), '{"reminder":false}');
    assert.ok(!on(), 'what they chose wins');
    // chosen, but its LaunchAgent is gone (as on Windows without its task): no notice will come, so it shows as off
    const shown = () => { const q = ask({ pages: [{ width: 820, page: 'settings' }, { width: 820, page: 'home' }] }); return [q.settings.reminder, q.pages[0].switch, q.pages[1].words.some((t) => t.startsWith('Next reminder: '))]; };
    write(path.join(data, 'settings.json'), '{"reminder":true}');
    assert.deepEqual(shown(), [true, true, true]);
    fs.rmSync(path.join(agents, 'com.qac.macupdater.reminder.plist'));
    assert.deepEqual(shown(), [true, false, false]);
    // its notice, in the words of the Windows one: the days as the pages count them
    const notice = (d) => {
      if (d) write(path.join(data, 'checks', [d.getFullYear(), d.getMonth() + 1, d.getDate()].map((n) => String(n).padStart(2, '0')).join('-') + ' 235959', 'scan.json'), '{}');
      return ask({}).notice.split('\n\n');
    };
    assert.deepEqual([null, back(31, 9), back(2, 9), back(1, 9)].map((d) => notice(d)[1]), ['Your Mac has not been checked yet.', 'Your last check was 31 days ago.', 'Your last check was 2 days ago.', 'Your last check was yesterday.']);
    assert.equal(notice()[2], 'To change or turn off this reminder, open Settings in the app.');
    fs.rmSync(path.dirname(data), { recursive: true, force: true });

    // ---- the checks of the app's older names: taken over once, with the reminder; its old uninstaller goes
    const old = path.join(dir, 'Support', 'QAC Mac Guardian');
    write(path.join(old, 'settings.json'), '{"reminder":true,"reminderEvery":"week","reminderDay":1,"reminderWeekday":3}');
    write(path.join(old, 'uninstall-qac-mac.sh'), 'old');
    write(path.join(old, 'checks', '2026-12-18 160900', 'scan.json'), read(path.join(ROOT, 'test', 'fixtures', 'samples', 'mac-2011-post.json')));
    assert.equal(ask({ old: 1 }).settings.reminderEvery, 'week');
    assert.deepEqual([fs.existsSync(old), fs.readdirSync(data).sort()], [false, ['checks', 'settings.json']]);
    assert.match(read(path.join(agents, 'com.qac.macupdater.reminder.plist')), /<key>Weekday<\/key>\s*<integer>3<\/integer>/, 'the reminder now runs this app, on the same day');
    fs.mkdirSync(old);
    ask({ old: 1 });
    assert.ok(fs.existsSync(old) && fs.existsSync(path.join(data, 'checks')), 'never over data that is there');
    // a reminder that macOS does not take is off, and Settings says why
    write(path.join(dir, 'Other', 'QAC Mac Updater', 'settings.json'), '{"reminder":true}');
    const off = ask({ old: 1, data: path.join(dir, 'Other', 'Guard and Guide') }, [], { QAC_AGENTS_DIR: path.join(exe, 'none') });
    assert.deepEqual([off.settings.reminder, off.note.slice(0, 38)], [false, 'The reminder could not be turned on. O']);

    // ---- the report: the same without the apps' pictures, and a past check's report from it and the check before it
    const Engine = require('../apps/core/app/engine.js');
    const sample = (f) => JSON.parse(read(path.join(ROOT, 'test', 'fixtures', 'samples', f)));
    const png = 'data:image/png;base64,' + 'iVBORw0KGgo+/'.repeat(50) + '==';
    const scans = [['2026-12-01 090000', 'mac-2011-pre.json'], ['2026-12-05 101500', 'mac-2011-pre.json'], ['2026-12-18 160900', 'mac-2011-post.json'], ['2026-12-19 100000', 'mac-2011-post.json']].map(([n, f]) => {
      const s = sample(f);
      s.device.image = png; s.software.apps.forEach((a) => { a.icon = png; });
      write(path.join(data, 'checks', n, 'scan.json'), JSON.stringify(s, null, 1));
      return { at: new Date(n.replace(/(\d\d)(\d\d)(\d\d)$/, '$1:$2:$3').replace(' ', 'T')).toISOString().replace('.000', ''), scan: s };
    });
    const ahead = path.join(data, 'checks', '2098-01-02 030405');   // (saved while the clock was ahead: it waits, and never hides a new check)
    write(path.join(ahead, 'scan.json'), JSON.stringify(scans[0].scan));
    fs.utimesSync(path.join(ahead, 'scan.json'), new Date(2098, 0, 2, 3, 4, 5), new Date(2098, 0, 2, 3, 4, 5));
    write(path.join(data, 'checks', '2026-12-02 090000', 'scan.txt'), '');   // (a check that was stopped, and a file that is none: not listed)
    write(path.join(data, 'checks', '.DS_Store'), '');
    write(path.join(data, 'update.json'), read(path.join(ROOT, 'test', 'fixtures', 'samples', 'mac-2011-update.json')));
    const runs = sample('mac-2011-update.json');
    const m = ask({ model: scans[2].at, samplePDF: path.join(dir, 'sample.pdf'), pastPDF: path.join(dir, 'past.pdf') });
    assert.equal(fs.readFileSync(path.join(dir, 'sample.pdf')).subarray(0,5).toString(), '%PDF-');
    const plain = (x) => JSON.parse(JSON.stringify(x));
    assert.deepEqual(m.model, plain(Engine.reportModel(scans, runs, {})), 'the report of all the checks');
    const past = plain(Engine.reportModel(scans.slice(0, 3), runs, {}));
    delete past.history; delete m.past.history;
    assert.deepEqual(m.past, past, 'the report as it was on the third check');
    // one made before flying west: its name is ahead for some hours, and its file says when it was: the latest, until there
    // is a newer one
    assert.deepEqual(m.checks, ['2026-12-01 090000', '2026-12-05 101500', '2026-12-18 160900', '2026-12-19 100000']);
    const at = Math.floor(Date.now() / 1000) - 3600;
    fs.utimesSync(path.join(ahead, 'scan.json'), at, at);
    const west = ask({});
    assert.deepEqual([west.checks.pop(), west.last], ['2098-01-02 030405', at]);
    const newer = path.join(data, 'checks', new Date(Date.now() - 60000).toLocaleString('sv-SE').replace(/:/g, ''));
    write(path.join(newer, 'scan.json'), JSON.stringify(scans[0].scan));
    assert.equal(ask({}).checks.pop(), path.basename(newer));
    for (const d of [ahead, newer]) fs.rmSync(d, { recursive: true });
    if (process.env.QAC_PDF_SAMPLE) fs.copyFileSync(path.join(dir, 'sample.pdf'), process.env.QAC_PDF_SAMPLE);
    assert.ok(m.pagesSaved >= 2);
    assert.equal(m.downloads, true);
    assert.equal(m.pdfTitle, 'Computer Health Report');
    assert.equal(m.filename, 'Guard & Guide - Computer Health Report - Dec 19, 2026 at 10-00-00 AM.pdf');
    assert.equal(m.afterName, 'Guard & Guide - Computer Health After Updates - Dec 18, 2026 at 4-09-00 PM.pdf');
    assert.equal(m.beforeName, 'Guard & Guide - Computer Health Before Updates.pdf');
    assert.match(m.pastReport, /December 18, 2026/);
    for (const w of ['Computer Health After Updates', 'What improved', 'What can still improve', 'What updates cannot fix', 'Hardware and support limits', 'Work completed']) assert.ok(m.pastReport.includes(w), w);
    for (const w of ['What improved Good Fixed ', 'Work completed Note Done on the Updates page ', 'The score is Guard & Guide\'s own. A result marked "Not known" could not be verified.']) assert.ok(m.pastReport.replace(/\s+/g, ' ').includes(w), w);
    assert.ok(!m.report.includes('What improved'));
    // A drive that may be failing is the first step, never a limit, and each item keeps its own mark. A browser that
    // gets no more updates is a limit only on a Mac that cannot run a macOS that still gets security fixes.
    const item = (id, status, title, variant) => ({ id, status, title, variant });
    const pdfs = ask({ pdfs: ['', 'last'].map((v) => Object.assign({}, past, { attention: [item('os-support', 'fail', 'Old system', v), item('disk-health', 'fail', 'Drive may be failing'), item('browsers', 'warn', 'Old browser', 'frozen'), item('wifi-signal', 'warn', 'Weak Wi-Fi'), item('battery', 'fail', 'Battery is worn'), item('storage-type', 'warn', 'Slow drive')] })) }).pdfs.map((p) => p.replace(/\s+/g, ' '));
    [['What can still improve To fix Drive', 'Next steps To fix 1. Drive may be failing To fix 2. Old system Review 3. Old browser Review 4. Weak Wi-Fi Hardware and support limits To fix Battery is worn Review Slow drive'],
      ['What can still improve To fix Drive', 'Next steps To fix 1. Drive may be failing Review 2. Weak Wi-Fi Hardware and support limits To fix Old system Review Old browser To fix Battery is worn Review Slow drive']]
      .forEach((words, i) => { for (const w of words) assert.ok(pdfs[i].includes(w), w + ' | ' + pdfs[i].slice(0, 1500)); });
    if (process.env.QAC_PDF_SAMPLE) fs.copyFileSync(path.join(dir, 'past.pdf'), process.env.QAC_PDF_SAMPLE + '.after.pdf');
    assert.match(m.report, /December 19, 2026/);
    const text = m.report.replace(/\s+/g, ' ');
    for (const w of ['Computer Health Report', 'out of 100', 'What to do first', 'Check results', 'Good', 'Review', 'To fix', 'Apps to review', 'Optional steps', 'Guard & Guide did not share this report.']) assert.ok(text.includes(w), w);
    assert.ok(!text.includes('base64') && !text.includes('Programs to review'));
    for (const a of m.model.attention) assert.ok(text.includes(a.title), a.title);

    // ---- the pages: every word fits, from the narrowest column to the widest
    const long = 'It shows alarming messages about this computer to sell itself, and it is hard to remove by hand.';
    const row = (key, more) => Object.assign({ key, name: key, version: '1', available: '', path: '/Applications/' + key + '.app', canRemove: true, action: 'keep', suggested: true, why: long, extras: [] }, more);
    const updates = { label: "Pat's laptop", os: 'macOS 15.3', macos: { where: 'settings' }, appStore: { apps: 3, separate: true }, brew: { canInstall: true }, index: { checked: false, why: 'failed' },
      programs: [row('MacKeeper', { kind: 'pup', verdict: 'remove' }), row('CCleaner for Mac Professional Edition', { kind: 'flag', verdict: 'remove' }), row('TeamViewer', { kind: 'remote', verdict: 'ask', ignored: true, action: 'ignore' })] };
    const good = Object.assign({}, m.model, { attention: [], score: 100 });
    const pages = ask({ pages: [560, 610, 660, 730, 820].flatMap((width) => ['home', 'overview', 'history', 'settings'].map((page) => ({ width, page, open: ['0', '1', '2', '3', '4', '5', '6', '7'] }))
      .concat([{ width, page: 'updates', filter: 'all', choices: updates }, { width, page: 'overview', model: good }, { width, page: 'updates', filter: 'updates', choices: updates }])) }).pages;
    for (const q of pages) assert.deepEqual(q.cut, [], q.words[0]);
    const pdfPages = ask({ pages: [560,820].flatMap((width) => [m.model, past].map((model) => ({ width, page: 'overview', model }))) }).pages;
    pdfPages.forEach((q, i) => {
      assert.deepEqual(q.cut, []);
      assert.ok(q.words.includes(i % 2 ? '[Save update results (PDF)]' : '[Save health report (PDF)]'));
    });
    const on820 = pages.slice(-7).map((q) => q.words.join('\n'));
    assert.deepEqual(pages.slice(-7)[3].boxes, ['Name', 'Email address'], 'Settings: what VoiceOver calls the two boxes');
    // History: a check is "after updates" when its own words say so, not when a run that did nothing came before it
    const was = (kind, at, summary) => ({ kind, at: '2026-12-' + at + ':00:00Z', summary, score: kind === 'check' ? 70 : undefined, grade: 'C' });
    const history = [was('check', '20T12', '2 to fix'), was('update', '20T11', 'Every update was skipped'), was('check', '19T12', '2 to fix (after an update)'), was('update', '19T11', 'Updated Zoom'), was('check', '18T12', '3 to fix')];
    const names = ask({ pages: [{ width: 820, page: 'history', model: Object.assign({}, m.model, { history }) }] }).pages[0].words.filter((w) => /^(First check|Check|Check after updates|Updates)$/.test(w));
    assert.deepEqual(names, ['Check', 'Updates', 'Check after updates', 'Updates', 'First check']);
    assert.match(on820[1], /\[Update now\]\n\[Check again\]\n[\s\S]*\[How the score works\][\s\S]*^To fix$/m);
    for (const w of ['You may not want this', long, 'Homebrew is a free program that installs and updates apps. It is made by volunteers, not by Apple or by Guard & Guide.', 'The Updates page uses it to update the apps it installs.']) assert.ok(on820[4].includes(w), w);
    assert.ok(on820[5].includes('Nothing needs your attention\nEverything we checked looks fine.'));
    assert.ok(on820[6].includes('Updates not checked\nNewer versions could not be looked up just now'), 'never "up to date" when nothing could be looked up');
    assert.ok(!/\bProblems?\b/.test(on820.join('\n')), 'the word is not used for a mark');

    // ---- the sidebar: nothing is cut or over something else, from the smallest window to a large one
    const some = { name: 'Pat Smith', email: 'pat.smith@example.com' };
    const sizes = [[720, 560], [959, 820], [984, 467], [984, 506], [960, 559], [960, 560], [1240, 699], [1240, 700], [1240, 789], [1240, 790], [1240, 820]];
    const studio = read(path.join(SRC, 'Qac.h')).match(/#define QAC_RELEASE_DATE @"(\d{4})-/)[1] + ' Craft and Logic Studio';
    const rails = ask({ rails: sizes.flatMap(([w, h]) => [{ w, h }, { w, h, ask: some }]) }).rails;
    rails.forEach((q, i) => {
      const [w, h] = sizes[i >> 1], who = i % 2 === 1, at = w + ' x ' + h + (who ? ', someone to ask' : ''), icons = w < 960 || h < 560;
      assert.deepEqual(q.cut, [], at);
      assert.equal(q.tight, h < (who && w >= 960 ? 790 : 700), at);
      assert.deepEqual(q.logo.slice(1), [54, icons ? 33 : q.tight ? 46 : 54], at + ': the logo, under the window\'s buttons');
      assert.equal(q.ask, !who ? 'none' : icons || h < 699 ? 'sign' : 'card', at);
      if (!icons) assert.deepEqual(q.words.slice(0, 3), ['Guard & Guide', 'by ColinG', 'Helps keep this Mac up to date and teaches you to stay safe online'], at);
      const v = q.words.findIndex((t) => /^(Version )?\d+\.\d+\.\d+$/.test(t));
      assert.ok(v > 0, at + ': the version');
      assert.deepEqual([q.words[v - 1] === studio, q.words.includes(studio)], [!icons, !icons], at + ': the studio with the version\'s year, right above the version; not in the rail of icons');
    });

    // ---- the plan the update step gets
    const app = (name, action, more) => Object.assign({ key: name, name, version: '1', path: '/Applications/' + name + '.app', bundleId: 'com.example.' + name.toLowerCase(), canRemove: true, action, extras: [] }, more);
    const choices = { appStore: { apps: 2, separate: true }, brew: {}, macos: { where: 'settings' }, programs: [app('Alpha', 'remove', { caskId: 'alpha' }), app('Beta', 'ignore', { ignored: true }), app('Gamma', 'keep', { ignored: true }), app('Delta', 'ignore')] };
    const p = ask({ choices, sysOn: { store: true, macos: false } });
    assert.strictEqual(p.plan.appStore, true, 'true, not 1: the update step takes only true for yes');
    write(path.join(dir, 'c.json'), JSON.stringify(choices)); write(path.join(dir, 'p.json'), JSON.stringify(p.plan));
    const tasks = spawnSync(process.execPath, [path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', 'helper.js'), 'tasks', path.join(dir, 'c.json'), path.join(dir, 'p.json')], { encoding: 'utf8' }).stdout;
    assert.match(tasks, /^S\x1fapp-store$/m, 'the App Store step is in the plan');
    assert.deepEqual(p.plan.programs.map((x) => x.name + ' ' + x.action), ['Alpha remove', 'Beta ignore', 'Gamma keep', 'Delta ignore'], 'one ignored before and now kept is said, so that it ends');
    assert.deepEqual(p.chosen, { ignore: ['Delta'], back: ['Gamma'] }, 'one ignored before is not a new choice');
    assert.ok(p.confirm.includes('Remove 1 program: Alpha. Removed apps go to the Trash, except apps that Homebrew installed: those are deleted.') && p.confirm.includes('Suggest again: Gamma.') && !p.confirm.includes('Beta'), p.confirm);
    // the other apps of a Homebrew package go with it: they are named
    const both = ask({ choices: Object.assign({}, choices, { programs: [app('Alpha', 'remove', { caskId: 'alpha', also: ['Alpha Helper'] })] }), sysOn: {} }).confirm;
    assert.ok(both.includes('Remove 1 program: Alpha. This also removes Alpha Helper, which came with it. Removed apps go to the Trash, except apps that Homebrew installed: those are deleted.'), both);
    // ... and not updated first, even when their update was ticked
    const brewed = { caskId: 'alpha', brewId: 'alpha', brewKind: 'cask', updater: 'brew', canUpdate: true, newer: true };
    const pair = ask({ choices: Object.assign({}, choices, { programs: [app('Alpha', 'update', Object.assign({ also: ['Alpha Helper'] }, brewed)), app('Alpha Helper', 'remove', { caskId: 'alpha', also: ['Alpha'] }), app('Zeta', 'update', Object.assign({}, brewed, { caskId: null, brewId: 'zeta' }))] }), sysOn: {} });
    assert.deepEqual(pair.plan.programs.map((x) => x.name + ' ' + x.action), ['Alpha Helper remove', 'Zeta update']);
    assert.ok(pair.confirm.includes('Remove 1 program: Alpha Helper. This also removes Alpha, which came with it.') && pair.confirm.includes('Update 1 program: Zeta.'), pair.confirm);

    // ---- a row of the page: Update, Remove and Keep, never Ignore; what may have an update always has a way to it
    const maker = (kind) => ({ canUpdate: true, newer: true, updater: 'maker', available: '9', action: 'update', maker: { url: 'https://x.example/a', sha: '', kind, file: 'a.' + kind } });
    const std = ask({ pages: [{ width: 820, page: 'updates', filter: 'all', choices: Object.assign({}, updates, { programs: [app('Firefox', 'update', Object.assign({ asksAdmin: true }, maker('app')))] }) }],
      choices: Object.assign({}, choices, { programs: [app('Firefox', 'update', Object.assign({ asksAdmin: true }, maker('app')))] }), sysOn: {} });
    assert.ok(std.pages[0].words.includes('Version 1 to 9 \u00b7 from its maker\'s website; macOS asks for an administrator\'s name and password'), std.pages[0].words.join('\n'));
    assert.ok(std.confirm.includes('For Firefox, macOS asks for the Mac\'s password'), std.confirm);
    const left = { path: null, version: '', source: 'startup', kind: 'remote', verdict: 'ask', why: 'The app itself is not here, but 1 part of it still starts with the Mac.', starts: ['/Library/LaunchDaemons/com.teamviewer.x.plist'] };
    const list = () => [app('Firefox', 'update', maker('app')), app('zoom.us', 'update', maker('pkg')), app('Quiet', 'ignore', { ignored: true, newer: true, canUpdate: true, updater: 'brew', brewId: 'quiet', brewKind: 'cask' }),
      app('Odd', 'keep', { newer: true, available: '2', how: 'It updates itself: open it and choose Check for Updates.' }), app('Same', 'keep'), app('TeamViewer', 'remove', left)];
    const rows = ask({ pages: [560, 610, 730, 820].map((width) => ({ width, page: 'updates', filter: 'all', choices: Object.assign({}, updates, { programs: list() }) })) }).pages;
    for (const q of rows) {
      assert.deepEqual(q.cut, [], q.words[0]);
      assert.deepEqual(q.rows.filter((r) => r.length), [
        ['(Update)', 'Remove', 'Keep', 'More choices for Firefox', 'menu: Don\'t suggest it again'], ['(Update)', 'Remove', 'Keep', 'More choices for zoom.us', 'menu: Don\'t suggest it again'],
        ['Update', 'Remove', '(Keep)', 'More choices for Quiet', 'menu: Suggest it again'], ['Remove', '(Keep)', 'More choices for Odd', 'Show Odd in the Finder', 'menu: Don\'t suggest it again'],
        ['Remove', '(Keep)', 'More choices for Same', 'menu: Don\'t suggest it again'], ['(Remove)', 'Keep', 'More choices for TeamViewer', 'menu: Don\'t suggest it again']]);
      const text = q.words.join('\n');
      for (const w of ['Version 1 to 9 \u00b7 from its maker\'s website\n', 'from its maker\'s website; macOS asks for the Mac\'s password', 'Won\'t be suggested again']) assert.ok(text.includes(w), w);
      assert.ok(!/Ignore|ignored/.test(text), text);
    }
    const all = ask({ choices: Object.assign({}, choices, { programs: list() }), sysOn: {} });
    assert.deepEqual(all.plan.programs.map((x) => [x.name, x.action, x.kind || '', x.path]), [['TeamViewer', 'remove', 'startup', ''], ['Firefox', 'update', 'maker', '/Applications/Firefox.app'], ['zoom.us', 'update', 'maker', '/Applications/zoom.us.app'], ['Quiet', 'ignore', '', '/Applications/Quiet.app']]);
    assert.ok(all.confirm.includes('For TeamViewer and zoom.us, macOS asks for the Mac\'s password in its own window; type it there.'), all.confirm);
    // "Install Homebrew" turned off: the update stays, from the app's maker; one without that is kept, and can be opened
    const hand = { canUpdate: true, newer: true, available: '9', updater: 'brew', needsBrew: true, handover: true, brewKind: 'cask' };
    for (const [brew, want] of [[true, [['One', 'cask'], ['Two', 'cask']]], [false, [['One', 'maker']]]]) {
      const q = ask({ choices: Object.assign({}, choices, { brew: { canInstall: true }, programs: [app('One', 'update', Object.assign({ brewId: 'one', maker: maker('app').maker }, hand)), app('Two', 'update', Object.assign({ brewId: 'two' }, hand))] }), sysOn: { brew } });
      assert.deepEqual([q.plan.installHomebrew, q.plan.programs.map((x) => [x.name, x.kind])], [brew, want]);
    }

    // ---- the updates at work: a download can be skipped, an app that Homebrew is changing cannot
    const said = [{ t: 'tasks', tasks: [{ title: 'Update Google Chrome', kind: 'program' }] }, { t: 'task', i: 0, state: 'running', detail: 'Downloading version 133.0...' }, { t: 'task', i: 0, state: 'running', detail: 'Installing version 133.0...', noSkip: true }];
    const work = ask({ pages: [2, 3].map((n) => ({ width: 820, page: 'updates', choices: updates, lines: said.slice(0, n) })) }).pages.map((q) => q.words);
    assert.deepEqual(work.map((w) => [w.includes('Update Google Chrome'), w.includes('Installing version 133.0...'), w.includes('[Skip...]')]), [[true, false, true], [true, true, false]]);

    // ---- the end: a step is known by its key, not by its place in the list (two apps of a Homebrew package are one task)
    const ended = (programs, lines) => ask({ pages: [{ width: 820, page: 'updates', choices: Object.assign({}, updates, { programs }), lines: lines.concat({ t: 'end', saved: true }) }] }).pages[0].words.join('\n');
    assert.match(ended([], [{ t: 'tasks', tasks: [{ title: 'Remove Alpha and Alpha Helper', kind: 'program' }, { title: 'Open Software Update in System Settings', kind: 'step', key: 'macos-updates' }] }, { t: 'task', i: 0, state: 'done', detail: 'Removed with Homebrew' }, { t: 'task', i: 1, state: 'started' }]), /^Almost done: finish the macOS updates$/m);
    // everything skipped: nothing was updated; "Everything else finished" only when all the rest did
    const two = (...states) => ended([], [{ t: 'tasks', tasks: [{ title: 'Update Zeta', kind: 'program' }, { title: 'Update Eta', kind: 'program' }] }].concat(states.map((state, i) => ({ t: 'task', i, state, detail: '' })))).split('\n').slice(0, 2);
    assert.deepEqual([two('skipped', 'skipped'), two('skipped', 'done')], [['Nothing was updated', 'You skipped everything you chose. Open Updates again to do it.'],
      ['Done, 1 item skipped', 'Everything else you chose has finished. Open Updates again to do the rest.']]);
    const look = 'The items marked below need a look; your history lists them too.';
    assert.deepEqual([two('failed', 'done'), two('failed', 'failed'), two('failed', 'skipped')], [['Done, with 1 thing to check', 'Everything else finished. ' + look], ['Done, with 2 things to check', look], ['Done, with 1 thing to check', look]]);
    // ... and not beside macOS or App Store updates that were only opened: the amber panel asks to finish those
    for (const key of ['macos-updates', 'app-store']) {
      const words = ended([], [{ t: 'tasks', tasks: [{ title: 'Update Zeta', kind: 'program' }, { title: 'Update Eta', kind: 'program' }, { title: 'Open the updates', kind: 'step', key }] }]
        .concat(['failed', 'done', 'started'].map((state, i) => ({ t: 'task', i, state, detail: '' })))).split('\n');
      assert.deepEqual([...words.slice(0, 2), words.includes('Finish the updates')], ['Done, with 1 thing to check', look, true], key);
    }
    // a new macOS: optional, or to install because this one gets no more security fixes, or soon will not
    const major = Object.assign({}, updates, { macos: { where: 'settings', checked: true, pending: [{ title: 'macOS Tahoe 26.2', major: true }] } });
    const says = ask({ pages: [['info', 'pass'], ['warn', 'warn'], ['warn', 'fail']].map(([latest, support]) => ({ width: 820, page: 'updates', choices: major,
      model: { sections: [{ key: 'system', items: [{ id: 'os-latest', status: latest }, { id: 'os-support', status: support }] }] } })) }).pages.map((q) => q.words.find((w) => w.startsWith('macOS Tahoe 26.2 is a new version of macOS')).slice(42));
    assert.deepEqual([says[0], ...says.slice(1).map((w) => w.split(', so install it when there is time')[0])], [': optional, only if you want it.', '. This macOS stops getting security fixes soon', '. This macOS no longer gets security fixes']);
    // choices that were only saved: "not suggested again" is said only of an app that is ignored now
    const saved = (programs) => /^Your choices were saved\..*$/m.exec(ended(programs, [{ t: 'tasks', tasks: [] }]))[0];
    assert.equal(saved([app('Gamma', 'keep', { ignored: true })]), 'Your choices were saved.');
    assert.equal(saved([app('Delta', 'ignore')]), 'Your choices were saved. The apps you chose are not suggested again.');

    // ---- nothing newer was found: "up to date" only when every app could be compared
    const none = (more, brew) => ['suggested', 'updates'].map((filter) => ({ width: 820, page: 'updates', filter, choices: Object.assign({}, updates, { index: { checked: true }, brew: brew || {}, programs: [row('VLC', Object.assign({ suggested: false, why: '' }, more))] }) }));
    const nothing = ask({ pages: [none(), none({ unsure: true }), none({}, { found: true, checked: false, why: 'timeout' })].flat() }).pages.map((q) => q.words.slice(-2).join('\n'));
    assert.deepEqual(nothing, ['Nothing to suggest\nEvery app is up to date and nothing looks out of place.', 'Everything is up to date\nNo newer versions were found for the apps on this Mac.']
      .concat(...['Some apps could not be compared with their newest version: see All apps.', 'Homebrew could not be asked, so there may be updates that are not shown here.'].map((w) => [0, 1].map(() => 'No newer versions found\n' + w))));

    // ---- the controls, as VoiceOver finds and presses them
    const k = ask({ controls: 1 });
    assert.deepEqual(k.switch, ['AXCheckBox', 'Remind me', 0, 1, true, 1], 'a switch: its name, off, then on, and its page is told');
    assert.deepEqual(k.space, [true, false, 1], 'Space presses the switch that has the keyboard; it does not scroll the page');
    assert.deepEqual(k.list, [[1, 100], [2, 100], [3, 100], [3, 140]], 'Space and the up and down arrows open the list that has the keyboard; with none, the arrow scrolls the page');
    assert.deepEqual(k.stop, [true, true, true], 'Stop keeps the keyboard while the page is drawn again; another page has no bar');
    // ---- the end of an update run, and what is left of one
    assert.deepEqual(k.left, [...Array(4).fill([false, false, false]), [15, true, true], false], 'nothing of the run stays; its script is ended (signal 15) only while it works; a work folder is in use while its script runs');
    assert.deepEqual(k.then, [['checking', true, false, false], ['history', false, false, false]], 'the check that was to start in a moment starts now, and is not dropped');
    assert.deepEqual(k.row, ['AXButton', 'Storage, Drives and space, 1 to fix, closed', true, 2, true, false, false], 'a row that opens something is a button with its words; another is not');
    assert.equal(k.shade, false, 'a row that scrolled away from under the pointer is not left shaded');
    assert.deepEqual(k.nav, ['AXRadioButton', 1]);
    assert.equal(k.score, 'Score 62 out of 100');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
