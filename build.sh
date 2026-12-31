#!/bin/bash
# Builds Unlagged.app next to this script.
set -euo pipefail
cd "$(dirname "$0")"

# UNIVERSAL=1 builds for both Apple silicon and Intel Macs.
OPTIONS=(-c release)
if [ "${UNIVERSAL:-0}" = "1" ]; then OPTIONS+=(--arch arm64 --arch x86_64); fi

swift build "${OPTIONS[@]}"
BIN="$(swift build "${OPTIONS[@]}" --show-bin-path)/Unlagged"
APP="Unlagged.app"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Unlagged"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/Unlagged.icns "$APP/Contents/Resources/Unlagged.icns"
codesign --force --sign - "$APP"

echo "Built $(pwd)/$APP"
