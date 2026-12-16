#!/bin/bash
#
# QAC Mac Guardian: builds the app. Run it on a Mac with the Xcode command line tools.
#
#   bash apps/mac/build-app.sh [DEST_DIR]
#
# Makes "QAC Mac Guardian.app" in DEST_DIR (default: apps/mac/bin, the prebuilt app the installer
# copies): a native app (Objective-C, AppKit; no web pages) for macOS 10.12 or later, Intel and
# Apple Silicon in one program, signed ad hoc (codesign -s -). The kit's scripts it runs are put in
# Contents/Resources (laid out as the kit is): collect/ (assess-mac.sh, update-mac.sh, rules.json,
# mac-update/), app/
# (kb.js, engine.js: the report is made by the kit's own engine, run by Apple's JavaScriptCore;
# password.js: the Passwords page's checker, run the same way; qac/shared/lessons.json (from
# apps/shared): the words
# of the Scam safety lessons)
# and qac/mac/ (qac-check.sh, qac-update.sh, reminder.sh).
# Building into apps/mac/bin also writes bin/built.sha256 (the sources and the program), which a
# test checks, so a changed source cannot be left with an old program.
# The app's icon is apps/brand/QAC.icns (else the kit's Start Check-Up icon). Prints the app's path.

set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
KIT="$REPO/kit"
DEST="${1:-$HERE/bin}"
NAME="QAC Mac Guardian"
APP="$DEST/$NAME.app"
VERSION="2.0.0"

mkdir -p "$DEST"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# the program
# (-Werror=unguarded-availability: a call macOS 10.12 does not have must be inside an @available check)
CFLAGS=(-fobjc-arc -O2 -mmacosx-version-min=10.12 -Wall -Werror=unguarded-availability -Werror=unguarded-availability-new -Wno-deprecated-declarations -framework Cocoa -framework JavaScriptCore -framework QuartzCore -framework CoreText)
OUT="$APP/Contents/MacOS/$NAME"
if ! clang "${CFLAGS[@]}" -arch x86_64 -arch arm64 "$HERE"/src/*.m -o "$OUT" 2> "$DEST/build.log"; then
  # (no Apple Silicon support in these tools: Intel only)
  clang "${CFLAGS[@]}" "$HERE"/src/*.m -o "$OUT" 2>> "$DEST/build.log" || { cat "$DEST/build.log" >&2; exit 1; }
fi
rm -f "$DEST/build.log"

# the kit's scripts and engine
R="$APP/Contents/Resources"
mkdir -p "$R/collect" "$R/app" "$R/qac/mac" "$R/qac/shared"
cp "$KIT/collect/assess-mac.sh" "$KIT/collect/update-mac.sh" "$KIT/collect/rules.json" "$R/collect/"
cp -R "$KIT/collect/mac-update" "$R/collect/mac-update"
# (the kit's own windows are not used: this app draws everything itself)
rm -f "$R/collect/mac-update/start-window.applescript" "$R/collect/mac-update/start.html" "$R/collect/mac-update/window.js" "$R/collect/mac-update/window-app.sh" "$R/collect/mac-update/window.html"
cp "$KIT/app/kb.js" "$KIT/app/engine.js" "$KIT/app/password.js" "$R/app/"
# the Scam safety lessons' words: the page reads them from here (apps/shared/LESSONS.md)
cp "$REPO/apps/shared/lessons.json" "$R/qac/shared/"
cp "$HERE/qac-check.sh" "$HERE/qac-update.sh" "$HERE/reminder.sh" "$R/qac/mac/"
chmod 755 "$R/collect/"*.sh "$R/qac/mac/"*.sh
# text files go in with LF line ends, whatever checkout they were built from (rewritten in place,
# so each keeps its mode)
find "$R" -type f \( -name '*.js' -o -name '*.json' -o -name '*.sh' \) | while IFS= read -r f; do
  tr -d '\r' < "$f" > "$f.lf" && cat "$f.lf" > "$f" && rm -f "$f.lf"
done

# the icon
ICON="$REPO/apps/brand/QAC.icns"
[ -f "$ICON" ] || ICON="$KIT/Computer Check-Up/Start Check-Up (Mac).app/Contents/Resources/AppIcon.icns"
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
  <string>$NAME</string>
  <key>CFBundleIdentifier</key>
  <string>com.qac.macupdater</string>
  <key>CFBundleName</key>
  <string>$NAME</string>
  <key>CFBundleDisplayName</key>
  <string>$NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$VERSION</string>
$ICONKEY
  <key>LSMinimumSystemVersion</key>
  <string>10.12</string>
  <key>NSHighResolutionCapable</key>
  <true/>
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
    printf '%s  apps/mac/bin/%s.app/Contents/MacOS/%s\n' "$(shasum -a 256 "$OUT" | cut -d' ' -f1)" "$NAME" "$NAME"
  } > "$DEST/built.sha256"
fi
echo "$APP"
