extends GdUnitTestSuite

const RunSceneFixture = preload("res://tests/support/run_scene_fixture.gd")

var _run: RunController


func before_test() -> void:
	_run = scene_runner(auto_free(RunSceneFixture.instantiate())).scene() as RunController


func after_test() -> void:
	_run = null


func _find_early_event(event_id: String) -> Vector2i:
	var pool := EventCatalog.events().filter(func(entry: Dictionary) -> bool:
		return EventCatalog.in_pool(entry, 1, RunContent.opening())
	)
	for seed_value in range(1, 600):
		var route := RouteGenerator.generate(seed_value)
		for node_index in 3:
			if RouteGenerator.node_at(route, 0, node_index)["type"] != RouteGenerator.TYPE_EVENT:
				continue
			var event := EventCatalog.pick_weighted(pool, hash("%d:event:0:%d" % [seed_value, node_index]))
			if event["id"] == event_id:
				return Vector2i(seed_value, node_index)
			break
	return Vector2i(-1, -1)


func _enter_event(event_id: String, hp: int) -> EventView:
	var target := _find_early_event(event_id)
	assert_int(target.x).is_greater(0)
	_run.start_run(target.x)
	for index in target.y:
		assert_bool(_run.select_node(0, index)).is_true()
		if _run.is_awaiting_shop():
			assert_bool(_run.submit_shop_leave()).is_true()
			continue
		var room := _run.get_current_room()
		room.parameters.edit("enemy.death_fade_ticks", 2)
		await get_tree().physics_frame
		for enemy in room.get_enemies():
			enemy.notify_contact_landed()
			enemy.take_damage(enemy.get_max_health(), room.get_player().position)
		for tick in 240:
			if _run.is_awaiting_contract():
				break
			await get_tree().physics_frame
		assert_bool(_run.choose_contract(0)).is_true()
	_run.get_run_state().health = hp
	assert_bool(_run.select_node(0, target.y)).is_true()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.get_node("NodeOptionView").visible).is_false()
	assert_str(_run.get_run_state().current_event()["id"]).is_equal(event_id)
	return _run.get_event_view()


func _key(keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		_run.get_viewport().push_input(event, true)


func _touch(target: Control) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.pressed = pressed
		event.position = target.get_global_rect().get_center()
		_run.get_viewport().push_input(event, true)


func _click(target: Control) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = target.get_global_rect().get_center()
		event.global_position = event.position
		_run.get_viewport().push_input(event, true)


func _ticks(count: int) -> void:
	for index in count:
		await get_tree().physics_frame


func test_event_settles_multiple_resources_and_keyboard_returns_after_receipt() -> void:
	var view := await _enter_event("night_watch", 14)
	var state := _run.get_run_state()
	var before_currency := state.currency
	_key(KEY_DOWN)
	assert_str(view.get_choice_button(1).get_node("Label").text).contains("> ")
	_key(KEY_UP)
	_key(KEY_ENTER)
	assert_int(state.health).is_equal(8)
	assert_int(state.currency).is_equal(before_currency - 4 + 7)
	assert_int(state.event_income_total).is_equal(7)
	assert_bool(view.get_node("Result").visible).is_true()
	assert_str(view.get_node("Result/Text").text).contains("货币支出 4，获得 7")
	assert_str(view.get_node("Screen/Status").text).contains("货币 %d" % state.currency)
	assert_bool(_run.submit_event_choice(0)).is_false()
	await _ticks(EventView.PANEL_GRACE_TICKS + 1)
	_key(KEY_ENTER)
	assert_bool(_run.is_awaiting_event()).is_false()
	assert_bool(_run.get_node("RouteView").visible).is_true()


func test_lethal_touch_confirmation_cancels_then_defeats_without_consuming_lock_and_can_restart() -> void:
	var view := await _enter_event("blood_scale", 12)
	var state := _run.get_run_state()
	var seed_value := state.seed_value
	var before_currency := state.currency
	var button := view.get_choice_button(0)
	var leave := view.get_choice_button(view.get_choice_count() - 1)
	assert_str(button.get_node("Label").text).contains("致死")
	assert_bool(view.get_choice_text_color(0) == view.get_cost_tone_color()).is_true()
	assert_bool(leave.color == view.get_card_color()).is_true()
	_touch(button)
	assert_bool(view.is_confirming_lethal()).is_true()
	assert_int(state.health).is_equal(12)
	assert_str(view.get_node("Modal/Warning").text).contains("此操作将直接致死，不触发锁血保护")
	_click(view.get_node("Modal/Confirm"))
	assert_bool(view.is_confirming_lethal()).is_true()
	assert_int(state.health).is_equal(12)
	await _ticks(EventView.PANEL_GRACE_TICKS + 1)
	_touch(view.get_node("Modal/Cancel"))
	assert_bool(view.is_confirming_lethal()).is_false()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(state.is_node_settled()).is_false()
	assert_int(state.health).is_equal(12)
	assert_int(state.currency).is_equal(before_currency)

	await _ticks(EventView.PANEL_GRACE_TICKS + 1)
	_click(button)
	await _ticks(EventView.PANEL_GRACE_TICKS + 1)
	_touch(view.get_node("Modal/Confirm"))
	assert_bool(_run.is_awaiting_event()).is_false()
	assert_bool(_run.is_awaiting_node_option()).is_false()
	assert_bool(_run.is_awaiting_restart()).is_true()
	assert_str(_run.get_message_text()).contains(RunController.DEFEAT_TEXT)
	assert_int(state.health).is_zero()
	assert_int(state.last_stand_charges).is_equal(1)
	assert_int(state.currency).is_equal(before_currency)
	assert_bool(_run.restart_same_seed()).is_false()
	assert_bool(_run.return_to_title()).is_false()

	await _ticks(RunController.RESTART_GRACE_TICKS + 1)
	assert_bool(_run.restart_same_seed()).is_true()
	assert_int(_run.get_run_state().seed_value).is_equal(seed_value)
	assert_array(_run.get_run_state().seen_event_ids).is_empty()

	await _enter_event("blood_scale", 12)
	assert_bool(_run.submit_event_choice(0)).is_true()
	assert_bool(_run.confirm_event_lethal()).is_true()
	await _ticks(RunController.RESTART_GRACE_TICKS + 1)
	assert_bool(_run.return_to_title()).is_true()
