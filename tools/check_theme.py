#!/usr/bin/env python3
"""检查页面中引用的 app.color.* 主题色是否都在 base / dark 资源中定义。

用法：
  python3 tools/check_theme.py
退出码非 0 表示有缺失（构建不会报错，但运行到该页面会崩溃/显示异常）。
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENTRY = ROOT / "app/entry/src/main"
RESOURCE = ENTRY / "resources"
ETS_ROOT = ENTRY / "ets"
COLOR_REFERENCE = re.compile(r"app\.color\.([A-Za-z0-9_]+)")


def names(path: Path) -> set:
    data = json.loads(path.read_text())
    return {item["name"] for item in data.get("color", [])}


def color_names(directory: Path) -> set:
    return {name for file in directory.glob("*.json") for name in names(file)}


def theme_gaps(resource: Path = RESOURCE, ets: Path = ETS_ROOT) -> tuple:
    base = resource / "base/element"
    dark = resource / "dark/element"
    base_names = color_names(base)
    dark_names = color_names(dark)

    # The SDK uses base when a qualified resource isn't overridden. Restrict
    # that policy to generated brand inks, whose shared dark contrast is audited
    # in brand_icons.test.mjs; app UI theming still requires explicit dark entries.
    generated_inks = base / "brand_inks.json"
    fallback = {n for n in names(generated_inks) if n.startswith("brand_ink_")} if generated_inks.is_file() else set()
    used = {m.group(1) for file in ets.rglob("*.ets") for m in COLOR_REFERENCE.finditer(file.read_text())}
    return used, sorted(used - base_names), sorted(used - dark_names - fallback)


def main() -> int:
    used, missing_base, missing_dark = theme_gaps()
    print("引用的主题色:", len(used), "个")
    print("base 缺失:", missing_base or "无")
    print("dark 缺失:", missing_dark or "无")
    if missing_base or missing_dark:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
