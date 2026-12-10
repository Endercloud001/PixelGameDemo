extends GdUnitTestSuite

## 阶段 5 T1a（#93）敌人配置接缝：实例外观 / 尺寸 / 受击框同步与移动、
## 攻击参数的按实例覆盖，以及对象池借还复位不串用。
##
## 行为骨架仍由既有四种 KIND 决定；这里只断言「接缝」本身与新判定框同步规则，
## 首层原型的默认数值由 `test_floor1_enemies.gd` 继续守。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: BattleRoom
var _player: Player
var _probe: PhysicsProbe


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene() as BattleRoom
	_player = _room.get_player()
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 10
	_room.add_child(_probe)


func after_test() -> void:
	_probe = null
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


## 以节点模式配置一场带实例配置的波次。
func _arm_wave(kinds: Array, spawn_xs: Array, profiles: Array = []) -> void:
	_room.set_node_mode(true)
	_room.configure_wave(kinds, spawn_xs, profiles)


func test_instance_profile_overrides_appearance_and_syncs_the_hit_boxes() -> void:
	var profile := {
		"id": "test_bruiser",
		"body_size": Vector2(40.0, 48.0),
		"body_color": Color(0.2, 0.7, 0.9, 1.0),
		"outline_color": Color(1.0, 0.5, 0.1, 1.0),
		"outline_margin": 3.0,
	}
	_arm_wave([Enemy.KIND_ELITE], [400.0], [profile])
	var elite := _room.get_enemy()
	assert_str(elite.get_kind()).is_equal(Enemy.KIND_ELITE)
	assert_vector(elite.get_body_size()).is_equal(Vector2(40.0, 48.0))

	var body := elite.get_node("Visual/Body") as ColorRect
	assert_vector(body.size).is_equal(Vector2(40.0, 48.0))
	assert_vector(body.position).is_equal(Vector2(-20.0, -24.0))
	assert_that(body.color).is_equal(Color(0.2, 0.7, 0.9, 1.0))
	var outline := elite.get_node("Visual/Outline") as ColorRect
	assert_bool(outline.visible).is_true()
	assert_vector(outline.position).is_equal(Vector2(-23.0, -27.0))
	assert_vector(outline.size).is_equal(Vector2(46.0, 54.0))

	# 受击 / 接触基准框同步到实例外形，不再是固定 20×20。
	assert_that(elite.get_contact_base_box()).is_equal(Rect2(-20.0, -24.0, 40.0, 48.0))
	assert_that(elite.get_hurt_base_box()).is_equal(Rect2(-20.0, -24.0, 40.0, 48.0))

	await _advance(1)
	var anchor := elite.get_visual_anchor()
	# 每边收 2 px 的接触框、每边扩 2 px 的受击框，均以实例外形为基准。
	assert_that(elite.get_contact_box()).is_equal(
		Rect2(anchor + Vector2(-18.0, -22.0), Vector2(36.0, 44.0))
	)
	assert_that(elite.get_hurt_box()).is_equal(
		Rect2(anchor + Vector2(-22.0, -26.0), Vector2(44.0, 52.0))
	)


func test_unconfigured_kinds_keep_their_existing_default_boxes() -> void:
	_arm_wave([Enemy.KIND_ELITE, Enemy.KIND_CHASER], [500.0, 400.0])
	var elite := _room.get_enemies()[0]
	var chaser := _room.get_enemies()[1]
	assert_bool(elite.get_profile().is_empty()).is_true()
	assert_that(elite.get_contact_base_box()).is_equal(Enemy.CONTACT_BASE_BOX)
	assert_that(elite.get_hurt_base_box()).is_equal(Enemy.HURT_BASE_BOX)
	assert_vector(elite.get_body_size()).is_equal(Vector2(26.0, 26.0))
	assert_that(chaser.get_contact_base_box()).is_equal(
		Rect2(-8.0, -8.0, 16.0, 16.0)
	)
	assert_that(chaser.get_hurt_base_box()).is_equal(
		Rect2(-10.0, -10.0, 20.0, 20.0)
	)


func test_instance_parameters_override_shared_values_and_kind_defaults() -> void:
	var profile := {
		"max_health": 66,
		"contact_damage": 7,
		"move_speed": 12.0,
		"stop_distance": 40.0,
	}
	_arm_wave([Enemy.KIND_ELITE], [400.0], [profile])
	var elite := _room.get_enemy()
	assert_int(elite.get_max_health()).is_equal(66)
	assert_int(elite.get_health()).is_equal(66)
	assert_int(elite.get_contact_damage()).is_equal(7)
	assert_float(elite.get_move_speed()).is_equal(12.0)
	assert_float(elite.get_stop_distance()).is_equal(40.0)

	_drive([])
	_player.position = Vector2(32.0, GROUND_Y)
	var start_x := elite.position.x
	# 开场冷却内按实例速度前进：30 tick × 12 px/s = 6 px。
	await _advance(30)
	assert_float(start_x - elite.position.x).is_equal_approx(6.0, 0.6)


func test_instance_contact_damage_applies_to_the_landed_hit() -> void:
	_arm_wave([Enemy.KIND_CHASER], [312.0], [{"contact_damage": 7}])
	_player.position = Vector2(300.0, GROUND_Y)
	_drive([])
	assert_int(_player.get_health()).is_equal(30)
	await _advance(1)
	assert_int(_player.get_health()).is_equal(23)


func test_plant_attack_overrides_apply_to_windup_and_projectile() -> void:
	var profile := {
		"attack": {
			"opening_cooldown_ticks": 0,
			"windup_ticks": 6,
			"projectile_speed": 45.0,
			"projectile_damage": 3,
			"projectile_size": Vector2(6.0, 6.0),
		},
	}
	_arm_wave([Enemy.KIND_PLANT], [500.0], [profile])
	var plant := _room.get_enemy()
	_player.position = Vector2(60.0, GROUND_Y)
	_drive([])

	var windup_ticks := 0
	for i in 30:
		await _advance(1)
		if plant.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			windup_ticks += 1
		elif windup_ticks > 0:
			break
	assert_int(windup_ticks).is_equal(6)
	assert_int(_room.get_active_projectile_count()).is_equal(1)
	var projectile := _room.get_active_projectiles()[0] as EnemyProjectile
	assert_int(projectile.damage).is_equal(3)
	assert_float(absf(projectile.velocity.x)).is_equal_approx(45.0, 0.01)
	assert_vector(projectile.projectile_size).is_equal(Vector2(6.0, 6.0))

	# 下一次射击的冷却仍走 KIND 常量：发一枪后 24 tick 内不得再次蓄力。
	var saw_windup_again := false
	for i in 24:
		await _advance(1)
		if plant.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			saw_windup_again = true
			break
	assert_bool(saw_windup_again).is_false()


func test_elite_attack_overrides_keep_the_lock_timing_contract() -> void:
	var profile := {
		"attack": {
			"opening_cooldown_ticks": 0,
			"windup_ticks": 6,
			"charge_speed": 90.0,
		},
	}
	_arm_wave([Enemy.KIND_ELITE], [400.0], [profile])
	var elite := _room.get_enemy()
	_player.position = Vector2(120.0, GROUND_Y)
	_drive([])

	var windup_ticks := 0
	for i in 30:
		await _advance(1)
		if elite.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			windup_ticks += 1
		elif windup_ticks > 0:
			break
	assert_int(windup_ticks).is_equal(6)
	assert_str(elite.get_behavior_state()).is_equal(Enemy.BEHAVIOR_CHARGE)
	assert_int(elite.get_facing()).is_negative()
	assert_float(elite.velocity.x).is_equal_approx(-90.0, 1.0)


func test_pool_borrow_and_return_never_leaks_instance_config() -> void:
	var profile := {
		"id": "leak_check",
		"body_size": Vector2(44.0, 40.0),
		"body_color": Color(0.9, 0.3, 0.2, 1.0),
		"outline_color": Color(0.2, 0.9, 0.4, 1.0),
		"max_health": 80,
		"contact_damage": 3,
		"move_speed": 5.0,
		"charge_telegraph": false,
		"attack": {"windup_ticks": 12, "charge_speed": 120.0},
	}
	_arm_wave([Enemy.KIND_ELITE], [420.0], [profile])
	var configured := _room.get_enemy()
	assert_vector(configured.get_body_size()).is_equal(Vector2(44.0, 40.0))
	assert_int(configured.get_max_health()).is_equal(80)
	assert_int(configured.get_contact_damage()).is_equal(3)
	assert_float(configured.get_move_speed()).is_equal(5.0)

	# 归还后借出未配置的追击怪：外观、判定框与参数都必须回到 KIND 默认。
	_room.configure_wave([Enemy.KIND_CHASER], [500.0])
	var reused := _room.get_enemy()
	assert_that(reused).is_same(configured)
	assert_bool(reused.get_profile().is_empty()).is_true()
	assert_str(reused.get_kind()).is_equal(Enemy.KIND_CHASER)
	assert_vector(reused.get_body_size()).is_equal(Vector2(20.0, 20.0))
	var body := reused.get_node("Visual/Body") as ColorRect
	assert_vector(body.size).is_equal(Vector2(20.0, 20.0))
	assert_that(body.color).is_equal(Enemy.PLACEHOLDER_COLOR)
	assert_bool((reused.get_node("Visual/Outline") as ColorRect).visible).is_false()
	assert_bool((reused.get_node("Visual/Patch") as ColorRect).visible).is_false()
	assert_int(reused.get_max_health()).is_equal(30)
	assert_int(reused.get_health()).is_equal(30)
	assert_int(reused.get_contact_damage()).is_equal(10)
	assert_float(reused.get_move_speed()).is_equal(30.0)
	assert_float(reused.get_stop_distance()).is_equal(24.0)
	assert_that(reused.get_contact_base_box()).is_equal(Rect2(-8.0, -8.0, 16.0, 16.0))
	assert_that(reused.get_hurt_base_box()).is_equal(Rect2(-10.0, -10.0, 20.0, 20.0))
	assert_bool(reused.is_charge_telegraph_active()).is_false()

	# 再借出带配置的精英：配置重新生效，而不是沿用追击怪的默认值。
	_room.configure_wave([Enemy.KIND_ELITE], [420.0], [profile])
	var rebound := _room.get_enemy()
	assert_vector(rebound.get_body_size()).is_equal(Vector2(44.0, 40.0))
	assert_int(rebound.get_max_health()).is_equal(80)
	assert_int(rebound.get_contact_damage()).is_equal(3)
	assert_float(rebound.get_move_speed()).is_equal(5.0)


func test_outline_margin_works_without_body_size_or_color() -> void:
	# 只传 outline_margin 也必须生效：0.0 收起边框，正值按当前外形重新贴合。
	_arm_wave([Enemy.KIND_ELITE], [420.0], [{"outline_margin": 0.0}])
	var hidden := _room.get_enemy()
	assert_bool((hidden.get_node("Visual/Outline") as ColorRect).visible).is_false()

	_arm_wave([Enemy.KIND_ELITE], [420.0], [{"outline_margin": 6.0}])
	var expanded := _room.get_enemy()
	var outline := expanded.get_node("Visual/Outline") as ColorRect
	assert_bool(outline.visible).is_true()
	assert_vector(outline.position).is_equal(Vector2(-19.0, -19.0))
	assert_vector(outline.size).is_equal(Vector2(38.0, 38.0))


func test_invalid_instance_profile_is_rejected_without_mutating_the_enemy() -> void:
	assert_bool(EnemyProfile.validate({}).is_empty()).is_true()
	assert_bool(EnemyProfile.validate({"unknown_field": 1}).is_empty()).is_false()
	assert_bool(EnemyProfile.validate({"body_size": Vector2(-1.0, 2.0)}).is_empty()).is_false()
	assert_bool(EnemyProfile.validate({"attack": {"windup_ticks": 0}}).is_empty()).is_false()
	assert_bool(EnemyProfile.validate({"attack": {"nope": 1}}).is_empty()).is_false()
	assert_bool(EnemyProfile.validate({"charge_telegraph": "yes"}).is_empty()).is_false()

	_arm_wave([Enemy.KIND_CHASER], [400.0])
	var enemy := _room.get_enemy()
	assert_bool(enemy.apply_profile({
		"body_size": Vector2(30.0, 30.0),
		"unknown_field": 1,
	})).is_false()
	assert_vector(enemy.get_body_size()).is_equal(Vector2(20.0, 20.0))
	assert_bool(enemy.get_profile().is_empty()).is_true()


func test_custom_contact_box_overrides_body_box_and_prevents_air_hit() -> void:
	var profile := {
		"id": "giant_tight_contact",
		"body_size": Vector2(80.0, 80.0),
		"contact_box": Rect2(-10.0, -10.0, 20.0, 20.0),
		"contact_inset_pixels": 0,
		"move_speed": 0.0,
	}
	_arm_wave([Enemy.KIND_CHASER], [400.0], [profile])
	var giant := _room.get_enemy()
	assert_that(giant.get_contact_base_box()).is_equal(Rect2(-10.0, -10.0, 20.0, 20.0))

	# 玩家站在 80x80 外形内但在 20x20 接触框外：不得触发空气接触伤害。
	_player.position = Vector2(372.0, GROUND_Y)
	_drive([])
	var hp_before := _player.get_health()
	await _advance(3)
	assert_int(_player.get_health()).is_equal(hp_before)


func test_multi_hurtbox_rects_support_disjoint_parts_and_projectile_hits() -> void:
	var profile := {
		"id": "boss_two_part_hurtbox",
		"hurtbox_rects": [
			Rect2(-12.0, -12.0, 24.0, 24.0),
			Rect2(-10.0, -56.0, 20.0, 18.0),
		],
		"hurtbox_outset_pixels": 0,
		"move_speed": 0.0,
	}
	_arm_wave([Enemy.KIND_CHASER], [400.0], [profile])
	var boss := _room.get_enemy()
	await _advance(1)
	var boxes: Array[Rect2] = boss.get_hurt_boxes()
	assert_int(boxes.size()).is_equal(2)

	# 向上方头部受击框发射一枚水平弹体：应命中扣血。
	var head_center := boxes[1].get_center()
	var combat := _room.get_node("RoomCombat") as RoomCombat
	var hp_before := boss.get_health()
	combat.request_player_volley([{
		"origin": Vector2(head_center.x - 40.0, head_center.y),
		"velocity": Vector2(480.0, 0.0),
		"damage": 10,
	}])
	await _advance(12)
	assert_int(boss.get_health()).is_less(hp_before)

	# 归还对象池后必须恢复为单受击框且清空攻击框。
	_room.configure_wave([Enemy.KIND_CHASER], [420.0])
	var reused := _room.get_enemy()
	assert_int(reused.get_hurt_boxes().size()).is_equal(1)
	assert_that(reused.get_attack_base_box()).is_equal(Rect2())


func test_attack_box_activates_only_during_charge_and_hits_player() -> void:
	var profile := {
		"id": "boss_attack_box",
		"contact_box": Rect2(-6.0, -6.0, 12.0, 12.0),
		"contact_inset_pixels": 0,
		"attack_box": Rect2(8.0, -14.0, 36.0, 28.0),
		"attack": {
			"opening_cooldown_ticks": 0,
			"windup_ticks": 4,
			"charge_speed": 10.0,
		},
	}
	_arm_wave([Enemy.KIND_ELITE], [400.0], [profile])
	var elite := _room.get_enemy()
	# 玩家位于精英左侧 26 px：在 contact_box 外，但落入朝左镜像后的 attack_box 内。
	_player.position = Vector2(374.0, GROUND_Y)
	_drive([])
	var hp_before := _player.get_health()

	# 蓄力前摇期间 attack_box 必须为空，不得伤人。
	await _advance(2)
	assert_str(elite.get_behavior_state()).is_equal(Enemy.BEHAVIOR_WINDUP)
	assert_that(elite.get_attack_box()).is_equal(Rect2())
	assert_int(_player.get_health()).is_equal(hp_before)

	# 进入冲锋有效帧后 attack_box 激活并命中玩家。
	await _advance(6)
	assert_int(_player.get_health()).is_less(hp_before)


func test_enemy_profile_modular_rig_attaches_and_resets_cleanly() -> void:
	assert_str(EnemyProfile.validate({"modular_rig_meta": ""})).is_not_empty()
	assert_str(EnemyProfile.validate({"modular_rig_meta": 123})).is_not_empty()
	var valid_meta := "res://assets/sprites/enemies/chimera_boss_parts_meta.json"
	assert_str(EnemyProfile.validate({"modular_rig_meta": valid_meta})).is_empty()

	var runner := scene_runner(ROOM_SCENE)
	var room := runner.scene() as BattleRoom
	var enemy := room.get_enemy()
	assert_bool(enemy.apply_profile({
		"id": "chimera_modular_test",
		"modular_rig_meta": valid_meta,
	})).is_true()
	assert_bool(enemy.has_modular_rig()).is_true()
	assert_bool((enemy.get_node("Visual/Body") as CanvasItem).visible).is_false()

	enemy.set_kind(Enemy.KIND_CHASER)
	assert_bool(enemy.has_modular_rig()).is_false()
	assert_bool((enemy.get_node("Visual/Body") as CanvasItem).visible).is_true()
