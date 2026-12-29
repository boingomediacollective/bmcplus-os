#!/bin/bash
# Mounts the DMG, opens the app from it and checks that it stays open.
set -euo pipefail
cd "$(dirname "$0")/.."
MOUNT="$(mktemp -d)"
hdiutil attach -nobrowse -mountpoint "$MOUNT" build/*.dmg
ls -la "$MOUNT"
APP="$MOUNT/BMC+ USB Maker.app"
lipo -info "$APP/Contents/MacOS/BMC+ USB Maker"
codesign --verify --deep --strict "$APP"
open "$APP"
sleep 8
pgrep -f "BMC\+ USB Maker.app/Contents/MacOS" || { echo "The app closed by itself"; log show --last 1m --predicate 'eventMessage CONTAINS "USB Maker"' | tail -30; exit 1; }
screencapture -x shots/app-running.png || true
pkill -f "BMC\+ USB Maker.app/Contents/MacOS"
sleep 1
hdiutil detach "$MOUNT"
