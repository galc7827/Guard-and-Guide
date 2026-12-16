#!/bin/bash
# QAC Mac Guardian: the installer. "Install QAC Mac Guardian.app" runs this (no Terminal): it asks
# in ordinary Mac dialogs, copies the prebuilt app (inside the installer app) into /Applications (as it is, so
# its signature stays intact), makes the data folder and the reminder (a LaunchAgent), and
# keeps the uninstaller in the data folder. A "QAC helper.json" on the stick (who set the app up and
# how to reach them) is copied into the data folder for the app's "Need a hand?" box. Nothing is
# built on this Mac. Running it again upgrades in place and keeps the settings and past checks.
#
# For tests, so a test never touches the real /Applications, LaunchAgents or data folder:
#   QAC_APPS_DIR (instead of /Applications), QAC_AGENTS_DIR (instead of ~/Library/LaunchAgents),
#   QAC_DATA_DIR (instead of ~/Library/Application Support/QAC Mac Guardian),
#   QAC_NO_GUI=1 (no dialogs: install, do not open the app).
# Exit codes: 0 installed, 1 failed (it said why), 2 cancelled, 3 a newer version is already on
# this Mac (it said so; nothing was changed).
# Plain ASCII, LF line endings, no tabs.

TITLE="QAC Mac Guardian"
APP_NAME="QAC Mac Guardian.app"
# Its name before 2.0.0: an app and data folder under that name are moved over (the bundle id and
# the reminder's label never changed).
OLD_NAME="QAC Mac Updater"
LABEL="com.qac.macupdater.reminder"
VERSION="2.0.0"

HERE=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
SRC=$(cd "$HERE/../.." 2>/dev/null && pwd)
# Where the installer was opened from (the stick's QAC Guardian folder): the folder that holds
# "Install QAC Mac Guardian.app" when these files are inside it, else the folder they are in.
case "$SRC" in
  *.app/Contents/Resources) STICK=$(dirname "$(dirname "$(dirname "$SRC")")") ;;
  *) STICK="$SRC" ;;
esac
# A test override (QAC_*_DIR) is believed only when it points into a temporary folder: a stray
# or planted variable can then never make this script remove or replace anything in the real places.
# On a Mac the folder must be under /tmp or /var/folders; anywhere else the script stops.
under_temp() {
  [ "$(uname -s)" = "Darwin" ] || return 0
  case "$1" in /*) ;; *) return 1 ;; esac
  case "$1" in *"/../"*|*"/.."|*"/./"*) return 1 ;; esac
  for R in /tmp/ /private/tmp/ /var/folders/ /private/var/folders/; do
    case "$1" in "$R"?*) return 0 ;; esac
  done
  return 1
}
# override NAME DEFAULT: the value of the variable NAME if it is a safe test folder, else DEFAULT.
override() {
  eval "V=\"\${$1}\""
  if [ -n "$V" ]; then
    under_temp "$V" || { echo "Refusing $1=$V: test folders must be inside a temporary folder." >&2; exit 1; }
    printf '%s' "$V"
  else
    printf '%s' "$2"
  fi
}
APPS=$(override QAC_APPS_DIR /Applications) || exit 1
AGENTS=$(override QAC_AGENTS_DIR "$HOME/Library/LaunchAgents") || exit 1
DATA=$(override QAC_DATA_DIR "$HOME/Library/Application Support/QAC Mac Guardian") || exit 1
APP="$APPS/$APP_NAME"
OLD_APP="$APPS/$OLD_NAME.app"
OLD_DATA="$(dirname "$DATA")/$OLD_NAME"
PLIST="$AGENTS/$LABEL.plist"
GUI=1
[ "$QAC_NO_GUI" = "1" ] && GUI=0

# ask TEXT BUTTONS DEFAULT ICON: shows a dialog; prints the button chosen. Fails if cancelled.
ask() {
  if [ "$GUI" = "0" ]; then echo "$3"; return 0; fi
  /usr/bin/osascript - "$1" "$2" "$3" "$4" <<'OSA' 2>/dev/null
on run argv
  set AppleScript's text item delimiters to ","
  set theButtons to text items of (item 2 of argv)
  set theIcon to note
  if (item 4 of argv) is "stop" then set theIcon to stop
  if (item 4 of argv) is "caution" then set theIcon to caution
  set r to display dialog (item 1 of argv) with title "QAC Mac Guardian" buttons theButtons default button (item 3 of argv) with icon theIcon
  return button returned of r
end run
OSA
}

# helper_ok FILE: true when FILE is exactly { "name": "...", "contact": "..." } (either order, any
# spacing), both plain text: no quotes, backslashes or control characters inside, under 4 KB.
helper_ok() {
  local N T S V RE
  N=$(wc -c < "$1" 2>/dev/null | tr -d ' ')
  [ -n "$N" ] && [ "$N" -gt 0 ] && [ "$N" -lt 4096 ] || return 1
  # No NUL bytes (the shell would drop them silently below).
  [ "$(LC_ALL=C tr -d '\000' < "$1" | wc -c | tr -d ' ')" = "$N" ] || return 1
  T=$(LC_ALL=C tr '\r\n\t' '   ' < "$1") || return 1
  case "$T" in *[[:cntrl:]]*) return 1 ;; esac
  S='[[:space:]]*'
  V='"[^"\\]*"'
  RE="^$S\\{$S\"(name|contact)\"$S:$S$V$S,$S\"(name|contact)\"$S:$S$V$S\\}$S\$"
  [[ $T =~ $RE ]] || return 1
  [ "${BASH_REMATCH[1]}" != "${BASH_REMATCH[2]}" ]
}

fail() {
  echo "Failed: $1" >&2
  ask "$1" "OK" "OK" "stop" > /dev/null
  exit 1
}

# version_cmp A B: prints -1 when A is older than B, 0 when the same, 1 when A is newer (missing
# parts count as 0, so 1.0 is 1.0.0). Fails, printing nothing, when either is not a plain version
# number such as 1.0.1, so nothing is decided from it.
version_cmp() {
  local A B I X Y RE
  RE='^[0-9]{1,9}([.][0-9]{1,9}){0,3}$'
  for X in "$1" "$2"; do
    [[ $X =~ $RE ]] || return 1
  done
  IFS=. read -r -a A <<< "$1"
  IFS=. read -r -a B <<< "$2"
  for I in 0 1 2 3; do
    X=$((10#${A[$I]:-0}))
    Y=$((10#${B[$I]:-0}))
    if [ "$X" -lt "$Y" ]; then echo -1; return 0; fi
    if [ "$X" -gt "$Y" ]; then echo 1; return 0; fi
  done
  echo 0
}

# installed_version: the version of the app already in Applications (its Info.plist), or nothing.
installed_version() {
  local A="$APP" P V=""
  [ -d "$A" ] || A="$OLD_APP"
  P="$A/Contents/Info.plist"
  [ -f "$P" ] || return 0
  V=$(LC_ALL=C tr -d '\r\n\t' < "$P" 2>/dev/null | sed -n 's/.*<key>CFBundleShortVersionString<\/key> *<string> *\([^<]*[^< ]\) *<\/string>.*/\1/p' | head -n 1)
  if [ -z "$V" ] && [ -x /usr/bin/defaults ]; then
    V=$(/usr/bin/defaults read "$A/Contents/Info" CFBundleShortVersionString 2>/dev/null)
  fi
  printf '%s' "$V"
}

if [ ! -d "$SRC/qac/mac/bin/$APP_NAME" ]; then
  fail "Some of the installer's files are missing, so it cannot start. Copy the installer again from the QAC Guardian folder on the USB stick."
fi

# The app needs macOS 10.12 (Sierra) or newer: on an older Mac it would not open, so say so now.
# (QAC_MACOS_VERSION stands in for this Mac's version in tests.)
OSV="$QAC_MACOS_VERSION"
[ -z "$OSV" ] && [ -x /usr/bin/sw_vers ] && OSV=$(/usr/bin/sw_vers -productVersion 2>/dev/null)
TOO_OLD="QAC Mac Guardian needs macOS Sierra (10.12) or newer. This Mac has $OSV, so it cannot be installed here."
case "$OSV" in
  10.9|10.9.*|10.1[01]|10.1[01].*) fail "$TOO_OLD You can still check this Mac with Start Check-Up on the USB stick." ;;
  10.[0-8]|10.[0-8].*) fail "$TOO_OLD" ;;
esac

UPGRADE=0
SAME=0
if [ -d "$APP" ] || [ -d "$OLD_APP" ]; then
  UPGRADE=1
  # An installer from an older USB stick never quietly puts an older version back.
  OLDV=$(installed_version)
  CMP=$(version_cmp "$OLDV" "$VERSION")
  if [ "$CMP" = "1" ]; then
    NEWER="This Mac already has a newer version of QAC Mac Guardian ($OLDV). This USB stick has an older one ($VERSION), so nothing was changed."
    echo "Stopped: $NEWER" >&2
    ask "$NEWER" "OK" "OK" "note" > /dev/null
    exit 3
  fi
  [ "$CMP" = "0" ] && SAME=1
fi
if [ "$SAME" = "1" ]; then
  MSG="This version of QAC Mac Guardian is already on this Mac. This will install it again. Your settings and past checks are kept."
  GO="Install Again"
elif [ "$UPGRADE" = "1" ]; then
  MSG="QAC Mac Guardian is already on this Mac. This will update it. Your settings and past checks are kept."
  GO="Update"
else
  MSG="QAC Mac Guardian checks this Mac for problems and helps keep it up to date.

- You will find it in your Applications folder.
- Once a month, it reminds you to run a check. You can change how often in Settings.
- Your check results stay on this Mac. They are never sent anywhere."
  GO="Install"
fi
CHOICE=$(ask "$MSG" "Cancel,$GO" "$GO" "note") || exit 2
[ "$CHOICE" = "$GO" ] || exit 2

# Close the app first if it is open (also under its old name).
for A in "$APP" "$OLD_APP"; do
  if /usr/bin/pgrep -f "$A/Contents/MacOS" > /dev/null 2>&1; then
    /usr/bin/osascript - "$A" > /dev/null 2>&1 <<'OSA'
on run argv
  tell application (item 1 of argv) to quit
end run
OSA
    for i in 1 2 3 4 5 6 7 8 9 10; do
      /usr/bin/pgrep -f "$A/Contents/MacOS" > /dev/null 2>&1 || break
      sleep 1
    done
    if /usr/bin/pgrep -f "$A/Contents/MacOS" > /dev/null 2>&1; then
      fail "QAC Mac Guardian is open. Close it, then open the installer again."
    fi
  fi
done
# The app: the prebuilt copy from the stick, copied as it is so that its signature stays intact.
PRE="$SRC/qac/mac/bin/$APP_NAME"
mkdir -p "$APPS" 2>/dev/null
NEW="$APPS/.QAC Mac Guardian.installing.app"
rm -rf "$NEW"
if command -v ditto > /dev/null 2>&1; then ditto "$PRE" "$NEW"; else cp -R "$PRE" "$NEW"; fi
if [ $? -ne 0 ] || [ ! -d "$NEW" ]; then
  rm -rf "$NEW"
  fail "The app could not be put in $APPS. Make sure you are signed in as an administrator of this Mac, then try again."
fi
# It came from the stick, not the internet: clear the download mark so Mac does not ask about it.
/usr/bin/xattr -dr com.apple.quarantine "$NEW" > /dev/null 2>&1
# A stick made for Windows has no permissions: the program file and the scripts inside must be able to run.
for X in "$NEW"/Contents/MacOS/*; do
  [ -f "$X" ] && chmod 755 "$X"
done
find "$NEW" -type f -name "*.sh" -exec chmod 755 {} + > /dev/null 2>&1
# The signature must still be good; if copying spoiled it, seal the app again (ad-hoc, as it was made).
if [ -x /usr/bin/codesign ]; then
  if ! /usr/bin/codesign --verify --deep --strict "$NEW" > /dev/null 2>&1; then
    /usr/bin/codesign --force --deep --sign - "$NEW" > /dev/null 2>&1
    if ! /usr/bin/codesign --verify --deep --strict "$NEW" > /dev/null 2>&1; then
      rm -rf "$NEW"
      fail "The app on the USB stick looks damaged, so it was not installed. Set up the USB stick again, then try the installer once more."
    fi
  fi
fi
# Swap in the new app, but keep the old one until the new one is really in place.
OLD="$APPS/.QAC Mac Guardian.old.app"
rm -rf "$OLD"
if [ -e "$APP" ] && ! mv "$APP" "$OLD"; then
  rm -rf "$NEW"
  fail "The installed app could not be replaced. Close it, then try again. Nothing was changed."
fi
if ! mv "$NEW" "$APP"; then
  rm -rf "$NEW"
  [ -e "$OLD" ] && mv "$OLD" "$APP"
  fail "The app could not be put in $APPS. Make sure you are signed in as an administrator of this Mac, then try again."
fi
rm -rf "$OLD"
# The app under its old name goes (the new one is in place now).
if [ -d "$OLD_APP" ]; then
  if [ "$APPS" = "/Applications" ]; then
    LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    [ -x "$LSR" ] && "$LSR" -u "$OLD_APP" > /dev/null 2>&1
  fi
  rm -rf "$OLD_APP"
fi
# Make the Mac read the new app's details again. Otherwise macOS (10.12 at least) keeps what it
# remembered about the old copy at this place, such as the old "needs macOS 10.13", and refuses to
# open the new one. Not for a test folder (QAC_APPS_DIR), which must not be added to the Mac's list.
/usr/bin/touch "$APP" > /dev/null 2>&1
if [ "$APPS" = "/Applications" ]; then
  LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  [ -x "$LSR" ] && "$LSR" -f "$APP" > /dev/null 2>&1
fi
# The data folder and settings (kept when upgrading). The old data folder becomes the new one
# when it is a real folder and there is no new one yet.
if [ -d "$OLD_DATA" ] && [ ! -L "$OLD_DATA" ] && [ ! -e "$DATA" ] && [ ! -L "$DATA" ]; then
  mv "$OLD_DATA" "$DATA" 2> /dev/null
fi
mkdir -p "$DATA/checks"
chmod 700 "$DATA"
if [ ! -f "$DATA/settings.json" ]; then
  printf '%s\n' '{"reminder":true,"reminderDay":1}' > "$DATA/settings.json"
fi
# "Need a hand?": QAC helper.json from the top of the stick, else from the stick's QAC Guardian folder
# (the same order as on Windows): the first one that is the small plain file the app expects is
# copied (never printed). A file saved with a byte order mark (as some Windows editors do) is fine;
# the mark is left out. If there are helper files but none is valid, the older copy is removed.
# With no such file on the stick at all, the one already on this Mac stays (it may have been set in
# the app's Settings).
HELPER="$DATA/QAC helper.json"
OFFERED=0
COPIED=0
TMPH="$DATA/.helper.$$"
for H in "$(dirname "$STICK")/QAC helper.json" "$STICK/QAC helper.json"; do
  [ -e "$H" ] || [ -L "$H" ] || continue
  OFFERED=1
  [ -f "$H" ] && [ ! -L "$H" ] || continue
  rm -f "$TMPH" "$TMPH.b"
  if cp "$H" "$TMPH" > /dev/null 2>&1; then
    if [ "$(head -c 3 "$TMPH" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "efbbbf" ]; then
      tail -c +4 "$TMPH" > "$TMPH.b" 2>/dev/null && mv -f "$TMPH.b" "$TMPH" > /dev/null 2>&1
    fi
    if helper_ok "$TMPH"; then
      chmod 600 "$TMPH"
      mv -f "$TMPH" "$HELPER" > /dev/null 2>&1 && COPIED=1
    fi
  fi
  rm -f "$TMPH" "$TMPH.b"
  [ "$COPIED" = "1" ] && break
done
[ "$OFFERED" = "1" ] && [ "$COPIED" = "0" ] && rm -f "$HELPER"
# The uninstaller (the app's Settings runs this one). It is not inside the app, so the app's signature stays intact.
cp "$SRC/qac/install/uninstall-qac-mac.sh" "$DATA/uninstall-qac-mac.sh"
chmod 755 "$DATA/uninstall-qac-mac.sh"
REMINDER=true
DAY=1
EVERY=month
WDAY=1
if [ -f "$DATA/settings.json" ]; then
  grep -q '"reminder" *: *false' "$DATA/settings.json" && REMINDER=false
  D=$(sed -n 's/.*"reminderDay" *: *\([0-9][0-9]*\).*/\1/p' "$DATA/settings.json" | head -n 1)
  case "$D" in [1-9]|[1-9][0-9]) DAY="$D" ;; esac
  E=$(sed -n 's/.*"reminderEvery" *: *"\([a-z]*\)".*/\1/p' "$DATA/settings.json" | head -n 1)
  case "$E" in day|week) EVERY="$E" ;; esac
  W=$(sed -n 's/.*"reminderWeekday" *: *\([0-9][0-9]*\).*/\1/p' "$DATA/settings.json" | head -n 1)
  case "$W" in [1-7]) WDAY="$W" ;; esac
fi
[ "$DAY" -lt 1 ] 2>/dev/null && DAY=1
[ "$DAY" -gt 28 ] 2>/dev/null && DAY=28
[ "$WDAY" -lt 1 ] 2>/dev/null && WDAY=1
[ "$WDAY" -gt 7 ] 2>/dev/null && WDAY=7
# launchd's StartCalendarInterval: the day of the month, the weekday (1 Monday to 7 Sunday), or
# every day (the hour alone).
WHEN="    <key>Day</key>
    <integer>$DAY</integer>
"
[ "$EVERY" = "week" ] && WHEN="    <key>Weekday</key>
    <integer>$WDAY</integer>
"
[ "$EVERY" = "day" ] && WHEN=""

# The reminder: a LaunchAgent that opens the app with --reminder at 10:00 on the chosen days.
UIDN=$(id -u)
if [ -z "$QAC_AGENTS_DIR" ]; then
  /bin/launchctl bootout "gui/$UIDN" "$PLIST" > /dev/null 2>&1 || /bin/launchctl unload "$PLIST" > /dev/null 2>&1
fi
WARN=""
if [ "$REMINDER" = "true" ]; then
  mkdir -p "$AGENTS"
  APPX=$(printf '%s' "$APP" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')
  cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/open</string>
    <string>-a</string>
    <string>$APPX</string>
    <string>--args</string>
    <string>--reminder</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict>
${WHEN}    <key>Hour</key>
    <integer>10</integer>
    <key>Minute</key>
    <integer>0</integer>
  </dict>
</dict>
</plist>
PLISTEOF
  chmod 644 "$PLIST"
  if [ -z "$QAC_AGENTS_DIR" ]; then
    /bin/launchctl bootstrap "gui/$UIDN" "$PLIST" > /dev/null 2>&1 || /bin/launchctl load "$PLIST" > /dev/null 2>&1 || WARN="The reminder could not be switched on. You can turn it on later in the app's Settings."
  fi
else
  rm -f "$PLIST"
fi

if [ "$SAME" = "1" ]; then DONE="QAC Mac Guardian is installed again."
elif [ "$UPGRADE" = "1" ]; then DONE="QAC Mac Guardian is updated."
else DONE="QAC Mac Guardian is installed."; fi
DONE="$DONE You can find it in your Applications folder."
[ -n "$WARN" ] && DONE="$DONE

$WARN"
echo "Installed $VERSION: $APP"
OPEN=$(ask "$DONE" "Close,Open QAC Mac Guardian" "Open QAC Mac Guardian" "note") || exit 0
if [ "$GUI" = "1" ] && [ "$OPEN" = "Open QAC Mac Guardian" ]; then
  /usr/bin/open "$APP" > /dev/null 2>&1
fi
exit 0
