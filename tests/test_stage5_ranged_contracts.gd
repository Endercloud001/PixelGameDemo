extends GdUnitTestSuite

## 阶段 5 T5c（#102）：弓 / 法杖构筑路线、生产结算与跨近远程对位收口回归。
##
## 四条路线（主印记 + 打法 + 代价取舍）：
## - 弓·箭雨清场（稀有 `blast_shot`）：蓄力/完美箭命中后在落点爆开，按 `splash_scale`
##   冲击半径内最多两名敌人；代价为蓄力箭直接伤害 ×`charge_damage_scale`。
## - 弓·猎印追命（史诗 `hunter_mark`）：完美箭标记命中目标，其后对同一目标的箭伤 ×1.3
##   （强化 ×1.45）；代价为对未标记目标的箭伤 ×0.8。
## - 法杖·霜环爆裂（稀有 `frost_nova`）：法球命中后以命中点为圆心爆开并施加减速；
##   代价为法球直接伤害 ×`direct_damage_scale`。
## - 法杖·噬血法球（史诗 `siphon_orb`）：法球命中后按目标「实际生命损失」回血并叠屏障；
##   代价同为法球直接伤害降低。
##
## 四把武器的稀有范围清场机制组成同档显式对位组；两把远程史诗保持全 `null` 走盈余折算。

const ROOM := "res://scenes/rooms/room_01.tscn"
const FROZEN_STAGE4_V2 := "res://tests/fixtures/stage4_v2/weapon_reselect.json"
const FROZEN_COUNTERPARTS := "res://tests/fixtures/contract_pool/stage4_counterparts.json"

## 本切片新增的四条机制与归属武器。
const NEW_MECHANICS := {
	"blast_shot": "bow",
	"hunter_mark": "bow",
	"frost_nova": "staff",
	"siphon_orb": "staff",
}
## 弓 / 法杖各自的两条新路线：稀有 = 命中点范围清场，史诗 = 单体专注。
const ROUTE_CONTRACTS := {
	"bow": ["bow_blast_shot", "bow_hunter_mark"],
	"staff": ["staff_frost_nova", "staff_siphon_orb"],
}
## 跨近远程同档对位组：稀有「范围清场」四武器成组（T5b 两把近战 + 本切片两把远程）。
const AREA_GROUP := [
	"longsword_cleave_arc", "dual_blades_whirl_blades", "bow_blast_shot", "staff_frost_nova",
]
## 高辨识度史诗保持全 `null`，换武器时走盈余折算。
const SIGNATURE_EPICS := [
	"longsword_execution", "dual_blades_overdrive", "bow_hunter_mark", "staff_siphon_orb",
]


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
var _catalog_cache: Array = []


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
	# 远程机制回归只关心机制数值，关闭顿帧以免冻结玩家推进。
	for level in ["light", "medium", "heavy"]:
		_room.parameters.edit("stop.%s_ticks" % level, 0)


func _advance(ticks: int) -> void:
	for _tick in ticks:
		await _probe.ticked


func _equip(id: String) -> void:
	assert_bool(_player.equip_weapon(id)).is_true()


func _catalog() -> Array:
	if _catalog_cache.is_empty():
		_catalog_cache = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	return _catalog_cache


func _contract(id: String) -> Dictionary:
	for contract: Dictionary in _catalog():
		if contract["id"] == id:
			return contract
	return {}


func _mechanic_contract(mechanic: String) -> Dictionary:
	for contract: Dictionary in _catalog():
		if contract.get("mechanic_id") == mechanic:
			return contract
	return {}


func _contract_marks(id: String, enhanced := false) -> Array:
	var contract := _contract(id)
	if contract.is_empty():
		return []
	var mark: Dictionary = contract["mark"].duplicate(true)
	mark["enhanced"] = enhanced
	return [mark, contract["negative_mark"]]


func _receipts() -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	_combat.damage_receipt.connect(func(receipt: Dictionary) -> void: hits.append(receipt))
	return hits


func _raw_damage(hits: Array[Dictionary]) -> Array:
	return hits.map(func(hit: Dictionary) -> int: return hit.raw_damage)


func _hold(ticks: int) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for tick in ticks:
		var frame := ActionState.new()
		frame.attack_pressed = tick == 0
		frame.attack_held = true
		frames.append(frame)
	return frames


func _release() -> ActionState:
	var frame := ActionState.new()
	frame.attack_released = true
	return frame


## 完美窗口一整套「按住 → 松手」。基础蓄力 58 tick、窗口 0.72–0.88，按住 44 tick 命中窗口。
func _perfect_frames() -> Array[ActionState]:
	var frames := _hold(44)
	frames.append(_release())
	return frames


## 在指定坐标摆一队静止敌人；第一只作为瞄/主目标。
func _targets(xs: Array, ys: Array) -> Array:
	var kinds: Array = []
	for _index in xs.size():
		kinds.append(Enemy.KIND_CHASER)
	_room.set_node_mode(true)
	_room.configure_wave(kinds, xs)
	var enemies := _room.get_enemies()
	for index in mini(enemies.size(), xs.size()):
		enemies[index].set_physics_process(false)
		enemies[index].position = Vector2(float(xs[index]), float(ys[index]))
	if not enemies.is_empty():
		_enemy = enemies.front()
	return enemies


## 在指定位置放一道 2×60 的实墙，供范围命中阻挡回归使用。
func _thin_wall(at: Vector2) -> void:
	var wall := StaticBody2D.new()
	wall.position = at
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(2, 60)
	collision.shape = rectangle
	wall.add_child(collision)
	_room.add_child(wall)


# --- 数据与路线 -------------------------------------------------------------


func test_registry_registers_four_ranged_mechanics_with_weapon_ownership() -> void:
	for mechanic: String in NEW_MECHANICS:
		assert_bool(ContractDraft.MECHANICS.has(mechanic)).override_failure_message(
			"机制未注册：%s" % mechanic
		).is_true()
		if not ContractDraft.MECHANICS.has(mechanic):
			continue
		assert_str(str(ContractDraft.MECHANICS[mechanic]["weapon"])).is_equal(NEW_MECHANICS[mechanic])


func test_each_ranged_weapon_gains_one_rare_and_one_epic_route_contract() -> void:
	for weapon: String in ROUTE_CONTRACTS:
		var rarities := []
		for contract_id: String in ROUTE_CONTRACTS[weapon]:
			var contract := _contract(contract_id)
			assert_dict(contract).override_failure_message("缺少契约：%s" % contract_id).is_not_empty()
			rarities.append(contract.get("rarity", ""))
			assert_str(str(contract.get("mark", {}).get("kind", ""))).is_equal(weapon)
		assert_array(rarities).is_equal(["rare", "epic"])


func test_new_mechanics_pass_data_contract_and_enhanced_strictly_upgrades() -> void:
	for mechanic: String in NEW_MECHANICS:
		var contract := _mechanic_contract(mechanic)
		assert_dict(contract).override_failure_message("缺少机制契约：%s" % mechanic).is_not_empty()
		if contract.is_empty():
			continue
		assert_array(ContractDraft.validate_contract(contract, "contract")).is_empty()
		assert_float(float(contract["mark"]["amount"])).is_equal(0.5)
		assert_float(float(contract["negative_mark"]["amount"])).is_equal(-0.5)
		assert_str(str(contract["mark"]["kind"])).is_equal(NEW_MECHANICS[mechanic])
		var upgrade: String = ContractDraft.MECHANICS[mechanic]["upgrade"]
		assert_bool(contract["params"].has(upgrade)).is_true()
		assert_float(float(contract["enhanced"][upgrade])).is_greater(float(contract["params"][upgrade]))


func test_two_routes_per_weapon_split_area_burst_from_single_target_focus() -> void:
	for weapon: String in ROUTE_CONTRACTS:
		var area := _contract(ROUTE_CONTRACTS[weapon][0])
		var focus := _contract(ROUTE_CONTRACTS[weapon][1])
		assert_bool(area["params"].has("splash_scale")).is_true()
		assert_bool(area["params"].has("splash_radius_pixels")).is_true()
		assert_bool(area["params"].has("direct_damage_scale") or area["params"].has("charge_damage_scale"))\
			.is_true()
		assert_bool(focus["params"].has("splash_scale")).is_false()
		assert_bool(focus["params"].has("splash_radius_pixels")).is_false()
		assert_str(area["id"]).is_not_equal(focus["id"])


func test_area_group_pairs_all_four_weapons_bidirectionally() -> void:
	var catalog := _catalog()
	var mappings := ContractDraft.load_counterparts(catalog)
	assert_array(ContractDraft.validate_counterparts(catalog, mappings)).is_empty()
	assert_array(mappings.keys().filter(func(id): return id in RunContent.LEGACY_CONTRACTS)).has_size(104)
	var weapon_by_id := _group_weapons()
	assert_int(weapon_by_id.values().size()).is_equal(4)
	for source: String in AREA_GROUP:
		var row: Dictionary = mappings[source]
		assert_int(row.size()).is_equal(3)
		for target_id: String in AREA_GROUP:
			if target_id == source:
				continue
			var target_weapon: String = weapon_by_id[target_id]
			assert_str(str(row[target_weapon])).override_failure_message(
				"%s -> %s 应显式对位" % [source, target_weapon]
			).is_equal(target_id)


## 第三方传递一致性：任取组内两把武器，第三个武器方向的落点必须完全一致。
func test_area_group_is_transitively_consistent_through_every_third_weapon() -> void:
	var mappings := ContractDraft.load_counterparts(_catalog())
	var weapon_by_id := _group_weapons()
	for source: String in AREA_GROUP:
		for target_id: String in AREA_GROUP:
			if target_id == source:
				continue
			var reverse: Dictionary = mappings[target_id]
			for third_id: String in AREA_GROUP:
				if third_id == source or third_id == target_id:
					continue
				var third_weapon: String = weapon_by_id[third_id]
				assert_str(str(reverse[third_weapon])).is_equal(str(mappings[source][third_weapon]))


## 同档对位组里「契约 ID → 归属武器」的映射；对位表的每行按武器名分栏。
func _group_weapons() -> Dictionary:
	var weapon_by_id := {}
	for contract_id: String in AREA_GROUP:
		weapon_by_id[contract_id] = str(_contract(contract_id)["mark"]["kind"])
	return weapon_by_id


func test_signature_epics_stay_null_and_frozen_stage4_rows_survive() -> void:
	var mappings := ContractDraft.load_counterparts(_catalog())
	for signature: String in SIGNATURE_EPICS:
		var kind: String = _contract(signature)["mark"]["kind"]
		for target: String in ContractDraft.WEAPONS:
			if target == kind:
				continue
			assert_bool(mappings[signature][target] == null).override_failure_message(
				"%s -> %s 应为 null 盈余" % [signature, target]
			).is_true()
	var frozen: Variant = JSON.parse_string(FileAccess.get_file_as_string(FROZEN_COUNTERPARTS))
	assert_bool(frozen is Dictionary).is_true()
	if not frozen is Dictionary:
		return
	var rows: Dictionary = (frozen as Dictionary)["mappings"]
	assert_int(rows.size()).is_equal(96)
	for id: String in rows:
		assert_str(JSON.stringify(mappings.get(id))).override_failure_message(
			"阶段 4 冻结对位行被改写：%s" % id
		).is_equal(JSON.stringify(rows[id]))


# --- 弓：爆裂箭 -------------------------------------------------------------


func test_blast_shot_splashes_neighbours_around_the_impact_point(enhanced: bool, splash: int,
		test_parameters := [[false, 4], [true, 6]]) -> void:
	_equip("bow")
	var enemies := _targets([230, 248], [150, 124])
	_player.apply_run_marks(_contract_marks("bow_blast_shot", enhanced))
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	assert_array(_raw_damage(hits)).is_equal([8, splash])
	assert_int(enemies[0].get_health()).is_equal(30 - 8)
	assert_int(enemies[1].get_health()).is_equal(30 - splash)


func test_blast_shot_caps_the_splash_target_count_at_two() -> void:
	_equip("bow")
	var enemies := _targets([230, 248, 250, 236], [150, 124, 128, 116])
	_player.apply_run_marks(_contract_marks("bow_blast_shot"))
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	# 一次命中最多冲击两名旁侧目标，第四只保持满血。
	assert_int(hits.size()).is_equal(3)
	assert_int(enemies[0].get_health()).is_equal(30 - 8)
	var splashed := 0
	for index in range(1, enemies.size()):
		if enemies[index].get_health() < enemies[index].get_max_health():
			splashed += 1
	assert_int(splashed).is_equal(2)


## 溅射也要过实墙：隔墙的旁侧目标不结算。
func test_blast_shot_burst_is_blocked_by_a_solid_wall() -> void:
	_equip("bow")
	var enemies := _targets([230, 248], [150, 124])
	_thin_wall(Vector2(238, 140))
	_player.apply_run_marks(_contract_marks("bow_blast_shot"))
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	assert_array(_raw_damage(hits)).is_equal([8])
	assert_int(enemies[1].get_health()).is_equal(30)


## 穿透命中同一攻击编号下的第二只目标时，不得被前一段爆裂二次结算。
func test_blast_shot_cannot_settle_the_same_attack_on_one_target_twice() -> void:
	_equip("bow")
	var enemies := _targets([230, 300, 265], [150, 150, 124])
	_player.apply_run_marks(_contract_marks("bow_blast_shot"))
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	# 主目标穿透两段各 8，旁侧目标只吃一次 4 点爆裂（第一段命中当帧就结算）。
	assert_array(_raw_damage(hits)).is_equal([8, 4, 8])
	assert_int(enemies[2].get_health()).is_equal(30 - 4)


func test_blast_shot_does_not_hit_a_splashed_target_again_with_penetration() -> void:
	_equip("bow")
	var enemies := _targets([230, 255, 300], [150, 150, 150])
	_player.apply_run_marks(_contract_marks("bow_blast_shot"))
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(61)
	assert_array(_raw_damage(hits)).is_equal([8, 4, 8])
	assert_int(enemies[1].get_health()).is_equal(26)


func test_blast_shot_penalizes_charged_arrows_and_purify_restores_them() -> void:
	_equip("bow")
	_targets([230], [150])
	_player.apply_run_marks(_contract_marks("bow_blast_shot"))
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	assert_array(_raw_damage(hits)).is_equal([8])
	var state := RunState.new(5, [], "bow", [5, 6, 18, 19])
	var shop := _advance_with_contracts(state, RouteGenerator.TYPE_SHOP, ["bow_blast_shot"])
	assert_bool(state.advance_to(0, shop)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_shop_purify()).is_true()
	assert_array(state.negative_marks).is_empty()
	_player.apply_run_marks(state.all_marks())
	_player.equip_weapon("bow")
	_targets([230], [150])
	hits = _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	# 净化后负印记失效，蓄力箭恢复 9 点全额。
	assert_array(_raw_damage(hits)).is_equal([9])


# --- 弓：猎印追命 -----------------------------------------------------------


func test_hunter_mark_marks_the_target_and_boosts_follow_up_arrows(enhanced: bool, marked: int,
		test_parameters := [[false, 12], [true, 13]]) -> void:
	_equip("bow")
	_targets([230], [150])
	_player.apply_run_marks(_contract_marks("bow_hunter_mark", enhanced))
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	_source.set_frames(_perfect_frames())
	await _advance(56)
	# 首发未标记按 -hunter_mark 的 0.8 降伤；次发已标记按正面倍率提伤。
	assert_array(_raw_damage(hits)).is_equal([7, marked])


func test_hunter_mark_does_not_boost_an_unmarked_target_behind_a_marked_one() -> void:
	_equip("bow")
	var enemies := _targets([230, 275], [150, 80])
	_player.apply_run_marks(_contract_marks("bow_hunter_mark"))
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	enemies[1].position.y = 150
	_source.set_frames(_perfect_frames())
	await _advance(61)
	assert_array(_raw_damage(hits)).is_equal([7, 12, 7])


func test_bow_charge_routes_require_confirmation_with_rapid_shot_until_purified() -> void:
	var rapid := _contract("bow_rapid_shot")
	for id: String in ROUTE_CONTRACTS["bow"]:
		var route := _contract(id)
		var name := str(route["mark"]["description"]).get_slice("：", 0)
		assert_array(ContractSelection.bow_conflicts(route, [], [rapid["negative_mark"]])).is_equal([name])
		assert_array(ContractSelection.bow_conflicts(rapid, [route["mark"]], [])).is_equal([name])
		assert_array(ContractSelection.bow_conflicts(route, [rapid["mark"]], [])).is_empty()


func test_hunter_mark_penalty_is_purified_while_the_mark_bonus_stays() -> void:
	_equip("bow")
	_targets([230], [150])
	var state := RunState.new(5, [], "bow", [5, 6, 18, 19])
	var shop := _advance_with_contracts(state, RouteGenerator.TYPE_SHOP, ["bow_hunter_mark"])
	assert_bool(state.advance_to(0, shop)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_shop_purify()).is_true()
	assert_array(state.negative_marks).is_empty()
	_player.apply_run_marks(state.all_marks())
	_player.equip_weapon("bow")
	_targets([230], [150])
	var hits := _receipts()
	_source.set_frames(_perfect_frames())
	await _advance(56)
	_source.set_frames(_perfect_frames())
	await _advance(56)
	# 净化后未标记目标恢复 9 点，标记后仍是 12 点增伤。
	assert_array(_raw_damage(hits)).is_equal([9, 12])


# --- 法杖：霜环爆裂 ---------------------------------------------------------


func _staff_tap_frames() -> Array[ActionState]:
	var frames := _hold(3)
	frames.append(_release())
	return frames


func test_frost_nova_bursts_and_slows_neighbours(enhanced: bool, splash: int,
		test_parameters := [[false, 5], [true, 7]]) -> void:
	_equip("staff")
	var enemies := _targets([230, 248], [150, 124])
	_player.apply_run_marks(_contract_marks("staff_frost_nova", enhanced))
	var hits := _receipts()
	_source.set_frames(_staff_tap_frames())
	await _advance(24)
	# 法球直接伤害 10×0.3×0.8 = 2.4 → 2；旁侧目标吃爆裂并按负向之外的正面参数减速。
	assert_array(_raw_damage(hits)).is_equal([2, splash])
	assert_int(enemies[0].get_health()).is_equal(30 - 2)
	assert_int(enemies[1].get_health()).is_equal(30 - splash)
	assert_float(enemies[1].get_slow_ratio()).is_equal_approx(0.35, 0.0001)


func test_frost_nova_burst_is_blocked_by_a_solid_wall() -> void:
	_equip("staff")
	var enemies := _targets([230, 248], [150, 124])
	_thin_wall(Vector2(238, 140))
	_player.apply_run_marks(_contract_marks("staff_frost_nova"))
	var hits := _receipts()
	_source.set_frames(_staff_tap_frames())
	await _advance(24)
	assert_array(_raw_damage(hits)).is_equal([2])
	assert_int(enemies[1].get_health()).is_equal(30)


func test_frost_nova_direct_penalty_disappears_after_purify() -> void:
	_equip("staff")
	_targets([230], [150])
	_player.apply_run_marks(_contract_marks("staff_frost_nova"))
	var hits := _receipts()
	_source.set_frames(_staff_tap_frames())
	await _advance(24)
	# 10×0.3×0.8 = 2.4 → 2。
	assert_array(_raw_damage(hits)).is_equal([2])
	var state := RunState.new(5, [], "staff", [5, 6, 18, 19])
	var shop := _advance_with_contracts(state, RouteGenerator.TYPE_SHOP, ["staff_frost_nova"])
	assert_bool(state.advance_to(0, shop)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_shop_purify()).is_true()
	_player.apply_run_marks(state.all_marks())
	_player.equip_weapon("staff")
	_targets([230], [150])
	hits = _receipts()
	_source.set_frames(_staff_tap_frames())
	await _advance(24)
	# 净化后法球恢复 3 点全额。
	assert_array(_raw_damage(hits)).is_equal([3])


# --- 法杖：噬血法球 ---------------------------------------------------------


## 基础攻击力翻倍到 20，把法球的回血/屏障放大到能分辨「实际失血」与「原始伤害」。
func _siphon_marks(enhanced: bool) -> Array:
	var marks := _contract_marks("staff_siphon_orb", enhanced)
	marks.append({"id": "test_attack_damage", "kind": "staff",
		"effect": "player.attack_damage", "amount": 1.0})
	return marks


func test_siphon_orb_heals_and_shields_by_actual_hp_loss(enhanced: bool, healed: int,
		test_parameters := [[false, 2], [true, 3]]) -> void:
	_equip("staff")
	var enemies := _targets([230], [150])
	enemies[0].take_damage(enemies[0].get_health() - 4, _player.position)
	_player.apply_run_marks(_siphon_marks(enhanced))
	_player.set_health(_player.get_max_health() - 5)
	assert_int(_player.get_barrier()).is_zero()
	_source.set_frames(_staff_tap_frames())
	await _advance(24)
	# 法球 20×0.3×0.75 = 4.5 → 5，但目标只剩 4 点生命：只按 4 点实际损失结算。
	assert_int(_player.get_health()).is_equal(_player.get_max_health() - 5 + healed)
	assert_int(_player.get_barrier()).is_equal(2)


func test_siphon_orb_ignores_overkill_when_healing_and_shielding() -> void:
	_equip("staff")
	var enemies := _targets([230], [150])
	enemies[0].take_damage(enemies[0].get_health() - 1, _player.position)
	_player.apply_run_marks(_siphon_marks(false))
	_player.set_health(_player.get_max_health() - 5)
	var hits := _receipts()
	_source.set_frames(_staff_tap_frames())
	await _advance(24)
	assert_array(_raw_damage(hits)).is_equal([5])
	assert_int(hits[0]["actual_hp_loss"]).is_equal(1)
	# 只按 1 点实际损失回血 1、叠 1 点屏障（若按原始 5 点会造成 3 / 3）。
	assert_int(_player.get_health()).is_equal(_player.get_max_health() - 5 + 1)
	assert_int(_player.get_barrier()).is_equal(1)


func test_siphon_orb_direct_penalty_disappears_after_purify() -> void:
	_equip("staff")
	_targets([230], [150])
	_player.apply_run_marks(_contract_marks("staff_siphon_orb").duplicate())
	var hits := _receipts()
	_source.set_frames(_staff_tap_frames())
	await _advance(24)
	# 基础 10：10×0.3×0.75 = 2.25 → 2。
	assert_array(_raw_damage(hits)).is_equal([2])
	var state := RunState.new(5, [], "staff", [5, 6, 18, 19])
	var shop := _advance_with_contracts(state, RouteGenerator.TYPE_SHOP, ["staff_siphon_orb"])
	assert_bool(state.advance_to(0, shop)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_shop_purify()).is_true()
	_player.apply_run_marks(state.all_marks())
	_player.equip_weapon("staff")
	_targets([230], [150])
	hits = _receipts()
	_source.set_frames(_staff_tap_frames())
	await _advance(24)
	assert_array(_raw_damage(hits)).is_equal([3])


# --- 叠加伤害与 8 槽弹道守护 ----------------------------------------------------


func test_stacked_ranged_mechanics_exceed_triple_damage() -> void:
	_equip("bow")
	assert_bool(_room.parameters.edit("enemy.max_health", 100)).is_true()
	var enemies := _targets([230], [150])
	var marks := _contract_marks("bow_hunter_mark", true)
	marks.append_array(_contract_marks("bow_heavy_shot", true))
	marks.append_array(_contract_marks("bow_sky_shot", true))
	_player.apply_run_marks(marks)
	var hits := _receipts()
	_source.set_frames(_hold(34))
	await _advance(34)
	# 离地快照让天空射击生效；只抬高 8 像素不足以脱离房间地板碰撞。
	_player.position.y -= 8
	_source.set_frames([_release()])
	await _advance(20)
	assert_array(_raw_damage(hits)).is_equal([36])
	assert_int(hits[0]["actual_hp_loss"]).is_equal(36)
	assert_int(enemies[0].get_health()).is_equal(64)


func test_eight_slot_projectile_pool_rejects_overflow_and_concentrates_damage() -> void:
	_room.set_node_mode(true)
	_room.configure_wave([])
	var specs: Array = []
	for _index in 12:
		specs.append({"origin": Vector2(120, 60), "velocity": Vector2(0, -30),
			"damage": 20, "base_damage": 20, "lifetime_ticks": 1})
	_combat.request_player_volley(specs)
	await _advance(1)
	var stats := _combat.get_player_projectile_stats()
	assert_int(int(stats["active"])).is_equal(RoomCombat.PLAYER_PROJECTILE_CAPACITY)
	assert_int(int(stats["limit"])).is_equal(RoomCombat.PLAYER_PROJECTILE_CAPACITY)
	assert_int(int(stats["peak"])).is_less_equal(RoomCombat.PLAYER_PROJECTILE_CAPACITY)
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(8)
	for shot in shots:
		# 12 发请求只有 8 槽：溢出 4 发按 (1 + 0.6 × 4/8) = 1.3 浓缩进本次发射。
		assert_int(shot.damage).is_equal(26)
	# 满槽时新一发被拒绝，转为下一次成功发射的蓄势强化。
	_combat.request_player_volley([{"origin": Vector2(120, 60), "velocity": Vector2(0, -30),
		"damage": 20, "base_damage": 20, "lifetime_ticks": 1}])
	await _advance(1)
	assert_array(_combat.get_player_projectiles()).is_empty()
	_combat.request_player_volley([{"origin": Vector2(120, 60), "velocity": Vector2(0, -30),
		"damage": 20, "base_damage": 20}])
	await _advance(1)
	var charged := _combat.get_player_projectiles()
	assert_int(charged.size()).is_equal(1)
	if charged.size() == 1:
		assert_int(charged[0].damage).is_equal(27)


# --- 休息处强化 / 商店净化 --------------------------------------------------


func test_rest_enhance_covers_every_new_mechanic(contract_id: String, weapon: String,
		upgrade: String, value: float, test_parameters := [
			["bow_blast_shot", "bow", "splash_scale", 0.6],
			["bow_hunter_mark", "bow", "marked_damage_scale", 1.45],
			["staff_frost_nova", "staff", "splash_scale", 0.7],
			["staff_siphon_orb", "staff", "heal_ratio", 0.8],
		]) -> void:
	var contract := _contract(contract_id)
	var state := RunState.new(11, [], weapon, [5, 6, 18, 19])
	assert_bool(state.advance_to(0, 0)).is_true()
	state.begin_battle()
	assert_bool(state.report_battle_result(true)).is_true()
	assert_bool(state.claim_contract_reward(state.pending_reward_id(), contract)).is_true()
	var claim: int = state.positive_marks[0]["claim_id"]
	var snapshot := state.snapshot()
	snapshot["node_index"] = 5
	snapshot["current_node_type"] = RouteGenerator.TYPE_REST
	snapshot["node_settled"] = false
	state = RunState.from_snapshot(snapshot)
	assert_bool(state.begin_node_option()).is_true()
	var target := -1
	for option: Dictionary in state.rest_enhance_options():
		if option["contract"]["id"] == contract_id:
			target = int(option["index"])
			assert_float(float(option["contract"]["params"][upgrade])).is_equal_approx(value, 0.0001)
	assert_bool(target >= 0).is_true()
	if target < 0:
		return
	assert_bool(state.commit_rest_enhance(target)).is_true()
	var held: Dictionary = RunState.from_snapshot(state.snapshot()).positive_marks[0]
	assert_bool(held["enhanced"]).is_true()
	assert_int(held["claim_id"]).is_equal(claim)
	assert_str(held["source_contract_id"]).is_equal(contract_id)
	assert_str(held["rarity"]).is_equal(contract["rarity"])
	var params: Dictionary = RunBuild.mechanic_parameters(state.all_marks(), weapon)
	assert_float(float(params[contract["mechanic_id"]][upgrade])).is_equal_approx(value, 0.0001)


func test_shop_purify_covers_every_new_mechanic(contract_id: String, weapon: String,
		test_parameters := [
			["bow_blast_shot", "bow"],
			["bow_hunter_mark", "bow"],
			["staff_frost_nova", "staff"],
			["staff_siphon_orb", "staff"],
		]) -> void:
	var contract := _contract(contract_id)
	var state := RunState.new(5, [], weapon, [5, 6, 18, 19])
	var shop := _advance_with_contracts(state, RouteGenerator.TYPE_SHOP, [contract_id])
	assert_bool(state.advance_to(0, shop)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	assert_array(state.negative_marks).has_size(1)
	assert_bool(state.commit_shop_purify()).is_true()
	assert_array(state.negative_marks).is_empty()
	assert_bool(state.positive_marks[0]["negative_purified"]).is_true()
	assert_str(state.positive_marks[0]["source_contract_id"]).is_equal(contract_id)
	var params: Dictionary = RunBuild.mechanic_parameters(state.all_marks(), weapon)
	assert_bool(params.has(contract["mechanic_id"])).is_true()
	assert_bool(params.has("-" + str(contract["mechanic_id"]))).is_false()


# --- 换武器：对位转换与 null 盈余单屏提交 ------------------------------------


func test_bow_area_contract_converts_to_its_staff_counterpart() -> void:
	var state := _ready_to_swap("bow", ["bow_blast_shot"])
	var preview := state.preview_weapon_reselect("staff")
	assert_array(preview["converted"].map(func(mark: Dictionary) -> String: return mark["id"]))\
		.is_equal(["staff_frost_nova_up"])
	assert_int(preview["points"]).is_zero()
	assert_bool(state.commit_weapon_reselect("staff")).is_true()
	assert_str(state.positive_marks[0]["id"]).is_equal("staff_frost_nova_up")
	assert_str(state.positive_marks[0]["source_contract_id"]).is_equal("staff_frost_nova")
	assert_str(state.negative_marks[0]["id"]).is_equal("staff_frost_nova_down")


func test_ranged_area_contract_round_trips_across_the_melee_group() -> void:
	var forward := _ready_to_swap("bow", ["bow_blast_shot"])
	var preview := forward.preview_weapon_reselect("dual_blades")
	assert_array(preview["converted"].map(func(mark: Dictionary) -> String: return mark["id"]))\
		.is_equal(["dual_blades_whirl_blades_up"])
	assert_bool(forward.commit_weapon_reselect("dual_blades")).is_true()
	assert_str(forward.positive_marks[0]["source_contract_id"]).is_equal("dual_blades_whirl_blades")
	# 同一局推进到第二层 Boss 重选检查点，使用前一次实际转换得到的领取实例。
	var snapshot := forward.snapshot()
	snapshot["floor_index"] = 1
	snapshot["floors_cleared"] = 2
	snapshot["weapon_reselect_pending"] = true
	var backward := RunState.from_snapshot(snapshot)
	var back := backward.preview_weapon_reselect("bow")
	assert_array(back["converted"].map(func(mark: Dictionary) -> String: return mark["id"]))\
		.is_equal(["bow_blast_shot_up"])
	assert_bool(backward.commit_weapon_reselect("bow")).is_true()
	assert_str(backward.positive_marks[0]["source_contract_id"]).is_equal("bow_blast_shot")
	assert_str(backward.negative_marks[0]["source_contract_id"]).is_equal("bow_blast_shot")
	assert_int(backward.positive_marks[0]["claim_id"]).is_equal(forward.positive_marks[0]["claim_id"])


func test_ranged_signature_epic_becomes_surplus_points_in_one_screen(weapon: String, contract: String,
		target: String, enhanced: bool, points: int, test_parameters := [
			["bow", "bow_hunter_mark", "staff", false, 9],
			["staff", "staff_siphon_orb", "longsword", true, 11],
		]) -> void:
	var state := _ready_to_swap(weapon, [contract])
	state.positive_marks[0]["enhanced"] = enhanced
	var preview := state.preview_weapon_reselect(target)
	assert_int(preview["points"]).is_equal(points)
	assert_array(preview["candidates"]).has_size(6)
	assert_array(preview["converted"]).is_empty()
	assert_array(preview["positive_marks"]).is_empty()
	var candidates: Array = preview["candidates"]
	var index := -1
	for candidate_index in candidates.size():
		if int(candidates[candidate_index]["price"]) <= points:
			index = candidate_index
			break
	assert_int(index).is_greater_equal(0)
	if index < 0:
		return
	var chosen: String = candidates[index]["contract"]["id"]
	var currency_before := state.currency
	var view := auto_free(preload("res://scenes/ui/weapon_reselect_view.tscn").instantiate()) as WeaponReselectView
	add_child(view)
	var commits: Array[bool] = []
	view.submitted.connect(func(weapon_id: String, ids: Array[String], confirmed: Array[String]) -> void:
		commits.append(state.commit_weapon_reselect(weapon_id, ids, confirmed)))
	view.show_reselect(state)
	view.begin_reshape()
	assert_bool(view.select_target(target)).is_true()
	assert_bool(view.select_candidate(index)).is_true()
	assert_bool(view.submit_confirm()).is_true()
	assert_bool(view.submit_confirm()).is_false()
	assert_array(commits).is_equal([true])
	assert_str(state.weapon_id).is_equal(target)
	assert_int(state.currency).is_equal(currency_before)
	assert_str(state.positive_marks[0]["source_contract_id"]).is_equal(chosen)


# --- 阶段 4 旧 v2 存档迁移 -------------------------------------------------


func test_stage4_v2_checkpoint_still_loads_and_carries_new_mechanic_marks() -> void:
	# 1) 阶段 4 冻结的 v2 存档迁移后保留既有领取。
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FROZEN_STAGE4_V2))
	assert_bool(parsed is Dictionary).is_true()
	if not parsed is Dictionary:
		return
	var record: Dictionary = parsed
	assert_str(RunSaveCodec.validation_error(record["payload"], 1, int(record["schema_version"]))).is_empty()
	var legacy := RunSaveCodec.decode(record, 1)
	assert_int(int(legacy["error"])).is_equal(OK)
	var legacy_state := legacy["state"] as RunState
	assert_bool(legacy_state != null).is_true()
	if legacy_state == null:
		return
	assert_str(legacy_state.weapon_id).is_equal("longsword")
	assert_int(legacy_state.positive_marks.size()).is_equal(3)
	# 2) 当前 run_state 结构可在弓局内直接携带本切片新机制，读回后即可结算。
	var state := _pending_reward("bow", ["bow_blast_shot", "bow_hunter_mark"])
	var restored := RunState.from_snapshot(state.snapshot())
	assert_str(restored.weapon_id).is_equal("bow")
	var params: Dictionary = RunBuild.mechanic_parameters(restored.all_marks(), "bow")
	assert_bool(params.has("blast_shot")).is_true()
	assert_bool(params.has("hunter_mark")).is_true()
	assert_bool(params.has("-hunter_mark")).is_true()
	assert_float(float(params["hunter_mark"]["marked_damage_scale"])).is_equal_approx(1.3, 0.0001)
	assert_array(restored.snapshot()["positive_marks"]).has_size(2)


# --- 测试内部工具 -----------------------------------------------------------


func _pending_reward(weapon_id: String, ids: Array) -> RunState:
	var state := RunState.new(1, [], weapon_id, [5, 6, 18, 19])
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
