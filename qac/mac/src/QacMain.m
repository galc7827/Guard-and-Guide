// QAC Mac Updater: the window, the navigation rail and the runs of the check and the updates.
//
// One window: a rail on the left (Overview, Updates, History, Settings) and the page beside it.
// Everything is drawn natively. A check (qac-check.sh) and the updates (qac-update.sh, which runs
// the kit's update-mac.sh) have no window of their own: this window shows their progress, and
// talks to them through files in a folder of the run (as the kit's update window does).
//
// Data: ~/Library/Application Support/QAC Mac Updater (checks/<stamp>/scan.json, update.json,
// settings.json). Started with --reminder (by the monthly LaunchAgent) it shows a small notice
// instead, and only when the last check is old. Test settings, from the environment or from
// Contents/Resources/qac-env.txt (NAME=value lines): QAC_DATA_DIR, QAC_AGENTS_DIR, QAC_QUICK,
// QAC_UPDATE_DRY_RUN, QAC_TEST_SAVE_TO (a file the report is saved to, no panel) and
// QAC_TEST_CONTROL (a folder whose cmd.txt drives the window; see runControl).
#import "Qac.h"
#include <signal.h>

static NSString *const kName = @"QAC Mac Updater";
static NSString *const kVersion = @"1.0.0";

@implementation QApp {
  NSTask *_lastTask;
  double _nextSecond;
  NSString *_lastBuilt;
  BOOL _forceQuit;
}

// ------------------------------------------------------------------ settings of a test
- (NSString *)envVal:(NSString *)k {
  NSString *v = [[[NSProcessInfo processInfo] environment] objectForKey:k];
  if (v.length) return v;
  for (NSString *ln in [self.envText componentsSeparatedByString:@"\n"]) {
    NSString *p = [k stringByAppendingString:@"="];
    if ([ln hasPrefix:p] && ln.length > p.length) return [ln substringFromIndex:p.length];
  }
  return @"";
}

- (BOOL)isBusy {
  if (self.checkRunning || self.gotoAt > 0) return YES;
  if (self.updWorking && !self.updEnded) return YES;
  return NO;
}

// ------------------------------------------------------------------ the window
- (NSTextField *)railLabel:(NSString *)s font:(NSFont *)f color:(NSColor *)c frame:(NSRect)r {
  NSTextField *t = [NSTextField labelWithString:s];
  t.font = f;
  t.textColor = c;
  t.frame = r;
  [self.railView addSubview:t];
  return t;
}

- (void)makeRail:(CGFloat)h {
  QCard *rail = [[QCard alloc] initWithFrame:NSMakeRect(0, 0, 216, h)];
  rail.fill = QC(0xF9FAFB);
  rail.border = nil;
  rail.radius = 0;
  rail.autoresizingMask = NSViewHeightSizable;
  self.railView = rail;
  NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(18, 22, 40, 40)];
  iv.image = [NSApp applicationIconImage];
  [rail addSubview:iv];
  [self railLabel:kName font:QF(14, YES) color:QC(0x101828) frame:NSMakeRect(64, 24, 146, 18)];
  [self railLabel:@"Your Mac's check-up" font:QF(11, NO) color:QC(0x667085) frame:NSMakeRect(64, 43, 146, 16)];
  self.navButtons = [NSMutableDictionary dictionary];
  NSArray *items = @[@[@"overview", @"Overview"], @[@"updates", @"Updates"], @[@"history", @"History"], @[@"settings", @"Settings"]];
  CGFloat y = 92;
  for (NSArray *it in items) {
    QNav *b = [[QNav alloc] initWithFrame:NSMakeRect(12, y, 192, 38)];
    b.title = it[1];
    b.identifier = it[0];
    b.target = self;
    b.action = @selector(navClicked:);
    [rail addSubview:b];
    self.navButtons[it[0]] = b;
    y += 42;
  }
  self.railBusy = [NSTextField wrappingLabelWithString:@""];
  self.railBusy.font = QF(12, NO);
  self.railBusy.textColor = QC(0x667085);
  self.railBusy.frame = NSMakeRect(18, y + 12, 180, 60);
  [rail addSubview:self.railBusy];
  QCard *card = [[QCard alloc] initWithFrame:NSMakeRect(12, h - 118, 192, 100)];
  card.autoresizingMask = NSViewMinYMargin;
  [rail addSubview:card];
  self.railCard = card;
  self.railGrade = QLine(card, @"", [NSFont systemFontOfSize:30 weight:NSFontWeightBold], QC(0x12B76A), 14, 10, 80, NSTextAlignmentLeft);
  self.railScoreLine = QLine(card, @"", QF(13, YES), QC(0x101828), 14, 52, 168, NSTextAlignmentLeft);
  self.railWhen = QLine(card, @"", QF(11, NO), QC(0x667085), 14, 72, 168, NSTextAlignmentLeft);
}

- (void)navClicked:(QNav *)b {
  NSString *p = b.identifier;
  if ([self isBusy]) { [self updateRail]; return; }
  [self show:p];
}

- (void)updateRail {
  BOOL busy = [self isBusy];
  NSString *cur = [self.curPage isEqualToString:@"checking"] ? @"overview" : [self.curPage isEqualToString:@"historydetail"] ? @"history" : self.curPage;
  for (NSString *k in self.navButtons) {
    QNav *b = self.navButtons[k];
    b.selected = [k isEqualToString:cur];
    b.enabled = !busy;
  }
  self.railBusy.stringValue = busy ? (self.checkRunning || [self.curPage isEqualToString:@"checking"] ? @"Checking your Mac. The other pages are available again when it finishes." : @"Updating. The other pages are available again when it finishes.") : @"";
  NSDictionary *m = self.model;
  if ([m[@"score"] isKindOfClass:[NSNumber class]]) {
    NSInteger sc = [m[@"score"] integerValue];
    NSColor *c = sc >= 90 ? QC(0x12B76A) : sc >= 70 ? QC(0xF79009) : QC(0xF04438);
    self.railCard.hidden = NO;
    self.railGrade.stringValue = QStr(m[@"grade"]);
    self.railGrade.textColor = c;
    self.railScoreLine.stringValue = [NSString stringWithFormat:@"Score %ld - %@", (long)sc, sc >= 90 ? @"in good shape" : sc >= 70 ? @"mostly fine" : @"needs attention"];
    self.railWhen.stringValue = [NSString stringWithFormat:@"Checked %@", QAgo(QStr(m[@"lastChecked"]))];
  } else {
    self.railCard.hidden = YES;
  }
}

- (void)setClosable:(BOOL)flag {
  [[self.win standardWindowButton:NSWindowCloseButton] setEnabled:flag];
  self.closeItem.enabled = flag;
  self.quitItem.enabled = flag;
}

- (void)makeMenus {
  NSMenu *bar = [[NSMenu alloc] init];
  NSMenu *appMenu = [[NSMenu alloc] init];
  appMenu.autoenablesItems = NO;
  [appMenu addItemWithTitle:[@"Hide " stringByAppendingString:kName] action:@selector(hide:) keyEquivalent:@"h"];
  [appMenu addItem:[NSMenuItem separatorItem]];
  self.quitItem = [appMenu addItemWithTitle:[@"Quit " stringByAppendingString:kName] action:@selector(terminate:) keyEquivalent:@"q"];
  NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
  [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
  [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
  [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
  [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
  NSMenu *win = [[NSMenu alloc] initWithTitle:@"Window"];
  win.autoenablesItems = NO;
  [win addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
  self.closeItem = [win addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
  for (NSMenu *m in @[appMenu, edit, win]) {
    NSMenuItem *top = [[NSMenuItem alloc] init];
    top.submenu = m;
    [bar addItem:top];
  }
  [NSApp setMainMenu:bar];
  [NSApp setWindowsMenu:win];
}

- (void)makeWindow {
  NSRect sf = [[NSScreen mainScreen] visibleFrame];
  CGFloat w = MIN(1140, sf.size.width - 40), h = MIN(780, sf.size.height - 40);
  self.win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, w, h)
                                         styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                           backing:NSBackingStoreBuffered defer:NO];
  self.win.title = kName;
  self.win.releasedWhenClosed = NO;
  self.win.contentMinSize = NSMakeSize(1000, 620);
  self.win.delegate = self;
  self.win.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
  self.win.backgroundColor = [NSColor whiteColor];
  NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
  self.win.contentView = root;
  [self makeRail:h];
  [root addSubview:self.railView];
  QContent *content = [[QContent alloc] initWithFrame:NSMakeRect(216, 0, w - 216, h)];
  content.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  __weak QApp *me = self;
  content.onLayout = ^{ [me layoutContent]; };
  [root addSubview:content];
  self.content = content;
  QCard *line = [[QCard alloc] initWithFrame:NSMakeRect(216, 0, 1, h)];
  line.fill = QC(0xEAECF0);
  line.border = nil;
  line.radius = 0;
  line.autoresizingMask = NSViewHeightSizable;
  [root addSubview:line];
  // the page: a scroll view with a document and, in it, a column of fixed width
  self.scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, w - 216, h)];
  self.scroll.hasVerticalScroller = YES;
  self.scroll.drawsBackground = YES;
  self.scroll.backgroundColor = QC(0xF9FAFB);
  self.scroll.borderType = NSNoBorder;
  self.doc = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, w - 216, h)];
  self.doc.autoresizingMask = NSViewWidthSizable;
  self.scroll.documentView = self.doc;
  self.col = [[QFlip alloc] initWithFrame:NSMakeRect(0, 24, QW, 100)];
  self.col.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin;
  [self.doc addSubview:self.col];
  [content addSubview:self.scroll];
  // the bar at the bottom: a line of text and up to two buttons
  QCard *bar = [[QCard alloc] initWithFrame:NSMakeRect(0, 0, w - 216, 64)];
  bar.radius = 0;
  bar.border = nil;
  bar.fill = [NSColor whiteColor];
  bar.hidden = YES;
  [content addSubview:bar];
  self.bar = bar;
  self.barText = [NSTextField labelWithString:@""];
  self.barText.font = QF(13, NO);
  self.barText.textColor = QC(0x475467);
  self.barText.lineBreakMode = NSLineBreakByTruncatingTail;
  [bar addSubview:self.barText];
  self.b1 = QBtn(bar, @"OK", 0, self, @selector(mainPressed:), 0, 0);
  self.b2 = QBtn(bar, @"Stop", 1, self, @selector(secondPressed:), 0, 0);
  [self.win center];
  [self.win makeKeyAndOrderFront:nil];
  [NSApp activateIgnoringOtherApps:YES];
}

- (void)mainPressed:(id)s {
  if ([self.curPage isEqualToString:@"updates"]) [self updMain];
  else if ([self.curPage isEqualToString:@"checking"]) { if (self.checkFailed) [self show:@"overview"]; }
}
- (void)secondPressed:(id)s {
  if ([self.curPage isEqualToString:@"updates"]) [self updSecond];
  else if ([self.curPage isEqualToString:@"checking"]) {
    if (self.checkFailed || self.checkEnded) { [self show:@"overview"]; return; }
    if (self.checkRunning && !self.checkStopping) { self.checkStopping = YES; [self writeRun:@"stop" text:@""]; [self rebuild]; }
  }
}

- (void)hideBar { [self setBarText:@"" main:@"" mainOn:NO second:@"" secondOn:NO visible:NO]; }

// The bar under the page: its text, its main button (right) and second button (left of it).
- (void)setBarText:(NSString *)text main:(NSString *)t1 mainOn:(BOOL)on1 second:(NSString *)t2 secondOn:(BOOL)on2 visible:(BOOL)vis {
  self.bar.hidden = !vis;
  self.barText.stringValue = text ?: @"";
  self.b1.hidden = !t1.length;
  self.b2.hidden = !t2.length;
  if (t1.length) { self.b1.title = t1; self.b1.enabled = on1; }
  if (t2.length) { self.b2.title = t2; self.b2.enabled = on2; }
  [self layoutContent];
}

- (void)layoutContent {
  NSRect b = self.content.bounds;
  CGFloat bh = self.bar.hidden ? 0 : 64;
  self.bar.frame = NSMakeRect(0, 0, b.size.width, 64);
  self.scroll.frame = NSMakeRect(0, bh, b.size.width, b.size.height - bh);
  CGFloat x = b.size.width - 24;
  for (QButton *btn in @[self.b1, self.b2]) {
    if (btn.hidden) continue;
    CGFloat w = ceil([btn.title sizeWithAttributes:@{NSFontAttributeName: QF(13, YES)}].width) + 30;
    w = MAX(w, 78);
    btn.frame = NSMakeRect(x - w, 16, w, 32);
    x -= w + 10;
  }
  self.barText.frame = NSMakeRect(24, 22, MAX(100, x - 24), 20);
  [self.bar.superview addSubview:self.bar positioned:NSWindowAbove relativeTo:nil];
}

// ------------------------------------------------------------------ pages
- (void)show:(NSString *)page {
  if ([self isBusy]) return;
  if ([page isEqualToString:@"updates"]) { [self goUpdates]; return; }
  if (self.updActive) [self cancelUpdates];
  [self newModelPage];
  self.curPage = page;
  [self rebuild];
}

- (void)newModelPage { [self loadModel]; }

// Draws the page now showing from its state.
- (void)rebuild {
  CGFloat keep = 0;
  BOOL same = [_lastBuilt isEqualToString:self.curPage];
  if (same) keep = self.scroll.contentView.bounds.origin.y;
  for (NSView *v in [self.col.subviews copy]) [v removeFromSuperview];
  self.col.frame = NSMakeRect(self.col.frame.origin.x, 24, QW, 100);
  [self hideBar];
  NSString *p = self.curPage;
  if ([p isEqualToString:@"overview"]) [self buildOverview];
  else if ([p isEqualToString:@"history"]) [self buildHistory];
  else if ([p isEqualToString:@"historydetail"]) [self buildHistoryDetail];
  else if ([p isEqualToString:@"settings"]) [self buildSettings];
  else if ([p isEqualToString:@"checking"]) [self buildChecking];
  else if ([p isEqualToString:@"updates"]) [self buildUpdates];
  _lastBuilt = p;
  [self layoutContent];
  [self updateRail];
  if (same && keep > 0) {
    CGFloat maxY = MAX(0, self.doc.frame.size.height - self.scroll.contentView.bounds.size.height);
    [self.scroll.contentView scrollToPoint:NSMakePoint(0, MIN(keep, maxY))];
    [self.scroll reflectScrolledClipView:self.scroll.contentView];
  } else if (!same) {
    [self.scroll.contentView scrollToPoint:NSMakePoint(0, 0)];
    [self.scroll reflectScrolledClipView:self.scroll.contentView];
  }
}

// A builder is done: the column is y tall.
- (void)endColumn:(CGFloat)y {
  CGFloat clipH = self.scroll.contentView.bounds.size.height;
  CGFloat dw = self.scroll.contentView.bounds.size.width;
  self.col.frame = NSMakeRect(MAX(0, (dw - QW) / 2), 24, QW, y);
  self.doc.frame = NSMakeRect(0, 0, dw, MAX(y + 48, clipH));
}

// ------------------------------------------------------------------ the runs
- (void)writeRun:(NSString *)name text:(NSString *)t {
  if (!self.runDir.length) return;
  QWriteFile([self.runDir stringByAppendingPathComponent:name], t);
}

- (void)newRunDir {
  self.runN++;
  self.runDir = [self.workDir stringByAppendingFormat:@"/run-%d", self.runN];
  [[NSFileManager defaultManager] createDirectoryAtPath:self.runDir withIntermediateDirectories:YES attributes:nil error:nil];
  self.linesDone = 0;
}

- (void)spawnScript:(NSString *)script args:(NSArray *)args extraEnv:(NSDictionary *)extra {
  NSTask *t = [[NSTask alloc] init];
  t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"];
  t.arguments = [@[script] arrayByAddingObjectsFromArray:args];
  NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
  [env addEntriesFromDictionary:extra ?: @{}];
  t.environment = env;
  t.standardInput = [NSFileHandle fileHandleWithNullDevice];
  t.standardOutput = [NSFileHandle fileHandleWithNullDevice];
  t.standardError = [NSFileHandle fileHandleWithNullDevice];
  NSError *e = nil;
  if (![t launchAndReturnError:&e]) NSLog(@"could not start %@: %@", script, e);
  _lastTask = t;
}

- (void)startCheck:(BOOL)again thenUpdates:(BOOL)thenUpd {
  if ([self isBusy]) return;
  if (self.updActive) [self cancelUpdates];
  self.checkAgain = again;
  self.thenUpdates = thenUpd;
  [self newRunDir];
  self.groupStates = [NSMutableArray arrayWithObjects:@"pending", @"pending", @"pending", @"pending", @"pending", @"pending", nil];
  self.groupDetails = [NSMutableArray arrayWithObjects:@"", @"", @"", @"", @"", @"", nil];
  self.warns = [NSMutableArray array];
  self.groupIndex = -1;
  self.stepCount = 0;
  self.stepTotal = 14;
  self.checkEnded = NO;
  self.checkFailed = NO;
  self.checkStopping = NO;
  self.checkErr = @"";
  self.checkStarted = [[NSDate date] timeIntervalSince1970];
  NSDictionary *env = [[self envVal:@"QAC_QUICK"] length] ? @{@"QAC_QUICK": @"1"} : @{};
  [self spawnScript:[self.resDir stringByAppendingPathComponent:@"qac/mac/qac-check.sh"]
               args:@[self.resDir, self.runDir, self.dataDir, [NSString stringWithFormat:@"%d", self.myPid]] extraEnv:env];
  self.checkRunning = YES;
  self.gotoAt = 0;
  [self setClosable:NO];
  self.curPage = @"checking";
  [self rebuild];
}

- (void)finishCheckAfter {
  self.gotoAt = 0;
  [self setClosable:YES];
  [self loadModel];
  if (self.thenUpdates) { self.thenUpdates = NO; self.curPage = @"overview"; [self goUpdates]; return; }
  self.curPage = @"overview";
  [self rebuild];
}

- (void)goUpdates {
  if ([self isBusy]) return;
  if (![self checkFolders].count) { [self startCheck:NO thenUpdates:YES]; return; }
  if (self.updActive) [self cancelUpdates];
  [self newRunDir];
  [self loadModel];
  self.updActive = YES;
  self.updWorking = NO;
  self.updEnded = NO;
  self.updSaved = NO;
  self.updStopping = NO;
  self.updStarting = NO;
  self.closePending = NO;
  self.updDry = [[self envVal:@"QAC_UPDATE_DRY_RUN"] length] > 0;
  self.D = nil;
  self.programs = nil;
  self.tasks = [NSMutableArray array];
  self.checksState = [NSMutableDictionary dictionary];
  self.endInfo = nil;
  self.filter = @"suggested";
  self.query = @"";
  self.updScreen = @"checking";
  self.updNetOk = YES;
  NSMutableArray *args = [NSMutableArray arrayWithObjects:self.resDir, self.runDir, self.dataDir, [NSString stringWithFormat:@"%d", self.myPid], nil];
  if (self.updDry) [args addObject:@"--dry-run"];
  [self spawnScript:[self.resDir stringByAppendingPathComponent:@"qac/mac/qac-update.sh"] args:args extraEnv:@{}];
  self.curPage = @"updates";
  [self rebuild];
}

// Leaves the update page before the work started: what was gathered is dropped.
- (void)cancelUpdates {
  self.updActive = NO;
  self.closePending = NO;
  if (!self.runDir.length) return;
  NSString *p = QReadFile([self.runDir stringByAppendingPathComponent:@"wrapper.pid"]);
  int pid = [p intValue];
  if (pid > 1) kill(pid, SIGTERM);
}

// The updates are over and the log is saved: the Mac is checked again (to show what changed),
// unless the update step failed or stopped early.
- (void)finishClose {
  self.closePending = NO;
  self.updActive = NO;
  BOOL again = [self.endInfo[@"again"] boolValue];
  self.updWorking = NO;
  self.updEnded = NO;
  [self setClosable:YES];
  if (again) [self startCheck:YES thenUpdates:NO];
  else { [self loadModel]; self.curPage = @"overview"; [self rebuild]; }
}

// ------------------------------------------------------------------ progress of a run
- (void)onRunLine:(NSString *)line {
  NSDictionary *m = QParseJSON(line);
  if (![m isKindOfClass:[NSDictionary class]]) return;
  NSString *t = QStr(m[@"t"]);
  if ([self.curPage isEqualToString:@"checking"]) {
    [self checkLine:m];
    if ([t isEqualToString:@"end"]) {
      self.checkRunning = NO;
      if ([m[@"stopped"] boolValue]) { [self setClosable:YES]; [self loadModel]; self.curPage = @"overview"; [self rebuild]; return; }
      if (!QStr(m[@"error"]).length && self.checkEnded) {
        self.gotoAt = [[NSDate date] timeIntervalSince1970] + 1.2;   // "All done" for a moment
      } else {
        [self setClosable:YES];
        self.checkFailed = YES;
        [self rebuild];
      }
    }
  } else if ([self.curPage isEqualToString:@"updates"]) {
    if ([t isEqualToString:@"choices"]) {
      id c = QParseJSON(QReadFile([self.runDir stringByAppendingPathComponent:@"choices.json"]));
      if ([c isKindOfClass:[NSDictionary class]]) [self updLoad:c];
      return;
    }
    if ([t isEqualToString:@"tasks"]) { self.updWorking = YES; [self setClosable:NO]; }
    else if ([t isEqualToString:@"end"]) {
      self.updEnded = YES;
      self.updSaved = [m[@"saved"] boolValue];
      [self setClosable:YES];
    }
    [self updLine:m raw:line];
    [self updateRail];
  }
}

- (void)readProgress {
  if (!self.runDir.length) return;
  NSString *txt = QReadFile([self.runDir stringByAppendingPathComponent:@"progress.jsonl"]);
  if (!txt) return;
  NSArray *parts = [txt componentsSeparatedByString:@"\n"];
  // the last piece may be half written; it is read next time
  for (NSInteger i = self.linesDone; i < (NSInteger)parts.count - 1; i++) {
    self.linesDone = i + 1;
    if ([parts[i] length]) [self onRunLine:parts[i]];
  }
}

- (void)tick {
  [self readProgress];
  double now = [[NSDate date] timeIntervalSince1970];
  if (self.gotoAt > 0 && now >= self.gotoAt) [self finishCheckAfter];
  if (self.closePending && now - self.closeSince >= 1.0) [self finishClose];
  if (now >= _nextSecond) { _nextSecond = now + 1; [self updSecondTick]; }
  if (self.controlDir.length) [self runControl];
}

// ------------------------------------------------------------------ settings and the report
- (void)doSaveSettings {
  BOOL rem = self.remSwitch.on;
  int day = (int)self.dayPop.indexOfSelectedItem + 1;
  if (day < 1 || day > 28) day = 1;
  [[NSFileManager defaultManager] createDirectoryAtPath:self.dataDir withIntermediateDirectories:YES attributes:nil error:nil];
  NSString *json = [QJSON(@{@"reminder": @(rem), @"reminderDay": @(day)}) stringByAppendingString:@"\n"];
  NSString *msg;
  BOOL ok = QWriteFile([self.dataDir stringByAppendingPathComponent:@"settings.json"], json);
  if (ok) {
    NSTask *t = [[NSTask alloc] init];
    t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"];
    NSString *appPath = [[NSBundle mainBundle] bundlePath];
    t.arguments = rem ? @[[self.resDir stringByAppendingPathComponent:@"qac/mac/reminder.sh"], @"on", appPath, [NSString stringWithFormat:@"%d", day]]
                      : @[[self.resDir stringByAppendingPathComponent:@"qac/mac/reminder.sh"], @"off"];
    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    NSString *ag = [self envVal:@"QAC_AGENTS_DIR"];
    if (ag.length) env[@"QAC_AGENTS_DIR"] = ag;
    t.environment = env;
    t.standardOutput = [NSFileHandle fileHandleWithNullDevice];
    t.standardError = [NSFileHandle fileHandleWithNullDevice];
    NSError *e = nil;
    if ([t launchAndReturnError:&e]) { [t waitUntilExit]; ok = t.terminationStatus == 0; } else ok = NO;
  }
  if (ok) msg = rem ? [NSString stringWithFormat:@"Saved. You will be reminded on day %d of each month.", day] : @"Saved. The reminder is off.";
  else msg = @"The change could not be saved. Please try again.";
  self.saveNote = msg;
  self.settingsNote.stringValue = msg;
  self.settingsNote.textColor = ok ? QC(0x067647) : QC(0xB42318);
}

// Settings > Uninstall: the uninstaller the installer keeps in the data folder (it asks itself
// whether to keep the past checks, quits this app and removes it).
- (void)uninstallPressed:(id)s {
  NSString *script = [self.dataDir stringByAppendingPathComponent:@"uninstall-qac-mac.sh"];
  if (!QExists(script)) return;
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = @"Uninstall QAC Mac Updater?";
  a.informativeText = @"This removes the app and its monthly reminder from this Mac. You are asked next whether to keep your past checks.";
  [a addButtonWithTitle:@"Uninstall"];
  [a addButtonWithTitle:@"Cancel"];
  [a beginSheetModalForWindow:self.win completionHandler:^(NSModalResponse r) {
    if (r != NSAlertFirstButtonReturn) return;
    NSMutableArray *args = [NSMutableArray array];
    for (NSString *x in [[self envVal:@"QAC_UNINSTALL_ARGS"] componentsSeparatedByString:@" "]) if (x.length) [args addObject:x];
    NSMutableDictionary *env = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"QAC_APPS_DIR", @"QAC_AGENTS_DIR", @"QAC_DATA_DIR"]) if ([[self envVal:k] length]) env[k] = [self envVal:k];
    [self spawnScript:script args:args extraEnv:env];
    // The uninstaller removes this app, so this app closes now (it asks its own questions).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
  }];
}

- (void)saveReportNow {
  NSString *html = [self reportHTML];
  if (!html.length) {
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = @"There is no report to save yet";
    a.informativeText = @"Check your Mac first. The report shows what the check found.";
    [a addButtonWithTitle:@"OK"];
    [a beginSheetModalForWindow:self.win completionHandler:nil];
    return;
  }
  NSString *testTo = [self envVal:@"QAC_TEST_SAVE_TO"];
  if (testTo.length) { QWriteFile(testTo, html); return; }
  NSDateFormatter *f = [[NSDateFormatter alloc] init];
  f.dateFormat = @"yyyy-MM-dd";
  NSSavePanel *panel = [NSSavePanel savePanel];
  panel.nameFieldStringValue = [NSString stringWithFormat:@"Computer check-up %@.html", [f stringFromDate:[NSDate date]]];
  panel.directoryURL = [NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"] isDirectory:YES];
  panel.allowedFileTypes = @[@"html"];
  panel.canCreateDirectories = YES;
  [panel beginSheetModalForWindow:self.win completionHandler:^(NSModalResponse r) {
    if (r != NSModalResponseOK || !panel.URL) return;
    if (![html writeToURL:panel.URL atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
      NSAlert *a = [[NSAlert alloc] init];
      a.messageText = @"The report could not be saved there";
      a.informativeText = @"Please try another folder.";
      [a addButtonWithTitle:@"OK"];
      [a beginSheetModalForWindow:self.win completionHandler:nil];
    }
  }];
}

// ------------------------------------------------------------------ the monthly reminder
- (BOOL)remindNotice {
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = @"Time for your monthly computer check-up";
  a.informativeText = @"A check takes a few minutes, and nothing on your Mac is changed.";
  [a addButtonWithTitle:@"Check now"];
  [a addButtonWithTitle:@"Not now"];
  [NSApp activateIgnoringOtherApps:YES];
  return [a runModal] == NSAlertFirstButtonReturn;
}

// ------------------------------------------------------------------ test control
- (void)logControl:(NSString *)t {
  NSString *p = [self.controlDir stringByAppendingPathComponent:@"log.txt"];
  NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:p];
  if (!h) { QWriteFile(p, [t stringByAppendingString:@"\n"]); return; }
  [h seekToEndOfFile];
  [h writeData:[[t stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
  [h closeFile];
}

// One command a line in controlDir/cmd.txt (only when QAC_TEST_CONTROL is set):
//   goto overview|history|settings|updates|check|checkagain   open a page, start a check
//   main | second                  press the bar's buttons      yes   answer a question "Start" / "OK"
//   action NAME|update|remove|keep|ignore    choose for one program    sys macos|store on|off
//   filter suggested|updates|all    search TEXT    savereport    savesettings DAY on|off
//   state   write state.txt (with the window number a picture is taken of from outside)    quit
- (void)runControl {
  NSString *cmdPath = [self.controlDir stringByAppendingPathComponent:@"cmd.txt"];
  NSString *t = QReadFile(cmdPath);
  if (!t) return;
  [[NSFileManager defaultManager] removeItemAtPath:cmdPath error:nil];
  for (NSString *s in [t componentsSeparatedByString:@"\n"]) {
    if (!s.length) continue;
    [self logControl:[@"> " stringByAppendingString:s]];
    if ([s hasPrefix:@"goto "]) {
      NSString *n = [s substringFromIndex:5];
      if ([n isEqualToString:@"updates"]) [self goUpdates];
      else if ([n isEqualToString:@"check"]) [self startCheck:NO thenUpdates:NO];
      else if ([n isEqualToString:@"checkagain"]) [self startCheck:YES thenUpdates:NO];
      else [self show:n];
    } else if ([s isEqualToString:@"main"]) [self mainPressed:nil];
    else if ([s isEqualToString:@"second"]) [self secondPressed:nil];
    else if ([s isEqualToString:@"yes"]) [self testConfirmYes];
    else if ([s hasPrefix:@"action "]) {
      NSArray *p = [[s substringFromIndex:7] componentsSeparatedByString:@"|"];
      if (p.count == 2) [self testSetAction:p[0] action:p[1]];
    } else if ([s hasPrefix:@"sys "]) {
      NSArray *p = [[s substringFromIndex:4] componentsSeparatedByString:@" "];
      if (p.count == 2 && self.sysOn) { self.sysOn[p[0]] = @([p[1] isEqualToString:@"on"]); [self rebuild]; }
    } else if ([s hasPrefix:@"filter "]) { self.filter = [s substringFromIndex:7]; [self rebuild]; }
    else if ([s hasPrefix:@"search "]) { self.query = [[s substringFromIndex:7] lowercaseString]; [self rebuild]; }
    else if ([s hasPrefix:@"scroll "]) { [self.scroll.contentView scrollToPoint:NSMakePoint(0, [[s substringFromIndex:7] doubleValue])]; [self.scroll reflectScrolledClipView:self.scroll.contentView]; }
    else if ([s hasPrefix:@"detail "]) [self testHistDetail:[[s substringFromIndex:7] integerValue]];
    else if ([s hasPrefix:@"line "]) { [self onRunLine:[s substringFromIndex:5]]; }
    else if ([s hasPrefix:@"skip "]) {
      NSArray *p = [[s substringFromIndex:5] componentsSeparatedByString:@" "];
      NSMenuItem *it = [[NSMenuItem alloc] init];
      it.tag = [p[0] integerValue] * 2 + (p.count > 1 && [p[1] isEqualToString:@"ignore"] ? 1 : 0);
      [self skipMenu:it];
    } else if ([s hasPrefix:@"quitit "]) { NSButton *b = [[NSButton alloc] init]; b.tag = [[s substringFromIndex:7] integerValue]; [self quitClicked:b]; }
    else if ([s isEqualToString:@"uninstall"]) [self uninstallPressed:nil];
    else if ([s isEqualToString:@"savereport"]) [self saveReportNow];
    else if ([s hasPrefix:@"savesettings "]) {
      NSArray *p = [[s substringFromIndex:13] componentsSeparatedByString:@" "];
      if (p.count == 2 && self.remSwitch) {
        self.remSwitch.on = [p[1] isEqualToString:@"on"];
        [self.dayPop selectItemAtIndex:MAX(1, MIN(28, [p[0] intValue])) - 1];
        [self doSaveSettings];
      }
    } else if ([s isEqualToString:@"state"]) {
      NSMutableString *o = [NSMutableString string];
      [o appendFormat:@"win=%ld\npage=%@\nbusy=%d\ncheck=%d\nupd=%d working=%d ended=%d saved=%d dry=%d\nscreen=%@\nrun=%@\n",
        (long)self.win.windowNumber, self.curPage, [self isBusy], self.checkRunning, self.updActive, self.updWorking, self.updEnded, self.updSaved, self.updDry, self.updScreen ?: @"", self.runDir ?: @""];
      [o appendFormat:@"score=%@\nprograms=%lu tasks=%lu\nbar=%@ | %@ | %@\n", QStr(self.model[@"score"]), (unsigned long)self.programs.count, (unsigned long)self.tasks.count,
        self.barText.stringValue, self.b1.hidden ? @"-" : self.b1.title, self.b2.hidden ? @"-" : self.b2.title];
      for (NSDictionary *k in self.tasks) [o appendFormat:@"task %@ [%@] %@\n", k[@"title"], k[@"state"], k[@"detail"] ?: @""];
      for (NSDictionary *p in self.programs) [o appendFormat:@"program %@ action=%@\n", p[@"name"], p[@"action"]];
      QWriteFile([self.controlDir stringByAppendingPathComponent:@"state.txt"], o);
    } else if ([s isEqualToString:@"quit"]) { _forceQuit = YES; [NSApp terminate:nil]; }
  }
}

// ------------------------------------------------------------------ the app
- (void)cleanUp {
  if (self.updActive || self.checkRunning) {
    NSArray *dirs = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.workDir error:nil];
    for (NSString *d in dirs) {
      int pid = [QReadFile([NSString stringWithFormat:@"%@/%@/wrapper.pid", self.workDir, d]) intValue];
      if (pid > 1) kill(pid, SIGTERM);
    }
    [NSThread sleepForTimeInterval:0.6];
  }
  [[NSFileManager defaultManager] removeItemAtPath:self.workDir error:nil];
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
  if ([self isBusy] && !_forceQuit) {
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = self.updWorking ? @"Updates are still running" : @"The check is still running";
    a.informativeText = self.updWorking ? @"Please wait until they finish, or choose Stop after this one. Closing now could leave a program half-updated."
                                        : @"Please wait until it finishes, or choose Stop.";
    [a addButtonWithTitle:@"OK"];
    [a beginSheetModalForWindow:self.win completionHandler:nil];
    return NSTerminateCancel;
  }
  [self.timer invalidate];
  [self cleanUp];
  return NSTerminateNow;
}

- (BOOL)windowShouldClose:(id)sender {
  if ([self isBusy]) { [self applicationShouldTerminate:NSApp]; return NO; }
  return YES;
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a { return YES; }

- (void)applicationDidFinishLaunching:(NSNotification *)n {
  self.myPid = [[NSProcessInfo processInfo] processIdentifier];
  self.resDir = [[NSBundle mainBundle] resourcePath];
  self.envText = QReadFile([self.resDir stringByAppendingPathComponent:@"qac-env.txt"]) ?: @"";
  NSString *d = [self envVal:@"QAC_DATA_DIR"];
  self.dataDir = d.length ? d : [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/QAC Mac Updater"];
  // leftover work folders of an app that was ended roughly
  NSString *tmp = NSTemporaryDirectory();
  for (NSString *x in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:tmp error:nil]) {
    if (![x hasPrefix:@"qac-mac-"]) continue;
    int pid = [[x substringFromIndex:8] intValue];
    if (pid > 1 && kill(pid, 0) != 0) [[NSFileManager defaultManager] removeItemAtPath:[tmp stringByAppendingPathComponent:x] error:nil];
  }
  self.workDir = [tmp stringByAppendingPathComponent:[NSString stringWithFormat:@"qac-mac-%d", self.myPid]];
  [[NSFileManager defaultManager] createDirectoryAtPath:self.workDir withIntermediateDirectories:YES attributes:nil error:nil];
  NSString *ctl = [self envVal:@"QAC_TEST_CONTROL"];
  self.controlDir = ctl;
  self.curPage = @"overview";
  self.filter = @"suggested";
  self.query = @"";
  BOOL remind = [[[NSProcessInfo processInfo] arguments] containsObject:@"--reminder"];
  if (remind) {
    if ([self daysSinceCheck] < 25) { [NSApp terminate:nil]; return; }
    if (![self remindNotice]) { [NSApp terminate:nil]; return; }
  }
  [self makeMenus];
  [self makeWindow];
  [self loadModel];
  if (remind) [self startCheck:NO thenUpdates:NO];
  else { self.curPage = @"overview"; [self rebuild]; }
  self.timer = [NSTimer timerWithTimeInterval:0.2 target:self selector:@selector(tick) userInfo:nil repeats:YES];
  [[NSRunLoop currentRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
}

@end

int main(int argc, const char *argv[]) {
  @autoreleasepool {
    NSApplication *app = [NSApplication sharedApplication];
    [app setActivationPolicy:NSApplicationActivationPolicyRegular];
    QApp *d = [[QApp alloc] init];
    app.delegate = d;
    [app run];
  }
  return 0;
}
