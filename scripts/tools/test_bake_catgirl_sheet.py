#!/usr/bin/env python3
"""Automated regression tests for the weapon-free 96x96 catgirl baker and 4-weapon separation."""

from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_catgirl_sheet as baker

REPO_ROOT = Path(__file__).resolve().parents[2]


class TestBakeCatgirlSheet(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = json.loads((REPO_ROOT / "data/art_spec.json").read_text(encoding="utf-8"))
        cls.meta = baker.bake(REPO_ROOT)
        cls.source = Image.open(REPO_ROOT / "assets/sprites/player/catgirl_anchor_96.png").convert("RGBA")
        cls.body_sheet = Image.open(REPO_ROOT / "assets/sprites/player/catgirl_body_96_sheet.png").convert("RGBA")
        cls.weapon_sheet = Image.open(REPO_ROOT / "assets/sprites/player/catgirl_weapons_96_sheet.png").convert("RGBA")

    def test_pose_count_and_dimensions(self) -> None:
        self.assertTrue(self.meta["body_is_weapon_free"])
        self.assertEqual(self.meta["body_sheet"]["pose_count"], 27)
        self.assertEqual(self.body_sheet.size, (9 * 96, 3 * 96))
        self.assertEqual(self.weapon_sheet.size, (27 * 96, 4 * 96))

    def test_apk_byte_budget(self) -> None:
        tier = self.spec["canvas_tiers"]["playable_character"]
        body_bytes = (REPO_ROOT / "assets/sprites/player/catgirl_body_96_sheet.png").stat().st_size
        weapon_bytes = (REPO_ROOT / "assets/sprites/player/catgirl_weapons_96_sheet.png").stat().st_size
        self.assertLessEqual(body_bytes, tier["max_bytes_body_sheet"])
        self.assertLessEqual(weapon_bytes, tier["max_bytes_weapon_sheet"])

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
        sheet = Image.open(REPO_ROOT / "assets/sprites/player/catgirl_weapons_96_sheet.png").convert("RGBA")
        # Row 1 = dual_blades, col 0 = F00 (Idle)
        cell = sheet.crop((0, 96, 96, 192))
        px = cell.load()
        left_pixels = sum(1 for y in range(96) for x in range(16, 37) if px[x, y][3] > 0)
        right_pixels = sum(1 for y in range(96) for x in range(58, 78) if px[x, y][3] > 0)
        self.assertGreater(left_pixels, 20, "dual_blades F00 缺少左手副刃像素")
        self.assertGreater(right_pixels, 20, "dual_blades F00 缺少右手主刃像素")

    def test_staff_attack_casts_forward_without_melee_downswing(self) -> None:
        sheet = Image.open(REPO_ROOT / "assets/sprites/player/catgirl_weapons_96_sheet.png").convert("RGBA")
        # Row 3 = staff, col 13 = F13 (Cast release)
        cell = sheet.crop((13 * 96, 3 * 96, 14 * 96, 4 * 96))
        px = cell.load()
        cast_forward = sum(1 for y in range(34, 58) for x in range(74, 95) if px[x, y][3] > 0)
        low_swing = sum(1 for y in range(70, 96) for x in range(96) if px[x, y][3] > 0)
        self.assertGreater(cast_forward, 30, "staff F13 缺少前指法阵与魔弹像素")
        self.assertEqual(low_swing, 0, "staff F13 不得出现低位近战抡杖像素")


if __name__ == "__main__":
    unittest.main()
