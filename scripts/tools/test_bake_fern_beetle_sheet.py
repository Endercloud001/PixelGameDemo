#!/usr/bin/env python3
"""Regression tests for the deterministic L1 fern beetle spritesheet baker."""

from __future__ import annotations

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_fern_beetle_sheet as baker

REPO_ROOT = Path(__file__).resolve().parents[2]
SHEET = "assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_sheet.png"
META = "assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json"


class TestBakeFernBeetleSheet(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = json.loads((REPO_ROOT / "data/art_spec.json").read_text(encoding="utf-8"))
        output = tempfile.TemporaryDirectory()
        cls.addClassCleanup(output.cleanup)
        cls.root = Path(output.name)
        cls.meta = baker.bake(cls.root)
        cls.sheet = Image.open(cls.root / SHEET).convert("RGBA")

    def test_eleven_poses_and_canvas_contract(self) -> None:
        self.assertEqual(self.meta["cell_size"], [96, 96])
        self.assertEqual(self.meta["pivot_in_cell"], [48, 84])
        self.assertEqual(self.meta["body_sheet"]["pose_count"], 11)
        self.assertEqual(self.meta["body_sheet"]["columns"], 11)
        self.assertEqual(self.meta["body_sheet"]["rows"], 1)
        self.assertEqual(self.sheet.size, (11 * 96, 96))
        self.assertEqual(sorted(self.meta["actions"]), ["attack", "idle", "move", "windup"])
        frame_ids = {frame["index"] for frame in self.meta["frames"]}
        for action in self.meta["actions"].values():
            self.assertTrue(action["cues"])
            for frame_index, ticks in action["cues"]:
                self.assertIn(frame_index, frame_ids)
                self.assertGreater(ticks, 0)

    def test_all_frames_unique_and_binary_alpha(self) -> None:
        hashes = set()
        for index in range(11):
            cell = self.sheet.crop((index * 96, 0, (index + 1) * 96, 96))
            hashes.add(cell.tobytes())
            alpha = cell.getchannel("A")
            self.assertEqual({value for _count, value in alpha.getcolors()}, {0, 255})
            bbox = cell.getbbox()
            self.assertIsNotNone(bbox)
            left, top, right, bottom = bbox
            self.assertGreaterEqual(left, 10)
            self.assertGreaterEqual(top, 10)
            self.assertLessEqual(right, 86)
            self.assertLessEqual(bottom, 86)
        self.assertEqual(len(hashes), 11)

    def test_budget_and_delivered_bytes_match_rebake(self) -> None:
        tier = self.spec["canvas_tiers"]["regular_enemy"]
        produced = (self.root / SHEET).read_bytes()
        self.assertLessEqual(len(produced), tier["max_bytes_per_enemy"])
        self.assertEqual(produced, (REPO_ROOT / SHEET).read_bytes())
        self.assertEqual(
            json.loads((self.root / META).read_text(encoding="utf-8")),
            json.loads((REPO_ROOT / META).read_text(encoding="utf-8")),
        )
        self.assertNotIn(b"\r\n", (REPO_ROOT / META).read_bytes())

    def test_windup_lowers_head_and_attack_lunges_forward(self) -> None:
        def head_low_rows(index: int) -> int:
            cell = self.sheet.crop((index * 96, 0, (index + 1) * 96, 96))
            px = cell.load()
            return sum(1 for y in range(74, 86) for x in range(62, 92) if px[x, y][3])

        self.assertLess(head_low_rows(0), head_low_rows(8))
        idle_right = self.sheet.crop((0, 0, 96, 96)).getbbox()[2]
        lunge_right = self.sheet.crop((10 * 96, 0, 11 * 96, 96)).getbbox()[2]
        self.assertGreaterEqual(lunge_right - idle_right, 4)

    def test_wrong_arguments_rejected_by_meta_loader(self) -> None:
        # SpriteMetadataLoader expects res:// paths; the meta uses repo-relative paths.
        self.assertFalse(self.meta["body_sheet"]["path"].startswith("res://"))
        self.assertIn(SHEET, self.meta["body_sheet"]["path"])


if __name__ == "__main__":
    unittest.main()
