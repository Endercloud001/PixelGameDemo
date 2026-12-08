extends Node
## 抛弃式原型：同一组坐标与文案，对比四种分辨率、字体及拉伸设置。

const ROOM := preload("res://scenes/rooms/room_01.tscn")
const PIXEL := preload("res://assets/fonts/prototype/chill-pixel-16-ui.ttf")
const SANS := preload("res://assets/fonts/prototype/compact-sans-ui.ttf")
const BASE_SIZE := Vector2i(320, 180)
const CAPTURE_SIZE := Vector2i(1280, 720)
const FONT_NAMES := ["Fusion Pixel", "ChillBitmap", "Noto Sans SC", "Noto Sans SC"]
const SAMPLE_SECONDS := 3
const CARD_BG := Color("#202b3e")
const CARD_EDGE := Color("#46607d")
const TEXT_MAIN := Color("#f3f1e9")
const TEXT_SUB := Color("#bac9da")
const PLAYER_PIXELS := [
	".........ooooooo........",
	"........oCCCCCCCo.......",
	".......oCCwwCCCCCo......",
	".......oCwwCCccCCo......",
	"......oCCCCcccccCCo.....",
	"......oCCCcoooooCCo.....",
	".....oCCCcoFFFFFoo......",
	".....oCCCoFFFFoFo.......",
	".....oCCCoffffFFo.......",
	"......oCcoooFFoo........",
	"......ooSSSSooo.........",
	".....oSSSwwSSsso........",
	"....oSSSwwSSssso........",
	"....oSSSSSSssssoo.......",
	"...oSSSoSSSssooFo.......",
	"...oSSooSSsssoFFo..o....",
	"...oFFooSSsssooo...o....",
	"....oo.oGGGGGGo...oG....",
	".......oGGwGGGooooo.....",
	"......oSSSSSSsssSo......",
	"......oSSSoooSSsoo......",
	"......oSSo...oSso.......",
	"......oSso...oSso.......",
	"......oSso...oSSo.......",
	"......ooSo...oSSoo......",
	".....occco...occcco.....",
	"....oooooo...oooooo.....",
]

var _variant := 0
var _show_cards := false
var _density := 1
var _room: BattleRoom
var _hud_text: Label
var _overlay: CanvasLayer
var _buttons: Array[Button] = []
var _touch_index := -1
var _touch_button := -1
var _capturing := false
var _room_hits := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var android_capture := OS.has_feature("ui_clarity_capture") or args.has("--android-capture")
	_capturing = android_capture or args.has("--auto-capture")
	if not OS.has_feature("mobile"):
		get_window().title = "UI Clarity Prototype"
		get_window().size = CAPTURE_SIZE
	_open_battle()
	_apply_variant(0)
	if _capturing:
		var out_dir := "reports/prototype-ui-clarity"
		var arg_index := args.find("--out-dir")
		if arg_index >= 0 and arg_index + 1 < args.size():
			out_dir = args[arg_index + 1]
		_capture_all.call_deferred(out_dir, android_capture)


func _input(event: InputEvent) -> void:
	if _capturing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode >= KEY_1 and event.keycode <= KEY_4:
			_apply_variant(event.keycode - KEY_1)
		elif event.keycode == KEY_TAB:
			_toggle_view()
		else:
			return
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		_handle_tab_touch(event)


func _handle_tab_touch(event: InputEventScreenTouch) -> void:
	if event.pressed and _touch_index < 0:
		for i in _buttons.size():
			if _buttons[i].get_global_rect().has_point(event.position):
				_touch_index = event.index
				_touch_button = i
				get_viewport().set_input_as_handled()
				return
	elif event.index == _touch_index:
		var index := _touch_button
		_touch_index = -1
		get_viewport().set_input_as_handled()
		if not event.canceled and _buttons[index].get_global_rect().has_point(event.position):
			_buttons[index].pressed.emit()


func _open_battle() -> void:
	_room = ROOM.instantiate() as BattleRoom
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER], [241.0])
	_room.get_node("Player").position = Vector2(148, 150)
	_room.get_node("SpawnPoint").position = Vector2(148, 150)
	add_child(_room)
	var player := _room.get_player()
	_room.parameters.edit("player.max_health", 3)
	player.set_last_stand_charges(2)
	_add_grid_sprite(player.get_node("Visual"))
	var touch := _room.get_node("TouchControls") as TouchControls
	touch._touchscreen_available = true
	touch.set_gameplay_enabled(true)
	var settings := touch.get_node("Settings") as TouchSettings
	settings.load_preferences("user://ui-clarity-touch.cfg")
	settings.menu_toggled.connect(func() -> void:
		if not _capturing:
			print("UI_CLARITY_TOUCH_SETTINGS ", settings.is_menu_open()))
	# 原场景的按钮由触屏路由消费，原型也让桌面鼠标操作同一个设置菜单。
	for button: Button in [settings.get_node("Open"), settings.get_node("Menu/Layout"),
			settings.get_node("Menu/Jump"), settings.get_node("Menu/Done")]:
		button.mouse_filter = Control.MOUSE_FILTER_STOP
	settings.get_node("Open").text = "触屏设置"
	# 生产版 3 HP 时使用心格，在心格旁补上相同生命值的字号对照。
	_hud_text = Label.new()
	_hud_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room.get_node("HealthHud").add_child(_hud_text)
	player.health_changed.connect(_update_hud)
	player.last_stand_charges_changed.connect(func(_remaining: int) -> void:
		_update_hud(player.get_health(), player.get_max_health()))
	_update_hud(player.get_health(), player.get_max_health())


func _add_grid_sprite(visual: Node2D) -> void:
	var palette := {
		"o": Color("#132b31"), "C": Color("#54cdb3"), "c": Color("#31877b"),
		"w": Color("#b7f0d9"), "F": Color("#f0bf8f"), "f": Color("#b57659"),
		"S": Color("#477c91"), "s": Color("#2e526e"), "G": Color("#d49a53"),
	}
	var bitmap := Image.create(48, 48, false, Image.FORMAT_RGBA8)
	for y in PLAYER_PIXELS.size():
		var row: String = PLAYER_PIXELS[y]
		for x in row.length():
			if row[x] != ".":
				bitmap.set_pixel(x + 12, y + 21, palette[row[x]])
	var sprite := Sprite2D.new()
	sprite.texture = ImageTexture.create_from_image(bitmap)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.position.y = -10
	visual.get_node("Body").hide()
	visual.get_node("Face").hide()
	visual.add_child(sprite)
	visual.move_child(sprite, 2)


func _update_hud(health: int, max_health: int) -> void:
	var hud := _room.get_node("HealthHud") as HealthHud
	_hud_text.text = "%d / %d %s" % [health, max_health, hud.get_last_stand_status_text()]


func _close_battle() -> void:
	remove_child(_room)
	_room.queue_free()
	_room = null


func _toggle_view() -> void:
	_show_cards = not _show_cards
	if _show_cards:
		_close_battle()
	else:
		_open_battle()
	_apply_variant(_variant)


func _apply_variant(index: int) -> void:
	_variant = index
	_density = 2 if index == 1 or index == 2 else 1
	var canvas_items := index == 3
	var window := get_window()
	window.set_use_font_oversampling(true)
	window.content_scale_size = BASE_SIZE * _density
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER
	window.content_scale_mode = (
		Window.CONTENT_SCALE_MODE_CANVAS_ITEMS if canvas_items else Window.CONTENT_SCALE_MODE_VIEWPORT
	)
	window.snap_2d_transforms_to_pixel = canvas_items
	if _room != null:
		var camera := _room.get_node("Camera") as Camera2D
		camera.zoom = Vector2.ONE * _density
		camera.force_update_scroll()
		(_room.get_node("HealthHud/Lives") as Control).position = Vector2(8, 8) * _density
		(_room.get_node("HealthHud/Lives") as Control).scale = Vector2.ONE * _density
		(_room.get_node("TouchControls") as CanvasLayer).scale = Vector2.ONE * _density
		_hud_text.position = Vector2(36, 5) * _density
		_style_text(_hud_text)
		var settings_open := _room.get_node("TouchControls/Settings/Open") as Button
		settings_open.scale = Vector2.ONE / _density
		settings_open.add_theme_font_override("font", _font(false))
		settings_open.add_theme_font_size_override("font_size", _font_size(false))
		settings_open.size = Vector2(60, 25) * _density
	_rebuild_overlay()
	if not _capturing:
		print("UI_CLARITY_STATE p%d_%s" % [_variant, "cards" if _show_cards else "battle"])


func _font(title: bool) -> FontFile:
	match _variant:
		0: return UiFont.FONT_10 if title else UiFont.FONT_8
		1: return PIXEL
		_: return SANS


func _font_size(title: bool) -> int:
	if _variant == 1:
		return 16
	return (10 if title else 8) * _density


func _style_text(label: Label, title := false, color := TEXT_MAIN) -> void:
	label.add_theme_font_override("font", _font(title))
	label.add_theme_font_size_override("font_size", _font_size(title))
	label.add_theme_color_override("font_color", color)


func _rebuild_overlay() -> void:
	if _overlay != null:
		remove_child(_overlay)
		_overlay.queue_free()
	_overlay = CanvasLayer.new()
	_overlay.layer = 5
	add_child(_overlay)
	_buttons.clear()
	if _show_cards:
		_draw_cards()
	for index in 4:
		var button := _tab("P%d" % index, Rect2(105 + index * 24, 5, 22, 15), index == _variant)
		button.pressed.connect(_apply_variant.bind(index))
	var view_tab := _tab("战斗 Tab" if _show_cards else "卡片 Tab", Rect2(202, 5, 48, 15), false)
	view_tab.pressed.connect(_toggle_view)
	var mode := "canvas_items" if _variant == 3 else "viewport"
	_label("P%d   %d×%d   %s / integer   zoom ×%d" % [
		_variant, 320 * _density, 180 * _density, mode, _density,
	], Vector2(8, 23), false, TEXT_SUB)
	var sizes := str(_font_size(false))
	if _font_size(true) != _font_size(false):
		sizes += "/" + str(_font_size(true))
	_label("%s %spx%s" % [FONT_NAMES[_variant], sizes, "   snap ON" if _variant == 3 else ""],
			Vector2(8, 34), false, TEXT_SUB)


func _draw_cards() -> void:
	_block(Rect2(Vector2.ZERO, Vector2(BASE_SIZE)), Color("#111925"))
	_label("中文卡片", Vector2(8, 7), true)
	_card(Rect2(8, 49, 124, 55))
	_label("稀有契约", Vector2(13, 52), true, Color("#ffc97e"))
	_label("暴击概率 +15%", Vector2(13, 65))
	_label("受击无敌 -15%", Vector2(13, 77))
	_label("数值不变", Vector2(13, 89), false, TEXT_SUB)
	_label("净化 25 G", Vector2(79, 89), false, Color("#ffc97e"))
	_card(Rect2(139, 49, 173, 55))
	_label("存档栏位", Vector2(144, 52), true)
	_label("1层 3节点  生命 3/3  金币 99", Vector2(144, 68))
	_label("开启一局新游戏", Vector2(144, 85), false, TEXT_SUB)
	_card(Rect2(8, 111, 304, 61))
	_label("生命代价 2", Vector2(13, 115), true, Color("#ffae9f"))
	_label("此操作将直接致死，不触发锁血保护", Vector2(13, 130))
	_label("货币支出 15，获得随机负面印记净化与回复", Vector2(13, 149))


func _card(rect: Rect2) -> void:
	_block(rect, CARD_EDGE)
	_block(rect.grow(-1), CARD_BG)


func _block(rect: Rect2, color: Color) -> void:
	var block := ColorRect.new()
	block.position = rect.position * _density
	block.size = rect.size * _density
	block.color = color
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(block)


func _label(value: String, at: Vector2, title := false, color := TEXT_MAIN) -> void:
	var label := Label.new()
	label.position = at * _density
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_text(label, title, color)
	_overlay.add_child(label)


func _tab(value: String, rect: Rect2, selected: bool) -> Button:
	var button := Button.new()
	button.text = value
	button.clip_text = true
	button.position = rect.position * _density
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", _font(false))
	button.add_theme_font_size_override("font_size", _font_size(false))
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#466e8f") if selected else CARD_BG
	style.border_color = Color("#a9d6f3") if selected else CARD_EDGE
	style.set_border_width_all(_density)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, style)
	_overlay.add_child(button)
	button.size = rect.size * _density
	_buttons.append(button)
	return button


func _start_replay() -> void:
	var source := ScriptedInputSource.new()
	var frames: Array[ActionState] = []
	for tick in 180:
		var action := ActionState.of_axis(1.0 if tick < 65 else -0.7 if tick < 105 else 0.5)
		action.attack_pressed = tick % 24 == 16
		frames.append(action)
	_room.get_player().set_input_source(source)
	source.set_frames(frames)
	_room_hits = 0
	_room.get_node("RoomCombat").enemy_hit_at.connect(func(_damage: int, _point: Vector2) -> void:
		_room_hits += 1)


func _capture_all(out_dir: String, android_capture: bool) -> void:
	if out_dir.is_relative_path() and not out_dir.begins_with("user://") and not out_dir.begins_with("res://"):
		out_dir = "res://" + out_dir
	var target := ProjectSettings.globalize_path(out_dir)
	if not android_capture:
		var mkdir_result := DirAccess.make_dir_recursive_absolute(target)
		if mkdir_result != OK:
			push_error("Capture folder: %s" % error_string(mkdir_result))
			get_tree().quit(1)
			return
	var results: Array[Dictionary] = []
	var failed := false
	for index in 4:
		for view in ["battle", "cards"]:
			_show_cards = view == "cards"
			if _room != null:
				_close_battle()
			if not _show_cards:
				_open_battle()
				_start_replay()
			_apply_variant(index)
			for frame in 5:
				await RenderingServer.frame_post_draw
			var key := "p%d_%s" % [index, view]
			print("UI_CLARITY_SAMPLE ", key)
			var sample_start := Time.get_ticks_usec()
			var bins := [0, 0, 0]
			var first_hit := 0
			var camera_min := INF
			var camera_max := -INF
			var capture_result: Dictionary = {}
			while true:
				await RenderingServer.frame_post_draw
				var elapsed := Time.get_ticks_usec() - sample_start
				if elapsed >= SAMPLE_SECONDS * 1000000:
					break
				bins[floori(elapsed / 1000000.0)] += 1
				if _room != null:
					var camera_x: float = _room.get_node("Camera").global_position.x
					camera_min = minf(camera_min, camera_x)
					camera_max = maxf(camera_max, camera_x)
					if _room_hits > 0 and first_hit == 0:
						first_hit = elapsed
						if not android_capture:
							capture_result = _save_frame(target, key)
			if _room != null and android_capture:
				# 重新回放并定格真实命中供 adb 截图，FPS 只取上面的运行区间。
				_close_battle()
				_open_battle()
				_start_replay()
				_apply_variant(index)
				for frame in 60:
					await RenderingServer.frame_post_draw
					if _room_hits > 0:
						_room.pause_or_step()
						break
				failed = failed or _room_hits == 0
			elif not android_capture and capture_result.is_empty():
				capture_result = _save_frame(target, key)
			failed = failed or (_room != null and first_hit == 0)
			failed = failed or int(capture_result.get("save_error", OK)) != OK
			var result := {
				"key": key, "fps_complete_seconds": bins,
				"window_px": str(get_window().size), "logical_px": str(get_window().content_scale_size),
				"mode": "canvas_items" if index == 3 else "viewport",
				"integer": get_window().content_scale_stretch == Window.CONTENT_SCALE_STRETCH_INTEGER,
				"snap_2d_transforms_to_pixel": get_window().snap_2d_transforms_to_pixel,
				"font_oversampling": TextServerManager.get_primary_interface().font_get_global_oversampling(),
				"font_body_px": _font_size(false), "font_title_px": _font_size(true),
				"camera_zoom": _density, "hit_at_usec": first_hit,
				"camera_x": [camera_min, camera_max] if _room != null else [],
			}
			result.merge(capture_result)
			results.append(result)
			print("UI_CLARITY_RESULT ", JSON.stringify(result))
			if android_capture:
				await RenderingServer.frame_post_draw
				print("UI_CLARITY_CAPTURE ", key)
				await get_tree().create_timer(2.5).timeout
	print("UI_CLARITY_DONE ", int(failed))
	if android_capture:
		_capturing = false
		return
	var metrics := FileAccess.open(target.path_join("windows_metrics.json"), FileAccess.WRITE)
	if metrics == null:
		push_error("Metrics file: %s" % error_string(FileAccess.get_open_error()))
		get_tree().quit(1)
		return
	metrics.store_string(JSON.stringify({
		"source": "Godot RenderingServer.frame_post_draw",
		"os": OS.get_name(), "godot": Engine.get_version_info().string,
		"samples": results,
	}, "\t"))
	metrics.close()
	get_tree().quit(int(failed))


func _save_frame(target: String, key: String) -> Dictionary:
	var image := get_viewport().get_texture().get_image()
	var native := image.get_size()
	var physical := get_window().size
	if native != physical:
		var factor := floori(minf(float(physical.x) / native.x, float(physical.y) / native.y))
		var enlarged := native * maxi(1, factor)
		image.resize(enlarged.x, enlarged.y, Image.INTERPOLATE_NEAREST)
		if image.get_size() != physical:
			var framed := Image.create(physical.x, physical.y, false, Image.FORMAT_RGBA8)
			framed.fill(Color.BLACK)
			framed.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()),
					(physical - image.get_size()) / 2)
			image = framed
	return {
		"texture_px": [native.x, native.y],
		"png_px": [image.get_width(), image.get_height()],
		"save_error": image.save_png(target.path_join(key + ".png")),
	}
