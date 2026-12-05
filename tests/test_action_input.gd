extends GdUnitTestSuite

const MOVEMENT_BINDINGS := {
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
}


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
