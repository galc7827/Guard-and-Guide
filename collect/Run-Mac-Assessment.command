#!/bin/bash
# Computer Check-Up Kit - double-click to run the Mac assessment.
# It only reads information; it does not change anything on the Mac.
# If macOS says it can't be opened: right-click it, choose Open, then Open.
cd "$(dirname "$0")" || exit 1
bash ./assess-mac.sh "$@"
echo ""
read -n 1 -s -r -p "  Press any key to close this window..."
echo ""
