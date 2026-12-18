extends GdUnitTestSuite

## 阶段 5 T1b（#94）二/三层三大家族波次接缝：
## `RunController` 按 `(种子, 层, 节点, 节点类型, route.variant)` 生成第 2 层
## 幻想生物 / 机器人、第 3 层类人的普通与精英敌群，并把 `EnemyProfile` 一起
## 下发给 `BattleRoom`，也覆盖 Boss 节点的原型选择。
##
## 断言四类硬边界：
##   1. 普通战 1–2 只且覆盖追击 + 远程，精英战单只冲撞精英（保留 A+B 预警）；
##   2. 同种子复现同一条波次，两个二层变体在真实进战入口可区分；
##   3. 对象池跨波次 / 跨楼层借还不串用外观与参数；
##   4. 既有地图检查点续跑仍从同一路线复现同一波次。

const RunSceneFixture = preload("res://tests/support/run_scene_fixture.gd")
const BattleSettlement = preload("res://scripts/demo/battle_settlement.gd")
const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const SEED := 11
const GROUND_Y := 150.0


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _run: RunController


func before_test() -> void:
	_run = scene_runner(auto_free(RunSceneFixture.instantiate())).scene() as RunController
	_run.start_run(SEED)


func after_test() -> void:
	_run = null


func _node_variant(run: RunController, floor_index: int, node_index: int) -> String:
	return str(RouteGenerator.node_at(run.get_route(), floor_index, node_index).get("variant", ""))


## 在 200 个种子里找第一个二层变体等于目标值的种子。
func _seed_with_variant(variant: String) -> int:
	for seed_value in range(200):
		var entry := RouteGenerator.node_at(RouteGenerator.generate(seed_value), 1, 0)
		if entry.get("variant", "") == variant:
			return seed_value
	return -1


## 以正常节点流程打完一整层；战斗直接清场，其余节点走既有免费离开。
func _walk_floor(run: RunController, floor_index: int) -> void:
	var route := run.get_route()
	for node_index in RouteGenerator.NODES_PER_FLOOR:
		var node_type: String = RouteGenerator.node_at(route, floor_index, node_index)["type"]
		assert_bool(run.select_node(floor_index, node_index)).is_true()
		if node_type in RunController.COMBAT_TYPES:
			var room := run.get_current_room()
			room.parameters.edit("enemy.death_fade_ticks", 2)
			await get_tree().physics_frame
			assert_bool(await BattleSettlement.win_node(
				room, run, node_type, floor_index
			)).is_true()
			if node_type == RouteGenerator.TYPE_BOSS:
				assert_bool(run.continue_weapon_reselect()).is_true()
			else:
				assert_bool(run.choose_contract(0)).is_true()
		else:
			assert_bool(run.submit_node_option_leave()).is_true()


## 起新局、走完前序楼层，再从正常进战入口进入目标层第一个节点。
func _enter_floor(run: RunController, seed_value: int, floor_index: int) -> BattleRoom:
	assert_int(run.start_run(seed_value)).is_equal(OK)
	for walked in range(floor_index):
		await _walk_floor(run, walked)
	assert_bool(run.select_node(floor_index, 0)).is_true()
	return run.get_current_room()


## 当前房间的真实波次快照：原型、实例配置与派生参数，用于同种子复现比对。
func _wave_snapshot(room: BattleRoom) -> Dictionary:
	var rows: Array = []
	for enemy in room.get_enemies():
		rows.append({
			"kind": enemy.get_kind(),
			"profile": enemy.get_profile(),
			"body_size": enemy.get_body_size(),
			"max_health": enemy.get_max_health(),
			"contact_damage": enemy.get_contact_damage(),
			"move_speed": enemy.get_move_speed(),
		})
	return {"kinds": room.get_enemy_kinds(), "rows": rows}


## 真实进战房间必须逐槽位等于纯函数计划，外观/参数与 `body_size` 同步。
func _assert_room_wave_matches(
	run: RunController, room: BattleRoom, seed_value: int, floor_index: int,
	node_index: int, node_type: String, family: String,
) -> void:
	var variant := _node_variant(run, floor_index, node_index)
	var expected_kinds := RunController.battle_wave_kinds(
		seed_value, floor_index, node_index, node_type, variant
	)
	var expected_profiles := RunController.battle_wave_profiles(
		seed_value, floor_index, node_index, node_type, variant
	)
	assert_array(room.get_enemy_kinds()).is_equal(expected_kinds)
	var enemies := room.get_enemies()
	assert_int(enemies.size()).is_equal(expected_kinds.size())
	assert_float(room.world_scale).is_equal(2.0)
	for index in enemies.size():
		var enemy := enemies[index]
		var profile: Dictionary = expected_profiles[index]
		assert_str(enemy.get_kind()).is_equal(expected_kinds[index])
		assert_dict(enemy.get_profile()).is_equal(profile)
		assert_bool(str(profile["id"]).begins_with(family)).is_true()
		var canonical_size: Vector2 = profile["body_size"]
		var body_size := canonical_size * 2.0
		assert_vector(enemy.get_body_size()).is_equal(body_size)
		# 接触 / 受击基准框随实例外形同步，再由共享收缩/外扩像素派生实际判定框。
		assert_vector(enemy.get_contact_base_box().size).is_equal(body_size)
		assert_vector(enemy.get_hurt_base_box().size).is_equal(body_size)
		assert_vector(enemy.get_contact_box().size).is_equal(body_size - Vector2(8.0, 8.0))
		assert_vector(enemy.get_hurt_box().size).is_equal(body_size + Vector2(8.0, 8.0))
		assert_int(enemy.get_max_health()).is_equal(int(profile["max_health"]))
		assert_int(enemy.get_health()).is_equal(int(profile["max_health"]))
		assert_int(enemy.get_contact_damage()).is_equal(int(profile["contact_damage"]))
		assert_float(enemy.get_move_speed()).is_equal(2.0 * float(profile["move_speed"]))
		assert_float(enemy.get_stop_distance()).is_equal(2.0 * float(profile["stop_distance"]))


func test_floor1_normal_wave_is_one_or_two_chasers_and_plants() -> void:
	var expected := RunController.battle_wave_kinds(
		SEED, 0, 0, RouteGenerator.TYPE_COMBAT
	)
	assert_bool(expected.size() >= 1 and expected.size() <= 2).is_true()
	for kind in expected:
		assert_bool(kind in [Enemy.KIND_CHASER, Enemy.KIND_PLANT]).is_true()
	# 首层普通战给追击虫槽位挂蕨芽甲虫实例配置（T1-1）；其余槽位仍走共享表默认。
	var expected_profiles := RunController.battle_wave_profiles(
		SEED, 0, 0, RouteGenerator.TYPE_COMBAT
	)
	assert_int(expected_profiles.size()).is_equal(expected.size())

	assert_bool(_run.select_node(0, 0)).is_true()
	var room := _run.get_current_room()
	assert_array(room.get_enemy_kinds()).is_equal(expected)
	for index in expected.size():
		var enemy: Enemy = room.get_enemies()[index]
		assert_int(enemy.get_max_health()).is_equal(30)
		assert_int(enemy.get_contact_damage()).is_equal(10)
		if expected[index] == Enemy.KIND_CHASER:
			assert_str(str(enemy.get_profile().get("id", ""))).is_equal("fern_beetle")
			assert_bool(enemy.has_node("Visual/EnemySprite")).is_true()
		else:
			assert_bool(enemy.get_profile().is_empty()).is_true()
	if expected.size() == 2:
		assert_float(room.get_enemies()[0].position.x - room.get_enemies()[1].position.x) \
			.is_equal(160.0)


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
	assert_array(RunController.battle_wave_profiles(
		SEED, 0, 0, RouteGenerator.TYPE_ELITE
	)).is_empty()
	assert_array(RunController.battle_wave_profiles(
		SEED, 0, 0, RouteGenerator.TYPE_BOSS
	)).is_empty()


func test_floor_two_and_three_nodes_use_real_family_waves() -> void:
	for floor_index in [1, 2]:
		var variant := RouteGenerator.VARIANT_FANTASY_BEAST if floor_index == 1 else ""
		var family := EnemyWaveCatalog.family_for(floor_index, variant)
		for node_index in RouteGenerator.NODES_PER_FLOOR:
			var kinds := RunController.battle_wave_kinds(
				SEED, floor_index, node_index, RouteGenerator.TYPE_COMBAT, variant
			)
			var profiles := RunController.battle_wave_profiles(
				SEED, floor_index, node_index, RouteGenerator.TYPE_COMBAT, variant
			)
			assert_int(kinds.size()).is_between(1, 2)
			assert_int(profiles.size()).is_equal(kinds.size())
			assert_bool(kinds.has(Enemy.KIND_CHASER)).is_true()
			for index in kinds.size():
				assert_bool(kinds[index] in [Enemy.KIND_CHASER, Enemy.KIND_PLANT]).is_true()
				assert_str(EnemyProfile.validate(profiles[index])).is_empty()
				assert_bool(str(profiles[index]["id"]).begins_with(family)).is_true()

			var elite_kinds := RunController.battle_wave_kinds(
				SEED, floor_index, node_index, RouteGenerator.TYPE_ELITE, variant
			)
			var elite_profiles := RunController.battle_wave_profiles(
				SEED, floor_index, node_index, RouteGenerator.TYPE_ELITE, variant
			)
			assert_array(elite_kinds).is_equal([Enemy.KIND_ELITE])
			assert_int(elite_profiles.size()).is_equal(1)
			assert_dict(elite_profiles[0]).is_equal(
				EnemyWaveCatalog.profile(family, EnemyWaveCatalog.ROLE_ELITE)
			)
			assert_bool(bool(
				elite_profiles[0].get("charge_telegraph", true)
			)).is_true()

		var direct_boss: bool = floor_index == 2 or variant == RouteGenerator.VARIANT_FANTASY_BEAST
		var expected_kind := Enemy.KIND_CHIMERA_BOSS if direct_boss else Enemy.KIND_CHASER
		assert_array(RunController.battle_wave_kinds(
			SEED, floor_index, 5, RouteGenerator.TYPE_BOSS, variant
		)).is_equal([expected_kind])
		assert_int(RunController.battle_wave_profiles(
			SEED, floor_index, 5, RouteGenerator.TYPE_BOSS, variant
		).size()).is_equal(1 if direct_boss else 0)

	# 同一个二层节点，两个变体的角色顺序一致但家族配置完全不同。
	var fantasy := RunController.battle_wave_profiles(
		SEED, 1, 0, RouteGenerator.TYPE_COMBAT, RouteGenerator.VARIANT_FANTASY_BEAST
	)
	var robot := RunController.battle_wave_profiles(
		SEED, 1, 0, RouteGenerator.TYPE_COMBAT, RouteGenerator.VARIANT_ROBOT
	)
	assert_int(fantasy.size()).is_equal(robot.size())
	for index in fantasy.size():
		assert_str(str(fantasy[index]["id"])).is_not_equal(str(robot[index]["id"]))
		assert_bool(fantasy[index]["body_size"] != robot[index]["body_size"]).is_true()
		assert_bool(fantasy[index]["body_color"] != robot[index]["body_color"]).is_true()


func test_floor_two_entry_spawns_each_variant_family_and_replays_the_same_seed() -> void:
	var fantasy_seed := _seed_with_variant(RouteGenerator.VARIANT_FANTASY_BEAST)
	var robot_seed := _seed_with_variant(RouteGenerator.VARIANT_ROBOT)
	assert_int(fantasy_seed).is_greater_equal(0)
	assert_int(robot_seed).is_greater_equal(0)

	var fantasy_room := await _enter_floor(_run, fantasy_seed, 1)
	_assert_room_wave_matches(
		_run, fantasy_room, fantasy_seed, 1, 0, RouteGenerator.TYPE_COMBAT,
		EnemyWaveCatalog.FAMILY_FANTASY_BEAST
	)
	assert_str(fantasy_room.get_theme_id()).is_equal("l2a_baroque")
	var fantasy_snapshot := _wave_snapshot(fantasy_room)

	var robot_room := await _enter_floor(_run, robot_seed, 1)
	_assert_room_wave_matches(
		_run, robot_room, robot_seed, 1, 0, RouteGenerator.TYPE_COMBAT,
		EnemyWaveCatalog.FAMILY_ROBOT
	)
	assert_str(robot_room.get_theme_id()).is_equal("l2b_lab")

	# 同种子重开：真实进战入口的波次配置逐项复现。
	var replay_room := await _enter_floor(_run, fantasy_seed, 1)
	assert_dict(_wave_snapshot(replay_room)).is_equal(fantasy_snapshot)


func test_floor_three_entry_spawns_the_humanoid_family() -> void:
	var room := await _enter_floor(_run, SEED, 2)
	_assert_room_wave_matches(
		_run, room, SEED, 2, 0, RouteGenerator.TYPE_COMBAT,
		EnemyWaveCatalog.FAMILY_HUMANOID
	)


func test_family_elite_waves_keep_the_combined_charge_telegraph() -> void:
	var runner := scene_runner(ROOM_SCENE)
	var room := runner.scene() as BattleRoom
	room.set_node_mode(true)
	room.parameters.edit("enemy.death_fade_ticks", 2)
	var player := room.get_player()
	player.position = Vector2(80.0, GROUND_Y)
	player.velocity = Vector2.ZERO
	var source := ScriptedInputSource.new()
	source.set_frames([])
	player.set_input_source(source)
	var probe := PhysicsProbe.new()
	probe.process_physics_priority = 10
	room.add_child(probe)

	for family: String in EnemyWaveCatalog.FAMILIES:
		var profile := EnemyWaveCatalog.profile(
			family, EnemyWaveCatalog.ROLE_ELITE
		)
		room.configure_wave([Enemy.KIND_ELITE], [400.0], [profile])
		var elite := room.get_enemy()
		assert_str(elite.get_kind()).is_equal(Enemy.KIND_ELITE)
		assert_dict(elite.get_profile()).is_equal(profile)
		var body_size: Vector2 = profile["body_size"]
		var saw_windup := false
		var max_progress := 0.0
		for tick in 120:
			await probe.ticked
			if elite.get_behavior_state() != Enemy.BEHAVIOR_WINDUP:
				continue
			saw_windup = true
			assert_bool(elite.is_charge_telegraph_active()).is_true()
			assert_int(elite.get_charge_telegraph_direction()).is_equal(elite.get_facing())
			max_progress = maxf(max_progress, elite.get_charge_telegraph_progress())
			# B 通道的视觉挤压不参与判定：接触/受击框仍严格跟随实例外形。
			assert_vector(elite.get_contact_box().size).is_equal(
				body_size - Vector2(4.0, 4.0)
			)
			assert_vector(elite.get_hurt_box().size).is_equal(
				body_size + Vector2(4.0, 4.0)
			)
			if max_progress >= 0.5:
				break
		assert_bool(saw_windup).is_true()
		assert_float(max_progress).is_greater(0.0)


func test_pool_borrow_between_waves_never_leaks_family_appearance_or_parameters() -> void:
	var runner := scene_runner(ROOM_SCENE)
	var room := runner.scene() as BattleRoom
	room.set_node_mode(true)

	# 二层普通战跨家族：同层同节点的角色数一致，整批对象被借出复用。
	var fantasy := EnemyWaveCatalog.wave_for(
		SEED, 1, 0, RouteGenerator.TYPE_COMBAT, RouteGenerator.VARIANT_FANTASY_BEAST
	)
	room.configure_wave(fantasy["kinds"], [], fantasy["profiles"])
	var fantasy_enemies := room.get_enemies()
	var fantasy_instance_ids: Array = []
	var fantasy_profile_ids: Array = []
	for slot in fantasy_enemies.size():
		fantasy_instance_ids.append(fantasy_enemies[slot].get_instance_id())
		fantasy_profile_ids.append(str(fantasy["profiles"][slot]["id"]))
		assert_vector(fantasy_enemies[slot].get_body_size()) \
			.is_equal(fantasy["profiles"][slot]["body_size"])

	var robot := EnemyWaveCatalog.wave_for(
		SEED, 1, 0, RouteGenerator.TYPE_COMBAT, RouteGenerator.VARIANT_ROBOT
	)
	assert_int(robot["kinds"].size()).is_equal(fantasy["kinds"].size())
	room.configure_wave(robot["kinds"], [], robot["profiles"])
	var robot_enemies := room.get_enemies()
	var robot_instance_ids: Array = []
	for slot in robot_enemies.size():
		var enemy := robot_enemies[slot]
		var profile: Dictionary = robot["profiles"][slot]
		robot_instance_ids.append(enemy.get_instance_id())
		assert_str(enemy.get_kind()).is_equal(robot["kinds"][slot])
		assert_dict(enemy.get_profile()).is_equal(profile)
		assert_vector(enemy.get_body_size()).is_equal(profile["body_size"])
		assert_that((enemy.get_node("Visual/Body") as ColorRect).color) \
			.is_equal(profile["body_color"])
		assert_int(enemy.get_max_health()).is_equal(int(profile["max_health"]))
		assert_int(enemy.get_contact_damage()).is_equal(int(profile["contact_damage"]))
		assert_float(enemy.get_move_speed()).is_equal(float(profile["move_speed"]))
		assert_bool(fantasy_profile_ids.has(str(profile["id"]))).is_false()
	assert_array(robot_instance_ids).contains_exactly_in_any_order(fantasy_instance_ids)

	# 二层精英 → 三层精英：同一只池对象跨楼层复用，配置整体切换。
	var fantasy_elite := EnemyWaveCatalog.wave_for(
		SEED, 1, 0, RouteGenerator.TYPE_ELITE, RouteGenerator.VARIANT_FANTASY_BEAST
	)
	room.configure_wave(fantasy_elite["kinds"], [], fantasy_elite["profiles"])
	var borrowed_elite := room.get_enemy()
	var humanoid_elite := EnemyWaveCatalog.wave_for(
		SEED, 2, 0, RouteGenerator.TYPE_ELITE, ""
	)
	room.configure_wave(humanoid_elite["kinds"], [], humanoid_elite["profiles"])
	var reused_elite := room.get_enemy()
	assert_that(reused_elite).is_same(borrowed_elite)
	assert_dict(reused_elite.get_profile()).is_equal(humanoid_elite["profiles"][0])
	assert_str(str(reused_elite.get_profile()["id"])) \
		.is_not_equal(str(fantasy_elite["profiles"][0]["id"]))
	assert_vector(reused_elite.get_body_size()) \
		.is_equal(humanoid_elite["profiles"][0]["body_size"])
	assert_int(reused_elite.get_max_health()) \
		.is_equal(int(humanoid_elite["profiles"][0]["max_health"]))
	assert_float(reused_elite.get_move_speed()) \
		.is_equal(float(humanoid_elite["profiles"][0]["move_speed"]))

	# 换回未配置的占位波次：实例配置被彻底清空，参数回到 KIND 默认。
	room.configure_wave([Enemy.KIND_CHASER], [500.0])
	var bare := room.get_enemy()
	assert_bool(bare.get_profile().is_empty()).is_true()
	assert_str(bare.get_kind()).is_equal(Enemy.KIND_CHASER)
	assert_vector(bare.get_body_size()).is_equal(Vector2(20.0, 20.0))
	assert_int(bare.get_max_health()).is_equal(30)
	assert_int(bare.get_contact_damage()).is_equal(10)
	assert_float(bare.get_move_speed()).is_equal(30.0)
	assert_that((bare.get_node("Visual/Outline") as ColorRect).visible).is_false()
	assert_that((bare.get_node("Visual/Patch") as ColorRect).visible).is_false()


func test_map_checkpoint_resume_replays_the_same_floor_two_wave() -> void:
	var root := RunSceneFixture.scratch_root()
	var first := scene_runner(
		auto_free(RunSceneFixture.instantiate(root))
	).scene() as RunController
	assert_int(first.start_run(SEED, 0)).is_equal(OK)
	await _walk_floor(first, 0)
	var expected_variant := _node_variant(first, 1, 0)
	var expected_kinds := RunController.battle_wave_kinds(
		SEED, 1, 0, RouteGenerator.TYPE_COMBAT, expected_variant
	)
	var expected_profiles := RunController.battle_wave_profiles(
		SEED, 1, 0, RouteGenerator.TYPE_COMBAT, expected_variant
	)

	var record := RunSaveCodec.store(root, 0).read()
	assert_int(record.status).is_equal(SaveStore.Status.OK)
	assert_str(str(record.envelope["payload"]["resume_phase"])) \
		.is_equal(RunSaveCodec.MAP)

	var resumed := scene_runner(
		auto_free(RunSceneFixture.instantiate(root))
	).scene() as RunController
	assert_int(resumed.resume_run(0, record.envelope)).is_equal(OK)
	assert_bool(resumed.select_node(1, 0)).is_true()
	var room := resumed.get_current_room()
	assert_array(room.get_enemy_kinds()).is_equal(expected_kinds)
	var enemies := room.get_enemies()
	for index in enemies.size():
		assert_dict(enemies[index].get_profile()).is_equal(expected_profiles[index])

	for file_name in DirAccess.get_files_at(root):
		assert_int(DirAccess.remove_absolute(root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(root)).is_equal(OK)
