class_name EnemyProjectile
extends Node2D

## 敌方弹道的轻量占位体（#45）。
##
## 不建 Area2D/刚体：位置由 BattleRoom 的弹道对象池复用，判定统一走
## HitboxResolver 的 AABB。命中玩家、撞墙/地面或飞出场地后立即交还对象池。
## 物理推进跟随房间的顿帧门：顿帧期间弹道同步冻结。

const DEFAULT_SIZE := Vector2(10.0, 6.0)
const PLACEHOLDER_COLOR := Color(0.98, 0.55, 0.28, 1.0)

var velocity: Vector2 = Vector2.ZERO
var damage: int = 0
var projectile_size: Vector2 = DEFAULT_SIZE
## 由房间注入并做鸭子类型调用；不写 BattleRoom 类型，避免与房间脚本形成循环依赖。
var _room
var _active := false

@onready var _body: ColorRect = $Body


func _ready() -> void:
	deactivate()


## 从对象池取出后由房间调用：写位置、速度、伤害与尺寸，并开启物理推进。
func activate(
	room, origin: Vector2, motion: Vector2, amount: int, size: Vector2
) -> void:
	_room = room
	global_position = origin
	velocity = motion
	damage = maxi(amount, 0)
	projectile_size = size if size.x > 0.0 and size.y > 0.0 else DEFAULT_SIZE
	_active = true
	visible = true
	set_physics_process(true)
	_apply_visual()


## 归还对象池时停用表现与计时；节点保留在房间下等待复用。
func deactivate() -> void:
	_active = false
	_room = null
	velocity = Vector2.ZERO
	damage = 0
	projectile_size = DEFAULT_SIZE
	visible = false
	set_physics_process(false)


func is_active() -> bool:
	return _active


## 世界整数像素受击框，尺寸为 projectile_size。
func get_hurt_box() -> Rect2:
	var anchor := global_position.round()
	return Rect2(anchor - projectile_size * 0.5, projectile_size)


func _physics_process(delta: float) -> void:
	if not _active:
		return
	if _room == null or not is_instance_valid(_room):
		deactivate()
		return
	if _room.is_combat_tick_frozen():
		return

	global_position += velocity * delta
	if _hits_player():
		_room.release_enemy_projectile(self)
		return
	if _escaped_field():
		_room.release_enemy_projectile(self)


func _hits_player() -> bool:
	var player: Player = _room.get_player()
	if player == null or not is_instance_valid(player):
		return false
	if not HitboxResolver.overlaps(player.get_hurt_box(), get_hurt_box()):
		return false
	player.take_damage(damage, global_position)
	return true


func _escaped_field() -> bool:
	var bounds: Rect2 = _room.get_projectile_bounds()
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
