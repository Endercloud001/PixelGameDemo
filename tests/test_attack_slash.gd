extends GdUnitTestSuite

## 长剑挥砍的集成测试：加载真实房间、用脚本输入源回放帧表、逐物理 tick 推进。
## 只断言外部可观察行为：阶段与阶段帧、朝向、攻击框、已结算目标、水平速度。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0
const SETTLE_TICKS := 5
const FRAME_BUDGET := 80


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


func _repeat(axis: float, ticks: int) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for i in ticks:
		frames.append(_neutral(axis))
	return frames


## 站在地面上并清空输入，保证测试从「待机、速度为零」开始。
func _settle_on_ground(x: float = 300.0) -> void:
	_player.position = Vector2(x, GROUND_Y)
	_player.velocity = Vector2.ZERO
	var neutral: Array[ActionState] = []
	_drive(neutral)
	await _advance(SETTLE_TICKS)


## presses 里的元素是挥砍开始后的第几个物理 tick（1 起）。
func _frames_with_presses(presses: Array[int], axis: float = 0.0) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for index in FRAME_BUDGET:
		var tick_number := index + 1
		frames.append(_attack(axis) if presses.has(tick_number) else _neutral(axis))
	return frames


func test_a_press_runs_exactly_four_anticipation_five_active_and_eight_recovery_frames() -> void:
	await _settle_on_ground()
	_drive(_frames_with_presses([1]))

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)
	assert_bool(_player.has_attack_box()).is_false()

	await _advance(3)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(4)
	assert_bool(_player.has_attack_box()).is_false()

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)
	assert_bool(_player.has_attack_box()).is_true()

	await _advance(4)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	assert_int(_player.get_slash_phase_frame()).is_equal(5)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)
	assert_bool(_player.has_attack_box()).is_false()

	await _advance(7)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(8)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.IDLE)
	assert_int(_player.get_slash_phase_frame()).is_equal(0)


func test_the_first_two_anticipation_frames_can_flip_facing_and_the_third_locks_it() -> void:
	await _settle_on_ground()
	_drive(_repeat(1.0, 8))
	await _advance(8)
	assert_int(_player.facing).is_equal(1)

	var frames: Array[ActionState] = [
		_attack(1.0),   # 挥砍第 1 帧（前摇第 1 帧）
		_neutral(-1.0), # 挥砍第 2 帧（前摇第 2 帧）
		_neutral(1.0),  # 挥砍第 3 帧（前摇第 3 帧，朝向已锁）
	]
	for i in FRAME_BUDGET:
		frames.append(_neutral(1.0))
	_drive(frames)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)
	assert_int(_player.facing).is_equal(1)

	await _advance(1)
	assert_int(_player.get_slash_phase_frame()).is_equal(2)
	assert_int(_player.facing).is_equal(-1)

	await _advance(1)
	assert_int(_player.get_slash_phase_frame()).is_equal(3)
	assert_int(_player.facing).is_equal(-1)

	await _advance(2)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)
	assert_int(_player.facing).is_equal(-1)
	# 基准框保留 32×24；实际框由解算器每边扩 2 px 后镜像。
	assert_that(_player.get_attack_base_box()).is_equal(Rect2(8.0, -12.0, 32.0, 24.0))
	assert_that(_player.get_attack_box()).is_equal(
		Rect2(_player.get_visual_anchor() + Vector2(-42.0, -14.0), Vector2(36.0, 28.0))
	)


func test_horizontal_speed_never_exceeds_32_during_the_slash_including_the_first_frame() -> void:
	await _settle_on_ground()
	_drive(_repeat(1.0, 12))
	await _advance(12)
	assert_float(_player.velocity.x).is_equal_approx(Player.DEFAULT_MAX_SPEED, 0.01)

	var frames: Array[ActionState] = [_attack(1.0)]
	for i in FRAME_BUDGET:
		frames.append(_neutral(1.0))
	_drive(frames)

	await _advance(1)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)
	assert_float(absf(_player.velocity.x)).is_less_equal(Player.DEFAULT_ATTACK_MOVE_SPEED)

	for i in 16:
		await _advance(1)
		assert_float(absf(_player.velocity.x)).is_less_equal(Player.DEFAULT_ATTACK_MOVE_SPEED)


func test_pressing_on_the_first_recovery_frame_starts_the_next_slash_right_after_recovery() -> void:
	await _settle_on_ground()
	_drive(_frames_with_presses([1, 10]))

	await _advance(9)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	assert_int(_player.get_slash_phase_frame()).is_equal(5)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)

	await _advance(7)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(8)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)


func test_pressing_on_the_last_recovery_frame_also_starts_the_next_slash_on_the_next_frame() -> void:
	await _settle_on_ground()
	_drive(_frames_with_presses([1, 17]))

	await _advance(17)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(8)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)


func test_mashing_during_recovery_queues_only_one_extra_slash() -> void:
	await _settle_on_ground()
	_drive(_frames_with_presses([1, 10, 11, 12, 13, 14, 15, 16, 17]))

	await _advance(17)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(8)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)

	# 第二剑完整跑完后不再自动出第三剑。
	await _advance(16)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(8)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.IDLE)

	await _advance(2)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.IDLE)


func test_a_press_from_early_anticipation_expires_instead_of_starting_a_free_second_slash() -> void:
	await _settle_on_ground()
	# 第 2 帧按下，到后摇第 1 帧（第 10 tick）已过 8 tick，超出 6 tick 的攻击预存窗口。
	_drive(_frames_with_presses([1, 2]))

	await _advance(17)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(8)

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.IDLE)

	await _advance(2)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.IDLE)


func test_player_exposes_one_attack_box_and_a_narrow_resolved_target_interface_per_slash() -> void:
	await _settle_on_ground()
	assert_int(_player.get_attack_damage()).is_equal(Player.DEFAULT_ATTACK_DAMAGE)
	assert_bool(_player.has_attack_box()).is_false()

	var target := RefCounted.new()
	_drive(_frames_with_presses([1, 18]))

	await _advance(5)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)
	assert_bool(_player.has_attack_box()).is_true()
	# 基准框保留 32×24；实际框由解算器每边扩 2 px。
	assert_that(_player.get_attack_base_box()).is_equal(Rect2(8.0, -12.0, 32.0, 24.0))
	assert_that(_player.get_attack_box()).is_equal(
		Rect2(_player.get_visual_anchor() + Vector2(6.0, -14.0), Vector2(36.0, 28.0))
	)
	assert_bool(_player.register_attack_target(target)).is_true()
	assert_bool(_player.register_attack_target(target)).is_false()
	assert_bool(_player.is_attack_target_resolved(target)).is_true()

	await _advance(12)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_int(_player.get_slash_phase_frame()).is_equal(8)
	assert_bool(_player.has_attack_box()).is_false()
	# 同一剑不清空已结算目标。
	assert_bool(_player.is_attack_target_resolved(target)).is_true()

	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)
	# 新剑清空上一剑的目标集合。
	assert_bool(_player.is_attack_target_resolved(target)).is_false()
