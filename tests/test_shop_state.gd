extends GdUnitTestSuite

## 商店驻留状态机、确定性抽样、折扣、净化与整架刷新（纯逻辑，无场景树）。

const SEED := 11


func _state_at_shop(currency: int = 500, run_seed: int = SEED, owned: Array = []) -> RunState:
	var state := RunState.from_snapshot({
		"seed_value": run_seed,
		"floor_index": 0,
		"node_index": 3,
		"current_node_type": RouteGenerator.TYPE_SHOP,
		"health": RunState.INITIAL_HEALTH,
		"currency": currency,
		"owned_benedictions": owned,
	})
	assert_bool(state.begin_node_option()).is_true()
	return state


func test_expanded_shelf_refreshes_all_four_contracts_and_sells_the_fourth() -> void:
	var state := RunState.from_snapshot({
		"seed_value": SEED, "floor_index": 0, "node_index": 3, "currency": 500,
		"current_node_type": RouteGenerator.TYPE_SHOP,
		"run_start_snapshot": RunContent.opening([21]),
	})
	assert_bool(state.begin_node_option()).is_true()
	var initial := state.shop_slots()
	assert_array(initial).has_size(7)
	var ids := initial.map(func(slot): return slot.item_id)
	assert_bool(state.commit_shop_refresh()).is_true()
	var refreshed := state.shop_slots()
	assert_array(refreshed.map(func(slot): return slot.category)).is_equal([
		"contract", "contract", "contract", "contract", "supplement", "supplement", "benediction"
	])
	for i in 4:
		assert_bool(refreshed[i].item_id in ids).is_false()
	var balance := state.currency
	assert_bool(state.commit_shop_purchase(3)).is_true()
	assert_int(state.currency).is_equal(balance - refreshed[3].price)
	assert_bool(state.commit_shop_purchase(3)).is_false()


func _find_slot(state: RunState, category: String, effect_type: String = "") -> int:
	var slots := state.shop_slots()
	for index in slots.size():
		var slot: Variant = slots[index]
		if not slot is Dictionary or str((slot as Dictionary).get("category", "")) != category:
			continue
		if effect_type.is_empty():
			return index
		var source: Variant = (slot as Dictionary).get("contract") if category == "contract" \
				else (slot as Dictionary).get("item")
		if not source is Dictionary:
			continue
		var effect: Variant = (source as Dictionary).get("effect")
		if category == "contract":
			effect = (source as Dictionary).get("mark")
		if effect is Dictionary and str((effect as Dictionary).get("effect", "")) == effect_type:
			return index
		if effect is Dictionary and str((effect as Dictionary).get("type", "")) == effect_type:
			return index
	return -1


func _shop_with_supplement(effect_type: String) -> RunState:
	for run_seed in range(0, 80):
		var state := _state_at_shop(500, run_seed)
		if _find_slot(state, "supplement", effect_type) >= 0:
			return state
	assert_bool(false).override_failure_message("找不到含 %s 的商店种子" % effect_type).is_true()
	return RunState.new(SEED)


func _negative(id: String = "jump_velocity_down", amount: float = -0.04) -> Dictionary:
	return {
		"id": id,
		"kind": "general",
		"effect": "player.jump_speed",
		"amount": amount,
		"source_contract_id": "max_health_common",
	}


func test_can_buy_shop_slot_shares_the_purchase_admission_rules() -> void:
	var state := _state_at_shop()
	assert_bool(state.can_buy_shop_slot(0)).is_true()
	assert_bool(state.commit_shop_purchase(0)).is_true()
	assert_bool(state.can_buy_shop_slot(0)).is_false()
	assert_bool(state.can_buy_shop_slot("missing_item")).is_false()

	var broke := _state_at_shop(0)
	assert_bool(broke.can_buy_shop_slot(0)).is_false()

	var full := _shop_with_supplement("heal")
	var heal_index := _find_slot(full, "supplement", "heal")
	assert_bool(full.can_buy_shop_slot(heal_index)).is_false()


func test_shop_generation_is_deterministic_and_has_three_plus_two_plus_one_slots() -> void:
	var first := _state_at_shop()
	var second := _state_at_shop()
	assert_dict(first.shop_state).is_equal(second.shop_state)
	assert_int(first.shop_slots().size()).is_equal(6)

	var categories := []
	for slot: Variant in first.shop_slots():
		assert_bool(slot is Dictionary).is_true()
		categories.append(str((slot as Dictionary).get("category", "")))
	assert_array(categories).is_equal([
		"contract", "contract", "contract", "supplement", "supplement", "benediction",
	])
	for index in 3:
		var contract: Dictionary = first.shop_slots()[index]["contract"]
		var price := int(first.shop_slots()[index]["price"])
		assert_int(price).is_between(
			ShopRules.contract_price_min(), ShopRules.contract_price_max()
		)
		assert_str(str(contract.get("id", ""))).is_not_empty()
	for index in [3, 4]:
		var price := int(first.shop_slots()[index]["price"])
		assert_int(price).is_between(
			ShopRules.supplement_price_min(), ShopRules.supplement_price_max()
		)
	var benediction_price := int(first.shop_slots()[5]["price"])
	assert_int(benediction_price).is_between(
		ShopRules.benediction_price_min(), ShopRules.benediction_price_max()
	)


func test_contract_purchase_tracks_marks_and_keeps_residency_until_leave() -> void:
	var state := _state_at_shop()
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)
	var price := int(state.shop_slots()[0]["price"])
	var contract: Dictionary = state.shop_slots()[0]["contract"]

	assert_bool(state.commit_shop_purchase(0)).is_true()
	assert_int(changes[0]).is_equal(1)
	assert_int(state.currency).is_equal(500 - price)
	assert_bool(bool(state.shop_slots()[0]["sold"])).is_true()
	assert_bool(state.is_node_option_pending()).is_true()
	assert_bool(state.is_node_settled()).is_false()
	assert_bool(state.advance_to(0, 4)).is_false()
	assert_int(state.positive_marks.size()).is_equal(1)
	assert_str(state.positive_marks[0]["source_contract_id"]).is_equal(str(contract["id"]))
	assert_bool(state.is_contract_value_unchanged(contract)).is_true()

	assert_bool(state.commit_shop_purchase(0)).is_false()
	assert_int(changes[0]).is_equal(1)
	assert_bool(state.commit_node_leave()).is_true()
	assert_bool(state.is_node_settled()).is_true()
	assert_dict(state.shop_state).is_empty()
	assert_int(changes[0]).is_equal(2)


func test_instant_heal_supplement_heals_once_and_rejects_at_full_health() -> void:
	var state := _shop_with_supplement("heal")
	var index := _find_slot(state, "supplement", "heal")
	state.health = 5
	var price := int(state.shop_slots()[index]["price"])
	var before := state.health
	assert_bool(state.commit_shop_purchase(index)).is_true()
	assert_int(state.health).is_greater(before)
	assert_int(state.currency).is_equal(500 - price)
	assert_bool(state.is_node_option_pending()).is_true()
	assert_int(state.active_supplements.size()).is_zero()

	var full := _shop_with_supplement("heal")
	var full_index := _find_slot(full, "supplement", "heal")
	var full_before := full.snapshot()
	assert_bool(full.commit_shop_purchase(full_index)).is_false()
	assert_dict(full.snapshot()).is_equal(full_before)


func test_next_battle_supplement_is_consumed_after_one_battle() -> void:
	var state := _shop_with_supplement("next_attack_damage")
	var index := _find_slot(state, "supplement", "next_attack_damage")
	assert_bool(state.commit_shop_purchase(index)).is_true()
	assert_int(state.active_supplements.size()).is_equal(1)
	assert_str(state.active_supplements[0]["scope"]).is_equal("next_battle")
	assert_bool(state.commit_node_leave()).is_true()
	assert_bool(state.advance_to(0, 4, RouteGenerator.TYPE_ELITE)).is_true()

	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	assert_array(state.active_supplements).is_empty()


func test_current_floor_supplement_survives_a_battle_and_clears_on_next_floor() -> void:
	var state := _shop_with_supplement("floor_damage_reduction")
	var index := _find_slot(state, "supplement", "floor_damage_reduction")
	assert_bool(state.commit_shop_purchase(index)).is_true()
	assert_str(state.active_supplements[0]["scope"]).is_equal("current_floor")
	assert_bool(state.commit_node_leave()).is_true()
	assert_bool(state.advance_to(0, 4, RouteGenerator.TYPE_ELITE)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	assert_int(state.active_supplements.size()).is_equal(1)

	var crossing := RunState.from_snapshot({
		"seed_value": SEED,
		"floor_index": 0,
		"node_index": 7,
		"current_node_type": RouteGenerator.TYPE_BOSS,
		"battle_consumed": true,
		"node_settled": true,
		"active_supplements": [{
			"id": "supplement_guard_floor",
			"effect": "floor_damage_reduction",
			"amount": 0.2,
			"scope": "current_floor",
		}],
	})
	assert_bool(crossing.advance_to(1, 0)).is_true()
	assert_array(crossing.active_supplements).is_empty()


func test_benediction_shelf_excludes_owned_and_turns_empty_when_all_owned() -> void:
	var owned := RunState.BENEDICTION_SHOP_DISCOUNT
	var state := _state_at_shop(500, SEED, [owned])
	var slot: Variant = state.shop_slots()[5]
	assert_bool(slot is Dictionary).is_true()
	assert_str(str((slot as Dictionary).get("item_id", ""))).is_not_equal(owned)

	var all_owned := _state_at_shop(500, SEED, ShopItems.benediction_ids())
	assert_int(all_owned.shop_slots().size()).is_equal(6)
	assert_bool(all_owned.shop_slots()[5] == null).is_true()
	assert_bool(all_owned.shop_can_purify()).is_false()


func test_shop_discount_reduces_prices_with_a_floor_of_half() -> void:
	var state := _state_at_shop(500, SEED, [RunState.BENEDICTION_SHOP_DISCOUNT])
	assert_float(state.shop_discount_multiplier()).is_equal_approx(0.8, 0.0001)
	for slot: Dictionary in state.shop_slots():
		if slot.is_empty():
			continue
		assert_int(int(slot["price"])).is_equal(
			ShopInventory.discounted_price(int(slot["base_price"]), 0.8)
		)
	var price := int(state.shop_slots()[0]["price"])
	assert_bool(state.commit_shop_purchase(0)).is_true()
	assert_int(state.currency).is_equal(500 - price)

	# 同店买到折扣赐福后，未售商品立即按新折扣重新标价。
	var mid_shop := _state_at_shop(500)
	var discount_index := _find_slot(mid_shop, "benediction")
	if discount_index >= 0 and str(mid_shop.shop_slots()[discount_index]["item_id"]) \
			== RunState.BENEDICTION_SHOP_DISCOUNT:
		var contract_index := 0
		var old_price := int(mid_shop.shop_slots()[contract_index]["price"])
		assert_bool(mid_shop.commit_shop_purchase(discount_index)).is_true()
		assert_int(int(mid_shop.shop_slots()[contract_index]["price"])).is_less(old_price)

	var stacked := [RunState.BENEDICTION_SHOP_DISCOUNT, RunState.BENEDICTION_SHOP_DISCOUNT,
		RunState.BENEDICTION_SHOP_DISCOUNT, RunState.BENEDICTION_SHOP_DISCOUNT]
	assert_float(ShopInventory.discount_multiplier(stacked)).is_equal_approx(0.5, 0.0001)


func test_purify_removes_only_the_selected_negative_mark_and_raises_price() -> void:
	var state := _state_at_shop()
	var positive := {
		"id": "max_health_up",
		"kind": "general",
		"effect": "player.max_health",
		"amount": 0.2,
		"source_contract_id": "max_health_rare",
	}
	var first := _negative()
	var second := _negative("move_speed_down", -0.04)
	second["effect"] = "player.max_speed"
	state.positive_marks = [positive]
	state.negative_marks = [first, second]
	state.selected_marks = [positive, first, second]
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)

	assert_int(state.current_shop_purify_price()).is_equal(25)
	assert_bool(state.shop_can_purify()).is_true()
	assert_bool(state.commit_shop_purify(0)).is_true()
	assert_int(state.currency).is_equal(475)
	assert_int(state.purify_count).is_equal(1)
	assert_bool(state.shop_purified_here()).is_true()
	assert_bool(state.is_node_option_pending()).is_true()
	assert_int(state.negative_marks.size()).is_equal(1)
	assert_str(state.negative_marks[0]["id"]).is_equal("move_speed_down")
	assert_int(state.positive_marks.size()).is_equal(1)
	assert_int(state.selected_marks.size()).is_equal(2)
	assert_int(changes[0]).is_equal(1)

	var after_first := state.snapshot()
	assert_bool(state.commit_shop_purify(0)).is_false()
	assert_dict(state.snapshot()).is_equal(after_first)
	assert_int(changes[0]).is_equal(1)
	assert_int(state.current_shop_purify_price()).is_equal(50)


func test_purify_without_negative_marks_is_rejected_without_changes() -> void:
	var state := _state_at_shop()
	var before := state.snapshot()
	assert_bool(state.shop_can_purify()).is_false()
	assert_bool(state.commit_shop_purify(0)).is_false()
	assert_dict(state.snapshot()).is_equal(before)


func test_refresh_replaces_all_six_slots_and_costs_once_per_shop() -> void:
	var state := _state_at_shop()
	var old_ids := []
	for slot: Dictionary in state.shop_slots():
		old_ids.append(str(slot["item_id"]))
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)

	assert_bool(state.commit_shop_refresh()).is_true()
	assert_int(state.currency).is_equal(500 - ShopRules.refresh_cost())
	assert_int(state.shop_refresh_count()).is_equal(1)
	assert_int(changes[0]).is_equal(1)
	assert_int(state.shop_slots().size()).is_equal(6)
	for slot: Dictionary in state.shop_slots():
		assert_bool(old_ids.has(str(slot["item_id"]))).is_false()
		assert_bool(bool(slot["sold"])).is_false()
	assert_bool(state.is_node_option_pending()).is_true()

	var after_refresh := state.snapshot()
	assert_bool(state.commit_shop_refresh()).is_false()
	assert_bool(state.shop_can_refresh()).is_false()
	assert_dict(state.snapshot()).is_equal(after_refresh)
	assert_int(changes[0]).is_equal(1)

	assert_bool(state.commit_node_leave()).is_true()
	var restored := RunState.from_snapshot(after_refresh)
	assert_int(restored.shop_refresh_count()).is_equal(1)
	assert_bool(restored.is_node_option_pending()).is_true()
	assert_dict(restored.snapshot()).is_equal(after_refresh)


func test_refresh_never_offers_owned_benedictions() -> void:
	var ids := ShopItems.benediction_ids()
	# 只留 2 个未持有赐福：本店抽走其中一个，刷新只能抽另一个。
	var owned := ids.slice(2)
	var state := _state_at_shop(500, SEED, owned)
	assert_bool(state.commit_shop_refresh()).is_true()
	var slot: Variant = state.shop_slots()[5]
	assert_bool(slot is Dictionary).is_true()
	assert_bool(owned.has(str((slot as Dictionary).get("item_id", "")))).is_false()


func test_item_prices_are_drawn_from_each_items_own_range() -> void:
	for run_seed in range(0, 20):
		var state := _state_at_shop(500, run_seed)
		for index in [3, 4, 5]:
			var slot: Dictionary = state.shop_slots()[index]
			var item: Dictionary = slot["item"]
			var base_price := int(slot["base_price"])
			assert_int(base_price).is_between(
				int(item["price_min"]), int(item["price_max"])
			)
			assert_int(int(slot["price"])).is_equal(base_price)


func test_all_benedictions_owned_only_when_the_whole_pool_is_held() -> void:
	var state := _state_at_shop()
	var ids := ShopItems.benediction_ids()
	assert_bool(state.all_benedictions_owned()).is_false()
	state.owned_benedictions.assign(ids.slice(0, ids.size() - 1))
	assert_bool(state.all_benedictions_owned()).is_false()
	state.owned_benedictions.assign(ids)
	assert_bool(state.all_benedictions_owned()).is_true()


func test_contract_sampling_prefers_contracts_that_still_progress() -> void:
	var covered := {
		"id": "max_health_up",
		"kind": "general",
		"effect": "player.max_health",
		"amount": 0.3,
	}
	var state := RunState.from_snapshot({
		"seed_value": SEED,
		"floor_index": 0,
		"node_index": 3,
		"current_node_type": RouteGenerator.TYPE_SHOP,
		"health": RunState.INITIAL_HEALTH,
		"currency": 500,
		"positive_marks": [covered],
	})
	assert_bool(state.begin_node_option()).is_true()
	for index in 3:
		var contract: Dictionary = state.shop_slots()[index]["contract"]
		assert_bool(state.is_contract_value_unchanged(contract)).override_failure_message(
			"抽样仍给出完全无效的契约：" + str(contract.get("id", ""))
		).is_false()

	var candidate := {
		"id": "candidate",
		"mark": {"id": "max_health_up", "amount": 0.2},
	}
	assert_bool(ShopInventory.contract_is_value_unchanged(candidate, [covered])).is_true()
	var weaker := {
		"id": "weaker",
		"mark": {"id": "max_health_up", "amount": 0.1},
	}
	assert_bool(ShopInventory.contract_is_value_unchanged(weaker, [covered])).is_true()
	var equal := {
		"id": "equal",
		"mark": {"id": "max_health_up", "amount": 0.3},
	}
	assert_bool(ShopInventory.contract_is_value_unchanged(equal, [covered])).is_true()
	var other := {
		"id": "other",
		"mark": {"id": "move_speed_up", "amount": 0.2},
	}
	assert_bool(ShopInventory.contract_is_value_unchanged(other, [covered])).is_false()


func test_snapshot_round_trip_preserves_shop_purify_and_supplements() -> void:
	var state := _state_at_shop()
	state.negative_marks = [_negative()]
	state.selected_marks = [_negative()]
	assert_bool(state.commit_shop_refresh()).is_true()
	assert_bool(state.commit_shop_purify(0)).is_true()
	var index := _find_slot(state, "supplement", "next_attack_damage")
	if index < 0:
		index = _find_slot(state, "supplement", "floor_damage_reduction")
	if index >= 0:
		assert_bool(state.commit_shop_purchase(index)).is_true()

	var snap := state.snapshot()
	var restored := RunState.from_snapshot(snap)
	assert_dict(restored.snapshot()).is_equal(snap)
	assert_int(restored.purify_count).is_equal(1)
	assert_int(restored.shop_refresh_count()).is_equal(1)
	assert_bool(restored.shop_purified_here()).is_true()
	assert_bool(restored.is_node_option_pending()).is_true()
	assert_int(restored.active_supplements.size()).is_equal(state.active_supplements.size())


func test_purify_price_persists_across_shops_and_caps_at_one_hundred() -> void:
	var state := RunState.from_snapshot({
		"seed_value": SEED,
		"floor_index": 0,
		"node_index": 3,
		"current_node_type": RouteGenerator.TYPE_SHOP,
		"health": RunState.INITIAL_HEALTH,
		"currency": 500,
		"purify_count": 1,
		"negative_marks": [_negative()],
	})
	assert_bool(state.begin_node_option()).is_true()
	assert_int(state.current_shop_purify_price()).is_equal(50)
	assert_bool(state.commit_shop_purify(0)).is_true()
	assert_int(state.purify_count).is_equal(2)
	assert_int(state.currency).is_equal(450)
	assert_int(RunState.purify_price(3)).is_equal(100)
	assert_int(RunState.purify_price(4)).is_equal(100)


func test_battle_bounty_grants_extra_currency_on_every_win() -> void:
	var state := RunState.new(SEED)
	assert_bool(state.advance_to(0, 0)).is_true()
	assert_bool(state.grant_benediction(RunState.BENEDICTION_BATTLE_BOUNTY)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	assert_int(state.currency).is_equal(
		RunState.INITIAL_CURRENCY + RunState.COMBAT_CURRENCY_REWARD + 5
	)


func test_shop_actions_with_no_currency_leave_the_snapshot_untouched() -> void:
	var state := _state_at_shop(0)
	var before := state.snapshot()
	assert_bool(state.commit_shop_purchase(0)).is_false()
	assert_bool(state.commit_shop_refresh()).is_false()
	assert_bool(state.commit_shop_purify(0)).is_false()
	assert_dict(state.snapshot()).is_equal(before)
	assert_bool(state.is_node_option_pending()).is_true()
