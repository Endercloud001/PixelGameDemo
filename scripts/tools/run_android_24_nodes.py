#!/usr/bin/env python3
"""PixelGameDemo 真机 / MuMu 模拟器 24 节点贯通与性能取证脚本。

脚本按阶段 2 种子 1 的固定三层 24 节点路线点击，
采集 Godot 渲染完成帧、内存 PSS 与 logcat，并把 JSON、日志与
截图写入项目内已被忽略的 `reports/android-<UTC 时间戳>/`。
需要带战斗取证日志的 Android debug APK。MuMu 使用虚拟键盘同时走位、
跳跃和挥砍，菜单仍通过触屏操作。SurfaceFlinger 帧时间可用时一并保留。

坐标映射遵循 `project.godot` 的 `viewport + integer` 规则：
    scale = max(1, min(screen_w // 640, screen_h // 360))
    offset_x = (screen_w - 640 * scale) // 2
    offset_y = (screen_h - 360 * scale) // 2

`RestartSameSeedButton` 的判态不再采样按钮居中文字，而采样按钮填充色边缘的
多点像素（`scenes/run/run.tscn` 的 Fill 矩形），避免 MuMu 与真机字形差异导致
把白色文字误判成非重开界面。所有截屏都经 Python `subprocess.check_output`
读取二进制，不使用 shell 重定向。

进战判定优先使用日志里同一 `(floor, node)` 的 `RUN_BATTLE_STATE` 作为稳定的
可观察状态，不再要求林海等正式瓦片主题的房间地板匹配纯色探针；未提供日志队列
的旧入口仍回退到全部旧主题的纯色地板判定。两种路径都保留地图边界与超时失败
门槛，战斗完成仍须等待匹配的 `RUN_BATTLE_FRAMES`。

脚本同时提供 `validate_evidence_report` / `summarize_evidence` 等纯函数，供离线
单测校验设备、采样源、包哈希、完整秒数量、警告列表与门禁结论。空
`surfaceflinger_fps` 或只有 `refresh_ns` 的记录不会回填成实测 FPS。

`--gameplay-only`（CI 模拟器入口）下若 SurfaceFlinger 缺少 BLAST 层，启动与冷启
恢复都只记录诊断并跳过帧时间采样，`surfaceflinger_fps` 保持 null，触屏菜单、
商店、24 节点与 12 场战斗断言照常执行；真机默认验收模式缺层仍直接报错。

脚本还提供 `classify_changed_paths` 纯函数与 `--classify-changed-paths` 入口，供
`.github/workflows/android-candidate.yml` 的 `classify` 作业按 PR 差异判定是否运行
Android 候选作业：只有明确的纯文档改动能跳过，未知或空的差异一律按运行时变更处理。

用法：
    python scripts/tools/run_android_24_nodes.py --connect 127.0.0.1:7555 --verify-force-stop-resume
    python scripts/tools/run_android_24_nodes.py --serial <序列号> --seed 1
    python scripts/tools/run_android_24_nodes.py --help
"""

from __future__ import annotations

import argparse
import gzip
import json
import math
import os
import queue
import re
import shlex
import shutil
import subprocess
import sys
import threading
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable, Sequence

VIEWPORT_W = 640
VIEWPORT_H = 360
DEFAULT_PACKAGE = "org.pixelgamedemo.vs1"
DEFAULT_ACTIVITY = "com.godot.game.GodotApp"
PROJECT_ROOT = Path(__file__).resolve().parents[2]
REPORTS_DIR = PROJECT_ROOT / "reports"

# 与 `scripts/ui/route_view.gd` 的 NODE_SIZE / NODE_STEP_X / ORIGIN_X /
# FLOOR_ROW_Y 保持一致；节点点击点取节点矩形中心。
NODE_ORIGIN_X = 56.0
NODE_STEP_X = 72.0
NODE_CENTER_DX = 30.0
NODE_CENTER_DY = 36.0
FLOOR_ROW_Y = (256.0, 152.0, 48.0)

ROUTE = (
    {"floor_index": 0, "node_index": 0, "type": "combat"},
    {"floor_index": 0, "node_index": 1, "type": "combat"},
    {"floor_index": 0, "node_index": 2, "type": "shop"},
    {"floor_index": 0, "node_index": 3, "type": "event"},
    {"floor_index": 0, "node_index": 4, "type": "elite"},
    {"floor_index": 0, "node_index": 5, "type": "rest"},
    {"floor_index": 0, "node_index": 6, "type": "event"},
    {"floor_index": 0, "node_index": 7, "type": "boss"},
    {"floor_index": 1, "node_index": 0, "type": "combat"},
    {"floor_index": 1, "node_index": 1, "type": "combat"},
    {"floor_index": 1, "node_index": 2, "type": "shop"},
    {"floor_index": 1, "node_index": 3, "type": "elite"},
    {"floor_index": 1, "node_index": 4, "type": "event"},
    {"floor_index": 1, "node_index": 5, "type": "rest"},
    {"floor_index": 1, "node_index": 6, "type": "event"},
    {"floor_index": 1, "node_index": 7, "type": "boss"},
    {"floor_index": 2, "node_index": 0, "type": "combat"},
    {"floor_index": 2, "node_index": 1, "type": "combat"},
    {"floor_index": 2, "node_index": 2, "type": "shop"},
    {"floor_index": 2, "node_index": 3, "type": "event"},
    {"floor_index": 2, "node_index": 4, "type": "elite"},
    {"floor_index": 2, "node_index": 5, "type": "rest"},
    {"floor_index": 2, "node_index": 6, "type": "event"},
    {"floor_index": 2, "node_index": 7, "type": "boss"},
)

# `scenes/run/run.tscn` 中 RestartSameSeedButton/Fill 的视口矩形
# (left, top, right, bottom)：固定页脚按钮 (96,284)-(296,328)，Fill 内缩 2 px。
RESTART_FILL_RECT = (98.0, 286.0, 294.0, 326.0)
# 与 run.tscn 的 Color(0.24, 0.48, 0.34) 一致。
RESTART_FILL_RGB = (61, 122, 87)
RESTART_RGB_TOLERANCE = (30, 33, 28)
RESTART_FILL_INSET = 6.0
# 多点采样中至少这么多比例命中才判为重开界面。
RESTART_MIN_HIT_RATIO = 2.0 / 3.0

# 取 TitleView / SaveSlotView 的绿色按钮填充区。宽取样可区分空栏位和已有档的窄读档按钮。
TITLE_START_FILL = (40.0, 120.0, 214.0, 160.0)
EMPTY_SLOT_FILLS = tuple((374.0, 68.0 + 82 * row, 602.0, 108.0 + 82 * row) for row in range(3))
FIRST_RESUME_FILL = (374.0, 68.0, 474.0, 108.0)
FIRST_SLOT_RIGHT_PROBE = (576.0, 78.0)
SLOT_ABANDON_RGB = (77, 107, 158)
SEED_CONFIRM_FILL = (128.0, 256.0, 304.0, 300.0)
# SaveSlotView/Dialog/Weapons and WeaponReselectView/Actions, in logical pixels.
WEAPON_IDS = ("longsword", "dual_blades", "bow", "staff")
START_WEAPON = "longsword"
BOSS_SWAP_WEAPONS = ("bow", "staff")
# RunController 的房间日志是 2× 世界坐标。战斗决策用 1× 单位，触屏仍用视口坐标。
BATTLE_WORLD_SCALE = 2.0
# 弓提前站定蓄力，并在冲锋抵达前放箭。320 px 仍在完美箭的 440 px 基准射程内。
WEAPON_ATTACK_RANGES = {"longsword": 48, "bow": 320, "staff": 150}
# 终局迎击时留在平台，待目标进入法杖的 260 px 基准射程再出手。
HUMANOID_STAFF_RANGE = 220
# 首层 Chimera Boss 受击框很宽，停在接触框外仍可用长剑命中；避免低帧率减速
# 过冲进入接触伤害。
CHIMERA_BOSS_ATTACK_RANGE = 60
# 跳躲冲锋精英：水平距离进入该像素带，或按当前速度预计撞击时间进入该秒数
# 窗口时起跳；与跳躲敌弹共用 fight() 的同一个跳跃入口。
CHARGE_JUMP_NEAR_PIXELS = 80.0
CHARGE_JUMP_REACTION_SECONDS = 0.48
RANGED_CHARGE_JUMP_NEAR_PIXELS = 55.0
# 远程站桩武器受低帧率状态间隔（约 0.1s）影响更大，反应窗口需覆盖采样延迟。
RANGED_CHARGE_JUMP_REACTION_SECONDS = 0.42
# 低帧率下状态日志与 ADB/uinput 输入可延迟约 0.2s；敌弹需更早起跳覆盖延迟。
PROJECTILE_JUMP_LEAD_SECONDS = 0.46
# 玩家起跳后 10 个物理帧（约 0.167s）内松开跳跃键会触发可变跳高截断。
# 收到离地状态后仍保持一小段，且总按住不超过最长上限以免影响落地后的下一次起跳。
JUMP_AIRBORNE_HOLD_SECONDS = 0.22
JUMP_MAX_HOLD_SECONDS = 0.70
# 低帧率下单帧可超过 0.1s；近战按键保持到 0.20s，避免按下与松开落入同一帧。
MELEE_ATTACK_HOLD_SECONDS = 0.20
FORCE_STOP_STEPS = ("non_combat_checkpoint", "battle_rollback")
FORCE_STOP_ROUTE_INDEX = 1

# 场景原生色块。生命数值 HUD 会随剩余生命与锁血状态改变。
# 第 2 层按 `route.variant` 切换 `scripts/rooms/room_theme.gd` 的共享地形主题，
# 地板主题色不止默认一种；旧主题的无日志回退判定必须接受全部合法主题
# （见 is_battle_screen）。正式瓦片主题（如林海 l1_ancient）的地面已被 TileMapLayer
# 覆盖，进战改由 `RUN_BATTLE_STATE` 的 (floor, node) 可观察状态确认。
# 颜色按 Godot `Color` 的 0..1 分量四舍五入到 0..255 得到。
ROOM_FLOOR_RGB = (85, 93, 111)
ROOM_FLOOR_RGB_BY_THEME = {
    "default": ROOM_FLOOR_RGB,  # Color(0.333, 0.365, 0.435)
    "fantasy_beast": (47, 84, 45),  # Color(0.184, 0.329, 0.176)
    "robot": (58, 70, 90),  # Color(0.227, 0.275, 0.353)
}
NEXT_NODE_RGB = (89, 235, 250)
EVENT_SCREEN_RGB = (20, 27, 33)
MENU_BACKGROUND_RGB = (18, 15, 23)

# EventView._refresh_choices 把最后一项固定在 y=136，按钮高 24 px。
EVENT_LEAVE_Y = 296

# 驻留界面探针：采样点与色块值必须与对应场景一致，避免整屏误判。
SHOP_SERVICE_PROBE = (434.0, 264.0)
# ShopView.FILL_COLOR 为 Color(0.12, 0.11, 0.16)。
SHOP_SERVICE_FILL_RGB = (31, 28, 41)
REST_BACKGROUND_PROBE = (14.0, 340.0)
EVENT_SCREEN_PROBE = (10.0, 350.0)
EVENT_RESULT_PROBE = (24.0, 114.0)
# EventView.Result 为 Color(0.13, 0.18, 0.23)，保留旧基线判态。
EVENT_RESULT_RGB = (33, 46, 59)
# EventView.apply_ui_theme 把 Screen、Modal、Result 都改成
# UiThemeCatalog.COLORS[theme][0] 并置 alpha=1；Result/Continue 用 [1] 卡片色。
EVENT_THEME_BACKGROUND_RGB = {
    "theme_a": (24, 41, 68),      # #182944
    "theme_b": (255, 243, 216),   # #fff3d8
    "theme_c": (20, 29, 48),      # #141d30f5 背景 alpha 置 1
}
EVENT_THEME_CARD_RGB = {
    "theme_a": (241, 223, 185),   # #f1dfb9
    "theme_b": (245, 214, 164),   # #f5d6a4
    "theme_c": (36, 50, 73),      # #243249
}
# Result/Continue 按钮绝对 (34,270)-(606,320)；取右侧空白填充，避开左对齐文字。
EVENT_RESULT_CONTINUE_PROBE = (580.0, 290.0)

# 采样源分列：应用渲染完成帧与显示合成器帧时间不得互相回填。
RENDERED_FPS_SOURCE = "Godot RenderingServer.frame_post_draw"
SURFACEFLINGER_FPS_SOURCE = "surfaceflinger_fps"

# PR 差异分类：与 `.github/workflows/android-candidate.yml` 的 push paths 保持一致。
# 命中任一运行时路径，或存在未知/空差异时都必须运行 Android 候选作业。
ANDROID_RUNTIME_PREFIXES = (
    "addons/build_info/",
    "assets/",
    "data/",
    "scenes/",
    "scripts/",
)
ANDROID_RUNTIME_FILES = (
    ".github/workflows/android-candidate.yml",
    "export_presets.cfg",
    "project.godot",
)
# 只有明确的纯文档改动才允许跳过 APK 与触屏作业。
DOCUMENTATION_PREFIXES = ("docs/",)
DOCUMENTATION_SUFFIXES = (".md",)


@dataclass(frozen=True)
class ViewportMapping:
    """逻辑视口 (640x360) 到设备像素的整数缩放映射。"""

    scale: int
    offset_x: int
    offset_y: int
    screen_w: int
    screen_h: int

    def as_dict(self) -> dict:
        return {
            "scale": self.scale,
            "offset_x": self.offset_x,
            "offset_y": self.offset_y,
            "screen_w": self.screen_w,
            "screen_h": self.screen_h,
        }


def compute_viewport_mapping(
    screen_w: int,
    screen_h: int,
    viewport_w: int = VIEWPORT_W,
    viewport_h: int = VIEWPORT_H,
) -> ViewportMapping:
    """按 `viewport` + `integer` 缩放规则计算整数倍缩放与居中偏移。"""
    if screen_w <= 0 or screen_h <= 0:
        raise ValueError(f"invalid screen size: {screen_w}x{screen_h}")
    scale = max(1, min(screen_w // viewport_w, screen_h // viewport_h))
    return ViewportMapping(
        scale=scale,
        offset_x=(screen_w - viewport_w * scale) // 2,
        offset_y=(screen_h - viewport_h * scale) // 2,
        screen_w=screen_w,
        screen_h=screen_h,
    )


def viewport_to_pixel(vx: float, vy: float, mapping: ViewportMapping) -> tuple[int, int]:
    """视口坐标转设备像素坐标；截断方式与旧脚本 `int(offset + v * scale)` 一致。"""
    return int(mapping.offset_x + vx * mapping.scale), int(mapping.offset_y + vy * mapping.scale)


_WM_SIZE_RE = re.compile(r"(?m)^\s*(Override|Physical) size:\s*(\d+)\s*x\s*(\d+)\s*$")


def parse_wm_size(output: str) -> tuple[int, int] | None:
    """解析 `adb shell wm size`；有 Override size 时优先于 Physical size。"""
    sizes: dict[str, tuple[int, int]] = {}
    for kind, width, height in _WM_SIZE_RE.findall(output or ""):
        sizes[kind] = (int(width), int(height))
    if "Override" in sizes:
        return sizes["Override"]
    return sizes.get("Physical")


def landscape_resolution(width: int, height: int) -> tuple[int, int]:
    """统一成横屏分辨率 `max(w, h) x min(w, h)`。"""
    return max(width, height), min(width, height)


def raw_screencap_header_length(data: bytes | int, screen_w: int, screen_h: int) -> int:
    """由实际字节数与检测到的分辨率反推 raw screencap 头长度。"""
    data_len = len(data) if isinstance(data, (bytes, bytearray)) else int(data)
    expected = screen_w * screen_h * 4
    if data_len < expected:
        raise ValueError(f"short raw screencap: {data_len} < {expected} bytes")
    return data_len - expected


def sample_raw_rgb(
    raw: bytes, screen_w: int, screen_h: int, px: int, py: int
) -> tuple[int, int, int]:
    """从 raw screencap（RGBA_8888，头长度动态推导）读取一个像素的 RGB。"""
    if not 0 <= px < screen_w or not 0 <= py < screen_h:
        raise ValueError(f"pixel ({px}, {py}) outside {screen_w}x{screen_h}")
    header = raw_screencap_header_length(len(raw), screen_w, screen_h)
    index = header + (py * screen_w + px) * 4
    return raw[index], raw[index + 1], raw[index + 2]


def color_within(
    rgb: Sequence[int], expected: Sequence[int], tolerance: Sequence[int]
) -> bool:
    return all(abs(actual - target) <= limit for actual, target, limit in zip(rgb, expected, tolerance))


def restart_fill_sample_points(
    rect: tuple[float, float, float, float] = RESTART_FILL_RECT,
    inset: float = RESTART_FILL_INSET,
) -> tuple[tuple[float, float], ...]:
    """按钮填充色边缘的 6 个采样点，避开居中文字字形覆盖区。"""
    left, top, right, bottom = rect
    mid_y = (top + bottom) / 2.0
    return (
        (left + inset, top + inset),
        (left + inset, bottom - inset),
        (right - inset, top + inset),
        (right - inset, bottom - inset),
        (left + 2.0 * inset, mid_y),
        (right - 2.0 * inset, mid_y),
    )


def restart_fill_hit_count(
    raw: bytes,
    mapping: ViewportMapping,
    points: Iterable[tuple[float, float]] | None = None,
    expected_rgb: Sequence[int] = RESTART_FILL_RGB,
    tolerance: Sequence[int] = RESTART_RGB_TOLERANCE,
) -> int:
    """统计按钮填充色边缘采样点命中数；raw 缓冲区过短时返回 0。"""
    hits = 0
    for vx, vy in points or restart_fill_sample_points():
        px, py = viewport_to_pixel(vx, vy, mapping)
        try:
            rgb = sample_raw_rgb(raw, mapping.screen_w, mapping.screen_h, px, py)
        except (ValueError, IndexError):
            continue
        if color_within(rgb, expected_rgb, tolerance):
            hits += 1
    return hits


def is_restart_screen(raw: bytes, mapping: ViewportMapping) -> bool:
    """多点采样按钮填充色边缘；默认至少 2/3 命中才判为重开/结算界面。"""
    points = restart_fill_sample_points()
    hits = restart_fill_hit_count(raw, mapping, points)
    return hits >= max(1, math.ceil(len(points) * RESTART_MIN_HIT_RATIO))


def find_save_menu_button(
    raw: bytes,
    mapping: ViewportMapping,
    fills: Iterable[tuple[float, float, float, float]],
) -> tuple[float, float] | None:
    for rect in fills:
        points = restart_fill_sample_points(rect)
        if restart_fill_hit_count(raw, mapping, points, tolerance=(10, 10, 10)) < 5:
            continue
        # A wide green button also covers the narrow button's entire sampling rectangle.
        if rect == FIRST_RESUME_FILL and not at_color(
            raw, mapping, *FIRST_SLOT_RIGHT_PROBE, SLOT_ABANDON_RGB, tolerance=10,
        ):
            continue
        left, top, right, bottom = rect
        return (left + right) / 2, (top + bottom) / 2
    return None


def tap_save_menu_button(
    adb: AdbClient,
    mapping: ViewportMapping,
    fills: Iterable[tuple[float, float, float, float]],
    timeout: float = 10,
) -> bool:
    deadline = time.monotonic() + timeout
    while True:
        button = find_save_menu_button(capture_raw(adb), mapping, fills)
        if button is not None:
            # The menu arms an eight-tick input grace each time it becomes visible.
            time.sleep(0.25)
            tap_viewport(adb, mapping, *button)
            return True
        if time.monotonic() >= deadline:
            return False
        time.sleep(0.25)


def start_run_from_title(adb: AdbClient, mapping: ViewportMapping) -> None:
    for fills, description in (
        ((TITLE_START_FILL,), "Start Game on the title screen"),
        (EMPTY_SLOT_FILLS, "an empty save slot"),
    ):
        if not tap_save_menu_button(adb, mapping, fills):
            raise RuntimeError(f"Could not find {description}")
    time.sleep(0.35)
    tap_viewport(adb, mapping, 137 + 122 * WEAPON_IDS.index(START_WEAPON), 195)
    if not tap_save_menu_button(adb, mapping, (SEED_CONFIRM_FILL,)):
        raise RuntimeError("Could not find the default-seed confirmation")


def reshape_weapon(adb: AdbClient, mapping: ViewportMapping, weapon: str) -> None:
    """同一视图依次点击重塑、目标与确认，等上一帧布局切换完成。"""
    for x, y in ((432, 196), (89 + 154 * WEAPON_IDS.index(weapon), 176), (528, 330)):
        tap_viewport(adb, mapping, x, y)
        time.sleep(0.25)


def read_run_checkpoints(adb: AdbClient, package: str) -> dict[int, dict]:
    filenames = adb.shell("run-as", package, "ls", "files").splitlines()
    checkpoints = {}
    for slot in range(3):
        filename = f"run_slot_{slot}.json"
        if filename in filenames:
            try:
                save = json.loads(adb.shell("run-as", package, "cat", f"files/{filename}"))
                if not isinstance(save["payload"]["run_id"], str) or not save["payload"]["run_id"]:
                    raise ValueError("empty or invalid run_id")
            except (ValueError, KeyError, TypeError) as error:
                raise RuntimeError(f"Invalid saved checkpoint {filename}: {error}") from error
            checkpoints[slot] = save
    return checkpoints


def assert_weapon_checkpoint(envelope: dict, expected: str) -> dict:
    try:
        phase = envelope["payload"]["resume_phase"]
        weapon = envelope["payload"]["run_state"]["weapon_id"]
        revision = envelope["revision"]
    except (KeyError, TypeError) as error:
        raise RuntimeError(f"Missing checkpoint data for {expected}: {error}") from error
    if phase != "map" or weapon != expected:
        raise RuntimeError(f"Map checkpoint did not persist {expected}")
    return {"weapon_id": weapon, "revision": revision}


def force_stop_cold_resume(
    adb: AdbClient, mapping: ViewportMapping, package: str, component: str, entry: dict,
) -> None:
    adb.shell("am", "force-stop", package)
    adb.shell("am", "start", "-W", "-n", component)
    if not tap_save_menu_button(adb, mapping, (TITLE_START_FILL,), timeout=25):
        raise RuntimeError("Cold start did not show Start Game on the title screen")
    if not tap_save_menu_button(adb, mapping, (FIRST_RESUME_FILL,)):
        raise RuntimeError("Cold start did not show a resumable save in the first row")
    if not wait_for_map(adb, mapping, entry, timeout=10):
        raise RuntimeError("Read Save did not return to the map with the expected next node")


BATTLE_START_TIMEOUT = 5.0


def drain_battle_messages(messages: queue.Queue) -> None:
    """丢弃点击节点前遗留的战斗日志，避免旧状态被当成本次进战证据。"""
    while True:
        try:
            messages.get_nowait()
        except queue.Empty:
            return


def enter_battle(
    adb: AdbClient,
    mapping: ViewportMapping,
    entry: dict,
    messages: queue.Queue | None = None,
    timeout: float = BATTLE_START_TIMEOUT,
) -> None:
    """点击节点后确认进入目标战斗。

    提供日志队列时优先等待同一 `(floor, node)` 的 `RUN_BATTLE_STATE`，适配
    林海等正式瓦片主题；未提供队列的旧入口才回退到全部旧主题的纯色地板探针。
    两条路径都只在限时内看到目标战斗证据才通过，地图或其它节点状态不算进战。
    """
    floor, node = entry["floor_index"], entry["node_index"]
    if messages is not None:
        drain_battle_messages(messages)
    tap_viewport(adb, mapping, *node_tap_viewport(floor, node))
    deadline = time.monotonic() + timeout
    if messages is None:
        while not is_battle_screen(capture_raw(adb), mapping):
            if time.monotonic() >= deadline:
                raise RuntimeError(f"Battle did not start at ({floor}, {node})")
            time.sleep(0.25)
        return
    while True:
        remaining = deadline - time.monotonic()
        try:
            message = messages.get(timeout=max(0.0, remaining))
        except queue.Empty:
            if time.monotonic() >= deadline:
                raise RuntimeError(f"Battle did not start at ({floor}, {node})") from None
            continue
        if battle_state_matches_entry(message, entry):
            return


def verify_force_stop_resume(
    adb: AdbClient, mapping: ViewportMapping, package: str, component: str,
    entry: dict, record: dict, messages: queue.Queue,
) -> None:
    """Both cold boots must restore the same map checkpoint before we fight the node."""
    for step in FORCE_STOP_STEPS:
        record["active_step"] = step
        force_stop_cold_resume(adb, mapping, package, component, entry)
        # Drop battle state left by the killed process before the next room emits any.
        while True:
            try:
                messages.get_nowait()
            except queue.Empty:
                break
        enter_battle(adb, mapping, entry, messages)
        record["completed_steps"].append(step)
    record["active_step"] = "complete_reentered_battle"


def force_stop_record(enabled: bool) -> dict:
    return {
        "enabled": enabled,
        "method": "adb shell am force-stop",
        "checkpoint": {key: ROUTE[FORCE_STOP_ROUTE_INDEX][key] for key in ("floor_index", "node_index")},
        "completed_steps": [],
        "active_step": None,
        "passed": None if not enabled else False,
    }


def is_battle_screen(raw: bytes, mapping: ViewportMapping) -> bool:
    """旧主题无日志回退判定：三个采样点须同时命中同一种合法纯色地板。

    第 2 层在共享碰撞布局上按 `route.variant` 切换 `RoomTheme` 主题（默认 /
    fantasy_beast / robot），因此地板色不再是单一常量；要求三点命中同一种
    合法色板，避免把只有个别像素撞色的菜单画面误判为战斗。林海等正式瓦片
    主题会覆盖纯色地面，进战应走 `enter_battle(..., messages)` 的
    `RUN_BATTLE_STATE` 判定。
    """
    for floor_rgb in ROOM_FLOOR_RGB_BY_THEME.values():
        if all(at_color(raw, mapping, x, 346, floor_rgb) for x in (230, 320, 410)):
            return True
    return False


def at_color(raw, mapping, vx, vy, color, tolerance=5):
    px, py = viewport_to_pixel(vx, vy, mapping)
    try:
        sample = sample_raw_rgb(raw, mapping.screen_w, mapping.screen_h, px, py)
    except (ValueError, IndexError):
        return False
    return color_within(sample, color, (tolerance,) * 3)


def is_map_at(raw, mapping, entry):
    # RouteView 高亮下一节点的边框，取顶边内部像素避开图标和文字。
    x = NODE_ORIGIN_X + entry["node_index"] * NODE_STEP_X + NODE_CENTER_DX
    y = FLOOR_ROW_Y[entry["floor_index"]] + 2
    return at_color(raw, mapping, x, y, NEXT_NODE_RGB)


def node_tap_viewport(floor_index: int, node_index: int) -> tuple[float, float]:
    """节点矩形中心的视口坐标，与 `route_view.gd` 的尺寸常量保持一致。"""
    return (
        NODE_ORIGIN_X + node_index * NODE_STEP_X + NODE_CENTER_DX,
        FLOOR_ROW_Y[floor_index] + NODE_CENTER_DY,
    )


def is_shop_screen(raw: bytes, mapping: ViewportMapping) -> bool:
    """ShopView 服务按钮填充色探针；单点命中才判为商店驻留界面。"""
    return at_color(raw, mapping, *SHOP_SERVICE_PROBE, SHOP_SERVICE_FILL_RGB)


def is_rest_screen(raw: bytes, mapping: ViewportMapping) -> bool:
    """RestView 在离开按钮左侧保留的背景色探针。"""
    return at_color(raw, mapping, *REST_BACKGROUND_PROBE, MENU_BACKGROUND_RGB)


def is_event_screen(raw: bytes, mapping: ViewportMapping) -> bool:
    """EventView 整屏背景色探针：兼容旧基线与 A/B/C 三主题背景色。"""
    if at_color(raw, mapping, *EVENT_SCREEN_PROBE, EVENT_SCREEN_RGB):
        return True
    return any(
        at_color(raw, mapping, *EVENT_SCREEN_PROBE, background)
        for background in EVENT_THEME_BACKGROUND_RGB.values()
    )


def is_event_result_screen(raw: bytes, mapping: ViewportMapping) -> bool:
    """EventView.Result 面板探针：保留旧基线并区分同主题选择页与致死弹窗。

    A/B/C 主题下 Result 与 Screen/Modal 共用背景色，因此必须同时命中
    同主题背景下的 Result 面板与 Continue 卡片填充才判定为结果页。
    """
    if at_color(raw, mapping, *EVENT_RESULT_PROBE, EVENT_RESULT_RGB):
        return True
    for theme_id, background in EVENT_THEME_BACKGROUND_RGB.items():
        if (
            at_color(raw, mapping, *EVENT_SCREEN_PROBE, background)
            and at_color(raw, mapping, *EVENT_RESULT_PROBE, background)
            and at_color(
                raw, mapping, *EVENT_RESULT_CONTINUE_PROBE,
                EVENT_THEME_CARD_RGB[theme_id],
            )
        ):
            return True
    return False


def parse_pss_kb(meminfo: str) -> int | None:
    """从 `dumpsys meminfo <pkg>` 中取 TOTAL PSS。"""
    for line in (meminfo or "").splitlines():
        if "TOTAL PSS:" not in line:
            continue
        parts = line.split()
        try:
            index = parts.index("PSS:")
        except ValueError:
            continue
        if index + 1 < len(parts):
            try:
                return int(parts[index + 1])
            except ValueError:
                return None
    return None


def compute_battle_fps(
    frame_times_ns: Sequence[int],
    start_ns: int | None,
    end_ns: int | None,
) -> dict | None:
    """把一场战斗的帧时间戳切成完整 1 秒桶并给出 FPS 统计。"""
    if start_ns is None or end_ns is None or end_ns <= start_ns:
        return None
    ordered = sorted(frame_times_ns)
    battle_frames = [t for t in ordered if start_ns <= t <= end_ns]
    # 空 SurfaceFlinger 数据不能回填成 0 FPS；无帧时保持 null。
    if not battle_frames:
        return None
    duration_s = (end_ns - start_ns) / 1e9
    complete_seconds = int(duration_s)
    per_second_fps = []
    for second in range(complete_seconds):
        low = start_ns + second * 1_000_000_000
        high = low + 1_000_000_000
        per_second_fps.append(sum(1 for t in battle_frames if low <= t < high))
    avg_fps = (
        (len(battle_frames) - 1) / duration_s
        if duration_s > 0 and len(battle_frames) >= 2
        else 0.0
    )
    return {
        "source": SURFACEFLINGER_FPS_SOURCE,
        "duration_s": round(duration_s, 3),
        "frame_count": len(battle_frames),
        "avg_fps": round(avg_fps, 2),
        "complete_seconds": complete_seconds,
        "per_second_fps": per_second_fps,
        "min_complete_second_fps": min(per_second_fps) if per_second_fps else None,
    }


def build_battle_report(
    battle_intervals: Sequence[dict],
    frame_times_ns: Sequence[int],
    rendered_fps: dict[tuple[int, int], list[int]],
) -> tuple[list[dict], list[int]]:
    """把战斗区间整理成证据条目；SurfaceFlinger 无帧时保持 null，不换算 FPS。"""
    battles_report: list[dict] = []
    all_complete_seconds: list[int] = []
    for battle in battle_intervals:
        counts = rendered_fps.get((battle["floor"], battle["node"]), [])
        fps_stats = {
            "source": RENDERED_FPS_SOURCE,
            "complete_seconds": len(counts),
            "per_second_fps": counts,
            "min_complete_second_fps": min(counts, default=None),
        }
        battle_out = dict(battle)
        battle_out["surfaceflinger_fps"] = compute_battle_fps(
            frame_times_ns, battle["sf_start_ns"], battle["sf_end_ns"]
        )
        battle_out["fps"] = fps_stats
        battles_report.append(battle_out)
        if counts:
            all_complete_seconds.extend(counts)
    return battles_report, all_complete_seconds


_SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")
_RENDERED_FPS_RE = re.compile(
    r"RUN_BATTLE_FRAMES floor=(\d+) node=(\d+) fps=(\[[^\r\n]*?\])"
)


def parse_battle_frames(line: str) -> dict | None:
    """解析一行 `RUN_BATTLE_FRAMES`；畸形行返回 None，不猜值。"""
    match = _RENDERED_FPS_RE.search(line or "")
    if not match:
        return None
    try:
        fps = json.loads(match.group(3))
    except json.JSONDecodeError:
        return None
    if not isinstance(fps, list) or not all(isinstance(value, int) for value in fps):
        return None
    return {"floor": int(match.group(1)), "node": int(match.group(2)), "fps": fps}


def parse_battle_state(line: str) -> dict | None:
    """解析一行 `RUN_BATTLE_STATE` 的 JSON；畸形行返回 None。"""
    prefix = "RUN_BATTLE_STATE "
    if not (line or "").startswith(prefix):
        return None
    try:
        state = json.loads(line[len(prefix):])
    except json.JSONDecodeError:
        return None
    return state if isinstance(state, dict) else None


def battle_state_matches_entry(line: str, entry: dict) -> bool:
    """日志行是否为指定节点的 `RUN_BATTLE_STATE`；仅匹配同一楼层与节点。"""
    state = parse_battle_state(line)
    if state is None:
        return False
    return (
        state.get("floor") == entry["floor_index"]
        and state.get("node") == entry["node_index"]
    )


def is_battle_log_line(line: str) -> bool:
    return (line or "").startswith(("RUN_BATTLE_STATE ", "RUN_BATTLE_FRAMES "))


def is_defeat_summary(line: str) -> bool:
    """`RUN_SUMMARY completed=false` 代表本局真阵亡，而非战斗过关。"""
    return (line or "").startswith("RUN_SUMMARY ") and "completed=false" in line


def drain_defeat_summary(messages: queue.Queue) -> bool:
    """排空战斗日志队列并返回是否收到阵亡总结，避免把死亡当成换武器失败。"""
    defeated = False
    while True:
        try:
            line = messages.get_nowait()
        except queue.Empty:
            return defeated
        if is_defeat_summary(line):
            defeated = True


def parse_rendered_fps(logcat: str) -> dict[tuple[int, int], list[int]]:
    """从 logcat 提取每场战斗的 `RUN_BATTLE_FRAMES` 完整秒 FPS。"""
    rendered: dict[tuple[int, int], list[int]] = {}
    for floor, node, counts in _RENDERED_FPS_RE.findall(logcat or ""):
        try:
            fps = json.loads(counts)
        except json.JSONDecodeError:
            continue
        if not isinstance(fps, list) or not all(isinstance(value, int) for value in fps):
            continue
        rendered[(int(floor), int(node))] = fps
    return rendered


def _is_int(value) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def _is_string_list(value) -> bool:
    return isinstance(value, list) and all(isinstance(item, str) for item in value)


def measured_surfaceflinger_fps(record) -> dict | None:
    """只有含真实帧数与完整秒采样的 SurfaceFlinger 记录才算实测 FPS。"""
    if not isinstance(record, dict):
        return None
    if record.get("source") not in (None, SURFACEFLINGER_FPS_SOURCE):
        return None
    frame_count = record.get("frame_count")
    complete_seconds = record.get("complete_seconds")
    per_second = record.get("per_second_fps")
    if not _is_int(frame_count) or frame_count <= 0:
        return None
    if not _is_int(complete_seconds) or complete_seconds <= 0:
        return None
    if not isinstance(per_second, list) or len(per_second) != complete_seconds:
        return None
    if not all(_is_int(value) for value in per_second):
        return None
    return record


def _battle_fps_problems(battle: dict, index: int, require_complete_seconds: bool) -> list[str]:
    problems: list[str] = []
    fps = battle.get("fps")
    if not isinstance(fps, dict):
        return [f"battles[{index}].fps 缺失"]
    source = fps.get("source")
    if source not in (RENDERED_FPS_SOURCE, SURFACEFLINGER_FPS_SOURCE):
        problems.append(
            f"battles[{index}].fps.source 必须是 {RENDERED_FPS_SOURCE} 或 "
            f"{SURFACEFLINGER_FPS_SOURCE}，不能用 refresh_ns 等替代"
        )
    complete_seconds = fps.get("complete_seconds")
    minimum = int(require_complete_seconds)
    if not _is_int(complete_seconds) or complete_seconds < minimum:
        problems.append(
            f"battles[{index}].fps.complete_seconds 必须为整数，最小为 {minimum}"
        )
    per_second = fps.get("per_second_fps")
    if not isinstance(per_second, list) or not all(_is_int(value) for value in per_second):
        problems.append(f"battles[{index}].fps.per_second_fps 必须是整数列表")
    elif _is_int(complete_seconds) and len(per_second) != complete_seconds:
        problems.append(
            f"battles[{index}].fps.per_second_fps 长度与 complete_seconds 不一致"
        )
    if source == SURFACEFLINGER_FPS_SOURCE and measured_surfaceflinger_fps(
        battle.get("surfaceflinger_fps")
    ) is None:
        problems.append(
            f"battles[{index}] 声称 SurfaceFlinger 采样，但缺少有效 frame_count/complete_seconds"
        )
    surfaceflinger = battle.get("surfaceflinger_fps")
    if surfaceflinger is not None and measured_surfaceflinger_fps(surfaceflinger) is None:
        problems.append(
            f"battles[{index}].surfaceflinger_fps 为空、缺少完整秒或只有刷新周期，不能回填为实测 FPS"
        )
    return problems


def validate_evidence_report(evidence: dict, *, require_complete_seconds: bool = True) -> list[str]:
    """校验 P2-9 证据口径；返回问题列表，空列表表示可汇总。"""
    if not isinstance(evidence, dict):
        return ["evidence 必须是对象"]
    problems: list[str] = []
    device = evidence.get("device")
    if not isinstance(device, str) or not device.strip():
        problems.append("缺少 device 字段或为空")
    if not isinstance(evidence.get("installed_apk_sha256"), str) or not _SHA256_RE.match(
        evidence["installed_apk_sha256"]
    ):
        problems.append("缺少 installed_apk_sha256 或不是 64 位十六进制")
    for key in ("log_warnings", "log_errors"):
        if not _is_string_list(evidence.get(key)):
            problems.append(f"{key} 必须为字符串列表")
    if "gameplay_error" not in evidence:
        problems.append("缺少 gameplay_error 字段")
    gate = evidence.get("gate")
    if not isinstance(gate, dict) or not isinstance(gate.get("passed"), bool):
        problems.append("缺少 gate.passed 门禁结论")
    # Earlier reports remain valid for historical comparisons.
    if "force_stop_resume" in evidence or evidence.get("schema_version") == 4:
        resume = evidence.get("force_stop_resume")
        if not isinstance(resume, dict) or type(resume.get("enabled")) is not bool:
            problems.append("缺少 force_stop_resume 记录")
        else:
            expected = force_stop_record(resume["enabled"])
            steps = resume.get("completed_steps")
            if (
                resume.get("method") != expected["method"]
                or resume.get("checkpoint") != expected["checkpoint"]
                or not isinstance(steps, list)
                or steps != list(FORCE_STOP_STEPS[:len(steps)])
                or (
                    resume["enabled"] and type(resume.get("passed")) is not bool
                    or not resume["enabled"] and (steps or resume.get("passed") is not None)
                )
                or (resume.get("passed") is True and steps != list(FORCE_STOP_STEPS))
            ):
                problems.append("force_stop_resume 的强杀方式、检查点或步骤不一致")
            if isinstance(gate, dict) and gate.get("passed") and resume["enabled"] and resume.get("passed") is not True:
                problems.append("force_stop_resume 尚未通过")
    battles = evidence.get("battles")
    if not isinstance(battles, list) or not battles:
        problems.append("battles 为空，无法汇总实测 FPS")
        return problems
    for index, battle in enumerate(battles):
        if not isinstance(battle, dict):
            problems.append(f"battles[{index}] 必须是对象")
            continue
        problems.extend(_battle_fps_problems(battle, index, require_complete_seconds))
    return problems


def summarize_evidence(evidence: dict) -> dict:
    """按采样源分列汇总；空 SurfaceFlinger 数据保持 null，不参与 FPS 统计。"""
    if not isinstance(evidence, dict):
        raise ValueError("evidence 必须是对象")
    battles = evidence.get("battles") or []
    rendered_seconds: list[int] = []
    surfaceflinger_seconds: list[int] = []
    source_counts: dict[str, int] = {}
    battle_count = 0
    surfaceflinger_empty_battles = 0
    for battle in battles:
        if not isinstance(battle, dict):
            continue
        battle_count += 1
        fps = battle.get("fps") if isinstance(battle.get("fps"), dict) else {}
        source = fps.get("source")
        key = source if isinstance(source, str) else "<missing>"
        source_counts[key] = source_counts.get(key, 0) + 1
        if source == RENDERED_FPS_SOURCE:
            counts = fps.get("per_second_fps") or []
            rendered_seconds.extend(value for value in counts if _is_int(value))
        measured = measured_surfaceflinger_fps(battle.get("surfaceflinger_fps"))
        if measured is None:
            surfaceflinger_empty_battles += 1
        else:
            surfaceflinger_seconds.extend(
                value for value in measured["per_second_fps"] if _is_int(value)
            )
    return {
        "device": evidence.get("device"),
        "installed_apk_sha256": evidence.get("installed_apk_sha256"),
        "battle_count": battle_count,
        "sampling_sources": source_counts,
        "rendered_fps": {
            "source": RENDERED_FPS_SOURCE,
            "complete_seconds": len(rendered_seconds),
            "min_fps": min(rendered_seconds) if rendered_seconds else None,
            "avg_fps": (
                round(sum(rendered_seconds) / len(rendered_seconds), 2)
                if rendered_seconds
                else None
            ),
        },
        "surfaceflinger_fps": {
            "source": SURFACEFLINGER_FPS_SOURCE,
            "measured_battles": battle_count - surfaceflinger_empty_battles,
            "empty_battles": surfaceflinger_empty_battles,
            "complete_seconds": len(surfaceflinger_seconds),
            "min_fps": min(surfaceflinger_seconds) if surfaceflinger_seconds else None,
            "avg_fps": (
                round(sum(surfaceflinger_seconds) / len(surfaceflinger_seconds), 2)
                if surfaceflinger_seconds
                else None
            ),
        },
        "log_warnings": len(evidence.get("log_warnings") or []),
        "gate_passed": bool((evidence.get("gate") or {}).get("passed")),
    }


def default_out_dir(root: Path = REPORTS_DIR, now: datetime | None = None) -> Path:
    """默认证据目录：项目内被 `.gitignore` 忽略的 `reports/android-<UTC 时间戳>/`。"""
    timestamp = (now or datetime.now(timezone.utc)).strftime("%Y%m%dT%H%M%SZ")
    return root / f"android-{timestamp}"


def _normalized_relative_path(raw: str) -> str:
    """归一化 `git diff --name-only` 输出：去空白、`./` 前缀并统一成正斜杠。"""
    path = raw.strip().replace("\\", "/")
    while path.startswith("./"):
        path = path[2:]
    return path


def is_android_runtime_path(path: str) -> bool:
    """是否命中 `android-candidate.yml` 原有的运行时路径范围。"""
    return path in ANDROID_RUNTIME_FILES or path.startswith(ANDROID_RUNTIME_PREFIXES)


def is_documentation_path(path: str) -> bool:
    """纯文档豁免：`docs/` 下任意文件（含图片）与任意 `.md`。"""
    return path.startswith(DOCUMENTATION_PREFIXES) or path.lower().endswith(
        DOCUMENTATION_SUFFIXES
    )


def classify_changed_paths(paths: Iterable[str]) -> dict:
    """判定 PR 差异是否需要 Android 候选作业；只有纯文档改动才返回 `False`。

    未知路径、空差异与分类失败一律按运行时变更处理，避免漏跑 APK 与触屏验收。
    """
    files = [path for path in (_normalized_relative_path(raw) for raw in paths) if path]
    runtime = [path for path in files if is_android_runtime_path(path)]
    documentation = [
        path
        for path in files
        if not is_android_runtime_path(path) and is_documentation_path(path)
    ]
    unknown = [
        path
        for path in files
        if not is_android_runtime_path(path) and not is_documentation_path(path)
    ]
    if runtime:
        reason = f"命中 {len(runtime)} 个运行时路径，必须运行 Android 候选作业"
    elif not files:
        reason = "差异为空，按运行时变更处理"
    elif unknown:
        reason = f"{len(unknown)} 个未知路径不在文档豁免范围，按运行时变更处理"
    else:
        reason = f"全部 {len(files)} 个改动均为纯文档，跳过 Android 候选作业"
    return {
        "run_android": bool(runtime) or bool(unknown) or not files,
        "reason": reason,
        "changed_paths": files,
        "runtime_paths": runtime,
        "documentation_paths": documentation,
        "unknown_paths": unknown,
    }


def _write_github_output(target: str | None, values: dict[str, str]) -> None:
    """把 `key=value` 追加到 GitHub Actions 输出文件；本地运行或未指定时跳过。"""
    if not target:
        return
    with Path(target).open("a", encoding="utf-8") as stream:
        for key, value in values.items():
            stream.write(f"{key}={value}\n")


def emit_classification(paths_file: Path, github_output: str | None = None) -> int:
    """读取 `git diff --name-only` 输出并写出门禁结论；读取失败返回非零。"""
    try:
        changed = paths_file.read_text(encoding="utf-8").splitlines()
    except OSError as error:
        print(f"分类失败：无法读取差异文件 {paths_file}: {error}", file=sys.stderr)
        return 1
    result = classify_changed_paths(changed)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    print(
        "run_android={value} reason={reason} files={count}".format(
            value="true" if result["run_android"] else "false",
            reason=result["reason"],
            count=len(result["changed_paths"]),
        )
    )
    for path in result["changed_paths"]:
        print(f"  changed: {path}")
    _write_github_output(
        github_output,
        {
            "run_android": "true" if result["run_android"] else "false",
            "reason": " ".join(result["reason"].split()),
        },
    )
    return 0


def godot_editor_settings_path(env: dict[str, str] | None = None) -> Path:
    env = os.environ if env is None else env
    if env.get("APPDATA"):
        return Path(env["APPDATA"]) / "Godot" / "editor_settings-4.3.tres"
    config_home = env.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    return Path(config_home) / "godot" / "editor_settings-4.3.tres"


_SDK_PATH_RE = re.compile(
    r'(?m)^\s*export/android/android_sdk_path\s*=\s*"([^"\r\n]*)"'
)


def read_godot_sdk_path(settings_path: Path) -> Path | None:
    try:
        text = settings_path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    match = _SDK_PATH_RE.search(text)
    return Path(match.group(1)) if match and match.group(1) else None


def adb_executable_name() -> str:
    return "adb.exe" if os.name == "nt" else "adb"


def discover_adb(
    explicit: str | None = None,
    env: dict[str, str] | None = None,
    settings_path: Path | None = None,
    which=shutil.which,
) -> Path:
    """按显式覆盖 → ANDROID_HOME → ANDROID_SDK_ROOT → Godot 设置 → PATH 找 adb。"""
    if explicit:
        return Path(explicit).expanduser()
    env = os.environ if env is None else env
    adb_name = adb_executable_name()
    candidates: list[Path] = []
    for variable in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        sdk = env.get(variable)
        if sdk:
            candidates.append(Path(sdk) / "platform-tools" / adb_name)
    sdk = read_godot_sdk_path(settings_path or godot_editor_settings_path(env))
    if sdk is not None:
        candidates.append(sdk / "platform-tools" / adb_name)
    found = which(adb_name)
    if found:
        candidates.append(Path(found))
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    raise FileNotFoundError(
        "未找到 adb：请用 --adb 指定，或设置 ANDROID_HOME / ANDROID_SDK_ROOT，"
        "或在 Godot editor_settings-4.3.tres 中配置 export/android/android_sdk_path。"
    )


class AdbClient:
    """统一 `-s <serial>` 前缀，保证连接目标与后续命令走同一台设备。"""

    def __init__(self, adb_path: Path | str, serial: str | None = None):
        self.adb_path = str(adb_path)
        self.serial = serial

    @property
    def base_command(self) -> list[str]:
        return [self.adb_path] + (["-s", self.serial] if self.serial else [])

    def run(
        self,
        *args: str,
        binary: bool = False,
        timeout: float = 30.0,
    ) -> bytes | str:
        command = [*self.base_command, *args]
        if binary:
            return subprocess.check_output(command, timeout=timeout)
        return subprocess.check_output(
            command, text=True, errors="replace", timeout=timeout
        )

    def shell(self, *args: str, binary: bool = False, timeout: float = 30.0) -> bytes | str:
        return self.run("shell", *args, binary=binary, timeout=timeout)

    def connect(self, target: str) -> str:
        """`adb connect` 不带 `-s`；随后由 serial 固定到该目标。"""
        result = subprocess.run(
            [self.adb_path, "connect", target],
            check=True,
            capture_output=True,
            text=True,
            errors="replace",
            timeout=30.0,
        )
        return (result.stdout or "").strip()

    def tap_pixel(self, x: int, y: int) -> None:
        subprocess.run(
            [*self.base_command, "shell", "input", "tap", str(x), str(y)],
            check=True,
            timeout=15.0,
        )

    def swipe_pixels(self, x1: int, y1: int, x2: int, y2: int, duration_ms: int) -> None:
        subprocess.run(
            [
                *self.base_command,
                "shell",
                "input",
                "swipe",
                str(x1),
                str(y1),
                str(x2),
                str(y2),
                str(duration_ms),
            ],
            check=True,
            timeout=30.0,
        )


def tap_viewport(adb: AdbClient, mapping: ViewportMapping, vx: float, vy: float) -> None:
    adb.tap_pixel(*viewport_to_pixel(vx, vy, mapping))


def swipe_viewport(
    adb: AdbClient,
    mapping: ViewportMapping,
    vx1: float,
    vy1: float,
    vx2: float,
    vy2: float,
    duration_ms: int,
) -> None:
    adb.swipe_pixels(
        *viewport_to_pixel(vx1, vy1, mapping),
        *viewport_to_pixel(vx2, vy2, mapping),
        duration_ms,
    )


def capture_png(adb: AdbClient, path: Path) -> None:
    """PNG 二进制直接写入文件，避免 PowerShell `>` 破坏二进制流。"""
    path.write_bytes(adb.run("exec-out", "screencap", "-p", binary=True))


def capture_failure_png(adb: AdbClient, out_dir: Path, stem: str) -> Path | None:
    """步骤异常或超时时尽力保留失败现场截图；截屏自身失败不覆盖原错误。"""
    target = out_dir / f"{stem}.png"
    try:
        capture_png(adb, target)
    except (OSError, subprocess.SubprocessError):
        return None
    return target


def capture_raw(adb: AdbClient) -> bytes:
    return gzip.decompress(adb.run("exec-out", "screencap | gzip -1", binary=True))


def detect_screen_size(adb: AdbClient) -> tuple[int, int]:
    parsed = parse_wm_size(adb.shell("wm", "size"))
    if parsed is None:
        raise RuntimeError("adb shell wm size 未返回可解析的分辨率")
    return landscape_resolution(*parsed)


def wait_for_map(adb: AdbClient, mapping: ViewportMapping, entry: dict, timeout: float) -> bool:
    deadline = time.monotonic() + timeout
    while True:
        if is_map_at(capture_raw(adb), mapping, entry):
            return True
        if time.monotonic() >= deadline:
            return False
        time.sleep(0.25)


def find_blast_layer(adb: AdbClient, component: str) -> str | None:
    marker = f"SurfaceView[{component}](BLAST)"
    for line in adb.shell("dumpsys", "SurfaceFlinger", "--list").splitlines():
        if marker in line:
            if line.startswith("RequestedLayerState{"):
                return line[line.index(marker):].split(" parentId=")[0]
            return line.strip()
    return None


def resolve_blast_layer(
    layer: str | None, *, gameplay_only: bool, after_cold_resume: bool = False
) -> tuple[str | None, str | None]:
    """校验 BLAST 层是否可用于帧时间采样。

    真机默认验收模式缺层直接报错；`--gameplay-only` 模拟器模式把缺层降级成诊断
    信息并返回 `None`，由 `PerfCollector` 跳过 SurfaceFlinger 轮询，FPS 保持 null。
    """
    if layer:
        return layer, None
    if not gameplay_only:
        raise RuntimeError(
            "Could not find SurfaceFlinger BLAST layer after cold resume"
            if after_cold_resume
            else "Could not find SurfaceFlinger BLAST layer"
        )
    stage = "冷启恢复后" if after_cold_resume else "启动时"
    return None, (
        f"{stage}未找到 SurfaceFlinger BLAST 层：--gameplay-only 下跳过 "
        "SurfaceFlinger 帧时间采样，surfaceflinger_fps 保持 null"
    )


def lookup_blast_layer(
    adb: AdbClient,
    component: str,
    *,
    gameplay_only: bool,
    after_cold_resume: bool = False,
) -> tuple[str | None, str | None]:
    """查询 BLAST 层；查询本身失败与缺层同样处理，避免模拟器取证直接中断。"""
    query_error = None
    try:
        layer = find_blast_layer(adb, component)
    except (RuntimeError, OSError, subprocess.SubprocessError) as error:
        layer = None
        query_error = str(error)
    layer, diagnostic = resolve_blast_layer(
        layer, gameplay_only=gameplay_only, after_cold_resume=after_cold_resume
    )
    if diagnostic and query_error:
        diagnostic = f"{diagnostic}（SurfaceFlinger 查询失败：{query_error}）"
    return layer, diagnostic


def get_total_pss_kb(adb: AdbClient, package: str) -> int | None:
    return parse_pss_kb(adb.shell("dumpsys", "meminfo", package))


class PerfCollector:
    """后台轮询 SurfaceFlinger latency 与 PSS，线程退出时收集最后一批样本。

    `layer` 为 `None` 时只采 PSS：`--gameplay-only` 模拟器可能没有 BLAST 层，
    缺少帧时间只能保持 `surfaceflinger_fps` 为 null，不得换算成 FPS。
    """

    def __init__(self, adb: AdbClient, layer: str | None, package: str):
        self.adb = adb
        self.layer = layer
        self.package = package
        self.stop_event = threading.Event()
        self.frames_ns: set[int] = set()
        self.layer_latest_ns: int | None = None
        self.refresh_ns = 0
        self.pss_samples: list[tuple[float, int]] = []
        self.lock = threading.Lock()
        self.thread = threading.Thread(target=self._loop, daemon=True)

    def start(self) -> None:
        self.thread.start()

    def stop(self) -> None:
        self.stop_event.set()
        self.thread.join(timeout=5)

    def snapshot_latest_ns(self) -> int | None:
        with self.lock:
            return self.layer_latest_ns

    def rebind_layer(self, layer: str | None) -> None:
        with self.lock:
            self.layer = layer
            self.layer_latest_ns = None

    def sample_once(self) -> None:
        """采样一轮；没有可用的 BLAST 层时只更新 PSS 样本。"""
        self.poll_surfaceflinger()
        self.poll_pss()

    def poll_surfaceflinger(self) -> None:
        with self.lock:
            layer = self.layer
        if layer is None:
            return
        try:
            output = self.adb.shell("dumpsys", "SurfaceFlinger", "--latency", f"'{layer}'")
            lines = [line.strip() for line in output.splitlines() if line.strip()]
            if not lines:
                return
            refresh_ns = int(lines[0])
            new_frames = []
            for line in lines[1:]:
                parts = line.split("\t")
                if len(parts) == 3:
                    actual_ns = int(parts[1])
                    if 0 < actual_ns < (1 << 62):
                        new_frames.append(actual_ns)
            with self.lock:
                if refresh_ns > 0:
                    self.refresh_ns = refresh_ns
                self.frames_ns.update(new_frames)
                if layer == self.layer and new_frames:
                    self.layer_latest_ns = max(new_frames)
        except Exception as error:  # 掉线或瞬时命令失败不终止采样
            print(f"SF poll error: {error}")

    def poll_pss(self) -> None:
        try:
            pss = get_total_pss_kb(self.adb, self.package)
        except Exception:
            return
        if pss is not None:
            with self.lock:
                self.pss_samples.append((time.monotonic(), pss))

    def _loop(self) -> None:
        last_pss = 0.0
        while not self.stop_event.is_set():
            self.poll_surfaceflinger()
            now = time.monotonic()
            if now - last_pss >= 3.0:
                last_pss = now
                self.poll_pss()
            time.sleep(0.45)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "PixelGameDemo：真机 / MuMu 模拟器 24 节点贯通与性能取证。"
            "默认写入 reports/android-<UTC 时间戳>/。"
        ),
        epilog=(
            "路线与事件选项按种子 1 固定。"
            "示例：python scripts/tools/run_android_24_nodes.py --connect 127.0.0.1:7555"
        ),
    )
    parser.add_argument(
        "--adb",
        help="adb 可执行文件路径；默认依次从 ANDROID_HOME、ANDROID_SDK_ROOT、"
        "Godot editor_settings-4.3.tres、PATH 自动发现。",
    )
    parser.add_argument(
        "--serial",
        help="设备序列号，作为 `adb -s <serial>` 前缀，如真机序列号。",
    )
    parser.add_argument(
        "--connect",
        help="先执行 `adb connect <target>` 再采样，如 MuMu 的 127.0.0.1:7555；"
        "未给 --serial 时把 target 当作 -s 目标。",
    )
    parser.add_argument(
        "--out-dir",
        help="证据输出目录；默认项目内被忽略的 reports/android-<UTC 时间戳>/。",
    )
    parser.add_argument("--width", type=int, help="显式覆盖屏幕宽度（默认 wm size 检测）。")
    parser.add_argument("--height", type=int, help="显式覆盖屏幕高度（默认 wm size 检测）。")
    parser.add_argument("--seed", type=int, default=1, choices=(1,), help="局内种子。")
    parser.add_argument("--device-label", default="", help="设备标签，如 'MuMu 12' 或手机型号。")
    parser.add_argument("--expected-apk-sha256", help="要求设备已安装的 APK 与候选包 SHA-256 一致。")
    parser.add_argument("--heavy-load", action="store_true", help="独立运行同一 debug APK 的法杖重负载夹具。")
    parser.add_argument("--compact", action=argparse.BooleanOptionalAction, default=True,
                        help="重负载模式只输出门禁摘要，详细日志落盘。")
    parser.add_argument(
        "--gameplay-only", action="store_true",
        help="只判定设备上的玩法流程，保留采样且不应用 FPS/PSS 门槛；模拟器缺 BLAST 层时记录诊断并跳过 SurfaceFlinger 帧时间采样。",
    )
    parser.add_argument(
        "--verify-force-stop-resume", action="store_true",
        help="在首层第二节点验证地图和战中强杀冷启读档，使用空栏开始测试。",
    )
    parser.add_argument(
        "--emulator-keyboard", action="store_true",
        help="战斗通过 Android Emulator 的 uinput 键盘保持组合键，节点与驻留界面仍由触摸操作。",
    )
    parser.add_argument(
        "--package", default=DEFAULT_PACKAGE, help=f"Android 包名，默认 {DEFAULT_PACKAGE}。"
    )
    parser.add_argument(
        "--activity",
        default=DEFAULT_ACTIVITY,
        help=f"启动 Activity，默认 {DEFAULT_ACTIVITY}（可写全限定组件名）。",
    )
    parser.add_argument(
        "--classify-changed-paths",
        metavar="FILE",
        help="离线 PR 差异分类：读取 `git diff --name-only` 输出文件，判定是否需要运行 Android 候选作业。",
    )
    parser.add_argument(
        "--github-output",
        help="把 run_android/reason 写入 GitHub Actions 输出文件（CI 传 $GITHUB_OUTPUT）。",
    )
    return parser


def launch_component(package: str, activity: str) -> str:
    return activity if "/" in activity else f"{package}/{activity}"


def classify_logcat(logcat: str) -> tuple[list[str], list[str]]:
    errors = []
    warnings = []
    warning_location = False
    for line in logcat.splitlines():
        if "USER WARNING:" in line:
            warnings.append(line)
            warning_location = True
            continue
        if warning_location and re.search(r"\s+at:", line):
            warning_location = False
            continue
        warning_location = False
        if re.search(r"\b(?:SCRIPT ERROR|FATAL EXCEPTION|ERROR:)|\s[EF]\s+(?:godot|AndroidRuntime|libc)\s*:", line):
            errors.append(line)
    return errors, warnings


def mumu_keyboard(adb: AdbClient) -> str | None:
    devices = adb.shell("getevent", "-p", "2>/dev/null")
    match = re.search(r"(/dev/input/event\d+)\r?\n\s+name:\s+\"Xiaomi Keyboard\"", devices)
    return match.group(1) if match else None


class BattleInput:
    """在模拟设备保持组合键，离开战斗时释放所有按键。"""

    def __init__(self, adb: AdbClient, keyboard: str | None):
        self.keyboard = keyboard
        self.held: set[int] = set()
        command = [*adb.base_command, "shell", "-T"]
        command += ["sh"] if keyboard else ["uinput", "-"]
        self.process = subprocess.Popen(command, stdin=subprocess.PIPE, text=True, encoding="ascii")
        if not keyboard:
            try:
                self._register_virtual_keyboard(adb)
            except Exception:
                stop_process(self.process)
                raise

    def _register_virtual_keyboard(self, adb: AdbClient) -> None:
        name = "PixelGameDemo Smoke Keyboard"
        self._send_json({
            "id": 1, "command": "register", "name": name,
            "vid": 0x18D1, "pid": 0x1020, "bus": "usb",
            "configuration": [
                # API 34 uinput accepts numbers for UI_SET_EVBIT and UI_SET_KEYBIT.
                {"type": 100, "data": [1]},
                {"type": 101, "data": [16, 30, 32, 36, 57]},  # Q, A, D, J, Space
            ],
        })
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline and self.process.poll() is None:
            if name in adb.shell("getevent", "-p", timeout=5):
                return
            time.sleep(0.2)
        raise RuntimeError("Android Emulator did not register the uinput keyboard")

    def _send_json(self, payload: dict) -> None:
        self.process.stdin.write(json.dumps(payload) + "\n")
        self.process.stdin.flush()

    def update(self, direction: int, jump: bool, attack: bool) -> None:
        keys = set()
        if direction:
            keys.add(30 if direction < 0 else 32)  # A / D
        if jump:
            keys.add(57)  # Space
        if attack:
            keys.add(36)  # J
        if keys == self.held:
            return
        released = sorted(self.held - keys)
        pressed = sorted(keys - self.held)
        if self.keyboard:
            commands = [f"sendevent {self.keyboard} 1 {key} 0" for key in released]
            commands += [f"sendevent {self.keyboard} 1 {key} 1" for key in pressed]
            commands.append(f"sendevent {self.keyboard} 0 0 0")
            self.process.stdin.write("; ".join(commands) + "\n")
            self.process.stdin.flush()
        else:
            events = [value for key in released for value in (1, key, 0)]
            events.extend(value for key in pressed for value in (1, key, 1))
            events.extend((0, 0, 0))
            self._send_json({"id": 1, "command": "inject", "events": events})
        self.held = keys

    def close(self) -> None:
        try:
            self.update(0, False, False)
        finally:
            try:
                self.process.stdin.close()
            finally:
                try:
                    self.process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    stop_process(self.process)


def stop_process(process: subprocess.Popen) -> None:
    if process.poll() is None:
        process.terminate()
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait(timeout=5)


def finish_sampling(adb: AdbClient, package: str, battle_input, log_process) -> tuple[int | None, str, list[str]]:
    """ADB 断开时保留已有样本，并单独记录未能收集的尾部证据。"""
    errors: list[str] = []

    def attempt(label, operation, fallback=None):
        try:
            return operation()
        except (RuntimeError, OSError, subprocess.SubprocessError) as error:
            errors.append(f"{label}: {error}")
            return fallback

    if battle_input:
        attempt("battle input cleanup", battle_input.close)
    attempt("logcat stream cleanup", lambda: stop_process(log_process))
    pss = attempt("final PSS", lambda: get_total_pss_kb(adb, package))
    logcat = attempt("final logcat", lambda: adb.shell("logcat", "-d", "-s", "godot:*", "AndroidRuntime:E", "libc:F"), "")
    return pss, logcat, errors


def read_battle_log(process: subprocess.Popen, messages: queue.Queue, evidence: Path) -> None:
    with evidence.open("w", encoding="utf-8") as stream:
        for line in process.stdout:
            stream.write(line)
            if is_battle_log_line(line):
                messages.put(line.strip())


def should_jump_for_charge(
    player_x: float, foes, *, near_pixels: float = CHARGE_JUMP_NEAR_PIXELS,
    reaction_seconds: float = CHARGE_JUMP_REACTION_SECONDS,
) -> bool:
    """纯函数：是否已有冲锋精英进入必须起跳躲避的窗口。

    `foes` 为 `RUN_BATTLE_STATE` 的 `[x, velocity_x, charging]` 列表。仅当敌人
    处于冲锋状态、速度方向朝向玩家，且水平距离进入窗口或按当前速度
    即将撞上玩家时为真。提前量留给模拟器的 ADB/uinput 延迟
    和玩家起跳升高。普通追击、背向冲锋与过远目标都不会触发。
    """
    for foe in foes or ():
        if len(foe) < 3 or not foe[2]:
            continue
        enemy_x, velocity = float(foe[0]), float(foe[1])
        gap = player_x - enemy_x
        if velocity * gap <= 0:
            continue
        if abs(gap) <= near_pixels:
            return True
        if abs(gap) / abs(velocity) < reaction_seconds:
            return True
    return False


def should_jump_for_projectile(
    state: dict, direction: int, lead_seconds: float = PROJECTILE_JUMP_LEAD_SECONDS
) -> bool:
    player_vx = direction * 80 if direction else state["vx"] / BATTLE_WORLD_SCALE
    for x, y, vx in state["shots"]:
        closing = vx / BATTLE_WORLD_SCALE - player_vx
        if closing and abs(y - state["y"]) / BATTLE_WORLD_SCALE < 22:
            gap = (state["x"] - x) / BATTLE_WORLD_SCALE
            if 0 < gap / closing < lead_seconds:
                return True
    return False


def jump_key_held(now: float, jump_at: float, airborne_at: float | None) -> bool:
    """判断跳跃键是否仍需按住。

    玩家有 `player.jump_cut_window_ticks = 10`（约 0.167s）的可变跳高截断窗口；
    在回传状态确认离地后还需继续按住，覆盖状态日志与 ADB/uinput 延迟。
    """
    if jump_at <= 0.0 or now - jump_at >= JUMP_MAX_HOLD_SECONDS:
        return False
    if airborne_at is None:
        return True
    return now - airborne_at < JUMP_AIRBORNE_HOLD_SECONDS


def climb_platform(player_x: float, grounded: bool, can_jump: bool) -> tuple[int, bool]:
    # 2× 场景的平台中心 x=280，横跨 x=208–352。
    direction = 1 if player_x < 140 else -1 if player_x > 145 else 0
    return direction, grounded and can_jump and 96 <= player_x <= 155


class ChimeraOpening:
    """首层用房间的单向平台跨过开场冲锋，落到 Boss 身后再追击。"""

    def __init__(self) -> None:
        self.phase = "platform"
        self.crossing_direction = 0

    def advance(
        self, player_x: float, player_y: float, grounded: bool, can_jump: bool, foe,
    ) -> tuple[int, bool] | None:
        enemy_x, enemy_vx, charging = foe
        if self.phase == "platform":
            if grounded and player_y < 130:
                self.phase = "perch"
            else:
                return climb_platform(player_x, grounded, can_jump)
        if self.phase == "perch":
            gap = enemy_x - player_x
            toward = 1 if gap > 0 else -1
            # 爪尖在 Boss 中心前方 168 世界像素。靠近前从平台向 Boss 起跳。
            if charging and enemy_vx * toward < 0 and abs(gap) <= 124 and grounded:
                self.crossing_direction = toward
                self.phase = "crossing"
                return toward, True
            return 0, False
        if self.phase == "crossing":
            if charging and (enemy_x - player_x) * self.crossing_direction >= -36:
                return self.crossing_direction, False
            self.phase = "done"
        return None


def fight(
    adb: AdbClient, mapping: ViewportMapping, timeout: float,
    keyboard: BattleInput | None, messages: queue.Queue, floor: int, node: int, weapon_id: str,
) -> int:
    """用 debug APK 的只读战场坐标预测弹道，经 Android 输入设备操作。"""
    deadline = time.monotonic() + timeout
    facing = 1
    attacks = 0
    attack_at = jump_at = 0.0
    jump_air_seen_at: float | None = None
    humanoid_boss = (floor, node) == (2, 7) and weapon_id == "staff"
    perched = False
    if humanoid_boss:
        attack_range = HUMANOID_STAFF_RANGE
    elif (floor, node) == (0, 7):
        attack_range = CHIMERA_BOSS_ATTACK_RANGE
    else:
        attack_range = WEAPON_ATTACK_RANGES[weapon_id]
    ranged = weapon_id in BOSS_SWAP_WEAPONS
    charge_bow = keyboard is not None and weapon_id == "bow"
    if charge_bow:
        attack_interval, hold_time = 0.92, 0.76
    elif weapon_id in ("longsword", "dual_blades"):
        attack_interval, hold_time = 0.31, MELEE_ATTACK_HOLD_SECONDS
    else:
        # 法杖长按 12 物理帧会转入蓄力招式；点按保持时长必须低于该阈值。
        attack_interval, hold_time = 0.31, 0.10
    # 远程命中会击退冲锋目标。按剩余距离再起跳，避免在目标重新逼近时落地。
    charge_near = RANGED_CHARGE_JUMP_NEAR_PIXELS if ranged else CHARGE_JUMP_NEAR_PIXELS
    charge_reaction = RANGED_CHARGE_JUMP_REACTION_SECONDS if ranged else CHARGE_JUMP_REACTION_SECONDS
    opening = ChimeraOpening() if (floor, node) == (0, 7) else None
    try:
        while time.monotonic() < deadline:
            try:
                message = messages.get(timeout=0.7)
            except queue.Empty:
                # `RUN_BATTLE_STATE` 约 60ms 一条；短暂静默时不能再用旧纯色地板
                # 探针否定林海瓦片战斗房，继续等待匹配的 `RUN_BATTLE_FRAMES`，
                # 否则由外层 45/70 秒超时报错，保留原完成门槛。
                continue
            if message.startswith("RUN_BATTLE_FRAMES"):
                if message.startswith(f"RUN_BATTLE_FRAMES floor={floor} node={node} "):
                    return attacks
                continue
            state = json.loads(message.removeprefix("RUN_BATTLE_STATE "))
            if (state["floor"], state["node"]) != (floor, node):
                continue
            now = time.monotonic()
            player_x = state["x"] / BATTLE_WORLD_SCALE
            foes = [
                (x / BATTLE_WORLD_SCALE, vx / BATTLE_WORLD_SCALE, charging)
                for x, vx, charging in state["foes"]
            ]
            grounded = state["grounded"]
            if not grounded and jump_at > 0.0 and jump_air_seen_at is None:
                jump_air_seen_at = now
            can_jump = now - jump_at > 0.45
            opening_move = opening.advance(
                player_x, state["y"] / BATTLE_WORLD_SCALE, grounded, can_jump, foes[0],
            ) if opening is not None and foes else None
            if humanoid_boss:
                # 地面起跳只有顶点附近能越过接触框，留在平台给跳躲预留高度。
                if grounded:
                    perched = state["y"] / BATTLE_WORLD_SCALE < 130
                if not perched:
                    opening_move = climb_platform(player_x, grounded, can_jump)
            direction = 0
            if opening_move is not None:
                direction, jump = opening_move
                if jump:
                    jump_at = now
                    jump_air_seen_at = None
            else:
                if foes:
                    target, velocity, charging = min(foes, key=lambda foe: abs(foe[0] - player_x))
                    distance = target - player_x
                    toward = 1 if distance > 0 else -1
                    closing_range = attack_range + (18 if charging and velocity * toward < 0 else 0)
                    if abs(distance) > closing_range:
                        if not perched:
                            direction = toward
                    elif facing != toward:
                        direction = toward
                    elif now - attack_at >= attack_interval:
                        attack_at = now
                        attacks += 1
                if grounded and can_jump and (
                    should_jump_for_charge(
                        player_x, foes, near_pixels=charge_near, reaction_seconds=charge_reaction,
                    ) or should_jump_for_projectile(state, direction)
                ):
                    jump_at = now
                    jump_air_seen_at = None
            if direction:
                facing = direction
            if keyboard:
                keyboard.update(
                    direction,
                    jump_key_held(now, jump_at, jump_air_seen_at),
                    now - attack_at < hold_time,
                )
            else:
                if now == jump_at:
                    tap_viewport(adb, mapping, 488, 294)
                if now == attack_at:
                    tap_viewport(adb, mapping, 582, 254)
                if direction:
                    stick_x = 84 + 48 * direction
                    swipe_viewport(adb, mapping, stick_x, 268, stick_x, 268, 120)
    finally:
        if keyboard:
            keyboard.update(0, False, False)
    raise RuntimeError(f"Battle still active after {timeout:.0f}s and {attacks} attacks")


def window_pss_samples(samples: list[dict], start: float | None, end: float | None) -> list[dict]:
    if start is None or end is None:
        return []
    return [sample for sample in samples
            if start <= sample["start_epoch"] <= sample["end_epoch"] <= end]


def run_staff_load(adb: AdbClient, args: argparse.Namespace, component: str,
                   apk_sha256: str, out_dir: Path, log) -> int:
    marker = "files/staff_load_smoke.once"
    problems = []
    samples = []
    smoke = {}
    raw = ""
    start = end = None
    errors = (RuntimeError, OSError, ValueError, subprocess.SubprocessError)

    def gather_log() -> str:
        return adb.shell("logcat", "-d", "-v", "epoch", "-v", "usec", "-s", "godot:*", "AndroidRuntime:E", "libc:F")

    try:
        adb.shell("am", "force-stop", args.package)
        adb.shell("run-as", args.package, "mkdir", "-p", "files")
        adb.shell("run-as", args.package, "touch", marker)
        adb.run("logcat", "-c")
        log(adb.shell("am", "start", "-W", "-n", component))
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            # Bracket dumpsys on the same device wall clock used by logcat -v epoch.
            sample_raw = adb.shell(f"date +%s.%N; dumpsys meminfo {shlex.quote(args.package)}; date +%s.%N")
            with (out_dir / "meminfo.log").open("a", encoding="utf-8") as stream:
                stream.write(sample_raw + "\n")
            lines = sample_raw.strip().splitlines()
            kib = parse_pss_kb(sample_raw)
            if kib is not None:
                samples.append({"start_epoch": float(lines[0]), "end_epoch": float(lines[-1]), "kib": kib})
            raw = gather_log()
            begins = re.findall(r"(?m)^\s*(\d+\.\d+) .*?: STAFF_LOAD_BEGIN\s*$", raw)
            record = re.search(r"(?m)^\s*(\d+\.\d+) .*?: STAFF_LOAD (\{.*\})$", raw)
            if record:
                smoke = json.loads(record[2])
                start = float(begins[-1]) if begins else None
                end = float(record[1])
                break
            time.sleep(0.15)
        if not smoke:
            problems.append({"step": "window", "error": "No STAFF_LOAD result before timeout"})
    except errors as error:
        problems.append({"step": "measurement", "error": str(error)})
    finally:
        for step, action in (
            ("marker_cleanup", lambda: adb.shell("run-as", args.package, "rm", "-f", marker)),
            ("screenshot", lambda: capture_png(adb, out_dir / "staff-load.png")),
        ):
            try:
                action()
            except errors as error:
                problems.append({"step": step, "error": str(error)})
        try:
            raw = gather_log()
        except errors as error:
            problems.append({"step": "final_logcat", "error": str(error)})
        (out_dir / "logcat-godot.txt").write_text(raw, encoding="utf-8")

    in_window = window_pss_samples(samples, start, end)
    max_kib = max((sample["kib"] for sample in in_window), default=0)
    fps = smoke.get("fps", [])
    log_errors, warnings = classify_logcat(raw)
    passed = bool(smoke.get("complete") and len(fps) >= 2 and min(fps) >= 45
                  and 0 < max_kib * 1024 <= 250_000_000 and not log_errors and not problems)
    evidence = {"device": args.device_label, "installed_apk_sha256": apk_sha256,
                "Godot": {"source": RENDERED_FPS_SOURCE, "complete_seconds": len(fps), **smoke},
                "surfaceflinger": {"source": SURFACEFLINGER_FPS_SOURCE, "fps": None},
                "window": {"start_epoch": start, "end_epoch": end, "clock": "Android device wall clock"},
                "pss": {"source": "adb dumpsys meminfo TOTAL PSS", "samples": samples,
                        "in_window_samples": in_window, "max_in_window_kib": max_kib or None},
                "errors": log_errors, "warnings": warnings, "collection_errors": problems, "passed": passed}
    (out_dir / "staff-load.json").write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
    summary = f"Staff heavy load: fps={fps} max_window_pss_kib={max_kib} pass={passed}"
    log(summary)
    if args.compact:
        print(f"{summary}; evidence={out_dir / 'staff-load.json'}")
    return 0 if passed else 1


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.classify_changed_paths:
        return emit_classification(
            Path(args.classify_changed_paths), args.github_output
        )
    if args.expected_apk_sha256 and not _SHA256_RE.fullmatch(args.expected_apk_sha256):
        parser.error("--expected-apk-sha256 需要 64 位十六进制值")

    out_dir = Path(args.out_dir) if args.out_dir else default_out_dir()
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "run.log").write_text("", encoding="utf-8")

    def log(message: str) -> None:
        if not args.heavy_load or not args.compact:
            print(message, flush=True)
        with (out_dir / "run.log").open("a", encoding="utf-8") as stream:
            stream.write(message + "\n")

    adb_path = discover_adb(args.adb)
    serial = args.serial or args.connect
    adb = AdbClient(adb_path, serial)
    if args.connect:
        log(f"adb connect {args.connect}: {adb.connect(args.connect)}")
    log(f"adb: {adb_path} (serial={serial or '<default>'})")
    package_paths = adb.shell("pm", "path", args.package)
    base_apk = re.search(r"(?m)^package:(/[\w./~+=-]+/base\.apk)\s*$", package_paths)
    if not base_apk:
        raise RuntimeError(f"Could not locate installed base APK for {args.package}")
    apk_sha256 = adb.shell("sha256sum", base_apk.group(1)).split()[0]
    log(f"installed APK sha256: {apk_sha256}")
    if args.expected_apk_sha256 and apk_sha256.lower() != args.expected_apk_sha256.lower():
        raise RuntimeError(f"Installed APK does not match candidate SHA-256: {args.expected_apk_sha256}")
    if args.heavy_load:
        return run_staff_load(adb, args, launch_component(args.package, args.activity), apk_sha256, out_dir, log)
    keyboard = None if args.emulator_keyboard else mumu_keyboard(adb)

    if args.width and args.height:
        screen_w, screen_h = landscape_resolution(args.width, args.height)
    else:
        detected_w, detected_h = detect_screen_size(adb)
        screen_w = args.width or detected_w
        screen_h = args.height or detected_h
    mapping = compute_viewport_mapping(screen_w, screen_h)
    log(f"screen: {screen_w}x{screen_h} mapping: {mapping.as_dict()}")

    component = launch_component(args.package, args.activity)
    adb.run("logcat", "-c")
    adb.shell("am", "force-stop", args.package)
    time.sleep(0.5)
    adb.shell("am", "start", "-W", "-n", component)
    time.sleep(2.5)

    layer, layer_diagnostic = lookup_blast_layer(
        adb, component, gameplay_only=args.gameplay_only
    )
    layer_diagnostics = [layer_diagnostic] if layer_diagnostic else []
    if layer_diagnostic:
        log(layer_diagnostic)
    else:
        log(f"Active BLAST layer: {layer}")

    collector = PerfCollector(adb, layer, args.package)
    collector.start()
    log_process = subprocess.Popen(
        [*adb.base_command, "logcat", "-v", "raw", "-s", "godot:I"],
        stdout=subprocess.PIPE, text=True, encoding="utf-8", errors="replace",
    )
    messages: queue.Queue = queue.Queue()
    stream_path = out_dir / "godot-live.log"
    log_reader = threading.Thread(target=read_battle_log, args=(log_process, messages, stream_path), daemon=True)
    log_reader.start()
    battle_input = None
    input_mode = "mumu_keyboard" if keyboard else "emulator_keyboard" if args.emulator_keyboard else "touch_tap"
    time.sleep(0.6)

    run_start_t = time.monotonic()
    total_battle_s = 0.0
    battle_intervals: list[dict] = []

    total_run_s = 0.0
    failure = None
    force_stop_resume = force_stop_record(args.verify_force_stop_resume)
    weapon_checkpoints = []
    try:
        log(f"Input: menus=touch_tap, battle={input_mode}")
        if keyboard or args.emulator_keyboard:
            battle_input = BattleInput(adb, keyboard)
        previous = read_run_checkpoints(adb, args.package)
        start_run_from_title(adb, mapping)
        if not wait_for_map(adb, mapping, ROUTE[0], timeout=10):
            raise RuntimeError("Starting weapon selection did not open the map")
        current = read_run_checkpoints(adb, args.package)
        new_slots = [slot for slot, save in current.items()
                     if save["payload"]["run_id"] != previous.get(slot, {}).get("payload", {}).get("run_id")]
        if len(new_slots) != 1:
            raise RuntimeError(f"Expected one new run checkpoint, found slots {new_slots}")
        run_slot = new_slots[0]
        opening = assert_weapon_checkpoint(current[run_slot], START_WEAPON)
        weapon_checkpoints.append({"after_floor": 0, "slot": run_slot, "map_open": True, **opening})
        log(f"Starting weapon checkpoint: {opening}")
        weapon_id = START_WEAPON
        run_start_t = time.monotonic()
        event_index = 0
        for index, entry in enumerate(ROUTE):
            floor_index = entry["floor_index"]
            node_index = entry["node_index"]
            node_type = entry["type"]
            if not wait_for_map(adb, mapping, entry, timeout=25 if index == 0 else 5):
                capture_png(adb, out_dir / f"unexpected_view_{floor_index}_{node_index}.png")
                raise RuntimeError(f"Map did not unlock ({floor_index}, {node_index})")
            vx, vy = node_tap_viewport(floor_index, node_index)
            log(f"Entering ({floor_index}, {node_index}) [{node_type}]...")
            verify_resume_here = args.verify_force_stop_resume and index == FORCE_STOP_ROUTE_INDEX
            if node_type in ("combat", "elite", "boss"):
                if verify_resume_here:
                    log("Verifying adb force-stop on the map and in battle")
                    verify_force_stop_resume(
                        adb, mapping, args.package, component, entry, force_stop_resume, messages,
                    )
                    resumed_layer, resume_diagnostic = lookup_blast_layer(
                        adb,
                        component,
                        gameplay_only=args.gameplay_only,
                        after_cold_resume=True,
                    )
                    if resume_diagnostic:
                        layer_diagnostics.append(resume_diagnostic)
                        log(resume_diagnostic)
                    collector.rebind_layer(resumed_layer)
                else:
                    enter_battle(adb, mapping, entry, messages)
                battle_wall_start = time.monotonic()
                sf_start = collector.snapshot_latest_ns()
                try:
                    attempts = fight(
                        adb, mapping, 70 if node_type == "boss" else 45,
                        battle_input, messages, floor_index, node_index, weapon_id,
                    )
                except RuntimeError:
                    capture_png(adb, out_dir / f"stuck_{floor_index}_{node_index}.png")
                    raise

                sf_end = collector.snapshot_latest_ns()
                battle_wall_end = time.monotonic()
                total_battle_s += battle_wall_end - battle_wall_start
                battle_intervals.append(
                    {
                        "floor": floor_index,
                        "node": node_index,
                        "type": node_type,
                        "wall_s": round(battle_wall_end - battle_wall_start, 3),
                        "sf_start_ns": sf_start,
                        "sf_end_ns": sf_end,
                        "attacks": attempts,
                    }
                )

                time.sleep(0.25)
                raw = capture_raw(adb)
                if drain_defeat_summary(messages):
                    capture_png(adb, out_dir / f"unexpected_defeat_{floor_index}_{node_index}.png")
                    raise RuntimeError(f"Defeated at ({floor_index}, {node_index})")
                if index != len(ROUTE) - 1 and is_restart_screen(raw, mapping):
                    capture_png(adb, out_dir / f"unexpected_defeat_{floor_index}_{node_index}.png")
                    raise RuntimeError(f"Defeated at ({floor_index}, {node_index})")
                if node_type in ("combat", "elite"):
                    tap_viewport(adb, mapping, 112, 192)  # Contract Card 0
                    time.sleep(0.35)
                    if verify_resume_here:
                        if not wait_for_map(adb, mapping, ROUTE[index + 1], timeout=10):
                            raise RuntimeError("Reentered battle did not settle and unlock the following node")
                        force_stop_resume.update(active_step=None, passed=True)
                        log("Both force-stop cold resumes and battle completion passed")
                elif node_type == "boss" and floor_index < 2:
                    time.sleep(0.35)
                    weapon_id = BOSS_SWAP_WEAPONS[floor_index]
                    reshape_weapon(adb, mapping, weapon_id)
                    if not wait_for_map(adb, mapping, ROUTE[index + 1], timeout=10):
                        raise RuntimeError(f"Floor {floor_index + 1} weapon swap did not restore the map")
                    saved = read_run_checkpoints(adb, args.package).get(run_slot)
                    if saved is None:
                        raise RuntimeError(f"Missing save slot {run_slot} after swapping to {weapon_id}")
                    swap = assert_weapon_checkpoint(saved, weapon_id)
                    weapon_checkpoints.append({"after_floor": floor_index + 1, "slot": run_slot, "map_open": True, **swap})
                    log(f"Floor {floor_index + 1} swap checkpoint: {swap}")
                elif node_type == "boss" and floor_index == 2:
                    time.sleep(1.0)
                    raw = capture_raw(adb)  # 黑场结束后重新采样固定页脚。
                    capture_png(adb, out_dir / "victory_summary_android.png")
                    summary_log = adb.shell("logcat", "-d", "-s", "godot:*")
                    if not is_restart_screen(raw, mapping) or "RUN_SUMMARY seed=1 completed=true" not in summary_log:
                        raise RuntimeError("Did not reach victory summary screen after Floor 3 Boss")
                continue

            tap_viewport(adb, mapping, vx, vy)
            time.sleep(0.45)
            if node_type == "shop":
                raw = capture_raw(adb)
                if not is_shop_screen(raw, mapping):
                    capture_failure_png(adb, out_dir, f"unexpected_shop_{floor_index}_{node_index}")
                    raise RuntimeError("ShopView service tiles not visible")
                tap_viewport(adb, mapping, 514, 280)  # ShopView service 8
                time.sleep(0.3)
            elif node_type == "rest":
                raw = capture_raw(adb)
                if not is_rest_screen(raw, mapping):
                    capture_failure_png(adb, out_dir, f"unexpected_rest_{floor_index}_{node_index}")
                    raise RuntimeError("RestView background not visible")
                tap_viewport(adb, mapping, 320, 164)  # RestView/Main/Heal
                time.sleep(0.25)
                if not is_map_at(capture_raw(adb), mapping, ROUTE[index + 1]):
                    tap_viewport(adb, mapping, 320, 324)  # RestView/Leave
                    time.sleep(0.25)
            else:
                raw = capture_raw(adb)
                if not is_event_screen(raw, mapping):
                    capture_failure_png(adb, out_dir, f"unexpected_event_{floor_index}_{node_index}")
                    raise RuntimeError("EventView screen not visible")
                if event_index == 0:
                    tap_viewport(adb, mapping, 320, 192)  # 血秤：付货币恢复生命
                    time.sleep(0.25)
                    if is_event_result_screen(capture_raw(adb), mapping):
                        tap_viewport(adb, mapping, 320, 294)  # EventView/Result/Continue
                    else:
                        tap_viewport(adb, mapping, 320, EVENT_LEAVE_Y)
                else:
                    tap_viewport(adb, mapping, 320, EVENT_LEAVE_Y)
                event_index += 1
                time.sleep(0.3)

        run_end_t = time.monotonic()
        total_run_s = run_end_t - run_start_t

        # 同种子重开验证：点击按钮中心，用边缘填充色判态。
        time.sleep(1.0)
        tap_viewport(adb, mapping, 196, 306)
        time.sleep(0.6)
        capture_png(adb, out_dir / "after_restart_android.png")
        if not is_map_at(capture_raw(adb), mapping, ROUTE[0]):
            raise RuntimeError("Same-seed restart did not unlock Floor 1 Node 1")
    except (RuntimeError, OSError, subprocess.SubprocessError) as error:
        total_run_s = time.monotonic() - run_start_t
        failure = str(error)
        capture_failure_png(adb, out_dir, "failure_screen")
        log(f"Gameplay gate: FAIL — {failure}")
    finally:
        collector.stop()
    final_pss, logcat, sampling_errors = finish_sampling(adb, args.package, battle_input, log_process)
    log_reader.join(timeout=5)
    if not logcat and stream_path.is_file():
        logcat = stream_path.read_text(encoding="utf-8")
    log_errors, log_warnings = classify_logcat(logcat)
    (out_dir / "logcat.txt").write_text(logcat, encoding="utf-8")

    with collector.lock:
        all_frames = sorted(collector.frames_ns)
        refresh_ns = collector.refresh_ns
        pss_samples = list(collector.pss_samples)

    rendered_fps = parse_rendered_fps(logcat)
    battles_report, all_complete_seconds = build_battle_report(
        battle_intervals, all_frames, rendered_fps
    )

    pss_values = [sample for _, sample in pss_samples] + ([final_pss] if final_pss else [])
    gate_checks: list[str] = []
    if failure is not None:
        gate_checks.append(f"gameplay_error: {failure}")
    if args.verify_force_stop_resume and not force_stop_resume["passed"]:
        gate_checks.append("force_stop_resume 未完成")
    if len(battles_report) != 12:
        gate_checks.append(f"battles={len(battles_report)}，预期 12")
    if not args.gameplay_only and min(all_complete_seconds, default=0) < 45:
        gate_checks.append("最低完整秒 FPS 低于 45")
    if not args.gameplay_only and not (0 < max(pss_values, default=0) * 1024 <= 250_000_000):
        gate_checks.append("PSS 缺失或超过 250 MB")
    if log_errors:
        gate_checks.append(f"logcat 错误 {len(log_errors)} 条")
    gate_checks.extend(sampling_errors)
    passed = not gate_checks
    evidence = {
        "schema_version": 4,
        "generated_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "script": "scripts/tools/run_android_24_nodes.py",
        "device": args.device_label or serial or "default adb device",
        "seed": args.seed,
        "serial": serial,
        "adb": str(adb_path),
        "component": component,
        "installed_apk_sha256": apk_sha256,
        "screen": {"width": screen_w, "height": screen_h},
        "viewport": {"width": VIEWPORT_W, "height": VIEWPORT_H, **mapping.as_dict()},
        "layer": layer,
        "refresh_ns": refresh_ns,
        "refresh_hz": round(1e9 / refresh_ns, 2) if refresh_ns else None,
        "total_wall_s": round(total_run_s, 3),
        "battle_wall_s": round(total_battle_s, 3),
        "non_battle_wall_s": round(total_run_s - total_battle_s, 3),
        "total_pss_kb": {
            "min": min(pss_values) if pss_values else None,
            "max": max(pss_values) if pss_values else None,
            "final": final_pss,
            "samples": len(pss_values),
        },
        "pss_samples": [
            {"seconds_since_route_start": round(t - run_start_t, 3), "pss_kb": pss}
            for t, pss in pss_samples
        ],
        "overall_min_complete_second_fps": (
            min(all_complete_seconds) if all_complete_seconds else None
        ),
        "overall_avg_complete_second_fps": (
            round(sum(all_complete_seconds) / len(all_complete_seconds), 2)
            if all_complete_seconds
            else None
        ),
        "battles": battles_report,
        "force_stop_resume": force_stop_resume,
        "input": {"menu": "touch_tap", "battle": input_mode},
        "weapon_checkpoints": weapon_checkpoints,
        "gameplay_error": failure,
        "log_errors": log_errors,
        "log_warnings": log_warnings,
        "sampling_errors": sampling_errors,
        "sampling_diagnostics": layer_diagnostics,
        "gate": {"passed": passed, "checks": gate_checks, "performance_required": not args.gameplay_only},
        "godot_logcat": logcat,
    }
    evidence_problems = validate_evidence_report(evidence, require_complete_seconds=not args.gameplay_only)
    if evidence_problems:
        passed = False
        evidence["gate"] = {
            "passed": False,
            "checks": gate_checks + [f"证据口径: {problem}" for problem in evidence_problems],
            "performance_required": not args.gameplay_only,
        }
    summary = summarize_evidence(evidence)
    evidence_path = out_dir / "android_evidence.json"
    evidence_path.write_text(
        json.dumps(evidence, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    log(f"DONE! Evidence saved to: {evidence_path}")
    log(
        "Total wall s: {total} | Battle s: {battle} | Non-battle s: {non_battle}".format(
            total=evidence["total_wall_s"],
            battle=evidence["battle_wall_s"],
            non_battle=evidence["non_battle_wall_s"],
        )
    )
    log(f"TOTAL PSS KB: {evidence['total_pss_kb']}")
    log(
        "Overall min complete-second FPS: "
        f"{evidence['overall_min_complete_second_fps']} "
        f"avg: {evidence['overall_avg_complete_second_fps']}"
    )
    log(
        "Sampling: Godot frame_post_draw complete_seconds="
        f"{summary['rendered_fps']['complete_seconds']} "
        f"min={summary['rendered_fps']['min_fps']}; "
        "SurfaceFlinger measured_battles="
        f"{summary['surfaceflinger_fps']['measured_battles']} "
        f"empty_battles={summary['surfaceflinger_fps']['empty_battles']}"
    )
    if layer_diagnostics:
        log(
            "Sampling diagnostics: "
            f"{len(layer_diagnostics)} 条缺 BLAST 层记录"
            "（只影响 SurfaceFlinger 帧时间采样，不改变玩法门禁）"
        )
    log(f"Gate: {'PASS' if passed else 'FAIL'} checks={evidence['gate']['checks']}")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    raise SystemExit(main())
