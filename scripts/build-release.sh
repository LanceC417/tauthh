#!/usr/bin/env bash
# Release 模式构建（未签名；上架前用 DevEco 发布证书签名）
# 产物：app/entry/build/default/outputs/default/entry-default-unsigned.hap
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec "$ROOT/scripts/build.sh" assembleHap --mode module \
  -p product=default -p module=entry@default -p buildMode=release
