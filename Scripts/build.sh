#!/bin/bash
#
# build.sh — direct-swiftc build for PulseBar.
#
# Why this exists: on this machine the Command Line Tools' SwiftPM manifest
# loader is broken (stale Feb-2024 PackageDescription.private.swiftinterface
# next to an Apr-2025 libPackageDescription.dylib), so `swift build` cannot
# even parse Package.swift. The compiler itself is fine, so this script
# performs the same two-target build (MonitorKit library, PulseBar app)
# with swiftc directly.
#
# Once the CLT is repaired (see README "Toolchain note"), plain
# `swift build` works and this script remains as a fallback.
#
# Usage:  Scripts/build.sh [debug|release]     (default: release)
#
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
BUILD_DIR="build/${CONFIG}"
mkdir -p "${BUILD_DIR}"

case "${CONFIG}" in
    release) OPT_FLAGS=(-O) ;;
    debug)   OPT_FLAGS=(-Onone -g -enable-testing) ;;
    *)       echo "Unknown configuration: ${CONFIG} (use debug or release)" >&2; exit 64 ;;
esac

COMMON_FLAGS=(
    -swift-version 6
    -target arm64-apple-macos14.0
)

echo "==> Building MonitorKit (${CONFIG})"
find Sources/MonitorKit -name '*.swift' -print0 | xargs -0 swiftc \
    "${COMMON_FLAGS[@]}" "${OPT_FLAGS[@]}" \
    -module-name MonitorKit \
    -emit-module -emit-module-path "${BUILD_DIR}/MonitorKit.swiftmodule" \
    -emit-library -static -o "${BUILD_DIR}/libMonitorKit.a"

echo "==> Building PulseBar (${CONFIG})"
find Sources/PulseBar -name '*.swift' -print0 | xargs -0 swiftc \
    "${COMMON_FLAGS[@]}" "${OPT_FLAGS[@]}" \
    -module-name PulseBar \
    -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lMonitorKit \
    -o "${BUILD_DIR}/PulseBar"

echo "==> Built ${BUILD_DIR}/PulseBar"
