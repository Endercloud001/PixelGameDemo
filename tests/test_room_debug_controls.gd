extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"


class CountingInput extends InputSource:
	var polls := 0
	var actions := ActionState.new()

	func poll(_tick: int) -> ActionState:
		polls += 1
		return actions


var _room: BattleRoom
var _player: Player
var _panel: FeelPanel
var _controls: TouchControls


func before_test() -> void:
	_room = scene_runner(ROOM).scene() as BattleRoom
	_player = _room.get_player()
	_panel = _room.panel
	_controls = _room.get_node("TouchControls") as TouchControls


func _key(code: Key, echo := false, unicode := 0) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.echo = echo
	event.unicode = unicode
	_room.get_viewport().push_input(event, true)


func _touch(index: int, point: Vector2, pressed := true, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	event.canceled = canceled
	_room.get_viewport().push_input(event, true)


func _tap(control: Control) -> void:
	var point := control.get_global_rect().get_center()
	_touch(0, point)
	_touch(0, point, false)


func _button(caption: String) -> Button:
	for button: Button in _panel.find_children("*", "Button", true, false):
		if button.text == caption:
			return button
	return null


func _ticks(count: int) -> void:
	for i in count:
		# 物理计时器在本 tick 的节点回调与 deferred 之后发信号。
		await get_tree().create_timer(0.0, true, true).timeout


func _step() -> void:
	_key(KEY_F3)
	await _ticks(1)


func test_f3_runs_one_full_tick_and_preserves_hit_stop_order() -> void:
	var source := CountingInput.new()
	_player.set_input_source(source)
	await _ticks(2)
	source.actions.attack_pressed = true
	await _ticks(1)
	source.actions.attack_pressed = false
	_key(KEY_F3)
	var enemy := _room.get_enemy()
	var camera := _room.get_node("Camera") as FollowCamera
	_player.global_position.x = 250
	_player.take_damage(1, enemy.global_position)
	_room.parameters.edit("stop.medium_ticks", 2)
	_room.request_hit_stop(HitStopTable.Level.MEDIUM)
	var feedback := _room.get_node("HitFeedback")
	feedback.show_hit(1, enemy.global_position)
	var number := feedback.get_child(-1)
	var polls := source.polls
	var position := _player.global_position
	var enemy_x := enemy.position.x
	var camera_position := camera.global_position
	var slash_frame := _player.get_slash_phase_frame()
	var invulnerability := _player.get_invulnerable_ticks()
	_key(KEY_F3, true)
	await _ticks(5)
	assert_int(source.polls).is_equal(polls)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(2)
	assert_int(_player.get_invulnerable_ticks()).is_equal(invulnerability)
	assert_int(number.age).is_zero()
	assert_vector(camera.global_position).is_equal(camera_position)

	source.actions.jump_pressed = true
	source.actions.attack_pressed = true
	await _step()
	var buffers := _player.get_window_readings()
	assert_int(buffers.jump).is_greater(0)
	assert_int(buffers.attack).is_greater(0)
	source.actions = ActionState.new()
	await _ticks(4)
	assert_dict(_player.get_window_readings()).is_equal(buffers)
	assert_int(source.polls).is_equal(polls + 1)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(1)
	await _step()
	assert_int(_room.get_hit_stop_remaining_ticks()).is_zero()
	assert_bool(_room.is_combat_tick_frozen()).is_true()
	assert_int(_player.get_window_readings().jump).is_equal(buffers.jump - 1)
	assert_int(_player.get_window_readings().attack).is_equal(buffers.attack - 1)
	assert_int(_player.get_invulnerable_ticks()).is_equal(invulnerability - 2)
	assert_int(_player.get_slash_phase_frame()).is_equal(slash_frame)
	assert_vector(_player.global_position).is_equal(position)
	assert_float(enemy.position.x).is_equal(enemy_x)
	assert_vector(camera.global_position).is_equal(camera_position)
	assert_int(number.age).is_zero()

	await _step()
	assert_int(source.polls).is_equal(polls + 3)
	assert_int(_player.get_slash_phase_frame()).is_equal(slash_frame + 1)
	assert_float(enemy.position.x).is_equal_approx(enemy_x - enemy.move_speed / 60.0, 0.001)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(camera.global_position.x).is_greater(camera_position.x)
	assert_int(number.age).is_equal(1)
	_key(KEY_F1)
	await get_tree().process_frame
	_tap(_button("Resume"))
	await _ticks(2)
	assert_bool(_room.is_debug_paused()).is_false()
	assert_int(source.polls).is_equal(polls + 5)


func test_coyote_respawn_and_both_reset_commands_wait_for_explicit_steps() -> void:
	var source := CountingInput.new()
	_player.set_input_source(source)
	_player.position = Vector2(176, 98)
	await _ticks(2)
	source.actions = ActionState.of_axis(1)
	for i in 20:
		await _ticks(1)
		if _player.get_window_readings().coyote > 0:
			break
	_key(KEY_F3)
	var coyote: int = _player.get_window_readings().coyote
	assert_int(coyote).is_greater(1)
	var enemy := _room.get_enemy()
	var spawner := _room.get_node("EnemySpawn") as EnemySpawnPoint
	_room.parameters.edit("spawn.respawn_delay_ticks", 3)
	_room.parameters.edit("enemy.death_fade_ticks", 1)
	enemy.take_damage(enemy.get_health(), _player.global_position)
	await _ticks(4)
	assert_int(_player.get_window_readings().coyote).is_equal(coyote)
	assert_that(_room.get_enemy()).is_same(enemy)
	await _step()
	assert_int(_player.get_window_readings().coyote).is_equal(coyote - 1)
	assert_that(_room.get_enemy()).is_null()
	await _ticks(4)
	assert_that(_room.get_enemy()).is_null()
	await _step()
	await _step()
	assert_that(_room.get_enemy()).is_null()
	await _step()
	assert_that(_room.get_enemy()).is_same(enemy)

	_key(KEY_F1)
	await get_tree().process_frame
	_room.parameters.edit("player.max_health", 5)
	var polls := source.polls
	_key(KEY_R)
	await _ticks(2)
	_assert_paused_spawn(polls, source)
	_player.position.x = 350
	_tap(_button("Reset R"))
	await _ticks(2)
	_assert_paused_spawn(polls, source)

	_room.parameters.edit("stop.heavy_ticks", 2)
	_player.position.x = 350
	_player.take_damage(_player.get_health(), enemy.global_position)
	await _step()
	assert_int(_player.get_health()).is_zero()
	assert_float(_player.position.x).is_equal(350)
	await _step()
	_assert_paused_spawn(polls + 2, source)


func _assert_paused_spawn(polls: int, source: CountingInput) -> void:
	assert_bool(_room.is_debug_paused()).is_true()
	assert_int(source.polls).is_equal(polls)
	assert_int(_player.get_health()).is_equal(5)
	assert_vector(_player.position).is_equal(Vector2(32, 150))
	assert_vector(_player.velocity).is_equal(Vector2.ZERO)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_zero()
	assert_int(_room.get_enemy().get_health()).is_equal(_room.get_enemy().get_max_health())


func _three(point: Vector2) -> void:
	for i in 3:
		_touch(i, point + Vector2(i * 3, 0))


func _release_three(point: Vector2) -> void:
	for i in 3:
		_touch(i, point, false)


func _hold(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func test_three_finger_hold_restarts_after_cancel_and_ignores_held_contacts_after_close() -> void:
	var blank := Vector2(140, 157)
	var attack := _controls.layout.attack_button.get_center()
	_key(KEY_F3)
	_three(blank)
	await _hold(0.37)
	_touch(2, blank, false, true)
	_touch(3, blank)
	await _hold(0.36)
	assert_bool(_panel.visible).is_false()
	await _hold(0.34)
	assert_bool(_panel.visible).is_true()
	await _hold(0.68)
	assert_bool(_panel.visible).is_true()
	_release_three(blank)
	_touch(3, blank, false)

	_three(blank)
	var drag := InputEventScreenDrag.new()
	drag.index = 2
	drag.position = Vector2(-5, blank.y)
	_room.get_viewport().push_input(drag, true)
	await _hold(0.67)
	assert_bool(_panel.visible).is_true()
	_release_three(blank)
	_three(blank)
	_controls.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_panel.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _hold(0.67)
	assert_int(_controls.get_active_touch_count()).is_zero()
	assert_bool(_panel.visible).is_true()

	_three(attack)
	await _hold(0.67)
	assert_bool(_panel.visible).is_false()
	assert_int(_controls.get_active_touch_count()).is_equal(3)
	_touch(0, attack, false)
	_touch(0, attack)
	await _step()
	assert_bool(_player.is_slashing()).is_false()
	_release_three(attack)
	_touch(0, attack)
	await _step()
	assert_bool(_player.is_slashing()).is_true()
	_touch(0, attack, false)


func test_raw_touch_edits_and_reaches_all_panel_commands() -> void:
	_key(KEY_F1)
	await get_tree().process_frame
	_tap(_button("Pause F3"))
	await get_tree().process_frame
	assert_bool(_room.is_debug_paused()).is_true()
	var enemy_x := _room.get_enemy().position.x
	_tap(_button("Step F3"))
	await _ticks(3)
	assert_float(_room.get_enemy().position.x).is_equal_approx(enemy_x - _room.get_enemy().move_speed / 60.0, 0.001)
	_tap(_button("Boxes F2"))
	assert_bool(_room.get_node("HitboxOverlay").is_enabled()).is_true()

	var initial_index := _panel._index
	_tap(_button("<"))
	assert_int(_panel._index).is_equal(_panel._fields.size() - 1)
	for i in _panel._fields.size():
		_tap(_button(">"))
		assert_int(_panel._index).is_equal(i)
	_tap(_button(">"))
	assert_int(_panel._index).is_equal(initial_index)
	_panel._value.release_focus()
	var value_point := _panel._value.get_global_rect().get_center()
	_touch(0, value_point)
	_touch(0, value_point, false, true)
	assert_bool(_panel._value.has_focus()).is_false()
	_tap(_panel._value)
	assert_bool(_panel._value.has_focus()).is_true()
	_key(KEY_3, false, 51)
	_key(KEY_1, false, 49)
	_tap(_button("Apply"))
	var field: String = _panel._fields[initial_index]
	assert_float(float(_room.parameters.read(field))).is_equal(31.0)

	var path := FeelPanel.PRESET_PATH
	var existed := FileAccess.file_exists(path)
	var backup := FileAccess.get_file_as_bytes(path) if existed else PackedByteArray()
	_tap(_button("Save F5"))
	_room.parameters.edit(field, 32)
	_tap(_button("Load F9"))
	if existed:
		var previous := FileAccess.open(path, FileAccess.WRITE)
		previous.store_buffer(backup)
	else:
		DirAccess.remove_absolute(path)
	assert_float(float(_room.parameters.read(field))).is_equal(31.0)

	_tap(_button("Close F1"))
	assert_bool(_panel.visible).is_false()
	assert_bool(_room.is_debug_paused()).is_true()


func test_mouse_press_over_panel_never_becomes_an_attack_on_close() -> void:
	_key(KEY_F1)
	_player.set_input_source(DeviceInputSource.new())
	_key(KEY_F3)
	await get_tree().process_frame
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = _room.get_viewport().get_final_transform() * _button("Close F1").get_global_rect().get_center()
	Input.parse_input_event(mouse)
	Input.flush_buffered_events()
	await _step()
	assert_bool(_player.is_slashing()).is_false()
	_key(KEY_F1)
	await _step()
	assert_bool(_player.is_slashing()).is_false()
	mouse = mouse.duplicate()
	mouse.pressed = false
	Input.parse_input_event(mouse)
	Input.flush_buffered_events()
	mouse = mouse.duplicate()
	mouse.pressed = true
	Input.parse_input_event(mouse)
	Input.flush_buffered_events()
	await _step()
	assert_bool(_player.is_slashing()).is_true()
	mouse = mouse.duplicate()
	mouse.pressed = false
	Input.parse_input_event(mouse)
	Input.flush_buffered_events()


func test_paused_reset_refreshes_floor_camera_and_health_readouts() -> void:
	await _ticks(45)
	assert_bool(_player.is_grounded()).is_true()
	_key(KEY_F3)
	_key(KEY_F1)
	var values := _room.parameters.snapshot()
	values["camera.fixed_y"] = 90.75
	values["camera.min_x"] = 159.4
	values["camera.max_x"] = 159.6
	values["player.max_health"] = 5
	assert_bool(_panel.import_json(JSON.stringify(values))).is_true()
	_key(KEY_R)
	await _ticks(1)
	assert_bool(_player.is_grounded()).is_false()
	_panel._refresh_readings()
	assert_str(_panel._status.text).contains("Ground false")
	var camera := _room.get_node("Camera") as FollowCamera
	assert_bool(is_equal_approx(camera.position.x, 159.4)).is_true()
	assert_float(camera.position.y).is_equal(91.0)
	var hud := _room.get_node("HealthHud") as HealthHud
	assert_int(hud.get_filled_count()).is_equal(5)
	assert_bool(_player.take_damage(1, _room.get_enemy().global_position)).is_true()
	var count := hud.get_node("Lives/HealthCount") as Label
	assert_bool(count.visible).is_true()
	assert_str(count.text).is_equal("4 / 5")
