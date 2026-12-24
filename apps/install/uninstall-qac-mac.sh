#!/bin/bash
# Guard & Guide: removes the app, its reminder, its settings and (unless asked to keep
# them) its past checks, and what is left of it under an earlier name. Run from the app's Settings. It asks in ordinary Mac
# dialogs whether to keep the past checks. The app goes first: when it cannot be removed, nothing else is.
#   --keep-checks     keep the past checks (no question)
#   --remove-checks   remove them too (no question)
#   --quiet           no dialogs (tests: their words go to the error output); the checks are removed unless --keep-checks
# For tests: QAC_APPS_DIR, QAC_AGENTS_DIR, QAC_DATA_DIR as for the installer.
# Exit codes: 0 removed, 1 failed (it said why; nothing was changed), 2 cancelled.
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
trap 'rm -rf "$QAC_UNINSTALL_COPY"' EXIT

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
APPS=$(override QAC_APPS_DIR /Applications) || exit 1
AGENTS=$(override QAC_AGENTS_DIR "$HOME/Library/LaunchAgents") || exit 1
DATA=$(override QAC_DATA_DIR "$HOME/Library/Application Support/Guard and Guide") || exit 1
APP="$APPS/$APP_NAME"
PLIST="$AGENTS/$LABEL.plist"
# The logo for the dialogs: a copy, because the app goes.
cp "$APP/Contents/Resources/AppIcon.icns" "$QAC_UNINSTALL_COPY/" 2> /dev/null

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
# The app under an earlier name (a real folder, not a link, that is this app). One that another account
# installed may be closed to this one (as releases up to 2.8.3 are): then its name has to do.
OLD_APPS=()
for N in "${OLD_NAMES[@]}"; do
  A="$APPS/$N.app"
  [ -d "$A" ] && [ ! -L "$A" ] && { [ ! -x "$A" ] || [ "$(bundle_id "$A")" = "$BUNDLE_ID" ]; } && OLD_APPS+=("$A")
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

# ask TEXT BUTTONS DEFAULT [stop]: a dialog, as in the installer.
ask() {
  if [ "$QUIET" = "1" ]; then echo "$1" >&2; echo "$3"; return 0; fi
  /usr/bin/osascript - "$1" "$2" "$3" "$4" "$QAC_UNINSTALL_COPY/AppIcon.icns" <<'OSA' 2>/dev/null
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

if [ "$KEEP" = "ask" ]; then
  C=$(ask "This removes Guard & Guide and its reminder from this Mac. If other people use this Mac, the app goes for them too; their reminder and past checks stay in their own accounts.

Do you want to keep your past computer checks, in case you install it again later?" "Cancel|Remove everything|Remove, keep my checks" "Remove, keep my checks") || exit 2
  case "$C" in
    "Remove, keep my checks") KEEP=yes ;;
    "Remove everything") KEEP=no ;;
    *) exit 2 ;;
  esac
fi

# A reminder that waits for an answer closes (it is a process of the LaunchAgent; the app is not).
[ -z "$QAC_AGENTS_DIR" ] && /bin/launchctl kill SIGTERM "gui/$(id -u)/$LABEL" > /dev/null 2>&1 && sleep 1
# open_in here|elsewhere APP: true when APP is open in this account, or in another one on this Mac (ps shows
# the programs of every account).
open_in() {
  ps -axww -o uid= -o command= 2> /dev/null | IN="$1" PROGRAM="$2/Contents/MacOS/" ME=$(id -u) LC_ALL=C awk '
    index($0, ENVIRON["PROGRAM"]) && ($1 == ENVIRON["ME"]) == (ENVIRON["IN"] == "here") { YES = 1 } END { exit !YES }'
}
# Close the app if it is open (also under an earlier name). In another account this person can neither see
# nor close it.
FOUND=0
for A in "$APP" "${OLD_APPS[@]}"; do
  [ -e "$A" ] && FOUND=1
  open_in elsewhere "$A" && fail "$(basename "$A" .app) is open in another account on this Mac. Close it there, or restart the Mac, then choose Uninstall again."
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
  fi
done

# All of it in Applications: the app, one under an earlier name, and the hidden copies that an update could not
# take away because another account installed them.
ALL=("$APP" "${OLD_APPS[@]}")
for N in "Guard & Guide" "${OLD_NAMES[@]}"; do
  for A in "$APPS/.$N.installing"*.app "$APPS/.$N.old"*.app; do [ -e "$A" ] && ALL+=("$A"); done
done
# still_there: true when some of it could not be removed.
still_there() {
  for A in "${ALL[@]}"; do [ -e "$A" ] && return 0; done
  return 1
}
# (one that was locked, in the Finder under Get Info, would only be emptied: unlock it first)
/usr/bin/chflags -R nouchg "${ALL[@]}" 2> /dev/null
rm -rf "$APP" 2> /dev/null
[ -e "$APP" ] || rm -rf "${ALL[@]}" 2> /dev/null
if still_there && [ "$QUIET" = "0" ]; then
  # Another account put it there: the Mac's own window asks for an administrator's password, once.
  /usr/bin/osascript - "${ALL[@]}" > /dev/null 2>&1 <<'OSA'
on run argv
  set cmd to "/bin/rm -rf"
  repeat with a in argv
    set cmd to cmd & " " & quoted form of (a as text)
  end repeat
  do shell script cmd with prompt "Another account on this Mac installed Guard & Guide. Removing it needs the password of an administrator of this Mac." with administrator privileges
end run
OSA
fi
[ -e "$APP" ] && fail "Guard & Guide could not be removed, because another account on this Mac installed it. Nothing was changed. To remove it, choose Uninstall again and enter the password of an administrator of this Mac."
WARN=""
for A in "${OLD_APPS[@]}"; do
  [ -e "$A" ] && WARN="$(basename "$A" .app) could not be removed, because another account on this Mac installed it. You can drag it from your Applications folder to the Trash."
done
if [ -z "$QAC_AGENTS_DIR" ]; then
  /bin/launchctl bootout "gui/$(id -u)" "$PLIST" > /dev/null 2>&1 || /bin/launchctl unload "$PLIST" > /dev/null 2>&1
fi
rm -f "$PLIST"
# The data folder, and one under an earlier name (a real folder, never a link's target).
DATAS=("$DATA")
for N in "${OLD_NAMES[@]}"; do
  D="$(dirname "$DATA")/$N"
  [ -d "$D" ] && [ ! -L "$D" ] && DATAS+=("$D")
done
KEPT=0
for D in "${DATAS[@]}"; do
  if [ "$KEEP" = "yes" ]; then
    rm -f "$D/settings.json" "$D/lessons-progress.json" "$D/contact.json" "$D/uninstall-qac-mac.sh" "$D/QAC helper.json"
    rmdir "$D/checks" "$D" > /dev/null 2>&1
    [ -n "$(ls "$D/checks" 2> /dev/null)" ] && KEPT=1
  else
    rm -rf "$D"
  fi
done
echo "Removed."
MSG="Guard & Guide has been removed."
[ "$FOUND" = "0" ] && MSG="The reminder and settings of Guard & Guide have been removed. The app itself is not in your Applications folder: to finish, drag it to the Trash."
[ "$KEPT" = "1" ] && MSG="$MSG Your past checks were kept on this Mac."
[ -n "$WARN" ] && MSG="$MSG

$WARN"
ask "$MSG" "OK" "OK" > /dev/null
exit 0
