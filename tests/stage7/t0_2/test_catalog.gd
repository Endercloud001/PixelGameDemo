extends GdUnitTestSuite


func test_four_characters_resolve_missing_outfits_to_playable_defaults() -> void:
	for id in ["hermo", "lina", "gnosis", "lumi"]:
		var appearance: Dictionary = ArtCatalog.appearance(id, "alternate")
		assert_str(appearance["outfit_id"]).is_equal("default")
		var sheet := SpriteMetadataLoader.load_character_sheet(appearance["meta_path"])
		assert_str(sheet["error"]).is_empty()
		for weapon in ["longsword", "dual_blades", "bow", "staff"]:
			assert_object(SpriteMetadataLoader.load_weapon_sprite_frames(sheet["meta"], weapon)).is_not_null()
	assert_dict(ArtCatalog.appearance("unknown", "default")).is_empty()


func test_enemy_sheet_is_exclusive_and_released_on_pool_reset() -> void:
	var runner := scene_runner("res://scenes/rooms/room_01.tscn")
	var room := runner.scene() as BattleRoom
	var enemy := room.get_enemy()
	var sheet := "res://assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json"
	var rig := "res://assets/sprites/enemies/chimera_boss_parts_meta.json"
	assert_str(EnemyProfile.validate({"sprite_meta": sheet, "modular_rig_meta": rig})).is_not_empty()
	assert_str(EnemyProfile.validate({"sprite_meta": ""})).is_not_empty()
	assert_bool(enemy.apply_profile({"sprite_meta": sheet})).is_true()
	assert_bool(enemy.has_node("Visual/EnemySprite")).is_true()
	enemy.reset_for_spawn()
	assert_bool(enemy.has_node("Visual/EnemySprite")).is_false()
	assert_bool(enemy.get_node("Visual/Body").visible).is_true()


func test_five_room_themes_load_on_shared_geometry() -> void:
	var runner := scene_runner("res://scenes/rooms/room_01.tscn")
	var room := runner.scene() as BattleRoom
	var platform := room.get_node("Platform") as Node2D
	var original := platform.transform
	for row in [
		[0, "", "combat", "l1_ancient"],
		[1, "fantasy_beast", "boss", "l2a_baroque"],
		[1, "robot", "elite", "l2b_lab"],
		[1, "robot", "boss", "l2b_boss_industrial"],
		[2, "", "boss", "l3_ancient_city"],
	]:
		var id: String = row[3]
		var route := RouteGenerator.generate(42)
		var node := RouteGenerator.node_at(route, row[0], 0)
		node.variant = row[1]
		node.type = row[2]
		assert_str(RunController.battle_theme_id(route, row[0], 0)).is_equal(id)
		room.configure_scene_theme(id)
		assert_str(room.get_theme_id()).is_equal(id)
		assert_object(RoomTheme.load_tileset_texture(id)).is_not_null()
		assert_that(platform.transform).is_equal(original)


func test_replacing_one_floor_changes_only_its_waves() -> void:
	var standard = BattleCatalog.new()
	var replacement = BattleCatalog.new({"l2a": func(_seed, _index, _type):
		return {"kinds": [Enemy.KIND_ELITE], "profiles": []}
	})
	for row in [[0, ""], [1, "fantasy_beast"], [1, "robot"], [2, ""]]:
		var before: Dictionary = standard.plan(151, row[0], 0, "combat", row[1])
		var after: Dictionary = replacement.plan(151, row[0], 0, "combat", row[1])
		if row[1] == "fantasy_beast":
			assert_array(after.kinds).is_equal([Enemy.KIND_ELITE])
			assert_array(before.kinds).is_not_equal(after.kinds)
		else:
			assert_dict(after).is_equal(before)


func test_replacement_keeps_real_route_and_reward_offers() -> void:
	var fixture := preload("res://tests/support/run_scene_fixture.gd")
	var settlement := preload("res://scripts/demo/battle_settlement.gd")
	var run := scene_runner(auto_free(fixture.instantiate())).scene() as RunController
	var offers := []
	var route := []
	for attempt in 2:
		if attempt == 1:
			run.battle_catalog = BattleCatalog.new({"l1": func(_seed, _index, _type):
				return {"kinds": [Enemy.KIND_ELITE]}
			})
		assert_int(run.start_run(151)).is_equal(OK)
		if attempt == 0:
			route = run.get_route().duplicate(true)
		else:
			assert_array(run.get_route()).is_equal(route)
		var reward := 0
		for index in RouteGenerator.NODES_PER_FLOOR:
			if reward == 2:
				break
			assert_bool(run.select_node(0, index)).is_true()
			var node_type: String = RouteGenerator.node_at(route, 0, index).type
			if node_type not in RunController.COMBAT_TYPES:
				assert_bool(run.submit_node_option_leave()).is_true()
				continue
			var room := run.get_current_room()
			if attempt == 1:
				assert_array(room.get_enemy_kinds()).is_equal([Enemy.KIND_ELITE])
			room.parameters.edit("enemy.death_fade_ticks", 2)
			await get_tree().physics_frame
			assert_bool(await settlement.win_node(room, run, node_type, 0)).is_true()
			if attempt == 0:
				offers.append(run.get_offered_contracts().duplicate(true))
			else:
				assert_array(run.get_offered_contracts()).is_equal(offers[reward])
			assert_bool(run.choose_contract(0)).is_true()
			reward += 1
		assert_int(reward).is_equal(2)


func test_switching_weapons_keeps_body_and_hand_frame_aligned() -> void:
	var runner := scene_runner("res://scenes/rooms/room_01_scale2x.tscn")
	var room := runner.scene() as BattleRoom
	var player := room.get_player()
	var body := player.get_node("Visual/CatgirlSpriteRoot/CatgirlBody") as AnimatedSprite2D
	var weapon := player.get_node("Visual/CatgirlSpriteRoot/CatgirlWeapon") as AnimatedSprite2D
	for id in ["hermo", "lina", "gnosis", "lumi"]:
		player.apply_character_skin(id, "default")
		var frames := body.sprite_frames
		for weapon_id in ["longsword", "dual_blades", "bow", "staff"]:
			assert_bool(player.set_weapon_id(weapon_id)).is_true()
			assert_bool(body.sprite_frames == frames).is_true()
			assert_bool(weapon.sprite_frames != frames).is_true()
			assert_vector(weapon.offset).is_equal(body.offset)
			assert_int(weapon.frame).is_equal(body.frame)
			assert_bool(weapon.flip_h == body.flip_h).is_true()
