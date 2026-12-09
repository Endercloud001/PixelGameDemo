class_name WeaponActions
extends RefCounted

const LONGSWORD := "longsword"
const DUAL_BLADES := "dual_blades"
const BOW := "bow"
const STAFF := "staff"
const WEAPONS := [LONGSWORD, DUAL_BLADES, BOW, STAFF]

enum BowPhase { IDLE, CHARGING, WAIT_RELEASE }

class RangedAttack:
	var kind: String
	var speed: float
	var damage_scale: float
	var penetration: int

	func _init(attack_kind: String, shot_speed: float, scale: float, extra_targets := 0) -> void:
		kind = attack_kind
		speed = shot_speed
		damage_scale = scale
		penetration = extra_targets


var bow_charge_ticks := 58
var bow_perfect_start := 0.72
var bow_perfect_end := 0.88
var bow_overload_ticks := 30
var staff_hold_ticks := 12
var staff_repeat_ticks := 12

var bow_phase := BowPhase.IDLE
var bow_charge := 0
var entered_perfect := false
var _bow_cued := false
var _staff_started := false
var _staff_elapsed := 0
var _staff_next_shot := 0

var weapon_id := LONGSWORD
var melee_attack_id := 0

var _longsword: LongswordSlash
var _blades := LongswordSlash.new(2, 3, 6, 5, Rect2(6, -10, 25, 20))
var _queued_slash := false
var _second_slash_pending := false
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
	cancel_input()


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
		_start_melee(_blades, facing)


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


func _start_melee(slash: LongswordSlash, facing: int) -> void:
	slash.start(facing)
	melee_attack_id = next_attack_id()


func _cancel_ranged() -> void:
	bow_phase = BowPhase.IDLE
	bow_charge = 0
	_bow_cued = false
	entered_perfect = false
	_staff_started = false
	_staff_elapsed = 0
	_staff_next_shot = 0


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

	bow_charge += 1
	if not _bow_cued and _in_perfect_window():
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
		return RangedAttack.new("overload", 470.0, 0.56)
	if _in_perfect_window():
		return RangedAttack.new("perfect", 560.0, 0.9, 2)
	var progress := bow_progress()
	if progress < 0.12:
		return RangedAttack.new("tap", 310.0, 0.2)
	return RangedAttack.new("charge", lerpf(310.0, 470.0, progress), lerpf(0.2, 0.7, progress))


func _advance_staff(input: ActionState, can_start: bool) -> RangedAttack:
	if not _staff_started and input.attack_pressed and can_start:
		_start_staff()
	if not _staff_started:
		return null
	if input.attack_released:
		var tapped := _staff_elapsed < maxi(1, staff_hold_ticks)
		_staff_started = false
		if input.attack_pressed and input.attack_held and can_start:
			_start_staff()
		return RangedAttack.new("tap", 350.0, 0.3) if tapped else null
	if input.attack_held:
		_staff_elapsed += 1
		if _staff_elapsed >= _staff_next_shot:
			_staff_next_shot += maxi(1, staff_repeat_ticks)
			return RangedAttack.new("hold", 350.0, 0.3)
	return null


func _start_staff() -> void:
	_staff_started = true
	_staff_elapsed = 0
	_staff_next_shot = maxi(1, staff_hold_ticks)
