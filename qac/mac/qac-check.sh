#!/bin/bash
#
# QAC Mac Updater: runs one check of this Mac with no window of its own, for the app.
#
#   bash qac-check.sh RES RUNDIR DATA [WATCHPID]
#     RES       the folder the kit's files are in (collect/assess-mac.sh is inside it)
#     RUNDIR    this run's own folder; the app reads progress.jsonl there and writes stop there
#     DATA      the app's data folder; the check is saved in DATA/checks/<date and time>/scan.json
#     WATCHPID  the app's process: when it is gone, this stops and keeps nothing
#
# assess-mac.sh does the check ("pre", the same as the kit's BEFORE) in a scratch folder, one
# JSON line per step; this script passes those lines on to RUNDIR/progress.jsonl, as the kit's
# check-up window gets them, and then copies before.json to scan.json. The last line is
# {"t":"end"}, with "stopped":true or "error":"..." when there is no new check. Nothing is
# kept of a check that was stopped. Needs bash 3.2 and the tools that come with macOS.
# Test hooks: QAC_QUICK=1 skips the online look for system updates.

RES="${1:-}"
RUN="${2:-}"
DATA="${3:-}"
WATCH="${4:-}"
case "$WATCH" in ''|*[!0-9]*) WATCH="" ;; esac
if [ -z "$RES" ] || [ -z "$RUN" ] || [ -z "$DATA" ] || [ ! -f "$RES/collect/assess-mac.sh" ]; then
  echo "Usage: bash qac-check.sh RES RUNDIR DATA [WATCHPID]" >&2
  exit 2
fi
mkdir -p "$RUN" || exit 1
PROG="$RUN/progress.jsonl"
W="$RUN/check"
rm -rf "$W"
mkdir -p "$W/data" "$W/scan" "$W/backup" || exit 1
: > "$PROG"
printf '%s\n' "$$" > "$RUN/wrapper.pid"
BS='\'
DQ='"'
sp() { printf '%s\n' "$1" >> "$PROG"; }
# esc TEXT: TEXT for inside a JSON string, in $ESC.
esc() {
  ESC=${1//"$BS"/"$BS$BS"}
  ESC=${ESC//"$DQ"/"$BS$DQ"}
  ESC=$(printf '%s' "$ESC" | tr '\n\r\t' '   ' | tr -d '\000-\037')
}

# The processes a process started, and everything below them.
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
stop_tree() {
  local p pids=""
  for p in "$@"; do pids="$pids $(tree_pids "$p")"; done
  for p in $pids; do kill -TERM "$p" 2>/dev/null; done
  for p in $pids; do if kill -0 "$p" 2>/dev/null; then sleep 1; break; fi; done
  for p in $pids; do pids="$pids $(tree_pids "$p")"; done
  for p in $pids; do kill -KILL "$p" 2>/dev/null; done
}

CHILD=""
STOPPED=0
cleanup() {
  [ -n "$CHILD" ] && kill -0 "$CHILD" 2>/dev/null && stop_tree "$CHILD"
  rm -rf "$W" 2>/dev/null
}
trap cleanup EXIT
trap 'STOPPED=1; exit 143' TERM INT HUP

ARGS=(pre --ui --no-open --data "$W/data" --answers-file "$W/answers.txt")
[ -n "${QAC_QUICK:-}" ] && ARGS=("${ARGS[@]}" --quick)
printf '%s\n%s\n%s\n' "" "" "" > "$W/answers.txt"
CHECKUP_SCRATCH="$W/scan" CHECKUP_BACKUP_DIR="$W/backup" bash "$RES/collect/assess-mac.sh" "${ARGS[@]}" < /dev/null > "$W/child.out" 2> "$W/child.err" &
CHILD=$!

SEEN=0
SAVING=0
DONE=0
FATAL=0
# pump: the new lines of the check, passed on.
pump() {
  local total line j
  total=$(wc -l < "$W/child.out" 2>/dev/null | tr -d ' ')
  case "$total" in ''|*[!0-9]*) return ;; esac
  while [ "$SEEN" -lt "$total" ]; do
    SEEN=$((SEEN + 1))
    line=$(sed -n "${SEEN}p" "$W/child.out" 2>/dev/null)
    case "$line" in
      "@@CHECKUP@@{"*"}")
        j=${line#@@CHECKUP@@}
        sp "$j"
        case "$j" in
          '{"t":"done"'*) DONE=1 ;;
          '{"t":"fatal"'*) FATAL=1 ;;
          '{"t":"step","name":"Saving"'*) SAVING=1 ;;
        esac ;;
    esac
  done
}

while :; do
  pump
  if [ -f "$RUN/stop" ]; then
    rm -f "$RUN/stop"
    # Not once the check is being saved: it is nearly done, and a half-saved one is worse.
    if [ "$SAVING" = "0" ] && kill -0 "$CHILD" 2>/dev/null; then
      stop_tree "$CHILD"
      STOPPED=1
      break
    fi
  fi
  kill -0 "$CHILD" 2>/dev/null || break
  if [ -n "$WATCH" ] && ! kill -0 "$WATCH" 2>/dev/null; then stop_tree "$CHILD"; CHILD=""; exit 0; fi
  sleep 0.2
done
{ wait "$CHILD"; } 2>/dev/null
CHILD=""
if [ "$STOPPED" = "1" ]; then
  sp '{"t":"end","stopped":true}'
  exit 0
fi
pump

ERR=""
SRC=""
if [ "$DONE" = "1" ]; then
  for f in "$W"/data/*/*/before.json; do [ -f "$f" ] && SRC="$f"; done
  [ -n "$SRC" ] || ERR="The check finished, but its file could not be found."
else
  ERR=$(grep -v '^[[:space:]]*$' "$W/child.err" 2>/dev/null | tail -n 1 | cut -c1-200)
  [ "$FATAL" = "1" ] && ERR="The check could not be saved."
fi
if [ -n "$SRC" ]; then
  STAMP=$(date "+%Y-%m-%d %H%M%S")
  DEST="$DATA/checks/$STAMP"
  n=2
  while [ -e "$DEST" ]; do DEST="$DATA/checks/$STAMP ($n)"; n=$((n + 1)); done
  if mkdir -p "$DEST" 2>/dev/null && cp "$SRC" "$DEST/scan.json.tmp" 2>/dev/null && mv -f "$DEST/scan.json.tmp" "$DEST/scan.json" 2>/dev/null; then
    esc "${DEST##*/}"
    sp "{\"t\":\"saved\",\"stamp\":\"$ESC\"}"
    sp '{"t":"end"}'
    exit 0
  fi
  rm -rf "$DEST" 2>/dev/null
  ERR="The check could not be saved in $DATA/checks."
fi
[ -n "$ERR" ] || ERR="The check stopped before it finished."
esc "$ERR"
sp "{\"t\":\"end\",\"error\":\"$ESC\"}"
exit 1
