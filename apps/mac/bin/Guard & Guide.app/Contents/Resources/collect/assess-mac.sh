#!/bin/bash
#
# Guard & Guide for Mac: the check of this Mac (it only reads; it changes no setting)
#
# Collects facts about this Mac's condition, security settings, updates and software, and saves
# them as one JSON file. The Guard & Guide app runs this through qac-check.sh and reads the
# progress lines it prints.
#
# Usage:  bash assess-mac.sh --scan-file FILE [--quick]
#   --scan-file FILE   where the check is saved (JSON)
#   --quick            skip the online look for system updates
#
# Progress: each step is one line "@@QAC@@" and a JSON object, on file 3 (what is said on the
# screen goes nowhere): {"t":"start","total":N}, {"t":"step","name":"..."} for each step,
# {"t":"done","file":"..."} when the check is saved, or {"t":"fatal","message":"..."} if it
# cannot be.
#
# Works on macOS 10.12 and later: bash 3.2 and built-in tools only. No administrator
# password needed.

QAC_CORE_VERSION="2.8.4"

QUICK=0
SCAN_FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --scan-file) shift; SCAN_FILE="${1:-}" ;;
    --quick) QUICK=1 ;;
    -h|--help) sed -n '3,20p' "$0"; exit 0 ;;
  esac
  [ $# -gt 0 ] && shift
done
if [ -z "$SCAN_FILE" ]; then
  echo "Usage: bash assess-mac.sh --scan-file FILE [--quick]" >&2
  exit 2
fi
# Everything said on the screen is dropped; the progress lines go to file 3.
exec 3>&1 1>/dev/null

# Test hooks (leave unset in real use).
R="${QAC_ROOT:-}"
PLISTBUDDY="${QAC_PLISTBUDDY:-/usr/libexec/PlistBuddy}"
SOCKETFILTERFW="${QAC_SOCKETFILTERFW:-/usr/libexec/ApplicationFirewall/socketfilterfw}"
UPDATE_TIMEOUT="${QAC_UPDATE_TIMEOUT:-240}"
# A local copy of Homebrew's public app list instead of downloading it ("none" skips it).
INDEX_FILE="${QAC_INDEX_FILE:-}"
# The page asked whether there is internet: Apple's own "are you online" page says "Success".
NET_URL="${QAC_NET_URL:-http://captive.apple.com/hotspot-detect.html}"

# ----------------------------------------------------------------- helpers --

# Whether the internet can be reached (5 seconds at most). Without curl, say yes. Where it can only be reached
# through the web proxy of the network settings, curl and Homebrew are told of it: they do not look there.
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

# Progress for the app: one line per event on file 3, "@@QAC@@" and a JSON object.
ui_send() { printf '@@QAC@@%s\n' "$1" >&3; return 0; }
ui_step() { _esc "$1"; ui_send "{\"t\":\"step\",\"name\":\"$ESC\"}"; }
# die TEXT: say why the check could not be saved, and stop.
die() { _esc "$1"; ui_send "{\"t\":\"fatal\",\"message\":\"$ESC\"}"; exit 1; }

section() { ui_step "$1"; }

# Scratch folder (icon conversion and the like); removed on exit. The app gives it one inside
# its own run folder (QAC_SCRATCH).
TMPD=$(mktemp -d "${QAC_SCRATCH:-${TMPDIR:-/tmp}}/qac-check.XXXXXX" 2>/dev/null)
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
NOW_ISO=$(date -u "+%Y-%m-%dT%H:%M:%SZ")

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

# jxa_check: can JavaScript for Automation start here (mac-update/jxa-check.js)? Most of the Mac
# side uses it. Sets JXA to ok, mobiledevice (Apple's part for iPhones and iPads, MobileDevice,
# was made for a newer macOS, and it stops JavaScript for Automation from loading) or broken,
# and JXA_SAID to the first line osascript printed then. JXA stays empty on OS X 10.9 and
# earlier, which do not have it.
JXA=""; JXA_SAID=""; JXA_DONE=""
jxa_ok() { jxa_check; [ "$JXA" = ok ]; }
jxa_bad() { jxa_check; [ "$JXA" = mobiledevice ] || [ "$JXA" = broken ]; }
# The JavaScript here (mac-update/helper.js, mac-update/extensions.js) runs under JavaScript for
# Automation. In the Guard & Guide app its own JavaScriptCore runs it instead (QAC_JS_HOST,
# the app's program with --run-js), which also works where JXA cannot start.
JS_HOST=""
if [ -n "${QAC_JS_HOST:-}" ] && [ -x "$QAC_JS_HOST" ] && [ "$("$QAC_JS_HOST" --run-js check 2>/dev/null < /dev/null)" = "ok" ]; then
  JS_HOST=$QAC_JS_HOST
fi
js_ok() { [ -n "$JS_HOST" ] || { command -v osascript >/dev/null 2>&1 && ! jxa_bad; }; }
# run_js helper|extensions ARGS...
run_js() {
  local n="$1"; shift
  if [ -n "$JS_HOST" ]; then "$JS_HOST" --run-js "$n" "$@"
  else osascript -l JavaScript "$SCRIPT_DIR/mac-update/$n.js" "$@"; fi
}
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

# The steps are the section lines below, plus the saving.
ui_send "{\"t\":\"start\",\"total\":$(( $(grep -c '^section "' "$0") + 2 ))}"

OS_VER=$(sw_vers -productVersion 2>/dev/null)
OS_MAJOR=${OS_VER%%.*}
OS_REST=${OS_VER#*.}
OS_MINOR=${OS_REST%%.*}
case "$OS_MINOR" in ''|*[!0-9]*) OS_MINOR=0 ;; esac
PRE_CATALINA=0
if [ "$OS_MAJOR" = "10" ] && [ "$OS_MINOR" -lt 15 ]; then PRE_CATALINA=1; fi

jo ""
js schema "checkup/1"
jo collector; js name "assess-mac.sh"; js version "$QAC_CORE_VERSION"; jc
js phase "pre"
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
# This Mac's own name in these settings, by the last characters of its serial number: the names of the
# Macs a person had before come along to a new one (Migration Assistant).
MARKETING=$(defaults read com.apple.SystemProfiler "CPU Names" 2>/dev/null | awk -F' = ' -v s="${SERIAL:8}" '
  { k = $1; gsub(/[ \t"]/, "", k) }
  s != "" && index(k, s "-") == 1 { v = $2; sub(/;$/, "", v); gsub(/"/, "", v); print v; exit }')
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
js serial "$SERIAL"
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
PHYS="$PARENT"
CS_DISKS=""
# APFS names the real disks the startup disk is on: one, or the two of a Fusion Drive.
PSTORE=$(printf '%s\n' "$DI" | awk '
  /<key>APFSPhysicalStore<\/key>/ { f = 1 }
  f && match($0, /<string>disk[0-9]+/) { d = substr($0, RSTART + 8, RLENGTH - 8); f = 0; if (!s[d]++) print d }')
if [ -n "$PSTORE" ]; then
  PHYS=${PSTORE%%"$NL"*}
  [ "$PHYS" = "$PSTORE" ] || CS_DISKS="$PSTORE"
# Core Storage (FileVault on Mac OS X 10.12 and earlier, Fusion Drives, some 10.13 hard disks):
# the startup disk is a virtual one with no health status. The real disks are the ones it is
# built on, which "diskutil list" names ("Logical Volume on disk0s2, disk1s2") and "diskutil info"
# lists under "PV UUID".
elif [ -n "$PARENT" ]; then
  CS_DISKS=$(diskutil list "$PARENT" 2>/dev/null | sed -n 's/^.*Logical Volume on \(disk[0-9].*\)$/\1/p' | head -n 1 | tr ',' '\n')
  [ -n "$CS_DISKS" ] || CS_DISKS=$(diskutil info "$PARENT" 2>/dev/null | awk '
      /PV UUID/ { f = 1 }
      f { if (match($0, /\(disk[0-9]+s[0-9]+\)/)) print substr($0, RSTART + 1, RLENGTH - 2); else if ($0 !~ /PV UUID/) f = 0 }')
  CS_DISKS=$(printf '%s\n' "$CS_DISKS" | sed 's/[[:space:]]//g; s/s[0-9][0-9]*$//' | grep '^disk[0-9][0-9]*$' | grep -vx "$PARENT" | awk '!s[$0]++' | head -n 4)
fi
DW=""
SSD=""; SMART=""; DNAME=""; DBUS=""; DBYTES=""
if [ -n "$CS_DISKS" ]; then
  # Health: failing if any disk is; verified only if every disk is. Type: SSD only if every
  # disk is one (a Fusion Drive includes a hard disk).
  CS_N=0; CS_ALLSSD=true; CS_ANYHDD=false; CS_FAIL=""; CS_OTHER=""; CS_ALLOK=true; CS_BYTES=0
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    x=$(diskutil info -plist "$d" 2>/dev/null)
    [ -n "$x" ] || continue
    CS_N=$((CS_N + 1))
    if [ -z "$DW" ]; then DW="$x"; DNAME=$(pkey "$x" MediaName); DBUS=$(pkey "$x" BusProtocol); fi
    case "$(pkey "$x" SolidState)" in true) ;; false) CS_ALLSSD=false; CS_ANYHDD=true ;; *) CS_ALLSSD=false ;; esac
    h=$(pkey "$x" SMARTStatus)
    case "$h" in
      Verified) ;;
      *[Ff]ail*) CS_ALLOK=false; [ -n "$CS_FAIL" ] || CS_FAIL="$h" ;;
      *) CS_ALLOK=false; [ -n "$CS_OTHER" ] || CS_OTHER="$h" ;;
    esac
    b=$(pkey "$x" TotalSize)
    case "$b" in ''|*[!0-9]*) ;; *) CS_BYTES=$(awk -v a="$CS_BYTES" -v b="$b" 'BEGIN { printf "%.0f", a + b }') ;; esac
  done <<EOF
$CS_DISKS
EOF
  if [ "$CS_N" -gt 0 ]; then
    if [ -n "$CS_FAIL" ]; then SMART="$CS_FAIL"; elif [ "$CS_ALLOK" = true ]; then SMART=Verified; else SMART="$CS_OTHER"; fi
    if [ "$CS_ALLSSD" = true ]; then SSD=true; elif [ "$CS_ANYHDD" = true ]; then SSD=false; fi
    [ "$CS_N" -gt 1 ] && DNAME="Fusion Drive"
    [ "$CS_BYTES" != 0 ] && DBYTES="$CS_BYTES"
  fi
fi
if [ -z "$DW" ]; then
  [ -n "$PHYS" ] && DW=$(diskutil info -plist "$PHYS" 2>/dev/null)
  SSD=$(pkey "$DW" SolidState)
  SMART=$(pkey "$DW" SMARTStatus)
  DNAME=$(pkey "$DW" MediaName)
  DBUS=$(pkey "$DW" BusProtocol)
  DBYTES=$(pkey "$DW" TotalSize)
fi
[ -n "$SSD" ] || SSD=$(pkey "$DI" SolidState)
[ -n "$SMART" ] || SMART=$(pkey "$DI" SMARTStatus)
DF=$(df -Pk / 2>/dev/null | awk 'NR == 2 { print $2 " " $4 }')
VOL_KB=${DF% *}
FREE_KB=${DF#* }
case "$SSD" in true) DTYPE=SSD ;; false) DTYPE=HDD ;; *) DTYPE="" ;; esac
[ -n "$DI" ] || adderr "Storage: diskutil gave no details"

jo storage
jo system
js name "$DNAME"
js type "$DTYPE"
js health "$SMART"
js fileSystem "$(pkey "$DI" FilesystemName)"
js bus "$DBUS"
jn diskBytes "$DBYTES"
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
  TMPF=$(mktemp "${TMPD:-${TMPDIR:-/tmp}}/qac-check.XXXXXX")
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
    # (Apple writes a version of just a space for some updates, such as Device Support Update.)
    case "$E_VER" in *[![:space:]]*) ;; *) E_VER="" ;; esac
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
js loginHistorySince "$(to_iso "$(last -y _qac_no_user 2>/dev/null | sed -n 's/^wtmp begins //p' | head -1)")"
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
EXT_USER="${QAC_USER:-$(id -un 2>/dev/null)}"
EXT_OUT="$TMPD/ext.txt"
EXT_ARGS=()
AS="$HOME/Library/Application Support"
for pair in "Google Chrome|Google/Chrome" "Microsoft Edge|Microsoft Edge" "Brave|BraveSoftware/Brave-Browser"; do
  [ -d "$AS/${pair#*|}" ] && EXT_ARGS[${#EXT_ARGS[@]}]="chromium" && EXT_ARGS[${#EXT_ARGS[@]}]="${pair%%|*}" && EXT_ARGS[${#EXT_ARGS[@]}]="$AS/${pair#*|}"
done
[ -d "$AS/Firefox/Profiles" ] && EXT_ARGS[${#EXT_ARGS[@]}]="firefox" && EXT_ARGS[${#EXT_ARGS[@]}]="Mozilla Firefox" && EXT_ARGS[${#EXT_ARGS[@]}]="$AS/Firefox/Profiles"
[ -n "$TMPD" ] && [ -d "$TMPD" ] && : > "$EXT_OUT" 2>/dev/null
if [ ${#EXT_ARGS[@]} -gt 0 ] && [ -z "$JS_HOST" ] && jxa_bad; then
  adderr "Browser extensions: not read, because a part of macOS that this check uses does not start (see Damaged parts of macOS)"
elif [ ${#EXT_ARGS[@]} -gt 0 ] && [ -n "$TMPD" ] && [ -d "$TMPD" ] && js_ok; then
  # One quick attempt with a time limit; the program only reads a few small files.
  # (Not through run_js: EXT_PID must be the reader itself, so that it can be stopped.)
  if [ -n "$JS_HOST" ]; then "$JS_HOST" --run-js extensions "${EXT_ARGS[@]}" > "$EXT_OUT" 2>/dev/null </dev/null &
  else osascript -l JavaScript "$SCRIPT_DIR/mac-update/extensions.js" "${EXT_ARGS[@]}" > "$EXT_OUT" 2>/dev/null </dev/null &
  fi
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
# check and the update step say the same. Nothing is installed or upgraded here.
section "Program updates"
BREW=""
for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  if [ -x "$R$b" ]; then BREW="$R$b"; break; fi
done
# Only an administrator (group 80) may change the apps in Applications: for anyone else Homebrew counts as not
# there, as in update-mac.sh.
case " $(id -G 2>/dev/null) " in "  "|*" 80 "*) ;; *) BREW="" ;; esac
AU_BREW=none      # none, skipped, root, done, timeout
AU_INDEX=failed   # skipped, ok, failed
BREW_JSON="-"
IDX_JSON="-"
if [ "$QUICK" = "1" ] || ! js_ok || [ "$OFFLINE" = "1" ]; then
  # (Without internet there is nothing to ask. Where no JavaScript can run (JavaScript for Automation
  # does not start, and the QAC app's own engine is not there), nothing could read the answers.)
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
AU_OK=""; AU_B=0; AU_I=0; AU_N=0
AU_TXT="$TMPD/app-updates.txt"
if [ "$BREW_JSON$IDX_JSON" != "--" ] && js_ok; then
  printf '[%s]\n' "$APPS_UPD" > "$TMPD/apps.json"
  run_js helper -o "$AU_TXT" appupdates "$TMPD/apps.json" "$IDX_JSON" "$OS_VER" "$BREW_JSON" "$ARCH" "$SCRIPT_DIR/rules.json" > /dev/null 2>&1 < /dev/null
  [ -f "$AU_TXT" ] && IFS="$US" read -r AU_OK AU_B AU_I AU_N < "$AU_TXT"
fi
[ "$AU_OK" = "OK" ] || { AU_B=0; AU_I=0; }
# Which answered: Homebrew (it names what it installed), else the public list alone.
AU_TOOL=index
[ "$AU_B" = "1" ] && AU_TOOL=homebrew
AU_WHY=""; AU_DETAIL=""
if [ "$AU_B" != "1" ] && [ "$AU_I" != "1" ]; then
  if [ "$QUICK" = "1" ]; then AU_WHY=skipped
  elif ! js_ok; then AU_WHY=parts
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
  # An app that two entries of the list fit, or (macOS 10.15 and older) one whose newest version may not run here.
  [ "${AU_N:-0}" = "0" ] || AU_DETAIL="${AU_DETAIL:+$AU_DETAIL; }some programs could not be compared with their newest version"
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
    # (Not [[:cntrl:]]: the awk of macOS 10.12 matches it between every two characters.)
    gsub(/[\001-\037\177]/, " ", srv); gsub(/[\001-\037\177]/, " ", pac)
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
        # Lines that send a website somewhere else are kept first (up to 50 lines in all): a long list of blocked
        # websites (127.x, 0.0.0.0), of devices at home or of a private network (100.64 to 100.127, Tailscale) must
        # not hide one (as Assess-Windows.ps1).
        if (tolower(ip) !~ /^(127\.|0\.0\.0\.0$|::1?$|10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|169\.254\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|fe80:|f[cd][0-9a-f][0-9a-f]:)/) { if (++a <= 50) print ip t $i }
        else if (m < 50) near[++m] = ip t $i
      }
    }
    END { for (i = 1; i <= m && a + i <= 50; i++) print near[i]; print "#total" t n + 0 }' "$HOSTS_FILE" 2>/dev/null)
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
ACT_NAME="$ACT_IF"
PORTS=$(networksetup -listallhardwareports 2>/dev/null | awk '/^Hardware Port:/ { p = substr($0, 16) } $1 == "Device:" { print $2 " " p }')
# With a VPN this is the VPN's own (utun4): the connection under it is the Wi-Fi, or else another port, that
# has an address.
case "$ACT_IF" in
  utun*|ipsec*|ppp*)
    ACT_NAME="a VPN"
    for d in $(printf '%s\n' "$PORTS" | awk '/Wi-Fi|AirPort|WiFi/ { print $1 }') $(printf '%s\n' "$PORTS" | awk '{ print $1 }'); do
      if [ -n "$(ipconfig getifaddr "$d" 2>/dev/null)" ]; then ACT_IF="$d"; break; fi
    done ;;
esac
ACT_PORT=$(printf '%s\n' "$PORTS" | awk -v d="$ACT_IF" '$1 == d { print substr($0, length($1) + 2); exit }')
case "$ACT_PORT" in
  '') ;;
  *Wi-Fi*|*AirPort*|*WiFi*) ACT_NAME="Wi-Fi" ;;
  *Ethernet*) ACT_NAME="Ethernet" ;;
  *) ACT_NAME="$ACT_PORT" ;;
esac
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
# Typed in by hand, only of the connections in use: addresses stay behind on the others (as Assess-Windows.ps1).
# Each line: the device and the name of its service, without those that are switched off (*) or have no device.
SVCS=$(networksetup -listnetworkserviceorder 2>/dev/null | awk '
  /^\(([0-9]+|\*)\) / { s = (/^\(\*/ ? "" : substr($0, index($0, ") ") + 2)); next }
  /, Device: [^)]/ && s != "" { sub(/.*, Device: /, ""); sub(/\)$/, ""); print $0 " " s }')
while read -r dev svc; do
  [ -n "$svc" ] && [ -n "$(ipconfig getifaddr "$dev" 2>/dev/null </dev/null)" ] || continue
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
# From macOS 10.14, tmutil's backup list and Time Machine's settings file need Full Disk Access,
# which this check does not have. Then the date of the last backup cannot be read, which is not
# the same as "no recent backup": dateUnreadable says so.
TM_DENIED=false
tm_denied() { case "$1" in *"Full Disk Access"*|*"not permitted"*|*"privileges"*) TM_DENIED=true ;; esac; }
TM_DI=$(tmutil destinationinfo 2>&1)
tm_denied "$TM_DI"
TM_DESTS=$(printf '%s\n' "$TM_DI" | grep -c '^Name')
TM_LB=$(tmutil latestbackup 2>&1)
tm_denied "$TM_LB"
TM_LATEST=$(printf '%s\n' "$TM_LB" | sed -n 's/.*\([0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}\)-\([0-9]\{2\}\)\([0-9]\{2\}\)\([0-9]\{2\}\).*/\1T\2:\3:\4/p' | tail -n 1)
if [ -z "$TM_LATEST" ]; then
  # (Each backup disk has a list of its own: the newest date of all of them.)
  TM_LATEST=$(defaults read /Library/Preferences/com.apple.TimeMachine Destinations 2>/dev/null \
    | awk '/SnapshotDates/ { f = 1; next } f && /\)/ { f = 0 } f' \
    | sed -n 's/.*"\([0-9-]*\) \([0-9:]*\) +0000".*/\1T\2Z/p' | sort | tail -n 1)
fi
# The settings file is there but cannot be opened: blocked by macOS privacy protection.
TM_PLIST="$R/Library/Preferences/com.apple.TimeMachine.plist"
if [ -e "$TM_PLIST" ] && ! head -c 1 "$TM_PLIST" >/dev/null 2>&1; then TM_DENIED=true; fi
TM_UNREADABLE=false
[ -z "$TM_LATEST" ] && [ "$TM_DENIED" = true ] && TM_UNREADABLE=true
if defaults read MobileMeAccounts Accounts 2>/dev/null | grep -q AccountID; then ICLOUD=true; else ICLOUD=false; fi
jo backup
jo timeMachine
js autoBackup "$TM_AUTO"
jn destinations "$TM_DESTS"
js latest "$TM_LATEST"
jb dateUnreadable "$TM_UNREADABLE"
jc
jb iCloudSignedIn "$ICLOUD"
jc
# ------------------------------------------------------------------ output --

ui_step "Saving"
# An empty record, so that every saved check has the same shape as the earlier ones.
jo visit
js owner ""
js nickname ""
ja notes
jac
jc

ja errors
while IFS= read -r e; do [ -n "$e" ] && vs "$e"; done <<EOF
$ERRORS
EOF
jac
jc
SNAPSHOT=$OUT

if ! printf '%s\n' "$SNAPSHOT" > "$SCAN_FILE"; then
  die "Could not save the check."
fi
_esc "$SCAN_FILE"
ui_send "{\"t\":\"done\",\"file\":\"$ESC\"}"
