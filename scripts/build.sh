#!/usr/bin/env bash
# AuthyH 本地构建脚本（不依赖 DevEco Studio 图形界面）
# 用法：
#   ./scripts/build.sh                # 默认 assembleHap
#   ./scripts/build.sh clean          # 清理
#   ./scripts/build.sh assembleHap --mode module -p product=default
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVECO_APP="${DEVECO_APP:-/Applications/DevEco-Studio.app}"

if [ ! -d "$DEVECO_APP" ]; then
  echo "未找到 DevEco Studio: $DEVECO_APP（可用 DEVECO_APP 环境变量指定）" >&2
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
  set -- assembleHap
fi
exec "$DEVECO_APP/Contents/tools/hvigor/bin/hvigorw" --no-daemon "$@"
