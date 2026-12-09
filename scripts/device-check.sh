#!/usr/bin/env bash
# 真机联调：安装（可选）→ 清日志 → 启动 App → 抓取关键日志
# 用法：
#   ./scripts/device-check.sh              # 安装最新签名 HAP 并启动
#   ./scripts/device-check.sh --no-install # 只启动并抓日志
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVECO_APP="${DEVECO_APP:-/Applications/DevEco-Studio.app}"
HDC="$DEVECO_APP/Contents/sdk/default/openharmony/toolchains/hdc"
BUNDLE="com.linksc.authyh"
ABILITY="EntryAbility"

if [ ! -x "$HDC" ]; then
  echo "未找到 hdc: $HDC" >&2
  exit 1
fi

echo "== 已连接设备 =="
TARGETS="$("$HDC" list targets)"
echo "$TARGETS"
if echo "$TARGETS" | grep -q "\[Empty\]"; then
  echo "没有检测到鸿蒙设备：请开启开发者模式 + USB 调试，并信任此电脑。" >&2
  exit 1
fi

if [ "${1:-}" != "--no-install" ]; then
  OUT_DIR="$ROOT/app/entry/build/default/outputs/default"
  HAP="$(ls -t "$OUT_DIR"/*-signed.hap 2>/dev/null | head -1 || true)"
  if [ -z "$HAP" ]; then
    HAP="$(ls -t "$OUT_DIR"/*.hap 2>/dev/null | head -1 || true)"
  fi
  if [ -z "$HAP" ]; then
    echo "未找到 HAP，请先 ./scripts/build.sh 并在 DevEco 配置签名" >&2
    exit 1
  fi
  case "$HAP" in
    *unsigned*) echo "警告：当前为未签名 HAP，安装会失败。请先在 DevEco 自动签名。" >&2 ;;
  esac
  echo "== 安装 =="
  echo "$HAP"
  "$HDC" install -r "$HAP"
fi

echo "== 清理日志 =="
"$HDC" shell hilog -r >/dev/null 2>&1 || true

echo "== 启动 TauthH =="
"$HDC" shell aa start -a "$ABILITY" -b "$BUNDLE" || true
sleep 3

echo "== 关键日志（最近 200 行过滤） =="
"$HDC" shell hilog -x 2>/dev/null | tail -200 | grep -iE "authyh|EntryAbility|error|exception" || echo "（暂无匹配日志，可能需要操作 App 产生日志）"

echo ""
echo "提示：在手机上操作一遍扫码添加/备份/应用锁，再执行 ./scripts/device-check.sh --no-install 抓日志。"
