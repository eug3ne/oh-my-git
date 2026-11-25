#!/bin/bash
# Builds assets/menubar-icon.png from any source art (JPEG/PNG/WebP…):
# converts to PNG, strips a uniform background (Scripts/strip-bg.swift —
# safe no-op on gradient/photo art), crops tight to the glyph and downsizes
# to 256px — plenty for a 16–18pt status item, including retina.
# Usage: Scripts/make-menubar-icon.sh <source-image> [tolerance=32]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/assets/menubar-icon.png"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

SRC="${1:-}"
TOL="${2:-32}"
[[ -n "$SRC" && -f "$SRC" ]] || { echo "Usage: $0 <source-image> [tolerance]" >&2; exit 1; }

sips -s format png "$SRC" --out "$TMP/raw.png" >/dev/null
swift "$ROOT/Scripts/strip-bg.swift" "$TMP/raw.png" "$TMP/glyph.png" "$TOL"
sips -s format png -Z 256 "$TMP/glyph.png" --out "$OUT" >/dev/null
sips -g pixelWidth -g pixelHeight "$OUT"
echo "Wrote $OUT"
