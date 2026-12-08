#!/bin/bash
# Fast dev loop: debug build -> bundle -> sign -> relaunch. Usage: ./scripts/dev.sh [--logs]
set -euo pipefail
cd "$(dirname "$0")/.."
swift build 2>&1 | grep -E "error|warning: unre|Compiling|Build complete" || true
[ -x .build/debug/Juggle ] || { echo "build failed"; exit 1; }
APP=build/Juggle.app
mkdir -p "$APP/Contents/MacOS"
cp .build/debug/Juggle "$APP/Contents/MacOS/Juggle"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources" && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# A fixed designated requirement keeps the Accessibility grant across rebuilds.
codesign --force --sign - -r='designated => identifier "io.github.jrafailov.Juggle"' "$APP" 2>/dev/null
pkill -x Juggle 2>/dev/null && sleep 0.5 || true
open "$APP"
echo "Juggle relaunched"
if [ "${1:-}" = "--logs" ]; then
  log stream --style compact --predicate 'process == "Juggle"'
fi
