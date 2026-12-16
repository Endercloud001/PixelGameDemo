class_name TouchSettings
extends Control

signal preferences_changed
signal menu_toggled
signal codex_requested

const Themes = preload("res://scripts/ui/ui_theme_catalog.gd")
const DEFAULTS := {
	"direction_buttons": false, "fixed_jump_height": false, "aim_mode": "cone_60",
	"ui_theme": Themes.DEFAULT, "music_volume": 0.8, "sfx_volume": 0.8,
	"dynamic_joystick": false, "button_opacity": 0.85, "haptics_enabled": true,
}

var ui_theme := Themes.DEFAULT
var music_volume := 0.8
var sfx_volume := 0.8
var dynamic_joystick := false
var button_opacity := 0.85
var haptics_enabled := true
var _slider: HSlider
var _codex: CodexView
var _from_title := false

const PREFERENCES_PATH := "user://touch_settings.cfg"
const NO_TOUCH := -1
const CONE_60 := "cone_60"
const OMNI := "omni"

var aim_mode := CONE_60

var direction_buttons := false
var fixed_jump_height := false
var _preferences_path := PREFERENCES_PATH
var _touch_index := NO_TOUCH
var _pressed_button: Button

@onready var _open_button: Button = $Open
@onready var _menu: Panel = $Menu
@onready var _layout_button: Button = $Menu/Layout
@onready var _jump_button: Button = $Menu/Jump
@onready var _aim_button: Button = $Menu/Aim
@onready var _close_button: Button = $Menu/Done


func _ready() -> void:
	UiFont.apply_tree(self)
	$Menu/Theme.pressed.connect(_cycle_theme)
	$Menu/Codex.pressed.connect(func(): codex_requested.emit())
	$Menu/Dynamic.pressed.connect(_toggle.bind("dynamic_joystick"))
	$Menu/Haptics.pressed.connect(_toggle.bind("haptics_enabled"))
	$Menu/Music.value_changed.connect(_adjust.bind("music_volume"))
	$Menu/Sfx.value_changed.connect(_adjust.bind("sfx_volume"))
	$Menu/Opacity.value_changed.connect(_adjust.bind("button_opacity"))
	_open_button.pressed.connect(_set_menu_open.bind(true))
	_close_button.pressed.connect(_set_menu_open.bind(false))
	_layout_button.pressed.connect(_toggle.bind("direction_buttons"))
	_jump_button.pressed.connect(_toggle.bind("fixed_jump_height"))
	_aim_button.pressed.connect(_toggle_aim)
	load_preferences()


func load_preferences(path: String = PREFERENCES_PATH) -> void:
	_preferences_path = path
	var config := ConfigFile.new()
	config.load(path)
	for key: String in DEFAULTS:
		var value: Variant = config.get_value("controls", key, DEFAULTS[key])
		if DEFAULTS[key] is float:
			if (value is int or value is float) and is_finite(value):
				value = clampf(value, 0.3 if key == "button_opacity" else 0.0, 1.0)
			else:
				value = DEFAULTS[key]
		elif typeof(value) != typeof(DEFAULTS[key]):
			value = DEFAULTS[key]
		set(key, value)
	if aim_mode != OMNI:
		aim_mode = CONE_60
	if ui_theme not in Themes.IDS:
		ui_theme = Themes.DEFAULT
	Themes.apply_theme(self, ui_theme)
	_apply_volume("Music", music_volume)
	_apply_volume("SFX", sfx_volume)
	_refresh_labels()
	preferences_changed.emit()


func _apply_theme() -> void:
	Themes.apply_theme(self, ui_theme)


func _cycle_theme() -> void:
	ui_theme = Themes.IDS[(Themes.IDS.find(ui_theme) + 1) % Themes.IDS.size()]
	_apply_theme()
	_save_preferences()


func _toggle(key: String) -> void:
	set(key, not get(key))
	_save_preferences()


func _adjust(value: float, key: String) -> void:
	set(key, value)
	if key != "button_opacity":
		_apply_volume("Music" if key == "music_volume" else "SFX", value)
	_save_preferences()


func _apply_volume(bus_name: String, value: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		index = AudioServer.bus_count
		AudioServer.add_bus()
		AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_mute(index, value == 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))


func trigger_haptic(duration_ms: int) -> void:
	if haptics_enabled and OS.get_name() == "Android" and duration_ms > 0:
		Input.vibrate_handheld(duration_ms)


func _save_preferences() -> void:
	var config := ConfigFile.new()
	for key: String in DEFAULTS:
		config.set_value("controls", key, get(key))
	var error := config.save(_preferences_path)
	if error != OK:
		push_warning("Could not save touch preferences: %s" % error_string(error))
	_refresh_labels()
	preferences_changed.emit()


func _refresh_labels() -> void:
	$Menu/Theme.text = "UI 风格   " + Themes.NAMES[Themes.IDS.find(ui_theme)]
	$Menu/Dynamic.text = "摇杆   " + ("动态跟随" if dynamic_joystick else "固定")
	$Menu/Haptics.text = "轻量震动   " + ("开" if haptics_enabled else "关")
	$Menu/MusicLabel.text = "音乐音量   %d%%" % roundi(music_volume * 100)
	$Menu/SfxLabel.text = "音效音量   %d%%" % roundi(sfx_volume * 100)
	$Menu/OpacityLabel.text = "按键透明度   %d%%" % roundi(button_opacity * 100)
	$Menu/Music.set_value_no_signal(music_volume)
	$Menu/Sfx.set_value_no_signal(sfx_volume)
	$Menu/Opacity.set_value_no_signal(button_opacity)
	_layout_button.text = "触屏布局   " + ("方向键" if direction_buttons else "摇杆")
	_jump_button.text = "跳跃高度   " + ("固定" if fixed_jump_height else "可变")
	_aim_button.text = "自动瞄准   " + ("全向" if aim_mode == OMNI else "前方 60 度")


func _toggle_aim() -> void:
	aim_mode = OMNI if aim_mode == CONE_60 else CONE_60
	_save_preferences()


func bind_codex(store: SettlementCoordinator, from_title := false) -> void:
	_from_title = from_title
	codex_requested.connect(_open_codex.bind(store))


func _open_codex(store: SettlementCoordinator) -> void:
	if _codex == null:
		_codex = CodexView.new()
		add_child(_codex)
		_codex.closed.connect(func():
			_menu.show()
			$Menu/Codex.grab_focus()
		)
	_codex.open(store.read_meta())
	if _codex.visible:
		_menu.hide()


func _input(event: InputEvent) -> void:
	# 战斗内由 TouchControls 转换坐标并分发设置输入。
	if not _from_title or not is_visible_in_tree() or not _menu.visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close_menu()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		if handle_touch(event, get_canvas_transform().affine_inverse() * event.position):
			get_viewport().set_input_as_handled()


func is_menu_open() -> bool:
	return _menu.visible or (_codex != null and _codex.visible)


func open_menu() -> void:
	_set_menu_open(true)
	if is_visible_in_tree():
		_layout_button.grab_focus()


func close_menu() -> void:
	if _codex != null and _codex.visible:
		_codex.close()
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
	_slider = null


func blocks_mouse_attack(point: Vector2) -> bool:
	return visible and (is_menu_open() or (_open_button.visible and _open_button.get_global_rect().has_point(point)))


## 触屏不模拟鼠标。只有在同一按钮内按下并松开才执行操作。
func handle_touch(event: InputEvent, point: Vector2) -> bool:
	var modal := is_menu_open()
	if _touch_index != NO_TOUCH:
		if event.index == _touch_index:
			if _slider != null and event is InputEventScreenDrag:
				_slide(point)
			if _pressed_button != null and not _pressed_button.get_global_rect().has_point(point):
				_pressed_button = null
			if event is InputEventScreenTouch and (event.canceled or not event.pressed):
				var target := _pressed_button
				reset_touch()
				if target != null and not event.canceled:
					target.pressed.emit()
		return true
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		var targets: Array = _menu.get_children() if modal else [_open_button]
		for control: Control in targets:
			if not control.visible or not control.get_global_rect().has_point(point):
				continue
			if control is HSlider:
				_slider = control
				_slide(point)
			elif control is Button:
				_pressed_button = control
			else:
				continue
			_touch_index = event.index
			return true
	return modal


func _slide(point: Vector2) -> void:
	_slider.ratio = clampf((point.x - _slider.global_position.x) / _slider.size.x, 0.0, 1.0)
