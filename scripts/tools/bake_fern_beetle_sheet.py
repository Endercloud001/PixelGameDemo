#!/usr/bin/env python3
"""Deterministic offline baker for the L1 fern beetle 96x96 spritesheet.

Frames are drawn procedurally at 1x (no runtime scaling) with a fixed 17-colour
palette, a 1 px dark outline and the foot anchor at (48, 84). The sheet contains
11 poses covering the four runtime actions used by `Enemy._sync_sprite_action`:

  idle   2 frames  breathing antennae / frond
  move   4 frames  alternating four-leg scuttle
  windup 3 frames  lowering the front legs and head before the bite
  attack 2 frames  short lunge with open then closed mandibles

Run from the repository root:

    python -B scripts/tools/bake_fern_beetle_sheet.py
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw

REPO_ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = REPO_ROOT / "assets/sprites/enemies/regular_enemy/fern_beetle"
SHEET_PATH = OUT_DIR / "fern_beetle_sheet.png"
META_PATH = OUT_DIR / "fern_beetle_meta.json"

CELL = 96
PIVOT = (48, 84)
COLUMNS = 11
ROWS = 1

OUTLINE = (30, 27, 46, 255)
SHELL_DARK = (33, 84, 55, 255)
SHELL_MID = (62, 138, 74, 255)
SHELL_LIGHT = (122, 197, 92, 255)
LEAF_DARK = (47, 107, 58, 255)
LEAF_MID = (96, 176, 86, 255)
LEAF_LIGHT = (163, 224, 110, 255)
BELLY = (44, 97, 56, 255)
HEAD = (52, 113, 66, 255)
HEAD_LIGHT = (86, 155, 84, 255)
LEG = (27, 68, 54, 255)
LEG_HI = (52, 104, 72, 255)
MANDIBLE = (196, 122, 58, 255)
MANDIBLE_DARK = (139, 82, 36, 255)
EYE = (255, 214, 107, 255)
EYE_PUPIL = (30, 27, 46, 255)
SPORE = (255, 160, 90, 255)

PALETTE = [
    OUTLINE, SHELL_DARK, SHELL_MID, SHELL_LIGHT, LEAF_DARK, LEAF_MID,
    LEAF_LIGHT, BELLY, HEAD, HEAD_LIGHT, LEG, LEG_HI, MANDIBLE,
    MANDIBLE_DARK, EYE, EYE_PUPIL, SPORE,
]


def _line(draw: ImageDraw.ImageDraw, points, fill, width: int = 1) -> None:
    draw.line(points, fill=fill, width=width)


def _ellipse(draw: ImageDraw.ImageDraw, cx: float, cy: float, rx: float, ry: float, fill) -> None:
    draw.ellipse([round(cx - rx), round(cy - ry), round(cx + rx), round(cy + ry)], fill=fill)


def _leaf(draw: ImageDraw.ImageDraw, base, tip, half_width: float, fill) -> None:
    """Draw a simple pointed leaf between two points."""
    bx, by = base
    tx, ty = tip
    mx, my = (bx + tx) * 0.5, (by + ty) * 0.5
    dx, dy = tx - bx, ty - by
    length = max(1.0, (dx * dx + dy * dy) ** 0.5)
    nx, ny = -dy / length * half_width, dx / length * half_width
    draw.polygon(
        [(round(bx), round(by)), (round(mx + nx), round(my + ny)),
         (round(tx), round(ty)), (round(mx - nx), round(my - ny))],
        fill=fill,
    )


def _antenna(draw: ImageDraw.ImageDraw, root, mid, tip, fill) -> None:
    _line(draw, [root, mid, tip], fill, 1)
    draw.point((round(tip[0]), round(tip[1])), fill=LEAF_LIGHT)


def _leg(draw: ImageDraw.ImageDraw, hip, knee, foot, fill) -> None:
    _line(draw, [hip, knee, foot], fill, 2)
    draw.point((round(foot[0]), round(foot[1])), fill=LEG_HI)


def draw_beetle(
    *,
    body_dx: int = 0,
    body_dy: int = 0,
    head_dy: int = 0,
    head_dx: int = 0,
    leg_phase: int = 0,
    antenna_bob: int = 0,
    frond_bob: int = 0,
    mandible_open: int = 0,
    blink: bool = False,
    crouch: int = 0,
    stretch: int = 0,
    lunge_dy: int = 0,
) -> Image.Image:
    img = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    bx = 43 + body_dx + stretch
    by = 65 + body_dy + crouch // 2 + lunge_dy
    hx = 65 + head_dx + stretch
    hy = 64 + head_dy + crouch + lunge_dy

    # 1. Rear fern frond rising from the shell.
    frond_root = (25 + body_dx, 57 + body_dy + crouch // 2)
    frond_tip = (16 + body_dx + frond_bob, 38 + body_dy + frond_bob)
    _line(d, [frond_root, ((frond_root[0] + frond_tip[0]) * 0.5 - 2, 47 + body_dy + frond_bob), frond_tip], LEAF_DARK, 2)
    for index in range(4):
        t = (index + 1) / 5.0
        px = frond_root[0] + (frond_tip[0] - frond_root[0]) * t
        py = frond_root[1] + (frond_tip[1] - frond_root[1]) * t
        reach = 4 + index
        _leaf(d, (px, py), (px - reach, py - 2), 2.0, LEAF_MID if index % 2 == 0 else LEAF_LIGHT)
        _leaf(d, (px, py), (px + reach, py - 3), 2.0, LEAF_MID if index % 2 else LEAF_LIGHT)

    # 2. Legs: four short bent legs, alternating pairs while moving.
    feet_y = 82
    phase_offsets = [
        [(0, 0), (0, 0)], [(3, 0), (-2, 0)], [(0, 0), (0, 0)], [(-3, 0), (2, 0)],
    ][leg_phase % 4]
    leg_specs = [
        (28 + body_dx, 74 + body_dy + crouch // 2, phase_offsets[0][0]),
        (36 + body_dx, 75 + body_dy + crouch // 2, phase_offsets[1][0]),
        (54 + body_dx + stretch, 75 + body_dy + crouch // 2, phase_offsets[1][0] * -1),
        (61 + body_dx + stretch, 74 + body_dy + crouch // 2, phase_offsets[0][0] * -1),
    ]
    for index, (lx, ly, offset) in enumerate(leg_specs):
        if crouch >= 4 and index >= 2:
            # Front legs stretch forward and low while the beetle crouches.
            hip = (lx, ly)
            knee = (lx + 5, min(feet_y - 4, ly + 3))
            foot = (lx + 9 + offset, feet_y)
        elif stretch > 0 and index < 2:
            # Rear legs kick back during the lunge.
            hip = (lx, ly)
            knee = (lx - 5, ly + 4)
            foot = (lx - 8 + offset, feet_y)
        else:
            hip = (lx, ly)
            knee = (lx + (2 if index % 2 == 0 else -2) + offset, min(feet_y - 3, ly + 4))
            foot = (lx + offset * 2 + (2 if index < 2 else -1), feet_y)
        _leg(d, hip, knee, foot, LEG)

    # 3. Belly + shell.
    _ellipse(d, bx, by + 4, 21, 11, BELLY)
    _ellipse(d, bx, by, 22, 12, SHELL_MID)
    _ellipse(d, bx - 3, by - 4, 16, 7, SHELL_LIGHT)
    _ellipse(d, bx - 9, by - 6, 8, 3, LEAF_LIGHT)
    _line(d, [(bx - 16, by + 2), (bx + 15, by + 3)], SHELL_DARK, 1)
    for sx in (-10, -1, 8):
        _line(d, [(bx + sx, by - 7), (bx + sx + 2, by + 4)], SHELL_DARK, 1)

    # 4. Fern leaf shell blades sweeping backwards along the back.
    for index, (ox, oy, tx, ty) in enumerate([
        (-18, -5, -30, -17), (-10, -8, -21, -22), (-1, -9, -9, -24),
        (8, -8, 2, -24), (15, -5, 12, -20),
    ]):
        _leaf(d, (bx + ox, by + oy), (bx + tx, by + ty), 4.0,
              LEAF_MID if index % 2 == 0 else LEAF_LIGHT)
        _line(d, [(bx + ox, by + oy), (bx + tx, by + ty)], LEAF_DARK, 1)

    # 5. Head, eye and mandibles.
    _ellipse(d, hx, hy, 9, 8, HEAD)
    _ellipse(d, hx - 2, hy - 3, 5, 4, HEAD_LIGHT)
    ex, ey = hx + 3, hy - 2
    if blink:
        _line(d, [(ex - 1, ey + 1), (ex + 2, ey + 1)], EYE_PUPIL, 1)
    else:
        _ellipse(d, ex, ey, 3, 3, EYE)
        _line(d, [(ex, ey - 1), (ex, ey + 1)], EYE_PUPIL, 2)
        d.point((ex - 1, ey - 2), fill=(255, 255, 255, 255))
    # Mandibles: 0 closed, 1..3 opening wider.
    jaw_root_x = hx + 8
    jaw_y = hy + 4
    spread = 2 + mandible_open * 2
    _line(d, [(jaw_root_x, jaw_y - 1), (jaw_root_x + 3, jaw_y - spread)], MANDIBLE, 2)
    _line(d, [(jaw_root_x, jaw_y + 1), (jaw_root_x + 3, jaw_y + spread - 1)], MANDIBLE_DARK, 2)
    if mandible_open >= 2:
        d.point((jaw_root_x + 4, jaw_y - spread - 1), fill=SPORE)

    # 6. Antennae.
    ar = (hx - 2, hy - 7)
    _antenna(d, ar, (hx + 2, hy - 15 + antenna_bob), (hx + 8, hy - 19 + antenna_bob), LEG)
    _antenna(d, (hx + 2, hy - 6), (hx + 8, hy - 12 + antenna_bob), (hx + 14, hy - 14 + antenna_bob), LEG)

    # 7. Lunge speed streaks behind the shell.
    if stretch >= 3:
        _line(d, [(bx - 29, by - 2), (bx - 24, by - 2)], LEAF_LIGHT, 1)
        _line(d, [(bx - 31, by + 4), (bx - 25, by + 4)], LEAF_MID, 1)

    return _with_outline(img)


def _with_outline(img: Image.Image) -> Image.Image:
    """Add a 1 px dark outline around the whole silhouette (not between parts)."""
    px = img.load()
    out = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    opx = out.load()
    for y in range(CELL):
        for x in range(CELL):
            if px[x, y][3] != 0:
                continue
            for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if 0 <= nx < CELL and 0 <= ny < CELL and px[nx, ny][3] != 0:
                    opx[x, y] = OUTLINE
                    break
    out.alpha_composite(img)
    return out


def frames() -> list[Image.Image]:
    return [
        # idle: 0, 1
        draw_beetle(),
        draw_beetle(antenna_bob=1, frond_bob=1, blink=True),
        # move: 2..5
        draw_beetle(leg_phase=0, body_dy=0, antenna_bob=1),
        draw_beetle(leg_phase=1, body_dy=-1, antenna_bob=0, frond_bob=1),
        draw_beetle(leg_phase=2, body_dy=0, antenna_bob=0, frond_bob=1),
        draw_beetle(leg_phase=3, body_dy=-1, antenna_bob=1),
        # windup: 6..8 (lower the front legs and head before the bite)
        draw_beetle(crouch=2, head_dy=0, mandible_open=0, antenna_bob=1),
        draw_beetle(crouch=4, head_dy=1, mandible_open=1, antenna_bob=1, frond_bob=1),
        draw_beetle(crouch=6, head_dy=1, mandible_open=2, antenna_bob=0, frond_bob=0),
        # attack: 9, 10 (short lunge, open then closed mandibles)
        draw_beetle(stretch=2, lunge_dy=-2, mandible_open=3, leg_phase=1, antenna_bob=1),
        draw_beetle(stretch=5, lunge_dy=0, mandible_open=0, leg_phase=2, antenna_bob=0, frond_bob=1),
    ]


ACTIONS = {
    "idle": {"loop": True, "cues": [[0, 38], [1, 30]]},
    "move": {"loop": True, "cues": [[2, 5], [3, 5], [4, 5], [5, 5]]},
    "windup": {"loop": False, "cues": [[6, 6], [7, 6], [8, 6]]},
    "attack": {"loop": False, "cues": [[9, 4], [10, 4]]},
}


def bake(repo_root: Path = REPO_ROOT) -> dict:
    out_dir = repo_root / OUT_DIR.relative_to(REPO_ROOT)
    sheet_path = out_dir / SHEET_PATH.name
    meta_path = out_dir / META_PATH.name
    out_dir.mkdir(parents=True, exist_ok=True)
    poses = frames()
    sheet = Image.new("RGBA", (CELL * COLUMNS, CELL * ROWS), (0, 0, 0, 0))
    for index, pose in enumerate(poses):
        sheet.paste(pose, (index * CELL, 0))
    sheet.save(sheet_path, optimize=True)
    meta = {
        "schema_version": "1.1.0",
        "character_id": "fern_beetle",
        "cell_size": [CELL, CELL],
        "pivot_in_cell": list(PIVOT),
        "body_sheet": {
            "columns": COLUMNS,
            "rows": ROWS,
            "pose_count": len(poses),
            "file_size_bytes": sheet_path.stat().st_size,
            "path": "assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_sheet.png",
        },
        "frames": [
            {
                "index": index,
                "col": index,
                "row": 0,
                "rect": [index * CELL, 0, CELL, CELL],
            }
            for index in range(len(poses))
        ],
        "actions": ACTIONS,
    }
    meta_path.write_bytes((json.dumps(meta, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))
    return meta


def main() -> int:
    meta = bake()
    print(
        f"Baked fern_beetle: {meta['body_sheet']['pose_count']} poses, "
        f"{meta['body_sheet']['file_size_bytes']} B "
        f"({meta['body_sheet']['columns']}x{meta['body_sheet']['rows']} cells of {CELL}x{CELL})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
