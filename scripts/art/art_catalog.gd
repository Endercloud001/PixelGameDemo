class_name ArtCatalog
extends RefCounted

const CHARACTERS := ["hermo", "lina", "gnosis", "lumi"]
const FLOORS := ["l1", "l2a", "l2b", "l3"]
const THEMES := ["l1_ancient", "l2a_baroque", "l2b_lab", "l2b_boss_industrial", "l3_ancient_city"]
const REQUIRED_FORMAL_THEMES := ["l1_ancient"]
const THEME_TEXTURE_FIELDS := ["tileset_path", "far_parallax_path", "near_parallax_path"]


const TILESET_META_PATH := "assets/sprites/tiles/room_tileset_32_meta.json"


static func _fail(path: Variant, id: String, field: String) -> Dictionary:
	return {"ok": false, "catalog": {}, "error": "%s [%s] 美术目录无效：%s" % [path, id, field]}


static func _read_table_strict(table_path: Variant, overrides: Dictionary) -> Dictionary:
	if not table_path is String:
		return {"ok": false, "data": {}, "error": "路径必须是 String"}
	if overrides.has(table_path):
		var value: Variant = overrides[table_path]
		if value is String:
			return ArtMetadata.parse_json_strict(value)
		if value is Dictionary:
			return {"ok": true, "data": value, "error": ""}
		return {"ok": false, "data": {}, "error": "表内容必须为对象"}
	return ArtMetadata.read_strict(table_path)


static func validate_entry(row: Variant, kind: String) -> String:
	if not row is Dictionary:
		return kind
	var path: Variant = row.get("meta_json")
	var meta_res := ArtMetadata.read_strict(path)
	var label := "meta_json [%s] " % str(path)
	if not meta_res.ok:
		return label + (meta_res.error if not str(meta_res.error).is_empty() else "缺失或格式错误")
	var meta: Dictionary = meta_res.data
	if kind == "boss_prototypes":
		if not ArtMetadata.runtime_path(row.get("atlas_png"), "png"):
			return "atlas_png [%s]" % str(row.get("atlas_png"))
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
		if not ArtMetadata.runtime_path(row.get("body_sheet_png"), "png"):
			return "body_sheet_png [%s]" % str(row.get("body_sheet_png"))
		if not ArtMetadata.runtime_path(row.get("weapon_sheet_png"), "png"):
			return "weapon_sheet_png [%s]" % str(row.get("weapon_sheet_png"))
		if meta.body_sheet.path != row.get("body_sheet_png") or meta.weapon_sheet.path != row.get("weapon_sheet_png"):
			return label + "body_sheet.path / weapon_sheet.path"
	else:
		if not row.get("pngs") is Array or row.pngs.is_empty():
			return "pngs 至少须登记一张 PNG"
		var seen_pngs := {}
		for png: Variant in row.pngs:
			if not ArtMetadata.runtime_path(png, "png"):
				return "pngs [%s]" % str(png)
			if seen_pngs.has(png):
				return "pngs 重复登记 [%s]" % str(png)
			seen_pngs[png] = true
		if meta.body_sheet.path not in row.pngs:
			return label + "body_sheet.path 未登记"
	return ""


## 固定顺序合并，失败时点名分表、身份和字段。运行时不读取离线锚图。
static func diagnose_catalog(path: String = "data/art_spec.json", overrides: Dictionary = {}) -> Dictionary:
	var index_res := _read_table_strict(path, overrides)
	if not index_res.ok:
		return _fail(path, "index", index_res.error)
	var index: Dictionary = index_res.data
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
		if not ArtMetadata.runtime_path(table, "json"):
			return _fail(path, id, "playable_characters." + id)
		var row_res := _read_table_strict(table, overrides)
		if not row_res.ok:
			return _fail(table, id, "character (%s)" % row_res.error)
		var row: Dictionary = row_res.data
		if row.is_empty():
			return _fail(table, id, "character")
		if row.get("id") != id:
			return _fail(table, id, "id")
		if row.has("anchor_png") and not ArtMetadata.offline_anchor_path(row.get("anchor_png")):
			return _fail(table, id, "anchor_png")
		if row.has("prototype_fallback"):
			if not row.prototype_fallback is String or not characters.has(row.prototype_fallback):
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
	var themes_res := _read_table_strict(themes_path, overrides)
	if not themes_res.ok:
		return _fail(themes_path, "themes", "room_themes (%s)" % themes_res.error)
	var themes: Dictionary = themes_res.data
	if themes.is_empty():
		return _fail(themes_path, "themes", "room_themes")
	var tiles_res := _read_table_strict(TILESET_META_PATH, overrides)
	if not tiles_res.ok:
		return _fail(TILESET_META_PATH, "tiles", "themes (%s)" % tiles_res.error)
	var tiles: Dictionary = tiles_res.data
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
		var theme_error := _validate_theme_art(id, themes[id])
		if not theme_error.is_empty():
			return _fail(themes_path, id, theme_error)
	var parts := {}
	var enemies := {}
	var bosses := {}
	for floor_id: String in FLOORS:
		if not index.floors.has(floor_id):
			return _fail(path, floor_id, "floors." + floor_id)
		var table: Variant = index.floors.get(floor_id)
		if not ArtMetadata.runtime_path(table, "json"):
			return _fail(path, floor_id, "floors." + floor_id)
		if parts.has(table):
			return _fail(table, floor_id, "floors 重复引用")
		parts[table] = true
		var part_res := _read_table_strict(table, overrides)
		if not part_res.ok:
			return _fail(table, floor_id, "floor_table (%s)" % part_res.error)
		var part: Dictionary = part_res.data
		if part.is_empty():
			return _fail(table, floor_id, "floor_table")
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


static func _validate_theme_art(id: String, theme: Dictionary) -> String:
	var formal := id in REQUIRED_FORMAL_THEMES or theme.has("background_rgb")
	for field: String in THEME_TEXTURE_FIELDS:
		formal = formal or theme.has(field)
	if not formal:
		return ""
	var seen := {}
	for field: String in THEME_TEXTURE_FIELDS:
		var path: Variant = theme.get(field)
		if not ArtMetadata.runtime_path(path, "png") or not ResourceLoader.exists("res://" + path, "Texture2D"):
			return "%s [%s]" % [field, path]
		if seen.has(path):
			return "%s 重复登记 [%s]" % [field, path]
		seen[path] = true
	var rgb: Variant = theme.get("background_rgb")
	if not rgb is Array or rgb.size() != 3:
		return "background_rgb"
	for channel: Variant in rgb:
		if not (channel is int or channel is float) or not (channel >= 0 and channel <= 255) or channel != int(channel):
			return "background_rgb"
	return ""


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
