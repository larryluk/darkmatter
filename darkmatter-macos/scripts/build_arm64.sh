#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TRIPLE="arm64-apple-macosx14.0"
BASE_APP="build/DarkMatter.app"
if [ ! -d "$BASE_APP" ]; then
  bash scripts/build_app.sh release
fi

swift build -c release --triple "$TRIPLE"
BIN=".build/arm64-apple-macosx/release/DarkMatter"
RES_BUNDLE=".build/arm64-apple-macosx/release/DarkMatter_DarkMatter.bundle"
APP="build/arm64/DarkMatter.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DarkMatter"
cp -R Sources/DarkMatter/Resources/ui "$APP/Contents/Resources/ui"
if [ -d "$RES_BUNDLE" ]; then
  cp -R "$RES_BUNDLE" "$APP/Contents/Resources/"
fi
cp "$BASE_APP/Contents/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$BASE_APP/Contents/Resources/AppIcon.icns" ]; then
  cp "$BASE_APP/Contents/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="build/DarkMatter-${VERSION}-arm64.dmg"
STAGE=$(mktemp -d /tmp/dm-dmg-arm64.XXXXXX)
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/DarkMatter.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "暗物质 ${VERSION} Apple Silicon" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" >/dev/null
rm -rf "$STAGE"
hdiutil verify "$DMG" >/dev/null
echo "Built $DMG"
lipo -archs "$APP/Contents/MacOS/DarkMatter"
