extends GdUnitTestSuite

const Battle = preload("res://scripts/demo/battle_settlement.gd")
const Fixture = preload("res://tests/support/run_scene_fixture.gd")


var _root: String


func before_test() -> void:
	_root = Fixture.scratch_root()


func after_test() -> void:
	get_tree().paused = false
	if DirAccess.dir_exists_absolute(_root):
		for file in DirAccess.get_files_at(_root):
			DirAccess.remove_absolute(_root.path_join(file))
		DirAccess.remove_absolute(_root)


func test_complete_book() -> void:
	var catalog := CodexCatalog.new()
	assert_str(catalog.load_book()).is_empty()
	var all := {"unlocked_nodes": [22]}
	assert_int(catalog.ids("contracts").size()).is_equal(96)
	assert_int(catalog.ids("events").size()).is_equal(31)
	assert_int(catalog.ids("enemies").size()).is_equal(43)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CodexCatalog.PATH))
	var variants := []
	for entry: Dictionary in raw.contracts.values():
		variants.append_array(entry.variants)
	assert_int(variants.size()).is_equal(176)
	for c: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		assert_bool(c.id in variants).is_true()
	for event: Dictionary in EventCatalog.events():
		assert_str(catalog.card("events", event.id, all).title).is_equal(event.title)
	var mainframe := catalog.card("enemies", "central_mainframe", all)
	assert_str(mainframe.mechanism).contains("三批召唤").contains("每清一批扣一段")
	var wardens := catalog.card("enemies", "wardens", all)
	assert_str(wardens.mechanism).contains("低扫").contains("落点").contains("横射").contains("36、44、52帧")
	for chapter in CodexCatalog.CHAPTERS:
		for id in catalog.ids(chapter):
			var card := catalog.card(chapter, id, all)
			assert_str(card.mechanism).is_not_empty()
			assert_int(card.archive.count("。")).is_equal(2)
			assert_str(card.note).is_not_empty()
	assert_str(CodexCatalog.validate(raw)).is_empty()
	raw.contracts.move_speed.variants.pop_back()
	assert_str(CodexCatalog.validate(raw)).is_equal("契约档位不符 move_speed")
	raw = JSON.parse_string(FileAccess.get_file_as_string(CodexCatalog.PATH))
	raw.events.blood_scale.note = " "
	assert_str(CodexCatalog.validate(raw)).is_equal("条目字段无效 blood_scale/note")


func test_unlock_does_not_forge_progress() -> void:
	var catalog := CodexCatalog.new()
	assert_str(catalog.load_book()).is_empty()
	var payload := {"encountered": {"contracts": ["move_speed"]}, "unlocked_nodes": []}
	var known := catalog.card("contracts", "move_speed", payload)
	assert_str(known.mechanism).contains("+8%").contains("-6%")
	assert_bool(known.has("archive") or known.has("note")).is_false()
	var unknown := catalog.card("contracts", "jump_burst", payload)
	assert_str(unknown.title).is_equal("???")
	assert_bool(unknown.has("mechanism")).is_false()
	payload.unlocked_nodes.append(22)
	var revealed := catalog.card("contracts", "jump_burst", payload)
	assert_str(revealed.mechanism).contains("下落重力")
	assert_str(revealed.note).is_not_empty()
	assert_bool(revealed.seen).is_false()
	assert_int(catalog.progress("contracts", payload).encountered_count).is_equal(1)


func test_battle_and_draft_registered_before_choice_across_slots() -> void:
	var root := _root
	var run := scene_runner(auto_free(Fixture.instantiate(root))).scene() as RunController
	var store := SettlementCoordinator.new(root)
	for slot in [0, 1, 2]:
		assert_int(run.start_run(11, slot)).is_equal(OK)
		assert_bool(run.select_node(0, 0)).is_true()
		var room := run.get_current_room()
		var meta := store.read_meta()
		assert_int(meta.status).is_equal(SaveStore.Status.OK)
		if meta.status != SaveStore.Status.OK:
			return
		assert_int(meta.envelope.payload.encountered.enemies.count("fern_beetle")).is_equal(1)
		room.parameters.edit("enemy.death_fade_ticks", 2)
		await get_tree().physics_frame
		Battle.defeat_all(room)
		assert_bool(await Battle.wait_for_win(room, run, run.is_awaiting_contract)).is_true()
		_assert_seen_offers(store, run.get_offered_contracts())


func _assert_seen_offers(store: SettlementCoordinator, offers: Array) -> void:
	assert_int(offers.size()).is_equal(3)
	var seen: Array = store.read_meta().envelope.payload.encountered.contracts
	for offer: Dictionary in offers:
		assert_int(seen.count(ContractDraft.tier_family(offer.id))).is_equal(1)



func test_shop_and_event_on_arrival() -> void:
	var root := _root
	var run := scene_runner(auto_free(Fixture.instantiate(root))).scene() as RunController
	var store := SettlementCoordinator.new(root)
	var pool := EventCatalog.events().filter(func(entry: Dictionary) -> bool:
		return EventCatalog.in_pool(entry, 1, RunContent.opening())
	)
	for seed_value in range(1, 900):
		var route := RouteGenerator.generate(seed_value)
		if seed_value != 1:
			if route[1].type != RouteGenerator.TYPE_EVENT:
				continue
			var event := EventCatalog.pick_weighted(pool, hash("%d:event:0:1" % seed_value))
			if event.id != "stack_sort_stall":
				continue
		assert_int(run.start_run(seed_value, 0 if seed_value == 1 else 1)).is_equal(OK)
		var target := 2 if seed_value == 1 else 1
		for i in target:
			assert_bool(run.select_node(0, i)).is_true()
			var room := run.get_current_room()
			room.parameters.edit("enemy.death_fade_ticks", 2)
			await get_tree().physics_frame
			Battle.defeat_all(room)
			assert_bool(await Battle.wait_for_win(room, run, run.is_awaiting_contract)).is_true()
			assert_bool(run.choose_contract(0)).is_true()
		assert_bool(run.select_node(0, target)).is_true()
		var seen: Dictionary = store.read_meta().envelope.payload.encountered
		if target == 1:
			assert_int(seen.events.count("stack_sort_stall")).is_equal(1)
			assert_bool(run.submit_event_choice(0)).is_true()
			assert_bool(run.finish_event_minigame(100)).is_true()
			assert_bool(run.choose_event_top_reward("contract")).is_true()
			_assert_seen_offers(store, run.get_event_contracts())
			return
		assert_bool(run.is_awaiting_shop()).is_true()
		for refresh in 2:
			if refresh == 1:
				assert_bool(run.submit_shop_refresh()).is_true()
			seen = store.read_meta().envelope.payload.encountered
			for slot: Dictionary in run.get_run_state().shop_slots():
				if slot.has("contract"):
					assert_bool(ContractDraft.tier_family(slot.item_id) in seen.contracts).is_true()
	fail("未找到首战后事件")


func test_book_from_title_settings() -> void:
	var root := _root
	var run := scene_runner(auto_free(Fixture.instantiate(root))).scene() as RunController
	var store := SettlementCoordinator.new(root)
	assert_int(store.record_encounter("contracts", "move_speed")).is_equal(OK)
	run.get_node("TitleView").settings_requested.emit()
	var settings := run.get_node_or_null("TitleView/Settings") as TouchSettings
	assert_object(settings).is_not_null()
	if settings == null:
		return
	settings.get_node("Menu/Codex").pressed.emit()
	var book := settings.get_node("CodexView")
	assert_bool(book.get_node("Black").visible).is_true()
	for tick in 14:
		await get_tree().physics_frame
	assert_bool(book.get_node("Black").visible).is_false()
	assert_str(book.get_node("Progress").text).contains("1 / 96")
	assert_str(book.get_node("Mechanism").text).contains("+8%")
	assert_str(book.get_node("Archive").text).contains("节点 22")
	book.get_node("Row1").pressed.emit()
	assert_str(book.get_node("Title").text).is_equal("???")
	assert_bool(book.get_node("Silhouette").visible).is_true()
	book.get_node("Next").pressed.emit()
	assert_str(book.get_node("Page").text).contains("2 / 16")
	book.get_node("events").pressed.emit()
	assert_str(book.get_node("Progress").text).contains("0 / 31")
	book.get_node("enemies").pressed.emit()
	assert_str(book.get_node("Progress").text).contains("0 / 43")
	book.get_node("Back").pressed.emit()
	assert_bool(settings.is_menu_open()).is_true()
	assert_bool(book.visible).is_false()

	assert_int(MetaSaveStore.new(root).credit(0, "codex", 55)).is_equal(OK)
	for id in [1, 2, 3, 7, 8, 16, 17, 18, 22]:
		assert_int(store.purchase_node(id)).is_equal(OK)
	settings.get_node("Menu/Codex").pressed.emit()
	book.get_node("Row1").pressed.emit()
	assert_str(book.get_node("Progress").text).contains("1 / 96")
	assert_str(book.get_node("Archive").text).contains("旧世档案")
	assert_str(book.get_node("Note").text).contains("莉娜")
	assert_bool(book.get_node("Silhouette").visible).is_false()
	for chapter in CodexCatalog.CHAPTERS:
		book.get_node(chapter).pressed.emit()
		var pages := int(book.get_node("Page").text.get_slice(" / ", 1))
		for page in pages:
			for row in 6:
				var button := book.get_node("Row%d" % row) as Button
				if button.visible:
					button.pressed.emit()
					for field in ["Title", "Mechanism", "Archive", "Note"]:
						var label := book.get_node(field) as Label
						assert_float(label.get_minimum_size().y).override_failure_message(
							"%s 超出书页" % label.text
						).is_less_equal({"Title": 24.0, "Mechanism": 104.0, "Archive": 80.0, "Note": 54.0}[field])
			book.get_node("Next").pressed.emit()


func test_pause_book_touch_and_escape_stay_in_settings() -> void:
	var run := scene_runner(auto_free(Fixture.instantiate())).scene() as RunController
	run.start_run(11, 0)
	run.select_node(0, 0)
	var room := run.get_current_room()
	room.get_node("HealthHud").pause_requested.emit()
	room.get_node("TouchControls/PauseMenu").settings_requested.emit()
	var settings := room.get_node("TouchControls/Settings") as TouchSettings
	settings.get_node("Menu/Codex").pressed.emit()
	var book := settings.get_node("CodexView")
	for tick in 14:
		await get_tree().physics_frame
	for pressed in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.pressed = pressed
		touch.position = book.get_node("enemies").get_global_rect().get_center()
		run.get_viewport().push_input(touch, true)
	assert_str(book.get_node("Progress").text).contains("怪物")
	assert_str(book.get_node("Mechanism").text).contains("压低前足").contains("短扑咬")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	run.get_viewport().push_input(escape, true)
	assert_bool(book.visible).is_false()
	assert_bool(settings.is_menu_open()).is_true()
	assert_bool(get_tree().paused).is_true()
	get_tree().paused = false



func test_rest_draft_before_signing() -> void:
	var root := _root
	var store := SettlementCoordinator.new(root)
	assert_int(MetaSaveStore.new(root).credit(0, "rest", 55)).is_equal(OK)
	for id in [1, 2, 3, 7, 8, 20]:
		assert_int(store.purchase_node(id)).is_equal(OK)
	var run := scene_runner(auto_free(Fixture.instantiate(root))).scene() as RunController
	assert_int(run.start_run(1, 2)).is_equal(OK)
	for i in RouteGenerator.NODES_PER_FLOOR:
		assert_bool(run.select_node(0, i)).is_true()
		var type: String = run.get_route()[i].type
		if type == RouteGenerator.TYPE_REST:
			assert_bool(run.submit_rest_draft()).is_true()
			_assert_seen_offers(store, run.get_offered_contracts())
			return
		if type in RunController.COMBAT_TYPES:
			var room := run.get_current_room()
			room.parameters.edit("enemy.death_fade_ticks", 2)
			assert_bool(await Battle.win_node(room, run, type, 0)).is_true()
			assert_bool(run.choose_contract(0)).is_true()
		else:
			assert_bool(run.submit_node_option_leave()).is_true()
	fail("未找到安定点")
