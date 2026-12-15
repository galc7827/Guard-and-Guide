#!/bin/bash
#
# Computer Check-Up Kit - macOS assessment (BEFORE and AFTER only read)
#
# Collects facts about this Mac's condition, security settings, updates and
# software. Each Mac gets its own folder in Check-Ups on the USB stick (found
# again by serial number), with one subfolder per visit holding before.json,
# update.json and after.json. BEFORE and AFTER change no settings on the Mac;
# UPDATE (update-mac.sh) changes only what you choose in its window.
#
# Usage:  bash assess-mac.sh [pre|update|post] [options]      (asks if left out)
#   pre | update | post  BEFORE, UPDATE (update and clean up) or AFTER your work
#   --data DIR         where the Check-Ups folder is (default: on the stick)
#   --owner TEXT       owner's name        --nickname TEXT   e.g. "Pat's laptop"
#   --note TEXT        something you did (repeat for more)
#   --quick            skip the online software update check
#   --no-open          don't offer to open the report
#   UPDATE also takes --dry-run, --plan-file FILE and --list-only (see update-mac.sh).
#   --start            (with no phase given) show the check-up window, which runs the steps
#                      below in this script; if it cannot open, use the typed menu
#   --gui              (the Start Check-Up app) --start with no Terminal: if the window cannot
#                      open, the same steps are asked in Mac dialogs instead of the typed menu
#   --ui               (the window's own runs) report each step as a line "@@CHECKUP@@" and a
#                      JSON object on file 3 instead of printing text
#   --answers-file FILE  the owner, the nickname and one note per line (from the window)
#
# Works on OS X 10.9 Mavericks and later: bash 3.2 and built-in tools only
# (the check-up window and the update window need 10.10). No administrator password needed.

CHECKUP_VERSION="1.5.0"

PHASE=""
DATA=""
QUICK=0
NO_OPEN=0
OWNER=""
NICKNAME=""
NOTES=""
UPDATE_ARGS=""
UPDATE_PLAN=""
START=0
UI=0
GUI=0
ANSWERS_FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    pre|post|update) PHASE="$1" ;;
    --phase) shift; PHASE="$1" ;;
    --data|--out) shift; DATA="$1" ;;
    --owner) shift; OWNER="$1" ;;
    --nickname) shift; NICKNAME="$1" ;;
    --note) shift; NOTES="$NOTES$1
" ;;
    --quick|--skip-updates) QUICK=1 ;;
    --no-open) NO_OPEN=1 ;;
    --start) START=1 ;;
    --gui) START=1; GUI=1 ;;
    --ui) UI=1 ;;
    --answers-file) shift; ANSWERS_FILE="$1" ;;
    --dry-run) UPDATE_ARGS="$UPDATE_ARGS --dry-run" ;;
    --list-only) UPDATE_ARGS="$UPDATE_ARGS --list-only" ;;
    --plan-file) shift; UPDATE_PLAN="$1" ;;
    -h|--help) sed -n '3,26p' "$0"; exit 0 ;;
  esac
  shift
done
case "$PHASE" in pre|post|update) ;; *) PHASE="" ;; esac
INTERACTIVE=0
[ -z "$PHASE" ] && INTERACTIVE=1
# What was asked for on the command line, to pass on to the check-up window's own runs.
DATA_ARG="$DATA"
# A run for the check-up window: it needs a phase, and says everything as protocol lines on
# file 3 (the window reads them) instead of text.
[ -n "$PHASE" ] || UI=0
[ "$PHASE" = "update" ] && UI=0
if [ "$UI" = "1" ]; then exec 3>&1 1>/dev/null; fi

# Test hooks (leave unset in real use).
R="${CHECKUP_ROOT:-}"
PLISTBUDDY="${CHECKUP_PLISTBUDDY:-/usr/libexec/PlistBuddy}"
SOCKETFILTERFW="${CHECKUP_SOCKETFILTERFW:-/usr/libexec/ApplicationFirewall/socketfilterfw}"
UPDATE_TIMEOUT="${CHECKUP_UPDATE_TIMEOUT:-240}"
BACKUP_DIR="${CHECKUP_BACKUP_DIR:-/Users/Shared/Check-Up Kit}"
# A local copy of Homebrew's public app list instead of downloading it ("none" skips it).
INDEX_FILE="${CHECKUP_INDEX_FILE:-}"
# The page asked whether there is internet: Apple's own "are you online" page says "Success".
NET_URL="${CHECKUP_NET_URL:-http://captive.apple.com/hotspot-detect.html}"

# ----------------------------------------------------------------- helpers --

# Whether the internet can be reached (5 seconds at most). Without curl, say yes.
net_ok() {
  command -v curl >/dev/null 2>&1 || return 0
  curl -fsS --max-time 5 "$NET_URL" 2>/dev/null < /dev/null | grep -q Success
}
NET_TITLE="This Mac is not connected to the internet"
NET_FIX="Connect to Wi-Fi first (click the Wi-Fi icon at the top right of the screen), then press Check again."
NET_SCAN_TEXT="The check-up still works, but without the internet it can't look for system and program updates. $NET_FIX"
NET_UPDATE_TEXT="Updates need the internet. $NET_FIX"

BS='\'
DQ='"'
TAB=$(printf '\t')
CR=$(printf '\r')
NL='
'
ERRORS=""

adderr() { ERRORS="$ERRORS$1$NL"; }

# Escape a value for JSON; result in $ESC (no subshell, for speed).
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

# Minimal JSON writer. Output accumulates in $OUT.
OUT=""
SEP=""
_c()  { OUT="$OUT$SEP"; SEP=","; }
_k()  { _c; _esc "$1"; OUT="$OUT\"$ESC\":"; }
jo()  { _c; if [ -n "$1" ]; then _esc "$1"; OUT="$OUT\"$ESC\":"; fi; OUT="$OUT{"; SEP=""; }
jc()  { OUT="$OUT}"; SEP=","; }
ja()  { _c; if [ -n "$1" ]; then _esc "$1"; OUT="$OUT\"$ESC\":"; fi; OUT="$OUT["; SEP=""; }
jac() { OUT="$OUT]"; SEP=","; }
# string (empty -> null)
js()  { _k "$1"; if [ -z "$2" ]; then OUT="${OUT}null"; else _esc "$2"; OUT="$OUT\"$ESC\""; fi; }
# integer (anything else -> null)
jn()  {
  _k "$1"
  case "$2" in
    ''|-|*[!0-9-]*|?*-*) OUT="${OUT}null" ;;
    -*) OUT="$OUT-$((10#${2#-}))" ;;
    *) OUT="$OUT$((10#$2))" ;;
  esac
}
# boolean (unknown -> null)
jb()  {
  _k "$1"
  case "$2" in
    1|true|TRUE|True|yes|YES|Yes|on|On|ON) OUT="${OUT}true" ;;
    0|false|FALSE|False|no|NO|No|off|Off|OFF) OUT="${OUT}false" ;;
    *) OUT="${OUT}null" ;;
  esac
}
# string element of an array
vs()  { _c; if [ -z "$1" ]; then OUT="${OUT}null"; else _esc "$1"; OUT="$OUT\"$ESC\""; fi; }

# First scalar value for <key>NAME</key> in plist XML text.
pkey() {
  printf '%s\n' "$1" | awk -v k="<key>$2</key>" '
    {
      line = $0
      if (!f) {
        p = index(line, k)
        if (p == 0) next
        f = 1
        line = substr(line, p + length(k))
        if (line !~ /</) next
      }
      if (line ~ /<true\/>/) { print "true"; exit }
      if (line ~ /<false\/>/) { print "false"; exit }
      if (match(line, /<(string|integer|real|date)>[^<]*</)) {
        v = substr(line, RSTART, RLENGTH - 1)
        sub(/^<[a-z]+>/, "", v)
        gsub(/&lt;/, "<", v); gsub(/&gt;/, ">", v); gsub(/&quot;/, "\"", v); gsub(/&amp;/, "\\&", v)
        print v
      }
      exit
    }'
}

# Value of a top-level key in `defaults read` text output.
dval() {
  printf '%s\n' "$1" | awk -v k="    $2 = " 'index($0, k) == 1 {
      v = substr($0, length(k) + 1); sub(/;[ \t]*$/, "", v); gsub(/^"|"$/, "", v); print v; exit }'
}

pref() { defaults read "$1" "$2" 2>/dev/null; }

epoch_iso() {
  [ -n "$1" ] || return 0
  date -u -r "$1" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date -u -d "@$1" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null
}

# "Thu Nov 12 10:23:45 PST 2020" (local time) -> ISO UTC
to_iso() {
  [ -n "$1" ] || return 0
  local e
  e=$(date -j -f "%a %b %d %T %Z %Y" "$1" "+%s" 2>/dev/null)
  if [ -n "$e" ]; then epoch_iso "$e"; return 0; fi
  date -u -d "$1" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null
}

# Latest sign-in of user $1 from the login records, as ISO UTC: now if any session is still
# open (Macs often stay signed in for weeks), else when the newest one started.
# "last" needs no password. Long names can be cut short in its output, so the user column
# is not compared: "last <user>" already lists only that user.
last_login() {
  local l e
  l=$(last -y "$1" 2>/dev/null | awk '
    /^wtmp begins/ || NF < 6 { next }
    /still logged in/ { open = 1; exit }
    first == "" { for (i = 2; i + 4 <= NF; i++)
        if ($i ~ /^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)$/ && $(i + 1) ~ /^[A-Z][a-z][a-z]$/ && $(i + 3) ~ /^[12][0-9][0-9][0-9]$/) {
          first = $i " " $(i + 1) " " $(i + 2) " " $(i + 3) " " $(i + 4); break
        } }
    END { if (open) print "now"; else if (first != "") print first }')
  case "$l" in
    '') return 0 ;;
    now) printf '%s' "$NOW_ISO"; return 0 ;;
  esac
  # Seconds given, or BSD date fills them in from the clock.
  e=$(date -j -f "%a %b %d %Y %H:%M:%S" "$l:00" "+%s" 2>/dev/null)
  [ -n "$e" ] || e=$(date -d "$l:00" "+%s" 2>/dev/null)
  epoch_iso "$e"
}

file_mtime() {
  [ -e "$1" ] || return 0
  local m
  m=$(stat -f %m "$1" 2>/dev/null)
  case "$m" in ''|*[!0-9]*) m=$(stat -c %Y "$1" 2>/dev/null) ;; esac
  printf '%s' "$m"
}

# Run a command with a time limit; output to file. Returns 124 on timeout.
run_limited() {
  local secs="$1" out="$2" n=0 pid
  shift 2
  "$@" > "$out" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$n" -ge "$secs" ]; then
      kill "$pid" 2>/dev/null; sleep 1; kill -9 "$pid" 2>/dev/null
      return 124
    fi
    sleep 1
    n=$((n + 1))
    [ $((n % 10)) -eq 0 ] && printf '.'
  done
  wait "$pid"
}

# For the check-up window (--ui): one line per event on file 3, "@@CHECKUP@@" and a JSON object.
ui_send() { [ "$UI" = "1" ] && printf '@@CHECKUP@@%s\n' "$1" >&3; return 0; }
ui_step() { [ "$UI" = "1" ] || return 0; _esc "$1"; ui_send "{\"t\":\"step\",\"name\":\"$ESC\"}"; }
# die TEXT: say why the check-up could not be saved, and stop.
die() {
  if [ "$UI" = "1" ]; then _esc "$1"; ui_send "{\"t\":\"fatal\",\"message\":\"$ESC\"}"; else echo "  $1"; fi
  exit 1
}

section() { printf '  - %s\n' "$1"; ui_step "$1"; }

# Scratch folder for icon conversion; removed on exit.
# (The check-up window's own runs are given a scratch folder inside the window's, which it removes.)
TMPD=$(mktemp -d "${CHECKUP_SCRATCH:-${TMPDIR:-/tmp}}/checkup.XXXXXX" 2>/dev/null)
trap 'rm -rf "$TMPD" 2>/dev/null' EXIT
trap 'exit 130' INT TERM

# png_uri FILE SIZE MAXLEN: convert an image to a PNG data URI in $PNG_URI (empty on any failure).
PNG_URI=""
png_uri() {
  PNG_URI=""
  [ -n "$TMPD" ] && [ -d "$TMPD" ] && [ -f "$1" ] || return 1
  local sz
  sz=$(wc -c < "$1" 2>/dev/null | tr -d ' ')
  [ -n "$sz" ] && [ "$sz" -le 3145728 ] || return 1
  rm -f "$TMPD/i.png"
  sips -s format png -Z "$2" "$1" --out "$TMPD/i.png" >/dev/null 2>&1 || return 1
  [ -s "$TMPD/i.png" ] || return 1
  local b
  b=$(base64 < "$TMPD/i.png" 2>/dev/null | tr -d '\n\r ')
  [ -n "$b" ] || return 1
  [ ${#b} -lt "$3" ] || return 1
  PNG_URI="data:image/png;base64,$b"
}

# app_signer APP: who signed the app, in $SIGNER (empty when unknown). Display only, no verification.
SIGNER=""
app_signer() {
  SIGNER=""
  command -v codesign >/dev/null 2>&1 || return 0
  local o a
  o=$(codesign -dv --verbose=2 "$1" 2>&1)
  a=$(printf '%s\n' "$o" | sed -n 's/^Authority=//p' | head -n 1)
  case "$a" in
    "Software Signing") SIGNER="Apple" ;;
    "Apple Mac OS Application Signing") SIGNER="App Store" ;;
    "Developer ID Application: "*) a=${a#Developer ID Application: }; a=${a% (*}; SIGNER="Developer ID: $a" ;;
    "Apple Development: "*|"Mac Developer: "*) SIGNER="Developer build" ;;
    "") case "$o" in
          *"not signed at all"*|*"Signature=adhoc"*) SIGNER="unsigned" ;;
        esac ;;
  esac
}

# ------------------------------------------------------------------- setup --

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
KIT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
NOW_ISO=$(date -u "+%Y-%m-%dT%H:%M:%SZ")
NOW_STAMP=$(date "+%Y-%m-%d %H%M")

can_write() { mkdir -p "$1" 2>/dev/null && ( : > "$1/.write-test" ) 2>/dev/null && rm -f "$1/.write-test"; }

# Where check-ups are kept: the Check-Ups folder next to "Check-Up Reports.html" on the stick.
# If the stick can't be written (locked, or NTFS, which Macs can only read), use a copy of
# the kit's report page on the Desktop so everything still works there.
ON_STICK=1
if [ -z "$DATA" ]; then
  DATA="$KIT_DIR/Check-Ups"
  if ! can_write "$DATA"; then
    ON_STICK=0
    FALLBACK="$HOME/Desktop/Check-Up Kit"
    mkdir -p "$FALLBACK/app" 2>/dev/null
    # -f replaces copies a locked stick left read-only, so a newer kit's pages are used.
    cp -f "$KIT_DIR/Check-Up Reports.html" "$FALLBACK/" 2>/dev/null
    cp -f "$KIT_DIR"/app/*.js "$KIT_DIR"/app/*.html "$FALLBACK/app/" 2>/dev/null
    chmod -R u+w "$FALLBACK" 2>/dev/null
    DATA="$FALLBACK/Check-Ups"
  fi
fi
mkdir -p "$DATA" 2>/dev/null
TEMPLATE="$KIT_DIR/app/open-report.html"

# Identify this Mac: serial number, else hardware UUID, else its name.
COMPUTER=$(scutil --get ComputerName 2>/dev/null)
[ -n "$COMPUTER" ] || COMPUTER=$(hostname 2>/dev/null)
HW=$(system_profiler -xml SPHardwareDataType 2>/dev/null)
SERIAL=$(pkey "$HW" serial_number)
PUUID=$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null | awk -F'"' '/"IOPlatformUUID"/ { print $4; exit }')

valid_id() {
  local v first
  v=$(printf '%s' "$1" | tr 'A-Z' 'a-z')
  [ ${#v} -ge 4 ] || return 1
  case "$v" in *notavailable*|*notapplicable*|*serial*|*tobefilled*|*default*|none|0123456789|123456789*|03000200040005000006000700080009) return 1 ;; esac
  first=${v%"${v#?}"}
  [ -n "$(printf '%s' "$v" | tr -d "$first")" ] || return 1
  return 0
}
KEY=$(printf '%s' "$SERIAL" | tr -cd 'A-Za-z0-9-')
if ! valid_id "$KEY"; then
  KEY=$(printf '%s' "$PUUID" | tr -cd 'A-Za-z0-9')
  if valid_id "$KEY"; then KEY=$(printf '%s' "$KEY" | cut -c1-12)
  else KEY=$(printf '%s' "$COMPUTER" | tr -cd 'A-Za-z0-9-' | cut -c1-24); fi
fi
[ -n "$KEY" ] || KEY="unknown-mac"

# Folder name: "<computer name> - <id>"; found again by the id even if the Mac is renamed.
NICE=$(printf '%s' "$COMPUTER" | tr -d '/\\:*?"<>|' | tr -d '\000-\037' | sed -e 's/^[ .]*//' -e 's/[ .]*$//')
[ -n "$NICE" ] || NICE="Mac"
CASE=""
for d in "$DATA"/*" - $KEY"; do [ -d "$d" ] && CASE="$d"; done
[ -n "$CASE" ] || CASE="$DATA/$NICE - $KEY"

latest_visit() {
  local v last=""
  for v in "$CASE"/*/; do [ -f "${v}before.json" ] && last="${v%/}"; done
  printf '%s' "$last"
}

# A copy of the BEFORE file is also kept on this Mac until the AFTER run, in case the
# stick is lost or swapped. Put it back on the stick if it is missing there.
BACKUP="$BACKUP_DIR/$KEY-before.json"
BACKUP_VISIT="$BACKUP_DIR/$KEY-visit.txt"
RESTORED=""
if [ -f "$BACKUP" ] && [ -f "$BACKUP_VISIT" ]; then
  BV=$(head -n 1 "$BACKUP_VISIT")
  if [ -n "$BV" ] && [ ! -f "$CASE/$BV/before.json" ] && mkdir -p "$CASE/$BV" 2>/dev/null && cp "$BACKUP" "$CASE/$BV/before.json" 2>/dev/null; then
    RESTORED="$CASE/$BV"
  fi
fi
# The check-up window's own runs: its first step put the visit back, so this one is told.
[ -n "$RESTORED" ] || RESTORED="${CHECKUP_RESTORED:-}"
VISIT=$(latest_visit)

read_kv() { [ -f "$1" ] && sed -n "s/^$2=//p" "$1" | head -n 1; }
[ -n "$OWNER" ] || OWNER=$(read_kv "$CASE/owner.txt" owner)
[ -n "$NICKNAME" ] || NICKNAME=$(read_kv "$CASE/owner.txt" nickname)

# Files the report page reads: this visit's data, a summary for the list, and the list itself.
js_safe() { LC_ALL=C sed -e "s/$(printf '\342\200\250')/\\\\u2028/g" -e "s/$(printf '\342\200\251')/\\\\u2029/g"; }
json_top() { sed -n "s/.*\"$2\": *\"\\([^\"]*\\)\".*/\\1/p" "$1" 2>/dev/null | head -n 1; }

# scan_ok FILE: true when FILE looks like a complete JSON object (not cut off).
scan_ok() { [ -s "$1" ] && [ "$(LC_ALL=C tr -d ' \t\r\n' < "$1" | head -c 1)" = '{' ] && [ "$(LC_ALL=C tr -d ' \t\r\n' < "$1" | tail -c 1)" = '}' ]; }

# jxa_check: can JavaScript for Automation start here (mac-update/jxa-check.js)? Most of the Mac
# side uses it. Sets JXA to ok, mobiledevice (Apple's part for iPhones and iPads, MobileDevice,
# was made for a newer macOS, and it stops JavaScript for Automation from loading) or broken,
# and JXA_SAID to the first line osascript printed then. JXA stays empty on OS X 10.9 and
# earlier, which do not have it.
JXA=""; JXA_SAID=""; JXA_DONE=""
jxa_ok() { jxa_check; [ "$JXA" = ok ]; }
jxa_bad() { jxa_check; [ "$JXA" = mobiledevice ] || [ "$JXA" = broken ]; }
jxa_check() {
  local v major rest minor out
  [ -n "$JXA_DONE" ] && return 0
  JXA_DONE=1
  command -v osascript >/dev/null 2>&1 || return 0
  [ -f "$SCRIPT_DIR/mac-update/jxa-check.js" ] || return 0
  v=$(sw_vers -productVersion 2>/dev/null)
  major=${v%%.*}; rest=${v#*.}; minor=${rest%%.*}
  case "$major" in ''|*[!0-9]*) return 0 ;; esac
  if [ "$major" = "10" ]; then
    case "$minor" in ''|*[!0-9]*) return 0 ;; esac
    [ "$minor" -ge 10 ] || return 0
  fi
  out=$(osascript -l JavaScript "$SCRIPT_DIR/mac-update/jxa-check.js" 2>/dev/null < /dev/null)
  if [ "$out" = ok ]; then JXA=ok; return 0; fi
  out=$(osascript -l JavaScript "$SCRIPT_DIR/mac-update/jxa-check.js" 2>&1 < /dev/null)
  case "$out" in
    *MobileDevice*) JXA=mobiledevice ;;
    *) JXA=broken ;;
  esac
  JXA_SAID=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | head -n 1 | cut -c1-200)
  return 0
}

# What a damaged JavaScript for Automation means here, in plain words (nothing when it works).
jxa_words() {
  jxa_check
  case "$JXA" in
    mobiledevice) echo "This Mac's part for iPhones and iPads (MobileDevice) was made for a newer macOS, and it stops a part of macOS that this kit uses from starting. Because of it, the check-up cannot read browser extensions or look for program updates, and the update step cannot run. BEFORE and AFTER still work, and the report says how to fix it." ;;
    broken) echo "A part of macOS that this kit uses (JavaScript for Automation) does not start on this Mac. Because of it, the check-up cannot read browser extensions or look for program updates, and the update step cannot run. BEFORE and AFTER still work." ;;
  esac
}

# The visit's update log (update.json) for the report page: checked and written on one line
# by the update step's helper, or null when there is none or it cannot be read. The file
# comes from a USB stick, so it is never copied into the page's script as it is.
update_log() {
  local u="$1/update.json" t
  if [ -f "$u" ] && command -v osascript >/dev/null 2>&1 && ! jxa_bad; then
    t=$(osascript -l JavaScript "$SCRIPT_DIR/mac-update/helper.js" log "$u" 2>/dev/null < /dev/null)
    case "$t" in "{"*"}") printf '%s' "$t"; return ;; esac
  fi
  printf 'null'
}

# write_case_js VISIT: the visit's checkup-data.js (its scans and its update log) and its
# "Open report.html". Sets SCANS to the number of scans.
write_case_js() {
  local v="$1" id rc="" rcn=0 rl="" rf ra rb
  id="${v#"$DATA"/}"
  # Earlier AFTER scans of this visit (kept as "after (replaced ...).json"), oldest first.
  for rf in "$v/after (replaced"*.json; do
    [ -f "$rf" ] || continue
    ra=$(json_top "$rf" collectedAt); [ -n "$ra" ] || ra=0
    rl="$rl$ra$TAB$rf$NL"
  done
  rl=$(printf '%s' "$rl" | sort)
  while IFS="$TAB" read -r ra rb; do
    [ -n "$rb" ] && scan_ok "$rb" || continue
    rc="${rc:+$rc,}$(cat "$rb")"; rcn=$((rcn + 1))
  done <<EOF
$rl
EOF
  SCANS=$rcn
  scan_ok "$v/before.json" && SCANS=$((SCANS + 1))
  scan_ok "$v/after.json" && SCANS=$((SCANS + 1))
  _esc "$id"
  {
    printf 'window.CHECKUP_CASE = {"id":"%s","before":' "$ESC"
    if scan_ok "$v/before.json"; then cat "$v/before.json"; else printf 'null'; fi
    printf ',"after":'
    if scan_ok "$v/after.json"; then cat "$v/after.json"; else printf 'null'; fi
    printf ',"rechecks":[%s],"updates":' "$rc"
    update_log "$v"
    printf '};\n'
  } | js_safe > "$v/checkup-data.js" || return 1
  # The page that opens this report; it does not decide whether the data was saved.
  if [ -f "$TEMPLATE" ]; then cp -f "$TEMPLATE" "$v/Open report.html" 2>/dev/null && chmod u+w "$v/Open report.html" 2>/dev/null; fi
  return 0
}

# (--list-only prints only the update step's JSON.)
case "$PHASE $UPDATE_ARGS" in
  "update "*--list-only*) ;;
  *)
    echo ""
    echo "  Computer Check-Up Kit - Mac check-up"
    echo "  BEFORE and AFTER only read information. UPDATE changes only what you choose."
    echo ""
    ;;
esac

# ------------------------------------------------------- the check-up window --
# Start Check-Up (no phase given): a window offers BEFORE, UPDATE and AFTER. The window
# (mac-update/window.js in "start" mode, showing start.html) and this script talk through files
# in a state folder: the window writes ready, plan.txt (a step was chosen), open (open the
# report) and stop; this script reads and removes them, runs each step, and appends one JSON
# line per event to progress.jsonl, which the window passes to the page. BEFORE and AFTER run
# this same script again with --ui; UPDATE runs update-mac.sh. If the window cannot open, the
# dialogs (--gui, the Start Check-Up app) or the typed menu below are used instead. When the
# window is closed this script exits with 64. The window is start-window.applescript, made into
# its own app on this Mac (mac-update/window-app.sh); if that cannot open, it runs through
# osascript (window.js, or start-window.applescript where JavaScript for Automation cannot start).
SW_DIR="$SCRIPT_DIR/mac-update"
# shellcheck source=mac-update/window-app.sh
[ -f "$SW_DIR/window-app.sh" ] && . "$SW_DIR/window-app.sh"
SW=""; SW_PID=""; SW_CHILD=""; SW_KIND=""; SW_N=0; SW_STOPPED=0; SW_SEEN=0; SW_DONE=0; SW_FATAL=0; SW_SAVING=0

# The processes a process started (pgrep, on OS X 10.8 and later; else ps), as update-mac.sh does.
child_pids() {
  if command -v pgrep >/dev/null 2>&1; then pgrep -P "$1" 2>/dev/null
  else ps -A -o pid= -o ppid= 2>/dev/null | awk -v p="$1" '$2 == p { print $1 }'; fi
}
tree_pids() {
  local k
  case "$1" in ''|*[!0-9]*|0|1) return ;; esac
  for k in $(child_pids "$1"); do [ "$k" != "$1" ] && tree_pids "$k"; done
  echo "$1"
}
# Stops processes and everything they started; what is left after a second is killed.
stop_tree() {
  local p pids=""
  for p in "$@"; do pids="$pids $(tree_pids "$p")"; done
  for p in $pids; do kill -TERM "$p" 2>/dev/null; done
  for p in $pids; do if kill -0 "$p" 2>/dev/null; then sleep 1; break; fi; done
  for p in $pids; do pids="$pids $(tree_pids "$p")"; done
  for p in $pids; do kill -KILL "$p" 2>/dev/null; done
}

sw_possible() {
  local v major rest minor
  [ -z "${CHECKUP_NO_WINDOW:-}" ] || return 1
  command -v osascript >/dev/null 2>&1 || return 1
  [ -f "$SW_DIR/window.js" ] && [ -f "$SW_DIR/start.html" ] || return 1
  v=$(sw_vers -productVersion 2>/dev/null)
  major=${v%%.*}; rest=${v#*.}; minor=${rest%%.*}
  case "$major" in ''|*[!0-9]*) return 1 ;; esac
  if [ "$major" = "10" ]; then
    case "$minor" in ''|*[!0-9]*) return 1 ;; esac
    [ "$minor" -ge 10 ] || return 1
  fi
  return 0
}

sp() { printf '%s\n' "$1" >> "$SW/progress.jsonl"; }

# update_run VISIT: how the latest run of the update step went, as {"state":"done|problems|stopped",
# "bad":N,"at":"..."}, or nothing when it cannot be read.
update_run() {
  local t
  [ -f "$1/update.json" ] && command -v osascript >/dev/null 2>&1 && ! jxa_bad || return 0
  t=$(osascript -l JavaScript "$SCRIPT_DIR/mac-update/helper.js" state "$1/update.json" 2>/dev/null < /dev/null)
  case "$t" in "{"*"}") printf '%s' "$t" ;; esac
}
# Whether the update step is done: it ran, and its latest run had no problem and was not stopped.
update_done() {
  [ -f "$1/update.json" ] || return 1
  case "$(update_run "$1")" in *'"state":"problems"'*|*'"state":"stopped"'*) return 1 ;; esac
  return 0
}

# The latest visit as JSON: its folder name, and when the update step and AFTER were done.
sw_visit_json() {
  local v u a r
  v=$(latest_visit)
  if [ -z "$v" ]; then printf 'null'; return; fi
  u=""; a=""; r=""
  if [ -f "$v/update.json" ]; then u=$(file_mtime "$v/update.json"); r=$(update_run "$v"); fi
  [ -f "$v/after.json" ] && a=$(file_mtime "$v/after.json")
  _esc "${v##*/}"
  printf '{"name":"%s","update":%s,"updateRun":%s,"after":%s}' "$ESC" "${u:-null}" "${r:-null}" "${a:-null}"
}
# What the page shows about this Mac (without the braces).
sw_state_fields() {
  local o n r=false
  o=$(read_kv "$CASE/owner.txt" owner); n=$(read_kv "$CASE/owner.txt" nickname)
  [ -f "$CASE/owner.txt" ] || { o=$OWNER; n=$NICKNAME; }
  [ -n "$RESTORED" ] && r=true
  _esc "$COMPUTER"; printf '"computer":"%s",' "$ESC"
  _esc "$n"; printf '"nickname":"%s",' "$ESC"
  _esc "$o"; printf '"owner":"%s",' "$ESC"
  printf '"restored":%s,"visit":%s' "$r" "$(sw_visit_json)"
}

# sw_gone: the window has closed (or was never up).
sw_gone() { [ -z "$SW_PID" ] || ! kill -0 "$SW_PID" 2>/dev/null; }

sw_cleanup() {
  local n=0
  # An update under way finishes the program it is on and saves what it did.
  if [ -n "$SW_CHILD" ] && kill -0 "$SW_CHILD" 2>/dev/null; then
    if [ "$SW_KIND" = "update" ]; then
      kill -TERM "$SW_CHILD" 2>/dev/null
      while kill -0 "$SW_CHILD" 2>/dev/null && [ "$n" -lt 150 ]; do sleep 0.4; n=$((n + 1)); done
    fi
    stop_tree "$SW_CHILD"
  fi
  [ -n "$SW" ] && [ -n "$SW_PID" ] && type window_close >/dev/null 2>&1 && window_close "$SW" "$SW_PID"
  [ -n "$SW_PID" ] && stop_tree "$SW_PID"
  rm -rf "$TMPD" 2>/dev/null
}

# sw_pump: pass the new protocol lines of the running step on to the window.
sw_pump() {
  local total line j
  total=$(wc -l < "$SW/child.out" 2>/dev/null | tr -d ' ')
  case "$total" in ''|*[!0-9]*) return ;; esac
  while [ "$SW_SEEN" -lt "$total" ]; do
    SW_SEEN=$((SW_SEEN + 1))
    line=$(sed -n "${SW_SEEN}p" "$SW/child.out" 2>/dev/null)
    case "$line" in
      "@@CHECKUP@@{"*"}")
        j=${line#@@CHECKUP@@}
        sp "$j"
        case "$j" in
          '{"t":"done"'*) SW_DONE=1 ;;
          '{"t":"fatal"'*) SW_FATAL=1 ;;
          '{"t":"step","name":"Saving"'*) SW_SAVING=1 ;;
        esac ;;
    esac
  done
}

# sw_scan PHASE OWNER NICKNAME NOTES: BEFORE or AFTER, run by this script again.
sw_scan() {
  local phase="$1" before d said args
  printf '%s\n%s\n%s' "$2" "$3" "$4" > "$SW/answers.txt"
  args=("$SCRIPT_DIR/assess-mac.sh" "$phase" --ui --no-open --answers-file "$SW/answers.txt")
  [ -n "$DATA_ARG" ] && args=("${args[@]}" --data "$DATA_ARG")
  [ "$QUICK" = "1" ] && args=("${args[@]}" --quick)
  before=$(ls -1 "$CASE" 2>/dev/null)
  : > "$SW/child.out"
  SW_SEEN=0; SW_DONE=0; SW_FATAL=0; SW_SAVING=0; SW_STOPPED=0
  SW_KIND=scan
  mkdir -p "$SW/scan"
  CHECKUP_SCRATCH="$SW/scan" CHECKUP_RESTORED="$RESTORED" bash "${args[@]}" < /dev/null > "$SW/child.out" 2> "$SW/child.err" &
  SW_CHILD=$!
  while :; do
    sw_pump
    if [ -f "$SW/stop" ]; then
      rm -f "$SW/stop"
      # Not once the check-up is being saved: it is nearly done, and a half-saved one is worse.
      if [ "$SW_SAVING" = "0" ] && kill -0 "$SW_CHILD" 2>/dev/null; then
        stop_tree "$SW_CHILD"
        SW_STOPPED=1
        break
      fi
    fi
    kill -0 "$SW_CHILD" 2>/dev/null || break
    if sw_gone; then stop_tree "$SW_CHILD"; break; fi
    sleep 0.2
  done
  { wait "$SW_CHILD"; } 2>/dev/null
  SW_CHILD=""; SW_KIND=""
  if [ "$SW_STOPPED" = "1" ]; then
    # Nothing is kept of a stopped check-up: not even an empty visit folder or scratch files.
    rm -rf "$SW/scan" 2>/dev/null
    for d in "$CASE"/*/; do
      d=${d%/}
      [ -d "$d" ] || continue
      printf '%s\n' "$before" | grep -qxF "${d##*/}" || rm -rf "$d" 2>/dev/null
    done
  else
    sw_pump
    if [ "$SW_DONE" = "0" ] && [ "$SW_FATAL" = "0" ]; then
      said=$(tail -n 1 "$SW/child.err" 2>/dev/null)
      if [ -n "$said" ]; then _esc "It said: $said"; sp "{\"t\":\"warn\",\"message\":\"$ESC\"}"; fi
    fi
  fi
}

# sw_update NICKNAME: the update window (update-mac.sh opens it) while this window waits.
sw_update() {
  local v label="$1" urc opened=0 started=0 msg=""
  v=$(latest_visit)
  [ -n "$label" ] || label="$COMPUTER"
  if [ -z "$v" ]; then
    sp '{"t":"update-end","started":false,"message":"The update step uses what the BEFORE check-up found, and this Mac has none yet. Do the BEFORE check-up first."}'
    return
  fi
  : > "$SW/update.status"
  SW_KIND=update
  bash "$SCRIPT_DIR/update-mac.sh" --visit "$v" --nickname "$label" --status-file "$SW/update.status" < /dev/null > "$SW/update.out" 2>&1 &
  SW_CHILD=$!
  while :; do
    if [ "$opened" = "0" ] && grep -q '^open$' "$SW/update.status" 2>/dev/null; then opened=1; sp '{"t":"update-open"}'; fi
    grep -q '^started$' "$SW/update.status" 2>/dev/null && started=1
    kill -0 "$SW_CHILD" 2>/dev/null || break
    # This window was closed: let the update save what it did, and stop.
    if sw_gone; then kill -TERM "$SW_CHILD" 2>/dev/null; break; fi
    sleep 0.2
  done
  { wait "$SW_CHILD"; } 2>/dev/null
  urc=$?
  SW_CHILD=""; SW_KIND=""
  grep -q '^started$' "$SW/update.status" 2>/dev/null && started=1
  if [ "$started" = "1" ]; then
    write_case_js "$v" || echo "  Could not add the update log to the report."
  fi
  if [ "$urc" != "0" ] || { [ "$opened" = "0" ] && [ "$started" = "0" ]; }; then
    # What it said last, in its own words.
    msg=$(grep -v '^[[:space:]]*$' "$SW/update.out" 2>/dev/null | tail -n 2 | sed 's/^[[:space:]]*//' | tr '\n' ' ' | sed -e 's/ *$//')
    [ "$urc" = "0" ] && msg=""
    [ -n "$msg" ] || { [ "$urc" != "0" ] && msg="The update step stopped unexpectedly."; }
  fi
  _esc "$msg"
  sp "{\"t\":\"update-end\",\"started\":$([ "$started" = "1" ] && echo true || echo false),\"message\":\"$ESC\"}"
}

sw_open_report() {
  local v
  v=$(latest_visit)
  if [ -n "$v" ] && [ -f "$v/Open report.html" ] && open "$v/Open report.html" 2>/dev/null; then return; fi
  _esc "Open this file to see it: $v/Open report.html"
  sp "{\"t\":\"notice\",\"title\":\"The report could not be opened\",\"message\":\"$ESC\"}"
}

# sw_run_plan: the step chosen in the window.
sw_run_plan() {
  local f phase owner nick notes line
  SW_N=$((SW_N + 1))
  f="$SW/plan.$SW_N.txt"
  mv "$SW/plan.txt" "$f" 2>/dev/null || { rm -f "$SW/plan.txt"; return; }
  notes=""
  {
    IFS= read -r phase
    IFS= read -r owner
    IFS= read -r nick
    while IFS= read -r line; do [ -n "$line" ] && notes="$notes$line$NL"; done
  } < "$f"
  SW_STOPPED=0
  case "$phase" in
    pre|post) sw_scan "$phase" "$owner" "$nick" "$notes" ;;
    update) sw_update "$nick" ;;
    *) ;;
  esac
  VISIT=$(latest_visit)
  sp "{\"t\":\"state\",$(sw_state_fields)}"
  if [ "$SW_STOPPED" = "1" ]; then sp '{"t":"end","stopped":true}'; else sp '{"t":"end"}'; fi
}

# Returns only when the window cannot be used (the typed menu follows); else exits 64.
# sw_launch HOW: opens the window one way: "app" (its own app, "Computer Check-Up", made on this
# Mac; the page is copied next to it, so it reads nothing from the stick) or "osascript"
# (window.js, or start-window.applescript where JavaScript for Automation cannot start). True
# once the page says it is ready.
sw_launch() {
  local n=0
  rm -f "$SW/ready"
  SW_PID=""
  if [ "$1" = "app" ]; then
    type window_app >/dev/null 2>&1 || return 1
    cp "$SW_DIR/start.html" "$SW/start.html" 2>/dev/null || return 1
    window_app AppleScript "$SW_DIR/start-window.applescript" "$SW/app" "Computer Check-Up" "$SW" "$SW/start.html" "$SW/start.json" "$SW" - choose "$$" || return 1
    SW_PID=$WIN_OPEN
  elif jxa_ok; then
    osascript -l JavaScript "$SW_DIR/window.js" "$SW_DIR/start.html" "$SW/start.json" "$SW" - choose start < /dev/null > "$SW/window.log" 2>&1 &
    SW_PID=$!
  else
    osascript -l AppleScript "$SW_DIR/start-window.applescript" "$SW_DIR/start.html" "$SW/start.json" "$SW" - choose < /dev/null > "$SW/window.log" 2>&1 &
    SW_PID=$!
  fi
  while [ ! -f "$SW/ready" ]; do
    n=$((n + 1))
    if ! kill -0 "$SW_PID" 2>/dev/null || [ "$n" -gt 150 ]; then
      type window_close >/dev/null 2>&1 && window_close "$SW" "$SW_PID"
      stop_tree "$SW_PID"
      SW_PID=""
      return 1
    fi
    sleep 0.2
  done
  return 0
}

start_window_mode() {
  local said
  sw_possible || return 1
  SW="$TMPD/start"
  mkdir -p "$SW" 2>/dev/null || return 1
  : > "$SW/progress.jsonl"
  printf '{%s}\n' "$(sw_state_fields)" > "$SW/start.json"
  if ! sw_launch app && ! sw_launch osascript; then
    if [ "$GUI" = "1" ]; then
      echo "  The check-up window could not open, so the steps are asked in dialogs instead."
    else
      echo "  The check-up window could not open, so the steps are asked here instead."
      jxa_words | sed 's/^/  /'
    fi
    said=$(cat "$SW/app/osacompile.log" "$SW/app/open.log" "$SW/window.log" 2>/dev/null | grep -v '^[[:space:]]*$' | grep -v 'replacing existing signature' | tail -n 1 | cut -c1-160)
    [ -n "$said" ] && echo "  (What macOS said: $said)"
    echo ""
    return 1
  fi
  trap 'sw_cleanup' EXIT
  trap 'exit 129' HUP
  # Said once in the window too: what this Mac cannot do because of it.
  if jxa_bad; then
    _esc "$(jxa_words)"
    sp "{\"t\":\"notice\",\"title\":\"A part of macOS is not working\",\"message\":\"$ESC\"}"
  fi
  echo "  The check-up window is open. Use it to choose what to do."
  [ "$GUI" = "1" ] || echo "  This Terminal window can stay out of the way; it closes the check-up when you close the window."
  # Out of the way: Terminal understands this itself, so nothing asks for permission.
  [ -t 1 ] && printf '\033[2t'
  while ! sw_gone; do
    if [ -f "$SW/open" ]; then rm -f "$SW/open"; sw_open_report; fi
    if [ -f "$SW/netcheck" ]; then
      rm -f "$SW/netcheck"
      if net_ok; then sp '{"t":"net","ok":true}'; else sp '{"t":"net","ok":false}'; fi
    fi
    if [ -f "$SW/plan.txt" ]; then sw_run_plan; fi
    sleep 0.2
  done
  wait "$SW_PID" 2>/dev/null
  SW_PID=""
  exit 64
}
if [ -z "$PHASE" ] && [ "$START" = "1" ]; then start_window_mode; fi

# ------------------------------------------------ dialogs instead of the window --
# The Start Check-Up app (--gui) has no Terminal. If the check-up window cannot open (OS X 10.9,
# or something on this Mac stops it), the same steps are offered in ordinary Mac dialogs
# (AppleScript's own, which every macOS has), and each step runs as it does for the window.
GD_ICON="$SCRIPT_DIR/../Start Check-Up (Mac).app/Contents/Resources/AppIcon.icns"
# gd_q TEXT: TEXT as an AppleScript string (quoted; backslashes, quotes and line ends made safe).
gd_q() { printf '"%s"' "$(printf '%s' "$1" | tr '\r\n' '  ' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"; }
gd_icon() { if [ -f "$GD_ICON" ]; then printf 'with icon (POSIX file %s as alias)' "$(gd_q "$GD_ICON")"; else printf 'with icon note'; fi; }
# gd_run LINE...: runs AppleScript lines and prints the answer; false for Cancel.
gd_run() {
  local a=() l
  for l in "$@"; do a[${#a[@]}]=-e; a[${#a[@]}]="$l"; done
  osascript "${a[@]}" 2>/dev/null < /dev/null
}
# gd_text HEADING [TEXT]: a dialog's words, the heading on its own line.
gd_text() { if [ -n "$2" ]; then printf '%s & return & return & %s' "$(gd_q "$1")" "$(gd_q "$2")"; else gd_q "$1"; fi; }
# gd_say HEADING TEXT [BUTTONS DEFAULT]: a message; prints the button pressed.
gd_say() {
  local buttons="${3:-\"OK\"}" def="${4:-OK}"
  gd_run 'activate' "button returned of (display dialog $(gd_text "$1" "$2") with title \"Computer Check-Up\" buttons {$buttons} default button $(gd_q "$def") $(gd_icon))"
}
# gd_ask QUESTION DEFAULT: a typed answer; false for Cancel.
gd_ask() {
  gd_run 'activate' "text returned of (display dialog $(gd_q "$1") default answer $(gd_q "$2") with title \"Computer Check-Up\" buttons {\"Cancel\", \"Continue\"} default button \"Continue\" cancel button \"Cancel\" $(gd_icon))"
}
# gd_last FILE: the last two lines a step said, joined, for a message.
gd_last() { grep -v '^[[:space:]]*$' "$1" 2>/dev/null | tail -n 2 | sed 's/^[[:space:]]*//' | tr '\n' ' ' | sed -e 's/ *$//'; }

# gd_net KIND: without internet, says so until it is back; false to give up (UPDATE: Cancel).
# For BEFORE and AFTER (KIND "scan") the check-up may go on without it.
gd_net() {
  local b
  while ! net_ok; do
    if [ "$1" = "update" ]; then
      b=$(gd_say "$NET_TITLE" "$NET_UPDATE_TEXT" '"Cancel", "Check again"' "Check again")
    else
      b=$(gd_say "$NET_TITLE" "$NET_SCAN_TEXT" '"Continue without internet", "Check again"' "Check again")
      [ "$b" = "Continue without internet" ] && return 0
    fi
    [ "$b" = "Check again" ] || return 1
  done
  return 0
}

# gd_scan PHASE NOTES: BEFORE or AFTER, run by this script again, with a message and Stop while
# it runs, then what came of it.
gd_scan() {
  local phase="$1" what="BEFORE check-up" child dpid stopped=0 before d b msg args
  [ "$phase" = "post" ] && what="AFTER check-up"
  printf '%s\n%s\n%s\n' "$OWNER" "$NICKNAME" "$2" > "$TMPD/gd-answers.txt"
  args=("$SCRIPT_DIR/assess-mac.sh" "$phase" --ui --no-open --answers-file "$TMPD/gd-answers.txt")
  [ -n "$DATA_ARG" ] && args=("${args[@]}" --data "$DATA_ARG")
  [ "$QUICK" = "1" ] && args=("${args[@]}" --quick)
  before=$(ls -1 "$CASE" 2>/dev/null)
  rm -rf "$TMPD/gd-scan"; mkdir -p "$TMPD/gd-scan"
  CHECKUP_SCRATCH="$TMPD/gd-scan" CHECKUP_RESTORED="$RESTORED" bash "${args[@]}" < /dev/null > "$TMPD/gd-scan.out" 2> "$TMPD/gd-scan.err" &
  child=$!
  : > "$TMPD/gd-stop.txt"
  gd_run 'activate' "button returned of (display dialog $(gd_text "Checking this Mac ($what)" "This takes from a few seconds to about 6 minutes. This message closes by itself when the check-up is done.") with title \"Computer Check-Up\" buttons {\"Stop\"} default button \"Stop\" $(gd_icon))" > "$TMPD/gd-stop.txt" &
  dpid=$!
  while kill -0 "$child" 2>/dev/null; do
    # Stop was pressed, but not once it is being saved: it is nearly done, and a half-saved
    # check-up is worse. (If the message could not show, the check-up just runs.)
    if [ -n "$dpid" ] && ! kill -0 "$dpid" 2>/dev/null; then
      { wait "$dpid"; } 2>/dev/null
      dpid=""
      if grep -qx 'Stop' "$TMPD/gd-stop.txt" 2>/dev/null && ! grep -q '"t":"step","name":"Saving"' "$TMPD/gd-scan.out" 2>/dev/null; then
        stop_tree "$child"; stopped=1; break
      fi
    fi
    sleep 0.3
  done
  { wait "$child"; } 2>/dev/null
  [ -n "$dpid" ] && stop_tree "$dpid"
  if [ "$stopped" = "1" ]; then
    # Nothing is kept of a stopped check-up, as in the window.
    for d in "$CASE"/*/; do
      d=${d%/}
      [ -d "$d" ] || continue
      printf '%s\n' "$before" | grep -qxF "${d##*/}" || rm -rf "$d" 2>/dev/null
    done
    gd_say "The check-up was stopped" "Nothing was saved." > /dev/null
    return
  fi
  if grep -q '^@@CHECKUP@@{"t":"done"' "$TMPD/gd-scan.out" 2>/dev/null; then
    VISIT=$(latest_visit)
    b=$(gd_say "$what saved" "It is saved on the USB stick. The full details are in the report." '"Close", "Open the report"' "Open the report")
    [ "$b" = "Open the report" ] && [ -n "$VISIT" ] && open "$VISIT/Open report.html" 2>/dev/null
    return
  fi
  msg=$(sed -n 's/^@@CHECKUP@@{"t":"fatal","message":"\(.*\)".*/\1/p' "$TMPD/gd-scan.out" 2>/dev/null | tail -n 1 | sed -e 's/\\"/"/g' -e 's/\\\\/\\/g')
  [ -n "$msg" ] || msg="Try again. If it keeps happening, restart the Mac first."
  gd_say "The check-up could not finish" "$msg" > /dev/null
}

# gd_update: the update step (its own window), then what came of it.
gd_update() {
  local label="$NICKNAME" urc msg started=0
  [ -n "$label" ] || label="$COMPUTER"
  : > "$TMPD/gd-update.status"
  bash "$SCRIPT_DIR/update-mac.sh" --visit "$VISIT" --nickname "$label" --status-file "$TMPD/gd-update.status" < /dev/null > "$TMPD/gd-update.out" 2>&1
  urc=$?
  grep -q '^started$' "$TMPD/gd-update.status" 2>/dev/null && started=1
  [ "$started" = "1" ] && { write_case_js "$VISIT" || echo "  Could not add the update log to the report."; }
  [ "$urc" = "0" ] && return
  msg=$(gd_last "$TMPD/gd-update.out")
  [ -n "$msg" ] || msg="The update step stopped unexpectedly."
  if [ "$started" = "1" ]; then gd_say "The update step could not finish" "$msg" > /dev/null
  else gd_say "The update step could not start" "$msg" > /dev/null; fi
}

gui_dialogs() {
  local prompt item choice vn vt notes
  if jxa_bad; then gd_say "A part of macOS is not working" "$(jxa_words)" > /dev/null; fi
  while :; do
    VISIT=$(latest_visit)
    if [ -n "$VISIT" ]; then
      vn=${VISIT##*/}; vt=${vn#* }; vt=${vt%% *}
      prompt="This Mac's BEFORE check-up is from ${vn%% *} at ${vt%??}:${vt#??}. What would you like to do?"
      item="Update and clean up"
      { update_done "$VISIT" || [ -f "$VISIT/after.json" ]; } && item="AFTER check-up"
    else
      prompt="There is no check-up of this Mac on this stick yet. Start with BEFORE, before you change anything."
      item="BEFORE check-up"
    fi
    choice=$(gd_run 'activate' "choose from list {\"BEFORE check-up\", \"Update and clean up\", \"AFTER check-up\"} with title \"Computer Check-Up\" with prompt $(gd_q "$prompt") default items {$(gd_q "$item")} OK button name \"Continue\" cancel button name \"Close\"")
    case "$choice" in
      "BEFORE check-up"|"AFTER check-up")
        if [ "$choice" = "AFTER check-up" ] && [ -z "$VISIT" ]; then
          gd_say "Do the BEFORE check-up first" "AFTER compares this Mac with its BEFORE check-up, and there is none yet." > /dev/null
          continue
        fi
        gd_net scan || continue
        OWNER=$(gd_ask "Owner's name (optional, for the report; kept on the stick for next time):" "$OWNER") || continue
        NICKNAME=$(gd_ask "A nickname for this Mac (optional), for example Pat's laptop:" "$NICKNAME") || continue
        notes=""
        if [ "$choice" = "AFTER check-up" ]; then notes=$(gd_ask "Other work you did (optional), for the report:" "") || continue; fi
        if [ "$choice" = "BEFORE check-up" ]; then gd_scan pre "$notes"; else gd_scan post "$notes"; fi ;;
      "Update and clean up")
        if [ -z "$VISIT" ]; then
          gd_say "Do the BEFORE check-up first" "The update step uses what the BEFORE check-up found, and this Mac has none yet." > /dev/null
        else
          gd_net update && gd_update
        fi ;;
      *) exit 0 ;;
    esac
  done
}
if [ -z "$PHASE" ] && [ "$GUI" = "1" ]; then gui_dialogs; fi

if [ -z "$PHASE" ]; then
  def=1
  if [ -n "$VISIT" ]; then
    vn=${VISIT##*/}; vt=${vn#* }; vt=${vt%% *}
    echo "  Found this Mac's BEFORE check-up from ${vn%% *} at ${vt%??}:${vt#??}."
    [ -n "$RESTORED" ] && echo "  (It was missing from the stick, so it was restored from the copy kept on this Mac.)"
    def=2
    if update_done "$VISIT"; then
      echo "  The update step has run on this visit."
      def=3
    elif [ -f "$VISIT/update.json" ]; then
      echo "  The update step did not finish everything."
    elif [ -f "$VISIT/after.json" ]; then
      def=3
    fi
  else
    echo "  This Mac has no earlier check-up on this stick."
  fi
  echo ""
  echo "  1 = BEFORE  (you have not worked on this Mac yet; starts a new check-up)"
  echo "  2 = UPDATE  (update and clean up: pick the programs to update or remove, plus macOS updates)"
  echo "  3 = AFTER   (you have finished your work; run it again after more work, earlier scans are kept and compared)"
  printf '  Which is this? [default %s]: ' "$def"
  ans=""
  read -r ans
  [ -n "$ans" ] || ans=$def
  case "$ans" in
    2) PHASE=update ;;
    3) PHASE=post ;;
    *) PHASE=pre ;;
  esac
fi

# UPDATE: the update window does the work; then the visit's report data picks up its log.
if [ "$PHASE" = "update" ]; then
  if [ -z "$VISIT" ]; then
    echo ""
    echo "  The update step uses what the BEFORE check-up found, and this Mac has none yet."
    if [ "$INTERACTIVE" != "1" ]; then
      echo "  Run the BEFORE check-up first (1)."
      echo ""
      exit 1
    fi
    ans=""; printf '  Run the BEFORE check-up now? [Y/n]: '; read -r ans
    case "$ans" in n|N|no|No|NO)
      echo "  Nothing was changed. Run Start Check-Up again and choose 1 = BEFORE first."
      echo ""; exit 1 ;; esac
    PHASE=pre
  else
    label="$NICKNAME"
    [ -n "$label" ] || label="$COMPUTER"
    if [ -n "$UPDATE_PLAN" ]; then
      # shellcheck disable=SC2086
      bash "$SCRIPT_DIR/update-mac.sh" --visit "$VISIT" --nickname "$label" $UPDATE_ARGS --plan-file "$UPDATE_PLAN"
    else
      # shellcheck disable=SC2086
      bash "$SCRIPT_DIR/update-mac.sh" --visit "$VISIT" --nickname "$label" $UPDATE_ARGS
    fi
    urc=$?
    case "$UPDATE_ARGS" in
      *--dry-run*|*--list-only*) ;;
      *) write_case_js "$VISIT" || echo "  Could not add the update log to the report." ;;
    esac
    case "$UPDATE_ARGS" in *--list-only*) exit "$urc" ;; esac
    echo ""
    echo "  Next: when your work is done, run Start Check-Up again and choose 3 = AFTER."
    echo ""
    exit "$urc"
  fi
fi

if [ "$INTERACTIVE" = "1" ]; then
  echo ""
  echo "  Press Return to keep what is in [brackets], or to leave it blank."
  ans=""; printf "  Owner's name [%s]: " "$OWNER"; read -r ans; [ -n "$ans" ] && OWNER=$ans
  ans=""; printf "  Nickname for this Mac, e.g. Pat's laptop [%s]: " "$NICKNAME"; read -r ans; [ -n "$ans" ] && NICKNAME=$ans
  if [ "$PHASE" = "post" ]; then
    echo "  Updates, removed programs and changed settings are found automatically by"
    echo "  comparing with the BEFORE check-up, and the report says what is still left to do."
    echo "  Optional: add work a scan can't see, e.g. \"Cleaned the fans\" or \"Showed Pat how"
    echo "  to spot scam calls\". One item per line; press Return on an empty line to finish."
    while :; do
      line=""; printf '    - '
      IFS= read -r line || break
      [ -n "$line" ] || break
      NOTES="$NOTES$line
"
    done
  fi
fi
# From the check-up window: the owner, the nickname, then one note per line (AFTER only).
if [ -n "$ANSWERS_FILE" ] && [ -f "$ANSWERS_FILE" ]; then
  {
    IFS= read -r OWNER
    IFS= read -r NICKNAME
    while IFS= read -r line; do
      [ -n "$line" ] && [ "$PHASE" = "post" ] && NOTES="$NOTES$line
"
    done
  } < "$ANSWERS_FILE"
fi
OWNER=$(printf '%s' "$OWNER" | tr -d '\r\n')
NICKNAME=$(printf '%s' "$NICKNAME" | tr -d '\r\n')

echo ""
echo "  Collecting ($(printf '%s' "$PHASE" | sed 's/pre/BEFORE/;s/post/AFTER/') check-up)..."
if [ "$UI" = "1" ]; then
  # The steps are the section lines below, plus the update question and the saving.
  ui_send "{\"t\":\"start\",\"phase\":\"$PHASE\",\"total\":$(( $(grep -c '^section "' "$0") + 2 ))}"
fi

OS_VER=$(sw_vers -productVersion 2>/dev/null)
OS_MAJOR=${OS_VER%%.*}
OS_REST=${OS_VER#*.}
OS_MINOR=${OS_REST%%.*}
case "$OS_MINOR" in ''|*[!0-9]*) OS_MINOR=0 ;; esac
PRE_CATALINA=0
if [ "$OS_MAJOR" = "10" ] && [ "$OS_MINOR" -lt 15 ]; then PRE_CATALINA=1; fi

jo ""
js schema "checkup/1"
jo collector; js name "assess-mac.sh"; js version "$CHECKUP_VERSION"; jc
js phase "$PHASE"
js platform "macos"
js collectedAt "$NOW_ISO"
if [ "$(id -u)" = "0" ]; then jb elevated true; else jb elevated false; fi

# ---------------------------------------------------------------- hardware --

section "Computer"
[ -n "$HW" ] || adderr "Computer: system_profiler gave no hardware details"
MODEL_ID=$(pkey "$HW" machine_model)
[ -n "$MODEL_ID" ] || MODEL_ID=$(sysctl -n hw.model 2>/dev/null)
CPU=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
[ -n "$CPU" ] || CPU=$(pkey "$HW" chip_type)
[ -n "$CPU" ] || CPU=$(pkey "$HW" cpu_type)
ARCH=$(uname -m 2>/dev/null)
[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ] && ARCH=arm64
MEMBYTES=$(sysctl -n hw.memsize 2>/dev/null)
RAMGB=""
case "$MEMBYTES" in ''|*[!0-9]*) ;; *) RAMGB=$((MEMBYTES / 1073741824)) ;; esac
FIRMWARE=$(pkey "$HW" boot_rom_version)
MARKETING=$(defaults read com.apple.SystemProfiler "CPU Names" 2>/dev/null | awk -F' = ' 'NF > 1 { v = $2; sub(/;$/, "", v); gsub(/"/, "", v); print v; exit }')
# Apple silicon Macs keep the full name, e.g. "Mac mini (2024)", in the device tree.
[ -n "$MARKETING" ] || MARKETING=$(ioreg -rc IOPlatformDevice -k product-name 2>/dev/null | sed -n 's/.*"product-name" = <"\([^"]*\)">.*/\1/p' | head -n 1)
case "$MODEL_ID" in MacBook*) CHASSIS=laptop ;; *) CHASSIS=desktop ;; esac

jo device
js computerName "$COMPUTER"
js key "$KEY"
js manufacturer "Apple"
js model "$(pkey "$HW" machine_name)"
js marketingName "$MARKETING"
js modelId "$MODEL_ID"
js serial "$(pkey "$HW" serial_number)"
js cpu "$CPU"
jn cpuCores "$(sysctl -n hw.physicalcpu 2>/dev/null)"
js arch "$ARCH"
jn ramGB "$RAMGB"
js firmware "$FIRMWARE"
js chassis "$CHASSIS"
js activationLock "$(pkey "$HW" activation_lock_status)"
# This model's own picture, from macOS's CoreTypes bundle (or one of its sub-bundles).
DEV_IMG=""
if [ -n "$MODEL_ID" ]; then
  CT="$R/System/Library/CoreServices/CoreTypes.bundle"
  for plist in "$CT/Contents/Info.plist" "$CT"/Contents/Library/*/Contents/Info.plist; do
    [ -f "$plist" ] || continue
    PX=$(plutil -convert xml1 -o - "$plist" 2>/dev/null)
    case "$PX" in *"<string>$MODEL_ID</string>"*) ;; *) continue ;; esac
    IFS='|' read -r D_ID D_ICON D_PARENT <<EOF
$(printf '%s\n' "$PX" | awk -v m="<string>$MODEL_ID</string>" '
  /^\t\t<dict>/ { id = ""; ic = ""; pa = ""; nx = "" }
  /<key>UTTypeIdentifier<\/key>/ { nx = "id"; next }
  /<key>UTTypeIconFile<\/key>/ { nx = "ic"; next }
  /<key>UTTypeConformsTo<\/key>/ { nx = "pa"; next }
  nx != "" { if (match($0, /<string>[^<]*<\/string>/)) { v = substr($0, RSTART + 8, RLENGTH - 17); if (nx == "id") id = v; if (nx == "ic") ic = v; if (nx == "pa") pa = v }; nx = "" }
  index($0, m) { print id "|" ic "|" pa; exit }')
EOF
    RES="${plist%/Info.plist}/Resources"
    for cand in "$D_ICON" "$D_ID.icns" "$D_PARENT.icns"; do
      case "$cand" in ''|.icns) continue ;; esac
      if [ -f "$RES/$cand" ]; then F="$RES/$cand"
      elif [ -f "$CT/Contents/Resources/$cand" ]; then F="$CT/Contents/Resources/$cand"
      else continue; fi
      if png_uri "$F" 128 100000; then DEV_IMG="$PNG_URI"; break; fi
    done
    [ -n "$DEV_IMG" ] && break
  done
fi
js image "$DEV_IMG"
jc

# ---------------------------------------------------------------------- os --

section "macOS version"
BOOT_EPOCH=$(sysctl -n kern.boottime 2>/dev/null | sed -n 's/^[^0-9]*sec = \([0-9]*\).*/\1/p')
jxa_check
jo os
js name "$(sw_vers -productName 2>/dev/null)"
js version "$OS_VER"
js build "$(sw_vers -buildVersion 2>/dev/null)"
js installDate "$(epoch_iso "$(file_mtime "$R/var/db/.AppleSetupDone")")"
js lastBoot "$(epoch_iso "$BOOT_EPOCH")"
# Whether JavaScript for Automation starts (ok, mobiledevice or broken; empty before 10.10).
js scripting "$JXA"
js scriptingSaid "$JXA_SAID"
jc

# ----------------------------------------------------------------- storage --

section "Storage"
DI=$(diskutil info -plist / 2>/dev/null)
PARENT=$(pkey "$DI" ParentWholeDisk)
PSTORE=$(pkey "$DI" APFSPhysicalStore)
PHYS="$PARENT"
[ -n "$PSTORE" ] && PHYS=$(printf '%s' "$PSTORE" | sed 's/s[0-9]*$//')
DW=""
[ -n "$PHYS" ] && DW=$(diskutil info -plist "$PHYS" 2>/dev/null)
SSD=$(pkey "$DW" SolidState); [ -n "$SSD" ] || SSD=$(pkey "$DI" SolidState)
SMART=$(pkey "$DW" SMARTStatus); [ -n "$SMART" ] || SMART=$(pkey "$DI" SMARTStatus)
DF=$(df -Pk / 2>/dev/null | awk 'NR == 2 { print $2 " " $4 }')
VOL_KB=${DF% *}
FREE_KB=${DF#* }
case "$SSD" in true) DTYPE=SSD ;; false) DTYPE=HDD ;; *) DTYPE="" ;; esac
[ -n "$DI" ] || adderr "Storage: diskutil gave no details"

jo storage
jo system
js name "$(pkey "$DW" MediaName)"
js type "$DTYPE"
js health "$SMART"
js fileSystem "$(pkey "$DI" FilesystemName)"
js bus "$(pkey "$DW" BusProtocol)"
jn diskBytes "$(pkey "$DW" TotalSize)"
jn sizeKB "$VOL_KB"
jn freeKB "$FREE_KB"
jc
jc

# ----------------------------------------------------------------- battery --

section "Battery"
IOB=$(ioreg -rn AppleSmartBattery 2>/dev/null)
ioval() { printf '%s\n' "$IOB" | awk -v k="\"$1\" = " 'index($0, k) { v = substr($0, index($0, k) + length(k)); gsub(/[" ]/, "", v); print v; exit }'; }
jo battery
if [ -n "$IOB" ] && [ "$(ioval BatteryInstalled)" != "No" ]; then
  SPP=$(system_profiler -xml SPPowerDataType 2>/dev/null)
  CYCLES=$(ioval CycleCount)
  [ -n "$CYCLES" ] || CYCLES=$(pkey "$SPP" sppower_battery_cycle_count)
  jb present true
  jn cycleCount "$CYCLES"
  js condition "$(pkey "$SPP" sppower_battery_health)"
  jn designCapacity "$(ioval DesignCapacity)"
  jn maxCapacity "$(ioval MaxCapacity)"
  jn rawMaxCapacity "$(ioval AppleRawMaxCapacity)"
  jn maxCapacityPct "$(pkey "$SPP" sppower_battery_health_maximum_capacity | tr -d '%')"
  jn designCycleCount "$(ioval DesignCycleCount9C)"
else
  jb present false
fi
jc

# ----------------------------------------------------------------- updates --

section "Software updates"
PEND_N=0
PEND_ERR=""
# Without internet, nothing online is asked (softwareupdate could answer "no new software").
OFFLINE=0
if [ "$QUICK" != "1" ] && ! net_ok; then OFFLINE=1; fi
jo updates
SU_CHECK=$(pref /Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckEnabled)
jo autoUpdate
js check "$SU_CHECK"
js download "$(pref /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload)"
js installOS "$(pref /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates)"
js installOSLegacy "$(pref /Library/Preferences/com.apple.commerce AutoUpdateRestartRequired)"
js installSecurity "$(pref /Library/Preferences/com.apple.SoftwareUpdate CriticalUpdateInstall)"
js installConfigData "$(pref /Library/Preferences/com.apple.SoftwareUpdate ConfigDataInstall)"
js appStore "$(pref /Library/Preferences/com.apple.commerce AutoUpdate)"
js appStoreNew "$(pref /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallAppUpdates)"
jc

if [ "$QUICK" = "1" ]; then
  jb scanned false
  js scanError "Skipped (--quick)"
  ja pending; jac
  PEND_ERR="skipped"
elif [ "$OFFLINE" = "1" ]; then
  ui_step "Waiting updates"
  jb scanned false
  js scanError "Not connected to the internet"
  ja pending; jac
  PEND_ERR="not connected to the internet"
else
  ui_step "Waiting updates"
  printf '  - Asking Apple for waiting updates (can take a few minutes)'
  TMPF=$(mktemp "${TMPD:-${TMPDIR:-/tmp}}/checkup.XXXXXX")
  run_limited "$UPDATE_TIMEOUT" "$TMPF" softwareupdate -l
  RC=$?
  echo ""
  SU=$(cat "$TMPF" 2>/dev/null)
  rm -f "$TMPF"
  if [ "$RC" = "124" ]; then
    jb scanned false; js scanError "Timed out asking Apple for updates"; ja pending; jac; PEND_ERR="Timed out asking Apple for updates"
  elif printf '%s' "$SU" | grep -q "No new software available"; then
    jb scanned true; ja pending; jac
  elif printf '%s' "$SU" | grep -q "found the following"; then
    jb scanned true
    ja pending
    LABEL=""
    while IFS= read -r line; do
      case "$line" in
        *"* "*)
          LABEL=$(printf '%s' "$line" | sed -e 's/^[[:space:]]*\*[[:space:]]*//' -e 's/^Label: //')
          ;;
        *)
          T=$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
          if [ -n "$LABEL" ] && [ -n "$T" ]; then
            # The name and version only, for the report. macOS 10.15 and later write
            #   Title: NAME, Version: 1.2, Size: 123KiB, Recommended: YES, Action: restart,
            # and earlier versions
            #   NAME (1.2), 123K [recommended] [restart]
            V=""
            case "$T" in
              "Title: "*)
                V=$(printf '%s' "$T" | sed -n 's/.*, Version: \([^,]*\).*/\1/p')
                T=$(printf '%s' "$T" | sed -e 's/^Title: //' -e 's/, Version: .*//' -e 's/,$//')
                ;;
              *)
                V=$(printf '%s' "$T" | sed -n 's/^.* (\([^()]*\)), [0-9][0-9]*K.*$/\1/p')
                [ -n "$V" ] && T=$(printf '%s' "$T" | sed 's/ ([^()]*), [0-9][0-9]*K.*$//')
                ;;
            esac
            [ -n "$T" ] || T="$LABEL"
            PEND_N=$((PEND_N + 1))
            jo ""; js label "$LABEL"; js title "$T"; js version "$V"
            case "$line" in *"Action: restart"*|*"Action: shut down"*|*"[restart]"*) jb restart true ;; *) jb restart false ;; esac
            jc
            LABEL=""
          fi
          ;;
      esac
    done <<EOF
$SU
EOF
    if [ -n "$LABEL" ]; then PEND_N=$((PEND_N + 1)); jo ""; js label "$LABEL"; js title "$LABEL"; jc; fi
    jac
  else
    jb scanned false
    # In plain words, never what the tool printed.
    if printf '%s' "$SU" | grep -qiE 'offline|internet|network|connect|host|timed out'; then
      PEND_ERR="could not reach Apple (check the internet connection)"
    else PEND_ERR="Apple did not answer the update check"; fi
    js scanError "$PEND_ERR"
    ja pending; jac
  fi
fi

# Install history (newest first)
IH="$R/Library/Receipts/InstallHistory.plist"
ja recentInstalls
if [ -f "$IH" ]; then
  # Newest 60 entries, plus the newest 10 macOS, security and Safari updates even if older (other
  # installers and XProtect push them out). One read of the file; entries are oldest first.
  IH_LINES=$("$PLISTBUDDY" -c "Print" "$IH" 2>/dev/null | awk -v t="$TAB" '
    function val() { s = substr($0, index($0, "= ") + 2); gsub(t, " ", s); return s }
    function flush() { if (inent) { k++; N[k] = n; V[k] = v; D[k] = d; P[k] = p; C[k] = c }; n = v = d = p = c = ""; inent = 0 }
    /^    Dict \{/ { flush(); inent = 1; next }
    /^        displayName = / { n = val() }
    /^        displayVersion = / { v = val() }
    /^        date = / { d = val() }
    /^        processName = / { p = val() }
    /^        contentType = / { c = val() }
    END {
      flush(); os = 0
      for (i = k; i >= 1; i--) {
        isos = (N[i] ~ /^(macOS|Mac OS X|OS X|Security Update|Background Security|Rapid Security|Safari)/)
        if (k - i < 60 || (isos && os < 10)) {
          if (isos) os++
          printf "%s%s%s%s%s%s%s%s%s\n", (N[i] == "" ? "-" : N[i]), t, (V[i] == "" ? "-" : V[i]), t, (D[i] == "" ? "-" : D[i]), t, (P[i] == "" ? "-" : P[i]), t, (C[i] == "" ? "-" : C[i])
        }
      }
    }')
  while IFS="$TAB" read -r E_NAME E_VER E_DATE E_PROC E_TYPE; do
    [ -n "$E_NAME" ] || continue
    [ "$E_VER" = "-" ] && E_VER=""
    [ "$E_PROC" = "-" ] && E_PROC=""
    [ "$E_TYPE" = "-" ] && E_TYPE=""
    [ "$E_DATE" = "-" ] && E_DATE=""
    jo ""
    js title "$E_NAME"
    js version "$E_VER"
    js date "$(to_iso "$E_DATE")"
    js dateRaw "$E_DATE"
    js process "$E_PROC"
    js contentType "$E_TYPE"
    jc
  done <<EOF
$IH_LINES
EOF
else
  adderr "Updates: install history not found"
fi
jac
jc

# ---------------------------------------------------------------- security --

section "Security settings"
FV=$(fdesetup status 2>/dev/null | head -n 1)
FW=$("$SOCKETFILTERFW" --getglobalstate 2>/dev/null)
if [ -z "$FW" ]; then
  ALF=$(pref /Library/Preferences/com.apple.alf globalstate)
  case "$ALF" in 0) FW="disabled" ;; 1|2) FW="enabled" ;; esac
fi
STEALTH=$("$SOCKETFILTERFW" --getstealthmode 2>/dev/null)
GK=$(spctl --status 2>/dev/null)
SIP=$(csrutil status 2>/dev/null)

jo security
jo encryption
js method "FileVault"
js status "$FV"
case "$FV" in
  *"is On"*|*"Encryption in progress"*) jb enabled true ;;
  *"is Off"*|*"Decryption in progress"*) jb enabled false ;;
  *) jb enabled "" ;;
esac
jc

jo firewall
js status "$FW"
case "$FW" in *enabled*|*"State = 1"*|*"State = 2"*) jb enabled true ;; *disabled*|*"State = 0"*) jb enabled false ;; *) jb enabled "" ;; esac
case "$STEALTH" in *enabled*|*" on"*) jb stealth true ;; *disabled*|*" off"*) jb stealth false ;; *) jb stealth "" ;; esac
jc

case "$GK" in *"assessments enabled"*) jb gatekeeper true ;; *"assessments disabled"*) jb gatekeeper false ;; *) jb gatekeeper "" ;; esac
js sipStatus "$SIP"
case "$SIP" in *"status: enabled"*) jb sip true ;; *"status: disabled"*) jb sip false ;; *) jb sip "" ;; esac

XP_VER=""
XP_FILE=""
for p in "$R/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist" \
         "$R/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist"; do
  if [ -f "$p" ]; then XP_VER=$(defaults read "${p%.plist}" CFBundleShortVersionString 2>/dev/null); XP_FILE="$p"; break; fi
done
if [ -z "$XP_VER" ]; then
  p="$R/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/XProtect.meta.plist"
  if [ -f "$p" ]; then XP_VER=$(defaults read "${p%.plist}" Version 2>/dev/null); XP_FILE="$p"; fi
fi
js xprotectVersion "$XP_VER"
js xprotectFileDate "$(epoch_iso "$(file_mtime "$XP_FILE")")"

AUTO_USER=$(pref /Library/Preferences/com.apple.loginwindow autoLoginUser)
jo autoLogin
if [ -n "$AUTO_USER" ]; then jb enabled true; else jb enabled false; fi
js user "$AUTO_USER"
if [ -e "$R/etc/kcpassword" ]; then jb storedPassword true; else jb storedPassword false; fi
jc
jb guestEnabled "$(pref /Library/Preferences/com.apple.loginwindow GuestEnabled)"

LISTEN=$(netstat -an -p tcp 2>/dev/null | awk '$NF == "LISTEN" { print $4 }')
listening() { printf '%s\n' "$LISTEN" | grep -v '^127\.' | grep -v '^::1\.' | grep -Eq "[.:]$1\$"; }
jo remoteAccess
if listening 22; then jb ssh true; else jb ssh false; fi
if listening 5900; then jb screenSharing true; else jb screenSharing false; fi
if listening 445 || listening 548; then jb fileSharing true; else jb fileSharing false; fi
if pgrep -x ARDAgent >/dev/null 2>&1; then jb remoteManagement true; else jb remoteManagement false; fi
if listening 3031; then jb remoteAppleEvents true; else jb remoteAppleEvents false; fi
jc

ALOCK=$(pkey "$HW" activation_lock_status)
if nvram fmm-mobileme-token-FMM >/dev/null 2>&1; then jb findMy true
else case "$ALOCK" in *enabled*) jb findMy true ;; *) jb findMy "" ;; esac; fi
MDM=$(profiles status -type enrollment 2>/dev/null | awk -F': ' '/MDM enrollment/ { print $2; exit }')
js mdmEnrollment "$MDM"
# How far back the login records go, so "no sign-in since <date>" can be told from "never".
# (Asking for an account that cannot exist reads them all quickly and prints only that date.)
js loginHistorySince "$(to_iso "$(last -y _checkup_kit_no_user 2>/dev/null | sed -n 's/^wtmp begins //p' | head -1)")"
jc

# ---------------------------------------------------------------- accounts --

section "User accounts"
ADMINS=" $(dscl . -read /Groups/admin GroupMembership 2>/dev/null | sed 's/^GroupMembership://') "
ja accounts
for u in $(dscl . -list /Users UniqueID 2>/dev/null | awk '$2 >= 500 && $1 !~ /^_/ { print $1 }'); do
  jo ""
  js name "$u"
  case "$ADMINS" in *" $u "*) jb admin true ;; *) jb admin false ;; esac
  if dscl . -read "/Users/$u" AuthenticationAuthority 2>/dev/null | grep -q DisabledUser; then jb enabled false; else jb enabled true; fi
  js lastLogon "$(last_login "$u")"
  CREATED=$(dscl . -read "/Users/$u" accountPolicyData 2>/dev/null | awk '/<key>creationTime<\/key>/ { getline; gsub(/[^0-9.]/, ""); split($0, p, "."); print p[1]; exit }')
  js created "$(epoch_iso "$CREATED")"
  jc
done
jac

# ---------------------------------------------------------------- software --

section "Installed apps"
BROWSERS=""
ICON_COUNT=0
# The same apps for the program-update check (as JSON objects, without icons).
APPS_UPD=""
jo software
ja apps
for app in "$R"/Applications/*.app "$R"/Applications/*/*.app "$HOME"/Applications/*.app; do
  [ -d "$app" ] || continue
  INFO=$(defaults read "$app/Contents/Info" 2>/dev/null)
  IFS='|' read -r A_VER A_ID A_EXE A_ICON <<EOF
$(printf '%s\n' "$INFO" | awk '
  function val(s) { sub(/^[^=]*= /, "", s); sub(/;[ \t]*$/, "", s); gsub(/^"|"$/, "", s); gsub(/\|/, "/", s); return s }
  /^    CFBundleShortVersionString = / { v = val($0) }
  /^    CFBundleVersion = / { bv = val($0) }
  /^    CFBundleIdentifier = / { id = val($0) }
  /^    CFBundleExecutable = / { ex = val($0) }
  /^    CFBundleIconFile = / { ic = val($0) }
  END { if (v == "") v = bv; print v "|" id "|" ex "|" ic }')
EOF
  NAME=${app##*/}
  NAME=${NAME%.app}
  ARCH32=""
  if [ "$PRE_CATALINA" = "1" ] && [ -n "$A_EXE" ] && [ -f "$app/Contents/MacOS/$A_EXE" ]; then
    FT=$(file -b "$app/Contents/MacOS/$A_EXE" 2>/dev/null)
    case "$FT" in
      *x86_64*|*arm64*) ARCH32=false ;;
      *i386*|*ppc*) ARCH32=true ;;
    esac
  fi
  APP_ICON=""
  if [ "$ICON_COUNT" -lt 300 ]; then
    RES="$app/Contents/Resources"
    for cand in "$A_ICON" "AppIcon.icns"; do
      [ -n "$cand" ] || continue
      case "$cand" in *.*) ;; *) cand="$cand.icns" ;; esac
      if [ -f "$RES/$cand" ]; then
        ICON_COUNT=$((ICON_COUNT + 1))
        png_uri "$RES/$cand" 32 20000 && APP_ICON="$PNG_URI"
        break
      fi
    done
  fi
  app_signer "$app"
  jo ""
  js name "$NAME"
  js version "$A_VER"
  js bundleId "$A_ID"
  js icon "$APP_ICON"
  js signer "$SIGNER"
  case "$app" in "$HOME"/*) js location "user" ;; */Applications/*/*.app) js location "${app%/*}" ;; *) js location "" ;; esac
  [ -n "$ARCH32" ] && jb is32bit "$ARCH32"
  jc
  _esc "$NAME"; U_N=$ESC; _esc "$A_VER"; U_V=$ESC; _esc "$A_ID"; U_I=$ESC; _esc "$SIGNER"; U_S=$ESC
  APPS_UPD="${APPS_UPD:+$APPS_UPD,}{\"name\":\"$U_N\",\"file\":\"$U_N.app\",\"version\":\"$U_V\",\"bundleId\":\"$U_I\",\"signer\":\"$U_S\"}"
  case "$A_ID" in
    com.apple.Safari) BROWSERS="${BROWSERS}Safari|$A_VER$NL" ;;
    com.google.Chrome) BROWSERS="${BROWSERS}Google Chrome|$A_VER$NL" ;;
    org.mozilla.firefox*) BROWSERS="${BROWSERS}Mozilla Firefox|$A_VER$NL" ;;
    com.microsoft.edgemac) BROWSERS="${BROWSERS}Microsoft Edge|$A_VER$NL" ;;
    com.brave.Browser) BROWSERS="${BROWSERS}Brave|$A_VER$NL" ;;
    com.operasoftware.Opera) BROWSERS="${BROWSERS}Opera|$A_VER$NL" ;;
    com.vivaldi.Vivaldi) BROWSERS="${BROWSERS}Vivaldi|$A_VER$NL" ;;
  esac
done
jac

ja browsers
while IFS='|' read -r B_NAME B_VER; do
  [ -n "$B_NAME" ] || continue
  jo ""; js name "$B_NAME"; js version "$B_VER"; jc
done <<EOF
$BROWSERS
EOF
jac

ja launchItems
for d in "$R/Library/LaunchAgents" "$R/Library/LaunchDaemons" "$HOME/Library/LaunchAgents"; do
  for f in "$d"/*.plist; do
    [ -e "$f" ] || continue
    n=${f##*/}
    jo ""; js name "${n%.plist}"
    case "$d" in "$HOME"/*) js scope "user" ;; */LaunchDaemons) js scope "system daemon" ;; *) js scope "system agent" ;; esac
    jc
  done
done
jac

ja plugins
for f in "$R/Library/Internet Plug-Ins"/*; do
  [ -e "$f" ] || continue
  vs "${f##*/}"
done
jac

# Browser extensions and settings (read-only): extension folders and manifests, a few fields of
# each Chromium profile's Preferences / Secure Preferences, and Firefox's extensions.json.
# Never history, cookies, passwords, autofill, bookmarks or sessions. bash cannot read JSON, so a
# small JavaScript program (JXA via osascript, OS X 10.10+; node in the tests) does the reading
# and prints plain records. Every value is escaped by the helpers above, never pasted as is.
section "Browser extensions"
US=$(printf '\037')
EXT_USER="${CHECKUP_USER:-$(id -un 2>/dev/null)}"
EXT_JS="$TMPD/ext.js"
EXT_OUT="$TMPD/ext.txt"
EXT_ARGS=()
AS="$HOME/Library/Application Support"
for pair in "Google Chrome|Google/Chrome" "Microsoft Edge|Microsoft Edge" "Brave|BraveSoftware/Brave-Browser"; do
  [ -d "$AS/${pair#*|}" ] && EXT_ARGS[${#EXT_ARGS[@]}]="chromium" && EXT_ARGS[${#EXT_ARGS[@]}]="${pair%%|*}" && EXT_ARGS[${#EXT_ARGS[@]}]="$AS/${pair#*|}"
done
[ -d "$AS/Firefox/Profiles" ] && EXT_ARGS[${#EXT_ARGS[@]}]="firefox" && EXT_ARGS[${#EXT_ARGS[@]}]="Mozilla Firefox" && EXT_ARGS[${#EXT_ARGS[@]}]="$AS/Firefox/Profiles"
[ -n "$TMPD" ] && [ -d "$TMPD" ] && : > "$EXT_OUT" 2>/dev/null
if [ ${#EXT_ARGS[@]} -gt 0 ] && jxa_bad; then
  adderr "Browser extensions: not read, because a part of macOS that this check uses does not start (see Damaged parts of macOS)"
elif [ ${#EXT_ARGS[@]} -gt 0 ] && [ -n "$TMPD" ] && [ -d "$TMPD" ] && command -v osascript >/dev/null 2>&1; then
  cat > "$EXT_JS" <<'CHECKUP_JS_END'
// Computer Check-Up Kit: reads browser extension details (read-only).
// Runs under macOS JXA (osascript -l JavaScript FILE ARGS) and under node (tests).
// Args come in threes: kind (chromium|firefox), browser name, folder. Prints one record per line,
// fields separated by character 31, values cleaned of tabs, newlines and control characters.
var IS_NODE = (typeof process !== 'undefined') && !!process.versions && !!process.versions.node;
var readText, listDir, exists;
if (IS_NODE) {
  var fs = require('fs');
  readText = function (p, max) { try { if (fs.statSync(p).size > (max || 1048576)) return null; return fs.readFileSync(p, 'utf8'); } catch (e) { return null; } };
  listDir = function (p) { try { return fs.readdirSync(p); } catch (e) { return []; } };
  exists = function (p) { try { fs.statSync(p); return true; } catch (e) { return false; } };
} else {
  ObjC.import('Foundation');
  readText = function (p, max) {
    try {
      var at = ObjC.deepUnwrap($.NSFileManager.defaultManager.attributesOfItemAtPathError($(p), $()));
      if (!at || typeof at.NSFileSize !== 'number' || at.NSFileSize > (max || 1048576)) return null;
      var s = ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError($(p), $.NSUTF8StringEncoding, $()));
      return typeof s === 'string' ? s : null;
    } catch (e) { return null; }
  };
  listDir = function (p) {
    try {
      var a = ObjC.deepUnwrap($.NSFileManager.defaultManager.contentsOfDirectoryAtPathError($(p), $()));
      return Object.prototype.toString.call(a) === '[object Array]' ? a : [];
    } catch (e) { return []; }
  };
  exists = function (p) { try { return !!$.NSFileManager.defaultManager.fileExistsAtPath($(p)); } catch (e) { return false; } };
}

var US = String.fromCharCode(31);
var MAX_TOTAL = 200, MAX_PER_PROFILE = 60, MAX_HOSTS = 50;

function clean(v) {
  if (v === null || v === undefined) return '';
  return String(v).replace(/[\u0000-\u001f\u007f\u2028\u2029]/g, ' ').replace(/^\s+|\s+$/g, '').slice(0, 300);
}
function parseJson(t) {
  if (typeof t !== 'string') return null;
  if (t.charCodeAt(0) === 0xFEFF) t = t.slice(1);
  try { return JSON.parse(t); } catch (e) { return null; }
}
function isObj(v) { return v !== null && typeof v === 'object' && Object.prototype.toString.call(v) === '[object Object]'; }
function isArr(v) { return Object.prototype.toString.call(v) === '[object Array]'; }
function get(o, k) { return isObj(o) && Object.prototype.hasOwnProperty.call(o, k) ? o[k] : undefined; }
function getPath(o, keys) {
  for (var i = 0; i < keys.length; i++) { o = get(o, keys[i]); if (o === undefined) return undefined; }
  return o;
}
function join(a, b) { return a.replace(/\/+$/, '') + '/' + b; }
function lastPart(p) { var n = p.replace(/\/+$/, ''); return n.slice(n.lastIndexOf('/') + 1); }
function outPath(p) { return (IS_NODE && process.platform === 'win32') ? p.replace(/\\/g, '/') : p; }

function verCmp(a, b) {
  var pa = a.split(/[._\-]/), pb = b.split(/[._\-]/), n = Math.max(pa.length, pb.length), i, x, y;
  for (i = 0; i < n; i++) {
    x = parseInt(pa[i], 10); y = parseInt(pb[i], 10);
    if (isNaN(x)) x = 0;
    if (isNaN(y)) y = 0;
    if (x > y) return 1;
    if (x < y) return -1;
  }
  return 0;
}

function resolveName(manifest, verDir) {
  var name = get(manifest, 'name');
  if (typeof name !== 'string') return '';
  var m = /^__MSG_(.+)__$/.exec(name);
  if (!m) return name;
  var key = m[1].toLowerCase(), locs = [], dl = get(manifest, 'default_locale'), i, k, msgs, msg;
  if (typeof dl === 'string' && dl) locs.push(dl);
  locs.push('en');
  locs.push('en_US');
  for (i = 0; i < locs.length; i++) {
    if (/[\/\\:]|\.\./.test(locs[i])) continue;
    msgs = parseJson(readText(join(verDir, '_locales/' + locs[i] + '/messages.json')));
    if (!isObj(msgs)) continue;
    for (k in msgs) {
      if (Object.prototype.hasOwnProperty.call(msgs, k) && k.toLowerCase() === key) {
        msg = get(msgs[k], 'message');
        if (typeof msg === 'string' && clean(msg)) return msg;
      }
    }
  }
  return name;
}

function pickIcon(manifest, verDir) {
  var icons = get(manifest, 'icons');
  if (!isObj(icons)) return '';
  var pairs = [], order = [], k, i, j, rel, full;
  for (k in icons) {
    if (Object.prototype.hasOwnProperty.call(icons, k) && /^\d{1,5}$/.test(k) && typeof icons[k] === 'string') pairs.push({ size: parseInt(k, 10), rel: icons[k] });
  }
  var wants = [32, 48];
  for (i = 0; i < wants.length; i++) for (j = 0; j < pairs.length; j++) if (pairs[j].size === wants[i]) order.push(pairs[j]);
  var big = pairs.filter(function (p) { return p.size >= 16 && p.size !== 32 && p.size !== 48; }).sort(function (a, b) { return a.size - b.size; });
  var small = pairs.filter(function (p) { return p.size < 16; }).sort(function (a, b) { return b.size - a.size; });
  order = order.concat(big, small);
  for (i = 0; i < order.length; i++) {
    rel = order[i].rel;
    if (/(^|[\/\\])\.\.([\/\\]|$)/.test(rel) || rel.indexOf(':') >= 0) continue;
    full = join(verDir, rel.replace(/\\/g, '/').replace(/^\/+/, ''));
    if (exists(full)) return full;
  }
  return '';
}

function enabledOf(settingsList, id) {
  var found = false, off = false, i, e, st, dr;
  for (i = 0; i < settingsList.length; i++) {
    e = get(settingsList[i], id);
    if (!isObj(e)) continue;
    found = true;
    st = get(e, 'state');
    if (st !== undefined && st !== null && String(st) === '0') off = true;
    dr = get(e, 'disable_reasons');
    if (isArr(dr)) { if (dr.length > 0) off = true; }
    else if (typeof dr === 'number') { if (dr !== 0) off = true; }
  }
  if (!found) return '';
  return off ? '0' : '1';
}

function overridesOf(manifest) {
  var o = [], cso = get(manifest, 'chrome_settings_overrides'), hp, sp, nt;
  if (isObj(cso)) {
    if (isObj(get(cso, 'search_provider'))) o.push('search');
    hp = get(cso, 'homepage');
    if (typeof hp === 'string' && clean(hp)) o.push('homepage');
    sp = get(cso, 'startup_pages');
    if (isArr(sp) && sp.length > 0) o.push('startup');
  }
  nt = getPath(manifest, ['chrome_url_overrides', 'newtab']);
  if (nt !== undefined && nt !== null && nt !== '') o.push('newtab');
  return o.join(',');
}

function notifHost(key) {
  var k = String(key).split(',')[0];
  k = k.replace(/^[A-Za-z][A-Za-z0-9+.\-]*:\/\//, '').replace(/^\[\*\.\]/, '').replace(/^\*\./, '').replace(/[\/?#].*$/, '').replace(/:\d+$/, '');
  k = k.replace(/^\s+|\s+$/g, '').toLowerCase();
  if (k === '' || k.length > 253 || !/^[^\s:\/\\*,\[\]@]+$/.test(k)) return '';
  return k;
}
function urlHost(u) {
  var m = /^[A-Za-z][A-Za-z0-9+.\-]*:\/\/(?:[^\/@?#\\\s]*@)?([^\/:?#\[\]{}\\@\s]{1,253})(?:[\/:?#\\]|$)/.exec(String(u));
  return m ? m[1].toLowerCase() : '';
}

function profileOrder(a, b) {
  if (a === 'Default') return b === 'Default' ? 0 : -1;
  if (b === 'Default') return 1;
  return parseInt(a.slice(8), 10) - parseInt(b.slice(8), 10);
}

function doChromium(browser, dir, out, state) {
  var profs = listDir(dir).filter(function (n) { return /^(Default|Profile \d+)$/.test(n); }).sort(profileOrder);
  var pi, p, pdir, prefs, sprefs, settings, notif, seen, ex, key, e, h, td, sn, su, extRoot, ids, ii, id, idDir, vers, vi, best, manifest, name, ver, icon, per;
  for (pi = 0; pi < profs.length; pi++) {
    p = profs[pi];
    pdir = join(dir, p);
    prefs = parseJson(readText(join(pdir, 'Preferences'), 33554432));
    sprefs = parseJson(readText(join(pdir, 'Secure Preferences'), 33554432));
    if (isObj(prefs)) {
      notif = []; seen = {};
      ex = getPath(prefs, ['profile', 'content_settings', 'exceptions', 'notifications']);
      if (isObj(ex)) {
        for (key in ex) {
          if (notif.length >= MAX_HOSTS) break;
          if (!Object.prototype.hasOwnProperty.call(ex, key)) continue;
          e = ex[key];
          if (!isObj(e) || e.setting !== 1) continue;
          h = notifHost(key);
          if (h && !seen['$' + h]) { seen['$' + h] = true; notif.push(h); }
        }
      }
      td = getPath(prefs, ['default_search_provider_data', 'template_url_data']);
      sn = get(td, 'short_name');
      su = get(td, 'url');
      out.push(['P', browser, p, typeof sn === 'string' ? clean(sn) : '', typeof su === 'string' ? urlHost(su) : '', notif.join(',')].join(US));
    }
    settings = [getPath(sprefs, ['extensions', 'settings']), getPath(prefs, ['extensions', 'settings'])];
    extRoot = join(pdir, 'Extensions');
    ids = listDir(extRoot).sort();
    per = 0;
    for (ii = 0; ii < ids.length; ii++) {
      if (per >= MAX_PER_PROFILE || state.total >= MAX_TOTAL) break;
      id = ids[ii];
      if (!/^[a-z]{32}$/.test(id)) continue;
      idDir = join(extRoot, id);
      vers = listDir(idDir);
      best = null;
      for (vi = 0; vi < vers.length; vi++) {
        if (!exists(join(join(idDir, vers[vi]), 'manifest.json'))) continue;
        if (best === null || verCmp(vers[vi], best) > 0) best = vers[vi];
      }
      if (best === null) continue;
      manifest = parseJson(readText(join(join(idDir, best), 'manifest.json')));
      if (!isObj(manifest)) continue;
      name = clean(resolveName(manifest, join(idDir, best))) || clean(id);
      if (!name) continue;
      ver = get(manifest, 'version');
      ver = (typeof ver === 'string' && clean(ver)) ? clean(ver) : clean(best);
      icon = pickIcon(manifest, join(idDir, best));
      out.push(['X', browser, p, id, name, ver, enabledOf(settings, id), overridesOf(manifest), outPath(icon)].join(US));
      per++;
      state.total++;
    }
  }
}

function doFirefox(browser, dir, out, state) {
  var profs = listDir(dir).sort(), pi, data, addons, ai, a, per, name, id, act;
  for (pi = 0; pi < profs.length; pi++) {
    data = parseJson(readText(join(join(dir, profs[pi]), 'extensions.json'), 16777216));
    addons = get(data, 'addons');
    if (!isArr(addons)) continue;
    per = 0;
    for (ai = 0; ai < addons.length; ai++) {
      if (per >= MAX_PER_PROFILE || state.total >= MAX_TOTAL) break;
      a = addons[ai];
      if (!isObj(a) || a.type !== 'extension' || a.location !== 'app-profile') continue;
      // Firefox's own hidden add-ons (New Tab is kept in the profile since Firefox 140) are
      // part of Firefox: not shown under Add-ons, and not the owner's to remove.
      if (a.hidden === true || a.isSystem === true) continue;
      name = clean(getPath(a, ['defaultLocale', 'name']));
      id = clean(a.id);
      if (!id) continue;
      if (!name) name = id;
      act = a.active === true ? '1' : (a.active === false ? '0' : '');
      out.push(['X', browser, profs[pi], id, name, clean(a.version), act, '', ''].join(US));
      per++;
      state.total++;
    }
  }
}

function run(argv) {
  var out = [], state = { total: 0 }, i;
  for (i = 0; i + 2 < argv.length; i += 3) {
    try {
      if (String(argv[i]) === 'chromium') doChromium(String(argv[i + 1]), String(argv[i + 2]), out, state);
      else if (String(argv[i]) === 'firefox') doFirefox(String(argv[i + 1]), String(argv[i + 2]), out, state);
    } catch (e) {}
  }
  return out.join('\n') + '\n';
}
if (IS_NODE) process.stdout.write(run(process.argv.slice(2)));
CHECKUP_JS_END
  # One quick attempt with a time limit; the program only reads a few small files.
  osascript -l JavaScript "$EXT_JS" "${EXT_ARGS[@]}" > "$EXT_OUT" 2>/dev/null </dev/null &
  EXT_PID=$!
  EXT_N=0
  while kill -0 "$EXT_PID" 2>/dev/null; do
    if [ "$EXT_N" -ge 100 ]; then kill "$EXT_PID" 2>/dev/null; sleep 1; kill -9 "$EXT_PID" 2>/dev/null; break; fi
    sleep 0.2
    EXT_N=$((EXT_N + 1))
  done
  wait "$EXT_PID" 2>/dev/null || { : > "$EXT_OUT"; adderr "Browser extensions: could not be read"; }
fi

# Items in a comma-separated list, one vs call each (host names and keywords never hold commas).
vs_list() {
  local old_ifs=$IFS item
  IFS=,
  set -f
  for item in $1; do [ -n "$item" ] && vs "$item"; done
  set +f
  IFS=$old_ifs
}

ja extensions
EXT_N=0
if [ -s "$EXT_OUT" ]; then
  while IFS="$US" read -r X_T X_BR X_PROF X_ID X_NAME X_VER X_EN X_OV X_ICON; do
    [ "$X_T" = X ] || continue
    [ "$EXT_N" -lt 200 ] || break
    EXT_N=$((EXT_N + 1))
    X_URI=""
    [ -n "$X_ICON" ] && png_uri "$X_ICON" 32 20000 </dev/null && X_URI="$PNG_URI"
    jo ""
    js browser "$X_BR"; js user "$EXT_USER"; js profile "$X_PROF"; js id "$X_ID"; js name "$X_NAME"; js version "$X_VER"
    jb enabled "$X_EN"
    ja overrides; vs_list "$X_OV"; jac
    js icon "$X_URI"
    jc
  done < "$EXT_OUT"
fi
jac

ja browserProfiles
if [ -s "$EXT_OUT" ]; then
  while IFS="$US" read -r P_T P_BR P_PROF P_SEARCH P_HOST P_NOTIF; do
    [ "$P_T" = P ] || continue
    jo ""
    js browser "$P_BR"; js user "$EXT_USER"; js profile "$P_PROF"
    ja notifications; vs_list "$P_NOTIF"; jac
    js search "$P_SEARCH"; js searchHost "$P_HOST"
    jc
  done < "$EXT_OUT"
fi
jac

# Programs with newer versions: Homebrew's own list for what it installed (Homebrew refreshes
# its catalog first, as it does whenever brew is used), and for every other app, Homebrew's
# public list of apps and their newest versions (formulae.brew.sh, only downloaded; nothing about
# this Mac is sent). Both are read by the update step's helper (helper.js appupdates), so the
# check-ups and the update step say the same. Nothing is installed or upgraded here.
section "Program updates"
BREW=""
for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  if [ -x "$R$b" ]; then BREW="$R$b"; break; fi
done
AU_BREW=none      # none, skipped, root, done, timeout
AU_INDEX=failed   # skipped, ok, failed
BREW_JSON="-"
IDX_JSON="-"
if [ "$QUICK" = "1" ] || jxa_bad || [ "$OFFLINE" = "1" ]; then
  # (Without internet there is nothing to ask. Where JavaScript for Automation cannot start, nothing could read the answers.)
  [ -n "$BREW" ] && AU_BREW=skipped
  AU_INDEX=skipped
elif [ -n "$TMPD" ] && [ -d "$TMPD" ]; then
  printf '  - Looking up newer versions of the programs'
  BREW_PID=""; IDX_PID=""
  if [ -n "$BREW" ]; then
    if [ "$(id -u)" = "0" ]; then AU_BREW=root
    else
      env HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 HOMEBREW_NO_COLOR=1 HOMEBREW_NO_EMOJI=1 "$BREW" outdated --json=v2 > "$TMPD/brew-outdated.json" 2>/dev/null </dev/null &
      BREW_PID=$!
    fi
  fi
  if [ "$INDEX_FILE" = "none" ]; then AU_INDEX=skipped
  elif [ -n "$INDEX_FILE" ]; then
    cp "$INDEX_FILE" "$TMPD/cask-index.json" 2>/dev/null && AU_INDEX=ok
  elif command -v curl >/dev/null 2>&1; then
    curl -fsS --compressed --proto =https --max-time 45 -o "$TMPD/cask-index.json" "https://formulae.brew.sh/api/cask.json" 2>/dev/null </dev/null &
    IDX_PID=$!
  fi
  # Homebrew gets 2 minutes, the download 1 (it fails at once when offline).
  n=0
  while [ -n "$BREW_PID$IDX_PID" ]; do
    if [ -n "$BREW_PID" ] && ! kill -0 "$BREW_PID" 2>/dev/null; then wait "$BREW_PID" 2>/dev/null; BREW_PID=""; AU_BREW=done; fi
    if [ -n "$IDX_PID" ] && ! kill -0 "$IDX_PID" 2>/dev/null; then
      if wait "$IDX_PID" 2>/dev/null; then AU_INDEX=ok; fi
      IDX_PID=""
    fi
    [ -n "$BREW_PID$IDX_PID" ] || break
    if [ -n "$BREW_PID" ] && [ "$n" -ge 120 ]; then
      kill "$BREW_PID" 2>/dev/null; sleep 1; kill -9 "$BREW_PID" 2>/dev/null; wait "$BREW_PID" 2>/dev/null; BREW_PID=""; AU_BREW=timeout
    fi
    if [ -n "$IDX_PID" ] && [ "$n" -ge 60 ]; then
      kill "$IDX_PID" 2>/dev/null; sleep 1; kill -9 "$IDX_PID" 2>/dev/null; wait "$IDX_PID" 2>/dev/null; IDX_PID=""
    fi
    sleep 1
    n=$((n + 1))
    [ $((n % 10)) -eq 0 ] && printf '.'
  done
  echo ""
  [ "$AU_BREW" = "done" ] && [ -s "$TMPD/brew-outdated.json" ] && BREW_JSON="$TMPD/brew-outdated.json"
  [ "$AU_INDEX" = "ok" ] && [ -s "$TMPD/cask-index.json" ] && IDX_JSON="$TMPD/cask-index.json"
fi
AU_OK=""; AU_B=0; AU_I=0
AU_TXT="$TMPD/app-updates.txt"
if [ "$BREW_JSON$IDX_JSON" != "--" ] && command -v osascript >/dev/null 2>&1 && ! jxa_bad; then
  printf '[%s]\n' "$APPS_UPD" > "$TMPD/apps.json"
  osascript -l JavaScript "$SCRIPT_DIR/mac-update/helper.js" -o "$AU_TXT" appupdates "$TMPD/apps.json" "$IDX_JSON" "$OS_VER" "$BREW_JSON" > /dev/null 2>&1 < /dev/null
  [ -f "$AU_TXT" ] && IFS="$US" read -r AU_OK AU_B AU_I < "$AU_TXT"
fi
[ "$AU_OK" = "OK" ] || { AU_B=0; AU_I=0; }
# Which answered: Homebrew (it names what it installed), else the public list alone.
AU_TOOL=index
[ "$AU_B" = "1" ] && AU_TOOL=homebrew
AU_WHY=""; AU_DETAIL=""
if [ "$AU_B" != "1" ] && [ "$AU_I" != "1" ]; then
  if [ "$QUICK" = "1" ]; then AU_WHY=skipped
  elif jxa_bad; then AU_WHY=parts
  elif [ "$OFFLINE" = "1" ]; then AU_WHY=failed
  elif [ "$AU_BREW" = "timeout" ]; then AU_WHY=timeout
  else AU_WHY=failed; fi
else
  case "$AU_BREW" in
    timeout) AU_DETAIL="Homebrew did not answer in time" ;;
    root) AU_DETAIL="Homebrew was not asked (it does not run as an administrator)" ;;
    done) [ "$AU_B" = "1" ] || AU_DETAIL="Homebrew could not check" ;;
  esac
  [ "$AU_I" = "1" ] || [ "$INDEX_FILE" = "none" ] || AU_DETAIL="${AU_DETAIL:+$AU_DETAIL; }Homebrew's public app list could not be downloaded, so only Homebrew's programs were checked"
fi
jo appUpdates
js tool "$AU_TOOL"
if [ "$AU_B" = "1" ] || [ "$AU_I" = "1" ]; then jb checked true; else jb checked false; fi
js reason "$AU_WHY"
js detail "$AU_DETAIL"
ja list
if [ "$AU_B" = "1" ] || [ "$AU_I" = "1" ]; then
  while IFS="$US" read -r U_T U_KIND U_NAME U_ID U_VER U_AVAIL; do
    [ "$U_T" = U ] || continue
    case "$U_KIND" in formula|cask|app) ;; *) continue ;; esac
    jo ""
    js name "$U_NAME"; js id "$U_ID"; js version "$U_VER"; js available "$U_AVAIL"; js kind "$U_KIND"
    jc
  done < "$AU_TXT"
fi
jac
jc
jc

# ----------------------------------------------------------------- network --

# Proxy settings (scutil --proxy) and the hosts file. Unknown values are null.
section "Network settings"
PROXY_TXT=$(scutil --proxy 2>/dev/null)
PX_EN=""; PX_SRV=""; PX_PAC=""
if [ -n "$PROXY_TXT" ]; then
  IFS="$US" read -r PX_EN PX_SRV PX_PAC <<EOF
$(printf '%s\n' "$PROXY_TXT" | awk -v u="$US" '
  function val(s) { sub(/^[^:]*: */, "", s); sub(/[ \t\r]+$/, "", s); return s }
  /^ *HTTPEnable :/ { he = val($0) }
  /^ *HTTPProxy :/ { hh = val($0) }
  /^ *HTTPPort :/ { hp = val($0) }
  /^ *HTTPSEnable :/ { se = val($0) }
  /^ *HTTPSProxy :/ { sh = val($0) }
  /^ *HTTPSPort :/ { sp = val($0) }
  /^ *SOCKSEnable :/ { ke = val($0) }
  /^ *SOCKSProxy :/ { kh = val($0) }
  /^ *SOCKSPort :/ { kp = val($0) }
  /^ *ProxyAutoConfigEnable :/ { pe = val($0) }
  /^ *ProxyAutoConfigURLString :/ { pu = val($0) }
  function hostport(h, p) { return (p == "" ? h : h ":" p) }
  END {
    en = "false"; srv = ""; pac = ""
    if (he == 1 || se == 1 || ke == 1 || pe == 1) en = "true"
    if (he == 1 && hh != "") srv = hostport(hh, hp)
    else if (se == 1 && sh != "") srv = hostport(sh, sp)
    else if (ke == 1 && kh != "") srv = hostport(kh, kp)
    if (pe == 1) pac = pu
    gsub(/[[:cntrl:]]/, " ", srv); gsub(/[[:cntrl:]]/, " ", pac)
    print en u substr(srv, 1, 300) u substr(pac, 1, 300)
  }')
EOF
fi
jo network
jo proxy
jb enabled "$PX_EN"
js server "$PX_SRV"
js autoConfigUrl "$PX_PAC"
jc
HOSTS_FILE="$R/etc/hosts"
jo hosts
if [ -f "$HOSTS_FILE" ]; then
  HOSTS_LINES=$(awk -v t="$TAB" '
    { sub(/\r$/, ""); sub(/#.*/, ""); if (NF < 2) next
      ip = $1
      for (i = 2; i <= NF; i++) {
        h = tolower($i)
        if ((ip == "127.0.0.1" || ip == "::1" || ip == "255.255.255.255" || ip == "fe80::1%lo0") &&
            (h == "localhost" || h == "localhost.localdomain" || h == "broadcasthost" || h == "ip6-localhost" || h == "ip6-loopback" || h == "local")) continue
        n++
        if (n <= 50) print ip t $i
      }
    }
    END { print "#total" t n + 0 }' "$HOSTS_FILE" 2>/dev/null)
  HOSTS_TOTAL=$(printf '%s\n' "$HOSTS_LINES" | awk -F'\t' '$1 == "#total" { print $2 }')
  jn total "$HOSTS_TOTAL"
  ja entries
  while IFS="$TAB" read -r H_IP H_HOST; do
    case "$H_IP" in ''|'#total') continue ;; esac
    jo ""; js ip "$H_IP"; js host "$H_HOST"; jc
  done <<EOF
$HOSTS_LINES
EOF
  jac
else
  jn total ""
  ja entries; jac
fi
jc

# Connection in use, Wi-Fi details (no password, no keychain), and DNS servers.
vs_lines() { local l; while IFS= read -r l; do [ -n "$l" ] && vs "$l"; done <<EOF
$1
EOF
}
ACT_IF=$(route -n get default 2>/dev/null | awk '/interface:/ { print $2; exit }')
ACT_NAME=""
if [ -n "$ACT_IF" ]; then
  ACT_PORT=$(networksetup -listallhardwareports 2>/dev/null | awk -v d="$ACT_IF" '/^Hardware Port:/ { p = substr($0, 16) } $1 == "Device:" && $2 == d { print p; exit }')
  case "$ACT_PORT" in
    *Wi-Fi*|*AirPort*|*WiFi*) ACT_NAME="Wi-Fi" ;;
    *Ethernet*) ACT_NAME="Ethernet" ;;
    '') ACT_NAME="$ACT_IF" ;;
    *) ACT_NAME="$ACT_PORT" ;;
  esac
fi
js active "$ACT_NAME"
WIFI_REC=""
if [ "$ACT_NAME" = "Wi-Fi" ]; then
  WIFI_REC=$(system_profiler SPAirPortDataType 2>/dev/null | awk -v u="$US" '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }
    function after(s) { return trim(substr(s, index(s, ":") + 1)) }
    /^ *Current Network Information:/ { if (!done) { inb = 1; hdr = match($0, /[^ ]/); first = 1; found = 1 } ; next }
    inb {
      if ($0 ~ /^[ \t\r]*$/) next
      ind = match($0, /[^ ]/)
      if (ind <= hdr) { inb = 0; done = 1; next }
      line = trim($0)
      if (first) {
        first = 0
        sub(/:$/, "", line)
        if (line != "<redacted>") ssid = line
        next
      }
      v = after(line)
      if (line ~ /^Security:/) sec = v
      else if (line ~ /^PHY Mode:/) phy = v
      else if (line ~ /^Transmit Rate:/) rate = v
      else if (line ~ /^Signal \/ Noise:/) {
        if (match(v, /-?[0-9]+/)) { rssi = substr(v, RSTART, RLENGTH); rest = substr(v, RSTART + RLENGTH)
          if (match(rest, /-?[0-9]+/)) noise = substr(rest, RSTART, RLENGTH) }
      }
      else if (line ~ /^Channel:/) {
        if (match(v, /^[0-9]+/)) ch = substr(v, RSTART, RLENGTH)
        if (match(v, /\([0-9.]+ ?GHz/)) { b = substr(v, RSTART + 1, RLENGTH - 1); sub(/ ?GHz/, "", b); band = b " GHz" }
      }
    }
    END { if (found) print ssid u sec u rssi u noise u ch u band u phy u rate }')
fi
if [ -n "$WIFI_REC" ]; then
  IFS="$US" read -r W_SSID W_SEC W_RSSI W_NOISE W_CH W_BAND W_PHY W_RATE <<EOF
$WIFI_REC
EOF
  W_SIG=""
  case "$W_RSSI" in
    ''|*[!0-9-]*) ;;
    *) W_SIG=$((2 * (W_RSSI + 100))); [ "$W_SIG" -lt 0 ] && W_SIG=0; [ "$W_SIG" -gt 100 ] && W_SIG=100 ;;
  esac
  W_RATE=${W_RATE%%.*}
  jo wifi
  js ssid "$W_SSID"; js security "$W_SEC"; js cipher ""; jn signal "$W_SIG"; jn rssi "$W_RSSI"; jn noise "$W_NOISE"
  js channel "$W_CH"; js band "$W_BAND"; js phy "$W_PHY"; jn rateMbps "$W_RATE"
  jc
else
  _k wifi; OUT="${OUT}null"
fi
_k wifiBlocked; OUT="${OUT}null"

DNS_SERVERS=$(scutil --dns 2>/dev/null | awk '/^resolver #/ { n++ } n == 1 && /nameserver\[[0-9]+\]/ { print $3 }' | awk '!s[$0]++' | head -n 20)
DNS_MANUAL=""
SVCS=$(networksetup -listallnetworkservices 2>/dev/null | sed '1d' | grep -v '^\*')
while IFS= read -r svc; do
  [ -n "$svc" ] || continue
  d=$(networksetup -getdnsservers "$svc" 2>/dev/null </dev/null)
  case "$d" in ''|*"aren't any"*) ;; *) DNS_MANUAL="$DNS_MANUAL$d$NL" ;; esac
done <<EOF
$SVCS
EOF
DNS_MANUAL=$(printf '%s\n' "$DNS_MANUAL" | awk '/^[0-9a-fA-F:.%a-z]+$/ && /[.:]/ && !s[$0]++' | head -n 20)
jo dns
ja servers; vs_lines "$DNS_SERVERS"; jac
ja manual; vs_lines "$DNS_MANUAL"; jac
jc
ja shares; jac
jc

# ------------------------------------------------------------------ backup --

section "Backups"
TM_AUTO=$(pref /Library/Preferences/com.apple.TimeMachine AutoBackup)
TM_DESTS=$(tmutil destinationinfo 2>/dev/null | grep -c '^Name')
TM_LATEST=$(tmutil latestbackup 2>/dev/null | tail -n 1 | sed -n 's/.*\([0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}\)-\([0-9]\{2\}\)\([0-9]\{2\}\)\([0-9]\{2\}\).*/\1T\2:\3:\4/p')
if [ -z "$TM_LATEST" ]; then
  TM_LATEST=$(defaults read /Library/Preferences/com.apple.TimeMachine Destinations 2>/dev/null \
    | awk '/SnapshotDates/ { f = 1; next } f && /\)/ { f = 0 } f' | tail -n 1 \
    | sed -n 's/.*"\([0-9-]*\) \([0-9:]*\) +0000".*/\1T\2Z/p')
fi
if defaults read MobileMeAccounts Accounts 2>/dev/null | grep -q AccountID; then ICLOUD=true; else ICLOUD=false; fi
jo backup
jo timeMachine
js autoBackup "$TM_AUTO"
jn destinations "$TM_DESTS"
js latest "$TM_LATEST"
jc
jb iCloudSignedIn "$ICLOUD"
jc

# ------------------------------------------------------------------ output --

ui_step "Saving"
jo visit
js owner "$OWNER"
js nickname "$NICKNAME"
ja notes
while IFS= read -r e; do [ -n "$e" ] && vs "$e"; done <<EOF
$NOTES
EOF
jac
jc

ja errors
while IFS= read -r e; do [ -n "$e" ] && vs "$e"; done <<EOF
$ERRORS
EOF
jac
jc
SNAPSHOT=$OUT

# A new BEFORE starts a new visit folder; AFTER goes into the latest one.
if [ "$PHASE" = "pre" ] || [ -z "$VISIT" ]; then
  VISIT="$CASE/$NOW_STAMP"
  n=2
  while [ -e "$VISIT" ]; do VISIT="$CASE/$NOW_STAMP ($n)"; n=$((n + 1)); done
fi
NAME=before
[ "$PHASE" = "post" ] && NAME=after
FILE="$VISIT/$NAME.json"
if ! mkdir -p "$VISIT" 2>/dev/null; then
  die "Could not create the folder $VISIT"
fi
if [ -f "$FILE" ]; then
  RP="$VISIT/$NAME (replaced $NOW_STAMP).json"; rn=2
  while [ -e "$RP" ]; do RP="$VISIT/$NAME (replaced $NOW_STAMP $rn).json"; rn=$((rn + 1)); done
  if ! mv "$FILE" "$RP" 2>/dev/null; then
    die "Could not keep the earlier scan ($FILE). Run this again; if it keeps failing, copy that file somewhere safe first."
  fi
fi
if ! printf '%s\n' "$SNAPSHOT" > "$FILE"; then
  die "Could not save the file to $FILE"
fi
printf 'owner=%s\nnickname=%s\n' "$OWNER" "$NICKNAME" > "$CASE/owner.txt" 2>/dev/null

# Keep (BEFORE) or clean up (AFTER) the copy on this Mac.
BACKED_UP=""
if [ "$PHASE" = "pre" ]; then
  if mkdir -p "$BACKUP_DIR" 2>/dev/null && cp "$FILE" "$BACKUP" 2>/dev/null && printf '%s\n' "${VISIT##*/}" > "$BACKUP_VISIT"; then BACKED_UP=1; fi
elif [ "$ON_STICK" = "1" ] && [ -f "$VISIT/before.json" ]; then
  rm -f "$BACKUP" "$BACKUP_VISIT" 2>/dev/null
  rmdir "$BACKUP_DIR" 2>/dev/null
fi

# The visit's report data (write_case_js, above), then its summary for the list of check-ups.
write_visit_files() {
  local v="$1" id b a
  id="${v#"$DATA"/}"
  write_case_js "$v"
  b=""; a=""
  [ -f "$v/before.json" ] && b=$(json_top "$v/before.json" collectedAt)
  [ -f "$v/after.json" ] && a=$(json_top "$v/after.json" collectedAt)
  OUT=""; SEP=""
  jo ""; js id "$id"; js key "$KEY"; js name "$COMPUTER"; js owner "$OWNER"; js nickname "$NICKNAME"
  js platform "macos"; js model "${MARKETING:-$MODEL_ID}"; js os "macOS $OS_VER"; js before "$b"; js after "$a"; jn scans "$SCANS"; jc
  printf '%s\n' "$OUT" | js_safe > "$v/summary.json"
}

write_index() {
  {
    printf 'window.CHECKUP_INDEX = ['
    first=1
    for sf in "$DATA"/*/*/summary.json; do
      [ -f "$sf" ] || continue
      [ "$first" = "1" ] || printf ','
      first=0
      cat "$sf"
    done
    printf '];\n'
  } > "$DATA/index.js"
}

write_visit_files "$VISIT"
[ -n "$RESTORED" ] && [ "$RESTORED" != "$VISIT" ] && write_visit_files "$RESTORED"
write_index

# A short look at what was found, in plain words (the report has the rest): one list for
# the text below and for the check-up window. Tone: good, warn or "" (just a fact).
QK_L=(); QK_V=(); QK_T=()
add_quick() { QK_L[${#QK_L[@]}]=$1; QK_V[${#QK_V[@]}]=$2; QK_T[${#QK_T[@]}]=$3; }
add_quick "macOS" "${OS_VER:-unknown}" ""
if [ -n "$PEND_ERR" ]; then
  if [ "$PEND_ERR" = "skipped" ]; then add_quick "Waiting updates" "Not checked" ""; else add_quick "Waiting updates" "Not checked: $PEND_ERR" ""; fi
elif [ "$PEND_N" -eq 0 ]; then add_quick "Waiting updates" "None" good
elif [ "$PEND_N" -eq 1 ]; then add_quick "Waiting updates" "1 update" warn
else add_quick "Waiting updates" "$PEND_N updates" warn
fi
# FileVault and the firewall in a word, not the tools' own sentences.
case "$FV" in *"is On"*) QFV=On ;; *"Encryption in progress"*) QFV="Turning on" ;; *"is Off"*) QFV=Off ;; *"Decryption in progress"*) QFV="Turning off" ;; *) QFV=unknown ;; esac
case "$FW" in *disabled*|*"State = 0"*) QFW=Off ;; *enabled*|*blocking*|*"State = "[12]*) QFW=On ;; *) QFW=unknown ;; esac
case "$QFV" in On) add_quick "FileVault" "$QFV" good ;; Off) add_quick "FileVault" "$QFV" warn ;; *) add_quick "FileVault" "$QFV" "" ;; esac
case "$QFW" in On) add_quick "Firewall" "$QFW" good ;; Off) add_quick "Firewall" "$QFW" warn ;; *) add_quick "Firewall" "$QFW" "" ;; esac
case "$FREE_KB$VOL_KB" in
  ''|*[!0-9]*) ;;
  *)
    QDT=good
    if [ $((FREE_KB / 1048576)) -lt 15 ] || [ $((FREE_KB * 10)) -lt "$VOL_KB" ]; then QDT=warn; fi
    add_quick "Free disk space" "$((FREE_KB / 1048576)) GB free of $((VOL_KB / 1048576)) GB (${DTYPE:-type unknown})" "$QDT"
    ;;
esac
QERR=$(printf '%s' "$ERRORS" | grep -c .)
[ "$QERR" -gt 0 ] && add_quick "Checks that could not run" "$QERR" ""

echo ""
echo "  Done. Quick look:"
qi=0
while [ "$qi" -lt "${#QK_L[@]}" ]; do
  printf '    %-28s%s\n' "${QK_L[$qi]}:" "${QK_V[$qi]}"
  qi=$((qi + 1))
done
echo ""
echo "  Saved to:"
echo "    $FILE"
if [ "$ON_STICK" = "0" ]; then
  echo ""
  echo "  NOTE: the USB stick could not be written (it may be locked, or formatted NTFS,"
  echo "  which Macs can only read). Everything was saved on this Mac instead, in"
  echo "  Desktop > Check-Up Kit. Copy its Check-Ups folder onto the stick later."
fi
[ -n "$BACKED_UP" ] && echo "  A backup copy is kept on this Mac until the AFTER check-up."
if [ "$UI" = "1" ]; then
  qj=""; qi=0
  while [ "$qi" -lt "${#QK_L[@]}" ]; do
    _esc "${QK_L[$qi]}"; ql=$ESC; _esc "${QK_V[$qi]}"; qv=$ESC; _esc "${QK_T[$qi]}"; qt=$ESC
    qj="${qj:+$qj,}{\"label\":\"$ql\",\"value\":\"$qv\",\"tone\":\"$qt\"}"
    qi=$((qi + 1))
  done
  _esc "$FILE"; qf=$ESC
  _esc "$VISIT/Open report.html"; qp=$ESC
  qs=false; [ "$ON_STICK" = "1" ] && qs=true
  qb=false; [ -n "$BACKED_UP" ] && qb=true
  ui_send "{\"t\":\"done\",\"phase\":\"$PHASE\",\"file\":\"$qf\",\"page\":\"$qp\",\"onStick\":$qs,\"backedUp\":$qb,\"quick\":[$qj]}"
fi
echo ""
if [ "$PHASE" = "pre" ]; then
  echo "  Next: to update or remove apps, run Start Check-Up again and choose 2 = UPDATE."
  echo "  When all your work is done, run it again and choose 3 = AFTER."
else
  echo "  The report compares this with the BEFORE check-up: what changed, and what is still recommended."
  echo "  To see any saved check-up later, open \"Check-Up Reports.html\" on the stick."
fi
echo ""
if [ "$INTERACTIVE" = "1" ] && [ "$NO_OPEN" = "0" ]; then
  if [ "$PHASE" = "pre" ]; then q="Open the BEFORE report now, to see what needs fixing?"; else q="Open the before-and-after report now?"; fi
  ans=""; printf '  %s [Y/n]: ' "$q"; read -r ans
  case "$ans" in
    n|N|no|No|NO) ;;
    *) open "$VISIT/Open report.html" 2>/dev/null || echo "  Open this file to see it: $VISIT/Open report.html" ;;
  esac
  echo ""
fi
