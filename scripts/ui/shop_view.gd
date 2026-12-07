class_name ShopView
extends CanvasLayer

## 320×180 的商店驻留界面：状态栏 + 2×3 货架 + 净化/刷新/离开 + 负印自选面板。
##
## 购买、净化、刷新后只发出一次请求，由 RunController 调用 RunState 结算并回灌
## refresh_view()；只有「离开」才真正结束商店节点。所有可点区域都拦截鼠标与触点，
## 防止点击穿透到地图或下一场战斗。

signal purchase_requested(slot_index: int)
signal purify_requested(negative_index: int)
signal refresh_requested
signal leave_requested

const SLOT_COUNT := 6
const SLOT_COLUMNS := 3
const SLOT_SIZE := Vector2(100, 50)
const SLOT_ORIGIN := Vector2(4, 26)
const SLOT_STEP := Vector2(104, 52)
const SERVICE_SIZE := Vector2(98, 20)
const SERVICE_Y := 130.0
const SERVICE_STEP_X := 102.0
const SERVICE_PURIFY := 6
const SERVICE_REFRESH := 7
const SERVICE_LEAVE := 8
const BORDER := 1.0
const FILL_COLOR := Color(0.12, 0.11, 0.16)
const CONTRACT_COLOR := Color(0.85, 0.68, 0.25)
const SUPPLEMENT_COLOR := Color(0.32, 0.66, 0.42)
const BENEDICTION_COLOR := Color(0.62, 0.40, 0.82)
const SERVICE_COLOR := Color(0.45, 0.52, 0.68)
const DISABLED_COLOR := Color(0.36, 0.36, 0.40)
const FOCUS_COLOR := Color(0.35, 0.92, 0.98)
const DISABLED_MODULATE := Color(1, 1, 1, 0.55)
const PANEL_FILL_COLOR := Color(0.16, 0.14, 0.21, 1)
const MAX_PANEL_ROWS := 12
const PURIFY_TITLE := "选择要净化的负面印记"
const CANCEL_TEXT := "取消"

var _state: RunState
var _slots: Array[ColorRect] = []
var _slot_base_colors: Array[Color] = []
var _services: Array[ColorRect] = []
var _service_base_colors: Array[Color] = []
var _service_enabled: Array[bool] = []
var _purify_rows: Array[ColorRect] = []
var _purify_negative_indices: Array[int] = []
var _cancel_button: ColorRect
var _page_button: ColorRect
var _focus_index := 0
var _panel_focus := 0
var _panel_page := 0
var _panel_open := false
var _locked := false

@onready var _title: Label = $Title
@onready var _status: Label = $Status
@onready var _reason: Label = $Reason
@onready var _shelf: Control = $Shelf
@onready var _services_root: Control = $Services
@onready var _panel: Control = $PurifyPanel
@onready var _panel_title: Label = $PurifyPanel/Title
@onready var _panel_rows_root: Control = $PurifyPanel/Rows


func _ready() -> void:
	UiFont.apply_tree(self)
	for index in SLOT_COUNT:
		_slots.append(_build_slot(index))
		_slot_base_colors.append(CONTRACT_COLOR)
	for service in [SERVICE_PURIFY, SERVICE_REFRESH, SERVICE_LEAVE]:
		_services.append(_build_service(service))
		_service_base_colors.append(SERVICE_COLOR)
		_service_enabled.append(false)
	_cancel_button = _build_cancel_button()
	_page_button = _build_page_button()
	_panel.visible = false


func show_shop(state: RunState) -> void:
	_state = state
	_locked = false
	_panel_open = false
	_focus_index = 0
	_panel.visible = false
	visible = true
	refresh_view()


## RunState 接受一次店内操作后回灌界面；保持驻留，不隐藏商店。
func refresh_view() -> void:
	if _state == null:
		return
	_locked = false
	_title.text = "商店"
	_status.text = "生命 %d/%d   货币 %d" % [
		_state.health, _state.effective_max_health(), _state.currency
	]
	for index in SLOT_COUNT:
		_render_slot(index)
	_render_services()
	_reason.text = _reason_text()
	_update_focus_visual()


func get_title_text() -> String:
	return _title.text


func get_status_text() -> String:
	return _status.text


func get_reason_text() -> String:
	return _reason.text


func get_slot_rect(index: int) -> Control:
	return _slots[index] if index >= 0 and index < _slots.size() else null


func get_slot_text(index: int, part: String) -> String:
	var card := get_slot_rect(index)
	if card == null:
		return ""
	var label := card.get_node_or_null("Fill/" + part) as Label
	return label.text if label != null else ""


func get_purify_button() -> Control:
	return _services[SERVICE_PURIFY - SERVICE_PURIFY]


func get_refresh_button() -> Control:
	return _services[SERVICE_REFRESH - SERVICE_PURIFY]


func get_leave_button() -> Control:
	return _services[SERVICE_LEAVE - SERVICE_PURIFY]


func get_cancel_button() -> Control:
	return _cancel_button


func get_service_text(service: int) -> String:
	if service < 0 or service >= _services.size():
		return ""
	return (_services[service].get_node("Fill/Label") as Label).text


func is_purify_enabled() -> bool:
	return _service_enabled[SERVICE_PURIFY - SERVICE_PURIFY]


func is_refresh_enabled() -> bool:
	return _service_enabled[SERVICE_REFRESH - SERVICE_PURIFY]


func is_locked() -> bool:
	return _locked


func is_panel_open() -> bool:
	return _panel_open


func unlock() -> void:
	_locked = false


func get_focus_index() -> int:
	return _focus_index


## 关闭净化面板而不提交，用于取消与 Esc。
func close_purify_panel() -> void:
	_panel_open = false
	_panel.visible = false
	_panel_page = 0
	_page_button.visible = false
	_clear_purify_rows()
	_locked = false


func _build_slot(index: int) -> ColorRect:
	var card := ColorRect.new()
	card.name = "Slot%d" % index
	card.position = SLOT_ORIGIN + Vector2(
		(index % SLOT_COLUMNS) * SLOT_STEP.x, int(index / SLOT_COLUMNS) * SLOT_STEP.y
	)
	card.size = SLOT_SIZE
	card.color = CONTRACT_COLOR
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_slot_input.bind(index))
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.position = Vector2(BORDER, BORDER)
	fill.size = SLOT_SIZE - Vector2(BORDER, BORDER) * 2.0
	fill.color = FILL_COLOR
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(fill)
	fill.add_child(_make_label("Name", 1.0, 11.0, fill.size.x))
	fill.add_child(_make_label("Detail", 12.0, 25.0, fill.size.x))
	fill.add_child(_make_label("State", 37.0, 11.0, fill.size.x))
	_shelf.add_child(card)
	return card


func _build_service(service: int) -> ColorRect:
	var button := ColorRect.new()
	button.name = "Service%d" % service
	button.position = Vector2(
		4.0 + (service - SERVICE_PURIFY) * SERVICE_STEP_X, SERVICE_Y
	)
	button.size = SERVICE_SIZE
	button.color = SERVICE_COLOR
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.gui_input.connect(_on_service_input.bind(service))
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.position = Vector2(BORDER, BORDER)
	fill.size = SERVICE_SIZE - Vector2(BORDER, BORDER) * 2.0
	fill.color = FILL_COLOR
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(fill)
	var label := Label.new()
	label.name = "Label"
	UiFont.apply(label)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = Vector2(2, 2)
	label.size = Vector2(fill.size.x - 4.0, fill.size.y - 4.0)
	label.clip_text = true
	fill.add_child(label)
	_services_root.add_child(button)
	return button


func _build_cancel_button() -> ColorRect:
	var button := ColorRect.new()
	button.name = "CancelButton"
	button.position = Vector2(120, 136)
	button.size = Vector2(80, 20)
	button.color = SERVICE_COLOR
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.gui_input.connect(_on_cancel_input)
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.position = Vector2(BORDER, BORDER)
	fill.size = button.size - Vector2(BORDER, BORDER) * 2.0
	fill.color = FILL_COLOR
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(fill)
	var label := Label.new()
	label.name = "Label"
	UiFont.apply(label)
	label.text = CANCEL_TEXT
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = Vector2(2, 2)
	label.size = Vector2(fill.size.x - 4.0, fill.size.y - 4.0)
	fill.add_child(label)
	_panel.add_child(button)
	return button


func _build_page_button() -> ColorRect:
	var button := ColorRect.new()
	button.name = "PageButton"
	button.position = Vector2(16, 136)
	button.size = Vector2(100, 20)
	button.color = SERVICE_COLOR
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.gui_input.connect(_on_page_input)
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.position = Vector2(BORDER, BORDER)
	fill.size = button.size - Vector2(BORDER, BORDER) * 2.0
	fill.color = FILL_COLOR
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(fill)
	var label := Label.new()
	label.name = "Label"
	UiFont.apply(label)
	label.text = "翻页"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = Vector2(2, 2)
	label.size = Vector2(fill.size.x - 4.0, fill.size.y - 4.0)
	fill.add_child(label)
	button.visible = false
	_panel.add_child(button)
	return button


func _make_label(label_name: String, top: float, height: float, width: float) -> Label:
	var label := Label.new()
	label.name = label_name
	UiFont.apply(label, UiFont.SIZE_SMALL)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	label.clip_text = true
	label.position = Vector2(2, top)
	label.size = Vector2(width - 4.0, height)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _render_slot(index: int) -> void:
	var card := _slots[index]
	var fill := card.get_node("Fill")
	var name_label := fill.get_node("Name") as Label
	var detail_label := fill.get_node("Detail") as Label
	var state_label := fill.get_node("State") as Label
	var slots := _state.shop_slots()
	var slot: Variant = slots[index] if index < slots.size() else null
	if not slot is Dictionary:
		_slot_base_colors[index] = BENEDICTION_COLOR
		name_label.text = "赐福"
		detail_label.text = "已集齐"
		state_label.text = ""
		return
	var entry: Dictionary = slot
	var category := str(entry.get("category", ""))
	var price := int(entry.get("price", 0))
	var sold := bool(entry.get("sold", false))
	var state_parts: Array[String] = ["%d G" % price]
	match category:
		ShopInventory.CATEGORY_CONTRACT:
			_slot_base_colors[index] = CONTRACT_COLOR
			var contract: Variant = entry.get("contract")
			name_label.text = "契约"
			if contract is Dictionary:
				var rarity := str((contract as Dictionary).get("rarity", ""))
				name_label.text = "%s契约" % ContractView.rarity_name(rarity)
				detail_label.text = _contract_detail(contract)
				if _state.is_contract_value_unchanged(contract):
					state_parts.append("数值不变")
		ShopInventory.CATEGORY_SUPPLEMENT:
			_slot_base_colors[index] = SUPPLEMENT_COLOR
			name_label.text = "补给"
			var item: Variant = entry.get("item")
			if item is Dictionary:
				detail_label.text = "%s\n%s" % [
					str((item as Dictionary).get("name", "")),
					str((item as Dictionary).get("desc", "")),
				]
		ShopInventory.CATEGORY_BENEDICTION:
			_slot_base_colors[index] = BENEDICTION_COLOR
			name_label.text = "赐福"
			var benediction: Variant = entry.get("item")
			if benediction is Dictionary:
				detail_label.text = "%s\n%s" % [
					str((benediction as Dictionary).get("name", "")),
					str((benediction as Dictionary).get("desc", "")),
				]
		_:
			_slot_base_colors[index] = DISABLED_COLOR
			name_label.text = "空"
			detail_label.text = ""
	if sold:
		state_parts = ["已售"]
	state_label.text = "  ".join(state_parts)
	card.color = _slot_base_colors[index]


func _contract_detail(contract: Dictionary) -> String:
	var detail := "正面：" + ContractView.describe_mark(contract.get("mark"))
	var negative: Variant = contract.get("negative_mark")
	if negative is Dictionary:
		detail += "\n负面：" + ContractView.describe_mark(negative)
	return detail


func _render_services() -> void:
	var purify_price := _state.current_shop_purify_price()
	_set_service(SERVICE_PURIFY, "净化 %d G" % purify_price, _state.shop_can_purify())
	_set_service(SERVICE_REFRESH, "刷新 %d G" % ShopRules.refresh_cost(), _state.shop_can_refresh())
	_set_service(SERVICE_LEAVE, "离开", true)


func _set_service(service: int, text: String, enabled: bool) -> void:
	var index := service - SERVICE_PURIFY
	var button := _services[index]
	(button.get_node("Fill/Label") as Label).text = text
	_service_enabled[index] = enabled
	button.modulate = Color.WHITE if enabled else DISABLED_MODULATE
	button.color = _service_base_colors[index]


func _reason_text() -> String:
	if _state == null:
		return ""
	var reasons: Array[String] = []
	var slots := _state.shop_slots()
	if slots.size() > ShopInventory.BENEDICTION_SLOT and not slots[ShopInventory.BENEDICTION_SLOT] is Dictionary:
		reasons.append("赐福已集齐")
	if _state.negative_marks.is_empty():
		reasons.append("无负面印记，净化不可用")
	elif _state.shop_purified_here():
		reasons.append("本店已净化")
	if _state.shop_refresh_count() >= ShopRules.refresh_max_per_shop():
		reasons.append("本店已刷新")
	if _state.currency < ShopRules.refresh_cost():
		reasons.append("货币不足")
	return "；".join(reasons)


func _slot_buyable(index: int) -> bool:
	if _state == null:
		return false
	var slots := _state.shop_slots()
	if index < 0 or index >= slots.size() or not slots[index] is Dictionary:
		return false
	var entry: Dictionary = slots[index]
	if bool(entry.get("sold", false)):
		return false
	if _state.currency < int(entry.get("price", 0)):
		return false
	if str(entry.get("category", "")) == ShopInventory.CATEGORY_SUPPLEMENT:
		var item: Variant = entry.get("item")
		if item is Dictionary:
			var effect: Variant = (item as Dictionary).get("effect")
			if effect is Dictionary and str((effect as Dictionary).get("type", "")) == "heal":
				if _state.health >= _state.effective_max_health():
					return false
	if str(entry.get("category", "")) == ShopInventory.CATEGORY_BENEDICTION:
		var item_id := str(entry.get("item_id", ""))
		if _state.owned_benedictions.has(item_id):
			return false
	return true


func _request_purchase(index: int) -> void:
	if _locked or _panel_open or not _slot_buyable(index):
		return
	_locked = true
	purchase_requested.emit(index)


func _request_refresh() -> void:
	if _locked or _panel_open or not _state.shop_can_refresh():
		return
	_locked = true
	refresh_requested.emit()


func _request_leave() -> void:
	if _locked or _panel_open:
		return
	_locked = true
	leave_requested.emit()


func _open_purify_panel() -> void:
	if _locked or _panel_open or not _state.shop_can_purify():
		return
	_panel_open = true
	_panel_focus = 0
	_panel_page = 0
	_panel.visible = true
	_render_purify_page()


## 负面印记超过一页时用「翻页」循环查看，保证任意负面印记都能被自选净化。
func _render_purify_page() -> void:
	_clear_purify_rows()
	var negatives := _state.negative_marks
	var page_count := maxi(1, ceili(float(negatives.size()) / float(MAX_PANEL_ROWS)))
	_panel_page = clampi(_panel_page, 0, page_count - 1)
	var start := _panel_page * MAX_PANEL_ROWS
	var end := mini(start + MAX_PANEL_ROWS, negatives.size())
	_panel_title.text = PURIFY_TITLE
	if page_count > 1:
		_panel_title.text = "%s 第 %d/%d 页" % [PURIFY_TITLE, _panel_page + 1, page_count]
	_page_button.visible = page_count > 1
	for index in range(start, end):
		var negative: Variant = negatives[index]
		if negative is Dictionary:
			_add_purify_row(index - start, index, negative)
	_update_purify_focus()


func _add_purify_row(display_index: int, negative_index: int, negative: Dictionary) -> void:
	var column := display_index % 2
	var row := int(display_index / 2)
	var button := ColorRect.new()
	button.name = "PurifyRow%d" % display_index
	button.position = Vector2(16.0 + column * 148.0, 38.0 + row * 15.0)
	button.size = Vector2(142, 14)
	button.color = SUPPLEMENT_COLOR
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.gui_input.connect(_on_purify_row_input.bind(negative_index))
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.position = Vector2(BORDER, BORDER)
	fill.size = button.size - Vector2(BORDER, BORDER) * 2.0
	fill.color = PANEL_FILL_COLOR
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(fill)
	var label := Label.new()
	label.name = "Label"
	UiFont.apply(label, UiFont.SIZE_SMALL)
	label.text = "%d %s" % [negative_index + 1, ContractView.describe_mark(negative)]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = Vector2(2, 1)
	label.size = Vector2(fill.size.x - 4.0, fill.size.y - 2.0)
	label.clip_text = true
	fill.add_child(label)
	_panel_rows_root.add_child(button)
	_purify_rows.append(button)
	_purify_negative_indices.append(negative_index)


func _clear_purify_rows() -> void:
	for button in _purify_rows:
		if button.get_parent() != null:
			button.get_parent().remove_child(button)
		button.queue_free()
	_purify_rows.clear()
	_purify_negative_indices.clear()


func _update_purify_focus() -> void:
	for index in _purify_rows.size():
		_purify_rows[index].color = FOCUS_COLOR if index == _panel_focus else SUPPLEMENT_COLOR
	_cancel_button.color = SERVICE_COLOR
	if _panel_focus == _purify_rows.size():
		_cancel_button.color = FOCUS_COLOR


func _update_focus_visual() -> void:
	if _state == null:
		return
	for index in _slots.size():
		_slots[index].color = FOCUS_COLOR if index == _focus_index else _slot_base_colors[index]
	for index in _services.size():
		var service := SERVICE_PURIFY + index
		_services[index].color = FOCUS_COLOR if service == _focus_index else _service_base_colors[index]


func _on_slot_input(event: InputEvent, index: int) -> void:
	if not _is_press(event):
		return
	if not _panel_open:
		_focus_index = index
		_request_purchase(index)
	get_viewport().set_input_as_handled()


func _on_service_input(event: InputEvent, service: int) -> void:
	if not _is_press(event) or _panel_open:
		return
	_focus_index = service
	match service:
		SERVICE_PURIFY:
			_open_purify_panel()
		SERVICE_REFRESH:
			_request_refresh()
		SERVICE_LEAVE:
			_request_leave()
	get_viewport().set_input_as_handled()


func _on_purify_row_input(event: InputEvent, negative_index: int) -> void:
	if not _is_press(event) or not _panel_open or _locked:
		return
	close_purify_panel()
	_locked = true
	purify_requested.emit(negative_index)
	get_viewport().set_input_as_handled()


func _on_page_input(event: InputEvent) -> void:
	if not _is_press(event) or not _panel_open:
		return
	_panel_page += 1
	_panel_focus = 0
	_render_purify_page()
	get_viewport().set_input_as_handled()


func _on_cancel_input(event: InputEvent) -> void:
	if not _is_press(event):
		return
	close_purify_panel()
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if _panel_open:
		_handle_panel_key(event)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var keycode := (event as InputEventKey).keycode
		if keycode >= KEY_1 and keycode <= KEY_6:
			_focus_index = keycode - KEY_1
			_request_purchase(_focus_index)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("ui_accept"):
		_activate_focus()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_left"):
		_move_focus(-1, 0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		_move_focus(1, 0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		_move_focus(0, -1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_down"):
		_move_focus(0, 1)
		get_viewport().set_input_as_handled()


func _handle_panel_key(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		close_purify_panel()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_accept"):
		if _panel_focus < _purify_rows.size():
			var negative_index := _purify_negative_indices[_panel_focus]
			close_purify_panel()
			_locked = true
			purify_requested.emit(negative_index)
		else:
			close_purify_panel()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_up"):
		_panel_focus = wrapi(_panel_focus - 1, 0, _purify_rows.size() + 1)
		_update_purify_focus()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right") or event.is_action_pressed("ui_down"):
		_panel_focus = wrapi(_panel_focus + 1, 0, _purify_rows.size() + 1)
		_update_purify_focus()
		get_viewport().set_input_as_handled()


func _move_focus(dx: int, dy: int) -> void:
	if _focus_index < SLOT_COUNT:
		var row := int(_focus_index / SLOT_COLUMNS)
		var column := _focus_index % SLOT_COLUMNS
		if dx != 0:
			column = wrapi(column + dx, 0, SLOT_COLUMNS)
		if dy > 0:
			if row == 0:
				row = 1
			else:
				_focus_index = SERVICE_PURIFY + column
				_update_focus_visual()
				return
		elif dy < 0:
			row = 0
		_focus_index = row * SLOT_COLUMNS + column
	else:
		var service := _focus_index - SERVICE_PURIFY
		if dx != 0:
			service = wrapi(service + dx, 0, 3)
		if dy < 0:
			_focus_index = SLOT_COLUMNS + service
		elif dy > 0:
			_focus_index = SERVICE_PURIFY + service
		else:
			_focus_index = SERVICE_PURIFY + service
	_update_focus_visual()


func _activate_focus() -> void:
	if _focus_index < SLOT_COUNT:
		_request_purchase(_focus_index)
	elif _focus_index == SERVICE_PURIFY:
		_open_purify_panel()
	elif _focus_index == SERVICE_REFRESH:
		_request_refresh()
	elif _focus_index == SERVICE_LEAVE:
		_request_leave()


static func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	return event is InputEventScreenTouch and event.pressed
