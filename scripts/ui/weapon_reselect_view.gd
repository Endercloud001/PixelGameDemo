class_name WeaponReselectView
extends CanvasLayer

## 第 1、2 层 Boss 击败后的单屏占位重选主武器界面。
##
## 每次 show_reselect 后只接受一次「继续」提交，提交后立即锁定输入并发出 continued，
## 防止双击导致重复推进或跨层异常。

signal continued

const TITLE_TEXT := "重选主武器（占位）"
const BODY_TEXT := "当前仅长剑可用"
const CONTINUE_TEXT := "继续"

const BUTTON_SIZE := Vector2(448, 56)
const BUTTON_POS := Vector2(96, 228)
const BORDER := 4.0

const BORDER_COLOR := Color(0.85, 0.68, 0.25)
const FILL_COLOR := Color(0.12, 0.11, 0.16)

var _continue_button: ColorRect
var _locked := false

@onready var _title: Label = $Title
@onready var _body: Label = $Body
@onready var _status: Label = $Status
@onready var _actions: Control = $Actions


func _ready() -> void:
	UiFont.apply_tree(self)
	UiFont.apply_emphasis($Title)
	_title.text = TITLE_TEXT
	_body.text = BODY_TEXT
	_continue_button = _build_button("ContinueButton", BUTTON_POS, _on_continue_input)


func show_reselect(state: RunState) -> void:
	_locked = false
	visible = true
	_title.text = TITLE_TEXT
	_body.text = BODY_TEXT
	_status.text = "已通过第 %d 层  货币: %d" % [state.floors_cleared, state.currency]


func submit_continue() -> bool:
	if _locked or not visible:
		return false
	_locked = true
	continued.emit()
	return true


func unlock() -> void:
	_locked = false


func is_locked() -> bool:
	return _locked


func get_title_text() -> String:
	return _title.text


func get_body_text() -> String:
	return _body.text


func get_status_text() -> String:
	return _status.text


func get_continue_button() -> Control:
	return _continue_button


func get_continue_text() -> String:
	return (_continue_button.get_node("Fill/Label") as Label).text


func _build_button(button_name: String, pos: Vector2, handler: Callable) -> ColorRect:
	var button := ColorRect.new()
	button.name = button_name
	button.position = pos
	button.size = BUTTON_SIZE
	button.color = BORDER_COLOR
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.gui_input.connect(handler)
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.position = Vector2(BORDER, BORDER)
	fill.size = BUTTON_SIZE - Vector2(BORDER, BORDER) * 2.0
	fill.color = FILL_COLOR
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(fill)
	var label := Label.new()
	label.name = "Label"
	UiFont.apply(label)
	label.text = CONTINUE_TEXT
	label.position = Vector2(2, 4)
	label.size = Vector2(fill.size.x - 4.0, fill.size.y - 8.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.add_child(label)
	_actions.add_child(button)
	return button


func _on_continue_input(event: InputEvent) -> void:
	if _is_press(event):
		submit_continue()
		get_viewport().set_input_as_handled()


static func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	return event is InputEventScreenTouch and event.pressed
