class_name BattleRoom
extends CombatSimulation

## 房间持有当前敌人。刷怪点负责重生的位置和倒计时。

## 节点模式下胜负各自只发一次，且同一场只会出现其中之一。
signal battle_won
signal battle_lost

const ENEMY_SCENE := preload("res://scenes/actors/enemy.tscn")
const ENEMY_INITIAL_CAPACITY := 8
const ENEMY_POOL_LIMIT := 16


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

@onready var _spawn_point: EnemySpawnPoint = $EnemySpawn
@onready var _player_spawn: Marker2D = $SpawnPoint
@onready var _player: Player = $Player
@onready var _camera: FollowCamera = $Camera
@onready var _enemies: Node2D = $Enemies
@onready var _combat: RoomCombat = $RoomCombat
@onready var _feedback: HitFeedback = $HitFeedback

@onready var _idle_enemies: Node2D = $IdleEnemies
@onready var _running_process_mode := process_mode
var parameters := PoolParameters.new()
var panel: FeelPanel
var _enemy_pool: ObjectPool
var _enemy: Enemy
var _player_defeated: bool = false
var _reset_queued: bool = false
var _debug_paused := false
var _debug_steps := 0
var _node_mode := false
var _battle_resolved := false
var _battle_lost_pending := false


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
	get_tree().physics_frame.disconnect(_begin_debug_step)


func is_debug_paused() -> bool:
	return _debug_paused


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


func _on_enemy_hit_for_hit_stop(_damage: int, _direction: int, lethal: bool) -> void:
	request_hit_stop(HitStopTable.Level.HEAVY if lethal else HitStopTable.Level.MEDIUM)


func _on_contact_for_hit_stop(_damage: int) -> void:
	if not _player_defeated:
		request_hit_stop(HitStopTable.Level.LIGHT)


func _on_player_health_depleted() -> void:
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
	_spawn_enemy()
	_camera.reset_for_room()
	_player.reset_for_room(_player_spawn.global_position)
	$HitboxOverlay.refresh()
	_reset_queued = false
	if not _debug_paused:
		process_mode = _running_process_mode


func _ready() -> void:
	_bind_parameters()
	_enemy_pool = ObjectPool.new(_create_enemy, _reset_enemy, _park_enemy,
			parameters.read("pool.enemy.initial_capacity"), ENEMY_POOL_LIMIT,
			ObjectPool.Overflow.REJECT, parameters.read("pool.enemy.allow_growth") == 1, _discard_enemy)
	_enemy_pool.prewarm()
	parameters.changed.connect(_configure_pools)
	_spawn_point.spawn_requested.connect(_spawn_enemy)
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
	return _enemy


func get_player() -> Player:
	return _player


func _spawn_enemy() -> void:
	if is_instance_valid(_enemy):
		return
	_enemy = _enemy_pool.acquire() as Enemy
	if _enemy == null:
		_spawn_point.retry_respawn()
		return
	_idle_enemies.remove_child(_enemy)
	_enemy.disable_mode = CollisionObject2D.DISABLE_MODE_KEEP_ACTIVE
	_enemies.add_child(_enemy)
	_combat.setup(_player, _enemy)


func _reset_enemy(enemy: Enemy) -> void:
	enemy.position = _enemies.to_local(_spawn_point.global_position)
	enemy.set_target(_player)
	enemy.on_death_fade_finished = _on_enemy_fade_finished
	enemy.reset_for_spawn()


func _create_enemy() -> Enemy:
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	enemy.bind_parameters(parameters)
	return enemy


func _discard_enemy(enemy: Enemy) -> void:
	enemy.free()


func _park_enemy(enemy: Enemy) -> void:
	if enemy.get_parent() == _enemies:
		_enemies.remove_child(enemy)
	enemy.set_target(null)
	enemy.on_death_fade_finished = Callable()
	enemy.disable_mode = CollisionObject2D.DISABLE_MODE_REMOVE
	_idle_enemies.add_child(enemy)


func _release_enemy() -> void:
	var retired := _enemy
	_enemy = null
	_combat.setup(_player, null)
	_player.forget_attack_target(retired)
	_enemy_pool.release(retired)


func _on_enemy_fade_finished() -> void:
	if not _node_mode:
		_release_enemy()
		_spawn_point.schedule_respawn()
		return
	if is_instance_valid(_enemy):
		_release_enemy()
	if _battle_resolved:
		return
	_battle_resolved = true
	battle_won.emit()


func respawn_enemy_now() -> void:
	_spawn_point.cancel_respawn()
	if is_instance_valid(_enemy):
		_release_enemy()
	_spawn_enemy()


func get_pool_stats() -> Dictionary:
	var result: Dictionary = $HitFeedback.pool_stats()
	result["enemy"] = _enemy_pool.stats()
	return result


func clear_pools() -> void:
	_spawn_point.cancel_respawn()
	$HitFeedback.clear_active()
	if _enemy != null:
		_release_enemy()
