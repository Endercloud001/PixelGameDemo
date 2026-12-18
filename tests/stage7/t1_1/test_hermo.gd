extends GdUnitTestSuite

## T1-1 赫默默认装：96×96 / 27 帧 / 足底 (48,86)、四武器叠层、左右朝向、
## 二段跳、受击、蓄力与近战的握点对齐，以及判定与攻击时刻不漂移。

const ROOM_2X := "res://scenes/rooms/room_01_scale2x.tscn"
const RunFixture := preload("res://tests/support/run_scene_fixture.gd")
const META_PATH := "res://assets/sprites/player/catgirl_96_meta.json"
const META_REL := "assets/sprites/player/catgirl_96_meta.json"
const PLAYER_ACTIONS := ["idle", "run", "stop", "attack", "jump", "land", "hurt", "knockback"]
const WEAPONS := ["longsword", "dual_blades", "bow", "staff"]


## 子节点在父节点之后处理，所以这个探针恰好在一个完整物理 tick 结束时发信号。
class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


func _open_room(empty := true) -> BattleRoom:
	var room := auto_free(preload(ROOM_2X).instantiate()) as BattleRoom
	add_child(room)
	if empty:
		room.set_node_mode(true)
		room.configure_wave([])
	return room


func _probe(node: Node) -> PhysicsProbe:
	var probe := PhysicsProbe.new()
	probe.process_physics_priority = 10
	node.add_child(probe)
	return probe


func _advance(probe: PhysicsProbe, ticks := 1) -> void:
	for _i in ticks:
		await probe.ticked


func _drive(player: Player, frames: Array[ActionState]) -> void:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	player.set_input_source(source)


func _hold_frames(ticks: int, axis := 0.0) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for _i in ticks:
		frames.append(ActionState.of_axis(axis))
	return frames


func _assert_layer_aligned(body: AnimatedSprite2D, layer: AnimatedSprite2D) -> void:
	assert_str(str(layer.animation)).is_equal(str(body.animation))
	assert_int(layer.frame).is_equal(body.frame)
	assert_float(layer.frame_progress).is_equal_approx(body.frame_progress, 0.001)
	assert_vector(layer.offset).is_equal(body.offset)
	assert_bool(layer.flip_h == body.flip_h).is_true()
	assert_object(body.sprite_frames.get_frame_texture(body.animation, body.frame)).is_not_null()
	assert_object(layer.sprite_frames.get_frame_texture(layer.animation, layer.frame)).is_not_null()


func _weapon_layer_row(layer: AnimatedSprite2D) -> int:
	var atlas := layer.sprite_frames.get_frame_texture(layer.animation, layer.frame) as AtlasTexture
	assert_object(atlas).is_not_null()
	return int(atlas.region.position.y)


func _weapon_sheet_row(weapon: String) -> int:
	return WEAPONS.find(weapon) * 96


func test_hermo_default_outfit_manifest_is_96_cells_27_poses_with_four_weapon_layers() -> void:
	var appearance := ArtCatalog.appearance("hermo", "default")
	assert_str(str(appearance.get("outfit_id", ""))).is_equal("default")
	assert_str(str(appearance.get("meta_path", ""))).is_equal(META_PATH)
	var meta := ArtMetadata.read(META_REL)
	assert_bool(bool(meta.get("body_is_weapon_free", false))).is_true()
	assert_float(float(meta.cell_size[0])).is_equal(96.0)
	assert_float(float(meta.cell_size[1])).is_equal(96.0)
	assert_float(float(meta.pivot_in_cell[0])).is_equal(48.0)
	assert_float(float(meta.pivot_in_cell[1])).is_equal(86.0)
	assert_int(int(meta.body_sheet.pose_count)).is_equal(27)
	assert_int(int(meta.body_sheet.columns)).is_equal(9)
	assert_int(int(meta.body_sheet.rows)).is_equal(3)
	assert_int(int(meta.weapon_sheet.columns)).is_equal(27)
	assert_int(int(meta.weapon_sheet.rows)).is_equal(4)
	var rows: Dictionary = meta.weapon_sheet.weapon_rows
	assert_int(int(rows.get("longsword", -1))).is_equal(0)
	assert_int(int(rows.get("dual_blades", -1))).is_equal(1)
	assert_int(int(rows.get("bow", -1))).is_equal(2)
	assert_int(int(rows.get("staff", -1))).is_equal(3)
	assert_int(meta.frames.size()).is_equal(27)
	var frame_ids := {}
	for index in 27:
		var frame: Dictionary = meta.frames[index]
		assert_int(int(frame.index)).is_equal(index)
		assert_int(int(frame.rect[0])).is_equal((index % 9) * 96)
		assert_int(int(frame.rect[1])).is_equal((index / 9) * 96)
		assert_int(int(frame.rect[2])).is_equal(96)
		assert_int(int(frame.rect[3])).is_equal(96)
		assert_bool(frame.has("hand_anchor")).is_true()
		assert_int(frame.hand_anchor.size()).is_equal(2)
		frame_ids[index] = true
	for action: String in PLAYER_ACTIONS:
		assert_bool(meta.actions.has(action)).is_true()
		var cues: Array = meta.actions[action].cues
		assert_bool(cues.is_empty()).is_false()
		for cue: Variant in cues:
			assert_bool(cue is Array).is_true()
			assert_int(cue.size()).is_equal(2)
			assert_bool(frame_ids.has(int(cue[0]))).is_true()
			assert_float(float(cue[1])).is_greater(0.0)

	var loaded := SpriteMetadataLoader.load_character_sheet(META_PATH)
	assert_str(str(loaded.get("error", ""))).is_empty()
	assert_vector(loaded.pivot_offset).is_equal(Vector2(-48, -86))
	var body_frames := loaded.sprite_frames as SpriteFrames
	for action: String in PLAYER_ACTIONS:
		assert_bool(body_frames.has_animation(action)).is_true()
		assert_int(body_frames.get_frame_count(action)).is_greater(0)
	for weapon: String in WEAPONS:
		var weapon_frames := SpriteMetadataLoader.load_weapon_sprite_frames(loaded.meta, weapon)
		assert_object(weapon_frames).is_not_null()
		for action: String in PLAYER_ACTIONS:
			assert_int(weapon_frames.get_frame_count(action)) \
				.is_equal(body_frames.get_frame_count(action))


func test_first_batch_png_budget_and_headroom_are_reported() -> void:
	var spec := ArtMetadata.read("data/art_spec.json")
	var character_tier: Dictionary = spec.canvas_tiers.playable_character
	var enemy_tier: Dictionary = spec.canvas_tiers.regular_enemy
	var body_bytes := _file_size("res://assets/sprites/player/catgirl_body_96_sheet.png")
	var weapon_bytes := _file_size("res://assets/sprites/player/catgirl_weapons_96_sheet.png")
	var beetle_bytes := _file_size(
		"res://assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_sheet.png"
	)
	assert_int(body_bytes).is_greater(0)
	assert_int(weapon_bytes).is_greater(0)
	assert_int(beetle_bytes).is_greater(0)
	assert_int(body_bytes).is_less_equal(int(character_tier.max_bytes_body_sheet))
	assert_int(weapon_bytes).is_less_equal(int(character_tier.max_bytes_weapon_sheet))
	assert_int(beetle_bytes).is_less_equal(int(enemy_tier.max_bytes_per_enemy))
	print("T1_1_PNG hm_body=%d/%d headroom=%d" % [
		body_bytes, int(character_tier.max_bytes_body_sheet),
		int(character_tier.max_bytes_body_sheet) - body_bytes,
	])
	print("T1_1_PNG hm_weapon=%d/%d headroom=%d" % [
		weapon_bytes, int(character_tier.max_bytes_weapon_sheet),
		int(character_tier.max_bytes_weapon_sheet) - weapon_bytes,
	])
	print("T1_1_PNG fern_beetle=%d/%d headroom=%d" % [
		beetle_bytes, int(enemy_tier.max_bytes_per_enemy),
		int(enemy_tier.max_bytes_per_enemy) - beetle_bytes,
	])


func _file_size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return -1
	return file.get_length()


func _png_palette_stats(path: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	var image := Image.new()
	var error := image.load_png_from_buffer(bytes)
	assert_int(error).is_equal(OK)
	image.convert(Image.FORMAT_RGBA8)
	var data := image.get_data()
	var colors := {}
	var visible := 0
	var semi_transparent := 0
	for offset in range(0, data.size(), 4):
		var alpha := data[offset + 3]
		if alpha == 0:
			continue
		visible += 1
		if alpha != 255:
			semi_transparent += 1
		var key := int(data[offset]) | (int(data[offset + 1]) << 8) | (int(data[offset + 2]) << 16)
		colors[key] = true
	var heights: Array[int] = []
	for index in 27:
		var region := image.get_region(Rect2i((index % 9) * 96, (index / 9) * 96, 96, 96))
		heights.append(region.get_used_rect().size.y)
	return {
		"visible": visible, "colors": colors.size(), "semi": semi_transparent,
		"heights": heights,
	}


func test_hermo_body_sheet_uses_10_to_14_opaque_colors_and_binary_alpha() -> void:
	var body := _png_palette_stats("res://assets/sprites/player/catgirl_body_96_sheet.png")
	var weapon := _png_palette_stats("res://assets/sprites/player/catgirl_weapons_96_sheet.png")
	assert_int(int(body["semi"])).is_equal(0)
	assert_int(int(body["colors"])).is_greater_equal(10)
	assert_int(int(body["colors"])).is_less_equal(14)
	assert_int(int(body["visible"])).is_equal(58716)
	assert_int(int(weapon["semi"])).is_equal(0)
	assert_int(int(weapon["colors"])).is_greater_equal(10)
	assert_int(int(weapon["colors"])).is_less_equal(14)
	print("T1_1_PALETTE hm_body_colors=%d visible=%d semi=%d hm_weapon_colors=%d" % [
		int(body["colors"]), int(body["visible"]), int(body["semi"]), int(weapon["colors"]),
	])


func test_hermo_body_frame_visible_heights_stay_within_68_to_82_px() -> void:
	var body := _png_palette_stats("res://assets/sprites/player/catgirl_body_96_sheet.png")
	var heights: Array = body["heights"]
	assert_int(heights.size()).is_equal(27)
	for height: Variant in heights:
		assert_int(int(height)).is_greater_equal(68)
		assert_int(int(height)).is_less_equal(82)
	assert_int(int(heights[0])).is_equal(77)
	assert_int(int(heights[17])).is_equal(82)
	var minimum := 999
	var maximum := 0
	for height: Variant in heights:
		minimum = mini(minimum, int(height))
		maximum = maxi(maximum, int(height))
	print("T1_1_HEIGHT frames=%s min=%d max=%d f17=%d" % [
		str(heights), minimum, maximum, int(heights[17]),
	])


func test_hermo_runtime_rig_has_four_decoupled_weapon_layers_and_mirrors_facing() -> void:
	var room := _open_room()
	var player := room.get_player()
	var probe := _probe(room)
	await _advance(probe, 5)
	assert_bool(player.is_catgirl_sprite_enabled()).is_true()
	var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
	var body := root.get_node("CatgirlBody") as AnimatedSprite2D
	var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D
	assert_bool(body.centered).is_false()
	assert_bool(layer.centered).is_false()
	assert_vector(body.offset).is_equal(Vector2(-48, -86))
	assert_vector(layer.offset).is_equal(body.offset)
	assert_float(root.position.y).is_equal(player.get_body_base_box().end.y)
	assert_int(layer.get_index()).is_greater(body.get_index())
	assert_bool((player.get_node("Visual/Body") as CanvasItem).visible).is_false()
	assert_bool((player.get_node("Visual/Slash") as CanvasItem).visible).is_false()

	var body_frames := body.sprite_frames
	for weapon: String in WEAPONS:
		assert_bool(player.set_weapon_id(weapon)).is_true()
		assert_bool(layer.sprite_frames != body_frames).is_true()
		assert_vector(layer.offset).is_equal(body.offset)
		_assert_layer_aligned(body, layer)
		for action: String in PLAYER_ACTIONS:
			assert_int(layer.sprite_frames.get_frame_count(action)) \
				.is_equal(body_frames.get_frame_count(action))
			assert_int(layer.sprite_frames.get_frame_count(action)).is_greater(0)
		assert_int(body_frames.get_frame_count("attack")).is_equal(5)

	# 朝左：整个 SpriteRoot 随 Visual 镜像，武器与身体共用同一翻转。
	_drive(player, _hold_frames(4, -1.0))
	await _advance(probe, 4)
	assert_int(player.facing).is_equal(-1)
	assert_float(signf(root.global_transform.x.x)).is_equal(-1.0)
	assert_str(player.get_catgirl_animation()).is_equal("run")
	_assert_layer_aligned(body, layer)
	# 朝右：恢复正朝向并保持对齐。
	_drive(player, _hold_frames(6, 1.0))
	await _advance(probe, 6)
	assert_int(player.facing).is_equal(1)
	assert_float(signf(root.global_transform.x.x)).is_equal(1.0)
	_assert_layer_aligned(body, layer)


func test_hermo_equip_weapon_syncs_weapon_layer_before_first_physics_frame() -> void:
	var room := _open_room()
	var player := room.get_player()
	var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
	var body := root.get_node("CatgirlBody") as AnimatedSprite2D
	var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D
	# 不 await 任何物理帧：正常装备入口 equip_weapon 必须立刻换到目标武器行。
	assert_int(_weapon_layer_row(layer)).is_equal(_weapon_sheet_row("longsword"))
	for weapon: String in WEAPONS:
		assert_bool(player.equip_weapon(weapon)).is_true()
		assert_str(player.get_weapon_id()).is_equal(weapon)
		assert_int(_weapon_layer_row(layer)).is_equal(_weapon_sheet_row(weapon))
		_assert_layer_aligned(body, layer)


func test_hermo_normal_run_equip_entry_shows_requested_weapon_before_first_tick() -> void:
	var run := scene_runner(auto_free(RunFixture.instantiate())).scene() as RunController
	for weapon: String in WEAPONS:
		assert_int(run.start_run(11, -1, weapon, "hermo", "default")).is_equal(OK)
		assert_bool(run.select_node(0, 0)).is_true()
		var room := run.get_current_room()
		assert_object(room).is_not_null()
		var player := room.get_player()
		assert_str(player.get_weapon_id()).is_equal(weapon)
		var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
		var body := root.get_node("CatgirlBody") as AnimatedSprite2D
		var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D
		# RunController 在入房时 equip_weapon 后立刻 apply_character_skin；首物理帧前即应显示新武器。
		assert_int(_weapon_layer_row(layer)).is_equal(_weapon_sheet_row(weapon))
		_assert_layer_aligned(body, layer)
		# 同一 meta 路径下的角色皮肤设置不得让已同步的武器层回退或早退。
		player.apply_character_skin("lina", "default")
		assert_int(_weapon_layer_row(layer)).is_equal(_weapon_sheet_row(weapon))
		_assert_layer_aligned(body, layer)


func test_hermo_apply_character_skin_same_meta_early_return_still_syncs_weapon_layer() -> void:
	var room := _open_room()
	var player := room.get_player()
	var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
	var body := root.get_node("CatgirlBody") as AnimatedSprite2D
	var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D
	assert_bool(player.equip_weapon("staff")).is_true()
	player.apply_character_skin("lina", "default")
	assert_int(_weapon_layer_row(layer)).is_equal(_weapon_sheet_row("staff"))
	# 同 meta 路径的 enable_catgirl_sprite 早退分支也要补齐武器层同步。
	player.weapon_actions.equip("dual_blades")
	player.apply_character_skin("gnosis", "default")
	assert_int(_weapon_layer_row(layer)).is_equal(_weapon_sheet_row("dual_blades"))
	_assert_layer_aligned(body, layer)
	# 武器层同步后后续 set_weapon_id 仍保持一致。
	assert_bool(player.set_weapon_id("bow")).is_true()
	assert_int(_weapon_layer_row(layer)).is_equal(_weapon_sheet_row("bow"))
	_assert_layer_aligned(body, layer)


func test_hermo_melee_pose_hitbox_grip_and_facing_share_the_same_ticks() -> void:
	var room := _open_room()
	var player := room.get_player()
	var probe := _probe(room)
	await _advance(probe, 5)
	var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
	var body := root.get_node("CatgirlBody") as AnimatedSprite2D
	var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D
	var spawn := player.global_position

	for weapon: String in ["longsword", "dual_blades"]:
		assert_bool(player.set_weapon_id(weapon)).is_true()
		for direction: int in [1, -1]:
			player.reset_for_room(spawn)
			await _advance(probe, 2)
			var press := ActionState.of_axis(float(direction))
			press.attack_pressed = true
			var frames: Array[ActionState] = [press]
			frames.append_array(_hold_frames(60, float(direction)))
			_drive(player, frames)
			var active_frames := {}
			var saw_anticipation := false
			var saw_recovery := false
			for tick in 60:
				await probe.ticked
				if player.get_catgirl_animation() == "attack":
					assert_str(str(body.animation)).is_equal("attack")
					assert_str(str(layer.animation)).is_equal("attack")
					assert_int(layer.frame).is_equal(body.frame)
					assert_float(layer.frame_progress).is_equal_approx(
						body.frame_progress, 0.001
					)
					assert_float(signf(root.global_transform.x.x)).is_equal(float(direction))
					if player.has_attack_box():
						var expected := 2 if player.weapon_actions.is_second_slash else 1
						assert_int(body.frame).is_equal(expected)
						assert_int(layer.frame).is_equal(expected)
						assert_float(signf(player.weapon_actions.melee().facing())) \
							.is_equal(float(direction))
						var box := player.get_attack_box()
						assert_bool(box.size.x > 0.0 and box.size.y > 0.0).is_true()
						assert_float(signf(box.get_center().x - player.global_position.x)) \
							.is_equal(float(direction))
						active_frames[expected] = true
					else:
						assert_bool(body.frame in [0, 3]).is_true()
						if body.frame == 0:
							saw_anticipation = true
						elif body.frame == 3:
							saw_recovery = true
				elif tick > 2 and not player.is_slashing():
					break
			assert_bool(saw_anticipation).is_true()
			assert_bool(saw_recovery).is_true()
			if weapon == "dual_blades":
				assert_int(active_frames.size()).is_equal(2)
				assert_bool(active_frames.has(1)).is_true()
				assert_bool(active_frames.has(2)).is_true()
			else:
				assert_int(active_frames.size()).is_equal(1)
				assert_bool(active_frames.has(1)).is_true()


func test_hermo_bow_charge_and_release_reach_the_arrow_on_the_same_tick() -> void:
	var room := _open_room()
	var player := room.get_player()
	var combat := room.get_node("RoomCombat") as RoomCombat
	var probe := _probe(room)
	var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
	var body := root.get_node("CatgirlBody") as AnimatedSprite2D
	var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D
	assert_bool(player.set_weapon_id("bow")).is_true()
	await _advance(probe, 5)

	var press := ActionState.new()
	press.attack_pressed = true
	press.attack_held = true
	var hold := ActionState.new()
	hold.attack_held = true
	var frames: Array[ActionState] = [press]
	for _i in 40:
		frames.append(hold)
	var source := ScriptedInputSource.new()
	player.set_input_source(source)
	source.set_frames(frames)
	await _advance(probe, 6)
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_int(body.frame).is_equal(0)
	_assert_layer_aligned(body, layer)
	assert_int(combat.get_player_projectiles().size()).is_equal(0)

	await _advance(probe, 20)
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_int(body.frame).is_equal(1)
	_assert_layer_aligned(body, layer)
	assert_int(combat.get_player_projectiles().size()).is_equal(0)

	var release := ActionState.new()
	release.attack_released = true
	source.set_frames([release])
	await probe.ticked
	assert_int(combat.get_player_projectiles().size()).is_equal(1)
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_int(body.frame).is_equal(2)
	_assert_layer_aligned(body, layer)

	# 左右朝向都使用同一组随朝向镜像的发射原点与角色锚点。
	for direction: int in [1, -1]:
		player.reset_for_room(player.global_position)
		await _advance(probe, 2)
		_drive(player, _hold_frames(4, float(direction)))
		await _advance(probe, 4)
		assert_int(player.facing).is_equal(direction)
		assert_vector(player.get_ranged_origin()).is_equal(
			player.get_visual_anchor() + Vector2(14.0 * float(direction), -14.0)
		)


func test_hermo_staff_tap_and_hold_charge_keep_weapon_grip_and_release_ticks() -> void:
	var room := _open_room()
	var player := room.get_player()
	var combat := room.get_node("RoomCombat") as RoomCombat
	var probe := _probe(room)
	var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
	var body := root.get_node("CatgirlBody") as AnimatedSprite2D
	var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D
	assert_bool(player.set_weapon_id("staff")).is_true()
	await _advance(probe, 5)

	# 短按：松手当帧出法球，身体与武器层切到前指帧。
	var tap_press := ActionState.new()
	tap_press.attack_pressed = true
	tap_press.attack_held = true
	var tap_release := ActionState.new()
	tap_release.attack_released = true
	var source := ScriptedInputSource.new()
	player.set_input_source(source)
	source.set_frames([tap_press, tap_release])
	await probe.ticked
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_int(body.frame).is_equal(0)
	_assert_layer_aligned(body, layer)
	assert_int(combat.get_player_projectiles().size()).is_equal(0)
	await probe.ticked
	assert_int(combat.get_player_projectiles().size()).is_equal(1)
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_int(body.frame).is_equal(1)
	_assert_layer_aligned(body, layer)
	await _advance(probe, 20)
	assert_str(player.get_catgirl_animation()).is_equal("idle")

	# 长按：持续施法期间锁定施法帧并发射法球，松手切到收势帧。
	var hold := ActionState.new()
	hold.attack_held = true
	var hold_frames_in: Array[ActionState] = [tap_press]
	for _i in 22:
		hold_frames_in.append(hold)
	var projectile_count := combat.get_player_projectiles().size()
	source.set_frames(hold_frames_in)
	await probe.ticked
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_int(body.frame).is_equal(0)
	_assert_layer_aligned(body, layer)
	await _advance(probe, 12)
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_bool(body.frame in [1, 2]).is_true()
	_assert_layer_aligned(body, layer)
	await _advance(probe, 8)
	assert_int(combat.get_player_projectiles().size()).is_greater(projectile_count)
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_bool(body.frame in [1, 2]).is_true()
	_assert_layer_aligned(body, layer)
	source.set_frames([tap_release])
	await probe.ticked
	assert_str(player.get_catgirl_animation()).is_equal("attack")
	assert_int(body.frame).is_equal(3)
	_assert_layer_aligned(body, layer)
	await _advance(probe, 15)
	assert_str(player.get_catgirl_animation()).is_equal("idle")


func test_hermo_double_jump_air_ring_then_land_keeps_weapon_layer_aligned() -> void:
	var room := _open_room()
	var player := room.get_player()
	var probe := _probe(room)
	room.parameters.edit("player.max_jumps", 2)
	await _advance(probe, 5)
	assert_bool(player.is_grounded()).is_true()
	var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
	var body := root.get_node("CatgirlBody") as AnimatedSprite2D
	var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D

	var jump := ActionState.new()
	jump.jump_pressed = true
	jump.jump_held = true
	var hold := ActionState.new()
	hold.jump_held = true
	var frames: Array[ActionState] = [jump, hold, hold, hold, hold, hold, jump]
	for _i in 90:
		frames.append(hold)
	var source := ScriptedInputSource.new()
	player.set_input_source(source)
	source.set_frames(frames)
	await probe.ticked
	assert_str(player.get_catgirl_animation()).is_equal("jump")
	assert_float(player.velocity.y).is_equal_approx(-player.jump_speed, 0.01)
	assert_str(player.get_catgirl_animation()).is_equal("jump")
	assert_int(body.frame).is_equal(0)
	_assert_layer_aligned(body, layer)
	await _advance(probe, 5)
	assert_str(player.get_catgirl_animation()).is_equal("jump")
	_assert_layer_aligned(body, layer)
	var before_second := player.velocity.y
	await probe.ticked
	assert_float(player.velocity.y).is_equal_approx(-player.jump_speed, 0.01)
	assert_float(player.velocity.y).is_less(before_second)
	assert_str(player.get_catgirl_animation()).is_equal("jump")
	assert_int(body.frame).is_equal(0)
	_assert_layer_aligned(body, layer)
	var saw_air_ring := false
	for _tick in 20:
		await probe.ticked
		if body.frame == 2:
			saw_air_ring = true
			assert_str(player.get_catgirl_animation()).is_equal("jump")
			_assert_layer_aligned(body, layer)
			break
	assert_bool(saw_air_ring).is_true()

	var landed := false
	for _tick in 90:
		await probe.ticked
		if player.is_grounded():
			landed = true
			break
	assert_bool(landed).is_true()
	assert_str(player.get_catgirl_animation()).is_equal("land")
	_assert_layer_aligned(body, layer)
	await _advance(probe, 12)
	assert_str(player.get_catgirl_animation()).is_equal("idle")
	_assert_layer_aligned(body, layer)


func test_hermo_hurt_and_knockback_keep_weapon_layer_aligned() -> void:
	var room := _open_room()
	var player := room.get_player()
	var probe := _probe(room)
	await _advance(probe, 5)
	var root := player.get_node("Visual/CatgirlSpriteRoot") as Node2D
	var body := root.get_node("CatgirlBody") as AnimatedSprite2D
	var layer := root.get_node("CatgirlWeapon") as AnimatedSprite2D
	var spawn := player.global_position
	room.parameters.edit("player.invulnerability_ticks", 1)

	# 地面受击：击退速度大于阈值时进入 knockback，仍与武器层同帧。
	assert_bool(player.take_damage(1, player.global_position + Vector2(40.0, 0.0))).is_true()
	await probe.ticked
	assert_str(player.get_catgirl_animation()).is_equal("knockback")
	assert_int(player.get_hitstun_ticks()).is_greater(0)
	_assert_layer_aligned(body, layer)
	await _advance(probe, 30)

	# 零击退的地面受击走 hurt 动作，同样保持对齐。
	player.reset_for_room(spawn)
	await _advance(probe, 2)
	room.parameters.edit("player.knockback_speed", 0.0)
	assert_bool(player.take_damage(1, player.global_position + Vector2(40.0, 0.0))).is_true()
	await probe.ticked
	assert_str(player.get_catgirl_animation()).is_equal("hurt")
	_assert_layer_aligned(body, layer)
	await _advance(probe, 12)
	assert_str(player.get_catgirl_animation()).is_equal("idle")
	_assert_layer_aligned(body, layer)
