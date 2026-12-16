class_name ShopInventory
extends RefCounted

## 商店货架的确定性抽样与经济计算（纯逻辑，不碰场景树）。
##
## 抽样种子固定为 `hash("%d:shop:%d:%d:%d" % [seed, floor, node, refresh_count])`，
## 同一局、同一节点、同一次刷新永远得到同一货架；刷新时排除刷新前在售的条目 id，
## 并在契约抽样中优先避开已被当前正面印记同级或更高幅度覆盖的条目。

const SLOT_COUNT := 6
const CONTRACT_SLOTS := 3
const SUPPLEMENT_SLOTS := 2
const BENEDICTION_SLOT := 5
const CATEGORY_CONTRACT := "contract"
const CATEGORY_SUPPLEMENT := "supplement"
const CATEGORY_BENEDICTION := "benediction"

static var _contract_cache: Array = []


## 两份补给与最后的赐福槽始终保留，赐福全持时末槽为 null。
static func contract_count(snapshot: Dictionary) -> int:
	return CONTRACT_SLOTS + int(RunContent.unlocked(snapshot, 21))


static func slot_count(snapshot: Dictionary) -> int:
	return contract_count(snapshot) + SUPPLEMENT_SLOTS + 1


static func build_slots(
	seed_value: int,
	floor_index: int,
	node_index: int,
	refresh_count: int,
	owned_benedictions: Array,
	positive_marks: Array,
	excluded_ids: Array = [],
	weapon_id: String = ContractDraft.DEFAULT_WEAPON,
	snapshot: Dictionary = {},
) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:shop:%d:%d:%d" % [seed_value, floor_index, node_index, refresh_count])
	var discount := discount_multiplier(owned_benedictions)
	var slots: Array = []
	var catalog := _contracts().filter(func(contract: Dictionary) -> bool:
		return ContractDraft.in_pool(contract, weapon_id, snapshot)
	)
	for contract: Variant in _pick_contracts(catalog, positive_marks, excluded_ids, rng, contract_count(snapshot)):
		slots.append(_contract_slot(contract, rng, discount))
	for supplement: Variant in _pick_weighted_unique(
		ShopItems.supplement_pool(), excluded_ids, rng, SUPPLEMENT_SLOTS
	):
		slots.append(_item_slot(supplement, CATEGORY_SUPPLEMENT, rng, discount))
	var available_benedictions: Array = []
	for entry: Variant in ShopItems.benediction_pool():
		if not entry is Dictionary:
			continue
		var item_id := str(entry.get("id", ""))
		if owned_benedictions.has(item_id) or excluded_ids.has(item_id):
			continue
		available_benedictions.append(entry)
	var benediction: Variant = _pick_weighted(available_benedictions, rng)
	slots.append(_item_slot(benediction, CATEGORY_BENEDICTION, rng, discount))
	return slots


static func _contracts() -> Array:
	if _contract_cache.is_empty():
		_contract_cache = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	return _contract_cache


## 清空契约目录缓存；测试替换临时目录后调用。
static func clear_catalog_cache() -> void:
	_contract_cache = []


static func discount_multiplier(owned_benedictions: Array) -> float:
	var multiplier := 1.0
	for entry: Variant in owned_benedictions:
		var effect := ShopItems.benediction_effect(str(entry))
		if str(effect.get("type", "")) == "shop_discount":
			multiplier *= float(effect.get("amount", 1.0))
	return clampf(multiplier, EconomyRules.discount_floor(), 1.0)


## 按赐福效果类型汇总数值；未持有或未注册时返回 0。
static func benediction_total(owned_benedictions: Array, effect_type: String) -> float:
	var total := 0.0
	for entry: Variant in owned_benedictions:
		var effect := ShopItems.benediction_effect(str(entry))
		if str(effect.get("type", "")) == effect_type:
			total += float(effect.get("amount", 0.0))
	return total


## 当前正面印记是否已用同级或更高幅度覆盖候选契约的正面印记。
static func contract_is_value_unchanged(contract: Variant, positive_marks: Array) -> bool:
	if not contract is Dictionary:
		return false
	var mark: Variant = contract.get("mark")
	if not mark is Dictionary:
		return false
	var mark_id := str(mark.get("id", ""))
	var amount := absf(float(mark.get("amount", 0.0)))
	for entry: Variant in positive_marks:
		if not entry is Dictionary:
			continue
		if str(entry.get("id", "")) != mark_id:
			continue
		if absf(float(entry.get("amount", 0.0))) >= amount - 0.0001:
			return true
	return false


## 候选契约价格：区间取整后乘折扣，最终不低于 1 G。
static func discounted_price(raw_price: int, discount: float) -> int:
	return maxi(1, roundi(float(raw_price) * clampf(discount, 0.0, 1.0)))


static func _pick_contracts(
	catalog: Array,
	positive_marks: Array,
	excluded_ids: Array,
	rng: RandomNumberGenerator,
	count: int
) -> Array:
	var valid: Array = []
	var covered: Array = []
	for entry: Variant in catalog:
		if not entry is Dictionary:
			continue
		var contract_id := str(entry.get("id", ""))
		if contract_id.is_empty() or excluded_ids.has(contract_id):
			continue
		if contract_is_value_unchanged(entry, positive_marks):
			covered.append(entry)
		else:
			valid.append(entry)
	var picked: Array = []
	while picked.size() < count and not valid.is_empty():
		_take_random(valid, rng, picked)
	while picked.size() < count and not covered.is_empty():
		_take_random(covered, rng, picked)
	# 合格池与覆盖池都不足时，从剩余目录补齐（保证货架仍有 3 格）。
	if picked.size() < count:
		for entry: Variant in catalog:
			if picked.size() >= count:
				break
			if not entry is Dictionary or excluded_ids.has(str(entry.get("id", ""))):
				continue
			if picked.has(entry):
				continue
			picked.append(entry)
	return picked


static func _take_random(pool: Array, rng: RandomNumberGenerator, picked: Array) -> Variant:
	var index := rng.randi_range(0, pool.size() - 1)
	var entry: Variant = pool.pop_at(index)
	picked.append(entry)
	return entry


static func _pick_weighted_unique(
	pool: Array, excluded_ids: Array, rng: RandomNumberGenerator, count: int
) -> Array:
	var remaining: Array = []
	for entry: Variant in pool:
		if not entry is Dictionary:
			continue
		if excluded_ids.has(str(entry.get("id", ""))):
			continue
		remaining.append(entry)
	var picked: Array = []
	while picked.size() < count and not remaining.is_empty():
		var chosen: Variant = _pick_weighted(remaining, rng)
		if chosen == null:
			break
		picked.append(chosen)
		remaining.erase(chosen)
	return picked


static func _pick_weighted(pool: Array, rng: RandomNumberGenerator) -> Variant:
	if pool.is_empty():
		return null
	var total := 0.0
	for entry: Variant in pool:
		if entry is Dictionary:
			total += maxf(float(entry.get("weight", 0.0)), 0.0)
	if total <= 0.0:
		return pool[0]
	var roll := rng.randf() * total
	for entry: Variant in pool:
		if not entry is Dictionary:
			continue
		roll -= maxf(float(entry.get("weight", 0.0)), 0.0)
		if roll <= 0.0:
			return entry
	return pool[-1]


static func _contract_slot(
	contract: Variant, rng: RandomNumberGenerator, discount: float
) -> Dictionary:
	var base_price := rng.randi_range(
		ShopRules.contract_price_min(), ShopRules.contract_price_max()
	)
	return {
		"category": CATEGORY_CONTRACT,
		"item_id": str((contract as Dictionary).get("id", "")),
		"base_price": base_price,
		"price": discounted_price(base_price, discount),
		"sold": false,
		"contract": (contract as Dictionary).duplicate(true),
	}


static func _item_slot(
	item: Variant, category: String, rng: RandomNumberGenerator, discount: float
) -> Variant:
	if not item is Dictionary:
		return null
	# 单品自己的价格区间；加载期已校验其必填且落在 ShopRules 全局区间内。
	var min_price := int((item as Dictionary).get("price_min", 0))
	var max_price := int((item as Dictionary).get("price_max", min_price))
	var base_price := rng.randi_range(min_price, maxi(min_price, max_price))
	return {
		"category": category,
		"item_id": str((item as Dictionary).get("id", "")),
		"base_price": base_price,
		"price": discounted_price(base_price, discount),
		"sold": false,
		"item": (item as Dictionary).duplicate(true),
	}
