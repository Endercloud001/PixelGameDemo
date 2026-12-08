extends GdUnitTestSuite

## 阶段 2 T6（#45）首层战斗闭环：多怪对象池、敌方弹道池、远程植物、
## 精英预警冲撞与嵌合体 Boss 的全时段可受击/二阶段节奏。
##
## 只通过房间真实物理 tick 与外部可观察状态断言：敌人种类/生命/接触伤害、
## 行为状态、弹道池统计与玩家生命，不耦合内部计时器实现。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0
const ENEMY_GROUND_Y := 154.0
const ANTICIPATION_TICKS := LongswordSlash.DEFAULT_ANTICIPATION_TICKS


## 房间是父节点，探针挂在房间下且优先级最高，等一个完整物理 tick 结束。
class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: BattleRoom
var _player: Player
var _probe: PhysicsProbe
var _wins: int


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene() as BattleRoom
	_player = _room.get_player()
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 10
	_room.add_child(_probe)
	_wins = 0
	_room.battle_won.connect(func() -> void: _wins += 1)
	_room.parameters.edit("enemy.death_fade_ticks", 2)


func after_test() -> void:
	Input.action_release("jump")
	_probe = null
	_player = null
	_room = null
	_runner = null


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _neutral() -> ActionState:
	return ActionState.of_axis(0.0)


func _attack() -> ActionState:
	var state := ActionState.of_axis(0.0)
	state.attack_pressed = true
	return state


func _drive(frames: Array[ActionState]) -> void:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)


## 在真实物理 tick 中驱动一次冲撞：记录先追击、预警、冲撞，并在命中时返回伤害与命中距离。
## 命中必须发生在停止距离边界之内，证明冲撞没有卡在远端或越过边界不触发。
func _await_charge_contact(enemy: Enemy, max_ticks: int) -> Dictionary:
	var saw_chase := false
	var saw_windup := false
	var saw_charge := false
	for i in max_ticks:
		await _advance(1)
		var state := enemy.get_behavior_state()
		if state == Enemy.BEHAVIOR_CHASE and not saw_windup:
			saw_chase = true
		elif state == Enemy.BEHAVIOR_WINDUP:
			saw_windup = true
		elif state == Enemy.BEHAVIOR_CHARGE:
			saw_charge = true
		if _player.get_health() < _player.get_max_health():
			return {
				"damage": _player.get_max_health() - _player.get_health(),
				"distance": absf(enemy.global_position.x - _player.global_position.x),
				"hit_state": state,
				"saw_chase": saw_chase,
				"saw_windup": saw_windup,
				"saw_charge": saw_charge,
			}
	return {
		"damage": 0,
		"distance": INF,
		"hit_state": enemy.get_behavior_state(),
		"saw_chase": saw_chase,
		"saw_windup": saw_windup,
		"saw_charge": saw_charge,
	}


## 命中后继续推进到撞墙暴露，确认冲撞不会永久停在远端。
func _await_stun(enemy: Enemy, max_ticks: int) -> bool:
	for i in max_ticks:
		await _advance(1)
		if enemy.get_behavior_state() == Enemy.BEHAVIOR_STUN:
			return true
	return enemy.get_behavior_state() == Enemy.BEHAVIOR_STUN


## 以节点模式重配一场波次；生命/接触伤害按本场房间参数表热改到全体敌人。
func _arm_wave(kinds: Array, spawn_xs: Array = [], health: int = 30, damage: int = 10) -> void:
	_room.set_node_mode(true)
	_room.configure_wave(kinds, spawn_xs)
	_room.parameters.edit("enemy.max_health", health)
	_room.parameters.edit("enemy.contact_damage", damage)


func test_node_mode_spawns_a_two_enemy_wave_and_only_wins_after_every_fade() -> void:
	_arm_wave([Enemy.KIND_CHASER, Enemy.KIND_PLANT], [560.0, 480.0])

	assert_int(_room.get_enemies().size()).is_equal(2)
	assert_array(_room.get_enemy_kinds()).is_equal([Enemy.KIND_CHASER, Enemy.KIND_PLANT])
	assert_float(_room.get_enemy().position.x).is_equal_approx(560.0, 0.01)
	assert_float(_room.get_enemies()[1].position.x).is_equal_approx(480.0, 0.01)

	var first := _room.get_enemies()[0]
	var second := _room.get_enemies()[1]
	first.notify_contact_landed()
	first.take_damage(first.get_max_health(), _player.position)
	await _advance(2)
	assert_int(_wins).is_zero()
	assert_int(_room.get_enemies().size()).is_equal(1)
	assert_that(_room.get_enemy()).is_same(second)

	second.notify_contact_landed()
	second.take_damage(second.get_max_health(), _player.position)
	await _advance(2)
	assert_int(_wins).is_equal(1)
	assert_int(_room.get_enemies().size()).is_zero()
	assert_that(_room.get_enemy()).is_null()
	assert_int(_room.get_pool_stats()["enemy"]["active"]).is_zero()
	await _advance(8)
	assert_int(_wins).is_equal(1)


func test_one_slash_hits_each_enemy_at_most_once() -> void:
	_arm_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [330.0, 345.0])
	var first := _room.get_enemies()[0]
	var second := _room.get_enemies()[1]
	for enemy in [first, second]:
		enemy.set_physics_process(false)
		enemy.position = Vector2(enemy.position.x, ENEMY_GROUND_Y)

	_player.position = Vector2(300.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	var frames: Array[ActionState] = [_attack()]
	for i in 40:
		frames.append(_neutral())
	_drive(frames)

	await _advance(ANTICIPATION_TICKS + 1)
	assert_int(first.get_health()).is_equal(20)
	assert_int(second.get_health()).is_equal(20)
	var combat := _room.get_node("RoomCombat") as RoomCombat
	assert_int(combat.get_hit_count()).is_equal(2)

	# 同一剑的有效帧继续重叠 5 帧，每只敌人仍只结算一次。
	await _advance(6)
	assert_int(first.get_health()).is_equal(20)
	assert_int(second.get_health()).is_equal(20)
	assert_int(combat.get_hit_count()).is_equal(2)


func test_plant_telegraphs_for_the_windup_then_fires_one_slow_projectile() -> void:
	_arm_wave([Enemy.KIND_PLANT], [500.0])
	var plant := _room.get_enemy()
	assert_str(plant.get_kind()).is_equal(Enemy.KIND_PLANT)
	# 拉开距离，避免首发弹道命中玩家后触发顿帧。
	_player.position = Vector2(60.0, GROUND_Y)
	_drive([])

	var saw_windup := false
	for i in 120:
		await _advance(1)
		if plant.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			saw_windup = true
			break
	assert_bool(saw_windup).is_true()
	assert_bool(plant.is_telegraphing()).is_true()
	assert_float(plant.get_visual_telegraph()).is_greater(0.0)

	for i in Enemy.PLANT_WINDUP_TICKS:
		assert_str(plant.get_behavior_state()).is_equal(Enemy.BEHAVIOR_WINDUP)
		await _advance(1)
	assert_bool(plant.get_behavior_state() != Enemy.BEHAVIOR_WINDUP).is_true()

	assert_int(_room.get_active_projectile_count()).is_equal(1)
	var projectile := _room.get_active_projectiles()[0] as EnemyProjectile
	assert_float(projectile.velocity.x).is_less(0.0)
	assert_float(absf(projectile.velocity.x)).is_less_equal(Enemy.PLANT_PROJECTILE_SPEED + 0.01)
	assert_int(projectile.damage).is_equal(Enemy.PLANT_PROJECTILE_DAMAGE)

	# 首射后先走完 180 个冷却 tick，再于下一 tick 开始蓄力。
	var ticks_since_first_shot := 0
	while ticks_since_first_shot < 181 and not plant.is_telegraphing():
		await _advance(1)
		ticks_since_first_shot += 1
	assert_int(ticks_since_first_shot).is_equal(181)
	assert_str(plant.get_behavior_state()).is_equal(Enemy.BEHAVIOR_WINDUP)


func test_projectile_pool_has_a_hard_cap_of_eight_and_recovers_on_exit() -> void:
	for i in 12:
		_room._on_enemy_projectile_requested(
			Vector2(618.0, 100.0 + float(i)), Vector2(120.0, 0.0),
			Enemy.PLANT_PROJECTILE_DAMAGE, Vector2(10.0, 6.0)
		)
	var stats: Dictionary = _room.get_pool_stats()["enemy_projectile"]
	assert_int(stats["active"]).is_equal(8)
	assert_int(stats["limit"]).is_equal(8)
	assert_int(stats["rejected"]).is_equal(4)
	assert_int(_room.get_active_projectile_count()).is_equal(8)

	await _advance(8)
	assert_int(_room.get_active_projectile_count()).is_zero()
	assert_int(_room.get_pool_stats()["enemy_projectile"]["active"]).is_zero()


func test_projectile_damages_the_grounded_player_and_returns_to_the_pool() -> void:
	_player.position = Vector2(300.0, GROUND_Y)
	_player.set_health(30)
	_drive([])
	_room._on_enemy_projectile_requested(
		Vector2(250.0, GROUND_Y), Vector2(90.0, 0.0),
		Enemy.PLANT_PROJECTILE_DAMAGE, Vector2(10.0, 6.0)
	)

	for i in 90:
		await _advance(1)
		if _room.get_active_projectile_count() == 0:
			break
	assert_int(_player.get_health()).is_equal(20)
	assert_int(_room.get_active_projectile_count()).is_zero()


func test_projectile_motion_freezes_with_the_combat_tick() -> void:
	_player.position = Vector2(50.0, GROUND_Y)
	_drive([])
	_room._on_enemy_projectile_requested(
		Vector2(300.0, 100.0), Vector2(90.0, 0.0),
		Enemy.PLANT_PROJECTILE_DAMAGE, Vector2(10.0, 6.0)
	)
	var projectile := _room.get_active_projectiles()[0] as EnemyProjectile
	var frozen_position := projectile.position
	_room.request_hit_stop(HitStopTable.Level.HEAVY)
	var frozen_ticks := _room.get_hit_stop_remaining_ticks()
	assert_int(frozen_ticks).is_greater(0)

	for i in frozen_ticks:
		await _advance(1)
		assert_vector(projectile.position).is_equal(frozen_position)

	await _advance(1)
	assert_float(projectile.position.x).is_greater(frozen_position.x)


func test_player_jump_clears_the_plant_projectile_path() -> void:
	_player.position = Vector2(300.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	var jump := ActionState.new()
	jump.jump_pressed = true
	jump.jump_held = true
	var frames: Array[ActionState] = [jump]
	for i in 40:
		var held := ActionState.new()
		held.jump_held = true
		frames.append(held)
	_drive(frames)

	await _advance(10)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.position.y).is_less(GROUND_Y - 20.0)

	_room._on_enemy_projectile_requested(
		Vector2(285.0, GROUND_Y), Vector2(90.0, 0.0),
		Enemy.PLANT_PROJECTILE_DAMAGE, Vector2(10.0, 6.0)
	)
	for i in 90:
		await _advance(1)
		if _room.get_active_projectile_count() == 0:
			break
	assert_int(_player.get_health()).is_equal(30)


func test_elite_is_50_health_with_distinct_body_and_charge_stun_rhythm() -> void:
	_arm_wave([Enemy.KIND_ELITE], [560.0], 50, 15)
	var elite := _room.get_enemy()
	assert_str(elite.get_kind()).is_equal(Enemy.KIND_ELITE)
	assert_int(elite.get_max_health()).is_equal(50)
	assert_int(elite.get_health()).is_equal(50)
	assert_int(elite.get_contact_damage()).is_equal(15)
	var body := elite.get_node("Visual/Body") as ColorRect
	assert_float(body.size.x).is_greater(20.0)
	assert_bool((elite.get_node("Visual/Outline") as ColorRect).visible).is_true()

	_player.position = Vector2(60.0, GROUND_Y)
	_drive([])
	var saw_windup := false
	for i in 120:
		await _advance(1)
		if elite.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			saw_windup = true
			break
	assert_bool(saw_windup).is_true()
	assert_bool(elite.is_telegraphing()).is_true()

	for i in Enemy.ELITE_WINDUP_TICKS:
		assert_str(elite.get_behavior_state()).is_equal(Enemy.BEHAVIOR_WINDUP)
		await _advance(1)
	assert_str(elite.get_behavior_state()).is_equal(Enemy.BEHAVIOR_CHARGE)
	assert_bool(elite.is_charging()).is_true()
	assert_float(absf(elite.velocity.x)).is_equal_approx(Enemy.ELITE_CHARGE_SPEED, 1.0)

	# 把冲锋中的精英放到左墙前，下一 tick 撞墙进入暴露停顿窗口。
	elite.position = Vector2(float(_room.parameters.read("enemy.field_min_x")) + 2.0, ENEMY_GROUND_Y)
	await _advance(1)
	assert_str(elite.get_behavior_state()).is_equal(Enemy.BEHAVIOR_STUN)
	assert_bool(elite.is_stunned()).is_true()
	for i in Enemy.ELITE_STUN_TICKS:
		assert_str(elite.get_behavior_state()).is_equal(Enemy.BEHAVIOR_STUN)
		await _advance(1)
	assert_bool(elite.get_behavior_state() != Enemy.BEHAVIOR_STUN).is_true()


func test_chimera_boss_is_always_targetable_and_its_volley_stays_under_the_cap() -> void:
	_arm_wave([Enemy.KIND_CHIMERA_BOSS], [560.0], 90, 15)
	var boss := _room.get_enemy()
	assert_str(boss.get_kind()).is_equal(Enemy.KIND_CHIMERA_BOSS)
	assert_int(boss.get_max_health()).is_equal(90)
	assert_int(boss.get_health()).is_equal(90)
	var body := boss.get_node("Visual/Body") as ColorRect
	assert_float(body.size.x).is_greater(30.0)

	_player.position = Vector2(60.0, GROUND_Y)
	_drive([])
	var peak := 0
	var saw_volley := false
	for i in 90:
		assert_bool(boss.is_targetable()).is_true()
		await _advance(1)
		peak = maxi(peak, _room.get_active_projectile_count())
		if _room.get_active_projectile_count() > 0:
			saw_volley = true
			break
	assert_bool(saw_volley).is_true()
	assert_bool(_room.get_active_projectile_count() >= 1
		and _room.get_active_projectile_count() <= 3).is_true()
	assert_int(peak).is_less_equal(8)

	for i in 30:
		assert_bool(boss.is_targetable()).is_true()
		await _advance(1)
		assert_int(_room.get_active_projectile_count()).is_less_equal(8)


func test_chimera_boss_charge_exposes_a_long_stun_window() -> void:
	_arm_wave([Enemy.KIND_CHIMERA_BOSS], [560.0], 90, 15)
	var boss := _room.get_enemy()
	_player.position = Vector2(60.0, GROUND_Y)
	_drive([])

	var saw_windup := false
	for i in 160:
		await _advance(1)
		if boss.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			saw_windup = true
			break
	assert_bool(saw_windup).is_true()
	assert_bool(boss.is_targetable()).is_true()

	for i in Enemy.BOSS_WINDUP_TICKS:
		assert_str(boss.get_behavior_state()).is_equal(Enemy.BEHAVIOR_WINDUP)
		assert_bool(boss.is_targetable()).is_true()
		await _advance(1)
	assert_str(boss.get_behavior_state()).is_equal(Enemy.BEHAVIOR_CHARGE)
	assert_bool(boss.is_targetable()).is_true()

	boss.position = Vector2(float(_room.parameters.read("enemy.field_min_x")) + 2.0, ENEMY_GROUND_Y)
	await _advance(1)
	assert_str(boss.get_behavior_state()).is_equal(Enemy.BEHAVIOR_STUN)
	for i in Enemy.BOSS_STUN_TICKS:
		assert_str(boss.get_behavior_state()).is_equal(Enemy.BEHAVIOR_STUN)
		assert_bool(boss.is_targetable()).is_true()
		await _advance(1)
	assert_bool(boss.get_behavior_state() != Enemy.BEHAVIOR_STUN).is_true()


func test_chimera_boss_phase_two_shortens_the_next_charge_windup() -> void:
	_arm_wave([Enemy.KIND_CHIMERA_BOSS], [560.0], 90, 15)
	var boss := _room.get_enemy()
	_player.position = Vector2(60.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_drive([])

	assert_bool(boss.take_damage(45, _player.position)).is_true()
	assert_int(boss.get_health()).is_equal(45)
	await _advance(6)
	assert_bool(boss.is_phase_two()).is_true()

	var saw_windup := false
	for i in 60:
		await _advance(1)
		if boss.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			saw_windup = true
			break
	assert_bool(saw_windup).is_true()
	for i in Enemy.BOSS_PHASE2_WINDUP_TICKS:
		assert_str(boss.get_behavior_state()).is_equal(Enemy.BEHAVIOR_WINDUP)
		await _advance(1)
	assert_str(boss.get_behavior_state()).is_equal(Enemy.BEHAVIOR_CHARGE)
	assert_int(boss.get_health()).is_equal(45)

	# 二阶段冲撞仍按真实物理 tick 越过停止距离并命中；不能只缩短预警却卡在远端。
	var saw_charge := false
	var first_damage := 0
	var hit_distance := INF
	for i in 180:
		await _advance(1)
		if boss.get_behavior_state() == Enemy.BEHAVIOR_CHARGE:
			saw_charge = true
		if _player.get_health() < _player.get_max_health():
			first_damage = _player.get_max_health() - _player.get_health()
			hit_distance = absf(boss.global_position.x - _player.global_position.x)
			break
	assert_bool(saw_charge).is_true()
	assert_int(first_damage).is_equal(15)
	assert_float(hit_distance).is_less(Enemy.DEFAULT_STOP_DISTANCE)
	assert_str(boss.get_behavior_state()).is_equal(Enemy.BEHAVIOR_CHARGE)


func test_elite_charge_crosses_stop_distance_and_hits_a_stationary_player() -> void:
	_arm_wave([Enemy.KIND_ELITE], [560.0], 50, 15)
	var elite := _room.get_enemy()
	_player.position = Vector2(300.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_drive([])

	var hit := await _await_charge_contact(elite, 240)
	assert_bool(hit["saw_chase"]).is_true()
	assert_bool(hit["saw_windup"]).is_true()
	assert_bool(hit["saw_charge"]).is_true()
	assert_int(hit["damage"]).is_equal(15)
	assert_str(hit["hit_state"]).is_equal(Enemy.BEHAVIOR_CHARGE)
	assert_float(hit["distance"]).is_less(Enemy.DEFAULT_STOP_DISTANCE)
	# 命中后继续冲到边界并进入暴露窗口，而不是永久停在远端。
	assert_bool(await _await_stun(elite, 180)).is_true()


func test_chimera_boss_charge_crosses_stop_distance_and_hits_a_stationary_player() -> void:
	_arm_wave([Enemy.KIND_CHIMERA_BOSS], [560.0], 90, 15)
	var boss := _room.get_enemy()
	_player.position = Vector2(60.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_drive([])

	var hit := await _await_charge_contact(boss, 360)
	assert_bool(hit["saw_chase"]).is_true()
	assert_bool(hit["saw_windup"]).is_true()
	assert_bool(hit["saw_charge"]).is_true()
	assert_int(hit["damage"]).is_equal(15)
	assert_str(hit["hit_state"]).is_equal(Enemy.BEHAVIOR_CHARGE)
	assert_float(hit["distance"]).is_less(Enemy.DEFAULT_STOP_DISTANCE)
	# 命中后在真实 tick 中继续冲到边界并进入暴露窗口。
	assert_bool(await _await_stun(boss, 240)).is_true()


func test_chimera_boss_contact_deals_fifteen_and_stays_targetable() -> void:
	_arm_wave([Enemy.KIND_CHIMERA_BOSS], [300.0], 90, 15)
	var boss := _room.get_enemy()
	boss.position = Vector2(300.0, ENEMY_GROUND_Y)
	_player.position = Vector2(300.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_drive([])

	await _advance(1)
	assert_int(_player.get_health()).is_equal(15)
	assert_bool(boss.is_targetable()).is_true()
	assert_int(boss.get_health()).is_equal(90)
