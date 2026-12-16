#!/bin/bash
# Computer Check-Up Kit: makes the Mac app's icon (run on a Mac, from the kit's folder):
#   bash tools/make-mac-icon.sh
# Writes "kit/Computer Check-Up/Start Check-Up (Mac).app/Contents/Resources/AppIcon.icns", which the app shows and the
# check-up windows use too.
set -e
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/checkup-icon.XXXXXX")
mkdir "$work/AppIcon.iconset"
osascript tools/make-mac-icon.applescript "$work/AppIcon.iconset"
iconutil -c icns -o "kit/Computer Check-Up/Start Check-Up (Mac).app/Contents/Resources/AppIcon.icns" "$work/AppIcon.iconset"
rm -rf "$work"
echo "Made kit/Computer Check-Up/Start Check-Up (Mac).app/Contents/Resources/AppIcon.icns"
