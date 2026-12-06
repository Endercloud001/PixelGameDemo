extends GdUnitTestSuite

## 土狼时间的集成测试：加载真实房间、喂脚本输入、逐物理 tick 推进。
## 「第 N 帧」指走出平台边缘之后第 N 次动作轮询；窗口长度从 Player 参数读取。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const PLAYER_SCENE := "res://scenes/actors/player.tscn"
const PLATFORM_X := 140.0
const PLATFORM_DROP_Y := 80.0
const PLATFORM_STAND_Y := 108.0
const FALL_SETTLE_TICKS := 30
const WALK_OFF_FRAME_BUDGET := 240
const LANDING_FRAME_BUDGET := 120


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


func _repeat(axis: float, ticks: int) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for i in ticks:
		frames.append(ActionState.of_axis(axis))
	return frames


func _drive(frames: Array[ActionState]) -> ScriptedInputSource:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)
	return source


func _place_on_ground(x: float) -> void:
	_player.position = Vector2(x, 150.0)
	_player.velocity = Vector2.ZERO
	await _advance(5)


## 把角色放上悬空平台，向右走直到真实物理判定离地。
## 返回时已经跑完离地那一 tick；下一次动作轮询就是「离地后第 1 帧」。
func _walk_off_platform_edge() -> void:
	_player.position = Vector2(PLATFORM_X, PLATFORM_DROP_Y)
	_player.velocity = Vector2.ZERO
	_drive(_repeat(0.0, 1))
	await _advance(FALL_SETTLE_TICKS)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.position.y).is_between(PLATFORM_STAND_Y - 1.0, PLATFORM_STAND_Y + 1.0)

	_drive(_repeat(1.0, WALK_OFF_FRAME_BUDGET))
	var left_platform := false
	for i in WALK_OFF_FRAME_BUDGET:
		await _advance(1)
		if not _player.is_on_floor():
			left_platform = true
			break
	assert_bool(left_platform).override_failure_message("角色没有走出平台边缘").is_true()


## 在离地后第 frame 帧按下跳跃，返回按下前的 y。
func _press_jump_on_leave_frame(frame: int) -> float:
	assert_int(frame).is_greater_equal(1)
	for i in frame - 1:
		await _advance(1)
	var y_before_press := _player.position.y
	_drive([_frame(true, true)])
	await _advance(1)
	return y_before_press


func _window_ticks() -> int:
	return _player.coyote_window_ticks


func test_jumping_on_the_first_frame_after_walking_off_still_succeeds() -> void:
	assert_int(_window_ticks()).is_equal(CoyoteTimer.DEFAULT_WINDOW_TICKS)
	await _walk_off_platform_edge()

	var y_before_press := await _press_jump_on_leave_frame(1)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)
	assert_float(_player.position.y).is_less(y_before_press)


func test_jumping_on_the_fifth_frame_after_walking_off_still_succeeds() -> void:
	await _walk_off_platform_edge()

	var y_before_press := await _press_jump_on_leave_frame(_window_ticks() - 1)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)
	assert_float(_player.position.y).is_less(y_before_press)


func test_jumping_on_the_last_frame_of_the_window_still_succeeds() -> void:
	await _walk_off_platform_edge()

	var y_before_press := await _press_jump_on_leave_frame(_window_ticks())
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)
	assert_float(_player.position.y).is_less(y_before_press)


func test_jumping_on_the_first_frame_after_the_window_does_not_start_a_jump() -> void:
	await _walk_off_platform_edge()

	var y_before_press := await _press_jump_on_leave_frame(_window_ticks() + 1)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.velocity.y).is_greater(0.0)
	assert_float(_player.velocity.y).is_greater(-_player.jump_speed)
	assert_float(_player.position.y).is_greater(y_before_press)


func test_coyote_grace_expires_while_hit_stop_holds_the_player_at_the_ledge() -> void:
	await _walk_off_platform_edge()
	var battle_room := _room as BattleRoom
	battle_room.parameters.edit("stop.heavy_ticks", _window_ticks())
	battle_room.request_hit_stop(HitStopTable.Level.HEAVY)
	var ledge_position := _player.position
	await _advance(_window_ticks() - 1)
	_drive([_frame(true, true)])
	await _advance(1)
	assert_vector(_player.position).is_equal(ledge_position)
	await _advance(1)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.velocity.y).is_greater(0.0)


func test_a_player_that_starts_in_the_air_gets_no_coyote_grace() -> void:
	var player_scene := load(PLAYER_SCENE) as PackedScene
	var airborne := player_scene.instantiate() as Player
	airborne.position = Vector2(300.0, 40.0)
	var source := ScriptedInputSource.new()
	var frames: Array[ActionState] = [_frame(true, true)]
	source.set_frames(frames)
	airborne.set_input_source(source)
	var airborne_probe := PhysicsProbe.new()
	airborne.add_child(airborne_probe)
	_room.add_child(airborne)

	# 探针挂在空中角色自己的子树里，保证它的物理 tick 已经跑完。
	await airborne_probe.ticked
	assert_bool(airborne.is_on_floor()).is_false()
	assert_float(airborne.velocity.y).is_greater(0.0)
	assert_float(airborne.velocity.y).is_greater(-airborne.jump_speed)

	airborne.queue_free()
	await _advance(1)


func test_a_normal_ground_jump_does_not_become_a_hidden_double_jump() -> void:
	await _place_on_ground(40.0)
	_drive([_frame(true, true)])
	await _advance(1)
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)
	var v_after_takeoff := _player.velocity.y

	# 离地后第 1 帧再按一次：没有重置垂直速度，只继续受重力。
	_drive([_frame(true, true)])
	await _advance(1)
	assert_float(_player.velocity.y).is_greater(v_after_takeoff)
	assert_float(_player.velocity.y).is_greater(-_player.jump_speed + 1.0)


func test_the_grace_can_only_be_borrowed_once_per_air_time() -> void:
	await _walk_off_platform_edge()

	var y_before_press := await _press_jump_on_leave_frame(1)
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)

	# 同一次离地期间再按：窗口已被消费，不能再来一次。
	_drive([_frame(true, true)])
	await _advance(1)
	assert_float(_player.velocity.y).is_greater(-_player.jump_speed + 1.0)
	assert_float(_player.position.y).is_less(y_before_press)
	assert_bool(_player.is_on_floor()).is_false()


func test_landing_restores_the_full_window_for_the_next_edge() -> void:
	# 第一次：走出边缘后在窗口内起跳，消费宽限。
	await _walk_off_platform_edge()
	await _press_jump_on_leave_frame(_window_ticks() - 1)
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)

	# 真实物理落地，重新着地把窗口复位。
	_drive(_repeat(0.0, LANDING_FRAME_BUDGET))
	var landed := false
	for i in LANDING_FRAME_BUDGET:
		await _advance(1)
		if _player.is_on_floor():
			landed = true
			break
	assert_bool(landed).override_failure_message("角色没有落回地面").is_true()

	# 第二次：回到平台并再次走出边缘，第 window 帧仍能起跳。
	await _walk_off_platform_edge()
	var y_before_press := await _press_jump_on_leave_frame(_window_ticks())
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)
	assert_float(_player.position.y).is_less(y_before_press)
