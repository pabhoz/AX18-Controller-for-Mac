#!/bin/bash
# Builds "AX18 Controller.app" into ./dist (release build, ad-hoc signed, local use only).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product AX18Control
swift build -c release --product ax18

APP="dist/AX18 Controller.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/AX18Control "$APP/Contents/MacOS/AX18Control"
cp .build/release/ax18 dist/ax18

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>AX18 Controller</string>
  <key>CFBundleDisplayName</key><string>AX18 Controller</string>
  <key>CFBundleIdentifier</key><string>local.ax18.control</string>
  <key>CFBundleExecutable</key><string>AX18Control</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>AX18 Controller for Mac · GPL-3.0</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "listo: $APP"
