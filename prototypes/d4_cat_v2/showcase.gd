extends Node2D

const ART := preload("res://prototypes/d4_cat_v2/neko_96.png")
const MotionBank := preload("res://prototypes/d4_cat_v2/cat_motion.gd")
const CHARCOAL := Color("#2B2B2D")
const PARCHMENT := Color("#D4BAA3")
const CAPTURE_DIR := "res://reports/d4-cat-v2-motion"
const ACTION_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8]
const ACTION_LABELS := ["1 待机", "2 奔跑", "3 急停", "4 挥剑", "5 跳跃", "6 落地", "7 受击", "8 击退"]

@onready var backdrop: ColorRect = $Backdrop
@onready var background_button: Button = $BackgroundButton
@onready var _views: Array[Sprite2D] = [$FullView, $MediumView, $NativeView]
@onready var _motion := MotionBank.new(ART)
var _buttons: Array[Button] = []
var _action := MotionBank.Motion.IDLE
var _tick := 0
var _paused := false
var _slow_mo := false
var _motion_preview := false
var _sub_tick := 0
var _status_label: Label
var _ground_line: ColorRect
var _full_base_pos: Vector2


func _ready() -> void:
	background_button.toggled.connect(set_light_background)
	_full_base_pos = $FullView.position
	# 稍微上移 1× 预览，为右下角 2×4 动作按钮区留出舒适空间（保持整数像素对齐）
	$NativeView.position = Vector2(457, 192)
	$NativeLabel.position = Vector2(359, 220)

	# 3× 主预览增加地面基线参考，便于对照起跳/下落/落地与脚底接触关系。
	_ground_line = ColorRect.new()
	_ground_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ground_line.position = Vector2(36, _full_base_pos.y + 86 * 3)
	_ground_line.size = Vector2(268, 1)
	_ground_line.color = Color(0.75, 0.62, 0.54, 0.45)
	add_child(_ground_line)
	move_child(_ground_line, $FullView.get_index())

	# 顶部状态栏：帧号、进度、倍速与位移预览开关
	_status_label = Label.new()
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_label.position = Vector2(256, 15)
	_status_label.add_theme_color_override("font_color", Color(0.80, 0.72, 0.67, 1.0))
	_status_label.add_theme_font_size_override("font_size", 12)
	add_child(_status_label)
	$PauseHint.text = "空格暂停 · S慢放 · M位移"
	$PauseHint.position = Vector2(368, 15)

	# 2×4 动作切换按钮网格
	for i in ACTION_LABELS.size():
		var col := i % 4
		var row := i / 4
		var button := Button.new()
		button.text = ACTION_LABELS[i]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.position = Vector2(330 + col * 74, 276 + row * 38)
		button.custom_minimum_size = Vector2(70, 32)
		button.pressed.connect(select_action.bind(i))
		add_child(button)
		_buttons.append(button)
	select_action(MotionBank.Motion.IDLE)
	if "--capture" in OS.get_cmdline_user_args():
		set_physics_process(false)
		_capture()


func select_action(action: MotionBank.Motion) -> void:
	_action = action
	_tick = 0
	_sub_tick = 0
	for i in _buttons.size():
		_buttons[i].set_pressed_no_signal(i == action)
	_show_frame()


func _physics_process(_delta: float) -> void:
	if _paused:
		return
	if _slow_mo:
		_sub_tick += 1
		if _sub_tick % 2 != 0:
			return
	_tick += 1
	if _tick >= MotionBank.duration(_action):
		if _action >= MotionBank.Motion.STOP:
			select_action(MotionBank.Motion.IDLE)
			return
		_tick = 0
	_show_frame()


func _preview_offset() -> Vector2:
	if not _motion_preview:
		return Vector2.ZERO
	var total := maxf(1.0, float(MotionBank.duration(_action)))
	var p := clampf(float(_tick) / total, 0.0, 1.0)
	match _action:
		MotionBank.Motion.JUMP:
			# 起跳抛物线 + 二段跳再拔高 + 落回地面
			if _tick < 3:
				return Vector2.ZERO
			elif _tick < 10:
				var u := float(_tick - 3) / 7.0
				return Vector2(0, roundf(-sin(u * PI * 0.5) * 30.0))
			elif _tick < 16:
				var u := float(_tick - 10) / 6.0
				return Vector2(0, roundf(-30.0 - sin(u * PI * 0.5) * 21.0))
			elif _tick < 24:
				var u := float(_tick - 16) / 8.0
				return Vector2(0, roundf(-51.0 * (1.0 - u * u)))
			return Vector2.ZERO
		MotionBank.Motion.LAND:
			if _tick < 4:
				var u := float(_tick) / 4.0
				return Vector2(0, roundf(-24.0 * (1.0 - u)))
			return Vector2.ZERO
		MotionBank.Motion.HURT:
			return Vector2(roundf(-sin(p * PI) * 12.0), 0)
		MotionBank.Motion.KNOCKBACK:
			if _tick < 13:
				var u := float(_tick) / 13.0
				return Vector2(roundf(-u * 30.0), roundf(-sin(u * PI) * 24.0))
			elif _tick < 19:
				var u := float(_tick - 13) / 6.0
				return Vector2(roundf(-30.0 - u * 9.0), 0)
			else:
				var u := float(_tick - 19) / 5.0
				return Vector2(roundf(-39.0 * (1.0 - u)), 0)
		_:
			return Vector2.ZERO


func _show_frame() -> void:
	var frame_idx := MotionBank.frame_at(_action, _tick)
	var texture := _motion.frames[frame_idx]
	for view: Sprite2D in _views:
		if view.texture != texture:
			view.texture = texture
	$FullView.position = _full_base_pos + _preview_offset()
	if _status_label != null:
		var total := MotionBank.duration(_action)
		var speed_text := "0.5×" if _slow_mo else "1×"
		var move_text := " · 轨迹" if _motion_preview else ""
		_status_label.text = "F%02d · %02d/%02dt · %s%s" % [frame_idx, _tick, total, speed_text, move_text]


func set_light_background(enabled: bool) -> void:
	backdrop.color = PARCHMENT if enabled else CHARCOAL
	background_button.text = "恢复炭灰底" if enabled else "查看浅底"
	var scale_ink := Color("#493A3C") if enabled else Color("#CCB8AB")
	for label: Label in [$LargeLabel, $MediumLabel, $NativeLabel]:
		label.add_theme_color_override("font_color", scale_ink)
	if _ground_line != null:
		_ground_line.color = Color(0.35, 0.28, 0.25, 0.45) if enabled else Color(0.75, 0.62, 0.54, 0.45)


func _step_tick(delta: int) -> void:
	var total := MotionBank.duration(_action)
	_tick = posmod(_tick + delta, total)
	_show_frame()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var action := ACTION_KEYS.find(event.keycode)
		if action >= 0:
			select_action(action as MotionBank.Motion)
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_SPACE:
			_paused = not _paused
			$PauseHint.text = "空格继续 · ←/→单帧" if _paused else "空格暂停 · S慢放 · M位移"
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_S:
			_slow_mo = not _slow_mo
			_sub_tick = 0
			_show_frame()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_M:
			_motion_preview = not _motion_preview
			_show_frame()
			get_viewport().set_input_as_handled()
		elif _paused and (event.keycode == KEY_RIGHT or event.keycode == KEY_D):
			_step_tick(1)
			get_viewport().set_input_as_handled()
		elif _paused and (event.keycode == KEY_LEFT or event.keycode == KEY_A):
			_step_tick(-1)
			get_viewport().set_input_as_handled()
	if event is InputEventScreenTouch and event.pressed:
		if background_button.get_global_rect().has_point(event.position):
			background_button.button_pressed = not background_button.button_pressed
			get_viewport().set_input_as_handled()
		for i in _buttons.size():
			if _buttons[i].get_global_rect().has_point(event.position):
				select_action(i as MotionBank.Motion)
				get_viewport().set_input_as_handled()
				return


func _capture() -> void:
	var directory := ProjectSettings.globalize_path(CAPTURE_DIR)
	var result := DirAccess.make_dir_recursive_absolute(directory)
	if result != OK:
		push_error("Screenshot folder: " + error_string(result))
		get_tree().quit(1)
		return
	for sample in [
		["01-idle.png", MotionBank.Motion.IDLE, 0],
		["02-run.png", MotionBank.Motion.RUN, 14],
		["03-stop.png", MotionBank.Motion.STOP, 0],
		["04-attack.png", MotionBank.Motion.ATTACK, 8],
		["05-jump-double.png", MotionBank.Motion.JUMP, 10],
		["06-land-squash.png", MotionBank.Motion.LAND, 4],
		["07-hurt-flinch.png", MotionBank.Motion.HURT, 0],
		["08-knockback-air.png", MotionBank.Motion.KNOCKBACK, 5],
	]:
		select_action(sample[1])
		_tick = sample[2]
		_show_frame()
		await RenderingServer.frame_post_draw
		var name: String = sample[0]
		result = get_viewport().get_texture().get_image().save_png(directory.path_join(name))
		if result != OK:
			push_error("Screenshot " + name + ": " + error_string(result))
			get_tree().quit(1)
			return
		print("NEKO screenshot ", directory.path_join(name))
	get_tree().quit()
