extends Node2D

const Rig := preload("res://prototypes/d4_cat_v2/cat_rig.gd")
const Art := preload("res://prototypes/d4_cat_v2/cat_art.gd")
const Room := preload("res://prototypes/d4_cat_v2/comparison_room.gd")
const VIEW_SIZE := Vector2i(640, 360)
const CAPTURE_PATH := "res://reports/d4-cat-v2-20261210"
const ACTION_NAMES := ["待机", "奔跑", "急停", "攻击"]
const KEY_COMMANDS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_SPACE, KEY_B, KEY_O]
const AUTO_DURATIONS := [214, 90, 28, 40]
const MOTION_LIMITS := [0, 0, 28, 40]
const INK := Color("#FAEDE2")
const DIM := Color("#C7B5B3")
const PANEL := Color("#2D2632")
const LINE := Color("#67525C")
const HEAD_DETAIL := Rect2(16, 2, 55, 50)

var warm: Rig
var silver: Rig
var room_viewport: SubViewport
var inspection: Sprite2D
var room: Room
var auto_cycle := false
var light := true
var outlined := true
var buttons: Array[Button] = []
var _warm_actor: Sprite2D
var _silver_actor: Sprite2D
var _detail_bg: ColorRect
var _metrics: Label
var _ui: Node2D


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	warm = Rig.new(false)
	warm.name = "WarmCat"
	add_child(warm)
	silver = Rig.new(true)
	silver.name = "SilverCat"
	add_child(silver)
	_build_room()
	_build_ui()
	_switch_motion(Rig.Motion.IDLE)
	_update_metrics()
	if "--capture" in OS.get_cmdline_user_args():
		set_physics_process(false)
		_capture()


func _build_room() -> void:
	room_viewport = SubViewport.new()
	room_viewport.name = "ComparisonViewport"
	room_viewport.size = VIEW_SIZE
	room_viewport.disable_3d = true
	room_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(room_viewport)
	room = Room.new()
	room_viewport.add_child(room)
	var camera := Camera2D.new()
	camera.name = "ComparisonCamera"
	camera.position = Vector2(160, 90)
	camera.zoom = Vector2(2, 2)
	room_viewport.add_child(camera)
	camera.make_current()
	var world_scale := 1.0 / Art.PIXELS_PER_WORLD_UNIT
	_warm_actor = warm.make_view(world_scale)
	_silver_actor = silver.make_view(world_scale)
	room.add_child(_warm_actor)
	room.add_child(_silver_actor)
	place_actors()
	var output := Sprite2D.new()
	output.texture = room_viewport.get_texture()
	output.centered = false
	add_child(output)


func place_actors() -> void:
	var offset := 0
	if warm.motion == Rig.Motion.STOP and warm.tick < 12:
		offset = mini(warm.tick, 7)
	elif warm.motion == Rig.Motion.ATTACK and warm.tick >= 10 and warm.tick < 17:
		offset = 4
	_warm_actor.position = Vector2(47 + offset, 75)
	_silver_actor.position = Vector2(134 + offset, 75)


func _build_ui() -> void:
	_ui = Node2D.new()
	add_child(_ui)
	panel(Rect2(0, 0, 640, 48), PANEL)
	panel(Rect2(0, 48, 640, 1), LINE)
	caption("D4  猫原型", Vector2(18, 8), 21, INK)
	caption("96×96 · 6 层", Vector2(150, 16), 12, DIM)
	_metrics = caption("", Vector2(338, 16), 12, DIM)

	panel(Rect2(442, 60, 182, 198), LINE)
	panel(Rect2(443, 61, 180, 196), PANEL)
	caption("暖橘猫 · 3× 头肩", Vector2(454, 68), 13, INK)
	_detail_bg = panel(Rect2(450, 91, 166, 154), Color("#DCC1A6"))
	inspection = warm.make_view(3)
	inspection.name = "Inspection"
	inspection.region_enabled = true
	inspection.region_rect = HEAD_DETAIL
	inspection.position = Vector2(450, 93)
	_ui.add_child(inspection)

	panel(Rect2(99, 247, 78, 24), PANEL)
	panel(Rect2(273, 247, 78, 24), PANEL)
	caption("暖橘 · 2×", Vector2(109, 251), 13, INK)
	caption("银蓝 · 2×", Vector2(283, 251), 13, INK)

	panel(Rect2(0, 282, 640, 78), PANEL)
	panel(Rect2(0, 282, 640, 1), LINE)
	var titles := ["1  待机", "2  奔跑", "3  急停", "4  攻击", "空格  循环", "B  背景", "O  描边"]
	for index in titles.size():
		var button := Button.new()
		button.text = titles[index]
		button.position = Vector2(14 + index * 88, 296)
		button.size = Vector2(84, 49)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_font_size_override("font_size", 12)
		button.add_theme_stylebox_override("normal", button_style(Color("#3C303D"), LINE))
		button.add_theme_stylebox_override("hover", button_style(Color("#50404B"), Color("#BA8A77")))
		button.add_theme_stylebox_override("pressed", button_style(Color("#654437"), Color("#F1BB89")))
		button.add_theme_stylebox_override("hover_pressed", button_style(Color("#654437"), Color("#F1BB89")))
		button.pressed.connect(_command.bind(index))
		_ui.add_child(button)
		buttons.append(button)


func _input(event: InputEvent) -> void:
	# 项目全局关闭从触摸模拟鼠标，在这个场景直接命中同一排按钮。
	if event is InputEventScreenTouch and event.pressed:
		for i in buttons.size():
			if buttons[i].get_global_rect().has_point(event.position):
				_command(i)
				get_viewport().set_input_as_handled()
				return
	if event is InputEventKey and event.pressed and not event.echo:
		var command := KEY_COMMANDS.find(event.keycode)
		if command != -1:
			_command(command)
			get_viewport().set_input_as_handled()


func _command(command: int) -> void:
	match command:
		0, 1, 2, 3:
			auto_cycle = false
			_switch_motion(command as Rig.Motion)
		4:
			auto_cycle = not auto_cycle
			if auto_cycle:
				_switch_motion(Rig.Motion.IDLE)
		5:
			_set_light(not light)
		6:
			_set_outline(not outlined)
	_refresh_buttons()


func _switch_motion(motion: Rig.Motion) -> void:
	warm.set_motion(motion)
	silver.set_motion(motion)
	place_actors()
	_refresh_buttons()


func _physics_process(_delta: float) -> void:
	warm.step()
	silver.step()
	place_actors()
	if auto_cycle and warm.tick >= AUTO_DURATIONS[warm.motion]:
		_switch_motion(((warm.motion + 1) % ACTION_NAMES.size()) as Rig.Motion)
	elif not auto_cycle and MOTION_LIMITS[warm.motion] > 0 and warm.tick >= MOTION_LIMITS[warm.motion]:
		_switch_motion(Rig.Motion.IDLE)
	if Engine.get_physics_frames() % 15 == 0:
		_update_metrics()


func _update_metrics() -> void:
	_metrics.text = "%d FPS   ·   %d / 18 帧   ·   %d B" % [
		Engine.get_frames_per_second(), warm.frame_count, warm.texture_bytes + silver.texture_bytes
	]


func _refresh_buttons() -> void:
	for i in range(ACTION_NAMES.size()):
		buttons[i].set_pressed_no_signal(warm.motion == i)
	buttons[4].set_pressed_no_signal(auto_cycle)
	buttons[5].text = "B  浅色" if light else "B  深色"
	buttons[5].set_pressed_no_signal(not light)
	buttons[6].set_pressed_no_signal(outlined)
	buttons[6].text = "O  描边开" if outlined else "O  描边关"


func _set_light(enabled: bool) -> void:
	light = enabled
	room.set_light(enabled)
	_detail_bg.color = Color("#DCC1A6") if light else Color("#29282B")


func _set_outline(enabled: bool) -> void:
	outlined = enabled
	warm.set_outline(enabled)
	silver.set_outline(enabled)


func panel(bounds: Rect2, color: Color) -> ColorRect:
	var control := ColorRect.new()
	control.position = bounds.position
	control.size = bounds.size
	control.color = color
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(control)
	return control


func caption(text: String, at: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.position = at
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(label)
	return label


func button_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	return style


func _capture() -> void:
	var folder := ProjectSettings.globalize_path(CAPTURE_PATH)
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		push_error("D4 cat screenshot folder could not be created: " + folder)
		get_tree().quit(1)
		return
	# FPS 计数器需要经过一个完整的采样周期。
	await get_tree().create_timer(1.3).timeout
	for sample in [
		["01-idle-light-outline", Rig.Motion.IDLE, 0, true, true],
		["02-attack-dark-outline", Rig.Motion.ATTACK, 12, false, true],
		["03-idle-light-no-outline", Rig.Motion.IDLE, 0, true, false],
	]:
		_switch_motion(sample[1])
		_set_light(sample[3])
		_set_outline(sample[4])
		_refresh_buttons()
		for i in sample[2]:
			warm.step()
			silver.step()
		place_actors()
		_update_metrics()
		# 等两次绘制完成，让依赖的角色与房间视口都刷新。
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var shot := get_viewport().get_texture().get_image()
		var path := folder.path_join(sample[0] + ".png")
		if shot.save_png(path) != OK:
			push_error("D4 cat screenshot failed: " + path)
			get_tree().quit(1)
			return
		print("D4 screenshot %s %s" % [shot.get_size(), path])
	get_tree().quit()
