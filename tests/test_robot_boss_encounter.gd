extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"
const RunFixture := preload("res://tests/support/run_scene_fixture.gd")
const Settlement := preload("res://scripts/demo/battle_settlement.gd")
const BOSS_NODE := RouteGenerator.NODES_PER_FLOOR - 1
const SLOT := 1


class FinalFadeProbe extends Node:
	var last_summon: Enemy
	var player: Player
	var struck := false

	func _physics_process(_delta: float) -> void:
		if is_instance_valid(last_summon) and last_summon.get_death_fade_progress() >= 1.0:
			struck = player.take_damage(10000, player.global_position)
			set_physics_process(false)


func _room() -> BattleRoom:
	var room := scene_runner(ROOM).scene() as BattleRoom
	room.set_node_mode(true)
	room.parameters.edit("enemy.death_fade_ticks", 5)
	return room


func _segments(room: BattleRoom) -> int:
	return room.get_node("RobotBossEncounter").get_segments()


func _tick(count: int) -> void:
	for index in count:
		await get_tree().physics_frame


func _kill(enemy: Enemy) -> void:
	enemy.take_damage(enemy.get_health(), Vector2.ZERO)


func test_bow_locks_summons_even_when_computer_is_closer() -> void:
	var room := _room()
	room.configure_robot_boss()
	var computer := room.get_node("RobotBossEncounter") as Node2D
	var player := room.get_player()
	player.position = Vector2(computer.position.x - 8, 150)
	player.aim_mode = TouchSettings.OMNI
	player.equip_weapon("bow")
	var source := ScriptedInputSource.new()
	player.set_input_source(source)
	var press := ActionState.new()
	press.attack_pressed = true
	press.attack_held = true
	source.set_frames([press])
	for enemy in room.get_enemies():
		enemy.set_physics_process(false)
		enemy.position.y = 150
	await _tick(3)
	var combat := room.get_node("RoomCombat") as RoomCombat
	assert_array(room.get_enemies()).has_size(2)
	assert_array(room.get_enemies()).contains([combat.get_bow_preview().target])
	assert_bool(computer is Enemy).is_false()
	Settlement.defeat_all(room)
	await _tick(2)
	assert_object(combat.get_bow_preview().target).is_null()


func test_each_batch_spends_one_segment_before_fade_and_third_batch_wins_once() -> void:
	var room := _room()
	room.configure_robot_boss()
	var results: Array[String] = []
	room.battle_won.connect(func() -> void: results.append("won"))
	room.battle_lost.connect(func() -> void: results.append("lost"))
	var last_serial := 0
	var kinds := [
		[Enemy.KIND_CHASER, Enemy.KIND_PLANT],
		[Enemy.KIND_PLANT, Enemy.KIND_CHASER],
		[Enemy.KIND_ELITE, Enemy.KIND_PLANT],
	]
	var health := [[16, 14], [14, 16], [36, 14]]
	for batch in kinds.size():
		var expected := kinds.size() - batch
		var summons := room.get_enemies()
		assert_array(summons).has_size(2)
		assert_array(room.get_enemy_kinds()).is_equal(kinds[batch])
		assert_array(summons.map(func(enemy: Enemy) -> int: return enemy.get_max_health())) \
			.is_equal(health[batch])
		var first := summons[0]
		var second := summons[1]
		assert_int(first.spawn_serial).is_greater(last_serial)
		last_serial = second.spawn_serial
		for enemy in summons:
			assert_str(enemy.get_profile()["id"]).starts_with("robot_")
		assert_int(_segments(room)).is_equal(expected)
		second.projectile_requested.emit(Vector2(340, 100), Vector2.LEFT, 6, Vector2(8, 5))
		_kill(first)
		# 第一只可以提前淡出，最后一只倒下时才扣段。
		await _tick(7)
		assert_int(_segments(room)).is_equal(expected)
		assert_int(room.get_active_projectile_count()).is_equal(1)
		assert_array(room.get_enemies()).is_equal([second])
		_kill(second)
		assert_int(_segments(room)).is_equal(expected - 1)
		if expected == 1:
			assert_array(room.get_node("RobotBossEncounter").get_batch_roles()).is_empty()
		assert_int(room.get_active_projectile_count()).is_equal(0)
		assert_array(room.get_enemies()).is_equal([second])
		await _tick(2)
		assert_array(room.get_enemies()).is_equal([second])
		assert_array(results).is_empty()
		await _tick(7)
	assert_object(room.get_node_or_null("RobotBossEncounter")).is_null()
	assert_int(room.get_pool_stats()["enemy"]["active"]).is_equal(0)
	await _tick(10)
	assert_array(results).is_equal(["won"])


func test_second_batch_spawns_clear_of_player(
	player_x: float, test_parameters := [[520.0], [540.95], [350.0]],
) -> void:
	var room := _room()
	room.configure_robot_boss()
	var player := room.get_player()
	player.set_input_source(ScriptedInputSource.new())
	player.global_position = Vector2(player_x, 150)
	player.set_health(2)
	player.set_last_stand_charges(0)
	Settlement.defeat_all(room)

	var summons: Array[Enemy] = []
	for tick in 12:
		await _tick(1)
		assert_int(player.get_health()).is_equal(2)
		summons = room.get_enemies()
		if not summons.is_empty() and summons[0].is_targetable():
			break
	assert_array(summons).has_size(2)
	assert_array(room.get_enemy_kinds()).is_equal([Enemy.KIND_PLANT, Enemy.KIND_CHASER])
	var birth_positions: Array[float] = []
	for summon in summons:
		assert_bool(summon.is_targetable()).is_true()
		birth_positions.append(summon.global_position.x)
	var birth_player_x := player.global_position.x
	await _tick(4)
	assert_int(player.get_health()).is_equal(2)
	for birth_x in birth_positions:
		assert_float(absf(birth_x - birth_player_x)).is_greater_equal(96.0)
		assert_float(birth_x).is_between(48.0, 520.0)


func test_pool_refusal_retries_empty_batch_and_counts_only_borrowed_summons() -> void:
	var room := _room()
	room.clear_pools()
	# 测试直接注入零配额，随后恢复一个可用槽位。
	var pool := room._enemy_pool
	pool.reconfigure(0, false)
	room.configure_robot_boss()
	var results: Array[String] = []
	room.battle_won.connect(func() -> void: results.append("won"))
	await _tick(4)
	assert_array(room.get_enemies()).is_empty()
	assert_int(_segments(room)).is_equal(3)
	assert_int(room.get_pool_stats()["enemy"]["rejected"]).is_greater(0)
	assert_array(results).is_empty()
	pool.reconfigure(1, false)
	for expected in [3, 2, 1]:
		await _tick(8)
		assert_array(room.get_enemies()).has_size(1)
		assert_int(_segments(room)).is_equal(expected)
		_kill(room.get_enemy())
	await _tick(8)
	assert_array(results).is_equal(["won"])


func test_player_death_in_final_fade_tick_takes_priority_over_victory() -> void:
	var room := _room()
	room.configure_robot_boss()
	var results: Array[String] = []
	room.battle_won.connect(func() -> void: results.append("won"))
	room.battle_lost.connect(func() -> void: results.append("lost"))
	for batch in 2:
		Settlement.defeat_all(room)
		await _tick(9)
	var probe := FinalFadeProbe.new()
	probe.last_summon = room.get_enemies().back()
	probe.player = room.get_player()
	probe.player.set_last_stand_charges(0)
	probe.process_physics_priority = 50
	room.add_child(probe)
	Settlement.defeat_all(room)
	await _tick(20)
	assert_bool(probe.struck).is_true()
	assert_array(results).is_equal(["lost"])
	assert_bool(room.has_node("RobotBossEncounter")).is_true()
	assert_array(room.get_enemies()).is_empty()


func test_room_reset_cancels_fade_and_starts_fresh_encounter() -> void:
	var room := _room()
	room.configure_robot_boss()
	var previous_id := room.get_node("RobotBossEncounter").get_instance_id()
	Settlement.defeat_all(room)
	assert_int(_segments(room)).is_equal(2)
	room.request_room_reset()
	await _tick(10)
	assert_int(_segments(room)).is_equal(3)
	assert_int(room.get_node("RobotBossEncounter").get_instance_id()).is_not_equal(previous_id)
	assert_array(room.get_enemies()).has_size(2)
	for enemy in room.get_enemies():
		assert_bool(enemy.is_targetable()).is_true()


func _run(save_root: String) -> RunController:
	var run := RunFixture.instantiate(save_root)
	add_child(auto_free(run))
	return run


func _robot_seed() -> int:
	for seed_value in range(100):
		var entry := RouteGenerator.node_at(RouteGenerator.generate(seed_value), 1, BOSS_NODE)
		if entry["variant"] == RouteGenerator.VARIANT_ROBOT:
			return seed_value
	return -1


func _advance_to_robot_boss(run: RunController) -> void:
	for floor_index in 2:
		for node_index in RouteGenerator.NODES_PER_FLOOR:
			if floor_index == 1 and node_index == BOSS_NODE:
				return
			var node := RouteGenerator.node_at(run.get_route(), floor_index, node_index)
			assert_bool(run.select_node(floor_index, node_index)).is_true()
			if node["type"] not in RunController.COMBAT_TYPES:
				assert_bool(run.submit_node_option_leave()).is_true()
				continue
			var room := run.get_current_room()
			room.parameters.edit("enemy.death_fade_ticks", 2)
			if node["type"] == RouteGenerator.TYPE_BOSS:
				assert_array(room.get_enemy_kinds()).is_equal([Enemy.KIND_CHIMERA_BOSS])
				assert_object(room.get_node_or_null("RobotBossEncounter")).is_null()
			assert_bool(await Settlement.win_node(room, run, node["type"], floor_index)).is_true()
			if node["type"] == RouteGenerator.TYPE_BOSS:
				assert_bool(run.continue_weapon_reselect()).is_true()
			else:
				assert_bool(run.choose_contract(0)).is_true()


func test_robot_boss_resume_rolls_back_battle_and_preserves_weapon_reselect() -> void:
	var root := RunFixture.scratch_root()
	var run := _run(root)
	assert_int(run.start_run(_robot_seed(), SLOT, "bow")).is_equal(OK)
	await _advance_to_robot_boss(run)
	var store := RunSaveCodec.store(root, SLOT)
	var boundary := store.read().envelope
	assert_bool(run.select_node(1, BOSS_NODE)).is_true()
	var room := run.get_current_room()
	var computer := room.get_node_or_null("RobotBossEncounter")
	assert_bool(is_instance_valid(computer)).is_true()
	if computer == null:
		return
	assert_float(room.world_scale).is_equal(2.0)
	assert_vector((computer as Node2D).position).is_equal(Vector2(1168, 328))
	assert_vector((computer as Node2D).scale).is_equal(Vector2(2, 2))
	var first_batch := room.get_enemies()
	assert_float(first_batch[0].position.x).is_equal(1040.0)
	assert_float(first_batch[1].position.x).is_equal(880.0)
	assert_float(first_batch[0].get_move_speed()).is_equal(92.0)
	Settlement.defeat_all(room)
	assert_int(_segments(room)).is_equal(2)
	assert_dict(store.read().envelope).is_equal(boundary)
	var old_room: WeakRef = weakref(room)
	var old_computer: WeakRef = weakref(computer)
	run.queue_free()
	await _tick(2)
	assert_object(old_room.get_ref()).is_null()
	assert_object(old_computer.get_ref()).is_null()
	run = _run(root)
	assert_int(run.resume_run(SLOT, store.read().envelope)).is_equal(OK)
	assert_object(run.get_current_room()).is_null()
	assert_bool(run.select_node(1, BOSS_NODE)).is_true()
	room = run.get_current_room()
	room.parameters.edit("enemy.death_fade_ticks", 2)
	assert_int(_segments(room)).is_equal(3)
	for batch in 3:
		Settlement.defeat_all(room)
		await _tick(6)
	assert_bool(run.is_awaiting_weapon_reselect()).is_true()
	var reselect := store.read().envelope
	assert_int(reselect["schema_version"]).is_equal(3)
	assert_float(float(reselect["payload"]["route_version"])).is_equal(1.0)
	assert_str(reselect["payload"]["resume_phase"]).is_equal(RunSaveCodec.WEAPON_RESELECT)
	run.queue_free()
	await _tick(2)
	run = _run(root)
	assert_int(run.resume_run(SLOT, reselect)).is_equal(OK)
	assert_bool(run.is_awaiting_weapon_reselect()).is_true()
	var view := run.get_node("WeaponReselectView") as WeaponReselectView
	view.begin_reshape()
	assert_bool(view.select_target("staff")).is_true()
	assert_bool(view.submit_confirm()).is_true()
	assert_str(run.get_run_state().weapon_id).is_equal("staff")
	assert_bool(run.is_awaiting_weapon_reselect()).is_false()
	var settled := store.read().envelope
	assert_int(settled["revision"]).is_equal(reselect["revision"] + 1)
	assert_str(settled["payload"]["resume_phase"]).is_equal(RunSaveCodec.MAP)
	assert_str(settled["payload"]["run_state"]["weapon_id"]).is_equal("staff")
	for file_name in DirAccess.get_files_at(root):
		assert_int(DirAccess.remove_absolute(root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(root)).is_equal(OK)
