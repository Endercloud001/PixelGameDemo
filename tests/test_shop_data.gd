extends GdUnitTestSuite

## 商店数据表与加载期严格校验（ADR-0003）。
##
## 覆盖真实 shop_rules.json / shop_items.json 的字段、区间、唯一性、绝对数值、
## 赐福无负面印记与非法数据拒收；不依赖场景树。

const TEMP_SHOP_RULES := "user://test_shop_rules.json"
const TEMP_SHOP_ITEMS := "user://test_shop_items.json"


func after_test() -> void:
	ShopRules.reload_rules()
	ShopItems.reload_items()
	for path in [TEMP_SHOP_RULES, TEMP_SHOP_ITEMS]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _has_error(errors: Array, fragment: String) -> bool:
	for message: Variant in errors:
		if str(message).contains(fragment):
			return true
	return false


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _rules() -> Dictionary:
	return ShopRules.load_rules()


func _items() -> Dictionary:
	return ShopItems.load_items()


func test_real_shop_rules_load_and_match_the_stage_two_spec() -> void:
	var rules := _rules()
	assert_dict(rules).is_not_empty()
	assert_array(ShopRules.validate(rules)).is_empty()
	assert_int(ShopRules.contract_price_min()).is_equal(45)
	assert_int(ShopRules.contract_price_max()).is_equal(65)
	assert_int(ShopRules.supplement_price_min()).is_equal(20)
	assert_int(ShopRules.supplement_price_max()).is_equal(35)
	assert_int(ShopRules.benediction_price_min()).is_equal(80)
	assert_int(ShopRules.benediction_price_max()).is_equal(99)
	assert_int(ShopRules.purify_base()).is_equal(25)
	assert_int(ShopRules.purify_step()).is_equal(25)
	assert_int(ShopRules.purify_cap()).is_equal(100)
	assert_int(ShopRules.purify_max_per_shop()).is_equal(1)
	assert_int(ShopRules.refresh_cost()).is_equal(15)
	assert_int(ShopRules.refresh_max_per_shop()).is_equal(1)
	assert_int(RunState.purify_price(0)).is_equal(25)
	assert_int(RunState.purify_price(1)).is_equal(50)
	assert_int(RunState.purify_price(2)).is_equal(75)
	assert_int(RunState.purify_price(3)).is_equal(100)
	assert_int(RunState.purify_price(9)).is_equal(100)


func test_runtime_consumes_reloaded_shop_rules() -> void:
	var data := _rules()
	data["contract_price_min"] = 30
	data["contract_price_max"] = 40
	data["supplement_price_min"] = 12
	data["supplement_price_max"] = 18
	data["benediction_price_min"] = 45
	data["benediction_price_max"] = 55
	data["purify_base"] = 11
	data["purify_step"] = 7
	data["purify_cap"] = 30
	data["purify_max_per_shop"] = 2
	data["refresh_cost"] = 3
	data["refresh_max_per_shop"] = 2
	_write(TEMP_SHOP_RULES, JSON.stringify(data))
	assert_dict(ShopRules.reload_rules(TEMP_SHOP_RULES)).is_not_empty()

	assert_int(ShopRules.contract_price_min()).is_equal(30)
	assert_int(ShopRules.contract_price_max()).is_equal(40)
	assert_int(ShopRules.refresh_cost()).is_equal(3)
	assert_int(ShopRules.refresh_max_per_shop()).is_equal(2)
	assert_int(RunState.purify_price(0)).is_equal(11)
	assert_int(RunState.purify_price(1)).is_equal(18)
	assert_int(RunState.purify_price(9)).is_equal(30)

	# 真实运行态：种子 11 第 1 层 (0, 3) 为商店，货架与刷新都读取变值规则。
	var state := RunState.from_snapshot({
		"seed_value": 11,
		"floor_index": 0,
		"node_index": 3,
		"current_node_type": RouteGenerator.TYPE_SHOP,
		"health": 30,
		"currency": 200,
	})
	assert_bool(state.begin_node_option()).is_true()
	var contract_slots := state.shop_slots().slice(0, ShopInventory.CONTRACT_SLOTS)
	assert_int(contract_slots.size()).is_equal(ShopInventory.CONTRACT_SLOTS)
	for slot: Dictionary in contract_slots:
		assert_int(int(slot["base_price"])).is_between(30, 40)
	assert_int(state.current_shop_purify_price()).is_equal(11)

	assert_bool(state.shop_can_refresh()).is_true()
	assert_bool(state.commit_shop_refresh()).is_true()
	assert_int(state.currency).is_equal(197)
	assert_int(state.shop_refresh_count()).is_equal(1)
	assert_bool(state.shop_can_refresh()).is_true()
	assert_bool(state.commit_shop_refresh()).is_true()
	assert_int(state.currency).is_equal(194)
	assert_int(state.shop_refresh_count()).is_equal(2)
	# refresh_max_per_shop=2 生效：第三次刷新被拒绝且不改动状态。
	assert_bool(state.shop_can_refresh()).is_false()
	assert_bool(state.commit_shop_refresh()).is_false()
	assert_int(state.currency).is_equal(194)
	assert_int(state.shop_refresh_count()).is_equal(2)


func test_shop_rules_reject_missing_ranges_floor_multipliers_and_unknown_fields() -> void:
	var missing := _rules()
	missing.erase("refresh_cost")
	assert_bool(_has_error(ShopRules.validate(missing), "缺少字段 refresh_cost")).is_true()

	var inverted := _rules()
	inverted["contract_price_min"] = 70
	assert_bool(_has_error(ShopRules.validate(inverted), "不能大于")).is_true()

	var floor_multiplier := _rules()
	floor_multiplier["price_mult_by_floor"] = 1.2
	assert_bool(_has_error(ShopRules.validate(floor_multiplier), "楼层相关价格/奖励乘数")).is_true()

	var unknown := _rules()
	unknown["future_slot"] = 3
	assert_bool(_has_error(ShopRules.validate(unknown), "未启用字段 future_slot")).is_true()

	var bad_cost := _rules()
	bad_cost["refresh_cost"] = 0
	assert_bool(_has_error(ShopRules.validate(bad_cost), "refresh_cost 必须 > 0")).is_true()

	var bad_cap := _rules()
	bad_cap["purify_base"] = 120
	bad_cap["purify_cap"] = 100
	assert_bool(_has_error(ShopRules.validate(bad_cap), "purify_cap 不能小于")).is_true()

	var fractional_purify := _rules()
	fractional_purify["purify_max_per_shop"] = 1.5
	assert_bool(_has_error(ShopRules.validate(fractional_purify), "purify_max_per_shop 必须是整数"))\
		.is_true()
	var fractional_refresh := _rules()
	fractional_refresh["refresh_max_per_shop"] = 1.5
	assert_bool(_has_error(ShopRules.validate(fractional_refresh), "refresh_max_per_shop 必须是整数"))\
		.is_true()
	var whole_float := _rules()
	whole_float["purify_max_per_shop"] = 1.0
	whole_float["refresh_max_per_shop"] = 1.0
	assert_bool(_has_error(ShopRules.validate(whole_float), "必须是整数")).is_false()


func test_real_shop_items_load_with_required_pools_and_positive_benedictions() -> void:
	var items := _items()
	assert_dict(items).is_not_empty()
	assert_array(ShopItems.validate(items)).is_empty()
	assert_int(ShopItems.supplement_pool().size()).is_greater_equal(5)
	assert_int(ShopItems.benediction_pool().size()).is_greater_equal(5)
	var benediction_ids := ShopItems.benediction_ids()
	for required in [
		RunState.BENEDICTION_DESPERATE_POWER,
		RunState.BENEDICTION_REST_ANY,
		RunState.BENEDICTION_SHOP_DISCOUNT,
		RunState.BENEDICTION_BATTLE_BOUNTY,
		RunState.BENEDICTION_OPENING_SURGE,
	]:
		assert_bool(benediction_ids.has(required)).override_failure_message(
			"赐福池缺少 " + required
		).is_true()
	for entry: Dictionary in ShopItems.benediction_pool():
		assert_bool(entry.has("negative_mark")).is_false()
		var effect: Dictionary = entry["effect"]
		assert_str(str(effect.get("type", ""))).is_not_empty()
	var rest_any := ShopItems.find_benediction(RunState.BENEDICTION_REST_ANY)
	assert_bool(rest_any.is_empty()).is_false()
	assert_bool((rest_any["effect"] as Dictionary).has("amount")).is_false()
	assert_float(ShopInventory.discount_multiplier([RunState.BENEDICTION_SHOP_DISCOUNT]))\
		.is_equal_approx(0.8, 0.0001)


func test_shop_items_reject_duplicate_ids_bad_ranges_weights_and_negative_benedictions() -> void:
	var duplicated := _items()
	duplicated["supplements"].append((duplicated["supplements"][0] as Dictionary).duplicate(true))
	assert_bool(_has_error(ShopItems.validate(duplicated), "id 重复")).is_true()

	var cross_duplicate := _items()
	var copy: Dictionary = (cross_duplicate["supplements"][0] as Dictionary).duplicate(true)
	copy["id"] = str((cross_duplicate["benedictions"][0] as Dictionary).get("id", ""))
	cross_duplicate["supplements"].append(copy)
	assert_bool(_has_error(ShopItems.validate(cross_duplicate), "的 id 与")).is_true()

	var inverted := _items()
	(inverted["supplements"][0] as Dictionary)["price_min"] = 40
	assert_bool(_has_error(ShopItems.validate(inverted), "不能大于")).is_true()

	var zero_weight := _items()
	(zero_weight["supplements"][0] as Dictionary)["weight"] = 0
	assert_bool(_has_error(ShopItems.validate(zero_weight), "必须大于 0")).is_true()

	var negative_benediction := _items()
	(negative_benediction["benedictions"][0] as Dictionary)["negative_mark"] = {
		"id": "jump_velocity_down",
		"kind": "general",
		"effect": "player.jump_speed",
		"amount": -0.04,
	}
	assert_bool(_has_error(ShopItems.validate(negative_benediction), "赐福不得包含负面印记")).is_true()

	var unknown_effect := _items()
	((unknown_effect["supplements"][0] as Dictionary)["effect"] as Dictionary)["type"] = "future_effect"
	assert_bool(_has_error(ShopItems.validate(unknown_effect), "effect.type 未注册")).is_true()

	var floor_multiplier := _items()
	(floor_multiplier["supplements"][0] as Dictionary)["price_mult_by_floor"] = 1.5
	assert_bool(_has_error(ShopItems.validate(floor_multiplier), "楼层相关价格/奖励乘数")).is_true()

	var wrong_scope := _items()
	((wrong_scope["supplements"][2] as Dictionary)["effect"] as Dictionary)["scope"] = "instant"
	assert_bool(_has_error(ShopItems.validate(wrong_scope), "非回血补给不能使用 instant")).is_true()

	var zero_price := _items()
	(zero_price["supplements"][0] as Dictionary)["price_min"] = 0
	assert_bool(_has_error(ShopItems.validate(zero_price), "price_min 必须 >= 1")).is_true()

	var negative_price := _items()
	(negative_price["supplements"][0] as Dictionary)["price_min"] = -3
	assert_bool(_has_error(ShopItems.validate(negative_price), "price_min 必须 >= 1")).is_true()

	var supplement_below_global := _items()
	(supplement_below_global["supplements"][0] as Dictionary)["price_min"] = 19
	assert_bool(_has_error(ShopItems.validate(supplement_below_global), "不能低于全局下限 20"))\
		.is_true()
	var supplement_above_global := _items()
	(supplement_above_global["supplements"][0] as Dictionary)["price_max"] = 36
	assert_bool(_has_error(ShopItems.validate(supplement_above_global), "不能高于全局上限 35"))\
		.is_true()

	var benediction_below_global := _items()
	(benediction_below_global["benedictions"][0] as Dictionary)["price_min"] = 79
	assert_bool(_has_error(ShopItems.validate(benediction_below_global), "不能低于全局下限 80"))\
		.is_true()
	var benediction_above_global := _items()
	(benediction_above_global["benedictions"][0] as Dictionary)["price_max"] = 100
	assert_bool(_has_error(ShopItems.validate(benediction_above_global), "不能高于全局上限 99"))\
		.is_true()


func test_load_returns_empty_for_missing_or_malformed_shop_data() -> void:
	assert_dict(ShopRules.load_rules("res://data/economy/does_not_exist.json")).is_empty()
	assert_dict(ShopItems.load_items("res://data/economy/does_not_exist.json")).is_empty()

	_write(TEMP_SHOP_RULES, "{not json")
	assert_dict(ShopRules.load_rules(TEMP_SHOP_RULES)).is_empty()

	var invalid_rules := _rules()
	invalid_rules["contract_price_min"] = 90
	_write(TEMP_SHOP_RULES, JSON.stringify(invalid_rules))
	assert_dict(ShopRules.load_rules(TEMP_SHOP_RULES)).is_empty()

	_write(TEMP_SHOP_ITEMS, JSON.stringify(ShopItems.load_items(ShopItems.PATH)))
	assert_dict(ShopItems.load_items(TEMP_SHOP_ITEMS)).is_equal(_items())
