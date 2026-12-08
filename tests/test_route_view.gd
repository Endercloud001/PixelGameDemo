extends GdUnitTestSuite

const SCENE := "res://scenes/ui/route_view.tscn"
const SEED := 20261206
const PLAYABLE := [RouteGenerator.TYPE_COMBAT]

var _view: RouteView
var _route: Array
var _selections: Array


func before_test() -> void:
	_view = scene_runner(SCENE).scene() as RouteView
	_route = RouteGenerator.generate(SEED)
	_selections = []
	_view.node_selected.connect(func(f: int, n: int) -> void: _selections.append(Vector2i(f, n)))


func _show(floor_index: int, node_index: int, playable: Array = PLAYABLE) -> void:
	_view.show_route(_route, {"floor_index": floor_index, "node_index": node_index}, playable)


func _all_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var node := _view.get_node_rect(f, n)
			assert_object(node).is_not_null()
			assert_bool(node.visible).is_true()
			rects.append(node.get_global_rect())
	return rects


func _click(control: Control) -> void:
	var point := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		_view.get_viewport().push_input(event, true)


func _touch(control: Control) -> void:
	var point := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.pressed = pressed
		event.position = point
		_view.get_viewport().push_input(event, true)


func test_builds_24_non_overlapping_nodes_inside_screen() -> void:
	_show(0, 0)
	var rects := _all_rects()
	assert_int(rects.size()).is_equal(24)
	var screen := Rect2(0, 0, 640, 360)
	for i in rects.size():
		assert_bool(screen.encloses(rects[i])).override_failure_message("节点 %d 越界：%s" % [i, rects[i]]).is_true()
		for j in range(i + 1, rects.size()):
			assert_bool(rects[i].intersects(rects[j])).override_failure_message("节点 %d 与 %d 重叠" % [i, j]).is_false()


func test_nodes_are_colored_and_labeled_by_type() -> void:
	_view.show_route(_route, {"floor_index": -1, "node_index": -1}, RouteView.TYPE_COLORS.keys())
	for entry: Dictionary in _route:
		var node := _view.get_node_rect(entry["floor_index"], entry["node_index"])
		var type: String = entry["type"]
		assert_object(_view.get_node_fill_color(entry["floor_index"], entry["node_index"])).is_equal(RouteView.TYPE_COLORS[type])
		var abbreviation: String = (node.get_node("Fill/Type") as Label).text
		assert_str(abbreviation).is_not_empty()
		assert_str(abbreviation.left(1)).is_equal(type.left(1).to_upper())
	var colors := {}
	for type in RouteView.TYPE_COLORS:
		colors[RouteView.TYPE_COLORS[type]] = true
	assert_int(colors.size()).is_equal(6)


func test_current_node_is_highlighted_and_visited_nodes_dim() -> void:
	_show(1, 2)
	assert_bool(_view.is_node_current(1, 2)).is_true()
	assert_bool(_view.is_node_current(1, 3)).is_false()
	var current := _view.get_node_rect(1, 2) as ColorRect
	assert_object(current.color).is_equal(RouteView.HIGHLIGHT_COLOR)
	assert_object((_view.get_node_rect(1, 3) as ColorRect).color).is_not_equal(RouteView.HIGHLIGHT_COLOR)
	assert_bool(_view.is_node_visited(0, 7)).is_true()
	assert_bool(_view.is_node_visited(1, 1)).is_true()
	assert_bool(_view.is_node_visited(1, 2)).is_false()
	assert_bool(_view.is_node_visited(2, 0)).is_false()
	# 第 1 层首节点恒为普通战斗：已走过时比同类未走过节点暗。
	var visited := _view.get_node_fill_color(1, 0)
	var ahead := _view.get_node_fill_color(2, 0)
	assert_float(visited.get_luminance()).is_less(ahead.get_luminance())

	_show(2, 0)
	assert_bool(_view.is_node_current(1, 2)).is_false()
	assert_object(current.color).is_not_equal(RouteView.HIGHLIGHT_COLOR)


func test_unplayable_nodes_are_grey_with_placeholder_label() -> void:
	_show(-1, -1)
	var placeholders := 0
	for entry: Dictionary in _route:
		var f: int = entry["floor_index"]
		var n: int = entry["node_index"]
		var label := _view.get_node_rect(f, n).get_node("Fill/Placeholder") as Label
		var playable: bool = PLAYABLE.has(entry["type"])
		assert_bool(_view.is_node_playable(f, n)).is_equal(playable)
		assert_bool(label.visible).is_equal(not playable)
		if not playable:
			placeholders += 1
			assert_str(label.text).is_equal("仅占位")
			assert_object(_view.get_node_fill_color(f, n)).is_equal(RouteView.UNPLAYABLE_COLOR)
	# 每层 2 个普通战斗，其余 6 个都标占位。
	assert_int(placeholders).is_equal(18)


func test_select_node_only_accepts_adjacent_nodes() -> void:
	_show(0, 2, RouteView.TYPE_COLORS.keys())
	assert_bool(_view.select_node(0, 2)).is_false()
	assert_bool(_view.select_node(0, 1)).is_false()
	assert_bool(_view.select_node(0, 4)).is_false()
	assert_bool(_view.select_node(2, 0)).is_false()
	assert_bool(_view.select_node(1, 1)).is_false()
	assert_bool(_view.select_node(5, 0)).is_false()
	# 未走到本层末节点时不得跨层。
	assert_bool(_view.select_node(1, 0)).is_false()
	assert_array(_selections).is_empty()

	assert_bool(_view.select_node(0, 3)).is_true()
	assert_array(_selections).is_equal([Vector2i(0, 3)])

	_show(0, 7, RouteView.TYPE_COLORS.keys())
	assert_bool(_view.select_node(1, 0)).is_true()
	assert_array(_selections).is_equal([Vector2i(0, 3), Vector2i(1, 0)])


func test_start_of_run_accepts_only_first_node() -> void:
	_show(-1, -1)
	assert_bool(_view.select_node(0, 1)).is_false()
	assert_bool(_view.select_node(1, 0)).is_false()
	assert_bool(_view.select_node(0, 0)).is_true()
	assert_array(_selections).is_equal([Vector2i(0, 0)])


func test_selection_emits_exactly_once_until_route_refreshes() -> void:
	_show(0, 0, RouteView.TYPE_COLORS.keys())
	assert_bool(_view.select_node(0, 1)).is_true()
	assert_bool(_view.select_node(0, 1)).is_false()
	assert_bool(_view.select_node(1, 0)).is_false()
	assert_int(_selections.size()).is_equal(1)
	_show(0, 1, RouteView.TYPE_COLORS.keys())
	assert_bool(_view.select_node(0, 2)).is_true()
	assert_int(_selections.size()).is_equal(2)


func test_click_and_touch_share_select_path() -> void:
	_show(0, 0, RouteView.TYPE_COLORS.keys())
	_click(_view.get_node_rect(0, 5))
	assert_array(_selections).is_empty()
	_click(_view.get_node_rect(0, 1))
	_click(_view.get_node_rect(0, 1))
	assert_array(_selections).is_equal([Vector2i(0, 1)])

	_show(0, 1, RouteView.TYPE_COLORS.keys())
	_touch(_view.get_node_rect(0, 2))
	assert_array(_selections).is_equal([Vector2i(0, 1), Vector2i(0, 2)])


func test_clicking_a_placeholder_node_shows_a_hint_and_emits_rejected() -> void:
	var rejected := []
	_view.node_rejected.connect(func(f: int, n: int, reason: String) -> void: rejected.append([f, n, reason]))
	# 种子 20261206 第 1 层为 [combat, event, combat, shop, elite, rest, event, boss]。
	assert_str(RouteGenerator.node_at(_route, 0, 3)["type"]).is_equal(RouteGenerator.TYPE_SHOP)
	_show(0, 2)
	assert_bool(_view.select_node(0, 3)).is_false()
	assert_array(_selections).is_empty()
	assert_array(rejected).is_equal([[0, 3, RouteView.REASON_PLACEHOLDER]])
	assert_str(_view.get_hint_text()).is_equal(RouteView.HINT_TEXTS[RouteView.REASON_PLACEHOLDER])
	# 视图没有被锁死，之后仍可选择合法节点。
	_show(0, 1)
	assert_str(_view.get_hint_text()).is_empty()
	assert_bool(_view.select_node(0, 2)).is_true()


func test_clicking_an_unreachable_node_shows_a_different_hint() -> void:
	var rejected := []
	_view.node_rejected.connect(func(f: int, n: int, reason: String) -> void: rejected.append([f, n, reason]))
	assert_str(RouteGenerator.node_at(_route, 0, 5)["type"]).is_equal(RouteGenerator.TYPE_REST)
	assert_str(RouteGenerator.node_at(_route, 0, 2)["type"]).is_equal(RouteGenerator.TYPE_COMBAT)
	_show(0, 0)
	assert_bool(_view.select_node(0, 5)).is_false()
	assert_array(rejected).is_equal([[0, 5, RouteView.REASON_PLACEHOLDER]]) # 休息处本轮不可玩，优先报占位
	assert_bool(_view.select_node(0, 2)).is_false()
	assert_array(rejected[-1]).is_equal([0, 2, RouteView.REASON_UNREACHABLE])
	assert_str(_view.get_hint_text()).is_equal(RouteView.HINT_TEXTS[RouteView.REASON_UNREACHABLE])


func test_hint_disappears_after_a_short_time() -> void:
	_show(0, 2)
	assert_bool(_view.select_node(0, 3)).is_false()
	assert_bool(_view._hint.visible).is_true()
	for i in int(RouteView.HINT_SECONDS * 60.0) + 5:
		await get_tree().physics_frame
	assert_bool(_view._hint.visible).is_false()


func test_default_seed_is_one_and_valid_decimal_seeds_submit_via_click_and_touch() -> void:
	_show(-1, -1)
	var submitted: Array[int] = []
	_view.seed_submitted.connect(func(value: int) -> void: submitted.append(value))
	assert_str(_view.get_seed_text()).is_equal("1")

	var submit_btn := _view.get_node("SeedSubmit") as Control
	assert_object(submit_btn).is_not_null()
	_click(submit_btn)
	assert_array(submitted).is_equal([1])

	_view.set_seed_text("0")
	_touch(submit_btn)
	assert_array(submitted).is_equal([1, 0])

	_view.set_seed_text("2147483647")
	_click(submit_btn)
	assert_array(submitted).is_equal([1, 0, 2147483647])
	assert_str(_view.get_hint_text()).is_empty()


func test_invalid_seed_inputs_show_error_and_do_not_submit() -> void:
	_show(-1, -1)
	var submitted: Array[int] = []
	_view.seed_submitted.connect(func(value: int) -> void: submitted.append(value))
	var submit_btn := _view.get_node("SeedSubmit") as Control
	assert_object(submit_btn).is_not_null()

	for bad in ["", "   ", "abc", "-1", "1.5", "2147483648", "999999999999"]:
		_view.set_seed_text(bad)
		_click(submit_btn)
		assert_array(submitted).is_empty()
		assert_bool(_view.visible).is_true()
		assert_str(_view.get_hint_text()).is_not_empty()


func test_touching_seed_input_repeatedly_after_invalid_submit_reselects_for_editing() -> void:
	_show(-1, -1)
	var submitted: Array[int] = []
	_view.seed_submitted.connect(func(value: int) -> void: submitted.append(value))
	var seed_input := _view.get_node("SeedInput") as LineEdit
	assert_object(seed_input).is_not_null()

	_touch(seed_input)
	assert_bool(seed_input.has_focus()).is_true()
	assert_str(seed_input.get_selected_text()).is_equal("1")

	seed_input.text = "-1"
	seed_input.text_submitted.emit("-1")
	assert_array(submitted).is_empty()
	assert_str(_view.get_hint_text()).is_not_empty()

	_touch(seed_input)
	assert_bool(seed_input.has_focus()).is_true()
	assert_str(seed_input.get_selected_text()).is_equal("-1")

	seed_input.text = "123"
	seed_input.text_submitted.emit("123")
	assert_array(submitted).is_equal([123])
	assert_str(_view.get_hint_text()).is_empty()


func test_only_the_next_playable_node_gets_next_highlight() -> void:
	var all_types := RouteView.TYPE_COLORS.keys()
	_show(-1, -1, all_types)
	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var expected := RouteView.NEXT_NODE_COLOR if (f == 0 and n == 0) else RouteView.FRAME_COLOR
			assert_object((_view.get_node_rect(f, n) as ColorRect).color).is_equal(expected)

	_show(0, 7, all_types)
	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var expected := RouteView.FRAME_COLOR
			if f == 0 and n == 7:
				expected = RouteView.HIGHLIGHT_COLOR
			elif f == 1 and n == 0:
				expected = RouteView.NEXT_NODE_COLOR
			assert_object((_view.get_node_rect(f, n) as ColorRect).color).is_equal(expected)

	_view.show_route(_route, {"floor_index": -1, "node_index": -1}, all_types, false)
	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			assert_object((_view.get_node_rect(f, n) as ColorRect).color).is_equal(RouteView.FRAME_COLOR)
