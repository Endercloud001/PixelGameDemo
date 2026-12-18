"""与 ArtCatalog 共用索引与固定加载顺序。anchor_png 只供离线比对。"""
import json
from pathlib import Path


def read(path: Path) -> dict:
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"{path}: 重复键 {key}")
            result[key] = value
        return result
    return json.loads(path.read_text(encoding="utf-8-sig"), object_pairs_hook=unique)


def reject_anchor_dependencies(root: Path, character_files: set[str]) -> None:
    # 只豁免角色分表顶层的离线声明。运行时脚本、场景和嵌套元数据不能引用锚图。
    for directory in ("scripts", "scenes", "assets", "data", "prototypes"):
        for source in (root / directory).rglob("*"):
            if source.suffix.lower() not in {".gd", ".tscn", ".tres", ".json", ".import"}:
                continue
            text = source.read_text(encoding="utf-8-sig")
            if source.relative_to(root).as_posix() in character_files:
                row = read(source)
                row.pop("anchor_png", None)
                text = json.dumps(row)
            if "docs/images/anchors/" in text or "catgirl_anchor_96.png" in text:
                raise ValueError(f"{source}: 运行时禁止依赖离线锚图")


def load_catalog(root: Path) -> dict:
    spec = read(root / "data/art_spec.json")
    if set(spec["playable_characters"]) != {"hermo", "lina", "gnosis", "lumi"}:
        raise ValueError("playable_characters 必须登记四位角色")
    if set(spec["floors"]) != {"l1", "l2a", "l2b", "l3"}:
        raise ValueError("floors 必须登记四层")
    reject_anchor_dependencies(root, set(spec["playable_characters"].values()))
    characters = {}
    for name in ("hermo", "lina", "gnosis", "lumi"):
        row = read(root / spec["playable_characters"][name])
        if row["id"] != name:
            raise ValueError(f"角色 ID 不符: {name}")
        if "prototype_fallback" in row:
            if row["prototype_fallback"] not in characters:
                raise ValueError(f"角色回退引用无效: {name}")
        else:
            if "default" not in row["outfits"]:
                raise ValueError(f"{name}: 缺少 default")
            for outfit in row["outfits"].values():
                meta = read(root / outfit["meta_json"])
                for key in ("body_sheet", "weapon_sheet"):
                    if meta[key]["path"] != outfit[key + "_png"]:
                        raise ValueError(f"{name}: {key} 与元数据不符")
        if "anchor_png" in row:
            anchor = (root / row["anchor_png"]).resolve()
            if not anchor.is_relative_to((root / "docs/images/anchors").resolve()) or not anchor.is_file():
                raise ValueError(f"{name}: anchor_png 必须是离线锚图")
        characters[name] = row
    spec["playable_characters"] = characters
    themes = read(root / spec["room_themes"])
    for name in ("l1_ancient", "l2a_baroque", "l2b_lab", "l2b_boss_industrial", "l3_ancient_city"):
        if themes[name]["prototype_theme"] not in ("default", "fantasy_beast", "robot"):
            raise ValueError(f"{name}: 未知主题引用")
    parts = set()
    seen = set()
    for floor in ("l1", "l2a", "l2b", "l3"):
        path = (root / spec["floors"][floor]).resolve()
        if path in parts:
            raise ValueError(f"{floor}: 重复引用分表 {path}")
        parts.add(path)
        part = read(path)
        for key in ("enemy_sprites", "boss_prototypes"):
            for name, row in part[key].items():
                if name in seen:
                    raise ValueError(f"{floor}: 重复登记 {name}，检查是否已登记为 Boss: {row.get('atlas_png', '')}")
                seen.add(name)
                if "meta_json" in row:
                    meta = read(root / row["meta_json"])
                    if key == "enemy_sprites" and meta["body_sheet"]["path"] not in row["pngs"]:
                        raise ValueError(f"{name}: 图集未登记")
            spec.setdefault(key, {}).update(part[key])
    return spec
