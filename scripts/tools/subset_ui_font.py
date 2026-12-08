#!/usr/bin/env python3
"""裁剪或验证寒蝉点阵体 ChillBitmap 16px v2.502（SIL OFL 1.1）。

保留 GB2312 一级常用汉字（3,755 字）、可打印 ASCII、常用标点及运行时字符串。

用法（需要 fonttools）：
    python scripts/tools/subset_ui_font.py <上游 ChillBitmap 16px TTF>
    python scripts/tools/subset_ui_font.py --check
"""

import argparse
import re
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "assets" / "fonts" / "chill-bitmap-16px-ui.ttf"
SCAN = {"scripts": {".gd"}, "scenes": {".tscn", ".tres"}, "data": {".json", ".tres"}}
EXTRA = "—−：，。！？、…（）「」【】·＋－×÷％"  # 破折号、U+2212 负号及常用全角标点
GD_TOKENS = re.compile(r'''#.*|(?P<quote>"""|\'\'\'|"|\')(?P<text>(?:\\[\s\S]|(?!(?P=quote))[\s\S])*?)(?P=quote)''')
UNICODE_ESCAPE = re.compile(r"\\(u[0-9a-fA-F]{4}|U[0-9a-fA-F]{6}|[\s\S])")


def collect_common_hanzi() -> set[str]:
    chars: set[str] = set()
    for hi in range(0xB0, 0xD8):
        for lo in range(0xA1, 0xFF):
            if hi == 0xD7 and lo >= 0xFA:
                continue
            try:
                chars.add(bytes([hi, lo]).decode("gb2312"))
            except UnicodeDecodeError:
                pass
    return chars


def collect_chars() -> str:
    chars = set(chr(c) for c in range(0x20, 0x7F)) | set(EXTRA) | collect_common_hanzi()
    for folder, extensions in SCAN.items():
        for path in (ROOT / folder).rglob("*"):
            if path.suffix not in extensions:
                continue
            text = path.read_text(encoding="utf-8-sig")
            if path.suffix == ".gd":
                text = "".join(
                    UNICODE_ESCAPE.sub(
                        lambda match: chr(int(match[1][1:], 16)) if len(match[1]) > 1 else match[1],
                        token["text"],
                    )
                    for token in GD_TOKENS.finditer(text)
                    if token["text"] is not None
                )
            elif path.suffix in {".tscn", ".tres"}:
                text = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith(";"))
            chars.update(c for c in text if ord(c) > 127)
    return "".join(sorted(chars))


def check_coverage(font: TTFont, text: str) -> None:
    missing = set(map(ord, text)) - font.getBestCmap().keys()
    if missing:
        raise ValueError("缺少字符 " + " ".join(f"{chr(code)} (U+{code:04X})" for code in sorted(missing)))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", nargs="?", type=Path, help="上游完整 TTF")
    parser.add_argument("--check", action="store_true", help="只校验已入库的子集")
    args = parser.parse_args()
    if args.check == (args.source is not None):
        parser.error("指定完整 TTF 或 --check")
    text = collect_chars()
    if args.source is not None:
        options = subset.Options()
        options.layout_features = ["*"]
        options.name_IDs = ["*"]
        options.notdef_outline = True
        font = subset.load_font(str(args.source), options)
        check_coverage(font, text)
        subsetter = subset.Subsetter(options)
        subsetter.populate(text=text)
        subsetter.subset(font)

        # 沿用原型子集的独立名称，保留上游版权、许可及版本字段。
        family = "Clarity Pixel"
        postscript = "ClarityPixel"
        names = {
            1: family, 2: "Regular", 3: f"{postscript}-Regular", 4: family,
            6: f"{postscript}-Regular", 16: family, 17: "Regular", 18: family,
            20: postscript, 21: family, 22: "Regular", 25: postscript,
        }
        for record in font["name"].names:
            if record.nameID in names:
                record.string = names[record.nameID].encode(record.getEncoding())
        subset.save_font(font, str(OUTPUT), options)

    with TTFont(OUTPUT) as font:
        check_coverage(font, text)
    print(f"{OUTPUT.name}: {OUTPUT.stat().st_size} bytes, {len(text)} required chars covered")


if __name__ == "__main__":
    main()
