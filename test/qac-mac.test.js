'use strict';
/*
 * QAC Mac Guardian (apps/mac/): the native app (Objective-C, AppKit, no web pages) that holds the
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

const SCRIPTS = ['build-app.sh', 'qac-check.sh', 'qac-update.sh', 'reminder.sh'];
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
  for (const f of ['app/kb.js', 'app/engine.js']) assert.ok(all.includes('"' + f + '"') || all.includes('@"' + f + '"'), f);
  // Scripts, and only those, are what it runs.
  for (const sc of ['qac-check.sh', 'qac-update.sh', 'reminder.sh']) assert.ok(all.includes('qac/mac/' + sc), sc);
  assert.ok(!/system\(|popen\(|NSAppleScript|\/usr\/bin\/osascript/.test(all), 'no shell commands built from text');
  assert.ok(!/NSTask[\s\S]{0,40}Terminal/.test(all) && !/com\.apple\.Terminal/.test(all), 'never Terminal');
  // The data folder and its files, and the test settings, are the design's.
  for (const part of ['/checks/', 'scan.json', 'update.json', 'settings.json', 'Library/Application Support/QAC Mac Guardian']) assert.ok(all.includes(part), part);
  for (const v of ['QAC_DATA_DIR', 'QAC_AGENTS_DIR', 'QAC_TEST_SAVE_TO', 'QAC_QUICK', 'QAC_UPDATE_DRY_RUN']) assert.ok(all.includes(v), v);
  // The reminder: only with --reminder, only when it is on, and only when the computer was not
  // checked recently (that day, under 6 days or under 25 days, by how often it is set).
  assert.match(all, /@"--reminder"/);
  assert.match(all, /uninstall-qac-mac\.sh/, "Settings runs the installer's uninstaller");
  assert.match(all, /historydetail/, "History opens one check or update");
  assert.match(all, /if \(!\[st\[@"reminder"\] boolValue\] \|\| QRecentCheck\(st\[@"reminderEvery"\], \[self lastCheckDate\], \[NSDate date\]\)\)/);
  assert.match(all, /isDate:last inSameDayAsDate:at/, 'every day: checked that same day');
  assert.match(all, /days < \(\[every isEqualToString:@"week"\] \? 6 : 25\)/, 'every week 6 days, every month 25');
  // The files the app and update-mac.sh talk through are the same ones on both sides.
  const upd = read(path.join(ROOT, 'apps', 'core', 'collect', 'update-mac.sh'));
  for (const f of ['plan.json', 'stop', 'netcheck', 'progress.jsonl', 'choices.json', 'ready']) assert.ok(upd.includes(f), 'update-mac.sh uses ' + f);
  for (const f of ['plan.json', 'stop', 'netcheck', 'progress.jsonl', 'choices.json', 'skip-', 'quit-', 'wrapper.pid']) assert.ok(all.includes(f), 'the app uses ' + f);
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
  const exe = 'apps/mac/bin/QAC Mac Guardian.app/Contents/MacOS/QAC Mac Guardian';
  assert.equal(want.get(exe), sha(fs.readFileSync(path.join(ROOT, exe))), 'the program is not the one that was built');
  // What is inside it is the shared files as they are now.
  const res = path.join(MAC, 'bin', 'QAC Mac Guardian.app', 'Contents', 'Resources');
  // [inside the app, in the repository]
  const pairs = [['collect/assess-mac.sh', 'apps/core/collect/assess-mac.sh'], ['collect/update-mac.sh', 'apps/core/collect/update-mac.sh'], ['collect/rules.json', 'apps/core/collect/rules.json'],
    ['collect/mac-update/helper.js', 'apps/core/collect/mac-update/helper.js'], ['collect/mac-update/jxa-check.js', 'apps/core/collect/mac-update/jxa-check.js'],
    ['collect/mac-update/extensions.js', 'apps/core/collect/mac-update/extensions.js'],
    ['qac/shared/lessons.json', 'apps/shared/lessons.json'], ['app/kb.js', 'apps/core/app/kb.js'], ['app/engine.js', 'apps/core/app/engine.js'], ['app/password.js', 'apps/core/app/password.js'], ['qac/mac/qac-check.sh', 'apps/mac/qac-check.sh'], ['qac/mac/qac-update.sh', 'apps/mac/qac-update.sh'], ['qac/mac/reminder.sh', 'apps/mac/reminder.sh']];
  for (const [inside, src] of pairs) assert.equal(sha(lf(path.join(res, inside))), sha(lf(path.join(ROOT, src))), inside + ' in the app is not the current file (rebuild the app)');
  // ...always with LF line ends, whatever checkout it was built from.
  for (const [inside] of pairs) assert.ok(!fs.readFileSync(path.join(res, inside)).includes(13), inside + ' in the app has CR line ends');
  for (const gone of ['collect/mac-update/window.html', 'collect/mac-update/window.js', 'collect/mac-update/start.html']) assert.ok(!fs.existsSync(path.join(res, gone)), gone + ' is not part of the app');
  const info = read(path.join(MAC, 'bin', 'QAC Mac Guardian.app', 'Contents', 'Info.plist'));
  assert.match(info, /com\.qac\.macupdater/);
  assert.match(info, /<key>LSMinimumSystemVersion<\/key>\s*<string>10\.12<\/string>/);
  // The program itself says the same: its Intel part opens on macOS 10.12 (Sierra).
  assert.equal(machoMinMacOS(fs.readFileSync(path.join(ROOT, exe)), 0x01000007), '10.12', 'the Intel program runs on macOS 10.12');
  assert.ok(fs.existsSync(path.join(res, 'AppIcon.icns')));
  assert.equal(sha(fs.readFileSync(path.join(res, 'AppIcon.icns'))), sha(fs.readFileSync(path.join(ROOT, 'apps', 'brand', 'QAC.icns'))), 'the app has the QAC icon');
});

test('apps/mac: the Updates page draws its own choices and tabs, in the QAC look on every macOS (the system control is blue on 10.13 and older)', () => {
  const upd = read(path.join(SRC, 'QacUpdates.m')), ui = read(path.join(SRC, 'QacUI.m'));
  assert.ok(!/\[NSSegmentedControl alloc\]/.test(upd), 'no system segmented control on the Updates page');
  assert.ok(!/selectedSegmentBezelColor/.test(upd), 'no colour that only macOS 10.14 and newer use');
  assert.equal((upd.match(/\[\[QChoices alloc\]/g) || []).length, 2, 'the tabs and each app\'s choices');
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
  assert.match(code, /- \(void\)pwChanged \{\s*\[self pwCap\];\s*\[self pwRender:YES\];/);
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
  const inputs = /^(\[self pwField\]|self\.pwSecure|self\.pwPlain|self\.search|self\.helpNameBox|self\.helpContactBox|was|now|f)$/;
  for (const f of SOURCES) {
    for (const m of read(path.join(SRC, f)).matchAll(/([\w.\]\[ ]+?)\.stringValue = /g)) assert.match(m[1].trim(), inputs, `${f}: ${m[0]} (use QSetText for a label)`);
  }
  const pw = read(path.join(SRC, 'QacPassword.m'));
  assert.match(pw.slice(pw.indexOf('static void DrawCentered('), pw.indexOf('drawWithRect:')), /QSignLines\(ps, at\[NSFontAttributeName\]\);/, 'the sign\'s words keep their line height');
  // 2-step verification (MFA): its own card from app/password.js, framed in teal, before the examples.
  assert.match(pw, /mfa: QacPasswordCheck\.mfa/);
  const at = pw.indexOf('NSDictionary *mfa = ');
  assert.ok(at > 0 && at < pw.indexOf('// ---- examples,'), 'the card comes before the examples');
  assert.match(pw, /QMakeCard\(col, y, QW, 0xFFFFFF, 0x0F766E\)/);
  for (const k of ['title', 'text', 'points', 'note']) assert.ok(pw.includes('mfa[@"' + k + '"]'), 'shows ' + k);
});

test('apps/mac: "Need a hand?" shows only a valid QAC helper.json from the data folder, as plain text', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const model = read(path.join(SRC, 'QacModel.m'));
  // the installer's file, by its exact name, in the data folder; a regular file of at most 4 KB
  assert.match(main, /- \(NSDictionary \*\)helperInfo \{\s*NSString \*p = \[self\.dataDir stringByAppendingPathComponent:@"QAC helper\.json"\];\s*NSDictionary \*a = \[\[NSFileManager defaultManager\] attributesOfItemAtPath:p error:nil\];\s*if \(!a \|\| !\[a\.fileType isEqualToString:NSFileTypeRegular\] \|\| a\.fileSize > 4096\) return nil;\s*return QHelperFrom\(QReadFile\(p\)\);/);
  assert.match(main, /Library\/Application Support\/QAC Mac Guardian/);
  // {"name", "contact"}: both needed, control and line characters dropped, trimmed, 60 characters at most
  const fn = model.slice(model.indexOf('static NSString *HelperText('), model.indexOf('@implementation QApp (Model)'));
  assert.match(fn, /if \(!\[v isKindOfClass:\[NSString class\]\]\) return nil;/);
  for (const set of ['controlCharacterSet', 'newlineCharacterSet', 'illegalCharacterSet']) assert.ok(fn.includes(set), set);
  assert.match(fn, /if \(t\.length > 60\) \{\s*t = \[t substringToIndex:\[t rangeOfComposedCharacterSequenceAtIndex:60\]\.location\];/, 'cut at 60, never inside a character');
  assert.match(fn, /if \(!json\.length \|\| json\.length > 4096\) return nil;/);
  assert.match(fn, /if \(!\[o isKindOfClass:\[NSDictionary class\]\]\) return nil;/);
  assert.match(fn, /NSString \*name = HelperText\(o\[@"name"\]\), \*contact = HelperText\(o\[@"contact"\]\);\s*if \(!name \|\| !contact\) return nil;/);
  // shown as plain words: not selectable, no styled text, no links
  assert.match(main, /for \(NSTextField \*t in @\[self\.helpName, self\.helpContact\]\) \{ t\.selectable = NO; t\.allowsEditingTextAttributes = NO; \}/);
  const card = main.slice(main.indexOf('NSDictionary *hp = [self helperInfo]'), main.indexOf('self.helpCard = card;'));
  assert.ok(card.length > 0 && !/NSLinkAttributeName|openURL|NSDataDetector|mailto/.test(card), 'no links made from it');
});

test('apps/mac: Settings > "Who to ask for help" changes the "Need a hand?" card (docs/DESIGN.md): its words, a safe write, Remove only when someone is set', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const pages = read(path.join(SRC, 'QacPages.m'));
  const model = read(path.join(SRC, 'QacModel.m'));
  const design = read(path.join(ROOT, 'docs', 'DESIGN.md')).replace(/\r\n/g, '\n');
  const settings = pages.slice(pages.indexOf('- (void)buildSettings {'), pages.indexOf('// ------------------------------------------------------------------ Checking'));
  // The words of docs/DESIGN.md, in the app as Objective-C strings (a quote is \").
  const words = ['Who to ask for help',
    'Shown at the bottom of the sidebar under "Need a hand?", so people know who to call or email. Whoever looks after this computer can change it here.',
    'Name', 'Phone or email', 'Save', 'Remove',
    'Saved. The sidebar now shows it.', 'Removed. The sidebar no longer shows anyone to ask.',
    'Fill in both the name and the phone or email.', 'It could not be saved. Please try again.'];
  const flat = design.replace(/\s*\n\s*/g, ' ');
  for (const w of words) {
    assert.ok(flat.includes(w), 'DESIGN.md says: ' + w);
    assert.ok(pages.includes('@"' + w.replace(/"/g, '\\"') + '"'), 'the app says: ' + w);
  }
  // the card comes after "Save a report" and before Privacy
  const at = (s) => settings.indexOf(s);
  assert.ok(at('@"Save a report"') < at('@"Who to ask for help"') && at('@"Who to ask for help"') < at('@"Privacy"'));
  // the boxes: what is set now, one line of plain text, 60 characters at most, Return saves
  assert.match(settings, /NSDictionary \*hp = \[self helperInfo\];\s*NSString \*hn = hp\[@"name"\], \*hc = hp\[@"contact"\];/);
  const box = pages.slice(pages.indexOf('@interface QMaxLen'), pages.indexOf('static NSString *KindLabel('));
  assert.match(box, /if \(t\.length > 60\) t = \[t substringToIndex:\[t rangeOfComposedCharacterSequenceAtIndex:60\]\.location\];/);
  assert.match(box, /componentsSeparatedByCharactersInSet:\[NSCharacterSet newlineCharacterSet\]\] componentsJoinedByString:@" "\]/);
  for (const s of ['f.formatter = [[QMaxLen alloc] init];', 'f.allowsEditingTextAttributes = NO;', 'f.importsGraphics = NO;', 'f.cell.usesSingleLineMode = YES;', 'f.cell.wraps = NO;']) assert.ok(box.includes(s), s);
  assert.ok(!/NSTextView|NSLinkAttributeName|openURL/.test(box), 'plain text boxes, no links');
  // Remove only when someone is set
  assert.match(settings, /self\.helpRemove\.hidden = hp == nil;/);
  // Save: both texts cleaned as when they are read (the reader's own HelperText); nothing is written unless both are there
  assert.match(model, /NSString \*QHelperText\(id v\) \{ return HelperText\(v\); \}/);
  const save = pages.slice(pages.indexOf('- (void)helperSave:'), pages.indexOf('- (void)helperRemove:'));
  assert.match(save, /NSString \*name = QHelperText\(self\.helpNameBox\.stringValue\), \*contact = QHelperText\(self\.helpContactBox\.stringValue\);\s*if \(!name \|\| !contact\) \{ \[self helperSay:@"Fill in both the name and the phone or email\." bad:YES\]; return; \}\s*if \(!\[self writeHelperName:name contact:contact\]\)/);
  // the sidebar card is made again at once after Save and Remove, from the file, in one place
  const remove = pages.slice(pages.indexOf('- (void)helperRemove:'), pages.indexOf('@end', pages.indexOf('- (void)helperRemove:')));
  for (const [what, f] of [['Save', save], ['Remove', remove]]) assert.match(f, /\[self placeHelpCard\];/, what + ' changes the sidebar at once');
  assert.match(remove, /if \(!\[self writeHelperName:nil contact:nil\]\)/);
  assert.equal((main.match(/\[\[QCard alloc\] initWithFrame:NSMakeRect\(16, 0, kQRailW - 32, 90\)\]/g) || []).length, 1, 'one place makes the card');
  assert.match(main, /self\.railVersion = v;\s*\[self placeHelpCard\];/);
  assert.match(main, /- \(void\)placeHelpCard \{\s*\[self\.helpCard removeFromSuperview\];\s*self\.helpCard = nil;\s*self\.helpName = nil;\s*self\.helpContact = nil;\s*NSDictionary \*hp = \[self helperInfo\];/);
  // The write: a link or anything but a plain file in its place is refused (before removing or
  // writing anything); a temporary file in the data folder, made new for this user only (600, not
  // through a link), then renamed into place; it must read back as what was asked.
  const w = main.slice(main.indexOf('- (BOOL)writeHelperName:'), main.indexOf('// The sidebar:'));
  const steps = [
    'NSDictionary *a = [fm attributesOfItemAtPath:p error:nil];',
    'if (a && ![a.fileType isEqualToString:NSFileTypeRegular]) return NO;',
    'if (!name) return (!a || [fm removeItemAtPath:p error:nil]) && ![self helperInfo];',
    '[NSString stringWithFormat:@"{\\"name\\":%@,\\"contact\\":%@}", jn, jc]',
    '[self.dataDir stringByAppendingPathComponent:[NSString stringWithFormat:@".helper.%d", (int)getpid()]]',
    'open(tmp.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);',
    'fchmod(fd, 0600) == 0',
    'rename(tmp.fileSystemRepresentation, p.fileSystemRepresentation) == 0',
    'if (!ok) { unlink(tmp.fileSystemRepresentation); return NO; }',
    'NSDictionary *h = [self helperInfo];',
    'return [h[@"name"] isEqualToString:name] && [h[@"contact"] isEqualToString:contact];'];
  let last = -1;
  for (const s of steps) { const i = w.indexOf(s); assert.ok(i > last, 'in order: ' + s); last = i; }
  assert.match(main, /static NSString \*JSONString\(NSString \*t\) \{\s*NSData \*d = \[NSJSONSerialization dataWithJSONObject:@\[t \?: @""\] options:0 error:nil\];/, 'the texts are escaped by NSJSONSerialization');
  // test control: savehelper NAME|CONTACT and removehelper go through the page's own buttons
  assert.match(main, /\[s hasPrefix:@"savehelper "\][\s\S]{0,400}\[self helperSave:nil\];/);
  assert.match(main, /\[s isEqualToString:@"removehelper"\][\s\S]{0,200}\[self helperRemove:nil\];/);
});

test('apps/mac: Settings saves and removes "QAC helper.json" safely (the real code, compiled and run on a Mac)', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
  // writeHelperName:contact: and helperInfo, taken from QacMain.m into a small program with the
  // reader of QacModel.m, run in a test folder.
  const main = read(path.join(SRC, 'QacMain.m'));
  const model = read(path.join(SRC, 'QacModel.m'));
  const grab = (src, from, to) => { const i = src.indexOf(from); const j = src.indexOf(to, i); assert.ok(i >= 0 && j > i, from); return src.slice(i, j); };
  const reader = grab(model, 'static NSString *HelperText(', '@implementation QApp (Model)');   // HelperText, QHelperFrom, QHelperText
  const info = grab(main, '- (NSDictionary *)helperInfo {', '// TEXT as a JSON string');
  const jsonString = grab(main, 'static NSString *JSONString(', '// Settings > "Who to ask for help"');
  const writeHelper = grab(main, '- (BOOL)writeHelperName:', '// The sidebar:');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-helper-write-'));
  try {
    const prog = [
      '#import <Foundation/Foundation.h>', '#include <fcntl.h>', '#include <stdio.h>', '#include <sys/stat.h>', '#include <unistd.h>',
      'NSString *QReadFile(NSString *p) { return [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil]; }',
      'id QParseJSON(NSString *t) { if (!t) return nil; NSData *d = [t dataUsingEncoding:NSUTF8StringEncoding]; return d ? [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil] : nil; }',
      reader, jsonString,
      '@interface T : NSObject', '@property (copy) NSString *dataDir;', '- (NSDictionary *)helperInfo;', '@end',
      '@implementation T', info, writeHelper, '@end',
      'int main(int argc, char **argv) { @autoreleasepool {',
      '  T *t = [T new]; t.dataDir = [NSString stringWithUTF8String:argv[1]];',
      '  NSString *p = [t.dataDir stringByAppendingPathComponent:@"QAC helper.json"];',
      '  printf("save=%d\\n", [t writeHelperName:QHelperText(@"  Pat \\"Q\\" Smith\\u202e ") contact:QHelperText(@"pat@example.com / 555-0100")]);',
      '  printf("file=%s\\n", [QReadFile(p) UTF8String]);',
      '  struct stat st; lstat(p.fileSystemRepresentation, &st); printf("mode=%o\\n", st.st_mode & 0777);',
      '  NSDictionary *h = [t helperInfo]; printf("read=%s|%s\\n", [h[@"name"] UTF8String], [h[@"contact"] UTF8String]);',
      '  BOOL rm1 = [t writeHelperName:nil contact:nil];',
      '  printf("remove=%d exists=%d\\n", rm1, [[NSFileManager defaultManager] fileExistsAtPath:p]);',
      '  printf("remove-none=%d\\n", [t writeHelperName:nil contact:nil]);',
      '  NSString *other = [t.dataDir stringByAppendingPathComponent:@"elsewhere.json"]; [@"{}" writeToFile:other atomically:NO encoding:NSUTF8StringEncoding error:nil];',
      '  symlink(other.fileSystemRepresentation, p.fileSystemRepresentation);',
      '  BOOL ls = [t writeHelperName:@"A" contact:@"B"];',
      '  BOOL lr = [t writeHelperName:nil contact:nil];',
      '  printf("link-save=%d link-remove=%d target=%s\\n", ls, lr, [QReadFile(other) UTF8String]);',
      '  printf("leftovers=%lu\\n", (unsigned long)[[[[NSFileManager defaultManager] contentsOfDirectoryAtPath:t.dataDir error:nil] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH \'.\'"]] count]);',
      '} return 0; }'].join('\n');
    fs.writeFileSync(path.join(dir, 't.m'), prog);
    const cc = spawnSync('clang', ['-fobjc-arc', '-mmacosx-version-min=10.12', '-Werror=unguarded-availability', '-framework', 'Foundation', '-o', path.join(dir, 't'), path.join(dir, 't.m')], { encoding: 'utf8' });
    assert.equal(cc.status, 0, cc.stderr);
    const data = path.join(dir, 'data');
    const r = spawnSync(path.join(dir, 't'), [data], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const out = Object.fromEntries(r.stdout.trim().split('\n').map((l) => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]));
    assert.equal(out.save, '1');
    assert.equal(out.file, '{"name":"Pat \\"Q\\" Smith","contact":"pat@example.com \\/ 555-0100"}', 'compact JSON, name first, cleaned (no right-to-left override, trimmed)');
    assert.deepEqual(JSON.parse(out.file), { name: 'Pat "Q" Smith', contact: 'pat@example.com / 555-0100' });
    assert.equal(out.mode, '600');
    assert.equal(out.read, 'Pat "Q" Smith|pat@example.com / 555-0100');
    assert.equal(out.remove, '1 exists=0');
    assert.equal(out['remove-none'], '1');
    assert.equal(out['link-save'], '0 link-remove=0 target={}', 'a link in its place is refused and its target left alone');
    assert.equal(out.leftovers, '0', 'no temporary files left');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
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
    const on = bash(sh, ['on', '/Applications/QAC Mac Guardian.app', '15'], env);
    assert.equal(on.status, 0, on.stderr);
    const text = read(plist);
    assert.match(text, /<key>Label<\/key>\s*<string>com\.qac\.macupdater\.reminder<\/string>/);
    assert.match(text, /<string>\/usr\/bin\/open<\/string>\s*<string>-a<\/string>\s*<string>\/Applications\/QAC Mac Guardian\.app<\/string>\s*<string>--args<\/string>\s*<string>--reminder<\/string>/);
    assert.match(text, /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Day<\/key>\s*<integer>15<\/integer>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.match(text, /<key>RunAtLoad<\/key>\s*<false\/>/);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on 15');
    // A day outside the month is brought in; the app path is escaped; changing the day replaces the agent.
    bash(sh, ['on', '/Applications/Pat & Co/QAC Mac Guardian.app', '31'], env);
    assert.match(read(plist), /<integer>28<\/integer>/);
    assert.match(read(plist), /Pat &amp; Co/);
    bash(sh, ['on', '/Applications/QAC Mac Guardian.app', '0'], env);
    assert.match(read(plist), /<integer>1<\/integer>/);
    assert.equal(fs.readdirSync(path.join(dir, 'LaunchAgents')).length, 1);
    // Weekly: launchd's Weekday (1 Monday to 7 Sunday), no Day. Daily: the hour alone.
    bash(sh, ['on', '/Applications/QAC Mac Guardian.app', '15', 'week', '7'], env);
    assert.match(read(plist), /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Weekday<\/key>\s*<integer>7<\/integer>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.doesNotMatch(read(plist), /<key>Day<\/key>/);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on week 7');
    bash(sh, ['on', '/Applications/QAC Mac Guardian.app', '15', 'week', '9'], env);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on week 7', 'a weekday outside 1 to 7 is brought in');
    bash(sh, ['on', '/Applications/QAC Mac Guardian.app', '15', 'day'], env);
    assert.match(read(plist), /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.doesNotMatch(read(plist), /<key>(Day|Weekday)<\/key>/);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on day');
    bash(sh, ['on', '/Applications/QAC Mac Guardian.app', '15', 'yearly'], env);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on 15', 'an unknown choice is monthly');
    assert.equal(bash(sh, ['off'], env).status, 0);
    assert.equal(fs.existsSync(plist), false);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'off');
    assert.equal(bash(sh, ['on'], env).status, 2, 'it needs the app');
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
    assert.deepEqual(c.progress(), [{ t: 'end', error: 'The check could not start because part of the app is missing. Install QAC Mac Guardian again.' }]);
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
  S('ps', 'case "$*" in *ppid=*) awk \'/^PPid:/ { f = FILENAME; gsub(/[^0-9]/, "", f); print f, $2; nextfile }\' /proc/[0-9]*/status 2>/dev/null; exit 0 ;; esac\ncat "' + D + '/ps.txt"');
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
    const app = path.join(dir, 'QAC Mac Guardian.app');
    assert.equal(r.stdout.trim(), app);
    const exe = path.join(app, 'Contents', 'MacOS', 'QAC Mac Guardian');
    const archs = spawnSync('/usr/bin/lipo', ['-archs', exe], { encoding: 'utf8' }).stdout.trim().split(/\s+/).sort();
    assert.deepEqual(archs, ['arm64', 'x86_64'], 'Intel and Apple Silicon');
    const ver = spawnSync('/usr/bin/otool', ['-arch', 'x86_64', '-l', exe], { encoding: 'utf8' }).stdout;
    assert.match(ver, /LC_VERSION_MIN_MACOSX[\s\S]{0,60}version 10\.12/, 'the Intel program runs on macOS 10.12');
    assert.equal(machoMinMacOS(fs.readFileSync(exe), 0x01000007), '10.12', 'the test\'s own reader agrees with otool');
    const res = path.join(app, 'Contents', 'Resources');
    for (const f of ['collect/assess-mac.sh', 'collect/update-mac.sh', 'collect/rules.json', 'collect/mac-update/helper.js', 'collect/mac-update/jxa-check.js', 'collect/mac-update/extensions.js',
      'app/engine.js', 'app/kb.js', 'app/password.js', 'qac/mac/qac-check.sh', 'qac/mac/qac-update.sh', 'qac/mac/reminder.sh', 'AppIcon.icns']) {
      assert.ok(fs.existsSync(path.join(res, f)), f);
    }
    assert.equal(spawnSync('/usr/bin/codesign', ['--verify', '--deep', app]).status, 0, 'the seal is good');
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
  assert.match(fs.readFileSync(path.join(MAC, 'qac-update.sh'), 'utf8'), /QAC_HOST="QAC Mac Guardian"/);
  const r = spawnSync(bashPath, [path.join(ROOT, 'apps', 'core', 'collect', 'update-mac.sh'), '--embed', path.join(os.tmpdir(), 'qac-no-such-state'), '--data-dir', path.join(os.tmpdir(), 'qac-no-such-data')], { encoding: 'utf8' });
  assert.equal(r.status, 1);
  assert.match(r.stdout, /Choose Check my Mac first/);
  assert.ok(!bad.test(r.stdout), r.stdout);
  // 3. Nothing in the Mac scripts (words or comments) names the old tool. The saved check keeps its
  //    schema name (checkup/1) and an empty "visit" record, so checks saved earlier load the same way.
  const OLD = /check-?up|\bkit\b|kit's|\bstick\b|\busb\b|technician|\bvisit|nickname|pc care|mac care/i;
  const files = ['apps/core/collect/assess-mac.sh', 'apps/core/collect/update-mac.sh', 'apps/core/collect/mac-update/helper.js', 'apps/core/collect/mac-update/extensions.js',
    'apps/core/collect/mac-update/jxa-check.js', 'apps/mac/qac-check.sh', 'apps/mac/qac-update.sh', 'apps/mac/build-app.sh', 'apps/mac/reminder.sh'];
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
  'A free online course from the Government of Canada explains artificial intelligence (AI) in plain words: what it is, how to use it, and how to stay safe with it.',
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
  assert.equal((code.match(/openURL/g) || []).length, 1, 'one place opens a web page');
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
  assert.ok(work.indexOf('(opened1 || opened2)') < work.indexOf('title = @"All done"'));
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
  // (560 to 820) and the sidebar becomes a rail of icons under 960 wide, tighter under 700 high.
  // While a page is wider than the room (a hand resize under way) it scrolls sideways, never cut off.
  assert.match(main, /self\.scroll\.hasHorizontalScroller = YES;/);
  assert.match(main, /CGFloat dw = MAX\(floor\(cs\.width\), QW \+ 2 \* 20\);/);
  assert.match(main, /self\.win\.contentMinSize = NSMakeSize\(MIN\(720, w\), MIN\(560, h\)\);/);
  const h = read(path.join(SRC, 'Qac.h'));
  assert.match(h, /#define kQColMax 820\.0\s*#define kQColMin 560\.0\s*#define kQRailWide 248\.0\s*#define kQRailNarrow 76\.0/);
  assert.match(main, /return MAX\(kQColMin, MIN\(kQColMax, floor\(\(width - rail - sbw - 2 \* 20\) \/ 10\) \* 10\)\);/);
  const fit = between(main, '- (void)fitWindow {', '- (void)layoutContent {');
  assert.match(fit, /CGFloat rw = s\.width < 960 \? kQRailNarrow : kQRailWide;\s*BOOL tight = s\.height < 700;/);
  assert.match(fit, /if \(col != QW && !self\.win\.inLiveResize\) \{\s*QW = col;\s*if \(self\.curPage\.length\) \[self rebuild\];/, 'the page is drawn again at its new width, once a hand resize ends');
  assert.match(fit, /- \(void\)windowDidResize:\(NSNotification \*\)n \{ \[self fitWindow\]; \}\s*- \(void\)windowDidEndLiveResize:\(NSNotification \*\)n \{ \[self fitWindow\]; \}/);
  // in the rail, each page's name is its tooltip and "Need a hand?" a small sign with its words
  assert.match(main, /if \(narrow\) b\.toolTip = it\[1\];/);
  assert.match(main, /card\.toolTip = tip;\s*\[card setAccessibilityElement:YES\];/);
  assert.match(ui, /BOOL iconOnly = b\.size\.width < 60;/);
  const card = between(main, '- (void)layoutHelpCard {', '- (void)navClicked:');
  assert.match(card, /BOOL room = top >= navBottom \+ 12;/);
  assert.match(card, /card\.hidden = !room \|\| busyText;/);
  assert.match(main, /rail\.onLayout = \^\{ \[me layoutHelpCard\]; \};/);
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
  // the label is plain text like "Need a hand?": 12 point semibold, the same grey, in line with the icons, never a button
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
  assert.match(row, /if \(nFail\) \[pills addObject:@\[nFail == 1 \? @"1 problem" : \[NSString stringWithFormat:@"%ld problems", \(long\)nFail\], @"problem"\]\];/);
  for (const [w, k] of [['good', 'good'], ['to look at', 'attention'], ['to note', 'neutral'], ['not known', 'neutral']]) {
    assert.ok(row.includes('@"%ld ' + w + '"') && row.includes(', @"' + k + '"]'), w);
    assert.ok(win.includes(') ' + w + '"), \'' + k + '\''), 'Windows: ' + w);
  }
  assert.ok(win.includes("[void]$pills.Add(@('All good', 'good'))"));
  assert.ok(!pages.includes('@"Not all checked"'), 'not a word of its own');
  // A flagged app: the verdict's advice, then why, as Windows (Get-QacProgramWhy).
  assert.match(pages, /@\{@"remove": @"Consider removing it", @"ask": @"Check that you want it", @"update": @"Update it"\}\[QStr\(p\[@"verdict"\]\)\]/);
  assert.ok(win.includes("$say = @{ remove = 'Consider removing it'; ask = 'Check that you want it'; update = 'Update it' }"));
  // What changed: each fix by name ("Fixed: Firewall"), as Windows; never "3 things fixed".
  assert.match(pages, /for \(id fx in fixed\) if \(QStr\(fx\)\.length\) \[items addObject:@\[@"pass", \[@"Fixed: " stringByAppendingString:QStr\(fx\)\]\]\];/);
  assert.ok(!pages.includes('things fixed'));
  assert.ok(win.includes("[void]$rows.Add(@('good', ('Fixed: ' + $x)))"));
  // An old version that a free update fixes (the report: old, update) is "Old version", never the
  // "Outdated" of a retired app that gets no more fixes, on the report and on the Updates page.
  assert.match(pages, /if \(\[k isEqualToString:@"old"\]\) return \[verdict isEqualToString:@"update"\] \? @"Old version" : @"Outdated";/);
  assert.match(upd, /if \(\[k isEqualToString:@"old"\]\) return \[Str\(r\[@"verdict"\]\) isEqualToString:@"update"\] \? @\[@"Old version", @"attention"\] : @\[@"Outdated", @"attention"\];/);
  // Nothing to suggest, but apps with a newer version under Updates (ignored before): never
  // "Every app is up to date" beside them.
  const empty = between(upd, 'NSString *t = @"Nothing to suggest"', '}');
  assert.match(upd, /for \(NSDictionary \*r in self\.programs\) if \(\[r isKindOfClass:\[NSDictionary class\]\] && HasUpdate\(r\)\) upd\+\+;\s*if \(upd\) x = @"Nothing new to suggest\. The apps with a newer version are under Updates\.";/);
  assert.ok(empty.includes('Every app is up to date'));
  // A new macOS: optional while this one still gets security fixes; when the report says this one
  // gets no more (Newest system: warn), it says to install it (still never part of this step).
  assert.match(upd, /\[Str\(it\[@"id"\]\) isEqualToString:@"os-latest"\] && \[@\[@"warn", @"fail"\] containsObject:Str\(it\[@"status"\]\)\]\) advised = YES;/);
  assert.match(upd, /advised \? \[what stringByAppendingString:@"\. This macOS no longer gets security fixes, so install it when there is time: it takes a while and restarts the Mac, so it is not part of this step\."\]\s*: \[what stringByAppendingString:@": optional, only if you want it\."\]/);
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
  assert.match(finish, /if \(!fromHome\) \{ self\.curPage = @"overview"; \[self goUpdates\]; return; \}/, 'Update now and Updates: after the check, straight on to the updates');
  assert.match(finish, /self\.nextUpdates = YES;\s*\}\s*self\.curPage = @"overview";\s*\[self rebuild\];/, 'Start: after the check, the report (the score) first');
  assert.match(main, /if \(!\[p isEqualToString:@"overview"\]\) self\.nextUpdates = NO;/, 'the next-step card goes once another page opens');
  assert.match(pages, /if \(!detail && self\.nextUpdates\) y = \[self nextStepCard:y\];/, 'the card sits above the score, not on a History report');
  const card = between(pages, '- (CGFloat)nextStepCard:(CGFloat)y {', '\n}');
  for (const s of ['Your check is done', 'Step 2 of 2: choose your updates. Nothing is changed until you choose.', 'Continue to updates']) assert.ok(card.includes('@"' + s + '"'), s);
  // Continue to updates opens them: the check was just made, so never a new check, however long
  // the card waited (before, after an hour it started a whole check again).
  assert.match(pages, /- \(void\)ovContinue:\(id\)s \{ self\.nextUpdates = NO; \[self goUpdates\]; \}/, 'Continue to updates opens the updates, never a new check');
  assert.ok(!/- \(void\)ovContinue:[^\n]*checkThenUpdates/.test(pages));
  assert.match(main, /if \(again\) \[self startCheck:YES thenUpdates:NO\];/, 'the updates end with a check');
  assert.match(main, /self\.curPage = then \? @"home" : @"overview";/, 'stopped: back to Home');
  assert.match(pages, /if \(self\.thenUpdates\) sub = \[\(\[self\.thenNav isEqualToString:@"home"\] \? @"Step 1 of 2: when the check is done, you see your score, then the updates\. " : @"Step 1 of 2: when the check is done, the updates open\. "\)/);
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
  for (const f of ['qac-update.sh', 'qac-check.sh']) assert.match(read(path.join(MAC, f)), /JSH="\$\(cd "\$RES\/\.\." 2>\/dev\/null && pwd -P\)\/MacOS\/QAC Mac Guardian"[\s\S]*QAC_JS_HOST="\$JSH"/, f);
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
    // helper.js: the state of an update log, and a merge written to a file.
    const upd = path.join(dir, 'update.json');
    fs.writeFileSync(upd, JSON.stringify({ version: 1, runs: [{ startedAt: '2026-12-16T05:00:00Z', programs: [{ name: 'Zoom', action: 'update', result: 'done' }, { name: 'X', action: 'update', result: 'failed' }], steps: [] }] }));
    const st = runHost(['helper', 'state', upd]);
    assert.equal(st.status, 0, st.stderr);
    assert.equal(st.stdout, runNode('helper.js', ['state', upd]).stdout);
    assert.match(st.stdout, /"bad":1/);
    const runF = path.join(dir, 'run.json');
    fs.writeFileSync(runF, JSON.stringify({ startedAt: '2026-12-16T06:00:00Z', programs: [] }));
    const out = path.join(dir, 'merged.json');
    const mg = runHost(['helper', '-o', out, 'merge', upd, runF]);
    assert.equal(mg.status, 0, mg.stderr);
    assert.equal(read(out), runNode('helper.js', ['merge', upd, runF]).stdout, 'written as node prints it');
    assert.equal(runHost(['helper', 'state', path.join(dir, 'none.json')]).stdout, 'null\n');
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
  for (const [key, dot, words] of [['better', 'pass', 'Better: '], ['nowCounted', 'pass', 'Now in the score: '], ['worse', 'fail', 'Worse: '],
    ['leftAlone', 'info', 'Left as they are, by choice: '], ['notCounted', 'info', 'Not in the score this time: ']]) {
    assert.ok(ba.includes('for (id x in list(@"' + key + '")) if (QStr(x).length) [items addObject:@[@"' + dot + '", [@"' + words + '" stringByAppendingString:QStr(x)]]];'), key);
  }
  assert.ok(ba.includes('if (!items.count && sa == sb) [items addObject:@[@"info", @"Nothing changed"]];'), '"Nothing changed" never beside a score change');
  const win = read(path.join(ROOT, 'apps', 'windows', 'QacPages.ps1'));
  for (const w of ['Better: ', 'Now in the score: ', 'Worse: ', 'Left as they are, by choice: ', 'Not in the score this time: ']) assert.ok(win.includes("'" + w + "'"), 'the Windows words: ' + w);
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

test('apps/mac: clear space under the sidebar\'s name and tagline before the pages (as on Windows), still fitting a short window', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const rail = between(main, '- (void)makeRail:(CGFloat)h {', '- (void)placeHelpCard {');
  // 18 points more than before (24) under the tagline; 6 more (14) in a window under 700 high, where
  // the list, "Need a hand?" and the version must still fit in 560
  assert.match(rail, /y = MAX\(54 \+ bs\.height, NSMaxY\(tag\.frame\)\) \+ \(tight \? 20 : 42\);/);
  // the rail of icons (no name or tagline) is as it was
  assert.match(rail, /CGFloat y = 54 \+ bs\.height \+ \(tight \? 14 : 24\);/);
  // with less room, "Need a hand?" becomes the small sign or moves up, never over the pages
  const card = between(main, '- (void)layoutHelpCard {', '- (void)navClicked:');
  assert.match(card, /BOOL small = navBottom \+ 12 \+ self\.helpCardH > self\.railVersion\.frame\.origin\.y - 8;/);
  assert.match(card, /BOOL room = top >= navBottom \+ 12;/);
});

test('apps/mac: a long phone or email in "Need a hand?" stays on one line (a little smaller), else breaks only after its "@" before getting small', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const fit = between(main, 'static NSString *QHelpContactFit(', '\n}\n');
  // easy to read before small: one line down to 12 points, by half points, measured as it is drawn;
  // then two lines after the (last) "@" at 12 or more; only then one line down to 10, then two lines
  // down to 9 (never broken inside the domain)
  assert.match(main, /static CGFloat QContactW\(NSString \*s, CGFloat fs\) \{ return ceil\(\[s sizeWithAttributes:@\{NSFontAttributeName: QF\(fs, NO\)\}\]\.width\); \}/);
  assert.match(fit, /NSRange at = \[s rangeOfString:@"@" options:NSBackwardsSearch\];/);
  const steps = [
    'for (CGFloat fs = 14; fs >= 12; fs -= 0.5) if (QContactW(s, fs) <= w) { *size = fs; return s; }',
    'if (mail) for (CGFloat fs = 14; fs >= 12; fs -= 0.5) if (QContactW(a, fs) <= w && QContactW(b, fs) <= w) { *size = fs; return two; }',
    'for (CGFloat fs = 11.5; fs >= 10; fs -= 0.5) if (QContactW(s, fs) <= w) { *size = fs; return s; }',
    'while (fs > 9 && (QContactW(a, fs) > w || QContactW(b, fs) > w)) fs -= 0.5;',
  ];
  let at = -1;
  for (const s of steps) { const i = fit.indexOf(s); assert.ok(i > at, 'in this order: ' + s); at = i; }
  assert.match(fit, /NSString \*two = \[NSString stringWithFormat:@"%@\\n%@", a, b\];/);
  // the card uses it (the room: the card less its margins and the label's own)
  assert.match(main, /NSString \*cs = QHelpContactFit\(hp\[@"contact"\], card\.frame\.size\.width - 32 - 6, &cfs\);\s*self\.helpContact = QText\(card, cs, QF\(cfs, NO\)/);
  // the name line is as it was
  assert.match(main, /self\.helpName = QText\(card, hp\[@"name"\], QF\(15, YES\), QC\(kQInk\), 16, 36, card\.frame\.size\.width - 32\);/);
  // the small sign (a narrow or short window) has the whole contact in its tooltip
  assert.match(main, /NSString \*tip = \[NSString stringWithFormat:@"Need a hand\? %@, %@", hp\[@"name"\], hp\[@"contact"\]\];/);
  // state: the contact read as one line, and its size and lines (checked on a Mac with savehelper)
  assert.match(main, /\[self\.helpContact\.stringValue stringByReplacingOccurrencesOfString:@"\\n" withString:@""\]\] : @"-"\];/);
  assert.match(main, /helpcontact=pt=%\.1f lines=%lu h=%\.0f w=%\.0f/);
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
