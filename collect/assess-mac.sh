#!/bin/bash
#
# Computer Check-Up Kit - macOS assessment (read-only)
#
# Collects facts about this Mac's condition, security settings, updates and
# software, and saves them as a JSON file for the Report Builder
# (app/report-builder.html). It makes NO changes to the Mac.
#
# Usage:  bash assess-mac.sh [pre|post] [--out DIR] [--quick]
#   pre | post   before or after you work on the Mac (asked if left out)
#   --out DIR    where to save (default: "reports" next to this script)
#   --quick      skip the online software update check
#
# Works on OS X 10.9 Mavericks and later: bash 3.2 and built-in tools only.
# No administrator password needed.

CHECKUP_VERSION="1.0.0"

PHASE=""
OUTDIR=""
QUICK=0
while [ $# -gt 0 ]; do
  case "$1" in
    pre|post) PHASE="$1" ;;
    --phase) shift; PHASE="$1" ;;
    --out) shift; OUTDIR="$1" ;;
    --quick|--skip-updates) QUICK=1 ;;
    -h|--help) sed -n '3,15p' "$0"; exit 0 ;;
  esac
  shift
done

# Test hooks (leave unset in real use).
R="${CHECKUP_ROOT:-}"
PLISTBUDDY="${CHECKUP_PLISTBUDDY:-/usr/libexec/PlistBuddy}"
SOCKETFILTERFW="${CHECKUP_SOCKETFILTERFW:-/usr/libexec/ApplicationFirewall/socketfilterfw}"
UPDATE_TIMEOUT="${CHECKUP_UPDATE_TIMEOUT:-240}"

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

# ------------------------------------------------------------------- setup --

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
[ -n "$OUTDIR" ] || OUTDIR="$SCRIPT_DIR/reports"
mkdir -p "$OUTDIR" 2>/dev/null
if ! ( : > "$OUTDIR/.write-test" ) 2>/dev/null; then OUTDIR="$HOME/Desktop"; fi
rm -f "$OUTDIR/.write-test" 2>/dev/null

COMPUTER=$(scutil --get ComputerName 2>/dev/null)
[ -n "$COMPUTER" ] || COMPUTER=$(hostname 2>/dev/null)
SAFE=$(printf '%s' "$COMPUTER" | tr -c 'A-Za-z0-9_-' '_')

echo ""
echo "  Computer Check-Up Kit - Mac assessment"
echo "  This only reads information. It does not change anything."
echo ""

if [ "$PHASE" != "pre" ] && [ "$PHASE" != "post" ]; then
  def=1
  if ls "$OUTDIR/$SAFE-pre-"*.json >/dev/null 2>&1; then def=2; fi
  echo "  1 = BEFORE  (you have not worked on this Mac yet)"
  echo "  2 = AFTER   (you have finished your work)"
  printf '  Which assessment is this? [default %s]: ' "$def"
  ans=""
  read -r ans
  [ -n "$ans" ] || ans=$def
  if [ "$ans" = "2" ]; then PHASE=post; else PHASE=pre; fi
fi

echo ""
echo "  Collecting ($PHASE assessment)..."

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
js collectedAt "$(date -u "+%Y-%m-%dT%H:%M:%SZ")"
if [ "$(id -u)" = "0" ]; then jb elevated true; else jb elevated false; fi

# ---------------------------------------------------------------- hardware --

section "Computer"
HW=$(system_profiler -xml SPHardwareDataType 2>/dev/null)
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
case "$MODEL_ID" in MacBook*) CHASSIS=laptop ;; *) CHASSIS=desktop ;; esac

jo device
js computerName "$COMPUTER"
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
  N=$("$PLISTBUDDY" -c "Print" "$IH" 2>/dev/null | grep -c '^    Dict {')
  i=$((N - 1))
  STOP=$((N - 60))
  [ "$STOP" -lt 0 ] && STOP=0
  while [ "$i" -ge "$STOP" ]; do
    ENTRY=$("$PLISTBUDDY" -c "Print :$i" "$IH" 2>/dev/null)
    i=$((i - 1))
    [ -n "$ENTRY" ] || continue
    IFS="$TAB" read -r E_NAME E_VER E_DATE E_PROC E_TYPE <<EOF
$(printf '%s\n' "$ENTRY" | awk -v t="$TAB" '
  /^    displayName = / { n = substr($0, index($0, "= ") + 2) }
  /^    displayVersion = / { v = substr($0, index($0, "= ") + 2) }
  /^    date = / { d = substr($0, index($0, "= ") + 2) }
  /^    processName = / { p = substr($0, index($0, "= ") + 2) }
  /^    contentType = / { c = substr($0, index($0, "= ") + 2) }
  END { gsub(t, " ", n); gsub(t, " ", v); gsub(t, " ", d); gsub(t, " ", p); gsub(t, " ", c)
        if (n == "") n = "-"; if (v == "") v = "-"; if (d == "") d = "-"; if (p == "") p = "-"; if (c == "") c = "-"; print n t v t d t p t c }')
EOF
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
  done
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

if nvram fmm-mobileme-token-FMM >/dev/null 2>&1; then jb findMy true; else jb findMy ""; fi
MDM=$(profiles status -type enrollment 2>/dev/null | awk -F': ' '/MDM enrollment/ { print $2; exit }')
js mdmEnrollment "$MDM"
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
  jc
done
jac

# ---------------------------------------------------------------- software --

section "Installed apps"
BROWSERS=""
jo software
ja apps
for app in "$R"/Applications/*.app "$R"/Applications/*/*.app "$HOME"/Applications/*.app; do
  [ -d "$app" ] || continue
  INFO=$(defaults read "$app/Contents/Info" 2>/dev/null)
  IFS='|' read -r A_VER A_ID A_EXE <<EOF
$(printf '%s\n' "$INFO" | awk '
  function val(s) { sub(/^[^=]*= /, "", s); sub(/;[ \t]*$/, "", s); gsub(/^"|"$/, "", s); gsub(/\|/, "/", s); return s }
  /^    CFBundleShortVersionString = / { v = val($0) }
  /^    CFBundleVersion = / { bv = val($0) }
  /^    CFBundleIdentifier = / { id = val($0) }
  /^    CFBundleExecutable = / { ex = val($0) }
  END { if (v == "") v = bv; print v "|" id "|" ex }')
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
  jo ""
  js name "$NAME"
  js version "$A_VER"
  js bundleId "$A_ID"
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

ja errors
while IFS= read -r e; do [ -n "$e" ] && vs "$e"; done <<EOF
$ERRORS
EOF
jac
jc

FILE="$OUTDIR/$SAFE-$PHASE-$(date "+%Y%m%d-%H%M").json"
if ! printf '%s\n' "$OUT" > "$FILE"; then
  echo "  Could not save the file to $FILE"
  exit 1
fi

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
echo ""
echo "  Next: open app/report-builder.html on your computer and load this file."
echo ""
