extends Node2D
## 三套 RoomTheme 32×32 结构占位 TileSet 预览场景（640×360 @ zoom=1，纯灰盒结构验证）。
## 按键：1=default 2=fantasy_beast 3=robot

const META_PATH := "res://assets/sprites/tiles/room_tileset_32_meta.json"
const CATGIRL_PATH := "res://assets/sprites/player/catgirl_96_meta.json"
const THEME_IDS := ["default", "fantasy_beast", "robot"]

var _meta: Dictionary = {}
var _textures: Dictionary = {}
var _current_idx := 0
var _hud_line1: Label
var _hud_line2: Label
var _cat_floor: Sprite2D
var _cat_plat: Sprite2D


func _ready() -> void:
	var f := FileAccess.open(META_PATH, FileAccess.READ)
	if f != null:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			_meta = parsed
	var themes: Dictionary = _meta.get("themes", {})
	for tid: String in THEME_IDS:
		var rel: String = themes.get(tid, {}).get("path", "")
		if not rel.is_empty():
			_textures[tid] = load("res://" + rel) as Texture2D

	var cat_tex := SpriteMetadataLoader.load_character_sheet(CATGIRL_PATH)["sprite_frames"].get_frame_texture(&"idle", 0) as Texture2D
	_cat_floor = Sprite2D.new()
	_cat_floor.texture = cat_tex
	_cat_floor.centered = false
	_cat_floor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_cat_floor.position = Vector2(140 - 48, 328 - 86)
	add_child(_cat_floor)

	_cat_plat = Sprite2D.new()
	_cat_plat.texture = cat_tex
	_cat_plat.centered = false
	_cat_plat.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_cat_plat.position = Vector2(360 - 48, 238 - 86)
	add_child(_cat_plat)

	_hud_line1 = Label.new()
	_hud_line1.position = Vector2(10, 4)
	add_child(_hud_line1)

	_hud_line2 = Label.new()
	_hud_line2.position = Vector2(10, 21)
	add_child(_hud_line2)

	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode in [KEY_1, KEY_2, KEY_3]:
		_current_idx = event.keycode - KEY_1
		_update_hud()
		queue_redraw()


func _update_hud() -> void:
	_hud_line1.text = "RoomTheme 32x32 灰盒占位原型 | 主题: %s (640x360 @ zoom=1)" % THEME_IDS[_current_idx]
	_hud_line2.text = "[1]default  [2]fantasy_beast  [3]robot  | 地板32px / 平台12px"


func _draw() -> void:
	var tid: String = THEME_IDS[_current_idx]
	var themes: Dictionary = _meta.get("themes", {})
	var bg_arr: Array = themes.get(tid, {}).get("background_rgb", [24, 26, 36])
	var bg_col := Color(float(bg_arr[0]) / 255.0, float(bg_arr[1]) / 255.0, float(bg_arr[2]) / 255.0, 1.0)
	draw_rect(Rect2(0, 0, 640, 360), bg_col, true)
	draw_rect(Rect2(0, 0, 640, 40), Color(0.063, 0.071, 0.102, 1.0), true)
	draw_line(Vector2(0, 40), Vector2(640, 40), Color(0.34, 0.51, 0.70, 1.0), 1.0)

	var tex := _textures.get(tid) as Texture2D
	if tex == null:
		return
	var slots: Dictionary = _meta.get("slots", {})
	# 远景立柱
	for px in [96, 512]:
		for py in range(40, 328, 32):
			_draw_tile(tex, slots, "pillar_bg", Vector2(px, py))
	# 32px 地板（y = 328..360）
	for tx in range(0, 640, 32):
		_draw_tile(tex, slots, "floor_mid", Vector2(tx, 328))
	# 12px 单向平台（y = 238..250，宽 160px）
	var plat_seq := ["platform_left", "platform_mid", "platform_mid", "platform_mid", "platform_right"]
	for i in range(plat_seq.size()):
		_draw_tile(tex, slots, plat_seq[i], Vector2(280 + i * 32, 238))


func _draw_tile(tex: Texture2D, slots: Dictionary, name: String, pos: Vector2) -> void:
	var cr: Array = slots.get(name, [0, 0])
	var src := Rect2(int(cr[0]) * 32, int(cr[1]) * 32, 32, 32)
	draw_texture_rect_region(tex, Rect2(pos, Vector2(32, 32)), src)
