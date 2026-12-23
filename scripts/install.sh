#!/usr/bin/env bash
# 构建并安装到已连接的鸿蒙设备（需要先在 DevEco Studio 配置匹配新包名的调试签名）
# 用法：
#   ./scripts/install.sh            # 构建 + 安装 + 启动
#   ./scripts/install.sh --no-build # 只安装现有产物
#
# 只安装本地签名的 *-signed.hap：未签名 HAP 无法直装真机，脚本会明确报错退出。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVECO_APP="${DEVECO_APP:-/Applications/DevEco-Studio.app}"
HDC="$DEVECO_APP/Contents/sdk/default/openharmony/toolchains/hdc"
BUNDLE="com.yopu.tauthh"
ABILITY="EntryAbility"

if [ ! -x "$HDC" ]; then
  echo "未找到 hdc: ${HDC}（可用 DEVECO_APP 指定 DevEco Studio 安装目录）" >&2
  exit 1
fi

if [ "${1:-}" != "--no-build" ]; then
  "$ROOT/scripts/build.sh"
fi

OUT_DIR="$ROOT/app/entry/build/development/outputs/default"
HAP="$(ls -t "$OUT_DIR"/*-signed.hap 2>/dev/null | head -1 || true)"
if [ -z "$HAP" ]; then
  echo "未找到 *-signed.hap：真机安装必须使用本地签名构建。" >&2
  echo "请先在 DevEco Studio 为工程配置匹配包名的调试签名，再运行 ./scripts/build.sh。" >&2
  UNSIGNED="$(ls -t "$OUT_DIR"/*-unsigned.hap 2>/dev/null | head -1 || true)"
  if [ -n "$UNSIGNED" ]; then
    echo "当前只有未签名包（${UNSIGNED#"$ROOT/"}），不能直接安装到真机。" >&2
  fi
  echo "不要使用 scripts/build-unsigned-ascii.sh 的产物做真机安装。" >&2
  exit 1
fi

# 避免更换包名后 --no-build 误装旧的签名产物。
if ! python3 -c 'import json, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as hap:
    actual = json.loads(hap.read("module.json"))["app"]["bundleName"]
if actual != sys.argv[2]:
    raise SystemExit("HAP 包名不匹配：" + actual + "，预期 " + sys.argv[2])
' "$HAP" "$BUNDLE"; then
  echo "拒绝安装旧包或无法校验的 HAP，请使用新包名重新构建签名包。" >&2
  exit 1
fi

echo "设备列表："
"$HDC" list targets

echo "安装（本地签名）：${HAP#"$ROOT/"}"
"$HDC" install -r "$HAP"

echo "启动应用..."
"$HDC" shell aa start -a "$ABILITY" -b "$BUNDLE" || true
echo "完成。查看日志可用：$HDC hilog | grep -i tauthh"
