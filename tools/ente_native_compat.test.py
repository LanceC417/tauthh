#!/usr/bin/env python3
"""Cross-check the app's actual C crypto core against Ente-compatible fixtures.
All inputs below are synthetic. Builds into a temporary directory; no app install.
"""
import base64
import ctypes
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

repo = Path(__file__).resolve().parent.parent
native = repo / "app/entry/src/main/cpp"
fixtures = repo / "research/migration-formats/ente/verify"
dev = Path(os.environ.get("DEVECO_APP", "/Applications/DevEco-Studio.app"))
tool_dir = dev / "Contents/sdk/default/openharmony/native/build-tools/cmake/bin"
cmake = shutil.which("cmake") or str(tool_dir / "cmake")
ninja = shutil.which("ninja") or str(tool_dir / "ninja")

with tempfile.TemporaryDirectory(prefix="tauthh-ente-native-") as scratch:
    d = Path(scratch)
    (d / "CMakeLists.txt").write_text(f"""
cmake_minimum_required(VERSION 3.18)
project(tauthh_ente_test LANGUAGES C)
include("{native}/vendor/sodium.cmake")
add_library(tauthh_ente_test SHARED "{native}/ente_crypto_core.c")
target_link_libraries(tauthh_ente_test PRIVATE tauthh_sodium)
set_target_properties(tauthh_ente_test PROPERTIES SUFFIX ".so")
""", encoding="utf-8")
    args = [cmake, "-S", str(d), "-B", str(d / "build"), "-G", "Ninja",
            "-DCMAKE_MAKE_PROGRAM=" + ninja, "-DCMAKE_BUILD_TYPE=Release"]
    subprocess.run(args, check=True, stdout=subprocess.DEVNULL)
    subprocess.run([cmake, "--build", str(d / "build"), "--parallel", "8"],
                   check=True, stdout=subprocess.DEVNULL)
    bridge = ctypes.CDLL(str(d / "build/libtauthh_ente_test.so"))
    core = bridge.tauthh_ente_open
    pair = [ctypes.c_void_p, ctypes.c_size_t]
    core.argtypes = pair * 4 + [ctypes.c_size_t, ctypes.c_ulonglong] + pair
    core.restype = ctypes.c_int
    expected = (fixtures / "sample.plaintext.txt").read_bytes()

    def check_backup(path, password):
        doc = json.loads(path.read_text(encoding="utf-8"))
        params = doc["kdfParams"]
        salt = base64.b64decode(params["salt"], validate=True)
        hdr = base64.b64decode(doc["encryptionNonce"], validate=True)
        orig = base64.b64decode(doc["encryptedData"], validate=True)
        output = ctypes.create_string_buffer(len(orig) - 17)

        def decrypt(pw, sealed, mem=params["memLimit"], ops=params["opsLimit"]):
            return core(pw, len(pw), salt, len(salt), hdr, len(hdr), sealed, len(sealed),
                        mem, ops, output, len(output))

        assert decrypt(password, orig) == 0
        assert output.raw == expected
        assert decrypt(password, orig, 128 * 1024**2, 33) == 3
        if params["memLimit"] < 64 * 1024**2:
            assert decrypt(b"wrong-synthetic-password", orig) == 1
            assert not any(output.raw)
            tampered = bytes([orig[0] ^ 1]) + orig[1:]
            assert decrypt(password, tampered) == 1
            assert not any(output.raw)
        print(f"passed: {path.name} ({params['memLimit']} bytes, {params['opsLimit']} ops)")

    check_backup(fixtures / "sample.encrypted.json", b"ente-export-demo-password")
    upstream = repo / "tools/fixtures/migration/ente_upstream_v1.json"
    if upstream.exists():
        check_backup(upstream, b"authyh-ente-synthetic-v1")
