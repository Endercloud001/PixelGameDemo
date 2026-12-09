extends GdUnitTestSuite

## 阶段 2 T6（#45）波次确定性配置：RunController 按种子、层与节点生成首层
## 1–2 怪组合，精英/Boss 使用专属原型；第 2、3 层保持单只占位敌人。

const RunSceneFixture = preload("res://tests/support/run_scene_fixture.gd")
const SEED := 11


var _run: RunController


func before_test() -> void:
	_run = scene_runner(auto_free(RunSceneFixture.instantiate())).scene() as RunController
	_run.start_run(SEED)


func after_test() -> void:
	_run = null


func test_floor1_normal_wave_is_one_or_two_chasers_and_plants() -> void:
	var expected := RunController.battle_wave_kinds(
		SEED, 0, 0, RouteGenerator.TYPE_COMBAT
	)
	assert_bool(expected.size() >= 1 and expected.size() <= 2).is_true()
	for kind in expected:
		assert_bool(kind in [Enemy.KIND_CHASER, Enemy.KIND_PLANT]).is_true()

	assert_bool(_run.select_node(0, 0)).is_true()
	var room := _run.get_current_room()
	assert_array(room.get_enemy_kinds()).is_equal(expected)
	for enemy in room.get_enemies():
		assert_int(enemy.get_max_health()).is_equal(30)
		assert_int(enemy.get_contact_damage()).is_equal(10)
	if expected.size() == 2:
		assert_bool(is_equal_approx(
			room.get_enemies()[0].position.x, room.get_enemies()[1].position.x
		)).is_false()


func test_same_seed_replays_the_same_first_wave() -> void:
	assert_bool(_run.select_node(0, 0)).is_true()
	var first_room := _run.get_current_room()
	var first_kinds := first_room.get_enemy_kinds()
	var first_positions := first_room.get_enemies().map(
		func(enemy: Enemy) -> float: return enemy.position.x
	)

	_run.start_run(SEED)
	assert_bool(_run.select_node(0, 0)).is_true()
	var second_room := _run.get_current_room()
	assert_array(second_room.get_enemy_kinds()).is_equal(first_kinds)
	assert_array(second_room.get_enemies().map(
		func(enemy: Enemy) -> float: return enemy.position.x
	)).is_equal(first_positions)


func test_battle_installs_the_run_weapon_before_its_contract_marks() -> void:
	assert_int(_run.start_run(SEED, -1, "bow")).is_equal(OK)
	var state := _run.get_run_state()
	for contract: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		if contract.id == "bow_rapid_shot":
			state.positive_marks.append(contract.mark)
			state.negative_marks.append(contract.negative_mark)
			break
	assert_bool(_run.select_node(0, 0)).is_true()
	var room := _run.get_current_room()
	assert_str(room.get_player().get_weapon_id()).is_equal("bow")
	var combat := room.get_node("RoomCombat") as RoomCombat
	assert_bool(combat.get_bow_preview().can_charge).is_false()


func test_floor1_elite_and_boss_use_their_dedicated_prototypes() -> void:
	assert_array(RunController.battle_wave_kinds(
		SEED, 0, 0, RouteGenerator.TYPE_ELITE
	)).is_equal([Enemy.KIND_ELITE])
	assert_array(RunController.battle_wave_kinds(
		SEED, 0, 0, RouteGenerator.TYPE_BOSS
	)).is_equal([Enemy.KIND_CHIMERA_BOSS])


func test_floors_two_and_three_keep_a_single_chaser_placeholder() -> void:
	for floor_index in [1, 2]:
		for node_type in [
			RouteGenerator.TYPE_COMBAT,
			RouteGenerator.TYPE_ELITE,
			RouteGenerator.TYPE_BOSS,
		]:
			assert_array(RunController.battle_wave_kinds(
				SEED, floor_index, 0, node_type
			)).is_equal([Enemy.KIND_CHASER])
