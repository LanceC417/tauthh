# 2FAS / Bitwarden Authenticator 导出格式研究（AuthyH v0.5.6 迁移兼容）

> 研究日期：2026-12-09
> 适用产品：AuthyH（HarmonyOS 原生 TOTP 验证器）v0.5.6 迁移导入
> 研究范围：2FAS 的 `.2fas` 备份（明文 + 密码加密）、Bitwarden Authenticator 独立 App 的导出（JSON + CSV）。
> 不包含：Bitwarden 密码库（Password Manager）的加密库导出、2FAS 云同步的 `keyEncoded` 备份、其他 App。
> 源码基线（均为浅克隆本地核对，引用 commit 为克隆 HEAD）：
>
> | 仓库 | commit | 分支/日期 |
> | --- | --- | --- |
> | [twofas/2fas-android](https://github.com/twofas/2fas-android) | `4ad83b2b94967993db55dd36dcb2e258646eb7b6` | develop / 2026-10-31（版本 6.1.0） |
> | [twofas/2fas-ios](https://github.com/twofas/2fas-ios) | `c3cd3d5791ae759fa6c1316983515c7d2f8152f0` | main / 2026-11-28 |
> | [bitwarden/authenticator-android](https://github.com/bitwarden/authenticator-android) | `1fa1322827a4fefc1cac4666402e6ef3b4aceded` | main / 2025-03-06（已归档只读） |
> | [bitwarden/authenticator-ios](https://github.com/bitwarden/authenticator-ios) | `9fbbceb1bd030a6360ba50e4c143ea5440e7428f` | main / 2025-03-06（已归档只读） |
>
> 另核对 HarmonyOS SDK：`/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/@ohos.security.cryptoFramework.d.ts` 与 `@ohos.util.d.ts`（API 12 文档）。

## 0. 结论摘要（TL;DR）

| 目标格式 | 结论 | 支持级别 |
| --- | --- | --- |
| 2FAS 明文备份 `schemaVersion` 3 / 4 | JSON 顶层 + `services[].otp` 字段完全可解析；TOTP、SHA1/SHA256/SHA512、6–8 位、任意 1–3600 秒周期可直接导入 | **完整支持** |
| 2FAS 明文备份 `schemaVersion` 1（iOS 旧版） | 字段为 `type` + `icon.brand` 旧形状，可 best-effort 解析；无公开 Android 导出样本 | **部分支持（best-effort）** |
| 2FAS `schemaVersion` 2 | 双端源码均无公开 v2 模型（iOS 只有 v1/v3/v4），仅能按 v1 形状猜测 | **未验证**（按 v1 宽松尝试，失败给出可读错误） |
| 2FAS `schemaVersion` ≥ 5 | 明确拒绝，避免把新字段误读成旧语义 | **明确不支持** |
| 2FAS 密码加密备份（`servicesEncrypted` + `reference`） | PBKDF2-HMAC-SHA256(10 000 次, 32 B) + AES-256-GCM(12 B IV, 16 B tag)，`base64(ct‖tag):base64(salt):base64(iv)`；鸿蒙 `cryptoFramework` 可完整离线解密，无需第三方库 | **完整支持（密码路径）** |
| 2FAS 云同步 `keyEncoded` 备份（无密码、随机 key） | 只存在于 2FAS 自身云同步 DataStore，不随导出文件分发 | **明确不支持**（非导出格式） |
| 2FAS 中 `tokenType` 为 STEAM / HOTP 的条目 | AuthyH 是 TOTP 验证器，Steam 5 位字母表与 HOTP 计数器均超出模型 | **明确不支持**（逐条跳过并提示） |
| 2FAS 中 `algorithm` 为 SHA224 / SHA384 的条目 | AuthyH `OtpConfig.algorithm` 仅支持 SHA1/SHA256/SHA512 | **明确不支持**（逐条跳过并提示） |
| Bitwarden Authenticator 导出 JSON（`encrypted:false`） | 顶层 `{encrypted, items[]}`，TOTP 在 `items[].login.totp`（otpauth URI / `steam://` / 裸 Base32） | **完整支持** |
| Bitwarden Authenticator 导出 CSV | 官方 11 列表头（`login_totp` 列）；Android 端导出 6 列表头 + 9 值行的已知缺陷需容忍 | **支持（以 JSON 为主、CSV 兜底）** |
| Bitwarden `encrypted:true` 导出 | Authenticator 独立 App 的导出**不加密**，正常不会出现；遇到应明确报错 | **明确不支持** |

**一句话结论**：2FAS 明文与密码加密备份、Bitwarden Authenticator 的 JSON/CSV 导出都能在 AuthyH 内**纯本地**导入；
需要新增的原语只有「PBKDF2-HMAC-SHA256 + AES-256-GCM + 标准 Base64」，鸿蒙系统 API 全部具备；
真正的兼容性风险集中在**版本/枚举超界与逐条降级策略**，而非密码学。

---

## 1. 2FAS（`.2fas`）

### 1.1 文件识别

- 扩展名：`.2fas`；iOS 旧版本曾用 `.bak`（`ExchangeConsts.swift` 注释：`oldFileExtension = "bak"`）。
- 内容：UTF-8 JSON 对象（不是 zip、不是 protobuf）。
- 导出文件名：
  - Android：`2fas-backup-yyyyMMddHHmmss.2fas`（`feature/backup/src/main/java/com/twofasapp/feature/backup/ui/export/BackupExportScreen.kt:254`）。
  - iOS：`Backup_yyyy-MM-dd.2fas`（`TwoFAS/Data/MainRepository/DataTypes/ExchangeConsts.swift`）。
  - 2FAS 自家云备份：`2fas-backup-v3.json` / `2fas-backup-v4.json`（`data/cloud/src/main/java/com/twofasapp/data/cloud/googledrive/GoogleDriveImpl.kt:35-36`）。
- 识别顺序建议：`JSON.parse` → 若为对象且含 `schemaVersion` 与 `services`/`servicesEncrypted` → 2FAS；
  若含 `encrypted` 与 `items` → Bitwarden；否则报「无法识别的备份文件」。

### 1.2 顶层字段（`BackupContent`）

来源：`data/services/src/main/java/com/twofasapp/data/services/domain/BackupContent.kt`（Android，`CurrentSchema = 4`）；
`TwoFAS/Data/MainRepository/DataTypes/ExchangeData2.swift`（iOS schema 3/4）、`ExchangeData.swift`（iOS schema 1）。

| 字段 | 类型 | 必需 | 缺省 | 说明 |
| --- | --- | --- | --- | --- |
| `schemaVersion` | Int | 是（导出必写） | Android 默认 4 | 版本号；iOS 1/3/4，Android 3/4（4 自 5.1.0 起） |
| `services` | Array<Service> | 是（可空数组） | `[]` | 明文服务列表；**加密备份时为空数组** |
| `groups` | Array<Group> | 否 | `[]` | 分组；**即使备份加密也保持明文** |
| `servicesEncrypted` | String? | 加密时必需 | `null` | 加密后的 services 载荷（见 1.6） |
| `reference` | String? | 加密时必需 | `null` | 加密后的固定校验串（见 1.6） |
| `updatedAt` | Long (ms) | 否 | 0 | 备份时间（毫秒时间戳） |
| `appVersionCode` | Int | 否 | 0 | 导出 App 版本号（Android versionCode；iOS 为 major\*10000+minor\*100+fix） |
| `appVersionName` | String | 否 | `""` | 导出 App 版本名，如 `"6.1.0"` |
| `appOrigin` | String | 否 | `"android"` | `"android"` 或 `"ios"` |
| `account` | String? | 否 | `null` | 2FAS 云账号邮箱（仅云备份有值；导入忽略） |

加密判定（两端口径略有差异，建议取并集）：

```text
isEncrypted = (servicesEncrypted 非空) OR (reference 非空)      // 建议：任一存在即视为加密
2FAS Android：reference 非空白 → 加密
2FAS iOS    ：servicesEncrypted != nil && reference != nil → 加密
```

- 只有其中一个字段：**视为损坏的加密备份**，报「备份不完整」而不是当作明文解析。
- 明文备份若同时存在 `servicesEncrypted`，以加密为准（正常导出不会出现）。
- `groups` 不加密：**不输入密码也能看到分组名**，这是 2FAS 的设计（隐私提示可写入导入说明）。

Group 字段（`BackupGroup`）：`id: String`（UUID）、`name: String`、`isExpanded: Boolean`、`updatedAt: Long`（缺省 0）。
AuthyH 没有分组模型，**建议忽略 groups 并统计数量**，不因 groups 结构异常而失败。

### 1.3 schema 版本矩阵

| schemaVersion | 来源/引入版本 | 模型 | 与相邻版本的差异 | AuthyH 策略 |
| --- | --- | --- | --- | --- |
| 1 | iOS 旧版（`ExchangeData.swift`） | `ExchangeData` | `service.type`（旧 `ServiceType` 字符串）必填；`icon.selected` 为 `Brand`/`Label`，`icon.brand.id` 为旧类型；无 `iconCollection`、无 `otp.source/link`、无 `serviceTypeID` | **best-effort 支持**：忽略 `type`/`icon`，其余按 v3/v4 规则映射 |
| 2 | 双端源码均无公开模型 | — | 未知（推断为 v1→v3 过渡） | **未验证**：按 v1 形状解析；失败报可读错误，文档标注未验证 |
| 3 | Android 4.2.0–5.0.4（tag 核对：4.2.0/4.5.4/5.0.0/5.0.4 均 `CURRENT_SCHEMA = 3`）；iOS `ExchangeData2` schema 3 | `BackupContent`/`ExchangeData2` | `type`→`serviceTypeID`（UUID）；`icon.brand`→`icon.iconCollection.id`；`otp` 增加 `source`/`link`；`badge.color`/`label.backgroundColor` 序列化为枚举名字符串 | **完整支持** |
| 4 | Android 5.1.0 起（5.0.4=3 → 5.1.0=4）；iOS 当前 | 同上 | **仅内部类型变化**：`Badge.color`、`Label.backgroundColor` 由 `Tint` 枚举改为 `String`；JSON 里 v3 的枚举也序列化为名字（如 `"Red"`、`"LightBlue"`），**线上 JSON 形状与 v3 相同** | **完整支持**（与 v3 同一解析器） |
| ≥5 | 未来版本 | — | 未知 | **明确拒绝**：`不支持的较新备份版本（schemaVersion=N，当前支持 1/3/4）` |

> 结论：**v3 与 v4 可以共用同一解析器**，只有 `schemaVersion` 数字不同。版本判断只需 `> 4 → 拒绝`。

### 1.4 Service 字段（`BackupService`）

来源：`data/services/src/main/java/com/twofasapp/data/services/domain/BackupService.kt`、`TwoFAS/Data/MainRepository/DataTypes/ExchangeData2.swift`。

| 字段 | 类型 | 必需 | 说明 | AuthyH 使用 |
| --- | --- | --- | --- | --- |
| `name` | String | 是 | 显示名（通常是 issuer） | 作为 issuer 兜底 |
| `secret` | String | 是 | Base32 密钥（大小写混用、通常无填充） | 解码为 `Uint8Array` |
| `otp` | Object | 是 | OTP 参数，见 1.5 | 核心 |
| `order` | `{position:Int}` | 是（v3/v4） | 展示顺序，0 起 | 排序后写 `sortOrder` |
| `updatedAt` | Long (ms) | 否 | 更新时间 | 忽略（或用于冲突提示） |
| `serviceTypeID` | String? (UUID) | 否 | 2FAS 内置服务图标类型 ID | 忽略（可映射图标，首版不做） |
| `type` | String? | v1 必需 | 旧版服务类型（如 `"GitHub"`）；v3/v4 无此字段 | 忽略（v1 兼容） |
| `badge` | `{color:String}`? | 否 | 角标颜色名（`Tint` 名，如 `"Red"`、`"LightBlue"`） | 忽略 |
| `icon` | Object? | 否（iOS v3/v4 必填） | `{selected, brand?, label?, iconCollection?}`，见下 | 忽略（`iconKey` 置空） |
| `groupId` | String? | 否 | 所属分组 id（对应 `groups[].id`） | 忽略 |
| `account`（顶层） | String? | 否 | 云账号邮箱 | 忽略 |

`icon` 子结构：

- v3/v4：`selected` ∈ `"Label"` / `"IconCollection"`；`label:{text, backgroundColor}`；`iconCollection:{id}`（UUID）。
  Android 导出**总是**写 `iconCollection.id`（即使 selected=Label），且 `brand` 不写。
- v1：`selected` ∈ `"Brand"` / `"Label"`；`brand:{id:旧ServiceType}`；无 `iconCollection`。

### 1.5 `otp` 字段

| 字段 | 类型 | 必需 | 说明 | 导入映射 |
| --- | --- | --- | --- | --- |
| `issuer` | String? | 否 | 发行方 | `issuer`；为空回退 `service.name` |
| `account` | String? | 否 | 账号/标签 | `account`；为空回退 `otp.label` |
| `label` | String? | 否 | 账号标签（2FAS 内部展示名） | 作为 account 兜底 |
| `digits` | Int? | 否 | 验证码位数，常见 6/8；Android 校验允许 5/6/7/8 | 缺省 6；AuthyH 仅 6/7/8 |
| `period` | Int? | 否 | TOTP 周期秒；Android 校验允许 10/30/60/90，默认 30 | 缺省 30；AuthyH 1–3600 |
| `algorithm` | String? | 否 | `SHA1`/`SHA224`/`SHA256`/`SHA384`/`SHA512` | 缺省 SHA1；仅 SHA1/256/512 |
| `counter` | Int? | HOTP 时 | HOTP 计数器 | HOTP 不支持，忽略 |
| `tokenType` | String? | 否 | `TOTP`/`HOTP`/`STEAM` | 缺省 TOTP；STEAM/HOTP 逐条跳过 |
| `source` | String? | iOS v3/v4 **必填** | `Manual`/`Link`（来源） | 忽略 |
| `link` | String? | 否 | 原始 otpauth URI（source=Link 时有） | 可忽略（字段已齐全） |

> 注意：iOS v3/v4 的 `otp.source` 在 Swift 模型中**非可选**，但 Android 导出的 `source` 也可能缺省；
> 导入器必须容忍缺失，不能因缺少 `source` 而拒绝。

### 1.6 加密备份格式（可离线解密）

#### 1.6.1 字符串布局

来源：`core/cipher/src/main/java/com/twofasapp/cipher/backup/DataEncrypted.kt`。

```text
servicesEncrypted = base64(ciphertext || tag) + ":" + base64(salt) + ":" + base64(iv)
reference         = base64(ciphertext || tag) + ":" + base64(salt) + ":" + base64(iv)
```

- 三段均使用**标准 Base64**（`A-Za-z0-9+/` + `=` 填充，无换行）。2FAS 自实现编码（`core/common/.../ktx/Base64.kt` 的
  `legacyEncodeBase64ToString`），与 RFC 4648 标准字母表一致。
- `ciphertext || tag`：Java `Cipher.doFinal` 输出把 16 字节 GCM tag **附在密文末尾**；不是单独一段。
- `salt`：Android 新生成时 **256 字节**（`BackupSaltGeneratorRandom.kt`：`ByteArray(256)`）；iOS 为 **32 字节**
  （`ExchangeFileEncryption.swift`）；云同步复用旧盐。**必须从字段读取长度，不能假设**。
- `iv`：12 字节随机（`CipherAes.kt` 加密时由 provider 生成，AES/GCM 常用 12 字节）。
- 明文载荷：**JSON 数组**（`BackupService[]`），不是完整 `BackupContent` 对象。
- AAD：无（空）。

#### 1.6.2 KDF / Cipher 参数（双端一致）

| 项目 | 参数 | 依据 |
| --- | --- | --- |
| KDF | PBKDF2-HMAC-SHA256 | `BackupKeyGeneratorPbkdf.kt`：`PBKDF2WithHmacSHA256`；iOS `CCKeyDerivationPBKDF(kCCPBKDF2, ..., kCCPRFHmacAlgSHA256)` |
| 迭代次数 | **10 000** | 同上 `ITERATIONS = 10_000` |
| 派生密钥长度 | **32 字节（256 bit）** | `KEY_LENGTH = 256`（bit）；iOS `keyLength = 32` |
| 盐 | 来自字符串第 2 段（Android 256 B / iOS 32 B） | `DataEncrypted` |
| 密码编码 | **ASCII**（iOS 用 `.ascii`；Android `PBEKeySpec` 取 char 低 8 位） | `ExchangeFileEncryption.swift`；`PBEKeySpec` 语义 |
| Cipher | **AES-256-GCM**，12 B IV，128 bit tag | `CipherAes.kt`：`AES/GCM/NoPadding`、`GCMParameterSpec(128, iv)`；iOS CryptoKit `AES.GCM` |
| 派生次数 | 每个备份只派生一次 key，reference 与 services 各自随机 IV 加密 | `BackupCipherImpl.kt` |

#### 1.6.3 解密流程（含 reference 校验）

```text
1. 取 servicesEncrypted / reference，各 split(":") 必须恰好 3 段。
2. base64 解码 → data, salt, iv；data 长度必须 > 16（末尾 16 字节为 tag）。
3. key = PBKDF2-HMAC-SHA256(password, salt, 10000, 32B)。
4. 先解密 reference：AES-256-GCM(key, iv, ct||tag) → 明文必须严格等于 256 字符常量
   （见附录 A；iOS 显式校验，Android 靠 AEAD tag 失败判定密码错误）。
5. 再解密 servicesEncrypted → UTF-8 → JSON.parse → 必须得到数组。
6. 任一步 AEAD 认证失败 → 「密码错误或文件损坏」；JSON 解析失败 → 「备份内容损坏」。
```

#### 1.6.4 在 HarmonyOS 上能否实现？——能，且只需系统 API

| 原语 | HarmonyOS API（cryptoFramework） | 可行性 |
| --- | --- | --- |
| PBKDF2-HMAC-SHA256 | `createKdf('PBKDF2\|SHA256')` + `PBKDF2Spec{algName,password,salt:Uint8Array,iterations:10000,keySize:32}` → `generateSecret()` | ✅ API 11+；`keySize` 单位为**字节** |
| AES-256 密钥 | `createSymKeyGenerator('AES256').convertKey({data:key})` | ✅ |
| AES-256-GCM 解密 | `createCipher('AES256\|GCM\|NoPadding')` + `GcmParamsSpec{algName:'GcmParamsSpec',iv:{data:iv},aad:{data:空},authTag:{data:tag}}` | ✅ **与 2FAS 布局天然吻合**：SDK 文档明确「加密时从 doFinal 返回的 DataBlob 末尾取 16 字节作为 authTag」，即系统加密输出也是 `ct‖tag` |
| 标准 Base64 解码 | `@ohos.util` 的 `Base64Helper.decodeSync(string)` | ✅ 支持标准字母表/填充 |
| JSON | 内置 `JSON.parse` | ✅ |
| 密码编码差异 | 鸿蒙 `PBKDF2Spec.password` 为 string 时按 **UTF-8** 编码；2FAS 实际为 ASCII 语义 | ⚠️ 仅当密码含非 ASCII 字符时可能不一致；**建议导入器对非 ASCII 密码给出明确提示/拒绝** |

> 现有工程已有同类设备侧封装可参照（**不要修改**，仅作模式参考）：
> `app/entry/src/main/ets/lib/migrationCrypto.ets` 中 `deviceAesGcmDecrypt` 使用
> `createCipher('AES256|GCM|NoPadding')` + `GcmParamsSpec.authTag` 分离 tag 的模式，与本节需求一致。

#### 1.6.5 设备侧自检向量（建议首次解密前做一次自检，失败则提示「设备加密能力异常」）

PBKDF2-HMAC-SHA256（password=`"password"`, salt=`"salt"`, dkLen=32；已用 Node/OpenSSL 计算，属公开标准向量）：

```text
c=1     120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b
c=2     ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43
c=4096  c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a
```

> 注：2FAS 实际迭代次数固定 10 000，上表仅用于验证设备 KDF 输出与标准一致（可用 c=1 的向量快速自检）。

### 1.7 官方导入行为参考（用于对齐边界策略）

Android `data/services/src/main/java/com/twofasapp/data/services/BackupRepositoryImpl.kt`：

- 读取文件上限 **100 MB**（`100 * 1024 * 1024`），超限抛 `FileTooBigException`；`OutOfMemoryError` 也转同一错误。
- **不校验 `schemaVersion`**，直接反序列化（旧版可能因此误读新字段）；iOS 则显式 `schemaVersion > 4 → newerSchema`。
  → AuthyH 应采用 **iOS 的严格策略**（拒绝 >4），更安全。
- 导入顺序：先 groups，再 services；services 按 `order.position` 升序。
- 去重：按 `secret.lowercase()` 与**本地已有**条目比较，已存在则跳过（不覆盖）；文件内部重复不去重。
- 逐条 `checkServiceValid`：用 secret 实际生成一次 OTP（Base32 解码 + HMAC），任一条非法**整包失败**。
- 解密失败（`AEADBadTagException`）→ `DecryptWrongPassword`。
- 旧格式兼容：`service.type`（legacy `ServiceType`）经 `LegacyTypeToId` 映射；`icon.brand.id` 同理。

iOS `TwoFAS/Data/Interactors/ImportFromFileInteractor.swift`：

- `parseContent` 先按 `ExchangeData2` 解（要求 `schemaVersion == 3 || 4`），失败再按 `ExchangeData`（v1）解。
- `schemaVersion > 4` → `newerSchema`；加密但缺 `reference`/`servicesEncrypted` → `cantReadFile`；
  解密失败 → `wrongPassword`；解密后 JSON 解析失败 → `cantReadFile`。

**AuthyH 建议**：比 2FAS Android 更宽松（逐条跳过 + 汇总报告），比 iOS 略宽松（v2 best-effort），
但**版本上限严格**（>4 拒绝）。理由：迁移场景用户最怕「一条坏数据导致整包失败」，而新版本格式误读风险高于丢一条。

### 1.8 错误与边界处理（2FAS）

| 场景 | 建议行为 | 用户可见文案（示例） |
| --- | --- | --- |
| 非 JSON / 顶层非对象 | 整包失败 | 「不是有效的 2FAS 备份文件」 |
| 缺 `schemaVersion` 或非整数 | 整包失败 | 「备份缺少版本信息」 |
| `schemaVersion` > 4 | 整包失败 | 「备份版本过新（N），请升级 AuthyH」 |
| `schemaVersion` = 2 | 按 v1 形状尝试；失败提示未验证版本 | 「该备份版本未经充分验证，可能无法完整导入」 |
| `servicesEncrypted`/仅 `reference` 单边存在 | 整包失败 | 「加密备份不完整」 |
| 加密备份未输入密码 | 需要密码流程 | 弹出密码输入框 |
| 密码错误 / 密文被篡改 | 解密失败（AEAD tag 不匹配），不区分二者 | 「密码错误或备份已损坏」 |
| Base64 段数 ≠ 3 / 非法 Base64 | 解密失败 | 同上 |
| 解密后不是 JSON 数组 | 整包失败 | 「备份内容损坏」 |
| 单条缺 `secret` | **跳过该条** | 「N 条缺少密钥，已跳过」 |
| `secret` 非 Base32 / 空 / 超 1024 B | 跳过该条 | 「N 条密钥格式无效，已跳过」 |
| `algorithm` 缺失 | 按 SHA1（2FAS 域默认） | 不提示（或汇总提示） |
| `algorithm` 未知（如 MD5）或 SHA224/SHA384 | 跳过该条（**不静默降级**） | 「N 条使用了不支持的算法（SHA224/SHA384/…）」 |
| `digits` 缺失 | 按 6 | — |
| `digits` 为 5 或 >8 | 跳过该条 | 「N 条验证码位数不受支持（仅 6/7/8）」 |
| `period` 缺失 | 按 30 | — |
| `period` 不在 1–3600 | 跳过该条 | 「N 条周期参数无效」 |
| `tokenType` 缺失 | 按 TOTP | — |
| `tokenType` = STEAM | 跳过该条 | 「Steam 验证码暂不支持」 |
| `tokenType` = HOTP | 跳过该条 | 「HOTP 计数器验证码暂不支持」 |
| `otp` 缺失/非对象 | 跳过该条 | 「N 条缺少 OTP 参数」 |
| `order.position` 缺失/非法 | 用数组下标排序 | — |
| 文件内重复 secret | 身份键归一后合并，第二条标记重复 | 「N 条与前面条目重复」 |
| 与已有账号同名不同密钥 | 标记冲突，不覆盖 | 「N 条与已有账号同名，未导入」 |
| 文件 > 100 MB（2FAS 自身上限） | 直接拒绝（读文件前 stat） | 「文件过大」 |
| 文件 > AuthyH 文本上限但 < 100 MB | **不要复用 1 MB 粘贴文本限制**；文件导入单独限制（建议 32 MB） | — |
| `groups` 结构异常 | 忽略并继续 | — |
| 服务数 > AuthyH `IMPORT_MAX_ITEMS`(1000) | 需按文件导入放宽或分批；建议上限 5000 并提示 | 「条目过多，仅导入前 N 条」 |

### 1.9 合成夹具

完整夹具在 `research/migration-formats/2fas-bitwarden/fixtures/2fas/`（14 个文件中的 9 个），
精简副本在 `research/migration-formats/fixtures/`。全部为合成数据，secret 均为 RFC 6238/公开示例。

| 夹具 | 用途 | 期望 |
| --- | --- | --- |
| `plain-v4-android.2fas` | Android 6.1.0 schema 4 明文 | 2 条可导入（SHA1/6 位、SHA256/8 位/60 s），STEAM/HOTP 各 1 条不支持 |
| `plain-v3-android.2fas` | schema 3 明文 | 与 v4 同解析器，2 条可导入 |
| `plain-v1-ios.2fas` | iOS schema 1 legacy | 2 条可导入（`type`/`icon.brand` 忽略） |
| `schema2-legacy.2fas` | 未验证版本 | 按 v1 形状 best-effort，1 条可导入 |
| `schema5-future.2fas` | 未来版本 | 整包拒绝 |
| `missing-secret.2fas` | 缺 secret | 1 条跳过 + 1 条可导入 |
| `unknown-algorithm.2fas` | MD5 | 跳过并给出原因 |
| `duplicate-secrets.2fas` | 大小写不同的同一 secret | 归一后去重 |
| `encrypted-v4.2fas` | 密码加密 | 密码 `2fas-fixture-pass-2026`；解密后与 `plain-v4-android.2fas` 前两条逐字段一致 |

生成与验证（可复现）：

```bash
cd research/migration-formats/2fas-bitwarden
/Applications/DevEco-Studio.app/Contents/tools/node/bin/node generate-fixtures.mjs   # 确定性重建加密夹具
/Applications/DevEco-Studio.app/Contents/tools/node/bin/node verify-formats.mjs     # 23 项断言
python3 verify/crosscheck.py                                                        # Python cryptography 独立解密
/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home/bin/javac -d verify/out verify/CrossCheck.java
/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home/bin/java -cp verify/out CrossCheck fixtures/2fas/encrypted-v4.2fas
```

验证结果（2026-12-09 本机执行）：

- Node v24.14.1 / OpenSSL 3.5.5：**23/23 项断言通过**（明文 v1/v3/v4、schema2/5、缺字段、未知算法、重复、
  加密解密、错误密码、篡改密文、结构错误、Bitwarden JSON/CSV、RFC 6238 18 组向量、Base32 边界、大小限制）。
- Python 3 + cryptography 48.0.0：独立解密夹具通过（salt 256 B、iv 12 B、tag 16 B、ct 1011 B；错误密码 `InvalidTag`）。
- Java 25（JBR）+ JCA：独立解密夹具通过（`PBKDF2WithHmacSHA256` + `AES/GCM/NoPadding`；错误密码 `AEADBadTagException`）。
- 三套独立实现（Node/OpenSSL、Python/cryptography、Java/JCA）对同一夹具结果一致 → 加密参数假设成立。

---

## 2. Bitwarden Authenticator（独立 App）

### 2.1 官方导出方式

来源：[Bitwarden Help — Import & Export Authenticator Data](https://bitwarden.com/help/authenticator-import-export/)
（`.md` 原文：`https://bitwarden.com/help/authenticator-import-export.md`）。

- 路径：Authenticator App → **Settings → Export** → 选择 **File format: .json / .csv** → **Export items**。
- 官方明确：导出**只包含本机验证码**；已同步到 Bitwarden 账户的条目不包含在导出中。
- 导出**不加密**；JSON 中 `encrypted` 字段为格式标记（独立 App 导出恒为 `false`）。
- 官方导入支持：Authenticator Export (JSON，含 Password Manager 导出的 .json)、Google QR、LastPass、2FAS（仅未加密）、Raivo、Aegis。

### 2.2 JSON 结构

官方文档示例（原文）：

```json
{
  "encrypted": false,
  "items": [
    {
      "favorite": false,
      "id": "52A4DFB0-...",
      "login": {
        "totp": "otpauth://totp/Amazon:alice@bitwarden.com?secret=...&issuer=Amazon&algorithm=SHA1&digits=6&period=30",
        "username": "alice@bitwarden.com"
      },
      "name": "Amazon",
      "type": 1
    }
  ]
}
```

Android 导出模型（`authenticator/src/main/kotlin/com/bitwarden/authenticator/data/authenticator/manager/model/ExportJsonData.kt`）：

| 字段 | 类型 | 必需 | 说明 |
| --- | --- | --- | --- |
| `encrypted` | Boolean | 是 | 独立 App 导出恒为 `false`；`true` 表示加密库导出（不支持） |
| `items` | Array<Item> | 是 | 条目列表 |

Item（Android `ExportItem` / iOS `CipherLike`）：

| 字段 | 类型 | 必需 | 说明 | AuthyH 使用 |
| --- | --- | --- | --- | --- |
| `id` | String | 是 | UUID | 忽略（重新生成 id） |
| `name` | String | 是 | 条目名；Android 导出时取 issuer | 作为 issuer/显示名兜底 |
| `type` | Int | 是 | `1` = login | 忽略（或仅处理 1） |
| `login` | Object? | 否 | 登录数据；**TOTP 在其 `totp` 字段** | 核心 |
| `login.totp` | String? | 否 | otpauth URI / `steam://` / 裸 Base32 | 解析为 TOTP |
| `login.username` | String? | 否 | 用户名（Android 导出模型无此字段，官方示例/iOS 有） | 可作 account 兜底 |
| `login.password`/`uris` | — | 否 | 密码库导出才有；独立 App 导出无 | 忽略 |
| `favorite` | Boolean | 是 | 收藏 | 忽略 |
| `folderId`/`organizationId`/`collectionIds`/`notes` | 可空 | 否 | 密码库导出才有值 | 忽略 |

> 官方文档示例含 `login.username`，但 **Android 导出模型没有 username**、iOS 有 → 导入器必须按可选字段处理。
> 独立 App 导出的条目通常只有 `id/name/type/favorite/login.totp`（可空字段被省略）。

### 2.3 TOTP 参数的存放方式

Bitwarden 把 TOTP 参数**全部放在 otpauth URI 里**，没有独立字段：

```text
otpauth://totp/<issuer>:<account>?secret=<BASE32>&issuer=<issuer>&algorithm=SHA1&digits=6&period=30
steam://<BASE32>                      // Steam Guard
<BASE32>                              // 裸密钥（旧数据/密码库导出可能出现）
```

- Android 导出（`AuthenticatorItemEntity.toOtpAuthUriString()`）**总是显式写出** `algorithm`/`digits`/`period`；
  label 为 `accountName`（空则 issuer），有 issuer 时形如 `issuer:accountName`。
- 参数名与标准 otpauth 一致：`secret`、`issuer`、`algorithm`、`digits`、`period`（HOTP 为 `counter`）。
- 缺省语义（官方导入器 `BitwardenExportParser.kt`）：`algorithm` 缺省 SHA1、`period` 缺省 30、`digits` 缺省 6；
  issuer 取 query 的 `issuer`，否则用条目 `name`。
- 官方 JSON 示例的 `login.totp` 值本身就是 otpauth URI，可直接复用 AuthyH 现有 `parseOtpAuthUriStrict`。

### 2.4 CSV 格式

官方 11 列表头（iOS `ExportItemsService.swift` 与官方文档一致）：

```text
folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp
```

- TOTP 在 `login_totp` 列；`login_uri`/`login_username`/`login_password` 与 TOTP 无关。
- **Android 端已知缺陷**（`AuthenticatorRepositoryImpl.kt:304,320`）：表头只写 6 列
  `folder,favorite,type,name,login_uri,login_totp`，但每行实际写 9 个值：
  `",,1,<issuer>,,<otpauth URI>,<issuer>,<period>,<digits>"`（name=issuer、login_uri 为空、login_totp=otpauth，
  后 3 个值无表头）。→ 解析器必须**按表头索引取 `login_totp`、忽略多余列**，不能要求列数一致。
- CSV 值可能含逗号/引号（issuer 名称），需 RFC 4180 解析（支持 `""` 转义）；文件可能带 UTF-8 BOM。
- 建议：**JSON 优先**；CSV 仅在用户选择或 JSON 不可用时兜底，且只取 `login_totp` 列。

### 2.5 是否加密

- Authenticator 独立 App 的 JSON/CSV 导出**不加密**，`encrypted` 恒为 `false`（Android 源码写死 `encrypted = false`）。
- 若遇到 `encrypted: true`（例如用户误传了 Password Manager 的加密库导出）：**明确不支持**，
  提示「这是 Bitwarden 密码库的加密导出，请改用 Authenticator 的导出文件」。
- 加密库导出通常形如 `{"encrypted":true,"passwordProtected":true,"data":"2.…"}`，无 `items` 数组，可直接据此识别。

### 2.6 错误与边界处理（Bitwarden）

| 场景 | 建议行为 | 文案 |
| --- | --- | --- |
| 非 JSON / 顶层非对象 | 整包失败 | 「不是有效的 Bitwarden 导出文件」 |
| `encrypted` 缺失/非布尔 | 整包失败 | 「导出文件缺少 encrypted 标记」 |
| `encrypted: true` | 整包失败 | 「不支持加密的 Bitwarden 导出」 |
| `items` 缺失/非数组 | 整包失败 | 「导出文件缺少 items 列表」 |
| `login` 缺失或 `login.totp` 为空 | 跳过该条 | 「N 条不含验证码，已跳过」 |
| `login.totp` 为 `steam://` | 跳过该条 | 「Steam 验证码暂不支持」 |
| `login.totp` 为裸 Base32 | 按 TOTP 处理，issuer 用条目 `name` | — |
| otpauth URI 非法（结构/编码/重复参数/未知参数） | 跳过该条 | 「N 条验证码链接格式无效」 |
| 未知 algorithm / SHA224/384 | 跳过该条 | 同 2FAS |
| digits 5 或 >8、period 越界 | 跳过该条 | 同 2FAS |
| CSV 缺 `login_totp` 列 | 整包失败（提示改用 JSON） | 「CSV 缺少 login_totp 列」 |
| CSV 行值多于表头 | 忽略多余列并继续 | — |
| `name` 与已有账号同名不同密钥 | 冲突，不覆盖 | 「N 条与已有账号同名，未导入」 |
| 文件内重复 | 身份键归一后合并 | 「N 条重复」 |
| 文件过大 | 与 2FAS 同策略（建议 32 MB 上限） | 「文件过大」 |

### 2.7 合成夹具

`research/migration-formats/2fas-bitwarden/fixtures/bitwarden/`：

| 夹具 | 用途 | 期望 |
| --- | --- | --- |
| `authenticator-export.json` | 独立 App 导出 | 7 条 → 4 可导入（otpauth×3 + 裸 Base32），Steam 不支持，2 条无 TOTP 跳过 |
| `authenticator-export-password-manager.json` | 密码库导出（含 folders/collections/uris） | 可识别 `isPasswordManager`，走同一 TOTP 解析 |
| `authenticator-export-encrypted.json` | `encrypted:true` | 整包拒绝 |
| `authenticator-export-11col.csv` | 官方 11 列 | 2 可导入 + 1 无 TOTP |
| `authenticator-export-android-6col.csv` | Android 6 列表头 + 9 值行 | 容忍多余列，2 可导入 + 1 Steam 不支持 |

精简副本：`research/migration-formats/fixtures/bitwarden-authenticator-synthetic.{json,csv}`。

---
## 3. 支持矩阵（汇总）

| 能力 | 状态 | 依据/备注 |
| --- | --- | --- |
| 2FAS 明文 v3/v4：TOTP、SHA1/SHA256/SHA512、6/7/8 位、1–3600 s | ✅ 完整支持 | 字段齐全，直接映射 |
| 2FAS 明文 v3/v4：SHA224/SHA384 | ❌ 明确不支持 | AuthyH `normalizeAlgorithm` 仅三算法；逐条跳过 |
| 2FAS 明文 v3/v4：digits=5（常见于 Steam 条目） | ❌ 明确不支持 | AuthyH 仅 6/7/8；逐条跳过 |
| 2FAS 明文 v3/v4：HOTP（`counter`） | ❌ 明确不支持 | `buildImportPlan` 将非 TOTP 标记 unsupported |
| 2FAS 明文 v3/v4：STEAM | ❌ 明确不支持 | 5 位字母表模型不同 |
| 2FAS 明文 v1（iOS 旧版） | ⚠️ 部分支持 | `type`/`brand` 忽略，其余映射；无官方 Android v1 样本 |
| 2FAS schema 2 | ⚠️ 未验证 | 按 v1 形状 best-effort |
| 2FAS schema ≥5 | ❌ 明确不支持 | 拒绝，防误读 |
| 2FAS 密码加密（PBKDF2-SHA256 10k/32B + AES-256-GCM） | ✅ 完整支持 | 鸿蒙 cryptoFramework 可实现；三实现交叉验证通过 |
| 2FAS 云同步 `keyEncoded` | ❌ 明确不支持 | 非导出文件格式，密钥只在 2FAS 云同步内部 |
| 2FAS groups / badge / icon / serviceTypeID | ➖ 忽略 | AuthyH 无对应模型；仅统计数量 |
| Bitwarden Authenticator JSON `items[].login.totp` | ✅ 完整支持 | otpauth URI 复用现有严格解析 |
| Bitwarden 裸 Base32 / `steam://` | ⚠️/❌ | 裸 Base32 支持；steam 明确不支持 |
| Bitwarden CSV 11 列 | ✅ 支持（兜底） | `login_totp` 列 |
| Bitwarden Android CSV 6 列 + 9 值行 | ✅ 容忍 | 按表头索引、忽略多余列 |
| Bitwarden 密码库导出（含 folders/collections/uris） | ✅ 同一解析路径 | 只是多了可忽略字段 |
| Bitwarden `encrypted:true` 导出 | ❌ 明确不支持 | 非 Authenticator 导出格式 |

---

## 4. 与 AuthyH 现有导入框架的衔接

现有纯 TS 解析层 `app/entry/src/main/ets/lib/totp.ts`（**只读参照，不要修改**）已提供：

- `ParsedOtpAuth` / `ImportCandidate` / `ImportSkip` / `ImportSourceResult`；
- `parseOtpAuthUriStrict`（严格 otpauth 解析）；
- `buildImportPlan`（importable/duplicate/conflict/unsupported 分类）；
- `buildImportedAccount`（生成 `StoredAccount`）；
- 上限：`IMPORT_MAX_ITEMS = 1000`、`IMPORT_MAX_TEXT_CHARS = 1 MB`、`IMPORT_MAX_SECRET_BYTES = 1024`、`IMPORT_MAX_NAME_CHARS = 256`。

**衔接建议**：

1. 新格式解析器作为**独立纯 TS 文件**（如 `lib/importFormats.ts`），只依赖 `totp.ts` 的导出类型与 `base32Decode`，
   不修改 `totp.ts`；设备侧解密放 `migrationCrypto.ets` 同层新函数（或复用其中 AES-GCM 模式）。
2. 2FAS/Bitwarden 每条解析结果统一转成 `ImportCandidate`（`parsed: ParsedOtpAuth`），再交给 `buildImportPlan`，
   天然获得去重/冲突/不支持分类与预览 UI。
3. 文件导入**不要**走 `parseOtpAuthText` 的 1 MB 文本上限；按文件读取（建议 ≤32 MB），
   条目数上限建议放宽到 5000 并在超限时提示（`IMPORT_MAX_ITEMS` 是常量，需新增文件导入专用上限，勿改原常量语义）。
4. 解密能力检测：`canIUse('SystemCapability.Security.CryptoFramework.Kdf')` 等（可参照 `migrationCrypto.ets` 的 `isAegisDecryptSupported`）。

---

## 5. ArkTS 导入器伪代码（可直接落地）

> 说明：以下为**伪代码级**建议，类型名与现有 `totp.ts` 对齐；实际实现需按 ArkTS 严格类型规则调整。
> 所有条目最终都转成 `ImportCandidate`，复用现有 `buildImportPlan`。

### 5.1 公共类型

```ts
interface TwoFasOtp {
  link?: string; label?: string; account?: string; issuer?: string;
  digits?: number; period?: number; algorithm?: string;
  counter?: number; tokenType?: string; source?: string;
}

interface TwoFasService {
  name?: string; secret?: string; updatedAt?: number;
  type?: string; serviceTypeID?: string;
  otp?: TwoFasOtp;
  order?: { position?: number };
  badge?: { color?: string };
  icon?: { selected?: string; brand?: { id?: string }; label?: { text?: string; backgroundColor?: string };
           iconCollection?: { id?: string } };
  groupId?: string;
}

interface TwoFasDocument {
  schemaVersion?: number; appOrigin?: string; appVersionName?: string; appVersionCode?: number;
  updatedAt?: number; account?: string;
  services?: TwoFasService[];
  groups?: { id?: string; name?: string; isExpanded?: boolean; updatedAt?: number }[];
  servicesEncrypted?: string; reference?: string;
}
```

### 5.2 入口

```ts
// 2FAS：明文
export function parseTwoFasPlain(text: string, sourceLabel: string): ImportSourceResult
// 2FAS：加密（设备侧 crypto 注入，便于 Node 测试）
export async function decryptTwoFasBackup(text: string, password: string,
  crypto: TwoFasCrypto, sourceLabel: string): Promise<ImportSourceResult>
// Bitwarden：JSON
export function parseBitwardenJson(text: string, sourceLabel: string): ImportSourceResult
// Bitwarden：CSV（兜底）
export function parseBitwardenCsv(text: string, sourceLabel: string): ImportSourceResult
```

### 5.3 2FAS 明文解析

```ts
function parseTwoFasPlain(text: string, sourceLabel: string): ImportSourceResult {
  let doc: TwoFasDocument;
  try { doc = JSON.parse(text) as TwoFasDocument; }
  catch (e) { throw new Error('不是有效的 2FAS 备份文件'); }

  const schema: number = doc.schemaVersion ?? 0;
  if (!Number.isInteger(schema) || schema < 1) throw new Error('备份缺少版本信息');
  if (schema > 4) throw new Error('备份版本过新（' + schema + '），请升级 AuthyH');
  if (doc.servicesEncrypted || doc.reference) throw new Error('这是加密备份，请输入密码');

  const services: TwoFasService[] = doc.services ?? [];
  // 先按 order.position 排序（缺失用下标），再逐条映射
  const ordered: TwoFasService[] = services.slice().sort((a, b) =>
    ((a.order?.position ?? 0) - (b.order?.position ?? 0)));

  const candidates: ImportCandidate[] = [];
  const skipped: ImportSkip[] = [];
  for (let i = 0; i < ordered.length; i++) {
    const svc: TwoFasService = ordered[i];
    const name: string = svc.name ?? '未命名';
    try {
      const parsed: ParsedOtpAuth = mapTwoFasService(svc);   // 见下
      candidates.push({ source: sourceLabel + '#' + (i + 1), parsed: parsed });
    } catch (e) {
      skipped.push({ source: sourceLabel + '#' + (i + 1), name: name, reason: (e as Error).message });
    }
  }
  return { candidates: candidates, skipped: skipped };
}

function mapTwoFasService(svc: TwoFasService): ParsedOtpAuth {
  const secretRaw: string = svc.secret ?? '';
  if (secretRaw.length === 0) throw new Error('缺少密钥');
  const secret: Uint8Array = base32Decode(secretRaw);       // 现有函数，非法字符会抛错
  if (secret.length === 0) throw new Error('密钥为空');
  if (secret.length > 1024) throw new Error('密钥过长');

  const otp: TwoFasOtp = svc.otp ?? {};
  const tokenType: string = (otp.tokenType ?? 'TOTP').toUpperCase();
  if (tokenType === 'STEAM') throw new Error('Steam 验证码暂不支持');
  if (tokenType === 'HOTP') throw new Error('HOTP 计数器验证码暂不支持');
  if (tokenType !== 'TOTP') throw new Error('未知验证码类型: ' + tokenType);

  const algorithm: string = (otp.algorithm ?? 'SHA1').toUpperCase();
  if (algorithm !== 'SHA1' && algorithm !== 'SHA256' && algorithm !== 'SHA512') {
    throw new Error('不支持的算法: ' + algorithm);
  }
  const digits: number = otp.digits ?? 6;
  if (digits < 6 || digits > 8) throw new Error('不支持的验证码位数: ' + digits);
  const period: number = otp.period ?? 30;
  if (period < 1 || period > 3600) throw new Error('不支持的周期: ' + period);

  const issuer: string = (otp.issuer ?? svc.name ?? '').trim();
  const account: string = (otp.account ?? otp.label ?? '').trim();
  if (issuer.length === 0 && account.length === 0) throw new Error('缺少账号名称');

  const parsed: ParsedOtpAuth = {
    type: 'totp', issuer: issuer, account: account,
    secretBase32: secretRaw.replace(/[= \t\r\n-]/g, '').toUpperCase(),
    secret: secret, algorithm: algorithm, digits: digits, period: period, counter: 0
  };
  return parsed;
}
```

### 5.4 2FAS 加密备份解密（设备侧注入）

```ts
interface TwoFasCrypto {
  // PBKDF2-HMAC-SHA256(password, salt, 10000, 32) -> 32B
  pbkdf2Sha256(password: Uint8Array, salt: Uint8Array, iterations: number, keySize: number): Promise<Uint8Array>;
  // AES-256-GCM 解密；入参为 ct||tag 合体，返回明文
  aesGcmDecrypt(key: Uint8Array, iv: Uint8Array, ciphertextAndTag: Uint8Array): Promise<Uint8Array>;
}

const TWO_FAS_REFERENCE: string = 'tRViSsLK…（完整 256 字符常量，见附录 A）';

async function decryptTwoFasBackup(text: string, password: string, crypto: TwoFasCrypto,
  sourceLabel: string): Promise<ImportSourceResult> {
  const doc: TwoFasDocument = JSON.parse(text) as TwoFasDocument;
  if (!doc.servicesEncrypted || !doc.reference) throw new Error('加密备份不完整');
  const pw: Uint8Array = asciiEncode(password);   // 非 ASCII 密码需提示/拒绝
  const ref: DataEncrypted = parseDataEncrypted(doc.reference);       // 3 段 + base64 + tag 校验
  const refKey: Uint8Array = await crypto.pbkdf2Sha256(pw, ref.salt, 10000, 32);
  const refPlain: Uint8Array = await crypto.aesGcmDecrypt(refKey, ref.iv, ref.ctAndTag);
  if (utf8Decode(refPlain) !== TWO_FAS_REFERENCE) throw new Error('密码错误或备份已损坏');

  const svc: DataEncrypted = parseDataEncrypted(doc.servicesEncrypted);
  const svcKey: Uint8Array = await crypto.pbkdf2Sha256(pw, svc.salt, 10000, 32);
  const plain: Uint8Array = await crypto.aesGcmDecrypt(svcKey, svc.iv, svc.ctAndTag);
  let services: TwoFasService[];
  try { services = JSON.parse(utf8Decode(plain)) as TwoFasService[]; }
  catch (e) { throw new Error('备份内容损坏'); }
  // 之后与明文路径共用 mapTwoFasService / 汇总逻辑
  ...
}
```

### 5.5 Bitwarden JSON 解析

```ts
interface BitwardenItem {
  id?: string; name?: string; type?: number; favorite?: boolean;
  login?: { totp?: string; username?: string };
}

function parseBitwardenJson(text: string, sourceLabel: string): ImportSourceResult {
  const doc = JSON.parse(text) as { encrypted?: boolean; items?: BitwardenItem[] };
  if (doc.encrypted === true) throw new Error('不支持加密的 Bitwarden 导出');
  if (doc.encrypted !== false) throw new Error('导出文件缺少 encrypted 标记');
  if (!Array.isArray(doc.items)) throw new Error('导出文件缺少 items 列表');

  const candidates: ImportCandidate[] = [];
  const skipped: ImportSkip[] = [];
  for (let i = 0; i < doc.items.length; i++) {
    const item: BitwardenItem = doc.items[i];
    const name: string = item.name ?? '未命名';
    const totp: string = item.login?.totp ?? '';
    if (totp.length === 0) { skipped.push({ source: sourceLabel + '#' + (i + 1), name: name, reason: '不含验证码' }); continue; }
    try {
      const parsed: ParsedOtpAuth = parseBitwardenTotp(totp, name);
      candidates.push({ source: sourceLabel + '#' + (i + 1), parsed: parsed });
    } catch (e) {
      skipped.push({ source: sourceLabel + '#' + (i + 1), name: name, reason: (e as Error).message });
    }
  }
  return { candidates: candidates, skipped: skipped };
}

function parseBitwardenTotp(totp: string, name: string): ParsedOtpAuth {
  if (totp.indexOf('steam://') === 0) throw new Error('Steam 验证码暂不支持');
  if (totp.indexOf('otpauth://') === 0) {
    const parsed: ParsedOtpAuth = parseOtpAuthUriStrict(totp);   // 现有严格解析
    if (parsed.type !== 'totp') throw new Error('HOTP 计数器验证码暂不支持');
    return parsed;
  }
  // 裸 Base32：按官方语义补全为 TOTP 缺省参数
  const secret: Uint8Array = base32Decode(totp);
  return { type: 'totp', issuer: name, account: '', secretBase32: totp.toUpperCase(),
           secret: secret, algorithm: 'SHA1', digits: 6, period: 30, counter: 0 };
}
```

### 5.6 统一预览与写入

```ts
const plan: ImportPlan = buildImportPlan(allCandidates, existingAccounts);
// plan.items 逐条展示 importable/duplicate/conflict/unsupported；skipped 单独汇总
// 用户确认后：
for (const item of plan.items) {
  if (item.status !== IMPORT_STATUS_IMPORTABLE) continue;
  const account: StoredAccount = buildImportedAccount(item.parsed,
    generateAccountId(Date.now(), Math.random()), nextSortOrder++, Date.now());
  await vaultStore.add(account);
}
```

---

## 6. 未验证项 / 后续工作

| 项 | 状态 | 说明/建议 |
| --- | --- | --- |
| 2FAS schema 2 真实结构 | **未验证** | 双端公开源码均无 v2 模型；只能按 v1 形状 best-effort。建议收集真实 v2 样本后补测 |
| 2FAS Android 旧版本（<4.2.0）导出 schema 1 | **未验证** | 公开 tag 最早 4.2.0 即 schema 3；v1 模型来自 iOS |
| 鸿蒙真机 PBKDF2/AES-GCM 输出与标准一致 | **未在真机验证** | API 参数与语义已按 SDK d.ts 确认；建议实现后先用 1.6.5 向量自检，再用夹具端到端解密 |
| 鸿蒙 `PBKDF2Spec.password` 非 ASCII 行为 | **未验证** | SDK 文档明示按 UTF-8；2FAS 为 ASCII 语义。建议拒绝/提示非 ASCII 密码 |
| 2FAS iOS 实际导出是否总含 `otp.source`/`iconCollection` | 源码确认，**无真实样本** | 模型要求 source 非可选；导入器已按容忍缺失设计 |
| Bitwarden Android JSON 空字段是否省略 | **未逐字节验证** | kotlinx 默认配置推断 null 字段省略；导入器按可选处理即可 |
| Bitwarden iOS JSON 键顺序/转义 | 源码确认（`.sortedKeys`/`.withoutEscapingSlashes`） | 不影响解析 |
| Bitwarden 独立 App 导出是否可能加密 | 官方文档/源码均否定 | 遇到 `encrypted:true` 仍按不支持处理 |
| 2FAS 大文件（数千条）性能 | **未验证** | 建议 32 MB 上限 + 分批解析，避免 UI 线程卡顿 |
| 2FAS groups 导入 | 不实现 | AuthyH 无分组模型；仅统计并提示忽略数量 |
| 图标/品牌映射 | 不实现（首版） | `iconCollection.id` 与 2FAS 品牌库绑定，无法离线映射到 AuthyH 图标 |

---

## 附录 A：2FAS reference 常量（256 字符）

来源：Android `BackupContent.kt` `Reference`、iOS `TwoFAS/opensource/Keys.swift`（两处逐字符一致，已核对）。

```text
tRViSsLKzd86Hprh4ceC2OP7xazn4rrt4xhfEUbOjxLX8Rc3mkISXE0lWbmnWfggogbBJhtYgpK6fMl1D6mtsy92R3HkdGfwuXbzLebqVFJsR7IZ2w58t938iymwG4824igYy1wi6n2WDpO1Q1P69zwJGs2F5a1qP4MyIiDSD7NCV2OvidXQCBnDlGfmz0f1BQySRkkt4ryiJeCjD2o4QsveJ9uDBUn8ELyOrESv5R5DMDkD4iAF8TXU7KyoJujd
```

## 附录 B：参考来源

### 2FAS Android（`twofas/2fas-android` @ `4ad83b2b`）

- 备份模型：[`data/services/src/main/java/com/twofasapp/data/services/domain/BackupContent.kt`](https://github.com/twofas/2fas-android/blob/develop/data/services/src/main/java/com/twofasapp/data/services/domain/BackupContent.kt)
- 服务模型：[`.../domain/BackupService.kt`](https://github.com/twofas/2fas-android/blob/develop/data/services/src/main/java/com/twofasapp/data/services/domain/BackupService.kt)
- 导入/导出/100MB 限制：[`data/services/src/main/java/com/twofasapp/data/services/BackupRepositoryImpl.kt`](https://github.com/twofas/2fas-android/blob/develop/data/services/src/main/java/com/twofasapp/data/services/BackupRepositoryImpl.kt)
- 字段映射：[`data/services/src/main/java/com/twofasapp/data/services/mapper/ServiceMapper.kt`](https://github.com/twofas/2fas-android/blob/develop/data/services/src/main/java/com/twofasapp/data/services/mapper/ServiceMapper.kt)
- 加密实现：[`core/cipher/src/main/java/com/twofasapp/cipher/backup/BackupCipherImpl.kt`](https://github.com/twofas/2fas-android/blob/develop/core/cipher/src/main/java/com/twofasapp/cipher/backup/BackupCipherImpl.kt)、
  [`DataEncrypted.kt`](https://github.com/twofas/2fas-android/blob/develop/core/cipher/src/main/java/com/twofasapp/cipher/backup/DataEncrypted.kt)、
  [`internal/BackupKeyGeneratorPbkdf.kt`](https://github.com/twofas/2fas-android/blob/develop/core/cipher/src/main/java/com/twofasapp/cipher/backup/internal/BackupKeyGeneratorPbkdf.kt)、
  [`internal/BackupSaltGeneratorRandom.kt`](https://github.com/twofas/2fas-android/blob/develop/core/cipher/src/main/java/com/twofasapp/cipher/backup/internal/BackupSaltGeneratorRandom.kt)、
  [`internal/CipherAes.kt`](https://github.com/twofas/2fas-android/blob/develop/core/cipher/src/main/java/com/twofasapp/cipher/internal/CipherAes.kt)
- JSON 配置（ignoreUnknownKeys/coerceInputValues）：[`app/src/main/java/com/twofasapp/di/AppModule.kt`](https://github.com/twofas/2fas-android/blob/develop/app/src/main/java/com/twofasapp/di/AppModule.kt)
- 导出文件名：[`feature/backup/src/main/java/com/twofasapp/feature/backup/ui/export/BackupExportScreen.kt`](https://github.com/twofas/2fas-android/blob/develop/feature/backup/src/main/java/com/twofasapp/feature/backup/ui/export/BackupExportScreen.kt)
- 域枚举（算法/类型/默认值）：[`core/common/src/main/java/com/twofasapp/common/domain/Service.kt`](https://github.com/twofas/2fas-android/blob/develop/core/common/src/main/java/com/twofasapp/common/domain/Service.kt)
- Base64 实现：[`core/common/src/main/java/com/twofasapp/common/ktx/Base64.kt`](https://github.com/twofas/2fas-android/blob/develop/core/common/src/main/java/com/twofasapp/common/ktx/Base64.kt)

### 2FAS iOS（`twofas/2fas-ios` @ `c3cd3d57`）

- v3/v4 模型：[`TwoFAS/Data/MainRepository/DataTypes/ExchangeData2.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/Data/MainRepository/DataTypes/ExchangeData2.swift)
- v1 模型：[`.../ExchangeData.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/Data/MainRepository/DataTypes/ExchangeData.swift)
- 版本常量/文件名：[`.../ExchangeConsts.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/Data/MainRepository/DataTypes/ExchangeConsts.swift)
- 格式解析/加密判定：[`.../ExchangeDataFormat.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/Data/MainRepository/DataTypes/ExchangeDataFormat.swift)
- 加密：[`TwoFAS/Protection/ExchangeFileEncryption.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/Protection/ExchangeFileEncryption.swift)
- reference 常量：[`TwoFAS/opensource/Keys.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/opensource/Keys.swift)
- 导出：[`TwoFAS/Data/MainRepository/MainRepositoryImpl+Export.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/Data/MainRepository/MainRepositoryImpl+Export.swift)
- 导入：[`TwoFAS/Data/Interactors/ImportFromFileInteractor.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/Data/Interactors/ImportFromFileInteractor.swift)
- 2FAS 侧 Bitwarden 导入模型：[`.../DataTypes/BitwardenData.swift`](https://github.com/twofas/2fas-ios/blob/main/TwoFAS/Data/MainRepository/DataTypes/BitwardenData.swift)

### Bitwarden（`authenticator-android` @ `1fa13228`、`authenticator-ios` @ `9fbbceb1`，均已归档）

- JSON 导出模型：[`authenticator/src/main/kotlin/com/bitwarden/authenticator/data/authenticator/manager/model/ExportJsonData.kt`](https://github.com/bitwarden/authenticator-android/blob/main/authenticator/src/main/kotlin/com/bitwarden/authenticator/data/authenticator/manager/model/ExportJsonData.kt)
- 导出/CSV 实现（6 列表头缺陷）：[`.../data/authenticator/repository/AuthenticatorRepositoryImpl.kt`](https://github.com/bitwarden/authenticator-android/blob/main/authenticator/src/main/kotlin/com/bitwarden/authenticator/data/authenticator/repository/AuthenticatorRepositoryImpl.kt)
- otpauth URI 生成：[`.../datasource/disk/entity/AuthenticatorItemEntity.kt`](https://github.com/bitwarden/authenticator-android/blob/main/authenticator/src/main/kotlin/com/bitwarden/authenticator/data/authenticator/datasource/disk/entity/AuthenticatorItemEntity.kt)
- 官方导入器（字段缺省语义）：[`.../data/platform/manager/imports/parsers/BitwardenExportParser.kt`](https://github.com/bitwarden/authenticator-android/blob/main/authenticator/src/main/kotlin/com/bitwarden/authenticator/data/platform/manager/imports/parsers/BitwardenExportParser.kt)
- 2FAS 导入模型/解析：[`.../imports/model/TwoFasJsonExport.kt`](https://github.com/bitwarden/authenticator-android/blob/main/authenticator/src/main/kotlin/com/bitwarden/authenticator/data/platform/manager/imports/model/TwoFasJsonExport.kt)、
  [`.../imports/parsers/TwoFasExportParser.kt`](https://github.com/bitwarden/authenticator-android/blob/main/authenticator/src/main/kotlin/com/bitwarden/authenticator/data/platform/manager/imports/parsers/TwoFasExportParser.kt)
- iOS 模型/导出：[`AuthenticatorShared/Core/Vault/Models/Data/CipherLike.swift`](https://github.com/bitwarden/authenticator-ios/blob/main/AuthenticatorShared/Core/Vault/Models/Data/CipherLike.swift)、
  [`AuthenticatorShared/Core/Vault/Services/ExportItemsService.swift`](https://github.com/bitwarden/authenticator-ios/blob/main/AuthenticatorShared/Core/Vault/Services/ExportItemsService.swift)
- 官方帮助：[Import & Export Authenticator Data](https://bitwarden.com/help/authenticator-import-export/)（`.md` 原文：`https://bitwarden.com/help/authenticator-import-export.md`）、[Bitwarden Authenticator](https://bitwarden.com/help/bitwarden-authenticator/)

### 2FAS 官方帮助

- [Is 2FAS backup safe?](https://2fas.com/support/2fas-auth-security-privacy/is-2fas-backup-safe/)（备份可用密码加密）
- [Which imports are supported in the 2FAS app?](https://2fas.com/support/2fas-auth-mobile-app/which-imports-are-supported-in-the-2fas-app/)

### HarmonyOS SDK

- `@ohos.security.cryptoFramework.d.ts`：`createKdf`/`PBKDF2Spec`（Kdf）、`createSymKeyGenerator`、`createCipher`、
  `GcmParamsSpec`（含「加密时 doFinal 返回末尾 16 字节为 authTag」的官方说明）。
  本地路径：`/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/@ohos.security.cryptoFramework.d.ts`
- `@ohos.util.d.ts`：`Base64Helper.decodeSync`。
- 工程内同类设备侧封装参照（**只读，不要修改**）：`app/entry/src/main/ets/lib/migrationCrypto.ets`。

## 附录 C：本次研究产物

```text
research/migration-formats/2fas-bitwarden/
├── 2fas-bitwarden.md            # 本文档
├── generate-fixtures.mjs        # 确定性生成加密夹具
├── verify-formats.mjs           # 23 项断言验证脚本
├── verify-report.json           # 最近一次验证结果
├── verify/crosscheck.py         # Python cryptography 独立解密
├── verify/CrossCheck.java       # Java JCA 独立解密
└── fixtures/
    ├── 2fas/                    # 9 个 .2fas 夹具（v1/v3/v4、schema2/5、负例、加密）
    └── bitwarden/               # 5 个 JSON/CSV 夹具
research/migration-formats/fixtures/   # 精简副本（每格式一份）+ README.md
```
