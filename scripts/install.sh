#!/bin/bash
# Builds a release Juggle.app, installs it to ~/Applications, and launches it.
# Then turn on "Launch at Login" from the Juggle menu bar icon.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/bundle.sh
DEST="$HOME/Applications/Juggle.app"
mkdir -p "$HOME/Applications"
pkill -x Juggle 2>/dev/null && sleep 0.5 || true
rm -rf "$DEST"
cp -R build/Juggle.app "$DEST"
open "$DEST"
echo "Installed $DEST"
