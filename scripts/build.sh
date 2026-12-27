#!/bin/bash
# Builds build/EdgePad.app. Pass --install to also copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/EdgePad.app

swift build -c release
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/EdgePad" "$app/Contents/MacOS/EdgePad"
if [ ! -f build/EdgePad.icns ]; then
  swift scripts/icon.swift build/EdgePad.iconset
  iconutil -c icns build/EdgePad.iconset -o build/EdgePad.icns
fi
cp build/EdgePad.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.edgepad</string>
  <key>CFBundleName</key><string>EdgePad</string>
  <key>CFBundleExecutable</key><string>EdgePad</string>
  <key>CFBundleIconFile</key><string>EdgePad</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>EdgePad shows the screenshots saved on your Desktop.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>EdgePad shows the screenshots saved in Documents.</string>
</dict></plist>
PLIST

# A real identity keeps the Accessibility permission across rebuilds. Ad hoc signing works
# too, but then macOS asks again after every build.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"

if [ "${1:-}" = "--install" ]; then
  pkill -x EdgePad || true
  ditto "$app" /Applications/EdgePad.app
  open /Applications/EdgePad.app
  echo "Installed and opened /Applications/EdgePad.app"
fi
