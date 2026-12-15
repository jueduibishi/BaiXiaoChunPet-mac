#!/bin/bash
# 公证 + 装订 + 打分发包。前置条件：
#   1) 已装 "Developer ID Application" 证书（钥匙串访问里能看到，且私钥可用）
#   2) 已保存 notarytool 凭据，一次性设置：
#        xcrun notarytool store-credentials "baixiaochun" \
#          --key ~/.appstoreconnect/private_keys/AuthKey_XXXXXXXXXX.p8 \
#          --key-id XXXXXXXXXX --issuer 12345678-1234-1234-1234-123456789012
#      （也可以换成 Apple ID 方式：--apple-id / --team-id / --password 应用专用密码）
#   3) 先跑过 ./build.sh，且它的输出是「使用开发者证书」
set -euo pipefail
cd "$(dirname "$0")"

BUNDLE="白小纯桌宠.app"
PROFILE="${NOTARY_PROFILE:-baixiaochun}"
WORK="build/notarize.zip"
DIST="白小纯桌宠-macOS.zip"

if [ ! -d "$BUNDLE" ]; then
  echo "找不到 $BUNDLE，先跑 ./build.sh"
  exit 1
fi

if ! codesign -dv "$BUNDLE" 2>&1 | grep -q "Developer ID Application"; then
  echo "当前 app 不是 Developer ID 签名（还是 ad-hoc），无法公证。"
  echo "请确认证书已装好，然后重新执行 ./build.sh"
  exit 1
fi

echo "==> 1/4 压缩待提交"
rm -f "$WORK"
ditto -c -k --keepParent "$BUNDLE" "$WORK"

echo "==> 2/4 提交公证（凭据 profile：${PROFILE}），等待苹果处理"
xcrun notarytool submit "$WORK" --keychain-profile "$PROFILE" --wait

echo "==> 3/4 装订票据"
xcrun stapler staple "$BUNDLE"
xcrun stapler validate "$BUNDLE"

echo "==> 4/4 Gatekeeper 验证 + 打分发包"
spctl -a -vvv -t exec "$BUNDLE"
rm -f "$DIST"
ditto -c -k --sequesterRsrc --keepParent "$BUNDLE" "$DIST"
echo "完成：$(pwd)/$DIST（可以直接发给别人，双击即装）"
