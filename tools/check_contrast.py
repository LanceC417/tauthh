#!/usr/bin/env python3
"""TauthH 主题色对比度回归（WCAG 2.1 AA）。

只校验 resources 里真实存在的文本/图标与背景组合：
- 正常文本 >= 4.5:1；
- 大字号按钮文字同样按 4.5 处理（本应用按钮字号 16vp 且有常规字重，不冒险）；
- 纯图标（非文本）>= 3:1。

用法：
  python3 tools/check_contrast.py            # 全量打印失败项，退出码非 0 表示回归
被 tools/check_project.py 复用，保证上传/构建前自动回归。
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "app/entry/src/main/resources"

TEXT = 4.5
ICON = 3.0

# (前景 token, 背景 token, 最低比值, 说明)
LIGHT_RULES = [
    ("text_primary", "page_bg", TEXT, "正文标题"),
    ("text_primary", "card_bg", TEXT, "卡片标题"),
    ("text_primary", "input_bg", TEXT, "输入框文字"),
    ("text_primary", "chip_bg", TEXT, "胶囊文字"),
    ("text_primary", "info_bg", TEXT, "提示卡标题"),
    ("text_primary", "warning_bg", TEXT, "警告卡标题"),
    ("text_primary", "danger_bg", TEXT, "错误卡标题"),
    ("text_primary", "selection_bg", TEXT, "选中态文字"),
    ("text_primary", "view_segment_selected", TEXT, "分段选中文字"),
    ("text_body", "page_bg", TEXT, "正文"),
    ("text_body", "card_bg", TEXT, "卡片正文"),
    ("text_body", "input_bg", TEXT, "输入框正文"),
    ("text_body", "chip_bg", TEXT, "胶囊正文"),
    ("text_body", "info_bg", TEXT, "提示卡正文"),
    ("text_secondary", "page_bg", TEXT, "次级说明"),
    ("text_secondary", "card_bg", TEXT, "卡片次级说明"),
    ("text_secondary", "input_bg", TEXT, "输入框说明"),
    ("text_secondary", "chip_bg", TEXT, "胶囊说明"),
    ("text_tertiary", "page_bg", TEXT, "弱化说明"),
    ("text_tertiary", "card_bg", TEXT, "卡片弱化说明"),
    ("text_tertiary", "input_bg", TEXT, "输入框弱化说明"),
    ("text_tertiary", "chip_bg", TEXT, "胶囊弱化说明"),
    ("text_quaternary", "page_bg", TEXT, "占位/提示"),
    ("text_quaternary", "card_bg", TEXT, "卡片占位"),
    ("text_quaternary", "input_bg", TEXT, "输入占位符"),
    ("accent", "page_bg", TEXT, "链接/强调文字"),
    ("accent", "card_bg", TEXT, "卡片链接"),
    ("accent", "chip_bg", TEXT, "胶囊链接"),
    ("danger", "page_bg", TEXT, "破坏性文字"),
    ("danger", "card_bg", TEXT, "卡片破坏性文字"),
    ("danger", "danger_bg", TEXT, "错误提示文字"),
    ("success", "page_bg", TEXT, "成功状态文字"),
    ("success", "card_bg", TEXT, "卡片成功文字"),
    ("on_accent", "accent", TEXT, "强调底上的文字"),
    ("on_accent", "danger", TEXT, "危险底上的文字"),
    ("danger_text", "danger_bg", TEXT, "错误提示正文"),
    ("warning_text", "warning_bg", TEXT, "警告提示正文"),
    ("fab_icon", "fab_surface", ICON, "悬浮按钮图标"),
]

DARK_RULES = [
    ("text_primary", "page_bg", TEXT, "正文标题"),
    ("text_primary", "card_bg", TEXT, "卡片标题"),
    ("text_primary", "input_bg", TEXT, "输入框文字"),
    ("text_primary", "chip_bg", TEXT, "胶囊文字"),
    ("text_primary", "info_bg", TEXT, "提示卡标题"),
    ("text_primary", "warning_bg", TEXT, "警告卡标题"),
    ("text_primary", "danger_bg", TEXT, "错误卡标题"),
    ("text_primary", "selection_bg", TEXT, "选中态文字"),
    ("text_primary", "view_segment_selected", TEXT, "分段选中文字"),
    ("text_body", "page_bg", TEXT, "正文"),
    ("text_body", "card_bg", TEXT, "卡片正文"),
    ("text_body", "input_bg", TEXT, "输入框正文"),
    ("text_body", "chip_bg", TEXT, "胶囊正文"),
    ("text_body", "info_bg", TEXT, "提示卡正文"),
    ("text_secondary", "page_bg", TEXT, "次级说明"),
    ("text_secondary", "card_bg", TEXT, "卡片次级说明"),
    ("text_secondary", "input_bg", TEXT, "输入框说明"),
    ("text_secondary", "chip_bg", TEXT, "胶囊说明"),
    ("text_tertiary", "page_bg", TEXT, "弱化说明"),
    ("text_tertiary", "card_bg", TEXT, "卡片弱化说明"),
    ("text_tertiary", "input_bg", TEXT, "输入框弱化说明"),
    ("text_tertiary", "chip_bg", TEXT, "胶囊弱化说明"),
    ("text_quaternary", "page_bg", TEXT, "占位/提示"),
    ("text_quaternary", "card_bg", TEXT, "卡片占位"),
    ("text_quaternary", "input_bg", TEXT, "输入占位符"),
    ("accent", "page_bg", TEXT, "链接/强调文字"),
    ("accent", "card_bg", TEXT, "卡片链接"),
    ("accent", "input_bg", TEXT, "输入框链接"),
    ("accent", "chip_bg", TEXT, "胶囊链接"),
    ("danger", "page_bg", TEXT, "破坏性文字"),
    ("danger", "card_bg", TEXT, "卡片破坏性文字"),
    ("success", "page_bg", TEXT, "成功状态文字"),
    ("success", "card_bg", TEXT, "卡片成功文字"),
    ("on_accent", "accent", TEXT, "强调底上的文字"),
    ("on_accent", "danger", TEXT, "危险底上的文字"),
    ("danger_text", "danger_bg", TEXT, "错误提示正文"),
    ("warning_text", "warning_bg", TEXT, "警告提示正文"),
    ("fab_icon", "fab_surface", ICON, "悬浮按钮图标"),
]


def _channel(value: int) -> float:
    c = value / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def luminance(hex_color: str) -> float:
    raw = hex_color.strip().lstrip("#")
    if len(raw) == 8:  # ARGB -> RGB，透明度按不透明背景的近似处理
        raw = raw[2:]
    if len(raw) != 6:
        raise ValueError("非法颜色值：" + hex_color)
    r, g, b = int(raw[0:2], 16), int(raw[2:4], 16), int(raw[4:6], 16)
    return 0.2126 * _channel(r) + 0.7152 * _channel(g) + 0.0722 * _channel(b)


def contrast(fg: str, bg: str) -> float:
    a, b = luminance(fg), luminance(bg)
    high, low = max(a, b), min(a, b)
    return (high + 0.05) / (low + 0.05)


def load_palette(path: Path) -> dict:
    data = json.loads(path.read_text())
    return {entry["name"]: entry["value"] for entry in data["color"]}


def contrast_errors(resources: Path = RESOURCES) -> list:
    """返回所有低于门槛的组合说明；按主题与 token 排序，便于稳定输出。"""
    problems = []
    themes = [
        ("浅色", resources / "base/element/color.json", LIGHT_RULES),
        ("深色", resources / "dark/element/color.json", DARK_RULES),
    ]
    for label, path, rules in themes:
        palette = load_palette(path)
        for fg_token, bg_token, minimum, why in rules:
            fg = palette.get(fg_token)
            bg = palette.get(bg_token)
            if fg is None or bg is None:
                problems.append(f"{label}主题缺少 token：{fg_token if fg is None else bg_token}")
                continue
            ratio = contrast(fg, bg)
            if ratio + 1e-9 < minimum:
                problems.append(
                    f"{label}主题 {fg_token}({fg}) 在 {bg_token}({bg}) 上对比度 {ratio:.2f}:1"
                    f" < {minimum}:1（{why}）"
                )
    return problems


def main() -> int:
    problems = contrast_errors()
    checked = len(LIGHT_RULES) + len(DARK_RULES)
    if problems:
        print("== TauthH 主题对比度回归失败 ==")
        for item in problems:
            print("FAIL  ", item)
        print(f"\n结果：{len(problems)} 个组合低于门槛（共检查 {checked} 组）")
        return 1
    print(f"通过：{checked} 组主题色对比度均达到门槛（正常文本 >= {TEXT}:1，图标 >= {ICON}:1）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
