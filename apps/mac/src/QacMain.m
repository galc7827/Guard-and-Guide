// Guard & Guide for Mac: the window, the navigation rail and the runs of the check and the updates.
//
// One window: a rail on the left (Overview, Updates, History, Settings, and under "Training" Scam
// safety, Password strength, Learn about AI) and the page beside it.
// Everything is drawn natively. A check (qac-check.sh) and the updates (qac-update.sh, which runs
// update-mac.sh) have no window of their own: this window shows their progress, and
// talks to them through files in a folder of the run.
//
// Data: ~/Library/Application Support/Guard and Guide (checks/<stamp>/scan.json, update.json,
// settings.json, contact.json). Started with --reminder (by the reminder LaunchAgent) it is a short process of
// its own that only shows a small notice, and only when the last check is old (remind); its Check now opens the
// app with --check, which starts a check. Test settings, from the environment or from
// Contents/Resources/qac-env.txt (NAME=value lines): QAC_DATA_DIR, QAC_AGENTS_DIR, QAC_QUICK,
// QAC_UPDATE_DRY_RUN, QAC_TEST_SAVE_TO (a file the report is saved to, no panel), QAC_BROWSERS_DIR and
// QAC_BROWSER_APP (a throwaway browser; see QacFix.m) and QAC_TEST_CONTROL (a folder whose cmd.txt
// drives the window; see runControl).
#import "Qac.h"
#include <signal.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const kName = @"Guard & Guide";
static NSString *const kCheckNow = @"com.qac.macupdater.checknow";   // the reminder's Check now, told to the app that is open
static NSString *const kVersion = QAC_VERSION;

// The line above the version at the foot of the sidebar: who publishes the app, with the year of this
// version's release day (so it changes by itself with a version released in a new year); the name
// alone when there is no good day.
static NSString *QStudioLine(NSString *day) {
  NSString *s = @"Craft and Logic Studio";
  NSPredicate *good = [NSPredicate predicateWithFormat:@"SELF MATCHES '2[0-9]{3}-[0-9]{2}-[0-9]{2}'"];
  if (![day isKindOfClass:[NSString class]] || ![good evaluateWithObject:day]) return s;
  return [NSString stringWithFormat:@"%@ %@", [day substringToIndex:4], s];
}
CGFloat QW = kQColMax, kQRailW = kQRailWide;

// The page column for a window WIDTH wide whose sidebar is RAIL wide: as wide as the room beside
// the sidebar allows (with margins and the scroll bar's room), from kQColMin to kQColMax, in
// steps of 10 so that a small change of size does not draw the page again.
static CGFloat ColumnFor(CGFloat width, CGFloat rail) {
  CGFloat sbw = [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
  return MAX(kQColMin, MIN(kQColMax, floor((width - rail - sbw - 2 * 20) / 10) * 10));
}

// The window. What the keyboard reaches is scrolled into view, and the keys that nothing on the page uses (the
// arrows, Page Up and Page Down, Space, Home, End) scroll the page. (Space on a switch, a list or a button of
// words, and an arrow on a list, come here too: the window itself then presses it.)
@interface QWindow : NSWindow
@property (weak) NSScrollView *page;
@end
@implementation QWindow
- (BOOL)makeFirstResponder:(NSResponder *)r {
  BOOL ok = [super makeFirstResponder:r];
  if (ok && NSApp.currentEvent.type == NSEventTypeKeyDown && [r isKindOfClass:[NSView class]] && [(NSView *)r isDescendantOf:self.page.documentView])
    [(NSView *)r scrollRectToVisible:NSInsetRect([(NSView *)r bounds], -16, -16)];
  return ok;
}
- (void)keyDown:(NSEvent *)e {
  unichar c = e.charactersIgnoringModifiers.length == 1 ? [e.charactersIgnoringModifiers characterAtIndex:0] : 0;
  NSClipView *cv = self.page.contentView;
  CGFloat h = cv.bounds.size.height, y = cv.bounds.origin.y, end = MAX(0, self.page.documentView.frame.size.height - h);
  BOOL arrow = c == NSDownArrowFunctionKey || c == NSUpArrowFunctionKey;
  if ((c == ' ' && [self.firstResponder isKindOfClass:[NSControl class]]) || (arrow && [self.firstResponder isKindOfClass:[NSPopUpButton class]])) { [super keyDown:e]; return; }
  if (c == NSDownArrowFunctionKey) y += 40;
  else if (c == NSUpArrowFunctionKey) y -= 40;
  else if (c == NSPageDownFunctionKey || c == ' ') y += h - 40;
  else if (c == NSPageUpFunctionKey) y -= h - 40;
  else if (c == NSHomeFunctionKey) y = 0;
  else if (c == NSEndFunctionKey) y = end;
  else { [super keyDown:e]; return; }
  [cv scrollToPoint:NSMakePoint(cv.bounds.origin.x, MAX(0, MIN(end, y)))];
  [self.page reflectScrolledClipView:cv];
}
@end

// The keyboard's place on a page that is drawn again: the control's kind, what it does and its number (nil for a
// box being typed in, which looks after itself).
NSString *QKeyName(NSView *v) {
  if (![v respondsToSelector:@selector(action)]) return nil;
  return [NSString stringWithFormat:@"%@ %@ %ld", v.className, NSStringFromSelector([(NSControl *)v action]), (long)([v respondsToSelector:@selector(rowTag)] ? [(QRow *)v rowTag] : v.tag)];
}
// The first control in V that takes the keyboard (the one of that NAME, when it is given).
NSView *QKeyView(NSView *v, NSString *name) {
  for (NSView *x in v.subviews) {
    if (x.hidden) continue;
    NSView *in = x.acceptsFirstResponder && QKeyName(x) && (!name || [name isEqualToString:QKeyName(x)]) ? x : QKeyView(x, name);
    if (in) return in;
  }
  return nil;
}

static void Redraw(NSView *v) {
  [v setNeedsDisplay:YES];
  for (NSView *x in v.subviews) Redraw(x);
}

// The window of About and of How the score works: Escape closes it, as Close does.
@interface QAboutPanel : NSPanel
@end
@implementation QAboutPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)cancelOperation:(id)s { if (self.sheetParent) [self.sheetParent endSheet:self]; }
@end

@implementation QApp {
  NSTask *_lastTask;
  NSTask *_runTask;      // the script of the check or the updates now running (qac-check.sh, qac-update.sh)
  double _nextSecond;
  NSString *_lastBuilt, *_lastKey;
  BOOL _forceQuit;
  id _awake;             // held while a check or the updates run (keepAwake)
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
// Is a window of size S a short one, where the sidebar's list is tighter? A little sooner when
// someone to ask has a card under the list (never in the rail of icons).
- (BOOL)isShort:(NSSize)s { return s.height < (self.contactInfo && s.width >= 960 ? 790 : 700); }
// The sidebar's width in it: a rail of icons when it is too narrow, or too low for the words down to the version.
- (CGFloat)railFor:(NSSize)s { return s.width < 960 || s.height < 560 ? kQRailNarrow : kQRailWide; }

// The sidebar: a soft grey from the top of the window (under its buttons) to the bottom, the
// badge (the app icon) with the app's name and who made it, the pages, and at the foot who to ask
// (QacContact.m) and the version.
- (void)makeRail:(CGFloat)h {
  // In a narrow window a rail of icons (each page's name in its tooltip); in a short one the list
  // is tighter, so that "Need a hand?" and the version line keep their room (docs/DESIGN.md "Small
  // screens").
  BOOL narrow = kQRailW < kQRailWide, tight = self.railTight;
  QRail *rail = [[QRail alloc] initWithFrame:NSMakeRect(0, 0, kQRailW, h)];
  rail.autoresizingMask = NSViewHeightSizable;
  __weak QApp *me = self;
  rail.onLayout = ^{ [me placeContact]; };
  self.railView = rail;
  // the badge, under the window's buttons
  NSSize bs = narrow ? [QBadge sizeFor:18] : NSMakeSize(tight ? 46 : 54, tight ? 46 : 54);
  QBadge *badge = [[QBadge alloc] initWithFrame:NSMakeRect(narrow ? floor((kQRailW - bs.width) / 2) : 20, 54, bs.width, bs.height)];
  [rail addSubview:badge];
  CGFloat y = 54 + bs.height + (tight ? 14 : 24);
  if (!narrow) {
  // at its right the name and, just below it, who made it, the two centred on its height
  CGFloat tx = 20 + bs.width + 10, tw = kQRailW - tx - 10;
  NSTextField *n = QLine(rail, kName, QF(19, YES), QC(kQInk), tx, 54, tw, NSTextAlignmentLeft);
  NSTextField *by = QLine(rail, @"by ColinG", QF(13, YES), QC(kQGreen), tx, 54, tw, NSTextAlignmentLeft);
  [n setFrameOrigin:NSMakePoint(tx, 54 + floor((bs.height - n.frame.size.height - by.frame.size.height) / 2))];
  [by setFrameOrigin:NSMakePoint(tx, NSMaxY(n.frame))];
  // under both, across the sidebar, the tagline in two lines
  CGFloat gw = kQRailW - 18 - 12;
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.lineSpacing = 1;
  NSTextField *tag = [NSTextField wrappingLabelWithString:@""];
  tag.attributedStringValue = [[NSAttributedString alloc] initWithString:@"Helps keep this Mac up to date and teaches you to stay safe online" attributes:@{NSFontAttributeName: QF(12.5, NO), NSForegroundColorAttributeName: QC(0x667085), NSParagraphStyleAttributeName: ps}];
  tag.selectable = NO;
  tag.frame = NSMakeRect(18, 54 + bs.height + (tight ? 8 : 12), gw, ceil([tag.cell cellSizeForBounds:NSMakeRect(0, 0, gw, 1000)].height));
  [rail addSubview:tag];
  // (clear space under the tagline before the first page; a little less in a short window, so that
  // the list, "Need a hand?" and the version still fit there)
  y = NSMaxY(tag.frame) + (tight ? 20 : 42);
  }
  CGFloat bh = h < 560 ? 30 : tight ? 36 : 44;   // (on the lowest screens who to ask and the version still fit under the icons)
  self.railTraining = nil;
  self.navButtons = [NSMutableDictionary dictionary];
  // The pages that keep the Mac up to date; under the small label "TRAINING", the lessons.
  NSArray *items = @[@[@"home", @"Home"], @[@"overview", @"Last report"], @[@"updates", @"Updates"], @[@"history", @"History"], @[@"settings", @"Settings"],
                     @[@"-", @"Training"], @[@"lessons", @"Scam safety"], @[@"passwords", @"Password strength"], @[@"ai", @"Learn about AI"]];
  for (NSArray *it in items) {
    if ([it[0] isEqualToString:@"-"]) {
      if (narrow) { y += tight ? 8 : 14; continue; }   // the rail: a gap instead of the label
      // a plain label: it cannot be clicked or reached with the keyboard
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
  // at the foot: the version (the number alone in the rail), above it the studio with this version's
  // year (not in the rail), and above them who to ask
  NSTextField *st = narrow ? nil : QLine(rail, QStudioLine(QAC_RELEASE_DATE), QF(12, NO), QC(0x667085), 22, h - 24 - 16 - 18, kQRailW - 44, NSTextAlignmentLeft);
  st.autoresizingMask = NSViewMinYMargin;
  self.railStudio = st;
  NSTextField *v = narrow ? QLine(rail, QAC_VERSION, QF(11, NO), QC(0x667085), 4, h - 24 - 16, kQRailW - 8, NSTextAlignmentCenter)
                          : QLine(rail, @"Version " QAC_VERSION, QF(12, NO), QC(0x667085), 22, h - 24 - 16, kQRailW - 44, NSTextAlignmentLeft);
  v.autoresizingMask = NSViewMinYMargin;
  self.railVersion = v;
  [self placeContact];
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
  self.settingsItem.enabled = !busy;
  NSString *words = !busy ? @"" : self.checkRunning || [self.curPage isEqualToString:@"checking"] ? @"Checking your Mac. The other pages are available again when it finishes." : @"Updating. The other pages are available again when it finishes.";
  // In a short window the words take the place of the studio and the version while they show; with no room at all they are left out
  // (the page says the same).
  QSetText(self.railBusy, words, nil);
  NSRect r = self.railBusy.frame;
  r.size.height = ceil([self.railBusy.cell cellSizeForBounds:NSMakeRect(0, 0, r.size.width, 1000)].height);
  self.railBusy.frame = r;
  if (NSMaxY(r) > self.railView.bounds.size.height - 12) words = @"";
  BOOL full = words.length && !self.railBusy.hidden && NSMaxY(r) + 8 > NSMinY((self.railStudio ?: self.railVersion).frame);
  self.railStudio.hidden = full;
  self.railVersion.hidden = full;
  [self.railBusy.cell setAccessibilityElement:words.length > 0];   // (VoiceOver does not stop at no words)
  QSetText(self.railBusy, words, nil);
  [self contactBesideBusy];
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
  // About: the same sheet as the small "About" at the foot of Settings (never the standard panel)
  [appMenu addItemWithTitle:[@"About " stringByAppendingString:kName] action:@selector(aboutPressed:) keyEquivalent:@""].target = self;
  [appMenu addItem:[NSMenuItem separatorItem]];
  self.settingsItem = [appMenu addItemWithTitle:@"Settings\u2026" action:@selector(settingsPressed:) keyEquivalent:@","];
  self.settingsItem.target = self;
  [appMenu addItem:[NSMenuItem separatorItem]];
  NSApp.servicesMenu = [[NSMenu alloc] initWithTitle:@"Services"];
  [appMenu addItemWithTitle:@"Services" action:NULL keyEquivalent:@""].submenu = NSApp.servicesMenu;
  [appMenu addItem:[NSMenuItem separatorItem]];
  [appMenu addItemWithTitle:[@"Hide " stringByAppendingString:kName] action:@selector(hide:) keyEquivalent:@"h"];
  [appMenu addItemWithTitle:@"Hide Others" action:@selector(hideOtherApplications:) keyEquivalent:@"h"].keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
  [appMenu addItemWithTitle:@"Show All" action:@selector(unhideAllApplications:) keyEquivalent:@""];
  [appMenu addItem:[NSMenuItem separatorItem]];
  self.quitItem = [appMenu addItemWithTitle:[@"Quit " stringByAppendingString:kName] action:@selector(terminate:) keyEquivalent:@"q"];
  NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
  [edit addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
  [edit addItemWithTitle:@"Redo" action:@selector(redo:) keyEquivalent:@"Z"];
  [edit addItem:[NSMenuItem separatorItem]];
  [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
  [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
  [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
  [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
  NSMenu *win = [[NSMenu alloc] initWithTitle:@"Window"];
  win.autoenablesItems = NO;
  [win addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
  [win addItemWithTitle:@"Zoom" action:@selector(performZoom:) keyEquivalent:@""];
  self.closeItem = [win addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
  [win addItem:[NSMenuItem separatorItem]];
  [win addItemWithTitle:@"Bring All to Front" action:@selector(arrangeInFront:) keyEquivalent:@""];
  NSMenu *help = [[NSMenu alloc] initWithTitle:@"Help"];
  [help addItemWithTitle:@"How the score works" action:@selector(scorePressed:) keyEquivalent:@""].target = self;
  for (NSMenu *m in @[appMenu, edit, win, help]) {
    NSMenuItem *top = [[NSMenuItem alloc] init];
    top.submenu = m;
    [bar addItem:top];
  }
  [NSApp setMainMenu:bar];
  [NSApp setWindowsMenu:win];
  [NSApp setHelpMenu:help];
}
- (void)settingsPressed:(id)s {
  if (self.win.attachedSheet) return;   // (a question is waiting for its answer)
  [self.win makeKeyAndOrderFront:nil];
  [self show:@"settings"];
}

- (void)makeWindow {
  NSRect sf = [[NSScreen mainScreen] visibleFrame];
  CGFloat w = MIN(1240, sf.size.width - 40), h = MIN(820, sf.size.height - 40);
  // The green sidebar runs up under the window's buttons: the content fills the whole window and
  // the title bar is see-through, with no title in it.
  QWindow *win = [[QWindow alloc] initWithContentRect:NSMakeRect(0, 0, w, h)
                                         styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
                                           backing:NSBackingStoreBuffered defer:NO];
  self.win = win;
  self.win.title = kName;
  self.win.titleVisibility = NSWindowTitleHidden;
  self.win.titlebarAppearsTransparent = YES;
  self.win.releasedWhenClosed = NO;
  self.win.autorecalculatesKeyViewLoop = YES;   // (each page is made of new controls: Tab follows them)
  // Never brought back by macOS on the next start (with whatever page was showing).
  self.win.restorable = NO;
  // It can be made as small as 720 x 560 (half of a laptop's screen): the sidebar and the page fit
  // themselves to the room (fitWindow).
  self.win.contentMinSize = NSMakeSize(MIN(720, w), MIN(560, h));
  kQRailW = [self railFor:NSMakeSize(w, h)];
  self.railTight = [self isShort:NSMakeSize(w, h)];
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
  win.page = self.scroll;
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
  [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dayChanged:) name:NSCalendarDayChangedNotification object:nil];
  [[NSWorkspace sharedWorkspace].notificationCenter addObserver:self selector:@selector(contrastChanged:)
                                                           name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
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

// A new day (told after waking too, when it began meanwhile): "Last checked today" and the next reminder are
// written again.
- (void)dayChanged:(NSNotification *)n {
  dispatch_async(dispatch_get_main_queue(), ^{
    if (![self isBusy] && [@[@"home", @"overview", @"history"] containsObject:self.curPage]) [self rebuild];
  });
}
// Increase contrast was turned on or off: the edges are drawn darker, or as before (QacUI.m, Edge).
- (void)contrastChanged:(NSNotification *)n { Redraw(self.win.contentView); }

- (void)mainPressed:(id)s {
  if ([self.curPage isEqualToString:@"updates"]) [self updMain];
  else if ([self.curPage isEqualToString:@"checking"] && self.checkFailed) {   // Try again: the same check
    NSString *nav = self.thenNav;
    [self startCheck:self.checkAgain thenUpdates:self.thenUpdates];
    self.thenNav = nav;
    [self rebuild];
  }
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
  CGFloat rw = [self railFor:s];
  BOOL tight = [self isShort:s];
  if (rw != kQRailW || tight != self.railTight) {
    kQRailW = rw;
    self.railTight = tight;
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
  } else if ([self isBusy]) [self updateRail];   // (whether the sidebar has room for its words)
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
  self.scroll.verticalScroller.refusesFirstResponder = self.scroll.horizontalScroller.refusesFirstResponder = YES;   // (Tab goes from control to control)
  if (self.fixScroll && self.fixScroll.scrollerStyle != NSScrollerStyleLegacy) self.fixScroll.scrollerStyle = NSScrollerStyleLegacy;   // (the list in a sheet, QacFix.m)
  self.fixScroll.verticalScroller.refusesFirstResponder = YES;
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
  // (the check that ends the updates was to start in a moment: it starts now, and is not dropped)
  if (self.closePending && [self.endInfo[@"again"] boolValue]) { [self finishClose]; return; }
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
  // (a control on the page has the keyboard: the same one gets it back, or the first one of a page it opened)
  NSView *held = (NSView *)self.win.firstResponder;
  NSString *place = [held isKindOfClass:[NSView class]] && [held isDescendantOf:self.col] ? QKeyName(held) : nil;
  // (what the page follows is said again by its builder: followRow:key:; a new page or screen
  // starts with nothing waiting on the person)
  self.followView = nil;
  self.followKey = nil;
  if (self.entering) { self.followPaused = NO; self.followUserAt = 0; self.followEndDone = NO; }
  for (NSView *v in [self.col.subviews copy]) [v removeFromSuperview];
  self.col.frame = NSMakeRect(self.col.frame.origin.x, kQTop, QW, 100);
  // (these two pages fill the bar themselves: a button that is hidden, even for a moment, loses the keyboard)
  if (![@[@"checking", @"updates"] containsObject:p]) [self hideBar];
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
  if (place) [self.win makeFirstResponder:QKeyView(self.col, same ? place : nil)];
  if (same) {
    CGFloat maxY = MAX(0, self.doc.frame.size.height - self.scroll.contentView.bounds.size.height);
    [self.scroll.contentView scrollToPoint:NSMakePoint(0, MIN(keep, maxY))];
    [self.scroll reflectScrolledClipView:self.scroll.contentView];
  } else {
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
    if (!fromHome && [self.model[@"changes"] isKindOfClass:NSDictionary.class]) { self.curPage = @"overview"; [self goUpdates]; return; }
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
  [self newModelPage];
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
  NSMutableArray *args = [NSMutableArray arrayWithObjects:self.resDir, self.runDir, self.dataDir, [NSString stringWithFormat:@"%d", self.myPid],
    [NSString stringWithFormat:@"--check=%@", [self checkFolders].lastObject], nil];
  if (self.updDry) [args addObject:@"--dry-run"];
  _runTask = [self spawnScript:[self.resDir stringByAppendingPathComponent:@"qac/mac/qac-update.sh"] args:args extraEnv:@{}];
  self.curPage = @"updates";
  [self rebuild];
}

// Leaves the update page before the work started (what was gathered is dropped), or after it ended.
- (void)cancelUpdates {
  [self stopRun];
  self.updActive = NO;
  self.updWorking = NO;
  self.updEnded = NO;
  self.closePending = NO;
}
// Ends the script now running. (Not one that ended: its number may be another program's by now. One that gave its last
// line is saving its log, and ends by itself.)
- (void)stopRun {
  if (_runTask.isRunning && !self.updEnded) kill(_runTask.processIdentifier, SIGTERM);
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

// The Mac does not go to sleep by itself while a check or the updates run (its screen may go dark).
- (void)keepAwake {
  BOOL run = self.checkRunning || (self.updWorking && !self.updEnded);
  if (run && !_awake) _awake = [[NSProcessInfo processInfo] beginActivityWithOptions:NSActivityUserInitiated reason:@"A check or updates are running"];
  else if (!run && _awake) { [[NSProcessInfo processInfo] endActivity:_awake]; _awake = nil; }
}

- (void)tick {
  [self readProgress];
  [self checkRunGone];
  [self keepAwake];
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
  NSString *file = [self.dataDir stringByAppendingPathComponent:@"settings.json"], *msg;
  NSString *(^json)(BOOL) = ^(BOOL on) { return [QJSON(@{@"reminder": @(on), @"reminderEvery": every, @"reminderDay": @(day), @"reminderWeekday": @(wd)}) stringByAppendingString:@"\n"]; };
  BOOL saved = QWriteFile(file, json(rem)), ok = saved && [self putReminder:rem every:every day:day weekday:wd];
  if (saved && !ok && rem) QWriteFile(file, json(NO));   // (macOS did not take it: the switch goes back to off)
  NSString *wdName = @[@"Monday", @"Tuesday", @"Wednesday", @"Thursday", @"Friday", @"Saturday", @"Sunday"][wd - 1];
  if (!ok) {
    msg = @"The change could not be saved. Please try again.";
    if (saved && rem) {
      msg = @"The reminder could not be turned on. Restart your Mac, then try again.";
      if (@available(macOS 13.0, *)) msg = @"The reminder could not be turned on. Open System Settings > General > Login Items and allow Guard & Guide, then turn it on here again.";
    }
  } else if (!rem) msg = @"Saved. The reminder is off.";
  else if ([every isEqualToString:@"day"]) msg = @"Saved. Every day at 10:00 AM, you will be reminded if your Mac has not been checked that day.";
  else if ([every isEqualToString:@"week"]) msg = [NSString stringWithFormat:@"Saved. Every %@ at 10:00 AM, you will be reminded if your last check is 6 days old or more.", wdName];
  else msg = [NSString stringWithFormat:@"Saved. On day %d of each month, you will be reminded if your last check is 25 days old or more.", day];
  self.saveNote = msg;
  self.saveFailed = !ok;
  if (![self.curPage isEqualToString:@"settings"]) return;
  [self rebuild];
  [self announce:msg];
}

// The LaunchAgent written, or removed, by reminder.sh; NO when that failed.
- (BOOL)putReminder:(BOOL)rem every:(NSString *)every day:(int)day weekday:(int)wd {
  NSString *script = [self.resDir stringByAppendingPathComponent:@"qac/mac/reminder.sh"];
  NSTask *t = [[NSTask alloc] init];
  t.arguments = rem ? @[script, @"on", [[NSBundle mainBundle] bundlePath], [NSString stringWithFormat:@"%d", day], every, [NSString stringWithFormat:@"%d", wd]] : @[script, @"off"];
  NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
  NSString *ag = [self envVal:@"QAC_AGENTS_DIR"];
  if (ag.length) env[@"QAC_AGENTS_DIR"] = ag;
  t.environment = env;
  t.standardOutput = [NSFileHandle fileHandleWithNullDevice];
  t.standardError = [NSFileHandle fileHandleWithNullDevice];
  if (!QLaunch(t, @"/bin/bash")) return NO;
  [t waitUntilExit];
  return t.terminationStatus == 0;
}

// VoiceOver says T: a note that just appeared on the page.
- (void)announce:(NSString *)t {
  NSAccessibilityPostNotificationWithUserInfo(self.win, NSAccessibilityAnnouncementRequestedNotification,
    @{NSAccessibilityAnnouncementKey: t, NSAccessibilityPriorityKey: @(NSAccessibilityPriorityHigh)});
}

// About's first line: "Version X.Y.Z, released D Month YYYY" (the date in English whatever
// the Mac's language); just "Version X.Y.Z" when QAC_RELEASE_DATE is missing or not a real day.
static NSString *QAboutVersion(NSString *day) {
  NSString *v = @"Version " QAC_VERSION;
  if (![day isKindOfClass:[NSString class]] || day.length != 10) return v;
  NSDateFormatter *fi = [[NSDateFormatter alloc] init];
  fi.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  fi.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
  fi.dateFormat = @"yyyy-MM-dd";
  fi.lenient = NO;
  NSDate *d = [fi dateFromString:day];
  if (!d || ![[fi stringFromDate:d] isEqualToString:day]) return v;
  NSDateFormatter *fo = [[NSDateFormatter alloc] init];
  fo.locale = fi.locale;
  fo.timeZone = fi.timeZone;
  fo.dateFormat = @"d MMMM yyyy";
  return [NSString stringWithFormat:@"%@, released %@", v, [fo stringFromDate:d]];
}

// A centred line (or lines) of the About sheet, W wide at Y: plain text, never a link.
static NSTextField *AboutLine(NSView *v, NSString *s, NSFont *f, NSColor *c, CGFloat y, CGFloat w) {
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.alignment = NSTextAlignmentCenter;
  ps.lineSpacing = round(f.pointSize * 0.28);
  NSTextField *t = [NSTextField wrappingLabelWithString:@""];
  t.selectable = NO;
  t.alignment = NSTextAlignmentCenter;
  t.attributedStringValue = [[NSAttributedString alloc] initWithString:s attributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps}];
  NSSize sz = [t.cell cellSizeForBounds:NSMakeRect(0, 0, w, 100000)];
  t.frame = NSMakeRect(24, y, w, ceil(sz.height));
  [v addSubview:t];
  return t;
}

// About: the app's icon and name, its version (the app's own, never typed in) and release day, what
// it does, that the checks stay on this Mac, that it sells nothing and calls no one, what it is not,
// its licence (plain words, no link), and on two lines of their own, a little apart, who made it
// (names only, never a link), with Close. Its own small sheet, so that every line is centred on
// every macOS (an alert's words are not, before macOS 11). From the small "About" at the foot of
// Settings and from the app menu. No email, phone or web address.
- (void)aboutPressed:(id)s {
  if (!self.win || self.win.attachedSheet) return;
  [self.win makeKeyAndOrderFront:nil];
#ifdef QAC_RELEASE_DATE
  NSString *line = QAboutVersion(QAC_RELEASE_DATE);
#else
  NSString *line = QAboutVersion(nil);
#endif
  NSArray *texts = @[[kName stringByAppendingString:@" for Mac"], line, @"Checks this Mac, helps keep it up to date, and teaches how to stay safe online.",
                     @"Your checks stay on this Mac. They are never sent anywhere.",
                     @"It has no ads and nothing to buy. No one from Guard & Guide will ever call you.",
                     @"It works with the protection this Mac already has. It is not an antivirus, and it is not made by Apple.",
                     @"Free to use and share, under the MIT License.", @"Made by ColinG", @"Craft and Logic Studio"];
  CGFloat w = 380, iw = w - 48;
  QFlip *v = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, w, 400)];
  NSImageView *icon = [NSImageView imageViewWithImage:[NSApp applicationIconImage]];
  icon.imageScaling = NSImageScaleProportionallyUpOrDown;
  icon.frame = NSMakeRect(floor((w - 64) / 2), 28, 64, 64);
  [icon.cell setAccessibilityElement:NO];
  [v addSubview:icon];
  NSTextField *t0 = AboutLine(v, texts[0], QSignFont(20), QC(kQInk), 104, iw);
  NSTextField *t1 = AboutLine(v, texts[1], QF(13, NO), QC(kQText3), NSMaxY(t0.frame) + 4, iw);
  NSTextField *t2 = AboutLine(v, texts[2], QF(14, NO), QC(kQText2), NSMaxY(t1.frame) + 16, iw);
  NSTextField *t3 = AboutLine(v, texts[3], QF(14, NO), QC(kQText2), NSMaxY(t2.frame) + 10, iw);
  NSTextField *t4 = AboutLine(v, texts[4], QF(14, NO), QC(kQText2), NSMaxY(t3.frame) + 10, iw);
  NSTextField *t5 = AboutLine(v, texts[5], QF(14, NO), QC(kQText2), NSMaxY(t4.frame) + 10, iw);
  NSTextField *t6 = AboutLine(v, texts[6], QF(13, NO), QC(kQText3), NSMaxY(t5.frame) + 10, iw);
  NSTextField *t7 = AboutLine(v, texts[7], QF(14, YES), QC(kQText2), NSMaxY(t6.frame) + 20, iw);
  NSTextField *t8 = AboutLine(v, texts[8], QF(13, NO), QC(kQText4), NSMaxY(t7.frame) + 3, iw);
  self.aboutCredit = t8;
  QButton *b = QBtn(v, @"Close", 0, self, @selector(aboutClose:), 0, NSMaxY(t8.frame) + 22);
  [b setFrameOrigin:NSMakePoint(floor((w - b.frame.size.width) / 2), b.frame.origin.y)];
  b.keyEquivalent = @"\r";
  v.frame = NSMakeRect(0, 0, w, NSMaxY(b.frame) + 24);
  [self openSheet:v name:[@"About " stringByAppendingString:kName] texts:texts];
}
- (void)aboutClose:(id)s { if (self.aboutSheet) [self.win endSheet:self.aboutSheet]; }
// V in a small sheet of the app's own; TEXTS are its words, for a test.
- (void)openSheet:(NSView *)v name:(NSString *)name texts:(NSArray *)texts {
  QAboutPanel *p = [[QAboutPanel alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
  p.backgroundColor = [NSColor whiteColor];
  p.contentView = v;
  [p setAccessibilityLabel:name];
  self.aboutSheet = p;
  self.aboutTexts = texts;
  __weak QApp *me = self;
  [self.win beginSheet:p completionHandler:^(NSModalResponse r) { me.aboutSheet = nil; me.aboutTexts = nil; me.aboutCredit = nil; }];
}

// How the score works: from the small button under the report's score, and from the Help menu.
- (void)scorePressed:(id)s {
  if (!self.win || self.win.attachedSheet) return;
  [self.win makeKeyAndOrderFront:nil];
  NSArray *texts = @[@"How the score works", @"The score is Guard & Guide's own. It does not come from Apple.",
                     @"Everything that could be checked counts: good counts in full, needs a look counts half, and to fix counts nothing. Security updates, virus protection and a healthy drive count most, and a serious problem with one of them keeps the score low until it is fixed. Optional steps, and things that are only good to know, never count.",
                     @"A: 90 to 100. B: 80 to 89. C: 65 to 79. D: 50 to 64. F: below 50."];
  CGFloat w = 520, iw = w - 64;
  QFlip *v = [[QFlip alloc] initWithFrame:NSMakeRect(0, 0, w, 400)];
  CGFloat y = NSMaxY(QText(v, texts[0], QSignFont(22), QC(kQInk), 32, 28, iw).frame) + 14;
  for (NSUInteger i = 1; i < texts.count - 1; i++) y = NSMaxY(QText(v, texts[i], QF(15, NO), QC(kQText2), 32, y, iw).frame) + 12;
  NSArray *grades = [[texts.lastObject stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"."]] componentsSeparatedByString:@". "];
  CGFloat cell = (iw - 6 * (grades.count - 1)) / grades.count;
  for (NSUInteger i = 0; i < grades.count; i++) {
    NSArray *pair = [grades[i] componentsSeparatedByString:@": "];
    QCard *tile = QMakeCard(v, y + 4, cell, 0xEFF6F5, 0xEFF6F5);
    tile.radius = 8;
    tile.frame = NSMakeRect(32 + (cell + 6) * i, y + 4, cell, 64);
    QLine(tile, pair.firstObject, QSignFont(20), QC(kQDeep), 0, 7, cell, NSTextAlignmentCenter);
    QLine(tile, [pair.lastObject stringByReplacingOccurrencesOfString:@" to " withString:@"\u2013"], QF(14, NO), QC(kQText2), 0, 35, cell, NSTextAlignmentCenter);
    [tile setAccessibilityElement:YES];   // (read as one, not the letter and then its range)
    [tile setAccessibilityRole:NSAccessibilityStaticTextRole];
    [tile setAccessibilityValue:grades[i]];
    [tile setAccessibilityChildren:@[]];
  }
  y += 74;
  QButton *b = QBtn(v, @"Close", 0, self, @selector(aboutClose:), 0, y + 10);
  [b setFrameOrigin:NSMakePoint(w - 32 - b.frame.size.width, b.frame.origin.y)];
  b.keyEquivalent = @"\r";
  v.frame = NSMakeRect(0, 0, w, NSMaxY(b.frame) + 28);
  [self openSheet:v name:texts[0] texts:texts];
}

// Settings > Uninstall: the uninstaller the installer keeps in the data folder. This app asks the
// whole question first (and Cancel changes nothing, with the app still open); the uninstaller is
// then told the answer, so it asks nothing more, and this app closes (the uninstaller removes it).
- (void)uninstallPressed:(id)s {
  NSString *script = [self.dataDir stringByAppendingPathComponent:@"uninstall-qac-mac.sh"];
  if (!QExists(script)) return;
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = [NSString stringWithFormat:@"Uninstall %@?", kName];
  a.informativeText = @"This removes the app and its reminder from this Mac. If other people use this Mac, the app goes for them too; their reminder and past checks stay in their own accounts.\n\nDo you want to keep your past computer checks, in case you install it again later?";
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

- (NSSavePanel *)reportPanel:(NSDictionary *)report {
  NSSavePanel *panel = [NSSavePanel savePanel];
  panel.nameFieldStringValue = QReportFileName(report);
  panel.directoryURL = [[NSFileManager defaultManager] URLsForDirectory:NSDownloadsDirectory inDomains:NSUserDomainMask].firstObject;
  panel.allowedFileTypes = @[@"pdf"];
  panel.allowsOtherFileTypes = NO;
  panel.canCreateDirectories = YES;
  return panel;
}
- (void)saveReportNow { [self saveReportForPrinting:NO]; }
- (void)saveReportForPrinting:(BOOL)print {
  NSDictionary *report = self.model;
  if ([self.curPage isEqualToString:@"historydetail"]) {
    NSArray *history = self.model[@"history"];
    if (self.histIndex < 0 || self.histIndex >= (NSInteger)history.count) return;
    NSString *at = QStr(history[self.histIndex][@"at"]);
    if (!at.length) return;
    report = [self modelWithChecksUpTo:at];
  }
  if (![report[@"score"] isKindOfClass:NSNumber.class]) {
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = @"There is no report to save yet";
    a.informativeText = @"Check your Mac first. The report shows what the check found.";
    [a addButtonWithTitle:@"OK"];
    [a beginSheetModalForWindow:self.win completionHandler:nil];
    return;
  }
  NSString *testTo = [self envVal:@"QAC_TEST_SAVE_TO"];
  if (testTo.length) { [QReportData(report) writeToFile:testTo atomically:YES]; return; }
  NSSavePanel *panel = [self reportPanel:report];
  if (print) panel.message = @"The report will open after you save it. Choose Print to print a copy.";
  [panel beginSheetModalForWindow:self.win completionHandler:^(NSModalResponse r) {
    if (r != NSModalResponseOK || !panel.URL.isFileURL) return;
    if (![panel.URL.pathExtension.lowercaseString isEqualToString:@"pdf"]) {
      NSAlert *a = [NSAlert new];
      a.messageText = @"Choose a file name ending in .pdf.";
      [a runModal];
      return;
    }
    if (![QReportData(report) writeToURL:panel.URL atomically:YES]) {
      NSAlert *a = [[NSAlert alloc] init];
      a.messageText = @"The report could not be saved there";
      a.informativeText = @"Please try another folder.";
      [a addButtonWithTitle:@"OK"];
      [a beginSheetModalForWindow:self.win completionHandler:nil];
    } else if (print && ![NSWorkspace.sharedWorkspace openURL:panel.URL]) {
      NSAlert *a = [NSAlert new];
      a.messageText = @"Report saved";
      a.informativeText = [NSString stringWithFormat:@"Open %@ and choose Print.",panel.URL.path];
      [a beginSheetModalForWindow:self.win completionHandler:nil];
    }
  }];
}

// ------------------------------------------------------------------ the reminder
// The LaunchAgent (reminder.sh) starts the app's program with --reminder: a process of its own, with no window or
// Dock icon. It ends at once when the reminder was turned off (in case the LaunchAgent could not be removed) or
// the Mac was checked recently (QRecentCheck); otherwise it shows the notice, over the other windows. Check now
// goes to the app that is open, or opens it: this process never becomes the app, because launchd ends it when the
// reminder is changed. With --check-only (tests) nothing shows: 10 when the notice would, else 0.
- (int)remind {
  [self findPlaces];
  if (![self remindNow]) return 0;
  if ([[[NSProcessInfo processInfo] arguments] containsObject:@"--check-only"]) return 10;
  [NSApplication sharedApplication];
  [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
  [NSApp finishLaunching];   // (without it VoiceOver finds nothing in the notice)
  NSModalResponse r = [self remindNotice];
  if (r == NSAlertFirstButtonReturn || r == NSModalResponseAbort) [self openApp:r == NSAlertFirstButtonReturn];
  return 0;
}
// The reminder is on, and the Mac was not checked recently.
- (BOOL)remindNow {
  NSDictionary *st = [self settingsDict];
  return [st[@"reminder"] boolValue] && !QRecentCheck(st[@"reminderEvery"], [self lastCheckDate], [NSDate date]);
}

// Its words, as in the Windows app. (It never shows on the day of a check: "yesterday" is the least.)
- (NSString *)remindText {
  NSInteger days = [self daysSinceCheck];
  return [NSString stringWithFormat:@"It takes a few minutes. Checking does not change your programs, files or settings.\n\n%@\n\nTo change or turn off this reminder, open Settings in the app.",
    days < 0 ? @"Your Mac has not been checked yet." : days <= 1 ? @"Your last check was yesterday." : [NSString stringWithFormat:@"Your last check was %ld days ago.", (long)days]];
}

- (NSModalResponse)remindNotice {
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = @"Time to check your computer";
  a.informativeText = [self remindText];
  [a addButtonWithTitle:@"Check now"];
  [a addButtonWithTitle:@"Not now"];
  a.window.preventsApplicationTerminationWhenModal = NO;   // (not answered, it never holds up a restart)
  [[NSAppleEventManager sharedAppleEventManager] setEventHandler:self andSelector:@selector(reopened:reply:) forEventClass:kCoreEventClass andEventID:kAEReopenApplication];
  // It can stay open for days. Once a minute it looks again: when the Mac was checked, or the reminder turned off,
  // it goes, as with Not now; when another day has passed, its words say so.
  __block BOOL gone = NO;
  NSTimer *look = [NSTimer timerWithTimeInterval:60 repeats:YES block:^(NSTimer *t) {
    gone = ![self remindNow];
    if (gone) [NSApp abortModal];
    else if (![a.informativeText isEqualToString:[self remindText]]) a.informativeText = [self remindText];
  }];
  [[NSRunLoop currentRunLoop] addTimer:look forMode:NSModalPanelRunLoopMode];
  [NSApp activateIgnoringOtherApps:YES];
  NSModalResponse r = [a runModal];
  [look invalidate];
  return gone ? NSAlertSecondButtonReturn : r;
}
// The person opens the app while the notice waits: macOS takes this process for it, so the notice goes and the app opens.
- (void)reopened:(id)event reply:(id)reply { [NSApp abortModal]; }

// The app that is open comes to the front, or else it is opened; with CHECK it starts a check.
- (void)openApp:(BOOL)check {
  NSBundle *b = [NSBundle mainBundle];
  for (NSRunningApplication *r in [NSRunningApplication runningApplicationsWithBundleIdentifier:b.bundleIdentifier]) {
    if (r.processIdentifier == getpid() || ![r.bundleURL.path.stringByResolvingSymlinksInPath isEqualToString:b.bundlePath.stringByResolvingSymlinksInPath]) continue;
    if (@available(macOS 14.0, *)) [NSApp yieldActivationToApplication:r];
    if (check) [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kCheckNow object:b.bundlePath.stringByResolvingSymlinksInPath userInfo:nil deliverImmediately:YES];
    else [r activateWithOptions:NSApplicationActivateIgnoringOtherApps];
    return;
  }
  NSTask *t = [[NSTask alloc] init];
  t.arguments = [@[@"-n", @"-a", b.bundlePath] arrayByAddingObjectsFromArray:check ? @[@"--args", @"--check"] : @[]];   // (-n: this process is a copy of the app too)
  if (QLaunch(t, @"/usr/bin/open")) [t waitUntilExit];
}
// ...and the app that is open:
- (void)checkNow:(NSNotification *)n {
  [NSApp activateIgnoringOtherApps:YES];
  [self.win makeKeyAndOrderFront:nil];
  if (!self.win.attachedSheet) [self startCheck:NO thenUpdates:NO];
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
//   about   open the About sheet (state: its about= and aboutcredit= lines; answer 1 closes it)   score   How the score works
//   savecontact NAME|EMAIL    removecontact   (Settings > Who to ask for help; state: its contact= lines)
//   scroll Y  (as the person scrolling: work in progress stops following until its row is back in view, or 15 s)
//   detail N (a History entry)    open N (a Full report row, again to close)
//   fix ID   press the button on that problem of the report    fixpick N act|keep   fixgo   fixcancel   fixagain   fixkeep
//     in its sheet: the choice of line N (from 0), the main button, Escape, Show it again, Skip this one (state: its fix= lines)
//   lesson ID STEP (STEP from 0, or done: finish the lesson)  lessonpick N (from 0)  lessonnext  lessonback  lessontab
//   state   write state.txt (with the window number a picture is taken of from outside)    quit
//     (its follow= line: what the page follows, paused, seconds since the person scrolled, the
//     scroll offset and the part of the page in view, the followed row)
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
    if ([self contactTest:s]) continue;
    if ([self fixTest:s]) continue;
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
      if (p.count == 2 && self.sysOn) { self.sysOn[p[0]] = @([p[1] isEqualToString:@"on"]); [self applyBrewChoice]; [self rebuild]; }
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
    else if ([s isEqualToString:@"about"]) [self aboutPressed:nil];
    else if ([s isEqualToString:@"score"]) [self scorePressed:nil];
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
    } else if ([s isEqualToString:@"state"]) {
      NSMutableString *o = [NSMutableString string];
      [o appendFormat:@"win=%ld\npage=%@\nbusy=%d\ncheck=%d\nupd=%d working=%d ended=%d saved=%d dry=%d\nscreen=%@\nrun=%@\n",
        (long)self.win.windowNumber, self.curPage, [self isBusy], self.checkRunning, self.updActive, self.updWorking, self.updEnded, self.updSaved, self.updDry, self.updScreen ?: @"", self.runDir ?: @""];
      [o appendFormat:@"col=%.0f rail=%.0f\n", QW, kQRailW];
      NSResponder *fr1 = self.win.firstResponder;
      [o appendFormat:@"awake=%d keys=%@ %@\n", _awake != nil, fr1.className, fr1 == self.win ? @"" : [fr1 isKindOfClass:[NSButton class]] ? [(NSButton *)fr1 title] : [(NSView *)fr1 accessibilityLabel] ?: @""];
      [o appendFormat:@"score=%@\nprograms=%lu tasks=%lu\nbar=%@ | %@ | %@\n", QStr(self.model[@"score"]), (unsigned long)self.programs.count, (unsigned long)self.tasks.count,
        self.barText.stringValue, self.b1.hidden ? @"-" : self.b1.title, self.b2.hidden ? @"-" : self.b2.title];
      for (NSDictionary *k in self.tasks) [o appendFormat:@"task %@ [%@] %@\n", k[@"title"], k[@"state"], k[@"detail"] ?: @""];
      for (NSDictionary *p in self.programs) [o appendFormat:@"program %@ action=%@\n", p[@"name"], p[@"action"]];
      if (self.updActive) [o appendFormat:@"filter=%@\n", self.filter ?: @""];
      if ([self.curPage isEqualToString:@"passwords"]) [o appendString:[self pwState]];
      if ([self.curPage isEqualToString:@"lessons"]) [o appendString:[self lessonState]];
      [o appendString:[self contactState]];
      [o appendString:[self fixState]];
      if (self.fixSheet) [self appendTexts:self.fixSheet.contentView to:o];
      if (self.aboutSheet) {   // its words and button; whether the credit line is centred in the sheet
        NSRect cf = self.aboutCredit.frame;
        CGFloat sw = self.aboutSheet.contentView.bounds.size.width;
        NSParagraphStyle *ps = [self.aboutCredit.attributedStringValue attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
        [o appendFormat:@"about=%@ | Close\naboutcredit=centred=%d x=%.0f w=%.0f sheet=%.0f\n", [self.aboutTexts componentsJoinedByString:@" | "],
          ps.alignment == NSTextAlignmentCenter && fabs(NSMidX(cf) - sw / 2) < 1, cf.origin.x, cf.size.width, sw];
      }
      [o appendFormat:@"open=%@\n", [[self.openRows allObjects] componentsJoinedByString:@","] ?: @""];
      // the words on the page, top to bottom (not on the Passwords page, which may show what was typed)
      if (![self.curPage isEqualToString:@"passwords"]) [self appendTexts:self.col to:o];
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
  if (_runTask.isRunning) {
    [self stopRun];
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

- (void)findPlaces {
  self.resDir = [[NSBundle mainBundle] resourcePath];
  self.envText = QReadFile([self.resDir stringByAppendingPathComponent:@"qac-env.txt"]) ?: @"";
  NSString *d = [self envVal:@"QAC_DATA_DIR"];
  self.dataDir = d.length ? d : [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Guard and Guide"];
}

// An earlier version was replaced from another account of this Mac: this account's checks and settings are still
// in the folder of that version's name. The folder is taken over, and the reminder written again for this app (its
// uninstaller goes: it is for the old app). Never through a link, and never when there is a folder already.
- (void)takeOldData {
  NSFileManager *fm = [NSFileManager defaultManager];
  if ([fm attributesOfItemAtPath:self.dataDir error:nil]) return;
  for (NSString *n in @[@"QAC Mac Guardian", @"QAC Mac Updater"]) {
    NSString *old = [[self.dataDir stringByDeletingLastPathComponent] stringByAppendingPathComponent:n];
    if (![[fm attributesOfItemAtPath:old error:nil].fileType isEqualToString:NSFileTypeDirectory]) continue;
    if (![fm moveItemAtPath:old toPath:self.dataDir error:nil]) return;
    [fm removeItemAtPath:[self.dataDir stringByAppendingPathComponent:@"uninstall-qac-mac.sh"] error:nil];
    NSDictionary *st = [self settingsDict];
    [self saveReminder:[st[@"reminder"] boolValue] every:st[@"reminderEvery"] day:[st[@"reminderDay"] intValue] weekday:[st[@"reminderWeekday"] intValue]];
    if (!self.saveFailed) self.saveNote = nil;   // (Settings speaks only of what went wrong)
    return;
  }
}

// Does a script still run in DIR, the work folder of an app that was ended roughly? (The update step finishes the
// program it is at, then saves its log.)
- (BOOL)runsIn:(NSString *)dir {
  for (NSString *d in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil]) {
    int pid = [QReadFile([NSString stringWithFormat:@"%@/%@/wrapper.pid", dir, d]) intValue];
    if (pid > 1 && kill(pid, 0) == 0) return YES;
  }
  return NO;
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
  self.myPid = [[NSProcessInfo processInfo] processIdentifier];
  [self findPlaces];
  [self takeOldData];
  // leftover work folders of an app that was ended roughly
  NSString *tmp = NSTemporaryDirectory();
  for (NSString *x in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:tmp error:nil]) {
    if (![x hasPrefix:@"qac-mac-"]) continue;
    NSString *dir = [tmp stringByAppendingPathComponent:x];
    int pid = [[x substringFromIndex:8] intValue];
    if (pid > 1 && kill(pid, 0) != 0 && ![self runsIn:dir]) [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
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
  BOOL check = [[[NSProcessInfo processInfo] arguments] containsObject:@"--check"];   // (the reminder's Check now)
  [[NSDistributedNotificationCenter defaultCenter] addObserver:self selector:@selector(checkNow:) name:kCheckNow object:[NSBundle mainBundle].bundlePath.stringByResolvingSymlinksInPath];
  self.contactInfo = [self readContact];
  [self makeMenus];
  [self makeWindow];
  // The window shows at once ("Getting your report ready"); the saved checks are read and the
  // report made as soon as it is on screen.
  self.curPage = @"loading";
  [self rebuild];
  [self.win displayIfNeeded];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    [self loadModel];
    if (check) [self startCheck:NO thenUpdates:NO];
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
  if (argc >= 2 && strcmp(argv[1], "--login-items") == 0) return QLoginItems(argc, argv);
  @autoreleasepool {
    QApp *d = [[QApp alloc] init];
    if (argc >= 2 && strcmp(argv[1], "--reminder") == 0) return [d remind];
    NSApplication *app = [NSApplication sharedApplication];
    [app setActivationPolicy:NSApplicationActivationPolicyRegular];
    app.delegate = d;
    [app run];
  }
  return 0;
}
