# 开发环境与构建说明（AuthyH）

> 更新日期：2026-10-18。本机已具备命令行构建能力，无需打开 DevEco Studio 也能编译 HAP。

## 1. 本机环境（已核实）

| 项 | 值 |
|---|---|
| DevEco Studio | `/Applications/DevEco-Studio.app`，版本 **6.1.1**（DS-243.24978.46.36.611300） |
| 内置 SDK | HarmonyOS **6.1.1 / API 24**（`Contents/sdk/default`，sdk-pkg version 6.1.1.125） |
| 内置 Node | v18.20.1（`Contents/tools/node`） |
| hdc | `Contents/sdk/default/openharmony/toolchains/hdc`（未加入 PATH） |
| hvigor | `Contents/tools/hvigor/bin/hvigorw` |
| 模拟器镜像 | 已装 `HarmonyOS-6.1.1/tablet_arm`（平板形态） |
| 当前设备 | 未连接（`hdc list targets` 为空） |

## 2. 构建命令

```bash
./scripts/build.sh              # = hvigorw assembleHap（debug）
./scripts/build.sh clean
./scripts/build-release.sh      # Release 模式（未签名，上架前用发布证书签名）
```

产物（未签名）：

```
app/entry/build/default/outputs/default/entry-default-unsigned.hap
```

Release 模式 HAP 已实测可构建（约 270KB；debug 约 540KB），`pack.info` 中 `compatibleSdkVersion=20 / targetSdkVersion=24`，`module.json` 无 debug 标记、无网络权限。

工程配置：`compatibleSdkVersion = 6.0.0(20)`、`targetSdkVersion = 6.1.1(24)`，可覆盖 API 20+（官方口径 99.7% 存量设备）。

## 3. 为什么不直接 `hvigorw`？

本机的文件沙箱只允许写工作区，hvigor/npm 默认写 `~/.hvigor`、`~/.npm` 会被拒绝。`scripts/build.sh` 已把这两个目录重定向到工程内：

- `HVIGOR_USER_HOME=<repo>/app/.hvigor-home`
- `npm_config_cache=<repo>/app/.npm-cache`
- `DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk`

首次运行会通过 npm 安装 pnpm（已成功）。

## 4. 真机/模拟器运行（待办）

命令行能编译出**未签名** HAP，但安装到真机/模拟器需要签名：

1. 打开 DevEco Studio → 右上角登录**华为账号**（后续上架也要用）；
2. `File > Project Structure > Signing Configs` → 勾选 `Automatically generate signature`（自动生成调试证书/Profile）；
3. 真机：设置 → 关于手机 → 连点版本号开启开发者模式；打开 USB 调试；用数据线连接 Mac；
4. 模拟器：`Device Manager` 新建模拟器（已有 tablet_arm 6.1.1 镜像）；
5. 在 DevEco 中点击 Run，或完成签名后用：

```bash
./scripts/install.sh            # 构建 + 安装 + 启动（自动找最新 HAP）
./scripts/install.sh --no-build # 只安装现有产物

# 真机联调：安装 → 清日志 → 启动 → 抓关键日志（排错用）
./scripts/device-check.sh
./scripts/device-check.sh --no-install   # 只启动并抓日志
```

> 本机 `~/.ohos/config` 已有其它工程的 DevEco 签名证书缓存（说明之前配置过自动签名），但每个应用仍需在 DevEco 里为本工程生成对应的调试 Profile。签名文件（.p12/.cer/.p7b）只放本地，已加入 `.gitignore`。

## 5. 单元测试策略（两层）

- **核心算法（当前已可用）**：`app/entry/src/main/ets/lib/totp.ts` 是不依赖鸿蒙 API 的纯 TS，用 Node 直接跑 RFC 4648/4226/6238 测试向量：
  ```bash
  node tools/core.test.mjs
  ```
- **设备 API（后续）**：在 `entry/src/test` 下用 @ohos/hypium 写设备侧测试（Asset Store、生物识别、cryptoFramework 适配器）。

## 6. 目录约定

```
app/                                # HarmonyOS 工程
  entry/src/main/ets/
    lib/totp.ts                    # 纯 TS 核心（Base32/HOTP/TOTP/otpauth/GA 迁移解析）
    lib/hmac.ets                   # cryptoFramework HMAC 适配器（设备侧）
    pages/Index.ets                 # 首页（自检 + 后续账号列表）
  entry/src/main/resources/         # 字符串/颜色/图标等资源
tools/core.test.mjs                 # Node 侧核心算法测试
scripts/build.sh                    # 命令行构建
docs/                               # 调研报告 + 开发文档
research/                           # 调研子报告
```
