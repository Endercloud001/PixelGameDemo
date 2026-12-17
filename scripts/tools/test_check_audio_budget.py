"""音频门禁的真实仓库与隔离负例。"""

import hashlib
import json
import shutil
import sys
import tempfile
import unittest
import wave
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_audio_budget as gate

REPO_ROOT = Path(__file__).resolve().parents[2]


class TestAudioBudget(unittest.TestCase):
    def test_current_worktree(self):
        ok, errors, summary = gate.evaluate_audio_budget(REPO_ROOT)
        self.assertTrue(ok, errors)
        self.assertGreater(summary["sfx_bytes"], 0)


class TestAudioFixtures(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.name = "assets/audio/sfx/ui/ui_page_next.wav"
        self.wav = self.root / self.name
        self.wav.parent.mkdir(parents=True)
        shutil.copyfile(REPO_ROOT / self.name, self.wav)
        self.spec = {"sfx": [{"mode": "design", "output": self.name}], "bgm_registry": []}
        manifest = json.loads((REPO_ROOT / "assets/audio/audio_manifest.json").read_text("utf-8"))
        self.row = next(row for row in manifest["sfx"] if row["path"] == self.name)
        self.manifest = {"sfx": [self.row]}
        self.credits = {"audio_earshot_generated": {"files": [self.name], "source_license": "CC0-1.0"}}

    def evaluate(self, strict=False):
        for name, data in [("data/audio_spec.json", self.spec),
                           ("assets/audio/audio_manifest.json", self.manifest),
                           ("assets/CREDITS.json", self.credits)]:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(data), encoding="utf-8")
        with patch.dict(sys.modules, {"earshot": None}):
            return gate.evaluate_audio_budget(self.root, strict_measure=strict)

    def reject(self, message):
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertIn(message, "\n".join(errors))

    def test_inventory_and_hash(self):
        self.assertTrue(self.evaluate()[0])
        extra = self.wav.with_name("extra.WAV")
        extra.write_bytes(b"")
        self.reject("未登记")
        extra.unlink()
        self.row["sha256"] = "0" * 64
        self.reject("sha256")
        self.wav.unlink()
        self.reject("缺件")

    def write_pcm(self, rate=22050, channels=1, frames=100):
        with wave.open(str(self.wav), "wb") as out:
            out.setparams((channels, 2, rate, 0, "NONE", ""))
            out.writeframes(bytes(frames * channels * 2))
        self.row["sha256"] = hashlib.sha256(self.wav.read_bytes()).hexdigest()

    def test_format(self):
        for rate, channels in [(44100, 1), (22050, 2)]:
            with self.subTest(rate=rate, channels=channels):
                self.write_pcm(rate, channels)
                self.reject("WAV 格式")

    def test_sfx_limit_counts_header(self):
        self.write_pcm(frames=999978)
        self.assertTrue(self.evaluate()[0])
        self.write_pcm(frames=999979)
        self.reject("sfx_bytes")

    def test_bgm_import_and_estimate(self):
        self.wav.unlink()
        name = "assets/audio/bgm/title.wav"
        self.wav = self.root / name
        self.wav.parent.mkdir()
        self.write_pcm(rate=32000)
        self.spec = {"sfx": [], "bgm_registry": [{"path": name}]}
        self.row.update(path=name, lufs=-16)
        self.manifest = {"bgm": [self.row]}
        self.credits = {"title": {"files": [name], "source_url": "https://example.org/title",
                                  "author": "作者", "license": "Original", "verified_date": "2026-12-15"}}
        self.reject(".wav.import")
        sidecar = self.wav.with_suffix(".wav.import")
        for params, missing in (
            ("compress/mode=2\nedit/loop_mode=1", "compress/mode=1"),
            ("compress/mode=2\nedit/loop_mode=2", "compress/mode=1"),
            ("compress/mode=1\nedit/loop_mode=1", "edit/loop_mode=2"),
            (";compress/mode=1\nedit/loop_mode=2", "compress/mode=1"),
            ("compress/mode=1\n;edit/loop_mode=2", "edit/loop_mode=2"),
            ("edit/loop_mode=2", "compress/mode=1"),
            ("compress/mode=1", "edit/loop_mode=2"),
        ):
            with self.subTest(params=params):
                sidecar.write_text(f"[params]\n{params}\n", encoding="utf-8")
                self.reject(missing)
        sidecar.write_text("[params]\ncompress/mode=1\nedit/loop_mode=2\n", encoding="utf-8")
        ok, errors, summary = self.evaluate()
        self.assertTrue(ok, errors)
        self.assertEqual(summary["bgm_bytes"], 61)

    def test_licenses(self):
        self.credits.clear()
        self.reject("CREDITS")
        self.spec["sfx"][0]["mode"] = "external_processed"
        self.credits["source"] = {"path": self.name, "source_url": "https://example.org/s",
                                  "author": "作者", "license": "CC-BY-NC", "verified_date": "2026-12-15"}
        self.reject("license")
        self.credits["source"]["license"] = "Public Domain"
        self.assertTrue(self.evaluate()[0])
        del self.credits["source"]["author"]
        self.reject("author")

    def test_cached_measurements(self):
        for key, value in [("lufs", -9), ("lufs", -14), ("true_peak_dbfs", -0.9),
                           ("harsh_band_3k_6k_ratio", 0.22001), ("onset_s", 0.0051),
                           ("audit", {"ok": False, "warnings": [{"code": "dc"}]}),
                           ("audit", {"ok": True, "warnings": [], "notes": [{"code": "truncated"}]})]:
            with self.subTest(key=key, value=value), patch.dict(self.row, {key: value}):
                self.reject(key)
        del self.row["lufs"]
        self.reject("lufs")

    def test_strict_requires_earshot(self):
        ok, errors, _ = self.evaluate(strict=True)
        self.assertFalse(ok)
        self.assertIn("earshot", str(errors))

    def test_invalid_paths_and_missing_measurements(self):
        for bad in ("UI.wav", "../ui.wav", "bad\\ui.wav"):
            with self.subTest(bad=bad), patch.dict(self.spec["sfx"][0], {"output": "assets/audio/sfx/" + bad}):
                self.reject("非法音频路径")
        self.manifest["sfx"].clear()
        self.reject("缺少实测清单")

    def test_live_measurement_catches_silence_despite_matching_hash(self):
        try:
            import earshot
        except ModuleNotFoundError:
            self.skipTest("实时测量仅在 earshot 环境执行")
        self.write_pcm(frames=22050)
        self.assertTrue(self.evaluate()[0])
        ok, errors, summary = gate.evaluate_audio_budget(self.root, strict_measure=True)
        self.assertFalse(ok)
        self.assertEqual(summary["measurement"], "earshot")
        self.assertIn("全静音", str(errors))


if __name__ == "__main__":
    unittest.main()
