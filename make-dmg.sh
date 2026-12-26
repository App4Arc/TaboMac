#!/bin/bash
# Builds TaboMac and packages it as build/TaboMac.dmg.
# Opening the .dmg shows one "Install TaboMac" icon. Double-clicking it starts
# the setup assistant.
#   ./make-dmg.sh               -> for this Mac's chip
#   UNIVERSAL=1 ./make-dmg.sh   -> Apple Silicon + Intel (needs full Xcode)
set -euo pipefail
cd "$(dirname "$0")"

bash build.sh

DMG="build/TaboMac.dmg"
APP="Install TaboMac.app"
WORK="$(mktemp -d)"
DISK=""
cleanup() {
    if [[ -n "$DISK" ]]; then hdiutil detach "$DISK" -quiet || true; fi
    rm -rf "$WORK"
}
trap cleanup EXIT

echo "▸ Creating $DMG"
mkdir -p "$WORK/stage/.background" "$WORK/disk"
cp -R build/TaboMac.app "$WORK/stage/$APP"
# One file with both sizes, so it is sharp on Retina screens.
tiffutil -cathidpicheck Design/dmg-background.png Design/dmg-background@2x.png \
    -out "$WORK/stage/.background/background.tiff" >/dev/null 2>&1
hdiutil create -volname "TaboMac" -srcfolder "$WORK/stage" -fs HFS+ -format UDRW "$WORK/rw.dmg" >/dev/null

DISK="$WORK/disk"
hdiutil attach -readwrite -nobrowse -noautoopen -mountpoint "$DISK" "$WORK/rw.dmg" >/dev/null 2>&1
python3 Design/dmg_layout.py "$DISK" ".background/background.tiff" "$APP"
cp Resources/AppIcon.icns "$DISK/.VolumeIcon.icns"
if command -v SetFile >/dev/null; then
    SetFile -c icnC "$DISK/.VolumeIcon.icns"
    SetFile -a C "$DISK"
fi
rm -rf "$DISK/.fseventsd"
sync
hdiutil detach "$DISK" -quiet
DISK=""

hdiutil convert "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -ov -o "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null 2>&1

echo "✓ $DMG is ready. Open it and double-click \"Install TaboMac\"."
