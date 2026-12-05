extends GdUnitTestSuite

## CoyoteTimer 纯逻辑单测：不加载场景，只喂 tick 与「着地/离地」事实。
## 帧边界按参数推导：窗口 6 帧时第 1..6 帧可跳，第 7 帧不可跳。

const GROUND_TICK := 100


func _timer_with_open_window(window_ticks: int = CoyoteTimer.DEFAULT_WINDOW_TICKS) -> CoyoteTimer:
	var timer := CoyoteTimer.new(window_ticks)
	timer.notify_grounded()
	return timer


func test_default_window_matches_the_parameter_table() -> void:
	assert_int(CoyoteTimer.DEFAULT_WINDOW_TICKS).is_equal(6)
	assert_int(CoyoteTimer.new().window_ticks()).is_equal(6)


func test_window_length_comes_from_the_constructor_argument() -> void:
	var timer := CoyoteTimer.new(3)
	assert_int(timer.window_ticks()).is_equal(3)

	timer.notify_grounded()
	assert_bool(timer.notify_left_ground(0)).is_true()
	assert_bool(timer.can_jump(3)).is_true()
	assert_bool(timer.can_jump(4)).is_false()

	var disabled := _timer_with_open_window(0)
	assert_bool(disabled.notify_left_ground(0)).is_true()
	assert_bool(disabled.can_jump(1)).is_false()


func test_walking_off_keeps_jumping_available_on_frames_1_5_and_6_but_not_7() -> void:
	var timer := _timer_with_open_window()
	var window := timer.window_ticks()
	assert_int(window).is_equal(6)

	assert_bool(timer.notify_left_ground(GROUND_TICK)).is_true()
	# 离地当 tick 仍走着地路径，宽限从下一次动作轮询（第 1 帧）开始。
	assert_bool(timer.can_jump(GROUND_TICK)).is_false()
	assert_bool(timer.can_jump(GROUND_TICK + 1)).is_true()
	assert_bool(timer.can_jump(GROUND_TICK + 5)).is_true()
	assert_bool(timer.can_jump(GROUND_TICK + window)).is_true()
	assert_bool(timer.can_jump(GROUND_TICK + window + 1)).is_false()


func test_initial_air_never_opens_the_window() -> void:
	var timer := CoyoteTimer.new()
	assert_bool(timer.can_jump(0)).is_false()
	assert_bool(timer.notify_left_ground(0)).is_false()
	assert_bool(timer.can_jump(1)).is_false()
	assert_bool(timer.can_jump(6)).is_false()
	assert_bool(timer.consume()).is_false()


func test_borrowing_the_window_consumes_it_for_the_rest_of_the_air_time() -> void:
	var timer := _timer_with_open_window()
	timer.notify_left_ground(GROUND_TICK)

	assert_bool(timer.can_jump(GROUND_TICK + 1)).is_true()
	assert_bool(timer.consume()).is_true()
	assert_bool(timer.consume()).is_false()
	assert_bool(timer.can_jump(GROUND_TICK + 1)).is_false()
	assert_bool(timer.can_jump(GROUND_TICK + 2)).is_false()
	assert_bool(timer.can_jump(GROUND_TICK + 5)).is_false()


func test_landing_resets_the_window_for_the_next_edge() -> void:
	var timer := _timer_with_open_window()
	timer.notify_left_ground(GROUND_TICK)
	timer.consume()
	assert_bool(timer.can_jump(GROUND_TICK + 2)).is_false()

	timer.notify_grounded()
	assert_bool(timer.can_jump(GROUND_TICK + 3)).is_false()
	assert_bool(timer.notify_left_ground(GROUND_TICK + 50)).is_true()

	var window := timer.window_ticks()
	assert_bool(timer.can_jump(GROUND_TICK + 50 + 1)).is_true()
	assert_bool(timer.can_jump(GROUND_TICK + 50 + window)).is_true()
	assert_bool(timer.can_jump(GROUND_TICK + 50 + window + 1)).is_false()


func test_repeating_the_leave_while_airborne_does_not_extend_the_window() -> void:
	var timer := _timer_with_open_window()
	timer.notify_left_ground(GROUND_TICK)

	assert_bool(timer.notify_left_ground(GROUND_TICK + 3)).is_false()
	var window := timer.window_ticks()
	assert_bool(timer.can_jump(GROUND_TICK + window)).is_true()
	assert_bool(timer.can_jump(GROUND_TICK + window + 1)).is_false()


func test_a_ground_jump_that_never_reports_a_walk_off_opens_no_window() -> void:
	# 普通起跳离地时调用方不会报告「走出边缘」，这里模拟同一路径。
	var timer := CoyoteTimer.new()
	timer.notify_grounded()

	for tick in range(0, 20):
		assert_bool(timer.can_jump(tick)).is_false()


func test_landing_while_still_inside_the_window_closes_it() -> void:
	# 例如刚离地就落回平台：着地后不应还留着半截窗口。
	var timer := _timer_with_open_window()
	timer.notify_left_ground(GROUND_TICK)
	assert_bool(timer.can_jump(GROUND_TICK + 2)).is_true()

	timer.notify_grounded()
	assert_bool(timer.can_jump(GROUND_TICK + 3)).is_false()
