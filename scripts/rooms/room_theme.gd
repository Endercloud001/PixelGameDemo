class_name RoomTheme
extends RefCounted

## 主题按楼层、路线变体与节点类型解析。五个正式入口暂借三组原型色板与瓦片，
## 只切换视觉，碰撞形状、平台位置和存档中的路线变体保持不变。

const DEFAULT := "default"
const FANTASY_BEAST := "fantasy_beast"
const ROBOT := "robot"

const IDS: Array[String] = [DEFAULT, FANTASY_BEAST, ROBOT]
const TILESET_META_PATH := "res://assets/sprites/tiles/room_tileset_32_meta.json"

const THEMES := {
	DEFAULT: {
		"background": Color(0.094, 0.102, 0.141, 1.0),
		"floor": Color(0.333, 0.365, 0.435, 1.0),
		"wall": Color(0.263, 0.29, 0.353, 1.0),
		"platform": Color(0.396, 0.427, 0.494, 1.0),
		"accent": Color(0.55, 0.60, 0.70, 1.0),
		"decor": [],
	},
	FANTASY_BEAST: {
		# 苔林夜色：深绿背景、苔藓地板、木石墙体与藤蔓／菌簇装饰。
		"background": Color(0.075, 0.125, 0.098, 1.0),
		"floor": Color(0.184, 0.329, 0.176, 1.0),
		"wall": Color(0.204, 0.157, 0.106, 1.0),
		"platform": Color(0.373, 0.302, 0.188, 1.0),
		"accent": Color(0.353, 0.780, 0.420, 1.0),
		"decor": [
			{"rect": Rect2(44, 96, 7, 68), "color": Color(0.122, 0.361, 0.157, 1.0)},
			{"rect": Rect2(52, 108, 5, 12), "color": Color(0.220, 0.549, 0.235, 1.0)},
			{"rect": Rect2(596, 84, 6, 80), "color": Color(0.122, 0.361, 0.157, 1.0)},
			{"rect": Rect2(586, 118, 10, 10), "color": Color(0.220, 0.549, 0.235, 1.0)},
			{"rect": Rect2(214, 152, 12, 12), "color": Color(0.290, 0.612, 0.302, 1.0)},
			{"rect": Rect2(258, 156, 7, 8), "color": Color(0.353, 0.780, 0.420, 1.0)},
			{"rect": Rect2(470, 150, 10, 14), "color": Color(0.290, 0.612, 0.302, 1.0)},
			{"rect": Rect2(348, 40, 3, 116), "color": Color(0.157, 0.302, 0.180, 1.0)},
		],
	},
	ROBOT: {
		# 维修舱：冷蓝背景、钢制地板与面板／管道／屏幕装饰。
		"background": Color(0.063, 0.094, 0.157, 1.0),
		"floor": Color(0.227, 0.275, 0.353, 1.0),
		"wall": Color(0.161, 0.196, 0.267, 1.0),
		"platform": Color(0.302, 0.357, 0.443, 1.0),
		"accent": Color(0.302, 0.847, 0.925, 1.0),
		"decor": [
			{"rect": Rect2(36, 20, 60, 44), "color": Color(0.098, 0.180, 0.267, 1.0)},
			{"rect": Rect2(44, 28, 44, 28), "color": Color(0.161, 0.353, 0.478, 1.0)},
			{"rect": Rect2(50, 36, 32, 3), "color": Color(0.302, 0.847, 0.925, 1.0)},
			{"rect": Rect2(548, 24, 56, 40), "color": Color(0.098, 0.180, 0.267, 1.0)},
			{"rect": Rect2(558, 34, 36, 20), "color": Color(0.161, 0.353, 0.478, 1.0)},
			{"rect": Rect2(566, 42, 20, 3), "color": Color(0.302, 0.847, 0.925, 1.0)},
			{"rect": Rect2(120, 156, 96, 8), "color": Color(0.122, 0.149, 0.204, 1.0)},
			{"rect": Rect2(420, 156, 128, 8), "color": Color(0.122, 0.149, 0.204, 1.0)},
			{"rect": Rect2(300, 156, 40, 4), "color": Color(0.302, 0.847, 0.925, 1.0)},
		],
	},
}


## 未知主题回落默认主题；首层/三层空变体也走这里。
static func normalize(theme_id: String) -> String:
	return theme_id if IDS.has(theme_id) or ArtCatalog.THEMES.has(theme_id) else DEFAULT


static func for_node(floor_index: int, variant: String, node_type: String) -> String:
	match floor_index:
		0:
			return "l1_ancient"
		1:
			if variant == ROBOT:
				return "l2b_boss_industrial" if node_type == RouteGenerator.TYPE_BOSS else "l2b_lab"
			if variant == FANTASY_BEAST:
				return "l2a_baroque"
		2:
			return "l3_ancient_city"
	return DEFAULT


static func _prototype(theme_id: String) -> String:
	if not ArtCatalog.THEMES.has(theme_id):
		return normalize(theme_id)
	var themes: Dictionary = ArtCatalog.read_catalog().get("themes", {})
	return themes.get(theme_id, {}).get("prototype_theme", "")


## `route.variant` → 主题 ID。空变体（首层/三层）与未知值都回落默认主题。
static func from_variant(variant: String) -> String:
	match variant:
		FANTASY_BEAST:
			return FANTASY_BEAST
		ROBOT:
			return ROBOT
	return DEFAULT


## 主题的一份独立副本（颜色 + 装饰列表），调用方修改不会污染常量表。
static func snapshot(theme_id: String) -> Dictionary:
	return THEMES.get(_prototype(theme_id), {}).duplicate(true)


static func colors(theme_id: String) -> Dictionary:
	var theme := snapshot(theme_id)
	theme.erase("decor")
	return theme


## 读取主题对应的 32×32 灰盒图集元数据（若文件或主题条目缺失则返回空字典）。
static func get_tileset_spec(theme_id: String, meta_path: String = TILESET_META_PATH) -> Dictionary:
	var file := FileAccess.open(meta_path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		return {}
	var themes: Dictionary = (parsed as Dictionary).get("themes", {})
	var normalized := _prototype(theme_id)
	var entry: Variant = themes.get(normalized, {})
	return (entry as Dictionary).duplicate(true) if entry is Dictionary else {}


## 加载主题对应的 32×32 索引色 TileSet 图集纹理。
static func load_tileset_texture(theme_id: String, meta_path: String = TILESET_META_PATH) -> Texture2D:
	var spec := get_tileset_spec(theme_id, meta_path)
	var rel_path: String = str(spec.get("path", spec.get("atlas_path", "")))
	if rel_path.is_empty() or not ArtMetadata.runtime_path(rel_path.trim_prefix("res://"), "png"):
		return null
	var res_path := rel_path if rel_path.begins_with("res://") else "res://" + rel_path
	return load(res_path) as Texture2D
