#!/bin/bash
#
# Guard & Guide for Mac: turns on protection that is off, for the app. macOS asks for an administrator's name and
# password in its own window first; neither the app nor this script sees them.
#
#   bash qac-protect.sh ID...     ID: firewall, gatekeeper or updates (macOS looking for updates by itself)
#
# What runs as administrator is the text below for each ID, always the same: nothing from outside is ever in it.
# Then each setting is read again the way the check reads it (collect/assess-mac.sh), and said on a line of its own:
# "firewall on" or "firewall off". When the password window was closed instead, the only line is "cancelled".
# Updates means looking for them, downloading them, and installing security fixes and system files. It does not turn
# on the installing of new macOS versions by itself.
# Needs bash 3.2 and the tools that come with macOS.
# Test hooks: QAC_OSASCRIPT and QAC_SOCKETFILTERFW, programs that stand in for those two.

SU=/Library/Preferences/com.apple.SoftwareUpdate
FW="${QAC_SOCKETFILTERFW:-/usr/libexec/ApplicationFirewall/socketfilterfw}"
IDS=()
NAMES=()
DO=""

for id in "$@"; do
  case " ${IDS[*]} " in *" $id "*) continue ;; esac
  case "$id" in
    firewall)
      NAMES[${#NAMES[@]}]="the firewall"
      DO="$DO
/usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on" ;;
    gatekeeper)
      # (--master-enable is its name on older macOS)
      NAMES[${#NAMES[@]}]="the app safety check (Gatekeeper)"
      DO="$DO
/usr/sbin/spctl --global-enable || /usr/sbin/spctl --master-enable" ;;
    updates)
      NAMES[${#NAMES[@]}]="automatic updates"
      DO="$DO
for k in AutomaticCheckEnabled AutomaticDownload CriticalUpdateInstall ConfigDataInstall; do
  /usr/bin/defaults write /Library/Preferences/com.apple.SoftwareUpdate \$k -bool true
done
/usr/sbin/softwareupdate --schedule on" ;;
    *) echo "Which one? firewall, gatekeeper or updates" >&2; exit 2 ;;
  esac
  IDS[${#IDS[@]}]="$id"
done
n=${#IDS[@]}
if [ "$n" = "0" ]; then echo "Which one? firewall, gatekeeper or updates" >&2; exit 2; fi

# "the firewall", "the firewall and automatic updates", "a, b and c"
WHAT="${NAMES[0]}"
for ((i = 1; i < n; i++)); do
  if [ "$i" = "$((n - 1))" ]; then WHAT="$WHAT and ${NAMES[$i]}"; else WHAT="$WHAT, ${NAMES[$i]}"; fi
done

# (a clean environment: nothing set for the app reaches the administrator's part)
ERR=$(/usr/bin/env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin "${QAC_OSASCRIPT:-/usr/bin/osascript}" \
  -e 'on run argv' \
  -e 'do shell script (item 2 of argv) with prompt (item 1 of argv) with administrator privileges' \
  -e 'end run' "Guard & Guide wants to turn on $WHAT." "$DO" 2>&1 >/dev/null)
# -128: Cancel. -60005 and -60006: no password that was right, or the window was closed.
case "$ERR" in *"(-128)"*|*"(-60005)"*|*"(-60006)"*) echo "cancelled"; exit 0 ;; esac

pref() { defaults read "$1" "$2" 2>/dev/null; }
is_on() {
  local s k
  case "$1" in
    firewall)
      s=$("$FW" --getglobalstate 2>/dev/null)
      if [ -z "$s" ]; then
        case "$(pref /Library/Preferences/com.apple.alf globalstate)" in 1|2) s="enabled" ;; esac
      fi
      case "$s" in *enabled*|*"State = 1"*|*"State = 2"*) return 0 ;; esac
      return 1 ;;
    gatekeeper)
      case "$(spctl --status 2>/dev/null)" in *"assessments enabled"*) return 0 ;; esac
      return 1 ;;
    updates)
      for k in AutomaticCheckEnabled CriticalUpdateInstall ConfigDataInstall; do
        [ "$(pref "$SU" "$k")" = "1" ] || return 1
      done
      return 0 ;;
  esac
  return 1
}
for id in "${IDS[@]}"; do
  if is_on "$id"; then echo "$id on"; else echo "$id off"; fi
done
