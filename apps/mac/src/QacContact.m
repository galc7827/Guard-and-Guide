// Guard & Guide for Mac: "Need a hand?" (docs/DESIGN.md): someone to ask for help.
//
// A name and an email address, added in Settings > "Who to ask for help" and kept in contact.json in
// the data folder, on this Mac only and for this user only (600). At the foot of the sidebar a card
// shows them as plain text, never as a link; where the card has no room, a small "?" sign has them
// in its tooltip. There is none until someone adds one: the installer never reads, copies or makes
// this file, and no report has what is in it.
#import "Qac.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

// ------------------------------------------------------------------ the words
static BOOL IsSpace(unichar c) {
  return c == 0x20 || (c >= 0x09 && c <= 0x0D) || c == 0x85 || c == 0xA0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200A) ||
         c == 0x2028 || c == 0x2029 || c == 0x202F || c == 0x205F || c == 0x3000;
}

// One line of plain text: control and invisible formatting characters (such as right-to-left
// overrides) and broken characters dropped, runs of spaces made one, trimmed.
NSString *QPlainLine(NSString *s) {
  NSMutableString *o = [NSMutableString string];
  NSCharacterSet *hidden = [NSCharacterSet controlCharacterSet];   // control and format characters (Cc, Cf)
  BOOL space = NO;
  for (NSUInteger i = 0; i < s.length; i++) {
    unichar c = [s characterAtIndex:i];
    NSUInteger n = 1;
    if (CFStringIsSurrogateHighCharacter(c)) {
      if (i + 1 >= s.length || !CFStringIsSurrogateLowCharacter([s characterAtIndex:i + 1])) continue;
      n = 2;
      if ([hidden longCharacterIsMember:CFStringGetLongCharacterForSurrogatePair(c, [s characterAtIndex:i + 1])]) { i++; continue; }
    } else {
      if (IsSpace(c)) { space = YES; continue; }
      if (CFStringIsSurrogateLowCharacter(c) || c == 0xFFFD || [hidden characterIsMember:c]) continue;
    }
    if (space && o.length) [o appendString:@" "];
    space = NO;
    [o appendString:[s substringWithRange:NSMakeRange(i, n)]];
    i += n - 1;
  }
  return o;
}

// The name as it is kept and shown: one plain line, at most 60 characters; nil when there is none.
NSString *QContactName(id v) {
  if (![v isKindOfClass:[NSString class]]) return nil;
  NSString *t = QPlainLine(v);
  if (t.length > 60) t = QPlainLine([t substringToIndex:[t rangeOfComposedCharacterSequenceAtIndex:60].location]);
  return t.length ? t : nil;
}

// Is this one email address (name@example.com)? Never cut to fit: a shortened address is a wrong one.
BOOL QIsEmail(NSString *t) {
  if (!t.length || t.length > 254) return NO;
  static NSRegularExpression *re;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    re = [NSRegularExpression regularExpressionWithPattern:@"^[\\p{L}\\p{N}.!#$%\\&'*+/=?\\^_`\\{|\\}~\\-]{1,64}@[\\p{L}\\p{N}\\-]+(\\.[\\p{L}\\p{N}\\-]+)+\\z" options:0 error:nil];
  });
  return [re numberOfMatchesInString:t options:0 range:NSMakeRange(0, t.length)] == 1;
}

// The contact in the text of contact.json, as @{name, email}; nil when it is not a valid one.
NSDictionary *QContactFrom(NSString *json) {
  if (!json.length) return nil;
  id o = QParseJSON(json);
  if (![o isKindOfClass:[NSDictionary class]] || ![o[@"email"] isKindOfClass:[NSString class]]) return nil;
  NSString *name = QContactName(o[@"name"]), *email = QPlainLine(o[@"email"]);
  return name && QIsEmail(email) ? @{@"name": name, @"email": email} : nil;
}

// ------------------------------------------------------------------ Settings' boxes: one line of plain text
// What may be typed: one line (a pasted line break becomes a space), MAX characters at most.
@interface QOneLine : NSFormatter
@property NSUInteger max;
@end
@implementation QOneLine
- (NSString *)stringForObjectValue:(id)o { return [o isKindOfClass:[NSString class]] ? o : @""; }
- (BOOL)getObjectValue:(id *)o forString:(NSString *)s errorDescription:(NSString **)e { if (o) *o = s ?: @""; return YES; }
- (BOOL)isPartialStringValid:(NSString *)s newEditingString:(NSString **)ns errorDescription:(NSString **)e {
  NSString *t = [[s componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@" "];
  if (t.length > self.max) t = [t substringToIndex:[t rangeOfComposedCharacterSequenceAtIndex:self.max].location];
  if ([t isEqualToString:s]) return YES;
  if (ns) *ns = t;
  return NO;
}
@end
// The box's frame: white, rounded, teal while typing in it.
@interface QFieldBox : NSView
@property (nonatomic) BOOL focused;
@end
@implementation QFieldBox
- (BOOL)isFlipped { return YES; }
- (void)setFocused:(BOOL)f { _focused = f; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)r {
  CGFloat in = _focused ? 1 : 0.5;
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, in, in) xRadius:8 yRadius:8];
  [[NSColor whiteColor] setFill];
  [p fill];
  p.lineWidth = _focused ? 2 : 1;
  [(_focused ? QC(kQGreen) : QC(0x8A94A6)) setStroke];
  [p stroke];
}
// a click on the frame's edge types into the box
- (void)mouseDown:(NSEvent *)e {
  for (NSView *v in self.subviews) if ([v acceptsFirstResponder]) { [self.window makeFirstResponder:v]; return; }
}
@end
@interface QBoxField : NSTextField
@end
@implementation QBoxField
- (void)frameFocused:(BOOL)on { if ([self.superview isKindOfClass:[QFieldBox class]]) ((QFieldBox *)self.superview).focused = on; }
- (BOOL)becomeFirstResponder { BOOL ok = [super becomeFirstResponder]; if (ok) [self frameFocused:YES]; return ok; }
- (void)textDidEndEditing:(NSNotification *)n { [super textDidEndEditing:n]; [self frameFocused:NO]; }
@end

// A box with VALUE in it, W wide and 44 tall at X, Y; Return in it presses ACTION.
static NSTextField *Box(NSView *parent, NSString *value, NSString *label, NSUInteger max, CGFloat x, CGFloat y, CGFloat w, id target, SEL action) {
  QFieldBox *box = [[QFieldBox alloc] initWithFrame:NSMakeRect(x, y, w, 44)];
  [parent addSubview:box];
  NSTextField *f = [[QBoxField alloc] initWithFrame:NSZeroRect];
  QOneLine *one = [[QOneLine alloc] init];
  one.max = max;
  f.formatter = one;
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
  CGFloat fh = ceil([f.cell cellSizeForBounds:NSMakeRect(0, 0, w - 24, 100)].height);
  f.frame = NSMakeRect(12, floor((44 - fh) / 2), w - 24, fh);
  [box addSubview:f];
  return f;
}

// ------------------------------------------------------------------ the sidebar's card
static CGFloat TextW(NSString *s, CGFloat size) { return ceil([s sizeWithAttributes:@{NSFontAttributeName: QF(size, NO)}].width); }

// The address in a card W wide, easy to read first: on one line, its letters stepping down just
// enough (14 to 12 points), then on two lines broken only after the "@"; only then smaller, to 10
// points, each with the card's sides (PAD) a little narrower if that is enough. Longer still, it
// wraps where it must.
static NSString *EmailFit(NSString *mail, CGFloat w, CGFloat *size, CGFloat *pad) {
  NSUInteger cut = NSMaxRange([mail rangeOfString:@"@" options:NSBackwardsSearch]);
  NSString *a = [mail substringToIndex:cut], *b = [mail substringFromIndex:cut], *two = [NSString stringWithFormat:@"%@\n%@", a, b];
  for (NSArray *sizes in @[@[@14, @13.5, @13, @12.5, @12], @[@11.5, @11, @10.5, @10]])
    for (NSNumber *p in @[@16, @10]) {
      CGFloat room = w - 2 * p.doubleValue - 6;   // (a label keeps 2 points each side of its words)
      *pad = p.doubleValue;
      for (NSNumber *z in sizes) if (TextW(mail, z.doubleValue) <= room) { *size = z.doubleValue; return mail; }
      for (NSNumber *z in sizes) if (TextW(a, z.doubleValue) <= room && TextW(b, z.doubleValue) <= room) { *size = z.doubleValue; return two; }
    }
  *size = 10;
  return two;
}

static QCard *Plate(NSRect r, CGFloat radius) {
  QCard *c = [[QCard alloc] initWithFrame:r];
  c.fill = [NSColor whiteColor];
  c.border = QC(kQLine);
  c.radius = radius;
  return c;
}

@implementation QApp (Contact)

- (NSString *)contactFile { return [self.dataDir stringByAppendingPathComponent:@"contact.json"]; }

// Who is set now, as @{name, email}; nil when no one is, or the file is not a valid one (only a
// regular file of at most 4 KB is read, never through a link).
- (NSDictionary *)readContact {
  NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:[self contactFile] error:nil];
  if (![a.fileType isEqualToString:NSFileTypeRegular] || a.fileSize > 4096) return nil;
  return QContactFrom(QReadFile([self contactFile]));
}

// Keeps who to ask: "saved"; "missing" (the name or the address is empty) or "email" (not an email
// address), and nothing is written; "failed" (it could not be written, and what was there stays). The
// file is written beside its place first, for this user only, then put there whole; a link or a
// folder in its place is left alone.
- (NSString *)saveContact:(NSString *)nm email:(NSString *)em {
  NSString *name = QContactName(nm), *email = QPlainLine(em ?: @"");
  if (!name || !email.length) return @"missing";
  if (!QIsEmail(email)) return @"email";
  NSString *p = [self contactFile];
  struct stat st;
  if (lstat(p.fileSystemRepresentation, &st) == 0 && !S_ISREG(st.st_mode)) return @"failed";
  NSData *d = [NSJSONSerialization dataWithJSONObject:@{@"name": name, @"email": email} options:0 error:nil];
  if (!d || ![[NSFileManager defaultManager] createDirectoryAtPath:self.dataDir withIntermediateDirectories:YES attributes:nil error:nil]) return @"failed";
  NSString *tmp = [self.dataDir stringByAppendingPathComponent:[NSString stringWithFormat:@".contact.%d", (int)getpid()]];
  unlink(tmp.fileSystemRepresentation);
  int fd = open(tmp.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
  if (fd < 0) return @"failed";
  BOOL ok = write(fd, d.bytes, d.length) == (ssize_t)d.length && fsync(fd) == 0;
  if (close(fd) != 0) ok = NO;
  if (ok) ok = rename(tmp.fileSystemRepresentation, p.fileSystemRepresentation) == 0;
  if (!ok) { unlink(tmp.fileSystemRepresentation); return @"failed"; }
  return @"saved";
}

// Removes who to ask; YES also when no one was set. A link in its place is removed itself, never
// what it points to; a folder is left alone.
- (BOOL)removeContact {
  struct stat st;
  if (lstat([self contactFile].fileSystemRepresentation, &st) != 0) return errno == ENOENT;
  return !S_ISDIR(st.st_mode) && unlink([self contactFile].fileSystemRepresentation) == 0;
}

// ------------------------------------------------------------------ the sidebar
- (QCard *)contactCardView {
  CGFloat w = kQRailW - 32, size = 14, pad = 16;
  NSString *mail = EmailFit(self.contactInfo[@"email"], w, &size, &pad);
  QCard *card = Plate(NSMakeRect(16, 0, w, 90), 14);
  NSTextField *h = [NSTextField labelWithAttributedString:[[NSAttributedString alloc] initWithString:@"NEED A HAND?"
    attributes:@{NSFontAttributeName: QF(12, YES), NSForegroundColorAttributeName: QC(0x667085), NSKernAttributeName: @(0.7)}]];
  h.frame = NSMakeRect(pad, 14, w - 2 * pad, 16);
  [card addSubview:h];
  NSTextField *n = QText(card, self.contactInfo[@"name"], QF(15, YES), QC(kQInk), pad, 36, w - 2 * pad);
  NSTextField *e = QText(card, mail, QF(size, NO), QC(kQText3), pad, NSMaxY(n.frame) + 2, w - 2 * pad);
  for (NSTextField *t in @[n, e]) { t.selectable = NO; t.allowsEditingTextAttributes = NO; }   // plain words, never a link
  card.frame = NSMakeRect(16, 0, w, NSMaxY(e.frame) + 14);
  return card;
}

// The same words in the tooltip of a small "?" sign (VoiceOver reads them).
- (QCard *)contactSignView {
  QCard *s = Plate(NSMakeRect(0, 0, 44, 44), 12);
  NSTextField *q = QLine(s, @"?", QSignFont(20), QC(kQGreen), 0, 0, 44, NSTextAlignmentCenter);
  [q setFrameOrigin:NSMakePoint(0, floor((44 - q.frame.size.height) / 2))];
  [q setAccessibilityElement:NO];
  NSString *tip = [NSString stringWithFormat:@"Need a hand? %@, %@", self.contactInfo[@"name"], self.contactInfo[@"email"]];
  s.toolTip = tip;
  [s setAccessibilityElement:YES];
  [s setAccessibilityRole:NSAccessibilityStaticTextRole];
  [s setAccessibilityLabel:tip];
  [s setAccessibilityValue:tip];
  return s;
}

// The card above the version, made again whenever the sidebar changes and when Settings saves or
// removes the contact; none when no one is set. In the rail of icons, and in a window too short for
// the card under the pages, the small sign instead: over the version, or at its right.
- (void)placeContact {
  [self.contactView removeFromSuperview];
  self.contactView = nil;
  if (!self.contactInfo || !self.railView || !self.railVersion) return;
  CGFloat list = 0, foot = self.railVersion.frame.origin.y;
  for (NSString *k in self.navButtons) list = MAX(list, NSMaxY([self.navButtons[k] frame]));
  QCard *v = nil;
  if (kQRailW >= kQRailWide) {
    v = [self contactCardView];
    CGFloat gap = MIN(24, foot - list - 12 - v.frame.size.height);
    if (gap >= 10) [v setFrameOrigin:NSMakePoint(16, foot - gap - v.frame.size.height)];
    else v = nil;
  }
  if (!v) {
    v = [self contactSignView];
    if (kQRailW < kQRailWide) [v setFrameOrigin:NSMakePoint(floor((kQRailW - 44) / 2), foot - 12 - 44)];
    else [v setFrameOrigin:NSMakePoint(kQRailW - 16 - 44, floor(NSMidY(self.railVersion.frame)) - 22)];
  }
  v.autoresizingMask = NSViewMinYMargin;
  [self.railView addSubview:v];
  self.contactView = v;
  [self contactBesideBusy];
}

// While a check or the updates run, their words under the pages come first: the card waits when it
// would be over them.
- (void)contactBesideBusy {
  BOOL words = !self.railBusy.hidden && self.railBusy.stringValue.length > 0;
  self.contactView.hidden = words && NSIntersectsRect(self.contactView.frame, self.railBusy.frame);
}

// ------------------------------------------------------------------ Settings > Who to ask for help
// The card at Y (its boxes show who is set; drawn again on the same page, what was typed); returns its bottom.
- (CGFloat)buildContactSettings:(CGFloat)y {
  if (self.entering) { self.contactNote = nil; self.contactNameBox = nil; }
  NSString *name = self.contactNameBox ? self.contactNameBox.stringValue : self.contactInfo[@"name"];
  NSString *email = self.contactNameBox ? self.contactEmailBox.stringValue : self.contactInfo[@"email"];
  QCard *c = [self settingsCard:@"Who to ask for help" text:@"Add someone you trust to help with this Mac. Their name and email address then show at the bottom of the sidebar." y:y right:0];
  CGFloat fy = c.frame.size.height - 6, fw = floor((QW - 56 - 20) / 2), x2 = 28 + fw + 20;
  QLine(c, @"Name", QF(14, YES), QC(kQText2), 28, fy, fw, NSTextAlignmentLeft);
  QLine(c, @"Email address", QF(14, YES), QC(kQText2), x2, fy, fw, NSTextAlignmentLeft);
  self.contactNameBox = Box(c, name, @"Name", 60, 28, fy + 24, fw, self, @selector(contactSave:));
  self.contactEmailBox = Box(c, email, @"Email address", 300, x2, fy + 24, fw, self, @selector(contactSave:));
  CGFloat by = fy + 24 + 44 + 18;
  QButton *s = QBtn(c, @"Save", 0, self, @selector(contactSave:), 28, by);
  if (self.contactInfo) QBtn(c, @"Remove", 1, self, @selector(contactRemove:), NSMaxX(s.frame) + 12, by);
  CGFloat ny = by + kQBtnH + 12;
  if (self.contactNote.length) ny = NSMaxY(QText(c, self.contactNote, QF(14, NO), QC(self.contactNoteColor), 28, ny, QW - 56).frame) + 10;
  NSTextField *k = QText(c, @"Kept only on this Mac. It is never added to the installer or to a saved report.", QF(13, NO), QC(kQText4), 28, ny, QW - 56);
  c.frame = NSMakeRect(0, y, QW, NSMaxY(k.frame) + 24);
  return NSMaxY(c.frame);
}

// The page drawn again with a note under the buttons (VoiceOver says it).
- (void)contactSay:(NSString *)t color:(unsigned)color {
  self.contactNote = t;
  self.contactNoteColor = color;
  if (![self.curPage isEqualToString:@"settings"]) return;
  [self rebuild];
  NSAccessibilityPostNotificationWithUserInfo(self.win, NSAccessibilityAnnouncementRequestedNotification,
    @{NSAccessibilityAnnouncementKey: t, NSAccessibilityPriorityKey: @(NSAccessibilityPriorityHigh)});
}

// When something is missing or wrong, the box to change gets the cursor.
- (void)contactSave:(id)s {
  NSString *name = self.contactNameBox.stringValue, *r = [self saveContact:name email:self.contactEmailBox.stringValue];
  if ([r isEqualToString:@"missing"]) {
    [self contactSay:@"Enter both a name and an email address." color:0x93370D];
    [self.win makeFirstResponder:QContactName(name) ? self.contactEmailBox : self.contactNameBox];
  } else if ([r isEqualToString:@"email"]) {
    [self contactSay:@"That does not look like an email address. It should look like name@example.com." color:0x93370D];
    [self.win makeFirstResponder:self.contactEmailBox];
  } else if ([r isEqualToString:@"saved"]) {
    [self contactChanged];
    [self contactSay:@"Saved. It now shows in the sidebar." color:0x067647];
  } else [self contactSay:@"It could not be saved. Please try again." color:kQProblem];
}

- (void)contactRemove:(id)s {
  if (![self removeContact]) { [self contactSay:@"It could not be removed. Please try again." color:kQProblem]; return; }
  [self contactChanged];
  [self contactSay:@"Removed. The sidebar no longer shows anyone to ask." color:0x067647];
}

// The file changed: the sidebar shows it at once, and the boxes what is in it.
- (void)contactChanged {
  self.contactInfo = [self readContact];
  self.contactNameBox = nil;
  self.contactEmailBox = nil;
  [self placeContact];
}

// ------------------------------------------------------------------ test control (runControl, QacMain.m)
//   savecontact NAME|EMAIL  (types them into Settings' boxes and presses Save)    removecontact
- (BOOL)contactTest:(NSString *)s {
  BOOL here = [self.curPage isEqualToString:@"settings"] && self.contactNameBox;
  if ([s hasPrefix:@"savecontact "]) {
    NSArray *p = [[s substringFromIndex:12] componentsSeparatedByString:@"|"];
    if (here && p.count == 2) {
      self.contactNameBox.stringValue = p[0];
      self.contactEmailBox.stringValue = p[1];
      [self contactSave:nil];
    }
    return YES;
  }
  if ([s isEqualToString:@"removecontact"]) { if (here && self.contactInfo) [self contactRemove:nil]; return YES; }
  return NO;
}

- (NSString *)contactState {
  QCard *v = self.contactView;
  NSMutableArray *words = [NSMutableArray array];
  for (NSView *x in v.subviews) if ([x isKindOfClass:[NSTextField class]]) [words addObject:[[(NSTextField *)x stringValue] stringByReplacingOccurrencesOfString:@"\n" withString:@"/"]];
  NSMutableString *o = [NSMutableString stringWithFormat:@"contact=%@ hidden=%d frame=%@ words=%@ tip=%@\n",
    !v ? @"none" : v.toolTip.length ? @"sign" : @"card", v.hidden, v ? NSStringFromRect(v.frame) : @"-", [words componentsJoinedByString:@" | "], v.toolTip ?: @"-"];
  if ([self.curPage isEqualToString:@"settings"])
    [o appendFormat:@"contactboxes=%@ | %@ focus=%@\ncontactnote=%@\n", self.contactNameBox.stringValue, self.contactEmailBox.stringValue,
      self.contactNameBox.currentEditor ? @"name" : self.contactEmailBox.currentEditor ? @"email" : @"-", self.contactNote ?: @""];
  return o;
}

@end
