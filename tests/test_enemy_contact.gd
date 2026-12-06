extends GdUnitTestSuite

## #11 敌人、追击与接触伤害的房间集成测试：加载真实房间、脚本输入、逐物理 tick 推进。
## 只断言外部可观察行为：刷怪点与占位尺寸、追击位移与停距、两个矩形的重叠、
## 生命与生命格、击退/硬直、无敌闪烁与 60 tick 边界。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0
const ENEMY_GROUND_Y := 154.0
const PLAYER_BODY_BASE := Rect2(-8.0, -14.0, 16.0, 28.0)
const ENEMY_BODY_BASE := Rect2(-10.0, -10.0, 20.0, 20.0)
const MAX_FIELD_X := 622.0
const MIN_FIELD_X := 18.0


## 战斗协调节点是房间里最后一个处理物理的玩法节点；挂在它下面即可等到完整一 tick。
class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: BattleRoom
var _player: Player
var _enemy: Enemy
var _combat: RoomCombat
var _hud: HealthHud
var _probe: PhysicsProbe


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene() as BattleRoom
	_player = _room.get_node("Player") as Player
	_enemy = _room.get_enemy()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_hud = _room.get_node("HealthHud") as HealthHud
	_probe = PhysicsProbe.new()
	_combat.add_child(_probe)


func after_test() -> void:
	_probe = null
	_hud = null
	_combat = null
	_enemy = null
	_player = null
	_room = null
	_runner = null


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _neutral(axis: float = 0.0) -> ActionState:
	return ActionState.of_axis(axis)


func _repeat(axis: float, ticks: int) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for i in ticks:
		frames.append(_neutral(axis))
	return frames


func _attack(axis: float = 0.0) -> ActionState:
	var state := ActionState.of_axis(axis)
	state.attack_pressed = true
	return state


func _drive(frames: Array[ActionState]) -> void:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)


## 直接摆放双方位置；y 用各自的地面站立高度，之后由真实物理维持。
func _place_bodies(player_x: float, enemy_x: float) -> void:
	_player.position = Vector2(player_x, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_enemy.position = Vector2(enemy_x, ENEMY_GROUND_Y)
	_enemy.velocity = Vector2.ZERO
	_drive([])


func _bounding_box(anchor: Vector2, base: Rect2) -> Rect2:
	return Rect2(anchor + base.position, base.size)


func test_the_room_spawns_one_20_by_20_magenta_enemy_at_its_marker() -> void:
	var marker := _room.get_node("EnemySpawn") as Marker2D
	assert_vector(marker.position).is_equal(Vector2(560.0, 154.0))

	assert_bool(_enemy != null).is_true()
	assert_int(_room.get_node("Enemies").get_child_count()).is_equal(1)
	assert_that(_enemy.position).is_equal(marker.position)

	var body := _enemy.get_node("Visual/Body") as ColorRect
	assert_vector(body.size).is_equal(Vector2(20.0, 20.0))
	assert_that(body.color).is_equal(Enemy.PLACEHOLDER_COLOR)
	var shape_node := _enemy.get_node("CollisionShape2D") as CollisionShape2D
	assert_vector((shape_node.shape as RectangleShape2D).size).is_equal(Vector2(20.0, 20.0))


func test_the_enemy_chases_horizontally_at_thirty_pixels_per_second() -> void:
	_place_bodies(100.0, 400.0)
	var start_x := _enemy.position.x
	var start_y := _enemy.position.y

	await _advance(60)

	assert_float(start_x - _enemy.position.x).is_equal_approx(30.0, 0.5)
	assert_float(_enemy.position.y).is_equal_approx(start_y, 0.5)


func test_the_enemy_stops_at_24_pixels_center_distance_and_never_closes_further() -> void:
	_place_bodies(300.0, 400.0)
	var closest := INF

	for i in 400:
		await _advance(1)
		closest = minf(closest, absf(_enemy.position.x - _player.position.x))

	assert_float(_enemy.position.x).is_equal_approx(324.0, 0.01)
	assert_float(closest).is_equal_approx(24.0, 0.01)

	await _advance(60)
	assert_float(_enemy.position.x).is_equal_approx(324.0, 0.01)


func test_the_enemy_contact_box_is_12_by_12_from_the_16_by_16_base() -> void:
	_place_bodies(300.0, 400.0)
	assert_that(_enemy.get_contact_base_box()).is_equal(Rect2(-8.0, -8.0, 16.0, 16.0))

	var anchor := _enemy.get_visual_anchor()
	var box := _enemy.get_contact_box()
	assert_vector(box.size).is_equal(Vector2(12.0, 12.0))
	assert_vector(box.position).is_equal(anchor + Vector2(-6.0, -6.0))
	assert_float(box.position.x).is_equal(float(roundi(box.position.x)))
	assert_float(box.position.y).is_equal(float(roundi(box.position.y)))


func test_visual_brushing_without_box_overlap_does_not_hurt_the_player() -> void:
	# 中心横距 17 px：20 宽敌人与 16 宽玩家在视觉上已经擦到（<18），
	# 但受击框半宽 7 + 接触框半宽 6 = 13，判定并未重叠。
	_place_bodies(300.0, 317.0)
	_drive(_repeat(0.0, 40))

	var player_visual := _bounding_box(_player.get_visual_anchor(), PLAYER_BODY_BASE)
	var enemy_visual := _bounding_box(_enemy.get_visual_anchor(), ENEMY_BODY_BASE)
	assert_bool(HitboxResolver.overlaps(player_visual, enemy_visual)).is_true()
	assert_bool(HitboxResolver.overlaps(_player.get_hurt_box(), _enemy.get_contact_box())).is_false()

	await _advance(30)
	assert_int(_player.get_health()).is_equal(3)
	assert_int(_hud.get_filled_count()).is_equal(3)


func test_real_contact_box_overlap_deals_one_point_and_updates_the_life_blocks() -> void:
	_place_bodies(300.0, 312.0)
	await _advance(1)

	assert_int(_player.get_health()).is_equal(2)
	assert_int(_hud.get_filled_count()).is_equal(2)
	assert_that(_hud.get_slot_color(0)).is_equal(HealthHud.FILLED_COLOR)
	assert_that(_hud.get_slot_color(1)).is_equal(HealthHud.FILLED_COLOR)
	assert_that(_hud.get_slot_color(2)).is_equal(HealthHud.EMPTY_COLOR)
	assert_int(_combat.get_contact_hit_count()).is_equal(1)
	assert_int(_player.get_invulnerable_ticks()).is_equal(60)
	assert_int(_enemy.get_contact_cooldown_ticks()).is_equal(60)


func test_the_player_can_walk_into_the_stopped_enemy_until_the_boxes_overlap() -> void:
	_place_bodies(380.0, 400.0)
	_drive(_repeat(1.0, 20))

	var hurt_tick := -1
	var enemy_x_at_hurt := 0.0
	for i in 20:
		await _advance(1)
		if hurt_tick < 0 and _player.get_health() < 3:
			hurt_tick = i + 1
			enemy_x_at_hurt = _enemy.position.x

	assert_bool(hurt_tick > 0).is_true()
	assert_int(_player.get_health()).is_equal(2)
	# 敌人先停在 24 px 外，玩家主动走进判定框才受伤。
	assert_float(enemy_x_at_hurt).is_between(399.0, 401.0)


func test_players_and_enemies_pass_through_each_other_while_still_colliding_with_the_room() -> void:
	# 关掉接触结算，单独观察身体碰撞：双方都碰地面墙体，但彼此不阻挡。
	_combat.set_physics_process(false)
	_place_bodies(380.0, 400.0)
	_drive(_repeat(1.0, 40))

	await _advance(40)
	assert_float(_player.position.x).is_greater(_enemy.position.x)
	assert_bool(_player.is_on_floor()).is_true()
	assert_bool(_enemy.is_on_floor()).is_true()


func test_hitstun_holds_the_120_knockback_for_six_ticks_over_held_input_and_slash_cap() -> void:
	_place_bodies(300.0, 400.0)
	var frames: Array[ActionState] = [_attack(1.0)]
	for i in 40:
		frames.append(_neutral(1.0))
	_drive(frames)

	# 挥砍已经进入有效帧，再把敌人挪到玩家右侧 5 px，制造真实重叠。
	await _advance(5)
	assert_bool(_player.is_slashing()).is_true()
	_enemy.position = Vector2(_player.position.x + 5.0, ENEMY_GROUND_Y)

	await _advance(1)
	assert_int(_player.get_health()).is_equal(2)
	assert_bool(_player.is_in_hitstun()).is_true()
	await _advance(_room.get_hit_stop_remaining_ticks())
	# 朝右按住输入、且正在挥砍，但击退优先级更高：方向仍是远离敌人（向左）。
	for i in 6:
		await _advance(1)
		assert_float(_player.velocity.x).is_equal_approx(-Player.DEFAULT_KNOCKBACK_SPEED, 0.01)
		assert_float(absf(_player.velocity.x)).is_greater(Player.DEFAULT_ATTACK_MOVE_SPEED)

	# 第 7 个 tick 恢复正常移动：按住向右，速度开始从 -120 向 +32 靠拢。
	await _advance(1)
	assert_bool(_player.is_in_hitstun()).is_false()
	assert_float(_player.velocity.x).is_greater(-Player.DEFAULT_KNOCKBACK_SPEED)
	assert_float(_player.velocity.x).is_less(0.0)


func test_input_pressed_during_hitstun_is_sampled_and_jumps_when_hitstun_ends() -> void:
	_place_bodies(300.0, 312.0)
	await _advance(1)
	assert_bool(_player.is_in_hitstun()).is_true()
	await _advance(_room.get_hit_stop_remaining_ticks())

	# 硬直第 1 个 tick 按下跳跃：采样与预存照常发生，但硬直期间不执行。
	var jump_frame := ActionState.new()
	jump_frame.jump_pressed = true
	var frames: Array[ActionState] = [jump_frame]
	for i in 10:
		frames.append(_neutral())
	_drive(frames)
	await _advance(1)
	assert_bool(_player.is_in_hitstun()).is_true()
	assert_float(_player.velocity.y).is_greater(-1.0)

	# 第 7 个 tick 硬直结束，预存仍在 8 tick 窗口内，于是立刻起跳。
	await _advance(6)
	assert_bool(_player.is_in_hitstun()).is_false()
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.velocity.y).is_less(0.0)


func test_invulnerability_blinks_then_ends_visible_after_sixty_ticks() -> void:
	_place_bodies(300.0, 312.0)
	await _advance(1)
	assert_int(_player.get_health()).is_equal(2)

	# 把敌人移远，排除后续接触，只看无敌表现。
	_enemy.position = Vector2(600.0, ENEMY_GROUND_Y)

	var visual := _player.get_node("Visual") as Node2D
	var saw_visible := false
	var saw_hidden := false
	for i in 8:
		await _advance(1)
		if visual.visible:
			saw_visible = true
		else:
			saw_hidden = true
	assert_bool(saw_visible).is_true()
	assert_bool(saw_hidden).is_true()

	var waited := 0
	while _player.is_invulnerable() and waited < 100:
		await _advance(1)
		waited += 1
	assert_bool(_player.is_invulnerable()).is_false()
	assert_bool(visual.visible).is_true()


func test_invulnerability_uses_real_ticks_and_contact_cooldown_uses_combat_ticks() -> void:
	_place_bodies(300.0, 312.0)
	await _advance(1)
	assert_int(_player.get_health()).is_equal(2)
	var frozen_ticks := _room.get_hit_stop_remaining_ticks()

	# 每一 tick 都重新贴回敌人，保证接触持续存在。
	for i in 59:
		_player.position = Vector2(_enemy.position.x - 10.0, GROUND_Y)
		_player.velocity = Vector2.ZERO
		await _advance(1)
	assert_int(_player.get_health()).is_equal(2)
	assert_int(_player.get_invulnerable_ticks()).is_equal(1)

	for ticks_left in range(frozen_ticks, 0, -1):
		_player.position = Vector2(_enemy.position.x - 10.0, GROUND_Y)
		_player.velocity = Vector2.ZERO
		await _advance(1)
		assert_int(_player.get_invulnerable_ticks()).is_equal(0)
		assert_int(_enemy.get_contact_cooldown_ticks()).is_equal(ticks_left)
		assert_int(_player.get_health()).is_equal(2)
	_player.position = Vector2(_enemy.position.x - 10.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	await _advance(1)
	assert_int(_player.get_health()).is_equal(1)
	assert_int(_player.get_invulnerable_ticks()).is_equal(60)
	assert_int(_hud.get_filled_count()).is_equal(1)

	# 再过 60 个战斗 tick，下一次有效接触将生命扣到 0，并登记重档顿帧。
	for i in 59 + frozen_ticks:
		_player.position = Vector2(_enemy.position.x - 10.0, GROUND_Y)
		_player.velocity = Vector2.ZERO
		await _advance(1)
	assert_int(_player.get_health()).is_equal(1)

	_player.position = Vector2(_enemy.position.x - 10.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	await _advance(1)
	assert_int(_player.get_health()).is_equal(0)
	assert_int(_hud.get_filled_count()).is_equal(0)
	assert_int(_combat.get_contact_hit_count()).is_equal(3)
	assert_int(_enemy.get_contact_cooldown_ticks()).is_equal(_enemy.contact_cooldown_ticks)

	var heavy_ticks := _room.hit_stop_table.ticks_for(HitStopTable.Level.HEAVY)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(heavy_ticks)
	await _advance(heavy_ticks)
	assert_int(_player.get_health()).is_equal(0)
	assert_bool(_room.is_combat_tick_frozen()).is_true()
	# SceneTree 在同一个物理 tick 中先清空延迟队列，再派发物理计时器。
	var last_frozen_frame := Engine.get_physics_frames()
	await get_tree().create_timer(0.0, true, true).timeout
	assert_int(Engine.get_physics_frames()).is_equal(last_frozen_frame)
	assert_int(_player.get_health()).is_equal(_player.get_max_health())
	assert_int(_hud.get_filled_count()).is_equal(3)
	assert_bool(_room.is_hit_stop_active()).is_false()


func test_the_enemy_never_leaves_the_field_on_either_side() -> void:
	_place_bodies(700.0, 600.0)
	await _advance(120)
	assert_float(_enemy.position.x).is_equal_approx(MAX_FIELD_X, 0.01)
	assert_float(_enemy.position.x).is_less_equal(MAX_FIELD_X)

	_enemy.position = Vector2(60.0, ENEMY_GROUND_Y)
	_player.position = Vector2(-100.0, GROUND_Y)
	await _advance(120)
	assert_float(_enemy.position.x).is_equal_approx(MIN_FIELD_X, 0.01)
	assert_float(_enemy.position.x).is_greater_equal(MIN_FIELD_X)
