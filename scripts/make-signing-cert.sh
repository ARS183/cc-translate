#!/bin/bash
# Creates a self-signed code-signing certificate in your login keychain (once).
# build-app.sh signs every build with it, so the app's signature stays the same
# and macOS keeps CCTranslate's Accessibility permission across rebuilds.
# To remove it later: Keychain Access → login → My Certificates → delete it.
set -euo pipefail

NAME="CCTranslate Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "\"$NAME\" already exists."
    exit 0
fi

TMP="$(mktemp -d)"
cleanup() { rm -f "$TMP/key.pem" "$TMP/cert.pem" "$TMP/id.p12"; rmdir "$TMP"; }
trap cleanup EXIT

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -subj "/CN=$NAME" \
    -addext "basicConstraints=critical,CA:false" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null

# Throwaway password, only for moving the key into the keychain.
PASS="$(uuidgen)"
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/id.p12" -passout "pass:$PASS"

# -T lets codesign use the key without asking each time.
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null

echo "Created \"$NAME\" in your login keychain (valid 10 years)."
