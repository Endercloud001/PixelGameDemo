extends GdUnitTestSuite

const FULL := [1, 2, 3, 4, 5, 6, 17, 18, 19]


func test_weapon_unlock_quotas_and_draft_sizes() -> void:
	var catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	assert_array(catalog).has_size(176)
	assert_array(catalog.filter(func(c): return c.get("unlock_node") == 0)).has_size(92)
	assert_array(catalog.filter(func(c): return c.mark.kind == "general")).has_size(48)
	for weapon in ContractDraft.WEAPONS:
		var counts := {}
		var initial := 0
		var full := 0
		var basic := 0
		for entry: Dictionary in catalog:
			if ContractDraft.in_pool(entry, weapon, RunContent.opening()):
				initial += 1
			if ContractDraft.in_pool(entry, weapon, RunContent.opening(FULL)):
				full += 1
			if entry.mark.kind != weapon:
				continue
			var node := int(entry.get("unlock_node", -1))
			counts[node] = counts.get(node, 0) + 1
			if not entry.has("mechanic_id"):
				assert_int(node).is_zero()
				basic += 1
			if node == 19:
				assert_str(entry.rarity).is_equal("epic")
		assert_int(basic).is_equal(18)
		assert_int(initial).is_equal(32)
		assert_int(full).is_equal(80)
		assert_dict(counts).is_equal({0: 20, 3 + ContractDraft.WEAPONS.find(weapon): 6, 18: 4, 19: 2})


func _catalog() -> Dictionary:
	var entries := {}
	for entry in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		entries[entry.id] = entry
	return entries


func _claim(entry: Dictionary) -> RunState:
	var state := RunState.new(5, [], entry.mark.kind, FULL)
	state.advance_to(0, 0)
	state.begin_battle()
	state.report_battle_result(true)
	assert_bool(state.claim_contract_reward(state.pending_reward_id(), entry)).is_true()
	return state


func _option(state: RunState, kind: String) -> RunState:
	var data := state.snapshot()
	data.node_index = 5
	data.current_node_type = kind
	data.node_settled = false
	data.option_consumed = false
	data.currency = 100
	state = RunState.from_snapshot(data)
	assert_bool(state.begin_node_option()).is_true()
	return state


func test_every_new_mechanism_enhances_and_purifies_separately() -> void:
	var seen := {}
	var additions := {}
	for entry: Dictionary in _catalog().values():
		if entry.mark.kind == "general" or entry.id in RunContent.LEGACY_CONTRACTS:
			continue
		var id: String = entry.mechanic_id
		seen[id] = true
		additions[entry.mark.kind] = additions.get(entry.mark.kind, 0) + 1
		var state := _option(_claim(entry), RouteGenerator.TYPE_REST)
		assert_bool(state.commit_rest_enhance(0)).is_true()
		var enhanced := RunBuild.mechanic_parameters(state.all_marks(), state.weapon_id)
		var key: String = entry.enhanced.keys()[0]
		assert_float(enhanced[id][key]).is_greater(entry.params[key])
		assert_dict(enhanced["-" + id]).is_equal(entry.params)
		var percent := float(entry.enhanced[key]) - (1.0 if key == "damage_scale" else 0.0)
		assert_str(ContractView.describe_mark(state.positive_marks[0])).contains(
			str(roundi(percent * 100)) + "%")
		state = _option(state, RouteGenerator.TYPE_SHOP)
		assert_bool(state.commit_shop_purify()).is_true()
		var purified := RunBuild.mechanic_parameters(state.all_marks(), state.weapon_id)
		assert_dict(purified[id]).is_equal(enhanced[id])
		assert_bool(purified.has("-" + id)).is_false()
	assert_int(seen.size()).is_equal(24)
	assert_dict(additions).is_equal({"longsword": 8, "dual_blades": 8, "bow": 6, "staff": 2})


func test_direct_hits_settle_the_new_mechanisms(id: String, damage: int, benefit: String,
		test_parameters := [
			["longsword_first_edge", 15, ""], ["longsword_iron_oath", 10, "guard"],
			["longsword_red_return", 10, "heal"], ["longsword_bell_strike", 15, "echo"],
			["longsword_ankle_cut", 10, "slow"], ["longsword_last_stand", 15, ""],
			["longsword_iron_echo", 15, "echo"], ["longsword_ward_break", 15, ""],
			["dual_blades_ambush", 12, ""], ["dual_blades_cross_guard", 9, "guard"],
			["dual_blades_second_wind", 9, "heal"], ["dual_blades_twin_echo", 12, "echo"],
			["dual_blades_frost_fang", 9, "slow"], ["dual_blades_blood_chase", 12, ""],
			["dual_blades_blade_vault", 9, "guard"], ["dual_blades_fatal_dance", 12, ""],
			["bow_long_draw", 15, ""], ["bow_close_guard", 10, "guard"],
			["bow_quick_drain", 10, "heal"], ["bow_split_echo", 15, "echo"],
			["bow_pin_shot", 10, "slow"], ["bow_finisher", 15, ""],
			["staff_mana_shell", 10, "guard"], ["staff_pulse_echo", 15, "echo"],
		]) -> void:
	var room := scene_runner("res://scenes/rooms/room_01.tscn").scene() as BattleRoom
	var player := room.get_player()
	var enemy := room.get_enemy()
	var combat := room.get_node("RoomCombat") as RoomCombat
	var entry: Dictionary = _catalog()[id]
	var weapon: String = entry.mark.kind
	player.equip_weapon(weapon)
	player.apply_run_marks([entry.mark, entry.negative_mark])
	enemy.set_physics_process(false)
	player.position = Vector2(200, 150)
	enemy.position = Vector2(310 if id == "bow_long_draw" else 225, 150)
	if id == "bow_finisher":
		enemy.take_damage(15, player.position)
	if id == "longsword_ankle_cut":
		enemy.take_damage(1, player.position)
	if benefit == "heal" or id == "longsword_last_stand":
		player.set_health(10)
	if id in ["longsword_bell_strike", "longsword_ward_break"]:
		player.add_barrier(1)
	var initial := enemy.get_health()
	var input := ScriptedInputSource.new()
	player.set_input_source(input)
	if weapon in ["longsword", "dual_blades"]:
		var frames: Array[ActionState] = []
		for tick in 30:
			var frame := ActionState.new()
			frame.attack_pressed = tick == 0
			frame.attack_held = true
			frames.append(frame)
		input.set_frames(frames)
	else:
		combat.request_player_volley([{"origin": enemy.get_visual_anchor() - Vector2(5, 0),
			"velocity": Vector2(300, 0), "damage": 10}], "hold" if benefit == "echo" else "tap")
	for tick in 30:
		await get_tree().physics_frame
	assert_int(initial - enemy.get_health()).is_equal(damage)
	match benefit:
		"guard": assert_int(player.get_barrier()).is_equal(2 if weapon == "dual_blades" else 4)
		"heal": assert_int(player.get_health()).is_equal(12 if weapon == "dual_blades" else 13)
		"slow": assert_float(enemy.get_slow_ratio()).is_equal_approx(0.4, 0.001)


func _record(state: RunState) -> Dictionary:
	var timing := {"total_seconds": 3, "battle_seconds": 2, "non_battle_seconds": 1}
	return RunSaveCodec.encode(0, "carry", RunSaveCodec.MAP, 1, state, [], timing)


func test_locked_conversion_round_trips_without_unlocking_purchases_or_future_drafts() -> void:
	var entries := _catalog()
	var state := RunState.new(17)
	for index in 2:
		var data := state.snapshot()
		data.floor_index = 0
		data.node_index = 0
		data.reward_pending = true
		state = RunState.from_snapshot(data)
		var id: String = ["longsword_heavy_slash", "longsword_blade_wave"][index]
		assert_bool(state.claim_contract_reward(state.pending_reward_id(), entries[id])).is_true()
	var boss := state.snapshot()
	boss.node_index = 7
	boss.current_node_type = RouteGenerator.TYPE_BOSS
	boss.node_settled = false
	boss.battle_consumed = true
	boss.weapon_reselect_pending = true
	boss.floors_cleared = 1
	state = RunState.from_snapshot(boss)
	var preview := state.preview_weapon_reselect("bow")
	assert_str(preview.converted[0].source_contract_id).is_equal("bow_heavy_shot")
	assert_array(preview.candidates).has_size(6)
	for offer in preview.candidates:
		assert_int(int(offer.contract.unlock_node)).is_zero()
	assert_bool(state.commit_weapon_reselect("bow", ["bow_heavy_shot"])).is_false()
	assert_bool(state.commit_weapon_reselect("bow")).is_true()
	var record := _record(state)
	var root := "user://carry-" + Crypto.new().generate_random_bytes(12).hex_encode()
	assert_int(DirAccess.make_dir_recursive_absolute(root)).is_equal(OK)
	var store := RunSaveCodec.store(root, 0)
	assert_int(store.write(record)).is_equal(OK)
	var saved := RunSaveCodec.store(root, 0).read()
	assert_int(saved.status).is_equal(SaveStore.Status.OK)
	assert_int(store.delete_archive()).is_equal(OK)
	assert_int(DirAccess.remove_absolute(root)).is_equal(OK)
	var decoded := RunSaveCodec.decode(saved.envelope, 0)
	assert_int(decoded.error).override_failure_message(str(decoded.get("field"))).is_equal(OK)
	if decoded.error != OK:
		return
	state = decoded.state
	assert_str(state.positive_marks[0].source_contract_id).is_equal("bow_heavy_shot")
	assert_str(state.negative_marks[0].source_contract_id).is_equal("bow_heavy_shot")
	assert_dict(state.run_start_snapshot).is_equal(RunContent.opening())
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	for roll in 50:
		var cards := ContractDraft.draw(entries.values(), 2000, rng, "bow", state.run_start_snapshot)
		assert_array(cards).has_size(3)
		for card in cards:
			assert_int(int(card.unlock_node)).is_zero()
	var pending := state.snapshot()
	pending.reward_pending = true
	state = RunState.from_snapshot(pending)
	assert_bool(state.claim_contract_reward(state.pending_reward_id(), entries.bow_heavy_shot)).is_false()


func test_unreachable_and_stage6_only_marks_are_rejected_in_saves() -> void:
	var state := _claim(_catalog().longsword_first_edge)
	var record := _record(state)
	assert_int(RunSaveCodec.decode(record, 0).error).is_equal(OK)
	for opening in [RunContent.legacy(), RunContent.opening()]:
		record.payload.run_state.run_start_snapshot = opening
		assert_int(RunSaveCodec.decode(record, 0).error).is_equal(ERR_INVALID_DATA)


func test_charge_conflict_and_actual_loss_after_purification() -> void:
	var entries := _catalog()
	var rapid: Dictionary = entries.bow_rapid_shot
	assert_array(ContractSelection.bow_conflicts(entries.bow_split_echo, [rapid.mark],
		[rapid.negative_mark])).is_equal(["裂响"])
	assert_array(ContractSelection.bow_conflicts(entries.bow_split_echo, [rapid.mark], [])).is_empty()
	var room := scene_runner("res://scenes/rooms/room_01.tscn").scene() as BattleRoom
	var player := room.get_player()
	var enemy := room.get_enemy()
	var combat := room.get_node("RoomCombat") as RoomCombat
	enemy.set_physics_process(false)
	player.position = Vector2(200, 150)
	enemy.position = Vector2(225, 150)
	player.equip_weapon("bow")
	player.set_health(10)
	var state := _option(_claim(entries.bow_quick_drain), RouteGenerator.TYPE_REST)
	assert_bool(state.commit_rest_enhance(0)).is_true()
	player.apply_run_marks(state.all_marks())
	var shot := {"origin": enemy.get_visual_anchor() - Vector2(5, 0),
		"velocity": Vector2(300, 0), "damage": 10}
	combat.request_player_volley([shot], "hold")
	for tick in 15:
		await get_tree().physics_frame
	assert_int(enemy.get_health()).is_equal(22)
	state = _option(state, RouteGenerator.TYPE_SHOP)
	assert_bool(state.commit_shop_purify()).is_true()
	player.apply_run_marks(state.all_marks())
	combat.request_player_volley([shot], "hold")
	for tick in 15:
		await get_tree().physics_frame
	assert_int(enemy.get_health()).is_equal(12)
	enemy.take_damage(8, player.position)
	combat.request_player_volley([shot], "tap")
	for tick in 15:
		await get_tree().physics_frame
	assert_int(player.get_health()).is_equal(12)
