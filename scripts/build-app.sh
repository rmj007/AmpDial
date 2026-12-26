#!/bin/zsh
# Build "AmpDial.app" from the Swift package.
#
#   scripts/build-app.sh            -> "build/AmpDial.app"
#   scripts/build-app.sh --install  -> also copies it to ~/Applications
#
# Works with the Command Line Tools alone (no Xcode project). The app is signed ad hoc,
# not with an Apple Developer ID, so a downloaded copy needs "Open Anyway" once.
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="AmpDial"          # SwiftPM product / executable inside the bundle
DISPLAY_NAME="AmpDial"      # what the user sees: Finder, menu bar, permission prompts
BUNDLE_ID="io.github.rmj007.AmpDial"   # change this if you publish your own version
VERSION="0.9.2"
OUT="build/${DISPLAY_NAME}.app"

echo "Building release binary…"
swift build -c release --product "$APP_NAME"
BIN_DIR="$(swift build -c release --show-bin-path)"
if [[ ! -x "$BIN_DIR/$APP_NAME" ]]; then
    echo "error: expected binary at $BIN_DIR/$APP_NAME" >&2
    exit 1
fi

echo "Assembling $OUT…"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$OUT/Contents/MacOS/$APP_NAME"

# Drop debug symbols: smaller, and they would otherwise carry this machine's folder paths.
strip -S -x "$OUT/Contents/MacOS/$APP_NAME"

# App icon, drawn by a script.
ASSETS="$(mktemp -d)"
swift scripts/make-icon.swift "$ASSETS"
iconutil -c icns "$ASSETS/AppIcon.iconset" -o "$OUT/Contents/Resources/AppIcon.icns"
rm -rf "$ASSETS"

# LSUIElement: menu-bar only, no Dock icon.
# NSLocalNetworkUsageDescription + NSBonjourServices: required for macOS to allow finding
# and talking to the amplifier on the local network (the user is asked once).
cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>${DISPLAY_NAME}</string>
    <key>CFBundleDisplayName</key><string>${DISPLAY_NAME}</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key><string>${APP_NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
    <key>NSHumanReadableCopyright</key><string>© 2026 rmj007. MIT License.</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>${DISPLAY_NAME} finds your Hegel amplifier on the local network and sends it power, volume, mute and input commands.</string>
    <key>NSBonjourServices</key>
    <array><string>_airplay._tcp</string></array>
</dict>
</plist>
PLIST

cp packaging/PrivacyInfo.xcprivacy "$OUT/Contents/Resources/PrivacyInfo.xcprivacy"

# Sign with the App Sandbox entitlements and the hardened runtime.
# "-" is an ad hoc signature: no certificate needed.
codesign --force --sign - --options runtime \
    --entitlements packaging/AmpDial.entitlements \
    --identifier "$BUNDLE_ID" "$OUT"
echo "Built $OUT"

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/${DISPLAY_NAME}.app"
    cp -R "$OUT" "$HOME/Applications/"
    echo "Installed to ~/Applications/${DISPLAY_NAME}.app"
fi
