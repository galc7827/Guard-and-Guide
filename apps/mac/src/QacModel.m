// Guard & Guide for Mac: files, dates and the report (the shared engine, run by JavaScriptCore).
#import "Qac.h"

NSString *QStr(id v) {
  if (!v || v == [NSNull null]) return @"";
  if ([v isKindOfClass:[NSString class]]) return v;
  if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
  return @"";
}
NSString *QJoin(NSArray *a) {
  NSMutableArray *x = [NSMutableArray array];
  for (id s in a) if ([QStr(s) length]) [x addObject:QStr(s)];
  if (x.count <= 1) return x.count ? x[0] : @"";
  NSString *last = [x lastObject];
  [x removeLastObject];
  return [NSString stringWithFormat:@"%@ and %@", [x componentsJoinedByString:@", "], last];
}
NSString *QPlural(NSInteger n, NSString *one, NSString *many) {
  return [NSString stringWithFormat:@"%ld %@", (long)n, n == 1 ? one : many];
}
NSString *QReadFile(NSString *p) {
  return [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
}
BOOL QWriteFile(NSString *p, NSString *t) {
  return [t writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
BOOL QExists(NSString *p) { return [[NSFileManager defaultManager] fileExistsAtPath:p]; }
// Starts the program exe for the task t; NO (and a line in the log) if it could not start.
// macOS 10.13 added launchAndReturnError:, which reports a failure; on 10.12 the older launch is
// used, which throws one instead.
BOOL QLaunch(NSTask *t, NSString *exe) {
  if (@available(macOS 10.13, *)) {
    t.executableURL = [NSURL fileURLWithPath:exe];
    NSError *e = nil;
    if ([t launchAndReturnError:&e]) return YES;
    NSLog(@"could not start %@: %@", exe, e);
    return NO;
  }
  t.launchPath = exe;
  @try { [t launch]; return YES; }
  @catch (NSException *x) { NSLog(@"could not start %@: %@", exe, x.reason); return NO; }
}
id QParseJSON(NSString *t) {
  if (!t) return nil;
  NSData *d = [t dataUsingEncoding:NSUTF8StringEncoding];
  if (!d) return nil;
  return [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil];
}
NSString *QJSON(id obj) {
  if (!obj || ![NSJSONSerialization isValidJSONObject:obj]) return @"null";
  NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
  return d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : @"null";
}
NSString *QHTML(NSString *s) {
  s = [s stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"];
  s = [s stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
  s = [s stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
  return [s stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"];
}

static NSDate *IsoDate(NSString *iso) {
  if (![iso length]) return nil;
  static NSDateFormatter *f1, *f2;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    f1 = [[NSDateFormatter alloc] init];
    f1.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f1.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    f1.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss'Z'";
    f2 = [[NSDateFormatter alloc] init];
    f2.locale = f1.locale;
    f2.timeZone = f1.timeZone;
    f2.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'";
  });
  NSDate *d = [f1 dateFromString:iso];
  if (!d) d = [f2 dateFromString:iso];
  if (!d && iso.length >= 19) d = [f1 dateFromString:[[iso substringToIndex:19] stringByAppendingString:@"Z"]];
  return d;
}
// Dates are counted and written the same on every Mac, whatever calendar it is set to (launchd's day of the month
// is the Gregorian one too), and with the month first, as the report's own words write them.
static NSCalendar *Cal(void) { return [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian]; }
static NSString *Fmt(NSDate *d, NSString *f) {
  NSDateFormatter *x = [[NSDateFormatter alloc] init];
  x.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  x.dateFormat = f;
  return [x stringFromDate:d];
}
static NSInteger DaysAgo(NSDate *d) {
  return [Cal() components:NSCalendarUnitDay fromDate:[Cal() startOfDayForDate:d] toDate:[Cal() startOfDayForDate:[NSDate date]] options:0].day;
}
static BOOL ThisYear(NSDate *d) { return [Cal() component:NSCalendarUnitYear fromDate:d] == [Cal() component:NSCalendarUnitYear fromDate:[NSDate date]]; }
// "December 12, 2026 at 3:42 PM".
NSString *QNiceDate(NSString *iso) {
  NSDate *d = IsoDate(iso);
  return d ? Fmt(d, @"MMMM d, yyyy 'at' h:mm a") : @"";
}
// "today", "yesterday", "12 days ago", or the day itself when that is two months ago or more.
NSString *QAgo(NSString *iso) {
  NSDate *d = IsoDate(iso);
  if (!d) return @"";
  NSInteger n = DaysAgo(d);
  return n <= 0 ? @"today" : n == 1 ? @"yesterday" : n < 60 ? [NSString stringWithFormat:@"%ld days ago", (long)n] : Fmt(d, @"MMMM d, yyyy");
}
// "Last checked today, at 3:42 PM", "Last checked 3 days ago, on December 12, 2026", as the Windows app.
NSString *QLastChecked(NSString *iso) {
  NSDate *d = IsoDate(iso);
  if (!d) return @"";
  if (DaysAgo(d) <= 0) return [@"Last checked today, at " stringByAppendingString:Fmt(d, @"h:mm a")];
  NSString *day = Fmt(d, @"MMMM d, yyyy");
  return DaysAgo(d) >= 60 ? [@"Last checked on " stringByAppendingString:day] : [NSString stringWithFormat:@"Last checked %@, on %@", QAgo(iso), day];
}
// "November 3" (with the year when it is another year).
NSString *QDayMonth(NSString *iso) {
  NSDate *d = IsoDate(iso);
  if (!d) return @"";
  return Fmt(d, ThisYear(d) ? @"MMMM d" : @"MMMM d, yyyy");
}
// "Today, 3:42 PM", "Yesterday, 9:10 AM" or "December 12, 2026, 10:04 AM".
NSString *QWhen(NSString *iso) {
  NSDate *d = IsoDate(iso);
  if (!d) return @"";
  NSInteger n = DaysAgo(d);
  if (n == 0) return [@"Today, " stringByAppendingString:Fmt(d, @"h:mm a")];
  if (n == 1) return [@"Yesterday, " stringByAppendingString:Fmt(d, @"h:mm a")];
  return Fmt(d, @"MMMM d, yyyy, h:mm a");
}
// "Today" or "Nov 14", under a small score sign.
NSString *QShortDay(NSString *iso) {
  NSDate *d = IsoDate(iso);
  if (!d) return @"";
  if (DaysAgo(d) == 0) return @"Today";
  return Fmt(d, ThisYear(d) ? @"MMM d" : @"MMM yyyy");
}
// Was the computer checked recently enough (last check LAST) that the reminder at AT stays quiet?
// Every day: checked that same day. Every week: under 6 days before. Every month: under 25 days.
BOOL QRecentCheck(NSString *every, NSDate *last, NSDate *at) {
  if (!last) return NO;
  if ([every isEqualToString:@"day"]) return [Cal() isDate:last inSameDayAsDate:at];
  double days = [at timeIntervalSinceDate:last] / 86400.0;
  return days < ([every isEqualToString:@"week"] ? 6 : 25);
}

// The next reminder that will really show (10:00 every day, on WEEKDAY 1 Monday to 7 Sunday, or on
// DAY 1 to 28 of the month), as "January 1, 2027". One too soon after LAST is skipped.
NSString *QNextReminder(NSString *every, NSInteger day, NSInteger weekday, NSDate *last) {
  NSCalendar *cal = Cal();
  NSDate *now = [NSDate date];
  NSDateComponents *step = [[NSDateComponents alloc] init];
  NSDate *d;
  if ([every isEqualToString:@"day"] || [every isEqualToString:@"week"]) {
    NSDateComponents *c = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:now];
    c.hour = 10;
    d = [cal dateFromComponents:c];
    step.day = 1;
    if ([every isEqualToString:@"week"]) {
      // NSCalendar counts 1 as Sunday to 7 as Saturday; here 1 is Monday to 7 Sunday.
      NSInteger want = MAX(1, MIN(7, weekday)) % 7 + 1;
      NSInteger have = [cal component:NSCalendarUnitWeekday fromDate:d];
      NSDateComponents *ahead = [[NSDateComponents alloc] init];
      ahead.day = (want - have + 7) % 7;
      d = [cal dateByAddingComponents:ahead toDate:d options:0];
      step.day = 7;
    }
  } else {
    NSDateComponents *c = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:now];
    c.day = MAX(1, MIN(28, day));
    c.hour = 10;
    d = [cal dateFromComponents:c];
    step.month = 1;
  }
  if ([d compare:now] != NSOrderedDescending) d = [cal dateByAddingComponents:step toDate:d options:0];
  for (int i = 0; i < 3 && QRecentCheck(every, last, d); i++) d = [cal dateByAddingComponents:step toDate:d options:0];
  return Fmt(d, @"MMMM d, yyyy");
}

// ---- The report's words, on the page and in the saved file.
static NSString *Trim(NSString *s) { return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]; }
// The words alone, to compare: small letters, without the dots at the end.
static NSString *Bare(NSString *s) {
  NSMutableCharacterSet *end = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
  [end addCharactersInString:@".\u2026"];
  return [s.lowercaseString stringByTrimmingCharactersInSet:end];
}
// An item's detail and its explanation, without what is said already (as the Windows app): a detail that only
// repeats the heading ("Off" under "Firewall is off"), or two texts that say the same.
NSArray *QItemTexts(NSDictionary *it) {
  NSString *d = Trim(QStr(it[@"detail"])), *e = Trim(QStr(it[@"explain"])), *t = Bare(QStr(it[@"title"])), *a = Bare(d), *b = Bare(e);
  if (a.length && ([t isEqualToString:a] || [t hasSuffix:[@" " stringByAppendingString:a]] || (a.length >= 8 && [t containsString:a]))) d = @"";
  else if (a.length && b.length && ([a isEqualToString:b] || (MIN(a.length, b.length) >= 8 && ([a containsString:b] || [b containsString:a])))) {
    if (d.length >= e.length) e = @""; else d = @"";
  }
  return @[d, e];
}
// An app to look at: its name and version (the version left out when the name has it already: "WinRAR 6.02")...
NSString *QAppName(NSDictionary *p) {
  NSString *n = QStr(p[@"name"]), *v = Trim(QStr(p[@"version"])), *first = [v componentsSeparatedByString:@"."][0];
  NSString *has = [NSString stringWithFormat:@"(^|[^\\d.])%@(?!\\d)", [NSRegularExpression escapedPatternForString:first]];
  if (!first.length || [n rangeOfString:has options:NSRegularExpressionSearch].location != NSNotFound) return n;
  return [NSString stringWithFormat:@"%@ %@", n, v];
}
// ...and what to do about it, then why, in whole sentences (the report's reasons are phrases: "shows ads").
NSString *QAppWhy(NSDictionary *p) {
  NSString *say = @{@"remove": @"Consider removing it.", @"ask": @"Check that you want it.", @"update": @"Update it."}[QStr(p[@"verdict"])] ?: @"";
  NSString *why = Trim(QStr(p[@"why"]));
  if (why.length) why = [[why substringToIndex:1].uppercaseString stringByAppendingString:[why substringFromIndex:1]];
  if (why.length && ![@".!?" containsString:[why substringFromIndex:why.length - 1]]) why = [why stringByAppendingString:@"."];
  return Trim([NSString stringWithFormat:@"%@ %@", say, why]);
}

@implementation QApp (Model)

// "2026-12-15 103000" or "2026-12-15 103000 (2)" as a date (the Mac's own time zone).
static NSDate *StampDate(NSString *s) {
  if (s.length < 17) return nil;
  NSDateFormatter *f = [[NSDateFormatter alloc] init];
  f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  f.dateFormat = @"yyyy-MM-dd HHmmss";
  return [f dateFromString:[s substringToIndex:17]];
}

// One saved while the clock was ahead (or before flying west) waits until its day, as on Windows: a new
// check must not end with that older report.
- (NSArray *)checkFolders {
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[self.dataDir stringByAppendingPathComponent:@"checks"] error:nil];
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *n in [names sortedArrayUsingSelector:@selector(compare:)]) {
    NSDate *d = StampDate(n);
    if (d && d.timeIntervalSinceNow <= 0 && QExists([NSString stringWithFormat:@"%@/checks/%@/scan.json", self.dataDir, n])) [out addObject:n];
  }
  return out;
}

static NSString *IsoOf(NSDate *d) {
  NSDateFormatter *f = [[NSDateFormatter alloc] init];
  f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  f.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
  f.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss'Z'";
  return [f stringFromDate:d];
}

- (NSDate *)lastCheckDate {
  NSArray *fl = [self checkFolders];
  return fl.count ? StampDate([fl lastObject]) : nil;
}

- (double)daysSinceCheck {
  NSDate *d = [self lastCheckDate];
  if (!d) return 99999;
  return [[NSDate date] timeIntervalSinceDate:d] / 86400.0;
}

// settings.json: reminder (on or off), reminderEvery (day, week or month; month when missing),
// reminderDay (1 to 28) and reminderWeekday (1 Monday to 7 Sunday). With no choice saved on this account the
// reminder is on when its LaunchAgent is there: the installer makes it only for the person who installs the app.
- (NSDictionary *)settingsDict {
  NSString *agents = [self envVal:@"QAC_AGENTS_DIR"];
  if (!agents.length) agents = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents"];
  BOOL rem = QExists([agents stringByAppendingPathComponent:@"com.qac.macupdater.reminder.plist"]);
  int day = 1, wd = 1;
  NSString *every = @"month";
  id d = QParseJSON(QReadFile([self.dataDir stringByAppendingPathComponent:@"settings.json"]));
  if ([d isKindOfClass:[NSDictionary class]]) {
    id r = d[@"reminder"];
    if (r) rem = [r respondsToSelector:@selector(boolValue)] ? [r boolValue] : YES;
    id rd = d[@"reminderDay"], rw = d[@"reminderWeekday"], re = d[@"reminderEvery"];
    int v = [rd respondsToSelector:@selector(intValue)] ? [rd intValue] : 0;
    if (v >= 1 && v <= 28) day = v;
    v = [rw respondsToSelector:@selector(intValue)] ? [rw intValue] : 0;
    if (v >= 1 && v <= 7) wd = v;
    if ([re isKindOfClass:[NSString class]] && ([re isEqualToString:@"day"] || [re isEqualToString:@"week"])) every = re;
  }
  return @{@"reminder": @(rem), @"reminderEvery": every, @"reminderDay": @(day), @"reminderWeekday": @(wd)};
}

// The shared engine and rules, loaded once into JavaScriptCore (no page, nothing visible).
- (BOOL)loadEngine {
  if (self.ctx) return YES;
  NSString *kb = QReadFile([self.resDir stringByAppendingPathComponent:@"app/kb.js"]);
  NSString *eng = QReadFile([self.resDir stringByAppendingPathComponent:@"app/engine.js"]);
  if (!kb || !eng) return NO;
  JSContext *c = [[JSContext alloc] init];
  c.exceptionHandler = ^(JSContext *cx, JSValue *ex) { NSLog(@"engine: %@", ex); };
  [c evaluateScript:kb];
  [c evaluateScript:eng];
  if (![[c evaluateScript:@"typeof QacReportEngine === 'object' && typeof QacReportEngine.reportModel === 'function'"] toBool]) return NO;
  self.ctx = c;
  return YES;
}

// What the report is made from, in one line: each saved check and the update log, with their sizes
// and times. The same line means the same report.
- (NSString *)modelSignature {
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableString *sig = [NSMutableString string];
  NSArray *files = [@[@"update.json"] arrayByAddingObjectsFromArray:[self checkFolders]];
  for (NSString *f in files) {
    NSString *p = [f isEqualToString:@"update.json"] ? [self.dataDir stringByAppendingPathComponent:f] : [NSString stringWithFormat:@"%@/checks/%@/scan.json", self.dataDir, f];
    NSDictionary *a = [fm attributesOfItemAtPath:p error:nil];
    [sig appendFormat:@"%@|%llu|%.3f\n", f, a ? a.fileSize : 0ULL, a ? [a.fileModificationDate timeIntervalSince1970] : 0.0];
  }
  return sig;
}

// The report model (apps/shared/MODEL.md) from the saved checks and update runs.
- (void)loadModel {
  self.modelSig = [self modelSignature];
  NSMutableArray *parts = [NSMutableArray array];
  for (NSString *f in [self checkFolders]) {
    NSString *s = QReadFile([NSString stringWithFormat:@"%@/checks/%@/scan.json", self.dataDir, f]);
    NSDate *d = StampDate(f);
    if (!s || !d) continue;
    // (without the apps' pictures, most of a check's size: the report does not show them)
    s = [s stringByReplacingOccurrencesOfString:@"\"(icon|image)\"\\s*:\\s*\"data:image/[a-z]+;base64,[A-Za-z0-9+/=]*\"" withString:@"\"$1\":\"\"" options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)];
    if (![QParseJSON(s) isKindOfClass:[NSDictionary class]]) continue;
    [parts addObject:@{@"at": IsoOf(d), @"json": [NSString stringWithFormat:@"{\"at\":\"%@\",\"scan\":%@}", IsoOf(d), s]}];
  }
  self.checkParts = parts;
  NSString *upd = QReadFile([self.dataDir stringByAppendingPathComponent:@"update.json"]);
  if (![QParseJSON(upd) isKindOfClass:[NSDictionary class]]) upd = @"{\"version\":1,\"runs\":[]}";
  self.updJsonText = upd;
  self.model = [self modelWithChecksUpTo:nil];
}

// The model as it was at the check made at AT (ISO), or now when AT is nil. A past check's own report needs only
// that check and the one before it (what changed).
- (NSDictionary *)modelWithChecksUpTo:(NSString *)at {
  NSMutableArray *js = [NSMutableArray array];
  for (NSDictionary *p in self.checkParts) if (!at || [p[@"at"] compare:at] != NSOrderedDescending) [js addObject:p[@"json"]];
  if (at && js.count > 2) [js removeObjectsInRange:NSMakeRange(0, js.count - 2)];
  if (![self loadEngine]) return nil;
  self.ctx[@"qacChecksJson"] = [NSString stringWithFormat:@"[%@]", [js componentsJoinedByString:@","]];
  self.ctx[@"qacUpdatesJson"] = self.updJsonText ?: @"{\"runs\":[]}";
  JSValue *v = [self.ctx evaluateScript:@"JSON.stringify(QacReportEngine.reportModel(JSON.parse(qacChecksJson), JSON.parse(qacUpdatesJson), {}))"];
  id o = QParseJSON([v isString] ? [v toString] : nil);
  return [o isKindOfClass:[NSDictionary class]] ? o : nil;
}

// The report as one file (opens in any browser; nothing in it runs).
- (NSString *)reportHTML {
  NSDictionary *m = self.model;
  if (![m[@"score"] isKindOfClass:[NSNumber class]]) return @"";
  NSMutableString *h = [NSMutableString string];
  NSDictionary *cmp = [m[@"computer"] isKindOfClass:[NSDictionary class]] ? m[@"computer"] : @{};
  NSString *cond = QStr(m[@"condition"]);
  NSString *tint = [cond isEqualToString:@"good"] ? @"#067647" : [cond isEqualToString:@"fair"] ? @"#B54708" : @"#B42318";
  // An item's status in words beside its mark (it may be printed in grey, or read by someone who sees no difference between
  // the colours), and its texts, each on a line of its own.
  NSString *(^mark)(NSDictionary *) = ^(NSDictionary *it) { return [NSString stringWithFormat:@"<span class=\"s %@\">&#9679; %@</span>", QHTML(QStr(it[@"status"])), QHTML(QStatusWord(QStr(it[@"status"])))]; };
  NSString *(^texts)(NSDictionary *) = ^(NSDictionary *it) {
    NSArray *tx = QItemTexts(it);
    return [NSString stringWithFormat:@"%@%@", [tx[0] length] ? [NSString stringWithFormat:@"<div class=\"d\">%@</div>", QHTML(tx[0])] : @"", [tx[1] length] ? [NSString stringWithFormat:@"<div>%@</div>", QHTML(tx[1])] : @""];
  };
  NSString *(^todo)(NSString *, NSDictionary *) = ^(NSString *lead, NSDictionary *it) { return [QStr(it[@"action"]) length] ? [NSString stringWithFormat:@"<div class=\"todo\"><b>%@</b> %@</div>", lead, QHTML(QStr(it[@"action"]))] : @""; };
  [h appendString:@"<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>Computer report</title><style>"
    "body{font:15px/1.5 -apple-system,Helvetica,Arial,sans-serif;color:#101828;max-width:760px;margin:32px auto;padding:0 20px}"
    "h1{font-size:26px;margin:0 0 4px}h2{font-size:18px;margin:28px 0 8px}.sub{color:#667085}"
    ".card{border:1px solid #EAECF0;border-radius:12px;padding:14px 18px;margin:10px 0}"
    ".score{font-size:44px;font-weight:700}.row{padding:6px 0;border-top:1px solid #F2F4F7}.row:first-child{border-top:0}"
    ".k{font-weight:600}.d{color:#667085}.s{display:inline-block;min-width:112px;font-size:13px;font-weight:600}.todo{background:#EFF4FF;border-radius:8px;padding:8px 12px;margin-top:6px}"
    ".pass{color:#067647}.warn{color:#B54708}.fail{color:#B42318}.info,.unknown{color:#667085}"
    "</style></head><body>"];
  [h appendFormat:@"<h1>%@</h1><div class=\"sub\">%@ &middot; %@ &middot; checked %@</div>",
    QHTML(QStr(cmp[@"name"]).length ? QStr(cmp[@"name"]) : @"Your computer"), QHTML(QStr(cmp[@"os"])), QHTML(QStr(cmp[@"model"])), QHTML(QNiceDate(QStr(m[@"lastChecked"])))];
  [h appendFormat:@"<div class=\"card\"><span class=\"score\" style=\"color:%@\">%@ &nbsp;%@</span> <span class=\"sub\">out of 100</span><div><b>%@</b></div>", tint, QHTML(QStr(m[@"grade"])), QHTML(QStr(m[@"score"])), QHTML(QStr(m[@"headline"]))];
  NSArray *held = m[@"heldDownBy"];
  if ([held isKindOfClass:[NSArray class]] && held.count) {
    [h appendString:@"<div class=\"sub\">What holds it back:</div><ul>"];
    for (id x in held) [h appendFormat:@"<li>%@</li>", QHTML(QStr(x))];
    [h appendString:@"</ul>"];
  }
  [h appendString:@"</div>"];
  NSArray *att = m[@"attention"];
  if ([att isKindOfClass:[NSArray class]] && att.count) {
    [h appendString:@"<h2>What needs attention</h2>"];
    for (NSDictionary *a in att) [h appendFormat:@"<div class=\"card\"><div>%@ <span class=\"k\">%@</span></div>%@%@</div>", mark(a), QHTML(QStr(a[@"title"])), texts(a), todo(@"What to do:", a)];
  }
  NSArray *opt = m[@"optional"];
  if ([opt isKindOfClass:[NSArray class]] && opt.count) {
    [h appendString:@"<h2>Optional extra steps</h2><div class=\"sub\">Doesn't affect your score. Do them if you like.</div>"];
    for (NSDictionary *a in opt) [h appendFormat:@"<div class=\"card\"><div class=\"k\">%@</div>%@%@</div>", QHTML(QStr(a[@"title"])), texts(a), todo(@"If you want to:", a)];
  }
  [h appendString:@"<h2>Everything that was checked</h2>"];
  for (NSDictionary *s in m[@"sections"]) {
    [h appendFormat:@"<div class=\"card\"><div class=\"k\">%@</div>", QHTML(QStr(s[@"title"]))];
    for (NSDictionary *it in s[@"items"]) {
      [h appendFormat:@"<div class=\"row\">%@ <span class=\"k\">%@</span> <span class=\"d\">%@</span></div>", mark(it), QHTML(QStr(it[@"title"])), QHTML(QItemTexts(it)[0])];
    }
    [h appendString:@"</div>"];
  }
  NSDictionary *pr = [m[@"programs"] isKindOfClass:[NSDictionary class]] ? m[@"programs"] : nil;
  if ([pr[@"flagged"] count]) {
    [h appendString:@"<h2>Apps to look at</h2><div class=\"card\">"];
    for (NSDictionary *p in pr[@"flagged"]) [h appendFormat:@"<div class=\"row\"><div class=\"k\">%@</div><div class=\"d\">%@</div></div>", QHTML(QAppName(p)), QHTML(QAppWhy(p))];
    [h appendString:@"</div>"];
  }
  [h appendString:@"<p class=\"sub\">Made by Guard &amp; Guide " QAC_VERSION " on this Mac. This report was not sent to anyone. The score is Guard &amp; Guide's own.</p></body></html>"];
  return h;
}

@end
