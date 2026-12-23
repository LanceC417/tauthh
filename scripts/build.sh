#!/usr/bin/env bash
# TauthH 本地构建脚本（不依赖 DevEco Studio 图形界面）
# 用法：
#   ./scripts/build.sh                # 默认 assembleHap
#   ./scripts/build.sh clean          # 清理
#   ./scripts/build.sh assembleHap --mode module -p product=development -p buildMode=debug
#
# 构建结束后会列出所选产品的 HAP，并区分：
#   *-signed.hap   本机已完成签名的包，可安装到已配置签名的真机；
#   *-unsigned.hap 未签名包，不能直接安装到真机。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVECO_APP="${DEVECO_APP:-/Applications/DevEco-Studio.app}"

if [ ! -d "$DEVECO_APP" ]; then
  echo "未找到 DevEco Studio: ${DEVECO_APP}（可用 DEVECO_APP 环境变量指定）" >&2
  exit 1
fi

export DEVECO_SDK_HOME="$DEVECO_APP/Contents/sdk"
export NODE_HOME="$DEVECO_APP/Contents/tools/node"
export PATH="$NODE_HOME/bin:$PATH"
# 沙箱/无图形环境下把 hvigor 与 npm 的缓存放进工程内，避免写 $HOME 被拦截
export HVIGOR_USER_HOME="$ROOT/app/.hvigor-home"
export npm_config_cache="$ROOT/app/.npm-cache"
export npm_config_logs_dir="$ROOT/app/.npm-cache/_logs"

mkdir -p "$HVIGOR_USER_HOME" "$npm_config_cache"

cd "$ROOT/app"
if [ "$#" -eq 0 ]; then
  set -- assembleHap --mode module -p product=development -p module=entry@default -p buildMode=debug
fi

if [[ " $* " != *" product="* ]]; then
  set -- "$@" -p product=development
fi
set +e
"$DEVECO_APP/Contents/tools/hvigor/bin/hvigorw" --no-daemon "$@"
STATUS=$?
set -e
if [ "$STATUS" -ne 0 ]; then
  echo "" >&2
  echo "构建失败：hvigorw 退出码 $STATUS" >&2
  exit "$STATUS"
fi

PRODUCT=development
for arg in "$@"; do
  case "$arg" in product=*) PRODUCT="${arg#product=}";; esac
done
OUT_DIR="$ROOT/app/entry/build/$PRODUCT/outputs/default"
FOUND=0
echo ""
echo "构建产物（${OUT_DIR}）："
for f in "$OUT_DIR"/*-signed.hap; do
  [ -f "$f" ] || continue
  FOUND=1
  echo "  [本地签名] ${f#"$ROOT/"}"
done
for f in "$OUT_DIR"/*-unsigned.hap; do
  [ -f "$f" ] || continue
  FOUND=1
  echo "  [未签名]   ${f#"$ROOT/"}"
done
if [ "$FOUND" -eq 1 ]; then
  echo ""
  echo "提示：*-unsigned.hap 未签名，不能直接安装到真机；真机安装请使用本地签名生成的 *-signed.hap。"
else
  echo "  未找到 .hap（若执行的是 clean 等不产出安装包的目标，这是正常现象）。"
fi
