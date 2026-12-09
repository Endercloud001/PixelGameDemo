class_name LongswordSlash
extends RefCounted

## 长剑挥砍的纯逻辑状态机：前摇 → 有效帧 → 后摇，按物理 tick 推进。
##
## 不依赖 Node、场景树与输入 API：每 tick 由调用方推进一次，阶段与阶段帧对外可读。
## 一次挥砍共 17 tick（默认 4 + 5 + 8），开始挥砍的 tick 就是前摇第 1 帧。
## 前摇前 2 帧是转向窗口，第 3 帧起朝向锁到挥砍结束。
## 攻击框以玩家原点为基准、朝右为 Rect2(8,-12,32,24)；朝左时以锚点镜像。
## 「已结算目标集合」在一次挥砍内保持不变，新的一剑开始（start）时清空。

enum Phase { IDLE, ANTICIPATION, ACTIVE, RECOVERY }

const DEFAULT_ANTICIPATION_TICKS := 4
const DEFAULT_ACTIVE_TICKS := 5
const DEFAULT_RECOVERY_TICKS := 8
const DEFAULT_DAMAGE := 10
const DEFAULT_ATTACK_BOX := Rect2(8.0, -12.0, 32.0, 24.0)
const TURN_WINDOW_TICKS := 2

var parameters: FeelParameters
## 局内印记算出的有效值覆写；> 0 时优先于 FeelParameters 的基值。
var override_anticipation_ticks := -1
var override_active_ticks := -1
var override_recovery_ticks := -1
var override_damage := -1
var override_attack_box := Rect2()
var has_override_attack_box := false
var windup_scale := 1.0
var recovery_scale := 1.0
var turn_window_ticks: int = TURN_WINDOW_TICKS:
	get:
		return parameters.read("player.attack_turn_ticks") if parameters else turn_window_ticks
var anticipation_ticks: int:
	get:
		if override_anticipation_ticks > 0:
			return override_anticipation_ticks
		return parameters.read("player.attack_anticipation_ticks") if parameters else anticipation_ticks
var active_ticks: int:
	get:
		if override_active_ticks > 0:
			return override_active_ticks
		return parameters.read("player.attack_active_ticks") if parameters else active_ticks
var recovery_ticks: int:
	get:
		if override_recovery_ticks > 0:
			return override_recovery_ticks
		return parameters.read("player.attack_recovery_ticks") if parameters else recovery_ticks
var damage: int:
	get:
		if override_damage >= 0:
			return override_damage
		return parameters.read("player.attack_damage") if parameters else damage
var attack_box: Rect2:
	get:
		if has_override_attack_box:
			return override_attack_box
		return parameters.rect("player.attack_box") if parameters else attack_box

var _phase: int = Phase.IDLE
var _phase_frame: int = 0
var _facing: int = 1
var _resolved_targets: Array = []


func _init(
	anticipation: int = DEFAULT_ANTICIPATION_TICKS,
	active: int = DEFAULT_ACTIVE_TICKS,
	recovery: int = DEFAULT_RECOVERY_TICKS,
	damage_value: int = DEFAULT_DAMAGE,
	base_box: Rect2 = DEFAULT_ATTACK_BOX
) -> void:
	anticipation_ticks = maxi(anticipation, 1)
	active_ticks = maxi(active, 1)
	recovery_ticks = maxi(recovery, 1)
	damage = damage_value
	attack_box = base_box


func total_ticks() -> int:
	return _phase_length(Phase.ANTICIPATION) + active_ticks + _phase_length(Phase.RECOVERY)


## 写入本局印记算出的有效帧数、伤害与攻击框；每阶段至少保留 1 tick。
func apply_effective_values(
	anticipation: int, active: int, recovery: int, damage_value: int, base_box: Rect2
) -> void:
	override_anticipation_ticks = maxi(anticipation, 1)
	override_active_ticks = maxi(active, 1)
	override_recovery_ticks = maxi(recovery, 1)
	override_damage = maxi(damage_value, 1)
	override_attack_box = base_box
	has_override_attack_box = true


## 清空局内覆写，回到 FeelParameters/构造参数的基值。
func clear_effective_values() -> void:
	override_anticipation_ticks = -1
	override_active_ticks = -1
	override_recovery_ticks = -1
	override_damage = -1
	override_attack_box = Rect2()
	has_override_attack_box = false


func phase() -> int:
	return _phase


## 当前阶段内的第几帧，1 起；待机时为 0。
func phase_frame() -> int:
	return _phase_frame


func facing() -> int:
	return _facing


func is_idle() -> bool:
	return _phase == Phase.IDLE


func is_anticipating() -> bool:
	return _phase == Phase.ANTICIPATION


func is_active() -> bool:
	return _phase == Phase.ACTIVE


func is_recovering() -> bool:
	return _phase == Phase.RECOVERY


## 开始一次新的挥砍；只有待机时接受。
## 开始 tick 即前摇第 1 帧，并清空上一剑的已结算目标集合。
func start(new_facing: int) -> bool:
	if not is_idle():
		return false
	if new_facing != 0:
		_facing = 1 if new_facing > 0 else -1
	_phase = Phase.ANTICIPATION
	_phase_frame = 1
	_resolved_targets.clear()
	return true


## 推进一个物理 tick。待机时推进无效；后摇第 8 帧之后回到待机。
func advance() -> void:
	if is_idle():
		return
	_phase_frame += 1
	if _phase_frame <= _phase_length(_phase):
		return
	_phase = _next_phase(_phase)
	_phase_frame = 1 if _phase != Phase.IDLE else 0


## 当前是否处于可改变挥砍朝向的窗口（前摇第 1、2 帧）。
func can_turn() -> bool:
	if _phase != Phase.ANTICIPATION:
		return false
	return _phase_frame <= mini(turn_window_ticks, _phase_length(Phase.ANTICIPATION))


## 在转向窗口内改变朝向；窗口外返回 false 且不改变朝向。
func turn(new_facing: int) -> bool:
	if new_facing == 0 or not can_turn():
		return false
	_facing = 1 if new_facing > 0 else -1
	return true


## 本帧是否存在有效攻击框：只有有效帧有。
func has_attack_box() -> bool:
	return _phase == Phase.ACTIVE


## 未镜像、未偏移的基准攻击框（朝右），供对照与测试。
func base_attack_box() -> Rect2:
	return attack_box


## 以玩家原点为基准的本地攻击框；镜像数学统一交给 HitboxResolver。
## 这里只返回未叠加偏袒扩张的基准框，调用方只在 has_attack_box() 为真时使用。
func local_attack_box() -> Rect2:
	return HitboxResolver.resolve(attack_box, Vector2.ZERO, _facing, HitboxOffsets.none())


func is_target_resolved(target: Variant) -> bool:
	return _resolved_targets.has(target)


## 登记本次挥砍已结算的目标；同一目标重复登记返回 false。
func register_resolved_target(target: Variant) -> bool:
	if _resolved_targets.has(target):
		return false
	_resolved_targets.append(target)
	return true


func forget_resolved_target(target: Variant) -> void:
	_resolved_targets.erase(target)


func resolved_target_count() -> int:
	return _resolved_targets.size()


func clear_resolved_targets() -> void:
	_resolved_targets.clear()


## 回到待机并清空目标集合，供房间重置使用。
func reset() -> void:
	_phase = Phase.IDLE
	_phase_frame = 0
	_facing = 1
	_resolved_targets.clear()


func _phase_length(phase_value: int) -> int:
	match phase_value:
		Phase.ANTICIPATION:
			var scaled := anticipation_ticks * windup_scale
			return maxi(1, floori(scaled) if windup_scale < 1.0 else roundi(scaled))
		Phase.ACTIVE:
			return active_ticks
		Phase.RECOVERY:
			return maxi(1, roundi(recovery_ticks * recovery_scale))
	return 0


func _next_phase(phase_value: int) -> int:
	match phase_value:
		Phase.ANTICIPATION:
			return Phase.ACTIVE
		Phase.ACTIVE:
			return Phase.RECOVERY
	return Phase.IDLE
