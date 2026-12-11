#!/usr/bin/env bash
# TauthH 发布前验证：全量回归 + 未签名 ASCII 构建
#
# 用法：./scripts/verify-all.sh
# 任一步失败即以非零码退出，不伪装成功。
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OVERALL=0

echo "============================================================"
echo "== 1/2 全量回归（scripts/test-all.sh） =="
echo "============================================================"
bash "$ROOT/scripts/test-all.sh" "$@" || OVERALL=1

echo ""
echo "============================================================"
echo "== 2/2 未签名 ASCII 构建（scripts/build-unsigned-ascii.sh） =="
echo "============================================================"
bash "$ROOT/scripts/build-unsigned-ascii.sh" || OVERALL=1

echo ""
if [ "$OVERALL" -ne 0 ]; then
  echo "验证失败：请查看上面的 FAIL 项。" >&2
  exit 1
fi
echo "验证通过：测试全过，未签名 ASCII 构建成功。"
