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
BASE = ROOT / "app/entry/src/main/resources/base/element/color.json"
DARK = ROOT / "app/entry/src/main/resources/dark/element/color.json"
ETS_ROOT = ROOT / "app/entry/src/main/ets"


def names(path: Path) -> set:
    data = json.loads(path.read_text())
    return {item["name"] for item in data["color"]}


def main() -> int:
    base_names = names(BASE)
    dark_names = names(DARK)
    used = set()
    for file in ETS_ROOT.rglob("*.ets"):
        for match in re.finditer(r"app\.color\.([A-Za-z0-9_]+)", file.read_text()):
            used.add(match.group(1))

    missing_base = sorted(used - base_names)
    missing_dark = sorted(used - dark_names)
    print("引用的主题色:", len(used), "个")
    print("base 缺失:", missing_base or "无")
    print("dark 缺失:", missing_dark or "无")
    if missing_base or missing_dark:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
