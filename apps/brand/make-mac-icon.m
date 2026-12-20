// QAC Mac icon (docs/DESIGN.md "The app icon", the Clear look): a teal plate (#0F766E) with "QAC"
// in white, in the Mac's own bold system font, at every macOS icon size; writes an .iconset folder.
// On the Mac:
//   clang -fobjc-arc -framework AppKit -o /tmp/qacicon/make apps/brand/make-mac-icon.m
//   /tmp/qacicon/make /tmp/qacicon/QAC.iconset && iconutil -c icns -o apps/brand/QAC.icns /tmp/qacicon/QAC.iconset
// From 128 px up the plate sits on the macOS icon grid (824 of 1024), corners 22/88 of the plate,
// with a soft shadow; smaller sizes fill more of the square, and at 16 px the plate shows a bold
// "Q" (three letters cannot be read that small), as the Windows icon does. Plain ASCII, LF.
#import <AppKit/AppKit.h>

static NSColor *Hex(unsigned v, CGFloat a) {
  // Device RGB with the exact values; the finished picture is tagged sRGB, so #0F766E stays #0F766E.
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

  BOOL small = S <= 32;
  // The plate: the macOS grid (824 of 1024) from 128 up; fuller squares below that, on whole
  // pixels at the small sizes so the edges stay sharp.
  CGFloat margin = S >= 128 ? S * 100.0 / 1024.0 : (S >= 64 ? S * 0.07 : (S >= 32 ? 1.0 : 0.0));
  CGFloat plate = S - 2 * margin;
  NSRect pr = NSMakeRect(margin, margin, plate, plate);
  if (S >= 128) pr.origin.y += S * 6.0 / 1024.0;  // room for the shadow underneath
  CGFloat radius = small ? plate * 0.2 : plate * 22.0 / 88.0;
  NSBezierPath *platePath = [NSBezierPath bezierPathWithRoundedRect:pr xRadius:radius yRadius:radius];
  if (S >= 64) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [[NSShadow alloc] init];
    sh.shadowOffset = NSMakeSize(0, -S * 10.0 / 1024.0);
    sh.shadowBlurRadius = S * 24.0 / 1024.0;
    sh.shadowColor = Hex(0x101828, 0.28);
    [sh set];
    [Hex(0x0F766E, 1) setFill];
    [platePath fill];
    [NSGraphicsContext restoreGraphicsState];
  }
  [Hex(0x0F766E, 1) setFill];
  [platePath fill];

  // The word, centred on its capitals: as tall as 0.24 of the plate (0.5 at 16 px for the Q alone,
  // 0.34 at 32), no wider than 0.68 of it (0.86 at 32), the letters a little apart.
  NSString *word = S < 32 ? @"Q" : @"QAC";
  CGFloat capH = plate * (S < 32 ? 0.5 : small ? 0.34 : 0.24), maxW = plate * (small ? 0.86 : 0.68), track = 0.04;
  NSFont *probe = [NSFont systemFontOfSize:100 weight:NSFontWeightBold];
  CGFloat fs = 100 * capH / probe.capHeight;
  NSFont *font = [NSFont systemFontOfSize:fs weight:NSFontWeightBold];
  NSDictionary *at = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: [NSColor whiteColor], NSKernAttributeName: @(fs * track) };
  NSAttributedString *t = [[NSAttributedString alloc] initWithString:word attributes:at];
  CGFloat w = t.size.width - fs * track;   // (no kerning after the last letter)
  if (w > maxW) {
    fs = fs * maxW / w;
    font = [NSFont systemFontOfSize:fs weight:NSFontWeightBold];
    at = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: [NSColor whiteColor], NSKernAttributeName: @(fs * track) };
    t = [[NSAttributedString alloc] initWithString:word attributes:at];
    w = t.size.width - fs * track;
  }
  CGFloat x = NSMidX(pr) - w / 2, baseline = NSMidY(pr) - font.capHeight / 2;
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
