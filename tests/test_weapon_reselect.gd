extends GdUnitTestSuite

const RUN_SCENE := preload("res://scenes/run/run.tscn")
const SLOT := 1

var _catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)


func _contract(id: String) -> Dictionary:
	for contract: Dictionary in _catalog:
		if contract["id"] == id:
			return contract
	return {}


func _pending_reward(weapon_id: String, ids: Array) -> RunState:
	var state := RunState.new(1, [], weapon_id, [3, 5, 6, 18, 19])
	state.advance_to(0, 0)
	state.begin_battle()
	state.report_battle_result(true)
	for id: String in ids:
		state.claim_contract_reward(state.pending_reward_id(), _contract(id), true)
		var snapshot := state.snapshot()
		snapshot["reward_pending"] = true
		snapshot["node_settled"] = false
		state = RunState.from_snapshot(snapshot)
	return state


func test_reward_replaces_both_marks_of_the_old_source_and_keeps_other_slot() -> void:
	var state := _pending_reward("staff", ["staff_super_beam", "staff_accelerando"])
	assert_bool(state.claim_contract_reward(state.pending_reward_id(), _contract("staff_ice_lance"))).is_true()
	assert_array(state.all_marks().map(func(mark: Dictionary) -> String: return mark["id"])).is_equal([
		"staff_accelerando_up", "staff_ice_lance_up", "staff_accelerando_down", "staff_ice_lance_down",
	])
	assert_array(state.selected_marks.map(func(mark: Dictionary) -> String: return mark["id"])).is_equal([
		"staff_accelerando_up", "staff_accelerando_down", "staff_ice_lance_up", "staff_ice_lance_down",
	])


func _ready_to_swap(weapon_id: String, ids: Array) -> RunState:
	var state := _pending_reward(weapon_id, ids)
	var snapshot := state.snapshot()
	snapshot["floor_index"] = 0
	snapshot["node_index"] = 7
	snapshot["current_node_type"] = RouteGenerator.TYPE_BOSS
	snapshot["reward_pending"] = false
	snapshot["weapon_reselect_pending"] = true
	snapshot["floors_cleared"] = 1
	return RunState.from_snapshot(snapshot)


func test_swap_preserves_enhanced_and_purified_claim_and_rejects_invalid_selection() -> void:
	var state := _ready_to_swap("longsword", ["longsword_heavy_slash", "longsword_blade_wave"])
	var snapshot := state.snapshot()
	var positive: Dictionary = snapshot["positive_marks"][0]
	positive["enhanced"] = true
	positive["amount"] = 1.0
	positive["negative_purified"] = true
	snapshot["negative_marks"].pop_front()
	state = RunState.from_snapshot(snapshot)
	assert_bool(state.has_method("preview_weapon_reselect")).is_true()
	if not state.has_method("preview_weapon_reselect"):
		return
	var preview: Dictionary = state.call("preview_weapon_reselect", "bow")
	assert_int(preview["points"]).is_greater(0)
	assert_array(preview["candidates"]).has_size(6)
	assert_bool(state.call("commit_weapon_reselect", "bow", ["staff_super_beam"])).is_false()
	assert_dict(state.snapshot()).is_equal(snapshot)
	assert_bool(state.call("commit_weapon_reselect", "bow")).is_true()
	assert_str(state.weapon_id).is_equal("bow")
	assert_str(state.initial_weapon_id).is_equal("longsword")
	assert_array(state.negative_marks).is_empty()
	assert_array(state.positive_marks).has_size(1)
	var converted: Dictionary = state.positive_marks[0]
	assert_str(converted["source_contract_id"]).is_equal("bow_heavy_shot")
	assert_int(converted["claim_id"]).is_equal(positive["claim_id"])
	assert_bool(converted["enhanced"] and converted["negative_purified"]).is_true()
	assert_float(converted["amount"]).is_equal(1.0)
	assert_bool(state.call("commit_weapon_reselect", "longsword")).is_false()
	assert_int(state.currency).is_equal(snapshot["currency"])

func test_bow_reward_cancel_keeps_offer_then_confirm_grants_rapid_shot() -> void:
	var state := _pending_reward("bow", ["bow_scatter_shot", "bow_heavy_shot"])
	var view := auto_free(load("res://scenes/ui/contract_view.tscn").instantiate()) as ContractView
	add_child(view)
	var rapid := _contract("bow_rapid_shot")
	view.show_contracts([rapid], state)
	view.contract_chosen.connect(func(_id: String) -> void:
		assert_bool(state.claim_contract_reward(state.pending_reward_id(), rapid, view.is_conflict_confirmed())).is_true()
	)
	var before := state.snapshot()
	assert_bool(state.claim_contract_reward(state.pending_reward_id(), rapid)).is_false()
	assert_bool(view.choose(0)).is_true()
	var dialog := view.get_node("ConflictDialog") as ContractConflictDialog
	assert_bool(dialog.visible).is_true()
	assert_str(dialog.get_message()).contains("散雨射击")
	assert_str(dialog.get_message()).contains("沉重射击")
	dialog.dismiss()
	assert_bool(view.is_choosable()).is_true()
	assert_dict(state.snapshot()).is_equal(before)
	assert_bool(view.choose(0)).is_true()
	dialog.confirm()
	assert_bool(dialog.visible).is_false()
	assert_bool(view.is_choosable()).is_false()
	assert_array(state.positive_marks).has_size(3)


func test_staff_reward_preview_labels_the_occupied_charge_slot() -> void:
	var state := _pending_reward("staff", ["staff_super_beam", "staff_accelerando"])
	var view := auto_free(load("res://scenes/ui/contract_view.tscn").instantiate()) as ContractView
	add_child(view)
	view.show_contracts([_contract("staff_ice_lance")], state)
	assert_str(view.get_card_text(0, "Replacement")).is_equal("将替换 超能光束")


func test_swap_keeps_the_strongest_target_id_and_counts_a_duplicate_surplus_once() -> void:
	var state := _ready_to_swap("longsword", [
		"longsword_heavy_slash", "longsword_blade_wave", "longsword_blade_wave",
	])
	var snapshot := state.snapshot()
	var existing: Dictionary = _contract("bow_heavy_shot")["mark"].duplicate(true)
	existing.merge({
		"claim_id": 4, "source_contract_id": "bow_heavy_shot", "rarity": "epic",
		"enhanced": true, "amount": 1.0, "negative_purified": true,
	}, true)
	snapshot["positive_marks"].append(existing)
	snapshot["next_claim_id"] = 5
	state = RunState.from_snapshot(snapshot)
	var preview := state.preview_weapon_reselect("bow")
	assert_int(preview["points"]).is_equal(6)
	assert_array(preview["positive_marks"]).has_size(1)
	assert_int(preview["positive_marks"][0]["claim_id"]).is_equal(4)
	assert_float(preview["positive_marks"][0]["amount"]).is_equal(1.0)
	assert_array(preview["converted"]).is_empty()


func test_bow_carryover_cancel_keeps_points_and_confirm_selects_without_committing() -> void:
	var state := _ready_to_swap("longsword", [
		"longsword_heavy_slash", "longsword_blade_wave", "longsword_guard_barrier",
	])
	var rapid_index := -1
	var snapshot := state.snapshot()
	for seed in range(1, 100):
		snapshot["seed_value"] = seed
		state = RunState.from_snapshot(snapshot)
		var candidates: Array = state.preview_weapon_reselect("bow")["candidates"]
		for index in candidates.size():
			if candidates[index]["contract"]["id"] == "bow_rapid_shot":
				rapid_index = index
				break
		if rapid_index >= 0:
			break
	assert_int(rapid_index).is_greater_equal(0)
	var view := auto_free(load("res://scenes/ui/weapon_reselect_view.tscn").instantiate()) as WeaponReselectView
	add_child(view)
	view.show_reselect(state)
	view.begin_reshape()
	assert_bool(view.select_target("bow")).is_true()
	assert_bool(view.select_candidate(rapid_index)).is_true()
	var dialog := view.get_node("ConflictDialog") as ContractConflictDialog
	assert_bool(dialog.visible).is_true()
	assert_str(dialog.get_message()).contains("沉重射击")
	_tap_dialog_button(dialog, "Cancel")
	assert_str(view.get_body_text()).contains("剩余 12")
	assert_bool(view.select_candidate(rapid_index)).is_true()
	_tap_dialog_button(dialog, "Confirm")
	assert_str(view.get_body_text()).contains("剩余 4")
	assert_str(state.weapon_id).is_equal("longsword")
	assert_bool(state.commit_weapon_reselect("bow", ["bow_rapid_shot"])).is_false()
	view.submitted.connect(func(target: String, ids: Array[String], confirmed: Array[String]) -> void:
		assert_bool(state.commit_weapon_reselect(target, ids, confirmed)).is_true()
	)
	assert_bool(view.submit_confirm()).is_true()
	assert_str(state.weapon_id).is_equal("bow")
	assert_bool(view.submit_confirm()).is_false()
	assert_array(state.contract_conflicts(_contract("bow_bloom_shot"))).is_equal(["绽放射击"])


func _tap_dialog_button(dialog: ContractConflictDialog, button_name: String) -> void:
	var button := dialog.find_child(button_name, true, false) as Button
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.pressed = pressed
		event.position = button.get_global_rect().get_center()
		button.get_viewport().push_input(event, true)

func test_shop_conflict_cancel_preserves_money_then_confirm_buys_the_perfect_shot() -> void:
	var state := RunState.new(5, [], "bow", [3, 5, 6, 18, 19])
	var shop := _advance_with_contracts(state, RouteGenerator.TYPE_SHOP, ["bow_rapid_shot"])
	assert_bool(state.advance_to(0, shop)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	var contract := _contract("bow_bloom_shot")
	var first: Dictionary = state.shop_slots()[0]
	first["contract"] = contract
	first["item_id"] = contract["id"]
	var price: int = first["price"]
	var view := auto_free(load("res://scenes/ui/shop_view.tscn").instantiate()) as ShopView
	add_child(view)
	view.show_shop(state)
	view.purchase_requested.connect(func(index: int, confirmed: bool) -> void:
		assert_bool(state.commit_shop_purchase(index, confirmed)).is_true()
		view.refresh_view()
	)
	var before := state.snapshot()
	assert_bool(state.commit_shop_purchase(0)).is_false()
	view.request_purchase(0)
	var dialog := view.get_node("ConflictDialog") as ContractConflictDialog
	assert_bool(dialog.visible).is_true()
	assert_str(dialog.get_message()).contains("绽放射击")
	dialog.dismiss()
	assert_dict(state.snapshot()).is_equal(before)
	view.request_purchase(0)
	dialog.confirm()
	assert_int(state.currency).is_equal(int(before["currency"]) - price)
	assert_bool(state.shop_slots()[0]["sold"]).is_true()
	assert_array(state.positive_marks).has_size(2)


func test_actual_rest_and_shop_actions_inherit_into_the_bow_counterpart() -> void:
	var state := RunState.new(5)
	var shop := _advance_with_contracts(state, RouteGenerator.TYPE_SHOP, ["longsword_heavy_slash"])
	assert_bool(state.advance_to(0, shop)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_shop_purify()).is_true()
	assert_bool(state.commit_node_leave()).is_true()
	var rest := _advance_with_contracts(state, RouteGenerator.TYPE_REST, [])
	assert_bool(state.advance_to(0, rest)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_rest_enhance(0)).is_true()
	var boss := _advance_with_contracts(state, RouteGenerator.TYPE_BOSS, [])
	assert_bool(state.advance_to(0, boss)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	var claim: int = state.positive_marks[0]["claim_id"]
	assert_bool(state.commit_weapon_reselect("bow")).is_true()
	assert_array(state.negative_marks).is_empty()
	assert_int(state.positive_marks[0]["claim_id"]).is_equal(claim)
	assert_str(state.positive_marks[0]["source_contract_id"]).is_equal("bow_heavy_shot")
	assert_bool(state.positive_marks[0]["enhanced"]).is_true()
	assert_bool(state.positive_marks[0]["negative_purified"]).is_true()


func _advance_with_contracts(state: RunState, stop_type: String, ids: Array[String]) -> int:
	var to_grant := ids.duplicate()
	for index in range(state.node_index + 1, RouteGenerator.NODES_PER_FLOOR):
		var node := RouteGenerator.node_at(state.get_route(), 0, index)
		if node["type"] == stop_type:
			return index
		assert_bool(state.advance_to(0, index)).is_true()
		if node["type"] in RunState.COMBAT_NODE_TYPES:
			state.begin_battle()
			assert_bool(state.report_battle_result(true)).is_true()
			var reward := state.pending_reward_id()
			if to_grant.is_empty():
				assert_bool(state.claim_reward(reward, [])).is_true()
			else:
				assert_bool(state.claim_contract_reward(reward, _contract(to_grant.pop_front()))).is_true()
		else:
			assert_bool(state.begin_node_option()).is_true()
			assert_bool(state.commit_node_leave()).is_true()
	return -1

func test_two_affordable_charge_offers_cannot_both_be_bought() -> void:
	var state := _ready_to_swap("bow", ["bow_rapid_shot", "bow_scatter_shot", "bow_sky_shot", "bow_bloom_shot"])
	var snapshot := state.snapshot()
	snapshot["floor_index"] = 1
	snapshot["floors_cleared"] = 2
	var chosen: Array[String] = []
	for seed in range(1, 100):
		snapshot["seed_value"] = seed
		state = RunState.from_snapshot(snapshot)
		var preview := state.preview_weapon_reselect("staff")
		chosen.clear()
		for candidate: Dictionary in preview["candidates"]:
			if candidate["contract"].get("exclusive_group") == "charge":
				chosen.append(candidate["contract"]["id"])
		if chosen.size() >= 2:
			break
	assert_int(chosen.size()).is_greater_equal(2)
	var preview := state.preview_weapon_reselect("staff")
	assert_int(preview["points"]).is_equal(24)
	assert_bool(state.commit_weapon_reselect("staff", chosen.slice(0, 2))).is_false()
	assert_dict(state.snapshot()).is_equal(snapshot)
	assert_bool(state.commit_weapon_reselect("staff", [chosen[0]])).is_true()
	assert_str(state.weapon_id).is_equal("staff")
	assert_int(state.currency).is_equal(snapshot["currency"])

func test_repeated_charge_reward_preserves_the_enhanced_purified_claim() -> void:
	var contract := _contract("staff_super_beam")
	var state := _pending_reward("staff", ["staff_super_beam"])
	var snapshot := state.snapshot()
	snapshot["positive_marks"][0]["amount"] = 1.0
	snapshot["positive_marks"][0]["enhanced"] = true
	snapshot["positive_marks"][0]["negative_purified"] = true
	snapshot["selected_marks"][0]["amount"] = 1.0
	snapshot["negative_marks"].clear()
	snapshot["selected_marks"].pop_back()
	state = RunState.from_snapshot(snapshot)
	var view := auto_free(load("res://scenes/ui/contract_view.tscn").instantiate()) as ContractView
	add_child(view)
	view.show_contracts([contract], state)
	assert_str(view.get_card_text(0, "Replacement")).is_equal("数值不变")
	assert_bool(state.claim_contract_reward(state.pending_reward_id(), contract)).is_true()
	assert_array(state.positive_marks).is_equal(snapshot["positive_marks"])
	assert_array(state.negative_marks).is_empty()
	assert_array(state.selected_marks).is_equal(snapshot["selected_marks"])
	assert_int(state.snapshot()["next_claim_id"]).is_equal(snapshot["next_claim_id"])


## 生产接缝：换武器全程单屏，且重复提交不生效（替代旧门禁把 commit 布尔映射成 1/99）。
func test_reselect_is_single_screen_and_duplicate_submit_is_rejected() -> void:
	var state := _ready_to_swap("longsword", ["longsword_heavy_slash"])
	var view := auto_free(
		load("res://scenes/ui/weapon_reselect_view.tscn").instantiate()
	) as WeaponReselectView
	add_child(view)
	view.show_reselect(state)
	assert_bool(view.visible).is_true()
	var visible_screens := 0
	for node: Node in get_tree().root.find_children("*", "", true, false):
		if node is WeaponReselectView and (node as WeaponReselectView).visible:
			visible_screens += 1
	assert_int(visible_screens).is_equal(1)

	# 视图层：一次提交后即锁定，重复提交返回 false。
	assert_bool(view.submit_continue()).is_true()
	assert_bool(view.submit_continue()).is_false()

	# 事务层：生产入口二次 commit 必须被拒，且快照不再变化。
	var pending_before_commit := state.snapshot()
	assert_bool(bool(pending_before_commit["weapon_reselect_pending"])).is_true()
	assert_bool(state.commit_weapon_reselect("")).is_true()
	var after_first := state.snapshot()
	assert_bool(state.commit_weapon_reselect("")).is_false()
	assert_dict(state.snapshot()).is_equal(after_first)
	assert_bool(bool(state.snapshot()["weapon_reselect_pending"])).is_false()


## 生产接缝：真实 RunController + 存档 + 换武器（非只点继续），前进地图并拒绝重复事件。
func test_run_controller_swap_advances_map_saves_weapon_and_rejects_duplicate_event() -> void:
	var temp := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if temp.is_empty():
		temp = ProjectSettings.globalize_path("res://reports")
	var root := temp.replace("\\", "/").path_join(
		"reselect-review-" + Crypto.new().generate_random_bytes(12).hex_encode()
	)
	assert_int(DirAccess.make_dir_recursive_absolute(root)).is_equal(OK)

	var state := _ready_to_swap("longsword", ["longsword_heavy_slash"])
	var timing := {"total_seconds": 0.0, "battle_seconds": 0.0, "non_battle_seconds": 0.0}
	var record := RunSaveCodec.encode(
		SLOT, "review-run", RunSaveCodec.WEAPON_RESELECT, 7, state, [], timing
	)
	var file := FileAccess.open(root.path_join("run_slot_1.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(record))
	file.close()

	var run := RUN_SCENE.instantiate() as RunController
	run.set_save_root(root)
	add_child(run)
	assert_int(run.resume_run(SLOT, record)).is_equal(OK)
	assert_bool(run.is_awaiting_weapon_reselect()).is_true()
	var view := run.get_node("WeaponReselectView") as WeaponReselectView
	assert_bool(view.visible).is_true()
	var visible_screens := 0
	for node: Node in run.find_children("*", "", true, false):
		if node is WeaponReselectView and (node as WeaponReselectView).visible:
			visible_screens += 1
	assert_int(visible_screens).is_equal(1)

	# 真实换武器（不是 continue），提交后视图关闭、存档武器更新、地图前进。
	view.begin_reshape()
	assert_bool(view.select_target("bow")).is_true()
	assert_bool(view.submit_confirm()).is_true()
	assert_bool(view.visible).is_false()
	assert_str(run.get_run_state().weapon_id).is_equal("bow")
	assert_str(run.get_run_state().initial_weapon_id).is_equal("longsword")
	var stored := RunSaveCodec.store(root, SLOT).read()
	assert_int(stored.status).is_equal(SaveStore.Status.OK)
	assert_str(str(stored.envelope["payload"]["resume_phase"])).is_equal(RunSaveCodec.MAP)
	assert_str(str(stored.envelope["payload"]["run_state"]["weapon_id"])).is_equal("bow")
	assert_bool(run.select_node(1, 0)).is_true()

	# 重复事件：直接从生产视图发出第二个 submitted 信号，必须被真实信号连接的防重拒绝；
	# 比较完整 checkpoint（全部字段 + revision），不只比较武器 ID。
	var state_before_dup := run.get_run_state().snapshot()
	var save_before_dup := RunSaveCodec.store(root, SLOT).read()
	var envelope_before := JSON.stringify(save_before_dup.envelope)
	var dup_ids: Array[String] = []
	view.submitted.emit("bow", dup_ids, dup_ids)
	assert_dict(run.get_run_state().snapshot()).is_equal(state_before_dup)
	var save_after_dup := RunSaveCodec.store(root, SLOT).read()
	assert_str(JSON.stringify(save_after_dup.envelope)).is_equal(envelope_before)
	assert_int(int(save_after_dup.envelope.get("revision", -1))).is_equal(
		int(save_before_dup.envelope.get("revision", -1))
	)
	assert_bool(view.submit_confirm()).is_false()
	assert_bool(run.continue_weapon_reselect()).is_false()
	assert_bool(run.is_awaiting_weapon_reselect()).is_false()

	run.free()
	for file_name in DirAccess.get_files_at(root):
		assert_int(DirAccess.remove_absolute(root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(root)).is_equal(OK)


func _at_rest(ids: Array) -> RunState:
	var marks: Array = []
	for id: String in ids:
		var contract := _contract(id)
		marks.append(contract["mark"])
		if contract["negative_mark"] is Dictionary:
			var negative: Dictionary = contract["negative_mark"].duplicate(true)
			negative["polarity"] = "negative"
			marks.append(negative)
	var state := RunState.from_snapshot({
		"seed_value": 11,
		"floor_index": 0,
		"node_index": 5,
		"health": 1,
		"selected_marks": marks,
	})
	assert_bool(state.begin_node_option()).is_true()
	return state


## 缓存不能把共享合同字典泄漏给调用方；改一份不能污染另一份或下一次预览。
func test_cached_rest_enhance_options_are_isolated_copies() -> void:
	var first := _at_rest(["attack_damage_common"])
	var first_options := first.rest_enhance_options()
	assert_bool(first_options.is_empty()).is_false()
	var leaked: Dictionary = first_options[0]["contract"]
	assert_bool(leaked.is_empty()).is_false()
	var original_rarity := str(leaked.get("rarity", ""))
	var original_amount := float(leaked.get("mark", {}).get("amount", 0.0))
	leaked["rarity"] = "mutated"
	var leaked_mark: Dictionary = leaked["mark"]
	leaked_mark["amount"] = 999.0

	var second := _at_rest(["attack_damage_common"])
	var second_options := second.rest_enhance_options()
	assert_bool(second_options.is_empty()).is_false()
	assert_str(str(second_options[0]["contract"]["rarity"])).is_equal(original_rarity)
	assert_float(float(second_options[0]["contract"]["mark"]["amount"])).is_equal_approx(
		original_amount, 0.0001
	)
	var again := first.rest_enhance_options()
	assert_float(float(again[0]["contract"]["mark"]["amount"])).is_equal_approx(
		original_amount, 0.0001
	)


func test_three_steps_backtrack_without_reroll_or_checkpoint_mutation() -> void:
	var state := _ready_to_swap("longsword", ["longsword_guard_barrier"])
	var before := state.snapshot()
	var view := auto_free(load("res://scenes/ui/weapon_reselect_view.tscn").instantiate()) as WeaponReselectView
	add_child(view)
	view.show_reselect(state)
	var reshape := view.get_node_or_null("Actions/Reshape") as Control
	assert_object(reshape).is_not_null()
	if reshape == null:
		return
	var bow := view.get_node("Actions/bow") as Button
	var back := view.get_node("Actions/Back") as Control
	assert_bool(bow.visible).is_false()
	var accept := InputEventAction.new()
	accept.action = "ui_accept"
	accept.pressed = true
	reshape.gui_input.emit(accept)
	assert_bool(bow.visible).is_true()
	assert_bool(view.get_continue_button().visible).is_false()
	back.gui_input.emit(accept)
	assert_bool(reshape.visible).is_true()
	reshape.gui_input.emit(accept)
	bow.pressed.emit()
	assert_bool(bow.visible).is_false()
	var first := view.get_preview()
	assert_array(first.candidates).is_not_empty()
	back.gui_input.emit(accept)
	assert_bool(view.submit_confirm()).is_false()
	bow.pressed.emit()
	assert_dict(view.get_preview()).is_equal(first)
	assert_dict(state.snapshot()).is_equal(before)
	view.show_reselect(state)
	assert_bool(reshape.visible).is_true()
	assert_dict(view.get_preview()).is_empty()
	assert_bool(view.submit_continue()).is_true()


func test_android_swap_taps_use_visible_actions_and_zero_point_preview() -> void:
	var view := auto_free(load("res://scenes/ui/weapon_reselect_view.tscn").instantiate()) as WeaponReselectView
	add_child(view)
	var submitted: Array[String] = []
	view.submitted.connect(func(target: String, _ids: Array[String], _confirmed: Array[String]) -> void:
		submitted.append(target)
	)
	for target: String in ["bow", "staff"]:
		view.show_reselect(_ready_to_swap("longsword", []))
		assert_bool(view.select_target(target)).is_false()
		_touch_at(Vector2(432, 196))
		_touch_at(Vector2(397 if target == "bow" else 551, 176))
		assert_str(view.get_body_text()).contains("对位转换 0").contains("折算点数 0")
		assert_bool(view.get_node("Actions/Candidate0").visible).is_false()
		_touch_at(Vector2(528, 330))
		assert_bool(view.is_locked()).is_true()
	assert_array(submitted).is_equal(["bow", "staff"])


func _touch_at(point: Vector2) -> void:
	for pressed in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = point
		touch.pressed = pressed
		get_viewport().push_input(touch, true)
