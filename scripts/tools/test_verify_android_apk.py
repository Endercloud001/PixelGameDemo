"""离线夹具测试：无需 Android SDK，用 mock APK ZIP 验证 verify_android_apk.ps1。

运行：
    python -B -m unittest discover -s scripts/tools -v
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = Path(__file__).resolve().parent.parent / "verify_android_apk.ps1"
MANIFEST = ROOT / "data" / "runtime_manifest.json"
MAIN_SCENE = "res://scenes/run/run.tscn"
EVENTS_ASSET = "assets/data/economy/events.json"


def find_powershell() -> list[str]:
    for name in ("pwsh", "powershell"):
        executable = shutil.which(name)
        if executable:
            return [executable]
    fallback = (
        Path(os.environ.get("SystemRoot", r"C:\Windows"))
        / "System32"
        / "WindowsPowerShell"
        / "v1.0"
        / "powershell.exe"
    )
    if fallback.is_file():
        return [str(fallback)]
    raise unittest.SkipTest("找不到 pwsh 或 Windows PowerShell")


def build_ecfg(main_scene: str) -> bytes:
    """构造 assets/project.binary 的最小合法 ECFG 头。"""
    settings = {
        "application/run/main_scene": main_scene,
        "application/config/name": "PixelGameDemo",
    }
    data = bytearray(b"ECFG")
    data += struct.pack("<I", len(settings))
    for key, value in settings.items():
        key_bytes = key.encode("utf-8")
        value_bytes = value.encode("utf-8")
        # Godot Variant::STRING 类型 ID 为 4，后接长度前缀的 UTF-8 内容。
        variant = struct.pack("<I", 4) + struct.pack("<I", len(value_bytes)) + value_bytes
        data += struct.pack("<I", len(key_bytes)) + key_bytes
        data += struct.pack("<I", len(variant)) + variant
    return bytes(data)


def load_manifest() -> dict:
    return json.loads(MANIFEST.read_text(encoding="utf-8"))


def build_apk_entries() -> dict[str, bytes]:
    """按共享清单生成完整 mock APK：项目设置、remap 及其指向文件、全部 JSON。"""
    manifest = load_manifest()
    entries: dict[str, bytes] = {"assets/project.binary": build_ecfg(MAIN_SCENE)}
    for abi in ("arm64-v8a", "x86_64"):
        for lib in ("libgodot_android.so", "libc++_shared.so"):
            entries[f"lib/{abi}/{lib}"] = b"runtime" * 1024
    for index, resource in enumerate(manifest["required_resources"]):
        path = resource[len("res://") :]
        target = f".godot/exported/mock/{index:03d}-{Path(path).name}"
        entries[f"assets/{path}.remap"] = (
            f'[remap]\n\npath="res://{target}"\n'.encode("utf-8")
        )
        entries[f"assets/{target}"] = f"mock-resource-{index}".encode("ascii")
    for resource in manifest["required_data_json"]:
        path = resource[len("res://") :]
        entries[f"assets/{path}"] = (ROOT / path).read_bytes()
    return entries


def write_apk(path: Path, entries: dict[str, bytes]) -> None:
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, data in entries.items():
            archive.writestr(name, data)


class VerifyAndroidApkTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.powershell = find_powershell()

    def setUp(self) -> None:
        self._temp = tempfile.TemporaryDirectory()
        self.addCleanup(self._temp.cleanup)
        self.temp = Path(self._temp.name)

    def make_apk(self, entries: dict[str, bytes] | None = None) -> Path:
        apk = self.temp / "mock.apk"
        write_apk(apk, build_apk_entries() if entries is None else entries)
        return apk

    def run_script(self, apk: Path, *extra: str) -> subprocess.CompletedProcess:
        command = self.powershell + [
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(SCRIPT),
            "-Apk",
            str(apk),
            "-SkipToolChecks",
            *extra,
        ]
        return subprocess.run(
            command, capture_output=True, text=True, errors="replace", cwd=ROOT
        )

    @staticmethod
    def output(result: subprocess.CompletedProcess) -> str:
        return (result.stdout or "") + "\n" + (result.stderr or "")

    @staticmethod
    def value(text: str, key: str) -> str:
        for line in text.splitlines():
            if line.startswith(key + "="):
                return line.split("=", 1)[1]
        raise AssertionError(f"输出缺少 {key}：\n{text}")

    def test_mock_apk_passes_with_headroom_and_size_metrics(self) -> None:
        result = self.run_script(self.make_apk())
        self.assertEqual(result.returncode, 0, self.output(result))
        text = self.output(result)
        self.assertIn("headroom_bytes=", text)
        self.assertEqual("unknown", self.value(text, "build_sha"))
        for metric in ("raw_bytes=", "deflate_zip_bytes=", "uncompressed_entries_bytes="):
            self.assertIn(metric, text)
        expected = len(load_manifest()["required_data_json"])
        self.assertIn(f"json_verified={expected}", text)

    def test_candidate_rejects_missing_or_mismatched_embedded_sha(self) -> None:
        expected = "a" * 40
        missing = self.run_script(self.make_apk(), "-BuildSha", expected)
        self.assertNotEqual(missing.returncode, 0, self.output(missing))
        self.assertIn("assets/BUILD_INFO.txt", self.output(missing))

        entries = build_apk_entries()
        actual = "b" * 40
        entries["assets/BUILD_INFO.txt"] = f"BUILD_SHA={actual}\nBUILD_DIRTY=false\n".encode()
        wrong = self.run_script(self.make_apk(entries), "-BuildSha", expected)
        self.assertNotEqual(wrong.returncode, 0, self.output(wrong))
        self.assertIn("APK build SHA mismatch", self.output(wrong))
        matching = self.run_script(self.make_apk(entries), "-BuildSha", actual)
        self.assertEqual(matching.returncode, 0, self.output(matching))
        self.assertEqual(actual, self.value(self.output(matching), "build_sha"))

    def test_missing_required_json_names_the_path_and_fails(self) -> None:
        entries = build_apk_entries()
        del entries[EVENTS_ASSET]
        result = self.run_script(self.make_apk(entries))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(EVENTS_ASSET, self.output(result))

    def test_corrupted_json_fails(self) -> None:
        entries = build_apk_entries()
        entries[EVENTS_ASSET] = b'{"version": 1, '
        result = self.run_script(self.make_apk(entries))
        self.assertNotEqual(result.returncode, 0)
        text = self.output(result)
        self.assertIn("Invalid JSON", text)
        self.assertIn(EVENTS_ASSET, text)

    def test_content_gate_excludes_only_compressed_runtime_bytes(self) -> None:
        entries = build_apk_entries()
        entries["lib/arm64-v8a/libplugin.so"] = b"plugin" * 400
        entries["classes.dex"] = b"dex" * 200
        apk = self.make_apk(entries)
        with zipfile.ZipFile(apk) as archive:
            engine = sum(e.compress_size for e in archive.infolist()
                         if e.filename.endswith(("/libgodot_android.so", "/libc++_shared.so")))
        content = apk.stat().st_size - engine
        report = self.temp / "metrics.json"
        result = self.run_script(apk, "-MaxBytes", str(content), "-WriteBaselinePath", str(report))
        self.assertEqual(result.returncode, 0, self.output(result))
        metrics = json.loads(report.read_text(encoding="utf-8-sig"))
        self.assertEqual(metrics["engine_bytes"], engine)
        self.assertEqual(metrics["content_bytes"], content)
        self.assertEqual(metrics["headroom_bytes"], 0)
        over = self.run_script(apk, "-MaxBytes", str(content - 1))
        self.assertNotEqual(over.returncode, 0)
        self.assertIn("hard limit", self.output(over))

    def test_missing_runtime_is_not_a_discount(self) -> None:
        entries = build_apk_entries()
        del entries["lib/x86_64/libgodot_android.so"]
        result = self.run_script(self.make_apk(entries))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Missing engine", self.output(result))

    def test_over_max_bytes_is_a_hard_failure(self) -> None:
        result = self.run_script(self.make_apk(), "-MaxBytes", "100")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("hard limit", self.output(result))

    def test_baseline_reports_sha_and_entry_growth(self) -> None:
        baseline = self.temp / "baseline.json"
        first = self.run_script(self.make_apk(), "-WriteBaselinePath", str(baseline))
        self.assertEqual(first.returncode, 0, self.output(first))
        self.assertTrue(baseline.is_file())
        saved = json.loads(baseline.read_text(encoding="utf-8-sig"))
        self.assertEqual(len(saved["apk_sha256"]), 64)
        self.assertTrue(saved.get("build_sha"))
        self.assertIn("entries", saved)

        entries = build_apk_entries()
        payload = json.loads(entries[EVENTS_ASSET].decode("utf-8"))
        payload["fixture_padding"] = "".join(
            hashlib.sha256(str(index).encode("ascii")).hexdigest()
            for index in range(64)
        )
        entries[EVENTS_ASSET] = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        result = self.run_script(
            self.make_apk(entries), "-BaselinePath", str(baseline)
        )
        self.assertEqual(result.returncode, 0, self.output(result))
        text = self.output(result)
        self.assertIn(f"baseline_sha256={saved['apk_sha256']}", text)
        self.assertGreater(int(self.value(text, "delta_raw_bytes")), 0)
        self.assertGreater(int(self.value(text, "delta_uncompressed_bytes")), 0)
        self.assertIn("growth_entry_1=assets/data/economy/events.json", text)

    def test_baseline_rejects_missing_or_invalid_apk_sha256(self) -> None:
        baseline = self.temp / "bad_baseline.json"
        baseline.write_text(
            json.dumps(
                {
                    "apk_sha256": "not-a-sha",
                    "raw_bytes": 1,
                    "deflate_zip_bytes": 1,
                    "uncompressed_entries_bytes": 1,
                    "entries": [],
                }
            ),
            encoding="utf-8",
        )
        result = self.run_script(self.make_apk(), "-BaselinePath", str(baseline))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("apk_sha256", self.output(result))


if __name__ == "__main__":
    unittest.main()
