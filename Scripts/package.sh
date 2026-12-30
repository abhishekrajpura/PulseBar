#!/bin/bash
#
# package.sh — wraps the release binary into a proper PulseBar.app bundle.
#
# A real bundle is required for:
#   - launch-at-login (SMAppService registers bundles with launchd)
#   - a stable identity in System Settings › Login Items
#   - LSUIElement handling by Launch Services
#
# The bundle is ad-hoc signed, which is sufficient for local use.
#
# Usage:
#   Scripts/package.sh              # builds build/PulseBar.app
#   Scripts/package.sh --install    # ...and installs to ~/Applications, launches it
#
set -euo pipefail
cd "$(dirname "$0")/.."

Scripts/build.sh release

APP_DIR="build/PulseBar.app"
echo "==> Packaging ${APP_DIR}"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp Resources/Info.plist "${APP_DIR}/Contents/Info.plist"
cp Resources/AppIcon.icns "${APP_DIR}/Contents/Resources/AppIcon.icns"
cp build/release/PulseBar "${APP_DIR}/Contents/MacOS/PulseBar"

# Ad-hoc signature: required on Apple Silicon for the binary to run at all,
# and gives launchd a stable code identity for the login item.
codesign --force --sign - "${APP_DIR}"

echo "==> Packaged ${APP_DIR}"

if [[ "${1:-}" == "--install" ]]; then
    INSTALL_DIR="${HOME}/Applications"
    echo "==> Installing to ${INSTALL_DIR}/PulseBar.app"
    mkdir -p "${INSTALL_DIR}"

    # Quit a running instance before replacing its binary.
    pkill -x PulseBar 2>/dev/null || true

    rm -rf "${INSTALL_DIR}/PulseBar.app"
    cp -R "${APP_DIR}" "${INSTALL_DIR}/PulseBar.app"
    open "${INSTALL_DIR}/PulseBar.app"
    echo "==> Installed and launched. Launch-at-login enables itself on first run."
fi
