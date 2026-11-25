#!/bin/bash
# Builds the oh-my-repos app + widget extension and wraps them into a
# launchable .app bundle (host binary + PlugIns/oh-my-repos-widget.appex).
# Usage: Scripts/install.sh [debug|release]   (default: release)
set -euo pipefail

APP_NAME="oh-my-repos"
WIDGET_NAME="oh-my-repos-widget"
BUNDLE_ID="com.eugenius.oh-my-repos"
VERSION="0.8.0"
CONFIG="${1:-release}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/build/App/$APP_NAME.app"

echo "Building app ($CONFIG)…"
(cd "$ROOT" && swift build -c "$CONFIG" --product "$APP_NAME")

echo "Building widget ($CONFIG)…"
(cd "$ROOT" && swift build -c "$CONFIG" --product "$WIDGET_NAME")

BIN="$ROOT/.build/$CONFIG/$APP_NAME"
WIDGET_BIN="$ROOT/.build/$CONFIG/$WIDGET_NAME"
[[ -f "$BIN" ]] || { echo "Build did not produce $BIN" >&2; exit 1; }
[[ -f "$WIDGET_BIN" ]] || { echo "Build did not produce $WIDGET_BIN" >&2; exit 1; }

# Prefer a real signing identity (required for widget registration);
# fall back to ad-hoc when none exists.
SIGN_ID="-"
IDENTITY="$(/usr/bin/security find-identity -v -p codesigning 2>/dev/null | grep -oE '"[^"]+"' | head -1 | tr -d '"' || true)"
if [[ -n "$IDENTITY" ]]; then
    SIGN_ID="$IDENTITY"
    echo "Signing with identity: $SIGN_ID"
else
    echo "No signing identity found — using ad-hoc signing (widget will NOT register; see README)."
fi

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/PlugIns" "$APP_DIR/Contents/Resources"

# ---------------------------------------------------------------------------
# Widget extension bundle (.appex)
# ---------------------------------------------------------------------------
WIDGET_DIR="$APP_DIR/Contents/PlugIns/$WIDGET_NAME.appex"
mkdir -p "$WIDGET_DIR/Contents/MacOS"
cp "$WIDGET_BIN" "$WIDGET_DIR/Contents/MacOS/$WIDGET_NAME"

cat > "$WIDGET_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>oh-my-repos</string>
    <key>CFBundleExecutable</key>
    <string>${WIDGET_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}.widget</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${WIDGET_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>XPC!</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key>
        <string>com.apple.widgetkit-extension</string>
    </dict>
</dict>
</plist>
PLIST

# Ad-hoc signature so the extension loads locally.
codesign --force --sign "$SIGN_ID" "$WIDGET_DIR"

# ---------------------------------------------------------------------------
# Host app bundle
# ---------------------------------------------------------------------------
cp "$BIN" "$APP_DIR/Contents/MacOS/$APP_NAME"

# App icon — regenerate from assets/icon.jpg via Scripts/make-icon.sh
if [[ -f "$ROOT/assets/AppIcon.icns" ]]; then
    cp "$ROOT/assets/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
else
    echo "Note: assets/AppIcon.icns missing — bundle keeps the generic icon (run Scripts/make-icon.sh)."
fi

# Menu bar art — regenerate from any image via Scripts/make-menubar-icon.sh
if [[ -f "$ROOT/assets/menubar-icon.png" ]]; then
    cp "$ROOT/assets/menubar-icon.png" "$APP_DIR/Contents/Resources/MenuBarIcon.png"
fi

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
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Ad-hoc signature so the bundle launches locally without Gatekeeper prompts.
codesign --force --sign "$SIGN_ID" "$APP_DIR"

# Keep the /Applications copy fresh when the user installed it there
# (widgets only register from /Applications).
if [ -d "/Applications/$APP_NAME.app" ]; then
    ditto "$APP_DIR" "/Applications/$APP_NAME.app"
    echo "Refreshed /Applications/$APP_NAME.app"
fi

echo "Built $APP_DIR"
echo "Widget: $WIDGET_DIR"
