#!/bin/bash
# Builds Unlagged, puts it in Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

bash build.sh
osascript -e 'tell application id "io.github.snad1.unlagged" to quit' >/dev/null 2>&1 || true
sleep 2
ditto Unlagged.app /Applications/Unlagged.app
open /Applications/Unlagged.app

echo
echo "Unlagged is installed. Look for the wave icon at the top right of your screen."
