extends GdUnitTestSuite

## JSON 加载期严格校验器与经济规则表测试：只通过公开校验/加载接口断言。
## 覆盖缺字段、重复 id、区间、楼层乘数、正负 kind、非法数值与权重。

const TEMP_ECONOMY_PATH := "user://test_economy_rules.json"
const TEMP_CATALOG_PATH := "user://test_validator_catalog.json"


func after_test() -> void:
	for path in [TEMP_ECONOMY_PATH, TEMP_CATALOG_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _has_error(errors: Array, fragment: String) -> bool:
	for message: Variant in errors:
		if str(message).contains(fragment):
			return true
	return false


func _mark(kind: String = "general", amount: Variant = 0.1) -> Dictionary:
	return {"id": "mark", "kind": kind, "effect": "player.max_speed", "amount": amount}


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _economy() -> Dictionary:
	return EconomyRules.load_rules()


func test_real_economy_rules_load_and_match_runtime_constants() -> void:
	var rules := _economy()
	assert_dict(rules).is_not_empty()
	assert_array(EconomyRules.validate(rules)).is_empty()
	assert_int(int(rules["initial_health"])).is_equal(RunState.INITIAL_HEALTH)
	assert_int(int(rules["start_currency"])).is_equal(RunState.INITIAL_CURRENCY)
	assert_int(int(rules["base_attack_damage"])).is_equal(Player.DEFAULT_ATTACK_DAMAGE)
	assert_float(float(rules["rest_heal_ratio"])).is_equal_approx(RunState.REST_HEAL_RATIO, 0.0001)
	var income: Dictionary = rules["node_income"]
	assert_int(int(income["combat"])).is_equal(RunState.COMBAT_CURRENCY_REWARD)
	assert_int(int(income["elite"])).is_equal(RunState.ELITE_CURRENCY_REWARD)
	assert_int(int(income["boss"])).is_equal(RunState.BOSS_CURRENCY_REWARD)
	assert_int(int(rules["last_stand_per_floor"])).is_equal(1)
	assert_int(int(rules["event_income_cap_per_floor"])).is_equal(70)
	assert_int(int(rules["event_income_cap_per_run"])).is_equal(150)
	assert_float(float(rules["discount_floor"])).is_equal_approx(0.5, 0.0001)


func test_missing_required_economy_fields_are_rejected() -> void:
	for field in ["initial_health", "start_currency", "base_attack_damage", "node_income"]:
		var data := _economy()
		data.erase(field)
		assert_bool(_has_error(EconomyRules.validate(data), "缺少字段 " + field)).is_true()


func test_invalid_economy_values_are_rejected() -> void:
	var data := _economy()
	data["initial_health"] = 0
	assert_bool(_has_error(EconomyRules.validate(data), "initial_health 必须 >")).is_true()

	data = _economy()
	data["base_attack_damage"] = 0
	assert_bool(_has_error(EconomyRules.validate(data), "base_attack_damage 必须 >")).is_true()

	data = _economy()
	data["rest_heal_ratio"] = 1.5
	assert_bool(_has_error(EconomyRules.validate(data), "rest_heal_ratio 必须 <= 1")).is_true()

	data = _economy()
	data["node_income"]["combat"] = 0
	assert_bool(_has_error(EconomyRules.validate(data), "node_income.combat 必须是正数")).is_true()

	data = _economy()
	data["node_income"]["future"] = 3
	assert_bool(_has_error(EconomyRules.validate(data), "未启用字段 future")).is_true()

	data = _economy()
	data["event_income_cap_per_floor"] = 100
	data["event_income_cap_per_run"] = 50
	assert_bool(_has_error(EconomyRules.validate(data), "不能小于")).is_true()


func test_floor_related_price_or_reward_multipliers_are_rejected() -> void:
	var top_level := _economy()
	top_level["price_mult_by_floor"] = 1.2
	assert_bool(_has_error(EconomyRules.validate(top_level), "楼层相关价格/奖励乘数")).is_true()

	var nested := _economy()
	nested["node_income"]["reward_mult_by_floor"] = 1.5
	assert_bool(_has_error(EconomyRules.validate(nested), "楼层相关价格/奖励乘数")).is_true()

	# 合法的 floor_min/floor_max 区间与收入封顶字段不受楼层规则误伤。
	var legit := _economy()
	assert_bool(_has_error(EconomyRules.validate(legit), "楼层相关")).is_false()


func test_unique_ids_range_weight_and_mark_rules() -> void:
	var duplicated := [{"id": "a"}, {"id": "a"}]
	assert_bool(_has_error(DataValidator.validate_unique_ids(duplicated, "items"), "id 重复")).is_true()
	assert_bool(_has_error(DataValidator.validate_unique_ids([{"id": ""}], "items"), "id 必须是非空字符串")).is_true()

	assert_bool(_has_error(DataValidator.validate_range(
		{"price_min": 5, "price_max": 3}, "price_min", "price_max", "shop"
	), "不能大于")).is_true()
	assert_bool(_has_error(DataValidator.validate_range(
		{"floor_min": 2, "floor_max": 1}, "floor_min", "floor_max", "event"
	), "不能大于")).is_true()
	assert_bool(_has_error(DataValidator.validate_range(
		{"price_min": 1, "price_max": 3}, "price_min", "price_max", "shop"
	), "不能大于")).is_false()

	assert_bool(_has_error(DataValidator.validate_weight({"weight": 0}, "item"), "必须大于 0")).is_true()
	assert_bool(_has_error(DataValidator.validate_weight({"weight": -2}, "item"), "必须大于 0")).is_true()
	assert_bool(_has_error(DataValidator.validate_weight({"weight": 5}, "item"), "必须大于 0")).is_false()

	assert_bool(_has_error(DataValidator.validate_mark_pair(
		_mark("bow"), null, "entry", ContractDraft.KINDS
	), "kind 非法")).is_true()
	assert_bool(_has_error(DataValidator.validate_mark(_mark("general", "8%"), "entry.mark"), "amount 必须是非零数值")).is_true()
	assert_bool(_has_error(DataValidator.validate_mark_pair(
		_mark("sword"), _mark("general"), "entry", ContractDraft.KINDS
	), "kind 不一致")).is_true()
	assert_bool(_has_error(DataValidator.validate_mark_pair(
		_mark("sword"), null, "entry", ContractDraft.KINDS
	), "kind")).is_false()


func test_load_economy_returns_empty_for_missing_or_invalid_files() -> void:
	assert_dict(EconomyRules.load_rules("res://data/economy/does_not_exist.json")).is_empty()

	_write(TEMP_ECONOMY_PATH, "{not json")
	assert_dict(EconomyRules.load_rules(TEMP_ECONOMY_PATH)).is_empty()

	var invalid := _economy()
	invalid["initial_health"] = -1
	_write(TEMP_ECONOMY_PATH, JSON.stringify(invalid))
	assert_dict(EconomyRules.load_rules(TEMP_ECONOMY_PATH)).is_empty()

	_write(TEMP_ECONOMY_PATH, JSON.stringify(_economy()))
	assert_dict(EconomyRules.load_rules(TEMP_ECONOMY_PATH)).is_equal(_economy())


func test_contract_catalog_loader_rejects_floor_multiplier_fields() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ContractDraft.CATALOG_PATH))
	assert_bool(data.get("contracts") is Array).is_true()
	var contracts: Array = (data["contracts"] as Array).duplicate(true)
	contracts[0]["price_mult_by_floor"] = 1.3
	_write(TEMP_CATALOG_PATH, JSON.stringify({"version": 1, "contracts": contracts}))
	assert_array(ContractDraft.load_catalog(TEMP_CATALOG_PATH)).is_empty()
