extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"

class PausedRoom extends Node2D:
	var frozen: bool = true

	func is_hit_stop_active() -> bool:
		return frozen


var _runner: GdUnitSceneRunner
var _room: BattleRoom
var _marker: EnemySpawnPoint
var _enemies: Node2D
var _births: Array[Vector2]
var _peak_count: int


func before_test() -> void:
	_runner = scene_runner(ROOM)
	_room = _runner.scene() as BattleRoom
	_marker = _room.get_node("EnemySpawn")
	_enemies = _room.get_node("Enemies")
	_births = []
	_peak_count = _enemies.get_child_count()
	_enemies.child_entered_tree.connect(_record_birth)


func _record_birth(child: Node2D) -> void:
	_births.append(child.global_position)
	_peak_count = maxi(_peak_count, _enemies.get_child_count())


func _kill_enemy() -> Enemy:
	var enemy := _room.get_enemy()
	enemy.notify_contact_landed()
	enemy.take_damage(enemy.get_max_health(), _room.get_player().position)
	return enemy


func test_each_fade_finishes_before_its_configured_wait_and_clean_respawn() -> void:
	# physics_frame 在本帧物理处理之前发出，之后每次 await 恰好跨一个 tick。
	await get_tree().physics_frame
	for delay in [3, 7]:
		_room.parameters.edit("spawn.respawn_delay_ticks", delay)
		_marker.position.x -= 50
		var old := _kill_enemy()
		for i in old.death_fade_ticks - 1:
			await get_tree().physics_frame
			assert_that(_room.get_enemy()).is_same(old)
			assert_int(_enemies.get_child_count()).is_equal(1)
		await get_tree().physics_frame
		for i in delay:
			assert_that(_room.get_enemy()).is_null()
			assert_int(_enemies.get_child_count()).is_zero()
			await get_tree().physics_frame
		var fresh := _room.get_enemy()
		assert_that(fresh).is_not_null()
		assert_vector(_births.back()).is_equal(_marker.global_position)
		assert_int(fresh.get_health()).is_equal(fresh.get_max_health())
		assert_int(fresh.get_contact_cooldown_ticks()).is_zero()
		assert_bool(fresh.is_in_hitstun()).is_false()
		assert_bool(fresh.is_targetable()).is_true()
		assert_float(fresh.get_visual_alpha()).is_equal(1.0)
		assert_that(fresh.get_target()).is_same(_room.get_player())
	assert_int(_births.size()).is_equal(2)
	assert_int(_peak_count).is_equal(1)
	var combat := _room.get_node("RoomCombat") as RoomCombat
	var hits := combat.get_contact_hit_count()
	_room.get_enemy().position = _room.get_player().position
	await get_tree().physics_frame
	assert_int(combat.get_contact_hit_count()).is_equal(hits + 1)


func test_zero_delay_replaces_the_enemy_in_the_fade_completion_frame() -> void:
	_room.parameters.edit("spawn.respawn_delay_ticks", 0)
	var old := _kill_enemy()
	_room.parameters.edit("enemy.death_fade_ticks", 1)
	await _enemies.child_entered_tree
	assert_that(_room.get_enemy()).is_same(old)
	assert_int(old.get_death_fade_elapsed_ticks()).is_zero()
	assert_bool(_room.get_enemy().is_targetable()).is_true()
	assert_int(_peak_count).is_equal(1)


func test_immediate_respawn_cancels_the_pending_birth() -> void:
	_room.parameters.edit("spawn.respawn_delay_ticks", 2)
	_kill_enemy()
	_room.parameters.edit("enemy.death_fade_ticks", 1)
	await _enemies.child_exiting_tree
	await get_tree().physics_frame
	_room.respawn_enemy_now()
	for i in 4:
		await get_tree().physics_frame
	assert_int(_births.size()).is_equal(1)
	assert_int(_peak_count).is_equal(1)


func test_hit_stop_freezes_the_remaining_respawn_ticks() -> void:
	var host := PausedRoom.new()
	var point := EnemySpawnPoint.new()
	_room.add_child(host)
	host.add_child(point)
	point.respawn_delay_ticks = 2
	var births: Array[int] = []
	point.spawn_requested.connect(func(): births.append(Engine.get_physics_frames()))
	await get_tree().physics_frame
	host.frozen = false
	point.schedule_respawn()
	await get_tree().physics_frame
	host.frozen = true
	for i in 3:
		await get_tree().physics_frame
	assert_int(births.size()).is_zero()
	host.frozen = false
	await get_tree().physics_frame
	assert_int(births.size()).is_equal(1)


func test_rejected_zero_delay_spawn_retries_on_a_later_tick() -> void:
	var marker := EnemySpawnPoint.new()
	_room.add_child(marker)
	marker.respawn_delay_ticks = 0
	var attempts: Array[int] = []
	marker.spawn_requested.connect(func():
		attempts.append(Engine.get_physics_frames())
		if attempts.size() == 1:
			marker.retry_respawn()
	)
	marker.schedule_respawn()
	assert_int(attempts.size()).is_equal(1)
	await marker.spawn_requested
	assert_int(attempts.size()).is_equal(2)
	assert_bool(marker.is_physics_processing()).is_false()
