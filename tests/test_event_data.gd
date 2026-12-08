extends GdUnitTestSuite

const SHOP_ITEMS_WITHOUT_HEAL := "user://test_event_shop_items_without_heal.json"


func after_test() -> void:
	if FileAccess.file_exists(SHOP_ITEMS_WITHOUT_HEAL):
		ShopItems.reload_items()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SHOP_ITEMS_WITHOUT_HEAL))


func _data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(EventCatalog.PATH))


func _errors(data: Dictionary) -> String:
	return "\n".join(EventCatalog.validate(data))


func _choice(data: Dictionary, event_id: String, choice_index: int = 0) -> Dictionary:
	for event: Dictionary in data["events"]:
		if event["id"] == event_id:
			return event["choices"][choice_index]
	return {}


func test_catalog_loads_twelve_distinct_events_spanning_three_floors() -> void:
	var catalog := EventCatalog.load_catalog()
	assert_int(catalog.size()).is_equal(12)
	for event: Dictionary in catalog:
		assert_int(int(event["floor_min"])).is_equal(1)
		assert_int(int(event["floor_max"])).is_equal(3)
		assert_bool(event["once_per_run"]).is_true()
	assert_str(_errors(_data())).is_empty()


func test_rejects_event_catalog_when_shop_has_no_healing_supplement() -> void:
	var shop := ShopItems.load_items()
	var supplements: Array = shop["supplements"]
	shop["supplements"] = supplements.filter(
		func(item: Dictionary) -> bool: return item["effect"]["type"] != "heal"
	)
	var file := FileAccess.open(SHOP_ITEMS_WITHOUT_HEAL, FileAccess.WRITE)
	assert_that(file).is_not_null()
	file.store_string(JSON.stringify(shop))
	file.close()
	assert_dict(ShopItems.reload_items(SHOP_ITEMS_WITHOUT_HEAL)).is_not_empty()

	assert_str(_errors(_data())).contains("no heal supplement")
	assert_array(EventCatalog.load_catalog()).is_empty()


func test_rejects_short_pool_duplicate_id_blank_text_and_invalid_floor_metadata() -> void:
	var data := _data()
	data["events"].pop_back()
	assert_str(_errors(data)).contains("at least 12")
	data = _data()
	var event: Dictionary = data["events"][1]
	event["id"] = data["events"][0]["id"]
	event["title"] = "  "
	event["desc"] = ""
	event["floor_min"] = 0
	event["floor_max"] = 4
	event["weight"] = 0
	event["once_per_run"] = false
	var errors := _errors(data)
	for message: String in ["id 重复", ".title", ".desc", "floors 1 through 3", ".weight", ".once_per_run"]:
		assert_str(errors).contains(message)


func test_requires_a_safe_and_unconditional_free_choice() -> void:
	var data := _data()
	var leave := _choice(data, "blood_scale", 2)
	leave["is_free"] = false
	assert_str(_errors(data)).contains("safe is_free")
	leave["is_free"] = true
	leave["cost"] = {"hp_ratio": 0.2}
	leave["lethal_warning"] = true
	assert_str(_errors(data)).contains("is_free cannot consume resources")
	leave["cost"] = {"currency": 0}
	assert_str(_errors(data)).is_empty()
	leave["outcomes"][0]["result"] = {"remove_negative": "move_speed_down"}
	assert_str(_errors(data)).contains("cannot guarantee free access")


func test_checks_maximum_gross_value_of_each_branch_including_non_gold_resources() -> void:
	var data := _data()
	var bet := _choice(data, "odd_cup")
	bet["outcomes"][1]["weight"] = 0.01
	bet["outcomes"][1]["result"]["currency"] = 41
	assert_str(_errors(data)).contains("reward exceeds 40 G")
	bet["outcomes"][1]["result"] = {"currency": 30, "heal": 10}
	assert_str(_errors(data)).contains("reward exceeds 40 G")
	bet["outcomes"][1]["result"] = {"add_positive": "attack_damage_common", "heal": 10}
	assert_str(_errors(data)).contains("reward exceeds 40 G")
	bet["outcomes"][1]["result"] = {"currency": 40}
	assert_str(_errors(data)).is_empty()


func test_checks_each_resource_exchange_at_the_cheapest_shop_rate() -> void:
	var data := _data()
	var sell := _choice(data, "blood_scale")
	sell["cost"] = {"hp": 9}
	sell["outcomes"][0]["result"]["currency"] = 12
	assert_str(_errors(data)).contains("HP exchange")
	sell["outcomes"][0]["result"]["currency"] = 11
	assert_str(_errors(data)).is_empty()
	sell["outcomes"][0]["result"]["heal"] = 9
	assert_str(_errors(data)).contains("HP exchange")

	data = _data()
	var pawn := _choice(data, "pawn_step")
	var discount := ShopInventory.discount_multiplier(ShopItems.benediction_ids())
	pawn["outcomes"][0]["result"]["currency"] = ShopInventory.discounted_price(
		ShopRules.contract_price_min(), discount
	)
	assert_str(_errors(data)).contains("positive mark exchange")

	data = _data()
	var take := _choice(data, "closed_counter")
	take["outcomes"][0]["result"]["currency"] = ShopRules.purify_base()
	assert_str(_errors(data)).contains("negative mark exchange")
	take["outcomes"][0]["result"] = {"currency": 1, "remove_negative": "move_speed_down"}
	assert_str(_errors(data)).contains("negative mark exchange")


func test_requires_lethal_warning_for_fixed_or_proportional_hp_cost() -> void:
	var data := _data()
	_choice(data, "blood_scale")["lethal_warning"] = false
	_choice(data, "rain_well", 1)["lethal_warning"] = false
	var errors := _errors(data)
	assert_str(errors).contains("(sell) costs life and requires lethal_warning")
	assert_str(errors).contains("(draw) costs life and requires lethal_warning")


func test_rejects_unknown_cross_table_contract_and_mark_references() -> void:
	# 结果引用了不存在的契约 id。
	var data := _data()
	(_choice(data, "lost_knife")["outcomes"][0]["result"] as Dictionary)["add_positive"] = "ghost_contract"
	assert_str(_errors(data)).contains("has an invalid contract reference")

	# common 契约不能作为强化目标。
	data = _data()
	(_choice(data, "second_stamp")["outcomes"][0]["result"] as Dictionary)["upgrade_positive"] = "attack_damage_common"
	assert_str(_errors(data)).contains("has an invalid contract reference")

	# add_negative 不能引用没有负面印记的契约。
	data = _data()
	(_choice(data, "closed_counter")["cost"] as Dictionary)["add_negative"] = "sword_gait_common"
	assert_str(_errors(data)).contains("has an invalid contract reference")

	# 结果与代价引用了不存在的印记 id。
	data = _data()
	(_choice(data, "back_alley")["outcomes"][0]["result"] as Dictionary)["remove_negative"] = "ghost_mark"
	assert_str(_errors(data)).contains("has an invalid mark id")

	data = _data()
	(_choice(data, "pawn_step")["cost"] as Dictionary)["remove_positive"] = "ghost_mark"
	assert_str(_errors(data)).contains("has an invalid mark id")


func test_rejects_unknown_fields_and_recursive_floor_multipliers() -> void:
	var data := _data()
	data["events"][0]["minigame_ref"] = "unused"
	var bet := _choice(data, "odd_cup")
	bet["outcomes"][0]["result"]["reward_by_floor_multiplier"] = 2
	var errors := _errors(data)
	assert_str(errors).contains("unknown field minigame_ref")
	assert_str(errors).contains("unknown field reward_by_floor_multiplier")
	assert_str(errors).contains("含楼层相关价格/奖励乘数字段")
