#!/bin/bash
# Regenerates assets/AppIcon.icns from assets/icon.jpg.
# The source art should be square (1024×1024 covers the largest icns size).
# All required sizes are resampled with sips and packed with iconutil; macOS
# applies the squircle mask to full-bleed square art automatically.
# Usage: Scripts/make-icon.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/assets/icon.jpg"
OUT="$ROOT/assets/AppIcon.icns"
SET="$ROOT/.build/AppIcon.iconset"

[[ -f "$SRC" ]] || { echo "Missing $SRC — drop a square image there first." >&2; exit 1; }

rm -rf "$SET"
mkdir -p "$SET"

render() { # <pixels> <filename>
    sips -s format png -z "$1" "$1" "$SRC" --out "$SET/$2" >/dev/null
}

render 16    "icon_16x16.png"
render 32    "icon_16x16@2x.png"
render 32    "icon_32x32.png"
render 64    "icon_32x32@2x.png"
render 128   "icon_128x128.png"
render 256   "icon_128x128@2x.png"
render 256   "icon_256x256.png"
render 512   "icon_256x256@2x.png"
render 512   "icon_512x512.png"
render 1024  "icon_512x512@2x.png"

iconutil -c icns "$SET" -o "$OUT"
rm -rf "$SET"

echo "Wrote $OUT"
