#!/usr/bin/env bash
# 构建并安装到已连接的鸿蒙设备（需要先在 DevEco Studio 完成一次自动签名）
# 用法：
#   ./scripts/install.sh            # 构建 + 安装 + 启动
#   ./scripts/install.sh --no-build # 只安装现有产物
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVECO_APP="${DEVECO_APP:-/Applications/DevEco-Studio.app}"
HDC="$DEVECO_APP/Contents/sdk/default/openharmony/toolchains/hdc"
BUNDLE="com.linksc.tauthh"
ABILITY="EntryAbility"

if [ ! -x "$HDC" ]; then
  echo "未找到 hdc: $HDC" >&2
  exit 1
fi

if [ "${1:-}" != "--no-build" ]; then
  "$ROOT/scripts/build.sh"
fi

OUT_DIR="$ROOT/app/entry/build/default/outputs/default"
HAP="$(ls -t "$OUT_DIR"/*-signed.hap 2>/dev/null | head -1 || true)"
if [ -z "$HAP" ]; then
  HAP="$(ls -t "$OUT_DIR"/*.hap 2>/dev/null | head -1 || true)"
fi
if [ -z "$HAP" ]; then
  echo "未找到 HAP 产物，请先构建" >&2
  exit 1
fi

case "$HAP" in
  *unsigned*) echo "警告：当前是未签名 HAP，真机无法安装。请先在 DevEco Studio 配置自动签名。" >&2 ;;
esac

echo "设备列表："
"$HDC" list targets

echo "安装：$HAP"
"$HDC" install -r "$HAP"

echo "启动应用..."
"$HDC" shell aa start -a "$ABILITY" -b "$BUNDLE" || true
echo "完成。查看日志可用：$HDC hilog | grep -i tauthh"
