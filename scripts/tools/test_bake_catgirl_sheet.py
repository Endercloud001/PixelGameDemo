#!/usr/bin/env python3
"""Automated regression tests for the weapon-free 96x96 catgirl baker and 4-weapon separation."""

from __future__ import annotations

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_catgirl_sheet as baker

REPO_ROOT = Path(__file__).resolve().parents[2]


def _raw_sheet(source: Image.Image, disable_effects: bool = False, trim: bool = True) -> Image.Image:
    """Render the pre-quantization body sheet from the anchor, optionally without FX/trim."""
    saved = (baker.draw_dust, baker.draw_air_ring, baker.draw_hit_spark)
    if disable_effects:
        baker.draw_dust = lambda *args, **kwargs: None
        baker.draw_air_ring = lambda *args, **kwargs: None
        baker.draw_hit_spark = lambda *args, **kwargs: None
    try:
        poses, _, _, _, _, _ = baker.build_all_poses(source)
    finally:
        baker.draw_dust, baker.draw_air_ring, baker.draw_hit_spark = saved
    if trim:
        baker.trim_jump_frame_crown(poses)
    sheet = Image.new(
        "RGBA", (baker.SHEET_COLS * baker.CELL_W, baker.SHEET_ROWS * baker.CELL_H), (0, 0, 0, 0)
    )
    for index, pose in enumerate(poses):
        sheet.paste(pose, ((index % baker.SHEET_COLS) * baker.CELL_W,
                           (index // baker.SHEET_COLS) * baker.CELL_H))
    return sheet


class TestBakeCatgirlSheet(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = json.loads((REPO_ROOT / "data/art_spec.json").read_text(encoding="utf-8"))
        output = tempfile.TemporaryDirectory()
        cls.addClassCleanup(output.cleanup)
        cls.output_root = Path(output.name)
        anchor = Path("docs/images/anchors/catgirl_anchor_96.png")
        (cls.output_root / anchor.parent).mkdir(parents=True)
        shutil.copyfile(REPO_ROOT / anchor, cls.output_root / anchor)
        cls.meta = baker.bake(cls.output_root)
        cls.source = Image.open(REPO_ROOT / anchor).convert("RGBA")
        cls.body_sheet = Image.open(cls.output_root / cls.meta["body_sheet"]["path"]).convert("RGBA")
        cls.weapon_sheet = Image.open(cls.output_root / cls.meta["weapon_sheet"]["path"]).convert("RGBA")
        cls.raw_sheet = _raw_sheet(cls.source)
        cls.raw_no_fx_sheet = _raw_sheet(cls.source, disable_effects=True)
        cls.raw_untrimmed_sheet = _raw_sheet(cls.source, trim=False)

    def test_pose_count_and_dimensions(self) -> None:
        self.assertTrue(self.meta["body_is_weapon_free"])
        self.assertEqual(self.meta["body_sheet"]["pose_count"], 27)
        self.assertEqual(self.body_sheet.size, (9 * 96, 3 * 96))
        self.assertEqual(self.weapon_sheet.size, (27 * 96, 4 * 96))
        self.assertEqual(self.meta["cell_size"], [96, 96])
        self.assertEqual(self.meta["pivot_in_cell"], [48, 86])

    def test_apk_byte_budget(self) -> None:
        tier = self.spec["canvas_tiers"]["playable_character"]
        body_bytes = (self.output_root / self.meta["body_sheet"]["path"]).stat().st_size
        weapon_bytes = (self.output_root / self.meta["weapon_sheet"]["path"]).stat().st_size
        self.assertLessEqual(body_bytes, tier["max_bytes_body_sheet"])
        self.assertLessEqual(weapon_bytes, tier["max_bytes_weapon_sheet"])

    def test_body_palette_is_10_to_14_colors_and_binary_alpha(self) -> None:
        raw = self.body_sheet.tobytes()
        colors = set()
        semi_transparent = 0
        visible = 0
        for index in range(0, len(raw), 4):
            r, g, b, a = raw[index], raw[index + 1], raw[index + 2], raw[index + 3]
            if a == 0:
                continue
            visible += 1
            if a < 255:
                semi_transparent += 1
            colors.add((r, g, b))
        self.assertGreater(visible, 0)
        self.assertEqual(semi_transparent, 0)
        self.assertGreaterEqual(len(colors), 10)
        self.assertLessEqual(len(colors), 14)
        self.assertTrue(colors.issubset(set(baker.BODY_PALETTE)))
        # 1 px dark outline is the dominant palette entry and must stay represented.
        self.assertIn((36, 25, 38), colors)

    def test_palette_revision_preserves_canvas_alpha_foot_and_grip(self) -> None:
        raw_alpha = self.raw_sheet.getchannel("A").tobytes()
        body_alpha = self.body_sheet.getchannel("A").tobytes()
        raw_mask = bytes(1 if value >= baker.BODY_OPAQUE_THRESHOLD else 0 for value in raw_alpha)
        body_mask = bytes(1 if value > 0 else 0 for value in body_alpha)
        self.assertEqual(raw_mask, body_mask)
        # Palette mapping is the only change: same RGBA geometry, nearest palette colours.
        self.assertEqual(
            baker.apply_palette(self.raw_sheet, baker.BODY_PALETTE).tobytes(),
            self.body_sheet.tobytes(),
        )
        for frame in self.meta["frames"]:
            x, y, w, h = frame["rect"]
            raw_cell = self.raw_sheet.crop((x, y, x + w, y + h))
            cell = self.body_sheet.crop((x, y, x + w, y + h))
            self.assertEqual(raw_cell.getbbox(), cell.getbbox())
            self.assertLessEqual(cell.getbbox()[3], 96)
            self.assertEqual(len(frame["hand_anchor"]), 2)

    def test_visible_height_stays_within_68_to_82_px_for_all_27_frames(self) -> None:
        heights = []
        for frame in self.meta["frames"]:
            x, y, w, h = frame["rect"]
            bbox = self.body_sheet.crop((x, y, x + w, y + h)).getbbox()
            self.assertIsNotNone(bbox)
            heights.append(bbox[3] - bbox[1])
        self.assertEqual(len(heights), 27)
        self.assertTrue(all(68 <= height <= 82 for height in heights), heights)
        self.assertEqual(heights[17], 82)
        self.assertEqual(self.meta["pivot_in_cell"], [48, 86])
        self.assertEqual(
            self.meta["actions"]["jump"]["cues"],
            [[16, 3], [17, 7], [18, 6], [19, 8], [20, 5], [21, 4]],
        )

    def test_f17_edge_trim_only_touches_top_two_rows_and_keeps_feet_grip_and_fx(self) -> None:
        rect = (768, 96, 864, 192)
        untrimmed = self.raw_untrimmed_sheet.crop(rect)
        delivered = self.body_sheet.crop(rect)
        self.assertEqual(untrimmed.getbbox(), (14, 3, 72, 87))
        self.assertEqual(delivered.getbbox(), (14, 5, 72, 87))
        self.assertEqual(self.raw_no_fx_sheet.crop(rect).tobytes(), self.raw_sheet.crop(rect).tobytes())
        raw_alpha = untrimmed.getchannel("A").tobytes()
        delivered_alpha = delivered.getchannel("A").tobytes()
        for y in range(96):
            for x in range(96):
                index = y * 96 + x
                if y < baker.F17_MAX_TOP_ROW:
                    self.assertEqual(delivered_alpha[index], 0)
                elif y > baker.F17_MAX_TOP_ROW:
                    self.assertEqual(
                        delivered_alpha[index],
                        255 if raw_alpha[index] >= baker.BODY_OPAQUE_THRESHOLD else 0,
                    )
        # Newly exposed top row is sealed with the existing dark ear outline colours.
        px = delivered.load()
        for x in range(96):
            r, g, b, a = px[x, baker.F17_MAX_TOP_ROW]
            if a > 0:
                self.assertIn((r, g, b), baker.DARK_OUTLINES)
        # F17 grip/pivot metadata stay unchanged; F18 air-ring FX is untouched.
        self.assertEqual(self.meta["frames"][17]["hand_anchor"], [58, 58])
        self.assertEqual(self.meta["frames"][17]["head_offset"], [5, -6])
        self.assertEqual(self.meta["pivot_in_cell"], [48, 86])
        f18_rect = (0, 192, 96, 288)
        self.assertNotEqual(self.raw_sheet.crop(f18_rect).tobytes(),
                            self.raw_no_fx_sheet.crop(f18_rect).tobytes())
        f18_alpha = self.raw_sheet.crop(f18_rect).getchannel("A").tobytes()
        f18_delivered_alpha = self.body_sheet.crop(f18_rect).getchannel("A").tobytes()
        self.assertEqual(f18_delivered_alpha,
                         bytes(255 if value >= baker.BODY_OPAQUE_THRESHOLD else 0 for value in f18_alpha))

    def test_action_effects_pixels_are_retained(self) -> None:
        raw_full = self.raw_sheet.getchannel("A").tobytes()
        raw_no_fx = self.raw_no_fx_sheet.getchannel("A").tobytes()
        body_alpha = self.body_sheet.getchannel("A").tobytes()
        effect_only_pixels = 0
        for full_value, no_fx_value, body_value in zip(raw_full, raw_no_fx, body_alpha):
            if full_value >= baker.BODY_OPAQUE_THRESHOLD and no_fx_value < baker.BODY_OPAQUE_THRESHOLD:
                effect_only_pixels += 1
                self.assertGreater(body_value, 0)
        # Dust puffs, double-jump air ring and hurt spark add opaque silhouette pixels.
        self.assertGreaterEqual(effect_only_pixels, 250)

    def test_baked_weapon_png_matches_delivered_rgba_pixels(self) -> None:
        with Image.open(REPO_ROOT / self.meta["weapon_sheet"]["path"]) as delivered:
            self.assertEqual(self.weapon_sheet.size, delivered.size)
            self.assertEqual(self.weapon_sheet.tobytes(), delivered.convert("RGBA").tobytes())

    def test_body_sheet_pixels_match_delivered_after_palette_revision(self) -> None:
        with Image.open(REPO_ROOT / self.meta["body_sheet"]["path"]) as delivered:
            self.assertEqual(self.body_sheet.size, delivered.size)
            self.assertEqual(self.body_sheet.tobytes(), delivered.convert("RGBA").tobytes())

    def test_all_27_poses_distinct(self) -> None:
        hashes = set()
        for f in self.meta["frames"]:
            x, y, w, h = f["rect"]
            crop = self.body_sheet.crop((x, y, x + w, y + h))
            hashes.add(crop.tobytes())
        self.assertEqual(len(hashes), 27)

    def test_body_sheet_has_zero_sword_residue(self) -> None:
        # On F00 (idle) and F11 (recovery), the upper-right blade zone (x=66..80, y=39..54) MUST be completely transparent!
        for fidx in (0, 11):
            fx, fy, fw, fh = self.meta["frames"][fidx]["rect"]
            cell = self.body_sheet.crop((fx, fy, fx + fw, fy + fh))
            blade_zone = cell.crop((67, 39, 82, 54))
            self.assertIsNone(
                blade_zone.getbbox(),
                f"Body frame F{fidx:02d} still has sword blade residue in upper-right blade zone!",
            )
        # On F12 (attack windup), sword pointed straight up above right shoulder (x=54..66, y=14..32) must be empty on body!
        fx, fy, fw, fh = self.meta["frames"][12]["rect"]
        f12_cell = self.body_sheet.crop((fx, fy, fx + fw, fy + fh))
        self.assertIsNone(f12_cell.crop((64, 18, 80, 44)).getbbox(), "Body F12 still has sword residue!")

    def test_head_integrity_preserved(self) -> None:
        poses, head_offsets, _, _, _, _ = baker.build_all_poses(self.source)
        spx = self.source.load()
        hx, hy, hw, hh = baker.HEAD_RECT
        ex, ey, ew, eh = baker.EYES_RECT
        for idx, pose in enumerate(poses):
            ppx = pose.load()
            ox, oy = head_offsets[idx]
            for y in range(hy, hy + hh):
                for x in range(hx, hx + hw):
                    orig = spx[x, y]
                    if orig[3] == 0:
                        continue
                    if idx == 2 and ex <= x < ex + ew and ey <= y < ey + eh:
                        continue
                    self.assertEqual(
                        ppx[x + ox, y + oy],
                        orig,
                        f"Pose F{idx:02d} modified HEAD pixel at ({x},{y})",
                    )

    def test_all_four_weapons_non_empty_across_all_27_frames(self) -> None:
        for row_idx, wname in enumerate(baker.WEAPON_SLOTS):
            for fidx in range(27):
                cell = self.weapon_sheet.crop((fidx * 96, row_idx * 96, (fidx + 1) * 96, (row_idx + 1) * 96))
                self.assertIsNotNone(cell.getbbox(), f"Weapon {wname} frame F{fidx:02d} is empty")

    def test_dual_blades_has_both_left_and_right_hand_daggers(self) -> None:
        # Row 1 = dual_blades, col 0 = F00 (Idle)
        cell = self.weapon_sheet.crop((0, 96, 96, 192))
        px = cell.load()
        left_pixels = sum(1 for y in range(96) for x in range(16, 37) if px[x, y][3] > 0)
        right_pixels = sum(1 for y in range(96) for x in range(58, 78) if px[x, y][3] > 0)
        self.assertGreater(left_pixels, 20, "dual_blades F00 缺少左手副刃像素")
        self.assertGreater(right_pixels, 20, "dual_blades F00 缺少右手主刃像素")

    def test_staff_attack_casts_forward_without_melee_downswing(self) -> None:
        # Row 3 = staff, col 13 = F13 (Cast release)
        cell = self.weapon_sheet.crop((13 * 96, 3 * 96, 14 * 96, 4 * 96))
        px = cell.load()
        cast_forward = sum(1 for y in range(34, 58) for x in range(74, 95) if px[x, y][3] > 0)
        low_swing = sum(1 for y in range(70, 96) for x in range(96) if px[x, y][3] > 0)
        self.assertGreater(cast_forward, 30, "staff F13 缺少前指法阵与魔弹像素")
        self.assertEqual(low_swing, 0, "staff F13 不得出现低位近战抡杖像素")


if __name__ == "__main__":
    unittest.main()
