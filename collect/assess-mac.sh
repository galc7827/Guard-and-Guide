#!/bin/bash
#
# Computer Check-Up Kit - macOS assessment (read-only)
#
# Collects facts about this Mac's condition, security settings, updates and
# software. Each Mac gets its own folder in Check-Ups on the USB stick (found
# again by serial number), with one subfolder per visit holding before.json
# and after.json. It changes no settings on the Mac; it only saves its own files.
#
# Usage:  bash assess-mac.sh [pre|post] [options]      (asks if left out)
#   pre | post         before or after you work on the Mac
#   --data DIR         where the Check-Ups folder is (default: on the stick)
#   --owner TEXT       owner's name        --nickname TEXT   e.g. "Pat's laptop"
#   --note TEXT        something you did (repeat for more)
#   --quick            skip the online software update check
#   --no-open          don't offer to open the report
#
# Works on OS X 10.9 Mavericks and later: bash 3.2 and built-in tools only.
# No administrator password needed.

CHECKUP_VERSION="1.3.0"

PHASE=""
DATA=""
QUICK=0
NO_OPEN=0
OWNER=""
NICKNAME=""
NOTES=""
while [ $# -gt 0 ]; do
  case "$1" in
    pre|post) PHASE="$1" ;;
    --phase) shift; PHASE="$1" ;;
    --data|--out) shift; DATA="$1" ;;
    --owner) shift; OWNER="$1" ;;
    --nickname) shift; NICKNAME="$1" ;;
    --note) shift; NOTES="$NOTES$1
" ;;
    --quick|--skip-updates) QUICK=1 ;;
    --no-open) NO_OPEN=1 ;;
    -h|--help) sed -n '3,19p' "$0"; exit 0 ;;
  esac
  shift
done
INTERACTIVE=0
[ -z "$PHASE" ] && INTERACTIVE=1

# Test hooks (leave unset in real use).
R="${CHECKUP_ROOT:-}"
PLISTBUDDY="${CHECKUP_PLISTBUDDY:-/usr/libexec/PlistBuddy}"
SOCKETFILTERFW="${CHECKUP_SOCKETFILTERFW:-/usr/libexec/ApplicationFirewall/socketfilterfw}"
UPDATE_TIMEOUT="${CHECKUP_UPDATE_TIMEOUT:-240}"
BACKUP_DIR="${CHECKUP_BACKUP_DIR:-/Users/Shared/Check-Up Kit}"

# ----------------------------------------------------------------- helpers --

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

section() { printf '  - %s\n' "$1"; }

# Scratch folder for icon conversion; removed on exit.
TMPD=$(mktemp -d "${TMPDIR:-/tmp}/checkup.XXXXXX" 2>/dev/null)
trap 'rm -rf "$TMPD" 2>/dev/null' EXIT
trap 'exit 130' INT TERM

# png_uri FILE SIZE MAXLEN: convert an image to a PNG data URI in $PNG_URI (empty on any failure).
PNG_URI=""
png_uri() {
  PNG_URI=""
  [ -n "$TMPD" ] && [ -d "$TMPD" ] && [ -f "$1" ] || return 1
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
    cp "$KIT_DIR/Check-Up Reports.html" "$FALLBACK/" 2>/dev/null
    cp "$KIT_DIR"/app/*.js "$KIT_DIR"/app/*.html "$FALLBACK/app/" 2>/dev/null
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
VISIT=$(latest_visit)

read_kv() { [ -f "$1" ] && sed -n "s/^$2=//p" "$1" | head -n 1; }
[ -n "$OWNER" ] || OWNER=$(read_kv "$CASE/owner.txt" owner)
[ -n "$NICKNAME" ] || NICKNAME=$(read_kv "$CASE/owner.txt" nickname)

echo ""
echo "  Computer Check-Up Kit - Mac check-up"
echo "  This only reads information. It does not change any settings."
echo ""

if [ "$PHASE" != "pre" ] && [ "$PHASE" != "post" ]; then
  def=1
  if [ -n "$VISIT" ]; then
    vn=${VISIT##*/}; vt=${vn#* }; vt=${vt%% *}
    echo "  Found this Mac's BEFORE check-up from ${vn%% *} at ${vt%??}:${vt#??}."
    [ -n "$RESTORED" ] && echo "  (It was missing from the stick, so it was restored from the copy kept on this Mac.)"
    def=2
  else
    echo "  This Mac has no earlier check-up on this stick."
  fi
  echo ""
  echo "  1 = BEFORE  (you have not worked on this Mac yet; starts a new check-up)"
  echo "  2 = AFTER   (you have finished your work)"
  printf '  Which is this? [default %s]: ' "$def"
  ans=""
  read -r ans
  [ -n "$ans" ] || ans=$def
  if [ "$ans" = "2" ]; then PHASE=post; else PHASE=pre; fi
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
OWNER=$(printf '%s' "$OWNER" | tr -d '\r\n')
NICKNAME=$(printf '%s' "$NICKNAME" | tr -d '\r\n')

echo ""
echo "  Collecting ($(printf '%s' "$PHASE" | sed 's/pre/BEFORE/;s/post/AFTER/') check-up)..."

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
jo os
js name "$(sw_vers -productName 2>/dev/null)"
js version "$OS_VER"
js build "$(sw_vers -buildVersion 2>/dev/null)"
js installDate "$(epoch_iso "$(file_mtime "$R/var/db/.AppleSetupDone")")"
js lastBoot "$(epoch_iso "$BOOT_EPOCH")"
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
else
  printf '  - Asking Apple for waiting updates (can take a few minutes)'
  TMPF=$(mktemp "${TMPDIR:-/tmp}/checkup.XXXXXX")
  run_limited "$UPDATE_TIMEOUT" "$TMPF" softwareupdate -l
  RC=$?
  echo ""
  SU=$(cat "$TMPF" 2>/dev/null)
  rm -f "$TMPF"
  if [ "$RC" = "124" ]; then
    jb scanned false; js scanError "Timed out asking Apple for updates"; ja pending; jac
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
          if [ -n "$LABEL" ]; then
            T=$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/^Title: //')
            jo ""; js label "$LABEL"; js title "$T"
            case "$T" in *[Rr]estart*) jb restart true ;; *) jb restart false ;; esac
            jc
            LABEL=""
          fi
          ;;
      esac
    done <<EOF
$SU
EOF
    if [ -n "$LABEL" ]; then jo ""; js label "$LABEL"; js title "$LABEL"; jc; fi
    jac
  else
    jb scanned false
    js scanError "$(printf '%s\n' "$SU" | grep -v '^[[:space:]]*$' | tail -n 1)"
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
  echo "  Could not create the folder $VISIT"
  exit 1
fi
[ -f "$FILE" ] && mv "$FILE" "$VISIT/$NAME (replaced $NOW_STAMP).json" 2>/dev/null
if ! printf '%s\n' "$SNAPSHOT" > "$FILE"; then
  echo "  Could not save the file to $FILE"
  exit 1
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

# Files the report page reads: this visit's data, a summary for the list, and the list itself.
js_safe() { LC_ALL=C sed -e "s/$(printf '\342\200\250')/\\\\u2028/g" -e "s/$(printf '\342\200\251')/\\\\u2029/g"; }
json_top() { sed -n "s/.*\"$2\": *\"\\([^\"]*\\)\".*/\\1/p" "$1" 2>/dev/null | head -n 1; }

write_visit_files() {
  local v="$1" id b a
  id="${v#"$DATA"/}"
  _esc "$id"
  {
    printf 'window.CHECKUP_CASE = {"id":"%s","before":' "$ESC"
    if [ -f "$v/before.json" ]; then cat "$v/before.json"; else printf 'null'; fi
    printf ',"after":'
    if [ -f "$v/after.json" ]; then cat "$v/after.json"; else printf 'null'; fi
    printf '};\n'
  } | js_safe > "$v/checkup-data.js"
  [ -f "$TEMPLATE" ] && cp "$TEMPLATE" "$v/Open report.html" 2>/dev/null
  b=""; a=""
  [ -f "$v/before.json" ] && b=$(json_top "$v/before.json" collectedAt)
  [ -f "$v/after.json" ] && a=$(json_top "$v/after.json" collectedAt)
  OUT=""; SEP=""
  jo ""; js id "$id"; js key "$KEY"; js name "$COMPUTER"; js owner "$OWNER"; js nickname "$NICKNAME"
  js platform "macos"; js model "${MARKETING:-$MODEL_ID}"; js os "macOS $OS_VER"; js before "$b"; js after "$a"; jc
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

echo ""
echo "  Done. Quick look:"
echo "    macOS:        $OS_VER ($(sw_vers -buildVersion 2>/dev/null)) on $MODEL_ID"
echo "    FileVault:    ${FV:-unknown}"
echo "    Firewall:     ${FW:-unknown}"
if [ -n "$FREE_KB" ] && [ -n "$VOL_KB" ]; then
  echo "    Disk:         $((FREE_KB / 1048576)) GB free of $((VOL_KB / 1048576)) GB (${DTYPE:-type unknown})"
fi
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
echo ""
if [ "$PHASE" = "pre" ]; then
  echo "  Next: do your work, then run Start Check-Up again and choose AFTER."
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
