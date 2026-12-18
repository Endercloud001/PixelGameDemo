extends GdUnitTestSuite

## T1-1 蕨芽甲虫（L1 普通怪）：资源与元数据、L1 普通波次登场、正常开局与
## 三条既有音效/现有瓦片、受击闪白与死亡消散、清场再进房无残留。

const ROOM_2X := "res://scenes/rooms/room_01_scale2x.tscn"
const RunFixture := preload("res://tests/support/run_scene_fixture.gd")
const L1Profiles := preload("res://scripts/rooms/floors/l1/profiles.gd")
const BEETLE_META := "res://assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json"
const BEETLE_SHEET := "res://assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_sheet.png"
const BEETLE_META_REL := "assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json"


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


func _probe(node: Node) -> PhysicsProbe:
	var probe := PhysicsProbe.new()
	probe.process_physics_priority = 10
	node.add_child(probe)
	return probe


func _advance(probe: PhysicsProbe, ticks := 1) -> void:
	for _i in ticks:
		await probe.ticked


func _has_fern_beetle(enemies: Array) -> bool:
	for enemy: Enemy in enemies:
		if is_instance_valid(enemy) and str(enemy.get_profile().get("id", "")) == "fern_beetle":
			return true
	return false


func _seed_with_two_combat_nodes() -> int:
	for candidate in range(1, 400):
		var route := RouteGenerator.generate(candidate)
		if RouteGenerator.node_at(route, 0, 0).type == RouteGenerator.TYPE_COMBAT \
				and RouteGenerator.node_at(route, 0, 1).type == RouteGenerator.TYPE_COMBAT:
			return candidate
	return -1


func test_l1_normal_plans_attach_fern_beetle_profile_while_legacy_kinds_stay_unchanged() -> void:
	var combinations := {}
	for seed_value in range(1, 40):
		for node_index in [0, 1, 2]:
			var plan := BattleCatalog.new().plan(
				seed_value, 0, node_index, RouteGenerator.TYPE_COMBAT, ""
			)
			var kinds: Array = plan.kinds
			assert_bool(kinds.size() >= 1 and kinds.size() <= 2).is_true()
			var profiles: Array = plan.get("profiles", [])
			assert_int(profiles.size()).is_equal(kinds.size())
			for index in kinds.size():
				assert_bool(kinds[index] in [Enemy.KIND_CHASER, Enemy.KIND_PLANT]).is_true()
				if kinds[index] == Enemy.KIND_CHASER:
					var profile: Dictionary = profiles[index]
					assert_str(str(profile.get("id", ""))).is_equal("fern_beetle")
					assert_str(str(profile.get("sprite_meta", ""))).is_equal(BEETLE_META)
					assert_str(EnemyProfile.validate(profile)).is_empty()
					assert_bool(profile.has("attack")).is_true()
					assert_int(int(profile.attack.get("windup_ticks", 0))).is_greater(0)
					assert_int(int(profile.attack.get("charge_max_ticks", 0))).is_greater(0)
					assert_bool(profile.get("attack_box") is Rect2).is_true()
					assert_bool((profile.attack_box as Rect2).size.x > 0.0).is_true()
				else:
					assert_dict(profiles[index]).is_empty()
			combinations[str(kinds)] = true
	assert_int(combinations.size()).is_equal(3)

	# 精英与 Boss 计划不挂普通怪配置。
	var elite := BattleCatalog.new().plan(11, 0, 0, RouteGenerator.TYPE_ELITE, "")
	assert_array(elite.kinds).is_equal([Enemy.KIND_ELITE])
	assert_bool(elite.has("profiles")).is_false()
	var boss := BattleCatalog.new().plan(11, 0, 0, RouteGenerator.TYPE_BOSS, "")
	assert_array(boss.kinds).is_equal([Enemy.KIND_CHIMERA_BOSS])
	assert_str(str(boss.rig_id)).is_equal("chimera_boss")
	assert_bool(boss.has("profiles")).is_false()


func test_fern_beetle_metadata_actions_and_l1_codex_entry_match_the_new_identity() -> void:
	var meta := ArtMetadata.read(BEETLE_META_REL)
	assert_str(ArtMetadata.validate_sprite(meta, false)).is_empty()
	assert_float(float(meta.cell_size[0])).is_equal(96.0)
	assert_float(float(meta.cell_size[1])).is_equal(96.0)
	assert_float(float(meta.pivot_in_cell[0])).is_equal(48.0)
	assert_float(float(meta.pivot_in_cell[1])).is_equal(84.0)
	assert_int(int(meta.body_sheet.pose_count)).is_equal(11)
	assert_int(meta.frames.size()).is_equal(11)
	for action: String in ["idle", "move", "windup", "attack"]:
		assert_bool(meta.actions.has(action)).is_true()
		assert_bool((meta.actions[action].cues as Array).is_empty()).is_false()
	var loaded := SpriteMetadataLoader.load_character_sheet(BEETLE_META)
	assert_str(str(loaded.get("error", ""))).is_empty()
	assert_vector(loaded.pivot_offset).is_equal(Vector2(-48, -84))
	var frames := loaded.sprite_frames as SpriteFrames
	for action: String in ["idle", "move", "windup", "attack"]:
		assert_bool(frames.has_animation(action)).is_true()
		assert_int(frames.get_frame_count(action)).is_greater(0)

	var sheet_file := FileAccess.open(BEETLE_SHEET, FileAccess.READ)
	assert_object(sheet_file).is_not_null()
	var bytes := sheet_file.get_length()
	var spec := ArtMetadata.read("data/art_spec.json")
	assert_int(bytes).is_greater(0)
	assert_int(bytes).is_less_equal(int(spec.canvas_tiers.regular_enemy.max_bytes_per_enemy))
	assert_int(int(meta.body_sheet.get("file_size_bytes", -1))).is_equal(bytes)

	var codex: Variant = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/meta/codex_l1.json")
	)
	assert_bool(codex is Array).is_true()
	var ids: Array = []
	var beetle_entry := {}
	for entry: Dictionary in codex:
		ids.append(str(entry.get("id", "")))
		if str(entry.get("id", "")) == "fern_beetle":
			beetle_entry = entry
	assert_int(ids.slice(0, 7).size()).is_equal(7)
	assert_bool(ids.slice(0, 7).has("fern_beetle")).is_true()
	assert_str(str(beetle_entry.get("title", ""))).is_equal("蕨芽甲虫")
	assert_str(str(beetle_entry.get("mechanism", ""))).contains("压低前足")
	assert_str(str(beetle_entry.get("mechanism", ""))).contains("扑咬")


func test_normal_run_start_spawns_fern_beetle_with_existing_tiles_and_sfx() -> void:
	var root := RunFixture.scratch_root()
	var run := scene_runner(auto_free(RunFixture.instantiate(root))).scene() as RunController
	assert_int(run.start_run(11, 0, "longsword", "hermo", "default")).is_equal(OK)
	assert_bool(run.select_node(0, 0)).is_true()
	var room := run.get_current_room()
	assert_object(room).is_not_null()
	assert_str(room.get_theme_id()).is_equal("l1_ancient")
	assert_object(RoomTheme.load_tileset_texture("l1_ancient")).is_not_null()
	var enemies := room.get_enemies()
	assert_bool(enemies.size() >= 1).is_true()
	assert_bool(_has_fern_beetle(enemies)).is_true()
	var beetle: Enemy
	for enemy: Enemy in enemies:
		if enemy.get_kind() == Enemy.KIND_CHASER:
			beetle = enemy
			break
	assert_object(beetle).is_not_null()
	assert_str(str(beetle.get_profile().get("id", ""))).is_equal("fern_beetle")
	assert_bool(beetle.has_node("Visual/EnemySprite")).is_true()
	var sprite := beetle.get_node("Visual/EnemySprite") as AnimatedSprite2D
	assert_bool(sprite.sprite_frames.has_animation("idle")).is_true()
	assert_bool(sprite.sprite_frames.has_animation("move")).is_true()
	assert_bool(sprite.sprite_frames.has_animation("windup")).is_true()
	assert_bool(sprite.sprite_frames.has_animation("attack")).is_true()
	assert_str(str(sprite.animation)).is_equal("idle")
	assert_bool((beetle.get_node("Visual/Body") as CanvasItem).visible).is_false()
	assert_vector(beetle.get_body_size()).is_equal(Vector2(60.0, 52.0))

	var probe := _probe(room)
	await _advance(probe, 2)
	assert_float(beetle.velocity.x).is_less(0.0)
	assert_str(str(sprite.animation)).is_equal("move")
	assert_str(str(sprite.animation)).is_not_equal("idle")

	var store := SettlementCoordinator.new(root)
	var meta := store.read_meta()
	assert_int(meta.status).is_equal(SaveStore.Status.OK)
	assert_int(meta.envelope.payload.encountered.enemies.count("fern_beetle")).is_equal(1)

	for path: String in [
		"res://assets/audio/sfx/ui/ui_page_next.wav",
		"res://assets/audio/sfx/pickup/pickup_coin_c5.wav",
		"res://assets/audio/sfx/combat/last_stand_shatter.wav",
	]:
		assert_bool(FileAccess.file_exists(path)).is_true()
	var audio: Variant = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/audio_spec.json")
	)
	assert_bool(audio is Dictionary).is_true()
	var sfx_ids: Array = []
	for entry: Dictionary in audio.sfx:
		sfx_ids.append(str(entry.get("id", "")))
	for id: String in ["ui_page_next", "pickup_coin_scale", "combat_last_stand_shatter"]:
		assert_bool(sfx_ids.has(id)).is_true()


func test_fern_beetle_melee_hit_flashes_and_lethal_fade_dissolves_into_pool() -> void:
	var room := auto_free(preload(ROOM_2X).instantiate()) as BattleRoom
	add_child(room)
	room.set_node_mode(true)
	assert_bool(room.configure_battle(BattleCatalog.new().plan(
		11, 0, 0, RouteGenerator.TYPE_COMBAT, ""
	))).is_true()
	var probe := _probe(room)
	var wins := [0]
	room.battle_won.connect(func() -> void: wins[0] += 1)
	room.parameters.edit("enemy.death_fade_ticks", 4)
	await _advance(probe, 1)
	var player := room.get_player()
	var beetle: Enemy
	for enemy: Enemy in room.get_enemies():
		if enemy.get_kind() == Enemy.KIND_CHASER:
			beetle = enemy
			break
	assert_object(beetle).is_not_null()
	beetle.position = Vector2(140.0, 308.0)
	player.reset_for_room(Vector2(64.0, 314.0))
	await _advance(probe, 2)

	var press := ActionState.new()
	press.attack_pressed = true
	var frames: Array[ActionState] = [press]
	for _i in 40:
		frames.append(ActionState.new())
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	player.set_input_source(source)
	var max_health := beetle.get_max_health()
	var saw_flash := false
	var saw_hit := false
	for _tick in 30:
		await probe.ticked
		if beetle.get_health() < max_health and not saw_hit:
			saw_hit = true
			assert_bool(beetle.take_damage(0, player.global_position)).is_false()
			assert_bool(beetle.is_flashing() or beetle.get_health() < max_health).is_true()
		if beetle.get_visual_flash() > 0.0:
			saw_flash = true
			assert_float(beetle.get_visual_flash()).is_equal(1.0)
		if saw_hit and saw_flash:
			break
	assert_bool(saw_hit).is_true()
	assert_bool(saw_flash).is_true()
	var combat := room.get_node("RoomCombat") as RoomCombat
	assert_int(combat.get_hit_count()).is_greater_equal(1)

	# 致死伤害进入灰度淡出消散，淡出结束后归还对象池且不重复结算胜利。
	beetle.take_damage(beetle.get_health(), player.global_position)
	assert_bool(beetle.is_dying()).is_true()
	var saw_fade := false
	for _tick in 10:
		await probe.ticked
		if beetle.get_visual_grayscale() > 0.0 and beetle.get_visual_alpha() < 1.0:
			saw_fade = true
			assert_float(beetle.get_visual_grayscale()).is_greater(0.0)
			assert_float(beetle.get_visual_alpha()).is_less(1.0)
			break
	assert_bool(saw_fade).is_true()
	for enemy: Enemy in room.get_enemies():
		if is_instance_valid(enemy) and enemy.is_targetable():
			enemy.notify_contact_landed()
			enemy.take_damage(enemy.get_max_health(), player.global_position)
	var cleared := false
	for _tick in 120:
		await probe.ticked
		if room.get_enemies().is_empty() and wins[0] == 1:
			cleared = true
			break
	assert_bool(cleared).is_true()
	assert_int(wins[0]).is_equal(1)
	assert_int(room.get_pool_stats()["enemy"]["active"]).is_zero()
	assert_int(room.get_active_projectile_count()).is_zero()
	await _advance(probe, 6)
	assert_int(wins[0]).is_equal(1)


func test_clearing_fern_beetle_room_then_entering_next_room_leaves_no_residue() -> void:
	var seed_value := _seed_with_two_combat_nodes()
	assert_int(seed_value).is_greater(0)
	var root := RunFixture.scratch_root()
	var run := scene_runner(auto_free(RunFixture.instantiate(root))).scene() as RunController
	assert_int(run.start_run(seed_value, 0, "longsword", "hermo", "default")).is_equal(OK)
	assert_bool(run.select_node(0, 0)).is_true()
	var first_room := run.get_current_room()
	assert_object(first_room).is_not_null()
	var first_enemies := first_room.get_enemies()
	assert_bool(first_enemies.size() >= 1).is_true()
	assert_bool(_has_fern_beetle(first_enemies)).is_true()
	var first_ids: Array = []
	for enemy: Enemy in first_enemies:
		first_ids.append(enemy.get_instance_id())
	first_room.parameters.edit("enemy.death_fade_ticks", 2)
	# 探针挂在 RunController 下：胜利后房间会被冻结，挂在房间里会收不到 tick。
	var probe := _probe(run)
	for enemy: Enemy in first_enemies:
		enemy.notify_contact_landed()
		enemy.take_damage(enemy.get_max_health(), first_room.get_player().global_position)
	var settled := false
	for _tick in 120:
		await probe.ticked
		if run.is_awaiting_contract():
			settled = true
			break
	assert_bool(settled).is_true()
	assert_bool(run.choose_contract(0)).is_true()
	assert_object(run.get_current_room()).is_null()
	await run.get_tree().process_frame
	await run.get_tree().process_frame
	assert_bool(is_instance_valid(first_room)).is_false()

	# 再次进房：新房间只有本次波次的完整敌人，无上一场残留。
	assert_bool(run.select_node(0, 1)).is_true()
	var second_room := run.get_current_room()
	assert_object(second_room).is_not_null()
	var second_enemies := second_room.get_enemies()
	assert_bool(second_enemies.size() >= 1).is_true()
	assert_bool(_has_fern_beetle(second_enemies)).is_true()
	assert_int(second_room.get_pool_stats()["enemy"]["active"]).is_equal(second_enemies.size())
	assert_int(second_room.get_node("Enemies").get_child_count()).is_equal(second_enemies.size())
	assert_int(second_room.get_active_projectile_count()).is_zero()
	var combat := second_room.get_node("RoomCombat") as RoomCombat
	assert_bool(combat.get_player_projectiles().is_empty()).is_true()
	for enemy: Enemy in second_enemies:
		assert_bool(first_ids.has(enemy.get_instance_id())).is_false()
		assert_bool(enemy.is_targetable()).is_true()
		assert_bool(enemy.is_dying()).is_false()
		assert_bool(enemy.is_in_hitstun()).is_false()
		assert_int(enemy.get_health()).is_equal(enemy.get_max_health())
		assert_float(enemy.get_visual_flash()).is_equal(0.0)
		assert_float(enemy.get_visual_grayscale()).is_equal(0.0)
		assert_float(enemy.get_visual_alpha()).is_equal(1.0)
		if enemy.get_kind() == Enemy.KIND_CHASER:
			assert_str(str(enemy.get_profile().get("id", ""))).is_equal("fern_beetle")
			assert_bool(enemy.has_node("Visual/EnemySprite")).is_true()
			var sprite := enemy.get_node("Visual/EnemySprite") as AnimatedSprite2D
			assert_str(str(sprite.animation)).is_equal("idle")
	var store := SettlementCoordinator.new(root)
	assert_int(store.read_meta().envelope.payload.encountered.enemies.count("fern_beetle")) \
		.is_equal(1)
