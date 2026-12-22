#!/bin/bash
#
# Guard & Guide for Mac: the reminder, a LaunchAgent that runs the app with --reminder at 10:00.
#
#   bash reminder.sh on APP DAY [EVERY [WEEKDAY]]   writes the LaunchAgent and loads it (1 when macOS does not take it)
#   bash reminder.sh off                            unloads and removes it
#   bash reminder.sh status      prints "on DAY" (monthly), "on week WEEKDAY", "on day" or "off"
#     APP      the app, e.g. "/Applications/Guard & Guide.app" (written &amp; in the plist)
#     DAY      day of the month, 1 to 28 (used when EVERY is month)
#     EVERY    day, week or month (the default)
#     WEEKDAY  1 (Monday) to 7 (Sunday), used when EVERY is week
#
# QAC_AGENTS_DIR is the LaunchAgents folder (default ~/Library/LaunchAgents); when it is set
# the agent is only written or removed, never loaded (tests). It runs the app itself, not "open",
# so that the notice comes up also while the app is open, and macOS lists it under the app's name
# (Login Items). The app then shows the small notice, or nothing when it was checked recently.

LABEL="com.qac.macupdater.reminder"
DIR="${QAC_AGENTS_DIR:-$HOME/Library/LaunchAgents}"
PLIST="$DIR/$LABEL.plist"
UIDN=$(id -u)

loaded() { launchctl print "gui/$UIDN/$LABEL" >/dev/null 2>&1; }
load_agent() {
  [ -n "${QAC_AGENTS_DIR:-}" ] && return 0
  unload_agent
  launchctl bootstrap "gui/$UIDN" "$PLIST" >/dev/null 2>&1 || launchctl load -w "$PLIST" >/dev/null 2>&1
  loaded
}
unload_agent() {
  [ -n "${QAC_AGENTS_DIR:-}" ] && return 0
  launchctl bootout "gui/$UIDN/$LABEL" >/dev/null 2>&1 || launchctl unload "$PLIST" >/dev/null 2>&1
  for i in 1 2 3 4 5 6 7 8 9 10; do loaded || break; sleep 0.2; done   # it can take a moment to go
  return 0
}
xml() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

case "${1:-}" in
  on)
    APP="${2:-}"
    DAY="${3:-1}"
    EVERY="${4:-month}"
    WDAY="${5:-1}"
    case "$DAY" in ''|*[!0-9]*) DAY=1 ;; esac
    DAY=$((10#$DAY))
    [ "$DAY" -lt 1 ] && DAY=1
    [ "$DAY" -gt 28 ] && DAY=28
    case "$EVERY" in day|week|month) ;; *) EVERY=month ;; esac
    case "$WDAY" in ''|*[!0-9]*) WDAY=1 ;; esac
    WDAY=$((10#$WDAY))
    [ "$WDAY" -lt 1 ] && WDAY=1
    [ "$WDAY" -gt 7 ] && WDAY=7
    if [ -z "$APP" ]; then echo "Which app?" >&2; exit 2; fi
    mkdir -p "$DIR" || exit 1
    {
      printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>'
      printf '%s\n' '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
      printf '%s\n' '<plist version="1.0">' '<dict>'
      printf '  <key>Label</key>\n  <string>%s</string>\n' "$LABEL"
      printf '%s\n' '  <key>AssociatedBundleIdentifiers</key>' '  <string>com.qac.macupdater</string>'
      printf '%s\n' '  <key>ProgramArguments</key>' '  <array>'
      printf '    <string>%s/Contents/MacOS/Guard and Guide</string>\n' "$(xml "$APP")"
      printf '%s\n' '    <string>--reminder</string>' '  </array>'
      printf '%s\n' '  <key>StartCalendarInterval</key>' '  <dict>'
      # launchd's Weekday: 1 is Monday and 7 is Sunday, as here. Every day: the hour alone.
      if [ "$EVERY" = "month" ]; then printf '    <key>Day</key>\n    <integer>%s</integer>\n' "$DAY"
      elif [ "$EVERY" = "week" ]; then printf '    <key>Weekday</key>\n    <integer>%s</integer>\n' "$WDAY"; fi
      printf '%s\n' '    <key>Hour</key>' '    <integer>10</integer>' '    <key>Minute</key>' '    <integer>0</integer>' '  </dict>'
      printf '%s\n' '  <key>RunAtLoad</key>' '  <false/>' '</dict>' '</plist>'
    } > "$PLIST.tmp" || exit 1
    mv -f "$PLIST.tmp" "$PLIST" || exit 1
    # (not taken, the file stays: then it is in Login Items, where it can be allowed)
    load_agent || exit 1
    ;;
  off)
    unload_agent
    rm -f "$PLIST"
    ;;
  status)
    if [ -f "$PLIST" ]; then
      d=$(sed -n '/<key>Day<\/key>/{n;s/[^0-9]//g;p;}' "$PLIST" | head -n 1)
      w=$(sed -n '/<key>Weekday<\/key>/{n;s/[^0-9]//g;p;}' "$PLIST" | head -n 1)
      if [ -n "$d" ]; then echo "on $d"
      elif [ -n "$w" ]; then echo "on week $w"
      else echo "on day"; fi
    else echo "off"; fi
    ;;
  *)
    echo "Usage: bash reminder.sh on APP DAY [day|week|month [WEEKDAY]] | off | status" >&2
    exit 2
    ;;
esac
exit 0
