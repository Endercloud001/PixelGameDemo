class_name RestView
extends CanvasLayer

signal draft_requested
signal heal_requested
signal enhance_requested(mark_index: int)
signal leave_requested

const DISABLED_COLOR := Color(0.55, 0.55, 0.55)

var _state: RunState
var _options: Array[Dictionary] = []
var _page := 0

@onready var _title: Label = $Title
@onready var _status: Label = $Status
@onready var _main: Control = $Main
@onready var _reason: Label = $Main/Reason
@onready var _draft: Button = $Main/Draft
@onready var _heal: Button = $Main/Heal
@onready var _enhance: Button = $Main/Enhance
@onready var _panel: Control = $EnhancePanel
@onready var _rows: Control = $EnhancePanel/Rows
@onready var _previous: Button = $EnhancePanel/Previous
@onready var _cancel: Button = $EnhancePanel/Cancel
@onready var _next: Button = $EnhancePanel/Next
@onready var _leave: Button = $Leave


func _ready() -> void:
	UiFont.apply_tree(self)
	UiFont.apply_emphasis($Title)
	_bind_button(_draft, draft_requested.emit)
	_bind_button(_heal, heal_requested.emit)
	_bind_button(_enhance, _open_panel)
	_bind_button(_leave, leave_requested.emit)
	_bind_button(_cancel, _close_panel)
	_bind_button(_previous, _change_page.bind(-1))
	_bind_button(_next, _change_page.bind(1))
	for index in _rows.get_child_count():
		_bind_button(_rows.get_child(index), _choose_row.bind(index))


func show_rest(state: RunState) -> void:
	_state = state
	visible = true
	refresh_view()


func refresh_view() -> void:
	var max_health := _state.effective_max_health()
	_status.text = "生命: %d/%d" % [_state.health, max_health]
	_heal.text = "恢复生命 (+%d)" % RunState.rest_heal_amount(max_health)
	_draft.visible = RunContent.unlocked(_state.run_start_snapshot, 20)
	_set_enabled(_draft, _state.can_draft_at_rest())
	_options = _state.rest_enhance_options()
	var reasons: Array[String] = []
	if _state.rest_heal_used():
		reasons.append("本次已恢复生命")
	elif _state.health >= max_health:
		reasons.append("生命已满，无需恢复")
	if _state.rest_enhance_used():
		reasons.append("本次已强化印记")
	elif _options.is_empty():
		reasons.append("无可强化正面印记")
	_reason.text = "\n".join(reasons)
	_set_enabled(_heal, not _state.rest_heal_used() and _state.health < max_health)
	_set_enabled(_enhance, not _options.is_empty())
	_title.text = "休息处"
	_panel.hide()
	_main.show()
	if not _heal.disabled:
		_heal.grab_focus()
	elif not _enhance.disabled:
		_enhance.grab_focus()
	elif not _draft.disabled:
		_draft.grab_focus()
	else:
		_leave.grab_focus()


func _open_panel() -> void:
	_main.hide()
	_panel.show()
	_title.text = "选择要强化的正面印记"
	_page = 0
	_render_page()


func _close_panel() -> void:
	_panel.hide()
	_main.show()
	_title.text = "休息处"
	_enhance.grab_focus()


func _render_page() -> void:
	var page_size := _rows.get_child_count()
	var start := _page * page_size
	for row_index in page_size:
		var row: Button = _rows.get_child(row_index)
		var option_index := start + row_index
		row.visible = option_index < _options.size()
		if row.visible:
			var option := _options[option_index]
			var contract: Dictionary = option["contract"]
			row.text = "%s -> %s" % [
				ContractView.describe_mark(_state.positive_marks[option["index"]]),
				ContractView.describe_mark(contract["mark"]),
			]
	_set_enabled(_previous, _page > 0)
	_set_enabled(_next, start + page_size < _options.size())
	_rows.get_child(0).grab_focus()


func _change_page(direction: int) -> void:
	_page += direction
	_render_page()


func _choose_row(row_index: int) -> void:
	var option := _options[_page * _rows.get_child_count() + row_index]
	enhance_requested.emit(option["index"])


func _unhandled_input(event: InputEvent) -> void:
	if visible and _panel.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_panel()


func _bind_button(button: Button, action: Callable) -> void:
	button.pressed.connect(action)
	# Button 原生处理鼠标与键盘。项目关闭了触屏的鼠标模拟。
	button.gui_input.connect(_on_button_input.bind(button, action))


func _on_button_input(event: InputEvent, button: Button, action: Callable) -> void:
	if event is InputEventScreenTouch:
		button.accept_event()
		if event.pressed and not button.disabled:
			action.call()


static func _set_enabled(button: Button, enabled: bool) -> void:
	button.disabled = not enabled
	button.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
	button.modulate = Color.WHITE if enabled else DISABLED_COLOR
