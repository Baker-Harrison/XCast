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
codesign --force --deep --sign "${SIGN_IDENTITY:--}" "$APP"

echo "Built $APP"
