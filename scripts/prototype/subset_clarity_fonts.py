"""Generate the two UI clarity fonts from the pinned upstream TrueType files."""

import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "tools"))
from subset_ui_font import collect_chars


def make_font(source: Path, filename: str, family: str, pixel: bool) -> None:
    chars = set(map(ord, collect_chars()))
    font = TTFont(source)
    if not pixel:
        instantiateVariableFont(font, {"wght": 400}, inplace=True)

    options = subset.Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.notdef_outline = True
    sub = subset.Subsetter(options)
    sub.populate(unicodes=chars)
    sub.subset(font)
    missing = chars - font.getBestCmap().keys()
    if missing:
        raise ValueError(f"{filename}: missing {ascii(''.join(map(chr, sorted(missing))))}")

    # Preserve upstream attribution and version records and use distinct
    # internal names for the modified fonts.
    postscript_name = family.replace(" ", "")
    names = {
        1: family, 2: "Regular", 3: f"{postscript_name}-Regular",
        4: family, 6: f"{postscript_name}-Regular",
        16: family, 17: "Regular", 18: family, 20: postscript_name,
        21: family, 22: "Regular", 25: postscript_name,
    }
    for record in font["name"].names:
        if record.nameID in names:
            record.string = names[record.nameID].encode(record.getEncoding())
    output = ROOT / "assets" / "fonts" / "prototype" / filename
    font.save(output)
    print(f"{filename}: {source.stat().st_size} B -> {output.stat().st_size} B, {len(chars)} chars")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: subset_clarity_fonts.py CHILLBITMAP_16PX_TTF NOTO_SANS_SC_VARIABLE_TTF")
    make_font(Path(sys.argv[1]), "chill-pixel-16-ui.ttf", "Clarity Pixel", True)
    make_font(Path(sys.argv[2]), "compact-sans-ui.ttf", "Clarity Compact Sans", False)
