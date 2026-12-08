extends GdUnitTestSuite

## 真实入口的流程集成测试：地图 → 战斗 → 契约 → 地图，房间不做替身。

const RUN_SCENE := "res://scenes/run/run.tscn"
## 第 1 层为「战斗、战斗、事件、商店……」，可连续走两场战斗再遇到事件。
const SEED := 11
const MAX_WAIT_TICKS := 240

var _run: RunController


func before_test() -> void:
	_run = scene_runner(RUN_SCENE).scene() as RunController
	_run.start_run(SEED)


func after_test() -> void:
	Input.action_release("attack_mouse")
	_run = null


func _route_view() -> RouteView:
	return _run.get_node("RouteView") as RouteView


func _contract_view() -> ContractView:
	return _run.get_node("ContractView") as ContractView


func _node_option_view() -> NodeOptionView:
	return _run.get_node("NodeOptionView") as NodeOptionView


func _shop_view() -> ShopView:
	return _run.get_node("ShopView") as ShopView


func _weapon_reselect_view() -> WeaponReselectView:
	return _run.get_node("WeaponReselectView") as WeaponReselectView


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _wait_until(condition: Callable) -> bool:
	for i in MAX_WAIT_TICKS:
		if condition.call():
			return true
		await get_tree().physics_frame
	return condition.call()


## 统一的清场等待契约：敌人全部淡出且进入指定胜利阶段才算清场。
## 超时时打印剩余敌人数、各敌人状态与当前阶段，避免旧单敌助手静默拖长等待。
func _wait_for_clear(room, settled: Callable) -> bool:
	for i in MAX_WAIT_TICKS:
		if _is_room_cleared(room) and bool(settled.call()):
			return true
		await get_tree().physics_frame
	var cleared: bool = _is_room_cleared(room) and bool(settled.call())
	if not cleared:
		print("CLEAR_WAIT_TIMEOUT %s" % _clear_diagnostic(room))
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
	if _run == null:
		return "no_run"
	if _run.is_awaiting_contract():
		return "awaiting_contract"
	if _run.is_awaiting_weapon_reselect():
		return "awaiting_weapon_reselect"
	if _run.is_awaiting_restart():
		return "awaiting_restart"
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


func _enter_and_win(floor_index: int, node_index: int) -> BattleRoom:
	assert_bool(_run.select_node(floor_index, node_index)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	var node_type: String = RouteGenerator.node_at(_run.get_route(), floor_index, node_index)["type"]
	assert_bool(await _clear_combat(room, node_type, floor_index)).is_true()
	return room


func _complete_full_run() -> void:
	var route := _run.get_route()
	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var node_type: String = RouteGenerator.node_at(route, f, n)["type"]
			assert_bool(_run.select_node(f, n)).is_true()
			if node_type in RunController.COMBAT_TYPES:
				var room := _run.get_current_room()
				room.parameters.edit("enemy.death_fade_ticks", 2)
				await get_tree().physics_frame
				assert_bool(await _clear_combat(room, node_type, f)).is_true()
				if node_type == RouteGenerator.TYPE_BOSS and f < RouteGenerator.FLOOR_COUNT - 1:
					assert_bool(_run.continue_weapon_reselect()).is_true()
				elif node_type != RouteGenerator.TYPE_BOSS:
					assert_bool(_run.choose_contract(0)).is_true()
			else:
				assert_bool(_run.submit_node_option_leave()).is_true()


func _offered_ids() -> Array:
	return _run.get_offered_contracts().map(func(contract: Dictionary) -> String: return contract["id"])


func _contract_marks(contract: Dictionary) -> Array:
	var marks: Array = [contract["mark"]]
	if contract["negative_mark"] is Dictionary:
		marks.append(contract["negative_mark"])
	return marks


func _push_click(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	event.global_position = point
	_run.get_viewport().push_input(event, true)


func _push_touch(point: Vector2, pressed: bool, index: int = 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	event.position = point
	_run.get_viewport().push_input(event, true)


func _push_key(keycode: Key, pressed: bool = true) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = pressed
	_run.get_viewport().push_input(event, true)


func _click_control(control: Control) -> void:
	var center := control.get_global_rect().get_center()
	_push_click(center, true)
	_push_click(center, false)


func _touch_control(control: Control) -> void:
	var center := control.get_global_rect().get_center()
	_push_touch(center, true)
	_push_touch(center, false)


func _assert_initial_state(state: RunState) -> void:
	assert_int(state.seed_value).is_equal(SEED)
	assert_int(state.floor_index).is_equal(-1)
	assert_int(state.node_index).is_equal(-1)
	assert_int(state.health).is_equal(RunState.INITIAL_HEALTH)
	assert_int(state.currency).is_equal(RunState.INITIAL_CURRENCY)
	assert_array(state.selected_marks).is_empty()
	assert_int(state.reward_index).is_zero()
	assert_int(state.pity_offset_permille).is_equal(RunState.INITIAL_PITY_OFFSET_PERMILLE)
	assert_str(state.pending_reward_id()).is_empty()


func test_seed_route_matches_the_flow_this_suite_walks() -> void:
	var types := []
	for node_index in 4:
		types.append(RouteGenerator.node_at(_run.get_route(), 0, node_index)["type"])
	assert_array(types).is_equal(["combat", "combat", "event", "shop"])


func test_start_run_shows_full_map_with_unset_cursor() -> void:
	assert_int(_run.get_route().size()).is_equal(24)
	for floor_index in RouteGenerator.FLOOR_COUNT:
		for node_index in RouteGenerator.NODES_PER_FLOOR:
			assert_bool(_route_view().get_node_rect(floor_index, node_index).visible).is_true()
	assert_bool(_route_view().visible).is_true()
	_assert_initial_state(_run.get_run_state())
	assert_that(_run.get_current_room()).is_null()
	assert_bool(_run.is_awaiting_contract()).is_false()


func test_combat_node_enters_a_node_mode_room() -> void:
	assert_bool(_run.select_node(0, 1)).is_false()
	assert_bool(_run.select_node(0, 0)).is_true()
	var room := _run.get_current_room()
	assert_object(room).is_not_null()
	assert_bool(room.is_inside_tree()).is_true()
	assert_bool(room.is_node_mode()).is_true()
	assert_bool(_route_view().visible).is_false()
	assert_int(room.get_player().get_health()).is_equal(RunState.INITIAL_HEALTH)
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 0})
	assert_bool(_run.select_node(0, 1)).is_false()


func test_enter_battle_applies_max_health_marks_before_setting_health() -> void:
	var state := _run.get_run_state()
	var mark := {
		"id": "max_health_up",
		"kind": "general",
		"effect": "player.max_health",
		"amount": 0.2,
		"rarity": "rare",
		"source_contract_id": "max_health_rare",
	}
	state.positive_marks = [mark]
	state.selected_marks = [mark]
	state.health = 30
	assert_int(state.effective_max_health()).is_equal(36)

	assert_bool(_run.select_node(0, 0)).is_true()
	var player := _run.get_current_room().get_player()
	assert_int(player.get_max_health()).is_equal(36)
	# 先刷新上限再把跨房间生命写回，不能因为「上限提升」把 30 顶成 36。
	assert_int(player.get_health()).is_equal(30)


func test_first_combat_grants_currency_after_fade_and_locks_until_contract_chosen() -> void:
	var state := _run.get_run_state()
	assert_int(state.currency).is_equal(99)

	assert_bool(_run.select_node(0, 0)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	_kill_enemy(room)
	assert_bool(_run.is_awaiting_contract()).is_false()
	assert_int(state.currency).is_equal(99)

	assert_bool(await _wait_for_clear(room, _run.is_awaiting_contract)).is_true()
	assert_int(state.currency).is_equal(111)
	assert_bool(_contract_view().visible).is_true()
	assert_bool(_run.select_node(0, 1)).is_false()
	assert_bool(_contract_view().visible).is_true()
	assert_int(state.currency).is_equal(111)
	assert_dict(state.current_position()).is_equal({"floor_index": 0, "node_index": 0})

	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.is_awaiting_contract()).is_false()
	assert_bool(_route_view().visible).is_true()
	assert_int(state.currency).is_equal(111)


func test_rejected_battle_callbacks_leave_health_and_ui_unchanged() -> void:
	var room: BattleRoom = await _enter_and_win(0, 0)
	var state := _run.get_run_state()
	state.health = 2
	var offered := _run.get_offered_contracts()

	room.battle_won.emit()
	assert_int(state.health).is_equal(2)
	assert_int(state.currency).is_equal(111)
	assert_bool(_run.is_awaiting_contract()).is_true()
	assert_array(_run.get_offered_contracts()).is_equal(offered)

	room.battle_lost.emit()
	assert_int(state.health).is_equal(2)
	assert_int(state.currency).is_equal(111)
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_str(_run.get_message_text()).is_empty()
	assert_bool(_contract_view().visible).is_true()


func test_win_offers_three_contracts_and_claims_only_once() -> void:
	var room: BattleRoom = await _enter_and_win(0, 0)
	var state := _run.get_run_state()
	var offered := _run.get_offered_contracts()
	assert_int(offered.size()).is_equal(3)
	assert_bool(_contract_view().visible).is_true()
	assert_str(state.pending_reward_id()).is_equal("reward_0")
	var expected_offset := ContractDraft.next_offset(RunState.INITIAL_PITY_OFFSET_PERMILLE, offered)
	assert_int(state.pity_offset_permille).is_equal(expected_offset)

	assert_bool(_run.choose_contract(0)).is_true()
	assert_that(_run.get_current_room()).is_null()
	assert_int(_run.get_node("RoomSlot").get_child_count()).is_zero()
	await get_tree().process_frame
	assert_bool(is_instance_valid(room)).is_false()
	assert_array(state.selected_marks).is_equal(_contract_marks(offered[0]))
	assert_int(state.reward_index).is_equal(1)
	assert_int(state.pity_offset_permille).is_equal(expected_offset)
	assert_bool(_run.is_awaiting_contract()).is_false()
	assert_bool(_route_view().visible).is_true()

	var snapshot := state.snapshot()
	assert_bool(_run.choose_contract(0)).is_false()
	assert_bool(_run.choose_contract(1)).is_false()
	assert_dict(state.snapshot()).is_equal(snapshot)


## 首层同场两只敌人时，只击杀首只不得提前结算；全部淡出后才发契约与货币奖励。
func test_multi_enemy_opening_settles_only_after_every_enemy_fades() -> void:
	var seed := _seed_with_two_enemy_opening()
	assert_int(seed).is_greater_equal(0)
	_run.start_run(seed)
	assert_bool(_run.select_node(0, 0)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	var state := _run.get_run_state()
	var enemies := room.get_enemies()
	assert_int(enemies.size()).is_equal(2)
	var currency_before := state.currency

	var first := enemies[0]
	first.notify_contact_landed()
	first.take_damage(first.get_max_health(), room.get_player().position)
	await _ticks(4)
	assert_bool(_run.is_awaiting_contract()).is_false()
	assert_bool(state.is_node_settled()).is_false()
	assert_int(state.currency).is_equal(currency_before)
	assert_int(room.get_enemies().size()).is_equal(1)
	assert_object(_run.get_current_room()).is_not_null()
	assert_bool(_contract_view().visible).is_false()

	var second := room.get_enemies()[0]
	second.notify_contact_landed()
	second.take_damage(second.get_max_health(), room.get_player().position)
	# 第二只仍在淡出：不能立刻弹出契约，也不能提前发奖励。
	assert_bool(_run.is_awaiting_contract()).is_false()
	assert_int(state.currency).is_equal(currency_before)
	assert_bool(await _wait_for_clear(room, _run.is_awaiting_contract)).is_true()
	assert_int(state.currency).is_equal(currency_before + RunState.COMBAT_CURRENCY_REWARD)
	assert_bool(_contract_view().visible).is_true()
	assert_str(state.pending_reward_id()).is_equal("reward_0")


## 找到首层 (0, 0) 为双敌普通战斗的种子；找不到时由调用方断言失败。
func _seed_with_two_enemy_opening() -> int:
	for candidate in range(1, 200):
		var route := RouteGenerator.generate(candidate)
		if RouteGenerator.node_at(route, 0, 0).get("type") != RouteGenerator.TYPE_COMBAT:
			continue
		if RunController.battle_wave_kinds(
			candidate, 0, 0, RouteGenerator.TYPE_COMBAT
		).size() == 2:
			return candidate
	return -1


func test_second_battle_reads_first_contract_marks_and_health() -> void:
	assert_bool(_run.select_node(0, 0)).is_true()
	var first := _run.get_current_room()
	first.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	assert_bool(first.get_player().take_damage(1, first.get_enemy().global_position)).is_true()
	_kill_enemy(first)
	assert_bool(await _wait_for_clear(first, _run.is_awaiting_contract)).is_true()
	assert_int(_run.get_run_state().health).is_equal(RunState.INITIAL_HEALTH - 1)
	var chosen: Dictionary = _run.get_offered_contracts()[0]
	assert_bool(_run.choose_contract(0)).is_true()

	assert_bool(_run.select_node(0, 1)).is_true()
	var second := _run.get_current_room()
	assert_object(second).is_not_same(first)
	var player := second.get_player()
	var multipliers := player.get_run_multipliers()
	assert_dict(multipliers).is_equal(RunBuild.multipliers(_contract_marks(chosen)))
	var changed := multipliers.values().filter(func(value: float) -> bool: return not is_equal_approx(value, 1.0))
	assert_int(changed.size()).is_greater_equal(1)
	assert_int(player.get_health()).is_equal(RunState.INITIAL_HEALTH - 1)

	second.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	_kill_enemy(second)
	assert_bool(await _wait_for_clear(second, _run.is_awaiting_contract)).is_true()
	assert_int(_run.get_offered_contracts().size()).is_equal(3)
	assert_str(_run.get_run_state().pending_reward_id()).is_equal("reward_1")
	assert_bool(_run.choose_contract(2)).is_true()
	assert_int(_run.get_run_state().reward_index).is_equal(2)
	assert_bool(_run.choose_contract(2)).is_false()
	assert_int(_run.get_run_state().reward_index).is_equal(2)


func test_menu_clicks_do_not_leak_into_battle() -> void:
	var room: BattleRoom = await _enter_and_win(0, 0)
	var player := room.get_player()
	var health := player.get_health()
	Input.action_press("attack_mouse")
	_push_click(Vector2(160, 172), true)
	for i in 12:
		await get_tree().physics_frame
		assert_bool(player.is_slashing()).is_false()
	assert_int(player.get_health()).is_equal(health)
	assert_bool(_run.is_awaiting_contract()).is_true()
	_push_click(Vector2(160, 172), false)

	_push_click(_contract_view().get_card_rect(0).get_global_rect().get_center(), true)
	assert_bool(_run.is_awaiting_contract()).is_false()
	assert_int(_run.get_run_state().reward_index).is_equal(1)
	assert_bool(_run.select_node(0, 1)).is_true()
	var next := _run.get_current_room().get_player()
	for i in 12:
		await get_tree().physics_frame
		assert_bool(next.is_slashing()).is_false()
	assert_int(next.get_health()).is_equal(health)
	_push_click(Vector2(160, 172), false)
	Input.action_release("attack_mouse")


func test_restart_resets_state_and_replays_the_same_contracts() -> void:
	var first_run := []
	await _enter_and_win(0, 0)
	first_run.append(_offered_ids())
	assert_bool(_run.choose_contract(1)).is_true()
	await _enter_and_win(0, 1)
	first_run.append(_offered_ids())
	var first_offset := _run.get_run_state().pity_offset_permille

	_run.start_run(SEED)
	_assert_initial_state(_run.get_run_state())
	assert_that(_run.get_current_room()).is_null()
	assert_bool(_run.is_awaiting_contract()).is_false()
	assert_bool(_contract_view().visible).is_false()
	assert_bool(_route_view().visible).is_true()
	assert_bool(_run.choose_contract(0)).is_false()

	var second_run := []
	await _enter_and_win(0, 0)
	second_run.append(_offered_ids())
	assert_bool(_run.choose_contract(1)).is_true()
	await _enter_and_win(0, 1)
	second_run.append(_offered_ids())
	assert_array(second_run).is_equal(first_run)
	assert_int(_run.get_run_state().pity_offset_permille).is_equal(first_offset)


func test_event_node_shows_choices_and_returns_to_map() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()

	assert_bool(_run.select_node(0, 2)).is_true()
	assert_that(_run.get_current_room()).is_null()
	assert_int(_run.get_node("RoomSlot").get_child_count()).is_zero()
	assert_bool(_run.is_awaiting_node_option()).is_true()
	var option_view := _run.get_event_view()
	var leave_button := option_view.get_choice_button(_run.get_run_state().event_choices().size() - 1)
	assert_bool(option_view.visible).is_true()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_str(leave_button.get_node("Label").text).contains("免费离开")
	assert_bool(_route_view().visible).is_false()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 2})
	assert_bool(_run.select_node(0, 3)).is_false()

	# 不再使用 45 tick 自动倒计时退出，等待 60 tick 仍停留在事件界面。
	await _ticks(60)
	assert_bool(_run.is_awaiting_node_option()).is_true()
	assert_bool(option_view.visible).is_true()

	var leave_center := leave_button.get_global_rect().get_center()
	_push_click(leave_center, true)
	_push_click(leave_center, false)
	assert_bool(_run.is_awaiting_node_option()).is_false()
	assert_bool(option_view.visible).is_false()
	assert_bool(_route_view().visible).is_true()
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_bool(_route_view().is_node_selectable(0, 3)).is_true()
	assert_bool(_route_view().is_node_playable(0, 3)).is_true()


func test_defeat_waits_for_explicit_button_then_restarts_with_the_same_seed() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_int(_run.get_run_state().currency).is_equal(111)
	assert_bool(_run.select_node(0, 1)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 1)
	# 本套件验证次数耗尽后的正常败北；先清空本场锁血次数（#44）。
	room.get_player().set_last_stand_charges(0)
	await get_tree().physics_frame
	var player := room.get_player()
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()
	assert_str(_run.get_message_text()).is_equal(_run.get_summary_text())
	assert_str(_run.get_message_text()).contains(RunController.DEFEAT_TEXT)
	assert_bool(_run.is_awaiting_contract()).is_false()

	var restart_btn := _run.get_node("Message/RestartSameSeedButton") as Control
	var change_btn := _run.get_node("Message/ChangeSeedButton") as Control
	assert_bool(restart_btn.visible).is_true()
	assert_bool(change_btn.visible).is_true()

	var key := InputEventKey.new()
	key.keycode = KEY_A
	key.pressed = true
	await _ticks(4)
	# 处于重开输入缓冲期内，按钮点击与激活键均不得立刻触发重开。
	_click_control(restart_btn)
	_push_key(KEY_ENTER)
	_push_key(KEY_SPACE)
	assert_bool(_run.is_awaiting_restart()).is_true()
	assert_str(_run.get_message_text()).is_equal(_run.get_summary_text())
	assert_str(_run.get_message_text()).contains(RunController.DEFEAT_TEXT)

	await _ticks(RunController.RESTART_GRACE_TICKS)
	assert_bool(_run.is_awaiting_restart()).is_true()
	# 非激活按键（如 A）不得触发重开。
	_run.get_viewport().push_input(key)
	assert_bool(_run.is_awaiting_restart()).is_true()

	_click_control(restart_btn)
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_that(_run.get_current_room()).is_null()
	assert_str(_run.get_message_text()).is_empty()
	assert_bool(_route_view().visible).is_true()
	_assert_initial_state(_run.get_run_state())
	assert_bool(_run.select_node(0, 0)).is_true()
	assert_int(_run.get_current_room().get_player().get_health()).is_equal(RunState.INITIAL_HEALTH)


func test_second_battle_ends_with_summary_merging_same_mark_id_and_restarts() -> void:
	# 种子 1 第 1 层为 [combat, combat, shop, elite, ...]，走完商店后在精英前进入结算。
	_run.start_run(1)
	assert_str(RouteGenerator.node_at(_run.get_route(), 0, 2)["type"]).is_equal(RouteGenerator.TYPE_SHOP)
	await _enter_and_win(0, 0)
	# 种子 1 首场提供 max_health_common (+10% / -3%)，次场提供 max_health_rare (+20% / -4%)。
	assert_str(_run.get_offered_contracts()[0]["id"]).is_equal("max_health_common")
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.is_awaiting_restart()).is_false()

	await _enter_and_win(0, 1)
	assert_str(_run.get_offered_contracts()[1]["id"]).is_equal("max_health_rare")
	assert_bool(_run.choose_contract(1)).is_true()
	assert_bool(_run.is_awaiting_restart()).is_false()

	# 同一印记 id 取绝对值更大者：+10% 被 +20% 覆盖，-3% 被 -4% 覆盖，不叠加。
	var merged_after_two := RunBuild.merge([], _run.get_run_state().selected_marks)
	var health_marks := merged_after_two.filter(
		func(mark: Dictionary) -> bool: return mark["id"] == "max_health_up"
	)
	assert_int(health_marks.size()).is_equal(1)
	assert_float(float(health_marks[0]["amount"])).is_equal_approx(0.2, 0.0001)
	var jump_marks := merged_after_two.filter(
		func(mark: Dictionary) -> bool: return mark["id"] == "jump_velocity_down"
	)
	assert_int(jump_marks.size()).is_equal(1)
	assert_float(float(jump_marks[0]["amount"])).is_equal_approx(-0.04, 0.0001)

	assert_bool(_run.select_node(0, 2)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()
	assert_int(_run.get_run_state().currency).is_equal(123)

	# 第 1 层精英与后续节点已开放，走完其余 3 层 24 节点后在通关终点验证合并印记与重开。
	var start_pos := _run.get_run_state().current_position()
	var start_linear := int(start_pos["floor_index"]) * RouteGenerator.NODES_PER_FLOOR + int(start_pos["node_index"]) + 1
	for linear in range(start_linear, RouteGenerator.FLOOR_COUNT * RouteGenerator.NODES_PER_FLOOR):
		var f := linear / RouteGenerator.NODES_PER_FLOOR
		var n := linear % RouteGenerator.NODES_PER_FLOOR
		var entry := RouteGenerator.node_at(_run.get_route(), f, n)
		var node_type: String = entry["type"]
		if node_type in [RouteGenerator.TYPE_COMBAT, RouteGenerator.TYPE_ELITE, RouteGenerator.TYPE_BOSS]:
			assert_bool(_run.select_node(f, n)).is_true()
			var battle_room := _run.get_current_room()
			assert_int(battle_room.get_player().get_max_health()).is_equal(
				_run.get_run_state().effective_max_health()
			)
			battle_room.parameters.edit("enemy.death_fade_ticks", 2)
			await get_tree().physics_frame
			assert_bool(await _clear_combat(battle_room, node_type, f)).is_true()
			if node_type == RouteGenerator.TYPE_BOSS and f < RouteGenerator.FLOOR_COUNT - 1:
				assert_bool(_run.continue_weapon_reselect()).is_true()
			elif node_type != RouteGenerator.TYPE_BOSS:
				assert_bool(_run.choose_contract(0)).is_true()
		else:
			assert_bool(_run.select_node(f, n)).is_true()
			assert_bool(_run.submit_node_option_leave()).is_true()

	assert_bool(_run.is_awaiting_restart()).is_true()
	var summary := _run.get_summary_text()
	assert_str(_run.get_message_text()).is_equal(summary)
	assert_str(summary).contains("本轮试玩结束")
	var final_state := _run.get_run_state()
	var final_marks := RunBuild.merge([], final_state.selected_marks)
	var final_max_marks := final_marks.filter(
		func(mark: Dictionary) -> bool: return mark["id"] == "max_health_up"
	)
	assert_int(final_max_marks.size()).is_equal(1)
	assert_str(summary).contains(ContractView.describe_mark(final_max_marks[0]))
	assert_str(summary).contains("生命：%d/%d" % [
		final_state.health, final_state.effective_max_health()
	])

	await _ticks(RunController.RESTART_GRACE_TICKS)
	var key := InputEventKey.new()
	key.keycode = KEY_A
	key.pressed = true
	_run.get_viewport().push_input(key)
	assert_bool(_run.is_awaiting_restart()).is_true()

	var restart_btn := _run.get_node("Message/RestartSameSeedButton") as Control
	_touch_control(restart_btn)
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_str(_run.get_message_text()).is_empty()
	assert_bool(_route_view().visible).is_true()
	var reset_state := _run.get_run_state()
	assert_int(reset_state.seed_value).is_equal(1)
	assert_int(reset_state.floor_index).is_equal(-1)
	assert_int(reset_state.node_index).is_equal(-1)
	assert_int(reset_state.health).is_equal(RunState.INITIAL_HEALTH)
	assert_int(reset_state.currency).is_equal(RunState.INITIAL_CURRENCY)
	assert_int(reset_state.elite_wins).is_zero()
	assert_int(reset_state.floors_cleared).is_zero()
	assert_array(reset_state.selected_marks).is_empty()
	assert_int(reset_state.reward_index).is_zero()
	assert_int(reset_state.pity_offset_permille).is_equal(RunState.INITIAL_PITY_OFFSET_PERMILLE)


func test_invalid_seed_submission_keeps_current_run_state_and_route_intact() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	var state := _run.get_run_state()
	var expected_snapshot := state.snapshot()
	var expected_route := _run.get_route().duplicate(true)
	var submit_btn := _route_view().get_node("SeedSubmit") as Control

	for bad in ["", "-5", "2147483648"]:
		_route_view().set_seed_text(bad)
		_click_control(submit_btn)
		assert_bool(_route_view().visible).is_true()
		assert_str(_route_view().get_hint_text()).is_not_empty()
		assert_dict(_run.get_run_state().snapshot()).is_equal(expected_snapshot)
		assert_array(_run.get_route()).is_equal(expected_route)

	_route_view().set_seed_text("42")
	_click_control(submit_btn)
	assert_int(_run.get_run_state().seed_value).is_equal(42)
	assert_int(_run.get_run_state().currency).is_equal(RunState.INITIAL_CURRENCY)
	assert_int(_run.get_run_state().floor_index).is_equal(-1)
	assert_int(_run.get_run_state().node_index).is_equal(-1)
	assert_array(_run.get_route()).is_equal(RouteGenerator.generate(42))


func test_return_to_seed_input_from_defeat_and_summary_allows_changing_seed() -> void:
	_run.start_run(1)
	await _complete_full_run()
	assert_bool(_run.is_awaiting_restart()).is_true()

	await _ticks(RunController.RESTART_GRACE_TICKS)
	var change_btn := _run.get_node("Message/ChangeSeedButton") as Control
	_touch_control(change_btn)
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_str(_run.get_message_text()).is_empty()
	assert_bool(_route_view().visible).is_true()
	assert_str(_route_view().get_seed_text()).is_equal("1")

	_route_view().set_seed_text("7")
	_click_control(_route_view().get_node("SeedSubmit") as Control)
	assert_int(_run.get_run_state().seed_value).is_equal(7)
	assert_int(_run.get_run_state().currency).is_equal(RunState.INITIAL_CURRENCY)
	assert_bool(_run.select_node(0, 0)).is_true()


func test_keyboard_focus_navigation_and_activation_on_defeat_and_summary() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 1)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 1)
	# 本套件验证次数耗尽后的正常败北；先清空本场锁血次数（#44）。
	room.get_player().set_last_stand_charges(0)
	await get_tree().physics_frame
	var player := room.get_player()
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()

	var restart_btn := _run.get_node("Message/RestartSameSeedButton") as ColorRect
	var change_btn := _run.get_node("Message/ChangeSeedButton") as ColorRect
	assert_bool(restart_btn.has_focus()).is_true()
	assert_object(restart_btn.color).is_equal(RunController.FOCUS_FRAME_COLOR)
	assert_object(change_btn.color).is_equal(RunController.NORMAL_FRAME_COLOR)

	# 宽限期内键盘激活与非激活按键均无效。
	_push_key(KEY_ENTER)
	_push_key(KEY_J)
	assert_bool(_run.is_awaiting_restart()).is_true()

	await _ticks(RunController.RESTART_GRACE_TICKS)
	# 非激活按键不触发重开。
	_push_key(KEY_J)
	assert_bool(_run.is_awaiting_restart()).is_true()

	# 键盘在「同种子重开」上按 Enter 触发同种子重开，货币归 99。
	_push_key(KEY_ENTER)
	assert_bool(_run.is_awaiting_restart()).is_false()
	_assert_initial_state(_run.get_run_state())

	# 再次走到结算页，用 Tab 导航到「返回改种子」并用 Space 激活。
	_run.start_run(1)
	await _complete_full_run()
	assert_bool(_run.is_awaiting_restart()).is_true()
	assert_bool(restart_btn.has_focus()).is_true()

	_push_key(KEY_TAB)
	assert_bool(change_btn.has_focus()).is_true()
	assert_object(change_btn.color).is_equal(RunController.FOCUS_FRAME_COLOR)
	assert_object(restart_btn.color).is_equal(RunController.NORMAL_FRAME_COLOR)

	await _ticks(RunController.RESTART_GRACE_TICKS)
	_push_key(KEY_SPACE)
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_str(_run.get_message_text()).is_empty()
	assert_bool(_route_view().visible).is_true()

	_route_view().set_seed_text("19")
	_click_control(_route_view().get_node("SeedSubmit") as Control)
	assert_int(_run.get_run_state().seed_value).is_equal(19)
	assert_int(_run.get_run_state().currency).is_equal(RunState.INITIAL_CURRENCY)
	assert_bool(_run.select_node(0, 0)).is_true()


func test_restart_clicks_do_not_leak_mouse_or_touch_into_next_battle() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 1)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 1)
	# 本套件验证次数耗尽后的正常败北；先清空本场锁血次数（#44）。
	room.get_player().set_last_stand_charges(0)
	await get_tree().physics_frame
	var player := room.get_player()
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()

	await _ticks(RunController.RESTART_GRACE_TICKS)
	var restart_btn := _run.get_node("Message/RestartSameSeedButton") as Control
	var btn_center := restart_btn.get_global_rect().get_center()
	Input.action_press("attack_mouse")
	_push_click(btn_center, true)
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_bool(_run.select_node(0, 0)).is_true()
	var next := _run.get_current_room().get_player()
	for i in 12:
		await get_tree().physics_frame
		assert_bool(next.is_slashing()).is_false()
	_push_click(btn_center, false)
	Input.action_release("attack_mouse")

	# 再验证直接触点按住重开按钮进入下一战，保留并释放旧触点均不误触攻击。
	next.set_last_stand_charges(0)
	assert_bool(next.take_damage(next.get_health(), _run.get_current_room().get_enemy().global_position)).is_true()
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()
	await _ticks(RunController.RESTART_GRACE_TICKS)
	_push_touch(btn_center, true, 0)
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_bool(_run.select_node(0, 0)).is_true()
	var next_touch := _run.get_current_room().get_player()
	for i in 12:
		await get_tree().physics_frame
		assert_bool(next_touch.is_slashing()).is_false()
	_push_touch(btn_center, false, 0)
	await get_tree().physics_frame
	assert_bool(next_touch.is_slashing()).is_false()


func _assert_label_font(label: Label, expected_font: FontFile, expected_size: int) -> void:
	assert_object(label).is_not_null()
	assert_object(label.get_theme_font("font")).is_same(expected_font)
	assert_int(label.get_theme_font_size("font_size")).is_equal(expected_size)


func test_ui_labels_use_pixel_fonts_at_native_sizes() -> void:
	var route := _route_view()
	_assert_label_font(route.get_node("Title") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(route.get_node("SeedLabel") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(route.get_node("SeedSubmit/Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(route.get_node("Hint") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(route.get_node("Nodes/Floor0") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	var node_rect := route.get_node_rect(0, 0)
	_assert_label_font(node_rect.get_node("Fill/Type") as Label, UiFont.FONT_8, UiFont.SIZE_SMALL)
	_assert_label_font(node_rect.get_node("Fill/Placeholder") as Label, UiFont.FONT_8, UiFont.SIZE_SMALL)

	var contract := _contract_view()
	_assert_label_font(contract.get_node("Title") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	var card := contract.get_card_rect(0)
	for part in ["Rarity", "Positive", "Negative"]:
		_assert_label_font(card.get_node("Fill/" + part) as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)

	var option_view := _node_option_view()
	_assert_label_font(option_view.get_node("Title") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(option_view.get_node("Status") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(option_view.get_node("Reason") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(option_view.get_primary_button().get_node("Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(option_view.get_leave_button().get_node("Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)

	var shop := _shop_view()
	_assert_label_font(shop.get_node("Title") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(shop.get_node("Status") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(shop.get_node("Reason") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(shop.get_node("PurifyPanel/Title") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(shop.get_leave_button().get_node("Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(shop.get_slot_rect(0).get_node("Fill/Name") as Label, UiFont.FONT_8, UiFont.SIZE_SMALL)
	_assert_label_font(shop.get_slot_rect(0).get_node("Fill/Detail") as Label, UiFont.FONT_8, UiFont.SIZE_SMALL)
	_assert_label_font(shop.get_slot_rect(0).get_node("Fill/State") as Label, UiFont.FONT_8, UiFont.SIZE_SMALL)

	var reselect_view := _weapon_reselect_view()
	_assert_label_font(reselect_view.get_node("Title") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(reselect_view.get_node("Body") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(reselect_view.get_node("Status") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(reselect_view.get_continue_button().get_node("Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)

	_assert_label_font(_run.get_node("Message/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(_run.get_node("Message/RestartSameSeedButton/Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(_run.get_node("Message/ChangeSeedButton/Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)


func test_shop_node_buys_refreshes_and_only_leaves_on_explicit_leave() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 2)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()

	assert_bool(_run.select_node(0, 3)).is_true()
	var shop_view := _shop_view()
	var state := _run.get_run_state()
	assert_bool(shop_view.visible).is_true()
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_str(shop_view.get_status_text()).contains("123")
	assert_int(shop_view.get_slot_rect(0).get_child_count()).is_greater(0)
	assert_int(state.shop_slots().size()).is_equal(6)

	var first_price := int(state.shop_slots()[0]["price"])
	_click_control(shop_view.get_slot_rect(0))
	# 双击已售槽位不会重复扣费，也不会离开商店。
	_click_control(shop_view.get_slot_rect(0))
	assert_int(state.currency).is_equal(123 - first_price)
	assert_bool(bool(state.shop_slots()[0]["sold"])).is_true()
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_bool(_run.is_awaiting_node_option()).is_true()
	assert_bool(state.is_node_settled()).is_false()
	assert_bool(shop_view.visible).is_true()
	assert_bool(_route_view().visible).is_false()

	_click_control(shop_view.get_refresh_button())
	assert_int(state.shop_refresh_count()).is_equal(1)
	assert_int(state.currency).is_equal(123 - first_price - ShopRules.refresh_cost())
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_bool(shop_view.is_refresh_enabled()).is_false()

	# 购买与刷新后仍驻留商店，当前节点未结算；只有显式离开才回到地图。
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_bool(state.is_node_settled()).is_false()
	assert_bool(shop_view.visible).is_true()
	assert_bool(_route_view().visible).is_false()

	var leave_center := shop_view.get_leave_button().get_global_rect().get_center()
	_push_click(leave_center, true)
	_push_click(leave_center, false)
	assert_bool(_run.is_awaiting_shop()).is_false()
	assert_bool(_run.is_awaiting_node_option()).is_false()
	assert_bool(shop_view.visible).is_false()
	assert_bool(_route_view().visible).is_true()
	assert_bool(state.is_node_settled()).is_true()
	assert_dict(state.current_position()).is_equal({"floor_index": 0, "node_index": 3})
	assert_bool(_route_view().is_node_selectable(0, 4)).is_true()
	assert_bool(_route_view().is_node_playable(0, 4)).is_true()

	# 离开后的同一位置点击与下一节点点击/触控都必须被输入隔离吞掉，不能穿透到 (0, 4)。
	var next_node_center := _route_view().get_node_rect(0, 4).get_global_rect().get_center()
	_push_click(leave_center, true)
	_push_click(leave_center, false)
	_push_click(next_node_center, true)
	_push_click(next_node_center, false)
	_push_touch(next_node_center, true)
	_push_touch(next_node_center, false)
	assert_dict(state.current_position()).is_equal({"floor_index": 0, "node_index": 3})
	assert_bool(_route_view().visible).is_true()
	assert_that(_run.get_current_room()).is_null()

	# 隔离期结束后，同一个触控点可以正常进入下一节点。
	await _ticks(RouteView.INPUT_GRACE_TICKS)
	_push_touch(next_node_center, true)
	_push_touch(next_node_center, false)
	assert_dict(state.current_position()).is_equal({"floor_index": 0, "node_index": 4})
	assert_bool(_route_view().visible).is_false()
	assert_object(_run.get_current_room()).is_not_null()

	# 余额不足时购买按钮不可用，点击不扣费也不提前离开商店。
	_run.start_run(SEED)
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 2)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()
	_run.get_run_state().currency = 0
	assert_bool(_run.select_node(0, 3)).is_true()
	var broke_view := _shop_view()
	_click_control(broke_view.get_slot_rect(0))
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_int(_run.get_run_state().currency).is_zero()
	_click_control(broke_view.get_leave_button())
	assert_bool(_run.is_awaiting_shop()).is_false()
	assert_int(_run.get_run_state().currency).is_zero()


func _reach_first_rest(buy_rest_any: bool = false) -> int:
	for node in RouteGenerator.NODES_PER_FLOOR:
		var type: String = RouteGenerator.node_at(_run.get_route(), 0, node)["type"]
		if type == RouteGenerator.TYPE_REST:
			return node
		if type in RunController.COMBAT_TYPES:
			await _enter_and_win(0, node)
			assert_bool(_run.choose_contract(0)).is_true()
		else:
			assert_bool(_run.select_node(0, node)).is_true()
			if type == RouteGenerator.TYPE_SHOP and buy_rest_any:
				var shop := _run.get_shop_view()
				var state := _run.get_run_state()
				var slot: Dictionary = state.shop_slots()[ShopInventory.BENEDICTION_SLOT]
				assert_str(slot["item_id"]).is_equal(RunState.BENEDICTION_REST_ANY)
				var currency_before := state.currency
				_click_control(shop.get_slot_rect(ShopInventory.BENEDICTION_SLOT))
				assert_int(state.currency).is_equal(currency_before - int(slot["price"]))
				assert_bool(state.has_benediction(RunState.BENEDICTION_REST_ANY)).is_true()
			assert_bool(_run.submit_node_option_leave()).is_true()
	return -1


func _seed_selling_rest_any() -> int:
	for seed in range(1, 100):
		var route := RouteGenerator.generate(seed)
		for node in RouteGenerator.NODES_PER_FLOOR:
			if RouteGenerator.node_at(route, 0, node)["type"] != RouteGenerator.TYPE_SHOP:
				continue
			var slots := ShopInventory.build_slots(seed, 0, node, 0, [], [])
			if slots[ShopInventory.BENEDICTION_SLOT]["item_id"] == RunState.BENEDICTION_REST_ANY:
				return seed
	return -1


func _set_rest_marks(contracts: Array[String]) -> void:
	var state := _run.get_run_state()
	state.positive_marks.clear()
	state.selected_marks.clear()
	state.negative_marks.clear()
	for contract: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		if contracts.has(contract["id"]):
			state.positive_marks.append(contract["mark"].duplicate(true))
			state.selected_marks.append(contract["mark"].duplicate(true))


func test_rest_without_benediction_heals_once_and_blocks_map_pointer_until_grace_ends() -> void:
	var rest_node := await _reach_first_rest()
	var state := _run.get_run_state()
	state.health = 1
	assert_bool(_run.select_node(0, rest_node)).is_true()
	var rest := _run.get_rest_view()
	assert_bool(rest.visible).is_true()
	assert_bool(_node_option_view().visible).is_false()
	assert_str(rest.get_node("Status").text).contains("1/%d" % state.effective_max_health())
	var heal := rest.get_node("Main/Heal") as Button
	_click_control(heal)
	assert_bool(_run.is_awaiting_rest()).is_false()
	assert_bool(rest.visible).is_false()
	assert_bool(_route_view().visible).is_true()
	assert_bool(state.is_node_settled()).is_true()
	assert_bool(_run.is_awaiting_node_option()).is_false()
	assert_int(state.health).is_equal(1 + RunState.rest_heal_amount(state.effective_max_health()))
	assert_bool(_run.submit_node_option_primary()).is_false()

	# 治疗点击回到地图后，同一瞬间的点击/触控不得穿透进入下一节点。
	var next_node := _route_view().get_node_rect(0, rest_node + 1)
	_touch_control(next_node)
	_click_control(next_node)
	assert_int(state.node_index).is_equal(rest_node)
	await _ticks(RouteView.INPUT_GRACE_TICKS + 1)
	_touch_control(next_node)
	assert_int(state.node_index).is_equal(rest_node + 1)


func test_rest_full_health_and_no_enhanceable_marks_show_reasons_and_focus_leave() -> void:
	var rest_node := await _reach_first_rest()
	_set_rest_marks(["max_health_epic"])
	var state := _run.get_run_state()
	state.health = state.effective_max_health()
	assert_bool(_run.select_node(0, rest_node)).is_true()
	var rest := _run.get_rest_view()
	assert_bool(rest.get_node("Main/Heal").disabled).is_true()
	assert_bool(rest.get_node("Main/Enhance").disabled).is_true()
	assert_str(rest.get_node("Main/Reason").text).contains("生命已满，无需恢复")
	assert_str(rest.get_node("Main/Reason").text).contains("无可强化正面印记")
	assert_bool(rest.get_node("Leave").has_focus()).is_true()
	assert_bool(_run.submit_node_option_primary()).is_false()
	_push_key(KEY_ENTER)
	_push_key(KEY_ENTER, false)
	assert_bool(_run.is_awaiting_rest()).is_false()


func test_rest_any_bought_in_shop_allows_heal_then_touch_enhance_and_leave() -> void:
	var seed := _seed_selling_rest_any()
	assert_int(seed).is_greater(0)
	_run.start_run(seed)
	var rest_node := await _reach_first_rest(true)
	_set_rest_marks([
		"move_speed_common", "float_fall_common", "sword_gait_common",
		"attack_range_common", "crit_chance_common",
	])
	var state := _run.get_run_state()
	state.health = 1
	assert_bool(_run.select_node(0, rest_node)).is_true()
	var rest := _run.get_rest_view()
	var heal := rest.get_node("Main/Heal") as Button
	var enhance := rest.get_node("Main/Enhance") as Button
	assert_bool(heal.has_focus()).is_true()
	_push_key(KEY_ENTER)
	_push_key(KEY_ENTER, false)
	assert_bool(rest.visible).is_true()
	assert_bool(heal.disabled).is_true()
	assert_bool(_run.submit_node_option_primary()).is_false()
	assert_int(state.health).is_equal(10)
	assert_bool(_run.select_node(0, rest_node + 1)).is_false()

	_click_control(enhance)
	var panel := rest.get_node("EnhancePanel") as Control
	assert_bool(panel.visible).is_true()
	_touch_control(panel.get_node("Next"))
	var first_row := panel.get_node("Rows/Mark1") as Button
	assert_str(first_row.text).contains("暴击概率 +5% -> 暴击概率 +10%")
	_push_key(KEY_ESCAPE)
	assert_bool(panel.visible).is_false()
	assert_bool(enhance.has_focus()).is_true()
	assert_bool(state.rest_enhance_used()).is_false()
	_click_control(enhance)
	var gravity_row := panel.get_node("Rows/Mark3") as Button
	assert_str(gravity_row.text).contains("下落重力 -8% -> 下落重力 -12%")
	_touch_control(gravity_row)
	assert_bool(panel.visible).is_false()
	assert_bool(rest.visible).is_true()
	assert_bool(enhance.disabled).is_true()
	assert_str(rest.get_node("Main/Reason").text).contains("本次已强化印记")
	assert_float(state.positive_marks[2]["amount"]).is_equal(-0.12)
	assert_bool(_run.submit_rest_enhance(2)).is_false()
	assert_bool(state.is_node_option_pending()).is_true()
	_touch_control(rest.get_node("Leave"))
	assert_bool(_run.is_awaiting_rest()).is_false()
	assert_bool(state.is_node_settled()).is_true()
	assert_bool(_route_view().visible).is_true()


func test_node_option_click_does_not_leak_attack_into_next_battle() -> void:
	# 寻找第 1 层 (0,1) 为事件、(0,2) 为战斗的种子。
	var target_seed := -1
	for candidate in range(1, 30):
		var route := RouteGenerator.generate(candidate)
		if RouteGenerator.node_at(route, 0, 1).get("type") == RouteGenerator.TYPE_EVENT \
				and RouteGenerator.node_at(route, 0, 2).get("type") == RouteGenerator.TYPE_COMBAT:
			target_seed = candidate
			break
	assert_int(target_seed).is_greater_equal(0)

	_run.start_run(target_seed)
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 1)).is_true()

	var option_view := _run.get_event_view()
	var leave_button := option_view.get_choice_button(_run.get_run_state().event_choices().size() - 1)
	Input.action_press("attack_mouse")
	var leave_center := leave_button.get_global_rect().get_center()
	_push_click(leave_center, true)
	_push_click(leave_center, false)
	assert_bool(_run.is_awaiting_node_option()).is_false()

	assert_bool(_run.select_node(0, 2)).is_true()
	var player := _run.get_current_room().get_player()
	for i in 12:
		await get_tree().physics_frame
		assert_bool(player.is_slashing()).is_false()
	Input.action_release("attack_mouse")


func test_double_click_leave_at_same_coordinates_does_not_bleed_into_next_map_node() -> void:
	# 种子 11 的事件 (0,2)「免费离开」按钮中心落在下一商店 (0,3) 地图矩形内。
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 2)).is_true()

	var option_view := _run.get_event_view()
	var leave_button := option_view.get_choice_button(_run.get_run_state().event_choices().size() - 1)
	var leave_center := _route_view().get_node_rect(0, 3).get_global_rect().get_center()
	assert_bool(leave_button.get_global_rect().has_point(leave_center)).is_true()
	assert_bool(_route_view().get_node_rect(0, 3).get_global_rect().has_point(leave_center)).is_true()

	_push_click(leave_center, true)
	_push_click(leave_center, false)
	assert_bool(_run.is_awaiting_node_option()).is_false()
	assert_bool(_route_view().visible).is_true()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 2})

	# 同一坐标快速二次点击不得穿到 (0, 3) 商店。
	await get_tree().physics_frame
	_push_click(leave_center, true)
	_push_click(leave_center, false)
	assert_bool(_run.is_awaiting_node_option()).is_false()
	assert_bool(_route_view().visible).is_true()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 2})

	# 经过短暂输入隔离后，系统双击/双击触屏标记仍应被丢弃，不得穿透到下一节点。
	await _ticks(RouteView.INPUT_GRACE_TICKS)
	var dbl_click := InputEventMouseButton.new()
	dbl_click.button_index = MOUSE_BUTTON_LEFT
	dbl_click.pressed = true
	dbl_click.double_click = true
	dbl_click.position = leave_center
	dbl_click.global_position = leave_center
	_run.get_viewport().push_input(dbl_click, true)
	assert_bool(_run.is_awaiting_node_option()).is_false()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 2})

	var dbl_tap := InputEventScreenTouch.new()
	dbl_tap.index = 0
	dbl_tap.pressed = true
	dbl_tap.double_tap = true
	dbl_tap.position = leave_center
	_run.get_viewport().push_input(dbl_tap, true)
	assert_bool(_run.is_awaiting_node_option()).is_false()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 2})

	# 正常单击可有意进入 (0, 3)。
	_push_click(leave_center, true)
	_push_click(leave_center, false)
	assert_bool(_run.is_awaiting_node_option()).is_true()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 3})


func test_full_three_floor_24_node_run_verifies_hp_currency_boss_reselect_and_variant() -> void:
	# 种子 11 第 2 层变体为 fantasy_beast 或 robot，保留标识且全 24 节点可通。
	var route := _run.get_route()
	assert_int(route.size()).is_equal(24)
	var floor_2_variant: String = RouteGenerator.node_at(route, 1, 0).get("variant", "")
	assert_bool(floor_2_variant in RouteGenerator.FLOOR_2_VARIANTS).is_true()

	var state := _run.get_run_state()
	var expected_currency := RunState.INITIAL_CURRENCY
	var expected_elites := 0
	var expected_floors := 0

	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var node_type: String = RouteGenerator.node_at(route, f, n)["type"]
			if node_type in [RouteGenerator.TYPE_COMBAT, RouteGenerator.TYPE_ELITE, RouteGenerator.TYPE_BOSS]:
				assert_bool(_run.select_node(f, n)).is_true()
				var room := _run.get_current_room()
				var expected_hp := 30
				if node_type == RouteGenerator.TYPE_ELITE:
					expected_hp = 50
				elif node_type == RouteGenerator.TYPE_BOSS:
					expected_hp = 90
				for enemy in room.get_enemies():
					assert_int(enemy.get_max_health()).is_equal(expected_hp)
				room.parameters.edit("enemy.death_fade_ticks", 2)
				await get_tree().physics_frame
				assert_bool(await _clear_combat(room, node_type, f)).is_true()

				if node_type == RouteGenerator.TYPE_BOSS:
					expected_currency += RunState.BOSS_CURRENCY_REWARD
					expected_floors += 1
					if f < RouteGenerator.FLOOR_COUNT - 1:
						assert_int(state.currency).is_equal(expected_currency)
						assert_int(state.floors_cleared).is_equal(expected_floors)
						assert_str(state.pending_reward_id()).is_empty()
						var reselect := _weapon_reselect_view()
						assert_bool(reselect.visible).is_true()
						assert_str(reselect.get_body_text()).contains("当前仅长剑可用")
						assert_str(reselect.get_continue_text()).is_equal("继续")
						# 未点击继续前不得推进到下一层。
						assert_bool(_run.select_node(f + 1, 0)).is_false()
						var continue_center := reselect.get_continue_button().get_global_rect().get_center()
						_push_click(continue_center, true)
						_push_click(continue_center, false)
						# 防重复提交。
						_push_click(continue_center, true)
						_push_click(continue_center, false)
						assert_bool(_run.is_awaiting_weapon_reselect()).is_false()
						assert_bool(reselect.visible).is_false()
						assert_bool(_route_view().visible).is_true()
						assert_object((_route_view().get_node_rect(f + 1, 0) as ColorRect).color).is_equal(RouteView.NEXT_NODE_COLOR)
					else:
						assert_bool(_run.is_awaiting_weapon_reselect()).is_false()
						assert_int(state.currency).is_equal(expected_currency)
						assert_int(state.floors_cleared).is_equal(3)
				else:
					expected_currency += RunState.ELITE_CURRENCY_REWARD if node_type == RouteGenerator.TYPE_ELITE else RunState.COMBAT_CURRENCY_REWARD
					if node_type == RouteGenerator.TYPE_ELITE:
						expected_elites += 1
					assert_int(state.currency).is_equal(expected_currency)
					assert_int(state.elite_wins).is_equal(expected_elites)
					assert_bool(_run.choose_contract(0)).is_true()
			else:
				assert_bool(_run.select_node(f, n)).is_true()
				assert_bool(_run.submit_node_option_leave()).is_true()

	assert_bool(state.is_run_completed()).is_true()
	assert_int(state.elite_wins).is_equal(3)
	assert_int(state.floors_cleared).is_equal(3)
	assert_str(_run.get_message_text()).contains("本轮试玩结束")


func test_defeat_in_elite_preserves_heavy_hit_stop_and_grants_no_rewards() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 2)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()
	assert_bool(_run.select_node(0, 3)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()

	# 种子 11 的 (0, 4) 为精英节点。
	assert_str(RouteGenerator.node_at(_run.get_route(), 0, 4)["type"]).is_equal(RouteGenerator.TYPE_ELITE)
	assert_bool(_run.select_node(0, 4)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 3)
	# 本套件验证次数耗尽后的正常败北；先清空本场锁血次数（#44）。
	room.get_player().set_last_stand_charges(0)
	await get_tree().physics_frame

	var state := _run.get_run_state()
	var currency_before := state.currency
	var player := room.get_player()
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	assert_int(room.get_hit_stop_remaining_ticks()).is_equal(3)
	await _ticks(2)
	assert_bool(room.is_combat_tick_frozen()).is_true()
	assert_bool(_run.is_awaiting_restart()).is_false()

	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()
	assert_str(_run.get_message_text()).is_equal(_run.get_summary_text())
	assert_str(_run.get_message_text()).contains(RunController.DEFEAT_TEXT)
	assert_int(state.currency).is_equal(currency_before)
	assert_int(state.elite_wins).is_zero()
	assert_int(state.floors_cleared).is_zero()
	assert_bool(_run.is_awaiting_contract()).is_false()
	assert_bool(_run.is_awaiting_weapon_reselect()).is_false()
	assert_str(state.pending_reward_id()).is_empty()


func test_rejected_node_option_unlocks_view_for_leave() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 2)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()

	assert_bool(_run.select_node(0, 3)).is_true()
	var shop_view := _shop_view()
	assert_bool(shop_view.visible).is_true()
	# 模拟界面显示后余额被外部扣减导致 RunState 拒绝购买，商店不得永久锁死。
	_run.get_run_state().currency = 0
	assert_bool(_run.submit_shop_purchase(0)).is_false()
	assert_bool(shop_view.is_locked()).is_false()
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_bool(_run.submit_shop_leave()).is_true()
	assert_bool(_run.is_awaiting_shop()).is_false()


func test_unified_victory_summary_shows_m_preview_and_frozen_split_timings() -> void:
	await _ticks(3)
	await _complete_full_run()
	assert_bool(_run.is_awaiting_restart()).is_true()
	var state := _run.get_run_state()
	var summary := _run.get_summary_text()
	assert_str(_run.get_message_text()).is_equal(summary)
	assert_str(summary).contains("本轮试玩结束")
	assert_str(summary).contains("通关胜利")
	assert_str(summary).contains("种子：%d" % SEED)
	assert_str(summary).contains("生命：%d/%d" % [state.health, state.effective_max_health()])
	assert_str(summary).contains("货币：%d" % state.currency)
	assert_str(summary).contains("M：%d" % state.meta_currency_preview())
	assert_str(summary).contains("本局计算值/预览")
	assert_str(summary).contains("未写入存档")
	assert_str(summary).contains("阶段1占位基线/取证")

	var frozen_timings := _run.get_timing_stats()
	assert_float(float(frozen_timings["total_seconds"])).is_greater(0.0)
	assert_float(float(frozen_timings["battle_seconds"])).is_greater(0.0)
	assert_float(float(frozen_timings["non_battle_seconds"])).is_greater(0.0)
	assert_float(float(frozen_timings["total_seconds"])).is_equal_approx(
		float(frozen_timings["battle_seconds"]) + float(frozen_timings["non_battle_seconds"]),
		0.001
	)

	await _ticks(10)
	assert_dict(_run.get_timing_stats()).is_equal(frozen_timings)


func test_defeat_after_shop_spend_shows_unified_summary_and_resets_timings_on_both_restarts() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 2)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()
	assert_bool(_run.select_node(0, 3)).is_true()
	assert_bool(_run.submit_shop_leave()).is_true()
	var expected_balance := RunState.INITIAL_CURRENCY + 2 * RunState.COMBAT_CURRENCY_REWARD

	assert_bool(_run.select_node(0, 4)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 1)
	# 本套件验证次数耗尽后的正常败北；先清空本场锁血次数（#44）。
	room.get_player().set_last_stand_charges(0)
	await get_tree().physics_frame
	var player := room.get_player()
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()

	var summary := _run.get_summary_text()
	assert_str(_run.get_message_text()).is_equal(summary)
	assert_str(summary).contains(RunController.DEFEAT_TEXT)
	assert_str(summary).contains("种子：%d" % SEED)
	assert_str(summary).contains("生命：0/%d" % RunState.INITIAL_HEALTH)
	assert_str(summary).contains("货币：%d" % expected_balance)
	assert_str(summary).contains("M：0")
	assert_str(summary).contains("本局计算值/预览")
	assert_str(summary).contains("未写入存档")
	assert_str(summary).contains("阶段1占位基线/取证")

	var frozen_timings := _run.get_timing_stats()
	await _ticks(RunController.RESTART_GRACE_TICKS)
	assert_dict(_run.get_timing_stats()).is_equal(frozen_timings)

	# 入口 1：同种子重开，计时与状态归零。
	assert_bool(_run.restart_same_seed()).is_true()
	var restarted_timings := _run.get_timing_stats()
	assert_float(float(restarted_timings["total_seconds"])).is_equal(0.0)
	assert_float(float(restarted_timings["battle_seconds"])).is_equal(0.0)
	assert_float(float(restarted_timings["non_battle_seconds"])).is_equal(0.0)
	_assert_initial_state(_run.get_run_state())

	# 入口 2：返回改种子开启新局，计时与状态归零。
	assert_bool(_run.select_node(0, 0)).is_true()
	room = _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 1)
	# 本套件验证次数耗尽后的正常败北；先清空本场锁血次数（#44）。
	room.get_player().set_last_stand_charges(0)
	await get_tree().physics_frame
	player = room.get_player()
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()
	await _ticks(RunController.RESTART_GRACE_TICKS)
	assert_bool(_run.return_to_seed_input()).is_true()
	_route_view().set_seed_text("29")
	_click_control(_route_view().get_node("SeedSubmit") as Control)
	var new_seed_timings := _run.get_timing_stats()
	assert_float(float(new_seed_timings["total_seconds"])).is_equal(0.0)
	assert_float(float(new_seed_timings["battle_seconds"])).is_equal(0.0)
	assert_float(float(new_seed_timings["non_battle_seconds"])).is_equal(0.0)
	assert_int(_run.get_run_state().seed_value).is_equal(29)
	assert_int(_run.get_run_state().currency).is_equal(RunState.INITIAL_CURRENCY)


func _walk_deterministic_24_node_run(damage_first_combat: bool) -> Dictionary:
	var route := _run.get_route().duplicate(true)
	var offers: Array = []
	var healed_at_rest := false
	var took_first_combat_damage := false

	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var node_type: String = RouteGenerator.node_at(route, f, n)["type"]
			assert_bool(_run.select_node(f, n)).is_true()
			if node_type in RunController.COMBAT_TYPES:
				var room := _run.get_current_room()
				room.parameters.edit("enemy.death_fade_ticks", 2)
				await get_tree().physics_frame
				if damage_first_combat and not took_first_combat_damage:
					var player := room.get_player()
					assert_bool(player.take_damage(1, room.get_enemy().global_position)).is_true()
					took_first_combat_damage = true
					await _ticks(2)
				assert_bool(await _clear_combat(room, node_type, f)).is_true()
				if node_type == RouteGenerator.TYPE_BOSS and f < RouteGenerator.FLOOR_COUNT - 1:
					assert_bool(_run.continue_weapon_reselect()).is_true()
				elif node_type != RouteGenerator.TYPE_BOSS:
					offers.append(_offered_ids())
					assert_bool(_run.choose_contract((f + n) % 3)).is_true()
			elif node_type == RouteGenerator.TYPE_SHOP:
				assert_bool(_run.submit_shop_leave()).is_true()
			elif node_type == RouteGenerator.TYPE_REST:
				var max_health := _run.get_run_state().effective_max_health()
				if _run.get_run_state().health < max_health:
					var hp_before := _run.get_run_state().health
					assert_bool(_run.submit_node_option_primary()).is_true()
					assert_int(_run.get_run_state().health).is_equal(mini(
						max_health,
						hp_before + RunState.rest_heal_amount(max_health)
					))
					healed_at_rest = true
				else:
					assert_bool(_run.submit_node_option_leave()).is_true()
			else:
				assert_bool(_run.submit_node_option_leave()).is_true()

	return {
		"route": route,
		"offers": offers,
		"healed_at_rest": healed_at_rest,
		"currency": _run.get_run_state().currency,
		"health": _run.get_run_state().health,
		"m": _run.get_run_state().meta_currency_preview(),
	}


func test_same_seed_full_run_replays_route_variant_and_contracts_and_rest_heals_damaged() -> void:
	_route_view().set_seed_text("42")
	_click_control(_route_view().get_node("SeedSubmit") as Control)
	assert_int(_run.get_run_state().seed_value).is_equal(42)

	var first := await _walk_deterministic_24_node_run(true)
	assert_bool(first["healed_at_rest"]).is_true()
	assert_int(first["offers"].size()).is_equal(9)
	assert_bool(_run.is_awaiting_restart()).is_true()
	await _ticks(RunController.RESTART_GRACE_TICKS)

	_click_control(_run.get_node("Message/RestartSameSeedButton") as Control)
	var reset_state := _run.get_run_state()
	assert_int(reset_state.seed_value).is_equal(42)
	assert_int(reset_state.currency).is_equal(RunState.INITIAL_CURRENCY)
	assert_int(reset_state.health).is_equal(RunState.INITIAL_HEALTH)
	assert_array(reset_state.selected_marks).is_empty()
	assert_int(reset_state.pity_offset_permille).is_equal(RunState.INITIAL_PITY_OFFSET_PERMILLE)
	assert_int(reset_state.elite_wins).is_zero()
	assert_int(reset_state.floors_cleared).is_zero()

	var second := await _walk_deterministic_24_node_run(true)
	assert_array(second["route"]).is_equal(first["route"])
	assert_array(second["offers"]).is_equal(first["offers"])
	assert_int(second["currency"]).is_equal(first["currency"])
	assert_int(second["health"]).is_equal(first["health"])
	assert_int(second["m"]).is_equal(first["m"])
