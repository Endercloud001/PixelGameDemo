extends GdUnitTestSuite

## 真实 run.tscn 的商店驻留交互接缝：购买、净化面板、刷新、离开、键鼠/触屏与触点隔离。

const RUN_SCENE := "res://scenes/run/run.tscn"
## 种子 1 第 1 层为 [combat, combat, shop, elite, ...]，进店前只需打两场战斗。
const SEED := 1
const MAX_WAIT_TICKS := 240

var _run: RunController


func before_test() -> void:
	_run = scene_runner(RUN_SCENE).scene() as RunController
	_run.start_run(SEED)


func after_test() -> void:
	Input.action_release("attack_mouse")
	_run = null


func _wait_until(condition: Callable) -> bool:
	for i in MAX_WAIT_TICKS:
		if condition.call():
			return true
		await get_tree().physics_frame
	return condition.call()


func _kill_enemy(room: BattleRoom) -> void:
	# 首层普通战斗可能同场 1–2 只敌人；全部击杀后房间才会判定胜利。
	for enemy in room.get_enemies():
		enemy.notify_contact_landed()
		enemy.take_damage(enemy.get_max_health(), room.get_player().position)


func _enter_and_win(floor_index: int, node_index: int) -> void:
	assert_bool(_run.select_node(floor_index, node_index)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	_kill_enemy(room)
	assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
	assert_bool(_run.choose_contract(0)).is_true()


func _enter_shop() -> ShopView:
	await _enter_and_win(0, 0)
	await _enter_and_win(0, 1)
	assert_bool(_run.select_node(0, 2)).is_true()
	assert_bool(_run.is_awaiting_shop()).is_true()
	return _run.get_shop_view()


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


func _push_key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	_run.get_viewport().push_input(event, true)


func _click_control(control: Control) -> void:
	var center := control.get_global_rect().get_center()
	_push_click(center, true)
	_push_click(center, false)


func _touch_control(control: Control) -> void:
	var center := control.get_global_rect().get_center()
	_push_touch(center, true)
	_push_touch(center, false)


func _negative() -> Dictionary:
	return {
		"id": "jump_velocity_down",
		"kind": "general",
		"effect": "player.jump_speed",
		"amount": -0.04,
		"source_contract_id": "max_health_common",
	}


func test_shop_purify_panel_removes_only_the_chosen_negative_and_stays_resident() -> void:
	var shop := await _enter_shop()
	var state := _run.get_run_state()
	var positive := {
		"id": "max_health_up",
		"kind": "general",
		"effect": "player.max_health",
		"amount": 0.2,
		"source_contract_id": "max_health_rare",
	}
	state.positive_marks = [positive]
	state.negative_marks = [_negative()]
	state.selected_marks = [positive, _negative()]
	shop.refresh_view()
	assert_bool(shop.is_purify_enabled()).is_true()
	var currency_before := state.currency

	_click_control(shop.get_purify_button())
	assert_bool(shop.is_panel_open()).is_true()
	assert_bool(shop.visible).is_true()
	var rows := shop.get_node("PurifyPanel/Rows").get_children()
	assert_int(rows.size()).is_equal(1)
	_click_control(rows[0] as Control)

	assert_array(state.negative_marks).is_empty()
	assert_int(state.positive_marks.size()).is_equal(1)
	assert_int(state.selected_marks.size()).is_equal(1)
	assert_int(state.currency).is_equal(currency_before - 25)
	assert_bool(shop.is_panel_open()).is_false()
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_bool(state.is_node_settled()).is_false()
	assert_bool(shop.visible).is_true()

	_click_control(shop.get_leave_button())
	assert_bool(_run.is_awaiting_shop()).is_false()
	assert_bool(shop.visible).is_false()
	assert_bool(state.is_node_settled()).is_true()


func test_shop_purify_panel_pages_through_large_negative_lists() -> void:
	var shop := await _enter_shop()
	var state := _run.get_run_state()
	var negatives: Array = []
	for index in 13:
		var negative := _negative()
		negative["id"] = "negative_%d" % index
		negatives.append(negative)
	state.negative_marks = negatives.duplicate(true)
	state.selected_marks = negatives.duplicate(true)
	shop.refresh_view()

	_click_control(shop.get_purify_button())
	assert_bool(shop.is_panel_open()).is_true()
	var rows := shop.get_node("PurifyPanel/Rows").get_children()
	assert_int(rows.size()).is_equal(12)
	var page_button := shop.get_node("PurifyPanel/PageButton") as Control
	assert_bool(page_button.visible).is_true()
	_click_control(page_button)
	var second_page_rows := shop.get_node("PurifyPanel/Rows").get_children()
	assert_int(second_page_rows.size()).is_equal(1)
	assert_str(shop.get_node("PurifyPanel/Title").text).contains("2/2")
	_click_control(second_page_rows[0] as Control)
	assert_int(state.negative_marks.size()).is_equal(12)
	assert_str(state.negative_marks[-1]["id"]).is_equal("negative_11")
	assert_bool(_run.is_awaiting_shop()).is_true()
	_click_control(shop.get_leave_button())
	assert_bool(_run.is_awaiting_shop()).is_false()


func test_shop_purify_panel_keyboard_reaches_page_button_and_13th_negative() -> void:
	var shop := await _enter_shop()
	var state := _run.get_run_state()
	var negatives: Array = []
	for index in 13:
		var negative := _negative()
		negative["id"] = "negative_%d" % index
		negatives.append(negative)
	state.negative_marks = negatives.duplicate(true)
	state.selected_marks = negatives.duplicate(true)
	shop.refresh_view()

	_click_control(shop.get_purify_button())
	assert_bool(shop.is_panel_open()).is_true()
	var page_button := shop.get_node("PurifyPanel/PageButton") as ColorRect
	assert_bool(page_button.visible).is_true()
	# 12 个第一页行之后是翻页按钮；方向键可把焦点移到它并高亮。
	for index in 12:
		_push_key(KEY_RIGHT)
	assert_object(page_button.color).is_equal(ShopView.FOCUS_COLOR)
	_push_key(KEY_ENTER)
	var second_page_rows := shop.get_node("PurifyPanel/Rows").get_children()
	assert_int(second_page_rows.size()).is_equal(1)
	assert_str(shop.get_node("PurifyPanel/Title").text).contains("2/2")
	_push_key(KEY_ENTER)
	assert_int(state.negative_marks.size()).is_equal(12)
	assert_str(state.negative_marks[-1]["id"]).is_equal("negative_11")
	assert_bool(_run.is_awaiting_shop()).is_true()
	_click_control(shop.get_leave_button())
	assert_bool(_run.is_awaiting_shop()).is_false()


func test_shop_refresh_with_four_of_five_benedictions_shows_temporarily_missing() -> void:
	var shop := await _enter_shop()
	var state := _run.get_run_state()
	var ids := ShopItems.benediction_ids()
	state.owned_benedictions.assign(ids.slice(0, 4))
	var remaining := ShopItems.find_benediction(ids[4])
	var slots := state.shop_slots()
	slots[5] = {
		"category": ShopInventory.CATEGORY_BENEDICTION,
		"item_id": ids[4],
		"base_price": 85,
		"price": 85,
		"sold": false,
		"item": remaining.duplicate(true),
	}
	state.shop_state["slots"] = slots
	shop.refresh_view()
	assert_bool(state.all_benedictions_owned()).is_false()
	assert_bool(shop.is_refresh_enabled()).is_true()

	_click_control(shop.get_refresh_button())
	assert_int(state.shop_refresh_count()).is_equal(1)
	assert_bool(state.shop_slots()[5] == null).is_true()
	assert_str(shop.get_slot_text(5, "Detail")).is_equal("暂缺")
	assert_str(shop.get_reason_text()).contains("本期暂缺")
	assert_bool(shop.get_slot_text(5, "Detail").contains("已集齐")).is_false()
	assert_bool(shop.get_reason_text().contains("已集齐")).is_false()
	_click_control(shop.get_leave_button())
	assert_bool(_run.is_awaiting_shop()).is_false()


func test_shop_ui_marks_covered_contracts_and_empty_benediction_slot() -> void:
	var shop := await _enter_shop()
	var state := _run.get_run_state()
	var contract: Dictionary = state.shop_slots()[0]["contract"]
	state.positive_marks = [{
		"id": contract["mark"]["id"],
		"kind": contract["mark"]["kind"],
		"effect": contract["mark"]["effect"],
		"amount": contract["mark"]["amount"],
	}]
	shop.refresh_view()
	assert_str(shop.get_slot_text(0, "State")).contains("数值不变")

	state.owned_benedictions.assign(ShopItems.benediction_ids())
	var slots := state.shop_slots()
	slots[5] = null
	state.shop_state["slots"] = slots
	shop.refresh_view()
	assert_str(shop.get_slot_text(5, "Detail")).contains("已集齐")
	assert_str(shop.get_reason_text()).contains("赐福已集齐")

	_click_control(shop.get_leave_button())
	assert_bool(_run.is_awaiting_shop()).is_false()


func test_shop_leave_touch_is_isolated_from_the_next_map_click() -> void:
	var shop := await _enter_shop()
	var state := _run.get_run_state()
	var slot := shop.get_slot_rect(0)
	_touch_control(slot)
	assert_bool(bool(state.shop_slots()[0]["sold"])).is_true()
	assert_bool(_run.is_awaiting_shop()).is_true()

	var leave_center := shop.get_leave_button().get_global_rect().get_center()
	_push_touch(leave_center, true)
	_push_touch(leave_center, false)
	assert_bool(_run.is_awaiting_shop()).is_false()
	assert_bool(_run.get_node("RouteView").visible).is_true()
	var position_after_leave := state.current_position()
	# 同一坐标的快速二次点击被 RouteView 的宽限帧吞掉，不得进入下一节点。
	_push_click(leave_center, true)
	_push_click(leave_center, false)
	assert_bool(_run.is_awaiting_shop()).is_false()
	assert_dict(state.current_position()).is_equal(position_after_leave)


func test_shop_keyboard_shortcut_buys_a_slot() -> void:
	var shop := await _enter_shop()
	var state := _run.get_run_state()
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)
	var key := InputEventKey.new()
	key.keycode = KEY_1
	key.pressed = true
	_run.get_viewport().push_input(key)
	assert_bool(bool(state.shop_slots()[0]["sold"])).is_true()
	assert_int(changes[0]).is_equal(1)
	assert_bool(_run.is_awaiting_shop()).is_true()
	_click_control(shop.get_leave_button())
	assert_bool(_run.is_awaiting_shop()).is_false()


func test_controller_injects_shop_buffs_and_bounty_into_the_next_battle() -> void:
	var shop := await _enter_shop()
	var state := _run.get_run_state()
	state.active_supplements.append({
		"id": "supplement_attack_next",
		"effect": "next_attack_damage",
		"amount": 0.2,
		"scope": "next_battle",
	})
	_click_control(shop.get_leave_button())
	assert_bool(_run.is_awaiting_shop()).is_false()

	assert_bool(state.grant_benediction(RunState.BENEDICTION_BATTLE_BOUNTY)).is_true()
	assert_bool(state.grant_benediction(RunState.BENEDICTION_OPENING_SURGE)).is_true()
	var currency_before := state.currency
	assert_bool(_run.select_node(0, 3)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()
	assert_bool(_run.select_node(0, 4)).is_true()
	var room := _run.get_current_room()
	var player := room.get_player()
	assert_float(float(player.get_battle_supplement_bonuses()["attack_damage"]))\
		.is_equal_approx(0.2, 0.0001)
	assert_bool(player.has_benediction(RunState.BENEDICTION_BATTLE_BOUNTY)).is_true()
	assert_float(player.get_opening_guard_damage_multiplier()).is_equal_approx(0.5, 0.0001)

	room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	_kill_enemy(room)
	assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
	assert_int(state.currency).is_equal(
		currency_before + RunState.ELITE_CURRENCY_REWARD + 5
	)
	assert_array(state.active_supplements).is_empty()
	assert_bool(_run.choose_contract(0)).is_true()
