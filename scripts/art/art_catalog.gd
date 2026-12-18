class_name ArtCatalog
extends RefCounted

const CHARACTERS := ["hermo", "lina", "gnosis", "lumi"]
const FLOORS := ["l1", "l2a", "l2b", "l3"]
const THEMES := ["l1_ancient", "l2a_baroque", "l2b_lab", "l2b_boss_industrial", "l3_ancient_city"]


const TILESET_META_PATH := "assets/sprites/tiles/room_tileset_32_meta.json"


static func _fail(path: Variant, id: String, field: String) -> Dictionary:
	return {"ok": false, "catalog": {}, "error": "%s [%s] 美术目录无效：%s" % [path, id, field]}


static func _read_table(table_path: Variant, overrides: Dictionary) -> Dictionary:
	if not table_path is String:
		return {}
	if overrides.has(table_path):
		var value: Variant = overrides[table_path]
		return value if value is Dictionary else {}
	return ArtMetadata.read(table_path)


static func validate_entry(row: Variant, kind: String) -> String:
	if not row is Dictionary:
		return kind
	var path: Variant = row.get("meta_json")
	var meta := ArtMetadata.read(path)
	var label := "meta_json [%s] " % path
	if meta.is_empty():
		return label + "缺失或格式错误"
	if kind == "boss_prototypes":
		var error := ArtMetadata.validate_rig(meta)
		if not error.is_empty():
			return label + error
		if meta.atlas_path != row.get("atlas_png"):
			return label + "atlas_path 与 atlas_png 不符"
		return ""
	var error := ArtMetadata.validate_sprite(meta, kind == "player")
	if not error.is_empty():
		return label + error
	if kind == "player":
		if meta.body_sheet.path != row.get("body_sheet_png") or meta.weapon_sheet.path != row.get("weapon_sheet_png"):
			return label + "body_sheet.path / weapon_sheet.path"
	else:
		if not row.get("pngs") is Array or meta.body_sheet.path not in row.pngs:
			return label + "body_sheet.path 未登记"
		for png: Variant in row.pngs:
			if not ArtMetadata.runtime_path(png, "png"):
				return label + "pngs [%s]" % png
	return ""


## 固定顺序合并，失败时点名分表、身份和字段。运行时不读取离线锚图。
static func diagnose_catalog(path: String = "data/art_spec.json", overrides: Dictionary = {}) -> Dictionary:
	var index := _read_table(path, overrides)
	if not index.get("playable_characters") is Dictionary or index.playable_characters.size() != CHARACTERS.size():
		return _fail(path, "index", "playable_characters")
	if not index.get("floors") is Dictionary or index.floors.size() != FLOORS.size():
		return _fail(path, "index", "floors")
	var themes_path: Variant = index.get("room_themes")
	if not ArtMetadata.runtime_path(themes_path, "json"):
		return _fail(path, "index", "room_themes")
	var characters := {}
	for id: String in CHARACTERS:
		if not index.playable_characters.has(id):
			return _fail(path, id, "playable_characters." + id)
		var table: Variant = index.playable_characters.get(id)
		var row := _read_table(table, overrides)
		if row.get("id") != id:
			return _fail(table if table is String else path, id, "id")
		if row.has("prototype_fallback"):
			if not characters.has(row.prototype_fallback):
				return _fail(table, id, "prototype_fallback")
			characters[id] = characters[row.prototype_fallback]
			continue
		if not row.get("outfits") is Dictionary or not row.outfits.has("default"):
			return _fail(table, id, "outfits.default")
		for outfit: String in row.outfits:
			var error := validate_entry(row.outfits[outfit], "player")
			if not error.is_empty():
				return _fail(table, id + "." + outfit, error)
		characters[id] = row.outfits
	var themes := _read_table(themes_path, overrides)
	if themes.is_empty():
		return _fail(themes_path, "themes", "room_themes")
	var tiles := _read_table(TILESET_META_PATH, overrides)
	if not tiles.get("themes") is Dictionary:
		return _fail(TILESET_META_PATH, "tiles", "themes")
	for id: String in THEMES:
		if not themes.get(id) is Dictionary:
			return _fail(themes_path, id, "themes")
		var source: Variant = themes[id].get("prototype_theme")
		if source not in ["default", "fantasy_beast", "robot"]:
			return _fail(themes_path, id, "prototype_theme")
		var tile: Variant = tiles.themes.get(source)
		var tile_png: Variant = tile.get("path") if tile is Dictionary else null
		if not tile is Dictionary or not ArtMetadata.runtime_path(tile_png, "png"):
			return _fail(TILESET_META_PATH, id, "themes.%s.path [%s]" % [source, tile_png])
	var parts := {}
	var enemies := {}
	var bosses := {}
	for floor_id: String in FLOORS:
		if not index.floors.has(floor_id):
			return _fail(path, floor_id, "floors." + floor_id)
		var table: Variant = index.floors.get(floor_id)
		if parts.has(table):
			return _fail(table, floor_id, "floors 重复引用")
		parts[table] = true
		var part := _read_table(table, overrides)
		if part.is_empty():
			return _fail(table if table is String else path, floor_id, "floor_table")
		for key in ["enemy_sprites", "boss_prototypes"]:
			if not part.get(key) is Dictionary:
				return _fail(table, floor_id, key)
			for id: String in part[key]:
				if enemies.has(id) or bosses.has(id):
					return _fail(table, id, "重复登记")
				var error := validate_entry(part[key][id], key)
				if not error.is_empty():
					return _fail(table, id, error)
				if key == "enemy_sprites":
					enemies[id] = part[key][id]
				else:
					bosses[id] = part[key][id]
	return {
		"ok": true,
		"catalog": {"characters": characters, "themes": themes, "enemies": enemies, "bosses": bosses},
		"error": "",
	}


static func read_catalog(path: String = "data/art_spec.json") -> Dictionary:
	var result := diagnose_catalog(path)
	if not result.ok:
		push_warning(result.error)
		return {}
	return result.catalog


static func appearance(character: String, outfit_id: String) -> Dictionary:
	var outfits: Dictionary = read_catalog().get("characters", {}).get(character, {})
	if outfits.is_empty():
		return {}
	var resolved := outfit_id if outfits.has(outfit_id) else "default"
	return {"outfit_id": resolved, "meta_path": "res://" + str(outfits[resolved].meta_json)}
