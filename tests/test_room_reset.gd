extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


class CountingInput extends InputSource:
	var polls: int = 0
	var next_actions := ActionState.new()

	func poll(_tick: int) -> ActionState:
		polls += 1
		var actions := next_actions
		next_actions = ActionState.new()
		return actions


var _room: BattleRoom
var _player: Player
var _camera: FollowCamera
var _marker: EnemySpawnPoint
var _probe: PhysicsProbe
var _input: CountingInput


func before_test() -> void:
	_room = scene_runner(ROOM).scene() as BattleRoom
	_player = _room.get_player()
	_camera = _room.get_node("Camera") as FollowCamera
	_marker = _room.get_node("EnemySpawn") as EnemySpawnPoint
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 10
	_room.add_child(_probe)
	_input = CountingInput.new()
	_player.set_input_source(_input)


func after_test() -> void:
	get_tree().paused = false


func _after_physics_tick() -> void:
	await get_tree().create_timer(0.0, true, true).timeout


func _assert_spawn_state() -> void:
	var player_spawn := _room.get_node("SpawnPoint") as Marker2D
	var enemy := _room.get_enemy()
	var visual := _player.get_node("Visual") as Node2D
	var slash := visual.get_node("Slash") as ColorRect
	assert_vector(_player.global_position).is_equal(player_spawn.global_position)
	assert_vector(_player.velocity).is_equal(Vector2.ZERO)
	assert_int(_player.get_health()).is_equal(_player.get_max_health())
	assert_int(_player.facing).is_equal(1)
	assert_float(visual.scale.x).is_equal(1.0)
	assert_bool(visual.visible).is_true()
	assert_bool(slash.visible).is_false()
	assert_bool(_player.is_slashing()).is_false()
	assert_bool(_player.is_invulnerable()).is_false()
	assert_bool(_player.is_in_hitstun()).is_false()
	assert_that(_player.get_input_source()).is_same(_input)
	assert_vector(_camera.global_position).is_equal(Vector2(_camera.min_x, _camera.fixed_y))
	assert_vector(enemy.global_position).is_equal(_marker.global_position)
	assert_int(enemy.get_health()).is_equal(enemy.get_max_health())
	assert_int(enemy.get_contact_cooldown_ticks()).is_zero()
	assert_bool(enemy.is_in_hitstun()).is_false()
	assert_bool(enemy.can_contact_attack()).is_true()
	assert_float(enemy.get_visual_flash()).is_zero()
	assert_bool(_marker.is_physics_processing()).is_false()
	assert_bool(_room.is_hit_stop_active()).is_false()
	var pools := _room.get_pool_stats()
	assert_int(pools["enemy"]["active"]).is_equal(1)
	assert_int(pools["hit_burst"]["active"]).is_zero()
	assert_int(pools["damage_number"]["active"]).is_zero()


func test_repeated_depletion_waits_for_last_frozen_tick_and_reuses_active_objects() -> void:
	await _probe.ticked
	var enemy := _room.get_enemy()
	var visual := _player.get_node("Visual") as Node2D
	var feedback := _room.get_node("HitFeedback")
	var depletion_frames: Array[int] = []
	_player.health_depleted.connect(func(): depletion_frames.append(Engine.get_physics_frames()))
	var pool_sizes := _room.get_pool_stats()
	var effect_nodes := feedback.get_children()
	_room.parameters.edit("stop.heavy_ticks", 4)
	_room.parameters.edit("camera.min_x", 176.0)

	for cycle in 2:
		_player.global_position.x = 385.0
		var swing := ActionState.of_axis(-1.0)
		swing.attack_pressed = true
		swing.jump_pressed = true
		swing.jump_held = true
		_input.next_actions = swing
		await _probe.ticked
		assert_bool(_player.is_slashing()).is_true()
		assert_float(_player.velocity.y).is_equal(-_player.jump_speed)
		visual.hide()
		enemy.notify_contact_landed()
		enemy.take_damage(1, _player.global_position)
		_player.register_attack_target(enemy)
		feedback.show_hit(1, enemy.global_position)
		var polls := _input.polls
		var death_position := _player.global_position
		var camera_position := _camera.global_position
		assert_bool(_player.take_damage(_player.get_health(), enemy.global_position)).is_true()
		assert_bool(_player.take_damage(1, enemy.global_position)).is_false()
		assert_int(depletion_frames.size()).is_equal(cycle + 1)
		assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(4)

		for frozen_tick in 4:
			var buffered := ActionState.of_axis(-1.0)
			buffered.attack_pressed = true
			buffered.jump_pressed = true
			_input.next_actions = buffered
			await _probe.ticked
			assert_int(_player.get_health()).is_zero()
			assert_bool(_room.is_combat_tick_frozen()).is_true()
			assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(3 - frozen_tick)
			assert_vector(_player.global_position).is_equal(death_position)
			assert_vector(_camera.global_position).is_equal(camera_position)
			var stats := _room.get_pool_stats()
			assert_int(stats["hit_burst"]["active"]).is_equal(1)
			assert_int(stats["damage_number"]["active"]).is_equal(1)
		var frame := Engine.get_physics_frames()
		await _after_physics_tick()
		assert_int(Engine.get_physics_frames()).is_equal(frame)
		assert_int(_input.polls).is_equal(polls + 4)
		_assert_spawn_state()
		assert_that(_room.get_player()).is_same(_player)
		assert_that(_room.get_enemy()).is_same(enemy)
		assert_bool(_player.is_attack_target_resolved(enemy)).is_false()
		for pool in pool_sizes:
			assert_int(_room.get_pool_stats()[pool]["capacity"]).is_equal(pool_sizes[pool]["capacity"])
		for effect in effect_nodes:
			assert_bool(effect.visible).is_false()
			assert_that(effect.get_parent()).is_same(feedback)
		await _probe.ticked
		assert_bool(_player.is_slashing()).is_false()
		assert_float(_player.velocity.y).is_equal(0.0)

	var fresh_input := ActionState.of_axis(1.0)
	fresh_input.jump_pressed = true
	fresh_input.jump_held = true
	fresh_input.attack_pressed = true
	_input.next_actions = fresh_input
	await _probe.ticked
	assert_bool(_player.is_slashing()).is_true()
	assert_float(_player.velocity.x).is_greater(0.0)
	assert_float(_player.velocity.y).is_equal(-_player.jump_speed)
	assert_bool(_player.take_damage(1, enemy.global_position)).is_true()
	assert_int(_player.get_health()).is_equal(_player.get_max_health() - 1)


func test_paused_manual_request_cancels_a_half_finished_respawn() -> void:
	var old := _room.get_enemy()
	_room.parameters.edit("spawn.respawn_delay_ticks", 6)
	_room.parameters.edit("enemy.death_fade_ticks", 1)
	old.take_damage(old.get_health(), _player.global_position)
	for i in 4:
		await _probe.ticked
	assert_that(_room.get_enemy()).is_null()
	assert_bool(_marker.is_physics_processing()).is_true()
	_room.parameters.edit("player.max_health", 5)
	_room.parameters.edit("stop.medium_ticks", 7)
	_room.request_hit_stop(HitStopTable.Level.MEDIUM)
	get_tree().paused = true
	var polls := _input.polls
	var resets: Array[int] = []
	_player.health_changed.connect(func(health: int, _maximum: int): resets.append(health))
	_room.request_room_reset()
	_room.request_room_reset()
	await _after_physics_tick()
	assert_bool(get_tree().paused).is_true()
	assert_int(_input.polls).is_equal(polls)
	assert_array(resets).is_equal([5])
	_assert_spawn_state()
	assert_that(_room.get_enemy()).is_same(old)
	var late_births: Array[int] = []
	_marker.spawn_requested.connect(func(): late_births.append(Engine.get_physics_frames()))
	get_tree().paused = false
	for i in _marker.respawn_delay_ticks + 1:
		await _probe.ticked
	assert_array(late_births).is_empty()
	assert_that(_room.get_enemy()).is_same(old)
	assert_int(_room.hit_stop_table.medium_ticks).is_equal(7)


func test_manual_reset_before_physics_skips_old_room_and_resumes_next_tick() -> void:
	await get_tree().physics_frame
	var enemy := _room.get_enemy()
	_player.global_position = enemy.global_position
	var combat := _room.get_node("RoomCombat") as RoomCombat
	var polls := _input.polls
	var hits := combat.get_contact_hit_count()
	var frame := Engine.get_physics_frames()
	_room.request_room_reset()
	await _after_physics_tick()
	assert_int(Engine.get_physics_frames()).is_equal(frame)
	assert_int(_input.polls).is_equal(polls)
	assert_int(combat.get_contact_hit_count()).is_equal(hits)
	_assert_spawn_state()

	await _probe.ticked
	assert_int(Engine.get_physics_frames()).is_equal(frame + 1)
	assert_int(_input.polls).is_equal(polls + 1)


func test_manual_reset_preserves_a_debug_step_for_the_new_room() -> void:
	_room.pause_or_step()
	_room.pause_or_step()
	await get_tree().physics_frame
	var polls := _input.polls
	_room.request_room_reset()
	await _after_physics_tick()
	assert_int(_input.polls).is_equal(polls)
	_assert_spawn_state()

	await _after_physics_tick()
	assert_int(_input.polls).is_equal(polls + 1)
	await _after_physics_tick()
	assert_int(_input.polls).is_equal(polls + 1)
	assert_bool(_room.is_debug_paused()).is_true()


func test_last_step_resets_even_when_the_caller_repauses_in_that_tick() -> void:
	await _probe.ticked
	_room.parameters.edit("stop.heavy_ticks", 1)
	_player.take_damage(_player.get_health(), Vector2.ZERO)
	get_tree().paused = true
	var polls := _input.polls
	await _after_physics_tick()
	assert_int(_player.get_health()).is_zero()
	assert_int(_input.polls).is_equal(polls)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(1)

	get_tree().paused = false
	await _probe.ticked
	assert_int(_player.get_health()).is_zero()
	assert_bool(_room.is_combat_tick_frozen()).is_true()
	get_tree().paused = true
	await _after_physics_tick()
	assert_bool(get_tree().paused).is_true()
	assert_int(_input.polls).is_equal(polls + 1)
	_assert_spawn_state()


func test_zero_heavy_ticks_reset_at_the_end_of_lethal_contact_tick() -> void:
	await _probe.ticked
	_room.parameters.edit("stop.heavy_ticks", 0)
	var enemy := _room.get_enemy()
	_room.parameters.edit("enemy.contact_damage", _player.get_health())
	_player.global_position = enemy.global_position
	var combat := _room.get_node("RoomCombat") as RoomCombat
	await _probe.ticked
	assert_int(combat.get_contact_hit_count()).is_equal(1)
	assert_int(_player.get_health()).is_zero()
	assert_int(_room.get_hit_stop_remaining_ticks()).is_zero()
	var frame := Engine.get_physics_frames()
	await _after_physics_tick()
	assert_int(Engine.get_physics_frames()).is_equal(frame)
	_assert_spawn_state()
