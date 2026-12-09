class_name ContractConflictDialog
extends Control

var _message: Label
var _cancel: Button
var _accepted: Callable
var _previous_focus: Control


func _ready() -> void:
	size = Vector2(640, 360)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.size = size
	shade.color = Color(0.05, 0.04, 0.07, 0.88)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var panel := ColorRect.new()
	panel.position = Vector2(100, 90)
	panel.size = Vector2(440, 180)
	panel.color = Color(0.16, 0.14, 0.21)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	_message = Label.new()
	_message.name = "Message"
	_message.position = Vector2(16, 12)
	_message.size = Vector2(408, 102)
	_message.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_message)
	_cancel = _button(panel, "Cancel", "取消", 26, dismiss)
	var accept := _button(panel, "Confirm", "确认", 230, confirm)
	for button: Button in [_cancel, accept]:
		var neighbor := button.get_path_to(accept if button == _cancel else _cancel)
		button.focus_neighbor_left = neighbor
		button.focus_neighbor_right = neighbor
		button.focus_neighbor_top = neighbor
		button.focus_neighbor_bottom = neighbor
		button.focus_next = neighbor
		button.focus_previous = neighbor
	UiFont.apply_tree(self)
	hide()


func prompt(lost: Array[String], accepted: Callable) -> void:
	_previous_focus = get_viewport().gui_get_focus_owner()
	_message.text = "构筑冲突\n快速射击禁用蓄力，以下契约无法触发：\n%s" % "、".join(lost)
	_accepted = accepted
	show()
	_cancel.grab_focus()


func dismiss() -> void:
	_accepted = Callable()
	hide()
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	_previous_focus = null


func confirm() -> void:
	if not visible:
		return
	var accepted := _accepted
	dismiss()
	accepted.call()


func get_message() -> String:
	return _message.text


func _button(panel: Control, button_name: String, text: String, left: int, action: Callable) -> Button:
	var button := Button.new()
	button.name = button_name
	button.text = text
	button.position = Vector2(left, 120)
	button.size = Vector2(184, 42)
	button.pressed.connect(action)
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventScreenTouch and event.pressed and not button.disabled:
			button.accept_event()
			action.call()
	)
	panel.add_child(button)
	return button


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		dismiss()
