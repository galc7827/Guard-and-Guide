// Guard & Guide for Mac: files, dates and the report (the shared engine, run by JavaScriptCore).
#import "Qac.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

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
NSString *QReportTitle(NSDictionary *model) {
  NSDictionary *changes = [model[@"changes"] isKindOfClass:NSDictionary.class] ? model[@"changes"] : nil;
  if ([changes[@"afterUpdate"] boolValue]) return @"Computer Health After Updates";
  return changes ? @"Computer Health Report" : @"Computer Health Before Updates";
}
NSString *QReportFileName(NSDictionary *model) {
  NSDate *d = IsoDate(QStr(model[@"lastChecked"]));
  NSString *stamp = d ? Fmt(d, @"' - 'MMM d, yyyy 'at' h-mm-ss a") : @"";
  return [NSString stringWithFormat:@"Guard & Guide - %@%@.pdf", QReportTitle(model), stamp];
}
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

// When the check in the folder N was made: the time in its name, or its file's own when that is earlier (made before
// flying west, its name can still be ahead). nil when there is no check in it, or it was saved while the clock was
// ahead: that one waits until its day, as on Windows, or a new check would end with the older report.
- (NSDate *)checkDate:(NSString *)n {
  NSDate *f = [[NSFileManager defaultManager] attributesOfItemAtPath:[NSString stringWithFormat:@"%@/checks/%@/scan.json", self.dataDir, n] error:nil].fileModificationDate;
  NSDate *d = f ? [StampDate(n) earlierDate:f] : nil;
  return d && d.timeIntervalSinceNow <= 0 ? d : nil;
}

// The folders of the saved checks, oldest first.
- (NSArray *)checkFolders {
  NSMutableDictionary *at = [NSMutableDictionary dictionary];
  for (NSString *n in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[self.dataDir stringByAppendingPathComponent:@"checks"] error:nil]) {
    NSDate *d = [self checkDate:n];
    if (d) at[n] = d;
  }
  return [at.allKeys sortedArrayUsingComparator:^(NSString *a, NSString *b) {
    NSComparisonResult r = [at[a] compare:at[b]];
    return r ? r : [a compare:b];
  }];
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
  return fl.count ? [self checkDate:fl.lastObject] : nil;
}

// By the calendar, as the pages count them; -1 when there was no check.
- (NSInteger)daysSinceCheck {
  NSDate *d = [self lastCheckDate];
  return d ? DaysAgo(d) : -1;
}

// settings.json: reminder (on or off), reminderEvery (day, week or month; month when missing),
// reminderDay (1 to 28) and reminderWeekday (1 Monday to 7 Sunday). With no choice saved on this account the
// reminder is on when its LaunchAgent is there: the installer makes it only for the person who installs the app.
// reminderOn is what the pages show: on, and its LaunchAgent is there (without it no notice comes).
- (NSDictionary *)settingsDict {
  NSString *agents = [self envVal:@"QAC_AGENTS_DIR"];
  if (!agents.length) agents = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents"];
  BOOL agent = QExists([agents stringByAppendingPathComponent:@"com.qac.macupdater.reminder.plist"]), rem = agent;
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
  return @{@"reminder": @(rem), @"reminderOn": @(rem && agent), @"reminderEvery": every, @"reminderDay": @(day), @"reminderWeekday": @(wd)};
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

// What the report is made from, in one line: each saved check, the update log and what the person
// keeps, with their sizes and times. The same line means the same report.
- (NSString *)modelSignature {
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableString *sig = [NSMutableString string];
  NSArray *own = @[@"update.json", @"kept.json"], *files = [own arrayByAddingObjectsFromArray:[self checkFolders]];
  for (NSString *f in files) {
    NSString *p = [own containsObject:f] ? [self.dataDir stringByAppendingPathComponent:f] : [NSString stringWithFormat:@"%@/checks/%@/scan.json", self.dataDir, f];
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
    NSDate *d = [self checkDate:f];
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
  self.ctx[@"qacKept"] = [self readKept];
  JSValue *v = [self.ctx evaluateScript:@"JSON.stringify(QacReportEngine.reportModel(JSON.parse(qacChecksJson), JSON.parse(qacUpdatesJson), { kept: qacKept }))"];
  id o = QParseJSON([v isString] ? [v toString] : nil);
  return [o isKindOfClass:[NSDictionary class]] ? o : nil;
}

// ------------------------------------------------------------------ small files, and what the person keeps
// Puts O as JSON in the file at P in the data folder: written beside its place first, for this user only, then put there
// whole. NO when that is not possible, and what was there stays; a link or a folder in its place is left alone.
- (BOOL)saveDataFile:(NSString *)p json:(id)o {
  struct stat st;
  if (lstat(p.fileSystemRepresentation, &st) == 0 && !S_ISREG(st.st_mode)) return NO;
  NSData *d = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
  if (!d || ![[NSFileManager defaultManager] createDirectoryAtPath:self.dataDir withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
  NSString *tmp = [self.dataDir stringByAppendingPathComponent:[NSString stringWithFormat:@".%@.%d", p.lastPathComponent.stringByDeletingPathExtension, (int)getpid()]];
  unlink(tmp.fileSystemRepresentation);
  int fd = open(tmp.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
  if (fd < 0) return NO;
  BOOL ok = write(fd, d.bytes, d.length) == (ssize_t)d.length && fsync(fd) == 0;
  if (close(fd) != 0) ok = NO;
  if (ok) ok = rename(tmp.fileSystemRepresentation, p.fileSystemRepresentation) == 0;
  if (!ok) unlink(tmp.fileSystemRepresentation);
  return ok;
}

// The websites and extensions the person chose to keep, also those of before (MODEL.md). None when the file is not there
// or not a valid one (only a regular file is read, never through a link).
- (NSString *)keptFile { return [self.dataDir stringByAppendingPathComponent:@"kept.json"]; }
- (NSArray *)readKept {
  NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:[self keptFile] error:nil];
  if (![a.fileType isEqualToString:NSFileTypeRegular] || a.fileSize > 4 * 1024 * 1024) return @[];
  id o = QParseJSON(QReadFile([self keptFile]));
  return [o isKindOfClass:[NSDictionary class]] && [o[@"kept"] isKindOfClass:[NSArray class]] ? o[@"kept"] : @[];
}
- (NSDictionary *)keptNow:(NSArray *)lines {
  return [self loadEngine] ? [[self.ctx[@"QacReportEngine"] invokeMethod:@"kept" withArguments:@[lines]] toDictionary] ?: @{} : @{};
}
- (NSString *)keptKey:(NSDictionary *)x {
  if (![self loadEngine]) return @"";
  return [[self.ctx[@"QacReportEngine"] invokeMethod:@"keptKey" withArguments:@[QStr(x[@"kind"]), x, QStr(x[@"id"]).length ? x[@"id"] : QStr(x[@"name"])]] toString];
}
// Remembers CHOICES. YES when that worked, or nothing is new.
- (BOOL)saveKept:(NSArray *)choices {
  NSMutableArray *list = [[self readKept] mutableCopy];
  NSMutableDictionary *now = [[self keptNow:list] mutableCopy];
  NSString *at = IsoOf([NSDate date]);
  BOOL changed = NO;
  for (NSDictionary *c in choices) {
    NSString *key = [self keptKey:c];
    BOOL keep = [c[@"keep"] boolValue];
    if ((now[key] != nil) == keep) continue;
    changed = YES;
    if (keep) {
      NSMutableDictionary *x = [c mutableCopy];
      [x removeObjectForKey:@"keep"];
      x[@"at"] = at;
      [list addObject:x];
      now[key] = @YES;
    } else {
      [now removeObjectForKey:key];
      for (NSUInteger i = 0; i < list.count; i++) if ([self keptNow:@[list[i]]][key]) { list[i] = [list[i] mutableCopy]; list[i][@"until"] = at; }
    }
  }
  if (!changed) return YES;
  if (![self saveDataFile:[self keptFile] json:@{@"version": @1, @"kept": list}]) return NO;
  self.modelSig = [self modelSignature];   // (the report on the screen stays: it says itself what was chosen, QacFix.m)
  return YES;
}

@end
