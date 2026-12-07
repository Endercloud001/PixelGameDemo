extends GdUnitTestSuite

## 长剑挥砍状态机的纯逻辑测试。
## 只读外部可观察结果：阶段、阶段帧、朝向、攻击框、伤害与已结算目标集合。


func _slash() -> LongswordSlash:
	return LongswordSlash.new()


func _advance(slash: LongswordSlash, ticks: int) -> void:
	for i in ticks:
		slash.advance()


func test_a_slash_lasts_seventeen_ticks_as_four_anticipation_five_active_and_eight_recovery() -> void:
	var slash := _slash()
	assert_int(slash.total_ticks()).is_equal(17)
	assert_int(slash.anticipation_ticks).is_equal(4)
	assert_int(slash.active_ticks).is_equal(5)
	assert_int(slash.recovery_ticks).is_equal(8)

	assert_bool(slash.start(1)).is_true()
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(slash.phase_frame()).is_equal(1)

	for frame in range(2, 5):
		slash.advance()
		assert_int(slash.phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
		assert_int(slash.phase_frame()).is_equal(frame)

	slash.advance()
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	assert_int(slash.phase_frame()).is_equal(1)

	_advance(slash, 4)
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	assert_int(slash.phase_frame()).is_equal(5)

	slash.advance()
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(slash.phase_frame()).is_equal(1)

	_advance(slash, 7)
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(slash.phase_frame()).is_equal(8)

	slash.advance()
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.IDLE)
	assert_int(slash.phase_frame()).is_equal(0)


func test_facing_can_change_only_on_the_first_two_anticipation_frames() -> void:
	var slash := _slash()
	assert_bool(slash.start(1)).is_true()
	assert_int(slash.facing()).is_equal(1)
	assert_bool(slash.can_turn()).is_true()
	assert_bool(slash.turn(-1)).is_true()
	assert_int(slash.facing()).is_equal(-1)

	slash.advance()
	assert_int(slash.phase_frame()).is_equal(2)
	assert_bool(slash.can_turn()).is_true()
	assert_bool(slash.turn(1)).is_true()
	assert_int(slash.facing()).is_equal(1)

	slash.advance()
	assert_int(slash.phase_frame()).is_equal(3)
	assert_bool(slash.can_turn()).is_false()
	assert_bool(slash.turn(-1)).is_false()
	assert_int(slash.facing()).is_equal(1)

	# 有效帧与后摇同样锁死朝向。
	_advance(slash, 2)
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	assert_bool(slash.turn(-1)).is_false()
	assert_int(slash.facing()).is_equal(1)


func test_attack_box_exists_only_during_the_five_active_frames() -> void:
	var slash := _slash()
	assert_bool(slash.start(1)).is_true()

	var active_frames := 0
	for i in 17:
		if slash.has_attack_box():
			active_frames += 1
			assert_int(slash.phase()).is_equal(LongswordSlash.Phase.ACTIVE)
		else:
			assert_bool(slash.phase() != LongswordSlash.Phase.ACTIVE).is_true()
		slash.advance()

	assert_int(active_frames).is_equal(5)
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.IDLE)


func test_attack_box_is_the_base_rect_facing_right_and_mirrored_facing_left() -> void:
	var right := _slash()
	right.start(1)
	_advance(right, 4)
	assert_bool(right.has_attack_box()).is_true()
	assert_that(right.local_attack_box()).is_equal(Rect2(8.0, -12.0, 32.0, 24.0))

	var left := _slash()
	left.start(-1)
	_advance(left, 4)
	assert_bool(left.has_attack_box()).is_true()
	assert_that(left.local_attack_box()).is_equal(Rect2(-40.0, -12.0, 32.0, 24.0))
	assert_vector(left.local_attack_box().size).is_equal(Vector2(32.0, 24.0))


func test_slash_exposes_damage_as_plain_data() -> void:
	var slash := _slash()
	assert_int(slash.damage).is_equal(LongswordSlash.DEFAULT_DAMAGE)
	assert_int(slash.damage).is_equal(10)


func test_resolved_targets_persist_within_a_slash_and_clear_when_the_next_one_starts() -> void:
	var slash := _slash()
	var target := RefCounted.new()
	var other := RefCounted.new()

	slash.start(1)
	assert_int(slash.resolved_target_count()).is_zero()
	assert_bool(slash.register_resolved_target(target)).is_true()
	assert_bool(slash.register_resolved_target(target)).is_false()
	assert_bool(slash.register_resolved_target(other)).is_true()
	assert_int(slash.resolved_target_count()).is_equal(2)
	assert_bool(slash.is_target_resolved(target)).is_true()

	_advance(slash, 16)
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(slash.phase_frame()).is_equal(8)
	assert_int(slash.resolved_target_count()).is_equal(2)

	slash.advance()
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.IDLE)
	# 同一剑不清空：挥砍结束后到下一剑开始前集合仍可查询。
	assert_int(slash.resolved_target_count()).is_equal(2)

	assert_bool(slash.start(1)).is_true()
	assert_int(slash.resolved_target_count()).is_zero()
	assert_bool(slash.is_target_resolved(target)).is_false()


func test_starting_while_a_slash_is_running_is_refused_and_keeps_the_current_slash() -> void:
	var slash := _slash()
	slash.start(1)
	_advance(slash, 3)
	assert_int(slash.phase_frame()).is_equal(4)

	assert_bool(slash.start(-1)).is_false()
	assert_int(slash.phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(slash.phase_frame()).is_equal(4)
	assert_int(slash.facing()).is_equal(1)
