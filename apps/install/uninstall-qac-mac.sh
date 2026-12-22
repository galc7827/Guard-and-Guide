#!/bin/bash
# Guard & Guide: removes the app, its reminder, its settings and (unless asked to keep
# them) its past checks, and what is left of it under an earlier name. Run from the app's Settings. It asks in ordinary Mac
# dialogs whether to keep the past checks.
#   --keep-checks     keep the past checks (no question)
#   --remove-checks   remove them too (no question)
#   --quiet           no dialogs (tests); the checks are removed unless --keep-checks
# For tests: QAC_APPS_DIR, QAC_AGENTS_DIR, QAC_DATA_DIR as for the installer.
# Plain ASCII, LF line endings, no tabs.

# Run from a copy, because the app (this file's folder) is about to be removed.
# QAC_UNINSTALL_COPY is believed only when this very file is the copy inside it.
if [ -n "$QAC_UNINSTALL_COPY" ] && [ "$0" != "$QAC_UNINSTALL_COPY/u.sh" ]; then unset QAC_UNINSTALL_COPY; fi
case "$QAC_UNINSTALL_COPY" in */qac-uninstall.??????) ;; *) unset QAC_UNINSTALL_COPY ;; esac
if [ -z "$QAC_UNINSTALL_COPY" ]; then
  TMPD=$(mktemp -d "${TMPDIR:-/tmp}/qac-uninstall.XXXXXX") || exit 1
  cp "$0" "$TMPD/u.sh" || exit 1
  export QAC_UNINSTALL_COPY="$TMPD"
  exec /bin/bash "$TMPD/u.sh" "$@"
fi

APP_NAME="Guard & Guide.app"
# Its earlier names (as in the installer): an app under one of them is removed only when it is this
# app (its bundle id); a data folder under one of them is treated as the data folder is.
OLD_NAMES=("QAC Mac Guardian" "QAC Mac Updater")
BUNDLE_ID="com.qac.macupdater"
LABEL="com.qac.macupdater.reminder"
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
APPS=$(override QAC_APPS_DIR /Applications) || { rm -rf "$QAC_UNINSTALL_COPY"; exit 1; }
AGENTS=$(override QAC_AGENTS_DIR "$HOME/Library/LaunchAgents") || { rm -rf "$QAC_UNINSTALL_COPY"; exit 1; }
DATA=$(override QAC_DATA_DIR "$HOME/Library/Application Support/Guard and Guide") || { rm -rf "$QAC_UNINSTALL_COPY"; exit 1; }
APP="$APPS/$APP_NAME"
PLIST="$AGENTS/$LABEL.plist"

# The bundle id in an app's Info.plist, or nothing.
bundle_id() {
  local P="$1/Contents/Info.plist" V=""
  [ -f "$P" ] || return 0
  V=$(LC_ALL=C tr -d '\r\n\t' < "$P" 2>/dev/null | sed -n 's/.*<key>CFBundleIdentifier<\/key> *<string> *\([^<]*[^< ]\) *<\/string>.*/\1/p' | head -n 1)
  if [ -z "$V" ] && [ -x /usr/bin/defaults ]; then
    V=$(/usr/bin/defaults read "$1/Contents/Info" CFBundleIdentifier 2>/dev/null)
  fi
  printf '%s' "$V"
}
# The app under an earlier name (a real folder, not a link, that is this app).
OLD_APPS=()
for N in "${OLD_NAMES[@]}"; do
  A="$APPS/$N.app"
  [ -d "$A" ] && [ ! -L "$A" ] && [ "$(bundle_id "$A")" = "$BUNDLE_ID" ] && OLD_APPS+=("$A")
done

KEEP=ask
QUIET=0
for a in "$@"; do
  case "$a" in
    --keep-checks) KEEP=yes ;;
    --remove-checks) KEEP=no ;;
    --quiet) QUIET=1; [ "$KEEP" = "ask" ] && KEEP=no ;;
  esac
done

ask() {
  if [ "$QUIET" = "1" ]; then echo "$3"; return 0; fi
  /usr/bin/osascript - "$1" "$2" "$3" "$4" <<'OSA' 2>/dev/null
on run argv
  set AppleScript's text item delimiters to ","
  set theButtons to text items of (item 2 of argv)
  set theIcon to note
  if (item 4 of argv) is "caution" then set theIcon to caution
  set r to display dialog (item 1 of argv) with title "Guard & Guide" buttons theButtons default button (item 3 of argv) with icon theIcon
  return button returned of r
end run
OSA
}

if [ "$KEEP" = "ask" ]; then
  C=$(ask "This removes Guard & Guide from this Mac.

Do you want to keep your past computer checks, in case you install it again later?" "Cancel,Remove everything,Keep my checks" "Keep my checks" "note") || { rm -rf "$QAC_UNINSTALL_COPY"; exit 2; }
  case "$C" in
    "Keep my checks") KEEP=yes ;;
    "Remove everything") KEEP=no ;;
    *) rm -rf "$QAC_UNINSTALL_COPY"; exit 2 ;;
  esac
fi

# Close the app if it is open (also under an earlier name).
for A in "$APP" "${OLD_APPS[@]}"; do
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
  fi
done

if [ -z "$QAC_AGENTS_DIR" ]; then
  /bin/launchctl bootout "gui/$(id -u)" "$PLIST" > /dev/null 2>&1 || /bin/launchctl unload "$PLIST" > /dev/null 2>&1
fi
rm -f "$PLIST"
rm -rf "$APP"
for A in "${OLD_APPS[@]}"; do rm -rf "$A"; done
# The data folder, and one under an earlier name (a real folder, never a link's target).
DATAS=("$DATA")
for N in "${OLD_NAMES[@]}"; do
  D="$(dirname "$DATA")/$N"
  [ -d "$D" ] && [ ! -L "$D" ] && DATAS+=("$D")
done
for D in "${DATAS[@]}"; do
  if [ "$KEEP" = "yes" ]; then
    rm -f "$D/settings.json" "$D/lessons-progress.json" "$D/contact.json" "$D/uninstall-qac-mac.sh" "$D/QAC helper.json"
    rmdir "$D/checks" "$D" > /dev/null 2>&1
  else
    rm -rf "$D"
  fi
done
rm -rf "$QAC_UNINSTALL_COPY"
echo "Removed."
MSG="Guard & Guide has been removed."
[ "$KEEP" = "yes" ] && MSG="$MSG Your past checks were kept."
ask "$MSG" "OK" "OK" "note" > /dev/null
exit 0
