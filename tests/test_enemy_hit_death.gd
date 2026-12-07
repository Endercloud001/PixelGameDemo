extends GdUnitTestSuite

## #12 攻击命中、敌人受击与死亡的房间集成测试：加载真实房间、脚本输入、逐物理 tick 推进。
## 只断言外部可观察行为：生命与命中事件、受击框尺寸、闪白/击退/硬直边界、
## 三次独立挥砍致死、死亡期间不再结算、18 tick 灰度淡出到移除。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0
const ENEMY_GROUND_Y := 154.0
const PLAYER_BODY_BASE := Rect2(-8.0, -14.0, 16.0, 28.0)
const ENEMY_BODY_BASE := Rect2(-10.0, -10.0, 20.0, 20.0)
const ANTICIPATION_TICKS := LongswordSlash.DEFAULT_ANTICIPATION_TICKS
const ACTIVE_TICKS := LongswordSlash.DEFAULT_ACTIVE_TICKS
const RECOVERY_TICKS := LongswordSlash.DEFAULT_RECOVERY_TICKS
const SLASH_TICKS := ANTICIPATION_TICKS + ACTIVE_TICKS + RECOVERY_TICKS
const NEUTRAL_FRAMES := 40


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
var _probe: PhysicsProbe
var _events: Array[Dictionary] = []


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene() as BattleRoom
	_player = _room.get_node("Player") as Player
	_enemy = _room.get_enemy()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_probe = PhysicsProbe.new()
	_combat.add_child(_probe)
	_events.clear()
	_combat.enemy_hit.connect(_on_enemy_hit)


func after_test() -> void:
	_probe = null
	_combat = null
	_enemy = null
	_player = null
	_room = null
	_runner = null


func _on_enemy_hit(damage: int, direction: int, lethal: bool) -> void:
	_events.append({"damage": damage, "direction": direction, "lethal": lethal})


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _neutral(axis: float = 0.0) -> ActionState:
	return ActionState.of_axis(axis)


func _attack(axis: float = 0.0) -> ActionState:
	var state := ActionState.of_axis(axis)
	state.attack_pressed = true
	return state


func _drive(frames: Array[ActionState]) -> void:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)


func _place_bodies(player_x: float, enemy_x: float) -> void:
	_player.position = Vector2(player_x, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_enemy.position = Vector2(enemy_x, ENEMY_GROUND_Y)
	_enemy.velocity = Vector2.ZERO
	_drive([])


func _start_slash() -> void:
	var frames: Array[ActionState] = [_attack()]
	for i in NEUTRAL_FRAMES:
		frames.append(_neutral())
	_drive(frames)


## 摆好双方位置、挥出一剑并推进到有效帧第 1 帧（命中就发生在这个 tick）。
func _land_slash(player_x: float, enemy_x: float) -> void:
	_place_bodies(player_x, enemy_x)
	_start_slash()
	await _advance(ANTICIPATION_TICKS + 1)


## 从有效帧第 1 帧等过顿帧，再走完剩余 12 个战斗 tick。
func _finish_slash() -> void:
	await _advance(_room.get_hit_stop_remaining_ticks() + ACTIVE_TICKS - 1 + RECOVERY_TICKS)


## 完整打一剑（含收尾），返回这一剑之后敌人的生命。
func _land_full_slash(player_x: float, enemy_x: float) -> int:
	await _land_slash(player_x, enemy_x)
	var health := _enemy.get_health()
	await _finish_slash()
	return health


func _bounding_box(anchor: Vector2, base: Rect2) -> Rect2:
	return Rect2(anchor + base.position, base.size)


func test_slashes_only_damage_the_enemy_during_the_active_frames() -> void:
	_place_bodies(300.0, 330.0)
	_start_slash()

	await _advance(ANTICIPATION_TICKS)
	assert_bool(_player.has_attack_box()).is_false()
	assert_int(_enemy.get_health()).is_equal(30)
	assert_int(_combat.get_hit_count()).is_equal(0)
	assert_int(_events.size()).is_equal(0)

	# 有效帧第 1 帧才第一次结算。
	await _advance(1)
	assert_bool(_player.has_attack_box()).is_true()
	assert_int(_enemy.get_health()).is_equal(20)
	assert_int(_combat.get_hit_count()).is_equal(1)
	assert_int(_events.size()).is_equal(1)

	# 收尾后把敌人重新摆进攻击范围：挥砍已结束，不会再有幽灵命中。
	await _finish_slash()
	_place_bodies(300.0, 330.0)
	await _advance(5)
	assert_bool(_player.has_attack_box()).is_false()
	assert_int(_enemy.get_health()).is_equal(20)
	assert_int(_combat.get_hit_count()).is_equal(1)
	assert_int(_events.size()).is_equal(1)


func test_the_enemy_hurt_box_is_24_by_24_from_the_20_by_20_body() -> void:
	_place_bodies(300.0, 400.0)
	assert_that(_enemy.get_hurt_base_box()).is_equal(Rect2(-10.0, -10.0, 20.0, 20.0))

	var anchor := _enemy.get_visual_anchor()
	var hurt_box := _enemy.get_hurt_box()
	assert_vector(hurt_box.size).is_equal(Vector2(24.0, 24.0))
	assert_vector(hurt_box.position).is_equal(anchor + Vector2(-12.0, -12.0))
	assert_float(hurt_box.position.x).is_equal(float(roundi(hurt_box.position.x)))


func test_the_forgiving_hurt_box_lands_before_the_visible_slash_touches_the_body() -> void:
	# 中心横距 52 px：挥砍可见范围右缘 40、敌人身体左缘 42，视觉上还差 2 px；
	# 但攻击框每边扩 2 px、受击框每边扩 2 px，两个判定框已经重叠。
	_place_bodies(300.0, 352.0)
	_start_slash()
	# 前摇最后一帧把敌人钉回原位，排除追击位移对几何边界的干扰。
	await _advance(ANTICIPATION_TICKS)
	_enemy.position = Vector2(352.0, ENEMY_GROUND_Y)
	_enemy.velocity = Vector2.ZERO

	await _advance(1)
	assert_bool(_player.has_attack_box()).is_true()

	var player_anchor := _player.get_visual_anchor()
	var enemy_anchor := _enemy.get_visual_anchor()
	var slash_visual := Rect2(player_anchor + Vector2(8.0, -12.0), Vector2(32.0, 24.0))
	var enemy_visual := _bounding_box(enemy_anchor, ENEMY_BODY_BASE)
	var player_visual := _bounding_box(player_anchor, PLAYER_BODY_BASE)
	assert_bool(HitboxResolver.overlaps(slash_visual, enemy_visual)).is_false()
	assert_bool(HitboxResolver.overlaps(player_visual, enemy_visual)).is_false()
	assert_bool(HitboxResolver.overlaps(_player.get_attack_box(), _enemy.get_hurt_box())).is_true()

	assert_int(_enemy.get_health()).is_equal(20)
	assert_int(_events.size()).is_equal(1)


func test_five_continuous_active_frame_overlaps_deal_one_point_and_emit_one_event() -> void:
	_place_bodies(300.0, 330.0)
	_start_slash()
	await _advance(ANTICIPATION_TICKS)

	# 首次命中后仍贴在判定框里，继续跑完顿帧与实际有效帧。
	for i in ACTIVE_TICKS + _room.hit_stop_table.ticks_for(HitStopTable.Level.MEDIUM):
		_enemy.position = Vector2(330.0, ENEMY_GROUND_Y)
		_enemy.velocity = Vector2.ZERO
		await _advance(1)

	assert_int(_enemy.get_health()).is_equal(20)
	assert_int(_combat.get_hit_count()).is_equal(1)
	assert_int(_events.size()).is_equal(1)
	assert_bool(_player.is_attack_target_resolved(_enemy)).is_true()


func test_a_hit_flashes_white_and_knocks_the_enemy_back_at_160_for_five_ticks() -> void:
	_place_bodies(300.0, 330.0)
	_start_slash()
	await _advance(ANTICIPATION_TICKS + 1)

	# 命中当帧：闪白参数立即生效，敌人朝远离玩家（右）的方向被击退。
	assert_int(_enemy.get_health()).is_equal(20)
	assert_bool(_enemy.is_flashing()).is_true()
	assert_float(_enemy.get_visual_flash()).is_equal_approx(1.0, 0.001)
	assert_int(_enemy.get_hitstun_ticks()).is_equal(5)
	assert_int(_enemy.get_knockback_direction()).is_equal(1)
	var x_at_hit := _enemy.position.x
	await _advance(_room.get_hit_stop_remaining_ticks())

	# 硬直恰好 5 个物理 tick：每 tick 速度都是 160，闪白在硬直结束时关掉。
	for i in 5:
		await _advance(1)
		assert_float(_enemy.velocity.x).is_equal_approx(Enemy.DEFAULT_KNOCKBACK_SPEED, 0.01)
		assert_int(_enemy.get_hitstun_ticks()).is_equal(4 - i)
		if i < 4:
			assert_bool(_enemy.is_flashing()).is_true()
			assert_float(_enemy.get_visual_flash()).is_equal_approx(1.0, 0.001)

	# 第 6 个 tick 恢复追击：不再闪白，速度回到 30 px/s 的追击值（向左）。
	assert_bool(_enemy.is_in_hitstun()).is_false()
	assert_bool(_enemy.is_flashing()).is_false()
	assert_float(_enemy.get_visual_flash()).is_equal_approx(0.0, 0.001)
	await _advance(1)
	assert_float(_enemy.velocity.x).is_equal_approx(-Enemy.DEFAULT_MOVE_SPEED, 0.01)
	assert_float(_enemy.position.x).is_between(x_at_hit + 12.0, x_at_hit + 14.0)
	assert_float(_enemy.get_visual_alpha()).is_equal_approx(1.0, 0.001)
	assert_float(_enemy.get_visual_grayscale()).is_equal_approx(0.0, 0.001)


func test_a_non_lethal_hit_still_lets_contact_land_in_the_same_tick() -> void:
	# 先结算攻击、再结算接触：非致死命中当帧仍允许敌人接触伤害。
	# 前摇期间站在接触范围外，直到命中当帧才同时进入攻击框与接触框。
	_place_bodies(300.0, 330.0)
	_start_slash()
	await _advance(ANTICIPATION_TICKS)
	_enemy.position = Vector2(312.0, ENEMY_GROUND_Y)
	_enemy.velocity = Vector2.ZERO
	await _advance(1)

	assert_int(_enemy.get_health()).is_equal(20)
	assert_int(_player.get_health()).is_equal(20)
	assert_int(_combat.get_hit_count()).is_equal(1)
	assert_int(_combat.get_contact_hit_count()).is_equal(1)


func test_three_independent_slashes_take_three_health_and_the_third_is_lethal() -> void:
	var healths: Array[int] = []
	healths.append(await _land_full_slash(300.0, 330.0))
	healths.append(await _land_full_slash(300.0, 330.0))
	healths.append(await _land_full_slash(300.0, 330.0))

	assert_int(healths[0]).is_equal(20)
	assert_int(healths[1]).is_equal(10)
	assert_int(healths[2]).is_equal(0)
	assert_bool(_enemy.is_dying()).is_true()
	assert_bool(_enemy.is_targetable()).is_false()
	assert_int(_events.size()).is_equal(3)
	assert_int(_events[0]["damage"]).is_equal(Player.DEFAULT_ATTACK_DAMAGE)
	assert_int(_events[0]["direction"]).is_equal(1)
	assert_bool(_events[0]["lethal"]).is_false()
	assert_bool(_events[1]["lethal"]).is_false()
	assert_bool(_events[2]["lethal"]).is_true()


func test_a_lethal_hit_removes_contact_for_the_rest_of_the_frame() -> void:
	# 前两剑在不会接触的距离上削到剩 1 点生命。
	await _land_full_slash(300.0, 330.0)
	await _land_full_slash(300.0, 330.0)
	assert_int(_enemy.get_health()).is_equal(10)

	# 第三剑贴着敌人挥出：攻击框与接触框同帧都重叠，但攻击先结算且致死。
	# 前摇期间站在接触范围外，命中当帧才把敌人移进接触框。
	_place_bodies(300.0, 330.0)
	_start_slash()
	await _advance(ANTICIPATION_TICKS)
	_enemy.position = Vector2(312.0, ENEMY_GROUND_Y)
	_enemy.velocity = Vector2.ZERO
	await _advance(1)

	assert_int(_enemy.get_health()).is_equal(0)
	assert_bool(_enemy.is_dying()).is_true()
	assert_int(_player.get_health()).is_equal(30)
	assert_int(_combat.get_contact_hit_count()).is_equal(0)
	assert_int(_combat.get_hit_count()).is_equal(3)


func test_a_dying_enemy_can_still_be_overlapped_without_dealing_damage_or_being_hit_again() -> void:
	# 两剑削到剩 1 点，第三剑击杀；死亡从这一帧开始。
	await _land_full_slash(300.0, 330.0)
	await _land_full_slash(300.0, 330.0)
	await _land_slash(300.0, 330.0)
	assert_bool(_enemy.is_dying()).is_true()
	assert_int(_combat.get_hit_count()).is_equal(3)

	# 第三剑收尾（此时死亡已推进 12 tick），随后再挥一剑：
	# 前摇 4 tick 持续贴身重叠，有效帧落在死亡淡出第 17 tick。
	await _finish_slash()
	_start_slash()
	for i in ANTICIPATION_TICKS:
		_player.position = Vector2(_enemy.position.x - 10.0, GROUND_Y)
		_player.velocity = Vector2.ZERO
		await _advance(1)
		assert_int(_player.get_health()).is_equal(30)
		assert_int(_combat.get_contact_hit_count()).is_equal(0)

	_player.position = Vector2(_enemy.position.x - 10.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	await _advance(1)
	assert_bool(_player.has_attack_box()).is_true()
	assert_bool(_enemy.is_dying()).is_true()
	assert_int(_enemy.get_health()).is_equal(0)
	assert_int(_combat.get_hit_count()).is_equal(3)
	assert_int(_events.size()).is_equal(3)
	assert_int(_player.get_health()).is_equal(30)


func test_the_death_fade_runs_eighteen_ticks_with_grayscale_and_alpha_then_removes_the_enemy() -> void:
	await _land_full_slash(300.0, 330.0)
	await _land_full_slash(300.0, 330.0)
	await _land_slash(300.0, 330.0)
	assert_int(_enemy.get_health()).is_equal(0)
	assert_bool(_enemy.is_dying()).is_true()
	assert_int(_enemy.get_death_fade_elapsed_ticks()).is_equal(0)
	assert_float(_enemy.get_visual_alpha()).is_equal_approx(1.0, 0.001)
	assert_float(_enemy.get_visual_grayscale()).is_equal_approx(0.0, 0.001)
	assert_bool(_enemy.can_contact_attack()).is_false()
	assert_bool(_enemy.is_targetable()).is_false()
	await _advance(_room.get_hit_stop_remaining_ticks())

	# 第 1 tick：开始灰度并变淡。
	await _advance(1)
	assert_int(_enemy.get_death_fade_elapsed_ticks()).is_equal(1)
	assert_float(_enemy.get_visual_alpha()).is_equal_approx(17.0 / 18.0, 0.001)
	assert_float(_enemy.get_visual_grayscale()).is_equal_approx(1.0 / 18.0, 0.001)

	# 第 9 tick：走到一半。
	await _advance(8)
	assert_int(_enemy.get_death_fade_elapsed_ticks()).is_equal(9)
	assert_float(_enemy.get_visual_alpha()).is_equal_approx(0.5, 0.001)
	assert_float(_enemy.get_visual_grayscale()).is_equal_approx(0.5, 0.001)

	# 第 17 tick：还剩最后一次可见渐变，节点仍在。
	await _advance(8)
	assert_int(_enemy.get_death_fade_elapsed_ticks()).is_equal(17)
	assert_float(_enemy.get_visual_alpha()).is_equal_approx(1.0 / 18.0, 0.001)
	assert_float(_enemy.get_visual_grayscale()).is_equal_approx(17.0 / 18.0, 0.001)
	assert_bool(is_instance_valid(_enemy)).is_true()

	# 第 18 tick：完全透明，随后从场景移除。
	await _advance(1)
	assert_int(_enemy.get_death_fade_elapsed_ticks()).is_equal(18)
	assert_float(_enemy.get_visual_alpha()).is_equal_approx(0.0, 0.001)
	assert_float(_enemy.get_visual_grayscale()).is_equal_approx(1.0, 0.001)
	assert_int(_room.get_pool_stats().enemy.active).is_zero()

	await _advance(2)
	assert_bool(_enemy.is_visible_in_tree()).is_false()
	assert_int(_room.get_node("Enemies").get_child_count()).is_equal(0)
