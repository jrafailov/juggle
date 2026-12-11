#!/bin/bash
# Regenerates the README screenshots in docs/screenshots. They're rendered by the debug build
# from Juggle's own windows with made-up content, so nothing from your real desktop is captured.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/docs/screenshots"
mkdir -p "$OUT"
./scripts/dev.sh
# Launched as its own app (not from the shell) so it runs with Juggle's Accessibility grant.
open -n -W build/Juggle.app --args --snapshot "$OUT"
rm -f "$OUT"/{about,general,permissions,switcher,welcome}.png
sips -Z 1400 "$OUT/drag-to-snap.png" >/dev/null
ls -lh "$OUT"
