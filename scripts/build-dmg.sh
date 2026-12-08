#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${CORONA_VERSION:-0.1.0}"
ARCH="$(uname -m)"
DIST="$ROOT/dist"
STAGE="$DIST/dmg-stage"
APP="$DIST/Corona.app"
DMG_NAME="Corona-${VERSION}-${ARCH}.dmg"
DMG_PATH="$DIST/$DMG_NAME"

# 1. Build signed release Corona.app (includes CoronaApp + corona CLI + AppIcon.icns)
"$ROOT/scripts/bundle-app.sh"

# 2. Prepare clean DMG staging directory with drag-to-Applications symlink + CLI helper
rm -rf "$STAGE" "$DMG_PATH"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/Corona.app"
ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/Install CLI + Auto-Start.command" <<'CMD'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$HOME/.local/bin" "$HOME/Library/LaunchAgents"
if [ -x "/Applications/Corona.app/Contents/MacOS/corona" ]; then
  ln -sf "/Applications/Corona.app/Contents/MacOS/corona" "$HOME/.local/bin/corona"
  echo "Installed CLI symlink: $HOME/.local/bin/corona"

  PLIST="$HOME/Library/LaunchAgents/dev.kikocoelho.corona.plist"
  cat > "$PLIST" <<'AGENT'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>dev.kikocoelho.corona</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Applications/Corona.app/Contents/MacOS/CoronaApp</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
</dict>
</plist>
AGENT
  launchctl bootout "gui/$(id -u)/dev.kikocoelho.corona" >/dev/null 2>&1 || true
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  echo "Enabled Launch at Login (Corona will start on boot and stay in your menu bar)."
  "$HOME/.local/bin/corona" doctor || true
else
  echo "Drag Corona.app into Applications first, then run this script again."
fi
read -r -p "Press Return to close..." _
CMD
chmod +x "$STAGE/Install CLI + Auto-Start.command"

# 3. Create compressed UDZO disk image
echo "Packaging $DMG_PATH..."
hdiutil create \
  -volname "Corona" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

rm -rf "$STAGE"

# 4. Verify integrity
hdiutil verify "$DMG_PATH"

echo ""
echo "Ready to install:"
echo "  $DMG_PATH"
echo "  Size: $(du -h "$DMG_PATH" | awk '{print $1}')"
