"""音频门禁的真实仓库与隔离负例。"""

import hashlib
import importlib.util
import json
import shutil
import os
import subprocess
import sys
import tempfile
import unittest
import wave
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_audio_budget as gate

REPO_ROOT = Path(__file__).resolve().parents[2]


audio_available = (importlib.util.find_spec("soundfile") is not None
                   and shutil.which(os.environ.get("GODOT_BIN", "godot")) is not None)
if os.environ.get("REQUIRE_VORBIS_TESTS") == "1" and not audio_available:
    raise RuntimeError("CI 必须执行 Vorbis 夹具，请检查 SoundFile 和 GODOT_BIN")
requires_audio = unittest.skipUnless(audio_available, "需要音频环境和 Godot")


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
        self.spec = {"sfx": [{"id": "ui_page_next", "mode": "design", "output": self.name}], "bgm_registry": []}
        manifest = json.loads((REPO_ROOT / "assets/audio/audio_manifest.json").read_text("utf-8"))
        self.row = next(row for row in manifest["sfx"] if row["path"] == self.name)
        self.manifest = {"sfx": [self.row]}
        self.credits = {"audio_earshot_generated": {"files": [self.name], "source_license": "CC0-1.0"}}

    def evaluate(self, strict=False, packages=None):
        for name, data in [("data/audio_spec.json", self.spec),
                           ("assets/audio/audio_manifest.json", self.manifest),
                           ("assets/CREDITS.json", self.credits)]:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(data), encoding="utf-8")
        with patch.dict(sys.modules, {"earshot": None}):
            return gate.evaluate_audio_budget(self.root, strict_measure=strict, packages=packages)

    def reject(self, message):
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertIn(message, "\n".join(errors))

    def test_sfx_wrong_id_with_unchanged_path_and_hash(self):
        self.row["id"] = "combat_last_stand_shatter"
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        for detail in ("audio_manifest.json", self.name, "id", self.row["id"], "ui_page_next"):
            self.assertIn(detail, str(errors))

    def test_sfx_note_matches_each_registered_output(self):
        pattern = "assets/audio/sfx/ui/scale_{note}.wav"
        self.spec["sfx"] = [dict(id="scale", mode="pitch_scale", notes=["C5", "D5"], output_pattern=pattern)]
        rows = []
        for note in ("C5", "D5"):
            path = pattern.format(note=note.lower())
            shutil.copyfile(self.wav, self.root / path)
            rows.append(dict(self.row, id="scale", note=note, path=path))
            self.credits["audio_earshot_generated"]["files"].append(path)
        self.wav.unlink()
        self.manifest["sfx"] = rows
        self.assertTrue(self.evaluate()[0])
        for wrong in ("C5", "d5", "", None, 0):
            with self.subTest(note=wrong), patch.dict(rows[1], note=wrong):
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok)
                for detail in ("audio_manifest.json", "scale", "note", rows[1]["path"], "D5"):
                    self.assertIn(detail, str(errors))
        del rows[1]["note"]
        self.reject("note")

    def test_sfx_priority_matches_spec(self):
        self.spec["sfx"][0]["priority"] = 1
        for wrong in (0, 2, True, "1", None, 1.0, 1.000001):
            with self.subTest(priority=wrong), patch.dict(self.row, priority=wrong):
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok)
                for detail in ("audio_manifest.json", self.name, "ui_page_next", "priority"):
                    self.assertIn(detail, str(errors))
        self.reject("priority")
        self.row["priority"] = 1
        self.assertTrue(self.evaluate()[0])
        del self.spec["sfx"][0]["priority"]
        for extra in (0, 1):
            with self.subTest(unexpected=extra), patch.dict(self.row, priority=extra):
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok)
                for detail in ("audio_manifest.json", self.name, "ui_page_next", "priority"):
                    self.assertIn(detail, str(errors))

    def test_sfx_unexpected_note_and_composite_key_conflicts(self):
        for bad_note in ("C5", "", None):
            with self.subTest(note=bad_note), patch.dict(self.row, note=bad_note):
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok)
                for detail in ("audio_manifest.json", self.name, "ui_page_next", "note"):
                    self.assertIn(detail, str(errors))

        second = "assets/audio/sfx/ui/other.wav"
        shutil.copyfile(self.wav, self.root / second)
        self.credits["audio_earshot_generated"]["files"].append(second)
        second_row = dict(self.row, path=second)
        self.manifest["sfx"] = [self.row, second_row]

        self.spec["sfx"].append(dict(id="ui_page_next", mode="design", output=second))
        self.reject("ui_page_next")

        self.spec["sfx"][1] = dict(id="a", mode="pitch_scale", notes=["C5"], output_pattern="assets/audio/sfx/ui/other.wav")
        self.spec["sfx"][0] = dict(id="a:C5", mode="design", output=self.name)
        self.row["id"] = "a:C5"
        second_row.update(id="a", note="C5")
        self.reject("a:C5")

        self.spec["sfx"] = [dict(id="dup", mode="design", variations=2, output_pattern="assets/audio/sfx/ui/{i}.wav")]
        for idx in (1, 2):
            p = f"assets/audio/sfx/ui/{idx}.wav"
            shutil.copyfile(self.wav, self.root / p)
            self.credits["audio_earshot_generated"]["files"].append(p)
        self.manifest["sfx"] = [
            dict(self.row, id="dup", path="assets/audio/sfx/ui/1.wav"),
            dict(self.row, id="dup", path="assets/audio/sfx/ui/2.wav"),
        ]
        self.wav.unlink()
        (self.root / second).unlink()
        self.reject("dup")

    @requires_audio
    def test_bgm_duplicate_id_rejected(self):
        path = self.music_fixture()
        other = path.with_name("other.ogg")
        shutil.copyfile(path, other)
        self.spec["bgm_registry"].append({"id": "default", "path": "assets/audio/bgm/other.ogg"})
        self.reject("default")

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

    def music_fixture(self):
        import numpy as np
        import soundfile as sf

        self.wav.unlink()
        name = "assets/audio/bgm/default.ogg"
        path = self.root / name
        path.parent.mkdir()
        # 整周期测试信号，临时目录随用例销毁。
        pcm = 0.23 * np.sin(2 * np.pi * 440 * np.arange(64000) / 32000)
        pcm[:640] *= np.linspace(0, 1, 640)
        pcm[-640:] *= np.linspace(1, 0, 640)
        sf.write(path, pcm, 32000, subtype="VORBIS")
        (self.root / "project.godot").write_text("config_version=5\n", encoding="utf-8")
        path.with_suffix(".ogg.import").write_text(
            '[remap]\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\n[params]\nloop=true\n',
            encoding="utf-8")
        subprocess.run([os.environ.get("GODOT_BIN", "godot"), "--headless", "--path",
                        str(self.root), "--import"], check=True, timeout=45)
        self.spec = {"sfx": [], "bgm_registry": [{"id": "default", "path": name}]}
        self.row = dict(id="default", path=name, lufs=-16, sample_rate_hz=32000, channels=1,
                        bytes=path.stat().st_size, true_peak_dbfs=-12, harsh_band_3k_6k_ratio=0.001,
                        audit={"ok": True, "warnings": [], "notes": []},
                        sha256=hashlib.sha256(path.read_bytes()).hexdigest())
        self.manifest = {"bgm": [self.row]}
        self.credits = {"title": {"files": [name], "source_url": "https://example.org/title",
                                  "author": "测试", "license": "Original", "verified_date": "2026-12-15",
                                  "source_sha256": hashlib.sha256(pcm.tobytes()).hexdigest(),
                                  "license_url": "https://example.org/license", "original_title": "440 Hz",
                                  "adaptation": "整周期测试信号"}}
        return path

    @requires_audio
    def test_bgm_import_and_size(self):
        path = self.music_fixture()
        ok, errors, summary = self.evaluate()
        self.assertTrue(ok, errors)
        self.assertEqual(summary["bgm_bytes"], path.stat().st_size)
        imported = next((self.root / ".godot/imported").glob("*.oggvorbisstr"))
        self.assertEqual(summary["bgm_import_bytes"], imported.stat().st_size)
        cached = imported.with_suffix(".md5")
        checksum = cached.read_bytes()
        cached.write_text('source_md5="invalid"')
        self.reject("过期")
        lines = checksum.decode().strip().splitlines()
        for line in lines:
            conflicting = line.split("=")[0] + '="' + "0" * 32 + '"'
            wrong = checksum.decode().replace(line, conflicting)
            for invalid in (line, wrong, "\n".join(lines + [line]), "\n".join(lines + [conflicting])):
                with self.subTest(invalid=invalid):
                    cached.write_text(invalid, encoding="utf-8")
                    self.reject("过期")
        cached.write_bytes(checksum)
        if importlib.util.find_spec("earshot"):
            ok, errors, summary = gate.evaluate_audio_budget(self.root, strict_measure=True)
            self.assertTrue(ok, errors)

    @requires_audio
    def test_bgm_swapped_import_keeps_original_source_and_stamp(self):
        import numpy as np
        import soundfile as sf

        path = self.music_fixture()
        self.assertTrue(self.evaluate()[0])
        imported = next((self.root / ".godot/imported").glob("*.oggvorbisstr"))
        stamp = imported.with_suffix(".md5")
        original = {p: p.read_bytes() for p in (path, stamp, path.with_suffix(".ogg.import"))}
        before = imported.read_bytes()
        sf.write(path, 0.23 * np.sin(2 * np.pi * 660 * np.arange(96000) / 32000),
                 32000, subtype="VORBIS")
        imported.unlink()
        subprocess.run([os.environ.get("GODOT_BIN", "godot"), "--headless", "--path",
                        str(self.root), "--import"], check=True, timeout=45)
        for file, content in original.items():
            file.write_bytes(content)
        self.assertNotEqual(before, imported.read_bytes())
        self.reject("dest_md5")

    @requires_audio
    def test_bgm_loop_and_engine_readback(self):
        path = self.music_fixture()
        sidecar = path.with_suffix(".ogg.import")
        original = sidecar.read_text("utf-8")
        for key, bad in [("loop=true", ";loop=true"), ("loop=true", "loop=false"),
                         ("loop_offset=0", "loop_offset=1"), ("beat_count=0", "beat_count=4"),
                         ("bpm=0", "bpm=120")]:
            with self.subTest(key=key):
                sidecar.write_text(original.replace(key, bad), encoding="utf-8")
                self.reject(key.split("=")[0])
        sidecar.write_text(original, encoding="utf-8")
        imported = next((self.root / ".godot/imported").glob("*.oggvorbisstr"))
        imported.write_bytes(b"broken")
        self.sign_fixture(path, imported)
        self.reject("回读")
        sidecar.unlink()
        self.reject(".ogg.import")

    @requires_audio
    def test_bgm_rejects_invalid_source_even_with_matching_hash(self):
        import numpy as np
        import soundfile as sf

        path = self.music_fixture()
        good = path.read_bytes()
        for rate, channels in [(44100, 1), (32000, 2)]:
            sf.write(path, np.zeros((rate, channels)), rate, subtype="VORBIS")
            self.row["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
            self.reject("Vorbis")
        for data in (b"fake", good[:-1], good[:-40] + bytes(40)):
            path.write_bytes(data)
            self.row["sha256"] = hashlib.sha256(data).hexdigest()
            self.reject("Vorbis")
        path.write_bytes(good)
        self.reject("sha256")
        self.row["sha256"] = hashlib.sha256(good).hexdigest()
        del self.credits["title"]["license_url"]
        self.reject("license_url")
        self.credits.clear()
        self.reject("CREDITS")

    def test_package_boundaries(self):
        a, b, c = [self.root / tag for tag in "ABC"]
        a.write_bytes(b"base")
        for sfx, bgm, failures in [(2000000, 8000000, []), (2000001, 7999999, ["sfx_bytes"]),
                                   (1999999, 8000001, ["bgm_bytes"]),
                                   (2000000, 8000001, ["bgm_bytes", "total_bytes"])]:
            with self.subTest(sfx=sfx, bgm=bgm):
                for path, size in [(b, 4 + sfx), (c, 4 + sfx + bgm)]:
                    with path.open("wb") as out:
                        out.truncate(size)
                ok, errors, summary = self.evaluate(packages=(a, b, c))
                self.assertEqual(ok, not failures)
                self.assertEqual([issue.split()[0] for issue in errors], failures)
                self.assertEqual(summary["package"]["total_bytes"], sfx + bgm)

    @staticmethod
    def sign_fixture(path, imported):
        imported.with_suffix(".md5").write_text(
            f'source_md5="{hashlib.md5(path.read_bytes()).hexdigest()}"\n'
            f'dest_md5="{hashlib.md5(imported.read_bytes()).hexdigest()}"\n', encoding="utf-8")

    @requires_audio
    def test_import_warning_only_over_threshold(self):
        path = self.music_fixture()
        imported = next((self.root / ".godot/imported").glob("*.oggvorbisstr"))
        for size, count in [(7600000, 0), (7600001, 1)]:
            with imported.open("r+b") as stream:
                stream.truncate(size)
            self.sign_fixture(path, imported)
            ok, errors, summary = self.evaluate()
            self.assertTrue(ok, errors)
            self.assertEqual(summary["bgm_import_bytes"], size)
            self.assertEqual(len(summary["warnings"]), count)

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
