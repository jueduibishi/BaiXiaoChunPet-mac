#!/bin/bash
# 编译并打包「白小纯桌宠.app」（macOS 原生宿主 + 原工程的 Web 渲染层）
#
# 签名模式自动识别：
#   1) 钥匙串里有 "Developer ID Application" 证书 → 用它签名 + 强化运行时 + 时间戳，
#      产物可以公证、发给别人双击安装（接着跑 ./公证分发.sh）；
#   2) 没有该证书 → ad-hoc 自签名，仅本机可用，且每次重编系统都会当成新 app（权限要重勾）。
#
# 环境变量：
#   ARCHS="arm64 x86_64"  要编的架构，默认两个都编（通用版）。只想快一点可设 ARCHS=arm64
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="白小纯桌宠"
BUNDLE="${APP_NAME}.app"
ARCHS="${ARCHS:-arm64 x86_64}"

echo "==> 1/5 生成图标"
if [ ! -f Resources/AppIcon.icns ]; then
  ICONSET="build/AppIcon.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  SRC="Resources/icon-1024.png"
  sips -z 16 16     "$SRC" --out "$ICONSET/icon_16x16.png"      >/dev/null
  sips -z 32 32     "$SRC" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
  sips -z 32 32     "$SRC" --out "$ICONSET/icon_32x32.png"      >/dev/null
  sips -z 64 64     "$SRC" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
  sips -z 128 128   "$SRC" --out "$ICONSET/icon_128x128.png"    >/dev/null
  sips -z 256 256   "$SRC" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
  sips -z 256 256   "$SRC" --out "$ICONSET/icon_256x256.png"    >/dev/null
  sips -z 512 512   "$SRC" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
  sips -z 512 512   "$SRC" --out "$ICONSET/icon_512x512.png"    >/dev/null
  cp "$SRC" "$ICONSET/icon_512x512@2x.png"
  iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
fi

echo "==> 2/5 编译 Swift（架构：${ARCHS}）"
mkdir -p build
SLICES=()
for ARCH in ${ARCHS}; do
  OUT="build/BaiXiaoChunPet-${ARCH}"
  swiftc -O -swift-version 5 \
    -target "${ARCH}-apple-macos13.0" \
    -framework AppKit -framework WebKit -framework ApplicationServices -framework IOKit \
    -o "${OUT}" \
    Sources/*.swift
  SLICES+=("${OUT}")
done

echo "==> 3/5 合并通用二进制"
if [ ${#SLICES[@]} -gt 1 ]; then
  lipo -create -output build/BaiXiaoChunPet "${SLICES[@]}"
else
  cp "${SLICES[0]}" build/BaiXiaoChunPet
fi
lipo -info build/BaiXiaoChunPet

echo "==> 4/5 组装 app 包"
rm -rf "${BUNDLE}"
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"
cp build/BaiXiaoChunPet "${BUNDLE}/Contents/MacOS/BaiXiaoChunPet"
cp Info.plist "${BUNDLE}/Contents/Info.plist"
cp Resources/AppIcon.icns "${BUNDLE}/Contents/Resources/AppIcon.icns"
cp Resources/icon-1024.png "${BUNDLE}/Contents/Resources/icon-1024.png"
cp -R Resources/web "${BUNDLE}/Contents/Resources/web"
cp -R Resources/skins "${BUNDLE}/Contents/Resources/skins"
find "${BUNDLE}" -name ".DS_Store" -delete
printf 'APPL????' > "${BUNDLE}/Contents/PkgInfo"

echo "==> 5/5 签名"
SIGN_ID=""
while IFS= read -r line; do
  case "${line}" in
    *"Developer ID Application"*)
      SIGN_ID="${line##*\"}"
      SIGN_ID="${SIGN_ID%\"}"
      break
      ;;
  esac
done < <(security find-identity -v -p codesigning 2>/dev/null || true)

if [ -n "${SIGN_ID}" ]; then
  echo "    使用开发者证书：${SIGN_ID}"
  codesign --force --options runtime --timestamp --sign "${SIGN_ID}" "${BUNDLE}"
  codesign --verify --strict --verbose=2 "${BUNDLE}"
  echo "    已签名（可公证）。下一步运行：./公证分发.sh"
else
  echo "    未找到 Developer ID Application 证书 → 使用 ad-hoc 自签名（仅本机可用）"
  codesign --force --deep --sign - "${BUNDLE}"
  codesign --verify --verbose=2 "${BUNDLE}"
fi

echo "完成：$(pwd)/${BUNDLE}"
