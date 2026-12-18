class_name HealthHud
extends CanvasLayer

signal pause_requested

# 每行九位，从左到右绘制 2px 像素。避免依赖字体中的图标字形。
const ICONS := {
	"heart": [0, 198, 495, 511, 511, 254, 124, 56, 16],
	"combat": [257, 387, 198, 108, 56, 170, 68, 170, 257],
	"event": [124, 198, 198, 12, 24, 48, 0, 48, 48],
	"shop": [108, 56, 124, 238, 455, 471, 455, 238, 124],
	"elite": [257, 387, 511, 254, 146, 146, 254, 124, 84],
	"rest": [16, 24, 88, 124, 108, 56, 0, 198, 124],
	"boss": [16, 273, 443, 511, 427, 511, 254, 0, 254],
}
const WEAPONS := {"longsword": "长剑", "dual_blades": "双刀", "bow": "弓", "staff": "法杖"}

const FILLED_COLOR := Color(0.86, 0.27, 0.32, 1.0)
const EMPTY_COLOR := Color(0.25, 0.22, 0.28, 1.0)
const SLOT_COUNT := 3
## 锁血保护触发后的短暂高亮帧数；由物理 tick 推进，便于无头回归断言。
const LAST_STAND_FLASH_TICKS := 12
const LAST_STAND_BADGE_TICKS := 75
const LAST_STAND_FLASH_COLOR := Color(1.0, 0.88, 0.35, 1.0)
const TEXT_NORMAL_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const LAST_STAND_STATUS_PREFIX := "锁血"
const MECHANISM_WIDTH := 72
const MECHANISM_ROWS := {
	"overheat": {"text": "过热", "color": Color(0.94, 0.46, 0.28)},
	"charge": {"text": "充能", "color": Color(0.52, 0.76, 1.0)},
}

@export var player_path: NodePath

var _player: Player
var _filled_count: int = 0
var _max_health: int = SLOT_COUNT
var _health_text := Label.new()
var _last_stand_charges: int = 0
var _flash_remaining_ticks: int = 0
var _badge_ticks: int = 0
var _lock_badge := Panel.new()
var _mechanism_rows: Dictionary = {}
var _mechanism_state: Dictionary = {}
var _barrier_text := Label.new()

@onready var _slots: Array[ColorRect] = [
	$Lives/Block1 as ColorRect,
	$Lives/Block2 as ColorRect,
	$Lives/Block3 as ColorRect,
]


func _ready() -> void:
	$Bar/Pause.pressed.connect(func(): pause_requested.emit())
	$Bar.draw.connect(_draw_icon.bind($Bar, "heart", Vector2(8, 10), FILLED_COLOR))
	for i in RouteGenerator.NODES_PER_FLOOR:
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(24, 32)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		$Bar/Route.add_child(icon)
		var current := ColorRect.new()
		current.name = "Current"
		current.color = LAST_STAND_FLASH_COLOR
		current.position = Vector2(1, 27)
		current.size = Vector2(22, 3)
		current.mouse_filter = Control.MOUSE_FILTER_IGNORE
		current.hide()
		icon.add_child(current)
		icon.draw.connect(_draw_route_icon.bind(icon))
	_health_text.name = "HealthCount"
	UiFont.apply_emphasis(_health_text, TEXT_NORMAL_COLOR)
	_health_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Lives.add_child(_health_text)
	_setup_lock_badge()
	_setup_mechanism_rows()
	set_ui_theme(UiThemeCatalog.get_theme(UiThemeCatalog.read_preference(TouchSettings.PREFERENCES_PATH)))
	_player = get_node_or_null(player_path) as Player
	if _player != null:
		set_weapon(_player.get_weapon_id())
		_player.health_changed.connect(_on_health_changed)
		_player.last_stand_charges_changed.connect(_on_last_stand_charges_changed)
		_player.last_stand_triggered.connect(_on_last_stand_triggered)
		_player.barrier_changed.connect(_on_barrier_changed)
		_last_stand_charges = _player.get_last_stand_charges()
		_render(_player.get_health(), _player.get_max_health())
		_on_barrier_changed(_player.get_barrier())
	else:
		_render(0, SLOT_COUNT)


## 锁血高亮按物理 tick 衰减，不受渲染暂停影响，也便于测试逐帧断言。
func _physics_process(_delta: float) -> void:
	_render_mechanisms()
	if _badge_ticks > 0:
		_badge_ticks -= 1
		_lock_badge.visible = _badge_ticks > 0
	if _flash_remaining_ticks <= 0:
		return
	_flash_remaining_ticks -= 1
	if _flash_remaining_ticks == 0:
		_health_text.modulate = TEXT_NORMAL_COLOR


func set_ui_theme(value: Theme) -> void:
	$Bar.theme = value
	_health_text.add_theme_color_override("font_color", value.get_color("font_color", "Label"))
	for icon: Control in $Bar/Route.get_children():
		icon.queue_redraw()


func _setup_lock_badge() -> void:
	_lock_badge.name = "LastStandBadge"
	_lock_badge.position = Vector2(8, 76)
	_lock_badge.size = Vector2(100, 26)
	_lock_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#240d2c")
	panel.border_color = LAST_STAND_FLASH_COLOR
	panel.set_border_width_all(1)
	_lock_badge.add_theme_stylebox_override("panel", panel)
	_lock_badge.hide()
	add_child(_lock_badge)
	var text := Label.new()
	text.name = "Label"
	text.text = "锁血 0"
	text.position = Vector2(26, 2)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_emphasis(text, LAST_STAND_FLASH_COLOR)
	_lock_badge.add_child(text)
	_lock_badge.draw.connect(func():
		_lock_badge.draw_polyline(PackedVector2Array([
			Vector2(11, 5), Vector2(19, 8), Vector2(19, 13),
			Vector2(15, 19), Vector2(11, 17), Vector2(7, 13), Vector2(7, 8), Vector2(11, 5),
		]), LAST_STAND_FLASH_COLOR, 2)
		_lock_badge.draw_polyline(PackedVector2Array([
			Vector2(14, 7), Vector2(10, 12), Vector2(14, 12), Vector2(11, 17),
		]), LAST_STAND_FLASH_COLOR, 1)
	)


func _setup_mechanism_rows() -> void:
	var stack := VBoxContainer.new()
	stack.name = "Mechanisms"
	stack.position = Vector2(-16, 32)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 1)
	$Lives.add_child(stack)
	for kind: String in MECHANISM_ROWS:
		var row := HBoxContainer.new()
		row.name = kind
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var label := Label.new()
		label.text = MECHANISM_ROWS[kind].text
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UiFont.apply_emphasis(label)
		row.add_child(label)
		var track := ColorRect.new()
		track.color = EMPTY_COLOR
		track.custom_minimum_size = Vector2(MECHANISM_WIDTH, 5)
		track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(track)
		var fill := ColorRect.new()
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(fill)
		_mechanism_rows[kind] = {"row": row, "fill": fill}
		row.hide()
		stack.add_child(row)
	_barrier_text.name = "Barrier"
	_barrier_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_emphasis(_barrier_text, Color(0.63, 0.9, 1.0))
	_barrier_text.hide()
	stack.add_child(_barrier_text)


func _render_mechanisms() -> void:
	if not is_instance_valid(_player):
		return
	var state := _player.weapon_actions.staff_mechanism_bars() if _player.get_health() > 0 else {}
	if _mechanism_state == state:
		return
	_mechanism_state = state
	for kind: String in _mechanism_rows:
		var controls: Dictionary = _mechanism_rows[kind]
		controls.row.visible = state.has(kind)
		if state.has(kind):
			controls.fill.size = Vector2(roundf(MECHANISM_WIDTH * clampf(state[kind].ratio, 0.0, 1.0)), 5)
			controls.fill.color = LAST_STAND_FLASH_COLOR if state[kind].highlight else MECHANISM_ROWS[kind].color


func _on_barrier_changed(amount: int) -> void:
	_barrier_text.visible = amount > 0
	_barrier_text.text = "屏障 %d" % amount


func get_filled_count() -> int:
	return _filled_count


## 保留训练房三格模式的判定。顶部数字在两种模式下都显示。
func is_using_text() -> bool:
	return _max_health != SLOT_COUNT


func get_health_text() -> String:
	return _health_text.text


func get_displayed_max_health() -> int:
	return _max_health


## 当前显示的锁血保护剩余次数；训练房默认 0。
func get_last_stand_charges() -> int:
	return _last_stand_charges


## 有剩余次数时返回「锁血N」，次数耗尽或训练房未注入时返回空串（保持界面简洁）。
func get_last_stand_status_text() -> String:
	if _last_stand_charges <= 0:
		return ""
	return "%s%d" % [LAST_STAND_STATUS_PREFIX, _last_stand_charges]


func is_last_stand_flashing() -> bool:
	return _flash_remaining_ticks > 0


func is_last_stand_badge_visible() -> bool:
	return _lock_badge.visible


func get_last_stand_badge_text() -> String:
	return (_lock_badge.get_node("Label") as Label).text


func is_slot_filled(index: int) -> bool:
	return index >= 0 and index < _filled_count


func get_slot_color(index: int) -> Color:
	if index < 0 or index >= _slots.size():
		return Color.TRANSPARENT
	return _slots[index].color


func _on_health_changed(current_health: int, max_health: int) -> void:
	_render(current_health, max_health)


func _on_last_stand_charges_changed(remaining: int) -> void:
	_last_stand_charges = remaining
	if _player != null:
		_render(_player.get_health(), _player.get_max_health())


func _on_last_stand_triggered() -> void:
	_flash_remaining_ticks = LAST_STAND_FLASH_TICKS
	_health_text.modulate = LAST_STAND_FLASH_COLOR
	_badge_ticks = LAST_STAND_BADGE_TICKS
	_lock_badge.get_node("Label").text = "锁血 %d" % _last_stand_charges
	_lock_badge.show()


func _render(current_health: int, max_health: int) -> void:
	_max_health = max_health
	_filled_count = clampi(current_health, 0, max_health)
	var use_slots := not is_using_text()
	_health_text.position.x = 58 if use_slots else 0
	_health_text.text = "%d / %d" % [_filled_count, max_health]
	var status := get_last_stand_status_text()
	if not status.is_empty():
		_health_text.text += " " + status
	for index in _slots.size():
		_slots[index].visible = use_slots
		_slots[index].color = FILLED_COLOR if index < _filled_count else EMPTY_COLOR



func set_currency(amount: int) -> void:
	$Bar/Currency.text = "古币 %d" % amount


func set_weapon(weapon_id: String) -> void:
	$Bar/Weapon.text = WEAPONS.get(weapon_id, weapon_id)


func set_route_progress(nodes: Array, current_index: int) -> void:
	for i in $Bar/Route.get_child_count():
		var icon: Control = $Bar/Route.get_child(i)
		var entry: Variant = nodes[i] if i < nodes.size() else ""
		icon.set_meta("kind", entry.get("type", "") if entry is Dictionary else entry)
		icon.get_node("Current").visible = i == current_index
		icon.queue_redraw()


func _draw_route_icon(icon: Control) -> void:
	var kind: String = icon.get_meta("kind", "")
	var tint := icon.get_theme_color("font_color", "Label")
	if icon.get_node("Current").visible:
		tint = icon.get_theme_stylebox("panel", "Panel").border_color
		icon.get_node("Current").color = tint
	_draw_icon(icon, kind, Vector2(3, 4), tint)


func _draw_icon(canvas: Control, kind: String, origin: Vector2, tint: Color) -> void:
	var rows: Array = ICONS.get(kind, [])
	for y in rows.size():
		for x in 9:
			if rows[y] & (1 << x):
				canvas.draw_rect(Rect2(origin + Vector2(x, y) * 2, Vector2(2, 2)), tint)
