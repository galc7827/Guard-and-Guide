// Guard & Guide for Mac: the drawn parts in the QAC look (docs/DESIGN.md, "The QAC look"): white cards
// on a soft grey page, one teal for what to press, the score as a ring, line icons, status dots that differ by
// shape as well as colour, pills, tiles, cards and buttons. And the small animations: quick (well
// under half a second), never in the way, and none at all when the Mac is set to reduce motion
// (System Settings > Accessibility > Display), in tests and pictures.
#import "Qac.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <CoreText/CoreText.h>

static void DrawCaps(NSString *text, NSFont *f, NSColor *c, CGFloat kern, CGFloat cx, CGFloat capTop);

// ------------------------------------------------------------------ motion
static BOOL gMotion = YES;
static double gSlow = 1;
void QSetMotion(BOOL on, double slow) { gMotion = on; gSlow = slow > 0 ? slow : 1; }
BOOL QMotion(void) {
  if (!gMotion) return NO;
  NSWorkspace *w = [NSWorkspace sharedWorkspace];
  if ([w respondsToSelector:@selector(accessibilityDisplayShouldReduceMotion)] && w.accessibilityDisplayShouldReduceMotion) return NO;
  return YES;
}
double QDur(double d) { return d * gSlow; }
double QEaseOut(double t) { t = MAX(0, MIN(1, t)); return 1 - pow(1 - t, 3); }
double QEaseBack(double t) {
  t = MAX(0, MIN(1, t));
  double c1 = 1.70158, c3 = c1 + 1;
  return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2);
}

static char kTweenKey;
// Runs STEP with the eased time 0..1 about 60 times a second for DUR seconds (scaled in slow
// motion), then DONE. A new tween on the same owner and key replaces the old one.
void QTween(id owner, NSString *key, double dur, double delay, double (^ease)(double), void (^step)(double t), void (^done)(void)) {
  NSMutableDictionary *all = objc_getAssociatedObject(owner, &kTweenKey);
  if (!all) { all = [NSMutableDictionary dictionary]; objc_setAssociatedObject(owner, &kTweenKey, all, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
  [all[key] invalidate];
  [all removeObjectForKey:key];
  if (!QMotion() || dur <= 0) { step(1); if (done) done(); return; }
  double total = QDur(dur), wait = QDur(delay);
  double start = CACurrentMediaTime() + wait;
  double (^ez)(double) = ease ?: ^double(double t) { return QEaseOut(t); };
  step(0);
  __weak NSMutableDictionary *wall = all;
  NSTimer *tm = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *t) {
    double now = CACurrentMediaTime();
    if (now < start) return;
    double f = MIN(1, (now - start) / total);
    step(ez(f));
    if (f >= 1) {
      [t invalidate];
      [wall removeObjectForKey:key];
      if (done) done();
    }
  }];
  all[key] = tm;
  [[NSRunLoop currentRunLoop] addTimer:tm forMode:NSRunLoopCommonModes];
}

// A view fades in and rises a little into place (its parent is a flipped view, so the start is
// a few points lower). Used for the cards of a page that has just opened.
void QEnter(NSView *v, double delay) {
  if (!QMotion() || !v) return;
  NSPoint p = v.frame.origin;
  v.alphaValue = 0;
  [v setFrameOrigin:NSMakePoint(p.x, p.y + 10)];
  __weak NSView *wv = v;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(QDur(delay) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    NSView *x = wv;
    if (!x) return;
    if (!x.superview) { x.alphaValue = 1; [x setFrameOrigin:p]; return; }
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
      ctx.duration = QDur(0.3);
      ctx.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
      ctx.allowsImplicitAnimation = YES;
      [[x animator] setAlphaValue:1];
      [[x animator] setFrameOrigin:p];
    } completionHandler:^{ x.alphaValue = 1; }];
  });
}

// The scale of a layer about its middle, whatever its anchor point.
static CATransform3D ScaleMid(CALayer *l, CGFloat s) {
  CGSize z = l.bounds.size;
  CGFloat dx = (0.5 - l.anchorPoint.x) * z.width, dy = (0.5 - l.anchorPoint.y) * z.height;
  CATransform3D t = CATransform3DMakeTranslation(dx, dy, 0);
  t = CATransform3DScale(t, s, s, 1);
  return CATransform3DTranslate(t, -dx, -dy, 0);
}

// A small thing (a status dot, a tick) pops in: from a little smaller, a touch past full size,
// then settles. Gentle: it never starts from nothing.
void QPop(NSView *v, double delay) {
  if (!QMotion() || !v) return;
  if (!v.layer) v.wantsLayer = YES;
  CALayer *l = v.layer;
  if (!l) return;
  CAKeyframeAnimation *k = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
  k.values = @[[NSValue valueWithCATransform3D:ScaleMid(l, 0.6)], [NSValue valueWithCATransform3D:ScaleMid(l, 1.08)], [NSValue valueWithCATransform3D:ScaleMid(l, 1)]];
  k.keyTimes = @[@0, @0.62, @1];
  CABasicAnimation *o = [CABasicAnimation animationWithKeyPath:@"opacity"];
  o.fromValue = @0;
  o.toValue = @1;
  o.duration = QDur(0.12);
  CAAnimationGroup *g = [CAAnimationGroup animation];
  g.animations = @[k, o];
  g.duration = QDur(0.3);
  g.beginTime = [l convertTime:CACurrentMediaTime() fromLayer:nil] + QDur(delay);
  g.fillMode = kCAFillModeBackwards;
  g.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
  [l addAnimation:g forKey:@"qPop"];
}

// A page that has just opened: its first cards come in one after another (only those that can
// be seen, and at most twelve, so it never takes long), and the status dots in them pop.
void QEnterColumn(NSView *col, CGFloat visibleH) {
  if (!QMotion() || !col) return;
  NSInteger i = 0;
  for (NSView *v in [col.subviews copy]) {
    if (v.frame.origin.y > visibleH) continue;
    if (i >= 12) break;
    double d = 0.035 * i;
    QEnter(v, d);
    NSInteger n = 0;
    for (NSView *s in v.subviews) {
      if (![s isKindOfClass:[QIcon class]] || n >= 8) continue;
      QPop(s, d + 0.14 + 0.03 * n++);
    }
    i++;
  }
}

// ------------------------------------------------------------------ colours and type
NSColor *QC(unsigned rgb) {
  return [NSColor colorWithSRGBRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
NSFont *QF(CGFloat size, BOOL bold) {
  if (bold) return [NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
  return [NSFont systemFontOfSize:size];
}
NSFont *QFM(CGFloat size) { return [NSFont systemFontOfSize:size weight:NSFontWeightMedium]; }
// The heading typeface: the Mac's own system font, semibold, for headings, numbers and the score
// (no font is downloaded or put in the app).
NSFont *QSignFont(CGFloat size) { return [NSFont systemFontOfSize:size weight:NSFontWeightSemibold]; }

// The soft shadow under a page's top card (ink at 8%, 6 points down, well blurred), as in the
// Windows app. The card draws its own rounded plate, so the shadow follows its corners.
void QShadow(NSView *v) {
  v.wantsLayer = YES;
  NSShadow *s = [[NSShadow alloc] init];
  s.shadowColor = [QC(kQInk) colorWithAlphaComponent:0.08];
  s.shadowBlurRadius = 24;
  s.shadowOffset = NSMakeSize(0, -6);
  v.shadow = s;
}

NSColor *QStatusColor(NSString *s) {
  if ([s isEqualToString:@"pass"] || [s isEqualToString:@"done"]) return QC(kQGood);
  if ([s isEqualToString:@"warn"] || [s isEqualToString:@"attention"]) return QC(kQAttention);
  if ([s isEqualToString:@"fail"] || [s isEqualToString:@"failed"]) return QC(kQProblem);
  if ([s isEqualToString:@"info"] || [s isEqualToString:@"started"]) return QC(kQReady);
  if ([s isEqualToString:@"running"]) return QC(kQGreen);
  return QC(0x98A2B3);
}

// ------------------------------------------------------------------ line icons
// A small reader for the path data of SVG (M L H V C S Q T A Z, absolute and relative), so the
// icons are the mockups' own drawings, in a 24 x 24 box (y down).
static void ArcTo(NSBezierPath *p, double x1, double y1, double rx, double ry, double phiDeg, BOOL large, BOOL sweep, double x2, double y2) {
  if (rx == 0 || ry == 0 || (x1 == x2 && y1 == y2)) { [p lineToPoint:NSMakePoint(x2, y2)]; return; }
  rx = fabs(rx);
  ry = fabs(ry);
  double phi = phiDeg * M_PI / 180, cs = cos(phi), sn = sin(phi);
  double dx = (x1 - x2) / 2, dy = (y1 - y2) / 2;
  double x1p = cs * dx + sn * dy, y1p = -sn * dx + cs * dy;
  double lam = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
  if (lam > 1) { double s = sqrt(lam); rx *= s; ry *= s; }
  double num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p;
  double den = rx * rx * y1p * y1p + ry * ry * x1p * x1p;
  double co = den == 0 ? 0 : sqrt(MAX(0, num / den));
  if (large == sweep) co = -co;
  double cxp = co * rx * y1p / ry, cyp = -co * ry * x1p / rx;
  double cx = cs * cxp - sn * cyp + (x1 + x2) / 2, cy = sn * cxp + cs * cyp + (y1 + y2) / 2;
  double t1 = atan2((y1p - cyp) / ry, (x1p - cxp) / rx);
  double t2 = atan2((-y1p - cyp) / ry, (-x1p - cxp) / rx);
  double dt = t2 - t1;
  if (sweep && dt < 0) dt += 2 * M_PI;
  else if (!sweep && dt > 0) dt -= 2 * M_PI;
  NSBezierPath *u = [NSBezierPath bezierPath];
  [u moveToPoint:NSMakePoint(cos(t1), sin(t1))];
  [u appendBezierPathWithArcWithCenter:NSZeroPoint radius:1 startAngle:t1 * 180 / M_PI endAngle:(t1 + dt) * 180 / M_PI clockwise:dt < 0];
  NSAffineTransform *tr = [NSAffineTransform transform];
  [tr translateXBy:cx yBy:cy];
  [tr rotateByRadians:phi];
  [tr scaleXBy:rx yBy:ry];
  [u transformUsingAffineTransform:tr];
  for (NSInteger i = 1; i < u.elementCount; i++) {
    NSPoint q[3];
    NSBezierPathElement e = [u elementAtIndex:i associatedPoints:q];
    if (e == NSCurveToBezierPathElement) [p curveToPoint:q[2] controlPoint1:q[0] controlPoint2:q[1]];
    else if (e == NSLineToBezierPathElement) [p lineToPoint:q[0]];
  }
  [p lineToPoint:NSMakePoint(x2, y2)];
}

NSBezierPath *QSVGPath(NSString *d) {
  NSBezierPath *p = [NSBezierPath bezierPath];
  const char *s = d.UTF8String;
  if (!s) return p;
  double cx = 0, cy = 0, sx = 0, sy = 0, lcx = 0, lcy = 0;   // current, subpath start, last control
  char cmd = 0, last = 0;
  double v[7];
  while (*s) {
    while (*s == ' ' || *s == ',' || *s == '\n') s++;
    if (!*s) break;
    if (strchr("MmLlHhVvCcSsQqTtAaZz", *s)) { cmd = *s++; }
    else if (!cmd) break;
    if (cmd == 'Z' || cmd == 'z') { [p closePath]; cx = sx; cy = sy; last = cmd; cmd = 0; continue; }
    int need = strchr("HhVv", cmd) ? 1 : strchr("MmLlTt", cmd) ? 2 : strchr("SsQq", cmd) ? 4 : cmd == 'C' || cmd == 'c' ? 6 : 7;
    for (int i = 0; i < need; i++) {
      while (*s == ' ' || *s == ',' || *s == '\n') s++;
      char *end = NULL;
      if ((cmd == 'A' || cmd == 'a') && (i == 3 || i == 4) && (*s == '0' || *s == '1')) { v[i] = *s - '0'; s++; continue; }
      v[i] = strtod(s, &end);
      if (end == s) return p;
      s = end;
    }
    BOOL rel = cmd >= 'a';
    double ox = rel ? cx : 0, oy = rel ? cy : 0;
    switch (cmd) {
      case 'M': case 'm':
        cx = ox + v[0]; cy = oy + v[1]; sx = cx; sy = cy;
        [p moveToPoint:NSMakePoint(cx, cy)];
        cmd = rel ? 'l' : 'L';
        break;
      case 'L': case 'l': cx = ox + v[0]; cy = oy + v[1]; [p lineToPoint:NSMakePoint(cx, cy)]; break;
      case 'H': case 'h': cx = (rel ? cx : 0) + v[0]; [p lineToPoint:NSMakePoint(cx, cy)]; break;
      case 'V': case 'v': cy = (rel ? cy : 0) + v[0]; [p lineToPoint:NSMakePoint(cx, cy)]; break;
      case 'C': case 'c':
        lcx = ox + v[2]; lcy = oy + v[3];
        [p curveToPoint:NSMakePoint(ox + v[4], oy + v[5]) controlPoint1:NSMakePoint(ox + v[0], oy + v[1]) controlPoint2:NSMakePoint(lcx, lcy)];
        cx = ox + v[4]; cy = oy + v[5];
        break;
      case 'S': case 's': {
        double c1x = cx, c1y = cy;
        if (last && strchr("CcSs", last)) { c1x = 2 * cx - lcx; c1y = 2 * cy - lcy; }
        lcx = ox + v[0]; lcy = oy + v[1];
        [p curveToPoint:NSMakePoint(ox + v[2], oy + v[3]) controlPoint1:NSMakePoint(c1x, c1y) controlPoint2:NSMakePoint(lcx, lcy)];
        cx = ox + v[2]; cy = oy + v[3];
        break;
      }
      case 'Q': case 'q': case 'T': case 't': {
        double qx, qy, ex, ey;
        if (cmd == 'Q' || cmd == 'q') { qx = ox + v[0]; qy = oy + v[1]; ex = ox + v[2]; ey = oy + v[3]; }
        else { BOOL sm = last && strchr("QqTt", last); qx = sm ? 2 * cx - lcx : cx; qy = sm ? 2 * cy - lcy : cy; ex = ox + v[0]; ey = oy + v[1]; }
        [p curveToPoint:NSMakePoint(ex, ey) controlPoint1:NSMakePoint(cx + 2.0 / 3 * (qx - cx), cy + 2.0 / 3 * (qy - cy)) controlPoint2:NSMakePoint(ex + 2.0 / 3 * (qx - ex), ey + 2.0 / 3 * (qy - ey))];
        lcx = qx; lcy = qy; cx = ex; cy = ey;
        break;
      }
      case 'A': case 'a':
        ArcTo(p, cx, cy, v[0], v[1], v[2], v[3] != 0, v[4] != 0, ox + v[5], oy + v[6]);
        cx = ox + v[5]; cy = oy + v[6];
        break;
    }
    last = cmd;
  }
  return p;
}

// The icons, from the mockups (24 x 24, a 2 px line). "C cx cy r" is a circle, "R x y w h r" a
// rounded box, anything else is path data.
static NSDictionary *IconSpecs(void) {
  static NSDictionary *d;
  if (!d) d = @{
    @"home": @[@"M3 10.5 12 3l9 7.5", @"M5 9.5V21h14V9.5", @"M10 21v-6h4v6"],
    @"report": @[@"R 5 3 14 18 2", @"M9 8h6M9 12h6M9 16h4"],
    @"refresh": @[@"M20 11a8 8 0 0 0-14.9-3.5", @"M4 4v4h4", @"M4 13a8 8 0 0 0 14.9 3.5", @"M20 20v-4h-4"],
    @"clock": @[@"C 12 12 9", @"M12 7v5l3 2"],
    @"sliders": @[@"M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1", @"C 15 6 2", @"C 9 12 2", @"C 17 18 2"],
    @"lock": @[@"R 5 11 14 10 2", @"M8 11V8a4 4 0 0 1 8 0v3"],
    @"key": @[@"C 8 15 4", @"M10.8 12.2 20 3", @"M16.5 6.5l2.5 2.5", @"M14 9l2 2"],
    @"monitor": @[@"R 3 4 18 12 2", @"M8 20h8M12 16v4"],
    @"laptop": @[@"R 4 5 16 11 2", @"M2 19.5h20"],
    @"grid": @[@"R 4 4 7 7 1.5", @"R 13 4 7 7 1.5", @"R 4 13 7 7 1.5", @"R 13 13 7 7 1.5"],
    @"shield": @[@"M12 3l8 3v6c0 4.5-3.4 8.2-8 9-4.6-.8-8-4.5-8-9V6z"],
    @"drive": @[@"R 3 13 18 7 2", @"M5 13l2.5-8h9L19 13", @"M16 16.5h.01"],
    @"globe": @[@"C 12 12 9", @"M3 12h18M12 3c2.5 2.7 3.5 5.7 3.5 9s-1 6.3-3.5 9c-2.5-2.7-3.5-5.7-3.5-9S9.5 5.7 12 3z"],
    @"user": @[@"C 12 8 4", @"M4 21a8 8 0 0 1 16 0"],
    @"archive": @[@"R 3 4 18 5 1.5", @"M5 9v10a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V9", @"M10 13h4"],
    @"box": @[@"M12 3l8 4.5v9L12 21l-8-4.5v-9z", @"M4 7.5l8 4.5 8-4.5M12 12v9"],
    @"chevron": @[@"M9 6l6 6-6 6"],
    @"chevrondown": @[@"M6 9l6 6 6-6"],
    @"back": @[@"M15 6l-6 6 6 6"],
    @"arrow": @[@"M5 12h14M13 6l6 6-6 6"],
    @"bell": @[@"M6 16v-5a6 6 0 0 1 12 0v5l2 2H4z", @"M10 21h4"],
    @"restart": @[@"M4 12a8 8 0 1 0 2.3-5.7", @"M4 4v4h4"],
    @"info": @[@"C 12 12 9", @"M12 11v5", @"M12 7.5v.01"],
    @"ruler": @[@"R 2.5 8 19 8 1.5", @"M6.5 8v3M10.5 8v4.5M14.5 8v3M18.5 8v4.5"],
    @"words": @[@"R 3 5 8 5 1.5", @"R 13 5 8 5 1.5", @"R 3 14 11 5 1.5", @"R 16 14 5 5 1.5"],
    @"safe": @[@"R 3 4 18 15 2", @"C 12 11.5 3.5", @"M12 8v1M7 19v2M17 19v2"],
    @"phone": @[@"R 7 2 10 20 2", @"M9.5 12l2 2 3.5-4"],
    @"eyeoff": @[@"M3 12s3.5-6.5 9-6.5 9 6.5 9 6.5-3.5 6.5-9 6.5S3 12 3 12z", @"C 12 12 2.5", @"M4 20 20 4"],
    @"nouser": @[@"C 10 8 4", @"M3 20.5a7 7 0 0 1 14 0", @"M17 4l4 4M21 4l-4 4"],
    // the Scam safety lessons (apps/shared/LESSONS.md); phoneCall and keyLoop are its "phone" and
    // "key", kept apart from the phone and key above
    @"shieldCheck": @[@"M12 3 L20 6 V12 C20 16.5 16.6 20.2 12 21 C7.4 20.2 4 16.5 4 12 V6 Z M8.5 12 L11 14.5 L15.5 10"],
    @"sparkle": @[@"M12 3 L13.8 8.2 L19 10 L13.8 11.8 L12 17 L10.2 11.8 L5 10 L10.2 8.2 Z M19 15 L19.7 17.3 L22 18 L19.7 18.7 L19 21 L18.3 18.7 L16 18 L18.3 17.3 Z"],
    @"phoneCall": @[@"M6 3 H9 L11 8 L8.5 9.5 A12 12 0 0 0 14.5 15.5 L16 13 L21 15 V18 A3 3 0 0 1 18 21 A15 15 0 0 1 3 6 A3 3 0 0 1 6 3 Z"],
    @"video": @[@"M4 7 H14 A2 2 0 0 1 16 9 V15 A2 2 0 0 1 14 17 H4 A2 2 0 0 1 2 15 V9 A2 2 0 0 1 4 7 Z M16 10.5 L22 7 V17 L16 13.5"],
    @"mail": @[@"M4 5 H20 A1 1 0 0 1 21 6 V18 A1 1 0 0 1 20 19 H4 A1 1 0 0 1 3 18 V6 A1 1 0 0 1 4 5 Z M3.5 6 L12 13 L20.5 6"],
    @"chat": @[@"M5 4 H19 A2 2 0 0 1 21 6 V15 A2 2 0 0 1 19 17 H10 L6 20.5 V17 H5 A2 2 0 0 1 3 15 V6 A2 2 0 0 1 5 4 Z"],
    @"bank": @[@"M3 9 L12 4 L21 9 Z M5 10 V17 M9.5 10 V17 M14.5 10 V17 M19 10 V17 M3 20 H21"],
    @"warning": @[@"M12 3.5 L22 20 H2 Z M12 10 V14 M12 17 V17.01"],
    @"keyLoop": @[@"M4 15 A4 4 0 1 0 12 15 A4 4 0 1 0 4 15 Z M11 12 L20 3 M16 7 L19 10 M18.5 4.5 L21 7"],
    @"help": @[@"M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 Z M8.5 12 A3.5 3.5 0 1 0 15.5 12 A3.5 3.5 0 1 0 8.5 12 Z M5.6 5.6 L9.5 9.5 M14.5 14.5 L18.4 18.4 M18.4 5.6 L14.5 9.5 M9.5 14.5 L5.6 18.4"],
    @"bulb": @[@"M9 18 H15 M10 21 H14 M12 3 A6 6 0 0 0 8 13.5 C8.6 14.1 9 14.9 9 16 H15 C15 14.9 15.4 14.1 16 13.5 A6 6 0 0 0 12 3 Z"]
  };
  return d;
}

void QStrokeIcon(NSString *name, NSRect r, NSColor *c, CGFloat lineWidth) {
  NSArray *spec = IconSpecs()[name ?: @""];
  if (!spec) return;
  CGFloat k = MIN(r.size.width, r.size.height) / 24.0;
  NSAffineTransform *tr = [NSAffineTransform transform];
  [tr translateXBy:r.origin.x yBy:r.origin.y];
  [tr scaleBy:k];
  NSBezierPath *all = [NSBezierPath bezierPath];
  for (NSString *s in spec) {
    NSArray *n = [s componentsSeparatedByString:@" "];
    if ([s hasPrefix:@"C "] && n.count == 4) {
      double x = [n[1] doubleValue], y = [n[2] doubleValue], rr = [n[3] doubleValue];
      [all appendBezierPathWithOvalInRect:NSMakeRect(x - rr, y - rr, rr * 2, rr * 2)];
    } else if ([s hasPrefix:@"R "] && n.count == 6) {
      [all appendBezierPathWithRoundedRect:NSMakeRect([n[1] doubleValue], [n[2] doubleValue], [n[3] doubleValue], [n[4] doubleValue]) xRadius:[n[5] doubleValue] yRadius:[n[5] doubleValue]];
    } else [all appendBezierPath:QSVGPath(s)];
  }
  [all transformUsingAffineTransform:tr];
  all.lineWidth = lineWidth * k;
  all.lineCapStyle = NSRoundLineCapStyle;
  all.lineJoinStyle = NSRoundLineJoinStyle;
  [c setStroke];
  [all stroke];
}

@implementation QLineIcon
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r { QStrokeIcon(_name, self.bounds, _color ?: QC(kQInk), _lineWidth > 0 ? _lineWidth : 2); }
@end

QLineIcon *QMakeLineIcon(NSView *parent, NSString *name, unsigned color, CGFloat x, CGFloat y, CGFloat size) {
  QLineIcon *i = [[QLineIcon alloc] initWithFrame:NSMakeRect(x, y, size, size)];
  i.name = name;
  i.color = QC(color);
  [parent addSubview:i];
  return i;
}

// ------------------------------------------------------------------ cards, pills, tiles
@implementation QFlip
- (BOOL)isFlipped { return YES; }
@end

// The colour of an edge: C, or a darker grey when the Mac is set to increase contrast (System Settings >
// Accessibility > Display).
static NSColor *Edge(NSColor *c) { return [NSWorkspace sharedWorkspace].accessibilityDisplayShouldIncreaseContrast ? QC(kQText4) : c; }

@implementation QCard
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  _fill = [NSColor whiteColor];
  _border = QC(kQLine);
  _radius = 16;
  return self;
}
- (void)drawRect:(NSRect)r {
  // (inset half a point only for a border, so a thin rule of 1 point is still drawn)
  NSRect b = _border ? NSInsetRect(self.bounds, 0.5, 0.5) : self.bounds;
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:b xRadius:_radius yRadius:_radius];
  if (_fill) { [_fill setFill]; [p fill]; }
  if (_border) { [Edge(_border) setStroke]; p.lineWidth = 1; [p stroke]; }
}
@end

@implementation QContent
- (void)resizeSubviewsWithOldSize:(NSSize)o { if (_onLayout) _onLayout(); }
- (void)drawRect:(NSRect)r { [QC(kQPaper) setFill]; NSRectFill(r); }
@end

QCard *QMakeCard(NSView *parent, CGFloat y, CGFloat w, unsigned fill, unsigned border) {
  QCard *c = [[QCard alloc] initWithFrame:NSMakeRect(0, y, w, 40)];
  c.fill = fill == 0xFFFFFFFF ? nil : QC(fill);
  c.border = border == 0xFFFFFFFF ? nil : QC(border);
  [parent addSubview:c];
  return c;
}

// A card whose rows reach its edges: what is inside is clipped to its rounded corners.
QCard *QMakeListCard(NSView *parent, CGFloat y, CGFloat w) {
  QCard *c = QMakeCard(parent, y, w, 0xFFFFFF, kQLine);
  c.wantsLayer = YES;
  c.layer.cornerRadius = 16;
  c.layer.masksToBounds = YES;
  return c;
}

// The border of a list card, drawn over its rows (which reach its edges), so it is never cut.
@interface QBorder : QCard
@end
@implementation QBorder
- (NSView *)hitTest:(NSPoint)p { return nil; }
@end
void QFinishListCard(QCard *c, CGFloat h) {
  NSRect f = c.frame;
  c.frame = NSMakeRect(f.origin.x, f.origin.y, f.size.width, h);
  QBorder *b = [[QBorder alloc] initWithFrame:c.bounds];
  b.fill = nil;
  b.border = QC(kQLine);
  b.radius = c.radius;
  [c addSubview:b];
}

// ------------------------------------------------------------------ the keyboard
// With the Mac's keyboard navigation on, Tab reaches every button, page name and row: Space or Return
// press it, and a teal ring shows where the keyboard is (as on the lessons' buttons). A click never takes
// the keyboard, so a box being typed in keeps it.
static BOOL ByMouse(void) { NSEventType t = NSApp.currentEvent.type; return t == NSEventTypeLeftMouseDown || t == NSEventTypeLeftMouseUp; }
static BOOL PressKey(NSEvent *e) { return [@[@" ", @"\r", @"\x03"] containsObject:e.charactersIgnoringModifiers ?: @""]; }
// Is the pointer over V? One that scrolls away from under it is not told that it left: updateTrackingAreas asks.
static BOOL PointerOver(NSView *v) { return v.window && NSPointInRect([v convertPoint:v.window.mouseLocationOutsideOfEventStream fromView:nil], NSIntersectionRect(v.bounds, v.visibleRect)); }
// The ring, IN from the edges B; on teal with a white line inside it.
static void KeyRing(NSRect b, CGFloat in, CGFloat rad, BOOL onTeal) {
  NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, in, in) xRadius:rad yRadius:rad];
  ring.lineWidth = 2;
  [QC(kQGreen) setStroke];
  [ring stroke];
  if (!onTeal) return;
  ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, in + 2.5, in + 2.5) xRadius:rad - 3 yRadius:rad - 3];
  ring.lineWidth = 1.5;
  [[NSColor whiteColor] setStroke];
  [ring stroke];
}

// What VoiceOver reads of a row that is a button: the words and marks in V, each with its place in ROW. (Never
// ask a plain view for its label: the Mac then gives VoiceOver no name at all for the row.)
static void RowWords(NSView *v, NSView *row, NSMutableArray *to) {
  for (NSView *x in v.subviews) {
    if (x.hidden) continue;
    NSString *s = [x isKindOfClass:[NSTextField class]] ? ((NSTextField *)x).stringValue : x.isAccessibilityElement ? x.accessibilityLabel : nil;
    if (s.length) { NSPoint p = [x convertPoint:NSZeroPoint toView:row]; [to addObject:@[@(p.x), @(p.y), s]]; }
    RowWords(x, row, to);
  }
}

// A row of a list card: a line above it (but the first), and, when it does something, the soft
// panel colour under the pointer and a click anywhere on it. It is then a button for the keyboard and
// for VoiceOver too, which reads its words from the left.
@implementation QRow {
  NSTrackingArea *_ta;
  BOOL _hover, _ring;
}
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  self.radius = 0;
  self.border = nil;
  self.fill = [NSColor whiteColor];
  return self;
}
- (void)updateTrackingAreas {
  if (_ta) [self removeTrackingArea:_ta];
  _ta = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil];
  [self addTrackingArea:_ta];
  if (_hover && !PointerOver(self)) { _hover = NO; [self setNeedsDisplay:YES]; }
  [super updateTrackingAreas];
}
- (void)mouseEntered:(NSEvent *)e { _hover = self.action != NULL; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)e { _hover = NO; [self setNeedsDisplay:YES]; }
- (NSView *)hitTest:(NSPoint)p {
  NSView *v = [super hitTest:p];
  if (!self.action || !v) return v;
  return [v isKindOfClass:[NSControl class]] && ![v isKindOfClass:[NSTextField class]] ? v : self;
}
- (void)mouseDown:(NSEvent *)e {}
- (void)mouseUp:(NSEvent *)e {
  NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
  if (NSPointInRect(p, self.bounds)) [self accessibilityPerformPress];
}
- (void)resetCursorRects { if (self.action) [self addCursorRect:self.bounds cursor:[NSCursor pointingHandCursor]]; }
- (BOOL)acceptsFirstResponder { return self.action && !ByMouse(); }
- (BOOL)canBecomeKeyView { return NSApp.isFullKeyboardAccessEnabled && [super canBecomeKeyView]; }   // (as the Mac does for a button)
- (BOOL)becomeFirstResponder { _ring = !ByMouse(); [self setNeedsDisplay:YES]; return YES; }
- (BOOL)resignFirstResponder { _ring = NO; [self setNeedsDisplay:YES]; return YES; }
- (void)keyDown:(NSEvent *)e {
  if (!self.action || !PressKey(e)) [super keyDown:e];
  else if (!e.isARepeat) [self accessibilityPerformPress];
}
- (BOOL)isAccessibilityElement { return self.action != NULL; }
- (NSAccessibilityRole)accessibilityRole { return self.action ? NSAccessibilityButtonRole : [super accessibilityRole]; }
- (NSArray *)accessibilityChildren { return self.action ? @[] : [super accessibilityChildren]; }
- (NSString *)accessibilityLabel {
  if (!self.action) return nil;
  NSMutableArray *a = [NSMutableArray array], *w = [NSMutableArray array];
  RowWords(self, self, a);
  [a sortUsingComparator:^NSComparisonResult(NSArray *p, NSArray *q) { NSComparisonResult c = [p[0] compare:q[0]]; return c ? c : [p[1] compare:q[1]]; }];
  for (NSArray *x in a) [w addObject:x[2]];
  if (self.state.length) [w addObject:self.state];
  return [w componentsJoinedByString:@", "];
}
- (BOOL)accessibilityPerformPress { return self.action && [NSApp sendAction:self.action to:self.target from:self]; }
- (void)drawRect:(NSRect)r {
  if (self.radius > 0) {   // a whole card that is a button (Home's training tiles)
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:self.radius yRadius:self.radius];
    [(_hover ? QC(kQSoft) : (self.fill ?: [NSColor whiteColor])) setFill];
    [p fill];
    if (self.border) { [(_hover ? QC(0x98A2B3) : Edge(self.border)) setStroke]; p.lineWidth = 1; [p stroke]; }
    if (_ring) KeyRing(self.bounds, 1, self.radius, NO);
    return;
  }
  [(_hover ? QC(kQSoft) : (self.fill ?: [NSColor whiteColor])) setFill];
  NSRectFill(self.bounds);
  if (self.topRule) { [QC(kQRule) setFill]; NSRectFill(NSMakeRect(0, 0, self.bounds.size.width, 1)); }
  if (_ring) KeyRing(self.bounds, 3, 13, NO);   // (inside the card's rounded corners)
}
@end

QRow *QMakeRow(NSView *parent, CGFloat y, CGFloat h, BOOL rule, id target, SEL action, NSInteger tag) {
  QRow *r = [[QRow alloc] initWithFrame:NSMakeRect(0, y, parent.bounds.size.width, h)];
  r.topRule = rule;
  r.target = target;
  r.action = action;
  r.rowTag = tag;
  [parent addSubview:r];
  return r;
}

// The "What to do" box: paper, rounded, "What to do:" in teal, then the step.
CGFloat QWhatToDo(NSView *parent, NSString *lead, NSString *text, CGFloat x, CGFloat y, CGFloat w) {
  QCard *a = QMakeCard(parent, y, w, kQPaper, 0xFFFFFFFF);
  a.radius = 10;
  NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:[lead stringByAppendingString:@" "] attributes:@{NSFontAttributeName: QF(15, YES), NSForegroundColorAttributeName: QC(kQGreen)}];
  [s appendAttributedString:[[NSAttributedString alloc] initWithString:text ?: @"" attributes:@{NSFontAttributeName: QF(15, NO), NSForegroundColorAttributeName: QC(kQInk)}]];
  NSTextField *t = QAttrText(a, s, 16, 12, w - 32);
  a.frame = NSMakeRect(x, y, w, NSMaxY(t.frame) + 12);
  return NSMaxY(a.frame);
}

// A thin line between the rows of a card.
void QMakeRule(NSView *parent, CGFloat x, CGFloat y, CGFloat w) {
  QCard *l = QMakeCard(parent, y, w, kQRule, 0xFFFFFFFF);
  l.radius = 0;
  l.frame = NSMakeRect(x, y, w, 1);
}

static NSArray *PillColors(NSString *k) {
  if ([k isEqualToString:@"good"]) return @[@0xECFDF3, @0x067647];
  if ([k isEqualToString:@"attention"]) return @[@0xFEF0C7, @0x93370D];
  if ([k isEqualToString:@"problem"]) return @[@0xFEE4E2, @0x9F1F14];
  if ([k isEqualToString:@"ready"]) return @[@0xE6EEF9, @0x1D4F91];
  return @[@0xEAECF0, @0x475467];
}

// A rounded label: good, attention, problem, ready or neutral (anything else).
QCard *QMakePill(NSView *parent, NSString *text, NSString *kind, CGFloat x, CGFloat y, CGFloat size) {
  NSArray *c = PillColors(kind);
  NSFont *f = QF(size, YES);
  CGFloat w = ceil([text ?: @"" sizeWithAttributes:@{NSFontAttributeName: f}].width) + size * 1.6, h = ceil(size * 1.85);
  QCard *p = QMakeCard(parent, y, w, [c[0] unsignedIntValue], 0xFFFFFFFF);
  p.frame = NSMakeRect(x, y, w, h);
  p.radius = h / 2;
  NSTextField *t = QLine(p, text, f, QC([c[1] unsignedIntValue]), 0, 0, w, NSTextAlignmentCenter);
  t.frame = NSMakeRect(0, floor((h - t.frame.size.height) / 2), w, t.frame.size.height);
  return p;
}

static NSArray *TileColors(NSString *k) {
  if ([k isEqualToString:@"blue"]) return @[@0xE6EEF9, @0x1D4F91];
  if ([k isEqualToString:@"amber"]) return @[@0xFEF0C7, @0x93370D];
  if ([k isEqualToString:@"amberstrong"]) return @[@0xFEDF89, @0x93370D];
  if ([k isEqualToString:@"grey"]) return @[@0xF2F4F7, @0x475467];
  if ([k isEqualToString:@"red"]) return @[@0xFEE4E2, @0x9F1F14];
  return @[@0xF2F4F7, @0x344054];   // green: the plain tile, grey with an ink icon
}

// A status as a word, as the Windows app says it: Good, Needs a look, To fix, Update ready, Good to
// know; Not known for anything else (a part that could not be checked).
NSString *QStatusWord(NSString *s) {
  if ([s isEqualToString:@"pass"] || [s isEqualToString:@"done"]) return @"Good";
  if ([s isEqualToString:@"warn"] || [s isEqualToString:@"attention"]) return @"Needs a look";
  if ([s isEqualToString:@"fail"] || [s isEqualToString:@"failed"]) return @"To fix";
  if ([s isEqualToString:@"started"] || [s isEqualToString:@"ready"]) return @"Update ready";
  return [s isEqualToString:@"info"] ? @"Good to know" : @"Not known";
}
// That word on a pill.
QCard *QMakeStatusChip(NSView *parent, NSString *status, CGFloat x, CGFloat y) {
  NSString *w = QStatusWord(status);
  NSDictionary *kinds = @{@"Good": @"good", @"Needs a look": @"attention", @"To fix": @"problem", @"Update ready": @"ready"};
  return QMakePill(parent, w, kinds[w] ?: @"neutral", x, y, 12);
}

// A square tile with a line icon on it (green: the plain grey one, blue, amber, amberstrong, grey or red).
QCard *QMakeTile(NSView *parent, NSString *icon, NSString *kind, CGFloat x, CGFloat y, CGFloat size) {
  NSArray *c = TileColors(kind);
  QCard *t = QMakeCard(parent, y, size, [c[0] unsignedIntValue], 0xFFFFFFFF);
  t.frame = NSMakeRect(x, y, size, size);
  t.radius = size / 4;
  CGFloat s = round(size / 2);
  QMakeLineIcon(t, icon, [c[1] unsignedIntValue], round((size - s) / 2), round((size - s) / 2), s);
  return t;
}

// ------------------------------------------------------------------ buttons
@implementation QButton {
  BOOL _hover, _ring;
  NSTrackingArea *_ta;
}
- (void)updateTrackingAreas {
  if (_ta) [self removeTrackingArea:_ta];
  _ta = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil];
  [self addTrackingArea:_ta];
  if (_hover && !PointerOver(self)) { _hover = NO; [self setNeedsDisplay:YES]; }
  [super updateTrackingAreas];
}
- (void)mouseEntered:(NSEvent *)e { _hover = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)e { _hover = NO; [self setNeedsDisplay:YES]; }
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  self.bordered = NO;
  self.buttonType = NSButtonTypeMomentaryPushIn;
  self.focusRingType = NSFocusRingTypeNone;
  return self;
}
- (void)drawRect:(NSRect)r {
  BOOL on = self.isEnabled, down = self.isHighlighted, hov = _hover && on && !down;
  NSColor *fill, *text, *stroke = nil;
  if (_style == 0 || _style == 3) { fill = down ? QC(0x134E4A) : hov ? QC(kQDeep) : QC(kQGreen); text = [NSColor whiteColor]; }
  else {
    fill = down ? QC(0xF2F4F7) : hov ? QC(kQSoft) : [NSColor whiteColor];
    text = _style == 2 ? QC(0x9F1F14) : QC(kQInk);
    stroke = Edge(hov ? QC(0xC2C8D0) : QC(0xD0D5DD));
  }
  CGFloat rad = _style == 3 ? 12 : 10;
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:rad yRadius:rad];
  [[fill colorWithAlphaComponent:fill.alphaComponent * (on ? 1 : 0.45)] setFill];
  [p fill];
  if (stroke) { [[stroke colorWithAlphaComponent:stroke.alphaComponent * (on ? 1 : 0.6)] setStroke]; [p stroke]; }
  if (_ring) KeyRing(self.bounds, 1, rad, !stroke);
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.alignment = NSTextAlignmentCenter;
  NSDictionary *at = @{NSFontAttributeName: QF(_style == 3 ? 17 : 14, YES), NSForegroundColorAttributeName: [text colorWithAlphaComponent:on ? 1 : 0.55], NSParagraphStyleAttributeName: ps};
  NSSize ts = [self.title sizeWithAttributes:at];
  if (_icon.length) {   // the icon, then the title, together in the middle
    CGFloat iw = 20, gap = 10, x = floor((self.bounds.size.width - iw - gap - ts.width) / 2);
    QStrokeIcon(_icon, NSMakeRect(x, floor((self.bounds.size.height - iw) / 2), iw, iw), [text colorWithAlphaComponent:on ? 1 : 0.55], 2.2);
    [self.title drawInRect:NSMakeRect(x + iw + gap, (self.bounds.size.height - ts.height) / 2, ts.width + 2, ts.height) withAttributes:at];
    return;
  }
  [self.title drawInRect:NSMakeRect(0, (self.bounds.size.height - ts.height) / 2, self.bounds.size.width, ts.height) withAttributes:at];
}
- (BOOL)acceptsFirstResponder { return self.isEnabled && !ByMouse(); }
- (BOOL)becomeFirstResponder { _ring = !ByMouse(); [self setNeedsDisplay:YES]; return [super becomeFirstResponder]; }
- (BOOL)resignFirstResponder { _ring = NO; [self setNeedsDisplay:YES]; return [super resignFirstResponder]; }
- (void)keyDown:(NSEvent *)e {
  if (!PressKey(e)) [super keyDown:e];
  else if (!e.isARepeat) [self performClick:nil];
}
@end

CGFloat QBtnWidth(NSString *title) { return MAX(84, ceil([title sizeWithAttributes:@{NSFontAttributeName: QF(14, YES)}].width) + 40); }

QButton *QBtn(NSView *parent, NSString *title, NSInteger style, id target, SEL action, CGFloat x, CGFloat y) {
  QButton *b = [[QButton alloc] initWithFrame:NSZeroRect];
  b.style = style;
  b.title = title;
  b.target = target;
  b.action = action;
  b.frame = NSMakeRect(x, y, QBtnWidth(title), kQBtnH);
  [parent addSubview:b];
  return b;
}

// ------------------------------------------------------------------ status dots
// A dot that says how something is, by colour and by shape: a tick (good), "!" (needs your
// attention), a cross (problem), an arrow (ready, started), an i (to know); a grey ring while
// waiting, and a turning green arc while it runs.
@implementation QIcon {
  NSTimer *_turn;
  double _angle;
}
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  _drawn = 1;
  return self;
}
- (void)setDrawn:(double)d { _drawn = d; [self setNeedsDisplay:YES]; }
// The dot pops, then its tick (or cross) is drawn in, as if by a pen.
- (void)drawInAfter:(double)delay {
  if (!QMotion()) return;
  QPop(self, delay);
  __weak QIcon *me = self;
  QTween(self, @"draw", 0.4, delay + 0.12, nil, ^(double t) { me.drawn = t; }, nil);
}
- (void)turn {
  BOOL run = [_kind isEqualToString:@"running"] && self.window && QMotion();
  if (run && !_turn) {
    __weak QIcon *me = self;
    _turn = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *t) {
      QIcon *x = me;
      if (!x || !x.window) { [t invalidate]; return; }
      x->_angle = fmod(CACurrentMediaTime() * 300.0, 360.0);
      [x setNeedsDisplay:YES];
    }];
    [[NSRunLoop currentRunLoop] addTimer:_turn forMode:NSRunLoopCommonModes];
  } else if (!run && _turn) {
    [_turn invalidate];
    _turn = nil;
  }
}
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; [self turn]; }
- (void)setKind:(NSString *)k {
  _kind = [k copy];
  [self turn];
  [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)r {
  NSString *k = _kind ?: @"pending";
  NSRect b = self.bounds;
  CGFloat s = MIN(b.size.width, b.size.height), cx = NSMidX(b), cy = NSMidY(b);
  if ([k isEqualToString:@"running"]) {
    NSAffineTransform *tr = [NSAffineTransform transform];
    [tr translateXBy:cx yBy:cy];
    [tr rotateByDegrees:_angle];
    [tr translateXBy:-cx yBy:-cy];
    [NSGraphicsContext saveGraphicsState];
    [tr concat];
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(b, s * 0.14, s * 0.14)];
    ring.lineWidth = MAX(2, s * 0.1);
    [QC(0xD5EDE8) setStroke];
    [ring stroke];
    NSBezierPath *arc = [NSBezierPath bezierPath];
    [arc appendBezierPathWithArcWithCenter:NSMakePoint(cx, cy) radius:s / 2 - s * 0.14 startAngle:-90 endAngle:90 clockwise:NO];
    arc.lineWidth = MAX(2, s * 0.1);
    arc.lineCapStyle = NSRoundLineCapStyle;
    [QC(kQGreen) setStroke];
    [arc stroke];
    [NSGraphicsContext restoreGraphicsState];
    return;
  }
  NSRect disc = NSMakeRect(cx - s / 2, cy - s / 2, s, s);
  if ([k isEqualToString:@"pending"]) {
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(disc, s * 0.06 + 0.5, s * 0.06 + 0.5)];
    ring.lineWidth = MAX(1.5, s * 0.1);
    [QC(0x98A2B3) setStroke];
    [ring stroke];
    return;
  }
  [QStatusColor(k) setFill];
  [[NSBezierPath bezierPathWithOvalInRect:disc] fill];
  // the mark: the mockups' 12-in-20 glyph, a 3 px line in a 24 box
  CGFloat g = s * 0.6, ox = cx - g / 2, oy = cy - g / 2, u = g / 24;
  NSPoint (^P)(double, double) = ^NSPoint(double x, double y) { return NSMakePoint(ox + x * u, oy + y * u); };
  NSBezierPath *m = [NSBezierPath bezierPath];
  m.lineWidth = MAX(1.6, 3 * u);
  m.lineCapStyle = NSRoundLineCapStyle;
  m.lineJoinStyle = NSRoundLineJoinStyle;
  if ([k isEqualToString:@"pass"] || [k isEqualToString:@"done"]) {
    // drawn in part while it is being drawn in: the short stroke, then the long one
    NSPoint a = P(5, 12.5), b2 = P(9.5, 17), c = P(19, 7.5);
    double l1 = hypot(b2.x - a.x, b2.y - a.y), l2 = hypot(c.x - b2.x, c.y - b2.y), len = (l1 + l2) * MAX(0, MIN(1, _drawn));
    if (len <= 0) return;
    [m moveToPoint:a];
    if (len <= l1) [m lineToPoint:NSMakePoint(a.x + (b2.x - a.x) * len / l1, a.y + (b2.y - a.y) * len / l1)];
    else {
      [m lineToPoint:b2];
      double q = (len - l1) / l2;
      [m lineToPoint:NSMakePoint(b2.x + (c.x - b2.x) * q, b2.y + (c.y - b2.y) * q)];
    }
  } else if ([k isEqualToString:@"fail"] || [k isEqualToString:@"failed"]) {
    [m moveToPoint:P(7, 7)]; [m lineToPoint:P(17, 17)];
    [m moveToPoint:P(17, 7)]; [m lineToPoint:P(7, 17)];
  } else if ([k isEqualToString:@"warn"] || [k isEqualToString:@"attention"]) {
    [m moveToPoint:P(12, 6)]; [m lineToPoint:P(12, 13)];
    [m moveToPoint:P(12, 17.5)]; [m lineToPoint:P(12, 17.6)];
  } else if ([k isEqualToString:@"skipped"]) {
    [m moveToPoint:P(7, 12)]; [m lineToPoint:P(17, 12)];
  } else if ([k isEqualToString:@"started"]) {
    [m moveToPoint:P(6, 12)]; [m lineToPoint:P(18, 12)];
    [m moveToPoint:P(13, 7)]; [m lineToPoint:P(18, 12)]; [m lineToPoint:P(13, 17)];
  } else if ([k isEqualToString:@"ready"]) {
    [m moveToPoint:P(12, 5)]; [m lineToPoint:P(12, 15)];
    [m moveToPoint:P(7.5, 11)]; [m lineToPoint:P(12, 15.5)]; [m lineToPoint:P(16.5, 11)];
  } else {   // info, unknown: an i
    [m moveToPoint:P(12, 6.5)]; [m lineToPoint:P(12, 6.6)];
    [m moveToPoint:P(12, 11)]; [m lineToPoint:P(12, 18)];
  }
  [[NSColor whiteColor] setStroke];
  [m stroke];
}
@end

QIcon *QMakeIcon(NSView *parent, NSString *kind, CGFloat x, CGFloat y, CGFloat size) {
  QIcon *i = [[QIcon alloc] initWithFrame:NSMakeRect(x, y, size, size)];
  i.kind = kind;
  [parent addSubview:i];
  return i;
}

// ------------------------------------------------------------------ switch
// A check box that looks like a switch: a click, Space and VoiceOver all change it. Its title is not drawn:
// it is its name for VoiceOver.
@implementation QSwitch
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  self.buttonType = NSButtonTypeSwitch;
  self.title = @"";
  return self;
}
- (BOOL)on { return self.state != 0; }
- (void)setOn:(BOOL)on { self.state = on; }
- (void)drawRect:(NSRect)r {
  BOOL on = self.on;
  NSRect b = NSInsetRect(self.bounds, 1, 1);
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:b xRadius:b.size.height / 2 yRadius:b.size.height / 2];
  [(on ? QC(kQGreen) : QC(0xD0D5DD)) setFill];
  [p fill];
  if (!on) {   // an edge, so that it is easy to see on white
    [QC(kQFaint) setStroke];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:b.size.height / 2 yRadius:b.size.height / 2] stroke];
  }
  CGFloat d = b.size.height - 6;
  NSRect knob = NSMakeRect(on ? NSMaxX(b) - d - 3 : b.origin.x + 3, b.origin.y + 3, d, d);
  [NSGraphicsContext saveGraphicsState];
  NSShadow *sh = [[NSShadow alloc] init];
  sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.25];
  sh.shadowBlurRadius = 2;
  sh.shadowOffset = NSMakeSize(0, -1);
  [sh set];
  [[NSColor whiteColor] setFill];
  [[NSBezierPath bezierPathWithOvalInRect:knob] fill];
  [NSGraphicsContext restoreGraphicsState];
}
- (BOOL)acceptsFirstResponder { return self.isEnabled && !ByMouse(); }
- (NSRect)focusRingMaskBounds { return self.bounds; }
- (void)drawFocusRingMask { [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:self.bounds.size.height / 2 yRadius:self.bounds.size.height / 2] fill]; }
@end

// ------------------------------------------------------------------ choices
// The choices OPTS (each @[word, colour of the word when it is chosen]), number CHOSEN on, up to RIGHT.
QChoices *QMakeChoices(NSView *parent, NSArray *opts, NSInteger chosen, CGFloat right, CGFloat y) {
  QChoices *c = [[QChoices alloc] initWithFrame:NSMakeRect(right - 160, y, 160, 32)];
  c.segmentCount = (NSInteger)opts.count;
  NSMutableArray *names = [NSMutableArray array], *tints = [NSMutableArray array];
  for (NSArray *o in opts) { [c setLabel:o[0] forSegment:(NSInteger)names.count]; [names addObject:o[0]]; [tints addObject:o[1]]; }
  c.names = names;
  c.tints = tints;
  c.selectedSegment = chosen;
  [c fit];
  [parent addSubview:c];
  return c;
}
void QTestPick(QChoices *c, NSInteger k) {
  if (![c isKindOfClass:[QChoices class]] || k < 0 || k >= c.segmentCount) return;
  CGFloat x = c.qstyle == 0 ? 3 : 0;
  for (NSInteger j = 0; j < k; j++) x += [c widthForSegment:j] + (c.qstyle == 1 ? 6 : 0);
  NSPoint p = [c convertPoint:NSMakePoint(x + [c widthForSegment:k] / 2, NSMidY(c.bounds)) toView:nil];
  [c mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:p modifierFlags:0 timestamp:0 windowNumber:c.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
}
@implementation QChoices {
  NSInteger _hover;
  NSTrackingArea *_track;
}
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  _hover = -1;
  self.trackingMode = NSSegmentSwitchTrackingSelectOne;
  return self;
}
- (BOOL)wantsUpdateLayer { return NO; }
- (NSFont *)nameFont { return _qstyle == 1 ? QF(14, YES) : QF(13, YES); }
- (CGFloat)chipW:(NSInteger)k {
  NSString *c = k < (NSInteger)_counts.count ? [_counts[k] description] : @"";
  return c.length ? ceil(QLabelW(c, QF(12, YES))) + 14 : 0;
}
- (CGFloat)segW:(NSInteger)k {
  NSString *n = k < (NSInteger)_names.count ? _names[k] : @"";
  CGFloat t = ceil([n sizeWithAttributes:@{NSFontAttributeName: [self nameFont]}].width);
  if (_qstyle == 1) { CGFloat c = [self chipW:k]; return 24 + t + (c > 0 ? 7 + c : 0); }
  return MAX(76, t + 24);   // the same width in every row, so the choices line up
}
- (void)fit {
  CGFloat w = 0;
  if (_qstyle == 0) { CGFloat m = 0; for (NSInteger k = 0; k < self.segmentCount; k++) m = MAX(m, [self segW:k]); for (NSInteger k = 0; k < self.segmentCount; k++) [self setWidth:m forSegment:k]; w = 6 + m * self.segmentCount; }
  else { for (NSInteger k = 0; k < self.segmentCount; k++) { CGFloat s = [self segW:k]; [self setWidth:s forSegment:k]; w += s + (k ? 6 : 0); } }
  NSRect f = self.frame;
  if (_qstyle == 0) f.origin.x = NSMaxX(f) - w;   // choices keep their right edge
  f.size.width = w;
  self.frame = f;
  [self setNeedsDisplay:YES];
}
- (NSRect)segRect:(NSInteger)k {
  NSRect b = self.bounds;
  CGFloat x = _qstyle == 0 ? 3 : 0;
  for (NSInteger j = 0; j < k; j++) x += [self widthForSegment:j] + (_qstyle == 1 ? 6 : 0);
  return _qstyle == 0 ? NSMakeRect(x, 3, [self widthForSegment:k], b.size.height - 6) : NSMakeRect(x, 0, [self widthForSegment:k], b.size.height);
}
- (NSInteger)segAt:(NSPoint)p {
  for (NSInteger k = 0; k < self.segmentCount; k++) if (NSPointInRect(p, NSInsetRect([self segRect:k], _qstyle == 1 ? -3 : 0, -3))) return k;
  return -1;
}
- (void)drawText:(NSString *)s font:(NSFont *)f color:(NSColor *)c x:(CGFloat)x midY:(CGFloat)my {
  NSDictionary *a = @{NSFontAttributeName: f, NSForegroundColorAttributeName: c};
  NSSize z = [s sizeWithAttributes:a];
  [s drawAtPoint:NSMakePoint(round(x), round(my - z.height / 2)) withAttributes:a];
}
- (void)drawRect:(NSRect)dirty {
  CGFloat alpha = self.isEnabled ? 1 : 0.5;
  if (_qstyle == 0) {
    [[QC(kQRule) colorWithAlphaComponent:alpha] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:8 yRadius:8] fill];
  }
  for (NSInteger k = 0; k < self.segmentCount; k++) {
    NSRect r = [self segRect:k];
    BOOL on = self.selectedSegment == k, hov = _hover == k && self.isEnabled;
    NSString *n = k < (NSInteger)_names.count ? _names[k] : ([self labelForSegment:k] ?: @"");
    NSColor *tc;
    if (_qstyle == 0) {
      if (on) {
        [NSGraphicsContext saveGraphicsState];
        NSShadow *sh = [[NSShadow alloc] init];
        sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.16];
        sh.shadowBlurRadius = 4;
        sh.shadowOffset = NSMakeSize(0, -1);
        [sh set];
        [[NSColor whiteColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:r xRadius:6 yRadius:6] fill];
        [NSGraphicsContext restoreGraphicsState];
        tc = k < (NSInteger)_tints.count ? _tints[k] : QC(kQInk);
      } else tc = QC(hov ? kQText2 : kQText4);
      NSSize z = [n sizeWithAttributes:@{NSFontAttributeName: [self nameFont]}];
      [self drawText:n font:[self nameFont] color:[tc colorWithAlphaComponent:alpha] x:NSMidX(r) - z.width / 2 midY:NSMidY(r)];
    } else {
      if (on || hov) {
        [(on ? QC(0xE6F4F1) : QC(kQRule)) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:r xRadius:8 yRadius:8] fill];
      }
      tc = on ? QC(kQDeep) : QC(kQText3);
      CGFloat x = r.origin.x + 12;
      [self drawText:n font:[self nameFont] color:[tc colorWithAlphaComponent:alpha] x:x midY:NSMidY(r)];
      CGFloat cw = [self chipW:k];
      if (cw > 0) {
        x += ceil([n sizeWithAttributes:@{NSFontAttributeName: [self nameFont]}].width) + 7;
        NSRect cr = NSMakeRect(x, round(NSMidY(r) - 9), cw, 18);
        [(on ? [NSColor whiteColor] : QC(kQRule)) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:cr xRadius:9 yRadius:9] fill];
        NSString *c = [_counts[k] description];
        NSSize z = [c sizeWithAttributes:@{NSFontAttributeName: QF(12, YES)}];
        [self drawText:c font:QF(12, YES) color:QC(on ? kQDeep : kQText3) x:NSMidX(cr) - z.width / 2 midY:NSMidY(cr)];
      }
    }
  }
}
- (void)mouseDown:(NSEvent *)e {
  if (!self.isEnabled) return;
  NSInteger k = [self segAt:[self convertPoint:e.locationInWindow fromView:nil]];
  if (k < 0 || k == self.selectedSegment) return;
  self.selectedSegment = k;
  [self setNeedsDisplay:YES];
  [self sendAction:self.action to:self.target];
}
- (void)updateTrackingAreas {
  if (_track) [self removeTrackingArea:_track];
  _track = [[NSTrackingArea alloc] initWithRect:self.bounds options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow owner:self userInfo:nil];
  [self addTrackingArea:_track];
  if (_hover != -1 && !PointerOver(self)) { _hover = -1; [self setNeedsDisplay:YES]; }
  [super updateTrackingAreas];
}
- (void)mouseMoved:(NSEvent *)e {
  NSInteger k = [self segAt:[self convertPoint:e.locationInWindow fromView:nil]];
  if (k != _hover) { _hover = k; [self setNeedsDisplay:YES]; }
}
- (void)mouseExited:(NSEvent *)e { if (_hover != -1) { _hover = -1; [self setNeedsDisplay:YES]; } }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:[NSCursor pointingHandCursor]]; }
- (void)setSelectedSegment:(NSInteger)k { [super setSelectedSegment:k]; [self setNeedsDisplay:YES]; }
- (NSRect)focusRingMaskBounds { return self.bounds; }
- (void)drawFocusRingMask { [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:8 yRadius:8] fill]; }
@end

// ------------------------------------------------------------------ the sidebar
static NSString *NavIcon(NSString *page) {
  NSDictionary *m = @{@"home": @"home", @"overview": @"report", @"updates": @"refresh", @"history": @"clock", @"lessons": @"shieldCheck", @"passwords": @"lock", @"ai": @"bulb", @"settings": @"sliders"};
  return m[page ?: @""] ?: @"home";
}

@implementation QNav {
  BOOL _hover, _ring;
  NSTrackingArea *_ta;
}
- (void)updateTrackingAreas {
  if (_ta) [self removeTrackingArea:_ta];
  _ta = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil];
  [self addTrackingArea:_ta];
  [super updateTrackingAreas];
}
- (void)mouseEntered:(NSEvent *)e { _hover = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)e { _hover = NO; [self setNeedsDisplay:YES]; }
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  self.bordered = NO;
  self.focusRingType = NSFocusRingTypeNone;
  [self.cell setAccessibilityRole:NSAccessibilityRadioButtonRole];   // (one of the pages: VoiceOver says which is open)
  return self;
}
- (BOOL)isFlipped { return YES; }
- (void)setSelected:(BOOL)s { _selected = s; [self.cell setAccessibilityValue:@(s ? 1 : 0)]; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)r {
  // The page shown: a white plate with a fine edge, its icon teal. Under the pointer: a faint shade.
  NSRect b = self.bounds;
  BOOL hov = _hover && self.isEnabled;
  if (_selected) {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:10 yRadius:10];
    [[NSColor whiteColor] setFill];
    [p fill];
    [QC(kQLine) setStroke];
    [p stroke];
  } else if (self.isHighlighted || hov) {
    [[QC(kQInk) colorWithAlphaComponent:self.isHighlighted ? 0.08 : 0.05] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:b xRadius:10 yRadius:10] fill];
  }
  if (_ring) KeyRing(b, 1, 10, NO);
  NSColor *ic = _selected ? QC(kQGreen) : hov ? QC(0x344054) : QC(kQText4);
  NSColor *tc = _selected || hov ? QC(kQInk) : QC(0x344054);
  if (!self.isEnabled && !_selected) { ic = [ic colorWithAlphaComponent:0.45]; tc = [tc colorWithAlphaComponent:0.45]; }
  // In the rail of a narrow window: the icon alone (its name is in the tooltip).
  BOOL iconOnly = b.size.width < 60;
  QStrokeIcon(NavIcon(self.identifier), NSMakeRect(iconOnly ? floor((b.size.width - 20) / 2) : 14, (b.size.height - 20) / 2, 20, 20), ic, 1.9);
  if (iconOnly) return;
  NSDictionary *at = @{NSFontAttributeName: _selected ? QF(15, YES) : QFM(15), NSForegroundColorAttributeName: tc};
  NSSize ts = [self.title sizeWithAttributes:at];
  [self.title drawAtPoint:NSMakePoint(46, (b.size.height - ts.height) / 2) withAttributes:at];
}
- (BOOL)acceptsFirstResponder { return self.isEnabled && !ByMouse(); }
- (BOOL)becomeFirstResponder { _ring = !ByMouse(); [self setNeedsDisplay:YES]; return [super becomeFirstResponder]; }
- (BOOL)resignFirstResponder { _ring = NO; [self setNeedsDisplay:YES]; return [super resignFirstResponder]; }
- (void)keyDown:(NSEvent *)e {
  if (!PressKey(e)) [super keyDown:e];
  else if (!e.isARepeat) [self performClick:nil];
}
@end

// The sidebar: a soft grey, and a fine line down its right edge.
@implementation QRail
- (BOOL)isFlipped { return YES; }
- (void)resizeSubviewsWithOldSize:(NSSize)o { [super resizeSubviewsWithOldSize:o]; if (_onLayout) _onLayout(); }
- (void)drawRect:(NSRect)r {
  [QC(0xF0F2F5) setFill];
  NSRectFill(self.bounds);
  [QC(kQLine) setFill];
  NSRectFill(NSMakeRect(self.bounds.size.width - 1, 0, 1, self.bounds.size.height));
}
- (NSView *)hitTest:(NSPoint)p {
  NSView *v = [super hitTest:p];
  return v == self ? nil : v;   // the bare sidebar lets the window be dragged by its top
}
- (BOOL)mouseDownCanMoveWindow { return YES; }
@end

// The badge: the app icon's own plate (AppIcon.icns, cut to the plate, without the Mac icon
// grid's margin and shadow), so it is the very picture of the icon. Without the icon file (never in
// a whole app): the empty plate.
@implementation QBadge
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
+ (NSSize)sizeFor:(CGFloat)fs {
  CGFloat s = round(fs * 1.82);
  return NSMakeSize(s, s);
}
// The icon's sizes (16 to 1024 pixels), smallest first.
+ (NSArray<NSBitmapImageRep *> *)iconReps {
  static NSArray *reps;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSString *p = [[NSBundle mainBundle] pathForResource:@"AppIcon" ofType:@"icns"];
    NSMutableArray *a = [NSMutableArray array];
    for (id x in (p ? [NSBitmapImageRep imageRepsWithContentsOfFile:p] : @[])) if ([x isKindOfClass:[NSBitmapImageRep class]] && ((NSBitmapImageRep *)x).pixelsWide > 0) [a addObject:x];
    [a sortUsingComparator:^NSComparisonResult(NSBitmapImageRep *x, NSBitmapImageRep *y) { return [@(x.pixelsWide) compare:@(y.pixelsWide)]; }];
    reps = a;
  });
  return reps;
}
- (void)drawRect:(NSRect)r {
  CGFloat s = MIN(self.bounds.size.width, self.bounds.size.height);
  // A size of the icon at least four times as big as it is drawn here (on this screen's pixels), or
  // the biggest: made much smaller with high interpolation it stays sharp at 1x and 2x (a size only a
  // little bigger comes out soft).
  CGFloat need = [self convertSizeToBacking:NSMakeSize(s, s)].width * 1024.0 / 824;
  NSBitmapImageRep *rep = nil;
  for (NSBitmapImageRep *x in [QBadge iconReps]) { rep = x; if (x.pixelsWide >= need * 4) break; }
  NSSize is = rep.size;
  if (rep && is.width > 0 && is.height > 0) {
    // The plate on the icon's 1024 grid (apps/brand/make-icon.ps1): 824 square, 100 from the left
    // and 91.808 from the top (108.192 from the bottom), its corners 28/128 of its side. Cut to its
    // rounded outline, so none of the shadow round it shows at the corners.
    NSRect from = NSMakeRect(is.width * 100.0 / 1024, is.height * 108.192 / 1024, is.width * 824.0 / 1024, is.height * 824.0 / 1024);
    NSRect to = NSMakeRect(0, 0, s, s);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext currentContext].imageInterpolation = NSImageInterpolationHigh;
    [[NSBezierPath bezierPathWithRoundedRect:to xRadius:s * 28 / 128 yRadius:s * 28 / 128] addClip];
    [rep drawInRect:to fromRect:from operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES
              hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
    [NSGraphicsContext restoreGraphicsState];
    return;
  }
  [QC(0x0F2A3D) setFill];
  [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, 0, s, s) xRadius:s * 28 / 128 yRadius:s * 28 / 128] fill];
}
@end

// ------------------------------------------------------------------ the score
// Big: a ring, a grey track and a teal arc from the top, clockwise, as far round as the score; the
// number in its middle and "out of 100" under it. Small: the number on a soft grey plate, alone or
// under a word. The view is a little larger than the plate (kQSignMargin round it).
typedef struct { CGFloat platePad, border, plateRad, innerRad, padTop, padBottom, labelSize, labelGap, subSize; } SignLook;
static SignLook LookOf(NSInteger style, CGFloat ns, BOOL label, BOOL sub) {
  SignLook k;
  if (style == 0) { k = (SignLook){5, 3, 14, 10, 12, 10, 15, 6, 11}; }
  else if (label) { BOOL big = ns >= 38; k = (SignLook){4, 2, 11, 7, big ? 9 : 8, big ? 6 : 5, big ? 10 : 9, 3, 9}; }
  else { k = (SignLook){3, 2, 9, 6, round(ns * 0.25), round(ns * 0.12), 0, 0, 9}; }
  if (!label) k.labelSize = 0;
  if (!sub) k.subSize = 0;
  return k;
}
static CGFloat InnerHeight(SignLook k, CGFloat ns) {
  CGFloat h = k.padTop;
  if (k.labelSize > 0) h += ceil(k.labelSize * 1.2) + k.labelGap;
  h += ns;
  if (k.subSize > 0) h += 2 + ceil(k.subSize * 1.2);
  return h + k.padBottom;
}
// Draws TEXT centred on CX with the top of its capitals at CAPTOP (a flipped view). Drawn by
// Core Text on an exact baseline: a layer-backed view's string drawing can place a line a little
// lower than its font's ascender says.
static void DrawCaps(NSString *text, NSFont *f, NSColor *c, CGFloat kern, CGFloat cx, CGFloat capTop) {
  NSDictionary *at = @{(id)kCTFontAttributeName: f, (id)kCTKernAttributeName: @(kern), (id)kCTForegroundColorFromContextAttributeName: @YES};
  CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)[[NSAttributedString alloc] initWithString:text ?: @"" attributes:at]);
  double w = CTLineGetTypographicBounds(line, NULL, NULL, NULL) - kern;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  CGContextSaveGState(ctx);
  CGContextSetFillColorWithColor(ctx, [c CGColor]);
  CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(1, -1));
  CGContextSetTextPosition(ctx, round(cx - w / 2), round(capTop + f.capHeight));
  CTLineDraw(line, ctx);
  CGContextRestoreGState(ctx);
  CFRelease(line);
}

@implementation QSign
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  _progress = 1;
  return self;
}
- (void)setProgress:(double)p { _progress = p; [self setNeedsDisplay:YES]; }
- (void)countUpAfter:(double)delay {
  if (!QMotion()) return;
  __weak QSign *me = self;
  QTween(self, @"sweep", 0.8, delay, nil, ^(double t) { me.progress = t; }, nil);
}
- (void)drawRect:(NSRect)r {
  NSRect pl = NSInsetRect(self.bounds, kQSignMargin, kQSignMargin);
  BOOL big = _style == 0;
  CGFloat ns = _numberSize > 0 ? _numberSize : (big ? 54 : 24);
  NSColor *ink = _numberColor ?: QC(kQInk);
  NSString *num = _value >= 0 ? [NSString stringWithFormat:@"%ld", (long)lround(_value * MAX(0, MIN(1, _progress)))] : @"-";
  if (big) {
    CGFloat d = MIN(pl.size.width, pl.size.height), th = MAX(6, round(d / 14));
    NSPoint c = NSMakePoint(NSMidX(pl), NSMinY(pl) + d / 2);
    NSBezierPath *track = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - d / 2 + th / 2, c.y - d / 2 + th / 2, d - th, d - th)];
    track.lineWidth = th;
    [QC(kQRule) setStroke];
    [track stroke];
    double part = MAX(0, MIN(1, _value / 100.0)) * MAX(0, MIN(1, _progress));
    if (part > 0.001) {
      // (a flipped view: the angle grows clockwise on the screen, and -90 is the top)
      NSBezierPath *arc = [NSBezierPath bezierPath];
      [arc appendBezierPathWithArcWithCenter:c radius:(d - th) / 2 startAngle:-90 endAngle:-90 + 360 * part clockwise:NO];
      arc.lineWidth = th;
      arc.lineCapStyle = NSRoundLineCapStyle;
      [QC(kQGreen) setStroke];
      [arc stroke];
    }
    NSFont *nf = QSignFont(ns), *sf = QF(MAX(11, round(d * 0.08)), NO);
    CGFloat gap = round(ns * 0.2), top = round(c.y - (nf.capHeight + gap + sf.capHeight) / 2);
    DrawCaps(num, nf, ink, 0, c.x, top);
    if (_sub.length) DrawCaps(_sub, sf, QC(kQText4), 0, c.x, top + nf.capHeight + gap);
    return;
  }
  SignLook k = LookOf(_style, ns, _label.length > 0, _sub.length > 0);
  [QC(0xF2F4F7) setFill];
  [[NSBezierPath bezierPathWithRoundedRect:pl xRadius:k.plateRad yRadius:k.plateRad] fill];
  NSRect in = NSInsetRect(pl, k.platePad + k.border / 2, k.platePad + k.border / 2);
  CGFloat cx = NSMidX(in), y = in.origin.y + k.border / 2 + k.padTop;
  if (k.labelSize > 0) {
    NSFont *lf = QSignFont(k.labelSize);
    DrawCaps([_label uppercaseString], lf, ink, k.labelSize * 0.16, cx, y + (ceil(k.labelSize * 1.2) - lf.capHeight) / 2);
    y += ceil(k.labelSize * 1.2) + k.labelGap;
  }
  NSFont *nf = QSignFont(ns);
  DrawCaps(num, nf, ink, 0, cx, y + (ns - nf.capHeight) / 2);
  y += ns;
  if (k.subSize > 0) {
    NSFont *sf = QSignFont(k.subSize);
    y += 2;
    DrawCaps([_sub uppercaseString], sf, ink, k.subSize * 0.14, cx, y + (ceil(k.subSize * 1.2) - sf.capHeight) / 2);
  }
}
@end

// A score whose plate's top left is at x, y (its plate is sign.plateSize): the ring innerW across,
// or a small plate whose inside is innerW wide.
QSign *QMakeSign(NSView *parent, NSInteger style, NSInteger value, NSString *label, NSString *sub, CGFloat numberSize, CGFloat x, CGFloat y, CGFloat innerW) {
  CGFloat ns = numberSize > 0 ? numberSize : (style == 0 ? 54 : 24);
  SignLook k = LookOf(style, ns, label.length > 0, sub.length > 0);
  CGFloat pw = innerW + 2 * (k.platePad + k.border), ph = ceil(InnerHeight(k, ns) + 2 * (k.platePad + k.border));
  if (style == 0) pw = ph = innerW;
  QSign *s = [[QSign alloc] initWithFrame:NSMakeRect(x - kQSignMargin, y - kQSignMargin, pw + 2 * kQSignMargin, ph + 2 * kQSignMargin)];
  s.style = style;
  s.value = value;
  s.label = label;
  s.sub = sub;
  s.numberSize = ns;
  s.plateSize = NSMakeSize(pw, ph);
  [s setAccessibilityElement:YES];
  [s setAccessibilityRole:NSAccessibilityImageRole];
  [s setAccessibilityLabel:[NSString stringWithFormat:@"Score %ld out of 100", (long)value]];
  [parent addSubview:s];
  return s;
}

// ------------------------------------------------------------------ text
// Each label made here keeps the line style it was made with, so new words can be given the same.
static char kLineStyleKey;
// A title in the heading typeface (18 points and up) keeps its lines close: 1.2 times its size, about
// the font's own line height, so nothing is cut and a title of two lines reads as one. Body text
// keeps its wider lines.
static BOOL IsTitleFont(NSFont *f) { return f && f.pointSize >= 18 && [f isEqual:QSignFont(f.pointSize)]; }
void QSignLines(NSMutableParagraphStyle *ps, NSFont *f) {
  if (!IsTitleFont(f)) return;
  ps.lineSpacing = 0;
  ps.minimumLineHeight = ps.maximumLineHeight = ceil(f.pointSize * 1.2);
}

// A wrapping label that is as tall as its text needs, its lines a little apart for easy reading
// (titles in the heading typeface keep theirs close).
NSTextField *QAttrText(NSView *parent, NSAttributedString *s, CGFloat x, CGFloat y, CGFloat w) {
  NSMutableAttributedString *m = [s mutableCopy];
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  NSFont *f = [m length] ? [m attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
  ps.lineSpacing = f ? round(f.pointSize * 0.28) : 3;
  QSignLines(ps, f);
  [m addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, m.length)];
  NSTextField *t = [NSTextField wrappingLabelWithString:@""];
  t.selectable = YES;
  // (a selectable label shows its text in one plain font once clicked, unless it may keep the
  // styles: it still cannot be edited)
  t.allowsEditingTextAttributes = YES;
  t.attributedStringValue = m;
  objc_setAssociatedObject(t, &kLineStyleKey, ps, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  NSSize sz = [t.cell cellSizeForBounds:NSMakeRect(0, 0, w, 100000)];
  t.frame = NSMakeRect(x, y, w, ceil(sz.height));
  [parent addSubview:t];
  return t;
}

NSTextField *QText(NSView *parent, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w) {
  NSAttributedString *a = [[NSAttributedString alloc] initWithString:s ?: @"" attributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: c}];
  NSTextField *t = QAttrText(parent, a, x, y, w);
  t.font = f;
  t.textColor = c;
  return t;
}

// stringValue would drop the label's line style (and so a title's close lines)
void QSetText(NSTextField *t, NSString *s, NSColor *c) {
  if (!t) return;
  if (c) t.textColor = c;
  NSFont *f = t.font ?: QF(13, NO);
  NSMutableParagraphStyle *ps = [objc_getAssociatedObject(t, &kLineStyleKey) mutableCopy];
  if (!ps) {
    ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = t.alignment;
    ps.lineBreakMode = t.lineBreakMode;
  }
  QSignLines(ps, f);
  t.attributedStringValue = [[NSAttributedString alloc] initWithString:s ?: @""
    attributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: t.textColor ?: QC(kQInk), NSParagraphStyleAttributeName: ps}];
}

NSInteger QFlowCount(CGFloat w, NSArray *counts, CGFloat minW, CGFloat gap) {
  for (NSNumber *c in counts) { NSInteger n = c.integerValue; if (n > 0 && (w - gap * (n - 1)) / n >= minW) return n; }
  return [counts.lastObject integerValue];
}

CGFloat QFlowRows(NSArray *views, NSArray *heights, NSInteger per, CGFloat y, CGFloat gap) {
  for (NSInteger s = 0; s < (NSInteger)views.count; s += per) {
    CGFloat lh = 0;
    NSInteger e = MIN((NSInteger)views.count, s + per);
    for (NSInteger i = s; i < e; i++) lh = MAX(lh, [heights[i] doubleValue]);
    for (NSInteger i = s; i < e; i++) { NSView *v = views[i]; v.frame = NSMakeRect(v.frame.origin.x, y, v.frame.size.width, lh); }
    y += lh + (e < (NSInteger)views.count ? gap : 0);
  }
  return y;
}

CGFloat QLabelW(NSString *s, NSFont *f) {
  NSTextField *t = [NSTextField labelWithString:s ?: @""];
  t.font = f;
  return ceil(t.cell.cellSize.width) + 1;
}

NSTextField *QLine(NSView *parent, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w, NSTextAlignment a) {
  NSTextField *t = [NSTextField labelWithString:s ?: @""];
  t.font = f;
  t.textColor = c;
  t.alignment = a;
  t.lineBreakMode = NSLineBreakByTruncatingTail;
  if (IsTitleFont(f)) {
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = a;
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    QSignLines(ps, f);
    t.attributedStringValue = [[NSAttributedString alloc] initWithString:s ?: @"" attributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps}];
    objc_setAssociatedObject(t, &kLineStyleKey, ps, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  t.frame = NSMakeRect(x, y, w, ceil([t.cell cellSizeForBounds:NSMakeRect(0, 0, w, 1000)].height));
  [parent addSubview:t];
  return t;
}

// ------------------------------------------------------------------ progress bar
// A rounded bar whose fill eases to its new length (and colour) instead of jumping.
@implementation QBar
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  _fillColor = QC(kQGreen);
  _trackColor = QC(0xEAECF0);
  return self;
}
- (void)setFraction:(double)f { _fraction = MAX(0, MIN(1, f)); [self setNeedsDisplay:YES]; }
- (void)animateTo:(double)to from:(double)from {
  __weak QBar *me = self;
  double a = MAX(0, MIN(1, from)), b = MAX(0, MIN(1, to));
  if (fabs(a - b) < 0.001) { self.fraction = b; return; }
  QTween(self, @"bar", 0.45, 0, nil, ^(double t) { me.fraction = a + (b - a) * t; }, nil);
}
- (void)animateColor:(NSColor *)to {
  NSColor *from = [_fillColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: to;
  NSColor *dest = [to colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: to;
  __weak QBar *me = self;
  QTween(self, @"color", 0.3, 0, nil, ^(double t) {
    me.fillColor = [from blendedColorWithFraction:t ofColor:dest] ?: dest;
    [me setNeedsDisplay:YES];
  }, nil);
}
- (void)drawRect:(NSRect)r {
  NSRect b = self.bounds;
  CGFloat rad = b.size.height / 2;
  [_trackColor setFill];
  [[NSBezierPath bezierPathWithRoundedRect:b xRadius:rad yRadius:rad] fill];
  if (_fraction <= 0) return;
  NSRect f = NSMakeRect(0, 0, MAX(b.size.height, b.size.width * _fraction), b.size.height);
  [_fillColor setFill];
  [[NSBezierPath bezierPathWithRoundedRect:f xRadius:rad yRadius:rad] fill];
}
@end

// ------------------------------------------------------------------ pulse
// A soft ring that breathes out from behind the mark of something still running. The beat is
// tied to the clock, so drawing the page again does not restart it.
@implementation QPulse
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r {
  [[QC(kQGreen) colorWithAlphaComponent:0.16] setFill];
  [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(self.bounds, 2, 2)] fill];
}
- (void)viewDidMoveToWindow {
  [super viewDidMoveToWindow];
  if (!self.window || !QMotion()) return;
  if (!self.layer) self.wantsLayer = YES;
  CALayer *l = self.layer;
  if (!l || [l animationForKey:@"qPulse"]) return;
  double beat = 1.8;
  CABasicAnimation *s = [CABasicAnimation animationWithKeyPath:@"transform"];
  s.fromValue = [NSValue valueWithCATransform3D:ScaleMid(l, 0.75)];
  s.toValue = [NSValue valueWithCATransform3D:ScaleMid(l, 1.3)];
  CABasicAnimation *o = [CABasicAnimation animationWithKeyPath:@"opacity"];
  o.fromValue = @0.9;
  o.toValue = @0;
  CAAnimationGroup *g = [CAAnimationGroup animation];
  g.animations = @[s, o];
  g.duration = QDur(beat);
  g.repeatCount = HUGE_VALF;
  g.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
  double now = [l convertTime:CACurrentMediaTime() fromLayer:nil];
  g.beginTime = floor(now / g.duration) * g.duration;
  [l addAnimation:g forKey:@"qPulse"];
}
@end

// ------------------------------------------------------------------ confetti
// A short, light shower of paper bits over the page when updates have all finished well. It is
// drawn over the page, never takes a click, and is gone in under two seconds.
@implementation QConfetti {
  NSMutableArray *_bits;
  double _t;
}
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)burst {
  if (!QMotion()) { [self removeFromSuperview]; return; }
  unsigned cols[] = {kQGreen, 0x15803D, 0xD97706, 0x1D5FB4, 0x5FD3C4, 0xFEDF89};
  _bits = [NSMutableArray array];
  CGFloat w = self.bounds.size.width;
  for (int i = 0; i < 42; i++) {
    double x = w * (0.15 + 0.7 * arc4random_uniform(1000) / 1000.0);
    double vx = (arc4random_uniform(1000) / 1000.0 - 0.5) * 260;
    double vy = -(180 + arc4random_uniform(220));
    double spin = (arc4random_uniform(1000) / 1000.0 - 0.5) * 14;
    [_bits addObject:@[@(x), @(vx), @(vy), @(spin), @(cols[i % 6]), @(4 + arc4random_uniform(4)), @(arc4random_uniform(360))]];
  }
  __weak QConfetti *me = self;
  QTween(self, @"fall", 1.7, 0, ^double(double t) { return t; }, ^(double t) {
    QConfetti *c = me;
    if (!c) return;
    c->_t = t;
    [c setNeedsDisplay:YES];
  }, ^{ [me removeFromSuperview]; });
}
- (void)drawRect:(NSRect)r {
  double secs = _t * 1.7, g = 520;
  CGFloat top = 110;
  for (NSArray *b in _bits) {
    double x = [b[0] doubleValue] + [b[1] doubleValue] * secs;
    double y = top + [b[2] doubleValue] * secs + 0.5 * g * secs * secs;
    double a = MAX(0, 1 - MAX(0, _t - 0.55) / 0.45);
    CGFloat sz = [b[5] doubleValue];
    NSAffineTransform *tr = [NSAffineTransform transform];
    [tr translateXBy:x yBy:y];
    [tr rotateByRadians:[b[6] doubleValue] * M_PI / 180 + [b[3] doubleValue] * secs];
    [NSGraphicsContext saveGraphicsState];
    [tr concat];
    [[QC((unsigned)[b[4] unsignedIntValue]) colorWithAlphaComponent:a] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(-sz, -sz * 0.45, sz * 2, sz * 0.9) xRadius:1.2 yRadius:1.2] fill];
    [NSGraphicsContext restoreGraphicsState];
  }
}
@end
