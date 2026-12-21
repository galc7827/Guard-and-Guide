// Guard & Guide Mac icon (docs/DESIGN.md "The app icon"): a deep blue plate (#0F2A3D) with the
// score ring (#2DD4BF) closing on a white tick, at every macOS icon size; writes an .iconset folder.
// On the Mac:
//   clang -fobjc-arc -framework AppKit -o /tmp/qacicon/make apps/brand/make-mac-icon.m
//   /tmp/qacicon/make /tmp/qacicon/QAC.iconset && iconutil -c icns -o apps/brand/QAC.icns /tmp/qacicon/QAC.iconset
// The picture, on the plate's own grid (the plate is 120 units, as in the design's 128 box with 4
// round it): the ring centred, radius 34, 10 wide, round ends, 300 degrees round with the gap at the
// upper right (from 80 to 20 degrees above the 3 o'clock line); the tick through (49,65) (59,75)
// (80,53) (y down), 9 wide, round ends and joins; at 32 px the ring is 12 and the tick 11 wide, at
// 16 px 14 and 13, so they still read. Corners 28/128 of the plate. From 128 px up the plate sits on
// the macOS icon grid (824 of 1024, 100 from the left and 108.192 from the bottom, the sidebar
// badge in QacUI.m cuts it out there) with a soft shadow; smaller sizes fill more of the square.
// Plain ASCII, LF.
#import <AppKit/AppKit.h>

static NSColor *Hex(unsigned v, CGFloat a) {
  // Device RGB with the exact values; the finished picture is tagged sRGB, so #0F2A3D stays #0F2A3D.
  return [NSColor colorWithDeviceRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:a];
}

static NSBitmapImageRep *Draw(int S) {
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:S pixelsHigh:S
    bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
    bytesPerRow:0 bitsPerPixel:0];
  rep.size = NSMakeSize(S, S);
  NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:g];
  g.imageInterpolation = NSImageInterpolationHigh;
  g.shouldAntialias = YES;
  [[NSColor clearColor] set];
  NSRectFill(NSMakeRect(0, 0, S, S));

  // The plate: the macOS grid (824 of 1024) from 128 up; fuller squares below that, on whole
  // pixels at the small sizes so the edges stay sharp.
  CGFloat margin = S >= 128 ? S * 100.0 / 1024.0 : (S >= 64 ? S * 0.07 : (S >= 32 ? 1.0 : 0.0));
  CGFloat plate = S - 2 * margin;
  NSRect pr = NSMakeRect(margin, margin, plate, plate);
  if (S >= 128) pr.origin.y = S * 108.192 / 1024.0;  // room for the shadow underneath
  CGFloat radius = plate * 28.0 / 128.0;
  NSBezierPath *platePath = [NSBezierPath bezierPathWithRoundedRect:pr xRadius:radius yRadius:radius];
  if (S >= 64) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [[NSShadow alloc] init];
    sh.shadowOffset = NSMakeSize(0, -S * 10.0 / 1024.0);
    sh.shadowBlurRadius = S * 24.0 / 1024.0;
    sh.shadowColor = Hex(0x101828, 0.28);
    [sh set];
    [Hex(0x0F2A3D, 1) setFill];
    [platePath fill];
    [NSGraphicsContext restoreGraphicsState];
  }
  [Hex(0x0F2A3D, 1) setFill];
  [platePath fill];

  // The plate's grid: 120 units; (x, y) with y down, as in the design.
  CGFloat u = plate / 120.0;
  NSPoint (^P)(CGFloat, CGFloat) = ^NSPoint(CGFloat x, CGFloat y) {
    return NSMakePoint(pr.origin.x + (x - 4) * u, pr.origin.y + (124 - y) * u);
  };
  CGFloat ringW = S <= 16 ? 14 : (S <= 32 ? 12 : 10), tickW = S <= 16 ? 13 : (S <= 32 ? 11 : 9);

  // The ring: clockwise from 20 degrees above the 3 o'clock line round to 80 degrees above it.
  NSBezierPath *ring = [NSBezierPath bezierPath];
  [ring appendBezierPathWithArcWithCenter:P(64, 64) radius:34 * u startAngle:20 endAngle:80 clockwise:YES];
  ring.lineWidth = ringW * u;
  ring.lineCapStyle = NSLineCapStyleRound;
  [Hex(0x2DD4BF, 1) setStroke];
  [ring stroke];

  // The tick.
  NSBezierPath *tick = [NSBezierPath bezierPath];
  [tick moveToPoint:P(49, 65)];
  [tick lineToPoint:P(59, 75)];
  [tick lineToPoint:P(80, 53)];
  tick.lineWidth = tickW * u;
  tick.lineCapStyle = NSLineCapStyleRound;
  tick.lineJoinStyle = NSLineJoinStyleRound;
  [[NSColor whiteColor] setStroke];
  [tick stroke];

  [NSGraphicsContext restoreGraphicsState];
  return [rep bitmapImageRepByRetaggingWithColorSpace:[NSColorSpace sRGBColorSpace]];
}

int main(int argc, const char **argv) {
  @autoreleasepool {
    if (argc < 2) { fprintf(stderr, "usage: make <out.iconset>\n"); return 2; }
    NSString *dir = [NSString stringWithUTF8String:argv[1]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    // name, pixels
    NSArray *sizes = @[ @[@"icon_16x16", @16], @[@"icon_16x16@2x", @32], @[@"icon_32x32", @32],
                        @[@"icon_32x32@2x", @64], @[@"icon_128x128", @128], @[@"icon_128x128@2x", @256],
                        @[@"icon_256x256", @256], @[@"icon_256x256@2x", @512], @[@"icon_512x512", @512],
                        @[@"icon_512x512@2x", @1024] ];
    for (NSArray *s in sizes) {
      NSBitmapImageRep *rep = Draw([s[1] intValue]);
      NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
      NSString *p = [dir stringByAppendingPathComponent:[s[0] stringByAppendingString:@".png"]];
      if (![png writeToFile:p atomically:YES]) { fprintf(stderr, "could not write %s\n", p.UTF8String); return 1; }
    }
  }
  return 0;
}
