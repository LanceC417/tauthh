# TauthH · 鸿蒙原生离线验证器

TauthH 是一款无需注册、不联网的 HarmonyOS 双重验证工具。它在本机生成基于时间的一次性验证码（TOTP），支持扫码添加、加密备份和从其他验证器迁移。

[官网](https://tauthh.yopu.dev/) · [隐私政策](https://tauthh.yopu.dev/privacy.html) · [版本记录](CHANGELOG.md) · [开发环境](docs/dev-setup.md)

**已上架**。在华为应用市场搜索 TauthH 即可直接安装。[市场版 v0.5.7 源码](https://github.com/LanceC417/tauthh/tree/v0.5.7)可按标签查阅。GitHub 仅发布源码，不提供安装包、证书或代签服务。自行构建时请使用自己的签名。

主线 v0.5.8（1000059）为更新候选，尚未上架。升级或换机前请先导出加密备份并妥善保管密码。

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

开发者可参阅[历史验收与回归记录](docs/验收清单-v0.5.7.md)和[上架准备清单](docs/上架准备清单.md)。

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


## 许可与署名

本项目的自研代码采用 [MIT 许可证](LICENSE)。复制或分发代码及其实质性部分时，请保留版权和许可声明。建议在项目说明中注明来源 [LanceC417/tauthh](https://github.com/LanceC417/tauthh)。

学习、自用安装、协作 Fork 和推广原项目时可保留原标识。发布独立项目或应用时，请按许可证保留署名并注明代码来源。未经授权，不得将本项目的图标、Logo 或原创核心视觉用作自己的品牌。详见[品牌与署名说明](BRAND.md)及[视觉素材清单](ASSETS.md)。

另见 [libsodium 许可](app/entry/src/main/cpp/vendor/libsodium-LICENSE)、[图标来源](docs/图标包.md)和[随包图标声明](app/entry/src/main/resources/rawfile/licenses/icons.txt)。反馈时请勿上传真实二维码、密钥或备份文件。
