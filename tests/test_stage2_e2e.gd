extends GdUnitTestSuite

## 种子 14 首层有双怪，前两间商店依次售卖休息处全选和商店折扣。
## 阶段 6 首局只抽 12 条共享事件与堆栈排序，固定六次不重复抽取的顺序。
const SEED := 14
const RunSceneFixture = preload("res://tests/support/run_scene_fixture.gd")
const BattleSettlement := preload("res://scripts/demo/battle_settlement.gd")
const EVENT_IDS := ["pawn_step", "lost_knife", "second_stamp", "warm_stone", "paper_bird", "night_watch"]

var _run: RunController


func before_test() -> void:
	_run = scene_runner(auto_free(RunSceneFixture.instantiate())).scene() as RunController


func after_test() -> void:
	_run = null


func _wait_for(condition: Callable, ticks: int = 240) -> bool:
	for tick in ticks:
		if condition.call():
			return true
		await get_tree().physics_frame
	return condition.call()


func _touch(target: Control) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.pressed = pressed
		event.position = target.get_global_rect().get_center()
		_run.get_viewport().push_input(event, true)


func _ticks(count: int) -> void:
	for tick in count:
		await get_tree().physics_frame


func _battle(floor_index: int, node_type: String, inspect: bool) -> void:
	var state := _run.get_run_state()
	var room := _run.get_current_room()
	var player := room.get_player()
	var enemies := room.get_enemies()
	var currency_before := state.currency
	assert_int(player.get_health()).is_equal(state.health)
	assert_int(player.get_last_stand_charges()).is_equal(state.last_stand_charges)
	if state.node_index == 0:
		assert_int(player.get_last_stand_charges()).is_equal(EconomyRules.last_stand_per_floor())
	if floor_index == 0 and state.node_index > 0 and inspect:
		assert_int(player.get_last_stand_charges()).is_zero()
	if floor_index > 0:
		# 第 2、3 层真实家族波次：与进战同一份确定性计划逐项一致。
		var route_entry := RouteGenerator.node_at(
			_run.get_route(), floor_index, state.node_index
		)
		var expected_kinds := RunController.battle_wave_kinds(
			_run.get_run_state().seed_value, floor_index, state.node_index,
			node_type, str(route_entry.get("variant", "")),
		)
		if floor_index == RouteGenerator.FLOOR_2_INDEX and node_type == RouteGenerator.TYPE_BOSS \
				and route_entry.get("variant") == RouteGenerator.VARIANT_ROBOT:
			expected_kinds.assign([Enemy.KIND_CHASER, Enemy.KIND_PLANT])
		assert_array(room.get_enemy_kinds()).is_equal(expected_kinds)
	room.parameters.edit("enemy.death_fade_ticks", 2)
	if inspect and floor_index == 0:
		if state.node_index == 0:
			assert_array(room.get_enemy_kinds()).contains_exactly_in_any_order([
				Enemy.KIND_CHASER, Enemy.KIND_PLANT,
			])
			player.position.x = 225.0 * room.world_scale
			assert_bool(await _wait_for(func(): return room.get_active_projectile_count() > 0)).is_true()
			var projectile := room.get_active_projectiles()[0] as EnemyProjectile
			assert_int(projectile.damage).is_equal(Enemy.PLANT_PROJECTILE_DAMAGE)
			assert_float(projectile.velocity.x).is_less(0.0)
			assert_bool(player.take_damage(player.get_health(), enemies[0].global_position)).is_true()
			assert_int(player.get_health()).is_equal(1)
			assert_int(player.get_last_stand_charges()).is_zero()
		elif node_type == RouteGenerator.TYPE_ELITE:
			assert_array(room.get_enemy_kinds()).is_equal([Enemy.KIND_ELITE])
			var elite: Enemy = enemies[0]
			assert_int(elite.get_health()).is_equal(50)
			assert_bool(await _wait_for(elite.is_charging)).is_true()
		elif node_type == RouteGenerator.TYPE_BOSS:
			assert_array(room.get_enemy_kinds()).is_equal([Enemy.KIND_CHIMERA_BOSS])
			var boss: Enemy = enemies[0]
			assert_int(boss.get_health()).is_equal(90)
			assert_bool(boss.is_targetable()).is_true()
			assert_bool(boss.take_damage(45, player.global_position)).is_true()
			assert_int(boss.get_health()).is_equal(45)
			assert_bool(await _wait_for(boss.is_phase_two, 12)).is_true()
			# 半血后仍可被真实挥砍命中；固定在接触核心之外，避免把这一刀误测成碰伤。
			boss.set_physics_process(false)
			boss.global_position = player.global_position + Vector2(0.0, 4.0 * room.world_scale)
			var player_hurt := player.get_hurt_box()
			boss.global_position.x += player_hurt.end.x - boss.get_contact_box().position.x + 4.0 * room.world_scale
			assert_bool(HitboxResolver.overlaps(player_hurt, boss.get_contact_box())).is_false()
			var player_health := player.get_health()
			var slash := ActionState.of_axis(0.0)
			slash.attack_pressed = true
			var input := ScriptedInputSource.new()
			input.set_frames([slash])
			player.set_input_source(input)
			var combat := room.get_node("RoomCombat") as RoomCombat
			assert_bool(await _wait_for(func(): return combat.get_hit_count() == 1, 20)).is_true()
			assert_int(boss.get_health()).is_less(45)
			assert_int(player.get_health()).is_equal(player_health)
			boss.set_physics_process(true)

	for index in enemies.size():
		var enemy: Enemy = enemies[index]
		enemy.notify_contact_landed()
		assert_bool(enemy.take_damage(enemy.get_health(), player.global_position)).is_true()
		assert_int(enemy.get_health()).is_zero()
		if inspect and floor_index == 0 and state.node_index == 0 and index == 0:
			await _ticks(3)
			assert_int(room.get_enemies().size()).is_equal(1)
			assert_bool(_run.is_awaiting_contract()).is_false()

	if node_type != RouteGenerator.TYPE_BOSS:
		assert_bool(await _wait_for(_run.is_awaiting_contract)).is_true()
		var offers := _run.get_offered_contracts()
		# 优先领取一枚普通印记，为休息处强化留出下一档。
		var chosen := 0
		for index in offers.size():
			if offers[index]["rarity"] == "common":
				chosen = index
				break
		assert_bool(_run.choose_contract(chosen)).is_true()
	elif floor_index < 2:
		assert_bool(await BattleSettlement.win_node(room, _run, node_type, floor_index)).is_true()
		assert_int(state.floors_cleared).is_equal(floor_index + 1)
		assert_bool(_run.continue_weapon_reselect()).is_true()
	else:
		assert_bool(await _wait_for(_run.is_awaiting_restart)).is_true()
		assert_str(_run.get_summary_text()).contains(RunController.VICTORY_TITLE)
	if node_type == RouteGenerator.TYPE_BOSS:
		assert_int(state.currency - currency_before).is_equal(RunState.currency_reward_for_node_type(node_type))


func _shop(floor_index: int) -> Array:
	var state := _run.get_run_state()
	var view := _run.get_shop_view()
	assert_bool(view.visible).is_true()
	var initial := state.shop_slots().duplicate(true)
	var categories := initial.map(func(slot: Dictionary): return slot["category"])
	assert_array(categories).is_equal(["contract", "contract", "contract", "supplement", "supplement", "benediction"])
	if floor_index < 2:
		var benediction: Dictionary = initial[5]
		var expected := RunState.BENEDICTION_REST_ANY if floor_index == 0 else RunState.BENEDICTION_SHOP_DISCOUNT
		assert_str(benediction["item_id"]).is_equal(expected)
		var before := state.currency
		_touch(view.get_slot_rect(5))
		assert_bool(state.has_benediction(expected)).is_true()
		assert_int(state.currency).is_equal(before - int(benediction["price"]))
		if floor_index == 1:
			assert_float(state.shop_discount_multiplier()).is_equal_approx(0.8, 0.001)
			for index in 5:
				var slot: Dictionary = state.shop_slots()[index]
				assert_int(slot["price"]).is_equal(roundi(0.8 * int(initial[index]["base_price"])))
	else:
		var before := state.currency
		var cost := state.current_shop_purify_price()
		var negatives := state.negative_marks.duplicate(true)
		_touch(view.get_purify_button())
		assert_bool(view.is_panel_open()).is_true()
		_touch(view.get_node("PurifyPanel/Rows").get_child(0) as Control)
		await get_tree().process_frame
		negatives.pop_front()
		assert_array(state.negative_marks).is_equal(negatives)
		assert_int(state.currency).is_equal(before - cost)
		_touch(view.get_refresh_button())
		assert_int(state.shop_refresh_count()).is_equal(1)
		assert_int(state.currency).is_equal(before - cost - 15)
		assert_bool(state.shop_slots() != initial).is_true()
		var available := [3, 4].filter(state.can_buy_shop_slot)
		assert_bool(not available.is_empty()).is_true()
		if not available.is_empty():
			var index: int = available[0]
			var supplement: Dictionary = state.shop_slots()[index]
			var price := roundi(0.8 * int(supplement["base_price"]))
			_touch(view.get_slot_rect(index))
			assert_bool(state.shop_slots()[index]["sold"]).is_true()
			assert_int(state.currency).is_equal(before - cost - 15 - price)
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_bool(state.is_node_settled()).is_false()
	var shelves := [initial, state.shop_slots().duplicate(true)]
	_touch(view.get_leave_button())
	assert_bool(view.visible).is_false()
	return shelves


func _rest(floor_index: int) -> void:
	var state := _run.get_run_state()
	var view := _run.get_rest_view()
	assert_bool(view.visible).is_true()
	if floor_index == 0:
		var max_hp := state.effective_max_health()
		var before := state.health
		var negatives := state.negative_marks.duplicate(true)
		assert_bool(state.has_benediction(RunState.BENEDICTION_REST_ANY)).is_true()
		_touch(view.get_node("Main/Heal") as Control)
		assert_int(state.health).is_equal(mini(max_hp, before + ceili(max_hp * 0.30)))
		assert_bool(state.rest_heal_used()).is_true()
		assert_bool(_run.submit_rest_heal()).is_false()
		var options := state.rest_enhance_options()
		assert_bool(options.size() > 0).is_true()
		var index: int = options[0]["index"]
		var old_mark: Dictionary = state.positive_marks[index].duplicate(true)
		var next: Dictionary = options[0]["contract"]
		_touch(view.get_node("Main/Enhance") as Control)
		_touch(view.get_node("EnhancePanel/Rows").get_child(0) as Control)
		assert_bool(state.rest_enhance_used()).is_true()
		assert_bool(_run.submit_rest_enhance(index)).is_false()
		assert_str(state.positive_marks[index]["id"]).is_equal(old_mark["id"])
		assert_str(state.positive_marks[index]["rarity"]).is_equal(next["rarity"])
		assert_float(state.positive_marks[index]["amount"]).is_equal_approx(next["mark"]["amount"], 0.0001)
		assert_array(state.negative_marks).is_equal(negatives)
		assert_bool(_run.is_awaiting_rest()).is_true()
		assert_bool(state.is_node_settled()).is_false()
	elif state.health < state.effective_max_health():
		_touch(view.get_node("Main/Heal") as Control)
	_touch(view.get_node("Leave") as Control)
	assert_bool(view.visible).is_false()


func _event() -> Dictionary:
	var state := _run.get_run_state()
	var view := _run.get_event_view()
	var id: String = state.current_event()["id"]
	assert_bool(view.visible).is_true()
	if id == "night_watch":
		var before := Vector2i(state.health, state.currency)
		_touch(view.get_choice_button(0))
		assert_bool(view.get_node("Result").visible).is_true()
		assert_int(state.health).is_equal(before.x - 6)
		assert_int(state.currency).is_equal(before.y - 4 + 7)
		assert_int(state.event_receipt()["currency_granted"]).is_equal(7)
		await _ticks(EventView.PANEL_GRACE_TICKS + 1)
		_touch(view.get_node("Result/Continue") as Control)
	else:
		_touch(view.get_choice_button(state.event_free_choice_index()))
	assert_bool(view.visible).is_false()
	return {"id": id, "receipt": state.event_receipt().duplicate(true)}


func _play_route() -> Array:
	var route := _run.get_route().duplicate(true)
	assert_int(route.size()).is_equal(24)
	var trace := [route]
	var state := _run.get_run_state()
	for node: Dictionary in route:
		var f: int = node["floor_index"]
		var n: int = node["node_index"]
		var kind: String = node["type"]
		assert_bool(_run.select_node(f, n)).is_true()
		match kind:
			RouteGenerator.TYPE_SHOP:
				trace.append(await _shop(f))
			RouteGenerator.TYPE_REST:
				_rest(f)
			RouteGenerator.TYPE_EVENT:
				trace.append(await _event())
			_:
				await _battle(f, kind, true)
		assert_bool(state.is_node_settled()).is_true()
		trace.append(state.snapshot())
		await get_tree().process_frame
	assert_array(state.seen_event_ids).is_equal(EVENT_IDS)
	assert_int(state.floors_cleared).is_equal(3)
	assert_bool(state.is_run_completed()).is_true()
	return trace


func test_two_complete_runs_reproduce_route_shelves_events_and_settlements() -> void:
	assert_int(EventCatalog.events().size()).is_greater_equal(EventCatalog.MIN_EVENTS)
	_run.start_run(SEED)
	var first := await _play_route()
	await _ticks(RunController.RESTART_GRACE_TICKS + 1)
	assert_bool(_run.restart_same_seed()).is_true()
	assert_int(_run.get_run_state().seed_value).is_equal(SEED)
	assert_array(_run.get_run_state().seen_event_ids).is_empty()
	assert_array(await _play_route()).is_equal(first)


func test_lethal_adv_cancel_preserves_resources_then_confirmation_bypasses_last_stand() -> void:
	_run.start_run(1)
	var route := _run.get_route()
	for index in 3:
		var kind: String = route[index]["type"]
		assert_bool(_run.select_node(0, index)).is_true()
		if kind == RouteGenerator.TYPE_SHOP:
			assert_bool(_run.submit_shop_leave()).is_true()
		else:
			await _battle(0, kind, false)
	var state := _run.get_run_state()
	state.health = 12
	var before := state.currency
	assert_bool(_run.select_node(0, 3)).is_true()
	assert_str(state.current_event()["id"]).is_equal("blood_scale")
	var view := _run.get_event_view()
	var lethal := view.get_choice_button(0)
	assert_str(lethal.get_node("Label").text).contains("致死")
	assert_that(view.get_choice_text_color(0)).is_equal(view.get_cost_tone_color())
	_touch(lethal)
	assert_bool(view.is_confirming_lethal()).is_true()
	await _ticks(EventView.PANEL_GRACE_TICKS + 1)
	_touch(view.get_node("Modal/Cancel") as Control)
	assert_bool(view.is_confirming_lethal()).is_false()
	assert_int(state.health).is_equal(12)
	assert_int(state.currency).is_equal(before)
	assert_bool(state.is_node_settled()).is_false()
	await _ticks(EventView.PANEL_GRACE_TICKS + 1)
	_touch(lethal)
	await _ticks(EventView.PANEL_GRACE_TICKS + 1)
	_touch(view.get_node("Modal/Confirm") as Control)
	assert_bool(state.is_run_defeated()).is_true()
	assert_int(state.health).is_zero()
	assert_int(state.last_stand_charges).is_equal(EconomyRules.last_stand_per_floor())
	assert_int(state.currency).is_equal(before)
	assert_str(_run.get_message_text()).contains(RunController.DEFEAT_TEXT)
	await _ticks(RunController.RESTART_GRACE_TICKS + 1)
	_touch(_run.get_node("Message/RestartSameSeedButton") as Control)
	assert_int(_run.get_run_state().seed_value).is_equal(1)
	assert_int(_run.get_run_state().health).is_equal(EconomyRules.initial_health())
	assert_array(_run.get_route()).is_equal(route)
	assert_array(_run.get_run_state().seen_event_ids).is_empty()
