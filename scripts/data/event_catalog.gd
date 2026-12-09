class_name EventCatalog
extends RefCounted

## 事件奖励按商店最低可达的购入价格折算，逐个结果检查毛奖励。
const PATH := "res://data/economy/events.json"
const MIN_EVENTS := 12
const MAX_REWARD := 40
const EVENT_FIELDS := ["id", "title", "desc", "floor_min", "floor_max", "weight", "once_per_run", "choices"]
const CHOICE_FIELDS := ["id", "label", "cost", "outcomes", "lethal_warning", "is_free"]
const COST_FIELDS := ["currency", "hp", "hp_ratio", "remove_positive", "add_negative"]
const RESULT_FIELDS := ["currency", "heal", "add_positive", "upgrade_positive", "remove_negative"]

static var _events: Array = []
static var _contracts: Dictionary = {}
static var _counterparts: Dictionary = {}


static func load_catalog(path: String = PATH) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("%s: cannot open event catalog" % path)
		return []
	var data: Variant = JSON.parse_string(file.get_as_text())
	var errors := validate(data)
	for error: String in errors:
		push_error("%s: %s" % [path, error])
	return data["events"] if errors.is_empty() else []


static func events() -> Array:
	if _events.is_empty():
		_events = load_catalog()
	return _events.duplicate(true)


static func find(event_id: String) -> Dictionary:
	if _events.is_empty():
		_events = load_catalog()
	for event: Dictionary in _events:
		if event["id"] == event_id:
			return event.duplicate(true)
	return {}


static func contract(contract_id: String, weapon_id: String = "") -> Dictionary:
	var contracts := _contract_entries()
	var entry: Dictionary = contracts.get(contract_id, {})
	if entry.is_empty() or weapon_id.is_empty() or ContractDraft.is_available(entry, weapon_id):
		return entry.duplicate(true)
	if _counterparts.is_empty():
		_counterparts = ContractDraft.load_counterparts(contracts.values())
	var targets: Dictionary = _counterparts.get(contract_id, {})
	var target: Variant = targets.get(weapon_id)
	return contracts[target].duplicate(true) if target is String and contracts.has(target) else {}


static func _contract_entries() -> Dictionary:
	if _contracts.is_empty():
		for entry: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
			_contracts[entry["id"]] = entry
	return _contracts


static func pick_weighted(pool: Array, draw_seed: int) -> Dictionary:
	if pool.is_empty():
		return {}
	var max_weight := 0.0
	for entry: Dictionary in pool:
		max_weight = maxf(max_weight, float(entry["weight"]))
	var total := 0.0
	for entry: Dictionary in pool:
		total += float(entry["weight"]) / max_weight
	var rng := RandomNumberGenerator.new()
	rng.seed = draw_seed
	var roll := rng.randf() * total
	for entry: Dictionary in pool:
		roll -= float(entry["weight"]) / max_weight
		if roll < 0.0:
			return entry
	return pool.back()


static func validate(data: Variant) -> Array[String]:
	if not data is Dictionary:
		return ["event catalog must be an object"]
	var errors := DataValidator.validate_no_floor_multipliers(data, "catalog")
	errors.append_array(_fields(data, ["version", "events"], "catalog"))
	if not _whole(data.get("version")) or data.get("version") != 1:
		errors.append("catalog.version must be 1")
	var entries: Variant = data.get("events")
	if not entries is Array or entries.size() < MIN_EVENTS:
		errors.append("catalog.events requires at least 12 events")
		return errors
	errors.append_array(DataValidator.validate_unique_ids(entries, "events"))
	var rates := _shop_rates()
	if not is_finite(float(rates["hp"])):
		errors.append("cannot value HP: shop has no heal supplement")
		return errors
	for index in entries.size():
		if entries[index] is Dictionary:
			errors.append_array(_validate_event(
				entries[index], DataValidator.entry_where(entries[index], "events", index), rates
			))
	return errors


static func _validate_event(entry: Dictionary, where: String, rates: Dictionary) -> Array[String]:
	var errors := _fields(entry, EVENT_FIELDS, where)
	for field: String in ["title", "desc"]:
		if not DataValidator.is_non_empty_string(entry.get(field)):
			errors.append("%s.%s must be non-empty text" % [where, field])
	if not _whole(entry.get("floor_min")) or entry.get("floor_min") != 1 \
			or not _whole(entry.get("floor_max")) or entry.get("floor_max") != 3:
		errors.append("%s must span floors 1 through 3" % where)
	if not entry.get("once_per_run") is bool or not entry.get("once_per_run"):
		errors.append("%s.once_per_run must be true" % where)
	errors.append_array(_weight(entry, where))
	var choices: Variant = entry.get("choices")
	if not choices is Array or choices.size() < 2 or choices.size() > 4:
		errors.append("%s.choices requires 2 through 4 choices" % where)
		return errors
	var table := where + ".choices"
	errors.append_array(DataValidator.validate_unique_ids(choices, table))
	var has_free := false
	for index in choices.size():
		var choice: Variant = choices[index]
		if not choice is Dictionary:
			continue
		var choice_errors := _validate_choice(choice, DataValidator.entry_where(choice, table, index), rates)
		has_free = has_free or (choice_errors.is_empty() and choice.get("is_free") == true)
		errors.append_array(choice_errors)
	if not has_free:
		errors.append("%s requires a safe is_free choice" % where)
	return errors


static func _validate_choice(choice: Dictionary, where: String, rates: Dictionary) -> Array[String]:
	var errors := _fields(choice, CHOICE_FIELDS, where)
	if not DataValidator.is_non_empty_string(choice.get("label")):
		errors.append("%s.label must be non-empty text" % where)
	for field: String in ["lethal_warning", "is_free"]:
		if not choice.get(field) is bool:
			errors.append("%s.%s must be a boolean" % [where, field])
	var cost: Variant = choice.get("cost")
	var outcomes: Variant = choice.get("outcomes")
	if not cost is Dictionary:
		errors.append("%s.cost must be an object" % where)
		return errors
	errors.append_array(_validate_resources(cost, COST_FIELDS, where + ".cost"))
	if not errors.is_empty():
		return errors
	var hp_cost := int(cost.get("hp", 0))
	var hp_ratio := float(cost.get("hp_ratio", 0.0))
	var costs_life := hp_cost > 0 or hp_ratio > 0.0
	if costs_life and not choice["lethal_warning"]:
		errors.append("%s costs life and requires lethal_warning" % where)
	if choice["is_free"] and (costs_life or int(cost.get("currency", 0)) > 0 \
			or cost.has("remove_positive") or cost.has("add_negative")):
		errors.append("%s.is_free cannot consume resources" % where)
	if not outcomes is Array or outcomes.is_empty():
		errors.append("%s.outcomes must be a non-empty array" % where)
		return errors
	for index in outcomes.size():
		errors.append_array(_validate_outcome(
			outcomes[index], cost, choice["is_free"], "%s.outcomes[%d]" % [where, index], rates
		))
	return errors


static func _validate_outcome(
	outcome: Variant, cost: Dictionary, is_free: bool, where: String, rates: Dictionary
) -> Array[String]:
	if not outcome is Dictionary:
		return ["%s must be an object" % where]
	var errors := _fields(outcome, ["weight", "result"], where)
	errors.append_array(_weight(outcome, where))
	var result: Variant = outcome.get("result")
	if not result is Dictionary:
		errors.append("%s.result must be an object" % where)
		return errors
	errors.append_array(_validate_resources(result, RESULT_FIELDS, where + ".result"))
	if not errors.is_empty():
		return errors
	if is_free and (result.has("remove_negative") or result.has("upgrade_positive")):
		errors.append("%s requires a held mark and cannot guarantee free access" % where)
	var currency := int(result.get("currency", 0))
	var reward := float(currency) + int(result.get("heal", 0)) * float(rates["hp"])
	if result.has("add_positive"):
		reward += float(rates["positive"])
	if result.has("upgrade_positive"):
		reward += float(rates["positive"])
	if result.has("remove_negative"):
		reward += float(rates["negative"])
	if reward > MAX_REWARD:
		errors.append("%s reward exceeds 40 G" % where)
	if currency > 0:
		errors.append_array(_validate_exchange(currency, cost, result, where, rates))
	return errors


static func _validate_exchange(
	currency: int, cost: Dictionary, result: Dictionary, where: String, rates: Dictionary
) -> Array[String]:
	var errors: Array[String] = []
	# 有效最大生命最低为 1。按最少实际扣血校验比例交易，不能靠满血估算防套利。
	var min_hp := int(cost.get("hp", 0)) + ceili(float(cost.get("hp_ratio", 0.0)))
	# 只把实际留在玩家身上的净代价用于校验。
	var net_hp := min_hp - int(result.get("heal", 0))
	if min_hp > 0 and currency >= net_hp * float(rates["hp"]):
		errors.append("%s HP exchange must pay less than shop rate" % where)
	if cost.has("remove_positive"):
		var restored := false
		for field: String in ["add_positive", "upgrade_positive"]:
			if result.has(field):
				restored = restored or contract(result[field])["mark"]["id"] == cost["remove_positive"]
		if restored or currency >= rates["positive"]:
			errors.append("%s positive mark exchange must pay less than shop rate" % where)
	if cost.has("add_negative"):
		var negative_id: String = contract(cost["add_negative"])["negative_mark"]["id"]
		if result.get("remove_negative") == negative_id or currency >= rates["negative"]:
			errors.append("%s negative mark exchange must pay less than shop rate" % where)
	return errors


static func _shop_rates() -> Dictionary:
	var discount := ShopInventory.discount_multiplier(ShopItems.benediction_ids())
	var hp := INF
	for item: Dictionary in ShopItems.supplement_pool():
		var effect: Dictionary = item["effect"]
		if effect["type"] == "heal":
			var price := maxi(ShopRules.supplement_price_min(), int(item["price_min"]))
			hp = minf(hp, ShopInventory.discounted_price(price, discount) / float(effect["amount"]))
	return {
		"hp": hp,
		"positive": ShopInventory.discounted_price(ShopRules.contract_price_min(), discount),
		"negative": ShopRules.purify_base(),
	}


static func _validate_resources(resources: Dictionary, fields: Array, where: String) -> Array[String]:
	var errors := _fields(resources, fields, where, false)
	for field: String in ["currency", "hp", "heal"]:
		if resources.has(field) and (not _whole(resources[field]) or resources[field] < 0):
			errors.append("%s.%s must be a non-negative integer" % [where, field])
	if resources.has("hp_ratio"):
		var ratio: Variant = resources["hp_ratio"]
		if not _number(ratio) or ratio < 0.0 or ratio > 1.0:
			errors.append("%s.hp_ratio must be in [0, 1]" % where)
	for field: String in ["add_positive", "add_negative", "upgrade_positive"]:
		if not resources.has(field):
			continue
		var reference: Variant = resources[field]
		if not DataValidator.is_non_empty_string(reference):
			errors.append("%s.%s requires a contract id" % [where, field])
			continue
		var entry := contract(reference)
		if entry.is_empty() or (field == "add_negative" and entry.get("negative_mark") == null) \
				or (field == "upgrade_positive" and entry.get("rarity") == "common"):
			errors.append("%s.%s has an invalid contract reference" % [where, field])
	for field: String in ["remove_positive", "remove_negative"]:
		if resources.has(field) and not _has_mark(resources[field], field == "remove_negative"):
			errors.append("%s.%s has an invalid mark id" % [where, field])
	return errors


static func _has_mark(mark_id: Variant, negative: bool) -> bool:
	if not DataValidator.is_non_empty_string(mark_id):
		return false
	var key := "negative_mark" if negative else "mark"
	for entry: Dictionary in _contract_entries().values():
		var mark: Variant = entry[key]
		if mark is Dictionary and mark["id"] == mark_id:
			return true
	return false


static func _fields(entry: Dictionary, allowed: Array, where: String, required: bool = true) -> Array[String]:
	var errors: Array[String] = []
	if required:
		errors.append_array(DataValidator.validate_required_fields(entry, allowed, where))
	for field: Variant in entry:
		if not allowed.has(field):
			errors.append("%s has unknown field %s" % [where, field])
	return errors


static func _weight(entry: Dictionary, where: String) -> Array[String]:
	var errors := DataValidator.validate_weight(entry, where)
	if errors.is_empty() and not is_finite(float(entry["weight"])):
		errors.append("%s.weight must be finite" % where)
	return errors


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _whole(value: Variant) -> bool:
	return _number(value) and absf(float(value)) <= 2147483647.0 and floorf(float(value)) == float(value)
