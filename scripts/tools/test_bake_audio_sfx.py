"""离线 SFX 烘焙契约与真实渲染回归。"""

import hashlib
import importlib.util
import json
import shutil
import sys
import tempfile
import unittest
import wave
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_audio_sfx as baker

ROOT = Path(__file__).resolve().parents[2]
HAS_EARSHOT = importlib.util.find_spec("earshot") is not None


class TestAudioContract(unittest.TestCase):
    def test_bias_is_additive_and_clamped(self):
        self.assertEqual(baker.axes({"bright": -.3, "hard": .5, "ring": .2},
                                    {"bright": -.9, "hard": .8, "energy": .4}),
                         {"bright": -1, "hard": 1, "ring": .2, "energy": .4})

    def test_outputs_are_confined(self):
        for path in ("assets/audio/sfx/../bgm/a.wav", "assets/audio/sfx/A.WAV", "other.wav"):
            with self.subTest(path=path), self.assertRaises(ValueError):
                baker.output_path(ROOT, path)

    def test_smoke_contract(self):
        spec = baker.read_json(ROOT / "data/audio_spec.json")
        self.assertEqual(len({slot["id"] for slot in spec["bgm_registry"]}), 13)
        self.assertTrue({"design", "pitch_scale", "recipe"}.issubset({item["mode"] for item in spec["sfx"]}))
        scale = next(item for item in spec["sfx"] if item["id"] == "pickup_coin_scale")
        self.assertEqual(scale["notes"], ["C5", "D5", "E5", "G5", "A5", "C6"])
        self.assertEqual(spec["budgets"]["sfx_max_bytes"], 2_000_000)
        self.assertEqual(spec["format_rules"]["sfx"]["target_lufs_range"], [-13, -10])


class TestManifest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.manifest = self.root / "assets/audio/audio_manifest.json"
        self.credits = self.root / "assets/CREDITS.json"
        spec = baker.read_json(ROOT / baker.SPEC)
        spec["sfx"] = [dict(id="new", mode="design", output="assets/audio/sfx/new.wav")]
        baker.write_json(self.root / baker.SPEC, spec)
        self.old = dict(id="old", mode="design", path="assets/audio/sfx/old.wav", bytes=3)
        self.wav = self.root / self.old["path"]
        self.wav.parent.mkdir(parents=True)
        self.wav.write_bytes(b"old")
        baker.write_json(self.credits, {"music": [42]})

    def test_rebuild_changes_only_sfx(self):
        metadata = {"schema_version": "1.1.0", "bgm": [{"path": "assets/audio/bgm/title.ogg"}],
                    "extra": {"中文": [2, None]}}

        def render(root, entry, defaults, rules, path, note, index):
            path.write_bytes(b"new")
            return dict(id="new", mode="design", bytes=3)

        with patch.object(baker, "bake_one", render):
            for options in ({"only": "new"}, {}, {"clean": True}):
                with self.subTest(options=options):
                    baker.write_json(self.manifest, dict(metadata, sfx=[self.old]))
                    rows = baker.bake(self.root, **options)
                    self.assertEqual(baker.read_json(self.manifest), dict(metadata, sfx=rows))
                    self.assertEqual([r["id"] for r in rows], ["new", "old"] if "only" in options else ["new"])
                    self.assertEqual(self.wav.exists(), not options.get("clean"))
                    self.assertEqual(baker.read_json(self.credits)["music"], [42])

    def test_invalid_manifest_stops_before_render_or_cleanup(self):
        for raw in ('{', '[]', '{}', '{"sfx": {}}', '{"sfx": [null]}',
                    '{"sfx": [{}]}', '{"sfx": [], "bgm": {}}'):
            with self.subTest(raw=raw), patch.object(baker, "bake_one") as render:
                self.manifest.write_bytes(raw.encode())
                with self.assertRaises(ValueError):
                    baker.bake(self.root, clean=True)
                render.assert_not_called()
                self.assertEqual(self.manifest.read_bytes(), raw.encode())
                self.assertEqual(self.wav.read_bytes(), b"old")
                self.assertEqual(baker.read_json(self.credits), {"music": [42]})


@unittest.skipUnless(HAS_EARSHOT, "真实音频渲染需要 .venv-audio")
class TestRender(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for file in ("data/audio_spec.json", "data/audio_recipes/last_stand_shatter.json"):
            (self.root / file).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / file, self.root / file)
        (self.root / "assets").mkdir()
        self.credits = self.root / "assets/CREDITS.json"
        self.credits.write_text('{"art": [42]}', encoding="utf-8")

    def test_deterministic_pcm_manifest_and_credits(self):
        spec = baker.read_json(self.root / "data/audio_spec.json")
        expected_count = sum(len(list(baker.outputs(item))) for item in spec["sfx"])
        baker.bake(self.root)
        manifest = self.root / "assets/audio/audio_manifest.json"
        first_rows = baker.read_json(manifest)["sfx"]
        protected = next(row for row in first_rows if row["id"] == "combat_last_stand_shatter")
        self.assertEqual(protected["priority"], 1)
        before = {p: p.read_bytes() for p in self.root.rglob("*.wav")}
        self.assertEqual(len(before), expected_count)
        first = manifest.read_bytes()
        baker.bake(self.root, clean=True)
        self.assertEqual(first, manifest.read_bytes())
        rows = baker.read_json(manifest)["sfx"]
        self.assertEqual(len(rows), expected_count)
        for row in rows:
            path = self.root / row["path"]
            self.assertEqual(before[path], path.read_bytes())
            self.assertEqual(row["sha256"], hashlib.sha256(before[path]).hexdigest())
            with wave.open(str(path)) as wav:
                self.assertEqual(wav.getparams()[:3], (1, 2, 22050))
                self.assertAlmostEqual(row["duration_s"], wav.getnframes() / 22050, places=5)
            self.assertTrue(0 <= row["onset_s"] <= row["peak_s"] < row["duration_s"])
            self.assertTrue(-13 <= row["lufs"] <= -10)
            self.assertLessEqual(row["true_peak_dbfs"], -1)
            self.assertLessEqual(row["harsh_band_3k_6k_ratio"], .22)
            self.assertTrue(row["audit"]["ok"])
        credits = baker.read_json(self.credits)
        self.assertEqual(credits["art"], [42])
        self.assertEqual(len(credits["audio_earshot_generated"]["files"]), expected_count)

    def test_external_and_partial_rebuild(self):
        baker.bake(self.root, only="ui_page_next")
        source = "assets/audio/sfx/ui/ui_page_next.wav"
        spec = baker.read_json(self.root / "data/audio_spec.json")
        spec["sfx"].append(dict(id="copy", mode="external_processed", source=source,
                                output="assets/audio/sfx/ui/copy.wav"))
        (self.root / "custom.json").write_text(json.dumps(spec), encoding="utf-8")
        rows = baker.bake(self.root, "custom.json", only="copy")
        self.assertEqual({r["id"] for r in rows}, {"copy", "ui_page_next"})
        self.assertEqual(baker.read_json(self.credits)["audio_earshot_generated"]["files"], [source])
        baker.bake(self.root, only="ui_page_next")
        copy = self.root / "assets/audio/sfx/ui/copy.wav"
        self.assertTrue(copy.exists())
        manual = copy.with_name("manual.wav")
        shutil.copyfile(copy, manual)
        baker.bake(self.root, clean=True)
        self.assertFalse(copy.exists())
        self.assertTrue(manual.exists())


if __name__ == "__main__":
    unittest.main()
