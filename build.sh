#!/bin/bash
# Builds Proofline.app and Proofline.dmg next to this script.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(tr -d '[:space:]' < VERSION)"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Proofline"

rm -rf Proofline.app
mkdir -p Proofline.app/Contents/MacOS Proofline.app/Contents/Resources
cp Assets/AppIcon.icns Proofline.app/Contents/Resources/
cp "$BIN" Proofline.app/Contents/MacOS/Proofline
cat > Proofline.app/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Proofline</string>
    <key>CFBundleIdentifier</key><string>local.proofline</string>
    <key>CFBundleExecutable</key><string>Proofline</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - Proofline.app

# Disk image with the usual drag-to-Applications layout.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R Proofline.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname Proofline -srcfolder "$STAGE" -ov -format UDZO Proofline.dmg

echo "Done. Run: open Proofline.dmg"
