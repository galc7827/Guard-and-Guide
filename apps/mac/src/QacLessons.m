// Guard & Guide for Mac: the "Scam safety" lessons (apps/shared/LESSONS.md), in the QAC look (docs/DESIGN.md).
// A short course on the scams AI makes more convincing: a list of lessons, a player that shows one
// step at a time, and a finish screen. The words are never in this file: they are read, when the
// page opens, from qac/shared/lessons.json inside the app (Contents/Resources), and each "mac"
// object in it replaces the keys beside it. The pictures (a phone, a call, a computer window) are
// drawn here from the file, with no image files. Nothing here opens a web page or sends anything:
// the only thing saved is which lessons are finished, in lessons-progress.json in the data folder.
#import "Qac.h"
#import <objc/runtime.h>

#define kLsProgress @"lessons-progress.json"
#define kLsWords @"qac/shared/lessons.json"
#define kLsWide 780.0     // a page this wide puts the picture beside the words (the column is QW)
#define kLsPicW 360.0     // the picture's room
#define kLsPad 28.0       // inside a card

static BOOL gNotSaved;           // the lesson just finished could not be saved
// Every view is made again at each step, so the builders say where to go on: the button that gets
// the keyboard, and what VoiceOver reads (the new title, or what the answer means).
static __weak NSView *gKeys, *gSay;

// ------------------------------------------------------------------ small readers of the file
static NSString *S(id v) { return [v isKindOfClass:[NSString class]] ? v : @""; }
static NSArray *A(id v) { return [v isKindOfClass:[NSArray class]] ? v : @[]; }
static NSDictionary *D(id v) { return [v isKindOfClass:[NSDictionary class]] ? v : @{}; }
static NSInteger N(id v, NSInteger d) { return [v isKindOfClass:[NSNumber class]] ? [v integerValue] : d; }

// The Mac's own words: every "mac" object, at any depth, is taken out and its keys replace the
// keys beside it.
static id MacWords(id v) {
  if ([v isKindOfClass:[NSArray class]]) {
    NSMutableArray *o = [NSMutableArray array];
    for (id x in v) [o addObject:MacWords(x)];
    return o;
  }
  if ([v isKindOfClass:[NSDictionary class]]) {
    NSMutableDictionary *o = [NSMutableDictionary dictionary];
    for (id k in v) if (![k isEqual:@"mac"]) o[k] = MacWords(v[k]);
    NSDictionary *mac = D(v[@"mac"]);
    for (id k in mac) o[k] = MacWords(mac[k]);
    return o;
  }
  return v;
}

static NSString *IconName(NSString *n) {
  NSDictionary *m = @{@"phone": @"phoneCall", @"key": @"keyLoop"};
  return m[n] ?: (n.length ? n : @"shieldCheck");
}

// ------------------------------------------------------------------ the pieces
// A row of segments: the lessons done, or the steps so far.
@interface QSeg : NSView
@property (strong) NSArray *on;
@end
@implementation QSeg
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r {
  NSInteger n = (NSInteger)_on.count;
  if (n < 1) return;
  CGFloat g = 4, h = self.bounds.size.height, w = (self.bounds.size.width - g * (n - 1)) / n;
  for (NSInteger i = 0; i < n; i++) {
    CGFloat x0 = round(i * (w + g)), x1 = round(i * (w + g) + w);
    [([_on[i] boolValue] ? QC(kQGreen) : QC(0xE4E7EC)) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x0, 0, x1 - x0, h) xRadius:h / 2 yRadius:h / 2] fill];
  }
}
@end

// The amber number beside something in a picture, or beside its explanation.
@interface QMarker : NSView
@property NSInteger number;
@property BOOL ring;   // a white ring round it (on a picture)
@end
@implementation QMarker
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r {
  NSRect b = self.bounds;
  if (_ring) {
    [[NSColor whiteColor] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:b] fill];
    b = NSInsetRect(b, 2, 2);
  }
  [QC(kQAttention) setFill];
  [[NSBezierPath bezierPathWithOvalInRect:b] fill];
  NSString *t = [NSString stringWithFormat:@"%ld", (long)_number];
  NSDictionary *at = @{NSFontAttributeName: QF(12, YES), NSForegroundColorAttributeName: [NSColor whiteColor]};
  NSSize ts = [t sizeWithAttributes:at];
  [t drawAtPoint:NSMakePoint(NSMidX(b) - ts.width / 2, NSMidY(b) - ts.height / 2) withAttributes:at];
}
@end

// A voice wave: bars that rise and fall gently while it is shown (still when the Mac is set to
// reduce motion). Its timer stops as soon as it leaves the window.
@interface QWave : NSView
@property (strong) NSColor *color;
@end
@implementation QWave {
  NSTimer *_tm;
}
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)viewDidMoveToWindow {
  [super viewDidMoveToWindow];
  [_tm invalidate];
  _tm = nil;
  if (!self.window || !QMotion()) return;
  __weak QWave *me = self;
  _tm = [NSTimer timerWithTimeInterval:1.0 / 24 repeats:YES block:^(NSTimer *t) {
    QWave *x = me;
    if (!x || !x.window) { [t invalidate]; return; }
    [x setNeedsDisplay:YES];
  }];
  [[NSRunLoop currentRunLoop] addTimer:_tm forMode:NSRunLoopCommonModes];
}
- (void)stop { [_tm invalidate]; _tm = nil; }
- (void)drawRect:(NSRect)r {
  NSInteger n = 24;
  CGFloat bw = 4, gap = (self.bounds.size.width - n * bw) / (n - 1), h = self.bounds.size.height;
  double t = _tm ? CACurrentMediaTime() : 0;
  [(_color ?: QC(kQGreen)) setFill];
  for (NSInteger i = 0; i < n; i++) {
    double base = 0.28 + 0.72 * fabs(sin(i * 1.7 + 0.4) * cos(i * 0.55));
    double k = _tm ? 0.72 + 0.28 * sin(t * 3.4 + i * 0.8) : 1;
    CGFloat bh = MAX(5, round(h * base * k));
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(round(i * (bw + gap)), round((h - bh) / 2), bw, bh) xRadius:2 yRadius:2] fill];
  }
}
@end

// A button of the lessons that Tab reaches and Space or Return press, with a ring when it has
// the keyboard. Mode 1: a link with a chevron (back to the list). Mode 2: an answer to a question.
@interface QLsButton : QButton
@property NSInteger mode;      // 0 as a button, 1 link, 2 answer
@property NSInteger result;    // answer: 0 none, 1 right, 2 wrong, 3 not chosen
@end
@implementation QLsButton {
  BOOL _hov, _keys;
}
- (BOOL)acceptsFirstResponder { return self.isEnabled; }
- (BOOL)becomeFirstResponder {
  BOOL ok = [super becomeFirstResponder];
  if (ok) {
    NSEventType t = NSApp.currentEvent.type;
    _keys = !(t == NSEventTypeLeftMouseDown || t == NSEventTypeLeftMouseUp);
    [self setNeedsDisplay:YES];
  }
  return ok;
}
- (BOOL)resignFirstResponder { _keys = NO; [self setNeedsDisplay:YES]; return [super resignFirstResponder]; }
- (void)keyDown:(NSEvent *)e {
  NSString *c = e.charactersIgnoringModifiers;
  if ([c isEqualToString:@" "] || [c isEqualToString:@"\r"] || [c isEqualToString:@"\x03"]) { if (self.isEnabled) [self performClick:nil]; }
  else [super keyDown:e];
}
- (void)mouseEntered:(NSEvent *)e { _hov = YES; [super mouseEntered:e]; }
- (void)mouseExited:(NSEvent *)e { _hov = NO; [super mouseExited:e]; }
- (void)drawRect:(NSRect)r {
  NSRect b = self.bounds;
  CGFloat rad = 10;
  if (_mode == 1) {
    NSColor *c = _hov ? QC(kQDeep) : QC(kQGreen);
    QStrokeIcon(@"back", NSMakeRect(0, (b.size.height - 20) / 2, 20, 20), c, 2);
    NSDictionary *at = @{NSFontAttributeName: QF(15, YES), NSForegroundColorAttributeName: c, NSUnderlineStyleAttributeName: @(_hov ? NSUnderlineStyleSingle : 0)};
    NSSize ts = [self.title sizeWithAttributes:at];
    [self.title drawAtPoint:NSMakePoint(24, (b.size.height - ts.height) / 2) withAttributes:at];
  } else if (_mode == 2) {
    BOOL on = self.isEnabled;
    NSColor *fill = [NSColor whiteColor], *stroke = QC(0xD0D5DD);
    CGFloat lw = 1;
    if (_result == 1) { fill = QC(0xECFDF3); stroke = QC(kQGood); lw = 2; }
    else if (_result == 2) { fill = QC(0xFEE4E2); stroke = QC(kQProblem); lw = 2; }
    else if (_result == 3) { fill = QC(kQSoft); stroke = QC(kQLine); }
    else if (self.isHighlighted) { fill = QC(0xEAECF0); }
    else if (_hov && on) { fill = QC(kQPaper); stroke = QC(0x98A2B3); }
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, lw / 2, lw / 2) xRadius:rad yRadius:rad];
    [fill setFill];
    [p fill];
    p.lineWidth = lw;
    [stroke setStroke];
    [p stroke];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 3;
    NSColor *tc = _result == 3 ? QC(kQFaint) : QC(kQInk);
    NSDictionary *at = @{NSFontAttributeName: QF(16, YES), NSForegroundColorAttributeName: tc, NSParagraphStyleAttributeName: ps};
    CGFloat tw = b.size.width - 18 - 58;
    NSRect tr = [self.title boundingRectWithSize:NSMakeSize(tw, 1000) options:NSStringDrawingUsesLineFragmentOrigin attributes:at];
    [self.title drawWithRect:NSMakeRect(18, floor((b.size.height - ceil(tr.size.height)) / 2), tw, ceil(tr.size.height)) options:NSStringDrawingUsesLineFragmentOrigin attributes:at];
  } else {
    [super drawRect:r];
  }
  if (_keys) {
    NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 1, 1) xRadius:rad yRadius:rad];
    ring.lineWidth = 2;
    [QC(kQGreen) setStroke];
    [ring stroke];
    if (_mode == 0 && self.style == 0) {
      NSBezierPath *in = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 3.5, 3.5) xRadius:7 yRadius:7];
      in.lineWidth = 1.5;
      [[NSColor whiteColor] setStroke];
      [in stroke];
    }
  }
}
@end

// A whole card that is a button (a lesson in the list): a hand, a green border under the pointer
// or the keyboard, Space or Return open it.
@interface QLessonCard : QCard
@property (weak) id target;
@property SEL action;
@property NSInteger rowTag;
@end
@implementation QLessonCard {
  BOOL _hov, _keys;
  NSTrackingArea *_ta;
}
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)updateTrackingAreas {
  if (_ta) [self removeTrackingArea:_ta];
  _ta = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil];
  [self addTrackingArea:_ta];
  [super updateTrackingAreas];
}
- (void)mouseEntered:(NSEvent *)e { _hov = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)e { _hov = NO; [self setNeedsDisplay:YES]; }
- (BOOL)becomeFirstResponder {
  NSEventType t = NSApp.currentEvent.type;
  _keys = !(t == NSEventTypeLeftMouseDown || t == NSEventTypeLeftMouseUp);
  [self setNeedsDisplay:YES];
  return YES;
}
- (BOOL)resignFirstResponder { _keys = NO; [self setNeedsDisplay:YES]; return YES; }
- (NSView *)hitTest:(NSPoint)p { return NSPointInRect([self convertPoint:p fromView:self.superview], self.bounds) ? self : nil; }
- (void)mouseDown:(NSEvent *)e {}
- (void)mouseUp:(NSEvent *)e {
  NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
  if (_action && NSPointInRect(p, self.bounds)) [NSApp sendAction:_action to:_target from:self];
}
- (void)keyDown:(NSEvent *)e {
  NSString *c = e.charactersIgnoringModifiers;
  if ([c isEqualToString:@" "] || [c isEqualToString:@"\r"] || [c isEqualToString:@"\x03"]) [NSApp sendAction:_action to:_target from:self];
  else [super keyDown:e];
}
- (BOOL)accessibilityPerformPress { return [NSApp sendAction:_action to:_target from:self]; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:[NSCursor pointingHandCursor]]; }
- (void)drawRect:(NSRect)r {
  BOOL hot = _hov || _keys;
  CGFloat lw = hot ? 2 : 1;
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, lw / 2, lw / 2) xRadius:16 yRadius:16];
  [[NSColor whiteColor] setFill];
  [p fill];
  p.lineWidth = lw;
  [(hot ? QC(kQGreen) : QC(kQLine)) setStroke];
  [p stroke];
}
@end

// The habit of a lesson as a white road sign: an ink border round the words in the sign typeface.
@interface QHabitSign : NSView
@property (copy) NSString *text;
@property NSSize plate;
@end
@implementation QHabitSign
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
+ (NSDictionary *)attrs {
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.alignment = NSTextAlignmentCenter;
  NSFont *f = QSignFont(27);
  QSignLines(ps, f);
  ps.lineSpacing = 4;
  return @{NSFontAttributeName: f, NSForegroundColorAttributeName: QC(kQInk), NSParagraphStyleAttributeName: ps};
}
- (void)drawRect:(NSRect)r {
  CGFloat m = kQSignMargin;
  NSRect pl = NSMakeRect(m, m, _plate.width, _plate.height);
  [NSGraphicsContext saveGraphicsState];
  NSShadow *sh = [[NSShadow alloc] init];
  sh.shadowColor = [QC(kQInk) colorWithAlphaComponent:0.14];
  sh.shadowBlurRadius = 12;
  sh.shadowOffset = NSMakeSize(0, -3);
  [sh set];
  [[NSColor whiteColor] setFill];
  [[NSBezierPath bezierPathWithRoundedRect:pl xRadius:14 yRadius:14] fill];
  [NSGraphicsContext restoreGraphicsState];
  NSRect in = NSInsetRect(pl, 6 + 1, 6 + 1);
  NSBezierPath *bp = [NSBezierPath bezierPathWithRoundedRect:in xRadius:9 yRadius:9];
  bp.lineWidth = 2;
  [QC(kQInk) setStroke];
  [bp stroke];
  NSDictionary *at = [QHabitSign attrs];
  CGFloat tw = in.size.width - 56;
  NSRect tr = [_text boundingRectWithSize:NSMakeSize(tw, 2000) options:NSStringDrawingUsesLineFragmentOrigin attributes:at];
  [_text drawWithRect:NSMakeRect(in.origin.x + 28, floor(NSMidY(in) - ceil(tr.size.height) / 2), tw, ceil(tr.size.height)) options:NSStringDrawingUsesLineFragmentOrigin attributes:at];
}
@end

// ------------------------------------------------------------------ the pictures
// A realistic but plain mock of a phone, a call or a computer window: greys, one accent (blue),
// the red of a fake alarm, and the amber numbers. Never a real brand, and nothing in it can be
// clicked or followed.
static NSDictionary *SAttrs(NSFont *f, NSColor *c, NSTextAlignment a) {
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.alignment = a;
  ps.lineSpacing = round(f.pointSize * 0.2);
  return @{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps};
}
static CGFloat TextH(NSString *s, NSFont *f, CGFloat w) {
  if (!s.length) return 0;
  NSRect r = [s boundingRectWithSize:NSMakeSize(MAX(10, w), 5000) options:NSStringDrawingUsesLineFragmentOrigin attributes:SAttrs(f, [NSColor blackColor], NSTextAlignmentLeft)];
  return ceil(r.size.height) + 1;
}
static CGFloat TextW(NSString *s, NSFont *f, CGFloat w) {
  NSRect r = [s boundingRectWithSize:NSMakeSize(MAX(10, w), 5000) options:NSStringDrawingUsesLineFragmentOrigin attributes:SAttrs(f, [NSColor blackColor], NSTextAlignmentLeft)];
  return ceil(r.size.width) + 1;
}
static void DrawText(NSString *s, NSFont *f, NSColor *c, NSTextAlignment a, NSRect r) {
  [s drawWithRect:r options:NSStringDrawingUsesLineFragmentOrigin attributes:SAttrs(f, c, a)];
}
static NSBezierPath *RR(NSRect r, CGFloat rad) { return [NSBezierPath bezierPathWithRoundedRect:r xRadius:rad yRadius:rad]; }

#define kBlue 0x1D5FB4
#define kBubble 0xEAECF0

// One thing in a picture: what it is (kind), its words, and the frame it is in (0 phone, 1 call,
// 2 window; the call is dark).
@interface QSceneBlock : NSView
@property (copy) NSString *kind, *text;
@property (strong) NSArray *names;      // a row of video tiles
@property NSInteger fk;
@end

static NSFont *BodyFont(NSInteger fk) { return QF(fk == 1 ? 15 : 14.5, NO); }

static CGFloat BlockHeight(NSString *kind, NSString *text, NSArray *names, NSInteger fk, CGFloat w) {
  if ([kind isEqualToString:@"from"]) return MAX(20, TextH(text, QF(14, NO), w - 46));
  if ([kind isEqualToString:@"subject"]) return TextH(text, QF(16, YES), w);
  if ([kind isEqualToString:@"time"]) return 16;
  if ([kind isEqualToString:@"text"]) return TextH(text, BodyFont(fk), w);
  if ([kind isEqualToString:@"link"]) return TextH(text, QF(14.5, NO), w);
  if ([kind isEqualToString:@"in"] || [kind isEqualToString:@"out"]) {
    CGFloat mw = floor(w * 0.86);
    return TextH(text, QF(14.5, NO), mw - 26) + 20;
  }
  if ([kind isEqualToString:@"button"]) return 42;
  if ([kind isEqualToString:@"alert"]) return TextH(text, QF(14, YES), w - 24 - 30) + 26;
  if ([kind isEqualToString:@"steps"]) {
    CGFloat h = 26;
    NSArray *ls = [text componentsSeparatedByString:@"|"];
    for (NSUInteger i = 0; i < ls.count; i++) h += MAX(24, TextH(ls[i], QF(14, NO), w - 26 - 36)) + (i ? 8 : 0);
    return h;
  }
  if ([kind isEqualToString:@"wave"]) return 48;
  if ([kind isEqualToString:@"code"]) return 70;
  if ([kind isEqualToString:@"faces"]) {
    NSInteger n = (NSInteger)names.count;
    if (n <= 1) return round(w * 0.56);
    CGFloat tw = (w - 8 * (n - 1)) / n;
    return round(tw * 1.02);
  }
  return TextH(text, BodyFont(fk), w);
}

// A head and shoulders in a tile.
static void DrawPerson(NSRect t, NSColor *c, NSColor *bg) {
  [NSGraphicsContext saveGraphicsState];
  [RR(t, 8) addClip];
  [c setFill];
  CGFloat hr = t.size.height * 0.17, cx = NSMidX(t), cy = t.origin.y + t.size.height * 0.40;
  [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx - hr, cy - hr, hr * 2, hr * 2)] fill];
  [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx - t.size.height * 0.34, t.origin.y + t.size.height * 0.64, t.size.height * 0.68, t.size.height * 0.9)] fill];
  (void)bg;
  [NSGraphicsContext restoreGraphicsState];
}

@implementation QSceneBlock
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)rect {
  NSRect b = self.bounds;
  CGFloat w = b.size.width;
  BOOL dark = _fk == 1, center = _fk != 2;
  NSColor *ink = dark ? [NSColor whiteColor] : QC(kQInk);
  NSString *k = _kind, *t = _text ?: @"";
  if ([k isEqualToString:@"from"]) {
    DrawText(@"From", QF(12, NO), QC(kQFaint), NSTextAlignmentLeft, NSMakeRect(0, 2, 44, 16));
    DrawText(t, QF(14, NO), ink, NSTextAlignmentLeft, NSMakeRect(46, 0, w - 46, b.size.height));
  } else if ([k isEqualToString:@"subject"]) {
    DrawText(t, QF(16, YES), ink, NSTextAlignmentLeft, b);
  } else if ([k isEqualToString:@"time"]) {
    DrawText(t, QF(12, NO), dark ? QC(0xC2C8D0) : QC(kQFaint), center ? NSTextAlignmentCenter : NSTextAlignmentLeft, NSMakeRect(0, 0, w, 16));
  } else if ([k isEqualToString:@"text"]) {
    DrawText(t, BodyFont(_fk), dark ? QC(0xF2F4F7) : QC(kQText2), dark ? NSTextAlignmentCenter : NSTextAlignmentLeft, b);
  } else if ([k isEqualToString:@"link"]) {
    NSMutableDictionary *at = [SAttrs(QF(14.5, NO), QC(kBlue), NSTextAlignmentLeft) mutableCopy];
    at[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
    [t drawWithRect:b options:NSStringDrawingUsesLineFragmentOrigin attributes:at];
  } else if ([k isEqualToString:@"in"] || [k isEqualToString:@"out"]) {
    BOOL out = [k isEqualToString:@"out"];
    CGFloat mw = floor(w * 0.86), tw = MIN(mw - 26, TextW(t, QF(14.5, NO), mw - 26)), bw = tw + 26;
    NSRect br = NSMakeRect(out ? w - bw : 0, 0, bw, b.size.height);
    [(out ? QC(kQGreen) : QC(kBubble)) setFill];
    [RR(br, 17) fill];
    DrawText(t, QF(14.5, NO), out ? [NSColor whiteColor] : QC(kQInk), NSTextAlignmentLeft, NSMakeRect(br.origin.x + 13, 10, tw + 1, b.size.height - 14));
  } else if ([k isEqualToString:@"button"]) {
    CGFloat bw = MIN(w, TextW(t, QF(15, YES), w) + 56);
    NSRect br = NSMakeRect(center ? floor((w - bw) / 2) : 0, 0, bw, 42);
    [QC(kBlue) setFill];
    [RR(br, 10) fill];
    DrawText(t, QF(15, YES), [NSColor whiteColor], NSTextAlignmentCenter, NSMakeRect(br.origin.x, 11, bw, 20));
  } else if ([k isEqualToString:@"alert"]) {
    [QC(kQProblem) setFill];
    [RR(b, 8) fill];
    QStrokeIcon(@"warning", NSMakeRect(12, 11, 20, 20), [NSColor whiteColor], 2);
    DrawText(t, QF(14, YES), [NSColor whiteColor], NSTextAlignmentLeft, NSMakeRect(42, 13, w - 42 - 12, b.size.height - 14));
  } else if ([k isEqualToString:@"steps"]) {
    [QC(kQPaper) setFill];
    [RR(NSInsetRect(b, 0.5, 0.5), 10) fill];
    [QC(kQLine) setStroke];
    NSBezierPath *bp = RR(NSInsetRect(b, 0.5, 0.5), 10);
    bp.lineWidth = 1;
    [bp stroke];
    CGFloat y = 13;
    NSArray *ls = [t componentsSeparatedByString:@"|"];
    for (NSUInteger i = 0; i < ls.count; i++) {
      CGFloat h = MAX(24, TextH(ls[i], QF(14, NO), w - 26 - 36));
      [QC(kQText3) setFill];
      [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(13, y, 24, 24)] fill];
      NSString *n = [NSString stringWithFormat:@"%lu", (unsigned long)(i + 1)];
      NSDictionary *na = @{NSFontAttributeName: QF(12, YES), NSForegroundColorAttributeName: [NSColor whiteColor]};
      NSSize ns = [n sizeWithAttributes:na];
      [n drawAtPoint:NSMakePoint(13 + 12 - ns.width / 2, y + 12 - ns.height / 2) withAttributes:na];
      DrawText(ls[i], QF(14, NO), QC(kQInk), NSTextAlignmentLeft, NSMakeRect(46, y + 3, w - 46 - 13, h));
      y += h + 8;
    }
  } else if ([k isEqualToString:@"code"]) {
    [(dark ? QC(0x344054) : QC(kQPaper)) setFill];
    [RR(b, 10) fill];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSFont *f = QSignFont(38);
    QSignLines(ps, f);
    NSDictionary *at = @{NSFontAttributeName: f, NSForegroundColorAttributeName: ink, NSParagraphStyleAttributeName: ps, NSKernAttributeName: @6};
    [t drawWithRect:NSMakeRect(0, floor((b.size.height - ceil(f.pointSize * 1.17)) / 2), w, ceil(f.pointSize * 1.17)) options:NSStringDrawingUsesLineFragmentOrigin attributes:at];
  } else if ([k isEqualToString:@"faces"]) {
    NSInteger n = MAX(1, (NSInteger)_names.count);
    CGFloat tw = (w - 8 * (n - 1)) / n;
    for (NSInteger i = 0; i < n; i++) {
      NSRect tile = NSMakeRect(round(i * (tw + 8)), 0, round(tw), b.size.height);
      [QC(0x1D2939) setFill];
      [RR(tile, 8) fill];
      DrawPerson(tile, QC(0x667085), QC(0x1D2939));
      NSString *name = _names.count ? S(_names[i]) : @"";
      NSFont *nf = QF(n > 2 ? 11 : 12, YES);
      CGFloat nw = tile.size.width - 16, nh = MIN(TextH(name, nf, nw - 12), 48);
      NSRect chip = NSMakeRect(tile.origin.x + 8, NSMaxY(tile) - 8 - nh - 8, MIN(nw, TextW(name, nf, nw - 12) + 12), nh + 8);
      [[NSColor colorWithWhite:0 alpha:0.55] setFill];
      [RR(chip, 6) fill];
      DrawText(name, nf, [NSColor whiteColor], NSTextAlignmentLeft, NSMakeRect(chip.origin.x + 6, chip.origin.y + 4, chip.size.width - 8, nh));
    }
  }
}
@end

// The frame: a phone, a call (a phone with a dark screen) or a window, drawn behind the things in it.
@interface QSceneBack : NSView
@property NSInteger fk;
@property NSRect box;                 // the phone's or the window's outer edge
@property (copy) NSString *title, *subtitle, *address;
@end
@implementation QSceneBack
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
static NSString *Initials(NSString *t) {
  NSMutableString *o = [NSMutableString string];
  for (NSString *w in [t componentsSeparatedByString:@" "]) {
    if (!w.length) continue;
    unichar c = [w characterAtIndex:0];
    if (![[NSCharacterSet letterCharacterSet] characterIsMember:c]) return @"";
    [o appendString:[[w substringToIndex:1] uppercaseString]];
    if (o.length >= 2) break;
  }
  return [t.lowercaseString hasPrefix:@"unknown"] ? @"" : o;
}
- (void)drawRect:(NSRect)r {
  NSRect bx = _box;
  [NSGraphicsContext saveGraphicsState];
  NSShadow *sh = [[NSShadow alloc] init];
  sh.shadowColor = [QC(kQInk) colorWithAlphaComponent:_fk == 2 ? 0.14 : 0.22];
  sh.shadowBlurRadius = _fk == 2 ? 16 : 20;
  sh.shadowOffset = NSMakeSize(0, -6);
  [sh set];
  [(_fk == 2 ? [NSColor whiteColor] : QC(0x1D2939)) setFill];
  [RR(bx, _fk == 2 ? 12 : 36) fill];
  [NSGraphicsContext restoreGraphicsState];
  if (_fk == 2) {
    NSBezierPath *edge = RR(NSInsetRect(bx, 0.5, 0.5), 12);
    [NSGraphicsContext saveGraphicsState];
    [edge addClip];
    [QC(0xF2F4F7) setFill];
    NSRectFill(NSMakeRect(bx.origin.x, bx.origin.y, bx.size.width, 38));
    [QC(0xD0D5DD) setFill];
    NSRectFill(NSMakeRect(bx.origin.x, bx.origin.y + 38, bx.size.width, 1));
    for (int i = 0; i < 3; i++) {
      [QC(0xC2C8D0) setFill];
      [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(bx.origin.x + 15 + i * 17, bx.origin.y + 14, 10, 10)] fill];
    }
    DrawText(_title ?: @"", QF(13, YES), QC(kQText2), NSTextAlignmentCenter, NSMakeRect(bx.origin.x + 70, bx.origin.y + 10, bx.size.width - 140, 18));
    if (_address.length) {
      [QC(kQRule) setFill];
      NSRectFill(NSMakeRect(bx.origin.x, bx.origin.y + 38 + 43, bx.size.width, 1));
      NSRect ab = NSMakeRect(bx.origin.x + 14, bx.origin.y + 38 + 8, bx.size.width - 28, 28);
      [QC(0xF2F4F7) setFill];
      [RR(ab, 14) fill];
      QStrokeIcon(@"warning", NSMakeRect(ab.origin.x + 10, ab.origin.y + 6, 16, 16), QC(kQAttention), 2.2);
      DrawText(_address, QF(13, NO), QC(kQText2), NSTextAlignmentLeft, NSMakeRect(ab.origin.x + 34, ab.origin.y + 5, ab.size.width - 44, 18));
    }
    [NSGraphicsContext restoreGraphicsState];
    [QC(0xD0D5DD) setStroke];
    edge.lineWidth = 1;
    [edge stroke];
    return;
  }
  NSRect sc = NSInsetRect(bx, 10, 10);
  [NSGraphicsContext saveGraphicsState];
  [RR(sc, 28) addClip];
  [(_fk == 1 ? QC(0x1D2939) : [NSColor whiteColor]) setFill];
  NSRectFill(sc);
  [NSGraphicsContext restoreGraphicsState];
  [QC(0x1D2939) setFill];
  [RR(NSMakeRect(NSMidX(sc) - 36, sc.origin.y + 11, 72, 20), 10) fill];
  if (_fk == 0) {
    DrawText(_title ?: @"", QF(15, YES), QC(kQInk), NSTextAlignmentCenter, NSMakeRect(sc.origin.x + 20, sc.origin.y + 42, sc.size.width - 40, 20));
    DrawText(_subtitle ?: @"", QF(12, NO), QC(kQFaint), NSTextAlignmentCenter, NSMakeRect(sc.origin.x + 20, sc.origin.y + 62, sc.size.width - 40, 16));
    [QC(kQRule) setFill];
    NSRectFill(NSMakeRect(sc.origin.x, sc.origin.y + 88, sc.size.width, 1));
    [QC(0xC2C8D0) setFill];
    [RR(NSMakeRect(NSMidX(sc) - 50, NSMaxY(sc) - 14, 100, 4), 2) fill];
  } else {
    CGFloat cx = NSMidX(sc), ay = sc.origin.y + 54;
    [QC(0x344054) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx - 38, ay, 76, 76)] fill];
    NSString *ini = Initials(_title ?: @"");
    if (ini.length) {
      NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
      ps.alignment = NSTextAlignmentCenter;
      NSFont *f = QSignFont(32);
      QSignLines(ps, f);
      [ini drawWithRect:NSMakeRect(cx - 38, ay + 38 - ceil(f.pointSize * 1.17) / 2, 76, ceil(f.pointSize * 1.17)) options:NSStringDrawingUsesLineFragmentOrigin
        attributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: [NSColor whiteColor], NSParagraphStyleAttributeName: ps}];
    } else {
      NSRect av = NSMakeRect(cx - 38, ay, 76, 76);
      DrawPerson(av, QC(0x98A2B3), QC(0x344054));
    }
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    [_title ?: @"" drawWithRect:NSMakeRect(sc.origin.x + 16, ay + 90, sc.size.width - 32, 30) options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
      attributes:@{NSFontAttributeName: QF(25, YES), NSForegroundColorAttributeName: [NSColor whiteColor], NSParagraphStyleAttributeName: ps}];
    DrawText(_subtitle ?: @"", QF(14, NO), QC(0xC2C8D0), NSTextAlignmentCenter, NSMakeRect(sc.origin.x + 16, ay + 124, sc.size.width - 32, 18));
    // the two round buttons: decline (red) and accept (green), drawn only
    CGFloat by = NSMaxY(sc) - 34 - 58;
    NSRect dec = NSMakeRect(sc.origin.x + sc.size.width * 0.27 - 29, by, 58, 58), acc = NSMakeRect(sc.origin.x + sc.size.width * 0.73 - 29, by, 58, 58);
    [QC(kQProblem) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:dec] fill];
    [QC(kQGood) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:acc] fill];
    QStrokeIcon(@"phoneCall", NSMakeRect(acc.origin.x + 15, acc.origin.y + 15, 28, 28), [NSColor whiteColor], 2);
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *tr = [NSAffineTransform transform];
    [tr translateXBy:NSMidX(dec) yBy:NSMidY(dec)];
    [tr rotateByDegrees:135];
    [tr translateXBy:-NSMidX(dec) yBy:-NSMidY(dec)];
    [tr concat];
    QStrokeIcon(@"phoneCall", NSMakeRect(dec.origin.x + 15, dec.origin.y + 15, 28, 28), [NSColor whiteColor], 2);
    [NSGraphicsContext restoreGraphicsState];
  }
}
@end

// A whole picture, from the file's "scene": a band over it that says it is an example (LABEL), its
// frame, the things in it one under the other, and (when asked) the numbered markers by the things
// that have a flag.
@interface QScene : NSView
@property (strong) NSMutableDictionary *markers;   // flag number -> QMarker
- (instancetype)initWithScene:(NSDictionary *)sc label:(NSString *)label markers:(BOOL)withMarkers animate:(BOOL)anim;
@end

@implementation QScene
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithScene:(NSDictionary *)sc label:(NSString *)label markers:(BOOL)withMarkers animate:(BOOL)anim {
  self = [super initWithFrame:NSZeroRect];
  _markers = [NSMutableDictionary dictionary];
  NSString *fr = S(sc[@"frame"]);
  NSInteger fk = [fr isEqualToString:@"call"] ? 1 : [fr isEqualToString:@"window"] ? 2 : 0;
  // the things in it; video tiles in a row come together
  NSMutableArray *blocks = [NSMutableArray array];
  BOOL anyFlag = NO;
  for (id it in A(sc[@"items"])) {
    NSDictionary *d = D(it);
    NSString *kind = S(d[@"kind"]);
    if (!kind.length) continue;
    NSInteger flag = N(d[@"flag"], 0);
    if (flag > 0 && withMarkers) anyFlag = YES;
    NSMutableDictionary *last = blocks.lastObject;
    if ([kind isEqualToString:@"face"] && last && [last[@"kind"] isEqualToString:@"faces"] && flag <= 0 && [last[@"flag"] integerValue] <= 0 && [last[@"names"] count] < 3) {
      [last[@"names"] addObject:S(d[@"text"])];
      continue;
    }
    if ([kind isEqualToString:@"face"]) {
      [blocks addObject:[@{@"kind": @"faces", @"names": [NSMutableArray arrayWithObject:S(d[@"text"])], @"flag": @(flag), @"text": @""} mutableCopy]];
      continue;
    }
    [blocks addObject:[@{@"kind": kind, @"text": S(d[@"text"]), @"flag": @(flag)} mutableCopy]];
  }
  BOOL marks = withMarkers && anyFlag;
  CGFloat fx = fk == 2 ? 8 : 30, fw = fk == 2 ? 336 : 300, bx, bw, y0;   // the frame's left and width, where its things go
  QCard *band = QMakeCard(self, 8, fw, 0xFEF0C7, 0xFFFFFFFF);
  band.radius = 8;
  NSTextField *bt = QLine(band, label, QF(14, YES), QC(0x93370D), 12, 7, fw - 24, NSTextAlignmentCenter);
  band.frame = NSMakeRect(fx, 8, fw, NSMaxY(bt.frame) + 8);
  CGFloat top = NSMaxY(band.frame) + 12;   // the frame's top, inside this view
  if (fk == 2) { bx = fx + 16; bw = 304; y0 = top + 38 + ([S(sc[@"address"]) length] ? 44 : 0) + 16; }
  else if (fk == 1) { bx = fx + 10 + (marks ? 40 : 20); bw = marks ? 196 : 240; y0 = top + 10 + 212; }
  else { bx = fx + 10 + 14; bw = marks ? 222 : 252; y0 = top + 10 + 88 + 16; }
  CGFloat y = y0;
  NSMutableArray *ys = [NSMutableArray array];
  NSString *prev = nil;
  for (NSMutableDictionary *b in blocks) {
    NSString *k = b[@"kind"];
    CGFloat gap = 0;
    if (prev) {
      gap = 10;
      if (([prev isEqualToString:@"in"] || [prev isEqualToString:@"out"]) && ([k isEqualToString:@"in"] || [k isEqualToString:@"out"])) gap = 6;
      if ([prev isEqualToString:@"time"] || [prev isEqualToString:@"from"]) gap = 6;
      if ([k isEqualToString:@"time"]) gap = 6;
    }
    y += gap;
    CGFloat h = BlockHeight(k, b[@"text"], b[@"names"], fk, bw);
    b[@"h"] = @(h);
    [ys addObject:@(y)];
    y += h;
    prev = k;
  }
  // the frame's height: to fit, but never a squat phone
  CGFloat boxH;
  if (fk == 2) boxH = MAX(210, y + 18 - top);
  else if (fk == 1) boxH = MAX(520, y + 30 + 58 + 34 + 10 - top + 10);
  else boxH = MAX(380, y + 40 - top + 10);
  QSceneBack *back = [[QSceneBack alloc] initWithFrame:NSZeroRect];
  back.fk = fk;
  back.title = S(sc[@"title"]);
  back.subtitle = S(sc[@"subtitle"]);
  back.address = S(sc[@"address"]);
  back.box = NSMakeRect(fx, top, fw, boxH);
  CGFloat total = top + boxH + 26;
  self.frame = NSMakeRect(0, 0, kLsPicW, total);
  back.frame = self.bounds;
  [self addSubview:back];
  NSMutableArray *plain = [NSMutableArray array];
  for (NSUInteger i = 0; i < blocks.count; i++) {
    NSMutableDictionary *b = blocks[i];
    NSString *k = b[@"kind"];
    CGFloat by = [ys[i] doubleValue], bh = [b[@"h"] doubleValue];
    NSView *v;
    if ([k isEqualToString:@"wave"]) {
      QWave *wv = [[QWave alloc] initWithFrame:NSMakeRect(bx + (bw - MIN(bw, 190)) / 2, by + 6, MIN(bw, 190), bh - 12)];
      wv.color = fk == 1 ? QC(0x5FD3C4) : QC(kQGreen);
      v = wv;
    } else {
      QSceneBlock *sb = [[QSceneBlock alloc] initWithFrame:NSMakeRect(bx, by, bw, bh)];
      sb.kind = k;
      sb.text = b[@"text"];
      sb.names = b[@"names"];
      sb.fk = fk;
      v = sb;
    }
    [self addSubview:v];
    [plain addObject:S(b[@"text"]).length ? S(b[@"text"]) : [A(b[@"names"]) componentsJoinedByString:@", "]];
    if (anim) QEnter(v, 0.1 + 0.04 * i);
    NSInteger flag = [b[@"flag"] integerValue];
    if (withMarkers && flag > 0) {
      CGFloat mid = by + MIN(bh / 2, 15);
      QMarker *m = [[QMarker alloc] initWithFrame:fk == 2 ? NSMakeRect(fx + fw - 13, mid - 13, 26, 26) : NSMakeRect(fx + fw - 10 - 14 - 22 - 2, mid - 13, 26, 26)];
      m.number = flag;
      m.ring = YES;
      [self addSubview:m];
      _markers[@(flag)] = m;
    }
  }
  // what a screen reader says: that it is an example, then the words of the picture, plainly
  NSMutableArray *words = [NSMutableArray array];
  for (NSString *w in plain) if (w.length) [words addObject:[w stringByReplacingOccurrencesOfString:@"|" withString:@". "]];
  for (NSString *k in @[@"address", @"subtitle", @"title"]) if (S(sc[k]).length) [words insertObject:S(sc[k]) atIndex:0];
  NSString *what = [label.lowercaseString stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"."]];
  [self setAccessibilityElement:YES];
  [self setAccessibilityRole:NSAccessibilityImageRole];
  [self setAccessibilityLabel:[NSString stringWithFormat:@"Picture, %@: %@", [what stringByReplacingOccurrencesOfString:@". " withString:@", "], [words componentsJoinedByString:@" "]]];
  [self setAccessibilityChildren:@[]];
  return self;
}
@end

// ------------------------------------------------------------------ the lessons
@implementation QApp (Lessons)

// The words, read once from the app (its Contents/Resources): the Mac's own words applied, and
// only what can be shown kept (a lesson with an id, a title and steps of a known kind).
- (NSDictionary *)lsBook {
  if (self.lsData) return self.lsData;
  id raw = QParseJSON(QReadFile([self.resDir stringByAppendingPathComponent:kLsWords]));
  NSDictionary *d = [raw isKindOfClass:[NSDictionary class]] ? MacWords(raw) : @{};
  NSMutableArray *lessons = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];
  NSSet *kinds = [NSSet setWithObjects:@"learn", @"spot", @"quiz", @"act", nil];
  for (id l in A(d[@"lessons"])) {
    NSDictionary *ld = D(l);
    NSString *lid = S(ld[@"id"]);
    if (!lid.length || !S(ld[@"title"]).length || [seen containsObject:lid]) continue;
    NSMutableArray *steps = [NSMutableArray array];
    for (id s in A(ld[@"steps"])) {
      NSDictionary *sd = D(s);
      NSString *k = S(sd[@"kind"]);
      if (![kinds containsObject:k]) continue;
      if ([k isEqualToString:@"quiz"] && A(sd[@"choices"]).count < 2) continue;
      [steps addObject:sd];
    }
    if (!steps.count) continue;
    [seen addObject:lid];
    NSMutableDictionary *o = [ld mutableCopy];
    o[@"steps"] = steps;
    [lessons addObject:o];
  }
  NSMutableDictionary *o = [d mutableCopy];
  o[@"lessons"] = lessons;
  self.lsData = o;
  return o;
}
- (NSArray *)lsLessons { return [self lsBook][@"lessons"]; }

// ---- what is done (lessons-progress.json: only ids that are in the file of words, written whole)
- (NSString *)lsProgressPath { return [self.dataDir stringByAppendingPathComponent:kLsProgress]; }

- (NSMutableArray *)lsDone {
  if (self.lsDoneIds) return self.lsDoneIds;
  NSMutableArray *done = [NSMutableArray array];
  id d = QParseJSON(QReadFile([self lsProgressPath]));
  if ([d isKindOfClass:[NSDictionary class]]) {
    NSArray *saved = A(d[@"done"]);
    for (NSDictionary *l in [self lsLessons]) if ([saved containsObject:l[@"id"]]) [done addObject:l[@"id"]];
  }
  self.lsDoneIds = done;
  return done;
}

- (BOOL)lsSave {
  NSMutableArray *ids = [NSMutableArray array];
  for (NSDictionary *l in [self lsLessons]) if ([[self lsDone] containsObject:l[@"id"]]) [ids addObject:l[@"id"]];
  [[NSFileManager defaultManager] createDirectoryAtPath:self.dataDir withIntermediateDirectories:YES attributes:nil error:nil];
  return QWriteFile([self lsProgressPath], [QJSON(@{@"version": @1, @"done": ids}) stringByAppendingString:@"\n"]);
}

- (NSInteger)lsIndexOf:(NSString *)lid {
  NSArray *ls = [self lsLessons];
  for (NSUInteger i = 0; i < ls.count; i++) if ([ls[i][@"id"] isEqualToString:lid ?: @""]) return (NSInteger)i;
  return -1;
}
- (NSDictionary *)lsLesson { NSInteger i = [self lsIndexOf:self.lsId]; return i < 0 ? nil : [self lsLessons][i]; }
- (NSDictionary *)lsStepDict {
  NSArray *steps = [self lsLesson][@"steps"];
  return self.lsStep >= 0 && self.lsStep < (NSInteger)steps.count ? steps[self.lsStep] : nil;
}

// ---- where the person is
- (NSString *)lessonsKey {
  if ([self.lsMode isEqualToString:@"lesson"]) return [NSString stringWithFormat:@"lessons/lesson/%@/%ld", self.lsId, (long)self.lsStep];
  if ([self.lsMode isEqualToString:@"done"]) return [NSString stringWithFormat:@"lessons/done/%@", self.lsId];
  return @"lessons/home";
}

- (void)lessonsStop {
  [self.lsTimer invalidate];
  self.lsTimer = nil;
}

- (void)lessonsOpenHome {
  self.lsMode = @"home";
  self.lsId = @"";
  self.lsStep = 0;
  self.lsPicked = -1;
  self.lsFlagsShown = 0;
}

// The page is drawn again after a press on it: the keyboard and VoiceOver go on from there. A new step
// stays at its top, also when the button that has the keyboard is further down.
- (void)lsRedraw {
  NSResponder *r = self.win.firstResponder;
  BOOL keys = [r isKindOfClass:[NSView class]] && [(NSView *)r isDescendantOf:self.col];
  [self rebuild];
  NSPoint at = self.scroll.contentView.bounds.origin;
  if (keys) [self.win makeFirstResponder:gKeys];
  [self.scroll.contentView scrollToPoint:at];
  [self.scroll reflectScrolledClipView:self.scroll.contentView];
  if (gSay) NSAccessibilityPostNotificationWithUserInfo(self.win, NSAccessibilityLayoutChangedNotification, @{NSAccessibilityUIElementsKey: @[NSAccessibilityUnignoredDescendant(gSay)]});
}

- (void)lsOpen:(NSInteger)li step:(NSInteger)s {
  NSArray *ls = [self lsLessons];
  if (li < 0 || li >= (NSInteger)ls.count) return;
  self.lsMode = @"lesson";
  self.lsId = ls[li][@"id"];
  self.lsStep = MAX(0, MIN(s, (NSInteger)[ls[li][@"steps"] count] - 1));
  self.lsPicked = -1;
  self.lsFlagsShown = 0;
  [self lsRedraw];
}

- (void)lsFinish {
  NSDictionary *l = [self lsLesson];
  if (!l) return;
  if (![[self lsDone] containsObject:l[@"id"]]) [[self lsDone] addObject:l[@"id"]];
  gNotSaved = ![self lsSave];
  self.lsMode = @"done";
  self.lsStep = (NSInteger)[l[@"steps"] count];   // (past the last step: all of them are done)
  self.lsPicked = -1;
  self.lsFlagsShown = 0;
  [self lsRedraw];
}

- (void)lsNext {
  NSDictionary *l = [self lsLesson], *st = [self lsStepDict];
  if (!l || !st) return;
  if ([S(st[@"kind"]) isEqualToString:@"quiz"] && self.lsPicked < 0) return;
  if (self.lsStep + 1 >= (NSInteger)[l[@"steps"] count]) [self lsFinish];
  else [self lsOpen:[self lsIndexOf:self.lsId] step:self.lsStep + 1];
}
- (void)lsBack {
  if (self.lsStep <= 0) { [self lessonsOpenHome]; [self lsRedraw]; }
  else [self lsOpen:[self lsIndexOf:self.lsId] step:self.lsStep - 1];
}
- (void)lsPick:(NSInteger)n {
  NSDictionary *st = [self lsStepDict];
  if (!st || ![S(st[@"kind"]) isEqualToString:@"quiz"] || self.lsPicked >= 0 || n < 0 || n >= (NSInteger)A(st[@"choices"]).count) return;
  self.lsPicked = n;
  [self lsRedraw];
  // the answer's result, and the buttons under it, are brought into view
  CGFloat clipH = self.scroll.contentView.bounds.size.height, at = self.scroll.contentView.bounds.origin.y;
  CGFloat need = kQTop + self.lsRevealY + 24;
  if (need > at + clipH) {
    CGFloat maxY = MAX(0, self.doc.frame.size.height - clipH);
    [self.scroll.contentView scrollToPoint:NSMakePoint(0, MIN(maxY, need - clipH))];
    [self.scroll reflectScrolledClipView:self.scroll.contentView];
  }
}

// ---- the buttons
- (void)lsHomePressed:(id)s { [self lessonsOpenHome]; [self lsRedraw]; }
- (void)lsOpenPressed:(id)s { [self lsOpen:[(QLessonCard *)s rowTag] step:0]; }
- (void)lsStartPressed:(QButton *)b { [self lsOpen:b.tag step:0]; }
- (void)lsNextPressed:(id)s { [self lsNext]; }
- (void)lsBackPressed:(id)s { [self lsBack]; }
- (void)lsPickPressed:(QButton *)b { [self lsPick:b.tag]; }
- (void)lsNextLessonPressed:(id)s { [self lsOpen:[self lsIndexOf:self.lsId] + 1 step:0]; }

// ---- the page
- (void)buildLessons {
  [self lessonsStop];
  NSDictionary *book = [self lsBook];
  if (![self.lsMode length]) [self lessonsOpenHome];
  if (![self lsLessons].count) {
    CGFloat y = [self heading:@"Scam safety" sub:@"The lessons could not be opened on this Mac." y:0];
    [self endColumn:y];
    return;
  }
  if ([self.lsMode isEqualToString:@"lesson"] && [self lsStepDict]) [self lsBuildLesson:book];
  else if ([self.lsMode isEqualToString:@"done"] && [self lsLesson]) [self lsBuildDone:book];
  else { self.lsMode = @"home"; [self lsBuildHome:book]; }
}

- (QLsButton *)lsButton:(NSString *)title style:(NSInteger)style tag:(NSInteger)tag action:(SEL)a in:(NSView *)v x:(CGFloat)x y:(CGFloat)y {
  QLsButton *b = [[QLsButton alloc] initWithFrame:NSZeroRect];
  b.style = style;
  b.title = title;
  b.tag = tag;
  b.target = self;
  b.action = a;
  b.frame = NSMakeRect(x, y, QBtnWidth(title), kQBtnH);
  [v addSubview:b];
  return b;
}

// The home: where you are in the course, the lessons, and the habits they teach.
- (void)lsBuildHome:(NSDictionary *)book {
  NSView *col = self.col;
  NSArray *ls = [self lsLessons];
  NSArray *done = [self lsDone];
  NSInteger n = (NSInteger)ls.count, nd = (NSInteger)done.count;
  CGFloat pad = kLsPad, iw = QW - 2 * pad;
  CGFloat y = [self heading:S(book[@"title"]) sub:S(book[@"intro"]) y:0] + 24;
  gSay = col.subviews.firstObject;
  // ---- how far along: a segment for each lesson, and the one button that goes on
  QCard *pc = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  NSMutableArray *on = [NSMutableArray array];
  for (NSDictionary *l in ls) [on addObject:@([done containsObject:l[@"id"]])];
  QSeg *meter = [[QSeg alloc] initWithFrame:NSMakeRect(pad, 26, iw, 10)];
  meter.on = on;
  [pc addSubview:meter];
  NSString *line = nd == 0 ? S(book[@"startLine"]) : nd == n ? S(book[@"allDoneLine"]) : [NSString stringWithFormat:@"%ld of %ld lessons done", (long)nd, (long)n];
  NSTextField *pl = QText(pc, line, nd > 0 && nd < n ? QF(18, YES) : QF(16, NO), nd > 0 && nd < n ? QC(kQInk) : QC(kQText2), pad, 52, iw);
  NSInteger go = 0;
  for (NSInteger i = 0; i < n; i++) if (![done containsObject:ls[i][@"id"]]) { go = i; break; }
  NSString *bt = nd == 0 ? @"Start the first lesson" : nd == n ? @"Go over a lesson again" : [@"Continue: " stringByAppendingString:S(ls[go][@"title"])];
  QLsButton *pb = [self lsButton:bt style:0 tag:go action:@selector(lsStartPressed:) in:pc x:pad y:NSMaxY(pl.frame) + 18];
  if (pb.frame.size.width > iw) pb.frame = NSMakeRect(pad, pb.frame.origin.y, iw, kQBtnH);
  gKeys = pb;
  pc.frame = NSMakeRect(0, y, QW, NSMaxY(pb.frame) + 26);
  y = NSMaxY(pc.frame) + 16;
  // ---- the lessons, two to a row
  CGFloat cw = floor((QW - 16) / 2);
  for (NSInteger i = 0; i < n; i += 2) {
    CGFloat rowH = 0;
    NSMutableArray *cards = [NSMutableArray array], *mins = [NSMutableArray array];
    for (NSInteger j = i; j < MIN(n, i + 2); j++) {
      NSDictionary *l = ls[j];
      BOOL isDone = [done containsObject:l[@"id"]];
      QLessonCard *c = [[QLessonCard alloc] initWithFrame:NSMakeRect((j - i) * (cw + 16), y, cw, 100)];
      c.target = self;
      c.action = @selector(lsOpenPressed:);
      c.rowTag = j;
      [col addSubview:c];
      if (isDone) QMakeIcon(c, @"pass", 20, 23, 30);
      else {
        QCard *num = QMakeCard(c, 23, 30, 0xE6F4F1, 0xFFFFFFFF);
        num.frame = NSMakeRect(20, 23, 30, 30);
        num.radius = 15;
        NSTextField *nl = QLine(num, [NSString stringWithFormat:@"%ld", (long)(j + 1)], QSignFont(17), QC(kQGreen), 0, 0, 30, NSTextAlignmentCenter);
        nl.frame = NSMakeRect(0, floor((30 - nl.frame.size.height) / 2), 30, nl.frame.size.height);
      }
      QMakeTile(c, IconName(S(l[@"icon"])), @"green", 62, 18, 40);
      if (isDone) {
        QCard *pill = QMakePill(c, @"Done", @"good", 0, 26, 13);
        pill.frame = NSMakeRect(cw - 20 - pill.frame.size.width, 26, pill.frame.size.width, pill.frame.size.height);
      }
      NSTextField *tt = QText(c, S(l[@"title"]), QF(17, YES), QC(kQInk), 20, 74, cw - 40);
      NSTextField *ss = QText(c, S(l[@"summary"]), QF(14, NO), QC(kQText3), 20, NSMaxY(tt.frame) + 4, cw - 40);
      for (NSTextField *t in @[tt, ss]) t.selectable = NO;
      CGFloat h = NSMaxY(ss.frame) + 14 + 18 + 18;
      rowH = MAX(rowH, h);
      [cards addObject:c];
      [mins addObject:l];
      [c setAccessibilityElement:YES];
      [c setAccessibilityRole:NSAccessibilityButtonRole];
      [c setAccessibilityLabel:[NSString stringWithFormat:@"%@. %@%@", S(l[@"title"]), S(l[@"summary"]), isDone ? @" Done." : @""]];
    }
    for (NSUInteger k = 0; k < cards.count; k++) {
      QLessonCard *c = cards[k];
      c.frame = NSMakeRect(c.frame.origin.x, y, cw, rowH);
      QMakeLineIcon(c, @"clock", kQText4, 20, rowH - 18 - 16, 15);
      NSTextField *mt = QLine(c, [NSString stringWithFormat:@"%ld min", (long)N(mins[k][@"minutes"], 3)], QF(13, NO), QC(kQText4), 41, rowH - 18 - 16, cw - 61, NSTextAlignmentLeft);
      mt.frame = NSMakeRect(41, rowH - 18 - 16 + (15 - mt.frame.size.height) / 2, cw - 61, mt.frame.size.height);
    }
    y += rowH + 16;
  }
  y += 8;
  // ---- the habits, one from each lesson
  QCard *hc = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  NSTextField *ht = QText(hc, S(book[@"habitsTitle"]), QSignFont(22), QC(kQInk), pad, 24, iw);
  NSTextField *hn = QText(hc, S(book[@"habitsNote"]), QF(15, NO), QC(kQText3), pad, NSMaxY(ht.frame) + 6, iw);
  CGFloat ry = NSMaxY(hn.frame) + 6, tx = pad + 50;
  for (NSInteger i = 0; i < n; i++) {
    if (i > 0) QMakeRule(hc, tx, ry, iw - 50);
    CGFloat top = ry + 14;
    QCard *num = QMakeCard(hc, top, 34, 0xE6F4F1, 0xFFFFFFFF);
    num.frame = NSMakeRect(pad, top + 2, 34, 34);
    num.radius = 17;
    NSTextField *nl = QLine(num, [NSString stringWithFormat:@"%ld", (long)(i + 1)], QSignFont(18), QC(kQGreen), 0, 0, 34, NSTextAlignmentCenter);
    nl.frame = NSMakeRect(0, floor((34 - nl.frame.size.height) / 2), 34, nl.frame.size.height);
    NSTextField *hx = QText(hc, S(ls[i][@"habit"]), QF(16, NO), QC(kQInk), tx, top + 7, iw - 50 - 40);
    BOOL isDone = [done containsObject:ls[i][@"id"]];
    CGFloat rh = MAX(NSMaxY(hx.frame) - top + 7, 38);
    QMakeIcon(hc, isDone ? @"pass" : @"pending", QW - pad - 24, top + (rh - 24) / 2, 24);
    ry = top + rh + 14;
  }
  hc.frame = NSMakeRect(0, y, QW, ry + 10);
  y = NSMaxY(hc.frame) + 22;
  // ---- the lock line, as on Learn about AI
  QMakeLineIcon(col, @"lock", kQText4, 0, y + 1, 16);
  NSTextField *pv = QLine(col, S(book[@"privacyLine"]), QF(13, NO), QC(kQText4), 24, y, QW - 24, NSTextAlignmentLeft);
  [self endColumn:NSMaxY(pv.frame)];
}

// ---- the player
// The words of one step in the card at X, Y, W wide (their bottom is returned). A step with a
// question also puts its answers there; a step with flags puts their explanations there, hidden
// until they appear one by one (ROWS, in order).
- (CGFloat)lsStepWords:(NSDictionary *)st card:(QCard *)card x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w rows:(NSMutableArray *)rows stageFlags:(BOOL)stage {
  NSString *kind = S(st[@"kind"]);
  BOOL quiz = [kind isEqualToString:@"quiz"];
  NSString *head = quiz ? S(st[@"question"]) : S(st[@"title"]);
  NSTextField *t = QText(card, head, QSignFont(quiz ? 23 : 25), QC(kQInk), x, y, w);
  t.selectable = NO;
  gSay = t;
  y = NSMaxY(t.frame);
  if (S(st[@"text"]).length) {
    NSTextField *x1 = QText(card, S(st[@"text"]), QF(16, NO), QC(kQText2), x, y + 12, w);
    x1.selectable = NO;
    y = NSMaxY(x1.frame);
  }
  if ([kind isEqualToString:@"learn"]) {
    for (id p in A(st[@"points"])) {
      if (!S(p).length) continue;
      QMakeIcon(card, @"pass", x, y + 15, 20);
      NSTextField *pt = QText(card, S(p), QF(16, NO), QC(kQInk), x + 32, y + 14, w - 32);
      pt.selectable = NO;
      y = MAX(NSMaxY(pt.frame), y + 14 + 22);
    }
  } else if ([kind isEqualToString:@"spot"]) {
    NSArray *flags = A(st[@"flags"]);
    y += 10;
    for (NSUInteger i = 0; i < flags.count; i++) {
      NSDictionary *f = D(flags[i]);
      CGFloat top = y + 14;
      QFlip *row = [[QFlip alloc] initWithFrame:NSMakeRect(x, top, w, 40)];
      [card addSubview:row];
      QMarker *m = [[QMarker alloc] initWithFrame:NSMakeRect(0, 0, 24, 24)];
      m.number = (NSInteger)i + 1;
      [row addSubview:m];
      NSTextField *ft = QText(row, S(f[@"title"]), QF(16, YES), QC(kQInk), 36, 0, w - 36);
      NSTextField *fx = QText(row, S(f[@"text"]), QF(15, NO), QC(kQText3), 36, NSMaxY(ft.frame) + 2, w - 36);
      for (NSTextField *q in @[ft, fx]) q.selectable = NO;
      row.frame = NSMakeRect(x, top, w, MAX(NSMaxY(fx.frame), 24));
      [rows addObject:row];
      y = NSMaxY(row.frame);
    }
  } else if (quiz) {
    NSArray *choices = A(st[@"choices"]);
    NSInteger ans = N(st[@"answer"], 0);
    y += 18;
    for (NSUInteger i = 0; i < choices.count; i++) {
      NSString *c = S(choices[i]);
      NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
      ps.lineSpacing = 3;
      NSRect tr = [c boundingRectWithSize:NSMakeSize(w - 18 - 58, 1000) options:NSStringDrawingUsesLineFragmentOrigin
        attributes:@{NSFontAttributeName: QF(16, YES), NSParagraphStyleAttributeName: ps}];
      CGFloat h = MAX(54, ceil(tr.size.height) + 30);
      QLsButton *b = [[QLsButton alloc] initWithFrame:NSMakeRect(x, y, w, h)];
      b.mode = 2;
      b.title = c;
      b.tag = (NSInteger)i;
      b.target = self;
      b.action = @selector(lsPickPressed:);
      if (self.lsPicked >= 0) {
        b.enabled = NO;
        NSString *mark = nil;
        if ((NSInteger)i == ans) { b.result = 1; mark = @"pass"; c = [c stringByAppendingString:@" Right answer."]; }
        else if ((NSInteger)i == self.lsPicked) { b.result = 2; mark = @"fail"; c = [c stringByAppendingString:@" Your answer, not right."]; }
        else b.result = 3;
        if (mark) {
          QIcon *ic = QMakeIcon(b, mark, w - 16 - 26, (h - 26) / 2, 26);
          if (QMotion() && (NSInteger)i == self.lsPicked) [ic drawInAfter:0];
          else if (QMotion()) QPop(ic, 0.1);
        }
      }
      [card addSubview:b];
      [b setAccessibilityLabel:c];
      if (i == 0) gKeys = b;
      y += h + 10;
    }
    if (self.lsPicked >= 0) {
      BOOL right = self.lsPicked == ans;
      CGFloat bot = QWhatToDo(card, right ? @"Right." : @"Not quite.", right ? S(st[@"right"]) : S(st[@"wrong"]), x, y + 6, w);
      QEnter(card.subviews.lastObject, 0);
      gSay = card.subviews.lastObject.subviews.firstObject;
      y = bot;
    } else y -= 10;
  } else if ([kind isEqualToString:@"act"]) {
    y += 8;
    NSArray *acts = A(st[@"actions"]);
    for (NSUInteger i = 0; i < acts.count; i++) {
      NSDictionary *a = D(acts[i]);
      CGFloat top = y + 12;
      QCard *num = QMakeCard(card, top, 32, 0xE6F4F1, 0xFFFFFFFF);
      num.frame = NSMakeRect(x, top + 1, 32, 32);
      num.radius = 16;
      NSTextField *nl = QLine(num, [NSString stringWithFormat:@"%lu", (unsigned long)(i + 1)], QSignFont(17), QC(kQGreen), 0, 0, 32, NSTextAlignmentCenter);
      nl.frame = NSMakeRect(0, floor((32 - nl.frame.size.height) / 2), 32, nl.frame.size.height);
      NSTextField *at = QText(card, S(a[@"title"]), QF(16, YES), QC(kQInk), x + 46, top, w - 46);
      NSTextField *ax = QText(card, S(a[@"text"]), QF(15, NO), QC(kQText3), x + 46, NSMaxY(at.frame) + 2, w - 46);
      for (NSTextField *q in @[at, ax]) q.selectable = NO;
      y = MAX(NSMaxY(ax.frame), top + 34) + 4;
    }
    if (S(st[@"phone"]).length) {
      y += 14;
      QCard *pb = QMakeCard(card, y, w, kQPaper, 0xFFFFFFFF);
      pb.radius = 10;
      NSTextField *pl = QText(pb, S(st[@"phoneLabel"]), QF(14, NO), QC(kQText3), 18, 14, w - 36);
      NSTextField *pn = QText(pb, S(st[@"phone"]), QSignFont(36), QC(kQInk), 18, NSMaxY(pl.frame) + 4, w - 36);
      for (NSTextField *q in @[pl, pn]) { q.selectable = NO; q.allowsEditingTextAttributes = NO; }
      pb.frame = NSMakeRect(x, y, w, NSMaxY(pn.frame) + 14);
      y = NSMaxY(pb.frame);
    }
  }
  return y;
}

- (void)lsBuildLesson:(NSDictionary *)book {
  NSView *col = self.col;
  NSArray *ls = [self lsLessons];
  NSInteger li = [self lsIndexOf:self.lsId];
  NSDictionary *l = ls[li], *st = [self lsStepDict];
  NSArray *steps = l[@"steps"];
  NSString *kind = S(st[@"kind"]);
  CGFloat pad = kLsPad, iw = QW - 2 * pad;
  // ---- the way back, the lesson's name and where you are in it
  QLsButton *back = [[QLsButton alloc] initWithFrame:NSMakeRect(0, 0, 160, 36)];
  back.mode = 1;
  back.title = @"All lessons";
  back.target = self;
  back.action = @selector(lsHomePressed:);
  back.frame = NSMakeRect(-2, 0, 24 + ceil([back.title sizeWithAttributes:@{NSFontAttributeName: QF(15, YES)}].width) + 4, 36);
  [col addSubview:back];
  CGFloat y = 50;
  NSAttributedString *cap = [[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"LESSON %ld OF %lu", (long)(li + 1), (unsigned long)ls.count]
    attributes:@{NSFontAttributeName: QF(12, YES), NSForegroundColorAttributeName: QC(kQGreen), NSKernAttributeName: @(0.9)}];
  NSTextField *cl = QAttrText(col, cap, 0, y, QW);
  NSTextField *tt = QText(col, S(l[@"title"]), QSignFont(31), QC(kQInk), 0, NSMaxY(cl.frame) + 6, QW);
  y = NSMaxY(tt.frame) + 14;
  NSMutableArray *on = [NSMutableArray array];
  for (NSInteger i = 0; i < (NSInteger)steps.count; i++) [on addObject:@(i <= self.lsStep)];
  QSeg *meter = [[QSeg alloc] initWithFrame:NSMakeRect(0, y + 6, QW - 110, 8)];
  meter.on = on;
  [col addSubview:meter];
  QLine(col, [NSString stringWithFormat:@"Step %ld of %lu", (long)(self.lsStep + 1), (unsigned long)steps.count], QF(14, NO), QC(kQText4), QW - 100, y, 100, NSTextAlignmentRight);
  y += 20 + 20;
  // ---- the step: its words, and its picture
  NSDictionary *scene = [st[@"scene"] isKindOfClass:[NSDictionary class]] ? st[@"scene"] : nil;
  BOOL wide = QW >= kLsWide, spot = [kind isEqualToString:@"spot"] && A(st[@"flags"]).count > 0;
  BOOL motion = QMotion() && self.entering;
  QCard *card = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  CGFloat lw = scene ? (wide ? iw - kLsPicW - 36 : iw) : MIN(iw, 680);
  NSMutableArray *rows = [NSMutableArray array];
  CGFloat wordsBottom = [self lsStepWords:st card:card x:pad y:kLsPad w:lw rows:rows stageFlags:spot && motion];
  CGFloat bottom = wordsBottom;
  QScene *pic = nil;
  if (scene) {
    NSString *label = S(scene[@"label"]).length ? scene[@"label"] : S(book[@"pictureLabel"]);
    pic = [[QScene alloc] initWithScene:scene label:label markers:spot animate:motion];
    CGFloat py = wide ? kLsPad - 8 : wordsBottom + 16 - 8;
    pic.frame = NSMakeRect(wide ? pad + iw - kLsPicW : pad + floor((iw - kLsPicW) / 2), py, kLsPicW, pic.frame.size.height);
    [card addSubview:pic];
    bottom = MAX(wordsBottom, py + pic.frame.size.height - 18);
  }
  card.frame = NSMakeRect(0, y, QW, bottom + kLsPad);
  y = NSMaxY(card.frame) + 20;
  // ---- the flags, one pair at a time
  if (spot) {
    NSInteger total = (NSInteger)rows.count;
    if (!motion) self.lsFlagsShown = total;
    else {
      self.lsFlagsShown = 0;
      for (QFlip *r in rows) r.hidden = YES;
      for (QMarker *m in pic.markers.allValues) m.hidden = YES;
      __weak QApp *me = self;
      NSTimer *tm = [NSTimer timerWithTimeInterval:QDur(0.45) repeats:YES block:^(NSTimer *t) {
        QApp *a = me;
        if (!a || a.lsFlagsShown >= total) { [t invalidate]; return; }
        NSInteger k = ++a.lsFlagsShown;
        QFlip *r = rows[k - 1];
        r.hidden = NO;
        QEnter(r, 0);
        QMarker *m = pic.markers[@(k)];
        if (m) { m.hidden = NO; QPop(m, 0); }
        if (k >= total) [t invalidate];
      }];
      tm.fireDate = [NSDate dateWithTimeIntervalSinceNow:QDur(0.7)];
      [[NSRunLoop currentRunLoop] addTimer:tm forMode:NSRunLoopCommonModes];
      self.lsTimer = tm;
    }
  } else self.lsFlagsShown = 0;
  // ---- Back and Next, under the card
  BOOL last = self.lsStep + 1 >= (NSInteger)steps.count;
  [self lsButton:@"Back" style:1 tag:0 action:@selector(lsBackPressed:) in:col x:0 y:y];
  NSString *nt = last ? @"Finish lesson" : @"Next";
  QLsButton *nb = [self lsButton:nt style:0 tag:0 action:@selector(lsNextPressed:) in:col x:0 y:y];
  nb.frame = NSMakeRect(QW - nb.frame.size.width, y, nb.frame.size.width, kQBtnH);
  nb.enabled = !([kind isEqualToString:@"quiz"] && self.lsPicked < 0);
  if (nb.enabled) gKeys = nb;
  self.lsRevealY = y + kQBtnH;
  [self endColumn:y + kQBtnH];
}

// ---- the finish screen
- (void)lsBuildDone:(NSDictionary *)book {
  NSView *col = self.col;
  NSArray *ls = [self lsLessons];
  NSInteger li = [self lsIndexOf:self.lsId];
  NSDictionary *l = ls[li];
  CGFloat y = 28, cx = QW / 2;
  QIcon *tick = QMakeIcon(col, @"pass", cx - 44, y, 88);
  QPop(tick, 0.05);
  [tick drawInAfter:0.1];
  y += 88 + 22;
  NSTextField *h = QLine(col, @"Lesson complete", QSignFont(36), QC(kQInk), 0, y, QW, NSTextAlignmentCenter);
  gSay = h;
  y = NSMaxY(h.frame) + 20;
  CGFloat sw = 560;
  NSDictionary *at = [QHabitSign attrs];
  NSRect tr = [S(l[@"habit"]) boundingRectWithSize:NSMakeSize(sw - 2 * 7 - 56, 2000) options:NSStringDrawingUsesLineFragmentOrigin attributes:at];
  CGFloat ph = ceil(tr.size.height) + 2 * 34 + 14;
  QHabitSign *sign = [[QHabitSign alloc] initWithFrame:NSMakeRect(cx - sw / 2 - kQSignMargin, y - kQSignMargin, sw + 2 * kQSignMargin, ph + 2 * kQSignMargin)];
  sign.text = S(l[@"habit"]);
  sign.plate = NSMakeSize(sw, ph);
  // (only drawn: VoiceOver reads it as a text)
  [sign setAccessibilityElement:YES];
  [sign setAccessibilityRole:NSAccessibilityStaticTextRole];
  [sign setAccessibilityValue:sign.text];
  [col addSubview:sign];
  y += ph + 24;
  BOOL all = [self lsDone].count == ls.count;
  if (all && S(book[@"allDoneLine"]).length) {
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    ps.lineSpacing = 5;
    NSTextField *ad = [NSTextField wrappingLabelWithString:@""];
    ad.attributedStringValue = [[NSAttributedString alloc] initWithString:S(book[@"allDoneLine"])
      attributes:@{NSFontAttributeName: QF(17, NO), NSForegroundColorAttributeName: QC(kQText2), NSParagraphStyleAttributeName: ps}];
    ad.selectable = NO;
    ad.frame = NSMakeRect(cx - 300, y, 600, ceil([ad.cell cellSizeForBounds:NSMakeRect(0, 0, 600, 5000)].height));
    [col addSubview:ad];
    y = NSMaxY(ad.frame) + 22;
  }
  if (gNotSaved) {
    NSTextField *ns = QLine(col, @"Your progress could not be saved on this Mac.", QF(13.5, NO), QC(0x93370D), 0, y, QW, NSTextAlignmentCenter);
    y = NSMaxY(ns.frame) + 22;
  }
  BOOL more = li + 1 < (NSInteger)ls.count;
  NSString *b1 = @"Next lesson", *b2 = @"All lessons";
  CGFloat w1 = QBtnWidth(b1), w2 = QBtnWidth(b2), total = more ? w1 + 14 + w2 : w2, x = cx - total / 2;
  if (more) { gKeys = [self lsButton:b1 style:0 tag:0 action:@selector(lsNextLessonPressed:) in:col x:x y:y]; x += w1 + 14; }
  QLsButton *all2 = [self lsButton:b2 style:1 tag:0 action:@selector(lsHomePressed:) in:col x:x y:y];
  if (!more) gKeys = all2;
  [self endColumn:y + kQBtnH];
}

// ------------------------------------------------------------------ for tests
- (void)lessonTest:(NSString *)s {
  NSArray *p = [s componentsSeparatedByString:@" "];
  NSString *c = p[0];
  if (![self.curPage isEqualToString:@"lessons"]) [self show:@"lessons"];
  if (![self.curPage isEqualToString:@"lessons"]) return;
  if ([c isEqualToString:@"lesson"] && p.count >= 3) {
    NSInteger li = [self lsIndexOf:p[1]];
    if (li < 0) return;
    if ([p[2] isEqualToString:@"done"]) {
      self.lsId = p[1];
      self.lsMode = @"lesson";
      [self lsFinish];
    } else [self lsOpen:li step:[p[2] integerValue]];
  } else if ([c isEqualToString:@"lessonpick"] && p.count >= 2) [self lsPick:[p[1] integerValue]];
  else if ([c isEqualToString:@"lessonnext"]) [self lsNext];
  else if ([c isEqualToString:@"lessonback"]) [self lsBack];
  else if ([c isEqualToString:@"lessontab"]) [self.win selectNextKeyView:nil];
}

// One line for the state file: nothing personal, only where the person is.
- (NSString *)lessonState {
  NSDictionary *l = [self lsLesson];
  NSString *page = [self.lsMode isEqualToString:@"lesson"] && l ? @"lesson" : [self.lsMode isEqualToString:@"done"] && l ? @"done" : @"home";
  return [NSString stringWithFormat:@"lessons page=%@ id=%@ step=%ld of=%lu done=%@ flags=%ld picked=%ld\n", page, l ? l[@"id"] : @"",
    (long)self.lsStep, (unsigned long)[l[@"steps"] count], [[self lsDone] componentsJoinedByString:@","], (long)self.lsFlagsShown, (long)self.lsPicked];
}

@end
