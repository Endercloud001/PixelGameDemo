extends GdUnitTestSuite

## 判定框解算器的纯逻辑测试。
## 覆盖整数锚点、每边不对称偏移、先偏移后镜像、边界相接与空框。
## 所有断言只看值进值出的矩形结果，不触碰节点、物理 Shape 或 Area2D。

const BASE_ATTACK := Rect2(8.0, -12.0, 32.0, 24.0)
const BASE_BODY := Rect2(-8.0, -14.0, 16.0, 28.0)


func test_a_fractional_anchor_is_rounded_once_and_the_result_is_all_integer_pixels() -> void:
	# 锚点 (100.7, 50.2) 统一取整为 (101, 50)；16×28 身体框本地左上角 (-8, -14)。
	var resolved := HitboxResolver.resolve(BASE_BODY, Vector2(100.7, 50.2), 1, HitboxOffsets.none())
	assert_that(resolved).is_equal(Rect2(93.0, 36.0, 16.0, 28.0))

	assert_float(resolved.position.x).is_equal(float(roundi(resolved.position.x)))
	assert_float(resolved.position.y).is_equal(float(roundi(resolved.position.y)))
	assert_float(resolved.size.x).is_equal(float(roundi(resolved.size.x)))
	assert_float(resolved.size.y).is_equal(float(roundi(resolved.size.y)))


func test_positive_offsets_expand_each_named_side_and_negative_offsets_shrink_it() -> void:
	# 每边收 1：16-2=14，28-2=26；本地左上角从 (-8,-14) 移到 (-7,-13)。
	var shrunk := HitboxResolver.resolve(BASE_BODY, Vector2(10, 20), 1, HitboxOffsets.uniform(-1))
	assert_that(shrunk).is_equal(Rect2(3.0, 7.0, 14.0, 26.0))

	# 每边扩 2：16+4=20，28+4=32；本地左上角从 (-8,-14) 移到 (-10,-16)。
	var expanded := HitboxResolver.resolve(BASE_BODY, Vector2(10, 20), 1, HitboxOffsets.uniform(2))
	assert_that(expanded).is_equal(Rect2(0.0, 4.0, 20.0, 32.0))


func test_asymmetric_offsets_are_applied_to_local_sides_before_mirroring() -> void:
	# 左 1、上 2、右 3、下 4：局部左右 8-1=7 与 40+3=43，上 -12-2=-14、下 12+4=16。
	var offsets := HitboxOffsets.new(1, 2, 3, 4)

	var right := HitboxResolver.resolve(BASE_ATTACK, Vector2.ZERO, 1, offsets)
	assert_that(right).is_equal(Rect2(7.0, -14.0, 36.0, 30.0))

	# 先偏移后镜像：[-43, -7)。若先镜像再按「屏幕左/右」偏移会得到 [-41, -5)。
	var left := HitboxResolver.resolve(BASE_ATTACK, Vector2.ZERO, -1, offsets)
	assert_that(left).is_equal(Rect2(-43.0, -14.0, 36.0, 30.0))

	assert_vector(right.size).is_equal(left.size)


func test_the_anchor_axis_does_not_move_and_both_facings_keep_the_same_size() -> void:
	var anchor := Vector2(100.0, 50.0)
	var right := HitboxResolver.resolve(BASE_ATTACK, anchor, 1, HitboxOffsets.uniform(2))
	var left := HitboxResolver.resolve(BASE_ATTACK, anchor, -1, HitboxOffsets.uniform(2))

	# 32×24 基准扩 2 → 36×28：右侧 106..142，左侧 58..94，都绕 x=100 镜像。
	assert_that(right).is_equal(Rect2(106.0, 36.0, 36.0, 28.0))
	assert_that(left).is_equal(Rect2(58.0, 36.0, 36.0, 28.0))
	assert_vector(right.size).is_equal(left.size)
	assert_float(right.position.x - anchor.x).is_equal(6.0)
	assert_float(left.end.x - anchor.x).is_equal(-6.0)


func test_a_symmetric_base_box_resolves_to_the_same_rect_in_both_facings() -> void:
	var anchor := Vector2(64.0, 90.0)
	var right := HitboxResolver.resolve(BASE_BODY, anchor, 1, HitboxOffsets.none())
	var left := HitboxResolver.resolve(BASE_BODY, anchor, -1, HitboxOffsets.none())
	assert_that(right).is_equal(left)
	assert_that(right.position).is_equal(anchor + Vector2(-8.0, -14.0))


func test_edges_that_only_touch_or_corners_that_touch_are_not_an_aabb_overlap() -> void:
	var a := Rect2(0.0, 0.0, 10.0, 10.0)

	assert_bool(HitboxResolver.overlaps(a, Rect2(10.0, 0.0, 10.0, 10.0))).is_false()
	assert_bool(HitboxResolver.overlaps(a, Rect2(0.0, 10.0, 10.0, 10.0))).is_false()
	assert_bool(HitboxResolver.overlaps(a, Rect2(10.0, 10.0, 10.0, 10.0))).is_false()

	# 共享边界的两边结果一致：重叠判定对称。
	assert_bool(HitboxResolver.overlaps(a, Rect2(10.0, 0.0, 10.0, 10.0))).is_equal(
		HitboxResolver.overlaps(Rect2(10.0, 0.0, 10.0, 10.0), a)
	)


func test_one_pixel_of_real_intrusion_is_an_aabb_overlap() -> void:
	var a := Rect2(0.0, 0.0, 10.0, 10.0)
	assert_bool(HitboxResolver.overlaps(a, Rect2(9.0, 0.0, 10.0, 10.0))).is_true()
	assert_bool(HitboxResolver.overlaps(a, Rect2(0.0, 9.0, 10.0, 10.0))).is_true()
	assert_bool(HitboxResolver.overlaps(a, Rect2(1.0, 1.0, 10.0, 10.0))).is_true()
	assert_bool(HitboxResolver.overlaps(a, a)).is_true()


func test_an_over_shrunk_box_becomes_empty_and_an_empty_box_never_overlaps() -> void:
	var empty := HitboxResolver.resolve(
		Rect2(0.0, 0.0, 4.0, 4.0),
		Vector2(10.0, 10.0),
		1,
		HitboxOffsets.uniform(-5)
	)
	assert_float(empty.size.x).is_equal(0.0)
	assert_float(empty.size.y).is_equal(0.0)
	assert_bool(HitboxResolver.overlaps(empty, empty)).is_false()
	assert_bool(HitboxResolver.overlaps(empty, Rect2(-100.0, -100.0, 500.0, 500.0))).is_false()
	assert_bool(HitboxResolver.overlaps(Rect2(-100.0, -100.0, 500.0, 500.0), empty)).is_false()
