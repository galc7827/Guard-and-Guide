'use strict';
/*
 * QAC Mac Updater (qac/mac/): the native app (Objective-C, AppKit, no web pages) that holds the
 * check, the updates, the report and the history in one window. What can be proved off a Mac is
 * proved here: the plain-text rules for the files, that the sources are native (no web view) and
 * use the files and messages the scripts do, that the prebuilt app in qac/mac/bin is the one
 * these sources and the kit's files make (a record of their hashes), and the scripts the app runs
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
const MAC = path.join(ROOT, 'qac', 'mac');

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

test('qac/mac: scripts and sources are plain ASCII with LF line ends and no tabs', () => {
  for (const f of SCRIPTS) {
    const text = read(path.join(MAC, f));
    assert.match(text, /^[\x0a\x20-\x7e]*$/, f + ': plain ASCII, LF only, no tabs');
    assert.ok(text.startsWith('#!/bin/bash\n'), f);
  }
  assert.ok(SOURCES.length >= 5, 'the sources are there');
  for (const f of SOURCES) assert.match(read(path.join(SRC, f)), /^[\x0a\x20-\x7e]*$/, f + ': plain ASCII, LF only, no tabs');
});

test('qac/mac: the app is native (no web view), draws the kit\'s report model and runs only its own scripts', () => {
  const all = SOURCES.map((f) => read(path.join(SRC, f))).join('\n');
  assert.ok(!/WebKit|WKWebView|WebView|loadHTMLString|UIWebView/.test(all), 'no web view anywhere');
  assert.match(all, /JavaScriptCore/);
  assert.match(all, /CheckupEngine\.reportModel\(/, 'the report is the kit\'s engine reportModel');
  for (const f of ['app/kb.js', 'app/engine.js']) assert.ok(all.includes('"' + f + '"') || all.includes('@"' + f + '"'), f);
  // Scripts, and only those, are what it runs.
  for (const sc of ['qac-check.sh', 'qac-update.sh', 'reminder.sh']) assert.ok(all.includes('qac/mac/' + sc), sc);
  assert.ok(!/system\(|popen\(|NSAppleScript|\/usr\/bin\/osascript/.test(all), 'no shell commands built from text');
  assert.ok(!/NSTask[\s\S]{0,40}Terminal/.test(all) && !/com\.apple\.Terminal/.test(all), 'never Terminal');
  // The data folder and its files, and the test settings, are the design's.
  for (const part of ['/checks/', 'scan.json', 'update.json', 'settings.json', 'Library/Application Support/QAC Mac Updater']) assert.ok(all.includes(part), part);
  for (const v of ['QAC_DATA_DIR', 'QAC_AGENTS_DIR', 'QAC_TEST_SAVE_TO', 'QAC_QUICK', 'QAC_UPDATE_DRY_RUN']) assert.ok(all.includes(v), v);
  // The reminder: only with --reminder, and only when the last check is 25 days old or more.
  assert.match(all, /@"--reminder"/);
  assert.match(all, /uninstall-qac-mac\.sh/, "Settings runs the installer's uninstaller");
  assert.match(all, /historydetail/, "History opens one check or update");
  assert.match(all, /daysSinceCheck\] < 25/);
  // The files the app and update-mac.sh talk through are the same ones on both sides.
  const upd = read(path.join(ROOT, 'collect', 'update-mac.sh'));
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

test('qac/mac: built for macOS 10.12 and later; a call 10.12 lacks stops the build unless it is inside an @available check', () => {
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

test('qac/mac/bin: the prebuilt app is the one these sources and the kit\'s files make', () => {
  const rec = read(path.join(MAC, 'bin', 'built.sha256')).trim().split(/\r?\n/).map((l) => l.split(/\s{2}/));
  const want = new Map(rec.map(([h, f]) => [f, h]));
  for (const f of SOURCES) assert.equal(want.get('qac/mac/src/' + f), sha(lf(path.join(SRC, f))), f + ' changed since the app was built (run qac/mac/build-app.sh on a Mac)');
  assert.equal([...want.keys()].filter((f) => f.startsWith('qac/mac/src/')).length, SOURCES.length, 'a source was added or removed since the app was built');
  const exe = 'qac/mac/bin/QAC Mac Updater.app/Contents/MacOS/QAC Mac Updater';
  assert.equal(want.get(exe), sha(fs.readFileSync(path.join(ROOT, exe))), 'the program is not the one that was built');
  // What is inside it is the kit's own files as they are now.
  const res = path.join(MAC, 'bin', 'QAC Mac Updater.app', 'Contents', 'Resources');
  const pairs = [['collect/assess-mac.sh', 'collect/assess-mac.sh'], ['collect/update-mac.sh', 'collect/update-mac.sh'], ['collect/rules.json', 'collect/rules.json'],
    ['collect/mac-update/helper.js', 'collect/mac-update/helper.js'], ['collect/mac-update/jxa-check.js', 'collect/mac-update/jxa-check.js'],
    ['app/kb.js', 'app/kb.js'], ['app/engine.js', 'app/engine.js'], ['app/password.js', 'app/password.js'], ['qac/mac/qac-check.sh', 'qac/mac/qac-check.sh'], ['qac/mac/qac-update.sh', 'qac/mac/qac-update.sh'], ['qac/mac/reminder.sh', 'qac/mac/reminder.sh']];
  for (const [inside, kit] of pairs) assert.equal(sha(lf(path.join(res, inside))), sha(lf(path.join(ROOT, kit))), inside + ' in the app is not the kit\'s current file (rebuild the app)');
  // ...always with LF line ends, whatever checkout it was built from.
  for (const [inside] of pairs) assert.ok(!fs.readFileSync(path.join(res, inside)).includes(13), inside + ' in the app has CR line ends');
  for (const gone of ['collect/mac-update/window.html', 'collect/mac-update/window.js', 'collect/mac-update/start.html']) assert.ok(!fs.existsSync(path.join(res, gone)), gone + ' is not part of the app');
  const info = read(path.join(MAC, 'bin', 'QAC Mac Updater.app', 'Contents', 'Info.plist'));
  assert.match(info, /com\.qac\.macupdater/);
  assert.match(info, /<key>LSMinimumSystemVersion<\/key>\s*<string>10\.12<\/string>/);
  // The program itself says the same: its Intel part opens on macOS 10.12 (Sierra).
  assert.equal(machoMinMacOS(fs.readFileSync(path.join(ROOT, exe)), 0x01000007), '10.12', 'the Intel program runs on macOS 10.12');
  assert.ok(fs.existsSync(path.join(res, 'AppIcon.icns')));
  assert.equal(sha(fs.readFileSync(path.join(res, 'AppIcon.icns'))), sha(fs.readFileSync(path.join(ROOT, 'qac', 'brand', 'QAC.icns'))), 'the app has the QAC icon');
});

test('qac/mac: the Passwords page keeps what is typed to itself (shared/PASSWORD.md)', () => {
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

test('qac/mac: animations are quick and stop when the Mac asks for reduced motion (and in tests)', () => {
  const ui = read(path.join(SRC, 'QacUI.m'));
  const main = read(path.join(SRC, 'QacMain.m'));
  assert.match(ui, /accessibilityDisplayShouldReduceMotion/);
  assert.match(ui, /BOOL QMotion\(void\)/);
  assert.match(main, /QSetMotion\([^;]*!ctl\.length/, 'off when a test drives the window, unless QAC_MOTION asks');
  // Quick: under half a second, but for the score ring's sweep and the confetti, which hold nothing up.
  const longer = { sweep: 0.8, fall: 1.8 };
  for (const m of ui.matchAll(/ctx\.duration = QDur\(([\d.]+)\)|QTween\([^,]+, @"(\w+)", ([\d.]+)/g)) assert.ok(Number(m[1] || m[3]) <= (longer[m[2]] || 0.5), 'short: ' + m[0]);
});

test('qac/mac: the QAC look (qac/DESIGN.md): green sidebar over the page, road-sign typeface from the Mac itself, a window that does not come back by itself', () => {
  const h = read(path.join(SRC, 'Qac.h'));
  const ui = read(path.join(SRC, 'QacUI.m'));
  const main = read(path.join(SRC, 'QacMain.m'));
  // the colours of the look
  for (const [k, v] of [['kQGreen', '0x0E5C3A'], ['kQDeep', '0x0A4A2E'], ['kQPaper', '0xF4F5F1'], ['kQInk', '0x15201A'], ['kQRailW', '248']]) assert.match(h, new RegExp(`\\b${k}\\b[^\\n]*${v}`), k);
  // the sign typeface is the Mac's own DIN (no font is downloaded or put in the app), else the system's bold
  assert.match(ui, /NSFont \*QSignFont\(CGFloat size\) \{\s*NSFont \*f = \[NSFont fontWithName:@"DINAlternate-Bold" size:size\];\s*return f \?: \[NSFont systemFontOfSize:size weight:NSFontWeightBold\];/);
  const files = (d) => fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? files(path.join(d, e.name)) : [e.name]));
  assert.ok(!files(MAC).some((f) => /\.(ttf|otf|ttc|woff2?)$/i.test(f)), 'no font files');
  // the window: content under a clear title bar, the sidebar drawn above the page, not reopened by macOS
  assert.match(main, /NSWindowStyleMaskFullSizeContentView/);
  assert.match(main, /self\.win\.titlebarAppearsTransparent = YES;/);
  assert.match(main, /self\.win\.restorable = NO;/);
  assert.match(main, /\[root addSubview:self\.railView positioned:NSWindowAbove relativeTo:nil\];/, 'the scroll view may draw past its edge: the sidebar stays on top');
  assert.match(ui, /@implementation QRail[\s\S]*?- \(NSView \*\)hitTest:[\s\S]*?return v == self \? nil : v;/, 'the green itself lets the window be dragged');
  // An app for macOS 10.12 gets the old text layout, which sets DIN's lines far apart and low: its
  // lines have a fixed height wherever it is used, also when a label's words change later (never
  // stringValue on a label, only on the boxes people type in) and when it is drawn by hand.
  assert.match(ui, /void QSignLines\(NSMutableParagraphStyle \*ps, NSFont \*f\) \{\s*if \(!\[f\.fontName hasPrefix:@"DIN"\]\) return;\s*ps\.lineSpacing = 0;\s*ps\.minimumLineHeight = ps\.maximumLineHeight = ceil\(f\.pointSize \* 1\.17\);/);
  for (const fn of ['NSTextField *QAttrText(', 'NSTextField *QLine(', 'void QSetText(']) assert.match(ui.slice(ui.indexOf(fn), ui.indexOf('\n}\n', ui.indexOf(fn))), /QSignLines\(ps, f\);/, fn);
  const inputs = /^(\[self pwField\]|self\.pwSecure|self\.pwPlain|self\.search|self\.helpNameBox|self\.helpContactBox|was|now|f)$/;
  for (const f of SOURCES) {
    for (const m of read(path.join(SRC, f)).matchAll(/([\w.\]\[ ]+?)\.stringValue = /g)) assert.match(m[1].trim(), inputs, `${f}: ${m[0]} (use QSetText for a label)`);
  }
  const pw = read(path.join(SRC, 'QacPassword.m'));
  assert.match(pw.slice(pw.indexOf('static void DrawCentered('), pw.indexOf('drawWithRect:')), /QSignLines\(ps, at\[NSFontAttributeName\]\);/, 'the sign\'s words keep their line height');
});

test('qac/mac: "Need a hand?" shows only a valid QAC helper.json from the data folder, as plain text', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const model = read(path.join(SRC, 'QacModel.m'));
  // the installer's file, by its exact name, in the data folder; a regular file of at most 4 KB
  assert.match(main, /- \(NSDictionary \*\)helperInfo \{\s*NSString \*p = \[self\.dataDir stringByAppendingPathComponent:@"QAC helper\.json"\];\s*NSDictionary \*a = \[\[NSFileManager defaultManager\] attributesOfItemAtPath:p error:nil\];\s*if \(!a \|\| !\[a\.fileType isEqualToString:NSFileTypeRegular\] \|\| a\.fileSize > 4096\) return nil;\s*return QHelperFrom\(QReadFile\(p\)\);/);
  assert.match(main, /Library\/Application Support\/QAC Mac Updater/);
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

test('qac/mac: Settings > "Who to ask for help" changes the "Need a hand?" card (qac/DESIGN.md): its words, a safe write, Remove only when someone is set', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const pages = read(path.join(SRC, 'QacPages.m'));
  const model = read(path.join(SRC, 'QacModel.m'));
  const design = read(path.join(ROOT, 'qac', 'DESIGN.md')).replace(/\r\n/g, '\n');
  const settings = pages.slice(pages.indexOf('- (void)buildSettings {'), pages.indexOf('// ------------------------------------------------------------------ Checking'));
  // The words of qac/DESIGN.md, in the app as Objective-C strings (a quote is \").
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

test('qac/mac: Settings saves and removes "QAC helper.json" safely (the real code, compiled and run on a Mac)', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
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

test('reminder.sh: writes the monthly LaunchAgent (day 1 to 28 at 10:00), reports it and removes it; never loads it in tests', { skip }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-rem-'));
  try {
    const env = { QAC_AGENTS_DIR: posix(path.join(dir, 'LaunchAgents')) };
    const plist = path.join(dir, 'LaunchAgents', 'com.qac.macupdater.reminder.plist');
    const sh = posix(path.join(MAC, 'reminder.sh'));
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'off');
    const on = bash(sh, ['on', '/Applications/QAC Mac Updater.app', '15'], env);
    assert.equal(on.status, 0, on.stderr);
    const text = read(plist);
    assert.match(text, /<key>Label<\/key>\s*<string>com\.qac\.macupdater\.reminder<\/string>/);
    assert.match(text, /<string>\/usr\/bin\/open<\/string>\s*<string>-a<\/string>\s*<string>\/Applications\/QAC Mac Updater\.app<\/string>\s*<string>--args<\/string>\s*<string>--reminder<\/string>/);
    assert.match(text, /<key>StartCalendarInterval<\/key>\s*<dict>\s*<key>Day<\/key>\s*<integer>15<\/integer>\s*<key>Hour<\/key>\s*<integer>10<\/integer>/);
    assert.match(text, /<key>RunAtLoad<\/key>\s*<false\/>/);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'on 15');
    // A day outside the month is brought in; the app path is escaped; changing the day replaces the agent.
    bash(sh, ['on', '/Applications/Pat & Co/QAC Mac Updater.app', '31'], env);
    assert.match(read(plist), /<integer>28<\/integer>/);
    assert.match(read(plist), /Pat &amp; Co/);
    bash(sh, ['on', '/Applications/QAC Mac Updater.app', '0'], env);
    assert.match(read(plist), /<integer>1<\/integer>/);
    assert.equal(fs.readdirSync(path.join(dir, 'LaunchAgents')).length, 1);
    assert.equal(bash(sh, ['off'], env).status, 0);
    assert.equal(fs.existsSync(plist), false);
    assert.equal(bash(sh, ['status'], env).stdout.trim(), 'off');
    assert.equal(bash(sh, ['on'], env).status, 2, 'it needs the app');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// ------------------------------------------------------------------ qac-check.sh

// A stand-in for assess-mac.sh: the same protocol lines (it is run with --ui), and a before.json.
const FAKE_ASSESS = `#!/bin/bash
DATA=""; ANSWERS=""
while [ $# -gt 0 ]; do case "$1" in --data) shift; DATA="$1" ;; --answers-file) shift; ANSWERS="$1" ;; esac; shift; done
echo "$CHECKUP_SCRATCH|$CHECKUP_BACKUP_DIR|$ANSWERS|$QAC_QUICK" > "$CK_OUT/args.txt"
printf '%s\\n' '@@CHECKUP@@{"t":"start","phase":"pre","total":3}'
printf '%s\\n' '@@CHECKUP@@{"t":"step","name":"Computer"}'
printf '%s\\n' 'noise that is not protocol'
[ -f "$CK_OUT/slow" ] && { echo $$ > "$CK_OUT/pid"; sleep 30; }
printf '%s\\n' '@@CHECKUP@@{"t":"step","name":"Storage"}'
[ -f "$CK_OUT/fail" ] && { echo "Something broke" >&2; exit 1; }
printf '%s\\n' '@@CHECKUP@@{"t":"step","name":"Saving"}'
mkdir -p "$DATA/Test Mac - ABCD/2026-12-15 1000"
echo '{"schema":"checkup/1","phase":"pre","platform":"macos"}' > "$DATA/Test Mac - ABCD/2026-12-15 1000/before.json"
printf '%s\\n' '@@CHECKUP@@{"t":"done","phase":"pre","file":"x","quick":[]}'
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
  const start = (extraEnv) => spawn(bashPath, [posix(path.join(MAC, 'qac-check.sh')), posix(res), posix(runDir), posix(data)], { env: Object.assign({}, env, extraEnv || {}), stdio: 'ignore' });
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
    // The check ran in a scratch folder of its own, with its Mac-wide backup copy kept out of the way,
    // and asked for the quick check when told to.
    const [scratch, backup, answers, quick] = read(path.join(c.out, 'args.txt')).trim().split('|');
    assert.ok(scratch.includes('/run/check/') && backup.includes('/run/check/') && answers.includes('/run/check/'));
    assert.equal(quick, '1');
    assert.equal(fs.existsSync(path.join(c.runDir, 'check')), false, 'the scratch folder is removed');
    // A second check is a second folder.
    const p2 = c.start();
    assert.equal(await exited(p2), 0);
    assert.equal(fs.readdirSync(path.join(c.data, 'checks')).length, 2);
  } finally {
    c.cleanup();
  }
});

test('qac-check.sh: when the check fails nothing is saved and the last line says why', { skip }, async () => {
  const c = makeCheck();
  try {
    write(path.join(c.out, 'fail'), '');
    assert.equal(await exited(c.start()), 1);
    const last = c.progress().at(-1);
    assert.equal(last.t, 'end');
    assert.equal(last.error, 'Something broke');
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
  for (const f of ['update-mac.sh', 'rules.json']) write(path.join(res, 'collect', f), read(path.join(ROOT, 'collect', f)));
  for (const f of fs.readdirSync(path.join(ROOT, 'collect', 'mac-update'))) {
    if (['helper.js', 'jxa-check.js', 'window.html'].includes(f)) write(path.join(res, 'collect', 'mac-update', f), read(path.join(ROOT, 'collect', 'mac-update', f)));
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
    CK_STUB: D, CHECKUP_ROOT: posix(root), CHECKUP_USER: 'pat', CHECKUP_PLISTBUDDY: posix(path.join(bin, 'PlistBuddy')),
    CHECKUP_INDEX_FILE: 'none', CHECKUP_NET_URL: 'http://net.test/check', CHECKUP_OPEN_WAIT: '0', CHECKUP_SU_TIMEOUT: '20', TZ: 'UTC', LC_ALL: 'C'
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

test('update-mac.sh --embed: no window of its own; the app sends the plan through STATE files and gets the progress lines', { skip }, async () => {
  const mac = makeUpdateMac();
  try {
    const visit = path.join(mac.dir, 'visit', 'v');
    write(path.join(visit, 'before.json'), JSON.stringify(SCAN));
    fs.mkdirSync(mac.runDir, { recursive: true });
    const p = mac.direct(['--embed', posix(mac.runDir), '--visit', posix(visit), '--nickname', 'Pat\'s Mac']);
    const choices = await choose(mac, PLAN);
    assert.equal(choices.label, 'Pat\'s Mac');
    assert.deepEqual(choices.programs.map((x) => x.name), ['zoom.us'], 'Apple\'s own apps are not listed');
    assert.equal(await exited(p), 0);
    const got = mac.progress();
    assert.deepEqual(got.filter((l) => l.t === 'tasks').map((l) => l.tasks.map((t) => t.title)), [['Open Software Update in System Settings']]);
    const end = got.at(-1);
    assert.deepEqual([end.t, end.saved, end.dryRun, end.error], ['end', true, false, '']);
    assert.equal(fs.existsSync(path.join(mac.dir, 'tmp-window')), false);
    // What it did is in the visit's update.json: the macOS step and the ignored program.
    const log = JSON.parse(read(path.join(visit, 'update.json')));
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
    const visit = path.join(mac.dir, 'visit', 'v');
    write(path.join(visit, 'before.json'), JSON.stringify(SCAN));
    fs.mkdirSync(mac.runDir, { recursive: true });
    const p = mac.direct(['--embed', posix(mac.runDir), '--visit', posix(visit), '--dry-run']);
    const choices = await choose(mac, PLAN);
    assert.equal(choices.dryRun, true);
    assert.equal(await exited(p), 0);
    const end = mac.progress().at(-1);
    assert.deepEqual([end.t, end.saved, end.dryRun], ['end', false, true]);
    assert.equal(fs.existsSync(path.join(visit, 'update.json')), false);
    assert.equal(mac.log('open').length, 0);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh --embed: it stops when the app is gone, before the plan', { skip: skip || (process.platform === 'win32' && 'process numbers differ between Windows and Git Bash') }, async () => {
  const mac = makeUpdateMac();
  try {
    const visit = path.join(mac.dir, 'visit', 'v');
    write(path.join(visit, 'before.json'), JSON.stringify(SCAN));
    fs.mkdirSync(mac.runDir, { recursive: true });
    const app = spawn('sleep', ['300'], { stdio: 'ignore' });
    const p = mac.direct(['--embed', posix(mac.runDir), '--watch-pid', String(app.pid), '--visit', posix(visit)]);
    await waitFor(() => mac.progress().some((l) => l.t === 'choices'), 60000, 'the choices');
    app.kill();
    assert.equal(await exited(p), 0, 'it exits quietly');
    assert.equal(fs.existsSync(path.join(visit, 'update.json')), false);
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
  } finally {
    mac.cleanup();
  }
});

// ------------------------------------------------------------------ the app, on a Mac

test('build-app.sh: on a Mac it makes a universal native app for macOS 10.12 or later, with the scripts inside, an icon and a seal', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-build-'));
  try {
    const r = spawnSync('/bin/bash', [path.join(MAC, 'build-app.sh'), dir], { encoding: 'utf8', timeout: 300000 });
    assert.equal(r.status, 0, r.stderr);
    const app = path.join(dir, 'QAC Mac Updater.app');
    assert.equal(r.stdout.trim(), app);
    const exe = path.join(app, 'Contents', 'MacOS', 'QAC Mac Updater');
    const archs = spawnSync('/usr/bin/lipo', ['-archs', exe], { encoding: 'utf8' }).stdout.trim().split(/\s+/).sort();
    assert.deepEqual(archs, ['arm64', 'x86_64'], 'Intel and Apple Silicon');
    const ver = spawnSync('/usr/bin/otool', ['-arch', 'x86_64', '-l', exe], { encoding: 'utf8' }).stdout;
    assert.match(ver, /LC_VERSION_MIN_MACOSX[\s\S]{0,60}version 10\.12/, 'the Intel program runs on macOS 10.12');
    assert.equal(machoMinMacOS(fs.readFileSync(exe), 0x01000007), '10.12', 'the test\'s own reader agrees with otool');
    const res = path.join(app, 'Contents', 'Resources');
    for (const f of ['collect/assess-mac.sh', 'collect/update-mac.sh', 'collect/rules.json', 'collect/mac-update/helper.js', 'collect/mac-update/jxa-check.js',
      'app/engine.js', 'app/kb.js', 'app/password.js', 'qac/mac/qac-check.sh', 'qac/mac/qac-update.sh', 'qac/mac/reminder.sh', 'AppIcon.icns']) {
      assert.ok(fs.existsSync(path.join(res, f)), f);
    }
    assert.equal(spawnSync('/usr/bin/codesign', ['--verify', '--deep', app]).status, 0, 'the seal is good');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// ---------------------------------------------------------------------------------- wording
test('qac/mac: nothing the app says uses the kit\'s own words (owner, stick, USB, BEFORE/AFTER, Start Check-Up, technician)', { skip }, () => {
  const bad = { test: (s) => /\b(owner|stick|usb|technician|start check-up|kit)\b/i.test(s) || /\b(BEFORE|AFTER)\b/.test(s) };
  // 1. The app's own text: every string in the sources.
  for (const f of fs.readdirSync(path.join(MAC, 'src')).filter((n) => n.endsWith('.m'))) {
    for (const line of fs.readFileSync(path.join(MAC, 'src', f), 'utf8').split('\n')) {
      const code = line.replace(/^\s*\/\/.*$/, '');
      for (const m of code.matchAll(/@"((?:[^"\\]|\\.)*)"/g)) assert.ok(!bad.test(m[1]), `${f}: ${m[1]}`);
    }
  }
  // 2. What update-mac.sh says when the app runs it (CHECKUP_QAC=1, set by qac-update.sh): the same
  //    steps in plain words; its own wording (without CHECKUP_QAC) is unchanged.
  assert.match(fs.readFileSync(path.join(MAC, 'qac-update.sh'), 'utf8'), /CHECKUP_QAC=1 /);
  const run = (env) => spawnSync(bashPath, [path.join(ROOT, 'collect', 'update-mac.sh'), '--visit', path.join(os.tmpdir(), 'qac-no-such-visit')], { env: { ...process.env, ...env }, encoding: 'utf8' });
  const qac = run({ CHECKUP_QAC: '1' });
  assert.equal(qac.status, 1);
  assert.match(qac.stdout, /Choose Check my Mac first/);
  assert.ok(!bad.test(qac.stdout), qac.stdout);
  const kit = run({ CHECKUP_QAC: '' });
  assert.match(kit.stdout, /BEFORE check-up. Run Start Check-Up/);
  // 3. Every line of update-mac.sh and helper.js with a kit word in what it says is either the kit's
  //    own wording, kept apart by CHECKUP_QAC / qacMode(), or not shown to anyone (a comment).
  for (const f of ['collect/update-mac.sh', 'collect/mac-update/helper.js']) {
    const lines = fs.readFileSync(path.join(ROOT, f), 'utf8').split('\n');
    lines.forEach((line, i) => {
      if (/^\s*(#|\/\/)/.test(line) || /before\.json/.test(line)) return;   // (a file name in an error nobody sees)
      if (!/(echo|say|FAIL_DETAIL=|FAIL_MSG=|OPEN_SKIP=|finish_program|why =|r\.how =|run_text|Error\()/.test(line)) return;
      if (!/(Terminal|BEFORE|AFTER|Start Check-Up|check-up|UPDATE again)/.test(line)) return;
      assert.ok(/CHECKUP_QAC|qacMode\(\)/.test(line + '\n' + (lines[i - 1] || '') + '\n' + (lines[i + 1] || '')), `${f}:${i + 1} has kit wording that QAC mode does not replace: ${line.trim()}`);
    });
  }
});

// ---------------------------------------------------------------------------------- Learn about AI
// The page of qac/shared/AI.md: its words in its order, its five links and no other, opened in one
// place that refuses any other address. (test/qac-ai.test.js checks that both apps say the same.)
const AI_MD = path.join(ROOT, 'qac', 'shared', 'AI.md');
const AI_SRC = path.join(SRC, 'QacAi.m');
const AI_URLS = [
  'https://canadians.ailiteracyforall.ca/the-course',
  'https://lescanadiens.xn--littratieeniapourtous-e5b.ca/le-cours',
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
  'Free', 'Online', 'English and French',
  'Six chapters you can take online, in English or French. It is free for everyone in Canada.',
  'Start the course',
  'Le cours en fran\\u00e7ais',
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
  'Government of Canada websites end in canada.ca or gc.ca. Check the address at the top of your browser before you trust a page or an email that says it is from the government.',
  'Also free: courses for students and teachers',
  'A 3-hour course for college and university students, and a course for teachers from kindergarten to grade 12.',
  'For students', 'For teachers',
  'These buttons only open the course websites. Nothing from this computer is sent anywhere.',
];
const aiLinksBlock = (src) => src.slice(src.indexOf('// ---- the links'), src.indexOf('// ---- end of the links'));

test('qac/mac: the Learn about AI page says the words of qac/shared/AI.md, in its order and its look', () => {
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
  assert.match(src, /@\[@\[@"Free", @"good"\], @\[@"Online", @"ready"\], @\[@"English and French", @"neutral"\]\]/, 'the pills and their kinds');
  assert.match(src, /QMakeLineIcon\(c3, @"shield"/, 'the shield on the proof card');
  assert.match(src, /QWhatToDo\(c3, @"Good to know:"/, 'the paper box on the proof card');
  assert.match(src, /QMakeLineIcon\(col, @"lock"[^\n]*\n[^\n]*@"These buttons only open/, 'the privacy line with its lock');
  // the buttons: which is primary, and which link each one opens (its place in the list)
  const buttons = [...src.matchAll(/aiButton:@"([^"]+)" style:(\d) link:(kAi\w+)/g)].map((m) => [m[1], +m[2], m[3]]);
  assert.deepEqual(buttons, [['Start the course', 0, 'kAiCourse'], ['Le cours en fran\\u00e7ais', 1, 'kAiFrench'], ['See the Government of Canada page', 1, 'kAiProof'],
    ['For students', 1, 'kAiStudents'], ['For teachers', 1, 'kAiTeachers']]);
  assert.match(src, /enum \{ kAiCourse = 0, kAiFrench = 1, kAiProof = 2, kAiStudents = 3, kAiTeachers = 4 \};/);
  assert.equal((src.match(/@selector\(aiLinkPressed:\)/g) || []).length, 1, 'every link button is made by aiButton');
});

test('qac/mac: the Learn about AI page opens its five links and nothing else, through one function', () => {
  const src = read(AI_SRC);
  // the list is the five of AI.md, in its order, and no other address is written in the app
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

test('qac/mac: the Learn about AI links refuse any other address (compiled and asked on a Mac; nothing is opened)', { skip: process.platform !== 'darwin' && 'needs a Mac (clang)' }, () => {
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

test('qac/mac: "Learn about AI" is in the sidebar after "Password strength", with the light bulb of qac/shared/AI.md', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const ui = read(path.join(SRC, 'QacUI.m'));
  assert.match(main, /@\[@"passwords", @"Password strength"\], @\[@"ai", @"Learn about AI"\], @\[@"settings", @"Settings"\]\]/);
  assert.match(main, /else if \(\[p isEqualToString:@"ai"\]\) \[self buildAi\];/, 'the page is drawn by buildAi');
  assert.match(main, /goto overview\|history\|passwords\|ai\|settings/, 'the test control opens it with goto ai');
  assert.match(read(path.join(SRC, 'Qac.h')), /@interface QApp \(Ai\)\s*- \(void\)buildAi;\s*@end/);
  assert.match(ui, /@"passwords": @"lock", @"ai": @"bulb", @"settings": @"sliders"/);
  const bulb = read(AI_MD).match(/icon: a light bulb[^`]*`([^`]+)`/)[1];
  assert.ok(ui.includes('@"bulb": @[@"' + bulb + '"]'), 'the bulb is the path of AI.md');
});
