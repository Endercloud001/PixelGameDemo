extends GdUnitTestSuite

## 跳跃输入预存的集成测试：加载真实房间、用脚本输入源回放帧表、逐物理 tick 推进。
## 「落地前第 N 帧按下」用真实下落测得落地 tick 后再回放，不用碰撞假体。
## 落地 tick 从测量趟得到；按下不改变落地前的物理，因此两趟的落地 tick 一致。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const DROP_X := 300.0
const DROP_START_Y := 40.0
const GROUND_Y := 150.0
const SETTLE_TICKS := 5
const MAX_FALL_TICKS := 120
const FRAME_BUDGET := 240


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


func _frame(pressed: bool, held: bool) -> ActionState:
	var state := ActionState.new()
	state.jump_pressed = pressed
	state.jump_held = held
	return state


func _drive(frames: Array[ActionState]) -> ScriptedInputSource:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)
	return source


func _settle_on_ground() -> void:
	_player.position = Vector2(DROP_X, GROUND_Y)
	_player.velocity = Vector2.ZERO
	var neutral: Array[ActionState] = []
	_drive(neutral)
	await _advance(SETTLE_TICKS)


## 从固定高度自由落体，返回真实着地发生在下落开始后的第几个物理 tick。
func _measure_landing_tick() -> int:
	await _settle_on_ground()
	var neutral: Array[ActionState] = []
	_begin_drop(neutral)
	for i in MAX_FALL_TICKS:
		await _advance(1)
		if _player.is_on_floor():
			return i + 1
	return -1


func _begin_drop(frames: Array[ActionState]) -> void:
	_player.position = Vector2(DROP_X, DROP_START_Y)
	_player.velocity = Vector2.ZERO
	_drive(frames)


## press_frame 为下落开始后的第几个物理 tick（1 起）；按下后一直按住，
## 让落地起跳保持完整初速，避免短按截断干扰断言。
func _frames_with_press(press_frame: int) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for i in FRAME_BUDGET:
		var tick_number := i + 1
		frames.append(_frame(tick_number == press_frame, tick_number >= press_frame))
	return frames


func test_pressing_on_the_fifth_frame_before_landing_jumps_on_landing() -> void:
	var landing_tick := await _measure_landing_tick()
	assert_int(landing_tick).is_greater(10)

	_begin_drop(_frames_with_press(landing_tick - 5))
	await _advance(landing_tick)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)

	var landing_y := _player.position.y
	await _advance(1)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.velocity.y).is_less(0.0)
	assert_float(_player.position.y).is_less(landing_y)


func test_pressing_on_the_eighth_frame_before_landing_still_jumps_on_landing() -> void:
	var landing_tick := await _measure_landing_tick()
	assert_int(landing_tick).is_greater(10)

	_begin_drop(_frames_with_press(landing_tick - 8))
	await _advance(landing_tick)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)


func test_pressing_on_the_ninth_frame_before_landing_is_discarded() -> void:
	var landing_tick := await _measure_landing_tick()
	assert_int(landing_tick).is_greater(10)

	_begin_drop(_frames_with_press(landing_tick - 9))
	await _advance(landing_tick)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.velocity.y).is_greater(-_player.jump_speed)

	# 过期的按下不会在落地后的次帧突然补跳。
	await _advance(1)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.velocity.y).is_greater(-1.0)


func test_pressing_on_the_landing_tick_jumps_on_that_same_tick() -> void:
	var landing_tick := await _measure_landing_tick()
	assert_int(landing_tick).is_greater(10)

	_begin_drop(_frames_with_press(landing_tick))
	await _advance(landing_tick)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)


func test_one_press_only_produces_one_takeoff() -> void:
	var landing_tick := await _measure_landing_tick()
	assert_int(landing_tick).is_greater(10)

	_begin_drop(_frames_with_press(landing_tick - 5))
	await _advance(landing_tick)
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)

	# 同一份帧表之后只剩「按住」，没有新的按下。
	# 等它自然落回地面，落地后不应再自动起跳。
	var relanded := false
	for i in MAX_FALL_TICKS:
		await _advance(1)
		if _player.is_on_floor():
			relanded = true
			break
	assert_bool(relanded).override_failure_message("起跳后没有落回地面").is_true()
	assert_float(_player.velocity.y).is_greater(-1.0)

	await _advance(8)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.velocity.y).is_greater(-1.0)


func test_a_second_press_while_rising_does_not_restart_the_jump() -> void:
	await _settle_on_ground()
	_drive([_frame(true, true), _frame(true, true)])
	await _advance(1)
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed, 0.01)

	# 第二帧的按下进入预存，但跳跃次数已用尽：不重置垂直速度，只继续受重力。
	var v_after_takeoff := _player.velocity.y
	await _advance(1)
	assert_float(_player.velocity.y).is_greater(v_after_takeoff)
	assert_float(_player.velocity.y).is_less(0.0)
	assert_bool(_player.is_on_floor()).is_false()
