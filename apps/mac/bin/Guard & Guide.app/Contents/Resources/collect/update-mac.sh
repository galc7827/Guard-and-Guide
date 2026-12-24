#!/bin/bash
#
# Guard & Guide for Mac: update and clean up this Mac (the update step)
#
# Run by the app (through qac-update.sh), which shows the page and talks to this script through
# files in a folder of the run (--embed). It lists every app on this Mac that is not Apple's own
# (from the last check), flags the ones the report would question, and says which can be updated
# and how; each gets a choice (Update, Remove or Keep). macOS and App Store updates have a
# switch each. Then it does what was chosen, reports each step as it goes, and saves what
# happened in update.json for the report. A program can also be ignored (not suggested again)
# or, while the work runs, skipped. Without internet it says so and waits.
#
#   Updates   with Homebrew, for programs Homebrew installed, and with Microsoft AutoUpdate,
#             for Office, Teams, Edge and other Microsoft apps. For every other app the page
#             says whether a newer version exists (from Homebrew's public list of apps, read
#             from formulae.brew.sh; nothing is sent) and how that app updates itself.
#   Removing  apps go to the Trash through Finder; Homebrew's apps are uninstalled by Homebrew, except
#             those from an installer package, for which it would need the Mac's password.
#   macOS     Software Update and the App Store are opened, to install there.
#
# It never restarts the Mac, never types or stores a password, never closes an open app (it
# waits for you to quit it, or for you to press "Quit it for me"), and never touches Apple's
# own apps.
#
# Usage:  bash update-mac.sh --data-dir DIR --embed STATE [options]
#   --data-dir DIR       the folder with scan.json (the last check: what is on this Mac) and
#                        update.json (the log of earlier runs, written here)
#   --embed STATE        the app shows the page and talks to this script through the files in
#                        the folder STATE; --watch-pid PID is the app's process, and this
#                        stops when it is gone
#   --dry-run            show everything, change nothing, save nothing
# For tests:
#   --plan-file FILE     carry out a JSON plan with no app (and no --embed):
#                        {"programs":[{"name","id","action","kind","path"}],"macosUpdates":true,"appStore":true}
#                        update: kind formula|cask (id = Homebrew name) or msupdate (id = its app id)
#                        remove: kind cask (id = Homebrew name) or app (path = the app from scan.json)
#   --list-only          print the suggested choices as JSON and stop
#   --check-path PATH    say whether an app at PATH may be removed
#
# Needs macOS 10.12 or later.

DATA_DIR=""
DRY_RUN=0
PLAN_FILE=""
LIST_ONLY=0
CHECK_PATH=""
CHECK_PATH_SET=0
EMBED=""
EMBED_PID=""
while [ $# -gt 0 ]; do
  case "$1" in
    --data-dir) shift; DATA_DIR="${1:-}" ;;
    --dry-run) DRY_RUN=1 ;;
    --plan-file) shift; PLAN_FILE="${1:-}" ;;
    --list-only) LIST_ONLY=1 ;;
    --check-path) shift; CHECK_PATH="${1:-}"; CHECK_PATH_SET=1 ;;
    --embed) shift; EMBED="${1:-}" ;;
    --watch-pid) shift; EMBED_PID="${1:-}" ;;
    -h|--help) sed -n '3,40p' "$0"; exit 0 ;;
  esac
  [ $# -gt 0 ] && shift
done

# Test hooks (leave unset in real use): a root folder for the Applications folders, Homebrew
# and Microsoft AutoUpdate; the signed-in user's name; time limits (QAC_TIME_LIMIT: of the work on
# a program, not of the checks before it); a local copy of Homebrew's app list ("none" skips it);
# and the PlistBuddy to read app versions with.
R="${QAC_ROOT:-}"
SU_TIMEOUT="${QAC_SU_TIMEOUT:-60}"
OPEN_WAIT="${QAC_OPEN_WAIT:-120}"
TIME_LIMIT="${QAC_TIME_LIMIT:-}"
INDEX_FILE="${QAC_INDEX_FILE:-}"
PLISTBUDDY="${QAC_PLISTBUDDY:-/usr/libexec/PlistBuddy}"
case "$SU_TIMEOUT" in ''|*[!0-9]*) SU_TIMEOUT=60 ;; esac
case "$OPEN_WAIT" in ''|*[!0-9]*) OPEN_WAIT=120 ;; esac
case "$TIME_LIMIT" in ''|*[!0-9]*) TIME_LIMIT="" ;; esac
INDEX_URL="https://formulae.brew.sh/api/cask.json"
NET_URL="${QAC_NET_URL:-http://captive.apple.com/hotspot-detect.html}"
MSUPDATE="$R/Library/Application Support/Microsoft/MAU2.0/Microsoft AutoUpdate.app/Contents/MacOS/msupdate"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UI_DIR="$SCRIPT_DIR/mac-update"
HELPER="$UI_DIR/helper.js"
RULES="$SCRIPT_DIR/rules.json"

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

# stop_early TEXT: the update step cannot go on. TEXT is said; in the app (--embed) it is also the
# last line of the progress, an "end" with TEXT as its error, so the app shows it at
# once instead of waiting for more.
stop_early() {
  echo "  $1"
  if [ -n "$EMBED" ] && [ -d "$EMBED" ]; then
    _esc "$1"
    printf '%s\n' "{\"t\":\"end\",\"saved\":false,\"dryRun\":false,\"error\":\"$ESC\"}" >> "$EMBED/progress.jsonl" 2>/dev/null
  fi
  exit 1
}

# The processes a process started (pgrep; else ps).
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
# Whether the internet can be reached (5 seconds at most). Without curl, say yes. Where it can only
# be reached through the web proxy of the network settings, curl and Homebrew are told of it: they
# do not look there. (The same functions as in assess-mac.sh.)
net_page() { curl -fsS --max-time 5 "$NET_URL" 2>/dev/null < /dev/null | grep -q Success; }
web_proxy() {
  scutil --proxy 2>/dev/null | awk -v k="$1" '$1 == (k "Enable") { on = $3 } $1 == (k "Proxy") { h = $3 } $1 == (k "Port") { p = $3 }
    END { if (on == 1 && h ~ /^[A-Za-z0-9._-]+$/ && p ~ /^[0-9]*$/) print "http://" h (p == "" ? "" : ":" p) }'
}
net_ok() {
  local p s
  command -v curl >/dev/null 2>&1 || return 0
  net_page && return 0
  p=$(web_proxy HTTP); s=$(web_proxy HTTPS)
  [ -n "$p$s" ] || return 1
  [ -z "$p" ] || export http_proxy="$p"
  [ -z "$s" ] || export https_proxy="$s"
  net_page
}

# The app asks for another look (Start, or Check again): this may be another network, so a proxy that net_ok
# set is forgotten first. "go" in the file is Go on anyway: from then on the internet counts as there.
OWN_PROXY="${http_proxy:-}${https_proxy:-}"
net_again() {
  local word
  word=$(cat "$STATE/netcheck" 2>/dev/null)
  rm -f "$STATE/netcheck"
  [ -n "$OWN_PROXY" ] || unset http_proxy https_proxy
  net_ok && return 0
  [ "$word" = "go" ] || return 1
  net_ok() { return 0; }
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
# when it was skipped, and its output is watched so the page can say how far it is. Once WHOLE is
# set (Homebrew is changing the app), Skip stops nothing: a half-installed app does not open.
CUR=""
WHOLE=""
run_limited() {
  local secs="$1" out="$2" err="$3" n=0 pid
  shift 3
  [ -n "$CUR" ] && [ -n "$TIME_LIMIT" ] && [ "$TIME_LIMIT" -lt "$secs" ] && secs="$TIME_LIMIT"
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
      if [ -z "$WHOLE" ] && skip_asked; then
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

# Skip was chosen on the page for the program being worked on.
skip_asked() { [ -n "$CUR" ] && [ -f "$STATE/skip-$CUR" ]; }

# Tells the page when the command's output grows, and whether it downloads or installs.
NEWS_SIZE=""
NEWS_DETAIL=""
news() {
  local size stage
  [ -f "$1" ] || return 0
  size=$(wc -c < "$1" 2>/dev/null | tr -d ' ')
  [ "$size" != "$NEWS_SIZE" ] || return 0
  NEWS_SIZE=$size
  if [ "${T_ACTION[$CUR]}" = "remove" ]; then stage=""
  elif [ -n "$WHOLE" ]; then stage=Install
  else stage=$(tr '\r' '\n' < "$1" 2>/dev/null | awk '{ l = tolower($0) }
    l ~ /downloading|fetching/ { s = "Download" }
    l ~ /==> (upgrading [a-z]|pouring|moving|uninstalling|purging|removing)|installing/ { s = "Install" }
    END { print s }'); fi
  set_task "$CUR" running "$NEWS_DETAIL" "$stage"
}

# The last line of a command's output that says what went wrong, for the report (cleaned).
error_line() {
  [ -f "$1" ] || return 0
  grep -E '^(Error|error|sudo):' "$1" 2>/dev/null | tail -n 1 | tr -d '\000-\037' | cut -c1-160
}

# An app's version, read from its Info.plist the way the check reads it.
app_version() {
  local v
  [ -f "$1/Contents/Info.plist" ] || return 0
  v=$("$PLISTBUDDY" -c "Print :CFBundleShortVersionString" "$1/Contents/Info.plist" 2>/dev/null)
  [ -n "$v" ] || v=$("$PLISTBUDDY" -c "Print :CFBundleVersion" "$1/Contents/Info.plist" 2>/dev/null)
  printf '%s' "$v" | tr -d '\000-\037' | cut -c1-60
}

# Whether version A is newer than version B, by their numbers (the part before a comma, as
# Homebrew writes them).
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
# user: when this runs as root, they are run as the user signed in at the screen.
ME=$(id -u 2>/dev/null)
if [ "$ME" = "0" ]; then
  CUSER=$(stat -f %Su /dev/console 2>/dev/null)
  case "$CUSER" in root|loginwindow|_mbsetupuser) CUSER="" ;; esac
else
  CUSER=$(id -un 2>/dev/null)
fi
CUSER="${QAC_USER:-$CUSER}"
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
# own apps, and apps not found by the last check, are turned away before this.)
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
# A cask an app is handed over to: one of Homebrew's own (no owner/repo/name, which would add
# another source).
handover_token_ok() {
  case "$1" in [a-z0-9]*) ;; *) return 1 ;; esac
  case "$1" in *[!a-z0-9@._+-]*|*..*) return 1 ;; esac
  [ "${#1}" -le 100 ]
}
# An app's bundle id, in lower case ('' when it has none).
app_bundle_id() {
  [ -f "$1/Contents/Info.plist" ] || return 0
  "$PLISTBUDDY" -c "Print :CFBundleIdentifier" "$1/Contents/Info.plist" 2>/dev/null | tr -d '\000-\037' | tr 'A-Z' 'a-z' | cut -c1-200
}

# Whether an app itself is running: its own program (CFBundleExecutable), not the helpers,
# login items or launch agents that come with it.
app_open() {
  local exe agents=" "
  exe=$("$PLISTBUDDY" -c "Print :CFBundleExecutable" "$1/Contents/Info.plist" 2>/dev/null)
  [ -n "$exe" ] || { exe=${1##*/}; exe=${exe%.app}; }
  # (A launch agent's process is not the app, even when it runs the app's program. An open app is in
  # that list too: application.ID.1.2 now, and ID.1 or [0x0-0x1].ID before macOS 11.)
  command -v launchctl >/dev/null 2>&1 && agents=" $(launchctl list 2>/dev/null | B="$(app_bundle_id "$1")." awk '
    { l = tolower($3); b = ENVIRON["B"] }
    l ~ /^application\./ || l ~ /^\[0x/ || (index(l, b) == 1 && substr(l, length(b) + 1) ~ /^[0-9]+(\.[0-9]+)?$/) { next }
    $1 ~ /^[0-9]+$/ { printf "%s ", $1 }')"
  ps -axww -o pid= -o command= 2>/dev/null | P="$1/Contents/MacOS/$exe" A="$agents" awk '
    { pid = ""; if (match($0, /^ *[0-9]+ /)) { pid = $1; $0 = substr($0, RLENGTH + 1) } }
    pid != "" && index(ENVIRON["A"], " " pid " ") { next }
    $0 == ENVIRON["P"] || index($0, ENVIRON["P"] " -") == 1 { f = 1 }
    END { exit f ? 0 : 1 }'
}

# --------------------------------------------------------------------- setup --

if [ -z "$EMBED" ] && [ -z "$PLAN_FILE" ] && [ "$LIST_ONLY" = "0" ]; then
  echo "  This runs from the Guard & Guide app. Usage: bash update-mac.sh --data-dir DIR --embed STATE" >&2
  exit 2
fi
if [ -z "$DATA_DIR" ] || [ ! -f "$DATA_DIR/scan.json" ]; then
  stop_early "Your Mac has not been checked yet. Choose Check my Mac first."
fi
if ! command -v osascript >/dev/null 2>&1; then
  stop_early "The update step runs on a Mac only."
fi
OS_VER=$(sw_vers -productVersion 2>/dev/null)
case "$OS_VER" in
  10.[0-9]|10.[0-9].*)
    stop_early "This Mac's macOS is too old for the update step. Update its apps by hand." ;;
esac
# The app's own JavaScriptCore runs the helper (QAC_JS_HOST, the app's program with --run-js),
# which also works where JavaScript for Automation cannot start: on some older Macs a newer
# iPhone and iPad support part (MobileDevice) stops JXA from loading at all.
JS_HOST=""
if [ -n "${QAC_JS_HOST:-}" ] && [ -x "$QAC_JS_HOST" ] &&
   [ "$("$QAC_JS_HOST" --run-js check 2>/dev/null < /dev/null)" = "ok" ]; then
  JS_HOST=$QAC_JS_HOST
fi
# Else the helper needs JavaScript for Automation (see mac-update/jxa-check.js).
if [ -z "$JS_HOST" ] && [ "$(osascript -l JavaScript "$UI_DIR/jxa-check.js" 2>/dev/null < /dev/null)" != "ok" ]; then
  if osascript -l JavaScript "$UI_DIR/jxa-check.js" 2>&1 < /dev/null | grep -q MobileDevice; then
    stop_early "The update step cannot run on this Mac: a part of macOS it needs (the iPhone and iPad support) does not match this version of macOS. Update your apps by hand for now."
  fi
  stop_early "The update step cannot run on this Mac: a part of macOS it needs does not start. Update your apps by hand for now."
fi
OS_MAJOR=${OS_VER%%.*}
case "$OS_MAJOR" in ''|*[!0-9]*) OS_MAJOR=0 ;; esac
OS_MINOR=${OS_VER#*.}; OS_MINOR=${OS_MINOR%%.*}
case "$OS_MINOR" in ''|*[!0-9]*) OS_MINOR=0 ;; esac

COMPUTER=$(scutil --get ComputerName 2>/dev/null)
[ -n "$COMPUTER" ] || COMPUTER=$(hostname 2>/dev/null)

TMPD=$(mktemp -d "${TMPDIR:-/tmp}/qac-update.XXXXXX" 2>/dev/null)
if [ -z "$TMPD" ] || [ ! -d "$TMPD" ]; then
  stop_early "The update step could not start. If your Mac's disk is almost full, free some space, then try again."
fi
STATE=""
JOB_PIDS=""
WORKING=0
STOP_REQ=""
cleanup() {
  # shellcheck disable=SC2086
  [ -n "$JOB_PIDS" ] && stop_tree $JOB_PIDS
  rm -rf "$TMPD" 2>/dev/null
}
trap cleanup EXIT
# A stop while work is under way lets the current program finish, skips the rest and saves what
# was done.
on_signal() { if [ "$WORKING" = "1" ]; then STOP_REQ=1; else exit 130; fi; }
trap on_signal INT TERM HUP

# The helper writes its answer to a file (as UTF-8, whatever the language settings).
helper() {
  local out="$1"; shift
  if [ -n "$JS_HOST" ]; then "$JS_HOST" --run-js helper -o "$out" "$@" 2>> "$TMPD/helper.err" < /dev/null
  else osascript -l JavaScript "$HELPER" -o "$out" "$@" 2>> "$TMPD/helper.err" < /dev/null; fi
}

say ""
say "  Guard & Guide - update and clean up"
[ "$DRY_RUN" = "1" ] && say "  Dry run: nothing is changed or saved."

STATE="$TMPD/state"
# Run by the app: its folder is used, and the app is the "window".
[ -n "$EMBED" ] && STATE="$EMBED"
case "$EMBED_PID" in ''|*[!0-9]*) EMBED_PID="" ;; esac
PROG=""
mkdir -p "$STATE"
# ui_alive: the app that shows the page is still there.
ui_alive() { [ -z "$EMBED_PID" ] || kill -0 "$EMBED_PID" 2>/dev/null; }
prog() { [ -n "$PROG" ] && printf '%s\n' "$1" >> "$PROG"; }
check() { prog "{\"t\":\"check\",\"key\":\"$1\",\"state\":\"$2\"}"; }

# window_gone: the app is gone, so the work ends here (nothing to wait for without --embed).
window_gone() {
  [ -n "$EMBED" ] || return 1
  ui_alive && return 1
  say "  Closed without changes."
  exit 0
}
if [ -z "$PLAN_FILE" ] && [ "$LIST_ONLY" = "0" ]; then
  PROG="$STATE/progress.jsonl"
  : > "$PROG"
  # Without internet the page says so and waits: Check again, Go on anyway, or close it (Cancel).
  if ! net_ok; then
    say "  Waiting for the internet."
    prog '{"t":"net","ok":false}'
    while :; do
      window_gone
      if [ -f "$STATE/netcheck" ]; then
        net_again && break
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
# SUDO_ASKPASS makes Homebrew's own sudo calls fail at once instead of asking for a password.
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
# Whether the signed-in user is an administrator (in the group admin, 80): only an administrator may
# change the apps in Applications, as Homebrew does. For anyone else Homebrew counts as not there.
ADMIN=true
case " $([ -n "$CUSER" ] && id -G "$CUSER" 2>/dev/null) " in "  "|*" 80 "*) ;; *) ADMIN=false; BREW="" ;; esac
# Homebrew is not here: whether this Mac can have it. Homebrew's installer is for Apple silicon
# and macOS 15 or later, and installs it for the signed-in user. The page then offers to install it.
BREW_CAN=false
if [ -z "$BREW" ] && [ -n "$CUSER" ] && [ "$ADMIN" = "true" ] && [ "$OS_MAJOR" -ge 15 ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ]; then BREW_CAN=true; fi

BREW_STATE=none; BREW_PID=""
MAU_STATE=none; MAU_PID=""
INDEX_STATE=skipped; IDX_PID=""
SU_PID=""
OUTDATED="-"; CASKS="-"; SU_FILE="-"; MAU_FILE="-"; INDEX="-"

if [ -n "$BREW" ]; then
  if [ "$ME" = "0" ] && [ -z "$CUSER" ]; then BREW_STATE=root
  else
    say "  Asking Homebrew which programs have newer versions..."
    # --greedy also lists apps that update themselves ;
    # the helper drops those that already did.
    ( run_limited 120 "$TMPD/outdated.json" /dev/null brew_cmd outdated --greedy --json=v2; echo $? > "$TMPD/outdated.rc"
      run_limited 60 "$TMPD/casks.json" /dev/null brew_work info --json=v2 --installed --cask; echo $? > "$TMPD/casks.rc" ) &
    BREW_PID=$!
  fi
fi
# Microsoft AutoUpdate is asked what it would update, as the signed-in user (asking it to
# install when nothing is waiting makes it hang).
if [ -x "$MSUPDATE" ]; then
  if [ "$ME" = "0" ] && [ -z "$CUSER" ]; then MAU_STATE=root
  else
    say "  Asking Microsoft AutoUpdate which Microsoft apps have updates..."
    ( run_limited 120 "$TMPD/mau.txt" + mau_cmd --list; echo $? > "$TMPD/mau.rc" ) &
    MAU_PID=$!
  fi
fi
if [ -z "$PLAN_FILE" ]; then
  # Homebrew's public list of apps and their newest versions , so apps
  # Homebrew did not install can be checked too. Only read; nothing about this Mac is sent.
  if [ "$INDEX_FILE" = "none" ]; then :
  elif [ -n "$INDEX_FILE" ]; then
    if cp "$INDEX_FILE" "$TMPD/index.json" 2>/dev/null; then INDEX_STATE=ok; INDEX="$TMPD/index.json"; else INDEX_STATE=failed; fi
  elif command -v curl >/dev/null 2>&1; then
    say "  Looking up the newest versions of the apps online..."
    ( run_limited 60 "$TMPD/index.json" "$TMPD/index.err" curl -fsS --compressed --proto =https --max-time 45 "$INDEX_URL"; echo $? > "$TMPD/index.rc" ) &
    IDX_PID=$!
  fi
  # macOS updates waiting now (a few seconds; the last check's list is used if it is slow).
  if command -v softwareupdate >/dev/null 2>&1; then
    say "  Asking Apple which macOS updates are waiting..."
    ( run_limited "$SU_TIMEOUT" "$TMPD/su.txt" + softwareupdate --list; echo $? > "$TMPD/su.rc" ) &
    SU_PID=$!
  fi
fi
JOB_PIDS="$BREW_PID $MAU_PID $IDX_PID $SU_PID"
if [ -n "$BREW_PID" ]; then check brew running
elif [ "$BREW_CAN" = "true" ]; then check brew absent
else check brew "$BREW_STATE"; fi
if [ -n "$MAU_PID" ]; then check mau running; else check mau "$MAU_STATE"; fi
if [ -n "$IDX_PID" ]; then check index running; else check index "$INDEX_STATE"; fi
if [ -n "$SU_PID" ]; then check macos running; else check macos skipped; fi

# Waits for the checks, telling the page as each one finishes; stops if the app is closed.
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
js user "$CUSER"; js os "$OS_VER"; jb dryRun "$DRY_RUN"
js brew "$BREW_STATE"; jb brew_can "$BREW_CAN"; jb admin "$ADMIN"; js mau_state "$MAU_STATE"; js index_state "$INDEX_STATE"
jc
printf '%s\n' "$OUT" > "$TMPD/inputs.json"

CHOICES="$TMPD/choices.json"
# The log of earlier runs: programs ignored there stay so.
EARLIER=()
[ -f "$DATA_DIR/update.json" ] && EARLIER[0]="$DATA_DIR/update.json"
helper "$CHOICES" choices "${R:--}" "$TMPD/inputs.json" "$DATA_DIR/scan.json" "$RULES" "$OUTDATED" "$CASKS" "$SU_FILE" "$MAU_FILE" "$INDEX" ${EARLIER[@]+"${EARLIER[@]}"}
if [ "$(head -c 1 "$CHOICES" 2>/dev/null)" != "{" ]; then
  sed 's/^/    /' "$TMPD/helper.err" 2>/dev/null | tail -n 3
  stop_early "Could not read the last check of this Mac. Check your Mac again, then open Updates."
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
  cp "$CHOICES" "$STATE/choices.json"
  prog '{"t":"choices"}'
  # Until a plan is chosen; window_gone ends here if the app is closed.
  while :; do
    while ui_alive; do
      [ -f "$STATE/plan.json" ] && break
      if [ -f "$STATE/netcheck" ]; then
        if net_again; then prog '{"t":"net","ok":true}'; else prog '{"t":"net","ok":false}'; fi
      fi
      sleep 0.2
    done
    [ -f "$STATE/plan.json" ] && break
    window_gone
  done
  PLAN="$STATE/plan.json"
fi

# One task per line: P (do it) or X (refused, with the reason), then S for the steps.
helper "$TMPD/tasks.txt" tasks "$CHOICES" "$PLAN"
N=0
NI=0
while IFS="$US" read -r t_type t_action t_kind t_name t_id t_path t_ver t_avail t_text t_extra t_waits; do
  # Programs to ignore, or no longer (keep): nothing to run, only recorded.
  if [ "$t_type:$t_action" = "I:ignore" ] || [ "$t_type:$t_action" = "I:keep" ]; then
    I_ACTION[$NI]=$t_action; I_NAME[$NI]=$t_name; I_ID[$NI]=$t_id; I_VER[$NI]=$t_ver; I_AVAIL[$NI]=$t_avail
    NI=$((NI + 1))
    continue
  fi
  # Only the tasks this step knows are kept; any other line is left out, never run.
  case "$t_type:$t_action:$t_kind" in
    P:update:formula|P:update:cask|P:update:handover|P:update:msupdate|P:remove:cask|P:remove:app) ;;
    X:update:*|X:remove:*) case "$t_kind" in formula|cask|handover|msupdate|app|'') ;; *) continue ;; esac ;;
    S:homebrew:|S:app-store:|S:macos-updates:) ;;
    *) continue ;;
  esac
  T_TYPE[$N]=$t_type; T_ACTION[$N]=$t_action; T_KIND[$N]=$t_kind; T_NAME[$N]=$t_name; T_ID[$N]=$t_id
  T_PATH[$N]=$t_path; T_VER[$N]=$t_ver; T_AVAIL[$N]=$t_avail; T_TEXT[$N]=$t_text; T_EXTRA[$N]=$t_extra; T_WAITS[$N]=$t_waits
  case "$t_type" in
    P) T_TITLE[$N]=$t_text ;;
    X) if [ "$t_action" = "update" ]; then T_TITLE[$N]="Update $t_name"; else T_TITLE[$N]="Remove $t_name"; fi ;;
    S)
      if [ "$t_action" = "homebrew" ]; then T_TITLE[$N]="Install Homebrew"
      elif [ "$t_action" = "app-store" ]; then T_TITLE[$N]="Open the App Store's updates"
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
  k='"kind":"program"'; [ "${T_TYPE[$i]}" = "S" ] && k="\"kind\":\"step\",\"key\":\"${T_ACTION[$i]}\""
  ja_tasks="${ja_tasks:+$ja_tasks,}{\"title\":\"$ESC\",$k}"
  i=$((i + 1))
done
prog "{\"t\":\"tasks\",\"tasks\":[$ja_tasks]}"

# -------------------------------------------------------------- the work --

STARTED_AT=$(date -u "+%Y-%m-%dT%H:%M:%SZ")
PROGS=""
STEPS=""
BAD=0
SKIPPED=0
# The app macOS asks about: Guard & Guide (the app passes its name), else Terminal. Only plain
# letters, digits, spaces, dots, dashes and "&" are taken (it goes into words on the page).
HOST_APP="${QAC_HOST:-Terminal}"
case "$HOST_APP" in *[!A-Za-z0-9\ .\&-]*|'') HOST_APP=Terminal ;; esac
BLOCKED="macOS stopped $HOST_APP from changing this app. Allow $HOST_APP under System Settings > Privacy & Security > App Management, then try again."
GONE="The app is not there any more. Install it again from its maker's website."

# set_task I STATE DETAIL [STAGE] [OPEN_APP]: a line for the page. STAGE is Download or
# Install; OPEN_APP names an app that is open (the page then offers to quit it). noSkip: it is too
# late to skip it (WHOLE).
set_task() {
  local extra=""
  [ -n "$WHOLE" ] && [ "$2" = "running" ] && extra=',"noSkip":true'
  [ -n "${4:-}" ] && extra="$extra,\"stage\":\"$4\""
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
  rm -f "$STATE/skip-$i"
  SKIPPED=$((SKIPPED + 1))
  set_task "$i" skipped "$msg${note:+. $note}"
  say "    $msg"
}
dry_pause() { [ -n "$EMBED" ] && sleep 1; }
# (Embedded: the app being gone counts as Stop.)
stop_asked() { [ -n "$STOP_REQ" ] || [ -f "$STATE/stop" ] || { [ -n "$EMBED" ] && ! ui_alive; }; }

# finish_program I RESULT CODE MESSAGE [STATE] [DETAIL]: records a program (update.json) and shows
# the result; STATE is how the page shows it (done, attention or failed). MESSAGE is in plain
# words, as the report shows it; DETAIL (a command to run, what a tool said) is shown in the
# page only.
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

# Waits for an open app to be quit; never closes it by itself (open apps are
# skipped, never closed). Returns 1 if it is still open after OPEN_WAIT seconds or Stop was
# pressed, and 2 if it was skipped.
wait_closed() {
  local i="$1" real="$2" n=0 app text
  [ "$DRY_RUN" = "1" ] && return 0
  app_open "$real" || return 0
  app=${real##*/}; app=${app%.app}; OPEN_NAME=$app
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
# What came of waiting: the program is skipped, or was left because it stayed open, or because another app
# that Homebrew changes with it did (OPEN_NAME).
still_open() {
  local own="${T_PATH[$1]##*/}" who="It" what="it" quit="it" msg
  own="${own%.app}"
  [ "${own:-${T_NAME[$1]}}" = "$OPEN_NAME" ] || { who="$OPEN_NAME"; what="${T_NAME[$1]}"; quit="$OPEN_NAME"; }
  msg="$who was open, so $what was skipped. Quit $quit, then update again."
  [ "${T_ACTION[$1]}" = "remove" ] && msg="$who was open, so $what was not removed. Quit $quit, then try again."
  if [ "$2" = "2" ]; then finish_skip "$1"; else finish_program "$1" failed "" "$msg" attention; fi
}

# A Homebrew command that did not work : FAIL_MSG in plain
# words for the report, FAIL_DETAIL for the page (what to run, what Homebrew said).
brew_failure() {
  local f="$1" verb="$2" args="$3" rc="$4" e
  local offline="This Mac is not connected to the internet. Connect to Wi-Fi, then try again."
  FAIL_DETAIL=""
  if grep -q 'App Management' "$f" 2>/dev/null; then FAIL_MSG="$BLOCKED"; return; fi
  if grep -qiE 'not enough (free )?(disk )?space|no space left' "$f" 2>/dev/null; then FAIL_MSG="Not enough storage space. Free up some space, then try again."; return; fi
  if grep -qiE 'curl: \([0-9]+\)|failed to download|download failed|could not resolve host|failed to connect|couldn.t connect|network is unreachable|appears to be offline|unable to access' "$f" 2>/dev/null; then
    FAIL_MSG="Could not download it. Check the internet connection, then try again."
    net_ok || FAIL_MSG="$offline"
    return
  fi
  if grep -qiE 'sha256 mismatch|checksum' "$f" 2>/dev/null; then FAIL_MSG="The download was not what Homebrew expected, so it was not installed. Try again later."; return; fi
  # (what sudo itself says: the word password alone is also in the name of an app, 1Password)
  if grep -qiE '^sudo:|a (terminal|password) is required|no password was provided|requires sudo' "$f" 2>/dev/null; then
    FAIL_MSG="It needs the Mac's administrator password, which this step never types."
    FAIL_DETAIL="Update it from the program itself, or ask someone you trust to help."
    [ "$verb" = "remove" ] && FAIL_DETAIL="Drag it to the Trash in Finder, or ask someone you trust to help."
    return
  fi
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

# The app's version after an update, checked afterwards: the
# updater finishing is not proof that the app changed.
version_problem() {
  local real="$1" was="$2" now
  [ -n "$real" ] || return 0
  if [ ! -f "$real/Contents/Info.plist" ]; then echo "It did not install. $GONE"; return; fi
  now=$(app_version "$real")
  if [ -n "$was" ] && [ -n "$now" ] && ! ver_newer "$now" "$was"; then echo "$now"; fi
}

# Downloads a cask before anything is changed, so that Skip has nothing to break; then its apps are
# waited for again (one may have been opened meanwhile). Returns 1 when the program ends here.
brew_fetch() {
  local i="$1" waits="$2" id="${T_ID[$1]}" avail="${T_AVAIL[$1]}" out="$TMPD/fetch-$1.txt" rc
  run_text "$i" "Downloading ${avail:+version }${avail:-the newest version}..."
  run_limited 3600 "$out" + brew_work fetch --cask "$id"
  rc=$?
  if [ "$rc" = "126" ] || skip_asked; then finish_skip "$i"
  elif [ "$rc" = "124" ]; then finish_program "$i" failed "" "Stopped after an hour without finishing."
  elif [ "$rc" = "125" ]; then finish_program "$i" failed "" "No one is signed in to run Homebrew as."
  elif [ "$rc" != "0" ]; then brew_failure "$out" download "fetch --cask $id" "$rc"; finish_program "$i" failed "$rc" "$FAIL_MSG" "" "$FAIL_DETAIL"
  else
    wait_all "$i" "$waits" && return 0
    still_open "$i" $?
  fi
  return 1
}

do_update_brew() {
  local i="$1" id="${T_ID[$1]}" kind="${T_KIND[$1]}" avail="${T_AVAIL[$1]}" args rc out real was v now waits gone=""
  args="upgrade $id"
  [ "$kind" = "cask" ] && args="upgrade --cask --greedy $id"
  if ! token_ok "$id"; then finish_program "$i" failed "" "Not updated: Homebrew does not know it by that name."; return; fi
  waits=$(task_waits "$i")
  # A cask is updated only when its app can be checked to be closed.
  if [ "$kind" = "cask" ] && [ -z "$waits" ]; then finish_program "$i" failed "" "Not updated: $NO_APP" "" "To update it anyway, quit it, then update again."; return; fi
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_program "$i" dry-run "" "Dry run: would run brew $args"; return; fi
  if [ -z "$BREW" ]; then finish_program "$i" failed "" "Homebrew is not on this Mac."; return; fi
  real=$(task_app "$i")
  wait_all "$i" "$waits" || { still_open "$i" $?; return; }
  was=""; [ -n "$real" ] && was=$(app_version "$real")
  [ -n "$was" ] || was="${T_VER[$i]}"
  out="$TMPD/brew-$i.txt"
  # A cask Homebrew manages is updated with --greedy.
  if [ "$kind" = "cask" ]; then
    brew_fetch "$i" "$waits" || return
    WHOLE=1
    run_text "$i" "Installing ${avail:+version }${avail:-the newest version}..."
    run_limited 3600 "$out" + brew_work upgrade --cask --greedy "$id"
  else
    run_text "$i" "Downloading and installing ${avail:+version }${avail:-the newest version}..."
    run_limited 3600 "$out" + brew_work upgrade "$id"
  fi
  rc=$?
  if [ "$rc" = "126" ]; then finish_skip "$i"; return; fi
  [ -n "$real" ] && [ ! -f "$real/Contents/Info.plist" ] && gone=" $GONE"
  # macOS App Management can stop Homebrew changing an app with only a popup, and brew may
  # still exit 0.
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
  elif [ "$rc" = "124" ]; then finish_program "$i" failed "" "Stopped after an hour without finishing.$gone"
  elif [ "$rc" = "125" ]; then finish_program "$i" failed "" "No one is signed in to run Homebrew as."
  else brew_failure "$out" update "$args" "$rc"; finish_program "$i" failed "$rc" "$FAIL_MSG$gone" "" "$FAIL_DETAIL"; fi
}

# Microsoft AutoUpdate, told to install only what it listed, with AutoUpdate itself first when
# it has an update (it can exit 0 after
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
  if [ -z "$waits" ]; then finish_program "$i" failed "" "Not removed: $NO_APP" "" "To remove it anyway, quit it, then try again."; return; fi
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_program "$i" dry-run "" "Dry run: would run brew uninstall --cask $id"; return; fi
  if [ -z "$BREW" ]; then finish_program "$i" failed "" "Homebrew is not on this Mac."; return; fi
  # Homebrew would quit the app itself; it is left to you instead.
  wait_all "$i" "$waits" || { still_open "$i" $?; return; }
  WHOLE=1
  run_text "$i" "Removing it with Homebrew..."
  out="$TMPD/brew-$i.txt"
  run_limited 900 "$out" + brew_work uninstall --cask "$id"
  rc=$?
  if [ "$rc" = "0" ]; then finish_program "$i" done 0 "Removed with Homebrew"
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
  # Mac's password itself. That is for you to type; this step never does.
  owner=$(stat -f %Su "$real" 2>/dev/null)
  # The first time, macOS asks whether this app may control Finder; without an answer Finder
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

# --------------------------------------------------------- Homebrew --
# Homebrew, from its newest release: downloaded now (never kept in the app), checked to be
# Homebrew's own package, then installed by macOS's installer once macOS has asked for the Mac's
# password in its own window. This step never sees or types the password.
BREW_PKG_URL="https://github.com/Homebrew/brew/releases/latest/download/Homebrew.pkg"
# Run with sh: $1 the downloaded package; $2 "check" (as the signed-in user, before the password
# is asked) or "install" (as root, by macOS's password request). Only Homebrew's own package is
# installed: signed with Homebrew's Developer ID Installer certificate (team 927JGANW46) and
# notarized by Apple. To install, it is copied where only root can change it, checked again
# there, and installed from that copy, so it cannot be swapped after the check. Nothing but the
# package's path comes from outside this text.
IFS= read -r -d '' BREW_ROOT_SCRIPT <<'QACROOT' || true
set -u
if [ "${2:-}" = install ]; then PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH; fi
team=927JGANW46
src=${1:-}
if [ ! -f "$src" ] || [ -L "$src" ]; then echo "QAC-NO-FILE" >&2; exit 3; fi
verify() {
  s=$(pkgutil --check-signature "$1" 2>&1) || return 1
  printf '%s\n' "$s" | grep -q 'Status: signed by a developer certificate issued by Apple for distribution' || return 1
  printf '%s\n' "$s" | grep -q 'Notarization: trusted by the Apple notary service' || return 1
  printf '%s\n' "$s" | grep -Eq "^[[:space:]]*1\. Developer ID Installer: .+ \($team\)\$" || return 1
  g=$(spctl -a -vv -t install "$1" 2>&1) || return 1
  printf '%s\n' "$g" | grep -q ': accepted$' || return 1
  printf '%s\n' "$g" | grep -qx 'source=Notarized Developer ID' || return 1
  printf '%s\n' "$g" | grep -Eq "^origin=Developer ID Installer: .+ \($team\)\$" || return 1
}
if [ "${2:-}" != install ]; then
  verify "$src" || { echo "QAC-NOT-HOMEBREW" >&2; exit 3; }
  exit 0
fi
w=$(mktemp -d /private/var/tmp/qac-homebrew.XXXXXX) || { echo "QAC-NO-FOLDER" >&2; exit 4; }
trap 'rm -rf "$w"' EXIT
cp "$src" "$w/Homebrew.pkg" || { echo "QAC-NO-COPY" >&2; exit 4; }
verify "$w/Homebrew.pkg" || { echo "QAC-NOT-HOMEBREW" >&2; exit 3; }
installer -pkg "$w/Homebrew.pkg" -target / 1>&2
QACROOT
NOT_HOMEBREW="Not installed: the download is not Homebrew's own installer (signed by Homebrew and checked by Apple), so nothing was changed. Install Homebrew from brew.sh instead."

do_install_brew() {
  local i="$1" pkg out rc sz v
  if [ -n "$BREW" ]; then finish_step "$i" homebrew done "Homebrew is already on this Mac."; return; fi
  if [ "$BREW_CAN" != "true" ]; then finish_step "$i" homebrew failed "Homebrew cannot be installed on this Mac: it needs a Mac with Apple silicon and macOS 15 or later."; return; fi
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_step "$i" homebrew done "Dry run: would download the newest Homebrew and install it"; return; fi
  pkg="$TMPD/Homebrew.pkg"
  out="$TMPD/brew-install.txt"
  rm -f "$pkg"
  run_text "$i" "Downloading the newest Homebrew (about 150 MB)..."
  run_limited 1200 "$TMPD/brew-download.txt" + curl -fsSL --proto =https --proto-redir =https --max-time 1100 --max-filesize 1073741824 -o "$pkg" "$BREW_PKG_URL"
  rc=$?
  sz=$(wc -c < "$pkg" 2>/dev/null | tr -d ' ')
  case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
  if [ "$rc" != "0" ] || [ "$sz" -lt 1048576 ] || [ "$sz" -gt 1073741824 ]; then
    rm -f "$pkg"
    if [ "$rc" = "124" ]; then finish_step "$i" homebrew failed "Homebrew could not be downloaded: it took more than 20 minutes. Try again on a faster connection."
    elif ! net_ok; then finish_step "$i" homebrew failed "Homebrew could not be downloaded: this Mac is not connected to the internet."
    else finish_step "$i" homebrew failed "Homebrew could not be downloaded just now. Try again later."; fi
    return
  fi
  run_text "$i" "Checking that it is Homebrew's own installer..."
  if ! run_limited 120 "$out" + sh -c "$BREW_ROOT_SCRIPT" qac "$pkg" check; then
    rm -f "$pkg"
    finish_step "$i" homebrew failed "$NOT_HOMEBREW"
    return
  fi
  # Stopped while it downloaded: the password is not asked.
  if stop_asked; then
    rm -f "$pkg"
    finish_step "$i" homebrew skipped "Not installed: stopped by you."
    return
  fi
  run_text "$i" "macOS is asking for the Mac's password to install Homebrew. Type it in macOS's own window."
  if [ "$ME" = "0" ]; then
    run_limited 1800 "$out" + sh -c "$BREW_ROOT_SCRIPT" qac "$pkg" install
  else
    run_limited 1800 "$out" + in_session osascript -e 'on run argv' \
      -e 'do shell script "/bin/sh -c " & quoted form of (item 1 of argv) & " qac " & quoted form of (item 2 of argv) & " install" with prompt (item 3 of argv) with administrator privileges' \
      -e 'end run' "$BREW_ROOT_SCRIPT" "$pkg" "$HOST_APP wants to install Homebrew, a free tool that installs and updates apps."
  fi
  rc=$?
  rm -f "$pkg"
  # Only an install that finished is used for the apps handed over to it.
  [ "$rc" = "0" ] && [ -x "$R/opt/homebrew/bin/brew" ] && BREW="$R/opt/homebrew/bin/brew"
  if [ "$rc" = "0" ] && [ -n "$BREW" ]; then
    run_limited 120 "$TMPD/brew-version.txt" + brew_work --version
    v=$(head -n 1 "$TMPD/brew-version.txt" 2>/dev/null | sed -n 's/^Homebrew \([0-9][0-9A-Za-z.-]*\).*/\1/p')
    finish_step "$i" homebrew done "Installed Homebrew${v:+ $v}. The Updates page uses it to update your apps."
  elif grep -qE '\(-128\)|User canceled' "$out" 2>/dev/null; then
    finish_step "$i" homebrew failed "Not installed: the password request was cancelled."
  elif grep -q 'QAC-NOT-HOMEBREW' "$out" 2>/dev/null; then
    finish_step "$i" homebrew failed "$NOT_HOMEBREW"
  elif [ "$rc" = "124" ]; then
    finish_step "$i" homebrew failed "Homebrew's installer did not finish within 30 minutes. Check Updates again later: it may still finish."
  elif [ "$rc" = "0" ]; then
    finish_step "$i" homebrew failed "The installer finished, but Homebrew is not in /opt/homebrew. Install it from brew.sh instead."
  else
    finish_step "$i" homebrew failed "Homebrew could not be installed. Install it from brew.sh instead."
  fi
}

# An app handed over to Homebrew: Homebrew installs the newest version in its place, and this step
# updates it with Homebrew from then on. The old app goes to the Trash first (Homebrew would otherwise
# delete it itself), and is put back if Homebrew could not install the new one.
do_handover() {
  local i="$1" id="${T_ID[$1]}" p="${T_PATH[$1]}" avail="${T_AVAIL[$1]}" why real waits now trash dest base rc out back oldbid newbid
  if ! handover_token_ok "$id"; then finish_program "$i" failed "" "Not updated: Homebrew does not know it by that name."; return; fi
  why=$(path_problem "$p")
  case "$p" in
    /Applications/*/*) [ -n "$why" ] || why="it is not directly in Applications" ;;
    /Applications/*) ;;
    *) [ -n "$why" ] || why="it is not in the Applications folder" ;;
  esac
  if [ -n "$why" ]; then finish_program "$i" failed "" "Not updated: $why."; return; fi
  real="$R$p"
  if [ -L "$real" ] || [ ! -d "$real" ]; then finish_program "$i" failed "" "Not updated: the app is not there any more."; return; fi
  if [ "$DRY_RUN" = "1" ]; then dry_pause; finish_program "$i" dry-run "" "Dry run: would move it to the Trash and run brew install --cask $id"; return; fi
  if [ -z "$BREW" ]; then finish_program "$i" failed "" "Not updated: Homebrew is not on this Mac."; return; fi
  waits=$(task_waits "$i")
  wait_all "$i" "$waits" || { still_open "$i" $?; return; }
  brew_fetch "$i" "$waits" || return
  WHOLE=1
  trash=$(user_trash)
  base=${p##*/}
  dest="$trash/$base"
  [ -e "$dest" ] && dest="$trash/${base%.app} $(date +%H.%M.%S).app"
  oldbid=$(app_bundle_id "$real")
  run_text "$i" "Moving the old version to the Trash..."
  if [ ! -d "$trash" ] || ! as_user mv "$real" "$dest" 2> "$TMPD/handover-$i.txt"; then
    if grep -q 'Operation not permitted' "$TMPD/handover-$i.txt" 2>/dev/null; then finish_program "$i" failed "" "$BLOCKED"
    else finish_program "$i" failed "" "Not updated: the old version could not be moved to the Trash (it may have been installed for all users). Update it from the app itself."; fi
    return
  fi
  run_text "$i" "Homebrew is installing ${avail:+version }${avail:-the newest version}..."
  out="$TMPD/brew-$i.txt"
  run_limited 3600 "$out" + brew_work install --cask "$id"
  rc=$?
  # An app of the same name is not always the same app: when Homebrew's is another one (another
  # bundle id), it is removed again and the person's own app goes back.
  newbid=""
  [ "$rc" = "0" ] && [ -d "$real" ] && newbid=$(app_bundle_id "$real")
  if [ -n "$oldbid" ] && [ -n "$newbid" ] && [ "$oldbid" != "$newbid" ]; then
    run_text "$i" "Homebrew's $id is another app: removing it again..."
    run_limited 600 "$TMPD/brew-undo-$i.txt" + brew_work uninstall --cask "$id"
    if [ -d "$real" ] && [ ! -L "$real" ]; then as_user mv "$real" "$trash/${base%.app} (Homebrew $(date +%H.%M.%S)).app" 2>/dev/null; fi
    back=" The old version is in the Trash: drag it back to Applications."
    if [ ! -e "$real" ] && [ ! -L "$real" ] && [ -d "$dest" ] && as_user mv "$dest" "$real" 2>/dev/null; then back=" It was left as it was."; fi
    finish_program "$i" failed "" "Not updated: Homebrew's $id is a different app with the same name.$back"
    return
  fi
  if [ "$rc" = "0" ] && [ -f "$real/Contents/Info.plist" ] && ! grep -q 'App Management' "$out" 2>/dev/null; then
    now=$(app_version "$real")
    finish_program "$i" done 0 "Updated to ${now:-${avail:-the newest version}} with Homebrew. The old version is in the Trash."
    return
  fi
  # Not installed: the old version goes back where it was.
  back=" The old version is in the Trash: drag it back to Applications."
  if [ ! -e "$real" ] && [ ! -L "$real" ] && [ -d "$dest" ] && as_user mv "$dest" "$real" 2>/dev/null; then back=" The old version was put back."; fi
  if grep -q 'App Management' "$out" 2>/dev/null; then finish_program "$i" failed "$rc" "$BLOCKED$back"
  elif [ "$rc" = "124" ]; then finish_program "$i" failed "" "Stopped after an hour without finishing.$back"
  elif [ "$rc" = "125" ]; then finish_program "$i" failed "" "No one is signed in to run Homebrew as.$back"
  elif [ "$rc" = "0" ]; then finish_program "$i" failed 0 "Homebrew finished, but the new version is not in Applications.$back"
  else brew_failure "$out" install "install --cask $id" "$rc"; finish_program "$i" failed "$rc" "$FAIL_MSG$back" "" "$FAIL_DETAIL"; fi
}

# macOS updates are installed in Software Update, never here: on Apple silicon they need the
# administrator's password, and this step neither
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
  WHOLE=""
  CUR=""; [ "${T_TYPE[$i]}" = "P" ] && CUR=$i
  # Skipped before its turn (the row's menu on the page).
  if skip_asked; then
    say "  ${T_TITLE[$i]}"
    finish_skip "$i"
    i=$((i + 1))
    continue
  fi
  # Stop (on the page, or a signal): what is running finishes, the rest is skipped.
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
        update:handover) do_handover "$i" ;;
        remove:cask) do_remove_cask "$i" ;;
        remove:app) do_remove_app "$i" ;;
        *) finish_program "$i" failed "" "Skipped: not a task this step knows." ;;
      esac ;;
    S) if [ "${T_ACTION[$i]}" = "homebrew" ]; then do_install_brew "$i"; else do_step "$i"; fi ;;
  esac
  # "Do not suggest it again" was chosen too late to skip it: it is still not suggested again.
  if [ -n "$CUR" ] && [ "$DRY_RUN" = "0" ] && [ "$(head -n 1 "$STATE/skip-$i" 2>/dev/null)" = "ignore" ]; then record_ignore "${T_NAME[$i]}" "${T_ID[$i]}" "${T_VER[$i]}" "${T_AVAIL[$i]}"; fi
  i=$((i + 1))
done
CUR=""
# The programs to ignore from now on, and the ones to suggest again.
i=0
while [ "$i" -lt "$NI" ]; do
  if [ "${I_ACTION[$i]}" = "keep" ]; then
    [ "$DRY_RUN" = "1" ] || record "${I_NAME[$i]}" "${I_ID[$i]}" keep "${I_VER[$i]}" "${I_AVAIL[$i]}" done "" "Suggested again"
    say "  ${I_NAME[$i]}: suggested again from now on"
  else
    [ "$DRY_RUN" = "1" ] || record_ignore "${I_NAME[$i]}" "${I_ID[$i]}" "${I_VER[$i]}" "${I_AVAIL[$i]}"
    say "  ${I_NAME[$i]}: ignored from now on"
  fi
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
  UJ="$DATA_DIR/update.json"
  OLD="-"
  [ -f "$UJ" ] && OLD="$UJ"
  if ! helper "$TMPD/update.json" merge "$OLD" "$TMPD/run.json" || [ "$(head -c 1 "$TMPD/update.json" 2>/dev/null)" != "{" ]; then
    # An update.json that cannot be read is kept beside the new one, never overwritten. A
    # readable one is never set aside: it stays as it is, and the run is reported as not saved.
    rm -f "$TMPD/update.json"
    if [ "$OLD" != "-" ] && helper "$TMPD/old-log.json" log "$OLD" && [ "$(head -c 4 "$TMPD/old-log.json" 2>/dev/null)" = "null" ] &&
      mv "$UJ" "$DATA_DIR/update (unreadable $(date "+%Y-%m-%d %H%M%S")).json" 2>/dev/null; then
      say "  The earlier update.json could not be read. It was kept as \"update (unreadable ...).json\" and a new one started."
      helper "$TMPD/update.json" merge - "$TMPD/run.json"
    fi
  fi
  if [ "$(head -c 1 "$TMPD/update.json" 2>/dev/null)" = "{" ] && cp "$TMPD/update.json" "$UJ.tmp" 2>/dev/null && mv -f "$UJ.tmp" "$UJ" 2>/dev/null; then
    SAVED=true
  else
    rm -f "$UJ.tmp" 2>/dev/null
    SAVE_ERR="Could not save update.json in $DATA_DIR"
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
elif [ "$SAVED" = "true" ]; then say "  Saved in $DATA_DIR/update.json"
elif [ -n "$SAVE_ERR" ]; then say "  $SAVE_ERR"; fi

[ -n "$SAVE_ERR" ] && exit 1
exit 0
