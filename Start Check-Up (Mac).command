#!/bin/bash
# Computer Check-Up Kit: double-click to check this Mac, before or after your work.
# It changes no settings; it saves its findings in the Check-Ups folder on this stick.
# If macOS says it can't be opened: right-click it, choose Open, then Open.
cd "$(dirname "$0")" || exit 1
/bin/bash ./collect/assess-mac.sh "$@"
echo ""
read -n 1 -s -r -p "  Press any key to close this window..."
echo ""