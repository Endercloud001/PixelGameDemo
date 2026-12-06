extends GdUnitTestSuite

## RouteGenerator 纯逻辑单测：覆盖确定性、结构完整性、骨架序列、事件约束、变体与越界查询。

const SAMPLE_SEEDS: Array[int] = [
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9,
	10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
]


func _serialize_route(route: Array[Dictionary]) -> Array[String]:
	var tokens: Array[String] = []
	for entry in route:
		tokens.append("%d:%d:%s:%s" % [
			entry["floor_index"],
			entry["node_index"],
			entry["type"],
			entry["variant"],
		])
	return tokens


func _floor_nodes(route: Array[Dictionary], floor_index: int) -> Array[Dictionary]:
	var nodes: Array[Dictionary] = []
	for entry in route:
		if entry["floor_index"] == floor_index:
			nodes.append(entry)
	return nodes


func test_same_seed_produces_identical_route() -> void:
	for seed_value in [0, 1, 42, 123456, -77]:
		var first := RouteGenerator.generate(seed_value)
		var second := RouteGenerator.generate(seed_value)
		assert_array(first).is_equal(second)


func test_route_covers_three_floors_by_eight_unique_nodes() -> void:
	for seed_value in SAMPLE_SEEDS:
		var route := RouteGenerator.generate(seed_value)
		assert_int(route.size()).is_equal(24)

		var seen := {}
		for entry in route:
			assert_bool(entry.has("floor_index")).is_true()
			assert_bool(entry.has("node_index")).is_true()
			assert_bool(entry.has("type")).is_true()
			assert_bool(entry.has("variant")).is_true()

			var floor_index: int = entry["floor_index"]
			var node_index: int = entry["node_index"]
			assert_int(floor_index).is_between(0, 2)
			assert_int(node_index).is_between(0, 7)

			var key := "%d:%d" % [floor_index, node_index]
			assert_bool(seen.has(key)).is_false()
			seen[key] = true

		assert_int(seen.size()).is_equal(24)


func test_each_floor_preserves_endpoints_and_base_sequence() -> void:
	var expected_base: Array[String] = [
		RouteGenerator.TYPE_COMBAT,
		RouteGenerator.TYPE_COMBAT,
		RouteGenerator.TYPE_SHOP,
		RouteGenerator.TYPE_ELITE,
		RouteGenerator.TYPE_REST,
		RouteGenerator.TYPE_BOSS,
	]

	for seed_value in SAMPLE_SEEDS:
		var route := RouteGenerator.generate(seed_value)
		for floor_index in range(RouteGenerator.FLOOR_COUNT):
			var nodes := _floor_nodes(route, floor_index)
			assert_int(nodes.size()).is_equal(8)
			assert_str(nodes[0]["type"]).is_equal(RouteGenerator.TYPE_COMBAT)
			assert_str(nodes[7]["type"]).is_equal(RouteGenerator.TYPE_BOSS)

			var without_events: Array[String] = []
			for node in nodes:
				if node["type"] != RouteGenerator.TYPE_EVENT:
					without_events.append(node["type"])
			assert_array(without_events).is_equal(expected_base)


func test_event_positions_are_bounded_and_non_adjacent() -> void:
	for seed_value in SAMPLE_SEEDS:
		var route := RouteGenerator.generate(seed_value)
		for floor_index in range(RouteGenerator.FLOOR_COUNT):
			var event_indices: Array[int] = []
			for node in _floor_nodes(route, floor_index):
				if node["type"] == RouteGenerator.TYPE_EVENT:
					event_indices.append(node["node_index"])

			assert_int(event_indices.size()).is_equal(2)
			assert_int(event_indices[0]).is_between(1, 6)
			assert_int(event_indices[1]).is_between(1, 6)
			assert_int(absi(event_indices[1] - event_indices[0])).is_greater_equal(2)


func test_event_can_appear_between_rest_and_boss() -> void:
	var found_rest_event_boss := false
	for seed_value in range(200):
		var route := RouteGenerator.generate(seed_value)
		for floor_index in range(RouteGenerator.FLOOR_COUNT):
			var at_5 := RouteGenerator.node_at(route, floor_index, 5)
			var at_6 := RouteGenerator.node_at(route, floor_index, 6)
			var at_7 := RouteGenerator.node_at(route, floor_index, 7)
			if (
				at_5.get("type", "") == RouteGenerator.TYPE_REST
				and at_6.get("type", "") == RouteGenerator.TYPE_EVENT
				and at_7.get("type", "") == RouteGenerator.TYPE_BOSS
			):
				found_rest_event_boss = true
				break
		if found_rest_event_boss:
			break

	assert_bool(found_rest_event_boss).is_true()


func test_twenty_distinct_seeds_yield_multiple_routes_and_variants() -> void:
	var distinct_routes: Array[Array] = []
	var seen_variants := {}

	for seed_value in SAMPLE_SEEDS:
		var route := RouteGenerator.generate(seed_value)
		var serialized := _serialize_route(route)
		var already_seen := false
		for existing in distinct_routes:
			if existing == serialized:
				already_seen = true
				break
		if not already_seen:
			distinct_routes.append(serialized)

		var floor_2_node := RouteGenerator.node_at(route, 1, 0)
		seen_variants[floor_2_node["variant"]] = true

	assert_int(distinct_routes.size()).is_greater_equal(2)
	assert_bool(seen_variants.has(RouteGenerator.VARIANT_FANTASY_BEAST)).is_true()
	assert_bool(seen_variants.has(RouteGenerator.VARIANT_ROBOT)).is_true()


func test_variants_apply_uniformly_only_to_floor_two() -> void:
	var valid_floor_2_variants := [
		RouteGenerator.VARIANT_FANTASY_BEAST,
		RouteGenerator.VARIANT_ROBOT,
	]

	for seed_value in SAMPLE_SEEDS:
		var route := RouteGenerator.generate(seed_value)
		var floor_2_expected := ""
		for floor_index in range(RouteGenerator.FLOOR_COUNT):
			for node in _floor_nodes(route, floor_index):
				var variant: String = node["variant"]
				if floor_index == 1:
					assert_bool(variant in valid_floor_2_variants).is_true()
					if floor_2_expected.is_empty():
						floor_2_expected = variant
					else:
						assert_str(variant).is_equal(floor_2_expected)
				else:
					assert_str(variant).is_empty()


func test_node_at_returns_matching_node_and_empty_when_out_of_bounds() -> void:
	var route := RouteGenerator.generate(7)

	var valid := RouteGenerator.node_at(route, 1, 7)
	assert_int(valid.get("floor_index", -1)).is_equal(1)
	assert_int(valid.get("node_index", -1)).is_equal(7)
	assert_str(valid.get("type", "")).is_equal(RouteGenerator.TYPE_BOSS)

	assert_dict(RouteGenerator.node_at(route, -1, 0)).is_empty()
	assert_dict(RouteGenerator.node_at(route, 3, 0)).is_empty()
	assert_dict(RouteGenerator.node_at(route, 0, -1)).is_empty()
	assert_dict(RouteGenerator.node_at(route, 0, 8)).is_empty()
	assert_dict(RouteGenerator.node_at([], 0, 0)).is_empty()
