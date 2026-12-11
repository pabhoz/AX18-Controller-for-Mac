#!/bin/bash
# Builds "AX18 Controller.app" into ./dist: universal (Apple Silicon + Intel), release,
# ad-hoc signed. Not notarized: see docs/INSTALL.md for the first-launch steps.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
ARCHS=(--arch arm64 --arch x86_64)

swift build -c release "${ARCHS[@]}" --product AX18Control
swift build -c release "${ARCHS[@]}" --product ax18
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

APP="dist/AX18 Controller.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/AX18Control" "$APP/Contents/MacOS/AX18Control"
cp "$BIN/ax18" dist/ax18

# App icon: assets/AppIcon.png (1024 px) → AppIcon.icns with every size macOS asks for.
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s assets/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) assets/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>AX18 Controller</string>
  <key>CFBundleDisplayName</key><string>AX18 Controller</string>
  <key>CFBundleIdentifier</key><string>io.github.pabhoz.ax18controller</string>
  <key>CFBundleExecutable</key><string>AX18Control</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>AX18 Controller for Mac · GPL-3.0</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
codesign --force --sign - dist/ax18
echo "listo: $APP ($(lipo -archs "$APP/Contents/MacOS/AX18Control")) v$VERSION"
