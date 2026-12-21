// QAC Mac Guardian: the Overview, History, Settings and Checking pages, in the QAC look (the score
// as a ring, cards, line icons; docs/DESIGN.md). All drawn natively.
#import "Qac.h"

// ---- Settings > "Who to ask for help": a box for one line of plain text
// What may be typed: one line (a pasted line break becomes a space), 60 characters at most.
@interface QMaxLen : NSFormatter
@end
@implementation QMaxLen
- (NSString *)stringForObjectValue:(id)o { return [o isKindOfClass:[NSString class]] ? o : @""; }
- (BOOL)getObjectValue:(id *)o forString:(NSString *)s errorDescription:(NSString **)e { if (o) *o = s ?: @""; return YES; }
- (BOOL)isPartialStringValid:(NSString *)s newEditingString:(NSString **)ns errorDescription:(NSString **)e {
  NSString *t = [[s componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@" "];
  if (t.length > 60) t = [t substringToIndex:[t rangeOfComposedCharacterSequenceAtIndex:60].location];
  if ([t isEqualToString:s]) return YES;
  if (ns) *ns = t;
  return NO;
}
@end
// The box's frame (as the Password strength page's): white, rounded, green while typing in it.
@interface QFieldBox : NSView
@property (nonatomic) BOOL focused;
@end
@implementation QFieldBox
- (BOOL)isFlipped { return YES; }
- (void)setFocused:(BOOL)f { _focused = f; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)r {
  CGFloat in = _focused ? 1 : 0.5;
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, in, in) xRadius:10 yRadius:10];
  [[NSColor whiteColor] setFill];
  [p fill];
  p.lineWidth = _focused ? 2 : 1;
  [(_focused ? QC(kQGreen) : QC(0xD0D5DD)) setStroke];
  [p stroke];
}
- (void)mouseDown:(NSEvent *)e {
  for (NSView *v in self.subviews) if ([v acceptsFirstResponder]) { [self.window makeFirstResponder:v]; return; }
}
@end
@interface QBoxField : NSTextField
@end
@implementation QBoxField
- (BOOL)becomeFirstResponder {
  BOOL ok = [super becomeFirstResponder];
  if (ok && [self.superview isKindOfClass:[QFieldBox class]]) ((QFieldBox *)self.superview).focused = YES;
  return ok;
}
- (void)textDidEndEditing:(NSNotification *)n {
  [super textDidEndEditing:n];
  if ([self.superview isKindOfClass:[QFieldBox class]]) ((QFieldBox *)self.superview).focused = NO;
}
@end
// A box with VALUE in it, W wide and 40 tall at X, Y; Return in it presses ACTION.
static NSTextField *HelperBox(NSView *parent, NSString *value, NSString *label, CGFloat x, CGFloat y, CGFloat w, id target, SEL action) {
  QFieldBox *box = [[QFieldBox alloc] initWithFrame:NSMakeRect(x, y, w, 40)];
  [parent addSubview:box];
  NSTextField *f = [[QBoxField alloc] initWithFrame:NSZeroRect];
  f.formatter = [[QMaxLen alloc] init];
  f.font = QF(15, NO);
  f.textColor = QC(kQInk);
  f.bezeled = NO;
  f.bordered = NO;
  f.drawsBackground = NO;
  f.focusRingType = NSFocusRingTypeNone;
  f.allowsEditingTextAttributes = NO;
  f.importsGraphics = NO;
  f.cell.scrollable = YES;
  f.cell.wraps = NO;
  f.cell.usesSingleLineMode = YES;
  f.cell.sendsActionOnEndEditing = NO;
  f.target = target;
  f.action = action;
  f.stringValue = value ?: @"";
  [f setAccessibilityLabel:label];
  CGFloat fh = ceil([f.cell cellSizeForBounds:NSMakeRect(0, 0, w - 28, 100)].height);
  f.frame = NSMakeRect(14, floor((40 - fh) / 2), w - 28, fh);
  [box addSubview:f];
  return f;
}

static NSString *KindLabel(NSString *k, NSString *verdict) {
  if ([k isEqualToString:@"pup"]) return @"Unwanted";
  if ([k isEqualToString:@"remote"]) return @"Remote access";
  if ([k isEqualToString:@"old"]) return [verdict isEqualToString:@"update"] ? @"Old version" : @"Outdated";
  if ([k isEqualToString:@"unknown"]) return @"Unknown maker";
  if ([k isEqualToString:@"flag"]) return [verdict isEqualToString:@"remove"] ? @"Not needed" : @"Look into it";
  return @"";
}

// How bad the worst of some items is: fail, warn or pass (what is only to know counts as pass).
static NSString *Worst(NSArray *items) {
  NSString *w = @"pass";
  for (NSDictionary *it in items) {
    NSString *s = QStr(it[@"status"]);
    if ([s isEqualToString:@"fail"]) return @"fail";
    if ([s isEqualToString:@"warn"]) w = @"warn";
  }
  return w;
}
// How bad a status is, for the Storage tile: fail, then warn, then not known, then fine.
static NSInteger StatusRank(NSString *s) {
  if ([s isEqualToString:@"fail"]) return 3;
  if ([s isEqualToString:@"warn"]) return 2;
  if ([s isEqualToString:@"unknown"]) return 1;
  return 0;
}
// Whether any of some items could not be checked.
static BOOL HasUnknown(NSArray *items) {
  for (NSDictionary *it in items) if ([QStr(it[@"status"]) isEqualToString:@"unknown"]) return YES;
  return NO;
}
// The title of the first item with the status ST (the model's own words for what is wrong).
static NSString *WorstTitle(NSArray *items, NSString *st) {
  for (NSDictionary *it in items) if ([QStr(it[@"status"]) isEqualToString:st] && QStr(it[@"title"]).length) return QStr(it[@"title"]);
  return @"Needs your attention";
}
// A problem in a tile's own words, as the Windows app: its title ("Low on disk space"), or for
// waiting updates how many ("3 updates waiting"). Never a vaguer word than the chip beside it.
static NSString *TileWords(NSDictionary *it) {
  if ([QStr(it[@"id"]) isEqualToString:@"updates-pending"] && QStr(it[@"detail"]).length) return QStr(it[@"detail"]);
  if (QStr(it[@"title"]).length) return QStr(it[@"title"]);
  return [QStr(it[@"status"]) isEqualToString:@"fail"] ? @"Problem found" : @"Needs a look";
}
// The other problems in a tile, so none hides behind the one it names, as the Windows app:
// "Also: Low on disk space", "Also: Firewall is off and 2 more". Waiting updates come first.
static NSString *AlsoText(NSArray *bad, NSDictionary *shown) {
  NSMutableArray *rest = [NSMutableArray array];
  for (NSDictionary *it in bad) if (it != shown && ![QStr(it[@"id"]) isEqualToString:QStr(shown[@"id"])]) {
    if ([QStr(it[@"id"]) isEqualToString:@"updates-pending"]) [rest insertObject:it atIndex:0]; else [rest addObject:it];
  }
  if (!rest.count) return @"";
  if (rest.count == 1) return [@"Also: " stringByAppendingString:TileWords(rest[0])];
  return [NSString stringWithFormat:@"Also: %@ and %lu more", TileWords(rest[0]), (unsigned long)(rest.count - 1)];
}
// The first item with the status ST (the one a tile names), and the items at warn or fail.
static NSDictionary *FirstWith(NSArray *items, NSString *st) {
  for (NSDictionary *it in items) if ([QStr(it[@"status"]) isEqualToString:st]) return it;
  return nil;
}
static NSArray *BadOf(NSArray *items) {
  NSMutableArray *out = [NSMutableArray array];
  for (NSDictionary *it in items) if (StatusRank(QStr(it[@"status"])) >= 2) [out addObject:it];
  return out;
}
static NSArray *ItemsOf(NSDictionary *m, NSString *key) {
  for (NSDictionary *s in m[@"sections"]) if ([QStr(s[@"key"]) isEqualToString:key]) return [s[@"items"] isKindOfClass:[NSArray class]] ? s[@"items"] : @[];
  return @[];
}
static NSDictionary *ItemOf(NSDictionary *m, NSString *key, NSString *iid) {
  for (NSDictionary *it in ItemsOf(m, key)) if ([QStr(it[@"id"]) isEqualToString:iid]) return it;
  return nil;
}
static NSString *TextColorKind(NSString *st) { return [st isEqualToString:@"fail"] ? @"problem" : [st isEqualToString:@"warn"] ? @"attention" : @"good"; }

// The full report's rows: an icon and a few words for each part of the check.
static NSArray *SectionLook(NSString *key) {
  NSDictionary *d = @{@"system": @[@"refresh", @"macOS version and its updates"], @"security": @[@"shield", @"Malware protection, firewall and FileVault"],
                      @"access": @[@"user", @"Signing in, accounts and sharing"], @"network": @[@"globe", @"Wi-Fi and internet settings"],
                      @"software": @[@"grid", @"Apps, browsers and their add-ons"], @"health": @[@"drive", @"Drive, memory and battery"],
                      @"backup": @[@"archive", @"Time Machine and iCloud"]};
  return d[key ?: @""] ?: @[@"info", @""];
}

// The word beside the grade follows the grade, as the model's condition and its headline do (and
// as Windows does): A Great, B Good, C Fair, D or F Needs work.
static NSString *GradeWords(NSString *g) {
  if ([g isEqualToString:@"A"]) return @"Great";
  if ([g isEqualToString:@"B"]) return @"Good";
  if ([g isEqualToString:@"C"]) return @"Fair";
  if ([g isEqualToString:@"D"] || [g isEqualToString:@"F"]) return @"Needs work";
  return @"";
}
static NSString *GradeKind(NSString *g) {
  if ([g isEqualToString:@"A"] || [g isEqualToString:@"B"]) return @"good";
  if ([g isEqualToString:@"C"]) return @"attention";
  return @"problem";
}

// Items laid out in a line that wraps: a status dot and its words, each.
static CGFloat DotItems(NSView *parent, NSArray *items, CGFloat x, CGFloat y, CGFloat w) {
  CGFloat cx = x, cy = y;
  NSFont *f = QF(15, NO);
  for (NSArray *it in items) {
    CGFloat tw = QLabelW(it[1], f);
    CGFloat iw = 28 + MIN(tw, w - 28);
    if (cx > x && cx + iw > x + w) { cx = x; cy += 30; }
    QMakeIcon(parent, it[0], cx, cy + 1, 20);
    QLine(parent, it[1], f, QC(kQInk), cx + 28, cy + 1, MIN(tw, w - 28), NSTextAlignmentLeft);
    cx += iw + 22;
  }
  return cy + 24;
}

@implementation QApp (Pages)

- (void)ovCheck:(id)s { [self startCheck:[self.model[@"score"] isKindOfClass:[NSNumber class]] thenUpdates:NO]; }
- (void)ovUpdate:(id)s { [self checkThenUpdates:@"updates"]; }
- (void)ovContinue:(id)s { self.nextUpdates = NO; [self goUpdates]; }

// After Home's Start the report opens first, with this card above the score: the check is done,
// and Continue to updates opens them (the check was just made, so not again).
- (CGFloat)nextStepCard:(CGFloat)y {
  QCard *c = QMakeCard(self.col, y, QW, 0xFFFFFF, kQLine);
  NSString *bt = @"Continue to updates";
  CGFloat px = 28, x0 = px + 28 + 16, bw = QBtnWidth(bt);
  BOOL side = QW - x0 - px - bw - 24 >= 300;
  CGFloat tw = side ? QW - x0 - px - bw - 24 : QW - x0 - px;
  NSTextField *h = QText(c, @"Your check is done", QSignFont(21), QC(kQInk), x0, 24, tw);
  NSTextField *t = QText(c, @"Step 2 of 2: choose your updates. Nothing is changed until you choose.", QF(15, NO), QC(kQText2), x0, NSMaxY(h.frame) + 4, tw);
  QMakeIcon(c, @"pass", px, 24 + floor((h.frame.size.height - 28) / 2), 28);
  CGFloat hgt;
  if (side) {
    hgt = MAX(NSMaxY(t.frame), 24 + kQBtnH) + 24;
    QBtn(c, bt, 0, self, @selector(ovContinue:), QW - px - bw, floor((hgt - kQBtnH) / 2));
  } else {
    QBtn(c, bt, 0, self, @selector(ovContinue:), x0, NSMaxY(t.frame) + 16);
    hgt = NSMaxY(t.frame) + 16 + kQBtnH + 24;
  }
  c.frame = NSMakeRect(0, y, QW, hgt);
  return NSMaxY(c.frame) + 20;
}
- (void)ovSave:(id)s { [self saveReportNow]; }

// A page's title (in the sign's typeface) and the sentence under it.
- (CGFloat)heading:(NSString *)t sub:(NSString *)sub y:(CGFloat)y {
  NSTextField *h = QText(self.col, t, QSignFont(34), QC(kQInk), 0, y, QW);
  y = NSMaxY(h.frame);
  if (sub.length) { NSTextField *s = QText(self.col, sub, QF(16, NO), QC(kQText2), 0, y + 6, QW); y = NSMaxY(s.frame); }
  return y;
}

// A section's title, and at its right a few words in grey.
- (CGFloat)section:(NSString *)t note:(NSString *)note y:(CGFloat)y {
  NSTextField *h = QLine(self.col, t, QSignFont(23), QC(kQInk), 0, y, QW, NSTextAlignmentLeft);
  if (note.length) {
    NSTextField *n = QLine(self.col, note, QF(14, NO), QC(kQText4), QW - 420, y, 420, NSTextAlignmentRight);
    n.frame = NSMakeRect(QW - 420, NSMaxY(h.frame) - n.frame.size.height - 2, 420, n.frame.size.height);
  }
  return NSMaxY(h.frame) + 14;
}
- (CGFloat)section:(NSString *)t y:(CGFloat)y { return [self section:t note:nil y:y]; }

- (NSString *)nextReminderWithYear:(BOOL)yr {
  NSDictionary *st = [self settingsDict];
  if (![st[@"reminder"] boolValue]) return @"";
  return QNextReminder(st[@"reminderEvery"], [st[@"reminderDay"] integerValue], [st[@"reminderWeekday"] integerValue], [self lastCheckDate], yr);
}

// The line at the foot of the Overview: where things stay, and the next reminder.
- (CGFloat)footer:(CGFloat)y {
  QMakeLineIcon(self.col, @"lock", kQText4, 0, y + 1, 16);
  QLine(self.col, @"Your checks stay on this Mac. They are never sent anywhere.", QF(13, NO), QC(kQText4), 24, y, 420, NSTextAlignmentLeft);
  NSString *nr = [self nextReminderWithYear:YES];
  if (nr.length) {
    NSString *t = [@"Next reminder: " stringByAppendingString:nr];
    CGFloat tw = QLabelW(t, QF(13, NO));
    QLine(self.col, t, QF(13, NO), QC(kQText4), QW - tw, y, tw, NSTextAlignmentLeft);
    QMakeLineIcon(self.col, @"bell", kQText4, QW - tw - 24, y + 1, 16);
  }
  return y + 20;
}

// ------------------------------------------------------------------ Home
// One white card: Start (checks the Mac, then opens the updates), the last report and Only check,
// and the two steps joined, with how they stood at the last check. Under it, the training pages.
- (void)homeStart:(id)s { [self checkThenUpdates:@"home"]; }
- (void)homeReport:(id)s { [self show:@"overview"]; }
- (void)homeTile:(QRow *)r { NSArray *p = @[@"lessons", @"passwords", @"ai"]; if (r.rowTag >= 0 && r.rowTag < (NSInteger)p.count) [self show:p[r.rowTag]]; }

- (void)buildHome {
  NSView *col = self.col;
  NSDictionary *m = self.model;
  BOOL has = [m[@"score"] isKindOfClass:[NSNumber class]];
  QCard *hero = QMakeCard(col, 0, QW, 0xFFFFFF, kQLine);
  hero.radius = 20;
  QShadow(hero);
  CGFloat px = 34, rightW = 0;
  // the smaller buttons, at the right
  NSMutableArray *side = [NSMutableArray array];
  if (has) [side addObject:@[@"See the last report", NSStringFromSelector(@selector(homeReport:))]];
  [side addObject:@[@"Only check", NSStringFromSelector(@selector(ovCheck:))]];
  for (NSArray *b in side) rightW = MAX(rightW, QBtnWidth(b[0]));
  CGFloat ry = 30 + 62, rx = QW - px - rightW;
  for (NSArray *b in side) {
    QButton *q = QBtn(hero, b[0], 1, self, NSSelectorFromString(b[1]), rx, ry);
    q.frame = NSMakeRect(rx, ry, rightW, 40);
    ry += 40 + 10;
  }
  // the left: who, the title, what it does, Start
  CGFloat lw = rx - 28 - px, y = 30;
  NSDictionary *cmp = [m[@"computer"] isKindOfClass:[NSDictionary class]] ? m[@"computer"] : @{};
  NSMutableArray *who = [NSMutableArray array];
  if (QStr(cmp[@"name"]).length) [who addObject:QStr(cmp[@"name"])];
  if (QStr(cmp[@"os"]).length) [who addObject:QStr(cmp[@"os"])];
  if (who.count) { NSTextField *l = QText(hero, [who componentsJoinedByString:@" \u00B7 "], QF(14, NO), QC(0x667085), px, y, lw); y = NSMaxY(l.frame) + 6; }
  NSTextField *h = QText(hero, @"Check and update this Mac", QSignFont(32), QC(kQInk), px, y, lw);
  NSTextField *sub = QText(hero, @"One button does both, in order: it checks the Mac first and shows your score, then opens the updates for you to choose.", QF(16, NO), QC(kQText3), px, NSMaxY(h.frame) + 10, lw);
  QButton *start = QBtn(hero, @"Start", 3, self, @selector(homeStart:), px, NSMaxY(sub.frame) + 22);
  start.icon = @"refresh";
  start.frame = NSMakeRect(px, NSMaxY(sub.frame) + 22, MAX(140, QBtnWidth(@"Start") + 30 + 40), 52);
  y = MAX(NSMaxY(start.frame), ry - 10) + 22;
  // the two steps, joined
  NSString *s1 = @"Not checked yet", *s2 = @"Opens after you see your score";
  if (has) {
    NSString *ago = QAgo(QStr(m[@"lastChecked"]));
    s1 = ago.length ? [@"Last checked " stringByAppendingString:ago] : @"Checked";
    NSString *word = GradeWords(QStr(m[@"grade"]));
    s1 = [NSString stringWithFormat:@"%@ \u00B7 score %@%@", s1, QStr(m[@"score"]), word.length ? [@", " stringByAppendingString:word] : @""];
    // What the update step does, in the report's words: macOS updates, program updates, browsers,
    // a newer macOS the report says to install (Newest system: warn, as this one gets no more
    // security fixes), and old apps that a free update fixes (programs.flagged: old, update). A browser that can no
    // longer be updated on this macOS (variant frozen) is not an update waiting, unless another
    // one in the list is "(out of date)" or has an "(update available)". Never "nothing" when a
    // part of it could not be checked, or was not looked for (no Program updates in the report).
    BOOL waiting = NO, unknown = NO, appsChecked = NO;
    for (NSDictionary *sec in m[@"sections"]) {
      if (![sec isKindOfClass:[NSDictionary class]] || ![sec[@"items"] isKindOfClass:[NSArray class]]) continue;
      for (NSDictionary *it in sec[@"items"]) {
        if (![it isKindOfClass:[NSDictionary class]]) continue;
        NSString *iid = QStr(it[@"id"]), *st = QStr(it[@"status"]), *dt = QStr(it[@"detail"]);
        if (![@[@"updates-pending", @"app-updates", @"browsers", @"os-latest"] containsObject:iid]) continue;
        // (a newer macOS that is only worth knowing about, or none, says nothing either way)
        if ([iid isEqualToString:@"os-latest"] && ![@[@"warn", @"fail"] containsObject:st]) continue;
        if ([iid isEqualToString:@"app-updates"]) appsChecked = YES;
        BOOL frozen = [iid isEqualToString:@"browsers"] && [QStr(it[@"variant"]) isEqualToString:@"frozen"]
                      && [dt rangeOfString:@"(out of date)"].location == NSNotFound && [dt rangeOfString:@"(update available)"].location == NSNotFound;
        if ([@[@"warn", @"fail"] containsObject:st]) { if (!frozen) waiting = YES; }
        else if ([st isEqualToString:@"unknown"]) unknown = YES;
      }
    }
    if (!appsChecked) unknown = YES;
    NSDictionary *pg = [m[@"programs"] isKindOfClass:[NSDictionary class]] ? m[@"programs"] : @{};
    for (NSDictionary *f in [pg[@"flagged"] isKindOfClass:[NSArray class]] ? pg[@"flagged"] : @[])
      if ([f isKindOfClass:[NSDictionary class]] && [QStr(f[@"kind"]) isEqualToString:@"old"] && [QStr(f[@"verdict"]) isEqualToString:@"update"]) waiting = YES;
    // Nothing to install, but never "nothing" as if all were well beside "no longer gets security
    // fixes" (as the Windows app).
    BOOL unsupported = [QStr(ItemOf(m, @"system", @"os-support")[@"status"]) isEqualToString:@"fail"];
    s2 = waiting ? @"Updates were waiting at the last check" : unknown ? @"Some updates could not be checked last time"
       : unsupported ? @"Nothing was waiting, but this Mac's macOS no longer gets security fixes" : @"Nothing was waiting at the last check";
  }
  CGFloat tw = QW - 2 * px;
  QCard *track = QMakeCard(hero, y, tw, kQPaper, kQRule);
  track.radius = 12;
  NSArray *steps = @[@[@"1", @"Check my Mac", s1], @[@"2", @"Update it", s2]];
  CGFloat lineW = 40, half = floor((tw - 32 - lineW - 32) / 2), th = 0;
  NSMutableArray *nums = [NSMutableArray array];
  for (NSInteger i = 0; i < 2; i++) {
    CGFloat sx = 16 + i * (half + 16 + lineW + 16);
    NSTextField *t1 = QLine(track, steps[i][1], QF(15, YES), QC(kQInk), sx + 40, 12, half - 40, NSTextAlignmentLeft);
    NSTextField *t2 = QText(track, steps[i][2], QF(13, NO), QC(0x667085), sx + 40, NSMaxY(t1.frame) + 2, half - 40);
    th = MAX(th, NSMaxY(t2.frame) - 12);
    QCard *n = QMakeCard(track, 0, 28, 0xE6F4F1, 0xFFFFFFFF);
    n.radius = 14;
    n.frame = NSMakeRect(sx, 0, 28, 28);
    NSTextField *nt = QLine(n, steps[i][0], QSignFont(15), QC(kQGreen), 0, 0, 28, NSTextAlignmentCenter);
    nt.frame = NSMakeRect(0, floor((28 - nt.frame.size.height) / 2), 28, nt.frame.size.height);
    [nums addObject:n];
  }
  CGFloat inner = MAX(th, 28);
  for (QCard *n in nums) [n setFrameOrigin:NSMakePoint(n.frame.origin.x, 12 + floor((inner - 28) / 2))];
  QCard *ln = QMakeCard(track, 0, lineW, 0xD0D5DD, 0xFFFFFFFF);
  ln.radius = 0;
  ln.frame = NSMakeRect(16 + half + 16, 12 + floor(inner / 2) - 1, lineW, 2);
  track.frame = NSMakeRect(px, y, tw, inner + 24);
  hero.frame = NSMakeRect(0, 0, QW, NSMaxY(track.frame) + 26);
  y = NSMaxY(hero.frame) + 28;
  // Training
  y = [self section:@"Training" y:y];
  NSArray *tiles = @[@[@"shieldCheck", @"Scam safety", @"Short lessons on spotting scams by phone, email and text"],
                     @[@"lock", @"Password strength", @"See how strong a password is, and how to make a better one"],
                     @[@"bulb", @"Learn about AI", @"What it is, what it is good for, and how to use it safely"]];
  // three side by side, or one under another in a narrow column
  NSInteger per = QFlowCount(QW, @[@3, @1], 210, 16);
  CGFloat gw = floor((QW - 16 * (per - 1)) / per);
  NSMutableArray *rows = [NSMutableArray array], *hs = [NSMutableArray array];
  for (NSInteger i = 0; i < 3; i++) {
    QRow *r = QMakeRow(col, y, 10, NO, self, @selector(homeTile:), i);
    r.radius = 16;
    r.border = QC(kQLine);
    r.frame = NSMakeRect((i % per) * (gw + 16), y, gw, 10);
    QMakeTile(r, tiles[i][0], @"good", 20, 18, 40);
    QMakeLineIcon(r, @"arrow", kQText3, gw - 20 - 18, 22, 18);
    NSTextField *t = QLine(r, tiles[i][1], QSignFont(18), QC(kQInk), 20, 18 + 40 + 14, gw - 40, NSTextAlignmentLeft);
    NSTextField *d = QText(r, tiles[i][2], QF(14, NO), QC(kQText3), 20, NSMaxY(t.frame) + 6, gw - 40);
    [hs addObject:@(NSMaxY(d.frame) + 20)];
    [rows addObject:r];
  }
  y = QFlowRows(rows, hs, per, y, 16) + 28;
  y = [self footer:y];
  [self endColumn:y];
}

// ------------------------------------------------------------------ Overview
- (void)buildOverview { [self buildReportFor:self.model detail:NO]; }

- (void)rowToggled:(QRow *)r {
  NSString *k = [NSString stringWithFormat:@"%ld", (long)r.rowTag];
  if (!self.openRows) self.openRows = [NSMutableSet set];
  if ([self.openRows containsObject:k]) [self.openRows removeObject:k]; else [self.openRows addObject:k];
  [self rebuild];
}

// The report; detail: one past check shown from History (a way back, no buttons to act).
- (void)buildReportFor:(NSDictionary *)m detail:(BOOL)detail {
  NSView *col = self.col;
  CGFloat y = 0;
  if (![m[@"score"] isKindOfClass:[NSNumber class]]) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    c.radius = 20;
    QShadow(c);
    QBadge *bd = [[QBadge alloc] initWithFrame:NSMakeRect(32, 32, [QBadge sizeFor:30].width, [QBadge sizeFor:30].height)];
    bd.fontSize = 30;
    bd.color = QC(kQGreen);
    [c addSubview:bd];
    CGFloat x0 = 32 + bd.frame.size.width + 28, w = QW - x0 - 32;
    NSTextField *h = QText(c, @"Welcome to QAC Mac Guardian", QSignFont(34), QC(kQInk), x0, 28, w);
    NSTextField *t = QText(c, @"A check looks at your Mac: its storage, security settings, updates and apps. It takes a few minutes and changes nothing. Then you see a score, and what to do about anything that needs your attention.", QF(17, NO), QC(kQText2), x0, NSMaxY(h.frame) + 10, w);
    QBtn(c, @"Check my Mac", 0, self, @selector(ovCheck:), x0, NSMaxY(t.frame) + 20);
    c.frame = NSMakeRect(0, y, QW, NSMaxY(t.frame) + 20 + kQBtnH + 28);
    y = NSMaxY(c.frame) + 28;
    y = [self footer:y];
    [self endColumn:y];
    return;
  }
  // ---- after Home's Start: the check is done, the updates next
  if (!detail && self.nextUpdates) y = [self nextStepCard:y];
  // ---- the score, and what it means
  NSDictionary *cmp = [m[@"computer"] isKindOfClass:[NSDictionary class]] ? m[@"computer"] : @{};
  NSInteger score = [m[@"score"] integerValue];
  NSString *grade = QStr(m[@"grade"]);
  QCard *hero = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  hero.radius = 20;
  QShadow(hero);
  QSign *sign = QMakeSign(hero, 0, score, nil, @"out of 100", 54, 32, 0, 168);
  if (self.entering) { sign.progress = QMotion() ? 0 : 1; [sign countUpAfter:0.12]; }
  NSString *pt = [NSString stringWithFormat:@"Grade %@ \u00B7 %@", grade, GradeWords(grade)];
  CGFloat leftW = sign.plateSize.width, leftH = sign.plateSize.height + 12 + 26;
  CGFloat x0 = 32 + leftW + 32, w = QW - x0 - 32;
  QFlip *right = [[QFlip alloc] initWithFrame:NSMakeRect(x0, 0, w, 10)];
  [hero addSubview:right];
  NSMutableArray *line = [NSMutableArray array];
  if (QStr(cmp[@"name"]).length) [line addObject:QStr(cmp[@"name"])];
  if (QStr(cmp[@"os"]).length) [line addObject:QStr(cmp[@"os"])];
  CGFloat ry = 0;
  if (line.count) { NSTextField *l = QLine(right, [line componentsJoinedByString:@" \u00B7 "], QF(14, NO), QC(kQText3), 0, 0, w, NSTextAlignmentLeft); ry = NSMaxY(l.frame) + 8; }
  NSTextField *hl = QText(right, QStr(m[@"headline"]), QSignFont(32), QC(kQInk), 0, ry, w);
  ry = NSMaxY(hl.frame) + 8;
  // The number of things, as the list below counts them (one card each).
  NSInteger toLook = [m[@"attention"] isKindOfClass:[NSArray class]] ? (NSInteger)[m[@"attention"] count] : 0;
  NSArray *held = [m[@"heldDownBy"] isKindOfClass:[NSArray class]] ? m[@"heldDownBy"] : @[];
  NSString *sent = toLook == 0 ? @"Nothing needs your attention. Everything that was checked looks fine."
                   : [NSString stringWithFormat:@"%@ your attention.", toLook == 1 ? @"1 thing needs" : [NSString stringWithFormat:@"%ld things need", (long)toLook]];
  if (held.count) sent = [NSString stringWithFormat:@"%@ The score is held back most by this: %@.", sent, QJoin(held)];
  NSTextField *se = QText(right, sent, QF(17, NO), QC(kQText2), 0, ry, w);
  ry = NSMaxY(se.frame) + 8;
  NSString *when = detail ? [NSString stringWithFormat:@"Checked %@", QCheckedAt(QStr(m[@"lastChecked"]))] : [NSString stringWithFormat:@"Last checked %@", QCheckedAt(QStr(m[@"lastChecked"]))];
  NSTextField *wl = QLine(right, when, QF(13, NO), QC(kQText4), 0, ry, w, NSTextAlignmentLeft);
  ry = NSMaxY(wl.frame) + 20;
  if (detail) {
    QBtn(right, @"Back to History", 1, self, @selector(histBack:), 0, ry);
  } else {
    QButton *b1 = QBtn(right, @"Check again", 0, self, @selector(ovCheck:), 0, ry);
    QBtn(right, @"Look for updates", 1, self, @selector(ovUpdate:), NSMaxX(b1.frame) + 12, ry);
  }
  ry += kQBtnH;
  CGFloat inner = MAX(leftH, ry), hh = inner + 56;
  right.frame = NSMakeRect(x0, 28 + (inner - ry) / 2, w, ry);
  CGFloat ly = 28 + (inner - leftH) / 2;
  [sign setFrameOrigin:NSMakePoint(32 - kQSignMargin, ly - kQSignMargin)];
  QCard *pill = QMakePill(hero, pt, GradeKind(grade), 0, ly + sign.plateSize.height + 12, 13);
  [pill setFrameOrigin:NSMakePoint(32 + floor((leftW - pill.frame.size.width) / 2), pill.frame.origin.y)];
  hero.frame = NSMakeRect(0, y, QW, hh);
  y = NSMaxY(hero.frame) + 28;

  // ---- at a glance: four tiles
  {
    NSArray *sys = ItemsOf(m, @"system"), *sw = ItemsOf(m, @"software"), *sec = ItemsOf(m, @"security");
    NSString *sysW = Worst(sys), *swW = Worst(sw), *secW = Worst(sec);
    // A part that is not fine says what is wrong in the model's own words (the item's title is then
    // already the problem, as in the list below). A part where something could not be checked is
    // never shown as fine: a grey mark, and words that say so.
    // Under a problem it names it, and any other problem there too ("Also: 3 updates waiting"), as
    // the Windows app does.
    NSString *sysV = @"Up to date", *sysMore = @"";
    if (![sysW isEqualToString:@"pass"]) {
      NSDictionary *sh = FirstWith(sys, sysW);
      sysV = sh ? TileWords(sh) : WorstTitle(sys, sysW);
      if (sh) sysMore = AlsoText(BadOf(sys), sh);
    }
    else if (HasUnknown(sys)) {
      sysW = @"unknown";
      sysV = [QStr(ItemOf(m, @"system", @"updates-pending")[@"status"]) isEqualToString:@"unknown"] ? @"Could not check for updates" : @"Some parts not checked";
    } else {
      // A newer macOS the report names as good to know (this one still gets fixes) is not "Up to
      // date", as on Windows.
      NSDictionary *ol = ItemOf(m, @"system", @"os-latest");
      if ([QStr(ol[@"status"]) isEqualToString:@"info"] && [QStr(ol[@"detail"]) hasPrefix:@"Can upgrade to"]) { sysW = @"info"; sysV = @"Newer version available"; }
    }
    NSInteger swN = 0;
    for (NSDictionary *it in sw) if ([@[@"warn", @"fail"] containsObject:QStr(it[@"status"])]) swN++;
    NSString *swV = swN ? (swN == 1 ? @"1 thing to look at" : [NSString stringWithFormat:@"%ld things to look at", (long)swN]) : @"All up to date";
    // Program updates that were not looked for (no Program updates in the report: a check made with
    // --quick, as the QAC_QUICK test hook does) are not "All up to date" either.
    NSDictionary *au = ItemOf(m, @"software", @"app-updates");
    if (!swN && (HasUnknown(sw) || !au)) {
      swW = @"unknown";
      swV = !au || [QStr(au[@"status"]) isEqualToString:@"unknown"] ? @"Updates not checked" : @"Some apps not checked";
    }
    NSString *secV, *secMore = @"";
    if ([secW isEqualToString:@"pass"] && HasUnknown(sec)) {
      secW = @"unknown";
      NSMutableArray *names = [NSMutableArray array];
      for (NSDictionary *it in sec) if ([QStr(it[@"status"]) isEqualToString:@"unknown"]) [names addObject:QStr(it[@"title"])];
      secV = names.count == 1 && QStr(names[0]).length ? [NSString stringWithFormat:@"Not checked: %@", QStr(names[0])] : @"Some settings not checked";
    } else if ([secW isEqualToString:@"pass"]) {
      NSDictionary *fw = ItemOf(m, @"security", @"firewall"), *fv = ItemOf(m, @"security", @"encryption");
      BOOL fwOn = [QStr(fw[@"status"]) isEqualToString:@"pass"], fvOn = [QStr(fv[@"detail"]) hasPrefix:@"On"];
      secV = fwOn && fvOn ? @"Firewall and FileVault on" : fwOn ? @"Firewall on" : @"Turned on";
    } else {
      NSDictionary *sh = FirstWith(sec, secW);
      secV = sh ? TileWords(sh) : WorstTitle(sec, secW);
      if (sh) secMore = AlsoText(BadOf(sec), sh);
    }
    // Storage: the free space, with a bar of how full the drive is. It takes in every storage item
    // (free space, the drive's health, a slow spinning drive), as the Windows app: a problem worse
    // than the space is what it says then (a failing drive), and any other problem is named too
    // ("Also: Low on disk space").
    NSDictionary *disk = ItemOf(m, @"health", @"disk-space"), *dh = ItemOf(m, @"health", @"disk-health"), *stt = ItemOf(m, @"health", @"storage-type");
    NSString *dd = QStr(disk[@"detail"]);
    NSRange pr = [dd rangeOfString:@" ("];
    NSString *stV = pr.location != NSNotFound ? [dd substringToIndex:pr.location] : (dd.length ? dd : @"Not known");
    double freePct = -1;
    if (pr.location != NSNotFound) freePct = [[dd substringFromIndex:pr.location + 2] doubleValue];
    // No free space in the report is "Not known", with the grey mark that says so (never "Good").
    NSString *stW = disk ? QStr(disk[@"status"]) : @"unknown";
    if ([stW isEqualToString:@"info"]) stW = @"pass";
    // The worst problem (warn or fail) among them; at the same level the space first, then the
    // drive's health, then a slow drive. Health "not reported" keeps the free space and its bar.
    NSMutableArray *stBad = [NSMutableArray array];
    for (NSDictionary *it in @[disk ?: @{}, dh ?: @{}, stt ?: @{}]) if (StatusRank(QStr(it[@"status"])) >= 2) [stBad addObject:it];
    NSDictionary *stWorst = nil;
    for (NSDictionary *it in stBad) if (!stWorst || StatusRank(QStr(it[@"status"])) > StatusRank(QStr(stWorst[@"status"]))) stWorst = it;
    NSString *stMore = @"";
    if (stWorst) {
      stW = QStr(stWorst[@"status"]);
      if (stWorst != disk) stV = TileWords(stWorst);   // (the space says "14 GB free of 476 GB")
      if (stWorst == dh) freePct = -1;
      stMore = AlsoText(stBad, stWorst);
    }
    NSArray *tiles = @[@[@"monitor", @"macOS updates", sysV, sysW, sysMore], @[@"grid", @"Apps", swV, swW], @[@"shield", @"Protection", secV, secW, secMore], @[@"drive", @"Storage", stV, stW, stMore]];
    // four side by side, or two to a row in a narrow column
    NSInteger per = QFlowCount(QW, @[@4, @2, @1], 170, 16);
    CGFloat tw = floor((QW - 16 * (per - 1)) / per);
    NSMutableArray *cards = [NSMutableArray array], *hs = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++) {
      NSArray *t = tiles[i];
      QCard *c = QMakeCard(col, y, tw, 0xFFFFFF, kQLine);
      c.frame = NSMakeRect((i % per) * (tw + 16), y, tw, 100);
      QMakeTile(c, t[0], @"green", 18, 18, 40);
      QCard *chip = QMakeStatusChip(c, t[3], 0, 0);
      [chip setFrameOrigin:NSMakePoint(tw - 18 - chip.frame.size.width, 38 - floor(chip.frame.size.height / 2))];
      NSTextField *lab = QLine(c, t[1], QF(13, NO), QC(kQText4), 18, 72, tw - 36, NSTextAlignmentLeft);
      NSTextField *val = QText(c, t[2], QF(16, YES), QC(kQInk), 18, NSMaxY(lab.frame) + 3, tw - 36);
      CGFloat b = NSMaxY(val.frame);
      // the other problems in it, under a problem ("Also: Low on disk space")
      NSString *more = t.count > 4 ? t[4] : @"";
      if (more.length && StatusRank(t[3]) >= 2) b = NSMaxY(QText(c, more, QF(13, NO), QC(0x475467), 18, b + 4, tw - 36).frame);
      if (i == 3 && freePct >= 0) {
        QBar *bar = [[QBar alloc] initWithFrame:NSMakeRect(18, b + 10, tw - 36, 6)];
        bar.fillColor = QStatusColor(t[3]);
        bar.fraction = MAX(0.02, MIN(1, (100 - freePct) / 100));
        [c addSubview:bar];
        b += 16;
      }
      [hs addObject:@(b + 18)];
      [cards addObject:c];
    }
    y = QFlowRows(cards, hs, per, y, 16) + 28;
  }

  // ---- before and after
  NSDictionary *ch = [m[@"changes"] isKindOfClass:[NSDictionary class]] ? m[@"changes"] : nil;
  if (ch && [ch[@"scoreBefore"] isKindOfClass:[NSNumber class]]) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    NSInteger sb = [ch[@"scoreBefore"] integerValue], sa = [ch[@"scoreAfter"] integerValue];
    QSign *s1 = QMakeSign(c, 1, sb, nil, nil, 24, 28, 22, 54);
    s1.numberColor = QC(kQText4);
    QMakeLineIcon(c, @"arrow", kQText4, NSMaxX(s1.frame) - kQSignMargin + 10, 22 + (s1.plateSize.height - 20) / 2, 20);
    QSign *s2 = QMakeSign(c, 1, sa, nil, nil, 24, NSMaxX(s1.frame) - kQSignMargin + 40, 22, 54);
    CGFloat x0 = NSMaxX(s2.frame) - kQSignMargin + 28, w = QW - x0 - 28;
    NSString *since = [ch[@"afterUpdate"] boolValue] ? @"after the updates" : [NSString stringWithFormat:@"since your check %@", QStr(ch[@"from"]).length ? [@"on " stringByAppendingString:QDayMonth(QStr(ch[@"from"]))] : @"before"];
    NSString *title = sa > sb ? [NSString stringWithFormat:@"Better by %ld %@", (long)(sa - sb), since]
                    : sa < sb ? [NSString stringWithFormat:@"Down by %ld %@", (long)(sb - sa), since]
                    : [NSString stringWithFormat:@"The same score %@", since];
    NSTextField *h = QText(c, title, QSignFont(20), QC(kQInk), x0, 22, w);
    NSMutableArray *items = [NSMutableArray array];
    NSArray *fixed = [ch[@"fixed"] isKindOfClass:[NSArray class]] ? ch[@"fixed"] : @[];
    NSArray *np = [ch[@"newProblems"] isKindOfClass:[NSArray class]] ? ch[@"newProblems"] : @[];
    NSArray *upd = [ch[@"updated"] isKindOfClass:[NSArray class]] ? ch[@"updated"] : @[];
    NSArray *(^list)(NSString *) = ^NSArray *(NSString *k) { return [ch[k] isKindOfClass:[NSArray class]] ? ch[k] : @[]; };
    // Each fix by name, as the Windows app ("Fixed: Firewall").
    for (id fx in fixed) if (QStr(fx).length) [items addObject:@[@"pass", [@"Fixed: " stringByAppendingString:QStr(fx)]]];
    // Every change of the score has its cause here (the same words as the Windows app): a problem
    // that got better or worse, a check counted again, one left as it is by choice, one not counted.
    for (id x in list(@"better")) if (QStr(x).length) [items addObject:@[@"pass", [@"Better: " stringByAppendingString:QStr(x)]]];
    for (id x in list(@"nowCounted")) if (QStr(x).length) [items addObject:@[@"pass", [@"Now in the score: " stringByAppendingString:QStr(x)]]];
    // what the updates did: each line as the model says it ("Updated Firefox", "Removed MacKeeper")
    if (upd.count && upd.count <= 3) { for (id u in upd) if (QStr(u).length) [items addObject:@[@"pass", QStr(u)]]; }
    else if (upd.count) [items addObject:@[@"pass", [NSString stringWithFormat:@"%lu changes made by the updates", (unsigned long)upd.count]]];
    for (id p in np) [items addObject:@[@"fail", [@"New: " stringByAppendingString:QStr(p)]]];
    for (id x in list(@"worse")) if (QStr(x).length) [items addObject:@[@"fail", [@"Worse: " stringByAppendingString:QStr(x)]]];
    for (id x in list(@"leftAlone")) if (QStr(x).length) [items addObject:@[@"info", [@"Left as they are, by choice: " stringByAppendingString:QStr(x)]]];
    for (id x in list(@"notCounted")) if (QStr(x).length) [items addObject:@[@"info", [@"Not in the score this time: " stringByAppendingString:QStr(x)]]];
    NSInteger open = [ch[@"stillOpen"] integerValue];
    if (open > 0) [items addObject:@[@"warn", open == 1 ? @"1 still to look at" : [NSString stringWithFormat:@"%ld still to look at", (long)open]]];
    if (!items.count && sa == sb) [items addObject:@[@"info", @"Nothing changed"]];
    CGFloat b = DotItems(c, items, x0, NSMaxY(h.frame) + 10, w);
    CGFloat ch2 = MAX(b, 22 + s1.plateSize.height) + 22;
    CGFloat sy = (ch2 - s1.plateSize.height) / 2;
    for (QSign *s in @[s1, s2]) [s setFrameOrigin:NSMakePoint(s.frame.origin.x, sy - kQSignMargin)];
    for (NSView *v in c.subviews) if ([v isKindOfClass:[QLineIcon class]]) [v setFrameOrigin:NSMakePoint(v.frame.origin.x, sy + (s1.plateSize.height - 20) / 2)];
    c.frame = NSMakeRect(0, y, QW, ch2);
    y = NSMaxY(c.frame) + 28;
  }

  // ---- what needs your attention
  NSArray *att = [m[@"attention"] isKindOfClass:[NSArray class]] ? m[@"attention"] : @[];
  y = [self section:@"What needs your attention" note:att.count ? QPlural(att.count, @"thing", @"things") : nil y:y];
  if (!att.count) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    QMakeIcon(c, @"pass", (QW - 44) / 2, 28, 44);
    QLine(c, @"Nothing right now", QSignFont(19), QC(kQInk), 0, 84, QW, NSTextAlignmentCenter);
    NSString *nr = [self nextReminderWithYear:NO];
    NSString *t = nr.length ? [NSString stringWithFormat:@"You'll get a reminder to check again on %@.", nr] : @"Check again now and then, to keep it that way.";
    QLine(c, t, QF(15, NO), QC(kQText3), 0, 114, QW, NSTextAlignmentCenter);
    c.frame = NSMakeRect(0, y, QW, 162);
    y = NSMaxY(c.frame) + 28;
  } else {
    for (NSDictionary *it in att) {
      NSString *st = QStr(it[@"status"]);
      QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
      QMakeIcon(c, st, 24, 22, 36);
      CGFloat x0 = 24 + 36 + 18, w = QW - x0 - 24;
      NSTextField *t = QText(c, QStr(it[@"title"]), QSignFont(19), QC(kQInk), x0, 22, w);
      CGFloat cy = NSMaxY(t.frame) + 6;
      if (QStr(it[@"detail"]).length) {
        NSArray *pc = @{@"problem": @[@0x9F1F14], @"attention": @[@0x93370D]}[TextColorKind(st)] ?: @[@(kQText3)];
        NSTextField *d = QText(c, QStr(it[@"detail"]), QF(14, YES), QC([pc[0] unsignedIntValue]), x0, cy, w);
        cy = NSMaxY(d.frame) + 6;
      }
      if (QStr(it[@"explain"]).length) { NSTextField *e = QText(c, QStr(it[@"explain"]), QF(15, NO), QC(kQText2), x0, cy, w); cy = NSMaxY(e.frame) + 6; }
      if (QStr(it[@"action"]).length) cy = QWhatToDo(c, @"What to do:", QStr(it[@"action"]), x0, cy + 8, w) + 2;
      c.frame = NSMakeRect(0, y, QW, cy + 22);
      y = NSMaxY(c.frame) + 14;
    }
    y += 14;
  }

  // ---- optional extra steps: can be taken, not expected, not in the score
  NSArray *opt = [m[@"optional"] isKindOfClass:[NSArray class]] ? m[@"optional"] : @[];
  if (opt.count) {
    y = [self section:@"Optional extra steps" note:@"Nice to have. They don't change your score." y:y];
    for (NSDictionary *it in opt) {
      QCard *c = QMakeCard(col, y, QW, kQSoft, kQLine);
      QMakeTile(c, @"lock", @"blue", 24, 20, 40);
      CGFloat x0 = 24 + 40 + 18, w = QW - x0 - 24;
      NSTextField *t = QLine(c, QStr(it[@"title"]), QSignFont(18), QC(kQInk), x0, 20, w, NSTextAlignmentLeft);
      CGFloat tw = MIN(w - 200, QLabelW(t.stringValue, t.font));
      t.frame = NSMakeRect(x0, 20, tw, t.frame.size.height);
      QMakePill(c, @"Doesn't affect your score", @"neutral", x0 + tw + 12, 22, 12);
      CGFloat cy = NSMaxY(t.frame) + 6;
      NSMutableArray *lines = [NSMutableArray array];
      if (QStr(it[@"detail"]).length) [lines addObject:[NSString stringWithFormat:@"Now: %@.", QStr(it[@"detail"])]];
      if (QStr(it[@"explain"]).length) [lines addObject:QStr(it[@"explain"])];
      if (lines.count) { NSTextField *e = QText(c, [lines componentsJoinedByString:@" "], QF(15, NO), QC(kQText2), x0, cy, w); cy = NSMaxY(e.frame) + 6; }
      if (QStr(it[@"action"]).length) cy = QWhatToDo(c, @"How:", QStr(it[@"action"]), x0, cy + 8, w) + 2;
      c.frame = NSMakeRect(0, y, QW, cy + 20);
      y = NSMaxY(c.frame) + 14;
    }
    y += 14;
  }

  // ---- apps to look at
  NSDictionary *pr = [m[@"programs"] isKindOfClass:[NSDictionary class]] ? m[@"programs"] : nil;
  NSArray *fl = [pr[@"flagged"] isKindOfClass:[NSArray class]] ? pr[@"flagged"] : @[];
  if (fl.count) {
    y = [self section:@"Apps to look at" y:y];
    QCard *c = QMakeListCard(col, y, QW);
    CGFloat cy = 0;
    for (NSInteger i = 0; i < (NSInteger)fl.count; i++) {
      NSDictionary *p = fl[i];
      QRow *r = QMakeRow(c, cy, 68, i > 0, nil, NULL, i);
      QMakeTile(r, @"box", @"amber", 22, 14, 40);
      NSString *lab = KindLabel(QStr(p[@"kind"]), QStr(p[@"verdict"]));
      CGFloat pw = 0;
      if (lab.length) { QCard *pl = QMakePill(r, lab, @"attention", 0, 0, 13); pw = pl.frame.size.width; [pl setFrameOrigin:NSMakePoint(QW - 22 - pw, 22)]; }
      NSString *nm = QStr(p[@"version"]).length ? [NSString stringWithFormat:@"%@ %@", QStr(p[@"name"]), QStr(p[@"version"])] : QStr(p[@"name"]);
      QLine(r, nm, QF(16, YES), QC(kQInk), 78, 13, QW - 78 - pw - 40, NSTextAlignmentLeft);
      // The verdict's advice, then why, as the Windows app ("Consider removing it. ...").
      NSString *why = QStr(p[@"why"]);
      NSString *say = @{@"remove": @"Consider removing it", @"ask": @"Check that you want it", @"update": @"Update it"}[QStr(p[@"verdict"])];
      if (say.length) why = why.length ? [NSString stringWithFormat:@"%@. %@", say, why] : [say stringByAppendingString:@"."];
      else if (why.length) why = [[[why substringToIndex:1] uppercaseString] stringByAppendingString:[why substringFromIndex:1]];
      QLine(r, why, QF(14, NO), QC(kQText4), 78, 35, QW - 78 - pw - 40, NSTextAlignmentLeft);
      cy += 68;
    }
    QFinishListCard(c, cy);
    y = NSMaxY(c.frame) + 28;
  }

  // ---- the full report: one row a part, opened with a click
  y = [self section:@"Full report" y:y];
  {
    QCard *c = QMakeListCard(col, y, QW);
    CGFloat cy = 0;
    NSArray *secs = [m[@"sections"] isKindOfClass:[NSArray class]] ? m[@"sections"] : @[];
    for (NSInteger i = 0; i < (NSInteger)secs.count; i++) {
      NSDictionary *s = secs[i];
      NSArray *items = [s[@"items"] isKindOfClass:[NSArray class]] ? s[@"items"] : @[];
      BOOL open = [self.openRows containsObject:[NSString stringWithFormat:@"%ld", (long)i]];
      QRow *r = QMakeRow(c, cy, 68, i > 0, self, @selector(rowToggled:), i);
      NSArray *look = SectionLook(QStr(s[@"key"]));
      QMakeTile(r, look[0], @"green", 22, 14, 40);
      // Its counts, in the Windows app's words: "All good" only when every check in it passed;
      // else "3 good", "1 problem", "2 to look at", "1 to note", "1 not known".
      NSInteger nPass = 0, nWarn = 0, nFail = 0, nInfo = 0, nUnk = 0;
      for (NSDictionary *it in items) {
        NSString *st = QStr(it[@"status"]);
        if ([st isEqualToString:@"pass"]) nPass++; else if ([st isEqualToString:@"warn"]) nWarn++; else if ([st isEqualToString:@"fail"]) nFail++;
        else if ([st isEqualToString:@"info"]) nInfo++; else nUnk++;
      }
      NSMutableArray *pills = [NSMutableArray array];
      if (items.count && nPass == (NSInteger)items.count) [pills addObject:@[@"All good", @"good"]];
      else {
        if (nPass) [pills addObject:@[[NSString stringWithFormat:@"%ld good", (long)nPass], @"good"]];
        if (nFail) [pills addObject:@[nFail == 1 ? @"1 problem" : [NSString stringWithFormat:@"%ld problems", (long)nFail], @"problem"]];
        if (nWarn) [pills addObject:@[[NSString stringWithFormat:@"%ld to look at", (long)nWarn], @"attention"]];
        if (nInfo) [pills addObject:@[[NSString stringWithFormat:@"%ld to note", (long)nInfo], @"neutral"]];
        if (nUnk) [pills addObject:@[[NSString stringWithFormat:@"%ld not known", (long)nUnk], @"neutral"]];
      }
      CGFloat px = QW - 22 - 20 - 14;
      QMakeLineIcon(r, open ? @"chevrondown" : @"chevron", kQFaint, QW - 22 - 20, 24, 20);
      for (NSArray *pd in [pills reverseObjectEnumerator]) {
        QCard *pl = QMakePill(r, pd[0], pd[1], 0, 22, 13);
        px -= pl.frame.size.width;
        [pl setFrameOrigin:NSMakePoint(px, 22)];
        px -= 6;
      }
      px += 6;
      QLine(r, QStr(s[@"title"]), QF(16, YES), QC(kQInk), 78, 13, px - 78 - 12, NSTextAlignmentLeft);
      NSString *sub = [look[1] length] ? look[1] : QPlural(items.count, @"check", @"checks");
      QLine(r, sub, QF(14, NO), QC(kQText4), 78, 35, px - 78 - 12, NSTextAlignmentLeft);
      cy += 68;
      if (open) {
        QRow *box = QMakeRow(c, cy, 10, YES, nil, NULL, 0);
        box.fill = QC(kQSoft);
        CGFloat by = 8;
        for (NSDictionary *it in items) {
          NSString *st = QStr(it[@"status"]);
          QMakeIcon(box, [st isEqualToString:@"unknown"] ? @"pending" : st, 78, by + 10, 20);
          // (in a narrow column the detail goes under the title)
          BOOL under = QW < 760;
          NSTextField *t = QText(box, QStr(it[@"title"]), QF(15, YES), QC(kQInk), 110, by + 9, under ? QW - 110 - 22 : 300);
          NSTextField *d = QText(box, QStr(it[@"detail"]), QF(14, NO), QC(kQText4), under ? 110 : 424, under ? NSMaxY(t.frame) + 2 : by + 10, under ? QW - 110 - 22 : QW - 424 - 22);
          by = MAX(NSMaxY(t.frame), NSMaxY(d.frame)) + 10;
        }
        box.frame = NSMakeRect(0, cy, QW, by + 8);
        cy = NSMaxY(box.frame);
      }
    }
    QFinishListCard(c, cy);
    y = NSMaxY(c.frame) + 28;
  }
  if (!detail) y = [self footer:y];
  [self endColumn:y];
}

// ------------------------------------------------------------------ History
- (void)histBack:(id)s { self.curPage = @"history"; [self rebuild]; }
- (void)histClicked:(QRow *)r { self.histIndex = r.rowTag; self.curPage = @"historydetail"; [self rebuild]; }
- (void)testHistDetail:(NSInteger)i { self.histIndex = i; self.curPage = @"historydetail"; [self rebuild]; }

- (void)buildHistory {
  NSView *col = self.col;
  CGFloat y = [self heading:@"History" sub:@"Every check and update on this Mac, newest first. Open a check to see its full report." y:0] + 24;
  NSArray *h = self.model[@"history"];
  if (![h isKindOfClass:[NSArray class]] || !h.count) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    QLine(c, @"Nothing yet. Your checks and updates are listed here.", QF(15, NO), QC(kQText3), 28, 24, QW - 56, NSTextAlignmentLeft);
    c.frame = NSMakeRect(0, y, QW, 68);
    [self endColumn:NSMaxY(c.frame)];
    return;
  }
  // the checks, oldest first, for the score line and the change of each
  NSMutableArray *checks = [NSMutableArray array];
  for (NSDictionary *e in [h reverseObjectEnumerator]) if ([QStr(e[@"kind"]) isEqualToString:@"check"] && [e[@"score"] isKindOfClass:[NSNumber class]]) [checks addObject:e];
  if (checks.count >= 2) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    NSInteger first = [[checks firstObject][@"score"] integerValue], last = [[checks lastObject][@"score"] integerValue];
    QLine(c, @"Your score so far", QSignFont(20), QC(kQInk), 28, 24, 340, NSTextAlignmentLeft);
    NSString *t = last > first ? [NSString stringWithFormat:@"Up %@ since this app was set up", QPlural(last - first, @"point", @"points")]
                : last < first ? [NSString stringWithFormat:@"Down %@ since this app was set up", QPlural(first - last, @"point", @"points")]
                : @"The same as when this app was set up";
    QText(c, t, QF(15, NO), QC(kQText3), 28, 54, 300);
    // the last scores, as many as fit beside the words (four in a full column, two at the least)
    NSInteger fit = MAX(2, MIN(4, (NSInteger)floor((QW - 312) / 126)));
    NSArray *shown = checks.count > fit ? [checks subarrayWithRange:NSMakeRange(checks.count - fit, fit)] : checks;
    CGFloat sw = 56 + 2 * (3 + 2), x = QW - 28 - shown.count * sw - (shown.count - 1) * (12 + 36 + 12);
    for (NSInteger i = 0; i < (NSInteger)shown.count; i++) {
      NSDictionary *e = shown[i];
      QSign *s = QMakeSign(c, 1, [e[@"score"] integerValue], nil, nil, 24, x, 22, 56);
      BOOL today = i == (NSInteger)shown.count - 1;
      QLine(c, QShortDay(QStr(e[@"at"])), today ? QF(12, YES) : QF(12, NO), today ? QC(kQInk) : QC(kQText4), x - 10, 22 + s.plateSize.height + 6, sw + 20, NSTextAlignmentCenter);
      if (i + 1 < (NSInteger)shown.count) {
        QCard *ln = QMakeCard(c, 22 + s.plateSize.height / 2 - 1, 36, 0xD0D5DD, 0xFFFFFFFF);
        ln.radius = 0;
        ln.frame = NSMakeRect(x + sw + 12, 22 + s.plateSize.height / 2 - 1, 36, 2);
      }
      x += sw + 60;
    }
    c.frame = NSMakeRect(0, y, QW, 112);
    y = NSMaxY(c.frame) + 24;
  }
  QCard *c = QMakeListCard(col, y, QW);
  CGFloat cy = 0;
  for (NSInteger i = 0; i < (NSInteger)h.count; i++) {
    NSDictionary *e = h[i];
    BOOL chk = [QStr(e[@"kind"]) isEqualToString:@"check"] && [e[@"score"] isKindOfClass:[NSNumber class]];
    QRow *r = QMakeRow(c, cy, 84, i > 0, self, @selector(histClicked:), i);
    NSString *title;
    CGFloat rx = QW - 22 - 20;
    QMakeLineIcon(r, @"chevron", kQFaint, rx, 32, 20);
    if (chk) {
      QMakeSign(r, 1, [e[@"score"] integerValue], nil, nil, 20, 22, (84 - 36) / 2, 48);
      NSInteger idx = [checks indexOfObject:e];
      title = idx == 0 ? @"First check" : @"Check";
      if (idx != NSNotFound && idx > 0) {
        NSInteger d = [e[@"score"] integerValue] - [checks[idx - 1][@"score"] integerValue];
        if (d != 0) {
          QCard *p = QMakePill(r, [NSString stringWithFormat:@"%@%ld", d > 0 ? @"+" : @"-", (long)labs(d)], d > 0 ? @"good" : @"problem", 0, 30, 13);
          rx -= p.frame.size.width + 16;
          [p setFrameOrigin:NSMakePoint(rx, 30)];
        }
      }
    } else {
      QMakeTile(r, @"refresh", @"green", 22 + 7, 22, 40);
      title = @"Updates";
    }
    QLine(r, title, QF(16, YES), QC(kQInk), 22 + 58 + 16, 21, rx - 96 - 16, NSTextAlignmentLeft);
    NSString *sub = [NSString stringWithFormat:@"%@ \u00B7 %@", QWhen(QStr(e[@"at"])), QStr(e[@"summary"])];
    QLine(r, sub, QF(14, NO), QC(kQText4), 22 + 58 + 16, 44, rx - 96 - 16, NSTextAlignmentLeft);
    cy += 84;
  }
  QFinishListCard(c, cy);
  [self endColumn:NSMaxY(c.frame)];
}

// One entry of History: a check shows its report as it was then; an update lists what it did.
- (void)buildHistoryDetail {
  NSArray *h = self.model[@"history"];
  if (self.histIndex < 0 || self.histIndex >= (NSInteger)h.count) { self.curPage = @"history"; [self buildHistory]; return; }
  NSDictionary *e = h[self.histIndex];
  if ([QStr(e[@"kind"]) isEqualToString:@"check"]) {
    NSDictionary *m = [self modelWithChecksUpTo:QStr(e[@"at"])];
    if ([m[@"score"] isKindOfClass:[NSNumber class]]) { [self buildReportFor:m detail:YES]; return; }
  }
  NSView *col = self.col;
  QButton *bb = QBtn(col, @"Back to History", 1, self, @selector(histBack:), 0, 0);
  [bb setFrameOrigin:NSMakePoint(QW - bb.frame.size.width, 0)];
  NSTextField *ht = QText(col, @"Updates", QSignFont(34), QC(kQInk), 0, 0, QW - bb.frame.size.width - 20);
  NSTextField *hs = QText(col, [NSString stringWithFormat:@"%@ \u00B7 %@", QWhen(QStr(e[@"at"])), QStr(e[@"summary"])], QF(16, NO), QC(kQText2), 0, NSMaxY(ht.frame) + 6, QW - bb.frame.size.width - 20);
  CGFloat y = NSMaxY(hs.frame) + 24;
  NSDictionary *run = nil;
  id u = QParseJSON(self.updJsonText);
  for (NSDictionary *r in [u isKindOfClass:[NSDictionary class]] ? u[@"runs"] : @[]) {
    NSString *at = QStr(r[@"finishedAt"]).length ? QStr(r[@"finishedAt"]) : QStr(r[@"startedAt"]);
    if ([at isEqualToString:QStr(e[@"at"])]) run = r;
  }
  NSMutableArray *rows = [NSMutableArray array];
  for (NSDictionary *p in run[@"programs"]) {
    NSString *act = [QStr(p[@"action"]) capitalizedString];
    NSString *res = QStr(p[@"result"]);
    [rows addObject:@[QStr(p[@"name"]), [NSString stringWithFormat:@"%@%@", act.length ? [act stringByAppendingString:@": "] : @"", QStr(p[@"message"]).length ? QStr(p[@"message"]) : res], res]];
  }
  for (id st in run[@"steps"]) {
    if ([st isKindOfClass:[NSDictionary class]]) {
      NSString *key = QStr(st[@"key"]);
      NSString *name = QStr(st[@"title"]).length ? QStr(st[@"title"]) : QStr(st[@"name"]).length ? QStr(st[@"name"])
        : [key isEqualToString:@"macos-updates"] ? @"macOS updates" : [key isEqualToString:@"homebrew"] ? @"Homebrew" : [key hasPrefix:@"appstore"] || [key hasPrefix:@"app-store"] ? @"App Store updates" : key;
      [rows addObject:@[name, QStr(st[@"message"]), QStr(st[@"result"]).length ? QStr(st[@"result"]) : QStr(st[@"state"])]];
    }
    else if ([QStr(st) length]) [rows addObject:@[QStr(st), @"", @"done"]];
  }
  if ([run[@"restartNeeded"] boolValue]) [rows addObject:@[@"Restart", @"The Mac needs a restart to finish.", @"attention"]];
  y = [self section:@"What was done" y:y];
  QCard *c = QMakeListCard(col, y, QW);
  CGFloat cy = 0;
  if (!rows.count) {
    QRow *r = QMakeRow(c, 0, 56, NO, nil, NULL, 0);
    QLine(r, @"Nothing was changed in this update.", QF(15, NO), QC(kQText3), 22, 18, QW - 44, NSTextAlignmentLeft);
    cy = 56;
  }
  for (NSInteger i = 0; i < (NSInteger)rows.count; i++) {
    NSArray *rw = rows[i];
    NSString *res = rw[2];
    NSString *k = [res isEqualToString:@"failed"] ? @"failed" : [res isEqualToString:@"attention"] || [res isEqualToString:@"skipped"] ? @"attention" : [res isEqualToString:@"started"] ? @"started" : @"done";
    QRow *r = QMakeRow(c, cy, 64, i > 0, nil, NULL, i);
    QMakeIcon(r, k, 22, 22, 20);
    NSTextField *n = QLine(r, rw[0], QF(15, YES), QC(kQInk), 58, 14, QW - 80, NSTextAlignmentLeft);
    NSTextField *t = QText(r, rw[1], QF(14, NO), [k isEqualToString:@"failed"] ? QC(0x9F1F14) : [k isEqualToString:@"attention"] ? QC(0x93370D) : QC(kQText4), 58, NSMaxY(n.frame) + 2, QW - 80);
    CGFloat rh = MAX(64, NSMaxY(t.frame) + 14);
    r.frame = NSMakeRect(0, cy, QW, rh);
    cy += rh;
  }
  QFinishListCard(c, cy);
  [self endColumn:NSMaxY(c.frame)];
}

// ------------------------------------------------------------------ Settings
- (void)remToggled:(id)s { self.dayPop.enabled = self.everyPop.enabled = self.remSwitch.on; [self doSaveSettings]; }
- (void)dayChosen:(id)s { [self doSaveSettings]; }
// How often: saved at once, then the row is drawn again with the right day choice.
- (void)everyChosen:(id)s { [self doSaveSettings]; [self rebuild]; }
- (void)setSave:(id)s { [self saveReportNow]; }

// Settings > "Who to ask for help": Save keeps both texts (cleaned as when they are read) as the
// helper file, Remove deletes it; the sidebar's card changes at once and a note says what happened.
- (void)helperSay:(NSString *)t bad:(BOOL)bad {
  self.helperNote = t;
  self.helperNoteBad = bad;
  if ([self.curPage isEqualToString:@"settings"]) [self rebuild];
}
- (void)helperSave:(id)s {
  NSString *name = QHelperText(self.helpNameBox.stringValue), *contact = QHelperText(self.helpContactBox.stringValue);
  if (!name || !contact) { [self helperSay:@"Fill in both the name and the phone or email." bad:YES]; return; }
  if (![self writeHelperName:name contact:contact]) { [self helperSay:@"It could not be saved. Please try again." bad:YES]; return; }
  self.helpNameBox = nil;   // the boxes show what was saved
  self.helpContactBox = nil;
  [self placeHelpCard];
  [self helperSay:@"Saved. The sidebar now shows it." bad:NO];
}
- (void)helperRemove:(id)s {
  if (![self writeHelperName:nil contact:nil]) { [self helperSay:@"It could not be saved. Please try again." bad:YES]; return; }
  self.helpNameBox = nil;
  self.helpContactBox = nil;
  [self placeHelpCard];
  [self helperSay:@"Removed. The sidebar no longer shows anyone to ask." bad:NO];
}

// A settings card: its title, its words, and (at its right) a button; returns the card.
- (QCard *)settingsCard:(NSString *)title text:(NSString *)text y:(CGFloat)y right:(CGFloat)rw {
  QCard *c = QMakeCard(self.col, y, QW, 0xFFFFFF, kQLine);
  NSTextField *h = QLine(c, title, QSignFont(20), QC(kQInk), 28, 24, QW - 56 - rw, NSTextAlignmentLeft);
  NSTextField *t = QText(c, text, QF(15, NO), QC(kQText3), 28, NSMaxY(h.frame) + 4, QW - 56 - rw);
  c.frame = NSMakeRect(0, y, QW, NSMaxY(t.frame) + 24);
  return c;
}

- (void)buildSettings {
  NSView *col = self.col;
  CGFloat y = [self heading:@"Settings" sub:@"" y:0] + 20;
  NSDictionary *st = [self settingsDict];
  // the reminder: changes are saved as they are made
  QCard *c = [self settingsCard:@"Reminder" text:@"A small notice asks if you'd like to check your Mac, unless it was checked recently. It never starts anything by itself." y:y right:90];
  self.remSwitch = [[QSwitch alloc] initWithFrame:NSMakeRect(QW - 28 - 52, 26, 52, 30)];
  self.remSwitch.on = [st[@"reminder"] boolValue];
  self.remSwitch.target = self;
  self.remSwitch.action = @selector(remToggled:);
  [c addSubview:self.remSwitch];
  CGFloat cy = c.frame.size.height - 8;
  // "Remind me [Every day | Every week | Every month] (on [Monday] | on day [1]) at 10:00 AM"
  NSString *every = st[@"reminderEvery"];
  self.remShown = every;
  QLine(c, @"Remind me", QF(15, NO), QC(kQInk), 28, cy + 10, 84, NSTextAlignmentLeft);
  self.everyPop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(110, cy + 4, 136, 30) pullsDown:NO];
  [self.everyPop addItemsWithTitles:@[@"Every day", @"Every week", @"Every month"]];
  [self.everyPop selectItemAtIndex:[every isEqualToString:@"day"] ? 0 : [every isEqualToString:@"week"] ? 1 : 2];
  self.everyPop.enabled = self.remSwitch.on;
  self.everyPop.font = QF(15, NO);
  self.everyPop.target = self;
  self.everyPop.action = @selector(everyChosen:);
  [c addSubview:self.everyPop];
  CGFloat x = 256;
  self.dayPop = nil;
  if (![every isEqualToString:@"day"]) {
    BOOL wk = [every isEqualToString:@"week"];
    NSString *on = wk ? @"on" : @"on day";
    CGFloat ow = QLabelW(on, QF(15, NO)) + 6;
    QLine(c, on, QF(15, NO), QC(kQInk), x, cy + 10, ow, NSTextAlignmentLeft);
    x += ow + 2;
    self.dayPop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(x, cy + 4, wk ? 124 : 72, 30) pullsDown:NO];
    if (wk) [self.dayPop addItemsWithTitles:@[@"Monday", @"Tuesday", @"Wednesday", @"Thursday", @"Friday", @"Saturday", @"Sunday"]];
    else for (int i = 1; i <= 28; i++) [self.dayPop addItemWithTitle:[NSString stringWithFormat:@"%d", i]];
    [self.dayPop selectItemAtIndex:[st[wk ? @"reminderWeekday" : @"reminderDay"] intValue] - 1];
    self.dayPop.enabled = self.remSwitch.on;
    self.dayPop.font = QF(15, NO);
    self.dayPop.target = self;
    self.dayPop.action = @selector(dayChosen:);
    [c addSubview:self.dayPop];
    x += self.dayPop.frame.size.width + 10;
  }
  QLine(c, @"at 10:00 AM", QF(15, NO), QC(kQInk), x, cy + 10, 120, NSTextAlignmentLeft);
  self.settingsNote = QLine(c, self.saveNote ?: @"", QF(14, NO), QC(0x067647), 28, cy + 46, QW - 56, NSTextAlignmentLeft);
  c.frame = NSMakeRect(0, y, QW, cy + 46 + (self.saveNote.length ? 22 : 0) + 22);
  y = NSMaxY(c.frame) + 20;
  // the report
  c = [self settingsCard:@"Save a report" text:@"Save your latest check as a file you can keep, print, or send to someone yourself. The app never sends anything." y:y right:170];
  QButton *b = QBtn(c, @"Save report...", 1, self, @selector(setSave:), 0, 0);
  [b setFrameOrigin:NSMakePoint(QW - 28 - b.frame.size.width, (c.frame.size.height - kQBtnH) / 2)];
  y = NSMaxY(c.frame) + 20;
  // who to ask for help: the sidebar's "Need a hand?" card (docs/DESIGN.md). The boxes show what is
  // set; drawn again on the same page (after a note) they keep what was typed.
  if (self.entering) { self.helperNote = nil; self.helperNoteBad = NO; }
  NSDictionary *hp = [self helperInfo];
  NSString *hn = hp[@"name"], *hc = hp[@"contact"];
  if (!self.entering && self.helpNameBox) { hn = self.helpNameBox.stringValue; hc = self.helpContactBox.stringValue; }
  c = [self settingsCard:@"Who to ask for help" text:@"Shown at the bottom of the sidebar under \"Need a hand?\", so people know who to call or email. Whoever looks after this computer can change it here." y:y right:0];
  CGFloat fy = c.frame.size.height - 4, fw = floor((QW - 56 - 20) / 2);
  QLine(c, @"Name", QF(14, YES), QC(kQInk), 28, fy, fw, NSTextAlignmentLeft);
  QLine(c, @"Phone or email", QF(14, YES), QC(kQInk), 28 + fw + 20, fy, fw, NSTextAlignmentLeft);
  self.helpNameBox = HelperBox(c, hn, @"Name", 28, fy + 24, fw, self, @selector(helperSave:));
  self.helpContactBox = HelperBox(c, hc, @"Phone or email", 28 + fw + 20, fy + 24, fw, self, @selector(helperSave:));
  CGFloat by = fy + 24 + 40 + 20;
  QButton *hs = QBtn(c, @"Save", 0, self, @selector(helperSave:), 28, by);
  self.helpRemove = QBtn(c, @"Remove", 1, self, @selector(helperRemove:), NSMaxX(hs.frame) + 12, by);
  self.helpRemove.hidden = hp == nil;   // only when someone is set
  CGFloat ch = by + kQBtnH + 24;
  self.helpNote = nil;
  if (self.helperNote.length) {
    self.helpNote = QText(c, self.helperNote, QF(14, NO), self.helperNoteBad ? QC(0x9F1F14) : QC(0x067647), 28, by + kQBtnH + 12, QW - 56);
    ch = NSMaxY(self.helpNote.frame) + 22;
  }
  c.frame = NSMakeRect(0, y, QW, ch);
  y = NSMaxY(c.frame) + 20;
  // privacy
  c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  NSTextField *h = QLine(c, @"Privacy", QSignFont(20), QC(kQInk), 28, 24, QW - 56, NSTextAlignmentLeft);
  QMakeLineIcon(c, @"lock", kQGreen, 28, NSMaxY(h.frame) + 12, 20);
  NSTextField *t = QText(c, @"Your checks stay on this Mac and are never sent anywhere. The app never reads your saved passwords, browsing history, cookies or personal files. From your web browsers, it notes only their add-ons, search engine and the websites allowed to send you notifications.", QF(15, NO), QC(kQText2), 60, NSMaxY(h.frame) + 10, QW - 88);
  NSTextField *d = QText(c, [@"Saved checks: " stringByAppendingString:self.dataDir], QF(13, NO), QC(kQText4), 28, NSMaxY(t.frame) + 10, QW - 56);
  c.frame = NSMakeRect(0, y, QW, NSMaxY(d.frame) + 24);
  y = NSMaxY(c.frame) + 20;
  // uninstall
  if (QExists([self.dataDir stringByAppendingPathComponent:@"uninstall-qac-mac.sh"])) {
    c = [self settingsCard:@"Uninstall" text:@"Removes the app and its reminder. You can choose to keep your past checks." y:y right:150];
    QButton *u = QBtn(c, @"Uninstall...", 2, self, @selector(uninstallPressed:), 0, 0);
    [u setFrameOrigin:NSMakePoint(QW - 28 - u.frame.size.width, (c.frame.size.height - kQBtnH) / 2)];
  } else {
    c = [self settingsCard:@"Uninstall" text:@"Quit the app, then open the Applications folder and drag QAC Mac Guardian to the Trash. If you used the reminder, turn it off above first. Your saved checks stay in the folder named under Privacy; drag that folder to the Trash too if you do not want them." y:y right:0];
  }
  y = NSMaxY(c.frame) + 20;
  QLine(col, @"QAC Mac Guardian, version " QAC_VERSION, QF(13, NO), QC(kQText4), 4, y, 300, NSTextAlignmentLeft);
  QLine(col, @"Made to help keep your Mac safe and up to date", QF(13, NO), QC(kQText4), QW - 404, y, 400, NSTextAlignmentRight);
  [self endColumn:y + 20];
}

// ------------------------------------------------------------------ Checking
static NSArray *GroupTitles(void) { return @[@"This Mac", @"macOS updates", @"Security", @"Apps", @"Network and backup", @"Saving the check"]; }
static NSArray *GroupIcons(void) { return @[@"laptop", @"refresh", @"shield", @"grid", @"globe", @"archive"]; }
static NSArray *GroupSteps(void) {
  return @[@[@"Computer", @"macOS version", @"Storage", @"Battery"], @[@"Software updates", @"Waiting updates"], @[@"Security settings", @"User accounts"],
           @[@"Installed apps", @"Browser extensions", @"Program updates"], @[@"Network settings", @"Backups"], @[@"Saving"]];
}
static NSDictionary *StepWords(void) {
  return @{@"Computer": @"Reading the model and serial number", @"macOS version": @"Reading the macOS version", @"Storage": @"Checking the disk and free space",
           @"Battery": @"Checking the battery", @"Software updates": @"Reading the software update settings",
           @"Waiting updates": @"Asking Apple for waiting updates. This can take a few minutes.",
           @"Security settings": @"Checking FileVault, the firewall and other security settings", @"User accounts": @"Listing the user accounts",
           @"Installed apps": @"Listing the installed apps", @"Browser extensions": @"Checking the browser add-ons",
           @"Program updates": @"Looking for newer versions of apps. This can take a minute.", @"Network settings": @"Checking the network settings",
           @"Backups": @"Checking Time Machine and iCloud", @"Saving": @"Saving the check"};
}

// One line of the check, as assess-mac.sh sends it (passed on by qac-check.sh).
- (void)checkLine:(NSDictionary *)m {
  NSString *t = QStr(m[@"t"]);
  if ([t isEqualToString:@"start"]) { if ([m[@"total"] integerValue] > 0) self.stepTotal = [m[@"total"] integerValue]; }
  else if ([t isEqualToString:@"step"] && !self.checkEnded) {
    NSString *name = QStr(m[@"name"]);
    NSInteger gi = -1;
    NSArray *gs = GroupSteps();
    for (NSInteger i = 0; i < (NSInteger)gs.count; i++) if ([gs[i] containsObject:name]) gi = i;
    if (gi < 0) gi = MAX(0, self.groupIndex);
    for (NSInteger i = 0; i < gi; i++) self.groupStates[i] = @"done";
    self.groupStates[gi] = @"running";
    self.groupDetails[gi] = StepWords()[name] ?: name;
    self.groupIndex = gi;
    self.stepCount++;
  } else if ([t isEqualToString:@"done"]) { self.checkEnded = YES; for (NSInteger i = 0; i < 6; i++) self.groupStates[i] = @"done"; }
  // A "fatal" line's message is the collector's raw text (it can hold a file path): it is never shown.
  // qac-check.sh turns it into the plain error of the "end" line and keeps the raw text in last-check-error.txt.
  else if ([t isEqualToString:@"fatal"]) { }
  else if ([t isEqualToString:@"warn"]) { if (QStr(m[@"message"]).length) [self.warns addObject:QStr(m[@"message"])]; }
  else if ([t isEqualToString:@"end"]) { if (QStr(m[@"error"]).length) self.checkErr = QStr(m[@"error"]); }
  [self rebuild];
}

// A status line at the right of a row: a dot (or a turning arc) and a word.
static void RowStatus(NSView *r, NSString *state, CGFloat rightX, CGFloat midY) {
  NSString *word = [state isEqualToString:@"done"] ? @"Done" : [state isEqualToString:@"running"] ? @"Checking" : [state isEqualToString:@"failed"] ? @"Not finished" : @"Waiting";
  NSColor *c = [state isEqualToString:@"done"] ? QC(0x067647) : [state isEqualToString:@"running"] ? QC(kQGreen) : [state isEqualToString:@"failed"] ? QC(0x9F1F14) : QC(kQText4);
  NSFont *f = [state isEqualToString:@"pending"] ? QF(14, NO) : QF(14, YES);
  CGFloat tw = QLabelW(word, f);
  QLine(r, word, f, c, rightX - tw, midY - 9, tw, NSTextAlignmentLeft);
  QIcon *ic = QMakeIcon(r, state, rightX - tw - 8 - 20, midY - 10, 20);
  if ([state isEqualToString:@"running"]) {
    QPulse *pu = [[QPulse alloc] initWithFrame:NSInsetRect(ic.frame, -7, -7)];
    [r addSubview:pu positioned:NSWindowBelow relativeTo:ic];
  }
}

- (void)buildChecking {
  NSView *col = self.col;
  BOOL failed = self.checkFailed, done = self.checkEnded && !failed, stopped = self.checkStopping;
  CGFloat y = 0;
  if (failed || done) {
    // the end: a big mark, and what happens next
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    QIcon *ic = QMakeIcon(c, failed ? @"failed" : @"done", 32, 28, 64);
    if (done && !self.checkDoneShown) { self.checkDoneShown = YES; [ic drawInAfter:0]; }
    [self followRow:nil key:@"check end"];
    CGFloat x0 = 32 + 64 + 28, w = QW - x0 - 32;
    NSTextField *h = QText(c, failed ? (self.checkErr.length ? @"The check could not be finished" : @"The check stopped before it finished") : @"All done", QSignFont(34), QC(kQInk), x0, 28, w);
    NSTextField *s = QText(c, failed ? (self.checkErr.length ? self.checkErr : @"Try again. If it keeps happening, restart your Mac first.") : @"Opening your results.", QF(16, NO), QC(kQText2), x0, NSMaxY(h.frame) + 8, w);
    CGFloat ch = MAX(NSMaxY(s.frame), 28 + 64) + 28;
    [ic setFrameOrigin:NSMakePoint(32, (ch - 64) / 2)];
    c.frame = NSMakeRect(0, y, QW, ch);
    y = NSMaxY(c.frame) + 24;
  } else {
    NSString *sub = @"Please leave this window open. This only looks: nothing on your Mac is changed.";
    // (Home's Start shows the score first; Update now and the sidebar's Updates go straight on)
    if (self.thenUpdates) sub = [([self.thenNav isEqualToString:@"home"] ? @"Step 1 of 2: when the check is done, you see your score, then the updates. " : @"Step 1 of 2: when the check is done, the updates open. ") stringByAppendingString:sub];
    y = [self heading:self.checkAgain ? @"Checking your Mac again" : @"Checking your Mac" sub:stopped ? @"Stopping..." : sub y:0] + 24;
    // how far it is
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    NSInteger gi = MAX(0, MIN(5, self.groupIndex));
    double frac = MIN(0.98, (double)MAX(0, self.stepCount - 1) / MAX(1, self.stepTotal));
    QLine(c, self.stepCount ? [NSString stringWithFormat:@"Part %ld of 6: %@", (long)gi + 1, GroupTitles()[gi]] : @"Getting ready", QSignFont(22), QC(kQInk), 28, 24, QW - 56 - 120, NSTextAlignmentLeft);
    QLine(c, [NSString stringWithFormat:@"%ld%%", (long)lround(frac * 100)], QF(15, NO), QC(kQText3), QW - 28 - 120, 28, 120, NSTextAlignmentRight);
    QBar *pi = [[QBar alloc] initWithFrame:NSMakeRect(28, 64, QW - 56, 12)];
    [c addSubview:pi];
    [pi animateTo:frac from:self.checkFracShown];
    self.checkFracShown = frac;
    NSString *now = self.stepCount ? QStr(self.groupDetails[gi]) : @"Starting the check";
    NSTextField *nl = QText(c, now.length ? now : @"Working", QF(15, NO), QC(kQText2), 28, 90, QW - 56);
    c.frame = NSMakeRect(0, y, QW, NSMaxY(nl.frame) + 24);
    y = NSMaxY(c.frame) + 24;
  }
  if (!failed) {
    QCard *c = QMakeListCard(col, y, QW);
    CGFloat cy = 0;
    NSArray *titles = GroupTitles();
    if (self.groupShown.count != titles.count) self.groupShown = [NSMutableArray arrayWithArray:@[@"", @"", @"", @"", @"", @""]];
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
      NSString *st = self.groupStates[i];
      QRow *r = QMakeRow(c, cy, 64, i > 0, nil, NULL, i);
      if ([st isEqualToString:@"running"]) { r.fill = QC(0xF9FAFB); [self followRow:r key:[NSString stringWithFormat:@"check %ld", (long)i]]; }
      QMakeTile(r, GroupIcons()[i], [st isEqualToString:@"pending"] ? @"grey" : @"green", 22, 12, 40);
      QLine(r, titles[i], QF(16, YES), [st isEqualToString:@"pending"] ? QC(kQText4) : QC(kQInk), 78, 21, QW - 78 - 200, NSTextAlignmentLeft);
      RowStatus(r, st, QW - 22, 32);
      for (NSView *v in r.subviews) {
        if (![v isKindOfClass:[QIcon class]]) continue;
        if ([st isEqualToString:@"done"] && ![self.groupShown[i] isEqualToString:st] && [self.groupShown[i] length]) [(QIcon *)v drawInAfter:0];
      }
      self.groupShown[i] = st;
      cy += 64;
    }
    QFinishListCard(c, cy);
    y = NSMaxY(c.frame) + 20;
    if (self.warns.count && done) {
      for (NSString *w in self.warns) {
        NSTextField *l = QText(col, w, QF(14, NO), QC(0x93370D), 0, y, QW);
        y = NSMaxY(l.frame) + 6;
      }
    }
  }
  [self endColumn:y];
  if (failed) [self setBarText:@"Nothing on your Mac was changed." main:@"Back to Overview" mainOn:YES second:@"" secondOn:NO visible:YES];
  else [self setBarText:done ? @"Opening your results..." : @"This only looks; nothing is changed." main:@"" mainOn:NO second:(done ? @"" : @"Stop") secondOn:(!stopped && ![self.groupStates[5] isEqualToString:@"running"]) visible:YES];
}

@end
