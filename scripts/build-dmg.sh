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

cat > "$STAGE/Install CLI.command" <<'CMD'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$HOME/.local/bin"
if [ -x "/Applications/Corona.app/Contents/MacOS/corona" ]; then
  ln -sf "/Applications/Corona.app/Contents/MacOS/corona" "$HOME/.local/bin/corona"
  echo "Installed CLI symlink: $HOME/.local/bin/corona -> /Applications/Corona.app/Contents/MacOS/corona"
  "$HOME/.local/bin/corona" doctor || true
else
  echo "Drag Corona.app into Applications first, then run this script again."
fi
read -r -p "Press Return to close..." _
CMD
chmod +x "$STAGE/Install CLI.command"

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
