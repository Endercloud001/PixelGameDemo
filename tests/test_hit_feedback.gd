extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"
const FEEDBACK := preload("res://scenes/effects/hit_feedback.tscn")


class TickProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


class FrozenRoom extends Node2D:
	var frozen := true

	func is_hit_stop_active() -> bool:
		return frozen


func test_three_sword_hits_create_six_distinct_nodes_and_leave_none() -> void:
	var runner := scene_runner(ROOM)
	var room := runner.scene() as BattleRoom
	var feedback := room.get_node("HitFeedback") as Node2D
	feedback.position = Vector2(7, -3)
	var probe := TickProbe.new()
	room.add_child(probe)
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
		assert_int(feedback.get_child_count()).is_equal(2)
		if feedback.get_child_count() != 2:
			return
		var burst := feedback.get_child(0) as Node2D
		var number := feedback.get_child(1) as Label
		assert_vector(hits.back()).is_equal(enemy.get_visual_anchor())
		assert_vector(burst.global_position).is_equal(hits.back())
		assert_vector(number.global_position).is_equal(enemy.get_visual_anchor() + Vector2(-8, -24))
		assert_str(number.text).is_equal("1")
		for tick in 40:
			await probe.ticked
		assert_int(feedback.get_child_count()).is_equal(0)
	assert_int(combat.get_hit_count()).is_equal(3)
	var unique := {}
	for id in created:
		unique[id] = true
	assert_int(created.size()).is_equal(6)
	assert_int(unique.size()).is_equal(6)


func test_frozen_hit_shows_immediately_then_ages_only_on_unfrozen_ticks() -> void:
	var room: FrozenRoom = auto_free(FrozenRoom.new())
	add_child(room)
	var feedback := FEEDBACK.instantiate()
	room.add_child(feedback)
	var probe := TickProbe.new()
	room.add_child(probe)
	feedback.show_hit(1, Vector2(100, 80))
	var burst := feedback.get_child(0)
	var number := feedback.get_child(1) as Label
	var start_y := number.position.y
	for tick in 5:
		await probe.ticked
	assert_bool(burst.is_visible_in_tree()).is_true()
	assert_bool(number.is_visible_in_tree()).is_true()
	assert_float(number.position.y).is_equal(start_y)
	room.frozen = false
	for tick in 2:
		await probe.ticked
		assert_bool(burst.is_visible_in_tree()).is_true()
	await probe.ticked
	assert_bool(burst.is_queued_for_deletion()).is_true()
	assert_float(number.position.y).is_equal(start_y - 1)
	for tick in 12:
		await probe.ticked
	assert_bool(number.is_visible_in_tree()).is_true()
	await probe.ticked
	assert_bool(number.is_queued_for_deletion()).is_true()
	await probe.ticked
	assert_int(feedback.get_child_count()).is_equal(0)
