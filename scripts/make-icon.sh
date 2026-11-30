#!/bin/bash
# Regenerates Resources/AppIcon.icns from scripts/make-icon.swift.
# Only needed when the icon design changes — build.sh uses the committed .icns.
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
xcrun swift scripts/make-icon.swift "$TMP/AppIcon.iconset"
iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
cp "$TMP/AppIcon.iconset/icon_512x512@2x.png" docs/images/icon.png
echo "✅ Wrote Resources/AppIcon.icns and docs/images/icon.png"
