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

# A+B 组合冲锋预警（T5-5 定案）：A 为地面方向带（ChargeTelegraph 子节点），
# B 为角色本体纯视觉挤压与方向提示。两者只读预警进度，不参与移动与任何判定。
const TELEGRAPH_STRETCH := 0.35
const TELEGRAPH_SQUASH := 0.15
const TELEGRAPH_RECOIL_PIXELS := 3.0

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
## 实例级外观 / 参数配置（见 EnemyProfile）。空字典表示全部回落到共享参数表，
## 每次从池里借出都会在 `reset_for_spawn()` / `set_kind()` 里清空，绝不跨场串用。
var _profile: Dictionary = {}
var _telegraph: ChargeTelegraph
var _windup_total_ticks: int = 0
var _telegraph_active: bool = false
var _telegraph_progress: float = 0.0
var _telegraph_direction: int = -1
var _sprite: AnimatedSprite2D
var _sprite_sheet := {}
var _shot_fired := false
var _modular_rig: ModularRigController
var _modular_rig_meta_path := ""
var _world_scale := 1.0
const STATUS_CONFIG := "res://data/enemies/status_resistance.json"
static var _duration_scales := _load_duration_scales()
var _statuses: Dictionary = {}
var _status_tick := 0
var status_duration_scale := 1.0

@onready var _collision_shape: CollisionShape2D = $CollisionShape2D
@onready var _visual: Node2D = $Visual


func _ready() -> void:
	_apply_scene_bounds()
	_health = maxi(get_max_health(), 0)
	# 场景里的 ShaderMaterial 是共享子资源：每个敌人复制一份，
	# 闪白/灰度参数才不会串到同一场景里的其他敌人。
	var shared_material := _visual.material as ShaderMaterial
	if shared_material != null:
		_visual_material = shared_material.duplicate() as ShaderMaterial
		_visual.material = _visual_material
	_ensure_telegraph()
	_refresh_visual()
	_apply_facing()
	_apply_visual_state()


## 重置到对象池默认的追击虫形态；训练房与首层追击虫都走这一条路径。
func reset_for_spawn() -> void:
	_kind = KIND_CHASER
	_profile = {}
	_shot_fired = false
	_reset_telegraph()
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
	_health = maxi(get_max_health(), 0)
	_facing = -1
	velocity = Vector2.ZERO
	_contact_cooldown = 0
	_moving_toward_target = false
	_hitstun_ticks = 0
	_knockback_velocity_x = 0.0
	_last_knockback_direction = 0
	_dying = false
	_death_elapsed_ticks = 0
	_refresh_visual()
	_apply_facing()
	_update_visual_anchor()
	_apply_visual_state()


## 从对象池取出后按波次配置切换原型；不改写共享参数表里的生命/伤害。
##
## 同时清空实例配置：需要实例外观 / 参数的调用方必须在 `set_kind()` 之后
## 再调用 `apply_profile()`，避免上一场的配置残留到本次借出。
func set_kind(kind: String) -> void:
	if not ENEMY_KINDS.has(kind):
		kind = KIND_CHASER
	_kind = kind
	_profile = {}
	_shot_fired = false
	_reset_telegraph()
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
	_apply_kind_cooldowns()
	_refresh_visual()
	_apply_facing()
	_update_visual_anchor()
	_apply_visual_state()


## 应用实例级外观 / 参数配置。校验失败时返回 false 且完全不改变当前实例。
func apply_profile(profile: Dictionary) -> bool:
	var error := EnemyProfile.validate(profile)
	if not error.is_empty():
		push_warning("敌人实例配置被拒绝：%s" % error)
		return false
	var sheet := {}
	if profile.has("sprite_meta"):
		sheet = SpriteMetadataLoader.load_character_sheet(profile.sprite_meta)
		if not sheet.error.is_empty() or not sheet.sprite_frames.has_animation(&"idle"):
			return false
	_shot_fired = false
	_sprite_sheet = sheet
	_profile = profile.duplicate(true)
	_reset_telegraph()
	_apply_kind_cooldowns()
	_refresh_visual()
	_apply_facing()
	_update_visual_anchor()
	_health = maxi(get_max_health(), 0)
	_apply_visual_state()
	return true


func get_profile() -> Dictionary:
	return _profile.duplicate(true)


func get_kind() -> String:
	return _kind


## 当前实例的绘制外形尺寸：实例配置优先，否则为 KIND 默认外形。
func get_body_size() -> Vector2:
	if _profile.has("body_size"):
		var canonical_size: Vector2 = _profile["body_size"]
		return canonical_size * _world_scale
	return _kind_body_size() * _world_scale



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


## A+B 组合预警的 A 通道是否正在显示（只在地面预警窗口内为真）。
func is_charge_telegraph_active() -> bool:
	return _telegraph_active


## 预警进度 0→1，由剩余预警 tick 推出；锁向发生在进度达到 1 的那一 tick。
func get_charge_telegraph_progress() -> float:
	return _telegraph_progress


## 地面带当前指向（= 预警期朝向；锁向后等于 charge_dir）。
func get_charge_telegraph_direction() -> int:
	return _telegraph_direction


func get_charge_telegraph() -> ChargeTelegraph:
	return _telegraph


## 本体视觉缩放（B 通道）；纯视觉，不影响判定框与位置。
func get_visual_scale() -> Vector2:
	return _visual.scale if _visual != null else Vector2.ONE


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
	var anchor := global_position.round()
	if _kind == KIND_CHIMERA_BOSS and _profile.has("body_size") and not _uses_rig_geometry():
		# 大体型 Boss 的脚跟随共享 20×20 地形碰撞体，绘制和战斗判定框一起上移。
		anchor.y -= roundf((get_body_size().y - BODY_SIZE.y * _world_scale) * 0.5)
	return anchor


func _uses_rig_geometry() -> bool:
	return _modular_rig != null and _world_scale >= ModularRigController.NATIVE_WORLD_SCALE


func _rig_foot_height() -> float:
	return _kind_body_size().y * _world_scale * 0.5


func _rig_box_in_world_scale(base: Rect2) -> Rect2:
	var ratio := _world_scale / ModularRigController.NATIVE_WORLD_SCALE
	return Rect2(base.position * ratio + Vector2(0.0, _rig_foot_height()), base.size * ratio)


func _profile_box_in_world_scale(base: Rect2) -> Rect2:
	return Rect2(base.position * _world_scale, base.size * _world_scale)


## 未偏移、朝右的接触基准框。优先级：实例显式 `contact_box` > `body_size` > 共享默认框。
func get_contact_base_box() -> Rect2:
	if _profile.has("contact_box"):
		return _profile_box_in_world_scale(EnemyProfile.resolve_contact_box(_profile, BODY_SIZE))
	if _uses_rig_geometry():
		return _rig_box_in_world_scale(_modular_rig.get_combat_contact_box())
	if _profile.has("body_size"):
		return EnemyProfile.body_box(get_body_size())
	return contact_box


## 实际接触框（世界整数像素）：基准框每边收缩 contact_inset_pixels。
func get_contact_box() -> Rect2:
	return HitboxResolver.resolve(
		get_contact_base_box(),
		get_visual_anchor(),
		_facing,
		HitboxOffsets.uniform(-get_contact_inset_pixels())
	)


## 未偏移、朝右的受击基准框：与 20×20 占位身体一致；配置实例外形时同步外形。
func get_hurt_base_box() -> Rect2:
	if _profile.has("body_size"):
		return EnemyProfile.body_box(get_body_size())
	return hurt_box


## 未偏移、朝右的多受击基准框列表：实例显式配置 `hurtbox_rects` 时返回多部位矩形，
## 否则回落单矩形 `get_hurt_base_box()`。
func get_hurt_base_boxes() -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	if _profile.has("hurtbox_rects"):
		for rect: Rect2 in EnemyProfile.resolve_hurtboxes(_profile, BODY_SIZE):
			boxes.append(_profile_box_in_world_scale(rect))
	elif _uses_rig_geometry():
		for rect: Rect2 in _modular_rig.get_combat_hurtboxes():
			boxes.append(_rig_box_in_world_scale(rect))
	if boxes.is_empty():
		boxes.append(get_hurt_base_box())
	return boxes


## 实际多受击框（世界整数像素）：每个基准框每边扩张 hurtbox_outset_pixels。
func get_hurt_boxes() -> Array[Rect2]:
	var anchor := get_visual_anchor()
	var offsets := HitboxOffsets.uniform(get_hurtbox_outset_pixels())
	var resolved: Array[Rect2] = []
	for base: Rect2 in get_hurt_base_boxes():
		resolved.append(HitboxResolver.resolve(base, anchor, _facing, offsets))
	return resolved


## 实际受击框（世界整数像素）：单框敌人返回精确受击框；多受击框敌人返回合并外包框。
func get_hurt_box() -> Rect2:
	var boxes := get_hurt_boxes()
	if boxes.is_empty():
		return Rect2()
	var merged: Rect2 = boxes[0]
	for i in range(1, boxes.size()):
		merged = merged.merge(boxes[i])
	return merged


## 未偏移、朝右的独立攻击基准框；未配置时返回空 Rect2()。
func get_attack_base_box() -> Rect2:
	if _profile.has("attack_box"):
		return _profile_box_in_world_scale(EnemyProfile.resolve_attack_box(_profile))
	if _uses_rig_geometry():
		return _rig_box_in_world_scale(_modular_rig.get_combat_attack_box())
	return Rect2()


## 实际独立攻击框（世界整数像素）：仅在存活且处于主动冲锋/攻击有效帧（BEHAVIOR_CHARGE）时激活。
func get_attack_box() -> Rect2:
	if _dying or _health <= 0 or not is_charging():
		return Rect2()
	var base := get_attack_base_box()
	if base.size.x <= 0.0 or base.size.y <= 0.0:
		return Rect2()
	return HitboxResolver.resolve(base, get_visual_anchor(), _facing, HitboxOffsets.none())


func get_contact_inset_pixels() -> int:
	return roundi(float(_profile["contact_inset_pixels"]) * _world_scale) if _profile.has("contact_inset_pixels") else contact_inset_pixels


func get_hurtbox_outset_pixels() -> int:
	return roundi(float(_profile["hurtbox_outset_pixels"]) * _world_scale) if _profile.has("hurtbox_outset_pixels") else hurtbox_outset_pixels


## 实例配置优先的移动速度；未配置时回落到房间共享参数。
func get_move_speed() -> float:
	return float(_profile["move_speed"]) * _world_scale if _profile.has("move_speed") else move_speed


## 实例配置优先的停步距离；未配置时回落到房间共享参数。
func get_stop_distance() -> float:
	return float(_profile["stop_distance"]) * _world_scale if _profile.has("stop_distance") else stop_distance


func get_contact_damage() -> int:
	return int(_profile.get("contact_damage", contact_damage))


func get_health() -> int:
	return _health


func get_max_health() -> int:
	return int(_profile.get("max_health", max_health))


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
	return not _dying and _health > 0 and _contact_cooldown <= 0 \
		and (not _uses_pounce() or is_charging())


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
	health_changed.emit(_health, get_max_health())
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
	_reset_telegraph()


## 本 tick 中心横距是否已经近到停步。
func is_within_stop_distance() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	return absf(_target_x() - global_position.x) < get_stop_distance()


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

	if _modular_rig != null:
		if _modular_rig.is_phase2() != _phase_two:
			_modular_rig.set_phase2(_phase_two)
		_sync_modular_rig_pose()
		_modular_rig.update_breathing(delta)
	_update_visual_anchor()
	_apply_visual_state()
	_shot_fired = false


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
	if distance > get_stop_distance():
		var direction := signf(target_x - global_position.x)
		velocity.x = direction * get_move_speed()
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
		KIND_CHASER:
			if _uses_pounce():
				_update_pounce_behavior()
			else:
				_update_chase()
		_:
			_update_chase()


func _has_target() -> bool:
	return _target != null and is_instance_valid(_target)


func _uses_pounce() -> bool:
	return _kind == KIND_CHASER and _profile.has("attack")


func _face_target() -> void:
	if not _has_target():
		return
	var direction := signf(_target_x() - global_position.x)
	if is_zero_approx(direction):
		return
	_facing = 1 if direction > 0.0 else -1
	_apply_facing()


## 攻击时序 / 弹道参数的统一入口：实例配置优先，缺省回落到 KIND 常量。
func _attack_int(key: String, fallback: int) -> int:
	var attack: Dictionary = _profile.get("attack", {})
	return int(attack.get(key, fallback))


func _attack_float(key: String, fallback: float) -> float:
	var attack: Dictionary = _profile.get("attack", {})
	return float(attack.get(key, fallback))


func _attack_size(key: String, fallback: Vector2) -> Vector2:
	var attack: Dictionary = _profile.get("attack", {})
	var value: Vector2 = attack.get(key, fallback)
	return value * _world_scale


## 冲锋撞墙后的暴露窗口按原型取用实例配置或常量。
func _charge_stun_ticks() -> int:
	if _kind == KIND_ELITE:
		return _attack_int("stun_ticks", ELITE_STUN_TICKS)
	if _kind == KIND_CHIMERA_BOSS:
		return _attack_int("stun_ticks", BOSS_STUN_TICKS)
	if _uses_pounce():
		return _attack_int("stun_ticks", 14)
	return 0


## 开场冷却同样走实例配置：换原型和套配置时只维护这一处。
func _apply_kind_cooldowns() -> void:
	match _kind:
		KIND_PLANT:
			_action_cooldown = _attack_int("opening_cooldown_ticks", PLANT_OPENING_COOLDOWN_TICKS)
		KIND_ELITE:
			_action_cooldown = _attack_int("opening_cooldown_ticks", ELITE_OPENING_COOLDOWN_TICKS)
		KIND_CHIMERA_BOSS:
			_action_cooldown = _attack_int("opening_cooldown_ticks", BOSS_OPENING_COOLDOWN_TICKS)
			_volley_cooldown = _attack_int(
				"opening_volley_cooldown_ticks", BOSS_OPENING_VOLLEY_COOLDOWN_TICKS
			)
		KIND_CHASER:
			if _uses_pounce():
				_action_cooldown = _attack_int("opening_cooldown_ticks", 24)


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
	if distance < _attack_float("stand_min_distance", PLANT_STAND_MIN_DISTANCE) * _world_scale:
		velocity.x = -direction * get_move_speed()
	elif distance > _attack_float("stand_max_distance", PLANT_STAND_MAX_DISTANCE) * _world_scale:
		velocity.x = direction * get_move_speed() * 0.5


func _update_plant_behavior() -> void:
	_face_target()
	if _behavior_state == BEHAVIOR_WINDUP:
		velocity.x = 0.0
		_state_ticks -= 1
		if _state_ticks <= 0:
			_fire_projectile_at_target(
				_attack_float("projectile_speed", PLANT_PROJECTILE_SPEED),
				_attack_int("projectile_damage", PLANT_PROJECTILE_DAMAGE),
				_attack_size("projectile_size", PLANT_PROJECTILE_SIZE)
			)
			_behavior_state = BEHAVIOR_CHASE
			_state_ticks = 0
			_action_cooldown = _attack_int("fire_cooldown_ticks", PLANT_FIRE_COOLDOWN_TICKS)
		return

	_behavior_state = BEHAVIOR_CHASE
	if _action_cooldown > 0:
		_action_cooldown -= 1
	elif _has_target():
		_behavior_state = BEHAVIOR_WINDUP
		_state_ticks = _attack_int("windup_ticks", PLANT_WINDUP_TICKS)
		velocity.x = 0.0
		return
	_update_plant_positioning()


func _fire_projectile_at_target(speed: float, damage: int, size: Vector2) -> void:
	if not _has_target():
		return
	_shot_fired = true
	var direction := signf(_target_x() - global_position.x)
	if is_zero_approx(direction):
		direction = float(_facing)
	var origin := get_visual_anchor() + Vector2(direction * 12.0, -2.0) * _world_scale
	projectile_requested.emit(origin, Vector2(direction * speed * _world_scale, 0.0), damage, size)


func _update_elite_behavior() -> void:
	match _behavior_state:
		BEHAVIOR_WINDUP:
			_advance_charge_windup(
				_attack_int("charge_max_ticks", ELITE_CHARGE_MAX_TICKS),
				_attack_float("charge_speed", ELITE_CHARGE_SPEED)
			)
		BEHAVIOR_CHARGE:
			_advance_charge(_attack_float("charge_speed", ELITE_CHARGE_SPEED), _charge_stun_ticks())
		BEHAVIOR_STUN:
			_advance_stun(_attack_int("charge_cooldown_ticks", ELITE_CHARGE_COOLDOWN_TICKS))
		_:
			_behavior_state = BEHAVIOR_CHASE
			_update_chase()
			if _action_cooldown > 0:
				_action_cooldown -= 1
			elif _has_target():
				_enter_charge_windup(_attack_int("windup_ticks", ELITE_WINDUP_TICKS))


## 带 `attack` 配置的追击虫（L1 蕨芽甲虫）：近身压低前足 → 短扑咬 → 收招。
## 无 `attack` 配置的追击虫继续走 `_update_chase()`，既有行为完全不变。
func _update_pounce_behavior() -> void:
	match _behavior_state:
		BEHAVIOR_WINDUP:
			_advance_charge_windup(
				_attack_int("charge_max_ticks", 8),
				_attack_float("charge_speed", 190.0)
			)
		BEHAVIOR_CHARGE:
			_advance_charge(
				_attack_float("charge_speed", 190.0),
				_charge_stun_ticks()
			)
		BEHAVIOR_STUN:
			_advance_stun(_attack_int("charge_cooldown_ticks", 40))
		_:
			_behavior_state = BEHAVIOR_CHASE
			_update_chase()
			if _action_cooldown > 0:
				_action_cooldown -= 1
			elif _has_target() and not _moving_toward_target:
				_enter_charge_windup(_attack_int("windup_ticks", 18))


func _update_boss_behavior() -> void:
	_update_boss_phase()
	match _behavior_state:
		BEHAVIOR_WINDUP:
			_advance_charge_windup(
				_attack_int("charge_max_ticks", BOSS_CHARGE_MAX_TICKS),
				_attack_float("charge_speed", BOSS_CHARGE_SPEED)
			)
		BEHAVIOR_CHARGE:
			_advance_charge(_attack_float("charge_speed", BOSS_CHARGE_SPEED), _charge_stun_ticks())
		BEHAVIOR_STUN:
			var charge_cooldown := _attack_int(
				"phase2_charge_cooldown_ticks" if _phase_two else "charge_cooldown_ticks",
				BOSS_PHASE2_CHARGE_COOLDOWN_TICKS if _phase_two else BOSS_CHARGE_COOLDOWN_TICKS
			)
			var volley_cooldown := _attack_int(
				"phase2_volley_cooldown_ticks" if _phase_two else "volley_cooldown_ticks",
				BOSS_PHASE2_VOLLEY_COOLDOWN_TICKS if _phase_two else BOSS_VOLLEY_COOLDOWN_TICKS
			)
			_advance_stun(charge_cooldown, volley_cooldown)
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
			_volley_cooldown = _attack_int(
				"phase2_volley_cooldown_ticks" if _phase_two else "volley_cooldown_ticks",
				BOSS_PHASE2_VOLLEY_COOLDOWN_TICKS if _phase_two else BOSS_VOLLEY_COOLDOWN_TICKS
			)
		return
	if _volley_cooldown > 0:
		_volley_cooldown -= 1
	else:
		_volley_windup_ticks = _attack_int(
			"phase2_volley_windup_ticks" if _phase_two else "volley_windup_ticks",
			BOSS_PHASE2_VOLLEY_WINDUP_TICKS if _phase_two else BOSS_VOLLEY_WINDUP_TICKS
		)
		_moving_toward_target = false
		velocity.x = 0.0
		return
	if _action_cooldown > 0:
		_action_cooldown -= 1
	elif _has_target():
		_enter_charge_windup(_attack_int(
			"phase2_windup_ticks" if _phase_two else "windup_ticks",
			BOSS_PHASE2_WINDUP_TICKS if _phase_two else BOSS_WINDUP_TICKS
		))


## 精英与 Boss 共用的原地预警入口：清零追击约束并朝向目标。
func _enter_charge_windup(ticks: int) -> void:
	_behavior_state = BEHAVIOR_WINDUP
	_state_ticks = ticks
	_moving_toward_target = false
	velocity.x = 0.0
	_face_target()
	_begin_telegraph(ticks)


## 共享的蓄力状态推进；结束后转入冲撞，速度当帧生效。
func _advance_charge_windup(charge_ticks: int, charge_speed: float) -> void:
	_moving_toward_target = false
	velocity.x = 0.0
	_face_target()
	_state_ticks -= 1
	_advance_telegraph()
	if _state_ticks > 0:
		return
	_reset_telegraph()
	_behavior_state = BEHAVIOR_CHARGE
	_charge_direction = _facing
	_state_ticks = charge_ticks
	velocity.x = float(_charge_direction) * charge_speed * _world_scale


## 共享的冲撞状态推进；撞墙由 `_post_behavior_move()` 立即转入暴露窗口。
func _advance_charge(charge_speed: float, stun_ticks: int) -> void:
	_moving_toward_target = false
	velocity.x = float(_charge_direction) * charge_speed * _world_scale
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
		_action_cooldown = mini(_action_cooldown, _attack_int(
			"phase2_charge_cooldown_ticks", BOSS_PHASE2_COOLDOWN_FLOOR
		))
		_volley_cooldown = mini(_volley_cooldown, _attack_int(
			"phase2_volley_cooldown_ticks", BOSS_PHASE2_COOLDOWN_FLOOR + 8
		))
	if _profile.has("phase2_outline_color"):
		_apply_profile_visual()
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
	_shot_fired = true
	var projectile_speed := _attack_float("projectile_speed", BOSS_PROJECTILE_SPEED)
	if _phase_two:
		projectile_speed = _attack_float("phase2_projectile_speed", projectile_speed)
	var muzzle_x := 18.0
	if _profile.has("body_size"):
		var body_size: Vector2 = _profile["body_size"]
		muzzle_x = maxf(muzzle_x, body_size.x * 0.5)
	var offsets: Array[float] = []
	match count:
		1:
			offsets = [0.0]
		2:
			offsets = [-6.0, 6.0]
		_:
			offsets = [-10.0, 0.0, 10.0]
	for offset: float in offsets:
		# 齐射保持在地面玩家的起跳范围内，高个 Boss 仍从身体下部水平发弹。
		var origin := global_position.round() + Vector2(direction * muzzle_x, offset) * _world_scale
		projectile_requested.emit(
			origin,
			Vector2(direction * projectile_speed * _world_scale, 0.0),
			_attack_int("projectile_damage", BOSS_PROJECTILE_DAMAGE),
			_attack_size("projectile_size", BOSS_PROJECTILE_SIZE)
		)


func _enter_stun(ticks: int) -> void:
	_behavior_state = BEHAVIOR_STUN
	_state_ticks = ticks
	_charge_direction = 0
	_moving_toward_target = false
	velocity.x = 0.0
	_reset_telegraph()


## 冲撞撞墙/场地边界后进入暴露窗口；由移动后的真实位置判定。
func _post_behavior_move() -> void:
	if _behavior_state != BEHAVIOR_CHARGE:
		return
	var hit_wall := false
	if _charge_direction < 0 and global_position.x <= field_min_x + 0.5 * _world_scale:
		hit_wall = true
	elif _charge_direction > 0 and global_position.x >= field_max_x - 0.5 * _world_scale:
		hit_wall = true
	elif is_on_wall():
		hit_wall = true
	if not hit_wall:
		return
	var stun_ticks := _charge_stun_ticks()
	if stun_ticks > 0:
		_enter_stun(stun_ticks)


## 原型外观：体型、配色、边框与拼合部件都在同一份占位场景上切换。
func set_world_scale(scale: float) -> void:
	_world_scale = maxf(1.0, scale)
	_refresh_visual()


func get_world_scale() -> float:
	return _world_scale


func _kind_body_size() -> Vector2:
	match _kind:
		KIND_PLANT:
			return Vector2(18.0, 24.0)
		KIND_ELITE:
			return Vector2(26.0, 26.0)
		KIND_CHIMERA_BOSS:
			return Vector2(34.0, 34.0)
		_:
			return BODY_SIZE


func _sync_collision_shape_size(target_size: Vector2) -> void:
	if _collision_shape == null or _collision_shape.shape == null:
		return
	if not (_collision_shape.shape is RectangleShape2D):
		return
	var rect_shape := _collision_shape.shape as RectangleShape2D
	if rect_shape.size != target_size:
		var cloned := rect_shape.duplicate() as RectangleShape2D
		cloned.size = target_size
		_collision_shape.shape = cloned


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
	var s := _world_scale
	body.size = _kind_body_size() * s
	body.position = -body.size * 0.5
	match _kind:
		KIND_PLANT:
			body.color = Color(0.28, 0.68, 0.32, 1.0)
			_set_eye(eye_left, Rect2(Vector2(-6.0, -7.0) * s, Vector2(3.0, 3.0) * s))
			_set_eye(eye_right, Rect2(Vector2(3.0, -7.0) * s, Vector2(3.0, 3.0) * s))
			_set_outline(outline, Rect2(), false, Color.WHITE)
			if patch != null:
				patch.visible = false
		KIND_ELITE:
			body.color = Color(0.85, 0.4, 0.16, 1.0)
			_set_eye(eye_left, Rect2(Vector2(-8.0, -7.0) * s, Vector2(4.0, 5.0) * s))
			_set_eye(eye_right, Rect2(Vector2(4.0, -7.0) * s, Vector2(4.0, 5.0) * s))
			_set_outline(outline, Rect2(Vector2(-15.0, -15.0) * s, Vector2(30.0, 30.0) * s), true,
					Color(1.0, 0.82, 0.25, 1.0))
			if patch != null:
				patch.visible = false
		KIND_CHIMERA_BOSS:
			body.color = Color(0.55, 0.22, 0.7, 1.0)
			_set_eye(eye_left, Rect2(Vector2(-10.0, -9.0) * s, Vector2(5.0, 6.0) * s))
			_set_eye(eye_right, Rect2(Vector2(5.0, -9.0) * s, Vector2(5.0, 6.0) * s))
			_set_outline(outline, Rect2(Vector2(-19.0, -19.0) * s, Vector2(38.0, 38.0) * s), true,
					Color(0.95, 0.8, 0.3, 1.0))
			if patch != null:
				patch.visible = true
				patch.position = Vector2(9.0, -17.0) * s
				patch.size = Vector2(14.0, 14.0) * s
				patch.color = Color(0.28, 0.68, 0.32, 1.0)
		_:
			body.color = PLACEHOLDER_COLOR
			_set_eye(eye_left, Rect2(Vector2(-6.0, -5.0) * s, Vector2(3.0, 4.0) * s))
			_set_eye(eye_right, Rect2(Vector2(3.0, -5.0) * s, Vector2(3.0, 4.0) * s))
			_set_outline(outline, Rect2(), false, Color.WHITE)
			if patch != null:
				patch.visible = false
	_sync_collision_shape_size(body.size)


func _set_eye(eye: ColorRect, rect: Rect2) -> void:
	if eye == null:
		return
	eye.position = rect.position
	eye.size = rect.size


## 外观分两步：先按 KIND 铺默认原型，再叠加实例配置；没有实例配置时第二步无操作。
func _refresh_visual() -> void:
	if _sprite != null:
		_visual.remove_child(_sprite)
		_sprite.queue_free()
		_sprite = null
	if not _profile.has("sprite_meta"):
		_sprite_sheet.clear()
	if _profile.is_empty():
		clear_modular_rig()
	_apply_kind_visual()
	_apply_profile_visual()


## 实例外观覆盖：外形尺寸、配色、边框与拼合部件；外形变化同时驱动面部比例。
func has_modular_rig() -> bool:
	return _modular_rig != null and is_instance_valid(_modular_rig)


func get_modular_rig() -> ModularRigController:
	return _modular_rig


func clear_modular_rig() -> void:
	_modular_rig_meta_path = ""
	if _modular_rig != null and is_instance_valid(_modular_rig):
		_visual.remove_child(_modular_rig)
		_modular_rig.queue_free()
	_modular_rig = null
	if _visual != null:
		for name: String in ["Body", "EyeLeft", "EyeRight"]:
			var node := _visual.get_node_or_null(name) as CanvasItem
			if node != null:
				node.visible = true


func _sync_modular_rig_pose() -> void:
	if _modular_rig == null:
		return
	# 受击由 Shader 闪白，部件继续显示当前行为的姿势。
	var target_pose := "idle"
	if _behavior_state == BEHAVIOR_WINDUP:
		target_pose = "windup"
	elif _behavior_state == BEHAVIOR_CHARGE:
		target_pose = "claw_slam"
	elif _volley_windup_ticks > 0 or _shot_fired:
		target_pose = "volley_roar"
	if _modular_rig.get_pose() != target_pose:
		_modular_rig.set_pose(target_pose)


func _apply_profile_visual() -> void:
	if _visual == null or _profile.is_empty():
		return
	if _profile.has("sprite_meta"):
		if _sprite == null:
			clear_modular_rig()
			_sprite = AnimatedSprite2D.new()
			_sprite.name = "EnemySprite"
			_sprite.use_parent_material = true
			_sprite.centered = false
			_sprite.offset = _sprite_sheet.pivot_offset
			_sprite.sprite_frames = _sprite_sheet.sprite_frames
			_visual.add_child(_sprite)
			_sprite.play(&"idle")
		_sync_collision_shape_size(get_body_size())
		_sprite.position.y = get_body_size().y * 0.5
		for part in ["Body", "Outline", "Patch", "EyeLeft", "EyeRight"]:
			_visual.get_node(part).visible = false
		return
	if _profile.has("modular_rig_meta"):
		var rig_path := str(_profile["modular_rig_meta"])
		if _modular_rig == null or _modular_rig_meta_path != rig_path:
			clear_modular_rig()
			_modular_rig = ModularRigController.new()
			_modular_rig.name = "ModularRig"
			_visual.add_child(_modular_rig)
			var err := _modular_rig.load_from_meta(rig_path)
			if err.is_empty():
				_modular_rig_meta_path = rig_path
			else:
				push_warning("敌人部件图集加载失败：%s" % err)
				clear_modular_rig()
		if _modular_rig != null:
			# 图集朝左且已按 2× 制作，父节点负责最终朝向。
			_modular_rig.scale = Vector2(-1.0, 1.0)
			_modular_rig.position = Vector2(0.0, BODY_SIZE.y * 0.5)
			if _uses_rig_geometry():
				_modular_rig.scale *= _world_scale / ModularRigController.NATIVE_WORLD_SCALE
				_modular_rig.position.y = _rig_foot_height()
			for name: String in ["Body", "Outline", "Patch", "EyeLeft", "EyeRight"]:
				var node := _visual.get_node_or_null(name) as CanvasItem
				if node != null:
					node.visible = false
			return
	else:
		clear_modular_rig()
	var body := _visual.get_node_or_null("Body") as ColorRect
	if body == null:
		return
	var outline := _visual.get_node_or_null("Outline") as ColorRect
	var patch := _visual.get_node_or_null("Patch") as ColorRect
	var size_changed := _profile.has("body_size")
	if size_changed:
		body.size = get_body_size()
		body.position = -body.size * 0.5
		_apply_profile_eyes(body.size)
	if _profile.has("body_color"):
		body.color = _profile["body_color"]
	# 边框统一按当前外形重算：外形变化时跟随，单独配置 outline_margin / outline_color
	# 也生效（例如 {"outline_margin": 0.0} 必须把边框收起）。
	var outline_configured := _profile.has("outline_color") or _profile.has("outline_margin")
	if outline != null and (size_changed or outline_configured):
		var outline_margin := float(_profile.get("outline_margin", 2.0)) * _world_scale
		var outline_shown := (outline.visible or outline_configured) and outline_margin > 0.0
		var outline_color: Color = outline.color
		if _profile.has("outline_color") and _profile["outline_color"] is Color:
			outline_color = _profile["outline_color"]
		if _phase_two:
			outline_color = _profile.get("phase2_outline_color", outline_color)
		if outline_shown:
			_set_outline(
				outline,
				EnemyProfile.body_box(body.size).grow(outline_margin),
				true,
				outline_color
			)
		else:
			_set_outline(outline, Rect2(), false, outline_color)
	if _profile.has("patch_color"):
		var patch_color: Variant = _profile["patch_color"]
		if patch != null:
			if patch_color is Color:
				patch.visible = true
				patch.color = patch_color
				var patch_size: Vector2 = _profile.get("patch_size", Vector2(14.0, 14.0))
				var patch_offset: Vector2 = _profile.get("patch_offset", Vector2(9.0, -17.0))
				patch.size = patch_size * _world_scale
				patch.position = patch_offset * _world_scale
			else:
				patch.visible = false


## 面部按外形等比分布；20×20 时与场景默认眼框完全一致（-6,-5,3,4）与（3,-5,3,4）。
func _apply_profile_eyes(body_size: Vector2) -> void:
	if _visual == null:
		return
	var eye_left := _visual.get_node_or_null("EyeLeft") as ColorRect
	var eye_right := _visual.get_node_or_null("EyeRight") as ColorRect
	var eye_width := maxf(2.0, roundf(body_size.x * 0.15))
	var eye_height := maxf(2.0, roundf(body_size.y * 0.20))
	var eye_top := -roundf(body_size.y * 0.25)
	var eye_gap := roundf(body_size.x * 0.15)
	_set_eye(eye_left, Rect2(-eye_gap - eye_width, eye_top, eye_width, eye_height))
	_set_eye(eye_right, Rect2(eye_gap, eye_top, eye_width, eye_height))


## 预警节点与敌人同时创建；排在 Visual 之前，保证地面带画在身体下方。
func _ensure_telegraph() -> void:
	if _telegraph != null and is_instance_valid(_telegraph):
		return
	_telegraph = get_node_or_null("ChargeTelegraph") as ChargeTelegraph
	if _telegraph == null:
		_telegraph = ChargeTelegraph.new()
		_telegraph.name = "ChargeTelegraph"
		add_child(_telegraph)
	if _telegraph.get_index() != 0:
		move_child(_telegraph, 0)


func _telegraph_enabled() -> bool:
	if _kind == KIND_ELITE:
		return bool(_profile.get("charge_telegraph", true))
	return _kind == KIND_CHIMERA_BOSS and bool(_profile.get("charge_telegraph", false))


## 进入预警：打开 A（地面带）与 B（本体形变）的同一时间窗口。
func _begin_telegraph(ticks: int) -> void:
	_windup_total_ticks = maxi(ticks, 1)
	_telegraph_direction = _facing
	_telegraph_active = _telegraph_enabled()
	_telegraph_progress = 0.0
	_sync_telegraph()


## 每 tick 由剩余预警 tick 推出进度；进度只在开启时推进。
func _advance_telegraph() -> void:
	if not _telegraph_active:
		return
	_telegraph_direction = _facing
	_telegraph_progress = 1.0 - float(_state_ticks) / float(maxi(_windup_total_ticks, 1))


func _reset_telegraph() -> void:
	_telegraph_active = false
	_telegraph_progress = 0.0
	_windup_total_ticks = 0
	_telegraph_direction = _facing
	if _telegraph != null and is_instance_valid(_telegraph):
		_telegraph.hide_telegraph()


func _sync_telegraph() -> void:
	if _telegraph == null or not is_instance_valid(_telegraph):
		return
	if not _telegraph_active:
		_telegraph.hide_telegraph()
		return
	_telegraph.show_telegraph(global_position.round(), _telegraph_direction, field_min_x, field_max_x, _world_scale)
	_telegraph.set_progress(_telegraph_progress)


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
	if _visual == null:
		return
	# B 通道：沿冲锋轴拉伸 + 垂直压缩 + 反向小幅后撤，全部只作用于 Visual。
	var stretch := _telegraph_progress if _telegraph_active else 0.0
	var recoil := -float(_telegraph_direction) * TELEGRAPH_RECOIL_PIXELS * stretch * _world_scale
	var anchor := get_visual_anchor()
	_visual.position = anchor - global_position + Vector2(recoil, 0.0)
	_visual.scale = Vector2(
		float(_facing) * (1.0 + TELEGRAPH_STRETCH * stretch),
		1.0 - TELEGRAPH_SQUASH * stretch
	)
	_sync_telegraph()


func _apply_facing() -> void:
	if _visual == null:
		return
	_visual.scale.x = _facing


## 只读战斗状态。远程出手从发弹帧起播放一次，命中与预警仍由原有 tick 驱动。
func _sync_sprite_action() -> void:
	var frames := _sprite.sprite_frames
	var action := &"idle"
	if _dying:
		action = &"death"
	elif _hitstun_ticks > 0:
		action = &"hurt"
	elif is_telegraphing():
		action = &"windup"
	elif is_charging() or _shot_fired:
		action = &"attack"
	elif _sprite.animation == &"attack" and _sprite.is_playing() and not frames.get_animation_loop(&"attack") and (_kind == KIND_PLANT or _kind == KIND_CHIMERA_BOSS):
		return
	elif not is_zero_approx(velocity.x):
		action = &"move" if frames.has_animation(&"move") else &"run"
	if not frames.has_animation(action):
		action = &"idle"
	if _sprite.animation != action:
		_sprite.play(action)


## 把当前状态写进 shader：受击闪白；死亡时灰度 0→1、透明度 1→0。
func _apply_visual_state() -> void:
	if _sprite != null:
		_sync_sprite_action()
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
	if _modular_rig != null:
		_modular_rig.set_flash(flash)
		_modular_rig.set_grayscale(grayscale)
		_modular_rig.set_alpha(alpha)
		_modular_rig.set_telegraph(telegraph)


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
		var limit := target_x - direction * get_stop_distance()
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
	# 实例配置声明了生命时，共享表的生命只是未配置实例的默认值，不再联动本实例。
	if old_max != max_health and _health > 0 and not _profile.has("max_health"):
		_health = clampi(_health + max_health - old_max, 1, max_health)
		health_changed.emit(_health, get_max_health())
