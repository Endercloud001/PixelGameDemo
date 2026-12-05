extends GdUnitTestSuite

## InputBuffer 纯逻辑单测：不依赖场景树，只喂「动作 + tick」。
## 窗口边界按参数推导：跳跃 8 帧时年龄 0..8 可消费，9 起失效；
## 攻击 6 帧时年龄 0..6 可消费，7 起失效。

const PRESS_TICK := 100


func test_default_windows_match_the_parameter_table() -> void:
	var buffer := InputBuffer.new()
	assert_int(InputBuffer.DEFAULT_JUMP_WINDOW_TICKS).is_equal(8)
	assert_int(InputBuffer.DEFAULT_ATTACK_WINDOW_TICKS).is_equal(6)
	assert_int(buffer.window_ticks(InputBuffer.JUMP)).is_equal(8)
	assert_int(buffer.window_ticks(InputBuffer.ATTACK)).is_equal(6)


func test_window_lengths_come_from_the_constructor_and_stay_independent() -> void:
	var buffer := InputBuffer.new({
		InputBuffer.JUMP: 2,
		InputBuffer.ATTACK: 4,
	})
	assert_int(buffer.window_ticks(InputBuffer.JUMP)).is_equal(2)
	assert_int(buffer.window_ticks(InputBuffer.ATTACK)).is_equal(4)

	buffer.record(InputBuffer.JUMP, PRESS_TICK)
	buffer.record(InputBuffer.ATTACK, PRESS_TICK)
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 2)).is_true()
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 3)).is_false()
	assert_bool(buffer.has_buffered(InputBuffer.ATTACK, PRESS_TICK + 4)).is_true()
	assert_bool(buffer.has_buffered(InputBuffer.ATTACK, PRESS_TICK + 5)).is_false()


func test_jump_press_lasts_through_age_eight_but_not_age_nine() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)

	for age in range(0, 9):
		assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + age)).is_true()
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 8)).is_true()
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 9)).is_false()


func test_attack_press_lasts_through_age_six_but_not_age_seven() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.ATTACK, PRESS_TICK)

	for age in range(0, 7):
		assert_bool(buffer.has_buffered(InputBuffer.ATTACK, PRESS_TICK + age)).is_true()
	assert_bool(buffer.has_buffered(InputBuffer.ATTACK, PRESS_TICK + 6)).is_true()
	assert_bool(buffer.has_buffered(InputBuffer.ATTACK, PRESS_TICK + 7)).is_false()


func test_a_consumed_press_cannot_be_consumed_again() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)

	assert_bool(buffer.consume(InputBuffer.JUMP, PRESS_TICK)).is_true()
	assert_bool(buffer.consume(InputBuffer.JUMP, PRESS_TICK)).is_false()
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK)).is_false()
	assert_bool(buffer.consume(InputBuffer.JUMP, PRESS_TICK + 1)).is_false()


func test_a_new_press_after_a_consumed_one_is_usable_again() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)
	assert_bool(buffer.consume(InputBuffer.JUMP, PRESS_TICK)).is_true()

	buffer.record(InputBuffer.JUMP, PRESS_TICK + 1)
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 1)).is_true()
	assert_bool(buffer.consume(InputBuffer.JUMP, PRESS_TICK + 1)).is_true()
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 1)).is_false()


func test_an_expired_press_is_dropped_and_never_consumed() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)

	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 9)).is_false()
	assert_bool(buffer.consume(InputBuffer.JUMP, PRESS_TICK + 9)).is_false()


func test_consuming_one_action_does_not_touch_the_other() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)
	buffer.record(InputBuffer.ATTACK, PRESS_TICK)

	assert_bool(buffer.consume(InputBuffer.ATTACK, PRESS_TICK)).is_true()
	assert_bool(buffer.has_buffered(InputBuffer.ATTACK, PRESS_TICK)).is_false()
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK)).is_true()
	assert_bool(buffer.consume(InputBuffer.JUMP, PRESS_TICK)).is_true()


func test_clearing_one_action_leaves_the_other_buffered() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)
	buffer.record(InputBuffer.ATTACK, PRESS_TICK)

	buffer.clear(InputBuffer.JUMP)
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK)).is_false()
	assert_bool(buffer.has_buffered(InputBuffer.ATTACK, PRESS_TICK)).is_true()

	buffer.clear_all()
	assert_bool(buffer.has_buffered(InputBuffer.ATTACK, PRESS_TICK)).is_false()


func test_advance_keeps_in_window_presses_and_drops_expired_ones() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)

	buffer.advance(PRESS_TICK + 7)
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 7)).is_true()

	buffer.advance(PRESS_TICK + 8)
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 8)).is_true()

	buffer.advance(PRESS_TICK + 9)
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK + 9)).is_false()


func test_advance_does_not_consume_a_press_inside_the_window() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)

	buffer.advance(PRESS_TICK + 5)
	assert_bool(buffer.consume(InputBuffer.JUMP, PRESS_TICK + 5)).is_true()


func test_unknown_actions_are_ignored_instead_of_crashing() -> void:
	var buffer := InputBuffer.new()
	assert_int(buffer.window_ticks(&"dash")).is_equal(0)
	assert_bool(buffer.has_buffered(&"dash", 0)).is_false()

	buffer.record(&"dash", 0)
	assert_bool(buffer.has_buffered(&"dash", 0)).is_false()
	assert_bool(buffer.consume(&"dash", 0)).is_false()
	buffer.clear(&"dash")


func test_querying_before_the_press_tick_is_not_buffered() -> void:
	var buffer := InputBuffer.new()
	buffer.record(InputBuffer.JUMP, PRESS_TICK)
	assert_bool(buffer.has_buffered(InputBuffer.JUMP, PRESS_TICK - 1)).is_false()
