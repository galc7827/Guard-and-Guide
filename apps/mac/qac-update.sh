#!/bin/bash
#
# Guard & Guide for Mac: runs the update step with no window of its own, for the app.
#
#   bash qac-update.sh RES RUNDIR DATA [WATCHPID] [--dry-run] [--check=STAMP]
#     RES       the app's Resources folder (collect/update-mac.sh is inside it)
#     RUNDIR    this run's own folder: the app and update-mac.sh talk through the files in it
#               (ready, plan.json, stop, skip-N, quit-N, netcheck, progress.jsonl, choices.json)
#     DATA      the app's data folder: the latest check, DATA/checks/<stamp>/scan.json, says what
#               is on this Mac, and DATA/update.json is the log of earlier runs (kept there)
#     WATCHPID  the app's process: when it is gone, the work stops after the current item
#     STAMP     the folder of the latest check, as the app shows it (else the last one by name)
#
# update-mac.sh works in a folder of its own (scan.json, update.json) inside RUNDIR; when
# it is done, the log it saved there is copied to DATA/update.json, and RUNDIR/update.done is
# written (with "saved" in it if there was a new log). Nothing in DATA changes in a dry run.
# The last line of RUNDIR/progress.jsonl is always an "end" (update-mac.sh writes it; if it stopped
# without one, this script adds {"t":"end","lost":true}, or one with the reason it could not
# start), so the app never waits for a step that has ended.

RES="${1:-}"
RUN="${2:-}"
DATA="${3:-}"
WATCH="${4:-}"
DRY=""
CHECK=""
for a in "$@"; do
  case "$a" in --dry-run) DRY="--dry-run" ;; --check=*) CHECK="${a#--check=}" ;; esac
done
case "$WATCH" in ''|*[!0-9]*) WATCH="" ;; esac
if [ -z "$RES" ] || [ -z "$RUN" ] || [ -z "$DATA" ] || [ ! -f "$RES/collect/update-mac.sh" ]; then
  echo "Usage: bash qac-update.sh RES RUNDIR DATA [WATCHPID] [--dry-run] [--check=STAMP]" >&2
  exit 2
fi
mkdir -p "$RUN" || exit 1
rm -f "$RUN/update.done"
printf '%s\n' "$$" > "$RUN/wrapper.pid"
# has_end: progress.jsonl already has its last line. end_line TEXT: adds it, with TEXT.
has_end() { grep -q '^{"t":"end"' "$RUN/progress.jsonl" 2>/dev/null; }
end_line() { has_end || printf '%s\n' "$1" >> "$RUN/progress.jsonl"; }
# fail_start TEXT: it cannot start; TEXT (plain words, no quotes) says why.
fail_start() { end_line "{\"t\":\"end\",\"saved\":false,\"dryRun\":false,\"error\":\"$1\"}"; : > "$RUN/update.done"; exit 1; }
V="$RUN/work"
rm -rf "$V"
mkdir -p "$V" || fail_start "The update step could not start. If your Mac's disk is almost full, free some space, then try again."

LATEST=""
for d in "$DATA"/checks/*/; do
  d=${d%/}
  [ -f "$d/scan.json" ] && LATEST="$d"
done
[ -n "$CHECK" ] && [ -f "$DATA/checks/$CHECK/scan.json" ] && LATEST="$DATA/checks/$CHECK"
if [ -z "$LATEST" ]; then
  printf '%s\n' '{"t":"check","key":"brew","state":"failed"}' > "$RUN/progress.jsonl"
  echo "There is no check of this Mac yet." >&2
  fail_start "Your Mac has not been checked yet. Choose Check my Mac first."
fi
cp "$LATEST/scan.json" "$V/scan.json" || fail_start "The update step could not start. If your Mac's disk is almost full, free some space, then try again."
[ -f "$DATA/update.json" ] && cp "$DATA/update.json" "$V/update.json"

# The app's own program runs the JavaScript (its --run-js mode; see QacJsHost.m), so the
# step works where JavaScript for Automation cannot start. Not when RES is not inside the app.
JSH="$(cd "$RES/.." 2>/dev/null && pwd -P)/MacOS/Guard and Guide"
[ -f "$JSH" ] && [ -x "$JSH" ] || JSH=""
CHILD=""
trap '[ -n "$CHILD" ] && kill -TERM "$CHILD" 2>/dev/null; wait "$CHILD" 2>/dev/null; exit 143' TERM INT HUP
# (The app is "the window": it is also what macOS asks about when a program cannot be changed.)
QAC_JS_HOST="$JSH" QAC_HOST="Guard & Guide" bash "$RES/collect/update-mac.sh" --embed "$RUN" ${WATCH:+--watch-pid "$WATCH"} --data-dir "$V" $DRY < /dev/null > "$RUN/update.out" 2>&1 &
CHILD=$!
{ wait "$CHILD"; } 2>/dev/null
RC=$?
CHILD=""
# It stopped without its last line (it was ended, or broke): the app is told the step stopped.
end_line '{"t":"end","saved":false,"lost":true}'

RESULT=""
if [ -z "$DRY" ] && [ -f "$V/update.json" ] && [ "$(head -c 1 "$V/update.json" 2>/dev/null)" = "{" ]; then
  if ! cmp -s "$V/update.json" "$DATA/update.json" 2>/dev/null; then
    mkdir -p "$DATA" 2>/dev/null
    if cp "$V/update.json" "$DATA/update.json.tmp" 2>/dev/null && mv -f "$DATA/update.json.tmp" "$DATA/update.json" 2>/dev/null; then RESULT="saved"
    else rm -f "$DATA/update.json.tmp" 2>/dev/null; RESULT="notsaved"; fi
  fi
fi
printf '%s\n' "$RESULT" > "$RUN/update.done"
exit "$RC"
