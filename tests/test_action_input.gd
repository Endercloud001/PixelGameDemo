extends GdUnitTestSuite

const MOVEMENT_BINDINGS := {
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
}

const JUMP_BINDINGS := {
	"jump": [KEY_SPACE],
}

const ATTACK_BINDINGS := {
	"attack": [KEY_J],
}


func after_test() -> void:
	Input.action_release("jump")
	Input.action_release("attack")


func _physical_keys(action: String) -> Array[int]:
	var keys: Array[int] = []
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			keys.append(event.physical_keycode if event.physical_keycode != 0 else event.keycode)
	return keys


func test_movement_actions_are_bound_to_arrow_keys_and_ad() -> void:
	for action in MOVEMENT_BINDINGS:
		assert_bool(InputMap.has_action(action)).override_failure_message(
			"动作映射缺少 %s" % action
		).is_true()
		var keys := _physical_keys(action)
		for key in MOVEMENT_BINDINGS[action]:
			assert_bool(keys.has(key)).override_failure_message(
				"%s 未绑定按键 %d" % [action, key]
			).is_true()


func test_jump_action_is_bound_to_space() -> void:
	for action in JUMP_BINDINGS:
		assert_bool(InputMap.has_action(action)).override_failure_message(
			"动作映射缺少 %s" % action
		).is_true()
		var keys := _physical_keys(action)
		for key in JUMP_BINDINGS[action]:
			assert_bool(keys.has(key)).override_failure_message(
				"%s 未绑定按键 %d" % [action, key]
			).is_true()


func test_keyboard_and_pointer_attacks_are_bound_to_j_and_the_left_mouse_button() -> void:
	for action in ATTACK_BINDINGS:
		assert_bool(InputMap.has_action(action)).override_failure_message(
			"动作映射缺少 %s" % action
		).is_true()
		var keys := _physical_keys(action)
		for key in ATTACK_BINDINGS[action]:
			assert_bool(keys.has(key)).override_failure_message(
				"%s 未绑定按键 %d" % [action, key]
			).is_true()

	var left_mouse_bound := false
	for event in InputMap.action_get_events("attack_mouse"):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			left_mouse_bound = true
	assert_bool(left_mouse_bound).override_failure_message(
		"attack_mouse 未绑定鼠标左键"
	).is_true()


func test_device_source_reports_attack_pressed_edge_once_per_press() -> void:
	Input.action_release("attack")
	var source := DeviceInputSource.new()

	var idle := source.poll(0)
	assert_bool(idle.attack_pressed).is_false()

	Input.action_press("attack")
	var pressed := source.poll(1)
	assert_bool(pressed.attack_pressed).is_true()

	var still_held := source.poll(2)
	assert_bool(still_held.attack_pressed).is_false()

	Input.action_release("attack")
	var released := source.poll(3)
	assert_bool(released.attack_pressed).is_false()


func test_device_source_reports_jump_held_and_pressed_edge_once_per_press() -> void:
	Input.action_release("jump")
	var source := DeviceInputSource.new()

	var idle := source.poll(0)
	assert_bool(idle.jump_held).is_false()
	assert_bool(idle.jump_pressed).is_false()

	Input.action_press("jump")
	var pressed := source.poll(1)
	assert_bool(pressed.jump_held).is_true()
	assert_bool(pressed.jump_pressed).is_true()

	var still_held := source.poll(2)
	assert_bool(still_held.jump_held).is_true()
	assert_bool(still_held.jump_pressed).is_false()

	Input.action_release("jump")
	var released := source.poll(3)
	assert_bool(released.jump_held).is_false()
	assert_bool(released.jump_pressed).is_false()


func test_action_state_clamps_axis_to_unit_range() -> void:
	assert_float(ActionState.of_axis(2.5).move_axis).is_equal(1.0)
	assert_float(ActionState.of_axis(-2.5).move_axis).is_equal(-1.0)
	assert_float(ActionState.of_axis(0.25).move_axis).is_equal(0.25)


func test_scripted_source_replays_one_frame_per_tick_then_rests() -> void:
	var frames: Array[ActionState] = [
		ActionState.of_axis(1.0),
		ActionState.of_axis(-0.5),
	]
	var source := ScriptedInputSource.new()
	source.set_frames(frames)

	assert_float(source.poll(0).move_axis).is_equal(1.0)
	assert_float(source.poll(1).move_axis).is_equal(-0.5)
	assert_float(source.poll(2).move_axis).is_equal(0.0)
