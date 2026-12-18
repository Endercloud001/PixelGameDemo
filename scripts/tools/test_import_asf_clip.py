"""Exercise the ASF importer through its CLI, including the real PNG budget gate."""

import json
import shutil
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
IMPORTER = ROOT / "scripts/tools/import_asf_clip.py"
MOTION = ROOT / "third_party/agent-sprite-forge/skills/video2dsprite/scripts/pixel_motion.py"


def run(script, *args):
    return subprocess.run([sys.executable, "-B", script, *args], text=True, capture_output=True,
                          encoding="utf-8", env=dict(os.environ, PYTHONUTF8="1", PYTHONDONTWRITEBYTECODE="1"))


class TestImportAsfClip(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.spec = self.root / "data/art_spec.json"
        self.spec.parent.mkdir()
        self.spec.write_bytes((ROOT / "data/art_spec.json").read_bytes())
        self.out = self.root / "assets/sprites/enemies/regular_enemy/bat"
        self.sheet = self.out / "bat_sheet.png"
        self.meta = self.out / "bat_meta.json"
        self.clip = self.root / "idle"
        self.package = self.clip / "package"

    def convert(self, *extra, gate=False, error=None):
        args = ["--entity-id", "bat", "--tier", "regular_enemy", "--cell-size", "64x64",
                "--action", f"idle={self.clip}", "--out-dir", self.out, "--art-spec-path", self.spec]
        if not gate:
            args.append("--skip-budget-check")
        result = run(IMPORTER, *args, *extra)
        if error:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(error, result.stderr)
        else:
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(self.meta.read_text(encoding="utf-8"))

    def loose_frames(self, alpha=255):
        frames = self.package / "frames"
        frames.mkdir(parents=True)
        for i in range(3):
            image = Image.new("RGBA", (4, 4), (i, 0, 0, 0))
            image.putpixel((1, 1), (20, 40, 60, alpha))
            image.save(frames / f"{i}.png")
        manifest = dict(sourceAnchor=[2.5, 3], frameCount=3, durationsMs=[1, 100, 125],
                        loopPolicy="oneshot", events=[dict(name="hit", frame=1)])
        (self.package / "animation.json").write_text(json.dumps(manifest), encoding="utf-8")

    def test_real_breath_package_and_loader_contract(self):
        sprite = Image.new("RGBA", (16, 24))
        draw = ImageDraw.Draw(sprite)
        draw.rectangle((2, 0, 13, 16), fill="#384858")
        for x in (3, 10):
            draw.rectangle((x, 17, x + 2, 23), fill="#786044")
        sprite.save(self.root / "hero.png")
        result = run(MOTION, "breath", "--sprite", self.root / "hero.png",
                     "--name", "hero_idle", "--output-dir", self.clip)
        self.assertEqual(result.returncode, 0, result.stderr)
        meta = self.convert("--action", f"rest={self.package}")
        self.assertEqual(meta["schema_version"], "1.1.0")
        self.assertEqual(meta["character_id"], "bat")
        self.assertEqual(meta["cell_size"], [64, 64])
        self.assertEqual(meta["pivot_in_cell"], [32, 54])
        self.assertEqual(meta["body_sheet"]["path"], self.sheet.relative_to(self.root).as_posix())
        self.assertEqual(meta["frames"], [
            dict(index=i, col=i, row=0, rect=[64 * i, 0, 64, 64]) for i in range(2)])
        for name in ("idle", "rest"):
            self.assertIs(meta["actions"][name]["loop"], True)
            self.assertEqual(meta["actions"][name]["cues"], [[0, 37], [1, 31]])
        data = self.sheet.read_bytes()
        self.assertEqual(data[24], 2)
        self.assertEqual(int.from_bytes(data[33:37], "big"), 9)
        with Image.open(self.sheet) as sheet:
            self.assertEqual(sheet.mode, "P")
            self.assertEqual(sheet.info["transparency"], 0)
            self.assertEqual(sheet.convert("RGBA").crop((24, 30, 40, 54)).tobytes(), sprite.tobytes())

    def test_duplicate_cels_half_up_anchor_and_ticks(self):
        self.loose_frames()
        palette = self.root / "palette.json"
        palette.write_text('{"colors":[{"hex":"#14283c"}]}')
        meta = self.convert("--palette", palette, "--pivot", "10,11")
        self.assertEqual(len(meta["frames"]), 1)
        self.assertEqual(meta["actions"]["idle"], dict(
            loop=False, cues=[[0, 1], [0, 6], [0, 8]], events=[dict(name="hit", frame=1)]))
        with Image.open(self.sheet) as sheet:
            self.assertEqual(sheet.convert("RGBA").getbbox(), (8, 9, 9, 10))

    def test_multiple_pages_use_timeline_order_and_source_rect(self):
        self.package.mkdir(parents=True)
        pages = []
        for first, colors in [(2, ["red"]), (0, ["red", "blue"])]:
            name = f"atlas-{first}.png"
            atlas = Image.new("RGBA", (4, 4 * len(colors)))
            for i, color in enumerate(colors):
                atlas.paste(color, (0, i * 4, 1, i * 4 + 1))
            atlas.save(self.package / name)
            pages.append(dict(firstFrame=first, columns=1, frameCount=len(colors), file=name))
        manifest = dict(sourceAnchor=[8.5, 10], sourceRect=[6, 7, 3, 3], contentSize=[3, 3],
                        fallback=dict(cellSize=[4, 4], pages=pages), frameCount=3,
                        sourceIndices=[8, 3, 8], durationsMs=[100] * 3, loop=True)
        (self.package / "animation.json").write_text(json.dumps(manifest))
        meta = self.convert()
        self.assertEqual(meta["actions"]["idle"]["cues"], [[0, 6], [1, 6], [0, 6]])
        with Image.open(self.sheet) as sheet:
            self.assertEqual(sheet.convert("RGBA").getpixel((29, 51)), (255, 0, 0, 255))

    def test_too_many_colors_fail_without_quantizing(self):
        self.loose_frames()
        image = Image.new("RGBA", (16, 16))
        image.putdata([(r, 0, 0, 255) for r in range(256)])
        image.save(self.package / "frames/0.png")
        self.convert("--pivot", "20,20", error="255 visible colors")
        self.assertFalse(self.out.exists())

    def test_clipping(self):
        self.loose_frames()
        self.convert("--pivot", "0,0", error="clipping")
        self.assertFalse(self.out.exists())

    def test_alpha(self):
        self.loose_frames(alpha=128)
        self.convert(error="non-binary alpha")
        self.assertFalse(self.out.exists())

    def test_palette(self):
        self.loose_frames()
        palette = self.root / "palette.json"
        palette.write_text('{"colors":["#ffffff"]}')
        self.convert("--palette", palette, error="off_palette_px=1")
        self.assertFalse(self.out.exists())

    def test_registration_and_budget_rollback(self):
        self.loose_frames()
        spec = json.loads(self.spec.read_text(encoding="utf-8"))
        shutil.copytree(ROOT / "data/art", self.root / "data/art")
        shutil.copytree(ROOT / "assets/sprites/tiles", self.root / "assets/sprites/tiles")
        self.part = self.root / "data/art/floors/l1.json"
        row = json.loads((self.root / "data/art/characters/hermo.json").read_text(encoding="utf-8"))
        player = row["outfits"]["default"]
        for path in (row["anchor_png"], player["meta_json"]):
            (self.root / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, self.root / path)
        self.part.write_text(json.dumps({"enemy_sprites": {}, "boss_prototypes": {}}))
        for key in ("body_sheet_png", "weapon_sheet_png"):
            path = self.root / player[key]
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"x")
        self.spec.write_text(json.dumps(spec), encoding="utf-8")
        self.convert("--register-art-spec", gate=True)
        updated = json.loads(self.part.read_text(encoding="utf-8"))
        self.assertEqual(updated["enemy_sprites"]["bat"], dict(
            tier="regular_enemy", meta_json=self.meta.relative_to(self.root).as_posix(), pngs=[self.sheet.relative_to(self.root).as_posix()]))
        spec["canvas_tiers"]["regular_enemy"]["max_bytes_per_enemy"] = 1
        self.spec.write_text(json.dumps(spec), encoding="utf-8")
        previous = {p: p.read_bytes() for p in (self.sheet, self.meta, self.spec, self.part)}
        self.convert("--register-art-spec", "--pivot", "12,12", gate=True, error="1 B")
        for path, data in previous.items():
            self.assertEqual(path.read_bytes(), data)
        self.assertEqual(set(self.out.iterdir()), {self.sheet, self.meta})


if __name__ == "__main__":
    unittest.main()
