# Ente Auth 导出格式与 HarmonyOS ArkTS 兼容性研究

- 研究日期：2026-12-09
- 目标：AuthyH（HarmonyOS 原生 TOTP 验证器）v0.5.6 迁移功能，支持导入 Ente Auth 的加密/明文导出
- 上游源码基线：[ente-io/ente](https://github.com/ente-io/ente) commit `17e342beb507eceebe08b7266dc4f7446da7854a`（2026-12-09 main），mobile Auth 版本 4.4.28+1007
- mobile 加密原语库：`ente/ente_crypto_dart` commit `b3f17aac6973b630aff663e4d9f7c6ee92334a62`（mobile `ente_crypto_dart_adapter` 通过 git ref 固定）
- HarmonyOS SDK：`/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony`，`oh-uni-package.json` 为 apiVersion 26 / platformVersion 26.0.1 / version 26.0.1.130；工程 `app/build-profile.json5` 的 compatibleSdkVersion 为 `6.0.0(20)`、targetSdkVersion `26.0.0`
- 所有结论只依据源码、官方帮助页与本地 SDK 声明文件；没有读取任何真实用户备份。合成样例与可执行验证脚本见 [verify/](./verify/)，验证结论见第 9 节

## 0. 结论摘要

| 项目 | 结论 |
| --- | --- |
| 文件形态 | 单个 JSON 文件（导出名 `ente-auth-codes-encrypted-yyyyMMdd-HHmmss.json`；自动备份 `ente-auth-daily-backup-*.json`） |
| 顶层字段 | `version`、`kdfParams{memLimit,opsLimit,salt}`、`encryptedData`、`encryptionNonce`（camelCase） |
| KDF | Argon2id（v0x13），并行度 p=1；m_cost = `memLimit / 1024`（KiB）、t_cost = `opsLimit`、输出 32 字节；salt 16 字节 base64 |
| 加密 | libsodium `crypto_secretstream_xchacha20poly1305` 的“单条消息”用法：24 字节 header 存 `encryptionNonce`，`encryptedData` = base64(1 字节 tag + 明文 + 16 字节 Poly1305 MAC)，AAD 为空 |
| 明文 | 每行一条 `otpauth://` URI，以换行分隔（末尾可能带换行），严格 UTF-8 |
| ArkTS cryptoFramework 能否直接实现 | **不能**。SDK 无 Argon2（KDF 仅 PBKDF2/HKDF/Scrypt/X963KDF），无 XChaCha20 / HChaCha20 / secretstream，也没有独立 Poly1305 MAC；ChaCha20-Poly1305 AEAD 只支持 12 字节 nonce 的 IETF 版，且构造与 libsodium secretstream 不兼容 |
| 可落地路线 | **可实现，但必须纯 TS 移植密码学原语**（Argon2id + ChaCha20/HChaCha20 + Poly1305 + secretstream 组帧 + base64/UTF-8），不能只调用系统 KDF/Cipher |
| 阻塞级风险 | 手机端真实导出默认 KDF 内存参数为 **1 GiB**（Android/新 iPhone）；解密必须一次性分配 `memLimit` 字节。HarmonyOS 应用是否有 1 GiB ArrayBuffer/进程内存余量**尚未真机验证**，需要在目标机型做 spike；若不可行，只能改用 native NAPI（libargon2/libsodium）或放弃纯净 ArkTS 方案 |
| 性能量级 | Node v26（Apple Silicon）纯 JS 基准：256 MiB/16 ≈ 4.6 s；1 GiB/4 工作量同级。中端手机 ArkTS 预计慢 3 到 10 倍，需进度提示与超时保护 |

### 0.1 直接回答实现方关注的三点

**1) 真实 kdfParams 的取值范围与内存档位可行性**

- 单位：`memLimit` 是**字节**（不是 KiB/MiB）；`m_cost = memLimit / 1024` 即 1 KiB 块数。`opsLimit` 是 Argon2 `t_cost` 次数。
- 真实默认值由导出端决定，不是固定值：手机端从 **1 GiB / 4** 起（Android 与新 iPhone），旧 iPhone 从 256 MiB/16 起；导出失败时“内存减半、ops 翻倍”重试，**自适应下限 128 MiB**（低于则报“Cannot perform this operation on this device”）。CLI 从 256 MiB/16 起，下限同为 128 MiB。文件中的 `kdfParams` 是导出成功时的实际值。
- 64 MiB 不是当前官方导出端的默认档位（格式上合法：>= 8192 且为 1024 倍数），只会来自旧版本/第三方/测试文件；256 MiB 是 CLI 与旧 iPhone 的真实档位；1 GiB 是 Android/新 iPhone 的真实档位。

| 内存档位 | 来源 | 纯 TS 解密可行性判断 | 状态 |
| --- | --- | --- | --- |
| 64 MiB | 非当前默认（旧/第三方/测试） | 内存与耗时都最低，理论上最可行 | 未真机验证 |
| 128 MiB / 32 | 官方自适应下限 | 128 MiB 连续分配 + Argon2 访问，技术上有望可行；耗时较高 | 未真机验证 |
| 256 MiB / 16 | CLI、旧 iPhone | 内存可能可行但已接近应用舒适区；先做真机分配测试再承诺 | 未真机验证，**P0** |
| 1 GiB / 4 | Android、新 iPhone（最常见） | **阻塞级风险**：需要一次性 1 GiB 缓冲，ArkTS/鸿蒙应用内存上限未知；OOM 时无法降参（参数由文件锁定） | 未真机验证，**P0 阻塞项** |

结论：**“64/256 MiB 可行、1 GiB 待验证”是目前的准确表述**；没有真机数据前不能承诺任何档位。若 1 GiB 不可分配，则纯 ArkTS 方案只对 CLI/旧 iPhone 备份有效，Android 手机备份必须转 native NAPI 或引导用户用其他工具转明文。

**2) 解密后的明文结构**

- 就是**纯文本逐行 `otpauth://` URI**（`\n` 分隔，末尾可能带一个 `\n`），**不是 JSON**，**没有标题行、时间戳、导出时间、分组或注释行**；第一行即第一条 URI。
- 唯一的 JSON 可能性是：Ente 的导入器另外兼容“`items[].rawData` 的 Ente JSON”这一历史格式，但手机/CLI 的加密导出与备份产生的明文都是逐行 URI 文本（源码 `export_widget.dart`、`local_backup_service.dart` 与 `import/mod.rs:172-237` 一致）。
- 逐行 URI 可能带历史 `codeDisplay` query 参数，解析前剔除即可；详见 2.4 与 5.2。

**3) secretstream 单消息的精确格式（可直接对照 `verify/ente-crypto.mjs`）**

| 项 | 值 |
| --- | --- |
| key | 等于 Argon2id 输出的 32 字节，无额外 KDF |
| header / nonce 来源 | `encryptionNonce` = 24 字节 base64；前半 16 字节给 HChaCha20，后半 8 字节作为 inonce |
| 子密钥 | `k = HChaCha20(key, header[0:16])` |
| 12 字节 nonce | `[1,0,0,0] || header[16:24]`（counter 先清零再令 counter[0]=1，4 字节 LE） |
| AAD | 空（长度为 0，不参与 MAC） |
| Poly1305 key | counter=0 的 ChaCha20-IETF keystream 前 32 字节 |
| tag 块 | 64 字节全 0、`block[0]=tag(3)`，用 counter=1 加密；密文只保留加密后第 0 字节 |
| 正文加密 | counter=2 起递增的 keystream XOR 明文 |
| MAC 输入 | `encBlock(64B) || ct || pad(mlen & 0xf) || LE64(0) || LE64(64+mlen)`（libsodium 的 `mlen & 0xf` 填充 quirk，不是 RFC 8439 的 pad16(ct)） |
| 文件密文 | `encryptedData` = base64(tag 字节 || 正文密文 || 16B MAC) |

**已用官方 Rust crate 验证的 test vector**（详见 9 节与 `verify/test-vectors.mjs`）：

- password `ente-export-demo-password`、salt `ZW50ZS1zYW1wbGUtc2FsdA==`（16B）、header `ZW50ZS1zYW1wbGUtaGVhZC0wMDAwMDEh`（24B）、`memLimit=8192`、`opsLimit=1`；
- Argon2id key = `31db8e9882387e205bcdd4f0210603fee3f1e4f42c8ad2f9751083dd6e18e47f`；
- HChaCha20(key, header[0:16]) = `84695916d19f43006d3fa8a3b82e955d82da4f1d140d52ec1d2c9a92c209d4d5`；
- fixture 解密 tag = 3；Ente 官方 crate（argon2 0.6.0 + crypto_secretstream =0.2.0）解密同一 fixture 输出 `TAG=Final` 且明文逐字节一致；Rust 生成的新文件也能被 JS 参考实现解密。

## 1. 证据来源与方法

| 证据 | 位置 | 说明 |
| --- | --- | --- |
| 官方帮助页（导出格式说明） | <https://ente.com/help/auth/migration/export> | 2026-12-09 抓取 HTTP 200；“Ver: 1” 明示 ARGON2ID、XChaCha20-Poly1305、otpauth 逐行；字段名与源码一致 |
| 官方帮助页（导入） | <https://ente.com/help/auth/migration/import> | 存在，说明支持多种来源导入 |
| 格式权威实现 | `rust/crates/auth/src/backup.rs` | `Backup`/`KdfParams` 结构、encrypt/decrypt/validate；导入端实际调用的就是这里 |
| KDF | `rust/crates/core/src/crypto/argon.rs` | 参数档位、validate、derive_key、derive_sensitive_key |
| 密文封装 | `rust/crates/core/src/crypto/blob.rs`、`stream.rs`、`types.rs` | 明文注释声明 wire-compatible libsodium `crypto_secretstream_xchacha20poly1305` |
| 手机端导出 | `mobile/apps/auth/lib/ui/settings/data/export_widget.dart`、`mobile/apps/auth/lib/services/local_backup_service.dart` | 实际写文件的字段、文件名、密码策略、明文清洗 |
| 手机端原语 | `ente_crypto_dart` `lib/src/crypto_util.dart`、`lib/src/models/device_info.dart` | Argon2id/secretstream 的实际调用与自适应参数策略 |
| 导入解析 | `rust/crates/auth/src/import/mod.rs` | `decrypt_ente_backup` 与明文逐行解析规则、skipped 语义 |
| libsodium 算法细节 | <https://github.com/jedisct1/libsodium/blob/master/src/libsodium/crypto_secretstream/xchacha20poly1305/secretstream_xchacha20poly1305.c> | header 派生、counter、MAC 布局、`ABYTES=17`、MAC 填充 quirk 的原始实现 |
| HarmonyOS SDK | `ets/api/@ohos.security.cryptoFramework.d.ts`（6651 行）、`native/sysroot/usr/include/CryptoArchitectureKit/*` | KDF/Cipher/MAC 能力与参数限制，行号见第 6 节 |

说明：上游仓库为 sparse clone（`--filter=blob:none --depth 1`），只 checkout 了 auth/web/rust 相关目录；Dart 原语库单独 clone 到固定 commit。下文所有“未验证”均指没有用真实导出文件或真机复现。

## 2. 文件格式规格（version 1）

### 2.1 文件来源与命名

| 场景 | 生成代码 | 文件名 | 备注 |
| --- | --- | --- | --- |
| 手动“加密导出” | `export_widget.dart`（约 :65-126；:158-160 命名） | `ente-auth-codes-encrypted-yyyyMMdd-HHmmss.json` | UTC 时间；导出前做设备本地认证 |
| 手动导出（明文） | 同上，导出类型 `txt` | `ente-auth-codes-txt-*.txt` | 每行一条 otpauth URI |
| 手动导出（HTML） | 同上，导出类型 `html` | `ente-auth-codes-html-*.html` | 不在本迁移范围 |
| 自动/手动本地备份 | `local_backup_service.dart`（:296-341；:343-349 命名） | `ente-auth-daily-backup-*.json`、`ente-auth-manual-backup-*.json`、`ente-auth-auto-backup-*.json` | 与手动加密导出同构，便于统一解析 |

### 2.2 JSON 结构与字段

顶层为单个 JSON 对象，字段名严格 camelCase（Rust `#[serde(rename_all = "camelCase")]`）：

```json
{
  "version": 1,
  "kdfParams": {
    "memLimit": 1073741824,
    "opsLimit": 4,
    "salt": " base64(16 字节随机 salt) "
  },
  "encryptedData": " base64(1 字节 tag + 密文 + 16 字节 MAC) "
  "encryptionNonce": " base64(24 字节 secretstream header) "
}
```

上例中的数值是语义占位（真实参数由导出端决定，见 3.3），实际 JSON 中字符串必须是合法 base64。

| 字段 | 类型 | 编码/长度 | 语义与校验 |
| --- | --- | --- | --- |
| `version` | number（Rust `u32`） | 必须等于 1 | 其他值报 UnsupportedVersion；当前无 version 2 定义 |
| `kdfParams.memLimit` | number（Rust `u64`） | 字节数 | Argon2 m_cost = `memLimit / 1024` 个 1 KiB 块；必须 >= 8192 且是 1024 的倍数 |
| `kdfParams.opsLimit` | number（Rust `u32`） | 次数 | Argon2 t_cost；必须 >= 1 |
| `kdfParams.salt` | string | base64 标准字母表（带 `=` 填充） | 严格 16 字节；Rust `Salt::from_slice` 校验 |
| `encryptedData` | string | base64 | 长度至少 17 字节（`blob::ABYTES`） |
| `encryptionNonce` | string | base64 | 严格 24 字节（`Header`），即 secretstream header（不是 Poly1305 的 nonce） |

兼容性注意：

- Rust 反序列化默认**忽略未知字段**，因此未来新增字段不会让旧客户端失败；AuthyH 解析时应同样忽略未知字段，但不要忽略未知的 `version`。
- 缺失字段 / 类型错误 / base64 非法 / 长度不符都必须**在派生密钥前**报“文件无效”，避免拿坏参数跑 1 GiB 的 Argon2（拒绝服务风险）。
- 帮助页中的样例 `memLimit:4096, opsLimit:3` 低于当前实现的校验下限（8192），仅作字段示意，不是可解密文件（详见第 10 节）。

### 2.3 加密原语的精确构造

Ente 的 Rust 封装（`blob.rs:18-29`）只做一件事：`Encryptor::new(key)` 后 `push(data, is_final=true)`，即“整段明文作为 secretstream 的**一条消息**”，tag 为 `TAG_FINAL`；解密用 `decrypt_legacy`，允许旧文件缺少 final tag。

常量（`libsodium` 与 `rust/crates/core/src/crypto/types.rs` 一致）：

| 常量 | 值 | 说明 |
| --- | --- | --- |
| KEY_BYTES | 32 | Argon2id 输出即 secretstream key，无额外派生 |
| HEADER_BYTES | 24 | secretstream header，存 `encryptionNonce` |
| ABYTES | 17 | 1 字节 tag（加密后）+ 16 字节 Poly1305 MAC |
| TAG_MESSAGE / PUSH / REKEY / FINAL | 0 / 1 / 2 / 3 | Ente 新文件固定 3；旧文件可能为 0 |
| ENCRYPTION_CHUNK_SIZE | 4 MiB | 流式分块；Ente 单条消息用法下不涉及 |

**加密端构造（等价于 libsodium `crypto_secretstream_xchacha20poly1305_init_push` + 一次 `push`）**：

1. `key = Argon2id(password_utf8, salt, m_cost, t_cost, p=1, dkLen=32)`。
2. 随机生成 24 字节 `header`；secretstream 状态：`k = HChaCha20(key, header[0..16])`，`inonce = header[16..24]`。
3. 初始 counter 清零后 `counter[0] = 1`；状态 nonce 为 12 字节 `counter(4B, LE) || inonce(8B)`。
4. `polyKey = ChaCha20-IETF(key=k, nonce=state_nonce, counter=0)` 的前 32 字节。
5. 构造 64 字节 `block`：全 0，`block[0] = TAG_FINAL (3)`；`encBlock = block XOR ChaCha20-IETF(k, state_nonce, counter=1)`。
6. `ciphertext_body = plaintext XOR ChaCha20-IETF(k, state_nonce, counter=2 起递增)`。
7. MAC 输入（AAD 为空）按 libsodium 顺序拼接：
   `encBlock(64B) || ciphertext_body || pad(mlen & 0xf) || LE64(0) || LE64(64 + mlen)`。
   注意 `pad` 长度是 libsodium 的 `mlen & 0xf`，**不是** RFC 8439 的 `(16 - mlen % 16) % 16`；这是 libsodium 保留的历史行为（源码注释明确说明“本应为保持输入块对齐的写法”），必须原样复刻。
8. `mac = Poly1305(polyKey, MAC 输入)`（16 字节）。
9. `encryptedData = base64( encBlock[0] || ciphertext_body || mac )`，即只传输 `encBlock` 的第 0 字节作为 tag 字节；`encBlock[1..63]` 在解密端可由 keystream 重建，不需要存储。
10. `encryptionNonce = base64(header)`；`kdfParams` 写入实际参数；`version = 1`。

解密端反过来：重建 `encBlock`（第 0 字节来自密文，第 1..63 字节直接取 counter=1 的 keystream），校验 Poly1305，再取 `tag = encBlock[0] XOR keystream[0]`。

**为什么不能用系统 AEAD 复刻**：libsodium secretstream 的 MAC 输入把 64 字节 tag 块当作密文的一部分、且使用 `mlen & 0xf` 填充；RFC 8439 的 ChaCha20-Poly1305 AEAD 则要求 `pad16(ct)` 与独立的 AAD 长度字段。两者只在 `mlen % 16 == 0` 时碰巧一致，其余情况完全不同。再加上子密钥来自 HChaCha20、nonce 由 counter 与 header 后半拼接，无法用 `createCipher("ChaCha20|Poly1305")` 表达。

### 2.4 明文内容规范

解密后的明文不是 JSON，而是**纯文本**：

- 每行一条 `otpauth://` URI，行间以 `\n` 分隔；导出端在最后一条后也写入 `\n`（`export_widget.dart` 的 `_getAuthDataForExport`：遍历 `code.rawData` 后统一追加 `\n`）。
- 导出前对每行做两处清洗：`algorithm=Algorithm.X` 归一化为 `algorithm=X`；把逗号替换为 `%2C`（保证“一行一条”不被逗号分隔器破坏）。
- 加密导出与“自动/本地备份”的明文生成方式一致；备份路径会额外做空行清理，并兼容“整行是带双引号的 JSON 字符串”的历史数据（`local_backup_service.dart`）。
- 官方导入器（`import/mod.rs:172-237`）的规则：`trim` 后为空视为空批次；若文本以 `otpauth://` 开头，按行拆分并逐条校验；否则尝试按 Ente JSON（`items[].rawData`）解析。拆分函数还会把“逗号后紧跟 `otpauth://`”当作分隔符，以兼容历史格式。

单条 URI 的解析规则（`import/mod.rs:303-356`、`426-473`，Ente 侧的权威行为，AuthyH 应保持一致）：

| 项 | 规则 |
| --- | --- |
| scheme | 必须为 `otpauth`（解析前把 `#` 替换为 `%23`，避免标签中的 `#` 被当 fragment 截断） |
| host | 小写后必须为 `totp` / `hotp` / `steam`；query 必须含 `secret` |
| label | 对 path 去掉前导 `/` 后做 percent-decode；`issuer = query.issuer`，缺省取 label 中第一个冒号前部分；`account = label 去掉 issuer 前缀` |
| digits | 缺省或 0 → 6；1 到 10 之外报错 |
| algorithm | 小写、去掉 `algorithm.` 前缀、去掉 `-` 后匹配 sha1/sha256/sha512 |
| secret | 用 `ente_core::otp::decode_secret` 校验（base32 等） |
| totp / steam | 追加 period；非正数按 30；steam 的 digits 缺省为 5 |
| hotp | 追加 counter；缺省 0，负数报错 |

旧数据可能带 `codeDisplay` query 参数（历史上 Ente 把展示元数据塞进 URI）。Ente 导入器会先剔除该参数再校验（`validate_uri_without_display_parsed`）；AuthyH 建议同样忽略/剔除，不导入 pinned、tags、note 等展示元数据。

## 3. KDF 规格

### 3.1 算法与参数

- 算法：Argon2id，版本 `Version::V0x13`（0x13），单线程并行度 `p = 1`，输出 32 字节。
- `m_cost = memLimit / 1024`（单位 KiB 的内存块数；`memLimit` 是字节数）。
- `t_cost = opsLimit`。
- salt = `kdfParams.salt` 解码后的 16 字节；password = 用户输入的 UTF-8 字节（**不做 trim**，见第 8 节）。
- Rust 侧调用（`argon.rs:86-110`）：`Argon2Params::new(m_cost, t_cost, 1, Some(32))` + `Argon2::new(Algorithm::Argon2id, Version::V0x13, ...)`；注释声明与 libsodium `crypto_pwhash` 的 `ALG_ARGON2ID13` 产生相同 key。

参数校验（`argon.rs:35-65`，必须在派生之前执行）：

| 规则 | 说明 |
| --- | --- |
| `memLimit >= 8192` | 即 m_cost >= 8 块；帮助页 4096 的样例不满足 |
| `memLimit % 1024 == 0` | 必须是 1 KiB 的整数倍 |
| `opsLimit >= 1` | 至少 1 次 |
| `memLimit <= 4 GiB` | `4 * SENSITIVE=4 * 1 GiB` |
| `memLimit * opsLimit <= 16 GiB` | `maxMemory * 4`，防 CPU/内存放大攻击 |

### 3.2 内存需求

Argon2 的工作内存 ≈ `memLimit` 字节（m_cost 个 1 KiB 块），加上块处理缓冲区。也就是说：

| 导出端参数 | 解密时需要的连续内存 |
| --- | --- |
| 128 MiB / 32 ops | ≈ 128 MiB |
| 256 MiB / 16 ops | ≈ 256 MiB |
| 1 GiB / 4 ops（手机默认） | ≈ 1 GiB |

1 GiB 是本项目最大的可行性风险：ArkTS 侧若要纯 TS 实现，需要一次性分配 1 GiB 的 `Uint8Array`、并在其上做高密度随机访问。HarmonyOS 应用进程的内存上限、ArkTS `ArrayBuffer` 单次分配上限**均未在真机验证**（SDK 声明文件不包含该限制）。

### 3.3 导出端如何选择参数（决定用户实际会遇到哪种文件）

| 导出端 | 策略 | 典型结果 |
| --- | --- | --- |
| mobile（Dart，`ente_crypto_dart` `crypto_util.dart` 约 :706-775） | 从 1 GiB/4 起（`memLimitSensitive`/`opsLimitSensitive`）；`isLowSpecDevice()` 为 true 时改为 256 MiB/16；失败则内存减半、ops 翻倍重试，直到内存低于 128 MiB 或 ops 超上限 | Android / 新 iPhone：`1073741824 / 4`；旧 iPhone（`iPhone5,1` 到 `iPhone10,5`）：`268435456 / 16`；极端失败：128 MiB/32 |
| CLI（Rust，`argon.rs:132-194`） | 从 MODERATE（256 MiB/16）起，失败内存减半、ops 翻倍，内存不低于 128 MiB | 通常 256 MiB/16 |
| 其他来源/旧版本 | 可能使用任意满足校验的参数 | 以文件中的 `kdfParams` 为准 |

因此解析器**不能假定固定参数**，必须读取文件里的 `memLimit`/`opsLimit`，并按其值分配内存。

## 4. 解密步骤（实现顺序）

```mermaid
flowchart TD
  A[读取 JSON 文本] --> B{version == 1 ?}
  B -- 否 --> E1[拒绝: 不支持的版本]
  B -- 是 --> C[校验字段/类型/base64/salt 16B/header 24B/密文 >= 17B/KDF 参数范围]
  C -- 失败 --> E2[拒绝: 文件无效]
  C -- 通过 --> D[Argon2id 派生 32B key]
  D --> F[secretstream 初始化: HChaCha20 子密钥 + nonce12]
  F --> G[Poly1305 校验 MAC]
  G -- 失败 --> E3[拒绝: 密码错误或文件损坏]
  G -- 通过 --> H[ChaCha20 解密明文并取 tag]
  H --> I[严格 UTF-8 解码]
  I --> J[按换行拆分 / 剔除 codeDisplay / 逐条 otpauth 解析]
  J --> K[生成导入计划: 可导入 / 跳过 / 重复]
```

1. **读取与大小限制**：读文件字符串（建议上限：JSON 文本 10 MiB；`encryptedData` 解码后上限 8 MiB，约等于 6 MiB 明文），超过直接报“文件过大”。
2. **JSON 解析**：必须是单个对象；字段按 2.2 校验；忽略未知字段；`version` 必须严格等于 1。
3. **base64 解码**：标准字母表、带填充；`salt` 必须 16 字节，`encryptionNonce` 必须 24 字节，`encryptedData` 必须 >= 17 字节。
4. **KDF 参数校验**：按 3.1 的规则；若 `memLimit` 超出设备可分配内存（例如 1 GiB 而应用上限更低），在派生**前**给出明确错误，而不是 OOM 崩溃。
5. **派生 key**：Argon2id，p=1、32 字节输出；失败（如内存分配失败）→ “设备内存不足，无法解密该备份（需要约 N MiB）”。
6. **初始化 secretstream**：`k = HChaCha20(key, header[0..16])`；`nonce = [1,0,0,0] || header[16..24]`。
7. **重建 tag 块并验 MAC**：取密文第 0 字节为 `encBlock[0]`，其余 63 字节用 counter=1 的 keystream；按 2.3 的 MAC 输入计算 Poly1305，与密文末尾 16 字节做常数时间比较；失败 → “密码错误或文件已损坏”（两者不可区分，不要分别提示）。
8. **解 tag**：`tag = encBlock[0] XOR keystream[0]`；必须 <= 3；导入端接受 0/1/3（0 为 2025-11 之前的旧文件），遇到 2（REKEY）视为异常文件拒绝。
9. **解密正文**：counter=2 起用 ChaCha20 keystream XOR `密文[1 .. len-16]`，得到明文。
10. **UTF-8 严格解码**：非法字节报“解密成功但内容不是有效 UTF-8（文件可能已损坏）”；不要用宽松替换继续。
11. **明文解析**：`trim` 后为空 → “备份中没有验证码”（Ente 允许空备份，AuthyH 应给出提示而非崩溃）；按换行拆行、去 BOM、忽略空行；每行若含 `codeDisplay` 参数先剔除；非 `otpauth://` 行计为 skipped；逐条用现有 `parseOtpAuthUriStrict` 解析（HOTP 当前会被跳过，见 5.2）。
12. **导入计划**：复用现有 `buildImportPlan` / `buildImportedAccount`；对 skipped/HOTP/重复分别给用户可读统计；全程不要记录密码、key 或明文到日志。

解密伪代码（TypeScript 形态，实际 ArkTS 需要用类/接口表达）：

```ts
interface EnteKdfParams { memLimit: number; opsLimit: number; salt: string }
interface EnteBackupFile { version: number; kdfParams: EnteKdfParams; encryptedData: string; encryptionNonce: string }

function decryptEnteBackup(text: string, password: string): Uint8Array {
  const file = JSON.parse(text) as EnteBackupFile;
  if (file.version !== 1) throw new Error("不支持的 Ente 备份版本: " + file.version);
  const salt = base64ToBytes(file.kdfParams.salt, 16);
  const header = base64ToBytes(file.encryptionNonce, 24);
  const sealed = base64ToBytes(file.encryptedData);
  if (sealed.length < 17) throw new Error("Ente 备份密文过短");
  validateKdfParams(file.kdfParams);            // memLimit>=8192, %1024==0, ops>=1, 上限 4GiB/16GiB
  const key = argon2id(utf8(password), salt,    // p=1, dkLen=32, m=memLimit/1024, t=opsLimit
                       file.kdfParams.memLimit / 1024, file.kdfParams.opsLimit);
  return secretstreamOpen(key, header, sealed); // 内部完成 MAC 校验 + tag 检查 + 解密
}
```

## 5. 明文导出格式与导入建议

### 5.1 明文（.txt）导出

手机端“Export codes → Text”与加密导出共用 `_getAuthDataForExport`：逐条 `code.rawData`，把 `algorithm=Algorithm.` 前缀去掉、逗号转 `%2C`，每条后加 `\n`。因此文件就是“一行一条 otpauth URI”。官方导入器把它当作 `otpauth://` 列表解析（规则见 2.4），**没有额外标题行/分组说明/JSON 包裹**。

AuthyH 现有 `parseOtpAuthText`（`app/entry/src/main/ets/lib/totp.ts:1261-1312`）已经覆盖这一形态（逐行、忽略空行、非 otpauth 记 skipped、HOTP 记 skipped），建议直接复用。

### 5.2 解析建议（加密与明文共用）

- 忽略非 `otpauth://` 行并计数；全部无效时给出“文本里没有 otpauth:// 链接”。
- 忽略 BOM/空行；`trim` 仅用于判定，不要改 URI 内部字符（密码/密钥不能 trim）。
- 先剔除 `codeDisplay` query 参数再解析，兼容历史数据。
- 沿用现有上限：1 MiB 文本、20000 行、1000 条候选、单条 secret 1024 字节；加密路径在解密后先检查明文长度再解析，避免超大明文卡死 UI。
- HOTP：Ente 支持，AuthyH 当前明确跳过（“HOTP 类型验证码暂不支持”），导入结果里必须显示“已跳过 N 条 HOTP”，不要让用户误以为全部导入。
- `steam` URI：Ente 支持（digits 默认 5）；AuthyH 是否支持需另测，若不支持也应计入 skipped 而不是报错。
- 重复项：沿用现有 `buildImportPlan` 的重复/冲突处理，不要静默覆盖。

## 6. HarmonyOS ArkTS 可行性（核心结论）

### 6.1 SDK 能力核对（本地 d.ts 行号证据）

文件：`/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/@ohos.security.cryptoFramework.d.ts`（6651 行）。

| 需要的能力 | cryptoFramework 是否提供 | 证据（行号与原文要点） | 结论 |
| --- | --- | --- | --- |
| Argon2id | **否** | `createKdf` :6302；文档 :6285-6288 原文 “Currently, only PBKDF2, HKDF, SCRYPT and X963KDF are supported. For example, PBKDF2|SHA256, HKDF|SHA256, SCRYPT, or X963KDF|SHA256”；全 SDK 无 Argon2 标识符 | 不能替代；Argon2 参数由文件锁定，无法换 KDF |
| PBKDF2 / HKDF / Scrypt | 是（但用不上） | `PBKDF2Spec` :5962（@since 11）、`HKDFSpec` :6023（@since 12）、`ScryptSpec` :6076（@since 18）、`X963KdfSpec` :6154（@since 22） | 与本格式无关 |
| XChaCha20（24 字节 nonce） | **否** | 全 d.ts 无 `XChaCha` 命中；`createCipher` :3076；`ParamsSpec` 文档 :175-182 仅列 AES-GCM/AES-CCM/SM4-GCM/ChaCha20-Poly1305 | 不能直接使用 |
| HChaCha20 子密钥派生 | **否** | 无对应 API/算法标识 | 必须纯 TS 实现 |
| libsodium secretstream 封装 | **否** | 无 secretstream API；`ABYTES=17`、header 24B 等概念都不存在 | 必须纯 TS 组帧 |
| Poly1305 独立 MAC | **否** | `createMac` :2006（@since 9）/ :2031（@since 18）；`MacSpec` :1688，仅有 `HmacSpec` :1712、`CmacSpec` :1736；Poly1305 只作为 AEAD 内部参数出现（`Poly1305ParamsSpec` :381-409，@since 22） | 必须纯 TS 实现 |
| ChaCha20-Poly1305 AEAD | 是，但参数不兼容 | `AeadParamsSpec` :436-480（@since 26.0.0，@stagemodelonly）：nonce 说明 :444 “For ChaCha20-Poly1305, the nonce length must be 12 bytes”；`:472` “tagLen … default value is 16. The supported value is 16”；`Poly1305ParamsSpec` :383 iv 12B、:399 aad、:401-408 authTag 16B | 仅 IETF 12B-nonce AEAD，与 secretstream 构造不兼容（见 2.3 末） |
| 纯 ChaCha20 流密码 | 部分版本有 | native 头 `crypto_sym_cipher.h:127-141`：算法列表含 ChaCha20、模式含 Poly1305；:140 “ChaCha20 since API version 22: ChaCha20, ChaCha20|Poly1305”；:156 ChaCha20 无 padding | 即便可用，也仍缺 HChaCha20 与 Poly1305；建议不用，统一纯 TS |
| 随机数 | 是 | `createRandom` :1127、`Random` :1007（解密不需要，导出才需要） | 与导入无关 |
| 对称密钥导入/使用 | 是 | `createSymKeyGenerator` :1674、`SymKeyGenerator` :1472、`Key` :564 | 与导入无关 |

### 6.2 结论

**结论：cryptoFramework 不能直接实现 Ente 加密备份的离线解密。** 三项硬性缺口（Argon2id、XChaCha20/HChaCha20、secretstream/Poly1305）中的任意一项都足以否决“纯系统 API”方案；系统提供的 PBKDF2/HKDF/Scrypt 与 IETF ChaCha20-Poly1305 都不能通过参数变形替代。

**可行路线：纯 TypeScript 移植密码学原语**（推荐，且与项目现有 Aegis 导入的“注入原语”模式一致）：

| 模块 | 说明 | 参考实现 | 预估规模 |
| --- | --- | --- | --- |
| Argon2id | BLAKE2b + 1 KiB 块填充 + Argon2id 寻址；**不需要 BigInt** | `@noble/hashes` v2 的 `argon2.js`（纯 JS、32-bit 运算、865 行） | 移植 600 到 900 行 |
| ChaCha20 / HChaCha20 | 20 轮；HChaCha20 = 无 feed-forward，取字 0-3 与 12-15 | 本目录 `verify/ente-crypto.mjs`（:62-101） | 120 到 200 行 |
| Poly1305 | 5 个 26-bit limb 的 `Number` 实现（乘积 < 2^53） | RFC 8439 / poly1305-donna 32 位版本 | 80 到 150 行 |
| secretstream 组帧 | header 解析、counter||inonce、counter 0/1/2、MAC 布局与 `mlen & 0xf` 填充、legacy tag | 本目录 `verify/ente-crypto.mjs`（:154-214）与 libsodium 源码 | 100 到 150 行 |
| base64 / UTF-8 | 项目已有 `base64Decode`、`utf8Decode`（`totp.ts:153`、`:197`），可复用 | 现有工具函数 | 0 到 50 行 |

纯 TS 方案需要重点控制的点：

1. **内存**：1 GiB 参数是最大风险；`Argon2` 工作区建议用 `Uint32Array`（`memLimit / 4` 个元素），不要创建大量小对象。若目标机无法分配，必须优雅报错并提示“请在内存更大的设备上导入，或使用 Ente 官方工具导出明文”。
2. **性能**：纯 TS Argon2 在手机上可能数十秒；必须异步/分片（避免阻塞 UI 线程，ArkTS 可用 TaskPool，需评估把 1 GiB 缓冲传入 worker 的成本）并提供进度提示与取消。
3. **数值语义**：不要依赖 `BigInt`（虽然 SDK d.ts 有 bigint 类型、tsconfig target 为 es2021，但 ArkTS 运行时未验证）；Argon2/Poly1305/ChaCha20 全部可用 32 位或 26 位 `Number` 运算完成。
4. **安全**：派生 key、Argon2 内存块、明文在完成后尽量清零；不要在日志/错误信息中输出密码或 key；Poly1305 比较用常数时间。

**备选路线（仅当纯 TS 的内存/性能实测不可接受）**：通过 NAPI 封装 native 的 libargon2 + libsodium。代价是引入 C/C++ 工程与交叉编译、体积与维护成本，且不再是纯 ArkTS；本报告不展开，仅作为兜底。

### 6.3 建议的落地步骤

| 阶段 | 内容 | 产出 | 预估 |
| --- | --- | --- | --- |
| P0（阻塞项 spike） | 真机验证：能否分配 1 GiB `Uint8Array`；Argon2 8 KiB/1 与 1 GiB/4 的耗时；内存峰值 | 一页实测记录，决定继续纯 TS 还是转 native | 0.5 到 1 天 |
| P1 | 移植/编写 Argon2id + BLAKE2b、ChaCha20/HChaCha20、Poly1305、secretstream，并用本目录 fixture/测试向量自测 | 纯 TS 模块 + 单测 | 2 到 3 天 |
| P2 | JSON 校验、解密流程、错误映射、密码输入 UI、进度/取消 | 可用的 Ente 加密导入 | 1 到 2 天 |
| P3 | 复用 `parseOtpAuthText`/`buildImportPlan` 接入迁移页；HOTP/skipped 统计；上限与拒绝服务保护 | 端到端导入 | 1 天 |
| P4 | 交叉验证：用 `verify/rust-verifier` 与 JS 参考实现互测；真机用自造 1 GiB 参数文件的耗时/内存记录 | 测试报告 | 1 天 |

## 7. 版本矩阵与兼容性

| 来源 / 版本 | 文件形态 | KDF 典型参数 | tag | 兼容处理 |
| --- | --- | --- | --- | --- |
| Mobile Auth 4.4.28+1007（当前） | version 1 加密 JSON | 1 GiB/4（低配 iPhone 256 MiB/16；失败 128 MiB/32） | FINAL(3) | 完整支持（需内存评估） |
| 2025-11 之前的 mobile/CLI 导出 | 同上 | 同上或更小 | 可能为 MESSAGE(0)，无 final tag | 必须按 legacy 模式接受（Poly1305 校验通过即可） |
| CLI（帮助页 `ente auth export`） | 声称加密备份 | 推断 256 MiB/16 起自适应 | FINAL(3) | 未验证：当前仓库 `backup::encrypt` 在 monorepo 内没有调用者，CLI 实际路径未确认 |
| 帮助页字段样例 `4096/3` | 仅文档示意 | 4096/3 | 无 | 当前 Rust 校验拒绝（< 8192），不能当真实文件 |
| version 2 及以后 | 未知 | 未知 | 未知 | 明确拒绝：“不支持的 Ente 备份版本: N” |
| Web 端 apps/auth | 未发现加密 JSON 导出代码 | 不适用 | 不适用 | 未验证是否存在其他导出路径 |
| 明文 .txt 导出 | 一行一条 otpauth URI | 不适用 | 不适用 | 可直接用现有文本导入 |
| Ente JSON（`items[].rawData`） | 导入器兼容的非本导出形态 | 不适用 | 不适用 | 可选支持；不属于“导出”默认产物 |

## 8. 错误处理建议

| 条件 | 检测点 | 建议文案 | 可重试 |
| --- | --- | --- | --- |
| 文件不是合法 JSON | JSON.parse | “不是有效的 Ente 加密备份文件（JSON 解析失败）” | 否 |
| `version != 1` | 字段校验 | “不支持的 Ente 备份版本: N（仅支持 version 1）” | 否 |
| 缺字段/类型错 | 字段校验 | “Ente 备份缺少必要字段或字段类型错误” | 否 |
| salt 不是 16B base64 | base64 + 长度 | “Ente 备份的 salt 无效（应为 16 字节 base64）” | 否 |
| encryptionNonce 不是 24B | base64 + 长度 | “Ente 备份的 encryptionNonce 无效（应为 24 字节 base64）” | 否 |
| encryptedData < 17B | 长度校验 | “Ente 备份密文过短，文件可能已损坏” | 否 |
| KDF 参数越界 | 3.1 规则 | “Ente 备份的 KDF 参数超出支持范围” | 否 |
| KDF 内存超出设备能力 | 预检/分配失败 | “该备份需要约 N MiB 内存，当前设备内存不足，无法解密” | 否（可换设备） |
| Poly1305 校验失败 | 常数时间比较 | “密码错误或文件已损坏（无法验证备份完整性）” | 用户可重输密码 |
| UTF-8 解码失败 | 严格解码 | “解密成功但内容不是有效 UTF-8，文件可能已损坏” | 否 |
| 明文 trim 后为空 | 长度判定 | “该备份中没有验证码” | 否 |
| 无任何 otpauth 行 | 逐行解析 | “备份内容不是 otpauth:// 列表” | 否 |
| 部分行无效 | 逐行解析 | “已导入 X 条，跳过 Y 条无法识别的条目” | 不适用 |
| HOTP 被跳过 | 现有解析器 | “已跳过 N 条 HOTP（当前仅支持 TOTP）” | 不适用 |
| 设备内存不足/耗时过长 | 异常/超时 | 进度提示 + 取消按钮；“解密耗时较长，请保持应用在前台” | 可重试 |

安全与体验细节：

- **密码原样使用**：Ente 导出密码允许 4 个字符起，空格也可能合法；不要 trim、不要做长度上限之外的处理（建议 UI 上限 1024 字符防滥用）。
- 认证失败不区分“密码错”和“文件损坏”，避免给攻击者的区分信号。
- 解密过程中禁止把密码、派生 key、明文写入日志/崩溃上报；完成后 `key.fill(0)`、Argon2 缓冲清零。
- 解密前先做全部结构校验，避免用坏参数触发 1 GiB 分配（拒绝服务）。
- 支持取消；取消后立即释放大缓冲。

## 9. 合成样例与验证结果（不包含真实数据）

产物在 [verify/](./verify/)，使用固定合成密码与固定 salt/header，KDF 参数取最小值 8192 B / 1 次：

- `verify/sample.encrypted.json`（663 B）：3 条合成 URI 的加密备份；
- `verify/sample.plaintext.txt`（357 B）：对应明文；
- `verify/ente-crypto.mjs`：纯 TS 参考实现（仅 Argon2id 依赖 `@noble/hashes`）；
- `verify/verify.mjs`、`verify/test-vectors.mjs`、`verify/rust-verifier/`：自检、测试向量与官方同款 Rust crate 的交叉验证。

已实测：

| 验证 | 结果 |
| --- | --- |
| JS 参考实现解密 fixture 并逐字节比对明文 | 通过（tag=3） |
| 错密码/空密码/篡改密文/篡改 MAC/version=2/23B nonce/memLimit=4096 均失败 | 通过 |
| Ente 官方 crate（argon2 0.6.0 + crypto_secretstream =0.2.0）解密 JS fixture | 通过：`TAG=Final`、明文一致 |
| Rust 生成新备份后由 JS 解密 | 通过：明文逐字节一致 |
| 测试向量 | Argon2id key = `31db8e9882387e205bcdd4f0210603fee3f1e4f42c8ad2f9751083dd6e18e47f`；HChaCha20 子密钥 = `84695916d19f43006d3fa8a3b82e955d82da4f1d140d52ec1d2c9a92c209d4d5` |

复现命令见 [verify/README.md](./verify/README.md)。性能参考（Node v26.14.0，Apple Silicon，纯 JS Argon2id）：8 MiB/1 ≈ 17 ms；128 MiB/8 ≈ 1.14 s；256 MiB/16 ≈ 4.63 s。

## 10. 仍未验证 / 风险清单

| # | 未验证点 | 影响 | 建议 |
| --- | --- | --- | --- |
| 1 | 真实手机导出的 `kdfParams` 未实测（无真实用户数据，参数由源码推断） | 影响内存/耗时预估 | 用 Ente 导出后用工具读 JSON 字段（只看参数不看内容）；或用测试账号 |
| 2 | HarmonyOS 应用能否分配 1 GiB 缓冲 / 进程内存上限 | **阻塞级**：手机默认导出可能无法解密 | P0 真机 spike：`new Uint8Array(1073741824)` + Argon2 1 GiB/4 计时 |
| 3 | ArkTS 纯 TS Argon2 的性能 | 体验（数十秒） | 真机 benchmark；必要时 TaskPool / native |
| 4 | ArkTS 的 `BigInt` 可用性 | 本方案已规避（不使用 BigInt） | 不需要 |
| 5 | CLI `ente auth export` 的当前实现路径 | 用户可能拿到 CLI 生成的文件 | 尝试 CLI 导出并检查 JSON；结论先按同一 version 1 格式处理 |
| 6 | Web 端是否存在加密导出 | 影响“支持范围”表述 | 帮助页只描述 App/CLI；可在文档中说明以 App/CLI 为准 |
| 7 | 帮助页 `4096/3` 样例与实现不一致 | 文档误导 | 以源码为准；错误处理覆盖“参数越界” |
| 8 | iOS 低配机型列表随版本变化 | 参数多样 | 解析器不假设参数，始终读文件 |
| 9 | `steam`/HOTP 在 AuthyH 中的支持度 | 可能丢条目 | 导入结果必须显示 skipped 分类 |
| 10 | legacy `codeDisplay` 参数之外的历史变异 | 解析失败 | 先剔除参数；失败计入 skipped 并可提示 |

## 11. 参考（精确 URL）

- 帮助页（导出）：<https://ente.com/help/auth/migration/export>
- 帮助页（导入）：<https://ente.com/help/auth/migration/import>
- 格式实现（commit 17e342be）：
  <https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/rust/crates/auth/src/backup.rs>
- Argon2 参数与派生：
  <https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/rust/crates/core/src/crypto/argon.rs>
- 密文封装（secretstream）：
  <https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/rust/crates/core/src/crypto/blob.rs>
  与 <https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/rust/crates/core/src/crypto/stream.rs>
- 导入解析：
  <https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/rust/crates/auth/src/import/mod.rs>
- 手机端导出：
  <https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/mobile/apps/auth/lib/ui/settings/data/export_widget.dart>
  与 <https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/mobile/apps/auth/lib/services/local_backup_service.dart>
- Dart 原语（commit b3f17aac）：
  <https://github.com/ente/ente_crypto_dart/blob/b3f17aac6973b630aff663e4d9f7c6ee92334a62/lib/src/crypto_util.dart>
- libsodium secretstream（master）：
  <https://github.com/jedisct1/libsodium/blob/master/src/libsodium/crypto_secretstream/xchacha20poly1305/secretstream_xchacha20poly1305.c>
- 本目录可执行验证：[verify/README.md](./verify/README.md)
