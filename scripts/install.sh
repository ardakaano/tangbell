#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="/Applications/Tangbell.app"

"$ROOT/scripts/build.sh"

pkill -f "Tangbell.app/Contents/MacOS/Tangbell" 2>/dev/null || true
sleep 0.5
rm -rf "$TARGET"
/usr/bin/ditto "$ROOT/build/Tangbell.app" "$TARGET"
/usr/bin/codesign --verify --deep --strict "$TARGET"

open "$TARGET"
echo "Kuruldu ve açıldı: $TARGET"
