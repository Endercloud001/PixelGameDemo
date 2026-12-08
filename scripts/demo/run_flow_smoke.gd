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


## 统一的清场等待契约：敌人全部淡出且进入指定胜利阶段才算清场。
## 超时时打印剩余敌人数、各敌人状态与当前阶段，避免旧单敌假设静默拖长等待。
func _wait_for_clear(room, settled: Callable) -> bool:
	for _i in MAX_WAIT_TICKS:
		if _is_room_cleared(room) and bool(settled.call()):
			return true
		await get_tree().physics_frame
	var cleared: bool = _is_room_cleared(room) and bool(settled.call())
	if not cleared:
		push_error("SMOKE_RUN CLEAR_TIMEOUT %s" % _clear_diagnostic(room))
		print("SMOKE_RUN CLEAR_TIMEOUT %s" % _clear_diagnostic(room))
	return cleared


## 终局 Boss 会在胜利回调里立即丢弃房间，此时已无敌人可清；房间释放即视为清场。
func _is_room_cleared(room) -> bool:
	return not is_instance_valid(room) or room.get_enemies().is_empty()


func _clear_diagnostic(room) -> String:
	if not is_instance_valid(room):
		return "remaining=0 [room freed] phase=%s" % _phase_name()
	var entries: Array[String] = []
	for enemy in room.get_enemies():
		entries.append("%s hp=%d/%d state=%s targetable=%s dying=%s" % [
			enemy.get_kind(),
			enemy.get_health(),
			enemy.get_max_health(),
			enemy.get_behavior_state(),
			str(enemy.is_targetable()),
			str(enemy.is_dying()),
		])
	return "remaining=%d [%s] phase=%s" % [
		entries.size(), ", ".join(entries), _phase_name(),
	]


func _phase_name() -> String:
	if _run.is_awaiting_contract():
		return "awaiting_contract"
	if _run.is_awaiting_weapon_reselect():
		return "awaiting_weapon_reselect"
	if _run.is_awaiting_restart():
		return "awaiting_restart"
	if _run.is_awaiting_shop():
		return "awaiting_shop"
	if _run.is_awaiting_rest():
		return "awaiting_rest"
	if _run.is_awaiting_event():
		return "awaiting_event"
	if _run.get_current_room() == null:
		return "no_room"
	return "battle"


func _kill_enemy(room: BattleRoom) -> void:
	# 首层普通战斗可能同场 1–2 只敌人；全部击杀后房间才会判定胜利。
	for enemy in room.get_enemies():
		enemy.notify_contact_landed()
		enemy.take_damage(enemy.get_max_health(), room.get_player().position)


## 击杀本场全部敌人，并等待该节点类型对应的明确胜利结算阶段。
func _clear_combat(room: BattleRoom, node_type: String, floor_index: int) -> bool:
	_kill_enemy(room)
	var settled: Callable = _run.is_awaiting_contract
	if node_type == RouteGenerator.TYPE_BOSS:
		if floor_index >= RouteGenerator.FLOOR_COUNT - 1:
			settled = _run.is_awaiting_restart
		else:
			settled = _run.is_awaiting_weapon_reselect
	return await _wait_for_clear(room, settled)


## 离开驻留节点后必须回到地图、当前节点已结算，且下一节点已开放。
func _assert_map_after_leave(view, node_type: String, f: int, n: int) -> bool:
	var route_view := _run.get_node("RouteView") as RouteView
	var state := _run.get_run_state()
	if not state.is_node_settled():
		_fail("%s node did not settle after leave at (%d, %d)" % [node_type, f, n])
		return false
	if view.visible or _run.get_current_room() != null:
		_fail("%s view or room still visible after leave at (%d, %d)" % [node_type, f, n])
		return false
	if (
		not route_view.visible
		or _run.is_awaiting_node_option()
		or _run.is_awaiting_shop()
		or _run.is_awaiting_rest()
		or _run.is_awaiting_event()
	):
		_fail("%s leave did not return to an unlocked map at (%d, %d)" % [node_type, f, n])
		return false
	var next_floor := f
	var next_node := n + 1
	if next_node >= RouteGenerator.NODES_PER_FLOOR:
		next_floor += 1
		next_node = 0
	if next_floor < RouteGenerator.FLOOR_COUNT and not route_view.is_node_selectable(next_floor, next_node):
		_fail("%s leave did not open next node at (%d, %d)" % [node_type, f, n])
		return false
	return true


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
					var enemies := room.get_enemies()
					if enemies.is_empty():
						_fail("no enemies to damage player at (%d, %d)" % [f, n])
						return
					if not player.take_damage(1, enemies[0].global_position):
						_fail("failed to damage player for rest verification")
						return
					took_first_damage = true
					await _wait_ticks(2)
				if not await _clear_combat(room, node_type, f):
					_fail("did not clear combat at (%d, %d) type=%s" % [f, n, node_type])
					return
				if node_type == RouteGenerator.TYPE_BOSS:
					if f < RouteGenerator.FLOOR_COUNT - 1 and not _run.continue_weapon_reselect():
						_fail("continue_weapon_reselect failed at floor %d boss" % f)
						return
				elif not _run.choose_contract((f + n) % 3):
					_fail("choose_contract failed at (%d, %d)" % [f, n])
					return
			elif node_type == RouteGenerator.TYPE_SHOP:
				var shop_view := _run.get_shop_view()
				var shop_state := _run.get_run_state()
				var bought_slot := -1
				for slot_index in shop_state.shop_slots().size():
					if not shop_state.can_buy_shop_slot(slot_index):
						continue
					if not _run.submit_shop_purchase(slot_index):
						_fail("shop slot %d purchase failed at (%d, %d)" % [slot_index, f, n])
						return
					if not bool(shop_state.shop_slots()[slot_index]["sold"]):
						_fail("shop slot %d not marked sold at (%d, %d)" % [slot_index, f, n])
						return
					bought_slot = slot_index
					break
				if bought_slot < 0:
					_fail("no affordable shop slot at (%d, %d)" % [f, n])
					return
				# 购买后必须仍驻留商店、当前节点未结算且地图不可见；只有显式离开才开放下一节点。
				if not _run.is_awaiting_shop() or not shop_view.visible or shop_state.is_node_settled():
					_fail("shop did not stay resident after purchase at (%d, %d)" % [f, n])
					return
				if (_run.get_node("RouteView") as RouteView).visible:
					_fail("route map visible during shop stay at (%d, %d)" % [f, n])
					return
				if not _run.submit_shop_leave():
					_fail("shop leave failed at (%d, %d)" % [f, n])
					return
				if not _assert_map_after_leave(shop_view, node_type, f, n):
					return
			elif node_type == RouteGenerator.TYPE_REST:
				var rest_view := _run.get_rest_view()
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
				if not _assert_map_after_leave(rest_view, node_type, f, n):
					return
			else:
				if not _run.is_awaiting_event() or not _run.submit_node_option_leave():
					_fail("event leave failed at (%d, %d)" % [f, n])
					return
				if not _assert_map_after_leave(_run.get_event_view(), node_type, f, n):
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
