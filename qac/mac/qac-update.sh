#!/bin/bash
#
# QAC Mac Updater: runs the update step with no window of its own, for the app.
#
#   bash qac-update.sh RES RUNDIR DATA [WATCHPID] [--dry-run]
#     RES       the folder the kit's files are in (collect/update-mac.sh is inside it)
#     RUNDIR    this run's own folder: the app and update-mac.sh talk through the files in it
#               (ready, plan.json, stop, skip-N, quit-N, netcheck, progress.jsonl, choices.json),
#               the ones the kit's update window uses
#     DATA      the app's data folder: the latest check, DATA/checks/<stamp>/scan.json, says what
#               is on this Mac, and DATA/update.json is the log of earlier runs (kept there)
#     WATCHPID  the app's process: when it is gone, the work stops after the current item
#
# update-mac.sh works in a visit folder of its own (before.json, update.json) inside RUNDIR; when
# it is done, the log it saved there is copied to DATA/update.json, and RUNDIR/update.done is
# written (with "saved" in it if there was a new log). Nothing in DATA changes in a dry run.

RES="${1:-}"
RUN="${2:-}"
DATA="${3:-}"
WATCH="${4:-}"
DRY=""
for a in "$@"; do [ "$a" = "--dry-run" ] && DRY="--dry-run"; done
case "$WATCH" in ''|*[!0-9]*) WATCH="" ;; esac
if [ -z "$RES" ] || [ -z "$RUN" ] || [ -z "$DATA" ] || [ ! -f "$RES/collect/update-mac.sh" ]; then
  echo "Usage: bash qac-update.sh RES RUNDIR DATA [WATCHPID] [--dry-run]" >&2
  exit 2
fi
mkdir -p "$RUN" || exit 1
rm -f "$RUN/update.done"
printf '%s\n' "$$" > "$RUN/wrapper.pid"
V="$RUN/visits/this-mac"
rm -rf "$RUN/visits"
mkdir -p "$V" || exit 1

LATEST=""
for d in "$DATA"/checks/*/; do
  d=${d%/}
  [ -f "$d/scan.json" ] && LATEST="$d"
done
if [ -z "$LATEST" ]; then
  printf '%s\n' '{"t":"check","key":"brew","state":"failed"}' > "$RUN/progress.jsonl"
  echo "There is no check of this Mac yet." >&2
  : > "$RUN/update.done"
  exit 1
fi
cp "$LATEST/scan.json" "$V/before.json" || exit 1
[ -f "$DATA/update.json" ] && cp "$DATA/update.json" "$V/update.json"

CHILD=""
trap '[ -n "$CHILD" ] && kill -TERM "$CHILD" 2>/dev/null; wait "$CHILD" 2>/dev/null; exit 143' TERM INT HUP
# (The app is "the window": it is also what macOS asks about when a program cannot be changed.)
CHECKUP_QAC=1 CHECKUP_HOST="QAC Mac Updater" bash "$RES/collect/update-mac.sh" --embed "$RUN" ${WATCH:+--watch-pid "$WATCH"} --visit "$V" $DRY < /dev/null > "$RUN/update.out" 2>&1 &
CHILD=$!
{ wait "$CHILD"; } 2>/dev/null
RC=$?
CHILD=""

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
