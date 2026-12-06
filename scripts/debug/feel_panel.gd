class_name FeelPanel
extends CanvasLayer

const PRESET_PATH := "user://feel_parameters.json"

var _room: BattleRoom
var _fields: Array
var _index := 0
var _name_label := Label.new()
var _value := LineEdit.new()
var _status := Label.new()
var _message := Label.new()


func setup(room: BattleRoom) -> void:
	_room = room
	_fields = room.parameters.snapshot().keys()
	layer = 20
	var background := ColorRect.new()
	background.color = Color("#171c29f5")
	background.name = "Background"
	background.size = Vector2(320, 180)
	add_child(background)
	var column := VBoxContainer.new()
	column.name = "Content"
	column.position = Vector2(6, 3)
	column.size.x = 308
	column.theme = Theme.new()
	column.theme.default_font_size = 10
	column.add_theme_constant_override("separation", 2)
	background.add_child(column)
	column.add_child(_name_label)
	var controls := HBoxContainer.new()
	column.add_child(controls)
	_button(controls, "<", select_relative.bind(-1))
	_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(_value)
	_value.text_submitted.connect(_submit)
	_button(controls, "Apply", _apply)
	_button(controls, ">", select_relative.bind(1))
	column.add_child(_status)
	var files := HBoxContainer.new()
	column.add_child(files)
	_button(files, "Save F5", save_preset)
	_button(files, "Load F9", load_preset)
	_button(files, "Close F1", close)
	_message.text = "PgUp / PgDn: field    Enter: apply"
	column.add_child(_message)
	close()


func _button(parent: Control, caption: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = caption
	parent.add_child(button)
	button.pressed.connect(callback)


func open() -> void:
	show()
	_show_field()
	_value.grab_focus()
	_value.select_all()
	_process(0)
	set_process(true)


func close() -> void:
	_value.release_focus()
	hide()
	set_process(false)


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
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_F1:
		toggle()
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


func _process(_delta: float) -> void:
	var player := _room.get_player()
	var windows := player.get_window_readings()
	var pools := _room.get_pool_stats()
	_status.text = "Velocity %.1f, %.1f   Ground %s\nCoyote %s   Jump buffer %s   Attack buffer %s\nHit stop %d   |   Pools active / peak" % [
		player.velocity.x, player.velocity.y, player.is_on_floor(),
		windows.coyote, windows.jump, windows.attack, _room.get_hit_stop_remaining_ticks()]
	var counts := PackedStringArray()
	for key in ["enemy", "hit_burst", "damage_number"]:
		counts.append("%s %d/%d" % [key, pools[key].active, pools[key].peak])
	_status.text += "\n" + "   ".join(counts)
