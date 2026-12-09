class_name DataValidator
extends RefCounted

## JSON 数据表的加载期严格校验器（ADR-0003）。
##
## 只收集错误、不修改输入数据；调用方拿到错误列表后直接 push_error，不做静默修正。
## 供契约目录、经济规则以及后续商店/事件数据表复用。

## 任何与楼层相关的价格/奖励乘数字段都违反「绝对数值原则」，一律拒收。
const FLOOR_PRICE_OR_REWARD_PATTERN := \
		"floor.*(price|reward|mult|multiplier|rate|scale)|(price|reward|mult|multiplier|rate|scale).*floor"
## 允许出现的楼层区间字段；其余含 floor 的价格/奖励字段仍会被拒绝。
const FLOOR_RANGE_FIELDS: Array[String] = ["floor_min", "floor_max"]
const MAX_SCAN_DEPTH := 8
## 单条印记的 `1.0 + amount` 必须仍落在构筑总倍率封顶区间内。
const MIN_SAFE_MULTIPLIER := 0.0
const MAX_SAFE_MULTIPLIER := 2.0


## 非空字符串判定：类型正确且去掉空白后不为空。
static func is_non_empty_string(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


## 条目报错位置：`contracts[0]`，有非空 id 时扩展为 `contracts[0](move_speed_common)`。
static func entry_where(entry: Variant, table: String, index: int) -> String:
	var where := "%s[%d]" % [table, index]
	if entry is Dictionary:
		var id: Variant = entry.get("id")
		if is_non_empty_string(id):
			where += "(%s)" % str(id)
	return where


## 检查对象包含全部必填字段，缺失字段按 `where 缺少字段 名称` 报错。
static func validate_required_fields(
	entry: Dictionary, fields: Array, where: String
) -> Array[String]:
	var errors: Array[String] = []
	for field: Variant in fields:
		if not entry.has(field):
			errors.append("%s 缺少字段 %s" % [where, field])
	return errors


## 检查数组每项是非空对象且 id 非空、表内唯一。
## 返回的每条错误都带条目下标，便于直接定位 JSON 行。
static func validate_unique_ids(
	entries: Array, table: String, id_field: String = "id"
) -> Array[String]:
	var errors: Array[String] = []
	var seen := {}
	for index in entries.size():
		var entry: Variant = entries[index]
		if not entry is Dictionary:
			errors.append("%s[%d] 不是对象" % [table, index])
			continue
		var where := entry_where(entry, table, index)
		var id: Variant = entry.get(id_field)
		if not is_non_empty_string(id):
			errors.append("%s 的 %s 必须是非空字符串" % [where, id_field])
			continue
		if seen.has(id):
			errors.append("%s 的 id 重复：%s" % [where, id])
		else:
			seen[id] = true
	return errors


## 校验单个印记：必填字段、id/kind/effect/amount 合法性、已注册效果与安全倍率边界。
static func validate_mark(
	mark: Variant, where: String, valid_effects: Array = []
) -> Array[String]:
	var errors: Array[String] = []
	if not mark is Dictionary:
		errors.append("%s 必须是对象" % where)
		return errors
	errors.append_array(validate_required_fields(mark, ["id", "kind", "effect", "amount"], where))
	if mark.has("id") and not is_non_empty_string(mark["id"]):
		errors.append("%s.id 必须是非空字符串" % where)
	if mark.has("effect"):
		if not is_non_empty_string(mark["effect"]):
			errors.append("%s.effect 必须是非空字符串" % where)
		elif not valid_effects.is_empty() and not valid_effects.has(mark["effect"]):
			errors.append("%s.effect 未注册：%s" % [where, mark["effect"]])
	if mark.has("amount"):
		var amount: Variant = mark["amount"]
		if not (amount is float or amount is int) or is_zero_approx(float(amount)):
			errors.append("%s.amount 必须是非零数值" % where)
		elif not _is_safe_multiplier(float(amount)):
			errors.append("%s.amount 必须使单条倍率落在 [%s, %s] 内" % [
				where, str(MIN_SAFE_MULTIPLIER), str(MAX_SAFE_MULTIPLIER)
			])
	errors.append_array(validate_no_floor_multipliers(mark, where))
	return errors


## 校验同一契约的正面/负面印记：kind 必须一致；negative 允许为 null。
static func validate_mark_pair(
	mark: Variant,
	negative_mark: Variant,
	where: String,
	valid_kinds: Array,
	valid_effects: Array = []
) -> Array[String]:
	var errors: Array[String] = []
	if mark is Dictionary:
		var mark_kind: Variant = mark.get("kind")
		if mark.has("kind") and not (mark_kind is String and valid_kinds.has(mark_kind)):
			errors.append("%s.kind 非法：%s" % [where + ".mark", mark_kind])
	errors.append_array(validate_mark(mark, where + ".mark", valid_effects))
	if negative_mark != null:
		errors.append_array(validate_mark(negative_mark, where + ".negative_mark", valid_effects))
		if mark is Dictionary and negative_mark is Dictionary \
				and mark.get("kind") != negative_mark.get("kind"):
			errors.append("%s 的正负印记 kind 不一致" % where)
	return errors


static func _is_safe_multiplier(amount: float) -> bool:
	var multiplier := 1.0 + amount
	return multiplier >= MIN_SAFE_MULTIPLIER - 0.0001 \
			and multiplier <= MAX_SAFE_MULTIPLIER + 0.0001


## 区间字段必须存在、数值合法且 `min_field <= max_field`。
static func validate_range(
	entry: Dictionary, min_field: String, max_field: String, where: String
) -> Array[String]:
	var errors: Array[String] = []
	errors.append_array(validate_required_fields(entry, [min_field, max_field], where))
	for field in [min_field, max_field]:
		if entry.has(field) and not (entry[field] is int or entry[field] is float):
			errors.append("%s.%s 必须是数值" % [where, field])
	if entry.has(min_field) and entry.has(max_field) \
			and (entry[min_field] is int or entry[min_field] is float) \
			and (entry[max_field] is int or entry[max_field] is float) \
			and float(entry[min_field]) > float(entry[max_field]):
		errors.append("%s 的 %s 不能大于 %s" % [where, min_field, max_field])
	return errors


## 权重必须存在且严格大于 0。
static func validate_weight(entry: Dictionary, where: String) -> Array[String]:
	var errors: Array[String] = []
	errors.append_array(validate_required_fields(entry, ["weight"], where))
	if entry.has("weight"):
		var weight: Variant = entry["weight"]
		if not (weight is int or weight is float):
			errors.append("%s.weight 必须是数值" % where)
		elif float(weight) <= 0.0:
			errors.append("%s.weight 必须大于 0" % where)
	return errors


## 递归扫描任意 JSON 值，拒绝任何含 floor 的价格/奖励乘数字段。
static func validate_no_floor_multipliers(value: Variant, where: String, depth: int = 0) -> Array[String]:
	var errors: Array[String] = []
	if depth > MAX_SCAN_DEPTH:
		return errors
	if value is Dictionary:
		for key: Variant in value:
			if not (key is String):
				continue
			var key_text := str(key)
			if key_text in FLOOR_RANGE_FIELDS:
				continue
			if _is_forbidden_floor_field(key_text):
				errors.append("%s 含楼层相关价格/奖励乘数字段 %s" % [where, key_text])
				continue
			errors.append_array(validate_no_floor_multipliers(
				value[key], "%s.%s" % [where, key_text], depth + 1
			))
	elif value is Array:
		for index in value.size():
			errors.append_array(validate_no_floor_multipliers(
				value[index], "%s[%d]" % [where, index], depth + 1
			))
	return errors


## 数值必须是数字且满足 `>= min_value`（或 `> min_value`）。
static func validate_number(
	entry: Dictionary, field: String, where: String, min_value: float, allow_equal: bool = true
) -> Array[String]:
	var errors: Array[String] = []
	errors.append_array(validate_required_fields(entry, [field], where))
	if not entry.has(field):
		return errors
	var value: Variant = entry[field]
	if not (value is int or value is float):
		errors.append("%s.%s 必须是数值" % [where, field])
		return errors
	var number := float(value)
	if allow_equal and number < min_value:
		errors.append("%s.%s 必须 >= %s" % [where, field, str(min_value)])
	elif not allow_equal and number <= min_value:
		errors.append("%s.%s 必须 > %s" % [where, field, str(min_value)])
	return errors


static func _is_forbidden_floor_field(field: String) -> bool:
	var pattern := RegEx.create_from_string(FLOOR_PRICE_OR_REWARD_PATTERN)
	return pattern.search(field) != null


## 机制参数以名称约束单位。帧数、次数、范围和整数伤害均为正整数。
static func is_mechanic_parameter(key: String, value: Variant) -> bool:
	if not (value is int or value is float) or not is_finite(float(value)) or value <= 0:
		return false
	if key.ends_with("_ratio"):
		return value <= (2.0 if key == "heal_ratio" else 1.0)
	if key in ["charge_damage_scale", "unmarked_damage_scale", "direct_damage_scale"]:
		return value < 1.0
	if key == "marked_damage_scale":
		return value > 1.0 and value <= 3.0
	if key.ends_with("_scale"):
		return value <= 3.0
	if key.ends_with("_degrees"):
		return value <= 180.0
	return floorf(value) == value and value <= 3600
