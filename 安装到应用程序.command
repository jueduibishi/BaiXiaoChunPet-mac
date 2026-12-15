#!/bin/bash
# 把桌宠装进 /Applications 并启动
set -e
cd "$(dirname "$0")"
TARGET="/Applications/白小纯桌宠.app"
if [ -d "$TARGET" ]; then
  echo "已存在旧版本，先删除：$TARGET"
  rm -rf "$TARGET"
fi
cp -R "白小纯桌宠.app" "$TARGET"
echo "已安装到 $TARGET"
open "$TARGET"
