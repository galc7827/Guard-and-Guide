// The report's buttons in the Mac app (apps/mac/src/QacFix.m): blocking the notifications of websites, removing
// extensions in the browser, and turning protection on (apps/mac/qac-protect.sh). The settings, tools and browsers are
// always stand-ins in a folder of the test: nothing of the computer it runs on is read, closed, opened or changed.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn, spawnSync } = require('child_process');
const Engine = require('../apps/core/app/engine.js');

const ROOT = path.join(__dirname, '..');
const MAC = path.join(ROOT, 'apps', 'mac');
const SRC = path.join(MAC, 'src');
const read = (p) => fs.readFileSync(p, 'utf8');
const between = (src, from, to) => { const i = src.indexOf(from), j = src.indexOf(to, i + from.length); assert.ok(i >= 0 && j > i, from); return src.slice(i, j); };
const code = (src) => src.replace(/(^|\s)\/\/.*$/gm, '$1');   // (without its comments)
function write(file, text, mode) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text, mode ? { mode } : undefined);
}
const withDir = (go) => {
  const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'qac-fix-')));
  try { go(dir); } finally { fs.rmSync(dir, { recursive: true, force: true }); }
};

// ------------------------------------------------------------------ what the sources hold to

test('apps/mac: the report\'s buttons: only on the newest report, only this person\'s browsers, and never by force', () => {
  const fix = code(read(path.join(SRC, 'QacFix.m'))), pages = read(path.join(SRC, 'QacPages.m'));
  assert.match(pages, /if \(!detail\) cy = \[self fixPart:/, 'a check of the past has no buttons');
  assert.match(pages, /if \(!detail && !\[@\[@"warn", @"fail"\] containsObject:st\]\) b = \[self fixPart:/, 'nor to change what is kept');
  assert.match(fix, /\[QStr\(p\[@"user"\]\) isEqualToString:NSUserName\(\)\]/);
  assert.doesNotMatch(fix, /forceTerminate|SIGKILL|SIGTERM|killall|pkill/, 'a browser is asked to quit, never ended');
  for (const m of fix.matchAll(/\bkill\(([^;]*?)\)/g)) assert.match(m[1], /, 0$/, 'kill only asks whether it still runs: ' + m[0]);
  // It runs open (for a browser) and its own script, and nothing else.
  assert.deepEqual([...new Set([...fix.matchAll(/RunTool\(@"([^"]+)"/g)].map((m) => m[1]))].sort(), ['/bin/bash', '/usr/bin/open']);
  assert.equal((fix.match(/QLaunch\(/g) || []).length, 1, 'both through one function');
  // The only address: a browser's own page about one extension, by its 32 letters, made in one place.
  const page = between(fix, 'static NSString *QExtensionPage(', '\n}\n');
  assert.match(page, /isEqual:kFirefox\]\) return @"about:addons";/);
  assert.match(page, /Fits\(ext, @"\[a-p\]\{32\}"\) \? \[NSString stringWithFormat:@"%@:\/\/extensions\/\?id=%@", pages, ext\] : nil;/);
  assert.doesNotMatch(fix.replace(page, ''), /:\/\/|about:|URLWithString|openURL/);
  assert.deepEqual([...between(fix, 'static NSDictionary *Browsers(void)', '\n}\n').matchAll(/@"pages": @"(\w+)"/g)].map((m) => m[1]), ['chrome', 'edge', 'brave']);
  // The words are the report's own; the sheet adds only these.
  const own = [...fix.matchAll(/@"((?:[^"\\]|\\.)*)"/g)].map((m) => m[1]).filter((s) => /[A-Z][a-z]+ |, [a-z]+ [a-z]+| [a-z]+ [a-z]+ /.test(s));
  assert.deepEqual(own.filter((s) => !/^(Google Chrome|Microsoft Edge|Mozilla Firefox|Brave Browser|Secure Preferences|Local State|Library\/Application Support|Default\|Profile |SELF MATCHES|fix=|fixrow=)/.test(s)),
    [' Check again to update your score.', 'The person is putting something right', ', turned off']);
  // A file is replaced in one go, never through a link, and nothing of it is kept or logged.
  assert.match(fix, /O_RDONLY \| O_NOFOLLOW/);
  assert.match(fix, /mkstemp\(tmp\)[\s\S]*fchmod\(fd, st\.st_mode & 07777\)[\s\S]*fsync\(fd\)[\s\S]*rename\(tmp, path\.fileSystemRepresentation\)[\s\S]*unlink\(tmp\)/);
  assert.match(fix, /p = \[\[QFixPanel alloc\][\s\S]*p\.contentView = \[\[QFlip alloc\]/);
  assert.equal((fix.match(/\.contentView = |setContentView:/g) || []).length, 1, 'a sheet on the screen keeps its content view: macOS 26 leaves a new one blank');
  assert.doesNotMatch(fix, /NSLog|printf\(stderr|writeToFile|createFileAtPath|copyItemAtPath|NSTemporaryDirectory/);
});

test('apps/mac: a test folder of browsers keeps the real ones out of it', () => {
  const fix = read(path.join(SRC, 'QacFix.m'));
  assert.match(between(fix, '- (NSArray *)fixApp:', '\n}\n'), /if \(\[self fixTesting\]\) \{[\s\S]*return p\.count == 3 && \[p\[0\] isEqualToString:browser\] \? @\[p\[1\], p\[2\]\] : nil;\s*\}[\s\S]*Browsers\(\)\[browser\]\[@"id"\]/,
    'the real browser is looked for only without QAC_BROWSERS_DIR');
  assert.match(between(fix, '- (BOOL)fixStart:', '\n}\n'), /if \(\[self fixTesting\]\) \{\s*\[own addObject:\[@"--user-data-dir=" /);
});

// ------------------------------------------------------------------ qac-protect.sh

function findBash() {
  if (process.platform !== 'win32') return '/bin/bash';
  const cands = [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Programs')]
    .filter(Boolean).map((d) => path.join(d, 'Git', 'bin', 'bash.exe'));
  return cands.find((p) => fs.existsSync(p)) || null;
}
const bashPath = findBash();
const skip = !bashPath && 'bash not found';
const posix = (p) => (process.platform === 'win32' ? p.replace(/\\/g, '/').replace(/^([A-Za-z]):/, (m, d) => '/' + d.toLowerCase()) : p);
const PROTECT = path.join(MAC, 'qac-protect.sh');

test('qac-protect.sh: asks macOS once, in plain words, runs a fixed text as administrator, and reads each setting back', { skip }, () => withDir((dir) => {
  const asked = path.join(dir, 'asked.txt'), state = path.join(dir, 'state');
  // osascript stood in for: writes down what it was given and its environment, and answers as told.
  const osa = path.join(dir, 'osascript'), fw = path.join(dir, 'socketfilterfw');
  write(osa, `#!/bin/bash\n{ for a in "$@"; do printf '<%s>\\n' "$a"; done; echo "env: $(env | sed 's/=.*//' | sort | tr '\\n' ' ')"; } > '${posix(asked)}'\n[ -f '${posix(dir)}/says.txt' ] && { cat '${posix(dir)}/says.txt' >&2; exit 1; }\nexit 0\n`, 0o755);
  write(fw, `#!/bin/bash\n[ "$1" = "--getglobalstate" ] && cat '${posix(dir)}/fw.txt'\n`, 0o755);
  // (shell functions are found before any program: the settings of this computer are not read)
  const stand = `defaults() { [ "$1" = read ] || exit 9; cat "$CK_STATE/$3" 2>/dev/null; }; spctl() { [ "$1" = "--status" ] || exit 9; cat "$CK_STATE/spctl"; }; export -f defaults spctl; bash "$0" "$@"`;
  const run = (...ids) => {
    fs.rmSync(asked, { force: true });
    const r = spawnSync(bashPath, ['-c', stand, posix(PROTECT), ...ids], { encoding: 'utf8', timeout: 60000,
      env: Object.assign({}, process.env, { CK_STATE: posix(state), QAC_OSASCRIPT: posix(osa), QAC_SOCKETFILTERFW: posix(fw), QAC_DATA_DIR: 'something set for the app' }) });
    return [r.status, r.stdout.trim().split('\n').filter(Boolean), fs.existsSync(asked) ? read(asked) : null];
  };
  const set = (o) => { fs.rmSync(state, { recursive: true, force: true }); for (const [k, v] of Object.entries(o)) write(path.join(state, k), v); };
  const AUTO = { AutomaticCheckEnabled: '1', CriticalUpdateInstall: '1', ConfigDataInstall: '1' };

  write(path.join(dir, 'fw.txt'), 'Firewall is enabled. (State = 1)\n');
  set(Object.assign({ spctl: 'assessments enabled\n' }, AUTO));
  let [code_, out, was] = run('firewall');
  assert.deepEqual([code_, out], [0, ['firewall on']]);
  assert.match(was, /<Guard & Guide wants to turn on the firewall\.>\n<\n\/usr\/libexec\/ApplicationFirewall\/socketfilterfw --setglobalstate on>/, 'macOS shows what it is for');
  assert.match(was, /do shell script \(item 2 of argv\) with prompt \(item 1 of argv\) with administrator privileges/);
  assert.match(was, /env: (_ |HOME |OLDPWD |PATH |PWD |SHLVL |WINDIR |SYSTEMROOT |TERM |EXEPATH |MSYSTEM )+\n/, 'nothing set for the app reaches it: ' + was.split('\n').slice(-2)[0]);
  [code_, out, was] = run('firewall', 'gatekeeper', 'updates', 'firewall');
  assert.deepEqual([code_, out], [0, ['firewall on', 'gatekeeper on', 'updates on']], 'each once');
  assert.match(was, /<Guard & Guide wants to turn on the firewall, the app safety check \(Gatekeeper\) and automatic updates\.>/);
  assert.match(was, /spctl --global-enable \|\| \/usr\/sbin\/spctl --master-enable/);
  assert.match(was, /for k in AutomaticCheckEnabled AutomaticDownload CriticalUpdateInstall ConfigDataInstall; do\n {2}\/usr\/bin\/defaults write \/Library\/Preferences\/com\.apple\.SoftwareUpdate \$k -bool true\ndone\n\/usr\/sbin\/softwareupdate --schedule on/);
  assert.doesNotMatch(was, /AutomaticallyInstallMacOSUpdates|AutoUpdate\b/, 'new macOS versions are not installed by themselves');
  // The password given, but the setting is still off (a work Mac, for one).
  write(path.join(dir, 'fw.txt'), 'Firewall is disabled. (State = 0)\n');
  set(Object.assign({ spctl: 'assessments disabled\n' }, AUTO, { ConfigDataInstall: '0' }));
  assert.deepEqual(run('firewall', 'gatekeeper', 'updates')[1], ['firewall off', 'gatekeeper off', 'updates off']);
  // The older words for the firewall, and none at all from the tool: its setting says so.
  write(path.join(dir, 'fw.txt'), '');
  set({ globalstate: '1', spctl: '' });
  assert.deepEqual(run('firewall', 'gatekeeper')[1], ['firewall on', 'gatekeeper off']);
  // The password window closed: nothing else is said.
  for (const why of ['execution error: User canceled. (-128)', 'execution error: The administrator user name or password was incorrect. (-60005)', 'execution error: x (-60006)']) {
    write(path.join(dir, 'says.txt'), why + '\n');
    assert.deepEqual(run('firewall').slice(0, 2), [0, ['cancelled']], why);
  }
  // One command that failed as administrator does not hide what the others did.
  write(path.join(dir, 'says.txt'), 'execution error: The command exited with a non-zero status. (1)\n');
  set({ globalstate: '2', spctl: 'assessments disabled\n' });
  assert.deepEqual(run('firewall', 'gatekeeper')[1], ['firewall on', 'gatekeeper off']);
  // Only the three it knows; anything else is refused before anyone is asked.
  for (const bad of [[], ['firewall', 'sip'], ['firewall; id'], ['$(id)']]) assert.deepEqual([run(...bad)[0], run(...bad)[2]], [2, null], bad.join(' '));
}));

// ------------------------------------------------------------------ the sheets themselves (compiled and asked on a Mac)

const macOnly = process.platform !== 'darwin' && 'needs a Mac (clang)';
// Reads what to do: { res, data, w, h, model, steps }; each step is a word of runControl's "fix" ones, or: wait TEXT (until the
// state has it), card W (the report's page, W wide, every row open), past W (the check that is saved in DATA, opened in History), space / return / left / right
// (that key on the control that has the keyboard), escape, focus N (line N's choice takes it), rm PATH, put PATH|TEXT (a file).
const PROBE = `#undef main
#import "Qac.h"
static void Words(NSView *v, NSMutableArray *all, NSMutableArray *cut) {
  for (NSView *x in v.subviews) {
    if (x.hidden) continue;
    if (([v isKindOfClass:[QCard class]] || [v isKindOfClass:[QFlip class]]) && (NSMaxY(x.frame) > v.bounds.size.height + 1 || NSMaxX(x.frame) > v.bounds.size.width + 1)) [cut addObject:[NSString stringWithFormat:@"outside: %@ %@ in %@", x.class, NSStringFromRect(x.frame), NSStringFromRect(v.bounds)]];
    for (NSView *y in v.subviews) if (y != x && !y.hidden && ([y isKindOfClass:[NSButton class]] || [y isKindOfClass:[QChoices class]]) && [x isKindOfClass:[NSControl class]] && NSIntersectsRect(NSInsetRect(x.frame, 1, 1), NSInsetRect(y.frame, 1, 1))) [cut addObject:[NSString stringWithFormat:@"over: %@ %@", NSStringFromRect(x.frame), NSStringFromRect(y.frame)]];
    NSTextField *t = [x isKindOfClass:[NSTextField class]] ? (NSTextField *)x : nil;
    if (t) {
      NSSize z = [t.cell cellSizeForBounds:NSMakeRect(0, 0, t.cell.wraps ? t.frame.size.width : 100000, 100000)];
      if (z.width > t.frame.size.width + 1 || z.height > t.frame.size.height + 1) [cut addObject:t.stringValue];
      [all addObject:t.stringValue];
    } else if ([x isKindOfClass:[QChoices class]]) [all addObject:[NSString stringWithFormat:@"<%@> %@", ((QChoices *)x).names[((QChoices *)x).selectedSegment], x.accessibilityLabel]];
    else if ([x isKindOfClass:[NSButton class]]) [all addObject:[NSString stringWithFormat:@"[%@]%@", ((NSButton *)x).title, ((NSButton *)x).enabled ? @"" : @" (off)"]];
    Words(x, all, cut);
  }
}
static NSMutableArray *gSaid;
@interface Heard : QApp
@end
@implementation Heard
- (void)announce:(NSString *)t { [gSaid addObject:t]; }
@end
static void Key(NSWindow *w, unichar c) {
  NSString *t = [NSString stringWithCharacters:&c length:1];
  [w sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:w.windowNumber context:nil characters:t charactersIgnoringModifiers:t isARepeat:NO keyCode:c == ' ' ? 49 : c == 27 ? 53 : c == NSLeftArrowFunctionKey ? 123 : c == NSRightArrowFunctionKey ? 124 : 36]];
}
int main(int argc, const char *argv[]) {
  @autoreleasepool {
    NSDictionary *in = [NSJSONSerialization JSONObjectWithData:[[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile] options:NSJSONReadingMutableContainers error:nil];
    [NSApplication sharedApplication];
    gSaid = [NSMutableArray array];
    Heard *a = [[Heard alloc] init];
    a.resDir = in[@"res"];
    a.dataDir = in[@"data"];
    a.model = in[@"model"];
    // (a window far from the screen, in a program that can not come to the front)
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(-30000, -30000, [in[@"w"] doubleValue], [in[@"h"] doubleValue]) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    w.releasedWhenClosed = NO;
    a.win = w;
    a.content = [[QContent alloc] initWithFrame:w.contentView.bounds];
    [w.contentView addSubview:a.content];
    a.scroll = [[NSScrollView alloc] initWithFrame:w.contentView.bounds];
    [a.content addSubview:a.scroll];
    a.scroll.documentView = a.doc = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, 600, 2000)];
    a.col = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, 820, 100)];
    [a.doc addSubview:a.col];
    a.bar = [[QCard alloc] initWithFrame:NSMakeRect(0, 0, 600, 60)];
    [a.content addSubview:a.bar];
    a.b1 = QBtn(a.bar, @"OK", 0, nil, NULL, 0, 0);
    a.b2 = QBtn(a.bar, @"Stop", 1, nil, NULL, 0, 0);
    a.curPage = @"overview";
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *step in in[@"steps"]) @autoreleasepool {
      NSArray *p = [step componentsSeparatedByString:@" "];
      NSString *rest = p.count > 1 ? [step substringFromIndex:[p[0] length] + 1] : @"";
      NSMutableDictionary *o = [@{@"step": step} mutableCopy];
      NSDate *end = [NSDate dateWithTimeIntervalSinceNow:40];
      if ([p[0] isEqual:@"wait"]) {
        while (![(a.fixSheet ? [a fixState] : @"closed") containsString:rest] && [end timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        if ([end timeIntervalSinceNow] <= 0) o[@"late"] = @YES;
      } else if ([p[0] isEqual:@"card"] || [p[0] isEqual:@"past"]) {
        QW = [p[1] doubleValue];
        a.col.frame = NSMakeRect(0, 0, QW, 100);
        for (NSView *x in [a.col.subviews copy]) [x removeFromSuperview];
        NSMutableArray *all = [NSMutableArray array], *cut = [NSMutableArray array];
        a.openRows = [NSMutableSet set];
        for (int i = 0; i < 20; i++) [a.openRows addObject:[NSString stringWithFormat:@"%d", i]];
        if ([p[0] isEqual:@"card"]) [a buildOverview];
        else { [a loadModel]; a.curPage = @"historydetail"; a.histIndex = 0; [a buildHistoryDetail]; a.curPage = @"overview"; a.model = in[@"model"]; }
        Words(a.col, all, cut);
        o[@"words"] = all; o[@"cut"] = cut;
      } else if ([p[0] isEqual:@"space"]) Key(a.fixSheet, ' ');
      else if ([p[0] isEqual:@"return"]) Key(a.fixSheet, '\\r');
      else if ([p[0] isEqual:@"escape"]) Key(a.fixSheet, 27);
      else if ([p[0] isEqual:@"left"]) Key(a.fixSheet, NSLeftArrowFunctionKey);
      else if ([p[0] isEqual:@"right"]) Key(a.fixSheet, NSRightArrowFunctionKey);
      else if ([p[0] isEqual:@"focus"]) o[@"took"] = @([a.fixSheet makeFirstResponder:a.fixNow[@"rows"][rest.integerValue][@"choice"]]);
      else if ([p[0] isEqual:@"rm"]) [[NSFileManager defaultManager] removeItemAtPath:rest error:nil];
      else if ([p[0] isEqual:@"put"]) QWriteFile([rest substringToIndex:[rest rangeOfString:@"|"].location], [rest substringFromIndex:[rest rangeOfString:@"|"].location + 1]);
      else [a fixTest:step];
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
      if (a.fixSheet) {
        NSMutableArray *all = [NSMutableArray array], *cut = [NSMutableArray array];
        Words(a.fixSheet.contentView, all, cut);
        o[@"sheet"] = all; o[@"sheetCut"] = cut; o[@"state"] = [a fixState]; o[@"height"] = @(a.fixSheet.frame.size.height);
        NSView *has = (NSView *)a.fixSheet.firstResponder;
        o[@"keyboard"] = [has isKindOfClass:[QChoices class]] ? has.accessibilityLabel : [has isKindOfClass:[NSButton class]] ? ((NSButton *)has).title : @"";
        NSView *now = a.fixNow[@"view"];
        if (now) o[@"seen"] = @(NSContainsRect(a.fixScroll.documentVisibleRect, now.frame) || now.frame.size.height > a.fixScroll.documentVisibleRect.size.height);
      }
      o[@"said"] = [gSaid copy];
      [gSaid removeAllObjects];
      [out addObject:o];
    }
    [[NSFileHandle fileHandleWithStandardOutput] writeData:[NSJSONSerialization dataWithJSONObject:out options:0 error:nil]];
  }
  return 0;
}
`;

const ME = os.userInfo().username;
const A = 'a'.repeat(32), B = 'b'.repeat(32), C = 'c'.repeat(32);
const FOX = 'video-helper@example.com';
// A check of this Mac by ME, with websites and extensions of ME and of Robin, and protection that is off.
function report(change, saveTo, kept) {
  const s = JSON.parse(read(path.join(__dirname, 'fixtures', 'samples', 'mac-2011-post.json')));
  const prof = (profile, notifications, user, browser) => ({ browser: browser || 'Google Chrome', user: user || ME, profile, notifications, search: null, searchHost: null });
  const ext = (name, id, profile, more) => Object.assign({ browser: 'Google Chrome', user: ME, profile, id, name, version: '1', enabled: true, overrides: ['newtab'], icon: null }, more);
  s.software.browserProfiles = [prof('Default', ['news.example', 'www.facebook.com', 'win.example']), prof('Profile 1', ['news.example']), prof('Default', ['news.example'], ME, 'Brave'), prof('Default', ['games.example'], 'Robin')];
  s.software.extensions = [ext('Sample Coupons', A, 'Default'), ext('Sample Coupons', A, 'Profile 1'), ext('Price Finder', B, 'Default', { enabled: false }), ext('New Tab Pictures', C, 'Default'),
    ext('Video Helper', FOX, 'x1.default', { browser: 'Mozilla Firefox' }), ext('Game Search', A, 'Default', { user: 'Robin' })];
  Object.assign(s.security, { gatekeeper: false, firewall: { status: 'Firewall is disabled. (State = 0)', enabled: false, stealth: false } });
  Object.assign(s.updates.autoUpdate, { check: '0' });
  if (change) change(s);
  if (saveTo) write(path.join(saveTo, 'checks', '2026-12-14 101500', 'scan.json'), JSON.stringify(s));
  return Engine.reportModel([{ at: s.collectedAt, scan: s }], [], { kept });
}
// A browser of the test: writes down when it opens (with what) and quits; --stays: it does not quit when asked.
const STANDIN = `#import <Cocoa/Cocoa.h>
static NSString *Arg(NSString *name) { for (NSString *x in NSProcessInfo.processInfo.arguments) if ([x hasPrefix:name]) return [x substringFromIndex:name.length]; return nil; }
static void Log(NSString *s) {
  NSString *file = Arg(@"--log="), *was = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] ?: @"";
  [[was stringByAppendingFormat:@"%d %@\\n", getpid(), s] writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
@interface D : NSObject <NSApplicationDelegate>
@property NSWindow *w;
@end
@implementation D
- (void)applicationDidFinishLaunching:(NSNotification *)n {
  self.w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 240) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  [self.w orderFront:nil];
  NSArray *a = NSProcessInfo.processInfo.arguments;
  Log([@"open " stringByAppendingString:[[a subarrayWithRange:NSMakeRange(1, a.count - 1)] componentsJoinedByString:@" "]]);
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)s {
  if ([NSProcessInfo.processInfo.arguments containsObject:@"--stays"]) { Log(@"stays"); return NSTerminateCancel; }
  [NSThread sleepForTimeInterval:0.7];
  NSString *f = [Arg(@"--user-data-dir=") stringByAppendingPathComponent:@"Default/Preferences"], *t = [NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:nil];
  [[@"{\\"closed\\":1," stringByAppendingString:[t substringFromIndex:1]] writeToFile:f atomically:NO encoding:NSUTF8StringEncoding error:nil];
  Log(@"quit");
  return NSTerminateNow;
}
@end
int main(void) { @autoreleasepool { NSApplication *a = NSApplication.sharedApplication; D *d = [D new]; a.delegate = d; [a run]; } return 0; }
`;

const KB = require('../apps/core/app/kb.js');
const W = (KB.qacFixes || (KB.default || {}).qacFixes);

test('the report\'s sheets on a Mac: their words, choices, buttons and keys; websites blocked in real files; what is kept; extensions gone one by one; protection', { skip: macOnly, timeout: 300000 }, () => withDir((dir) => {
  const exe = path.join(dir, 'probe');
  write(path.join(dir, 'probe.m'), PROBE);
  const c = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Werror', '-Wno-deprecated-declarations', '-mmacosx-version-min=10.12', '-Dmain=qac_main', '-I', SRC,
    ...fs.readdirSync(SRC).filter((f) => f.endsWith('.m')).map((f) => path.join(SRC, f)), path.join(dir, 'probe.m'), '-framework', 'Cocoa', '-framework', 'JavaScriptCore', '-framework', 'QuartzCore', '-framework', 'PDFKit', '-o', exe], { encoding: 'utf8' });
  assert.equal(c.status, 0, c.stderr);
  const res = path.join(dir, 'res'), browsers = path.join(dir, 'browsers');
  for (const [from, to] of [['apps/core/app/engine.js', 'app/engine.js'], ['apps/core/app/kb.js', 'app/kb.js'], ['apps/core/app/browserfix.js', 'app/browserfix.js'], ['apps/mac/qac-protect.sh', 'qac/mac/qac-protect.sh']]) write(path.join(res, to), read(path.join(ROOT, from)));
  const ask = (model, steps, opt) => {
    const o = opt || {};
    const r = spawnSync(exe, [], { input: JSON.stringify({ res: o.res || res, data: path.join(dir, 'data'), w: o.w || 1180, h: o.h || 780, model, steps }), encoding: 'utf8', timeout: 200000, maxBuffer: 1 << 26,
      env: Object.assign({}, process.env, { QAC_BROWSERS_DIR: browsers, QAC_NO_MOTION: '1' }, o.env) });
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    for (const s of out) {
      assert.ok(!s.late, 'waited too long: ' + s.step + ' | ' + s.state);
      assert.deepEqual([s.cut || [], s.sheetCut || []], [[], []], s.step);
      if (s.height) assert.ok(s.height <= (o.h || 780), s.step + ': the sheet fits the window (' + s.height + ')');
      assert.ok(s.seen !== false, s.step + ': the extension at work is in view');
    }
    return out;
  };
  const model = report(null, path.join(dir, 'data'));
  const keptFile = path.join(dir, 'data', 'kept.json'), kept = () => JSON.parse(read(keptFile)).kept;
  const choices = (step) => step.sheet.filter((x) => /^</.test(x)), recheck = ' Check again to update your score.';

  // ---- the cards, wide and narrow: a button each, under the advice; none on a check of the past
  for (const w of [820, 560]) {
    const [now, past] = ask(model, ['card ' + w, 'past ' + w]);
    for (const b of ['[Block these websites]', '[Remove these extensions]', '[Turn it on]']) assert.ok(now.words.includes(b), b);
    assert.equal(now.words.filter((x) => x === '[Turn it on]').length, 3, 'the firewall, Gatekeeper and automatic updates');
    assert.ok(past.words.some((x) => /firewall/i.test(x)) && !past.words.some((x) => /^\[(Block|Remove|Turn)/.test(x)), 'a check of the past has the problems, without buttons');
  }

  // ---- websites: real files of a browser that is closed
  const entry = (setting) => ({ last_modified: '13380000000000000', setting });
  const prefs = (sites) => JSON.stringify({ browser: { note: '{"notifications":{"https://news.example:443,*":{"setting":1}}}' }, profile: { content_settings: { exceptions: {
    clipboard: { 'https://news.example:443,*': entry(1) }, notifications: Object.fromEntries(sites.map(([h, s]) => ['https://' + h + ':443,*', entry(s)])) } }, name: 'Pat' } });
  const file = (b, p) => path.join(browsers, b, p, 'Preferences');
  const CH = 'Google/Chrome', BR = 'BraveSoftware/Brave-Browser';
  const setup = () => {
    fs.rmSync(browsers, { recursive: true, force: true });
    fs.rmSync(keptFile, { recursive: true, force: true });
    write(file(CH, 'Default'), prefs([['news.example', 1], ['www.facebook.com', 1], ['win.example', 1], ['games.example', 1]]), 0o600);
    write(file(CH, 'Profile 1'), prefs([['news.example', 1], ['old.example', 2]]), 0o640);
    write(file(BR, 'Default'), prefs([['news.example', 1]]), 0o600);
  };
  const sites = (b, p) => { const e = JSON.parse(read(file(b, p))).profile.content_settings; assert.equal(e.exceptions.clipboard['https://news.example:443,*'].setting, 1); return Object.entries(e.exceptions.notifications).map(([k, v]) => k.slice(8, -6) + ' ' + v.setting); };
  setup();
  const FB = 'fix browser-notifications', N = W.notifications.words;
  let r = ask(model, [FB, 'fixpick 2 keep', 'fixpick 0 keep', 'fixpick 1 keep', 'fixpick 0 act', 'fixpick 1 act', 'fixgo', 'wait end', 'fixgo', 'wait closed', 'card 820', FB, 'fixpick 0 act', 'fixgo', 'wait end', 'fixgo', 'wait closed', 'card 560']);
  const at = (s, n) => r.filter((x) => x.step === s)[n || 0];
  const lines0 = ['<Block> news.example, Chrome, ' + ME, '<Block> win.example, Chrome, ' + ME, '<Block> news.example, Brave, ' + ME];
  assert.deepEqual(r[0].sheet.slice(0, 2), [W.notifications.title, W.notifications.text]);
  assert.deepEqual(choices(r[0]), lines0, 'the app suggests to block every website of this person; those of others have no choice');
  assert.ok(r[0].sheet.includes('games.example') && r[0].sheet.includes(N.other.split('{name}').join('Robin')));
  assert.deepEqual(r[0].sheet.slice(-2), ['[Block]', '[Cancel]']);
  assert.deepEqual([choices(at('fixpick 1 keep')), at('fixpick 1 keep').sheet.slice(-2)[0], at('fixpick 0 act').sheet.slice(-2)[0]], [lines0.map((x) => x.replace('Block', 'Keep')), '[Keep]', '[Block]'], 'all are kept: the button says so');
  const count = (w, n) => (n === 1 ? w.one : w.many.replace('{n}', n)), done = (n) => count(N.done, n), keeps = (n) => count(N.keptDone, n);
  assert.deepEqual(at('wait end').sheet, [W.notifications.title, done(2), keeps(1), '[OK]']);
  assert.ok(at('card 820').words.includes(done(2) + ' ' + keeps(1) + recheck) && at('card 820').words.includes('[' + N.change + ']'), 'the one that is kept can still be blocked');
  assert.deepEqual(choices(at(FB, 1)), [lines0[2].replace('Block', 'Keep')], 'what is blocked is not in the list again, and what is kept is on Keep');
  assert.deepEqual(at('wait end', 1).sheet.slice(1, -1), [done(1)]);
  assert.ok(at('card 560').words.includes(done(2) + recheck), 'the same website in two browsers is one website');
  assert.ok(!at('card 560').words.some((x) => /^\[(Block|Change)/.test(x)), 'only Robin\'s is left, which this person cannot change: no button');
  assert.deepEqual(kept().map((x) => [x.kind, x.name, x.id, x.browser, x.user, typeof x.at, typeof x.until, 'keep' in x]), [['website', 'news.example', '', 'Brave', ME, 'string', 'string', false]], 'kept, then not any more');
  assert.equal(fs.statSync(keptFile).mode & 0o777, 0o600);
  assert.deepEqual([sites(CH, 'Default'), sites(CH, 'Profile 1'), sites(BR, 'Default')], [['news.example 2', 'www.facebook.com 1', 'win.example 2', 'games.example 1'], ['news.example 2', 'old.example 2'], ['news.example 2']]);
  assert.equal(JSON.parse(read(file(CH, 'Default'))).browser.note, '{"notifications":{"https://news.example:443,*":{"setting":1}}}', 'the same words in a text stay');
  assert.deepEqual([CH + '/Default', CH + '/Profile 1', BR + '/Default'].map((p) => fs.statSync(path.join(browsers, p, 'Preferences')).mode & 0o777), [0o600, 0o640, 0o600]);
  for (const p of [CH + '/Default', CH + '/Profile 1', BR + '/Default']) assert.deepEqual(fs.readdirSync(path.join(browsers, p)), ['Preferences'], 'no copy is left');

  // With nothing of others, and all done: the button is gone. The keyboard: the arrows and Space choose, Return presses the sheet's button, Escape leaves.
  const mine = report((s) => { s.software.browserProfiles = s.software.browserProfiles.filter((p) => p.user === ME); });
  setup();
  r = ask(mine, [FB, 'focus 1', 'right', 'space', 'left', 'space', 'escape', 'wait closed', FB, 'focus 1', 'return', 'wait end', 'return', 'wait closed', 'card 820']);
  const line1 = lines0[1].slice(8), kb = r.slice(1, 6).map((x) => [x.keyboard, choices(x)[1]]);
  assert.deepEqual([r[1].took, kb, r[7].sheet], [true, ['Block', 'Block', 'Keep', 'Keep', 'Block'].map((x) => [line1, '<' + x + '> ' + line1]), undefined]);
  assert.ok(r[10].state.includes(' busy held=1') || r[11].state.includes(' end '), 'Return on a line presses the main button');
  assert.ok(r[14].words.includes(done(2) + ' Check again to update your score.') && !r[14].words.includes('[Block these websites]'));
  assert.ok(r.some((x) => x.said.includes(N.busy)) && r.some((x) => x.said.includes(done(2))), 'VoiceOver hears it');

  // What cannot be done is said, and the file stays as it was: broken, a link, a folder it may not write in; a profile that is gone is fine.
  const failed = (label, change, want) => {
    setup();
    change();
    const f = file(CH, 'Default'), before = fs.existsSync(f) ? read(f) : null;
    const q = ask(mine, [FB, 'fixgo', 'wait end']);
    assert.deepEqual(q[2].sheet.slice(1, -1), want, label);
    assert.equal(fs.existsSync(f) ? read(f) : null, before, label + ': unchanged');
    fs.chmodSync(path.dirname(f), 0o755);
    assert.ok(!fs.readdirSync(path.dirname(f)).some((x) => x.startsWith('.Pref')), label + ': nothing left behind');
  };
  failed('broken', () => write(file(CH, 'Default'), prefs([['news.example', 1]]).slice(0, -3)), [done(1), N.failed]);
  failed('a link', () => { fs.renameSync(file(CH, 'Default'), path.join(browsers, 'elsewhere')); fs.symlinkSync(path.join(browsers, 'elsewhere'), file(CH, 'Default')); }, [done(1), N.failed]);
  failed('read only', () => fs.chmodSync(path.dirname(file(CH, 'Default')), 0o555), [done(1), N.failed]);
  failed('gone', () => fs.rmSync(path.dirname(file(CH, 'Default')), { recursive: true }) || fs.mkdirSync(path.dirname(file(CH, 'Default'))), [done(2)]);

  // All are kept: nothing is changed in the browser, and the button is there to change it. A choice that cannot be saved is
  // said, and suggested again. In the next check what is kept is fine: its line in the full report has the button.
  setup();
  r = ask(mine, [FB, 'fixpick 0 keep', 'fixpick 1 keep', 'fixpick 2 keep', 'fixgo', 'fixgo', 'wait closed', 'card 820', FB]);
  assert.deepEqual([r[5 - 1].sheet, r[7].words.includes(keeps(2) + recheck), r[7].words.filter((x) => /^\[(Block|Change)/.test(x)), choices(r[8])], [[W.notifications.title, keeps(2), '[OK]'], true, ['[' + N.change + ']'], lines0.map((x) => x.replace('Block', 'Keep'))]);
  assert.deepEqual([sites(CH, 'Default')[0], sites(BR, 'Default')[0], kept().length], ['news.example 1', 'news.example 1', 3], 'one line for each browser of a person, whatever its profiles');
  assert.deepEqual(fs.readdirSync(path.join(dir, 'data')).sort(), ['checks', 'kept.json'], 'no copy is left');
  const next = report((s) => { s.software.browserProfiles = s.software.browserProfiles.filter((p) => p.user === ME); s.collectedAt = new Date(Date.now() + 60000).toISOString(); }, null, kept());
  assert.ok(!next.attention.some((x) => x.id === 'browser-notifications') && next.sections.some((s) => s.items.some((x) => x.id === 'browser-notifications' && x.fix)));
  for (const w of [820, 560]) assert.equal(ask(next, ['card ' + w])[0].words.filter((x) => x === '[' + N.change + ']').length, 1, 'once, in the full report');
  r = ask(next, [FB, 'fixpick 0 act', 'fixgo', 'wait end', 'fixgo', 'wait closed', 'card 820', FB, 'fixpick 0 act', 'fixpick 1 act', 'fixgo', 'wait end', 'fixgo', 'wait closed', 'card 560']);
  assert.deepEqual([choices(r[0]), r[3].sheet.slice(1, -1), r[6].words.includes(done(1) + ' ' + keeps(2)), r[6].words.includes('[' + N.change + ']')], [lines0.map((x) => x.replace('Block', 'Keep')), [done(1), keeps(2)], true, true]);
  assert.deepEqual([r[11].sheet.slice(1, -1), r[14].words.includes(done(2)), r[14].words.some((x) => /^\[(Block|Change)/.test(x)), kept().every((x) => x.until)], [[done(2)], true, false, true], 'all are blocked after all');
  setup();
  fs.mkdirSync(keptFile);
  r = ask(mine, [FB, 'fixpick 2 keep', 'fixgo', 'wait end', 'fixgo', 'wait closed', 'card 820', FB]);
  assert.deepEqual([r[3].sheet.slice(1, -1), r[6].words.includes(done(2) + recheck), choices(r[7])], [[done(2), N.keptNot], true, [lines0[2]]]);
  assert.deepEqual(fs.readdirSync(path.join(dir, 'data')).sort(), ['checks', 'kept.json']);

  // The browser has its folder open in a way that it cannot be asked to close: nothing is changed in it, and it says so.
  setup();
  const fake = path.join(dir, 'Google Chrome');
  write(path.join(dir, 'fake.c'), '#include <unistd.h>\nint main(void) { sleep(120); return 0; }\n');
  assert.equal(spawnSync('/usr/bin/clang', [path.join(dir, 'fake.c'), '-o', fake]).status, 0);
  const open = spawn(fake, [], { stdio: 'ignore' });
  try {
    fs.symlinkSync('some-mac-' + open.pid, path.join(browsers, CH, 'SingletonLock'));
    r = ask(mine, [FB, 'fixgo', 'wait end']);
    assert.deepEqual(r[2].sheet.slice(1, -1), [done(1), N.stuck.split('{browser}').join('Chrome')], 'Brave was closed, Chrome was not');
    assert.deepEqual([sites(CH, 'Default')[0], sites(BR, 'Default')[0]], ['news.example 1', 'news.example 2']);
    // (the same link left by a browser that is gone, or by another program that has the number now)
    fs.rmSync(path.join(browsers, CH, 'SingletonLock')); fs.symlinkSync('some-mac-' + process.pid, path.join(browsers, CH, 'SingletonLock'));
    assert.deepEqual(ask(mine, [FB, 'fixgo', 'wait end'])[2].sheet.slice(1, -1), [done(2)]);
  } finally { open.kill(); }

  // A browser that is open (a stand-in app of the test, which writes in its settings file as it quits): it is asked to quit,
  // the websites are blocked after that, and it opens again with its tabs, those of every profile. It keeps its own answer
  // when it does not want to quit, and one that was open without a window stays closed.
  const app = path.join(dir, 'Test Browser.app'), bid = 'com.example.ggfix.t' + process.pid, log = path.join(dir, 'log.txt'), UD = path.join(browsers, CH), LS = path.join(UD, 'Local State');
  write(path.join(app, 'Contents/Info.plist'), `<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>${bid}</string><key>CFBundleExecutable</key><string>browser</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>\n`);
  write(path.join(dir, 'browser.m'), STANDIN);
  fs.mkdirSync(path.join(app, 'Contents/MacOS'));
  const sc = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Werror', path.join(dir, 'browser.m'), '-framework', 'Cocoa', '-o', path.join(app, 'Contents/MacOS/browser')], { encoding: 'utf8' });
  assert.equal(sc.status, 0, sc.stderr);
  const lines = () => (fs.existsSync(log) ? read(log).trim().split('\n') : []);
  const wait = (n) => { for (let i = 0; i < 100 && lines().length < n; i++) spawnSync('/bin/sleep', ['0.1']); return lines(); };
  const opened = (state, more) => {
    setup();
    fs.rmSync(log, { force: true });
    write(LS, JSON.stringify(Object.assign({ note: 'a' }, state, { zoom: 1 })), 0o600);
    assert.equal(spawnSync('/usr/bin/open', ['-g', '-n', '-a', app, '--args', '--user-data-dir=' + UD, '--log=' + log, ...(more || [])]).status, 0);
    assert.equal(wait(1).length, 1, 'the stand-in is open');
  };
  const browser = { QAC_BROWSER_APP: 'Google Chrome|' + bid + '|' + app, QAC_BROWSER_ARGS: '--log=' + log };
  const state = (profiles, active) => ({ profile: { info_cache: Object.fromEntries(profiles.map((x) => [x, { name: 'Pat' }])), last_active_profiles: active }, was: { restarted: false } });
  const block = () => { const q = ask(mine, [FB, 'fixgo', 'wait end'], { env: browser }); assert.ok(q[0].sheet.includes(N.open.split('{browser}').join('Chrome')), 'it says that the browser is open'); return q[2].sheet.slice(1, -1); };
  const again = 'open --user-data-dir=' + UD + ' --log=' + log + ' --restore-last-session';
  try {
    for (const [label, st, mark] of [['two profiles', state(['Default', 'Profile 1'], ['Default', 'Profile 1']), true], ['one profile', state(['Default'], ['Default']), false], ['an older file', { was: { restarted: false } }, false]]) {
      opened(st);
      assert.deepEqual(block(), [done(2)], label);
      assert.deepEqual(wait(3).map((x) => x.replace(/^\d+ /, '')).slice(1), ['quit', again], label + ': closed once, and open again with its tabs');
      assert.deepEqual(JSON.parse(read(LS)), Object.assign({ note: 'a' }, st, { was: { restarted: mark }, zoom: 1 }), label);
      assert.deepEqual([fs.statSync(LS).mode & 0o777, fs.readdirSync(UD).sort()], [0o600, ['Default', 'Local State', 'Profile 1']]);
      assert.deepEqual([sites(CH, 'Default')[0], JSON.parse(read(file(CH, 'Default'))).closed], ['news.example 2', 1], label + ': what it wrote as it closed is kept');
      process.kill(+lines()[2].split(' ')[0]);
    }
    opened(state(['Default', 'Profile 1'], []));
    assert.deepEqual([block(), lines().length], [[done(2)], 2], 'no window: not opened again');
    opened(state(['Default'], ['Default']), ['--stays']);
    assert.deepEqual([block(), lines().map((x) => x.replace(/^\d+ /, '').split(' ')[0])], [[done(1), N.stuck.split('{browser}').join('Chrome')], ['open', 'stays']], 'asked once');
    assert.equal(sites(CH, 'Default')[0], 'news.example 1', 'and nothing is changed there');
  } finally {
    for (const l of lines().filter((x) => / open /.test(x))) try { process.kill(+l.split(' ')[0], 'SIGKILL'); } catch (e) {}
    spawnSync('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister', ['-u', app]);
  }

  // ---- extensions: chosen, then one at a time (there is no browser in the test folder: the words that help then)
  const E = W.extensions.words, FE = 'fix browser-addons';
  const folder = (id, p) => path.join(browsers, CH, p, 'Extensions', id);
  const exts = () => {
    fs.rmSync(browsers, { recursive: true, force: true });
    fs.rmSync(keptFile, { recursive: true, force: true });
    for (const [id, p] of [[A, 'Default'], [A, 'Profile 1'], [B, 'Default'], [C, 'Default']]) write(path.join(folder(id, p), '1.0_0', 'manifest.json'), '{}');
    write(path.join(browsers, 'Firefox/Profiles/x1.default/extensions.json'), JSON.stringify({ addons: [{ id: FOX }, { id: 'other@example.com' }] }));
  };
  exts();
  const names = ['Sample Coupons', 'Price Finder', 'New Tab Pictures', 'Video Helper'];
  r = ask(model, [FE, 'fixpick 2 keep', 'fixgo', 'wait cur=0 place=1 page=1', 'rm ' + folder(A, 'Default'), 'wait cur=0 place=2 page=1', 'rm ' + folder(A, 'Profile 1'), 'wait cur=1 place=1 page=1', 'fixagain', 'wait cur=1 place=1 page=1', 'fixkeep', 'wait cur=3 place=1 page=1',
    'rm ' + path.join(browsers, 'Firefox/Profiles/x1.default/extensions.json'), 'wait button=Done', 'escape', 'wait closed', 'card 820']);
  assert.deepEqual(r[0].sheet.slice(0, 2), [W.extensions.title, W.extensions.text]);
  assert.deepEqual(choices(r[0]).map((x) => x.split(',')[0]), names.map((x) => '<Remove> ' + x));
  assert.match(choices(r[0])[1], /Chrome, .*, turned off: replaces /, 'where it is, and why');
  assert.ok(r[0].sheet.includes('Game Search') && r[0].sheet.some((x) => x.endsWith('\n' + E.other.split('{name}').join('Robin'))));
  assert.deepEqual(r[0].sheet.slice(-2), ['[Remove]', '[Cancel]']);
  const walk = r[3].sheet;
  assert.ok(!choices(r[3]).length && !walk.includes(W.extensions.text), 'no choices any more');
  assert.deepEqual(names.map((n) => walk.includes(n)), [true, true, true, true]);
  assert.ok(!walk.includes('Game Search'), 'only this person\'s');
  assert.deepEqual([walk.includes(E.help.split('{browser}').join('Chrome')), walk.includes('[' + E.again + ']'), walk.includes('[' + E.keep + ']'), walk.filter((x) => x === E.kept).length, walk[walk.length - 1]], [true, true, true, 1, '[Stop]']);
  const last = r.filter((x) => x.step === 'wait button=Done')[0].sheet;
  assert.deepEqual([...[E.removed, E.kept, E.skipped].map((w) => last.filter((x) => x === w).length), last[last.length - 1], last.includes('[' + E.again + ']')], [2, 1, 1, '[Done]', false]);
  assert.ok(r.some((x) => (x.sheet || []).includes(E.helpFirefox)), 'Firefox\'s own words');
  assert.ok(r[r.length - 1].words.includes(E.done.many.replace('{n}', 2) + ' ' + E.keptDone.one + recheck) && r[r.length - 1].words.includes('[Remove these extensions]'), 'two are gone, one is kept, and the button stays for the one that was skipped');
  assert.deepEqual(kept().map((x) => [x.kind, x.name, x.id, x.browser, x.until]), [['extension', 'New Tab Pictures', C, 'Google Chrome', undefined]], 'the one that was skipped is not remembered');
  const heard = r.map((x) => x.said.join(' ')).join(' ');
  for (const t of ['Sample Coupons: Opening Chrome...', 'Sample Coupons: Removed. Price Finder: Opening Chrome...', 'Price Finder: Skipped. Video Helper: Opening Firefox...', 'Video Helper: Removed. Done']) assert.ok(heard.includes(t), t + ' | ' + heard);

  // Stopped halfway: the card says how many are gone, and they are not asked for again. An extension whose folder stays, but
  // that the browser took out of its settings, is gone too. One removed without the app's help is counted when the button is pressed.
  exts();
  const secure = path.join(browsers, CH, 'Default', 'Secure Preferences'), settings = (ids) => JSON.stringify({ extensions: { settings: Object.fromEntries(ids.map((i) => [i, { path: i + '/1.0_0', state: 1 }])) } });
  write(secure, settings([A, B, C]));
  const own = report((s) => { s.software.extensions = s.software.extensions.filter((e) => e.user === ME && e.profile === 'Default' && e.browser === 'Google Chrome'); });
  r = ask(own, [FE, 'fixgo', 'wait page=1', 'rm ' + folder(A, 'Default'), 'wait cur=1 place=1 page=1', 'fixgo', 'wait closed', 'card 560', FE, 'fixgo', 'wait cur=0 place=1 page=1', 'put ' + secure + '|' + settings([A, C]), 'wait cur=1 place=1 page=1', 'escape', 'wait closed', 'card 820',
    'rm ' + folder(C, 'Default'), FE, 'fixgo', 'wait closed', 'card 820']);
  const says = (n) => (n === 1 ? E.done.one : E.done.many.replace('{n}', n)) + ' Check again to update your score.';
  assert.ok(r[7].words.includes(says(1)));
  assert.deepEqual(choices(r[8]).map((x) => x.split(',')[0]), ['<Remove> Price Finder', '<Remove> New Tab Pictures']);
  assert.ok(fs.existsSync(folder(B, 'Default')) && r[15].words.includes(says(2)) && r[15].words.includes('[Remove these extensions]'));
  assert.deepEqual(r[17].sheet, [W.extensions.title, E.done.many.replace('{n}', 3), '[OK]'], 'nothing left to ask');
  assert.ok(r[20].words.includes(says(3)) && !r[20].words.some((x) => /^\[Remove/.test(x)), 'and the button is gone');

  // All are kept: no browser opens. Closed without the main button, nothing is remembered.
  exts();
  r = ask(own, [FE, 'fixpick 0 keep', 'escape', 'wait closed', 'card 820', FE, 'fixpick 0 keep', 'fixpick 1 keep', 'fixpick 2 keep', 'fixgo', 'fixgo', 'wait closed', 'card 820']);
  assert.ok(!r[4].words.some((x) => x.includes(E.keptDone.one)) && choices(r[5]).every((x) => x.startsWith('<Remove> ')));
  assert.deepEqual([r[9].sheet, r[12].words.includes(E.keptDone.many.replace('{n}', 3) + recheck), r[12].words.includes('[' + E.change + ']')], [[W.extensions.title, E.keptDone.many.replace('{n}', 3), '[OK]'], true, true]);
  fs.rmSync(keptFile); fs.mkdirSync(keptFile);
  r = ask(own, [FE, 'fixpick 0 keep', 'fixgo', 'wait page=1']);
  assert.ok(r[3].sheet.includes(E.keptNot) && r[3].sheet.includes(E.kept), 'said over the list');

  // ---- a long list scrolls inside the sheet, in the smallest window and in a large one; the keyboard's line is brought into view
  const many = report((s) => {
    s.software.browserProfiles = [{ browser: 'Google Chrome', user: ME, profile: 'Default', notifications: Array.from({ length: 40 }, (x, i) => (i === 7 ? 'a-website-with-a-very-long-name-that-goes-on-and-on-and-does-not-fit-on-one-line.example' : 'site' + i + '.example')), search: null, searchHost: null }];
    s.software.extensions = Array.from({ length: 12 }, (x, i) => ({ browser: 'Google Chrome', user: ME, profile: 'Default', id: String.fromCharCode(97 + i).repeat(32), name: 'Extension number ' + (i + 1) + (i === 3 ? ' with a rather long name that needs two lines of its own' : ''), version: '1', enabled: true, overrides: ['newtab', 'search'], icon: null }));
  });
  for (const [w, h] of [[720, 560], [1180, 780]]) {
    fs.rmSync(browsers, { recursive: true, force: true });
    for (let i = 0; i < 12; i++) write(path.join(folder(String.fromCharCode(97 + i).repeat(32), 'Default'), '1.0_0', 'manifest.json'), '{}');
    r = ask(many, [FB, 'fixcancel', 'wait closed', FE, 'fixgo', 'wait page=1', ...Array.from({ length: 11 }, (x, i) => ['fixkeep', 'wait cur=' + (i + 1) + ' place=1 page=1']).flat(), 'fixkeep', 'wait button=Done'], { w, h });
    for (const s of [r[0], r[3], r[5]]) { const [, a, b] = s.state.match(/list=(\d+) of (\d+)/).map(Number); assert.ok(a < b && a >= 100, w + 'x' + h + ' ' + s.step + ': ' + a + ' of ' + b); }
  }

  // ---- protection: straight to macOS's own window (stood in for), then what is on
  const osa = path.join(dir, 'osascript'), fw = path.join(dir, 'fw'), P = W.settings.words;
  const env = { QAC_OSASCRIPT: osa, QAC_SOCKETFILTERFW: fw };
  write(fw, '#!/bin/bash\n[ -f "' + dir + '/on" ] && echo "Firewall is enabled. (State = 1)" || echo "Firewall is disabled. (State = 0)"\n', 0o755);
  const turn = (does) => { fs.rmSync(path.join(dir, 'on'), { force: true }); write(osa, '#!/bin/bash\n/bin/sleep 0.5\n' + does + '\n', 0o755); return ask(model, ['fix firewall', 'escape', 'wait ' + (/128/.test(does) ? 'closed' : 'end'), 'fixgo', 'wait closed', 'card 820'], { env }); };
  const name = W.settings.names.firewall;
  r = turn(': > "' + dir + '/on"');
  assert.deepEqual([r[0].sheet, r[1].sheet, r[2].sheet], [[W.settings.title, P.busy], [W.settings.title, P.busy], [W.settings.title, P.done.replace('{names}', name), '[OK]']], 'Escape does not close it while it works');
  assert.ok(r[5].words.includes(P.done.replace('{names}', name) + ' Check again to update your score.'));
  assert.equal(r[5].words.filter((x) => x === '[Turn it on]').length, 2, 'its button is gone, the others\' stay');
  r = turn('echo "execution error: User canceled. (-128)" >&2; exit 1');
  assert.equal(r[5].words.filter((x) => x === '[Turn it on]').length, 3, 'the window was closed: everything as before');
  assert.ok(!r[5].words.some((x) => /Check again to update/.test(x)));
  r = turn('exit 0');
  assert.deepEqual(r[2].sheet, [W.settings.title, P.failed.replace('{names}', name), '[OK]']);
  assert.equal(r[5].words.filter((x) => x === '[Turn it on]').length, 3);
}));
