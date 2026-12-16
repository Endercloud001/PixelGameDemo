extends GdUnitTestSuite

## ADR-0010 决策四。战斗结果由接缝注入，实际命中另由近战、远程和契约套件验证。
const Fixture := preload("res://tests/support/run_scene_fixture.gd")
const RESELECT := preload("res://scenes/ui/weapon_reselect_view.tscn")
const SEED := 11
const TIMING := {"total_seconds": 3, "battle_seconds": 2, "non_battle_seconds": 1}
const PRICE := {"common": 4, "rare": 8, "epic": 12}

var _catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
var _full := TechTree.new().gameplay_snapshot(range(1, 26))


func test_draw_and_apply_every_available_contract() -> void:
	assert_array(_catalog).has_size(176)
	assert_array(ContractDraft.validate(_catalog)).is_empty()
	for nodes in [[], _full]:
		var union := {}
		for weapon in ContractDraft.WEAPONS:
			var opening := RunContent.opening(nodes)
			var pool := _catalog.filter(func(c): return ContractDraft.in_pool(c, weapon, opening))
			assert_array(pool).has_size(32 if nodes.is_empty() else 80)
			var seen := {}
			var rng := RandomNumberGenerator.new()
			rng.seed = SEED
			for attempt in 4096:
				var cards := ContractDraft.draw(_catalog, 0, rng, weapon, opening)
				if cards.size() != 3:
					fail("抽取失败 %s / %d" % [weapon, attempt])
					return
				for card in cards:
					if seen.has(card.id):
						continue
					assert_bool(card in pool).is_true()
					seen[card.id] = true
					if not union.has(card.id):
						_verify_claim(card, weapon, nodes)
						union[card.id] = true
				if seen.size() == pool.size():
					break
			assert_int(seen.size()).is_equal(pool.size())
		assert_int(union.size()).is_equal(92 if nodes.is_empty() else 176)
		var added := union.keys().filter(func(id): return id not in RunContent.LEGACY_CONTRACTS)
		assert_array(added).has_size(0 if nodes.is_empty() else 42)


func _verify_claim(card: Dictionary, weapon: String, nodes: Array) -> void:
	var state := RunState.new(SEED, [], weapon, nodes)
	assert_bool(state.advance_to(0, 0)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	var reward := state.pending_reward_id()
	assert_bool(state.claim_contract_reward(reward, card)).is_true()
	assert_bool(state.claim_contract_reward(reward, card)).is_false()
	assert_array(state.positive_marks).has_size(1)
	if card.has("mechanic_id"):
		var params := RunBuild.mechanic_parameters(state.all_marks(), weapon)
		assert_dict(params[card.mechanic_id]).is_equal(card.params)
		for value in params[card.mechanic_id].values():
			assert_bool(is_finite(value)).is_true()
	else:
		var factor := RunBuild.apply_to(1.0, card.mark.effect, state.positive_marks)
		assert_float(factor).is_equal(clampf(1.0 + card.mark.amount, 0.0, 2.0))
		assert_bool(is_finite(factor) and factor != 1.0).is_true()
	_check_bounds(state)


func test_every_event_draws_within_a_bounded_seed_range() -> void:
	var catalog := EventCatalog.load_catalog()
	assert_array(catalog).has_size(31)
	for nodes in [[], _full]:
		var opening := RunContent.opening(nodes)
		var union := {}
		for floor_number in range(1, 4):
			var pool := catalog.filter(func(e): return EventCatalog.in_pool(e, floor_number, opening))
			var seen := {}
			for draw_seed in 2048:
				var event := EventCatalog.pick_weighted(pool, draw_seed)
				seen[event.id] = true
				union[event.id] = true
				if seen.size() == pool.size():
					break
			assert_int(seen.size()).is_equal(pool.size())
		assert_int(union.size()).is_equal(13 if nodes.is_empty() else 31)


func _check_bounds(state: RunState) -> void:
	assert_bool(state.health > 0 and state.health <= state.effective_max_health()).is_true()
	var max_coins := RunState.INITIAL_CURRENCY + 24 * RunState.ELITE_CURRENCY_REWARD + RunState.EVENT_RUN_INCOME_CAP
	assert_bool(state.currency >= 0 and state.currency <= max_coins).is_true()
	assert_int(state.currency).is_equal(RunState.INITIAL_CURRENCY + state.collected_coins)
	assert_bool(state.event_income_this_floor >= 0 and state.event_income_this_floor <= RunState.EVENT_FLOOR_INCOME_CAP).is_true()
	assert_bool(state.event_income_total >= 0 and state.event_income_total <= RunState.EVENT_RUN_INCOME_CAP).is_true()
	for factor in RunBuild.multipliers(state.all_marks()).values():
		assert_bool(is_finite(factor) and factor >= 0.0 and factor <= 2.0).is_true()


func test_four_weapons_clear_and_credit_once_in_both_pools() -> void:
	var root := Fixture.scratch_root()
	assert_int(DirAccess.make_dir_recursive_absolute(root)).is_equal(OK)
	var ledger := SettlementCoordinator.new(root)
	var balance := 0
	for nodes in [[], _full]:
		for weapon in ContractDraft.WEAPONS:
			var state := RunState.new(SEED, [], weapon, nodes)
			for floor_index in 3:
				_walk_floor(state, floor_index)
				if floor_index < 2:
					assert_bool(state.commit_weapon_reselect()).is_true()
			assert_bool(state.is_run_completed()).is_true()
			assert_int(state.floors_cleared).is_equal(3)
			assert_array(state.seen_event_ids).has_size(6)
			assert_int(state.meta_currency_preview()).is_equal(12)
			var id := "%s-%d" % [weapon, nodes.size()]
			var record := RunSaveCodec.encode(0, id, RunSaveCodec.TERMINAL_RECEIPT, 1, state, [], TIMING, id)
			assert_str(RunSaveCodec.validation_error(record.payload, 0)).is_empty()
			balance += 12
			for replay in 2:
				assert_int(ledger.settle(record.payload)).is_equal(OK)
				assert_int(ledger.read_meta().envelope.payload.meta_currency).is_equal(balance)
	for file in DirAccess.get_files_at(root):
		assert_int(DirAccess.remove_absolute(root.path_join(file))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(root)).is_equal(OK)


## 往返实验固定第一层馈赠，第二层不领新印记，隔离转换本身的收益。
func _walk_floor(state: RunState, floor_index: int, fixed: Variant = null) -> void:
	for index in 8:
		assert_bool(state.advance_to(floor_index, index)).is_true()
		if state.current_node_type() in RunState.COMBAT_NODE_TYPES:
			state.begin_battle()
			assert_bool(state.report_battle_result(true)).is_true()
			assert_bool(state.report_battle_result(true)).is_false()
			var reward := state.pending_reward_id()
			if not reward.is_empty():
				if fixed == null:
					var rng := RandomNumberGenerator.new()
					rng.seed = hash("%d:%d" % [state.seed_value, state.reward_index])
					var cards := ContractDraft.draw(_catalog, state.pity_offset_permille, rng,
						state.weapon_id, state.run_start_snapshot)
					state.apply_pity_update(ContractDraft.next_offset(state.pity_offset_permille, cards))
					assert_bool(state.claim_contract_reward(reward, cards[0], true)).is_true()
				elif fixed.is_empty():
					assert_bool(state.claim_reward(reward, [])).is_true()
				else:
					assert_bool(state.claim_contract_reward(reward, fixed.pop_front(), true)).is_true()
		else:
			assert_bool(state.begin_node_option()).is_true()
			assert_bool(state.commit_node_leave()).is_true()
			assert_bool(state.commit_node_leave()).is_false()
		_check_bounds(state)


func test_all_ordered_round_trips_consume_surplus_and_commit_once() -> void:
	var view := auto_free(RESELECT.instantiate()) as WeaponReselectView
	add_child(view)
	for nodes in [[], _full]:
		var purchases := 0
		for source in ContractDraft.WEAPONS:
			for target in ContractDraft.WEAPONS:
				if target == source:
					continue
				var state := RunState.new(SEED, [], source, nodes)
				var gifts := _catalog.filter(func(c):
					return c.mark.kind == source and c.has("mechanic_id") and c.unlock_node == 0)
				assert_array(gifts).has_size(2)
				_walk_floor(state, 0, gifts)
				assert_array(gifts).is_empty()
				var initial := _value(state.positive_marks)
				purchases += _swap(view, state, target)
				_walk_floor(state, 1, [])
				purchases += _swap(view, state, source)
				assert_str(state.weapon_id).is_equal(source)
				assert_int(_value(state.positive_marks)).is_less_equal(initial)
		assert_int(purchases).is_greater(0)
		print("T8 gameplay_nodes=%d pairs=12 purchases=%d" % [nodes.size(), purchases])


func _value(marks: Array) -> int:
	var total := 0
	for mark in marks:
		total += PRICE[mark.rarity]
	return total


func _swap(view: WeaponReselectView, state: RunState, target: String) -> int:
	var before := state.snapshot()
	var record := RunSaveCodec.encode(0, "swap", RunSaveCodec.WEAPON_RESELECT, 1, state, [], TIMING)
	assert_str(RunSaveCodec.validation_error(record.payload, 0)).is_empty()
	view.show_reselect(state)
	view.begin_reshape()
	assert_bool(view.select_target(target)).is_true()
	var preview := view.get_preview()
	view.go_back()
	assert_bool(view.select_target(target)).is_true()
	assert_dict(view.get_preview()).is_equal(preview)
	assert_dict(state.snapshot()).is_equal(before)
	var resumed := RunSaveCodec.decode(record, 0)
	assert_int(resumed.error).is_equal(OK)
	view.show_reselect(resumed.state)
	assert_dict(view.get_preview()).is_empty()
	assert_bool(view.select_target(target)).is_false()
	view.begin_reshape()
	assert_bool(view.select_target(target)).is_true()
	assert_dict(view.get_preview()).is_equal(preview)
	var surplus := _value(state.positive_marks) - _value(preview.positive_marks)
	var cap: int = [16, 24][state.floor_index]
	assert_int(preview.points).is_equal(mini(cap, floori(surplus * 0.8)))
	var spent := 0
	for i in preview.candidates.size():
		var offer: Dictionary = preview.candidates[i]
		assert_bool(ContractDraft.in_pool(offer.contract, target, state.run_start_snapshot)).is_true()
		assert_int(offer.price).is_equal(PRICE[offer.contract.rarity])
		var id: String = offer.contract.id
		assert_bool(state.commit_weapon_reselect(target, [id, id])).is_false()
		if offer.price > preview.points:
			assert_bool(state.commit_weapon_reselect(target, [id])).is_false()
		if spent == 0 and not WeaponCarryover.select(preview, [id]).is_empty():
			assert_bool(view.select_candidate(i)).is_true()
			spent = offer.price
	assert_dict(state.snapshot()).is_equal(before)
	assert_bool(spent >= 0 and spent <= preview.points).is_true()
	var commit := func(weapon, ids, confirmations):
		assert_bool(state.commit_weapon_reselect(weapon, ids, confirmations)).is_true()
	view.submitted.connect(commit, CONNECT_ONE_SHOT)
	assert_bool(view.submit_confirm()).is_true()
	var committed := state.snapshot()
	assert_bool(view.submit_confirm()).is_false()
	assert_bool(state.commit_weapon_reselect(before.weapon_id)).is_false()
	assert_dict(state.snapshot()).is_equal(committed)
	assert_str(state.weapon_id).is_equal(target)
	assert_int(state.currency).is_equal(before.currency)
	assert_int(state.health).is_equal(before.health)
	assert_int(_value(state.positive_marks)).is_equal(_value(preview.positive_marks) + spent)
	assert_int(state.positive_marks.size()).is_less_equal(before.positive_marks.size())
	assert_int(state.negative_marks.size()).is_less_equal(before.negative_marks.size())
	var saved := RunSaveCodec.encode(0, "swap", RunSaveCodec.MAP, 2, state, [], TIMING)
	assert_str(RunSaveCodec.validation_error(saved.payload, 0)).is_empty()
	return int(spent > 0)


func test_base_attributes_still_cap_at_double() -> void:
	for effect in ContractDraft.BASIC_EFFECTS:
		var marks := [{"effect": effect, "amount": 0.8}, {"effect": effect, "amount": 0.9}]
		assert_float(RunBuild.apply_to(10.0, effect, marks)).is_equal(20.0)
