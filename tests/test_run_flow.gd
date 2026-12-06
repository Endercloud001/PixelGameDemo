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


func _assert_initial_state(state: RunState) -> void:
	assert_int(state.seed_value).is_equal(SEED)
	assert_int(state.floor_index).is_equal(-1)
	assert_int(state.node_index).is_equal(-1)
	assert_int(state.health).is_equal(RunState.INITIAL_HEALTH)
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

	assert_bool(await _wait_until(func() -> bool: return _route_view().visible)).is_true()
	assert_str(_run.get_message_text()).is_empty()
	assert_that(_run.get_current_room()).is_null()
	assert_bool(_route_view().is_node_selectable(0, 3)).is_true()
	assert_bool(_route_view().is_node_playable(0, 3)).is_false()
	assert_bool(_run.select_node(0, 3)).is_false()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 2})


func test_defeat_waits_for_input_then_restarts_with_the_same_seed() -> void:
	await _enter_and_win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.select_node(0, 1)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 1)
	await get_tree().physics_frame
	var player := room.get_player()
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	assert_bool(await _wait_until(_run.is_awaiting_restart)).is_true()
	assert_str(_run.get_message_text()).is_equal(RunController.DEFEAT_TEXT)
	assert_bool(_run.is_awaiting_contract()).is_false()
	await _ticks(4)
	assert_bool(_run.is_awaiting_restart()).is_true()

	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	_run.get_viewport().push_input(key)
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_that(_run.get_current_room()).is_null()
	assert_str(_run.get_message_text()).is_empty()
	assert_bool(_route_view().visible).is_true()
	_assert_initial_state(_run.get_run_state())
	assert_bool(_run.select_node(0, 0)).is_true()
	assert_int(_run.get_current_room().get_player().get_health()).is_equal(RunState.INITIAL_HEALTH)
