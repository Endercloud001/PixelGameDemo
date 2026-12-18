extends GdUnitTestSuite

const RUN_SCENE := preload("res://scenes/run/run.tscn")
const BattleSettlement = preload("res://scripts/demo/battle_settlement.gd")
const SLOT := 1
const SLOT_FILE := "run_slot_1.json"
const STAGE4_V2_DIR := "res://tests/fixtures/stage4_v2"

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
	_run.set_save_root(_root)
	add_child(_run)


func test_clean_start_shows_title_without_creating_saves() -> void:
	var title := _run.get_node_or_null("TitleView") as CanvasLayer
	assert_bool(title != null and title.visible).is_true()
	assert_bool(_run.get_node("RouteView").visible).is_false()
	assert_object(_run.get_run_state()).is_null()
	assert_array(Array(DirAccess.get_files_at(_root))).is_empty()


func _menu_press(path: String) -> void:
	for _tick in SaveMenuView.INPUT_GRACE_TICKS + 1:
		await get_tree().physics_frame
	_press(path)


func _press(path: String) -> void:
	var button := _run.get_node(path) as Control
	var center := button.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = event.position
		_run.get_viewport().push_input(event, true)


func _label_text(path: String) -> String:
	return (_run.get_node(path) as Label).text


func _card_order() -> Array[StringName]:
	var names: Array[StringName] = []
	for card in _run.get_node("SaveSlotView/Main/Cards").get_children():
		names.append(card.name)
	return names


func _save_text(file_name: String, text: String) -> void:
	var file := FileAccess.open(_root.path_join(file_name), FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_empty_slot_seed_validation_and_physical_binding() -> void:
	await _menu_press("TitleView/Main/StartButton")
	assert_array(_card_order()).is_equal([&"Slot0", &"Slot1", &"Slot2"])
	# Immediately repeating the input cannot advance another screen.
	_press("SaveSlotView/Main/Cards/Slot2/PrimaryButton")
	assert_bool(_run.get_node("SaveSlotView/Dialog").visible).is_false()
	await _menu_press("SaveSlotView/Main/Cards/Slot2/PrimaryButton")
	var input := _run.get_node("SaveSlotView/Dialog/SeedInput") as LineEdit
	assert_str(input.text).is_equal("1")
	for bad in ["", "-5", "+1", "1.5", "2147483648"]:
		input.text = bad
		await _menu_press("SaveSlotView/Dialog/ConfirmButton")
		assert_str(_label_text("SaveSlotView/Dialog/Hint")).is_equal(RouteView.SEED_ERROR_TEXT)
		assert_bool(_run.get_node("SaveSlotView/Dialog").visible).is_true()
		assert_object(_run.get_run_state()).is_null()
		assert_array(Array(DirAccess.get_files_at(_root))).is_empty()
	input.text = "2147483647"
	_press("SaveSlotView/Dialog/ConfirmButton")
	assert_bool(_run.get_node("RouteView").visible).is_true()
	assert_int(_run.get_run_state().seed_value).is_equal(2147483647)
	assert_array(Array(DirAccess.get_files_at(_root))).is_equal(["run_slot_2.json"])


func test_new_slot_saves_each_selected_weapon() -> void:
	for weapon: String in ContractDraft.WEAPONS:
		await _menu_press("TitleView/Main/StartButton")
		await _menu_press("SaveSlotView/Main/Cards/Slot1/PrimaryButton")
		var buttons := _run.get_node_or_null("SaveSlotView/Dialog/Weapons")
		assert_object(buttons).is_not_null()
		if buttons == null:
			return
		assert_bool((buttons.get_node("longsword") as Button).button_pressed).is_true()
		var path := "SaveSlotView/Dialog/Weapons/" + weapon
		var pick := _run.get_node(path) as Button
		var font := pick.get_theme_font("font")
		assert_object(font).is_same(UiFont.FONT)
		assert_bool(Rect2(0, 0, 640, 360).encloses(pick.get_global_rect())).is_true()
		_press(path)
		assert_bool(pick.button_pressed).is_true()
		await _menu_press("SaveSlotView/Dialog/ConfirmButton")
		assert_str(_run.get_run_state().weapon_id).is_equal(weapon)
		assert_int(_read()["schema_version"]).is_equal(3)
		assert_str(_read()["payload"]["run_state"]["weapon_id"]).is_equal(weapon)
		_run.free()
		_spawn()
		await _menu_press("TitleView/Main/StartButton")
		assert_str(_label_text("SaveSlotView/Main/Cards/Slot1/Status")).contains(ContractView.weapon_name(weapon))
		assert_int(SettlementCoordinator.new(_root).abandon_slot(SLOT)).is_equal(OK)
		_run.free()
		_spawn()


func test_slots_sort_by_time_then_physical_index_and_abandon_requires_confirmation() -> void:
	var timing := _run.get_timing_stats()
	for slot_index in 3:
		var state := RunState.new(slot_index + 10)
		var record := RunSaveCodec.encode(slot_index, "run-%d" % slot_index, "map", 1, state, [], timing)
		record["saved_at_unix"] = 200 if slot_index == 2 else 100
		assert_int(RunSaveCodec.store(_root, slot_index).write(record)).is_equal(OK)
	await _menu_press("TitleView/Main/StartButton")
	assert_array(_card_order()).is_equal([&"Slot2", &"Slot0", &"Slot1"])
	assert_str(_label_text("SaveSlotView/Main/Cards/Slot2/Status")).contains("种子：12")
	assert_str(_label_text("SaveSlotView/Main/Cards/Slot2/Details")).contains("生命 30/30")
	await _menu_press("SaveSlotView/Main/Cards/Slot2/AbandonButton")
	assert_str(_label_text("SaveSlotView/Dialog/Hint")).contains("不结算 M")
	await _menu_press("SaveSlotView/Dialog/CancelButton")
	assert_int(RunSaveCodec.store(_root, 2).read().status).is_equal(SaveStore.Status.OK)
	await _menu_press("SaveSlotView/Main/Cards/Slot2/AbandonButton")
	var store := RunSaveCodec.store(_root, 2)
	var replacement := store.read().envelope
	replacement["payload"]["run_id"] = "different-run"
	replacement["revision"] = 2
	assert_int(store.write(replacement)).is_equal(OK)
	await _menu_press("SaveSlotView/Dialog/ConfirmButton")
	assert_str(store.read().envelope["payload"]["run_id"]).is_equal("different-run")
	await _menu_press("SaveSlotView/Main/Cards/Slot2/AbandonButton")
	await _menu_press("SaveSlotView/Dialog/ConfirmButton")
	assert_array(_card_order()).is_equal([&"Slot0", &"Slot1", &"Slot2"])
	assert_bool(FileAccess.file_exists(_root.path_join("run_slot_2.json"))).is_false()
	assert_bool(FileAccess.file_exists(_root.path_join("run_slot_2.json.bak"))).is_false()
	assert_bool(FileAccess.file_exists(_root.path_join("meta_save.json"))).is_false()
	await _menu_press("SaveSlotView/Main/Cards/Slot1/PrimaryButton")
	assert_int(_run.get_run_state().seed_value).is_equal(11)
	assert_bool(_run.get_node("RouteView").visible).is_true()


func test_locked_and_corrupt_slots_allow_only_safe_actions() -> void:
	var future := RunSaveCodec.encode(2, "future", "map", 1, RunState.new(4), [], _run.get_timing_stats())
	future["schema_version"] = RunSaveCodec.RUN_SLOT_SCHEMA_VERSION + 1
	var locked_json := JSON.stringify(future)
	_save_text("run_slot_2.json", locked_json)
	# A syntactically valid envelope can still have an unusable snapshot.
	var invalid := RunSaveCodec.encode(1, "bad", "map", 1, RunState.new(4), [], _run.get_timing_stats())
	invalid["payload"].erase("run_state")
	_save_text("run_slot_1.json", JSON.stringify(invalid))
	_save_text("run_slot_1.json.bak", "{")
	await _menu_press("TitleView/Main/StartButton")
	assert_array(_card_order()).is_equal([&"Slot1", &"Slot2", &"Slot0"])
	assert_str(_label_text("SaveSlotView/Main/Cards/Slot2/Details")).is_equal(TitleView.FUTURE_TEXT)
	assert_object(_run.get_node_or_null("SaveSlotView/Main/Cards/Slot2/PrimaryButton")).is_null()
	assert_object(_run.get_node_or_null("SaveSlotView/Main/Cards/Slot2/AbandonButton")).is_null()
	assert_str(_label_text("SaveSlotView/Main/Cards/Slot1/Details")).is_equal("存档损坏")
	await _menu_press("SaveSlotView/Main/Cards/Slot1/PrimaryButton")
	assert_array(_card_order()).is_equal([&"Slot2", &"Slot0", &"Slot1"])
	assert_array(Array(DirAccess.get_files_at(_root))).is_equal(["run_slot_2.json"])
	assert_str(FileAccess.get_file_as_string(_root.path_join("run_slot_2.json"))).is_equal(locked_json)
	await _menu_press("SaveSlotView/Main/BackButton")
	assert_bool(_run.get_node("TitleView").visible).is_true()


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
	var pool := EventCatalog.events().filter(func(entry: Dictionary) -> bool:
		return EventCatalog.in_pool(entry, 1, RunContent.opening())
	)
	for seed_value in range(1, 600):
		for node: Dictionary in RouteGenerator.generate(seed_value):
			if node["type"] != RouteGenerator.TYPE_EVENT:
				continue
			var draw_seed := hash("%d:event:0:%d" % [seed_value, node["node_index"]])
			if EventCatalog.pick_weighted(pool, draw_seed)["id"] == event_id:
				return seed_value
			break
	return -1


func _enter_event(event_id: String, health: int, weapon_id: String = "longsword") -> void:
	assert_int(_run.start_run(_event_seed(event_id), SLOT, weapon_id)).is_equal(OK)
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


func _purchase_from_other_slot(node: int) -> void:
	var meta := MetaSaveStore.new(_root)
	assert_int(meta.credit(2, "other-run", 12)).is_equal(OK)
	for id in [1, 2, 3, 4, 5, node]:
		assert_int(meta.purchase_node(id)).is_equal(OK)


func test_rest_draft_persists_before_cards_can_be_claimed() -> void:
	_purchase_from_other_slot(20)
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var index := await _advance_until(RouteGenerator.TYPE_REST)
	_run.get_run_state().health = 1
	assert_bool(_run.select_node(0, index)).is_true()
	var pity := _run.get_run_state().pity_offset_permille
	_press("RestView/Main/Draft")
	_expect_phase("rest")
	var cards := _run.get_offered_contracts()
	assert_array(cards).has_size(3)
	assert_bool(_read().payload.run_state.rest_draft_used).is_true()
	_reload()
	assert_bool(_run.is_awaiting_contract()).is_true()
	assert_bool(_run.get_rest_view().visible).is_false()
	assert_array(_run.get_offered_contracts()).is_equal(cards)
	assert_bool(_run.submit_rest_heal()).is_false()
	assert_bool(_run.submit_rest_leave()).is_false()
	assert_bool(_run.choose_contract(0)).is_true()
	_expect_phase("map")
	_reload()
	assert_int(_run.get_run_state().pity_offset_permille).is_equal(pity)
	assert_bool(_run.get_run_state().is_node_settled()).is_true()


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


func test_lethal_choice_and_terminal_receipt_survive_corrupt_meta_until_reset() -> void:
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
	_save_text("meta_save.json", "{")
	_save_text("meta_save.json.bak", "{")
	assert_int(_run.start_run(1, 2)).is_equal(OK)
	assert_int(_run.resume_run(SLOT, _read())).is_equal(OK)
	assert_bool(_run.submit_event_choice(0)).is_true()
	assert_bool(_run.confirm_event_lethal()).is_true()
	_expect_phase("terminal_receipt")
	var receipt := _read()
	assert_str(receipt["payload"]["outcome"]).is_equal("defeat")
	assert_int(int(receipt["payload"]["meta_currency_earned"])).is_equal(0)
	for _tick in RunController.RESTART_GRACE_TICKS + 1:
		await get_tree().physics_frame
	assert_str(_run.get_message_text()).contains("收据已暂存，待结算")
	assert_bool(_run.restart_same_seed()).is_false()
	assert_str(_run.get_message_text()).contains("该栏位暂不可用")
	assert_bool(_run.return_to_title()).is_true()
	assert_int(_run.resume_run(SLOT, receipt)).is_equal(ERR_BUSY)
	assert_str(_run.get_resume_error()).is_equal("terminal_receipt")
	assert_int(_run.start_run(11, SLOT)).is_equal(ERR_BUSY)
	assert_dict(_read()).is_equal(receipt)
	assert_str(_label_text("TitleView/Main/Notice")).is_equal(TitleView.CORRUPT_TEXT)
	assert_bool(FileAccess.file_exists(_root.path_join("meta_save.json"))).is_false()
	await _menu_press("TitleView/Main/StartButton")
	assert_str(_label_text("SaveSlotView/Main/Cards/Slot1/Details")).is_equal("待结算")
	assert_object(_run.get_node_or_null("SaveSlotView/Main/Cards/Slot1/PrimaryButton")).is_null()
	assert_object(_run.get_node_or_null("SaveSlotView/Main/Cards/Slot2/PrimaryButton")).is_not_null()
	await _menu_press("SaveSlotView/Main/BackButton")
	await _menu_press("TitleView/Main/ResetButton")
	await _menu_press("TitleView/ResetConfirmation/CancelButton")
	assert_dict(_read()).is_equal(receipt)
	assert_bool(FileAccess.file_exists(_root.path_join("meta_save.json"))).is_false()
	await _menu_press("TitleView/Main/ResetButton")
	await _menu_press("TitleView/ResetConfirmation/ConfirmButton")
	assert_str(_label_text("TitleView/Main/Balance")).is_equal("累计 M：0")
	assert_int(RunSaveCodec.store(_root, SLOT).read().status).is_equal(SaveStore.Status.EMPTY)
	assert_int(RunSaveCodec.store(_root, 2).read().status).is_equal(SaveStore.Status.OK)
	assert_str(MetaSaveStore.new(_root).read().envelope["payload"]["settled_run_ids_by_slot"][SLOT]) \
		.is_equal(receipt["payload"]["run_id"])


func test_future_meta_remains_read_only_and_does_not_block_slot_selection() -> void:
	var record := {
		"archive_kind": SaveSchema.META_SAVE,
		"schema_version": MetaSaveStore.META_SAVE_SCHEMA_VERSION + 1,
		"revision": 1,
		"saved_at_unix": 100,
		"payload": {"meta_currency": 50},
	}
	var original := JSON.stringify(record)
	_save_text("meta_save.json", original)
	_run.free()
	_spawn()
	assert_str(_label_text("TitleView/Main/Notice")).is_equal(TitleView.FUTURE_TEXT)
	assert_str(_label_text("TitleView/Main/Balance")).is_equal("累计 M：--")
	assert_bool(_run.get_node("TitleView/Main/ResetButton").visible).is_false()
	await _menu_press("TitleView/Main/StartButton")
	assert_array(_card_order()).is_equal([&"Slot0", &"Slot1", &"Slot2"])
	assert_str(FileAccess.get_file_as_string(_root.path_join("meta_save.json"))).is_equal(original)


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


func test_victory_credits_meta_and_restarts_in_the_released_physical_slot() -> void:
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
	var page := _run.get_node_or_null("Message/Settlement")
	assert_object(page).is_not_null()
	if page == null:
		return
	assert_bool(page.get_node("Blackout").visible).is_true()
	assert_bool(page.get_node("Blackout/Anchor").visible).is_false()
	for _tick in RunController.RESTART_GRACE_TICKS + 1:
		await get_tree().physics_frame
	assert_bool(page.get_node("Blackout").visible).is_false()
	var roll := page.get_node("Clip/Roll") as Label
	assert_str(roll.text).contains("赫默").contains("道中契约").contains("收获古币").contains("累计 M：12")
	var start_y := roll.position.y
	for tick in 15:
		await get_tree().physics_frame
	assert_float(roll.position.y).is_less(start_y)
	assert_int(receipts.size()).is_equal(1)
	var receipt := receipts[0]
	assert_str(receipt["payload"]["outcome"]).is_equal("victory")
	assert_int(int(receipt["payload"]["meta_currency_earned"])).is_equal(12)
	assert_str(_run.get_message_text()).contains("本局获得 M：12")
	assert_str(_run.get_message_text()).contains("累计 M：12")
	assert_int(MetaSaveStore.new(_root).read().envelope["payload"]["meta_currency"]).is_equal(12)
	assert_str(FileAccess.get_file_as_string(_root.path_join("meta_save.json"))) \
		.is_equal(FileAccess.get_file_as_string(_root.path_join("meta_save.json.bak")))
	_run.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_int(RunSaveCodec.store(_root, SLOT).read().status).is_equal(SaveStore.Status.EMPTY)
	_run.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_press("Message/RestartSameSeedButton")
	assert_str(_read()["payload"]["run_id"]).is_not_equal(receipt["payload"]["run_id"])
	assert_int(_run.get_run_state().seed_value).is_equal(11)
	assert_int(_run.get_run_state().currency).is_equal(RunState.INITIAL_CURRENCY)
	_run.free()
	_spawn()
	assert_str(_label_text("TitleView/Main/Balance")).is_equal("累计 M：12")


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


func test_v3_rejects_missing_scope_and_duplicate_unlocks() -> void:
	assert_int(_run.start_run(11, SLOT)).is_equal(OK)
	var record := _read()
	record.payload.run_state.erase("run_start_snapshot")
	_assert_rejected(record, "run_state.run_start_snapshot")
	record.payload.run_state.run_start_snapshot = RunContent.opening([20, 20])
	_assert_rejected(record, "run_state.run_start_snapshot")


func test_v2_bow_keeps_weapon_and_uses_legacy_pool() -> void:
	var record := RunSaveCodec.encode(SLOT, "old", RunSaveCodec.MAP, 1, RunState.new(42, [], "bow"), [], _run.get_timing_stats())
	record.schema_version = 2
	for key in ["run_start_snapshot", "character_id", "rest_draft_used", "rest_contracts"]:
		record.payload.run_state.erase(key)
	var decoded := RunSaveCodec.decode(record, SLOT)
	assert_int(decoded.error).is_equal(OK)
	var state: Dictionary = decoded.payload.run_state
	assert_str(state.weapon_id).is_equal("bow")
	assert_str(state.get("character_id", "")).is_equal("hermo")
	assert_str(state.get("run_start_snapshot", {}).get("content_mode", "")).is_equal("stage5_compat")


func test_v1_run_migrates_without_rewriting_main_or_backup() -> void:
	var old := _v1_record(RunState.new(42), RunSaveCodec.MAP)
	var bytes := JSON.stringify(old)
	var store := RunSaveCodec.store(_root, SLOT)
	for use_backup in [false, true]:
		_save_text(SLOT_FILE, "{" if use_backup else bytes)
		if use_backup:
			_save_text(SLOT_FILE + ".bak", bytes)
		var read := store.read()
		assert_int(read.status).is_equal(SaveStore.Status.OK)
		assert_bool(read.recovered_from_backup).is_equal(use_backup)
		assert_int(read.envelope["schema_version"]).is_equal(3)
		assert_str(read.envelope.payload.run_state.run_start_snapshot.content_mode).is_equal("stage5_compat")
		assert_str(read.envelope["payload"]["run_state"].get("weapon_id", "")).is_equal("longsword")
		assert_int(read.envelope["revision"]).is_equal(7)
		var path := _root.path_join(SLOT_FILE + (".bak" if use_backup else ""))
		assert_str(FileAccess.get_file_as_string(path)).is_equal(bytes)



func test_v1_pending_reward_canonicalizes_offers_and_claims_once() -> void:
	var state := RunState.new(11)
	assert_bool(state.advance_to(0, 0)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	var catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var offers := catalog.filter(func(contract: Dictionary) -> bool:
		return contract["id"] in ["attack_damage_common", "attack_range_rare", "sword_gait_epic"]
	)
	var legacy := _v1_record(state, RunSaveCodec.CONTRACT_DRAFT, offers)
	var old_offers: Array = legacy["payload"]["offered_contracts"]
	old_offers[0]["mark"]["kind"] = "sword"
	old_offers[1]["mark"]["kind"] = "sword"
	old_offers[1]["negative_mark"]["kind"] = "sword"
	_save_text(SLOT_FILE, JSON.stringify(legacy))
	assert_int(_run.resume_run(SLOT, _read())).is_equal(OK)
	assert_array(_run.get_offered_contracts().map(func(row: Dictionary) -> String: return row["id"])) 		.is_equal(["sword_gait_epic", "attack_damage_common", "attack_range_rare"])
	assert_str(_run.get_offered_contracts()[0]["mark"]["kind"]).is_equal("longsword")
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.choose_contract(0)).is_false()
	assert_int(int(_read()["payload"]["run_state"]["reward_index"])).is_equal(1)


func test_v1_shop_preserves_sold_prices_and_purified_holdings() -> void:
	var state := RunState.new(11)
	assert_bool(state.advance_to(0, 0)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	var catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var contract: Dictionary = catalog.filter(func(row: Dictionary) -> bool:
		return row["id"] == "attack_damage_common"
	)[0]
	assert_bool(state.claim_contract_reward(state.pending_reward_id(), contract)).is_true()
	for node in range(1, RouteGenerator.NODES_PER_FLOOR):
		assert_bool(state.advance_to(0, node)).is_true()
		var kind := state.current_node_type()
		if kind == RouteGenerator.TYPE_COMBAT:
			state.begin_battle()
			assert_bool(state.report_battle_result(true)).is_true()
			assert_bool(state.claim_reward(state.pending_reward_id(), [])).is_true()
			continue
		assert_bool(state.begin_node_option()).is_true()
		if kind == RouteGenerator.TYPE_SHOP:
			break
		assert_bool(state.commit_node_leave()).is_true()
	state.currency = 999
	assert_bool(state.commit_shop_purify()).is_true()
	var legacy := _v1_record(state, RunSaveCodec.SHOP)
	var snapshot: Dictionary = legacy["payload"]["run_state"]
	snapshot["positive_marks"][0]["kind"] = "sword"
	snapshot["selected_marks"][0]["kind"] = "sword"
	var slots: Array = snapshot["shop_state"]["slots"]
	slots[0]["item_id"] = contract["id"]
	slots[0]["contract"] = contract.duplicate(true)
	slots[0]["contract"]["mark"]["kind"] = "sword"
	slots[0]["contract"]["negative_mark"]["kind"] = "sword"
	slots[0]["sold"] = true
	var price: int = slots[0]["price"]
	_save_text(SLOT_FILE, JSON.stringify(legacy))
	assert_int(_run.resume_run(SLOT, _read())).is_equal(OK)
	var restored := _run.get_run_state()
	assert_bool(restored.shop_purified_here()).is_true()
	assert_int(restored.shop_slots()[0]["price"]).is_equal(price)
	assert_bool(restored.shop_slots()[0]["sold"]).is_true()
	assert_str(restored.shop_slots()[0]["contract"]["mark"]["kind"]).is_equal("longsword")
	assert_array(restored.negative_marks).is_empty()
	var held: Dictionary = restored.positive_marks[0]
	assert_bool(held.get("negative_purified", false)).is_true()
	assert_bool(held.has("claim_id")).is_true()
	assert_bool(_run.submit_shop_leave()).is_true()
	_reload()
	assert_array(_run.get_run_state().negative_marks).is_empty()
	assert_int(int(_run.get_run_state().positive_marks[0]["claim_id"])).is_equal(int(held["claim_id"]))


func test_v1_terminal_receipt_credits_meta_v1_once_and_cleans_slot() -> void:
	var state := RunState.new(11)
	assert_bool(state.advance_to(0, 0)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(false, 0)).is_true()
	state.elite_wins = 1
	var old := _v1_record(state, RunSaveCodec.TERMINAL_RECEIPT, [], "legacy receipt")
	var meta := MetaSaveStore.new(_root)
	assert_int(meta.credit(0, "previous", 8)).is_equal(OK)
	_save_text(SLOT_FILE, JSON.stringify(old))
	_run.free()
	_spawn()
	assert_int(RunSaveCodec.store(_root, SLOT).read().status).is_equal(SaveStore.Status.EMPTY)
	var paid := meta.read().envelope
	assert_int(paid["schema_version"]).is_equal(3)
	assert_int(paid["payload"]["meta_currency"]).is_equal(9)
	assert_str(paid["payload"]["settled_run_ids_by_slot"][SLOT]).is_equal("legacy-run")
	_run.free()
	_spawn()
	assert_int(meta.read().envelope["payload"]["meta_currency"]).is_equal(9)


func test_v2_rejects_sword_alias_and_future_backup_locks_v1_main() -> void:
	var state := RunState.new(11)
	var new := RunSaveCodec.encode(SLOT, "new-run", RunSaveCodec.MAP, 7, state, [], _run.get_timing_stats())
	new.schema_version = 2
	new["payload"]["run_state"]["weapon_id"] = "sword"
	_assert_rejected(new, "run_state.weapon_id")
	var store := RunSaveCodec.store(_root, SLOT)
	assert_int(store.write(new)).is_equal(ERR_INVALID_DATA)
	_save_text(SLOT_FILE, JSON.stringify(_v1_record(state, RunSaveCodec.MAP)))
	new["schema_version"] = RunSaveCodec.RUN_SLOT_SCHEMA_VERSION + 1
	var future := JSON.stringify(new)
	_save_text(SLOT_FILE + ".bak", future)
	assert_int(store.read().status).is_equal(SaveStore.Status.FUTURE_VERSION)
	assert_int(store.delete_archive()).is_equal(ERR_UNAVAILABLE)
	assert_str(FileAccess.get_file_as_string(_root.path_join(SLOT_FILE + ".bak"))).is_equal(future)


## 固化阶段 4（`schema_version = 2`）存档夹具：扩池后旧档必须迁移后可读且行为不变。
func _stage4_v2_record(name: String) -> Dictionary:
	var path := STAGE4_V2_DIR.path_join(name + ".json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_bool(parsed is Dictionary).override_failure_message(
		"阶段 4 v2 夹具无法解析：" + path
	).is_true()
	if not parsed is Dictionary:
		return {}
	assert_int(int(parsed["schema_version"])).is_equal(2)
	assert_int(int(parsed["revision"])).is_equal(7)
	assert_bool(parsed["payload"]["run_state"].has("initial_weapon_id")).is_true()
	return parsed


## 原样写入临时槽位并恢复，返回写入文本；调用方随后断言文件未被迁移重写。
func _resume_stage4_v2(name: String) -> String:
	var raw := JSON.stringify(_stage4_v2_record(name))
	_save_text(SLOT_FILE, raw)
	var read := RunSaveCodec.store(_root, SLOT).read()
	assert_int(read.status).is_equal(SaveStore.Status.OK)
	assert_bool(read.recovered_from_backup).is_false()
	assert_int(_run.resume_run(SLOT, read.envelope)).is_equal(OK)
	return raw


func _assert_stage4_v2_not_rewritten(raw: String) -> void:
	assert_str(FileAccess.get_file_as_string(_root.path_join(SLOT_FILE))).is_equal(raw)
	assert_array(Array(DirAccess.get_files_at(_root))).is_equal([SLOT_FILE])


func test_stage4_v2_contract_draft_reads_held_marks_and_offers_after_migration() -> void:
	var raw := _resume_stage4_v2("contract_draft")
	_assert_stage4_v2_not_rewritten(raw)
	assert_bool(_run.is_awaiting_contract()).is_true()
	var state := _run.get_run_state()
	assert_str(state.weapon_id).is_equal("longsword")
	assert_array(state.positive_marks).has_size(1)
	assert_str(state.positive_marks[0]["source_contract_id"]).is_equal("attack_damage_common")
	assert_float(float(state.positive_marks[0]["amount"])).is_equal_approx(0.1, 0.0001)
	var offers := _run.get_offered_contracts()
	assert_array(offers.map(func(row: Dictionary) -> String: return row["id"]))\
		.is_equal(["attack_damage_rare", "sword_gait_epic", "float_fall_common"])
	assert_bool(_run.choose_contract(1)).is_true()
	_expect_phase(RunSaveCodec.MAP)
	_reload()
	assert_bool(_run.get_run_state().positive_marks.any(func(mark: Dictionary) -> bool:
		return mark.get("source_contract_id") == "sword_gait_epic"
	)).is_true()


func test_stage4_v2_shop_reads_sold_shelf_and_keeps_purchase_behavior() -> void:
	var raw := _resume_stage4_v2("shop")
	_assert_stage4_v2_not_rewritten(raw)
	assert_bool(_run.is_awaiting_shop()).is_true()
	var state := _run.get_run_state()
	var slots: Array = state.shop_slots()
	assert_int(slots.size()).is_equal(ShopInventory.SLOT_COUNT)
	assert_bool(slots[0]["sold"]).is_true()
	var sold_item := str(slots[0]["item_id"])
	var currency := state.currency
	var slot := -1
	for index in ShopInventory.CONTRACT_SLOTS:
		if not slots[index]["sold"] and state.can_buy_shop_slot(index):
			slot = index
			break
	assert_bool(slot >= 0).is_true()
	if slot < 0:
		return
	var price: int = int(slots[slot]["price"])
	assert_bool(_run.submit_shop_purchase(slot)).is_true()
	assert_int(state.currency).is_equal(currency - price)
	_reload()
	var restored := _run.get_run_state()
	assert_bool(restored.shop_slots()[0]["sold"]).is_true()
	assert_str(restored.shop_slots()[0]["item_id"]).is_equal(sold_item)
	assert_bool(restored.shop_slots()[slot]["sold"]).is_true()
	assert_bool(_run.submit_shop_leave()).is_true()
	_expect_phase(RunSaveCodec.MAP)
	_reload()
	assert_bool(_run.is_awaiting_shop()).is_false()


func test_stage4_v2_rest_enhances_an_old_mark_after_migration() -> void:
	var raw := _resume_stage4_v2("rest")
	_assert_stage4_v2_not_rewritten(raw)
	assert_bool(_run.is_awaiting_rest()).is_true()
	var target := -1
	for option: Dictionary in _run.get_run_state().rest_enhance_options():
		if option["contract"]["id"] == "move_speed_rare":
			target = int(option["index"])
	assert_bool(target >= 0).is_true()
	if target < 0:
		return
	assert_bool(_run.submit_rest_enhance(target)).is_true()
	_expect_phase(RunSaveCodec.MAP)
	_reload()
	var upgraded := _run.get_run_state().positive_marks.filter(func(mark: Dictionary) -> bool:
		return mark.get("source_contract_id") == "move_speed_rare"
	)
	assert_array(upgraded).has_size(1)
	if not upgraded.is_empty():
		assert_str(upgraded[0]["id"]).is_equal("move_speed_up")
		assert_float(float(upgraded[0]["amount"])).is_equal_approx(0.12, 0.0001)
	assert_bool(_run.get_run_state().rest_enhance_used()).is_true()


func test_stage4_v2_weapon_reselect_previews_and_commits_after_migration() -> void:
	var raw := _resume_stage4_v2("weapon_reselect")
	_assert_stage4_v2_not_rewritten(raw)
	assert_bool(_run.is_awaiting_weapon_reselect()).is_true()
	var view := _reselect()
	assert_bool(view.visible).is_true()
	view.begin_reshape()
	assert_bool(view.select_target("dual_blades")).is_true()
	var preview := view.get_preview()
	assert_int(int(preview["points"])).is_equal(9)
	assert_array(preview["candidates"]).has_size(6)
	assert_bool(view.submit_confirm()).is_true()
	_expect_phase(RunSaveCodec.MAP)
	_reload()
	var state := _run.get_run_state()
	assert_str(state.weapon_id).is_equal("dual_blades")
	assert_str(state.initial_weapon_id).is_equal("longsword")
	assert_bool(state.positive_marks.any(func(mark: Dictionary) -> bool:
		return mark.get("source_contract_id") == "dual_blades_attack_damage_common"
	)).is_true()
	assert_array(state.positive_marks.filter(func(mark: Dictionary) -> bool:
		return mark.get("source_contract_id") == "longsword_heavy_slash"
	)).is_empty()


func _v1_record(state: RunState, phase: String, offered: Array = [], summary: String = "") -> Dictionary:
	var record := RunSaveCodec.encode(SLOT, "legacy-run", phase, 7, state, offered, _run.get_timing_stats(), summary)
	record["schema_version"] = 1
	var snapshot: Dictionary = record["payload"]["run_state"]
	snapshot.erase("weapon_id")
	snapshot.erase("initial_weapon_id")
	snapshot.erase("next_claim_id")
	for field in ["positive_marks", "negative_marks"]:
		for mark: Dictionary in snapshot[field]:
			for key in ["claim_id", "negative_purified", "enhanced"]:
				mark.erase(key)
	return record


func test_v3_round_trips_each_weapon_through_normal_run_entry() -> void:
	for weapon: String in ["longsword", "dual_blades", "bow", "staff"]:
		assert_int(_run.start_run(11, SLOT, weapon)).is_equal(OK)
		var record := _read()
		assert_int(record["schema_version"]).is_equal(3)
		assert_str(record["payload"]["run_state"]["weapon_id"]).is_equal(weapon)
		_reload()
		assert_str(_run.get_run_state().weapon_id).is_equal(weapon)


func test_bow_lost_knife_awards_and_saves_the_matching_attack_tier() -> void:
	await _enter_event("lost_knife", 30, "bow")
	assert_bool(_run.submit_event_choice(0)).is_true()
	assert_int(_run.get_checkpoint_error()).is_equal(OK)
	if _run.get_checkpoint_error() != OK:
		return
	_expect_phase(RunSaveCodec.EVENT_RESULT)
	_reload()
	assert_str(_run.get_run_state().weapon_id).is_equal("bow")
	var held := _run.get_run_state().positive_marks.filter(func(mark: Dictionary) -> bool:
		return mark.get("source_contract_id") == "bow_attack_damage_common"
	)
	assert_int(held.size()).is_equal(1)
	if not held.is_empty():
		assert_str(held[0]["kind"]).is_equal("bow")
		assert_str(held[0]["rarity"]).is_equal("common")
		assert_float(held[0]["amount"]).is_equal_approx(0.10, 0.0001)

func test_v1_to_bow_then_back_keeps_reselect_checkpoint_and_discards_unspent_points() -> void:
	var catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var legacy := RunState.new(5)
	assert_bool(legacy.advance_to(0, 0)).is_true()
	legacy.begin_battle()
	assert_bool(legacy.report_battle_result(true)).is_true()
	var damage: Dictionary = catalog.filter(func(contract: Dictionary) -> bool:
		return contract["id"] == "attack_damage_common"
	)[0]
	assert_bool(legacy.claim_contract_reward(legacy.pending_reward_id(), damage)).is_true()
	var record := _v1_record(legacy, RunSaveCodec.MAP)
	for field in ["selected_marks", "positive_marks", "negative_marks"]:
		for mark: Dictionary in record["payload"]["run_state"][field]:
			mark["kind"] = "sword"
	_save_text(SLOT_FILE, JSON.stringify(record))
	_reload()
	assert_str(_run.get_run_state().weapon_id).is_equal("longsword")

	# 从 v1 迁移恢复出的真实状态继续推进到第 1 层 Boss 换武器检查点：
	# 保留迁移后的印记与 claim id，只追加本票所需的失衡印记。
	_write_reselect_checkpoint(_run.get_run_state().snapshot(), 0, ["longsword_guard_barrier"])
	_reload()
	_expect_phase(RunSaveCodec.WEAPON_RESELECT)
	var funds := _run.get_run_state().currency
	var view := _reselect()
	assert_dict(view.get_preview()).is_empty()
	view.begin_reshape()
	assert_bool(view.select_target("bow")).is_true()
	var preview := view.get_preview()
	assert_int(preview["points"]).is_equal(6)
	assert_array(preview["candidates"]).has_size(6)
	assert_bool((view.get_node("Actions/Candidate0") as Button).disabled).is_true()
	assert_bool(view.select_candidate(5)).is_true()
	assert_str(view.get_body_text()).contains("剩余 2")
	view.go_back()
	assert_bool(view.select_target("staff")).is_true()
	view.go_back()
	assert_bool(view.select_target("bow")).is_true()
	assert_array(view.get_preview()["candidates"]).is_equal(preview["candidates"])

	_reload()
	view = _reselect()
	assert_dict(view.get_preview()).is_empty()
	view.begin_reshape()
	assert_bool(view.select_target("bow")).is_true()
	assert_array(view.get_preview()["candidates"]).is_equal(preview["candidates"])
	assert_int(view.get_preview()["points"]).is_equal(6)
	assert_bool(view.select_candidate(5)).is_true()
	assert_bool(view.submit_confirm()).is_true()
	_expect_phase(RunSaveCodec.MAP)
	_reload()
	assert_str(_run.get_run_state().weapon_id).is_equal("bow")
	assert_str(_run.get_run_state().initial_weapon_id).is_equal("longsword")
	assert_int(_run.get_run_state().currency).is_equal(funds)
	assert_bool(_reselect().visible).is_false()
	assert_bool(_run.get_run_state().commit_weapon_reselect("longsword")).is_false()
	assert_array(_run.get_run_state().positive_marks.filter(func(mark: Dictionary) -> bool:
		return mark.get("source_contract_id") == "bow_crit_chance_common"
	)).has_size(1)
	# v1 迁移恢复出的攻击伤害印记必须一路随检查点走到换武器并转换，而不是被空状态覆盖。
	assert_array(_run.get_run_state().positive_marks.filter(func(mark: Dictionary) -> bool:
		return mark.get("source_contract_id") == "bow_attack_damage_common"
	)).has_size(1)

	# 基于第 1 次换武器提交后的真实状态推进到第 2 层 Boss：
	# 上一屏未花完的 2 点不得结转，因此这里必须重新预览为 0 点。
	_write_reselect_checkpoint(_run.get_run_state().snapshot(), 1, [])
	_reload()
	_expect_phase(RunSaveCodec.WEAPON_RESELECT)
	view = _reselect()
	view.begin_reshape()
	assert_bool(view.select_target("longsword")).is_true()
	assert_int(view.get_preview()["points"]).is_equal(0)
	assert_bool(view.submit_confirm()).is_true()
	_expect_phase(RunSaveCodec.MAP)
	_reload()
	assert_str(_run.get_run_state().weapon_id).is_equal("longsword")
	assert_int(_run.get_run_state().floors_cleared).is_equal(2)
	assert_bool(_run.select_node(2, 0)).is_true()


func _reselect() -> WeaponReselectView:
	return _run.get_node("WeaponReselectView") as WeaponReselectView


func _catalog_contract(id: String) -> Dictionary:
	for contract: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		if contract["id"] == id:
			return contract
	return {}


## 基于当前真实快照推进到第 1/2 层 Boss 后的换武器检查点。
##
## 不从零构造：`base` 必须是 `_run.get_run_state().snapshot()`，从而保留 v1 迁移结果
## 与上一次换武器提交后的印记/claim id；`claim_ids` 只用于补足本用例需要的额外契约，
## 不依赖随机奖励抽取。扩池改变抽取序列时本用例仍保持确定。
func _write_reselect_checkpoint(base: Dictionary, floor_index: int, claim_ids: Array) -> void:
	var route: Array[Dictionary] = []
	route.assign(_run.get_route())
	var state := RunState.from_snapshot(base.duplicate(true), route)
	for id: String in claim_ids:
		var pending := state.snapshot()
		pending["reward_pending"] = true
		state = RunState.from_snapshot(pending, route)
		assert_bool(state.claim_contract_reward(
			state.pending_reward_id(), _catalog_contract(id), true
		)).is_true()
	var snapshot := state.snapshot()
	snapshot["floor_index"] = floor_index
	snapshot["node_index"] = RouteGenerator.NODES_PER_FLOOR - 1
	snapshot["current_node_type"] = RouteGenerator.TYPE_BOSS
	snapshot["battle_consumed"] = true
	snapshot["battle_in_progress"] = false
	snapshot["reward_pending"] = false
	snapshot["option_consumed"] = false
	snapshot["node_option_pending"] = false
	snapshot["node_settled"] = false
	snapshot["weapon_reselect_pending"] = true
	snapshot["floors_cleared"] = floor_index + 1
	var boss_state := RunState.from_snapshot(snapshot, route)
	var record := RunSaveCodec.encode(
		SLOT, "reselect-checkpoint-%d" % floor_index, RunSaveCodec.WEAPON_RESELECT, 8,
		boss_state, [], _run.get_timing_stats()
	)
	_save_text(SLOT_FILE, JSON.stringify(record))


func _play_to_boss(floor: int, start: int, preferred: String = "") -> void:
	for node in range(start, RouteGenerator.NODES_PER_FLOOR):
		var entry := RouteGenerator.node_at(_run.get_route(), floor, node)
		assert_bool(_run.select_node(floor, node)).is_true()
		if entry["type"] not in RunState.COMBAT_NODE_TYPES:
			assert_bool(_run.submit_node_option_leave()).is_true()
			continue
		await _win(floor, node)
		if entry["type"] == RouteGenerator.TYPE_BOSS:
			return
		var offers := _run.get_offered_contracts()
		var selected := 0
		for index in offers.size():
			if not offers[index].has("mechanic_id"):
				selected = index
				break
		for index in offers.size():
			if offers[index]["id"] == preferred:
				selected = index
				preferred = ""
				break
		assert_bool(_run.choose_contract(selected)).is_true()

func test_same_seed_restart_keeps_initial_weapon_after_swap_and_reload() -> void:
	assert_int(_run.start_run(11, SLOT, "staff")).is_equal(OK)
	_purchase_from_other_slot(21)
	_reload()
	var shop := await _advance_until(RouteGenerator.TYPE_SHOP)
	assert_bool(_run.select_node(0, shop)).is_true()
	assert_array(_run.get_run_state().shop_slots()).has_size(6)
	assert_bool(_run.submit_shop_leave()).is_true()
	await _play_to_boss(0, shop + 1)
	_reselect().begin_reshape()
	assert_bool(_reselect().select_target("bow")).is_true()
	assert_bool(_reselect().submit_confirm()).is_true()
	_reload()
	assert_str(_run.get_run_state().weapon_id).is_equal("bow")
	assert_bool(_run.select_node(1, 0)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("stop.heavy_ticks", 1)
	var player := room.get_player()
	player.set_last_stand_charges(0)
	await get_tree().physics_frame
	assert_bool(player.take_damage(player.get_health(), room.get_enemy().global_position)).is_true()
	for _tick in BattleSettlement.MAX_WAIT_TICKS:
		if _run.is_awaiting_restart():
			break
		await get_tree().physics_frame
	assert_bool(_run.is_awaiting_restart()).is_true()
	assert_int(room.process_mode).is_equal(Node.PROCESS_MODE_DISABLED)
	var curtain := _run.get_node_or_null("Message/Settlement/Blackout") as ColorRect
	assert_object(curtain).is_not_null()
	if curtain == null:
		return
	assert_str((curtain.get_node("Anchor") as Label).text).contains("归返锚石")
	assert_bool(curtain.visible).is_true()
	assert_bool(_run.restart_same_seed()).is_false()
	for _tick in RunController.RESTART_GRACE_TICKS + 1:
		await get_tree().physics_frame
	assert_bool(curtain.visible).is_false()
	assert_bool(RunController.RESTART_GRACE_TICKS <= 5 * Engine.physics_ticks_per_second).is_true()
	assert_bool(_run.restart_same_seed()).is_true()
	assert_int(_run.get_run_state().seed_value).is_equal(11)
	assert_str(_run.get_run_state().weapon_id).is_equal("staff")
	assert_str(_read()["payload"]["run_state"]["weapon_id"]).is_equal("staff")
	assert_array(_run.get_run_state().run_start_snapshot.unlocked_gameplay_nodes).is_equal([1, 2, 3, 4, 5, 21])
	assert_int(await _advance_until(RouteGenerator.TYPE_SHOP)).is_equal(shop)
	assert_bool(_run.select_node(0, shop)).is_true()
	assert_array(_run.get_run_state().shop_slots()).has_size(7)
	_reload()
	assert_bool(_run.get_shop_view().get_slot_rect(6).visible).is_true()
	_press("ShopView/Shelf/Slot3")
	assert_bool(_read().payload.run_state.shop_state.slots[3].sold).is_true()


func test_recruit_skin_and_card_survive_cold_resume() -> void:
	await _menu_press("TitleView/Main/StartButton")
	await _menu_press("SaveSlotView/Main/Cards/Slot1/PrimaryButton")
	var dialog := _run.get_node("SaveSlotView/Dialog")
	for id in ["lina", "gnosis", "lumi"]:
		var locked := dialog.get_node_or_null("Characters/" + id) as Button
		assert_object(locked).is_not_null()
		if locked == null:
			return
		assert_bool(locked.disabled).is_true()
		assert_str(locked.text).contains("科技树招募")
	assert_bool(dialog.get_node("Skin").disabled).is_true()
	var meta := MetaSaveStore.new(_root)
	assert_int(meta.credit(0, "recruit", 55)).is_equal(OK)
	for id in range(1, 24):
		assert_int(meta.purchase_node(id)).is_equal(OK)
	_run.free()
	_spawn()
	await _menu_press("TitleView/Main/StartButton")
	await _menu_press("SaveSlotView/Main/Cards/Slot1/PrimaryButton")
	for id in ["hermo", "lina", "gnosis", "lumi"]:
		assert_bool(_run.get_node("SaveSlotView/Dialog/Characters/" + id).disabled).is_false()
	await _menu_press("SaveSlotView/Dialog/Characters/lina")
	_press("SaveSlotView/Dialog/Skin")
	_press("SaveSlotView/Dialog/Weapons/bow")
	_press("SaveSlotView/Dialog/ConfirmButton")
	assert_str(_read().payload.run_state.character_id).is_equal("lina")
	assert_str(_read().payload.run_state.get("skin_id", "")).is_equal("alternate")
	assert_str(meta.read().envelope.payload.collection_prefs.character_skins.get("lina", "")).is_equal("alternate")
	_reload()
	assert_bool(_run.select_node(0, 0)).is_true()
	var player := _run.get_current_room().get_player()
	assert_int(player.get_health()).is_equal(30)
	assert_str(_run.get_run_state().weapon_id).is_equal("bow")
	assert_object(player.get_node("Visual/CatgirlSpriteRoot/CatgirlBody").self_modulate).is_equal(CharacterSkinCatalog.ALTERNATES.lina)
	assert_object(player.get_node("Visual/CatgirlSpriteRoot/CatgirlWeapon").self_modulate).is_equal(Color.WHITE)
	await _win(0, 0)
	_run.free()
	_spawn()
	await _menu_press("TitleView/Main/StartButton")
	var card := "SaveSlotView/Main/Cards/Slot1/"
	assert_str(_label_text(card + "Status")).contains("莉娜").contains("弓")
	assert_str(_label_text(card + "Details")).contains("L1").contains("战斗").contains("30/30").contains("古币")
