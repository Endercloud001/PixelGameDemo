extends GdUnitTestSuite

## 局内印记与生命读入的集成测试：加载真实房间，用真实物理 tick 驱动移动与挥砍。
## 基值仍由 FeelParameters 提供，印记只改变本局 Player 的缓存有效值。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const EPSILON := 0.0001
const GROUND_X := 32.0
const GROUND_Y := 150.0
const RUN_TICKS := 60


## 子节点在父节点之后处理，所以这个探针恰好在一个完整物理 tick 结束时发信号。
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
	_player.add_child(_probe)
	# 本套件只验证玩家读入点，敌人不得在路上接触玩家或改变读数。
	_isolate_enemy()


func after_test() -> void:
	Input.action_release("move_right")
	Input.action_release("move_left")
	Input.action_release("attack")
	_probe = null
	_player = null
	_room = null
	_runner = null


func _isolate_enemy() -> void:
	var combat := _room.get_node_or_null("RoomCombat")
	if combat != null:
		combat.set_physics_process(false)
	var enemies := _room.get_node_or_null("Enemies")
	if enemies != null:
		for enemy in enemies.get_children():
			enemy.set_physics_process(false)
			enemy.position = Vector2(-1000.0, -1000.0)


func _mark(id: String, effect: String, amount: float) -> Dictionary:
	return {
		"id": id,
		"effect": effect,
		"amount": amount,
	}


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _settle_on_ground(x: float = GROUND_X) -> void:
	_player.reset_for_room(Vector2(x, GROUND_Y))
	await _advance(5)


func _repeat(axis: float, ticks: int) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for i in ticks:
		frames.append(ActionState.of_axis(axis))
	return frames


func _drive(frames: Array[ActionState]) -> void:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)


func _base(effect: String) -> float:
	return float(_player.parameters.read(effect))


## 按住右方向跑固定帧数，返回横向移动的距离。
func _run_right_distance() -> float:
	var start_x := _player.global_position.x
	await _advance(RUN_TICKS)
	return _player.global_position.x - start_x


func test_speed_mark_scales_effective_speed_and_leaves_the_parameter_snapshot_untouched() -> void:
	var before := _player.parameters.snapshot()
	var mark := _mark("move_speed_up", "player.max_speed", 0.16)

	_player.apply_run_marks([mark])

	assert_float(float(_player.get_run_multipliers()["player.max_speed"])).is_equal_approx(1.16, EPSILON)
	var base_speed := float(before["player.max_speed"])
	var effective_speed := float(_player.get_run_effective_values()["player.max_speed"])
	assert_float(effective_speed).is_equal_approx(base_speed * 1.16, EPSILON)
	# 参数属性仍读基值，局内效果没有写进调参表。
	assert_float(_player.max_speed).is_equal_approx(base_speed, EPSILON)
	assert_dict(_player.parameters.snapshot()).is_equal(before)


func test_running_with_the_speed_mark_travels_farther_than_the_unmarked_baseline() -> void:
	await _settle_on_ground()
	await _runner.simulate_action_press("move_right")
	var baseline := await _run_right_distance()
	await _runner.simulate_action_release("move_right")

	await _settle_on_ground()
	_player.apply_run_marks([_mark("move_speed_up", "player.max_speed", 0.16)])
	await _runner.simulate_action_press("move_right")
	var boosted := await _run_right_distance()
	await _runner.simulate_action_release("move_right")

	assert_float(boosted).is_greater(baseline)
	assert_float(boosted - baseline).is_greater(5.0)


func test_attack_move_speed_mark_caps_movement_during_a_slash() -> void:
	var base_attack_speed := _base("player.attack_move_speed")
	_player.apply_run_marks([_mark("sword_gait_up", "player.attack_move_speed", 0.25)])
	var effective_attack_speed := float(
		_player.get_run_effective_values()["player.attack_move_speed"]
	)
	assert_float(effective_attack_speed).is_equal_approx(base_attack_speed * 1.25, EPSILON)
	assert_float(_player.attack_move_speed).is_equal_approx(base_attack_speed, EPSILON)

	await _settle_on_ground()
	var frames := _repeat(1.0, 12)
	frames[0].attack_pressed = true
	_drive(frames)
	await _advance(6)

	assert_bool(_player.is_slashing()).is_true()
	assert_float(_player.velocity.x).is_equal_approx(effective_attack_speed, 0.01)
	assert_float(_player.velocity.x).is_greater(base_attack_speed)


func test_negative_mark_halves_effective_speed_and_stacking_to_zero_stops_movement() -> void:
	var base_speed := _base("player.max_speed")

	_player.apply_run_marks([_mark("move_speed_down", "player.max_speed", -0.5)])
	var halved_speed := float(_player.get_run_effective_values()["player.max_speed"])
	assert_float(halved_speed).is_equal_approx(base_speed * 0.5, EPSILON)

	await _settle_on_ground()
	_drive(_repeat(1.0, 12))
	await _advance(12)
	assert_float(_player.velocity.x).is_equal_approx(base_speed * 0.5, 0.01)

	await _settle_on_ground()
	_player.apply_run_marks([
		_mark("move_speed_down", "player.max_speed", -0.5),
		_mark("move_speed_down_extra", "player.max_speed", -0.5),
	])
	var zero_multiplier := float(_player.get_run_multipliers()["player.max_speed"])
	assert_float(zero_multiplier).is_equal_approx(RunBuild.MIN_MULTIPLIER, EPSILON)
	var zero_speed := float(_player.get_run_effective_values()["player.max_speed"])
	assert_float(zero_speed).is_equal_approx(0.0, EPSILON)

	var start_x := _player.global_position.x
	_drive(_repeat(1.0, 12))
	await _advance(12)
	assert_float(_player.velocity.x).is_equal_approx(0.0, EPSILON)
	assert_float(_player.global_position.x).is_equal_approx(start_x, EPSILON)


func test_clearing_the_marks_restores_every_base_effective_value() -> void:
	var baseline := _player.get_run_effective_values()
	_player.apply_run_marks([
		_mark("move_speed_up", "player.max_speed", 0.16),
		_mark("jump_velocity_up", "player.jump_speed", 0.08),
		_mark("fall_gravity_down", "player.fall_gravity", -0.16),
		_mark("coyote_window_up", "player.coyote_window_ticks", 0.5),
		_mark("sword_gait_up", "player.attack_move_speed", 0.25),
	])
	assert_dict(_player.get_run_multipliers()).is_not_empty()

	_player.apply_run_marks([])

	assert_dict(_player.get_run_multipliers()).is_empty()
	assert_dict(_player.get_run_effective_values()).is_equal(baseline)
	for effect in baseline:
		if not Player.PARAMETER_DEFAULTS.has(effect):
			continue
		if baseline[effect] is Rect2:
			assert_that(_player.parameters.rect(effect)).is_equal(baseline[effect])
		else:
			assert_float(float(_player.parameters.read(effect))).is_equal_approx(
				float(baseline[effect]), EPSILON
			)


func test_coyote_mark_rebuilds_the_timer_with_the_effective_window() -> void:
	var base_window := int(_player.parameters.read("player.coyote_window_ticks"))
	_player.apply_run_marks([_mark("coyote_window_up", "player.coyote_window_ticks", 0.5)])
	var expected := maxi(roundi(float(base_window) * 1.5), 1)

	assert_int(int(_player.get_run_effective_values()["player.coyote_window_ticks"])).is_equal(expected)
	assert_int(_player.coyote_window_ticks).is_equal(base_window)
	# 计时器必须使用重建后的有效窗口，而不是旧窗口。
	assert_int(_player._coyote.window_ticks()).is_equal(expected)
	_player._coyote.notify_grounded()
	_player._coyote.notify_left_ground(0)
	assert_bool(_player._coyote.can_jump(base_window + 1)).is_true()


func test_set_health_clamps_and_emits_once_per_change_and_reaches_the_hud() -> void:
	var received: Array = []
	var record := func(current: int, maximum: int) -> void: received.append([current, maximum])
	_player.health_changed.connect(record)
	var hud := _room.get_node("HealthHud") as HealthHud

	_player.set_health(1)
	assert_int(_player.get_health()).is_equal(1)
	assert_int(received.size()).is_equal(1)
	assert_int(received[0][0]).is_equal(1)
	assert_int(hud.get_filled_count()).is_equal(1)

	_player.set_health(99)
	assert_int(_player.get_health()).is_equal(_player.get_max_health())
	assert_int(received.size()).is_equal(2)
	assert_int(received[1][0]).is_equal(_player.get_max_health())

	# 值不变时允许不发信号，但绝不能把生命改到范围外。
	_player.set_health(-5)
	assert_int(_player.get_health()).is_zero()
	assert_int(received.size()).is_equal(3)
	assert_int(received[2][0]).is_zero()
	_player.health_changed.disconnect(record)


func test_marks_are_scoped_to_the_room_instance_not_to_global_state() -> void:
	var marks := [
		_mark("move_speed_up", "player.max_speed", 0.16),
		_mark("sword_gait_up", "player.attack_move_speed", 0.25),
	]
	_player.apply_run_marks(marks)
	var first_effective := _player.get_run_effective_values()

	var second_room: BattleRoom = auto_free(load(ROOM_SCENE).instantiate())
	add_child(second_room)
	var second_player := second_room.get_player()
	# 新房间不继承上一房间的局内印记，说明倍率不在全局参数表里。
	assert_dict(second_player.get_run_multipliers()).is_empty()
	assert_dict(second_player.parameters.snapshot()).is_equal(_player.parameters.snapshot())

	second_player.apply_run_marks(marks)
	assert_dict(second_player.get_run_multipliers()).is_equal(_player.get_run_multipliers())
	assert_dict(second_player.get_run_effective_values()).is_equal(first_effective)

	second_room.queue_free()
	await get_tree().process_frame
