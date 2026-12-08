#!/bin/bash
# Builds a release binary and wraps it in build/Juggle.app
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/Juggle.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Juggle "$APP/Contents/MacOS/Juggle"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources" && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Sign with JUGGLE_SIGN_IDENTITY if set (keeps Accessibility permission across rebuilds), else ad-hoc.
if [ -n "${JUGGLE_SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$JUGGLE_SIGN_IDENTITY" "$APP"
else
  codesign --force --sign - -r='designated => identifier "io.github.jrafailov.Juggle"' "$APP"
fi
echo "Built $APP"
