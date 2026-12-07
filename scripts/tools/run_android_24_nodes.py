#!/usr/bin/env python3
"""PixelGameDemo 真机 / MuMu 模拟器 24 节点贯通与性能取证脚本。

阶段 1 复盘 P1-3 收编版：把原先写死机器绝对路径与私有 scratch 目录的一次性
脚本通用化为可复用工具。脚本按阶段 1 种子 1 的固定三层 24 节点路线点击，
采集 SurfaceFlinger 帧时间、内存 PSS 与 Godot logcat，并把 JSON、日志与
截图写入项目内已被忽略的 `reports/android-<UTC 时间戳>/`。

坐标映射遵循 `project.godot` 的 `viewport + integer` 规则：
    scale = max(1, min(screen_w // 320, screen_h // 180))
    offset_x = (screen_w - 320 * scale) // 2
    offset_y = (screen_h - 180 * scale) // 2

`RestartSameSeedButton` 的判态不再采样按钮居中文字，而采样按钮填充色边缘的
多点像素（`scenes/run/run.tscn` 的 Fill 矩形），避免 MuMu 与真机字形差异导致
把白色文字误判成非重开界面。所有截屏都经 Python `subprocess.check_output`
读取二进制，不使用 shell 重定向。

用法：
    python scripts/tools/run_android_24_nodes.py --connect 127.0.0.1:7555
    python scripts/tools/run_android_24_nodes.py --serial <序列号> --seed 1
    python scripts/tools/run_android_24_nodes.py --help
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable, Sequence

VIEWPORT_W = 320
VIEWPORT_H = 180
DEFAULT_PACKAGE = "org.pixelgamedemo.vs1"
DEFAULT_ACTIVITY = "com.godot.game.GodotApp"
PROJECT_ROOT = Path(__file__).resolve().parents[2]
REPORTS_DIR = PROJECT_ROOT / "reports"

# 与 `scripts/ui/route_view.gd` 的 NODE_SIZE / NODE_STEP_X / ORIGIN_X /
# FLOOR_ROW_Y 保持一致；节点点击点取节点矩形中心。
NODE_ORIGIN_X = 28.0
NODE_STEP_X = 36.0
NODE_CENTER_DX = 15.0
NODE_CENTER_DY = 18.0
FLOOR_ROW_Y = (128.0, 76.0, 24.0)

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
# (left, top, right, bottom)：按钮 (48,142)-(148,164)，Fill 内缩 1 px。
RESTART_FILL_RECT = (49.0, 143.0, 147.0, 163.0)
# 与 run.tscn 的 Color(0.24, 0.48, 0.34) 一致。
RESTART_FILL_RGB = (61, 122, 87)
RESTART_RGB_TOLERANCE = (30, 33, 28)
RESTART_FILL_INSET = 3.0
# 多点采样中至少这么多比例命中才判为重开界面。
RESTART_MIN_HIT_RATIO = 2.0 / 3.0

# 战斗内左上角红色生命方块，沿用阶段 1 采样点 (vx=8, vy=8)。
BATTLE_PROBE = (8.0, 8.0)
BATTLE_RGB_MIN_RED = 160
BATTLE_RGB_MAX_GREEN = 100
BATTLE_RGB_MAX_BLUE = 100


@dataclass(frozen=True)
class ViewportMapping:
    """逻辑视口 (320x180) 到设备像素的整数缩放映射。"""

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


def is_battle_screen(raw: bytes, mapping: ViewportMapping) -> bool:
    """战斗内左上角红色生命方块判态。"""
    px, py = viewport_to_pixel(*BATTLE_PROBE, mapping)
    try:
        r, g, b = sample_raw_rgb(raw, mapping.screen_w, mapping.screen_h, px, py)
    except (ValueError, IndexError):
        return False
    return (
        r > BATTLE_RGB_MIN_RED
        and g < BATTLE_RGB_MAX_GREEN
        and b < BATTLE_RGB_MAX_BLUE
    )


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
        "duration_s": round(duration_s, 3),
        "frame_count": len(battle_frames),
        "avg_fps": round(avg_fps, 2),
        "complete_seconds": complete_seconds,
        "per_second_fps": per_second_fps,
        "min_complete_second_fps": min(per_second_fps) if per_second_fps else None,
    }


def default_out_dir(root: Path = REPORTS_DIR, now: datetime | None = None) -> Path:
    """默认证据目录：项目内被 `.gitignore` 忽略的 `reports/android-<UTC 时间戳>/`。"""
    timestamp = (now or datetime.now(timezone.utc)).strftime("%Y%m%dT%H%M%SZ")
    return root / f"android-{timestamp}"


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


def capture_raw(adb: AdbClient) -> bytes:
    return adb.run("exec-out", "screencap", binary=True)


def detect_screen_size(adb: AdbClient) -> tuple[int, int]:
    parsed = parse_wm_size(adb.shell("wm", "size"))
    if parsed is None:
        raise RuntimeError("adb shell wm size 未返回可解析的分辨率")
    return landscape_resolution(*parsed)


def find_blast_layer(adb: AdbClient, component: str) -> str | None:
    marker = f"SurfaceView[{component}](BLAST)"
    for line in adb.shell("dumpsys", "SurfaceFlinger", "--list").splitlines():
        if marker in line:
            return line.strip()
    return None


def get_total_pss_kb(adb: AdbClient, package: str) -> int | None:
    return parse_pss_kb(adb.shell("dumpsys", "meminfo", package))


class PerfCollector:
    """后台轮询 SurfaceFlinger latency 与 PSS，线程退出时收集最后一批样本。"""

    def __init__(self, adb: AdbClient, layer: str, package: str):
        self.adb = adb
        self.layer = layer
        self.package = package
        self.stop_event = threading.Event()
        self.frames_ns: set[int] = set()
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
            return max(self.frames_ns) if self.frames_ns else None

    def _loop(self) -> None:
        last_pss = 0.0
        while not self.stop_event.is_set():
            try:
                output = self.adb.shell(
                    "dumpsys", "SurfaceFlinger", "--latency", f"'{self.layer}'"
                )
                lines = [line.strip() for line in output.splitlines() if line.strip()]
                if lines:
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
            except Exception as error:  # 掉线或瞬时命令失败不终止采样
                print(f"SF poll error: {error}")

            now = time.monotonic()
            if now - last_pss >= 3.0:
                last_pss = now
                try:
                    pss = get_total_pss_kb(self.adb, self.package)
                    if pss is not None:
                        with self.lock:
                            self.pss_samples.append((now, pss))
                except Exception:
                    pass
            time.sleep(0.45)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "PixelGameDemo 阶段 1：真机 / MuMu 模拟器 24 节点贯通与性能取证。"
            "默认写入 reports/android-<UTC 时间戳>/。"
        ),
        epilog=(
            "路线布局按阶段 1 种子 1 固定；--seed 仅写入取证元信息。"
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
    parser.add_argument("--seed", type=int, default=1, help="局内种子，默认 1（仅记录元信息）。")
    parser.add_argument("--device-label", default="", help="设备标签，如 'MuMu 12' 或手机型号。")
    parser.add_argument(
        "--package", default=DEFAULT_PACKAGE, help=f"Android 包名，默认 {DEFAULT_PACKAGE}。"
    )
    parser.add_argument(
        "--activity",
        default=DEFAULT_ACTIVITY,
        help=f"启动 Activity，默认 {DEFAULT_ACTIVITY}（可写全限定组件名）。",
    )
    return parser


def launch_component(package: str, activity: str) -> str:
    return activity if "/" in activity else f"{package}/{activity}"


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)

    out_dir = Path(args.out_dir) if args.out_dir else default_out_dir()
    out_dir.mkdir(parents=True, exist_ok=True)
    log_lines: list[str] = []

    def log(message: str) -> None:
        print(message)
        log_lines.append(message)

    adb_path = discover_adb(args.adb)
    serial = args.serial or args.connect
    adb = AdbClient(adb_path, serial)
    if args.connect:
        log(f"adb connect {args.connect}: {adb.connect(args.connect)}")
    log(f"adb: {adb_path} (serial={serial or '<default>'})")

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

    layer = find_blast_layer(adb, component)
    log(f"Active BLAST layer: {layer}")
    if not layer:
        raise RuntimeError("Could not find SurfaceFlinger BLAST layer")

    collector = PerfCollector(adb, layer, args.package)
    collector.start()
    time.sleep(0.6)

    run_start_t = time.monotonic()
    total_battle_s = 0.0
    battle_intervals: list[dict] = []

    for entry in ROUTE:
        floor_index = entry["floor_index"]
        node_index = entry["node_index"]
        node_type = entry["type"]
        if is_restart_screen(capture_raw(adb), mapping):
            capture_png(adb, out_dir / f"unexpected_defeat_before_{floor_index}_{node_index}.png")
            raise RuntimeError(f"Defeated before ({floor_index}, {node_index})")
        vx = NODE_ORIGIN_X + node_index * NODE_STEP_X + NODE_CENTER_DX
        vy = FLOOR_ROW_Y[floor_index] + NODE_CENTER_DY
        log(f"Entering ({floor_index}, {node_index}) [{node_type}]...")
        tap_viewport(adb, mapping, vx, vy)
        time.sleep(0.45)

        if node_type in ("combat", "elite", "boss"):
            battle_wall_start = time.monotonic()
            time.sleep(0.2)
            sf_start = collector.snapshot_latest_ns()

            # 向右走位到挥砍距离（约 310-350 px，带加速契约也安全）。
            swipe_viewport(adb, mapping, 42, 134, 68, 134, 1900)
            time.sleep(0.15)

            attempts = 0
            while is_battle_screen(capture_raw(adb), mapping) and attempts < 36:
                tap_viewport(adb, mapping, 291, 127)
                time.sleep(0.42)
                attempts += 1
                if attempts % 2 == 0 and is_battle_screen(capture_raw(adb), mapping):
                    swipe_viewport(adb, mapping, 42, 134, 68, 134, 200)
                    time.sleep(0.1)

            if is_battle_screen(capture_raw(adb), mapping):
                capture_png(adb, out_dir / f"stuck_{floor_index}_{node_index}.png")
                raise RuntimeError(
                    f"Still in battle at ({floor_index}, {node_index}) after {attempts} attempts"
                )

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
            if node_type in ("combat", "elite"):
                tap_viewport(adb, mapping, 56, 96)  # Contract Card 0
                time.sleep(0.35)
            elif node_type == "boss" and floor_index < 2:
                tap_viewport(adb, mapping, 160, 128)  # WeaponReselectView Continue
                time.sleep(0.35)
            elif node_type == "boss" and floor_index == 2:
                time.sleep(1.0)
                capture_png(adb, out_dir / "victory_summary_android.png")
                if not is_restart_screen(capture_raw(adb), mapping):
                    raise RuntimeError("Did not reach victory summary screen after Floor 3 Boss")
        elif node_type == "shop":
            tap_viewport(adb, mapping, 160, 96)
            time.sleep(0.3)
        elif node_type == "rest":
            tap_viewport(adb, mapping, 160, 96)  # 满血时该按钮禁用，下面再走离开
            time.sleep(0.25)
            raw = capture_raw(adb)
            still_on_option = False
            try:
                r, g, b = sample_raw_rgb(
                    raw, screen_w, screen_h, *viewport_to_pixel(50, 123, mapping)
                )
                still_on_option = 90 <= r <= 140 and 110 <= g <= 160 and 150 <= b <= 200
            except (ValueError, IndexError):
                pass
            if still_on_option:
                tap_viewport(adb, mapping, 160, 136)
                time.sleep(0.25)
        else:
            tap_viewport(adb, mapping, 160, 136)  # Event: always Leave
            time.sleep(0.3)

    run_end_t = time.monotonic()
    total_run_s = run_end_t - run_start_t

    # 同种子重开验证：点击按钮中心，用边缘填充色判态。
    time.sleep(1.0)
    tap_viewport(adb, mapping, 98, 153)
    time.sleep(0.6)
    capture_png(adb, out_dir / "after_restart_android.png")

    collector.stop()
    final_pss = get_total_pss_kb(adb, args.package)
    logcat = adb.shell("logcat", "-d", "-s", "godot:*")

    with collector.lock:
        all_frames = sorted(collector.frames_ns)
        refresh_ns = collector.refresh_ns
        pss_samples = list(collector.pss_samples)

    battles_report = []
    all_complete_seconds: list[int] = []
    for battle in battle_intervals:
        fps_stats = compute_battle_fps(all_frames, battle["sf_start_ns"], battle["sf_end_ns"])
        battle_out = dict(battle)
        battle_out["fps"] = fps_stats
        battles_report.append(battle_out)
        if fps_stats and fps_stats["per_second_fps"]:
            all_complete_seconds.extend(fps_stats["per_second_fps"])

    pss_values = [sample for _, sample in pss_samples] + ([final_pss] if final_pss else [])
    evidence = {
        "schema_version": 1,
        "generated_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "script": "scripts/tools/run_android_24_nodes.py",
        "device": args.device_label or serial or "default adb device",
        "seed": args.seed,
        "serial": serial,
        "adb": str(adb_path),
        "component": component,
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
        "overall_min_complete_second_fps": (
            min(all_complete_seconds) if all_complete_seconds else None
        ),
        "overall_avg_complete_second_fps": (
            round(sum(all_complete_seconds) / len(all_complete_seconds), 2)
            if all_complete_seconds
            else None
        ),
        "battles": battles_report,
        "godot_logcat": logcat,
    }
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
    (out_dir / "run.log").write_text("\n".join(log_lines) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    raise SystemExit(main())
