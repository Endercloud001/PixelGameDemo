class_name Enemy
extends CharacterBody2D

## 紫红色占位敌人（#11）：只做水平追击与接触伤害，不实现受击与死亡（留给 #12）。
##
## 追击语义与实际接触判定彼此独立：
##   - 追击在「中心横距 > 停止距离」时以固定速度贴近，距离不足时原地停住；
##   - 接触框是 16×16 基准框每边收 2 px 的 12×12 矩形，只有真正 AABB 重叠才触发伤害。
## 因此两者之间天然留出一段「视觉上擦到但判定未接触」的距离带。
##
## 敌人与玩家互不阻挡（碰撞层分离），但双方都与场景地面、墙体做真实物理。

const BODY_SIZE := Vector2(20.0, 20.0)
const PLACEHOLDER_COLOR := Color(0.72, 0.2, 0.55, 1.0)
const CONTACT_BASE_BOX := Rect2(-8.0, -8.0, 16.0, 16.0)

const DEFAULT_MOVE_SPEED := 30.0
const DEFAULT_STOP_DISTANCE := 24.0
const DEFAULT_CONTACT_DAMAGE := 1
const DEFAULT_CONTACT_INSET_PIXELS := 2
const DEFAULT_CONTACT_COOLDOWN_TICKS := 60
const DEFAULT_FALL_GRAVITY := 1350.0
# 场地内侧（左右墙内表面）减去 20×20 身体的一半宽度，敌人不会跨出场地。
const DEFAULT_FIELD_MIN_X := 18.0
const DEFAULT_FIELD_MAX_X := 622.0

@export var move_speed: float = DEFAULT_MOVE_SPEED
@export var stop_distance: float = DEFAULT_STOP_DISTANCE
@export var contact_damage: int = DEFAULT_CONTACT_DAMAGE
@export var contact_inset_pixels: int = DEFAULT_CONTACT_INSET_PIXELS
@export var contact_cooldown_ticks: int = DEFAULT_CONTACT_COOLDOWN_TICKS
@export var fall_gravity: float = DEFAULT_FALL_GRAVITY
@export var field_min_x: float = DEFAULT_FIELD_MIN_X
@export var field_max_x: float = DEFAULT_FIELD_MAX_X

var _target: Node2D
var _contact_cooldown: int = 0
var _facing: int = -1
var _moving_toward_target: bool = false

@onready var _visual: Node2D = $Visual


func _ready() -> void:
	_apply_facing()


func set_target(target: Node2D) -> void:
	_target = target


func get_target() -> Node2D:
	return _target


func get_facing() -> int:
	return _facing


## 渲染与判定共用的整像素视觉锚点（与玩家同一套规则）。
func get_visual_anchor() -> Vector2:
	return global_position.round()


## 未偏移、朝右的接触基准框（16×16）。
func get_contact_base_box() -> Rect2:
	return CONTACT_BASE_BOX


## 实际接触框（世界整数像素）：16×16 基准框每边收缩 contact_inset_pixels。
func get_contact_box() -> Rect2:
	return HitboxResolver.resolve(
		CONTACT_BASE_BOX,
		get_visual_anchor(),
		_facing,
		HitboxOffsets.uniform(-contact_inset_pixels)
	)


func get_contact_damage() -> int:
	return contact_damage


## 接触冷却是否已结束；只有冷却结束的接触才能结算伤害。
func can_contact_attack() -> bool:
	return _contact_cooldown <= 0


func get_contact_cooldown_ticks() -> int:
	return _contact_cooldown


## 成功接触玩家后开始冷却，避免同一次贴身逐帧掉血。
func notify_contact_landed() -> void:
	_contact_cooldown = contact_cooldown_ticks


## 本 tick 中心横距是否已经近到停步。
func is_within_stop_distance() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	return absf(_target_x() - global_position.x) < stop_distance


func _physics_process(delta: float) -> void:
	if _contact_cooldown > 0:
		_contact_cooldown -= 1

	_update_chase()
	_apply_gravity(delta)
	move_and_slide()
	_clamp_after_move()
	_update_visual_anchor()


func _target_x() -> float:
	if _target == null or not is_instance_valid(_target):
		return global_position.x
	return _target.global_position.x


## 只在中心横距大于停止距离时贴近；停步时水平速度清零，不继续挤压。
func _update_chase() -> void:
	_moving_toward_target = false
	if _target == null or not is_instance_valid(_target):
		velocity.x = 0.0
		return

	var target_x := _target_x()
	var distance := absf(target_x - global_position.x)
	if distance > stop_distance:
		var direction := signf(target_x - global_position.x)
		velocity.x = direction * move_speed
		_moving_toward_target = true
		_facing = 1 if direction > 0.0 else -1
		_apply_facing()
	else:
		velocity.x = 0.0


func _update_visual_anchor() -> void:
	_visual.position = get_visual_anchor() - global_position


func _apply_facing() -> void:
	if _visual == null:
		return
	_visual.scale.x = _facing


func _apply_gravity(delta: float) -> void:
	velocity.y += fall_gravity * delta


## 追击时最多贴到停止距离为止；先停下再谈接触判定。
func _clamp_after_move() -> void:
	if _moving_toward_target:
		var target_x := _target_x()
		var direction := signf(target_x - global_position.x)
		var limit := target_x - direction * stop_distance
		if (direction > 0.0 and global_position.x > limit) \
			or (direction < 0.0 and global_position.x < limit):
			global_position.x = limit
	global_position.x = clampf(global_position.x, field_min_x, field_max_x)
