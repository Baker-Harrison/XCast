#!/usr/bin/env bash
# Builds XCast.app into ./build.
#
#   scripts/build-app.sh                 # release build for this Mac's architecture
#   UNIVERSAL=1 scripts/build-app.sh     # arm64 + x86_64
#   SIGN_IDENTITY="Developer ID Application: ..." scripts/build-app.sh
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
CONFIG="${CONFIG:-release}"
APP="$ROOT/build/XCast.app"

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

echo "==> Building ($CONFIG)"
swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/XCast" "$APP/Contents/MacOS/XCast"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

echo "==> Generating icon"
if "$ROOT/scripts/make-icon.sh" "$APP/Contents/Resources/AppIcon.icns"; then
  :
else
  echo "    (icon generation skipped)"
fi

echo "==> Signing"
# Sign with a real identity when there is one: macOS ties permissions (Accessibility,
# Screen Recording…) to the signature, and an ad-hoc signature changes on every build,
# which would make macOS forget them after each rebuild.
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/"/ {print $2; exit}')"
fi
codesign --force --deep --sign "${SIGN_IDENTITY:--}" "$APP"
echo "    signed with: ${SIGN_IDENTITY:-ad-hoc}"

echo "Built $APP"
