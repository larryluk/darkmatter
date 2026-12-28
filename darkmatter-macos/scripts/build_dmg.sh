#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/DarkMatter.app"
if [ ! -d "$APP" ]; then
  bash scripts/build_app.sh release
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="build/DarkMatter-${VERSION}.dmg"
STAGE=$(mktemp -d /tmp/dm-dmg.XXXXXX)

mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/DarkMatter.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "暗物质 ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" >/dev/null

rm -rf "$STAGE"
hdiutil verify "$DMG" >/dev/null
echo "Built $DMG"
