extends GdUnitTestSuite


func _contract(contract_id: String) -> Dictionary:
	for contract: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		if contract["id"] == contract_id:
			return contract
	return {}


func _at_rest(contracts: Array, health: int = 1) -> RunState:
	var marks: Array = []
	for contract: Dictionary in contracts:
		marks.append(contract["mark"])
		if contract["negative_mark"] is Dictionary:
			var negative: Dictionary = contract["negative_mark"].duplicate(true)
			negative["polarity"] = "negative"
			marks.append(negative)
	# 从缺少已用字段的旧快照进入休息处。
	var state := RunState.from_snapshot({
		"seed_value": 11,
		"floor_index": 0,
		"node_index": 5,
		"health": health,
		"selected_marks": marks,
	})
	assert_bool(state.begin_node_option()).is_true()
	return state


func test_legacy_and_locked_rest_cannot_draft_even_when_other_actions_are_free() -> void:
	for scope in [RunContent.legacy(), RunContent.opening()]:
		var opening := _at_rest([], 1).snapshot()
		opening.run_start_snapshot = scope
		var state := RunState.from_snapshot(opening)
		assert_bool(state.grant_benediction(RunState.BENEDICTION_REST_ANY)).is_true()
		var exposed := state.run_start_snapshot
		exposed.unlocked_gameplay_nodes.append(20)
		assert_bool(state.begin_rest_draft()).is_false()
		assert_bool(state.commit_rest_heal()).is_true()


func test_rest_draft_locks_other_actions_across_reload_and_preserves_pity() -> void:
	var opening := _at_rest([], 1).snapshot()
	opening.run_start_snapshot = RunContent.opening([20])
	opening.pity_offset_permille = 30
	var state := RunState.from_snapshot(opening)
	assert_bool(state.begin_rest_draft()).is_true()
	var offers: Array = state.rest_contracts()
	assert_array(offers).has_size(3)
	var restored := RunState.from_snapshot(state.snapshot())
	assert_array(restored.rest_contracts()).is_equal(offers)
	assert_bool(restored.begin_rest_draft()).is_false()
	assert_bool(restored.commit_rest_heal()).is_false()
	assert_bool(restored.commit_node_leave()).is_false()
	assert_bool(restored.commit_rest_contract(offers[0].id)).is_true()
	assert_bool(restored.is_node_settled()).is_true()
	assert_int(restored.pity_offset_permille).is_equal(30)


func test_rest_any_can_enhance_new_gift_then_heal_without_redrawing() -> void:
	var opening := _at_rest([], 1).snapshot()
	opening.run_start_snapshot = RunContent.opening([20])
	var state := RunState.from_snapshot(opening)
	assert_bool(state.grant_benediction(RunState.BENEDICTION_REST_ANY)).is_true()
	assert_bool(state.begin_rest_draft()).is_true()
	var cards := state.rest_contracts()
	var ids := {}
	for card in cards:
		ids[card.id] = true
	assert_int(ids.size()).is_equal(3)
	var other := RunState.from_snapshot(opening)
	other.pity_offset_permille = ContractDraft.OFFSET_CAP_PERMILLE
	assert_bool(other.begin_rest_draft()).is_true()
	assert_array(other.rest_contracts()).is_equal(cards)
	for card in cards:
		if card.rarity != "epic":
			assert_bool(state.commit_rest_contract(card.id)).is_true()
			break
	assert_bool(state.commit_rest_enhance(0)).is_true()
	assert_bool(state.commit_rest_heal()).is_true()
	assert_bool(state.commit_rest_heal()).is_false()
	assert_bool(state.commit_rest_enhance(0)).is_false()
	assert_bool(state.begin_rest_draft()).is_false()
	assert_bool(state.commit_node_leave()).is_true()


func test_heal_rounds_up_from_effective_max_and_clamps_at_full_health() -> void:
	var contract := _contract("max_health_common")
	var injured := _at_rest([contract])
	assert_int(injured.effective_max_health()).is_equal(33)
	assert_int(RunState.rest_heal_amount(33)).is_equal(10)
	assert_bool(injured.commit_rest_heal()).is_true()
	assert_int(injured.health).is_equal(11)
	assert_bool(injured.is_node_settled()).is_true()
	assert_bool(injured.commit_rest_enhance(0)).is_false()

	var near_full := _at_rest([contract], 32)
	assert_bool(near_full.commit_rest_heal()).is_true()
	assert_int(near_full.health).is_equal(33)

	var full := _at_rest([contract], 33)
	assert_bool(full.commit_rest_heal()).is_false()
	assert_bool(full.rest_heal_used()).is_false()
	assert_bool(full.commit_rest_enhance(0)).is_true()
	assert_int(full.effective_max_health()).is_equal(36)
	assert_int(full.health).is_equal(36)


func test_upgrade_changes_only_chosen_copy_and_preserves_negative_marks() -> void:
	var contract := _contract("float_fall_common")
	var state := _at_rest([contract, contract])
	var original_negatives := state.negative_marks
	var negatives := original_negatives.duplicate(true)
	var original_sibling: Dictionary = state.positive_marks[0].duplicate(true)
	assert_bool(state.commit_rest_enhance(-1)).is_false()
	assert_bool(state.commit_rest_enhance(2)).is_false()
	assert_bool(state.commit_rest_enhance(1)).is_true()
	assert_dict(state.positive_marks[0]).is_equal(original_sibling)
	assert_float(state.positive_marks[1]["amount"]).is_equal(-0.12)
	assert_str(state.positive_marks[1]["rarity"]).is_equal("rare")
	assert_str(state.positive_marks[1]["source_contract_id"]).is_equal("float_fall_rare")
	assert_float(state.selected_marks[0]["amount"]).is_equal(-0.08)
	assert_float(state.selected_marks[2]["amount"]).is_equal(-0.12)
	assert_bool(is_same(state.negative_marks, original_negatives)).is_true()
	assert_array(state.negative_marks).is_equal(negatives)
	assert_dict(state.selected_marks[1]).is_equal(negatives[0])
	assert_dict(state.selected_marks[3]).is_equal(negatives[1])
	assert_bool(state.is_node_settled()).is_true()


func test_catalog_uses_numeric_tiers_and_capped_id_is_unavailable() -> void:
	var common := _contract("move_speed_common")
	var rare := _contract("move_speed_rare")
	var epic := _contract("move_speed_epic")
	var next := ContractDraft.next_mark_contract([epic, common, rare], common["mark"])
	assert_str(next["id"]).is_equal("move_speed_rare")
	var state := _at_rest([common, epic])
	assert_array(state.rest_enhance_options()).is_empty()
	assert_bool(state.commit_rest_enhance(0)).is_false()
	assert_bool(state.commit_rest_enhance(1)).is_false()
	assert_bool(state.is_node_option_pending()).is_true()
	assert_bool(state.commit_node_leave()).is_true()


func test_rest_any_limits_each_action_across_snapshots_and_resets_at_next_rest() -> void:
	var state := _at_rest([_contract("max_health_common")], 8)
	assert_bool(state.grant_benediction(RunState.BENEDICTION_REST_ANY)).is_true()
	assert_bool(state.commit_rest_enhance(0)).is_true()
	assert_int(state.effective_max_health()).is_equal(36)
	assert_int(state.health).is_equal(11)
	var saved := state.snapshot()
	state = RunState.from_snapshot(saved)
	assert_dict(state.snapshot()).is_equal(saved)
	assert_bool(state.commit_rest_enhance(0)).is_false()
	assert_bool(state.commit_rest_heal()).is_true()
	assert_int(state.health).is_equal(22)
	saved = state.snapshot()
	state = RunState.from_snapshot(saved)
	assert_dict(state.snapshot()).is_equal(saved)
	assert_bool(state.commit_rest_heal()).is_false()
	assert_bool(state.is_node_option_pending()).is_true()
	assert_bool(state.is_node_settled()).is_false()
	assert_bool(state.advance_to(0, 6)).is_false()
	assert_bool(state.commit_node_leave()).is_true()
	assert_bool(state.begin_node_option()).is_false()

	var route := RouteGenerator.generate(state.seed_value)
	for floor in 2:
		var start := 6 if floor == 0 else 0
		for node in range(start, RouteGenerator.NODES_PER_FLOOR):
			var type: String = RouteGenerator.node_at(route, floor, node)["type"]
			assert_bool(state.advance_to(floor, node)).is_true()
			if type == RouteGenerator.TYPE_REST:
				assert_bool(state.begin_node_option()).is_true()
				assert_bool(state.commit_rest_heal()).is_true()
				assert_bool(state.commit_rest_enhance(0)).is_true()
				assert_float(state.positive_marks[0]["amount"]).is_equal(0.3)
				assert_bool(state.commit_node_leave()).is_true()
				state.reset(11)
				assert_bool(state.rest_heal_used()).is_false()
				assert_bool(state.rest_enhance_used()).is_false()
				return
			if type in RunState.COMBAT_NODE_TYPES:
				state.begin_battle()
				assert_bool(state.report_battle_result(true)).is_true()
				if type == RouteGenerator.TYPE_BOSS:
					assert_bool(state.commit_weapon_reselect()).is_true()
				else:
					assert_bool(state.claim_reward(state.pending_reward_id(), [])).is_true()
			else:
				assert_bool(state.begin_node_option()).is_true()
				assert_bool(state.commit_node_leave()).is_true()
	fail("第 2 层缺少休息处")


func test_mechanic_enhancement_keeps_the_claim_and_uses_one_fixed_rarity() -> void:
	var contract := _contract("longsword_guard_barrier")
	var state := RunState.new(11, [], "longsword", [3])
	assert_bool(state.advance_to(0, 0)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	assert_bool(state.claim_contract_reward(state.pending_reward_id(), contract)).is_true()
	var claim: int = state.positive_marks[0]["claim_id"]
	assert_int(state.negative_marks[0]["claim_id"]).is_equal(claim)
	var snapshot := state.snapshot()
	snapshot["node_index"] = 5
	snapshot["current_node_type"] = RouteGenerator.TYPE_REST
	snapshot["node_settled"] = false
	state = RunState.from_snapshot(snapshot)
	assert_bool(state.begin_node_option()).is_true()
	var next: Dictionary = state.rest_enhance_options()[0]["contract"]
	assert_int(int(next["params"]["barrier_hp"])).is_equal(3)
	assert_bool(state.commit_rest_enhance(0)).is_true()
	var held: Dictionary = RunState.from_snapshot(state.snapshot()).positive_marks[0]
	assert_int(held["claim_id"]).is_equal(claim)
	assert_str(held["source_contract_id"]).is_equal(contract["id"])
	assert_str(held["rarity"]).is_equal("rare")
	assert_bool(held["enhanced"]).is_true()
	assert_dict(ContractDraft.next_mark_contract([contract], held)).is_empty()
