// QAC Mac icon: draws the QAC street sign (a green plate, a white inner border, "QAC" in the
// road-sign DIN) at every macOS icon size and writes an .iconset folder. On the Mac:
//   clang -fobjc-arc -framework AppKit -o /tmp/qacicon/make apps/brand/make-mac-icon.m
//   /tmp/qacicon/make /tmp/qacicon/QAC.iconset && iconutil -c icns -o apps/brand/QAC.icns /tmp/qacicon/QAC.iconset
// The look is docs/DESIGN.md "The app icon": plate #0E5C3A on the macOS icon grid (824 of 1024),
// corners 22/88 of the plate, a soft shadow; small sizes fill more of the square and use the
// condensed DIN so the letters stay readable. Plain ASCII, LF.
#import <AppKit/AppKit.h>

static NSColor *Hex(unsigned v, CGFloat a) {
  // Device RGB with the exact values; the finished picture is tagged sRGB, so #0E5C3A stays #0E5C3A.
  return [NSColor colorWithDeviceRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:a];
}

static NSFont *Din(BOOL condensed, CGFloat size) {
  NSFont *f = [NSFont fontWithName:(condensed ? @"DINCondensed-Bold" : @"DINAlternate-Bold") size:size];
  return f ? f : [NSFont boldSystemFontOfSize:size];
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

  BOOL small = S <= 32;
  // The plate: the macOS grid (824 of 1024) from 128 up; fuller squares below that.
  // Whole pixels at the small sizes, so the edges and the border stay sharp.
  CGFloat margin = S >= 128 ? S * 100.0 / 1024.0 : (S >= 64 ? S * 0.07 : (S >= 32 ? 1.0 : 0.0));
  CGFloat plate = S - 2 * margin;
  CGFloat u = plate / 88.0;                       // one unit of the brand board's 88 px icon
  NSRect pr = NSMakeRect(margin, margin, plate, plate);
  if (S >= 128) pr.origin.y += S * 6.0 / 1024.0;  // room for the shadow underneath
  CGFloat radius = small ? plate * 0.2 : 22 * u;
  NSBezierPath *platePath = [NSBezierPath bezierPathWithRoundedRect:pr xRadius:radius yRadius:radius];

  if (S >= 64) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [[NSShadow alloc] init];
    sh.shadowOffset = NSMakeSize(0, -S * 10.0 / 1024.0);
    sh.shadowBlurRadius = S * 24.0 / 1024.0;
    sh.shadowColor = Hex(0x15201A, 0.32);
    [sh set];
    [Hex(0x0E5C3A, 1) setFill];
    [platePath fill];
    [NSGraphicsContext restoreGraphicsState];
  }
  [Hex(0x0E5C3A, 1) setFill];
  [platePath fill];

  // The white inner border: 8 units in, 3 units wide, corners 13 units (outer edge). At 16 px
  // there is no room for it: the letters get the space instead.
  BOOL tiny = S < 32;
  CGFloat inset = small ? (tiny ? 1.0 : 2.0) : 8 * u;
  CGFloat lw = small ? (tiny ? 0.0 : 2.0) : 3 * u;
  NSRect br = NSInsetRect(pr, inset + lw / 2, inset + lw / 2);
  CGFloat br_r = small ? MAX(1.0, radius - inset - lw / 2) : 13 * u - lw / 2;
  NSBezierPath *border = [NSBezierPath bezierPathWithRoundedRect:br xRadius:br_r yRadius:br_r];
  border.lineWidth = lw;
  [[NSColor whiteColor] setStroke];
  if (lw > 0) [border stroke];

  // "QAC", centred on its capitals, as wide as fits inside the border.
  NSRect inner = NSInsetRect(pr, inset + lw, inset + lw);
  CGFloat fs = small ? inner.size.height * 0.95 : 32 * u;
  NSFont *font = Din(small, fs);
  NSDictionary *at = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: [NSColor whiteColor],
                        NSKernAttributeName: @(fs * (small ? 0.02 : 0.05)) };
  NSAttributedString *t = [[NSAttributedString alloc] initWithString:@"QAC" attributes:at];
  CGFloat maxW = inner.size.width * (small ? 0.94 : 0.82);
  if (t.size.width > maxW) {
    fs = fs * maxW / t.size.width;
    font = Din(small, fs);
    at = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: [NSColor whiteColor],
            NSKernAttributeName: @(fs * (small ? 0.02 : 0.05)) };
    t = [[NSAttributedString alloc] initWithString:@"QAC" attributes:at];
  }
  // The kerning after the last letter is not part of the word's width.
  CGFloat w = t.size.width - fs * (small ? 0.02 : 0.05);
  CGFloat x = NSMidX(inner) - w / 2;
  CGFloat baseline = NSMidY(inner) - font.capHeight / 2;
  if (small) { x = round(x); baseline = round(baseline); }
  [t drawAtPoint:NSMakePoint(x, baseline + font.descender)];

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
