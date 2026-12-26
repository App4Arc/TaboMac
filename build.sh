#!/bin/bash
# Builds TaboMac.app. Run on macOS 14+ with Xcode or the Command Line Tools installed.
#   ./build.sh            -> build/TaboMac.app
#   ./build.sh --install  -> also copies it to /Applications and opens it
set -euo pipefail
cd "$(dirname "$0")"

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)   # universal binary, needs full Xcode
fi

echo "▸ Compiling (release)…"
swift build -c release "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}"

BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}" --show-bin-path)"
APP="build/TaboMac.app"

echo "▸ Packaging $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/TaboMac" "$APP/Contents/MacOS/TaboMac"
strip -S "$APP/Contents/MacOS/TaboMac"   # debug info names folders on this Mac
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

# ── Signing ────────────────────────────────────────────────────────────────
# macOS remembers Accessibility and Screen Recording permission per
# signing identity. Ad-hoc signatures change on every build, so macOS kept
# asking again. We create one local self-signed certificate, once, and reuse it,
# so permissions stick across launches, logins and future updates.
IDENTITY="TaboMac Local Signing"
LOGIN_KC="$HOME/Library/Keychains/login.keychain-db"
# Reuse the certificate made for ClipoMac, if it exists, so you aren't asked to
# trust a second one.
for name in "ClipoMac Local Signing" "ClipVault Local Signing"; do
    if security find-identity -p codesigning "$LOGIN_KC" 2>/dev/null | grep -q "\"$name\""; then
        IDENTITY="$name"
        break
    fi
done

ensure_identity() {
    security find-identity -p codesigning "$LOGIN_KC" 2>/dev/null | grep -q "\"$IDENTITY\"" && return 0

    echo "▸ Creating a local signing certificate (one time only)"
    echo "  macOS may ask for your login password to trust it. This happens once."
    # Only this account can read the folder. It holds the key for a moment, and
    # goes away even if this is interrupted.
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    cat > "$tmp/cert.cnf" <<CNF
[ req ]
distinguished_name = dn
prompt = no
x509_extensions = ext
[ dn ]
CN = $IDENTITY
[ ext ]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/cert.cnf" \
        -keyout "$tmp/key.pem" -out "$tmp/cert.pem" >/dev/null 2>&1 || return 1
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$IDENTITY" \
        -out "$tmp/id.p12" -passout pass:tabomac >/dev/null 2>&1 || return 1
    # -x: the key can't be taken out of the keychain again.
    security import "$tmp/id.p12" -k "$LOGIN_KC" -P tabomac -x -T /usr/bin/codesign >/dev/null 2>&1 || return 1
    security add-trusted-cert -r trustRoot -p codeSign -k "$LOGIN_KC" "$tmp/cert.pem" >/dev/null 2>&1 || true
    security find-identity -p codesigning "$LOGIN_KC" 2>/dev/null | grep -q "\"$IDENTITY\""
}

# Hardened runtime: macOS blocks other programs from injecting code into TaboMac
# or attaching a debugger to read its memory. It also blocks controlling music
# apps and reading the calendar, unless the entitlements ask for them.
SIGN_FLAGS=(--force --options runtime --entitlements Resources/TaboMac.entitlements)

if [[ -n "${DEVELOPER_ID:-}" ]]; then
    # Public release: your Apple "Developer ID Application" certificate.
    # Example: DEVELOPER_ID="Developer ID Application: Mahmudul Mashrafe (TEAMID1234)"
    echo "▸ Signing for release with $DEVELOPER_ID"
    codesign "${SIGN_FLAGS[@]}" --timestamp --sign "$DEVELOPER_ID" "$APP"
elif [[ "${ADHOC:-0}" != "1" ]] && ensure_identity \
   && codesign "${SIGN_FLAGS[@]}" --sign "$IDENTITY" "$APP" >/dev/null 2>&1; then
    echo "▸ Signed with \"$IDENTITY\" (permissions will be remembered)"
else
    echo "▸ Signing (ad-hoc). Note: macOS will ask for the permissions again after each rebuild."
    codesign "${SIGN_FLAGS[@]}" --sign - "$APP"
fi
codesign --verify --strict "$APP" && echo "  ✓ Signature verified"

if [[ "${1:-}" == "--install" ]]; then
    echo "▸ Installing to /Applications"
    pkill -x TaboMac 2>/dev/null || true
    rm -rf /Applications/TaboMac.app
    cp -R "$APP" /Applications/
    open /Applications/TaboMac.app
    echo "✓ TaboMac is running. Look for the two windows icon in your menu bar."
else
    echo "✓ Built $APP  (run ./build.sh --install to install and launch)"
fi
