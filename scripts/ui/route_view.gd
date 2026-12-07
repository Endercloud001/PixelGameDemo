class_name RouteView
extends CanvasLayer

## 固定路线地图：3 层自下而上排布，每层 8 个节点从左到右。
##
## 只负责显示与提交选择：选中相邻节点时发一次 node_selected，由上层推进
## RunState 后再调用 show_route 刷新。提交后在下次 show_route 前锁定输入。

signal node_selected(floor_index: int, node_index: int)
## 点击了不能进入的节点时发出，reason 为 REASON_* 之一，同时在画面底部显示提示。
signal node_rejected(floor_index: int, node_index: int, reason: String)
## 提交合法十进制种子（0–2147483647）时发出。
signal seed_submitted(seed_value: int)

const DEFAULT_SEED := 1
const MIN_SEED := 0
const MAX_SEED := 2147483647
const SEED_ERROR_TEXT := "请输入 0-2147483647 的整数种子"

const REASON_PLACEHOLDER := "placeholder"
const REASON_UNREACHABLE := "unreachable"
const HINT_TEXTS := {
	REASON_PLACEHOLDER: "该节点本轮尚未开放",
	REASON_UNREACHABLE: "需要先通过前面的节点",
}
const HINT_SECONDS := 1.6
const INPUT_GRACE_TICKS := 8

const NODE_SIZE := Vector2(30, 36)
const NODE_STEP_X := 36.0
const ORIGIN_X := 28.0
const FLOOR_ROW_Y: Array[float] = [128.0, 76.0, 24.0]
const BORDER := 2.0
const PLACEHOLDER_TEXT := "仅占位"

const TYPE_COLORS := {
	RouteGenerator.TYPE_COMBAT: Color(0.78, 0.33, 0.29),
	RouteGenerator.TYPE_ELITE: Color(0.62, 0.30, 0.70),
	RouteGenerator.TYPE_SHOP: Color(0.85, 0.68, 0.25),
	RouteGenerator.TYPE_REST: Color(0.32, 0.66, 0.42),
	RouteGenerator.TYPE_BOSS: Color(0.55, 0.12, 0.16),
	RouteGenerator.TYPE_EVENT: Color(0.30, 0.52, 0.80),
}
const TYPE_ABBREVIATIONS := {
	RouteGenerator.TYPE_COMBAT: "CMB",
	RouteGenerator.TYPE_ELITE: "ELT",
	RouteGenerator.TYPE_SHOP: "SHP",
	RouteGenerator.TYPE_REST: "RST",
	RouteGenerator.TYPE_BOSS: "BOS",
	RouteGenerator.TYPE_EVENT: "EVT",
}
const UNKNOWN_COLOR := Color(0.5, 0.5, 0.5)
const UNPLAYABLE_COLOR := Color(0.36, 0.36, 0.40)
const HIGHLIGHT_COLOR := Color(1.0, 0.95, 0.55)
const NEXT_NODE_COLOR := Color(0.35, 0.92, 0.98)
const FRAME_COLOR := Color(0.10, 0.09, 0.13)
const VISITED_DARKEN := 0.6

var _nodes := {}
var _route: Array = []
var _current := {"floor_index": -1, "node_index": -1}
var _playable_types: Array = []
var _locked := false
var _hint_ticks_left := 0
var _input_grace_ticks := 0

@onready var _container: Control = $Nodes
@onready var _hint: Label = $Hint
@onready var _seed_input: LineEdit = $SeedInput
@onready var _seed_submit: ColorRect = $SeedSubmit


func _ready() -> void:
	UiFont.apply_tree(self)
	_seed_input.add_theme_font_override("font", UiFont.FONT_10)
	_seed_input.add_theme_font_size_override("font_size", UiFont.SIZE_NORMAL)
	_seed_input.text = str(DEFAULT_SEED)
	_seed_input.text_submitted.connect(_on_seed_text_submitted)
	_seed_input.gui_input.connect(_on_seed_input_gui_input)
	_seed_submit.gui_input.connect(_on_seed_submit_input)
	_hint.visible = false
	for floor_index in RouteGenerator.FLOOR_COUNT:
		var floor_label := Label.new()
		floor_label.name = "Floor%d" % floor_index
		floor_label.text = "%d层" % (floor_index + 1)
		UiFont.apply(floor_label)
		floor_label.position = Vector2(4, FLOOR_ROW_Y[floor_index] + 12)
		floor_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_container.add_child(floor_label)
		for node_index in RouteGenerator.NODES_PER_FLOOR:
			_build_node(floor_index, node_index)


func show_route(
	route: Array,
	current: Dictionary,
	playable_types: Array,
	allow_selection: bool = true
) -> void:
	_route = route
	_current = {
		"floor_index": int(current.get("floor_index", -1)),
		"node_index": int(current.get("node_index", -1)),
	}
	_playable_types = playable_types
	_locked = not allow_selection
	_clear_hint()
	_input_grace_ticks = 0
	visible = true
	for key: Vector2i in _nodes:
		_render_node(key.x, key.y)


## 从选项/契约/重选界面返回地图时启用短暂输入隔离，避免快速二次点击穿到下一地图节点。
func arm_input_grace(ticks: int = INPUT_GRACE_TICKS) -> void:
	_input_grace_ticks = maxi(_input_grace_ticks, ticks)


func set_seed_text(text: String) -> void:
	_seed_input.text = text


func get_seed_text() -> String:
	return _seed_input.text


func submit_seed(raw_text: String) -> bool:
	var parsed := parse_seed(raw_text)
	if parsed < 0:
		_show_hint(SEED_ERROR_TEXT)
		return false
	_clear_hint()
	seed_submitted.emit(parsed)
	return true


static func parse_seed(raw_text: String) -> int:
	var trimmed := raw_text.strip_edges()
	if trimmed.is_empty():
		return -1
	var value := 0
	for index in trimmed.length():
		var code := trimmed.unicode_at(index)
		if code < 48 or code > 57:
			return -1
		var digit := code - 48
		if value > (MAX_SEED - digit) / 10:
			return -1
		value = value * 10 + digit
	return value


func get_node_rect(floor_index: int, node_index: int) -> Control:
	return _nodes.get(Vector2i(floor_index, node_index)) as Control


## 只放行游标的同层下一节点或下一层首个节点；成功后锁定到下次 show_route。
func select_node(floor_index: int, node_index: int) -> bool:
	if _locked:
		return false
	if not is_node_selectable(floor_index, node_index):
		_reject(floor_index, node_index)
		return false
	if not is_node_playable(floor_index, node_index):
		_reject(floor_index, node_index, REASON_PLACEHOLDER)
		return false
	_locked = true
	node_selected.emit(floor_index, node_index)
	return true


func get_hint_text() -> String:
	return _hint.text if _hint.visible else ""


func _reject(floor_index: int, node_index: int, reason := "") -> void:
	if RouteGenerator.node_at(_route, floor_index, node_index).is_empty():
		return
	if reason.is_empty():
		reason = REASON_PLACEHOLDER if not is_node_playable(floor_index, node_index) else REASON_UNREACHABLE
	_show_hint(HINT_TEXTS[reason])
	node_rejected.emit(floor_index, node_index, reason)


func _show_hint(text: String) -> void:
	_hint.text = text
	_hint.visible = true
	_hint_ticks_left = int(HINT_SECONDS * 60.0)


func _clear_hint() -> void:
	_hint.visible = false
	_hint_ticks_left = 0


func _physics_process(_delta: float) -> void:
	if _input_grace_ticks > 0:
		_input_grace_ticks -= 1
	if _hint_ticks_left > 0:
		_hint_ticks_left -= 1
		if _hint_ticks_left == 0:
			_hint.visible = false


func is_node_selectable(floor_index: int, node_index: int) -> bool:
	if RouteGenerator.node_at(_route, floor_index, node_index).is_empty():
		return false
	var cursor_floor: int = _current["floor_index"]
	var cursor_node: int = _current["node_index"]
	if cursor_floor < 0:
		return floor_index == 0 and node_index == 0
	if floor_index == cursor_floor and node_index == cursor_node + 1:
		return true
	# 跨层只允许从本层末节点（含 Boss）进入下一层首个节点。
	return (
		floor_index == cursor_floor + 1
		and node_index == 0
		and cursor_node == RouteGenerator.NODES_PER_FLOOR - 1
	)


func is_node_current(floor_index: int, node_index: int) -> bool:
	return floor_index == _current["floor_index"] and node_index == _current["node_index"]


func is_node_visited(floor_index: int, node_index: int) -> bool:
	var cursor_floor: int = _current["floor_index"]
	if floor_index != cursor_floor:
		return floor_index < cursor_floor
	return node_index < _current["node_index"]


func is_node_playable(floor_index: int, node_index: int) -> bool:
	var entry := RouteGenerator.node_at(_route, floor_index, node_index)
	return not entry.is_empty() and _playable_types.has(entry.get("type"))


func is_node_next(floor_index: int, node_index: int) -> bool:
	return not _locked and is_node_selectable(floor_index, node_index) and is_node_playable(floor_index, node_index)


func get_node_fill_color(floor_index: int, node_index: int) -> Color:
	var node := get_node_rect(floor_index, node_index)
	return (node.get_node("Fill") as ColorRect).color if node != null else Color.TRANSPARENT


func _build_node(floor_index: int, node_index: int) -> void:
	var frame := ColorRect.new()
	frame.name = "Node_%d_%d" % [floor_index, node_index]
	frame.position = Vector2(ORIGIN_X + node_index * NODE_STEP_X, FLOOR_ROW_Y[floor_index])
	frame.size = NODE_SIZE
	frame.color = FRAME_COLOR
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.gui_input.connect(_on_node_input.bind(floor_index, node_index))
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.position = Vector2(BORDER, BORDER)
	fill.size = NODE_SIZE - Vector2(BORDER, BORDER) * 2.0
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(fill)
	fill.add_child(_make_label("Type", 2.0, fill.size.x))
	var placeholder := _make_label("Placeholder", 18.0, fill.size.x)
	placeholder.text = PLACEHOLDER_TEXT
	fill.add_child(placeholder)
	_container.add_child(frame)
	_nodes[Vector2i(floor_index, node_index)] = frame


func _make_label(label_name: String, top: float, width: float) -> Label:
	var label := Label.new()
	label.name = label_name
	UiFont.apply(label, UiFont.SIZE_SMALL)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.position = Vector2(0, top)
	label.size = Vector2(width, 12)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _render_node(floor_index: int, node_index: int) -> void:
	var frame: ColorRect = _nodes[Vector2i(floor_index, node_index)]
	var fill := frame.get_node("Fill") as ColorRect
	var entry := RouteGenerator.node_at(_route, floor_index, node_index)
	frame.visible = not entry.is_empty()
	if entry.is_empty():
		return
	var type: String = entry.get("type", "")
	var playable := _playable_types.has(type)
	var color: Color = TYPE_COLORS.get(type, UNKNOWN_COLOR) if playable else UNPLAYABLE_COLOR
	if is_node_visited(floor_index, node_index):
		color = color.darkened(VISITED_DARKEN)
	fill.color = color
	(fill.get_node("Type") as Label).text = TYPE_ABBREVIATIONS.get(type, type.left(1).to_upper())
	(fill.get_node("Placeholder") as Label).visible = not playable
	if is_node_current(floor_index, node_index):
		frame.color = HIGHLIGHT_COLOR
	elif is_node_next(floor_index, node_index):
		frame.color = NEXT_NODE_COLOR
	else:
		frame.color = FRAME_COLOR


func _on_node_input(event: InputEvent, floor_index: int, node_index: int) -> void:
	if _is_press(event):
		if _input_grace_ticks > 0 or _is_double_press(event):
			get_viewport().set_input_as_handled()
			return
		select_node(floor_index, node_index)
		get_viewport().set_input_as_handled()


func _on_seed_text_submitted(new_text: String) -> void:
	if not visible:
		return
	submit_seed(new_text)


func _on_seed_input_gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		_seed_input.grab_focus()
		_seed_input.select_all()
		if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			DisplayServer.virtual_keyboard_show(
				_seed_input.text,
				_seed_input.get_global_rect(),
				DisplayServer.KEYBOARD_TYPE_NUMBER,
				-1,
				0,
				_seed_input.text.length()
			)
		get_viewport().set_input_as_handled()


func _on_seed_submit_input(event: InputEvent) -> void:
	if not visible:
		return
	if _is_press(event):
		submit_seed(_seed_input.text)
		get_viewport().set_input_as_handled()


static func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	return event is InputEventScreenTouch and event.pressed


static func _is_double_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.double_click
	if event is InputEventScreenTouch:
		return event.double_tap
	return false
