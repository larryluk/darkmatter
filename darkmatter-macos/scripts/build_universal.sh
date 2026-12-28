#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -d build/DarkMatter.app ]; then
  bash scripts/build_app.sh release
fi
if [ ! -f .build/arm64-apple-macosx/release/DarkMatter ]; then
  swift build -c release --triple arm64-apple-macosx14.0
fi
X86_BIN="build/DarkMatter.app/Contents/MacOS/DarkMatter"
ARM_BIN=".build/arm64-apple-macosx/release/DarkMatter"
STAGE=$(mktemp -d /tmp/dm-univ.XXXXXX)
cp -R build/DarkMatter.app "$STAGE/DarkMatter.app"
lipo -create "$X86_BIN" "$ARM_BIN" -output "$STAGE/DarkMatter.app/Contents/MacOS/DarkMatter"
codesign --force --deep --sign - "$STAGE/DarkMatter.app" >/dev/null 2>&1 || true
ln -s /Applications "$STAGE/Applications"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$STAGE/DarkMatter.app/Contents/Info.plist")
DMG="build/DarkMatter-${VERSION}-universal.dmg"
rm -f "$DMG"
hdiutil create -volname "暗物质 ${VERSION} Universal" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" >/dev/null
lipo -archs "$STAGE/DarkMatter.app/Contents/MacOS/DarkMatter"
rm -rf "$STAGE"
hdiutil verify "$DMG" >/dev/null
echo "Built $DMG"
