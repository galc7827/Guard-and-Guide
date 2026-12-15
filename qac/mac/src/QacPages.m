// QAC Mac Updater: the Overview, History, Settings and Checking pages (all drawn natively).
#import "Qac.h"

static NSString *KindLabel(NSString *k, NSString *verdict) {
  if ([k isEqualToString:@"pup"]) return @"Unwanted";
  if ([k isEqualToString:@"remote"]) return @"Remote access";
  if ([k isEqualToString:@"old"]) return @"Outdated";
  if ([k isEqualToString:@"unknown"]) return @"Unknown maker";
  if ([k isEqualToString:@"flag"]) return [verdict isEqualToString:@"remove"] ? @"Not needed" : @"Look into it";
  return @"";
}

// A card for one check result that needs a look (or any other); returns the y below it.
static CGFloat ItemCard(NSView *col, CGFloat y, NSDictionary *it) {
  QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
  NSString *st = QStr(it[@"status"]);
  QMakeIcon(c, st, 18, 18, 22);
  CGFloat ty = 16;
  QLine(c, QStr(it[@"title"]), QF(15, YES), QC(0x101828), 54, ty, 330, NSTextAlignmentLeft);
  NSTextField *d = QLine(c, QStr(it[@"detail"]), QF(13, YES), QStatusColor(st), 390, ty + 1, QW - 390 - 20, NSTextAlignmentRight);
  d.textColor = [st isEqualToString:@"fail"] ? QC(0xB42318) : [st isEqualToString:@"warn"] ? QC(0xB54708) : QC(0x667085);
  ty += 24;
  if ([QStr(it[@"explain"]) length]) {
    NSTextField *e = QText(c, QStr(it[@"explain"]), QF(13, NO), QC(0x475467), 54, ty, QW - 54 - 20);
    ty = NSMaxY(e.frame) + 8;
  }
  if ([QStr(it[@"action"]) length]) {
    QCard *a = QMakeCard(c, ty, QW - 54 - 20, 0xEFF4FF, 0xFFFFFFFF);
    a.frame = NSMakeRect(54, ty, QW - 74, 30);
    a.radius = 8;
    NSTextField *t = QText(a, [@"What to do: " stringByAppendingString:QStr(it[@"action"])], QF(13, NO), QC(0x1D4ED8), 12, 7, QW - 74 - 24);
    a.frame = NSMakeRect(54, ty, QW - 74, NSMaxY(t.frame) + 8);
    ty = NSMaxY(a.frame) + 6;
  }
  c.frame = NSMakeRect(0, y, QW, ty + 12);
  return NSMaxY(c.frame) + 12;
}

// A card for an optional extra step: something that can be done but is not expected, and is
// not in the score (a calm blue look, not a warning); returns the y below it.
static CGFloat OptionalCard(NSView *col, CGFloat y, NSDictionary *it) {
  QCard *c = QMakeCard(col, y, QW, 0xF5F8FF, 0xD1E0FF);
  QMakeIcon(c, @"info", 18, 18, 22);
  CGFloat ty = 16;
  QLine(c, QStr(it[@"title"]), QF(15, YES), QC(0x101828), 54, ty, 330, NSTextAlignmentLeft);
  QLine(c, QStr(it[@"detail"]), QF(13, YES), QC(0x667085), 390, ty + 1, QW - 390 - 20, NSTextAlignmentRight);
  ty += 24;
  if ([QStr(it[@"explain"]) length]) {
    NSTextField *e = QText(c, QStr(it[@"explain"]), QF(13, NO), QC(0x475467), 54, ty, QW - 54 - 20);
    ty = NSMaxY(e.frame) + 8;
  }
  if ([QStr(it[@"action"]) length]) {
    QCard *a = QMakeCard(c, ty, QW - 54 - 20, 0xFFFFFF, 0xD1E0FF);
    a.frame = NSMakeRect(54, ty, QW - 74, 30);
    a.radius = 8;
    NSTextField *t = QText(a, [@"What to do: " stringByAppendingString:QStr(it[@"action"])], QF(13, NO), QC(0x1D4ED8), 12, 7, QW - 74 - 24);
    a.frame = NSMakeRect(54, ty, QW - 74, NSMaxY(t.frame) + 8);
    ty = NSMaxY(a.frame) + 6;
  }
  c.frame = NSMakeRect(0, y, QW, ty + 12);
  return NSMaxY(c.frame) + 12;
}

@implementation QApp (Pages)

- (void)ovCheck:(id)s { [self startCheck:[self.model[@"score"] isKindOfClass:[NSNumber class]] thenUpdates:NO]; }
- (void)ovUpdate:(id)s { [self goUpdates]; }
- (void)ovSave:(id)s { [self saveReportNow]; }

- (CGFloat)heading:(NSString *)t sub:(NSString *)sub y:(CGFloat)y {
  NSTextField *h = QLine(self.col, t, [NSFont systemFontOfSize:26 weight:NSFontWeightBold], QC(0x101828), 0, y, 480, NSTextAlignmentLeft);
  y = NSMaxY(h.frame) + 2;
  if (sub.length) { NSTextField *s = QLine(self.col, sub, QF(13, NO), QC(0x667085), 0, y, 480, NSTextAlignmentLeft); y = NSMaxY(s.frame); }
  return y;
}

- (CGFloat)section:(NSString *)t y:(CGFloat)y {
  NSTextField *h = QLine(self.col, t, QF(16, YES), QC(0x101828), 0, y + 8, QW, NSTextAlignmentLeft);
  return NSMaxY(h.frame) + 10;
}

// ------------------------------------------------------------------ Overview
- (void)buildOverview { [self buildReportFor:self.model detail:NO]; }

// The report; detail: one past check shown from History (a way back, no buttons to act).
- (void)buildReportFor:(NSDictionary *)m detail:(BOOL)detail {
  NSView *col = self.col;
  CGFloat y = 0;
  if (![m[@"score"] isKindOfClass:[NSNumber class]]) {
    NSString *first = m ? @"Welcome" : @"Welcome";
    y = [self heading:[NSString stringWithFormat:@"%@ to QAC Mac Updater", first] sub:@"Keep this Mac healthy, up to date and safe." y:0] + 24;
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
    QMakeIcon(c, @"info", 24, 24, 26);
    QLine(c, @"No check yet", QF(18, YES), QC(0x101828), 64, 22, QW - 90, NSTextAlignmentLeft);
    NSTextField *t = QText(c, @"A check looks at your Mac: its storage, security settings, updates and apps. It takes a few minutes and changes nothing. Afterwards you see a score, and what to do about anything that needs a look.", QF(14, NO), QC(0x475467), 64, 52, QW - 90);
    QBtn(c, @"Check my Mac", 0, self, @selector(ovCheck:), 64, NSMaxY(t.frame) + 16);
    c.frame = NSMakeRect(0, y, QW, NSMaxY(t.frame) + 16 + 32 + 24);
    [self endColumn:NSMaxY(c.frame)];
    return;
  }
  NSDictionary *cmp = [m[@"computer"] isKindOfClass:[NSDictionary class]] ? m[@"computer"] : @{};
  NSString *name = QStr(cmp[@"name"]).length ? QStr(cmp[@"name"]) : @"Your Mac";
  NSMutableArray *sub = [NSMutableArray array];
  if ([QStr(cmp[@"os"]) length]) [sub addObject:QStr(cmp[@"os"])];
  if ([QStr(cmp[@"model"]) length]) [sub addObject:QStr(cmp[@"model"])];
  [sub addObject:detail ? [NSString stringWithFormat:@"Check of %@", QNiceDate(QStr(m[@"lastChecked"]))] : [NSString stringWithFormat:@"Checked %@", QAgo(QStr(m[@"lastChecked"]))]];
  y = [self heading:name sub:[sub componentsJoinedByString:@"  -  "] y:0];
  // buttons at the right of the heading
  if (detail) {
    QButton *bb = QBtn(col, @"Back to History", 1, self, @selector(histBack:), 0, 4);
    bb.frame = NSMakeRect(QW - bb.frame.size.width, 8, bb.frame.size.width, 32);
  } else {
    QButton *bu = QBtn(col, @"Update now", 0, self, @selector(ovUpdate:), 0, 4);
    bu.frame = NSMakeRect(QW - bu.frame.size.width, 8, bu.frame.size.width, 32);
    QButton *bc = QBtn(col, @"Check again", 1, self, @selector(ovCheck:), 0, 4);
    bc.frame = NSMakeRect(bu.frame.origin.x - 10 - bc.frame.size.width, 8, bc.frame.size.width, 32);
  }
  y += 20;
  // the score
  NSInteger score = [m[@"score"] integerValue];
  NSString *cond = QStr(m[@"condition"]);
  NSColor *tint = [cond isEqualToString:@"good"] ? QC(0x12B76A) : [cond isEqualToString:@"fair"] ? QC(0xF79009) : QC(0xF04438);
  QCard *sc = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
  QRing *ring = [[QRing alloc] initWithFrame:NSMakeRect(20, 20, 150, 150)];
  ring.score = score;
  ring.grade = QStr(m[@"grade"]);
  ring.color = tint;
  [sc addSubview:ring];
  NSTextField *hl = QText(sc, QStr(m[@"headline"]), [NSFont systemFontOfSize:20 weight:NSFontWeightBold], QC(0x101828), 196, 24, QW - 196 - 24);
  CGFloat ty = NSMaxY(hl.frame) + 6;
  NSDictionary *cn = [m[@"counts"] isKindOfClass:[NSDictionary class]] ? m[@"counts"] : @{};
  NSTextField *cl = QText(sc, [NSString stringWithFormat:@"%@ checked. %@ fine, %@ to look at.", QPlural([cn[@"pass"] integerValue] + [cn[@"warn"] integerValue] + [cn[@"fail"] integerValue] + [cn[@"info"] integerValue] + [cn[@"unknown"] integerValue], @"thing was", @"things were"),
    QStr(cn[@"pass"]), QStr([NSNumber numberWithInteger:[cn[@"warn"] integerValue] + [cn[@"fail"] integerValue]])], QF(13, NO), QC(0x667085), 196, ty, QW - 196 - 24);
  ty = NSMaxY(cl.frame) + 10;
  NSArray *held = m[@"heldDownBy"];
  if ([held isKindOfClass:[NSArray class]] && held.count) {
    QLine(sc, @"What holds the score back", QF(13, YES), QC(0x344054), 196, ty, QW - 220, NSTextAlignmentLeft);
    ty += 22;
    for (id h in held) {
      NSTextField *l = QText(sc, [@"-  " stringByAppendingString:QStr(h)], QF(13, NO), QC(0x475467), 196, ty, QW - 196 - 24);
      ty = NSMaxY(l.frame) + 3;
    }
  }
  sc.frame = NSMakeRect(0, y, QW, MAX(190, ty + 20));
  y = NSMaxY(sc.frame) + 16;
  // what changed since the check before
  NSDictionary *ch = [m[@"changes"] isKindOfClass:[NSDictionary class]] ? m[@"changes"] : nil;
  if (ch) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
    NSString *title = [ch[@"afterUpdate"] boolValue] ? @"What the update changed" : @"Since your last check";
    QLine(c, title, QF(15, YES), QC(0x101828), 20, 16, QW - 200, NSTextAlignmentLeft);
    NSString *gb = QStr(ch[@"gradeBefore"]), *ga = QStr(ch[@"gradeAfter"]);
    QLine(c, [NSString stringWithFormat:@"Score %@ %@  to  %@ %@", QStr(ch[@"scoreBefore"]), gb, QStr(ch[@"scoreAfter"]), ga], QF(13, YES), QC(0x1D4ED8), QW - 260, 17, 240, NSTextAlignmentRight);
    CGFloat cy = 44;
    NSArray *fixed = ch[@"fixed"], *np = ch[@"newProblems"], *upd = ch[@"updated"];
    if ([fixed count]) { NSTextField *l = QText(c, [@"Fixed: " stringByAppendingString:QJoin(fixed)], QF(13, NO), QC(0x067647), 20, cy, QW - 40); cy = NSMaxY(l.frame) + 4; }
    if ([np count]) { NSTextField *l = QText(c, [@"New problems: " stringByAppendingString:QJoin(np)], QF(13, NO), QC(0xB42318), 20, cy, QW - 40); cy = NSMaxY(l.frame) + 4; }
    if ([upd count]) { NSTextField *l = QText(c, [@"Updated: " stringByAppendingString:QJoin(upd)], QF(13, NO), QC(0x475467), 20, cy, QW - 40); cy = NSMaxY(l.frame) + 4; }
    if (![fixed count] && ![np count] && ![upd count]) { NSTextField *l = QText(c, @"Nothing changed.", QF(13, NO), QC(0x475467), 20, cy, QW - 40); cy = NSMaxY(l.frame) + 4; }
    if ([ch[@"stillOpen"] integerValue] > 0) { NSTextField *l = QText(c, [NSString stringWithFormat:@"Still to look at: %@.", QStr(ch[@"stillOpen"])], QF(13, NO), QC(0x475467), 20, cy, QW - 40); cy = NSMaxY(l.frame) + 4; }
    c.frame = NSMakeRect(0, y, QW, cy + 14);
    y = NSMaxY(c.frame) + 16;
  }
  // what needs a look
  NSArray *att = m[@"attention"];
  if ([att isKindOfClass:[NSArray class]] && att.count) {
    y = [self section:[NSString stringWithFormat:@"What needs a look (%lu)", (unsigned long)att.count] y:y];
    for (NSDictionary *a in att) y = ItemCard(col, y, a);
  } else {
    QCard *c = QMakeCard(col, y, QW, 0xECFDF3, 0xABEFC6);
    QMakeIcon(c, @"pass", 18, 15, 22);
    QLine(c, @"Nothing needs a look. Everything checked was fine.", QF(14, YES), QC(0x067647), 54, 17, QW - 80, NSTextAlignmentLeft);
    c.frame = NSMakeRect(0, y, QW, 52);
    y = NSMaxY(c.frame) + 16;
  }
  // optional extra steps: can be taken, not expected, not in the score
  NSArray *opt = m[@"optional"];
  if ([opt isKindOfClass:[NSArray class]] && opt.count) {
    y = [self section:@"Optional extra steps" y:y];
    NSTextField *n = QLine(col, @"Doesn't affect your score. Do them if you like.", QF(12, NO), QC(0x667085), 0, y - 6, QW, NSTextAlignmentLeft);
    y = NSMaxY(n.frame) + 8;
    for (NSDictionary *a in opt) y = OptionalCard(col, y, a);
  }
  // programs
  NSDictionary *pr = [m[@"programs"] isKindOfClass:[NSDictionary class]] ? m[@"programs"] : nil;
  if ([pr[@"flagged"] count]) {
    y = [self section:@"Programs to look at" y:y];
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
    CGFloat cy = 8;
    for (NSDictionary *p in pr[@"flagged"]) {
      QLine(c, QStr(p[@"name"]), QF(14, YES), QC(0x101828), 20, cy + 6, 260, NSTextAlignmentLeft);
      NSString *lab = KindLabel(QStr(p[@"kind"]), QStr(p[@"verdict"]));
      if (lab.length) QLine(c, lab, QF(12, YES), QC(0xB54708), 290, cy + 7, 120, NSTextAlignmentLeft);
      NSTextField *w = QText(c, QStr(p[@"why"]), QF(12, NO), QC(0x667085), 20, cy + 26, QW - 40);
      cy = NSMaxY(w.frame) + 8;
    }
    c.frame = NSMakeRect(0, y, QW, cy + 6);
    y = NSMaxY(c.frame) + 12;
  }
  // everything that was checked
  y = [self section:@"Everything that was checked" y:y];
  for (NSDictionary *s in m[@"sections"]) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
    QLine(c, QStr(s[@"title"]), QF(14, YES), QC(0x101828), 20, 14, QW - 40, NSTextAlignmentLeft);
    CGFloat cy = 44;
    for (NSDictionary *it in s[@"items"]) {
      QMakeIcon(c, QStr(it[@"status"]), 20, cy + 1, 16);
      QLine(c, QStr(it[@"title"]), QF(13, YES), QC(0x344054), 46, cy, 270, NSTextAlignmentLeft);
      QLine(c, QStr(it[@"detail"]), QF(13, NO), QC(0x667085), 324, cy, QW - 324 - 20, NSTextAlignmentLeft);
      cy += 26;
    }
    c.frame = NSMakeRect(0, y, QW, cy + 10);
    y = NSMaxY(c.frame) + 12;
  }
  if (!detail) QBtn(col, @"Save report", 1, self, @selector(ovSave:), 0, y + 4);
  [self endColumn:y + 48];
}

// ------------------------------------------------------------------ History
- (void)histBack:(id)s { self.curPage = @"history"; [self rebuild]; }
- (void)histClicked:(NSButton *)b { self.histIndex = b.tag; self.curPage = @"historydetail"; [self rebuild]; }
- (void)testHistDetail:(NSInteger)i { self.histIndex = i; self.curPage = @"historydetail"; [self rebuild]; }

- (void)buildHistory {
  NSView *col = self.col;
  CGFloat y = [self heading:@"History" sub:@"Every check and update on this Mac. Click one to see it." y:0] + 22;
  NSArray *h = self.model[@"history"];
  if (![h isKindOfClass:[NSArray class]] || !h.count) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
    QLine(c, @"Nothing yet. Your checks and updates are listed here.", QF(14, NO), QC(0x667085), 20, 22, QW - 40, NSTextAlignmentLeft);
    c.frame = NSMakeRect(0, y, QW, 64);
    [self endColumn:NSMaxY(c.frame)];
    return;
  }
  for (NSInteger i = 0; i < (NSInteger)h.count; i++) {
    NSDictionary *e = h[i];
    BOOL chk = [QStr(e[@"kind"]) isEqualToString:@"check"];
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
    NSInteger hs = [e[@"score"] integerValue];
    QMakeIcon(c, chk ? (hs >= 90 ? @"pass" : hs >= 70 ? @"warn" : @"fail") : @"started", 18, 17, 22);
    QLine(c, chk ? @"Check" : @"Update", QF(15, YES), QC(0x101828), 54, 14, 200, NSTextAlignmentLeft);
    QLine(c, QNiceDate(QStr(e[@"at"])), QF(12, NO), QC(0x667085), 54, 34, 300, NSTextAlignmentLeft);
    NSTextField *s = QText(c, QStr(e[@"summary"]), QF(13, NO), QC(0x475467), 54, 54, QW - 54 - 130);
    CGFloat hh = MAX(NSMaxY(s.frame) + 14, 72);
    if (chk) {
      NSColor *col2 = hs >= 90 ? QC(0x12B76A) : hs >= 70 ? QC(0xF79009) : QC(0xF04438);
      QLine(c, QStr(e[@"grade"]), [NSFont systemFontOfSize:26 weight:NSFontWeightBold], col2, QW - 110, 12, 90, NSTextAlignmentRight);
      QLine(c, [NSString stringWithFormat:@"Score %ld", (long)hs], QF(12, NO), QC(0x667085), QW - 130, 46, 110, NSTextAlignmentRight);
    }
    QLine(c, @"See details", QF(12, YES), QC(0x1D4ED8), QW - 130, hh - 22, 110, NSTextAlignmentRight);
    c.frame = NSMakeRect(0, y, QW, hh);
    NSButton *hit = [[NSButton alloc] initWithFrame:c.bounds];
    hit.bordered = NO;
    hit.title = @"";
    hit.tag = i;
    hit.target = self;
    hit.action = @selector(histClicked:);
    hit.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [c addSubview:hit];
    y = NSMaxY(c.frame) + 10;
  }
  [self endColumn:y];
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
  CGFloat y = [self heading:@"Update" sub:QNiceDate(QStr(e[@"at"])) y:0];
  QButton *bb = QBtn(col, @"Back to History", 1, self, @selector(histBack:), 0, 4);
  bb.frame = NSMakeRect(QW - bb.frame.size.width, 8, bb.frame.size.width, 32);
  y += 22;
  NSDictionary *run = nil;
  id u = QParseJSON(self.updJsonText);
  for (NSDictionary *r in [u isKindOfClass:[NSDictionary class]] ? u[@"runs"] : @[]) {
    NSString *at = QStr(r[@"finishedAt"]).length ? QStr(r[@"finishedAt"]) : QStr(r[@"startedAt"]);
    if ([at isEqualToString:QStr(e[@"at"])]) run = r;
  }
  QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
  QLine(c, QStr(e[@"summary"]), QF(16, YES), QC(0x101828), 20, 18, QW - 40, NSTextAlignmentLeft);
  CGFloat cy = 52;
  NSMutableArray *rows = [NSMutableArray array];
  for (NSDictionary *p in run[@"programs"]) {
    NSString *act = [QStr(p[@"action"]) capitalizedString];
    NSString *res = QStr(p[@"result"]);
    [rows addObject:@[QStr(p[@"name"]), [NSString stringWithFormat:@"%@%@", act.length ? [act stringByAppendingString:@": "] : @"", QStr(p[@"message"]).length ? QStr(p[@"message"]) : res], res]];
  }
  for (id st in run[@"steps"]) {
    if ([st isKindOfClass:[NSDictionary class]]) [rows addObject:@[QStr(st[@"title"]).length ? QStr(st[@"title"]) : QStr(st[@"name"]), QStr(st[@"message"]), QStr(st[@"result"])]];
    else if ([QStr(st) length]) [rows addObject:@[QStr(st), @"", @"done"]];
  }
  if ([run[@"restartNeeded"] boolValue]) [rows addObject:@[@"Restart", @"The Mac needs a restart to finish.", @"attention"]];
  if (!rows.count) { NSTextField *t = QText(c, @"Nothing was changed in this update.", QF(13, NO), QC(0x667085), 20, cy, QW - 40); cy = NSMaxY(t.frame) + 4; }
  for (NSArray *r in rows) {
    NSString *res = r[2];
    NSString *k = [res isEqualToString:@"failed"] ? @"failed" : [res isEqualToString:@"attention"] || [res isEqualToString:@"skipped"] ? @"attention" : @"done";
    QMakeIcon(c, k, 20, cy + 2, 20);
    QLine(c, r[0], QF(14, YES), QC(0x101828), 54, cy, QW - 74, NSTextAlignmentLeft);
    CGFloat ny = cy + 22;
    if ([r[1] length]) { NSTextField *t = QText(c, r[1], QF(12, NO), QC(0x667085), 54, ny, QW - 74); ny = NSMaxY(t.frame); }
    cy = ny + 14;
  }
  c.frame = NSMakeRect(0, y, QW, cy + 6);
  [self endColumn:NSMaxY(c.frame)];
}

// ------------------------------------------------------------------ Settings
- (void)remToggled:(id)s { self.dayPop.enabled = self.remSwitch.on; }
- (void)saveSettingsPressed:(id)s { [self doSaveSettings]; }
- (void)setSave:(id)s { [self saveReportNow]; }

- (void)buildSettings {
  NSView *col = self.col;
  CGFloat y = [self heading:@"Settings" sub:@"" y:0] + 18;
  NSDictionary *st = [self settingsDict];
  // the reminder
  QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
  QLine(c, @"Monthly reminder", QF(16, YES), QC(0x101828), 20, 18, 400, NSTextAlignmentLeft);
  NSTextField *t = QText(c, @"Once a month a small message offers to check your Mac. Nothing is checked until you say so.", QF(13, NO), QC(0x667085), 20, 44, QW - 120);
  self.remSwitch = [[QSwitch alloc] initWithFrame:NSMakeRect(QW - 66, 20, 46, 26)];
  self.remSwitch.on = [st[@"reminder"] boolValue];
  self.remSwitch.target = self;
  self.remSwitch.action = @selector(remToggled:);
  [c addSubview:self.remSwitch];
  CGFloat cy = NSMaxY(t.frame) + 14;
  QLine(c, @"Remind me on day", QF(13, NO), QC(0x344054), 20, cy + 4, 130, NSTextAlignmentLeft);
  self.dayPop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(152, cy, 70, 26) pullsDown:NO];
  for (int i = 1; i <= 28; i++) [self.dayPop addItemWithTitle:[NSString stringWithFormat:@"%d", i]];
  [self.dayPop selectItemAtIndex:[st[@"reminderDay"] intValue] - 1];
  self.dayPop.enabled = self.remSwitch.on;
  [c addSubview:self.dayPop];
  QLine(c, @"of each month, at 10:00", QF(13, NO), QC(0x344054), 230, cy + 4, 200, NSTextAlignmentLeft);
  QBtn(c, @"Save", 0, self, @selector(saveSettingsPressed:), 20, cy + 40);
  self.settingsNote = QLine(c, self.saveNote ?: @"", QF(13, NO), QC(0x067647), 110, cy + 47, QW - 130, NSTextAlignmentLeft);
  c.frame = NSMakeRect(0, y, QW, cy + 40 + 32 + 20);
  y = NSMaxY(c.frame) + 14;
  // the report
  c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
  QLine(c, @"Save the report", QF(16, YES), QC(0x101828), 20, 18, 400, NSTextAlignmentLeft);
  t = QText(c, @"Keep the latest report as a file, to print it or send it to someone.", QF(13, NO), QC(0x667085), 20, 44, QW - 40);
  QBtn(c, @"Save report...", 1, self, @selector(setSave:), 20, NSMaxY(t.frame) + 12);
  c.frame = NSMakeRect(0, y, QW, NSMaxY(t.frame) + 12 + 32 + 20);
  y = NSMaxY(c.frame) + 14;
  // about
  c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
  QLine(c, @"About", QF(16, YES), QC(0x101828), 20, 18, 400, NSTextAlignmentLeft);
  t = QText(c, [NSString stringWithFormat:@"QAC Mac Updater, version 1.0.0.\nIt checks this Mac, helps you update its programs and keeps a history. Nothing is sent anywhere: everything stays on this Mac.\n\nYour checks are kept in:\n%@", self.dataDir], QF(13, NO), QC(0x475467), 20, 44, QW - 40);
  c.frame = NSMakeRect(0, y, QW, NSMaxY(t.frame) + 20);
  y = NSMaxY(c.frame) + 14;
  // uninstall
  c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
  QLine(c, @"Uninstall", QF(16, YES), QC(0x101828), 20, 18, 400, NSTextAlignmentLeft);
  if (QExists([self.dataDir stringByAppendingPathComponent:@"uninstall-qac-mac.sh"])) {
    t = QText(c, @"Removes QAC Mac Updater and its reminder from this Mac. You are asked whether to keep your past checks.", QF(13, NO), QC(0x475467), 20, 44, QW - 40);
    QBtn(c, @"Uninstall...", 2, self, @selector(uninstallPressed:), 20, NSMaxY(t.frame) + 12);
    c.frame = NSMakeRect(0, y, QW, NSMaxY(t.frame) + 12 + 32 + 20);
  } else {
    t = QText(c, @"Quit the app, then open the Applications folder and drag QAC Mac Updater to the Trash. If you used the monthly reminder, turn it off above first. Your saved checks stay in the folder named under About; drag that folder to the Trash too if you do not want them.", QF(13, NO), QC(0x475467), 20, 44, QW - 40);
    c.frame = NSMakeRect(0, y, QW, NSMaxY(t.frame) + 20);
  }
  [self endColumn:NSMaxY(c.frame)];
}

// ------------------------------------------------------------------ Checking
static NSArray *GroupTitles(void) { return @[@"This Mac", @"macOS updates", @"Security", @"Apps", @"Network and backup", @"Saving the check"]; }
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
  else if ([t isEqualToString:@"fatal"]) self.checkErr = QStr(m[@"message"]);
  else if ([t isEqualToString:@"warn"]) { if (QStr(m[@"message"]).length) [self.warns addObject:QStr(m[@"message"])]; }
  else if ([t isEqualToString:@"end"]) { if (QStr(m[@"error"]).length && !self.checkErr.length) self.checkErr = QStr(m[@"error"]); }
  [self rebuild];
}

- (void)buildChecking {
  NSView *col = self.col;
  BOOL failed = self.checkFailed, done = self.checkEnded && !failed, stopped = self.checkStopping;
  CGFloat y = 4;
  QIcon *ic = QMakeIcon(col, failed ? @"failed" : done ? @"done" : @"running", 0, y, 54);
  (void)ic;
  NSString *title = failed ? (self.checkErr.length ? @"The check could not be finished" : @"The check stopped before it finished")
                           : done ? @"All done" : self.checkAgain ? @"Checking your Mac again" : @"Checking your Mac";
  NSString *sub = failed ? (self.checkErr.length ? self.checkErr : @"Try again. If it keeps happening, restart your Mac first.")
                         : done ? @"Opening your results." : stopped ? @"Stopping..." : @"Please leave this window open. This only looks: nothing on your Mac is changed.";
  NSTextField *h = QLine(col, title, [NSFont systemFontOfSize:24 weight:NSFontWeightBold], QC(0x101828), 72, y + 2, QW - 72, NSTextAlignmentLeft);
  NSTextField *s = QText(col, sub, QF(13, NO), QC(0x667085), 72, NSMaxY(h.frame) + 2, QW - 72);
  y = MAX(NSMaxY(s.frame), y + 54) + 22;
  if (!failed) {
    NSProgressIndicator *pi = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, y, QW, 10)];
    pi.style = NSProgressIndicatorStyleBar;
    pi.indeterminate = NO;
    pi.minValue = 0;
    pi.maxValue = 1;
    pi.doubleValue = done ? 1 : MIN(0.98, (double)MAX(0, self.stepCount - 1) / MAX(1, self.stepTotal));
    [col addSubview:pi];
    y += 28;
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, 0xEAECF0);
    CGFloat cy = 10;
    NSArray *titles = GroupTitles();
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
      NSString *st = self.groupStates[i];
      QMakeIcon(c, st, 20, cy + 8, 22);
      QLine(c, titles[i], QF(14, YES), [st isEqualToString:@"pending"] ? QC(0x98A2B3) : QC(0x101828), 54, cy + 6, QW - 80, NSTextAlignmentLeft);
      NSString *d = [st isEqualToString:@"running"] ? self.groupDetails[i] : @"";
      if (d.length) QLine(c, d, QF(12, NO), QC(0x667085), 54, cy + 26, QW - 80, NSTextAlignmentLeft);
      cy += 52;
    }
    c.frame = NSMakeRect(0, y, QW, cy + 6);
    y = NSMaxY(c.frame) + 14;
    if (self.warns.count && done) {
      for (NSString *w in self.warns) {
        NSTextField *l = QText(col, w, QF(13, NO), QC(0xB54708), 0, y, QW);
        y = NSMaxY(l.frame) + 6;
      }
    }
  }
  [self endColumn:y];
  if (failed) [self setBarText:@"Nothing on your Mac was changed." main:@"Back to Overview" mainOn:YES second:@"" secondOn:NO visible:YES];
  else [self setBarText:done ? @"Opening your results..." : @"This only looks; nothing is changed." main:@"" mainOn:NO second:(done ? @"" : @"Stop") secondOn:(!stopped && ![self.groupStates[5] isEqualToString:@"running"]) visible:YES];
}

@end
