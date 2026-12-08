#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$ROOT/dist"
APP="$DIST/Corona.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"

echo "Building Corona (release)..."
cd "$ROOT"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
rm -rf "$APP"
mkdir -p "$MACOS" "$CONTENTS/Resources"

cp "$BIN_DIR/CoronaApp" "$MACOS/CoronaApp"
cp "$BIN_DIR/corona" "$MACOS/corona"
chmod +x "$MACOS/CoronaApp" "$MACOS/corona"

# Generate native macOS AppIcon.icns
ICONSET="$DIST/AppIcon.iconset"
rm -rf "$ICONSET"
swift "$ROOT/scripts/make-icon.swift" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>CoronaApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>dev.kikocoelho.corona</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Corona</string>
    <key>CFBundleDisplayName</key>
    <string>Corona</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
PLIST

# Ad-hoc sign so macOS Gatekeeper & HID/Power APIs run smoothly locally.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo ""
echo "Built:"
echo "  Menu-bar app: $APP"
echo "  CLI binary:   $BIN_DIR/corona"
echo ""
echo "Install locally:"
echo "  cp -R \"$APP\" /Applications/Corona.app && open /Applications/Corona.app"
echo "  mkdir -p ~/.local/bin && ln -sf \"$BIN_DIR/corona\" ~/.local/bin/corona"
