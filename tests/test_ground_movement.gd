extends GdUnitTestSuite

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"

## 子节点在父节点之后处理，所以这个探针恰好在一个完整物理 tick 结束时发信号。
class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: Node2D
var _player: CharacterBody2D
var _probe: PhysicsProbe


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene()
	_player = _room.get_node("Player") as CharacterBody2D
	_probe = PhysicsProbe.new()
	_player.add_child(_probe)
	# 本套件专测地面移动，长距离走到右墙的路线上不允许敌人参与；
	# 敌人与接触结算的端到端行为由 test_enemy_contact.gd 覆盖。
	_isolate_enemy()


## 把 #11 新增的敌人移出本套件的测距，不影响房间地面与墙体。
func _isolate_enemy() -> void:
	var combat := _room.get_node_or_null("RoomCombat")
	if combat != null:
		combat.set_physics_process(false)
	var enemies := _room.get_node_or_null("Enemies")
	if enemies != null:
		for enemy in enemies.get_children():
			enemy.set_physics_process(false)
			enemy.position = Vector2(-1000.0, -1000.0)


func after_test() -> void:
	_probe = null
	_player = null
	_room = null
	_runner = null


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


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


func test_pressing_right_accelerates_gradually_to_max_speed() -> void:
	await _place_on_ground(40.0)
	var start_x := _player.position.x
	_drive(_repeat(1.0, 20))

	await _advance(1)
	assert_float(_player.velocity.x).is_greater(0.0)
	assert_float(_player.velocity.x).is_less(Player.DEFAULT_MAX_SPEED)

	await _advance(4)
	assert_float(_player.velocity.x).is_less(Player.DEFAULT_MAX_SPEED)

	await _advance(1)
	assert_float(_player.velocity.x).is_equal_approx(Player.DEFAULT_MAX_SPEED, 0.01)
	assert_float(_player.position.x).is_greater(start_x)
	assert_float(_player.position.x - start_x).is_less(Player.DEFAULT_MAX_SPEED)


func test_releasing_direction_stops_more_quickly_than_acceleration() -> void:
	await _place_on_ground(40.0)
	_drive(_repeat(1.0, 20))
	await _advance(12)
	assert_float(_player.velocity.x).is_equal_approx(Player.DEFAULT_MAX_SPEED, 0.01)

	_drive(_repeat(0.0, 10))
	await _advance(3)
	assert_float(_player.velocity.x).is_greater(0.0)

	await _advance(1)
	assert_float(_player.velocity.x).is_equal_approx(0.0, 0.01)


func test_facing_follows_direction_and_reverses_both_ways() -> void:
	await _place_on_ground(40.0)

	_drive(_repeat(1.0, 20))
	await _advance(20)
	assert_int(_player.facing).is_equal(1)
	assert_float(_player.velocity.x).is_greater(0.0)

	_drive(_repeat(-1.0, 20))
	await _advance(20)
	assert_int(_player.facing).is_equal(-1)
	assert_float(_player.velocity.x).is_less(0.0)

	_drive(_repeat(1.0, 20))
	await _advance(20)
	assert_int(_player.facing).is_equal(1)
	assert_float(_player.velocity.x).is_greater(0.0)


func test_wall_blocks_rightward_movement() -> void:
	# 房间扩到 640 宽后，右墙中心在 636；玩家半宽 8、墙半宽 4，停在中心 624。
	# 从 560 出发，前 40 帧只走了约 50 px（加速 4.67 px + 匀速），还够不到墙；
	# 再走 50 帧才会被真实墙阻挡。旧票里「280 出发、90 帧到 304」的假设不再成立。
	await _place_on_ground(560.0)
	_drive(_repeat(1.0, 90))

	await _advance(40)
	assert_bool(_player.is_on_wall()).is_false()
	assert_float(_player.position.x).is_less(624.0)

	await _advance(50)
	assert_bool(_player.is_on_wall()).is_true()
	assert_float(_player.position.x).is_between(623.5, 624.5)


func test_wall_blocks_leftward_movement() -> void:
	await _place_on_ground(40.0)
	_drive(_repeat(-1.0, 90))
	await _advance(90)

	assert_bool(_player.is_on_wall()).is_true()
	assert_float(_player.position.x).is_between(15.5, 16.5)


func test_platform_supports_player_and_walking_off_it_falls() -> void:
	_player.position = Vector2(140.0, 80.0)
	_player.velocity = Vector2.ZERO
	await _advance(40)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.position.y).is_between(107.0, 109.0)

	_drive(_repeat(1.0, 120))
	var left_platform := false
	for i in 120:
		await _advance(1)
		if not _player.is_on_floor():
			left_platform = true
			break
	assert_bool(left_platform).is_true()
	assert_float(_player.position.x).is_greater(176.0)

	var y_at_leave := _player.position.y
	await _advance(5)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.position.y).is_greater(y_at_leave)

	var landed := false
	for i in 60:
		await _advance(1)
		if _player.is_on_floor():
			landed = true
			break
	assert_bool(landed).is_true()
	assert_float(_player.position.y).is_between(149.0, 151.0)


func test_scripted_source_replaces_device_source_without_changing_gameplay() -> void:
	assert_bool(_player.get_input_source() is DeviceInputSource).is_true()

	var source := _drive(_repeat(1.0, 5))
	assert_bool(_player.get_input_source() == source).is_true()

	await _advance(5)
	assert_float(_player.velocity.x).is_greater(0.0)
