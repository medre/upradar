#!/bin/bash
# Builds Upradar.app from source.
#
# Usage:
#   ./build.sh               # build for this Mac's architecture
#   UNIVERSAL=1 ./build.sh   # build a universal binary (Apple Silicon + Intel)
#
# Requires Xcode or the Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"

APP="Upradar.app"
MIN_MACOS="13.0"
SDK="$(xcrun --show-sdk-path --sdk macosx)"
BIN="$APP/Contents/MacOS/Upradar"

rm -rf "$APP" .build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" .build

compile() { # $1 = arch, $2 = output
  xcrun swiftc -O -parse-as-library \
    -sdk "$SDK" \
    -target "$1-apple-macos$MIN_MACOS" \
    Sources/Upradar.swift \
    -o "$2"
}

if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  compile arm64  .build/Upradar-arm64
  compile x86_64 .build/Upradar-x86_64
  lipo -create .build/Upradar-arm64 .build/Upradar-x86_64 -output "$BIN"
else
  compile "$(uname -m)" "$BIN"
fi

cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

echo "✅ Built $APP ($(lipo -archs "$BIN"))"
echo "Install:  mv $APP /Applications/ && open /Applications/$APP"
