#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/Tangbell.app"
ARCH="$(uname -m)"

echo "Tangbell derleniyor ($ARCH)…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

/usr/bin/swiftc \
  -O \
  -swift-version 5 \
  -target "${ARCH}-apple-macos13.0" \
  -o "$APP/Contents/MacOS/Tangbell" \
  "$ROOT"/Sources/*.swift

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/tangbell-plugin.js" "$APP/Contents/Resources/tangbell-plugin.js"

# Localized resources: every Resources/<lang>.lproj goes into the bundle.
for LPROJ in "$ROOT"/Resources/*.lproj; do
  [ -d "$LPROJ" ] || continue
  cp -R "$LPROJ" "$APP/Contents/Resources/"
done

ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
/usr/bin/swift "$ROOT/scripts/MakeIcon.swift" "$ICONSET" "$ROOT/Resources/tangbell-logo.png" >/dev/null
/usr/bin/iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

/usr/bin/codesign --force --sign - "$APP" >/dev/null

echo "Hazır: $APP"
