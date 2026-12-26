#!/bin/zsh
# Build AmpDial and package it as build/AmpDial-<version>.dmg, ready to attach to a GitHub Release.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh
APP="build/AmpDial.app"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
DMG="build/AmpDial-${VERSION}.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

ditto "$APP" "$STAGE/AmpDial.app"
ln -s /Applications "$STAGE/Applications"
cp LICENSE "$STAGE/License.txt"
cat > "$STAGE/Read Me First.txt" <<TXT
AmpDial $VERSION: an unofficial Mac remote for Hegel amplifiers

1. Drag AmpDial onto the Applications folder, then eject this disk image.
2. Open AmpDial from Applications. A speaker icon appears in the menu bar
   (there is no Dock icon).
3. macOS will say it cannot check the app, because it is not notarized by Apple.
   If you trust it: System Settings > Privacy & Security, scroll down, click
   "Open Anyway" next to AmpDial. To avoid this step, build it from source.
4. Click Allow when asked about finding devices on your local network.

Requires macOS 15 or later on an Apple silicon Mac. Tested only with an H190.

Not affiliated with or endorsed by Hegel Music Systems AS. Hegel is their trademark.
Provided without warranty; see License.txt.
TXT
rm -f "$DMG"
hdiutil create -quiet -volname "AmpDial $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
echo "Built $DMG"
shasum -a 256 "$DMG"
