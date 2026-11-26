#!/usr/bin/env python3
"""AuthyH 上线/真机前静态检查。

检查项：
  1. 不允许出现网络相关权限（V1 零联网定位）
  2. 必需权限/隐私相关声明是否齐全
  3. 系统备份开关、页面注册、表单卡片、bundle 信息
  4. 主题色 base/dark 是否齐全（复用 check_theme 逻辑）
  5. 页面是否残留硬编码颜色（白名单外）
用法：python3 tools/check_project.py
退出码非 0 表示存在 ERROR。
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "app"
ENTRY = APP / "entry/src/main"

errors = []
warnings = []


def check(condition: bool, message: str, level: str = "error") -> None:
    if not condition:
        (errors if level == "error" else warnings).append(message)


def main() -> int:
    module_json5 = (ENTRY / "module.json5").read_text()

    # 1. 零联网
    for perm in ["ohos.permission.INTERNET", "ohos.permission.GET_NETWORK_INFO",
                 "ohos.permission.SET_NETWORK_INFO"]:
        check(perm not in module_json5, f"发现网络权限：{perm}")

    # 2. 必需权限
    for perm in ["ohos.permission.PRIVACY_WINDOW", "ohos.permission.ACCESS_BIOMETRIC",
                 "ohos.permission.CAMERA"]:
        check(perm in module_json5, f"缺少权限声明：{perm}", "warn")

    # 3. 系统备份开关（TOTP 种子不应依赖系统备份/克隆）
    backup_cfg = ENTRY / "resources/base/profile/backup_config.json"
    check('"allowToBackupRestore": false' in backup_cfg.read_text(),
          "backup_config.json 的 allowToBackupRestore 应为 false", "warn")

    # 4. 页面注册
    pages = json.loads((ENTRY / "resources/base/profile/main_pages.json").read_text())["src"]
    for page in pages:
        page_file = ENTRY / "ets" / (page + ".ets")
        check(page_file.exists(), f"页面文件缺失：{page}")
    check(len(pages) == len(set(pages)), "main_pages.json 存在重复页面")

    # 5. 服务卡片
    form_cfg = json.loads((ENTRY / "resources/base/profile/form_config.json").read_text())
    for form in form_cfg["forms"]:
        src = form["src"]
        if src.startswith("./"):
            src = src[2:]
        else:
            src = src.replace("ets/", "ets/", 1)
        form_file = ENTRY / src
        check(form_file.exists(), f"卡片文件缺失：{form['src']}")
    check('"type": "form"' in module_json5, "module.json5 未注册 form 类型 ExtensionAbility")
    check('ohos.extension.form' in module_json5, "module.json5 缺少 ohos.extension.form 元数据")
    check('"resource": "$profile:form_config"' in module_json5, "module.json5 未引用 form_config")

    # 6. bundle 信息
    app_json = (APP / "AppScope/app.json5").read_text()
    check('"bundleName": "com.linksc.authyh"' in app_json, "bundleName 不是 com.linksc.authyh")
    check('"label": "$string:app_name"' in app_json, "AppScope 缺少 label 引用")

    # 7. 核心文件存在
    for rel in ["lib/totp.ts", "lib/storage.ets", "lib/backup.ets", "lib/applock.ets",
                "lib/reorder.ets", "pages/Index.ets", "pages/Migration.ets"]:
        check((ENTRY / "ets" / rel).exists(), f"核心文件缺失：{rel}")

    # 8. 主题色一致性
    base_colors = json.loads((ENTRY / "resources/base/element/color.json").read_text())
    dark_colors = json.loads((ENTRY / "resources/dark/element/color.json").read_text())
    base_names = {c["name"] for c in base_colors["color"]}
    dark_names = {c["name"] for c in dark_colors["color"]}
    used = set()
    for file in (ENTRY / "ets").rglob("*.ets"):
        for match in re.finditer(r"app\.color\.([A-Za-z0-9_]+)", file.read_text()):
            used.add(match.group(1))
    check(not (used - base_names), f"base 缺少主题色：{sorted(used - base_names)}")
    check(not (used - dark_names), f"dark 缺少主题色：{sorted(used - dark_names)}")

    # 9. 页面硬编码颜色白名单
    allowed = {"#66000000", "#99000000"}
    for file in (ENTRY / "ets/pages").glob("*.ets"):
        for match in re.finditer(r"'(#[0-9A-Fa-f]{6,8})'", file.read_text()):
            color = match.group(1).upper()
            if color not in {c.upper() for c in allowed}:
                warnings.append(f"{file.name} 残留硬编码颜色 {color}（确认是否应改用主题色）")

    # 10. 倒计时环更新机制（回归）：ForEach 稳定 key + @Observed/@ObjectLink 原位观测
    index_src = (ENTRY / "ets/pages/Index.ets").read_text()
    check("item.id + '_' + item.code" not in index_src,
          "ForEach 键含 code：键不变时倒计时环不刷新，必须用稳定的 item.id")
    check(re.search(r"@Observed\s+class AccountItem", index_src) is not None,
          "AccountItem 未用 @Observed 装饰，原位更新不会触发卡片重渲染")
    check("@ObjectLink item: AccountItem" in index_src,
          "缺少用 @ObjectLink 接收 AccountItem 的卡片子组件")

    print("== AuthyH 静态检查 ==")
    for item in errors:
        print("ERROR  ", item)
    for item in warnings:
        print("WARN   ", item)
    print(f"\n结果：{len(errors)} 个 ERROR，{len(warnings)} 个 WARN")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
