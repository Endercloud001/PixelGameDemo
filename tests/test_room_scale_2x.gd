extends GdUnitTestSuite

## ADR-0008 主场景 `zoom = 1` + 世界坐标 2× 迁移验收测试。
## 与传统 room_01.tscn 并行验证：确认几何、相机边界、物理手感滞空时间不变性与多判定框战斗全部成立。

const ROOM_2X_SCENE := "res://scenes/rooms/room_01_scale2x.tscn"
const FLOOR_TOP_Y := 328.0
const GROUND_Y := 314.0


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: BattleRoom
var _player: Player
var _camera: FollowCamera
var _probe: PhysicsProbe


func before_test() -> void:
	_runner = scene_runner(ROOM_2X_SCENE)
	_room = _runner.scene() as BattleRoom
	_player = _room.get_player()
	_camera = _room.get_node("Camera") as FollowCamera
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 10
	_room.add_child(_probe)


func after_test() -> void:
	_probe = null
	_camera = null
	_player = null
	_room = null
	_runner = null


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _drive(frames: Array[ActionState]) -> void:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)


func test_scale2x_room_geometry_and_camera_contract() -> void:
	assert_float(_room.world_scale).is_equal(2.0)
	assert_vector(_camera.zoom).is_equal(Vector2.ONE)
	assert_float(_camera.min_x).is_equal(320.0)
	assert_float(_camera.max_x).is_equal(960.0)
	assert_float(_camera.fixed_y).is_equal(180.0)
	assert_float(_camera.deadzone_width).is_equal(48.0)

	var floor_shape := (_room.get_node("Floor/CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D
	var plat_shape := (_room.get_node("Platform/CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D
	assert_vector(floor_shape.size).is_equal(Vector2(1280.0, 32.0))
	assert_vector(plat_shape.size).is_equal(Vector2(144.0, 12.0))
	assert_float(_room.get_projectile_bounds().size.y).is_equal(FLOOR_TOP_Y)


func test_scale2x_physics_parameters_preserve_jump_rise_time() -> void:
	assert_float(_player.max_speed).is_equal(Player.DEFAULT_MAX_SPEED * 2.0)
	assert_float(_player.jump_speed).is_equal(Player.DEFAULT_JUMP_SPEED * 2.0)
	assert_float(_player.rise_gravity).is_equal(Player.DEFAULT_RISE_GRAVITY * 2.0)
	assert_float(_player.fall_gravity).is_equal(Player.DEFAULT_FALL_GRAVITY * 2.0)

	# 理论滞空上升时间 t = v / g 与 1× 房间严格相等，理论最高点严格 2×。
	var t_1x: float = Player.DEFAULT_JUMP_SPEED / Player.DEFAULT_RISE_GRAVITY
	var t_2x: float = _player.jump_speed / _player.rise_gravity
	assert_float(absf(t_2x - t_1x)).is_less(0.0001)


func test_scale2x_camera_clamps_within_320_to_960_at_zoom_1() -> void:
	_drive([])
	_player.position = Vector2(64.0, GROUND_Y)
	await _advance(2)
	assert_float(_camera.global_position.x).is_equal(320.0)
	assert_float(_camera.global_position.y).is_equal(180.0)

	_player.position = Vector2(1200.0, GROUND_Y)
	await _advance(2)
	assert_float(_camera.global_position.x).is_equal(960.0)
	assert_float(_camera.global_position.y).is_equal(180.0)


func test_scale2x_theme_decor_scales_cleanly_and_enemy_bounds_expanded() -> void:
	_room.configure_scene_theme(RoomTheme.FANTASY_BEAST)
	assert_int(_room.get_theme_decor_count()).is_greater(0)
	var first_decor := _room.get_node("ThemeDecor").get_child(0) as ColorRect
	var base_theme: Dictionary = RoomTheme.snapshot(RoomTheme.FANTASY_BEAST)
	var base_rect: Rect2 = base_theme["decor"][0]["rect"]
	assert_vector(first_decor.position).is_equal(base_rect.position * 2.0)
	assert_vector(first_decor.size).is_equal(base_rect.size * 2.0)

	var enemy := _room.get_enemy()
	assert_float(enemy.field_min_x).is_equal(36.0)
	assert_float(enemy.field_max_x).is_equal(1244.0)


func test_scale2x_catgirl_player_rig_collision_and_weapon_cycle() -> void:
	assert_bool(_player.is_catgirl_sprite_enabled()).is_true()
	assert_vector(_player.body_box.size).is_equal(Vector2(32.0, 56.0))
	assert_float(_player.body_box.end.y).is_equal(14.0)
	assert_vector(_player.attack_box.size).is_equal(Vector2(64.0, 48.0))

	var col_shape := (_player.get_node("CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D
	assert_vector(col_shape.size).is_equal(Vector2(32.0, 56.0))

	assert_str(_player.get_weapon_id()).is_equal("longsword")
	assert_str(_player.cycle_weapon()).is_equal("dual_blades")
	assert_str(_player.cycle_weapon()).is_equal("bow")
	assert_str(_player.cycle_weapon()).is_equal("staff")
	assert_str(_player.cycle_weapon()).is_equal("longsword")

	var f_run := ActionState.new()
	f_run.move_axis = 1.0
	_drive([f_run, f_run, f_run])
	await _advance(3)
	assert_str(_player.get_catgirl_animation()).is_equal("run")

	var f_atk := ActionState.new()
	f_atk.attack_pressed = true
	_drive([f_atk, ActionState.new()])
	await _advance(2)
	assert_str(_player.get_catgirl_animation()).is_equal("attack")


func test_scale2x_hitbox_overlay_and_room_theme_tileset_bridge() -> void:
	var overlay := _room.get_node("HitboxOverlay") as HitboxOverlay
	overlay.set_enabled(true)
	overlay.refresh()
	assert_bool(overlay.get_drawn_hurt_box().has_area()).is_true()
	assert_int(overlay.get_drawn_enemy_hurt_boxes().size()).is_greater(0)
	assert_int(overlay.get_drawn_enemy_contact_boxes().size()).is_greater(0)
	overlay.set_enabled(false)

	var spec := RoomTheme.get_tileset_spec(RoomTheme.FANTASY_BEAST)
	assert_bool(spec.is_empty()).is_false()
	assert_bool(str(spec.get("path", "")).ends_with(".png")).is_true()
	assert_object(RoomTheme.load_tileset_texture(RoomTheme.FANTASY_BEAST)).is_not_null()
	assert_vector(_player.get_ranged_origin()).is_equal(_player.get_visual_anchor() + Vector2(14.0 * float(_player.facing), -14.0))


func test_scale2x_enemy_keeps_rig_parts_during_steady_physics_ticks() -> void:
	var enemy := _room.get_enemy()
	assert_bool(enemy.apply_profile({
		"id": "scale2x_modular_test",
		"modular_rig_meta": "res://assets/sprites/enemies/chimera_boss_parts_meta.json",
	})).is_true()
	var parts := enemy.get_modular_rig().get_node("PartsRoot")
	assert_int(parts.get_child_count()).is_greater(0)
	var first_part_id := parts.get_child(0).get_instance_id()

	await _advance(2)

	assert_int(parts.get_child(0).get_instance_id()).is_equal(first_part_id)


func test_scale2x_family_roles_scale_motion_volley_and_charge_once() -> void:
	_room.set_node_mode(true)
	_drive([])
	for family: String in EnemyWaveCatalog.FAMILIES:
		var chase := EnemyWaveCatalog.profile(family, EnemyWaveCatalog.ROLE_CHASE)
		var ranged := EnemyWaveCatalog.profile(family, EnemyWaveCatalog.ROLE_RANGED)
		var elite := EnemyWaveCatalog.profile(family, EnemyWaveCatalog.ROLE_ELITE)
		_room.configure_wave(
			[Enemy.KIND_CHASER, Enemy.KIND_PLANT, Enemy.KIND_ELITE],
			[410.0, 480.0, 540.0], [chase, ranged, elite]
		)
		var enemies := _room.get_enemies()
		assert_array(enemies.map(func(enemy: Enemy) -> float: return enemy.position.x)) \
			.is_equal([820.0, 960.0, 1080.0])
		await _advance(1)
		assert_float(absf(enemies[0].velocity.x)).is_equal(float(chase.move_speed) * 2.0)
		assert_float(absf(enemies[1].velocity.x)).is_equal(float(ranged.move_speed))
		assert_float(absf(enemies[2].velocity.x)).is_equal(float(elite.move_speed) * 2.0)

		var shots := []
		enemies[1].projectile_requested.connect(
			func(origin: Vector2, motion: Vector2, damage: int, size: Vector2) -> void:
				shots.append([origin, motion, damage, size]),
			CONNECT_ONE_SHOT
		)
		var fired := false
		for ticks in 100:
			if not fired and not shots.is_empty():
				assert_float(absf(shots[0][1].x)).is_equal(float(ranged.attack.projectile_speed) * 2.0)
				assert_vector(shots[0][3]).is_equal(ranged.attack.projectile_size * 2.0)
				assert_int(shots[0][2]).is_equal(ranged.attack.projectile_damage)
				fired = true
			if enemies[2].is_charging():
				assert_float(absf(enemies[2].velocity.x)).is_equal(float(elite.attack.charge_speed) * 2.0)
				break
			await _advance(1)
		assert_bool(fired).is_true()
		assert_bool(enemies[2].is_charging()).is_true()
		_room.clear_pools()
	assert_int(_room.get_active_projectile_count()).is_equal(0)
	assert_that(_room.get_projectile_bounds()).is_equal(Rect2(36, 0, 1208, 328))


func test_scale2x_ranged_move_animation_range_limits_and_enemy_size() -> void:
	var enemy := _room.get_enemy()
	var enemy_shape := (enemy.get_node("CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D
	assert_vector(enemy_shape.size).is_equal(Vector2(40.0, 40.0))
	assert_vector((enemy.get_node("Visual/Body") as ColorRect).size).is_equal(Vector2(40.0, 40.0))

	# 弓与法杖在奔跑和跳跃期间不响应攻击键，且保持对应移动/跳跃动画。
	assert_bool(_player.set_weapon_id("bow")).is_true()
	var f_hold_move := ActionState.new()
	f_hold_move.move_axis = 1.0
	f_hold_move.attack_pressed = true
	f_hold_move.attack_held = true
	var f_cont := ActionState.new()
	f_cont.move_axis = 1.0
	f_cont.attack_held = true
	_drive([f_hold_move, f_cont, f_cont, f_cont])
	await _advance(4)
	assert_str(_player.get_catgirl_animation()).is_equal("run")
	assert_int(_player.weapon_actions.bow_phase).is_equal(WeaponActions.BowPhase.IDLE)

	# 跳跃滞空期间同样不响应攻击键。
	var f_jump := ActionState.new()
	f_jump.jump_pressed = true
	f_jump.jump_held = true
	var f_air_atk := ActionState.new()
	f_air_atk.jump_held = true
	f_air_atk.attack_pressed = true
	f_air_atk.attack_held = true
	_drive([f_jump, f_air_atk, f_air_atk])
	await _advance(3)
	assert_str(_player.get_catgirl_animation()).is_equal("jump")
	assert_int(_player.weapon_actions.bow_phase).is_equal(WeaponActions.BowPhase.IDLE)

	# 射程限制：PlayerProjectile 超出 max_distance 后必须消散。
	var proj := PlayerProjectile.new()
	proj.launch({
		"origin": Vector2(64.0, 300.0),
		"velocity": Vector2(400.0, 0.0),
		"damage": 5,
		"max_distance": 120.0,
		"visual_style": "arrow",
	}, 1, 1.0)
	var alive := true
	for _i in 30:
		alive = proj.advance(1.0 / 60.0, [], func(_a: Vector2, _b: Vector2) -> Dictionary: return {}, func(_e: Enemy, _p: PlayerProjectile, _s: Vector2) -> bool: return false)
		if not alive:
			break
	assert_bool(alive).is_false()
	assert_float(proj.traveled_distance).is_greater_equal(120.0)


func test_scale2x_normal_arrow_uses_charge_from_before_release(held_ticks: int, rearm: bool,
		test_parameters := [[15, false], [34, true]]) -> void:
	_room.set_node_mode(true)
	_room.configure_wave([])
	await _advance(2)
	assert_bool(_player.is_grounded()).is_true()
	assert_bool(_player.set_weapon_id("bow")).is_true()
	var combat := _room.get_node("RoomCombat") as RoomCombat
	var kinds: Array[String] = []
	combat.player_volley_fired.connect(
		func(_id: int, kind: String, _count: int) -> void: kinds.append(kind)
	)
	var frames: Array[ActionState] = []
	for tick in held_ticks:
		var held := ActionState.new()
		held.attack_pressed = tick == 0
		held.attack_held = true
		frames.append(held)
	var release := ActionState.new()
	release.attack_released = true
	release.attack_pressed = rearm
	release.attack_held = rearm
	frames.append(release)
	var next := ActionState.new()
	next.attack_held = rearm
	frames.append(next)
	_drive(frames)
	await _advance(held_ticks)
	var progress := float(held_ticks) / WeaponActions.BOW_CHARGE_TICKS
	assert_float(combat.get_bow_preview().charge).is_equal_approx(progress, 0.0001)
	await _advance(1)
	assert_array(kinds).is_equal(["charge"])
	assert_float(combat.get_bow_preview().charge).is_zero()
	var expected_phase := WeaponActions.BowPhase.CHARGING if rearm else WeaponActions.BowPhase.IDLE
	assert_int(_player.weapon_actions.bow_phase).is_equal(expected_phase)
	var shots := combat.get_player_projectiles()
	assert_array(shots).has_size(1)
	if shots.is_empty():
		return
	var shot := shots[0] as PlayerProjectile
	assert_float(shot.max_distance).is_equal_approx(lerpf(480.0, 720.0, progress), 0.001)
	assert_that(shot.color).is_equal(RoomCombat.BOW_ARROW_TAP.lerp(RoomCombat.BOW_ARROW_CHARGE, progress))
	var gravity := lerpf(48.0, 8.0, progress)
	assert_float(shot.gravity).is_equal_approx(gravity, 0.001)
	assert_float(shot.charge_ratio).is_equal_approx(0.4 + progress * 0.5, 0.001)
	await _advance(1)
	assert_float(shot.velocity.y).is_equal_approx(gravity / Engine.physics_ticks_per_second, 0.001)
	var next_progress := 1.0 / WeaponActions.BOW_CHARGE_TICKS if rearm else 0.0
	assert_float(combat.get_bow_preview().charge).is_equal_approx(next_progress, 0.0001)
	assert_array(kinds).is_equal(["charge"])


func test_scale2x_bow_and_staff_hold_stay_in_attack_pose() -> void:
	await _advance(2)
	assert_bool(_player.is_grounded()).is_true()

	# 1. 站定长按弓蓄力：第 12 tick 仍应停留在拉弓起手帧（第0帧），第 35 tick 稳定切入满弓瞄准帧（第1帧）。
	assert_bool(_player.set_weapon_id("bow")).is_true()
	var frames_bow: Array[ActionState] = []
	var f_press := ActionState.new()
	f_press.attack_pressed = true
	f_press.attack_held = true
	frames_bow.append(f_press)
	for _i in 34:
		var f_hold := ActionState.new()
		f_hold.attack_held = true
		frames_bow.append(f_hold)
	_drive(frames_bow)
	await _advance(12)
	var body_sp := _player.get_node("Visual/CatgirlSpriteRoot/CatgirlBody") as AnimatedSprite2D
	assert_str(_player.get_catgirl_animation()).is_equal("attack")
	assert_int(body_sp.frame).is_equal(0)
	await _advance(23)
	assert_str(_player.get_catgirl_animation()).is_equal("attack")
	assert_int(body_sp.frame).is_equal(1)

	# 2. 站定长按法杖 35 tick，应始终保持在 attack 施法帧（第1/2帧），不退回待机。
	assert_bool(_player.set_weapon_id("staff")).is_true()
	var frames_staff: Array[ActionState] = []
	var f_sp := ActionState.new()
	f_sp.attack_pressed = true
	f_sp.attack_held = true
	frames_staff.append(f_sp)
	for _i in 34:
		var f_sh := ActionState.new()
		f_sh.attack_held = true
		frames_staff.append(f_sh)
	_drive(frames_staff)
	await _advance(35)
	assert_str(_player.get_catgirl_animation()).is_equal("attack")
	assert_bool(body_sp.frame in [1, 2]).is_true()

	# 3. 法杖短按松手后应解除帧锁定并正常播放施法收招，最终回到 idle（不得卡在暂停的第0帧）。
	assert_bool(_player.set_weapon_id("staff")).is_true()
	var f_tap_p := ActionState.new()
	f_tap_p.attack_pressed = true
	f_tap_p.attack_held = true
	var f_tap_r := ActionState.new()
	f_tap_r.attack_released = true
	_drive([f_tap_p, f_tap_r])
	await _advance(3)
	assert_str(_player.get_catgirl_animation()).is_equal("attack")
	assert_bool(body_sp.is_playing()).is_true()
	assert_int(body_sp.frame).is_greater_equal(1)
	await _advance(20)
	assert_str(_player.get_catgirl_animation()).is_equal("idle")

	# 4. 起跳时按住法杖不松：滞空期不触发施法，落地后继续按住应自动续接并进入持续施法。
	assert_bool(_player.set_weapon_id("staff")).is_true()
	var frames_jump_hold: Array[ActionState] = []
	var f_jp := ActionState.new()
	f_jp.jump_pressed = true
	f_jp.jump_held = true
	f_jp.attack_pressed = true
	f_jp.attack_held = true
	frames_jump_hold.append(f_jp)
	for _i in 69:
		var f_jh := ActionState.new()
		f_jh.attack_held = true
		frames_jump_hold.append(f_jh)
	_drive(frames_jump_hold)
	await _advance(4)
	assert_bool(_player.is_grounded()).is_false()
	assert_bool(_player.weapon_actions.is_staff_started()).is_false()
	await _advance(66)
	assert_bool(_player.is_grounded()).is_true()
	assert_bool(_player.weapon_actions.is_staff_started()).is_true()
	assert_int(_player.weapon_actions.staff_hold_elapsed()).is_greater_equal(_player.weapon_actions.staff_hold_ticks)
	assert_str(_player.get_catgirl_animation()).is_equal("attack")
	assert_bool(body_sp.frame in [1, 2]).is_true()
