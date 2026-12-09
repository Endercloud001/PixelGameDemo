extends SceneTree

## T5-5 二层冲锋预警 A/B/X 对照的无头确定性验证（抛弃式原型，`merged_into_mainline=false`）。
##
## 用法：
##   godot --headless --path . --script res://prototypes/t5_5_telegraph/verify_t5_5_telegraph.gd
## 退出码：0 = 全部断言通过；1 = 有断言失败。
##
## 覆盖五组断言：
##   T1 基线数值一致：原型引用的数值等于 `scripts/actors/enemy.gd` 在基线
##      `90c2d5e8b4f566fe4410e8ad8bc29ffc56738e62` 上的精英冲锋常量与判定框尺寸。
##   T2 真实精英探针：用真实 `enemy.tscn` + `enemy.gd` 跑同一布置，逐 tick 对齐
##      windup_start / charge_start / charge_dir，证明原型没有偷改时序。
##   T3 A/B/X 时序与轨迹：三组的 windup_start_tick、charge_start_tick、charge_dir、
##      first_hit_tick、伤害点与 240 tick 逐 tick 位置完全一致。
##   T4 预警视觉切换：A/B/X 的预警节点只在 [windup_start_tick, charge_start_tick) 可见，
##      A 的进度从 0 长到 ~1、B 的本体形变只在 B 生效、X 只有低对比闪动。
##   T5 触屏遮盖：模拟层几何等于 `touch_control_layout.tres`，并实测它对预警带、
##      冲锋精英本体与远程怪本体的遮盖面积。

const ShowcaseScene := preload("res://prototypes/t5_5_telegraph/t5_5_telegraph_showcase.tscn")
const Encounter := preload("res://prototypes/t5_5_telegraph/t5_5_encounter.gd")
const LAYOUT_PATH := "res://scenes/ui/touch_control_layout.tres"

const TICKS := 240
const VARIANTS: Array[String] = ["A", "B", "X"]

const ELITE_BODY_RECT := Rect2(-13.0, -13.0, 26.0, 26.0)
const PLANT_BODY_RECT := Rect2(-9.0, -12.0, 18.0, 24.0)

var _lines: Array[String] = []
var _summary: Array[String] = []
var _failures: Array[String] = []
var _pass := 0
var _checks := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	print("== T5-5 冲锋预警 A/B/X 无头验证（Godot %s）==" % Engine.get_version_info()["string"])

	_check_baseline_values()
	_check_baseline_boxes()
	_check_seed_is_cosmetic()
	_check_loop_events()

	var runs: Array[Dictionary] = []
	for index in VARIANTS.size():
		runs.append(_run_variant(index))

	_check_cross_variant_equality(runs)
	_check_visual_switch(runs)
	_check_touch_overlay(runs)

	await _check_baseline_elite_probe()

	_report()


# —— T1：基线数值 ——

func _check_baseline_values() -> void:
	_expect_eq(Encounter.WINDUP_TICKS, 30, "T1 精英预警 30 tick")
	_expect_eq(Encounter.CHARGE_SPEED, 200.0, "T1 冲锋速度 200 px/s")
	_expect_eq(Encounter.CHARGE_MAX_TICKS, 180, "T1 冲锋上限 180 tick")
	_expect_eq(Encounter.STUN_TICKS, 45, "T1 撞墙暴露 45 tick")
	_expect_eq(Encounter.CHARGE_COOLDOWN_TICKS, 75, "T1 冲锋冷却 75 tick")
	_expect_eq(Encounter.OPENING_COOLDOWN_TICKS, 60, "T1 开场冷却 60 tick")
	_expect_eq(Encounter.FIELD_MIN_X, 18.0, "T1 场地左界 18")
	_expect_eq(Encounter.FIELD_MAX_X, 622.0, "T1 场地右界 622")
	_expect_eq(Encounter.CONTACT_INSET, 2, "T1 接触框每边收 2 px")
	_expect_eq(Encounter.CONTACT_DAMAGE, 10, "T1 接触伤害 10")
	_expect_eq(Encounter.PLANT_WINDUP_TICKS, 24, "T1 远程预警 24 tick")
	_expect_eq(Encounter.PLANT_FIRE_COOLDOWN_TICKS, 180, "T1 远程冷却 180 tick")
	_expect_eq(Encounter.PLANT_PROJECTILE_SPEED, 90.0, "T1 敌弹速度 90 px/s")
	_expect_eq(Encounter.PLANT_PROJECTILE_SIZE, Vector2(10.0, 6.0), "T1 敌弹 10×6")
	_key("T1 基线常量：windup 30 / charge 200px/s / 上限 180 / 撞墙 45 / 冷却 75 / 开场 60 / 场地 18..622 / 接触 12×12 / 玩家 14×26")


func _check_baseline_boxes() -> void:
	var encounter := Encounter.new()
	_expect_eq(encounter.elite_contact_box(), Rect2(334.0, 148.0, 12.0, 12.0),
		"T1 精英接触框 12×12 @ (340,154)")
	_expect_eq(encounter.player_hurt_box(), Rect2(113.0, 137.0, 14.0, 26.0),
		"T1 玩家受击框 14×26 @ (120,150)")


## 固定种子只驱动装饰相位：换种子必须得到完全相同的时序与轨迹。
func _check_seed_is_cosmetic() -> void:
	var first := Encounter.new(Encounter.SEED)
	var second := Encounter.new(Encounter.SEED + 1)
	var same_keys := true
	for _i in TICKS:
		first.step()
		second.step()
		if first.get_trajectory_key() != second.get_trajectory_key():
			same_keys = false
			break
	var first_timeline := first.get_timeline()
	var second_timeline := second.get_timeline()
	first_timeline.erase("seed")
	second_timeline.erase("seed")
	_check(same_keys and first_timeline == second_timeline,
		"T1 固定种子只驱动装饰：SEED 与 SEED+1 的时序/轨迹完全一致",
		"T1 换种子后时序发生变化，说明有玩法随机数混进了模拟")


## 固定混战一轮 540 tick 内会出现两次冲锋：右侧首次进入后的第一冲、撞墙暴露后追回的
## 第二冲。两次的预警/锁向 tick 也要逐轮固定，否则「同条件复看」不成立。
func _check_loop_events() -> void:
	var encounter := Encounter.new()
	for _i in Encounter.LOOP_TICKS:
		encounter.step()
	_key("T3 一轮 %d tick 的冲锋事件：windup %s / charge %s" % [
		Encounter.LOOP_TICKS, str(encounter.windup_events), str(encounter.charge_events)])
	_expect_eq(encounter.windup_events, [61, 299], "T3 本轮两次预警起始 tick = [61, 299]")
	_expect_eq(encounter.charge_events, [91, 329], "T3 本轮两次冲锋起始 tick = [91, 329]")


# —— T3/T4 的运行主体：用真实展示场景逐 tick 推进 ——

func _run_variant(index: int) -> Dictionary:
	var showcase: Variant = ShowcaseScene.instantiate()
	showcase.set("auto_advance", false)
	root.add_child(showcase as Node)
	showcase.set_variant(index)

	var states: Array[Dictionary] = []
	var keys: Array[Vector3i] = []
	for _tick in TICKS:
		showcase.step_once()
		states.append(showcase.get_visual_state())
		keys.append(showcase.get_encounter().get_trajectory_key())

	var result := {
		"variant": showcase.get_variant_name(),
		"timeline": showcase.get_encounter().get_timeline().duplicate(),
		"states": states,
		"keys": keys,
		"overlay_rects": showcase.get_node("TouchLayer/TouchOverlay").get_screen_rects(),
		"overlay_visible": (showcase.get_node("TouchLayer") as CanvasLayer).visible,
		"canvas": showcase.get_viewport().get_canvas_transform(),
	}
	if index == 0:
		_check_scene_wiring(showcase)
	root.remove_child(showcase as Node)
	(showcase as Node).queue_free()
	return result


## 场景接线与取景必须与 room_01 一致；脚本缺失（解析失败）会让节点没有脚本，
## 这里必须先拦住，否则坏掉的 HUD 也能让其余断言全绿。
func _check_scene_wiring(showcase: Variant) -> void:
	var wired := {
		"Actors": "actors",
		"VariantA": "band",
		"EliteView/VariantB": "pose",
		"EliteView/VariantX": "blink",
		"HudLayer/Hud": "hud",
		"TouchLayer/TouchOverlay": "touch",
	}
	for path: String in wired:
		var node := showcase.get_node(path) as Node
		_check(node != null and node.get_script() != null, "%s 脚本已挂载" % path,
			"%s 缺少脚本（大概率是解析失败）" % path)
	var hud: Node = showcase.get_node("HudLayer/Hud") as Node
	_check(hud.has_method("_press"), "HUD 具备点按入口", "HUD 点按入口缺失")

	var camera := showcase.get_node("Camera") as Camera2D
	_check(camera != null and camera.zoom == Vector2(2.0, 2.0) and camera.position == Vector2(160.0, 90.0),
		"取景与 room_01 一致：Camera2D position(160,90) zoom(2,2) → 世界 320×180",
		"取景与 room_01 不一致：%s" % str(camera))
	var world := showcase.get_node("Background") as ColorRect
	_check(world != null and world.size == Vector2(320.0, 180.0),
		"世界窗口 320×180（640×360 视口 ÷ zoom 2）", "世界窗口不是 320×180")


func _check_cross_variant_equality(runs: Array[Dictionary]) -> void:
	var base: Dictionary = runs[0]["timeline"]
	var variant_names: Array[String] = []
	for run: Dictionary in runs:
		variant_names.append(str(run["variant"]))
	_expect_eq(variant_names, VARIANTS, "T3 运行顺序 A/B/X")
	for run: Dictionary in runs:
		var timeline: Dictionary = run["timeline"]
		var name := str(run["variant"])
		for field in ["windup_start_tick", "charge_start_tick", "charge_dir",
				"first_hit_tick", "windup_to_hit", "contact_damage",
				"hit_contact_box", "hit_player_box", "hit_elite_pos"]:
			_expect_eq(timeline[field], base[field], "T3 %s 的 %s 与 A 相同" % [name, field])
		_expect_eq(run["keys"], runs[0]["keys"], "T3 %s 的 240 tick 轨迹与 A 逐 tick 相同" % name)

	var timeline: Dictionary = runs[0]["timeline"]
	_expect_eq(int(timeline["charge_start_tick"]) - int(timeline["windup_start_tick"]),
		Encounter.WINDUP_TICKS, "T3 charge_start - windup_start = windup 时长 30")
	_expect_eq(int(timeline["windup_to_hit"]),
		int(timeline["first_hit_tick"]) - int(timeline["windup_start_tick"]),
		"T3 预警→命中 = first_hit - windup_start")
	_check(int(timeline["first_hit_tick"]) > int(timeline["charge_start_tick"]),
		"T3 命中发生在冲锋开始之后", "T3 命中早于冲锋开始")
	_expect_eq(int(timeline["charge_dir"]), -1, "T3 锁向朝左 -1")
	_key("T3 时序：windup_start=%d charge_start=%d charge_dir=%d first_hit=%d windup→hit=%d" % [
		int(timeline["windup_start_tick"]), int(timeline["charge_start_tick"]),
		int(timeline["charge_dir"]), int(timeline["first_hit_tick"]),
		int(timeline["windup_to_hit"])])


func _check_visual_switch(runs: Array[Dictionary]) -> void:
	for run: Dictionary in runs:
		var name := str(run["variant"])
		var timeline: Dictionary = run["timeline"]
		var states: Array[Dictionary] = run["states"]
		var windup := int(timeline["windup_start_tick"])
		var charge := int(timeline["charge_start_tick"])
		var key := "a" if name == "A" else ("b" if name == "B" else "x")
		var other_keys := ["a", "b", "x"].filter(func(k: String) -> bool: return k != key)

		var before: Dictionary = _at(states, windup - 1)
		_expect_eq(bool(before["%s_visible" % key]), false, "T4 %s 在 windup 前一 tick 关闭" % name)
		var at_start: Dictionary = _at(states, windup)
		_expect_eq(bool(at_start["%s_visible" % key]), true, "T4 %s 在 windup_start 打开" % name)
		for other: String in other_keys:
			_expect_eq(bool(at_start["%s_visible" % other]), false,
				"T4 %s 打开时 %s 节点保持关闭" % [name, other])
		var at_charge: Dictionary = _at(states, charge)
		_expect_eq(bool(at_charge["%s_visible" % key]), false, "T4 %s 在 charge_start 关闭" % name)

		var mid: Dictionary = _at(states, windup + Encounter.WINDUP_TICKS / 2)
		var last: Dictionary = _at(states, charge - 1)
		match name:
			"A":
				_expect_eq(float(at_start["a_progress"]), 0.0, "T4 A 进度从 0 开始")
				_expect(is_equal_approx(float(mid["a_progress"]), 0.5), "T4 A 中段进度 0.5")
				_check(float(last["a_progress"]) >= 0.95,
					"T4 A 末帧进度 %.3f" % float(last["a_progress"]), "T4 A 末帧进度不足")
				_expect_eq(int(at_start["a_dir"]), int(timeline["charge_dir"]),
					"T4 A 地面带方向等于随后锁定的冲锋方向")
				var windup_anchor_x := Vector2(at_start["elite_anchor"]).x
				_expect_eq(Rect2(at_start["a_band_rect"]),
					Rect2(Encounter.FIELD_MIN_X, 160.0,
						windup_anchor_x - Encounter.FIELD_MIN_X, 8.0),
					"T4 A 地面带长度覆盖真实冲锋路径（起冲点→场地左界）")
				_expect_eq(mid["body_scale"], Vector2.ONE, "T4 A 不改本体外观")
			"B":
				var scale_start: Vector2 = at_start["body_scale"]
				var scale_mid: Vector2 = mid["body_scale"]
				_expect_eq(scale_start, Vector2.ONE, "T4 B 起始不形变")
				_check(scale_mid.x > 1.15 and scale_mid.y < 1.0,
					"T4 B 中段本体拉伸 scale=(%.3f, %.3f)" % [scale_mid.x, scale_mid.y],
					"T4 B 中段本体没有挤压拉伸")
				_check((last["body_scale"] as Vector2).x > 1.3,
					"T4 B 末帧 stretch %.3f" % (last["body_scale"] as Vector2).x,
					"T4 B 末帧拉伸不足")
				_check((mid["body_position"] as Vector2).x > -13.0,
					"T4 B 中段向冲锋反方向后撤 %.2f px" % ((mid["body_position"] as Vector2).x + 13.0),
					"T4 B 没有后撤")
				_expect_eq(int(mid["b_dir"]), -1, "T4 B 方向提示朝左")
				var pulse := float(mid["b_pulse"])
				_check(is_equal_approx(pulse, 0.45) or is_equal_approx(pulse, 1.0),
					"T4 B 脉冲取基线节奏值 %.2f" % pulse, "T4 B 脉冲不在基线节奏内")
			"X":
				var start_alpha := float(at_start["x_alpha"])
				var mid_alpha := float(mid["x_alpha"])
				_check(start_alpha >= 0.08 and mid_alpha <= 0.20,
					"T4 X 只有低对比闪动 alpha %.2f→%.2f" % [start_alpha, mid_alpha],
					"T4 X 闪动对比度超出对照设计")
				_expect_eq(mid["body_scale"], Vector2.ONE, "T4 X 不改本体外观")
				_expect_eq(int(at_start["a_dir"]), int(timeline["charge_dir"]),
					"T4 X 仍记录真实锁向（供反证对照）")
		# 三组共同的旁证：预警窗口之外任何一个预警节点都不可见。
		var after_hit: Dictionary = _at(states, mini(charge + 5, TICKS))
		for candidate in ["a_visible", "b_visible", "x_visible"]:
			_expect_eq(bool(after_hit[candidate]), false,
				"T4 %s 在冲锋期无预警节点残留" % name)
		_key("T4 %s 预警节点只在 [%d, %d) 可见（%d tick）" % [name, windup, charge, charge - windup])


# —— T5：触屏遮盖 ——

func _check_touch_overlay(runs: Array[Dictionary]) -> void:
	var layout := load(LAYOUT_PATH) as TouchControlLayout
	_expect_eq(layout.joystick_center, Vector2(84.0, 268.0), "T5 摇杆中心 (84,268)")
	_expect_eq(layout.joystick_radius, 52.0, "T5 摇杆半径 52")
	_expect_eq(layout.jump_button, Rect2(452.0, 258.0, 72.0, 72.0), "T5 跳跃键 (452,258,72,72)")
	_expect_eq(layout.attack_button, Rect2(546.0, 218.0, 72.0, 72.0), "T5 攻击键 (546,218,72,72)")

	var run: Dictionary = runs[0]
	_expect_eq(bool(run["overlay_visible"]), true, "T5 遮盖层默认打开（Q2 要求覆盖该条件）")
	var rects: Dictionary = run["overlay_rects"]
	var canvas: Transform2D = run["canvas"]
	var jump := _to_world(rects["jump"] as Rect2, canvas)
	var attack := _to_world(rects["attack"] as Rect2, canvas)
	var joystick := _to_world(rects["joystick"] as Rect2, canvas)
	_expect_eq(jump, Rect2(226.0, 129.0, 36.0, 36.0), "T5 跳跃键世界矩形 36×36 @ (226,129)")
	_expect_eq(attack, Rect2(273.0, 109.0, 36.0, 36.0), "T5 攻击键世界矩形 36×36 @ (273,109)")
	_expect_eq(joystick, Rect2(16.0, 108.0, 52.0, 52.0), "T5 摇杆世界外接矩形 52×52 @ (16,108)")

	var timeline: Dictionary = run["timeline"]
	var states: Array[Dictionary] = run["states"]
	var windup := int(timeline["windup_start_tick"])
	var charge := int(timeline["charge_start_tick"])
	var hit := int(timeline["first_hit_tick"])

	var band: Rect2 = _at(states, windup)["a_band_rect"]
	var band_area := band.size.x * band.size.y
	var band_covered := _overlap_area(band, jump)
	_check(band_covered > 0.0,
		"T5 跳跃键遮住 A 预警带 %d px²（%.1f%%）" % [int(band_covered),
			band_covered / band_area * 100.0], "T5 预警带没有被触屏控件遮住")

	var body_at_windup := Rect2(
		Vector2(_at(states, windup)["elite_anchor"]) + ELITE_BODY_RECT.position, ELITE_BODY_RECT.size)
	var body_covered_at_windup := _overlap_area(body_at_windup, attack)
	_check(body_covered_at_windup > 0.0,
		"T5 攻击键压住预警起点本体 %d px²" % int(body_covered_at_windup),
		"T5 预警起点本体没有被攻击键压住")

	# 冲锋途中经过跳跃键正下方的那一 tick：本体被遮的比例。
	var best_ratio := 0.0
	var best_rect := Rect2()
	for tick in range(charge, mini(hit + 1, TICKS)):
		var anchor: Vector2 = _at(states, tick)["elite_anchor"]
		var body := Rect2(anchor + ELITE_BODY_RECT.position, ELITE_BODY_RECT.size)
		var ratio := _overlap_area(body, jump) / (ELITE_BODY_RECT.size.x * ELITE_BODY_RECT.size.y)
		if ratio > best_ratio:
			best_ratio = ratio
			best_rect = body
	_check(best_ratio > 0.5,
		"T5 冲锋途中跳跃键遮住本体峰值 %.0f%%（世界 x=%d）" % [best_ratio * 100.0, int(best_rect.position.x)],
		"T5 冲锋途中本体没有被跳跃键明显遮住")

	var plant_covered := _overlap_area(Rect2(Vector2(250.0, 154.0) + PLANT_BODY_RECT.position,
		PLANT_BODY_RECT.size), jump)
	var plant_area := PLANT_BODY_RECT.size.x * PLANT_BODY_RECT.size.y
	_check(plant_covered / plant_area > 0.8,
		"T5 跳跃键遮住远程怪本体 %d px²（%.0f%%）" % [int(plant_covered), plant_covered / plant_area * 100.0],
		"T5 远程怪本体没有被跳跃键遮住")

	_key("T5 遮盖层几何：摇杆世界 (%d,%d) r%d / 跳跃键 (%d,%d,%d,%d) / 攻击键 (%d,%d,%d,%d)" % [
		int(joystick.position.x), int(joystick.position.y), int(joystick.size.x / 2.0),
		int(jump.position.x), int(jump.position.y), int(jump.size.x), int(jump.size.y),
		int(attack.position.x), int(attack.position.y), int(attack.size.x), int(attack.size.y)])
	_key("T5 遮盖实测：跳跃键遮住 A 预警带 %d px²（%.1f%%）、冲锋途中本体峰值 %.0f%%、远程怪本体 %.0f%%；攻击键压住预警起点本体 %d px²" % [
		int(band_covered), band_covered / band_area * 100.0, best_ratio * 100.0,
		plant_covered / plant_area * 100.0, int(body_covered_at_windup)])


func _to_world(screen_rect: Rect2, canvas: Transform2D) -> Rect2:
	var inverse := canvas.affine_inverse()
	var origin: Vector2 = inverse * screen_rect.position
	var far: Vector2 = inverse * screen_rect.end
	return Rect2(origin.round(), (far - origin).round())


func _overlap_area(a: Rect2, b: Rect2) -> float:
	var x0 := maxf(a.position.x, b.position.x)
	var y0 := maxf(a.position.y, b.position.y)
	var x1 := minf(a.end.x, b.end.x)
	var y1 := minf(a.end.y, b.end.y)
	if x1 <= x0 or y1 <= y0:
		return 0.0
	return (x1 - x0) * (y1 - y0)


## 逐 tick 快照按 1 基 tick 索引：states[i] 是第 i+1 tick 结束后的画面。
func _at(states: Array[Dictionary], tick: int) -> Dictionary:
	return states[clampi(tick, 1, states.size()) - 1]


# —— T2：真实 elite 探针 ——

func _check_baseline_elite_probe() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	var enemy: Enemy = (load("res://scenes/actors/enemy.tscn") as PackedScene).instantiate()
	holder.add_child(enemy)
	enemy.set_kind(Enemy.KIND_ELITE)
	var target := Node2D.new()
	target.position = Encounter.PLAYER_POS
	holder.add_child(target)
	enemy.set_target(target)
	enemy.global_position = Encounter.ELITE_SPAWN

	var tick := 0
	var started := false
	var windup_tick := -1
	var charge_tick := -1
	var charge_dir := 0
	var charge_x := 0.0
	var windup_x := 0.0
	for _frame in 220:
		await physics_frame
		if not started:
			if int(enemy.get("_action_cooldown")) == Enemy.ELITE_OPENING_COOLDOWN_TICKS:
				continue
			started = true
		tick += 1
		var state := enemy.get_behavior_state()
		if windup_tick < 0 and state == Enemy.BEHAVIOR_WINDUP:
			windup_tick = tick
			windup_x = enemy.global_position.x
		elif windup_tick >= 0 and charge_tick < 0 and state == Enemy.BEHAVIOR_CHARGE:
			charge_tick = tick
			charge_dir = int(enemy.get("_charge_direction"))
			charge_x = enemy.global_position.x
			break

	var sim := Encounter.new()
	var sim_windup_x := -1.0
	for _i in (charge_tick if charge_tick > 0 else 0):
		sim.step()
		if sim.tick == sim.windup_start_tick:
			sim_windup_x = sim.elite_pos.x
	var timeline := sim.get_timeline()
	holder.queue_free()

	_check(windup_tick > 0 and charge_tick > 0,
		"T2 真实 elite 探针观测到 windup/charge（%d/%d）" % [windup_tick, charge_tick],
		"T2 真实 elite 探针没有观测到完整冲锋时序")
	_expect_eq(windup_tick, int(timeline["windup_start_tick"]),
		"T2 真实 elite 的 windup_start_tick 与原型一致")
	_expect_eq(charge_tick, int(timeline["charge_start_tick"]),
		"T2 真实 elite 的 charge_start_tick 与原型一致")
	_expect_eq(charge_dir, int(timeline["charge_dir"]),
		"T2 真实 elite 的锁向与原型一致")
	_check(is_equal_approx(windup_x, sim_windup_x) and is_equal_approx(windup_x, 310.0),
		"T2 预警起始位置与原型一致 x=%.2f（屏外 340 起，追 60 tick × 30 px/s）" % windup_x,
		"T2 预警起始位置与原型不符：真实 %.2f / 原型 %.2f" % [windup_x, sim_windup_x])
	_check(is_equal_approx(charge_x, sim.elite_pos.x),
		"T2 起冲位置与原型一致 x=%.2f（含本 tick 位移）" % charge_x,
		"T2 起冲位置与原型不符：真实 %.2f / 原型 %.2f" % [charge_x, sim.elite_pos.x])
	_key("T2 真实 enemy.gd 探针：windup_start=%d charge_start=%d 锁向=%d 预警 x=%.1f 起冲 x=%.1f" % [
		windup_tick, charge_tick, charge_dir, windup_x, charge_x])


# —— 断言与汇总 ——

func _check(condition: bool, ok: String, fail: String) -> void:
	_checks += 1
	if condition:
		_pass += 1
		_lines.append("PASS " + ok)
	else:
		_failures.append(fail)
		_lines.append("FAIL " + fail)


func _expect(condition: bool, message: String) -> void:
	_check(condition, message, message)


## 关键证据同时进明细与紧凑摘要；不加 --verbose 时只打印摘要。
func _key(line: String) -> void:
	_lines.append(line)
	_summary.append(line)


func _expect_eq(actual: Variant, expected: Variant, message: String) -> void:
	_check(actual == expected, message,
		"%s（实际 %s，期望 %s）" % [message, str(actual), str(expected)])


func _report() -> void:
	var verbose := OS.get_cmdline_user_args().has("--verbose")
	for line in _lines:
		if verbose or line.begins_with("FAIL"):
			print(line)
	for line in _summary:
		print(line)
	print("---- 断言 %d 条，通过 %d，失败 %d ----" % [_checks, _pass, _failures.size()])
	if _failures.is_empty():
		print("RESULT PASS")
		quit(0)
	else:
		print("RESULT FAIL")
		quit(1)
