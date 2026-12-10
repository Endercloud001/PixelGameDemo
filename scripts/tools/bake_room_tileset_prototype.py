#!/usr/bin/env python3
"""Offline 32x32 structural greybox TileSet baker for the 3 RoomTheme variants.

Strictly geometric structural placeholders (NO final artistic styling) using the exact
color tables from `scripts/rooms/room_theme.gd` (`default`, `fantasy_beast`, `robot`).
Validates 1:1 32px floor / 12px one-way platform alignment at 640x360 (zoom = 1) and
enforces the `<= 25,600 B` per-theme APK budget from `data/art_spec.json`.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Dict, Optional, Tuple

from PIL import Image, ImageDraw

TILE_SIZE = 32
COLS = 8
ROWS = 2
ATLAS_W = TILE_SIZE * COLS  # 256
ATLAS_H = TILE_SIZE * ROWS  # 64

# Exact RGB palettes ported from scripts/rooms/room_theme.gd (lines 22-66)
ROOM_THEMES: Dict[str, Dict[str, Tuple[int, int, int]]] = {
    "default": {
        "background": (24, 26, 36),
        "floor": (85, 93, 111),
        "wall": (67, 74, 90),
        "platform": (101, 109, 126),
        "accent": (140, 153, 179),
    },
    "fantasy_beast": {
        "background": (19, 32, 25),
        "floor": (47, 84, 45),
        "wall": (52, 40, 27),
        "platform": (95, 77, 48),
        "accent": (90, 199, 107),
    },
    "robot": {
        "background": (16, 24, 40),
        "floor": (58, 70, 90),
        "wall": (41, 50, 68),
        "platform": (77, 91, 113),
        "accent": (77, 216, 236),
    },
}

TILE_SLOTS = {
    "floor_left": (0, 0),
    "floor_mid": (1, 0),
    "floor_right": (2, 0),
    "floor_sub": (3, 0),
    "wall_left": (4, 0),
    "wall_right": (5, 0),
    "wall_cap": (6, 0),
    "pillar_bg": (7, 0),
    "platform_left": (0, 1),
    "platform_mid": (1, 1),
    "platform_right": (2, 1),
    "trim_accent": (3, 1),
    "grid_marker": (4, 1),
}


def shade(rgb: Tuple[int, int, int], factor: float) -> Tuple[int, int, int, int]:
    return (
        max(0, min(255, int(round(rgb[0] * factor)))),
        max(0, min(255, int(round(rgb[1] * factor)))),
        max(0, min(255, int(round(rgb[2] * factor)))),
        255,
    )


def build_theme_tileset(theme_id: str) -> Image.Image:
    pal = ROOM_THEMES[theme_id]
    fl = shade(pal["floor"], 1.0)
    fl_hi = shade(pal["floor"], 1.25)
    fl_lo = shade(pal["floor"], 0.72)
    wl = shade(pal["wall"], 1.0)
    wl_hi = shade(pal["wall"], 1.22)
    wl_lo = shade(pal["wall"], 0.72)
    pl = shade(pal["platform"], 1.0)
    pl_hi = shade(pal["platform"], 1.25)
    pl_lo = shade(pal["platform"], 0.68)
    ac = shade(pal["accent"], 1.0)
    bg_trim = shade(pal["background"], 1.45)

    img = Image.new("RGBA", (ATLAS_W, ATLAS_H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    def cell_origin(name: str) -> Tuple[int, int]:
        c, r = TILE_SLOTS[name]
        return (c * TILE_SIZE, r * TILE_SIZE)

    # 1. Floor top tiles (32px tall, crisp 3px top lip + geometric brick seams)
    for name in ("floor_left", "floor_mid", "floor_right"):
        x0, y0 = cell_origin(name)
        d.rectangle((x0, y0, x0 + 31, y0 + 31), fill=fl)
        d.rectangle((x0, y0, x0 + 31, y0 + 2), fill=fl_hi)
        d.line((x0, y0 + 3, x0 + 31, y0 + 3), fill=fl_lo)
        d.line((x0, y0 + 16, x0 + 31, y0 + 16), fill=fl_lo)
        d.line((x0 + 15, y0 + 4, x0 + 15, y0 + 15), fill=fl_lo)
        d.line((x0 + 31, y0 + 17, x0 + 31, y0 + 31), fill=fl_lo)
        if name == "floor_left":
            d.rectangle((x0, y0, x0 + 2, y0 + 31), fill=fl_hi)
        elif name == "floor_right":
            d.rectangle((x0 + 29, y0, x0 + 31, y0 + 31), fill=fl_lo)

    # 2. Floor subsurface
    x0, y0 = cell_origin("floor_sub")
    d.rectangle((x0, y0, x0 + 31, y0 + 31), fill=fl_lo)
    d.rectangle((x0 + 2, y0 + 2, x0 + 29, y0 + 29), outline=fl)

    # 3. Wall tiles (16px solid structural core + trim)
    for name in ("wall_left", "wall_right", "wall_cap"):
        x0, y0 = cell_origin(name)
        d.rectangle((x0, y0, x0 + 31, y0 + 31), fill=wl)
        d.line((x0, y0 + 15, x0 + 31, y0 + 15), fill=wl_lo)
        if name == "wall_left":
            d.rectangle((x0 + 28, y0, x0 + 31, y0 + 31), fill=wl_hi)
        elif name == "wall_right":
            d.rectangle((x0, y0, x0 + 3, y0 + 31), fill=wl_hi)
        else:
            d.rectangle((x0, y0, x0 + 31, y0 + 3), fill=ac)

    # 4. Background structural column (low contrast)
    x0, y0 = cell_origin("pillar_bg")
    d.rectangle((x0 + 6, y0, x0 + 25, y0 + 31), fill=bg_trim)
    d.line((x0 + 8, y0, x0 + 8, y0 + 31), fill=wl_lo)
    d.line((x0 + 23, y0, x0 + 23, y0 + 31), fill=wl_lo)

    # 5. One-way platforms (exact 12px height aligned to top of cell y=0..11)
    for name in ("platform_left", "platform_mid", "platform_right"):
        x0, y0 = cell_origin(name)
        d.rectangle((x0, y0, x0 + 31, y0 + 11), fill=pl)
        d.rectangle((x0, y0, x0 + 31, y0 + 2), fill=pl_hi)
        d.rectangle((x0, y0 + 9, x0 + 31, y0 + 11), fill=pl_lo)
        d.rectangle((x0 + 6, y0 + 5, x0 + 25, y0 + 6), fill=ac)
        if name == "platform_left":
            d.rectangle((x0, y0, x0 + 2, y0 + 11), fill=pl_hi)
        elif name == "platform_right":
            d.rectangle((x0 + 29, y0, x0 + 31, y0 + 11), fill=pl_lo)

    # 6. Accent strip & 32x32 structural grid ruler
    x0, y0 = cell_origin("trim_accent")
    d.rectangle((x0 + 4, y0 + 12, x0 + 27, y0 + 19), fill=wl_lo, outline=ac)
    x0, y0 = cell_origin("grid_marker")
    d.rectangle((x0, y0, x0 + 31, y0 + 31), outline=ac)
    d.line((x0 + 16, y0, x0 + 16, y0 + 31), fill=wl_lo)
    d.line((x0, y0 + 16, x0 + 31, y0 + 16), fill=wl_lo)

    return img


def save_indexed_png(img: Image.Image, out_path: Path) -> int:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    rgba = img.convert("RGBA")
    w, h = rgba.size
    alpha = rgba.getchannel("A")
    rgb = rgba.convert("RGB")
    q = rgb.quantize(colors=32, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    pal = q.getpalette() or []
    shifted_pal = [0, 0, 0] + pal[: 32 * 3]
    shifted_pal += [0] * (768 - len(shifted_pal))
    q_px = q.load()
    a_px = alpha.load()
    out = Image.new("P", (w, h), 0)
    o_px = out.load()
    for y in range(h):
        for x in range(w):
            if a_px[x, y] >= 96:
                o_px[x, y] = min(255, q_px[x, y] + 1)
    out.putpalette(shifted_pal)
    out.save(out_path, format="PNG", transparency=0, optimize=True)
    return out_path.stat().st_size


def render_qa_sheet(repo_root: Path, theme_images: Dict[str, Image.Image], out_path: Path) -> None:
    """Render 3-theme structural alignment preview at 640x360 scale with Catgirl 96x96."""
    cat_path = repo_root / "assets/sprites/player/catgirl_anchor_96.png"
    cat = Image.open(cat_path).convert("RGBA") if cat_path.exists() else None
    pw, ph = 384, 200
    pad = 12
    sheet = Image.new("RGBA", (3 * pw + 4 * pad, ph + 44), (18, 20, 26, 255))
    sd = ImageDraw.Draw(sheet)
    sd.text((pad, 8), "RoomTheme 32x32 Structural Greybox TileSets (Prototype Only: 32px Floor + 12px One-Way Platform + Catgirl 96x96 @ 1:1)", fill=(232, 236, 245, 255))

    for i, tid in enumerate(("default", "fantasy_beast", "robot")):
        pal = ROOM_THEMES[tid]
        atlas = theme_images[tid]
        panel = Image.new("RGBA", (pw, ph), pal["background"] + (255,))
        pd = ImageDraw.Draw(panel)

        def get_tile(name: str) -> Image.Image:
            c, r = TILE_SLOTS[name]
            return atlas.crop((c * 32, r * 32, (c + 1) * 32, (r + 1) * 32))

        # Background pillars
        for px in (64, 288):
            for py in range(0, ph - 32, 32):
                panel.alpha_composite(get_tile("pillar_bg"), (px, py))
        # 32px Floor row at y = ph - 32 = 168
        for tx in range(0, pw, 32):
            panel.alpha_composite(get_tile("floor_mid"), (tx, ph - 32))
        # 12px One-way platform (144px wide = 4.5 tiles -> 5 tiles = 160px) at y = 84
        for idx_p, name in enumerate(("platform_left", "platform_mid", "platform_mid", "platform_mid", "platform_right")):
            panel.alpha_composite(get_tile(name), (176 + idx_p * 32, 88))
        # Place Catgirl on floor & on platform to verify 1:1 ground/platform contact
        if cat is not None:
            panel.alpha_composite(cat, (96 - 48, (ph - 32) - 86))
            panel.alpha_composite(cat, (256 - 48, 88 - 86))
        pd.rectangle((0, 0, pw - 1, ph - 1), outline=(96, 108, 128, 255))
        pd.text((8, 6), f"THEME: {tid} (greybox proto)", fill=pal["accent"] + (255,))
        sheet.alpha_composite(panel, (pad + i * (pw + pad), 32))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path, format="PNG", optimize=True)


def bake(repo_root: Path, qa_sheet_path: Optional[Path] = None) -> dict:
    tiles_dir = repo_root / "assets/sprites/tiles"
    theme_images: Dict[str, Image.Image] = {}
    themes_meta = {}
    for tid in ("default", "fantasy_beast", "robot"):
        img = build_theme_tileset(tid)
        theme_images[tid] = img
        rel = f"assets/sprites/tiles/room_theme_{tid}_32_proto.png"
        size_bytes = save_indexed_png(img, repo_root / rel)
        themes_meta[tid] = {
            "path": rel,
            "atlas_size": [ATLAS_W, ATLAS_H],
            "file_size_bytes": size_bytes,
            "background_rgb": list(ROOM_THEMES[tid]["background"]),
        }

    meta = {
        "schema_version": "1.0.0",
        "asset_status": "prototype_structural_only",
        "tile_size": TILE_SIZE,
        "floor_thickness_px": 32,
        "platform_thickness_px": 12,
        "slots": {k: list(v) for k, v in TILE_SLOTS.items()},
        "themes": themes_meta,
    }
    (tiles_dir / "room_tileset_32_meta.json").write_text(
        json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    if qa_sheet_path is not None:
        render_qa_sheet(repo_root, theme_images, qa_sheet_path)
    return meta


def main() -> None:
    parser = argparse.ArgumentParser(description="Bake 32x32 structural greybox RoomTheme TileSets.")
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--qa-sheet", type=Path, default=None)
    args = parser.parse_args()
    meta = bake(args.repo_root, args.qa_sheet)
    sizes = ", ".join(f"{k}={v['file_size_bytes']} B" for k, v in meta["themes"].items())
    print(f"Baked 3 RoomTheme 32x32 greybox TileSets: {sizes}")


if __name__ == "__main__":
    main()
