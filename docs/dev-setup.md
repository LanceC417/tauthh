# 开发环境与构建说明（TauthH）

> 更新日期：2026-12-25。本机已具备命令行构建能力，无需打开 DevEco Studio 也能编译 HAP。

## 1. 本机环境（已核实）

| 项 | 值 |
|---|---|
| DevEco Studio | `/Applications/DevEco-Studio.app`，版本 **6.1.1**（DS-243.24978.46.36.611300） |
| 内置 SDK | HarmonyOS **26.0.1 / API 26**（`Contents/sdk/default`，sdk-pkg version 26.0.1.130） |
| 内置 Node | v18.20.1（`Contents/tools/node`） |
| hdc | `Contents/sdk/default/openharmony/toolchains/hdc`（未加入 PATH） |
| hvigor | `Contents/tools/hvigor/bin/hvigorw` |
| 模拟器镜像 | 已装 `HarmonyOS-6.1.1/tablet_arm`（平板形态） |
| 当前设备 | 未连接（`hdc list targets` 为空） |

## 2. 全新 clone 与构建

仓库不提交 `app/build-profile.json5`（含本机签名配置，已 gitignore）。新 clone 先复制一份无签名配置：

```bash
cp app/build-profile.example.json5 app/build-profile.json5
./scripts/build.sh              # = hvigorw assembleHap（debug）
./scripts/build.sh clean
./scripts/build-release.sh      # Release 模式（未签名，上架前用发布证书签名）
```

Debug 产物在 `app/entry/build/development/outputs/default/`，Release 产物在 `app/entry/build/default/outputs/default/`：

- `entry-default-unsigned.hap`：未签名，**不能直接安装到真机**（模拟器可接受）。
- `entry-default-signed.hap`：本机配置签名后额外产出，才可用于 `./scripts/install.sh`。
- 构建结束脚本会列出产物并标注「[本地签名]」或「[未签名]」；两者可能同时存在，以最新构建时间为准。

`app/build-profile.example.json5` 不含任何签名配置：products 为 `development`（Debug）和 `default`（Release），`compatibleSdkVersion = 6.0.0(20)`、`targetSdkVersion = 26.0.0`、`runtimeOS = HarmonyOS`，buildModeSet 为 debug/release，modules 为 entry。产物 `pack.info` 实测 `compatibleSdkVersion=20 / targetSdkVersion=26`，`module.json` 无 debug 标记、无网络权限。HAP 大小随代码和 SDK 变化，以实际输出为准（当前约 4.6–4.8 MB）。

需要完全隔离本机签名配置的未签名构建（复制到临时 ASCII 目录、不读本机 `build-profile.json5` / 证书）：

```bash
./scripts/build-unsigned-ascii.sh   # 产物：dist/TauthH-v<versionName>-<versionCode>-unsigned.hap
```

脚本默认工作目录 `/tmp/tauthh-ascii-build`（可用 `TAUTHH_ASCII_BUILD_DIR` 覆盖），每次先清空再复制，只取 `app/` 下 Git 已跟踪或未被忽略的源码，签名材料、本机产物和缓存不会进入临时目录；自定义目录必须是仓库外的绝对路径，且为空或由本脚本创建过，否则拒绝清空；用 `app/build-profile.example.json5` 生成无签名配置，HVIGOR_USER_HOME 与 npm cache 都在临时目录内，可重复运行；失败非零退出，成功后打印绝对路径、SHA-256、大小和「未签名」状态。可用 `DEVECO_HOME` 覆盖 DevEco 路径。

## 3. 为什么不直接 `hvigorw`？

本机的文件沙箱只允许写工作区，hvigor/npm 默认写 `~/.hvigor`、`~/.npm` 会被拒绝。`scripts/build.sh` 已把这两个目录重定向到工程内：

- `HVIGOR_USER_HOME=<repo>/app/.hvigor-home`
- `npm_config_cache=<repo>/app/.npm-cache`
- `DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk`

首次运行会通过 npm 安装 pnpm（已成功）。

## 4. 真机/模拟器运行（待办）

命令行能编译出**未签名** HAP，但安装到真机需要签名：

1. 打开 DevEco Studio → 右上角登录**华为账号**（后续上架也要用）；
2. `File > Project Structure > Signing Configs` → 勾选 `Automatically generate signature`（自动生成调试证书/Profile），或导入自己的 Debug Profile，绑定 development；
3. 真机：设置 → 关于手机 → 连点版本号开启开发者模式；打开 USB 调试；用数据线连接 Mac；
4. 模拟器：`Device Manager` 新建模拟器（已有 tablet_arm 6.1.1 镜像）；
5. 在 DevEco 中点击 Run，或完成签名后用：

```bash
./scripts/install.sh            # 只安装最新的本地签名 HAP，并启动
./scripts/install.sh --no-build # 只安装现有产物
./scripts/install.sh            # 找不到 *-signed.hap 时会报错退出，不会安装 unsigned

# 真机联调：安装 → 清日志 → 启动 → 抓关键日志（排错用）
./scripts/device-check.sh
./scripts/device-check.sh --no-install   # 只启动并抓日志
```

> 本机 `~/.ohos/config` 已有其它工程的 DevEco 签名证书缓存（说明之前配置过自动签名），但每个应用仍需在 DevEco 里为本工程生成对应的调试 Profile。签名文件（.p12/.cer/.p7b）只放本地，已加入 `.gitignore`，永不提交；`build-unsigned-ascii.sh` 的产物只能用于静态核对/归档，不能安装到真机。

## 5. 测试与静态检查

- **全量回归**（推荐）：
  ```bash
  ./scripts/test-all.sh     # Node 单测 + node --test + check_project + 原生加密兼容性
  ./scripts/verify-all.sh   # test-all + 未签名 ASCII 构建
  ```
  测试文件缺失、原生工具链缺失默认 FAIL；仅调试可用 `--allow-missing-toolchain` 临时跳过原生项。
- **核心算法**：`app/entry/src/main/ets/lib/totp.ts` 是不依赖鸿蒙 API 的纯 TS，用 Node 直接跑 RFC 4648/4226/6238 测试向量：
  ```bash
  node tools/core.test.mjs
  ```
- **页面/导入编排**：`node --test tools/*.test.mjs`（新增测试文件要同时加进 `scripts/test-all.sh` 的清单，漏加会被 `buildScripts.test.mjs` 拦下）。
- **工程静态检查**：`python3 tools/check_project.py`（零网络权限、权限/资源一致性、main_pages、主题色、对比度、版本号与设置页一致性等）。
- **原生加密兼容性**：`python3 tools/ente_native_compat.test.py`（用 DevEco 的 cmake/ninja 编译 ente_crypto_core + libsodium，校验合成向量）。
- **设备 API（后续）**：在 `entry/src/test` 下用 @ohos/hypium 写设备侧测试（Asset Store、生物识别、cryptoFramework 适配器）。

## 6. 目录约定

```
app/                                # HarmonyOS 工程
  build-profile.example.json5       # 无签名工程配置示例（新 clone 复制为 build-profile.json5）
  entry/src/main/ets/
    lib/totp.ts                    # 纯 TS 核心（Base32/HOTP/TOTP/otpauth/GA 迁移解析）
    lib/hmac.ets                   # cryptoFramework HMAC 适配器（设备侧）
    pages/Index.ets                 # 首页（账号列表与验证码）
    pages/Privacy.ets               # 应用内隐私政策页
  entry/src/main/resources/         # 字符串/颜色/图标等资源（base + dark + en_US）
tools/core.test.mjs                 # Node 侧核心算法测试
tools/check_project.py              # 工程静态检查
tools/check_contrast.py             # 主题色对比度（WCAG）回归
scripts/build.sh                    # 命令行构建（构建后区分 signed/unsigned）
scripts/build-unsigned-ascii.sh     # 临时目录里的无签名构建
scripts/test-all.sh / verify-all.sh # 全量回归
docs/                               # 调研报告 + 开发文档
research/                           # 调研子报告
```


## 中英文文案维护

- 应用业务文案统一调用 `t('中文原文')`，双语表 `app/entry/src/main/ets/lib/localeText.ts`；新增/修改可见文案时同步英文翻译。翻译只作用于应用自有文案或已知品牌显示名，不翻译用户输入的账号名称、密钥、协议标识及持久化流转数据。
- 原生声明和少量系统组件资源维护在 `base/element/string.json`、`en/element/string.json` 和 `en_US/element/string.json`；两个英语资源目录保持对应，默认资源为简体中文。
- 应用使用系统首选语言 API，冷启动确定有效语言；本地保存“跟随系统 / 简体中文 / English”的选择模式，因为系统 API 可能返回有效语言而不是原选择模式。切换后重新打开，避免旧业务异步回调产生混合文案。
- `tools/localeText.test.mjs` 检查文案全覆盖、原生资源对等、语言选择持久与失败回滚、两种语言的 OTP 参数和备份字节一致性。参与 `scripts/test-all.sh` 全量门禁。
