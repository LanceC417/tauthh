#!/usr/bin/env python3
"""独立交叉验证：用 Python cryptography 解密 2FAS 加密夹具。

与 Node(OpenSSL) / Java(JCA) 三套独立实现互相印证：
  PBKDF2-HMAC-SHA256(password, salt, 10000, 32) + AES-256-GCM
  载荷布局 base64(ciphertext||tag):base64(salt):base64(iv)
不含真实凭据；密码为夹具专用测试密码。
"""
import base64
import json
import pathlib
import sys

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

HERE = pathlib.Path(__file__).resolve().parent.parent
FIXTURE = HERE / "fixtures" / "2fas" / "encrypted-v4.2fas"
PASSWORD = b"2fas-fixture-pass-2026"
REFERENCE = (
    "tRViSsLKzd86Hprh4ceC2OP7xazn4rrt4xhfEUbOjxLX8Rc3mkISXE0lWbmnWfggogbBJhtYgpK6fMl1D6mtsy92R3HkdGfwuXbzLebqVFJsR7IZ2w58t938iymwG4824igYy1wi6n2WDpO1Q1P69zwJGs2F5a1qP4MyIiDSD7NCV2OvidXQCBnDlGfmz0f1BQySRkkt4ryiJeCjD2o4QsveJ9uDBUn8ELyOrESv5R5DMDkD4iAF8TXU7KyoJujd"
)


def parse_data_encrypted(value: str):
    parts = value.split(":")
    if len(parts) != 3:
        raise ValueError(f"DataEncrypted 段数错误: {len(parts)}")
    data, salt, iv = (base64.b64decode(p) for p in parts)
    return data[:-16], data[-16:], salt, iv


def decrypt(value: str, password: bytes) -> bytes:
    ct, tag, salt, iv = parse_data_encrypted(value)
    kdf = PBKDF2HMAC(algorithm=hashes.SHA256(), length=32, salt=salt, iterations=10000)
    key = kdf.derive(password)
    return AESGCM(key).decrypt(iv, ct + tag, None)


def main() -> int:
    doc = json.loads(FIXTURE.read_text(encoding="utf-8"))
    ref = decrypt(doc["reference"], PASSWORD)
    assert ref.decode("utf-8") == REFERENCE, "reference 校验失败"
    services = json.loads(decrypt(doc["servicesEncrypted"], PASSWORD).decode("utf-8"))
    assert isinstance(services, list) and len(services) == 2, "services 明文不是 2 元素数组"
    assert services[0]["name"] == "GitHub" and services[1]["name"] == "Example Bank"
    ct, tag, salt, iv = parse_data_encrypted(doc["servicesEncrypted"])
    print("[python-cryptography] PASS")
    print(f"  salt={len(salt)}B iv={len(iv)}B tag={len(tag)}B ct={len(ct)}B")
    print(f"  reference={len(REFERENCE)}ch 校验通过；services={[s['name'] for s in services]}")
    # 负例：错误密码必须抛 InvalidTag
    try:
        decrypt(doc["servicesEncrypted"], b"wrong-password")
    except Exception as exc:  # noqa: BLE001
        print(f"  wrong-password -> {type(exc).__name__} (预期失败)")
        return 0
    print("  ERROR: 错误密码未失败", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
