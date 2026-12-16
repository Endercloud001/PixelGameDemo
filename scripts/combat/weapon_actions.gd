class_name WeaponActions
extends RefCounted

const LONGSWORD := "longsword"
const DUAL_BLADES := "dual_blades"
const BOW := "bow"
const STAFF := "staff"
const WEAPONS := [LONGSWORD, DUAL_BLADES, BOW, STAFF]

## 弓/法杖基础时序与伤害倍率：单一真相源，平衡模拟器直接复用，避免双份硬编码。
const BOW_CHARGE_TICKS := 58
const BOW_PERFECT_START := 0.72
const BOW_PERFECT_END := 0.88
const BOW_OVERLOAD_TICKS := 30
const BOW_OVERLOAD_DAMAGE_SCALE := 0.56
const BOW_PERFECT_DAMAGE_SCALE := 0.9
const BOW_CHARGE_DAMAGE_SCALE_MIN := 0.2
const BOW_CHARGE_DAMAGE_SCALE_MAX := 0.7
const STAFF_HOLD_TICKS := 12
const STAFF_REPEAT_TICKS := 12
const STAFF_ORB_DAMAGE_SCALE := 0.3

enum BowPhase { IDLE, CHARGING, WAIT_RELEASE }

class RangedAttack:
	var kind: String
	var speed: float
	var damage_scale: float
	var penetration: int
	var charge_progress := 0.0

	func _init(attack_kind: String, shot_speed: float, scale: float, extra_targets := 0) -> void:
		kind = attack_kind
		speed = shot_speed
		damage_scale = scale
		penetration = extra_targets


var bow_charge_ticks := BOW_CHARGE_TICKS
var bow_perfect_start := BOW_PERFECT_START
var bow_perfect_end := BOW_PERFECT_END
var bow_overload_ticks := BOW_OVERLOAD_TICKS
var bow_light_interval_ticks := 5
var staff_hold_ticks := STAFF_HOLD_TICKS
var staff_repeat_ticks := STAFF_REPEAT_TICKS

var bow_phase := BowPhase.IDLE
var bow_charge := 0.0
var entered_perfect := false
var _bow_cued := false
var _bow_light_cooldown := 0
var _staff_started := false
var _staff_elapsed := 0
var _staff_next_shot := 0
var _staff_hold_kind := ""
var _staff_heat := 0
var _staff_lockout := 0
var _staff_interval := 0
var _staff_tap_cooldown := 0
var _staff_charge_hp := 0
var _snowball_ticks := 0
var _distortion_ticks := 0
## 猎印追命：被完美箭标记的出生实例与其剩余窗口。房间用出生序号查询，避免对象池复用串味。
var _hunt_target_id := 0
var _hunt_ticks := 0

var weapon_id := LONGSWORD
var melee_attack_id := 0
var melee_mechanics: Dictionary = {}
var melee_landed := false
var is_second_slash := false
var _mechanics: Dictionary = {}
var _hit_triggers: Dictionary = {}

var _longsword: LongswordSlash
var _blades := LongswordSlash.new(2, 3, 6, 5, Rect2(6, -10, 25, 20))
var _queued_slash := false
var _second_slash_pending := false
var _first_slash_landed := false
var _combo_actual_hp_loss := 0
var _next_combo_haste := 0.0
var _next_attack_id := 0


func _init(longsword: LongswordSlash) -> void:
	_longsword = longsword


func equip(id: String) -> bool:
	if id not in WEAPONS:
		return false
	reset()
	weapon_id = id
	return true


func reset() -> void:
	_longsword.reset()
	_blades.reset()
	melee_attack_id = 0
	melee_mechanics = {}
	melee_landed = false
	is_second_slash = false
	_first_slash_landed = false
	_combo_actual_hp_loss = 0
	_next_combo_haste = 0.0
	_bow_light_cooldown = 0
	reset_staff_resources()
	reset_hunt()
	cancel_input()


func configure_mechanics(marks: Array) -> void:
	var previous := _mechanics
	_mechanics = RunBuild.mechanic_parameters(marks, weapon_id)
	_hit_triggers.clear()
	for key: String in _mechanics:
		var id := key.trim_prefix("-")
		var definition: Dictionary = ContractDraft.MECHANICS[id]
		if definition.has("trigger"):
			_hit_triggers[id] = definition.trigger
	for id in ["super_beam", "petrification", "ice_lance", "time_distortion"]:
		if previous.has(id) != _mechanics.has(id):
			_staff_charge_hp = 0
			_snowball_ticks = 0
			_distortion_ticks = 0
			_cancel_ranged()
	if previous.has("-accelerando") and not _mechanics.has("-accelerando"):
		_staff_heat = 0
		_staff_lockout = 0
	if previous.has("hunter_mark") != _mechanics.has("hunter_mark"):
		reset_hunt()


func reset_staff_resources() -> void:
	_staff_heat = 0
	_staff_lockout = 0
	_staff_tap_cooldown = 0
	_staff_charge_hp = 0
	_snowball_ticks = 0
	_distortion_ticks = 0


func reset_hunt() -> void:
	_hunt_target_id = 0
	_hunt_ticks = 0


## 每个战斗 tick 推进标记窗口；窗口归零后自动解除，换目标不会继承旧标记。
func advance_hunt() -> void:
	if _hunt_ticks <= 0:
		return
	_hunt_ticks -= 1
	if _hunt_ticks == 0:
		_hunt_target_id = 0


## 完美箭命中后把目标登记为「追命」对象；同一时刻只有一个目标带标记。
func mark_hunted(spawn_id: int, ticks: int) -> void:
	_hunt_target_id = spawn_id
	_hunt_ticks = ticks


## 穿透及散射按各自实际命中的出生实例结算，净化后未标记目标恢复全额。
func hunt_damage_scale(spawn_id: int) -> float:
	if _hunt_ticks > 0 and spawn_id == _hunt_target_id:
		return float(mechanic("hunter_mark").get("marked_damage_scale", 1.0))
	return penalty("hunter_mark", "unmarked_damage_scale", 1.0)


func staff_mechanism_bars() -> Dictionary:
	var bars := {}
	var overheat := _staff_overheat_params()
	if not overheat.is_empty():
		bars["overheat"] = {"ratio": float(_staff_heat) / float(overheat.heat_limit_ticks),
			"highlight": _staff_lockout > 0}
	for id in ["super_beam", "petrification", "ice_lance"]:
		var charge := mechanic(id)
		if not charge.is_empty():
			var ratio := float(_staff_charge_hp) / float(charge.charge_hp)
			if id == "ice_lance" and _snowball_ticks > 0:
				ratio = clampf(float(_snowball_ticks) / float(maxi(1, int(charge.window_ticks))), 0.0, 1.0)
			bars["charge"] = {"ratio": ratio, "highlight": ratio >= 1.0 or _snowball_ticks > 0}
	var distortion := mechanic("time_distortion")
	if not distortion.is_empty():
		bars["charge"] = {"ratio": _distortion_progress(), "highlight": _distortion_perfect()}
	return bars


func record_staff_damage(intent: String, actual_hp_loss: int) -> void:
	if intent == "tap":
		var ice := mechanic("ice_lance")
		if not ice.is_empty() and _snowball_ticks == 0:
			_staff_charge_hp = mini(int(ice.charge_hp), _staff_charge_hp + actual_hp_loss)
	elif intent == "hold":
		for id in ["super_beam", "petrification"]:
			var charge := mechanic(id)
			if not charge.is_empty():
				_staff_charge_hp = mini(int(charge.charge_hp), _staff_charge_hp + actual_hp_loss)


func _staff_overheat_params() -> Dictionary:
	var overheat := mechanic("-accelerando")
	if overheat.is_empty():
		return {}
	var positive := mechanic("accelerando")
	return positive if not positive.is_empty() else overheat


func mechanic(id: String) -> Dictionary:
	return _mechanics.get(id, {})


func penalty(id: String, key: String, fallback: float) -> float:
	return float(mechanic("-" + id).get(key, fallback))


## 在扣血前一次性判定。正负栏各自生效，净化不影响命中收益。
func hit_modifiers(player: Player, enemy: Enemy, kind: String, world_scale: float) -> Dictionary:
	var result := {}
	for id: String in _hit_triggers:
		if _matches_hit(_hit_triggers[id], player, enemy, kind, world_scale):
			var params := mechanic(id)
			if params.is_empty():
				continue
			var key: String = ContractDraft.MECHANICS[id].upgrade
			if key == "damage_scale":
				result[key] = result.get(key, 1.0) * params[key]
			else:
				result[key] = result.get(key, 0.0) + params[key]
		else:
			result["damage_scale"] = result.get("damage_scale", 1.0) * penalty(id, "direct_damage_scale", 1.0)
	return result


func _matches_hit(trigger: String, player: Player, enemy: Enemy, kind: String, world_scale: float) -> bool:
	match trigger:
		"opener": return not is_second_slash and enemy.get_health() == enemy.get_max_health()
		"weakened": return enemy.get_health() * 2 <= enemy.get_max_health()
		"fresh": return enemy.get_health() == enemy.get_max_health()
		"injured": return enemy.get_health() < enemy.get_max_health()
		"healthy": return player.get_health() * 2 > player.get_max_health()
		"wounded": return player.get_health() * 2 <= player.get_max_health()
		"shield": return player.get_barrier() > 0
		"first": return not is_second_slash
		"second": return is_second_slash
		"near", "far":
			var distance := player.get_visual_anchor().distance_to(enemy.get_visual_anchor())
			return (distance <= 80.0 * world_scale) == (trigger == "near")
		"tap": return kind == "tap"
		"hold": return kind == "hold"
		"cast": return kind in ["hold", "super_beam"]
	return false


func allows_bow_charge() -> bool:
	return mechanic("-rapid_shot").is_empty()


func move_scale(held: bool, pressed: bool) -> float:
	if weapon_id == STAFF:
		var scale := penalty("cold_current", "move_scale", 1.0)
		if staff_holding(held):
			scale *= penalty("super_beam", "held_move_scale", 1.0)
		return scale
	if weapon_id != BOW:
		return 1.0
	var scale := penalty("bloom_shot", "move_scale", 1.0)
	if held and allows_bow_charge() and (bow_phase == BowPhase.CHARGING or pressed):
		scale *= penalty("heavy_shot", "held_move_scale", 1.0)
	return scale


## 角色移动早于房间武器结算，需要包含本 tick 跨过长按门槛的输入。
func is_staff_started() -> bool:
	return _staff_started


func staff_hold_elapsed() -> int:
	return _staff_elapsed


func staff_holding(held: bool) -> bool:
	return weapon_id == STAFF and held and _staff_started and _staff_elapsed + 1 >= staff_hold_ticks


func cancel_input() -> void:
	_queued_slash = false
	_second_slash_pending = false
	_cancel_ranged()


func melee() -> LongswordSlash:
	return _blades if weapon_id == DUAL_BLADES else _longsword


func next_attack_id() -> int:
	_next_attack_id += 1
	return _next_attack_id


func advance_melee(buffer: InputBuffer, tick: int, facing: int, can_start: bool) -> void:
	if weapon_id == LONGSWORD:
		_advance_longsword(buffer, tick, facing, can_start)
	elif weapon_id == DUAL_BLADES:
		_blades.advance()
		if _blades.is_recovering() and _blades.phase_frame() == 1:
			_finish_slash_hits()
		if _blades.is_idle() and not _second_slash_pending and can_start:
			if buffer.consume(InputBuffer.ATTACK, tick):
				_start_melee(_blades, facing)
				_second_slash_pending = true
		else:
			# 连击期间的另一次按下也不预订下一套连击。
			buffer.clear(InputBuffer.ATTACK)


func finish_movement(jumped: bool, facing: int, can_start: bool) -> void:
	if not _second_slash_pending:
		return
	if jumped:
		_second_slash_pending = false
	elif can_start and _blades.is_idle():
		_second_slash_pending = false
		_start_melee(_blades, facing, true)


func _advance_longsword(buffer: InputBuffer, tick: int, facing: int, can_start: bool) -> void:
	_longsword.advance()
	if not can_start:
		return
	if _longsword.is_idle():
		if _queued_slash or buffer.consume(InputBuffer.ATTACK, tick):
			_queued_slash = false
			_start_melee(_longsword, facing)
	elif _longsword.is_recovering() and buffer.consume(InputBuffer.ATTACK, tick):
		_queued_slash = true


func _start_melee(slash: LongswordSlash, facing: int, second := false) -> void:
	melee_mechanics = _mechanics
	melee_landed = false
	is_second_slash = second
	if not second:
		_combo_actual_hp_loss = 0
	slash.windup_scale = 1.0
	slash.recovery_scale = 1.0
	if weapon_id == LONGSWORD:
		slash.windup_scale = penalty("heavy_slash", "windup_scale", 1.0)
		slash.recovery_scale = penalty("guard_barrier", "recovery_scale", 1.0)
	elif not second:
		_first_slash_landed = false
		slash.windup_scale = 1.0 - _next_combo_haste
		slash.recovery_scale = slash.windup_scale
		_next_combo_haste = 0.0
	slash.start(facing)
	melee_attack_id = next_attack_id()


## 疾影吸血在第二斩命中时解锁，后续目标补足两斩累计伤害对应的回血差额。
func record_melee_hit(actual_hp_loss: int) -> int:
	var previous_loss := _combo_actual_hp_loss
	var second_already_landed := melee_landed
	melee_landed = true
	_combo_actual_hp_loss += actual_hp_loss
	if not is_second_slash or not _first_slash_landed:
		return 0
	var ratio := float(melee_mechanics.get("shadow_leech", {}).get("heal_ratio", 0.0))
	var previous_heal := roundi(previous_loss * ratio) if second_already_landed else 0
	return roundi(_combo_actual_hp_loss * ratio) - previous_heal


func _finish_slash_hits() -> void:
	if not is_second_slash:
		_first_slash_landed = melee_landed
	elif not melee_landed:
		_blades.recovery_scale = float(melee_mechanics.get("-combo_haste", {}).get("miss_recovery_scale", 1.0))
	elif _first_slash_landed:
		_next_combo_haste = float(melee_mechanics.get("combo_haste", {}).get("haste_ratio", 0.0))


func _cancel_ranged() -> void:
	bow_phase = BowPhase.IDLE
	bow_charge = 0
	_bow_cued = false
	entered_perfect = false
	_staff_started = false
	_staff_elapsed = 0
	_staff_next_shot = 0
	_staff_hold_kind = ""
	_distortion_ticks = 0


func advance_ranged(input: ActionState, can_start: bool) -> RangedAttack:
	entered_perfect = false
	if input.attack_canceled:
		_cancel_ranged()
	if weapon_id == BOW:
		return _advance_bow(input, can_start)
	if weapon_id == STAFF:
		return _advance_staff(input, can_start)
	return null


func bow_progress() -> float:
	return clampf(float(bow_charge) / maxi(1, bow_charge_ticks), 0.0, 1.0)


func _advance_bow(input: ActionState, can_start: bool) -> RangedAttack:
	_bow_light_cooldown = maxi(0, _bow_light_cooldown - 1)
	if not allows_bow_charge():
		return _light_arrow() if input.attack_pressed and can_start else null
	if bow_phase == BowPhase.WAIT_RELEASE:
		if input.attack_released:
			_rearm_bow(input, can_start)
		return null
	if bow_phase == BowPhase.IDLE:
		if not input.attack_pressed or not can_start:
			return null
		_start_bow()
	if input.attack_released:
		var shot := _release_bow(false)
		_rearm_bow(input, can_start)
		return shot
	if not input.attack_held:
		return null

	var previous := bow_progress()
	bow_charge += float(mechanic("heavy_shot").get("charge_rate_scale", 1.0))
	if not _bow_cued and bow_perfect_start < bow_perfect_end \
			and previous < bow_perfect_end and bow_progress() >= bow_perfect_start:
		_bow_cued = true
		entered_perfect = true
	if bow_charge >= maxi(1, bow_charge_ticks) + maxi(1, bow_overload_ticks):
		bow_phase = BowPhase.WAIT_RELEASE
		return _release_bow(true)
	return null


func _start_bow() -> void:
	bow_phase = BowPhase.CHARGING
	bow_charge = 0
	_bow_cued = false


func _rearm_bow(input: ActionState, can_start: bool) -> void:
	bow_phase = BowPhase.IDLE
	bow_charge = 0
	# 顿帧期间收到松开再按下，先结束原蓄力，再给新一轮计时。
	if input.attack_pressed and input.attack_held and can_start:
		_start_bow()


func _in_perfect_window() -> bool:
	var progress := bow_progress()
	return progress >= bow_perfect_start and progress < bow_perfect_end


func _release_bow(overloaded: bool) -> RangedAttack:
	if overloaded:
		return RangedAttack.new("overload", 470.0, BOW_OVERLOAD_DAMAGE_SCALE)
	if _in_perfect_window():
		return RangedAttack.new("perfect", 560.0, BOW_PERFECT_DAMAGE_SCALE, 2)
	var progress := bow_progress()
	if progress < 0.12:
		return _light_arrow()
	var shot := RangedAttack.new(
		"charge", lerpf(310.0, 470.0, progress),
		lerpf(BOW_CHARGE_DAMAGE_SCALE_MIN, BOW_CHARGE_DAMAGE_SCALE_MAX, progress)
	)
	shot.charge_progress = progress
	return shot


func _light_arrow() -> RangedAttack:
	if _bow_light_cooldown > 0:
		return null
	var interval := penalty("scatter_shot", "light_interval_scale", 1.0)
	if interval > 1.0:
		_bow_light_cooldown = ceili(bow_light_interval_ticks * interval)
	return RangedAttack.new("tap", 310.0, 0.2 * penalty("repeat_shot", "light_damage_scale", 1.0))


func _advance_staff(input: ActionState, can_start: bool) -> RangedAttack:
	_staff_tap_cooldown = maxi(0, _staff_tap_cooldown - 1)
	_snowball_ticks = maxi(0, _snowball_ticks - 1)
	var heat := mechanic("accelerando")
	var overheat := _staff_overheat_params()
	var locked := _staff_lockout > 0
	if locked:
		_staff_lockout -= 1
		if _staff_lockout == 0:
			_staff_heat = 0
	if not input.attack_held and not overheat.is_empty():
		_staff_heat = maxi(0, _staff_heat - int(overheat.heat_decay_per_tick))
	if not _staff_started and input.attack_pressed and can_start:
		_start_staff()
	if not _staff_started:
		return null
	if input.attack_released:
		var tapped := _staff_elapsed < maxi(1, staff_hold_ticks)
		var clear_bullets := _staff_hold_kind == "time_distortion" and _distortion_perfect()
		_staff_started = false
		_staff_hold_kind = ""
		_distortion_ticks = 0
		if input.attack_pressed and input.attack_held and can_start:
			_start_staff()
		if clear_bullets:
			return RangedAttack.new("clear_bullets", 0.0, 0.0)
		return _staff_tap(locked) if tapped and can_start else null
	if not input.attack_held or not can_start:
		return null

	_staff_elapsed += 1
	if _staff_elapsed < staff_hold_ticks:
		return null
	if _staff_elapsed == staff_hold_ticks:
		for id in ["super_beam", "petrification"]:
			var charge := mechanic(id)
			if not charge.is_empty() and _staff_charge_hp >= int(charge.charge_hp):
				_staff_charge_hp = 0
				_staff_hold_kind = "spent"
				return RangedAttack.new(id, 0.0, float(charge.get("beam_damage_scale", 0.0)))
		_staff_hold_kind = "hold"
		for id in ["time_distortion", "sweeping_ray"]:
			if not mechanic(id).is_empty():
				_staff_hold_kind = id
				break

	match _staff_hold_kind:
		"time_distortion":
			_distortion_ticks += 1
			return RangedAttack.new("time_distortion", 0.0, 0.0)
		"sweeping_ray":
			var ray := mechanic("sweeping_ray")
			var pulse := (_staff_elapsed - staff_hold_ticks) % int(ray.pulse_interval_ticks) == 0
			return RangedAttack.new("sweeping_ray", 0.0, float(ray.pulse_damage_scale) if pulse else 0.0)
		"hold":
			if locked:
				return null
			if not overheat.is_empty():
				_staff_heat += 1
				if _staff_heat >= int(overheat.heat_limit_ticks):
					_staff_lockout = int(overheat.lockout_ticks)
					_staff_interval = staff_repeat_ticks
					return null
			if _staff_elapsed >= _staff_next_shot and _staff_tap_cooldown == 0:
				if not heat.is_empty():
					_staff_interval = maxi(int(heat.min_interval_ticks), _staff_interval - int(heat.speed_step_ticks))
				var interval := ceili(_staff_interval * penalty("electrodynamics", "interval_scale", 1.0))
				_staff_next_shot = _staff_elapsed + interval
				_staff_tap_cooldown = interval
				return RangedAttack.new("hold", 350.0, STAFF_ORB_DAMAGE_SCALE)
	return null


func _staff_tap(locked: bool) -> RangedAttack:
	var interval := penalty("electrodynamics", "interval_scale", 1.0)
	if interval > 1.0 and _staff_tap_cooldown > 0:
		return null
	var ice := mechanic("ice_lance")
	if _snowball_ticks == 0 and not ice.is_empty() and _staff_charge_hp >= int(ice.charge_hp):
		_staff_charge_hp = 0
		_snowball_ticks = int(ice.window_ticks)
	if _snowball_ticks > 0:
		if interval > 1.0:
			_staff_tap_cooldown = ceili(staff_repeat_ticks * interval)
		return RangedAttack.new("snowball", 350.0, STAFF_ORB_DAMAGE_SCALE * float(ice.snowball_damage_scale), 8)
	if locked:
		return null
	if interval > 1.0:
		_staff_tap_cooldown = ceili(staff_repeat_ticks * interval)
	return RangedAttack.new("tap", 350.0, STAFF_ORB_DAMAGE_SCALE)


func _distortion_progress() -> float:
	return clampf(float(_distortion_ticks) / float(mechanic("time_distortion").get("charge_ticks", 1)), 0.0, 1.0)


func _distortion_perfect() -> bool:
	var distortion := mechanic("time_distortion")
	var ratio := _distortion_progress()
	return not distortion.is_empty() and ratio >= float(distortion.perfect_start_ratio) \
		and ratio < float(distortion.perfect_end_ratio)


func _start_staff() -> void:
	_staff_started = true
	_staff_elapsed = 0
	_staff_next_shot = maxi(1, staff_hold_ticks)
	_staff_interval = staff_repeat_ticks
