"""离线单元测试：不连接真实设备，只验证 `run_android_24_nodes.py` 的纯函数与 CLI。

运行：
    python -B -m unittest scripts/tools/test_run_android_24_nodes.py -v
"""

from __future__ import annotations

import sys
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import run_android_24_nodes as subject  # noqa: E402


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = Path(__file__).resolve().parent / "run_android_24_nodes.py"
GREEN = subject.RESTART_FILL_RGB
WHITE = (235, 235, 235)


def make_raw(
    screen_w: int,
    screen_h: int,
    pixels: dict[tuple[int, int], tuple[int, int, int]] | None = None,
    header_length: int = 12,
) -> bytes:
    """构造带头的 raw screencap 缓冲区，默认黑色像素。"""
    body = bytearray(screen_w * screen_h * 4)
    for (px, py), (r, g, b) in (pixels or {}).items():
        index = (py * screen_w + px) * 4
        body[index : index + 3] = bytes((r, g, b))
    return b"\x00" * header_length + bytes(body)


def paint_viewport_points(
    screen_w: int,
    screen_h: int,
    mapping: subject.ViewportMapping,
    points,
    rgb,
) -> bytes:
    pixels = {
        subject.viewport_to_pixel(vx, vy, mapping): rgb
        for vx, vy in points
    }
    return make_raw(screen_w, screen_h, pixels)


class WmSizeTests(unittest.TestCase):
    def test_prefers_override_size(self):
        output = (
            "Physical size: 2400x1080\r\n"
            "Override size: 1920x1080\r\n"
        )
        self.assertEqual(subject.parse_wm_size(output), (1920, 1080))

    def test_physical_size_when_no_override(self):
        self.assertEqual(
            subject.parse_wm_size("Physical size: 1080x2400\n"), (1080, 2400)
        )

    def test_unknown_output_returns_none(self):
        self.assertIsNone(subject.parse_wm_size("error: no devices\n"))

    def test_landscape_resolution_rotates_portrait(self):
        self.assertEqual(subject.landscape_resolution(1080, 2400), (2400, 1080))
        self.assertEqual(subject.landscape_resolution(2400, 1080), (2400, 1080))


class ViewportMappingTests(unittest.TestCase):
    def test_2400x1080_matches_legacy_offsets(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        self.assertEqual(mapping.scale, 6)
        self.assertEqual((mapping.offset_x, mapping.offset_y), (240, 0))
        # 旧脚本的 px = 240 + vx * 6。
        self.assertEqual(subject.viewport_to_pixel(98, 153, mapping), (828, 918))

    def test_1920x1080_has_no_horizontal_gutter(self):
        mapping = subject.compute_viewport_mapping(1920, 1080)
        self.assertEqual(mapping.scale, 6)
        self.assertEqual((mapping.offset_x, mapping.offset_y), (0, 0))

    def test_scale_is_at_least_one_and_centers_gutters(self):
        mapping = subject.compute_viewport_mapping(400, 300)
        self.assertEqual(mapping.scale, 1)
        self.assertEqual((mapping.offset_x, mapping.offset_y), (40, 60))
        self.assertEqual(subject.viewport_to_pixel(320, 180, mapping), (360, 240))

    def test_invalid_screen_size_raises(self):
        with self.assertRaises(ValueError):
            subject.compute_viewport_mapping(0, 1080)


class RestartScreenTests(unittest.TestCase):
    def test_sample_points_stay_inside_fill_and_off_centered_text(self):
        left, top, right, bottom = subject.RESTART_FILL_RECT
        # "同种子重开" 5 个 10px 字形居中后的近似覆盖区。
        text_left, text_top, text_right, text_bottom = 73.0, 148.0, 123.0, 158.0
        points = subject.restart_fill_sample_points()
        self.assertGreaterEqual(len(points), 4)
        for x, y in points:
            self.assertTrue(left <= x <= right and top <= y <= bottom, (x, y))
            self.assertFalse(
                text_left <= x <= text_right and text_top <= y <= text_bottom,
                f"sample point ({x}, {y}) risks covering a glyph",
            )

    def test_green_fill_edges_pass_even_when_center_is_text(self):
        mapping = subject.compute_viewport_mapping(320, 180)
        raw = paint_viewport_points(
            320, 180, mapping, subject.restart_fill_sample_points(), GREEN
        )
        # 旧实现采样的按钮中心落在白色文字上；新实现必须不受其影响。
        center_x, center_y = subject.viewport_to_pixel(98, 153, mapping)
        raw = bytearray(raw)
        center_index = 12 + (center_y * 320 + center_x) * 4
        raw[center_index : center_index + 3] = bytes(WHITE)
        self.assertTrue(subject.is_restart_screen(bytes(raw), mapping))

    def test_text_or_gray_fill_is_rejected(self):
        mapping = subject.compute_viewport_mapping(320, 180)
        for rgb in (WHITE, (100, 100, 110)):
            with self.subTest(rgb=rgb):
                raw = paint_viewport_points(
                    320, 180, mapping, subject.restart_fill_sample_points(), rgb
                )
                self.assertFalse(subject.is_restart_screen(raw, mapping))

    def test_majority_hit_tolerates_one_stray_sample(self):
        mapping = subject.compute_viewport_mapping(320, 180)
        points = subject.restart_fill_sample_points()
        raw = bytearray(
            paint_viewport_points(320, 180, mapping, points[1:], GREEN)
        )
        self.assertTrue(subject.is_restart_screen(bytes(raw), mapping))

    def test_short_raw_buffer_is_not_restart(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        self.assertFalse(subject.is_restart_screen(b"\x00" * 32, mapping))


class RawScreencapTests(unittest.TestCase):
    def test_header_length_is_derived_from_detected_resolution(self):
        raw = make_raw(1920, 1080, {(48, 48): (220, 20, 20)}, header_length=12)
        self.assertEqual(subject.raw_screencap_header_length(raw, 1920, 1080), 12)
        self.assertEqual(subject.sample_raw_rgb(raw, 1920, 1080, 48, 48), (220, 20, 20))

    def test_battle_probe_checks_room_floor_on_letterboxed_display(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        raw = paint_viewport_points(
            2400, 1080, mapping, [(x, 173) for x in (115, 160, 205)], subject.ROOM_FLOOR_RGB
        )
        self.assertTrue(subject.is_battle_screen(raw, mapping))

    def test_battle_probe_rejects_a_menu_with_a_matching_pixel(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        raw = paint_viewport_points(
            2400, 1080, mapping, [(160, 173)], subject.ROOM_FLOOR_RGB
        )
        self.assertFalse(subject.is_battle_screen(raw, mapping))

    def test_short_buffer_raises(self):
        with self.assertRaises(ValueError):
            subject.raw_screencap_header_length(100, 320, 180)


class FpsAndMemoryTests(unittest.TestCase):
    def test_logcat_separates_engine_warning_from_script_error(self):
        warning = "12-08 06:42:35.882 12041 12090 E godot : USER WARNING: Failed to load cached shader, recompiling."
        location = "12-08 06:42:35.882 12041 12090 E godot :    at: _load_from_cache"
        error = "12-08 06:42:36.882 12041 12090 E godot : SCRIPT ERROR: Invalid call"
        errors, warnings = subject.classify_logcat("\n".join((warning, location, error)))
        self.assertEqual(errors, [error])
        self.assertEqual(warnings, [warning])

    def test_fps_bins_use_complete_seconds(self):
        start_ns = 1_000_000_000
        end_ns = 3_500_000_000
        frames = [
            0,
            start_ns,
            1_400_000_000,
            1_900_000_000,
            2_200_000_000,
            2_900_000_000,
            3_400_000_000,
        ]
        stats = subject.compute_battle_fps(frames, start_ns, end_ns)
        assert stats is not None
        self.assertEqual(stats["duration_s"], 2.5)
        self.assertEqual(stats["frame_count"], 6)
        self.assertEqual(stats["complete_seconds"], 2)
        self.assertEqual(stats["per_second_fps"], [3, 2])
        self.assertEqual(stats["min_complete_second_fps"], 2)
        self.assertEqual(stats["avg_fps"], 2.0)

    def test_fps_returns_none_for_invalid_interval(self):
        self.assertIsNone(subject.compute_battle_fps([], None, 1))
        self.assertIsNone(subject.compute_battle_fps([], 2, 2))

    def test_parse_pss_from_meminfo(self):
        meminfo = (
            "** MEMINFO in pid 1234 [org.pixelgamedemo.vs1] **\n"
            "                   Pss  Private  Private  SwapPss\n"
            "TOTAL PSS:   123456  TOTAL RSS:  234567  TOTAL SWAP PSS: 0\n"
        )
        self.assertEqual(subject.parse_pss_kb(meminfo), 123456)
        self.assertIsNone(subject.parse_pss_kb("no totals here"))


class OutputAndDiscoveryTests(unittest.TestCase):
    def test_default_out_dir_is_gitignored_reports_bucket(self):
        now = datetime(2026, 12, 7, 12, 0, 0, tzinfo=timezone.utc)
        self.assertEqual(
            subject.default_out_dir(now=now),
            ROOT / "reports" / "android-20261207T120000Z",
        )
        self.assertIn("reports/", (ROOT / ".gitignore").read_text(encoding="utf-8"))

    def test_explicit_adb_wins(self):
        explicit = ROOT / "custom" / subject.adb_executable_name()
        self.assertEqual(
            subject.discover_adb(str(explicit), env={}, which=lambda _: "ignored"),
            explicit,
        )

    def test_android_home_and_godot_settings_and_path_fallbacks(self):
        adb_name = subject.adb_executable_name()
        with tempfile.TemporaryDirectory() as temp:
            temp_path = Path(temp)
            sdk_adb = temp_path / "sdk" / "platform-tools" / adb_name
            sdk_adb.parent.mkdir(parents=True)
            sdk_adb.write_bytes(b"")
            self.assertEqual(
                subject.discover_adb(
                    env={"ANDROID_HOME": str(temp_path / "sdk")},
                    settings_path=temp_path / "missing.tres",
                    which=lambda _: None,
                ),
                sdk_adb,
            )

            settings = temp_path / "editor_settings-4.3.tres"
            settings.write_text(
                'export/android/android_sdk_path = "%s"\n'
                % (temp_path / "sdk").as_posix(),
                encoding="utf-8",
            )
            self.assertEqual(
                subject.discover_adb(
                    env={},
                    settings_path=settings,
                    which=lambda _: None,
                ),
                sdk_adb,
            )

            path_adb = temp_path / "path" / adb_name
            path_adb.parent.mkdir()
            path_adb.write_bytes(b"")
            self.assertEqual(
                subject.discover_adb(
                    env={},
                    settings_path=temp_path / "missing.tres",
                    which=lambda _: str(path_adb),
                ),
                path_adb,
            )

    def test_discover_adb_raises_when_missing(self):
        with tempfile.TemporaryDirectory() as temp:
            with self.assertRaises(FileNotFoundError):
                subject.discover_adb(
                    env={},
                    settings_path=Path(temp) / "missing.tres",
                    which=lambda _: None,
                )

    def test_help_cli_exits_zero(self):
        import subprocess

        result = subprocess.run(
            [sys.executable, "-B", str(SCRIPT), "--help"],
            capture_output=True,
            text=True,
            errors="replace",
            cwd=ROOT,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--adb", result.stdout)
        self.assertIn("--out-dir", result.stdout)


if __name__ == "__main__":
    unittest.main()
