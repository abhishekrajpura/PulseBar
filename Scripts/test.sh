#!/bin/bash
#
# test.sh — standalone Swift Testing runner for MonitorKit.
#
# Companion to Scripts/build.sh (see the note there about the broken CLT
# manifest loader). Builds MonitorKit in debug with -enable-testing, then
# compiles the test suite together with a tiny @main runner that calls
# Swift Testing's discovery entry point — the same one `swift test` uses.
#
# Usage:  Scripts/test.sh
#
set -euo pipefail
cd "$(dirname "$0")/.."

FRAMEWORKS="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
# Testing.framework loads @rpath/lib_TestingInterop.dylib from here:
TESTING_LIBS="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
PLUGINS="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
BUILD_DIR="build/test"
mkdir -p "${BUILD_DIR}"

COMMON_FLAGS=(
    -swift-version 6
    -target arm64-apple-macos14.0
    -Onone -g
)

echo "==> Building MonitorKit (testable)"
find Sources/MonitorKit -name '*.swift' -print0 | xargs -0 swiftc \
    "${COMMON_FLAGS[@]}" \
    -enable-testing \
    -module-name MonitorKit \
    -emit-module -emit-module-path "${BUILD_DIR}/MonitorKit.swiftmodule" \
    -emit-library -static -o "${BUILD_DIR}/libMonitorKit.a"

echo "==> Building test runner"
find Tests -name '*.swift' -print0 | xargs -0 swiftc \
    "${COMMON_FLAGS[@]}" \
    -module-name MonitorKitTests \
    -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lMonitorKit \
    -framework AppKit \
    -F "${FRAMEWORKS}" -framework Testing \
    -plugin-path "${PLUGINS}" \
    -Xlinker -rpath -Xlinker "${FRAMEWORKS}" \
    -Xlinker -rpath -Xlinker "${TESTING_LIBS}" \
    -o "${BUILD_DIR}/MonitorKitTests" \
    Sources/PulseBar/MenuBar/MenuBarStyle.swift \
    Sources/PulseBar/MenuBar/MenuBarRenderer.swift \
    Sources/PulseBar/Panel/PanelFormat.swift \
    Scripts/TestRunnerMain.swift

echo "==> Running tests"
"${BUILD_DIR}/MonitorKitTests"
