#!/usr/bin/env python3
"""Automated regression tests for the Chimera Boss modular parts prototype."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_chimera_boss_parts as baker

REPO_ROOT = Path(__file__).resolve().parents[2]


class TestBakeChimeraBossParts(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = json.loads((REPO_ROOT / "data/art_spec.json").read_text(encoding="utf-8"))
        output = tempfile.TemporaryDirectory()
        cls.addClassCleanup(output.cleanup)
        cls.output_root = Path(output.name)
        cls.meta = baker.bake(cls.output_root)
        cls.atlas = Image.open(cls.output_root / cls.meta["atlas_path"]).convert("RGBA")

    def test_atlas_size_and_apk_budget(self) -> None:
        self.assertEqual(self.atlas.size, (384, 256))
        max_bytes = self.spec["canvas_tiers"]["giant_boss"]["max_bytes_per_boss_atlas"]
        actual_bytes = (self.output_root / self.meta["atlas_path"]).stat().st_size
        self.assertLessEqual(actual_bytes, max_bytes)

    def test_all_modular_parts_non_empty(self) -> None:
        for name, rect in self.meta["parts"].items():
            x, y, w, h = rect
            crop = self.atlas.crop((x, y, x + w, y + h))
            self.assertIsNotNone(crop.getbbox(), f"Part {name} is empty in atlas")

    def test_visual_scale_and_overhead_clearance(self) -> None:
        vis_w, vis_h = self.meta["assembled_idle_visual_size"]
        tier = self.spec["canvas_tiers"]["giant_boss"]
        clearance = self.spec["display"]["usable_vertical_clearance_px"]
        self.assertGreaterEqual(vis_h, tier["visible_height_range_px"][0])
        self.assertLessEqual(vis_h, tier["visible_height_range_px"][1])
        self.assertGreaterEqual(clearance - vis_h, tier["min_overhead_clearance_px"])
        self.assertGreaterEqual(vis_w, 140)

    def test_decoupled_hitboxes_valid(self) -> None:
        hb = self.meta["hitboxes"]
        # Contact box must be strictly narrower & shorter than overall hurtbox_body (no air-hits)
        self.assertLess(hb["contact_box"][2], hb["hurtbox_body"][2])
        self.assertLess(hb["contact_box"][3], hb["hurtbox_body"][3])
        # Attack claw box must extend further left than contact box
        self.assertLess(hb["attack_claw_box"][0], hb["contact_box"][0])


if __name__ == "__main__":
    unittest.main()
