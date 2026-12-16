extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"

class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()

var _room: BattleRoom
var _player: Player
var _combat: RoomCombat
var _enemy: Enemy
var _source: ScriptedInputSource
var _probe: PhysicsProbe


func before_test() -> void:
	_room = scene_runner(ROOM).scene() as BattleRoom
	_player = _room.get_player()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_enemy = _room.get_enemy()
	_enemy.set_physics_process(false)
	_enemy.position = Vector2(225, 150)
	_player.position = Vector2(200, 150)
	_source = ScriptedInputSource.new()
	_player.set_input_source(_source)
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 50
	_room.add_child(_probe)


func _advance(ticks: int) -> void:
	for tick in ticks:
		await _probe.ticked


func _equip(id: String) -> void:
	assert_bool(_player.equip_weapon(id)).is_true()


func test_one_hp_target_reports_actual_loss_and_lethal() -> void:
	_enemy.take_damage(_enemy.get_health() - 1, _player.position)
	var receipts: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(receipt: Dictionary) -> void: receipts.append(receipt))
	var id := _combat.request_player_volley([{"origin": _enemy.get_visual_anchor(),
		"velocity": Vector2(100, 0), "damage": 20}], "tap")
	await _advance(2)
	assert_int(receipts.size()).is_equal(1)
	if receipts.size() == 1:
		var receipt := receipts[0]
		assert_int(receipt.attack_id).is_equal(id)
		assert_str(receipt.source_kind).is_equal("tap")
		assert_int(receipt.raw_damage).is_equal(20)
		assert_int(receipt.actual_hp_loss).is_equal(1)
		assert_bool(receipt.is_lethal).is_true()
		assert_bool(receipt.is_crit).is_false()


func test_barrier_absorbs_contact_and_clears_with_battle() -> void:
	_player.set_health(1)
	_player.set_last_stand_charges(1)
	var barrier_signals: Array[int] = []
	_player.barrier_changed.connect(func(value: int) -> void: barrier_signals.append(value))
	_player.add_barrier(1000)
	assert_int(_player.get_barrier()).is_equal(1000)
	_player.position = _enemy.position
	await _advance(1)
	assert_int(_combat.get_contact_hit_count()).is_equal(1)
	assert_int(_player.get_barrier()).is_equal(1000 - _enemy.get_contact_damage())
	assert_int(_player.get_health()).is_equal(1)
	assert_int(_player.get_last_stand_charges()).is_equal(1)
	_room.clear_pools()
	assert_int(_player.get_barrier()).is_zero()
	assert_array(barrier_signals).is_equal([1000, 1000 - _enemy.get_contact_damage(), 0])


func test_barrier_clears_before_room_emits_victory() -> void:
	_room.set_node_mode(true)
	_player.add_barrier(10)
	_enemy.set_physics_process(true)
	var amounts_at_victory: Array[int] = []
	_room.battle_won.connect(func() -> void: amounts_at_victory.append(_player.get_barrier()))
	_enemy.take_damage(_enemy.get_health(), _player.position)
	await _advance(25)
	assert_array(amounts_at_victory).is_equal([0])


func test_partial_absorption_spends_last_stand_only_on_remaining_lethal_damage() -> void:
	_player.add_barrier(2)
	_player.set_health(3)
	_player.set_last_stand_charges(1)
	assert_bool(_player.take_damage(5, _enemy.position)).is_true()
	assert_int(_player.get_barrier()).is_zero()
	assert_int(_player.get_health()).is_equal(1)
	assert_int(_player.get_last_stand_charges()).is_zero()


func test_volley_resolves_each_critical_hit_on_both_targets() -> void:
	_player.apply_run_marks([{"id": "crit", "effect": "player.crit_chance", "amount": 1.0}])
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [250, 300])
	for enemy in _room.get_enemies():
		enemy.set_physics_process(false)
		enemy.position.y = 110
	var receipts: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(receipt: Dictionary) -> void: receipts.append(receipt))
	var shot := {"origin": Vector2(220, 110), "velocity": Vector2(7200, 0),
		"damage": 8, "base_damage": 4, "penetration": 2}
	_combat.request_player_volley([shot, shot, shot])
	await _advance(2)
	assert_int(receipts.size()).is_equal(6)
	if receipts.size() == 6:
		assert_array(_raw_damage(receipts)).is_equal([12, 12, 12, 12, 12, 12])
		assert_bool(receipts.all(func(hit: Dictionary) -> bool: return hit.is_crit)).is_true()


func test_expiring_strong_slow_restores_weak_slow() -> void:
	_enemy.position.x = 400
	_enemy.set_physics_process(true)
	_enemy.apply_status(&"ice", &"slow", 0.25, 0, true)
	_enemy.apply_status(&"chain", &"slow", 0.5, 2)
	assert_float(_enemy.get_slow_ratio()).is_equal(0.5)
	await _advance(2)
	assert_float(_enemy.get_slow_ratio()).is_equal(0.25)


func test_petrification_keeps_boss_phase_and_started_volley_running() -> void:
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHIMERA_BOSS], [400])
	_player.set_physics_process(false)
	_player.position.y = 70
	var boss := _room.get_enemy()
	boss.set_physics_process(true)
	await _advance(21)
	assert_bool(boss.is_telegraphing()).is_true()
	var shots: Array[Vector2] = []
	boss.projectile_requested.connect(func(origin: Vector2, _v: Vector2, _d: int, _s: Vector2) -> void:
		shots.append(origin))
	boss.apply_status(&"ice", &"slow", 0.25, 0, true)
	boss.apply_status(&"staff", &"petrify", 1.0, 360)
	var at := boss.position
	boss.apply_damage(boss.get_health() - 1, _player.position, false)
	await _advance(25)
	assert_bool(boss.is_phase_two()).is_true()
	assert_array(shots).is_not_empty()
	assert_vector(boss.position).is_equal(at)
	await _advance(334)
	assert_bool(boss.is_petrified()).is_true()
	await _advance(1)
	assert_bool(boss.is_petrified()).is_false()
	assert_float(boss.get_slow_ratio()).is_equal(0.25)


func test_elite_status_duration_uses_configured_resistance(scale_value: float, duration: int,
		test_parameters := [[1.0, 10], [0.5, 5]]) -> void:
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_ELITE], [400])
	var elite := _room.get_enemy()
	elite.set_physics_process(true)
	assert_float(elite.status_duration_scale).is_equal(1.0)
	elite.status_duration_scale = scale_value
	elite.apply_status(&"staff", &"petrify", 1.0, 10)
	await _advance(duration - 1)
	assert_bool(elite.is_petrified()).is_true()
	await _advance(1)
	assert_bool(elite.is_petrified()).is_false()


func _contract_marks(id: String, enhanced := false) -> Array:
	for contract: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		if contract.id == id:
			var mark: Dictionary = contract.mark.duplicate()
			mark["enhanced"] = enhanced
			return [mark, contract.negative_mark]
	return []


func test_bloom_perfect_arrow_heals_only_the_last_hp() -> void:
	_equip("bow")
	_player.apply_run_marks(_contract_marks("bow_bloom_shot", true))
	_player.set_health(_player.get_max_health() - 5)
	_enemy.take_damage(_enemy.get_health() - 1, _player.position)
	var before := _player.get_health()
	var frames := _hold(44)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(50)
	assert_int(_player.get_health()).is_equal(before + 1)


func test_rapid_fourth_main_arrow_emits_one_bonus_without_cue(enhanced: bool, damage: int,
		test_parameters := [[false, 2], [true, 3]]) -> void:
	_equip("bow")
	_player.apply_run_marks(_contract_marks("bow_rapid_shot", enhanced))
	_room.set_node_mode(true)
	_room.configure_wave([])
	var counts: Array[int] = []
	var cues: Array[int] = []
	var bonus_damage: Array[int] = []
	_combat.player_volley_fired.connect(func(_id: int, _kind: String, count: int) -> void:
		counts.append(count)
		if count == 2:
			bonus_damage.append(_combat.get_player_projectiles().back().damage))
	_combat.bow_perfect_cue.connect(func() -> void: cues.append(1))
	var frames := _hold(60)
	frames.append(_release())
	for index in 6:
		frames.append_array(_hold(1))
		frames.append(_release())
	_source.set_frames(frames)
	await _advance(frames.size())
	assert_array(counts).is_equal([1, 1, 1, 2, 1, 1, 1])
	assert_array(bonus_damage).is_equal([damage])
	assert_array(cues).is_empty()
	assert_bool(_combat.get_bow_preview().can_charge).is_false()


func test_guard_grants_barrier_on_a_whiff_and_extends_recovery(enhanced: bool, barrier: int,
		test_parameters := [[false, 2], [true, 3]]) -> void:
	_enemy.position.x = 400
	_player.apply_run_marks(_contract_marks("longsword_guard_barrier", enhanced))
	_source.set_frames(_hold(18))
	await _advance(18)
	assert_int(_player.get_barrier()).is_equal(barrier)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	await _advance(2)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.IDLE)


func test_shadow_leech_second_whiff_costs_one_hp() -> void:
	_equip("dual_blades")
	_player.apply_run_marks(_contract_marks("dual_blades_shadow_leech", true))
	_enemy.position.x = 400
	var before := _player.get_health()
	_source.set_frames(_hold(35))
	await _advance(35)
	assert_int(_player.get_health()).is_equal(before - 1)


func _receipts() -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(receipt: Dictionary) -> void: hits.append(receipt))
	return hits


func _raw_damage(hits: Array[Dictionary]) -> Array:
	return hits.map(func(hit: Dictionary) -> int: return hit.raw_damage)


func _charged_frames(ticks: int) -> Array[ActionState]:
	var frames := _hold(ticks)
	frames.append(_release())
	return frames


func test_heavy_slash_increases_damage_and_windup(enhanced: bool, damage: int,
		test_parameters := [[false, 15], [true, 17]]) -> void:
	_player.apply_run_marks(_contract_marks("longsword_heavy_slash", enhanced))
	var hits := _receipts()
	_source.set_frames(_hold(10))
	await _advance(5)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_array(hits).is_empty()
	await _advance(1)
	assert_array(_raw_damage(hits)).is_equal([damage])


func test_blade_wave_enhancement_reaches_a_more_distant_target(enhanced: bool, damage: Array,
		test_parameters := [[false, []], [true, [10]]]) -> void:
	_enemy.position.x = 292
	_player.apply_run_marks(_contract_marks("longsword_blade_wave", enhanced))
	var hits := _receipts()
	_source.set_frames(_hold(18))
	await _advance(18)
	assert_array(_raw_damage(hits)).is_equal(damage)


func test_bleeding_slash_uses_original_id_for_periodic_damage(enhanced: bool, damage: int,
		test_parameters := [[false, 2], [true, 3]]) -> void:
	_player.apply_run_marks(_contract_marks("longsword_bleeding_slash", enhanced))
	var hits := _receipts()
	_source.set_frames(_hold(12))
	await _advance(49)
	assert_array(_raw_damage(hits)).is_equal([8, damage])
	if hits.size() == 2:
		assert_str(hits[1].source_kind).is_equal("dot")
		assert_int(hits[1].attack_id).is_equal(hits[0].attack_id)
		assert_bool(hits[1].is_crit).is_false()


func test_aerial_followup_changes_only_the_second_hit(enhanced: bool, airborne: bool, damage: int,
		test_parameters := [[false, true, 8], [true, true, 9], [true, false, 4]]) -> void:
	_equip("dual_blades")
	_player.apply_run_marks(_contract_marks("dual_blades_aerial_followup", enhanced))
	if airborne:
		_player.reset_for_room(Vector2(200, 70))
		_enemy.position.y = 70
		_probe.ticked.connect(func() -> void: _enemy.position.y = _player.position.y)
	else:
		await _advance(5)
	var hits := _receipts()
	_source.set_frames(_hold(24))
	await _advance(24)
	assert_array(_raw_damage(hits)).is_equal([5, damage])


func test_shadow_leech_heals_after_both_hits_using_total_actual_loss(enhanced: bool, enemy_hp: int,
		restored: int, test_parameters := [[false, 30, 3], [true, 30, 4], [true, 6, 2]]) -> void:
	_equip("dual_blades")
	_player.apply_run_marks(_contract_marks("dual_blades_shadow_leech", enhanced))
	_player.set_health(10)
	if enemy_hp < _enemy.get_health():
		_enemy.take_damage(_enemy.get_health() - enemy_hp, _player.position)
	_source.set_frames(_hold(24))
	await _advance(4)
	assert_int(_combat.get_hit_count()).is_equal(1)
	assert_int(_player.get_health()).is_equal(10)
	await _advance(20)
	assert_int(_combat.get_hit_count()).is_equal(2)
	assert_int(_player.get_health()).is_equal(10 + restored)


func test_shadow_leech_gives_no_heal_when_only_one_slash_hits(scenario: String, hp: int,
		test_parameters := [["jump", 10], ["first_miss", 10], ["second_miss", 9]]) -> void:
	_equip("dual_blades")
	_player.apply_run_marks(_contract_marks("dual_blades_shadow_leech", true))
	_player.set_health(10)
	await _advance(5)
	if scenario == "first_miss":
		_enemy.position.x = 400
	_source.set_frames(_hold(35, 6 if scenario == "jump" else -1))
	await _advance(5)
	if scenario != "jump":
		_enemy.position.x = 225 if scenario == "first_miss" else 400
	await _advance(30)
	assert_int(_combat.get_hit_count()).is_equal(1)
	assert_int(_player.get_health()).is_equal(hp)


func test_scatter_uses_available_slots_and_concentrates_the_rest(enhanced: bool, damage: int,
		test_parameters := [[false, 20], [true, 25]]) -> void:
	_equip("bow")
	_player.apply_run_marks(_contract_marks("bow_scatter_shot", enhanced))
	_enemy.position.x = 400
	var occupying: Array[Dictionary] = []
	for index in 7:
		occupying.append({"origin": Vector2(500, 80 + index), "velocity": Vector2.RIGHT, "damage": 1})
	_combat.request_player_volley(occupying)
	_source.set_frames(_charged_frames(44))
	await _advance(45)
	var projectiles := _combat.get_player_projectiles()
	assert_int(projectiles.size()).is_equal(8)
	if projectiles.size() == 8:
		assert_int(projectiles.back().damage).is_equal(damage)


func test_heavy_bow_crosses_a_narrow_cue_window_and_applies_enhanced_damage(enhanced: bool, damage: int,
		test_parameters := [[false, 18], [true, 20]]) -> void:
	_equip("bow")
	_player.apply_run_marks(_contract_marks("bow_heavy_shot", enhanced))
	_enemy.position.x = 400
	_combat.bow_perfect_end = 0.73
	var cues: Array[int] = []
	_combat.bow_perfect_cue.connect(func() -> void: cues.append(1))
	_source.set_frames(_hold(34))
	await _advance(33)
	assert_array(cues).is_empty()
	await _advance(1)
	assert_array(cues).is_equal([1])
	_combat.bow_perfect_end = 0.88
	_source.set_frames([_release()])
	await _advance(1)
	var projectiles := _combat.get_player_projectiles()
	assert_int(projectiles.size()).is_equal(1)
	if projectiles.size() == 1:
		assert_int(projectiles[0].damage).is_equal(damage)


func test_repeat_shot_retains_id_after_arrow_recycling(enhanced: bool, damage: int,
		test_parameters := [[false, 5], [true, 6]]) -> void:
	_equip("bow")
	_player.apply_run_marks(_contract_marks("bow_repeat_shot", enhanced))
	var hits := _receipts()
	_source.set_frames(_charged_frames(44))
	await _advance(78)
	assert_array(_raw_damage(hits)).is_equal([9, damage, damage])
	if hits.size() == 3:
		assert_int(hits[1].attack_id).is_equal(hits[0].attack_id)
		assert_int(hits[2].attack_id).is_equal(hits[0].attack_id)


func test_sky_shot_snapshots_grounding_at_release(enhanced: bool, airborne: bool, damage: int,
		test_parameters := [[false, true, 18], [true, true, 20], [true, false, 7]]) -> void:
	_equip("bow")
	_player.apply_run_marks(_contract_marks("bow_sky_shot", enhanced))
	_enemy.position.x = 400
	_source.set_frames(_hold(44))
	await _advance(44)
	if airborne:
		_player.position.y -= 8
	_source.set_frames([_release()])
	await _advance(1)
	assert_bool(_player.is_grounded()).is_equal(not airborne)
	var projectiles := _combat.get_player_projectiles()
	assert_int(projectiles.size()).is_equal(1)
	if projectiles.size() == 1:
		assert_int(projectiles[0].damage).is_equal(damage)


func test_bloom_heal_scales_by_tier_and_respects_maximum(enhanced: bool, restore: int,
		test_parameters := [[false, 9], [true, 11]]) -> void:
	_equip("bow")
	_player.apply_run_marks(_contract_marks("bow_bloom_shot", enhanced))
	_player.set_health(5)
	_source.set_frames(_charged_frames(44))
	await _advance(56)
	assert_int(_player.get_health()).is_equal(5 + restore)
	_player.set_health(_player.get_max_health() - 1)
	_source.set_frames(_charged_frames(44))
	await _advance(56)
	assert_int(_player.get_health()).is_equal(_player.get_max_health())


func test_combo_haste_shortens_the_next_combo_after_both_hits(enhanced: bool, recovery: int,
		test_parameters := [[false, 5], [true, 4]]) -> void:
	_equip("dual_blades")
	_player.apply_run_marks(_contract_marks("dual_blades_combo_haste", enhanced))
	_source.set_frames(_hold(34))
	await _advance(34)
	assert_int(_combat.get_hit_count()).is_equal(2)
	_enemy.position.x = 400
	_source.set_frames(_hold(24))
	var first_recovery := 0
	var second_recovery := 0
	for tick in 24:
		await _advance(1)
		if _player.get_slash_phase() == LongswordSlash.Phase.RECOVERY:
			if _player.weapon_actions.is_second_slash:
				second_recovery += 1
			else:
				first_recovery += 1
	assert_int(first_recovery).is_equal(recovery)
	assert_int(second_recovery).is_equal(8)


func test_backstab_crit_chance_is_rear_only_and_uses_enhanced_tier(enhanced: bool, rear: bool,
		expected_crit: bool, test_parameters := [[false, true, false], [true, true, true], [true, false, false]]) -> void:
	_equip("dual_blades")
	var marks := _contract_marks("dual_blades_backstab", enhanced)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0
	_player.apply_run_marks([{"id": "crit", "effect": "player.crit_chance", "amount": 0.5}])
	var roll := rng.randf()
	while roll < 0.35:
		_player.roll_crit()
		roll = rng.randf()
	marks.append({"id": "crit", "effect": "player.crit_chance", "amount": roll - 0.30})
	_player.apply_run_marks(marks)
	var frames := _hold(4)
	if rear:
		_enemy.position.x = 175
		frames[0].move_axis = -1.0
	var hits := _receipts()
	_source.set_frames(frames)
	await _advance(4)
	assert_int(hits.size()).is_equal(1)
	if hits.size() == 1:
		assert_bool(hits[0].is_crit).is_equal(expected_crit)
		assert_int(hits[0].raw_damage).is_equal(8 if expected_crit else (5 if rear else 4))


func test_repeat_shot_stops_when_a_followup_kills_the_target() -> void:
	_equip("bow")
	_player.apply_run_marks(_contract_marks("bow_repeat_shot"))
	_enemy.take_damage(_enemy.get_health() - 12, _player.position)
	var hits := _receipts()
	_source.set_frames(_charged_frames(44))
	await _advance(80)
	assert_array(_raw_damage(hits)).is_equal([9, 5])
	if hits.size() == 2:
		assert_int(hits[1].actual_hp_loss).is_equal(3)
		assert_bool(hits[1].is_lethal).is_true()


func test_repeat_damage_follows_the_full_stacked_perfect_arrow() -> void:
	_equip("bow")
	assert_bool(_room.parameters.edit("enemy.max_health", 100)).is_true()
	var marks := _contract_marks("bow_repeat_shot", true)
	marks.append_array(_contract_marks("bow_heavy_shot", true))
	marks.append_array(_contract_marks("bow_sky_shot", true))
	_player.apply_run_marks(marks)
	var hits := _receipts()
	_source.set_frames(_hold(34))
	await _advance(34)
	_player.position.y -= 8
	_source.set_frames([_release()])
	await _advance(44)
	assert_array(_raw_damage(hits)).is_equal([46, 30, 30])
	assert_int(_enemy.get_health()).is_zero()


func test_scatter_light_interval_and_repeat_light_damage_stack() -> void:
	_equip("bow")
	var marks := _contract_marks("bow_scatter_shot")
	marks.append_array(_contract_marks("bow_repeat_shot"))
	_player.apply_run_marks(marks)
	_enemy.position.x = 400
	var sizes: Array[int] = []
	_combat.player_volley_fired.connect(func(_id: int, _kind: String, _count: int) -> void:
		sizes.append(_combat.get_player_projectiles().back().damage))
	var frames: Array[ActionState] = []
	for index in 4:
		frames.append_array(_charged_frames(1))
	_source.set_frames(frames)
	await _advance(8)
	assert_array(sizes).is_equal([1, 1])


func _hold(ticks: int, jump_tick := -1) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for tick in ticks:
		var frame := ActionState.new()
		frame.attack_pressed = tick == 0
		frame.attack_held = true
		frame.jump_pressed = tick == jump_tick
		frame.jump_held = frame.jump_pressed
		frames.append(frame)
	return frames


func test_dual_blades_press_hits_twice_while_held() -> void:
	_equip("dual_blades")
	await _advance(5)
	var attack_ids: Array[int] = []
	_combat.damage_resolved.connect(func(id: int, _source_node: Player, _target: Enemy, _loss: int) -> void:
		attack_ids.append(id))
	_source.set_frames(_hold(35))
	await _advance(35)
	assert_int(_combat.get_hit_count()).is_equal(2)
	assert_int(attack_ids.size()).is_equal(2)
	if attack_ids.size() == 2:
		assert_bool(attack_ids[0] != attack_ids[1]).is_true()


func test_dual_blades_only_cancels_on_accepted_jump() -> void:
	_equip("dual_blades")
	await _advance(5)
	_source.set_frames(_hold(30, 6))
	await _advance(30)
	assert_int(_combat.get_hit_count()).is_equal(1)

func test_dual_blades_landing_buffered_jump_cancels_second_slash() -> void:
	_equip("dual_blades")
	_enemy.position.x = 400.0
	_player.reset_for_room(Vector2(200, 128))
	_source.set_frames(_hold(20, 9))

	await _advance(10)
	assert_bool(_player.is_grounded()).is_false()
	assert_float(_player.velocity.y).is_greater(0.0)
	await _advance(1)
	assert_float(_player.velocity.y).is_less(0.0)
	await _advance(1)
	assert_bool(_player.is_slashing()).is_false()


func test_dual_blades_second_slash_waits_until_hitstun_ends() -> void:
	_equip("dual_blades")
	_enemy.position.x = 400.0
	_source.set_frames(_hold(30))

	await _advance(10)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_bool(_player.take_damage(1, _enemy.position)).is_true()
	await _advance(2)
	assert_bool(_player.is_in_hitstun()).is_true()
	assert_bool(_player.is_slashing()).is_false()

	await _advance(_player.get_hitstun_ticks())
	assert_bool(_player.is_slashing()).is_false()
	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)


func _release() -> ActionState:
	var frame := ActionState.new()
	frame.attack_released = true
	return frame


func test_bow_freezes_target_and_cues_perfect_release_once() -> void:
	_equip("bow")
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [240, 300])
	_thin_wall(Vector2(265, 120))
	var first := _room.get_enemies()[0]
	var second := _room.get_enemies()[1]
	for enemy in [first, second]:
		enemy.set_physics_process(false)
		enemy.position.y = 150
	var cues: Array[int] = []
	_combat.bow_perfect_cue.connect(func() -> void: cues.append(1))
	var frames := _hold(44)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(2)
	second.position.x = 215
	first.position.x = 285
	await _advance(42)
	var aim: Dictionary = _combat.get_bow_preview()
	assert_object(aim.get("target")).is_same(first)
	assert_bool(aim.get("blocked")).is_true()
	assert_int(cues.size()).is_equal(1)
	await _advance(1)
	var shots: Array = _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_int(shots[0].penetration).is_equal(2)
	assert_object(_combat.get_bow_preview().target).is_same(second)


func test_staff_release_before_threshold_and_holding() -> void:
	_equip("staff")
	_room.set_node_mode(true)
	_room.configure_wave([])
	var kinds: Array[String] = []
	_combat.player_volley_fired.connect(func(_id: int, kind: String, _count: int) -> void: kinds.append(kind))
	var frames := _hold(3)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(4)
	assert_array(kinds).is_equal(["tap"])
	_source.set_frames(_hold(36))
	await _advance(36)
	assert_array(kinds).is_equal(["tap", "hold", "hold", "hold"])

func _staff_contracts(ids: Array[String], enhanced := false) -> void:
	var marks: Array = []
	for id in ids:
		marks.append_array(_contract_marks(id, enhanced))
	_player.apply_run_marks(marks)
	for level in ["light", "medium", "heavy"]:
		_room.parameters.edit("stop.%s_ticks" % level, 0)


func _staff_targets(kinds: Array, xs: Array) -> Array:
	_room.set_node_mode(true)
	_room.configure_wave(kinds, xs)
	var targets := _room.get_enemies()
	for enemy: Enemy in targets:
		enemy.set_physics_process(false)
		enemy.position.y = 150
	if not targets.is_empty():
		_enemy = targets.front()
	return targets


func _staff_damage(enemy: Enemy, damage: int, kind := "primary") -> void:
	_combat.request_player_volley([{"origin": enemy.get_visual_anchor(),
		"velocity": Vector2(60, 0), "damage": damage}], kind)
	await _advance(2)


func test_staff_ray_takes_priority_over_accelerando_and_basic_shots() -> void:
	_equip("staff")
	_staff_contracts(["staff_sweeping_ray", "staff_accelerando"], true)
	var damage: Array[int] = []
	_combat.damage_receipt.connect(func(receipt: Dictionary) -> void: damage.append(receipt.raw_damage))
	_source.set_frames(_hold(20))
	await _advance(12)
	assert_array(damage).is_equal([5])
	assert_array(_combat.get_player_projectiles()).is_empty()


func test_staff_accelerando_heat_cools_linearly_and_locks_out(enhanced: bool, limit: int,
		test_parameters := [[false, 180], [true, 210]]) -> void:
	_equip("staff")
	_staff_contracts(["staff_accelerando"], enhanced)
	_staff_targets([], [])
	_player.position = Vector2(595, 150)
	var ticks: Array[int] = []
	var counter := [0]
	_probe.ticked.connect(func() -> void: counter[0] += 1)
	_combat.player_volley_fired.connect(func(_id: int, kind: String, _count: int) -> void:
		if kind == "hold":
			ticks.append(counter[0]))
	_source.set_frames(_hold(31))
	await _advance(31)
	assert_array(ticks).is_equal([11, 22])
	assert_float(_player.weapon_actions.staff_mechanism_bars().overheat.ratio).is_equal_approx(20.0 / limit, 0.001)
	_source.set_frames([_release()])
	await _advance(5)
	assert_float(_player.weapon_actions.staff_mechanism_bars().overheat.ratio).is_equal_approx(15.0 / limit, 0.001)
	_source.set_frames(_hold(limit + 75))
	await _advance(11 + limit - 15)
	assert_bool(_player.weapon_actions.staff_mechanism_bars().overheat.highlight).is_true()
	var count := ticks.size()
	await _advance(60)
	assert_int(ticks.size()).is_equal(count)
	await _advance(1)
	assert_int(ticks.size()).is_equal(count + 1)


func test_staff_enhanced_beam_consumes_next_hold_before_ray_and_stops_at_wall() -> void:
	_equip("staff")
	_staff_contracts(["staff_accelerando", "staff_sweeping_ray", "staff_super_beam"], true)
	var targets := _staff_targets([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [225, 290])
	var behind: Enemy = targets[1]
	_thin_wall(Vector2(260, 140))
	await _advance(2)
	var receipts: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(hit: Dictionary) -> void: receipts.append(hit))
	var frames := _hold(60, 12)
	frames.append(_release())
	frames.append_array(_hold(24))
	_source.set_frames(frames)
	await _advance(60)
	assert_array(_raw_damage(receipts)).is_equal([5, 5, 5, 5, 5])
	assert_bool(_player.is_grounded()).is_true()
	assert_float(_player.weapon_actions.staff_mechanism_bars().charge.ratio).is_equal(1.0)
	await _advance(25)
	assert_array(_raw_damage(receipts)).is_equal([5, 5, 5, 5, 5, 26])
	assert_float(_player.weapon_actions.staff_mechanism_bars().charge.ratio).is_zero()
	assert_float(_player.weapon_actions.staff_mechanism_bars().overheat.ratio).is_zero()
	assert_int(behind.get_health()).is_equal(30)


func test_staff_electrodynamics_is_equal_damage_and_expands_enhanced_radius() -> void:
	_equip("staff")
	_staff_contracts(["staff_electrodynamics", "staff_cold_current"], true)
	var targets := _staff_targets([Enemy.KIND_CHASER, Enemy.KIND_CHASER, Enemy.KIND_CHASER,
		Enemy.KIND_CHASER], [225, 305, 348, 381])
	var damage: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(hit: Dictionary) -> void: damage.append(hit))
	_source.set_frames([_release(), ActionState.new()])
	await _advance(2)
	assert_array(damage).is_empty()
	var frames := _hold(1)
	frames.append(_release())
	frames.append_array(_hold(1))
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(4)
	assert_array(_raw_damage(damage)).is_equal([3, 3, 3])
	assert_float(targets[1].get_slow_ratio()).is_equal(0.5)
	assert_float(targets[3].get_slow_ratio()).is_zero()
	assert_int(_player.get_barrier()).is_equal(6)
	assert_array(_combat.get_player_projectiles()).is_empty()


func test_staff_enhanced_distortion_clears_after_motion_before_player_collision() -> void:
	_equip("staff")
	_staff_contracts(["staff_time_distortion", "staff_electrodynamics"], true)
	_staff_targets([], [])
	var frames := _hold(53)
	frames.append(_release())
	_source.set_frames(frames)
	var hp := _player.get_health()
	await _advance(12)
	var center := _player.get_visual_anchor()
	_room._on_enemy_projectile_requested(center + Vector2(112, 0), Vector2(120, 0), 4, Vector2(4, 4))
	await _advance(1)
	var far := _room.get_active_projectiles()[0] as EnemyProjectile
	assert_float(far.velocity.x).is_equal(60.0)
	await _advance(14)
	assert_float(far.velocity.x).is_equal(120.0)
	await _advance(26)
	assert_int(_combat.get_hit_count()).is_zero()
	_room._on_enemy_projectile_requested(center + Vector2(20, 0), Vector2(-1800, 0), 4, Vector2(4, 4))
	await _advance(1)
	assert_int(_player.get_health()).is_equal(hp)
	assert_int(_room.get_active_projectile_count()).is_equal(1)


func test_staff_petrification_uses_full_boss_duration_and_enemy_resistance() -> void:
	_equip("staff")
	_staff_contracts(["staff_petrification"], true)
	var targets := _staff_targets([Enemy.KIND_CHIMERA_BOSS, Enemy.KIND_ELITE, Enemy.KIND_CHASER],
		[280, 260, 310])
	var boss: Enemy = targets[0]
	var elite: Enemy = targets[1]
	elite.status_duration_scale = 0.5
	await _staff_damage(boss, 24, "hold")
	_source.set_frames(_hold(12))
	await _advance(12)
	assert_bool(boss.is_petrified()).is_true()
	assert_bool(elite.is_petrified()).is_true()
	assert_bool(targets[2].is_petrified()).is_false()
	boss.set_physics_process(true)
	elite.set_physics_process(true)
	_player.apply_slow(&"test", 0.5, 10)
	await _advance(14)
	assert_float(_player.get_slow_ratio()).is_equal(0.5)
	await _advance(1)
	assert_float(_player.get_slow_ratio()).is_zero()
	await _advance(164)
	assert_bool(elite.is_petrified()).is_true()
	await _advance(1)
	assert_bool(elite.is_petrified()).is_false()
	await _advance(179)
	assert_bool(boss.is_petrified()).is_true()
	await _advance(1)
	assert_bool(boss.is_petrified()).is_false()


func test_staff_enhanced_bloodfire_waits_one_tick_and_overlaps_at_highest_dot() -> void:
	_equip("staff")
	_staff_contracts(["staff_bloodfire"], false)
	var targets := _staff_targets([Enemy.KIND_CHASER, Enemy.KIND_CHASER, Enemy.KIND_CHASER],
		[310, 320, 346])
	var victim: Enemy = targets[2]
	await _staff_damage(targets[0], 30)
	assert_float(victim.get_slow_ratio()).is_zero()
	await _advance(1)
	assert_float(victim.get_slow_ratio()).is_equal(0.5)
	_staff_contracts(["staff_bloodfire"], true)
	await _staff_damage(targets[1], 30)
	_player.add_barrier(9)
	_player.take_damage(2, Vector2.ZERO)
	assert_int(_player.get_barrier()).is_equal(6)
	await _advance(27)
	assert_int(victim.get_health()).is_equal(27)
	await _advance(154)
	assert_float(victim.get_slow_ratio()).is_zero()


func test_staff_super_beam_scales_held_speed_and_jump_height() -> void:
	_equip("staff")
	_staff_contracts(["staff_super_beam"], false)
	_staff_targets([], [])
	var frames := _hold(24, 14)
	for frame in frames:
		frame.move_axis = 1.0
	_source.set_frames(frames)
	await _advance(14)
	assert_float(_player.velocity.x).is_less_equal(_player.max_speed * 0.75 + 0.01)
	await _advance(1)
	assert_float(_player.velocity.y).is_equal_approx(-_player.jump_speed * sqrt(0.75), 0.1)


func test_staff_cold_current_reduces_move_speed_and_ignores_hold_damage() -> void:
	_equip("staff")
	_staff_contracts(["staff_cold_current"], false)
	await _staff_damage(_enemy, 20, "hold")
	assert_int(_player.get_barrier()).is_zero()
	_staff_targets([], [])
	var frames: Array[ActionState] = []
	for index in 20:
		var frame := ActionState.new()
		frame.move_axis = 1.0
		frames.append(frame)
	_source.set_frames(frames)
	await _advance(20)
	assert_float(_player.velocity.x).is_equal_approx(_player.max_speed * 0.92, 0.1)


func test_staff_electrodynamics_filters_solid_walls_and_uses_base_radius() -> void:
	_equip("staff")
	_staff_contracts(["staff_electrodynamics"], false)
	var targets := _staff_targets([Enemy.KIND_CHASER, Enemy.KIND_CHASER, Enemy.KIND_CHASER],
		[225, 290, 370])
	var damage: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(hit: Dictionary) -> void: damage.append(hit))
	var frames := _hold(1)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(2)
	assert_array(_raw_damage(damage)).is_equal([3, 3])
	assert_int(targets[2].get_health()).is_equal(30)

	damage.clear()
	_thin_wall(Vector2(260, 140))
	await _advance(20)
	_source.set_frames(frames)
	await _advance(2)
	assert_array(_raw_damage(damage)).is_equal([3])
	assert_int(targets[1].get_health()).is_equal(27)


func test_staff_sweeping_ray_blocks_landing_buffered_jump_and_scales_pulse() -> void:
	_equip("staff")
	_staff_contracts(["staff_sweeping_ray"], false)
	var damage: Array[int] = []
	_combat.damage_receipt.connect(func(receipt: Dictionary) -> void: damage.append(receipt.raw_damage))
	_player.reset_for_room(Vector2(200, 128))
	_source.set_frames(_hold(20, 14))
	await _advance(15)
	assert_bool(_player.is_grounded()).is_true()
	assert_float(_player.velocity.y).is_zero()
	assert_array(damage).is_equal([4])


func test_staff_purified_accelerando_speeds_up_without_overheat() -> void:
	_equip("staff")
	var marks := _contract_marks("staff_accelerando", false)
	_player.apply_run_marks([marks[0]])
	_staff_targets([], [])
	var shots := [0]
	_combat.player_volley_fired.connect(func(_id: int, kind: String, _count: int) -> void:
		if kind == "hold":
			shots[0] += 1)
	_source.set_frames(_hold(200))
	await _advance(200)
	assert_bool(_player.weapon_actions.staff_mechanism_bars().has("overheat")).is_false()
	assert_int(shots[0]).is_greater(16)


func test_staff_ice_lance_preserves_hold_form_and_stacks_slow_by_max() -> void:
	_equip("staff")
	_staff_contracts(["staff_ice_lance", "staff_sweeping_ray"], false)
	_room.parameters.edit("enemy.max_health", 60)
	_staff_targets([Enemy.KIND_CHASER], [225])
	await _staff_damage(_enemy, 20, "tap")
	var kinds: Array[String] = []
	var damage: Array[int] = []
	_combat.damage_receipt.connect(func(receipt: Dictionary) -> void:
		kinds.append(receipt.source_kind)
		damage.append(receipt.raw_damage))
	var frames := _hold(1)
	frames.append(_release())
	frames.append_array(_hold(14))
	frames.append(_release())
	frames.append_array(_hold(1))
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(22)
	assert_array(kinds).is_equal(["tap", "beam", "tap"])
	assert_array(damage).is_equal([5, 4, 5])
	assert_float(_enemy.get_slow_ratio()).is_equal(0.25)
	_enemy.set_physics_process(true)
	_enemy.apply_status(&"electrodynamics", &"slow", 0.5, 5)
	assert_float(_enemy.get_slow_ratio()).is_equal(0.5)
	await _advance(5)
	assert_float(_enemy.get_slow_ratio()).is_equal(0.25)


func test_staff_ice_lance_tap_path_and_cold_current_use_actual_hp_loss() -> void:
	_equip("staff")
	_staff_contracts(["staff_ice_lance", "staff_cold_current"], true)
	var targets := _staff_targets([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [225, 260])
	var second: Enemy = targets[1]
	await _staff_damage(_enemy, 20, "tap")
	assert_int(_player.get_barrier()).is_equal(10)
	var frames := _hold(1)
	frames.append(_release())
	frames.append_array(_hold(12))
	frames.append(_release())
	_source.set_frames(frames)
	var receipts: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(hit: Dictionary) -> void: receipts.append(hit))
	await _advance(33)
	assert_array(_raw_damage(receipts)).is_equal([6, 6, 3])
	assert_float(second.get_slow_ratio()).is_equal(0.25)
	assert_int(_player.get_barrier()).is_equal(16)
	await _staff_damage(_enemy, 20, "tap")
	assert_int(_player.get_barrier()).is_equal(17)


func test_staff_ice_lance_window_reports_countdown_ratio_and_hud_fill() -> void:
	_equip("staff")
	_staff_contracts(["staff_ice_lance"], false)
	var hud := _room.get_node("HealthHud") as HealthHud
	var charge_row := hud.get_node("Lives/Mechanisms/charge") as Control
	var fill := charge_row.get_child(1).get_child(0) as ColorRect
	await _staff_damage(_enemy, 20, "tap")
	var frames := _hold(1)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(2)
	var bar: Dictionary = _player.weapon_actions.staff_mechanism_bars().charge
	assert_bool(bar.highlight).is_true()
	assert_float(bar.ratio).is_greater(0.95)
	assert_bool(charge_row.visible).is_true()
	assert_float(fill.size.x).is_greater(0.0)
	await _advance(30)
	var later: Dictionary = _player.weapon_actions.staff_mechanism_bars().charge
	assert_bool(later.highlight).is_true()
	assert_float(later.ratio).is_greater(0.0)
	assert_float(later.ratio).is_less(bar.ratio)


func test_staff_electrodynamics_rolls_crit_once_for_all_chain_targets() -> void:
	_equip("staff")
	var marks := _contract_marks("staff_electrodynamics", false)
	marks.append_array(_contract_marks("staff_crit_chance_epic", false))
	_player.apply_run_marks(marks)
	for level in ["light", "medium", "heavy"]:
		_room.parameters.edit("stop.%s_ticks" % level, 0)
	var targets := _staff_targets([Enemy.KIND_CHASER, Enemy.KIND_CHASER, Enemy.KIND_CHASER],
		[225, 270, 315])
	var hits: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(hit: Dictionary) -> void: hits.append(hit))
	var frames := _hold(1)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(2)
	assert_array(_raw_damage(hits)).is_equal([3, 3, 3])
	assert_bool(hits.all(func(hit: Dictionary) -> bool: return not hit.is_crit)).is_true()

	hits.clear()
	marks.append({"id": "crit_extra", "effect": "player.crit_chance", "amount": 0.5})
	_player.apply_run_marks(marks)
	await _advance(20)
	_source.set_frames(frames)
	await _advance(2)
	assert_array(_raw_damage(hits)).is_equal([5, 5, 5])
	assert_bool(hits.all(func(hit: Dictionary) -> bool: return hit.is_crit)).is_true()
	assert_int(targets[2].get_health()).is_equal(22)


func test_staff_hailstorm_respects_prelethal_shield_and_last_stand(charges: int, hp: int,
		test_parameters := [[0, 0], [1, 1]]) -> void:
	_equip("staff")
	_staff_contracts(["staff_hailstorm", "staff_cold_current"], true)
	_player.set_health(1)
	_player.set_last_stand_charges(charges)
	await _staff_damage(_enemy, 28)
	await _staff_damage(_enemy, 30, "tap")
	assert_int(_player.get_health()).is_equal(hp)
	assert_int(_player.get_last_stand_charges()).is_zero()


func test_staff_hud_displays_both_mechanism_rows_and_independent_barrier() -> void:
	_equip("staff")
	_staff_contracts(["staff_accelerando", "staff_super_beam", "staff_hailstorm"], true)
	_player.add_barrier(5)
	var hud := _room.get_node("HealthHud") as HealthHud
	var stack := hud.get_node("Lives/Mechanisms")
	var overheat := stack.get_node("overheat") as Control
	var charge := stack.get_node("charge") as Control
	var barrier := stack.get_node("Barrier") as Label
	await _staff_damage(_enemy, 10, "hold")
	assert_bool(overheat.visible).is_true()
	assert_bool(charge.visible).is_true()
	assert_bool(barrier.visible).is_true()
	assert_str(barrier.text).is_equal("屏障 5")
	assert_int(_enemy.get_health()).is_equal(16)
	_player.clear_barrier()
	assert_bool(barrier.visible).is_false()
	assert_bool(charge.visible).is_true()
	_player.apply_run_marks([])
	await _advance(1)
	assert_bool(overheat.visible).is_false()
	assert_bool(charge.visible).is_false()


func test_same_tick_overflow_and_full_pool_bonus() -> void:
	var missiles: Array = []
	for index in 9:
		missiles.append({"origin": Vector2(400, 100), "velocity": Vector2(15, 0),
			"damage": 80, "lifetime_ticks": 1 if index == 0 else 30, "primary": index == 0})
	_combat.request_player_volley(missiles.slice(0, 2))
	_combat.request_player_volley(missiles.slice(2))
	await _advance(1)
	var shots: Array = _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(8)
	if shots.size() != 8:
		return
	assert_int(shots[0].damage).is_equal(86)
	assert_int(shots.back().damage).is_equal(86)
	assert_int(_combat.get_player_projectile_stats().capacity).is_equal(8)
	_combat.request_player_volley([missiles[0]])
	await _advance(1)
	assert_int(_combat.get_player_projectiles().size()).is_equal(7)
	_combat.request_player_volley([missiles[0]])
	await _advance(1)
	shots = _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(8)
	if shots.size() == 8:
		assert_int(shots.back().damage).is_equal(108)


func _thin_wall(at: Vector2) -> void:
	var wall := StaticBody2D.new()
	wall.position = at
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(2, 100)
	collision.shape = rectangle
	wall.add_child(collision)
	_room.add_child(wall)


func test_rejected_jump_does_not_cancel_second_slash() -> void:
	_equip("dual_blades")
	await _advance(5)
	var first_jump := ActionState.new()
	first_jump.jump_pressed = true
	first_jump.jump_held = true
	_source.set_frames([first_jump])
	await _advance(2)
	assert_bool(_player.is_grounded()).is_false()
	_probe.ticked.connect(func() -> void: _enemy.position.y = _player.position.y)
	_source.set_frames(_hold(23, 6))
	await _advance(19)
	assert_int(_combat.get_hit_count()).is_equal(2)


func test_bow_overload_fires_once_and_rearms_after_release() -> void:
	_equip("bow")
	var kinds: Array[String] = []
	_combat.player_volley_fired.connect(func(_id: int, kind: String, _count: int) -> void: kinds.append(kind))
	var frames := _hold(96)
	frames.append(_release())
	frames.append_array(_hold(1))
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(87)
	assert_array(kinds).is_empty()
	await _advance(1)
	assert_array(kinds).is_equal(["overload"])
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_int(shots[0].penetration).is_zero()
	await _advance(9)
	assert_array(kinds).is_equal(["overload"])
	await _advance(2)
	assert_array(kinds).is_equal(["overload", "tap"])


func test_bow_cancel_in_perfect_window_does_not_fire() -> void:
	_equip("bow")
	var frames := _hold(43)
	var canceled := ActionState.new()
	canceled.attack_canceled = true
	canceled.attack_released = true
	frames.append(canceled)
	_source.set_frames(frames)
	await _advance(43)
	assert_float(_combat.get_bow_preview().charge).is_greater(0.72)
	await _advance(1)
	assert_array(_combat.get_player_projectiles()).is_empty()
	assert_float(_combat.get_bow_preview().charge).is_equal(0.0)


func test_cone_filters_behind_and_omni_uses_stable_spawn_order_on_ties() -> void:
	_equip("bow")
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [160, 240])
	var enemies := _room.get_enemies()
	for enemy in enemies:
		enemy.position.y = 150
		enemy.set_physics_process(false)
	_player.aim_mode = TouchSettings.CONE_60
	await _advance(1)
	assert_object(_combat.get_bow_preview().target).is_same(enemies[1])
	_player.aim_mode = TouchSettings.OMNI
	await _advance(1)
	assert_object(_combat.get_bow_preview().target).is_same(enemies[0])


func test_projectile_crosses_platform_then_stops_at_floor_without_enemies() -> void:
	_room.set_node_mode(true)
	_room.configure_wave([])
	_combat.request_player_volley([{"origin": Vector2(140, 102), "velocity": Vector2(0, 2400), "damage": 5}])
	await _advance(2)
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_float(shots[0].position.y).is_greater(128.0)
	await _advance(1)
	assert_array(_combat.get_player_projectiles()).is_empty()


func test_projectile_reflects_and_uses_remaining_motion_then_expires() -> void:
	_room.set_node_mode(true)
	_room.configure_wave([])
	_combat.request_player_volley([{"origin": Vector2(610, 100), "velocity": Vector2(2400, 0),
		"damage": 5, "bounces": 1, "lifetime_ticks": 2}])
	await _advance(2)
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_float(shots[0].velocity.x).is_equal(-2400.0)
		assert_float(shots[0].position.x).is_less(620.0)
	await _advance(1)
	assert_array(_combat.get_player_projectiles()).is_empty()


func test_sweep_hits_nearer_enemy_but_wall_stops_shot_before_far_enemy() -> void:
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [300, 260])
	var enemies := _room.get_enemies()
	for enemy in enemies:
		enemy.position.y = 130
		enemy.set_physics_process(false)
	_thin_wall(Vector2(280, 130))
	var origin := Vector2(340, 130)
	var shot := {"origin": origin, "velocity": Vector2(-6000, 0), "damage": 5, "penetration": 2}
	_combat.request_player_volley([shot])
	await _advance(2)
	assert_bool(enemies[0].get_health() < enemies[0].get_max_health()).is_true()
	assert_int(enemies[1].get_health()).is_equal(enemies[1].get_max_health())
	assert_array(_combat.get_player_projectiles()).is_empty()


func test_bow_charge_and_release_wait_for_room_hit_stop() -> void:
	_equip("bow")
	var frames := _hold(43)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(43)
	var charge: float = _combat.get_bow_preview().charge
	_room.request_hit_stop(HitStopTable.Level.HEAVY)
	var frozen := _room.get_hit_stop_remaining_ticks()
	await _advance(frozen)
	assert_float(_combat.get_bow_preview().charge).is_equal(charge)
	assert_array(_combat.get_player_projectiles()).is_empty()
	await _advance(1)
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_int(shots[0].penetration).is_equal(2)


func test_opening_settings_cancels_keyboard_charge_until_new_press() -> void:
	_equip("bow")
	_player.set_input_source(DeviceInputSource.new())
	var clicks: Array[String] = []
	_combat.player_volley_fired.connect(func(_id: int, kind: String, _count: int) -> void: clicks.append(kind))
	Input.action_press("attack")
	await _advance(43)
	var charge: float = _combat.get_bow_preview().charge
	# 仍按着攻击键时，打开和关上菜单都不会泄漏一个新的按下沿。
	var open_button := _room.get_node("TouchControls/Settings/Open") as Button
	var close_button := _room.get_node("TouchControls/Settings/Menu/Done") as Button
	open_button.pressed.emit()
	close_button.pressed.emit()
	await _advance(1)
	Input.action_release("attack")
	await _advance(2)
	assert_float(charge).is_greater(0.72)
	assert_array(clicks).is_empty()
	Input.action_press("attack")
	await _advance(1)
	Input.action_release("attack")
	await _advance(1)
	assert_array(clicks).is_equal(["tap"])
