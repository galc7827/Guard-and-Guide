#!/bin/bash
#
# QAC Mac Updater: the monthly reminder, a LaunchAgent that opens the app with --reminder.
#
#   bash reminder.sh on APP DAY      writes the LaunchAgent (day of the month, 10:00) and loads it
#   bash reminder.sh off             unloads and removes it
#   bash reminder.sh status          prints "on DAY" or "off"
#     APP  the app, e.g. "/Applications/QAC Mac Updater.app"; DAY is 1 to 28
#
# QAC_AGENTS_DIR is the LaunchAgents folder (default ~/Library/LaunchAgents); when it is set
# the agent is only written or removed, never loaded (tests). The app asks the person nothing
# here: the reminder only shows a small message when the app is opened with --reminder.

LABEL="com.qac.macupdater.reminder"
DIR="${QAC_AGENTS_DIR:-$HOME/Library/LaunchAgents}"
PLIST="$DIR/$LABEL.plist"
UIDN=$(id -u)

load_agent() {
  [ -n "${QAC_AGENTS_DIR:-}" ] && return 0
  launchctl bootout "gui/$UIDN/$LABEL" >/dev/null 2>&1
  launchctl bootstrap "gui/$UIDN" "$PLIST" >/dev/null 2>&1 || launchctl load -w "$PLIST" >/dev/null 2>&1
  return 0
}
unload_agent() {
  [ -n "${QAC_AGENTS_DIR:-}" ] && return 0
  launchctl bootout "gui/$UIDN/$LABEL" >/dev/null 2>&1 || launchctl unload "$PLIST" >/dev/null 2>&1
  return 0
}
xml() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

case "${1:-}" in
  on)
    APP="${2:-}"
    DAY="${3:-1}"
    case "$DAY" in ''|*[!0-9]*) DAY=1 ;; esac
    DAY=$((10#$DAY))
    [ "$DAY" -lt 1 ] && DAY=1
    [ "$DAY" -gt 28 ] && DAY=28
    if [ -z "$APP" ]; then echo "Which app?" >&2; exit 2; fi
    mkdir -p "$DIR" || exit 1
    {
      printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>'
      printf '%s\n' '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
      printf '%s\n' '<plist version="1.0">' '<dict>'
      printf '  <key>Label</key>\n  <string>%s</string>\n' "$LABEL"
      printf '%s\n' '  <key>ProgramArguments</key>' '  <array>' '    <string>/usr/bin/open</string>' '    <string>-a</string>'
      printf '    <string>%s</string>\n' "$(xml "$APP")"
      printf '%s\n' '    <string>--args</string>' '    <string>--reminder</string>' '  </array>'
      printf '%s\n' '  <key>StartCalendarInterval</key>' '  <dict>'
      printf '    <key>Day</key>\n    <integer>%s</integer>\n' "$DAY"
      printf '%s\n' '    <key>Hour</key>' '    <integer>10</integer>' '    <key>Minute</key>' '    <integer>0</integer>' '  </dict>'
      printf '%s\n' '  <key>RunAtLoad</key>' '  <false/>' '</dict>' '</plist>'
    } > "$PLIST.tmp" || exit 1
    mv -f "$PLIST.tmp" "$PLIST" || exit 1
    load_agent
    ;;
  off)
    unload_agent
    rm -f "$PLIST"
    ;;
  status)
    if [ -f "$PLIST" ]; then
      d=$(sed -n '/<key>Day<\/key>/{n;s/[^0-9]//g;p;}' "$PLIST" | head -n 1)
      echo "on ${d:-1}"
    else echo "off"; fi
    ;;
  *)
    echo "Usage: bash reminder.sh on APP DAY | off | status" >&2
    exit 2
    ;;
esac
exit 0
