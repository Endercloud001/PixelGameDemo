class_name RoomCombat
extends Node2D

## 角色移动后先结算玩家近战与弹道，再结算敌人接触。
signal contact_damage_dealt(amount: int)
signal enemy_hit(damage: int, direction: int, lethal: bool)
signal enemy_hit_at(damage: int, world_point: Vector2)
signal damage_resolved(attack_id: int, source: Player, target: Enemy, health_lost: int)
## raw_damage 已结算机制与暴击，actual_hp_loss 另外扣除过量伤害。
signal damage_receipt(receipt: Dictionary)
signal bow_perfect_cue
signal player_volley_fired(attack_id: int, kind: String, count: int)

const PlayerProjectileScript := preload("res://scripts/combat/player_projectile.gd")
const WeaponActionsScript := preload("res://scripts/combat/weapon_actions.gd")

const SOLID_TERRAIN_MASK := 1
const PLAYER_PROJECTILE_CAPACITY := 8
const BOW_GOLD := Color(1.0, 0.78, 0.26)
const BOW_LINE := Color(0.65, 0.88, 0.98, 0.76)
const BOW_DIM := Color(0.65, 0.88, 0.98, 0.28)
const STAFF_ORB_OUTER := Color(0.58, 0.34, 0.96, 0.68)
const STAFF_ORB_CORE := Color(0.88, 0.78, 1.0, 1.0)
const BOW_ARROW_TAP := Color(0.76, 0.88, 0.96, 1.0)
const BOW_ARROW_CHARGE := Color(0.95, 0.86, 0.54, 1.0)
const BOW_ARROW_OVERLOAD := Color(0.96, 0.42, 0.28, 1.0)
const BOW_RANGE_TAP := 240.0
const BOW_RANGE_CHARGE_MAX := 360.0
const BOW_RANGE_PERFECT := 440.0
const BOW_RANGE_OVERLOAD := 300.0
const STAFF_RANGE_BASE := 260.0
const STAFF_RAY_WIDTH := 2.0
const STAFF_BEAM_WIDTH := 8.0
const SNOWBALL_RADIUS := 6
const BLOODFIRE_COLOR := Color(0.96, 0.31, 0.17, 0.42)

class BurnZone extends RefCounted:
	var center: Vector2
	var expires: int
	var params: Dictionary

@export var player_path: NodePath
@export_range(1, 180) var bow_charge_ticks := 58
@export_range(0.0, 1.0) var bow_perfect_start := 0.72
@export_range(0.0, 1.0) var bow_perfect_end := 0.88
@export_range(1, 180) var bow_overload_ticks := 30
@export_range(1, 180) var staff_hold_ticks := 12
@export_range(1, 180) var staff_repeat_ticks := 12
@export_range(0.0, 3.0) var overflow_coefficient := 0.6
@export_range(0.0, 3.0) var full_pool_damage_bonus := 0.35

var _player: Player
var _enemies: Array[Enemy] = []
var _contact_hit_count := 0
var _hit_count := 0
var _wall_query := PhysicsRayQueryParameters2D.new()
var _projectile_pool: ObjectPool
var _pending_volleys: Array[Dictionary] = []
var _burst_targets: Dictionary = {}
var _delayed_hits: Array[Dictionary] = []
var _combat_tick := 0
var _rapid_main_shots := 0
var _melee_base_damage := 0
var _impact_traces: Array[Dictionary] = []
var _full_pool_charge := false
var _aim_target: Enemy
var _aim_spawn_serial := -1
var _aim_blocked := false
var _cue_player: AudioStreamPlayer
var _moving_geometry: Array = []
var _staff_ray: Dictionary = {}
var _distortion_sector: Dictionary = {}
var _clear_distortion := false
var _burn_pool: ObjectPool
var _pending_burns: Array[Dictionary] = []
var _burn_targets: Dictionary = {}


func _ready() -> void:
	_player = get_node_or_null(player_path) as Player
	_wall_query.collision_mask = SOLID_TERRAIN_MASK
	_wall_query.hit_from_inside = true
	_projectile_pool = ObjectPool.new(_create_player_projectile, _ignore_projectile, _ignore_projectile,
		PLAYER_PROJECTILE_CAPACITY, PLAYER_PROJECTILE_CAPACITY, ObjectPool.Overflow.REJECT, false)
	_projectile_pool.prewarm()
	_burn_pool = ObjectPool.new(func() -> BurnZone: return BurnZone.new(), _ignore_burn_zone,
		_ignore_burn_zone, 8, 32, ObjectPool.Overflow.RECYCLE_OLDEST)
	_burn_pool.prewarm()


func _create_player_projectile() -> PlayerProjectileScript:
	return PlayerProjectileScript.new()


func _ignore_projectile(_projectile: PlayerProjectileScript) -> void:
	pass


func _ignore_burn_zone(_zone: BurnZone) -> void:
	pass


## 兼容原有单怪注入，也接受房间的在场敌人数组。
func setup(player: Player, enemies: Variant) -> void:
	_player = player
	_enemies.clear()
	if enemies is Array:
		for entry: Variant in enemies:
			if entry is Enemy:
				_enemies.append(entry)
	elif enemies is Enemy:
		_enemies.append(enemies)


func set_enemies(enemies: Array) -> void:
	setup(_player, enemies)


func get_contact_hit_count() -> int:
	return _contact_hit_count


func get_hit_count() -> int:
	return _hit_count


## 所有调用者将同一 tick 的弹道交给同一入口。提交顺序决定余槽选取。
## 每项含 origin、velocity、damage，另可指定弹道属性。首弹的 base_damage 用于整组爆裂伤害。
func request_player_volley(specs: Array, kind := "primary") -> int:
	if specs.is_empty():
		return 0
	var id := _player.weapon_actions.next_attack_id()
	_queue_player_volley(id, specs, kind)
	return id


func _queue_player_volley(id: int, specs: Array, kind: String) -> void:
	var copies := specs.duplicate(true)
	var base_damage: float = copies[0].get("base_damage", maxf(1.0, float(copies[0].damage)))
	for spec: Dictionary in copies:
		spec["base_damage"] = base_damage
		if not spec.has("source_kind"):
			spec["source_kind"] = kind if kind in ["tap", "hold", "dot", "chain", "beam"] else "primary"
		if _player.get_weapon_id() == WeaponActionsScript.STAFF and kind in ["tap", "hold"]:
			var effects: Dictionary = spec.get_or_add("hit_effects", {})
			effects.get_or_add("staff_intent", kind)
	_pending_volleys.append({"id": id, "kind": kind, "specs": copies})


func get_player_projectiles() -> Array[Object]:
	return _projectile_pool.active_items()


func get_player_projectile_stats() -> Dictionary:
	return _projectile_pool.stats()


func clear_player_projectiles() -> void:
	_projectile_pool.clear_active()
	_pending_volleys.clear()
	_delayed_hits.clear()
	_burst_targets.clear()
	_rapid_main_shots = 0
	_impact_traces.clear()
	_full_pool_charge = false
	_aim_target = null
	_aim_spawn_serial = -1
	_aim_blocked = false
	_staff_ray.clear()
	_distortion_sector.clear()
	_clear_distortion = false
	_burn_pool.clear_active()
	_pending_burns.clear()
	for enemy in _enemies:
		if is_instance_valid(enemy):
			enemy.remove_status(&"bloodfire", &"slow")
			enemy.remove_status(&"frost_nova", &"slow")
	_burn_targets.clear()
	_moving_geometry.clear()
	if is_instance_valid(_player):
		_player.weapon_actions.reset_staff_resources()
		_player.weapon_actions.reset_hunt()
	queue_redraw()


func get_bow_preview() -> Dictionary:
	return {"target": _aim_target if _valid_lock() else null,
		"blocked": _aim_blocked, "charge": _player.weapon_actions.bow_progress(),
		"can_charge": _player.weapon_actions.allows_bow_charge()}


func _physics_process(delta: float) -> void:
	var simulation := get_parent() as CombatSimulation
	if simulation != null and simulation.is_combat_tick_frozen():
		return
	if not is_instance_valid(_player):
		return

	_combat_tick += 1
	while not _impact_traces.is_empty() and _impact_traces.front().expire <= _combat_tick:
		_impact_traces.pop_front()
		queue_redraw()
	var previous_ray := _staff_ray
	var previous_sector := _distortion_sector
	_staff_ray = {}
	_distortion_sector = {}
	_clear_distortion = false
	if _player.get_health() > 0:
		_advance_burn_zones()
		_advance_delayed_hits()
		_advance_ranged()
		_advance_melee()
	if previous_ray != _staff_ray or previous_sector != _distortion_sector:
		queue_redraw()

	# 本 tick 新弹先按当前空槽统一分配，从下一 tick 开始移动。
	var flying := _projectile_pool.active_items()
	_launch_pending_volleys()
	var targets := _enemies.duplicate()
	for item in flying:
		var projectile := item as PlayerProjectileScript
		if not projectile.advance(delta, targets, _solid_wall_hit, _settle_projectile):
			_projectile_pool.release(projectile)
	_prune_burst_targets()
	_refresh_moving_geometry()
	_advance_enemy_projectiles(delta)

	for enemy in _enemies.duplicate():
		if not is_instance_valid(enemy) or not enemy.can_contact_attack():
			continue
		var player_hurt := _player.get_hurt_box()
		var hit_contact := HitboxResolver.overlaps(player_hurt, enemy.get_contact_box())
		var enemy_attack: Rect2 = enemy.get_attack_box()
		var hit_attack := enemy_attack.size.x > 0.0 and HitboxResolver.overlaps(player_hurt, enemy_attack)
		if hit_contact or hit_attack:
			if _settle_damage(_player, enemy):
				return


func _advance_ranged() -> void:
	var actions := _player.weapon_actions
	var bow := actions.weapon_id == WeaponActionsScript.BOW
	if not bow and actions.weapon_id != WeaponActionsScript.STAFF:
		return
	actions.advance_hunt()
	var input := _player.consume_ranged_input()
	# 设置调参由房间场景提供。动作层只读取当前 tick 的参数。
	actions.bow_charge_ticks = bow_charge_ticks
	actions.bow_perfect_start = bow_perfect_start
	actions.bow_perfect_end = bow_perfect_end
	actions.bow_overload_ticks = bow_overload_ticks
	actions.staff_hold_ticks = staff_hold_ticks
	actions.staff_repeat_ticks = staff_repeat_ticks

	var origin := _player.get_ranged_origin()
	if bow:
		var idle := actions.bow_phase == WeaponActionsScript.BowPhase.IDLE
		var lost_target := _aim_spawn_serial != -1 and not _valid_lock()
		if idle or lost_target:
			_select_bow_target(origin)
		else:
			_aim_blocked = _valid_lock() and not _solid_wall_hit(origin, _aim_target.get_visual_anchor()).is_empty()

	var attack := actions.advance_ranged(input, not _player.is_in_hitstun())
	if actions.entered_perfect:
		bow_perfect_cue.emit()
		_play_perfect_cue()
	if attack != null:
		if bow:
			_fire_ranged(attack, _aim_target, origin)
		else:
			_fire_staff(attack, origin)
	if bow and input.attack_released:
		_select_bow_target(origin)


func _room_world_scale() -> float:
	var parent := get_parent()
	if parent != null and "world_scale" in parent:
		return maxf(1.0, float(parent.get("world_scale")))
	return 1.0


func _bow_max_range(attack_kind: String, progress: float) -> float:
	var scale := _room_world_scale()
	match attack_kind:
		"perfect":
			return BOW_RANGE_PERFECT * scale
		"overload":
			return BOW_RANGE_OVERLOAD * scale
		"charge":
			return lerpf(BOW_RANGE_TAP, BOW_RANGE_CHARGE_MAX, clampf(progress, 0.0, 1.0)) * scale
		_:
			return BOW_RANGE_TAP * scale


func _staff_max_range() -> float:
	return STAFF_RANGE_BASE * _room_world_scale()


func _fire_ranged(attack: WeaponActionsScript.RangedAttack, target: Enemy, origin: Vector2) -> void:
	var direction := Vector2(float(_player.facing), 0)
	if is_instance_valid(target):
		var offset := target.get_visual_anchor() - origin
		if not offset.is_zero_approx():
			direction = offset.normalized()
	var base_damage := _player.get_attack_damage()
	var scale := _room_world_scale()
	var charge_progress := attack.charge_progress
	var arrow_color := BOW_ARROW_TAP
	var arrow_gravity := 32.0 * scale
	var arrow_charge_ratio := 0.3
	match attack.kind:
		"perfect":
			arrow_color = BOW_GOLD
			arrow_gravity = 0.0
			arrow_charge_ratio = 1.0
		"overload":
			arrow_color = BOW_ARROW_OVERLOAD
			arrow_gravity = 18.0 * scale
			arrow_charge_ratio = 0.85
		"charge":
			arrow_color = BOW_ARROW_TAP.lerp(BOW_ARROW_CHARGE, charge_progress)
			arrow_gravity = lerpf(24.0, 4.0, charge_progress) * scale
			arrow_charge_ratio = clampf(0.4 + charge_progress * 0.5, 0.4, 0.9)
	var main := {"origin": origin, "velocity": direction * attack.speed,
		"damage": base_damage * attack.damage_scale, "base_damage": base_damage,
		"penetration": attack.penetration, "visual_style": "arrow", "color": arrow_color,
		"max_distance": _bow_max_range(attack.kind, charge_progress),
		"gravity": arrow_gravity, "charge_ratio": arrow_charge_ratio}
	var actions := _player.weapon_actions
	var perfect := attack.kind == "perfect"
	var airborne := not _player.is_grounded()
	var sky := actions.mechanic("sky_shot")
	main.damage *= float(sky.get("air_damage_scale", 1.0)) if airborne else \
		actions.penalty("sky_shot", "ground_damage_scale", 1.0)
	if not sky.is_empty() and airborne:
		main.color = Color(0.7, 0.83, 1.0)
	if perfect:
		main.damage *= float(actions.mechanic("heavy_shot").get("perfect_damage_scale", 1.0))
		main.color = BOW_GOLD
	var effects := {}
	if perfect and not actions.mechanic("bloom_shot").is_empty():
		effects["heal_ratio"] = actions.mechanic("bloom_shot").heal_ratio
		main.color = Color(0.59, 1.0, 0.66)
	var hunt := actions.mechanic("hunter_mark")
	if not hunt.is_empty():
		effects["hunt_ticks_on_hit"] = int(hunt.mark_ticks) if perfect else 0
	if attack.kind != "tap":
		main["source_kind"] = "hold"
		var repeat := actions.mechanic("repeat_shot")
		if not repeat.is_empty():
			effects["repeat"] = repeat
		main.damage *= actions.penalty("blast_shot", "charge_damage_scale", 1.0)
		var blast := actions.mechanic("blast_shot")
		if not blast.is_empty():
			effects["burst"] = blast
	main["hit_effects"] = effects
	var rapid := actions.mechanic("rapid_shot")
	main["count_rapid"] = not rapid.is_empty()
	var specs: Array[Dictionary] = [main]
	var scatter := actions.mechanic("scatter_shot") if perfect else {}
	if not scatter.is_empty():
		specs = _spread_arrows(main, int(scatter.arrow_count), float(scatter.spread_degrees))
	if not rapid.is_empty() and (_rapid_main_shots + 1) % int(rapid.shots_per_bonus) == 0:
		var bonus := main.duplicate()
		bonus["primary"] = false
		bonus["count_rapid"] = false
		bonus.velocity = main.velocity.rotated(deg_to_rad(3.0))
		bonus.damage *= float(rapid.bonus_damage_scale)
		bonus.color = Color(1.0, 0.87, 0.6)
		specs.append(bonus)
	request_player_volley(specs, attack.kind)


func _fire_staff(attack: WeaponActionsScript.RangedAttack, origin: Vector2) -> void:
	var actions := _player.weapon_actions
	match attack.kind:
		"time_distortion", "clear_bullets":
			var params := actions.mechanic("time_distortion")
			_clear_distortion = attack.kind == "clear_bullets"
			_distortion_sector = {"origin": origin, "facing": _player.facing,
				"radius": float(params.radius_pixels), "angle": deg_to_rad(float(params.half_angle_degrees)),
				"speed_scale": float(params.bullet_speed_scale)}
			return
		"petrification":
			var params := actions.mechanic("petrification")
			for enemy in _enemies:
				if is_instance_valid(enemy) and enemy.is_targetable() \
						and origin.distance_squared_to(enemy.get_visual_anchor()) <= pow(params.radius_pixels, 2):
					enemy.apply_status(&"petrification", &"petrify", 1.0, int(params.petrify_ticks))
			return
	var target := _find_target(origin, _staff_max_range())
	var direction := Vector2(_player.facing, 0)
	if target != null and target.get_visual_anchor() != origin:
		direction = origin.direction_to(target.get_visual_anchor())
	var base := _player.get_attack_damage()
	if attack.kind in ["super_beam", "sweeping_ray"]:
		_fire_staff_ray(attack, origin, direction, base)
		return
	var chain := actions.mechanic("electrodynamics")
	if attack.kind != "snowball" and not chain.is_empty():
		_fire_staff_chain(target, origin, base, attack, chain)
		return
	var tap := attack.kind != "hold"
	var spec := {"origin": origin, "velocity": direction * attack.speed,
		"damage": base * attack.damage_scale, "base_damage": base, "penetration": attack.penetration,
		"source_kind": "tap" if tap else "hold", "hit_effects": {"staff_intent": "tap" if tap else "hold"},
		"visual_style": "orb", "color": STAFF_ORB_CORE, "max_distance": _staff_max_range()}
	if attack.kind == "snowball":
		spec["radius"] = SNOWBALL_RADIUS
		spec.hit_effects["ice_slow"] = actions.mechanic("ice_lance").permanent_slow_ratio
	else:
		# 霜环爆裂 / 噬血法球的直接伤害降伤只读负向印记；净化后恢复全额。
		spec.damage *= actions.penalty("frost_nova", "direct_damage_scale", 1.0) \
			* actions.penalty("siphon_orb", "direct_damage_scale", 1.0)
		var nova := actions.mechanic("frost_nova")
		if not nova.is_empty():
			spec.hit_effects["burst"] = nova
		var siphon := actions.mechanic("siphon_orb")
		if not siphon.is_empty():
			spec.hit_effects["siphon"] = siphon
	request_player_volley([spec], attack.kind)


func _fire_staff_ray(attack: WeaponActionsScript.RangedAttack, origin: Vector2,
		direction: Vector2, base: int) -> void:
	var beam := attack.kind == "super_beam"
	var params := _player.weapon_actions.mechanic(attack.kind)
	var end := origin + direction * float(params.range_pixels)
	var wall := _solid_wall_hit(origin, end)
	end = wall.get("position", end).round()
	var width := STAFF_BEAM_WIDTH if beam else STAFF_RAY_WIDTH
	if beam:
		_trace(origin, end, Color(0.71, 0.91, 1.0), width)
	else:
		_staff_ray = {"start": origin, "end": end}
	if attack.damage_scale <= 0.0 or origin == end:
		return
	var attack_id := _player.weapon_actions.next_attack_id()
	for enemy in _enemies.duplicate():
		if not is_instance_valid(enemy) or not enemy.is_targetable():
			continue
		var fraction := INF
		for box: Rect2 in enemy.get_hurt_boxes():
			fraction = minf(fraction, PlayerProjectileScript.entry_fraction(origin, end, box.grow(width / 2.0)))
		if fraction < 1.0 and _solid_wall_hit(origin, enemy.get_visual_anchor()).is_empty():
			_apply_damage(enemy, attack_id, base * attack.damage_scale, origin, "beam",
				0.0, true, "super_beam" if beam else "hold")


func _fire_staff_chain(target: Enemy, origin: Vector2, base: int,
		attack: WeaponActionsScript.RangedAttack, params: Dictionary) -> void:
	if target == null or _player.get_health() <= 0:
		return
	var hit: Array[Enemy] = []
	var attack_id := _player.weapon_actions.next_attack_id()
	var chain_crit := _player.roll_crit()
	for index in int(params.max_targets):
		if target == null or _player.get_health() <= 0:
			break
		var point := target.get_visual_anchor()
		_trace_lightning(origin, point, attack_id + index)
		_apply_damage(target, attack_id, base * attack.damage_scale, origin, "chain",
			1.0 if chain_crit else 0.0, chain_crit, attack.kind)
		target.apply_status(&"electrodynamics", &"slow", params.slow_ratio, int(params.slow_ticks))
		hit.append(target)
		origin = point
		target = _find_target(origin, float(params.chain_radius_pixels), hit, false)


func _spread_arrows(main: Dictionary, count: int, spacing: float) -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	var first_offset := 0.0 if count % 2 == 1 else 0.5
	for index in count:
		var arrow := main.duplicate()
		var offset := 0.0
		if first_offset == 0.0:
			offset = ceili(index * 0.5) * (1.0 if index % 2 == 0 else -1.0)
		else:
			offset = (floori(index * 0.5) + first_offset) * (1.0 if index % 2 == 0 else -1.0)
		arrow.velocity = main.velocity.rotated(deg_to_rad(offset * spacing))
		arrow["primary"] = index == 0
		arrow["count_rapid"] = index == 0 and main.count_rapid
		specs.append(arrow)
	return specs

func _valid_lock() -> bool:
	return is_instance_valid(_aim_target) and _aim_target.spawn_serial == _aim_spawn_serial \
		and _aim_target.is_targetable() and _enemies.has(_aim_target)


func _select_bow_target(origin: Vector2) -> void:
	_aim_target = _find_target(origin, BOW_RANGE_PERFECT * _room_world_scale())
	_aim_blocked = false
	_aim_spawn_serial = _aim_target.spawn_serial if _aim_target != null else -1


func _find_target(origin: Vector2, radius := INF, excluded: Array[Enemy] = [],
		use_aim_mode := true) -> Enemy:
	var nearest: Enemy
	var nearest_distance := radius * radius
	for enemy in _enemies:
		if not is_instance_valid(enemy) or not enemy.is_targetable() or excluded.has(enemy):
			continue
		var point := enemy.get_visual_anchor()
		var offset := point - origin
		var distance := offset.length_squared()
		if distance > nearest_distance:
			continue
		if distance == nearest_distance and nearest != null and enemy.spawn_serial >= nearest.spawn_serial:
			continue
		if use_aim_mode and _player.aim_mode != TouchSettings.OMNI and distance > 0.0:
			if offset.x * _player.facing < 0.5 * sqrt(distance):
				continue
		if not _solid_wall_hit(origin, point).is_empty():
			continue
		nearest = enemy
		nearest_distance = distance
	return nearest


func _solid_wall_hit(from: Vector2, to: Vector2) -> Dictionary:
	if from.is_equal_approx(to):
		return {}
	_wall_query.from = from
	_wall_query.to = to
	return get_world_2d().direct_space_state.intersect_ray(_wall_query)


func _advance_enemy_projectiles(delta: float) -> void:
	var room := get_parent() as BattleRoom
	if room == null or room.get_active_projectile_count() == 0:
		return
	var shots := room.get_active_projectiles()
	var bounds := room.get_projectile_bounds()
	var speed_scale := float(_distortion_sector.get("speed_scale", 1.0))
	# 先按旧位置采样减速并移动，再清理新位置内的弹道，最后统一结算碰伤。
	for shot: EnemyProjectile in shots:
		shot.advance(delta, speed_scale if _in_distortion_sector(shot.global_position) else 1.0)
	if _clear_distortion:
		for shot: EnemyProjectile in shots:
			if _in_distortion_sector(shot.global_position):
				room.release_enemy_projectile(shot)
	for shot: EnemyProjectile in shots:
		if not shot.is_active():
			continue
		if HitboxResolver.overlaps(_player.get_hurt_box(), shot.get_hurt_box()):
			_player.take_damage(shot.damage, shot.global_position)
			room.release_enemy_projectile(shot)
		elif shot.escaped_field(bounds):
			room.release_enemy_projectile(shot)


func _in_distortion_sector(point: Vector2) -> bool:
	if _distortion_sector.is_empty():
		return false
	var offset: Vector2 = point - _distortion_sector.origin
	var distance := offset.length_squared()
	var radius: float = _distortion_sector.radius
	return distance <= radius * radius and offset.x * _distortion_sector.facing >= \
		sqrt(distance) * cos(_distortion_sector.angle)


func _advance_burn_zones() -> void:
	for item in _burn_pool.active_items():
		var zone := item as BurnZone
		if zone.expires <= _combat_tick:
			_burn_pool.release(zone)
			queue_redraw()
	for pending: Dictionary in _pending_burns:
		var zone := _burn_pool.acquire() as BurnZone
		zone.center = pending.center
		zone.params = pending.params
		zone.expires = _combat_tick + int(zone.params.zone_ticks)
		queue_redraw()
	_pending_burns.clear()
	var zones := _burn_pool.active_items()
	if zones.is_empty() and _burn_targets.is_empty():
		return

	var targets := {}
	for enemy: Enemy in _enemies.duplicate():
		if not is_instance_valid(enemy) or not enemy.is_targetable():
			continue
		var strongest: BurnZone
		var hurt_boxes := enemy.get_hurt_boxes()
		for zone: BurnZone in zones:
			var in_zone := false
			for box: Rect2 in hurt_boxes:
				var nearest := zone.center.clamp(box.position, box.end)
				if zone.center.distance_squared_to(nearest) <= pow(zone.params.zone_radius_pixels, 2):
					in_zone = true
					break
			if in_zone and (strongest == null or int(zone.params.burn_damage) > int(strongest.params.burn_damage)):
				strongest = zone
		if strongest == null:
			if _burn_targets.has(enemy.get_spawn_id()):
				enemy.remove_status(&"bloodfire", &"slow")
			continue
		var params := strongest.params
		# 区域负责移除状态，离开时即时恢复其他来源的减速。
		enemy.apply_status(&"bloodfire", &"slow", params.slow_ratio, 0, true)
		var interval := int(params.burn_interval_ticks)
		var hit_tick := int(_burn_targets.get(enemy.get_spawn_id(), _combat_tick + interval - 1))
		if hit_tick <= _combat_tick:
			_apply_damage(enemy, _player.weapon_actions.next_attack_id(), params.burn_damage,
				strongest.center, "dot", 0.0, false)
			hit_tick = _combat_tick + interval
		targets[enemy.get_spawn_id()] = hit_tick
	_burn_targets = targets


func _launch_pending_volleys() -> void:
	if _pending_volleys.is_empty():
		return
	var volleys := _pending_volleys
	_pending_volleys = []
	var requested := 0
	for volley in volleys:
		requested += volley["specs"].size()
	var emitted := mini(requested, PLAYER_PROJECTILE_CAPACITY - _projectile_pool.active_count())
	if emitted == 0:
		_full_pool_charge = true
		return
	var concentration := 1.0 + overflow_coefficient * float(requested - emitted) / emitted
	var remaining := emitted
	for volley in volleys:
		var count := 0
		for spec: Dictionary in volley["specs"]:
			if remaining == 0:
				break
			var bonus := 1.0
			if _full_pool_charge and spec.get("primary", count == 0):
				bonus += full_pool_damage_bonus
				_full_pool_charge = false
			var projectile := _projectile_pool.acquire() as PlayerProjectileScript
			projectile.launch(spec, volley["id"], concentration * bonus)
			if spec.get("count_rapid", false):
				_rapid_main_shots += 1
			count += 1
			remaining -= 1
		if count > 0:
			player_volley_fired.emit(volley["id"], volley["kind"], count)


func _advance_melee() -> void:
	var actions := _player.weapon_actions
	var slash := actions.melee()
	var mechanics := actions.melee_mechanics
	if _player.has_attack_box():
		if slash.phase_frame() == 1:
			_start_melee_active(actions, mechanics)
		for enemy in _enemies.duplicate():
			if is_instance_valid(enemy):
				_settle_player_attack(enemy, actions, mechanics)
	elif actions.is_second_slash and slash.is_recovering() and slash.phase_frame() == 1:
		if not actions.melee_landed:
			_player.spend_health(int(mechanics.get("-shadow_leech", {}).get("miss_hp", 0)))
		elif mechanics.has("combo_haste"):
			var origin := _player.get_visual_anchor() - Vector2(0, 14)
			_trace(origin - Vector2(5, 0), origin + Vector2(5, 0), Color(1.0, 0.86, 0.45))


func _start_melee_active(actions: WeaponActionsScript, mechanics: Dictionary) -> void:
	_melee_base_damage = _player.get_attack_damage()
	# 超频自损先于同帧横扫与主判定结算；自损致死时整次出手短路，避免死后仍结算伤害。
	var overdrive: Dictionary = mechanics.get("overdrive", {})
	if not overdrive.is_empty() and mechanics.has("-overdrive"):
		_player.spend_health(int(mechanics["-overdrive"].get("self_damage", 0)))
		if _player.get_health() <= 0:
			return
	var origin := _player.get_visual_anchor()
	var facing := actions.melee().facing()
	var barrier := int(mechanics.get("guard_barrier", {}).get("barrier_hp", 0))
	if barrier > 0:
		_player.add_barrier(barrier)
		var edge := origin + Vector2(facing * 12, 0)
		_trace(edge - Vector2(0, 9), edge + Vector2(0, 9), Color(0.49, 0.88, 1.0))
	if mechanics.has("heavy_slash"):
		_trace(origin + Vector2(facing * 10, -9), origin + Vector2(facing * 30, 8), Color(1.0, 0.71, 0.4))
	var wave: Dictionary = mechanics.get("blade_wave", {})
	if not wave.is_empty():
		const TRAVEL_TICKS := 6
		var attack_box := _player.get_attack_box()
		var edge := attack_box.end.x if facing > 0 else attack_box.position.x
		var travel := absf(edge - origin.x) + float(wave.range_pixels)
		_queue_player_volley(actions.melee_attack_id, [{"origin": origin,
			"velocity": Vector2(facing * travel * Engine.physics_ticks_per_second / TRAVEL_TICKS, 0.0),
			"damage": _melee_base_damage, "base_damage": _melee_base_damage, "lifetime_ticks": TRAVEL_TICKS,
			"color": Color(0.62, 0.87, 1.0)}], "primary")
	var sweep: Dictionary = mechanics.get("cleave_arc", mechanics.get("whirl_blades", {}))
	if not sweep.is_empty():
		_sweep_melee(actions, sweep)


## 回旋斩/旋刃：一次挥砍的开帧额外扫到攻击框之外、半径以内的敌人。
## 正面目标只走主判定，避免同帧重复结算。
func _sweep_melee(actions: WeaponActionsScript, params: Dictionary) -> void:
	var origin := _player.get_visual_anchor()
	var box := _player.get_attack_box()
	var radius := float(params.get("sweep_radius_pixels", 0.0))
	var scale := float(params.get("sweep_scale", 0.0))
	if radius <= 0.0 or scale <= 0.0:
		return
	var base_damage := _melee_base_damage
	for enemy in _enemies.duplicate():
		if not is_instance_valid(enemy) or not enemy.is_targetable():
			continue
		if _overlaps_any_hurtbox(box, enemy):
			continue
		var point: Vector2 = enemy.get_visual_anchor()
		if origin.distance_squared_to(point) > radius * radius:
			continue
		if not _solid_wall_hit(origin, point).is_empty():
			continue
		_apply_damage(enemy, actions.melee_attack_id, maxi(1, roundi(float(base_damage) * scale)),
			origin, "primary", 0.0, false)
		# 登记横扫目标：同一挥砍内即使随后移入攻击框也不再被主判定重复命中。
		_player.register_attack_target(enemy)
		_trace(origin, point, Color(0.72, 0.92, 1.0), 1.0)


func _settle_player_attack(enemy: Enemy, actions: WeaponActionsScript, mechanics: Dictionary) -> void:
	if not _player.has_attack_box() or not enemy.is_targetable() or _player.is_attack_target_resolved(enemy):
		return
	if not _overlaps_any_hurtbox(_player.get_attack_box(), enemy):
		return
	var origin := _player.get_visual_anchor()
	var base_damage := _melee_base_damage
	var scale := float(mechanics.get("heavy_slash", {}).get("damage_scale", 1.0))
	scale *= float(mechanics.get("-blade_wave", {}).get("melee_damage_scale", 1.0))
	scale *= float(mechanics.get("-bleeding_slash", {}).get("first_hit_scale", 1.0))
	scale *= float(mechanics.get("-cleave_arc", {}).get("main_damage_scale", 1.0))
	scale *= float(mechanics.get("-whirl_blades", {}).get("main_damage_scale", 1.0))
	scale *= float(mechanics.get("overdrive", {}).get("damage_bonus_scale", 1.0))
	var execution: Dictionary = mechanics.get("execution", {})
	if not execution.is_empty():
		var health_ratio := float(enemy.get_health()) / float(maxi(1, enemy.get_max_health()))
		if health_ratio <= float(execution.get("execute_threshold_ratio", 0.0)):
			scale *= float(execution.get("execute_damage_scale", 1.0))
		else:
			# 健康目标降伤挂在负向印记上；商店净化后 -execution 消失，主判定恢复全额。
			scale *= float(mechanics.get("-execution", {}).get("healthy_damage_scale", 1.0))
	var rear := (origin.x - enemy.get_visual_anchor().x) * enemy.get_facing() < 0.0
	var crit_bonus := float(mechanics.get("backstab", {}).get("crit_ratio", 0.0)) if rear else 0.0
	if not rear:
		scale *= float(mechanics.get("-backstab", {}).get("front_damage_scale", 1.0))
	if actions.is_second_slash:
		if _player.is_grounded():
			scale *= float(mechanics.get("-aerial_followup", {}).get("ground_damage_scale", 1.0))
		else:
			scale *= float(mechanics.get("aerial_followup", {}).get("air_damage_scale", 1.0))
	var receipt := _apply_damage(enemy, actions.melee_attack_id, maxi(1, roundi(base_damage * scale)),
		origin, "primary", crit_bonus)
	_player.register_attack_target(enemy)
	if receipt.is_empty():
		return
	var restored := actions.record_melee_hit(receipt.actual_hp_loss)
	var point := enemy.get_visual_anchor()
	if crit_bonus > 0.0 and receipt.is_crit:
		_trace(point + Vector2(-5, -6), point + Vector2(5, 6), BOW_GOLD)
	if actions.is_second_slash and mechanics.has("aerial_followup") and not _player.is_grounded():
		_trace(point + Vector2(-5, 4), point + Vector2(5, -4), Color(0.59, 0.85, 1.0))
	if restored > 0:
		_player.heal(restored)
		_trace(point, origin, Color(0.71, 0.45, 0.88))
	var overdrive: Dictionary = mechanics.get("overdrive", {})
	if not overdrive.is_empty() and float(overdrive.get("heal_ratio", 0.0)) > 0.0:
		# 与疾影吸血同一口径：只按扣除过量伤害后的实际生命损失回血。
		var drained := roundi(float(receipt.actual_hp_loss) * float(overdrive.heal_ratio))
		if drained > 0:
			_player.heal(drained)
			_trace(point, point + Vector2(-4, -6), Color(0.98, 0.61, 0.43))
	var bleed: Dictionary = mechanics.get("bleeding_slash", {})
	if not bleed.is_empty() and not receipt.is_lethal:
		const BLEED_INTERVAL := 30
		_schedule_hits(enemy, actions.melee_attack_id, origin, "dot", int(bleed.bleed_damage),
			BLEED_INTERVAL, maxi(1, floori(float(bleed.bleed_ticks) / BLEED_INTERVAL)))


func _settle_projectile(enemy: Enemy, projectile: PlayerProjectileScript, source: Vector2) -> bool:
	var effects := projectile.hit_effects
	var burst: Dictionary = effects.get("burst", {})
	if not burst.is_empty() and _burst_targets.get(projectile.attack_id, {}).has(enemy.get_spawn_id()):
		return false
	var actions := _player.weapon_actions
	var damage := projectile.damage
	if effects.has("hunt_ticks_on_hit") and not actions.mechanic("hunter_mark").is_empty():
		damage = maxi(1, roundi(projectile.scaled_damage * actions.hunt_damage_scale(enemy.get_spawn_id())))
	var receipt := _apply_damage(enemy, projectile.attack_id, damage, source,
		projectile.source_kind, 0.0, true, effects.get("staff_intent", ""))
	if receipt.is_empty():
		return false
	if effects.has("ice_slow"):
		enemy.apply_status(&"ice_lance", &"slow", effects.ice_slow, 0, true)
	_player.heal(roundi(receipt.actual_hp_loss * float(effects.get("heal_ratio", 0.0))))
	# 噬血法球：回血与屏障一律按扣除过量伤害后的实际生命损失结算。
	var siphon: Dictionary = effects.get("siphon", {})
	if not siphon.is_empty():
		var lost: int = int(receipt["actual_hp_loss"])
		_player.heal(roundi(float(lost) * float(siphon.get("heal_ratio", 0.0))))
		_player.add_barrier(roundi(float(lost) * float(siphon.get("barrier_ratio", 0.0))))
	if not burst.is_empty():
		var settled: Dictionary = _burst_targets.get_or_add(projectile.attack_id, {})
		settled[enemy.get_spawn_id()] = true
		_apply_burst(enemy, projectile.attack_id, projectile.base_damage, burst, projectile.source_kind)
	var hunt_ticks := int(effects.get("hunt_ticks_on_hit", 0))
	if hunt_ticks > 0 and not receipt.is_lethal and not actions.mechanic("hunter_mark").is_empty():
		actions.mark_hunted(enemy.get_spawn_id(), hunt_ticks)
	var repeat: Dictionary = effects.get("repeat", {})
	if not repeat.is_empty() and not receipt.is_lethal:
		_schedule_hits(enemy, projectile.attack_id, source, "hold",
			maxi(1, roundi(projectile.damage * float(repeat.repeat_damage_scale))),
			int(repeat.repeat_interval_ticks), int(repeat.repeat_count))
	return true


## 爆裂箭 / 霜环爆裂：以命中点为圆心，对半径内最多 `splash_max_targets` 名敌人结算。
##
## 实墙后的目标不结算；同一攻击编号下每个出生实例最多结算一次，因此穿透的多段命中
## 与散射的多发弹道都不会对同一目标重复结算爆裂。
func _apply_burst(primary: Enemy, attack_id: int, base_damage: float, params: Dictionary,
		source_kind: String) -> void:
	var radius := float(params.get("splash_radius_pixels", 0.0))
	var scale := float(params.get("splash_scale", 0.0))
	var limit := int(params.get("splash_max_targets", 0))
	if radius <= 0.0 or scale <= 0.0 or limit <= 0 or not is_instance_valid(primary):
		return
	var center := primary.get_visual_anchor()
	var settled: Dictionary = _burst_targets.get(attack_id, {})
	var slow_ratio := float(params.get("slow_ratio", 0.0))
	var slow_ticks := int(params.get("slow_ticks", 0))
	var applied := 0
	for enemy: Enemy in _enemies.duplicate():
		if applied >= limit:
			break
		if not is_instance_valid(enemy) or enemy == primary or not enemy.is_targetable():
			continue
		var spawn_id := enemy.get_spawn_id()
		if settled.has(spawn_id):
			continue
		var point := enemy.get_visual_anchor()
		if center.distance_squared_to(point) > radius * radius:
			continue
		if not _solid_wall_hit(center, point).is_empty():
			continue
		var receipt := _apply_damage(enemy, attack_id, base_damage * scale, center,
			source_kind, 0.0, false)
		if receipt.is_empty():
			continue
		settled[spawn_id] = true
		if slow_ticks > 0 and not receipt.is_lethal:
			enemy.apply_status(&"frost_nova", &"slow", slow_ratio, slow_ticks)
		_trace(center, point, Color(0.62, 0.88, 1.0), 1.0)
		applied += 1


func _schedule_hits(enemy: Enemy, attack_id: int, origin: Vector2,
		source_kind: String, damage: int, interval: int, count: int) -> void:
	for index in range(1, count + 1):
		_delayed_hits.append({"target": enemy, "spawn_serial": enemy.spawn_serial,
			"tick": _combat_tick + interval * index, "attack_id": attack_id,
			"damage": damage, "origin": origin, "source_kind": source_kind})


func _apply_damage(enemy: Enemy, attack_id: int, damage: float, source: Vector2,
		source_kind := "primary", crit_bonus := 0.0, can_crit := true,
		staff_intent := "") -> Dictionary:
	if not enemy.is_targetable():
		return {}
	var actions := _player.weapon_actions
	var shielded := _player.get_barrier() > 0
	if shielded and staff_intent in ["hold", "super_beam"]:
		damage *= float(actions.mechanic("hailstorm").get("shielded_damage_scale", 1.0))
	var modifiers := {}
	if source_kind != "dot" and source_kind != "echo":
		var intent := source_kind if staff_intent.is_empty() else staff_intent
		modifiers = actions.hit_modifiers(_player, enemy, intent, _room_world_scale())
		damage *= float(modifiers.get("damage_scale", 1.0))
	var is_crit := can_crit and _player.roll_crit(crit_bonus)
	var raw_damage := _player.resolve_hit_damage(damage, enemy.get_health() == enemy.get_max_health(), is_crit)
	var lethal := raw_damage >= enemy.get_health()
	var health_lost := enemy.apply_damage(raw_damage, source, source_kind != "dot")
	if not modifiers.is_empty() and health_lost > 0:
		_player.heal(roundi(health_lost * float(modifiers.get("heal_ratio", 0.0))))
		_player.add_barrier(roundi(health_lost * float(modifiers.get("barrier_ratio", 0.0))))
		if not lethal and modifiers.has("slow_ratio"):
			enemy.apply_status(&"weapon_slow", &"slow", modifiers.slow_ratio, 60)
		if not lethal and modifiers.has("echo_ratio"):
			# 追击只取实际扣血，沿用出生序号保护，不占弹道槽，也不递归触发。
			var echo := roundi(health_lost * float(modifiers.echo_ratio))
			if echo > 0:
				_schedule_hits(enemy, attack_id, source, "echo", echo, 6, 1)
	_hit_count += 1
	var world_point := enemy.get_visual_anchor()
	if lethal:
		var burn := actions.mechanic("bloodfire")
		if not burn.is_empty():
			_pending_burns.append({"center": world_point, "params": burn})
		if not shielded:
			_player.spend_health(int(actions.penalty("hailstorm", "unshielded_kill_hp", 0.0)))
	actions.record_staff_damage(staff_intent, health_lost)
	if staff_intent == "tap":
		var cold := actions.mechanic("cold_current")
		_player.add_barrier(roundi(health_lost * float(cold.get("barrier_ratio", 0.0))))
	if source_kind != "dot" or lethal:
		enemy_hit.emit(raw_damage, enemy.get_knockback_direction(), lethal)
	enemy_hit_at.emit(raw_damage, world_point)
	damage_resolved.emit(attack_id, _player, enemy, health_lost)
	var receipt := {"attack_id": attack_id, "source_kind": source_kind, "raw_damage": raw_damage,
		"actual_hp_loss": health_lost, "is_lethal": lethal, "is_crit": is_crit,
		"source": _player, "target": enemy}
	damage_receipt.emit(receipt.duplicate())
	return receipt


func _advance_delayed_hits() -> void:
	var pending := _delayed_hits
	_delayed_hits = []
	for hit in pending:
		var target: Enemy = hit.target
		if not is_instance_valid(target) or target.spawn_serial != hit.spawn_serial \
				or not target.is_targetable() or not _enemies.has(target):
			continue
		if hit.tick > _combat_tick:
			_delayed_hits.append(hit)
			continue
		var receipt := _apply_damage(target, hit.attack_id, hit.damage, hit.origin,
			hit.source_kind, 0.0, hit.source_kind not in ["dot", "echo"])
		if not receipt.is_empty():
			var point := target.get_visual_anchor()
			_trace(point - Vector2(4.0, 4.0), point + Vector2(4.0, 4.0),
				Color(0.93, 0.29, 0.44) if hit.source_kind == "dot" else BOW_GOLD)


func _prune_burst_targets() -> void:
	if _burst_targets.is_empty():
		return
	var live := {}
	for projectile in _projectile_pool.active_items():
		live[projectile.attack_id] = true
	for id in _burst_targets.keys():
		if not live.has(id):
			_burst_targets.erase(id)


func _settle_damage(target: Player, source: Enemy) -> bool:
	var damage := source.get_contact_damage()
	if not target.take_damage(damage, source.get_visual_anchor()):
		return false
	source.notify_contact_landed()
	_contact_hit_count += 1
	contact_damage_dealt.emit(damage)
	return true


func _draw() -> void:
	if _projectile_pool == null:
		return
	for item in _projectile_pool.active_items():
		var projectile := item as PlayerProjectileScript
		var point := to_local(projectile.position).round()
		if projectile.visual_style == "arrow":
			var dir := projectile.velocity.normalized() if not projectile.velocity.is_zero_approx() else Vector2(1.0, 0.0)
			var perp := dir.orthogonal()
			var shaft_len := lerpf(9.0, 15.0, projectile.charge_ratio)
			var tail := (point - dir * shaft_len).round()
			draw_line(tail, point, projectile.color, 2.0 if projectile.charge_ratio >= 0.85 else 1.5)
			var tip := PackedVector2Array([
				(point + dir * 4.0).round(),
				(point - dir * 2.0 + perp * 3.0).round(),
				(point - dir * 2.0 - perp * 3.0).round(),
			])
			draw_colored_polygon(tip, Color(1.0, 0.98, 0.88, 1.0) if projectile.charge_ratio >= 0.85 else projectile.color)
			var fletch_a := (tail - dir * 2.0 + perp * 2.5).round()
			var fletch_b := (tail - dir * 2.0 - perp * 2.5).round()
			draw_line(tail + dir * 2.0, fletch_a, Color(0.92, 0.38, 0.32, 0.95), 1.0)
			draw_line(tail + dir * 2.0, fletch_b, Color(0.92, 0.38, 0.32, 0.95), 1.0)
		elif projectile.visual_style == "orb" or projectile.radius > 0:
			var orb_r := maxf(4.0, float(projectile.radius))
			draw_circle(point, orb_r + 1.5, STAFF_ORB_OUTER)
			draw_circle(point, orb_r * 0.6, projectile.color)
			var dir_orb := projectile.velocity.normalized() if not projectile.velocity.is_zero_approx() else Vector2(1.0, 0.0)
			draw_circle((point - dir_orb * (orb_r + 2.5)).round(), 1.5, STAFF_ORB_OUTER)
		else:
			var tail := (point - projectile.velocity.normalized() * 5.0).round()
			draw_line(point, tail, projectile.color, 2.0)
			draw_rect(Rect2(point - Vector2.ONE, Vector2(3.0, 3.0)), projectile.color)
	for zone: BurnZone in _burn_pool.active_items():
		var center := to_local(zone.center).round()
		var half_width := float(zone.params.zone_radius_pixels)
		draw_rect(Rect2(center + Vector2(-half_width, 6.0), Vector2(half_width * 2.0, 4.0)), BLOODFIRE_COLOR)
		draw_line(center + Vector2(-half_width, 6.0), center + Vector2(half_width, 6.0), BLOODFIRE_COLOR, 1.0)
	for trace in _impact_traces:
		draw_polyline(trace.points, trace.color, trace.width)
	if not _staff_ray.is_empty():
		draw_line(to_local(_staff_ray.start).round(), to_local(_staff_ray.end).round(), BOW_LINE, STAFF_RAY_WIDTH)
	if not _distortion_sector.is_empty() and not _clear_distortion:
		_draw_distortion()
	if _has_bow_preview():
		_draw_bow()


func _refresh_moving_geometry() -> void:
	var geometry := []
	for item in _projectile_pool.active_items():
		var projectile := item as PlayerProjectileScript
		geometry.append([projectile.attack_id, to_local(projectile.position).round(), projectile.velocity,
			projectile.color, projectile.radius])
	if _has_bow_preview():
		var actions := _player.weapon_actions
		var target := _aim_target.get_visual_anchor() if _valid_lock() else Vector2.INF
		geometry.append([_player.get_visual_anchor(), target, _player.facing, _aim_blocked,
			actions.bow_phase, actions.bow_progress(), actions.entered_perfect, actions.allows_bow_charge()])
	if geometry != _moving_geometry:
		_moving_geometry = geometry
		queue_redraw()


func _draw_distortion() -> void:
	var origin := to_local(_distortion_sector.origin).round()
	var angle: float = _distortion_sector.angle
	var radius: float = _distortion_sector.radius
	var direction := Vector2(_distortion_sector.facing, 0)
	var points := PackedVector2Array([origin])
	for index in range(9):
		points.append((origin + direction.rotated(lerpf(-angle, angle, index / 8.0)) * radius).round())
	points.append(origin)
	draw_polyline(points, BOW_LINE, 1.0)


func _trace(start: Vector2, end: Vector2, color: Color, width := 2.0) -> void:
	var points := PackedVector2Array([to_local(start).round(), to_local(end).round()])
	_store_trace(points, color, width)


func _trace_lightning(start: Vector2, end: Vector2, seed: int) -> void:
	var normal := start.direction_to(end).orthogonal()
	var points := PackedVector2Array([to_local(start).round()])
	for index in range(1, 4):
		var offset := normal * (3.0 if (seed + index) % 2 == 0 else -3.0)
		points.append(to_local(start.lerp(end, index / 4.0) + offset).round())
	points.append(to_local(end).round())
	_store_trace(points, Color(0.71, 0.84, 1.0), 1.0)


func _store_trace(points: PackedVector2Array, color: Color, width: float) -> void:
	_impact_traces.append({"points": points, "color": color, "width": width, "expire": _combat_tick + 5})
	queue_redraw()


func _has_bow_preview() -> bool:
	return is_instance_valid(_player) and _player.get_health() > 0 and _player.get_weapon_id() == WeaponActionsScript.BOW


func _draw_bow() -> void:
	var actions := _player.weapon_actions
	var origin := to_local(_player.get_ranged_origin())
	var target := origin + Vector2(40.0 * _player.facing, 0.0)
	var locked := _valid_lock()
	if locked:
		target = to_local(_aim_target.get_visual_anchor())
	var tint := BOW_DIM if _aim_blocked or not locked else BOW_LINE
	if actions.entered_perfect and not _aim_blocked:
		tint = BOW_GOLD
	draw_dashed_line(origin, target, tint, 1.0, 4.0)
	if locked:
		draw_rect(Rect2(target - Vector2(3, 3), Vector2(6, 6)), tint, false, 1.0)
	if not actions.allows_bow_charge() or actions.bow_phase == WeaponActionsScript.BowPhase.IDLE:
		return
	var bar := (to_local(_player.get_visual_anchor()) + Vector2(-16, -60)) if _player.is_catgirl_sprite_enabled() else (origin + Vector2(-16, -20))
	draw_rect(Rect2(bar, Vector2(32, 4)), Color(0.10, 0.14, 0.18))
	var fill := BOW_GOLD if actions.bow_progress() >= bow_perfect_start and actions.bow_progress() < bow_perfect_end else BOW_LINE
	if actions.bow_phase == WeaponActionsScript.BowPhase.WAIT_RELEASE:
		fill = Color(0.94, 0.36, 0.28)
	draw_rect(Rect2(bar, Vector2(32 * actions.bow_progress(), 3)), fill)
	draw_rect(Rect2(bar + Vector2(32 * bow_perfect_start, 3),
		Vector2(32 * maxf(0.0, bow_perfect_end - bow_perfect_start), 1)), BOW_GOLD)


func _play_perfect_cue() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _cue_player == null:
		const RATE := 22050
		const SAMPLES := 1764
		var pcm := PackedByteArray()
		pcm.resize(2 * SAMPLES)
		for index in SAMPLES:
			var envelope := sin(PI * index / float(SAMPLES - 1))
			var wave := sin(TAU * 880.0 * index / RATE)
			pcm.encode_s16(index * 2, roundi(10000.0 * envelope * wave))
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = RATE
		stream.stereo = false
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
		stream.data = pcm
		_cue_player = AudioStreamPlayer.new()
		_cue_player.stream = stream
		_cue_player.volume_db = linear_to_db(0.5)
		add_child(_cue_player)
	_cue_player.volume_db = linear_to_db(0.5)
	_cue_player.play()


func _overlaps_any_hurtbox(query_box: Rect2, enemy: Enemy) -> bool:
	for hurt_box: Rect2 in enemy.get_hurt_boxes():
		if HitboxResolver.overlaps(query_box, hurt_box):
			return true
	return false
