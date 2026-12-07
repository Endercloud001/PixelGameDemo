class_name EconomyRules
extends RefCounted

## 阶段 2 实际启用的经济/刻度参数表（ADR-0003）。
##
## 数据只存绝对数值，不存任何随楼层变化的价格或奖励乘数；加载期由
## DataValidator 与本地不变量检查共同守门，失败直接 push_error 并返回空字典。

const PATH := "res://data/economy/economy_rules.json"
const VERSION := 1
const REQUIRED_FIELDS: Array[String] = [
	"version",
	"initial_health",
	"start_currency",
	"base_attack_damage",
	"node_income",
	"rest_heal_ratio",
	"last_stand_per_floor",
	"event_income_cap_per_floor",
	"event_income_cap_per_run",
	"discount_floor",
]
const NODE_INCOME_KEYS: Array[String] = ["combat", "elite", "boss"]


## 读取并严格校验经济规则 JSON；任何错误都 push_error 并返回空字典。
static func load_rules(path: String = PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("经济规则表不存在：%s" % path)
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("经济规则表不是 JSON 对象：%s" % path)
		return {}
	var errors := validate(data)
	for message in errors:
		push_error("%s：%s" % [path, message])
	return {} if not errors.is_empty() else data


## 纯逻辑校验，不读文件，供加载期与负例单测共用。
static func validate(data: Dictionary) -> Array[String]:
	var errors := DataValidator.validate_required_fields(data, REQUIRED_FIELDS, "economy")
	errors.append_array(DataValidator.validate_no_floor_multipliers(data, "economy"))
	if data.has("version") and int(data["version"]) != VERSION:
		errors.append("economy.version 必须是 %d" % VERSION)
	errors.append_array(DataValidator.validate_number(data, "initial_health", "economy", 1.0, false))
	errors.append_array(DataValidator.validate_number(data, "start_currency", "economy", 0.0))
	errors.append_array(DataValidator.validate_number(data, "base_attack_damage", "economy", 1.0, false))
	errors.append_array(DataValidator.validate_number(data, "rest_heal_ratio", "economy", 0.0, false))
	if data.has("rest_heal_ratio") and _is_number(data["rest_heal_ratio"]) \
			and float(data["rest_heal_ratio"]) > 1.0:
		errors.append("economy.rest_heal_ratio 必须 <= 1")
	errors.append_array(DataValidator.validate_number(data, "last_stand_per_floor", "economy", 1.0))
	errors.append_array(DataValidator.validate_number(
		data, "event_income_cap_per_floor", "economy", 0.0, false
	))
	errors.append_array(DataValidator.validate_number(
		data, "event_income_cap_per_run", "economy", 0.0, false
	))
	errors.append_array(DataValidator.validate_number(data, "discount_floor", "economy", 0.0, false))
	if data.has("discount_floor") and _is_number(data["discount_floor"]) \
			and float(data["discount_floor"]) > 1.0:
		errors.append("economy.discount_floor 必须 <= 1")
	if data.has("event_income_cap_per_floor") and data.has("event_income_cap_per_run") \
			and _is_number(data["event_income_cap_per_floor"]) \
			and _is_number(data["event_income_cap_per_run"]) \
			and float(data["event_income_cap_per_run"]) < float(data["event_income_cap_per_floor"]):
		errors.append("economy.event_income_cap_per_run 不能小于 event_income_cap_per_floor")
	errors.append_array(_validate_node_income(data.get("node_income")))
	return errors


static func _validate_node_income(value: Variant) -> Array[String]:
	var errors: Array[String] = []
	if not value is Dictionary:
		errors.append("economy.node_income 必须是对象")
		return errors
	for key in NODE_INCOME_KEYS:
		if not value.has(key):
			errors.append("economy.node_income 缺少字段 %s" % key)
			continue
		var income: Variant = value[key]
		if not (income is int or income is float) or float(income) <= 0.0:
			errors.append("economy.node_income.%s 必须是正数" % key)
	for key: Variant in value:
		if not NODE_INCOME_KEYS.has(str(key)):
			errors.append("economy.node_income 含未启用字段 %s" % str(key))
	return errors


static func _is_number(value: Variant) -> bool:
	return value is int or value is float
