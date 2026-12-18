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


func test_profile_rejects_wrong_resource_type_and_noncanonical_paths() -> void:
	var sprite := "res://assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json"
	var rig := "res://assets/sprites/enemies/chimera_boss_parts_meta.json"
	for invalid in [rig, sprite.replace("/sprites/", "/sprites/../sprites/"),
			sprite.replace("/sprites/", "//sprites/"), "res://data/art_spec.json"]:
		assert_str(EnemyProfile.validate({"id": "probe", "sprite_meta": invalid})).contains("sprite_meta")
	assert_str(EnemyProfile.validate({"modular_rig_meta": sprite})).contains("modular_rig_meta")
	assert_str(EnemyProfile.validate({"sprite_meta": sprite})).is_empty()


func test_missing_rig_is_rejected_before_the_run_advances() -> void:
	var fixture := preload("res://tests/support/run_scene_fixture.gd")
	var run := scene_runner(auto_free(fixture.instantiate())).scene() as RunController
	run.battle_catalog = BattleCatalog.new({"l1": func(_seed, _index, _type):
		return {"kinds": [Enemy.KIND_CHIMERA_BOSS], "rig_id": "not_registered"}
	})
	assert_int(run.start_run(151)).is_equal(OK)
	assert_bool(run.select_node(0, 0)).is_false()
	assert_object(run.get_current_room()).is_null()
	assert_bool(run.get_run_state().is_battle_in_progress()).is_false()
	run.battle_catalog = BattleCatalog.new()
	assert_bool(run.select_node(0, 0)).is_true()


func test_enemy_plays_available_move_and_hurt_actions_then_falls_back_for_idle_only_sheet() -> void:
	var runner := scene_runner("res://scenes/rooms/room_01.tscn")
	var room := runner.scene() as BattleRoom
	var enemy := room.get_enemy()
	# 使用含 run/hurt 的现有图集验证通用接缝，不注册新敌人。
	assert_bool(enemy.apply_profile({"sprite_meta": "res://assets/sprites/player/catgirl_96_meta.json"})).is_true()
	var sprite := enemy.get_node("Visual/EnemySprite") as AnimatedSprite2D
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_str(str(sprite.animation)).is_equal("run")
	assert_bool(enemy.take_damage(1, room.get_player().global_position)).is_true()
	assert_str(str(sprite.animation)).is_equal("hurt")
	var sheet := "res://assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json"
	assert_bool(enemy.apply_profile({"sprite_meta": sheet})).is_true()
	sprite = enemy.get_node("Visual/EnemySprite") as AnimatedSprite2D
	assert_str(str(sprite.animation)).is_equal("idle")


func test_bad_frame_geometry_and_dangling_action_references_are_rejected() -> void:
	var meta := ArtMetadata.read("assets/sprites/player/catgirl_96_meta.json")
	var player_empty := meta.duplicate(true)
	player_empty.frames = []
	assert_str(ArtMetadata.validate_sprite(player_empty, true)).is_equal("frames")
	var enemy_empty := ArtMetadata.read("assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json")
	enemy_empty.frames = []
	assert_str(ArtMetadata.validate_sprite(enemy_empty, false)).is_equal("frames")
	meta.actions.attack.cues = [[999, 1]]
	assert_str(ArtMetadata.validate_sprite(meta, true)).contains("actions.attack")
	meta.actions.attack.cues = [[12, 1]]
	meta.frames[0].rect = [9999, 0, 96, 96]
	assert_str(ArtMetadata.validate_sprite(meta, true)).contains("frames")
	var boss := ArtMetadata.read("assets/sprites/enemies/chimera_boss_parts_meta.json")
	boss.poses.idle[0].part = "missing"
	assert_str(ArtMetadata.validate_rig(boss)).contains("poses.idle")
	assert_str(ArtCatalog.validate_entry({"atlas_png": boss.atlas_path}, "boss_prototypes")).contains("meta_json")


func test_diagnose_catalog_reports_bad_table_file_id_and_theme_dependencies() -> void:
	assert_bool(ArtCatalog.diagnose_catalog().ok).is_true()

	var missing_theme_key := ArtMetadata.read("data/art_spec.json")
	missing_theme_key.erase("room_themes")
	var res := ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art_spec.json": missing_theme_key})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("data/art_spec.json").contains("index").contains("room_themes")

	var bad_hermo := ArtMetadata.read("data/art/characters/hermo.json")
	bad_hermo.id = "wrong"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/characters/hermo.json": bad_hermo})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("hermo.json").contains("hermo").contains("id")

	var bad_rooms := ArtMetadata.read("data/art/rooms.json")
	bad_rooms.l2a_baroque.prototype_theme = "bogus"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/rooms.json": bad_rooms})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("rooms.json").contains("l2a_baroque").contains("prototype_theme")

	for entry: Array in [
		["far_parallax_path", "assets/sprites/tiles/missing.png"],
		["near_parallax_path", ""],
		["tileset_path", 4],
		["near_parallax_path", "assets/sprites/tiles/l1_ancient_far.png"],
		["background_rgb", [10, 35, 256]],
	]:
		var rooms := ArtMetadata.read("data/art/rooms.json")
		rooms.l1_ancient[entry[0]] = entry[1]
		res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/rooms.json": rooms})
		assert_bool(res.ok).is_false()
		assert_str(res.error).contains("rooms.json").contains("l1_ancient").contains(entry[0])

	var bad_tiles := ArtMetadata.read("assets/sprites/tiles/room_tileset_32_meta.json")
	bad_tiles.themes.robot.path = "docs/images/anchors/catgirl_anchor_96.png"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"assets/sprites/tiles/room_tileset_32_meta.json": bad_tiles})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("room_tileset_32_meta.json").contains("l2b_lab").contains("themes.robot.path")

	var bad_l1 := ArtMetadata.read("data/art/floors/l1.json")
	bad_l1.erase("boss_prototypes")
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/floors/l1.json": bad_l1})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("l1.json").contains("l1").contains("boss_prototypes")

	var temp_tiles := "user://bad_tileset_meta.json"
	var file := FileAccess.open(temp_tiles, FileAccess.WRITE)
	file.store_string(JSON.stringify({"themes": {"default": {"path": "docs/images/anchors/catgirl_anchor_96.png"}}}))
	file.close()
	assert_object(RoomTheme.load_tileset_texture("default", temp_tiles)).is_null()
	var beetle := "assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_sheet.png"
	var beetle_meta := "assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json"
	assert_str(ArtCatalog.validate_entry({
		"tier": "regular_enemy",
		"pngs": [beetle, beetle],
		"meta_json": beetle_meta,
	}, "enemy_sprites")).contains("pngs")

	var dup_l1 := ArtMetadata.read("data/art/floors/l1.json")
	dup_l1.enemy_sprites.fern_beetle.pngs = [beetle, beetle]
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/floors/l1.json": dup_l1})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("l1.json").contains("fern_beetle").contains("pngs")

	var res_spec := ArtMetadata.read("data/art_spec.json")
	res_spec.room_themes = "res://data/art/rooms.json"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art_spec.json": res_spec})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("art_spec.json").contains("index").contains("room_themes")

	res_spec = ArtMetadata.read("data/art_spec.json")
	res_spec.playable_characters.hermo = "res://data/art/characters/hermo.json"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art_spec.json": res_spec})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("art_spec.json").contains("hermo").contains("playable_characters.hermo")

	res_spec = ArtMetadata.read("data/art_spec.json")
	res_spec.floors.l1 = "res://data/art/floors/l1.json"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art_spec.json": res_spec})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("art_spec.json").contains("l1").contains("floors.l1")

	var res_anchor := ArtMetadata.read("data/art/characters/hermo.json")
	res_anchor.anchor_png = "res://docs/images/anchors/catgirl_anchor_96.png"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/characters/hermo.json": res_anchor})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("hermo.json").contains("hermo").contains("anchor_png")

	var res_hermo := ArtMetadata.read("data/art/characters/hermo.json")
	res_hermo.outfits.default.body_sheet_png = "res://assets/sprites/player/catgirl_body_96_sheet.png"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/characters/hermo.json": res_hermo})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("hermo.json").contains("hermo.default")

	var res_l1 := ArtMetadata.read("data/art/floors/l1.json")
	res_l1.boss_prototypes.chimera_boss.atlas_png = "res://assets/sprites/enemies/chimera_boss_parts.png"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/floors/l1.json": res_l1})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("l1.json").contains("chimera_boss")

	assert_str(EnemyProfile.validate({"sprite_meta": "res://" + beetle_meta})).is_empty()

	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/characters/hermo.json": null})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("hermo.json").contains("hermo").contains("character")

	var bad_lina := ArtMetadata.read("data/art/characters/lina.json")
	bad_lina.anchor_png = "assets/sprites/player/catgirl_body_96_sheet.png"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/characters/lina.json": bad_lina})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("lina.json").contains("lina").contains("anchor_png")

	var valid_lina := ArtMetadata.read("data/art/characters/lina.json")
	valid_lina.anchor_png = "docs/images/anchors/missing_only_offline.png"
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/characters/lina.json": valid_lina})
	assert_bool(res.ok).is_true()

	var l1_bad_ext := ArtMetadata.read("data/art/floors/l1.json")
	l1_bad_ext.enemy_sprites.fern_beetle.pngs.append([])
	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/floors/l1.json": l1_bad_ext})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("l1.json").contains("fern_beetle").contains("pngs")

	res = ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/characters/lina.json": {"id": "lina", "prototype_fallback": []}})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("lina.json").contains("lina").contains("prototype_fallback")


func test_json_duplicate_keys_rejected_while_nested_escapes_and_string_contents_allowed() -> void:
	var single_empty := ArtMetadata.find_duplicate_json_key('{"": 1}')
	assert_bool(single_empty is Dictionary).is_true()
	assert_bool(single_empty.duplicate).is_false()
	assert_bool(ArtMetadata.parse_json_strict('{"": 1}').ok).is_true()
	assert_bool(ArtMetadata.parse_json_strict('{"": {"": 1}, "b": {"": 2}}').ok).is_true()

	var dup_empty := ArtMetadata.find_duplicate_json_key('{"": 1, "": 2}')
	assert_bool(dup_empty is Dictionary).is_true()
	assert_bool(dup_empty.duplicate).is_true()
	assert_str(str(dup_empty.key)).is_empty()
	var dup_empty_parsed := ArtMetadata.parse_json_strict('{"": 1, "": 2}')
	assert_bool(dup_empty_parsed.ok).is_false()

	var dup_after_empty := ArtMetadata.parse_json_strict('{"": 1, "": 2, "id": "hermo", "id": "lina"}')
	assert_bool(dup_after_empty.ok).is_false()
	var empty_table_res := ArtCatalog.diagnose_catalog("data/art_spec.json", {
		"data/art/characters/hermo.json": '{"": 1, "": 2, "id": "hermo", "id": "lina"}',
	})
	assert_bool(empty_table_res.ok).is_false()
	assert_str(empty_table_res.error).contains("hermo.json").contains("hermo")

	var dup_plain := ArtMetadata.parse_json_strict('{"id": "hermo", "id": "lina"}')
	assert_bool(dup_plain.ok).is_false()
	assert_str(dup_plain.error).contains("id")

	var dup_escaped := ArtMetadata.parse_json_strict('{"\\u0069d": "hermo", "id": "hermo"}')
	assert_bool(dup_escaped.ok).is_false()
	assert_str(dup_escaped.error).contains("id")

	var dup_quote := ArtMetadata.parse_json_strict('{"a\\"b": 1, "a\\"b": 2}')
	assert_bool(dup_quote.ok).is_false()
	assert_str(dup_quote.error).contains('a"b')

	var nested_ok := ArtMetadata.parse_json_strict('{"a": {"x": 1}, "b": {"x": 2}, "arr": [{"x": 1}, {"x": 2}]}')
	assert_bool(nested_ok.ok).is_true()

	var string_ok := ArtMetadata.parse_json_strict('{"note": "{\\"x\\": 1, \\"x\\": 2}", "esc": "a\\\\\\"b", "other": "{\\"x\\": 1}"}')
	assert_bool(string_ok.ok).is_true()

	var dup_table := '{"id": "hermo", "id": "hermo", "prototype_fallback": "hermo"}'
	var res := ArtCatalog.diagnose_catalog("data/art_spec.json", {"data/art/characters/hermo.json": dup_table})
	assert_bool(res.ok).is_false()
	assert_str(res.error).contains("hermo.json").contains("hermo").contains("id")

	assert_str(RoomTheme.for_node(1, "bogus", "combat")).is_equal(RoomTheme.DEFAULT)
	assert_dict(BattleRoom.prepare_battle({"theme": RoomTheme.DEFAULT})).is_empty()

	var user_dir := DirAccess.open("user://")
	if user_dir != null and user_dir.file_exists("bad_tileset_meta.json"):
		user_dir.remove("bad_tileset_meta.json")


func test_boss_rig_drives_metadata_poses_and_rejects_bad_rig_meta() -> void:
	var fixture := preload("res://tests/stage7/t0_2/l1/battle_fixture.gd")
	var room := auto_free(fixture.create()) as BattleRoom
	add_child(room)
	var boss := room.get_enemy()
	var rig := boss.get_modular_rig()
	assert_object(rig).is_not_null()
	assert_str(rig.get_pose()).is_equal("idle")

	var shot_poses := []
	boss.projectile_requested.connect(func(_o, _v, _d, _s) -> void:
		shot_poses.append(rig.get_pose())
	)
	var saw_volley := false
	var saw_windup := false
	var saw_slam := false
	for _tick in 220:
		await get_tree().physics_frame
		if rig.get_pose() == "volley_roar":
			saw_volley = true
		elif rig.get_pose() == "windup":
			saw_windup = true
		elif rig.get_pose() == "claw_slam":
			saw_slam = true
		if saw_volley and saw_windup and saw_slam and not shot_poses.is_empty():
			break
	assert_array(shot_poses).is_not_empty()
	assert_str(str(shot_poses[0])).is_equal("volley_roar")
	assert_bool(saw_volley).is_true()
	assert_bool(saw_windup).is_true()
	assert_bool(saw_slam).is_true()

	# 齐射发弹当帧后仍应保持 volley_roar 直到该物理帧结束前同步，且缺省姿势回落 idle。
	await get_tree().physics_frame
	rig.set_pose("nonexistent_pose")
	assert_str(rig.get_pose()).is_equal("idle")

	# 独立验证：发弹信号触发后的同物理帧同步结果。
	var bad_rig_path := "user://bad_rig_meta.json"
	var bad_meta := ArtMetadata.read("assets/sprites/enemies/chimera_boss_parts_meta.json")
	bad_meta.poses.erase("idle")
	var f := FileAccess.open(bad_rig_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(bad_meta))
	f.close()
	var probe_rig: ModularRigController = auto_free(ModularRigController.new())
	assert_str(probe_rig.load_from_meta(bad_rig_path)).contains("poses.idle")
	var user_dir := DirAccess.open("user://")
	if user_dir != null and user_dir.file_exists("bad_rig_meta.json"):
		user_dir.remove("bad_rig_meta.json")


func test_enemy_sprite_tracks_charge_ranged_boss_attack_and_shader_states() -> void:
	var runner := scene_runner("res://scenes/rooms/room_01.tscn")
	var room := runner.scene() as BattleRoom
	var enemy := room.get_enemy()
	var sheet := "res://assets/sprites/player/catgirl_96_meta.json"

	enemy.set_kind(Enemy.KIND_ELITE)
	assert_bool(enemy.apply_profile({
		"sprite_meta": sheet,
		"attack": {"opening_cooldown_ticks": 0, "windup_ticks": 4, "charge_max_ticks": 4},
	})).is_true()
	var sprite := enemy.get_node("Visual/EnemySprite") as AnimatedSprite2D
	assert_bool(sprite.use_parent_material).is_true()
	var saw_telegraph := false
	var saw_attack := false
	for _tick in 24:
		await get_tree().physics_frame
		if enemy.is_telegraphing():
			saw_telegraph = true
			assert_str(str(sprite.animation)).is_equal("idle")
		if enemy.is_charging():
			saw_attack = true
			assert_str(str(sprite.animation)).is_equal("attack")
			break
	assert_bool(saw_telegraph).is_true()
	assert_bool(saw_attack).is_true()

	assert_bool(enemy.take_damage(1, room.get_player().global_position)).is_true()
	assert_str(str(sprite.animation)).is_equal("hurt")
	assert_float(enemy.get_visual_flash()).is_equal(1.0)
	assert_bool(enemy.take_damage(enemy.get_health(), room.get_player().global_position)).is_true()
	await get_tree().physics_frame
	assert_str(str(sprite.animation)).is_equal("idle")
	assert_float(enemy.get_visual_grayscale()).is_greater(0.0)
	assert_float(enemy.get_visual_alpha()).is_less(1.0)

	enemy.reset_for_spawn()
	enemy.set_kind(Enemy.KIND_CHIMERA_BOSS)
	assert_bool(enemy.apply_profile({
		"sprite_meta": sheet,
		"attack": {"opening_volley_cooldown_ticks": 0, "volley_windup_ticks": 2, "opening_cooldown_ticks": 60},
	})).is_true()
	sprite = enemy.get_node("Visual/EnemySprite") as AnimatedSprite2D
	var fired := []
	enemy.projectile_requested.connect(func(_o, _v, _d, _s) -> void:
		fired.append(true)
	)
	for _tick in 12:
		await get_tree().physics_frame
		if not fired.is_empty():
			break
	assert_array(fired).is_not_empty()
	assert_str(str(sprite.animation)).is_equal("attack")
	await get_tree().physics_frame
	assert_str(str(sprite.animation)).is_equal("attack")

	var beetle := "res://assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json"
	enemy.reset_for_spawn()
	assert_bool(enemy.apply_profile({"sprite_meta": beetle})).is_true()
	sprite = enemy.get_node("Visual/EnemySprite") as AnimatedSprite2D
	assert_bool(enemy.take_damage(1, room.get_player().global_position)).is_true()
	assert_str(str(sprite.animation)).is_equal("idle")
	assert_float(enemy.get_visual_flash()).is_equal(1.0)
