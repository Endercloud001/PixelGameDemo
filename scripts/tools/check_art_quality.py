#!/usr/bin/env python3
"""离线像素门禁。默认扫描登记资产，--input 接受 PNG、目录或 glob。"""

from __future__ import annotations

import argparse
import glob
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from art_catalog import THEME_TEXTURE_FIELDS, load_catalog

ROOT = Path(__file__).resolve().parents[2]
ASF = ROOT / "third_party/agent-sprite-forge/skills"
PIXEL = ASF / "codeart2d/scripts/pixel_qa.py"
SHEET = ASF / "generate2dsprite/scripts/sheet_qc.py"
Grid = tuple[int, int] | None


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8-sig"))


def registered_assets(root: Path) -> dict[Path, Grid]:
    spec = load_catalog(root)
    assets = {}
    for row in spec["playable_characters"].values():
        # anchor_png 只供离线风格比对，不作运行时图集。
        if "anchor_png" in row:
            assets[root / row["anchor_png"]] = None
        for player in row.get("outfits", {}).values():
            meta = read_json(root / player["meta_json"])
            for key in ("body_sheet", "weapon_sheet"):
                sheet = meta[key]
                assets[root / sheet["path"]] = (sheet["rows"], sheet["columns"])
    for enemy in spec["enemy_sprites"].values():
        for path in enemy["pngs"]:
            assets[root / path] = None
    # Boss 部件是不同大小的矩形，地砖允许无缝拼接，均不套用独立帧留白规则。
    for boss in spec["boss_prototypes"].values():
        if read_json(root / boss["meta_json"])["atlas_path"] != boss["atlas_png"]:
            raise ValueError(f"{boss['atlas_png']}: inconsistent atlas_path")
        assets[root / boss["atlas_png"]] = None
    for meta_path in sorted((root / "assets/sprites/tiles").glob("*_meta.json")):
        for theme in read_json(meta_path)["themes"].values():
            assets[root / theme["path"]] = None
    for theme in spec["room_themes"].values():
        for field in THEME_TEXTURE_FIELDS:
            if field in theme:
                assets[root / theme[field]] = None
    return assets


def expand_input(pattern: str) -> list[Path]:
    path = Path(pattern)
    candidates = path.glob("*.png") if path.is_dir() else (
        [path] if path.is_file() else map(Path, glob.glob(pattern, recursive=True))
    )
    paths = [p.resolve() for p in candidates if p.is_file() and p.suffix.lower() == ".png"]
    if not paths:
        raise ValueError(f"no PNG matched {pattern}")
    return sorted(set(paths), key=lambda p: [
        int(s) if s.isdigit() else s for s in re.split(r"(\d+)", str(p).lower())
    ])


def invoke(script: Path, args: list, report: Path) -> dict:
    # ASF 的 4 表示检查失败但已发布证据。不能传递 --strict，否则会丢失实测值。
    proc = subprocess.run([sys.executable, "-B", str(script), *map(str, args)],
                          capture_output=True, encoding="utf-8", errors="replace")
    if proc.returncode not in (0, 4):
        raise RuntimeError(f"{script.name} exit={proc.returncode} {proc.stderr.strip()}")
    doc = read_json(report)
    if not doc["checks"] or (proc.returncode == 4 and not any(
            c["status"] == "fail" for c in doc["checks"])):
        raise ValueError(f"{script.name}: inconsistent QA report")
    return doc


def classify(doc: dict, source: str, asset: str) -> list[dict]:
    checks = []
    if source == "frames" and doc["half_cycle"]:
        iou = doc["half_cycle"]["half_cycle_iou_median"]
        doc["checks"].append(dict(id="half_cycle_iou_median", value=iou, threshold=0.95,
                                  status="warn" if iou >= 0.95 else "pass"))
    for check in doc["checks"]:
        status = check["status"]
        if status in ("pass", "skipped"):
            level = status.upper()
        elif source == "frames" and check["id"] in (
                "torso_drift", "identity_residual", "identity_head_ratio"):
            level = "ADVISORY"
        elif status == "fail" and source != "frames":
            level = "HARD FAIL"
        else:
            level = "WARN"
        checks.append(dict(check, asset=asset, source=source, level=level))
        if level not in ("PASS", "SKIPPED"):
            print(f"[{level}] {asset} {source} {check['id']} "
                  f"value={json.dumps(check['value'])} threshold={json.dumps(check['threshold'])} "
                  f"asf_status={status}")
    return checks


def scan(args: argparse.Namespace, work: Path) -> list[dict]:
    assets = (dict.fromkeys(expand_input(args.input), (args.rows, args.cols) if args.rows else None)
              if args.input else registered_assets(ROOT))
    checks = []

    def sheet_qc(kind: str, label: str, inputs: list, target: Path) -> None:
        command = [kind, *inputs, "--output-dir", target]
        doc = invoke(SHEET, command, target / "sheet-qc.json")
        checks.extend(classify(doc, kind, label))

    for index, (path, grid) in enumerate(assets.items()):
        label = str(path) if args.input else path.relative_to(ROOT).as_posix()
        report = work / f"{index}-pixel.json"
        command = ["--input", path, "--report", report]
        if args.palette:
            command.extend(["--palette", args.palette])
        if args.review_dir:
            command.extend(["--review", work / f"{index}-pixel.png", "--scales", "1"])
        checks.extend(classify(invoke(PIXEL, command, report), "pixel", label))
        if grid:
            geometry = ["--rows", grid[0], "--cols", grid[1]]
            sheet_qc("spill", label, ["--input", path, *geometry], work / f"{index}-spill")
            if args.cycle:
                sheet_qc("frames", label, ["--sheet", path, *geometry, "--cycle", args.cycle],
                         work / f"{index}-frames")
    if args.cycle and not args.rows:
        sheet_qc("frames", args.input, ["--frames", *assets, "--cycle", args.cycle], work / "frames")
    return checks


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input")
    parser.add_argument("--palette", type=Path)
    parser.add_argument("--rows", type=int)
    parser.add_argument("--cols", type=int)
    parser.add_argument("--cycle", choices=("walk", "run", "none"))
    parser.add_argument("--report", type=Path)
    parser.add_argument("--review-dir", type=Path)
    parser.add_argument("--strict", action="store_true")
    args = parser.parse_args()
    if args.rows is not None or args.cols is not None:
        if not args.rows or not args.cols or min(args.rows, args.cols) < 1:
            parser.error("--rows and --cols must both be positive")
    if not args.input and (args.rows or args.cycle):
        parser.error("--rows/--cols and --cycle require --input")
    try:
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            if args.review_dir:
                args.review_dir.mkdir(parents=True, exist_ok=True)
                work = Path(tempfile.mkdtemp(prefix="qa-", dir=args.review_dir))
                print(f"review={work}")
            checks = scan(args, work)
        warnings = sum(c["level"] == "WARN" for c in checks)
        failures = sum(c["level"] == "HARD FAIL" for c in checks)
        failed = bool(failures or (args.strict and warnings))
        status = "FAIL" if failed else "WARN" if warnings else "PASS"
        print(f"art_quality={status} hard_fail={failures} warnings={warnings} strict={args.strict}")
        if args.report:
            args.report.parent.mkdir(parents=True, exist_ok=True)
            with args.report.open("x", encoding="utf-8") as out:
                json.dump(dict(status=status, strict=args.strict, checks=checks), out,
                          ensure_ascii=False, indent=2)
        return int(failed)
    except (OSError, RuntimeError, ValueError, KeyError, TypeError) as exc:
        print(f"art_quality error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
