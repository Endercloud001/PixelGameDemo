#!/usr/bin/env python3
"""Automated regression tests for the 96x96 catgirl offline spritesheet baker."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

from PIL import Image

import sys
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
        self.assertEqual(self.meta["body_sheet"]["pose_count"], 27)
        self.assertEqual(self.body_sheet.size, (9 * 96, 3 * 96))
        self.assertEqual(self.weapon_sheet.size, (4 * 96, 4 * 96))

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

    def test_head_integrity_preserved(self) -> None:
        # Verify unquantized rendered poses preserve 100% opaque HEAD pixels (except F02 blink eyes)
        poses, head_offsets, _ = baker.build_all_poses(self.source)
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

    def test_weapon_slots_non_empty(self) -> None:
        for row_idx, wname in enumerate(baker.WEAPON_SLOTS):
            active_cell = self.weapon_sheet.crop((96, row_idx * 96, 192, (row_idx + 1) * 96))
            self.assertIsNotNone(active_cell.getbbox(), f"Weapon {wname} active cell is empty")


if __name__ == "__main__":
    unittest.main()
