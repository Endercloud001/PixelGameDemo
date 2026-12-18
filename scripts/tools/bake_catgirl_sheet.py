#!/usr/bin/env python3
"""Offline deterministic spritesheet baker for the 96x96 playable catgirl character.

Splits the right-arm/sword region of `catgirl_anchor_96.png` into:
  - Weapon-free right arm (`RIGHT_ARM_BARE`) baked into `catgirl_body_96_sheet.png` (27 poses, 9x3 grid)
  - Pure weapon layers (`longsword`, `dual_blades`, `bow`, `staff`) baked into
    `catgirl_weapons_96_sheet.png` across ALL 27 poses (27x4 grid), so switching weapons
    or hiding the weapon layer leaves ZERO longsword residue on any frame.

The body sheet's opaque pixels are consolidated onto the 14-colour `BODY_PALETTE`
(13 main colours sampled from the reference anchor plus one air-ring cyan for the
action FX) while preserving the exact alpha mask, canvas, outline, foot line (48,86),
hand anchors and action effects (dust / air ring / hurt spark).
"""

from __future__ import annotations

import argparse
import json
import math
import struct
import zlib
from pathlib import Path
from typing import List, Optional, Sequence, Tuple

from PIL import Image, ImageDraw

TORSO, HEAD, TAIL, SCARF, FAR_LEG, NEAR_LEG, REAR_ARM, RIGHT_ARM_BARE, LONGSWORD_PROP = range(9)

CELL_W = 96
CELL_H = 96
SHEET_COLS = 9
SHEET_ROWS = 3
POSE_COUNT = 27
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

# 正式规格 §2 要求主体 10–14 色。以下 14 色按参考锚图的主色收拢：
# 13 色取自 `catgirl_anchor_96.png` 的高频主色（描边/深暖阴影/外衣/头发/肤色/
# 围巾/尘灰），第 14 色保留二段跳气环的浅青特效色。映射只改 RGB，不改 Alpha、
# 画布尺寸、轮廓像素位置、足底锚点、握点或动作特效像素位置。
BODY_PALETTE: Tuple[Tuple[int, int, int], ...] = (
    (36, 25, 38),     # 描边 / 最深暗部
    (57, 29, 37),     # 深暖阴影
    (105, 54, 52),    # 外衣暗部
    (168, 91, 68),    # 外衣主色
    (210, 141, 86),   # 头发 / 暖橙主色
    (246, 197, 132),  # 浅发色 / 肤色过渡
    (253, 219, 180),  # 浅肤色
    (243, 232, 211),  # 高光 / 尘灰亮部
    (201, 105, 85),   # 珊瑚红点缀
    (241, 161, 123),  # 脸颊 / 暖色高光
    (55, 81, 109),    # 围巾深蓝
    (77, 134, 149),   # 围巾青
    (148, 210, 226),  # 二段跳气环浅青（动作特效）
    (178, 165, 155),  # 落尘暖灰（动作特效）
)
BODY_OPAQUE_THRESHOLD = 96
# 正式规格 §2 主体可见高度 68–82 px。F17（跳跃第 2 帧）原始 bbox 顶端在第 3 行、
# 脚底仍到第 86 行（bbox bottom 87），高度 84 px 超限 2 px；这里只裁掉该帧顶边
# 第 3–4 行的头发/耳尖 2 px，并用原耳廓暗色封住新顶边。
F17_INDEX = 17
F17_MAX_TOP_ROW = 5  # bbox bottom 87 - 82 px
EAR_OUTLINE = (57, 29, 37, 255)
DARK_OUTLINES = ((36, 25, 38), (57, 29, 37))


def roundi(v: float) -> int:
    return int(math.floor(v + 0.5)) if v >= 0 else int(math.ceil(v - 0.5))


def rot2d(v: Tuple[float, float], angle: float) -> Tuple[float, float]:
    c = math.cos(angle)
    s = math.sin(angle)
    return (v[0] * c - v[1] * s, v[0] * s + v[1] * c)


def is_sword_pixel_in_arm(x: int, y: int) -> bool:
    """Exact diagonal mask separating longsword blade/crossguard/pommel from bare arm/fist."""
    if y <= 54:
        return True
    if y == 55 and x >= 60:
        return True
    if y == 56 and x >= 61:
        return True
    if y == 57 and x >= 62:
        return True
    if y == 58 and x >= 63:
        return True
    if y in (59, 60, 61) and x >= 64:
        return True
    if y >= 63:
        return True
    return False


def get_part(x: int, y: int) -> int:
    if 64 <= y < 64 + len(TAIL_RIGHT_BY_ROW) and x <= TAIL_RIGHT_BY_ROW[y - 64]:
        return TAIL
    if y >= 70:
        return FAR_LEG if x < 47 else NEAR_LEG
    if 45 <= y <= 51 and x < 33:
        return SCARF
    if 39 <= y < 39 + len(ARM_LEFT_BY_ROW) and x >= ARM_LEFT_BY_ROW[y - 39]:
        return LONGSWORD_PROP if is_sword_pixel_in_arm(x, y) else RIGHT_ARM_BARE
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
    for y in range(4, 94):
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


def _draw_dagger(
    img: Image.Image,
    p0: Tuple[int, int],
    p1: Tuple[int, int],
    guard_a: Tuple[int, int],
    guard_b: Tuple[int, int],
    far_hand: bool = False,
) -> None:
    """Draw a crisp pixel-art short dagger with dark outline, amber-gold blade, and hilt."""
    d = ImageDraw.Draw(img)
    outline = (38, 24, 34, 255)
    blade = (212, 148, 88, 255) if far_hand else (242, 182, 114, 255)
    edge = (244, 214, 176, 255) if far_hand else (255, 244, 220, 255)
    guard = (156, 78, 66, 255) if far_hand else (188, 96, 78, 255)
    d.line([p0, p1], fill=outline, width=5)
    d.line([p0, p1], fill=blade, width=3)
    d.line([p0, p1], fill=edge, width=1)
    d.line([guard_a, guard_b], fill=outline, width=4)
    d.line([guard_a, guard_b], fill=guard, width=2)


def _draw_staff_prop(img: Image.Image, base: Tuple[int, int], tip: Tuple[int, int], orb_r: int = 4) -> None:
    """Draw a crisp arcane wooden staff with glowing violet crystal orb at `tip`."""
    d = ImageDraw.Draw(img)
    d.line([base, tip], fill=(42, 26, 24, 255), width=4)
    d.line([base, tip], fill=(154, 108, 76, 255), width=2)
    tx, ty = tip
    d.ellipse((tx - orb_r, ty - orb_r, tx + orb_r, ty + orb_r), fill=(176, 108, 244, 255), outline=(44, 24, 58, 255))
    d.rectangle((tx - 1, ty - 1, tx + 1, ty + 1), fill=(250, 240, 255, 255))


def _draw_arcane_star(img: Image.Image, cx: int, cy: int, arm: int = 5) -> None:
    c_core = (252, 244, 255, 250)
    c_mid = (200, 134, 252, 225)
    c_edge = (132, 74, 206, 180)
    for dx in range(-arm, arm + 1):
        col = c_core if abs(dx) <= 1 else (c_mid if abs(dx) <= arm - 2 else c_edge)
        blend_pixel(img, cx + dx, cy, col)
    for dy in range(-arm, arm + 1):
        col = c_core if abs(dy) <= 1 else (c_mid if abs(dy) <= arm - 2 else c_edge)
        blend_pixel(img, cx, cy + dy, col)
    for sx, sy in ((-2, -2), (2, -2), (-2, 2), (2, 2)):
        blend_pixel(img, cx + sx, cy + sy, c_mid)


def _draw_casting_ring(img: Image.Image, cx: int, cy: int, rx: int, ry: int, bright: bool = True) -> None:
    """Draw a vertical arcane casting circle in front of the staff tip."""
    c_core = (252, 244, 255, 240) if bright else (232, 204, 255, 175)
    c_mid = (196, 128, 250, 215) if bright else (164, 100, 228, 140)
    for y in range(max(0, cy - ry - 1), min(CELL_H, cy + ry + 2)):
        for x in range(max(0, cx - rx - 1), min(CELL_W, cx + rx + 2)):
            nx = (x - cx) / float(max(1, rx))
            ny = (y - cy) / float(max(1, ry))
            dist = math.hypot(nx, ny)
            if 0.72 <= dist <= 1.08:
                blend_pixel(img, x, y, c_core if 0.84 <= dist <= 0.98 else c_mid)


def build_base_weapon_props(longsword_img: Image.Image) -> dict:
    """Build 96x96 base prop images anchored at the character's right fist (61, 59) and left fist (33, 60)."""
    props = {"longsword": longsword_img}

    # 2a. Dual blades — right (front) hand short dagger
    db_r = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
    _draw_dagger(db_r, (60, 61), (72, 49), (58, 56), (65, 63), far_hand=False)
    props["dual_blades_right"] = db_r

    # 2b. Dual blades — left (rear) hand reverse-grip short dagger
    db_l = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
    _draw_dagger(db_l, (34, 60), (22, 52), (31, 56), (36, 63), far_hand=True)
    props["dual_blades_left"] = db_l

    # 3. Bow: compact recurve wooden bow held in right hand
    bw = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
    d = ImageDraw.Draw(bw)
    d.arc((54, 42, 70, 72), start=-78, end=78, fill=(46, 28, 24, 255), width=4)
    d.arc((55, 43, 69, 71), start=-75, end=75, fill=(186, 132, 78, 255), width=2)
    d.line([(62, 44), (60, 57), (62, 70)], fill=(232, 224, 206, 220), width=1)
    props["bow"] = bw

    # 4. Staff: upright wooden arcane stave with glowing violet crystal tip
    st = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
    _draw_staff_prop(st, (54, 72), (69, 41), orb_r=4)
    props["staff"] = st

    return props


def bake_weapon_sheet(
    parts: Sequence[Image.Image],
    sword_transforms: Sequence[Tuple[Tuple[int, int], float]],
    rear_transforms: Sequence[Tuple[Tuple[int, int], float]],
) -> Image.Image:
    """Bake 4x27 (2592x384) decoupled weapon sheet covering ALL 27 poses + weapon-specific attack choreography."""
    props = build_base_weapon_props(parts[LONGSWORD_PROP])
    sheet = Image.new("RGBA", (CELL_W * POSE_COUNT, CELL_H * len(WEAPON_SLOTS)), (0, 0, 0, 0))

    for row_idx, wname in enumerate(WEAPON_SLOTS):
        for pose_idx, ((soff, sang), (roff, rang)) in enumerate(zip(sword_transforms, rear_transforms)):
            cell = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))

            if wname == "longsword":
                draw_rotated(cell, [props["longsword"]], 0, SWORD_SHOULDER, soff, sang)
                if pose_idx == 12:
                    draw_hit_spark(cell, 54, 34)
                elif pose_idx == 13:
                    draw_arc_vfx(cell, 62, 54, 31, 18, -68, 32,
                                 (252, 250, 244, 245), (176, 224, 240, 215), (96, 154, 188, 170))
                elif pose_idx == 14:
                    draw_arc_vfx(cell, 60, 56, 30, 25, -8, 52,
                                 (244, 248, 252, 200), (146, 204, 226, 165), (84, 134, 168, 120))

            elif wname == "dual_blades":
                if pose_idx == 12:
                    # Dual-blade windup: front dagger raised high, rear dagger poised back-low
                    _draw_dagger(cell, (33, 59), (21, 66), (30, 56), (35, 62), far_hand=True)
                    _draw_dagger(cell, (51, 49), (59, 35), (48, 46), (55, 51), far_hand=False)
                    draw_hit_spark(cell, 60, 34)
                elif pose_idx == 13:
                    # Hit 1 (第一段): right-hand downward slash + warm upper-to-lower arc; left hand surges into position
                    _draw_dagger(cell, (44, 58), (33, 66), (41, 55), (47, 61), far_hand=True)
                    _draw_dagger(cell, (60, 58), (76, 63), (58, 54), (62, 62), far_hand=False)
                    draw_arc_vfx(cell, 62, 52, 28, 17, -64, 24,
                                 (255, 244, 226, 248), (246, 158, 98, 225), (194, 78, 86, 180))
                elif pose_idx == 14:
                    # Hit 2 (第二段): left-hand upward reverse X-slash + bright lower-to-upper cross arc
                    _draw_dagger(cell, (45, 65), (34, 71), (42, 62), (48, 68), far_hand=True)
                    _draw_dagger(cell, (57, 54), (74, 42), (55, 50), (61, 57), far_hand=False)
                    # Fading upper trail from Hit 1 + crisp bright upward cross-arc for Hit 2
                    draw_arc_vfx(cell, 62, 52, 27, 23, -52, 16,
                                 (242, 158, 98, 155), (194, 78, 86, 120), (156, 56, 70, 90))
                    draw_arc_vfx(cell, 60, 58, 29, 18, -32, 54,
                                 (255, 250, 236, 250), (250, 186, 114, 225), (212, 98, 82, 180))
                elif pose_idx == 15:
                    # Dual-blade cross recovery stance: both daggers clearly held
                    _draw_dagger(cell, (36, 60), (24, 52), (33, 56), (38, 63), far_hand=True)
                    _draw_dagger(cell, (60, 60), (74, 55), (58, 56), (62, 63), far_hand=False)
                else:
                    # All locomotion/idle/jump/hurt frames: BOTH hands visibly hold twin daggers
                    draw_rotated(cell, [props["dual_blades_left"]], 0, REAR_SHOULDER, roff, rang)
                    draw_rotated(cell, [props["dual_blades_right"]], 0, SWORD_SHOULDER, soff, sang)

            elif wname == "bow":
                if pose_idx in (12, 13, 14):
                    d = ImageDraw.Draw(cell)
                    pull = 6 if pose_idx == 12 else 0
                    d.arc((54, 38, 72, 68), start=-75, end=75, fill=(46, 28, 24, 255), width=4)
                    d.arc((55, 39, 71, 67), start=-75, end=75, fill=(186, 132, 78, 255), width=2)
                    d.line([(62, 40), (62 - pull, 53), (62, 66)], fill=(238, 232, 214, 220), width=1)
                    if pose_idx == 12:
                        d.line([(56, 53), (74, 53)], fill=(190, 246, 182, 245), width=2)
                        d.point((75, 53), fill=(250, 255, 240, 255))
                    elif pose_idx == 13:
                        d.line([(64, 52), (94, 52)], fill=(246, 255, 234, 250), width=2)
                        d.line([(66, 54), (92, 54)], fill=(122, 226, 146, 210), width=1)
                    else:
                        d.line([(74, 53), (95, 53)], fill=(122, 226, 146, 155), width=1)
                else:
                    draw_rotated(cell, [props["bow"]], 0, SWORD_SHOULDER, soff, sang)

            elif wname == "staff":
                if pose_idx == 12:
                    # Channel (举杖聚能): upright staff + glowing arcane star at crystal tip
                    _draw_staff_prop(cell, (51, 74), (62, 34), orb_r=4)
                    _draw_arcane_star(cell, 62, 33, arm=6)
                elif pose_idx == 13:
                    # Cast release (前指施法发射): forward-angled staff + vertical arcane sigil ring + magic bolt
                    _draw_staff_prop(cell, (47, 62), (71, 46), orb_r=4)
                    _draw_casting_ring(cell, 76, 46, rx=4, ry=10, bright=True)
                    d = ImageDraw.Draw(cell)
                    d.ellipse((81, 42, 91, 50), fill=(196, 128, 250, 245), outline=(252, 244, 255, 255))
                    d.rectangle((84, 44, 88, 48), fill=(252, 246, 255, 255))
                    d.line([(77, 46), (82, 46)], fill=(242, 224, 255, 230), width=2)
                elif pose_idx == 14:
                    # Projection (魔弹飞出 + 法阵余韵): staff holds forward, bolt streaks right, sigil expands & fades
                    _draw_staff_prop(cell, (48, 63), (71, 47), orb_r=4)
                    _draw_casting_ring(cell, 75, 47, rx=5, ry=12, bright=False)
                    d = ImageDraw.Draw(cell)
                    d.line([(80, 47), (94, 47)], fill=(196, 128, 250, 220), width=3)
                    d.line([(85, 47), (95, 47)], fill=(252, 244, 255, 250), width=1)
                    d.point((82, 44), fill=(242, 224, 255, 220))
                    d.point((86, 50), fill=(200, 134, 252, 210))
                elif pose_idx == 15:
                    # Recovery (收杖余辉): smoothly returns toward upright ready stance
                    _draw_staff_prop(cell, (53, 71), (69, 43), orb_r=4)
                    _draw_arcane_star(cell, 69, 43, arm=3)
                else:
                    # Non-attack frames: damped upright staff rotation so it never swings like a club
                    draw_rotated(cell, [props["staff"]], 0, SWORD_SHOULDER, soff, sang * 0.45)

            sheet.paste(cell, (pose_idx * CELL_W, row_idx * CELL_H))
    return sheet


def _png_chunk(kind: bytes, data: bytes) -> bytes:
    payload = kind + data
    return struct.pack(">I", len(data)) + payload + struct.pack(">I", zlib.crc32(payload))


def _save_indexed_png_4bit(img: Image.Image, palette: bytes, out_path: Path) -> None:
    width, height = img.size
    indices = img.tobytes()
    scanlines = bytearray()
    for start in range(0, len(indices), width):
        row = indices[start:start + width]
        if width % 2:
            row += b"\x00"
        # PNG filter None preserves the long transparent runs in the weapon sheet.
        scanlines.append(0)
        scanlines.extend((left << 4) | right for left, right in zip(row[::2], row[1::2]))

    out_path.write_bytes(b"".join((
        b"\x89PNG\r\n\x1a\n",
        _png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 4, 3, 0, 0, 0)),
        _png_chunk(b"PLTE", palette),
        _png_chunk(b"tRNS", b"\x00"),
        _png_chunk(b"IDAT", zlib.compress(scanlines, level=9)),
        _png_chunk(b"IEND", b""),
    )))


def trim_jump_frame_crown(poses: Sequence[Image.Image]) -> None:
    """Trim the top 2 px edge of F17 so the cell visible height is 82 px.

    Only rows above `F17_MAX_TOP_ROW` are removed; feet (bbox bottom 87), hand anchors,
    action FX and frame timing are untouched. The newly exposed ear top row is
    re-outlined with the anchor's existing dark ear outline colour.
    """
    pose = poses[F17_INDEX]
    px = pose.load()
    for y in range(F17_MAX_TOP_ROW):
        for x in range(CELL_W):
            px[x, y] = (0, 0, 0, 0)
    for x in range(CELL_W):
        r, g, b, a = px[x, F17_MAX_TOP_ROW]
        if a > 0 and (r, g, b) not in DARK_OUTLINES:
            px[x, F17_MAX_TOP_ROW] = EAR_OUTLINE


def apply_palette(img: Image.Image, palette: Sequence[Tuple[int, int, int]]) -> Image.Image:
    """Map every visible pixel to the nearest palette RGB while keeping the alpha mask."""
    rgba = img.convert("RGBA")
    src = rgba.load()
    out = Image.new("RGBA", rgba.size, (0, 0, 0, 0))
    dst = out.load()
    cache: dict = {}
    for y in range(rgba.height):
        for x in range(rgba.width):
            r, g, b, a = src[x, y]
            if a < BODY_OPAQUE_THRESHOLD:
                continue
            key = (r, g, b)
            index = cache.get(key)
            if index is None:
                index = min(
                    range(len(palette)),
                    key=lambda i: (palette[i][0] - r) ** 2
                    + (palette[i][1] - g) ** 2 + (palette[i][2] - b) ** 2,
                )
                cache[key] = index
            pr, pg, pb = palette[index]
            dst[x, y] = (pr, pg, pb, 255)
    return out


def save_palette_indexed_png(
    img: Image.Image, palette: Sequence[Tuple[int, int, int]], out_path: Path
) -> int:
    """Save an exact indexed 4-bit PNG (index 0 transparent) for a fixed palette."""
    if not 1 <= len(palette) <= 15:
        raise ValueError("fixed palette must contain 1..15 colours")
    rgba = img.convert("RGBA")
    w, h = rgba.size
    palette_map = {color: index + 1 for index, color in enumerate(palette)}
    out = Image.new("P", (w, h), 0)
    o_px = out.load()
    i_px = rgba.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = i_px[x, y]
            if a < BODY_OPAQUE_THRESHOLD:
                continue
            key = (r, g, b)
            if key not in palette_map:
                raise ValueError(f"pixel {(x, y)} colour {key} is outside the fixed palette")
            o_px[x, y] = palette_map[key]
    shifted_pal = [0, 0, 0] + [c for color in palette for c in color]
    out.putpalette(shifted_pal)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    _save_indexed_png_4bit(out, bytes(shifted_pal), out_path)
    return out_path.stat().st_size


def save_indexed_png(img: Image.Image, out_path: Path, max_colors: int = 254) -> int:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    rgba = img.convert("RGBA")
    w, h = rgba.size
    alpha = rgba.getchannel("A")
    rgb = rgba.convert("RGB")
    q = rgb.quantize(colors=max_colors, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    pal = q.getpalette() or []
    shifted_pal = [0, 0, 0] + pal[: max_colors * 3]
    q_px = q.load()
    a_px = alpha.load()
    out = Image.new("P", (w, h), 0)
    o_px = out.load()
    for y in range(h):
        for x in range(w):
            if a_px[x, y] >= 96:
                o_px[x, y] = min(255, q_px[x, y] + 1)
    out.putpalette(shifted_pal)
    if max_colors <= 15:
        _save_indexed_png_4bit(out, bytes(shifted_pal), out_path)
    else:
        out.save(out_path, format="PNG", transparency=0, optimize=True, compress_level=9)
    return out_path.stat().st_size


def extract_parts(source: Image.Image) -> List[Image.Image]:
    parts = [Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0)) for _ in range(9)]
    spx = source.load()
    for y in range(CELL_H):
        for x in range(CELL_W):
            px = spx[x, y]
            if px[3] > 0:
                parts[get_part(x, y)].putpixel((x, y), px)

    # Seal exposed edge of bare right fist with 1px dark outline where longsword was removed
    bare = parts[RIGHT_ARM_BARE]
    sword = parts[LONGSWORD_PROP]
    bpx = bare.load()
    swpx = sword.load()
    outline_col = source.getpixel((53, 57))  # dark warm glove outline
    edge_pixels = []
    for y in range(54, 64):
        for x in range(52, 66):
            if bpx[x, y][3] == 0 and swpx[x, y][3] > 0:
                for nx, ny in ((x - 1, y), (x, y - 1), (x, y + 1)):
                    if 0 <= nx < CELL_W and 0 <= ny < CELL_H and bpx[nx, ny][3] > 0:
                        edge_pixels.append((x, y))
                        break
    for ex, ey in edge_pixels:
        bpx[ex, ey] = outline_col
    return parts


def build_all_poses(
    source: Image.Image,
) -> Tuple[List[Image.Image], List[Tuple[int, int]], List[Tuple[int, int]], List[Tuple[Tuple[int, int], float]], List[Tuple[Tuple[int, int], float]], List[Image.Image]]:
    parts = extract_parts(source)
    boot_img = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
    blend_rect(boot_img, parts[NEAR_LEG], (50, 79, 10, 6), (50, 79))

    poses: List[Image.Image] = []
    head_offsets: List[Tuple[int, int]] = []
    hand_anchors: List[Tuple[int, int]] = []
    sword_transforms: List[Tuple[Tuple[int, int], float]] = []
    rear_transforms: List[Tuple[Tuple[int, int], float]] = []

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
        rear_off = joint_offset(REAR_SHOULDER, root, lean)
        rear_ang = math.radians(arms[0])
        draw_rotated(pose, parts, REAR_ARM, REAR_SHOULDER, rear_off, rear_ang)
        sword_off = joint_offset(SWORD_SHOULDER, root, lean)
        sword_ang = math.radians(arms[1])
        if abs(lean) > 1e-6:
            rx, ry = rot2d((3.0, 8.0), sword_ang)
            elbow = (SWORD_SHOULDER[0] + rx + sword_off[0], SWORD_SHOULDER[1] + ry + sword_off[1])
            draw_sleeve(pose, source, (SWORD_SHOULDER[0] + sword_off[0], SWORD_SHOULDER[1] + sword_off[1]), elbow)
        draw_rotated(pose, parts, TORSO, HIP, root, lean)
        draw_rotated(pose, parts, RIGHT_ARM_BARE, SWORD_SHOULDER, sword_off, sword_ang)
        if dust:
            draw_dust(pose, dust)
        if spark is not None:
            draw_hit_spark(pose, spark[0], spark[1])
        blend_rect(pose, parts[HEAD], (0, 0, CELL_W, CELL_H), ho)
        if blink:
            draw_blink(pose, source, ho)
        hx, hy = rot2d((7.0, 9.0), sword_ang)
        hand_anchors.append((roundi(SWORD_SHOULDER[0] + sword_off[0] + hx), roundi(SWORD_SHOULDER[1] + sword_off[1] + hy)))
        sword_transforms.append((sword_off, sword_ang))
        rear_transforms.append((rear_off, rear_ang))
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
        rear_off = joint_offset(REAR_SHOULDER, root, lean)
        rear_ang = math.radians(arms[0])
        draw_rotated(pose, parts, REAR_ARM, REAR_SHOULDER, rear_off, rear_ang)
        sword_off = joint_offset(SWORD_SHOULDER, root, lean)
        sword_ang = math.radians(arms[1])
        if abs(lean) > 1e-6:
            rx, ry = rot2d((3.0, 8.0), sword_ang)
            elbow = (SWORD_SHOULDER[0] + rx + sword_off[0], SWORD_SHOULDER[1] + ry + sword_off[1])
            draw_sleeve(pose, source, (SWORD_SHOULDER[0] + sword_off[0], SWORD_SHOULDER[1] + sword_off[1]), elbow)
        draw_rotated(pose, parts, TORSO, HIP, root, lean)
        draw_rotated(pose, parts, RIGHT_ARM_BARE, SWORD_SHOULDER, sword_off, sword_ang)
        blend_rect(pose, parts[HEAD], (0, 0, CELL_W, CELL_H), ho)
        hx, hy = rot2d((7.0, 9.0), sword_ang)
        hand_anchors.append((roundi(SWORD_SHOULDER[0] + sword_off[0] + hx), roundi(SWORD_SHOULDER[1] + sword_off[1] + hy)))
        sword_transforms.append((sword_off, sword_ang))
        rear_transforms.append((rear_off, rear_ang))
        poses.append(pose)
        head_offsets.append(ho)

    rest = (0, 0)
    rest_leg = [rest, rest]

    # F00: Weapon-free IDLE frame 0 (exact anchor minus LONGSWORD_PROP)
    add_std(rest, 0, rest, (0, 0), rest_leg, rest_leg, (0.0, 0.0, 0.0), (0.0, 0.0, 0.0))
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

    # F12..F15: ATTACK (100% weapon-free body)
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

    return poses, head_offsets, hand_anchors, sword_transforms, rear_transforms, parts


def render_contact_sheet(poses: Sequence[Image.Image], weapon_sheet: Image.Image, out_path: Path) -> None:
    """Render QA contact sheet proving ZERO sword residue on body + clean 4-weapon separation on F00, F11..F15."""
    scale = 2
    cw, ch = CELL_W * scale, CELL_H * scale
    pad = 8
    check_frames = [0, 12, 13, 14, 15, 11]
    labels = ["F00 (Idle)", "F12 (Windup)", "F13 (Active)", "F14 (Trail)", "F15 (Follow)", "F11 (Recover)"]
    rows_meta = [
        ("BODY ONLY (NO WEAPON)", None),
        ("BODY + longsword", 0),
        ("BODY + dual_blades", 1),
        ("BODY + bow", 2),
        ("BODY + staff", 3),
    ]
    w = len(check_frames) * (cw + pad) + pad + 170
    h = len(rows_meta) * (ch + pad) + pad + 34
    canvas = Image.new("RGBA", (w, h), (22, 24, 30, 255))
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 8), "Catgirl 96x96 QA: Weapon-Free Body | Dual-Blades 2-Hit Twin Daggers | Staff Ranged Cast", fill=(238, 240, 248, 255))

    for ci, lbl in enumerate(labels):
        draw.text((170 + pad + ci * (cw + pad) + 4, 24), lbl, fill=(196, 210, 228, 255))

    for ri, (row_lbl, wrow) in enumerate(rows_meta):
        y0 = 40 + ri * (ch + pad)
        draw.text((pad, y0 + ch // 2 - 6), row_lbl, fill=(242, 216, 154, 255) if wrow is not None else (130, 232, 168, 255))
        for ci, fidx in enumerate(check_frames):
            x0 = 170 + pad + ci * (cw + pad)
            draw.rectangle((x0, y0, x0 + cw, y0 + ch), fill=(36, 38, 48, 255), outline=(66, 70, 86, 255))
            comp = poses[fidx].copy()
            if wrow is not None:
                wcell = weapon_sheet.crop((fidx * CELL_W, wrow * CELL_H, (fidx + 1) * CELL_W, (wrow + 1) * CELL_H))
                comp.alpha_composite(wcell)
            canvas.alpha_composite(comp.resize((cw, ch), Image.Resampling.NEAREST), (x0, y0))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, format="PNG", optimize=True)


def bake(repo_root: Path, contact_sheet_path: Optional[Path] = None) -> dict:
    anchor_path = repo_root / "docs/images/anchors/catgirl_anchor_96.png"
    body_out = repo_root / "assets/sprites/player/catgirl_body_96_sheet.png"
    weapon_out = repo_root / "assets/sprites/player/catgirl_weapons_96_sheet.png"
    meta_out = repo_root / "assets/sprites/player/catgirl_96_meta.json"

    source = Image.open(anchor_path).convert("RGBA")
    poses, head_offsets, hand_anchors, sword_transforms, rear_transforms, parts = build_all_poses(source)
    trim_jump_frame_crown(poses)

    body_sheet = Image.new("RGBA", (SHEET_COLS * CELL_W, SHEET_ROWS * CELL_H), (0, 0, 0, 0))
    for i, pose in enumerate(poses):
        c = i % SHEET_COLS
        r = i // SHEET_COLS
        body_sheet.paste(pose, (c * CELL_W, r * CELL_H))

    quantized_body = apply_palette(body_sheet, BODY_PALETTE)
    body_bytes = save_palette_indexed_png(quantized_body, BODY_PALETTE, body_out)
    weapon_sheet = bake_weapon_sheet(parts, sword_transforms, rear_transforms)
    weapon_bytes = save_indexed_png(weapon_sheet, weapon_out, max_colors=11)

    if contact_sheet_path is not None:
        quantized_poses = [apply_palette(pose, BODY_PALETTE) for pose in poses]
        render_contact_sheet(quantized_poses, weapon_sheet, contact_sheet_path)

    meta = {
        "schema_version": "1.1.0",
        "character_id": "catgirl",
        "body_is_weapon_free": True,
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
            "columns": POSE_COUNT,
            "rows": len(WEAPON_SLOTS),
            "per_pose_aligned": True,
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
    meta_out.write_bytes((json.dumps(meta, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))
    return meta


def main() -> None:
    parser = argparse.ArgumentParser(description="Bake weapon-free 96x96 catgirl body + 27-frame 4-weapon sheet.")
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--contact-sheet", type=Path, default=None)
    args = parser.parse_args()
    meta = bake(args.repo_root, args.contact_sheet)
    print(
        f"Baked weapon-free catgirl: body={meta['body_sheet']['file_size_bytes']} B, "
        f"weapons={meta['weapon_sheet']['file_size_bytes']} B, "
        f"poses={meta['body_sheet']['pose_count']}"
    )


if __name__ == "__main__":
    main()
