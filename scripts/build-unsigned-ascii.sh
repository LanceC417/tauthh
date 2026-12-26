#!/usr/bin/env bash
# TauthH 未签名 ASCII 构建（在临时目录复制仓库构建，不读取本机签名配置，可重复运行）
#
# 用法：
#   ./scripts/build-unsigned-ascii.sh
#   TAUTHH_ASCII_BUILD_DIR=/tmp/tauthh-ascii-build ./scripts/build-unsigned-ascii.sh
#   DEVECO_HOME=/Applications/DevEco-Studio.app ./scripts/build-unsigned-ascii.sh
#
# 行为：
#   1. 删除并重建临时构建目录（默认 /tmp/tauthh-ascii-build）；自定义目录必须是空目录、
#      不存在的目录，或本脚本以前创建的目录（有标记文件），否则拒绝，避免误删资料；
#   2. 只复制 app/ 下由 git 管理或未被忽略的源码；.gitignore 里的签名配置、证书与缓存一律不复制；
#   3. 由 app/build-profile.example.json5 生成临时目录内的 app/build-profile.json5（无任何签名配置）；
#   4. HVIGOR_USER_HOME 与 npm cache 都放在临时目录内，不写仓库；
#   5. assembleHap release 构建；任何一步失败非零退出，不伪装成功；
#   6. 仅接受 *-unsigned.hap，复制为 dist/TauthH-v<versionName>-<versionCode>-unsigned.hap，
#      打印绝对路径、sha256、大小与“未签名”状态。
#
# 产物是未签名 HAP，不能直接安装到真机；真机安装请使用本地签名后的 *-signed.hap。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_WORK="/tmp/tauthh-ascii-build"
WORK="${TAUTHH_ASCII_BUILD_DIR:-$DEFAULT_WORK}"
MARKER=".tauthh-ascii-build"
DEVECO_APP="${DEVECO_HOME:-${DEVECO_APP:-/Applications/DevEco-Studio.app}}"
HVIGOR="$DEVECO_APP/Contents/tools/hvigor/bin/hvigorw"

fail() {
  echo "" >&2
  echo "构建失败：$*" >&2
  exit 1
}

case "$WORK" in
  *" "*) fail "TAUTHH_ASCII_BUILD_DIR 不能包含空格（hvigor 限制）：$WORK" ;;
  *..*) fail "TAUTHH_ASCII_BUILD_DIR 不能包含 ..：$WORK" ;;
  /*) ;;
  *) fail "TAUTHH_ASCII_BUILD_DIR 必须是绝对路径：$WORK" ;;
esac
case "$WORK/" in
  "$ROOT"/*) fail "TAUTHH_ASCII_BUILD_DIR 不能放在仓库里：$WORK" ;;
esac
if [ -L "$WORK" ]; then
  fail "TAUTHH_ASCII_BUILD_DIR 不允许符号链接：$WORK"
fi
if [ -e "$WORK" ] && [ ! -d "$WORK" ]; then
  fail "TAUTHH_ASCII_BUILD_DIR 不是目录：$WORK"
fi
if [ -d "$WORK" ]; then
  CANONICAL_WORK="$(cd "$WORK" && pwd -P)"
  CANONICAL_ROOT="$(cd "$ROOT" && pwd -P)"
  case "$CANONICAL_ROOT/" in "$CANONICAL_WORK/"*) fail "TAUTHH_ASCII_BUILD_DIR 不得是仓库或其父目录" ;; esac
  case "$CANONICAL_WORK/" in "$CANONICAL_ROOT/"*) fail "TAUTHH_ASCII_BUILD_DIR 不得在仓库内部" ;; esac
  if [ "$CANONICAL_WORK" = "/" ] || [ "$CANONICAL_WORK" = "$(cd "$HOME" && pwd -P)" ]; then
    fail "TAUTHH_ASCII_BUILD_DIR 不得是系统根目录或主目录"
  fi
fi
if [ -e "$WORK" ] && [ ! -f "$WORK/$MARKER" ] && [ -n "$(ls -A "$WORK")" ]; then
  fail "TAUTHH_ASCII_BUILD_DIR 已有其他内容，不会删除，请换一个空目录：$WORK"
fi
if [ ! -d "$DEVECO_APP" ]; then
  fail "未找到 DevEco Studio: ${DEVECO_APP}（可用 DEVECO_HOME 或 DEVECO_APP 指定）"
fi
if [ ! -x "$HVIGOR" ]; then
  fail "未找到 hvigorw: $HVIGOR"
fi

echo "== 1/5 清理并重建 ASCII 构建目录：$WORK =="
rm -rf "$WORK"
mkdir -p "$WORK"
: > "$WORK/$MARKER"

echo "== 2/5 复制 app/ 源码（只含 git 管理或未忽略的文件） =="
cd "$ROOT"
git ls-files -z --cached --others --exclude-standard -- app > "$WORK/files.list" || fail "读取 git 文件清单失败"
# 已从工作区删除、尚未提交的文件仍在清单里，跳过即可。
while IFS= read -r -d '' file; do
  case "$file" in
    app/build-profile.json5|*/.sign/*|*/sign-config.json5|*.csr|*.p12|*.p7b|*.cer|*.pem|*.key)
      fail "源码清单包含签名材料，未复制：$file" ;;
  esac
  if [ -L "$file" ]; then
    fail "源码清单含符号链接，拒绝复制：$file"
  fi
  if [ -e "$file" ]; then
    printf '%s\0' "$file"
  fi
done < "$WORK/files.list" | tar --null -T - -cf - | tar -xf - -C "$WORK" || fail "复制源码失败"

[ -e "$WORK/app/build-profile.json5" ] && fail "复制后仍存在 app/build-profile.json5，存在签名泄露风险，已中止"
LEAKED="$(find "$WORK" \( -name '.sign' -o -name 'sign-config.json5' -o -name '*.csr' -o -name '*.p12' -o -name '*.p7b' -o -name '*.cer' \) -print)"
[ -z "$LEAKED" ] || fail "复制后出现签名材料，已中止：$LEAKED"
[ -f "$WORK/app/build-profile.example.json5" ] || fail "缺少 app/build-profile.example.json5，无法生成未签名配置"

echo "== 3/5 生成未签名 app/build-profile.json5 =="
cp "$WORK/app/build-profile.example.json5" "$WORK/app/build-profile.json5"
if grep -Eq '"(signingConfigs|signingConfig|storePassword|keyPassword|keyAlias|storeFile|profile|certpath|signAlg|material)"[[:space:]]*:' "$WORK/app/build-profile.json5"; then
  fail "生成的 build-profile.json5 含签名相关字段，已中止"
fi

# 复用本机已有 hvigor wrapper（仅构建工具缓存，不含签名），失败时由 hvigorw 自行准备。
if [ -d "$ROOT/app/.hvigor-home/wrapper" ]; then
  mkdir -p "$WORK/.hvigor-home"
  cp -R "$ROOT/app/.hvigor-home/wrapper" "$WORK/.hvigor-home/" || fail "复制 hvigor wrapper 缓存失败"
fi
mkdir -p "$WORK/.hvigor-home" "$WORK/.npm-cache/_logs"

export DEVECO_SDK_HOME="$DEVECO_APP/Contents/sdk"
export NODE_HOME="$DEVECO_APP/Contents/tools/node"
export PATH="$NODE_HOME/bin:$PATH"
export HVIGOR_USER_HOME="$WORK/.hvigor-home"
export npm_config_cache="$WORK/.npm-cache"
export npm_config_logs_dir="$WORK/.npm-cache/_logs"

echo "== 4/5 hvigor assembleHap（release，未签名） =="
echo "DEVECO_HOME=$DEVECO_APP"
echo "HVIGOR_USER_HOME=$HVIGOR_USER_HOME"
cd "$WORK/app"
set +e
"$HVIGOR" --no-daemon assembleHap --mode module \
  -p product=default -p module=entry@default -p buildMode=release 2>&1 | tee "$WORK/build.log"
STATUS="${PIPESTATUS[0]}"
set -e
if [ "$STATUS" -ne 0 ]; then
  fail "hvigor assembleHap 退出码 ${STATUS}（日志：$WORK/build.log）"
fi

OUT_DIR="$WORK/app/entry/build/default/outputs/default"
HAP=""
for candidate in "$OUT_DIR"/*-unsigned.hap; do
  [ -f "$candidate" ] || continue
  HAP="$candidate"
done
[ -n "$HAP" ] || fail "未找到 *-unsigned.hap 产物（目录：${OUT_DIR}）"
if ls "$OUT_DIR"/*-signed.hap >/dev/null 2>&1; then
  fail "出现 *-signed.hap 产物，说明构建读取了签名配置；未签名构建必须只产生 unsigned HAP"
fi
case "$HAP" in
  *unsigned*) ;;
  *) fail "产物不是未签名 HAP：$HAP" ;;
esac

# 从 AppScope/app.json5 读取版本，保持发布命名单一来源。
VERSION_NAME="$(grep -o '\"versionName\"[[:space:]]*:[[:space:]]*\"[^\"]*\"' "$ROOT/app/AppScope/app.json5" | head -1 | sed -E 's/.*:[[:space:]]*\"([^\"]*)\"/\1/')"
VERSION_CODE="$(grep -o '\"versionCode\"[[:space:]]*:[[:space:]]*[0-9]*' "$ROOT/app/AppScope/app.json5" | head -1 | grep -o '[0-9]*$')"
[ -n "$VERSION_NAME" ] && [ -n "$VERSION_CODE" ] || fail "无法从 app/AppScope/app.json5 读取 versionName/versionCode"

mkdir -p "$ROOT/dist"
DEST="$ROOT/dist/TauthH-v${VERSION_NAME}-${VERSION_CODE}-unsigned.hap"
cp "$HAP" "$DEST" || fail "复制 HAP 到 dist 失败"

SIZE="$(wc -c < "$DEST" | tr -d ' ')"
if command -v shasum >/dev/null 2>&1; then
  SHA="$(shasum -a 256 "$DEST" | awk '{print $1}')"
else
  SHA="$(sha256sum "$DEST" | awk '{print $1}')"
fi

echo ""
echo "== 5/5 未签名构建完成 =="
echo "产物绝对路径：$DEST"
echo "SHA-256：$SHA"
echo "大小：$SIZE bytes"
echo "签名状态：未签名（unsigned，不能直接安装到真机；真机安装请用本地签名构建）"
echo "临时构建目录：$WORK"
