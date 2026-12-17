#!/usr/bin/env bash
# 构建「外设电量」菜单栏应用（.app）
#
#   ./build.sh              只构建当前机器架构
#   UNIVERSAL=1 ./build.sh  构建 Universal 二进制（arm64 + x86_64）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/.build"
APP="$ROOT/build/PeripheralBattery.app"
ARCH="$(uname -m)"

if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  ARCHS=(arm64 x86_64)
else
  ARCHS=("$ARCH")
fi

mkdir -p "$BUILD/tmp" "$BUILD/modulecache"
export TMPDIR="$BUILD/tmp"

# 清理上次中断可能留下的模块缓存锁
rm -f "$BUILD"/modulecache/*.lock "$BUILD"/modulecache/*.lock-* 2>/dev/null || true

echo "==> 清理旧产物"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

SOURCES=()
while IFS= read -r file; do
  SOURCES+=("$file")
done < <(find "$ROOT/Sources" -name '*.swift' | sort)

BINARIES=()
for arch in "${ARCHS[@]}"; do
  target="${arch}-apple-macosx14.0"
  bin="$BUILD/PeripheralBattery-$arch"
  echo "==> 编译 $arch / macOS 14.0+（${#SOURCES[@]} 个源文件）"
  swiftc \
    -swift-version 5 \
    -Onone \
    -target "$target" \
    -module-cache-path "$BUILD/modulecache" \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework CoreBluetooth \
    -framework IOKit \
    -framework GameController \
    "${SOURCES[@]}" \
    -o "$bin"
  BINARIES+=("$bin")
done

FINAL="$APP/Contents/MacOS/PeripheralBattery"
if [[ ${#BINARIES[@]} -gt 1 ]]; then
  echo "==> 合并为 Universal 二进制"
  lipo -create "${BINARIES[@]}" -output "$FINAL"
else
  cp "${BINARIES[0]}" "$FINAL"
fi
chmod +x "$FINAL"
echo "   架构: $(lipo -archs "$FINAL" 2>/dev/null || echo "$ARCH")"

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# 记录构建信息，方便区分 /Applications 里装的是哪一版
{
  echo "commit: $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "branch: $(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
  echo "built:  $(date '+%Y-%m-%d %H:%M:%S')"
  echo "archs:  $(lipo -archs "$FINAL" 2>/dev/null || echo "$ARCH")"
  echo "swift:  $(swiftc --version 2>/dev/null | head -1)"
} > "$APP/Contents/Resources/build-info.txt"

echo "==> 本地签名（ad-hoc）"
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "   （跳过签名，不影响本地运行）"

echo "==> 完成: $APP"
