extends GdUnitTestSuite

const Fixture := preload("res://tests/stage7/t0_2/l3/battle_fixture.gd")


func test_l3_boss_assembly() -> void:
	var room: BattleRoom = auto_free(Fixture.create())
	add_child(room)
	assert_str(room.get_theme_id()).is_equal("l3_ancient_city")
	assert_array(room.get_enemy_kinds()).is_equal([Enemy.KIND_CHIMERA_BOSS])
	assert_bool(room.get_enemy().has_modular_rig()).is_false()
