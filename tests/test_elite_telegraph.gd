extends GdUnitTestSuite

## 阶段 5 T1a（#93）A+B 组合冲锋预警（T5-5 定案）：
## A 通道 = 地面方向标记（高对比预警带 + 进度填充 + 末端箭头）；
## B 通道 = 角色本体蓄力轮廓 / 纯视觉挤压与方向提示。
##
## 断言三条硬边界：
##   1. 两条通道只在 `windup` 窗口 `[windup_start, charge_start)` 内开启；
##   2. 预警窗口长度、锁向帧与冲锋速度严格等于 `Enemy.ELITE_*` 常量；
##   3. 判定框在预警与冲撞中零漂移（本体缩放不参与判定）。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0
const ENEMY_GROUND_Y := 154.0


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
	_probe.process_physics_priority = 10
	_room.add_child(_probe)


func after_test() -> void:
	_probe = null
	_player = null
	_room = null
	_runner = null


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _drive(frames: Array[ActionState]) -> void:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)


func _arm_wave(kinds: Array, spawn_xs: Array, profiles: Array = [], damage := 15) -> void:
	_room.set_node_mode(true)
	_room.configure_wave(kinds, spawn_xs, profiles)
	_room.parameters.edit("enemy.contact_damage", damage)


## 采集一个冲锋方向的填充几何：首次预警 tick（进度 0）与约 1/3 窗口后的两次样本。
func _sample_fill(direction: int) -> Dictionary:
	var spawn_x := 340.0
	_player.position = Vector2(120.0, GROUND_Y)
	if direction > 0:
		spawn_x = 300.0
		_player.position = Vector2(560.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_drive([])
	_arm_wave([Enemy.KIND_ELITE], [spawn_x])
	var elite := _room.get_enemy()
	for i in 120:
		await _advance(1)
		if elite.get_behavior_state() != Enemy.BEHAVIOR_WINDUP:
			continue
		var telegraph := elite.get_charge_telegraph()
		var start_fill := telegraph.get_fill_rect()
		var start_progress := telegraph.get_progress()
		var band := telegraph.get_band_rect()
		await _advance(10)
		return {
			"direction": telegraph.get_direction(),
			"band": band,
			"fill_start": start_fill,
			"progress_start": start_progress,
			"fill_mid": telegraph.get_fill_rect(),
			"progress_mid": telegraph.get_progress(),
		}
	return {}


func test_fill_anchors_on_the_enemy_side_for_both_charge_directions() -> void:
	var left := await _sample_fill(-1)
	assert_int(int(left.get("direction", 0))).is_equal(-1)
	var left_band: Rect2 = left["band"]
	var left_start: Rect2 = left["fill_start"]
	var left_mid: Rect2 = left["fill_mid"]
	assert_float(float(left["progress_start"])).is_equal_approx(0.0, 0.001)
	assert_float(float(left["progress_mid"])).is_greater(0.0)
	# 向左：锚点在敌人一侧（band.end.x），填充从锚点向左侧终点推进。
	assert_float(left_start.end.x).is_equal_approx(left_band.end.x, 0.01)
	assert_float(left_start.size.x).is_equal_approx(0.0, 0.01)
	assert_float(left_mid.end.x).is_equal_approx(left_band.end.x, 0.01)
	assert_float(left_mid.position.x).is_equal_approx(
		left_band.end.x - left_band.size.x * float(left["progress_mid"]), 0.01
	)
	assert_float(left_mid.position.x).is_less(left_start.position.x)
	assert_float(left_mid.size.x).is_greater(left_start.size.x)

	var right := await _sample_fill(1)
	assert_int(int(right.get("direction", 0))).is_equal(1)
	var right_band: Rect2 = right["band"]
	var right_start: Rect2 = right["fill_start"]
	var right_mid: Rect2 = right["fill_mid"]
	assert_float(float(right["progress_start"])).is_equal_approx(0.0, 0.001)
	assert_float(float(right["progress_mid"])).is_greater(0.0)
	# 向右：锚点在敌人一侧（band.position.x），填充从锚点向右侧终点推进。
	assert_float(right_start.position.x).is_equal_approx(right_band.position.x, 0.01)
	assert_float(right_start.size.x).is_equal_approx(0.0, 0.01)
	assert_float(right_mid.position.x).is_equal_approx(right_band.position.x, 0.01)
	assert_float(right_mid.end.x).is_equal_approx(
		right_band.position.x + right_band.size.x * float(right["progress_mid"]), 0.01
	)
	assert_float(right_mid.end.x).is_greater(right_start.end.x)
	assert_float(right_mid.size.x).is_greater(right_start.size.x)


func test_a_plus_b_opens_for_exactly_the_elite_windup_window() -> void:
	_arm_wave([Enemy.KIND_ELITE], [340.0])
	var elite := _room.get_enemy()
	_player.position = Vector2(120.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_drive([])

	var field_min := float(_room.parameters.read("enemy.field_min_x"))
	var windup_start := -1
	var charge_start := -1
	var windup_ticks := 0
	var charge_dir := 0
	var windup_origin_x := 0.0
	var windup_anchor_x := 0.0
	var progress: Array[float] = []
	var saw_squash := false
	var saw_restored_pose := false
	var first_hit_tick := -1
	var hit_damage := 0

	for tick in 220:
		await _advance(1)
		var state := elite.get_behavior_state()
		var telegraph := elite.get_charge_telegraph()
		if state == Enemy.BEHAVIOR_WINDUP:
			if windup_start < 0:
				windup_start = tick
				windup_origin_x = elite.position.x
				windup_anchor_x = elite.get_visual_anchor().x
			windup_ticks += 1
			# A 通道：窗口内地面带开启，几何从敌人铺到该朝向的场地边界。
			assert_bool(elite.is_charge_telegraph_active()).is_true()
			assert_bool(telegraph.is_active()).is_true()
			var band := telegraph.get_band_rect()
			assert_float(band.position.x).is_equal_approx(field_min, 0.01)
			assert_float(band.end.x).is_equal_approx(windup_anchor_x, 0.01)
			assert_float(band.position.y).is_equal_approx(
				elite.get_visual_anchor().y + ChargeTelegraph.BAND_GROUND_OFFSET, 0.01
			)
			assert_int(telegraph.get_arrow_points().size()).is_equal(3)
			# 进度填充锚在敌人一侧（向左冲锋时锚点 = band.end.x），只向终点推进。
			progress.append(elite.get_charge_telegraph_progress())
			var fill := telegraph.get_fill_rect()
			assert_int(telegraph.get_direction()).is_equal(-1)
			assert_float(fill.size.x).is_equal_approx(band.size.x * progress.back(), 0.01)
			assert_float(fill.end.x).is_equal_approx(band.end.x, 0.01)
			assert_float(fill.position.x).is_equal_approx(
				band.end.x - band.size.x * progress.back(), 0.01
			)
			# B 通道：朝向一侧拉伸、垂直压缩；纯视觉缩放。
			var scale := elite.get_visual_scale()
			assert_float(scale.x).is_less(0.0)
			saw_squash = saw_squash or absf(scale.x) > 1.0 and scale.y < 1.0
		elif state == Enemy.BEHAVIOR_CHARGE:
			if charge_start < 0:
				charge_start = tick
				charge_dir = elite.get_facing()
				assert_bool(elite.is_charge_telegraph_active()).is_false()
				assert_bool(telegraph.is_active()).is_false()
				assert_int(telegraph.get_direction()).is_equal(charge_dir)
				# 预警长度与锁向当帧位移都由既有常量决定。
				assert_int(charge_start - windup_start).is_equal(Enemy.ELITE_WINDUP_TICKS)
				assert_float(windup_origin_x - elite.position.x).is_equal_approx(
					Enemy.ELITE_CHARGE_SPEED / 60.0, 0.01
				)
			# 起冲后本体形变立即复位，只保留朝向翻转。
			var charge_scale := elite.get_visual_scale()
			assert_float(absf(charge_scale.x)).is_equal_approx(1.0, 0.001)
			assert_float(charge_scale.y).is_equal_approx(1.0, 0.001)
			saw_restored_pose = true
			# 判定框零漂移：接触框仍是 16×16 基准框每边收 2 px 的 12×12。
			var anchor := elite.get_visual_anchor()
			assert_that(elite.get_contact_box()).is_equal(HitboxResolver.resolve(
				Enemy.CONTACT_BASE_BOX,
				anchor,
				elite.get_facing(),
				HitboxOffsets.uniform(-Enemy.DEFAULT_CONTACT_INSET_PIXELS)
			))
			assert_vector(elite.get_contact_box().size).is_equal(Vector2(12.0, 12.0))
		else:
			assert_bool(elite.is_charge_telegraph_active()).is_false()
			assert_bool(telegraph.is_active()).is_false()
		if first_hit_tick < 0 and _player.get_health() < _player.get_max_health():
			first_hit_tick = tick
			hit_damage = _player.get_max_health() - _player.get_health()
		if first_hit_tick >= 0 and tick > first_hit_tick + 3:
			break

	# 开场冷却 60 tick 后进入预警；窗口恰好 30 tick（触发预警的 tick 计为第 1 tick）。
	assert_int(windup_start).is_equal(Enemy.ELITE_OPENING_COOLDOWN_TICKS)
	assert_int(windup_ticks).is_equal(Enemy.ELITE_WINDUP_TICKS)
	assert_int(progress.size()).is_equal(Enemy.ELITE_WINDUP_TICKS)
	assert_float(progress[0]).is_equal_approx(0.0, 0.001)
	assert_float(progress.back()).is_equal_approx(
		float(Enemy.ELITE_WINDUP_TICKS - 1) / float(Enemy.ELITE_WINDUP_TICKS), 0.001
	)
	for index in range(1, progress.size()):
		assert_float(progress[index]).is_greater(progress[index - 1])
	assert_bool(saw_squash).is_true()
	assert_bool(saw_restored_pose).is_true()
	assert_int(charge_dir).is_equal(-1)
	# 预警起点到命中：30 tick 预警 + 53 tick 冲锋 = 83 tick（T5-5 原型同源数值）。
	assert_int(first_hit_tick).is_greater(0)
	assert_int(first_hit_tick - windup_start).is_equal(83)
	assert_int(hit_damage).is_equal(15)


func test_profile_can_disable_the_telegraph_without_changing_charge_values() -> void:
	_arm_wave([Enemy.KIND_ELITE], [340.0], [{"charge_telegraph": false}])
	var elite := _room.get_enemy()
	_player.position = Vector2(120.0, GROUND_Y)
	_drive([])

	var saw_windup := false
	var windup_ticks := 0
	var charge_start := -1
	for tick in 140:
		await _advance(1)
		var state := elite.get_behavior_state()
		if state == Enemy.BEHAVIOR_WINDUP:
			saw_windup = true
			windup_ticks += 1
			assert_bool(elite.is_charge_telegraph_active()).is_false()
			assert_bool(elite.get_charge_telegraph().is_active()).is_false()
			assert_vector(elite.get_visual_scale()).is_equal(
				Vector2(float(elite.get_facing()), 1.0)
			)
		elif state == Enemy.BEHAVIOR_CHARGE:
			charge_start = tick
			break
	assert_bool(saw_windup).is_true()
	assert_int(windup_ticks).is_equal(Enemy.ELITE_WINDUP_TICKS)
	assert_int(charge_start).is_equal(Enemy.ELITE_OPENING_COOLDOWN_TICKS + Enemy.ELITE_WINDUP_TICKS)


func test_chimera_boss_keeps_its_existing_telegraph_without_the_ground_band() -> void:
	# A+B 是冲锋精英的表现；嵌合体 Boss 沿用既有预警脉冲，不画地面带。
	_arm_wave([Enemy.KIND_CHIMERA_BOSS], [340.0])
	var boss := _room.get_enemy()
	_player.position = Vector2(60.0, GROUND_Y)
	_drive([])
	var saw_windup := false
	for i in 200:
		await _advance(1)
		if boss.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			saw_windup = true
			assert_bool(boss.is_charge_telegraph_active()).is_false()
			assert_bool(boss.get_charge_telegraph().is_active()).is_false()
	assert_bool(saw_windup).is_true()


func test_pool_reuse_closes_the_window_and_restores_the_body_pose() -> void:
	_arm_wave([Enemy.KIND_ELITE], [340.0])
	var elite := _room.get_enemy()
	_player.position = Vector2(120.0, GROUND_Y)
	_drive([])
	var entered_windup := false
	for i in 70:
		await _advance(1)
		if elite.get_behavior_state() == Enemy.BEHAVIOR_WINDUP:
			entered_windup = true
			break
	assert_bool(entered_windup).is_true()
	assert_bool(elite.is_charge_telegraph_active()).is_true()
	assert_bool(elite.get_charge_telegraph().is_active()).is_true()

	# 同一对象池借出未配置的追击怪：窗口关闭且本体形变复位，不沿用上一场。
	_room.configure_wave([Enemy.KIND_CHASER], [500.0])
	var reused := _room.get_enemy()
	assert_that(reused).is_same(elite)
	assert_bool(reused.is_charge_telegraph_active()).is_false()
	assert_bool(reused.get_charge_telegraph().is_active()).is_false()
	assert_vector(reused.get_visual_scale()).is_equal(Vector2(-1.0, 1.0))
	assert_float(reused.position.y).is_equal_approx(ENEMY_GROUND_Y, 0.01)
