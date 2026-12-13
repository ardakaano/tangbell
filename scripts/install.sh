#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="/Applications/Mandalina Zili.app"

"$ROOT/scripts/build.sh"

pkill -f "Mandalina Zili.app/Contents/MacOS/Mandalina" 2>/dev/null || true
sleep 0.5
rm -rf "$TARGET"
/usr/bin/ditto "$ROOT/build/Mandalina Zili.app" "$TARGET"
/usr/bin/codesign --verify --deep --strict "$TARGET"

open "$TARGET"
echo "Kuruldu ve açıldı: $TARGET"
