class_name EnemyProjectile
extends Node2D

## 敌方弹道的轻量占位体（#45）。
##
## 不建 Area2D/刚体：位置由 BattleRoom 的弹道对象池复用，判定统一走
## HitboxResolver 的 AABB。命中玩家、撞墙/地面或飞出场地后立即交还对象池。
## 由 RoomCombat 在同一战斗 tick 推进、清除与结算碰伤。

const DEFAULT_SIZE := Vector2(10.0, 6.0)
const PLACEHOLDER_COLOR := Color(0.98, 0.55, 0.28, 1.0)

var velocity: Vector2 = Vector2.ZERO
var damage: int = 0
var projectile_size: Vector2 = DEFAULT_SIZE
var _base_velocity := Vector2.ZERO
var _active := false

@onready var _body: ColorRect = $Body


func _ready() -> void:
	deactivate()


func activate(origin: Vector2, motion: Vector2, amount: int, size: Vector2) -> void:
	global_position = origin
	_base_velocity = motion
	velocity = motion
	damage = maxi(amount, 0)
	projectile_size = size if size.x > 0.0 and size.y > 0.0 else DEFAULT_SIZE
	_active = true
	visible = true
	_apply_visual()


## 归还对象池时停用表现与计时；节点保留在房间下等待复用。
func deactivate() -> void:
	_active = false
	_base_velocity = Vector2.ZERO
	velocity = Vector2.ZERO
	damage = 0
	projectile_size = DEFAULT_SIZE
	visible = false


func is_active() -> bool:
	return _active


## 世界整数像素受击框，尺寸为 projectile_size。
func get_hurt_box() -> Rect2:
	var anchor := global_position.round()
	return Rect2(anchor - projectile_size * 0.5, projectile_size)


func advance(delta: float, speed_scale: float) -> void:
	velocity = _base_velocity * speed_scale
	global_position += velocity * delta


func escaped_field(bounds: Rect2) -> bool:
	var box := get_hurt_box()
	return box.end.x <= bounds.position.x \
		or box.position.x >= bounds.end.x \
		or box.end.y <= bounds.position.y \
		or box.position.y >= bounds.end.y


func _apply_visual() -> void:
	if _body == null:
		return
	_body.position = -projectile_size * 0.5
	_body.size = projectile_size
	_body.color = PLACEHOLDER_COLOR
