extends GdUnitTestSuite

const Fixture := preload("res://tests/stage7/t0_2/l2b/battle_fixture.gd")


func test_l2b_boss_assembly() -> void:
	var room: BattleRoom = auto_free(Fixture.create())
	add_child(room)
	assert_str(room.get_theme_id()).is_equal("l2b_boss_industrial")
	assert_bool(room.has_node("RobotBossEncounter")).is_true()
	assert_int(room.get_enemies().size()).is_equal(2)
