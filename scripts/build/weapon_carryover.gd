class_name WeaponCarryover
extends RefCounted

const ContractSelectionScript := preload("res://scripts/build/contract_selection.gd")

## 可由整局模拟复用的纯逻辑引擎。调用者提供目录、对位表与定价。
const RULES_PATH := "res://data/contracts/weapon_carryover.json"
const CANDIDATE_COUNT := 6

var _catalog: Array
var _by_id := {}
var _mappings: Dictionary
var _rules: Dictionary


func _init(catalog: Array, mappings: Dictionary, rules: Dictionary) -> void:
	_catalog = catalog
	_mappings = mappings
	_rules = rules
	for contract: Dictionary in catalog:
		_by_id[contract["id"]] = contract


static func load_rules(path := RULES_PATH) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary and _valid_rules(data):
		return data
	push_error("%s：折算点数配置非法" % path)
	return {}


static func _valid_rules(data: Dictionary) -> bool:
	var caps: Variant = data.get("floor_caps")
	var prices: Variant = data.get("prices")
	if data.get("version") != 1 or not _whole_number(data.get("rate_percent"), 0) or data["rate_percent"] >= 100 \
			or not _whole_number(data.get("enhanced_bonus"), 0) \
			or not caps is Array or caps.size() != RouteGenerator.FLOOR_COUNT - 1 \
			or not prices is Dictionary:
		return false
	for cap: Variant in caps:
		if not _whole_number(cap, 0):
			return false
	for rarity in ContractDraft.RARITIES:
		if not _whole_number(prices.get(rarity), 1):
			return false
	return prices["common"] < prices["rare"] and prices["rare"] < prices["epic"]


static func _whole_number(value: Variant, lower: int) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= lower and value == floorf(value)


func preview(snapshot: Dictionary, target: String) -> Dictionary:
	var source_weapon: String = snapshot["weapon_id"]
	var opening: Dictionary = snapshot.get("run_start_snapshot", {})
	if target == source_weapon or not ContractDraft.is_weapon(target):
		return {}
	var positive: Array = []
	var negative: Array = []
	var surplus := 0
	var projected_positive: Array = []
	var purified_claims := {}
	for mark: Dictionary in snapshot["positive_marks"]:
		if mark.get("negative_purified", false):
			purified_claims[mark["claim_id"]] = true
	# 自动对位沿用完整映射，只有折算选购读取开局池。
	var source := _normalize_slots(RunBuild.merge([], snapshot["positive_marks"]), snapshot["negative_marks"])
	for mark: Dictionary in source["positive"]:
		var projected := _project(mark, "mark", target)
		if projected.is_empty():
			if float(mark["amount"]) > 0.0:
				surplus += _value(mark)
			continue
		if mark["kind"] not in ["general", target]:
			projected_positive.append(projected)
		positive.append(projected)
	for mark: Dictionary in RunBuild.merge([], source["negative"]):
		if purified_claims.has(mark.get("claim_id")):
			continue
		var projected := _project(mark, "negative_mark", target)
		if not projected.is_empty():
			negative.append(projected)
	var target_slots := _normalize_slots(RunBuild.merge([], positive), negative)
	positive = target_slots["positive"]
	negative = RunBuild.merge([], target_slots["negative"])
	var kept: Array = []
	var converted: Array = []
	for mark: Dictionary in positive:
		if mark["kind"] == "general":
			kept.append(mark)
		elif mark in projected_positive:
			converted.append(mark)
	var floor: int = snapshot["floor_index"]
	var caps: Array = _rules["floor_caps"]
	if floor < 0 or floor >= caps.size():
		return {}
	var points := mini(int(caps[floor]), floori(surplus * int(_rules["rate_percent"]) / 100.0))
	return {
		"kept": kept, "converted": converted, "points": points, "points_left": points,
		"positive_marks": positive, "negative_marks": negative,
		"selected_marks": _selection_order(positive, negative),
		"next_claim_id": snapshot["next_claim_id"],
		"candidates": _candidates(snapshot["seed_value"], floor, target, opening) if points > 0 else [],
	}


## 每次从同一份预览重放选择。相同槽位只允许购入一件，点数从不退款。
static func select(preview_data: Dictionary, ids: Array, confirmed_ids: Array = []) -> Dictionary:
	if preview_data.is_empty():
		return {}
	var draft := preview_data.duplicate(true)
	var by_id := {}
	for candidate: Dictionary in draft["candidates"]:
		by_id[candidate["contract"]["id"]] = candidate
	var used := {}
	var groups := {}
	for id: Variant in ids:
		if not id is String or used.has(id) or not by_id.has(id):
			return {}
		var candidate: Dictionary = by_id[id]
		var contract: Dictionary = candidate["contract"]
		var group: String = contract.get("exclusive_group", "")
		if (not group.is_empty() and groups.has(group)) or candidate["price"] > draft["points_left"] \
				or ShopInventory.contract_is_value_unchanged(contract, draft["positive_marks"]):
			return {}
		if not confirmed_ids.has(id) and not ContractSelectionScript.bow_conflicts(
			contract, draft["positive_marks"], draft["negative_marks"]
		).is_empty():
			return {}
		ContractSelectionScript.apply(contract, draft["positive_marks"], draft["negative_marks"],
			draft["selected_marks"], draft["next_claim_id"])
		draft["next_claim_id"] += 1
		draft["points_left"] -= candidate["price"]
		used[id] = true
		groups[group] = true
	return draft


## 旧 v2 持有可能含多个同槽来源。保留幅度最高的一份，并一起清除落选来源的代价。
static func _normalize_slots(positive: Array, negative: Array) -> Dictionary:
	var winners := {}
	for mark: Dictionary in positive:
		var group := ContractSelectionScript.group_for(mark)
		if group.is_empty():
			continue
		var current: Dictionary = winners.get(group, {})
		if current.is_empty() or absf(mark["amount"]) > absf(current["amount"]):
			winners[group] = mark
	var retired := {}
	var kept: Array = []
	for mark: Dictionary in positive:
		var group := ContractSelectionScript.group_for(mark)
		if group.is_empty() or mark == winners[group]:
			kept.append(mark)
		else:
			retired[ContractSelectionScript.claim_key(mark)] = true
	return {
		"positive": kept,
		"negative": negative.filter(func(mark: Dictionary) -> bool:
			return not retired.has(ContractSelectionScript.claim_key(mark))),
	}


func _project(mark: Dictionary, key: String, target: String) -> Dictionary:
	if mark["kind"] in ["general", target]:
		return mark.duplicate(true)
	var source: String = mark.get("source_contract_id", "")
	if source.is_empty():
		source = _legacy_source(mark, key)
	var counterpart: Variant = _mappings.get(source, {}).get(target)
	if counterpart == null or not _by_id.has(counterpart):
		return {}
	var contract: Dictionary = _by_id[counterpart]
	if not contract.get(key) is Dictionary:
		return {}
	var projected := mark.duplicate(true)
	projected.merge(contract[key], true)
	projected["source_contract_id"] = counterpart
	projected["rarity"] = contract["rarity"]
	if projected.get("enhanced", false):
		projected["amount"] = mark["amount"]
		if projected.has("enhanced_description"):
			projected.description = projected.enhanced_description
	return projected


func _legacy_source(mark: Dictionary, key: String) -> String:
	for contract: Dictionary in _catalog:
		var candidate: Variant = contract[key]
		if candidate is Dictionary and candidate["id"] == mark["id"] \
				and candidate["kind"] == mark["kind"] and is_equal_approx(candidate["amount"], mark["amount"]):
			return contract["id"]
	return ""


func _value(mark: Dictionary) -> int:
	var source_id: String = mark.get("source_contract_id", "")
	if source_id.is_empty():
		source_id = _legacy_source(mark, "mark")
	var source: Dictionary = _by_id.get(source_id, {})
	var price := int(_rules["prices"].get(mark.get("rarity", source.get("rarity", "")), 0))
	return price + int(_rules["enhanced_bonus"]) if mark.get("enhanced", false) else price


func _candidates(seed_value: int, floor: int, target: String, opening: Dictionary) -> Array:
	var pool: Array = []
	for contract: Dictionary in _catalog:
		if contract["mark"]["kind"] == target and ContractDraft.in_pool(contract, target, opening):
			pool.append(contract)
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] < b["id"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:%d:%s:reselect" % [seed_value, floor, target])
	var candidates: Array = []
	for index in mini(CANDIDATE_COUNT, pool.size()):
		var chosen := rng.randi_range(index, pool.size() - 1)
		var contract: Dictionary = pool[chosen]
		pool[chosen] = pool[index]
		pool[index] = contract
		candidates.append({"contract": contract.duplicate(true), "price": int(_rules["prices"][contract["rarity"]])})
	return candidates


static func _selection_order(positive: Array, negative: Array) -> Array:
	var combined := positive + negative
	combined.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var first := int(a.get("claim_id", 0))
		var second := int(b.get("claim_id", 0))
		return first < second or (first == second and a["amount"] > 0 and b["amount"] < 0)
	)
	var selected: Array = []
	for mark: Dictionary in combined:
		var raw := mark.duplicate(true)
		for field in ["claim_id", "source_contract_id", "rarity", "enhanced", "negative_purified"]:
			raw.erase(field)
		selected.append(raw)
	return selected
