class_name Enemy
extends CharacterBody2D

## 每次从房间池借出都换新，节点复用不会继承旧弹的命中或锁定。
var spawn_serial := 0


func get_spawn_id() -> int:
	return spawn_serial if spawn_serial > 0 else -get_instance_id()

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

# 首层敌人原型（#45）。追踪虫复用默认追击；其余三种在同一 enemy.tscn 上分派。
const KIND_CHASER := "chaser"
const KIND_PLANT := "plant"
const KIND_ELITE := "elite"
const KIND_CHIMERA_BOSS := "chimera_boss"
const ENEMY_KINDS: Array[String] = [
	KIND_CHASER,
	KIND_PLANT,
	KIND_ELITE,
	KIND_CHIMERA_BOSS,
]

const BEHAVIOR_CHASE := "chase"
const BEHAVIOR_WINDUP := "windup"
const BEHAVIOR_CHARGE := "charge"
const BEHAVIOR_STUN := "stun"

# 地面远程植物：保持距离、前摇预警后发射慢速水平弹体。
const PLANT_WINDUP_TICKS := 24
const PLANT_OPENING_COOLDOWN_TICKS := 30
const PLANT_FIRE_COOLDOWN_TICKS := 180
const PLANT_STAND_MIN_DISTANCE := 120.0
const PLANT_STAND_MAX_DISTANCE := 220.0
const PLANT_PROJECTILE_SPEED := 90.0
const PLANT_PROJECTILE_DAMAGE := 10
const PLANT_PROJECTILE_SIZE := Vector2(10.0, 6.0)

# 首层精英：蓄力预警 → 高速直线冲撞 → 撞墙/终点停顿暴露窗口。
const ELITE_OPENING_COOLDOWN_TICKS := 60
const ELITE_WINDUP_TICKS := 30
const ELITE_CHARGE_SPEED := 200.0
const ELITE_CHARGE_MAX_TICKS := 180
const ELITE_STUN_TICKS := 45
const ELITE_CHARGE_COOLDOWN_TICKS := 75

# 首层嵌合体 Boss：全时段可受击，吐弹与重击冲撞组合，半血二阶段更紧凑。
const BOSS_OPENING_COOLDOWN_TICKS := 70
const BOSS_OPENING_VOLLEY_COOLDOWN_TICKS := 20
const BOSS_WINDUP_TICKS := 40
const BOSS_PHASE2_WINDUP_TICKS := 22
const BOSS_CHARGE_SPEED := 190.0
const BOSS_CHARGE_MAX_TICKS := 180
const BOSS_STUN_TICKS := 55
const BOSS_CHARGE_COOLDOWN_TICKS := 120
const BOSS_PHASE2_CHARGE_COOLDOWN_TICKS := 70
const BOSS_VOLLEY_WINDUP_TICKS := 24
const BOSS_PHASE2_VOLLEY_WINDUP_TICKS := 14
const BOSS_VOLLEY_COOLDOWN_TICKS := 110
const BOSS_PHASE2_VOLLEY_COOLDOWN_TICKS := 55
const BOSS_PHASE2_COOLDOWN_FLOOR := 12
const BOSS_PROJECTILE_SPEED := 100.0
const BOSS_PROJECTILE_DAMAGE := 10
const BOSS_PROJECTILE_SIZE := Vector2(10.0, 6.0)

const SHADER_TELEGRAPH := "telegraph"

const SHADER_FLASH := "flash"
const SHADER_GRAYSCALE := "grayscale"
const SHADER_ALPHA := "alpha"

## 生命变化供后续 HUD 或表现层订阅；本票只发出，不消费。
signal health_changed(current_health: int, max_health: int)
## 远程原型请求房间从敌方弹道池取一枚弹体；origin 为世界坐标，velocity 为像素/秒。
signal projectile_requested(origin: Vector2, velocity: Vector2, damage: int, size: Vector2)
## 嵌合体 Boss 在半血阈值跨过时发一次，供后续表现层使用。
signal phase_changed(phase_two: bool)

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
var _kind: String = KIND_CHASER
var _behavior_state: String = BEHAVIOR_CHASE
var _state_ticks: int = 0
var _action_cooldown: int = 0
var _volley_cooldown: int = 0
var _volley_windup_ticks: int = 0
var _volley_serial: int = 0
var _charge_direction: int = 0
var _phase_two: bool = false
const STATUS_CONFIG := "res://data/enemies/status_resistance.json"
static var _duration_scales := _load_duration_scales()
var _statuses: Dictionary = {}
var _status_tick := 0
var status_duration_scale := 1.0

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
	_apply_kind_visual()
	_apply_facing()
	_apply_visual_state()


## 重置到对象池默认的追击虫形态；训练房与首层追击虫都走这一条路径。
func reset_for_spawn() -> void:
	_kind = KIND_CHASER
	_statuses.clear()
	_status_tick = 0
	status_duration_scale = _duration_scales.get(_kind, 1.0)
	_behavior_state = BEHAVIOR_CHASE
	_state_ticks = 0
	_action_cooldown = 0
	_volley_cooldown = 0
	_volley_windup_ticks = 0
	_volley_serial = 0
	_charge_direction = 0
	_phase_two = false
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
	_apply_kind_visual()
	_apply_facing()
	_update_visual_anchor()
	_apply_visual_state()


## 从对象池取出后按波次配置切换原型；不改写共享参数表里的生命/伤害。
func set_kind(kind: String) -> void:
	if not ENEMY_KINDS.has(kind):
		kind = KIND_CHASER
	_kind = kind
	status_duration_scale = _duration_scales.get(_kind, 1.0)
	_behavior_state = BEHAVIOR_CHASE
	_state_ticks = 0
	_volley_windup_ticks = 0
	_volley_serial = 0
	_volley_cooldown = 0
	_action_cooldown = 0
	_charge_direction = 0
	_phase_two = false
	velocity.x = 0.0
	match _kind:
		KIND_PLANT:
			_action_cooldown = PLANT_OPENING_COOLDOWN_TICKS
		KIND_ELITE:
			_action_cooldown = ELITE_OPENING_COOLDOWN_TICKS
		KIND_CHIMERA_BOSS:
			_action_cooldown = BOSS_OPENING_COOLDOWN_TICKS
			_volley_cooldown = BOSS_OPENING_VOLLEY_COOLDOWN_TICKS
	_apply_kind_visual()
	_apply_visual_state()


func get_kind() -> String:
	return _kind


static func _load_duration_scales() -> Dictionary:
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(STATUS_CONFIG))
	if not config is Dictionary or config.get("version") != 1 or not config.get("enemies") is Dictionary:
		push_error("%s 缺少 version=1 或 enemies 对象" % STATUS_CONFIG)
		return {}
	var scales := {}
	for kind: String in config.enemies:
		var profile: Variant = config.enemies[kind]
		if kind not in ENEMY_KINDS or not profile is Dictionary:
			push_error("%s 原型无效：%s" % [STATUS_CONFIG, kind])
			return {}
		var scale_value: Variant = profile.get("status_duration_scale", 1.0)
		if not (scale_value is float or scale_value is int) or not is_finite(float(scale_value)) or scale_value < 0:
			push_error("%s 的 %s.status_duration_scale 无效" % [STATUS_CONFIG, kind])
			return {}
		scales[kind] = float(scale_value)
	return scales


## 同一来源可同时施加多种状态。重复登记替换该来源的同类状态。
func apply_status(source: StringName, kind: StringName, magnitude: float, duration_ticks: int,
		permanent := false) -> void:
	if not is_targetable():
		return
	var duration := roundi(duration_ticks * status_duration_scale)
	if not permanent and duration <= 0:
		return
	var effects: Dictionary = _statuses.get_or_add(source, {})
	effects[kind] = {"kind": kind, "magnitude": magnitude,
		"expire_tick": _status_tick + duration, "permanent": permanent}


func remove_status(source: StringName, kind: StringName) -> void:
	if _statuses.has(source):
		_statuses[source].erase(kind)
		if _statuses[source].is_empty():
			_statuses.erase(source)


func get_slow_ratio() -> float:
	var strongest := 0.0
	for effects: Dictionary in _statuses.values():
		if effects.has(&"slow"):
			strongest = maxf(strongest, effects[&"slow"].magnitude)
	return clampf(strongest, 0.0, 1.0)


func is_petrified() -> bool:
	for effects: Dictionary in _statuses.values():
		if effects.has(&"petrify"):
			return true
	return false


func _advance_statuses() -> void:
	_status_tick += 1
	for source: StringName in _statuses.keys():
		var effects: Dictionary = _statuses[source]
		for kind: StringName in effects.keys():
			var effect: Dictionary = effects[kind]
			if not effect.permanent and effect.expire_tick <= _status_tick:
				remove_status(source, kind)


func get_behavior_state() -> String:
	return _behavior_state


## 前摇预警是否正在表现：蓄力或吐弹预警都算。
func is_telegraphing() -> bool:
	if _dying:
		return false
	return _behavior_state == BEHAVIOR_WINDUP or _volley_windup_ticks > 0


func is_charging() -> bool:
	return _behavior_state == BEHAVIOR_CHARGE


func is_stunned() -> bool:
	return _behavior_state == BEHAVIOR_STUN


func is_phase_two() -> bool:
	return _phase_two


func get_visual_telegraph() -> float:
	return _shader_parameter(SHADER_TELEGRAPH, 0.0)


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
	return apply_damage(amount, source_position) > 0


## 周期伤害照样扣血与触发死亡，但不刷新击退和硬直。
func apply_damage(amount: int, source_position: Vector2, hit_feedback := true) -> int:
	if amount <= 0 or _dying or _health <= 0:
		return 0

	var actual_hp_loss := mini(_health, amount)
	_health -= actual_hp_loss
	if hit_feedback:
		_last_knockback_direction = _knockback_direction_away_from(source_position)
		_knockback_velocity_x = float(_last_knockback_direction) * knockback_speed
	if _health <= 0:
		_begin_death()
	elif hit_feedback:
		_hitstun_ticks = hitstun_ticks
	_apply_visual_state()
	health_changed.emit(_health, max_health)
	return actual_hp_loss


## 朝远离伤害来源的方向击退；同 x 时退向敌人自己的背后，避免零向量。
func _knockback_direction_away_from(source_position: Vector2) -> int:
	var direction := signf(get_visual_anchor().x - source_position.x)
	if is_zero_approx(direction):
		direction = -float(_facing)
	return 1 if direction > 0.0 else -1


func _begin_death() -> void:
	_statuses.clear()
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

	var petrified := is_petrified()
	if _hitstun_ticks > 0:
		if petrified:
			velocity = Vector2.ZERO
		else:
			_update_hitstun(delta)
	else:
		_update_behavior()
		if petrified:
			velocity = Vector2.ZERO
		else:
			velocity.x *= 1.0 - get_slow_ratio()
			_apply_gravity(delta)
			move_and_slide()
			_clamp_after_move()
			_post_behavior_move()
	if _hitstun_ticks > 0:
		_hitstun_ticks -= 1
	_advance_statuses()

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


## 按原型分派行为。追踪虫仍走原有追击，其余原型只替换水平意图与计时。
##
## 入口先撤销追击约束：只有真正执行追击移动的分支才重新置位
## `_moving_toward_target`，否则预警/冲撞/暴露会被停止距离卡在 24 px 外。
func _update_behavior() -> void:
	_moving_toward_target = false
	match _kind:
		KIND_PLANT:
			_update_plant_behavior()
		KIND_ELITE:
			_update_elite_behavior()
		KIND_CHIMERA_BOSS:
			_update_boss_behavior()
		_:
			_update_chase()


func _has_target() -> bool:
	return _target != null and is_instance_valid(_target)


func _face_target() -> void:
	if not _has_target():
		return
	var direction := signf(_target_x() - global_position.x)
	if is_zero_approx(direction):
		return
	_facing = 1 if direction > 0.0 else -1
	_apply_facing()


## 植物保持中距离驻扎：太近后退，太远缓慢靠近，否则原地。
func _update_plant_positioning() -> void:
	velocity.x = 0.0
	_moving_toward_target = false
	if not _has_target():
		return
	var delta_x := _target_x() - global_position.x
	var distance := absf(delta_x)
	if is_zero_approx(delta_x):
		return
	var direction := 1.0 if delta_x > 0.0 else -1.0
	if distance < PLANT_STAND_MIN_DISTANCE:
		velocity.x = -direction * move_speed
	elif distance > PLANT_STAND_MAX_DISTANCE:
		velocity.x = direction * move_speed * 0.5


func _update_plant_behavior() -> void:
	_face_target()
	if _behavior_state == BEHAVIOR_WINDUP:
		velocity.x = 0.0
		_state_ticks -= 1
		if _state_ticks <= 0:
			_fire_projectile_at_target(
				PLANT_PROJECTILE_SPEED, PLANT_PROJECTILE_DAMAGE, PLANT_PROJECTILE_SIZE
			)
			_behavior_state = BEHAVIOR_CHASE
			_state_ticks = 0
			_action_cooldown = PLANT_FIRE_COOLDOWN_TICKS
		return

	_behavior_state = BEHAVIOR_CHASE
	if _action_cooldown > 0:
		_action_cooldown -= 1
	elif _has_target():
		_behavior_state = BEHAVIOR_WINDUP
		_state_ticks = PLANT_WINDUP_TICKS
		velocity.x = 0.0
		return
	_update_plant_positioning()


func _fire_projectile_at_target(speed: float, damage: int, size: Vector2) -> void:
	if not _has_target():
		return
	var direction := signf(_target_x() - global_position.x)
	if is_zero_approx(direction):
		direction = float(_facing)
	var origin := get_visual_anchor() + Vector2(direction * 12.0, -2.0)
	projectile_requested.emit(origin, Vector2(direction * speed, 0.0), damage, size)


func _update_elite_behavior() -> void:
	match _behavior_state:
		BEHAVIOR_WINDUP:
			_advance_charge_windup(ELITE_CHARGE_MAX_TICKS, ELITE_CHARGE_SPEED)
		BEHAVIOR_CHARGE:
			_advance_charge(ELITE_CHARGE_SPEED, ELITE_STUN_TICKS)
		BEHAVIOR_STUN:
			_advance_stun(ELITE_CHARGE_COOLDOWN_TICKS)
		_:
			_behavior_state = BEHAVIOR_CHASE
			_update_chase()
			if _action_cooldown > 0:
				_action_cooldown -= 1
			elif _has_target():
				_enter_charge_windup(ELITE_WINDUP_TICKS)


func _update_boss_behavior() -> void:
	_update_boss_phase()
	match _behavior_state:
		BEHAVIOR_WINDUP:
			_advance_charge_windup(BOSS_CHARGE_MAX_TICKS, BOSS_CHARGE_SPEED)
		BEHAVIOR_CHARGE:
			_advance_charge(BOSS_CHARGE_SPEED, BOSS_STUN_TICKS)
		BEHAVIOR_STUN:
			_advance_stun(
				BOSS_PHASE2_CHARGE_COOLDOWN_TICKS if _phase_two else BOSS_CHARGE_COOLDOWN_TICKS,
				BOSS_PHASE2_VOLLEY_COOLDOWN_TICKS if _phase_two else BOSS_VOLLEY_COOLDOWN_TICKS
			)
		_:
			_update_boss_chase()


func _update_boss_chase() -> void:
	_behavior_state = BEHAVIOR_CHASE
	_update_chase()
	if _volley_windup_ticks > 0:
		_moving_toward_target = false
		velocity.x = 0.0
		_volley_windup_ticks -= 1
		if _volley_windup_ticks <= 0:
			_fire_volley()
			_volley_cooldown = (
				BOSS_PHASE2_VOLLEY_COOLDOWN_TICKS if _phase_two else BOSS_VOLLEY_COOLDOWN_TICKS
			)
		return
	if _volley_cooldown > 0:
		_volley_cooldown -= 1
	else:
		_volley_windup_ticks = (
			BOSS_PHASE2_VOLLEY_WINDUP_TICKS if _phase_two else BOSS_VOLLEY_WINDUP_TICKS
		)
		_moving_toward_target = false
		velocity.x = 0.0
		return
	if _action_cooldown > 0:
		_action_cooldown -= 1
	elif _has_target():
		_enter_charge_windup(
			BOSS_PHASE2_WINDUP_TICKS if _phase_two else BOSS_WINDUP_TICKS
		)


## 精英与 Boss 共用的原地预警入口：清零追击约束并朝向目标。
func _enter_charge_windup(ticks: int) -> void:
	_behavior_state = BEHAVIOR_WINDUP
	_state_ticks = ticks
	_moving_toward_target = false
	velocity.x = 0.0
	_face_target()


## 共享的蓄力状态推进；结束后转入冲撞，速度当帧生效。
func _advance_charge_windup(charge_ticks: int, charge_speed: float) -> void:
	_moving_toward_target = false
	velocity.x = 0.0
	_face_target()
	_state_ticks -= 1
	if _state_ticks > 0:
		return
	_behavior_state = BEHAVIOR_CHARGE
	_charge_direction = _facing
	_state_ticks = charge_ticks
	velocity.x = float(_charge_direction) * charge_speed


## 共享的冲撞状态推进；撞墙由 `_post_behavior_move()` 立即转入暴露窗口。
func _advance_charge(charge_speed: float, stun_ticks: int) -> void:
	_moving_toward_target = false
	velocity.x = float(_charge_direction) * charge_speed
	_state_ticks -= 1
	if _state_ticks <= 0:
		_enter_stun(stun_ticks)


## 共享的暴露窗口推进；结束时回到追击并按原型恢复冷却。
func _advance_stun(charge_cooldown: int, volley_cooldown: int = -1) -> void:
	_moving_toward_target = false
	velocity.x = 0.0
	_state_ticks -= 1
	if _state_ticks > 0:
		return
	_behavior_state = BEHAVIOR_CHASE
	_action_cooldown = charge_cooldown
	if volley_cooldown >= 0:
		_volley_cooldown = volley_cooldown


## 半血阈值只在跨过时发一次信号，并立即收紧下一轮预警与冷却。
func _update_boss_phase() -> void:
	var threshold := maxi(1, get_max_health() / 2)
	var now_phase_two := get_health() <= threshold
	if now_phase_two == _phase_two:
		return
	_phase_two = now_phase_two
	if _phase_two:
		_action_cooldown = mini(_action_cooldown, BOSS_PHASE2_COOLDOWN_FLOOR)
		_volley_cooldown = mini(_volley_cooldown, BOSS_PHASE2_COOLDOWN_FLOOR + 8)
	phase_changed.emit(_phase_two)


## 每次 1–3 枚；二阶段改为 2–3 枚，但房间弹道池仍以 8 枚为硬上限。
func _fire_volley() -> void:
	if not _has_target():
		return
	var direction := signf(_target_x() - global_position.x)
	if is_zero_approx(direction):
		direction = float(_facing)
	var count := 1 + (_volley_serial % 3)
	if _phase_two:
		count = 2 + (_volley_serial % 2)
	_volley_serial += 1
	var offsets: Array[float] = []
	match count:
		1:
			offsets = [0.0]
		2:
			offsets = [-6.0, 6.0]
		_:
			offsets = [-10.0, 0.0, 10.0]
	for offset: float in offsets:
		var origin := get_visual_anchor() + Vector2(direction * 18.0, offset)
		projectile_requested.emit(
			origin,
			Vector2(direction * BOSS_PROJECTILE_SPEED, 0.0),
			BOSS_PROJECTILE_DAMAGE,
			BOSS_PROJECTILE_SIZE
		)


func _enter_stun(ticks: int) -> void:
	_behavior_state = BEHAVIOR_STUN
	_state_ticks = ticks
	_charge_direction = 0
	_moving_toward_target = false
	velocity.x = 0.0


## 冲撞撞墙/场地边界后进入暴露窗口；由移动后的真实位置判定。
func _post_behavior_move() -> void:
	if _behavior_state != BEHAVIOR_CHARGE:
		return
	var hit_wall := false
	if _charge_direction < 0 and global_position.x <= field_min_x + 0.5:
		hit_wall = true
	elif _charge_direction > 0 and global_position.x >= field_max_x - 0.5:
		hit_wall = true
	elif is_on_wall():
		hit_wall = true
	if not hit_wall:
		return
	if _kind == KIND_ELITE:
		_enter_stun(ELITE_STUN_TICKS)
	elif _kind == KIND_CHIMERA_BOSS:
		_enter_stun(BOSS_STUN_TICKS)


## 原型外观：体型、配色、边框与拼合部件都在同一份占位场景上切换。
func _apply_kind_visual() -> void:
	if _visual == null:
		return
	var body := _visual.get_node_or_null("Body") as ColorRect
	var outline := _visual.get_node_or_null("Outline") as ColorRect
	var patch := _visual.get_node_or_null("Patch") as ColorRect
	var eye_left := _visual.get_node_or_null("EyeLeft") as ColorRect
	var eye_right := _visual.get_node_or_null("EyeRight") as ColorRect
	if body == null:
		return
	match _kind:
		KIND_PLANT:
			body.size = Vector2(18.0, 24.0)
			body.position = Vector2(-9.0, -12.0)
			body.color = Color(0.28, 0.68, 0.32, 1.0)
			_set_eye(eye_left, Rect2(-6.0, -7.0, 3.0, 3.0))
			_set_eye(eye_right, Rect2(3.0, -7.0, 3.0, 3.0))
			_set_outline(outline, Rect2(), false, Color.WHITE)
			if patch != null:
				patch.visible = false
		KIND_ELITE:
			body.size = Vector2(26.0, 26.0)
			body.position = Vector2(-13.0, -13.0)
			body.color = Color(0.85, 0.4, 0.16, 1.0)
			_set_eye(eye_left, Rect2(-8.0, -7.0, 4.0, 5.0))
			_set_eye(eye_right, Rect2(4.0, -7.0, 4.0, 5.0))
			_set_outline(outline, Rect2(-15.0, -15.0, 30.0, 30.0), true,
					Color(1.0, 0.82, 0.25, 1.0))
			if patch != null:
				patch.visible = false
		KIND_CHIMERA_BOSS:
			body.size = Vector2(34.0, 34.0)
			body.position = Vector2(-17.0, -17.0)
			body.color = Color(0.55, 0.22, 0.7, 1.0)
			_set_eye(eye_left, Rect2(-10.0, -9.0, 5.0, 6.0))
			_set_eye(eye_right, Rect2(5.0, -9.0, 5.0, 6.0))
			_set_outline(outline, Rect2(-19.0, -19.0, 38.0, 38.0), true,
					Color(0.95, 0.8, 0.3, 1.0))
			if patch != null:
				patch.visible = true
				patch.position = Vector2(9.0, -17.0)
				patch.size = Vector2(14.0, 14.0)
				patch.color = Color(0.28, 0.68, 0.32, 1.0)
		_:
			body.size = Vector2(20.0, 20.0)
			body.position = Vector2(-10.0, -10.0)
			body.color = PLACEHOLDER_COLOR
			_set_eye(eye_left, Rect2(-6.0, -5.0, 3.0, 4.0))
			_set_eye(eye_right, Rect2(3.0, -5.0, 3.0, 4.0))
			_set_outline(outline, Rect2(), false, Color.WHITE)
			if patch != null:
				patch.visible = false


func _set_eye(eye: ColorRect, rect: Rect2) -> void:
	if eye == null:
		return
	eye.position = rect.position
	eye.size = rect.size


func _set_outline(outline: ColorRect, rect: Rect2, shown: bool, color: Color) -> void:
	if outline == null:
		return
	outline.visible = shown
	outline.position = rect.position
	outline.size = rect.size
	outline.color = color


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
	var telegraph := 0.0
	if _dying:
		var progress := get_death_fade_progress()
		grayscale = progress
		alpha = 1.0 - progress
	elif _hitstun_ticks > 0:
		flash = 1.0
	elif is_telegraphing():
		var pulse_source := _state_ticks if _behavior_state == BEHAVIOR_WINDUP else _volley_windup_ticks
		telegraph = 0.45 if pulse_source % 8 >= 4 else 1.0
	_visual_material.set_shader_parameter(SHADER_FLASH, flash)
	_visual_material.set_shader_parameter(SHADER_GRAYSCALE, grayscale)
	_visual_material.set_shader_parameter(SHADER_ALPHA, alpha)
	_visual_material.set_shader_parameter(SHADER_TELEGRAPH, telegraph)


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
