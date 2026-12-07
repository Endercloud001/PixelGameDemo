extends GdUnitTestSuite

const SEED := 11


func _event_state(event_id: String, extra: Dictionary = {}) -> RunState:
	var data := {
		"seed_value": SEED, "floor_index": 0, "node_index": 2,
		"current_node_type": RouteGenerator.TYPE_EVENT,
		"current_event_state": {"event_id": event_id}, "seen_event_ids": [event_id],
	}
	data.merge(extra, true)
	var state := RunState.from_snapshot(data)
	assert_bool(state.begin_node_option()).is_true()
	return state


func _play_route(seed_value: int) -> Array:
	var state := RunState.new(seed_value)
	var ids: Array = []
	var route := RouteGenerator.generate(seed_value)
	for floor_index in 3:
		for node_index in 8:
			var type: String = RouteGenerator.node_at(route, floor_index, node_index)["type"]
			assert_bool(state.advance_to(floor_index, node_index, type)).is_true()
			match type:
				RouteGenerator.TYPE_EVENT:
					var id: String = state.current_event()["id"]
					assert_bool(ids.has(id)).is_false()
					ids.append(id)
					assert_array(state.seen_event_ids).is_equal(ids)
					assert_bool(state.begin_node_option()).is_true()
					assert_bool(state.commit_node_leave()).is_true()
				RouteGenerator.TYPE_REST, RouteGenerator.TYPE_SHOP:
					assert_bool(state.begin_node_option()).is_true()
					assert_bool(state.commit_node_leave()).is_true()
				_:
					state.begin_battle()
					assert_bool(state.report_battle_result(true, state.health)).is_true()
					if state.is_weapon_reselect_pending():
						assert_bool(state.commit_weapon_reselect()).is_true()
					elif not state.is_run_completed():
						assert_bool(state.claim_reward(state.pending_reward_id(), [])).is_true()
	return ids


func test_six_event_nodes_are_seeded_and_unique_across_all_floors() -> void:
	var first := _play_route(SEED)
	assert_int(first.size()).is_equal(6)
	assert_array(_play_route(SEED)).is_equal(first)
	assert_bool(_play_route(SEED + 1) != first).is_true()


func test_probability_branch_replays_from_the_choice_seed_and_snapshot() -> void:
	var first := _event_state("odd_cup")
	var restored := RunState.from_snapshot(first.snapshot())
	var choice: Dictionary = first.event_choices()[0]
	var expected := EventCatalog.pick_weighted(choice["outcomes"], hash("%d:event_choice:0:2:bet" % SEED))
	assert_int(first.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	assert_int(restored.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	assert_int(first.currency).is_equal(RunState.INITIAL_CURRENCY - 9 + int(expected["result"]["currency"]))
	assert_dict(first.snapshot()).is_equal(restored.snapshot())
	assert_int(first.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.REJECTED)


func test_caps_gross_currency_independently_and_resets_only_floor_counter() -> void:
	var floor_capped := _event_state("night_watch", {
		"event_income_this_floor": 68, "event_income_total": 68,
	})
	assert_int(floor_capped.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	assert_int(floor_capped.event_income_this_floor).is_equal(70)
	assert_int(floor_capped.event_income_total).is_equal(70)
	assert_int(floor_capped.currency).is_equal(RunState.INITIAL_CURRENCY - 4 + 2)

	var run_capped := _event_state("blood_scale", {
		"event_income_this_floor": 28, "event_income_total": 148,
	})
	assert_int(run_capped.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	assert_int(run_capped.event_income_this_floor).is_equal(30)
	assert_int(run_capped.event_income_total).is_equal(150)
	assert_int(run_capped.currency).is_equal(RunState.INITIAL_CURRENCY + 2)
	var across_floor := RunState.from_snapshot({
		"seed_value": SEED, "floor_index": 1, "node_index": 7, "node_settled": true,
		"event_income_this_floor": 70, "event_income_total": 140, "seen_event_ids": ["blood_scale"],
	})
	assert_bool(across_floor.advance_to(2, 0)).is_true()
	assert_int(across_floor.event_income_this_floor).is_zero()
	assert_int(across_floor.event_income_total).is_equal(140)
	assert_array(across_floor.seen_event_ids).is_equal(["blood_scale"])
	across_floor.reset(SEED)
	assert_int(across_floor.event_income_total).is_zero()
	assert_array(across_floor.seen_event_ids).is_empty()


func test_cancel_restores_choice_and_lethal_confirmation_bypasses_last_stand() -> void:
	var state := _event_state("rain_well", {
		"health": 10, "last_stand_charges": 1,
		"positive_marks": [EventCatalog.contract("max_health_common")["mark"]],
	})
	var choice: Dictionary = state.event_choices()[1]
	assert_int(state.event_choice_hp_cost(choice)).is_equal(10)
	assert_str(state.event_choice_block_reason(choice)).is_empty()
	assert_int(state.submit_event_choice(1)).is_equal(RunState.EventChoiceStatus.CONFIRM_LETHAL)
	var snapshot := state.snapshot()
	var restored := RunState.from_snapshot(snapshot)
	assert_dict(restored.snapshot()).is_equal(snapshot)
	assert_bool(restored.cancel_event_lethal()).is_true()
	assert_int(restored.health).is_equal(10)
	assert_bool(restored.is_node_option_pending()).is_true()
	assert_bool(restored.is_node_settled()).is_false()
	assert_bool(restored.confirm_event_lethal()).is_false()
	assert_int(restored.submit_event_choice(1)).is_equal(RunState.EventChoiceStatus.CONFIRM_LETHAL)
	assert_bool(restored.confirm_event_lethal()).is_true()
	assert_int(restored.health).is_zero()
	assert_int(restored.last_stand_charges).is_equal(1)
	assert_bool(restored.is_node_option_pending()).is_false()
	assert_bool(restored.is_run_defeated()).is_true()
	assert_bool(restored.confirm_event_lethal()).is_false()


func test_mark_sales_grants_purification_and_upgrades_use_tracked_marks() -> void:
	var mark: Dictionary = EventCatalog.contract("move_speed_common")["mark"]
	var sell := _event_state("pawn_step", {"positive_marks": [mark, mark], "selected_marks": [mark, mark]})
	assert_int(sell.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	assert_array(sell.positive_marks).is_empty()
	assert_array(sell.selected_marks).is_empty()

	var take := _event_state("closed_counter")
	assert_int(take.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	var neg: Dictionary = take.negative_marks[0]
	assert_str(neg["id"]).is_equal("move_speed_down")
	var clean := _event_state("back_alley", {
		"negative_marks": [neg], "selected_marks": take.selected_marks,
	})
	assert_int(clean.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	assert_array(clean.negative_marks).is_empty()
	assert_array(clean.selected_marks).is_empty()

	var gain := _event_state("lost_knife")
	assert_int(gain.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	var upgrade := _event_state("second_stamp", {
		"positive_marks": gain.positive_marks, "selected_marks": gain.selected_marks,
	})
	assert_int(upgrade.submit_event_choice(0)).is_equal(RunState.EventChoiceStatus.SETTLED)
	assert_int(upgrade.positive_marks.size()).is_equal(1)
	assert_str(upgrade.positive_marks[0]["rarity"]).is_equal("rare")
	assert_int(upgrade.selected_marks.size()).is_equal(1)
