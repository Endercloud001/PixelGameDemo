extends GdUnitTestSuite

## ContractDraft 纯逻辑单测：目录校验、万分比权重、注入 rng 的抽取与怜悯偏移。

const TEMP_CATALOG_PATH := "user://test_contract_draft_catalog.json"
## 阶段 4 交付的 120 条池是阶段 5 扩池的下限，不再是固定总量。
const BASELINE_CONTRACT_COUNT := 120
const BASELINE_GENERAL_PER_RARITY := 8
## 4 把武器 × 6 个基础效果 × 3 档 = 72 条基础专属槽。
const BASE_EXCLUSIVE_SLOTS := 4 * 6 * 3
const GROUPS := [
	"move_speed",
	"jump_velocity",
	"sword_gait",
	"float_fall",
	"jump_burst",
	"coyote_grace",
	"attack_damage",
	"attack_anticipation",
	"attack_recovery",
	"attack_range",
	"crit_chance",
	"invulnerability",
	"max_health",
	"gale_stride",
	"steady_aim",
]


func after_test() -> void:
	if FileAccess.file_exists(TEMP_CATALOG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CATALOG_PATH))


func _mark(id: String, kind: String = "general", amount: float = 0.1) -> Dictionary:
	return {"id": id, "kind": kind, "effect": "player.max_speed", "amount": amount}


func _contract(id: String, rarity: String) -> Dictionary:
	return {"id": id, "rarity": rarity, "mark": _mark(id + "_up"), "negative_mark": _mark(id + "_down", "general", -0.05)}


## 每档恰好 3 条的最小合法目录。
func _minimal_catalog() -> Array:
	var catalog := []
	for rarity in ContractDraft.RARITIES:
		for index in 3:
			catalog.append(_contract("%s_%d" % [rarity, index], rarity))
	return catalog


func _real_catalog() -> Array:
	return ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)


func _has_error(errors: Array[String], fragment: String) -> bool:
	for message in errors:
		if message.contains(fragment):
			return true
	return false


func _ids(contracts: Array) -> Array:
	return contracts.map(func(contract: Dictionary) -> String: return contract["id"])


func _seeded(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _write_temp(text: String) -> void:
	var file := FileAccess.open(TEMP_CATALOG_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _kind_rarity_counts(catalog: Array) -> Dictionary:
	var counts := {}
	for kind: String in ContractDraft.KINDS:
		counts[kind] = {}
		for rarity: String in ContractDraft.RARITIES:
			counts[kind][rarity] = 0
	for contract: Dictionary in catalog:
		counts[contract["mark"]["kind"]][contract["rarity"]] += 1
	return counts


func test_real_catalog_keeps_the_stage4_general_pool_as_a_floor() -> void:
	var catalog := _real_catalog()
	assert_int(catalog.size()).is_greater_equal(BASELINE_CONTRACT_COUNT)
	assert_array(ContractDraft.validate(catalog)).is_empty()

	var ids := _ids(catalog)
	for group in GROUPS:
		for rarity in ContractDraft.RARITIES:
			assert_array(ids).contains(["%s_%s" % [group, rarity]])
	var counts := _kind_rarity_counts(catalog)
	for rarity in ContractDraft.RARITIES:
		assert_int(counts["general"][rarity]).is_greater_equal(BASELINE_GENERAL_PER_RARITY)


func test_real_catalog_keeps_three_options_per_weapon_and_rarity() -> void:
	var counts := _kind_rarity_counts(_real_catalog())
	for weapon: String in ContractDraft.WEAPONS:
		for rarity in ContractDraft.RARITIES:
			var count: int = counts["general"][rarity] + counts[weapon][rarity]
			assert_int(count).is_greater_equal(ContractDraft.MIN_PER_RARITY)


func test_real_catalog_basic_exclusive_slots_stay_complete_and_unique() -> void:
	var slots := {}
	var basic_total := 0
	for contract: Dictionary in _real_catalog():
		var kind: String = contract["mark"]["kind"]
		if kind == "general" or contract.has("mechanic_id"):
			continue
		basic_total += 1
		slots[[kind, contract["mark"]["effect"], contract["rarity"]]] = contract["id"]
	assert_int(basic_total).is_equal(BASE_EXCLUSIVE_SLOTS)
	assert_int(slots.size()).is_equal(BASE_EXCLUSIVE_SLOTS)
	for weapon: String in ContractDraft.WEAPONS:
		for effect: String in ContractDraft.BASIC_EFFECTS:
			for rarity in ContractDraft.RARITIES:
				assert_bool(slots.has([weapon, effect, rarity])).is_true()


func test_real_catalog_marks_stay_inside_the_single_mark_cap() -> void:
	for contract: Dictionary in _real_catalog():
		for key in ["mark", "negative_mark"]:
			var mark: Variant = contract.get(key)
			if mark == null:
				continue
			var multiplier := 1.0 + float(mark["amount"])
			assert_float(multiplier).is_greater_equal(0.0)
			assert_float(multiplier).is_less_equal(2.0)
			assert_str(mark["kind"]).is_equal(contract["mark"]["kind"])


func test_real_catalog_combat_groups_have_a_common_to_epic_gradient() -> void:
	var by_group := {}
	for contract in _real_catalog():
		var group: String = str(contract["id"]).trim_suffix("_" + str(contract["rarity"]))
		if not by_group.has(group):
			by_group[group] = []
		by_group[group].append(contract)

	for group in ["attack_damage", "attack_anticipation", "attack_recovery",
			"attack_range", "crit_chance", "invulnerability", "max_health",
			"gale_stride", "steady_aim"]:
		var tiers: Array = by_group[group]
		assert_int(tiers.size()).is_equal(3)
		var magnitudes := tiers.map(func(c: Dictionary) -> float:
			return absf(float(c["mark"]["amount"]))
		)
		magnitudes.sort()
		assert_float(float(magnitudes[0])).is_less(float(magnitudes[1]))
		assert_float(float(magnitudes[1])).is_less(float(magnitudes[2]))
		var effects := tiers.map(func(c: Dictionary) -> String: return str(c["mark"]["effect"]))
		assert_bool(effects.all(func(effect: String) -> bool: return effect == effects[0])).is_true()
		assert_bool(tiers.all(func(c: Dictionary) -> bool:
			return c["mark"]["kind"] == c["negative_mark"]["kind"]
		)).is_true()


func test_real_catalog_values_match_the_plan() -> void:
	var by_id := {}
	for contract in _real_catalog():
		by_id[contract["id"]] = contract

	assert_float(by_id["move_speed_common"]["mark"]["amount"]).is_equal_approx(0.08, 0.0001)
	assert_float(by_id["move_speed_epic"]["negative_mark"]["amount"]).is_equal_approx(-0.06, 0.0001)
	assert_float(by_id["float_fall_rare"]["mark"]["amount"]).is_equal_approx(-0.12, 0.0001)
	assert_float(by_id["jump_burst_epic"]["negative_mark"]["amount"]).is_equal_approx(0.10, 0.0001)
	assert_float(by_id["coyote_grace_epic"]["mark"]["amount"]).is_equal_approx(0.5, 0.0001)
	for rarity in ContractDraft.RARITIES:
		var sword: Dictionary = by_id["sword_gait_" + rarity]
		assert_str(sword["mark"]["kind"]).is_equal("longsword")
		assert_object(sword["negative_mark"]).is_null()
		assert_str(by_id["move_speed_" + rarity]["mark"]["kind"]).is_equal("general")


func test_minimal_valid_catalog_has_no_errors() -> void:
	assert_array(ContractDraft.validate(_minimal_catalog())).is_empty()


func test_null_negative_mark_is_valid() -> void:
	var catalog := _minimal_catalog()
	catalog[0]["negative_mark"] = null
	assert_array(ContractDraft.validate(catalog)).is_empty()


func test_duplicate_id_is_rejected() -> void:
	var catalog := _minimal_catalog()
	catalog[1]["id"] = catalog[0]["id"]
	assert_bool(_has_error(ContractDraft.validate(catalog), "id 重复")).is_true()


func test_invalid_rarity_is_rejected() -> void:
	var catalog := _minimal_catalog()
	catalog[0]["rarity"] = "legendary"
	assert_bool(_has_error(ContractDraft.validate(catalog), "稀有度非法")).is_true()


func test_missing_fields_are_rejected() -> void:
	for field in ["id", "rarity", "mark", "negative_mark"]:
		var catalog := _minimal_catalog()
		catalog[0].erase(field)
		assert_bool(_has_error(ContractDraft.validate(catalog), "缺少字段 " + field)).is_true()
	for field in ["id", "kind", "effect", "amount"]:
		var catalog := _minimal_catalog()
		catalog[0]["mark"].erase(field)
		assert_bool(_has_error(ContractDraft.validate(catalog), "mark 缺少字段 " + field)).is_true()


func test_malformed_mark_values_are_rejected() -> void:
	var catalog := _minimal_catalog()
	catalog[0]["mark"]["kind"] = "unknown_weapon"
	catalog[1]["mark"]["effect"] = ""
	catalog[2]["mark"]["amount"] = "8%"
	catalog[3]["negative_mark"]["amount"] = 0
	var errors := ContractDraft.validate(catalog)
	assert_bool(_has_error(errors, "contracts[0](common_0).mark.kind 非法")).is_true()
	assert_bool(_has_error(errors, "contracts[1](common_1).mark.effect")).is_true()
	assert_bool(_has_error(errors, "contracts[2](common_2).mark.amount")).is_true()
	assert_bool(_has_error(errors, "contracts[3](rare_0).negative_mark.amount")).is_true()


func test_unregistered_effect_and_unsafe_amount_are_rejected() -> void:
	var catalog := _minimal_catalog()
	catalog[0]["mark"]["effect"] = "player.unknown_stat"
	catalog[1]["mark"]["amount"] = 1.5
	catalog[2]["negative_mark"]["amount"] = -1.5
	var errors := ContractDraft.validate(catalog)
	assert_bool(_has_error(errors, "contracts[0](common_0).mark.effect 未注册")).is_true()
	assert_bool(_has_error(
		errors, "contracts[1](common_1).mark.amount 必须使单条倍率落在"
	)).is_true()
	assert_bool(_has_error(
		errors, "contracts[2](common_2).negative_mark.amount 必须使单条倍率落在"
	)).is_true()


func test_real_catalog_effects_are_all_registered() -> void:
	var unregistered := []
	for contract: Dictionary in _real_catalog():
		for key in ["mark", "negative_mark"]:
			var mark: Variant = contract.get(key)
			if mark is Dictionary and not ContractDraft.EFFECTS.has(str(mark.get("effect", ""))) \
				and mark["effect"] != "mechanic." + str(contract.get("mechanic_id", "")):
				unregistered.append("%s.%s" % [contract["id"], key])
	assert_array(unregistered).is_empty()


func test_mismatched_mark_kinds_in_one_contract_are_rejected() -> void:
	var catalog := _minimal_catalog()
	catalog[0]["mark"]["kind"] = "sword"
	assert_bool(_has_error(ContractDraft.validate(catalog), "kind 不一致")).is_true()


func test_fewer_than_three_per_rarity_is_rejected() -> void:
	var catalog := _minimal_catalog().filter(func(c: Dictionary) -> bool: return c["id"] != "epic_2")
	assert_bool(_has_error(ContractDraft.validate(catalog), "稀有度 epic 只有 2 条")).is_true()
	assert_bool(_has_error(ContractDraft.validate([]), "稀有度 common 只有 0 条")).is_true()


func test_load_catalog_returns_empty_for_missing_or_invalid_files() -> void:
	assert_array(ContractDraft.load_catalog("res://data/contracts/does_not_exist.json")).is_empty()

	_write_temp("{not json")
	assert_array(ContractDraft.load_catalog(TEMP_CATALOG_PATH)).is_empty()

	_write_temp(JSON.stringify({"version": 2, "contracts": _minimal_catalog()}))
	assert_array(ContractDraft.load_catalog(TEMP_CATALOG_PATH)).is_empty()

	var duplicated := _minimal_catalog()
	duplicated[1]["id"] = duplicated[0]["id"]
	_write_temp(JSON.stringify({"version": 1, "contracts": duplicated}))
	assert_array(ContractDraft.load_catalog(TEMP_CATALOG_PATH)).is_empty()


func test_load_catalog_accepts_an_injected_valid_file() -> void:
	_write_temp(JSON.stringify({"version": 1, "contracts": _minimal_catalog()}))
	assert_array(_ids(ContractDraft.load_catalog(TEMP_CATALOG_PATH))).is_equal(_ids(_minimal_catalog()))


func test_negative_offsets_leave_the_base_weights_untouched() -> void:
	var base := {"common": 6000, "rare": 3700, "epic": 300}
	assert_dict(ContractDraft.weights(ContractDraft.INITIAL_OFFSET_PERMILLE)).is_equal(base)
	assert_dict(ContractDraft.weights(-500)).is_equal(base)
	assert_dict(ContractDraft.weights(-1)).is_equal(base)
	assert_dict(ContractDraft.weights(-99999)).is_equal(base)
	assert_dict(ContractDraft.weights(0)).is_equal(base)


func test_positive_offset_moves_common_share_to_epic_up_to_the_cap() -> void:
	assert_dict(ContractDraft.weights(100)).is_equal({"common": 5900, "rare": 3700, "epic": 400})
	assert_dict(ContractDraft.weights(2000)).is_equal({"common": 4000, "rare": 3700, "epic": 2300})
	assert_dict(ContractDraft.weights(2001)).is_equal(ContractDraft.weights(2000))
	assert_dict(ContractDraft.weights(99999)).is_equal(ContractDraft.weights(2000))


func test_weights_always_sum_to_ten_thousand_and_stay_non_negative() -> void:
	for offset in range(-1000, 3001, 50):
		var table := ContractDraft.weights(offset)
		assert_int(table["common"] + table["rare"] + table["epic"]).is_equal(ContractDraft.WEIGHT_TOTAL)
		assert_int(table["common"]).is_greater_equal(0)
		assert_int(table["rare"]).is_equal(3700)


func test_draw_is_deterministic_for_the_same_seed_and_offset() -> void:
	var catalog := _real_catalog()
	for seed_value in [0, 1, 42, 20261206]:
		for offset in [ContractDraft.INITIAL_OFFSET_PERMILLE, 0, 800, ContractDraft.OFFSET_CAP_PERMILLE]:
			var first := _ids(ContractDraft.draw(catalog, offset, _seeded(seed_value)))
			var second := _ids(ContractDraft.draw(catalog, offset, _seeded(seed_value)))
			assert_array(first).is_equal(second)


func test_draw_returns_three_distinct_contracts_from_the_catalog() -> void:
	var catalog := _real_catalog()
	var catalog_ids := _ids(catalog)
	var rng := _seeded(7)
	for _round in 300:
		var ids := _ids(ContractDraft.draw(catalog, ContractDraft.OFFSET_CAP_PERMILLE, rng))
		assert_int(ids.size()).is_equal(3)
		assert_bool(ids[0] != ids[1] and ids[0] != ids[2] and ids[1] != ids[2]).is_true()
		for id in ids:
			assert_array(catalog_ids).contains([id])


func test_draw_stays_distinct_when_every_slot_hits_a_three_entry_rarity() -> void:
	var catalog := _minimal_catalog()
	var rng := _seeded(3)
	for _round in 300:
		var ids := _ids(ContractDraft.draw(catalog, 0, rng))
		assert_bool(ids[0] != ids[1] and ids[0] != ids[2] and ids[1] != ids[2]).is_true()


func _rarity_counts(offset: int, rounds: int, seed_value: int) -> Dictionary:
	var catalog := _real_catalog()
	var rng := _seeded(seed_value)
	var counts := {"common": 0, "rare": 0, "epic": 0}
	for _round in rounds:
		for contract in ContractDraft.draw(catalog, offset, rng):
			counts[contract["rarity"]] += 1
	return counts


func test_draw_rarity_follows_the_base_weights() -> void:
	var counts := _rarity_counts(ContractDraft.INITIAL_OFFSET_PERMILLE, 1000, 12345)
	var total := 3000.0
	assert_float(counts["common"] / total).is_between(0.54, 0.66)
	assert_float(counts["rare"] / total).is_between(0.31, 0.43)
	assert_float(counts["epic"] / total).is_between(0.01, 0.08)


func test_draw_rarity_follows_the_capped_pity_weights() -> void:
	var counts := _rarity_counts(ContractDraft.OFFSET_CAP_PERMILLE, 1000, 12345)
	var total := 3000.0
	assert_float(counts["common"] / total).is_between(0.34, 0.46)
	assert_float(counts["epic"] / total).is_between(0.18, 0.28)


func test_next_offset_resets_when_any_option_is_epic() -> void:
	var catalog := _minimal_catalog()
	var drawn := [catalog[0], catalog[3], catalog[6]]
	assert_int(ContractDraft.next_offset(1200, drawn)).is_equal(ContractDraft.INITIAL_OFFSET_PERMILLE)
	assert_int(ContractDraft.next_offset(-500, [catalog[6], catalog[7], catalog[8]])).is_equal(-500)


func test_next_offset_adds_fifty_per_non_epic_option_up_to_the_cap() -> void:
	var catalog := _minimal_catalog()
	var drawn := [catalog[0], catalog[1], catalog[3]]
	assert_int(ContractDraft.next_offset(-500, drawn)).is_equal(-350)
	assert_int(ContractDraft.next_offset(100, drawn)).is_equal(250)
	assert_int(ContractDraft.next_offset(1900, drawn)).is_equal(2000)
	assert_int(ContractDraft.next_offset(2000, drawn)).is_equal(2000)


func test_pity_is_reachable_over_forty_rounds_with_a_fixed_seed() -> void:
	var catalog := _real_catalog()
	var rng := _seeded(2026)
	var offset := ContractDraft.INITIAL_OFFSET_PERMILLE
	var resets := 0
	var reached_cap := false
	for _round in 40:
		var drawn := ContractDraft.draw(catalog, offset, rng)
		var had_epic := drawn.any(func(c: Dictionary) -> bool: return c["rarity"] == "epic")
		offset = ContractDraft.next_offset(offset, drawn)
		if had_epic:
			resets += 1
			assert_int(offset).is_equal(ContractDraft.INITIAL_OFFSET_PERMILLE)
		reached_cap = reached_cap or offset == ContractDraft.OFFSET_CAP_PERMILLE
	assert_bool(resets > 0 or reached_cap).is_true()


func test_four_weapon_drafts_only_offer_general_or_current_weapon() -> void:
	var catalog := _real_catalog()
	for weapon: String in ["longsword", "dual_blades", "bow", "staff"]:
		var seen := {}
		var rng := _seeded(117)
		for _round in 200:
			var drawn := ContractDraft.draw(catalog, 2000, rng, weapon)
			assert_int(drawn.size()).is_equal(3)
			for entry: Dictionary in drawn:
				var kind: String = entry["mark"]["kind"]
				assert_bool(kind in ["general", weapon]).is_true()
				if kind == weapon:
					seen[entry["rarity"]] = true
		assert_int(seen.size()).is_equal(3)


func test_global_counts_do_not_hide_a_missing_weapon_pool() -> void:
	var catalog := _real_catalog().filter(func(entry: Dictionary) -> bool:
		return entry["rarity"] != "common" or entry["mark"]["kind"] == "longsword"
	)
	var errors := ContractDraft.validate(catalog)
	assert_bool(_has_error(errors, "bow") and _has_error(errors, "staff")).is_true()
	assert_bool(_has_error(errors, "longsword")).is_false()


func test_mechanic_whitelist_slot_and_enhancement_are_checked_together() -> void:
	var catalog := _real_catalog()
	for entry: Dictionary in catalog:
		if entry["id"] == "staff_super_beam":
			entry["exclusive_group"] = "overheat"
			entry["enhanced"] = {"held_move_scale": 0.9}
			break
	var errors := ContractDraft.validate(catalog)
	assert_bool(_has_error(errors, "staff_super_beam).exclusive_group")).is_true()
	assert_bool(_has_error(errors, "staff_super_beam).enhanced")).is_true()
	for entry: Dictionary in catalog:
		if entry["id"] == "bow_heavy_shot":
			entry["mechanic_id"] = "unknown"
			break
	assert_bool(_has_error(ContractDraft.validate(catalog), "bow_heavy_shot).mechanic_id")).is_true()


func test_counterparts_require_full_symmetric_tiers_and_preserve_polarity() -> void:
	var catalog := _real_catalog()
	var mappings := ContractDraft.load_counterparts(catalog)
	assert_int(mappings.size()).is_greater_equal(96)
	assert_str(mappings["attack_damage_epic"]["bow"]).is_equal("bow_attack_damage_epic")
	assert_str(mappings["bow_attack_damage_epic"]["longsword"]).is_equal("attack_damage_epic")
	assert_bool(mappings["bow_rapid_shot"]["staff"] == null).is_true()
	var altered := mappings.duplicate(true)
	altered["staff_super_beam"]["bow"] = null
	assert_bool(_has_error(ContractDraft.validate_counterparts(catalog, altered), "对位不对称")).is_true()
	altered = mappings.duplicate(true)
	altered["crit_chance_rare"]["bow"] = "bow_crit_chance_epic"
	assert_bool(_has_error(ContractDraft.validate_counterparts(catalog, altered), "档位或极性")).is_true()
	altered = mappings.duplicate(true)
	altered["sword_gait_common"]["bow"] = "missing"
	assert_bool(_has_error(ContractDraft.validate_counterparts(catalog, altered), "目标不存在")).is_true()
	altered = mappings.duplicate(true)
	altered["bow_rapid_shot"]["staff"] = "staff_ice_lance"
	altered["staff_ice_lance"]["bow"] = "bow_rapid_shot"
	# Two independently held source contracts must not replace each other on conversion.
	for entry: Dictionary in catalog:
		if entry["id"] == "bow_rapid_shot":
			entry["rarity"] = "epic"
	assert_bool(_has_error(ContractDraft.validate_counterparts(catalog, altered), "互斥槽冲突")).is_true()


func test_real_counterparts_pair_every_non_null_direction_back() -> void:
	var catalog := _real_catalog()
	var mappings := ContractDraft.load_counterparts(catalog)
	var by_kind := {}
	for contract: Dictionary in catalog:
		by_kind[contract["id"]] = contract["mark"]["kind"]
	var checked := 0
	for id: String in mappings:
		for target_weapon: String in mappings[id]:
			var target: Variant = mappings[id][target_weapon]
			if target == null:
				continue
			checked += 1
			assert_str(by_kind.get(target, "")).is_equal(target_weapon)
			var reverse: Variant = mappings.get(target)
			assert_bool(reverse is Dictionary).is_true()
			if reverse is Dictionary:
				assert_str((reverse as Dictionary).get(by_kind[id], "")).is_equal(id)
	assert_int(checked).is_greater(0)


func test_old_catalog_normalizes_sword_without_changing_ids() -> void:
	var catalog := _minimal_catalog()
	catalog[0]["mark"]["kind"] = "sword"
	catalog[0]["negative_mark"]["kind"] = "sword"
	catalog.append(_contract("extra_general", "common"))
	_write_temp(JSON.stringify({"version": 1, "contracts": catalog}))
	var loaded := ContractDraft.load_catalog(TEMP_CATALOG_PATH)
	assert_str(loaded[0]["id"]).is_equal("common_0")
	assert_str(loaded[0]["mark"]["kind"]).is_equal("longsword")
	assert_str(loaded[0]["negative_mark"]["kind"]).is_equal("longsword")


func test_v2_catalog_load_rejects_legacy_sword_kind() -> void:
	var directory := TEMP_CATALOG_PATH.trim_suffix(".json")
	assert_int(DirAccess.make_dir_recursive_absolute(directory)).is_equal(OK)
	var path := directory.path_join("catalog.json")
	var mapping_path := directory.path_join(ContractDraft.COUNTERPART_FILE)
	var mapping_file := FileAccess.open(mapping_path, FileAccess.WRITE)
	mapping_file.store_string(FileAccess.get_file_as_string(ContractDraft.COUNTERPART_PATH))
	mapping_file.close()
	var catalog := _real_catalog()
	var source := {"version": 2, "contracts": catalog}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(source))
	file.close()
	assert_int(ContractDraft.load_catalog(path).size()).is_equal(catalog.size())
	for contract: Dictionary in catalog:
		if contract["id"] == "attack_damage_common":
			contract["mark"]["kind"] = "sword"
			contract["negative_mark"]["kind"] = "sword"
			break
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(source))
	file.close()
	assert_array(ContractDraft.load_catalog(path)).is_empty()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(mapping_path)
	DirAccess.remove_absolute(directory)


func test_legacy_pool_keeps_original_ids_even_after_unlock_annotations_change() -> void:
	var legacy := RunContent.legacy()
	var catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var old := catalog.filter(func(entry): return entry.id in RunContent.LEGACY_CONTRACTS)
	assert_array(old).has_size(134)
	var contract: Dictionary = old[0].duplicate(true)
	contract.unlock_node = 7
	var weapon: String = contract.mark.kind if contract.mark.kind != "general" else "longsword"
	assert_bool(ContractDraft.in_pool(contract, weapon, legacy)).is_true()
	assert_bool(ContractDraft.in_pool(contract, weapon, RunContent.opening())).is_false()
	assert_bool(ContractDraft.in_pool(contract, weapon, RunContent.opening([7]))).is_true()
	contract.id = "future_contract"
	contract.unlock_node = 0
	assert_bool(ContractDraft.in_pool(contract, weapon, legacy)).is_false()
	assert_bool(ContractDraft.in_pool(contract, weapon, RunContent.opening())).is_true()


func test_legacy_events_keep_floor_limits_when_new_pool_changes() -> void:
	var legacy := RunContent.legacy()
	var old := EventCatalog.events().filter(func(event): return event.id in RunContent.LEGACY_EVENTS)
	assert_array(old).has_size(21)
	for id in ["stack_sort_stall", "klotski_box", "card_rack", "dealer_corner", "buried_wire"]:
		var event := EventCatalog.find(id).duplicate(true)
		event.floor_min = 1
		event.unlock_node = 3
		assert_bool(EventCatalog.in_pool(event, 1, legacy)).is_false()
		assert_bool(EventCatalog.in_pool(event, 2, legacy)).is_equal(id != "buried_wire")
		assert_bool(EventCatalog.in_pool(event, 3, legacy)).is_true()
		assert_bool(EventCatalog.in_pool(event, 1, RunContent.opening())).is_false()
		assert_bool(EventCatalog.in_pool(event, 1, RunContent.opening([3]))).is_true()


func test_general_pools_and_legacy_membership() -> void:
	var families := {0: {}, 1: {}, 2: {}, 17: {}}
	var catalog := _real_catalog()
	for entry: Dictionary in catalog:
		var weapon: String = "bow" if entry.mark.kind == "general" else entry.mark.kind
		assert_bool(ContractDraft.in_pool(entry, weapon, RunContent.legacy())).is_equal(entry.id in RunContent.LEGACY_CONTRACTS)
		if entry.mark.kind != "general":
			continue
		var node := int(entry.get("unlock_node", -1))
		assert_bool(families.has(node)).is_true()
		if not families.has(node):
			continue
		var tiers: Array = families[node].get_or_add(ContractDraft.tier_family(entry.id), [])
		tiers.append(entry.rarity)
		assert_bool(ContractDraft.in_pool(entry, weapon, RunContent.opening())).is_equal(node == 0)
		assert_bool(ContractDraft.in_pool(entry, weapon, RunContent.opening([1, 2, 17]))).is_true()
	for pool: Dictionary in families.values():
		assert_int(pool.size()).is_equal(4)
		for tiers: Array in pool.values():
			assert_array(tiers).has_size(3)
			assert_array(tiers).contains(["common", "rare", "epic"])


func test_contract_unlock_rejects_invalid_nodes() -> void:
	var entry := _contract("bad_unlock", "common")
	for invalid in [-1, 1.5, "2", 22]:
		entry.unlock_node = invalid
		assert_bool(_has_error(ContractDraft.validate_contract(entry, "bad_unlock"), "unlock_node")).is_true()


func test_general_gifts_upgrade_without_changing_the_penalty_then_purify() -> void:
	var by_id := {}
	for entry: Dictionary in _real_catalog():
		by_id[entry.id] = entry
	for family in ["opening_strike", "crit_damage", "hitstun", "low_guard", "slow_strength", "knockback_speed"]:
		var common: Dictionary = by_id[family + "_common"]
		var route := RouteGenerator.generate(11)
		RouteGenerator.node_at(route, 0, 1).type = RouteGenerator.TYPE_REST
		RouteGenerator.node_at(route, 0, 2).type = RouteGenerator.TYPE_SHOP
		var state := RunState.new(11, route, "bow", [1, 2, 17])
		assert_bool(state.advance_to(0, 0)).is_true()
		state.begin_battle()
		assert_bool(state.report_battle_result(true)).is_true()
		assert_bool(state.claim_contract_reward(state.pending_reward_id(), common)).is_true()
		assert_bool(state.advance_to(0, 1)).is_true()
		assert_bool(state.begin_node_option()).is_true()
		assert_bool(state.commit_rest_enhance(0)).is_true()
		assert_float(state.positive_marks[0].amount).is_equal(by_id[family + "_rare"].mark.amount)
		assert_float(state.negative_marks[0].amount).is_equal(common.negative_mark.amount)
		state = RunState.from_snapshot(state.snapshot(), route)
		state.currency = 500
		assert_bool(state.advance_to(0, 2)).is_true()
		assert_bool(state.begin_node_option()).is_true()
		assert_bool(state.commit_shop_purify()).is_true()
		assert_array(state.negative_marks).is_empty()
		assert_str(state.positive_marks[0].source_contract_id).is_equal(family + "_rare")
