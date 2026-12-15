-- Computer Check-Up Kit: draws the Mac app icon (run on a Mac; tools/make-mac-icon.sh calls it).
--
--   osascript tools/make-mac-icon.applescript ICONSET_FOLDER
--
-- The same drawing as the page header and the window's Dock icon: a blue tile with a white
-- check-up line, at every size an .iconset needs. iconutil then makes AppIcon.icns from it.

use AppleScript version "2.4"
use framework "Foundation"
use framework "AppKit"
use scripting additions

on run argv
  set dir to item 1 of argv
  repeat with spec in {{16, "16x16"}, {32, "16x16@2x"}, {32, "32x32"}, {64, "32x32@2x"}, {128, "128x128"}, {256, "128x128@2x"}, {256, "256x256"}, {512, "256x256@2x"}, {512, "512x512"}, {1024, "512x512@2x"}}
    my drawIcon(item 1 of spec, dir & "/icon_" & (item 2 of spec) & ".png")
  end repeat
end run

on drawIcon(px, outPath)
  set rep to current application's NSBitmapImageRep's alloc()'s initWithBitmapDataPlanes:(missing value) pixelsWide:px pixelsHigh:px bitsPerSample:8 samplesPerPixel:4 hasAlpha:true isPlanar:false colorSpaceName:(current application's NSDeviceRGBColorSpace) bytesPerRow:0 bitsPerPixel:0
  current application's NSGraphicsContext's saveGraphicsState()
  current application's NSGraphicsContext's setCurrentContext:(current application's NSGraphicsContext's graphicsContextWithBitmapImageRep:rep)
  -- The tile fills the middle 80% (the usual Mac icon grid); the drawing is in 0..1 units of it.
  set k to px * 0.8
  set o to px * 0.1
  set tile to current application's NSBezierPath's bezierPathWithRoundedRect:{{o, o}, {k, k}} xRadius:(k * 0.225) yRadius:(k * 0.225)
  set c1 to current application's NSColor's colorWithSRGBRed:0.23 green:0.51 blue:0.96 alpha:1
  set c2 to current application's NSColor's colorWithSRGBRed:0.11 green:0.31 blue:0.85 alpha:1
  set grad to current application's NSGradient's alloc()'s initWithStartingColor:c1 endingColor:c2
  grad's drawInBezierPath:tile angle:-70
  set ln to current application's NSBezierPath's bezierPath()
  set pts to {{0.18, 0.48}, {0.36, 0.48}, {0.45, 0.68}, {0.57, 0.3}, {0.66, 0.48}, {0.84, 0.48}}
  ln's moveToPoint:{o + k * (item 1 of item 1 of pts), o + k * (item 2 of item 1 of pts)}
  repeat with i from 2 to count of pts
    set p to item i of pts
    ln's lineToPoint:{o + k * (item 1 of p), o + k * (item 2 of p)}
  end repeat
  ln's setLineWidth:(k * 0.072)
  ln's setLineCapStyle:1
  ln's setLineJoinStyle:1
  current application's NSColor's whiteColor()'s setStroke()
  ln's stroke()
  current application's NSGraphicsContext's restoreGraphicsState()
  (rep's representationUsingType:4 |properties|:(missing value))'s writeToFile:outPath atomically:true
end drawIcon
