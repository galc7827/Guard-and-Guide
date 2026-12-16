#!/bin/bash
#
# Computer Check-Up Kit - update and clean up this Mac (the UPDATE step)
#
# Opens the update window. It lists every app on this Mac that is not Apple's own (from the
# BEFORE check-up), flags the ones the report would question, and says which can be updated
# and how; each gets a choice (Update, Remove or Keep). macOS and App Store updates have a
# switch each. Then it does what was chosen, shows each step as it goes, and saves what
# happened in the visit's update.json for the report. A program can also be ignored (not
# suggested again) or, while the work runs, skipped. Without internet it says so and waits.
#
#   Updates   with Homebrew, for programs Homebrew installed, and with Microsoft AutoUpdate,
#             for Office, Teams, Edge and other Microsoft apps. For every other app the window
#             says whether a newer version exists (from Homebrew's public list of apps, read
#             from formulae.brew.sh; nothing is sent) and how that app updates itself.
#   Removing  apps go to the Trash through Finder; Homebrew's apps are uninstalled by Homebrew.
#   macOS     Software Update and the App Store are opened, to install there.
#
# It never restarts the Mac, never types or stores a password, never closes an open app (it
# waits for you to quit it, or for you to press "Quit it for me"), and never touches Apple's
# own apps.
#
# Start Check-Up runs this when you choose UPDATE.
#
# Usage:  bash update-mac.sh --visit DIR [options]
#   --visit DIR          the visit folder; its before.json says what is on this Mac
#   --nickname TEXT      the Mac's nickname, shown in the window
#   --dry-run            show everything, change nothing, save nothing
#   --plan-file FILE     carry out a JSON plan with no window (tests and automation):
#                        {"programs":[{"name","id","action","kind","path"}],"macosUpdates":true,"appStore":true}
#                        update: kind formula|cask (id = Homebrew name) or msupdate (id = its app id)
#                        remove: kind cask (id = Homebrew name) or app (path = the app from before.json)
#   --list-only          print the suggested choices as JSON and stop
#   --preview FILE       save a picture of one screen of the window and stop (changes nothing);
#                        --preview-screen checking|choose|confirm|work|done|offline picks the screen
#   --status-file FILE   for the start window: add a line to FILE when the update window is open
#                        ("open") and when the plan is chosen and the work begins ("started")
#   --check-path PATH    for tests: say whether an app at PATH may be removed
#   --embed STATE        for the QAC Mac Updater app: no window of its own. The app shows the
#                        page and talks to this script through the files in the folder STATE
#                        (the ones window.js uses); --watch-pid PID is the app's process, and
#                        this stops when it is gone
#
# Needs OS X 10.10 or later (the window uses WebKit through JavaScript for Automation).
# Methods ported from WTS Mac Care (repository WTS-Onsite-Toolkit, branch
# claude/mac-updater-prototype-dbbf76, mac/wts_mac/*.py) are noted where they are used.

VISIT=""
NICKNAME=""
DRY_RUN=0
PLAN_FILE=""
LIST_ONLY=0
PREVIEW=""
PREVIEW_SCREEN="choose"
STATUS_FILE=""
CHECK_PATH=""
CHECK_PATH_SET=0
EMBED=""
EMBED_PID=""
while [ $# -gt 0 ]; do
  case "$1" in
    --visit) shift; VISIT="${1:-}" ;;
    --nickname) shift; NICKNAME="${1:-}" ;;
    --dry-run) DRY_RUN=1 ;;
    --plan-file) shift; PLAN_FILE="${1:-}" ;;
    --list-only) LIST_ONLY=1 ;;
    --preview) shift; PREVIEW="${1:-}" ;;
    --preview-screen) shift; PREVIEW_SCREEN="${1:-}" ;;
    --status-file) shift; STATUS_FILE="${1:-}" ;;
    --check-path) shift; CHECK_PATH="${1:-}"; CHECK_PATH_SET=1 ;;
    --embed) shift; EMBED="${1:-}" ;;
    --watch-pid) shift; EMBED_PID="${1:-}" ;;
    -h|--help) sed -n '3,42p' "$0"; exit 0 ;;
  esac
  [ $# -gt 0 ] && shift
done
[ -n "$PREVIEW" ] && DRY_RUN=1
case "$PREVIEW_SCREEN" in checking|choose|confirm|work|done|offline) ;; *) PREVIEW_SCREEN=choose ;; esac

# Test hooks (leave unset in real use): a root folder for the Applications folders, Homebrew
# and Microsoft AutoUpdate; the signed-in user's name; time limits; a local copy of Homebrew's
# app list ("none" skips it); and the PlistBuddy to read app versions with.
R="${CHECKUP_ROOT:-}"
SU_TIMEOUT="${CHECKUP_SU_TIMEOUT:-60}"
OPEN_WAIT="${CHECKUP_OPEN_WAIT:-120}"
TIME_LIMIT="${CHECKUP_TIME_LIMIT:-}"
INDEX_FILE="${CHECKUP_INDEX_FILE:-}"
PLISTBUDDY="${CHECKUP_PLISTBUDDY:-/usr/libexec/PlistBuddy}"
case "$SU_TIMEOUT" in ''|*[!0-9]*) SU_TIMEOUT=60 ;; esac
case "$OPEN_WAIT" in ''|*[!0-9]*) OPEN_WAIT=120 ;; esac
case "$TIME_LIMIT" in ''|*[!0-9]*) TIME_LIMIT="" ;; esac
INDEX_URL="https://formulae.brew.sh/api/cask.json"
NET_URL="${CHECKUP_NET_URL:-http://captive.apple.com/hotspot-detect.html}"
MSUPDATE="$R/Library/Application Support/Microsoft/MAU2.0/Microsoft AutoUpdate.app/Contents/MacOS/msupdate"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UI_DIR="$SCRIPT_DIR/mac-update"
HELPER="$UI_DIR/helper.js"
RULES="$SCRIPT_DIR/rules.json"
# The window opens as its own app ("Update and Clean Up"), made on this Mac.
# shellcheck source=mac-update/window-app.sh
[ -f "$UI_DIR/window-app.sh" ] && . "$UI_DIR/window-app.sh"

# ----------------------------------------------------------------- helpers --

BS='\'
DQ='"'
TAB=$(printf '\t')
CR=$(printf '\r')
US=$(printf '\037')
RS=$(printf '\036')
NL='
'

# Escape a value for JSON; result in $ESC.
_esc() {
  ESC=$1
  case "$ESC" in
    *["$BS$DQ$TAB$NL$CR"]*)
      ESC=${ESC//"$BS"/"$BS$BS"}
      ESC=${ESC//"$DQ"/"$BS$DQ"}
      ESC=${ESC//"$TAB"/"${BS}t"}
      ESC=${ESC//"$NL"/"${BS}n"}
      ESC=${ESC//"$CR"/}
      ;;
  esac
  case "$ESC" in
    *[[:cntrl:]]*) ESC=$(printf '%s' "$ESC" | tr -d '\000-\037') ;;
  esac
}

# Minimal JSON writer, as in assess-mac.sh. Output accumulates in $OUT.
OUT=""
SEP=""
_c()  { OUT="$OUT$SEP"; SEP=","; }
_k()  { _c; _esc "$1"; OUT="$OUT\"$ESC\":"; }
jo()  { _c; if [ -n "$1" ]; then _esc "$1"; OUT="$OUT\"$ESC\":"; fi; OUT="$OUT{"; SEP=""; }
jc()  { OUT="$OUT}"; SEP=","; }
js()  { _k "$1"; if [ -z "$2" ]; then OUT="${OUT}null"; else _esc "$2"; OUT="$OUT\"$ESC\""; fi; }
jn()  {
  _k "$1"
  case "$2" in
    ''|-|*[!0-9-]*|?*-*) OUT="${OUT}null" ;;
    -*) OUT="$OUT-$((10#${2#-}))" ;;
    *) OUT="$OUT$((10#$2))" ;;
  esac
}
jb()  {
  _k "$1"
  case "$2" in
    1|true) OUT="${OUT}true" ;;
    0|false) OUT="${OUT}false" ;;
    *) OUT="${OUT}null" ;;
  esac
}
jraw() { _k "$1"; OUT="$OUT$2"; }

say() { [ "$LIST_ONLY" = "1" ] || printf '%s\n' "$1"; }

# stop_early TEXT: the update step cannot go on. TEXT is said; in the QAC Mac Updater app (--embed)
# it is also the last line of the progress, an "end" with TEXT as its error, so the app shows it at
# once instead of waiting for more.
stop_early() {
  echo "  $1"
  if [ -n "$EMBED" ] && [ -d "$EMBED" ]; then
    _esc "$1"
    printf '%s\n' "{\"t\":\"end\",\"saved\":false,\"dryRun\":false,\"error\":\"$ESC\"}" >> "$EMBED/progress.jsonl" 2>/dev/null
  fi
  exit 1
}

# The processes a process started (pgrep, on OS X 10.8 and later; else ps).
child_pids() {
  if command -v pgrep >/dev/null 2>&1; then pgrep -P "$1" 2>/dev/null
  else ps -A -o pid= -o ppid= 2>/dev/null | awk -v p="$1" '$2 == p { print $1 }'; fi
}
# A process and everything under it, the processes it started first.
tree_pids() {
  local k
  case "$1" in ''|*[!0-9]*|0|1) return ;; esac
  for k in $(child_pids "$1"); do [ "$k" != "$1" ] && tree_pids "$k"; done
  echo "$1"
}
# Whether the internet can be reached (5 seconds at most). Without curl, say yes.
net_ok() {
  command -v curl >/dev/null 2>&1 || return 0
  curl -fsS --max-time 5 "$NET_URL" 2>/dev/null < /dev/null | grep -q Success
}

# Stops processes and everything they started: a function run in the background is a
# subshell, and brew, msupdate or Finder run under it. The whole tree is listed first, so a
# process that outlives its parent is still found; what is left after STOP_GRACE seconds
# (1; more when a program is skipped, so it can tidy up) is killed.
STOP_GRACE=1
stop_tree() {
  local p pids="" n=0 alive
  for p in "$@"; do pids="$pids $(tree_pids "$p")"; done
  for p in $pids; do kill -TERM "$p" 2>/dev/null; done
  while [ "$n" -lt "$STOP_GRACE" ]; do
    alive=""
    for p in $pids; do if kill -0 "$p" 2>/dev/null; then alive=1; break; fi; done
    [ -n "$alive" ] || break
    sleep 1
    n=$((n + 1))
  done
  for p in $pids; do pids="$pids $(tree_pids "$p")"; done
  for p in $pids; do kill -KILL "$p" 2>/dev/null; done
}

# Run a command with a time limit: run_limited SECS OUT ERR CMD... sends its output to OUT and
# its errors to ERR ("+" for OUT). Returns the command's exit code, or 124 on timeout, after
# stopping the command and everything it started. For the program being worked on (CUR), 126
# when it was skipped, and its output is watched so the window can say how far it is.
CUR=""
run_limited() {
  local secs="$1" out="$2" err="$3" n=0 pid
  shift 3
  [ -n "$TIME_LIMIT" ] && [ "$TIME_LIMIT" -lt "$secs" ] && secs="$TIME_LIMIT"
  if [ "$err" = "+" ]; then "$@" > "$out" 2>&1 < /dev/null &
  else "$@" > "$out" 2> "$err" < /dev/null & fi
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$n" -ge $((secs * 5)) ]; then
      stop_tree "$pid"
      wait "$pid" 2>/dev/null
      return 124
    fi
    if [ -n "$CUR" ]; then
      if skip_asked; then
        STOP_GRACE=5; stop_tree "$pid"; STOP_GRACE=1
        wait "$pid" 2>/dev/null
        return 126
      fi
      [ $((n % 5)) -eq 0 ] && news "$out"
    fi
    sleep 0.2
    n=$((n + 1))
  done
  wait "$pid"
}

# Skip was chosen in the window for the program being worked on.
skip_asked() { [ -n "$CUR" ] && [ -f "$STATE/skip-$CUR" ]; }

# Tells the window when the command's output grows, and whether it downloads or installs.
NEWS_SIZE=""
NEWS_DETAIL=""
news() {
  local size stage
  [ -f "$1" ] || return 0
  size=$(wc -c < "$1" 2>/dev/null | tr -d ' ')
  [ "$size" != "$NEWS_SIZE" ] || return 0
  NEWS_SIZE=$size
  stage=$(tr '\r' '\n' < "$1" 2>/dev/null | awk '{ l = tolower($0) }
    l ~ /downloading|fetching/ { s = "Download" }
    l ~ /==> (upgrading [a-z]|pouring|moving|uninstalling|purging|removing)|installing/ { s = "Install" }
    END { print s }')
  set_task "$CUR" running "$NEWS_DETAIL" "$stage"
}

# The last line of a command's output that says what went wrong, for the report (cleaned).
error_line() {
  [ -f "$1" ] || return 0
  grep -E '^(Error|error|sudo):' "$1" 2>/dev/null | tail -n 1 | tr -d '\000-\037' | cut -c1-160
}

# An app's version, read from its Info.plist the way the BEFORE check-up reads it.
app_version() {
  local v
  [ -f "$1/Contents/Info.plist" ] || return 0
  v=$("$PLISTBUDDY" -c "Print :CFBundleShortVersionString" "$1/Contents/Info.plist" 2>/dev/null)
  [ -n "$v" ] || v=$("$PLISTBUDDY" -c "Print :CFBundleVersion" "$1/Contents/Info.plist" 2>/dev/null)
  printf '%s' "$v" | tr -d '\000-\037' | cut -c1-60
}

# Whether version A is newer than version B, by their numbers (the part before a comma, as
# Homebrew writes them). Mac Care casks.py is_newer.
ver_newer() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    sub(/,.*/, "", a); sub(/,.*/, "", b)
    n = split(a, p, /[^0-9]+/); na = 0; for (i = 1; i <= n; i++) if (p[i] != "") x[++na] = p[i] + 0
    n = split(b, q, /[^0-9]+/); nb = 0; for (i = 1; i <= n; i++) if (q[i] != "") y[++nb] = q[i] + 0
    if (!na || !nb) exit 1
    m = na < nb ? na : nb
    for (i = 1; i <= m; i++) { if (x[i] > y[i]) exit 0; if (x[i] < y[i]) exit 1 }
    exit (na > nb) ? 0 : 1
  }'
}

# ------------------------------------------------------------ who and where --

# Homebrew refuses to run as root, and Finder and Microsoft AutoUpdate belong to the signed-in
# user: when this runs as root, they are run as the user signed in at the screen (Mac Care
# apply.py console_user and run_as).
ME=$(id -u 2>/dev/null)
if [ "$ME" = "0" ]; then
  CUSER=$(stat -f %Su /dev/console 2>/dev/null)
  case "$CUSER" in root|loginwindow|_mbsetupuser) CUSER="" ;; esac
else
  CUSER=$(id -un 2>/dev/null)
fi
CUSER="${CHECKUP_USER:-$CUSER}"
case "$CUSER" in *[!A-Za-z0-9._-]*|.*|-*) CUSER="" ;; esac
CUID=""
[ -n "$CUSER" ] && CUID=$(id -u "$CUSER" 2>/dev/null)

as_user() {
  if [ "$ME" = "0" ]; then
    [ -n "$CUSER" ] || return 125
    sudo -n -u "$CUSER" -H "$@"
  else
    "$@"
  fi
}
# In the signed-in user's session (Finder, Microsoft AutoUpdate, opening System Settings).
in_session() {
  if [ "$ME" = "0" ]; then
    [ -n "$CUSER" ] && [ -n "$CUID" ] || return 125
    launchctl asuser "$CUID" sudo -n -u "$CUSER" -H "$@"
  else
    "$@"
  fi
}

# Why an app may not be removed; prints nothing when it may. It must be an .app directly in
# /Applications, one folder down, or in the signed-in user's own Applications folder. (Apple's
# own apps, and apps not found by the BEFORE check-up, are turned away before this.)
path_problem() {
  local p="$1" rest
  case "$p" in
    *"$NL"*|*"$CR"*|*"$TAB"*) echo "the name has odd characters"; return ;;
    */../*|*/./*|*/..|*/.|*//*) echo "it is not a plain path"; return ;;
  esac
  case "$p" in
    /Applications/*) rest=${p#/Applications/} ;;
    /Users/*/Applications/*)
      if [ -z "$CUSER" ]; then echo "no one is signed in"; return; fi
      case "$p" in "/Users/$CUSER/Applications/"*) ;; *) echo "it belongs to another account"; return ;; esac
      rest=${p#"/Users/$CUSER/Applications/"}
      case "$rest" in */*) echo "it is not directly in Applications"; return ;; esac
      ;;
    *) echo "it is outside the Applications folders"; return ;;
  esac
  case "$rest" in
    .app|*/.app) echo "it is not an app"; return ;;
    *.app/*|*/*/*) echo "it is not directly in Applications"; return ;;
    *.app) ;;
    *) echo "it is not an app"; return ;;
  esac
}

if [ "$CHECK_PATH_SET" = "1" ]; then
  why=$(path_problem "$CHECK_PATH")
  if [ -z "$why" ]; then echo "ok"; exit 0; fi
  echo "refused: $why"
  exit 1
fi

token_ok() {
  case "$1" in ''|-*|*[!A-Za-z0-9@._+/-]*|*..*) return 1 ;; esac
  return 0
}

# Whether an app itself is running: its own program (CFBundleExecutable), not the helpers,
# login items or launch agents that come with it.
app_open() {
  local exe
  exe=$("$PLISTBUDDY" -c "Print :CFBundleExecutable" "$1/Contents/Info.plist" 2>/dev/null)
  [ -n "$exe" ] || { exe=${1##*/}; exe=${exe%.app}; }
  # (A launch agent's process is not the app, even when it runs the app's program.)
  local agents=" "
  command -v launchctl >/dev/null 2>&1 && agents=" $(launchctl list 2>/dev/null | awk '$1 ~ /^[0-9]+$/ && $3 !~ /^application\./ { printf "%s ", $1 }')"
  ps -axww -o pid= -o command= 2>/dev/null | P="$1/Contents/MacOS/$exe" A="$agents" awk '
    { pid = ""; if (match($0, /^ *[0-9]+ /)) { pid = $1; $0 = substr($0, RLENGTH + 1) } }
    pid != "" && index(ENVIRON["A"], " " pid " ") { next }
    $0 == ENVIRON["P"] || index($0, ENVIRON["P"] " -") == 1 { f = 1 }
    END { exit f ? 0 : 1 }'
}

# --------------------------------------------------------------------- setup --

if [ -z "$VISIT" ] || [ ! -f "$VISIT/before.json" ]; then
  if [ -n "${CHECKUP_QAC:-}" ]; then stop_early "Your Mac has not been checked yet. Choose Check my Mac first."; fi
  echo "  The update step needs this Mac's BEFORE check-up. Run Start Check-Up and choose BEFORE first."
  exit 1
fi
if ! command -v osascript >/dev/null 2>&1; then
  stop_early "The update step runs on a Mac only."
fi
OS_VER=$(sw_vers -productVersion 2>/dev/null)
case "$OS_VER" in
  10.[0-9]|10.[0-9].*)
    if [ -n "${CHECKUP_QAC:-}" ]; then stop_early "This Mac's macOS is too old for the update step. Update its apps by hand."; fi
    echo "  The update window needs OS X 10.10 or later. Update this Mac's programs by hand, then choose AFTER."
    exit 1 ;;
esac
# In the QAC Mac Updater app its own JavaScriptCore runs the helper (CHECKUP_JS_HOST, the app's
# program with --run-js), which also works where JavaScript for Automation cannot start: on some
# older Macs a newer iPhone and iPad support part (MobileDevice) stops JXA from loading at all.
JS_HOST=""
if [ -n "${CHECKUP_QAC:-}" ] && [ -n "${CHECKUP_JS_HOST:-}" ] && [ -x "$CHECKUP_JS_HOST" ] &&
   [ "$("$CHECKUP_JS_HOST" --run-js check 2>/dev/null < /dev/null)" = "ok" ]; then
  JS_HOST=$CHECKUP_JS_HOST
fi
# Else the window and the helper need JavaScript for Automation (see mac-update/jxa-check.js).
if [ -z "$JS_HOST" ] && [ "$(osascript -l JavaScript "$UI_DIR/jxa-check.js" 2>/dev/null < /dev/null)" != "ok" ]; then
  if [ -n "${CHECKUP_QAC:-}" ]; then
    if osascript -l JavaScript "$UI_DIR/jxa-check.js" 2>&1 < /dev/null | grep -q MobileDevice; then
      stop_early "The update step cannot run on this Mac: a part of macOS it needs (the iPhone and iPad support) does not match this version of macOS. Update your apps by hand for now."
    fi
    stop_early "The update step cannot run on this Mac: a part of macOS it needs does not start. Update your apps by hand for now."
  fi
  if osascript -l JavaScript "$UI_DIR/jxa-check.js" 2>&1 < /dev/null | grep -q MobileDevice; then
    if [ -n "${CHECKUP_QAC:-}" ]; then echo "  The update step cannot run on this Mac: a part of macOS it needs (the iPhone and iPad support) does not match this version of macOS."; else echo "  The update step cannot run on this Mac: its part for iPhones and iPads (MobileDevice) was made for a newer macOS, and it stops a part this step needs. The check-up report says how to fix it."; fi
  else
    echo "  The update step cannot run on this Mac: a part of macOS it needs (JavaScript for Automation) does not start."
  fi
  if [ -n "${CHECKUP_QAC:-}" ]; then echo "  Update the programs by hand for now."; else echo "  Update the programs by hand for now, then choose AFTER."; fi
  exit 1
fi
OS_MAJOR=${OS_VER%%.*}
case "$OS_MAJOR" in ''|*[!0-9]*) OS_MAJOR=0 ;; esac
OS_MINOR=${OS_VER#*.}; OS_MINOR=${OS_MINOR%%.*}
case "$OS_MINOR" in ''|*[!0-9]*) OS_MINOR=0 ;; esac

COMPUTER=$(scutil --get ComputerName 2>/dev/null)
[ -n "$COMPUTER" ] || COMPUTER=$(hostname 2>/dev/null)

TMPD=$(mktemp -d "${TMPDIR:-/tmp}/checkup-update.XXXXXX" 2>/dev/null)
if [ -z "$TMPD" ] || [ ! -d "$TMPD" ]; then
  if [ -n "${CHECKUP_QAC:-}" ]; then stop_early "The update step could not start. If your Mac's disk is almost full, free some space, then try again."; fi
  echo "  Could not make a temporary folder."; exit 1
fi
UI_PID=""
STATE=""
JOB_PIDS=""
WORKING=0
STOP_REQ=""
cleanup() {
  [ -n "$STATE" ] && [ -n "$UI_PID" ] && type window_close >/dev/null 2>&1 && window_close "$STATE" "$UI_PID"
  # shellcheck disable=SC2086
  [ -n "$JOB_PIDS$UI_PID" ] && stop_tree $JOB_PIDS $UI_PID
  rm -rf "$TMPD" 2>/dev/null
}
trap cleanup EXIT
# Closing Terminal or pressing Control-C while work is under way lets the current program
# finish, skips the rest and saves what was done (as Mac Care's Stop does).
on_signal() { if [ "$WORKING" = "1" ]; then STOP_REQ=1; else exit 130; fi; }
trap on_signal INT TERM HUP

# The helper writes its answer to a file (as UTF-8, whatever the language settings).
helper() {
  local out="$1"; shift
  if [ -n "$JS_HOST" ]; then "$JS_HOST" --run-js helper -o "$out" "$@" 2>> "$TMPD/helper.err" < /dev/null
  else osascript -l JavaScript "$HELPER" -o "$out" "$@" 2>> "$TMPD/helper.err" < /dev/null; fi
}

say ""
say "  Computer Check-Up Kit - update and clean up"
[ "$DRY_RUN" = "1" ] && say "  Dry run: nothing is changed or saved."

# (CHECKUP_QAC is set by the QAC Mac Updater app: the same steps, in its own plain words.)
STATE="$TMPD/window"
# Embedded in the QAC Mac Updater app: its folder is used, and the app is the "window".
[ -n "$EMBED" ] && STATE="$EMBED"
case "$EMBED_PID" in ''|*[!0-9]*) EMBED_PID="" ;; esac
PROG=""
mkdir -p "$STATE"
# ui_alive: the window (or the app that shows the page) is still there.
ui_alive() {
  if [ -n "$EMBED" ]; then [ -z "$EMBED_PID" ] || kill -0 "$EMBED_PID" 2>/dev/null; return; fi
  kill -0 "$UI_PID" 2>/dev/null
}
prog() { [ -n "$PROG" ] && printf '%s\n' "$1" >> "$PROG"; }
check() { prog "{\"t\":\"check\",\"key\":\"$1\",\"state\":\"$2\"}"; }

# The window opens at once and says what is being checked; the choices follow.
# As its own app when it can be made (the page is copied next to it, so the app reads nothing
# from the stick); else, or if that app does not open, through osascript.
WIN_HOW=""
WIN_CHOICES=""
start_window() {
  WIN_CHOICES="$1"
  [ -n "$EMBED" ] && return 0
  if [ -z "$WIN_HOW" ] && type window_app >/dev/null 2>&1 && cp "$UI_DIR/window.html" "$STATE/window.html" 2>/dev/null &&
      window_app JavaScript "$UI_DIR/window.js" "$TMPD/app" "Update and Clean Up" "$STATE" "$STATE/window.html" "$1" "$STATE" "${PREVIEW:--}" "$PREVIEW_SCREEN" update "$$"; then
    WIN_HOW=app
    UI_PID=$WIN_OPEN
    return
  fi
  WIN_HOW=osascript
  osascript -l JavaScript "$UI_DIR/window.js" "$UI_DIR/window.html" "$1" "$STATE" "${PREVIEW:--}" "$PREVIEW_SCREEN" < /dev/null > "$STATE/window.log" 2>&1 &
  UI_PID=$!
}
# note_status WORD: tells the start window (--status-file) how far this has got.
note_status() { [ -n "$STATUS_FILE" ] && printf '%s\n' "$1" >> "$STATUS_FILE"; return 0; }
OPENED=""
window_up() { [ -z "$OPENED" ] && [ -f "$STATE/ready" ] && { OPENED=1; note_status open; }; return 0; }
window_gone() {
  window_up
  if [ -n "$EMBED" ]; then
    ui_alive && return 1
    say "  Closed without changes."
    exit 0
  fi
  [ -n "$UI_PID" ] || return 1
  kill -0 "$UI_PID" 2>/dev/null && return 1
  wait "$UI_PID" 2>/dev/null
  UI_PID=""
  if [ -f "$STATE/ready" ]; then say "  Closed without changes."; exit 0; fi
  if [ "$WIN_HOW" = "app" ]; then start_window "$WIN_CHOICES"; return 1; fi
  say "  The update window could not open."
  cat "$TMPD/app/osacompile.log" "$TMPD/app/open.log" "$STATE/window.log" 2>/dev/null | grep -v '^[[:space:]]*$' | grep -v 'replacing existing signature' | sed 's/^/    /' | tail -n 5
  exit 1
}
if [ -z "$PLAN_FILE" ] && [ "$LIST_ONLY" = "0" ] && [ -z "$PREVIEW" ]; then
  PROG="$STATE/progress.jsonl"
  : > "$PROG"
  start_window -
  say "  The update window is open."
  # Without internet the window says so and waits: Check again, or close it (Cancel).
  if ! net_ok; then
    say "  Waiting for the internet."
    prog '{"t":"net","ok":false}'
    while :; do
      window_gone
      if [ -f "$STATE/netcheck" ]; then
        rm -f "$STATE/netcheck"
        net_ok && break
        prog '{"t":"net","ok":false}'
      fi
      sleep 0.2
    done
    prog '{"t":"net","ok":true}'
  fi
fi

# ------------------------------------------------- what can be updated now --

BREW=""
for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  if [ -x "$R$b" ]; then BREW="$R$b"; break; fi
done
# SUDO_ASKPASS makes Homebrew's own sudo calls fail at once instead of asking for a password
# (Mac Care apply.py run_as).
brew_cmd() {
  as_user env HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 HOMEBREW_NO_COLOR=1 HOMEBREW_NO_EMOJI=1 \
    NONINTERACTIVE=1 SUDO_ASKPASS=/usr/bin/false "$BREW" "$@"
}
# The same without refreshing Homebrew's catalog again (done once, by brew outdated).
brew_work() {
  as_user env HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 HOMEBREW_NO_COLOR=1 HOMEBREW_NO_EMOJI=1 \
    NONINTERACTIVE=1 HOMEBREW_NO_AUTO_UPDATE=1 SUDO_ASKPASS=/usr/bin/false "$BREW" "$@"
}
mau_cmd() { in_session "$MSUPDATE" "$@"; }

BREW_STATE=none; BREW_PID=""
MAU_STATE=none; MAU_PID=""
INDEX_STATE=skipped; IDX_PID=""
SU_PID=""
OUTDATED="-"; CASKS="-"; SU_FILE="-"; MAU_FILE="-"; INDEX="-"

if [ -n "$BREW" ]; then
  if [ "$ME" = "0" ] && [ -z "$CUSER" ]; then BREW_STATE=root
  else
    say "  Asking Homebrew which programs have newer versions..."
    # --greedy also lists apps that update themselves (Mac Care updates.py list_brew_outdated);
    # the helper drops those that already did.
    ( run_limited 120 "$TMPD/outdated.json" /dev/null brew_cmd outdated --greedy --json=v2; echo $? > "$TMPD/outdated.rc"
      run_limited 60 "$TMPD/casks.json" /dev/null brew_work info --json=v2 --installed --cask; echo $? > "$TMPD/casks.rc" ) &
    BREW_PID=$!
  fi
fi
# Microsoft AutoUpdate is asked what it would update, as the signed-in user (Mac Care apply.py
# update_office: asking it to install when nothing is waiting makes it hang).
if [ -x "$MSUPDATE" ]; then
  if [ "$ME" = "0" ] && [ -z "$CUSER" ]; then MAU_STATE=root
  else
    say "  Asking Microsoft AutoUpdate which Microsoft apps have updates..."
    ( run_limited 120 "$TMPD/mau.txt" + mau_cmd --list; echo $? > "$TMPD/mau.rc" ) &
    MAU_PID=$!
  fi
fi
if [ -z "$PLAN_FILE" ]; then
  # Homebrew's public list of apps and their newest versions (Mac Care casks.py), so apps
  # Homebrew did not install can be checked too. Only read; nothing about this Mac is sent.
  if [ "$INDEX_FILE" = "none" ]; then :
  elif [ -n "$INDEX_FILE" ]; then
    if cp "$INDEX_FILE" "$TMPD/index.json" 2>/dev/null; then INDEX_STATE=ok; INDEX="$TMPD/index.json"; else INDEX_STATE=failed; fi
  elif command -v curl >/dev/null 2>&1; then
    say "  Looking up the newest versions of the apps online..."
    ( run_limited 60 "$TMPD/index.json" "$TMPD/index.err" curl -fsS --compressed --proto =https --max-time 45 "$INDEX_URL"; echo $? > "$TMPD/index.rc" ) &
    IDX_PID=$!
  fi
  # macOS updates waiting now (a few seconds; the BEFORE check-up's list is used if it is slow).
  if command -v softwareupdate >/dev/null 2>&1; then
    say "  Asking Apple which macOS updates are waiting..."
    ( run_limited "$SU_TIMEOUT" "$TMPD/su.txt" + softwareupdate --list; echo $? > "$TMPD/su.rc" ) &
    SU_PID=$!
  fi
fi
JOB_PIDS="$BREW_PID $MAU_PID $IDX_PID $SU_PID"
if [ -n "$BREW_PID" ]; then check brew running; else check brew "$BREW_STATE"; fi
if [ -n "$MAU_PID" ]; then check mau running; else check mau "$MAU_STATE"; fi
if [ -n "$IDX_PID" ]; then check index running; else check index "$INDEX_STATE"; fi
if [ -n "$SU_PID" ]; then check macos running; else check macos skipped; fi

# Waits for the checks, telling the window as each one finishes; stops if the window is closed.
while :; do
  left=0
  if [ -n "$BREW_PID" ] && ! kill -0 "$BREW_PID" 2>/dev/null; then
    wait "$BREW_PID" 2>/dev/null; BREW_PID=""
    rc=$(cat "$TMPD/outdated.rc" 2>/dev/null)
    if [ "$rc" = "0" ] && [ -s "$TMPD/outdated.json" ]; then BREW_STATE=ok; OUTDATED="$TMPD/outdated.json"
    elif [ "$rc" = "124" ]; then BREW_STATE=timeout
    else BREW_STATE=failed; fi
    [ "$(cat "$TMPD/casks.rc" 2>/dev/null)" = "0" ] && [ -s "$TMPD/casks.json" ] && CASKS="$TMPD/casks.json"
    if [ "$BREW_STATE" = "ok" ] || [ -n "$PLAN_FILE" ] || [ "$LIST_ONLY" = "1" ] || net_ok; then check brew "$BREW_STATE"; else check brew offline; fi
  fi
  if [ -n "$MAU_PID" ] && ! kill -0 "$MAU_PID" 2>/dev/null; then
    wait "$MAU_PID" 2>/dev/null; MAU_PID=""
    rc=$(cat "$TMPD/mau.rc" 2>/dev/null)
    if [ "$rc" = "0" ] && [ -s "$TMPD/mau.txt" ]; then MAU_STATE=ok; MAU_FILE="$TMPD/mau.txt"
    elif [ "$rc" = "124" ]; then MAU_STATE=timeout
    else MAU_STATE=failed; fi
    check mau "$MAU_STATE"
  fi
  if [ -n "$IDX_PID" ] && ! kill -0 "$IDX_PID" 2>/dev/null; then
    wait "$IDX_PID" 2>/dev/null; IDX_PID=""
    case "$(cat "$TMPD/index.rc" 2>/dev/null)" in
      0) if [ -s "$TMPD/index.json" ]; then INDEX_STATE=ok; INDEX="$TMPD/index.json"; else INDEX_STATE=failed; fi ;;
      5|6|7|28|35|124) INDEX_STATE=offline ;;
      *) INDEX_STATE=failed ;;
    esac
    check index "$INDEX_STATE"
  fi
  if [ -n "$SU_PID" ] && ! kill -0 "$SU_PID" 2>/dev/null; then
    wait "$SU_PID" 2>/dev/null; SU_PID=""
    if [ "$(cat "$TMPD/su.rc" 2>/dev/null)" = "0" ]; then SU_FILE="$TMPD/su.txt"; check macos done
    elif [ -n "$PLAN_FILE" ] || [ "$LIST_ONLY" = "1" ] || net_ok; then check macos failed
    else check macos offline; fi
  fi
  for p in $BREW_PID $MAU_PID $IDX_PID $SU_PID; do left=$((left + 1)); done
  [ "$left" -eq 0 ] && break
  window_gone
  sleep 0.2
done
JOB_PIDS=""

OUT=""; SEP=""
jo ""
js user "$CUSER"; js os "$OS_VER"; js nickname "$NICKNAME"; jb dryRun "$DRY_RUN"
js brew "$BREW_STATE"; js mau_state "$MAU_STATE"; js index_state "$INDEX_STATE"
jc
printf '%s\n' "$OUT" > "$TMPD/inputs.json"

CHOICES="$TMPD/choices.json"
# The update logs of this computer's check-ups (oldest first): programs ignored there stay so.
EARLIER=()
for f in "$(dirname "$VISIT")"/*/update.json; do [ -f "$f" ] && EARLIER[${#EARLIER[@]}]="$f"; done
helper "$CHOICES" choices "${R:--}" "$TMPD/inputs.json" "$VISIT/before.json" "$RULES" "$OUTDATED" "$CASKS" "$SU_FILE" "$MAU_FILE" "$INDEX" ${EARLIER[@]+"${EARLIER[@]}"}
if [ "$(head -c 1 "$CHOICES" 2>/dev/null)" != "{" ]; then
  if [ -n "${CHECKUP_QAC:-}" ]; then
    sed 's/^/    /' "$TMPD/helper.err" 2>/dev/null | tail -n 3
    stop_early "Could not read the last check of this Mac. Check your Mac again, then open Updates."
  fi
  echo "  Could not read the BEFORE check-up ($VISIT/before.json)."
  sed 's/^/    /' "$TMPD/helper.err" 2>/dev/null | tail -n 3
  exit 1
fi

if [ "$LIST_ONLY" = "1" ]; then
  helper "$TMPD/suggested.json" suggested "$CHOICES" && cat "$TMPD/suggested.json"
  exit $?
fi

# ------------------------------------------------------------ the choices --

if [ -n "$PLAN_FILE" ]; then
  if [ ! -f "$PLAN_FILE" ]; then echo "  No plan file at $PLAN_FILE"; exit 1; fi
  PLAN="$PLAN_FILE"
else
  if [ -n "$PREVIEW" ]; then
    PROG="$STATE/progress.jsonl"
    : > "$PROG"
    start_window "$CHOICES"
  else
    cp "$CHOICES" "$STATE/choices.json"
    prog '{"t":"choices"}'
  fi
  # Until a plan is chosen; window_gone ends here, or opens the window another way.
  while :; do
    while ui_alive; do
      [ -f "$STATE/plan.json" ] && break
      window_up
      if [ -f "$STATE/netcheck" ]; then
        rm -f "$STATE/netcheck"
        if net_ok; then prog '{"t":"net","ok":true}'; else prog '{"t":"net","ok":false}'; fi
      fi
      sleep 0.2
    done
    [ -f "$STATE/plan.json" ] && break
    if [ -n "$PREVIEW" ]; then
      wait "$UI_PID" 2>/dev/null
      UI_PID=""
      if [ -s "$PREVIEW" ]; then say "  Saved $PREVIEW"; exit 0; fi
      say "  Could not save the picture."
      cat "$TMPD/app/osacompile.log" "$TMPD/app/open.log" "$STATE/window.log" 2>/dev/null | grep -v 'replacing existing signature' | sed 's/^/    /' | tail -n 5
      exit 1
    fi
    window_gone
  done
  PLAN="$STATE/plan.json"
  note_status started
fi

# One task per line: P (do it) or X (refused, with the reason), then S for the steps.
helper "$TMPD/tasks.txt" tasks "$CHOICES" "$PLAN"
N=0
NI=0
while IFS="$US" read -r t_type t_action t_kind t_name t_id t_path t_ver t_avail t_text t_extra t_waits; do
  # Programs to ignore: nothing to run, only recorded.
  if [ "$t_type:$t_action" = "I:ignore" ]; then
    I_NAME[$NI]=$t_name; I_ID[$NI]=$t_id; I_VER[$NI]=$t_ver; I_AVAIL[$NI]=$t_avail
    NI=$((NI + 1))
    continue
  fi
  # Only the tasks this step knows are kept; any other line is left out, never run.
  case "$t_type:$t_action:$t_kind" in
    P:update:formula|P:update:cask|P:update:msupdate|P:remove:cask|P:remove:app) ;;
    X:update:*|X:remove:*) case "$t_kind" in formula|cask|msupdate|app|'') ;; *) continue ;; esac ;;
    S:app-store:|S:macos-updates:) ;;
    *) continue ;;
  esac
  T_TYPE[$N]=$t_type; T_ACTION[$N]=$t_action; T_KIND[$N]=$t_kind; T_NAME[$N]=$t_name; T_ID[$N]=$t_id
  T_PATH[$N]=$t_path; T_VER[$N]=$t_ver; T_AVAIL[$N]=$t_avail; T_TEXT[$N]=$t_text; T_EXTRA[$N]=$t_extra; T_WAITS[$N]=$t_waits
  case "$t_type" in
    P) T_TITLE[$N]=$t_text ;;
    X) if [ "$t_action" = "update" ]; then T_TITLE[$N]="Update $t_name"; else T_TITLE[$N]="Remove $t_name"; fi ;;
    S)
      if [ "$t_action" = "app-store" ]; then T_TITLE[$N]="Open the App Store's updates"
      elif [ "$OS_MAJOR" -ge 13 ]; then T_TITLE[$N]="Open Software Update in System Settings"
      elif [ "$OS_MAJOR" -ge 11 ] || [ "$OS_MINOR" -ge 14 ]; then T_TITLE[$N]="Open Software Update in System Preferences"
      else T_TITLE[$N]="Open the App Store's updates (for macOS)"; fi ;;
  esac
  N=$((N + 1))
done < "$TMPD/tasks.txt"

ja_tasks=""
i=0
while [ "$i" -lt "$N" ]; do
  _esc "${T_TITLE[$i]}"
  k=program; [ "${T_TYPE[$i]}" = "S" ] && k=step
  ja_tasks="${ja_tasks:+$ja_tasks,}{\"title\":\"$ESC\",\"kind\":\"$k\"}"
  i=$((i + 1))
done
prog "{\"t\":\"tasks\",\"tasks\":[$ja_tasks]}"

# -------------------------------------------------------------- the work --

STARTED_AT=$(date -u "+%Y-%m-%dT%H:%M:%SZ")
PROGS=""
STEPS=""
BAD=0
SKIPPED=0
# The app macOS asks about: the Start Check-Up app (it says so), else Terminal.
HOST_APP="${CHECKUP_HOST:-Terminal}"
case "$HOST_APP" in *[!A-Za-z0-9\ .-]*|'') HOST_APP=Terminal ;; esac
BLOCKED="macOS stopped $HOST_APP from changing this app. Allow $HOST_APP under System Settings > Privacy & Security > App Management, then try again."
OPEN_SKIP="It was open, so it was skipped. Quit it, then run UPDATE again."
[ -n "${CHECKUP_QAC:-}" ] && OPEN_SKIP="It was open, so it was skipped. Quit it, then update again."

# set_task I STATE DETAIL [STAGE] [OPEN_APP]: a line for the window. STAGE is Download or
# Install; OPEN_APP names an app that is open (the window then offers to quit it).
set_task() {
  local extra=""
  [ -n "${4:-}" ] && extra=",\"stage\":\"$4\""
  if [ -n "${5:-}" ]; then _esc "$5"; extra="$extra,\"open\":\"$ESC\""; fi
  _esc "$3"
  prog "{\"t\":\"task\",\"i\":$1,\"state\":\"$2\",\"detail\":\"$ESC\"$extra}"
}
# run_text I DETAIL: what is being done now (also repeated with each piece of news).
run_text() { NEWS_DETAIL="$2"; NEWS_SIZE=""; set_task "$1" running "$2"; }

# record NAME ID ACTION VERSION AVAILABLE RESULT CODE MESSAGE: a program entry for update.json.
record() {
  OUT=""; SEP=""
  jo ""
  js name "$1"; js id "$2"; js action "$3"
  js version "$4"; js available "$5"
  js result "$6"; jn code "$7"; js message "$8"
  jc
  PROGS="${PROGS:+$PROGS,}$OUT"
}
record_ignore() { record "$1" "$2" ignore "$3" "$4" done "" "Ignored: not suggested again"; }

# finish_skip I [NOTE]: the program was skipped (and ignored, if that was chosen).
finish_skip() {
  local i="$1" note="${2:-}" msg="Skipped"
  if [ "$(head -n 1 "$STATE/skip-$i" 2>/dev/null)" = "ignore" ]; then
    msg="Ignored: not suggested again"
    [ "$DRY_RUN" = "1" ] || record_ignore "${T_NAME[$i]}" "${T_ID[$i]}" "${T_VER[$i]}" "${T_AVAIL[$i]}"
  else
    [ "$DRY_RUN" = "1" ] || record "${T_NAME[$i]}" "${T_ID[$i]}" "${T_ACTION[$i]}" "${T_VER[$i]}" "${T_AVAIL[$i]}" skipped "" "Skipped"
  fi
  SKIPPED=$((SKIPPED + 1))
  set_task "$i" skipped "$msg${note:+. $note}"
  say "    $msg"
}
dry_pause() { { [ -n "$UI_PID" ] || [ -n "$EMBED" ]; } && sleep 1; }
# (Embedded: the app being gone counts as Stop.)
stop_asked() { [ -n "$STOP_REQ" ] || [ -f "$STATE/stop" ] || { [ -n "$EMBED" ] && ! ui_alive; }; }

# finish_program I RESULT CODE MESSAGE [STATE] [DETAIL]: records a program (update.json) and shows
# the result; STATE is how the window shows it (done, attention or failed). MESSAGE is in plain
# words, as the report shows it; DETAIL (a command to run, what a tool said) is shown in the
# window (and Terminal) only.
finish_program() {
  local i="$1" result="$2" code="$3" msg="$4" state="${5:-}" detail="${6:-}" saved
  if [ -z "$state" ]; then state=done; [ "$result" = "failed" ] && state=failed; fi
  [ "$state" != "done" ] && BAD=$((BAD + 1))
  OUT=""; SEP=""
  jo ""
  js name "${T_NAME[$i]}"; js id "${T_ID[$i]}"; js action "${T_ACTION[$i]}"
  js version "${T_VER[$i]}"; js available "${T_AVAIL[$i]}"
  # The report already says "Could not remove" or "Could not update": the saved message
  # leaves out the same words at its start.
  saved="$msg"
  case "$saved" in "Not removed: "*|"Not updated: "*) saved="${saved#Not removed: }"; saved="${saved#Not updated: }"
    saved="$(printf '%s' "${saved:0:1}" | tr '[:lower:]' '[:upper:]')${saved:1}" ;; esac
  js result "$result"; jn code "$code"; js message "$saved"
  jc
  [ "$result" != "dry-run" ] && PROGS="${PROGS:+$PROGS,}$OUT"
  set_task "$i" "$state" "$msg${detail:+ $detail}"
  say "    $msg"
  [ -n "$detail" ] && say "    $detail"
  return 0
}

finish_step() {
  local i="$1" key="$2" state="$3" msg="$4" shown="$3"
  [ "$state" = "failed" ] && BAD=$((BAD + 1))
  if [ "$DRY_RUN" = "1" ]; then shown=done
  else
    OUT=""; SEP=""
    jo ""; js key "$key"; js state "$state"; js message "$msg"; jc
    STEPS="${STEPS:+$STEPS,}$OUT"
  fi
  set_task "$i" "$shown" "$msg"
  say "    $msg"
}

# "Quit it for me": asks the app, politely, to quit (it may first ask about unsaved work).
quit_app() {
  local bid
  bid=$("$PLISTBUDDY" -c "Print :CFBundleIdentifier" "$2/Contents/Info.plist" 2>/dev/null)
  case "$bid" in ''|com.apple.*|*[!A-Za-z0-9._-]*) return 1 ;; esac
  in_session osascript -e 'on run argv' -e 'tell application id (item 1 of argv) to quit' -e 'end run' "$bid" > "$TMPD/quit-$1.txt" 2>&1 < /dev/null &
}

# Waits for an open app to be quit; never closes it by itself (Mac Care apply.py: open apps are
# skipped, never closed). Returns 1 if it is still open after OPEN_WAIT seconds or Stop was
# pressed, and 2 if it was skipped.
wait_closed() {
  local i="$1" real="$2" n=0 app text
  [ "$DRY_RUN" = "1" ] && return 0
  app_open "$real" || return 0
  app=${real##*/}; app=${app%.app}
  text="$app is open. Quit it to go on (it is skipped if it stays open). No window? It may be only in the menu bar, at the top right of the screen."
  set_task "$i" running "$text" "" "$app"
  say "    $app is open. Quit it to go on."
  while app_open "$real"; do
    skip_asked && return 2
    if [ "$n" -ge "$OPEN_WAIT" ] || stop_asked; then return 1; fi
    if [ -f "$STATE/quit-$i" ]; then
      rm -f "$STATE/quit-$i"
      if quit_app "$i" "$real"; then set_task "$i" running "Asked $app to quit. If it asks about unsaved work, answer it there." "" "$app"
      else set_task "$i" running "$app could not be asked to quit. Quit it yourself to go on." "" "$app"; fi
    fi
    sleep 1
    n=$((n + 1))
  done
  set_task "$i" running "$app is closed."
  return 0
}
# What came of waiting: the program is skipped, or was left because it stayed open.
still_open() {
  if [ "$2" = "2" ]; then finish_skip "$1"; else finish_program "$1" failed "" "$OPEN_SKIP" attention; fi
}

# A Homebrew command that did not work (Mac Care apply.py PLAIN_FAILURES): FAIL_MSG in plain
# words for the report, FAIL_DETAIL for the window (what to run, what Homebrew said).
brew_failure() {
  local f="$1" verb="$2" args="$3" rc="$4" e
  local offline="This Mac is not connected to the internet. Connect to Wi-Fi, then try again."
  FAIL_DETAIL=""
  if grep -q 'App Management' "$f" 2>/dev/null; then FAIL_MSG="$BLOCKED"; return; fi
  if grep -qiE 'sudo|password|a terminal is required' "$f" 2>/dev/null; then
    FAIL_MSG="It needs the Mac's administrator password, which this step never types."
    FAIL_DETAIL="To do it yourself, run this in Terminal: brew $args"
    [ -n "${CHECKUP_QAC:-}" ] && FAIL_DETAIL="Update it from the program itself, or ask someone you trust to help."
    return
  fi
  if grep -qiE 'not enough (free )?(disk )?space|no space left' "$f" 2>/dev/null; then FAIL_MSG="Not enough storage space. Free up some space, then try again."; return; fi
  if grep -qiE 'curl: \([0-9]+\)|failed to download|download failed|could not resolve host|failed to connect|couldn.t connect|network is unreachable|appears to be offline|unable to access' "$f" 2>/dev/null; then
    FAIL_MSG="Could not download it. Check the internet connection, then try again."
    net_ok || FAIL_MSG="$offline"
    return
  fi
  if grep -qiE 'sha256 mismatch|checksum' "$f" 2>/dev/null; then FAIL_MSG="The download was not what Homebrew expected, so it was not installed. Try again later."; return; fi
  e=$(error_line "$f")
  if ! net_ok; then FAIL_MSG="$offline"; return; fi
  FAIL_MSG="Homebrew could not $verb it. Try again later."
  FAIL_DETAIL="(brew $args stopped with code $rc.${e:+ It said: $e})"
}

# The app a task names, when it is a plain app path that is there (for the open-app check and
# the version check afterwards).
task_app() {
  local p="${T_PATH[$1]}"
  [ -n "$p" ] && [ -z "$(path_problem "$p")" ] && [ -d "$R$p" ] && printf '%s' "$R$p"
}

# The apps a task waits for while they are open (its own app and, for a Homebrew cask, the
# apps the cask installs), one per line: plain app paths that are there.
task_waits() {
  local p saved="$IFS"
  IFS="$RS"; set -f
  # shellcheck disable=SC2086
  set -- ${T_WAITS[$1]}
  IFS="$saved"; set +f
  for p in "$@"; do
    [ -n "$p" ] && [ -z "$(path_problem "$p")" ] && [ -d "$R$p" ] && printf '%s\n' "$R$p"
  done
}
# Waits for each of them to be quit; returns 1 if one stays open, 2 if skipped.
wait_all() {
  local i="$1" p saved="$IFS"
  IFS="$NL"; set -f
  # shellcheck disable=SC2086
  set -- $2
  IFS="$saved"; set +f
  for p in "$@"; do wait_closed "$i" "$p" || return $?; done
  return 0
}
NO_APP="its app was not found, so it could not be checked that it is closed."

# The app's version after an update, checked the way Mac Care apply.py check_result does: the
# updater finishing is not proof that the app changed.
version_problem() {
  local real="$1" was="$2" now
  [ -n "$real" ] || return 0
  if [ ! -d "$real" ]; then echo "It did not install: the app is not there any more. Install it again from its maker's website."; return; fi
  now=$(app_version "$real")
  if [ -n "$was" ] && [ -n "$now" ] && ! ver_newer "$now" "$was"; then echo "$now"; fi
}

do_update_brew() {
  local i="$1" id="${T_ID[$1]}" kind="${T_KIND[$1]}" avail="${T_AVAIL[$1]}" args rc out real was v now waits
  args="upgrade $id"
  [ "$kind" = "cask" ] && args="upgrade --cask --greedy $id"
  if ! token_ok "$id"; then finish_program "$i" failed "" "Not updated: Homebrew does not know it by that name."; return; fi
  waits=$(task_waits "$i")
  # A cask is updated only when its app can be checked to be closed.
  if [ "$kind" = "cask" ] && [ -z "$waits" ]; then finish_program "$i" failed "" "Not updated: $NO_APP" "" "$([ -n "${CHECKUP_QAC:-}" ] && echo "To update it anyway, quit it, then update again." || echo "To update it anyway, quit it, then run this in Terminal: brew $args")"; return; fi
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_program "$i" dry-run "" "Dry run: would run brew $args"; return; fi
  if [ -z "$BREW" ]; then finish_program "$i" failed "" "Homebrew is not on this Mac."; return; fi
  real=$(task_app "$i")
  wait_all "$i" "$waits" || { still_open "$i" $?; return; }
  was=""; [ -n "$real" ] && was=$(app_version "$real")
  [ -n "$was" ] || was="${T_VER[$i]}"
  if [ -n "$avail" ]; then run_text "$i" "Downloading and installing version $avail..."
  else run_text "$i" "Downloading and installing..."; fi
  out="$TMPD/brew-$i.txt"
  # Mac Care apply.py brew_commands: a cask Homebrew manages is updated with --greedy.
  if [ "$kind" = "cask" ]; then run_limited 3600 "$out" + brew_work upgrade --cask --greedy "$id"
  else run_limited 3600 "$out" + brew_work upgrade "$id"; fi
  rc=$?
  if [ "$rc" = "126" ]; then
    if [ -n "$real" ] && [ ! -d "$real" ]; then finish_program "$i" failed "" "It was stopped while installing, and the app is not there any more. Install it again from its maker's website."
    else finish_skip "$i"; fi
    return
  fi
  # macOS App Management can stop Homebrew changing an app with only a popup, and brew may
  # still exit 0 (Mac Care apply.py update_with_brew).
  if grep -q 'App Management' "$out" 2>/dev/null; then finish_program "$i" failed "$rc" "$BLOCKED"; return; fi
  if [ "$rc" = "0" ]; then
    if grep -qiE 'already installed|not upgrading|already up-to-date' "$out" 2>/dev/null; then finish_program "$i" not-needed 0 "Already up to date"; return; fi
    v=$(version_problem "$real" "$was")
    case "$v" in
      '') now=""; [ -n "$real" ] && now=$(app_version "$real"); finish_program "$i" done 0 "Updated to ${now:-${avail:-the newest version}}" ;;
      It*) finish_program "$i" failed 0 "$v" ;;
      *) if [ "$OS_MAJOR" -ge 13 ]; then finish_program "$i" failed 0 "It is still version $v. If macOS showed a message about App Management, allow $HOST_APP there (System Settings > Privacy & Security), then try again."
         else finish_program "$i" failed 0 "It is still version $v. Open the app and let it update itself, or update it from inside the app."; fi ;;
    esac
  elif [ "$rc" = "124" ]; then finish_program "$i" failed "" "Stopped after an hour without finishing."
  elif [ "$rc" = "125" ]; then finish_program "$i" failed "" "No one is signed in to run Homebrew as."
  else brew_failure "$out" update "$args" "$rc"; finish_program "$i" failed "$rc" "$FAIL_MSG" "" "$FAIL_DETAIL"; fi
}

# Microsoft AutoUpdate, told to install only what it listed, with AutoUpdate itself first when
# it has an update (Mac Care apply.py update_office and msupdate_result: it can exit 0 after
# giving up, so "Timeout while waiting" counts as a failure).
do_update_mau() {
  local i="$1" id="${T_ID[$1]}" extra="${T_EXTRA[$1]}" rc out real was v now apps waits
  case "$id" in ''|*[!A-Za-z0-9]*) finish_program "$i" failed "" "Not updated: Microsoft AutoUpdate does not know it by that name."; return ;; esac
  [ "$extra" = "MSau04" ] || extra=""
  apps="${extra:+$extra }$id"
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_program "$i" dry-run "" "Dry run: would run msupdate --install --apps $apps"; return; fi
  if [ ! -x "$MSUPDATE" ]; then finish_program "$i" failed "" "Microsoft AutoUpdate is not on this Mac any more."; return; fi
  real=$(task_app "$i")
  waits=$(task_waits "$i")
  wait_all "$i" "$waits" || { still_open "$i" $?; return; }
  was=""; [ -n "$real" ] && was=$(app_version "$real")
  [ -n "$was" ] || was="${T_VER[$i]}"
  run_text "$i" "Microsoft AutoUpdate is downloading and installing it..."
  out="$TMPD/mau-$i.txt"
  if [ -n "$extra" ]; then run_limited 3600 "$out" + mau_cmd --install --apps "$extra" "$id"
  else run_limited 3600 "$out" + mau_cmd --install --apps "$id"; fi
  rc=$?
  if [ "$rc" = "126" ]; then finish_skip "$i" "Microsoft AutoUpdate may still finish it on its own"; return; fi
  if [ "$rc" != "0" ] && ! net_ok; then finish_program "$i" failed "$rc" "This Mac is not connected to the internet. Connect to Wi-Fi, then try again."
  elif grep -q 'Timeout while waiting' "$out" 2>/dev/null; then finish_program "$i" failed "$rc" "Microsoft AutoUpdate did not answer. Open any Office app once, then try again."
  elif [ "$rc" = "124" ]; then finish_program "$i" failed "" "Stopped after an hour without finishing."
  elif [ "$rc" = "125" ]; then finish_program "$i" failed "" "No one is signed in to run Microsoft AutoUpdate as."
  elif [ "$rc" != "0" ]; then finish_program "$i" failed "$rc" "Microsoft AutoUpdate could not update it. Open the app and choose Help > Check for Updates." "" "(msupdate stopped with code $rc.)"
  else
    v=$(version_problem "$real" "$was")
    case "$v" in
      '') now=""; [ -n "$real" ] && now=$(app_version "$real"); finish_program "$i" done 0 "Updated to ${now:-${T_AVAIL[$i]:-the newest version}}" ;;
      It*) finish_program "$i" failed 0 "$v" ;;
      *) finish_program "$i" failed 0 "Microsoft AutoUpdate finished, but it is still version $v. Open it and choose Help > Check for Updates." ;;
    esac
  fi
}

do_remove_cask() {
  local i="$1" id="${T_ID[$1]}" rc out waits
  if ! token_ok "$id"; then finish_program "$i" failed "" "Not removed: Homebrew does not know it by that name."; return; fi
  waits=$(task_waits "$i")
  if [ -z "$waits" ]; then finish_program "$i" failed "" "Not removed: $NO_APP" "" "$([ -n "${CHECKUP_QAC:-}" ] && echo "To remove it anyway, quit it, then try again." || echo "To remove it anyway, quit it, then run this in Terminal: brew uninstall --cask $id")"; return; fi
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_program "$i" dry-run "" "Dry run: would run brew uninstall --cask $id"; return; fi
  if [ -z "$BREW" ]; then finish_program "$i" failed "" "Homebrew is not on this Mac."; return; fi
  # Homebrew would quit the app itself; it is left to you instead.
  wait_all "$i" "$waits" || { still_open "$i" $?; return; }
  run_text "$i" "Removing it with Homebrew..."
  out="$TMPD/brew-$i.txt"
  run_limited 900 "$out" + brew_work uninstall --cask "$id"
  rc=$?
  if [ "$rc" = "126" ]; then finish_skip "$i"
  elif [ "$rc" = "0" ]; then finish_program "$i" done 0 "Removed with Homebrew"
  elif grep -qi 'is not installed' "$out" 2>/dev/null; then finish_program "$i" not-needed "$rc" "Already removed"
  elif [ "$rc" = "124" ]; then finish_program "$i" failed "" "Stopped after 15 minutes without finishing."
  elif [ "$rc" = "125" ]; then finish_program "$i" failed "" "No one is signed in to run Homebrew as."
  else brew_failure "$out" remove "uninstall --cask $id" "$rc"; finish_program "$i" failed "$rc" "$FAIL_MSG" "" "$FAIL_DETAIL"; fi
}

# Moves an app to the Trash: through Finder, so it can be put back; if Finder may not be
# asked, by moving it into the user's Trash folder.
user_trash() {
  local h=""
  if [ -z "$R" ] && [ -n "$CUSER" ]; then
    h=$(dscl . -read "/Users/$CUSER" NFSHomeDirectory 2>/dev/null | sed -n 's/^NFSHomeDirectory: //p' | head -n 1)
  fi
  [ -n "$h" ] && [ -d "$h" ] || h="$R/Users/$CUSER"
  printf '%s/.Trash' "$h"
}
do_remove_app() {
  local i="$1" p="${T_PATH[$1]}" why real bid rc trash dest base owner
  why=$(path_problem "$p")
  if [ -n "$why" ]; then finish_program "$i" failed "" "Not removed: $why."; return; fi
  real="$R$p"
  if [ ! -e "$real" ] && [ ! -L "$real" ]; then finish_program "$i" not-needed "" "Already removed"; return; fi
  if [ -L "$real" ] || [ ! -d "$real" ]; then finish_program "$i" failed "" "Not removed: it is not an app folder."; return; fi
  case "$p" in
    /Applications/*/*|/Users/*) if [ -L "$(dirname "$real")" ]; then finish_program "$i" failed "" "Not removed: its folder is a link to somewhere else."; return; fi ;;
  esac
  bid=$("$PLISTBUDDY" -c "Print :CFBundleIdentifier" "$real/Contents/Info.plist" 2>/dev/null)
  case "$bid" in com.apple.*) finish_program "$i" failed "" "Not removed: it is part of macOS."; return ;; esac
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_program "$i" dry-run "" "Dry run: would move $p to the Trash"; return; fi
  wait_closed "$i" "$real" || { still_open "$i" $?; return; }
  # An app installed by an installer package belongs to the system: Finder then asks for the
  # Mac's password itself. That is for you (or the owner) to type; this step never does.
  owner=$(stat -f %Su "$real" 2>/dev/null)
  # The first time, macOS asks whether this kit's app may control Finder; without an answer Finder
  # waits two minutes, then the app is moved to the Trash folder directly.
  if [ -n "$CUSER" ] && [ "$owner" = "$CUSER" ]; then run_text "$i" "Moving it to the Trash... If macOS asks to let $HOST_APP control Finder, click OK."
  else run_text "$i" "Moving it to the Trash. Finder may ask for the Mac's password; type it yourself if it should go."; fi
  run_limited 300 "$TMPD/trash-$i.txt" + in_session osascript \
    -e 'on run argv' -e 'set f to (POSIX file (item 1 of argv)) as alias' -e 'tell application "Finder" to delete f' -e 'end run' "$real"
  rc=$?
  if [ "$rc" = "126" ] && [ -e "$real" ]; then finish_skip "$i"; return; fi
  if [ -e "$real" ] && grep -qE '\(-128\)|User canceled' "$TMPD/trash-$i.txt" 2>/dev/null; then
    finish_program "$i" failed "$rc" "Not removed: the password request was cancelled. Drag it to the Trash in Finder if it should go."
    return
  fi
  if [ -e "$real" ] || [ -L "$real" ]; then
    trash=$(user_trash)
    base=${p##*/}
    dest="$trash/$base"
    [ -e "$dest" ] && dest="$trash/${base%.app} $(date +%H.%M.%S).app"
    if [ -d "$trash" ] && as_user mv "$real" "$dest" 2>/dev/null; then rc=0; fi
  fi
  if [ -e "$real" ] || [ -L "$real" ]; then
    finish_program "$i" failed "$rc" "Could not move it to the Trash. Quit it if it is open, then drag it to the Trash in Finder."
  else
    finish_program "$i" done 0 "Moved to the Trash"
  fi
}

# macOS updates are installed in Software Update, never here: on Apple silicon they need the
# owner's password (Mac Care macos.py leaves them to Software Update), and this step neither
# asks for passwords nor restarts the Mac.
do_step() {
  local i="$1" key="${T_ACTION[$1]}" url what ok fail rc
  if [ "$key" = "app-store" ]; then
    url="macappstore://showUpdatesPage"
    what="the App Store's Updates page"
    ok="Opened the App Store's Updates page. Click Update All there."
    fail="Could not open the App Store. Open it from the Dock and click Updates."
  elif [ "$OS_MAJOR" -ge 13 ]; then
    url="x-apple.systempreferences:com.apple.Software-Update-Settings.extension"
    what="Software Update in System Settings"
    ok="Opened Software Update in System Settings. Install the updates there; it may ask for the Mac's password, and the Mac may restart."
    fail="Could not open Software Update. Open System Settings and choose General > Software Update."
  elif [ "$OS_MAJOR" -ge 11 ] || [ "$OS_MINOR" -ge 14 ]; then
    url="x-apple.systempreferences:com.apple.preferences.softwareupdate"
    what="Software Update in System Preferences"
    ok="Opened Software Update in System Preferences. Install the updates there; it may ask for the Mac's password, and the Mac may restart."
    fail="Could not open Software Update. Open System Preferences and choose Software Update."
  else
    url="macappstore://showUpdatesPage"
    what="the App Store's Updates page"
    ok="Opened the App Store's Updates page, where this Mac gets macOS updates. Install them there; the Mac may restart."
    fail="Could not open the App Store. Open it and click Updates."
  fi
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_step "$i" "$key" started "Dry run: would open $what"; return; fi
  run_limited 30 "$TMPD/open-$i.txt" + in_session open "$url"
  rc=$?
  if [ "$rc" = "0" ]; then finish_step "$i" "$key" started "$ok"
  else finish_step "$i" "$key" failed "$fail"; fi
}

if [ "$N" -eq 0 ] && [ "$NI" -eq 0 ]; then
  say "  Nothing was chosen."
else
  say ""
fi
WORKING=1
i=0
while [ "$i" -lt "$N" ]; do
  CUR=""; [ "${T_TYPE[$i]}" = "P" ] && CUR=$i
  # Skipped before its turn (the row's menu in the window).
  if skip_asked; then
    say "  ${T_TITLE[$i]}"
    finish_skip "$i"
    i=$((i + 1))
    continue
  fi
  # Stop (in the window, or Control-C): what is running finishes, the rest is skipped.
  if stop_asked; then
    set_task "$i" skipped "Skipped: stopped by you"
    [ "${T_TYPE[$i]}" = "P" ] && [ "$DRY_RUN" = "0" ] && record "${T_NAME[$i]}" "${T_ID[$i]}" "${T_ACTION[$i]}" "${T_VER[$i]}" "${T_AVAIL[$i]}" skipped "" "Skipped"
    SKIPPED=$((SKIPPED + 1))
    i=$((i + 1))
    continue
  fi
  say "  ${T_TITLE[$i]}"
  set_task "$i" running ""
  case "${T_TYPE[$i]}" in
    X) finish_program "$i" failed "" "${T_TEXT[$i]}" ;;
    P)
      case "${T_ACTION[$i]}:${T_KIND[$i]}" in
        update:msupdate) do_update_mau "$i" ;;
        update:formula|update:cask) do_update_brew "$i" ;;
        remove:cask) do_remove_cask "$i" ;;
        remove:app) do_remove_app "$i" ;;
        *) finish_program "$i" failed "" "Skipped: not a task this step knows." ;;
      esac ;;
    S) do_step "$i" ;;
  esac
  i=$((i + 1))
done
CUR=""
# The programs to ignore from now on.
i=0
while [ "$i" -lt "$NI" ]; do
  [ "$DRY_RUN" = "1" ] || record_ignore "${I_NAME[$i]}" "${I_ID[$i]}" "${I_VER[$i]}" "${I_AVAIL[$i]}"
  say "  ${I_NAME[$i]}: ignored from now on"
  i=$((i + 1))
done
FINISHED_AT=$(date -u "+%Y-%m-%dT%H:%M:%SZ")

# --------------------------------------------------------------- saving --

SAVED=false
SAVE_ERR=""
if [ "$DRY_RUN" = "0" ] && { [ -n "$PROGS" ] || [ -n "$STEPS" ]; }; then
  OUT=""; SEP=""
  jo ""
  js startedAt "$STARTED_AT"; js finishedAt "$FINISHED_AT"; js computer "$COMPUTER"
  jb dryRun false; jb restartNeeded false
  jraw steps "[$STEPS]"; jraw programs "[$PROGS]"
  jc
  printf '%s\n' "$OUT" > "$TMPD/run.json"
  UJ="$VISIT/update.json"
  OLD="-"
  [ -f "$UJ" ] && OLD="$UJ"
  if ! helper "$TMPD/update.json" merge "$OLD" "$TMPD/run.json" || [ "$(head -c 1 "$TMPD/update.json" 2>/dev/null)" != "{" ]; then
    # An update.json that cannot be read is kept beside the new one, never overwritten. A
    # readable one is never set aside: it stays as it is, and the run is reported as not saved.
    rm -f "$TMPD/update.json"
    if [ "$OLD" != "-" ] && helper "$TMPD/old-log.json" log "$OLD" && [ "$(head -c 4 "$TMPD/old-log.json" 2>/dev/null)" = "null" ] &&
      mv "$UJ" "$VISIT/update (unreadable $(date "+%Y-%m-%d %H%M%S")).json" 2>/dev/null; then
      say "  The earlier update.json could not be read. It was kept as \"update (unreadable ...).json\" and a new one started."
      helper "$TMPD/update.json" merge - "$TMPD/run.json"
    fi
  fi
  if [ "$(head -c 1 "$TMPD/update.json" 2>/dev/null)" = "{" ] && cp "$TMPD/update.json" "$UJ.tmp" 2>/dev/null && mv -f "$UJ.tmp" "$UJ" 2>/dev/null; then
    SAVED=true
  else
    rm -f "$UJ.tmp" 2>/dev/null
    SAVE_ERR="Could not save update.json in $VISIT"
  fi
fi
_esc "$SAVE_ERR"
if [ "$DRY_RUN" = "1" ]; then prog "{\"t\":\"end\",\"saved\":false,\"dryRun\":true,\"error\":\"\"}"
else prog "{\"t\":\"end\",\"saved\":$SAVED,\"dryRun\":false,\"error\":\"$ESC\"}"; fi

say ""
if [ "$SKIPPED" -gt 0 ]; then say "  Stopped: $SKIPPED item(s) were skipped."; fi
if [ "$BAD" -gt 0 ]; then say "  Finished, with $BAD item(s) to look at above."
elif [ "$N" -gt 0 ]; then say "  Finished."; fi
if [ "$DRY_RUN" = "1" ]; then say "  Dry run: nothing was changed or saved."
elif [ "$SAVED" = "true" ]; then say "  Saved in $VISIT/update.json"
elif [ -n "$SAVE_ERR" ]; then say "  $SAVE_ERR"; fi

if [ -n "$UI_PID" ] && [ -z "$STOP_REQ" ]; then
  say "  The update window shows what happened. Close it when you are done."
  wait "$UI_PID" 2>/dev/null
  UI_PID=""
fi
[ -n "$SAVE_ERR" ] && exit 1
exit 0
