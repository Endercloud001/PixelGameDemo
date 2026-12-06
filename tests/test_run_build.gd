extends GdUnitTestSuite

## RunBuild 纯逻辑单测：印记合并、有效倍率与边界钳制，不加载场景或文件。

const EPSILON := 0.0001


func _mark(id: String, effect: String, amount: float, kind: String = "general") -> Dictionary:
	return {
		"id": id,
		"kind": kind,
		"effect": effect,
		"amount": amount,
	}


func test_same_id_positive_keeps_higher_magnitude_and_display_value() -> void:
	var existing := [_mark("move_speed_up", "player.max_speed", 0.12)]
	var incoming := [_mark("move_speed_up", "player.max_speed", 0.08)]

	var merged := RunBuild.merge(existing, incoming)
	assert_int(merged.size()).is_equal(1)
	assert_float(float(merged[0]["amount"])).is_equal_approx(0.12, EPSILON)
	assert_float(float(RunBuild.multipliers(merged)["player.max_speed"])).is_equal_approx(1.12, EPSILON)

	# 后来者幅度更大时应替换为新条目。
	var stronger := [_mark("move_speed_up", "player.max_speed", 0.18)]
	var upgraded := RunBuild.merge(merged, stronger)
	assert_int(upgraded.size()).is_equal(1)
	assert_float(float(upgraded[0]["amount"])).is_equal_approx(0.18, EPSILON)
	assert_float(float(RunBuild.multipliers(upgraded)["player.max_speed"])).is_equal_approx(1.18, EPSILON)


func test_same_id_negative_keeps_higher_magnitude() -> void:
	var strong_penalty := _mark("move_speed_down", "player.max_speed", -0.06)
	var weak_penalty := _mark("move_speed_down", "player.max_speed", -0.04)

	var kept := RunBuild.merge([strong_penalty], [weak_penalty])
	assert_int(kept.size()).is_equal(1)
	assert_float(float(kept[0]["amount"])).is_equal_approx(-0.06, EPSILON)

	var replaced := RunBuild.merge([weak_penalty], [strong_penalty])
	assert_int(replaced.size()).is_equal(1)
	assert_float(float(replaced[0]["amount"])).is_equal_approx(-0.06, EPSILON)


func test_same_id_equal_magnitude_retains_original_object_reference() -> void:
	var original := _mark("move_speed_up", "player.max_speed", 0.12)
	var duplicate := _mark("move_speed_up", "player.max_speed", 0.12)

	var merged := RunBuild.merge([original], [duplicate])
	assert_int(merged.size()).is_equal(1)
	assert_bool(is_same(merged[0], original)).is_true()
	assert_bool(is_same(merged[0], duplicate)).is_false()


func test_distinct_ids_on_same_effect_stack_additively() -> void:
	var marks := RunBuild.merge(
		[_mark("move_speed_up", "player.max_speed", 0.12)],
		[_mark("move_speed_up_extra", "player.max_speed", 0.08)]
	)

	assert_int(marks.size()).is_equal(2)
	var mults := RunBuild.multipliers(marks)
	assert_float(float(mults["player.max_speed"])).is_equal_approx(1.20, EPSILON)


func test_positive_and_negative_marks_on_same_effect_offset_additively() -> void:
	var marks := RunBuild.merge(
		[_mark("move_speed_up", "player.max_speed", 0.12)],
		[_mark("heavy_blade", "player.max_speed", -0.05, "sword")]
	)

	var mults := RunBuild.multipliers(marks)
	assert_float(float(mults["player.max_speed"])).is_equal_approx(1.07, EPSILON)


func test_multipliers_clamp_between_zero_and_two() -> void:
	var high_marks := [
		_mark("boost_a", "player.max_speed", 0.80),
		_mark("boost_b", "player.max_speed", 0.60),
	]
	assert_float(float(RunBuild.multipliers(high_marks)["player.max_speed"])).is_equal_approx(
		RunBuild.MAX_MULTIPLIER, EPSILON
	)

	var low_marks := [
		_mark("penalty_a", "player.fall_gravity", -0.70),
		_mark("penalty_b", "player.fall_gravity", -0.60),
	]
	assert_float(float(RunBuild.multipliers(low_marks)["player.fall_gravity"])).is_equal_approx(
		RunBuild.MIN_MULTIPLIER, EPSILON
	)


func test_apply_to_scales_base_or_returns_base_when_effect_is_absent() -> void:
	var marks := [_mark("move_speed_up", "player.max_speed", 0.12)]

	var speed := RunBuild.apply_to(200.0, "player.max_speed", marks)
	assert_bool(is_equal_approx(speed, 224.0)).is_true()

	assert_bool(is_equal_approx(RunBuild.apply_to(300.0, "player.jump_speed", marks), 300.0)).is_true()
	assert_bool(is_equal_approx(RunBuild.apply_to(1350.0, "player.fall_gravity", marks), 1350.0)).is_true()
	assert_bool(is_equal_approx(RunBuild.apply_to(6.0, "player.coyote_window_ticks", marks), 6.0)).is_true()
	assert_bool(is_equal_approx(RunBuild.apply_to(32.0, "player.attack_move_speed", marks), 32.0)).is_true()


func test_multipliers_empty_returns_empty_dictionary() -> void:
	var mults := RunBuild.multipliers([])
	assert_dict(mults).is_empty()


func test_merge_does_not_mutate_inputs_and_new_run_starts_empty() -> void:
	var first_mark := _mark("move_speed_up", "player.max_speed", 0.12)
	var second_mark := _mark("jump_boost", "player.jump_speed", 0.15)
	var existing := [first_mark]
	var incoming := [second_mark, null]

	var first_run := RunBuild.merge(existing, incoming)
	assert_int(existing.size()).is_equal(1)
	assert_int(incoming.size()).is_equal(2)
	assert_int(first_run.size()).is_equal(2)

	# 修改返回数组不应影响原输入数组。
	first_run.clear()
	assert_int(existing.size()).is_equal(1)
	assert_bool(is_same(existing[0], first_mark)).is_true()

	# 新一局以空数组起始时，合并空数组应得到空结果且倍率为空。
	var next_run := RunBuild.merge([], [])
	assert_array(next_run).is_empty()
	assert_dict(RunBuild.multipliers(next_run)).is_empty()
