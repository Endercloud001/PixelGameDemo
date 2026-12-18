class_name EventView
extends CanvasLayer

signal choice_requested(index: int)
signal lethal_confirmed
signal lethal_cancelled
signal result_closed

const PANEL_GRACE_TICKS := 6
const CHOICE_TOP := 114.0
const CHOICE_STEP := 54.0
const LEAVE_TOP := 272.0

var _state: RunState
var _choices: Array = []
var _buttons: Array[ColorRect] = []
var _selected := 0
var _confirm_focused := false
var _panel_grace := 0
var _palette: Array
var _tones: Array

@onready var _title: Label = $Screen/Title
@onready var _description: Label = $Screen/Story/Description
@onready var _status: Label = $Screen/Status
@onready var _choice_list: Control = $Screen/Choices
@onready var _modal: Control = $Modal
@onready var _warning: Label = $Modal/Warning
@onready var _result: Control = $Result
@onready var _result_text: Label = $Result/Text


func _ready() -> void:
	UiFont.apply_tree(self)
	$Screen/Illustration.draw.connect(_draw_illustration)
	for index in 4:
		var button := ColorRect.new()
		button.name = "Choice%d" % index
		button.position.x = 20.0
		button.size = Vector2(600, 48)
		button.gui_input.connect(_on_choice_input.bind(index))
		_add_label(button)
		_choice_list.add_child(button)
		_buttons.append(button)
	for pair: Array in [
		[$Modal/Confirm, "确认执行", lethal_confirmed],
		[$Modal/Cancel, "取消", lethal_cancelled],
		[$Result/Continue, "返回地图", result_closed],
	]:
		var button: ColorRect = pair[0]
		_add_label(button).text = pair[1]
		button.gui_input.connect(_on_panel_input.bind(pair[2]))
	apply_ui_theme(UiThemeCatalog.read_preference(TouchSettings.PREFERENCES_PATH))


func apply_ui_theme(theme_id: String) -> void:
	_palette = UiThemeCatalog.COLORS.get(theme_id, UiThemeCatalog.COLORS[UiThemeCatalog.DEFAULT])
	_tones = UiThemeCatalog.EVENT_TONES.get(theme_id, UiThemeCatalog.EVENT_TONES[UiThemeCatalog.DEFAULT])
	var background := Color(_palette[0])
	background.a = 1.0
	for panel: ColorRect in [$Screen, $Modal, $Result]:
		panel.color = background
	for label: Label in [_title, _description, _status, _warning, _result_text]:
		label.add_theme_color_override("font_color", Color(_palette[3]))
	_result.get_node("Continue").color = Color(_palette[1])
	_result.get_node("Continue/Label").add_theme_color_override("font_color", Color(_palette[4]))
	$Screen/Illustration.queue_redraw()
	_render_modal_focus()
	if _state != null:
		_refresh_choices()


func _draw_illustration() -> void:
	var canvas: Control = $Screen/Illustration
	var card := Color(_palette[1])
	var ink := Color(_palette[4])
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), card)
	canvas.draw_rect(Rect2(0, 0, 76, 62), Color(_palette[2]), false, 2)
	# 木牌上的裂隙图记，沿事件素底保留一处独立图面。
	canvas.draw_colored_polygon(PackedVector2Array([
		Vector2(38, 8), Vector2(55, 30), Vector2(38, 54), Vector2(21, 30),
	]), ink)
	canvas.draw_polyline(PackedVector2Array([
		Vector2(39, 16), Vector2(31, 31), Vector2(43, 28), Vector2(37, 46),
	]), card, 2.0)


func show_event(state: RunState) -> void:
	_state = state
	var event := state.current_event()
	_title.text = event.get("title", "")
	_description.text = event.get("desc", "")
	$Screen/Story.scroll_vertical = 0
	_choices = event.get("choices", [])
	_selected = 0
	_panel_grace = 0
	_modal.hide()
	_result.hide()
	_choice_list.show()
	visible = true
	apply_ui_theme(UiThemeCatalog.read_preference(TouchSettings.PREFERENCES_PATH))
	var pending_index := state.event_lethal_choice_index()
	if pending_index >= 0:
		show_lethal_confirmation(pending_index)
	elif state.has_event_result():
		show_result()


func show_lethal_confirmation(index: int) -> void:
	_selected = index
	_confirm_focused = false
	_choice_list.hide()
	_warning.text = "生命代价 %d\n此操作将直接致死，不触发锁血保护" % _state.event_choice_hp_cost(_choices[index])
	_modal.show()
	_panel_grace = PANEL_GRACE_TICKS
	_render_modal_focus()


func show_choices() -> void:
	_modal.hide()
	_choice_list.show()
	_panel_grace = PANEL_GRACE_TICKS
	_refresh_choices()


func show_result() -> void:
	var receipt := _state.event_receipt()
	var gains: Dictionary = receipt["result"]
	var costs: Dictionary = receipt["cost"]
	var lines := PackedStringArray()
	var minigame: Variant = receipt.get("minigame")
	if minigame is Dictionary:
		var top_choice := str(minigame.get("top_choice", ""))
		lines.append("小游戏成绩 %d" % int(minigame.get("score", 0)))
		if top_choice == "cash":
			lines.append("顶档选择现金，实际到账 %d G" % int(receipt.get("currency_granted", 0)))
		elif top_choice == "contract":
			lines.append("顶档选择契约三选一")
	if receipt["currency_spent"] > 0 or gains.has("currency"):
		lines.append("货币支出 %d，获得 %d" % [receipt["currency_spent"], receipt["currency_granted"]])
	if receipt["income_capped"]:
		lines.append("已达事件收入上限")
	if receipt["health_delta"] != 0:
		lines.append("生命 %+d" % receipt["health_delta"])
	for field: String in ["add_positive", "upgrade_positive", "remove_negative"]:
		if gains.has(field):
			lines.append({
				"add_positive": "获得正面印记", "upgrade_positive": "强化正面印记",
				"remove_negative": "净化负面印记",
			}[field])
	if costs.has("remove_positive"):
		lines.append("交出正面印记")
	if costs.has("add_negative"):
		lines.append("获得负面印记")
	var contract: Variant = receipt.get("contract")
	if contract is Dictionary and contract.get("mark") is Dictionary:
		lines.append("获得契约：" + ContractView.describe_mark(contract["mark"]))
	_result_text.text = "无变化" if lines.is_empty() else "\n".join(lines)
	_refresh_status()
	_choice_list.hide()
	_result.show()
	_panel_grace = PANEL_GRACE_TICKS


func get_choice_button(index: int) -> ColorRect:
	return _buttons[index] if index >= 0 and index < _choices.size() else null


func get_choice_count() -> int:
	return _choices.size()


func get_choice_text_color(index: int) -> Color:
	var button := get_choice_button(index)
	if button == null:
		return Color.TRANSPARENT
	return (button.get_node("Label") as Label).get_theme_color("font_color")


func get_card_color() -> Color:
	return Color(_palette[1]) if not _palette.is_empty() else Color.TRANSPARENT


func get_gain_tone_color() -> Color:
	return _tones[0] if _tones.size() > 0 else Color.TRANSPARENT


func get_cost_tone_color() -> Color:
	return _tones[1] if _tones.size() > 1 else Color.TRANSPARENT


func is_confirming_lethal() -> bool:
	return _modal.visible


func _refresh_status() -> void:
	_status.text = "生命 %d/%d   货币 %d" % [_state.health, _state.effective_max_health(), _state.currency]


func _refresh_choices() -> void:
	_refresh_status()
	for index in _buttons.size():
		var button := _buttons[index]
		button.visible = index < _choices.size()
		if not button.visible:
			continue
		button.position.y = LEAVE_TOP if index == _choices.size() - 1 else CHOICE_TOP + index * CHOICE_STEP
		var choice: Dictionary = _choices[index]
		var reason := _state.event_choice_block_reason(choice)
		var lethal := _state.event_choice_is_lethal(choice)
		button.color = Color(_palette[1])
		if index == _selected:
			button.color = button.color.lerp(Color(_palette[2]), 0.08)
		var cost: Dictionary = choice.get("cost", {})
		var color := Color(_palette[4])
		if lethal or not reason.is_empty() or cost.has("hp") or cost.has("hp_ratio") \
				or cost.has("add_negative") or cost.has("remove_positive"):
			color = _tones[1]
		elif not bool(choice.get("is_free", false)):
			color = _tones[0]
		var prefix := "> " if index == _selected else "  "
		if lethal:
			prefix += "致死  "
		var text: String = choice["label"]
		if not reason.is_empty():
			text += "  " + reason
		var label: Label = button.get_node("Label")
		label.text = prefix + text
		label.add_theme_color_override("font_color", color)


func _render_modal_focus() -> void:
	for button: ColorRect in [$Modal/Confirm, $Modal/Cancel]:
		var confirm := button == $Modal/Confirm
		var selected := confirm == _confirm_focused
		button.color = Color(_palette[1])
		if selected:
			button.color = button.color.lerp(Color(_palette[2]), 0.08)
		var label: Label = button.get_node("Label")
		label.text = ("> " if selected else "") + ("确认执行" if confirm else "取消")
		label.add_theme_color_override("font_color", _tones[1] if confirm else Color(_palette[4]))


static func _add_label(button: ColorRect) -> Label:
	var label := Label.new()
	label.name = "Label"
	label.position = Vector2(10, 0)
	label.size = button.size - Vector2(20, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiFont.apply(label)
	button.add_child(label)
	return label


func _physics_process(_delta: float) -> void:
	if _panel_grace > 0:
		_panel_grace -= 1


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or _choices.is_empty() or event.is_echo() or not event.is_pressed():
		return
	var accept := event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_select")
	if _result.visible:
		if accept:
			get_viewport().set_input_as_handled()
			_emit_panel_action(result_closed)
	elif _modal.visible:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_emit_panel_action(lethal_cancelled)
		elif accept:
			get_viewport().set_input_as_handled()
			_emit_panel_action(lethal_confirmed if _confirm_focused else lethal_cancelled)
		elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right") \
				or event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
			get_viewport().set_input_as_handled()
			_confirm_focused = not _confirm_focused
			_render_modal_focus()
	else:
		if accept:
			get_viewport().set_input_as_handled()
			_request_choice(_selected)
		elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_focus_prev"):
			get_viewport().set_input_as_handled()
			_selected = posmod(_selected - 1, _choices.size())
			_refresh_choices()
		elif event.is_action_pressed("ui_down") or event.is_action_pressed("ui_focus_next"):
			get_viewport().set_input_as_handled()
			_selected = posmod(_selected + 1, _choices.size())
			_refresh_choices()


func _on_choice_input(event: InputEvent, index: int) -> void:
	if _is_pointer_press(event):
		get_viewport().set_input_as_handled()
		_request_choice(index)


func _request_choice(index: int) -> void:
	if _panel_grace > 0:
		return
	_selected = index
	_refresh_choices()
	if _state.event_choice_block_reason(_choices[index]).is_empty():
		choice_requested.emit(index)


func _on_panel_input(event: InputEvent, action: Signal) -> void:
	if _is_pointer_press(event):
		get_viewport().set_input_as_handled()
		_emit_panel_action(action)


func _emit_panel_action(action: Signal) -> void:
	if _panel_grace == 0:
		action.emit()


static func _is_pointer_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not event.double_click
	return event is InputEventScreenTouch and event.pressed and not event.double_tap
