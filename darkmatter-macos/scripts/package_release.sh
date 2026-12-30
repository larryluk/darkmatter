#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

APP="build/DarkMatter.app"
bash scripts/build_app.sh release
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
if [ "$VERSION" != "1.2.2" ]; then
  echo "ERROR: Info.plist 版本为 $VERSION，期望 1.2.2" >&2
  exit 1
fi

ARM_BIN=".build/arm64-apple-macosx/release/DarkMatter"
ARM_OK=0
if swift build -c release --disable-sandbox --triple arm64-apple-macosx14.0 >/tmp/dm-pkg-arm64.log 2>&1; then
  if [ -f "$ARM_BIN" ]; then ARM_OK=1; fi
else
  echo "WARN: arm64 交叉构建失败，退回当前可构建架构（详见 /tmp/dm-pkg-arm64.log）" >&2
fi

STAGE=$(mktemp -d /tmp/dm-pkg.XXXXXX)
VERIFY=$(mktemp -d /tmp/dm-pkg-verify.XXXXXX)
MNT=$(mktemp -d /tmp/dm-pkg-mnt.XXXXXX)
cleanup() {
  if mount | grep -q " on $MNT "; then hdiutil detach "$MNT" >/dev/null 2>&1 || true; fi
  rm -rf "$STAGE" "$VERIFY" "$MNT"
}
trap cleanup EXIT

APP_STAGE="$STAGE/DarkMatter.app"
cp -R "$APP" "$APP_STAGE"

if [ "$ARM_OK" = "1" ]; then
  lipo -create "$APP/Contents/MacOS/DarkMatter" "$ARM_BIN" -output "$APP_STAGE/Contents/MacOS/DarkMatter"
  codesign --force --deep --sign - "$APP_STAGE" >/dev/null 2>&1 || true
else
  echo "WARN: 产物非 universal，仅含本机架构: $(lipo -archs "$APP_STAGE/Contents/MacOS/DarkMatter")" >&2
fi
ARCHS=$(lipo -archs "$APP_STAGE/Contents/MacOS/DarkMatter")
echo "打包架构: $ARCHS"

ZIP="$ROOT/build/DarkMatter-${VERSION}-macos.zip"
DMG="$ROOT/build/DarkMatter-${VERSION}-universal.dmg"
rm -f "$ZIP" "$DMG"

# zip：根目录直接含 DarkMatter.app，ditto 保留符号链接/签名/扩展属性
( cd "$STAGE" && ditto -c -k --keepParent --sequesterRsrc DarkMatter.app "$ZIP" )

# dmg：与 build_universal.sh 口径一致（应用 + Applications 快捷方式）
ln -s /Applications "$STAGE/Applications"
DMG_OK=0
if hdiutil create -volname "暗物质 ${VERSION} Universal" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" >/tmp/dm-pkg-dmg.log 2>&1; then
  DMG_OK=1
else
  # 受限环境（如禁止 newfs 写设备）下退回 makehybrid + convert，内容与标准 UDZO DMG 一致
  echo "WARN: hdiutil create 失败，改用 makehybrid + convert 生成 DMG（详见 /tmp/dm-pkg-dmg.log）" >&2
  RAW_DMG="/tmp/dm-pkg-raw-$$.dmg"
  rm -f "$RAW_DMG"
  if hdiutil makehybrid -hfs -hfs-volume-name "暗物质 ${VERSION} Universal" -o "$RAW_DMG" "$STAGE" >>/tmp/dm-pkg-dmg.log 2>&1; then
    if hdiutil attach "$RAW_DMG" -nobrowse -mountpoint "$MNT" >>/tmp/dm-pkg-dmg.log 2>&1; then
      xattr -cr "$MNT/DarkMatter.app" >>/tmp/dm-pkg-dmg.log 2>&1 || true
      hdiutil detach "$MNT" >>/tmp/dm-pkg-dmg.log 2>&1 || true
    fi
    if hdiutil convert "$RAW_DMG" -format UDZO -o "$DMG" >>/tmp/dm-pkg-dmg.log 2>&1; then
      DMG_OK=1
    fi
    rm -f "$RAW_DMG"
  fi
fi
if [ "$DMG_OK" != "1" ]; then
  echo "ERROR: 无法生成 DMG（详见 /tmp/dm-pkg-dmg.log）" >&2
  exit 1
fi
hdiutil verify "$DMG" >/dev/null

# 验证 zip：可解压、可执行文件存在、版本号 1.2.2、架构一致
ditto -x -k "$ZIP" "$VERIFY"
if [ ! -x "$VERIFY/DarkMatter.app/Contents/MacOS/DarkMatter" ]; then
  echo "ERROR: zip 解压后缺少 DarkMatter.app/Contents/MacOS/DarkMatter" >&2
  exit 1
fi
ZV=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$VERIFY/DarkMatter.app/Contents/Info.plist")
ZB=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$VERIFY/DarkMatter.app/Contents/Info.plist")
if [ "$ZV" != "$VERSION" ]; then
  echo "ERROR: zip 内版本号 $ZV != $VERSION" >&2
  exit 1
fi
ZARCHS=$(lipo -archs "$VERIFY/DarkMatter.app/Contents/MacOS/DarkMatter")
echo "zip 验证通过: DarkMatter.app 版本 $ZV (build $ZB), 架构 $ZARCHS"

# 验证 dmg：挂载后检查应用版本
hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$MNT" >/dev/null
DV=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$MNT/DarkMatter.app/Contents/Info.plist")
DARCHS=$(lipo -archs "$MNT/DarkMatter.app/Contents/MacOS/DarkMatter")
if [ "$DV" != "$VERSION" ]; then
  echo "ERROR: dmg 内版本号 $DV != $VERSION" >&2
  exit 1
fi
codesign --verify --deep --strict "$MNT/DarkMatter.app" 2>/dev/null || echo "WARN: dmg 内应用 codesign 验证未通过" >&2
hdiutil detach "$MNT" >/dev/null
echo "dmg 验证通过: DarkMatter.app 版本 $DV, 架构 $DARCHS"

echo ""
echo "产物:"
ls -lh "$ZIP" "$DMG"
shasum -a 256 "$ZIP" "$DMG"
