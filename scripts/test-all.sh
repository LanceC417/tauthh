#!/usr/bin/env bash
# TauthH 全量回归：Node 单元测试 + 静态检查 + 原生兼容性测试
#
# 用法：
#   ./scripts/test-all.sh                         # 缺任何工具链/测试文件都 FAIL
#   ./scripts/test-all.sh --allow-missing-toolchain  # 仅本地调试：缺 cmake/ninja 时 SKIP
#
# 任何一个测试失败或测试文件缺失都会以非零码退出，并汇总 PASS/FAIL/SKIP。
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ALLOW_MISSING_TOOLCHAIN=0
for arg in "$@"; do
  case "$arg" in
    --allow-missing-toolchain)
      ALLOW_MISSING_TOOLCHAIN=1
      ;;
    -h|--help)
      sed -n '2,9p' "$0"
      exit 0
      ;;
    *)
      echo "未知参数：$arg" >&2
      exit 2
      ;;
  esac
done

DEVECO_APP="${DEVECO_APP:-/Applications/DevEco-Studio.app}"
export DEVECO_APP

PASS=0
FAIL=0
SKIP=0
FAILED=()

mark_pass() {
  PASS=$((PASS + 1))
  echo "PASS   $1"
}

mark_fail() {
  FAIL=$((FAIL + 1))
  FAILED+=("$1")
  echo "FAIL   $1"
}

mark_skip() {
  SKIP=$((SKIP + 1))
  echo "SKIP   $1"
}

# 单文件 Node 测试：文件缺失直接 FAIL，绝不当成 skip。
run_node_file() {
  local file="$1"
  if [ ! -f "$ROOT/$file" ]; then
    mark_fail "${file}（测试文件缺失，不允许 skip）"
    return
  fi
  echo ""
  echo "====> node $file"
  node "$file"
  local status=$?
  if [ "$status" -eq 0 ]; then
    mark_pass "$file"
  else
    mark_fail "${file}（退出码 ${status}）"
  fi
}

# python3 单文件测试。
run_python_file() {
  local file="$1"
  if [ ! -f "$ROOT/$file" ]; then
    mark_fail "${file}（测试文件缺失，不允许 skip）"
    return
  fi
  echo ""
  echo "====> python3 $file"
  python3 "$file"
  local status=$?
  if [ "$status" -eq 0 ]; then
    mark_pass "$file"
  else
    mark_fail "${file}（退出码 ${status}）"
  fi
}

echo "============================================================"
echo "TauthH 全量回归"
echo "仓库：$ROOT"
echo "============================================================"

# 1. 三个独立 Node 回归脚本
echo ""
echo "===== [1/4] Node 回归脚本 ====="
run_node_file "tools/core.test.mjs"
run_node_file "tools/home.test.mjs"
run_node_file "tools/brand_icons.test.mjs"

# 2. node --test 测试集：缺文件必须 FAIL
echo ""
echo "===== [2/4] node --test 测试集 ====="
NODE_TEST_FILES=(
  "tools/migration.test.mjs"
  "tools/importFiles.test.mjs"
  "tools/enteImportFlow.test.mjs"
  "tools/googleScanFlow.test.mjs"
  "tools/importPasswordDialog.test.mjs"
  "tools/importPickerFlow.test.mjs"
  "tools/photoQr.test.mjs"
  "tools/appLockPolicy.test.mjs"
  "tools/restorePlan.test.mjs"
  "tools/accountTx.test.mjs"
  "tools/importSessionGuard.test.mjs"
  "tools/appLockGuard.test.mjs"
  "tools/firstLaunchPrivacy.test.mjs"
  "tools/appLockAuthRequest.test.mjs"
  "tools/appLockUnlockFlow.test.mjs"
  "tools/lockInterruption.test.mjs"
  "tools/popupMaterial.test.mjs"
  "tools/settingsLayout.test.mjs"
  "tools/fileBytes.test.mjs"
  "tools/buildScripts.test.mjs"
  "tools/secureClipboard.test.mjs"
  "tools/localeText.test.mjs"
)
NODE_TEST_EXISTING=()
NODE_TEST_MISSING=0
for file in "${NODE_TEST_FILES[@]}"; do
  if [ -f "$ROOT/$file" ]; then
    NODE_TEST_EXISTING+=("$file")
  else
    NODE_TEST_MISSING=$((NODE_TEST_MISSING + 1))
    mark_fail "${file}（测试文件缺失，不允许 skip）"
  fi
done
if [ "${#NODE_TEST_EXISTING[@]}" -gt 0 ]; then
  echo ""
  echo "====> node --test ${#NODE_TEST_EXISTING[@]} 个文件"
  node --test "${NODE_TEST_EXISTING[@]}"
  NODE_TEST_STATUS=$?
  if [ "$NODE_TEST_STATUS" -eq 0 ] && [ "$NODE_TEST_MISSING" -eq 0 ]; then
    mark_pass "node --test（${#NODE_TEST_EXISTING[@]} 个文件）"
  elif [ "$NODE_TEST_STATUS" -ne 0 ]; then
    mark_fail "node --test（退出码 ${NODE_TEST_STATUS}）"
  else
    echo "NOTE   node --test 已运行，但测试集不完整，不计 PASS"
  fi
fi

# 3. 工程静态检查
echo ""
echo "===== [3/4] 工程静态检查 ====="
run_python_file "tools/check_project.py"

# 4. 原生加密兼容性测试（缺工具链默认 FAIL）
echo ""
echo "===== [4/4] 原生加密兼容性 ====="
TOOLCHAIN_MISSING=""
if ! command -v cmake >/dev/null 2>&1 && [ ! -x "$DEVECO_APP/Contents/sdk/default/openharmony/native/build-tools/cmake/bin/cmake" ]; then
  TOOLCHAIN_MISSING="cmake"
fi
if ! command -v ninja >/dev/null 2>&1 && [ ! -x "$DEVECO_APP/Contents/sdk/default/openharmony/native/build-tools/cmake/bin/ninja" ]; then
  if [ -z "$TOOLCHAIN_MISSING" ]; then
    TOOLCHAIN_MISSING="ninja"
  else
    TOOLCHAIN_MISSING="$TOOLCHAIN_MISSING/ninja"
  fi
fi
if [ -n "$TOOLCHAIN_MISSING" ]; then
  if [ "$ALLOW_MISSING_TOOLCHAIN" -eq 1 ]; then
    mark_skip "tools/ente_native_compat.test.py（缺少 ${TOOLCHAIN_MISSING}，仅调试模式）"
  else
    mark_fail "tools/ente_native_compat.test.py（缺少工具链 ${TOOLCHAIN_MISSING}，默认必须 FAIL；仅调试可加 --allow-missing-toolchain）"
  fi
else
  run_python_file "tools/ente_native_compat.test.py"
fi

# 汇总
echo ""
echo "============================================================"
echo "测试汇总"
echo "PASS: $PASS    FAIL: $FAIL    SKIP: $SKIP"
if [ "$FAIL" -ne 0 ]; then
  echo "失败项："
  for name in "${FAILED[@]}"; do
    echo "  - $name"
  done
  echo "============================================================"
  exit 1
fi
echo "============================================================"
exit 0
