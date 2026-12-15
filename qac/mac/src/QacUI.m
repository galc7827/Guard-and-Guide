// QAC Mac Updater: the drawn parts (cards, buttons, status icons, switch, score ring).
#import "Qac.h"

NSColor *QC(unsigned rgb) {
  return [NSColor colorWithSRGBRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
NSFont *QF(CGFloat size, BOOL bold) {
  if (bold) return [NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
  return [NSFont systemFontOfSize:size];
}

NSColor *QStatusColor(NSString *s) {
  if ([s isEqualToString:@"pass"] || [s isEqualToString:@"done"]) return QC(0x12B76A);
  if ([s isEqualToString:@"warn"] || [s isEqualToString:@"attention"]) return QC(0xF79009);
  if ([s isEqualToString:@"fail"] || [s isEqualToString:@"failed"]) return QC(0xF04438);
  if ([s isEqualToString:@"info"] || [s isEqualToString:@"started"] || [s isEqualToString:@"running"]) return QC(0x2563EB);
  return QC(0x98A2B3);
}

@implementation QFlip
- (BOOL)isFlipped { return YES; }
@end

@implementation QCard
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  _fill = [NSColor whiteColor];
  _border = QC(0xEAECF0);
  _radius = 12;
  return self;
}
- (void)drawRect:(NSRect)r {
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:_radius yRadius:_radius];
  if (_fill) { [_fill setFill]; [p fill]; }
  if (_border) { [_border setStroke]; p.lineWidth = 1; [p stroke]; }
}
@end

@implementation QContent
- (void)resizeSubviewsWithOldSize:(NSSize)o { if (_onLayout) _onLayout(); }
@end

@implementation QButton
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  self.bordered = NO;
  self.buttonType = NSButtonTypeMomentaryPushIn;
  return self;
}
- (void)drawRect:(NSRect)r {
  BOOL on = self.isEnabled, down = self.isHighlighted;
  NSColor *fill, *text, *stroke = nil;
  if (_style == 0) { fill = down ? QC(0x1849A9) : QC(0x1D4ED8); text = [NSColor whiteColor]; }
  else if (_style == 2) { fill = down ? QC(0xB42318) : QC(0xD92D20); text = [NSColor whiteColor]; }
  else { fill = down ? QC(0xF2F4F7) : [NSColor whiteColor]; text = QC(0x344054); stroke = QC(0xD0D5DD); }
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:9 yRadius:9];
  [[fill colorWithAlphaComponent:on ? 1 : 0.45] setFill];
  [p fill];
  if (stroke) { [[stroke colorWithAlphaComponent:on ? 1 : 0.6] setStroke]; [p stroke]; }
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.alignment = NSTextAlignmentCenter;
  NSDictionary *at = @{NSFontAttributeName: QF(13, YES), NSForegroundColorAttributeName: [text colorWithAlphaComponent:on ? 1 : 0.7], NSParagraphStyleAttributeName: ps};
  NSSize ts = [self.title sizeWithAttributes:at];
  [self.title drawInRect:NSMakeRect(0, (self.bounds.size.height - ts.height) / 2, self.bounds.size.width, ts.height) withAttributes:at];
}
- (BOOL)acceptsFirstResponder { return NO; }
@end

QButton *QBtn(NSView *parent, NSString *title, NSInteger style, id target, SEL action, CGFloat x, CGFloat y) {
  QButton *b = [[QButton alloc] initWithFrame:NSZeroRect];
  b.style = style;
  b.title = title;
  b.target = target;
  b.action = action;
  CGFloat w = ceil([title sizeWithAttributes:@{NSFontAttributeName: QF(13, YES)}].width) + 30;
  b.frame = NSMakeRect(x, y, MAX(w, 78), 32);
  [parent addSubview:b];
  return b;
}

@implementation QIcon {
  NSProgressIndicator *_spin;
}
- (void)setKind:(NSString *)k {
  _kind = [k copy];
  BOOL run = [k isEqualToString:@"running"];
  if (run && !_spin) {
    CGFloat s = MIN(self.bounds.size.width, self.bounds.size.height) * 0.8;
    _spin = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect((self.bounds.size.width - s) / 2, (self.bounds.size.height - s) / 2, s, s)];
    _spin.style = NSProgressIndicatorStyleSpinning;
    _spin.indeterminate = YES;
    _spin.displayedWhenStopped = YES;
    [self addSubview:_spin];
    [_spin startAnimation:nil];
  } else if (!run && _spin) {
    [_spin stopAnimation:nil];
    [_spin removeFromSuperview];
    _spin = nil;
  }
  [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)r {
  NSString *k = _kind ?: @"pending";
  if ([k isEqualToString:@"running"]) return;
  NSRect b = self.bounds;
  CGFloat s = MIN(b.size.width, b.size.height), cx = NSMidX(b), cy = NSMidY(b);
  NSRect disc = NSMakeRect(cx - s / 2 + 1, cy - s / 2 + 1, s - 2, s - 2);
  if ([k isEqualToString:@"pending"]) {
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(disc, 1, 1)];
    ring.lineWidth = 2;
    [QC(0xD0D5DD) setStroke];
    [ring stroke];
    return;
  }
  [QStatusColor(k) setFill];
  [[NSBezierPath bezierPathWithOvalInRect:disc] fill];
  [[NSColor whiteColor] setStroke];
  NSBezierPath *g = [NSBezierPath bezierPath];
  g.lineWidth = MAX(1.6, s / 9);
  g.lineCapStyle = NSRoundLineCapStyle;
  g.lineJoinStyle = NSRoundLineJoinStyle;
  CGFloat u = s / 24.0;
  if ([k isEqualToString:@"pass"] || [k isEqualToString:@"done"]) {
    [g moveToPoint:NSMakePoint(cx - 5 * u, cy)];
    [g lineToPoint:NSMakePoint(cx - 1.5 * u, cy - 3.6 * u)];
    [g lineToPoint:NSMakePoint(cx + 5.5 * u, cy + 3.6 * u)];
  } else if ([k isEqualToString:@"fail"] || [k isEqualToString:@"failed"]) {
    [g moveToPoint:NSMakePoint(cx - 4 * u, cy - 4 * u)];
    [g lineToPoint:NSMakePoint(cx + 4 * u, cy + 4 * u)];
    [g moveToPoint:NSMakePoint(cx + 4 * u, cy - 4 * u)];
    [g lineToPoint:NSMakePoint(cx - 4 * u, cy + 4 * u)];
  } else if ([k isEqualToString:@"warn"] || [k isEqualToString:@"attention"]) {
    [g moveToPoint:NSMakePoint(cx, cy + 6 * u)];
    [g lineToPoint:NSMakePoint(cx, cy - 1.5 * u)];
    [g moveToPoint:NSMakePoint(cx, cy - 5.2 * u)];
    [g lineToPoint:NSMakePoint(cx, cy - 5.3 * u)];
  } else if ([k isEqualToString:@"skipped"]) {
    [g moveToPoint:NSMakePoint(cx - 4 * u, cy)];
    [g lineToPoint:NSMakePoint(cx + 4 * u, cy)];
  } else if ([k isEqualToString:@"started"]) {
    [g moveToPoint:NSMakePoint(cx - 4 * u, cy)];
    [g lineToPoint:NSMakePoint(cx + 4 * u, cy)];
    [g moveToPoint:NSMakePoint(cx + 0.5 * u, cy - 4 * u)];
    [g lineToPoint:NSMakePoint(cx + 4.5 * u, cy)];
    [g lineToPoint:NSMakePoint(cx + 0.5 * u, cy + 4 * u)];
  } else {   // info, unknown: an i
    [g moveToPoint:NSMakePoint(cx, cy + 5.2 * u)];
    [g lineToPoint:NSMakePoint(cx, cy + 5.3 * u)];
    [g moveToPoint:NSMakePoint(cx, cy + 1.5 * u)];
    [g lineToPoint:NSMakePoint(cx, cy - 6 * u)];
  }
  [g stroke];
}
@end

QIcon *QMakeIcon(NSView *parent, NSString *kind, CGFloat x, CGFloat y, CGFloat size) {
  QIcon *i = [[QIcon alloc] initWithFrame:NSMakeRect(x, y, size, size)];
  i.kind = kind;
  [parent addSubview:i];
  return i;
}

@implementation QSwitch
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  self.bordered = NO;
  self.title = @"";
  return self;
}
- (void)setOn:(BOOL)on { _on = on; [self setNeedsDisplay:YES]; }
- (void)mouseDown:(NSEvent *)e {
  if (!self.isEnabled) return;
  self.on = !_on;
  [self sendAction:self.action to:self.target];
}
- (void)drawRect:(NSRect)r {
  NSRect b = NSInsetRect(self.bounds, 1, 1);
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:b xRadius:b.size.height / 2 yRadius:b.size.height / 2];
  [(_on ? QC(0x2563EB) : QC(0xD0D5DD)) setFill];
  [p fill];
  CGFloat d = b.size.height - 4;
  NSRect knob = NSMakeRect(_on ? NSMaxX(b) - d - 2 : b.origin.x + 2, b.origin.y + 2, d, d);
  [[NSColor whiteColor] setFill];
  [[NSBezierPath bezierPathWithOvalInRect:knob] fill];
}
- (BOOL)acceptsFirstResponder { return NO; }
@end

@implementation QNav
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  self.bordered = NO;
  return self;
}
- (void)setSelected:(BOOL)s { _selected = s; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)r {
  if (_selected || self.isHighlighted) {
    [(_selected ? QC(0xEFF4FF) : QC(0xF2F4F7)) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0, 1) xRadius:9 yRadius:9] fill];
  }
  NSColor *c = !self.isEnabled ? QC(0x98A2B3) : _selected ? QC(0x1D4ED8) : QC(0x344054);
  NSDictionary *at = @{NSFontAttributeName: QF(14, _selected), NSForegroundColorAttributeName: c};
  NSSize ts = [self.title sizeWithAttributes:at];
  [self.title drawAtPoint:NSMakePoint(14, (self.bounds.size.height - ts.height) / 2) withAttributes:at];
}
- (BOOL)acceptsFirstResponder { return NO; }
@end

@implementation QRing
- (void)drawRect:(NSRect)r {
  NSRect b = NSInsetRect(self.bounds, 6, 6);
  CGFloat cx = NSMidX(b), cy = NSMidY(b), rad = MIN(b.size.width, b.size.height) / 2;
  NSBezierPath *track = [NSBezierPath bezierPathWithOvalInRect:b];
  track.lineWidth = 10;
  [QC(0xEAECF0) setStroke];
  [track stroke];
  if (_score > 0) {
    NSBezierPath *arc = [NSBezierPath bezierPath];
    arc.lineWidth = 10;
    arc.lineCapStyle = NSRoundLineCapStyle;
    CGFloat end = 90 - 360.0 * MIN(100, _score) / 100.0;
    [arc appendBezierPathWithArcWithCenter:NSMakePoint(cx, cy) radius:rad startAngle:90 endAngle:end clockwise:YES];
    [(_color ?: QC(0x12B76A)) setStroke];
    [arc stroke];
  }
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.alignment = NSTextAlignmentCenter;
  NSDictionary *a1 = @{NSFontAttributeName: [NSFont systemFontOfSize:40 weight:NSFontWeightBold], NSForegroundColorAttributeName: _color ?: QC(0x101828), NSParagraphStyleAttributeName: ps};
  NSDictionary *a2 = @{NSFontAttributeName: QF(13, NO), NSForegroundColorAttributeName: QC(0x667085), NSParagraphStyleAttributeName: ps};
  [(_grade ?: @"") drawInRect:NSMakeRect(b.origin.x, cy - 6, b.size.width, 50) withAttributes:a1];
  [[NSString stringWithFormat:@"%ld / 100", (long)_score] drawInRect:NSMakeRect(b.origin.x, cy - 28, b.size.width, 18) withAttributes:a2];
}
@end

// A wrapping label that is as tall as its text needs.
NSTextField *QText(NSView *parent, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w) {
  NSTextField *t = [NSTextField wrappingLabelWithString:s ?: @""];
  t.font = f;
  t.textColor = c;
  t.selectable = YES;
  t.allowsEditingTextAttributes = NO;
  NSSize sz = [t.cell cellSizeForBounds:NSMakeRect(0, 0, w, 100000)];
  t.frame = NSMakeRect(x, y, w, ceil(sz.height));
  [parent addSubview:t];
  return t;
}

NSTextField *QLine(NSView *parent, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w, NSTextAlignment a) {
  NSTextField *t = [NSTextField labelWithString:s ?: @""];
  t.font = f;
  t.textColor = c;
  t.alignment = a;
  t.lineBreakMode = NSLineBreakByTruncatingTail;
  t.frame = NSMakeRect(x, y, w, ceil([t.cell cellSizeForBounds:NSMakeRect(0, 0, w, 1000)].height));
  [parent addSubview:t];
  return t;
}

QCard *QMakeCard(NSView *parent, CGFloat y, CGFloat w, unsigned fill, unsigned border) {
  QCard *c = [[QCard alloc] initWithFrame:NSMakeRect(0, y, w, 40)];
  c.fill = fill == 0xFFFFFFFF ? nil : QC(fill);
  c.border = border == 0xFFFFFFFF ? nil : QC(border);
  [parent addSubview:c];
  return c;
}
