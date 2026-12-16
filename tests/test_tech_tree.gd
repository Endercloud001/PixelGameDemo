extends GdUnitTestSuite


func test_catalog_has_25_nodes_for_55_notes() -> void:
	var tree := TechTree.new()
	var nodes: Array = tree.catalog()
	assert_int(nodes.size()).is_equal(25)
	var total := 0
	for node in nodes:
		total += node.cost
	assert_int(total).is_equal(55)
	for patch in [{"id": 2}, {"cost": 2}, {"tier": 3}, {"any_of": [2]}, {"any_of": [26]},
			{"category": "unknown"}, {"floor_price": 1}, {"name": ""}]:
		var invalid := nodes.duplicate(true)
		invalid[0].merge(patch, true)
		assert_array(TechTree.validate_catalog(invalid)).is_not_empty()
	nodes.pop_back()
	assert_array(TechTree.validate_catalog(nodes)).is_not_empty()
	assert_int(tree.catalog().size()).is_equal(25)


func test_series_and_tier_gates_both_apply_to_unique_purchases() -> void:
	var tree := TechTree.new()
	for pair in [[2, 1], [8, 7]]:
		assert_bool(tree.can_purchase(pair[0], [], 55)).is_false()
		assert_bool(tree.can_purchase(pair[0], [pair[1]], 1)).is_true()
	var five := [9, 10, 11, 12, 13]
	assert_bool(tree.can_purchase(15, [9, 10, 11, 12, 12], 55)).is_false()
	assert_bool(tree.can_purchase(15, five, 3)).is_true()
	for id in [16, 17, 18]:
		assert_bool(tree.can_purchase(id, five, 55)).is_false()
	assert_bool(tree.can_purchase(16, five + [7, 8], 3)).is_true()
	assert_bool(tree.can_purchase(17, five + [1, 2], 3)).is_true()
	for weapon in range(3, 7):
		assert_bool(tree.can_purchase(18, five + [weapon], 3)).is_true()
	assert_bool(tree.can_purchase(22, five + [15, 19], 55)).is_false()
	var owned := five + [15, 19, 21]
	assert_bool(tree.can_purchase(22, owned, 4)).is_false()
	assert_bool(tree.can_purchase(22, owned, 5)).is_true()
	assert_bool(tree.can_purchase(21, owned, 55)).is_false()
	var snapshot: Array = tree.gameplay_snapshot(owned + [22])
	owned.append(20)
	assert_array(snapshot).is_equal([9, 10, 11, 12, 19, 21])
