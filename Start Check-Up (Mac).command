#!/bin/bash
# Computer Check-Up Kit: double-click to check this Mac before your work (BEFORE), update and
# clean it up (UPDATE), and check it again afterwards (AFTER). BEFORE and AFTER change no
# settings; UPDATE changes only what you choose in its window. Findings are saved in the
# Check-Ups folder on this stick.
# A window opens for this (OS X 10.10 or later); on OS X 10.9 the steps are asked here instead.
# If macOS says it can't be opened: right-click it, choose Open, then Open.
cd "$(dirname "$0")" || exit 1
/bin/bash ./collect/assess-mac.sh --start "$@"
rc=$?
# 64: the check-up window did its work and was closed; nothing is left to read here.
[ "$rc" = "64" ] && exit 0
echo ""
read -n 1 -s -r -p "  Press any key to close this window..."
echo ""
