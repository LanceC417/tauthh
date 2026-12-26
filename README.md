# TauthH · 鸿蒙原生离线验证器

TauthH 是一款无需注册、不联网的 HarmonyOS 双重验证工具。它在本机生成基于时间的一次性验证码（TOTP），支持扫码添加、加密备份和从其他验证器迁移。

官网源码与静态页面位于 [`website/`](website/README.md)。

**当前源码：v0.5.8（build 1000059，更新候选，尚未提审）；应用市场已上线 v0.5.7** · [版本记录](CHANGELOG.md) · [应用市场准备清单](docs/上架准备清单.md) · [v0.5.7 验收清单](docs/验收清单-v0.5.7.md)

历史状态：build 1000055 已通过上一轮真机验收；build 1000056 只修正弹窗材质，已通过真机复验。前两次为历史记录。

## 功能

- 相机扫描、从相册识别二维码、粘贴标准链接或手动输入密钥。相册只读取用户主动选中的图片。
- 列表／卡片两种视图，支持搜索、置顶、多选和一键复制验证码。支持深色模式与受支持设备上的原生沉浸光感。 支持跟随系统、简体中文和 English，切换语言后重新打开应用生效。
- 本机应用锁和可选防截屏。账号密钥保存在系统安全存储。
- 导出密码加密的 `.ahbk` 备份，并在设备上恢复；默认尝试保存在「下载/TauthH」。
- 「设置 → 从其他验证器导入」支持 Google Authenticator 迁移二维码（含多页）、2FAS / Aegis 的受支持备份、Bitwarden Authenticator 的 JSON / CSV、Ente 文本及受支持的加密 v1 备份。先预览再确认写入，重复账号不覆盖。Ente v1 的 Argon2id 参数已用合成向量和 API 26 模拟器验证；1 GiB 档位未真机验证，受设备可用内存限制，可改用未加密文本导出。
- 首次启动明确展示完整隐私政策并在同意后进入应用；设置内提供同一隐私政策页，说明与代码行为一致：不联网、不收集、不上传。
- 不支持 HOTP、Steam Guard 专用码、推送批准、无密码登录、云同步或 Authy/Microsoft Authenticator 专有备份的一键迁移。详见[格式与限制](docs/v0.5.6-迁移适配方案.md)和[后续兼容清单](docs/后续兼容清单.md)。

## 全新 clone 构建

本仓库不包含本机签名配置：`app/build-profile.json5` 已被 `.gitignore` 忽略，新 clone 需要自己生成一份未签名配置。

```bash
cp app/build-profile.example.json5 app/build-profile.json5
./scripts/build.sh          # 未签名 HAP
./scripts/build-release.sh  # Release 未签名 HAP
```

- 调试包在 `app/entry/build/development/outputs/default/`，发布包在 `app/entry/build/default/outputs/default/`：`*-unsigned.hap` 是**未签名包，不能直接安装到真机**。
- 在 DevEco Studio 为工程配置本地签名（调试可自动签名，development 绑定 Debug；市场包 default 绑定 Release）后重新构建，会额外产出 `*-signed.hap`；`./scripts/install.sh` 只安装本地签名包，找不到时会明确报错而不是去装 unsigned。
- 本地签名配置、证书、Profile、密码只留在本机，**永不提交**；本仓库不保存发布签名材料、个人备份或测试设备的真实账号。
- 需要完全隔离本机签名配置的未签名构建（临时目录 + ASCII 路径，不读本机签名）可用 `./scripts/build-unsigned-ascii.sh`，产物为 `dist/TauthH-v<versionName>-<versionCode>-unsigned.hap`，并打印绝对路径、SHA-256、大小与「未签名」状态。

## 旧测试版迁移

开发名原为 AuthyH。正式首发包名为 `com.yopu.tauthh`，与历史测试包 `com.linksc.authyh`、`com.linksc.tauthh` 可并存。换包名不会自动迁移账号或授权：先在旧版导出加密 `.ahbk`，再在 TauthH 恢复并核对验证码，最后再决定是否卸载旧版。见[迁移步骤](docs/更换包名与账号迁移.md)。

## 验证与开发

2026-12-25 TauthH 首版已上线；v0.5.8 安全修复经用户真机重点验收，国际化通过模拟器及全量回归，英文真机未另行验收。检查步骤及未单独确认的边界见 [v0.5.7 验收记录](docs/验收清单-v0.5.7.md)。验收不等于上架；正式发布签名、上传及审核仍按[上架准备清单](docs/上架准备清单.md)核验。

全量回归（测试文件缺失或原生工具链缺失默认 FAIL，不静默跳过）：

```bash
./scripts/test-all.sh        # Node 单元测试 + 工程静态检查 + 原生加密兼容性
./scripts/verify-all.sh      # test-all + 未签名 ASCII 构建
```

也可以单独运行：

```bash
node tools/core.test.mjs
node tools/home.test.mjs
node tools/brand_icons.test.mjs
node --test tools/migration.test.mjs tools/importFiles.test.mjs tools/enteImportFlow.test.mjs \
  tools/googleScanFlow.test.mjs tools/importPasswordDialog.test.mjs tools/importPickerFlow.test.mjs \
  tools/photoQr.test.mjs tools/appLockPolicy.test.mjs tools/restorePlan.test.mjs \
  tools/accountTx.test.mjs tools/importSessionGuard.test.mjs tools/appLockGuard.test.mjs
python3 tools/check_project.py
python3 tools/check_contrast.py
python3 tools/ente_native_compat.test.py
```

源码入口见[代码导读](docs/代码导读.md)。加密导入的原生依赖及许可证见 [libsodium 说明](app/entry/src/main/cpp/vendor/README.md)。

## 当前源码补充

统一独立透明启动标志，深浅色适配，主界面加载成功后保留启动窗约 1 秒，普通回前台不重播。已完成签名构建及 Pura X View 覆盖安装；首发候选版本号与上架状态不变。
