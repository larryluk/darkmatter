#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
swift build -c "$CONFIG" --disable-sandbox
BIN=".build/$CONFIG/DarkMatter"
OUT="build/DarkMatter.app"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/DarkMatter"
cp -R Sources/DarkMatter/Resources/ui "$OUT/Contents/Resources/ui"
if [ -d ".build/$CONFIG/DarkMatter_DarkMatter.bundle" ]; then
  cp -R ".build/$CONFIG/DarkMatter_DarkMatter.bundle" "$OUT/Contents/Resources/"
fi
ICON_SRC="Sources/DarkMatter/Resources/AppIcon.png"
if [ -f "$ICON_SRC" ]; then
  ICONSET="/tmp/dm-icon-$$.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  for sz in 16 32 128 256 512; do
    sips -z $sz $sz "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz*2))
    sips -z $sz2 $sz2 "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$OUT/Contents/Resources/AppIcon.icns" >/dev/null 2>&1 || true
  rm -rf "$ICONSET"
fi
cat > "$OUT/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>暗物质</string>
  <key>CFBundleDisplayName</key><string>暗物质</string>
  <key>CFBundleIdentifier</key><string>com.darkmatter.macos</string>
  <key>CFBundleVersion</key><string>122</string>
  <key>CFBundleShortVersionString</key><string>1.2.2</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>DarkMatter</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>暗物质 1.2.2</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict>
</plist>
PLIST
codesign --force --deep --sign - "$OUT" >/dev/null 2>&1 || true
echo "Built $OUT"
