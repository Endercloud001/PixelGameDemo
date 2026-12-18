class_name Player
extends CharacterBody2D

const WeaponActionsScript := preload("res://scripts/combat/weapon_actions.gd")

const DEFAULT_MAX_SPEED := 80.0
const DEFAULT_ACCELERATION := 800.0
const DEFAULT_DECELERATION := 1200.0

# 跳跃与空中控制参数（#5）。全部可调，默认值来自垂直切片参数表。
const DEFAULT_JUMP_SPEED := 300.0
const DEFAULT_RISE_GRAVITY := 900.0
const DEFAULT_FALL_GRAVITY := 1350.0
const DEFAULT_MAX_FALL_SPEED := 400.0
const DEFAULT_JUMP_CUT_FACTOR := 0.45
const DEFAULT_JUMP_CUT_WINDOW_TICKS := 10
const DEFAULT_MAX_JUMPS := 1
const DEFAULT_AIR_ACCELERATION := 600.0
const DEFAULT_AIR_DECELERATION := 400.0
const DEFAULT_COYOTE_WINDOW_TICKS := CoyoteTimer.DEFAULT_WINDOW_TICKS
const DEFAULT_JUMP_BUFFER_TICKS := InputBuffer.DEFAULT_JUMP_WINDOW_TICKS

# 长剑挥砍参数（#9）。默认值来自垂直切片参数表。
const DEFAULT_ATTACK_ANTICIPATION_TICKS := LongswordSlash.DEFAULT_ANTICIPATION_TICKS
const DEFAULT_ATTACK_ACTIVE_TICKS := LongswordSlash.DEFAULT_ACTIVE_TICKS
const DEFAULT_ATTACK_RECOVERY_TICKS := LongswordSlash.DEFAULT_RECOVERY_TICKS
const DEFAULT_ATTACK_MOVE_SPEED := 32.0
const DEFAULT_ATTACK_DAMAGE := LongswordSlash.DEFAULT_DAMAGE
const DEFAULT_ATTACK_BOX := LongswordSlash.DEFAULT_ATTACK_BOX
## 暴击命中时在本次攻击伤害上再乘的固定倍率。
const CRIT_DAMAGE_MULTIPLIER := 1.5

# 偏袒判定框（#10）。所有实际框都由 HitboxResolver 从基准框算出，参数按每边整数像素配置。
const BODY_BASE_BOX := Rect2(-8.0, -14.0, 16.0, 28.0)
const DEFAULT_HURTBOX_INSET_PIXELS := 1
const DEFAULT_ATTACKBOX_OUTSET_PIXELS := 2

# 生命、受击与无敌（#11）。默认值来自垂直切片参数表。
const DEFAULT_MAX_HEALTH := 30
const DEFAULT_KNOCKBACK_SPEED := 120.0
const DEFAULT_HITSTUN_TICKS := 6
const DEFAULT_INVULNERABILITY_TICKS := 60
const DEFAULT_INVULNERABILITY_BLINK_INTERVAL_TICKS := 4
## 锁血保护授予的最短无敌帧；与印记加成后的有效受击无敌帧取较大者。
const DEFAULT_LAST_STAND_INVULNERABILITY_TICKS := 120
## 「背水增伤」赐福的低生命阈值比例（按有效最大生命向上取整）。
const DESPERATE_POWER_HEALTH_RATIO := 0.3
## 「背水增伤」赐福在低生命条件下额外叠加的攻击伤害倍率。
const DESPERATE_POWER_DAMAGE_BONUS := 0.3
## 补给物减伤最多叠加到 80%，避免出现完全免伤。
const MAX_SUPPLEMENT_DAMAGE_REDUCTION := 0.8

## 仅在一次有效伤害把正数生命扣至零时发出。
signal health_depleted

## 锁血保护触发时发出一次；此时生命已保底为 1，且绝不发出 health_depleted。
signal last_stand_triggered

## 锁血保护剩余次数变化时发出；用于 HUD 显示与调试观察。
signal last_stand_charges_changed(remaining: int)

## 生命变化是画面角落生命格的唯一数据源。
signal health_changed(current_health: int, max_health: int)
signal barrier_changed(current_barrier: int)
signal input_source_changed(source: InputSource)

const PARAMETER_DEFAULTS := {
	"player.body_box": BODY_BASE_BOX,
	"player.attack_buffer_ticks": InputBuffer.DEFAULT_ATTACK_WINDOW_TICKS,
	"player.attack_turn_ticks": LongswordSlash.TURN_WINDOW_TICKS,
	"player.max_speed": DEFAULT_MAX_SPEED,
	"player.acceleration": DEFAULT_ACCELERATION,
	"player.deceleration": DEFAULT_DECELERATION,
	"player.jump_speed": DEFAULT_JUMP_SPEED,
	"player.rise_gravity": DEFAULT_RISE_GRAVITY,
	"player.fall_gravity": DEFAULT_FALL_GRAVITY,
	"player.max_fall_speed": DEFAULT_MAX_FALL_SPEED,
	"player.jump_cut_factor": DEFAULT_JUMP_CUT_FACTOR,
	"player.jump_cut_window_ticks": DEFAULT_JUMP_CUT_WINDOW_TICKS,
	"player.max_jumps": DEFAULT_MAX_JUMPS,
	"player.air_acceleration": DEFAULT_AIR_ACCELERATION,
	"player.air_deceleration": DEFAULT_AIR_DECELERATION,
	"player.coyote_window_ticks": DEFAULT_COYOTE_WINDOW_TICKS,
	"player.jump_buffer_ticks": DEFAULT_JUMP_BUFFER_TICKS,
	"player.attack_anticipation_ticks": DEFAULT_ATTACK_ANTICIPATION_TICKS,
	"player.attack_active_ticks": DEFAULT_ATTACK_ACTIVE_TICKS,
	"player.attack_recovery_ticks": DEFAULT_ATTACK_RECOVERY_TICKS,
	"player.attack_move_speed": DEFAULT_ATTACK_MOVE_SPEED,
	"player.attack_damage": DEFAULT_ATTACK_DAMAGE,
	"player.attack_box": DEFAULT_ATTACK_BOX,
	"player.hurtbox_inset_pixels": DEFAULT_HURTBOX_INSET_PIXELS,
	"player.attackbox_outset_pixels": DEFAULT_ATTACKBOX_OUTSET_PIXELS,
	"player.max_health": DEFAULT_MAX_HEALTH,
	"player.knockback_speed": DEFAULT_KNOCKBACK_SPEED,
	"player.hitstun_ticks": DEFAULT_HITSTUN_TICKS,
	"player.invulnerability_ticks": DEFAULT_INVULNERABILITY_TICKS,
	"player.invulnerability_blink_interval_ticks": DEFAULT_INVULNERABILITY_BLINK_INTERVAL_TICKS,
	"player.last_stand_invulnerability_ticks": DEFAULT_LAST_STAND_INVULNERABILITY_TICKS,
}

var parameters := FeelParameters.new(PARAMETER_DEFAULTS)
## 绑定房间共享表后，导出属性只读；调参统一走面板的 edit/restore 提交。
var _parameters_bound := false

@export var body_box: Rect2 = BODY_BASE_BOX:
	get: return parameters.rect("player.body_box")
	set(value): _edit_parameter("player.body_box", value)
@export var attack_buffer_ticks: int = InputBuffer.DEFAULT_ATTACK_WINDOW_TICKS:
	get: return parameters.read("player.attack_buffer_ticks")
	set(value): _edit_parameter("player.attack_buffer_ticks", value)
@export var attack_turn_ticks: int = LongswordSlash.TURN_WINDOW_TICKS:
	get: return parameters.read("player.attack_turn_ticks")
	set(value): _edit_parameter("player.attack_turn_ticks", value)
@export var max_speed: float = DEFAULT_MAX_SPEED:
	get: return parameters.read("player.max_speed")
	set(value): _edit_parameter("player.max_speed", value)
@export var acceleration: float = DEFAULT_ACCELERATION:
	get: return parameters.read("player.acceleration")
	set(value): _edit_parameter("player.acceleration", value)
@export var deceleration: float = DEFAULT_DECELERATION:
	get: return parameters.read("player.deceleration")
	set(value): _edit_parameter("player.deceleration", value)
@export var jump_speed: float = DEFAULT_JUMP_SPEED:
	get: return parameters.read("player.jump_speed")
	set(value): _edit_parameter("player.jump_speed", value)
@export var rise_gravity: float = DEFAULT_RISE_GRAVITY:
	get: return parameters.read("player.rise_gravity")
	set(value): _edit_parameter("player.rise_gravity", value)
@export var fall_gravity: float = DEFAULT_FALL_GRAVITY:
	get: return parameters.read("player.fall_gravity")
	set(value): _edit_parameter("player.fall_gravity", value)
@export var max_fall_speed: float = DEFAULT_MAX_FALL_SPEED:
	get: return parameters.read("player.max_fall_speed")
	set(value): _edit_parameter("player.max_fall_speed", value)
@export var jump_cut_factor: float = DEFAULT_JUMP_CUT_FACTOR:
	get: return parameters.read("player.jump_cut_factor")
	set(value): _edit_parameter("player.jump_cut_factor", value)
@export var jump_cut_window_ticks: int = DEFAULT_JUMP_CUT_WINDOW_TICKS:
	get: return parameters.read("player.jump_cut_window_ticks")
	set(value): _edit_parameter("player.jump_cut_window_ticks", value)
@export var max_jumps: int = DEFAULT_MAX_JUMPS:
	get: return parameters.read("player.max_jumps")
	set(value): _edit_parameter("player.max_jumps", value)
@export var air_acceleration: float = DEFAULT_AIR_ACCELERATION:
	get: return parameters.read("player.air_acceleration")
	set(value): _edit_parameter("player.air_acceleration", value)
@export var air_deceleration: float = DEFAULT_AIR_DECELERATION:
	get: return parameters.read("player.air_deceleration")
	set(value): _edit_parameter("player.air_deceleration", value)
@export var coyote_window_ticks: int = DEFAULT_COYOTE_WINDOW_TICKS:
	get: return parameters.read("player.coyote_window_ticks")
	set(value): _edit_parameter("player.coyote_window_ticks", value)
@export var jump_buffer_ticks: int = DEFAULT_JUMP_BUFFER_TICKS:
	get: return parameters.read("player.jump_buffer_ticks")
	set(value): _edit_parameter("player.jump_buffer_ticks", value)
@export var attack_anticipation_ticks: int = DEFAULT_ATTACK_ANTICIPATION_TICKS:
	get: return parameters.read("player.attack_anticipation_ticks")
	set(value): _edit_parameter("player.attack_anticipation_ticks", value)
@export var attack_active_ticks: int = DEFAULT_ATTACK_ACTIVE_TICKS:
	get: return parameters.read("player.attack_active_ticks")
	set(value): _edit_parameter("player.attack_active_ticks", value)
@export var attack_recovery_ticks: int = DEFAULT_ATTACK_RECOVERY_TICKS:
	get: return parameters.read("player.attack_recovery_ticks")
	set(value): _edit_parameter("player.attack_recovery_ticks", value)
@export var attack_move_speed: float = DEFAULT_ATTACK_MOVE_SPEED:
	get: return parameters.read("player.attack_move_speed")
	set(value): _edit_parameter("player.attack_move_speed", value)
@export var attack_damage: int = DEFAULT_ATTACK_DAMAGE:
	get: return parameters.read("player.attack_damage")
	set(value): _edit_parameter("player.attack_damage", value)
@export var attack_box: Rect2 = DEFAULT_ATTACK_BOX:
	get: return parameters.rect("player.attack_box")
	set(value): _edit_parameter("player.attack_box", value)
@export var hurtbox_inset_pixels: int = DEFAULT_HURTBOX_INSET_PIXELS:
	get: return parameters.read("player.hurtbox_inset_pixels")
	set(value): _edit_parameter("player.hurtbox_inset_pixels", value)
@export var attackbox_outset_pixels: int = DEFAULT_ATTACKBOX_OUTSET_PIXELS:
	get: return parameters.read("player.attackbox_outset_pixels")
	set(value): _edit_parameter("player.attackbox_outset_pixels", value)

@export var max_health: int = DEFAULT_MAX_HEALTH:
	get: return parameters.read("player.max_health")
	set(value): _edit_parameter("player.max_health", value)
@export var knockback_speed: float = DEFAULT_KNOCKBACK_SPEED:
	get: return parameters.read("player.knockback_speed")
	set(value): _edit_parameter("player.knockback_speed", value)
@export var hitstun_ticks: int = DEFAULT_HITSTUN_TICKS:
	get: return parameters.read("player.hitstun_ticks")
	set(value): _edit_parameter("player.hitstun_ticks", value)
@export var invulnerability_ticks: int = DEFAULT_INVULNERABILITY_TICKS:
	get: return parameters.read("player.invulnerability_ticks")
	set(value): _edit_parameter("player.invulnerability_ticks", value)
@export var invulnerability_blink_interval_ticks: int = DEFAULT_INVULNERABILITY_BLINK_INTERVAL_TICKS:
	get: return parameters.read("player.invulnerability_blink_interval_ticks")
	set(value): _edit_parameter("player.invulnerability_blink_interval_ticks", value)
@export var last_stand_invulnerability_ticks: int = DEFAULT_LAST_STAND_INVULNERABILITY_TICKS:
	get: return parameters.read("player.last_stand_invulnerability_ticks")
	set(value): _edit_parameter("player.last_stand_invulnerability_ticks", value)

@export_enum("longsword", "dual_blades", "bow", "staff") var starting_weapon := WeaponActionsScript.LONGSWORD
@export var use_catgirl_sprite: bool = false
@export var restrict_ranged_while_moving_or_airborne: bool = false

const CATGIRL_WEAPON_ORDER: Array[String] = ["longsword", "dual_blades", "bow", "staff"]

var facing: int = 1
var aim_mode := TouchSettings.CONE_60
var _ranged_input := ActionState.new()

var _input_source: InputSource
var _coyote: CoyoteTimer
var _input_buffer: InputBuffer
var _slash: LongswordSlash
var weapon_actions: WeaponActionsScript
var _tick: int = 0
var _jumps_used: int = 0
var _jumping: bool = false
var fixed_jump_height: bool = false
var _can_cut_jump: bool = false
var _jump_elapsed_ticks: int = 0
var _jump_started_this_tick: bool = false
var _was_on_floor: bool = false
var _floor_contact_valid: bool = true
var _health: int = DEFAULT_MAX_HEALTH
var _invulnerable_ticks: int = 0
var _barrier := 0
var _received_slows: Dictionary = {}
var _status_tick := 0
var _hitstun_ticks: int = 0
var _knockback_velocity_x: float = 0.0

## 本场战斗可用的锁血保护次数；训练房与独立场景默认 0，不改变原有死亡逻辑。
var _last_stand_charges: int = 0
## 本局持有的赐福 ID；只在本局 RoomController 注入的 Player 实例上生效。
var _benedictions: Array[String] = []
## 商店购买的临时补给物加成；只在本场战斗实例上生效。
var _supplement_attack_bonus: float = 0.0
var _supplement_crit_bonus: float = 0.0
var _supplement_damage_reduction: float = 0.0
## 「开场护盾」赐福是否仍可抵挡本场战斗的第一次伤害。
var _first_damage_guard: bool = true
## 由 RunController 按 shop_items.json 的 opening_guard 效果注入；1.0 表示不减免。
var _opening_guard_damage_multiplier: float = 1.0

# 局内印记只在本局的 Player 实例上计算，不写回 FeelParameters。
var _run_marks: Array = []
var _run_multipliers: Dictionary = {}
var _effective_max_speed: float = DEFAULT_MAX_SPEED
var _effective_jump_speed: float = DEFAULT_JUMP_SPEED
var _effective_fall_gravity: float = DEFAULT_FALL_GRAVITY
var _effective_coyote_window_ticks: int = DEFAULT_COYOTE_WINDOW_TICKS
var _effective_attack_move_speed: float = DEFAULT_ATTACK_MOVE_SPEED
var _effective_attack_anticipation_ticks: int = DEFAULT_ATTACK_ANTICIPATION_TICKS
var _effective_attack_recovery_ticks: int = DEFAULT_ATTACK_RECOVERY_TICKS
var _effective_attack_damage: int = DEFAULT_ATTACK_DAMAGE
var _effective_attack_box: Rect2 = DEFAULT_ATTACK_BOX
var _effective_crit_chance: float = 0.0
var _effective_invulnerability_ticks: int = DEFAULT_INVULNERABILITY_TICKS
var _effective_max_health: int = DEFAULT_MAX_HEALTH
var _crit_rng := RandomNumberGenerator.new()

var _appearance_meta := ""
var _catgirl_enabled := false
var _catgirl_root: Node2D
var _catgirl_body: AnimatedSprite2D
var _catgirl_weapon: AnimatedSprite2D
var _catgirl_weapon_frames: Dictionary = {}
var _catgirl_weapon_id := ""
var _catgirl_anim := ""
var _catgirl_land_ticks := 0
var _catgirl_ranged_attack_ticks := 0
var _catgirl_prev_jumps_used := 0
var _catgirl_prev_move_axis := 0.0
var _catgirl_prev_bow_phase := 0
var _catgirl_frame_locked := false

@onready var _collision_shape: CollisionShape2D = $CollisionShape2D
@onready var _visual: Node2D = $Visual
@onready var _slash_visual: ColorRect = $Visual/Slash
@onready var _combat_simulation := get_parent() as CombatSimulation


func _ready() -> void:
	_apply_economy_defaults()
	if _input_source == null:
		_input_source = DeviceInputSource.new()
	_refresh_effective_values()
	_coyote = CoyoteTimer.new(_effective_coyote_window_ticks)
	_sync_run_coyote()
	_input_buffer = InputBuffer.new({
		InputBuffer.JUMP: jump_buffer_ticks,
		InputBuffer.ATTACK: attack_buffer_ticks,
	})
	_slash = LongswordSlash.new(
		attack_anticipation_ticks,
		attack_active_ticks,
		attack_recovery_ticks,
		attack_damage,
		attack_box
	)
	_slash.turn_window_ticks = attack_turn_ticks
	weapon_actions = WeaponActionsScript.new(_slash)
	weapon_actions.equip(starting_weapon)
	_apply_effective_values_to_slash()
	_crit_rng.seed = 0
	_health = get_max_health()
	_first_damage_guard = true
	sync_collision_shape_to_body_box()
	if use_catgirl_sprite:
		enable_catgirl_sprite()
	_update_visual_anchor()
	_update_slash_visual()


## 运行期读取经济规则表的生命/攻击基准，避免脚本常量成为唯一真源。
func _apply_economy_defaults() -> void:
	parameters.edit("player.max_health", EconomyRules.initial_health())
	parameters.edit("player.attack_damage", EconomyRules.base_attack_damage())


func set_input_source(source: InputSource) -> void:
	if source == _input_source:
		return
	cancel_attack_input()
	_input_source = source
	input_source_changed.emit(source)


func get_input_source() -> InputSource:
	return _input_source


func reset_for_room(spawn_position: Vector2) -> void:
	clear_barrier()
	_received_slows.clear()
	_status_tick = 0
	global_position = spawn_position
	velocity = Vector2.ZERO
	facing = 1
	_visual.scale.x = facing
	_jumps_used = 0
	_jumping = false
	_can_cut_jump = false
	_jump_elapsed_ticks = 0
	_jump_started_this_tick = false
	_was_on_floor = false
	# 瞬移后 CharacterBody2D 仍保留上次滑动的碰撞结果，等正常推进再重新采样。
	_floor_contact_valid = false
	_coyote.reset()
	_input_buffer.clear_all()
	weapon_actions.reset()
	cancel_attack_input()
	_invulnerable_ticks = 0
	_hitstun_ticks = 0
	_knockback_velocity_x = 0.0
	_crit_rng.seed = 0
	_health = maxi(get_max_health(), 0)
	_first_damage_guard = true
	_catgirl_land_ticks = 0
	_catgirl_ranged_attack_ticks = 0
	_catgirl_prev_jumps_used = 0
	_catgirl_prev_bow_phase = 0
	_catgirl_frame_locked = false
	_catgirl_anim = ""
	_update_catgirl_animation(0.0, false)
	_update_invulnerability_visual()
	_update_visual_anchor()
	_update_slash_visual()
	health_changed.emit(_health, get_max_health())


## 设置本局的印记（契约里选中的 mark 与 negative_mark 的扁平数组）。
##
## 一次性从 FeelParameters 的基值算出有效值并缓存，之后的物理推进只读缓存；
## 参数表本身保持不变，因此不会污染全局配置和后续房间的基准。
func apply_run_marks(marks: Array) -> void:
	var old_max := get_max_health()
	# 先按同 id 取绝对值更大者合并，再算倍率，避免重复印记被加总。
	_run_marks = RunBuild.merge([], marks)
	weapon_actions.configure_mechanics(_run_marks)
	_run_multipliers = RunBuild.multipliers(_run_marks)
	_refresh_effective_values()
	_sync_run_coyote()
	var new_max := get_max_health()
	if new_max > old_max and _health > 0:
		# 有效最大生命提升时当前生命等量增加，并钳制在 [0, 新上限]。
		_health = mini(new_max, _health + new_max - old_max)
		health_changed.emit(_health, new_max)
	elif new_max < old_max:
		var clamped := clampi(_health, 0, new_max)
		if clamped != _health:
			_health = clamped
			health_changed.emit(_health, new_max)


## 当前生效倍率表，供调试或测试读取；返回副本，调用方改动不影响本局。
func get_run_multipliers() -> Dictionary:
	return _run_multipliers.duplicate()


## 当前生效值（基值已乘局内倍率），供调试或测试读取；不写回参数表。
func get_run_effective_values() -> Dictionary:
	return {
		"player.max_speed": _effective_max_speed,
		"player.jump_speed": _effective_jump_speed,
		"player.fall_gravity": _effective_fall_gravity,
		"player.coyote_window_ticks": _effective_coyote_window_ticks,
		"player.attack_move_speed": _effective_attack_move_speed,
		"player.attack_anticipation_ticks": _effective_attack_anticipation_ticks,
		"player.attack_recovery_ticks": _effective_attack_recovery_ticks,
		"player.attack_damage": get_attack_damage(),
		"player.attack_box": _effective_attack_box,
		"player.crit_chance": _effective_crit_chance,
		"player.invulnerability_ticks": _effective_invulnerability_ticks,
		"player.max_health": _effective_max_health,
	}


## 满血加成先于暴击，仍按每次命中分别取整。
func resolve_hit_damage(damage: float, full_health: bool, critical: bool) -> int:
	if full_health:
		damage *= _multiplier("player.opening_strike")
	var base := maxi(1, roundi(damage))
	if critical:
		return roundi(base * CRIT_DAMAGE_MULTIPLIER * _multiplier("player.crit_damage"))
	return base


## 当前暴击概率，已钳制在 0.0..1.0。
func get_crit_chance() -> float:
	return _effective_crit_chance


## 本次攻击是否暴击；固定种子的 RNG 保证同输入可复现，0%/100% 直接短路。
func roll_crit(bonus := 0.0) -> bool:
	var chance := _effective_crit_chance + bonus
	if chance <= 0.0:
		return false
	if chance >= 1.0:
		return true
	return _crit_rng.randf() < chance


## 直接设置当前生命（跨房间传递用），钳制在 0..max_health。
func set_health(value: int) -> void:
	var clamped := clampi(value, 0, maxi(get_max_health(), 0))
	if clamped == _health:
		return
	_health = clamped
	if _health == 0:
		_cancel_attack_on_death()
	health_changed.emit(_health, get_max_health())


func equip_weapon(id: String) -> bool:
	if not weapon_actions.equip(id):
		return false
	weapon_actions.configure_mechanics(_run_marks)
	cancel_attack_input()
	_update_slash_visual()
	# 正常入房装备入口发生在首物理帧之前；立刻把武器层切到新武器并复制当前身体帧。
	_sync_catgirl_weapon_frames()
	return true


func cancel_attack_input() -> void:
	_ranged_input = ActionState.new()
	if _input_source is DeviceInputSource:
		(_input_source as DeviceInputSource).cancel_attack()
	if weapon_actions != null:
		weapon_actions.cancel_input()
		_input_buffer.clear(InputBuffer.ATTACK)


func _cancel_attack_on_death() -> void:
	clear_barrier()
	if weapon_actions != null:
		weapon_actions.reset()
		cancel_attack_input()
		_update_slash_visual()


func consume_ranged_input() -> ActionState:
	var input := _ranged_input
	_ranged_input = ActionState.new()
	return input


func get_weapon_id() -> String:
	return weapon_actions.weapon_id


func set_weapon_id(weapon_id: String) -> bool:
	if weapon_actions == null or not weapon_actions.equip(weapon_id):
		return false
	_sync_catgirl_weapon_frames()
	return true


func cycle_weapon() -> String:
	var current := get_weapon_id()
	var idx := CATGIRL_WEAPON_ORDER.find(current)
	var next_id := CATGIRL_WEAPON_ORDER[(idx + 1) % CATGIRL_WEAPON_ORDER.size()]
	set_weapon_id(next_id)
	return next_id


func is_catgirl_sprite_enabled() -> bool:
	return _catgirl_enabled


func get_catgirl_animation() -> String:
	return _catgirl_anim


func sync_collision_shape_to_body_box() -> void:
	if _collision_shape == null or _collision_shape.shape == null:
		return
	if not (_collision_shape.shape is RectangleShape2D):
		return
	var box := body_box
	var rect_shape := _collision_shape.shape as RectangleShape2D
	if rect_shape.size != box.size or _collision_shape.position != box.get_center():
		var cloned := rect_shape.duplicate() as RectangleShape2D
		cloned.size = box.size
		_collision_shape.shape = cloned
		_collision_shape.position = box.get_center()
	if _catgirl_root != null:
		_catgirl_root.position = Vector2(0.0, box.end.y)


func enable_catgirl_sprite(meta_path: String = "") -> bool:
	if _visual == null:
		return false
	if meta_path.is_empty():
		meta_path = ArtCatalog.appearance("hermo", "default").get("meta_path", "")
	if meta_path.is_empty():
		return false
	if _catgirl_enabled and _appearance_meta == meta_path:
		# 同 meta 路径早退时也要补齐武器层同步，避免换装调用掩盖未同步的武器显示。
		_sync_catgirl_weapon_frames()
		return true
	var loaded := SpriteMetadataLoader.load_character_sheet(meta_path)
	if not str(loaded.get("error", "")).is_empty():
		push_warning("猫娘精灵加载失败，回退占位色块：%s" % str(loaded["error"]))
		return false
	var meta: Dictionary = loaded["meta"]
	var weapons := {}
	for w_id: String in CATGIRL_WEAPON_ORDER:
		var wf := SpriteMetadataLoader.load_weapon_sprite_frames(meta, w_id)
		if wf == null:
			return false
		weapons[w_id] = wf
	_catgirl_weapon_frames = weapons
	_appearance_meta = meta_path
	if _catgirl_enabled:
		var animation := _catgirl_body.animation
		var frame := _catgirl_body.frame
		var progress := _catgirl_body.frame_progress
		_catgirl_body.sprite_frames = loaded["sprite_frames"]
		_catgirl_body.offset = loaded["pivot_offset"]
		_catgirl_weapon.offset = loaded["pivot_offset"]
		_catgirl_body.play(animation)
		_catgirl_body.set_frame_and_progress(frame, progress)
		_catgirl_weapon_id = ""
		_sync_catgirl_weapon_frames()
		return true
	_catgirl_root = Node2D.new()
	_catgirl_root.name = "CatgirlSpriteRoot"
	_catgirl_root.position = Vector2(0.0, body_box.end.y)
	_visual.add_child(_catgirl_root)
	_catgirl_body = AnimatedSprite2D.new()
	_catgirl_body.name = "CatgirlBody"
	_catgirl_body.sprite_frames = loaded["sprite_frames"]
	_catgirl_body.centered = false
	_catgirl_body.offset = loaded["pivot_offset"]
	_catgirl_body.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_catgirl_root.add_child(_catgirl_body)
	_catgirl_weapon = AnimatedSprite2D.new()
	_catgirl_weapon.name = "CatgirlWeapon"
	_catgirl_weapon.centered = false
	_catgirl_weapon.offset = loaded["pivot_offset"]
	_catgirl_weapon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_catgirl_root.add_child(_catgirl_weapon)
	for placeholder_name: String in ["Body", "Face"]:
		var node := _visual.get_node_or_null(placeholder_name) as CanvasItem
		if node != null:
			node.visible = false
	_slash_visual.visible = false
	_catgirl_enabled = true
	restrict_ranged_while_moving_or_airborne = true
	_sync_catgirl_weapon_frames()
	_update_catgirl_animation(0.0, false)
	return true


func get_slash_phase() -> int:
	return weapon_actions.melee().phase()


func get_slash_phase_frame() -> int:
	return weapon_actions.melee().phase_frame()


func is_slashing() -> bool:
	return not weapon_actions.melee().is_idle()


## 有效帧内为真；有效帧外没有攻击框。
func has_attack_box() -> bool:
	return weapon_actions.melee().has_attack_box()


## 渲染与判定共用的整像素视觉锚点。物理位置保持原样，不在这里量化。
func get_visual_anchor() -> Vector2:
	return global_position.round()


## 远程弹道与瞄准线发射原点：96×96 猫娘模式对齐弓手/法杖前端，1× 占位模式保持中心锚点。
func _is_ranged_attack_blocked(move_axis: float) -> bool:
	if not restrict_ranged_while_moving_or_airborne:
		return false
	if not is_grounded():
		return true
	return absf(move_axis) > 0.1 or absf(velocity.x) > 12.0


func get_ranged_origin() -> Vector2:
	var base := get_visual_anchor()
	if _catgirl_enabled:
		return base + Vector2(float(facing) * 14.0, -14.0)
	return base


## 未偏移、朝右的玩家身体基准框（16×28）。
func get_body_base_box() -> Rect2:
	return body_box


## 实际受击框（世界整数像素）：16×28 基准框每边收缩 hurtbox_inset_pixels。
func get_hurt_box() -> Rect2:
	return _resolve_hit_box(body_box, facing, -hurtbox_inset_pixels)


## 未偏移、朝右的攻击基准框（32×24），供对照与测试保留。
func get_attack_base_box() -> Rect2:
	return weapon_actions.melee().base_attack_box()


## 实际攻击框（世界整数像素）：32×24 基准框每边扩张 attackbox_outset_pixels。
## 只在有效帧存在，其余时刻返回空矩形。
func get_attack_box() -> Rect2:
	if not weapon_actions.melee().has_attack_box():
		return Rect2()
	return _resolve_hit_box(weapon_actions.melee().base_attack_box(), weapon_actions.melee().facing(), attackbox_outset_pixels)


func _resolve_hit_box(base_box: Rect2, direction: int, per_side_offset: int) -> Rect2:
	return HitboxResolver.resolve(
		base_box,
		get_visual_anchor(),
		direction,
		HitboxOffsets.uniform(per_side_offset)
	)


## 本次攻击伤害：印记缓存值，可再叠加「背水增伤」与下场攻击补给物加成。
func get_attack_damage() -> int:
	var damage := _build_attack_damage()
	return maxi(1, roundi(float(damage) * 0.5)) if get_weapon_id() == WeaponActionsScript.DUAL_BLADES else damage


func _build_attack_damage() -> int:
	var bonus := _supplement_attack_bonus
	if _is_desperate_power_active():
		bonus += DESPERATE_POWER_DAMAGE_BONUS
	if is_zero_approx(bonus):
		return _effective_attack_damage
	return _compute_attack_damage(_multiplier("player.attack_damage") + bonus)


## 由基础攻击力与总倍率算出单个有效伤害值；为 0 或负数时保底 1 点。
func _compute_attack_damage(multiplier: float) -> int:
	var clamped := clampf(multiplier, RunBuild.MIN_MULTIPLIER, RunBuild.MAX_MULTIPLIER)
	return maxi(1, roundi(float(parameters.read("player.attack_damage")) * clamped))


## 持有「背水增伤」且当前生命不超过有效最大生命的 30%（向上取整）时为真。
func _is_desperate_power_active() -> bool:
	if not has_benediction(RunState.BENEDICTION_DESPERATE_POWER):
		return false
	if _health <= 0:
		return false
	return _health <= ceili(float(_effective_max_health) * DESPERATE_POWER_HEALTH_RATIO)


func get_health() -> int:
	return _health


func get_barrier() -> int:
	return _barrier


func add_barrier(amount: int) -> void:
	if amount > 0 and _health > 0:
		_set_barrier(_barrier + amount)


func clear_barrier() -> void:
	_set_barrier(0)


func _set_barrier(amount: int) -> void:
	if amount != _barrier:
		_barrier = amount
		barrier_changed.emit(_barrier)


func heal(amount: int) -> void:
	if amount > 0 and _health > 0:
		set_health(_health + amount)


## 契约自损直接消耗生命，沿用锁血与战败判定。
func spend_health(amount: int) -> void:
	if amount > 0 and _health > 0:
		_lose_health(amount)


## 注入本场战斗剩余的锁血保护次数；负数按 0 处理，值变化时通知观察者。
func set_last_stand_charges(value: int) -> void:
	var clamped := maxi(value, 0)
	if clamped == _last_stand_charges:
		return
	_last_stand_charges = clamped
	last_stand_charges_changed.emit(_last_stand_charges)


func get_last_stand_charges() -> int:
	return _last_stand_charges


## 注入本局持有的赐福；顺序保留并获得顺序，重复 ID 只保留一份。
func apply_run_benedictions(benediction_ids: Array) -> void:
	_benedictions.clear()
	for entry: Variant in benediction_ids:
		var benediction_id := str(entry)
		if benediction_id.is_empty() or _benedictions.has(benediction_id):
			continue
		_benedictions.append(benediction_id)


func has_benediction(benediction_id: String) -> bool:
	return _benedictions.has(benediction_id)


## 注入「开场护盾」的减伤乘数；数值来自 ShopItems 的 opening_guard 效果，避免硬编码。
func set_opening_guard_damage_multiplier(value: float) -> void:
	_opening_guard_damage_multiplier = clampf(value, 0.0, 1.0)


func get_opening_guard_damage_multiplier() -> float:
	return _opening_guard_damage_multiplier


## 注入商店购买的临时补给物；同一场战斗内同类效果按加法叠加。
##
## 只认识三种战斗期效果：下场攻击伤害、下场暴击概率、本层减伤。即时回血由
## RunState 在购买时结算，不会进入本列表。
func apply_battle_supplements(supplements: Array) -> void:
	_supplement_attack_bonus = 0.0
	_supplement_crit_bonus = 0.0
	_supplement_damage_reduction = 0.0
	for entry: Variant in supplements:
		if not entry is Dictionary:
			continue
		var effect := str((entry as Dictionary).get("effect", ""))
		var amount := float((entry as Dictionary).get("amount", 0.0))
		if amount <= 0.0:
			continue
		match effect:
			"next_attack_damage":
				_supplement_attack_bonus += amount
			"next_crit_chance":
				_supplement_crit_bonus += amount
			"floor_damage_reduction":
				_supplement_damage_reduction += amount
	_supplement_damage_reduction = clampf(
		_supplement_damage_reduction, 0.0, MAX_SUPPLEMENT_DAMAGE_REDUCTION
	)
	_refresh_effective_values()


## 当前战斗期补给物加成，供测试与调试读取。
func get_battle_supplement_bonuses() -> Dictionary:
	return {
		"attack_damage": _supplement_attack_bonus,
		"crit_chance": _supplement_crit_bonus,
		"damage_reduction": _supplement_damage_reduction,
	}


func get_benedictions() -> Array[String]:
	var copy: Array[String] = []
	copy.assign(_benedictions)
	return copy


## 有效最大生命：基础值经 `player.max_health` 印记倍率缩放后的结果。
func get_max_health() -> int:
	return _effective_max_health


func get_invulnerable_ticks() -> int:
	return _invulnerable_ticks


func is_invulnerable() -> bool:
	return _invulnerable_ticks > 0


func get_hitstun_ticks() -> int:
	return _hitstun_ticks


func is_in_hitstun() -> bool:
	return _hitstun_ticks > 0


## 受伤唯一入口：扣血、无敌、闪烁、远离来源的击退与硬直都只在这里设置。
##
## 无敌期间（含生命已归零）直接拒绝，且不刷新任何计时器或状态。
## 致命伤害且本场尚有锁血次数时：消耗 1 次、生命保底 1、授予保护无敌帧与受击反馈，
## 只发 health_changed 与 last_stand_triggered，绝不发 health_depleted。
## 返回本次是否真的造成了伤害。
func take_damage(amount: int, source_position: Vector2) -> bool:
	if amount <= 0 or _health <= 0 or is_invulnerable():
		return false

	var effective_amount := amount
	if _supplement_damage_reduction > 0.0:
		effective_amount = maxi(
			1, roundi(float(amount) * (1.0 - _supplement_damage_reduction))
		)
	if _first_damage_guard and has_benediction(RunState.BENEDICTION_OPENING_SURGE):
		effective_amount = maxi(
			1, roundi(float(effective_amount) * _opening_guard_damage_multiplier)
		)
		_first_damage_guard = false

	if _health * 2 <= get_max_health():
		effective_amount = maxi(1, roundi(effective_amount * _multiplier("player.low_guard")))
	effective_amount += int(weapon_actions.penalty("bloodfire", "extra_damage", 0.0))
	var absorbed := mini(_barrier, effective_amount)
	_set_barrier(_barrier - absorbed)
	_invulnerable_ticks = _effective_invulnerability_ticks
	_apply_hit_feedback(source_position)
	if absorbed < effective_amount:
		_lose_health(effective_amount - absorbed)
	return true


func _lose_health(amount: int) -> void:
	var last_stand := _last_stand_charges > 0 and _health - amount <= 0
	if last_stand:
		_last_stand_charges -= 1
		_health = 1
		_invulnerable_ticks = maxi(_effective_invulnerability_ticks, last_stand_invulnerability_ticks)
	else:
		_health = maxi(_health - amount, 0)
	health_changed.emit(_health, get_max_health())
	if last_stand:
		last_stand_charges_changed.emit(_last_stand_charges)
		last_stand_triggered.emit()
	elif _health == 0:
		_cancel_attack_on_death()
		health_depleted.emit()


## 受击硬直与远离来源的击退；锁血拦截与正常扣血共用同一条反馈路径。
func _apply_hit_feedback(source_position: Vector2) -> void:
	_hitstun_ticks = roundi(hitstun_ticks * _multiplier("player.hitstun_ticks"))
	_knockback_velocity_x = _knockback_direction(source_position) * knockback_speed * _multiplier("player.knockback_speed")


## 朝远离伤害来源的方向击退；同 x 时退向角色背后，避免零向量。
func _knockback_direction(source_position: Vector2) -> float:
	var direction := signf(get_visual_anchor().x - source_position.x)
	if is_zero_approx(direction):
		direction = -float(facing)
	return direction


## 登记本次挥砍已结算的目标；同一目标重复登记返回 false。
func register_attack_target(target: Variant) -> bool:
	return weapon_actions.melee().register_resolved_target(target)


func forget_attack_target(target: Variant) -> void:
	weapon_actions.melee().forget_resolved_target(target)


func is_attack_target_resolved(target: Variant) -> bool:
	return weapon_actions.melee().is_target_resolved(target)


func _unhandled_input(event: InputEvent) -> void:
	if _input_source is DeviceInputSource:
		(_input_source as DeviceInputSource).capture_unhandled(event)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		cancel_attack_input()


func _physics_process(delta: float) -> void:
	var tick := _tick
	var actions := _input_source.poll(tick)
	_tick += 1
	_tick_status_timers()

	# 预存只认「新按下」：采样到按下沿就记下这个 tick，按住不重复记。
	# 硬直期间照常采样与预存，因此受击不会吞掉玩家刚按下的输入。
	_input_buffer.advance(tick)
	if actions.jump_pressed:
		_input_buffer.record(InputBuffer.JUMP, tick)
	if actions.attack_canceled:
		weapon_actions.cancel_input()
		_input_buffer.clear(InputBuffer.ATTACK)
		_ranged_input = ActionState.new()
	if _health > 0:
		if get_weapon_id() in [WeaponActionsScript.BOW, WeaponActionsScript.STAFF]:
			if _is_ranged_attack_blocked(actions.move_axis):
				if weapon_actions.bow_phase != WeaponActionsScript.BowPhase.IDLE \
						or weapon_actions.is_staff_started() \
						or _ranged_input.attack_held \
						or _ranged_input.attack_pressed:
					_ranged_input = ActionState.new()
					_ranged_input.attack_canceled = true
					_catgirl_ranged_attack_ticks = 0
			else:
				var w_id := get_weapon_id()
				var resume_held := restrict_ranged_while_moving_or_airborne \
						and actions.attack_held \
						and not actions.attack_released \
						and (
							(w_id == WeaponActionsScript.STAFF and not weapon_actions.is_staff_started()) \
							or (w_id == WeaponActionsScript.BOW and weapon_actions.bow_phase == WeaponActionsScript.BowPhase.IDLE)
						)
				_ranged_input.attack_pressed = _ranged_input.attack_pressed or actions.attack_pressed or resume_held
				_ranged_input.attack_released = _ranged_input.attack_released or actions.attack_released
				_ranged_input.attack_held = actions.attack_held
		elif actions.attack_pressed:
			_input_buffer.record(InputBuffer.ATTACK, tick)

	if _combat_simulation != null and _combat_simulation.is_combat_tick_frozen():
		return

	_status_tick += 1
	for source in _received_slows.keys():
		if _received_slows[source].expires <= _status_tick:
			_received_slows.erase(source)
	if weapon_actions.staff_holding(_ranged_input.attack_held) \
			and not weapon_actions.mechanic("-sweeping_ray").is_empty():
		_input_buffer.clear(InputBuffer.JUMP)

	_update_invulnerability_visual()
	var was_grounded_before := _was_on_floor
	var can_start_attack := _hitstun_ticks <= 0
	_catgirl_prev_move_axis = actions.move_axis
	weapon_actions.advance_melee(_input_buffer, tick, facing, can_start_attack)
	if not can_start_attack:
		_update_hitstun(delta)
	else:
		_update_facing(actions.move_axis)
		_update_horizontal(actions.move_axis, delta)
		_update_vertical(actions, delta, tick)
	move_and_slide()
	_floor_contact_valid = true
	_update_grounded_state(tick)
	var landed_this_tick := is_on_floor() and not was_grounded_before
	if _health > 0 and get_weapon_id() in [WeaponActionsScript.BOW, WeaponActionsScript.STAFF] \
			and _is_ranged_attack_blocked(actions.move_axis):
		if weapon_actions.bow_phase != WeaponActionsScript.BowPhase.IDLE \
				or weapon_actions.is_staff_started() \
				or _ranged_input.attack_held \
				or _ranged_input.attack_pressed:
			_ranged_input = ActionState.new()
			_ranged_input.attack_canceled = true
			_catgirl_ranged_attack_ticks = 0
	weapon_actions.finish_movement(_jump_started_this_tick, facing, can_start_attack)
	_update_catgirl_animation(actions.move_axis, landed_this_tick)
	_jump_started_this_tick = false
	_update_visual_anchor()
	_update_slash_visual()

	if _hitstun_ticks > 0:
		_hitstun_ticks -= 1
	if _jumping:
		_jump_elapsed_ticks += 1


## 无敌按真实物理 tick 计时，闪烁画面随战斗模拟暂停。
func _tick_status_timers() -> void:
	if _invulnerable_ticks > 0:
		_invulnerable_ticks -= 1


func apply_slow(source: StringName, ratio: float, duration_ticks: int) -> void:
	var scale := weapon_actions.penalty("petrification", "received_slow_duration_scale", 1.0)
	var duration := roundi(duration_ticks * scale)
	if duration > 0:
		_received_slows[source] = {"ratio": clampf(ratio, 0.0, 1.0), "expires": _status_tick + duration}


func get_slow_ratio() -> float:
	var strongest := 0.0
	for slow: Dictionary in _received_slows.values():
		strongest = maxf(strongest, slow.ratio)
	return strongest * _multiplier("player.slow_strength")


## 无敌期间按固定间隔闪烁；无敌结束后一定恢复可见。
func _update_invulnerability_visual() -> void:
	if _invulnerable_ticks <= 0:
		_visual.visible = true
		return
	var interval := maxi(invulnerability_blink_interval_ticks, 1)
	var phase := int(floorf(float(_invulnerable_ticks) / float(interval)))
	_visual.visible = phase % 2 == 0


## 硬直期间的位移只由击退决定：普通移动输入与挥砍限速都不参与，重力照常作用。
func _update_hitstun(delta: float) -> void:
	velocity.x = _knockback_velocity_x
	_apply_gravity(delta)


## 占位色块与命中框共用一个整像素视觉锚点：只吸附渲染，不量化物理位置或镜头。
func _update_visual_anchor() -> void:
	_visual.position = get_visual_anchor() - global_position


func _update_slash_visual() -> void:
	if _catgirl_enabled:
		_slash_visual.visible = false
		return
	var active := weapon_actions.melee().has_attack_box()
	_slash_visual.visible = active
	if active:
		# 攻击范围印记会缩放有效攻击框，占位挥砍色块同步跟随，判定与画面一致。
		_slash_visual.position = get_attack_base_box().position
		_slash_visual.size = get_attack_base_box().size


func _sync_catgirl_weapon_frames() -> void:
	if not _catgirl_enabled or _catgirl_weapon == null:
		return
	var w_id := get_weapon_id()
	if w_id == _catgirl_weapon_id:
		return
	var wf: SpriteFrames = _catgirl_weapon_frames.get(w_id)
	if wf == null:
		return
	_catgirl_weapon_id = w_id
	var cur_anim: StringName = _catgirl_body.animation if _catgirl_body != null else &"idle"
	var cur_frame := _catgirl_body.frame if _catgirl_body != null else 0
	var cur_prog := _catgirl_body.frame_progress if _catgirl_body != null else 0.0
	_catgirl_weapon.sprite_frames = wf
	if wf.has_animation(cur_anim):
		_catgirl_weapon.play(cur_anim)
		_catgirl_weapon.frame = cur_frame
		_catgirl_weapon.frame_progress = cur_prog


func _update_catgirl_animation(move_axis: float, landed_this_tick: bool) -> void:
	if not _catgirl_enabled or _catgirl_body == null or _catgirl_weapon == null:
		return
	_sync_catgirl_weapon_frames()
	var w_id := get_weapon_id()
	var ranged_blocked := _is_ranged_attack_blocked(move_axis)
	var bow_released_this_tick := false
	var staff_released_this_tick := false
	var staff_release_start_frame := 1
	if w_id == WeaponActionsScript.BOW:
		var cur_bow := int(weapon_actions.bow_phase)
		var overload_released := _catgirl_prev_bow_phase == WeaponActionsScript.BowPhase.CHARGING and cur_bow != WeaponActionsScript.BowPhase.CHARGING
		var input_released := _ranged_input.attack_released and (cur_bow == WeaponActionsScript.BowPhase.CHARGING or _ranged_input.attack_pressed)
		if not ranged_blocked and (input_released or overload_released):
			_catgirl_ranged_attack_ticks = 17
			bow_released_this_tick = true
		_catgirl_prev_bow_phase = WeaponActionsScript.BowPhase.IDLE if input_released else cur_bow
	elif w_id == WeaponActionsScript.STAFF:
		if not ranged_blocked:
			if _ranged_input.attack_released:
				staff_released_this_tick = true
				# 短按松手立即发射法球：从第1帧（前指法阵）接第2帧（投射）完整播完收招；长按松手从第3帧收势。
				staff_release_start_frame = 3 if weapon_actions.staff_hold_elapsed() >= weapon_actions.staff_hold_ticks else 1
				_catgirl_ranged_attack_ticks = 11 if staff_release_start_frame == 3 else 16
			elif _ranged_input.attack_pressed or weapon_actions.staff_holding(_ranged_input.attack_held):
				_catgirl_ranged_attack_ticks = 14
	if landed_this_tick and not _jump_started_this_tick:
		_catgirl_land_ticks = 10
	elif _catgirl_land_ticks > 0:
		_catgirl_land_ticks -= 1
	if _catgirl_ranged_attack_ticks > 0:
		_catgirl_ranged_attack_ticks -= 1

	var grounded := is_grounded()
	var bow_charging := w_id == WeaponActionsScript.BOW \
			and not ranged_blocked \
			and not _ranged_input.attack_released \
			and (weapon_actions.bow_phase == WeaponActionsScript.BowPhase.CHARGING or (_ranged_input.attack_pressed and _ranged_input.attack_held))
	var staff_active_hold := w_id == WeaponActionsScript.STAFF \
			and not ranged_blocked \
			and _ranged_input.attack_held \
			and not _ranged_input.attack_released \
			and (weapon_actions.is_staff_started() or _ranged_input.attack_pressed)
	var is_ranged_firing := bow_charging or staff_active_hold or _catgirl_ranged_attack_ticks > 0
	var is_moving := absf(velocity.x) > 12.0
	var target_anim := "idle"
	var force_restart := false
	var locked_attack_frame := -1
	if _hitstun_ticks > 0:
		target_anim = "knockback" if (not grounded or absf(_knockback_velocity_x) > 10.0) else "hurt"
	elif is_slashing():
		target_anim = "attack"
		# 挥砍判定与出刀姿势共用战斗 tick，包含双刃第二斩和印记改变后的时长。
		var slash := weapon_actions.melee()
		if slash.is_anticipating():
			locked_attack_frame = 0
		elif slash.is_active():
			locked_attack_frame = 2 if weapon_actions.is_second_slash else 1
		else:
			locked_attack_frame = 3
	elif not grounded:
		target_anim = "jump"
		if _jumps_used > _catgirl_prev_jumps_used and _jumps_used > 1:
			force_restart = true
	elif is_moving:
		target_anim = "stop" if absf(move_axis) < 0.1 and absf(velocity.x) > 20.0 else "run"
	elif is_ranged_firing:
		target_anim = "attack"
		if bow_charging:
			# 弓长按蓄力：前 42%（约 24 tick / 0.40s）保持拉弓起手帧（第0帧），之后切入满弓瞄准帧（第1帧）。
			locked_attack_frame = 0 if weapon_actions.bow_progress() < 0.42 else 1
		elif staff_active_hold:
			# 法杖长按：蓄能期定格第0帧竖杖，持续施法期在前指法阵帧(1)与发射帧(2)间脉冲，不回待机。
			if not weapon_actions.staff_holding(true):
				locked_attack_frame = 0
			else:
				var repeat_len := maxi(1, weapon_actions.staff_repeat_ticks)
				var phase_tick := posmod(weapon_actions.staff_hold_elapsed() - weapon_actions.staff_hold_ticks, repeat_len)
				locked_attack_frame = 2 if phase_tick < 5 else 1
		elif bow_released_this_tick or staff_released_this_tick:
			force_restart = true
	elif _catgirl_land_ticks > 0 and absf(move_axis) < 0.1:
		target_anim = "land"
	else:
		target_anim = "idle"

	_catgirl_prev_jumps_used = _jumps_used
	if locked_attack_frame >= 0:
		_catgirl_anim = target_anim
		_catgirl_frame_locked = true
		_catgirl_body.animation = target_anim
		_catgirl_body.pause()
		_catgirl_body.frame = locked_attack_frame
		_catgirl_weapon.animation = target_anim
		_catgirl_weapon.pause()
		_catgirl_weapon.frame = locked_attack_frame
	elif target_anim != _catgirl_anim or force_restart or _catgirl_frame_locked:
		_catgirl_anim = target_anim
		_catgirl_frame_locked = false
		var start_frame := 0
		if bow_released_this_tick:
			start_frame = 2
		elif staff_released_this_tick:
			start_frame = staff_release_start_frame
		if _catgirl_body.sprite_frames != null and _catgirl_body.sprite_frames.has_animation(target_anim):
			_catgirl_body.play(target_anim)
			_catgirl_body.frame = start_frame
		if _catgirl_weapon.sprite_frames != null and _catgirl_weapon.sprite_frames.has_animation(target_anim):
			_catgirl_weapon.play(target_anim)
			_catgirl_weapon.frame = start_frame
	else:
		_catgirl_weapon.frame = _catgirl_body.frame
		_catgirl_weapon.frame_progress = _catgirl_body.frame_progress


func _update_facing(axis: float) -> void:
	if axis == 0.0:
		return
	var new_facing := 1 if axis > 0.0 else -1
	# 挥砍中只有前摇前 2 帧能改朝向，其余阶段方向键不生效。
	if not weapon_actions.melee().is_idle() and not weapon_actions.melee().turn(new_facing):
		return
	facing = new_facing
	_visual.scale.x = facing


func _update_horizontal(axis: float, delta: float) -> void:
	var speed_cap := _effective_max_speed if weapon_actions.melee().is_idle() else _effective_attack_move_speed
	var mechanic_scale := weapon_actions.move_scale(_ranged_input.attack_held, _ranged_input.attack_pressed)
	mechanic_scale *= 1.0 - get_slow_ratio()
	speed_cap *= mechanic_scale
	var grounded := is_grounded()
	var accel := acceleration if grounded else air_acceleration
	var decel := deceleration if grounded else air_deceleration
	# 挥砍期间把已有速度也直接压到上限：进攻首帧不能保留地面最高速度。
	if not weapon_actions.melee().is_idle() or mechanic_scale < 1.0:
		velocity.x = clampf(velocity.x, -speed_cap, speed_cap)
	if axis != 0.0:
		velocity.x = move_toward(velocity.x, axis * speed_cap, accel * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, decel * delta)


func _update_vertical(actions: ActionState, delta: float, tick: int) -> void:
	if not _try_jump(tick):
		_apply_gravity(delta)
	_apply_jump_cut(actions)


## 单一起跳路径：预存里有未消费的按下，且当前着地或土狼可用时起跳。
## 消费失败（窗口外或已消费）不会起跳，按下继续留在预存里等落地重试。
func _try_jump(tick: int) -> bool:
	if _hitstun_ticks > 0:
		return false
	if not can_jump_on(tick):
		return false
	if not _input_buffer.consume(InputBuffer.JUMP, tick):
		return false
	_start_jump(tick)
	return true


## 本帧「是否允许起跳」的唯一判断：着地、仍处在离地宽限窗口内，或地面/宽限起跳后
## 仍有剩余的空中跳跃次数（`max_jumps > 1` 时的二段跳）。
##
## 与「本帧是否有按下」解耦：按下是否存在由输入预存回答，本判断只负责
## 当前位置/跳跃次数是否允许起跳。
func can_jump_on(tick: int) -> bool:
	if _jumps_used >= max_jumps:
		return false
	if is_grounded() or _coyote.can_jump(tick):
		return true
	return _jumps_used > 0


func _start_jump(tick: int) -> void:
	# 借土狼宽限起跳才消费这次机会；正常着地起跳时窗口不存在，不会消费。
	if _coyote.can_jump(tick):
		_coyote.consume()
	_jumps_used += 1
	_jumping = true
	_can_cut_jump = not fixed_jump_height
	_jump_elapsed_ticks = 0
	_jump_started_this_tick = true
	# 起跳 tick 记为 0，本 tick 不叠加重力，初速保持为配置值。
	var height_scale := 1.0
	if weapon_actions.staff_holding(_ranged_input.attack_held):
		height_scale = weapon_actions.penalty("super_beam", "held_jump_height_scale", 1.0)
	velocity.y = -_effective_jump_speed * sqrt(height_scale)


func _apply_gravity(delta: float) -> void:
	var gravity := rise_gravity if velocity.y < 0.0 else _effective_fall_gravity
	velocity.y += gravity * delta
	if velocity.y > max_fall_speed:
		velocity.y = max_fall_speed


func _apply_jump_cut(actions: ActionState) -> void:
	if not _can_cut_jump:
		return
	if actions.jump_held:
		return
	if _jump_elapsed_ticks > jump_cut_window_ticks:
		return
	if velocity.y >= 0.0:
		return
	velocity.y *= jump_cut_factor
	_can_cut_jump = false


func _update_grounded_state(tick: int) -> void:
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor:
		# 先复位土狼与跳跃次数，再处理落地当帧的预存起跳。
		_coyote.notify_grounded()
		_jumps_used = 0
		_jumping = false
		_jump_elapsed_ticks = 0
		_can_cut_jump = false
		# 本 tick 采样时角色还在空中，起跳判断看不到真实着地；
		# move_and_slide 之后确认落地，再试一次未消费的按下。
		_try_jump(tick)
	elif _was_on_floor and not on_floor:
		# 着地 → 离地：只有真正走出边缘才开启宽限。
		# 起跳离地（含落地当帧起跳）不打开宽限，避免变成二段跳。
		if not _jumping and not _jump_started_this_tick:
			_coyote.notify_left_ground(tick)
	_was_on_floor = on_floor


func bind_parameters(source: FeelParameters) -> void:
	parameters = parameters.bind_to(source)
	_slash.parameters = source
	_input_buffer.parameters = source
	_refresh_effective_values()
	_sync_run_coyote()
	source.changed.connect(_on_parameters_changed)
	_parameters_bound = true


## 独立场景的导出 setter 仍写自己的表；绑定房间共享表后忽略直接写入，
## 运行中的调参只能经面板的 edit/restore 原子提交。
func _edit_parameter(key: String, value: Variant) -> void:
	if not _parameters_bound:
		parameters.edit(key, value)


func _on_parameters_changed(previous: Dictionary) -> void:
	_invulnerable_ticks = parameters.retime_remaining("player.invulnerability_ticks", _invulnerable_ticks, previous)
	_hitstun_ticks = parameters.retime_remaining("player.hitstun_ticks", _hitstun_ticks, previous)
	if previous["player.invulnerability_ticks"] != invulnerability_ticks \
			or previous["player.invulnerability_blink_interval_ticks"] != invulnerability_blink_interval_ticks:
		if _combat_simulation == null or not _combat_simulation.is_hit_stop_active():
			_update_invulnerability_visual()
	# 热改基值后按仍生效的局内印记重算缓存，物理推进立即使用新值。
	if previous.get("player.body_box") != body_box:
		sync_collision_shape_to_body_box()
	var old_max := _effective_max_health
	_refresh_effective_values()
	_sync_run_coyote()
	if old_max != _effective_max_health:
		if _health > 0:
			_health = clampi(_health + _effective_max_health - old_max, 1, _effective_max_health)
		health_changed.emit(_health, _effective_max_health)


## 用当前基值与局内印记刷新缓存有效值。任何效果键缺失时都等于基值。
func _refresh_effective_values() -> void:
	_effective_max_speed = RunBuild.apply_to(
		float(parameters.read("player.max_speed")), "player.max_speed", _run_marks
	)
	_effective_jump_speed = RunBuild.apply_to(
		float(parameters.read("player.jump_speed")), "player.jump_speed", _run_marks
	)
	_effective_fall_gravity = RunBuild.apply_to(
		float(parameters.read("player.fall_gravity")), "player.fall_gravity", _run_marks
	)
	_effective_coyote_window_ticks = maxi(roundi(RunBuild.apply_to(
		float(parameters.read("player.coyote_window_ticks")),
		"player.coyote_window_ticks",
		_run_marks
	)), 1)
	_effective_attack_move_speed = RunBuild.apply_to(
		float(parameters.read("player.attack_move_speed")), "player.attack_move_speed", _run_marks
	)
	_effective_attack_anticipation_ticks = _scaled_ticks("player.attack_anticipation_ticks")
	_effective_attack_recovery_ticks = _scaled_ticks("player.attack_recovery_ticks")
	_effective_attack_damage = _compute_attack_damage(_multiplier("player.attack_damage"))
	_effective_attack_box = _scale_attack_box(
		parameters.rect("player.attack_box"), _multiplier("player.attack_box")
	)
	_effective_crit_chance = clampf(
		_multiplier("player.crit_chance") - 1.0 + _supplement_crit_bonus, 0.0, 1.0
	)
	_effective_invulnerability_ticks = _scaled_ticks("player.invulnerability_ticks")
	_effective_max_health = maxi(1, roundi(
		float(parameters.read("player.max_health")) * _multiplier("player.max_health")
	))
	_apply_effective_values_to_slash()


func _multiplier(effect: String) -> float:
	return float(_run_multipliers.get(effect, 1.0))


## 离散帧数按倍率缩放，每个阶段至少保留 1 个物理 tick。
func _scaled_ticks(effect: String) -> int:
	return maxi(1, roundi(float(parameters.read(effect)) * _multiplier(effect)))


## 攻击框按倍率等比缩放偏移与尺寸，镜像仍由 HitboxResolver 统一处理。
func _scale_attack_box(base_box: Rect2, multiplier: float) -> Rect2:
	return Rect2(base_box.position * multiplier, base_box.size * multiplier)


func _apply_effective_values_to_slash() -> void:
	if _slash == null:
		return
	_slash.apply_effective_values(
		_effective_attack_anticipation_ticks,
		int(parameters.read("player.attack_active_ticks")),
		_effective_attack_recovery_ticks,
		_effective_attack_damage,
		_effective_attack_box
	)


## 土狼窗口的读入点：没有局内倍率时沿用基值表的实时读取（保留热改）；
## 局内倍率改变窗口时让计时器脱离参数表，按缓存有效值重建，不能留旧窗口。
func _sync_run_coyote() -> void:
	if _coyote == null:
		return
	var multiplier := float(_run_multipliers.get("player.coyote_window_ticks", 1.0))
	if is_equal_approx(multiplier, 1.0):
		_coyote.parameters = parameters
		return
	_coyote.parameters = null
	if _coyote.window_ticks() != _effective_coyote_window_ticks:
		_coyote = CoyoteTimer.new(_effective_coyote_window_ticks)


func is_grounded() -> bool:
	return _floor_contact_valid and is_on_floor()


func get_window_readings() -> Dictionary:
	var tick := maxi(0, _tick - 1)
	return {
		"coyote": _coyote.remaining(tick),
		"jump": _input_buffer.remaining(InputBuffer.JUMP, tick),
		"attack": _input_buffer.remaining(InputBuffer.ATTACK, tick),
	}


func apply_character_skin(character: String, skin: String) -> void:
	if not _catgirl_enabled:
		return
	var appearance := ArtCatalog.appearance(character, skin)
	if appearance.is_empty() or not enable_catgirl_sprite(appearance.meta_path):
		return
	# 过渡期保留阶段 6 旧档的色调。正式服饰使用图集原色。
	CharacterSkinCatalog.apply_skin(_catgirl_body, character, skin if skin != appearance.outfit_id else "default")


func get_body_frame() -> Texture2D:
	if not _catgirl_enabled:
		return null
	return _catgirl_body.sprite_frames.get_frame_texture(_catgirl_body.animation, _catgirl_body.frame)
