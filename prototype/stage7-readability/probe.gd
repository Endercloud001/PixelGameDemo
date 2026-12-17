extends Control
# G2 一次性同帧对照。左右切主题，空格切弹窗，B 切修正前后，T 切热区。
const OUT := "res://reports/stage7-g2-readability/"
const CAT := preload("res://assets/sprites/player/catgirl_body_96_sheet.png")
const TILES := preload("res://assets/sprites/tiles/room_theme_fantasy_beast_32_proto.png")
const TEXT := [
	"守夜人把最后一页手记压在灯下。",
	"纸上的墨迹还没干，门外却落满了灰。",
	"你翻到背面，看见一行熟悉的小字：",
	"别相信钟声。每响一次，就有人从这张",
	"地图上消失。",
]
var variant := 2
var popup := false
var before := false
var blank := false
var touch := true
var batch := false
var fields := []
var bullets := []
var controls := preload("res://scenes/ui/touch_controls.tscn").instantiate() as TouchControls
var overlay := Control.new()
var ink: Color
var edge: Color

func _ready() -> void:
	# 只借原场景的绘制回调，避免 Settings 入树读取本机存档。
	controls._settings = controls.get_node("Settings")
	controls._visual = controls.get_node("Visual")
	controls._visual.owner = null
	controls.remove_child(controls._visual)
	add_child(controls._visual)
	controls._visual.modulate.a = controls._settings.button_opacity
	controls._visual.draw.connect(controls._draw_controls)
	add_child(overlay)
	overlay.draw.connect(_ui)
	batch = "--capture" in OS.get_cmdline_user_args()
	if batch:
		_capture()
	else:
		_refresh()

func _exit_tree() -> void:
	controls.free()

func _input(event: InputEvent) -> void:
	if batch:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_LEFT: variant = (variant + 2) % 3
			KEY_RIGHT: variant = (variant + 1) % 3
			KEY_SPACE: popup = not popup
			KEY_B: before = not before
			KEY_T: touch = not touch
			_: return
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			variant = (variant + 1) % 3
		else:
			popup = not popup
	else:
		return
	_refresh()

func _refresh() -> void:
	var id: String = UiThemeCatalog.IDS[variant]
	var p: Array = UiThemeCatalog.COLORS[id]
	theme = UiThemeCatalog.get_theme(id)
	ink = Color(p[3])
	edge = Color(p[2])
	theme.set_stylebox("panel", "Panel", _box(Color(p[0])))
	theme.set_stylebox("normal", "Button", _box(Color(p[1])))
	controls._visual.visible = touch
	DisplayServer.window_set_title("%s | popup=%s before=%s touch=%s" % [
		UiThemeCatalog.NAMES[variant], popup, before, touch])
	queue_redraw()
	overlay.queue_redraw()

func _box(fill: Color) -> StyleBoxTexture:
	var img := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	img.fill(fill)
	for i in 12:
		for j in [0, 11]:
			img.set_pixel(i, j, edge)
			img.set_pixel(j, i, edge)
		if variant == 1:
			img.set_pixel(i, 1, Color("fffcdf"))
			img.set_pixel(i, 10, Color("bc8659"))
	if variant == 0:
		for x in [2, 9]:
			for y in [2, 9]:
				img.set_pixel(x, y, edge)
	var box := StyleBoxTexture.new()
	box.texture = ImageTexture.create_from_image(img)
	for side in 4:
		box.set_texture_margin(side, 4)
	return box

func _draw() -> void:
	# 钴蓝彩窗与白石柱，固定几何和弹道，无随机时间源。
	draw_rect(Rect2(0, 0, 640, 360), Color("222358"))
	for x in range(-64, 641, 128):
		for y in range(0, 300, 42):
			for i in 3:
				var c := Color(["314baf", "972452", "2178ac"][(i + y / 42) % 3])
				draw_rect(Rect2(x + i * 36, y, 34, 40), c)
				draw_rect(Rect2(x + i * 36 + 15, y + 15, 5, 9), Color("ffc565"))
		for part in [[0, 24, "a88aa4"], [3, 15, "f6daba"], [5, 4, "fff4d6"]]:
			draw_rect(Rect2(x + 106 + part[0], 0, part[1], 302), Color(part[2]))
		for y in [48, 54, 276, 284]:
			draw_rect(Rect2(x + 98, y, 40, 5), Color("e0a452"))
	draw_rect(Rect2(0, 302, 640, 58), Color("29253f"))
	for x in range(0, 640, 32):
		draw_texture_rect_region(TILES, Rect2(x, 302, 32, 32), Rect2(0, 0, 32, 32))
	draw_texture_rect_region(CAT, Rect2(213, 211, 96, 96), Rect2(0, 0, 96, 96))
	bullets.clear()
	for ring in 5:
		for k in 32:
			var a := TAU * k / 32 + ring * 0.13
			var pt := (Vector2(320, 176) + Vector2(cos(a), sin(a) * 0.49) * (82 + 56 * ring)).round()
			bullets.append([int(pt.x), int(pt.y)])
			draw_circle(pt, 5, Color("311339"))
			draw_circle(pt, 4, Color("ff447a"))
			draw_circle(pt, 2, Color("fff7c4"))
	if not before:
		draw_rect(Rect2(12, 265, 616, 7), Color("240d2c"))
	draw_rect(Rect2(12, 267, 616, 3), Color("fff464"))

func _line(x: int, y: int, width: int, s: String, color: Color) -> void:
	var f := theme.default_font
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	fields.append([x, y, width, 20, w, s, color.to_html(false)])
	if not blank:
		overlay.draw_string(f, Vector2(x, y + 15), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, color)

func _icon(kind: String, x: int, color: Color) -> void:
	for y in 9:
		for i in 9:
			if HealthHud.ICONS[kind][y] & (1 << i):
				overlay.draw_rect(Rect2(x + i * 2, 10 + y * 2, 2, 2), color)

func _ui() -> void:
	fields.clear()
	var panel := theme.get_stylebox("panel", "Panel")
	var card := theme.get_stylebox("normal", "Button")
	overlay.draw_style_box(panel, Rect2(0, 0, 640, 40))
	_icon("heart", 9, Color("ef5261"))
	_line(34, 10, 52, "15/30", ink)
	_line(90, 10, 70, "古币 128", ink)
	overlay.draw_line(Vector2(166, 26), Vector2(180, 12), ink, 3)
	overlay.draw_line(Vector2(165, 18), Vector2(174, 27), edge, 3)
	_line(186, 10, 36, "长剑", ink)
	for i in 8:
		_icon(["combat","event","shop","elite","rest","combat","event","boss"][i], 230 + 24*i, ink)
	overlay.draw_rect(Rect2(300, 31, 22, 3), edge)
	_line(462, 10, 90, "第二层 4/8", ink)
	_line(590, 10, 40, "暂停", ink)
	if not popup:
		return
	overlay.draw_rect(Rect2(0, 40, 640, 320), Color("0e0d2544"))
	overlay.draw_style_box(panel, Rect2(48, 56, 544, 248))
	_line(265, 66, 124, "星图背面的留言", ink)
	overlay.draw_style_box(card, Rect2(66, 100, 144, 176))
	overlay.draw_rect(Rect2(74, 108, 128, 160), Color("182944"))
	for k in 36:
		overlay.draw_rect(Rect2(80 + k * 31 % 116, 114 + k * 53 % 146, 2, 2), Color("e5c98d"))
	overlay.draw_arc(Vector2(138, 180), 50, 0, TAU, 48, Color("ce965e"), 1)
	overlay.draw_texture_rect_region(CAT, Rect2(90, 134, 96, 96), Rect2(0, 0, 96, 96))
	for i in TEXT.size():
		_line(228, 94 + i * 20, 344, TEXT[i], ink)
	var colors := ["65bb9f", "ed888f"] if variant == 2 else ["0f6449", "963138"]
	if before:
		colors = ["16986e", "e34a55"]
	for i in 2:
		overlay.draw_style_box(card, Rect2(224, 204 + i * 42, 348, 36))
		_line(240, 212 + i * 42, 320, ["交出 18 枚古币，恢复 6 点生命。", "带走手记，失去 3 点生命。"][i], Color(colors[i]))

func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var index := {}
	for i in 3:
		variant = i
		for mode in ["hud", "event"]:
			popup = mode == "event"
			for stage in ["before", "after"]:
				before = stage == "before"
				for layer in ["", "_blank", "_desktop"]:
					touch = layer != "_desktop"
					blank = layer == "_blank"
					_refresh()
					await RenderingServer.frame_post_draw
					var img := get_viewport().get_texture().get_image()
					var key := "%s_%s_%s%s" % ["ABC"[i], mode, stage, layer]
					if img.get_size() != Vector2i(640, 360) or img.save_png(OUT + key + ".png") != OK:
						get_tree().quit(2)
						return
					index[key] = fields.duplicate(true)
	var file := FileAccess.open(OUT + "frames.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"frames":index, "bullets":bullets}, "  "))
	file.close()
	print("Captured ", index.size(), " native frames")
	get_tree().quit()
