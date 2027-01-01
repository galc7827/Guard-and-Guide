#!/bin/bash
#
# Guard & Guide for Mac: builds the app. Run it on a Mac with the Xcode command line tools.
#
#   bash apps/mac/build-app.sh [DEST_DIR]
#
# Makes "Guard & Guide.app" in DEST_DIR (default: apps/mac/bin, the prebuilt app the installer
# copies): a native app (Objective-C, AppKit; no web pages) for macOS 10.12 or later, Intel and
# Apple Silicon in one program, signed ad hoc (codesign -s -). The shared scripts it runs (from
# apps/core) are put in Contents/Resources: collect/ (assess-mac.sh, update-mac.sh, rules.json,
# mac-update/), app/ (kb.js, engine.js: the report is made by the shared engine, run by Apple's
# JavaScriptCore; password.js: the Passwords page's checker, and browserfix.js: blocks a website's
# notifications in a browser's settings, both run the same way), qac/shared/lessons.json (from
# apps/shared: the words of the Scam safety lessons) and qac/mac/ (qac-check.sh, qac-update.sh,
# qac-protect.sh, reminder.sh), with the licence (LICENSE.txt).
# Building into apps/mac/bin also writes bin/built.sha256 (the sources and the program), which a
# test checks, so a changed source cannot be left with an old program.
# The app's icon is apps/brand/QAC.icns. Its program is Contents/MacOS/Guard and Guide (no "&" in a
# program's name). Prints the app's path.

set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
CORE="$REPO/apps/core"
DEST="${1:-$HERE/bin}"
# The name people see (Finder, the Dock, the menu bar); in the Info.plist & is written &amp;.
NAME="Guard & Guide"
XNAME="Guard &amp; Guide"
EXE="Guard and Guide"
APP="$DEST/$NAME.app"
VERSION="2.9.0"
# The year in the copyright line: that of the version's release day, as at the foot of the app's sidebar.
YEAR="$(sed -n 's/^#define QAC_RELEASE_DATE @"\([0-9]\{4\}\)-.*/\1/p' "$HERE/src/Qac.h")"

mkdir -p "$DEST"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# the program
# (-Werror=unguarded-availability: a call macOS 10.12 does not have must be inside an @available check)
CFLAGS=(-fobjc-arc -O2 -mmacosx-version-min=10.12 -Wall -Werror=unguarded-availability -Werror=unguarded-availability-new -Wno-deprecated-declarations -framework Cocoa -framework JavaScriptCore -framework QuartzCore -framework CoreText)
OUT="$APP/Contents/MacOS/$EXE"
if ! clang "${CFLAGS[@]}" -arch x86_64 -arch arm64 "$HERE"/src/*.m -o "$OUT" 2> "$DEST/build.log"; then
  # (no Apple Silicon support in these tools: Intel only)
  clang "${CFLAGS[@]}" "$HERE"/src/*.m -o "$OUT" 2>> "$DEST/build.log" || { cat "$DEST/build.log" >&2; exit 1; }
fi
rm -f "$DEST/build.log"

# the shared scripts and engine
R="$APP/Contents/Resources"
mkdir -p "$R/collect" "$R/app" "$R/qac/mac" "$R/qac/shared"
cp "$CORE/collect/assess-mac.sh" "$CORE/collect/update-mac.sh" "$CORE/collect/rules.json" "$R/collect/"
cp -R "$CORE/collect/mac-update" "$R/collect/mac-update"
cp "$CORE/app/kb.js" "$CORE/app/engine.js" "$CORE/app/password.js" "$CORE/app/browserfix.js" "$R/app/"
# the Scam safety lessons' words: the page reads them from here (apps/shared/LESSONS.md)
cp "$REPO/apps/shared/lessons.json" "$R/qac/shared/"
cp "$HERE/qac-check.sh" "$HERE/qac-update.sh" "$HERE/qac-protect.sh" "$HERE/reminder.sh" "$R/qac/mac/"
cp "$REPO/LICENSE" "$R/LICENSE.txt"
chmod 755 "$R/collect/"*.sh "$R/qac/mac/"*.sh
# text files go in with LF line ends, whatever checkout they were built from (rewritten in place,
# so each keeps its mode)
find "$R" -type f \( -name '*.js' -o -name '*.json' -o -name '*.sh' -o -name '*.txt' \) | while IFS= read -r f; do
  tr -d '\r' < "$f" > "$f.lf" && cat "$f.lf" > "$f" && rm -f "$f.lf"
done

# the icon
ICON="$REPO/apps/brand/QAC.icns"
ICONKEY=""
if [ -f "$ICON" ]; then
  cp "$ICON" "$R/AppIcon.icns"
  ICONKEY="  <key>CFBundleIconFile</key>
  <string>AppIcon</string>"
fi

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$EXE</string>
  <key>CFBundleIdentifier</key>
  <string>com.qac.macupdater</string>
  <key>CFBundleName</key>
  <string>$XNAME</string>
  <key>CFBundleDisplayName</key>
  <string>$XNAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$VERSION</string>
$ICONKEY
  <key>LSMinimumSystemVersion</key>
  <string>10.12</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>$XNAME asks programs to quit before it updates them, and asks Finder to move programs you remove to the Trash.</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSHumanReadableCopyright</key>
  <string>Copyright (c) $YEAR Craft and Logic Studio. MIT License.</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || { echo "codesign failed" >&2; exit 1; }

# the record a test checks (only for the prebuilt app)
if [ "$DEST" = "$HERE/bin" ]; then
  {
    for f in "$HERE"/src/*; do printf '%s  apps/mac/src/%s\n' "$(shasum -a 256 "$f" | cut -d' ' -f1)" "${f##*/}"; done
    printf '%s  apps/mac/bin/%s.app/Contents/MacOS/%s\n' "$(shasum -a 256 "$OUT" | cut -d' ' -f1)" "$NAME" "$EXE"
  } > "$DEST/built.sha256"
fi
echo "$APP"
