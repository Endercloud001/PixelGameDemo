extends GdUnitTestSuite

const ROOM := preload("res://scenes/rooms/room_01.tscn")

func _new_room() -> BattleRoom:
	var room: BattleRoom = auto_free(ROOM.instantiate())
	add_child(room)
	return room


func test_f1_and_field_controls_fit_the_logical_viewport() -> void:
	var room := _new_room()
	var key := InputEventKey.new()
	key.keycode = KEY_F1
	key.pressed = true
	assert_bool(room.panel.visible).is_false()
	room.get_viewport().push_input(key)
	assert_bool(room.panel.visible).is_true()
	await get_tree().process_frame
	for control: Control in room.panel.find_children("*", "Control", true, false):
		assert_bool(Rect2(Vector2.ZERO, Vector2(320, 180)).encloses(control.get_global_rect())).is_true()
	key.keycode = KEY_PAGEDOWN
	room.get_viewport().push_input(key)
	var field := room.panel._fields[room.panel._index] as String
	room.panel._value.text = "31"
	room.panel._value.text_submitted.emit("31")
	assert_float(float(room.parameters.read(field))).is_equal(31.0)
	assert_str(room.panel._status.text).contains("enemy 1/1")
	assert_str(room.panel._status.text).contains("hit_burst 0/0")
	assert_str(room.panel._status.text).contains("damage_number 0/0")
	key.keycode = KEY_F1
	room.get_viewport().push_input(key)
	assert_bool(room.panel.visible).is_false()


func test_bad_import_preserves_every_field() -> void:
	var room := _new_room()
	var before := room.panel.export_json()
	assert_bool(room.panel.import_json("{")).is_false()
	for invalid in [false, null, "12", -1, 2.5, 1000000000]:
		var values := room.parameters.snapshot()
		values["player.max_speed"] = 130
		values["enemy.max_health"] = invalid
		assert_bool(room.panel.import_json(JSON.stringify(values))).is_false()
		assert_str(room.panel.export_json()).is_equal(before)
	var missing := room.parameters.snapshot()
	missing.erase("enemy.max_health")
	assert_bool(room.parameters.restore(missing)).is_false()
	var reversed := room.parameters.snapshot()
	reversed["camera.min_x"] = 700
	assert_bool(room.parameters.restore(reversed)).is_false()
	assert_str(room.panel.export_json()).is_equal(before)


func test_json_replays_in_a_new_room_and_reused_enemy() -> void:
	var room := _new_room()
	var values := room.parameters.snapshot()
	values["player.max_speed"] = 123.5
	values["enemy.max_health"] = 8
	values["spawn.x"] = 430
	values["player.attack_box.width"] = 41
	values["camera.deadzone_width"] = 12
	values["stop.medium_ticks"] = 2
	assert_bool(room.panel.import_json(JSON.stringify(values))).is_true()
	var fresh := _new_room()
	assert_bool(fresh.panel.import_json(room.panel.export_json())).is_true()
	assert_str(fresh.panel.export_json()).is_equal(room.panel.export_json())
	assert_float(fresh.get_player().max_speed).is_equal(123.5)
	assert_float(fresh.get_player().get_attack_base_box().size.x).is_equal(41.0)
	fresh.respawn_enemy_now()
	assert_int(fresh.get_enemy().get_health()).is_equal(8)
	assert_float(fresh.get_enemy().position.x).is_equal(430.0)
	assert_float(fresh.get_node("Camera").deadzone_width).is_equal(12.0)
	fresh.request_hit_stop(HitStopTable.Level.MEDIUM)
	assert_int(fresh.get_hit_stop_remaining_ticks()).is_equal(2)


func test_hot_changes_preserve_current_slash_target_and_window_history() -> void:
	var room := _new_room()
	var player := room.get_player()
	var slash: LongswordSlash = player._slash
	slash.start(1)
	assert_bool(slash.register_resolved_target(15)).is_true()
	player._coyote.notify_grounded()
	player._coyote.notify_left_ground(1)
	player._input_buffer.record(InputBuffer.JUMP, 1)
	var values := room.parameters.snapshot()
	values["player.attack_anticipation_ticks"] = 1
	values["player.coyote_window_ticks"] = 2
	values["player.jump_buffer_ticks"] = 3
	assert_bool(room.panel.import_json(JSON.stringify(values))).is_true()
	slash.advance()
	assert_bool(player.has_attack_box()).is_true()
	assert_bool(player.is_attack_target_resolved(15)).is_true()
	assert_bool(player._coyote.can_jump(3)).is_true()
	assert_bool(player._coyote.can_jump(4)).is_false()
	assert_bool(player._input_buffer.consume(InputBuffer.JUMP, 4)).is_true()
