extends GdUnitTestSuite

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const VIEW_HALF_WIDTH := 160.0
const ROOM_WIDTH := 640.0
const LEFT_EDGE_CENTER := 160.0
const RIGHT_EDGE_CENTER := 480.0
const FIXED_CAMERA_Y := 90.0
const DEADZONE_HALF := 12.0

## 子节点在父节点之后处理；探针优先级最高，确保摄像机本 tick 已经更新。
class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: Node2D
var _player: CharacterBody2D
var _camera: Camera2D
var _probe: PhysicsProbe


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene()
	_player = _room.get_node("Player") as CharacterBody2D
	_camera = _room.get_node("Camera") as Camera2D
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 2
	_camera.add_child(_probe)
	# 本套件专测摄像机，长距离走满全房间时不允许敌人追击/接触改变玩家轨迹。
	_isolate_enemy()


## 把 #11 新增的敌人移出本套件的测距，不改变房间与摄像机的既有前提。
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
	_camera = null
	_player = null
	_room = null
	_runner = null


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _drive(axis: float, ticks: int) -> void:
	var frames: Array[ActionState] = []
	for i in ticks:
		frames.append(ActionState.of_axis(axis))
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)


func _place_player(x: float, y: float = 150.0) -> void:
	_player.position = Vector2(x, y)
	_player.velocity = Vector2.ZERO
	await _advance(2)


func _shape_size(node_path: String) -> Vector2:
	var shape_node := _room.get_node(node_path + "/CollisionShape2D") as CollisionShape2D
	return (shape_node.shape as RectangleShape2D).size


func test_room_is_two_screens_wide_and_keeps_existing_landmarks() -> void:
	assert_vector(_camera.zoom).is_equal(Vector2(2, 2))
	var background := _room.get_node("Background") as ColorRect
	assert_float(background.size.x).is_equal(ROOM_WIDTH)
	assert_float(background.size.y).is_equal(180.0)

	var floor := _room.get_node("Floor") as Node2D
	assert_float(floor.position.x).is_equal(320.0)
	assert_float(floor.position.y).is_equal(172.0)
	assert_float(_shape_size("Floor").x).is_equal(ROOM_WIDTH)

	assert_float((_room.get_node("WallLeft") as Node2D).position.x).is_equal(4.0)
	assert_float((_room.get_node("WallRight") as Node2D).position.x).is_equal(636.0)

	# 出生点和平台到左墙的距离保持不变，平台顶面距地面 42 px。
	var spawn := _room.get_node("SpawnPoint") as Node2D
	assert_float(spawn.position.x).is_equal(32.0)
	assert_float(spawn.position.y).is_equal(150.0)
	var platform := _room.get_node("Platform") as Node2D
	assert_float(platform.position.x).is_equal(140.0)
	assert_float(platform.position.y).is_equal(125.0)


func test_camera_starts_at_left_edge_center() -> void:
	assert_float(_camera.position.x).is_equal(LEFT_EDGE_CENTER)
	assert_float(_camera.position.y).is_equal(FIXED_CAMERA_Y)
	assert_float(_camera.position.x - VIEW_HALF_WIDTH).is_equal(0.0)


func test_player_inside_deadzone_does_not_scroll() -> void:
	await _place_player(LEFT_EDGE_CENTER)
	var cam_x := _camera.position.x

	_player.position.x = cam_x + DEADZONE_HALF
	await _advance(1)
	assert_float(_camera.position.x).is_equal(cam_x)

	_player.position.x = cam_x - DEADZONE_HALF
	await _advance(1)
	assert_float(_camera.position.x).is_equal(cam_x)


func test_camera_follows_after_player_leaves_right_deadzone() -> void:
	await _place_player(LEFT_EDGE_CENTER)
	_drive(1.0, 120)

	var followed := false
	for i in 120:
		var previous_camera_x := _camera.position.x
		await _advance(1)
		if not is_equal_approx(_camera.position.x, previous_camera_x):
			followed = true
			assert_float(_player.position.x - previous_camera_x).is_greater(DEADZONE_HALF)
			assert_float(_player.position.x - _camera.position.x).is_less_equal(DEADZONE_HALF + 0.5)
			break

	assert_bool(followed).is_true()
	assert_float(_camera.position.x).is_greater(LEFT_EDGE_CENTER)


func test_camera_follows_after_player_leaves_left_deadzone() -> void:
	await _place_player(400.0)
	assert_float(_camera.position.x).is_equal(388.0)

	_drive(-1.0, 160)
	var followed := false
	for i in 160:
		var previous_camera_x := _camera.position.x
		await _advance(1)
		if not is_equal_approx(_camera.position.x, previous_camera_x):
			followed = true
			assert_float(previous_camera_x - _player.position.x).is_greater(DEADZONE_HALF)
			assert_float(_camera.position.x - _player.position.x).is_less_equal(DEADZONE_HALF + 0.5)
			break

	assert_bool(followed).is_true()
	assert_float(_camera.position.x).is_less(388.0)


func test_camera_clamps_at_right_room_edge() -> void:
	await _place_player(600.0)
	assert_float(_camera.position.x).is_equal(RIGHT_EDGE_CENTER)

	_drive(1.0, 120)
	await _advance(120)

	assert_float(_camera.position.x).is_equal(RIGHT_EDGE_CENTER)
	assert_float(_camera.position.x + VIEW_HALF_WIDTH).is_equal(ROOM_WIDTH)
	assert_bool(_player.is_on_wall()).is_true()
	assert_float(_player.position.x).is_between(623.5, 624.5)


func test_camera_clamps_at_left_room_edge() -> void:
	await _place_player(300.0)

	_drive(-1.0, 400)
	await _advance(400)

	assert_float(_camera.position.x).is_equal(LEFT_EDGE_CENTER)
	assert_float(_camera.position.x - VIEW_HALF_WIDTH).is_equal(0.0)
	assert_bool(_player.is_on_wall()).is_true()
	assert_float(_player.position.x).is_between(15.5, 16.5)


func test_camera_center_stays_integer_while_following() -> void:
	await _place_player(300.0)
	_drive(1.0, 180)

	var moved := false
	var previous_x := _camera.position.x
	for i in 180:
		await _advance(1)
		var x := _camera.position.x
		assert_float(x).is_equal(float(roundi(x)))
		assert_float(_camera.position.y).is_equal(FIXED_CAMERA_Y)
		if not is_equal_approx(x, previous_x):
			moved = true
		previous_x = x

	assert_bool(moved).is_true()


func test_camera_y_stays_fixed_when_player_changes_height() -> void:
	await _place_player(300.0)
	var cam_x := _camera.position.x

	_player.position.y = 80.0
	await _advance(10)
	assert_float(_camera.position.y).is_equal(FIXED_CAMERA_Y)

	_player.position.y = 150.0
	await _advance(20)
	assert_float(_camera.position.y).is_equal(FIXED_CAMERA_Y)
	assert_float(_camera.position.x).is_equal(cam_x)


func test_walking_full_room_never_exposes_outside() -> void:
	_drive(1.0, 520)

	var reached_right_edge := false
	var min_camera_x := ROOM_WIDTH
	var max_camera_x := 0.0
	for i in 520:
		await _advance(1)
		var cam := _camera.position
		assert_float(cam.y).is_equal(FIXED_CAMERA_Y)
		assert_float(cam.x).is_equal(float(roundi(cam.x)))
		assert_float(cam.x).is_greater_equal(LEFT_EDGE_CENTER)
		assert_float(cam.x).is_less_equal(RIGHT_EDGE_CENTER)
		assert_float(cam.x - VIEW_HALF_WIDTH).is_greater_equal(0.0)
		assert_float(cam.x + VIEW_HALF_WIDTH).is_less_equal(ROOM_WIDTH)
		min_camera_x = minf(min_camera_x, cam.x)
		max_camera_x = maxf(max_camera_x, cam.x)
		if cam.x >= RIGHT_EDGE_CENTER:
			reached_right_edge = true

	assert_bool(reached_right_edge).is_true()
	assert_float(min_camera_x).is_equal(LEFT_EDGE_CENTER)
	assert_float(max_camera_x).is_equal(RIGHT_EDGE_CENTER)
