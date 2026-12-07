#!/usr/bin/env python3
"""保留常用汉字（GB2312 一级 3,755 字）并叠加界面实际用字裁剪缝合像素字体（Fusion Pixel Font, SIL OFL 1.1）。

完整字体每个字号约 8 MB，超出包体预算。本脚本默认保留 GB2312 一级常用汉字（3,755 字）、
可打印 ASCII、常用全角标点，并额外扫描界面脚本、场景与契约目录里出现的非 ASCII 字符，
输出到 assets/fonts/，避免后续新增常规中文文案时频繁出现缺字或重复裁剪。

用法（需要 fonttools）：
    python scripts/tools/subset_ui_font.py <fusion-pixel 解压目录>
解压目录里应有 10px/fusion-pixel-10px-proportional-zh_hans.ttf 与 8px/ 对应文件。
字体来源：https://github.com/TakWolf/fusion-pixel-font/releases
"""

import sys
from pathlib import Path

from fontTools import subset

ROOT = Path(__file__).resolve().parents[2]
SCAN = ["scripts/ui", "scripts/run", "scripts/build", "scripts/data", "scenes/ui", "scenes/run", "data/contracts", "data/economy"]
EXTRA = "—−：，。！？、…（）「」【】·＋－×÷％"  # 破折号、U+2212 负号及常用全角标点
SIZES = ["10px", "8px"]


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
    for folder in SCAN:
        for path in (ROOT / folder).rglob("*"):
            if path.suffix in {".gd", ".tscn", ".json"}:
                chars |= {c for c in path.read_text(encoding="utf-8") if ord(c) >= 0x2E80}
    return "".join(sorted(chars))


def main(source: Path) -> None:
    text = collect_chars()
    out_dir = ROOT / "assets" / "fonts"
    out_dir.mkdir(parents=True, exist_ok=True)
    for size in SIZES:
        src = source / size / f"fusion-pixel-{size}-proportional-zh_hans.ttf"
        dst = out_dir / f"fusion-pixel-{size}-ui.ttf"
        opts = subset.Options()
        opts.layout_features = ["*"]
        opts.name_IDs = ["*"]
        opts.notdef_outline = True
        opts.hinting = True
        font = subset.load_font(str(src), opts)
        sub = subset.Subsetter(opts)
        sub.populate(text=text)
        sub.subset(font)
        subset.save_font(font, str(dst), opts)
        print(f"{dst.name}: {dst.stat().st_size} bytes, {len(text)} chars")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]))
