class_name HealthHud
extends CanvasLayer

## 画面角落的生命格：三块原生色块，由玩家 health_changed 信号驱动（#11）。
##
## 只在屏幕坐标绘制，不随摄像机移动。满格为亮红，空格为暗色占位，
## 因此任何时候都能数出「还剩几格生命」。

const FILLED_COLOR := Color(0.86, 0.27, 0.32, 1.0)
const EMPTY_COLOR := Color(0.25, 0.22, 0.28, 1.0)
const SLOT_COUNT := 3

@export var player_path: NodePath

var _player: Player
var _filled_count: int = 0
var _max_health: int = SLOT_COUNT
var _health_text := Label.new()

@onready var _slots: Array[ColorRect] = [
	$Lives/Block1 as ColorRect,
	$Lives/Block2 as ColorRect,
	$Lives/Block3 as ColorRect,
]


func _ready() -> void:
	_health_text.name = "HealthCount"
	_health_text.add_theme_font_size_override("font_size", 10)
	_health_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Lives.add_child(_health_text)
	_player = get_node_or_null(player_path) as Player
	if _player != null:
		_player.health_changed.connect(_on_health_changed)
		_render(_player.get_health(), _player.get_max_health())
	else:
		_render(0, SLOT_COUNT)


func get_filled_count() -> int:
	return _filled_count


## 最大生命不等于 3 时改用数值文本，避免把 10× 刻度硬塞进三格。
func is_using_text() -> bool:
	return _max_health != SLOT_COUNT


func get_health_text() -> String:
	return _health_text.text


func get_displayed_max_health() -> int:
	return _max_health


func is_slot_filled(index: int) -> bool:
	return index >= 0 and index < _filled_count


func get_slot_color(index: int) -> Color:
	if index < 0 or index >= _slots.size():
		return Color.TRANSPARENT
	return _slots[index].color


func _on_health_changed(current_health: int, max_health: int) -> void:
	_render(current_health, max_health)


func _render(current_health: int, max_health: int) -> void:
	_max_health = max_health
	_filled_count = clampi(current_health, 0, max_health)
	var use_slots := not is_using_text()
	_health_text.visible = not use_slots
	if not use_slots:
		_health_text.text = "%d / %d" % [_filled_count, max_health]
	for index in _slots.size():
		_slots[index].visible = use_slots
		_slots[index].color = FILLED_COLOR if index < _filled_count else EMPTY_COLOR
