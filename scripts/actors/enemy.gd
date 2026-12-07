class_name Enemy
extends CharacterBody2D

## 紫红色占位敌人（#11 追击与接触伤害，#12 受击与死亡）。
##
## 追击语义与实际接触判定彼此独立：
##   - 追击在「中心横距 > 停止距离」时以固定速度贴近，距离不足时原地停住；
##   - 接触框是 16×16 基准框每边收 2 px 的 12×12 矩形，只有真正 AABB 重叠才触发伤害。
## 因此两者之间天然留出一段「视觉上擦到但判定未接触」的距离带。
##
## 受击与死亡同样只由数值状态驱动：
##   - 非致死命中：闪白 + 远离攻击者的 160 px/s 击退 + 5 个物理 tick 的硬直，硬直内不追击；
##   - 生命归零：进入死亡，18 个物理 tick 内灰度与透明度线性渐变，结束时移除节点；
##   - 死亡与非致死受击都不再参与命中判定，死亡还会立即交出接触能力。
##
## 闪白与灰度/淡出通过 Visual 上的轻量 CanvasItem shader 参数完成，不引入额外绘制。
##
## 敌人与玩家互不阻挡（碰撞层分离），但双方都与场景地面、墙体做真实物理。

const BODY_SIZE := Vector2(20.0, 20.0)
const PLACEHOLDER_COLOR := Color(0.72, 0.2, 0.55, 1.0)
const CONTACT_BASE_BOX := Rect2(-8.0, -8.0, 16.0, 16.0)
const HURT_BASE_BOX := Rect2(-10.0, -10.0, 20.0, 20.0)

const DEFAULT_MOVE_SPEED := 30.0
const DEFAULT_STOP_DISTANCE := 24.0
const DEFAULT_CONTACT_DAMAGE := 10
const DEFAULT_CONTACT_INSET_PIXELS := 2
const DEFAULT_CONTACT_COOLDOWN_TICKS := 60
const DEFAULT_FALL_GRAVITY := 1350.0
# 场地内侧（左右墙内表面）减去 20×20 身体的一半宽度，敌人不会跨出场地。
const DEFAULT_FIELD_MIN_X := 18.0
const DEFAULT_FIELD_MAX_X := 622.0

const DEFAULT_MAX_HEALTH := 30
const DEFAULT_HURTBOX_OUTSET_PIXELS := 2
const DEFAULT_HITSTUN_TICKS := 5
const DEFAULT_KNOCKBACK_SPEED := 160.0
const DEFAULT_DEATH_FADE_TICKS := 18

const SHADER_FLASH := "flash"
const SHADER_GRAYSCALE := "grayscale"
const SHADER_ALPHA := "alpha"

## 生命变化供后续 HUD 或表现层订阅；本票只发出，不消费。
signal health_changed(current_health: int, max_health: int)

## 独立敌人淡出后自行释放。房间可接管此终点，卸下敌人并安排下一次出生。
var on_death_fade_finished: Callable = queue_free

const PARAMETER_DEFAULTS := {
	"enemy.contact_box": CONTACT_BASE_BOX,
	"enemy.hurt_box": HURT_BASE_BOX,
	"enemy.move_speed": DEFAULT_MOVE_SPEED,
	"enemy.stop_distance": DEFAULT_STOP_DISTANCE,
	"enemy.contact_damage": DEFAULT_CONTACT_DAMAGE,
	"enemy.contact_inset_pixels": DEFAULT_CONTACT_INSET_PIXELS,
	"enemy.contact_cooldown_ticks": DEFAULT_CONTACT_COOLDOWN_TICKS,
	"enemy.fall_gravity": DEFAULT_FALL_GRAVITY,
	"enemy.field_min_x": DEFAULT_FIELD_MIN_X,
	"enemy.field_max_x": DEFAULT_FIELD_MAX_X,
	"enemy.max_health": DEFAULT_MAX_HEALTH,
	"enemy.hurtbox_outset_pixels": DEFAULT_HURTBOX_OUTSET_PIXELS,
	"enemy.hitstun_ticks": DEFAULT_HITSTUN_TICKS,
	"enemy.knockback_speed": DEFAULT_KNOCKBACK_SPEED,
	"enemy.death_fade_ticks": DEFAULT_DEATH_FADE_TICKS,
}

var parameters := FeelParameters.new(PARAMETER_DEFAULTS)
## 绑定房间共享表后，导出属性只读；调参统一走面板的 edit/restore 提交。
var _parameters_bound := false
var _scene_bounds_applied := false

@export var contact_box: Rect2 = CONTACT_BASE_BOX:
	get: return parameters.rect("enemy.contact_box")
	set(value): _edit_parameter("enemy.contact_box", value)
@export var hurt_box: Rect2 = HURT_BASE_BOX:
	get: return parameters.rect("enemy.hurt_box")
	set(value): _edit_parameter("enemy.hurt_box", value)
@export var move_speed: float = DEFAULT_MOVE_SPEED:
	get: return parameters.read("enemy.move_speed")
	set(value): _edit_parameter("enemy.move_speed", value)
@export var stop_distance: float = DEFAULT_STOP_DISTANCE:
	get: return parameters.read("enemy.stop_distance")
	set(value): _edit_parameter("enemy.stop_distance", value)
@export var contact_damage: int = DEFAULT_CONTACT_DAMAGE:
	get: return parameters.read("enemy.contact_damage")
	set(value): _edit_parameter("enemy.contact_damage", value)
@export var contact_inset_pixels: int = DEFAULT_CONTACT_INSET_PIXELS:
	get: return parameters.read("enemy.contact_inset_pixels")
	set(value): _edit_parameter("enemy.contact_inset_pixels", value)
@export var contact_cooldown_ticks: int = DEFAULT_CONTACT_COOLDOWN_TICKS:
	get: return parameters.read("enemy.contact_cooldown_ticks")
	set(value): _edit_parameter("enemy.contact_cooldown_ticks", value)
@export var fall_gravity: float = DEFAULT_FALL_GRAVITY:
	get: return parameters.read("enemy.fall_gravity")
	set(value): _edit_parameter("enemy.fall_gravity", value)
@export var field_min_x: float = DEFAULT_FIELD_MIN_X:
	get: return parameters.read("enemy.field_min_x") if _scene_bounds_applied else field_min_x
	set(value):
		if _scene_bounds_applied:
			_edit_parameter("enemy.field_min_x", value)
		else:
			field_min_x = value
@export var field_max_x: float = DEFAULT_FIELD_MAX_X:
	get: return parameters.read("enemy.field_max_x") if _scene_bounds_applied else field_max_x
	set(value):
		if _scene_bounds_applied:
			_edit_parameter("enemy.field_max_x", value)
		else:
			field_max_x = value
@export var max_health: int = DEFAULT_MAX_HEALTH:
	get: return parameters.read("enemy.max_health")
	set(value): _edit_parameter("enemy.max_health", value)
@export var hurtbox_outset_pixels: int = DEFAULT_HURTBOX_OUTSET_PIXELS:
	get: return parameters.read("enemy.hurtbox_outset_pixels")
	set(value): _edit_parameter("enemy.hurtbox_outset_pixels", value)
@export var hitstun_ticks: int = DEFAULT_HITSTUN_TICKS:
	get: return parameters.read("enemy.hitstun_ticks")
	set(value): _edit_parameter("enemy.hitstun_ticks", value)
@export var knockback_speed: float = DEFAULT_KNOCKBACK_SPEED:
	get: return parameters.read("enemy.knockback_speed")
	set(value): _edit_parameter("enemy.knockback_speed", value)
@export var death_fade_ticks: int = DEFAULT_DEATH_FADE_TICKS:
	get: return parameters.read("enemy.death_fade_ticks")
	set(value): _edit_parameter("enemy.death_fade_ticks", value)

var _target: Node2D
var _contact_cooldown: int = 0
var _facing: int = -1
var _moving_toward_target: bool = false
var _health: int = DEFAULT_MAX_HEALTH
var _hitstun_ticks: int = 0
var _knockback_velocity_x: float = 0.0
var _last_knockback_direction: int = 0
var _dying: bool = false
var _death_elapsed_ticks: int = 0
var _visual_material: ShaderMaterial

@onready var _visual: Node2D = $Visual


func _ready() -> void:
	_apply_scene_bounds()
	_health = maxi(max_health, 0)
	# 场景里的 ShaderMaterial 是共享子资源：每个敌人复制一份，
	# 闪白/灰度参数才不会串到同一场景里的其他敌人。
	var shared_material := _visual.material as ShaderMaterial
	if shared_material != null:
		_visual_material = shared_material.duplicate() as ShaderMaterial
		_visual.material = _visual_material
	_apply_facing()
	_apply_visual_state()


func reset_for_spawn() -> void:
	_health = maxi(max_health, 0)
	_facing = -1
	velocity = Vector2.ZERO
	_contact_cooldown = 0
	_moving_toward_target = false
	_hitstun_ticks = 0
	_knockback_velocity_x = 0.0
	_last_knockback_direction = 0
	_dying = false
	_death_elapsed_ticks = 0
	_apply_facing()
	_update_visual_anchor()
	_apply_visual_state()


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
	return contact_box


## 实际接触框（世界整数像素）：16×16 基准框每边收缩 contact_inset_pixels。
func get_contact_box() -> Rect2:
	return HitboxResolver.resolve(
		contact_box,
		get_visual_anchor(),
		_facing,
		HitboxOffsets.uniform(-contact_inset_pixels)
	)


## 未偏移、朝右的受击基准框：与 20×20 占位身体一致。
func get_hurt_base_box() -> Rect2:
	return hurt_box


## 实际受击框（世界整数像素）：20×20 基准框每边扩张 hurtbox_outset_pixels。
func get_hurt_box() -> Rect2:
	return HitboxResolver.resolve(
		hurt_box,
		get_visual_anchor(),
		_facing,
		HitboxOffsets.uniform(hurtbox_outset_pixels)
	)


func get_contact_damage() -> int:
	return contact_damage


func get_health() -> int:
	return _health


func get_max_health() -> int:
	return max_health


## 仍可被玩家攻击结算：死亡过程中立即失效，避免重复命中。
func is_targetable() -> bool:
	return _health > 0 and not _dying


func is_dying() -> bool:
	return _dying


func is_in_hitstun() -> bool:
	return _hitstun_ticks > 0


func get_hitstun_ticks() -> int:
	return _hitstun_ticks


## 最近一次受击的击退方向（+1 右 / -1 左）；也是命中事件里的「方向」。
func get_knockback_direction() -> int:
	return _last_knockback_direction


func get_death_fade_elapsed_ticks() -> int:
	return _death_elapsed_ticks


## 死亡淡出进度 0→1，供表现与测试观察。
func get_death_fade_progress() -> float:
	return clampf(float(_death_elapsed_ticks) / float(maxi(death_fade_ticks, 1)), 0.0, 1.0)


## 非致死受击期间为真；死亡后不再闪白。
func is_flashing() -> bool:
	return _hitstun_ticks > 0 and not _dying


func get_visual_flash() -> float:
	return _shader_parameter(SHADER_FLASH, 0.0)


func get_visual_grayscale() -> float:
	return _shader_parameter(SHADER_GRAYSCALE, 0.0)


func get_visual_alpha() -> float:
	return _shader_parameter(SHADER_ALPHA, 1.0)


## 接触冷却是否已结束；死亡后彻底失去接触能力。
func can_contact_attack() -> bool:
	return not _dying and _health > 0 and _contact_cooldown <= 0


func get_contact_cooldown_ticks() -> int:
	return _contact_cooldown


## 成功接触玩家后开始冷却，避免同一次贴身逐帧掉血。
func notify_contact_landed() -> void:
	_contact_cooldown = contact_cooldown_ticks


## 受伤唯一入口：扣血、击退、硬直或死亡只在这里设置。
##
## 死亡后（含生命已归零）与零伤害直接拒绝，且不刷新任何计时器或状态。
## 返回本次是否真的造成了伤害。
func take_damage(amount: int, source_position: Vector2) -> bool:
	if amount <= 0 or _dying or _health <= 0:
		return false

	_health = maxi(_health - amount, 0)
	_last_knockback_direction = _knockback_direction_away_from(source_position)
	_knockback_velocity_x = float(_last_knockback_direction) * knockback_speed
	if _health <= 0:
		_begin_death()
	else:
		_hitstun_ticks = hitstun_ticks
	_apply_visual_state()
	health_changed.emit(_health, max_health)
	return true


## 朝远离伤害来源的方向击退；同 x 时退向敌人自己的背后，避免零向量。
func _knockback_direction_away_from(source_position: Vector2) -> int:
	var direction := signf(get_visual_anchor().x - source_position.x)
	if is_zero_approx(direction):
		direction = -float(_facing)
	return 1 if direction > 0.0 else -1


func _begin_death() -> void:
	_dying = true
	_hitstun_ticks = 0
	_death_elapsed_ticks = 0
	velocity.x = 0.0


## 本 tick 中心横距是否已经近到停步。
func is_within_stop_distance() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	return absf(_target_x() - global_position.x) < stop_distance


func _physics_process(delta: float) -> void:
	var simulation := get_node_or_null("../..") as CombatSimulation
	if simulation != null and simulation.is_combat_tick_frozen():
		return

	if _dying:
		_advance_death(delta)
		return

	if _contact_cooldown > 0:
		_contact_cooldown -= 1

	if _hitstun_ticks > 0:
		_update_hitstun(delta)
		_hitstun_ticks -= 1
	else:
		_update_chase()
		_apply_gravity(delta)
		move_and_slide()
		_clamp_after_move()

	_update_visual_anchor()
	_apply_visual_state()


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


## 硬直期间的位移只由击退决定：不追击、不主动转向，重力照常作用。
func _update_hitstun(delta: float) -> void:
	_moving_toward_target = false
	velocity.x = _knockback_velocity_x
	_apply_gravity(delta)
	move_and_slide()
	_clamp_after_move()


## 死亡只推进淡出：不再追击，水平速度归零，18 tick 后移除节点。
func _advance_death(delta: float) -> void:
	_moving_toward_target = false
	velocity.x = 0.0
	_apply_gravity(delta)
	move_and_slide()
	_clamp_after_move()

	_death_elapsed_ticks += 1
	_update_visual_anchor()
	_apply_visual_state()
	if _death_elapsed_ticks >= death_fade_ticks:
		on_death_fade_finished.call()


func _update_visual_anchor() -> void:
	_visual.position = get_visual_anchor() - global_position


func _apply_facing() -> void:
	if _visual == null:
		return
	_visual.scale.x = _facing


## 把当前状态写进 shader：受击闪白；死亡时灰度 0→1、透明度 1→0。
func _apply_visual_state() -> void:
	if _visual_material == null:
		return
	var flash := 0.0
	var grayscale := 0.0
	var alpha := 1.0
	if _dying:
		var progress := get_death_fade_progress()
		grayscale = progress
		alpha = 1.0 - progress
	elif _hitstun_ticks > 0:
		flash = 1.0
	_visual_material.set_shader_parameter(SHADER_FLASH, flash)
	_visual_material.set_shader_parameter(SHADER_GRAYSCALE, grayscale)
	_visual_material.set_shader_parameter(SHADER_ALPHA, alpha)


func _shader_parameter(parameter: StringName, fallback: float) -> float:
	if _visual_material == null:
		return fallback
	var value: Variant = _visual_material.get_shader_parameter(parameter)
	if value == null:
		return fallback
	return float(value)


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


## Godot 逐个写入导出属性，首次使用前再成对校验。
func _apply_scene_bounds() -> void:
	if _scene_bounds_applied:
		return
	var values := parameters.snapshot()
	values["enemy.field_min_x"] = field_min_x
	values["enemy.field_max_x"] = field_max_x
	_scene_bounds_applied = true
	if not parameters.restore(values):
		push_warning("场景水平边界无效，使用默认边界。")


func bind_parameters(source: FeelParameters) -> void:
	_apply_scene_bounds()
	parameters = parameters.bind_to(source)
	source.changed.connect(_on_parameters_changed)
	_parameters_bound = true


## 独立场景的导出 setter 仍写自己的表；绑定房间共享表后忽略直接写入，
## 运行中的调参只能经面板的 edit/restore 原子提交。
func _edit_parameter(key: String, value: Variant) -> void:
	if not _parameters_bound:
		parameters.edit(key, value)


func _on_parameters_changed(previous: Dictionary) -> void:
	_contact_cooldown = parameters.retime_remaining("enemy.contact_cooldown_ticks", _contact_cooldown, previous)
	_hitstun_ticks = parameters.retime_remaining("enemy.hitstun_ticks", _hitstun_ticks, previous)
	if previous["enemy.hitstun_ticks"] != hitstun_ticks or previous["enemy.death_fade_ticks"] != death_fade_ticks:
		var simulation := get_node_or_null("../..") as CombatSimulation
		if simulation == null or not simulation.is_hit_stop_active():
			_apply_visual_state()
	var old_max: int = previous["enemy.max_health"]
	if old_max != max_health and _health > 0:
		_health = clampi(_health + max_health - old_max, 1, max_health)
		health_changed.emit(_health, max_health)
