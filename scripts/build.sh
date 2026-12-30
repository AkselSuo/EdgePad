#!/bin/bash
# Builds build/EdgePad.app. Pass --install to also copy it to /Applications.
#
# scripts/release.sh sets these for the version people download:
#   VERSION        the version number
#   ARCHS          processors to build for, such as "arm64 x86_64"
#   SIGN_IDENTITY  the certificate to sign with
#   SIGN_KEYCHAIN  the keychain the certificate is in, if it is not one of yours
#   UPDATE_FEED    where the app looks for new versions; without it there is no Update button
#   UPDATE_KEY     the public key that updates have to be signed for
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/EdgePad.app
version=${VERSION:-1.0}

flags=(-c release)
for arch in ${ARCHS:-}; do flags+=(--arch "$arch"); done
swift build "${flags[@]}"
products=$(swift build "${flags[@]}" --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
install -m 755 "$products/EdgePad" "$app/Contents/MacOS/EdgePad"
if ! otool -l "$app/Contents/MacOS/EdgePad" | grep -q '@executable_path/../Frameworks'; then
  install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/EdgePad"
fi
sparkle="$app/Contents/Frameworks/Sparkle.framework"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$sparkle"
# Only sandboxed apps need the helpers, and nothing needs the headers once it is built.
for part in XPCServices Headers PrivateHeaders Modules; do
  rm -rf "$sparkle/$part" "$sparkle/Versions/B/$part"
done
if [ ! -f build/EdgePad.icns ]; then
  swift scripts/icon.swift build/EdgePad.iconset
  iconutil -c icns build/EdgePad.iconset -o build/EdgePad.icns
fi
cp build/EdgePad.icns "$app/Contents/Resources/"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$app/Contents/Resources/Sparkle license.txt"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.edgepad</string>
  <key>CFBundleName</key><string>EdgePad</string>
  <key>CFBundleExecutable</key><string>EdgePad</string>
  <key>CFBundleIconFile</key><string>EdgePad</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>EdgePad shows the screenshots saved on your Desktop.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>EdgePad shows the screenshots saved in Documents.</string>
</dict></plist>
PLIST
if [ -n "${UPDATE_FEED:-}" ]; then
  plist="$app/Contents/Info.plist"
  plutil -insert SUFeedURL -string "$UPDATE_FEED" "$plist"
  plutil -insert SUPublicEDKey -string "$UPDATE_KEY" "$plist"
  plutil -insert SUEnableAutomaticChecks -bool true "$plist"
  # Both the list of versions and the download have to be signed, before anything is unpacked.
  plutil -insert SURequireSignedFeed -bool true "$plist"
  plutil -insert SUVerifyUpdateBeforeExtraction -bool true "$plist"
fi

# A real identity keeps the Accessibility permission across rebuilds. Ad hoc signing works
# too, but then macOS asks again after every build.
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID/ {print $2; exit}')}
for part in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app"; do
  codesign --force --sign "${identity:--}" ${SIGN_KEYCHAIN:+--keychain "$SIGN_KEYCHAIN"} "$part"
done
codesign --verify --deep --strict "$app"
echo "Built $app"

if [ "${1:-}" = "--install" ]; then
  pkill -x EdgePad || true
  ditto "$app" /Applications/EdgePad.app
  open /Applications/EdgePad.app
  echo "Installed and opened /Applications/EdgePad.app"
fi
