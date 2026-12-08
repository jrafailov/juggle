#!/bin/bash
# Runs the unit tests. With only the Command Line Tools (no Xcode), Swift Testing isn't on the
# default search path, so pass it to every target (including SwiftPM's generated test runner).
set -euo pipefail
cd "$(dirname "$0")/.."
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
if [ -d "$F/Testing.framework" ]; then
  swift test -Xswiftc -F -Xswiftc "$F" "$@" 2>&1 | grep -vE "^ld: warning: building for macOS"
else
  swift test "$@"
fi
