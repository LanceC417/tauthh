#!/usr/bin/env bash
# 构建并安装到已连接的鸿蒙设备（需要先在 DevEco Studio 完成一次自动签名）
# 用法：
#   ./scripts/install.sh            # 构建 + 安装 + 启动
#   ./scripts/install.sh --no-build # 只安装现有产物
#
# 只安装本地签名的 *-signed.hap：未签名 HAP 无法直装真机，脚本会明确报错退出。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVECO_APP="${DEVECO_APP:-/Applications/DevEco-Studio.app}"
HDC="$DEVECO_APP/Contents/sdk/default/openharmony/toolchains/hdc"
BUNDLE="com.linksc.tauthh"
ABILITY="EntryAbility"

if [ ! -x "$HDC" ]; then
  echo "未找到 hdc: ${HDC}（可用 DEVECO_APP 指定 DevEco Studio 安装目录）" >&2
  exit 1
fi

if [ "${1:-}" != "--no-build" ]; then
  "$ROOT/scripts/build.sh"
fi

OUT_DIR="$ROOT/app/entry/build/default/outputs/default"
HAP="$(ls -t "$OUT_DIR"/*-signed.hap 2>/dev/null | head -1 || true)"
if [ -z "$HAP" ]; then
  echo "未找到 *-signed.hap：真机安装必须使用本地签名构建。" >&2
  echo "请先在 DevEco Studio 为工程配置自动签名，再运行 ./scripts/build.sh。" >&2
  UNSIGNED="$(ls -t "$OUT_DIR"/*-unsigned.hap 2>/dev/null | head -1 || true)"
  if [ -n "$UNSIGNED" ]; then
    echo "当前只有未签名包（${UNSIGNED#"$ROOT/"}），不能直接安装到真机。" >&2
  fi
  echo "不要使用 scripts/build-unsigned-ascii.sh 的产物做真机安装。" >&2
  exit 1
fi

echo "设备列表："
"$HDC" list targets

echo "安装（本地签名）：${HAP#"$ROOT/"}"
"$HDC" install -r "$HAP"

echo "启动应用..."
"$HDC" shell aa start -a "$ABILITY" -b "$BUNDLE" || true
echo "完成。查看日志可用：$HDC hilog | grep -i tauthh"
