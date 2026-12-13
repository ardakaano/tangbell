#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/Mandalina Zili.app"
ARCH="$(uname -m)"

echo "Mandalina Zili derleniyor ($ARCH)…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

/usr/bin/swiftc \
  -O \
  -swift-version 5 \
  -target "${ARCH}-apple-macos13.0" \
  -o "$APP/Contents/MacOS/Mandalina" \
  "$ROOT"/Sources/*.swift

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/mandalina-plugin.js" "$APP/Contents/Resources/mandalina-plugin.js"

ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
/usr/bin/swift "$ROOT/scripts/MakeIcon.swift" "$ICONSET" "$ROOT/Resources/mandalina-logo.png" >/dev/null
/usr/bin/iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

/usr/bin/codesign --force --sign - "$APP" >/dev/null

echo "Hazır: $APP"
