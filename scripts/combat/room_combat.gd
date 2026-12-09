class_name RoomCombat
extends Node2D

## 角色移动后先结算玩家近战与弹道，再结算敌人接触。
signal contact_damage_dealt(amount: int)
signal enemy_hit(damage: int, direction: int, lethal: bool)
signal enemy_hit_at(damage: int, world_point: Vector2)
signal damage_resolved(attack_id: int, source: Player, target: Enemy, health_lost: int)
signal bow_perfect_cue
signal player_volley_fired(attack_id: int, kind: String, count: int)

const PlayerProjectileScript := preload("res://scripts/combat/player_projectile.gd")
const WeaponActionsScript := preload("res://scripts/combat/weapon_actions.gd")

const SOLID_TERRAIN_MASK := 1
const PLAYER_PROJECTILE_CAPACITY := 8
const BOW_GOLD := Color(1.0, 0.78, 0.26)
const BOW_LINE := Color(0.65, 0.88, 0.98, 0.76)
const BOW_DIM := Color(0.65, 0.88, 0.98, 0.28)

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
var _full_pool_charge := false
var _aim_target: Enemy
var _aim_spawn_serial := -1
var _aim_blocked := false
var _cue_player: AudioStreamPlayer
var _ranged_visible := false


func _ready() -> void:
	_player = get_node_or_null(player_path) as Player
	_wall_query.collision_mask = SOLID_TERRAIN_MASK
	_wall_query.hit_from_inside = true
	_projectile_pool = ObjectPool.new(_create_player_projectile, _ignore_projectile, _ignore_projectile,
		PLAYER_PROJECTILE_CAPACITY, PLAYER_PROJECTILE_CAPACITY, ObjectPool.Overflow.REJECT, false)
	_projectile_pool.prewarm()


func _create_player_projectile() -> PlayerProjectileScript:
	return PlayerProjectileScript.new()


func _ignore_projectile(_projectile: PlayerProjectileScript) -> void:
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
## 每项含 origin、velocity、damage，另可指定 primary、penetration、bounces、lifetime_ticks 和 color。
func request_player_volley(specs: Array, kind := "primary") -> int:
	if specs.is_empty():
		return 0
	var id := _player.weapon_actions.next_attack_id()
	_pending_volleys.append({"id": id, "kind": kind, "specs": specs.duplicate(true)})
	return id


func get_player_projectiles() -> Array[Object]:
	return _projectile_pool.active_items()


func get_player_projectile_stats() -> Dictionary:
	return _projectile_pool.stats()


func clear_player_projectiles() -> void:
	_projectile_pool.clear_active()
	_pending_volleys.clear()
	_full_pool_charge = false
	_aim_target = null
	_aim_spawn_serial = -1
	_aim_blocked = false
	queue_redraw()


func get_bow_preview() -> Dictionary:
	return {"target": _aim_target if _valid_lock() else null,
		"blocked": _aim_blocked, "charge": _player.weapon_actions.bow_progress()}


func _physics_process(delta: float) -> void:
	var simulation := get_parent() as CombatSimulation
	if simulation != null and simulation.is_combat_tick_frozen():
		return
	if not is_instance_valid(_player):
		return

	if _player.get_health() > 0:
		_advance_ranged()
		for enemy in _enemies.duplicate():
			if is_instance_valid(enemy):
				_settle_player_attack(enemy)

	# 本 tick 新弹先按当前空槽统一分配，从下一 tick 开始移动。
	var flying := _projectile_pool.active_items()
	_launch_pending_volleys()
	var targets := _enemies.duplicate()
	for item in flying:
		var projectile := item as PlayerProjectileScript
		if not projectile.advance(delta, targets, _solid_wall_hit, _settle_projectile):
			_projectile_pool.release(projectile)
	var ranged_visible := _projectile_pool.active_count() > 0 or _has_bow_preview()
	if ranged_visible or _ranged_visible:
		queue_redraw()
	_ranged_visible = ranged_visible

	for enemy in _enemies.duplicate():
		if not is_instance_valid(enemy) or not enemy.can_contact_attack():
			continue
		if HitboxResolver.overlaps(_player.get_hurt_box(), enemy.get_contact_box()):
			if _settle_damage(_player, enemy):
				return


func _advance_ranged() -> void:
	var actions := _player.weapon_actions
	var bow := actions.weapon_id == WeaponActionsScript.BOW
	if not bow and actions.weapon_id != WeaponActionsScript.STAFF:
		return
	var input := _player.consume_ranged_input()
	# 设置调参由房间场景提供。动作层只读取当前 tick 的参数。
	actions.bow_charge_ticks = bow_charge_ticks
	actions.bow_perfect_start = bow_perfect_start
	actions.bow_perfect_end = bow_perfect_end
	actions.bow_overload_ticks = bow_overload_ticks
	actions.staff_hold_ticks = staff_hold_ticks
	actions.staff_repeat_ticks = staff_repeat_ticks

	var origin := _player.get_visual_anchor()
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
		_fire_ranged(attack, _aim_target if bow else _find_target(origin), origin)
	if bow and input.attack_released:
		_select_bow_target(origin)


func _fire_ranged(attack: WeaponActionsScript.RangedAttack, target: Enemy, origin: Vector2) -> void:
	var direction := Vector2(float(_player.facing), 0)
	if is_instance_valid(target):
		var offset := target.get_visual_anchor() - origin
		if not offset.is_zero_approx():
			direction = offset.normalized()
	var color := BOW_GOLD if attack.kind == "perfect" else Color(0.67, 0.91, 1.0)
	request_player_volley([{"origin": origin, "velocity": direction * attack.speed,
		"damage": float(_player.get_attack_damage()) * attack.damage_scale,
		"penetration": attack.penetration, "color": color}], attack.kind)



func _valid_lock() -> bool:
	return is_instance_valid(_aim_target) and _aim_target.spawn_serial == _aim_spawn_serial \
		and _aim_target.is_targetable() and _enemies.has(_aim_target)


func _select_bow_target(origin: Vector2) -> void:
	_aim_target = _find_target(origin)
	_aim_blocked = false
	_aim_spawn_serial = _aim_target.spawn_serial if _aim_target != null else -1


func _find_target(origin: Vector2) -> Enemy:
	var nearest: Enemy
	var nearest_distance := INF
	for enemy in _enemies:
		if not is_instance_valid(enemy) or not enemy.is_targetable():
			continue
		var point := enemy.get_visual_anchor()
		var offset := point - origin
		var distance := offset.length_squared()
		if distance > nearest_distance:
			continue
		if distance == nearest_distance and nearest != null and enemy.spawn_serial >= nearest.spawn_serial:
			continue
		if _player.aim_mode != TouchSettings.OMNI and distance > 0.0:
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
			count += 1
			remaining -= 1
		if count > 0:
			player_volley_fired.emit(volley["id"], volley["kind"], count)


func _settle_player_attack(enemy: Enemy) -> void:
	if not _player.has_attack_box() or not enemy.is_targetable() or _player.is_attack_target_resolved(enemy):
		return
	if not HitboxResolver.overlaps(_player.get_attack_box(), enemy.get_hurt_box()):
		return
	_apply_damage(enemy, _player.weapon_actions.melee_attack_id, _player.get_attack_damage(),
		_player.get_visual_anchor(), true)


func _settle_projectile(enemy: Enemy, projectile: PlayerProjectileScript, source: Vector2) -> bool:
	return _apply_damage(enemy, projectile.attack_id, projectile.damage, source)


func _apply_damage(enemy: Enemy, attack_id: int, damage: int, source: Vector2, melee := false) -> bool:
	if _player.roll_crit():
		damage = maxi(1, roundi(float(damage) * Player.CRIT_DAMAGE_MULTIPLIER))
	var health_before := enemy.get_health()
	if not enemy.take_damage(damage, source):
		return false
	if melee:
		_player.register_attack_target(enemy)
	_hit_count += 1
	var health_lost := health_before - enemy.get_health()
	var lethal := not enemy.is_targetable()
	var world_point := enemy.get_visual_anchor()
	enemy_hit.emit(damage, enemy.get_knockback_direction(), lethal)
	enemy_hit_at.emit(damage, world_point)
	damage_resolved.emit(attack_id, _player, enemy, health_lost)
	return true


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
		draw_line(point, point - projectile.velocity.normalized() * 5.0, projectile.color, 2.0)
		draw_rect(Rect2(point - Vector2.ONE, Vector2(3.0, 3.0)), projectile.color)
	if _has_bow_preview():
		_draw_bow()


func _has_bow_preview() -> bool:
	return is_instance_valid(_player) and _player.get_health() > 0 and _player.get_weapon_id() == WeaponActionsScript.BOW


func _draw_bow() -> void:
	var actions := _player.weapon_actions
	var origin := to_local(_player.get_visual_anchor())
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
	if actions.bow_phase == WeaponActionsScript.BowPhase.IDLE:
		return
	var bar := origin + Vector2(-16, -20)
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
		add_child(_cue_player)
	_cue_player.play()
