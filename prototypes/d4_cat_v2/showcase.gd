extends Node2D

const ART := preload("res://prototypes/d4_cat_v2/neko_96.png")
const MotionBank := preload("res://prototypes/d4_cat_v2/cat_motion.gd")
const CHARCOAL := Color("#2B2B2D")
const PARCHMENT := Color("#D4BAA3")
const CAPTURE_DIR := "res://reports/d4-cat-v2-motion"
const ACTION_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4]
const ACTION_LABELS := ["1 待机", "2 奔跑", "3 急停", "4 挥剑"]

@onready var backdrop: ColorRect = $Backdrop
@onready var background_button: Button = $BackgroundButton
@onready var _views: Array[Sprite2D] = [$FullView, $MediumView, $NativeView]
@onready var _motion := MotionBank.new(ART)
var _buttons: Array[Button] = []
var _action := MotionBank.Motion.IDLE
var _tick := 0
var _paused := false


func _ready() -> void:
	background_button.toggled.connect(set_light_background)
	for i in ACTION_LABELS.size():
		var button := Button.new()
		button.text = ACTION_LABELS[i]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.position = Vector2(330 + i * 74, 316)
		button.custom_minimum_size = Vector2(70, 34)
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
	for i in _buttons.size():
		_buttons[i].set_pressed_no_signal(i == action)
	_show_frame()


func _physics_process(_delta: float) -> void:
	if _paused:
		return
	_tick += 1
	if _tick >= MotionBank.duration(_action):
		if _action >= MotionBank.Motion.STOP:
			select_action(MotionBank.Motion.IDLE)
			return
		_tick = 0
	_show_frame()


func _show_frame() -> void:
	var texture := _motion.frames[MotionBank.frame_at(_action, _tick)]
	for view: Sprite2D in _views:
		if view.texture != texture:
			view.texture = texture


func set_light_background(enabled: bool) -> void:
	backdrop.color = PARCHMENT if enabled else CHARCOAL
	background_button.text = "恢复炭灰底" if enabled else "查看浅底"
	var scale_ink := Color("#493A3C") if enabled else Color("#CCB8AB")
	for label: Label in [$LargeLabel, $MediumLabel, $NativeLabel]:
		label.add_theme_color_override("font_color", scale_ink)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var action := ACTION_KEYS.find(event.keycode)
		if action >= 0:
			select_action(action as MotionBank.Motion)
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_SPACE:
			_paused = not _paused
			$PauseHint.text = "空格继续" if _paused else "空格暂停"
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
		["04-attack.png", MotionBank.Motion.ATTACK, 14],
		["05-run-other-step.png", MotionBank.Motion.RUN, 0],
		["06-attack-windup.png", MotionBank.Motion.ATTACK, 0],
		["07-attack-follow-through.png", MotionBank.Motion.ATTACK, 20],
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
