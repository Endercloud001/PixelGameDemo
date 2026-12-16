class_name EventCatalog
extends RefCounted

## 事件奖励按商店最低可达的购入价格折算，逐个结果检查毛奖励。
const PATH := "res://data/economy/events.json"
const MIN_EVENTS := 12
const MAX_REWARD := 40
## 顶档契约三选一按单枚正面印记的最低折后购买价（36 G）作名义毛价值入校验。
const TOP_CONTRACT_VALUE := 36
## 防卡校验按「每层两个事件节点」枚举可达已见集合。
const FLOOR_COUNT := 3
const EVENTS_PER_FLOOR := 2
const EVENT_FIELDS := ["id", "title", "desc", "floor_min", "floor_max", "weight", "once_per_run", "choices"]
const CHOICE_FIELDS := ["id", "label", "cost", "outcomes", "lethal_warning", "is_free"]
const MINIGAME_CHOICE_FIELDS := ["id", "label", "cost", "minigame", "lethal_warning", "is_free"]
const MINIGAME_FIELDS := ["id", "tiers"]
const MINIGAME_TIER_FIELDS := ["min_score", "result"]
const MINIGAME_TOP_TIER_FIELDS := ["min_score", "top"]
const MINIGAME_TOP_FIELDS := ["cash", "contract"]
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


## 重新读取目录并替换进程内缓存；测试注入临时目录后调用，默认恢复正式目录。
static func reload_catalog(path: String = PATH) -> Array:
	_events = load_catalog(path)
	return _events.duplicate(true)


## 丢弃进程内缓存，下一次 `events()` 重新读正式目录。
static func clear_cache() -> void:
	_events = []


static func in_pool(event: Dictionary, floor_number: int, snapshot: Dictionary) -> bool:
	if snapshot.get("content_mode") == RunContent.LEGACY:
		var bounds: Array = RunContent.LEGACY_EVENTS.get(event.id, [])
		return not bounds.is_empty() and floor_number >= bounds[0] and floor_number <= bounds[1]
	return RunContent.includes(event, snapshot) and floor_number >= event.floor_min and floor_number <= event.floor_max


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
	# 结构合法后才做可达历史精确防卡枚举，避免非法楼层区间污染历史计算。
	if errors.is_empty():
		# 解锁只增加区间。新增事件若覆盖目标层，总量加一而最坏重叠至多加一；
		# 否则两项都不变。初始池的下界因此覆盖任意中间池和全开池。
		var opening := RunContent.opening()
		var initial := []
		var legacy := []
		for event: Dictionary in entries:
			if RunContent.includes(event, opening):
				initial.append(event)
			var bounds: Array = RunContent.LEGACY_EVENTS.get(event.id, [])
			if not bounds.is_empty():
				legacy.append({"id": event.id, "floor_min": bounds[0], "floor_max": bounds[1]})
		var pools := {RunContent.CURRENT: initial, RunContent.LEGACY: legacy}
		for mode: String in pools:
			var unreachable := _reachable_exhaustion_error(pools[mode], mode)
			if not unreachable.is_empty():
				errors.append(unreachable)
	return errors


## 按可达历史精确防卡：对每层 f，令 A_f 为适用该层的合法事件 ID 集合，
## H_{f-1} 为前 f-1 层各抽两次形成的全部可达已见集合（H_0 = {∅}），
## 强制断言对每个 U ∈ H_{f-1} 均有 |A_f \ U| >= 2。
##
## 事件楼层区间在加载期已校验为 `1..FLOOR_COUNT` 内的连续闭区间，因此同一区间的事件
## 在防卡语义下完全等价。把可达已见集合按 6 种连续楼层区间计数即可得到最坏前序重叠
## 上限，无需求解全部 ID 组合：整体复杂度 O(N)。
static func _reachable_exhaustion_error(entries: Array, mode: String) -> String:
	if entries.size() < MIN_EVENTS:
		return "catalog.events %s requires at least %d events" % [mode, MIN_EVENTS]
	var counts := _interval_counts(entries)
	for floor_number in range(1, FLOOR_COUNT + 1):
		var minimum := _unseen_from_counts(counts, floor_number)
		if minimum < EVENTS_PER_FLOOR:
			return (
				"catalog.events %s floor %d can be exhausted by reachable prior draws "
				+ "(minimum %d unseen, requires at least 2)"
			) % [mode, floor_number, minimum]
	return ""


## 指定层在全部可达历史下的最少未事件数；测试用公开入口，与穷举结果逐项等价。
static func min_unseen_for_floor(entries: Array, floor_number: int) -> int:
	return _unseen_from_counts(_interval_counts(entries), floor_number)


## 统计 6 种连续楼层区间的事件条数；非连续或越界区间不参与防卡计数。
static func _interval_counts(entries: Array) -> Dictionary:
	var counts := {}
	for floor_min in range(1, FLOOR_COUNT + 1):
		for floor_max in range(floor_min, FLOOR_COUNT + 1):
			counts["%d-%d" % [floor_min, floor_max]] = 0
	for entry: Variant in entries:
		if not entry is Dictionary:
			continue
		if not DataValidator.is_non_empty_string(entry.get("id")):
			continue
		var key := "%d-%d" % [int(entry.get("floor_min", 0)), int(entry.get("floor_max", 0))]
		if counts.has(key):
			counts[key] += 1
	return counts


## 同时覆盖 `[first_floor, last_floor]` 的事件条数。区间连续，所以这等价于
## `|A_first ∩ ... ∩ A_last|`。
static func _covering_count(counts: Dictionary, first_floor: int, last_floor: int) -> int:
	var total := 0
	for floor_min in range(1, first_floor + 1):
		for floor_max in range(maxi(last_floor, floor_min), FLOOR_COUNT + 1):
			total += int(counts.get("%d-%d" % [floor_min, floor_max], 0))
	return total


## `|A_floor| - max_{U ∈ H_{floor-1}} |A_floor ∩ U|`。
##
## 第 i 层最多抽走 2 个同时覆盖第 floor 层的事件；只有覆盖 `[1,2]`、`[1,3]`、
## `[2,3]` 的区间会影响第 2、3 层的最坏重叠：
## - 第 2 层：前序只有第 1 层，上限 min(2, 覆盖 [1,2] 的事件数)。
## - 第 3 层：第 1 层最多带走 min(2, 覆盖 [1,3]) 个；第 2 层还能带走覆盖 [2,3]
##   的剩余事件，故上限 min(覆盖 [2,3] 的事件数, min(2, 覆盖 [1,3]) + 2)。
static func _unseen_from_counts(counts: Dictionary, floor_number: int) -> int:
	var total := _covering_count(counts, floor_number, floor_number)
	return total - _max_prior_overlap(counts, floor_number)


static func _max_prior_overlap(counts: Dictionary, floor_number: int) -> int:
	if floor_number <= 1:
		return 0
	if floor_number == 2:
		return mini(EVENTS_PER_FLOOR, _covering_count(counts, 1, 2))
	var all_floors := _covering_count(counts, 1, FLOOR_COUNT)
	var last_pair := _covering_count(counts, 2, FLOOR_COUNT)
	var first_overlap := mini(EVENTS_PER_FLOOR, all_floors)
	return mini(last_pair, first_overlap + EVENTS_PER_FLOOR)


static func _validate_event(entry: Dictionary, where: String, rates: Dictionary) -> Array[String]:
	var fields := EVENT_FIELDS + ["unlock_node"] if entry.has("unlock_node") else EVENT_FIELDS
	var errors := _fields(entry, fields, where)
	if not RunContent.valid_unlock(entry.get("unlock_node", 0)):
		errors.append("%s.unlock_node 非法" % where)
	for field: String in ["title", "desc"]:
		if not DataValidator.is_non_empty_string(entry.get(field)):
			errors.append("%s.%s must be non-empty text" % [where, field])
	var floor_min: Variant = entry.get("floor_min")
	var floor_max: Variant = entry.get("floor_max")
	if not _whole(floor_min) or not _whole(floor_max):
		errors.append("%s floor bounds must be integers" % where)
	elif int(floor_min) < 1 or int(floor_max) > FLOOR_COUNT or int(floor_min) > int(floor_max):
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
	# 普通 choice 用 `outcomes` 按权重抽样；小游戏 choice 用 `minigame` 按成绩分档。
	# 两者互斥且各自有独立字段白名单，任何乘数键都会按未知字段拒收。
	var minigame_choice := choice.has("minigame")
	var allowed: Array = MINIGAME_CHOICE_FIELDS if minigame_choice else CHOICE_FIELDS
	var errors := _fields(choice, allowed, where)
	if minigame_choice and choice.has("outcomes"):
		errors.append("%s cannot combine outcomes with minigame" % where)
	if not DataValidator.is_non_empty_string(choice.get("label")):
		errors.append("%s.label must be non-empty text" % where)
	for field: String in ["lethal_warning", "is_free"]:
		if not choice.get(field) is bool:
			errors.append("%s.%s must be a boolean" % [where, field])
	var cost: Variant = choice.get("cost")
	if not cost is Dictionary:
		errors.append("%s.cost must be an object" % where)
		return errors
	errors.append_array(_validate_resources(cost, COST_FIELDS, where + ".cost"))
	if not errors.is_empty():
		return errors
	if minigame_choice:
		return _validate_minigame_choice(choice, where, rates)
	var outcomes: Variant = choice.get("outcomes")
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


## 小游戏 choice 首版入口无资源或可致死成本：代价必须为空，也不能充当免费的保底出口。
static func _validate_minigame_choice(choice: Dictionary, where: String, rates: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	if not (choice.get("cost") as Dictionary).is_empty():
		errors.append("%s minigame choice cannot consume resources" % where)
	if choice.get("is_free") == true:
		errors.append("%s minigame choice cannot be the free exit" % where)
	errors.append_array(_validate_minigame(choice.get("minigame"), where + ".minigame", rates))
	return errors


## 小游戏配置：注册表 ID、严格递增且带 0 分保底的分档，以及唯一的顶档二选一。
static func _validate_minigame(minigame: Variant, where: String, rates: Dictionary) -> Array[String]:
	if not minigame is Dictionary:
		return ["%s must be an object" % where]
	var errors := _fields(minigame, MINIGAME_FIELDS, where)
	var minigame_id: Variant = minigame.get("id")
	if not DataValidator.is_non_empty_string(minigame_id):
		errors.append("%s.id must be a non-empty string" % where)
	elif not MinigameRegistry.has(minigame_id):
		errors.append("%s.id is not a registered minigame: %s" % [where, minigame_id])
	var tiers: Variant = minigame.get("tiers")
	if not tiers is Array or tiers.size() < 2 or tiers.size() > 8:
		errors.append("%s.tiers requires 2 through 8 tiers" % where)
		return errors
	var previous := -1
	var top_seen := false
	for index in tiers.size():
		var tier_where := "%s.tiers[%d]" % [where, index]
		var tier: Variant = tiers[index]
		if not tier is Dictionary:
			errors.append("%s must be an object" % tier_where)
			continue
		var has_top: bool = tier.has("top")
		errors.append_array(_fields(
			tier, MINIGAME_TOP_TIER_FIELDS if has_top else MINIGAME_TIER_FIELDS, tier_where
		))
		var min_score: Variant = tier.get("min_score")
		if not _whole(min_score) or int(min_score) < 0:
			errors.append("%s.min_score must be a non-negative integer" % tier_where)
		elif int(min_score) <= previous:
			errors.append("%s.min_score must strictly increase" % tier_where)
		else:
			if index == 0 and int(min_score) != 0:
				errors.append("%s.tiers[0].min_score must be 0 for the fallback tier" % where)
			previous = int(min_score)
		if has_top:
			if index != tiers.size() - 1:
				errors.append("%s top tier must be the last tier" % where)
			if top_seen:
				errors.append("%s allows only one top tier" % where)
			top_seen = true
			errors.append_array(_validate_minigame_top(tier["top"], tier_where + ".top"))
		elif tier.get("result") is Dictionary:
			errors.append_array(_validate_result_effects(tier["result"], tier_where + ".result", rates))
		else:
			errors.append("%s.result must be an object" % tier_where)
	if not top_seen:
		errors.append("%s requires a top tier" % where)
	return errors


## 顶档二选一共存两条互斥分支：现金标称（≤40 G，运行时再按 70/150 双限截断）
## 与契约三选一（固定 36 G 名义毛价值）；分支本身不携带任何其他现金/治疗。
static func _validate_minigame_top(top: Variant, where: String) -> Array[String]:
	if not top is Dictionary:
		return ["%s must be an object" % where]
	var errors := _fields(top, MINIGAME_TOP_FIELDS, where)
	var cash: Variant = top.get("cash")
	if not _whole(cash) or int(cash) < 1 or int(cash) > MAX_REWARD:
		errors.append("%s.cash must be an integer in 1 through 40" % where)
	var contract_value: Variant = top.get("contract")
	if not _whole(contract_value) or int(contract_value) != TOP_CONTRACT_VALUE:
		errors.append("%s.contract must equal the %d G nominal value" % [where, TOP_CONTRACT_VALUE])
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
	errors.append_array(_validate_result_effects(result, where + ".result", rates, cost, is_free))
	return errors


## 单个奖励分支的公共校验：白名单字段、资源引用、绝对毛价值 ≤40 G 与兑换套利。
static func _validate_result_effects(
	result: Dictionary, where: String, rates: Dictionary,
	cost: Dictionary = {}, is_free: bool = false,
) -> Array[String]:
	var errors := _fields(result, RESULT_FIELDS, where, false)
	errors.append_array(_validate_resources(result, RESULT_FIELDS, where))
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


## 小游戏 choice 的配置；非小游戏 choice 返回空对象。
static func minigame_config(choice: Dictionary) -> Dictionary:
	var minigame: Variant = choice.get("minigame", {})
	return minigame if minigame is Dictionary else {}


static func minigame_tiers(choice: Dictionary) -> Array:
	var tiers: Variant = minigame_config(choice).get("tiers", [])
	return tiers if tiers is Array else []


## 成绩命中「min_score <= 成绩」的最高档；目录校验保证第 0 档为 0 分保底。
static func minigame_tier_index(choice: Dictionary, score: int) -> int:
	var tiers := minigame_tiers(choice)
	if tiers.is_empty():
		return -1
	var result := 0
	for index in tiers.size():
		if score >= int((tiers[index] as Dictionary).get("min_score", 0)):
			result = index
		else:
			break
	return result


static func minigame_tier(choice: Dictionary, score: int) -> Dictionary:
	var tiers := minigame_tiers(choice)
	var index := minigame_tier_index(choice, score)
	return (tiers[index] as Dictionary).duplicate(true) if index >= 0 else {}


## 顶档现金标称值；非顶档返回 0。
static func minigame_top_cash(choice: Dictionary) -> int:
	for tier: Variant in minigame_tiers(choice):
		if tier is Dictionary and tier.get("top") is Dictionary:
			return int((tier["top"] as Dictionary).get("cash", 0))
	return 0


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _whole(value: Variant) -> bool:
	return _number(value) and absf(float(value)) <= 2147483647.0 and floorf(float(value)) == float(value)
