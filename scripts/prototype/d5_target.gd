class_name D5BowTarget
extends Node2D

## D5 抛弃式弓原型的靶标（不合并到 main）。
##
## 只回答「自动瞄准能不能在多个静止/移动目标之间做出可读的选择」：
##   - 静止靶提供稳定的锁敌基准；
##   - 巡逻靶与浮动靶让锁定线每帧都可能换目标，检验可读性；
##   - 靶标不回击、不阻挡玩家，简化到只剩「可受击目标」这一件事。
##
## 死亡后原地淡出，短暂延迟后满血重生，方便反复比较三个变体。

const GROUP := "d5_bow_target"
const BODY_SIZE := Vector2(18.0, 24.0)
const HURT_SIZE := Vector2(22.0, 26.0)
const FLASH_TICKS := 5
const RESPAWN_TICKS := 90
const DEATH_FADE_TICKS := 14

@export var display_name := "靶标":
	set(value):
		display_name = value
		queue_redraw()
@export var max_health := 30
@export_enum("Static", "Patrol", "Bob") var motion_kind := 0
@export var patrol_from := 0.0
@export var patrol_to := 0.0
@export var patrol_speed := 45.0
@export var bob_height := 18.0
@export var bob_speed := 2.2
@export var body_color := Color(0.72, 0.2, 0.55, 1.0)

var _health := 30
var _flash_ticks := 0
var _respawn_ticks := 0
var _elapsed := 0.0
var _base_position := Vector2.ZERO
var _patrol_span := 0.0
var _patrol_phase := 0.0

@onready var _font: Font = UiFont.FONT_8


func _ready() -> void:
	add_to_group(GROUP)
	_health = max_health
	_base_position = position
	_patrol_span = maxf(patrol_to - patrol_from, 1.0)
	# 让每个巡逻靶从不同相位出发，避免同屏目标完全同步。
	_patrol_phase = fposmod(global_position.x, _patrol_span)
	queue_redraw()


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _flash_ticks > 0:
		_flash_ticks -= 1
	if _respawn_ticks > 0:
		_respawn_ticks -= 1
		if _respawn_ticks == 0:
			_respawn()
		queue_redraw()
		return
	_advance_motion(delta)
	queue_redraw()


func _advance_motion(delta: float) -> void:
	match motion_kind:
		1:
			_patrol_phase = fposmod(_patrol_phase + patrol_speed * delta, _patrol_span * 2.0)
			var ping := _patrol_phase if _patrol_phase <= _patrol_span else _patrol_span * 2.0 - _patrol_phase
			position.x = patrol_from + ping
		2:
			position.y = _base_position.y + sin(_elapsed * bob_speed) * bob_height * 0.5


func get_lock_point() -> Vector2:
	return get_visual_anchor()


func get_visual_anchor() -> Vector2:
	return global_position.round()


func get_hurt_box() -> Rect2:
	var anchor := get_visual_anchor()
	return Rect2(anchor - HURT_SIZE * 0.5, HURT_SIZE)


func get_display_name() -> String:
	return display_name


func get_health() -> int:
	return _health


func get_max_health() -> int:
	return max_health


func is_targetable() -> bool:
	return _health > 0 and _respawn_ticks == 0


func is_flashing() -> bool:
	return _flash_ticks > 0


## 命中唯一入口。返回本次是否真的扣了血。
func take_damage(amount: int) -> bool:
	if amount <= 0 or not is_targetable():
		return false
	_health = maxi(_health - amount, 0)
	_flash_ticks = FLASH_TICKS
	if _health == 0:
		_respawn_ticks = RESPAWN_TICKS
	queue_redraw()
	return true


func reset_target() -> void:
	_health = max_health
	_respawn_ticks = 0
	_flash_ticks = 0
	position = _base_position
	queue_redraw()


func _respawn() -> void:
	_health = max_health
	_flash_ticks = 0
	position = _base_position
	_patrol_phase = fposmod(global_position.x, _patrol_span)
	queue_redraw()


func _draw() -> void:
	var color := Color(1.0, 0.95, 0.98) if _flash_ticks > 0 else body_color
	var alpha := 1.0
	if _respawn_ticks > 0:
		# 死亡后先闪一下再按剩余重生时间淡出。
		var fade_ticks := mini(RESPAWN_TICKS - _respawn_ticks, DEATH_FADE_TICKS)
		alpha = 1.0 - float(fade_ticks) / float(DEATH_FADE_TICKS)
	var rect := Rect2(-BODY_SIZE * 0.5, BODY_SIZE)
	if alpha > 0.02:
		draw_rect(rect, Color(color, alpha))
		# 朝玩家的单眼，让「靶标」看起来是对着玩家而不是装饰块。
		draw_rect(Rect2(-5, -6, 4, 4), Color(0.08, 0.08, 0.12, alpha))
		draw_rect(Rect2(-5, -6, 2, 2), Color(0.95, 0.98, 1.0, alpha))
		# 顶部血条。
		var bar := Rect2(-11, -18, 22, 3)
		draw_rect(bar, Color(0.08, 0.08, 0.12, alpha))
		var fill := maxf(float(_health) / float(maxi(max_health, 1)), 0.0)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * fill, bar.size.y)),
			Color(0.95, 0.42, 0.36, alpha))
	# 名称用 8px 字体，320×180 下只占一行。
	var name_color := Color(0.78, 0.84, 0.9, 0.95 if alpha > 0.3 else 0.35)
	draw_string(_font, Vector2(-24, -22), display_name,
		HORIZONTAL_ALIGNMENT_CENTER, 48, UiFont.SIZE_SMALL, name_color)
