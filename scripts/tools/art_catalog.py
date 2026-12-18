"""与 ArtCatalog 共用索引与固定加载顺序。anchor_png 只供离线比对。"""
import json
import os
import re
from pathlib import Path

from PIL import Image


REQUIRED_FORMAL_THEMES = ("l1_ancient",)
THEME_TEXTURE_FIELDS = ("tileset_path", "far_parallax_path", "near_parallax_path")


def read(path: Path) -> dict:
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"{path}: 重复键 {key}")
            result[key] = value
        return result
    return json.loads(path.read_text(encoding="utf-8-sig"), object_pairs_hook=unique)


# 两端均为 all_resources。只跳过预设明确排除的根目录及 Godot 忽略的子树。
EXCLUDED = {"addons", "tests", "reports", "docs", "android", "build"}


def runtime_files(root: Path):
    for folder, dirs, files in os.walk(root):
        base = Path(folder)
        dirs[:] = sorted(d for d in dirs if not d.startswith(".")
                         and not (base == root and d in EXCLUDED)
                         and not (base / d / ".gdignore").is_file())
        for name in sorted(files):
            if not name.startswith("."):
                yield base / name


def runtime_path(root: Path, value: str) -> Path:
    # 清单使用相对路径，场景和实例配置也可带 res://。不允许别名穿越导出边界。
    if not isinstance(value, str):
        raise ValueError(f"无效路径 {value}")
    rel = value.removeprefix("res://")
    parts = rel.split("/")
    if (not rel or "\\" in rel or ":" in rel or any(not x or x.startswith(".") for x in parts)
            or parts[0].lower() in EXCLUDED or "catgirl_anchor_96" in rel.lower()):
        raise ValueError(f"非规范或离线资源路径 {value}")
    target = root / rel
    if not target.resolve().is_relative_to(root.resolve()) or any(
            (root.joinpath(*parts[:i]) / ".gdignore").is_file() for i in range(1, len(parts))):
        raise ValueError(f"资源位于忽略目录 {value}")
    return target


def table_path(root: Path, value: str, extension: str, field: str = "") -> Path:
    """分表与元数据字段只允许规范项目相对路径并匹配扩展名（区分大小写），禁止 res:// 前缀。"""
    prefix = f"{field} " if field else ""
    if not isinstance(value, str) or value.startswith("res://"):
        raise ValueError(f"{prefix}分表字段必须使用规范相对路径（禁止 res://）: {value}")
    try:
        target = runtime_path(root, value)
    except ValueError as exc:
        raise ValueError(f"{prefix}{exc}") from exc
    if Path(value).suffix != f".{extension}":
        raise ValueError(f"{prefix}路径后缀必须为 .{extension}: {value}")
    return target


def offline_anchor_path(root: Path, value: str) -> Path:
    """anchor_png 只允许规范的 docs/images/anchors/ 离线 PNG 路径。"""
    if not isinstance(value, str) or value.startswith("res://") or "\\" in value or ":" in value:
        raise ValueError(f"anchor_png 必须为规范离线路径: {value}")
    parts = value.split("/")
    if len(parts) < 4 or parts[:3] != ["docs", "images", "anchors"] or any(not x or x.startswith(".") for x in parts) or Path(value).suffix.lower() != ".png":
        raise ValueError(f"anchor_png 必须位于 docs/images/anchors/: {value}")
    target = (root / value).resolve()
    if not target.is_relative_to((root / "docs/images/anchors").resolve()) or not target.is_file():
        raise ValueError(f"anchor_png 必须是离线锚图: {value}")
    return target


def reject_anchor_dependencies(root: Path, character_files: dict[str, str] | set[str]) -> None:
    # 仅豁免角色分表顶层的离线声明，扫描根场景和未知字段。
    for source in runtime_files(root):
        if source.suffix.lower() not in {".gd", ".tscn", ".tres", ".json", ".import", ".gdshader"}:
            continue
        text = source.read_text(encoding="utf-8-sig")
        rel_source = source.relative_to(root).as_posix()
        if rel_source in character_files:
            char_id = character_files[rel_source] if isinstance(character_files, dict) else source.stem
            row = _read_dict(source, char_id, "character")
            row.pop("anchor_png", None)
            text = json.dumps(row)
        for value in re.findall(r"""["']([^"'\n]+?\.(?:png|jpe?g|webp|ctex|png\.import))["']""", text, re.I):
            if value.startswith("res://.godot/imported/") and "anchor" not in value.lower():
                continue
            try:
                runtime_path(root, value)
            except ValueError as exc:
                raise ValueError(f"{source}: {exc}") from exc
        if "docs/images/anchors/" in text.lower() or "catgirl_anchor_96.png" in text.lower():
            raise ValueError(f"{source}: 运行时禁止依赖离线锚图")


def numbers(value, length):
    return isinstance(value, list) and len(value) == length and all(type(n) is int for n in value)


def inside(rect, size):
    return (numbers(rect, 4) and min(rect[:2]) >= 0 and min(rect[2:]) > 0
            and rect[0] + rect[2] <= size[0] and rect[1] + rect[3] <= size[1])


def _read_dict(path: Path, identity: str, field: str) -> dict:
    try:
        data = read(path)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        raise ValueError(f"{path}: [{identity}] {field} 读取失败: {exc}") from exc
    if not isinstance(data, dict):
        raise ValueError(f"{path}: [{identity}] {field} 必须为对象")
    return data


def _require_dict_field(container: dict, path: Path | str, identity: str, field: str) -> dict:
    value = container.get(field)
    if not isinstance(value, dict):
        raise ValueError(f"{path}: [{identity}] 缺少或无效字段 {field}")
    return value


def validate_sprite(meta, player):
    if not numbers(meta.get("pivot_in_cell"), 2) or not numbers(meta.get("cell_size"), 2):
        raise ValueError("pivot_in_cell / cell_size")
    body = meta.get("body_sheet")
    if not isinstance(body, dict):
        raise ValueError("body_sheet")
    grid = [body.get("columns"), body.get("rows")]
    if not numbers(grid, 2) or min(grid) <= 0 or min(meta["cell_size"]) <= 0:
        raise ValueError("body_sheet.columns / rows / cell_size")
    size = [grid[i] * meta["cell_size"][i] for i in range(2)]
    raw_frames = meta.get("frames")
    if not isinstance(raw_frames, list) or not raw_frames:
        raise ValueError("frames")
    frames = set()
    for frame in raw_frames:
        if not isinstance(frame, dict):
            raise ValueError("frames.index / rect")
        index = frame.get("index")
        if (type(index) is not int or index < 0 or index in frames
                or not inside(frame.get("rect"), size)):
            raise ValueError("frames.index / rect")
        frames.add(index)
    actions = meta.get("actions")
    required = {"idle", "run", "stop", "attack", "jump", "land", "hurt", "knockback"} if player else {"idle"}
    if not isinstance(actions, dict) or not required.issubset(actions):
        raise ValueError("actions 缺少必备动作")
    for name, action in actions.items():
        if not isinstance(action, dict) or not isinstance(action.get("loop"), bool) or not action.get("cues"):
            raise ValueError(f"actions.{name}.cues")
        for cue in action["cues"]:
            if not numbers(cue, 2) or cue[0] not in frames or cue[1] <= 0:
                raise ValueError(f"actions.{name}.cues 帧引用无效")
    if player:
        weapon = meta.get("weapon_sheet")
        if not isinstance(weapon, dict) or not numbers([weapon.get("columns"), weapon.get("rows")], 2) or weapon["rows"] != 4 or weapon["columns"] <= max(frames):
            raise ValueError("weapon_sheet.columns / rows")
        rows = weapon.get("weapon_rows")
        if not isinstance(rows, dict) or set(rows) != {"longsword", "dual_blades", "bow", "staff"} or sorted(rows.values()) != list(range(4)):
            raise ValueError("weapon_sheet.weapon_rows")


def validate_rig(meta):
    parts = meta.get("parts")
    poses = meta.get("poses")
    if not isinstance(parts, dict) or not parts:
        raise ValueError("parts")
    if not isinstance(poses, dict) or not poses.get("idle"):
        raise ValueError("poses.idle")
    if not numbers(meta.get("atlas_size"), 2):
        raise ValueError("atlas_size")
    for name, rect in parts.items():
        if not inside(rect, meta["atlas_size"]):
            raise ValueError(f"parts.{name}")
    for name, pose in poses.items():
        if not isinstance(pose, list) or not pose:
            raise ValueError(f"poses.{name}")
        for item in pose:
            if (not isinstance(item, dict) or item.get("part") not in parts
                    or not numbers(item.get("offset"), 2)):
                raise ValueError(f"poses.{name}.part / offset")
    boxes = meta.get("hitboxes")
    if not isinstance(boxes, dict) or not {"contact_box", "attack_claw_box"}.issubset(boxes) or not any(k.startswith("hurtbox") for k in boxes):
        raise ValueError("hitboxes")
    for name, rect in boxes.items():
        if not numbers(rect, 4) or min(rect[2:]) <= 0:
            raise ValueError(f"hitboxes.{name}")


def validate_entry(root, table, name, row, kind):
    if not isinstance(row, dict):
        raise ValueError(f"{table}: {name}.meta_json 条目必须为对象")
    path = row.get("meta_json", "")
    try:
        meta = _read_dict(table_path(root, path, "json"), name, "meta_json")
        if kind == "boss_prototypes":
            atlas_png = row.get("atlas_png")
            table_path(root, atlas_png, "png", "atlas_png")
            if meta.get("atlas_path") != atlas_png:
                raise ValueError(f"atlas_png / atlas_path 不符，Boss 图集不能放在未登记位置 {atlas_png}")
            validate_rig(meta)
            images = [meta["atlas_path"]]
        else:
            validate_sprite(meta, kind == "player")
            images = [meta["body_sheet"]["path"]]
            if kind == "player":
                body_png = row.get("body_sheet_png")
                weapon_png = row.get("weapon_sheet_png")
                table_path(root, body_png, "png", "body_sheet_png")
                table_path(root, weapon_png, "png", "weapon_sheet_png")
                images.append(meta["weapon_sheet"]["path"])
                if images != [body_png, weapon_png]:
                    raise ValueError("body_sheet_png / weapon_sheet_png 与元数据不符")
            elif not isinstance(row.get("pngs"), list) or images[0] not in row.get("pngs"):
                raise ValueError("body_sheet.path 未登记")
        for image in images:
            if not table_path(root, image, "png").is_file():
                raise ValueError(f"图集路径无效 {image}")
    except (KeyError, TypeError, ValueError, OSError, AttributeError) as exc:
        raise ValueError(f"{table}: {name}.meta_json [{path}] {exc}") from exc


def _validate_theme_art(root: Path, table: str, name: str, theme: dict) -> None:
    if name not in REQUIRED_FORMAL_THEMES and not any(
        field in theme for field in (*THEME_TEXTURE_FIELDS, "background_rgb")
    ):
        return
    seen = set()
    for field in THEME_TEXTURE_FIELDS:
        value = theme.get(field)
        try:
            texture = table_path(root, value, "png", field).resolve()
            if texture in seen:
                raise ValueError(f"重复登记 [{value}]")
            with Image.open(texture, formats=["PNG"]) as image:
                image.verify()
        except (ValueError, OSError, SyntaxError) as exc:
            raise ValueError(f"{table}: [{name}] {field} 无效 [{value}] ({exc})") from exc
        seen.add(texture)
    rgb = theme.get("background_rgb")
    if not numbers(rgb, 3) or any(channel < 0 or channel > 255 for channel in rgb):
        raise ValueError(f"{table}: [{name}] background_rgb 无效 [{rgb}]")


def load_catalog(root: Path) -> dict:
    spec_path = root / "data/art_spec.json"
    spec = _read_dict(spec_path, "index", "root")
    char_tables = _require_dict_field(spec, spec_path, "index", "playable_characters")
    if set(char_tables) != {"hermo", "lina", "gnosis", "lumi"}:
        raise ValueError(f"{spec_path}: [index] playable_characters 必须登记四位角色")
    floor_tables = _require_dict_field(spec, spec_path, "index", "floors")
    if set(floor_tables) != {"l1", "l2a", "l2b", "l3"}:
        raise ValueError(f"{spec_path}: [index] floors 必须登记四层")
    room_themes_rel = spec.get("room_themes")
    try:
        themes_path = table_path(root, room_themes_rel, "json")
    except ValueError as exc:
        raise ValueError(f"{spec_path}: [index] room_themes {exc}") from exc
    char_paths = {}
    for name in ("hermo", "lina", "gnosis", "lumi"):
        char_rel = char_tables[name]
        try:
            char_paths[name] = table_path(root, char_rel, "json")
        except ValueError as exc:
            raise ValueError(f"{spec_path}: [{name}] playable_characters.{name} {exc}") from exc
    floor_paths = {}
    for floor in ("l1", "l2a", "l2b", "l3"):
        floor_rel = floor_tables[floor]
        try:
            floor_paths[floor] = table_path(root, floor_rel, "json").resolve()
        except ValueError as exc:
            raise ValueError(f"{spec_path}: [{floor}] floors.{floor} {exc}") from exc
    reject_anchor_dependencies(root, {v: k for k, v in char_tables.items() if isinstance(v, str)})
    characters = {}
    for name in ("hermo", "lina", "gnosis", "lumi"):
        char_rel = char_tables[name]
        row = _read_dict(char_paths[name], name, "character")
        if row.get("id") != name:
            raise ValueError(f"{char_rel}: [{name}] 字段 id 不符")
        if "anchor_png" in row:
            try:
                offline_anchor_path(root, row["anchor_png"])
            except ValueError as exc:
                raise ValueError(f"{char_rel}: [{name}] anchor_png 无效 ({exc})") from exc
        if "prototype_fallback" in row:
            fallback = row["prototype_fallback"]
            if not isinstance(fallback, str) or fallback not in characters:
                raise ValueError(f"{char_rel}: [{name}] prototype_fallback 引用无效")
        else:
            outfits = _require_dict_field(row, char_rel, name, "outfits")
            if "default" not in outfits:
                raise ValueError(f"{char_rel}: [{name}] outfits 缺少 default")
            for outfit_id, outfit in outfits.items():
                validate_entry(root, char_rel, f"{name}.{outfit_id}", outfit, "player")
        characters[name] = row
    spec["playable_characters"] = characters
    themes = _read_dict(themes_path, "themes", "room_themes")
    tile_path = root / "assets/sprites/tiles/room_tileset_32_meta.json"
    tile_doc = _read_dict(tile_path, "tiles", "themes")
    tiles = _require_dict_field(tile_doc, tile_path, "tiles", "themes")
    for name in ("l1_ancient", "l2a_baroque", "l2b_lab", "l2b_boss_industrial", "l3_ancient_city"):
        theme = themes.get(name)
        source = theme.get("prototype_theme") if isinstance(theme, dict) else None
        if source not in ("default", "fantasy_beast", "robot"):
            raise ValueError(f"{room_themes_rel}: [{name}] prototype_theme 无效")
        tile = tiles.get(source)
        image = tile.get("path") if isinstance(tile, dict) else None
        try:
            tile_file = table_path(root, image, "png") if isinstance(image, str) else None
        except ValueError as exc:
            raise ValueError(f"{tile_path}: [{name}] themes.{source}.path 无效 ({exc})") from exc
        if not isinstance(image, str) or tile_file is None or not tile_file.is_file():
            raise ValueError(f"{tile_path}: [{name}] themes.{source}.path 无效 {image}")
        _validate_theme_art(root, room_themes_rel, name, theme)
    spec["room_themes"] = themes
    parts = set()
    seen = set()
    errors = []
    for floor in ("l1", "l2a", "l2b", "l3"):
        floor_rel = floor_tables[floor]
        path = floor_paths[floor]
        if path in parts:
            raise ValueError(f"{floor_rel}: [{floor}] floors 重复引用分表 {path}")
        parts.add(path)
        part = _read_dict(path, floor, "floor")
        for key in ("enemy_sprites", "boss_prototypes"):
            section = _require_dict_field(part, path, floor, key)
            for name, row in section.items():
                if name in seen:
                    raise ValueError(f"{path}: [{name}] 重复登记，检查是否已登记为 Boss: {row.get('atlas_png', '') if isinstance(row, dict) else ''}")
                seen.add(name)
                if not isinstance(row, dict):
                    raise ValueError(f"{path}: [{name}] {key} 条目必须是对象")
                if key == "enemy_sprites":
                    images = row.get("pngs")
                    if not isinstance(images, list) or not images:
                        errors.append(f"{path}: {name}.pngs 至少须登记一张 PNG")
                        continue
                    seen_images: set[str] = set()
                    for image in images:
                        if not isinstance(image, str):
                            errors.append(f"{path}: [{name}] pngs 元素必须是字符串: {image!r}")
                            continue
                        try:
                            img_path = table_path(root, image, "png", "pngs")
                        except ValueError as exc:
                            errors.append(f"{path}: [{name}] {exc}")
                            continue
                        if image in seen_images:
                            errors.append(f"{path}: [{name}] pngs 重复登记 PNG: {image}")
                            continue
                        seen_images.add(image)
                        if not img_path.is_file():
                            errors.append(f"{path}: 缺少敌人 PNG ({name}): {image}")
                try:
                    validate_entry(root, path, name, row, key)
                except ValueError as exc:
                    errors.append(str(exc))
            spec.setdefault(key, {}).update(section)
    if errors:
        raise ValueError("\n".join(errors))
    return spec
