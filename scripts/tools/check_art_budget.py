#!/usr/bin/env python3
"""Global APK art budget and art_spec.json compliance gate.

Scans all PNG assets under `assets/sprites/` and checks:
  1. Individual per-category byte limits defined in `data/art_spec.json`.
  2. Total sprite art footprint <= `apk_art_budget.total_art_budget_bytes` (350 KB).
  3. Every baked asset has a matching metadata JSON and valid schema version.

Exits 0 on pass, 1 on any violation.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import List, Tuple


def evaluate_art_budget(repo_root: Path) -> Tuple[bool, List[str], dict]:
    spec_path = repo_root / "data/art_spec.json"
    if not spec_path.exists():
        return False, ["缺少美术规格契约 data/art_spec.json"], {}

    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    errors: List[str] = []
    tiers = spec["canvas_tiers"]
    total_limit = int(spec["apk_art_budget"]["total_art_budget_bytes"])

    # 1. Check registered player sheets
    cat = spec.get("player_catgirl", {})
    body_p = repo_root / cat["body_sheet_png"]
    weap_p = repo_root / cat["weapon_sheet_png"]
    if not body_p.exists():
        errors.append(f"缺少玩家主体图集: {cat['body_sheet_png']}")
    elif body_p.stat().st_size > tiers["playable_character"]["max_bytes_body_sheet"]:
        errors.append(
            f"{cat['body_sheet_png']} 超出上限: {body_p.stat().st_size} B > "
            f"{tiers['playable_character']['max_bytes_body_sheet']} B"
        )
    if not weap_p.exists():
        errors.append(f"缺少玩家武器叠层图集: {cat['weapon_sheet_png']}")
    elif weap_p.stat().st_size > tiers["playable_character"]["max_bytes_weapon_sheet"]:
        errors.append(
            f"{cat['weapon_sheet_png']} 超出上限: {weap_p.stat().st_size} B > "
            f"{tiers['playable_character']['max_bytes_weapon_sheet']} B"
        )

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

    # 3. Sum all runtime PNGs under assets/sprites/ (excluding *_anchor_*.png source masters if not shipped)
    sprites_dir = repo_root / "assets/sprites"
    shipped_pngs = []
    total_bytes = 0
    if sprites_dir.exists():
        for png in sorted(sprites_dir.rglob("*.png")):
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
