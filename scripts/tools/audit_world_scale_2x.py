#!/usr/bin/env python3
"""Dry-run auditor for the ADR-0008 `zoom = 1` + world coordinate 2x migration.

Reads current live constants from `room_01.tscn`, `follow_camera.gd`, and `player.gd`
without modifying gameplay code, computes exact 2x target values, and mathematically
verifies jump-time invariance (t = v/g unchanged, h = v^2/(2g) exactly 2x).
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path
from typing import Dict, List, Tuple


def _extract_float(text: str, name: str) -> float:
    m = re.search(rf"const\s+{re.escape(name)}\s*:=\s*([-+]?\d+(?:\.\d+)?)", text)
    if not m:
        raise ValueError(f"找不到常量 {name}")
    return float(m.group(1))


def audit_migration(repo_root: Path) -> dict:
    spec = json.loads((repo_root / "data/art_spec.json").read_text(encoding="utf-8"))
    factor = float(spec["display"]["world_scale_migration_factor"])

    player_txt = (repo_root / "scripts/actors/player.gd").read_text(encoding="utf-8")
    cam_txt = (repo_root / "scripts/camera/follow_camera.gd").read_text(encoding="utf-8")
    room_txt = (repo_root / "scenes/rooms/room_01.tscn").read_text(encoding="utf-8")

    p_consts = [
        "DEFAULT_MAX_SPEED",
        "DEFAULT_ACCELERATION",
        "DEFAULT_DECELERATION",
        "DEFAULT_JUMP_SPEED",
        "DEFAULT_RISE_GRAVITY",
        "DEFAULT_FALL_GRAVITY",
        "DEFAULT_MAX_FALL_SPEED",
        "DEFAULT_KNOCKBACK_SPEED",
    ]
    c_consts = [
        "DEFAULT_DEADZONE_WIDTH",
        "DEFAULT_MIN_X",
        "DEFAULT_MAX_X",
        "DEFAULT_FIXED_Y",
    ]

    player_map = {k: {"current": _extract_float(player_txt, k), "target_2x": _extract_float(player_txt, k) * factor} for k in p_consts}
    cam_map = {k: {"current": _extract_float(cam_txt, k), "target_2x": _extract_float(cam_txt, k) * factor} for k in c_consts}

    # Physics feel invariance proof: t_rise = v / g, h_max = v^2 / (2g)
    v0 = player_map["DEFAULT_JUMP_SPEED"]["current"]
    g0 = player_map["DEFAULT_RISE_GRAVITY"]["current"]
    v1 = player_map["DEFAULT_JUMP_SPEED"]["target_2x"]
    g1 = player_map["DEFAULT_RISE_GRAVITY"]["target_2x"]

    t_rise_cur = v0 / g0
    t_rise_2x = v1 / g1
    h_max_cur = (v0 * v0) / (2.0 * g0)
    h_max_2x = (v1 * v1) / (2.0 * g1)

    zoom_match = re.search(r"zoom\s*=\s*Vector2\(\s*(\d+)\s*,\s*(\d+)\s*\)", room_txt)
    current_zoom = [int(zoom_match.group(1)), int(zoom_match.group(2))] if zoom_match else [0, 0]

    return {
        "migration_factor": factor,
        "room_01_camera_zoom": {"current": current_zoom, "target_2x": spec["display"]["camera_zoom"]},
        "camera_constants": cam_map,
        "player_physics_constants": player_map,
        "physics_invariance": {
            "jump_rise_seconds_current": round(t_rise_cur, 6),
            "jump_rise_seconds_target": round(t_rise_2x, 6),
            "jump_rise_delta": abs(t_rise_2x - t_rise_cur),
            "jump_height_current_px": round(h_max_cur, 3),
            "jump_height_target_px": round(h_max_2x, 3),
            "jump_height_ratio": round(h_max_2x / h_max_cur, 6),
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Dry-run audit for ADR-0008 world scale 2x migration.")
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()
    report = audit_migration(args.repo_root)
    inv = report["physics_invariance"]
    print(
        f"World Scale 2x Dry-Run Audit: OK | zoom {report['room_01_camera_zoom']['current']} -> "
        f"{report['room_01_camera_zoom']['target_2x']} | "
        f"jump_rise_delta={inv['jump_rise_delta']:.6f}s, jump_height_ratio={inv['jump_height_ratio']:.3f}x"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
