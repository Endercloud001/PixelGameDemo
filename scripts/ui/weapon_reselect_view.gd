class_name WeaponReselectView
extends SaveMenuView

const ContractConflictDialogScript := preload("res://scripts/ui/contract_conflict_dialog.gd")
const ContractSelectionScript := preload("res://scripts/build/contract_selection.gd")
const WeaponCarryoverScript := preload("res://scripts/build/weapon_carryover.gd")

signal submitted(target: String, candidate_ids: Array[String], confirmed_ids: Array[String])

const CANDIDATES_TOP := 156
const CANDIDATE_WIDTH := 298

var _state: RunState
var _target := ""
var _preview: Dictionary = {}
var _selected: Array[String] = []
var _confirmed: Array[String] = []
var _target_buttons: Array[Button] = []
var _candidate_buttons: Array[Button] = []
var _continue_button: ColorRect
var _confirm_button: Button
var _details := ScrollContainer.new()
var _details_label := Label.new()
var _conflict := ContractConflictDialogScript.new()
var _locked := false

@onready var _title: Label = $Title
@onready var _body: Label = $Body
@onready var _status: Label = $Status
@onready var _actions: Control = $Actions


func _ready() -> void:
	_title.text = "重选主武器"
	for index in ContractDraft.WEAPONS.size():
		var weapon_id := ContractDraft.WEAPONS[index]
		var button := _make_button(weapon_id, Rect2(16 + index * 154, 56, 146, 38))
		button.text = ContractView.weapon_name(weapon_id)
		button.pressed.connect(select_target.bind(weapon_id))
		_accept_touch(button, select_target.bind(weapon_id))
		_target_buttons.append(button)
	for index in WeaponCarryoverScript.CANDIDATE_COUNT:
		var button := _make_button("Candidate%d" % index, Rect2(
			16 + (index % 2) * 310, CANDIDATES_TOP + floori(index / 2.0) * 52, CANDIDATE_WIDTH, 46
		))
		button.pressed.connect(select_candidate.bind(index))
		_accept_touch(button, select_candidate.bind(index))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_candidate_buttons.append(button)
	_details.name = "BuildDetails"
	_details.position = Vector2(16, 122)
	_details.size = Vector2(608, 32)
	_details.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_details_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_details.add_child(_details_label)
	_actions.add_child(_details)
	_continue_button = _button(_actions, "ContinueButton", Rect2(16, 312, 184, 36),
		"继续当前武器", submit_continue, SECONDARY_FILL)
	_confirm_button = _make_button("ConfirmSwap", Rect2(432, 312, 192, 36))
	_confirm_button.text = "确认换武器"
	_confirm_button.pressed.connect(submit_confirm)
	_accept_touch(_confirm_button, submit_confirm)
	_conflict.name = "ConflictDialog"
	add_child(_conflict)
	UiFont.apply_tree(self)
	UiFont.apply_emphasis(_title)


func show_reselect(state: RunState) -> void:
	_state = state
	_target = ""
	_locked = false
	_conflict.dismiss()
	visible = true
	select_target(state.weapon_id)
	_continue_button.grab_focus()


func select_target(target: String) -> bool:
	if _locked or _conflict.visible or not visible or _state == null or not ContractDraft.is_weapon(target):
		return false
	if target == _target:
		_render()
		return true
	var preview := _state.preview_weapon_reselect(target)
	if preview.is_empty() and target != _state.weapon_id:
		return false
	_target = target
	_details.scroll_horizontal = 0
	_preview = preview
	_selected.clear()
	_confirmed.clear()
	_render()
	return true


func select_candidate(index: int) -> bool:
	if _locked or _conflict.visible or not visible or _preview.is_empty():
		return false
	var candidates: Array = _preview["candidates"]
	if index < 0 or index >= candidates.size() or _candidate_buttons[index].disabled:
		return false
	var contract: Dictionary = candidates[index]["contract"]
	var id: String = contract["id"]
	if _selected.has(id):
		_selected.erase(id)
		_confirmed.erase(id)
		_render()
		return true
	var draft := WeaponCarryoverScript.select(_preview, _selected, _confirmed)
	var lost := ContractSelectionScript.bow_conflicts(contract, draft["positive_marks"], draft["negative_marks"])
	if not lost.is_empty():
		_conflict.prompt(lost, _add_selection.bind(id, true))
	else:
		_add_selection(id, false)
	return true


func _add_selection(id: String, conflict_confirmed: bool) -> void:
	var proposed := _selected.duplicate()
	proposed.append(id)
	var confirmed := _confirmed.duplicate()
	if conflict_confirmed:
		confirmed.append(id)
	if WeaponCarryoverScript.select(_preview, proposed, confirmed).is_empty():
		return
	_selected = proposed
	_confirmed = confirmed
	_render()


func submit_continue() -> bool:
	var empty: Array[String] = []
	return _submit(_state.weapon_id, empty, empty) if _state != null else false


func submit_confirm() -> bool:
	return not _preview.is_empty() and _submit(_target, _selected, _confirmed)


func _submit(target: String, selected: Array[String], confirmed: Array[String]) -> bool:
	if _locked or _conflict.visible or not visible:
		return false
	_locked = true
	submitted.emit(target, selected.duplicate(), confirmed.duplicate())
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


func get_preview() -> Dictionary:
	return _preview.duplicate(true)


func _render() -> void:
	for index in _target_buttons.size():
		var button := _target_buttons[index]
		button.toggle_mode = true
		button.set_pressed_no_signal(ContractDraft.WEAPONS[index] == _target)
	_confirm_button.visible = not _preview.is_empty()
	_body.text = "当前武器：%s" % ContractView.weapon_name(_state.weapon_id)
	_status.text = "已通过第 %d 层  货币: %d" % [_state.floors_cleared, _state.currency]
	var draft := WeaponCarryoverScript.select(_preview, _selected, _confirmed)
	var candidates: Array = draft.get("candidates", [])
	if not draft.is_empty():
		_body.text = "通用保留 %d   对位转换 %d   折算点数 %d   剩余 %d" % [
			draft["kept"].size(), draft["converted"].size(), draft["points"], draft["points_left"],
		]
	_details_label.text = _details_text(draft)
	_details.visible = not _details_label.text.is_empty()
	for index in _candidate_buttons.size():
		var button := _candidate_buttons[index]
		button.visible = index < candidates.size()
		if button.visible:
			_render_candidate(button, candidates[index], draft)


func _details_text(draft: Dictionary) -> String:
	var lines: Array[String] = []
	for category in ["kept", "converted"]:
		var names: Array[String] = []
		for mark: Dictionary in draft.get(category, []):
			names.append(ContractView.contract_name(mark))
		if not names.is_empty():
			var heading := "保留：" if category == "kept" else "转换："
			lines.append(heading + "、".join(names))
	return "    ".join(lines)


func _render_candidate(button: Button, candidate: Dictionary, draft: Dictionary) -> void:
	var contract: Dictionary = candidate["contract"]
	var id: String = contract["id"]
	var proposed := _selected.duplicate()
	proposed.append(id)
	var checked := _selected.has(id)
	var allowed := _confirmed.duplicate()
	allowed.append(id) # 这里只做准入预览，点击后仍需确认冲突。
	button.disabled = not checked and WeaponCarryoverScript.select(_preview, proposed, allowed).is_empty()
	var text := "%s%s  %d 点" % [
		"已选 " if checked else "", ContractView.contract_name(contract["mark"]), candidate["price"],
	]
	var replacement := ContractView.replacement_text(contract, _preview["positive_marks"])
	var lost := ContractSelectionScript.bow_conflicts(contract, draft["positive_marks"], draft["negative_marks"])
	var detail := replacement
	if not lost.is_empty():
		detail = "蓄力冲突" if replacement.is_empty() else replacement + "  冲突"
	if not detail.is_empty():
		text += "\n" + detail
	button.text = text


func _make_button(button_name: String, rect: Rect2) -> Button:
	var button := Button.new()
	button.name = button_name
	button.position = rect.position
	button.size = rect.size
	_actions.add_child(button)
	return button
