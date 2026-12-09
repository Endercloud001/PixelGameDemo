extends GdUnitTestSuite

## JSON 加载期严格校验器与经济规则表测试：只通过公开校验/加载接口断言。
## 覆盖缺字段、重复 id、区间、楼层乘数、正负 kind、非法数值与权重。

const TEMP_ECONOMY_PATH := "user://test_economy_rules.json"
const TEMP_CATALOG_PATH := "user://test_validator_catalog.json"


func after_test() -> void:
	EconomyRules.reload_rules()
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
	assert_int(LongswordSlash.DEFAULT_DAMAGE).is_equal(EconomyRules.base_attack_damage())
	assert_int(Player.DEFAULT_MAX_HEALTH).is_equal(EconomyRules.initial_health())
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


func test_economy_version_must_be_integer_one() -> void:
	var data := _economy()
	data["version"] = 1.5
	assert_bool(_has_error(EconomyRules.validate(data), "version 必须是整数 1")).is_true()

	data["version"] = 1.0
	assert_bool(_has_error(EconomyRules.validate(data), "version")).is_false()

	data["version"] = "1"
	assert_bool(_has_error(EconomyRules.validate(data), "version 必须是整数 1")).is_true()


func test_runtime_consumes_reloaded_economy_rules() -> void:
	var data := _economy()
	data["initial_health"] = 42
	data["start_currency"] = 7
	data["base_attack_damage"] = 12
	data["node_income"] = {"combat": 5, "elite": 9, "boss": 3}
	data["rest_heal_ratio"] = 0.5
	data["last_stand_per_floor"] = 2
	data["discount_floor"] = 0.9
	_write(TEMP_ECONOMY_PATH, JSON.stringify(data))
	assert_dict(EconomyRules.reload_rules(TEMP_ECONOMY_PATH)).is_not_empty()

	var state := RunState.new(1)
	assert_int(state.health).is_equal(42)
	assert_int(state.currency).is_equal(7)
	assert_int(state.last_stand_charges).is_equal(2)
	assert_int(state.effective_max_health()).is_equal(42)
	assert_int(RunState.currency_reward_for_node_type(RouteGenerator.TYPE_COMBAT)).is_equal(5)
	assert_int(RunState.currency_reward_for_node_type(RouteGenerator.TYPE_ELITE)).is_equal(9)
	assert_int(RunState.currency_reward_for_node_type(RouteGenerator.TYPE_BOSS)).is_equal(3)
	assert_int(RunState.rest_heal_amount()).is_equal(21)
	# 折扣下限由变值经济表钳制：0.8 的赐福折扣被抬到 0.9，而不是回落到默认 0.5。
	assert_float(EconomyRules.discount_floor()).is_equal_approx(0.9, 0.0001)
	assert_float(ShopInventory.discount_multiplier([RunState.BENEDICTION_SHOP_DISCOUNT]))\
		.is_equal_approx(0.9, 0.0001)

	var player: Player = auto_free(load("res://scenes/actors/player.tscn").instantiate())
	add_child(player)
	assert_int(player.get_max_health()).is_equal(42)
	assert_int(player.get_attack_damage()).is_equal(12)
	assert_int(int(player.parameters.read("player.attack_damage"))).is_equal(12)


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
		_mark("unknown_weapon"), null, "entry", ContractDraft.KINDS
	), "kind 非法")).is_true()
	assert_bool(_has_error(DataValidator.validate_mark(_mark("general", "8%"), "entry.mark"), "amount 必须是非零数值")).is_true()
	assert_bool(_has_error(DataValidator.validate_mark_pair(
		_mark("longsword"), _mark("general"), "entry", ContractDraft.KINDS
	), "kind 不一致")).is_true()
	assert_bool(_has_error(DataValidator.validate_mark_pair(
		_mark("longsword"), null, "entry", ContractDraft.KINDS
	), "kind")).is_false()

	assert_str(DataValidator.entry_where({"id": "move_speed_common"}, "contracts", 0))\
		.is_equal("contracts[0](move_speed_common)")
	var unknown_effect := _mark()
	unknown_effect["effect"] = "player.unknown_stat"
	assert_bool(_has_error(DataValidator.validate_mark(
		unknown_effect, "entry.mark", ContractDraft.EFFECTS
	), "effect 未注册")).is_true()
	assert_bool(_has_error(DataValidator.validate_mark(
		_mark("general", 1.5), "entry.mark", ContractDraft.EFFECTS
	), "倍率落在")).is_true()
	assert_bool(_has_error(DataValidator.validate_mark(
		_mark("general", -1.5), "entry.mark", ContractDraft.EFFECTS
	), "倍率落在")).is_true()
	assert_array(DataValidator.validate_mark(
		_mark("general", 1.0), "entry.mark", ContractDraft.EFFECTS
	)).is_empty()
	assert_array(DataValidator.validate_mark(
		_mark("general", -1.0), "entry.mark", ContractDraft.EFFECTS
	)).is_empty()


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
