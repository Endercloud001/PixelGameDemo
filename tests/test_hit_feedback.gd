extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"


class TickProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


func test_three_sword_hits_reuse_prewarmed_nodes_and_leave_none_active() -> void:
	var runner := scene_runner(ROOM)
	var room := runner.scene() as BattleRoom
	var feedback := room.get_node("HitFeedback") as Node2D
	feedback.position = Vector2(7, -3)
	var probe := TickProbe.new()
	room.add_child(probe)
	var prewarmed := {}
	for effect in feedback.get_children():
		prewarmed[effect.get_instance_id()] = true
	assert_int(prewarmed.size()).is_equal(28)
	var used := {}
	var created: Array[int] = []
	feedback.child_entered_tree.connect(func(node: Node): created.append(node.get_instance_id()))
	var combat := room.get_node("RoomCombat") as RoomCombat
	var hits: Array[Vector2] = []
	combat.enemy_hit_at.connect(func(_damage: int, point: Vector2): hits.append(point))
	var player := room.get_player()
	var enemy := room.get_enemy()
	for x in [280, 360, 440]:
		player.position = Vector2(x, 150)
		player.velocity = Vector2.ZERO
		enemy.position = Vector2(x + 30, 154)
		enemy.velocity = Vector2.ZERO
		var input := ScriptedInputSource.new()
		var attack := ActionState.new()
		attack.attack_pressed = true
		input.set_frames([attack])
		player.set_input_source(input)
		var expected_hits := hits.size() + 1
		for tick in 20:
			await probe.ticked
			if hits.size() == expected_hits:
				break
		assert_int(hits.size()).is_equal(expected_hits)
		var burst = _visible_effect(feedback, false)
		var number = _visible_effect(feedback, true)
		assert_bool(prewarmed.has(burst.get_instance_id())).is_true()
		assert_bool(prewarmed.has(number.get_instance_id())).is_true()
		used[burst.get_instance_id()] = true
		used[number.get_instance_id()] = true
		assert_vector(hits.back()).is_equal(enemy.get_visual_anchor())
		assert_vector(burst.global_position).is_equal(hits.back())
		assert_vector(number.global_position).is_equal(enemy.get_visual_anchor() + Vector2(-8, -24))
		assert_str(number.text).is_equal(str(Player.DEFAULT_ATTACK_DAMAGE))
		assert_int(room.get_pool_stats().hit_burst.active).is_equal(1)
		assert_int(room.get_pool_stats().damage_number.active).is_equal(1)
		var start_y: float = number.position.y
		var frozen_ticks := room.get_hit_stop_remaining_ticks()
		assert_int(frozen_ticks).is_greater(0)
		for tick in 40:
			await probe.ticked
			if tick < frozen_ticks:
				assert_bool(room.is_combat_tick_frozen()).is_true()
				assert_int(burst.age).is_zero()
				assert_int(number.age).is_zero()
				assert_float(number.position.y).is_equal(start_y)
			elif tick == frozen_ticks:
				assert_int(burst.age).is_equal(1)
				assert_int(number.age).is_equal(1)
			elif tick == frozen_ticks + 2:
				assert_bool(burst.visible).is_false()
				assert_float(number.position.y).is_equal(start_y - 1)
				assert_bool(number.visible).is_true()
			elif tick == frozen_ticks + 15:
				assert_bool(number.visible).is_false()
		assert_int(room.get_pool_stats().hit_burst.active).is_zero()
		assert_int(room.get_pool_stats().damage_number.active).is_zero()
	assert_int(combat.get_hit_count()).is_equal(3)
	assert_int(created.size()).is_zero()
	print("POOL hits=%d prewarmed=%d used=%d new=%d final=%s" % [
		combat.get_hit_count(), prewarmed.size(), used.size(), created.size(), room.get_pool_stats()
	])


func _visible_effect(feedback: Node, number: bool) -> CanvasItem:
	for effect in feedback.get_children():
		if effect.visible and (effect is Label) == number:
			return effect
	return null


func test_overlapping_feedback_recycles_oldest_and_room_reset_keeps_capacity() -> void:
	var runner := scene_runner(ROOM)
	var room := runner.scene() as BattleRoom
	var feedback := room.get_node("HitFeedback")
	feedback.show_hit(1, Vector2.ZERO)
	var burst := _visible_effect(feedback, false)
	var number := _visible_effect(feedback, true) as Label
	for i in range(2, 41):
		feedback.show_hit(i, Vector2(i, 0))
	var stats := room.get_pool_stats()
	assert_int(stats.hit_burst.active).is_equal(16)
	assert_int(stats.hit_burst.capacity).is_equal(16)
	assert_int(stats.damage_number.active).is_equal(12)
	assert_int(stats.damage_number.capacity).is_equal(12)
	assert_str(number.text).is_equal("37")
	assert_vector(burst.global_position).is_equal(Vector2(33, 0))
	assert_int(stats.enemy.capacity).is_equal(8)
	var enemy := room.get_enemy()
	room.get_player().register_attack_target(enemy)
	enemy.take_damage(1, Vector2.ZERO)
	room.clear_pools()
	for pool in room.get_pool_stats().values():
		assert_int(pool.active).is_zero()
	room.respawn_enemy_now()
	assert_that(room.get_enemy()).is_same(enemy)
	assert_bool(room.get_player().is_attack_target_resolved(enemy)).is_false()
	assert_int(enemy.get_health()).is_equal(enemy.max_health)
	assert_int(room.get_pool_stats().enemy.capacity).is_equal(8)
	assert_int(feedback.get_child_count()).is_equal(28)


func test_freeing_room_disposes_all_idle_and_active_instances() -> void:
	var room := load(ROOM).instantiate() as BattleRoom
	add_child(room)
	var ids: Array[int] = []
	for parent_name in ["IdleEnemies", "Enemies", "HitFeedback"]:
		for item in room.get_node(parent_name).get_children():
			ids.append(item.get_instance_id())
	room.get_node("HitFeedback").show_hit(1, Vector2.ZERO)
	room.free()
	assert_int(ids.size()).is_equal(36)
	for id in ids:
		assert_bool(is_instance_id_valid(id)).is_false()


func test_capacity_edit_replays_without_replacing_the_current_enemy() -> void:
	var room := scene_runner(ROOM).scene() as BattleRoom
	var player := room.get_player()
	var enemy := room.get_enemy()
	var feedback := room.get_node("HitFeedback") as HitFeedback
	player._slash.start(1)
	player.register_attack_target(enemy)
	enemy.take_damage(1, Vector2.ZERO)
	var health := enemy.get_health()
	feedback.show_hit(1, Vector2.ZERO)
	var oldest := _visible_effect(feedback, false).get_instance_id()
	feedback.show_hit(2, Vector2(20, 0))
	feedback.show_hit(3, Vector2(30, 0))

	room.panel.open()
	var index := room.panel._fields.find("pool.hit_burst.initial_capacity")
	assert_int(index).is_greater_equal(0)
	room.panel.select_relative(index - room.panel._index)
	room.panel._value.text = "2"
	room.panel._value.text_submitted.emit("2")
	assert_int(room.get_pool_stats().hit_burst.capacity).is_equal(2)
	assert_int(room.get_pool_stats().hit_burst.active).is_equal(2)
	assert_int(room.get_pool_stats().hit_burst.peak).is_equal(3)
	assert_bool(is_instance_id_valid(oldest)).is_false()
	assert_vector(_visible_effect(feedback, false).position).is_equal(Vector2(20, 0))

	var preset := room.parameters.snapshot()
	preset["pool.damage_number.initial_capacity"] = 1
	preset["pool.enemy.initial_capacity"] = 1
	preset["pool.enemy.allow_growth"] = 0
	assert_bool(room.panel.import_json(JSON.stringify(preset))).is_true()
	assert_that(room.get_enemy()).is_same(enemy)
	assert_int(enemy.get_health()).is_equal(health)
	assert_bool(player.register_attack_target(enemy)).is_false()
	assert_int(feedback.get_child_count()).is_equal(3)
	assert_str((_visible_effect(feedback, true) as Label).text).is_equal("3")

	var fresh := scene_runner(ROOM).scene() as BattleRoom
	var fresh_enemy := fresh.get_enemy()
	assert_bool(fresh.panel.import_json(room.panel.export_json())).is_true()
	assert_str(fresh.panel.export_json()).is_equal(room.panel.export_json())
	assert_that(fresh.get_enemy()).is_same(fresh_enemy)
	for pool: String in ["hit_burst", "damage_number", "enemy"]:
		assert_int(fresh.get_pool_stats()[pool].capacity).is_equal(room.get_pool_stats()[pool].capacity)
	assert_int(room.get_pool_stats().enemy.capacity).is_equal(1)

	room.request_room_reset()
	await get_tree().create_timer(0.0, true, true).timeout
	assert_that(room.get_enemy()).is_same(enemy)
	assert_bool(player.is_attack_target_resolved(enemy)).is_false()
	assert_int(enemy.get_health()).is_equal(enemy.get_max_health())
	assert_int(room.get_pool_stats().hit_burst.capacity).is_equal(2)
	assert_int(room.get_pool_stats().damage_number.capacity).is_equal(1)
	assert_int(room.get_pool_stats().enemy.capacity).is_equal(1)
	assert_int(room.get_pool_stats().hit_burst.active).is_zero()
	assert_int(room.get_pool_stats().damage_number.active).is_zero()


func test_feedback_growth_honors_caps_and_can_be_disabled_in_the_room() -> void:
	var room := scene_runner(ROOM).scene() as BattleRoom
	var feedback := room.get_node("HitFeedback") as HitFeedback
	var preset := room.parameters.snapshot()
	preset["pool.hit_burst.initial_capacity"] = 1
	preset["pool.hit_burst.allow_growth"] = 1
	preset["pool.damage_number.initial_capacity"] = 2
	preset["pool.damage_number.allow_growth"] = 1
	preset["pool.enemy.initial_capacity"] = 10
	assert_bool(room.panel.import_json(JSON.stringify(preset))).is_true()
	assert_int(room.get_pool_stats().enemy.capacity).is_equal(10)
	feedback.show_hit(1, Vector2.ZERO)
	feedback.show_hit(2, Vector2.ZERO)
	assert_int(room.get_pool_stats().hit_burst.capacity).is_equal(2)
	assert_int(room.get_pool_stats().damage_number.capacity).is_equal(2)
	for i in range(3, 33):
		feedback.show_hit(i, Vector2(i, 0))
	assert_int(room.get_pool_stats().hit_burst.capacity).is_equal(16)
	assert_int(room.get_pool_stats().damage_number.capacity).is_equal(12)
	assert_bool(room.parameters.edit("pool.hit_burst.allow_growth", 0)).is_true()
	assert_bool(room.parameters.edit("pool.damage_number.allow_growth", 0)).is_true()
	feedback.show_hit(33, Vector2(33, 0))
	assert_int(feedback.get_child_count()).is_equal(3)
	assert_vector(_visible_effect(feedback, false).position).is_equal(Vector2(33, 0))
	assert_str((_visible_effect(feedback, true) as Label).text).is_equal("32")
	assert_int(room.get_pool_stats().hit_burst.active).is_equal(1)
	assert_int(room.get_pool_stats().damage_number.active).is_equal(2)


func test_out_of_range_pool_presets_are_atomic() -> void:
	var room := scene_runner(ROOM).scene() as BattleRoom
	var before := room.panel.export_json()
	var invalid := {
		"pool.hit_burst.initial_capacity": 17,
		"pool.damage_number.initial_capacity": 13,
		"pool.enemy.initial_capacity": 17,
		"pool.enemy.allow_growth": 2,
		"pool.hit_burst.allow_growth": 0.5,
		"pool.damage_number.allow_growth": true,
	}
	for key: String in invalid:
		var preset := room.parameters.snapshot()
		preset["player.max_speed"] = 130
		preset[key] = invalid[key]
		assert_bool(room.panel.import_json(JSON.stringify(preset))).is_false()
		assert_str(room.panel.export_json()).is_equal(before)
	assert_bool(room.parameters.edit("pool.enemy.initial_capacity", 0)).is_false()
	assert_int(room.get_node("HitFeedback").get_child_count()).is_equal(28)


func test_preset_from_before_pool_fields_restores_pool_defaults() -> void:
	var room := scene_runner(ROOM).scene() as BattleRoom
	var old_preset := room.parameters.snapshot()
	for key: String in old_preset.keys():
		if key.begins_with("pool."):
			old_preset.erase(key)
	old_preset["player.max_speed"] = 130
	assert_bool(room.parameters.edit("pool.hit_burst.initial_capacity", 2)).is_true()
	assert_bool(room.panel.import_json(JSON.stringify(old_preset))).is_true()
	assert_int(room.get_pool_stats().hit_burst.capacity).is_equal(16)
	assert_float(room.get_player().max_speed).is_equal(130.0)

	var incomplete := room.parameters.snapshot()
	incomplete.erase("pool.damage_number.allow_growth")
	assert_bool(room.panel.import_json(JSON.stringify(incomplete))).is_false()


func test_standalone_feedback_prewarms_and_zero_capacity_suppresses_effects() -> void:
	var feedback := scene_runner("res://scenes/effects/hit_feedback.tscn").scene() as HitFeedback
	feedback.show_hit(1, Vector2.ZERO)
	assert_int(feedback.pool_stats().hit_burst.active).is_equal(1)
	assert_int(feedback.pool_stats().damage_number.active).is_equal(1)
	var parameters := FeelParameters.new({
		"pool.hit_burst.initial_capacity": 0, "pool.hit_burst.allow_growth": 0,
		"pool.damage_number.initial_capacity": 0, "pool.damage_number.allow_growth": 0,
	})
	feedback.configure_pools(parameters)
	feedback.show_hit(2, Vector2.ZERO)
	assert_int(feedback.get_child_count()).is_zero()
	assert_bool(feedback.is_physics_processing()).is_false()
