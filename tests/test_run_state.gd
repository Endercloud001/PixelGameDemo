extends GdUnitTestSuite

## RunState 纯逻辑单测：不加载场景，只驱动游标、战斗上报与奖励领取。

const MARK_SPEED := {"id": "mark_speed", "amount": 12}
const MARK_JUMP := {"id": "mark_jump", "amount": -4}


func _state_at_node(floor_index: int, node_index: int, run_seed: int = 11) -> RunState:
	var state := RunState.new(run_seed)
	assert_bool(state.advance_to(floor_index, node_index)).is_true()
	return state


func _state_in_battle(floor_index: int, node_index: int, run_seed: int = 11) -> RunState:
	var state := _state_at_node(floor_index, node_index, run_seed)
	state.begin_battle()
	return state


func _find_node_index_by_type(route: Array, floor_index: int, node_type: String) -> int:
	for n in RouteGenerator.NODES_PER_FLOOR:
		if RouteGenerator.node_at(route, floor_index, n).get("type", "") == node_type:
			return n
	return -1


func _settle_current_node(state: RunState) -> void:
	var route := RouteGenerator.generate(state.seed_value)
	var entry := RouteGenerator.node_at(route, state.floor_index, state.node_index)
	var node_type: String = entry.get("type", "")
	if node_type in [RouteGenerator.TYPE_COMBAT, RouteGenerator.TYPE_ELITE, RouteGenerator.TYPE_BOSS]:
		state.begin_battle()
		assert_bool(state.report_battle_result(true)).is_true()
		if node_type == RouteGenerator.TYPE_BOSS:
			if state.floor_index < RouteGenerator.FLOOR_COUNT - 1:
				assert_bool(state.commit_weapon_reselect()).is_true()
		else:
			assert_bool(state.claim_reward(state.pending_reward_id(), [])).is_true()
	else:
		if not state.is_node_option_pending():
			assert_bool(state.begin_node_option()).is_true()
		assert_bool(state.commit_node_leave()).is_true()


func _advance_sequentially(state: RunState, target_floor: int, target_node: int) -> void:
	assert_int(target_floor).is_between(0, RouteGenerator.FLOOR_COUNT - 1)
	assert_int(target_node).is_between(0, RouteGenerator.NODES_PER_FLOOR - 1)
	var max_steps := RouteGenerator.FLOOR_COUNT * RouteGenerator.NODES_PER_FLOOR
	for _step in max_steps:
		if state.floor_index == target_floor and state.node_index == target_node:
			return
		if state.floor_index >= 0 and not state.is_node_settled():
			_settle_current_node(state)
		var next_floor := state.floor_index
		var next_node := state.node_index + 1
		if next_floor < 0:
			next_floor = 0
			next_node = 0
		elif next_node >= RouteGenerator.NODES_PER_FLOOR:
			next_floor += 1
			next_node = 0
		if not state.advance_to(next_floor, next_node):
			break
	assert_dict(state.current_position()).is_equal({"floor_index": target_floor, "node_index": target_node})


func test_a_new_run_waits_before_the_first_node() -> void:
	var state := RunState.new(1234)

	assert_int(state.seed_value).is_equal(1234)
	assert_int(state.floor_index).is_equal(-1)
	assert_int(state.node_index).is_equal(-1)
	assert_int(state.health).is_equal(RunState.INITIAL_HEALTH)
	assert_int(state.currency).is_equal(RunState.INITIAL_CURRENCY)
	assert_array(state.selected_marks).is_empty()
	assert_int(state.reward_index).is_equal(0)
	assert_int(state.pity_offset_permille).is_equal(RunState.INITIAL_PITY_OFFSET_PERMILLE)
	assert_dict(state.current_position()).is_equal({"floor_index": -1, "node_index": -1})
	assert_str(state.pending_reward_id()).is_equal("")
	assert_bool(state.can_claim_reward("reward_0")).is_false()


func test_the_default_constructor_uses_seed_zero() -> void:
	var state := RunState.new()

	assert_int(state.seed_value).is_equal(0)
	assert_int(state.health).is_equal(RunState.INITIAL_HEALTH)
	assert_int(state.pity_offset_permille).is_equal(-500)


func test_reset_restores_every_field_after_progress() -> void:
	var state := _state_in_battle(0, 0)
	state.report_battle_result(true)
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()
	state.health = 1
	state.currency = 150
	state.apply_pity_update(250)
	_advance_sequentially(state, 1, 0)
	state.begin_battle()
	state.report_battle_result(true)

	state.reset(4242)

	assert_int(state.seed_value).is_equal(4242)
	assert_int(state.floor_index).is_equal(-1)
	assert_int(state.node_index).is_equal(-1)
	assert_int(state.health).is_equal(RunState.INITIAL_HEALTH)
	assert_int(state.currency).is_equal(RunState.INITIAL_CURRENCY)
	assert_array(state.selected_marks).is_empty()
	assert_int(state.reward_index).is_equal(0)
	assert_int(state.pity_offset_permille).is_equal(RunState.INITIAL_PITY_OFFSET_PERMILLE)
	assert_str(state.pending_reward_id()).is_equal("")
	assert_bool(state.can_claim_reward("reward_0")).is_false()


func test_advance_to_accepts_forward_steps() -> void:
	var state := RunState.new(3)

	assert_bool(state.advance_to(0, 0)).is_true()
	assert_dict(state.current_position()).is_equal({"floor_index": 0, "node_index": 0})
	_settle_current_node(state)
	assert_bool(state.advance_to(0, 1)).is_true()
	_advance_sequentially(state, 0, RouteGenerator.NODES_PER_FLOOR - 1)
	_settle_current_node(state)
	assert_bool(state.advance_to(1, 0)).is_true()
	_settle_current_node(state)
	assert_bool(state.advance_to(1, 1)).is_true()
	assert_dict(state.current_position()).is_equal({"floor_index": 1, "node_index": 1})


func test_advance_to_rejects_backwards_and_skipping_layers() -> void:
	var state := RunState.new(3)
	_advance_sequentially(state, 1, 1)
	_settle_current_node(state)
	var before := state.snapshot()

	assert_bool(state.advance_to(0, 6)).is_false()
	assert_bool(state.advance_to(1, 0)).is_false()
	assert_bool(state.advance_to(1, 1)).is_false()
	assert_bool(state.advance_to(1, 3)).is_false()
	assert_bool(state.advance_to(2, 0)).is_false()
	assert_bool(state.advance_to(3, 0)).is_false()
	assert_bool(state.advance_to(-1, 0)).is_false()
	assert_dict(state.snapshot()).is_equal(before)


func test_advance_to_cannot_skip_the_first_floor() -> void:
	var state := RunState.new(3)

	assert_bool(state.advance_to(0, 1)).is_false()
	assert_bool(state.advance_to(1, 0)).is_false()
	assert_bool(state.advance_to(0, -1)).is_false()
	assert_dict(state.current_position()).is_equal({"floor_index": -1, "node_index": -1})


func test_advance_to_rejects_during_battle_and_pending_reward() -> void:
	var state := _state_in_battle(0, 0)
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)

	assert_bool(state.advance_to(0, 1)).is_false()
	assert_dict(state.current_position()).is_equal({"floor_index": 0, "node_index": 0})
	assert_int(changes[0]).is_equal(0)

	assert_bool(state.report_battle_result(true)).is_true()
	assert_int(changes[0]).is_equal(1)
	assert_bool(state.advance_to(0, 1)).is_false()
	assert_dict(state.current_position()).is_equal({"floor_index": 0, "node_index": 0})
	assert_int(changes[0]).is_equal(1)

	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()
	assert_bool(state.advance_to(0, 1)).is_true()


func test_report_battle_result_grants_currency_once_and_rejects_non_battle_calls() -> void:
	var state := _state_at_node(0, 0)
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)
	var before := state.snapshot()

	assert_bool(state.report_battle_result(true)).is_false()
	assert_int(changes[0]).is_equal(0)
	assert_dict(state.snapshot()).is_equal(before)

	state.begin_battle()
	assert_int(changes[0]).is_equal(1)
	assert_bool(state.report_battle_result(true)).is_true()
	assert_int(changes[0]).is_equal(2)
	assert_int(state.currency).is_equal(RunState.INITIAL_CURRENCY + RunState.COMBAT_CURRENCY_REWARD)
	assert_int(state.currency).is_equal(111)

	var after_win := state.snapshot()
	assert_bool(state.report_battle_result(true)).is_false()
	assert_bool(state.report_battle_result(false)).is_false()
	assert_int(changes[0]).is_equal(2)
	assert_dict(state.snapshot()).is_equal(after_win)


func test_report_battle_result_cannot_reopen_reward_after_claim() -> void:
	var state := _state_in_battle(0, 0)
	assert_bool(state.report_battle_result(true)).is_true()
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()

	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)
	var after_claim := state.snapshot()

	assert_bool(state.report_battle_result(true)).is_false()
	assert_str(state.pending_reward_id()).is_equal("")
	assert_int(state.currency).is_equal(111)
	assert_int(changes[0]).is_equal(0)
	assert_dict(state.snapshot()).is_equal(after_claim)


func test_begin_battle_is_one_shot_per_node_until_advance_or_reset() -> void:
	var state := _state_in_battle(0, 0)
	assert_bool(state.report_battle_result(true)).is_true()
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()
	assert_int(state.currency).is_equal(111)

	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)
	var after_claim := state.snapshot()

	state.begin_battle()
	assert_bool(state.is_battle_in_progress()).is_false()
	assert_bool(state.report_battle_result(true)).is_false()
	assert_int(state.currency).is_equal(111)
	assert_str(state.pending_reward_id()).is_equal("")
	assert_int(changes[0]).is_equal(0)
	assert_dict(state.snapshot()).is_equal(after_claim)

	assert_bool(state.advance_to(0, 1)).is_true()
	state.begin_battle()
	assert_bool(state.is_battle_in_progress()).is_true()
	assert_bool(state.report_battle_result(true)).is_true()
	assert_int(state.currency).is_equal(123)
	assert_bool(state.claim_reward("reward_1", [MARK_JUMP])).is_true()

	state.reset(12)
	assert_bool(state.advance_to(0, 0)).is_true()
	state.begin_battle()
	assert_bool(state.is_battle_in_progress()).is_true()


func test_pending_reward_requires_a_won_report() -> void:
	var state := _state_in_battle(0, 0)
	assert_str(state.pending_reward_id()).is_equal("")

	state.report_battle_result(false)
	assert_str(state.pending_reward_id()).is_equal("")
	assert_bool(state.can_claim_reward("reward_0")).is_false()
	assert_int(state.reward_index).is_equal(0)
	assert_bool(state.advance_to(0, 1)).is_false()

	state.reset(7)
	assert_bool(state.advance_to(0, 0)).is_true()
	state.begin_battle()
	state.report_battle_result(true)
	assert_str(state.pending_reward_id()).is_equal("reward_0")
	assert_bool(state.can_claim_reward("reward_0")).is_true()


func test_pending_reward_id_follows_the_reward_index() -> void:
	var state := _state_in_battle(0, 0)
	state.report_battle_result(true)
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()

	assert_bool(state.advance_to(0, 1)).is_true()
	state.begin_battle()
	state.report_battle_result(true)
	assert_str(state.pending_reward_id()).is_equal("reward_1")
	assert_bool(state.can_claim_reward("reward_1")).is_true()
	assert_bool(state.can_claim_reward("reward_0")).is_false()


func test_claim_reward_appends_marks_and_advances_the_index_once() -> void:
	var state := _state_in_battle(0, 0)
	state.report_battle_result(true)

	assert_bool(state.claim_reward("reward_0", [MARK_SPEED, MARK_JUMP])).is_true()
	assert_int(state.reward_index).is_equal(1)
	assert_array(state.selected_marks).is_equal([MARK_SPEED, MARK_JUMP])
	assert_str(state.pending_reward_id()).is_equal("")
	assert_bool(state.can_claim_reward("reward_0")).is_false()

	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_false()
	assert_int(changes[0]).is_equal(0)
	assert_int(state.reward_index).is_equal(1)
	assert_array(state.selected_marks).is_equal([MARK_SPEED, MARK_JUMP])


func test_claim_reward_rejects_unfinished_battles_and_wrong_ids() -> void:
	var state := _state_in_battle(0, 0)
	var before_report := state.snapshot()

	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_false()
	assert_dict(state.snapshot()).is_equal(before_report)

	state.report_battle_result(true)
	var after_report := state.snapshot()
	assert_bool(state.can_claim_reward("reward_1")).is_false()
	assert_bool(state.can_claim_reward("")).is_false()
	assert_bool(state.claim_reward("reward_1", [MARK_SPEED])).is_false()
	assert_bool(state.claim_reward("", [MARK_SPEED])).is_false()
	assert_dict(state.snapshot()).is_equal(after_report)


func test_a_lost_battle_leaves_nothing_to_claim() -> void:
	var state := _state_in_battle(0, 0)

	state.report_battle_result(false)

	assert_str(state.pending_reward_id()).is_equal("")
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_false()
	assert_int(state.reward_index).is_equal(0)
	assert_array(state.selected_marks).is_empty()


func test_begin_battle_before_the_first_node_is_ignored() -> void:
	var state := RunState.new(5)
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)

	state.begin_battle()

	assert_int(changes[0]).is_equal(0)
	assert_bool(state.can_claim_reward("reward_0")).is_false()


func test_apply_pity_update_stores_the_offset() -> void:
	var state := RunState.new(5)

	state.apply_pity_update(200)
	assert_int(state.pity_offset_permille).is_equal(200)
	state.apply_pity_update(RunState.INITIAL_PITY_OFFSET_PERMILLE)
	assert_int(state.pity_offset_permille).is_equal(RunState.INITIAL_PITY_OFFSET_PERMILLE)


func test_snapshot_round_trip_preserves_every_field() -> void:
	var state := _state_in_battle(0, 0, 11)
	state.report_battle_result(true)
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()
	_advance_sequentially(state, 0, 1)
	state.begin_battle()
	state.report_battle_result(true)
	state.health = 2
	state.apply_pity_update(150)

	var snap := state.snapshot()
	var restored := RunState.from_snapshot(snap)

	assert_dict(restored.snapshot()).is_equal(snap)
	assert_int(restored.seed_value).is_equal(11)
	assert_int(restored.currency).is_equal(123)
	assert_str(restored.pending_reward_id()).is_equal("reward_1")
	assert_bool(restored.can_claim_reward("reward_1")).is_true()
	assert_bool(bool(snap.get("battle_in_progress", true))).is_false()
	assert_bool(bool(snap.get("reward_pending", false))).is_true()


func test_snapshot_round_trip_preserves_one_shot_battle_lock_and_legacy_fallback() -> void:
	var in_battle := _state_in_battle(0, 0, 55)
	var restored_in_battle := RunState.from_snapshot(in_battle.snapshot())
	assert_bool(restored_in_battle.is_battle_in_progress()).is_true()
	assert_bool(restored_in_battle.report_battle_result(true)).is_true()
	assert_int(restored_in_battle.currency).is_equal(111)
	assert_bool(restored_in_battle.claim_reward("reward_0", [MARK_SPEED])).is_true()
	restored_in_battle.begin_battle()
	assert_bool(restored_in_battle.is_battle_in_progress()).is_false()
	assert_bool(restored_in_battle.report_battle_result(true)).is_false()
	assert_int(restored_in_battle.currency).is_equal(111)

	var claimed := _state_in_battle(0, 0, 55)
	assert_bool(claimed.report_battle_result(true)).is_true()
	assert_bool(claimed.claim_reward("reward_0", [MARK_SPEED])).is_true()
	var restored_claimed := RunState.from_snapshot(claimed.snapshot())
	restored_claimed.begin_battle()
	assert_bool(restored_claimed.is_battle_in_progress()).is_false()
	assert_bool(restored_claimed.report_battle_result(true)).is_false()
	assert_int(restored_claimed.currency).is_equal(111)

	var legacy := RunState.from_snapshot({
		"seed_value": 55,
		"floor_index": 0,
		"node_index": 0,
	})
	assert_int(legacy.currency).is_equal(RunState.INITIAL_CURRENCY)
	legacy.begin_battle()
	assert_bool(legacy.is_battle_in_progress()).is_true()


func test_snapshot_does_not_share_selected_marks() -> void:
	var state := _state_in_battle(0, 0)
	state.report_battle_result(true)
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()

	var snap := state.snapshot()
	(snap["selected_marks"] as Array).append(MARK_JUMP)

	assert_array(state.selected_marks).is_equal([MARK_SPEED])


## 带来源信息的新契约：正面最大生命倍率，负面 -4% 起跳初速。
func _max_health_contract(
	rarity: String = "rare", amount: float = 0.2, contract_id: String = "max_health_rare"
) -> Dictionary:
	return {
		"id": contract_id,
		"rarity": rarity,
		"mark": {
			"id": "max_health_up",
			"kind": "general",
			"effect": "player.max_health",
			"amount": amount,
		},
		"negative_mark": {
			"id": "jump_velocity_down",
			"kind": "general",
			"effect": "player.jump_speed",
			"amount": -0.04,
		},
	}


func test_claim_contract_reward_tracks_positive_and_negative_marks_with_source() -> void:
	var state := _state_in_battle(0, 0)
	assert_bool(state.report_battle_result(true, 18)).is_true()
	var contract := _max_health_contract()

	assert_bool(state.claim_contract_reward("reward_0", contract)).is_true()

	assert_int(state.positive_marks.size()).is_equal(1)
	var positive: Dictionary = state.positive_marks[0]
	assert_str(positive["id"]).is_equal("max_health_up")
	assert_str(positive["kind"]).is_equal("general")
	assert_str(positive["effect"]).is_equal("player.max_health")
	assert_float(float(positive["amount"])).is_equal_approx(0.2, 0.0001)
	assert_str(positive["rarity"]).is_equal("rare")
	assert_str(positive["source_contract_id"]).is_equal("max_health_rare")

	assert_int(state.negative_marks.size()).is_equal(1)
	var negative: Dictionary = state.negative_marks[0]
	assert_str(negative["id"]).is_equal("jump_velocity_down")
	assert_str(negative["rarity"]).is_equal("rare")
	assert_str(negative["source_contract_id"]).is_equal("max_health_rare")
	assert_array(state.selected_marks).is_equal([contract["mark"], contract["negative_mark"]])

	# 最大生命 30 -> 36，当前生命 18 -> 24。
	assert_int(state.effective_max_health()).is_equal(36)
	assert_int(state.health).is_equal(24)
	assert_int(state.reward_index).is_equal(1)


func test_max_health_gain_clamps_current_health_to_the_new_cap() -> void:
	var state := _state_in_battle(0, 0)
	state.health = RunState.INITIAL_HEALTH - 1
	assert_bool(state.report_battle_result(true, RunState.INITIAL_HEALTH - 1)).is_true()

	assert_bool(state.claim_contract_reward("reward_0", _max_health_contract())).is_true()
	assert_int(state.effective_max_health()).is_equal(36)
	assert_int(state.health).is_equal(35)
	assert_int(state.health).is_less_equal(state.effective_max_health())


func test_same_id_max_health_marks_use_magnitude_override_for_the_cap() -> void:
	var state := _state_in_battle(0, 0)
	state.report_battle_result(true)
	assert_bool(state.claim_contract_reward(
		"reward_0", _max_health_contract("common", 0.1, "max_health_common")
	)).is_true()
	assert_int(state.effective_max_health()).is_equal(33)
	assert_int(state.health).is_equal(33)

	assert_bool(state.advance_to(0, 1)).is_true()
	state.begin_battle()
	state.report_battle_result(true)
	assert_bool(state.claim_contract_reward(
		"reward_1", _max_health_contract("rare", 0.2, "max_health_rare")
	)).is_true()

	# 同 id 只保留绝对值更大的 +20%，不把 10% 与 20% 相加成 30%。
	assert_int(state.effective_max_health()).is_equal(36)
	assert_int(state.health).is_equal(36)


func test_max_health_drop_only_clamps_health_and_never_deducts() -> void:
	var state := RunState.new(11)
	var mark: Dictionary = _max_health_contract()["mark"].duplicate(true)
	state.positive_marks = [mark]
	state.selected_marks = [mark]
	assert_int(state.effective_max_health()).is_equal(36)
	state.health = 20

	# 移除上限印记：36 -> 30 只收紧上限，20 点生命不得按差值被扣成 14。
	state.positive_marks = []
	state.selected_marks = []
	assert_int(state.effective_max_health()).is_equal(30)
	state._apply_max_health_delta(36)
	assert_int(state.health).is_equal(20)


func test_snapshot_round_trip_preserves_positive_and_negative_marks() -> void:
	var state := _state_in_battle(0, 0)
	state.report_battle_result(true, 18)
	assert_bool(state.claim_contract_reward("reward_0", _max_health_contract())).is_true()

	var snap := state.snapshot()
	var restored := RunState.from_snapshot(snap)

	assert_dict(restored.snapshot()).is_equal(snap)
	assert_int(restored.positive_marks.size()).is_equal(1)
	assert_int(restored.negative_marks.size()).is_equal(1)
	assert_int(restored.effective_max_health()).is_equal(36)
	assert_int(restored.health).is_equal(24)


func test_legacy_snapshot_without_mark_columns_falls_back_to_selected_marks() -> void:
	var legacy := RunState.from_snapshot({
		"seed_value": 11,
		"floor_index": 0,
		"node_index": 0,
		"selected_marks": [
			{"id": "move_speed_up", "effect": "player.max_speed", "amount": 0.08, "polarity": "positive"},
			{"id": "move_speed_down", "effect": "player.max_speed", "amount": -0.04, "polarity": "negative"},
		],
	})

	assert_int(legacy.positive_marks.size()).is_equal(1)
	assert_int(legacy.negative_marks.size()).is_equal(1)
	assert_str(legacy.negative_marks[0]["id"]).is_equal("move_speed_down")
	assert_int(legacy.effective_max_health()).is_equal(RunState.INITIAL_HEALTH)


func test_claim_reward_legacy_entry_respects_polarity_field() -> void:
	var state := _state_in_battle(0, 0)
	state.report_battle_result(true)
	var negative := {
		"id": "move_speed_down",
		"effect": "player.max_speed",
		"amount": -0.04,
		"polarity": "negative",
	}
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED, negative])).is_true()
	assert_int(state.positive_marks.size()).is_equal(1)
	assert_int(state.negative_marks.size()).is_equal(1)
	assert_str(state.negative_marks[0]["id"]).is_equal("move_speed_down")


func test_changed_fires_once_per_accepted_state_change() -> void:
	var state := RunState.new(9)
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)

	state.reset(10)
	assert_int(changes[0]).is_equal(1)

	assert_bool(state.advance_to(0, 0)).is_true()
	assert_int(changes[0]).is_equal(2)

	assert_bool(state.advance_to(0, 0)).is_false()
	assert_int(changes[0]).is_equal(2)

	state.begin_battle()
	assert_int(changes[0]).is_equal(3)

	state.begin_battle()
	assert_int(changes[0]).is_equal(3)

	state.report_battle_result(true)
	assert_int(changes[0]).is_equal(4)

	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()
	assert_int(changes[0]).is_equal(5)

	state.apply_pity_update(150)
	assert_int(changes[0]).is_equal(6)

	state.apply_pity_update(150)
	assert_int(changes[0]).is_equal(6)


func test_shop_purchase_stays_resident_until_explicit_leave() -> void:
	# 种子 11 的 (0, 3) 为商店节点。
	var state := RunState.new(11)
	_advance_sequentially(state, 0, 3)
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)

	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.is_node_option_pending()).is_true()
	assert_int(changes[0]).is_equal(1)
	assert_int(state.shop_slots().size()).is_equal(6)

	assert_bool(state.advance_to(0, 4)).is_false()
	state.begin_battle()
	assert_bool(state.is_battle_in_progress()).is_false()
	assert_int(changes[0]).is_equal(1)

	var price := int(state.shop_slots()[0]["price"])
	assert_bool(state.commit_shop_purchase(0)).is_true()
	assert_int(state.currency).is_equal(123 - price)
	# 购买后仍在店内驻留：节点未结算、不能推进，直到主动离开。
	assert_bool(state.is_node_option_pending()).is_true()
	assert_bool(state.is_node_settled()).is_false()
	assert_bool(bool(state.shop_slots()[0]["sold"])).is_true()
	assert_int(changes[0]).is_equal(2)

	assert_bool(state.commit_shop_purchase(0)).is_false()
	assert_bool(state.commit_node_leave()).is_true()
	assert_bool(state.is_node_option_pending()).is_false()
	assert_bool(state.is_node_settled()).is_true()
	assert_int(state.currency).is_equal(123 - price)
	assert_int(changes[0]).is_equal(3)

	assert_bool(state.advance_to(0, 4)).is_true()


func test_shop_purchase_rejects_insufficient_currency_without_any_change() -> void:
	var state := RunState.new(11)
	_advance_sequentially(state, 0, 3)
	state.currency = 0
	assert_bool(state.begin_node_option()).is_true()
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)
	var before := state.snapshot()

	assert_bool(state.commit_shop_purchase(0)).is_false()
	assert_bool(state.commit_shop_purchase(5)).is_false()
	assert_dict(state.snapshot()).is_equal(before)
	assert_bool(state.is_node_option_pending()).is_true()
	assert_int(changes[0]).is_equal(0)

	assert_bool(state.commit_node_leave()).is_true()
	assert_bool(state.is_node_option_pending()).is_false()
	assert_int(changes[0]).is_equal(1)


func test_rest_heal_recovers_ceil_thirty_percent_and_rejects_full_health() -> void:
	var state := RunState.new(11)
	var route := RouteGenerator.generate(11)
	_advance_sequentially(state, 0, _find_node_index_by_type(route, 0, RouteGenerator.TYPE_REST))
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_rest_heal()).is_false()
	assert_int(state.health).is_equal(RunState.INITIAL_HEALTH)
	assert_bool(state.is_node_option_pending()).is_true()
	assert_bool(state.commit_node_leave()).is_true()

	var heal := RunState.rest_heal_amount(RunState.INITIAL_HEALTH)
	assert_int(heal).is_equal(9)

	_advance_sequentially(state, 1, _find_node_index_by_type(route, 1, RouteGenerator.TYPE_REST))
	state.health = 1
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_rest_heal()).is_true()
	assert_int(state.health).is_equal(1 + heal)
	assert_bool(state.is_node_option_pending()).is_false()
	assert_bool(state.commit_rest_heal()).is_false()
	assert_int(state.health).is_equal(1 + heal)

	_advance_sequentially(state, 2, _find_node_index_by_type(route, 2, RouteGenerator.TYPE_REST))
	state.health = RunState.INITIAL_HEALTH - 2
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_rest_heal()).is_true()
	assert_int(state.health).is_equal(RunState.INITIAL_HEALTH)


func test_snapshot_round_trip_preserves_node_option_lock() -> void:
	var state := RunState.new(11)
	_advance_sequentially(state, 0, 2)
	assert_bool(state.begin_node_option()).is_true()

	var restored := RunState.from_snapshot(state.snapshot())
	assert_bool(restored.is_node_option_pending()).is_true()
	assert_bool(restored.advance_to(0, 3)).is_false()
	assert_bool(restored.commit_node_leave()).is_true()
	assert_bool(restored.is_node_option_pending()).is_false()
	assert_bool(restored.begin_node_option()).is_false()
	assert_bool(restored.advance_to(0, 3)).is_true()


func test_node_type_boundaries_enforce_valid_actions_and_prevent_phase_switching() -> void:
	# 种子 11 第 1 层：(0,0)=combat, (0,1)=combat, (0,2)=event, (0,3)=shop, (0,4)=elite, (0,5)=rest。
	var state := _state_at_node(0, 0, 11)
	assert_bool(state.begin_node_option()).is_false()
	assert_bool(state.commit_shop_purchase()).is_false()
	assert_bool(state.commit_rest_heal()).is_false()
	assert_bool(state.commit_node_leave()).is_false()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()
	# 同一已结算游标不能再进入非战斗或重选武器阶段。
	assert_bool(state.begin_node_option()).is_false()
	assert_bool(state.commit_weapon_reselect()).is_false()

	_advance_sequentially(state, 0, 2)
	state.begin_battle()
	assert_bool(state.is_battle_in_progress()).is_false()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_shop_purchase()).is_false()
	assert_bool(state.commit_rest_heal()).is_false()
	assert_bool(state.commit_node_leave()).is_true()

	assert_bool(state.advance_to(0, 3, RouteGenerator.TYPE_SHOP)).is_true()
	state.begin_battle()
	assert_bool(state.is_battle_in_progress()).is_false()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_rest_heal()).is_false()
	assert_bool(state.commit_shop_purchase()).is_true()
	# 商店购买后仍驻留；不能在此阶段直接开战。
	state.begin_battle()
	assert_bool(state.is_battle_in_progress()).is_false()

	_advance_sequentially(state, 0, 5)
	state.health = 1
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_shop_purchase()).is_false()
	assert_bool(state.commit_rest_heal()).is_true()


func test_advance_to_rejects_unsettled_node_and_spoofed_node_type() -> void:
	# 种子 11：(0,0)=combat, (0,1)=combat, (0,2)=event, (0,3)=shop, (0,7)=boss。
	var state := RunState.new(11)
	assert_bool(state.advance_to(0, 0, RouteGenerator.TYPE_SHOP)).is_false()
	assert_dict(state.current_position()).is_equal({"floor_index": -1, "node_index": -1})

	assert_bool(state.advance_to(0, 0)).is_true()
	# 未结算当前节点时，即使无 pending 标记也不允许直接推进。
	assert_bool(state.advance_to(0, 1)).is_false()
	_settle_current_node(state)
	assert_bool(state.advance_to(0, 1)).is_true()

	_advance_sequentially(state, 0, 6)
	_settle_current_node(state)
	# 不能把第 1 层 Boss (0,7) 伪造为事件后离开而跨层。
	assert_bool(state.advance_to(0, 7, RouteGenerator.TYPE_EVENT)).is_false()
	assert_bool(state.advance_to(0, 7)).is_true()
	assert_bool(state.begin_node_option()).is_false()
	assert_bool(state.commit_node_leave()).is_false()


func test_legacy_pending_option_snapshot_without_current_node_type_restores_route_type_and_lock() -> void:
	# 种子 11：(0,2)=event, (0,3)=shop, (0,5)=rest。
	var event_snap := {
		"seed_value": 11,
		"floor_index": 0,
		"node_index": 2,
		"health": 3,
		"currency": 123,
		"node_option_pending": true,
		"option_consumed": true,
	}
	var restored_event := RunState.from_snapshot(event_snap)
	assert_bool(restored_event.is_node_option_pending()).is_true()
	assert_bool(restored_event.advance_to(0, 3)).is_false()
	assert_bool(restored_event.commit_shop_purchase()).is_false()
	assert_bool(restored_event.commit_node_leave()).is_true()
	assert_bool(restored_event.advance_to(0, 3)).is_true()

	var shop_snap := {
		"seed_value": 11,
		"floor_index": 0,
		"node_index": 3,
		"health": 3,
		"currency": 123,
		"node_option_pending": true,
		"option_consumed": true,
	}
	var restored_shop := RunState.from_snapshot(shop_snap)
	var first_price := int(restored_shop.shop_slots()[0]["price"])
	assert_bool(restored_shop.commit_shop_purchase(0)).is_true()
	assert_int(restored_shop.currency).is_equal(123 - first_price)
	assert_bool(restored_shop.is_node_option_pending()).is_true()
	assert_bool(restored_shop.commit_node_leave()).is_true()
	assert_bool(restored_shop.advance_to(0, 4)).is_true()

	var rest_snap := {
		"seed_value": 11,
		"floor_index": 0,
		"node_index": 5,
		"health": 1,
		"currency": 123,
		"node_option_pending": true,
		"option_consumed": true,
	}
	var restored_rest := RunState.from_snapshot(rest_snap)
	assert_bool(restored_rest.commit_rest_heal()).is_true()
	assert_int(restored_rest.health).is_equal(10)
	assert_bool(restored_rest.advance_to(0, 6)).is_true()


func test_elite_and_boss_rewards_counts_and_weapon_reselect_lock() -> void:
	# 种子 11：(0,4)=elite, (0,7)=boss, (1,7)=boss, (2,7)=boss。
	var elite_state := RunState.new(11)
	_advance_sequentially(elite_state, 0, 3)
	_settle_current_node(elite_state)
	var currency_before_elite := elite_state.currency
	assert_bool(elite_state.advance_to(0, 4, RouteGenerator.TYPE_ELITE)).is_true()
	elite_state.begin_battle()
	assert_bool(elite_state.report_battle_result(true)).is_true()
	assert_int(elite_state.currency).is_equal(currency_before_elite + RunState.ELITE_CURRENCY_REWARD)
	assert_int(elite_state.elite_wins).is_equal(1)
	assert_int(elite_state.floors_cleared).is_equal(0)
	assert_str(elite_state.pending_reward_id()).is_equal("reward_2")
	assert_bool(elite_state.is_weapon_reselect_pending()).is_false()
	assert_bool(elite_state.advance_to(0, 5)).is_false()
	assert_bool(elite_state.claim_reward("reward_2", [MARK_SPEED])).is_true()

	# 第 1 层 Boss 胜利后进入重选武器占位阶段，确认后才可进第 2 层第 1 节点。
	_advance_sequentially(elite_state, 0, 6)
	_settle_current_node(elite_state)
	var currency_before_boss := elite_state.currency
	assert_bool(elite_state.advance_to(0, 7, RouteGenerator.TYPE_BOSS)).is_true()
	elite_state.begin_battle()
	assert_bool(elite_state.report_battle_result(true)).is_true()
	assert_int(elite_state.currency).is_equal(currency_before_boss + RunState.BOSS_CURRENCY_REWARD)
	assert_int(elite_state.floors_cleared).is_equal(1)
	assert_str(elite_state.pending_reward_id()).is_empty()
	assert_bool(elite_state.is_weapon_reselect_pending()).is_true()
	assert_bool(elite_state.advance_to(1, 0)).is_false()
	assert_bool(elite_state.commit_weapon_reselect()).is_true()
	assert_bool(elite_state.commit_weapon_reselect()).is_false()
	assert_bool(elite_state.is_weapon_reselect_pending()).is_false()
	assert_bool(elite_state.advance_to(1, 0)).is_true()

	# 第 2 层 Boss 胜利后同样进入重选武器占位阶段。
	_advance_sequentially(elite_state, 1, 6)
	_settle_current_node(elite_state)
	assert_bool(elite_state.advance_to(1, 7, RouteGenerator.TYPE_BOSS)).is_true()
	elite_state.begin_battle()
	assert_bool(elite_state.report_battle_result(true)).is_true()
	assert_int(elite_state.floors_cleared).is_equal(2)
	assert_bool(elite_state.is_weapon_reselect_pending()).is_true()
	assert_bool(elite_state.advance_to(2, 0)).is_false()
	assert_bool(elite_state.commit_weapon_reselect()).is_true()
	assert_bool(elite_state.advance_to(2, 0)).is_true()

	# 第 3 层 Boss 胜利后直接通关，不进入重选武器阶段。
	_advance_sequentially(elite_state, 2, 6)
	_settle_current_node(elite_state)
	assert_bool(elite_state.advance_to(2, 7, RouteGenerator.TYPE_BOSS)).is_true()
	elite_state.begin_battle()
	assert_bool(elite_state.report_battle_result(true)).is_true()
	assert_int(elite_state.floors_cleared).is_equal(3)
	assert_bool(elite_state.is_weapon_reselect_pending()).is_false()
	assert_bool(elite_state.is_run_completed()).is_true()
	assert_bool(elite_state.commit_weapon_reselect()).is_false()


func test_report_battle_result_updates_health_atomically_before_changed_signal() -> void:
	var state := _state_in_battle(0, 0, 23)
	var lifetime: WeakRef = weakref(state)
	var observed := []
	state.changed.connect(func() -> void:
		var current: RunState = lifetime.get_ref()
		observed.append({
			"health": current.health,
			"in_battle": current.is_battle_in_progress(),
			"defeated": current.is_run_defeated(),
		})
	)

	assert_bool(state.report_battle_result(true, 2)).is_true()
	assert_array(observed).is_equal([{"health": 2, "in_battle": false, "defeated": false}])
	assert_bool(state.claim_reward("reward_0", [MARK_SPEED])).is_true()

	assert_bool(state.advance_to(0, 1)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(false, 0)).is_true()
	assert_dict(observed[-1]).is_equal({"health": 0, "in_battle": false, "defeated": true})
	assert_bool(state.advance_to(0, 2)).is_false()
	state = null
	assert_that(lifetime.get_ref()).is_null()


func test_snapshot_round_trip_preserves_elite_floors_and_weapon_reselect_lock() -> void:
	var state := RunState.new(11)
	_advance_sequentially(state, 0, 3)
	_settle_current_node(state)
	assert_bool(state.advance_to(0, 4, RouteGenerator.TYPE_ELITE)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true, 2)).is_true()
	assert_bool(state.claim_reward("reward_2", [MARK_SPEED])).is_true()
	_advance_sequentially(state, 0, 6)
	_settle_current_node(state)
	assert_bool(state.advance_to(0, 7, RouteGenerator.TYPE_BOSS)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true, 2)).is_true()

	var snap := state.snapshot()
	var restored := RunState.from_snapshot(snap)
	assert_dict(restored.snapshot()).is_equal(snap)
	assert_int(restored.elite_wins).is_equal(1)
	assert_int(restored.floors_cleared).is_equal(1)
	assert_bool(restored.is_weapon_reselect_pending()).is_true()
	assert_bool(restored.advance_to(1, 0)).is_false()
	assert_bool(restored.commit_weapon_reselect()).is_true()
	assert_bool(restored.advance_to(1, 0)).is_true()


func test_meta_currency_preview_follows_formula_and_caps_at_12() -> void:
	var state := RunState.new(11)
	assert_int(state.meta_currency_preview()).is_equal(0)

	# 1 精英 + 0 过层 + 未通关 = 1
	state.elite_wins = 1
	assert_int(state.meta_currency_preview()).is_equal(1)

	# 1 精英 + 1 过层 + 未通关 = 3
	state.floors_cleared = 1
	assert_int(state.meta_currency_preview()).is_equal(3)

	# 3 精英 + 3 过层 + 通关 = 12
	var win_state := RunState.new(11)
	win_state.elite_wins = 3
	win_state.floors_cleared = 2
	_advance_sequentially(win_state, 2, 6)
	_settle_current_node(win_state)
	assert_bool(win_state.advance_to(2, 7, RouteGenerator.TYPE_BOSS)).is_true()
	win_state.begin_battle()
	assert_bool(win_state.report_battle_result(true)).is_true()
	assert_bool(win_state.is_run_completed()).is_true()
	assert_int(win_state.meta_currency_preview()).is_equal(12)

	# 超出上限 12 截断为 12（5 + 6 + 3 = 14 -> 12）
	win_state.elite_wins = 5
	assert_int(win_state.meta_currency_preview()).is_equal(12)

	# 重置后归零
	win_state.reset(11)
	assert_int(win_state.meta_currency_preview()).is_equal(0)


func test_a_new_run_starts_with_economy_last_stand_charges_and_no_benedictions() -> void:
	var state := RunState.new(11)

	assert_int(EconomyRules.last_stand_per_floor()).is_equal(1)
	assert_int(state.last_stand_charges).is_equal(EconomyRules.last_stand_per_floor())
	assert_array(state.owned_benedictions).is_empty()
	assert_bool(state.has_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_false()


func test_last_stand_charges_are_shared_within_a_floor_and_reset_on_crossing() -> void:
	var state := _state_in_battle(0, 0, 11)
	assert_int(state.last_stand_charges).is_equal(1)
	assert_bool(state.report_battle_result(true, RunState.INITIAL_HEALTH, 0)).is_true()
	assert_int(state.last_stand_charges).is_zero()
	assert_bool(state.claim_reward("reward_0", [])).is_true()

	# 同一层内推进到下一场战斗不重置，剩余 0 次继续沿用。
	assert_bool(state.advance_to(0, 1)).is_true()
	assert_int(state.last_stand_charges).is_zero()
	state.begin_battle()
	assert_bool(state.report_battle_result(true, RunState.INITIAL_HEALTH, 0)).is_true()
	assert_bool(state.claim_reward("reward_1", [])).is_true()

	_advance_sequentially(state, 0, RouteGenerator.NODES_PER_FLOOR - 1)
	assert_int(state.last_stand_charges).is_zero()
	_settle_current_node(state)
	assert_int(state.last_stand_charges).is_zero()

	# 跨层推进后回到经济规则的每层初始次数。
	assert_bool(state.advance_to(1, 0)).is_true()
	assert_int(state.last_stand_charges).is_equal(EconomyRules.last_stand_per_floor())


func test_report_battle_result_writes_back_last_stand_charges_atomically() -> void:
	var won := _state_in_battle(0, 0, 11)
	var lifetime: WeakRef = weakref(won)
	var observed := []
	won.changed.connect(func() -> void: observed.append(lifetime.get_ref().last_stand_charges))

	assert_bool(won.report_battle_result(true, 12, 0)).is_true()
	assert_int(won.last_stand_charges).is_zero()
	assert_array(observed).is_equal([0])
	won = null
	assert_that(lifetime.get_ref()).is_null()

	var lost := _state_in_battle(0, 0, 11)
	lost.last_stand_charges = 0
	assert_bool(lost.report_battle_result(false, 0, 0)).is_true()
	var after_loss := lost.snapshot()
	assert_bool(lost.report_battle_result(false, 0, 1)).is_false()
	assert_dict(lost.snapshot()).is_equal(after_loss)


func test_report_battle_result_clamps_remaining_charges_to_the_per_floor_budget() -> void:
	var state := _state_in_battle(0, 0, 11)

	assert_bool(state.report_battle_result(true, RunState.INITIAL_HEALTH, 99)).is_true()

	assert_int(state.last_stand_charges).is_equal(EconomyRules.last_stand_per_floor())


func test_grant_benediction_is_unique_and_reset_clears_it() -> void:
	var state := RunState.new(11)
	assert_bool(state.grant_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_false()
	assert_bool(state.advance_to(0, 0)).is_true()
	var changes := [0]
	state.changed.connect(func() -> void: changes[0] += 1)

	assert_bool(state.grant_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_true()
	assert_int(changes[0]).is_equal(1)
	assert_bool(state.has_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_true()
	assert_bool(state.grant_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_false()
	assert_bool(state.grant_benediction("")).is_false()
	assert_int(changes[0]).is_equal(1)

	assert_bool(state.grant_benediction(RunState.BENEDICTION_REST_ANY)).is_true()
	assert_bool(state.grant_benediction(RunState.BENEDICTION_SHOP_DISCOUNT)).is_true()
	assert_array(state.owned_benedictions).is_equal([
		RunState.BENEDICTION_DESPERATE_POWER,
		RunState.BENEDICTION_REST_ANY,
		RunState.BENEDICTION_SHOP_DISCOUNT,
	])

	state.reset(12)
	assert_array(state.owned_benedictions).is_empty()
	assert_int(state.last_stand_charges).is_equal(EconomyRules.last_stand_per_floor())


func test_snapshot_round_trip_preserves_last_stand_charges_and_benedictions() -> void:
	var state := _state_in_battle(0, 0, 11)
	state.last_stand_charges = 0
	assert_bool(state.grant_benediction(RunState.BENEDICTION_SHOP_DISCOUNT)).is_true()

	var snap := state.snapshot()
	var restored := RunState.from_snapshot(snap)

	assert_dict(restored.snapshot()).is_equal(snap)
	assert_int(restored.last_stand_charges).is_zero()
	assert_array(restored.owned_benedictions).is_equal([RunState.BENEDICTION_SHOP_DISCOUNT])

	var legacy := RunState.from_snapshot({"seed_value": 11, "floor_index": 0, "node_index": 0})
	assert_int(legacy.last_stand_charges).is_equal(EconomyRules.last_stand_per_floor())
	assert_array(legacy.owned_benedictions).is_empty()


# --- 「阶段 × 动作」状态机矩阵 ----------------------------------------------
# 每个阶段样本独立构造；矩阵对每一格新建状态，避免动作之间互相污染。
# legal 列出该阶段唯一被接受的动作，其余动作一律视为必须被拒绝的非法转移。

const MATRIX_ACTION_NAMES: Array[String] = [
	"advance_to",
	"begin_battle",
	"report_battle_result_win",
	"report_battle_result_loss",
	"claim_reward",
	"begin_node_option",
	"commit_shop_purchase",
	"commit_shop_purify",
	"commit_shop_refresh",
	"commit_rest_heal",
	"commit_node_leave",
	"commit_weapon_reselect",
	"grant_benediction",
]

const MATRIX_STAGES: Array[Dictionary] = [
	{"name": "pre_start", "snap": {}, "legal": ["advance_to"]},
	{
		"name": "pending_combat",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 0, "current_node_type": RouteGenerator.TYPE_COMBAT},
		"legal": ["begin_battle", "grant_benediction"],
	},
	{
		"name": "pending_elite",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 4, "current_node_type": RouteGenerator.TYPE_ELITE},
		"legal": ["begin_battle", "grant_benediction"],
	},
	{
		"name": "pending_boss",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 7, "current_node_type": RouteGenerator.TYPE_BOSS},
		"legal": ["begin_battle", "grant_benediction"],
	},
	{
		"name": "pending_shop",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 3, "current_node_type": RouteGenerator.TYPE_SHOP},
		"legal": ["begin_node_option", "grant_benediction"],
	},
	{
		"name": "pending_rest",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 5, "current_node_type": RouteGenerator.TYPE_REST},
		"legal": ["begin_node_option", "grant_benediction"],
	},
	{
		"name": "pending_event",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 2, "current_node_type": RouteGenerator.TYPE_EVENT},
		"legal": ["begin_node_option", "grant_benediction"],
	},
	{
		"name": "in_battle_combat",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 0, "current_node_type": RouteGenerator.TYPE_COMBAT, "battle_in_progress": true},
		"legal": ["report_battle_result_win", "report_battle_result_loss", "grant_benediction"],
	},
	{
		"name": "in_battle_elite",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 4, "current_node_type": RouteGenerator.TYPE_ELITE, "battle_in_progress": true},
		"legal": ["report_battle_result_win", "report_battle_result_loss", "grant_benediction"],
	},
	{
		"name": "in_battle_boss",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 7, "current_node_type": RouteGenerator.TYPE_BOSS, "battle_in_progress": true},
		"legal": ["report_battle_result_win", "report_battle_result_loss", "grant_benediction"],
	},
	{
		"name": "reward_pending_combat",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 0, "current_node_type": RouteGenerator.TYPE_COMBAT, "reward_pending": true},
		"legal": ["claim_reward", "grant_benediction"],
	},
	{
		"name": "reward_pending_elite",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 4, "current_node_type": RouteGenerator.TYPE_ELITE, "reward_pending": true, "reward_index": 2, "elite_wins": 1},
		"legal": ["claim_reward", "grant_benediction"],
	},
	{
		"name": "option_pending_shop",
		"snap": {
			"seed_value": 11,
			"floor_index": 0,
			"node_index": 3,
			"current_node_type": RouteGenerator.TYPE_SHOP,
			"currency": 500,
			"node_option_pending": true,
			"option_consumed": true,
			"negative_marks": [
				{"id": "jump_velocity_down", "kind": "general", "effect": "player.jump_speed", "amount": -0.04, "source_contract_id": "max_health_common"},
			],
		},
		"legal": [
			"commit_shop_purchase", "commit_shop_purify", "commit_shop_refresh",
			"commit_node_leave", "grant_benediction",
		],
	},
	{
		"name": "option_pending_rest_injured",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 5, "current_node_type": RouteGenerator.TYPE_REST, "health": 1, "node_option_pending": true, "option_consumed": true},
		"legal": ["commit_rest_heal", "commit_node_leave", "grant_benediction"],
	},
	{
		"name": "option_pending_rest_full",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 5, "current_node_type": RouteGenerator.TYPE_REST, "node_option_pending": true, "option_consumed": true},
		"legal": ["commit_node_leave", "grant_benediction"],
	},
	{
		"name": "option_pending_event",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 2, "current_node_type": RouteGenerator.TYPE_EVENT, "node_option_pending": true, "option_consumed": true},
		"legal": ["commit_node_leave", "grant_benediction"],
	},
	{
		"name": "weapon_reselect_pending",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 7, "current_node_type": RouteGenerator.TYPE_BOSS, "battle_consumed": true, "weapon_reselect_pending": true, "floors_cleared": 1},
		"legal": ["commit_weapon_reselect", "grant_benediction"],
	},
	{
		"name": "node_settled_combat",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 0, "current_node_type": RouteGenerator.TYPE_COMBAT, "battle_consumed": true, "node_settled": true},
		"legal": ["advance_to", "grant_benediction"],
	},
	{
		"name": "node_settled_combat_last_stand_used",
		"snap": {
			"seed_value": 11,
			"floor_index": 0,
			"node_index": 0,
			"current_node_type": RouteGenerator.TYPE_COMBAT,
			"battle_consumed": true,
			"node_settled": true,
			"last_stand_charges": 0,
			"owned_benedictions": [RunState.BENEDICTION_DESPERATE_POWER],
		},
		"legal": ["advance_to", "grant_benediction"],
	},
	{
		"name": "node_settled_shop",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 3, "current_node_type": RouteGenerator.TYPE_SHOP, "option_consumed": true, "node_settled": true},
		"legal": ["advance_to", "grant_benediction"],
	},
	{
		"name": "node_settled_rest",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 5, "current_node_type": RouteGenerator.TYPE_REST, "option_consumed": true, "node_settled": true},
		"legal": ["advance_to", "grant_benediction"],
	},
	{
		"name": "node_settled_event",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 2, "current_node_type": RouteGenerator.TYPE_EVENT, "option_consumed": true, "node_settled": true},
		"legal": ["advance_to", "grant_benediction"],
	},
	{
		"name": "node_settled_weapon_reselect",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 7, "current_node_type": RouteGenerator.TYPE_BOSS, "battle_consumed": true, "node_settled": true, "floors_cleared": 1},
		"legal": ["advance_to", "grant_benediction"],
	},
	{
		"name": "run_completed",
		"snap": {"seed_value": 11, "floor_index": 2, "node_index": 7, "current_node_type": RouteGenerator.TYPE_BOSS, "battle_consumed": true, "node_settled": true, "floors_cleared": 3, "run_completed": true},
		"legal": [],
	},
	{
		"name": "run_defeated",
		"snap": {"seed_value": 11, "floor_index": 0, "node_index": 1, "current_node_type": RouteGenerator.TYPE_COMBAT, "run_defeated": true},
		"legal": [],
	},
]


## 按路线顺序返回当前节点的下一合法坐标；路线终点（通关）回落到当前坐标。
func _next_matrix_position(state: RunState) -> Vector2i:
	if state.floor_index < 0:
		return Vector2i(0, 0)
	if state.node_index < RouteGenerator.NODES_PER_FLOOR - 1:
		return Vector2i(state.floor_index, state.node_index + 1)
	if state.floor_index < RouteGenerator.FLOOR_COUNT - 1:
		return Vector2i(state.floor_index + 1, 0)
	return Vector2i(state.floor_index, state.node_index)


## 统一的动作分发器：所有阶段都调用同一组动作，由阶段表声明期望。
func _dispatch_matrix_action(state: RunState, action: String) -> Variant:
	match action:
		"advance_to":
			var next := _next_matrix_position(state)
			return state.advance_to(next.x, next.y)
		"begin_battle":
			state.begin_battle()
			return null
		"report_battle_result_win":
			return state.report_battle_result(true, 1)
		"report_battle_result_loss":
			return state.report_battle_result(false, 0)
		"claim_reward":
			var reward_id := state.pending_reward_id()
			if reward_id.is_empty():
				reward_id = "reward_%d" % state.reward_index
			return state.claim_reward(reward_id, [])
		"begin_node_option":
			return state.begin_node_option()
		"commit_shop_purchase":
			return state.commit_shop_purchase(0)
		"commit_shop_purify":
			return state.commit_shop_purify(0)
		"commit_shop_refresh":
			return state.commit_shop_refresh()
		"commit_rest_heal":
			return state.commit_rest_heal()
		"commit_node_leave":
			return state.commit_node_leave()
		"commit_weapon_reselect":
			return state.commit_weapon_reselect()
		"grant_benediction":
			return state.grant_benediction(RunState.BENEDICTION_SHOP_DISCOUNT)
	return null


func test_phase_action_matrix_rejects_every_illegal_transition() -> void:
	assert_int(MATRIX_STAGES.size()).override_failure_message("阶段矩阵样本数量不足").is_greater(18)
	for stage in MATRIX_STAGES:
		var stage_name: String = stage["name"]
		var snap: Dictionary = stage["snap"]
		var legal: Array = stage["legal"]
		for action in MATRIX_ACTION_NAMES:
			var state := RunState.from_snapshot(snap)
			var label := "阶段[%s] × 动作[%s]" % [stage_name, action]
			var should_accept := legal.has(action)
			var before := state.snapshot()
			var in_battle_before := state.is_battle_in_progress()
			var changes := [0]
			state.changed.connect(func() -> void: changes[0] += 1)

			var result: Variant = _dispatch_matrix_action(state, action)

			if should_accept:
				if action == "begin_battle":
					assert_bool(state.is_battle_in_progress()).override_failure_message(
						"%s 为合法动作，应进入战斗" % label
					).is_true()
				else:
					assert_bool(result).override_failure_message(
						"%s 为合法动作，应返回 true" % label
					).is_true()
				assert_int(changes[0]).override_failure_message(
					"%s 为合法动作，应恰好发出 1 次 changed" % label
				).is_equal(1)
				continue

			if action == "begin_battle":
				if in_battle_before:
					assert_bool(state.is_battle_in_progress()).override_failure_message(
						"%s 非法：战斗进行中标记不应改变（应仍为 true）" % label
					).is_true()
				else:
					assert_bool(state.is_battle_in_progress()).override_failure_message(
						"%s 非法：战斗进行中标记不应改变（应仍为 false）" % label
					).is_false()
			else:
				assert_bool(result).override_failure_message(
					"%s 非法：应返回 false" % label
				).is_false()
			assert_dict(state.snapshot()).override_failure_message(
				"%s 非法：状态快照必须零字段改动" % label
			).is_equal(before)
			assert_int(changes[0]).override_failure_message(
				"%s 非法：不应发出 changed" % label
			).is_equal(0)
