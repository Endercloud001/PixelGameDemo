class_name ShopRules
extends RefCounted

## 商店规则表（ADR-0003）：只存绝对数值，不接受任何随楼层变化的价格乘数。
##
## 加载期由 DataValidator 与本地不变量检查共同守门；失败直接 push_error 并返回空字典。
## 运行期通过 rules()/typed getters 读取只读缓存，测试用 reload_rules() 重载。

const PATH := "res://data/economy/shop_rules.json"
const VERSION := 1
const REQUIRED_FIELDS: Array[String] = [
	"version",
	"contract_price_min",
	"contract_price_max",
	"supplement_price_min",
	"supplement_price_max",
	"benediction_price_min",
	"benediction_price_max",
	"purify_base",
	"purify_step",
	"purify_cap",
	"purify_max_per_shop",
	"refresh_cost",
	"refresh_max_per_shop",
]
const ALLOWED_FIELDS: Array[String] = REQUIRED_FIELDS
const PRICE_RANGES := [
	["contract_price_min", "contract_price_max"],
	["supplement_price_min", "supplement_price_max"],
	["benediction_price_min", "benediction_price_max"],
]
const DEFAULTS := {
	"contract_price_min": 45,
	"contract_price_max": 65,
	"supplement_price_min": 20,
	"supplement_price_max": 35,
	"benediction_price_min": 80,
	"benediction_price_max": 99,
	"purify_base": 25,
	"purify_step": 25,
	"purify_cap": 100,
	"purify_max_per_shop": 1,
	"refresh_cost": 15,
	"refresh_max_per_shop": 1,
}

static var _cached: Dictionary = {}
static var _cache_path := PATH
static var _cache_valid := false


## 读取并严格校验商店规则 JSON；任何错误都 push_error 并返回空字典。
static func load_rules(path: String = PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("商店规则表不存在：%s" % path)
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("商店规则表不是 JSON 对象：%s" % path)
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


static func contract_price_min() -> int:
	return maxi(0, int(_value("contract_price_min")))


static func contract_price_max() -> int:
	return maxi(contract_price_min(), int(_value("contract_price_max")))


static func supplement_price_min() -> int:
	return maxi(0, int(_value("supplement_price_min")))


static func supplement_price_max() -> int:
	return maxi(supplement_price_min(), int(_value("supplement_price_max")))


static func benediction_price_min() -> int:
	return maxi(0, int(_value("benediction_price_min")))


static func benediction_price_max() -> int:
	return maxi(benediction_price_min(), int(_value("benediction_price_max")))


static func purify_base() -> int:
	return maxi(0, int(_value("purify_base")))


static func purify_step() -> int:
	return maxi(0, int(_value("purify_step")))


static func purify_cap() -> int:
	return maxi(purify_base(), int(_value("purify_cap")))


static func purify_max_per_shop() -> int:
	return maxi(0, int(_value("purify_max_per_shop")))


static func refresh_cost() -> int:
	return maxi(0, int(_value("refresh_cost")))


static func refresh_max_per_shop() -> int:
	return maxi(0, int(_value("refresh_max_per_shop")))


static func _value(key: String) -> Variant:
	var table := rules()
	if table.has(key):
		return table[key]
	return DEFAULTS.get(key, 0)


## 纯逻辑校验，不读文件，供加载期与负例单测共用。
static func validate(data: Dictionary) -> Array[String]:
	var errors := DataValidator.validate_required_fields(data, REQUIRED_FIELDS, "shop_rules")
	errors.append_array(DataValidator.validate_no_floor_multipliers(data, "shop_rules"))
	if data.has("version"):
		var version: Variant = data["version"]
		if not _is_number(version) or not is_equal_approx(float(version), float(VERSION)):
			errors.append("shop_rules.version 必须是整数 %d" % VERSION)
	for key: Variant in data:
		if not ALLOWED_FIELDS.has(str(key)):
			errors.append("shop_rules 含未启用字段 %s" % str(key))
	for pair: Array in PRICE_RANGES:
		errors.append_array(DataValidator.validate_range(data, pair[0], pair[1], "shop_rules"))
	for field in [
		"contract_price_min", "contract_price_max",
		"supplement_price_min", "supplement_price_max",
		"benediction_price_min", "benediction_price_max",
		"purify_base", "purify_step", "purify_cap",
		"purify_max_per_shop", "refresh_cost", "refresh_max_per_shop",
	]:
		errors.append_array(DataValidator.validate_number(data, field, "shop_rules", 0.0))
	if data.has("purify_cap") and data.has("purify_base") and _is_number(data["purify_cap"]) \
			and _is_number(data["purify_base"]) and float(data["purify_cap"]) < float(data["purify_base"]):
		errors.append("shop_rules.purify_cap 不能小于 purify_base")
	if data.has("refresh_cost") and _is_number(data["refresh_cost"]) \
			and float(data["refresh_cost"]) <= 0.0:
		errors.append("shop_rules.refresh_cost 必须 > 0")
	if data.has("purify_max_per_shop") and _is_number(data["purify_max_per_shop"]) \
			and float(data["purify_max_per_shop"]) < 1.0:
		errors.append("shop_rules.purify_max_per_shop 必须 >= 1")
	if data.has("refresh_max_per_shop") and _is_number(data["refresh_max_per_shop"]) \
			and float(data["refresh_max_per_shop"]) < 1.0:
		errors.append("shop_rules.refresh_max_per_shop 必须 >= 1")
	# 限购次数是整数语义；JSON 的 1 会解析为 1.0，需接受 1.0、拒绝 1.5。
	for field in ["purify_max_per_shop", "refresh_max_per_shop"]:
		if data.has(field) and _is_number(data[field]) and not _is_integer_number(data[field]):
			errors.append("shop_rules.%s 必须是整数" % field)
	return errors


static func _is_integer_number(value: Variant) -> bool:
	return _is_number(value) and is_equal_approx(float(value), float(roundi(float(value))))


static func _is_number(value: Variant) -> bool:
	return value is int or value is float
