extends GdUnitTestSuite

## 阶段 5 T5b（#101）：长剑 / 双刃构筑路线、生产结算与换武器对位回归。
##
## 四条路线（主印记 + 打法 + 代价取舍）：
## - 长剑·回旋控场（稀有 `cleave_arc`）：`blade_wave` + `guard_barrier` 组剑气消耗，
##   挥砍开帧横扫攻击框外的近身敌人；代价为主目标单体 ×0.8、缺少斩杀爆发。
## - 长剑·处决爆发（史诗 `execution`）：`heavy_slash` + `bleeding_slash` 压低血线后重斩；
##   对生命 ≤ 35% 的目标 ×2.2，代价为对健康目标 ×0.7 与重斩前摇加长。
## - 双刃·旋刃清场（稀有 `whirl_blades`）：`combo_haste` + `aerial_followup` 连续两段各自
##   横扫周围敌人；代价为主目标单体 ×0.8，收招空窗更容易被贴脸。
## - 双刃·超频连斩（史诗 `overdrive`）：`backstab` + `shadow_leech` 单体重斩；
##   双斩 ×1.2 并按实际生命损失吸血，代价为每次挥斩自损 1 生命。

const ROOM := "res://scenes/rooms/room_01.tscn"
const FROZEN_STAGE4_V2 := "res://tests/fixtures/stage4_v2/weapon_reselect.json"

## 本切片新增的四条机制与归属武器。
const NEW_MECHANICS := {
	"cleave_arc": "longsword",
	"execution": "longsword",
	"whirl_blades": "dual_blades",
	"overdrive": "dual_blades",
}
## 长剑 / 双刃各自的两条新路线：稀有 = 横扫清场，史诗 = 单体爆发。
const ROUTE_CONTRACTS := {
	"longsword": ["longsword_cleave_arc", "longsword_execution"],
	"dual_blades": ["dual_blades_whirl_blades", "dual_blades_overdrive"],
}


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


## 生成「前排进攻击框 + 后排近身」两只静止敌人，用于横扫类机制。
func _melee_pair(behind_x := 170) -> Array:
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [225, behind_x])
	var enemies := _room.get_enemies()
	for enemy: Enemy in enemies:
		enemy.set_physics_process(false)
		enemy.position.y = 150
	return enemies


## 在指定位置放一道 2×100 的实墙，供横扫射线阻挡回归使用。
func _thin_wall(at: Vector2) -> void:
	var wall := StaticBody2D.new()
	wall.position = at
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(2, 100)
	collision.shape = rectangle
	wall.add_child(collision)
	_room.add_child(wall)


# --- 数据与路线 -------------------------------------------------------------


func test_registry_registers_four_melee_mechanics_with_weapon_ownership() -> void:
	for mechanic: String in NEW_MECHANICS:
		assert_bool(ContractDraft.MECHANICS.has(mechanic)).override_failure_message(
			"机制未注册：%s" % mechanic
		).is_true()
		if not ContractDraft.MECHANICS.has(mechanic):
			continue
		assert_str(str(ContractDraft.MECHANICS[mechanic]["weapon"])).is_equal(NEW_MECHANICS[mechanic])


func test_each_melee_weapon_gains_one_rare_and_one_epic_route_contract() -> void:
	for weapon: String in ROUTE_CONTRACTS:
		var rarities := []
		for contract_id: String in ROUTE_CONTRACTS[weapon]:
			var contract := _contract(contract_id)
			assert_dict(contract).is_not_empty()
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
		var upgrade: String = ContractDraft.MECHANICS[mechanic]["upgrade"]
		assert_bool(contract["params"].has(upgrade)).is_true()
		assert_float(float(contract["enhanced"][upgrade])).is_greater(float(contract["params"][upgrade]))


func test_two_routes_per_weapon_split_sweep_from_single_target_burst() -> void:
	for weapon: String in ROUTE_CONTRACTS:
		var sweep := _contract(ROUTE_CONTRACTS[weapon][0])
		var burst := _contract(ROUTE_CONTRACTS[weapon][1])
		assert_bool(sweep["params"].has("sweep_scale")).is_true()
		assert_bool(sweep["params"].has("main_damage_scale")).is_true()
		assert_bool(burst["params"].has("sweep_scale")).is_false()
		assert_bool(burst["params"].has("main_damage_scale")).is_false()
		assert_str(sweep["id"]).is_not_equal(burst["id"])


func test_shared_sweep_goal_pairs_bidirectionally_while_signature_epics_stay_null() -> void:
	var catalog := _catalog()
	var mappings := ContractDraft.load_counterparts(catalog)
	assert_array(mappings.keys().filter(func(id): return id in RunContent.LEGACY_CONTRACTS)).has_size(104)
	assert_str(mappings["longsword_cleave_arc"]["dual_blades"]).is_equal("dual_blades_whirl_blades")
	assert_str(mappings["dual_blades_whirl_blades"]["longsword"]).is_equal("longsword_cleave_arc")
	# T5c 按 G1-C Q2 把同一「范围清场」目标补齐到远程：稀有横扫组扩成四武器同档。
	for third: String in ["bow", "staff"]:
		var expected := "bow_blast_shot" if third == "bow" else "staff_frost_nova"
		assert_str(str(mappings["longsword_cleave_arc"][third])).is_equal(expected)
		assert_str(str(mappings["dual_blades_whirl_blades"][third])).is_equal(expected)
	for signature: String in ["longsword_execution", "dual_blades_overdrive"]:
		var kind: String = _contract(signature)["mark"]["kind"]
		for target: String in ContractDraft.WEAPONS:
			if target == kind:
				continue
			assert_bool(mappings[signature][target] == null).override_failure_message(
				"%s -> %s 应为 null 盈余" % [signature, target]
			).is_true()


# --- 生产战斗结算 -----------------------------------------------------------


func test_cleave_arc_sweeps_enemies_outside_the_attack_box(enhanced: bool, sweep_damage: int,
		test_parameters := [[false, 6], [true, 7]]) -> void:
	var enemies := _melee_pair()
	_enemy = enemies[0]
	_player.apply_run_marks(_contract_marks("longsword_cleave_arc", enhanced))
	var hits := _receipts()
	_source.set_frames(_hold(12))
	await _advance(12)
	assert_array(_raw_damage(hits)).is_equal([sweep_damage, 8])
	assert_int(enemies[0].get_health()).is_equal(30 - 8)
	assert_int(enemies[1].get_health()).is_equal(30 - sweep_damage)


## 横扫命中后必须登记目标：同一挥砍中敌人跨帧移入攻击框也不能被主判定二次结算。
func test_sweep_registers_the_target_so_one_slash_cannot_hit_it_twice() -> void:
	var enemies := _melee_pair()
	_player.apply_run_marks(_contract_marks("longsword_cleave_arc"))
	var hits := _receipts()
	_source.set_frames(_hold(20))
	var elapsed := 0
	while hits.is_empty() and elapsed < 10:
		await _advance(1)
		elapsed += 1
	assert_array(_raw_damage(hits)).is_equal([6, 8])
	enemies[1].position.x = 225
	await _advance(10)
	assert_array(_raw_damage(hits)).is_equal([6, 8])
	assert_int(enemies[1].get_health()).is_equal(24)


## 横扫射线必须被实墙阻挡，不能隔墙命中。
func test_sweep_is_blocked_by_a_solid_wall() -> void:
	var enemies := _melee_pair()
	_thin_wall(Vector2(185, 150))
	_player.apply_run_marks(_contract_marks("longsword_cleave_arc"))
	var hits := _receipts()
	_source.set_frames(_hold(12))
	await _advance(12)
	assert_array(_raw_damage(hits)).is_equal([8])
	assert_int(enemies[1].get_health()).is_equal(30)


func test_execution_amplifies_low_health_targets(enhanced: bool, damage: int,
		test_parameters := [[false, 22], [true, 26]]) -> void:
	_enemy.position = Vector2(225, 150)
	_player.apply_run_marks(_contract_marks("longsword_execution", enhanced))
	_enemy.take_damage(_enemy.get_health() - 10, _player.position)
	var hits := _receipts()
	_source.set_frames(_hold(10))
	await _advance(10)
	assert_array(_raw_damage(hits)).is_equal([damage])
	assert_int(hits[0]["actual_hp_loss"]).is_equal(10)
	assert_bool(hits[0]["is_lethal"]).is_true()


func test_execution_penalizes_healthy_targets() -> void:
	_enemy.position = Vector2(225, 150)
	_player.apply_run_marks(_contract_marks("longsword_execution"))
	var hits := _receipts()
	_source.set_frames(_hold(10))
	await _advance(10)
	assert_array(_raw_damage(hits)).is_equal([7])
	assert_int(_enemy.get_health()).is_equal(23)


## 商店净化去掉 -execution 后，健康目标不再吃 0.7 降伤，主判定恢复全额。
func test_purified_execution_restores_full_damage_on_healthy_targets() -> void:
	var state := RunState.new(5, [], "longsword", [3])
	var shop := _advance_with_contracts(state, RouteGenerator.TYPE_SHOP, ["longsword_execution"])
	assert_bool(state.advance_to(0, shop)).is_true()
	assert_bool(state.begin_node_option()).is_true()
	assert_bool(state.commit_shop_purify()).is_true()
	assert_array(state.negative_marks).is_empty()
	_player.apply_run_marks(state.all_marks())
	_enemy.position = Vector2(225, 150)
	var hits := _receipts()
	_source.set_frames(_hold(10))
	await _advance(10)
	assert_array(_raw_damage(hits)).is_equal([10])
	assert_int(_enemy.get_health()).is_equal(20)


func test_whirl_blades_sweeps_on_both_slashes_while_shrinking_the_main_hit(
		enhanced: bool, sweep_damage: int, test_parameters := [[false, 3], [true, 4]]) -> void:
	_equip("dual_blades")
	var enemies := _melee_pair()
	_player.apply_run_marks(_contract_marks("dual_blades_whirl_blades", enhanced))
	var hits := _receipts()
	_source.set_frames(_hold(30))
	await _advance(30)
	assert_array(_raw_damage(hits)).is_equal([sweep_damage, 4, sweep_damage, 4])
	assert_int(enemies[0].get_health()).is_equal(30 - 8)
	assert_int(enemies[1].get_health()).is_equal(30 - sweep_damage * 2)


func test_overdrive_hits_harder_and_heals_by_actual_loss(enhanced: bool, raw: int, healed: int,
		test_parameters := [[false, 6, 12], [true, 7, 14]]) -> void:
	_equip("dual_blades")
	_enemy.position = Vector2(225, 150)
	_player.apply_run_marks(_contract_marks("dual_blades_overdrive", enhanced))
	_player.set_health(10)
	var hits := _receipts()
	_source.set_frames(_hold(30))
	await _advance(30)
	assert_array(_raw_damage(hits)).is_equal([raw, raw])
	# 每斩自损 1；命中后按实际生命损失 ×0.4 回血（6→2、7→3）。
	assert_int(_player.get_health()).is_equal(healed)


func test_overdrive_lifesteal_ignores_overkill_and_still_pays_self_damage() -> void:
	_equip("dual_blades")
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [225, 420])
	var enemies := _room.get_enemies()
	for enemy: Enemy in enemies:
		enemy.set_physics_process(false)
		enemy.position.y = 150
	_player.apply_run_marks(_contract_marks("dual_blades_overdrive"))
	_player.set_health(10)
	enemies[0].take_damage(enemies[0].get_health() - 2, _player.position)
	var hits := _receipts()
	_source.set_frames(_hold(30))
	await _advance(30)
	assert_int(hits.size()).is_equal(1)
	assert_int(hits[0]["actual_hp_loss"]).is_equal(2)
	# 第一斩自损 1 后按实际 2 点损失回血 1；第二斩无目标但仍自损 1。
	assert_int(_player.get_health()).is_equal(9)


## 超频自损先于同帧横扫/主判定：1 HP 时先吃锁血保护；无锁血次数则整次出手短路。
func test_overdrive_self_damage_respects_last_stand_and_skips_lethal_followups(
		charges: int, expected_health: int, expected_hits: int,
		test_parameters := [[1, 4, 2], [0, 0, 0]]) -> void:
	# 节点模式避免训练房自动复位把阵亡后的生命重置回满值。
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER], [225])
	_enemy = _room.get_enemy()
	_enemy.set_physics_process(false)
	_enemy.position.y = 150
	_equip("dual_blades")
	_player.apply_run_marks(_contract_marks("dual_blades_overdrive"))
	_player.set_health(1)
	_player.set_last_stand_charges(charges)
	var hits := _receipts()
	_source.set_frames(_hold(30))
	await _advance(30)
	assert_int(_player.get_health()).is_equal(expected_health)
	assert_int(_player.get_last_stand_charges()).is_zero()
	assert_int(hits.size()).is_equal(expected_hits)


func test_stacked_melee_mechanics_exceed_triple_damage_but_only_drain_remaining_hp() -> void:
	var marks := _contract_marks("longsword_heavy_slash", true)
	marks.append_array(_contract_marks("longsword_execution", true))
	_player.apply_run_marks(marks)
	_enemy.position = Vector2(225, 150)
	_enemy.take_damage(_enemy.get_health() - 10, _player.position)
	var hits := _receipts()
	_source.set_frames(_hold(12))
	await _advance(12)
	# 1.7 × 2.6 = 4.42 倍，目标只剩 10 点生命。
	assert_array(_raw_damage(hits)).is_equal([44])
	assert_int(hits[0]["actual_hp_loss"]).is_equal(10)


# --- 休息处强化 / 商店净化 --------------------------------------------------


func test_rest_enhance_covers_every_new_mechanic(contract_id: String, weapon: String,
		upgrade: String, value: float, test_parameters := [
			["longsword_cleave_arc", "longsword", "sweep_scale", 0.7],
			["longsword_execution", "longsword", "execute_damage_scale", 2.6],
			["dual_blades_whirl_blades", "dual_blades", "sweep_scale", 0.8],
			["dual_blades_overdrive", "dual_blades", "damage_bonus_scale", 1.4],
		]) -> void:
	var contract := _contract(contract_id)
	var state := RunState.new(11, [], weapon, [3, 4])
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
			["longsword_cleave_arc", "longsword"],
			["longsword_execution", "longsword"],
			["dual_blades_whirl_blades", "dual_blades"],
			["dual_blades_overdrive", "dual_blades"],
		]) -> void:
	var contract := _contract(contract_id)
	var state := RunState.new(5, [], weapon, [3, 4])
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


func test_weapon_swap_converts_the_shared_sweep_mechanic_to_its_melee_counterpart() -> void:
	var state := _ready_to_swap("longsword", ["longsword_cleave_arc"])
	var preview := state.preview_weapon_reselect("dual_blades")
	assert_array(preview["converted"].map(func(mark: Dictionary) -> String: return mark["id"]))\
		.is_equal(["dual_blades_whirl_blades_up"])
	assert_int(preview["points"]).is_zero()
	assert_bool(state.commit_weapon_reselect("dual_blades")).is_true()
	assert_str(state.positive_marks[0]["id"]).is_equal("dual_blades_whirl_blades_up")
	assert_str(state.positive_marks[0]["source_contract_id"]).is_equal("dual_blades_whirl_blades")
	assert_str(state.negative_marks[0]["id"]).is_equal("dual_blades_whirl_blades_down")
	assert_str(state.negative_marks[0]["source_contract_id"]).is_equal("dual_blades_whirl_blades")


func test_weapon_swap_turns_a_signature_epic_into_surplus_points_in_one_screen() -> void:
	var state := _ready_to_swap("longsword", ["longsword_execution"])
	var preview := state.preview_weapon_reselect("dual_blades")
	assert_int(preview["points"]).is_equal(9)
	assert_array(preview["candidates"]).has_size(6)
	assert_array(preview["converted"]).is_empty()
	assert_array(preview["positive_marks"]).is_empty()
	var chosen := ""
	var price := 0
	for candidate: Dictionary in preview["candidates"]:
		if int(candidate["price"]) <= int(preview["points_left"]):
			chosen = str(candidate["contract"]["id"])
			price = int(candidate["price"])
			break
	assert_bool(chosen.is_empty()).is_false()
	if chosen.is_empty():
		return
	var currency_before := state.currency
	assert_bool(state.commit_weapon_reselect("dual_blades", [chosen])).is_true()
	assert_str(state.weapon_id).is_equal("dual_blades")
	# 折算点数在同一屏内消费，不流入局内货币；未花零头作废而不是退款。
	assert_int(state.currency).is_equal(currency_before)
	assert_int(price).is_less_equal(int(preview["points"]))
	assert_array(state.positive_marks).has_size(1)
	assert_str(state.positive_marks[0]["source_contract_id"]).is_equal(chosen)
	assert_int(int(state.positive_marks[0]["claim_id"])).is_greater(0)


func test_enhanced_signature_surplus_uses_the_stage4_rate_and_cap() -> void:
	var state := _ready_to_swap("longsword", ["longsword_execution"])
	var snapshot := state.snapshot()
	snapshot["positive_marks"][0]["enhanced"] = true
	snapshot["positive_marks"][0]["amount"] = 1.0
	state = RunState.from_snapshot(snapshot)
	var preview := state.preview_weapon_reselect("dual_blades")
	# 史诗 12 + 强化 2，按冻结的 0.8 折算率向下取整。
	assert_int(preview["points"]).is_equal(11)
	assert_int(preview["candidates"].size()).is_equal(6)


# --- 阶段 4 旧 v2 存档迁移 -------------------------------------------------


func test_new_mechanic_marks_load_from_a_frozen_stage4_v2_checkpoint() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FROZEN_STAGE4_V2))
	assert_bool(parsed is Dictionary).is_true()
	if not parsed is Dictionary:
		return
	var record: Dictionary = parsed
	var state: Dictionary = record["payload"]["run_state"]
	var contract := _contract("longsword_execution")
	state["positive_marks"].append(_tracked_mark(contract, "mark", 4))
	state["negative_marks"].append(_tracked_mark(contract, "negative_mark", 4))
	state["selected_marks"].append(contract["mark"].duplicate(true))
	state["selected_marks"].append(contract["negative_mark"].duplicate(true))
	state["next_claim_id"] = 5
	assert_str(RunSaveCodec.validation_error(record["payload"], 1, int(record["schema_version"]))).is_empty()
	var decoded := RunSaveCodec.decode(record, 1)
	assert_int(int(decoded["error"])).is_equal(OK)
	var restored := decoded["state"] as RunState
	assert_bool(restored != null).is_true()
	if restored == null:
		return
	var ids := restored.positive_marks.map(func(mark: Dictionary) -> String: return mark["id"])
	assert_array(ids).contains(["longsword_execution_up"])
	assert_str(restored.positive_marks.back()["source_contract_id"]).is_equal("longsword_execution")
	assert_int(restored.negative_marks.back()["claim_id"]).is_equal(4)


# --- 测试内部工具 -----------------------------------------------------------


func _tracked_mark(contract: Dictionary, key: String, claim_id: int) -> Dictionary:
	var mark: Dictionary = contract[key].duplicate(true)
	mark["rarity"] = contract["rarity"]
	mark["source_contract_id"] = contract["id"]
	mark["claim_id"] = claim_id
	if key == "mark":
		mark["negative_purified"] = false
	return mark


func _pending_reward(weapon_id: String, ids: Array) -> RunState:
	var state := RunState.new(1, [], weapon_id, [3, 4])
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
