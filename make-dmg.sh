#!/usr/bin/env bash
# 把 App 打包成可直接下载安装的 DMG
#
# 用法：
#   ./make-dmg.sh              重新编译（Universal）并打包
#   ./make-dmg.sh --no-build   直接用 build/ 里现成的产物打包
#   UNIVERSAL=0 ./make-dmg.sh  只编译当前架构
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$ROOT/build/PeripheralBattery.app"
DIST="$ROOT/dist"
STAGE="$ROOT/.build/dmg-root"
NO_BUILD=0

for arg in "$@"; do
  case "$arg" in
    --no-build) NO_BUILD=1 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "未知参数: $arg"; exit 2 ;;
  esac
done

if [[ $NO_BUILD -eq 0 ]]; then
  echo "==> 编译 App（UNIVERSAL=${UNIVERSAL:-1}）…"
  UNIVERSAL="${UNIVERSAL:-1}" "$ROOT/build.sh"
fi
[[ -d "$APP" ]] || { echo "缺少构建产物: $APP（先跑 ./build.sh）"; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
ARCHS=$(lipo -archs "$APP/Contents/MacOS/PeripheralBattery" 2>/dev/null || echo "unknown")
OUT="$DIST/PeripheralBattery-$VERSION.dmg"
VOL_NAME="外设电量 $VERSION"

echo "==> 版本 $VERSION（$ARCHS）"
rm -rf "$STAGE"
mkdir -p "$STAGE" "$DIST"
cp -R "$APP" "$STAGE/PeripheralBattery.app"
ln -s /Applications "$STAGE/Applications"

ARCH_TEXT="Apple Silicon"
if [[ "$ARCHS" == *"arm64"* && "$ARCHS" == *"x86_64"* ]]; then
  ARCH_TEXT="Apple Silicon 与 Intel（Universal）"
elif [[ "$ARCHS" == *"x86_64"* ]]; then
  ARCH_TEXT="Intel"
fi

cat > "$STAGE/安装说明.txt" <<EOF
外设电量 · PeripheralBattery $VERSION
====================================

安装：
  1. 把「外设电量.app」拖进右边的 Applications（应用程序）文件夹
  2. 第一次打开如果系统提示「无法验证开发者」或「已损坏」：
     - 系统设置 → 隐私与安全性 → 拉到最下面 → 点「仍要打开」
     - 或右键 App → 打开
     - 或终端执行： xattr -dr com.apple.quarantine /Applications/PeripheralBattery.app
  3. 首次启动会请求蓝牙权限（点允许），并显示一次说明页（后台常驻 / 登录项）

说明：
  - 需要 macOS 14.0 及以上；$ARCH_TEXT
  - 本 App 没有 Dock 图标，装好后看屏幕右上角菜单栏
  - 电量数据只存在本机，不联网
  - 卸载：菜单栏图标右键 →「退出外设电量」，然后删除 /Applications/PeripheralBattery.app，
    再执行：rm -f ~/Library/LaunchAgents/com.local.peripheralbattery.plist
EOF

echo "==> 制作 DMG: $OUT"
rm -f "$OUT"
# macOS 26+ 推荐 diskutil；旧系统或失败时回退 hdiutil
if ! diskutil image create from --format UDZO --volumeName "$VOL_NAME" "$STAGE" "$OUT" >/dev/null 2>&1; then
  echo "   diskutil 创建失败，改用 hdiutil…"
  hdiutil create -volname "$VOL_NAME" -srcfolder "$STAGE" -ov -format UDZO "$OUT" >/dev/null
fi

echo "==> 校验 DMG"
hdiutil verify "$OUT" >/dev/null
MNT="$(hdiutil attach -nobrowse -readonly "$OUT" | awk -F'\t' 'END {print $NF}')"
if [[ -d "$MNT" ]]; then
  echo "   卷内容: $(ls -1 "$MNT" | tr '\n' ' ')"
  hdiutil detach "$MNT" >/dev/null
fi

SIZE=$(du -h "$OUT" | awk '{print $1}')
SHA=$(shasum -a 256 "$OUT" | awk '{print $1}')
echo
echo "✅ 完成: $OUT"
echo "   大小: $SIZE"
echo "   SHA256: $SHA"
