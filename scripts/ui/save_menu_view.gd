class_name SaveMenuView
extends CanvasLayer

const INPUT_GRACE_TICKS := 8
const NORMAL_FRAME_COLOR := Color(0.1, 0.09, 0.13, 1)
const FOCUS_FRAME_COLOR := Color(1.0, 0.95, 0.55, 1)
const PRIMARY_FILL := Color(0.24, 0.48, 0.34, 1)
const SECONDARY_FILL := Color(0.3, 0.42, 0.62, 1)

var _input_grace_ticks := 0


func arm_input_grace() -> void:
	_input_grace_ticks = INPUT_GRACE_TICKS


func _physics_process(_delta: float) -> void:
	if _input_grace_ticks > 0:
		_input_grace_ticks -= 1


func _panel(parent: Node, node_name: String, rect: Rect2, color: Color) -> ColorRect:
	var panel := ColorRect.new()
	panel.name = node_name
	panel.position = rect.position
	panel.size = rect.size
	panel.color = color
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	return panel


func _label(parent: Node, node_name: String, rect: Rect2, text: String = "") -> Label:
	var label := Label.new()
	label.name = node_name
	label.position = rect.position
	label.size = rect.size
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _button(
	parent: Node, node_name: String, rect: Rect2, text: String,
	action: Callable, fill_color: Color = PRIMARY_FILL,
) -> ColorRect:
	var frame := _panel(parent, node_name, rect, NORMAL_FRAME_COLOR)
	frame.focus_mode = Control.FOCUS_ALL
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	var fill := _panel(frame, "Fill", Rect2(Vector2(2, 2), rect.size - Vector2(4, 4)), fill_color)
	var label := _label(fill, "Label", Rect2(Vector2.ZERO, fill.size), text)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	frame.focus_entered.connect(func() -> void: frame.color = FOCUS_FRAME_COLOR)
	frame.focus_exited.connect(func() -> void: frame.color = NORMAL_FRAME_COLOR)
	frame.gui_input.connect(_on_button_input.bind(action))
	return frame


func _on_button_input(event: InputEvent, action: Callable) -> void:
	var activate := event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_select")
	if event is InputEventMouseButton:
		activate = event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	elif event is InputEventScreenTouch:
		activate = event.pressed
	if not activate or event.is_echo():
		return
	get_viewport().set_input_as_handled()
	if _input_grace_ticks == 0:
		action.call()


func _accept_touch(button: Button, action: Callable) -> void:
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventScreenTouch and event.pressed and not button.disabled:
			button.accept_event()
			if _input_grace_ticks == 0:
				action.call()
	)
