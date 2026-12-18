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


## 读取主题对应的 32×32 灰盒或正式图集元数据（若文件或主题条目缺失则返回空字典）。
static func get_tileset_spec(theme_id: String, meta_path: String = TILESET_META_PATH) -> Dictionary:
	if meta_path == TILESET_META_PATH and ArtCatalog.THEMES.has(theme_id):
		var catalog := ArtCatalog.read_catalog()
		if catalog.is_empty():
			return {}
		var theme_entry: Variant = catalog.themes.get(theme_id, {})
		if theme_entry is Dictionary and not str((theme_entry as Dictionary).get("tileset_path", "")).is_empty():
			var formal := (theme_entry as Dictionary).duplicate(true)
			formal["path"] = formal["tileset_path"]
			return formal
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
	return _load_runtime_texture(str(spec.get("path", spec.get("atlas_path", ""))), "png")


static func _load_runtime_texture(rel_path: String, expected_ext: String = "png") -> Texture2D:
	if rel_path.is_empty() or not ArtMetadata.runtime_path(rel_path.trim_prefix("res://"), expected_ext):
		return null
	var res_path := rel_path if rel_path.begins_with("res://") else "res://" + rel_path
	return load(res_path) as Texture2D


## 为战斗房间装配正式 TileMapLayer 地形与整数视差远景；非正式瓦片主题恢复默认色块外观。
static func apply_art(room: Node2D, theme_id: String = "") -> void:
	if room == null:
		return
	var requested := theme_id
	if requested.is_empty() and room.has_method("get_theme_id"):
		requested = str(room.call("get_theme_id"))
	var resolved := normalize(requested)
	var existing := room.get_node_or_null("ThemeArt")
	if existing != null:
		room.remove_child(existing)
		existing.queue_free()

	var spec := get_tileset_spec(resolved)
	var far_path := str(spec.get("far_parallax_path", ""))
	var near_path := str(spec.get("near_parallax_path", ""))
	if far_path.is_empty() or near_path.is_empty():
		if resolved in ArtCatalog.REQUIRED_FORMAL_THEMES:
			push_error("data/art/rooms.json [%s] 正式主题装配失败" % resolved)
		_set_fallback_visuals_visible(room, true)
		return

	var tile_tex := _load_runtime_texture(str(spec.get("path", "")))
	var far_tex := _load_runtime_texture(far_path, "png")
	var near_tex := _load_runtime_texture(near_path, "png")
	if tile_tex == null or far_tex == null or near_tex == null:
		push_error("data/art/rooms.json [%s] 纹理无法加载：%s、%s、%s" % [
			resolved, spec.get("path", ""), far_path, near_path,
		])
		_set_fallback_visuals_visible(room, true)
		return

	var bg_rgb: Variant = spec.get("background_rgb", [])
	var background := room.get_node_or_null("Background") as ColorRect
	if background != null and bg_rgb is Array and bg_rgb.size() == 3:
		background.color = Color(float(bg_rgb[0]) / 255.0, float(bg_rgb[1]) / 255.0, float(bg_rgb[2]) / 255.0, 1.0)

	var art := RoomParallax.new()
	art.name = "ThemeArt"
	var room_scale := float(room.get("world_scale")) if room.get("world_scale") != null else 1.0
	art.scale = Vector2.ONE * (room_scale / 2.0)
	art.camera = room.get_node_or_null("Camera") as Camera2D

	art.far_layer = _build_parallax_strip("ParallaxFar", far_tex)
	art.add_child(art.far_layer)
	art.near_layer = _build_parallax_strip("ParallaxNear", near_tex)
	art.add_child(art.near_layer)

	var tile_set := _build_tileset(tile_tex)
	var wall_left := _build_tile_layer("WallLeftTiles", tile_set, Vector2.ZERO)
	for row in 11:
		wall_left.set_cell(Vector2i(0, row), 0, Vector2i(4, 0))
	art.add_child(wall_left)

	var wall_right := _build_tile_layer("WallRightTiles", tile_set, Vector2(1264, 0))
	for row in 11:
		wall_right.set_cell(Vector2i(0, row), 0, Vector2i(5, 0))
	art.add_child(wall_right)

	var floor_tiles := _build_tile_layer("FloorTiles", tile_set, Vector2(0, 328))
	floor_tiles.set_cell(Vector2i(0, 0), 0, Vector2i(0, 0))
	for col in range(1, 39):
		floor_tiles.set_cell(Vector2i(col, 0), 0, Vector2i(1, 0))
	floor_tiles.set_cell(Vector2i(39, 0), 0, Vector2i(2, 0))
	art.add_child(floor_tiles)

	var platform_tiles := _build_tile_layer("PlatformTiles", tile_set, Vector2(184, 244))
	platform_tiles.set_cell(Vector2i(0, 0), 0, Vector2i(0, 1))
	for col in range(1, 5):
		platform_tiles.set_cell(Vector2i(col, 0), 0, Vector2i(1, 1))
	platform_tiles.set_cell(Vector2i(5, 0), 0, Vector2i(2, 1))
	art.add_child(platform_tiles)

	room.add_child(art)
	var decor := room.get_node_or_null("ThemeDecor")
	if decor != null:
		room.move_child(art, decor.get_index() + 1)
	elif background != null:
		room.move_child(art, background.get_index() + 1)
	_set_fallback_visuals_visible(room, false)
	art.sync()


static func _set_fallback_visuals_visible(room: Node2D, visible: bool) -> void:
	for path: String in ["Floor/Visual", "WallLeft/Visual", "WallRight/Visual", "Platform/Visual"]:
		var node := room.get_node_or_null(path) as CanvasItem
		if node != null:
			node.visible = visible


static func _build_parallax_strip(layer_name: String, texture: Texture2D) -> Node2D:
	var strip := Node2D.new()
	strip.name = layer_name
	var width := texture.get_width() if texture != null else 640
	for index in 2:
		var sprite := Sprite2D.new()
		sprite.name = "Tile%d" % index
		sprite.texture = texture
		sprite.centered = false
		sprite.position = Vector2(index * width, 0)
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		strip.add_child(sprite)
	return strip


static func _build_tileset(texture: Texture2D) -> TileSet:
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(32, 32)
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = Vector2i(32, 32)
	for coords: Vector2i in [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(5, 0),
		Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1),
	]:
		source.create_tile(coords)
	tile_set.add_source(source, 0)
	return tile_set


static func _build_tile_layer(layer_name: String, tile_set: TileSet, pos: Vector2) -> TileMapLayer:
	var layer := TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = tile_set
	layer.position = pos
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return layer
