#!/bin/bash
# Runs the swift-testing suite. On Command Line Tools-only machines (no Xcode)
# the Testing framework needs explicit compile/link paths; with full Xcode
# installed, plain `swift test` also works.
set -euo pipefail

CLT_FRAMES="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
CLT_LIBS="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -d "$CLT_FRAMES" ]; then
    (cd "$ROOT" && swift test \
        -Xswiftc -F -Xswiftc "$CLT_FRAMES" \
        -Xlinker -rpath -Xlinker "$CLT_FRAMES" \
        -Xlinker -rpath -Xlinker "$CLT_LIBS" \
        "$@")
else
    (cd "$ROOT" && swift test "$@")
fi
