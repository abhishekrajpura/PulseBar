#!/bin/bash
#
# release.sh: builds the downloadable disk image and checks it.
#
# Produces build/PulseBar.dmg (the app plus an Applications shortcut) and a
# .sha256 file next to it. The file name has no version, so the link
# releases/latest/download/PulseBar.dmg always gives the newest one. The
# version itself comes from Resources/Info.plist.
#
# The app is ad-hoc signed, not notarized: notarizing needs a paid Apple
# developer account. People who download it have to allow it once in
# System Settings (see README "Install").
#
# Usage:  Scripts/release.sh
#
set -euo pipefail
cd "$(dirname "$0")/.."

Scripts/package.sh

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
NAME="PulseBar.dmg"
STAGE="$(mktemp -d)"
MOUNT="$(mktemp -d)"

cleanup() {
    hdiutil detach "${MOUNT}" -quiet 2>/dev/null || true
    rm -rf "${STAGE}"
    rmdir "${MOUNT}" 2>/dev/null || true
}
trap cleanup EXIT

echo "==> Building build/${NAME}"
ditto build/PulseBar.app "${STAGE}/PulseBar.app"
ln -s /Applications "${STAGE}/Applications"
hdiutil create -quiet -ov -format UDZO -volname PulseBar -srcfolder "${STAGE}" "build/${NAME}"

echo "==> Checking the app inside the disk image"
hdiutil attach "build/${NAME}" -quiet -readonly -nobrowse -mountpoint "${MOUNT}"
codesign --verify --deep --strict "${MOUNT}/PulseBar.app"
test -f "${MOUNT}/PulseBar.app/Contents/Resources/AppIcon.icns"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "${MOUNT}/PulseBar.app/Contents/Info.plist")" = "${VERSION}"

(cd build && shasum -a 256 "${NAME}" | tee "${NAME}.sha256")
echo "==> Ready: build/${NAME} (version ${VERSION})"
