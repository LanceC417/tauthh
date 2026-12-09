# TauthH · 鸿蒙原生离线验证器

TauthH 是一款无需注册、不联网的 HarmonyOS 双重验证工具。它在本机生成基于时间的一次性验证码（TOTP），支持扫码添加、加密备份和从其他验证器迁移。

**首发候选：v0.5.6（build 1000056，弹窗修复已通过真机复验，尚未上架）** · [版本记录](CHANGELOG.md) · [应用市场准备清单](docs/上架准备清单.md)

## 功能

- 相机扫描、从相册识别二维码、粘贴标准链接或手动输入密钥。相册只读取用户主动选中的图片。
- 列表／卡片两种视图，支持搜索、置顶、多选和一键复制验证码。支持深色模式与受支持设备上的原生沉浸光感。
- 本机应用锁和可选防截屏。账号密钥保存在系统安全存储。
- 导出密码加密的 `.ahbk` 备份，并在设备上恢复；默认尝试保存在「下载/TauthH」。
- 「设置 → 从其他验证器导入」支持 Google Authenticator 迁移二维码（含多页）、2FAS / Aegis 的受支持备份、Bitwarden Authenticator 的 JSON / CSV、Ente 文本及受支持的加密 v1 备份。先预览再确认写入，重复账号不覆盖。Ente 加密导入受备份参数和设备可用内存限制，可改用未加密文本导出。
- 不支持 HOTP、Steam Guard 专用码、推送批准、无密码登录、云同步或 Authy/Microsoft Authenticator 专有备份的一键迁移。详见[格式与限制](docs/v0.5.6-迁移适配方案.md)和[后续兼容清单](docs/后续兼容清单.md)。

## 旧测试版迁移

开发名原为 AuthyH。现在的包名是 `com.linksc.tauthh`，旧测试包 `com.linksc.authyh` 可并存。换包名不会自动迁移账号或授权：先在旧版导出加密 `.ahbk`，再在 TauthH 恢复并核对验证码，最后再决定是否卸载旧版。见[迁移步骤](docs/更换包名与账号迁移.md)。

## 验证与开发

build 1000055 已通过上一轮验收；build 1000056 只修正弹窗材质，已通过真机复验。模拟器、合成测试样本和正式签名包的结果不能相互替代。上架前的包签名、商店支持范围等以[准备清单](docs/上架准备清单.md)为准。

```bash
node tools/core.test.mjs
node tools/home.test.mjs
node tools/brand_icons.test.mjs
node --test tools/migration.test.mjs tools/importFiles.test.mjs tools/enteImportFlow.test.mjs
node --test tools/googleScanFlow.test.mjs tools/importPasswordDialog.test.mjs tools/importPickerFlow.test.mjs tools/photoQr.test.mjs
python3 tools/check_project.py
./scripts/build.sh
./scripts/build-release.sh
```

源码入口见[代码导读](docs/代码导读.md)。加密导入的原生依赖及许可证见 [libsodium 说明](app/entry/src/main/cpp/vendor/README.md)。本仓库不保存发布签名材料、个人备份或测试设备的真实账号。
