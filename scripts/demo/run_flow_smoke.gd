extends Node

## 导出产物真实入口全流程烟测：在无源码目录的导出 EXE 中启动 res://scenes/run/run.tscn，
## 验证非法种子拦截、固定种子走完 3 层 24 节点（含普通/精英/商店/休息回血/事件/第 1-2 层重选壳/第 3 层通关）、
## 统一结算 M 预览与分项计时，以及同种子重开货币归 99。

const RUN_SCENE := preload("res://scenes/run/run.tscn")
const SEED := 42
const MAX_WAIT_TICKS := 240

var _run: RunController


func _ready() -> void:
	print(
		"SMOKE_RUN runtime exported=%s exec=%s"
		% [str(OS.has_feature("template")), OS.get_executable_path()]
	)
	call_deferred("_run_smoke")


func _fail(reason: String) -> void:
	push_error("SMOKE_RUN FAIL: %s" % reason)
	print("SMOKE_RUN FAIL: %s" % reason)
	get_tree().quit(1)


func _wait_ticks(count: int) -> void:
	for _i in count:
		await get_tree().physics_frame


func _wait_until(condition: Callable) -> bool:
	for _i in MAX_WAIT_TICKS:
		if condition.call():
			return true
		await get_tree().physics_frame
	return condition.call()


func _kill_enemy(room: BattleRoom) -> void:
	# 首层普通战斗可能同场 1–2 只敌人；全部击杀后房间才会判定胜利。
	for enemy in room.get_enemies():
		enemy.notify_contact_landed()
		enemy.take_damage(enemy.get_max_health(), room.get_player().position)


func _click_control(control: Control) -> void:
	var center := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = center
		_run.get_viewport().push_input(event, true)


func _run_smoke() -> void:
	_run = RUN_SCENE.instantiate() as RunController
	if _run == null:
		_fail("unable to instantiate res://scenes/run/run.tscn")
		return
	add_child(_run)
	await get_tree().physics_frame

	var route_view := _run.get_node("RouteView") as RouteView
	var seed_submit := route_view.get_node("SeedSubmit") as Control

	# 1. 非法种子拦截：保持当前 seed=1 与状态不变。
	route_view.set_seed_text("9999999999")
	_click_control(seed_submit)
	if _run.get_run_state().seed_value != 1:
		_fail("invalid seed overwrote seed_value")
		return

	# 2. 输入有效种子 42 开局。
	route_view.set_seed_text(str(SEED))
	_click_control(seed_submit)
	if _run.get_run_state().seed_value != SEED:
		_fail("valid seed submission did not start seed %d" % SEED)
		return
	await _wait_ticks(3)

	var route := _run.get_route()
	if route.size() != RouteGenerator.FLOOR_COUNT * RouteGenerator.NODES_PER_FLOOR:
		_fail("unexpected route size: %d" % route.size())
		return
	var floor_2_variant: String = str(RouteGenerator.node_at(route, 1, 0).get("variant", ""))
	if not (floor_2_variant in RouteGenerator.FLOOR_2_VARIANTS):
		_fail("missing floor 2 variant: %s" % floor_2_variant)
		return

	var took_first_damage := false
	var healed_at_rest := false
	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var node_type: String = str(RouteGenerator.node_at(route, f, n).get("type", ""))
			if not _run.select_node(f, n):
				_fail("select_node failed at (%d, %d) type=%s" % [f, n, node_type])
				return
			if node_type in RunController.COMBAT_TYPES:
				var room := _run.get_current_room()
				if room == null:
					_fail("null room at (%d, %d)" % [f, n])
					return
				room.parameters.edit("enemy.death_fade_ticks", 2)
				await get_tree().physics_frame
				if not took_first_damage:
					var player := room.get_player()
					if not player.take_damage(1, room.get_enemy().global_position):
						_fail("failed to damage player for rest verification")
						return
					took_first_damage = true
					await _wait_ticks(2)
				_kill_enemy(room)
				if node_type == RouteGenerator.TYPE_BOSS:
					if f < RouteGenerator.FLOOR_COUNT - 1:
						if not await _wait_until(_run.is_awaiting_weapon_reselect):
							_fail("did not enter weapon reselect at floor %d boss" % f)
							return
						if not _run.continue_weapon_reselect():
							_fail("continue_weapon_reselect failed at floor %d" % f)
							return
					else:
						if not await _wait_until(_run.is_awaiting_restart):
							_fail("did not reach victory summary at floor 3 boss")
							return
				else:
					if not await _wait_until(_run.is_awaiting_contract):
						_fail("did not reach contract draft at (%d, %d)" % [f, n])
						return
					if not _run.choose_contract((f + n) % 3):
						_fail("choose_contract failed at (%d, %d)" % [f, n])
						return
			elif node_type == RouteGenerator.TYPE_SHOP:
				if _run.get_run_state().can_buy_shop_slot(0):
					if not _run.submit_shop_purchase(0):
						_fail("shop slot 0 purchase failed at (%d, %d)" % [f, n])
						return
				if not _run.submit_shop_leave():
					_fail("shop leave failed at (%d, %d)" % [f, n])
					return
			elif node_type == RouteGenerator.TYPE_REST:
				var max_hp := _run.get_run_state().effective_max_health()
				if _run.get_run_state().health < max_hp:
					var hp_before := _run.get_run_state().health
					if not _run.submit_node_option_primary():
						_fail("rest heal failed at (%d, %d)" % [f, n])
						return
					var expected_hp := mini(max_hp, hp_before + RunState.rest_heal_amount(max_hp))
					if _run.get_run_state().health != expected_hp:
						_fail("rest heal amount mismatch: got=%d want=%d" % [_run.get_run_state().health, expected_hp])
						return
					healed_at_rest = true
				if _run.is_awaiting_rest() and not _run.submit_rest_leave():
					_fail("rest leave failed at (%d, %d)" % [f, n])
					return
			else:
				if not _run.is_awaiting_event() or not _run.submit_node_option_leave():
					_fail("event leave failed at (%d, %d)" % [f, n])
					return

	if not healed_at_rest:
		_fail("never healed at rest node during 24-node run")
		return

	var state := _run.get_run_state()
	if state.seen_event_ids.size() != 6:
		_fail("expected six unique events during the 24-node run")
		return
	var summary := _run.get_summary_text()
	for expected in [RunController.VICTORY_TITLE, "M：%d" % state.meta_currency_preview(), "未写入存档", "阶段1占位基线/取证"]:
		if not summary.contains(expected):
			_fail("summary missing '%s'" % expected)
			return

	var timings := _run.get_timing_stats()
	var total_s := float(timings["total_seconds"])
	var battle_s := float(timings["battle_seconds"])
	var non_battle_s := float(timings["non_battle_seconds"])
	if total_s <= 0.0 or battle_s <= 0.0 or non_battle_s <= 0.0 or absf(total_s - (battle_s + non_battle_s)) > 0.001:
		_fail("invalid timing stats: %s" % str(timings))
		return

	print("SMOKE_RUN route_nodes=%d floor2_variant=%s healed_at_rest=%s" % [route.size(), floor_2_variant, str(healed_at_rest)])
	print(
		"SMOKE_RUN summary currency=%d health=%d m=%d total_s=%.3f battle_s=%.3f non_battle_s=%.3f"
		% [
			state.currency,
			state.health,
			state.meta_currency_preview(),
			float(timings["total_seconds"]),
			float(timings["battle_seconds"]),
			float(timings["non_battle_seconds"]),
		]
	)

	await _wait_ticks(RunController.RESTART_GRACE_TICKS)
	if not _run.restart_same_seed():
		_fail("restart_same_seed failed")
		return
	var reset_state := _run.get_run_state()
	if (
		reset_state.currency != EconomyRules.start_currency()
		or reset_state.health != EconomyRules.initial_health()
		or not reset_state.selected_marks.is_empty()
	):
		_fail("restart_same_seed did not reset state cleanly")
		return
	print("SMOKE_RUN restart currency=%d health=%d" % [reset_state.currency, reset_state.health])
	print("SMOKE_RUN PASS")
	get_tree().quit(0)
