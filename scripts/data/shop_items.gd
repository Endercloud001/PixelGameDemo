class_name ShopItems
extends RefCounted

## 商店商品数据表：补给物与赐福池（ADR-0003）。
##
## 两类商品共用编号空间，加载期严格校验结构与唯一性、价格区间、权重、
## 效果类型、补给物生命周期，以及「赐福不含负面印记」的硬不变量。

const PATH := "res://data/economy/shop_items.json"
const VERSION := 1
const REQUIRED_FIELDS: Array[String] = ["version", "supplements", "benedictions"]
const ALLOWED_TOP_FIELDS: Array[String] = REQUIRED_FIELDS
const ITEM_FIELDS: Array[String] = ["id", "name", "desc", "price_min", "price_max", "weight", "effect"]
const SUPPLEMENT_EFFECTS: Array[String] = [
	"heal",
	"next_attack_damage",
	"next_crit_chance",
	"floor_damage_reduction",
]
const BENEDICTION_EFFECTS: Array[String] = [
	"desperate_power",
	"rest_any",
	"shop_discount",
	"battle_bounty",
	"opening_guard",
]
const SUPPLEMENT_SCOPES: Array[String] = ["instant", "next_battle", "current_floor"]

static var _cached: Dictionary = {}
static var _cache_path := PATH
static var _cache_valid := false


## 读取并严格校验商品 JSON；任何错误都 push_error 并返回空字典。
static func load_items(path: String = PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("商店商品表不存在：%s" % path)
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("商店商品表不是 JSON 对象：%s" % path)
		return {}
	var errors := validate(data)
	for message in errors:
		push_error("%s：%s" % [path, message])
	return {} if not errors.is_empty() else data


static func items() -> Dictionary:
	if not _cache_valid:
		_cached = load_items(_cache_path)
		_cache_valid = not _cached.is_empty()
	return _cached


static func reload_items(path: String = PATH) -> Dictionary:
	_cache_path = path
	_cache_valid = false
	_cached = {}
	return items()


static func supplement_pool() -> Array:
	var pool: Variant = items().get("supplements", [])
	return pool if pool is Array else []


static func benediction_pool() -> Array:
	var pool: Variant = items().get("benedictions", [])
	return pool if pool is Array else []


static func benediction_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry: Variant in benediction_pool():
		if entry is Dictionary:
			ids.append(str(entry.get("id", "")))
	return ids


static func find_supplement(item_id: String) -> Dictionary:
	for entry: Variant in supplement_pool():
		if entry is Dictionary and str(entry.get("id", "")) == item_id:
			return entry
	return {}


static func find_benediction(item_id: String) -> Dictionary:
	for entry: Variant in benediction_pool():
		if entry is Dictionary and str(entry.get("id", "")) == item_id:
			return entry
	return {}


## 按赐福 id 取效果字典；未注册时返回空字典。
static func benediction_effect(benediction_id: String) -> Dictionary:
	var entry := find_benediction(benediction_id)
	var effect: Variant = entry.get("effect")
	return effect if effect is Dictionary else {}


## 纯逻辑校验，不读文件，供加载期与负例单测共用。
static func validate(data: Dictionary) -> Array[String]:
	var errors := DataValidator.validate_required_fields(data, REQUIRED_FIELDS, "shop_items")
	errors.append_array(DataValidator.validate_no_floor_multipliers(data, "shop_items"))
	if data.has("version"):
		var version: Variant = data["version"]
		if not _is_number(version) or not is_equal_approx(float(version), float(VERSION)):
			errors.append("shop_items.version 必须是整数 %d" % VERSION)
	for key: Variant in data:
		if not ALLOWED_TOP_FIELDS.has(str(key)):
			errors.append("shop_items 含未启用字段 %s" % str(key))
	var supplements: Variant = data.get("supplements", [])
	var benedictions: Variant = data.get("benedictions", [])
	if not supplements is Array:
		errors.append("shop_items.supplements 必须是数组")
		supplements = []
	if not benedictions is Array:
		errors.append("shop_items.benedictions 必须是数组")
		benedictions = []
	errors.append_array(DataValidator.validate_unique_ids(supplements, "supplements"))
	errors.append_array(DataValidator.validate_unique_ids(benedictions, "benedictions"))
	errors.append_array(_validate_cross_ids(supplements, benedictions))
	for index in supplements.size():
		errors.append_array(_validate_item(
			supplements[index], "supplements", index, SUPPLEMENT_EFFECTS, true
		))
	for index in benedictions.size():
		errors.append_array(_validate_item(
			benedictions[index], "benedictions", index, BENEDICTION_EFFECTS, false
		))
	if supplements.is_empty():
		errors.append("shop_items.supplements 不能为空")
	if benedictions.is_empty():
		errors.append("shop_items.benedictions 不能为空")
	return errors


static func _validate_cross_ids(supplements: Array, benedictions: Array) -> Array[String]:
	var errors: Array[String] = []
	var seen := {}
	for pair: Array in [["supplements", supplements], ["benedictions", benedictions]]:
		var table: String = pair[0]
		for index in (pair[1] as Array).size():
			var entry: Variant = (pair[1] as Array)[index]
			if not entry is Dictionary:
				continue
			var item_id := str(entry.get("id", ""))
			if item_id.is_empty():
				continue
			if seen.has(item_id):
				errors.append("%s[%d](%s) 的 id 与 %s 重复" % [
					table, index, item_id, seen[item_id]
				])
			else:
				seen[item_id] = table
	return errors


static func validate_slot_item(item: Dictionary, is_supplement: bool) -> bool:
	var effects := SUPPLEMENT_EFFECTS if is_supplement else BENEDICTION_EFFECTS
	return _validate_item(item, "shop_state.slots", 0, effects, is_supplement).is_empty()


static func _validate_item(
	entry: Variant,
	table: String,
	index: int,
	valid_effects: Array,
	is_supplement: bool
) -> Array[String]:
	var where := DataValidator.entry_where(entry, table, index)
	var errors: Array[String] = []
	if not entry is Dictionary:
		return errors
	var item: Dictionary = entry
	errors.append_array(DataValidator.validate_required_fields(item, ITEM_FIELDS, where))
	for key: Variant in item:
		if not ITEM_FIELDS.has(str(key)):
			errors.append("%s 含未启用字段 %s" % [where, str(key)])
	for field in ["name", "desc"]:
		if item.has(field) and not DataValidator.is_non_empty_string(item[field]):
			errors.append("%s.%s 必须是非空字符串" % [where, field])
	errors.append_array(DataValidator.validate_range(item, "price_min", "price_max", where))
	errors.append_array(DataValidator.validate_weight(item, where))
	errors.append_array(_validate_price_bounds(item, where, is_supplement))
	var effect: Variant = item.get("effect")
	if not effect is Dictionary:
		errors.append("%s.effect 必须是对象" % where)
		return errors
	errors.append_array(_validate_effect(effect, where, valid_effects, is_supplement))
	if not is_supplement:
		# 赐福必须是纯正面机制：出现任何负面印记字段都直接拒绝。
		if item.has("negative_mark"):
			errors.append("%s 赐福不得包含负面印记 negative_mark" % where)
		if item.has("mark"):
			errors.append("%s 赐福不得包含契约印记 mark" % where)
		if str(item.get("polarity", "positive")) == "negative":
			errors.append("%s 赐福不得标记为负面" % where)
		if item.has("negative_marks"):
			errors.append("%s 赐福不得包含负面印记 negative_marks" % where)
	return errors


## 单品价格必须是正整数，且落在 ShopRules 对应类别的全局绝对区间内。
static func _validate_price_bounds(
	item: Dictionary, where: String, is_supplement: bool
) -> Array[String]:
	var errors: Array[String] = []
	var price_min: Variant = item.get("price_min")
	var price_max: Variant = item.get("price_max")
	if _is_number(price_min) and float(price_min) < 1.0:
		errors.append("%s.price_min 必须 >= 1" % where)
	var global_min := (
		ShopRules.supplement_price_min() if is_supplement else ShopRules.benediction_price_min()
	)
	var global_max := (
		ShopRules.supplement_price_max() if is_supplement else ShopRules.benediction_price_max()
	)
	if _is_number(price_min) and float(price_min) < float(global_min):
		errors.append("%s.price_min 不能低于全局下限 %d" % [where, global_min])
	if _is_number(price_max) and float(price_max) > float(global_max):
		errors.append("%s.price_max 不能高于全局上限 %d" % [where, global_max])
	return errors


static func _validate_effect(
	effect: Dictionary, where: String, valid_effects: Array, is_supplement: bool
) -> Array[String]:
	var errors: Array[String] = []
	var required_effect_fields: Array = ["type", "amount"] if is_supplement else ["type"]
	errors.append_array(DataValidator.validate_required_fields(
		effect, required_effect_fields, where + ".effect"
	))
	for key: Variant in effect:
		if not ["type", "amount", "scope"].has(str(key)):
			errors.append("%s.effect 含未启用字段 %s" % [where, str(key)])
	var effect_type := str(effect.get("type", ""))
	if not valid_effects.has(effect_type):
		errors.append("%s.effect.type 未注册：%s" % [where, effect_type])
	if effect.has("amount"):
		if not _is_number(effect["amount"]):
			errors.append("%s.effect.amount 必须是数值" % where)
		elif effect_type == "shop_discount":
			if float(effect["amount"]) <= 0.0 or float(effect["amount"]) > 1.0:
				errors.append("%s.effect.amount 折扣乘数必须落在 (0, 1]" % where)
		elif float(effect["amount"]) < 0.0:
			errors.append("%s.effect.amount 不能为负" % where)
	if is_supplement:
		errors.append_array(DataValidator.validate_required_fields(
			effect, ["scope"], where + ".effect"
		))
		var scope := str(effect.get("scope", ""))
		if not SUPPLEMENT_SCOPES.has(scope):
			errors.append("%s.effect.scope 非法：%s" % [where, scope])
		if effect_type == "heal" and scope != "instant":
			errors.append("%s 即时回血补给必须使用 instant 生命周期" % where)
		if effect_type != "heal" and scope == "instant":
			errors.append("%s 非回血补给不能使用 instant 生命周期" % where)
		if effect_type == "heal" and effect.has("amount") and _is_number(effect["amount"]) \
				and float(effect["amount"]) <= 0.0:
			errors.append("%s 回血量必须 > 0" % where)
	else:
		if effect.has("scope"):
			errors.append("%s.effect 赐福不使用 scope 生命周期" % where)
		if effect_type != "rest_any" and effect.has("amount") and _is_number(effect["amount"]) \
				and float(effect["amount"]) <= 0.0:
			errors.append("%s.effect.amount 必须 > 0" % where)
	return errors


static func _is_number(value: Variant) -> bool:
	return value is int or value is float
