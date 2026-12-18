"""离线单元测试：不连接真实设备，只验证 `run_android_24_nodes.py` 的纯函数与 CLI。

运行：
    python -B -m unittest scripts/tools/test_run_android_24_nodes.py -v
"""

from __future__ import annotations

import json
import queue
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import Mock, call, patch

sys.path.insert(0, str(Path(__file__).resolve().parent))

import run_android_24_nodes as subject  # noqa: E402

try:  # 可选依赖：没装 PyYAML 时跳过工作流契约测试。
    import yaml
except ImportError:  # pragma: no cover - 取决于本机环境
    yaml = None


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = Path(__file__).resolve().parent / "run_android_24_nodes.py"
GREEN = subject.RESTART_FILL_RGB
WHITE = (235, 235, 235)
# 主控 reports/stage7-wave1-control/preview-bdd779ffbf0d/mumu/route-smoke/
# godot-live.log 中林海正式瓦片战斗房进入 (0,0) 后的首条状态日志。
COORDINATOR_BATTLE_STATE_LINE = (
    'RUN_BATTLE_STATE {"floor":0,"foes":[[1111.59985351562,-84,false],'
    '[956.999694824219,-30,false]],"grounded":true,"hp":30,"node":0,'
    '"shots":[],"vx":0,"x":64,"y":314}'
)


class WeaponCheckpointTests(unittest.TestCase):
    def test_three_step_swap_and_fixed_footer(self):
        mapping = subject.compute_viewport_mapping(640, 360)
        adb = Mock()
        self.assertEqual(subject.RESTART_FILL_RECT, (98, 286, 294, 326))
        self.assertEqual(subject.FIRST_RESUME_FILL, (374, 68, 474, 108))
        self.assertEqual(subject.EMPTY_SLOT_FILLS[2], (374, 232, 602, 272))
        self.assertEqual(subject.SEED_CONFIRM_FILL, (128, 256, 304, 300))
        for weapon, x in (("bow", 397), ("staff", 551)):
            with patch.object(subject, "tap_viewport") as tap, patch.object(subject.time, "sleep"):
                subject.reshape_weapon(adb, mapping, weapon)
            self.assertEqual(tap.call_args_list, [
                call(adb, mapping, 432, 196), call(adb, mapping, x, 176),
                call(adb, mapping, 528, 330),
            ])

    def test_invalid_checkpoint_is_reported_as_route_failure(self):
        for invalid in ("truncated", "{}"):
            adb = Mock()
            adb.shell.side_effect = ["run_slot_0.json", invalid]
            with self.assertRaisesRegex(RuntimeError, "Invalid saved checkpoint run_slot_0.json"):
                subject.read_run_checkpoints(adb, "game")

    def test_meminfo_must_start_and_end_inside_window(self):
        samples = [{"start_epoch": start, "end_epoch": end, "kib": 200}
                   for start, end in [(10, 12), (11, 12), (11, 13), (12, 14), (13, 14)]]
        self.assertEqual(subject.window_pss_samples(samples, 11, 13), samples[1:3])
        self.assertEqual(subject.window_pss_samples(samples, None, 13), [])

    def test_persisted_swap_requires_expected_weapon_and_map_phase(self):
        payload = {"resume_phase": "map", "run_state": {"weapon_id": "staff"}}
        save = {"revision": 10, "payload": payload}
        self.assertEqual(subject.assert_weapon_checkpoint(save, "staff"),
                         {"weapon_id": "staff", "revision": 10})
        with self.assertRaises(RuntimeError):
            subject.assert_weapon_checkpoint(save, "bow")
        payload["resume_phase"] = "weapon_reselect"
        with self.assertRaises(RuntimeError):
            subject.assert_weapon_checkpoint(save, "staff")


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


class SaveMenuEntryTests(unittest.TestCase):
    def test_starts_default_seed_in_first_empty_row_without_touching_existing_save(self):
        mapping = subject.compute_viewport_mapping(640, 360)
        first_row, second_row, _ = subject.EMPTY_SLOT_FILLS
        # The first row's narrow resume button only matches the left edge.
        mixed_slots = (*subject.restart_fill_sample_points(first_row)[:2],
                       *subject.restart_fill_sample_points(second_row))
        screens = [
            paint_viewport_points(640, 360, mapping, subject.restart_fill_sample_points(rect), GREEN)
            for rect in [subject.TITLE_START_FILL, subject.SEED_CONFIRM_FILL]
        ]
        screens.insert(1, paint_viewport_points(640, 360, mapping, mixed_slots, GREEN))
        adb = Mock()
        with patch.object(subject, "capture_raw", side_effect=screens), \
                patch.object(subject, "tap_viewport") as tap, patch.object(subject.time, "sleep"):
            subject.start_run_from_title(adb, mapping)
        self.assertEqual([call.args[2:] for call in tap.call_args_list],
                         [(127.0, 140.0), (488.0, 170.0), (137, 195), (216.0, 278.0)])

    def test_resume_requires_narrow_green_button_next_to_abandon(self):
        mapping = subject.compute_viewport_mapping(1280, 720)
        resume = subject.FIRST_RESUME_FILL
        empty = subject.EMPTY_SLOT_FILLS[0]

        def fill_rect(rect, rgb):
            left, top, right, bottom = map(int, rect)
            return {
                subject.viewport_to_pixel(x, y, mapping): rgb
                for x in range(left, right)
                for y in range(top, bottom)
            }

        # A wide green button also covers all six narrow sampling points.
        wide = make_raw(1280, 720, fill_rect(empty, GREEN))
        self.assertIsNone(subject.find_save_menu_button(wide, mapping, (resume,)))
        self.assertEqual(subject.find_save_menu_button(wide, mapping, (empty,)), (488, 88))

        pixels = fill_rect(resume, GREEN)
        pixels[subject.viewport_to_pixel(*subject.FIRST_SLOT_RIGHT_PROBE, mapping)] = subject.SLOT_ABANDON_RGB
        narrow = make_raw(1280, 720, pixels)
        self.assertEqual(subject.find_save_menu_button(narrow, mapping, (resume,)), (424, 88))
        self.assertIsNone(subject.find_save_menu_button(narrow, mapping, (empty,)))

        cleanup = make_raw(1280, 720, fill_rect(empty, subject.SLOT_ABANDON_RGB))
        self.assertIsNone(subject.find_save_menu_button(cleanup, mapping, (resume, empty)))


class ForceStopResumeTests(unittest.TestCase):
    def test_cold_resume_orders_adb_title_resume_and_map_checks(self):
        adb, mapping = Mock(), subject.compute_viewport_mapping(640, 360)
        entry = subject.ROUTE[1]
        with patch.object(subject, "tap_save_menu_button", return_value=True) as tap, \
                patch.object(subject, "wait_for_map", return_value=True) as wait:
            adb.attach_mock(tap, "tap_button")
            adb.attach_mock(wait, "wait_for_map")
            subject.force_stop_cold_resume(adb, mapping, "app.pkg", "app.pkg/App", entry)
        self.assertEqual(adb.mock_calls, [
            call.shell("am", "force-stop", "app.pkg"),
            call.shell("am", "start", "-W", "-n", "app.pkg/App"),
            call.tap_button(adb, mapping, (subject.TITLE_START_FILL,), timeout=25),
            call.tap_button(adb, mapping, (subject.FIRST_RESUME_FILL,)),
            call.wait_for_map(adb, mapping, entry, timeout=10),
        ])

    def test_second_force_stop_follows_first_battle_entry_and_both_use_same_node(self):
        adb, mapping = Mock(), subject.compute_viewport_mapping(640, 360)
        entry = subject.ROUTE[1]
        record = subject.force_stop_record(True)
        messages = queue.Queue()
        messages.put("stale battle state from killed process")
        order = Mock()
        with patch.object(subject, "force_stop_cold_resume", order.resume), \
                patch.object(subject, "enter_battle", order.enter):
            subject.verify_force_stop_resume(adb, mapping, "app.pkg", "app.pkg/App", entry, record, messages)
        self.assertTrue(messages.empty())
        self.assertEqual(order.mock_calls, [
            call.resume(adb, mapping, "app.pkg", "app.pkg/App", entry),
            call.enter(adb, mapping, entry, messages),
            call.resume(adb, mapping, "app.pkg", "app.pkg/App", entry),
            call.enter(adb, mapping, entry, messages),
        ])
        self.assertEqual(record["completed_steps"], ["non_combat_checkpoint", "battle_rollback"])
        self.assertEqual(record["active_step"], "complete_reentered_battle")
        self.assertFalse(record["passed"])

    def test_evidence_gate_requires_both_force_stops_and_battle_completion(self):
        self.assertFalse(subject.build_parser().parse_args([]).verify_force_stop_resume)
        self.assertTrue(subject.build_parser().parse_args(["--verify-force-stop-resume"]).verify_force_stop_resume)
        disabled = subject.force_stop_record(False)
        self.assertIsNone(disabled["passed"])
        self.assertEqual(disabled["method"], "adb shell am force-stop")
        record = subject.force_stop_record(True)
        self.assertEqual(record["checkpoint"], {"floor_index": 0, "node_index": 1})
        evidence = make_evidence(schema_version=4, force_stop_resume=record)
        self.assertIn("force_stop_resume 尚未通过", subject.validate_evidence_report(evidence))
        record.update(passed=True, completed_steps=["non_combat_checkpoint"])
        self.assertIn("force_stop_resume 的强杀方式、检查点或步骤不一致", subject.validate_evidence_report(evidence))
        record["completed_steps"].append("battle_rollback")
        self.assertEqual(subject.validate_evidence_report(evidence), [])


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
        self.assertEqual(mapping.scale, 3)
        self.assertEqual((mapping.offset_x, mapping.offset_y), (240, 0))
        # 旧脚本的 px = 240 + vx * 6。
        self.assertEqual(subject.viewport_to_pixel(196, 306, mapping), (828, 918))

    def test_1920x1080_has_no_horizontal_gutter(self):
        mapping = subject.compute_viewport_mapping(1920, 1080)
        self.assertEqual(mapping.scale, 3)
        self.assertEqual((mapping.offset_x, mapping.offset_y), (0, 0))

    def test_scale_is_at_least_one_and_centers_gutters(self):
        mapping = subject.compute_viewport_mapping(800, 600)
        self.assertEqual(mapping.scale, 1)
        self.assertEqual((mapping.offset_x, mapping.offset_y), (80, 120))
        self.assertEqual(subject.viewport_to_pixel(640, 360, mapping), (720, 480))

    def test_invalid_screen_size_raises(self):
        with self.assertRaises(ValueError):
            subject.compute_viewport_mapping(0, 1080)


class RestartScreenTests(unittest.TestCase):
    def test_sample_points_stay_inside_fill_and_off_centered_text(self):
        left, top, right, bottom = subject.RESTART_FILL_RECT
        # "同种子重开" 5 个 16px 字形居中后的近似覆盖区。
        text_left, text_top, text_right, text_bottom = 156.0, 298.0, 236.0, 314.0
        points = subject.restart_fill_sample_points()
        self.assertGreaterEqual(len(points), 4)
        for x, y in points:
            self.assertTrue(left <= x <= right and top <= y <= bottom, (x, y))
            self.assertFalse(
                text_left <= x <= text_right and text_top <= y <= text_bottom,
                f"sample point ({x}, {y}) risks covering a glyph",
            )

    def test_green_fill_edges_pass_even_when_center_is_text(self):
        mapping = subject.compute_viewport_mapping(640, 360)
        raw = paint_viewport_points(
            640, 360, mapping, subject.restart_fill_sample_points(), GREEN
        )
        # 旧实现采样的按钮中心落在白色文字上；新实现必须不受其影响。
        center_x, center_y = subject.viewport_to_pixel(196, 306, mapping)
        raw = bytearray(raw)
        center_index = 12 + (center_y * 640 + center_x) * 4
        raw[center_index : center_index + 3] = bytes(WHITE)
        self.assertTrue(subject.is_restart_screen(bytes(raw), mapping))

    def test_text_or_gray_fill_is_rejected(self):
        mapping = subject.compute_viewport_mapping(640, 360)
        for rgb in (WHITE, (100, 100, 110)):
            with self.subTest(rgb=rgb):
                raw = paint_viewport_points(
                    640, 360, mapping, subject.restart_fill_sample_points(), rgb
                )
                self.assertFalse(subject.is_restart_screen(raw, mapping))

    def test_majority_hit_tolerates_one_stray_sample(self):
        mapping = subject.compute_viewport_mapping(640, 360)
        points = subject.restart_fill_sample_points()
        raw = bytearray(
            paint_viewport_points(640, 360, mapping, points[1:], GREEN)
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
            2400, 1080, mapping, [(x, 346) for x in (230, 320, 410)], subject.ROOM_FLOOR_RGB
        )
        self.assertTrue(subject.is_battle_screen(raw, mapping))

    def test_battle_probe_rejects_a_menu_with_a_matching_pixel(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        raw = paint_viewport_points(
            2400, 1080, mapping, [(320, 346)], subject.ROOM_FLOOR_RGB
        )
        self.assertFalse(subject.is_battle_screen(raw, mapping))

    def test_battle_probe_accepts_every_room_theme_floor(self):
        # 第 2 层按 route.variant 切换 RoomTheme，战斗地板色必须是全部合法主题。
        self.assertEqual(
            subject.ROOM_FLOOR_RGB_BY_THEME,
            {
                "default": (85, 93, 111),
                "fantasy_beast": (47, 84, 45),
                "robot": (58, 70, 90),
            },
        )
        mapping = subject.compute_viewport_mapping(2400, 1080)
        for theme, floor_rgb in subject.ROOM_FLOOR_RGB_BY_THEME.items():
            raw = paint_viewport_points(
                2400, 1080, mapping, [(x, 346) for x in (230, 320, 410)], floor_rgb
            )
            with self.subTest(theme=theme):
                self.assertTrue(subject.is_battle_screen(raw, mapping))

    def test_battle_probe_rejects_a_non_battle_color_on_the_floor_probe_row(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        raw = paint_viewport_points(
            2400, 1080, mapping,
            [(x, 346) for x in (230, 320, 410)], subject.MENU_BACKGROUND_RGB,
        )
        self.assertFalse(subject.is_battle_screen(raw, mapping))

    def test_battle_probe_rejects_mixed_theme_floor_samples(self):
        # 三个采样点分别命中不同主题色时，没有任何一种合法地板色覆盖全部三点。
        mapping = subject.compute_viewport_mapping(2400, 1080)
        theme_rgbs = list(subject.ROOM_FLOOR_RGB_BY_THEME.values())
        self.assertGreaterEqual(len(theme_rgbs), 3)
        raw = make_raw(
            2400,
            1080,
            {
                subject.viewport_to_pixel(230, 346, mapping): theme_rgbs[0],
                subject.viewport_to_pixel(320, 346, mapping): theme_rgbs[1],
                subject.viewport_to_pixel(410, 346, mapping): theme_rgbs[2],
            },
        )
        self.assertFalse(subject.is_battle_screen(raw, mapping))

    def test_short_buffer_raises(self):
        with self.assertRaises(ValueError):
            subject.raw_screencap_header_length(100, 640, 360)


class BattleEntryStateTests(unittest.TestCase):
    """林海正式瓦片主题下用 RUN_BATTLE_STATE 确认进战，旧主题探针保持兼容。"""

    def test_parsed_state_matches_only_the_entered_floor_and_node(self):
        self.assertTrue(
            subject.battle_state_matches_entry(
                COORDINATOR_BATTLE_STATE_LINE, subject.ROUTE[0]
            )
        )
        self.assertFalse(
            subject.battle_state_matches_entry(
                COORDINATOR_BATTLE_STATE_LINE, subject.ROUTE[1]
            )
        )
        self.assertFalse(
            subject.battle_state_matches_entry(
                'RUN_BATTLE_STATE {"floor": 1, "node": 0}', subject.ROUTE[0]
            )
        )
        self.assertFalse(
            subject.battle_state_matches_entry(
                "RUN_BATTLE_FRAMES floor=0 node=0 fps=[60]", subject.ROUTE[0]
            )
        )
        self.assertFalse(
            subject.battle_state_matches_entry("RUN_BATTLE_STATE {broken", subject.ROUTE[0])
        )

    def test_enter_battle_accepts_state_log_for_tiled_linhai_room_without_color_probe(self):
        mapping = subject.compute_viewport_mapping(1920, 1080)
        tiled_floor = paint_viewport_points(
            1920, 1080, mapping, [(x, 346) for x in (230, 320, 410)], (52, 58, 52)
        )
        self.assertFalse(subject.is_battle_screen(tiled_floor, mapping))
        messages: queue.Queue = queue.Queue()
        entry = subject.ROUTE[0]

        def tap_and_enter(_adb, _mapping, vx, vy):
            self.assertEqual((vx, vy), subject.node_tap_viewport(0, 0))
            messages.put(COORDINATOR_BATTLE_STATE_LINE)

        with patch.object(subject, "tap_viewport", side_effect=tap_and_enter) as tap, \
                patch.object(
                    subject, "capture_raw", return_value=tiled_floor
                ) as capture:
            subject.enter_battle(Mock(), mapping, entry, messages, timeout=0.1)
        tap.assert_called_once()
        capture.assert_not_called()

    def test_enter_battle_drains_stale_state_before_tap_and_times_out_without_fresh_state(self):
        mapping = subject.compute_viewport_mapping(640, 360)
        messages: queue.Queue = queue.Queue()
        # 上一次同节点尝试遗留的状态不能被当成本次进战证据。
        messages.put(COORDINATOR_BATTLE_STATE_LINE)
        with patch.object(subject, "tap_viewport") as tap, \
                self.assertRaisesRegex(RuntimeError, r"Battle did not start at \(0, 0\)"):
            subject.enter_battle(Mock(), mapping, subject.ROUTE[0], messages, timeout=0.01)
        tap.assert_called_once()

    def test_enter_battle_rejects_state_for_another_node_until_timeout(self):
        mapping = subject.compute_viewport_mapping(640, 360)
        messages: queue.Queue = queue.Queue()

        def tap_and_wrong_node(_adb, _mapping, vx, vy):
            messages.put(
                'RUN_BATTLE_STATE {"floor": 0, "node": 1, "x": 64, '
                '"y": 314, "grounded": true, "vx": 0, "foes": [], "shots": []}'
            )

        with patch.object(subject, "tap_viewport", side_effect=tap_and_wrong_node), \
                self.assertRaisesRegex(RuntimeError, r"Battle did not start at \(0, 0\)"):
            subject.enter_battle(Mock(), mapping, subject.ROUTE[0], messages, timeout=0.02)

    def test_enter_battle_legacy_fallback_accepts_all_old_theme_floors(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        for theme, floor_rgb in subject.ROOM_FLOOR_RGB_BY_THEME.items():
            raw = paint_viewport_points(
                2400, 1080, mapping, [(x, 346) for x in (230, 320, 410)], floor_rgb
            )
            with self.subTest(theme=theme), \
                    patch.object(subject, "capture_raw", return_value=raw):
                subject.enter_battle(Mock(), mapping, subject.ROUTE[0], timeout=0.05)

    def test_enter_battle_legacy_fallback_rejects_map_background_on_timeout(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        map_raw = paint_viewport_points(
            2400, 1080, mapping, [(x, 346) for x in (230, 320, 410)],
            subject.MENU_BACKGROUND_RGB,
        )
        with patch.object(subject, "capture_raw", return_value=map_raw), \
                patch.object(subject.time, "sleep"), \
                self.assertRaisesRegex(RuntimeError, r"Battle did not start at \(0, 0\)"):
            subject.enter_battle(Mock(), mapping, subject.ROUTE[0], timeout=0.01)

    def test_fight_does_not_bail_out_when_tiled_screen_misses_legacy_floor_probe(self):
        mapping = subject.compute_viewport_mapping(640, 360)
        tiled_floor = paint_viewport_points(
            640, 360, mapping, [(x, 346) for x in (230, 320, 410)], (52, 58, 52)
        )

        class FakeMessages:
            def __init__(self) -> None:
                self.queue = [queue.Empty, "RUN_BATTLE_FRAMES floor=0 node=1 fps=[60, 59]"]
                self.get_calls = 0

            def get(self, timeout=None):
                self.get_calls += 1
                if not self.queue:
                    raise queue.Empty
                item = self.queue.pop(0)
                if item is queue.Empty:
                    raise queue.Empty
                return item

        messages = FakeMessages()
        keyboard = Mock()
        with patch.object(subject.time, "monotonic", side_effect=list(range(100, 200))), \
                patch.object(
                    subject, "capture_raw", return_value=tiled_floor
                ) as capture:
            attacks = subject.fight(
                Mock(), mapping, 45, keyboard, messages, 0, 1, "longsword"
            )
        self.assertEqual(attacks, 0)
        self.assertEqual(messages.queue, [])
        self.assertGreaterEqual(messages.get_calls, 2)
        capture.assert_not_called()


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


class ResidentScreenProbeTests(unittest.TestCase):
    """驻留界面探针：命中对应色块，且不被其他界面的颜色误判。"""

    RESOLUTIONS = ((2400, 1080), (1920, 1080), (800, 480))

    def _probe(self, screen_w, screen_h, point, rgb):
        mapping = subject.compute_viewport_mapping(screen_w, screen_h)
        raw = paint_viewport_points(screen_w, screen_h, mapping, [point], rgb)
        return mapping, raw

    def test_shop_probe_hits_fill_and_rejects_background(self):
        for screen_w, screen_h in self.RESOLUTIONS:
            with self.subTest(size=(screen_w, screen_h)):
                mapping, raw = self._probe(
                    screen_w, screen_h, subject.SHOP_SERVICE_PROBE, subject.SHOP_SERVICE_FILL_RGB
                )
                self.assertTrue(subject.is_shop_screen(raw, mapping))
                mapping, raw = self._probe(
                    screen_w, screen_h, subject.SHOP_SERVICE_PROBE, subject.MENU_BACKGROUND_RGB
                )
                self.assertFalse(subject.is_shop_screen(raw, mapping))

    def test_rest_probe_hits_background_and_rejects_fill(self):
        for screen_w, screen_h in self.RESOLUTIONS:
            with self.subTest(size=(screen_w, screen_h)):
                mapping, raw = self._probe(
                    screen_w, screen_h, subject.REST_BACKGROUND_PROBE, subject.MENU_BACKGROUND_RGB
                )
                self.assertTrue(subject.is_rest_screen(raw, mapping))
                mapping, raw = self._probe(
                    screen_w, screen_h, subject.REST_BACKGROUND_PROBE, subject.SHOP_SERVICE_FILL_RGB
                )
                self.assertFalse(subject.is_rest_screen(raw, mapping))

    def test_event_screen_probe_hits_background_and_rejects_fill(self):
        for screen_w, screen_h in self.RESOLUTIONS:
            with self.subTest(size=(screen_w, screen_h)):
                mapping, raw = self._probe(
                    screen_w, screen_h, subject.EVENT_SCREEN_PROBE, subject.EVENT_SCREEN_RGB
                )
                self.assertTrue(subject.is_event_screen(raw, mapping))
                mapping, raw = self._probe(
                    screen_w, screen_h, subject.EVENT_SCREEN_PROBE, subject.MENU_BACKGROUND_RGB
                )
                self.assertFalse(subject.is_event_screen(raw, mapping))

    def test_event_result_probe_hits_panel_and_rejects_screen(self):
        mapping, raw = self._probe(
            2400, 1080, subject.EVENT_RESULT_PROBE, subject.EVENT_RESULT_RGB
        )
        self.assertTrue(subject.is_event_result_screen(raw, mapping))
        mapping, raw = self._probe(
            2400, 1080, subject.EVENT_RESULT_PROBE, subject.EVENT_SCREEN_RGB
        )
        self.assertFalse(subject.is_event_result_screen(raw, mapping))

    def test_shop_probe_does_not_cross_match_resident_screens(self):
        mapping = subject.compute_viewport_mapping(2400, 1080)
        raw = paint_viewport_points(
            2400, 1080, mapping, [subject.SHOP_SERVICE_PROBE], subject.SHOP_SERVICE_FILL_RGB
        )
        self.assertTrue(subject.is_shop_screen(raw, mapping))
        self.assertFalse(subject.is_rest_screen(raw, mapping))
        self.assertFalse(subject.is_event_screen(raw, mapping))


class EventThemeProbeTests(unittest.TestCase):
    """EventView A/B/C 主题颜色与旧基线兼容，且不跨认选择页、弹窗或相邻页面。"""

    THEME_BACKGROUNDS = {
        "theme_a": (24, 41, 68),    # UiThemeCatalog #182944
        "theme_b": (255, 243, 216),  # UiThemeCatalog #fff3d8
        "theme_c": (20, 29, 48),    # UiThemeCatalog #141d30f5，背景 alpha 置 1
    }
    THEME_CARDS = {
        "theme_a": (241, 223, 185),  # UiThemeCatalog #f1dfb9
        "theme_b": (245, 214, 164),  # UiThemeCatalog #f5d6a4
        "theme_c": (36, 50, 73),    # UiThemeCatalog #243249
    }

    def _screen(self, points, screen_w=640, screen_h=360):
        mapping = subject.compute_viewport_mapping(screen_w, screen_h)
        pixels = {
            subject.viewport_to_pixel(vx, vy, mapping): rgb
            for (vx, vy), rgb in points.items()
        }
        return mapping, make_raw(screen_w, screen_h, pixels)

    def test_theme_colors_match_event_view_catalog_and_continue_layout(self):
        self.assertEqual(subject.EVENT_THEME_BACKGROUND_RGB, self.THEME_BACKGROUNDS)
        self.assertEqual(subject.EVENT_THEME_CARD_RGB, self.THEME_CARDS)
        # Result 面板绝对 (20,110)-(620,326)，Continue 绝对 (34,270)-(606,320)。
        vx, vy = subject.EVENT_RESULT_CONTINUE_PROBE
        self.assertTrue(34.0 <= vx <= 606.0 and 270.0 <= vy <= 320.0)
        # “返回地图”左对齐字形只覆盖按钮左侧，探针留在右侧空白填充区。
        self.assertGreater(vx, 200.0)

    def test_event_screen_probe_accepts_legacy_and_all_three_theme_backgrounds(self):
        mapping = subject.compute_viewport_mapping(1920, 1080)
        candidates = [("legacy", subject.EVENT_SCREEN_RGB), *self.THEME_BACKGROUNDS.items()]
        for label, rgb in candidates:
            with self.subTest(theme=label):
                raw = paint_viewport_points(
                    1920, 1080, mapping, [subject.EVENT_SCREEN_PROBE], rgb
                )
                self.assertTrue(subject.is_event_screen(raw, mapping))
                self.assertFalse(subject.is_event_result_screen(raw, mapping))

    def test_event_result_probe_accepts_legacy_panel_and_all_three_themes(self):
        mapping, raw = self._screen({
            subject.EVENT_SCREEN_PROBE: subject.EVENT_SCREEN_RGB,
            subject.EVENT_RESULT_PROBE: subject.EVENT_RESULT_RGB,
        })
        self.assertTrue(subject.is_event_result_screen(raw, mapping))
        for theme, background in self.THEME_BACKGROUNDS.items():
            with self.subTest(theme=theme):
                mapping, raw = self._screen({
                    subject.EVENT_SCREEN_PROBE: background,
                    subject.EVENT_RESULT_PROBE: background,
                    subject.EVENT_RESULT_CONTINUE_PROBE: self.THEME_CARDS[theme],
                })
                self.assertTrue(subject.is_event_screen(raw, mapping))
                self.assertTrue(subject.is_event_result_screen(raw, mapping))

    def test_event_result_probe_rejects_choice_and_lethal_modal_pages(self):
        for theme, background in self.THEME_BACKGROUNDS.items():
            with self.subTest(theme=theme, page="choice"):
                mapping, raw = self._screen({
                    subject.EVENT_SCREEN_PROBE: background,
                    subject.EVENT_RESULT_PROBE: self.THEME_CARDS[theme],
                    subject.EVENT_RESULT_CONTINUE_PROBE: self.THEME_CARDS[theme],
                })
                self.assertTrue(subject.is_event_screen(raw, mapping))
                self.assertFalse(subject.is_event_result_screen(raw, mapping))
            with self.subTest(theme=theme, page="lethal_modal"):
                # Modal 与 Result 背景同色，只有 Result 覆盖区外的 Continue 填充不同。
                mapping, raw = self._screen({
                    subject.EVENT_SCREEN_PROBE: background,
                    subject.EVENT_RESULT_PROBE: background,
                    subject.EVENT_RESULT_CONTINUE_PROBE: background,
                })
                self.assertTrue(subject.is_event_screen(raw, mapping))
                self.assertFalse(subject.is_event_result_screen(raw, mapping))

    def test_event_probes_reject_legacy_choice_and_adjacent_non_event_pages(self):
        mapping, raw = self._screen({
            subject.EVENT_SCREEN_PROBE: subject.EVENT_SCREEN_RGB,
            subject.EVENT_RESULT_PROBE: subject.EVENT_SCREEN_RGB,
        })
        self.assertTrue(subject.is_event_screen(raw, mapping))
        self.assertFalse(subject.is_event_result_screen(raw, mapping))
        for page, rgb in (
            ("map", subject.MENU_BACKGROUND_RGB),
            ("rest", subject.MENU_BACKGROUND_RGB),
            ("shop", subject.SHOP_SERVICE_FILL_RGB),
        ):
            with self.subTest(page=page):
                mapping, raw = self._screen({
                    subject.EVENT_SCREEN_PROBE: rgb,
                    subject.EVENT_RESULT_PROBE: rgb,
                    subject.EVENT_RESULT_CONTINUE_PROBE: rgb,
                    subject.SHOP_SERVICE_PROBE: subject.SHOP_SERVICE_FILL_RGB,
                    subject.REST_BACKGROUND_PROBE: subject.MENU_BACKGROUND_RGB,
                })
                self.assertFalse(subject.is_event_screen(raw, mapping))
                self.assertFalse(subject.is_event_result_screen(raw, mapping))

    def test_theme_event_backgrounds_do_not_cross_match_shop_rest_or_map(self):
        for theme, background in self.THEME_BACKGROUNDS.items():
            with self.subTest(theme=theme):
                mapping, raw = self._screen({
                    subject.EVENT_SCREEN_PROBE: background,
                    subject.SHOP_SERVICE_PROBE: background,
                    subject.REST_BACKGROUND_PROBE: background,
                    (230.0, 346.0): background,
                    (320.0, 346.0): background,
                    (410.0, 346.0): background,
                })
                self.assertTrue(subject.is_event_screen(raw, mapping))
                self.assertFalse(subject.is_shop_screen(raw, mapping))
                self.assertFalse(subject.is_rest_screen(raw, mapping))
                self.assertFalse(subject.is_map_at(raw, mapping, subject.ROUTE[0]))


class NodeTapMappingTests(unittest.TestCase):
    def test_floor_rows_and_node_centers(self):
        expected = {
            (0, 0): (86.0, 292.0),
            (0, 7): (590.0, 292.0),
            (1, 0): (86.0, 188.0),
            (1, 3): (302.0, 188.0),
            (2, 0): (86.0, 84.0),
            (2, 7): (590.0, 84.0),
        }
        for key, point in expected.items():
            with self.subTest(floor_node=key):
                self.assertEqual(subject.node_tap_viewport(*key), point)

    def test_node_centers_map_to_pixels_on_16_9_displays(self):
        wide = subject.compute_viewport_mapping(2400, 1080)
        self.assertEqual(
            subject.viewport_to_pixel(*subject.node_tap_viewport(0, 0), wide), (498, 876)
        )
        self.assertEqual(
            subject.viewport_to_pixel(*subject.node_tap_viewport(2, 7), wide), (2010, 252)
        )
        no_gutter = subject.compute_viewport_mapping(1920, 1080)
        self.assertEqual(
            subject.viewport_to_pixel(*subject.node_tap_viewport(0, 0), no_gutter), (258, 876)
        )
        self.assertEqual(
            subject.viewport_to_pixel(*subject.node_tap_viewport(2, 7), no_gutter), (1770, 252)
        )

    def test_odd_resolution_uses_integer_scale_and_centering(self):
        mapping = subject.compute_viewport_mapping(800, 480)
        self.assertEqual(mapping.scale, 1)
        self.assertEqual((mapping.offset_x, mapping.offset_y), (80, 60))
        self.assertEqual(
            subject.viewport_to_pixel(*subject.node_tap_viewport(2, 7), mapping), (670, 144)
        )

    def test_every_route_entry_maps_inside_the_viewport(self):
        for entry in subject.ROUTE:
            vx, vy = subject.node_tap_viewport(entry["floor_index"], entry["node_index"])
            self.assertTrue(0 <= vx < subject.VIEWPORT_W, (entry, vx, vy))
            self.assertTrue(0 <= vy < subject.VIEWPORT_H, (entry, vx, vy))


class BattleLogParsingTests(unittest.TestCase):
    def test_parse_battle_frames_line(self):
        line = "RUN_BATTLE_FRAMES floor=1 node=5 fps=[60, 58, 61]"
        self.assertEqual(
            subject.parse_battle_frames(line),
            {"floor": 1, "node": 5, "fps": [60, 58, 61]},
        )
        self.assertIsNone(subject.parse_battle_frames("RUN_BATTLE_STATE {}"))
        self.assertIsNone(
            subject.parse_battle_frames("RUN_BATTLE_FRAMES floor=0 node=0 fps=[oops]")
        )

    def test_parse_battle_state_line(self):
        state = {
            "floor": 0,
            "node": 2,
            "x": 100.0,
            "y": 80.0,
            "grounded": True,
            "vx": 0.0,
            "shots": [],
            "foes": [],
        }
        self.assertEqual(
            subject.parse_battle_state("RUN_BATTLE_STATE " + json.dumps(state)), state
        )
        self.assertIsNone(subject.parse_battle_state("RUN_BATTLE_STATE {broken"))
        self.assertIsNone(subject.parse_battle_state("RUN_BATTLE_FRAMES floor=0 node=0 fps=[]"))

    def test_is_battle_log_line(self):
        self.assertTrue(
            subject.is_battle_log_line("RUN_BATTLE_FRAMES floor=0 node=0 fps=[60]")
        )
        self.assertTrue(subject.is_battle_log_line("RUN_BATTLE_STATE {}"))
        self.assertFalse(
            subject.is_battle_log_line(
                "12-08 06:42:35.882 12041 12090 E godot : USER WARNING: shader"
            )
        )

    def test_parse_rendered_fps_extracts_each_battle(self):
        logcat = "\n".join(
            (
                "12-08 06:42:35.882 12041 12090 E godot : USER WARNING: shader",
                "RUN_BATTLE_FRAMES floor=0 node=0 fps=[60, 59]",
                'RUN_BATTLE_STATE {"floor": 0, "node": 0}',
                "RUN_BATTLE_FRAMES floor=2 node=7 fps=[58]",
                "RUN_BATTLE_FRAMES floor=1 node=3 fps=[oops]",
            )
        )
        self.assertEqual(
            subject.parse_rendered_fps(logcat), {(0, 0): [60, 59], (2, 7): [58]}
        )

    def test_logcat_separates_fatal_exception_from_shader_warning(self):
        warning = "12-08 06:42:35.882 12041 12090 E godot : USER WARNING: shader"
        fatal = "12-08 06:42:36.882 12041 12090 E AndroidRuntime: FATAL EXCEPTION: main"
        errors, warnings = subject.classify_logcat("\n".join((warning, fatal)))
        self.assertEqual(errors, [fatal])
        self.assertEqual(warnings, [warning])


class ChargeDodgeTests(unittest.TestCase):
    """验证烟测脚本跳躲冲锋精英的提前量。"""

    def test_close_charging_enemy_triggers_jump(self):
        # 恰好相距 80 px，预计撞击仍需 0.50 s，仅距离满足窗口，两侧结果一致。
        self.assertTrue(subject.should_jump_for_charge(300.0, [[220.0, 160.0, True]]))
        self.assertTrue(subject.should_jump_for_charge(300.0, [[380.0, -160.0, True]]))

    def test_expected_impact_within_reaction_time_triggers_jump(self):
        # 95 px / 200 px/s = 0.475 s，仅预计撞击时间满足窗口。
        self.assertTrue(subject.should_jump_for_charge(300.0, [[205.0, 200.0, True]]))

    def test_any_threatening_foe_triggers_jump(self):
        foes = [
            [120.0, 200.0, True],   # 朝玩家但距离与撞击时间都过远
            [560.0, 60.0, False],   # 普通追击，不是冲锋
            [340.0, -220.0, True],  # 40 px 内向玩家冲锋
        ]
        self.assertTrue(subject.should_jump_for_charge(300.0, foes))

    def test_charging_away_from_player_does_not_jump(self):
        # 距离贴近但速度背向玩家。
        self.assertFalse(subject.should_jump_for_charge(300.0, [[260.0, -200.0, True]]))
        self.assertFalse(subject.should_jump_for_charge(300.0, [[340.0, 200.0, True]]))

    def test_non_charging_or_empty_foes_do_not_jump(self):
        self.assertFalse(subject.should_jump_for_charge(300.0, [[260.0, 200.0, False]]))
        self.assertFalse(subject.should_jump_for_charge(300.0, [[300.0, 0.0, True]]))
        self.assertFalse(subject.should_jump_for_charge(300.0, []))
        self.assertFalse(subject.should_jump_for_charge(300.0, None))

    def test_distant_charge_does_not_jump(self):
        # 81 px / 160 px/s 超出两个窗口。
        self.assertFalse(subject.should_jump_for_charge(300.0, [[219.0, 160.0, True]]))
        # 96 px / 200 px/s = 0.48 s，时间窗口上界不包含等号。
        self.assertFalse(subject.should_jump_for_charge(300.0, [[204.0, 200.0, True]]))

    def test_ranged_attack_positions_are_outside_charge_jump_window(self):
        for weapon in ("bow", "staff"):
            with self.subTest(weapon=weapon):
                attack_range = subject.WEAPON_ATTACK_RANGES[weapon]
                foes = [[150.0 + attack_range, -218.0, True]]
                self.assertFalse(subject.should_jump_for_charge(150.0, foes))

    def test_ranged_charge_jump_covers_one_low_fps_state_step(self):
        # 172 F1N3 低帧率下状态间隔约 0.1s；旧 0.28s 窗口到 gap=46 才起跳已受击。
        # 起点 gap=67.8px / 218px/s = 0.311s，必须提前进入窗口。
        params = {
            "near_pixels": subject.RANGED_CHARGE_JUMP_NEAR_PIXELS,
            "reaction_seconds": subject.RANGED_CHARGE_JUMP_REACTION_SECONDS,
        }
        self.assertTrue(
            subject.should_jump_for_charge(119.09, [[186.9, -218.0, True]], **params)
        )
        self.assertFalse(
            subject.should_jump_for_charge(119.09, [[259.09, -218.0, True]], **params)
        )

    def test_projectile_jump_leads_low_fps_state_interval(self):
        # 170 attempt1 F0N0 低帧率：该状态距命中约 0.34s，旧 0.26s 窗口来不及起跳。
        state = {
            "x": 2 * 228.67,
            "y": 2 * 157.0,
            "vx": 160,
            "shots": [[2 * 286.5, 2 * 150.0, -200]],
        }
        self.assertTrue(subject.should_jump_for_projectile(state, 1))
        far = {
            "x": 2 * 228.67,
            "y": 2 * 157.0,
            "vx": 160,
            "shots": [[2 * 330.67, 2 * 150.0, -200]],
        }
        self.assertFalse(subject.should_jump_for_projectile(far, 1))


class BattleControlsTests(unittest.TestCase):
    def controls(self, states, *, floor=0, node=1, weapon="longsword"):
        messages = queue.Queue()
        for state in states:
            messages.put("RUN_BATTLE_STATE " + json.dumps({
                "floor": floor, "node": node, "x": 64, "y": 313.925,
                "vx": 160, "grounded": True, "foes": [], "shots": [], **state,
            }))
        messages.put(f"RUN_BATTLE_FRAMES floor={floor} node={node} fps=[]")
        keyboard = Mock()
        with patch.object(subject.time, "monotonic", side_effect=range(100, 150)):
            subject.fight(Mock(), None, 45, keyboard, messages, floor, node, weapon)
        self.assertEqual(keyboard.update.call_args_list[-1], call(0, False, False))
        return keyboard.update.call_args_list[:-1]

    def test_longsword_stops_at_world_range_before_plant_contact(self):
        self.assertEqual(self.controls([
            {"x": 1035.18, "foes": [[1098, 0, False]]},
        ]), [call(0, False, True)])

    def test_projectile_prediction_includes_actual_2x_running_speed(self):
        self.assertEqual(self.controls([
            {"x": 430.666, "foes": [[926, -60, False]], "shots": [[501, 300, -180]]},
        ], node=0), [call(1, True, False)])

    def test_longsword_jumps_before_the_first_floor_elite_charge(self):
        controls = self.controls([
            {"x": 459.999, "foes": [[546.67, -400, True]]},
        ], node=4)
        self.assertTrue(controls[0].args[1])

    def test_bow_starts_drawing_while_elite_is_still_at_a_distance(self):
        self.assertEqual(self.controls([
            {"x": 419, "foes": [[980, -436, True]]},
        ], floor=1, node=3, weapon="bow"), [call(0, False, True)])

    def test_bow_rechecks_a_charging_elite_before_committing_to_jump(self):
        # 0.42s 反应窗口：gap 140/110 仍等待，gap 85（0.390s）才起跳。
        controls = self.controls([
            {"x": 561.57, "vx": 0, "foes": [[841.57, -436, True]]},
            {"x": 561.57, "vx": 0, "foes": [[686, 320, True]]},
            {"x": 561.57, "vx": 0, "foes": [[731.57, -436, True]]},
        ], floor=1, node=3, weapon="bow")
        self.assertEqual([entry.args[1] for entry in controls], [False, False, True])

    def test_staff_rechecks_humanoid_charge_after_ranged_knockback(self):
        controls = self.controls([
            {"x": 280, "y": 229.925, "vx": 0, "foes": [[453.15, -366, True]]},
            {"x": 280, "y": 229.925, "vx": 0, "foes": [[413.48, 320, True]]},
            {"x": 280, "y": 229.925, "vx": 0, "foes": [[376.12, -366, True]]},
        ], floor=2, node=7, weapon="staff")
        self.assertEqual([entry.args[1] for entry in controls], [False, False, True])

    def test_staff_uses_platform_to_fight_humanoid_within_orb_range(self):
        self.assertEqual(self.controls([
            {"x": 194, "foes": [[1118, -68, False]]},
            {"x": 280, "y": 229.925, "foes": [[900, -68, False]]},
            {"x": 280, "y": 229.925, "foes": [[650, -68, False]]},
        ], floor=2, node=7, weapon="staff"), [
            call(1, True, False), call(0, False, False), call(0, False, True),
        ])

    def test_chimera_opening_uses_the_platform_and_then_resumes_attacking(self):
        self.assertEqual(self.controls([
            {"foes": [[1118, -60, False]]},
            {"x": 194, "foes": [[1050, 0, False]]},
            {"x": 280, "y": 229.925, "foes": [[900, -380, True]]},
            {"x": 280, "y": 229.925, "foes": [[520, -380, True]]},
            {"x": 350, "y": 177, "grounded": False, "foes": [[270, -380, True]]},
        ], node=7), [
            call(1, False, False), call(1, True, False), call(0, False, False),
            call(1, True, False), call(-1, False, False),
        ])


class InputTimingRegressionTests(unittest.TestCase):
    """低帧率与输入延迟下的键盘按住时序回归。"""

    def run_fight(self, states, times, *, floor, node, weapon="longsword"):
        messages: queue.Queue = queue.Queue()
        for state in states:
            messages.put("RUN_BATTLE_STATE " + json.dumps({
                "floor": floor, "node": node, "x": 200, "y": 313.925,
                "vx": 0, "grounded": True, "foes": [], "shots": [], **state,
            }))
        messages.put(f"RUN_BATTLE_FRAMES floor={floor} node={node} fps=[]")
        keyboard = Mock()
        # fight() 先取一次 deadline，再为每条状态调用两次 monotonic（while 与 now），
        # 收到 RUN_BATTLE_FRAMES 时只调用 while 一次。
        ticks = [100.0]
        for timestamp in times:
            ticks.extend((timestamp, timestamp))
        ticks.append(times[-1] + 0.01)
        with patch.object(subject.time, "monotonic", side_effect=ticks):
            subject.fight(Mock(), None, 45, keyboard, messages, floor, node, weapon)
        self.assertEqual(keyboard.update.call_args_list[-1], call(0, False, False))
        return keyboard.update.call_args_list[:-1]

    def test_jump_key_stays_held_past_variable_jump_cut_window(self):
        # 起跳后 10 物理帧（约 0.167s）内松开会被截断成矮跳；离地回传后仍须保持。
        controls = self.run_fight([
            {"grounded": True, "foes": [[320, -400, True]]},
            {"grounded": False, "y": 250.0},
            {"grounded": False, "y": 230.0},
            {"grounded": False, "y": 260.0},
        ], [1.0, 1.10, 1.28, 1.36], floor=0, node=4)
        self.assertEqual([entry.args[1] for entry in controls],
                         [True, True, True, False])

    def test_melee_attack_press_spans_low_fps_frame_interval(self):
        controls = self.run_fight([
            {"foes": [[260, 0, False]]},
            {"foes": [[260, 0, False]]},
            {"foes": [[260, 0, False]]},
            {"foes": [[260, 0, False]]},
        ], [2.0, 2.08, 2.16, 2.24], floor=0, node=0)
        self.assertEqual([entry.args[2] for entry in controls],
                         [True, True, True, False])

    def test_staff_tap_release_stays_below_hold_threshold(self):
        controls = self.run_fight([
            {"foes": [[260, 0, False]]},
            {"foes": [[260, 0, False]]},
            {"foes": [[260, 0, False]]},
            {"foes": [[260, 0, False]]},
        ], [2.0, 2.08, 2.16, 2.24], floor=2, node=0, weapon="staff")
        self.assertEqual([entry.args[2] for entry in controls],
                         [True, True, False, False])

    def test_longsword_chimera_boss_stops_outside_contact_reach(self):
        # 首层 Boss 受击框宽，60px 仍可用长剑命中；停在此处避免低帧率减速过冲吃接触伤害。
        controls = self.run_fight([
            {"x": 200, "y": 229.925, "grounded": True, "foes": [[400, -380, True]]},
            {"x": 170, "y": 313.925, "grounded": True, "foes": [[50, 0, False]]},
            {"x": 170, "y": 313.925, "grounded": True, "foes": [[50, 0, False]]},
        ], [3.0, 4.0, 5.0], floor=0, node=7)
        self.assertEqual(controls, [
            call(1, True, False), call(-1, False, False), call(0, False, True),
        ])


class DefeatSummaryTests(unittest.TestCase):
    def test_defeat_summary_line_is_detected_and_drained_from_queue(self):
        self.assertTrue(subject.is_defeat_summary("RUN_SUMMARY seed=1 completed=false"))
        self.assertFalse(subject.is_defeat_summary("RUN_SUMMARY seed=1 completed=true"))
        self.assertFalse(subject.is_defeat_summary("RUN_BATTLE_STATE {}"))
        messages: queue.Queue = queue.Queue()
        messages.put('RUN_BATTLE_STATE {"floor": 0, "node": 7}')
        messages.put("RUN_SUMMARY seed=1 completed=false")
        self.assertTrue(subject.drain_defeat_summary(messages))
        self.assertTrue(messages.empty())
        victory: queue.Queue = queue.Queue()
        victory.put("RUN_SUMMARY seed=1 completed=true")
        self.assertFalse(subject.drain_defeat_summary(victory))
        self.assertTrue(victory.empty())


class FpsBucketBoundaryTests(unittest.TestCase):
    def test_second_boundaries_use_half_open_buckets(self):
        start_ns = 0
        end_ns = 2_000_000_000
        frames = [0, 999_999_999, 1_000_000_000, 1_999_999_999, 2_000_000_000]
        stats = subject.compute_battle_fps(frames, start_ns, end_ns)
        assert stats is not None
        self.assertEqual(stats["complete_seconds"], 2)
        self.assertEqual(stats["per_second_fps"], [2, 2])
        self.assertEqual(stats["frame_count"], 5)

    def test_incomplete_tail_is_not_a_complete_second(self):
        stats = subject.compute_battle_fps([0, 500_000_000], 0, 1_500_000_000)
        assert stats is not None
        self.assertEqual(stats["complete_seconds"], 1)
        self.assertEqual(stats["per_second_fps"], [2])

    def test_empty_frame_set_is_none_not_zero_fps(self):
        self.assertIsNone(subject.compute_battle_fps([], 0, 2_000_000_000))
        self.assertIsNone(
            subject.compute_battle_fps([500_000_000], 2_000_000_000, 4_000_000_000)
        )


def make_surfaceflinger(complete_seconds=2, frame_count=120, per_second=(60, 60)):
    return {
        "source": subject.SURFACEFLINGER_FPS_SOURCE,
        "duration_s": float(complete_seconds),
        "frame_count": frame_count,
        "avg_fps": 60.0,
        "complete_seconds": complete_seconds,
        "per_second_fps": list(per_second),
        "min_complete_second_fps": min(per_second) if per_second else None,
    }


def make_battle(
    floor=0,
    node=0,
    complete_seconds=2,
    per_second=(60, 59),
    source=subject.RENDERED_FPS_SOURCE,
    surfaceflinger=None,
):
    return {
        "floor": floor,
        "node": node,
        "type": "combat",
        "fps": {
            "source": source,
            "complete_seconds": complete_seconds,
            "per_second_fps": list(per_second),
            "min_complete_second_fps": min(per_second) if per_second else None,
        },
        "surfaceflinger_fps": surfaceflinger,
    }


def make_evidence(battles=None, **overrides):
    evidence = {
        "schema_version": 3,
        "device": "MuMu 12",
        "installed_apk_sha256": "a" * 64,
        "log_warnings": ["shader cache recompiled"],
        "log_errors": [],
        "gameplay_error": None,
        "refresh_ns": 16_666_667,
        "gate": {"passed": True, "checks": []},
        "battles": (
            battles
            if battles is not None
            else [
                make_battle(surfaceflinger=make_surfaceflinger()),
                make_battle(floor=0, node=1, surfaceflinger=None),
            ]
        ),
    }
    evidence.update(overrides)
    return evidence


class EmulatorKeyboardTests(unittest.TestCase):
    def test_api_34_virtual_keyboard_registers_and_releases_combination(self):
        adb = Mock(base_command=["adb"])
        adb.shell.return_value = 'name: "PixelGameDemo Smoke Keyboard"'
        process = Mock()
        process.poll.return_value = None
        with patch.object(subject.subprocess, "Popen", return_value=process) as start:
            keyboard = subject.BattleInput(adb, None)
            keyboard.update(1, True, True)
            keyboard.close()
        self.assertEqual(start.call_args.args[0], ["adb", "shell", "-T", "uinput", "-"])
        register, press, release = [json.loads(call.args[0]) for call in process.stdin.write.call_args_list]
        self.assertEqual(register["configuration"], [{"type": 100, "data": [1]}, {"type": 101, "data": [16, 30, 32, 36, 57]}])
        self.assertEqual(press["events"], [1, 32, 1, 1, 36, 1, 1, 57, 1, 0, 0, 0])
        self.assertEqual(release["events"], [1, 32, 0, 1, 36, 0, 1, 57, 0, 0, 0, 0])


class EvidenceReportTests(unittest.TestCase):
    def test_adb_disconnect_at_cleanup_still_returns_partial_evidence(self):
        adb = Mock()
        adb.shell.side_effect = subprocess.CalledProcessError(1, "adb")
        battle_input = Mock()
        battle_input.close.side_effect = OSError("input disconnected")
        process = Mock()
        process.poll.return_value = 1
        pss, logcat, errors = subject.finish_sampling(adb, "test.package", battle_input, process)
        self.assertIsNone(pss)
        self.assertEqual("", logcat)
        self.assertEqual(["battle input cleanup", "final PSS", "final logcat"], [error.split(":", 1)[0] for error in errors])
        process.wait.assert_called_once_with(timeout=5)

    def test_valid_report_has_no_problems(self):
        self.assertEqual(subject.validate_evidence_report(make_evidence()), [])

    def test_empty_surfaceflinger_is_not_counted_as_fps(self):
        battles = [
            make_battle(surfaceflinger=None),
            make_battle(floor=0, node=1, surfaceflinger=None),
        ]
        evidence = make_evidence(battles=battles)
        self.assertEqual(subject.validate_evidence_report(evidence), [])
        summary = subject.summarize_evidence(evidence)
        self.assertEqual(summary["surfaceflinger_fps"]["measured_battles"], 0)
        self.assertEqual(summary["surfaceflinger_fps"]["empty_battles"], 2)
        self.assertEqual(summary["surfaceflinger_fps"]["complete_seconds"], 0)
        self.assertIsNone(summary["surfaceflinger_fps"]["min_fps"])
        self.assertIsNone(summary["surfaceflinger_fps"]["avg_fps"])
        # Godot 帧计数仍单独可汇总。
        self.assertEqual(summary["rendered_fps"]["complete_seconds"], 4)
        self.assertEqual(summary["rendered_fps"]["min_fps"], 59)

    def test_refresh_ns_only_record_is_not_measured_fps(self):
        battle = make_battle(
            source="surfaceflinger_refresh",
            surfaceflinger={"refresh_ns": 16_666_667},
        )
        evidence = make_evidence(battles=[battle])
        problems = subject.validate_evidence_report(evidence)
        self.assertTrue(any("source" in problem for problem in problems), problems)
        self.assertTrue(any("surfaceflinger_fps" in problem for problem in problems), problems)
        summary = subject.summarize_evidence(evidence)
        self.assertEqual(summary["surfaceflinger_fps"]["empty_battles"], 1)
        self.assertEqual(summary["surfaceflinger_fps"]["complete_seconds"], 0)
        self.assertIsNone(summary["surfaceflinger_fps"]["min_fps"])

    def test_empty_surfaceflinger_object_fails(self):
        evidence = make_evidence(battles=[make_battle(surfaceflinger={})])
        self.assertTrue(subject.validate_evidence_report(evidence))

    def test_surfaceflinger_source_requires_measured_record(self):
        evidence = make_evidence(
            battles=[make_battle(source=subject.SURFACEFLINGER_FPS_SOURCE, surfaceflinger=None)]
        )
        self.assertTrue(subject.validate_evidence_report(evidence))

    def test_missing_apk_hash_fails(self):
        evidence = make_evidence()
        evidence.pop("installed_apk_sha256")
        problems = subject.validate_evidence_report(evidence)
        self.assertTrue(any("installed_apk_sha256" in problem for problem in problems))

    def test_missing_device_fails(self):
        problems = subject.validate_evidence_report(make_evidence(device=""))
        self.assertTrue(any("device" in problem for problem in problems))

    def test_missing_complete_seconds_fails(self):
        battle = make_battle()
        battle["fps"].pop("complete_seconds")
        problems = subject.validate_evidence_report(make_evidence(battles=[battle]))
        self.assertTrue(any("complete_seconds" in problem for problem in problems))

    def test_gameplay_only_preserves_zero_complete_seconds(self):
        battle = make_battle()
        battle["fps"].update(complete_seconds=0, per_second_fps=[])
        evidence = make_evidence(battles=[battle])
        self.assertTrue(subject.validate_evidence_report(evidence))
        self.assertFalse(subject.validate_evidence_report(evidence, require_complete_seconds=False))

    def test_missing_log_warnings_fails(self):
        evidence = make_evidence()
        evidence.pop("log_warnings")
        problems = subject.validate_evidence_report(evidence)
        self.assertTrue(any("log_warnings" in problem for problem in problems))

    def test_summary_separates_sampling_sources(self):
        summary = subject.summarize_evidence(make_evidence())
        self.assertEqual(
            summary["sampling_sources"], {subject.RENDERED_FPS_SOURCE: 2}
        )
        self.assertEqual(summary["surfaceflinger_fps"]["measured_battles"], 1)
        self.assertEqual(summary["surfaceflinger_fps"]["complete_seconds"], 2)
        self.assertEqual(summary["surfaceflinger_fps"]["min_fps"], 60)
        self.assertTrue(summary["gate_passed"])


def meminfo_text(pss_kb: int) -> str:
    return (
        "** MEMINFO in pid 1234 [org.pixelgamedemo.vs1] **\n"
        f"TOTAL PSS:   {pss_kb}  TOTAL RSS:  234567  TOTAL SWAP PSS: 0\n"
    )


class BlastLayerDegradationTests(unittest.TestCase):
    """`--gameplay-only` 模拟器取证缺 BLAST 层时降级，真机验收模式仍严格报错。"""

    def test_gameplay_only_startup_missing_layer_becomes_diagnostic(self):
        adb = Mock()
        adb.shell.return_value = "RequestedLayerState{SurfaceView[app/Act]#9 parentId=2}\n"
        layer, diagnostic = subject.lookup_blast_layer(adb, "app/Act", gameplay_only=True)
        self.assertIsNone(layer)
        self.assertIsNotNone(diagnostic)
        self.assertIn("BLAST", diagnostic)
        self.assertIn("启动时", diagnostic)
        # 缺层只记录诊断，绝不换算或捏造 FPS。
        self.assertIn("surfaceflinger_fps 保持 null", diagnostic)

    def test_gameplay_only_cold_resume_missing_layer_becomes_diagnostic(self):
        adb = Mock()
        adb.shell.return_value = ""
        layer, diagnostic = subject.lookup_blast_layer(
            adb, "app/Act", gameplay_only=True, after_cold_resume=True
        )
        self.assertIsNone(layer)
        self.assertIn("冷启恢复后", diagnostic)

    def test_gameplay_only_records_both_startup_and_cold_resume_diagnostics(self):
        adb = Mock()
        adb.shell.return_value = ""
        diagnostics = [
            subject.lookup_blast_layer(adb, "app/Act", gameplay_only=True)[1],
            subject.lookup_blast_layer(
                adb, "app/Act", gameplay_only=True, after_cold_resume=True
            )[1],
        ]
        self.assertEqual(len([message for message in diagnostics if message]), 2)
        self.assertIn("启动", diagnostics[0])
        self.assertIn("冷启恢复后", diagnostics[1])

    def test_gameplay_only_survives_surfaceflinger_query_failure(self):
        adb = Mock()
        adb.shell.side_effect = subprocess.CalledProcessError(1, "adb")
        layer, diagnostic = subject.lookup_blast_layer(adb, "app/Act", gameplay_only=True)
        self.assertIsNone(layer)
        self.assertIn("查询失败", diagnostic)

    def test_acceptance_mode_missing_layer_still_raises(self):
        adb = Mock()
        adb.shell.return_value = ""
        for after_cold_resume in (False, True):
            with self.subTest(after_cold_resume=after_cold_resume):
                with self.assertRaisesRegex(
                    RuntimeError, "Could not find SurfaceFlinger BLAST layer"
                ):
                    subject.lookup_blast_layer(
                        adb,
                        "app/Act",
                        gameplay_only=False,
                        after_cold_resume=after_cold_resume,
                    )

    def test_found_layer_is_returned_without_diagnostic(self):
        layer_name = "SurfaceView[app/Act](BLAST)#1"
        adb = Mock()
        adb.shell.return_value = f"RequestedLayerState{{{layer_name} parentId=2}}\n"
        layer, diagnostic = subject.lookup_blast_layer(adb, "app/Act", gameplay_only=False)
        self.assertEqual(layer, layer_name)
        self.assertIsNone(diagnostic)

    def test_collector_without_layer_skips_surfaceflinger_and_keeps_pss(self):
        adb = Mock()
        adb.shell.return_value = meminfo_text(123456)
        collector = subject.PerfCollector(adb, None, "org.pixelgamedemo.vs1")
        collector.sample_once()
        self.assertEqual(
            adb.shell.call_args_list,
            [call("dumpsys", "meminfo", "org.pixelgamedemo.vs1")],
        )
        self.assertEqual(collector.frames_ns, set())
        self.assertIsNone(collector.snapshot_latest_ns())
        self.assertEqual([sample for _, sample in collector.pss_samples], [123456])

    def test_collector_rebound_to_missing_layer_stops_surfaceflinger_polling(self):
        adb = Mock()
        adb.shell.return_value = meminfo_text(200000)
        collector = subject.PerfCollector(adb, "SurfaceView[app/Act](BLAST)#1", "app.pkg")
        collector.rebind_layer(None)
        collector.sample_once()
        for recorded in adb.shell.call_args_list:
            self.assertEqual(recorded.args[:2], ("dumpsys", "meminfo"))

    def test_battle_without_frames_keeps_null_fps_and_passes_gameplay_only_evidence(self):
        intervals = [
            {
                "floor": 0,
                "node": 0,
                "type": "combat",
                "wall_s": 30.0,
                "sf_start_ns": None,
                "sf_end_ns": None,
                "attacks": 5,
            }
        ]
        battles, complete_seconds = subject.build_battle_report(intervals, [], {})
        self.assertIsNone(battles[0]["surfaceflinger_fps"])
        self.assertEqual(battles[0]["fps"]["source"], subject.RENDERED_FPS_SOURCE)
        self.assertEqual(battles[0]["fps"]["complete_seconds"], 0)
        self.assertEqual(complete_seconds, [])
        evidence = make_evidence(
            battles=battles,
            sampling_diagnostics=["启动时未找到 SurfaceFlinger BLAST 层"],
            gate={"passed": True, "checks": [], "performance_required": False},
        )
        self.assertEqual(
            subject.validate_evidence_report(evidence, require_complete_seconds=False), []
        )
        summary = subject.summarize_evidence(evidence)
        self.assertEqual(summary["surfaceflinger_fps"]["measured_battles"], 0)
        self.assertEqual(summary["surfaceflinger_fps"]["empty_battles"], 1)
        self.assertIsNone(summary["surfaceflinger_fps"]["min_fps"])


class ChangedPathClassificationTests(unittest.TestCase):
    """PR 差异分类：只有明确的纯文档改动才允许跳过 APK 与触屏作业。"""

    def test_documentation_only_paths_skip_android_jobs(self):
        result = subject.classify_changed_paths(
            ["docs/plans/game_development_roadmap.md", "README.md", "./docs/images/neko_reference.jpg"]
        )
        self.assertFalse(result["run_android"])
        self.assertEqual(result["runtime_paths"], [])
        self.assertEqual(result["unknown_paths"], [])
        self.assertIn("纯文档", result["reason"])

    def test_every_original_runtime_path_requires_android_jobs(self):
        runtime_paths = (
            "addons/build_info/plugin.gd",
            "assets/fonts/chill-bitmap-16px-ui.ttf",
            "data/economy/events.json",
            "scenes/run/run.tscn",
            "scripts/ui/shop_view.gd",
            "export_presets.cfg",
            "project.godot",
            ".github/workflows/android-candidate.yml",
        )
        for path in runtime_paths:
            with self.subTest(path=path):
                result = subject.classify_changed_paths(["docs/plans/game_development_roadmap.md", path])
                self.assertTrue(result["run_android"])
                self.assertEqual(result["runtime_paths"], [path])

    def test_mixed_documentation_and_runtime_paths_still_run_android_jobs(self):
        result = subject.classify_changed_paths(
            ["README.md", "scripts/tools/run_android_24_nodes.py"]
        )
        self.assertTrue(result["run_android"])
        self.assertEqual(result["documentation_paths"], ["README.md"])
        self.assertEqual(
            result["runtime_paths"], ["scripts/tools/run_android_24_nodes.py"]
        )

    def test_unknown_and_empty_differences_run_android_jobs(self):
        for paths in (
            ["tests/test_shop_flow.gd"],
            [".github/workflows/ci.yml"],
            ["icon.svg"],
            [],
        ):
            with self.subTest(paths=paths):
                result = subject.classify_changed_paths(paths)
                self.assertTrue(result["run_android"], paths)
        self.assertIn("差异为空", subject.classify_changed_paths([])["reason"])
        self.assertIn("未知", subject.classify_changed_paths(["icon.svg"])["reason"])

    def test_cli_writes_run_android_to_github_output(self):
        with tempfile.TemporaryDirectory() as temp:
            temp_path = Path(temp)
            diff = temp_path / "changed.txt"
            diff.write_text("docs/plans/game_development_roadmap.md\nREADME.md\n", encoding="utf-8")
            output = temp_path / "github-output.txt"
            completed = subprocess.run(
                [
                    sys.executable,
                    "-B",
                    str(SCRIPT),
                    "--classify-changed-paths",
                    str(diff),
                    "--github-output",
                    str(output),
                ],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                cwd=ROOT,
            )
            self.assertEqual(completed.returncode, 0, completed.stderr)
            self.assertIn("纯文档", completed.stdout)
            self.assertEqual(
                output.read_text(encoding="utf-8").splitlines()[0], "run_android=false"
            )

    def test_cli_fails_when_diff_file_is_unreadable(self):
        with tempfile.TemporaryDirectory() as temp:
            completed = subprocess.run(
                [
                    sys.executable,
                    "-B",
                    str(SCRIPT),
                    "--classify-changed-paths",
                    str(Path(temp) / "missing.txt"),
                ],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                cwd=ROOT,
            )
            self.assertNotEqual(completed.returncode, 0)
            self.assertIn("分类失败", completed.stderr)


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

    def test_capture_failure_png_saves_bytes_and_swallows_adb_errors(self):
        class FakeAdb:
            def __init__(self, payload: bytes | Exception):
                self.payload = payload

            def run(self, *args, **kwargs):
                if isinstance(self.payload, Exception):
                    raise self.payload
                return self.payload

        with tempfile.TemporaryDirectory() as temp:
            out_dir = Path(temp)
            saved = subject.capture_failure_png(FakeAdb(b"\x89PNG\r\n\x1a\n"), out_dir, "unexpected_shop_0_2")
            self.assertEqual(saved, out_dir / "unexpected_shop_0_2.png")
            self.assertTrue(saved.is_file())
            self.assertIsNone(subject.capture_failure_png(FakeAdb(OSError("adb offline")), out_dir, "fail"))


@unittest.skipUnless(yaml, "需要 PyYAML 解析工作流")
class WorkflowContractTests(unittest.TestCase):
    """固定名汇总检查的结构契约：PR 不做 paths 过滤，gate 恒有结论。"""

    @classmethod
    def setUpClass(cls):
        path = ROOT / ".github" / "workflows" / "android-candidate.yml"
        cls.workflow = yaml.safe_load(path.read_text(encoding="utf-8"))
        # PyYAML 按 YAML 1.1 把未加引号的 `on` 解析成布尔键。
        cls.triggers = cls.workflow.get("on", cls.workflow.get(True)) or {}
        cls.jobs = cls.workflow["jobs"]

    def test_pull_request_has_no_path_filter(self):
        self.assertEqual(self.triggers["pull_request"], {"branches": ["main"]})
        self.assertIn("paths", self.triggers["push"])

    def test_gate_job_is_the_fixed_name_summary(self):
        gate = self.jobs["gate"]
        self.assertEqual(gate["name"], "Android candidate gate")
        self.assertEqual(set(gate["needs"]), {"classify", "apk", "device"})
        self.assertEqual(gate["if"], "always()")
        self.assertEqual(gate["runs-on"], "ubuntu-24.04")

    def test_classify_exports_run_android_output(self):
        classify = self.jobs["classify"]
        self.assertEqual(
            classify["outputs"],
            {
                "run_android": "${{ steps.classify.outputs.run_android }}",
                "reason": "${{ steps.classify.outputs.reason }}",
            },
        )
        step_ids = [step.get("id") for step in classify["steps"]]
        self.assertIn("classify", step_ids)

    def test_android_jobs_follow_the_classification_output(self):
        for job_name in ("apk", "device"):
            with self.subTest(job=job_name):
                job = self.jobs[job_name]
                needs = job["needs"]
                needs = [needs] if isinstance(needs, str) else list(needs)
                self.assertIn("classify", needs)
                self.assertIn("run_android == 'true'", job["if"])
        device_needs = self.jobs["device"]["needs"]
        device_needs = [device_needs] if isinstance(device_needs, str) else list(device_needs)
        self.assertEqual(set(device_needs), {"classify", "apk"})


if __name__ == "__main__":
    unittest.main()
