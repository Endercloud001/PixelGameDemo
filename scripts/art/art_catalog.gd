class_name ArtCatalog
extends RefCounted

const CHARACTERS := ["hermo", "lina", "gnosis", "lumi"]
const FLOORS := ["l1", "l2a", "l2b", "l3"]
const THEMES := ["l1_ancient", "l2a_baroque", "l2b_lab", "l2b_boss_industrial", "l3_ancient_city"]


static func _read(path: String) -> Dictionary:
	var file := FileAccess.open("res://" + path, FileAccess.READ)
	if file == null:
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	return data if data is Dictionary else {}


static func _runtime_png(path: String) -> bool:
	return path.get_extension().to_lower() == "png" and not path.simplify_path().begins_with("docs/") and ResourceLoader.exists("res://" + path)


## 固定顺序合并，缺表、重复身份或悬空资源均拒绝整份目录。离线锚图不参与加载。
static func read_catalog(path: String = "data/art_spec.json") -> Dictionary:
	var index := _read(path)
	if index.get("playable_characters", {}).size() != CHARACTERS.size() or index.get("floors", {}).size() != FLOORS.size():
		return {}
	var characters := {}
	var enemies := {}
	var bosses := {}
	for id: String in CHARACTERS:
		var row := _read(index.get("playable_characters", {}).get(id, ""))
		if row.get("id") != id:
			return {}
		if row.has("prototype_fallback"):
			if not characters.has(row.prototype_fallback):
				return {}
			characters[id] = characters[row.prototype_fallback]
			continue
		var outfits: Dictionary = row.get("outfits", {})
		if not outfits.has("default"):
			return {}
		for outfit: Dictionary in outfits.values():
			if not FileAccess.file_exists("res://" + str(outfit.get("meta_json", ""))):
				return {}
			for key in ["body_sheet_png", "weapon_sheet_png"]:
				if not _runtime_png(outfit.get(key, "")):
					return {}
		characters[id] = outfits
	var themes := _read(index.get("room_themes", ""))
	for id: String in THEMES:
		if themes.get(id, {}).get("prototype_theme", "") not in ["default", "fantasy_beast", "robot"]:
			return {}
	var parts := {}
	for floor_id: String in FLOORS:
		var part_path: String = index.floors.get(floor_id, "")
		if parts.has(part_path.simplify_path()):
			return {}
		parts[part_path.simplify_path()] = true
		var part := _read(part_path)
		for key in ["enemy_sprites", "boss_prototypes"]:
			if not part.get(key) is Dictionary:
				return {}
			for id: String in part[key]:
				if enemies.has(id) or bosses.has(id):
					return {}
				var row: Dictionary = part[key][id]
				if row.has("meta_json") and not FileAccess.file_exists("res://" + str(row.meta_json)):
					return {}
				var paths: Array = row.get("pngs", [row.get("atlas_png", "")])
				if paths.is_empty():
					return {}
				for png: String in paths:
					if not _runtime_png(png):
						return {}
				if key == "enemy_sprites":
					enemies[id] = row
				else:
					bosses[id] = row
	return {"characters": characters, "themes": themes, "enemies": enemies, "bosses": bosses}


static func appearance(character: String, outfit_id: String) -> Dictionary:
	var outfits: Dictionary = read_catalog().get("characters", {}).get(character, {})
	if outfits.is_empty():
		return {}
	var resolved := outfit_id if outfits.has(outfit_id) else "default"
	return {"outfit_id": resolved, "meta_path": "res://" + str(outfits[resolved].meta_json)}
