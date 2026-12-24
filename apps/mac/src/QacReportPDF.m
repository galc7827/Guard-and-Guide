// Native, searchable Letter PDF. All strings come from the selected report model.
#import "Qac.h"

static NSArray *List(id x) { return [x isKindOfClass:[NSArray class]] ? x : @[]; }
static NSColor *Ink(unsigned rgb) {
  return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
static const unsigned navy = 0x142A40, body = 0x354B60, muted = 0x50667A, teal = 0x086B66;
static NSDictionary *PDFStyle(CGFloat size, BOOL bold, unsigned color) {
  return @{NSFontAttributeName: [NSFont systemFontOfSize:size weight:bold ? NSFontWeightSemibold : NSFontWeightRegular],
           NSForegroundColorAttributeName: Ink(color)};
}
static void Label(NSString *s, CGFloat x, CGFloat y, CGFloat size, unsigned color, BOOL bold, CGFloat align) {
  NSDictionary *attrs = PDFStyle(size, bold, color);
  [s drawAtPoint:NSMakePoint(x - align * [s sizeWithAttributes:attrs].width, y) withAttributes:attrs];
}
static void Box(CGFloat x, CGFloat y, CGFloat w, CGFloat h, unsigned color, CGFloat radius) {
  [Ink(color) setFill];
  [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x,y,w,h) xRadius:radius yRadius:radius] fill];
}
static void Rule(CGFloat y) { Box(40,y,532,0.75,0xD9E4E8,0); }
static NSArray *Wrap(NSString *text, CGFloat width, CGFloat size, BOOL bold) {
  NSDictionary *attrs = PDFStyle(size,bold,navy);
  NSMutableArray *lines = [NSMutableArray array];
  NSString *line = @"";
  for (NSString *word in [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
    if (!word.length) continue;
    NSString *joined = line.length ? [NSString stringWithFormat:@"%@ %@", line, word] : word;
    if ([joined sizeWithAttributes:attrs].width <= width) { line = joined; continue; }
    if (line.length) [lines addObject:line];
    line = word;
    if ([word sizeWithAttributes:attrs].width <= width) continue;
    line = @"";
    for (NSUInteger i = 0; i < word.length;) {
      NSRange r = [word rangeOfComposedCharacterSequenceAtIndex:i];
      NSString *ch = [word substringWithRange:r];
      if (line.length && [[line stringByAppendingString:ch] sizeWithAttributes:attrs].width > width) {
        [lines addObject:line]; line = @"";
      }
      line = [line stringByAppendingString:ch];
      i = NSMaxRange(r);
    }
  }
  if (line.length) [lines addObject:line];
  return lines;
}

@interface QReportPDF : NSObject
@property CGContextRef context;
@property NSInteger page;
@property CGFloat y;
@property (copy) NSString *date;
@end

@implementation QReportPDF
- (void)endPage {
  if (!self.page) return;
  [NSGraphicsContext restoreGraphicsState];
  CGPDFContextEndPage(self.context);
}
- (void)newPage {
  [self endPage];
  self.page++;
  CGPDFContextBeginPage(self.context, NULL);
  CGContextTranslateCTM(self.context,0,792);
  CGContextScaleCTM(self.context,1,-1);
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:self.context flipped:YES]];
  [Ink(teal) setFill];
  [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(40,29,19,19)] fill];
  NSBezierPath *tick = [NSBezierPath bezierPath];
  [tick moveToPoint:NSMakePoint(45,38)];
  [tick lineToPoint:NSMakePoint(48,41)];
  [tick lineToPoint:NSMakePoint(54,35)];
  tick.lineWidth = 1.9;
  [NSColor.whiteColor setStroke]; [tick stroke];
  Label(@"Guard & Guide",66,30,13,teal,YES,0);
  Label([@"Checked " stringByAppendingString:self.date],572,32,10,muted,NO,1);
  Rule(60); Rule(742);
  Label(@"Guard & Guide did not share this report.",306,753,9,muted,NO,0);
  Label(@"Guard & Guide " QAC_VERSION "   /   Computer health report",40,753,9,muted,NO,0);
  Label([NSString stringWithFormat:@"Page %ld",(long)self.page],572,753,9,muted,YES,1);
  self.y = 72;
}
- (void)section:(NSString *)heading reserve:(CGFloat)height {
  if (self.y + 44 + height > 730 && self.y > 72) [self newPage];
  Label(heading,40,self.y + 7,16,navy,YES,0);
  self.y += 39;
}
- (void)row:(NSString *)heading status:(NSString *)status title:(NSString *)title details:(NSArray *)details action:(NSString *)action large:(BOOL)large {
  NSArray *badge = @{@"pass": @[@"Good",@(teal),@0xE3F5EF], @"warn": @[@"Review",@0x924E09,@0xFFF0D8],
                     @"fail": @[@"To fix",@0xAC3329,@0xFDEAE7], @"info": @[@"Note",@0x275F9A,@0xE9F2FF],
                     @"improved": @[@"Improved",@(teal),@0xE3F5EF], @"limit": @[@"Limit",@(muted),@0xEEF2F5],
                     @"optional": @[@"Optional",@(teal),@0xE3F5EF]}[status] ?: @[@"Not known",@(muted),@0xEEF2F5];
  NSMutableArray *rows = [NSMutableArray array];
  CGFloat size = large ? 13 : 11.5;
  for (NSString *s in Wrap(title,433,size,YES)) [rows addObject:@[s,@(size),@(navy),@YES,@(size+5)]];
  for (NSString *d in details)
    for (NSString *s in Wrap(d,433,10.5,NO)) [rows addObject:@[s,@10.5,@(body),@NO,@15]];
  for (NSString *s in Wrap(action,433,11,YES)) [rows addObject:@[s,@11,@(teal),@YES,@16]];
  CGFloat height = 18;
  for (NSArray *r in rows) height += [r[4] doubleValue];
  if (heading.length) [self section:heading reserve:MIN(610,height)];
  else if (self.y + height > 730 && self.y > 115) [self newPage];
  NSUInteger pos = 0;
  while (pos < rows.count) {
    Box(40,self.y + 8,81,21,[badge[2] unsignedIntValue],6);
    Label(badge[0],80.5,self.y + 12,10,[badge[1] unsignedIntValue],YES,0.5);
    self.y += 8;
    while (pos < rows.count && self.y + [rows[pos][4] doubleValue] <= 724) {
      NSArray *r = rows[pos++];
      Label(r[0],136,self.y,[r[1] doubleValue],[r[2] unsignedIntValue],[r[3] boolValue],0);
      self.y += [r[4] doubleValue];
    }
    self.y += 9; Rule(self.y);
    if (pos < rows.count) { [self newPage]; [self section:@"Continued" reserve:40]; }
  }
}
- (void)summary:(NSDictionary *)m changes:(NSDictionary *)changes {
  Label(QReportTitle(m),40,73,25,navy,YES,0);
  self.y = 110;
  NSDictionary *device = [m[@"computer"] isKindOfClass:NSDictionary.class] ? m[@"computer"] : @{};
  NSMutableOrderedSet *who = [NSMutableOrderedSet orderedSet];
  for (NSString *key in @[@"name",@"model",@"os"]) if (QStr(device[key]).length) [who addObject:QStr(device[key])];
  for (NSString *s in Wrap([who.array componentsJoinedByString:@"   /   "],530,11,NO)) {
    if (self.y > 700) [self newPage];
    Label(s,40,self.y,11,muted,NO,0); self.y += 15;
  }
  NSUInteger n = List(m[@"attention"]).count;
  NSString *summary = n ? QPlural(n,@"item needs attention.",@"items need attention.") : @"No problems found in the completed checks.";
  if ([changes[@"afterUpdate"] boolValue]) {
    summary = [NSString stringWithFormat:@"Before: %@ / 100 on %@.  Now: %@ / 100.",QStr(changes[@"scoreBefore"]),QNiceDate(QStr(changes[@"from"])),QStr(m[@"score"])];
  } else if (changes) summary = [summary stringByAppendingFormat:@"  Previous score: %@ / 100.",QStr(changes[@"scoreBefore"])];
  NSArray *heads = Wrap([QStr(m[@"headline"]) componentsSeparatedByString:@":"].firstObject,369,17,YES);
  NSArray *lines = Wrap(summary,369,11,NO);
  CGFloat h = MAX(122,60 + 22 * heads.count + 16 * lines.count);
  if (self.y + h + 16 > 730) [self newPage];
  CGFloat y = self.y + 13, cy = y + h / 2;
  Box(40,y,532,h,0xEAF6F4,8);
  NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(63,cy-42,84,84)];
  ring.lineWidth = 8;
  [Ink(0xCBDDDC) setStroke]; [ring stroke];
  NSInteger score = [m[@"score"] integerValue];
  [Ink(teal) setStroke];
  if (score >= 100) [ring stroke];
  else if (score > 0) {
    NSBezierPath *arc = [NSBezierPath bezierPath];
    [arc appendBezierPathWithArcWithCenter:NSMakePoint(105,cy) radius:42 startAngle:-90 endAngle:-90+3.6*score clockwise:NO];
    arc.lineWidth = 8; [arc stroke];
  }
  Label(QStr(m[@"score"]),105,cy-24,28,navy,YES,0.5);
  Label(@"out of 100",105,cy+9,9,muted,NO,0.5);
  CGFloat top = cy - (21 + heads.count * 22 + lines.count * 16) / 2.0;
  Label([@"HEALTH SCORE    /    GRADE " stringByAppendingString:QStr(m[@"grade"])],179,top,9,teal,YES,0);
  top += 18;
  for (NSString *s in heads) { Label(s,179,top,17,navy,YES,0); top += 22; }
  top += 4;
  for (NSString *s in lines) { Label(s,179,top,11,body,NO,0); top += 16; }
  self.y = y + h + 10;
}
- (void)breakdown:(NSArray *)sections {
  NSInteger count[4] = {0}, total = 0;
  for (NSDictionary *sec in sections) for (NSDictionary *it in List(sec[@"items"])) {
    NSString *s = QStr(it[@"status"]);
    count[[s isEqual:@"pass"] ? 0 : ([s isEqual:@"fail"] || [s isEqual:@"warn"]) ? 1 : [s isEqual:@"info"] ? 2 : 3]++;
    total++;
  }
  if (!total) return;
  [self section:@"Check results" reserve:165];
  NSArray *names = @[@"Good",@"To fix or review",count[2] == 1 ? @"Note" : @"Notes",@"Not known"];
  unsigned colors[] = {teal,0xC9701C,0x3476B8,0x778899};
  CGFloat x = 40;
  for (NSInteger i=0;i<4;i++) {
    CGFloat w = 532.0 * count[i] / total;
    if (w > 0) Box(x,self.y,w,7,colors[i],0);
    x += w;
    Box(40+i*133,self.y+18,8,8,colors[i],2);
    Label([NSString stringWithFormat:@"%ld  %@",(long)count[i],names[i]],54+i*133,self.y+15,10,body,YES,0);
  }
  Label(@"The score is Guard & Guide's own. A result marked \"Not known\" could not be verified.",40,self.y+35,10,muted,NO,0);
  self.y += 56;
}
- (void)draw:(NSDictionary *)m {
  self.date = QNiceDate(QStr(m[@"lastChecked"]));
  [self newPage];
  NSDictionary *changes = [m[@"changes"] isKindOfClass:NSDictionary.class] ? m[@"changes"] : nil;
  [self summary:m changes:changes];
  BOOL after = [changes[@"afterUpdate"] boolValue];
  NSString *heading = @"What to do first";
  // The steps are numbered: saving the files from a drive that may be failing comes before any other.
  NSMutableArray *attention = [NSMutableArray array];
  for (NSDictionary *it in List(m[@"attention"])) {
    BOOL drive = [QStr(it[@"id"]) isEqual:@"disk-health"] && [QStr(it[@"status"]) isEqual:@"fail"];
    [attention insertObject:it atIndex:drive ? 0 : attention.count];
  }
  NSMutableArray *limits = [NSMutableArray array];
  if (after) {
    heading = @"What improved";
    for (NSArray *pair in @[@[@"fixed",@"Fixed"],@[@"better",@"Better, with more to do"]]) {
      NSArray *values = List(changes[pair[0]]);
      if (!values.count) continue;
      [self row:heading status:([pair[0] isEqual:@"better"] ? @"improved" : @"pass") title:pair[1] details:@[[values componentsJoinedByString:@"  \u2022  "]] action:nil large:NO];
      heading = nil;
    }
    if (heading) [self row:heading status:@"info" title:@"The follow-up check found no confirmed improvements." details:@[] action:nil large:NO];
    NSMutableArray *next = [NSMutableArray array];
    BOOL last = [[attention valueForKey:@"variant"] containsObject:@"last"];
    for (NSDictionary *it in attention) {
      // (A drive that may be failing is no limit: saving the files comes first. Nor is a browser that gets no more
      // updates, while this Mac can run a macOS that still gets security fixes.)
      BOOL hardware = [@[@"storage-type",@"battery",@"memory"] containsObject:QStr(it[@"id"])];
      BOOL unsupported = last && [@[@"last",@"frozen"] containsObject:QStr(it[@"variant"])];
      [(hardware || unsupported ? limits : next) addObject:it];
    }
    NSString *remaining = next.count ? [[next valueForKey:@"title"] componentsJoinedByString:@"  \u2022  "] : @"No other problems were found in the completed checks.";
    NSString *blocked = limits.count ? [[limits valueForKey:@"title"] componentsJoinedByString:@"  \u2022  "] : @"No hardware or support limits were confirmed.";
    [self row:@"What can still improve" status:(next.count ? QStr(next[0][@"status"]) : @"info") title:remaining details:@[] action:nil large:NO];
    [self row:@"What updates cannot fix" status:(limits.count ? @"limit" : @"info") title:blocked details:@[] action:nil large:NO];
    NSArray *done = List(changes[@"updated"]);
    if (done.count) [self row:@"Work completed" status:@"info" title:@"Done on the Updates page" details:@[[done componentsJoinedByString:@"  \u2022  "]] action:nil large:NO];
    attention = next;
    heading = @"Next steps";
  }
  NSInteger n = 0;
  for (NSDictionary *a in attention) {
    NSString *title = [NSString stringWithFormat:@"%ld. %@",(long)++n,QStr(a[@"title"])];
    [self row:heading status:QStr(a[@"status"]) title:title details:QItemTexts(a) action:QStr(a[@"action"]) large:YES];
    heading = nil;
  }
  heading = @"Hardware and support limits";
  for (NSDictionary *a in limits) {
    [self row:heading status:QStr(a[@"status"]) title:QStr(a[@"title"]) details:QItemTexts(a) action:QStr(a[@"action"]) large:YES];
    heading = nil;
  }
  if (changes) {
    heading = [@"Changes since " stringByAppendingString:QNiceDate(QStr(changes[@"from"]))];
    for (NSArray *pair in @[@[@"fixed",@"Fixed"],@[@"better",@"Improved"],@[@"nowCounted",@"Now counted"],
          @[@"newProblems",@"New"],@[@"worse",@"Worse"],@[@"leftAlone",@"Left as chosen"],
          @[@"notCounted",@"No longer counted"],@[@"updated",@"Done"]]) {
      if (after && [@[@"fixed",@"better",@"updated"] containsObject:pair[0]]) continue;
      NSArray *values = List(changes[pair[0]]);
      if (!values.count) continue;
      [self row:heading status:@"info" title:pair[1] details:@[[values componentsJoinedByString:@"  \u2022  "]] action:nil large:NO];
      heading = nil;
    }
  }
  heading = @"Optional steps that do not affect your score";
  for (NSDictionary *a in List(m[@"optional"])) {
    [self row:heading status:@"optional" title:QStr(a[@"title"]) details:QItemTexts(a) action:QStr(a[@"action"]) large:NO]; heading = nil;
  }
  heading = @"Apps to review";
  NSDictionary *apps = [m[@"programs"] isKindOfClass:NSDictionary.class] ? m[@"programs"] : nil;
  for (NSDictionary *p in List(apps[@"flagged"])) {
    [self row:heading status:@"warn" title:QAppName(p) details:@[QAppWhy(p)] action:nil large:NO]; heading = nil;
  }
  [self breakdown:List(m[@"sections"])];
  for (NSDictionary *sec in List(m[@"sections"])) {
    heading = QStr(sec[@"title"]);
    for (NSDictionary *it in List(sec[@"items"])) {
      NSString *d = QItemTexts(it)[0];
      [self row:heading status:QStr(it[@"status"]) title:QStr(it[@"title"]) details:[d isEqual:@"Unknown"] ? @[] : @[d] action:nil large:NO];
      heading = nil;
    }
  }
  [self endPage];
}
@end

NSData *QReportData(NSDictionary *model) {
  if (![model[@"score"] isKindOfClass:NSNumber.class]) return nil;
  NSMutableData *data = [NSMutableData data];
  CGDataConsumerRef sink = CGDataConsumerCreateWithCFData((__bridge CFMutableDataRef)data);
  if (!sink) return nil;
  CGRect page = CGRectMake(0,0,612,792);
  NSDictionary *meta = @{(id)kCGPDFContextTitle:QReportTitle(model), (id)kCGPDFContextAuthor:@"Guard & Guide"};
  CGContextRef ctx = CGPDFContextCreate(sink,&page,(__bridge CFDictionaryRef)meta);
  CGDataConsumerRelease(sink);
  if (!ctx) return nil;
  QReportPDF *pdf = [QReportPDF new];
  pdf.context = ctx;
  [pdf draw:model];
  CGPDFContextClose(ctx);
  CGContextRelease(ctx);
  return data.length ? data : nil;
}
