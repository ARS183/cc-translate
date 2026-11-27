#!/bin/bash
# Builds CCTranslate.app and installs it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME=CCTranslate
BUNDLE_ID=com.cctranslate.app
DEST="${DEST:-$HOME/Applications}"
APP="build/$APP_NAME.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/$APP_NAME"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"

# Quit a running copy before replacing it.
pkill -x "$APP_NAME" 2>/dev/null || true

# The Accessibility grant is tied to the code signature, which changes on every
# ad-hoc build. Clear the stale entry so macOS asks again on next launch.
tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true

mkdir -p "$DEST"
rm -rf "$DEST/$APP_NAME.app"
cp -R "$APP" "$DEST/"

echo "Installed: $DEST/$APP_NAME.app"
echo "Start it:  open \"$DEST/$APP_NAME.app\""
