class_name SaveSlotView
extends SaveMenuView

signal start_requested(slot_index: int, seed_value: int, weapon_id: String)
signal resume_requested(slot_index: int, run_id: String)
signal abandon_requested(slot_index: int, run_id: String)
signal back_requested

const SlotStatus = SettlementCoordinator.SlotStatus

var _main: ColorRect
var _cards: Control
var _notice: Label
var _back: ColorRect
var _dialog: ColorRect
var _dialog_title: Label
var _dialog_hint: Label
var _seed_input: LineEdit
var _weapons: Control
var _weapon_group := ButtonGroup.new()
var _confirm: ColorRect
var _cancel: ColorRect
var _picked_slot := -1
var _picked_run_id := ""
var _previous_focus: Control


func _ready() -> void:
	var background := Color(0.07, 0.06, 0.09)
	_main = _panel(self, "Main", Rect2(0, 0, 640, 360), background)
	_label(_main, "Heading", Rect2(20, 10, 600, 34), "选择存档")
	_cards = Control.new()
	_cards.name = "Cards"
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main.add_child(_cards)
	_notice = _label(_main, "Notice", Rect2(20, 300, 476, 48))
	_back = _button(_main, "BackButton", Rect2(504, 302, 116, 44),
		"返回", back_requested.emit, SECONDARY_FILL)

	_dialog = _panel(self, "Dialog", Rect2(0, 0, 640, 360), background)
	_dialog_title = _label(_dialog, "Heading", Rect2(80, 32, 480, 40))
	_dialog_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dialog_hint = _label(_dialog, "Hint", Rect2(80, 124, 480, 36))
	_dialog_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_input = LineEdit.new()
	_seed_input.name = "SeedInput"
	_seed_input.position = Vector2(188, 76)
	_seed_input.size = Vector2(264, 42)
	_seed_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_seed_input.text_submitted.connect(func(_text: String) -> void: _confirm_dialog())
	_dialog.add_child(_seed_input)
	_weapons = Control.new()
	_weapons.name = "Weapons"
	_dialog.add_child(_weapons)
	for index in ContractDraft.WEAPONS.size():
		var weapon_id := ContractDraft.WEAPONS[index]
		var button := Button.new()
		button.name = weapon_id
		button.text = ContractView.weapon_name(weapon_id)
		button.position = Vector2(80 + 122 * index, 174)
		button.size = Vector2(114, 42)
		button.toggle_mode = true
		button.button_group = _weapon_group
		_weapons.add_child(button)
		_accept_touch(button, func() -> void: button.button_pressed = true)
	_confirm = _button(_dialog, "ConfirmButton", Rect2(126, 254, 180, 48), "确认", _confirm_dialog)
	_cancel = _button(_dialog, "CancelButton", Rect2(334, 254, 180, 48),
		"取消", _close_dialog, SECONDARY_FILL)
	_dialog.hide()
	UiFont.apply_tree(self)
	UiFont.apply_emphasis($Main/Heading)
	UiFont.apply_emphasis(_dialog_title)


func show_slots(slots: Array[SettlementCoordinator.SlotResult], notice: String = "") -> void:
	_dialog.hide()
	_previous_focus = null
	_main.show()
	for card in _cards.get_children():
		_cards.remove_child(card)
		card.queue_free()
	var order := range(slots.size())
	order.sort_custom(_slot_precedes.bind(slots))
	for row in order.size():
		_build_card(row, order[row], slots[order[row]])
	UiFont.apply_tree(_cards)
	_notice.text = notice
	show()
	_back.grab_focus()
	for card in _cards.get_children():
		var primary := card.get_node_or_null("PrimaryButton") as Control
		if primary != null:
			primary.grab_focus()
			break
	arm_input_grace()


static func _slot_precedes(a: int, b: int, slots: Array[SettlementCoordinator.SlotResult]) -> bool:
	var group_a := _sort_group(slots[a].status)
	var group_b := _sort_group(slots[b].status)
	if group_a != group_b:
		return group_a < group_b
	if group_a == 0:
		var time_a: int = slots[a].archive.envelope.get("saved_at_unix", 0)
		var time_b: int = slots[b].archive.envelope.get("saved_at_unix", 0)
		if time_a != time_b:
			return time_a > time_b
	return a < b


static func _sort_group(status: SettlementCoordinator.SlotStatus) -> int:
	match status:
		SlotStatus.RESUMABLE, SlotStatus.PENDING_SETTLEMENT, SlotStatus.PENDING_CLEANUP:
			return 0
		SlotStatus.EMPTY:
			return 2
	return 1


func _build_card(row: int, slot_index: int, result: SettlementCoordinator.SlotResult) -> void:
	var card := _panel(_cards, "Slot%d" % slot_index, Rect2(20, 50 + 82 * row, 600, 74),
		Color(0.14, 0.12, 0.18))
	var status := _label(card, "Status", Rect2(16, 6, 330, 30), "存档 %d" % (slot_index + 1))
	var details := _label(card, "Details", Rect2(16, 38, 330, 30))
	var payload: Dictionary = result.archive.envelope.get("payload", {})
	var run_id: String = payload.get("run_id", "")
	match result.status:
		SlotStatus.RESUMABLE:
			var state: Dictionary = payload["run_state"]
			status.text += "   %s   种子：%d" % [
				ContractView.weapon_name(state["weapon_id"]), int(state["seed_value"]),
			]
			details.text = "%d层 %d节点  生命 %d/%d  金币 %d" % [
				int(state["floor_index"]) + 1, int(state["node_index"]) + 1,
				int(state["health"]), RunState.max_health_for_marks(state["positive_marks"], state["negative_marks"]),
				int(state["currency"]),
			]
			_button(card, "PrimaryButton", Rect2(352, 16, 104, 44),
				"读档", resume_requested.emit.bind(slot_index, run_id))
			_button(card, "AbandonButton", Rect2(472, 16, 112, 44),
				"放弃", _show_abandon_dialog.bind(slot_index, run_id), SECONDARY_FILL)
		SlotStatus.EMPTY:
			details.text = "空栏位"
			_button(card, "PrimaryButton", Rect2(352, 16, 232, 44),
				"开启一局新游戏", _show_seed_dialog.bind(slot_index))
		SlotStatus.CORRUPT:
			details.text = "存档损坏"
			_button(card, "PrimaryButton", Rect2(352, 16, 232, 44),
				"清理该栏位", abandon_requested.emit.bind(slot_index, ""), SECONDARY_FILL)
		SlotStatus.FUTURE_VERSION:
			details.text = TitleView.FUTURE_TEXT
		SlotStatus.IO_ERROR:
			details.text = TitleView.IO_TEXT
		SlotStatus.PENDING_SETTLEMENT, SlotStatus.PENDING_CLEANUP:
			details.text = "待结算"


func _show_seed_dialog(slot_index: int) -> void:
	_open_dialog(slot_index, true, "输入种子", "")
	_seed_input.text = str(RouteView.DEFAULT_SEED)
	(_weapons.get_child(0) as Button).button_pressed = true
	# Default focus lets touch players confirm the supplied seed without opening the keyboard.
	_confirm.grab_focus()


func _show_abandon_dialog(slot_index: int, run_id: String) -> void:
	_picked_run_id = run_id
	_open_dialog(slot_index, false, "确认放弃？", "进度清空，不结算 M")
	_cancel.grab_focus()


func _open_dialog(slot_index: int, is_seed: bool, heading: String, hint: String) -> void:
	_previous_focus = get_viewport().gui_get_focus_owner()
	_picked_slot = slot_index
	_main.hide()
	_dialog_title.text = heading
	_dialog_hint.text = hint
	_seed_input.visible = is_seed
	_weapons.visible = is_seed
	_dialog.show()
	arm_input_grace()


func _close_dialog() -> void:
	_dialog.hide()
	_main.show()
	if is_instance_valid(_previous_focus):
		_previous_focus.grab_focus()
	arm_input_grace()


func _confirm_dialog() -> void:
	if _input_grace_ticks > 0:
		return
	if not _seed_input.visible:
		abandon_requested.emit(_picked_slot, _picked_run_id)
		return
	var seed_value := RouteView.parse_seed(_seed_input.text)
	if seed_value < 0:
		_dialog_hint.text = RouteView.SEED_ERROR_TEXT
		return
	start_requested.emit(_picked_slot, seed_value, str(_weapon_group.get_pressed_button().name))
