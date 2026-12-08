extends GdUnitTestSuite

const RUN_SCENE := preload("res://scenes/run/run.tscn")
const BattleSettlement = preload("res://scripts/demo/battle_settlement.gd")
const SLOT := 1
const SLOT_FILE := "run_slot_1.json"

var _root: String
var _run: RunController


func before_test() -> void:
	var temp := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if temp.is_empty():
		temp = ProjectSettings.globalize_path("res://reports")
	_root = temp.replace("\\", "/").path_join("run-test-" + Crypto.new().generate_random_bytes(12).hex_encode())
	assert_int(DirAccess.make_dir_recursive_absolute(_root)).is_equal(OK)
	_spawn()


func after_test() -> void:
	_run.free()
	for file_name in DirAccess.get_files_at(_root):
		assert_int(DirAccess.remove_absolute(_root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(_root)).is_equal(OK)


func _spawn() -> void:
	_run = RUN_SCENE.instantiate() as RunController
	add_child(_run)
	_run.set_save_root(_root)


func _read() -> Dictionary:
	var record := RunSaveCodec.store(_root, SLOT).read()
	assert_int(record.status).is_equal(SaveStore.Status.OK)
	return record.envelope


func _reload() -> void:
	_run.free()
	_spawn()
	assert_int(_run.resume_run(SLOT, _read())).is_equal(OK)


func _expect_phase(phase: String) -> void:
	assert_int(_run.get_checkpoint_error()).is_equal(OK)
	assert_str(_read().get("payload", {}).get("resume_phase", "")).is_equal(phase)


func _assert_restored_timing(actual: Dictionary, expected: Dictionary) -> void:
	for field: String in RunSaveCodec.TIMING_FIELDS:
		assert_float(actual[field]).is_equal_approx(expected[field], 0.000000001)


func _win(floor_index: int, node_index: int) -> void:
	var room := _run.get_current_room()
	room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	var type: String = RouteGenerator.node_at(_run.get_route(), floor_index, node_index)["type"]
	assert_bool(await BattleSettlement.win_node(room, _run, type, floor_index)).is_true()


func _advance_until(type: String) -> int:
	var next := _run.get_run_state().node_index + 1
	for index in range(next, RouteGenerator.NODES_PER_FLOOR):
		var node := RouteGenerator.node_at(_run.get_route(), 0, index)
		if node["type"] == type:
			return index
		assert_bool(_run.select_node(0, index)).is_true()
		if node["type"] in RunController.COMBAT_TYPES:
			await _win(0, index)
			assert_bool(_run.choose_contract(0)).is_true()
		else:
			assert_bool(_run.submit_node_option_leave()).is_true()
		_expect_phase("map")
	return -1


func _event_seed(event_id: String) -> int:
	for seed_value in range(1, 600):
		for node: Dictionary in RouteGenerator.generate(seed_value):
			if node["type"] != RouteGenerator.TYPE_EVENT:
				continue
			var draw_seed := hash("%d:event:0:%d" % [seed_value, node["node_index"]])
			if EventCatalog.pick_weighted(EventCatalog.events(), draw_seed)["id"] == event_id:
				return seed_value
			break
	return -1


func _enter_event(event_id: String, health: int) -> void:
	assert_int(_run.start_run(_event_seed(event_id), SLOT)).is_equal(OK)
	var index := await _advance_until(RouteGenerator.TYPE_EVENT)
	_run.get_run_state().health = health
	assert_bool(_run.select_node(0, index)).is_true()
	_expect_phase("event_choice")
	assert_str(_run.get_run_state().current_event()["id"]).is_equal(event_id)


func _assert_rejected(record: Dictionary, field: String) -> void:
	var previous := _run.get_run_state()
	assert_int(_run.resume_run(SLOT, record)).is_equal(ERR_INVALID_DATA)
	assert_str(_run.get_resume_error()).is_equal(field)
	assert_bool(is_same(previous, _run.get_run_state())).is_true()


func test_battle_kill_recovers_pre_battle_map_and_same_seed_restart_gets_new_id() -> void:
	assert_int(_run.start_run(1, SLOT)).is_equal(OK)
	var opening := _read()
	assert_str(opening["payload"]["resume_phase"]).is_equal("map")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_run.get_run_state().changed.connect(func() -> void:
		_run.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		_run.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	)
	assert_bool(_run.select_node(0, 0)).is_true()
	await get_tree().physics_frame
	await get_tree().physics_frame
	_run.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var paused_timing := _run.get_timing_stats()
	assert_float(paused_timing["battle_seconds"]).is_greater(0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_dict(_run.get_timing_stats()).is_equal(paused_timing)
	assert_dict(_read()).is_equal(opening)
	_reload()
	assert_bool(is_same(_run.get_route(), _run.get_run_state().get_route())).is_true()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": -1, "node_index": -1})
	assert_bool(_run.select_node(0, 0)).is_true()
	await _win(0, 0)
	_expect_phase("contract_draft")
	var offered := _run.get_offered_contracts()
	var pity := _run.get_run_state().pity_offset_permille
	var revision: int = _read()["revision"]
	var invalid := _read()
	invalid["payload"]["offered_contracts"].clear()
	_assert_rejected(invalid, "offered_contracts")
	_reload()
	assert_bool(_run.is_awaiting_contract()).is_true()
	assert_array(_run.get_offered_contracts()).is_equal(offered)
	assert_int(_run.get_run_state().pity_offset_permille).is_equal(pity)
	assert_int(_read()["revision"]).is_equal(revision)
	assert_bool(_run.choose_contract(0)).is_true()
	_expect_phase("map")
	_reload()
	assert_dict(_run.get_run_state().current_position()).is_equal({"floor_index": 0, "node_index": 0})
	assert_int(_run.start_run(1, SLOT)).is_equal(OK)
	assert_str(_read()["payload"]["run_id"]).is_not_equal(opening["payload"]["run_id"])


func test_shop_sale_purification_refresh_and_departure_survive_cold_start() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var index := await _advance_until(RouteGenerator.TYPE_SHOP)
	assert_bool(_run.select_node(0, index)).is_true()
	_expect_phase("shop")
	var shelf := _run.get_run_state().get_shop_state()
	var missing := _read()
	missing["payload"]["run_state"]["shop_state"].erase("slots")
	_assert_rejected(missing, "run_state.shop_state")
	_reload()
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_dict(_run.get_run_state().get_shop_state()).is_equal(shelf)
	var slot := 0
	for candidate in ShopInventory.CONTRACT_SLOTS:
		if _run.get_run_state().shop_slots()[candidate]["contract"]["negative_mark"] != null:
			slot = candidate
			break
	assert_bool(_run.submit_shop_purchase(slot)).is_true()
	_reload()
	assert_bool(_run.get_run_state().shop_slots()[slot]["sold"]).is_true()
	assert_bool(_run.submit_shop_purchase(slot)).is_false()
	assert_bool(_run.submit_shop_purify()).is_true()
	_reload()
	assert_bool(_run.get_run_state().shop_purified_here()).is_true()
	assert_int(_run.get_run_state().purify_count).is_equal(1)
	assert_bool(_run.submit_shop_refresh()).is_true()
	var refreshed := _run.get_run_state().get_shop_state()
	_reload()
	assert_dict(_run.get_run_state().get_shop_state()).is_equal(refreshed)
	assert_int(_run.get_run_state().shop_refresh_count()).is_equal(1)
	assert_bool(_run.submit_shop_refresh()).is_false()
	assert_bool(_run.submit_shop_leave()).is_true()
	_expect_phase("map")
	_reload()
	assert_bool(_run.is_awaiting_shop()).is_false()


func test_failed_shop_write_keeps_purchase_and_blocks_progress_until_retry() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var index := await _advance_until(RouteGenerator.TYPE_SHOP)
	assert_bool(_run.select_node(0, index)).is_true()
	var earlier := _read()
	var temporary := _root.path_join(SLOT_FILE + ".tmp")
	assert_int(DirAccess.make_dir_absolute(temporary)).is_equal(OK)
	var old_currency := _run.get_run_state().currency
	var price: int = _run.get_run_state().shop_slots()[0]["price"]
	assert_bool(_run.submit_shop_purchase(0)).is_true()
	assert_int(_run.get_checkpoint_error()).is_not_equal(OK)
	assert_str(_run.get_message_text()).contains("保存失败")
	assert_int(_run.get_run_state().currency).is_equal(old_currency - price)
	assert_bool(_run.submit_shop_purchase(1)).is_false()
	assert_bool(_run.submit_shop_leave()).is_false()
	assert_dict(_read()).is_equal(earlier)
	assert_int(DirAccess.remove_absolute(temporary)).is_equal(OK)
	assert_int(_run.retry_checkpoint()).is_equal(OK)
	_reload()
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_bool(_run.get_run_state().shop_slots()[0]["sold"]).is_true()
	assert_int(_run.get_run_state().currency).is_equal(old_currency - price)


func test_rest_without_benediction_reloads_then_heals_and_settles() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var index := await _advance_until(RouteGenerator.TYPE_REST)
	_run.get_run_state().health = 1
	assert_bool(_run.select_node(0, index)).is_true()
	_expect_phase("rest")
	_reload()
	assert_bool(_run.is_awaiting_rest()).is_true()
	assert_bool(_run.submit_rest_heal()).is_true()
	_expect_phase("map")
	_reload()
	assert_bool(_run.get_run_state().rest_heal_used()).is_true()
	assert_bool(_run.is_awaiting_rest()).is_false()


func test_rest_any_preserves_both_spent_actions_and_leaves_explicitly() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var index := await _advance_until(RouteGenerator.TYPE_REST)
	var state := _run.get_run_state()
	assert_bool(state.grant_benediction(RunState.BENEDICTION_REST_ANY)).is_true()
	state.health = 1
	assert_bool(_run.select_node(0, index)).is_true()
	_reload()
	assert_bool(_run.submit_rest_heal()).is_true()
	_expect_phase("rest")
	_reload()
	assert_bool(_run.get_run_state().rest_heal_used()).is_true()
	assert_bool(_run.submit_rest_heal()).is_false()
	var options := _run.get_run_state().rest_enhance_options()
	assert_bool(options.is_empty()).is_false()
	assert_bool(_run.submit_rest_enhance(options[0]["index"])).is_true()
	_reload()
	assert_bool(_run.is_awaiting_rest()).is_true()
	assert_bool(_run.get_run_state().rest_enhance_used()).is_true()
	assert_bool(_run.submit_rest_enhance(options[0]["index"])).is_false()
	assert_bool(_run.submit_rest_leave()).is_true()
	_expect_phase("map")
	_reload()
	assert_bool(_run.is_awaiting_rest()).is_false()


func test_lethal_choice_cancelled_and_terminal_receipt_handed_to_caller() -> void:
	await _enter_event("blood_scale", 12)
	var missing := _read()
	missing["payload"]["run_state"]["current_event_state"].erase("event_id")
	_assert_rejected(missing, "event_id")
	_reload()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.submit_event_choice(0)).is_true()
	_expect_phase("event_lethal_confirm")
	missing = _read()
	missing["payload"].erase("lethal_choice_id")
	_assert_rejected(missing, "lethal_choice_id")
	_reload()
	assert_bool(_run.get_event_view().is_confirming_lethal()).is_true()
	assert_bool(_run.cancel_event_lethal()).is_true()
	_expect_phase("event_choice")
	_reload()
	assert_bool(_run.get_event_view().is_confirming_lethal()).is_false()
	assert_bool(_run.submit_event_choice(0)).is_true()
	assert_bool(_run.confirm_event_lethal()).is_true()
	_expect_phase("terminal_receipt")
	var receipt := _read()
	assert_str(receipt["payload"]["outcome"]).is_equal("defeat")
	assert_int(int(receipt["payload"]["meta_currency_earned"])).is_equal(0)
	_run.free()
	_spawn()
	assert_int(_run.resume_run(SLOT, receipt)).is_equal(ERR_BUSY)
	assert_str(_run.get_resume_error()).is_equal("terminal_receipt")
	assert_int(_run.start_run(11, SLOT)).is_equal(ERR_BUSY)
	assert_dict(_read()).is_equal(receipt)


func test_event_result_reopens_until_closed_then_map_retains_settled_resources() -> void:
	await _enter_event("night_watch", 14)
	var funds := _run.get_run_state().currency
	assert_bool(_run.submit_event_choice(0)).is_true()
	_expect_phase("event_result")
	_reload()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.get_event_view().get_node("Result").visible).is_true()
	assert_int(_run.get_run_state().currency).is_equal(funds + 3)
	assert_int(_run.get_run_state().health).is_equal(8)
	assert_bool(_run.submit_event_choice(0)).is_false()
	assert_bool(_run.leave_event_result()).is_true()
	_expect_phase("map")
	_reload()
	assert_bool(_run.is_awaiting_event()).is_false()
	assert_bool(_run.get_node("RouteView").visible).is_true()
	assert_int(_run.get_run_state().currency).is_equal(funds + 3)


func test_weapon_reselect_reloads_without_reapplying_boss_rewards() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var boss := await _advance_until(RouteGenerator.TYPE_BOSS)
	assert_bool(_run.select_node(0, boss)).is_true()
	await _win(0, boss)
	_expect_phase("weapon_reselect")
	var funds := _run.get_run_state().currency
	_reload()
	assert_bool(_run.is_awaiting_weapon_reselect()).is_true()
	assert_int(_run.get_run_state().currency).is_equal(funds)
	assert_int(_run.get_run_state().floors_cleared).is_equal(1)
	assert_bool(_run.continue_weapon_reselect()).is_true()
	_expect_phase("map")
	_reload()
	assert_bool(_run.is_awaiting_weapon_reselect()).is_false()
	assert_bool(_run.select_node(1, 0)).is_true()


func test_victory_persists_final_receipt_and_signals_the_settlement_caller() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var receipts: Array[Dictionary] = []
	_run.terminal_receipt_saved.connect(func(record: Dictionary) -> void: receipts.append(record))
	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var node := RouteGenerator.node_at(_run.get_route(), f, n)
			assert_bool(_run.select_node(f, n)).is_true()
			if node["type"] in RunState.COMBAT_NODE_TYPES:
				await _win(f, n)
				if _run.is_awaiting_weapon_reselect():
					assert_bool(_run.continue_weapon_reselect()).is_true()
				elif _run.is_awaiting_contract():
					assert_bool(_run.choose_contract(0)).is_true()
			else:
				assert_bool(_run.submit_node_option_leave()).is_true()
			assert_int(_run.get_checkpoint_error()).is_equal(OK)
	_expect_phase("terminal_receipt")
	await get_tree().process_frame
	assert_int(receipts.size()).is_equal(1)
	var receipt := _read()
	assert_str(receipt["payload"]["outcome"]).is_equal("victory")
	assert_int(int(receipt["payload"]["meta_currency_earned"])).is_equal(12)
	assert_str(receipts[0]["payload"]["run_id"]).is_equal(receipt["payload"]["run_id"])
	_run.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_dict(_read()).is_equal(receipt)


func test_pause_freezes_all_timers_and_close_backs_up_only_dirty_checkpoint() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	assert_bool(_run.select_node(0, 0)).is_true()
	await _win(0, 0)
	assert_bool(_run.choose_contract(0)).is_true()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var prior := _read()
	var timing := _run.get_timing_stats()
	assert_float(timing["battle_seconds"]).is_greater(0.0)
	assert_float(timing["non_battle_seconds"]).is_greater(0.0)
	_run.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_dict(_read()).is_equal(prior)
	_run.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var paused := _read()
	var backup := FileAccess.get_file_as_string(_root.path_join(SLOT_FILE + ".bak"))
	assert_int(paused["revision"]).is_equal(prior["revision"] + 1)
	_assert_restored_timing(paused["payload"]["timing"], timing)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_run.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_run.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	assert_dict(_run.get_timing_stats()).is_equal(timing)
	assert_dict(_read()).is_equal(paused)
	assert_str(FileAccess.get_file_as_string(_root.path_join(SLOT_FILE + ".bak"))).is_equal(backup)
	_run.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var resumed := _run.get_timing_stats()
	assert_float(resumed["total_seconds"]).is_greater(timing["total_seconds"])
	assert_float(resumed["non_battle_seconds"]).is_greater(timing["non_battle_seconds"])
	assert_float(resumed["battle_seconds"]).is_equal(timing["battle_seconds"])
	_run.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	assert_int(_read()["revision"]).is_equal(paused["revision"] + 1)
	_reload()
	_assert_restored_timing(_run.get_timing_stats(), resumed)


func test_incompatible_route_and_phase_locks_are_explicitly_rejected() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var invalid := _read()
	invalid["payload"]["route_version"] = 2
	_assert_rejected(invalid, "route_version")
	invalid = _read()
	invalid["payload"]["route"][0]["type"] = RouteGenerator.TYPE_REST
	_assert_rejected(invalid, "route")
	invalid = _read()
	invalid["payload"]["run_state"]["current_node_type"] = RouteGenerator.TYPE_COMBAT
	_assert_rejected(invalid, "run_state.current_node_type")
	invalid = _read()
	invalid["payload"]["run_state"]["battle_in_progress"] = true
	_assert_rejected(invalid, "resume_phase")
