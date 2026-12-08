#!/usr/bin/env python3
"""AuthyH 上线/真机前静态检查。

检查项：
  1. 不允许出现网络相关权限（V1 零联网定位）
  2. 必需权限/隐私相关声明是否齐全
  3. 系统备份开关、页面注册、静态扫码快捷方式、bundle 信息
  4. 主题色 base/dark 是否齐全（复用 check_theme 逻辑）
  5. 页面是否残留硬编码颜色（白名单外）
用法：python3 tools/check_project.py
退出码非 0 表示存在 ERROR。
"""
import json
import re
import sys
from pathlib import Path

from check_theme import theme_gaps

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

    # 5. 桌面只保留长按快捷方式，不注册服务卡片。
    check(not (ENTRY / "resources/base/profile/form_config.json").exists(), "仍包含服务卡片配置")
    check(not (ENTRY / "ets/formability").exists(), "仍包含服务卡片实现")
    check("ohos.extension.form" not in module_json5, "仍注册服务卡片能力")
    check('"name": "ohos.ability.shortcuts"' in module_json5, "未注册静态快捷方式")
    check('"resource": "$profile:shortcuts_config"' in module_json5, "快捷方式 profile 未挂载")
    shortcuts_path = ENTRY / "resources/base/profile/shortcuts_config.json"
    check(shortcuts_path.exists(), "缺少静态扫码快捷方式配置")
    if shortcuts_path.exists():
        shortcuts = json.loads(shortcuts_path.read_text())["shortcuts"]
        expected = {
            "bundleName": "com.linksc.authyh", "moduleName": "entry",
            "abilityName": "EntryAbility", "parameters": {"authyh_entry": "scan"}
        }
        check(len(shortcuts) == 1 and shortcuts[0].get("wants") == [expected],
              "桌面快捷方式应仅包含真实的扫一扫入口")
        check(len(shortcuts) == 1 and shortcuts[0].get("label") == "$string:launcher_scan" and
              shortcuts[0].get("icon") == "$media:launcher_scan", "扫码入口资源不正确")

    # 6. bundle 信息
    app_json = (APP / "AppScope/app.json5").read_text()
    check('"bundleName": "com.linksc.authyh"' in app_json, "bundleName 不是 com.linksc.authyh")
    check('"label": "$string:app_name"' in app_json, "AppScope 缺少 label 引用")

    # Fallback shown on devices where bundle info is unavailable must match packaging metadata.
    settings_src = (ENTRY / "ets/pages/Settings.ets").read_text()
    version = re.search(r'"versionName"\s*:\s*"([^"]+)"', app_json)
    build = re.search(r'"versionCode"\s*:\s*(\d+)', app_json)
    check(version is not None and f"appVersion: string = 'v{version.group(1)}';" in settings_src,
          "关于页的备用版本号与 app.json5 不一致")
    check(build is not None and f"appBuild: number = {build.group(1)};" in settings_src,
          "诊断页的备用构建号与 app.json5 不一致")

    # 7. 核心文件存在
    for rel in ["lib/totp.ts", "lib/storage.ets", "lib/backup.ets", "lib/applock.ets",
                "lib/reorder.ets", "pages/Index.ets", "pages/Migration.ets"]:
        check((ENTRY / "ets" / rel).exists(), f"核心文件缺失：{rel}")

    # 8. 主题色一致性
    _, missing_base, missing_dark = theme_gaps(ENTRY / "resources", ENTRY / "ets")
    check(not missing_base, f"base 缺少主题色：{missing_base}")
    check(not missing_dark, f"dark 缺少主题色：{missing_dark}")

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
