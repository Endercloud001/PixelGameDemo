extends GdUnitTestSuite

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"

var _runner: GdUnitSceneRunner
var _room: BattleRoom
var _controls: TouchControls
var _source: InputSource
var _tick: int
var _window_size: Vector2i


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene()
	_controls = _room.get_node("TouchControls")
	var window := _room.get_window()
	_window_size = window.size
	window.size = Vector2i(1100, 540)
	var player := _room.get_player()
	player.set_physics_process(false)
	_source = player.get_input_source()
	_tick = 0


func after_test() -> void:
	_room.get_window().size = _window_size
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("jump")
	Input.action_release("attack")
	_source = null
	_controls = null
	_room = null
	_runner = null


func _screen_point(point: Vector2) -> Vector2:
	return _room.get_viewport().get_final_transform() * _controls.get_final_transform() * point


func _touch(index: int, point: Vector2, pressed: bool, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = _screen_point(point)
	event.pressed = pressed
	event.canceled = canceled
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _drag(index: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = _screen_point(point)
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _poll() -> ActionState:
	var frame := _source.poll(_tick)
	_tick += 1
	return frame


func test_joystick_deadzone_and_full_analog_axis_use_scaled_viewport_coordinates() -> void:
	var viewport_transform := _room.get_viewport().get_final_transform()
	assert_vector(viewport_transform.get_scale()).is_equal(Vector2(3, 3))
	assert_vector(viewport_transform.origin).is_equal(Vector2(70, 0))
	var black_bar := Vector2(-10, 40)
	_touch(1, black_bar, true)
	assert_int(_controls.get_active_touch_count()).is_equal(0)
	_touch(1, black_bar, false)
	var layout := _controls.layout
	var center := layout.joystick_center
	var radius := Vector2.RIGHT * layout.joystick_radius
	_touch(0, center, true)
	_drag(0, center + radius * 0.19)
	var resting := _poll()
	assert_float(resting.move_axis).is_equal(0.0)
	assert_bool(resting.attack_pressed).is_false()
	_drag(0, center + radius * 0.2)
	assert_float(_poll().move_axis).is_equal(0.0)
	_drag(0, center + radius * 0.6)
	assert_float(_poll().move_axis).is_equal_approx(0.5, 0.0001)
	_drag(0, center + radius)
	assert_float(_poll().move_axis).is_equal_approx(1.0, 0.0001)
	_drag(0, center - radius * 2.0)
	assert_float(_poll().move_axis).is_equal_approx(-1.0, 0.0001)
	_touch(0, center - radius * 2.0, false)
	assert_float(_poll().move_axis).is_equal(0.0)


func test_three_fingers_move_jump_and_attack_in_one_tick_then_release_independently() -> void:
	var layout := _controls.layout
	var center := layout.joystick_center
	var jump := layout.jump_button.get_center()
	var attack := layout.attack_button.get_center()
	_touch(0, center, true)
	_touch(1, jump, true)
	_touch(2, attack, true)
	_drag(0, center + Vector2.RIGHT * layout.joystick_radius)
	var first := _poll()
	assert_float(first.move_axis).is_equal_approx(1.0, 0.0001)
	assert_bool(first.jump_pressed).is_true()
	assert_bool(first.jump_held).is_true()
	assert_bool(first.attack_pressed).is_true()

	_drag(1, attack)
	_drag(0, jump)
	var held := _poll()
	assert_bool(held.jump_held).is_true()
	assert_bool(held.jump_pressed).is_false()
	assert_bool(held.attack_pressed).is_false()
	assert_float(held.move_axis).is_greater(0.9)

	_touch(1, attack, false)
	_touch(2, attack, false, true)
	var released := _poll()
	assert_bool(released.jump_held).is_false()
	assert_bool(released.attack_pressed).is_false()
	assert_float(released.move_axis).is_greater(0.9)
	_touch(2, attack, true)
	assert_bool(_poll().attack_pressed).is_true()
	_touch(0, jump, false, true)
	assert_float(_poll().move_axis).is_equal(0.0)
	_touch(2, attack, false)
	assert_int(_controls.get_active_touch_count()).is_equal(0)


func test_touch_release_preserves_keyboard_action_and_does_not_repeat_the_edge() -> void:
	var jump := _controls.layout.jump_button.get_center()
	_touch(0, jump, true)
	assert_bool(_poll().jump_pressed).is_true()

	Input.action_press("jump")
	_touch(0, jump, false)
	var keyboard_held := _poll()
	assert_bool(keyboard_held.jump_held).is_true()
	assert_bool(keyboard_held.jump_pressed).is_false()
	Input.action_release("jump")
	assert_bool(_poll().jump_held).is_false()

	Input.action_press("move_right")
	var layout := _controls.layout
	_touch(0, layout.joystick_center, true)
	_drag(0, layout.joystick_center + Vector2.LEFT * layout.joystick_radius)
	assert_float(_poll().move_axis).is_equal_approx(0.0, 0.0001)
	_touch(0, layout.joystick_center, false)
	assert_float(_poll().move_axis).is_equal(1.0)


func test_layout_can_move_and_resize_hit_areas() -> void:
	var previous_attack := _controls.layout.attack_button.get_center()
	var layout := _controls.layout.duplicate() as TouchControlLayout
	layout.attack_button = Rect2(166, 92, 15, 18)
	_controls.layout = layout
	_controls.offset = Vector2(8, 4)
	_touch(0, previous_attack, true)
	assert_bool(_poll().attack_pressed).is_false()
	_touch(0, previous_attack, false)

	_touch(0, layout.attack_button.end, true)
	assert_bool(_poll().attack_pressed).is_false()
	_touch(0, layout.attack_button.end, false)
	_touch(0, layout.attack_button.get_center(), true)
	assert_bool(_poll().attack_pressed).is_true()
	_touch(0, layout.attack_button.get_center(), false)


func test_disabling_gameplay_clears_captures_but_keeps_gesture_contacts() -> void:
	var layout := _controls.layout
	var jump := layout.jump_button.get_center()
	var attack := layout.attack_button.get_center()
	var blank := Vector2(160, 50)
	_touch(0, jump, true)
	_touch(1, attack, true)
	_touch(2, blank, true)
	assert_int(_controls.get_active_touch_count()).is_equal(3)
	_controls.set_gameplay_enabled(false)
	var disabled := _poll()
	assert_bool(disabled.jump_held).is_false()
	assert_bool(disabled.attack_pressed).is_false()
	assert_int(_controls.get_active_touch_count()).is_equal(3)

	_controls.set_gameplay_enabled(true)
	_drag(2, jump)
	assert_bool(_poll().jump_held).is_false()
	_touch(0, jump, false, true)
	_touch(0, jump, true)
	assert_bool(_poll().jump_pressed).is_true()
	_touch(0, jump, false)
	_touch(1, attack, false)
	_touch(2, blank, false)
	assert_int(_controls.get_active_touch_count()).is_equal(0)


func test_focus_loss_releases_touches_and_physical_mouse_still_attacks() -> void:
	var layout := _controls.layout
	var jump := layout.jump_button.get_center()
	var attack := layout.attack_button.get_center()
	_touch(0, jump, true)
	_touch(1, attack, true)
	_touch(2, layout.joystick_center + Vector2.RIGHT * layout.joystick_radius * 0.9, true)
	assert_bool(_poll().jump_held).is_true()
	_controls.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	var cleared := _poll()
	assert_int(_controls.get_active_touch_count()).is_equal(0)
	assert_bool(cleared.jump_held).is_false()
	assert_float(cleared.move_axis).is_equal(0.0)

	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	assert_bool(_poll().attack_pressed).is_true()
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	assert_bool(_poll().attack_pressed).is_false()


func test_retouch_after_lifecycle_reset_reports_both_edges_before_any_poll() -> void:
	var jump := _controls.layout.jump_button.get_center()
	var attack := _controls.layout.attack_button.get_center()
	for interruption in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_touch(0, jump, true)
		_touch(1, attack, true)
		var initial := _poll()
		assert_bool(initial.jump_pressed).is_true()
		assert_bool(initial.attack_pressed).is_true()

		_controls.notification(interruption)
		_controls.notification(NOTIFICATION_APPLICATION_RESUMED)
		_touch(0, jump, true)
		_touch(1, attack, true)
		var resumed := _poll()
		assert_bool(resumed.jump_pressed).override_failure_message("恢复前没有 poll，重新触跳应有按下沿").is_true()
		assert_bool(resumed.attack_pressed).override_failure_message("恢复前没有 poll，重新触攻应有按下沿").is_true()
		assert_bool(resumed.jump_held).is_true()

		Input.action_press("jump")
		Input.action_press("attack")
		_controls.notification(interruption)
		_controls.notification(NOTIFICATION_APPLICATION_RESUMED)
		_touch(0, jump, true)
		_touch(1, attack, true)
		var keyboard_held := _poll()
		assert_bool(keyboard_held.jump_pressed).is_false()
		assert_bool(keyboard_held.attack_pressed).is_false()
		assert_bool(keyboard_held.jump_held).is_true()

		_controls.notification(interruption)
		Input.action_release("jump")
		Input.action_release("attack")
		_controls.notification(NOTIFICATION_APPLICATION_RESUMED)
		_touch(0, jump, true)
		_touch(1, attack, true)
		var after_key_release := _poll()
		assert_bool(after_key_release.jump_pressed).is_true()
		assert_bool(after_key_release.attack_pressed).is_true()

		_touch(0, jump, false)
		_touch(1, attack, false)
		_poll()


func test_touch_state_follows_the_current_player_input_source() -> void:
	var player := _room.get_player()
	var layout := _controls.layout
	var jump := layout.jump_button.get_center()
	var attack := layout.attack_button.get_center()
	_touch(0, layout.joystick_center, true)
	_drag(0, layout.joystick_center + Vector2.RIGHT * layout.joystick_radius)
	_touch(1, jump, true)
	_touch(2, attack, true)
	var replacement := DeviceInputSource.new()
	player.set_input_source(replacement)
	var detached := _poll()
	assert_float(detached.move_axis).override_failure_message("替换输入源时旧源应立即释放摇杆").is_equal(0.0)
	assert_bool(detached.jump_held).is_false()
	assert_bool(detached.attack_pressed).is_false()

	var current := player.get_input_source().poll(0)
	assert_float(current.move_axis).is_equal_approx(1.0, 0.0001)
	assert_bool(current.jump_held).is_true()
	assert_bool(current.jump_pressed).is_true()
	assert_bool(current.attack_pressed).is_true()

	var scripted := ScriptedInputSource.new()
	scripted.set_frames([ActionState.of_axis(-0.5)])
	player.set_input_source(scripted)
	assert_float(replacement.poll(1).move_axis).is_equal(0.0)
	var replay := player.get_input_source().poll(1)
	assert_float(replay.move_axis).is_equal(-0.5)
	assert_bool(replay.jump_held).is_false()
	assert_bool(replay.attack_pressed).is_false()
	_touch(1, jump, false)

	player.set_input_source(replacement)
	var restored := player.get_input_source().poll(2)
	assert_float(restored.move_axis).is_equal_approx(1.0, 0.0001)
	assert_bool(restored.jump_held).is_false()
	assert_bool(restored.attack_pressed).is_true()
	_touch(1, jump, true)
	assert_bool(replacement.poll(3).jump_pressed).is_true()
