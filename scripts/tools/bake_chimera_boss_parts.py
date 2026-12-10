#!/usr/bin/env python3
"""Offline modular parts atlas baker for the 256x256-tier Chimera Boss prototype.

Generates:
  1. `assets/sprites/enemies/chimera_boss_parts.png` (384x256 indexed PNG, 1:1 texel density)
  2. `assets/sprites/enemies/chimera_boss_parts_meta.json` (atlas rects, pivots, integer keyframes, decoupled hitboxes)

Optionally renders a 640x360 scale + hitbox + 4-pose QA sheet via `--qa-sheet`.
"""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

from PIL import Image, ImageDraw

# Master Chimera Boss palette (1:1 crisp pixel art, matches enemy.gd:1088 violet + moss patch + gold trim)
OUTLINE = (24, 16, 34, 255)
BODY_DARK = (54, 28, 76, 255)
BODY_MID = (92, 46, 124, 255)
BODY_HI = (132, 74, 164, 255)
ARMOR_DARK = (44, 38, 62, 255)
ARMOR_MID = (76, 66, 102, 255)
ARMOR_HI = (118, 106, 148, 255)
GOLD_DARK = (168, 118, 36, 255)
GOLD_MID = (228, 178, 64, 255)
GOLD_HI = (255, 232, 138, 255)
MOSS_DARK = (32, 78, 46, 255)
MOSS_MID = (56, 136, 72, 255)
MOSS_HI = (108, 194, 104, 255)
BONE_DARK = (146, 132, 118, 255)
BONE_HI = (228, 214, 194, 255)
ENERGY_CORE = (255, 242, 218, 255)
ENERGY_MID = (246, 134, 212, 255)
ENERGY_EDGE = (164, 58, 196, 255)
REAR_DARK = (38, 20, 56, 255)
REAR_MID = (64, 36, 88, 255)

ATLAS_W = 384
ATLAS_H = 256

PART_RECTS: Dict[str, Tuple[int, int, int, int]] = {
    "torso": (0, 0, 128, 128),
    "rear_leg": (128, 0, 64, 96),
    "botanical_patch": (192, 0, 64, 64),
    "head_idle": (256, 0, 96, 80),
    "head_roar": (256, 80, 96, 80),
    "front_arm_idle": (0, 128, 80, 96),
    "front_arm_slam": (80, 128, 96, 96),
    "claw_smear": (176, 128, 96, 96),
    "tail": (272, 160, 96, 80),
}

# Decoupled hitboxes relative to Bottom-Center Pivot (0, 0) on the floor
HITBOXES = {
    "contact_box": [-54, -138, 106, 128],
    "hurtbox_body": [-66, -152, 128, 146],
    "hurtbox_head": [-86, -168, 68, 52],
    "attack_claw_box": [-168, -118, 96, 114],
}

# Integer-snapped part placements relative to Bottom-Center Pivot (0, 0) (facing LEFT)
# Each entry: (part_name, dx, dy) where (dx, dy) is top-left offset of the part rect
POSE_LAYOUTS: Dict[str, List[Tuple[str, int, int]]] = {
    "idle": [
        ("tail", 26, -118),
        ("rear_leg", 14, -96),
        ("torso", -64, -136),
        ("botanical_patch", 4, -150),
        ("head_idle", -94, -170),
        ("front_arm_idle", -82, -114),
    ],
    "windup": [
        ("tail", 34, -124),
        ("rear_leg", 18, -96),
        ("torso", -52, -142),
        ("botanical_patch", 16, -156),
        ("head_idle", -82, -176),
        ("front_arm_idle", -64, -134),
    ],
    "claw_slam": [
        ("tail", 20, -112),
        ("rear_leg", 12, -96),
        ("torso", -76, -128),
        ("botanical_patch", -6, -142),
        ("head_roar", -104, -158),
        ("front_arm_slam", -152, -102),
        ("claw_smear", -174, -116),
    ],
    "volley_roar": [
        ("tail", 30, -128),
        ("rear_leg", 14, -96),
        ("torso", -60, -144),
        ("botanical_patch", 8, -158),
        ("head_roar", -92, -178),
        ("front_arm_idle", -76, -124),
    ],
}


def add_pixel_outline(img: Image.Image, outline_col: Tuple[int, int, int, int] = OUTLINE) -> Image.Image:
    """Apply crisp 1px 4-neighbor pixel outline around opaque pixels."""
    w, h = img.size
    src = img.load()
    out = img.copy()
    dst = out.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3] > 0:
                continue
            for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] > 0:
                    dst[x, y] = outline_col
                    break
    return out


def draw_torso() -> Image.Image:
    im = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    # Main hunched beast torso mass
    d.ellipse((14, 10, 114, 96), fill=BODY_DARK)
    d.ellipse((20, 14, 108, 86), fill=BODY_MID)
    d.ellipse((26, 18, 88, 62), fill=BODY_HI)
    # Ribbed chest armor plates
    for ry in (30, 44, 58):
        d.rectangle((24, ry, 86, ry + 8), fill=ARMOR_MID)
        d.rectangle((26, ry, 82, ry + 3), fill=ARMOR_HI)
        d.rectangle((24, ry + 6, 86, ry + 8), fill=ARMOR_DARK)
    # Gold collar & chest core
    d.polygon([(22, 18), (60, 12), (76, 26), (26, 30)], fill=GOLD_DARK)
    d.polygon([(26, 19), (58, 15), (70, 24), (28, 27)], fill=GOLD_MID)
    d.ellipse((34, 34, 54, 54), fill=GOLD_DARK)
    d.ellipse((37, 37, 51, 51), fill=ENERGY_EDGE)
    d.ellipse((40, 40, 48, 48), fill=ENERGY_CORE)
    # Heavy planted front leg (supports bottom-center pivot)
    d.polygon([(30, 74), (66, 74), (72, 118), (24, 118)], fill=BODY_DARK)
    d.polygon([(34, 76), (60, 76), (64, 116), (30, 116)], fill=BODY_MID)
    # Armored knee guard + claws on floor
    d.rectangle((30, 86, 62, 98), fill=ARMOR_MID)
    d.rectangle((32, 86, 60, 90), fill=GOLD_MID)
    for cx in (22, 34, 46):
        d.polygon([(cx, 114), (cx + 8, 114), (cx - 2, 124), (cx + 6, 124)], fill=BONE_HI)
    return add_pixel_outline(im)


def draw_rear_leg() -> Image.Image:
    im = Image.new("RGBA", (64, 96), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.polygon([(12, 8), (50, 12), (56, 56), (42, 86), (14, 86), (24, 52)], fill=REAR_DARK)
    d.polygon([(16, 14), (44, 18), (48, 54), (36, 82), (20, 82), (28, 52)], fill=REAR_MID)
    d.rectangle((18, 44, 46, 54), fill=ARMOR_DARK)
    for cx in (12, 24, 36):
        d.polygon([(cx, 82), (cx + 8, 82), (cx - 2, 92), (cx + 6, 92)], fill=BONE_DARK)
    return add_pixel_outline(im)


def draw_botanical_patch() -> Image.Image:
    im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    # Signature stitched moss-green chimera shoulder graft
    d.ellipse((6, 14, 56, 56), fill=MOSS_DARK)
    d.ellipse((10, 16, 52, 50), fill=MOSS_MID)
    d.ellipse((14, 18, 42, 38), fill=MOSS_HI)
    # Spore bulbs & thorns
    d.polygon([(18, 16), (26, 4), (32, 16)], fill=MOSS_HI)
    d.polygon([(36, 18), (48, 8), (48, 22)], fill=MOSS_MID)
    d.ellipse((24, 24, 34, 34), fill=GOLD_MID)
    d.ellipse((26, 26, 31, 31), fill=GOLD_HI)
    # Stitches anchoring graft to torso
    for sx in (14, 24, 34, 44):
        d.line([(sx, 48), (sx + 2, 56)], fill=BONE_HI, width=2)
    return add_pixel_outline(im)


def draw_head(roar: bool) -> Image.Image:
    im = Image.new("RGBA", (96, 80), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    # Swept-back curved horns
    d.polygon([(46, 18), (78, 4), (88, 12), (62, 26)], fill=BONE_DARK)
    d.polygon([(50, 16), (76, 6), (82, 11), (60, 22)], fill=BONE_HI)
    d.polygon([(34, 20), (54, 6), (62, 12), (44, 24)], fill=BONE_HI)
    # Cranium & armored brow facing left
    d.polygon([(12, 24), (54, 16), (76, 34), (68, 56), (18, 50)], fill=BODY_DARK)
    d.polygon([(16, 26), (52, 20), (68, 34), (62, 50), (20, 46)], fill=BODY_MID)
    d.polygon([(16, 24), (48, 18), (58, 28), (22, 32)], fill=ARMOR_HI)
    # Glowing golden predator eye
    d.polygon([(22, 32), (38, 30), (36, 38), (24, 38)], fill=GOLD_DARK)
    d.rectangle((25, 32, 34, 36), fill=GOLD_HI)
    if not roar:
        # Closed fanged jaw
        d.polygon([(14, 46), (54, 46), (50, 62), (18, 58)], fill=ARMOR_DARK)
        for fx in (18, 28, 38):
            d.polygon([(fx, 46), (fx + 4, 46), (fx + 2, 54)], fill=BONE_HI)
    else:
        # Wide-open roaring jaw + glowing energy throat
        d.polygon([(16, 42), (56, 42), (52, 62), (18, 60)], fill=ENERGY_EDGE)
        d.ellipse((24, 44, 46, 58), fill=ENERGY_MID)
        d.ellipse((29, 47, 41, 55), fill=ENERGY_CORE)
        d.polygon([(14, 58), (56, 56), (52, 72), (18, 70)], fill=ARMOR_DARK)
        for fx in (18, 28, 38):
            d.polygon([(fx, 42), (fx + 4, 42), (fx + 2, 50)], fill=BONE_HI)
            d.polygon([(fx + 2, 60), (fx + 6, 60), (fx + 4, 53)], fill=BONE_HI)
    return add_pixel_outline(im)


def draw_front_arm(slam: bool) -> Image.Image:
    if not slam:
        im = Image.new("RGBA", (80, 96), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        # Shoulder pauldron
        d.ellipse((32, 6, 74, 44), fill=ARMOR_MID)
        d.ellipse((36, 10, 68, 34), fill=ARMOR_HI)
        d.arc((34, 8, 72, 42), 180, 360, fill=GOLD_MID, width=3)
        # Massive hanging forearm
        d.polygon([(34, 36), (64, 38), (54, 72), (20, 68)], fill=BODY_DARK)
        d.polygon([(36, 38), (58, 40), (48, 68), (26, 66)], fill=BODY_MID)
        d.rectangle((22, 56, 54, 66), fill=GOLD_DARK)
        d.rectangle((24, 58, 50, 62), fill=GOLD_MID)
        # Triple claws
        for cx, cy in [(14, 68), (26, 70), (38, 68)]:
            d.polygon([(cx, cy), (cx + 10, cy), (cx - 6, cy + 22), (cx + 4, cy + 20)], fill=BONE_HI)
        return add_pixel_outline(im)
    else:
        im = Image.new("RGBA", (96, 96), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        # Extended forward-down slamming arm (pre-baked pose, zero runtime rotation!)
        d.ellipse((54, 8, 92, 44), fill=ARMOR_MID)
        d.ellipse((58, 12, 86, 36), fill=ARMOR_HI)
        d.polygon([(58, 26), (78, 40), (42, 76), (22, 62)], fill=BODY_DARK)
        d.polygon([(58, 30), (72, 40), (40, 72), (26, 62)], fill=BODY_MID)
        d.polygon([(26, 58), (44, 70), (38, 78), (20, 66)], fill=GOLD_MID)
        for cx, cy in [(18, 62), (26, 68), (34, 74)]:
            d.polygon([(cx, cy), (cx + 8, cy + 6), (cx - 14, cy + 18), (cx - 4, cy + 20)], fill=BONE_HI)
        return add_pixel_outline(im)


def draw_claw_smear() -> Image.Image:
    im = Image.new("RGBA", (96, 96), (0, 0, 0, 0))
    px = im.load()
    cx, cy = 78.0, 56.0
    for y in range(96):
        for x in range(96):
            d = math.hypot(x - cx, y - cy)
            ang = math.degrees(math.atan2(y - cy, x - cx))
            # Left-sweeping triple claw arc (angles 125..235 deg)
            if 128 <= ang <= 232 or -232 <= ang <= -128:
                norm_ang = ang if ang >= 0 else ang + 360
                if 130 <= norm_ang <= 235:
                    for r_in, r_out in ((46, 54), (58, 66), (69, 76)):
                        if r_in <= d <= r_out:
                            if d >= r_out - 2 and norm_ang <= 195:
                                px[x, y] = ENERGY_CORE
                            elif d >= r_in + 3:
                                px[x, y] = GOLD_MID
                            else:
                                px[x, y] = ENERGY_EDGE
    return im


def draw_tail() -> Image.Image:
    im = Image.new("RGBA", (96, 80), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    pts = [(6, 64), (28, 66), (52, 56), (70, 38), (78, 16)]
    for i in range(len(pts) - 1):
        d.line([pts[i], pts[i + 1]], fill=BODY_DARK, width=14 - i * 2)
        d.line([pts[i], pts[i + 1]], fill=BODY_MID, width=8 - i)
    # Barbed vine stinger tip
    d.polygon([(66, 20), (88, 6), (86, 28), (72, 26)], fill=MOSS_HI)
    d.polygon([(74, 16), (90, 4), (86, 18)], fill=GOLD_HI)
    return add_pixel_outline(im)


def save_indexed_png(img: Image.Image, out_path: Path) -> int:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    rgba = img.convert("RGBA")
    w, h = rgba.size
    alpha = rgba.getchannel("A")
    rgb = rgba.convert("RGB")
    q = rgb.quantize(colors=64, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    pal = q.getpalette() or []
    shifted_pal = [0, 0, 0] + pal[: 64 * 3]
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


def assemble_pose(atlas: Image.Image, pose_name: str, canvas_size: Tuple[int, int], pivot: Tuple[int, int]) -> Image.Image:
    canvas = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    for part_name, dx, dy in POSE_LAYOUTS[pose_name]:
        rx, ry, rw, rh = PART_RECTS[part_name]
        crop = atlas.crop((rx, ry, rx + rw, ry + rh))
        canvas.alpha_composite(crop, (pivot[0] + dx, pivot[1] + dy))
    return canvas


def render_qa_sheet(repo_root: Path, atlas: Image.Image, out_path: Path) -> None:
    """Render 1:1 640x360 viewport scale comparison + 4 modular boss poses."""
    # Top panel: 640x360 logical viewport scaled 2x -> 1280x720
    vp = Image.new("RGBA", (640, 360), (22, 24, 34, 255))
    d = ImageDraw.Draw(vp)
    # 40px HUD band
    d.rectangle((0, 0, 640, 40), fill=(16, 18, 26, 255))
    d.line((0, 40, 640, 40), fill=(86, 130, 178, 255))
    d.text((10, 14), "HUD BAND (40px)  |  640x360 Logical Viewport @ zoom=(1,1)  |  Usable Clearance: 288px", fill=(184, 206, 232, 255))
    # 32px Floor
    floor_y = 328
    d.rectangle((0, floor_y, 640, 360), fill=(52, 58, 72, 255))
    d.line((0, floor_y, 640, floor_y), fill=(116, 128, 152, 255))
    # Place Catgirl 96x96 (bottom-center pivot at (150, 328))
    cat_path = repo_root / "assets/sprites/player/catgirl_anchor_96.png"
    if cat_path.exists():
        cat = Image.open(cat_path).convert("RGBA")
        vp.alpha_composite(cat, (150 - 48, floor_y - 86))
    # Place Chimera Boss (bottom-center pivot at (440, 328))
    boss_pivot = (440, floor_y)
    boss_img = assemble_pose(atlas, "idle", (640, 360), boss_pivot)
    vp.alpha_composite(boss_img, (0, 0))

    # Draw decoupled hitboxes on boss
    bx, by = boss_pivot
    box_styles = [
        ("hurtbox_body", (72, 224, 122, 255)),
        ("hurtbox_head", (110, 240, 236, 255)),
        ("contact_box", (255, 168, 64, 255)),
        ("attack_claw_box", (244, 78, 92, 200)),
    ]
    for bname, col in box_styles:
        rx, ry, rw, rh = HITBOXES[bname]
        d.rectangle((bx + rx, by + ry, bx + rx + rw, by + ry + rh), outline=col, width=1)

    # Overhead double-jump clearance ruler above boss head
    d.line((440, 41, 440, floor_y - 170), fill=(120, 230, 170, 255))
    d.text((446, 68), "~118px overhead\n(double-jump OK)", fill=(154, 240, 188, 255))
    d.text((92, 226), "Catgirl 96x96\n(77px tall)", fill=(235, 224, 198, 255))
    d.text((14, 338), "Legend: Green=HurtboxBody  Cyan=HurtboxHead  Orange=ContactBox  Red=AttackClawBox(active only)", fill=(212, 220, 232, 255))

    # Bottom panel: 4 modular poses (each 280x240)
    pose_names = ["idle", "windup", "claw_slam", "volley_roar"]
    pw, ph = 300, 250
    total_w = 1280
    total_h = 720 + ph + 38
    sheet = Image.new("RGBA", (total_w, total_h), (20, 22, 28, 255))
    sheet.alpha_composite(vp.resize((1280, 720), Image.Resampling.NEAREST), (0, 0))
    sd = ImageDraw.Draw(sheet)
    sd.text((16, 728), "Chimera Boss Modular Rig: 4 Integer-Snapped Action Poses (384x256 Parts Atlas, Zero Runtime Large-Part Rotation)", fill=(242, 226, 174, 255))

    for i, pname in enumerate(pose_names):
        cell = Image.new("RGBA", (pw, ph), (32, 34, 44, 255))
        cd = ImageDraw.Draw(cell)
        cd.line((0, 226, pw, 226), fill=(94, 110, 132, 255))
        assembled = assemble_pose(atlas, pname, (pw, ph), (190, 226))
        cell.alpha_composite(assembled, (0, 0))
        cd.text((8, 6), f"POSE {i + 1}: {pname.upper()}", fill=(228, 232, 244, 255))
        x0 = 16 + i * (pw + 16)
        sheet.alpha_composite(cell, (x0, 750))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path, format="PNG", optimize=True)


def bake(repo_root: Path, qa_sheet_path: Optional[Path] = None) -> dict:
    atlas = Image.new("RGBA", (ATLAS_W, ATLAS_H), (0, 0, 0, 0))
    part_images = {
        "torso": draw_torso(),
        "rear_leg": draw_rear_leg(),
        "botanical_patch": draw_botanical_patch(),
        "head_idle": draw_head(roar=False),
        "head_roar": draw_head(roar=True),
        "front_arm_idle": draw_front_arm(slam=False),
        "front_arm_slam": draw_front_arm(slam=True),
        "claw_smear": draw_claw_smear(),
        "tail": draw_tail(),
    }
    for name, rect in PART_RECTS.items():
        atlas.paste(part_images[name], (rect[0], rect[1]))

    atlas_out = repo_root / "assets/sprites/enemies/chimera_boss_parts.png"
    meta_out = repo_root / "assets/sprites/enemies/chimera_boss_parts_meta.json"
    atlas_bytes = save_indexed_png(atlas, atlas_out)

    # Measure assembled idle visual bounding box
    idle_canvas = assemble_pose(atlas, "idle", (320, 260), (160, 240))
    bbox = idle_canvas.getbbox()
    vis_w = (bbox[2] - bbox[0]) if bbox else 0
    vis_h = (bbox[3] - bbox[1]) if bbox else 0

    meta = {
        "schema_version": "1.0.0",
        "enemy_id": "chimera_boss",
        "atlas_path": "assets/sprites/enemies/chimera_boss_parts.png",
        "atlas_size": [ATLAS_W, ATLAS_H],
        "file_size_bytes": atlas_bytes,
        "pivot_standard": "bottom_center",
        "assembled_idle_visual_size": [vis_w, vis_h],
        "parts": {k: list(v) for k, v in PART_RECTS.items()},
        "hitboxes": HITBOXES,
        "poses": {
            pname: [{"part": part, "offset": [dx, dy]} for part, dx, dy in items]
            for pname, items in POSE_LAYOUTS.items()
        },
    }
    meta_out.write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if qa_sheet_path is not None:
        render_qa_sheet(repo_root, atlas, qa_sheet_path)
    return meta


def main() -> None:
    parser = argparse.ArgumentParser(description="Bake Chimera Boss modular parts atlas and metadata.")
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--qa-sheet", type=Path, default=None)
    args = parser.parse_args()
    meta = bake(args.repo_root, args.qa_sheet)
    print(
        f"Baked chimera_boss: atlas={meta['file_size_bytes']} B, "
        f"assembled_idle={meta['assembled_idle_visual_size']}, parts={len(meta['parts'])}"
    )


if __name__ == "__main__":
    main()
