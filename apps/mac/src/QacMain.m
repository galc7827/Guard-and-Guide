// QAC Mac Guardian: the window, the navigation rail and the runs of the check and the updates.
//
// One window: a rail on the left (Overview, Updates, History, Settings, and under "Training" Scam
// safety, Password strength, Learn about AI) and the page beside it.
// Everything is drawn natively. A check (qac-check.sh) and the updates (qac-update.sh, which runs
// update-mac.sh) have no window of their own: this window shows their progress, and
// talks to them through files in a folder of the run.
//
// Data: ~/Library/Application Support/QAC Mac Guardian (checks/<stamp>/scan.json, update.json,
// settings.json). Started with --reminder (by the reminder LaunchAgent) it shows a small notice
// instead, and only when the last check is old. Test settings, from the environment or from
// Contents/Resources/qac-env.txt (NAME=value lines): QAC_DATA_DIR, QAC_AGENTS_DIR, QAC_QUICK,
// QAC_UPDATE_DRY_RUN, QAC_TEST_SAVE_TO (a file the report is saved to, no panel) and
// QAC_TEST_CONTROL (a folder whose cmd.txt drives the window; see runControl).
#import "Qac.h"
#include <signal.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const kName = @"QAC Mac Guardian";
static NSString *const kVersion = QAC_VERSION;
CGFloat QW = kQColMax, kQRailW = kQRailWide;

// The page column for a window WIDTH wide whose sidebar is RAIL wide: as wide as the room beside
// the sidebar allows (with margins and the scroll bar's room), from kQColMin to kQColMax, in
// steps of 10 so that a small change of size does not draw the page again.
static CGFloat ColumnFor(CGFloat width, CGFloat rail) {
  CGFloat sbw = [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
  return MAX(kQColMin, MIN(kQColMax, floor((width - rail - sbw - 2 * 20) / 10) * 10));
}

@implementation QApp {
  NSTask *_lastTask;
  NSTask *_runTask;      // the script of the check or the updates now running (qac-check.sh, qac-update.sh)
  double _nextSecond;
  NSString *_lastBuilt, *_lastKey;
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
// "Need a hand?": who to ask, when the installer or Settings left a valid "QAC helper.json" in the
// data folder (QHelperFrom checks it); otherwise nil and the card is not shown.
- (NSDictionary *)helperInfo {
  NSString *p = [self.dataDir stringByAppendingPathComponent:@"QAC helper.json"];
  NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:nil];
  if (!a || ![a.fileType isEqualToString:NSFileTypeRegular] || a.fileSize > 4096) return nil;
  return QHelperFrom(QReadFile(p));
}

// TEXT as a JSON string ("...", escaped by NSJSONSerialization; macOS 10.12 cannot write a bare
// string, so it writes a list of one and the brackets are taken off).
static NSString *JSONString(NSString *t) {
  NSData *d = [NSJSONSerialization dataWithJSONObject:@[t ?: @""] options:0 error:nil];
  NSString *s = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
  return s.length >= 4 ? [s substringWithRange:NSMakeRange(1, s.length - 2)] : nil;
}

// Settings > "Who to ask for help": NAME and CONTACT (already cleaned, QHelperText) become the
// helper file {"name":"...","contact":"..."}; with NAME nil the file is removed. The file is
// written to a temporary file in the data folder, for this user only (600), and then renamed into
// place, so it is never half written. A link, or anything but a plain file, in its place is
// refused and left alone. YES when the file now reads back (helperInfo) as what was asked.
- (BOOL)writeHelperName:(NSString *)name contact:(NSString *)contact {
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *p = [self.dataDir stringByAppendingPathComponent:@"QAC helper.json"];
  NSDictionary *a = [fm attributesOfItemAtPath:p error:nil];
  if (a && ![a.fileType isEqualToString:NSFileTypeRegular]) return NO;
  if (!name) return (!a || [fm removeItemAtPath:p error:nil]) && ![self helperInfo];
  NSString *jn = JSONString(name), *jc = JSONString(contact);
  if (!jn || !jc) return NO;
  NSData *d = [[NSString stringWithFormat:@"{\"name\":%@,\"contact\":%@}", jn, jc] dataUsingEncoding:NSUTF8StringEncoding];
  if (!d || ![fm createDirectoryAtPath:self.dataDir withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
  NSString *tmp = [self.dataDir stringByAppendingPathComponent:[NSString stringWithFormat:@".helper.%d", (int)getpid()]];
  unlink(tmp.fileSystemRepresentation);
  int fd = open(tmp.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
  if (fd < 0) return NO;
  BOOL ok = fchmod(fd, 0600) == 0 && write(fd, d.bytes, d.length) == (ssize_t)d.length && fsync(fd) == 0;
  if (close(fd) != 0) ok = NO;
  if (ok) ok = rename(tmp.fileSystemRepresentation, p.fileSystemRepresentation) == 0;
  if (!ok) { unlink(tmp.fileSystemRepresentation); return NO; }
  NSDictionary *h = [self helperInfo];
  return [h[@"name"] isEqualToString:name] && [h[@"contact"] isEqualToString:contact];
}

// The sidebar: a soft grey from the top of the window (under its buttons) to the bottom, the QAC
// badge, the pages, and at the foot who to ask.
- (void)makeRail:(CGFloat)h {
  // In a narrow window a rail of icons (each page's name in its tooltip); in a short one the list
  // is tighter, so that "Need a hand?" and the version line keep their room (docs/DESIGN.md
  // "Small screens").
  BOOL narrow = kQRailW < kQRailWide, tight = self.railTight;
  QRail *rail = [[QRail alloc] initWithFrame:NSMakeRect(0, 0, kQRailW, h)];
  rail.autoresizingMask = NSViewHeightSizable;
  __weak QApp *me = self;
  rail.onLayout = ^{ [me layoutHelpCard]; };
  self.railView = rail;
  // the badge and the app's name, under the window's buttons
  CGFloat fs = narrow ? 18 : 22;
  NSSize bs = [QBadge sizeFor:fs];
  QBadge *badge = [[QBadge alloc] initWithFrame:NSMakeRect(narrow ? floor((kQRailW - bs.width) / 2) : 20, 54, bs.width, bs.height)];
  badge.fontSize = fs;
  [rail addSubview:badge];
  CGFloat y = 54 + bs.height + (tight ? 14 : 24);
  if (!narrow) {
  // the name, and under it the tagline in two short lines
  CGFloat tx = 20 + bs.width + 10, tw = kQRailW - tx - 10;
  NSTextField *n = QLine(rail, @"Mac Guardian", QF(15, YES), QC(kQInk), tx, 48, tw, NSTextAlignmentLeft);
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.lineSpacing = 1;
  NSTextField *tag = [NSTextField wrappingLabelWithString:@""];
  tag.attributedStringValue = [[NSAttributedString alloc] initWithString:@"Keeps this Mac safer by keeping it up to date" attributes:@{NSFontAttributeName: QF(12, NO), NSForegroundColorAttributeName: QC(0x667085), NSParagraphStyleAttributeName: ps}];
  tag.selectable = NO;
  tag.frame = NSMakeRect(tx, NSMaxY(n.frame) + 1, tw, ceil([tag.cell cellSizeForBounds:NSMakeRect(0, 0, tw, 1000)].height));
  [rail addSubview:tag];
  // (clear space under the name and tagline before the first page; a little less in a short window,
  // so that the list and "Need a hand?" still fit there)
  y = MAX(54 + bs.height, NSMaxY(tag.frame)) + (tight ? 20 : 42);
  }
  CGFloat bh = tight ? 36 : 44;
  self.railTraining = nil;
  self.navButtons = [NSMutableDictionary dictionary];
  // The pages that keep the Mac up to date; under the small label "TRAINING", the lessons.
  NSArray *items = @[@[@"home", @"Home"], @[@"overview", @"Last report"], @[@"updates", @"Updates"], @[@"history", @"History"], @[@"settings", @"Settings"],
                     @[@"-", @"Training"], @[@"lessons", @"Scam safety"], @[@"passwords", @"Password strength"], @[@"ai", @"Learn about AI"]];
  for (NSArray *it in items) {
    if ([it[0] isEqualToString:@"-"]) {
      if (narrow) { y += tight ? 8 : 14; continue; }   // the rail: a gap instead of the label
      // a plain label, like "Need a hand?": it cannot be clicked or reached with the keyboard
      NSMutableAttributedString *cap = [[NSMutableAttributedString alloc] initWithString:[it[1] uppercaseString]
        attributes:@{NSFontAttributeName: QF(12, YES), NSForegroundColorAttributeName: QC(0x667085), NSKernAttributeName: @(0.7)}];
      NSTextField *tl = [NSTextField labelWithAttributedString:cap];
      tl.frame = NSMakeRect(30, y + (tight ? 10 : 18), kQRailW - 60, 16);
      [rail addSubview:tl];
      self.railTraining = tl;
      y = NSMaxY(tl.frame) + (tight ? 4 : 6);
      continue;
    }
    QNav *b = [[QNav alloc] initWithFrame:narrow ? NSMakeRect(floor((kQRailW - 48) / 2), y, 48, bh) : NSMakeRect(16, y, kQRailW - 32, bh)];
    b.title = it[1];
    if (narrow) b.toolTip = it[1];
    b.identifier = it[0];
    b.target = self;
    b.action = @selector(navClicked:);
    [rail addSubview:b];
    self.navButtons[it[0]] = b;
    y += bh + (tight ? 2 : 4);
  }
  self.railBusy = [NSTextField wrappingLabelWithString:@""];
  self.railBusy.font = QF(13, NO);
  self.railBusy.textColor = QC(0x667085);
  self.railBusy.selectable = NO;
  self.railBusy.frame = NSMakeRect(22, y + 10, kQRailW - 44, 70);
  self.railBusy.hidden = narrow;   // (no room for its words: the pages' buttons are greyed)
  [rail addSubview:self.railBusy];
  // at the foot: the version (the number alone in the rail), and above it who to ask
  NSTextField *v = narrow ? QLine(rail, QAC_VERSION, QF(11, NO), QC(0x667085), 4, h - 24 - 16, kQRailW - 8, NSTextAlignmentCenter)
                          : QLine(rail, @"Version " QAC_VERSION, QF(12, NO), QC(0x667085), 22, h - 24 - 16, kQRailW - 44, NSTextAlignmentLeft);
  v.autoresizingMask = NSViewMinYMargin;
  self.railVersion = v;
  [self placeHelpCard];
}

// "Need a hand?": easy to read before small. The phone or email on one line, its letters made just
// small enough (14 down to 12 points); else an address on two lines, broken only after its "@"
// (never inside the domain), at 12 points or more; only then smaller: one line down to 10, then
// two lines down to 9 (past that the domain wraps where it must). w: the room for the words.
static CGFloat QContactW(NSString *s, CGFloat fs) { return ceil([s sizeWithAttributes:@{NSFontAttributeName: QF(fs, NO)}].width); }
static NSString *QHelpContactFit(NSString *contact, CGFloat w, CGFloat *size) {
  NSString *s = contact ?: @"";
  NSRange at = [s rangeOfString:@"@" options:NSBackwardsSearch];
  BOOL mail = at.location != NSNotFound && at.location > 0 && NSMaxRange(at) < s.length;
  NSString *a = mail ? [s substringToIndex:NSMaxRange(at)] : @"", *b = mail ? [s substringFromIndex:NSMaxRange(at)] : @"";
  NSString *two = [NSString stringWithFormat:@"%@\n%@", a, b];
  for (CGFloat fs = 14; fs >= 12; fs -= 0.5) if (QContactW(s, fs) <= w) { *size = fs; return s; }
  if (mail) for (CGFloat fs = 14; fs >= 12; fs -= 0.5) if (QContactW(a, fs) <= w && QContactW(b, fs) <= w) { *size = fs; return two; }
  for (CGFloat fs = 11.5; fs >= 10; fs -= 0.5) if (QContactW(s, fs) <= w) { *size = fs; return s; }
  if (!mail) { *size = 10; return s; }
  CGFloat fs = 11.5;
  while (fs > 9 && (QContactW(a, fs) > w || QContactW(b, fs) > w)) fs -= 0.5;
  *size = fs;
  return two;
}

// The "Need a hand?" card above the version, made again from the helper file (at the start, and at
// once when Settings saves or removes it): none when there is no valid file.
- (void)placeHelpCard {
  [self.helpCard removeFromSuperview];
  self.helpCard = nil;
  self.helpName = nil;
  self.helpContact = nil;
  NSDictionary *hp = [self helperInfo];
  if (hp && self.railView && self.railVersion && (kQRailW < kQRailWide || self.helpSmall)) { [self placeHelpSign:hp]; return; }
  if (hp && self.railView && self.railVersion) {
    QCard *card = [[QCard alloc] initWithFrame:NSMakeRect(16, 0, kQRailW - 32, 90)];
    card.fill = [NSColor whiteColor];
    card.border = QC(kQLine);
    card.radius = 14;
    NSMutableAttributedString *cap = [[NSMutableAttributedString alloc] initWithString:[@"Need a hand?" uppercaseString]
      attributes:@{NSFontAttributeName: QF(12, YES), NSForegroundColorAttributeName: QC(0x667085), NSKernAttributeName: @(0.7)}];
    NSTextField *c1 = [NSTextField labelWithAttributedString:cap];
    c1.frame = NSMakeRect(16, 14, card.frame.size.width - 32, 16);
    [card addSubview:c1];
    // plain text, never a link: labels that cannot be clicked or followed
    self.helpName = QText(card, hp[@"name"], QF(15, YES), QC(kQInk), 16, 36, card.frame.size.width - 32);
    // (a label keeps 2 points each side of its words)
    CGFloat cfs = 14;
    NSString *cs = QHelpContactFit(hp[@"contact"], card.frame.size.width - 32 - 6, &cfs);
    self.helpContact = QText(card, cs, QF(cfs, NO), QC(kQText3), 16, NSMaxY(self.helpName.frame) + 2, card.frame.size.width - 32);
    for (NSTextField *t in @[self.helpName, self.helpContact]) { t.selectable = NO; t.allowsEditingTextAttributes = NO; }
    CGFloat ch = NSMaxY(self.helpContact.frame) + 14;
    card.frame = NSMakeRect(16, self.railVersion.frame.origin.y - 24 - ch, kQRailW - 32, ch);
    [self.railView addSubview:card];
    self.helpCard = card;
    self.helpCardH = ch;
    [self layoutHelpCard];
  }
}

// "Need a hand?" as a small sign, its words in the tooltip (and read out by VoiceOver): in the rail
// of a narrow window, and in a window too short for the card.
- (void)placeHelpSign:(NSDictionary *)hp {
  QCard *card = [[QCard alloc] initWithFrame:NSMakeRect(0, 0, 44, 44)];
  card.fill = [NSColor whiteColor];
  card.border = QC(kQLine);
  card.radius = 12;
  NSTextField *q = QLine(card, @"?", QSignFont(20), QC(kQGreen), 0, 0, 44, NSTextAlignmentCenter);
  q.frame = NSMakeRect(0, floor((44 - q.frame.size.height) / 2), 44, q.frame.size.height);
  // (the same words as the card, kept for the state a test reads)
  self.helpName = QText(card, hp[@"name"], QF(15, YES), QC(kQInk), 0, 0, 44);
  self.helpContact = QText(card, hp[@"contact"], QF(14, NO), QC(kQText3), 0, 0, 44);
  self.helpName.hidden = self.helpContact.hidden = YES;
  NSString *tip = [NSString stringWithFormat:@"Need a hand? %@, %@", hp[@"name"], hp[@"contact"]];
  card.toolTip = tip;
  [card setAccessibilityElement:YES];
  [card setAccessibilityRole:NSAccessibilityStaticTextRole];
  [card setAccessibilityLabel:tip];
  [self.railView addSubview:card];
  self.helpCard = card;
  [self layoutHelpCard];
}

// The card sits above the version, but never over the pages' buttons: on a short window it moves
// up to just under them, and when there is no room at all (or the words "Checking your Mac..."
// need the place) it is not shown.
- (void)layoutHelpCard {
  QCard *card = self.helpCard;
  if (!card || !self.railVersion) return;
  CGFloat ch = card.frame.size.height, navBottom = 0;
  for (NSString *k in self.navButtons) navBottom = MAX(navBottom, NSMaxY([self.navButtons[k] frame]));
  // In the wide sidebar: the card when there is room for it, else the small sign.
  if (kQRailW >= kQRailWide && self.helpCardH > 0) {
    BOOL small = navBottom + 12 + self.helpCardH > self.railVersion.frame.origin.y - 8;
    if (small != self.helpSmall) { self.helpSmall = small; [self placeHelpCard]; return; }
  }
  CGFloat top = self.railVersion.frame.origin.y - (ch < 60 ? 12 : 24) - ch;
  BOOL room = top >= navBottom + 12;
  if (!room && navBottom + 12 + ch <= self.railVersion.frame.origin.y - 8) { top = navBottom + 12; room = YES; }
  [card setFrameOrigin:NSMakePoint(ch < 60 && kQRailW < kQRailWide ? floor((kQRailW - card.frame.size.width) / 2) : 16, top)];
  BOOL busyText = !self.railBusy.hidden && self.railBusy.stringValue.length > 0 && NSIntersectsRect(card.frame, self.railBusy.frame);
  card.hidden = !room || busyText;
}

- (void)navClicked:(QNav *)b {
  NSString *p = b.identifier;
  if ([self isBusy]) { [self updateRail]; return; }
  [self show:p];
}

- (void)updateRail {
  BOOL busy = [self isBusy];
  NSString *cur = [self.curPage isEqualToString:@"checking"] ? (self.thenUpdates && self.thenNav.length ? self.thenNav : @"overview") : [self.curPage isEqualToString:@"historydetail"] ? @"history" : self.curPage;
  for (NSString *k in self.navButtons) {
    QNav *b = self.navButtons[k];
    b.selected = [k isEqualToString:cur];
    b.enabled = !busy;
  }
  QSetText(self.railBusy, busy ? (self.checkRunning || [self.curPage isEqualToString:@"checking"] ? @"Checking your Mac. The other pages are available again when it finishes." : @"Updating. The other pages are available again when it finishes.") : @"", nil);
  [self layoutHelpCard];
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
  CGFloat w = MIN(1240, sf.size.width - 40), h = MIN(820, sf.size.height - 40);
  // The green sidebar runs up under the window's buttons: the content fills the whole window and
  // the title bar is see-through, with no title in it.
  self.win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, w, h)
                                         styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
                                           backing:NSBackingStoreBuffered defer:NO];
  self.win.title = kName;
  self.win.titleVisibility = NSWindowTitleHidden;
  self.win.titlebarAppearsTransparent = YES;
  self.win.releasedWhenClosed = NO;
  // Never brought back by macOS on the next start (with whatever page was showing).
  self.win.restorable = NO;
  // It can be made as small as 720 x 560 (half of a laptop's screen): the sidebar and the page fit
  // themselves to the room (fitWindow).
  self.win.contentMinSize = NSMakeSize(MIN(720, w), MIN(560, h));
  kQRailW = w < 960 ? kQRailNarrow : kQRailWide;
  self.railTight = h < 700;
  QW = ColumnFor(w, kQRailW);
  self.win.delegate = self;
  self.win.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
  self.win.backgroundColor = QC(kQPaper);
  NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
  root.wantsLayer = YES;   // every view has a layer, for the small animations
  self.win.contentView = root;
  QContent *content = [[QContent alloc] initWithFrame:NSMakeRect(kQRailW, 0, w - kQRailW, h)];
  content.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  __weak QApp *me = self;
  content.onLayout = ^{ [me layoutContent]; };
  [root addSubview:content];
  self.content = content;
  // the page: a scroll view with a document and, in it, a column of fixed width
  self.scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, w - kQRailW, h)];
  self.scroll.hasVerticalScroller = YES;
  self.scroll.hasHorizontalScroller = YES;
  self.scroll.autohidesScrollers = YES;
  self.scroll.drawsBackground = YES;
  self.scroll.backgroundColor = QC(kQPaper);
  self.scroll.borderType = NSNoBorder;
  self.scroll.automaticallyAdjustsContentInsets = NO;
  self.scroll.contentInsets = NSEdgeInsetsMake(0, 0, 0, 0);
  [self keepScrollBars];
  [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(scrollerStyleChanged:)
                                               name:NSPreferredScrollerStyleDidChangeNotification object:nil];
  // (layoutContent keeps the document at least as wide as the column, and the column in its middle)
  self.doc = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, w - kQRailW, h)];
  self.scroll.documentView = self.doc;
  self.col = [[QFlip alloc] initWithFrame:NSMakeRect(0, kQTop, QW, 100)];
  [self.doc addSubview:self.col];
  [content addSubview:self.scroll];
  // Work in progress follows itself, never against the person (followApply): their scrolling is
  // seen as it happens: the trackpad and the scroll bar (live scrolling), the wheel, and the keys
  // that scroll. The app's own scrolling is none of these.
  for (NSString *n in @[NSScrollViewWillStartLiveScrollNotification, NSScrollViewDidLiveScrollNotification, NSScrollViewDidEndLiveScrollNotification])
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(followLive:) name:n object:self.scroll];
  __weak QApp *fme = self;
  self.followMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskScrollWheel | NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
    [fme followSaw:e];
    return e;
  }];
  // the sidebar over the page (a scroll view may draw past its own edge, under a neighbour)
  [self makeRail:h];
  [root addSubview:self.railView positioned:NSWindowAbove relativeTo:nil];
  // the bar at the bottom: a line of text and up to two buttons
  QCard *bar = [[QCard alloc] initWithFrame:NSMakeRect(0, 0, w - kQRailW, kQBarH)];
  bar.radius = 0;
  bar.border = nil;
  bar.fill = [NSColor whiteColor];
  bar.hidden = YES;
  [content addSubview:bar];
  self.bar = bar;
  QCard *rule = [[QCard alloc] initWithFrame:NSMakeRect(0, 0, w - kQRailW, 1)];
  rule.radius = 0;
  rule.border = nil;
  rule.fill = QC(kQLine);
  rule.autoresizingMask = NSViewWidthSizable;
  [bar addSubview:rule];
  self.barText = [NSTextField labelWithString:@""];
  self.barText.font = QF(14, NO);
  self.barText.textColor = QC(kQText2);
  // (on two lines when the bar is narrow, rather than cut short)
  self.barText.cell.wraps = YES;
  self.barText.lineBreakMode = NSLineBreakByWordWrapping;
  self.barText.maximumNumberOfLines = 2;
  self.barText.cell.truncatesLastVisibleLine = YES;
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
  QSetText(self.barText, text, nil);
  self.b1.hidden = !t1.length;
  self.b2.hidden = !t2.length;
  if (t1.length) { self.b1.title = t1; self.b1.enabled = on1; }
  if (t2.length) { self.b2.title = t2; self.b2.enabled = on2; }
  [self layoutContent];
}

// Small screens (docs/DESIGN.md "Small screens"): after the window changes size, the sidebar is
// made again when it should now be the rail of icons (or no longer) or tighter, and the page is
// drawn again when its column should be a different width. While the window is being resized by
// hand the page waits (it scrolls sideways if it must) and is drawn when the resize ends.
- (void)fitWindow {
  if (!self.win || !self.railView) return;
  NSSize s = self.win.contentView.bounds.size;
  CGFloat rw = s.width < 960 ? kQRailNarrow : kQRailWide;
  BOOL tight = s.height < 700;
  if (rw != kQRailW || tight != self.railTight) {
    kQRailW = rw;
    self.railTight = tight;
    self.helpSmall = NO;
    self.helpCardH = 0;
    NSView *old = self.railView;
    [self makeRail:s.height];
    [old.superview replaceSubview:old with:self.railView];
    self.content.frame = NSMakeRect(kQRailW, 0, s.width - kQRailW, s.height);
    [self updateRail];
  }
  CGFloat col = ColumnFor(s.width, kQRailW);
  if (col != QW && !self.win.inLiveResize) {
    QW = col;
    if (self.curPage.length) [self rebuild];
  }
}
- (void)windowDidResize:(NSNotification *)n { [self fitWindow]; }
- (void)windowDidEndLiveResize:(NSNotification *)n { [self fitWindow]; }

- (void)layoutContent {
  NSRect b = self.content.bounds;
  CGFloat bh = self.bar.hidden ? 0 : kQBarH;
  self.bar.frame = NSMakeRect(0, 0, b.size.width, kQBarH);
  self.scroll.frame = NSMakeRect(0, bh, b.size.width, b.size.height - bh);
  CGFloat x = b.size.width - 32;
  for (QButton *btn in @[self.b1, self.b2]) {
    if (btn.hidden) continue;
    CGFloat w = QBtnWidth(btn.title);
    btn.frame = NSMakeRect(x - w, (kQBarH - kQBtnH) / 2, w, kQBtnH);
    x -= w + 12;
  }
  CGFloat tw = MAX(100, x - 44), th = MIN(40, ceil([self.barText.cell cellSizeForBounds:NSMakeRect(0, 0, tw, 1000)].height));
  self.barText.frame = NSMakeRect(32, floor((kQBarH - th) / 2), tw, th);
  [self.bar.superview addSubview:self.bar positioned:NSWindowAbove relativeTo:nil];
  [self placeColumn];
}

// The page's document is as tall as the column (and at least the space for it), and as wide as the
// space for it but never narrower than the column and its margins (it scrolls sideways instead of
// cutting off the right of the page); the column is in its middle. While the page is taller than
// the space, its scroll bar has its own room beside the page (see keepScrollBars).
- (void)placeColumn {
  CGFloat clipH = self.scroll.contentView.bounds.size.height;
  CGFloat dh = MAX(kQTop + self.col.frame.size.height + 48, clipH);
  NSSize cs = [NSScrollView contentSizeForFrameSize:self.scroll.frame.size horizontalScrollerClass:nil
                              verticalScrollerClass:(dh > clipH + 0.5 ? [NSScroller class] : nil)
                                         borderType:NSNoBorder controlSize:NSControlSizeRegular
                                      scrollerStyle:self.scroll.scrollerStyle];
  CGFloat dw = MAX(floor(cs.width), QW + 2 * 20);
  NSRect d = self.doc.frame;
  if (fabs(d.size.width - dw) > 0.5 || fabs(d.size.height - dh) > 0.5) self.doc.frame = NSMakeRect(0, 0, dw, dh);
  [self.col setFrameOrigin:NSMakePoint(MAX(20, floor((dw - QW) / 2)), kQTop)];
}

// macOS normally fades scroll bars away until the page is scrolled (System Preferences > General >
// Show scroll bars: "Automatically" or "When scrolling"). Here a page that needs a scroll bar
// always shows it: the classic style, which hides only when everything fits. macOS sets its own
// style again when that preference changes or a mouse is plugged in or out, so it is set back.
- (void)keepScrollBars {
  if (self.scroll.scrollerStyle != NSScrollerStyleLegacy) self.scroll.scrollerStyle = NSScrollerStyleLegacy;
}

- (void)scrollerStyleChanged:(NSNotification *)n {
  dispatch_async(dispatch_get_main_queue(), ^{
    [self keepScrollBars];
    [self layoutContent];
  });
}

// ------------------------------------------------------------------ pages
- (void)show:(NSString *)page {
  if ([self isBusy]) return;
  // Updates again while it is open: it stays as it is (the choices made are kept, no new search).
  // Once the run has ended, Updates again starts a fresh search (the end screens say to do that).
  if ([page isEqualToString:@"updates"] && self.updActive && !self.updEnded && [self.curPage isEqualToString:@"updates"]) { [self updateRail]; return; }
  if ([page isEqualToString:@"updates"]) { [self checkThenUpdates:@"updates"]; return; }
  if (self.updActive) [self cancelUpdates];
  if ([page isEqualToString:@"lessons"]) [self lessonsOpenHome];   // the list, from the sidebar or from Learn about AI
  [self newModelPage];
  self.curPage = page;
  [self rebuild];
}

// Another page: the report is made again only when the saved checks or the update log changed
// since it was made (it runs the engine over every saved check, which takes a while on an old Mac).
- (void)newModelPage {
  if (self.model && [[self modelSignature] isEqualToString:self.modelSig]) return;
  [self loadModel];
}

// Draws the page now showing from its state.
// While the saved checks are read and the report made, just after the app opens.
- (void)buildLoading {
  QCard *c = QMakeCard(self.col, 0, QW, 0xFFFFFF, kQLine);
  c.radius = 20;
  QShadow(c);
  QBadge *bd = [[QBadge alloc] initWithFrame:NSMakeRect(32, 32, [QBadge sizeFor:30].width, [QBadge sizeFor:30].height)];
  bd.fontSize = 30;
  bd.color = QC(kQGreen);
  [c addSubview:bd];
  CGFloat x0 = 32 + bd.frame.size.width + 28, w = QW - x0 - 32;
  NSTextField *h = QText(c, @"Getting your report ready", QSignFont(34), QC(kQInk), x0, 28, w);
  NSTextField *t = QText(c, @"This takes a moment.", QF(17, NO), QC(kQText2), x0, NSMaxY(h.frame) + 10, w);
  c.frame = NSMakeRect(0, 0, QW, MAX(NSMaxY(t.frame), NSMaxY(bd.frame)) + 32);
  [self endColumn:NSMaxY(c.frame) + 28];
}

- (void)rebuild {
  CGFloat keep = 0;
  NSString *p = self.curPage;
  // "Your check is done" (after Home's Start) is only for the report it opened with.
  if (![p isEqualToString:@"overview"]) self.nextUpdates = NO;
  // (a lesson's next step is a new screen: it opens at the top, and comes in with a little motion)
  NSString *key = [p isEqualToString:@"updates"] ? [@"updates/" stringByAppendingString:self.updScreen ?: @""]
                : [p isEqualToString:@"lessons"] ? [self lessonsKey] : p;
  BOOL same = [_lastBuilt isEqualToString:p] && ([_lastKey isEqualToString:key] || ![p isEqualToString:@"lessons"]);
  if (same) keep = self.scroll.contentView.bounds.origin.y;
  // Whatever was typed on the Passwords page goes as soon as another page is drawn.
  if (![p isEqualToString:@"passwords"]) [self pwClear];
  // A page (or a new screen of Updates) that has just opened comes in with a little motion;
  // drawing the same one again, as its progress changes, does not.
  if (![p isEqualToString:@"lessons"]) [self lessonsStop];
  self.entering = ![_lastKey isEqualToString:key];
  // (what the page follows is said again by its builder: followRow:key:; a new page or screen
  // starts with nothing waiting on the person)
  self.followView = nil;
  self.followKey = nil;
  if (self.entering) { self.followPaused = NO; self.followUserAt = 0; self.followEndDone = NO; }
  for (NSView *v in [self.col.subviews copy]) [v removeFromSuperview];
  self.col.frame = NSMakeRect(self.col.frame.origin.x, kQTop, QW, 100);
  [self hideBar];
  if ([p isEqualToString:@"home"]) [self buildHome];
  else if ([p isEqualToString:@"loading"]) [self buildLoading];
  else if ([p isEqualToString:@"overview"]) [self buildOverview];
  else if ([p isEqualToString:@"history"]) [self buildHistory];
  else if ([p isEqualToString:@"historydetail"]) [self buildHistoryDetail];
  else if ([p isEqualToString:@"settings"]) [self buildSettings];
  else if ([p isEqualToString:@"passwords"]) [self buildPasswords];
  else if ([p isEqualToString:@"ai"]) [self buildAi];
  else if ([p isEqualToString:@"lessons"]) [self buildLessons];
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
  [self followApply];
  if (self.entering) QEnterColumn(self.col, self.scroll.contentView.bounds.size.height + 40);
  _lastKey = key;
  self.entering = NO;
}

// ---- Work in progress follows itself: the Updates list (and its search for updates) and the
// check's parts keep the row that is working in view. When the work moves on, the page scrolls
// just enough to show the new row; when it ends, the result at the top is shown (once). The
// person's own scrolling always wins: while they scroll nothing moves, and once they have
// scrolled away the page waits until the working row is back in view or until kQFollowWait
// seconds pass without them scrolling.
static const double kQFollowWait = 15;

// A builder: v is the row working now (nil with a key: the work has ended, the result is at the top).
- (void)followRow:(NSView *)v key:(NSString *)key {
  self.followView = v;
  self.followKey = key;
  if (v) self.followEndDone = NO;
}

// The person scrolled (or is scrolling): the page stops following.
- (void)followUserScrolled {
  self.followUserAt = [[NSDate date] timeIntervalSince1970];
  self.followPaused = YES;
}
- (void)followLive:(NSNotification *)n {
  self.followLiveOn = ![n.name isEqualToString:NSScrollViewDidEndLiveScrollNotification];
  [self followUserScrolled];
}
- (void)followSaw:(NSEvent *)e {
  if (e.window != self.win || !self.scroll) return;
  if (e.type == NSEventTypeScrollWheel) {
    if (NSPointInRect([self.scroll convertPoint:e.locationInWindow fromView:nil], self.scroll.bounds)) [self followUserScrolled];
    return;
  }
  // the keys that scroll a page (not while typing in a box)
  if ([self.win.firstResponder isKindOfClass:[NSText class]] || e.charactersIgnoringModifiers.length != 1) return;
  unichar c = [e.charactersIgnoringModifiers characterAtIndex:0];
  if (c == NSPageUpFunctionKey || c == NSPageDownFunctionKey || c == NSHomeFunctionKey || c == NSEndFunctionKey ||
      c == NSUpArrowFunctionKey || c == NSDownArrowFunctionKey || c == ' ') [self followUserScrolled];
}

// What is followed is in view: the whole working row (or the page's foot, under it), or the top.
- (BOOL)followShown {
  NSRect b = self.scroll.contentView.bounds;
  if (!self.followView) return b.origin.y <= 1;
  NSRect r = [self.followView convertRect:self.followView.bounds toView:self.doc];
  CGFloat maxY = MAX(0, self.doc.frame.size.height - b.size.height);
  return (NSMinY(r) >= NSMinY(b) && NSMaxY(r) <= NSMaxY(b)) || b.origin.y >= maxY - 1;
}

// After each drawing of the page, and every tick.
- (void)followApply {
  NSView *v = self.followView;
  if (!self.followKey.length || !self.scroll || !self.doc || (v && v.window != self.win)) return;
  double idle = [[NSDate date] timeIntervalSince1970] - self.followUserAt;
  // they are scrolling now (a scroll bar held still counts; one never let go is given up after 30 s)
  if ((self.followLiveOn && idle < 30) || idle < 0.5) return;
  // back at the working row, or long enough without scrolling: the page follows again
  if (self.followPaused && (idle >= kQFollowWait || [self followShown])) self.followPaused = NO;
  if (self.followPaused || idle < 1.0 || (!v && self.followEndDone)) return;
  NSClipView *cv = self.scroll.contentView;
  NSRect b = cv.bounds;
  CGFloat maxY = MAX(0, self.doc.frame.size.height - b.size.height), y = b.origin.y;
  if (v) {
    // just enough to show the row, with a little room around it
    NSRect r = [v convertRect:v.bounds toView:self.doc];
    if (NSMaxY(r) + 16 > y + b.size.height) y = NSMaxY(r) + 16 - b.size.height;
    if (NSMinY(r) - 16 < y) y = NSMinY(r) - 16;
  } else {
    y = 0;
    self.followEndDone = YES;
  }
  y = MAX(0, MIN(maxY, round(y)));
  if (fabs(y - b.origin.y) < 1) return;
  [cv scrollToPoint:NSMakePoint(b.origin.x, y)];
  [self.scroll reflectScrolledClipView:cv];
}

// A builder is done: the column is y tall.
- (void)endColumn:(CGFloat)y {
  self.col.frame = NSMakeRect(self.col.frame.origin.x, kQTop, QW, y);
  [self placeColumn];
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
  self.progressAt = 0;
}

// Starts SCRIPT with bash, with no window and nothing read from it; returns its task (which has
// not started if it could not be started: tick then sees it is not running).
- (NSTask *)spawnScript:(NSString *)script args:(NSArray *)args extraEnv:(NSDictionary *)extra {
  NSTask *t = [[NSTask alloc] init];
  t.arguments = [@[script] arrayByAddingObjectsFromArray:args];
  NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
  [env addEntriesFromDictionary:extra ?: @{}];
  t.environment = env;
  t.standardInput = [NSFileHandle fileHandleWithNullDevice];
  t.standardOutput = [NSFileHandle fileHandleWithNullDevice];
  t.standardError = [NSFileHandle fileHandleWithNullDevice];
  if (!QLaunch(t, @"/bin/bash")) NSLog(@"could not start %@", script);
  _lastTask = t;
  return t;
}

- (void)startCheck:(BOOL)again thenUpdates:(BOOL)thenUpd {
  if ([self isBusy]) return;
  if (self.updActive) [self cancelUpdates];
  self.checkAgain = again;
  self.thenUpdates = thenUpd;
  self.thenNav = nil;
  [self newRunDir];
  self.groupStates = [NSMutableArray arrayWithObjects:@"pending", @"pending", @"pending", @"pending", @"pending", @"pending", nil];
  self.groupDetails = [NSMutableArray arrayWithObjects:@"", @"", @"", @"", @"", @"", nil];
  self.warns = [NSMutableArray array];
  self.groupIndex = -1;
  self.groupShown = nil;
  self.checkFracShown = 0;
  self.checkDoneShown = NO;
  self.stepCount = 0;
  self.stepTotal = 14;
  self.checkEnded = NO;
  self.checkFailed = NO;
  self.checkStopping = NO;
  self.checkErr = @"";
  self.checkStarted = [[NSDate date] timeIntervalSince1970];
  NSDictionary *env = [[self envVal:@"QAC_QUICK"] length] ? @{@"QAC_QUICK": @"1"} : @{};
  _runTask = [self spawnScript:[self.resDir stringByAppendingPathComponent:@"qac/mac/qac-check.sh"]
                          args:@[self.resDir, self.runDir, self.dataDir, [NSString stringWithFormat:@"%d", self.myPid]] extraEnv:env];
  self.checkRunning = YES;
  self.gotoAt = 0;
  [self setClosable:NO];
  self.curPage = @"checking";
  [self rebuild];
}

// Checking always comes before updating: Start, Update now and the sidebar's Updates check the Mac
// first, then open the updates (a check in the last hour is enough). The updates end with a check.
- (void)checkThenUpdates:(NSString *)nav {
  if ([self isBusy]) return;
  if ([self checkedLately]) { [self goUpdates]; return; }
  [self startCheck:NO thenUpdates:YES];
  self.thenNav = nav;
  [self rebuild];   // (the step line says what comes after the check)
}
- (BOOL)checkedLately {
  NSDate *at = [self lastCheckDate];
  if (!at) return NO;
  double m = [[NSDate date] timeIntervalSinceDate:at] / 60;
  return m >= -5 && m < 60;
}

- (void)finishCheckAfter {
  self.gotoAt = 0;
  [self setClosable:YES];
  [self loadModel];
  if (self.thenUpdates) {
    BOOL fromHome = [self.thenNav isEqualToString:@"home"];
    self.thenUpdates = NO;
    self.thenNav = nil;
    // Update now and the sidebar's Updates: straight on to the updates. Home's Start: the score
    // first, on the report, with "Your check is done" and Continue to updates above it.
    if (!fromHome) { self.curPage = @"overview"; [self goUpdates]; return; }
    self.nextUpdates = YES;
  }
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
  self.workFracShown = 0;
  self.celebrated = NO;
  NSMutableArray *args = [NSMutableArray arrayWithObjects:self.resDir, self.runDir, self.dataDir, [NSString stringWithFormat:@"%d", self.myPid], nil];
  if (self.updDry) [args addObject:@"--dry-run"];
  _runTask = [self spawnScript:[self.resDir stringByAppendingPathComponent:@"qac/mac/qac-update.sh"] args:args extraEnv:@{}];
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
      // Stopped: back where it was started from (Home, when it was to go on to the updates).
      if ([m[@"stopped"] boolValue]) { BOOL then = self.thenUpdates; self.thenUpdates = NO; [self setClosable:YES]; [self loadModel]; self.curPage = then ? @"home" : @"overview"; [self rebuild]; return; }
      if (!QStr(m[@"error"]).length && self.checkEnded) {
        self.gotoAt = [[NSDate date] timeIntervalSince1970] + 1.2;   // "All done" for a moment
      } else {
        self.thenUpdates = NO;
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

// The new whole lines of the run's progress.jsonl, from where the last read stopped (progressAt,
// in bytes). Each line is read by itself: a line that is not good UTF-8 (a character cut in
// half) is read as Latin-1 instead, so it can never hide the lines after it.
- (void)readProgress {
  NSString *dir = self.runDir;
  if (!dir.length) return;
  NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"progress.jsonl"]];
  if (!d) return;
  const char *b = d.bytes;
  NSUInteger n = d.length, at = self.progressAt;
  if (at > n) at = 0;
  while (at < n) {
    const char *nl = memchr(b + at, '\n', n - at);
    if (!nl) break;   // the last piece may be half written; it is read next time
    NSUInteger len = (NSUInteger)(nl - (b + at));
    NSString *line = [[NSString alloc] initWithBytes:b + at length:len encoding:NSUTF8StringEncoding]
                  ?: [[NSString alloc] initWithBytes:b + at length:len encoding:NSISOLatin1StringEncoding];
    at += len + 1;
    self.progressAt = at;
    if (line.length) [self onRunLine:line];
    if (![self.runDir isEqualToString:dir]) return;   // the line started another run
  }
}

// Whether the app is waiting for the "end" line of a check or of the updates.
- (BOOL)waitingForEnd {
  return self.checkRunning || (self.updActive && !self.updEnded);
}

// A script that has ended (or never started) without its last line: the page says so plainly and
// gives a way back, so the window is never stuck waiting for it.
- (void)checkRunGone {
  if (![self waitingForEnd] || !_runTask || _runTask.isRunning) return;
  [self readProgress];   // its last lines, written just before it ended
  if (![self waitingForEnd]) { _runTask = nil; return; }
  _runTask = nil;
  if (self.checkRunning)
    [self onRunLine:@"{\"t\":\"end\",\"error\":\"The check stopped before it finished. Try again. If it keeps happening, restart your Mac first.\"}"];
  else if ([self.curPage isEqualToString:@"updates"])
    [self onRunLine:@"{\"t\":\"end\",\"lost\":true,\"saved\":false}"];
  else { self.updActive = NO; [self setClosable:YES]; [self updateRail]; }
}

- (void)tick {
  [self readProgress];
  [self checkRunGone];
  double now = [[NSDate date] timeIntervalSince1970];
  if (self.gotoAt > 0 && now >= self.gotoAt) [self finishCheckAfter];
  if (self.closePending && now - self.closeSince >= 1.0) [self finishClose];
  if (now >= _nextSecond) { _nextSecond = now + 1; [self updSecondTick]; }
  [self followApply];
  if (self.controlDir.length) [self runControl];
}

// ------------------------------------------------------------------ settings and the report
// From the Settings row: the day choice is read as what the row shows now (a day of the month or
// of the week); the other day is kept as it was saved.
- (void)doSaveSettings {
  NSDictionary *st = [self settingsDict];
  NSString *every = st[@"reminderEvery"];
  if (self.everyPop) every = @[@"day", @"week", @"month"][MAX(0, MIN(2, self.everyPop.indexOfSelectedItem))];
  int day = [st[@"reminderDay"] intValue], wd = [st[@"reminderWeekday"] intValue];
  NSInteger i = self.dayPop ? self.dayPop.indexOfSelectedItem : -1;
  if ([self.remShown isEqualToString:@"month"] && i >= 0 && i < 28) day = (int)i + 1;
  if ([self.remShown isEqualToString:@"week"] && i >= 0 && i < 7) wd = (int)i + 1;
  [self saveReminder:self.remSwitch.on every:every day:day weekday:wd];
}

- (void)saveReminder:(BOOL)rem every:(NSString *)every day:(int)day weekday:(int)wd {
  if (![every isEqualToString:@"day"] && ![every isEqualToString:@"week"]) every = @"month";
  if (day < 1 || day > 28) day = 1;
  if (wd < 1 || wd > 7) wd = 1;
  [[NSFileManager defaultManager] createDirectoryAtPath:self.dataDir withIntermediateDirectories:YES attributes:nil error:nil];
  NSString *json = [QJSON(@{@"reminder": @(rem), @"reminderEvery": every, @"reminderDay": @(day), @"reminderWeekday": @(wd)}) stringByAppendingString:@"\n"];
  NSString *msg;
  BOOL ok = QWriteFile([self.dataDir stringByAppendingPathComponent:@"settings.json"], json);
  if (ok) {
    NSTask *t = [[NSTask alloc] init];
    NSString *appPath = [[NSBundle mainBundle] bundlePath];
    t.arguments = rem ? @[[self.resDir stringByAppendingPathComponent:@"qac/mac/reminder.sh"], @"on", appPath, [NSString stringWithFormat:@"%d", day], every, [NSString stringWithFormat:@"%d", wd]]
                      : @[[self.resDir stringByAppendingPathComponent:@"qac/mac/reminder.sh"], @"off"];
    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    NSString *ag = [self envVal:@"QAC_AGENTS_DIR"];
    if (ag.length) env[@"QAC_AGENTS_DIR"] = ag;
    t.environment = env;
    t.standardOutput = [NSFileHandle fileHandleWithNullDevice];
    t.standardError = [NSFileHandle fileHandleWithNullDevice];
    if (QLaunch(t, @"/bin/bash")) { [t waitUntilExit]; ok = t.terminationStatus == 0; } else ok = NO;
  }
  NSString *wdName = @[@"Monday", @"Tuesday", @"Wednesday", @"Thursday", @"Friday", @"Saturday", @"Sunday"][wd - 1];
  if (!ok) msg = @"The change could not be saved. Please try again.";
  else if (!rem) msg = @"Saved. The reminder is off.";
  else if ([every isEqualToString:@"day"]) msg = @"Saved. Every day at 10:00 AM, you will be reminded if your Mac has not been checked that day.";
  else if ([every isEqualToString:@"week"]) msg = [NSString stringWithFormat:@"Saved. Every %@ at 10:00 AM, you will be reminded if your last check is 6 days old or more.", wdName];
  else msg = [NSString stringWithFormat:@"Saved. On day %d of each month, you will be reminded if your last check is 25 days old or more.", day];
  self.saveNote = msg;
  QSetText(self.settingsNote, msg, ok ? QC(0x067647) : QC(0x9F1F14));
}

// Settings > Uninstall: the uninstaller the installer keeps in the data folder. This app asks the
// whole question first (and Cancel changes nothing, with the app still open); the uninstaller is
// then told the answer, so it asks nothing more, and this app closes (the uninstaller removes it).
- (void)uninstallPressed:(id)s {
  NSString *script = [self.dataDir stringByAppendingPathComponent:@"uninstall-qac-mac.sh"];
  if (!QExists(script)) return;
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = @"Uninstall QAC Mac Guardian?";
  a.informativeText = @"This removes the app and its reminder from this Mac.\n\nDo you want to keep your past computer checks, in case you install it again later?";
  [a addButtonWithTitle:@"Keep my checks"];
  [a addButtonWithTitle:@"Remove everything"];
  [a addButtonWithTitle:@"Cancel"];
  [a beginSheetModalForWindow:self.win completionHandler:^(NSModalResponse r) {
    if (r != NSAlertFirstButtonReturn && r != NSAlertSecondButtonReturn) return;
    NSMutableArray *args = [NSMutableArray arrayWithObject:r == NSAlertFirstButtonReturn ? @"--keep-checks" : @"--remove-checks"];
    for (NSString *x in [[self envVal:@"QAC_UNINSTALL_ARGS"] componentsSeparatedByString:@" "]) if (x.length) [args addObject:x];
    NSMutableDictionary *env = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"QAC_APPS_DIR", @"QAC_AGENTS_DIR", @"QAC_DATA_DIR"]) if ([[self envVal:k] length]) env[k] = [self envVal:k];
    [self spawnScript:script args:args extraEnv:env];
    // The uninstaller removes this app, so this app closes now (the question has been answered).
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
  panel.nameFieldStringValue = [NSString stringWithFormat:@"Computer report %@.html", [f stringFromDate:[NSDate date]]];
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

// ------------------------------------------------------------------ the reminder
- (BOOL)remindNotice {
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = @"Time to check your computer";
  a.informativeText = @"A check takes a few minutes. Checking does not change your programs, files or settings.";
  [a addButtonWithTitle:@"Check now"];
  [a addButtonWithTitle:@"Not now"];
  [NSApp activateIgnoringOtherApps:YES];
  return [a runModal] == NSAlertFirstButtonReturn;
}

// ------------------------------------------------------------------ test control
// Every label in V (and in the views in it), as "text=WORDS" lines, for the state file of a test.
- (void)appendTexts:(NSView *)v to:(NSMutableString *)o {
  for (NSView *x in v.subviews) {
    if (x.hidden) continue;
    if ([x isKindOfClass:[NSTextField class]] && ![x isKindOfClass:[NSSecureTextField class]] && [(NSTextField *)x stringValue].length)
      [o appendFormat:@"text=%@\n", [[(NSTextField *)x stringValue] stringByReplacingOccurrencesOfString:@"\n" withString:@" "]];
    else if ([x isKindOfClass:[QIcon class]]) [o appendFormat:@"icon=%@\n", ((QIcon *)x).kind ?: @""];
    [self appendTexts:x to:o];
  }
}

- (void)logControl:(NSString *)t {
  NSString *p = [self.controlDir stringByAppendingPathComponent:@"log.txt"];
  NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:p];
  if (!h) { QWriteFile(p, [t stringByAppendingString:@"\n"]); return; }
  [h seekToEndOfFile];
  [h writeData:[[t stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
  [h closeFile];
}

// One command a line in controlDir/cmd.txt (only when QAC_TEST_CONTROL is set):
//   goto home|overview|history|passwords|ai|settings|updates|start|check|checkagain   open a page, start a check (start: Home's Start)
//   goto scorefirst   the report as a check started by Home's Start ends on it ("Your check is done" above the score)
//   pw TEXT | pwshow | pwhide | pwexample N | pwclear   the Passwords page (never logged)
//   main | second                  press the bar's buttons      yes   answer a question "Start" / "OK"
//   answer N   press the Nth button of the question on show    winsize W H   the window's content size
//   action NAME|update|remove|keep|ignore    choose for one program    sys macos|store on|off
//   filter suggested|updates|all    search TEXT    savereport    savesettings DAY on|off
//   savehelper NAME|CONTACT  (types them into Settings' boxes and presses Save)    removehelper
//   scroll Y  (as the person scrolling: work in progress stops following until its row is back in view, or 15 s)
//   detail N (a History entry)    open N (a Full report row, again to close)
//   lesson ID STEP (STEP from 0, or done: finish the lesson)  lessonpick N (from 0)  lessonnext  lessonback  lessontab
//   state   write state.txt (with the window number a picture is taken of from outside)    quit
//     (its follow= line: what the page follows, paused, seconds since the person scrolled, the
//     scroll offset and the part of the page in view, the followed row; helpcontact=: its size and lines)
- (void)runControl {
  NSString *cmdPath = [self.controlDir stringByAppendingPathComponent:@"cmd.txt"];
  NSString *t = QReadFile(cmdPath);
  if (!t) return;
  [[NSFileManager defaultManager] removeItemAtPath:cmdPath error:nil];
  for (NSString *s in [t componentsSeparatedByString:@"\n"]) {
    if (!s.length) continue;
    [self logControl:[s hasPrefix:@"pw"] ? @"> pw (not logged)" : [@"> " stringByAppendingString:s]];
    if ([s hasPrefix:@"pw"]) { [self pwTest:s]; continue; }
    if ([s hasPrefix:@"lesson"]) { [self lessonTest:s]; continue; }
    if ([s hasPrefix:@"goto "]) {
      NSString *n = [s substringFromIndex:5];
      if ([n isEqualToString:@"updates"]) [self show:@"updates"];   // as the sidebar's Updates
      else if ([n isEqualToString:@"start"]) [self checkThenUpdates:@"home"];   // as Home's Start
      else if ([n isEqualToString:@"check"]) [self startCheck:NO thenUpdates:NO];
      else if ([n isEqualToString:@"checkagain"]) [self startCheck:YES thenUpdates:NO];
      else if ([n isEqualToString:@"scorefirst"]) { [self show:@"overview"]; self.nextUpdates = YES; [self rebuild]; }
      else [self show:n];
    } else if ([s isEqualToString:@"main"]) [self mainPressed:nil];
    else if ([s isEqualToString:@"second"]) [self secondPressed:nil];
    else if ([s isEqualToString:@"yes"]) [self testConfirmYes];
    else if ([s hasPrefix:@"answer "]) {   // the Nth button of the question on show
      NSWindow *sh = self.win.attachedSheet;
      NSInteger k = [[s substringFromIndex:7] integerValue];
      if (sh && k >= 1) { [self.win endSheet:sh returnCode:NSAlertFirstButtonReturn + k - 1]; [sh orderOut:nil]; }
    } else if ([s hasPrefix:@"winsize "]) {   // the window's content made W x H
      NSArray *p = [[s substringFromIndex:8] componentsSeparatedByString:@" "];
      if (p.count == 2) [self.win setContentSize:NSMakeSize([p[0] doubleValue], [p[1] doubleValue])];
    }
    else if ([s hasPrefix:@"action "]) {
      NSArray *p = [[s substringFromIndex:7] componentsSeparatedByString:@"|"];
      if (p.count == 2) [self testSetAction:p[0] action:p[1]];
    } else if ([s hasPrefix:@"click "]) {   // a real click on choice K of the Nth app row shown, or on tab K ("click tab K")
      NSArray *p = [[s substringFromIndex:6] componentsSeparatedByString:@" "];
      if (p.count == 2) [self testClickChoice:p[0] at:[p[1] integerValue]];
    } else if ([s hasPrefix:@"sys "]) {
      NSArray *p = [[s substringFromIndex:4] componentsSeparatedByString:@" "];
      if (p.count == 2 && self.sysOn) { self.sysOn[p[0]] = @([p[1] isEqualToString:@"on"]); [self rebuild]; }
    } else if ([s hasPrefix:@"filter "]) { self.filter = [s substringFromIndex:7]; [self rebuild]; }
    else if ([s hasPrefix:@"search "]) { self.query = [[s substringFromIndex:7] lowercaseString]; [self rebuild]; }
    else if ([s hasPrefix:@"scroll "]) { [self followUserScrolled]; [self.scroll.contentView scrollToPoint:NSMakePoint(0, [[s substringFromIndex:7] doubleValue])]; [self.scroll reflectScrolledClipView:self.scroll.contentView]; }
    else if ([s hasPrefix:@"detail "]) [self testHistDetail:[[s substringFromIndex:7] integerValue]];
    else if ([s hasPrefix:@"open "]) {
      NSString *k = [s substringFromIndex:5];
      if (!self.openRows) self.openRows = [NSMutableSet set];
      if ([self.openRows containsObject:k]) [self.openRows removeObject:k]; else [self.openRows addObject:k];
      [self rebuild];
    }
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
      // "savesettings DAY on|off [day|week|month [WEEKDAY]]"
      if (p.count >= 2 && self.remSwitch) {
        NSDictionary *st = [self settingsDict];
        self.remSwitch.on = [p[1] isEqualToString:@"on"];
        [self saveReminder:self.remSwitch.on every:p.count >= 3 ? p[2] : st[@"reminderEvery"] day:[p[0] intValue]
                   weekday:p.count >= 4 ? [p[3] intValue] : [st[@"reminderWeekday"] intValue]];
        [self rebuild];
      }
    } else if ([s hasPrefix:@"savehelper "]) {
      NSArray *p = [[s substringFromIndex:11] componentsSeparatedByString:@"|"];
      if (p.count == 2 && self.helpNameBox && [self.curPage isEqualToString:@"settings"]) {
        self.helpNameBox.stringValue = p[0];
        self.helpContactBox.stringValue = p[1];
        [self helperSave:nil];
      }
    } else if ([s isEqualToString:@"removehelper"]) {
      if (self.helpRemove && !self.helpRemove.hidden && [self.curPage isEqualToString:@"settings"]) [self helperRemove:nil];
    } else if ([s isEqualToString:@"state"]) {
      NSMutableString *o = [NSMutableString string];
      [o appendFormat:@"win=%ld\npage=%@\nbusy=%d\ncheck=%d\nupd=%d working=%d ended=%d saved=%d dry=%d\nscreen=%@\nrun=%@\n",
        (long)self.win.windowNumber, self.curPage, [self isBusy], self.checkRunning, self.updActive, self.updWorking, self.updEnded, self.updSaved, self.updDry, self.updScreen ?: @"", self.runDir ?: @""];
      [o appendFormat:@"col=%.0f rail=%.0f\n", QW, kQRailW];
      [o appendFormat:@"score=%@\nprograms=%lu tasks=%lu\nbar=%@ | %@ | %@\n", QStr(self.model[@"score"]), (unsigned long)self.programs.count, (unsigned long)self.tasks.count,
        self.barText.stringValue, self.b1.hidden ? @"-" : self.b1.title, self.b2.hidden ? @"-" : self.b2.title];
      for (NSDictionary *k in self.tasks) [o appendFormat:@"task %@ [%@] %@\n", k[@"title"], k[@"state"], k[@"detail"] ?: @""];
      for (NSDictionary *p in self.programs) [o appendFormat:@"program %@ action=%@\n", p[@"name"], p[@"action"]];
      if (self.updActive) [o appendFormat:@"filter=%@\n", self.filter ?: @""];
      if ([self.curPage isEqualToString:@"passwords"]) [o appendString:[self pwState]];
      if ([self.curPage isEqualToString:@"lessons"]) [o appendString:[self lessonState]];
      [o appendFormat:@"helper=%@\n", self.helpCard ? [NSString stringWithFormat:@"%@ | %@", self.helpName.stringValue,
        [self.helpContact.stringValue stringByReplacingOccurrencesOfString:@"\n" withString:@""]] : @"-"];
      if (self.helpContact) [o appendFormat:@"helpcontact=pt=%.1f lines=%lu h=%.0f w=%.0f\n", self.helpContact.font.pointSize,
        (unsigned long)[self.helpContact.stringValue componentsSeparatedByString:@"\n"].count, self.helpContact.frame.size.height, self.helpContact.frame.size.width];
      if ([self.curPage isEqualToString:@"settings"])
        [o appendFormat:@"helpboxes=%@ | %@\nhelpremove=%d\nhelpnote=%@\n", self.helpNameBox.stringValue, self.helpContactBox.stringValue,
          self.helpRemove && !self.helpRemove.hidden, self.helperNote ?: @""];
      [o appendFormat:@"open=%@\n", [[self.openRows allObjects] componentsJoinedByString:@","] ?: @""];
      // the words on the page, top to bottom (not on the Passwords page, which may show what was typed)
      if (![self.curPage isEqualToString:@"passwords"]) [self appendTexts:self.col to:o];
      [o appendFormat:@"helpcard=%@\n", !self.helpCard ? @"-" : self.helpCard.hidden ? @"hidden" : NSStringFromRect(self.helpCard.frame)];
      NSRect fb = self.scroll.contentView.bounds;
      NSRect fr = self.followView ? [self.followView convertRect:self.followView.bounds toView:self.doc] : NSZeroRect;
      [o appendFormat:@"follow=%@ paused=%d live=%d idle=%.0f y=%.0f view=%.0f-%.0f row=%@\n", self.followKey ?: @"-", self.followPaused, self.followLiveOn,
        self.followUserAt > 0 ? [[NSDate date] timeIntervalSince1970] - self.followUserAt : -1, fb.origin.y, NSMinY(fb), NSMaxY(fb),
        self.followView ? [NSString stringWithFormat:@"%.0f-%.0f", NSMinY(fr), NSMaxY(fr)] : @"-"];
      [o appendFormat:@"doc=%.0f clip=%.0f colx=%.0f\n", self.doc.frame.size.width, self.scroll.contentSize.width, self.col.frame.origin.x];
      NSScroller *vs = self.scroll.verticalScroller;
      [o appendFormat:@"macpref=%@\n", [NSScroller preferredScrollerStyle] == NSScrollerStyleLegacy ? @"always" : @"fades"];
      [o appendFormat:@"scrollbar=%@ shown=%d doch=%.0f cliph=%.0f hbar=%d minw=%.0f\n", self.scroll.scrollerStyle == NSScrollerStyleLegacy ? @"always" : @"fades",
        vs && !vs.hidden && vs.alphaValue > 0.5 && self.scroll.hasVerticalScroller, self.doc.frame.size.height, self.scroll.contentView.bounds.size.height,
        self.scroll.horizontalScroller && !self.scroll.horizontalScroller.hidden, self.win.contentMinSize.width];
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
  [self pwClear];
  [self cleanUp];
  return NSTerminateNow;
}

- (BOOL)windowShouldClose:(id)sender {
  if ([self isBusy]) { [self applicationShouldTerminate:NSApp]; return NO; }
  [self pwClear];
  return YES;
}
- (id)windowWillReturnFieldEditor:(NSWindow *)sender toObject:(id)client {
  if (client && client == self.pwPlain) return [self pwFieldEditor];
  return nil;
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a { return YES; }

- (void)applicationDidFinishLaunching:(NSNotification *)n {
  self.myPid = [[NSProcessInfo processInfo] processIdentifier];
  self.resDir = [[NSBundle mainBundle] resourcePath];
  self.envText = QReadFile([self.resDir stringByAppendingPathComponent:@"qac-env.txt"]) ?: @"";
  NSString *d = [self envVal:@"QAC_DATA_DIR"];
  self.dataDir = d.length ? d : [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/QAC Mac Guardian"];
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
  NSString *mo = [self envVal:@"QAC_MOTION"];
  QSetMotion([mo isEqualToString:@"on"] || [mo hasPrefix:@"slow"] || (!ctl.length && ![mo isEqualToString:@"off"]), [mo hasPrefix:@"slow"] ? MAX(2, [[mo substringFromIndex:4] doubleValue]) : 1);
  self.curPage = @"home";
  self.filter = @"suggested";
  self.query = @"";
  BOOL remind = [[[NSProcessInfo processInfo] arguments] containsObject:@"--reminder"];
  if (remind) {
    // Quiet when the reminder was turned off (in case the LaunchAgent could not be removed), or
    // when the computer was checked recently (QRecentCheck).
    NSDictionary *st = [self settingsDict];
    if (![st[@"reminder"] boolValue] || QRecentCheck(st[@"reminderEvery"], [self lastCheckDate], [NSDate date])) { [NSApp terminate:nil]; return; }
    if (![self remindNotice]) { [NSApp terminate:nil]; return; }
  }
  [self makeMenus];
  [self makeWindow];
  // The window shows at once ("Getting your report ready"); the saved checks are read and the
  // report made as soon as it is on screen.
  self.curPage = @"loading";
  [self rebuild];
  [self.win displayIfNeeded];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    [self loadModel];
    if (remind) [self startCheck:NO thenUpdates:NO];
    // (a page opened meanwhile is drawn again, now with the report)
    else { if ([self.curPage isEqualToString:@"loading"]) self.curPage = @"home"; [self rebuild]; }
    self.timer = [NSTimer timerWithTimeInterval:0.2 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [[NSRunLoop currentRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
  });
}

@end

int main(int argc, const char *argv[]) {
  // The scripts' JavaScript runner (no window): see QacJsHost.m.
  if (argc >= 2 && strcmp(argv[1], "--run-js") == 0) return QRunJsHost(argc, argv);
  @autoreleasepool {
    NSApplication *app = [NSApplication sharedApplication];
    [app setActivationPolicy:NSApplicationActivationPolicyRegular];
    QApp *d = [[QApp alloc] init];
    app.delegate = d;
    [app run];
  }
  return 0;
}
