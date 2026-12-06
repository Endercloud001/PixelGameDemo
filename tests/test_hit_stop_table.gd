extends GdUnitTestSuite


func test_hit_stop_table_resolves_each_level_and_ignores_unknown_levels() -> void:
	var table := HitStopTable.new()
	assert_int(table.ticks_for(HitStopTable.Level.LIGHT)).is_equal(3)
	assert_int(table.ticks_for(HitStopTable.Level.MEDIUM)).is_equal(6)
	assert_int(table.ticks_for(HitStopTable.Level.HEAVY)).is_equal(10)
	assert_int(table.ticks_for(-1)).is_equal(0)
	assert_int(table.ticks_for(99)).is_equal(0)


func test_hit_stop_table_uses_runtime_values_and_clamps_negative_durations() -> void:
	var table := HitStopTable.new()
	table.light_ticks = 1
	table.medium_ticks = -4
	table.heavy_ticks = 12
	assert_int(table.ticks_for(HitStopTable.Level.LIGHT)).is_equal(1)
	assert_int(table.ticks_for(HitStopTable.Level.MEDIUM)).is_equal(0)
	assert_int(table.ticks_for(HitStopTable.Level.HEAVY)).is_equal(12)
