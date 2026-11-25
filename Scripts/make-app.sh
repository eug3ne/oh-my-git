#!/bin/bash
# Builds the oh-my-repos binary and wraps it in a launchable .app bundle.
# Usage: Scripts/make-app.sh [debug|release]   (default: release)
set -euo pipefail

APP_NAME="oh-my-repos"
BUNDLE_ID="com.eugenius.oh-my-repos"
CONFIG="${1:-release}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/build/App/$APP_NAME.app"

echo "Building ($CONFIG)…"
(cd "$ROOT" && swift build -c "$CONFIG")

BIN="$ROOT/.build/$CONFIG/$APP_NAME"
[[ -f "$BIN" ]] || { echo "Build did not produce $BIN" >&2; exit 1; }

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
cp "$BIN" "$APP_DIR/Contents/MacOS/$APP_NAME"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>oh-my-repos</string>
    <key>CFBundleDisplayName</key>
    <string>oh-my-repos</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Ad-hoc signature so the bundle launches locally without Gatekeeper prompts.
codesign --force --sign - "$APP_DIR"

echo "Built $APP_DIR"
