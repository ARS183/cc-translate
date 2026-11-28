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
# macOS ties the Accessibility permission to the signature. Signing every build with
# the same certificate keeps the permission; ad-hoc signing changes it every build.
# Order: $SIGN_IDENTITY, an Apple Development certificate, the local certificate
# from scripts/make-signing-cert.sh, then ad-hoc as a last resort.
IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
    IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $2; exit }')"
fi
if [ -z "$IDENTITY" ] && security find-certificate -c "CCTranslate Local Signing" >/dev/null 2>&1; then
    IDENTITY="CCTranslate Local Signing"
fi

# Quit a running copy before replacing it.
pkill -x "$APP_NAME" 2>/dev/null || true

if [ -n "$IDENTITY" ]; then
    codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
    echo "Signed with: $IDENTITY"
else
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
    # The old grant no longer matches; clear it so macOS asks again on launch.
    tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
    echo "Signed ad-hoc: grant Accessibility again after launch."
    echo "Run scripts/make-signing-cert.sh once to keep the permission across rebuilds."
fi

mkdir -p "$DEST"
rm -rf "$DEST/$APP_NAME.app"
cp -R "$APP" "$DEST/"

echo "Installed: $DEST/$APP_NAME.app"
echo "Start it:  open \"$DEST/$APP_NAME.app\""
