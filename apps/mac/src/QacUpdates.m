// Guard & Guide for Mac: the Updates page. The steps (looking for
// updates, choose, confirm, work, done), drawn natively, driving collect/update-mac.sh (run by
// qac-update.sh) through the files of the run folder: ready, plan.json, stop, skip-N, quit-N,
// netcheck, and progress.jsonl and choices.json, which the script writes.
#import "Qac.h"

static NSString *Str(id v) { return QStr(v); }
static BOOL Truthy(id v) { return v && v != [NSNull null] && [v respondsToSelector:@selector(boolValue)] && [v boolValue]; }
static BOOL HasUpdate(NSDictionary *r) { return Truthy(r[@"canUpdate"]) || Truthy(r[@"newer"]); }
static double NowSecs(void) { return [[NSDate date] timeIntervalSince1970]; }

static BOOL Kind(NSDictionary *r, NSString *key, NSString *is) { return [Str(r[key]) isEqualToString:is]; }
static NSDictionary *Maker(NSDictionary *r) { return [r[@"maker"] isKindOfClass:[NSDictionary class]] ? r[@"maker"] : nil; }
// A newer version that cannot be put in place here (none of its downloads is known, or this account may not change the
// app): the app updates itself, and a button shows it in the Finder, to be opened there.
static BOOL UpdatesItself(NSDictionary *r) { return !Truthy(r[@"canUpdate"]) && (Truthy(r[@"newer"]) || Truthy(r[@"unsure"])) && Str(r[@"path"]).length; }
// Whether macOS asks for the Mac's password for what is chosen: a maker's installer package, or what starts a program
// with the Mac for everyone.
static BOOL AsksPassword(NSDictionary *r) {
  if (Kind(r, @"action", @"update")) return Kind(r, @"updater", @"maker") && (Truthy(r[@"asksAdmin"]) || [Str(Maker(r)[@"kind"]) isEqualToString:@"pkg"]);
  if (Kind(r, @"action", @"remove") && [r[@"starts"] isKindOfClass:[NSArray class]]) for (id x in r[@"starts"]) if ([Str(x) hasPrefix:@"/Library/"]) return YES;
  return NO;
}

// Update, Remove and Keep, as on Windows. An app that is not to be suggested again is kept: that is in the row's own
// menu ("Don't suggest it again").
static NSArray *OptionsFor(NSDictionary *r) {
  NSMutableArray *o = [NSMutableArray array];
  if (Truthy(r[@"canUpdate"])) [o addObject:@[@"update", @"Update"]];
  if (Truthy(r[@"canRemove"])) [o addObject:@[@"remove", @"Remove"]];
  if (o.count || Truthy(r[@"suggested"]) || Truthy(r[@"ignored"])) [o addObject:@[@"keep", @"Keep"]];
  return o;
}

static NSArray *Badge(NSDictionary *r) {   // the words of its pill, and the pill's kind
  NSString *k = Str(r[@"kind"]);
  if ([k isEqualToString:@"pup"]) return @[@"You may not want this", @"attention"];
  if ([k isEqualToString:@"remote"]) return @[@"Remote access", @"attention"];
  if ([k isEqualToString:@"old"]) return [Str(r[@"verdict"]) isEqualToString:@"update"] ? @[@"Old version", @"attention"] : @[@"No security fixes", @"attention"];
  if ([k isEqualToString:@"unknown"]) return @[@"Unknown maker", @"neutral"];
  if ([k isEqualToString:@"flag"]) return @[[Str(r[@"verdict"]) isEqualToString:@"remove"] ? @"Not needed" : @"Look into it", @"attention"];
  if (HasUpdate(r)) return @[@"Update available", @"ready"];
  return nil;
}

static NSString *MetaText(NSDictionary *r) {
  NSMutableArray *p = [NSMutableArray array];
  if (Str(r[@"available"]).length && HasUpdate(r)) [p addObject:[NSString stringWithFormat:@"%@%@", Str(r[@"version"]).length ? [NSString stringWithFormat:@"Version %@ to ", Str(r[@"version"])] : @"Version ", Str(r[@"available"])]];
  else if (Str(r[@"version"]).length) [p addObject:[@"Version " stringByAppendingString:Str(r[@"version"])]];
  if (Str(r[@"why"]).length) [p addObject:Str(r[@"why"])];
  if (Truthy(r[@"canUpdate"])) [p addObject:Kind(r, @"updater", @"msupdate") ? @"with Microsoft AutoUpdate" : !Kind(r, @"updater", @"maker") ? @"with Homebrew"
    : Truthy(r[@"asksAdmin"]) ? @"from its maker's website; macOS asks for an administrator's name and password"
    : [Str(Maker(r)[@"kind"]) isEqualToString:@"pkg"] ? @"from its maker's website; macOS asks for the Mac's password" : @"from its maker's website"];
  else if (Str(r[@"how"]).length) [p addObject:Str(r[@"how"])];
  return [p componentsJoinedByString:@" \u00B7 "];
}

static NSString *ElapsedText(double sec) {
  long s = MAX(0, (long)sec);
  if (s < 60) return [NSString stringWithFormat:@"%ld s", s];
  return [NSString stringWithFormat:@"%ld min %@%ld s", s / 60, s % 60 < 10 ? @"0" : @"", s % 60];
}

@implementation QApp (Updates)

// ------------------------------------------------------------------ data from the script
- (NSString *)macosWhere { return Str(self.D[@"macos"][@"where"]).length ? Str(self.D[@"macos"][@"where"]) : @"settings"; }
- (BOOL)storeSeparate {
  NSDictionary *as = [self.D[@"appStore"] isKindOfClass:[NSDictionary class]] ? self.D[@"appStore"] : nil;
  return ![as[@"separate"] isKindOfClass:[NSNumber class]] || [as[@"separate"] boolValue];
}
// Where the macOS updates are finished, in words: "in Software Update in System Settings", ...
- (NSString *)macosPlace {
  NSString *w = [self macosWhere];
  return [w isEqualToString:@"settings"] ? @"in Software Update in System Settings" : [w isEqualToString:@"preferences"] ? @"in Software Update in System Preferences" : @"on the App Store's Updates page";
}

- (void)updLoad:(NSDictionary *)d {
  if (self.D) return;
  self.D = [d mutableCopy];
  NSMutableArray *pr = self.D[@"programs"];
  if (![pr isKindOfClass:[NSMutableArray class]]) pr = [NSMutableArray array];
  self.programs = pr;
  for (NSMutableDictionary *r in pr) {
    if (![r isKindOfClass:[NSMutableDictionary class]]) continue;
    NSString *a = Str(r[@"action"]);
    if (![@[@"update", @"remove", @"ignore"] containsObject:a]) a = @"keep";
    if ([a isEqualToString:@"update"] && !Truthy(r[@"canUpdate"])) a = @"keep";
    if ([a isEqualToString:@"remove"] && !Truthy(r[@"canRemove"])) a = @"keep";
    r[@"action"] = a;
  }
  NSDictionary *mac = [self.D[@"macos"] isKindOfClass:[NSDictionary class]] ? self.D[@"macos"] : @{};
  BOOL macOn = YES;
  if (Truthy(mac[@"checked"]) && ![mac[@"pending"] count]) macOn = NO;
  if (Truthy(mac[@"checked"])) {
    NSInteger now = 0;
    for (NSDictionary *p in mac[@"pending"]) if (Str(p[@"title"]).length && !Truthy(p[@"major"])) now++;
    macOn = now > 0;
  }
  // The App Store's own step only where it is separate (on macOS 10.12 and 10.13 the macOS step
  // opens the App Store's Updates page, which has both; the card is not shown there).
  NSInteger apps = [self.D[@"appStore"][@"apps"] integerValue];
  // Installing Homebrew is on where this Mac can have it: the apps it can then update are chosen.
  self.sysOn = [@{@"macos": @(macOn), @"store": @([self storeSeparate] && apps > 0), @"brew": @(Truthy(self.D[@"brew"][@"canInstall"]))} mutableCopy];
  [self applyBrewChoice];
  self.updScreen = @"choose";
  self.rowSegs = [NSMutableDictionary dictionary];
  if (Truthy(self.D[@"dryRun"])) self.updDry = YES;
  [self rebuild];
}

- (void)updLine:(NSDictionary *)m raw:(NSString *)raw {
  NSString *t = Str(m[@"t"]);
  if ([t isEqualToString:@"check"] && Str(m[@"key"]).length) {
    self.checksState[Str(m[@"key"])] = Str(m[@"state"]);
    if (!self.D) [self rebuild];
  } else if ([t isEqualToString:@"net"]) {
    [self netAnswer:Truthy(m[@"ok"])];
  } else if ([t isEqualToString:@"tasks"] && [m[@"tasks"] isKindOfClass:[NSArray class]] && self.D) {
    NSMutableArray *nt = [NSMutableArray array];
    for (NSDictionary *x in m[@"tasks"]) [nt addObject:[@{@"title": Str(x[@"title"]), @"kind": Str(x[@"kind"]), @"key": Str(x[@"key"]), @"state": @"pending", @"detail": @""} mutableCopy]];
    self.tasks = nt;
    self.updWorking = YES;
    self.updScreen = @"work";
    [self rebuild];
  } else if ([t isEqualToString:@"task"]) {
    NSInteger i = [m[@"i"] integerValue];
    if (i < 0 || i >= (NSInteger)self.tasks.count) return;
    NSMutableDictionary *task = self.tasks[i];
    NSString *state = Str(m[@"state"]);
    if (![@[@"running", @"done", @"attention", @"failed", @"started", @"skipped"] containsObject:state]) state = @"done";
    double now = NowSecs();
    if ([state isEqualToString:@"running"] && ![Str(task[@"state"]) isEqualToString:@"running"]) task[@"since"] = @(now);
    task[@"news"] = @(now);
    if ([Str(m[@"stage"]) isEqualToString:@"Download"] || [Str(m[@"stage"]) isEqualToString:@"Install"]) task[@"stage"] = Str(m[@"stage"]);
    // Homebrew is changing the app now: too late to skip it, it is left to finish.
    if (Truthy(m[@"noSkip"])) { task[@"noSkip"] = @YES; [task removeObjectForKey:@"skipAsked"]; }
    BOOL changed = ![Str(task[@"state"]) isEqualToString:state] || ![Str(task[@"detail"]) isEqualToString:Str(m[@"detail"])] || ![Str(task[@"open"]) isEqualToString:Str(m[@"open"])];
    task[@"state"] = state;
    task[@"detail"] = Str(m[@"detail"]);
    task[@"open"] = Str(m[@"open"]);
    if (changed) [self rebuild]; else [self updSecondTick];
  } else if ([t isEqualToString:@"end"] && self.D) {
    [self showDone:@{@"saved": @(Truthy(m[@"saved"])), @"dryRun": @(Truthy(m[@"dryRun"])), @"error": Str(m[@"error"]), @"lost": @(Truthy(m[@"lost"]))}];
  } else if ([t isEqualToString:@"end"]) {
    // the script ended before there was anything to choose
    [self showDone:@{@"saved": @NO, @"dryRun": @NO, @"error": Str(m[@"error"]), @"lost": @(Truthy(m[@"lost"]))}];
  }
}

// ------------------------------------------------------------------ the page
- (void)buildUpdates {
  NSString *sc = self.updScreen;
  if (self.D && [sc isEqualToString:@"choose"]) [self buildChoose];
  else if ([sc isEqualToString:@"work"]) [self buildWork];
  else [self buildLooking];
}

- (CGFloat)updHeader:(NSString *)title sub:(NSString *)sub {
  CGFloat y = [self heading:title sub:sub y:0];
  if (self.updDry) {
    QCard *p = QMakePill(self.col, @"Dry run: nothing is changed", @"attention", 0, 10, 13);
    [p setFrameOrigin:NSMakePoint(QW - p.frame.size.width, 10)];
  }
  return y + 24;
}

// A status at the right of a row: a dot (or a turning arc) and a word.
static void UpdStatus(NSView *r, NSString *kind, NSString *word, CGFloat rightX, CGFloat midY) {
  NSColor *c = [kind isEqualToString:@"done"] ? QC(0x067647) : [kind isEqualToString:@"running"] ? QC(kQGreen)
             : [kind isEqualToString:@"failed"] ? QC(0x9F1F14) : [kind isEqualToString:@"attention"] ? QC(0x93370D)
             : [kind isEqualToString:@"started"] ? QC(0x1D4F91) : QC(kQText4);
  NSFont *f = [kind isEqualToString:@"pending"] || [kind isEqualToString:@"skipped"] ? QF(14, NO) : QF(14, YES);
  CGFloat tw = QLabelW(word, f);
  QLine(r, word, f, c, rightX - tw, midY - 9, tw, NSTextAlignmentLeft);
  QMakeIcon(r, kind, rightX - tw - 8 - 20, midY - 10, 20);
}

static NSArray *CheckRows(void) { return @[@[@"brew", @"Homebrew", @"box"], @[@"mau", @"Microsoft AutoUpdate", @"grid"], @[@"index", @"Newest versions of apps (online)", @"globe"], @[@"macos", @"macOS updates", @"monitor"]]; }
static NSArray *CheckText(NSString *s) {
  NSDictionary *t = @{@"pending": @[@"pending", @"Waiting"], @"running": @[@"running", @"Checking"], @"ok": @[@"done", @"Done"], @"done": @[@"done", @"Done"],
    @"absent": @[@"skipped", @"Not installed yet"], @"skipped": @[@"skipped", @"Not needed"], @"timeout": @[@"attention", @"Did not answer in time"],
    @"failed": @[@"attention", @"Did not answer"], @"offline": @[@"attention", @"No internet connection"], @"root": @[@"attention", @"No one is signed in"]};
  return t[s ?: @"pending"] ?: t[@"pending"];
}

// Looking for updates (before the choices come).
- (void)buildLooking {
  CGFloat y = [self updHeader:@"Update and clean up" sub:@"Looking for updates. This takes a minute or two."];
  QCard *c = QMakeListCard(self.col, y, QW);
  CGFloat cy = 0;
  NSArray *rows = CheckRows();
  NSInteger shown = 0;
  for (NSInteger i = 0; i < (NSInteger)rows.count; i++) {
    NSArray *r = rows[i];
    // Homebrew or Microsoft AutoUpdate not on this Mac (and Homebrew cannot be installed here):
    // nothing to say about it.
    if ([Str(self.checksState[r[0]]) isEqualToString:@"none"]) continue;
    NSArray *t = CheckText(self.checksState[r[0]]);
    QRow *row = QMakeRow(c, cy, 64, shown++ > 0, nil, NULL, i);
    if ([t[0] isEqualToString:@"running"]) { row.fill = QC(0xF9FAFB); [self followRow:row key:[NSString stringWithFormat:@"look %ld", (long)i]]; }
    QMakeTile(row, r[2], [t[0] isEqualToString:@"pending"] ? @"grey" : @"green", 22, 12, 40);
    QLine(row, r[1], QF(16, YES), QC(kQInk), 78, 21, QW - 78 - 260, NSTextAlignmentLeft);
    UpdStatus(row, t[0], t[1], QW - 22, 32);
    cy += 64;
  }
  QFinishListCard(c, cy);
  [self endColumn:NSMaxY(c.frame)];
  [self setBarText:@"Looking for updates..." main:@"Start" mainOn:NO second:@"Cancel" secondOn:YES visible:YES];
}

static NSArray *SysKeys(void) { return @[@"macos", @"store", @"brew"]; }

- (void)sysToggled:(QSwitch *)s {
  if (s.tag < 0 || s.tag >= (NSInteger)SysKeys().count) return;
  self.sysOn[SysKeys()[s.tag]] = @(s.on);
  if (s.tag == 2) { [self applyBrewChoice]; [self fillPrograms]; }
  [self updateChooseBar];
}

- (BOOL)brewInstallOn { return Truthy(self.D[@"brew"][@"canInstall"]) && [self.sysOn[@"brew"] boolValue]; }

// Apps Homebrew can update only once it is installed in this run. With "Install Homebrew" off, an app is updated with
// its maker's own download instead; one without such a download cannot be updated here then: if it was chosen for updating it
// is kept, and turned back on, it is chosen again.
- (void)applyBrewChoice {
  BOOL on = [self brewInstallOn];
  for (NSMutableDictionary *r in self.programs) {
    if (![r isKindOfClass:[NSMutableDictionary class]] || !Truthy(r[@"needsBrew"])) continue;
    if (Maker(r)) { r[@"updater"] = on ? @"brew" : @"maker"; continue; }
    if (on) {
      r[@"canUpdate"] = @YES;
      // Back to Update only if it was Update before the switch went off and nothing else was chosen since.
      if (Truthy(r[@"brewWanted"]) && [Str(r[@"action"]) isEqualToString:@"keep"]) r[@"action"] = @"update";
      [r removeObjectForKey:@"brewWanted"];
    } else {
      if ([Str(r[@"action"]) isEqualToString:@"update"]) { r[@"brewWanted"] = @YES; r[@"action"] = @"keep"; }
      r[@"canUpdate"] = @NO;
    }
  }
}

- (QCard *)sysCard:(CGFloat)y key:(NSString *)key title:(NSString *)title desc:(NSString *)desc notes:(NSArray *)notes {
  QCard *c = QMakeCard(self.col, y, QW, 0xFFFFFF, kQLine);
  BOOL mac = [key isEqualToString:@"macos"], brew = [key isEqualToString:@"brew"];
  QMakeTile(c, mac ? @"monitor" : brew ? @"box" : @"grid", mac || brew ? @"green" : @"blue", 24, 22, 40);
  CGFloat x0 = 24 + 40 + 18, w = QW - x0 - 24 - 52 - 24;
  NSTextField *h = QLine(c, title, QSignFont(19), QC(kQInk), x0, 22, w, NSTextAlignmentLeft);
  NSTextField *d = QText(c, desc, QF(15, NO), QC(kQText3), x0, NSMaxY(h.frame) + 4, w);
  CGFloat cy = NSMaxY(d.frame) + 8;
  for (NSArray *n in notes) {
    BOOL ok = [n count] > 1;
    QMakeIcon(c, ok ? @"pass" : @"info", x0, cy + 1, 18);
    NSTextField *t = QText(c, n[0], QF(14, NO), ok ? QC(0x067647) : QC(kQText2), x0 + 28, cy, w - 28);
    cy = NSMaxY(t.frame) + 6;
  }
  QSwitch *sw = [[QSwitch alloc] initWithFrame:NSMakeRect(QW - 24 - 52, 26, 52, 30)];
  sw.tag = MAX(0, (NSInteger)[SysKeys() indexOfObject:key]);
  sw.title = title;
  sw.on = [self.sysOn[key] boolValue];
  sw.target = self;
  sw.action = @selector(sysToggled:);
  [c addSubview:sw];
  c.frame = NSMakeRect(0, y, QW, MAX(84, cy + 16));
  return c;
}

- (void)buildChoose {
  NSDictionary *D = self.D;
  NSMutableArray *sub = [NSMutableArray array];
  for (NSString *k in @[@"label", @"os", @"model"]) if (Str(D[k]).length) [sub addObject:Str(D[k])];
  CGFloat y = [self updHeader:@"Update and clean up" sub:sub.count ? [sub componentsJoinedByString:@" \u00B7 "] : @"Choose what to do. Nothing happens until you press Start."];
  // macOS and the App Store
  NSDictionary *m = [D[@"macos"] isKindOfClass:[NSDictionary class]] ? D[@"macos"] : @{};
  NSMutableArray *nowL = [NSMutableArray array], *major = [NSMutableArray array];
  for (NSDictionary *p in m[@"pending"]) {
    if (!Str(p[@"title"]).length) continue;
    [Truthy(p[@"major"]) ? major : nowL addObject:p];
  }
  NSString *where = [self macosWhere], *desc;
  if ([where isEqualToString:@"settings"]) desc = @"Opens Software Update in System Settings, to install them there. It may ask for the Mac's password.";
  else if ([where isEqualToString:@"preferences"]) desc = @"Opens Software Update in System Preferences, to install them there. It may ask for the Mac's password.";
  else desc = @"Opens the App Store's Updates page, where this Mac gets macOS and App Store updates.";
  NSMutableArray *notes = [NSMutableArray array];
  if (Truthy(m[@"checked"]) && nowL.count) {
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *p in nowL) [names addObject:[Str(p[@"title"]) stringByAppendingString:Truthy(p[@"restart"]) ? @" (restarts the Mac)" : @""]];
    NSString *list = names.count > 3 ? [NSString stringWithFormat:@"%@ and %lu more", [[names subarrayWithRange:NSMakeRange(0, 3)] componentsJoinedByString:@", "], (unsigned long)names.count - 3] : QJoin(names);
    [notes addObject:@[[NSString stringWithFormat:@"%@%@.", [Str(m[@"source"]) isEqualToString:@"before"] ? @"At your last check, waiting: " : @"Waiting: ", list]]];
  } else if (Truthy(m[@"checked"])) [notes addObject:@[@"No macOS updates are waiting.", @"ok"]];
  else [notes addObject:@[@"Apple could not be asked just now. Software Update shows what is waiting."]];
  if (major.count) {
    NSMutableArray *mt = [NSMutableArray array];
    for (NSDictionary *p in major) [mt addObject:Str(p[@"title"])];
    // As the report says: optional while this macOS still gets security fixes; to install when the
    // report says so (Newest system: warn, this macOS gets no more fixes, or soon will not). Never part of this step.
    BOOL advised = NO, gone = NO;
    for (NSDictionary *sec in [self.model[@"sections"] isKindOfClass:[NSArray class]] ? self.model[@"sections"] : @[]) {
      if (![sec isKindOfClass:[NSDictionary class]] || ![sec[@"items"] isKindOfClass:[NSArray class]]) continue;
      for (NSDictionary *it in sec[@"items"]) {
        if (![it isKindOfClass:[NSDictionary class]]) continue;
        if ([Str(it[@"id"]) isEqualToString:@"os-latest"] && [@[@"warn", @"fail"] containsObject:Str(it[@"status"])]) advised = YES;
        if ([Str(it[@"id"]) isEqualToString:@"os-support"] && [Str(it[@"status"]) isEqualToString:@"fail"]) gone = YES;
      }
    }
    NSString *what = [NSString stringWithFormat:@"%@%@", QJoin(mt), major.count == 1 ? @" is a new version of macOS" : @" are new versions of macOS"];
    [notes addObject:@[advised ? [what stringByAppendingFormat:@". This macOS %@, so install it when there is time: it takes a while and restarts the Mac, so it is not part of this step.", gone ? @"no longer gets security fixes" : @"stops getting security fixes soon"]
                               : [what stringByAppendingString:@": optional, only if you want it."]]];
  }
  QCard *c1 = [self sysCard:y key:@"macos" title:@"macOS updates" desc:desc notes:notes];
  y = NSMaxY(c1.frame) + 14;
  NSDictionary *as = [D[@"appStore"] isKindOfClass:[NSDictionary class]] ? D[@"appStore"] : nil;
  if ([self storeSeparate]) {
    NSInteger n = [as[@"apps"] integerValue];
    QCard *c2 = [self sysCard:y key:@"store" title:@"App Store apps" desc:@"Opens the App Store's Updates page. Click Update All there."
      notes:@[@[n > 0 ? [NSString stringWithFormat:@"%@ on this Mac came from the App Store.", QPlural(n, @"app", @"apps")] : @"No apps from the App Store were found."]]];
    y = NSMaxY(c2.frame) + 14;
  }
  // Homebrew, where this Mac can have it and it is not here yet.
  if (Truthy(D[@"brew"][@"canInstall"])) {
    NSInteger n = 0;
    for (NSDictionary *r in self.programs) if (Truthy(r[@"needsBrew"])) n++;
    NSString *note = n > 0 ? [NSString stringWithFormat:@"It then updates %@ below, now and each time you open Updates. Turned off, each new version comes from its maker's website.", QPlural(n, @"app", @"apps")]
      : @"The Updates page uses it to update the apps it installs.";
    QCard *c3 = [self sysCard:y key:@"brew" title:@"Install Homebrew"
      desc:@"Homebrew is a free program that installs and updates apps. It is made by volunteers, not by Apple or by Guard & Guide. This downloads its newest version (about 150 MB) and installs it. macOS asks for the Mac's password." notes:@[@[note]]];
    y = NSMaxY(c3.frame) + 14;
  }
  QMakeLineIcon(self.col, @"info", kQText4, 0, y + 1, 16);
  NSTextField *re = QText(self.col, @"Nothing restarts by itself and no password is typed for you. Open apps are never closed: you are asked to quit them. Removed apps go to the Trash, except apps that Homebrew installed: those are deleted.", QF(13, NO), QC(kQText4), 24, y, QW - 24);
  y = NSMaxY(re.frame) + 28;
  // apps
  y = [self section:@"Apps" note:nil y:y];
  NSInteger nSug = 0, nUpd = 0;
  for (NSDictionary *r in self.programs) { if (Truthy(r[@"suggested"])) nSug++; if (HasUpdate(r)) nUpd++; }
  QChoices *tabs = [[QChoices alloc] initWithFrame:NSMakeRect(0, y - 1, 400, 32)];
  tabs.qstyle = 1;
  tabs.segmentCount = 3;
  NSArray *tabNames = @[@"suggested", @"updates", @"all"];
  tabs.names = @[@"Suggested", @"Updates", @"All apps"];
  tabs.counts = @[[NSString stringWithFormat:@"%ld", (long)nSug], [NSString stringWithFormat:@"%ld", (long)nUpd], [NSString stringWithFormat:@"%lu", (unsigned long)self.programs.count]];
  for (NSInteger i = 0; i < 3; i++) {
    [tabs setLabel:[NSString stringWithFormat:@"%@ %@", tabs.names[i], tabs.counts[i]] forSegment:i];
    if ([tabNames[i] isEqualToString:self.filter]) tabs.selectedSegment = i;
  }
  [tabs fit];
  self.tabs = tabs;
  self.tabs.target = self;
  self.tabs.action = @selector(tabChanged:);
  [self.col addSubview:self.tabs];
  // the search box at the right of the tabs, or under them when the column is too narrow for both
  BOOL searchUnder = NSMaxX(tabs.frame) + 16 > QW - 260;
  self.search = [[NSSearchField alloc] initWithFrame:searchUnder ? NSMakeRect(0, y + 46, MIN(QW, 320), 28) : NSMakeRect(QW - 260, y + 1, 260, 28)];
  self.search.placeholderString = @"Search apps";
  self.search.centersPlaceholder = NO;   // at the left, as on newer macOS (macOS 10.13 and older centre it)
  self.search.font = QF(14, NO);
  self.search.stringValue = self.query ?: @"";
  self.search.delegate = self;
  [self.col addSubview:self.search];
  y += searchUnder ? 46 + 42 : 46;
  NSArray *notes2 = [self programNotes];
  if (notes2.count) {
    NSTextField *n = QText(self.col, [notes2 componentsJoinedByString:@" "], QF(14, NO), QC(0x93370D), 0, y, QW);
    y = NSMaxY(n.frame) + 12;
  }
  self.plistBox = [[QFlip alloc] initWithFrame:NSMakeRect(0, y, QW, 10)];
  [self.col addSubview:self.plistBox];
  [self fillPrograms];
  [self updateChooseBar];
}

- (NSArray *)programNotes {
  NSMutableArray *n = [NSMutableArray array];
  NSDictionary *brew = [self.D[@"brew"] isKindOfClass:[NSDictionary class]] ? self.D[@"brew"] : @{}, *mau = [self.D[@"mau"] isKindOfClass:[NSDictionary class]] ? self.D[@"mau"] : @{}, *idx = [self.D[@"index"] isKindOfClass:[NSDictionary class]] ? self.D[@"index"] : @{};
  if (Truthy(brew[@"found"]) && !Truthy(brew[@"checked"])) {
    NSString *w = Str(brew[@"why"]);
    [n addObject:[w isEqualToString:@"timeout"] ? @"Homebrew did not answer in time." : [w isEqualToString:@"root"] ? @"Homebrew cannot be asked while no one is signed in." : @"Homebrew could not be asked for updates."];
  }
  if (Truthy(mau[@"found"]) && !Truthy(mau[@"checked"])) [n addObject:@"Microsoft AutoUpdate did not answer, so Microsoft apps are not updated here; open any Office app once, then open Updates again."];
  if ([Str(idx[@"why"]) isEqualToString:@"offline"]) [n addObject:@"This Mac seems to be offline, so newer versions could not be looked up."];
  else if ([Str(idx[@"why"]) isEqualToString:@"failed"]) [n addObject:@"The online list of newest versions could not be read, so newer versions may be missing here. Try again later."];
  return n;
}

- (void)tabChanged:(NSSegmentedControl *)s {
  self.filter = @[@"suggested", @"updates", @"all"][MAX(0, s.selectedSegment)];
  [self fillPrograms];
}
- (void)controlTextDidChange:(NSNotification *)n {
  if (n.object && (n.object == self.pwSecure || n.object == self.pwPlain)) { [self pwChanged]; return; }
  if (n.object != self.search) return;
  self.query = [[self.search.stringValue lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  [self fillPrograms];
}

- (BOOL)rowShown:(NSDictionary *)r {
  BOOL ign = Truthy(r[@"ignored"]);
  NSString *a = Str(r[@"action"]);
  BOOL ok;
  if ([self.filter isEqualToString:@"suggested"]) ok = (!ign && (Truthy(r[@"suggested"]) || ![a isEqualToString:@"keep"])) || (ign && ![a isEqualToString:@"ignore"]);
  else if ([self.filter isEqualToString:@"updates"]) ok = HasUpdate(r);
  else ok = YES;
  if (ok && self.query.length) ok = [[Str(r[@"name"]) lowercaseString] containsString:self.query];
  return ok;
}

- (void)rowAction:(NSSegmentedControl *)s {
  NSInteger idx = s.tag;
  if (idx < 0 || idx >= (NSInteger)self.programs.count) return;
  NSMutableDictionary *r = self.programs[idx];
  NSArray *o = OptionsFor(r);
  if (s.selectedSegment < 0 || s.selectedSegment >= (NSInteger)o.count) return;
  NSString *to = o[s.selectedSegment][0];
  BOOL quiet = Kind(r, @"action", @"ignore");
  // Keep is what an app that is not suggested again shows: choosing it changes nothing.
  if (quiet && [to isEqualToString:@"keep"]) return;
  r[@"action"] = to;
  if (quiet) [self fillPrograms]; else [self colorRow:idx];
  [self updateChooseBar];
}

// A row's own menu (its "..." button, or a right click).
- (NSMenu *)rowMenu:(NSInteger)idx {
  NSMenu *m = [[NSMenu alloc] init];
  NSMenuItem *it = [m addItemWithTitle:Kind(self.programs[idx], @"action", @"ignore") ? @"Suggest it again" : @"Don't suggest it again" action:@selector(rowQuiet:) keyEquivalent:@""];
  it.target = self;
  it.tag = idx;
  return m;
}
- (void)rowMore:(NSButton *)b {
  if (b.tag >= 0 && b.tag < (NSInteger)self.programs.count) [NSMenu popUpContextMenu:[self rowMenu:b.tag] withEvent:[NSApp currentEvent] forView:b];
}
- (void)rowQuiet:(NSMenuItem *)it {
  if (it.tag < 0 || it.tag >= (NSInteger)self.programs.count || self.updWorking) return;
  NSMutableDictionary *r = self.programs[it.tag];
  r[@"action"] = Kind(r, @"action", @"ignore") ? @"keep" : @"ignore";
  [self fillPrograms];
  [self updateChooseBar];
}
- (void)rowShow:(NSButton *)b {
  NSString *p = b.tag >= 0 && b.tag < (NSInteger)self.programs.count ? Str(self.programs[b.tag][@"path"]) : @"";
  if (p.length) [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:p]]];
}

// A row's colour says what is chosen for it: a green tint to update, a red one to remove.
- (void)colorRow:(NSInteger)idx {
  QCard *c = self.rowSegs[@(idx)];
  NSString *a = Str(self.programs[idx][@"action"]);
  c.fill = [a isEqualToString:@"update"] ? QC(0xF3FAF8) : [a isEqualToString:@"remove"] ? QC(0xFDF3F2) : [NSColor whiteColor];
  [c setNeedsDisplay:YES];
}

- (void)fillPrograms {
  for (NSView *v in [self.plistBox.subviews copy]) [v removeFromSuperview];
  [self.rowSegs removeAllObjects];
  CGFloat y = 0;
  NSInteger shown = 0;
  QCard *list = QMakeListCard(self.plistBox, 0, QW);
  for (NSInteger i = 0; i < (NSInteger)self.programs.count; i++) {
    NSMutableDictionary *r = self.programs[i];
    if (![self rowShown:r]) continue;
    NSArray *opts = OptionsFor(r), *b = Badge(r);
    QRow *c = QMakeRow(list, y, 76, shown > 0, nil, NULL, i);
    QCard *pill = b ? QMakePill(c, b[0], b[1], 0, 15, 12) : nil;
    NSString *name = Str(r[@"name"]);
    CGFloat nameW = QLabelW(name, QF(16, YES)), pillW = pill ? pill.frame.size.width + 10 : 0;
    BOOL finder = UpdatesItself(r);
    CGFloat showW = finder ? ceil(QBtnWidth(@"Show in Finder")) : 0, moreW = opts.count ? 44 : 0;
    CGFloat segW = opts.count ? opts.count * 76 + 6 : finder ? 0 : 80, sideW = segW + (finder ? showW + 8 : 0) + moreW, textW = QW - 76 - sideW - 44;
    // In a narrow column the choices go under the words, so that a name is not cut short.
    BOOL under = (opts.count || finder) && textW < MAX(300, nameW + pillW);
    if (under) textW = QW - 76 - 24;
    NSString *meta = MetaText(r);
    if (Kind(r, @"action", @"ignore")) meta = meta.length ? [meta stringByAppendingString:@" \u00B7 Won't be suggested again"] : @"Won't be suggested again";
    // The whole line is shown, on two lines or more when it needs them: a reason cut off in the
    // middle ("so the Mac cannot che...") tells a person nothing.
    NSTextField *mt = QText(c, meta, QF(14, NO), QC(kQText4), 76, 40, textW);
    mt.toolTip = meta;
    CGFloat mh = meta.length ? mt.frame.size.height : 0, h = under ? 40 + mh + 10 + 32 + 16 : MAX(76, 40 + mh + 16);
    c.frame = NSMakeRect(0, y, QW, h);
    shown++;
    self.rowSegs[@(i)] = c;
    NSString *path = Str(r[@"path"]);
    // Without its file, an app's plain icon (not the black one of a command-line program).
    NSImage *icon = path.length && QExists(path) ? [[NSWorkspace sharedWorkspace] iconForFile:path] : [[NSWorkspace sharedWorkspace] iconForFileType:@"com.apple.application-bundle"];
    NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(20, floor((h - 40) / 2), 40, 40)];
    iv.image = icon;
    [c addSubview:iv];
    NSTextField *nm = QLine(c, name, QF(16, YES), QC(kQInk), 76, 14, MIN(nameW, textW - pillW), NSTextAlignmentLeft);
    [pill setFrameOrigin:NSMakePoint(NSMaxX(nm.frame) + 10, 15)];
    NSPoint at = under ? NSMakePoint(76, 40 + mh + 10) : NSMakePoint(QW - 20 - showW, floor((h - 32) / 2));
    if (opts.count) {
      QChoices *seg = [[QChoices alloc] initWithFrame:under ? NSMakeRect(76, 40 + mh + 10, segW, 32) : NSMakeRect(QW - segW - moreW - 20, floor((h - 32) / 2), segW, 32)];
      seg.segmentCount = opts.count;
      NSMutableArray *names = [NSMutableArray array], *tints = [NSMutableArray array];
      NSDictionary *tint = @{@"update": QC(kQDeep), @"remove": QC(0x9F1F14), @"keep": QC(kQInk)};
      NSString *chosen = Kind(r, @"action", @"ignore") ? @"keep" : Str(r[@"action"]);
      for (NSInteger k = 0; k < (NSInteger)opts.count; k++) {
        [names addObject:opts[k][1]];
        [tints addObject:tint[opts[k][0]] ?: QC(kQInk)];
        [seg setLabel:opts[k][1] forSegment:k];
        if ([opts[k][0] isEqualToString:chosen]) seg.selectedSegment = k;
      }
      seg.names = names;
      seg.tints = tints;
      [seg fit];
      [seg setFrameOrigin:NSMakePoint(under ? 76 : QW - 20 - moreW - seg.frame.size.width, seg.frame.origin.y)];
      seg.tag = i;
      seg.target = self;
      seg.action = @selector(rowAction:);
      [c addSubview:seg];
      QButton *more = QBtn(c, @"\u2022\u2022\u2022", 1, self, @selector(rowMore:), 0, 0);
      more.frame = NSMakeRect(NSMaxX(seg.frame) + 8, seg.frame.origin.y, 36, 32);
      more.tag = i;
      more.toolTip = @"More";
      [more setAccessibilityLabel:[@"More choices for " stringByAppendingString:name]];
      c.menu = [self rowMenu:i];
      if (finder) at = NSMakePoint(under ? NSMaxX(more.frame) + 8 : seg.frame.origin.x - 8 - showW, seg.frame.origin.y);
    }
    if (finder) {
      QButton *f = QBtn(c, @"Show in Finder", 1, self, @selector(rowShow:), 0, 0);
      f.frame = NSMakeRect(at.x, at.y, showW, 32);
      f.tag = i;
      [f setAccessibilityLabel:[NSString stringWithFormat:@"Show %@ in the Finder", name]];
    } else if (!opts.count) {
      QLine(c, @"By hand", QF(14, NO), QC(kQText4), QW - 120, floor((h - 20) / 2), 100, NSTextAlignmentRight);
    }
    [self colorRow:i];
    y += h;
  }
  if (!shown) {
    [list removeFromSuperview];
    NSString *t = @"Nothing to suggest", *x = @"Every app is up to date and nothing looks out of place.";
    // (apps with a newer version that are not suggested any more are under Updates: not "up to date")
    NSInteger upd = 0;
    for (NSDictionary *r in self.programs) if ([r isKindOfClass:[NSDictionary class]] && HasUpdate(r)) upd++;
    if (upd) x = @"Nothing new to suggest. The apps with a newer version are under Updates.";
    // (it says "There may be a newer version", or Homebrew gave no answer)
    BOOL known = YES, unsure = NO, noBrew = Truthy(self.D[@"brew"][@"found"]) && !Truthy(self.D[@"brew"][@"checked"]);
    for (NSDictionary *r in self.programs) if ([r isKindOfClass:[NSDictionary class]] && Truthy(r[@"unsure"])) unsure = YES;
    if (self.query.length) { t = @"No apps match"; x = @"Try another name, or look under All apps."; }
    else if ([self.filter isEqualToString:@"all"]) { t = @"No apps"; x = @"Your last check found no apps besides Apple's own."; }
    else if (!Truthy(self.D[@"index"][@"checked"])) {
      known = NO;
      t = @"Updates not checked";
      x = @"Newer versions could not be looked up just now, so it is not known whether your apps are up to date.";
    } else if (!upd && (unsure || noBrew)) {
      known = NO;
      t = @"No newer versions found";
      x = unsure ? @"Some apps could not be compared with their newest version: see All apps." : @"Homebrew could not be asked, so there may be updates that are not shown here.";
    } else if ([self.filter isEqualToString:@"updates"]) { t = @"Everything is up to date"; x = @"No newer versions were found for the apps on this Mac."; }
    QCard *c = QMakeCard(self.plistBox, 0, QW, 0xFFFFFF, kQLine);
    QMakeIcon(c, known ? @"pass" : @"info", 24, 24, 28);
    QLine(c, t, QSignFont(18), QC(kQInk), 68, 20, QW - 92, NSTextAlignmentLeft);
    y = MAX(84, NSMaxY(QText(c, x, QF(15, NO), QC(kQText3), 68, 46, QW - 92).frame) + 18);
    c.frame = NSMakeRect(0, 0, QW, y);
  } else QFinishListCard(list, y);
  self.plistBox.frame = NSMakeRect(0, self.plistBox.frame.origin.y, QW, y);
  [self endColumn:NSMaxY(self.plistBox.frame)];
}

// ------------------------------------------------------------------ choices
// What is chosen now. An app that is not suggested any more counts only when it is again.
- (NSDictionary *)selection {
  NSMutableArray *up = [NSMutableArray array], *rm = [NSMutableArray array], *ig = [NSMutableArray array], *back = [NSMutableArray array], *sys = [NSMutableArray array];
  for (NSDictionary *r in self.programs) {
    NSString *a = Str(r[@"action"]);
    if ([a isEqualToString:@"ignore"]) { if (!Truthy(r[@"ignored"])) [ig addObject:r]; }
    else if ([a isEqualToString:@"keep"] && Truthy(r[@"ignored"])) [back addObject:r];
    else if ([a isEqualToString:@"update"] && Truthy(r[@"canUpdate"])) [up addObject:r];
    else if ([a isEqualToString:@"remove"] && Truthy(r[@"canRemove"])) [rm addObject:r];
  }
  // Not updated: an app that goes with another one of its Homebrew package.
  NSArray *gone = [rm valueForKey:@"caskId"];
  for (NSDictionary *r in [up copy]) if (Str(r[@"caskId"]).length && [gone containsObject:r[@"caskId"]]) [up removeObject:r];
  if ([self brewInstallOn]) [sys addObject:@"Homebrew"];
  if ([self.sysOn[@"store"] boolValue] && [self storeSeparate]) [sys addObject:@"App Store apps"];
  if ([self.sysOn[@"macos"] boolValue]) [sys addObject:@"macOS updates"];
  return @{@"updates": up, @"removals": rm, @"ignores": ig, @"back": back, @"system": sys};
}

- (void)updateChooseBar {
  if (self.updWorking || !self.D) return;
  NSDictionary *s = [self selection];
  NSMutableArray *p = [NSMutableArray array];
  if ([s[@"updates"] count]) [p addObject:QPlural([s[@"updates"] count], @"program to update", @"programs to update")];
  if ([s[@"removals"] count]) [p addObject:QPlural([s[@"removals"] count], @"program to remove", @"programs to remove")];
  [p addObjectsFromArray:s[@"system"]];
  if ([s[@"ignores"] count]) [p addObject:QPlural([s[@"ignores"] count], @"program not to suggest again", @"programs not to suggest again")];
  if ([s[@"back"] count]) [p addObject:QPlural([s[@"back"] count], @"program to suggest again", @"programs to suggest again")];
  NSString *txt = self.updStarting ? @"Checking the internet connection..." : p.count ? [QJoin(p) stringByAppendingString:@"."] : @"Nothing chosen yet.";
  [self setBarText:txt main:@"Start" mainOn:(p.count > 0 && !self.updStarting) second:@"Cancel" secondOn:YES visible:YES];
}

- (NSDictionary *)buildPlan {
  NSMutableArray *progs = [NSMutableArray array];
  NSDictionary *sel = [self selection];
  for (NSDictionary *r in sel[@"removals"]) {
    if (Str(r[@"caskId"]).length) [progs addObject:@{@"name": Str(r[@"name"]), @"id": Str(r[@"caskId"]), @"action": @"remove", @"kind": @"cask", @"path": Str(r[@"path"])}];
    else if (Kind(r, @"source", @"startup")) [progs addObject:@{@"name": Str(r[@"name"]), @"id": @"", @"action": @"remove", @"kind": @"startup", @"path": @""}];
    else [progs addObject:@{@"name": Str(r[@"name"]), @"id": Str(r[@"bundleId"]), @"action": @"remove", @"kind": @"app", @"path": Str(r[@"path"])}];
    // Its own uninstaller ("Uninstall Torch"), listed with it, goes too.
    if ([r[@"extras"] isKindOfClass:[NSArray class]])
      for (NSDictionary *x in r[@"extras"]) if ([x isKindOfClass:[NSDictionary class]] && Str(x[@"path"]).length)
        [progs addObject:@{@"name": Str(x[@"name"]), @"id": Str(x[@"bundleId"]), @"action": @"remove", @"kind": @"app", @"path": Str(x[@"path"])}];
  }
  for (NSDictionary *r in sel[@"updates"]) {
    if ([Str(r[@"updater"]) isEqualToString:@"msupdate"]) [progs addObject:@{@"name": Str(r[@"name"]), @"id": Str(r[@"mauId"]), @"action": @"update", @"kind": @"msupdate", @"path": Str(r[@"path"])}];
    else if (Kind(r, @"updater", @"maker")) [progs addObject:@{@"name": Str(r[@"name"]), @"id": Str(r[@"bundleId"]), @"action": @"update", @"kind": @"maker", @"path": Str(r[@"path"])}];
    else [progs addObject:@{@"name": Str(r[@"name"]), @"id": Str(r[@"brewId"]), @"action": @"update", @"kind": Str(r[@"brewKind"]), @"path": Str(r[@"path"])}];
  }
  // Not suggested again (or still not), or, for one that was not suggested any more, kept: that ends it.
  for (NSDictionary *r in self.programs) {
    BOOL keep = [Str(r[@"action"]) isEqualToString:@"keep"] && Truthy(r[@"ignored"]);
    if (!keep && ![Str(r[@"action"]) isEqualToString:@"ignore"]) continue;
    NSString *i = Str(r[@"bundleId"]).length ? Str(r[@"bundleId"]) : Str(r[@"brewId"]).length ? Str(r[@"brewId"]) : Str(r[@"caskId"]).length ? Str(r[@"caskId"]) : Str(r[@"mauId"]);
    [progs addObject:@{@"name": Str(r[@"name"]), @"id": i, @"action": keep ? @"keep" : @"ignore", @"path": Str(r[@"path"])}];
  }
  // (BOOL, for true in the plan: && alone is an int, written as 1, which the script does not take for yes)
  return @{@"programs": progs, @"installHomebrew": @([self brewInstallOn]), @"macosUpdates": @([self.sysOn[@"macos"] boolValue]), @"appStore": @((BOOL)([self.sysOn[@"store"] boolValue] && [self storeSeparate]))};
}

- (NSString *)softwareUpdateName {
  NSString *w = [self macosWhere];
  return [w isEqualToString:@"settings"] ? @"Open Software Update in System Settings" : [w isEqualToString:@"preferences"] ? @"Open Software Update in System Preferences" : @"Open the App Store's updates (for macOS)";
}

- (NSMutableArray *)planTasks:(NSDictionary *)plan {
  NSMutableArray *t = [NSMutableArray array];
  NSArray *ps = plan[@"programs"];
  // Homebrew is installed first, so the apps handed over to it can then be updated.
  if ([plan[@"installHomebrew"] boolValue]) [t addObject:[@{@"title": @"Install Homebrew", @"kind": @"step"} mutableCopy]];
  for (NSDictionary *p in ps) if ([p[@"action"] isEqualToString:@"remove"]) [t addObject:[@{@"title": [@"Remove " stringByAppendingString:p[@"name"]], @"kind": @"program"} mutableCopy]];
  for (NSDictionary *p in ps) if ([p[@"action"] isEqualToString:@"update"] && ![p[@"kind"] isEqualToString:@"msupdate"]) [t addObject:[@{@"title": [@"Update " stringByAppendingString:p[@"name"]], @"kind": @"program"} mutableCopy]];
  for (NSDictionary *p in ps) if ([p[@"action"] isEqualToString:@"update"] && [p[@"kind"] isEqualToString:@"msupdate"]) [t addObject:[@{@"title": [@"Update " stringByAppendingString:p[@"name"]], @"kind": @"program"} mutableCopy]];
  if ([plan[@"appStore"] boolValue]) [t addObject:[@{@"title": @"Open the App Store's updates", @"kind": @"step"} mutableCopy]];
  if ([plan[@"macosUpdates"] boolValue]) [t addObject:[@{@"title": [self softwareUpdateName], @"kind": @"step"} mutableCopy]];
  for (NSMutableDictionary *x in t) { x[@"state"] = @"pending"; x[@"detail"] = @""; }
  return t;
}

// ------------------------------------------------------------------ buttons
- (void)updMain {
  if (self.updEnded) {
    if (!self.closePending) { self.closePending = YES; self.closeSince = NowSecs(); }   // the log is saved a moment after the last line
    return;
  }
  if (self.D && !self.updWorking && !self.updStarting) {
    self.updStarting = YES;
    [self updateChooseBar];
    [self writeRun:@"netcheck" text:@""];
  }
}

- (void)updSecond {
  if (!self.updWorking) { [self cancelUpdates]; self.curPage = @"overview"; [self loadModel]; [self rebuild]; return; }
  if (!self.updEnded && !self.updStopping) {
    self.updStopping = YES;
    [self writeRun:@"stop" text:@""];
    [self rebuild];
  }
}

- (void)netAnswer:(BOOL)ok {
  self.updNetOk = ok;
  if (ok) {
    if (self.updStarting && self.D) { self.updStarting = NO; [self updateChooseBar]; [self openConfirm]; }
    return;
  }
  BOOL was = self.updStarting;
  self.updStarting = NO;
  if (self.D) [self updateChooseBar];
  if (!was && self.D && !self.updWorking) return;
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = @"This Mac is not connected to the internet";
  a.informativeText = @"Updates need the internet. Connect to Wi-Fi first (click the Wi-Fi icon at the top right of the screen), then press Check again. If websites open on this Mac, press Go on anyway.";
  [a addButtonWithTitle:@"Check again"];
  [a addButtonWithTitle:@"Cancel"];
  [a addButtonWithTitle:@"Go on anyway"];
  [a beginSheetModalForWindow:self.win completionHandler:^(NSModalResponse r) {
    // (asked again before there is anything to choose, it is not a Start)
    BOOL go = r == NSAlertThirdButtonReturn;
    if (r == NSAlertFirstButtonReturn || go) { self.updStarting = self.D != nil; [self updateChooseBar]; [self writeRun:@"netcheck" text:go ? @"go" : @""]; }
    else if (!self.D) { [self cancelUpdates]; self.curPage = @"overview"; [self loadModel]; [self rebuild]; }
  }];
}

- (NSAlert *)confirmAlert {
  NSDictionary *sel = [self selection];
  NSMutableArray *lines = [NSMutableArray array];
  if ([self.D[@"dryRun"] boolValue] || self.updDry) [lines addObject:@"This is a dry run: each step is shown, but nothing is changed or saved."];
  if ([self brewInstallOn]) [lines addObject:@"First, download the newest Homebrew and install it. macOS asks for the Mac's password in its own window; type it there."];
  NSMutableArray *n = [NSMutableArray array], *also = [NSMutableArray array];   // (also: the other apps of a Homebrew package)
  BOOL gone = NO;
  for (NSDictionary *r in sel[@"removals"]) {
    [n addObject:Str(r[@"name"])];
    if (Str(r[@"caskId"]).length) gone = YES;
    if ([r[@"also"] isKindOfClass:[NSArray class]]) for (id x in r[@"also"]) if (![also containsObject:Str(x)]) [also addObject:Str(x)];
  }
  [also removeObjectsInArray:n];
  NSString *with = also.count ? [NSString stringWithFormat:@"This also removes %@, which came with %@. ", QJoin(also), n.count > 1 ? @"them" : @"it"] : @"";
  if (n.count) [lines addObject:[NSString stringWithFormat:@"Remove %@: %@. %@%@", QPlural(n.count, @"program", @"programs"), QJoin(n), with, gone ? @"Removed apps go to the Trash, except apps that Homebrew installed: those are deleted." : @"Removed apps go to the Trash."]];
  n = [NSMutableArray array];
  for (NSDictionary *r in sel[@"updates"]) [n addObject:Str(r[@"name"])];
  if (n.count) [lines addObject:[NSString stringWithFormat:@"Update %@: %@.", QPlural(n.count, @"program", @"programs"), QJoin(n)]];
  n = [NSMutableArray array];
  for (NSDictionary *r in [sel[@"removals"] arrayByAddingObjectsFromArray:sel[@"updates"]]) if (AsksPassword(r)) [n addObject:Str(r[@"name"])];
  if (n.count) [lines addObject:[NSString stringWithFormat:@"For %@, macOS asks for the Mac's password in its own window; type it there.", QJoin(n)]];
  n = [NSMutableArray array];
  for (NSDictionary *r in sel[@"ignores"]) [n addObject:Str(r[@"name"])];
  if (n.count) [lines addObject:[NSString stringWithFormat:@"Don't suggest again: %@.", QJoin(n)]];
  n = [NSMutableArray array];
  for (NSDictionary *r in sel[@"back"]) [n addObject:Str(r[@"name"])];
  if (n.count) [lines addObject:[NSString stringWithFormat:@"Suggest again: %@.", QJoin(n)]];
  if ([self.sysOn[@"store"] boolValue] && [self storeSeparate]) [lines addObject:@"Open the App Store's updates. Click Update All there."];
  if ([self.sysOn[@"macos"] boolValue]) [lines addObject:[NSString stringWithFormat:@"%@ Install the macOS updates there; it may ask for the Mac's password, and the Mac may restart.", [[self macosWhere] isEqualToString:@"appstore"] ? @"Then open the App Store's updates for macOS." : @"Then open Software Update."]];
  [lines addObject:@"This can take a while. Quit the programs being updated or removed first: an open one waits for you to quit it. Nothing restarts by itself, and no password is typed for you."];
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = @"Ready to start?";
  a.informativeText = [lines componentsJoinedByString:@"\n\n"];
  [a addButtonWithTitle:@"Start"];
  [a addButtonWithTitle:@"Go back"];
  return a;
}

- (void)openConfirm {
  NSAlert *a = [self confirmAlert];
  [a beginSheetModalForWindow:self.win completionHandler:^(NSModalResponse r) {
    if (r == NSAlertFirstButtonReturn) [self startWork];
  }];
}

- (void)testConfirmYes {
  NSWindow *s = self.win.attachedSheet;
  if (s) { [self.win endSheet:s returnCode:NSAlertFirstButtonReturn]; [s orderOut:nil]; }
}

// Test control: a mouse click at the middle of choice K, through the control's own mouseDown.
- (void)testClickChoice:(NSString *)which at:(NSInteger)k {
  QChoices *c = nil;
  if ([which isEqualToString:@"tab"]) c = (QChoices *)self.tabs;
  else {
    NSArray *keys = [[self.rowSegs allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSInteger n = [which integerValue];
    if (n >= 0 && n < (NSInteger)keys.count) for (NSView *v in [self.rowSegs[keys[n]] subviews]) if ([v isKindOfClass:[QChoices class]]) c = (QChoices *)v;
  }
  if (![c isKindOfClass:[QChoices class]] || k < 0 || k >= c.segmentCount) return;
  CGFloat x = 0;
  for (NSInteger j = 0; j < k; j++) x += [c widthForSegment:j] + (c.qstyle == 1 ? 6 : 0);
  NSPoint p = [c convertPoint:NSMakePoint((c.qstyle == 0 ? 3 : 0) + x + [c widthForSegment:k] / 2, NSMidY(c.bounds)) toView:nil];
  NSEvent *e = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:p modifierFlags:0 timestamp:0 windowNumber:self.win.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
  [c mouseDown:e];
}

- (BOOL)testSetAction:(NSString *)name action:(NSString *)act {
  for (NSInteger i = 0; i < (NSInteger)self.programs.count; i++) {
    NSMutableDictionary *r = self.programs[i];
    if (![Str(r[@"name"]) isEqualToString:name]) continue;
    for (NSArray *o in OptionsFor(r)) if ([o[0] isEqualToString:act] || [act isEqualToString:@"ignore"]) { r[@"action"] = act; [self rebuild]; return YES; }
  }
  return NO;
}

- (void)startWork {
  NSDictionary *plan = [self buildPlan];
  NSString *tmp = [self.runDir stringByAppendingPathComponent:@"plan.json.tmp"];
  QWriteFile(tmp, QJSON(plan));
  [[NSFileManager defaultManager] moveItemAtPath:tmp toPath:[self.runDir stringByAppendingPathComponent:@"plan.json"] error:nil];
  self.tasks = [self planTasks:plan];
  self.updWorking = YES;
  self.updEnded = NO;
  self.updScreen = @"work";
  [self setClosable:NO];
  [self rebuild];
}

// ------------------------------------------------------------------ the work
- (void)skipMenu:(NSMenuItem *)it {
  NSInteger i = it.tag / 2;
  BOOL ignore = it.tag % 2 == 1;
  if (i < 0 || i >= (NSInteger)self.tasks.count || self.updEnded) return;
  NSMutableDictionary *t = self.tasks[i];
  NSString *st = Str(t[@"state"]);
  if (![st isEqualToString:@"pending"] && ![st isEqualToString:@"running"]) return;
  if (!Truthy(t[@"noSkip"])) t[@"skipAsked"] = @YES;
  [self writeRun:[NSString stringWithFormat:@"skip-%ld", (long)i] text:ignore ? @"ignore\n" : @"skip\n"];
  [self rebuild];
}
- (void)moreClicked:(NSButton *)b {
  NSMenu *m = [[NSMenu alloc] init];
  NSMenuItem *a = [m addItemWithTitle:@"Skip this one" action:@selector(skipMenu:) keyEquivalent:@""];
  a.target = self; a.tag = b.tag * 2;
  NSMenuItem *c = [m addItemWithTitle:@"Skip it and do not suggest it again" action:@selector(skipMenu:) keyEquivalent:@""];
  c.target = self; c.tag = b.tag * 2 + 1;
  [NSMenu popUpContextMenu:m withEvent:[NSApp currentEvent] forView:b];
}
- (void)quitClicked:(NSButton *)b {
  NSInteger i = b.tag;
  if (i < 0 || i >= (NSInteger)self.tasks.count) return;
  NSString *app = Str(self.tasks[i][@"open"]);
  NSAlert *a = [[NSAlert alloc] init];
  a.messageText = [NSString stringWithFormat:@"Quit %@?", app];
  a.informativeText = [NSString stringWithFormat:@"%@ is asked to quit, the same as choosing Quit in its menu. If it has unsaved work, it may ask you to save it first.", app];
  [a addButtonWithTitle:@"Quit it"];
  [a addButtonWithTitle:@"Go back"];
  [a beginSheetModalForWindow:self.win completionHandler:^(NSModalResponse r) {
    if (r == NSAlertFirstButtonReturn && i < (NSInteger)self.tasks.count && [Str(self.tasks[i][@"state"]) isEqualToString:@"running"]) [self writeRun:[NSString stringWithFormat:@"quit-%ld", (long)i] text:@"quit\n"];
  }];
}

- (NSString *)timeLineFor:(NSDictionary *)t stalled:(BOOL *)stalled {
  double now = NowSecs(), quiet = now - ([t[@"news"] doubleValue] ?: now);
  BOOL st = !Str(t[@"open"]).length && quiet >= 180;
  NSMutableArray *p = [NSMutableArray array];
  if (Truthy(t[@"skipAsked"])) [p addObject:@"Skipping..."];
  else if (st) [p addObject:[NSString stringWithFormat:@"Still working (no news for %ld min)", (long)(quiet / 60)]];
  else if (Str(t[@"stage"]).length) [p addObject:Str(t[@"stage"])];
  [p addObject:ElapsedText(now - ([t[@"since"] doubleValue] ?: now))];
  if (stalled) *stalled = st;
  return [p componentsJoinedByString:@" \u00B7 "];
}

- (void)updSecondTick {
  if (!self.updActive || ![self.updScreen isEqualToString:@"work"] || self.updEnded) return;
  for (NSMutableDictionary *t in self.tasks) {
    NSTextField *l = t[@"timeEl"];
    if (![l isKindOfClass:[NSTextField class]] || ![Str(t[@"state"]) isEqualToString:@"running"]) continue;
    BOOL st = NO;
    NSString *line = [self timeLineFor:t stalled:&st];
    QSetText(l, line, st ? QC(0x93370D) : QC(kQText4));
  }
}

static NSString *TaskWord(NSString *st, BOOL skipAsked) {
  if ([st isEqualToString:@"pending"]) return skipAsked ? @"Will be skipped" : @"Waiting";
  if ([st isEqualToString:@"running"]) return @"Working";
  if ([st isEqualToString:@"done"]) return @"Done";
  if ([st isEqualToString:@"started"]) return @"Opened";
  if ([st isEqualToString:@"skipped"]) return @"Skipped";
  if ([st isEqualToString:@"failed"]) return @"Did not work";
  return @"Needs a look";
}

- (void)buildWork {
  NSView *col = self.col;
  BOOL ended = self.updEnded;
  NSInteger done = 0, current = 0;
  for (NSInteger i = 0; i < (NSInteger)self.tasks.count; i++) {
    NSString *st = Str(self.tasks[i][@"state"]);
    if ([st isEqualToString:@"running"] && !current) current = i + 1;
    if (![st isEqualToString:@"pending"] && ![st isEqualToString:@"running"]) done++;
  }
  NSString *title = [@"Updating " stringByAppendingString:Str(self.D[@"label"]).length ? Str(self.D[@"label"]) : @"this Mac"];
  NSString *sub = @"You can keep using your Mac while this runs. Please leave it plugged in and awake.";
  NSString *icon = @"running";
  NSString *nextText = nil, *summary = @"Working... please leave this window open.", *overall = current ? [NSString stringWithFormat:@"Step %ld of %lu", (long)current, (unsigned long)self.tasks.count] : @"Starting";
  NSString *mainTitle = @"";
  BOOL finishBySelf = NO;
  BOOL celebrate = NO;
  if (ended) {
    NSDictionary *end = self.endInfo ?: @{};
    NSInteger bad = 0, skipped = 0;
    BOOL opened1 = NO, opened2 = NO;   // macOS updates, App Store updates: opened for the person to finish
    BOOL some = NO;                    // something that was chosen is done, or opened
    for (NSDictionary *t in self.tasks) {
      NSString *st = Str(t[@"state"]);
      if ([st isEqualToString:@"failed"] || [st isEqualToString:@"attention"]) bad++;
      if ([st isEqualToString:@"skipped"]) skipped++;
      BOOL o = [st isEqualToString:@"started"] || [st isEqualToString:@"done"];
      if (o) some = YES;
      if ([Str(t[@"key"]) isEqualToString:@"macos-updates"] && o) opened1 = YES;
      if ([Str(t[@"key"]) isEqualToString:@"app-store"] && o) opened2 = YES;
    }
    BOOL dryEnd = Truthy(end[@"dryRun"]) || self.updDry;
    BOOL stopped = self.updStopping && skipped > 0, lost = Truthy(end[@"lost"]), early = Truthy(end[@"early"]);
    NSString *skippedText = skipped ? [NSString stringWithFormat:@"%@ skipped. ", QPlural(skipped, @"item was", @"items were")] : @"";
    if (early) {
      // it ended before there was anything to choose: nothing was looked at or changed
      icon = @"failed"; title = @"Could not look for updates";
      sub = Str(end[@"error"]).length ? Str(end[@"error"]) : @"The update step stopped before it could look for updates. Try again later. If it keeps happening, restart your Mac first.";
    } else if (lost) {
      icon = @"failed"; title = @"The update step stopped";
      sub = self.tasks.count ? @"It stopped before it finished, so some of what you chose may not have been done. Open Updates again to see what is left."
                             : @"It stopped before anything was changed. Open Updates again to try again.";
    }
    else if (stopped) { icon = @"attention"; title = [@"Stopped" stringByAppendingString:bad ? [NSString stringWithFormat:@", with %@ to check", QPlural(bad, @"thing", @"things")] : @""];
      sub = [NSString stringWithFormat:@"%@ skipped. Open Updates again to do %@.", QPlural(skipped, @"item was", @"items were"), skipped == 1 ? @"it" : @"them"]; }
    else if (bad) { icon = @"attention"; title = [NSString stringWithFormat:@"Done, with %@ to check", QPlural(bad, @"thing", @"things")]; sub = [some && !skipped && (dryEnd || !(opened1 || opened2)) ? @"Everything else finished. " : @"" stringByAppendingString:@"The items marked below need a look; your history lists them too."]; }
    else if (!dryEnd && (opened1 || opened2)) {
      // opened, not installed: they are installed only when the person finishes them there
      icon = @"attention";
      title = opened1 ? @"Almost done: finish the macOS updates" : @"Almost done: finish the App Store updates";
      sub = [skippedText stringByAppendingString:opened1 ? [NSString stringWithFormat:@"The rest has finished. The macOS updates are waiting %@: they are installed only when you finish them there.", [self macosPlace]]
                                                       : @"The rest has finished. The App Store updates are waiting on its Updates page: they are installed only when you click Update All there."];
    }
    else if (skipped && !some) { icon = @"skipped"; title = @"Nothing was updated"; sub = @"You skipped everything you chose. Open Updates again to do it."; }
    else if (skipped) { icon = @"done"; title = [NSString stringWithFormat:@"Done, %@ skipped", QPlural(skipped, @"item", @"items")]; sub = @"Everything else you chose has finished. Open Updates again to do the rest."; }
    else { icon = @"done"; title = @"All done"; sub = self.tasks.count ? @"Everything you chose has finished." : [@"Your choices were saved." stringByAppendingString:[[self selection][@"ignores"] count] ? @" The apps you chose are not suggested again." : @""]; celebrate = self.tasks.count > 0 && !dryEnd; }
    overall = early ? @"" : [@"Finished " stringByAppendingString:Str(end[@"at"])];
    NSString *after = @"Then press Check again: the app looks at your Mac once more and shows what changed.";
    nextText = Truthy(end[@"auto"]) ? @"The app now looks at your Mac once more and shows what changed." : @"Press Check again. The app looks at your Mac once more and shows what changed.";
    if (dryEnd) nextText = Truthy(end[@"auto"]) ? @"This was a practice run, so nothing on your Mac was changed. The app now looks at your Mac once more." : @"This was a practice run, so nothing on your Mac was changed.";
    else if (opened1) {
      NSString *how = [[self macosWhere] isEqualToString:@"appstore"] ? @"Finish the macOS updates on the App Store's Updates page (click Update All there); the Mac may restart. "
                                                                      : [NSString stringWithFormat:@"Finish the macOS updates %@; the Mac may restart. ", [self macosPlace]];
      if (opened2) how = [how stringByAppendingString:@"Then finish the App Store updates: click Update All on its Updates page. "];
      nextText = [how stringByAppendingString:after]; finishBySelf = YES;
    }
    else if (opened2) { nextText = [@"Finish the App Store updates: click Update All there. " stringByAppendingString:after]; finishBySelf = YES; }
    if (lost || early) nextText = nil;
    if (early) summary = @"Nothing on your Mac was changed.";
    else if (Str(end[@"error"]).length) summary = Str(end[@"error"]);
    else if (dryEnd) summary = @"Dry run: nothing was changed.";
    else if (Truthy(end[@"saved"])) summary = @"Saved.";
    else summary = @"";
    mainTitle = Truthy(end[@"auto"]) ? @"Check again now" : Truthy(end[@"again"]) ? @"Check again" : @"Back to your report";
    if (Truthy(end[@"auto"])) summary = [summary.length ? [summary stringByAppendingString:@" "] : @"" stringByAppendingString:@"Checking your Mac again in a moment..."];
  }
  CGFloat y = 0;
  double frac = ended ? 1 : MIN(1, (done + (current ? 0.35 : 0)) / MAX(1.0, (double)self.tasks.count));
  if (ended) {
    // the end: a big mark, what happened, and what to do next
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    QIcon *ic = QMakeIcon(c, icon, 32, 28, 64);
    CGFloat x0 = 32 + 64 + 28, w = QW - x0 - 32;
    NSTextField *h = QText(c, title, QSignFont(34), QC(kQInk), x0, 28, w);
    NSTextField *s = QText(c, sub, QF(16, NO), QC(kQText2), x0, NSMaxY(h.frame) + 8, w);
    NSTextField *o = QLine(c, overall, QF(13, NO), QC(kQText4), x0, NSMaxY(s.frame) + 8, w, NSTextAlignmentLeft);
    CGFloat ch = MAX(NSMaxY(o.frame), 28 + 64) + 28;
    [ic setFrameOrigin:NSMakePoint(32, (ch - 64) / 2)];
    c.frame = NSMakeRect(0, y, QW, ch);
    y = NSMaxY(c.frame) + 24;
    if (!self.celebrated) {
      self.celebrated = YES;
      [ic drawInAfter:0.05];
      // a light celebration only when everything chosen was done (docs/DESIGN.md)
      if (celebrate && QMotion()) {
        QConfetti *cf = [[QConfetti alloc] initWithFrame:self.content.bounds];
        cf.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [self.content addSubview:cf positioned:NSWindowAbove relativeTo:nil];
        [cf burst];
      }
    }
    if (nextText && finishBySelf) {
      // something for the person to finish: the amber panel
      QCard *nb = QMakeCard(col, y, QW, 0xFFFAEB, 0xFEDF89);
      QMakeTile(nb, @"restart", @"amberstrong", 24, 20, 40);
      NSTextField *nh = QLine(nb, @"Finish the updates", QSignFont(19), QC(kQInk), 82, 20, QW - 106, NSTextAlignmentLeft);
      NSTextField *nt = QText(nb, nextText, QF(15, NO), QC(0x4A3A1E), 82, NSMaxY(nh.frame) + 4, QW - 106);
      nb.frame = NSMakeRect(0, y, QW, MAX(NSMaxY(nt.frame), 60) + 20);
      y = NSMaxY(nb.frame) + 24;
      nextText = nil;
    }
  } else {
    y = [self updHeader:title sub:sub];
    // how far it is
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    NSString *h2 = current ? [NSString stringWithFormat:@"Working on %ld of %lu", (long)current, (unsigned long)self.tasks.count] : self.tasks.count ? @"Starting" : @"Saving your choices";
    QLine(c, h2, QSignFont(22), QC(kQInk), 28, 24, QW - 56 - 200, NSTextAlignmentLeft);
    QLine(c, [NSString stringWithFormat:@"%ld of %lu done", (long)done, (unsigned long)self.tasks.count], QF(15, NO), QC(kQText3), QW - 28 - 200, 28, 200, NSTextAlignmentRight);
    QBar *pi = [[QBar alloc] initWithFrame:NSMakeRect(28, 64, QW - 56, 12)];
    [c addSubview:pi];
    [pi animateTo:frac from:self.workFracShown];
    NSString *now = current ? Str(self.tasks[current - 1][@"title"]) : @"";
    NSMutableAttributedString *na = [[NSMutableAttributedString alloc] initWithString:now.length ? @"Now: " : @"Getting ready" attributes:@{NSFontAttributeName: QF(15, NO), NSForegroundColorAttributeName: QC(kQText2)}];
    if (now.length) [na appendAttributedString:[[NSAttributedString alloc] initWithString:now attributes:@{NSFontAttributeName: QF(15, YES), NSForegroundColorAttributeName: QC(kQInk)}]];
    NSTextField *nl = QAttrText(c, na, 28, 90, QW - 56);
    c.frame = NSMakeRect(0, y, QW, NSMaxY(nl.frame) + 24);
    y = NSMaxY(c.frame) + 24;
  }
  self.workFracShown = frac;
  if (nextText) {
    // the soft blue note: what happens next
    QCard *nb = QMakeCard(col, y, QW, 0xE6EEF9, 0xFFFFFFFF);
    nb.radius = 12;
    QMakeIcon(nb, @"info", 18, 15, 20);
    NSTextField *nt = QText(nb, nextText, QF(15, NO), QC(0x1E3A60), 50, 14, QW - 68);
    nb.frame = NSMakeRect(0, y, QW, NSMaxY(nt.frame) + 14);
    y = NSMaxY(nb.frame) + 24;
  }
  if (self.tasks.count) y = [self section:ended ? @"What was done" : @"What is being done" note:nil y:y];
  self.tasksBox = [[QFlip alloc] initWithFrame:NSMakeRect(0, y, QW, 10)];
  [col addSubview:self.tasksBox];
  QCard *c = QMakeListCard(self.tasksBox, 0, QW);
  CGFloat cy = 0;
  for (NSInteger i = 0; i < (NSInteger)self.tasks.count; i++) {
    NSMutableDictionary *t = self.tasks[i];
    NSString *st = Str(t[@"state"]);
    BOOL run = [st isEqualToString:@"running"] && !ended;
    QRow *r = QMakeRow(c, cy, 72, i > 0, nil, NULL, i);
    if (run) r.fill = QC(0xF9FAFB);
    if (run && i + 1 == current) [self followRow:r key:[NSString stringWithFormat:@"work %ld", (long)i]];
    QMakeTile(r, [Str(t[@"kind"]) isEqualToString:@"program"] ? @"box" : @"monitor", @"grey", 22, 16, 40);
    // the status at the right (with, while it runs, a thin bar under it)
    CGFloat rightX = QW - 22;
    BOOL canSkip = !ended && !Truthy(t[@"skipAsked"]) && !Truthy(t[@"noSkip"]) && [Str(t[@"kind"]) isEqualToString:@"program"] && ([st isEqualToString:@"running"] || [st isEqualToString:@"pending"]);
    if (canSkip) {
      QButton *m = QBtn(r, @"Skip...", 1, self, @selector(moreClicked:), 0, 0);
      m.tag = i;
      m.frame = NSMakeRect(rightX - 86, 18, 86, 36);
      rightX -= 86 + 16;
    }
    UpdStatus(r, st, TaskWord(st, Truthy(t[@"skipAsked"])), rightX, 36);
    for (NSView *v in r.subviews) {
      if (![v isKindOfClass:[QIcon class]]) continue;
      NSString *was = Str(t[@"shown"]);
      if (was.length && ![was isEqualToString:st] && ![st isEqualToString:@"running"] && ![st isEqualToString:@"pending"]) [(QIcon *)v drawInAfter:0];
    }
    t[@"shown"] = st;
    CGFloat textW = rightX - 78 - 140;
    NSTextField *tl = QLine(r, Str(t[@"title"]), QF(16, YES), QC(kQInk), 78, 14, textW, NSTextAlignmentLeft);
    NSString *det = [st isEqualToString:@"pending"] ? @"" : Str(t[@"detail"]);
    CGFloat ry = NSMaxY(tl.frame) + 2;
    if (det.length) { NSTextField *d = QText(r, det, QF(14, NO), QC(kQText4), 78, ry, textW); ry = NSMaxY(d.frame); }
    t[@"timeEl"] = [NSNull null];
    if (run) {
      BOOL stl = NO;
      NSTextField *tm = QLine(r, [self timeLineFor:t stalled:&stl], QF(13, NO), stl ? QC(0x93370D) : QC(kQText4), 78, ry + 2, textW, NSTextAlignmentLeft);
      t[@"timeEl"] = tm;
      ry = NSMaxY(tm.frame);
      if (Str(t[@"open"]).length) {
        QButton *q = QBtn(r, @"Quit it for me", 1, self, @selector(quitClicked:), 78, ry + 8);
        q.tag = i;
        ry = NSMaxY(q.frame);
      }
    }
    CGFloat rh = MAX(72, ry + 14);
    r.frame = NSMakeRect(0, cy, QW, rh);
    cy += rh;
  }
  QFinishListCard(c, cy);
  self.tasksBox.frame = NSMakeRect(0, y, QW, cy);
  if (!self.tasks.count) { self.tasksBox.hidden = YES; self.tasksBox.frame = NSMakeRect(0, y, QW, 0); }
  [self endColumn:NSMaxY(self.tasksBox.frame) + 10];
  if (ended) [self followRow:nil key:@"work end"];
  if (ended) [self setBarText:summary main:mainTitle mainOn:YES second:@"" secondOn:NO visible:YES];
  else [self setBarText:self.updStopping ? @"Stopping after the current item..." : summary main:@"" mainOn:NO second:self.updStopping ? @"Stopping..." : @"Stop after this one" secondOn:!self.updStopping visible:YES];
}

- (void)showDone:(NSDictionary *)end {
  self.updEnded = YES;
  self.endInfo = end;
  for (NSMutableDictionary *t in self.tasks) {
    NSString *s = Str(t[@"state"]);
    if ([s isEqualToString:@"running"] || [s isEqualToString:@"pending"]) {
      t[@"state"] = Truthy(end[@"lost"]) ? @"failed" : @"skipped";
      if (!Str(t[@"detail"]).length) t[@"detail"] = @"Did not run";
    }
  }
  if (!self.D) {   // it ended before there was anything to choose: say so (nothing was changed)
    self.D = [NSMutableDictionary dictionary];
    NSMutableDictionary *e = [end mutableCopy];
    e[@"early"] = @YES;
    end = e;
  }
  // Afterwards the Mac is checked again by itself (to show what changed), unless the update step
  // failed, or a macOS or App Store update was opened for the person to finish first.
  BOOL again = !Truthy(end[@"lost"]) && !Truthy(end[@"early"]) && !Str(end[@"error"]).length, systemStep = NO;
  for (NSDictionary *t in self.tasks) {
    NSString *st = Str(t[@"state"]);
    if (([Str(t[@"key"]) isEqualToString:@"macos-updates"] || [Str(t[@"key"]) isEqualToString:@"app-store"]) && ([st isEqualToString:@"started"] || [st isEqualToString:@"done"])) systemStep = YES;
  }
  BOOL dry = Truthy(end[@"dryRun"]) || self.updDry;
  BOOL autoAgain = again && (!systemStep || dry);
  NSMutableDictionary *e2 = [end mutableCopy];
  NSDateFormatter *f = [[NSDateFormatter alloc] init];
  f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  f.dateFormat = @"h:mm a";
  e2[@"at"] = [f stringFromDate:[NSDate date]];
  e2[@"again"] = @(again);
  e2[@"auto"] = @(autoAgain);
  self.endInfo = e2;
  if (autoAgain) { self.closePending = YES; self.closeSince = NowSecs() + 5; }
  self.updScreen = @"work";
  [self setClosable:YES];
  [self rebuild];
}

@end
