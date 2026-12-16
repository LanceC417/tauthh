# Ente Auth 加密备份：参考实现与验证脚本

本目录是 AuthyH 迁移研究的产物，**不含真实用户数据**：所有 JSON/明文均由脚本用固定
密码与固定 salt/header 合成，或由 Rust 交叉验证器随机生成后删除。

- 上游格式权威实现：[ente-io/ente](https://github.com/ente-io/ente) 的 `rust/crates/auth/src/backup.rs` 与
  `rust/crates/core/src/crypto/{argon,blob,stream,types}.rs`
- 格式规格与 ArkTS 可行性见上一级 [../ente.md](../ente.md)
- 纯 TypeScript 参考实现 [ente-crypto.mjs](./ente-crypto.mjs)：仅 Argon2id 依赖 `@noble/hashes`，
  ChaCha20 / HChaCha20 / Poly1305 / secretstream / base64 全部手写，便于逐行移植到 ArkTS

## 文件

| 文件 | 说明 |
| --- | --- |
| `ente-crypto.mjs` | 格式参考实现：Argon2id 参数校验与派生、HChaCha20、ChaCha20、Poly1305、libsodium secretstream 单消息加/解密、base64、Ente JSON 加/解密 |
| `generate-sample.mjs` | 重新生成合成 fixture（固定 salt/header/明文，KDF 参数 8192 B / 1 次） |
| `verify.mjs` | 自检：解密 fixture 并逐字节比对；错密码、空密码、篡改密文、篡改 MAC、version=2、23 字节 nonce、memLimit=4096 必须失败。也可解密任意合成文件 |
| `test-vectors.mjs` | 打印文档中的确定性测试向量（Argon2id key、HChaCha20 子密钥、密文长度）并做随机 salt/header 的加解密回环 |
| `sample.encrypted.json` | 合成加密 fixture（663 字节） |
| `sample.plaintext.txt` | fixture 明文（3 行 otpauth:// URI，357 字节） |
| `rust-verifier/` | 独立 Rust 验证器，依赖与 Ente 完全相同的 `argon2 0.6.0`、`crypto_secretstream =0.2.0`、`base64 0.23.1` |

## 快速开始

需要 Node.js >= 20（实测 v26.14.0）与网络安装依赖：

```bash
cd research/migration-formats/ente/verify
npm install                 # 只装 @noble/hashes
npm test                    # 自检：ALL CHECKS PASSED
npm run vectors             # 测试向量 + 回环：ALL TEST VECTORS PASSED
npm run generate            # 重新生成 sample.encrypted.json / sample.plaintext.txt（内容确定性不变）
```

解密任意（合成）导出文件：

```bash
node verify.mjs path/to/ente-auth-codes-encrypted-YYYYMMDD-HHMMSS.json "export-password"
```

## Rust 交叉验证（可选，需要 cargo）

```bash
cd research/migration-formats/ente/verify/rust-verifier
cargo run -- decrypt ../sample.encrypted.json ente-export-demo-password
# => TAG=Final / FINAL=true / PLAINTEXT_B64=b3RwYXV0aDovL3RvdHAv...
```

用官方同款 crate 生成新文件（默认小参数 8192/1；可用环境变量覆盖）：

```bash
KDF_MEM_LIMIT=8192 KDF_OPS_LIMIT=1 \
  cargo run -- encrypt ../sample.plaintext.txt ente-export-demo-password /tmp/rust-generated.json
node ../verify.mjs /tmp/rust-generated.json ente-export-demo-password   # JS 端应能解密且明文一致
```

已实测的双向结论：

- Ente 官方 crate 能解密本目录 JS 生成的 fixture，输出 `TAG=Final`、明文逐字节一致；
- Rust 生成的导出文件能被本目录 JS 解密，明文逐字节一致；
- 错密码两侧均以认证失败拒绝。

## 合成 fixture 参数

| 项 | 值 |
| --- | --- |
| 密码 | `ente-export-demo-password` |
| salt（16 B，base64） | `ZW50ZS1zYW1wbGUtc2FsdA==` = ASCII `ente-sample-salt` |
| encryptionNonce / secretstream header（24 B，base64） | `ZW50ZS1zYW1wbGUtaGVhZC0wMDAwMDEh` = ASCII `ente-sample-head-000001!` |
| kdfParams | `{"memLimit":8192,"opsLimit":1}`（8192 字节 = Argon2 m_cost 8 KiB；Ente 下限） |
| 明文 | 3 行 otpauth://（TOTP SHA1 6/30、TOTP SHA256 8/60、HOTP SHA512 counter=42）+ 末尾换行，357 B |
| 密文 | 374 B = 357 + 17（1 tag 字节 + 16 Poly1305 MAC） |

确定性向量（`npm run vectors` 会断言）：

```text
Argon2id key   = 31db8e9882387e205bcdd4f0210603fee3f1e4f42c8ad2f9751083dd6e18e47f
HChaCha20 子密钥 = 84695916d19f43006d3fa8a3b82e955d82da4f1d140d52ec1d2c9a92c209d4d5
解密 tag       = 3 (TAG_FINAL)
```

真实 Ente 导出的 KDF 参数由导出端决定（手机端通常 1 GiB/4，CLI 从 256 MiB/16 起自适应），
fixture 故意用最小值以便快速验证；参数含义与校验规则见 [../ente.md](../ente.md)。

## 实现注意

- 参考实现的 Poly1305 用 `BigInt`；**ArkTS 移植应改为 26-bit limb 的 `Number` 运算**
  （乘积 < 2^53，无需 BigInt），Argon2id 移植请沿用 `@noble/hashes` 的 32-bit 实现（无 BigInt）。
- secretstream 的 MAC 填充长度是 libsodium 的 `mlen & 0xf`，不是 RFC 8439 的
  `(16 - mlen % 16) % 16`；这是 libsodium 的既定行为，必须原样复刻（代码中有注释与测试覆盖）。
- 解密要接受旧文件（2025-11 之前）缺少 `TAG_FINAL` 的情况，即 tag 为 `TAG_MESSAGE`(0) 也放行；
  新文件固定 `TAG_FINAL`(3)。MAC 覆盖 tag 字节，校验通过即可信。
- 明文按换行分隔，可能以换行结尾；空行/空白行应忽略。严格 UTF-8 解码，非法字节应报错。
- 本目录脚本只用于研究验证，不是 App 运行时依赖；App 代码请勿引用。

## 来源

- Ente 官方导出帮助页：<https://ente.com/help/auth/migration/export>
- 官方 Rust 实现（commit `17e342beb507eceebe08b7266dc4f7446da7854a`）：
  <https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/rust/crates/auth/src/backup.rs>
- Argon2 参数：<https://github.com/ente-io/ente/blob/17e342beb507eceebe08b7266dc4f7446da7854a/rust/crates/core/src/crypto/argon.rs>
- libsodium secretstream 实现：
  <https://github.com/jedisct1/libsodium/blob/master/src/libsodium/crypto_secretstream/xchacha20poly1305/secretstream_xchacha20poly1305.c>
