class_name HealthHud
extends CanvasLayer

## 画面角落的生命格：三块原生色块，由玩家 health_changed 信号驱动（#11）。
##
## 只在屏幕坐标绘制，不随摄像机移动。满格为亮红，空格为暗色占位，
## 因此任何时候都能数出「还剩几格生命」。

const FILLED_COLOR := Color(0.86, 0.27, 0.32, 1.0)
const EMPTY_COLOR := Color(0.25, 0.22, 0.28, 1.0)
const SLOT_COUNT := 3
## 锁血保护触发后的短暂高亮帧数；由物理 tick 推进，便于无头回归断言。
const LAST_STAND_FLASH_TICKS := 12
const LAST_STAND_FLASH_COLOR := Color(1.0, 0.88, 0.35, 1.0)
const TEXT_NORMAL_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const LAST_STAND_STATUS_PREFIX := "锁血"

@export var player_path: NodePath

var _player: Player
var _filled_count: int = 0
var _max_health: int = SLOT_COUNT
var _health_text := Label.new()
var _last_stand_charges: int = 0
var _flash_remaining_ticks: int = 0

@onready var _slots: Array[ColorRect] = [
	$Lives/Block1 as ColorRect,
	$Lives/Block2 as ColorRect,
	$Lives/Block3 as ColorRect,
]


func _ready() -> void:
	_health_text.name = "HealthCount"
	UiFont.apply_emphasis(_health_text, TEXT_NORMAL_COLOR)
	_health_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Lives.add_child(_health_text)
	_player = get_node_or_null(player_path) as Player
	if _player != null:
		_player.health_changed.connect(_on_health_changed)
		_player.last_stand_charges_changed.connect(_on_last_stand_charges_changed)
		_player.last_stand_triggered.connect(_on_last_stand_triggered)
		_last_stand_charges = _player.get_last_stand_charges()
		_render(_player.get_health(), _player.get_max_health())
	else:
		_render(0, SLOT_COUNT)


## 锁血高亮按物理 tick 衰减，不受渲染暂停影响，也便于测试逐帧断言。
func _physics_process(_delta: float) -> void:
	if _flash_remaining_ticks <= 0:
		return
	_flash_remaining_ticks -= 1
	if _flash_remaining_ticks == 0:
		_health_text.modulate = TEXT_NORMAL_COLOR


func get_filled_count() -> int:
	return _filled_count


## 最大生命不等于 3 时改用数值文本，避免把 10× 刻度硬塞进三格。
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


func _render(current_health: int, max_health: int) -> void:
	_max_health = max_health
	_filled_count = clampi(current_health, 0, max_health)
	var use_slots := not is_using_text()
	_health_text.visible = not use_slots
	if not use_slots:
		_health_text.text = "%d / %d" % [_filled_count, max_health]
		var status := get_last_stand_status_text()
		if not status.is_empty():
			_health_text.text += " " + status
	for index in _slots.size():
		_slots[index].visible = use_slots
		_slots[index].color = FILLED_COLOR if index < _filled_count else EMPTY_COLOR
