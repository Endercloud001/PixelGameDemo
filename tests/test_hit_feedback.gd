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
		assert_str(number.text).is_equal("1")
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
