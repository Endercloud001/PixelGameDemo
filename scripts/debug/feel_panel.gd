class_name FeelPanel
extends CanvasLayer

const PRESET_PATH := "user://feel_parameters.json"
const HOLD_MSEC := 600
const TOUCH_TARGET := Vector2(68, 56)

var _room: BattleRoom
var _touch_controls: TouchControls
var _overlay: HitboxOverlay
var _fields: Array
var _index := 0
var _name_label := Label.new()
var _value := LineEdit.new()
var _status := Label.new()
var _message := Label.new()
var _pause_button: Button
var _resume_button: Button
var _touch_targets: Dictionary = {}
var _tap_target: Control
var _tap_index := TouchControls.NO_TOUCH
var _multi_touch := false
var _hold_started_at := -1
var _hold_blocked := false


func setup(room: BattleRoom, touch_controls: TouchControls, overlay: HitboxOverlay) -> void:
	_room = room
	_touch_controls = touch_controls
	_overlay = overlay
	_fields = room.parameters.snapshot().keys()
	layer = 20
	var background := ColorRect.new()
	background.color = Color("#171c29bd")
	background.name = "Background"
	background.size = Vector2(640, 360)
	add_child(background)
	var column := VBoxContainer.new()
	column.name = "Content"
	column.position = Vector2(12, 6)
	column.size.x = 616
	column.theme = Theme.new()
	column.theme.default_font = UiFont.FONT
	column.theme.default_font_size = UiFont.SIZE_NORMAL
	column.add_theme_constant_override("separation", 4)
	background.add_child(column)
	UiFont.apply_emphasis(_name_label)
	column.add_child(_name_label)
	var controls := HBoxContainer.new()
	column.add_child(controls)
	_button(controls, "<", select_relative.bind(-1))
	_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_value.custom_minimum_size.y = TOUCH_TARGET.y
	controls.add_child(_value)
	_value.text_submitted.connect(_submit)
	_touch_targets[_value] = _edit_by_touch
	_button(controls, "Apply", _apply)
	_button(controls, ">", select_relative.bind(1))
	_status.add_theme_constant_override("line_spacing", 2)
	column.add_child(_status)
	var files := HBoxContainer.new()
	column.add_child(files)
	_button(files, "Save F5", save_preset)
	_button(files, "Load F9", load_preset)
	_button(files, "Boxes F2", _overlay.toggle)
	_button(files, "Close F1", close)
	var simulation := HBoxContainer.new()
	column.add_child(simulation)
	_pause_button = _button(simulation, "Pause F3", _room.pause_or_step)
	_resume_button = _button(simulation, "Resume", _room.resume_debug_run)
	_button(simulation, "Reset R", _room.request_room_reset)
	_message.text = "PgUp / PgDn: field    Tap value to edit"
	column.add_child(_message)
	close()
	_touch_controls.touch_input.connect(_on_touch_input)
	_room.get_player().input_source_changed.connect(_sync_mouse_attack)
	visibility_changed.connect(_on_visibility_changed)


func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = TOUCH_TARGET
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(button)
	button.pressed.connect(callback)
	_touch_targets[button] = button.pressed.emit
	return button


func open() -> void:
	show()
	_show_field()
	_value.grab_focus()
	_value.select_all()
	_refresh_readings()


func close() -> void:
	_value.release_focus()
	hide()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func select_relative(direction: int) -> void:
	_index = wrapi(_index + direction, 0, _fields.size())
	_show_field()
	_value.grab_focus()
	_value.select_all()


func _show_field() -> void:
	var key: String = _fields[_index]
	_name_label.text = "%d/%d  %s" % [_index + 1, _fields.size(), key]
	_value.text = str(_room.parameters.read(key))


func _submit(_text: String) -> void:
	_apply()


func _apply() -> void:
	if not _value.text.is_valid_float() or not _room.parameters.edit(_fields[_index], _value.text.to_float()):
		_message.text = "Invalid value"
		return
	_message.text = "Applied"
	_show_field()


func export_json() -> String:
	return JSON.stringify(_room.parameters.snapshot(), "  ", true, true)


func import_json(source: String) -> bool:
	var parser := JSON.new()
	if parser.parse(source) != OK or not parser.data is Dictionary:
		return false
	var ok := _room.parameters.restore(parser.data)
	if ok:
		_show_field()
	return ok


func save_preset() -> void:
	var file := FileAccess.open(PRESET_PATH, FileAccess.WRITE)
	if file == null:
		_message.text = "Save failed"
		return
	file.store_string(export_json())
	file.flush()
	_message.text = "Saved to " + PRESET_PATH if file.get_error() == OK else "Save failed"


func load_preset() -> void:
	var file := FileAccess.open(PRESET_PATH, FileAccess.READ)
	if file and import_json(file.get_as_text()):
		_message.text = "Loaded " + PRESET_PATH
	else:
		_message.text = "Invalid or missing preset"


func _input(event: InputEvent) -> void:
	var source := _room.get_player().get_input_source() as DeviceInputSource
	if source != null and event.is_action_released("attack_mouse"):
		source.mouse_attack_requires_release = false
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F1: toggle()
		KEY_F3: _room.pause_or_step()
		KEY_R: _room.request_room_reset()
		_:
			if event.is_action_pressed(HitboxOverlay.TOGGLE_ACTION):
				_overlay.toggle()
			elif visible:
				match event.keycode:
					KEY_PAGEUP: select_relative(-1)
					KEY_PAGEDOWN: select_relative(1)
					KEY_F5: save_preset()
					KEY_F9: load_preset()
					KEY_ESCAPE: close()
					_: return
			else:
				return
	get_viewport().set_input_as_handled()


func _on_visibility_changed() -> void:
	_clear_tap()
	_sync_touch_controls()
	_sync_mouse_attack(_room.get_player().get_input_source())


func _sync_mouse_attack(input: InputSource) -> void:
	var source := input as DeviceInputSource
	if source != null:
		source.mouse_attack_enabled = not visible
		source.mouse_attack_requires_release = Input.is_action_pressed("attack_mouse")


func _sync_touch_controls() -> void:
	_touch_controls.set_gameplay_enabled(not visible and not _hold_blocked)


func _on_touch_input(event: InputEvent) -> void:
	var count := _touch_controls.get_active_touch_count()
	var inside := get_viewport().get_visible_rect().has_point(event.position)
	var panel_was_visible := visible
	if count != 3 or (event is InputEventScreenTouch and (event.canceled or not event.pressed)):
		_hold_started_at = -1
	if event is InputEventScreenDrag and not inside:
		_hold_blocked = true
	if count == 3 and _hold_started_at < 0 and not _hold_blocked:
		_hold_started_at = Time.get_ticks_msec()
	if count > 1:
		_multi_touch = true
		_clear_tap()
	elif panel_was_visible and not _multi_touch and not _hold_blocked:
		_handle_tap(event, inside)
	if count == 0:
		_reset_touch_gesture()
	if panel_was_visible:
		get_viewport().set_input_as_handled()


func _handle_tap(event: InputEvent, inside: bool) -> void:
	var point: Vector2 = get_final_transform().affine_inverse() * event.position
	if event is InputEventScreenDrag:
		if event.index == _tap_index and not _tap_target.get_global_rect().has_point(point):
			_clear_tap()
		return
	if event.canceled or not inside:
		_clear_tap()
	elif event.pressed:
		for target: Control in _touch_targets:
			if target.get_global_rect().has_point(point):
				_tap_target = target
				_tap_index = event.index
				break
	elif event.index == _tap_index:
		var target := _tap_target
		_clear_tap()
		if target.get_global_rect().has_point(point) and not (target is Button and target.disabled):
			if target != _value:
				_value.release_focus()
			_touch_targets[target].call()


func _clear_tap() -> void:
	_tap_target = null
	_tap_index = TouchControls.NO_TOUCH


func _edit_by_touch() -> void:
	_value.grab_focus()
	_value.select_all()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_show(_value.text, _value.get_global_rect(),
				DisplayServer.KEYBOARD_TYPE_DEFAULT, -1, 0, _value.text.length())


func _reset_touch_gesture() -> void:
	_hold_started_at = -1
	_hold_blocked = false
	_multi_touch = false
	_clear_tap()
	_sync_touch_controls()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			if _touch_controls != null:
				_reset_touch_gesture()


func _process(_delta: float) -> void:
	if not _hold_blocked and _hold_started_at >= 0 and Time.get_ticks_msec() - _hold_started_at >= HOLD_MSEC:
		_hold_blocked = true
		toggle()
	if visible:
		_refresh_readings()


func _refresh_readings() -> void:
	var paused := _room.is_debug_paused()
	_pause_button.text = "Step F3" if paused else "Pause F3"
	_resume_button.disabled = not paused
	var player := _room.get_player()
	var windows := player.get_window_readings()
	var pools := _room.get_pool_stats()
	_status.text = "Velocity %.1f, %.1f   Ground %s   Hit stop %d\nCoyote %s   Jump buffer %s   Attack buffer %s" % [
		player.velocity.x, player.velocity.y, player.is_grounded(),
		_room.get_hit_stop_remaining_ticks(), windows.coyote, windows.jump, windows.attack]
	var counts := PackedStringArray()
	for key in ["enemy", "hit_burst", "damage_number"]:
		counts.append("%s %d/%d" % [key, pools[key].active, pools[key].peak])
	_status.text += "\nAct/peak   " + "   ".join(counts)
