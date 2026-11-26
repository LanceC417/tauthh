# 调研 C：TOTP 算法、鸿蒙密码学能力与安全设计

> 调研日期：2026-10-18（Asia/Shanghai）｜负责人：crypto-researcher｜范围：纯调研，不写项目代码
> 标注约定：【官方确认】= RFC 原文 / OpenHarmony 或 HarmonyOS 官方文档 / 官方源码明确；【社区信息】= 开源实现、社区文档、博客；【待核实】= 需真机实测或更权威资料。

## TL;DR 关键结论

1. **TOTP 算法不是本项目风险点**：TOTP = HOTP(K, T)，核心逻辑不足 150 行；鸿蒙 `cryptoFramework` 官方支持 HMAC-SHA1（API 9+）。成本集中在 Base32、URI 解析、迁移协议和安全存储。
2. **cryptoFramework 的 HMAC 基于 OpenSSL、跑在应用进程（非 TEE）**，计算时种子必须解密进内存；安全靠"存储加密 + UI 防护"，不靠 HMAC 本身。
3. **HUKS 对称密钥不可导出**（官方仅支持导出非对称密钥公钥）：能防"偷种子"，但换机/丢机时无法从旧机导出，必须靠用户口令加密备份或逐站重绑——这是要向用户明说的硬约束。
4. HUKS 直接做 HMAC 可行，但 **HMAC-SHA1 在 HUKS 中属"厂商可选规格"**，而存量 TOTP 绝大多数是 SHA1 → 不建议全押 HUKS；HUKS 更适合保管"保险库密钥（vault key）"。
5. **Asset Store Kit 是 MVP 阶段存种子的最优官方组件**：AES-256-GCM、加解密在安全环境完成，支持按条目设用户认证/锁屏状态访问控制，单条明文 ≤1KB，支持"可信设备"间同步（克隆场景）。
6. **Argon2 鸿蒙不可用**；官方 KDF 有 PBKDF2（API 11+）与 scrypt（API 16+）。建议备份用 scrypt(N=2^15,r=8,p=1) + AES-256-GCM，PBKDF2-HMAC-SHA256 作低版本兜底。
7. **防截屏有官方 API**：`setWindowPrivacyMode`（API 9+，`ohos.permission.PRIVACY_WINDOW` 为 normal/system_grant 权限），窗口内容无法截屏录屏、多任务卡片显示隐私蒙层。
8. **ohpm 上确实已有多个 OTP 库**，但下载量小、无安全审计；建议"自研薄核心 + RFC 测试向量 + 第三方库差分验证"，不把第三方库当信任根。
9. 最不确定 3 点：HUKS HMAC-SHA1 的真机可用性、Asset 数据在手机克隆/云备份中的端到端行为、鸿蒙是否提供 TOTP 自动填充能力。

---

## 1. 标准与协议基线

### 1.1 RFC 4226（HOTP）/ RFC 6238（TOTP）关键参数

| 项 | 规范值 / 结论 | 依据 |
|---|---|---|
| 基础算法 | HOTP = Truncate(HMAC-SHA1(K,C))；TOTP 允许 SHA256/SHA512 | RFC 4226 §5.2、RFC 6238 §1.2 |
| 计数器 C | 8 字节、大端；TOTP 中 T=(Unix 时间−T0)/X，T0=0、X=30s 为默认 | RFC 4226 §5.1、RFC 6238 §4.2 |
| 动态截断 | offset = hash[last] & 0x0f；取 4 字节、屏蔽最高位得 31-bit；mod 10^Digit | RFC 4226 §5.3 |
| 位数 | 至少 6 位，可 7/8；推荐 6（安全性与可读性平衡） | RFC 4226 §5.3、§App E.1 |
| 密钥长度 | ≥128 bit，推荐 160 bit；TOTP 常见 20 字节 Base32 | RFC 4226 §4 R6 |
| 时钟容差 | 校验方建议最多容忍 1 个时间步的网络延迟；可记录漂移做重同步 | RFC 6238 §5.2、§6 |
| 2038 问题 | T 必须支持超过 32 位整数（当前 T≈5.9×10^7，远小于 2^53，ArkTS number 足够） | RFC 6238 §4.2 |
| 自检向量 | Secret=ASCII "12345678901234567890"，T=59s 时 SHA1 8 位 = `94287082` | RFC 6238 §App B |

Base32 解码：RFC 4648 字母表 `A–Z2–7`，大小写不敏感，`=` 填充可省略（otpauth 惯例不带填充）；需自行实现（cryptoFramework 能力清单无 Base32【官方确认】），例如 ohpm `hi-base32-arkts`（MIT）。HOTP 的计数器必须在每次成功使用后持久化（RFC 4226 §7.4），否则重放窗口变大。

### 1.2 otpauth:// Key URI Format

格式：`otpauth://TYPE/LABEL?PARAMETERS`（[Key Uri Format](https://github.com/google/google-authenticator/wiki/Key-Uri-Format)，访问 2026-10-18【社区事实标准】）。解析实现可参考 MIT 项目 [otpauth](https://github.com/hectorm/otpauth) 的 `src/uri.js`（校验规则与本表一致）。

| 参数 | 必选 | 默认 | 坑 |
|---|---|---|---|
| TYPE | 是 | — | 仅 `totp` / `hotp`；`hotp` 必须带 counter |
| LABEL | 是 | — | `[issuer:]accountname`，冒号可被编码为 `%3A`；issuer 与 account 本身不得含冒号；label 里的 issuer 前缀与 `issuer` 参数冲突时以哪个为准各家实现不一 |
| secret | 是 | — | Base32、去掉填充；非法字符/长度应拒绝 |
| issuer | 否（强推荐） | 空 | 不应含冒号；与 label 前缀常见重复或冲突 |
| algorithm | 否 | SHA1 | 主流 SHA1/SHA256/SHA512；MD5 被部分文档列出但非 RFC 算法，GA 迁移协议仅留枚举，实际不可用【社区信息】 |
| digits | 否 | 6 | RFC 允许 6/7/8；Google 迁移协议只能表达 6/8 → 7 位账号无法通过 GA 导出码迁移 |
| period | 否（仅 totp） | 30 | 非 30s 服务极少；GA 迁移协议**不携带 period**，导出即丢失 |
| counter | hotp 必选 | — | 十进制、非负；需持久化 |

**Steam 特殊格式**：社区惯例是 `otpauth://totp/Steam:<账号>?secret=...&issuer=Steam`，实际按 5 位、自定义字母表 `23456789BCDFGHJKMNPQRTVWXY`、SHA1、period=30 生成，且时间偏移随 Steam 服务器校准；`SDA` 导出的 URI 常常不带 digits 参数，须特殊识别 issuer=Steam。另有 `Revocation Code`（形如 `R#####`）用于解绑，不是 OTP 种子。参考 [2FAuth Steam 文档](https://docs.2fauth.app/usage/steam-guard/)【社区信息】。

### 1.3 Google Authenticator 迁移导出协议

`otpauth-migration://offline?data=<URL编码的 Base64(protobuf)>`，`MigrationPayload`（[Aegis 的 proto 定义](https://github.com/beemdevelopment/Aegis/blob/master/app/src/main/proto/google_auth.proto)）：

- 字段：`otp_parameters[] / version / batch_size / batch_index / batch_id`；每条含 `secret(bytes 原始字节) / name / issuer / algorithm / digits / type / counter`。
- 枚举陷阱：algorithm 1=SHA1、2=SHA256、3=SHA512、4=MD5；digits 1=6 位、2=8 位；type 1=HOTP、2=TOTP；0 表示"用默认值"而非错误。
- **无加密、无有效期**，扫到即等于拿到全部长期密钥；`secret` 是原始字节，重建 otpauth 链接需自行 Base32。账号多时按 batch_id/index/size 拆多张码，混拼会静默出错。
- 逐字段拆解与坑位可参考 [365工具箱拆解文（2026-09-13）](https://www.toolbox365.cn/tutorials/otpauth-migration-protobuf-structure-explained/)【社区信息】。

---

## 2. 鸿蒙侧实现路径

### 2.1 能力确认（逐条）

- **HMAC-SHA1：支持**【官方确认】。`cryptoFramework.createMac(mdName)` 指定 `SHA1`，配合 `createSymKeyGenerator('HMAC')` + `convertKey` 导入种子；SHA1/SHA224/SHA256/SHA384/SHA512 均 **API 9+**，同步/异步接口齐全（`initSync/updateSync/doFinalSync`）。[算法规格](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/CryptoArchitectureKit/crypto-compute-mac-overview.md)、[HMAC 开发指导](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/CryptoArchitectureKit/crypto-compute-hmac.md)。
- **约束**：cryptoFramework **不支持多线程并发操作**、基于 OpenSSL【官方确认】（[Kit 简介](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/CryptoArchitectureKit/crypto-architecture-kit-intro.md)）→ 批量出码要串行/排队。
- **安全随机数**：`cryptoFramework.createRandom()` / `generateRandomSync()`（API 9/10，OpenSSL `RAND_priv_bytes`）【官方确认】。
- **BigInt / 位运算**：ArkTS 官方教程明确给出 `bigint` 示例并说明 number 精度上限 ±9007199254740991；位运算 `& | ^ ~ << >> >>>` 全部可用【官方确认】（[ArkTS 入门](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/quick-start/introduction-to-arkts.md)）。但 TOTP **不需要 BigInt**：T 用 number 即可，HMAC 输入用两个 32 位半段拼 8 字节，注意位运算按 32 位有符号语义、用 `>>> 0` 归一。
- **ohpm 现成 OTP 库：有（不是"没有"）**【社区信息，2026-10-18 于 ohpm 检索】：

| 包 | 版本/许可 | 最近发布 | 说明 |
|---|---|---|---|
| `@yansongda/otp` | 1.0.2 / MIT | 2026-10-06 | RFC 4226/6238、SHA1/256/512、6/7/8 位、漂移窗口、otpauth URI、零依赖、依赖系统 cryptoFramework；要求 compatibleSdkVersion ≥6.0.0(20)；GitHub [yansongda/ohos-otp](https://github.com/yansongda/ohos-otp)；下载量 16 |
| `otplibrary` | 1.0.3 / Apache-2.0 | 2025-07-14 | TOTP/HOTP/Steam，纯 ArkTS，下载量 275（ohpm 内相对最高） |
| `totp-generator` | 0.0.6 / MIT | 2024-03-04 | 简单 TOTP 生成 |
| `steam-totp` | 1.2.1 / MIT | 2024-12-30 | Steam 令牌 |
| `@dove/hotp-generator` | 0.0.1 / Mulan PSL v2 | 2024-11-12 | 仅 HOTP |

  问题：体量小、无安全审计、下载量低，**可作参考/交叉验证，不建议作为唯一信任根**。

> Lead 提到的「OHOTP / ohotptoken / Aigis / we-authenticator」GitHub 检索不到可核实仓库【待核实】；上表为已核实的替代参考。
- **可参考的成熟开源实现**（授权决定能否抄代码）：

| 项目 | License | 状态 | 可用性 |
|---|---|---|---|
| [hectorm/otpauth](https://github.com/hectorm/otpauth) | MIT | 活跃（2026-10-12 有提交） | JS 生态最完整，算法/URI 逻辑可参考，MIT 可移植 |
| [speakeasy](https://github.com/speakeasyjs/speakeasy) | MIT | **README 标注 NOT MAINTAINED**（2023 后停更） | 仅参考，不建议依赖 |
| [beemdevelopment/Aegis](https://github.com/beemdevelopment/Aegis) | GPL-3.0 | 活跃（2026-09-06） | Android 端体验/加密备份最佳参考；GPL 代码不可直接抄进闭源 |
| [twofas/2fas-android](https://github.com/twofas/2fas-android) / [2fas-ios](https://github.com/twofas/2fas-ios) | GPL-3.0 | 活跃 | 同上（UI/迁移流程参考） |
| [ente/ente](https://github.com/ente/ente)（原 ente-io/ente） | AGPL-3.0 | 活跃（2026-10-17） | 端到端加密备份设计参考；AGPL 传染性强 |
| [google/google-authenticator-android](https://github.com/google/google-authenticator-android) | Apache-2.0 | 已归档（2020） | 迁移协议历史实现参考 |
| [paolostivanin/libcotp](https://github.com/paolostivanin/libcotp) | Apache-2.0 | 活跃（2026-09-24） | C 库，NAPI 移植首选；`oath-toolkit` 为 GPLv3，闭源项目避开 |

### 2.2 生成 TOTP 的可行路径对比

| 路径 | 优点 | 缺点/风险 | 结论 |
|---|---|---|---|
| A. ArkTS + `cryptoFramework` HMAC（+ 自写 Base32/截断/URI） | 官方密码库、API 9+ 覆盖广、同步接口、无额外依赖、性能足够（单次 HMAC 亚毫秒级）；种子只在应用内存 | 需自写 Base32/URI/迁移解析；单线程约束；HMAC 在普通环境 | **MVP 推荐主路径** |
| B. 纯 ArkTS 手写 SHA1/HMAC | 零依赖、全同步、代码可审计 | 自研哈希易错（填充/长度/字节序）、需要大量测试向量兜底；性能仍够用 | 只建议自写 Base32/截断/URI，哈希交给官方库 |
| C. C/NAPI（libcotp 或 OpenSSL HMAC + 自写 TOTP） | 复用成熟 C 实现、最快、可把逻辑藏在 so 里 | 构建/ABI/崩溃与升级维护成本高、包体增大；GPL 库有许可风险；调试链路变长 | 完整版可选，非必要不引入 |
| D. Web 组件跑 JS otpauth | 直接复用 JS 生态 | 种子要传入 Web 上下文（攻击面扩大）、Web Crypto 能力【待核实】、交互卡顿、无收益 | 不推荐 |
| E. HUKS HMAC（密钥不出安全环境） | 种子明文不进应用内存，安全上限最高 | **HMAC-SHA1 属厂商可选规格**、会话开销、无法导出种子做备份/换机、实现复杂 | 完整版可作为高安全选项，需真机实测与回退 |

**推荐路线**：MVP = A（`cryptoFramework`）+ 自研薄核心（Base32、动态截断、URI、迁移解析共约 300~500 行），用 RFC 4226/6238 测试向量 + `@yansongda/otp` 做差分测试；完整版 = HUKS 保管 vault key + `cryptoFramework` 做 HMAC 的混合方案（见 §5）。

---

## 3. 安全设计（可落地）

### 3.1 种子密钥存哪里

| 方案 | 安全属性 | 适用点 | 结论 |
|---|---|---|---|
| preferences / 普通文件 | 沙箱明文，仅应用隔离 + 设备文件加密；可被备份/克隆带走 | 非敏感元数据 | **禁止存种子** |
| Asset Store Kit | AES-256-GCM，加解密在安全环境；属主隔离；可按条目设：开机可读/首次解锁可读/解锁状态可读/需锁屏密码/需用户认证（认证有效期最长 10 分钟）；单条 SECRET 1–1024 字节、12 个自定义属性（关键属性 1–2048 字节、有完整性保护）；查询批量建议 ≤40 条；卸载默认清除（`IS_PERSISTENT` 可保留，需 `ohos.permission.STORE_PERSISTENT_DATA`） | MVP 逐条存种子 + 元数据 | **MVP 推荐** |
| HUKS | 密钥明文只在安全环境，**不可导出**（官方仅支持导出非对称密钥公钥）；支持用户认证访问控制（挑战值 + AuthToken + 失效策略：清锁屏密码失效/新增生物特征失效/始终有效）；HMAC 需先导入种子（明文导入会暴露一次） | 完整版保险库主密钥；或高安全模式逐条 HMAC | **完整版推荐** |

**HUKS 不可导出的含义**：① 攻击者拿到 HAP/备份也拿不到密钥；② 应用自己也无法导出种子 → 换机、丢失、重装都不存在"从 HUKS 恢复"这条路，必须靠用户口令加密备份或重新绑定；③ 一旦用户忘记备份口令且设备丢失，账号不可恢复——必须在产品中用醒目文案讲清，并提供"导出加密备份"作为唯一灾备。

### 3.2 加密备份格式与 KDF

KDF 可用性【官方确认】：PBKDF2-SHA1/224/256/384/512（API 11+）、scrypt（ArkTS，API 16+）、HKDF（API 12+）；**Argon2 不在官方列表，需要 NAPI 移植，MVP 不建议**。密码存储基线（OWASP 密码存储备忘单，2026-10-18 访问）建议 PBKDF2-HMAC-SHA256 ≥600,000 次。

伪代码（格式示意，不是项目代码）：

```
magic "AHBK1" | ver=1 | kdfId | kdfParams(N,r,p 或 iterations) | salt[16] | nonce[12]
| ciphertext(AES-256-GCM, AAD=上面的 header) | tag[16]
key = scrypt(passphrase, salt, N=2^15, r=8, p=1, 32B)   // 对齐 Aegis 公开参数
```

要点：KDF 参数与版本必须写进文件头（未来可升级）、AAD 绑定头部防篡改、口令强度校验（≥12 位或 zxcvbn 式提示）、错误口令只允许少量重试（防离线爆破靠 scrypt 成本）、导出二维码/文件都要提示"明文种子等价物，用完即毁"。参考 [Aegis CryptoUtils](https://github.com/beemdevelopment/Aegis/blob/master/app/src/main/java/com/beemdevelopment/aegis/crypto/CryptoUtils.java)（scrypt N=2^15, r=8, p=1 + AES-256-GCM，GPL-3.0 仅参考不抄码）。

### 3.3 生物识别与会话锁定

User Authentication Kit 提供统一认证控件（锁屏口令/人脸/指纹），支持认证结果复用最长 5 分钟【官方确认】（[简介](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/UserAuthenticationKit/user-authentication-overview.md)）。推荐：解锁 App 时 `startAuthentication` → 通过后用 AuthToken 解开 HUKS 中的 vault key（HUKS 用户认证访问控制 + 挑战值防重放）；切后台超过 X 秒（如 30s）立即清空内存明文并重新锁定。无生物识别时降级到锁屏密码；可用 Asset 的 `REQUIRE_PASSWORD_SET` 保证未设锁屏密码的机器不落库敏感数据。

### 3.4 防截屏、剪贴板、时间与防调试

| 风险 | 官方能力 | 落地建议 |
|---|---|---|
| 截屏/录屏 | `setWindowPrivacyMode(true)`（API 9+，`PRIVACY_WINDOW` 为 normal/system_grant；窗口内容无法截屏录屏，多任务卡片显示隐私蒙层）【官方确认】（[API](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkui/arkts-apis-window-Window.md)、[FAQ](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/windowmanager/window-faqs.md)） | 验证码页/详情页默认开启；卡片/分享场景单独评估 |
| 最近任务快照 | 同上，隐私模式窗口在最近任务显示白色/隐私蒙层【官方确认】 | 全局常开即可覆盖 |
| 剪贴板泄露 | 读剪贴板：API 12 起需 `READ_PASTEBOARD`（受限 user_grant）或粘贴控件；写剪贴板无需权限；`ShareOption` 默认 CROSSDEVICE，可设 INAPP/LOCALDEVICE【官方确认】（[权限指南](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/basic-services/pasteboard/get-pastedata-permission-guidelines.md)、[API](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-basic-services-kit/js-apis-pasteboard.md)） | 复制验证码用 `ShareOption.LOCALDEVICE`（禁跨设备），提示"60 秒后清除"并 `clearData`；默认不做剪贴板监听 |
| 时间漂移 | `systemDateTime.getTime()`（API 10+）、`getAutoTimeStatus()`（API 21+ 查自动对时开关）【官方确认】（[TimeService](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-basic-services-kit/js-apis-date-time.md)） | 检测到自动对时关闭时提示用户校准；允许对单个服务做偏移校准并持久化 |
| 被调试/被篡改 | HarmonyOS 提供设备安全服务：系统完整性检测（sysIntegrity）、SafetyDetect 风险因子查询【官方确认，需功能验证】（[sysIntegrity](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/devicesecurity-sysintegrity-check)、[SafetyDetect](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/devicesecurity-safetydetectenhanced-api)） | 启动时做完整性检测，风险设备只读/降级提示；`BuildProfile.DEBUG` 仅编译期区分，不可当运行时防护 |
| 最小权限 | 只需 `PRIVACY_WINDOW`（normal）+ 相机（扫码，user_grant）；纯离线可**不申请 `INTERNET`** | 无网络权限是强隐私卖点（无遥测、无云端种子） |

### 3.5 威胁模型

| 威胁 | 影响 | 主要缓解 |
|---|---|---|
| 设备丢失/被盗 | 种子外泄 | 系统锁屏 + Asset/HUKS 访问控制 + 生物识别解锁 + 隐私模式；用户需另存加密备份 |
| 备份泄露 | 离线爆破 | scrypt/PBKDF2 高强度 KDF + 强口令 + 参数版本化；禁止把种子放进系统备份 |
| 恶意应用/仿冒 | 读种子、劫持剪贴板 | 沙箱 + Asset 属主隔离 + 剪贴板 INAPP/LOCALDEVICE + 不导出组件 |
| 系统被 root/调试 | 绕过沙箱 | TEE 内加解密仍有效；sysIntegrity/SafetyDetect 风险提示；不承诺绝对安全 |
| 服务端被攻破 | OTP 被绕过 | 超出本 App 范围；引导用户使用恢复码/硬件密钥，TOTP 仅作第二因素 |
| 肩窥/录屏 | 验证码被看到 | 隐私模式 + 默认隐藏验证码（点击/认证后显示） |

---

## 4. 常见坑清单

| 坑 | 说明与对策 |
|---|---|
| 自动填充与输入法 | 鸿蒙是否提供 TOTP 自动填充 API **【待核实】**；不要为此申请无障碍权限（隐私代价过大），MVP 用"复制 + 返回目标 App" |
| 时钟漂移 | 显示倒计时用系统时间；校验/校对用漂移窗口（±1 步）；非自动对时设备给出警告 |
| issuer/图标匹配 | issuer 大小写/空格不一致、label 前缀与 issuer 参数冲突；以 issuer 参数优先、可手动改；图标不要盲信（可伪造） |
| 二维码解析 | 扫码结果需同时识别 `otpauth://` 与 `otpauth-migration://`；校验 Base32/字段后再入库；扫码用 Scan Kit（`scanBarcode`/`customScan`，[官方文档](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/scan-customscan-api)） |
| 系统备份/克隆 | 系统备份默认 `allowToBackupRestore=false`，需显式开启（[官方文档](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/file-management/app-file-backup-extension.md)）；Asset 的 `TRUSTED_DEVICE` 可在克隆场景同步，`TRUSTED_ACCOUNT`（云同步）官方标注"能力预埋，当前不支持"【官方确认】→ 换机需自建导出/导入流程 |
| 恢复码 | 引导用户逐站保存恢复码；导出二维码等价于明文密钥，禁止截图/存相册 |
| 依赖与许可 | 参考项目多为 GPL/AGPL，抄代码会传染；仅用 MIT/Apache-2.0 片段并保留声明 |

**坑点 Top5**：① 自动填充/无障碍权限的隐私代价；② 时钟漂移与自动对时关闭；③ issuer 前缀与参数冲突、图标伪造；④ 迁移 QR/导出文件本质是明文密钥；⑤ 系统备份/手机克隆把种子意外带走。

**同类事故教训**：Google Authenticator 2023-04 上线账号云同步（种子进 Google 账号，便利 vs 集中风险，[官方博客](https://security.googleblog.com/2023/04/google-authenticator-now-supports.html)）；Authy 2024-07 确认攻击者获取 3300 万用户电话号码（服务端资产成为靶子，[TechCrunch](https://techcrunch.com/2024/07/03/twilio-says-hackers-identified-cell-phone-numbers-of-two-factor-app-authy-users/)）；LastPass 2022 事件中攻击者窃取加密备份，安全性最终取决于口令与 KDF 参数（[Malwarebytes 报道](https://www.malwarebytes.com/blog/news/2023/01/lastpass-updates-security-notice-with-information-about-a-recent-incident)）。结论：**本地优先、无账号体系、种子不出设备**是最强差异化，也大幅缩小攻击面。

---

## 5. 推荐技术方案

| 维度 | MVP（先跑通、可上架） | 完整版 |
|---|---|---|
| TOTP 计算 | cryptoFramework HMAC + 自研 Base32/截断/URI（RFC 向量自测） | 同左，增加 HUKS-HMAC 可选通道与差分测试 |
| 种子存储 | Asset Store Kit：每条一个资产（SECRET=种子，DATA_LABEL_CRITICAL=元数据 JSON），`ACCESSIBILITY=DEVICE_FIRST_UNLOCKED` | HUKS 生成不可导出 AES-256 主密钥加密单文件 vault；生物识别 + AuthToken 解锁；Asset 存辅助数据 |
| 备份 | 手动加密导出文件（scrypt + AES-256-GCM），不做云同步 | 加密备份 + 二维码分片（复用 GA 迁移 batch 思路，但必须加密）+ 克隆迁移 |
| 导入 | 扫码 `otpauth://`、Google 迁移码、手动输入 | 增加 Aegis/2FAS/otpauth 文件导入格式兼容 |
| 防护 | 隐私模式、LOCALDEVICE 剪贴板、自动对时提示、无 INTERNET | 增加 sysIntegrity/SafetyDetect、审计日志（本地）、错误口令限速 |
| 依赖 | 不引入第三方 OTP 库（仅参考），或仅测试期引入做差分 | 可评估 HUKS HMAC、libcotp（Apache-2.0）NAPI |

理由：TOTP 逻辑小、可完全自研并用 RFC 向量锁定正确性；安全收益最大的不是"换算法"，而是**存储（Asset/HUKS）+ 备份 KDF + UI 防泄露**三件事；HUKS-HMAC 与 C/NAPI 都会显著抬高实现与维保成本，放在完整版用真机验证后再定。

---

## 6. 待核实清单（按优先级）

1. HUKS HMAC-SHA1 在目标 HarmonyOS 6/API 20 真机上的可用性与性能（官方文档标注 SHA1/SHA224 为厂商可选规格）。
2. Asset Store Kit 数据在"手机克隆/华为云备份/卸载重装"下的端到端行为，以及 `TRUSTED_DEVICE` 同步的密钥迁移细节。
3. 鸿蒙是否提供 TOTP/验证码自动填充能力（目前仅确认账号密码保险箱与扫码能力）；参考 [密码保险箱适配场景](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/passwordvault-special-scenarios)。
4. ArkTS 1.2 / DevEco 新版对 `bigint` 与 cryptoFramework 同步 API 的兼容性（官方主文档已确认 bigint，但需以目标 SDK 实测为准）。
5. `setWindowPrivacyMode` 对服务卡片、投屏、第三方录屏工具的覆盖边界。
6. 系统数据迁移（[应用数据迁移](https://developer.huawei.com/consumer/cn/doc/harmonyOS-Guides/app-data-migration-overview)）与自建加密备份的优先级/冲突处理。

---

## 7. 参考资料（访问日期均为 2026-10-18）

**标准与协议**：[RFC 4226](https://www.rfc-editor.org/rfc/rfc4226)（2005-12）、[RFC 6238](https://www.rfc-editor.org/rfc/rfc6238)（2011-05）、[Key Uri Format](https://github.com/google/google-authenticator/wiki/Key-Uri-Format)、[2FAuth Steam Guard](https://docs.2fauth.app/usage/steam-guard/)、[Aegis google_auth.proto](https://github.com/beemdevelopment/Aegis/blob/master/app/src/main/proto/google_auth.proto)、[迁移协议拆解（2026-09-13）](https://www.toolbox365.cn/tutorials/otpauth-migration-protobuf-structure-explained/)。

**鸿蒙官方文档（OpenHarmony 文档仓，HarmonyOS NEXT 上游）**：[cryptoFramework HMAC](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/CryptoArchitectureKit/crypto-compute-hmac.md)、[MAC 算法规格](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/CryptoArchitectureKit/crypto-compute-mac-overview.md)、[KDF 规格](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/CryptoArchitectureKit/crypto-key-derivation-overview.md)、[PBKDF2](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/CryptoArchitectureKit/crypto-key-derivation-using-pbkdf2.md)、[HUKS 简介](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/UniversalKeystoreKit/huks-overview.md)、[HUKS HMAC 规格](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/UniversalKeystoreKit/huks-hmac-overview.md)、[HUKS 用户认证访问控制](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/UniversalKeystoreKit/huks-identity-authentication-overview.md)、[HUKS 密钥导出](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/UniversalKeystoreKit/huks-export-key-arkts.md)、[Asset 简介](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/AssetStoreKit/asset-store-kit-overview.md)、[Asset 同步](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/AssetStoreKit/asset-js-sync.md)、[UserAuth 简介](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/security/UserAuthenticationKit/user-authentication-overview.md)、[ArkTS 入门](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/quick-start/introduction-to-arkts.md)、[备份恢复](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/file-management/app-file-backup-extension.md)、[剪贴板权限](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/basic-services/pasteboard/get-pastedata-permission-guidelines.md)、[窗口隐私模式](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkui/arkts-apis-window-Window.md)、[时间服务](https://gitee.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-basic-services-kit/js-apis-date-time.md)。

**HarmonyOS 商业版/Kit 文档**：[系统完整性检测](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/devicesecurity-sysintegrity-check)、[SafetyDetect](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/devicesecurity-safetydetectenhanced-api)、[Scan Kit](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/scan-customscan-api)、[密码保险箱适配场景](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/passwordvault-special-scenarios)、[应用数据迁移](https://developer.huawei.com/consumer/cn/doc/harmonyOS-Guides/app-data-migration-overview)。

**开源实现与生态**：[otpauth（MIT）](https://github.com/hectorm/otpauth)、[speakeasy（MIT，已停更）](https://github.com/speakeasyjs/speakeasy)、[Aegis（GPL-3.0）](https://github.com/beemdevelopment/Aegis)、[2FAS Android（GPL-3.0）](https://github.com/twofas/2fas-android)、[ente（AGPL-3.0）](https://github.com/ente/ente)、[google-authenticator-android（Apache-2.0，已归档）](https://github.com/google/google-authenticator-android)、[libcotp（Apache-2.0）](https://github.com/paolostivanin/libcotp)、[ohpm @yansongda/otp](https://ohpm.openharmony.cn/#/cn/detail/@yansongda/otp)、[ohpm otplibrary](https://ohpm.openharmony.cn/#/cn/detail/otplibrary)。

**安全事件与基线**：[Google Authenticator 云同步公告（2023-04-24）](https://security.googleblog.com/2023/04/google-authenticator-now-supports.html)、[Authy 电话号码泄露（TechCrunch，2024-07-03）](https://techcrunch.com/2024/07/03/twilio-says-hackers-identified-cell-phone-numbers-of-two-factor-app-authy-users/)、[LastPass 事件（Malwarebytes，2023-01）](https://www.malwarebytes.com/blog/news/2023/01/lastpass-updates-security-notice-with-information-about-a-recent-incident)、[OWASP 密码存储备忘单](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html)。
