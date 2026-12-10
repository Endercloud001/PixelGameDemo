#!/usr/bin/env python3
"""Offline deterministic spritesheet baker for the 96x96 playable catgirl character.

Reads the canonical anchor sprite (`assets/sprites/player/catgirl_anchor_96.png`)
and bakes:
  1. `assets/sprites/player/catgirl_body_96_sheet.png` (27 poses in 9x3 grid, 864x288)
  2. `assets/sprites/player/catgirl_weapons_96_sheet.png` (4 weapons x 4 attack frames, 384x384)
  3. `assets/sprites/player/catgirl_96_meta.json` (Godot AnimatedSprite2D / SpriteFrames metadata)

Optionally emits a visual QA contact sheet via `--contact-sheet`.
"""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
from typing import Iterable, List, Optional, Sequence, Tuple

from PIL import Image, ImageDraw

TORSO, HEAD, TAIL, SCARF, FAR_LEG, NEAR_LEG, REAR_ARM, SWORD_ARM = range(8)

CELL_W = 96
CELL_H = 96
SHEET_COLS = 9
SHEET_ROWS = 3
PIVOT_IN_CELL = (48, 86)

HIP = (46.0, 67.0)
NECK = (46.0, 44.0)
REAR_SHOULDER = (38.0, 48.0)
SWORD_SHOULDER = (54.0, 50.0)
HEAD_RECT = (24, 9, 42, 34)
EYES_RECT = (35, 31, 22, 6)

REAR_ARM_RIGHT_BY_ROW = [36, 37, 39, 39, 38, 37, 37, 37, 36, 36, 35, 34, 34, 34, 34, 34, 33, 33, 33, 33]
ARM_LEFT_BY_ROW = [
    79, 76, 75, 74, 73, 72, 71, 71, 70, 69, 68, 67, 66, 61, 60, 58,
    57, 55, 53, 54, 55, 56, 58, 57, 56, 55, 56,
]
TAIL_RIGHT_BY_ROW = [22, 23, 24, 33, 35, 35, 33, 32, 30, 29, 27]
FAR_LEG_TINT = (0.76, 0.73, 0.80)

ACTIONS = {
    "idle": {
        "loop": True,
        "cues": [[0, 34], [1, 28], [0, 18], [2, 5], [0, 14], [1, 26], [0, 22]],
    },
    "run": {
        "loop": True,
        "cues": [[3, 4], [4, 5], [5, 5], [6, 4], [7, 5], [8, 5]],
    },
    "stop": {
        "loop": False,
        "cues": [[9, 7], [10, 5], [11, 4]],
    },
    "attack": {
        "loop": False,
        "cues": [[12, 8], [13, 3], [14, 6], [15, 7], [11, 4]],
        "weapon_overlay_frames": [12, 13, 14, 15],
    },
    "jump": {
        "loop": False,
        "cues": [[16, 3], [17, 7], [18, 6], [19, 8], [20, 5], [21, 4]],
    },
    "land": {
        "loop": False,
        "cues": [[19, 4], [20, 6], [21, 5]],
        "cancelable_from_cue": 1,
    },
    "hurt": {
        "loop": False,
        "cues": [[22, 5], [23, 6], [24, 5]],
        "control_recovered_cue": 2,
    },
    "knockback": {
        "loop": False,
        "cues": [[22, 4], [25, 9], [26, 6], [24, 5]],
        "control_recovered_cue": 3,
    },
}

WEAPON_SLOTS = ("longsword", "dual_blades", "bow", "staff")


def roundi(v: float) -> int:
    return int(math.floor(v + 0.5)) if v >= 0 else int(math.ceil(v - 0.5))


def rot2d(v: Tuple[float, float], angle: float) -> Tuple[float, float]:
    c = math.cos(angle)
    s = math.sin(angle)
    return (v[0] * c - v[1] * s, v[0] * s + v[1] * c)


def get_part(x: int, y: int) -> int:
    if 64 <= y < 64 + len(TAIL_RIGHT_BY_ROW) and x <= TAIL_RIGHT_BY_ROW[y - 64]:
        return TAIL
    if y >= 70:
        return FAR_LEG if x < 47 else NEAR_LEG
    if 45 <= y <= 51 and x < 33:
        return SCARF
    if 39 <= y < 39 + len(ARM_LEFT_BY_ROW) and x >= ARM_LEFT_BY_ROW[y - 39]:
        return SWORD_ARM
    if y < 45 or (y <= 46 and x >= 56):
        return HEAD
    if y < 45 + len(REAR_ARM_RIGHT_BY_ROW) and x <= REAR_ARM_RIGHT_BY_ROW[y - 45]:
        return REAR_ARM
    return TORSO


def joint_offset(joint: Tuple[float, float], root: Tuple[int, int], lean: float) -> Tuple[int, int]:
    rx, ry = rot2d((joint[0] - HIP[0], joint[1] - HIP[1]), lean)
    dx = HIP[0] + rx + root[0] - joint[0]
    dy = HIP[1] + ry + root[1] - joint[1]
    return (roundi(dx), roundi(dy))


def blend_pixel(img: Image.Image, x: int, y: int, col: Tuple[int, int, int, int]) -> None:
    if not (0 <= x < CELL_W and 0 <= y < CELL_H):
        return
    a = col[3] / 255.0
    if a <= 0.0:
        return
    dst = img.getpixel((x, y))
    if dst[3] == 0 or a >= 0.999:
        img.putpixel((x, y), col)
        return
    da = dst[3] / 255.0
    out_a = a + da * (1.0 - a)
    r = int(round((col[0] * a + dst[0] * da * (1.0 - a)) / out_a))
    g = int(round((col[1] * a + dst[1] * da * (1.0 - a)) / out_a))
    b = int(round((col[2] * a + dst[2] * da * (1.0 - a)) / out_a))
    img.putpixel((x, y), (r, g, b, int(round(out_a * 255))))


def blend_rect(dst: Image.Image, src: Image.Image, rect: Tuple[int, int, int, int], pos: Tuple[int, int]) -> None:
    rx, ry, rw, rh = rect
    px, py = pos
    spx = src.load()
    for dy in range(rh):
        sy = ry + dy
        ty = py + dy
        if not (0 <= sy < CELL_H and 0 <= ty < CELL_H):
            continue
        for dx in range(rw):
            sx = rx + dx
            tx = px + dx
            if not (0 <= sx < CELL_W and 0 <= tx < CELL_W):
                continue
            c = spx[sx, sy]
            if c[3] > 0:
                blend_pixel(dst, tx, ty, c)


def get_used_rect(img: Image.Image) -> Tuple[int, int, int, int]:
    bbox = img.getbbox()
    if bbox is None:
        return (0, 0, 0, 0)
    return (bbox[0], bbox[1], bbox[2] - bbox[0], bbox[3] - bbox[1])


def draw_trailing(
    pose: Image.Image,
    parts: Sequence[Image.Image],
    part: int,
    anchor: Tuple[int, int],
    drop: float,
    whip_x: float,
    phase: float,
    root_x: int,
    span: int,
) -> None:
    src = parts[part]
    spx = src.load()
    ax, ay, aw, ah = get_used_rect(src)
    for x in range(ax, ax + aw):
        t = max(0.0, min(1.0, float(root_x - x) / float(span)))
        wave_y = math.sin(phase + t * 2.2) * 1.15 * t if abs(phase) > 1e-6 else 0.0
        shift_x = roundi(whip_x * t)
        shift_y = roundi(drop * t * t + wave_y)
        for y in range(ay, ay + ah):
            c = spx[x, y]
            if c[3] > 0:
                blend_pixel(pose, x + anchor[0] + shift_x, y + anchor[1] + shift_y, c)


def draw_leg(
    pose: Image.Image,
    parts: Sequence[Image.Image],
    part: int,
    hip_offset: Tuple[int, int],
    knee: Tuple[int, int],
    foot: Tuple[int, int],
) -> None:
    src = parts[part]
    spx = src.load()
    ax, ay, aw, ah = get_used_rect(src)
    prev_dx = None
    for y in range(ay, ay + ah):
        if y <= 78:
            t = max(0.0, min(1.0, float(y - 70) / 8.0))
            dx = roundi(hip_offset[0] + (knee[0] - hip_offset[0]) * t)
            dy = roundi(hip_offset[1] + (knee[1] - hip_offset[1]) * t)
        else:
            t = max(0.0, min(1.0, float(y - 78) / 7.0))
            dx = roundi(knee[0] + (foot[0] - knee[0]) * t)
            dy = roundi(knee[1] + (foot[1] - knee[1]) * t)
        bridge = [dx]
        if prev_dx is not None and abs(dx - prev_dx) > 1:
            bridge.append(roundi((dx + prev_dx) * 0.5))
        prev_dx = dx
        for x in range(ax, ax + aw):
            c = spx[x, y]
            if c[3] > 0:
                for bdx in bridge:
                    blend_pixel(pose, x + bdx, y + dy, c)


def tint_color(c: Tuple[int, int, int, int], is_far: bool) -> Tuple[int, int, int, int]:
    if not is_far:
        return c
    return (
        int(round(c[0] * FAR_LEG_TINT[0])),
        int(round(c[1] * FAR_LEG_TINT[1])),
        int(round(c[2] * FAR_LEG_TINT[2])),
        c[3],
    )


def draw_run_leg(
    pose: Image.Image,
    parts: Sequence[Image.Image],
    boot_img: Image.Image,
    hip: Tuple[int, int],
    knee: Tuple[int, int],
    ankle: Tuple[int, int],
    boot_deg: float,
    is_far: bool,
) -> None:
    src = parts[NEAR_LEG]
    spx = src.load()
    steps_t = max(1, int(math.ceil(math.hypot(knee[0] - hip[0], knee[1] - hip[1]) * 2.0)))
    for i in range(steps_t + 1):
        t = i / float(steps_t)
        sy = min(76, 70 + roundi(t * 6.0))
        cx = hip[0] + (knee[0] - hip[0]) * t
        cy = hip[1] + (knee[1] - hip[1]) * t
        for sx in range(49, 59):
            c = spx[sx, sy]
            if c[3] > 0:
                blend_pixel(pose, roundi(cx + (sx - 53.0)), roundi(cy), tint_color(c, is_far))

    steps_c = max(1, int(math.ceil(math.hypot(ankle[0] - knee[0], ankle[1] - knee[1]) * 2.0)))
    for i in range(steps_c + 1):
        t = i / float(steps_c)
        sy = min(79, 76 + roundi(t * 3.0))
        cx = knee[0] + (ankle[0] - knee[0]) * t
        cy = knee[1] + (ankle[1] - knee[1]) * t
        for sx in range(50, 58):
            c = spx[sx, sy]
            if c[3] > 0:
                blend_pixel(pose, roundi(cx + (sx - 53.5)), roundi(cy), tint_color(c, is_far))

    bpx = boot_img.load()
    angle = math.radians(boot_deg)
    c_a = math.cos(-angle)
    s_a = math.sin(-angle)
    pivot = (53.5, 79.0)
    ox = ankle[0] - pivot[0]
    oy = ankle[1] - pivot[1]
    sub_offsets = ((-0.25, -0.25), (0.25, -0.25), (-0.25, 0.25), (0.25, 0.25))
    for y in range(max(0, ankle[1] - 6), min(CELL_H, ankle[1] + 10)):
        for x in range(max(0, ankle[0] - 8), min(CELL_W, ankle[0] + 10)):
            rx0 = (x - ox) - pivot[0]
            ry0 = (y - oy) - pivot[1]
            hits = []
            for sox, soy in sub_offsets:
                rx = rx0 + sox
                ry = ry0 + soy
                sx = roundi(rx * c_a - ry * s_a + pivot[0])
                sy = roundi(rx * s_a + ry * c_a + pivot[1])
                if 50 <= sx < 60 and 79 <= sy < 85:
                    px = bpx[sx, sy]
                    if px[3] > 0:
                        hits.append(px)
            if len(hits) >= 2:
                best = max(hits, key=hits.count)
                blend_pixel(pose, x, y, tint_color(best, is_far))


def draw_sleeve(pose: Image.Image, source: Image.Image, shoulder: Tuple[float, float], elbow: Tuple[float, float]) -> None:
    fill = source.getpixel((56, 56))
    outline = source.getpixel((53, 56))
    steps = max(4, roundi(math.hypot(elbow[0] - shoulder[0], elbow[1] - shoulder[1]) * 1.5))
    for i in range(steps + 1):
        t = i / float(steps)
        cx = roundi(shoulder[0] + (elbow[0] - shoulder[0]) * t)
        cy = roundi(shoulder[1] + (elbow[1] - shoulder[1]) * t)
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                if dx * dx + dy * dy <= 5:
                    col = outline if abs(dx) == 2 or abs(dy) == 2 else fill
                    blend_pixel(pose, cx + dx, cy + dy, col)


def draw_rotated(
    pose: Image.Image,
    parts: Sequence[Image.Image],
    part: int,
    pivot: Tuple[float, float],
    offset: Tuple[int, int],
    angle: float,
) -> None:
    src = parts[part]
    if abs(angle) < 1e-6:
        ax, ay, aw, ah = get_used_rect(src)
        blend_rect(pose, src, (ax, ay, aw, ah), (ax + offset[0], ay + offset[1]))
        return
    spx = src.load()
    ppx = pose.load()
    sub_offsets = ((-0.25, -0.25), (0.25, -0.25), (-0.25, 0.25), (0.25, 0.25))
    c = math.cos(-angle)
    s = math.sin(-angle)
    for y in range(12, 94):
        for x in range(CELL_W):
            rx0 = (x - offset[0]) - pivot[0]
            ry0 = (y - offset[1]) - pivot[1]
            hits = []
            for ox, oy in sub_offsets:
                rx = rx0 + ox
                ry = ry0 + oy
                sx = roundi(rx * c - ry * s + pivot[0])
                sy = roundi(rx * s + ry * c + pivot[1])
                if 0 <= sx < CELL_W and 0 <= sy < CELL_H:
                    px = spx[sx, sy]
                    if px[3] > 0:
                        hits.append(px)
            if len(hits) >= 2:
                best = max(hits, key=hits.count)
                ppx[x, y] = best


def draw_dust(pose: Image.Image, puffs: Sequence[Tuple[int, int, int, int]]) -> None:
    c_hi = (228, 212, 194, 220)
    c_lo = (166, 144, 128, 170)
    for cx, cy, rw, rh in puffs:
        for dy in range(-rh, rh + 1):
            for dx in range(-rw, rw + 1):
                if (dx * dx) / float(max(1, rw * rw)) + (dy * dy) / float(max(1, rh * rh)) <= 1.0:
                    col = c_hi if dy < 0 or (dy == 0 and dx <= 0) else c_lo
                    blend_pixel(pose, cx + dx, cy + dy, col)


def draw_air_ring(pose: Image.Image, cx: int, cy: int, rx: int, ry: int) -> None:
    c_core = (244, 248, 250, 235)
    c_mid = (148, 210, 226, 200)
    c_edge = (82, 146, 172, 150)
    for y in range(max(0, cy - ry - 2), min(CELL_H, cy + ry + 3)):
        for x in range(max(0, cx - rx - 2), min(CELL_W, cx + rx + 3)):
            nx = (x - cx) / float(rx)
            ny = (y - cy) / float(ry)
            d = math.hypot(nx, ny)
            if 0.62 <= d <= 1.08:
                if 0.78 <= d <= 0.96 and y <= cy + 1:
                    blend_pixel(pose, x, y, c_core)
                elif 0.70 <= d <= 1.02:
                    blend_pixel(pose, x, y, c_mid)
                else:
                    blend_pixel(pose, x, y, c_edge)


def draw_hit_spark(pose: Image.Image, cx: int, cy: int) -> None:
    c_core = (255, 246, 228, 245)
    c_warm = (248, 168, 96, 220)
    c_red = (212, 86, 78, 185)
    for dx in range(-5, 6):
        col = c_core if abs(dx) <= 1 else (c_warm if abs(dx) <= 3 else c_red)
        blend_pixel(pose, cx + dx, cy, col)
    for dy in range(-4, 5):
        col = c_core if abs(dy) <= 1 else (c_warm if abs(dy) <= 2 else c_red)
        blend_pixel(pose, cx, cy + dy, col)
    for sx, sy in [(-2, -2), (2, -2), (-2, 2), (2, 2), (3, -3), (4, 2)]:
        blend_pixel(pose, cx + sx, cy + sy, c_warm if abs(sx) <= 2 else c_red)


def draw_blink(pose: Image.Image, source: Image.Image, head_offset: Tuple[int, int]) -> None:
    skin = source.getpixel((45, 30))
    lid = source.getpixel((40, 31))
    ox, oy = head_offset
    for y in range(EYES_RECT[1], EYES_RECT[1] + EYES_RECT[3]):
        for x in range(EYES_RECT[0], EYES_RECT[0] + EYES_RECT[2]):
            orig = source.getpixel((x, y))
            if orig[3] == 0:
                continue
            if y == EYES_RECT[1] + 3 and (37 <= x <= 42 or 50 <= x <= 55):
                pose.putpixel((x + ox, y + oy), lid)
            elif (37 <= x <= 42 or 50 <= x <= 55) and EYES_RECT[1] <= y <= EYES_RECT[1] + 4:
                pose.putpixel((x + ox, y + oy), skin)


def draw_arc_vfx(
    canvas: Image.Image,
    cx: float,
    cy: float,
    r_out: float,
    r_in: float,
    a_start_deg: float,
    a_end_deg: float,
    c_core: Tuple[int, int, int, int],
    c_mid: Tuple[int, int, int, int],
    c_edge: Tuple[int, int, int, int],
) -> None:
    a0 = math.radians(a_start_deg)
    a1 = math.radians(a_end_deg)
    for y in range(CELL_H):
        for x in range(CELL_W):
            dx = x - cx
            dy = y - cy
            d = math.hypot(dx, dy)
            if r_in <= d <= r_out:
                ang = math.atan2(dy, dx)
                if a0 <= ang <= a1:
                    t_r = (d - r_in) / max(1e-6, (r_out - r_in))
                    t_a = (ang - a0) / max(1e-6, (a1 - a0))
                    if t_r >= 0.68 and t_a >= 0.35:
                        blend_pixel(canvas, x, y, c_core)
                    elif t_r >= 0.35:
                        blend_pixel(canvas, x, y, c_mid)
                    else:
                        blend_pixel(canvas, x, y, c_edge)


def bake_weapon_sheet() -> Image.Image:
    """Bake 4x4 (384x384) decoupled weapon attack overlays aligned to F12..F15."""
    sheet = Image.new("RGBA", (CELL_W * 4, CELL_H * 4), (0, 0, 0, 0))

    # Row 0: longsword (warm silver-cyan wide crescent)
    ls_frames = [Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0)) for _ in range(4)]
    # F12 windup glint
    draw_hit_spark(ls_frames[0], 54, 34)
    # F13 active smear
    draw_arc_vfx(ls_frames[1], 62, 54, 31, 18, -68, 32,
                 (252, 250, 244, 245), (176, 224, 240, 215), (96, 154, 188, 170))
    # F14 trail
    draw_arc_vfx(ls_frames[2], 60, 56, 30, 25, -8, 52,
                 (244, 248, 252, 200), (146, 204, 226, 165), (84, 134, 168, 120))

    # Row 1: dual_blades (fast amber-rose twin cross arcs)
    db_frames = [Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0)) for _ in range(4)]
    draw_arc_vfx(db_frames[0], 58, 52, 18, 13, -75, -15,
                 (255, 240, 214, 220), (242, 168, 108, 185), (196, 94, 88, 140))
    draw_arc_vfx(db_frames[1], 62, 50, 26, 17, -60, 25,
                 (255, 244, 226, 245), (246, 152, 98, 220), (194, 78, 86, 175))
    draw_arc_vfx(db_frames[1], 59, 60, 22, 15, -25, 48,
                 (255, 244, 226, 235), (246, 152, 98, 205), (194, 78, 86, 160))
    draw_arc_vfx(db_frames[2], 62, 54, 25, 21, -20, 46,
                 (252, 232, 210, 185), (224, 128, 92, 150), (168, 70, 82, 110))

    # Row 2: bow (wooden recurve silhouette + emerald energy draw & arrow streak)
    bw_frames = [Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0)) for _ in range(4)]
    for fi, draw_pull in [(0, 6), (1, 0), (2, 0)]:
        d = ImageDraw.Draw(bw_frames[fi])
        # Bow limbs at front hand
        d.arc((54, 38, 72, 68), start=-75, end=75, fill=(176, 124, 76, 255), width=2)
        d.line([(62, 40), (62 - draw_pull, 53), (62, 66)], fill=(238, 232, 214, 220), width=1)
        if fi == 0:
            # Drawn glowing arrow tip
            d.line([(56, 53), (74, 53)], fill=(190, 246, 182, 245), width=2)
            d.point((75, 53), fill=(250, 255, 240, 255))
        elif fi == 1:
            # Release streak
            d.line([(64, 52), (94, 52)], fill=(246, 255, 234, 250), width=2)
            d.line([(66, 54), (92, 54)], fill=(122, 226, 146, 210), width=1)
        elif fi == 2:
            d.line([(74, 53), (95, 53)], fill=(122, 226, 146, 145), width=1)

    # Row 3: staff (crystal stave + violet arcane pulse)
    st_frames = [Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0)) for _ in range(4)]
    for fi in (0, 1, 2, 3):
        d = ImageDraw.Draw(st_frames[fi])
        if fi == 0:
            d.line([(46, 62), (62, 34)], fill=(138, 98, 74, 255), width=2)
            d.ellipse((59, 29, 66, 36), fill=(198, 134, 252, 245), outline=(248, 236, 255, 255))
        elif fi == 1:
            d.line([(54, 62), (76, 46)], fill=(138, 98, 74, 255), width=2)
            d.ellipse((72, 42, 81, 51), fill=(246, 234, 255, 250), outline=(182, 112, 248, 255))
            draw_arc_vfx(st_frames[1], 76, 47, 17, 11, -75, 75,
                         (248, 236, 255, 240), (194, 126, 250, 210), (124, 66, 198, 165))
        elif fi == 2:
            d.line([(54, 64), (74, 52)], fill=(138, 98, 74, 255), width=2)
            draw_arc_vfx(st_frames[2], 78, 49, 16, 12, -55, 55,
                         (236, 216, 255, 175), (168, 102, 232, 145), (108, 56, 176, 105))
        else:
            d.line([(52, 64), (68, 46)], fill=(138, 98, 74, 255), width=2)
            d.ellipse((66, 43, 71, 48), fill=(178, 118, 236, 220))

    for r, row_frames in enumerate([ls_frames, db_frames, bw_frames, st_frames]):
        for c, fr in enumerate(row_frames):
            sheet.paste(fr, (c * CELL_W, r * CELL_H))
    return sheet


def save_indexed_png(img: Image.Image, out_path: Path) -> int:
    """Save RGBA image as compact 8-bit palette PNG preserving crisp alpha."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    rgba = img.convert("RGBA")
    # Reserve palette index 0 for full transparency; quantize opaque/semi-opaque pixels
    w, h = rgba.size
    alpha = rgba.getchannel("A")
    rgb = rgba.convert("RGB")
    q = rgb.quantize(colors=254, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    pal = q.getpalette() or []
    # Shift all indices by +1 so index 0 is transparent
    shifted_pal = [0, 0, 0] + pal[: 254 * 3]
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


def build_all_poses(source: Image.Image) -> Tuple[List[Image.Image], List[Tuple[int, int]], List[Tuple[int, int]]]:
    parts = [Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0)) for _ in range(8)]
    spx = source.load()
    for y in range(CELL_H):
        for x in range(CELL_W):
            px = spx[x, y]
            if px[3] > 0:
                parts[get_part(x, y)].putpixel((x, y), px)

    boot_img = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
    blend_rect(boot_img, parts[NEAR_LEG], (50, 79, 10, 6), (50, 79))

    poses: List[Image.Image] = []
    head_offsets: List[Tuple[int, int]] = []
    hand_anchors: List[Tuple[int, int]] = []

    def add_std(
        root: Tuple[int, int],
        pitch: int,
        head_lag: Tuple[int, int],
        arms: Tuple[int, int],
        far_leg: Sequence[Tuple[int, int]],
        near_leg: Sequence[Tuple[int, int]],
        tail_cfg: Tuple[float, float, float],
        scarf_cfg: Tuple[float, float, float],
        blink: bool = False,
        dust: Sequence[Tuple[int, int, int, int]] = (),
        spark: Optional[Tuple[int, int]] = None,
    ) -> None:
        pose = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
        lean = math.radians(pitch)
        jo_neck = joint_offset(NECK, root, lean)
        ho = (jo_neck[0] + head_lag[0], jo_neck[1] + head_lag[1])
        draw_trailing(pose, parts, TAIL, root, tail_cfg[0], tail_cfg[1], tail_cfg[2], 35, 18)
        draw_trailing(pose, parts, SCARF, joint_offset(REAR_SHOULDER, root, lean), scarf_cfg[0], scarf_cfg[1], scarf_cfg[2], 33, 12)
        draw_leg(pose, parts, FAR_LEG, joint_offset((39.0, 70.0), root, lean), far_leg[0], far_leg[1])
        draw_leg(pose, parts, NEAR_LEG, joint_offset((53.0, 70.0), root, lean), near_leg[0], near_leg[1])
        draw_rotated(pose, parts, REAR_ARM, REAR_SHOULDER, joint_offset(REAR_SHOULDER, root, lean), math.radians(arms[0]))
        sword_off = joint_offset(SWORD_SHOULDER, root, lean)
        sword_ang = math.radians(arms[1])
        if abs(lean) > 1e-6:
            rx, ry = rot2d((3.0, 8.0), sword_ang)
            elbow = (SWORD_SHOULDER[0] + rx + sword_off[0], SWORD_SHOULDER[1] + ry + sword_off[1])
            draw_sleeve(pose, source, (SWORD_SHOULDER[0] + sword_off[0], SWORD_SHOULDER[1] + sword_off[1]), elbow)
        draw_rotated(pose, parts, TORSO, HIP, root, lean)
        draw_rotated(pose, parts, SWORD_ARM, SWORD_SHOULDER, sword_off, sword_ang)
        if dust:
            draw_dust(pose, dust)
        if spark is not None:
            draw_hit_spark(pose, spark[0], spark[1])
        blend_rect(pose, parts[HEAD], (0, 0, CELL_W, CELL_H), ho)
        if blink:
            draw_blink(pose, source, ho)
        hx, hy = rot2d((10.0, 4.0), sword_ang)
        hand_anchors.append((roundi(SWORD_SHOULDER[0] + sword_off[0] + hx), roundi(SWORD_SHOULDER[1] + sword_off[1] + hy)))
        poses.append(pose)
        head_offsets.append(ho)

    def add_art(
        root: Tuple[int, int],
        pitch: int,
        head_lag: Tuple[int, int],
        arms: Tuple[int, int],
        far_hip: Tuple[int, int],
        far_knee: Tuple[int, int],
        far_ankle: Tuple[int, int],
        far_boot_deg: float,
        near_hip: Tuple[int, int],
        near_knee: Tuple[int, int],
        near_ankle: Tuple[int, int],
        near_boot_deg: float,
        tail_cfg: Tuple[float, float, float],
        scarf_cfg: Tuple[float, float, float],
        air_ring: Optional[Tuple[int, int, int, int]] = None,
    ) -> None:
        pose = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
        lean = math.radians(pitch)
        jo_neck = joint_offset(NECK, root, lean)
        ho = (jo_neck[0] + head_lag[0], jo_neck[1] + head_lag[1])
        if air_ring is not None:
            draw_air_ring(pose, *air_ring)
        draw_trailing(pose, parts, TAIL, root, tail_cfg[0], tail_cfg[1], tail_cfg[2], 35, 18)
        draw_trailing(pose, parts, SCARF, joint_offset(REAR_SHOULDER, root, lean), scarf_cfg[0], scarf_cfg[1], scarf_cfg[2], 33, 12)
        draw_run_leg(pose, parts, boot_img, far_hip, far_knee, far_ankle, far_boot_deg, True)
        draw_run_leg(pose, parts, boot_img, near_hip, near_knee, near_ankle, near_boot_deg, False)
        draw_rotated(pose, parts, REAR_ARM, REAR_SHOULDER, joint_offset(REAR_SHOULDER, root, lean), math.radians(arms[0]))
        sword_off = joint_offset(SWORD_SHOULDER, root, lean)
        sword_ang = math.radians(arms[1])
        if abs(lean) > 1e-6:
            rx, ry = rot2d((3.0, 8.0), sword_ang)
            elbow = (SWORD_SHOULDER[0] + rx + sword_off[0], SWORD_SHOULDER[1] + ry + sword_off[1])
            draw_sleeve(pose, source, (SWORD_SHOULDER[0] + sword_off[0], SWORD_SHOULDER[1] + sword_off[1]), elbow)
        draw_rotated(pose, parts, TORSO, HIP, root, lean)
        draw_rotated(pose, parts, SWORD_ARM, SWORD_SHOULDER, sword_off, sword_ang)
        blend_rect(pose, parts[HEAD], (0, 0, CELL_W, CELL_H), ho)
        hx, hy = rot2d((10.0, 4.0), sword_ang)
        hand_anchors.append((roundi(SWORD_SHOULDER[0] + sword_off[0] + hx), roundi(SWORD_SHOULDER[1] + sword_off[1] + hy)))
        poses.append(pose)
        head_offsets.append(ho)

    rest = (0, 0)
    rest_leg = [rest, rest]

    # F00: exact anchor frame untouched
    poses.append(source.copy())
    head_offsets.append((0, 0))
    hand_anchors.append((64, 54))

    # F01..F02: IDLE
    add_std((0, 1), 2, rest, (4, 5), [(0, 1), rest], [(1, 1), rest], (2.0, 0.0, 0.8), (-1.0, -1.0, 0.6))
    add_std(rest, 0, rest, (-2, -2), rest_leg, rest_leg, (-1.0, 0.0, 2.2), (1.0, 0.0, 2.0), blink=True)

    # F03..F08: RUN
    add_art((0, 1), 15, rest, (-30, 22), (46, 69), (51, 75), (52, 81), 0.0, (47, 69), (42, 74), (35, 74), 32.0, (-1.0, -2.0, 0.4), (-2.0, -3.0, 0.5))
    add_art((1, 3), 13, (0, 1), (-8, 30), (46, 71), (48, 76), (46, 81), 0.0, (47, 71), (49, 75), (43, 76), 22.0, (2.0, -2.0, 1.4), (-1.0, -3.0, 1.5))
    add_art((1, -2), 16, (1, -1), (22, 38), (46, 66), (42, 72), (37, 79), 24.0, (47, 66), (54, 71), (51, 76), 10.0, (3.0, -2.0, 2.5), (1.0, -2.0, 2.6))
    add_art((0, 1), 15, rest, (34, 32), (46, 69), (42, 74), (35, 74), 32.0, (47, 69), (51, 75), (52, 81), 0.0, (1.0, -2.0, 3.6), (-2.0, -3.0, 3.6))
    add_art((1, 3), 13, (0, 1), (10, 24), (46, 71), (49, 75), (43, 76), 22.0, (47, 71), (48, 76), (46, 81), 0.0, (-2.0, -2.0, 4.6), (-1.0, -3.0, 4.7))
    add_art((1, -2), 16, (1, -1), (-18, 18), (46, 66), (54, 71), (51, 76), 10.0, (47, 66), (42, 72), (37, 79), 24.0, (-3.0, -2.0, 5.7), (1.0, -2.0, 5.7))

    # F09..F11: STOP
    add_std((-3, 3), -12, (-1, 0), (34, 24), [(-4, 2), (-7, 0)], [(6, 1), (10, 0)], (-5.0, 4.0, 0.0), (-7.0, 4.0, 0.0), dust=[(71, 84, 3, 2), (76, 81, 2, 2), (80, 84, 2, 1)])
    add_std((-1, 1), -4, rest, (14, 10), [(-2, 1), (-3, 0)], [(4, 0), (6, 0)], (-2.0, 2.0, 0.0), (-3.0, 2.0, 0.0), dust=[(75, 84, 2, 1), (79, 82, 1, 1)])
    add_std(rest, 1, rest, (4, 4), rest_leg, rest_leg, (1.0, -1.0, 0.0), (1.0, -1.0, 0.0))

    # F12..F15: ATTACK (body layer clean; weapon arcs decoupled into catgirl_weapons_96_sheet.png)
    add_std((-6, 3), -16, (-1, 1), (-24, -52), [(-4, 1), (-5, 0)], [(0, -1), (2, -2)], (4.0, -1.0, 0.0), (3.0, 2.0, 0.0))
    add_std((6, 1), 19, (1, 0), (42, 64), [(-1, 0), (-5, 0)], [(10, 0), (13, 0)], (-4.0, -4.0, 0.0), (-4.0, -5.0, 0.0))
    add_std((5, 3), 15, (0, 1), (28, 82), [(-1, 1), (-4, 0)], [(9, 1), (13, 0)], (-3.0, -3.0, 0.0), (-3.0, -4.0, 0.0))
    add_std((2, 2), 6, rest, (10, 36), [(-1, 0), (-2, 0)], [(5, 0), (7, 0)], (-1.0, -1.0, 0.0), (-1.0, -2.0, 0.0))

    # F16..F21: JUMP & LAND
    add_art((0, 3), 10, (0, 1), (18, 28), (44, 71), (47, 76), (43, 81), 0.0, (48, 71), (53, 76), (50, 81), 0.0, (3.0, -1.0, 0.0), (2.0, -1.0, 0.0))
    add_art((1, -5), 10, (0, -1), (-26, 36), (45, 63), (43, 71), (41, 79), 26.0, (48, 63), (54, 68), (50, 73), 12.0, (7.0, -2.0, 0.0), (7.0, -2.0, 0.0))
    add_art((2, -6), 14, (1, -1), (28, 22), (46, 62), (51, 67), (46, 72), 18.0, (48, 62), (54, 66), (49, 71), 16.0, (8.0, -3.0, 0.0), (8.0, -3.0, 0.0), air_ring=(48, 79, 13, 4))
    add_art((0, -3), 4, rest, (-34, -14), (45, 65), (44, 72), (43, 79), 12.0, (48, 65), (50, 72), (50, 80), 8.0, (-7.0, -2.0, 0.0), (-7.0, -2.0, 0.0))
    add_std((0, 4), 11, (0, 1), (22, 34), [(-3, 2), (-3, 0)], [(4, 2), (4, 0)], (-4.0, -1.0, 0.0), (-5.0, -1.0, 0.0), dust=[(25, 84, 3, 2), (21, 83, 2, 1), (66, 84, 3, 2), (70, 83, 2, 1)])
    add_std((0, 1), 3, rest, (6, 10), [(-1, 1), (-1, 0)], [(1, 1), (1, 0)], (2.0, 0.0, 0.0), (1.0, 0.0, 0.0), dust=[(24, 84, 2, 1), (68, 84, 2, 1)])

    # F22..F26: HURT & KNOCKBACK
    add_std((-3, 2), -14, (1, 1), (-18, -32), [(-3, 1), (-4, 0)], [(2, 1), (3, 0)], (-2.0, 5.0, 0.0), (-1.0, 6.0, 0.0), spark=(59, 51))
    add_std((-4, 2), -10, (0, 1), (14, -12), [(-4, 1), (-6, 0)], [(1, 1), (2, 0)], (3.0, -4.0, 0.0), (2.0, -5.0, 0.0), dust=[(35, 84, 2, 1), (31, 83, 1, 1)])
    add_std((-1, 1), 3, rest, (4, 8), [(-1, 1), (-1, 0)], [(1, 1), (1, 0)], (1.0, -1.0, 0.0), (0.0, -1.0, 0.0))
    add_art((-6, -3), -22, (1, 0), (-44, -46), (40, 65), (45, 70), (47, 76), -18.0, (43, 65), (50, 69), (53, 74), -24.0, (4.0, 6.0, 0.0), (3.0, 7.0, 0.0))
    add_std((-5, 3), -14, (0, 1), (26, 18), [(-5, 2), (-7, 0)], [(4, 1), (7, 0)], (-3.0, 3.0, 0.0), (-4.0, 4.0, 0.0), dust=[(65, 84, 3, 2), (70, 82, 2, 1), (36, 84, 2, 1)])

    return poses, head_offsets, hand_anchors


def render_contact_sheet(poses: Sequence[Image.Image], weapon_sheet: Image.Image, out_path: Path) -> None:
    scale = 2
    cw, ch = CELL_W * scale, CELL_H * scale
    pad = 8
    cols = 9
    rows = 4  # 3 rows body (27 frames) + 1 row weapon composite previews (4 weapons x active F13)
    w = cols * (cw + pad) + pad
    h = rows * (ch + 18 + pad) + pad + 26
    canvas = Image.new("RGBA", (w, h), (26, 28, 34, 255))
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 6), "Catgirl 96x96 Offline Baker QA: 27 Body Poses (F00-F26) + 4 Decoupled Weapon Overlays (on F13)", fill=(235, 238, 245, 255))

    for i, pose in enumerate(poses):
        r = i // cols
        c = i % cols
        x0 = pad + c * (cw + pad)
        y0 = 26 + pad + r * (ch + 18 + pad)
        draw.rectangle((x0, y0 + 16, x0 + cw, y0 + 16 + ch), fill=(38, 41, 50, 255), outline=(64, 68, 82, 255))
        draw.line((x0, y0 + 16 + PIVOT_IN_CELL[1] * scale, x0 + cw, y0 + 16 + PIVOT_IN_CELL[1] * scale), fill=(72, 118, 98, 180))
        scaled = pose.resize((cw, ch), Image.Resampling.NEAREST)
        canvas.alpha_composite(scaled, (x0, y0 + 16))
        draw.text((x0 + 4, y0), f"F{i:02d}", fill=(200, 210, 224, 255))

    # Row 3: preview 4 weapons composited onto F13 (active slash frame)
    base_f13 = poses[13]
    for wi, wname in enumerate(WEAPON_SLOTS):
        comp = base_f13.copy()
        w_cell = weapon_sheet.crop((CELL_W, wi * CELL_H, CELL_W * 2, (wi + 1) * CELL_H))
        comp.alpha_composite(w_cell)
        x0 = pad + wi * (cw + pad)
        y0 = 26 + pad + 3 * (ch + 18 + pad)
        draw.rectangle((x0, y0 + 16, x0 + cw, y0 + 16 + ch), fill=(36, 34, 46, 255), outline=(108, 92, 146, 255))
        canvas.alpha_composite(comp.resize((cw, ch), Image.Resampling.NEAREST), (x0, y0 + 16))
        draw.text((x0 + 4, y0), f"F13+{wname}", fill=(240, 210, 150, 255))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, format="PNG", optimize=True)


def bake(repo_root: Path, contact_sheet_path: Optional[Path] = None) -> dict:
    anchor_path = repo_root / "assets/sprites/player/catgirl_anchor_96.png"
    body_out = repo_root / "assets/sprites/player/catgirl_body_96_sheet.png"
    weapon_out = repo_root / "assets/sprites/player/catgirl_weapons_96_sheet.png"
    meta_out = repo_root / "assets/sprites/player/catgirl_96_meta.json"

    source = Image.open(anchor_path).convert("RGBA")
    poses, head_offsets, hand_anchors = build_all_poses(source)

    body_sheet = Image.new("RGBA", (SHEET_COLS * CELL_W, SHEET_ROWS * CELL_H), (0, 0, 0, 0))
    for i, pose in enumerate(poses):
        c = i % SHEET_COLS
        r = i // SHEET_COLS
        body_sheet.paste(pose, (c * CELL_W, r * CELL_H))

    body_bytes = save_indexed_png(body_sheet, body_out)
    weapon_sheet = bake_weapon_sheet()
    weapon_bytes = save_indexed_png(weapon_sheet, weapon_out)

    if contact_sheet_path is not None:
        render_contact_sheet(poses, weapon_sheet, contact_sheet_path)

    meta = {
        "schema_version": "1.0.0",
        "character_id": "catgirl",
        "cell_size": [CELL_W, CELL_H],
        "pivot_in_cell": list(PIVOT_IN_CELL),
        "body_sheet": {
            "path": "assets/sprites/player/catgirl_body_96_sheet.png",
            "columns": SHEET_COLS,
            "rows": SHEET_ROWS,
            "pose_count": len(poses),
            "file_size_bytes": body_bytes,
        },
        "weapon_sheet": {
            "path": "assets/sprites/player/catgirl_weapons_96_sheet.png",
            "columns": 4,
            "rows": len(WEAPON_SLOTS),
            "weapon_rows": {name: idx for idx, name in enumerate(WEAPON_SLOTS)},
            "file_size_bytes": weapon_bytes,
        },
        "frames": [
            {
                "index": i,
                "col": i % SHEET_COLS,
                "row": i // SHEET_COLS,
                "rect": [(i % SHEET_COLS) * CELL_W, (i // SHEET_COLS) * CELL_H, CELL_W, CELL_H],
                "head_offset": list(head_offsets[i]),
                "hand_anchor": list(hand_anchors[i]),
            }
            for i in range(len(poses))
        ],
        "actions": ACTIONS,
    }
    meta_out.write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return meta


def main() -> None:
    parser = argparse.ArgumentParser(description="Bake 96x96 catgirl spritesheets and Godot metadata.")
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--contact-sheet", type=Path, default=None)
    args = parser.parse_args()
    meta = bake(args.repo_root, args.contact_sheet)
    print(
        f"Baked catgirl: body={meta['body_sheet']['file_size_bytes']} B, "
        f"weapons={meta['weapon_sheet']['file_size_bytes']} B, "
        f"poses={meta['body_sheet']['pose_count']}"
    )


if __name__ == "__main__":
    main()
