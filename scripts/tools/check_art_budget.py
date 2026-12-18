#!/usr/bin/env python3
"""Global APK art budget and art_spec.json compliance gate.

Checks the registered player, enemy and Boss PNGs and room tiles against
`data/art_spec.json`, and sums the PNG footprint across the runtime project.

Exits 0 on pass, 1 on any violation.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path, PurePosixPath
from typing import List, Tuple

from art_catalog import load_catalog


ENEMY_SPRITES_DIR = "assets/sprites/enemies"
ENEMY_TIERS = ("regular_enemy", "elite_enemy")


def check_enemy_sprites(repo_root: Path, spec: dict) -> list[str]:
    errors: list[str] = []
    registry = spec.get("enemy_sprites")
    if not isinstance(registry, dict):
        return ["enemy_sprites 必须是按敌人 ID 登记的对象"]

    bosses = spec.get("boss_prototypes", {})
    boss_atlases = {cfg["atlas_png"] for cfg in bosses.values()}
    for path in sorted(boss_atlases):
        if any(path.startswith(f"{ENEMY_SPRITES_DIR}/{tier}/") for tier in ENEMY_TIERS):
            errors.append(f"Boss 图集不能放在普通或精英敌人目录: {path}")

    inventory = {
        png.relative_to(repo_root).as_posix(): png
        for png in (repo_root / ENEMY_SPRITES_DIR).rglob("*")
        if png.suffix.lower() == ".png" and png.is_file()
    }
    registered: set[str] = set()
    for enemy_id, config in registry.items():
        if not re.fullmatch(r"[a-z0-9_]+", enemy_id) or not isinstance(config, dict):
            errors.append(f"无效的敌人美术登记: {enemy_id}")
            continue
        tier = config.get("tier")
        if tier not in ENEMY_TIERS:
            errors.append(f"敌人 {enemy_id} 的美术类别无效: {tier}")
            continue
        pngs = config.get("pngs")
        if not isinstance(pngs, list) or not pngs:
            errors.append(f"敌人 {enemy_id} 至少须登记一张 PNG")
            continue

        owner_dir = PurePosixPath(ENEMY_SPRITES_DIR, tier, enemy_id)
        enemy_bytes = 0
        for png in pngs:
            if not isinstance(png, str):
                errors.append(f"敌人 {enemy_id} 的 PNG 路径必须是字符串")
                continue
            if png in boss_atlases or enemy_id in bosses:
                errors.append(f"敌人 {enemy_id} 已登记为 Boss: {png}")
                continue
            path = PurePosixPath(png)
            if (path.as_posix() != png or "\\" in png or ".." in path.parts
                    or path.suffix != ".png" or not path.is_relative_to(owner_dir)):
                errors.append(f"敌人 {enemy_id} 的 PNG 路径须位于 {owner_dir}/: {png}")
                continue
            if png in registered:
                errors.append(f"敌人 {enemy_id} 重复登记 PNG: {png}")
                continue
            registered.add(png)
            if png not in inventory:
                errors.append(f"缺少敌人 PNG ({enemy_id}): {png}")
                continue
            enemy_bytes += inventory[png].stat().st_size
        limit = spec["canvas_tiers"][tier]["max_bytes_per_enemy"]
        if enemy_bytes > limit:
            errors.append(f"敌人 {enemy_id} ({tier}) PNG 合计超出上限: {enemy_bytes} B > {limit} B")

    for png in sorted(inventory.keys() - registered - boss_atlases):
        errors.append(f"未登记敌人 PNG: {png}")
    return errors


def evaluate_art_budget(repo_root: Path) -> Tuple[bool, List[str], dict]:
    spec_path = repo_root / "data/art_spec.json"
    if not spec_path.exists():
        return False, ["缺少美术规格契约 data/art_spec.json"], {}

    try:
        spec = load_catalog(repo_root)
    except (OSError, ValueError, KeyError, TypeError) as error:
        return False, [str(error)], {}
    errors: List[str] = []
    tiers = spec["canvas_tiers"]
    total_limit = int(spec["apk_art_budget"]["total_art_budget_bytes"])

    # 1. Check registered player sheets
    # anchor_png 仅用于离线比对，不得作为运行时图集。
    for row in spec["playable_characters"].values():
        for outfit in row.get("outfits", {}).values():
            for layer in ("body", "weapon"):
                path = repo_root / outfit[layer + "_sheet_png"]
                limit = tiers["playable_character"]["max_bytes_" + layer + "_sheet"]
                if not path.is_file() or path.resolve().is_relative_to((repo_root / "docs").resolve()):
                    errors.append(f"缺少运行时图集或引用了离线图: {path}")
                elif path.stat().st_size > limit:
                    errors.append(f"{path} 超出上限: {path.stat().st_size} B > {limit} B")

    errors.extend(check_enemy_sprites(repo_root, spec))

    # 2. Check registered boss prototypes
    for boss_id, bcfg in spec.get("boss_prototypes", {}).items():
        atlas_p = repo_root / bcfg["atlas_png"]
        if not atlas_p.exists():
            errors.append(f"缺少 Boss 图集 ({boss_id}): {bcfg['atlas_png']}")
        elif atlas_p.stat().st_size > tiers["giant_boss"]["max_bytes_per_boss_atlas"]:
            errors.append(
                f"{bcfg['atlas_png']} 超出上限: {atlas_p.stat().st_size} B > "
                f"{tiers['giant_boss']['max_bytes_per_boss_atlas']} B"
            )
    # 2b. Check room tileset PNGs against per-theme tile budget
    tiles_dir = repo_root / "assets/sprites/tiles"
    if tiles_dir.exists():
        for tp in sorted(tiles_dir.glob("*.png")):
            if tp.stat().st_size > tiers["tile"]["max_bytes_per_theme"]:
                errors.append(
                    f"{tp.relative_to(repo_root).as_posix()} 超出单主题砖块上限: "
                    f"{tp.stat().st_size} B > {tiers['tile']['max_bytes_per_theme']} B"
                )

    # Godot exports all resources. Count by physical path, independent of manifest keys.
    shipped_pngs = []
    total_bytes = 0
    offline = {"addons", "tests", "reports", "docs", "android", "build", "art_work", "third_party"}
    for entry in sorted(repo_root.iterdir()):
        if entry.name.startswith(".") or entry.name in offline:
            continue
        for png in sorted(entry.rglob("*")) if entry.is_dir() else [entry]:
            if png.suffix.lower() != ".png" or not png.is_file():
                continue
            rel = png.relative_to(repo_root).as_posix()
            size = png.stat().st_size
            shipped_pngs.append({"path": rel, "bytes": size})
            total_bytes += size

    if total_bytes > total_limit:
        errors.append(f"全部精灵图集总大小超标: {total_bytes} B > {total_limit} B")

    summary = {
        "total_bytes": total_bytes,
        "total_limit_bytes": total_limit,
        "remaining_bytes": total_limit - total_bytes,
        "usage_percent": round(total_bytes * 100.0 / max(1, total_limit), 2),
        "files": shipped_pngs,
    }
    return len(errors) == 0, errors, summary


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify sprite PNGs against data/art_spec.json APK budget.")
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()
    ok, errors, summary = evaluate_art_budget(args.repo_root)
    print(
        f"Art Budget Gate: {'PASS' if ok else 'FAIL'} | "
        f"{summary.get('total_bytes', 0)} / {summary.get('total_limit_bytes', 0)} B "
        f"({summary.get('usage_percent', 0)}%), remaining {summary.get('remaining_bytes', 0)} B"
    )
    for err in errors:
        print(f"  ERROR: {err}", file=sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
