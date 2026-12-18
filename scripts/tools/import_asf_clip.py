"""Import ASF 3.0 pixel_motion packages as SpriteMetadataLoader sheets."""

from __future__ import annotations

import argparse
from contextlib import ExitStack
import hashlib
import io
import json
import math
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SPEC = ROOT / "data/art_spec.json"


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def palette_colors(path):
    entries = read_json(path)
    if isinstance(entries, dict):
        entries = entries.get("colors", entries.get("palette", entries))
    if isinstance(entries, dict):
        entries = entries.values()
    colors = set()
    for entry in entries:
        if isinstance(entry, dict):
            entry = entry["hex"]
        if isinstance(entry, str):
            entry = bytes.fromhex(entry.removeprefix("#"))
        if len(entry) != 3:
            raise ValueError("expected RGB palette entries")
        colors.add(tuple(bytes(entry)))
    return colors


def package_frames(package, manifest):
    # Both breath and finish export timeline order, including repeated sourceIndices.
    fallback = manifest.get("fallback", {})
    pages = fallback.get("pages") or manifest.get("pages")
    if not pages:
        for path in sorted((package / "frames").glob("*.png")):
            with Image.open(path) as image:
                yield image.convert("RGBA")
        return

    w, h = fallback["cellSize"]
    first = 0
    for page in sorted(pages, key=lambda p: p["firstFrame"]):
        count, cols = page["frameCount"], page["columns"]
        if page["firstFrame"] != first or min(w, h, cols, count) <= 0:
            raise ValueError("invalid or non-contiguous atlas pages")
        path = (package / page["file"]).resolve()
        if not path.is_relative_to(package):
            raise ValueError("atlas outside package")
        with Image.open(path) as image:
            if image.width < cols * w or image.height < math.ceil(count / cols) * h:
                raise ValueError(f"undersized atlas: {path}")
            rgba = image.convert("RGBA")
        for i in range(count):
            x, y = i % cols * w, i // cols * h
            yield rgba.crop((x, y, x + w, y + h))
        first += count


def align(frame, manifest, size, pivot, palette):
    ax, ay = manifest["sourceAnchor"]
    left, top, width, height = manifest.get("sourceRect", (0, 0, *frame.size))
    if (width, height) != tuple(manifest.get("contentSize", (width, height))):
        raise ValueError("expected a 1x pixel_motion package")
    x = pivot[0] - math.floor(ax - left + 0.5)
    y = pivot[1] - math.floor(ay - top + 0.5)
    alpha = frame.getchannel("A")
    if any(alpha.histogram()[1:255]):
        raise ValueError("non-binary alpha")
    bounds = alpha.getbbox()
    if bounds:
        l, t, r, b = bounds
        if x + l < 0 or y + t < 0 or x + r > size[0] or y + b > size[1]:
            raise ValueError("clipping visible pixels: check tier, pivot or action margins")
    if palette is not None:
        colors = frame.getcolors(frame.width * frame.height)
        off = sum(n for n, (r, g, b, a) in colors if a and (r, g, b) not in palette)
        if off:
            raise ValueError(f"off_palette_px={off}")
    cell = Image.new("RGBA", size)
    cell.paste(frame, (x, y), alpha)  # Normalize hidden RGB before hashing.
    return cell


def pack(cells, size):
    w, h = size
    cols = math.ceil(math.sqrt(len(cells)))
    rows = math.ceil(len(cells) / cols)
    sheet = Image.new("P", (cols * w, rows * h))
    indices = {(0, 0, 0, 0): 0}
    frames = []
    for i, cell in enumerate(cells):
        col, row = i % cols, i // cols
        x, y = col * w, row * h
        data = cell.get_flattened_data() if hasattr(cell, "get_flattened_data") else cell.getdata()
        pixels = [indices.setdefault(pixel, len(indices)) for pixel in data]
        if len(indices) > 256:
            raise ValueError("more than 255 visible colors plus transparency")
        sheet.paste(Image.frombytes("P", size, bytes(pixels)), (x, y))
        frames.append(dict(index=i, col=col, row=row, rect=[x, y, w, h]))
    # Let Pillow infer 1/2/4/8 bits from the unpadded PLTE.
    sheet.putpalette(bytes(channel for color in indices for channel in color[:3]))
    png = io.BytesIO()
    sheet.save(png, "PNG", optimize=True, transparency=0)
    body = dict(columns=cols, rows=rows, pose_count=len(cells), file_size_bytes=png.tell())
    return png.getvalue(), body, frames


def convert(args, size, pivot):
    palette = palette_colors(args.palette) if args.palette else None
    actions, hashes, cells = {}, {}, []
    for action in args.action:
        name, _, directory = action.partition("=")
        if not name or not directory or name in actions:
            raise ValueError(f"invalid or repeated action: {action}")
        package = Path(directory).resolve()
        if not (package / "animation.json").is_file():
            package /= "package"
        manifest = read_json(package / "animation.json")
        durations = manifest["durationsMs"]
        if not durations or len(durations) != manifest["frameCount"]:
            raise ValueError(f"{name}: invalid frameCount or durationsMs")
        loop = manifest.get("loop", manifest.get("loopPolicy"))
        if loop in ("cycle", "oneshot"):
            loop = loop == "cycle"
        if not isinstance(loop, bool):
            raise ValueError(f"{name}: missing loop policy")
        cues = []
        for frame, ms in zip(package_frames(package, manifest), durations, strict=True):
            cell = align(frame, manifest, size, pivot, palette)
            digest = hashlib.sha256(cell.tobytes()).digest()
            if digest not in hashes:
                hashes[digest] = len(cells)
                cells.append(cell)
            cues.append([hashes[digest], max(1, round(ms * 60 / 1000))])
        actions[name] = dict(loop=loop, cues=cues, events=manifest.get("events", []))
    png, body, frames = pack(cells, size)
    meta = dict(schema_version="1.1.0", character_id=args.entity_id, cell_size=size,
                pivot_in_cell=pivot, body_sheet=body, frames=frames, actions=actions)
    return png, meta


def atomic_write(path, data):
    tmp = tempfile.NamedTemporaryFile(dir=path.parent, delete=False)
    staged = Path(tmp.name)
    try:
        with tmp:
            tmp.write(data)
        staged.replace(path)
    finally:
        staged.unlink(missing_ok=True)


def json_bytes(value):
    return (json.dumps(value, ensure_ascii=False, indent=2) + "\n").encode()


def publish(args):
    spec_path = args.art_spec_path.resolve()
    root = spec_path.parent.parent if spec_path.parent.name == "data" else spec_path.parent
    spec = read_json(spec_path)
    tier = spec["canvas_tiers"][args.tier]
    size = list(map(int, args.cell_size.split("x")))
    if len(size) != 2 or min(size) <= 0 or size not in tier.get("cell_sizes", [tier.get("cell_size")]):
        raise ValueError(f"invalid cell size for {args.tier}")
    pivot = list(map(int, args.pivot.split(","))) if args.pivot else [size[0] // 2, size[1] - 10]
    if len(pivot) != 2 or any(p < 0 or p > s for p, s in zip(pivot, size)):
        raise ValueError("invalid pivot")
    out = args.out_dir.resolve()
    sheet = out / f"{args.entity_id}_sheet.png"
    meta_path = out / f"{args.entity_id}_meta.json"
    if sheet.is_relative_to(root):
        relative = sheet.relative_to(root).as_posix()
    elif args.skip_budget_check and not args.register_art_spec:
        relative = sheet.name  # Standalone preview, with out-dir as the resource root.
    else:
        raise ValueError("output must be inside the project")
    png, meta = convert(args, size, pivot)
    meta["body_sheet"]["path"] = relative
    files = {sheet: png, meta_path: json_bytes(meta)}
    if args.register_art_spec:
        if args.tier not in ("regular_enemy", "elite_enemy"):
            raise ValueError("enemy_sprites registration requires an enemy tier")
        part_path = root / spec["floors"][args.floor]
        part = read_json(part_path)
        entry = part["enemy_sprites"].setdefault(args.entity_id, {})
        paths = entry.get("pngs", []) if entry.get("tier") == args.tier else []
        entry.update(tier=args.tier, pngs=list(dict.fromkeys([*paths, relative])))
        entry["meta_json"] = meta_path.relative_to(root).as_posix()
        files[part_path] = json_bytes(part)

    # The budget gate inspects the actual PNG inventory. Undo every replacement on failure.
    with ExitStack() as rollback:
        missing = []
        parent = out
        while not parent.exists():
            missing.append(parent)
            parent = parent.parent
        for directory in reversed(missing):
            directory.mkdir()
            rollback.callback(directory.rmdir)
        for path, data in files.items():
            if path.exists():
                rollback.callback(atomic_write, path, path.read_bytes())
            else:
                rollback.callback(path.unlink, missing_ok=True)
            atomic_write(path, data)
        if not args.skip_budget_check:
            command = [sys.executable, "-B", "scripts/tools/check_art_budget.py"]
            if spec_path != SPEC:
                if spec_path != root / "data/art_spec.json":
                    raise ValueError("budget gate requires <project>/data/art_spec.json")
                command.extend(["--repo-root", str(root)])
            subprocess.run(command, cwd=ROOT, check=True)
        rollback.pop_all()
    print(f"{relative}: {len(png)} B, {len(meta['frames'])} unique frames")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--entity-id", required=True)
    parser.add_argument("--tier", required=True)
    parser.add_argument("--cell-size", required=True, metavar="WxH")
    parser.add_argument("--pivot", metavar="X,Y")
    parser.add_argument("--action", required=True, action="append", metavar="NAME=CLIP_DIR")
    parser.add_argument("--palette", type=Path)
    parser.add_argument("--floor", choices=("l1", "l2a", "l2b", "l3"), default="l1")
    parser.add_argument("--register-art-spec", action="store_true")
    parser.add_argument("--art-spec-path", type=Path, default=SPEC)
    parser.add_argument("--skip-budget-check", action="store_true")
    parser.add_argument("--out-dir", type=Path, required=True)
    args = parser.parse_args()
    if not re.fullmatch("[a-z0-9_]+", args.entity_id):
        parser.error("invalid entity id")
    try:
        publish(args)
    except (ValueError, TypeError, KeyError, OSError, OverflowError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
