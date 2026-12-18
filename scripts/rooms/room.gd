class_name BattleRoom
extends CombatSimulation

## 房间持有当前敌人。刷怪点负责重生的位置和倒计时。

## 节点模式下胜负各自只发一次，且同一场只会出现其中之一。
signal battle_won
signal battle_lost
signal wave_spawned(enemies: Array[Enemy], robot_boss: bool)

const WeaponActionsScript := preload("res://scripts/combat/weapon_actions.gd")
const RobotBossEncounter := preload("res://scripts/rooms/robot_boss_encounter.gd")

const ENEMY_SCENE := preload("res://scenes/actors/enemy.tscn")
const ENEMY_INITIAL_CAPACITY := 8
const ENEMY_POOL_LIMIT := 16
## 敌方弹道同屏硬上限：初始与上限都固定 8，不允许增长，溢出直接拒绝。
const PROJECTILE_SCENE := preload("res://scenes/combat/enemy_projectile.tscn")
const PROJECTILE_POOL_CAPACITY := 8
## 房间地面顶面；弹道越过后立即归还对象池。
const PROJECTILE_FLOOR_Y := 164.0
## 多怪波次错开出生 X，避免两只敌人重叠贴脸。
const WAVE_SPAWN_GAP := 80.0
const ROBOT_SPAWN_MIN_X := 48.0
const ROBOT_SPAWN_PLAYER_CLEARANCE := 96.0
const ROBOT_SPAWN_FALLBACK_DISTANCE := 120.0


class PoolParameters extends FeelParameters:
	var _pool_ranges: Dictionary = {}
	var _pool_defaults: Dictionary = {}

	func register_pool(name: String, initial: int, limit: int, growth: int, minimum := 0) -> void:
		var capacity_key := "pool.%s.initial_capacity" % name
		var growth_key := "pool.%s.allow_growth" % name
		register(capacity_key, initial)
		register(growth_key, growth)
		_pool_ranges[capacity_key] = Vector2i(minimum, limit)
		_pool_ranges[growth_key] = Vector2i(0, 1)
		_pool_defaults[capacity_key] = initial
		_pool_defaults[growth_key] = growth

	func restore(candidate: Dictionary) -> bool:
		var has_pool_fields := false
		for key: String in _pool_ranges:
			if candidate.has(key):
				has_pool_fields = true
				break
		if not has_pool_fields:
			# 旧预设没有任何池字段，按当时的默认配置重放。
			candidate = candidate.duplicate()
			candidate.merge(_pool_defaults)
		for key: String in _pool_ranges:
			var value: Variant = candidate.get(key)
			var bounds: Vector2i = _pool_ranges[key]
			if not (value is int or value is float) or value < bounds.x or value > bounds.y:
				return false
		return super.restore(candidate)

## 世界坐标缩放倍率：默认 1.0（传统 room_01.tscn，zoom=2），2.0 对应 ADR-0008（room_01_scale2x.tscn，zoom=1）。
@export var world_scale: float = 1.0

@onready var _spawn_point: EnemySpawnPoint = $EnemySpawn
@onready var _player_spawn: Marker2D = $SpawnPoint
@onready var _player: Player = $Player
@onready var _camera: FollowCamera = $Camera
@onready var _enemies: Node2D = $Enemies
@onready var _projectiles: Node2D = $Projectiles
@onready var _combat: RoomCombat = $RoomCombat
@onready var _feedback: HitFeedback = $HitFeedback

@onready var _idle_enemies: Node2D = $IdleEnemies
@onready var _theme_decor: Node2D = $ThemeDecor
@onready var _running_process_mode := process_mode
var parameters := PoolParameters.new()
var panel: FeelPanel
var _enemy_pool: ObjectPool
var _projectile_pool: ObjectPool
## 当前在场敌人；胜利条件以整个数组清空为准。
var _active_enemies: Array[Enemy] = []
var _next_spawn_serial := 0
## 节点模式波次配置；run controller 在入树前写入，_ready 再按配置出生。
var _wave_kinds: Array[String] = []
var _wave_spawn_x: Array[float] = []
## 与波次槽位一一对应的实例外观 / 参数配置；空字典表示该槽位走 KIND 默认。
var _wave_profiles: Array[Dictionary] = []
## 当前场景主题：只切换视觉，地板/墙体/平台的碰撞布局固定不变。
var _theme_id := RoomTheme.DEFAULT
var _player_defeated: bool = false
var _reset_queued: bool = false
var _debug_paused := false
var _debug_steps := 0
var _node_mode := false
var _battle_resolved := false
var _battle_lost_pending := false
var _robot_boss_configured := false
var _robot_boss: RobotBossEncounter


func _enter_tree() -> void:
	# 先为整个 tick 锁定推进权，再让角色、战斗协调和镜头处理。
	process_physics_priority = -1
	get_tree().physics_frame.connect(_begin_debug_step)
	var combat := $RoomCombat as RoomCombat
	if not combat.enemy_hit.is_connected(_on_enemy_hit_for_hit_stop):
		combat.enemy_hit.connect(_on_enemy_hit_for_hit_stop)
		combat.contact_damage_dealt.connect(_on_contact_for_hit_stop)
	var player := $Player as Player
	if not player.health_depleted.is_connected(_on_player_health_depleted):
		player.health_depleted.connect(_on_player_health_depleted)


func _exit_tree() -> void:
	if is_instance_valid(_player):
		_player.clear_barrier()
	get_tree().physics_frame.disconnect(_begin_debug_step)


func is_debug_paused() -> bool:
	return _debug_paused


func _unhandled_input(event: InputEvent) -> void:
	if _node_mode or is_equal_approx(world_scale, 1.0):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_W and _player != null and _player.is_catgirl_sprite_enabled():
			_player.cycle_weapon()
			get_viewport().set_input_as_handled()


func pause_or_step() -> void:
	if _debug_paused:
		_debug_steps += 1
	else:
		_debug_paused = true
		process_mode = PROCESS_MODE_DISABLED


func resume_debug_run() -> void:
	_debug_paused = false
	_debug_steps = 0
	if not _reset_queued:
		process_mode = _running_process_mode


func _begin_debug_step() -> void:
	if _debug_steps == 0 or _reset_queued:
		return
	# physics_frame 在节点回调之前发出，deferred 在整批回调之后执行。
	# 碰撞体留在物理空间，物理服务器仍按引擎原顺序结算。
	process_mode = _running_process_mode
	_end_debug_step.call_deferred()


func _end_debug_step() -> void:
	if _debug_paused:
		process_mode = PROCESS_MODE_DISABLED


func _physics_process(delta: float) -> void:
	# 手动重置可能在 physics_frame 中取消本次推进，实际开始时才扣一步。
	if _debug_paused:
		_debug_steps -= 1
	super._physics_process(delta)
	if _player_defeated and get_hit_stop_remaining_ticks() == 0:
		_finish_player_defeat()
	if _robot_boss != null and _robot_boss.get_segments() > 0 \
			and not _battle_resolved and not _reset_queued \
			and not is_combat_tick_frozen() and _active_enemies.is_empty():
		# 出生点或池配额暂未满足时，保留该段并在下一战斗 tick 重试。
		_spawn_robot_batch()


func _on_enemy_hit_for_hit_stop(_damage: int, _direction: int, lethal: bool) -> void:
	if _player.get_weapon_id() == WeaponActionsScript.DUAL_BLADES:
		request_hit_stop(HitStopTable.Level.LIGHT)
	else:
		request_hit_stop(HitStopTable.Level.HEAVY if lethal else HitStopTable.Level.MEDIUM)


func _on_contact_for_hit_stop(_damage: int) -> void:
	if not _player_defeated:
		request_hit_stop(HitStopTable.Level.LIGHT)


func _on_player_health_depleted() -> void:
	_player.clear_barrier()
	if _node_mode:
		if _battle_resolved:
			return
		_battle_resolved = true
		_battle_lost_pending = true
	_player_defeated = true
	request_hit_stop(HitStopTable.Level.HEAVY)
	if get_hit_stop_remaining_ticks() == 0:
		_finish_player_defeat()


func _finish_player_defeat() -> void:
	if not _node_mode:
		_queue_room_reset()
	elif _battle_lost_pending:
		_battle_lost_pending = false
		battle_lost.emit()


func set_node_mode(enabled: bool) -> void:
	_node_mode = enabled


func is_node_mode() -> bool:
	return _node_mode


## 进入下一节点前清空胜负守卫，参数与对象池保持不变。
func reset_battle_state() -> void:
	_player.clear_barrier()
	_battle_resolved = false
	_battle_lost_pending = false
	_player_defeated = false


## 停止旧房间推进，在帧尾原地复位，也可从暂停状态请求。
## 同一批重复请求只执行一次，场景树的暂停状态由调用方持有。
func request_room_reset() -> void:
	if not is_inside_tree():
		return
	process_mode = PROCESS_MODE_DISABLED
	_queue_room_reset()


## 自动死亡重置只排队，最后一个冻结 tick 仍会采样输入。
func _queue_room_reset() -> void:
	if _reset_queued or not is_inside_tree():
		return
	_reset_queued = true
	_apply_room_reset.call_deferred()


func _apply_room_reset() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		_reset_queued = false
		return
	_player_defeated = false
	cancel_hit_stop()
	_combat_tick_frozen = false
	clear_pools()
	if _node_mode:
		reset_battle_state()
	_player.reset_for_room(_player_spawn.global_position)
	if _robot_boss_configured:
		_start_robot_boss()
	elif _node_mode:
		_spawn_wave(_wave_kinds, _wave_spawn_x, _wave_profiles)
	else:
		_spawn_enemy()
	_camera.reset_for_room()
	$HitboxOverlay.refresh()
	_reset_queued = false
	if not _debug_paused:
		process_mode = _running_process_mode


func _ready() -> void:
	_bind_parameters()
	_apply_room_theme()
	_enemy_pool = ObjectPool.new(_create_enemy, _reset_enemy, _park_enemy,
			parameters.read("pool.enemy.initial_capacity"), ENEMY_POOL_LIMIT,
			ObjectPool.Overflow.REJECT, parameters.read("pool.enemy.allow_growth") == 1, _discard_enemy)
	_enemy_pool.prewarm()
	if not is_equal_approx(world_scale, 1.0):
		WorldScale2x.apply_to_room(self, world_scale)
	_projectile_pool = ObjectPool.new(_create_projectile, _reset_projectile, _park_projectile,
			PROJECTILE_POOL_CAPACITY, PROJECTILE_POOL_CAPACITY,
			ObjectPool.Overflow.REJECT, false, _discard_projectile)
	_projectile_pool.prewarm()
	parameters.changed.connect(_configure_pools)
	_spawn_point.spawn_requested.connect(_spawn_enemy)
	if _robot_boss_configured:
		_start_robot_boss()
	elif _node_mode and not _wave_kinds.is_empty():
		_spawn_wave(_wave_kinds, _wave_spawn_x, _wave_profiles)
	else:
		_spawn_enemy()
	_setup_feel_panel()


func _setup_feel_panel() -> void:
	panel = FeelPanel.new()
	panel.name = "FeelPanel"
	panel.process_mode = PROCESS_MODE_ALWAYS
	add_child(panel)
	panel.setup(self, $TouchControls, $HitboxOverlay)


func _bind_parameters() -> void:
	_player.bind_parameters(parameters)
	_spawn_point.bind_parameters(parameters)
	$Camera.bind_parameters(parameters)
	hit_stop_table.bind_parameters(parameters)
	parameters.register("spawn.x", _spawn_point.position.x)
	parameters.register("spawn.y", _spawn_point.position.y)
	parameters.changed.connect(_update_spawn_position)
	parameters.register_pool("hit_burst", HitFeedback.BURST_LIMIT, HitFeedback.BURST_LIMIT, 0)
	parameters.register_pool("damage_number", HitFeedback.NUMBER_LIMIT, HitFeedback.NUMBER_LIMIT, 0)
	parameters.register_pool("enemy", ENEMY_INITIAL_CAPACITY, ENEMY_POOL_LIMIT, 1, 1)


func _update_spawn_position(previous: Dictionary) -> void:
	if previous["spawn.x"] != parameters.read("spawn.x") or previous["spawn.y"] != parameters.read("spawn.y"):
		_spawn_point.position = Vector2(parameters.read("spawn.x"), parameters.read("spawn.y"))


func _configure_pools(_previous: Dictionary) -> void:
	_enemy_pool.reconfigure(parameters.read("pool.enemy.initial_capacity"),
			parameters.read("pool.enemy.allow_growth") == 1)
	_feedback.configure_pools(parameters)


func get_enemy() -> Enemy:
	for enemy in _active_enemies:
		if is_instance_valid(enemy):
			return enemy
	return null


## 返回当前在场敌人的副本；调用方修改数组不会影响房间状态。
func get_enemies() -> Array[Enemy]:
	return _active_enemies.duplicate()


func get_enemy_kinds() -> Array[String]:
	var kinds: Array[String] = []
	for enemy in _active_enemies:
		if is_instance_valid(enemy):
			kinds.append(enemy.get_kind())
	return kinds


func get_player() -> Player:
	return _player


## 分层策略只描述本次进战，特殊遭遇通过各自的装配函数接管。
static func prepare_battle(plan: Dictionary) -> Dictionary:
	var art := ArtCatalog.read_catalog()
	if art.is_empty() or not art.themes.has(plan.get("theme")):
		push_warning("进战主题未登记：%s" % plan.get("theme"))
		return {}
	var profiles: Array = plan.get("profiles", []).duplicate(true)
	if plan.has("rig_id"):
		if not art.bosses.has(plan.rig_id):
			push_warning("data/art_spec.json 未登记 boss_prototypes.rig_id [%s]" % plan.rig_id)
			return {}
		if profiles.is_empty():
			profiles.append({})
		profiles[0]["modular_rig_meta"] = "res://" + str(art.bosses[plan.rig_id].meta_json)
	for profile: Variant in profiles:
		var error := EnemyProfile.validate(profile)
		if not error.is_empty():
			push_warning("进战配置无效：" + error)
			return {}
	var prepared := plan.duplicate(true)
	prepared["profiles"] = profiles
	return prepared


func configure_battle(plan: Dictionary) -> bool:
	var prepared := prepare_battle(plan)
	if prepared.is_empty():
		return false
	apply_battle(prepared)
	return true


func apply_battle(plan: Dictionary) -> void:
	configure_scene_theme(plan.theme)
	if plan.has("configure"):
		plan.configure.call(self)
	else:
		configure_wave(plan.get("kinds", [Enemy.KIND_CHASER]), [], plan.profiles)


## run controller 在入树前配置本场波次；入树后调用会立即替换当前敌人。
##
## `profiles` 与 `kinds` 槽位对齐：每个槽位可带一份 `EnemyProfile` 结构的实例
## 外观 / 参数配置，空字典或缺失的槽位走 KIND 默认。对象池借还与复位会清空
## 上一场的实例配置，因此同一节点不会串用外观或参数。
## 显式出生 X 使用 1× 房间坐标，进场时按 world_scale 换算。
func configure_wave(kinds: Array, spawn_xs: Array = [], profiles: Array = []) -> void:
	if _robot_boss_configured:
		_robot_boss_configured = false
		if is_node_ready():
			clear_pools()
	_wave_kinds.clear()
	for kind: Variant in kinds:
		_wave_kinds.append(str(kind))
	_wave_spawn_x.clear()
	for x: Variant in spawn_xs:
		if x is int or x is float:
			_wave_spawn_x.append(float(x))
	_wave_profiles.clear()
	for profile: Variant in profiles:
		if profile is Dictionary:
			_wave_profiles.append(profile.duplicate(true))
		else:
			_wave_profiles.append({})
	if not is_node_ready():
		return
	if _node_mode:
		_spawn_wave(_wave_kinds, _wave_spawn_x, _wave_profiles)


## RunController 在入树前指定该遭遇。调试复位沿用同一配置重新开始。
func configure_robot_boss() -> void:
	_robot_boss_configured = true
	if is_node_ready():
		clear_pools()
		reset_battle_state()
		_start_robot_boss()


func _start_robot_boss() -> void:
	_robot_boss = RobotBossEncounter.new()
	_robot_boss.name = "RobotBossEncounter"
	_robot_boss.position = RobotBossEncounter.POSITION * world_scale
	_robot_boss.scale = Vector2.ONE * world_scale
	add_child(_robot_boss)
	_spawn_robot_batch()


func _spawn_robot_batch() -> void:
	var roles := _robot_boss.get_batch_roles()
	var gap := WAVE_SPAWN_GAP * world_scale
	var clearance := ROBOT_SPAWN_PLAYER_CLEARANCE * world_scale
	var default_anchor := _spawn_point.global_position.x - 40.0 * world_scale
	var min_anchor := to_global(Vector2(ROBOT_SPAWN_MIN_X * world_scale, 0.0)).x + (roles.size() - 1) * gap
	if default_anchor < min_anchor:
		return
	var anchor := default_anchor
	var player_x := _player.global_position.x
	for index in roles.size():
		var spawn_x := default_anchor - index * gap
		if absf(spawn_x - player_x) < clearance:
			# 整批移到玩家左侧，保留召唤物之间的间距。
			anchor = clampf(player_x - ROBOT_SPAWN_FALLBACK_DISTANCE * world_scale, min_anchor, default_anchor)
			if player_x - anchor < clearance:
				return
			break
	for index in roles.size():
		var role: String = roles[index]
		var spawn_x := anchor - index * gap
		_acquire_enemy(EnemyWaveCatalog.kind_for_role(role), spawn_x,
			RobotBossEncounter.summon_profile(role))
	wave_spawned.emit(get_enemies(), true)


func _on_summon_health_changed(health: int, _max_health: int) -> void:
	if health > 0 or _robot_boss == null or _battle_resolved:
		return
	for summon in _active_enemies:
		if summon.is_targetable():
			return
	_robot_boss.lose_segment()
	_projectile_pool.clear_active()


func _finish_robot_summon_fade(enemy: Enemy, encounter: RobotBossEncounter) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or _reset_queued \
			or encounter != _robot_boss or not _active_enemies.has(enemy):
		return
	_release_enemy(enemy)
	if _active_enemies.is_empty() and encounter.get_segments() == 0 and not _battle_resolved:
		_remove_robot_boss()
		_resolve_battle_win()


func _remove_robot_boss() -> void:
	if _robot_boss == null:
		return
	remove_child(_robot_boss)
	_robot_boss.queue_free()
	_robot_boss = null


## 切换本场场景主题（二层 `route.variant` 绑定）。只改视觉节点与装饰，
## 碰撞体、位置与尺寸保持房间场景里的原始布局。
func configure_scene_theme(theme_id: String) -> void:
	_theme_id = RoomTheme.normalize(theme_id)
	if is_node_ready():
		_apply_room_theme()


func get_theme_id() -> String:
	return _theme_id


## 供测试与调试观察的真实视觉状态：节点颜色 + 装饰矩形，全部来自已应用的主题。
func get_theme_snapshot() -> Dictionary:
	var snapshot := RoomTheme.colors(_theme_id)
	snapshot["theme_id"] = _theme_id
	snapshot["background"] = ($Background as ColorRect).color
	snapshot["floor"] = ($Floor/Visual as ColorRect).color
	snapshot["wall"] = ($WallLeft/Visual as ColorRect).color
	snapshot["platform"] = ($Platform/Visual as ColorRect).color
	var decor: Array = []
	for child in _theme_decor.get_children():
		var rect := child as ColorRect
		if rect == null:
			continue
		decor.append({
			"rect": Rect2(rect.position, rect.size),
			"color": rect.color,
		})
	snapshot["decor"] = decor
	return snapshot


func get_theme_decor_count() -> int:
	return _theme_decor.get_child_count() if _theme_decor != null else 0


func _apply_room_theme() -> void:
	var theme := RoomTheme.snapshot(_theme_id)
	if theme.is_empty():
		push_warning("无法装配房间主题：" + _theme_id)
		return
	($Background as ColorRect).color = theme["background"]
	($Floor/Visual as ColorRect).color = theme["floor"]
	($WallLeft/Visual as ColorRect).color = theme["wall"]
	($WallRight/Visual as ColorRect).color = theme["wall"]
	($Platform/Visual as ColorRect).color = theme["platform"]
	if _theme_decor == null:
		return
	for child in _theme_decor.get_children():
		_theme_decor.remove_child(child)
		child.queue_free()
	for entry: Dictionary in theme["decor"]:
		var rect: Rect2 = entry["rect"]
		var decor := ColorRect.new()
		decor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		decor.position = rect.position * world_scale
		decor.size = rect.size * world_scale
		decor.color = entry["color"]
		_theme_decor.add_child(decor)
	RoomTheme.apply_art(self, _theme_id)


## 训练房与未配置波次的节点模式保持旧单怪出生。
func _spawn_enemy() -> void:
	if _robot_boss_configured or not _active_enemies.is_empty():
		return
	if _acquire_enemy(Enemy.KIND_CHASER, _spawn_point.global_position.x) == null:
		_spawn_point.retry_respawn()


func _spawn_wave(
	kinds: Array[String], spawn_xs: Array[float], profiles: Array[Dictionary] = []
) -> void:
	_clear_active_enemies()
	if kinds.is_empty():
		return
	var base_x := _spawn_point.global_position.x
	for index in kinds.size():
		var spawn_x := base_x - float(index) * WAVE_SPAWN_GAP * world_scale
		if index < spawn_xs.size():
			spawn_x = to_global(Vector2(spawn_xs[index] * world_scale, 0.0)).x
		var profile: Dictionary = profiles[index] if index < profiles.size() else {}
		_acquire_enemy(kinds[index], spawn_x, profile)
	wave_spawned.emit(get_enemies(), false)


func _acquire_enemy(kind: String, spawn_x: float, profile: Dictionary = {}) -> Enemy:
	var enemy := _enemy_pool.acquire() as Enemy
	if enemy == null:
		return null
	_next_spawn_serial += 1
	enemy.spawn_serial = _next_spawn_serial
	_active_enemies.append(enemy)
	if enemy.get_parent() == _idle_enemies:
		_idle_enemies.remove_child(enemy)
	elif enemy.get_parent() != null and enemy.get_parent() != _enemies:
		enemy.get_parent().remove_child(enemy)
	enemy.disable_mode = CollisionObject2D.DISABLE_MODE_KEEP_ACTIVE
	if enemy.get_parent() != _enemies:
		_enemies.add_child(enemy)
	enemy.position = _enemies.to_local(
		Vector2(spawn_x, _spawn_point.global_position.y)
	)
	enemy.set_kind(kind)
	# set_kind 已清空上一场的实例配置；这里只叠加本槽位的配置。
	if not profile.is_empty() and not enemy.apply_profile(profile):
		push_warning("波次 %d 的实例配置被拒绝，按 KIND 默认出生。" % _next_spawn_serial)
	if _robot_boss != null:
		enemy.health_changed.connect(_on_summon_health_changed)
	_sync_combat_enemies()
	return enemy


func _reset_enemy(enemy: Enemy) -> void:
	enemy.position = _enemies.to_local(_spawn_point.global_position)
	enemy.set_target(_player)
	enemy.on_death_fade_finished = _on_enemy_fade_finished.bind(enemy)
	enemy.reset_for_spawn()
	if not enemy.projectile_requested.is_connected(_on_enemy_projectile_requested):
		enemy.projectile_requested.connect(_on_enemy_projectile_requested)


func _create_enemy() -> Enemy:
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	enemy.bind_parameters(parameters)
	if not is_equal_approx(world_scale, 1.0):
		enemy.set_world_scale(world_scale)
	return enemy


func _discard_enemy(enemy: Enemy) -> void:
	enemy.free()


func _park_enemy(enemy: Enemy) -> void:
	if enemy.health_changed.is_connected(_on_summon_health_changed):
		enemy.health_changed.disconnect(_on_summon_health_changed)
	if enemy.get_parent() == _enemies:
		_enemies.remove_child(enemy)
	enemy.set_target(null)
	enemy.clear_modular_rig()
	enemy.on_death_fade_finished = Callable()
	enemy.disable_mode = CollisionObject2D.DISABLE_MODE_REMOVE
	_idle_enemies.add_child(enemy)


func _release_enemy(enemy: Enemy) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	_active_enemies.erase(enemy)
	if _player != null and is_instance_valid(_player):
		_player.forget_attack_target(enemy)
	_sync_combat_enemies()
	_enemy_pool.release(enemy)


func _clear_active_enemies() -> void:
	for enemy in _active_enemies.duplicate():
		_release_enemy(enemy)
	_sync_combat_enemies()


func _sync_combat_enemies() -> void:
	if _combat != null and is_instance_valid(_combat):
		_combat.set_enemies(_active_enemies)


func _on_enemy_fade_finished(enemy: Enemy = null) -> void:
	if _robot_boss != null:
		# 先完成本 tick 的接触与敌弹判定，若玩家同帧阵亡，由败北守卫抢先结算。
		if enemy != null:
			_finish_robot_summon_fade.call_deferred(enemy, _robot_boss)
		return
	if enemy == null:
		# 兼容既有测试直接调用无参回调：先归还所有已不可受击的敌人。
		for candidate in _active_enemies.duplicate():
			if not candidate.is_targetable():
				_release_enemy(candidate)
	else:
		_release_enemy(enemy)
	if _node_mode:
		if _active_enemies.is_empty():
			_resolve_battle_win()
		return
	_spawn_point.schedule_respawn()


func _resolve_battle_win() -> void:
	if _battle_resolved:
		return
	_battle_resolved = true
	_player.clear_barrier()
	_combat.clear_player_projectiles()
	battle_won.emit()


func respawn_enemy_now() -> void:
	if _robot_boss_configured:
		request_room_reset()
		return
	_spawn_point.cancel_respawn()
	_clear_active_enemies()
	_spawn_enemy()


func _on_enemy_projectile_requested(
	origin: Vector2, velocity: Vector2, damage: int, size: Vector2
) -> void:
	var projectile := _projectile_pool.acquire() as EnemyProjectile
	if projectile == null:
		return
	projectile.activate(origin, velocity, damage, size)


## 由 RoomCombat 在清弹、碰伤或越界后归还对象池。
func release_enemy_projectile(projectile: EnemyProjectile) -> void:
	_projectile_pool.release(projectile)


func get_active_projectile_count() -> int:
	return _projectile_pool.active_count()


func get_active_projectiles() -> Array:
	return _projectile_pool.active_items()


## 敌方弹道的场地边界：左右墙内沿用敌人边界，下沿到地面顶面。
func get_projectile_bounds() -> Rect2:
	var min_x := float(parameters.read("enemy.field_min_x"))
	var max_x := float(parameters.read("enemy.field_max_x"))
	return Rect2(min_x, 0.0, maxi(max_x - min_x, 0.0), PROJECTILE_FLOOR_Y * world_scale)


func _create_projectile() -> EnemyProjectile:
	var projectile := PROJECTILE_SCENE.instantiate() as EnemyProjectile
	_projectiles.add_child(projectile)
	return projectile


func _reset_projectile(projectile: EnemyProjectile) -> void:
	projectile.deactivate()


func _park_projectile(projectile: EnemyProjectile) -> void:
	projectile.deactivate()


func _discard_projectile(projectile: EnemyProjectile) -> void:
	projectile.free()


func get_pool_stats() -> Dictionary:
	var result: Dictionary = $HitFeedback.pool_stats()
	result["enemy"] = _enemy_pool.stats()
	result["enemy_projectile"] = _projectile_pool.stats()
	result["player_projectile"] = _combat.get_player_projectile_stats()
	return result


func clear_pools() -> void:
	_player.clear_barrier()
	_spawn_point.cancel_respawn()
	_remove_robot_boss()
	$HitFeedback.clear_active()
	_clear_active_enemies()
	_projectile_pool.clear_active()
	_combat.clear_player_projectiles()
