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
		assert_bool(Rect2(Vector2.ZERO, Vector2(640, 360)).encloses(control.get_global_rect())).is_true()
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


func test_scene_bounds_survive_both_load_orders_and_room_binding() -> void:
	var scene: Node2D = auto_free(preload("res://tests/fixtures/scene_bounds.tscn").instantiate())
	var camera: FollowCamera = scene.get_node("Camera")
	var enemy: Enemy = scene.get_node("Enemy")
	assert_float(camera.min_x).is_equal(600.0)
	assert_float(camera.max_x).is_equal(800.0)
	assert_float(enemy.field_min_x).is_equal(-300.0)
	assert_float(enemy.field_max_x).is_equal(-100.0)
	var shared := FeelParameters.new()
	# 敌人池先绑定再入树，相机由房间在子节点 ready 后绑定。
	enemy.bind_parameters(shared)
	add_child(scene)
	camera.bind_parameters(shared)
	assert_float(camera.position.x).is_equal(600.0)
	assert_float(shared.read("camera.min_x")).is_equal(600.0)
	assert_float(shared.read("camera.max_x")).is_equal(800.0)
	assert_float(shared.read("enemy.field_min_x")).is_equal(-300.0)
	assert_float(shared.read("enemy.field_max_x")).is_equal(-100.0)
	var before := shared.snapshot()
	var reversed := before.duplicate()
	reversed["camera.max_x"] = 900.0
	reversed["enemy.field_min_x"] = 0.0
	assert_bool(shared.restore(reversed)).is_false()
	assert_dict(shared.snapshot()).is_equal(before)


func test_active_damage_timers_use_elapsed_ticks_without_restarting() -> void:
	var room := _new_room()
	var player := room.get_player()
	var enemy := room.get_enemy()
	assert_bool(player.take_damage(1, enemy.position)).is_true()
	assert_bool(enemy.take_damage(1, player.position)).is_true()
	enemy.notify_contact_landed()
	player._physics_process(1.0 / 60.0)
	enemy._physics_process(1.0 / 60.0)
	var values := room.parameters.snapshot()
	for step in [[80, 79], [4, 3], [0, 0], [80, 0]]:
		for key in ["player.invulnerability_ticks", "enemy.contact_cooldown_ticks",
				"player.hitstun_ticks", "enemy.hitstun_ticks"]:
			values[key] = step[0]
		assert_bool(room.panel.import_json(JSON.stringify(values))).is_true()
		var remaining: int = step[1]
		assert_int(player.get_invulnerable_ticks()).is_equal(remaining)
		assert_int(enemy.get_contact_cooldown_ticks()).is_equal(remaining)
		assert_int(player.get_hitstun_ticks()).is_equal(remaining)
		assert_int(enemy.get_hitstun_ticks()).is_equal(remaining)
	assert_bool(enemy.can_contact_attack()).is_true()
	assert_bool(player.take_damage(1, enemy.position)).is_true()


func test_hot_changes_during_hit_stop_hold_visuals_until_combat_resumes() -> void:
	var room := _new_room()
	var player := room.get_player()
	var enemy := room.get_enemy()
	var visual: Node2D = player.get_node("Visual")
	assert_bool(player.take_damage(1, enemy.position)).is_true()
	assert_bool(enemy.take_damage(1, player.position)).is_true()
	assert_bool(room.parameters.edit("player.invulnerability_ticks", 3)).is_true()
	assert_bool(room.parameters.edit("player.invulnerability_blink_interval_ticks", 1)).is_true()
	assert_bool(visual.visible).is_false()
	assert_float(enemy.get_visual_flash()).is_equal(1.0)
	room.request_hit_stop(HitStopTable.Level.LIGHT)
	var registered := room.get_hit_stop_remaining_ticks()
	var values := room.parameters.snapshot()
	values["stop.light_ticks"] = 0
	values["player.invulnerability_ticks"] = 0
	values["enemy.hitstun_ticks"] = 0
	assert_bool(room.parameters.restore(values)).is_true()
	assert_int(room.get_hit_stop_remaining_ticks()).is_equal(registered)
	assert_bool(player.is_invulnerable()).is_false()
	assert_bool(enemy.is_in_hitstun()).is_false()
	assert_bool(visual.visible).is_false()
	assert_float(enemy.get_visual_flash()).is_equal(1.0)
	for tick in registered + 1:
		room._physics_process(1.0 / 60.0)
		player._physics_process(1.0 / 60.0)
		enemy._physics_process(1.0 / 60.0)
		assert_bool(visual.visible).is_equal(tick == registered)
		assert_float(enemy.get_visual_flash()).is_equal(0.0 if tick == registered else 1.0)


func test_bound_component_setters_cannot_mutate_shared_parameters_while_panel_can() -> void:
	var room := _new_room()
	var player := room.get_player()
	var enemy := room.get_enemy()
	var camera := room.get_node("Camera") as FollowCamera
	var spawner := room.get_node("EnemySpawn") as EnemySpawnPoint
	var before := room.parameters.snapshot()
	var changed_count := [0]
	room.parameters.changed.connect(func(_previous: Dictionary) -> void: changed_count[0] += 1)

	player.max_speed = 43.0
	enemy.move_speed = 99.0
	enemy.field_min_x = 123.0
	camera.deadzone_width = 77.0
	camera.min_x = 123.0
	room.hit_stop_table.light_ticks = 9
	spawner.respawn_delay_ticks = 12

	assert_int(changed_count[0]).is_zero()
	assert_dict(room.parameters.snapshot()).is_equal(before)
	assert_float(player.max_speed).is_equal(float(before["player.max_speed"]))
	assert_float(enemy.move_speed).is_equal(float(before["enemy.move_speed"]))
	assert_float(camera.deadzone_width).is_equal(float(before["camera.deadzone_width"]))
	assert_int(room.hit_stop_table.light_ticks).is_equal(int(before["stop.light_ticks"]))
	assert_int(spawner.respawn_delay_ticks).is_equal(int(before["spawn.respawn_delay_ticks"]))

	room.panel._index = room.panel._fields.find("player.max_speed")
	room.panel._show_field()
	room.panel._value.text = "43"
	room.panel._value.text_submitted.emit("43")
	assert_int(changed_count[0]).is_equal(1)
	assert_float(float(room.parameters.read("player.max_speed"))).is_equal(43.0)
	assert_float(player.max_speed).is_equal(43.0)

	var standalone_player: Player = auto_free(preload("res://scenes/actors/player.tscn").instantiate())
	standalone_player.max_speed = 43.0
	assert_float(standalone_player.max_speed).is_equal(43.0)
