extends GdUnitTestSuite

const BOSS := RouteGenerator.TYPE_BOSS
const FANTASY := RouteGenerator.VARIANT_FANTASY_BEAST
const RunSceneFixture = preload("res://tests/support/run_scene_fixture.gd")
const BattleSettlement = preload("res://scripts/demo/battle_settlement.gd")
const RoomScene = preload("res://scenes/rooms/room_01.tscn")


func test_direct_boss_nodes_select_distinct_profiles() -> void:
	for floor_index in [1, 2]:
		var kinds := RunController.battle_wave_kinds(1, floor_index, 7, BOSS, FANTASY)
		assert_array(kinds).is_equal([Enemy.KIND_CHIMERA_BOSS])
		var profiles := RunController.battle_wave_profiles(1, floor_index, 7, BOSS, FANTASY)
		assert_int(profiles.size()).is_equal(1)
		if profiles.is_empty():
			continue
		var expected_id := "fantasy_beast_boss" if floor_index == 1 else "humanoid_boss"
		assert_str(profiles[0].get("id", "")).is_equal(expected_id)
		assert_str(EnemyProfile.validate(profiles[0])).is_empty()

	assert_array(RunController.battle_wave_kinds(1, 0, 7, BOSS)) \
		.is_equal([Enemy.KIND_CHIMERA_BOSS])
	assert_array(RunController.battle_wave_profiles(1, 0, 7, BOSS)).is_empty()


func test_fantasy_charge_has_two_warning_channels_and_a_long_counter_window() -> void:
	var room := _new_room()
	var boss := _spawn_boss(room, 1)
	var volleys := _observe_volleys(boss)
	assert_bool(await _wait_until(boss.is_charge_telegraph_active, 95)).is_true()
	assert_dict(volleys).is_empty()
	assert_bool(boss.get_charge_telegraph().is_active()).is_true()
	assert_int(boss.get_charge_telegraph_direction()).is_equal(-1)
	assert_vector(boss.get_body_size()).is_equal(Vector2(56, 36))
	var hurt_before := boss.get_hurt_box()
	var contact_before := boss.get_contact_box()
	for tick in 8:
		await get_tree().physics_frame
	assert_float(absf(boss.get_visual_scale().x)).is_greater(1.0)
	assert_that(boss.get_hurt_box()).is_equal(hurt_before)
	assert_that(boss.get_contact_box()).is_equal(contact_before)
	assert_int(roundi(hurt_before.end.y) - boss.get_hurtbox_outset_pixels()) \
		.is_equal(roundi(boss.global_position.y + 10.0))

	assert_bool(await _wait_until(boss.is_charging, 40)).is_true()
	assert_bool(boss.get_charge_telegraph().is_active()).is_false()
	boss.position.x = float(room.parameters.read("enemy.field_min_x")) + 2.0
	assert_bool(await _wait_until(boss.is_stunned, 3)).is_true()
	for tick in 78:
		assert_bool(boss.is_stunned()).is_true()
		assert_bool(boss.is_targetable()).is_true()
		await get_tree().physics_frame
	assert_bool(boss.is_stunned()).is_false()
	assert_bool(await _wait_until(func() -> bool: return not volleys.is_empty(), 130)).is_true()


func test_humanoid_volleys_accelerate_and_change_outline_at_half_health() -> void:
	var room := _new_room()
	var boss := _spawn_boss(room, 2)
	assert_vector(boss.get_body_size()).is_equal(Vector2(30, 48))
	var outline := boss.get_node("Visual/Outline") as ColorRect
	var opening_color := outline.color
	var volleys := _observe_volleys(boss)
	var phases: Array[bool] = []
	boss.phase_changed.connect(func(phase_two: bool) -> void: phases.append(phase_two))

	assert_bool(await _wait_until(func() -> bool: return volleys.size() >= 3, 200)).is_true()
	if volleys.size() < 3:
		return
	var opening_ticks := volleys.keys()
	assert_int(int(opening_ticks[1]) - int(opening_ticks[0])).is_equal(72)
	assert_int(int(opening_ticks[2]) - int(opening_ticks[1])).is_equal(72)
	for index in 3:
		_assert_horizontal_volley(volleys[opening_ticks[index]], index + 1, 140.0)
	assert_bool(boss.is_charging()).is_false()
	assert_bool(boss.is_phase_two()).is_false()

	var half_health := boss.get_max_health() / 2
	assert_int(boss.apply_damage(half_health - 1, Vector2.ZERO, false)).is_equal(half_health - 1)
	await get_tree().physics_frame
	assert_bool(boss.is_phase_two()).is_false()
	assert_int(boss.apply_damage(1, Vector2.ZERO, false)).is_equal(1)
	assert_bool(await _wait_until(boss.is_phase_two, 3)).is_true()
	assert_that(outline.color).is_not_equal(opening_color)
	assert_bool(await _wait_until(func() -> bool: return volleys.size() >= 5, 125)).is_true()
	if volleys.size() < 5:
		return
	var all_ticks := volleys.keys()
	assert_int(int(all_ticks[4]) - int(all_ticks[3])).is_equal(53)
	_assert_horizontal_volley(volleys[all_ticks[3]], 3, 167.0)
	_assert_horizontal_volley(volleys[all_ticks[4]], 2, 167.0)
	assert_array(phases).is_equal([true])


func test_pool_clears_boss_profile_phase_and_telegraph_before_first_floor_reuse() -> void:
	var room := _new_room()
	var fantasy := _spawn_boss(room, 1)
	fantasy.apply_damage(44, Vector2.ZERO, false)
	assert_bool(await _wait_until(fantasy.is_phase_two, 3)).is_true()
	assert_bool(await _wait_until(fantasy.is_charge_telegraph_active, 95)).is_true()
	var fantasy_color := (fantasy.get_node("Visual/Body") as ColorRect).color

	var humanoid := _spawn_boss(room, 2)
	assert_that(humanoid).is_same(fantasy)
	assert_bool(humanoid.is_phase_two()).is_false()
	assert_bool(humanoid.get_charge_telegraph().is_active()).is_false()
	assert_int(humanoid.get_health()).is_equal(96)
	assert_int(humanoid.get_contact_damage()).is_equal(11)
	assert_that((humanoid.get_node("Visual/Body") as ColorRect).color).is_not_equal(fantasy_color)

	room.parameters.edit("enemy.max_health", 90)
	room.parameters.edit("enemy.contact_damage", 15)
	var chimera := _spawn_boss(room, 0)
	assert_that(chimera).is_same(humanoid)
	assert_dict(chimera.get_profile()).is_empty()
	assert_vector(chimera.get_body_size()).is_equal(Vector2(34, 34))
	assert_int(chimera.get_health()).is_equal(90)
	assert_int(chimera.get_contact_damage()).is_equal(15)
	assert_bool(chimera.is_phase_two()).is_false()
	var volleys := _observe_volleys(chimera)
	assert_bool(await _wait_until(func() -> bool: return not volleys.is_empty(), 48)).is_true()
	if not volleys.is_empty():
		_assert_horizontal_volley(volleys.values()[0], 1, 100.0)
	assert_bool(await _wait_until(func() -> bool:
		return chimera.get_behavior_state() == Enemy.BEHAVIOR_WINDUP, 80
	)).is_true()
	assert_bool(chimera.get_charge_telegraph().is_active()).is_false()


func test_direct_boss_wins_unlock_weapon_reselect_and_terminal_summary() -> void:
	var run := scene_runner(auto_free(RunSceneFixture.instantiate())).scene() as RunController
	assert_int(run.start_run(2)).is_equal(OK)
	var route := run.get_route()
	assert_str(RouteGenerator.node_at(route, 1, 7)["variant"]).is_equal(FANTASY)
	var expected_profiles := ["", "fantasy_beast_boss", "humanoid_boss"]
	for floor_index in RouteGenerator.FLOOR_COUNT:
		for node_index in RouteGenerator.NODES_PER_FLOOR:
			var node: Dictionary = RouteGenerator.node_at(route, floor_index, node_index)
			var node_type: String = node["type"]
			assert_bool(run.select_node(floor_index, node_index)).is_true()
			if node_type not in RunController.COMBAT_TYPES:
				assert_bool(run.submit_node_option_leave()).is_true()
				continue
			var room := run.get_current_room()
			assert_float(room.world_scale).is_equal(2.0)
			room.parameters.edit("enemy.death_fade_ticks", 2)
			if node_type == BOSS:
				assert_array(room.get_enemy_kinds()).is_equal([Enemy.KIND_CHIMERA_BOSS])
				assert_str(room.get_enemy().get_profile().get("id", "")) \
					.is_equal(expected_profiles[floor_index])
				await _assert_run_boss_geometry(room, floor_index)
			await get_tree().physics_frame
			assert_bool(await BattleSettlement.win_node(room, run, node_type, floor_index)).is_true()
			if node_type != BOSS:
				assert_bool(run.choose_contract(0)).is_true()
			elif floor_index < 2:
				assert_bool(run.is_awaiting_weapon_reselect()).is_true()
				assert_bool(run.select_node(floor_index + 1, 0)).is_false()
				var target := "bow" if floor_index == 0 else "staff"
				var view := run.get_node("WeaponReselectView") as WeaponReselectView
				view.begin_reshape()
				assert_bool(view.select_target(target)).is_true()
				assert_bool(view.submit_confirm()).is_true()
				assert_str(run.get_run_state().weapon_id).is_equal(target)

	assert_bool(run.is_awaiting_restart()).is_true()
	assert_bool(run.is_awaiting_weapon_reselect()).is_false()
	assert_bool(run.get_run_state().is_run_completed()).is_true()
	assert_int(run.get_run_state().floors_cleared).is_equal(3)


func _assert_run_boss_geometry(room: BattleRoom, floor_index: int) -> void:
	var boss := room.get_enemy()
	var camera := room.get_node("Camera") as FollowCamera
	assert_vector(camera.zoom).is_equal(Vector2.ONE)
	assert_float(camera.min_x).is_equal(320.0)
	assert_float(camera.max_x).is_equal(960.0)
	if floor_index == 2:
		assert_bool(boss.has_modular_rig()).is_false()
		assert_vector(boss.get_body_size()).is_equal(Vector2(60, 96))
		var volleys := _observe_volleys(boss)
		assert_bool(await _wait_until(func() -> bool: return not volleys.is_empty(), 45)).is_true()
		if not volleys.is_empty():
			_assert_horizontal_volley(volleys.values()[0], 1, 280.0)
		boss.apply_damage(boss.get_max_health() / 2, Vector2.ZERO, false)
		assert_bool(await _wait_until(boss.is_phase_two, 5)).is_true()
		assert_bool(await _wait_until(func() -> bool: return volleys.size() == 2, 130)).is_true()
		if volleys.size() == 2:
			_assert_horizontal_volley(volleys.values()[1], 3, 334.0)
		return

	assert_bool(boss.has_modular_rig()).is_true()
	assert_array(boss.get_hurt_boxes()).has_size(2)
	assert_vector(boss.get_contact_base_box().size).is_equal(Vector2(106, 128))
	assert_vector(boss.get_hurt_base_boxes()[0].size).is_equal(Vector2(128, 146))
	assert_bool(boss.get_attack_box().has_area()).is_false()
	_assert_rig_pose(boss, "idle")
	var opening_tick := Engine.get_physics_frames()
	if floor_index == 0:
		# 首层先处理开场齐射，再继续尚未走完的冲锋冷却和前摇。
		var volleys := _observe_volleys(boss)
		assert_bool(await _wait_until(boss.is_telegraphing, 30)).is_true()
		assert_str(boss.get_behavior_state()).is_equal(Enemy.BEHAVIOR_CHASE)
		_assert_rig_pose(boss, "volley_roar")
		assert_bool(boss.get_attack_box().has_area()).is_false()
		assert_dict(volleys).is_empty()
		assert_bool(await _wait_until(func() -> bool: return not volleys.is_empty(), 30)).is_true()
	var windup := await _wait_until(func() -> bool:
		return boss.get_behavior_state() == Enemy.BEHAVIOR_WINDUP,
		180 - (Engine.get_physics_frames() - opening_tick)
	)
	assert_bool(windup).is_true()
	_assert_rig_pose(boss, "windup")
	assert_bool(boss.get_attack_box().has_area()).is_false()
	var charged := await _wait_until(boss.is_charging, 180 - (Engine.get_physics_frames() - opening_tick))
	assert_bool(charged).override_failure_message("floor %d boss never charged" % floor_index).is_true()
	if not charged:
		return
	_assert_rig_pose(boss, "claw_slam")
	assert_vector(boss.get_attack_box().size).is_equal(Vector2(96, 114))
	assert_bool(HitboxResolver.overlaps(boss.get_contact_box(), boss.get_attack_box())).is_false()

	var combat := room.get_node("RoomCombat") as RoomCombat
	var player := room.get_player()
	var player_position := player.global_position
	var player_health := player.get_health()
	player.global_position += boss.get_attack_box().get_center() - player.get_hurt_box().get_center()
	assert_bool(HitboxResolver.overlaps(player.get_hurt_box(), boss.get_contact_box())).is_false()
	var contacts := combat.get_contact_hit_count()
	assert_bool(await _wait_until(func() -> bool: return combat.get_contact_hit_count() > contacts, 4)) \
		.override_failure_message("floor %d claw did not settle contact outside the core" % floor_index) \
		.is_true()
	player.reset_for_room(player_position)
	player.set_health(player_health)

	# 让一枚弹道穿过躯干和头部的重叠带。真实 RoomCombat 只能结算一次。
	var overlap := boss.get_hurt_boxes()[0].intersection(boss.get_hurt_boxes()[1])
	assert_bool(overlap.has_area()).is_true()
	var hit_count := combat.get_hit_count()
	var source := overlap.get_center()
	var health := boss.get_health()
	assert_int(combat.request_player_volley([{
		"origin": source,
		"velocity": Vector2(1440, 0),
		"damage": 3,
		"penetration": 2,
	}])).is_greater(0)
	assert_bool(await _wait_until(func() -> bool: return boss.get_health() < health, 6)) \
		.override_failure_message("floor %d boss did not take damage in the overlap" % floor_index) \
		.is_true()
	# 等受击后的行为与 Shader 都推进过一个有效 tick，避免只看到顿帧前的部件。
	for tick in room.get_hit_stop_remaining_ticks() + 1:
		await get_tree().physics_frame
	assert_bool(boss.is_flashing()).is_true()
	var pose_on_hit := "claw_slam" if boss.is_charging() else "idle"
	var material := _assert_rig_pose(boss, pose_on_hit)
	assert_object(material).is_not_null()
	if material != null:
		assert_float(material.get_shader_parameter("flash")).is_equal(1.0)
	for tick in 3:
		await get_tree().physics_frame
	assert_int(combat.get_hit_count()).is_equal(hit_count + 1)
	boss.apply_damage(boss.get_health() - boss.get_max_health() / 2, Vector2.ZERO, false)
	assert_bool(await _wait_until(boss.is_phase_two, 12)) \
		.override_failure_message("floor %d boss did not enter phase two" % floor_index).is_true()
	assert_bool(boss.get_modular_rig().is_phase2()).is_true()
	var rig_id := boss.get_modular_rig().get_instance_id()
	room.request_room_reset()
	for tick in 3:
		await get_tree().physics_frame
	var replacement := room.get_enemy()
	assert_that(replacement).is_same(boss)
	assert_int(replacement.get_modular_rig().get_instance_id()).is_not_equal(rig_id)
	assert_bool(replacement.get_modular_rig().is_phase2()).is_false()
	assert_bool(replacement.get_attack_box().has_area()).is_false()
	var reset_material := _assert_rig_pose(replacement, "idle")
	if reset_material != null:
		assert_float(reset_material.get_shader_parameter("flash")).is_zero()


func _assert_rig_pose(boss: Enemy, expected: String) -> ShaderMaterial:
	var rig := boss.get_modular_rig()
	assert_str(rig.get_pose()).is_equal(expected)
	var parts := rig.get_node("PartsRoot")
	assert_int(parts.get_child_count()).is_greater(0)
	if parts.get_child_count() == 0:
		return null
	var part := parts.get_child(0) as Sprite2D
	assert_bool(part.is_visible_in_tree()).is_true()
	assert_object(part.texture).is_not_null()
	return part.material as ShaderMaterial


func _new_room() -> BattleRoom:
	var room := scene_runner(auto_free(RoomScene.instantiate())).scene() as BattleRoom
	room.set_node_mode(true)
	room.get_player().position = Vector2(170, 150)
	return room


func _spawn_boss(room: BattleRoom, floor_index: int) -> Enemy:
	var kinds := RunController.battle_wave_kinds(1, floor_index, 7, BOSS, FANTASY)
	var profiles := RunController.battle_wave_profiles(1, floor_index, 7, BOSS, FANTASY)
	room.configure_wave(kinds, [440.0], profiles)
	return room.get_enemy()


func _wait_until(condition: Callable, limit: int) -> bool:
	for tick in limit:
		if condition.call():
			return true
		await get_tree().physics_frame
	return condition.call()


func _observe_volleys(boss: Enemy) -> Dictionary:
	var volleys := {}
	boss.projectile_requested.connect(
		func(_origin: Vector2, velocity: Vector2, _damage: int, _size: Vector2) -> void:
			var tick := Engine.get_physics_frames()
			if not volleys.has(tick):
				volleys[tick] = []
			volleys[tick].append(velocity),
	)
	return volleys


func _assert_horizontal_volley(shots: Array, count: int, speed: float) -> void:
	assert_int(shots.size()).is_equal(count)
	for velocity: Vector2 in shots:
		assert_float(absf(velocity.x)).is_equal(speed)
		assert_float(velocity.y).is_equal(0.0)
