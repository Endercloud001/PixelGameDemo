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


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _wait_until(condition: Callable) -> bool:
	for i in MAX_WAIT_TICKS:
		if condition.call():
			return true
		await get_tree().physics_frame
	return condition.call()


func _kill_enemy(room: BattleRoom) -> void:
	var enemy := room.get_enemy()
	enemy.notify_contact_landed()
	enemy.take_damage(enemy.get_max_health(), room.get_player().position)


func _enter_and_win(floor_index: int, node_index: int) -> BattleRoom:
	assert_bool(_run.select_node(floor_index, node_index)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	_kill_enemy(room)
	assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
	return room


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

	assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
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


func test_second_battle_reads_first_contract_marks_and_health() -> void:
	assert_bool(_run.select_node(0, 0)).is_true()
	var first := _run.get_current_room()
	first.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	assert_bool(first.get_player().take_damage(1, first.get_enemy().global_position)).is_true()
	_kill_enemy(first)
	assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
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
	assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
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


func test_event_node_shows_placeholder_and_returns_to_map() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()

	assert_bool(_run.select_node(0, 2)).is_true()
	assert_that(_run.get_current_room()).is_null()
	assert_int(_run.get_node("RoomSlot").get_child_count()).is_zero()
	assert_str(_run.get_message_text()).is_equal(RunController.EVENT_TEXT)
	assert_bool(_route_view().visible).is_false()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 2})
	assert_bool(_run.select_node(0, 3)).is_false()

	# 种子 11 在事件节点 (0,2) 之后是商店 (0,3)，返回地图触发本轮试玩结算。
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()
	assert_bool(_route_view().visible).is_false()
	assert_str(_run.get_message_text()).is_equal(_run.get_summary_text())
	assert_str(_run.get_message_text()).contains(RunController.SUMMARY_TITLE)
	assert_that(_run.get_current_room()).is_null()
	assert_bool(_route_view().is_node_selectable(0, 3)).is_true()
	assert_bool(_route_view().is_node_playable(0, 3)).is_false()
	assert_bool(_run.select_node(0, 3)).is_false()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 2})


func test_defeat_waits_for_explicit_button_then_restarts_with_the_same_seed() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_int(_run.get_run_state().currency).is_equal(111)
	assert_bool(_run.select_node(0, 1)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 1)
	await get_tree().physics_frame
	var player := room.get_player()
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()
	assert_str(_run.get_message_text()).is_equal(RunController.DEFEAT_TEXT)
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
	assert_str(_run.get_message_text()).is_equal(RunController.DEFEAT_TEXT)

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
	# 种子 1 第 1 层为 [combat, combat, shop, ...]，第二场后直接进入结算。
	_run.start_run(1)
	assert_str(RouteGenerator.node_at(_run.get_route(), 0, 2)["type"]).is_equal(RouteGenerator.TYPE_SHOP)
	await _enter_and_win(0, 0)
	# 种子 1 首场提供 float_fall_common (-8% / -4%)，次场提供 float_fall_rare (-12% / -5%)。
	assert_str(_run.get_offered_contracts()[1]["id"]).is_equal("float_fall_common")
	assert_bool(_run.choose_contract(1)).is_true()
	assert_bool(_run.is_awaiting_restart()).is_false()

	await _enter_and_win(0, 1)
	assert_str(_run.get_offered_contracts()[0]["id"]).is_equal("float_fall_rare")
	assert_bool(_run.choose_contract(0)).is_true()

	assert_bool(_run.is_awaiting_restart()).is_true()
	var summary := _run.get_summary_text()
	assert_str(_run.get_message_text()).is_equal(summary)
	assert_str(summary).contains("本轮试玩结束")
	assert_str(summary).contains("下落重力 -12%")
	assert_str(summary).not_contains("下落重力 -8%")
	assert_str(summary).contains("移动速度 -5%")
	assert_str(summary).not_contains("移动速度 -4%")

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
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()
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
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await _enter_and_win(0, 1)
	assert_bool(_run.choose_contract(0)).is_true()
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

	_assert_label_font(_run.get_node("Message/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(_run.get_node("Message/RestartSameSeedButton/Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
	_assert_label_font(_run.get_node("Message/ChangeSeedButton/Fill/Label") as Label, UiFont.FONT_10, UiFont.SIZE_NORMAL)
