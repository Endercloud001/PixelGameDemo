#!/usr/bin/env python3
"""用真实 ASF CLI 验证离线像素门禁与索引色压缩链路。"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
GATE = ROOT / "scripts/tools/check_art_quality.py"
PALETTE = ROOT / "third_party/agent-sprite-forge/skills/generate2dsprite/scripts/palette_tool.py"


class TestArtQuality(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.png = self.root / "sprite.png"
        self.image = Image.new("RGBA", (32, 32))
        self.image.paste((255, 0, 0, 255), (8, 8, 24, 24))
        self.image.paste((0, 0, 255, 255), (12, 12, 20, 20))
        self.image.save(self.png)

    def cli(self, script, *args, code=0):
        result = subprocess.run([sys.executable, "-B", str(script), *map(str, args)],
                                cwd=self.root, capture_output=True, text=True, errors="replace")
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result.stdout

    def test_binary_rgba(self):
        self.assertIn("art_quality=PASS", self.cli(GATE, "--input", self.png))

    def test_partial_alpha(self):
        self.image.putpixel((4, 4), (255, 0, 0, 128))
        self.image.save(self.png)
        report = self.root / "qa.json"
        log = self.cli(GATE, "--input", self.png, "--report", report, code=1)
        self.assertIn("[HARD FAIL]", log)
        self.assertIn("partial_alpha value=1 threshold=0", log)
        self.assertEqual(json.loads(report.read_text(encoding="utf-8"))["status"], "FAIL")

    def test_off_palette(self):
        palette = self.root / "red.json"
        palette.write_text('{"colors":[{"hex":"#ff0000"}]}', encoding="utf-8")
        log = self.cli(GATE, "--input", self.png, "--palette", palette, code=1)
        self.assertIn("[HARD FAIL]", log)
        self.assertIn("off_palette value=64 threshold=0", log)

    def test_spill(self):
        log = self.cli(GATE, "--input", self.png, "--rows", 1, "--cols", 2, code=1)
        self.assertIn("[HARD FAIL]", log)
        self.assertIn("cross_cell_components value=1 threshold=0", log)

    def test_palette_build_quantize_indexed(self):
        palette = self.root / "palette/palette.json"
        output = self.root / "quantized"
        self.cli(PALETTE, "build", "--input", self.png, "--colors", 2,
                 "--output-dir", palette.parent)
        self.cli(PALETTE, "quantize-seq", "--input", self.png, "--palette", palette,
                 "--indexed", "--output-dir", output)
        indexed, = (output / "indexed").glob("*.png")
        with Image.open(indexed) as png:
            self.assertEqual(png.mode, "P")
            self.assertEqual(png.convert("RGBA").tobytes(), self.image.tobytes())
        log = self.cli(GATE, "--input", indexed, "--palette", palette)
        self.assertIn("art_quality=PASS", log)

    def test_duplicate_cycle_warns_and_strict_fails(self):
        frames = self.root / "frames"
        frames.mkdir()
        for index in range(4):
            self.image.save(frames / f"{index}.png")
        reviews = self.root / "review"
        for source, flags, code in [(frames, [], 0), (frames / "*.png", ["--strict"], 1)]:
            log = self.cli(GATE, "--input", source, "--cycle", "walk", "--review-dir",
                           reviews, *flags, code=code)
            self.assertIn("[WARN]", log)
            self.assertIn("half_cycle_iou_median value=1.0 threshold=0.95", log)
            self.assertIn("art_quality=FAIL" if code else "art_quality=WARN", log)
        self.assertEqual(len(list(reviews.glob("qa-*/frames/sheet-qc.json"))), 2)

    def test_invalid_input(self):
        self.cli(GATE, "--input", "missing*.png", code=1)
        self.cli(GATE, "--input", self.png, "--rows", 2, code=2)


if __name__ == "__main__":
    unittest.main()
