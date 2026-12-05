extends GdUnitTestSuite

## 偏袒判定框与叠加显示的房间集成测试：加载真实房间、脚本输入、逐物理 tick 推进。
## 只断言外部可观察行为：实际框尺寸/位置、整像素视觉锚点、有效帧、F2 开关与叠加快照。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0
const SETTLE_TICKS := 5
const FRAME_BUDGET := 80


## 挂在叠加节点下：叠加节点在玩家之后处理，探针又在叠加处理之后发信号，
## 因此 await 一次就代表「玩家与叠加都完成了这个物理 tick」。
class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: Node2D
var _player: Player
var _overlay: HitboxOverlay
var _probe: PhysicsProbe


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene()
	_player = _room.get_node("Player") as Player
	_overlay = _room.get_node("HitboxOverlay") as HitboxOverlay
	_probe = PhysicsProbe.new()
	_overlay.add_child(_probe)


func after_test() -> void:
	_probe = null
	_overlay = null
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


func _frames_with_presses(presses: Array[int], axis: float = 0.0) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for index in FRAME_BUDGET:
		var tick_number := index + 1
		frames.append(_attack(axis) if presses.has(tick_number) else _neutral(axis))
	return frames


func _settle_on_ground(x: float = 300.0) -> void:
	_player.position = Vector2(x, GROUND_Y)
	_player.velocity = Vector2.ZERO
	var neutral: Array[ActionState] = []
	_drive(neutral)
	await _advance(SETTLE_TICKS)


func test_the_hurt_box_is_14_by_26_one_pixel_inside_the_16_by_28_body_base() -> void:
	await _settle_on_ground()

	assert_that(_player.get_body_base_box()).is_equal(Rect2(-8.0, -14.0, 16.0, 28.0))
	var hurt := _player.get_hurt_box()
	var anchor := _player.get_visual_anchor()
	assert_vector(hurt.size).is_equal(Vector2(14.0, 26.0))
	assert_vector(hurt.position).is_equal(anchor + Vector2(-7.0, -13.0))
	assert_float(hurt.position.x).is_equal(float(roundi(hurt.position.x)))
	assert_float(hurt.position.y).is_equal(float(roundi(hurt.position.y)))


func test_the_attack_base_box_stays_32_by_24_and_the_actual_box_is_36_by_28_only_on_active_frames() -> void:
	await _settle_on_ground()

	assert_that(_player.get_attack_base_box()).is_equal(Rect2(8.0, -12.0, 32.0, 24.0))
	assert_bool(_player.has_attack_box()).is_false()
	assert_that(_player.get_attack_box()).is_equal(Rect2())

	_drive(_frames_with_presses([1]))

	# 前摇 4 帧没有攻击框。
	await _advance(4)
	assert_bool(_player.has_attack_box()).is_false()
	assert_that(_player.get_attack_box()).is_equal(Rect2())

	# 第 5 个 tick 进入有效帧：32×24 每边扩 2 → 36×28。
	await _advance(1)
	assert_bool(_player.has_attack_box()).is_true()
	var active_anchor := _player.get_visual_anchor()
	assert_vector(_player.get_attack_box().size).is_equal(Vector2(36.0, 28.0))
	assert_vector(_player.get_attack_box().position).is_equal(active_anchor + Vector2(6.0, -14.0))

	# 有效帧结束后攻击框消失。
	await _advance(5)
	assert_bool(_player.has_attack_box()).is_false()
	assert_that(_player.get_attack_box()).is_equal(Rect2())


func test_the_attack_box_mirrors_to_the_left_around_the_same_integer_anchor() -> void:
	await _settle_on_ground()

	_drive(_repeat(-1.0, 6))
	await _advance(6)
	assert_int(_player.facing).is_equal(-1)

	_drive(_frames_with_presses([1], -1.0))
	await _advance(5)
	assert_bool(_player.has_attack_box()).is_true()

	var anchor := _player.get_visual_anchor()
	assert_vector(_player.get_attack_box().size).is_equal(Vector2(36.0, 28.0))
	assert_vector(_player.get_attack_box().position).is_equal(anchor + Vector2(-42.0, -14.0))
	# 同一基准框在两个朝向下宽高一致，锚点不随翻转移动。
	assert_float(_player.get_attack_box().size.x).is_equal(36.0)
	assert_float(_player.get_attack_box().size.y).is_equal(28.0)


func test_placeholder_blocks_and_actual_boxes_share_one_integer_visual_anchor() -> void:
	await _settle_on_ground()

	# 物理位置故意带小数：视觉吸附到整像素，但物理位置与镜头不动。
	_player.position = Vector2(300.4, 150.0)
	await _advance(1)

	var anchor := _player.get_visual_anchor()
	assert_float(anchor.x).is_equal(300.0)
	assert_float(anchor.y).is_equal(150.0)
	assert_float(_player.position.x).is_equal_approx(300.4, 0.001)

	var visual := _player.get_node("Visual") as Node2D
	assert_vector(visual.global_position).is_equal(anchor)

	# 受击框比占位身体框每边内收 1 px，左右上下都对得上。
	var body_rect := Rect2(anchor + Vector2(-8.0, -14.0), Vector2(16.0, 28.0))
	var hurt := _player.get_hurt_box()
	assert_float(hurt.position.x - body_rect.position.x).is_equal(1.0)
	assert_float(hurt.position.y - body_rect.position.y).is_equal(1.0)
	assert_float(body_rect.end.x - hurt.end.x).is_equal(1.0)
	assert_float(body_rect.end.y - hurt.end.y).is_equal(1.0)


func test_the_actual_attack_box_sits_two_pixels_outside_the_visible_slash_block_on_active_frames() -> void:
	await _settle_on_ground()
	_drive(_frames_with_presses([1]))
	await _advance(5)

	assert_bool(_player.has_attack_box()).is_true()
	var anchor := _player.get_visual_anchor()
	var slash := _player.get_node("Visual/Slash") as ColorRect
	assert_bool(slash.visible).is_true()

	# 挥砍占位色块就是 32×24 基准框（本地 8..40、-12..12）。
	var slash_rect := Rect2(anchor + Vector2(8.0, -12.0), Vector2(32.0, 24.0))
	var attack := _player.get_attack_box()
	assert_float(slash_rect.position.x - attack.position.x).is_equal(2.0)
	assert_float(slash_rect.position.y - attack.position.y).is_equal(2.0)
	assert_float(attack.end.x - slash_rect.end.x).is_equal(2.0)
	assert_float(attack.end.y - slash_rect.end.y).is_equal(2.0)


func test_f2_is_an_independent_action_bound_to_f2_and_the_overlay_starts_off_without_per_frame_redraws() -> void:
	var events := InputMap.action_get_events(HitboxOverlay.TOGGLE_ACTION)
	assert_int(events.size()).is_equal(1)
	var key := events[0] as InputEventKey
	assert_int(key.physical_keycode).is_equal(KEY_F2)

	assert_bool(_overlay.is_enabled()).is_false()
	assert_bool(_overlay.is_physics_processing()).is_false()
	assert_that(_overlay.get_drawn_hurt_box()).is_equal(Rect2())

	var press := InputEventAction.new()
	press.action = HitboxOverlay.TOGGLE_ACTION
	press.pressed = true
	_room.get_viewport().push_input(press)

	assert_bool(_overlay.is_enabled()).is_true()
	assert_bool(_overlay.is_physics_processing()).is_true()

	# 松开 F2 本身不应再次切换；下一次按下才关掉叠加显示。
	var release := InputEventAction.new()
	release.action = HitboxOverlay.TOGGLE_ACTION
	release.pressed = false
	_room.get_viewport().push_input(release)
	assert_bool(_overlay.is_enabled()).is_true()

	var second_press := InputEventAction.new()
	second_press.action = HitboxOverlay.TOGGLE_ACTION
	second_press.pressed = true
	_room.get_viewport().push_input(second_press)

	assert_bool(_overlay.is_enabled()).is_false()
	assert_bool(_overlay.is_physics_processing()).is_false()


func test_the_overlay_draws_the_players_actual_boxes_and_only_adds_the_attack_box_on_active_frames() -> void:
	await _settle_on_ground()
	_overlay.set_enabled(true)
	await _advance(1)

	assert_that(_overlay.get_drawn_hurt_box()).is_equal(_player.get_hurt_box())
	assert_that(_overlay.get_drawn_attack_box()).is_equal(Rect2())

	_drive(_frames_with_presses([1]))
	await _advance(5)

	assert_bool(_player.has_attack_box()).is_true()
	assert_that(_overlay.get_drawn_hurt_box()).is_equal(_player.get_hurt_box())
	assert_that(_overlay.get_drawn_attack_box()).is_equal(_player.get_attack_box())
	assert_vector(_overlay.get_drawn_attack_box().size).is_equal(Vector2(36.0, 28.0))
