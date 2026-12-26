#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$ROOT/dist-blood"
APP="$DIST/Corona.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"

export PATH="$HOME/.blood/bin:$PATH"

echo "Building Corona in Blood (release)..."
cd "$ROOT"
mkdir -p "$MACOS" "$CONTENTS/Resources"

blood build corona.cli.main -o "$MACOS/corona"
blood build corona.app.main -o "$MACOS/CoronaApp"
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
    <string>0.1.1</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST
plutil -lint "$CONTENTS/Info.plist"

codesign --force --sign - "$MACOS/corona"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo ""
echo "Built (Blood):"
echo "  Menu-bar app: $APP"
echo "  CLI binary:   $MACOS/corona"
