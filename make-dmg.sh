#!/bin/bash
# Builds TaboMac and packages it as build/TaboMac.dmg.
# Open the .dmg and double-click TaboMac to install it.
#   ./make-dmg.sh               -> for this Mac's chip
#   UNIVERSAL=1 ./make-dmg.sh   -> Apple Silicon + Intel (needs full Xcode)
set -euo pipefail
cd "$(dirname "$0")"

bash build.sh

DMG="build/TaboMac.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

echo "▸ Creating $DMG"
cp -R build/TaboMac.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Double-click TaboMac to install" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null 2>&1

echo "✓ $DMG is ready. Open it and double-click TaboMac to install it."
