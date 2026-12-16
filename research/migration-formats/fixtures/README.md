# 迁移格式合成夹具（2FAS / Bitwarden Authenticator）

本目录是 `research/migration-formats/2fas-bitwarden/fixtures/` 的**精简副本**，每个格式一份，
方便其他 agent 直接引用。全部为**合成数据**，不含任何真实凭据；secret 均为 RFC 6238 / 常见公开示例值，
密码仅用于夹具解密自测。

| 文件 | 格式 | 说明 |
| --- | --- | --- |
| `2fas-synthetic-v4.2fas` | 2FAS 明文备份 schemaVersion=4 | Android 6.1.0 形状：4 条 service（TOTP×2、STEAM、HOTP），含 groups/badge/icon |
| `2fas-synthetic-encrypted-v4.2fas` | 2FAS 密码加密备份 schemaVersion=4 | PBKDF2-HMAC-SHA256(10000, 32B) + AES-256-GCM；密码 `2fas-fixture-pass-2026` |
| `bitwarden-authenticator-synthetic.json` | Bitwarden Authenticator 导出 JSON | `encrypted=false`；含 otpauth/steam/裸 Base32/无 TOTP 等边界条目 |
| `bitwarden-authenticator-synthetic.csv` | Bitwarden Authenticator 导出 CSV | 官方 11 列表头，`login_totp` 列含 otpauth URI |

完整夹具集（含 v1/v3、schema2/schema5、缺字段、未知算法、重复 secret、密码库导出、Android 6 列 CSV 缺陷等负例）见
[`../2fas-bitwarden/fixtures/`](../2fas-bitwarden/fixtures/)，格式规格与导入策略见
[`../2fas-bitwarden/2fas-bitwarden.md`](../2fas-bitwarden/2fas-bitwarden.md)。

## 复现

```bash
cd research/migration-formats/2fas-bitwarden
# 重新生成加密夹具（确定性，字节级可复现）
/Applications/DevEco-Studio.app/Contents/tools/node/bin/node generate-fixtures.mjs
# 解析/解密/负例/TOTP 向量验证（23 项断言）
/Applications/DevEco-Studio.app/Contents/tools/node/bin/node verify-formats.mjs
# 独立实现交叉验证（Python cryptography / Java JCA）
python3 verify/crosscheck.py
/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home/bin/javac -d verify/out verify/CrossCheck.java
/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home/bin/java -cp verify/out CrossCheck fixtures/2fas/encrypted-v4.2fas
```
