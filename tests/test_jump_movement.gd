extends GdUnitTestSuite

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const TICKS_PER_SECOND := 60.0

## 子节点在父节点之后处理，所以这个探针恰好在一个完整物理 tick 结束时发信号。
class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: Node2D
var _player: Player
var _probe: PhysicsProbe


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene()
	_player = _room.get_node("Player") as Player
	_probe = PhysicsProbe.new()
	_player.add_child(_probe)


func after_test() -> void:
	_probe = null
	_player = null
	_room = null
	_runner = null


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _frame(pressed: bool, held: bool, axis: float = 0.0) -> ActionState:
	var state := ActionState.of_axis(axis)
	state.jump_pressed = pressed
	state.jump_held = held
	return state


func _drive(frames: Array[ActionState]) -> ScriptedInputSource:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)
	return source


func _place_on_ground(x: float) -> void:
	_player.position = Vector2(x, 150.0)
	_player.velocity = Vector2.ZERO
	await _advance(5)


## 把角色放在地面，按 hold_ticks 帧跳跃键后松开，返回整段跳跃里穿过的最高点。
func _run_jump(hold_ticks: int, total_ticks: int) -> Dictionary:
	await _place_on_ground(40.0)
	var start_y := _player.position.y
	var frames: Array[ActionState] = []
	for i in total_ticks:
		frames.append(_frame(i == 0, i < hold_ticks))
	_drive(frames)

	var apex_y := start_y
	for i in total_ticks:
		await _advance(1)
		apex_y = minf(apex_y, _player.position.y)
	return {"start_y": start_y, "apex_y": apex_y, "rise": start_y - apex_y}


## 在 release_tick 这一帧松开跳跃键，返回松键前后的垂直速度。
func _release_probe(release_tick: int) -> Dictionary:
	await _place_on_ground(40.0)
	var frames: Array[ActionState] = []
	for i in release_tick + 1:
		frames.append(_frame(i == 0, i < release_tick))
	_drive(frames)

	var v_before := _player.velocity.y
	for i in release_tick + 1:
		if i == release_tick:
			v_before = _player.velocity.y
		await _advance(1)
	return {"v_before": v_before, "v_after": _player.velocity.y}


func test_jump_config_defaults_match_the_parameter_table() -> void:
	assert_float(Player.DEFAULT_JUMP_SPEED).is_equal(300.0)
	assert_float(Player.DEFAULT_RISE_GRAVITY).is_equal(900.0)
	assert_float(Player.DEFAULT_FALL_GRAVITY).is_equal(1350.0)
	assert_float(Player.DEFAULT_MAX_FALL_SPEED).is_equal(400.0)
	assert_float(Player.DEFAULT_JUMP_CUT_FACTOR).is_equal(0.45)
	assert_int(Player.DEFAULT_JUMP_CUT_WINDOW_TICKS).is_equal(10)
	assert_int(Player.DEFAULT_MAX_JUMPS).is_equal(1)
	assert_float(Player.DEFAULT_AIR_ACCELERATION).is_equal(600.0)
	assert_float(Player.DEFAULT_AIR_DECELERATION).is_equal(400.0)

	# #4 的地面手感不被本票改变。
	assert_float(Player.DEFAULT_MAX_SPEED).is_equal(80.0)
	assert_float(Player.DEFAULT_ACCELERATION).is_equal(800.0)
	assert_float(Player.DEFAULT_DECELERATION).is_equal(1200.0)

	assert_float(_player.jump_speed).is_equal(300.0)
	assert_float(_player.rise_gravity).is_equal(900.0)
	assert_float(_player.fall_gravity).is_equal(1350.0)
	assert_float(_player.max_fall_speed).is_equal(400.0)


func test_jump_tick_starts_at_the_configured_upward_speed() -> void:
	await _place_on_ground(40.0)
	var start_y := _player.position.y
	_drive([_frame(true, true)])

	await _advance(1)
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)
	assert_float(_player.position.y).is_less(start_y)


func test_each_jump_from_ground_uses_the_same_initial_speed() -> void:
	await _place_on_ground(40.0)
	_drive([_frame(true, true)])
	await _advance(1)
	var first_jump_speed := _player.velocity.y

	var neutral: Array[ActionState] = []
	_drive(neutral)
	await _advance(70)
	assert_bool(_player.is_on_floor()).is_true()

	_drive([_frame(true, true)])
	await _advance(1)
	var second_jump_speed := _player.velocity.y
	assert_float(second_jump_speed).is_equal_approx(first_jump_speed, 0.01)
	assert_float(second_jump_speed).is_equal_approx(-_player.jump_speed, 0.01)


func test_held_jump_rises_about_the_expected_height() -> void:
	var run := await _run_jump(60, 70)
	var expected_rise := _player.jump_speed * _player.jump_speed / (2.0 * _player.rise_gravity)
	assert_float(run["rise"]).is_between(expected_rise - 5.0, expected_rise + 5.0)


func test_tapping_jump_reaches_a_much_lower_apex_than_holding() -> void:
	var held := await _run_jump(60, 70)
	var tapped := await _run_jump(1, 70)
	assert_float(tapped["rise"]).is_less(held["rise"] - 20.0)


func test_fixed_height_tap_reaches_the_existing_full_jump_apex() -> void:
	var full_jump := await _run_jump(60, 70)
	_player.fixed_jump_height = true
	for hold_ticks in [0, 1, 60]:
		# 0 表示两次物理采样之间已经松开，只收到按下沿。
		var fixed_jump := await _run_jump(hold_ticks, 70)
		assert_float(fixed_jump["rise"]).is_equal_approx(full_jump["rise"], 0.5)


func test_fixed_height_tap_can_land_on_lowered_platform() -> void:
	await _place_on_ground(82.0)
	var floor_y := _player.position.y
	_player.fixed_jump_height = true
	var frames: Array[ActionState] = []
	for i in 34:
		frames.append(_frame(i == 0, false, 1.0))
	_drive(frames)
	await _advance(34)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.position.y).is_equal_approx(floor_y - 42.0, 0.5)


func test_release_on_tick_10_cuts_rise_but_tick_11_does_not() -> void:
	# 起跳 tick 记为 0，窗口 0–10 含第 10 帧。
	var in_window := await _release_probe(10)
	var outside_window := await _release_probe(11)

	assert_float(absf(in_window["v_after"])).is_less(absf(in_window["v_before"]) * 0.6)
	assert_float(absf(outside_window["v_after"])).is_greater(
		absf(outside_window["v_before"]) * 0.8
	)


func test_release_after_the_window_does_not_change_the_apex() -> void:
	var held := await _run_jump(60, 70)
	var released_late := await _run_jump(15, 70)
	assert_float(absf(released_late["rise"] - held["rise"])).is_less(0.5)


func test_pressing_jump_again_in_air_does_not_restart_the_jump() -> void:
	await _place_on_ground(40.0)
	_drive([_frame(true, true)])
	await _advance(1)
	await _advance(4)

	var v_before := _player.velocity.y
	_drive([_frame(true, true)])
	await _advance(1)
	var v_after := _player.velocity.y

	assert_float(v_after).is_greater(v_before)
	assert_float(v_after).is_greater(-_player.jump_speed)


func test_air_control_uses_the_weaker_configured_acceleration_and_deceleration() -> void:
	await _place_on_ground(40.0)
	var frames: Array[ActionState] = [_frame(true, true)]
	for i in 5:
		frames.append(_frame(false, true, 1.0))
	_drive(frames)

	await _advance(1)
	assert_float(_player.velocity.x).is_equal_approx(0.0, 0.01)
	await _advance(5)

	var expected_speed := _player.air_acceleration * 5.0 / TICKS_PER_SECOND
	assert_float(_player.velocity.x).is_equal_approx(expected_speed, 1.0)
	assert_float(_player.air_acceleration).is_less(_player.acceleration)
	assert_float(_player.air_deceleration).is_less(_player.deceleration)

	var brake_frames: Array[ActionState] = []
	for i in 5:
		brake_frames.append(_frame(false, true, 0.0))
	_drive(brake_frames)
	await _advance(5)

	var expected_after_brake := expected_speed - _player.air_deceleration * 5.0 / TICKS_PER_SECOND
	assert_float(_player.velocity.x).is_equal_approx(expected_after_brake, 1.0)


func test_fall_speed_is_capped_at_the_configured_terminal_velocity() -> void:
	_player.position = Vector2(40.0, 20.0)
	_player.velocity = Vector2.ZERO
	var neutral: Array[ActionState] = []
	_drive(neutral)

	await _advance(22)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.velocity.y).is_equal_approx(_player.max_fall_speed, 0.1)
	assert_float(_player.max_fall_speed).is_equal(400.0)


func test_releasing_again_in_the_window_does_not_cut_the_jump_twice() -> void:
	await _place_on_ground(40.0)
	var frames: Array[ActionState] = [
		_frame(true, true),
		_frame(false, true),
		_frame(false, true),
		_frame(false, false),
		_frame(true, true),
		_frame(false, false),
	]
	_drive(frames)

	await _advance(3)
	var v_before_first_release := _player.velocity.y
	await _advance(1)
	var v_after_first_release := _player.velocity.y
	assert_float(absf(v_after_first_release)).is_less(absf(v_before_first_release) * 0.6)

	await _advance(1)
	var v_before_second_release := _player.velocity.y
	await _advance(1)
	var v_after_second_release := _player.velocity.y
	assert_float(absf(v_after_second_release)).is_greater(
		absf(v_before_second_release) * 0.7
	)
