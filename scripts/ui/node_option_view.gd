class_name NodeOptionView
extends CanvasLayer

## 商店、休息处与事件共用的单屏占位选项界面。
##
## 每次 show_option 后只接受一次有效收口操作（购买、恢复或离开），
## 提交后立即锁定输入并发出 option_submitted，防止双击重复扣费或回血。

signal option_submitted(action: String)

const ACTION_BUY := "buy"
const ACTION_HEAL := "heal"
const ACTION_LEAVE := "leave"

const BUTTON_SIZE := Vector2(224, 28)
const PRIMARY_POS := Vector2(48, 82)
const LEAVE_POS := Vector2(48, 122)
const BORDER := 2.0

const ENABLED_BORDER := Color(0.85, 0.68, 0.25)
const HEAL_BORDER := Color(0.32, 0.66, 0.42)
const LEAVE_BORDER := Color(0.45, 0.52, 0.68)
const DISABLED_BORDER := Color(0.36, 0.36, 0.40)
const FILL_COLOR := Color(0.12, 0.11, 0.16)
const DISABLED_MODULATE := Color(1, 1, 1, 0.55)

var _primary_button: ColorRect
var _leave_button: ColorRect
var _primary_action := ""
var _primary_enabled := false
var _locked := false

@onready var _title: Label = $Title
@onready var _status: Label = $Status
@onready var _reason: Label = $Reason
@onready var _options: Control = $Options


func _ready() -> void:
	UiFont.apply_tree(self)
	_primary_button = _build_button("PrimaryButton", PRIMARY_POS, _on_primary_input)
	_leave_button = _build_button("LeaveButton", LEAVE_POS, _on_leave_input)


func show_option(node_type: String, state: RunState) -> void:
	_locked = false
	visible = true
	_status.text = "生命: %d/%d  货币: %d" % [
		state.health, state.effective_max_health(), state.currency
	]
	_reason.text = ""
	_reason.visible = false
	_primary_button.modulate = Color.WHITE
	_leave_button.modulate = Color.WHITE
	_leave_button.color = LEAVE_BORDER

	match node_type:
		RouteGenerator.TYPE_SHOP:
			_title.text = "商店（占位）"
			_primary_action = ACTION_BUY
			_primary_enabled = state.currency >= RunState.SHOP_PLACEHOLDER_PRICE
			_primary_button.visible = true
			_primary_button.color = ENABLED_BORDER if _primary_enabled else DISABLED_BORDER
			if not _primary_enabled:
				_primary_button.modulate = DISABLED_MODULATE
				_reason.text = "货币不足（需要 %d）" % RunState.SHOP_PLACEHOLDER_PRICE
				_reason.visible = true
			_set_button_text(_primary_button, "购买占位补给（%d 货币）" % RunState.SHOP_PLACEHOLDER_PRICE)
			_set_button_text(_leave_button, "离开")
		RouteGenerator.TYPE_REST:
			var max_health := state.effective_max_health()
			var heal_amount := RunState.rest_heal_amount(max_health)
			_title.text = "休息处（占位）"
			_primary_action = ACTION_HEAL
			_primary_enabled = state.health < max_health
			_primary_button.visible = true
			_primary_button.color = HEAL_BORDER if _primary_enabled else DISABLED_BORDER
			if not _primary_enabled:
				_primary_button.modulate = DISABLED_MODULATE
				_reason.text = "生命已满，无需恢复"
				_reason.visible = true
			_set_button_text(_primary_button, "恢复 %d 点生命（30%% 最大生命）" % heal_amount)
			_set_button_text(_leave_button, "离开")
		_:
			_title.text = "事件（占位）"
			_primary_action = ""
			_primary_enabled = false
			_primary_button.visible = false
			_set_button_text(_leave_button, "免费离开")


func submit_primary() -> bool:
	if _locked or not visible or not _primary_button.visible or not _primary_enabled:
		return false
	_locked = true
	option_submitted.emit(_primary_action)
	return true


func submit_leave() -> bool:
	if _locked or not visible:
		return false
	_locked = true
	option_submitted.emit(ACTION_LEAVE)
	return true


func get_title_text() -> String:
	return _title.text


func get_status_text() -> String:
	return _status.text


func get_reason_text() -> String:
	return _reason.text if _reason.visible else ""


func get_primary_button() -> Control:
	return _primary_button


func get_leave_button() -> Control:
	return _leave_button


func get_primary_text() -> String:
	return (_primary_button.get_node("Fill/Label") as Label).text


func get_leave_text() -> String:
	return (_leave_button.get_node("Fill/Label") as Label).text


func is_primary_enabled() -> bool:
	return _primary_button.visible and _primary_enabled


func is_locked() -> bool:
	return _locked


func unlock() -> void:
	_locked = false


func _build_button(button_name: String, pos: Vector2, handler: Callable) -> ColorRect:
	var button := ColorRect.new()
	button.name = button_name
	button.position = pos
	button.size = BUTTON_SIZE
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
	label.position = Vector2(2, 4)
	label.size = Vector2(fill.size.x - 4.0, fill.size.y - 8.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.add_child(label)
	_options.add_child(button)
	return button


func _set_button_text(button: ColorRect, text: String) -> void:
	(_button_label(button)).text = text


static func _button_label(button: ColorRect) -> Label:
	return button.get_node("Fill/Label") as Label


func _on_primary_input(event: InputEvent) -> void:
	if _is_press(event):
		submit_primary()
		get_viewport().set_input_as_handled()


func _on_leave_input(event: InputEvent) -> void:
	if _is_press(event):
		submit_leave()
		get_viewport().set_input_as_handled()


static func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	return event is InputEventScreenTouch and event.pressed
