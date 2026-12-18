extends GdUnitTestSuite

## 阶段 5 T1a（#93）二层场景变体绑定：`route.variant` 只切换共享碰撞布局下的
## 视觉主题（背景、地面/墙体/平台着色与主题装饰），同种子复现，碰撞布局不变。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const RunSceneFixture = preload("res://tests/support/run_scene_fixture.gd")
const BattleSettlement = preload("res://scripts/demo/battle_settlement.gd")

const COLLISION_PATHS: Array[String] = ["Floor", "WallLeft", "WallRight", "Platform"]

var _runner: GdUnitSceneRunner
var _room: BattleRoom


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene() as BattleRoom


func after_test() -> void:
	_room = null
	_runner = null


## 固定种子：在 200 个种子里找第一个二层变体等于目标值的种子。
func _seed_with_variant(variant: String) -> int:
	for seed_value in range(200):
		var entry := RouteGenerator.node_at(RouteGenerator.generate(seed_value), 1, 0)
		if entry.get("variant", "") == variant:
			return seed_value
	return -1


## 静态碰撞布局快照：位置、层掩码与形状尺寸都是共享地形的一部分。
func _collision_layout(room: BattleRoom) -> Array:
	var rows: Array = []
	for path in COLLISION_PATHS:
		var body := room.get_node(path) as StaticBody2D
		var shape_node := body.get_node("CollisionShape2D") as CollisionShape2D
		var shape := shape_node.shape as RectangleShape2D
		rows.append([
			path,
			body.position,
			body.collision_layer,
			body.collision_mask,
			shape.size,
			shape_node.one_way_collision,
		])
	return rows


## 视觉矩形快照：主题只允许改颜色，不允许改位置与尺寸。
func _visual_layout(room: BattleRoom) -> Array:
	var rows: Array = []
	for path in COLLISION_PATHS:
		var visual := room.get_node(path + "/Visual") as ColorRect
		rows.append([path, visual.position, visual.size])
	return rows


func test_theme_id_binds_to_the_floor_two_route_variant() -> void:
	var fantasy_seed := _seed_with_variant(RouteGenerator.VARIANT_FANTASY_BEAST)
	var robot_seed := _seed_with_variant(RouteGenerator.VARIANT_ROBOT)
	assert_int(fantasy_seed).is_greater_equal(0)
	assert_int(robot_seed).is_greater_equal(0)

	for seed_value in [fantasy_seed, robot_seed]:
		var route := RouteGenerator.generate(seed_value)
		var variant: String = RouteGenerator.node_at(route, 1, 0)["variant"]
		for node_index in RouteGenerator.NODES_PER_FLOOR:
			var expected := "l2a_baroque"
			if variant == RoomTheme.ROBOT:
				expected = "l2b_boss_industrial" if node_index == 7 else "l2b_lab"
			assert_str(RunController.battle_theme_id(route, 1, node_index)).is_equal(expected)
		for node_index in [0, 3, 7]:
			assert_str(RunController.battle_theme_id(route, 0, node_index)).is_equal("l1_ancient")
			assert_str(RunController.battle_theme_id(route, 2, node_index)).is_equal("l3_ancient_city")

	assert_str(RunController.battle_theme_id([], 1, 0)).is_equal(RoomTheme.DEFAULT)
	var crafted := [{"floor_index": 1, "node_index": 0, "type": "combat", "variant": "bogus"}]
	assert_str(RunController.battle_theme_id(crafted, 1, 0)).is_equal(RoomTheme.DEFAULT)


func test_room_switches_only_the_visuals_and_keeps_the_collision_layout() -> void:
	var default_snapshot := _room.get_theme_snapshot()
	var default_layout := _collision_layout(_room)
	var default_visuals := _visual_layout(_room)
	assert_str(_room.get_theme_id()).is_equal(RoomTheme.DEFAULT)
	assert_int(_room.get_theme_decor_count()).is_zero()

	var fantasy_snapshot := {}
	for theme_id in [RoomTheme.FANTASY_BEAST, RoomTheme.ROBOT]:
		_room.configure_scene_theme(theme_id)
		assert_str(_room.get_theme_id()).is_equal(theme_id)
		var snapshot := _room.get_theme_snapshot()
		if theme_id == RoomTheme.FANTASY_BEAST:
			fantasy_snapshot = snapshot
		assert_that(snapshot["background"]).is_not_equal(default_snapshot["background"])
		assert_that(snapshot["floor"]).is_not_equal(default_snapshot["floor"])
		assert_int(_room.get_theme_decor_count()).is_greater(0)
		assert_int(snapshot["decor"].size()).is_equal(_room.get_theme_decor_count())
		# 主题装饰必须落在可见区域：不压进地板视觉（164..180）被整块遮住。
		var floor_visual := _room.get_node("Floor/Visual") as ColorRect
		var floor_top := (_room.get_node("Floor") as StaticBody2D).position.y + floor_visual.position.y
		for entry: Dictionary in snapshot["decor"]:
			var decor_rect: Rect2 = entry["rect"]
			assert_float(decor_rect.end.y).is_less_equal(floor_top)
		# 共享碰撞布局与视觉矩形都不随主题变化。
		assert_array(_collision_layout(_room)).is_equal(default_layout)
		assert_array(_visual_layout(_room)).is_equal(default_visuals)

	assert_array(_room.get_theme_snapshot()["decor"]).is_not_equal(fantasy_snapshot["decor"])

	# 切回默认主题：装饰清空、颜色回到场景原值。
	_room.configure_scene_theme("")
	assert_str(_room.get_theme_id()).is_equal(RoomTheme.DEFAULT)
	assert_int(_room.get_theme_decor_count()).is_zero()
	assert_that(_room.get_theme_snapshot()["background"]).is_equal(default_snapshot["background"])
	assert_that(_room.get_theme_snapshot()["floor"]).is_equal(default_snapshot["floor"])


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


## 从正常进战入口走到第二层，返回真实入战的房间。
func _enter_floor_two(run: RunController, seed_value: int) -> BattleRoom:
	assert_int(run.start_run(seed_value)).is_equal(OK)
	await _walk_floor(run, 0)
	assert_bool(run.select_node(1, 0)).is_true()
	return run.get_current_room()


func test_floor_two_entry_uses_the_variant_theme_and_replays_with_the_same_seed() -> void:
	var fantasy_seed := _seed_with_variant(RouteGenerator.VARIANT_FANTASY_BEAST)
	var robot_seed := _seed_with_variant(RouteGenerator.VARIANT_ROBOT)
	var run := scene_runner(auto_free(RunSceneFixture.instantiate())).scene() as RunController

	var fantasy_room := await _enter_floor_two(run, fantasy_seed)
	assert_str(fantasy_room.get_theme_id()).is_equal("l2a_baroque")
	var fantasy_snapshot := fantasy_room.get_theme_snapshot()
	var fantasy_layout := _collision_layout(fantasy_room)
	assert_int(fantasy_room.get_theme_decor_count()).is_greater(0)

	# 同种子复现：主题、颜色与装饰逐项一致，碰撞布局也一致。
	var replay_room := await _enter_floor_two(run, fantasy_seed)
	assert_str(replay_room.get_theme_id()).is_equal("l2a_baroque")
	var replay_snapshot := replay_room.get_theme_snapshot()
	assert_that(replay_snapshot["background"]).is_equal(fantasy_snapshot["background"])
	assert_that(replay_snapshot["floor"]).is_equal(fantasy_snapshot["floor"])
	assert_that(replay_snapshot["wall"]).is_equal(fantasy_snapshot["wall"])
	assert_that(replay_snapshot["platform"]).is_equal(fantasy_snapshot["platform"])
	assert_array(replay_snapshot["decor"]).is_equal(fantasy_snapshot["decor"])
	assert_array(_collision_layout(replay_room)).is_equal(fantasy_layout)

	# 机器人变体：同一碰撞布局、不同视觉主题。
	var robot_room := await _enter_floor_two(run, robot_seed)
	assert_str(robot_room.get_theme_id()).is_equal("l2b_lab")
	var robot_snapshot := robot_room.get_theme_snapshot()
	assert_that(robot_snapshot["background"]).is_not_equal(fantasy_snapshot["background"])
	assert_that(robot_snapshot["floor"]).is_not_equal(fantasy_snapshot["floor"])
	assert_array(robot_snapshot["decor"]).is_not_equal(fantasy_snapshot["decor"])
	assert_array(_collision_layout(robot_room)).is_equal(fantasy_layout)
