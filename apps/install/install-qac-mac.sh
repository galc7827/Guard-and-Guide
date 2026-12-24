#!/bin/bash
# Guard & Guide: the installer. "Install Guard & Guide.app" runs this (no Terminal): it asks
# in ordinary Mac dialogs, copies the prebuilt app (inside the installer app) into /Applications (as it is, so
# its signature stays intact), makes the data folder, sets the reminder with the app's own script, and
# keeps the uninstaller in the data folder. Nothing is built or signed on this Mac. Running it again upgrades in place and keeps the settings and past checks.
#
# For tests, so a test never touches the real /Applications, LaunchAgents or data folder:
#   QAC_APPS_DIR (instead of /Applications), QAC_AGENTS_DIR (instead of ~/Library/LaunchAgents),
#   QAC_DATA_DIR (instead of ~/Library/Application Support/Guard and Guide),
#   QAC_NO_GUI=1 (no dialogs: their words go to the error output; install, do not open the app).
# Exit codes: 0 installed, 1 failed (it said why), 2 cancelled, 3 a newer version is already on
# this Mac (it said so; nothing was changed).
# Plain ASCII, LF line endings, no tabs.

TITLE="Guard & Guide"
APP_NAME="Guard & Guide.app"
# Its earlier names, the newest first: QAC Mac Guardian (2.0.0 to 2.6.x) and QAC Mac Updater (before
# 2.0.0). An app and data folder under one of them are moved over: the bundle id and the reminder's
# label never changed, and an old app is removed only when it is this app (its bundle id).
OLD_NAMES=("QAC Mac Guardian" "QAC Mac Updater")
BUNDLE_ID="com.qac.macupdater"
LABEL="com.qac.macupdater.reminder"
VERSION="2.8.4"

HERE=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
SRC=$(cd "$HERE/../.." 2>/dev/null && pwd)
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
override QAC_AGENTS_DIR "" > /dev/null || exit 1   # (the app's reminder.sh uses it)
DATA=$(override QAC_DATA_DIR "$HOME/Library/Application Support/Guard and Guide") || exit 1
APP="$APPS/$APP_NAME"
GUI=1
[ "$QAC_NO_GUI" = "1" ] && GUI=0

# ask TEXT BUTTONS DEFAULT [stop]: shows a dialog with the logo (or the stop sign), and | between the
# names of the buttons; prints the button chosen. Fails if cancelled.
ask() {
  if [ "$GUI" = "0" ]; then echo "$1" >&2; echo "$3"; return 0; fi
  /usr/bin/osascript - "$1" "$2" "$3" "$4" "$SRC/AppIcon.icns" <<'OSA' 2>/dev/null
on run argv
  set AppleScript's text item delimiters to "|"
  set theButtons to text items of (item 2 of argv)
  set theIcon to note
  try
    set theIcon to (POSIX file (item 5 of argv)) as alias
  end try
  if (item 4 of argv) is "stop" then set theIcon to stop
  set r to display dialog (item 1 of argv) with title "Guard & Guide" buttons theButtons default button (item 3 of argv) with icon theIcon
  return button returned of r
end run
OSA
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

# plist_value APP KEY: a value from the app's Info.plist, or nothing.
plist_value() {
  local P="$1/Contents/Info.plist" V=""
  [ -f "$P" ] || return 0
  V=$(LC_ALL=C tr -d '\r\n\t' < "$P" 2>/dev/null | sed -n "s/.*<key>$2<\\/key> *<string> *\\([^<]*[^< ]\\) *<\\/string>.*/\\1/p" | head -n 1)
  if [ -z "$V" ] && [ -x /usr/bin/defaults ]; then
    V=$(/usr/bin/defaults read "$1/Contents/Info" "$2" 2>/dev/null)
  fi
  printf '%s' "$V"
}

# is_ours APP: true when APP is a real folder (not a link) and this app, by its bundle id. What another
# account installed may be closed to this one (as releases up to 2.8.3 are): then its name has to do.
is_ours() {
  [ -d "$1" ] && [ ! -L "$1" ] && { [ ! -x "$1" ] || [ "$(plist_value "$1" CFBundleIdentifier)" = "$BUNDLE_ID" ]; }
}

# The app under an earlier name that is in Applications (the newest name first), if any.
OLD_APPS=()
for N in "${OLD_NAMES[@]}"; do
  is_ours "$APPS/$N.app" && OLD_APPS+=("$APPS/$N.app")
done

# installed_version: the version of the app already in Applications (its Info.plist), or nothing.
installed_version() {
  local A="$APP"
  [ -d "$A" ] || A="${OLD_APPS[0]}"
  [ -n "$A" ] || return 0
  plist_value "$A" CFBundleShortVersionString
}

if [ ! -d "$SRC/qac/mac/bin/$APP_NAME" ]; then
  fail "Some of the installer's files are missing, so it cannot start. Download the installer again."
fi

# The app needs macOS 10.12 (Sierra) or newer: on an older Mac it would not open, so say so now.
# (QAC_MACOS_VERSION stands in for this Mac's version in tests.)
OSV="$QAC_MACOS_VERSION"
[ -z "$OSV" ] && [ -x /usr/bin/sw_vers ] && OSV=$(/usr/bin/sw_vers -productVersion 2>/dev/null)
TOO_OLD="Guard & Guide needs macOS Sierra (10.12) or newer. This Mac has $OSV, so it cannot be installed here."
case "$OSV" in
  10.9|10.9.*|10.1[01]|10.1[01].*) fail "$TOO_OLD" ;;
  10.[0-8]|10.[0-8].*) fail "$TOO_OLD" ;;
esac

UPGRADE=0
SAME=0
# The earlier name it still has on this Mac, if any.
OLD_NAME=""
[ -d "$APP" ] || [ "${#OLD_APPS[@]}" = "0" ] || OLD_NAME=$(basename "${OLD_APPS[0]}" .app)
if [ -d "$APP" ] || [ "${#OLD_APPS[@]}" -gt 0 ]; then
  UPGRADE=1
  # An older installer never quietly puts an older version back.
  OLDV=$(installed_version)
  CMP=$(version_cmp "$OLDV" "$VERSION")
  if [ "$CMP" = "1" ]; then
    NEWER="This Mac already has a newer version of Guard & Guide ($OLDV). This installer has an older one ($VERSION), so nothing was changed."
    echo "Stopped: $NEWER" >&2
    ask "$NEWER" "OK" "OK" > /dev/null
    exit 3
  fi
  [ "$CMP" = "0" ] && SAME=1
fi
if [ "$SAME" = "1" ]; then
  MSG="This version of Guard & Guide is already on this Mac. This will install it again. Your settings and past checks are kept."
  GO="Install Again"
elif [ "$UPGRADE" = "1" ]; then
  MSG="Guard & Guide is already on this Mac. This will update it. Your settings and past checks are kept."
  [ -n "$OLD_NAME" ] && MSG="$OLD_NAME is on this Mac. This will update it to Guard & Guide, its new name. Your settings and past checks are kept."
  GO="Update"
else
  MSG="Guard & Guide checks this Mac, helps keep it up to date, and teaches how to stay safe online. It is free, with no ads and nothing to buy.

- It adds the app and a reminder. You can remove them any time in the app, under Settings.
- Once a month, it reminds you to check this Mac. You can change this or turn it off in Settings.
- Your check results stay on this Mac. They are never sent anywhere.

Free to use and share, under the MIT License."
  GO="Install"
fi
CHOICE=$(ask "$MSG

Version $VERSION. Made by Craft and Logic Studio." "Cancel|$GO" "$GO") || exit 2
[ "$CHOICE" = "$GO" ] || exit 2

# A reminder that waits for an answer closes (it is a process of the LaunchAgent; the app is not).
[ -z "$QAC_AGENTS_DIR" ] && /bin/launchctl kill SIGTERM "gui/$(id -u)/$LABEL" > /dev/null 2>&1 && sleep 1
# open_in here|elsewhere APP: true when APP is open in this account, or in another one on this Mac (ps shows
# the programs of every account).
open_in() {
  ps -axww -o uid= -o command= 2> /dev/null | IN="$1" PROGRAM="$2/Contents/MacOS/" ME=$(id -u) LC_ALL=C awk '
    index($0, ENVIRON["PROGRAM"]) && ($1 == ENVIRON["ME"]) == (ENVIRON["IN"] == "here") { YES = 1 } END { exit !YES }'
}
# Close the app first if it is open (also under an earlier name). In another account this person can neither
# see nor close it.
for A in "$APP" "${OLD_APPS[@]}"; do
  open_in elsewhere "$A" && fail "$(basename "$A" .app) is open in another account on this Mac. Close it there, or restart the Mac, then open the installer again."
  if open_in here "$A"; then
    /usr/bin/osascript - "$A" > /dev/null 2>&1 <<'OSA'
on run argv
  tell application (item 1 of argv) to quit
end run
OSA
    for i in 1 2 3 4 5 6 7 8 9 10; do
      open_in here "$A" || break
      sleep 1
    done
    open_in here "$A" && fail "$(basename "$A" .app) is open. Close it, then open the installer again."
  fi
done
# The app: the prebuilt copy inside the installer, copied as it is so that its signature stays intact.
PRE="$SRC/qac/mac/bin/$APP_NAME"
mkdir -p "$APPS" 2>/dev/null
# What an earlier install left goes, but not when another account owns it. So the names used now are new
# ones each time, and such a leftover is never in the way.
for N in "Guard & Guide" "${OLD_NAMES[@]}"; do
  rm -rf "$APPS/.$N.installing"*.app "$APPS/.$N.old"*.app 2> /dev/null
done
NEW="$APPS/.Guard & Guide.installing-$(date +%s)-$$.app"
OLD="$APPS/.Guard & Guide.old-$(date +%s)-$$.app"
# cannot_put: stops, and says why the app could not be put in Applications.
cannot_put() {
  local ROOM
  rm -rf "$NEW"
  ROOM=$(df -k "$APPS" 2>/dev/null | awk 'END { for (I = 2; I <= NF; I++) if ($I ~ /%$/) { print $(I - 1); exit } }')
  [ "${ROOM:-51200}" -lt 51200 ] && fail "There is not enough room on this Mac: Guard & Guide needs about 50 MB. Free up some space, then open the installer again."
  fail "The app could not be put in $APPS. Make sure you are signed in as an administrator of this Mac, then open the installer again."
}
if command -v ditto > /dev/null 2>&1; then ditto "$PRE" "$NEW"; else cp -R "$PRE" "$NEW"; fi
if [ $? -ne 0 ] || [ ! -d "$NEW" ]; then cannot_put; fi
# Every account on this Mac may open the app, and only this one may change it (a release is put together on
# Windows, and its folders are closed to all but their owner). The program file and the scripts inside must
# be able to run.
chmod -R u=rwX,go=rX "$NEW"
for X in "$NEW"/Contents/MacOS/*; do
  [ -f "$X" ] && chmod 755 "$X"
done
find "$NEW" -type f -name "*.sh" -exec chmod 755 {} + > /dev/null 2>&1
# Its signature must be good. An app that was damaged or changed is not installed, and never signed again here.
if [ -x /usr/bin/codesign ] && ! /usr/bin/codesign --verify --deep --strict "$NEW" > /dev/null 2>&1; then
  rm -rf "$NEW"
  fail "The app inside the installer looks damaged, so it was not installed. Download the installer again, then try once more."
fi
# From a downloaded installer the app has the download mark too, and macOS would run it from a temporary
# place and not from Applications. The mark goes when the Mac's own check (Gatekeeper) accepts the app
# here and now; if not, it stays, and the Mac decides when the app is opened.
if /usr/sbin/spctl --assess --type execute "$NEW" > /dev/null 2>&1; then
  /usr/bin/xattr -dr com.apple.quarantine "$NEW" > /dev/null 2>&1
fi
# An app that was locked (in the Finder, under Get Info) can be neither moved nor removed: unlock it.
/usr/bin/chflags -R nouchg "$APP" "${OLD_APPS[@]}" 2> /dev/null
# Swap in the new app, but keep the old one until the new one is really in place.
if [ -e "$APP" ] && ! mv "$APP" "$OLD"; then
  rm -rf "$NEW"
  fail "The installed app could not be replaced. Restart the Mac, then open the installer again. Nothing was changed."
fi
if ! mv "$NEW" "$APP"; then
  [ -e "$OLD" ] && mv "$OLD" "$APP"
  cannot_put
fi
rm -rf "$OLD" 2> /dev/null
WARN=""
# The app under an earlier name goes (the new one is in place now): only when it is this app.
for A in "${OLD_APPS[@]}"; do
  is_ours "$A" || continue
  if [ "$APPS" = "/Applications" ]; then
    LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    [ -x "$LSR" ] && "$LSR" -u "$A" > /dev/null 2>&1
  fi
  rm -rf "$A" 2> /dev/null
  [ -e "$A" ] && WARN="$(basename "$A" .app) could not be removed, because another account on this Mac installed it. You can drag it from your Applications folder to the Trash."
done
# Make the Mac read the new app's details again. Otherwise macOS (10.12 at least) keeps what it
# remembered about the old copy at this place, such as the old "needs macOS 10.13", and refuses to
# open the new one. Not for a test folder (QAC_APPS_DIR), which must not be added to the Mac's list.
/usr/bin/touch "$APP" > /dev/null 2>&1
if [ "$APPS" = "/Applications" ]; then
  LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  [ -x "$LSR" ] && "$LSR" -f "$APP" > /dev/null 2>&1
fi
# The data folder and settings (kept when upgrading). The data folder under the newest earlier
# name that has one becomes the new one when it is a real folder and there is no new one yet (an
# older one is never moved in its place). If the move fails, the installer stops before a fresh
# folder is made, so running it again still moves the past checks over.
for N in "${OLD_NAMES[@]}"; do
  OLD_DATA="$(dirname "$DATA")/$N"
  if [ -d "$OLD_DATA" ] && [ ! -L "$OLD_DATA" ]; then
    if [ ! -e "$DATA" ] && [ ! -L "$DATA" ]; then
      mv "$OLD_DATA" "$DATA" 2> /dev/null || fail "Your past checks could not be moved over from the earlier version. Restart the Mac, then run the installer again."
    fi
    break
  fi
done
mkdir -p "$DATA/checks"
chmod 700 "$DATA"
if [ ! -f "$DATA/settings.json" ]; then
  printf '%s\n' '{"reminder":true,"reminderDay":1}' > "$DATA/settings.json"
fi
# Earlier versions kept a helper contact in the data folder; the app no longer
# has that box, so the old file goes (quietly: it never stops the install). A file of that
# name beside the installer is never read or copied.
rm -f "$DATA/QAC helper.json" > /dev/null 2>&1 || true
# The uninstaller (the app's Settings runs this one). It is not inside the app, so the app's signature stays intact.
cp "$SRC/qac/install/uninstall-qac-mac.sh" "$DATA/uninstall-qac-mac.sh"
chmod 755 "$DATA/uninstall-qac-mac.sh"
# The reminder, as the settings say, by the app's own script: the one that Settings in the app uses.
# (It knows which days there are. A number of three digits or more is damage, and would wrap around.)
setting() { sed -n "s/.*\"$1\" *: *\"\{0,1\}\([a-z0-9]*\).*/\1/p" "$DATA/settings.json" | head -n 1; }
DAY=$(setting reminderDay)
WDAY=$(setting reminderWeekday)
case "$DAY" in ???*) DAY=1 ;; esac
case "$WDAY" in ???*) WDAY=1 ;; esac
REMINDER="$APP/Contents/Resources/qac/mac/reminder.sh"
if [ "$(setting reminder)" = "false" ]; then
  /bin/bash "$REMINDER" off > /dev/null 2>&1
elif ! /bin/bash "$REMINDER" on "$APP" "$DAY" "$(setting reminderEvery)" "$WDAY" > /dev/null 2>&1; then
  # (macOS did not take it: it is off, and Settings shows it so)
  sed 's/\("reminder" *: *\)true/\1false/' "$DATA/settings.json" > "$DATA/settings.tmp" && mv -f "$DATA/settings.tmp" "$DATA/settings.json"
  [ -n "$WARN" ] && WARN="$WARN

"
  WARN="${WARN}The reminder could not be set up. You can turn it on later in the app's Settings."
fi

if [ "$SAME" = "1" ]; then DONE="Guard & Guide is installed again."
elif [ -n "$OLD_NAME" ]; then DONE="$OLD_NAME is now called Guard & Guide."
elif [ "$UPGRADE" = "1" ]; then DONE="Guard & Guide is updated."
else DONE="Guard & Guide is installed."; fi
DONE="$DONE You can find it in your Applications folder."
[ -n "$OLD_NAME" ] && DONE="$DONE If $OLD_NAME is in your Dock, drag that old icon out and put Guard & Guide there instead."
[ -n "$WARN" ] && DONE="$DONE

$WARN"
echo "Installed $VERSION: $APP"
OPEN=$(ask "$DONE" "Close|Open Guard & Guide" "Open Guard & Guide") || exit 0
if [ "$GUI" = "1" ] && [ "$OPEN" = "Open Guard & Guide" ]; then
  /usr/bin/open "$APP" > /dev/null 2>&1
fi
exit 0
