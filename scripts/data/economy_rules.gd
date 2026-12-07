class_name EconomyRules
extends RefCounted

## 阶段 2 实际启用的经济/刻度参数表（ADR-0003）。
##
## 数据只存绝对数值，不存任何随楼层变化的价格或奖励乘数；加载期由
## DataValidator 与本地不变量检查共同守门，失败直接 push_error 并返回空字典。
## 运行期通过 rules()/typed getters 读取只读缓存；测试可用 reload_rules() 重载。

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
## 数据表缺省或校验失败时的安全回落；与当前 JSON 候选值保持一致。
const DEFAULTS := {
	"initial_health": 30,
	"start_currency": 99,
	"base_attack_damage": 10,
	"node_income": {"combat": 12, "elite": 28, "boss": 20},
	"rest_heal_ratio": 0.3,
	"last_stand_per_floor": 1,
}

static var _cached: Dictionary = {}
static var _cache_path := PATH
static var _cache_valid := false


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


## 运行期只读缓存：首次使用时加载 PATH，之后返回同一份数据。
static func rules() -> Dictionary:
	if not _cache_valid:
		_cached = load_rules(_cache_path)
		_cache_valid = not _cached.is_empty()
	return _cached


## 重载指定数据表并刷新缓存；测试用临时表验证运行期真实消费后需再调用 reload_rules() 复原。
static func reload_rules(path: String = PATH) -> Dictionary:
	_cache_path = path
	_cache_valid = false
	_cached = {}
	return rules()


static func initial_health() -> int:
	return maxi(1, int(_value("initial_health")))


static func start_currency() -> int:
	return maxi(0, int(_value("start_currency")))


static func base_attack_damage() -> int:
	return maxi(1, int(_value("base_attack_damage")))


static func rest_heal_ratio() -> float:
	return clampf(float(_value("rest_heal_ratio")), 0.0, 1.0)


## 每层可用的锁血保护次数；开局与进入新层时以此重置。
static func last_stand_per_floor() -> int:
	return maxi(0, int(_value("last_stand_per_floor")))


## 商店折扣叠加后的最低价格乘数，阶段 2 为 0.5。
static func discount_floor() -> float:
	return clampf(float(_value("discount_floor")), 0.0, 1.0)


## 按节点净收入 key（combat/elite/boss）读取绝对货币奖励。
static func node_income(key: String) -> int:
	var income: Variant = rules().get("node_income", DEFAULTS["node_income"])
	if not income is Dictionary:
		income = DEFAULTS["node_income"]
	var defaults: Dictionary = DEFAULTS["node_income"]
	return maxi(0, int(income.get(key, defaults.get(key, 0))))


static func _value(key: String) -> Variant:
	var table := rules()
	if table.has(key):
		return table[key]
	return DEFAULTS.get(key, 0)


## 纯逻辑校验，不读文件，供加载期与负例单测共用。
static func validate(data: Dictionary) -> Array[String]:
	var errors := DataValidator.validate_required_fields(data, REQUIRED_FIELDS, "economy")
	errors.append_array(DataValidator.validate_no_floor_multipliers(data, "economy"))
	if data.has("version"):
		var version: Variant = data["version"]
		# JSON 数字统一解析为 float：1 与 1.0 等价，1.5 必须拒绝。
		if not _is_number(version) or not is_equal_approx(float(version), float(VERSION)):
			errors.append("economy.version 必须是整数 %d" % VERSION)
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
