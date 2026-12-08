class_name TouchSettings
extends Control

signal preferences_changed
signal menu_toggled

const PREFERENCES_PATH := "user://touch_settings.cfg"
const NO_TOUCH := -1

var direction_buttons := false
var fixed_jump_height := false
var _preferences_path := PREFERENCES_PATH
var _touch_index := NO_TOUCH
var _pressed_button: Button

@onready var _open_button: Button = $Open
@onready var _menu: Panel = $Menu
@onready var _layout_button: Button = $Menu/Layout
@onready var _jump_button: Button = $Menu/Jump
@onready var _close_button: Button = $Menu/Done


func _ready() -> void:
	UiFont.apply_tree(self)
	UiFont.apply_emphasis($Menu/Title)
	_open_button.pressed.connect(_set_menu_open.bind(true))
	_close_button.pressed.connect(_set_menu_open.bind(false))
	_layout_button.pressed.connect(_toggle_layout)
	_jump_button.pressed.connect(_toggle_jump)
	load_preferences()


func load_preferences(path: String = PREFERENCES_PATH) -> void:
	_preferences_path = path
	var config := ConfigFile.new()
	direction_buttons = false
	fixed_jump_height = false
	if config.load(_preferences_path) == OK:
		var stored_layout: Variant = config.get_value("controls", "direction_buttons", false)
		var stored_height: Variant = config.get_value("controls", "fixed_jump_height", false)
		direction_buttons = stored_layout is bool and stored_layout
		fixed_jump_height = stored_height is bool and stored_height
	_refresh_labels()
	preferences_changed.emit()


func _save_preferences() -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "direction_buttons", direction_buttons)
	config.set_value("controls", "fixed_jump_height", fixed_jump_height)
	var error := config.save(_preferences_path)
	if error != OK:
		push_warning("Could not save touch preferences: %s" % error_string(error))
	_refresh_labels()
	preferences_changed.emit()


func _refresh_labels() -> void:
	_layout_button.text = "Layout   " + ("Direction buttons" if direction_buttons else "Joystick")
	_jump_button.text = "Jump height   " + ("Fixed" if fixed_jump_height else "Variable")


func _toggle_layout() -> void:
	direction_buttons = not direction_buttons
	_save_preferences()


func _toggle_jump() -> void:
	fixed_jump_height = not fixed_jump_height
	_save_preferences()


func is_menu_open() -> bool:
	return _menu.visible


func close_menu() -> void:
	reset_touch()
	_set_menu_open(false)


func _set_menu_open(open: bool) -> void:
	if _menu.visible == open:
		return
	_menu.visible = open
	_open_button.visible = not open
	menu_toggled.emit()


func reset_touch() -> void:
	_touch_index = NO_TOUCH
	_pressed_button = null


## 触屏不模拟鼠标。只有在同一按钮内按下并松开才执行操作。
func handle_touch(event: InputEvent, point: Vector2) -> bool:
	var modal := is_menu_open()
	if _touch_index != NO_TOUCH:
		if event.index == _touch_index:
			if _pressed_button != null and not _pressed_button.get_global_rect().has_point(point):
				_pressed_button = null
			if event is InputEventScreenTouch and (event.canceled or not event.pressed):
				var target := _pressed_button
				reset_touch()
				if target != null and not event.canceled:
					target.pressed.emit()
		return true
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		var targets := [_layout_button, _jump_button, _close_button] if modal else [_open_button]
		for button: Button in targets:
			if button.get_global_rect().has_point(point):
				_touch_index = event.index
				_pressed_button = button
				return true
	return modal
