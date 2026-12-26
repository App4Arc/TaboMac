#!/bin/bash
# Builds TaboMac and packages it as build/TaboMac.dmg.
# Open the .dmg and drag TaboMac onto the Applications folder.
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
hdiutil create -volname "TaboMac" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null 2>&1

echo "✓ $DMG is ready. Open it and drag TaboMac onto Applications."
