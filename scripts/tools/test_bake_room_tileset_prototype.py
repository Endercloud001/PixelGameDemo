#!/usr/bin/env python3
"""Unit tests for the 32x32 structural RoomTheme TileSet baker."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_room_tileset_prototype as baker

REPO_ROOT = Path(__file__).resolve().parents[2]


class TestBakeRoomTilesetPrototype(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = json.loads((REPO_ROOT / "data/art_spec.json").read_text(encoding="utf-8"))
        output = tempfile.TemporaryDirectory()
        cls.addClassCleanup(output.cleanup)
        cls.output_root = Path(output.name)
        cls.meta = baker.bake(cls.output_root)

    def test_all_three_themes_generated_under_budget(self) -> None:
        max_bytes = self.spec["canvas_tiers"]["tile"]["max_bytes_per_theme"]
        for tid in ("default", "fantasy_beast", "robot"):
            info = self.meta["themes"][tid]
            p = self.output_root / info["path"]
            self.assertTrue(p.exists(), f"Missing tileset for {tid}")
            self.assertLessEqual(p.stat().st_size, max_bytes)
            im = Image.open(p).convert("RGBA")
            self.assertEqual(im.size, (256, 64))

    def test_platform_tile_exact_12px_height(self) -> None:
        im = Image.open(self.output_root / self.meta["themes"]["default"]["path"]).convert("RGBA")
        c, r = baker.TILE_SLOTS["platform_mid"]
        crop = im.crop((c * 32, r * 32, (c + 1) * 32, (r + 1) * 32))
        bbox = crop.getbbox()
        self.assertIsNotNone(bbox)
        self.assertEqual(bbox[1], 0)
        self.assertEqual(bbox[3], 12)


if __name__ == "__main__":
    unittest.main()
