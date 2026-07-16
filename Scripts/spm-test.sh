#!/bin/bash
#
# spm-test.sh — `swift test` wrapper for Command Line Tools-only machines.
#
# SwiftPM under the CLT (no Xcode) doesn't pass the search/runtime paths
# for the bundled Swift Testing framework, so a bare `swift test` fails
# with "no such module 'Testing'". This wrapper supplies them explicitly.
# With full Xcode installed, plain `swift test` works and this wrapper is
# unnecessary (though harmless).
#
# (Scripts/test.sh remains the swiftc-direct fallback that needs no
# working SwiftPM at all.)
#
set -euo pipefail
cd "$(dirname "$0")/.."

FRAMEWORKS="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
TESTING_LIBS="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"

exec swift test \
    -Xswiftc -F -Xswiftc "${FRAMEWORKS}" \
    -Xlinker -F -Xlinker "${FRAMEWORKS}" \
    -Xlinker -rpath -Xlinker "${FRAMEWORKS}" \
    -Xlinker -rpath -Xlinker "${TESTING_LIBS}" \
    "$@"
