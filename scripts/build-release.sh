#!/usr/bin/env bash
# Release 模式构建
# 产物：app/entry/build/default/outputs/default/
#   *-signed.hap   本机已配置签名时生成，可安装到真机；
#   *-unsigned.hap 未配置签名时生成，只能用于归档/检查，不能直接安装到真机。
# 不读取、不打印任何签名材料；签名配置由本机自行填写且永不提交。
# 如需完全隔离本机签名配置的未签名构建，请用 scripts/build-unsigned-ascii.sh。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec "$ROOT/scripts/build.sh" assembleHap --mode module \
  -p product=default -p module=entry@default -p buildMode=release
