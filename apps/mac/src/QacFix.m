// Guard & Guide for Mac: the buttons in the report that put something right, on the cards of "What needs your
// attention" of the newest check. What can be put right, and the words, come with the report (attention[].fix,
// apps/shared/MODEL.md):
//   notifications   a sheet with the websites, each with the choice Block or Keep. A browser that is open is asked to
//                   quit (never by force), the websites are blocked in its own settings file (app/browserfix.js), and
//                   it opens again with its tabs.
//   extensions      a sheet with the extensions, each with the choice Remove or Keep, then the browser opens on the
//                   page of each one to remove, one at a time. The person presses Remove there: browsers let no other
//                   program do that. The sheet sees when an extension is gone and goes on to the next.
//   settings        the firewall, Gatekeeper or automatic updates, turned on by qac-protect.sh, which asks for an
//                   administrator in macOS's own password window.
// The app suggests to block or remove each one. What the person keeps is remembered (kept.json, MODEL.md): the next
// checks do not suggest it again, and the full report has a button to change it.
// Afterwards the card says what was done, until the next check; that is not kept on the disk. Only the browsers of the
// account that is signed in are touched.
//
// Test settings (as in QacMain.m): QAC_BROWSERS_DIR, a folder in place of ~/Library/Application Support. No browser of
// this Mac is then looked at, closed or opened, but for the one of QAC_BROWSER_APP: "Google Chrome|ID|PATH", an app at
// PATH with the bundle identifier ID that plays that browser. It is started with its folder in QAC_BROWSERS_DIR as its
// data folder, and with the words of QAC_BROWSER_ARGS.
#import "Qac.h"
#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <signal.h>
#include <sys/stat.h>
#include <unistd.h>

// ------------------------------------------------------------------ the browsers
// By their names in a check: the short name (in the words), the bundle identifier, the name of the program, the folder
// with the profiles, and what the addresses of its own pages start with (Firefox: one page for all its extensions).
static NSDictionary *Browsers(void) {
  static NSDictionary *d;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    d = @{
      @"Google Chrome": @{@"name": @"Chrome", @"id": @"com.google.Chrome", @"program": @"Google Chrome", @"dir": @"Google/Chrome", @"pages": @"chrome"},
      @"Microsoft Edge": @{@"name": @"Edge", @"id": @"com.microsoft.edgemac", @"program": @"Microsoft Edge", @"dir": @"Microsoft Edge", @"pages": @"edge"},
      @"Brave": @{@"name": @"Brave", @"id": @"com.brave.Browser", @"program": @"Brave Browser", @"dir": @"BraveSoftware/Brave-Browser", @"pages": @"brave"},
      @"Mozilla Firefox": @{@"name": @"Firefox", @"id": @"org.mozilla.firefox", @"program": @"firefox", @"dir": @"Firefox/Profiles"}};
  });
  return d;
}
static NSString *const kFirefox = @"Mozilla Firefox";
static NSString *const kProfile = @"Default|Profile [0-9]{1,6}";
static NSString *ShortName(NSString *browser) { return Browsers()[browser][@"name"] ?: browser; }
static BOOL Fits(id s, NSString *re) { return [s isKindOfClass:[NSString class]] && [[NSPredicate predicateWithFormat:@"SELF MATCHES %@", re] evaluateWithObject:s]; }

// The browser's own page about one extension; nil for anything but one of these browsers and an extension's id. This is
// the only address made here, and it is only ever given to that browser.
static NSString *QExtensionPage(NSString *browser, NSString *ext) {
  if ([browser isEqual:kFirefox]) return @"about:addons";
  NSString *pages = Browsers()[browser][@"pages"];
  return pages && Fits(ext, @"[a-p]{32}") ? [NSString stringWithFormat:@"%@://extensions/?id=%@", pages, ext] : nil;
}

// Is P a place of the report on this account, with names that are what they should be? EXT: an extension's.
static BOOL MyPlace(id p, BOOL ext) {
  if (![p isKindOfClass:[NSDictionary class]] || ![QStr(p[@"user"]) isEqualToString:NSUserName()] || !Browsers()[QStr(p[@"browser"])]) return NO;
  if (![p[@"browser"] isEqual:kFirefox]) return Fits(p[@"profile"], kProfile) && (!ext || Fits(p[@"id"], @"[a-p]{32}"));
  return ext && Fits(p[@"profile"], @"[^/]{1,200}") && ![p[@"profile"] hasPrefix:@"."] && QStr(p[@"id"]).length > 0;
}

// What the report says can be put right about a problem; nil when nothing.
static NSDictionary *FixOf(NSDictionary *item) {
  NSDictionary *f = item[@"fix"];
  if (![f isKindOfClass:[NSDictionary class]] || ![f[@"items"] isKindOfClass:[NSArray class]] || ![f[@"items"] count] || ![f[@"words"] isKindOfClass:[NSDictionary class]]) return nil;
  return [@[@"notifications", @"extensions", @"settings"] containsObject:QStr(f[@"kind"])] ? f : nil;
}

// The places of a line of a list (protection has none), and what tells one line from another.
static NSArray *Places(NSDictionary *x) { return [x[@"places"] isKindOfClass:[NSArray class]] ? x[@"places"] : @[]; }
static NSString *RowKey(NSDictionary *x) {
  NSDictionary *p = Places(x).firstObject;
  return [NSString stringWithFormat:@"%@|%@|%@", QStr(x[@"name"]), QStr(x[@"where"]), [p isKindOfClass:[NSDictionary class]] ? QStr(p[@"id"]) : @""];
}
// The places of a line on this account.
static NSArray *Mine(NSDictionary *x, BOOL ext) {
  NSMutableArray *a = [NSMutableArray array];
  for (NSDictionary *p in Places(x)) if (MyPlace(p, ext)) [a addObject:p];
  return a;
}

// ------------------------------------------------------------------ words
static NSString *Fill(id words, NSString *key, NSString *with) { return [QStr(words) stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"{%@}", key] withString:with ?: @""]; }
// "one" or "many" words for N.
static NSString *Count(id w, NSUInteger n) {
  if (![w isKindOfClass:[NSDictionary class]]) return @"";
  return n == 1 ? QStr(w[@"one"]) : Fill(w[@"many"], @"n", [NSString stringWithFormat:@"%lu", (unsigned long)n]);
}
// ...for the lines ITEMS of a list. (A website that was allowed in two browsers is one website, as on the card.)
static NSString *CountOf(NSDictionary *fix, id w, NSArray *items) {
  NSArray *names = [items valueForKey:@"name"];
  return Count(w, [fix[@"kind"] isEqual:@"extensions"] ? names.count : [NSSet setWithArray:names].count);
}
// What was done, for the lines KEYS of a list.
static NSString *DoneText(NSDictionary *fix, NSSet *keys) {
  NSMutableArray *items = [NSMutableArray array];
  for (NSDictionary *x in fix[@"items"]) if ([keys containsObject:RowKey(x)]) [items addObject:x];
  id w = fix[@"words"][@"done"];
  return [w isKindOfClass:[NSDictionary class]] ? CountOf(fix, w, items) : Fill(w, @"names", QJoin([items valueForKey:@"name"]));
}

// The work that takes a while, one thing after another, away from the window.
static dispatch_queue_t Work(void) {
  static dispatch_queue_t q;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ q = dispatch_queue_create("com.qac.macupdater.fix", DISPATCH_QUEUE_SERIAL); });
  return q;
}
static void OnMain(void (^b)(void)) { if (NSThread.isMainThread) b(); else dispatch_sync(dispatch_get_main_queue(), b); }

// Runs EXE and waits for it; returns what it printed (its messages about errors are left out), nil when it did not
// start or did not end well.
static NSString *RunTool(NSString *exe, NSArray *args) {
  NSTask *t = [[NSTask alloc] init];
  NSPipe *out = [NSPipe pipe];
  t.arguments = args;
  t.standardInput = [NSFileHandle fileHandleWithNullDevice];
  t.standardOutput = out;
  t.standardError = [NSFileHandle fileHandleWithNullDevice];
  if (!QLaunch(t, exe)) return nil;
  NSData *d = [out.fileHandleForReading readDataToEndOfFile];
  [t waitUntilExit];
  return t.terminationStatus == 0 ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"" : nil;
}

// ------------------------------------------------------------------ files
// A whole file of this account (never through a link), and what it was; nil when it cannot be read.
static NSData *ReadMine(NSString *path, struct stat *st) {
  int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
  if (fd < 0) return nil;
  NSMutableData *d = nil;
  if (fstat(fd, st) == 0 && S_ISREG(st->st_mode) && st->st_uid == getuid() && st->st_size > 0 && st->st_size <= 128 * 1024 * 1024) {
    d = [NSMutableData dataWithLength:(NSUInteger)st->st_size];
    size_t got = 0;
    ssize_t n = 0;
    while (d && got < d.length && (n = read(fd, (char *)d.mutableBytes + got, d.length - got)) > 0) got += (size_t)n;
    if (!d || got != d.length) d = nil;
  }
  close(fd);
  return d;
}

// Puts D in the place of the file at PATH in one go: the browser finds the old file or the new one, never a half. The
// file keeps its mode and group. NO, with the old file as it was, when it is no longer the one of ST or ISOPEN says that
// the browser has been opened again.
static BOOL ReplaceMine(NSString *path, NSData *d, struct stat st, BOOL (^isOpen)(void)) {
  char tmp[PATH_MAX];
  if (snprintf(tmp, sizeof tmp, "%s/.%s.XXXXXX", [path stringByDeletingLastPathComponent].fileSystemRepresentation, path.lastPathComponent.fileSystemRepresentation) >= (int)sizeof tmp) return NO;
  int fd = mkstemp(tmp);
  if (fd < 0) return NO;
  size_t put = 0;
  ssize_t n = 0;
  while (put < d.length && (n = write(fd, (const char *)d.bytes + put, d.length - put)) > 0) put += (size_t)n;
  if (fchown(fd, (uid_t)-1, st.st_gid) != 0) errno = 0;   // (a group this account is not in: the folder's own then)
  BOOL ok = put == d.length && fchmod(fd, st.st_mode & 07777) == 0 && fsync(fd) == 0;
  if (close(fd) != 0) ok = NO;
  struct stat now;
  ok = ok && lstat(path.fileSystemRepresentation, &now) == 0 && now.st_ino == st.st_ino && now.st_size == st.st_size &&
    now.st_mtimespec.tv_sec == st.st_mtimespec.tv_sec && now.st_mtimespec.tv_nsec == st.st_mtimespec.tv_nsec && !isOpen();
  if (ok) ok = rename(tmp, path.fileSystemRepresentation) == 0;
  if (!ok) unlink(tmp);
  return ok;
}

// The windows of the programs PIDS (their numbers); SEEN: only those on the screen that are large enough to be one.
static NSSet *WindowsOf(NSArray *pids, BOOL seen) {
  NSMutableSet *s = [NSMutableSet set];
  NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo((seen ? kCGWindowListOptionOnScreenOnly : kCGWindowListOptionAll) | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
  for (NSDictionary *w in all) {
    if (![pids containsObject:w[(id)kCGWindowOwnerPID] ?: @0] || [w[(id)kCGWindowLayer] intValue] != 0) continue;
    if (seen && [w[(id)kCGWindowBounds][@"Height"] doubleValue] < 200) continue;
    [s addObject:w[(id)kCGWindowNumber]];
  }
  return s;
}

// ------------------------------------------------------------------ the sheet
// Escape closes it, but not while it is at work. What the keyboard reaches in its list is scrolled into view.
@interface QFixPanel : NSPanel
@property BOOL held;
@end
@implementation QFixPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)cancelOperation:(id)s { if (self.sheetParent && !self.held) [self.sheetParent endSheet:self]; }
- (BOOL)makeFirstResponder:(NSResponder *)r {
  BOOL ok = [super makeFirstResponder:r];
  if (ok && NSApp.currentEvent.type == NSEventTypeKeyDown && [r isKindOfClass:[NSView class]] && [(NSView *)r enclosingScrollView])
    [(NSView *)r scrollRectToVisible:NSInsetRect([(NSView *)r bounds], 0, -12)];
  return ok;
}
@end
static const CGFloat kFixW = 540, kFixM = 32;   // the sheet's width, and the space at its sides
static const CGFloat kFixIn = 10;               // how far a line of the list reaches out on both sides (its colour under the pointer)

@implementation QApp (Fix)

// ------------------------------------------------------------------ on the problem's card
// Every line of the report that can have a button: the problems first, then all checks.
- (NSArray *)fixItems {
  NSMutableArray *a = [NSMutableArray array];
  if ([self.model[@"attention"] isKindOfClass:[NSArray class]]) [a addObjectsFromArray:self.model[@"attention"]];
  if ([self.model[@"sections"] isKindOfClass:[NSArray class]])
    for (NSDictionary *s in self.model[@"sections"]) if ([s[@"items"] isKindOfClass:[NSArray class]]) [a addObjectsFromArray:s[@"items"]];
  return a;
}

// A line X of the list F at the place P, as in kept.json.
static NSDictionary *KeptLine(NSDictionary *f, NSDictionary *x, NSDictionary *p) {
  return @{@"kind": [f[@"kind"] isEqual:@"extensions"] ? @"extension" : @"website", @"name": QStr(x[@"name"]), @"id": QStr(p[@"id"]), @"browser": QStr(p[@"browser"]), @"user": QStr(p[@"user"])};
}
// Does the person keep it, at every one of its places MINE? KEEPS: what is kept now.
- (BOOL)fixKeeps:(NSDictionary *)keeps line:(NSDictionary *)x of:(NSDictionary *)f at:(NSArray *)mine {
  for (NSDictionary *p in mine) if (!keeps[[self keptKey:KeptLine(f, x, p)]]) return NO;
  return mine.count > 0;
}

// What the person did about the problem IID since the newest check: text, for its card (what was put right, and what is
// kept); keys, the lines of its list that are done (they are not asked for again); all, nothing is left that this person
// can do; change, all that is left is kept.
- (NSDictionary *)fixDone:(NSString *)iid {
  return [self.fixDid[@"at"] isEqual:QStr(self.model[@"lastChecked"])] ? self.fixDid[@"did"][iid] : nil;
}
// ...now the lines KEYS of the list of N too, and what is kept, when the choices were saved.
- (void)fixDone:(NSDictionary *)n keys:(NSSet *)keys {
  if (!keys.count && ![n[@"saved"] boolValue]) return;
  NSString *at = QStr(self.model[@"lastChecked"]), *iid = n[@"id"];
  if (![self.fixDid[@"at"] isEqual:at]) self.fixDid = [@{@"at": at, @"did": [NSMutableDictionary dictionary]} mutableCopy];
  NSMutableDictionary *did = self.fixDid[@"did"];
  NSDictionary *f = n[@"fix"], *before = did[iid], *now = nil;
  BOOL set = [f[@"kind"] isEqual:@"settings"];
  NSSet *done = [keys setByAddingObjectsFromSet:before[@"keys"] ?: [NSSet set]];
  NSDictionary *keeps = set ? @{} : [self keptNow:[self readKept]];
  NSMutableArray *left = [NSMutableArray array], *kept = [NSMutableArray array];
  for (NSDictionary *x in f[@"items"]) {
    NSArray *mine = Mine(x, [f[@"kind"] isEqual:@"extensions"]);
    if ([done containsObject:RowKey(x)] || (!set && !mine.count)) continue;
    [left addObject:x];
    if ([self fixKeeps:keeps line:x of:f at:mine]) [kept addObject:x];
  }
  if (done.count || kept.count) {
    NSString *a = done.count ? DoneText(f, done) : @"", *b = kept.count ? CountOf(f, f[@"words"][@"keptDone"], kept) : @"";
    now = @{@"text": [NSString stringWithFormat:@"%@%@%@", a, a.length && b.length ? @" " : @"", b], @"keys": done, @"all": @(left.count == 0), @"change": @(kept.count > 0 && kept.count == left.count)};
  }
  if (now == before || [now isEqual:before]) return;
  if (now) did[iid] = now; else [did removeObjectForKey:iid];
  if ([self.curPage isEqualToString:@"overview"]) [self rebuild];
}

// FINE: on a line of the full report that is fine because of what the person keeps, where the button changes that.
- (CGFloat)fixPart:(NSDictionary *)item on:(NSView *)card x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w fine:(BOOL)fine {
  NSDictionary *f = FixOf(item), *did = f ? [self fixDone:QStr(item[@"id"])] : nil;
  if (!f) return y;
  if (did) {
    QMakeIcon(card, @"pass", x, y + 13, 20);
    NSTextField *t = QText(card, fine ? did[@"text"] : [did[@"text"] stringByAppendingString:@" Check again to update your score."], QF(15, YES), QC(0x067647), x + 30, y + 13, w - 30);
    y = MAX(NSMaxY(t.frame), y + 33) + 2;
    if ([did[@"all"] boolValue]) return y;
  }
  QButton *b = QBtn(card, QStr([did[@"change"] boolValue] ? f[@"words"][@"change"] : f[@"button"]), 1, self, @selector(fixPressed:), x, y + 12);
  b.tag = (NSInteger)[[self fixItems] indexOfObjectIdenticalTo:item];
  [b.cell setAccessibilityLabel:[NSString stringWithFormat:@"%@: %@", b.title, QStr(item[@"title"])]];   // ("Turn it on" alone does not say what)
  return NSMaxY(b.frame) + 2;
}

- (void)fixPressed:(QButton *)b {
  NSArray *all = [self fixItems];
  if (b.tag >= 0 && b.tag < (NSInteger)all.count) [self fixOpen:all[b.tag]];
}

// ------------------------------------------------------------------ where the browsers are
- (BOOL)fixTesting { return [self envVal:@"QAC_BROWSERS_DIR"].length > 0; }
- (NSString *)fixFolder:(NSString *)browser {
  NSString *d = [self fixTesting] ? [self envVal:@"QAC_BROWSERS_DIR"] : [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support"];
  return [d stringByAppendingPathComponent:Browsers()[browser][@"dir"]];
}
- (NSString *)fixProfile:(NSDictionary *)place { return [[self fixFolder:place[@"browser"]] stringByAppendingPathComponent:place[@"profile"]]; }
// The browser's bundle identifier, and the path of the app (the copy that is open, when one is); nil when there is none.
- (NSArray *)fixApp:(NSString *)browser {
  if ([self fixTesting]) {
    NSArray *p = [[self envVal:@"QAC_BROWSER_APP"] componentsSeparatedByString:@"|"];
    return p.count == 3 && [p[0] isEqualToString:browser] ? @[p[1], p[2]] : nil;
  }
  NSString *bid = Browsers()[browser][@"id"];
  NSString *path = [NSRunningApplication runningApplicationsWithBundleIdentifier:bid].firstObject.bundleURL.path ?: [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:bid].path;
  return path.length ? @[bid, path] : nil;
}
- (NSArray<NSRunningApplication *> *)fixRunning:(NSString *)browser {
  NSArray *app = [self fixApp:browser];
  return app ? [NSRunningApplication runningApplicationsWithBundleIdentifier:app[0]] : @[];
}
// Does a program have the browser's folder open? Its SingletonLock is a link to "NAME OF THE MAC-PROCESS NUMBER", which
// can be left by a browser that was ended roughly: the process must be that browser. (This sees a copy of the browser
// that macOS does not list under its name.)
- (BOOL)fixLocked:(NSString *)browser {
  NSString *to = [[NSFileManager defaultManager] destinationOfSymbolicLinkAtPath:[[self fixFolder:browser] stringByAppendingPathComponent:@"SingletonLock"] error:nil];
  int pid = [[to componentsSeparatedByString:@"-"].lastObject intValue];
  char path[PROC_PIDPATHINFO_MAXSIZE];
  int n = pid > 1 && kill(pid, 0) == 0 ? proc_pidpath(pid, path, sizeof path) : 0;
  NSString *p = n > 0 ? [[NSString alloc] initWithBytes:path length:(NSUInteger)n encoding:NSUTF8StringEncoding] : nil;
  return [p.lastPathComponent isEqualToString:Browsers()[browser][@"program"]];
}
- (BOOL)fixIsOpen:(NSString *)browser {
  __block BOOL open = NO;
  OnMain(^{ open = [self fixRunning:browser].count > 0; });
  return open || [self fixLocked:browser];
}

// Opens the browser at PATH: on PAGE (nil: none), behind this window with BACK. ARGS are for a browser that starts now,
// and for one that is open only with FRESH (macOS then starts a second one, which hands them to the first and ends).
- (BOOL)fixStart:(NSString *)browser app:(NSString *)path page:(NSString *)page fresh:(BOOL)fresh back:(BOOL)back args:(NSArray *)args {
  NSMutableArray *a = [NSMutableArray array], *own = [NSMutableArray array];
  if (fresh) [a addObject:@"-n"];
  if (back) [a addObject:@"-g"];
  [a addObjectsFromArray:@[@"-a", path]];
  if (page) [a addObject:page];
  if ([self fixTesting]) {
    [own addObject:[@"--user-data-dir=" stringByAppendingString:[self fixFolder:browser]]];
    for (NSString *x in [[self envVal:@"QAC_BROWSER_ARGS"] componentsSeparatedByString:@" "]) if (x.length) [own addObject:x];
  }
  [own addObjectsFromArray:args ?: @[]];
  if (own.count) { [a addObject:@"--args"]; [a addObjectsFromArray:own]; }
  return RunTool(@"/usr/bin/open", a) != nil;
}

// ------------------------------------------------------------------ opening the sheet
// The button of ITEM.
- (void)fixOpen:(NSDictionary *)item {
  NSDictionary *f = FixOf(item);
  if (!f || !self.win || self.win.attachedSheet || [self isBusy]) return;
  NSString *kind = f[@"kind"];
  BOOL ext = [kind isEqualToString:@"extensions"];
  NSDictionary *did = [self fixDone:QStr(item[@"id"])], *keeps = [self keptNow:[self readKept]];
  NSMutableArray *rows = [NSMutableArray array];
  for (NSDictionary *x in f[@"items"]) {
    if (![x isKindOfClass:[NSDictionary class]] || [did[@"keys"] containsObject:RowKey(x)]) continue;
    NSArray *mine = Mine(x, ext);
    [rows addObject:[@{@"item": x, @"mine": mine, @"left": mine, @"on": @(mine.count > 0 && ![self fixKeeps:keeps line:x of:f at:mine])} mutableCopy]];
  }
  [self.win makeKeyAndOrderFront:nil];
  NSMutableDictionary *n = [@{@"id": QStr(item[@"id"]), @"fix": f, @"words": f[@"words"], @"rows": rows, @"open": @[], @"cur": @(-1), @"had": [NSMutableDictionary dictionary]} mutableCopy];
  self.fixNow = n;
  self.fixAwake = [[NSProcessInfo processInfo] beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep reason:@"The person is putting something right"];
  if ([kind isEqualToString:@"settings"]) { [self fixTurnOn]; return; }
  n[@"mode"] = ext ? @"extensions" : @"websites";
  if (ext) {   // (one that the person has removed since the check is not asked for)
    [self fixLeft:[self fixPlaces:[rows valueForKey:@"mine"] had:n[@"had"]] of:n];
    [self fixGone:n];
    [rows filterUsingPredicate:[NSPredicate predicateWithFormat:@"gone == nil"]];
    did = [self fixDone:n[@"id"]];
    if (![self fixMine].count && did) { n[@"mode"] = @"end"; n[@"end"] = @[@[@"pass", did[@"text"]]]; }
  }
  n[@"open"] = [self fixOpenBrowsers];
  [self fixDraw];
  // (not while a button is held down: the sheet it is on may be drawn again)
  __weak QApp *me = self;
  self.fixTimer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { [me fixLook]; }];
}

// ------------------------------------------------------------------ drawing it
// Who can change a line of the list that is not this person's.
static NSString *Other(NSDictionary *row) {
  for (NSDictionary *p in Places(row[@"item"])) {
    NSString *u = [p isKindOfClass:[NSDictionary class]] ? QStr(p[@"user"]) : @"";
    if (u.length && ![u isEqualToString:NSUserName()]) return u;
  }
  return @"";
}
// Where an extension is, and why to remove it.
static NSString *About(NSDictionary *x) {
  NSString *why = QStr(x[@"why"]);
  return [NSString stringWithFormat:@"%@%@%@", QStr(x[@"where"]), [x[@"off"] isEqual:@YES] ? @", turned off" : @"", why.length ? [@": " stringByAppendingString:why] : @""];
}
// A line's end at the right of V: the green mark and words.removed, or words.kept or skipped in grey. Returns where it
// starts.
static CGFloat EndWord(NSView *v, NSString *t, BOOL gone, CGFloat right, CGFloat y) {
  NSFont *font = QF(15, gone);
  CGFloat tw = QLabelW(t, font), x = right - tw;
  QLine(v, t, font, QC(gone ? 0x067647 : kQText4), x, y, tw, NSTextAlignmentLeft);
  if (gone) QMakeIcon(v, @"pass", x -= 28, y, 20);
  return x;
}

// The colour of a line of the list: red to block or remove it, as on the Updates page.
static void Colour(NSDictionary *row) {
  QCard *c = row[@"line"];
  c.fill = [row[@"on"] boolValue] ? QC(0xFDF3F2) : [NSColor whiteColor];
  [c setNeedsDisplay:YES];
}
// The websites or the extensions, each with its choice at the right: Block or Remove, which the app suggests, or Keep.
// Another account's has none.
- (QFlip *)fixChoices:(CGFloat)w {
  QFlip *v = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, w + 2 * kFixIn, 10)];
  NSDictionary *words = self.fixNow[@"words"];
  NSArray *rows = self.fixNow[@"rows"];
  NSMutableArray *others = [NSMutableArray array];
  BOOL ext = [self.fixNow[@"mode"] isEqual:@"extensions"];
  QCard *list = QMakeListCard(v, 0, w);
  CGFloat y = 0;
  for (NSUInteger i = 0; i < rows.count; i++) {
    NSMutableDictionary *r = rows[i];
    NSDictionary *x = r[@"item"];
    NSString *name = QStr(x[@"name"]), *where = ext ? About(x) : QStr(x[@"where"]), *other = [r[@"mine"] count] ? @"" : Fill(words[@"other"], @"name", Other(r));
    QRow *c = QMakeRow(list, y, 60, i > 0, nil, NULL, (NSInteger)i);
    QChoices *seg = nil;
    CGFloat right = w - 16;
    if (!other.length) {
      seg = QMakeChoices(c, @[@[QStr(self.fixNow[@"fix"][@"yes"]), QC(0x9F1F14)], @[QStr(words[@"keepYes"]), QC(kQInk)]], [r[@"on"] boolValue] ? 0 : 1, w - 14, 0);
      seg.tag = (NSInteger)i;
      seg.target = self;
      seg.action = @selector(fixPick:);
      [seg setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@", name, where]];
      right = NSMinX(seg.frame) - 14;
    } else if (ext) where = [where stringByAppendingFormat:@"\n%@", other];
    else if (![others containsObject:other]) [others addObject:other];
    NSTextField *t = QText(c, name, QF(15, YES), QC(seg ? kQInk : kQText4), 16, 12, right - 16);
    CGFloat h = MAX(60, NSMaxY(QText(c, where, QF(14, NO), QC(kQText4), 16, NSMaxY(t.frame) + 2, right - 16).frame) + 13);
    c.frame = NSMakeRect(0, y, w, h);
    [seg setFrameOrigin:NSMakePoint(NSMinX(seg.frame), floor((h - 32) / 2))];
    r[@"line"] = c;
    r[@"choice"] = seg;
    Colour(r);
    y += h;
  }
  QFinishListCard(list, y);
  [list setFrameOrigin:NSMakePoint(kFixIn, 0)];
  for (NSString *o in others) y = NSMaxY(QText(v, o, QF(14, NO), QC(kQText4), kFixIn, y + 10, w).frame);
  [v setFrameSize:NSMakeSize(v.frame.size.width, y)];
  return v;
}

// This person's extensions, each on a soft card: the one at work has a green edge, says what to do, and has its two
// buttons; the others say how they ended.
- (QFlip *)fixSteps:(CGFloat)w {
  QFlip *v = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, w + 2 * kFixIn, 10)];
  NSDictionary *words = self.fixNow[@"words"];
  NSArray *rows = self.fixNow[@"rows"];
  NSInteger cur = [self.fixNow[@"cur"] integerValue];
  CGFloat y = 0;
  for (NSUInteger i = 0; i < rows.count; i++) {
    NSDictionary *r = rows[i], *x = r[@"item"];
    BOOL gone = [r[@"gone"] boolValue], now = (NSInteger)i == cur;
    QCard *c = QMakeCard(v, y, w, now ? 0xFFFFFF : kQPaper, now ? kQGreen : 0xFFFFFFFF);
    c.radius = 12;
    CGFloat right = w - 16, h = 0;
    if (gone) right = EndWord(c, QStr(words[@"removed"]), YES, right, 14) - 14;
    else if ([r[@"skip"] boolValue] || ![r[@"on"] boolValue]) right = EndWord(c, QStr(words[[r[@"skip"] boolValue] ? @"skipped" : @"kept"]), NO, right, 14) - 14;
    NSTextField *t = QText(c, QStr(x[@"name"]), QF(15, YES), QC(kQInk), 16, 13, right - 16);
    h = NSMaxY(QText(c, About(x), QF(14, NO), QC(kQText3), 16, NSMaxY(t.frame) + 3, right - 16).frame);
    if (now) {
      BOOL opening = [self.fixNow[@"showing"] boolValue];
      if (opening) QMakeIcon(c, @"running", 16, h + 11, 20);
      CGFloat in = opening ? 28 : 0;
      h = MAX(NSMaxY(QText(c, QStr(r[@"note"]), QF(15, NO), QC(kQInk), 16 + in, h + 11, w - 32 - in).frame), h + 31);
      CGFloat bx = 16;
      for (NSString *k in @[@"again", @"keep"]) {
        QButton *b = QBtn(c, QStr(words[k]), 1, self, [k isEqualToString:@"again"] ? @selector(fixAgain:) : @selector(fixKeep:), bx, h + 11);
        [b setFrameSize:NSMakeSize(b.frame.size.width, 36)];
        b.tag = (NSInteger)i;
        [b.cell setAccessibilityLabel:[NSString stringWithFormat:@"%@: %@", b.title, QStr(x[@"name"])]];
        bx = NSMaxX(b.frame) + 10;
      }
      h += 11 + 36 + 2;
    }
    c.frame = NSMakeRect(kFixIn, y, w, h + 14);
    if (now) self.fixNow[@"view"] = c;
    y = NSMaxY(c.frame) + 10;
  }
  [v setFrameSize:NSMakeSize(v.frame.size.width, MAX(0, y - 10))];
  return v;
}

// The main button's word under the list: Block or Remove, or Keep when nothing is to be.
- (NSString *)fixWord { return QStr([self fixChosen].count || ![self fixMine].count ? self.fixNow[@"fix"][@"yes"] : self.fixNow[@"words"][@"keepYes"]); }
// The sheet as fixNow says (mode: websites or extensions, the list with its choices; walk: the extensions one at a time;
// busy or end), made or drawn again in its place.
- (void)fixDraw {
  NSMutableDictionary *n = self.fixNow;
  if (!n) return;
  NSDictionary *f = n[@"fix"], *words = n[@"words"];
  NSString *mode = n[@"mode"];
  BOOL walk = [mode isEqualToString:@"walk"], list = [mode isEqualToString:@"websites"] || [mode isEqualToString:@"extensions"], busy = [mode isEqualToString:@"busy"];
  QFixPanel *p = (QFixPanel *)self.fixSheet;
  // (the control that has the keyboard, and how far the list was scrolled, stay as they were)
  NSView *has = (NSView *)p.firstResponder;
  NSString *place = [has isKindOfClass:[NSView class]] && [has isDescendantOf:p.contentView] ? QKeyName(has) : nil;
  CGFloat at = self.fixScroll.contentView.bounds.origin.y, w = kFixW - 2 * kFixM;
  self.fixScroll = nil;
  [n removeObjectsForKeys:@[@"button", @"view"]];
  QFlip *v = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, kFixW, 400)];
  CGFloat y = NSMaxY(QText(v, QStr(f[@"title"]), QSignFont(22), QC(kQInk), kFixM, 28, w).frame);
  if (busy) {
    QMakeIcon(v, @"running", kFixM, y + 18, 24);
    NSTextField *t = QText(v, QStr(n[@"busy"]), QF(16, NO), QC(kQInk), kFixM + 38, y + 20, w - 38);
    y = MAX(NSMaxY(t.frame), y + 42) + 6;
  } else if (!list && !walk) {
    y += 4;
    for (NSArray *e in n[@"end"]) {
      QMakeIcon(v, e[0], kFixM, y + 14, 22);
      NSTextField *t = QText(v, e[1], QF(16, NO), QC(kQInk), kFixM + 34, y + 14, w - 34);
      y = MAX(NSMaxY(t.frame), y + 36);
    }
  } else {
    if (list && QStr(f[@"text"]).length) y = NSMaxY(QText(v, QStr(f[@"text"]), QF(15, NO), QC(kQText2), kFixM, y + 10, w).frame);
    // what happens to a browser that is open, or that the choices could not be saved: over the list, always in view
    NSArray *open = n[@"open"];
    NSMutableArray *says = [NSMutableArray array];
    if (open.count > 1 && QStr(words[@"openMany"]).length) [says addObject:Fill(words[@"openMany"], @"browser", QJoin(open))];
    else for (NSString *b in open) [says addObject:Fill(words[@"open"], @"browser", b)];
    if (walk) [says setArray:[n[@"saved"] boolValue] ? @[] : @[QStr(words[@"keptNot"])]];
    for (NSString *s in says) {
      QCard *c = QMakeCard(v, y + 14, w, 0xFFFAEB, 0xFFFFFFFF);
      c.radius = 10;
      NSTextField *t = QText(c, s, QF(14, NO), QC(0x93370D), 14, 10, w - 28);
      c.frame = NSMakeRect(kFixM, y + 14, w, NSMaxY(t.frame) + 11);
      y = NSMaxY(c.frame);
    }
    y += 14;
    // the list: as tall as it is, or as the window leaves room for; it scrolls when that is less. Its scroll bar stays
    // in view (as the page's own) and has its place beside the lines, in the margin.
    QFlip *doc = list ? [self fixChoices:w] : [self fixSteps:w];
    CGFloat tall = self.win ? self.win.contentView.bounds.size.height : 700, room = MAX(120, tall - 30 - y - 22 - kQBtnH - 28);
    NSScrollView *sc = [[NSScrollView alloc] initWithFrame:NSMakeRect(kFixM - kFixIn, y, w + 2 * kFixIn + [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy], MIN(doc.frame.size.height, room))];
    sc.hasVerticalScroller = YES;
    sc.autohidesScrollers = YES;
    sc.drawsBackground = NO;
    sc.borderType = NSNoBorder;
    sc.documentView = doc;
    self.fixScroll = sc;
    [self keepScrollBars];
    [v addSubview:sc];
    CGFloat most = MAX(0, doc.frame.size.height - sc.contentView.bounds.size.height);
    NSView *now = n[@"view"];   // (the extension at work: all of it in view)
    if (now) at = MIN(MAX(at, NSMaxY(now.frame) - sc.contentView.bounds.size.height), NSMinY(now.frame));
    [sc.contentView scrollToPoint:NSMakePoint(0, MAX(0, MIN(at, most)))];
    [sc reflectScrolledClipView:sc.contentView];
    y = NSMaxY(sc.frame);
  }
  if (!busy) {
    BOOL more = walk && [n[@"cur"] integerValue] >= 0;
    QButton *b = QBtn(v, walk ? QStr(words[more ? @"stop" : @"end"]) : list ? [self fixWord] : @"OK", more ? 1 : 0, self, @selector(fixYes:), 0, y + 22);
    [b setFrameOrigin:NSMakePoint(kFixW - kFixM - b.frame.size.width, b.frame.origin.y)];
    if (!more) b.keyEquivalent = @"\r";   // (Return does not stop what is not finished)
    b.enabled = !list || [self fixMine].count > 0;
    n[@"button"] = b;
    if (list) {
      QButton *c = QBtn(v, @"Cancel", 1, self, @selector(fixClose:), 0, b.frame.origin.y);
      [c setFrameOrigin:NSMakePoint(NSMinX(b.frame) - 12 - c.frame.size.width, c.frame.origin.y)];
    }
    y = NSMaxY(b.frame);
  }
  v.frame = NSMakeRect(0, 0, kFixW, y + 28);
  if (p) {
    p.held = busy;
    NSRect old = p.frame, now = [p frameRectForContentRect:v.frame];
    now.origin = NSMakePoint(old.origin.x, NSMaxY(old) - now.size.height);   // (its top stays where it is)
    // (what is in the content view changes, never the content view itself: macOS 26 leaves a new one blank)
    NSView *before = p.contentView.subviews.firstObject;
    [before removeFromSuperview];
    [p.contentView addSubview:v];
    dispatch_async(dispatch_get_main_queue(), ^{ (void)before; });   // (kept a moment: the button that was pressed may be in it)
    [p setFrame:now display:YES];
    [p recalculateKeyViewLoop];
    NSView *again = place ? QKeyView(v, place) ?: QKeyView(v, nil) : nil;
    if (again) [p makeFirstResponder:again];
    return;
  }
  p = [[QFixPanel alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
  p.releasedWhenClosed = NO;
  p.backgroundColor = [NSColor whiteColor];
  p.appearance = self.win.appearance;
  p.contentView = [[QFlip alloc] initWithFrame:v.frame];
  [p.contentView addSubview:v];
  p.held = busy;
  p.autorecalculatesKeyViewLoop = YES;
  [p setAccessibilityLabel:QStr(f[@"title"])];
  self.fixSheet = p;
  __weak QApp *me = self;
  [self.win beginSheet:p completionHandler:^(NSModalResponse r) { [me fixClosed]; }];
}

// The sheet at work, with TEXT and nothing to press.
- (void)fixBusy:(NSString *)text {
  self.fixNow[@"mode"] = @"busy";
  self.fixNow[@"busy"] = text;
  [self fixDraw];
  [self announce:text];
}
// How it ended: lines of [mark, words].
- (void)fixEnd:(NSArray *)lines {
  self.fixNow[@"mode"] = @"end";
  self.fixNow[@"end"] = lines;
  [self fixDraw];
  NSMutableArray *say = [NSMutableArray array];
  for (NSArray *l in lines) [say addObject:l[1]];
  [self announce:[say componentsJoinedByString:@" "]];
  [self fixFront];
}
// The app in front again: the browser was, or macOS's password window.
- (void)fixFront { if (!NSApp.isActive) [NSApp activateIgnoringOtherApps:YES]; }

- (void)fixYes:(id)s {
  if ([self.fixNow[@"mode"] isEqual:@"websites"]) [self fixBlock];
  else if ([self.fixNow[@"mode"] isEqual:@"extensions"]) [self fixWalk];
  else [self fixClose:nil];
}
- (void)fixClose:(id)s { if (self.fixSheet && !((QFixPanel *)self.fixSheet).held) [self.win endSheet:self.fixSheet]; }
- (void)fixClosed {
  NSMutableDictionary *n = self.fixNow;
  [self.fixTimer invalidate];
  self.fixTimer = nil;
  self.fixSheet = nil;
  self.fixScroll = nil;
  self.fixNow = nil;
  if (self.fixAwake) [[NSProcessInfo processInfo] endActivity:self.fixAwake];
  self.fixAwake = nil;
  if (![@[@"extensions", @"walk"] containsObject:QStr(n[@"mode"])]) return;
  // The card says how many are gone (and once more after a last look: one may have been removed a moment ago).
  [self fixGone:n];
  NSArray *mine = [n[@"rows"] valueForKey:@"mine"];
  dispatch_async(Work(), ^{
    NSArray *left = [self fixPlaces:mine had:n[@"had"]];
    dispatch_async(dispatch_get_main_queue(), ^{ if ([self fixLeft:left of:n].length) [self fixGone:n]; });
  });
}

// Every second: which browsers are open now, while the websites are chosen; which extensions are gone, while they are
// removed one at a time.
- (void)fixLook {
  NSMutableDictionary *n = self.fixNow;
  if ([n[@"mode"] isEqual:@"websites"]) {
    NSArray *open = [self fixOpenBrowsers];
    if (![open isEqualToArray:n[@"open"]]) { n[@"open"] = open; [self fixDraw]; }
  } else if ([n[@"mode"] isEqual:@"walk"] && !n[@"looking"]) {
    n[@"looking"] = @YES;
    NSArray *mine = [n[@"rows"] valueForKey:@"mine"];
    dispatch_async(Work(), ^{
      NSArray *left = [self fixPlaces:mine had:n[@"had"]];
      dispatch_async(dispatch_get_main_queue(), ^{
        [n removeObjectForKey:@"looking"];
        if (self.fixNow != n) return;
        NSString *say = [self fixLeft:left of:n];
        if ([self fixNext:say] || !say.length) return;
        [self fixDraw];
        [self announce:say];
      });
    });
  }
}

// ------------------------------------------------------------------ Block or Remove, or Keep
// The lines of the list that this person can change, and of those the ones to block or remove.
- (NSArray *)fixMine { return [self.fixNow[@"rows"] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"mine.@count > 0"]]; }
- (NSArray *)fixChosen {
  NSMutableArray *a = [NSMutableArray array];
  for (NSDictionary *r in self.fixNow[@"rows"]) if ([r[@"on"] boolValue] && [r[@"left"] count]) [a addObject:r];
  return a;
}
- (void)fixPick:(QChoices *)c {
  NSMutableDictionary *n = self.fixNow;
  if (c.tag < 0 || c.tag >= (NSInteger)[n[@"rows"] count]) return;
  NSMutableDictionary *r = n[@"rows"][c.tag];
  r[@"on"] = @(c.selectedSegment == 0);
  Colour(r);
  // (when the click is over: the button's word, and the words about the open browsers)
  dispatch_async(dispatch_get_main_queue(), ^{
    NSArray *open = [self fixOpenBrowsers];
    if (self.fixNow != n || !n[@"button"] || ([open isEqualToArray:n[@"open"]] && [[n[@"button"] title] isEqualToString:[self fixWord]])) return;
    n[@"open"] = open;
    [self fixDraw];
  });
}
// Remembers the choices, so that the next checks do not suggest what is kept: saved says whether that worked.
- (void)fixSave {
  NSMutableArray *a = [NSMutableArray array];
  for (NSDictionary *r in self.fixNow[@"rows"]) for (NSDictionary *p in r[@"mine"]) {
    NSMutableDictionary *x = [KeptLine(self.fixNow[@"fix"], r[@"item"], p) mutableCopy];
    x[@"keep"] = @(![r[@"on"] boolValue]);
    [a addObject:x];
  }
  self.fixNow[@"saved"] = @([self saveKept:a]);
}
// The line about what is kept for the end of the sheet; none when nothing is.
- (NSArray *)fixKept {
  NSMutableArray *a = [NSMutableArray array];
  for (NSDictionary *r in [self fixMine]) if (![r[@"on"] boolValue]) [a addObject:r[@"item"]];
  NSDictionary *f = self.fixNow[@"fix"], *w = f[@"words"];
  return !a.count ? @[] : @[[self.fixNow[@"saved"] boolValue] ? @[@"pass", CountOf(f, w[@"keptDone"], a)] : @[@"warn", QStr(w[@"keptNot"])]];
}

// ------------------------------------------------------------------ websites that may show notifications
// The browsers of the websites to block, by their names in a check.
- (NSArray *)fixBrowsers {
  NSMutableArray *a = [NSMutableArray array];
  for (NSDictionary *r in [self fixChosen]) for (NSDictionary *p in r[@"mine"]) if (![a containsObject:p[@"browser"]]) [a addObject:p[@"browser"]];
  return a;
}
// ...and of those the ones that are open now, by their short names.
- (NSArray *)fixOpenBrowsers {
  NSMutableArray *a = [NSMutableArray array];
  if ([self.fixNow[@"mode"] isEqual:@"websites"]) for (NSString *b in [self fixBrowsers]) if ([self fixRunning:b].count) [a addObject:ShortName(b)];
  return a;
}

- (void)fixBlock {
  NSMutableDictionary *n = self.fixNow;
  NSArray *chosen = [self fixChosen], *open = [self fixOpenBrowsers];
  // (a browser opened since the sheet last looked: first its words)
  for (NSString *b in open) if (![n[@"open"] containsObject:b]) { n[@"open"] = open; [self fixDraw]; return; }
  [self fixSave];
  if (!chosen.count) { [self fixBlocked:@{} chosen:@[]]; return; }
  NSMutableDictionary *by = [NSMutableDictionary dictionary];   // browser: { profile: websites }
  for (NSDictionary *r in chosen) for (NSDictionary *p in r[@"mine"]) {
    if (!by[p[@"browser"]]) by[p[@"browser"]] = [NSMutableDictionary dictionary];
    NSMutableDictionary *profs = by[p[@"browser"]];
    if (!profs[p[@"profile"]]) profs[p[@"profile"]] = [NSMutableArray array];
    [profs[p[@"profile"]] addObject:QStr(r[@"item"][@"name"])];
  }
  NSArray *order = [self fixBrowsers];
  [self fixBusy:QStr(n[@"words"][@"busy"])];
  dispatch_async(Work(), ^{
    NSMutableDictionary *how = [NSMutableDictionary dictionary];
    for (NSString *b in order) how[b] = [self fixBlockIn:b profiles:by[b]];
    dispatch_async(dispatch_get_main_queue(), ^{ [self fixBlocked:how chosen:chosen]; });
  });
}

// Blocks the websites in one browser: "done"; "stuck" when it did not close (nothing was changed then); or "failed".
- (NSString *)fixBlockIn:(NSString *)browser profiles:(NSDictionary *)profs {
  __block NSArray *pids = @[];
  __block NSString *path = nil;
  OnMain(^{
    NSArray<NSRunningApplication *> *apps = [self fixRunning:browser];
    pids = [apps valueForKey:@"processIdentifier"];
    path = [self fixApp:browser][1];
    for (NSRunningApplication *a in apps) [a terminate];   // (as its own Quit: it may ask the person something first)
  });
  BOOL open = YES;
  for (int i = 0; i <= 60; i++) {   // up to 15 seconds
    if (i) usleep(250000);
    open = [self fixIsOpen:browser];
    for (NSNumber *p in pids) open = open || kill(p.intValue, 0) == 0;
    if (!open || !pids.count) break;   // (open in a way that it cannot be asked: no need to wait)
  }
  if (open) return @"stuck";
  BOOL ok = YES;
  for (NSString *prof in profs) {
    NSString *file = [[[self fixFolder:browser] stringByAppendingPathComponent:prof] stringByAppendingPathComponent:@"Preferences"];
    if (![self fixBlock:profs[prof] in:file isOpen:^BOOL { return [self fixIsOpen:browser]; }]) ok = NO;
  }
  if (pids.count && path) [self fixReopen:browser app:path];
  return ok ? @"done" : @"failed";
}

// Opens BROWSER (the app at PATH) again as it was, and waits until its window is there, so that this app can come to the
// front after it. With more profiles than one it would first ask which one to use, and bring back only that one's tabs.
// The mark that it "was restarted", which it makes itself for its own updates, brings back every window instead. A
// browser that was open without any window stays closed: it would open the ones the person had closed.
- (void)fixReopen:(NSString *)browser app:(NSString *)path {
  NSString *file = [[self fixFolder:browser] stringByAppendingPathComponent:@"Local State"];
  struct stat st;
  NSData *was = ReadMine(file, &st), *no = [@"\"was\":{\"restarted\":false}" dataUsingEncoding:NSUTF8StringEncoding], *yes = [@"\"was\":{\"restarted\":true}" dataUsingEncoding:NSUTF8StringEncoding];
  id o = was ? [NSJSONSerialization JSONObjectWithData:was options:0 error:nil] : nil;
  NSDictionary *p = [o isKindOfClass:[NSDictionary class]] && [o[@"profile"] isKindOfClass:[NSDictionary class]] ? o[@"profile"] : nil;
  if ([p[@"last_active_profiles"] isKindOfClass:[NSArray class]] && ![p[@"last_active_profiles"] count]) return;
  if ([p[@"info_cache"] isKindOfClass:[NSDictionary class]] && [p[@"info_cache"] count] > 1) {
    NSRange r = [was rangeOfData:no options:0 range:NSMakeRange(0, was.length)];
    if (r.location != NSNotFound && [was rangeOfData:no options:NSDataSearchBackwards range:NSMakeRange(0, was.length)].location == r.location) {
      NSMutableData *now = [was mutableCopy];
      [now replaceBytesInRange:r withBytes:yes.bytes length:yes.length];
      ReplaceMine(file, now, st, ^BOOL { return [self fixIsOpen:browser]; });
    }
  }
  if (![self fixStart:browser app:path page:nil fresh:NO back:YES args:@[@"--restore-last-session"]]) return;
  for (int i = 0; i < 40; i++) {   // up to 10 seconds
    __block NSArray *pids = nil;
    OnMain(^{ pids = [[self fixRunning:browser] valueForKey:@"processIdentifier"]; });
    if (WindowsOf(pids, YES).count) break;
    usleep(250000);
  }
}

// The settings WAS with HOSTS blocked, and how many digits that changed; nil when they are not as expected.
- (NSData *)fixBlock:(NSArray *)hosts of:(NSData *)was changed:(NSInteger *)changed {
  NSString *js = QReadFile([self.resDir stringByAppendingPathComponent:@"app/browserfix.js"]), *text = [[NSString alloc] initWithData:was encoding:NSUTF8StringEncoding];
  if (!js || !text) return nil;
  JSContext *c = [[JSContext alloc] init];
  [c evaluateScript:js];
  JSValue *r = [c[@"QacBrowserFix"] invokeMethod:@"blockNotifications" withArguments:@[text, hosts]];
  if (![r isObject]) return nil;
  NSData *now = [[r[@"text"] toString] dataUsingEncoding:NSUTF8StringEncoding];
  *changed = [r[@"changed"] toInt32];
  // (looked at once more here, byte for byte: a 1 that became a 2 that many times, and nothing else)
  if (now.length != was.length) return nil;
  const char *a = was.bytes, *b = now.bytes;
  NSInteger d = 0;
  for (NSUInteger i = 0; i < was.length; i++) {
    if (a[i] == b[i]) continue;
    if (a[i] != '1' || b[i] != '2') return nil;
    d++;
  }
  return d == *changed ? now : nil;
}

// YES when none of HOSTS may show notifications any more by the settings in FILE, which is read again afterwards. Nothing
// of the file is kept anywhere.
- (BOOL)fixBlock:(NSArray *)hosts in:(NSString *)file isOpen:(BOOL (^)(void))isOpen {
  struct stat st;
  if (lstat(file.fileSystemRepresentation, &st) != 0 && errno == ENOENT) return YES;   // (the profile is gone: nothing is allowed there)
  NSInteger changed = 0;
  NSData *was = ReadMine(file, &st), *now = was ? [self fixBlock:hosts of:was changed:&changed] : nil;
  if (!now) return NO;
  if (changed == 0) return YES;
  if (!ReplaceMine(file, now, st, isOpen)) return NO;
  NSData *back = ReadMine(file, &st);
  return [back isEqualToData:now] && [self fixBlock:hosts of:back changed:&changed] && changed == 0;
}

- (void)fixBlocked:(NSDictionary *)how chosen:(NSArray *)chosen {
  NSMutableDictionary *n = self.fixNow;
  NSDictionary *words = n[@"words"];
  NSMutableSet *done = [NSMutableSet set];
  NSMutableArray *lines = [NSMutableArray array];
  for (NSDictionary *r in chosen) {
    BOOL ok = YES;
    for (NSDictionary *p in r[@"mine"]) if (![how[p[@"browser"]] isEqual:@"done"]) ok = NO;
    if (ok) [done addObject:RowKey(r[@"item"])];
  }
  if (done.count) [lines addObject:@[@"pass", DoneText(n[@"fix"], done)]];
  [lines addObjectsFromArray:[self fixKept]];
  [self fixDone:n keys:done];
  BOOL failed = NO;
  for (NSString *b in [how.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
    if ([how[b] isEqual:@"stuck"]) [lines addObject:@[@"warn", Fill(words[@"stuck"], @"browser", ShortName(b))]];
    else if (![how[b] isEqual:@"done"]) failed = YES;
  }
  if (failed) [lines addObject:@[@"warn", QStr(words[@"failed"])]];
  [self fixEnd:lines];
}

// ------------------------------------------------------------------ browser extensions
// Is the extension still at PLACE? Its folder goes when it is removed (Firefox: its line in extensions.json). A browser
// that keeps the folder for a while has already taken the extension out of its settings: HAD keeps, for this sheet, which
// ones were in them, and what those files said (they are read again only when they change).
- (BOOL)fixThere:(NSDictionary *)place had:(NSMutableDictionary *)had {
  NSString *prof = [self fixProfile:place], *ext = place[@"id"];
  BOOL fox = [place[@"browser"] isEqual:kFirefox], in = NO, known = NO;
  if (!fox && access([NSString stringWithFormat:@"%@/Extensions/%@", prof, ext].fileSystemRepresentation, F_OK) != 0) return NO;
  for (NSString *f in fox ? @[@"extensions.json"] : @[@"Secure Preferences", @"Preferences"]) {
    NSString *file = [prof stringByAppendingPathComponent:f];
    struct stat st;
    if (stat(file.fileSystemRepresentation, &st) != 0) { if (fox && errno == ENOENT) return NO; continue; }
    NSString *mark = [NSString stringWithFormat:@"%llu %lld %ld.%ld", st.st_ino, st.st_size, (long)st.st_mtimespec.tv_sec, (long)st.st_mtimespec.tv_nsec];
    if (![had[file][0] isEqual:mark]) {
      NSData *d = [NSData dataWithContentsOfFile:file];
      id o = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
      if (![o isKindOfClass:[NSDictionary class]]) return YES;   // (cannot be told now: the next look will)
      NSMutableSet *ids = [NSMutableSet set];
      if (fox) {
        for (id a in [o[@"addons"] isKindOfClass:[NSArray class]] ? o[@"addons"] : @[]) if ([a isKindOfClass:[NSDictionary class]] && ![a[@"pendingUninstall"] isEqual:@YES]) [ids addObject:QStr(a[@"id"])];
      } else {
        NSDictionary *e = [o[@"extensions"] isKindOfClass:[NSDictionary class]] ? o[@"extensions"][@"settings"] : nil;
        if (![e isKindOfClass:[NSDictionary class]]) e = @{};
        for (NSString *k in e) if ([e[k] isKindOfClass:[NSDictionary class]] && (e[k][@"path"] || e[k][@"manifest"])) [ids addObject:k];
      }
      had[file] = @[mark, ids];
    }
    known = YES;
    in = in || [had[file][1] containsObject:ext];
  }
  if (fox) return in || !known;
  NSString *key = [NSString stringWithFormat:@"%@ %@", prof, ext];
  if (in) had[key] = @YES;
  return in || !had[key];
}
// For each line of a list, by its places on this account (MINE): those where the extension still is.
- (NSArray *)fixPlaces:(NSArray *)mine had:(NSMutableDictionary *)had {
  NSMutableArray *a = [NSMutableArray array];
  for (NSArray *places in mine) {
    NSMutableArray *left = [NSMutableArray array];
    for (NSDictionary *p in places) if ([self fixThere:p had:had]) [left addObject:p];
    [a addObject:left];
  }
  return a;
}
// Puts that (LEFT) in the lines of N; returns what is new: "Name: Removed".
- (NSString *)fixLeft:(NSArray *)left of:(NSDictionary *)n {
  NSMutableArray *say = [NSMutableArray array];
  for (NSUInteger i = 0; i < left.count; i++) {
    NSMutableDictionary *r = n[@"rows"][i];
    r[@"left"] = left[i];
    if (![r[@"mine"] count] || [left[i] count] || [r[@"gone"] boolValue]) continue;
    r[@"gone"] = @YES;
    [say addObject:[NSString stringWithFormat:@"%@: %@", QStr(r[@"item"][@"name"]), QStr(n[@"words"][@"removed"])]];
  }
  return [say componentsJoinedByString:@". "];
}
// The card says how many are gone, and how many are kept.
- (void)fixGone:(NSDictionary *)n {
  NSMutableSet *gone = [NSMutableSet set];
  for (NSDictionary *r in n[@"rows"]) if ([r[@"gone"] boolValue]) [gone addObject:RowKey(r[@"item"])];
  [self fixDone:n keys:gone];
}

// Remove: the ones to remove, one at a time, each in its browser.
- (void)fixWalk {
  NSMutableDictionary *n = self.fixNow;
  n[@"rows"] = [[self fixMine] mutableCopy];
  [self fixSave];
  if (![self fixChosen].count) { [self fixGone:n]; [self fixEnd:[self fixKept]]; return; }
  n[@"mode"] = @"walk";
  [self fixNext:nil];
}
// The first one to remove that is still there is the one at work: its page opens (one that is in several profiles: in
// one after the other). None: that was the last. SAY: what VoiceOver says first. NO when nothing changed.
- (BOOL)fixNext:(NSString *)say {
  NSMutableDictionary *n = self.fixNow;
  if (![n[@"mode"] isEqual:@"walk"] || [n[@"ended"] boolValue]) return NO;
  NSArray *rows = n[@"rows"];
  NSInteger was = [n[@"cur"] integerValue], cur = -1;
  for (NSUInteger i = 0; i < rows.count && cur < 0; i++) if ([rows[i][@"on"] boolValue] && ![rows[i][@"skip"] boolValue] && [rows[i][@"left"] count]) cur = (NSInteger)i;
  n[@"cur"] = @(cur);
  if (cur < 0) {
    n[@"ended"] = @YES;
    [self fixDraw];
    [self announce:[(say.length ? [say stringByAppendingString:@". "] : @"") stringByAppendingString:QStr(n[@"words"][@"end"])]];
    [self fixFront];
    return YES;
  }
  NSDictionary *at = [rows[cur][@"left"] firstObject];
  if (cur == was && [rows[cur][@"at"] isEqual:at]) return NO;
  rows[cur][@"at"] = at;
  [self fixShow:say];
  return YES;
}

// Opens the browser on the page of the extension at work, and says what to do there.
- (void)fixShow:(NSString *)say {
  NSMutableDictionary *n = self.fixNow, *r = n[@"rows"][[n[@"cur"] integerValue]];
  NSDictionary *at = r[@"at"], *words = n[@"words"];
  NSString *browser = at[@"browser"], *name = ShortName(browser);
  NSNumber *turn = @([n[@"turn"] integerValue] + 1);
  n[@"turn"] = turn;
  n[@"showing"] = @YES;
  r[@"note"] = Fill(words[@"opening"], @"browser", name);
  [self fixDraw];
  [self announce:[NSString stringWithFormat:@"%@%@: %@", say.length ? [say stringByAppendingString:@". "] : @"", QStr(r[@"item"][@"name"]), r[@"note"]]];
  dispatch_async(Work(), ^{
    BOOL ok = [self fixShowPage:at after:n];
    dispatch_async(dispatch_get_main_queue(), ^{
      if (self.fixNow != n || ![n[@"turn"] isEqual:turn]) return;   // (closed, or the next one's turn already)
      n[@"showing"] = @NO;
      r[@"note"] = Fill(words[[browser isEqual:kFirefox] ? @"helpFirefox" : ok ? @"shown" : @"help"], @"browser", name);
      [self fixDraw];
      [self announce:r[@"note"]];
    });
  });
}
- (void)fixAgain:(id)s {
  NSMutableDictionary *n = self.fixNow;
  if ([n[@"mode"] isEqual:@"walk"] && [n[@"cur"] integerValue] >= 0 && ![n[@"showing"] boolValue]) [self fixShow:nil];
}
- (void)fixKeep:(id)s {
  NSMutableDictionary *n = self.fixNow;
  NSInteger cur = [n[@"cur"] integerValue];
  if (![n[@"mode"] isEqual:@"walk"] || cur < 0) return;
  n[@"rows"][cur][@"skip"] = @YES;   // (not now: the next check suggests it again)
  [self fixNext:[NSString stringWithFormat:@"%@: %@", QStr(n[@"rows"][cur][@"item"][@"name"]), QStr(n[@"words"][@"skipped"])]];
}

// Opens the browser on the page of the extension at PLACE, in the right profile; N remembers the last one shown.
- (BOOL)fixShowPage:(NSDictionary *)place after:(NSMutableDictionary *)n {
  NSString *browser = place[@"browser"], *page = QExtensionPage(browser, place[@"id"]), *prof = [self fixProfile:place];
  __block NSArray *app = nil, *pids = @[];
  __block BOOL again = NO;
  OnMain(^{
    app = [self fixApp:browser];
    pids = [[self fixRunning:browser] valueForKey:@"processIdentifier"];
    again = [n[@"last"] isEqual:prof];
    n[@"last"] = prof;
  });
  if (!page || !app) return NO;
  BOOL fox = [browser isEqual:kFirefox];
  NSInteger profs = 0;
  for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[self fixFolder:browser] error:nil]) if (fox ? ![f hasPrefix:@"."] : Fits(f, kProfile)) profs++;
  NSArray *which = profs < 2 ? @[] : fox ? @[@"-profile", prof] : @[[@"--profile-directory=" stringByAppendingString:place[@"profile"]]];
  if (!pids.count) return [self fixStart:browser app:app[1] page:page fresh:NO back:NO args:which];
  // The page opens in the window that was used last. With more profiles than one, a window of the right one comes first.
  if (profs > 1 && !fox && !again) {
    NSSet *before = WindowsOf(pids, NO);
    if (![self fixStart:browser app:app[1] page:nil fresh:YES back:NO args:which]) return NO;
    for (int i = 0; i < 40 && [WindowsOf(pids, YES) isSubsetOfSet:before]; i++) usleep(250000);
    usleep(1000000);
  }
  return [self fixStart:browser app:app[1] page:page fresh:NO back:NO args:nil];
}

// ------------------------------------------------------------------ protection that is off
- (void)fixTurnOn {
  NSMutableDictionary *n = self.fixNow;
  NSMutableArray *ids = [NSMutableArray array];
  for (NSDictionary *r in n[@"rows"]) if ([@[@"firewall", @"gatekeeper", @"updates"] containsObject:QStr(r[@"item"][@"id"])]) [ids addObject:r[@"item"][@"id"]];
  if (!ids.count) { [self fixClosed]; return; }
  [self fixBusy:QStr(n[@"words"][@"busy"])];
  NSString *script = [self.resDir stringByAppendingPathComponent:@"qac/mac/qac-protect.sh"];
  dispatch_async(Work(), ^{
    NSArray *said = [RunTool(@"/bin/bash", [@[script] arrayByAddingObjectsFromArray:ids]) componentsSeparatedByString:@"\n"];
    dispatch_async(dispatch_get_main_queue(), ^{
      if (self.fixNow != n) return;
      if ([said containsObject:@"cancelled"]) {   // the password window was closed: the button simply stays
        ((QFixPanel *)self.fixSheet).held = NO;
        [self fixClose:nil];
        return;
      }
      NSMutableSet *on = [NSMutableSet set];
      NSMutableArray *off = [NSMutableArray array], *lines = [NSMutableArray array];
      for (NSDictionary *r in n[@"rows"]) {
        NSDictionary *x = r[@"item"];
        if ([said containsObject:[QStr(x[@"id"]) stringByAppendingString:@" on"]]) [on addObject:RowKey(x)];
        else [off addObject:QStr(x[@"name"])];
      }
      if (on.count) [lines addObject:@[@"pass", DoneText(n[@"fix"], on)]];
      if (off.count) [lines addObject:@[@"warn", Fill(n[@"words"][@"failed"], @"names", QJoin(off))]];
      [self fixDone:n keys:on];
      [self fixEnd:lines];
    });
  });
}

// ------------------------------------------------------------------ test control (runControl)
- (BOOL)fixTest:(NSString *)cmd {
  if (![cmd hasPrefix:@"fix"]) return NO;
  NSArray *p = [cmd componentsSeparatedByString:@" "];
  if ([cmd hasPrefix:@"fix "]) {
    for (NSDictionary *it in [self fixItems]) if ([QStr(it[@"id"]) isEqualToString:p[1]]) { [self fixOpen:it]; break; }
  } else if ([p[0] isEqualToString:@"fixpick"] && p.count > 2) {
    NSArray *rows = self.fixNow[@"rows"];
    if ([p[1] integerValue] >= 0 && [p[1] integerValue] < (NSInteger)rows.count) QTestPick(rows[[p[1] integerValue]][@"choice"], [p[2] isEqualToString:@"keep"]);
  } else if ([cmd isEqualToString:@"fixagain"] || [cmd isEqualToString:@"fixkeep"]) {
    for (QButton *b in [self.fixNow[@"view"] subviews]) if ([b isKindOfClass:[QButton class]] && b.action == ([cmd isEqualToString:@"fixagain"] ? @selector(fixAgain:) : @selector(fixKeep:))) { [b performClick:nil]; break; }
  } else if ([cmd isEqualToString:@"fixgo"]) [self.fixNow[@"button"] performClick:nil];
  else if ([cmd isEqualToString:@"fixcancel"]) [self.fixSheet cancelOperation:nil];
  return YES;
}
- (NSString *)fixState {
  NSMutableDictionary *n = self.fixNow;
  if (!n) return @"";
  QButton *b = n[@"button"];
  // (the extension at work, which of its places, and whether its page is open)
  NSInteger cur = [n[@"cur"] integerValue];
  NSDictionary *r0 = cur >= 0 ? n[@"rows"][cur] : nil;
  NSMutableString *o = [NSMutableString stringWithFormat:@"fix=%@ %@ cur=%ld place=%lu page=%d held=%d button=%@ on=%d win=%ld size=%.0fx%.0f list=%.0f of %.0f\n", n[@"id"], n[@"mode"],
    (long)cur, r0[@"at"] ? (unsigned long)[r0[@"mine"] indexOfObject:r0[@"at"]] + 1 : 0, r0 && ![n[@"showing"] boolValue], ((QFixPanel *)self.fixSheet).held,
    b.title ?: @"-", b.isEnabled, (long)self.fixSheet.windowNumber, self.fixSheet.frame.size.width, self.fixSheet.frame.size.height,
    self.fixScroll.contentView.bounds.size.height, self.fixScroll.documentView.frame.size.height];
  for (NSDictionary *r in n[@"rows"]) [o appendFormat:@"fixrow=%@ | %@ | on=%d skip=%d mine=%lu gone=%d\n", QStr(r[@"item"][@"name"]), QStr(r[@"item"][@"where"]), [r[@"on"] boolValue], [r[@"skip"] boolValue], (unsigned long)[r[@"mine"] count], [r[@"gone"] boolValue]];
  return o;
}

@end
