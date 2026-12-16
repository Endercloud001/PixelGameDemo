extends GdUnitTestSuite

const SHOP_ITEMS_WITHOUT_HEAL := "user://test_event_shop_items_without_heal.json"

## 阶段 4 的 12 条跨层共享事件必须按原顺序、原适用楼层与原选项顺序保留。
const SHARED_IDS: Array[String] = [
	"blood_scale", "rain_well", "closed_counter", "lost_knife", "second_stamp",
	"back_alley", "pawn_step", "odd_cup", "paper_bird", "night_watch",
	"warm_stone", "empty_drawer",
]
const SHARED_CHOICES := {
	"blood_scale": ["sell", "buy", "leave"],
	"rain_well": ["drink", "draw", "leave"],
	"closed_counter": ["take", "leave"],
	"lost_knife": ["claim", "leave"],
	"second_stamp": ["etch", "leave"],
	"back_alley": ["clean", "leave"],
	"pawn_step": ["pawn", "leave"],
	"odd_cup": ["bet", "leave"],
	"paper_bird": ["redeem", "leave"],
	"night_watch": ["watch", "leave"],
	"warm_stone": ["hold", "leave"],
	"empty_drawer": ["open", "leave"],
}


func after_test() -> void:
	if FileAccess.file_exists(SHOP_ITEMS_WITHOUT_HEAL):
		ShopItems.reload_items()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SHOP_ITEMS_WITHOUT_HEAL))
	EventCatalog.reload_catalog()
	MinigameRegistry.reset()


func _data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(EventCatalog.PATH))


func _errors(data: Dictionary) -> String:
	return "\n".join(EventCatalog.validate(data))


func _choice(data: Dictionary, event_id: String, choice_index: int = 0) -> Dictionary:
	for event: Dictionary in data["events"]:
		if event["id"] == event_id:
			return event["choices"][choice_index]
	return {}


func _event(data: Dictionary, event_id: String) -> Dictionary:
	for event: Dictionary in data["events"]:
		if event["id"] == event_id:
			return event
	return {}


func _shared_only(count: int = 12) -> Array:
	var entries: Array = _data()["events"]
	return entries.slice(0, count)


func _minigame_choice() -> Dictionary:
	return {
		"id": "flip",
		"label": "翻牌小游戏，按成绩领奖",
		"cost": {},
		"minigame": {
			"id": "stub",
			"tiers": [
				{"min_score": 0, "result": {}},
				{"min_score": 3, "result": {"currency": 18}},
				{"min_score": 5, "top": {"cash": 40, "contract": 36}},
			],
		},
		"lethal_warning": false,
		"is_free": false,
	}


## 把测试用小游戏选项挂在共享事件 `lost_knife` 的「离开」之前。
func _with_minigame() -> Dictionary:
	var data := _data()
	_event(data, "lost_knife")["choices"].insert(1, _minigame_choice())
	return data


func _minigame(data: Dictionary) -> Dictionary:
	return _event(data, "lost_knife")["choices"][1]["minigame"]


func test_catalog_keeps_twelve_shared_events_and_adds_floor_specific_content() -> void:
	var catalog := EventCatalog.load_catalog()
	assert_int(catalog.size()).is_greater_equal(EventCatalog.MIN_EVENTS)
	var ids: Array = catalog.map(func(entry: Dictionary) -> String: return entry["id"])
	assert_array(ids.slice(0, SHARED_IDS.size())).is_equal(SHARED_IDS)
	for event: Dictionary in catalog:
		assert_bool(event["once_per_run"]).is_true()
		if SHARED_IDS.has(event["id"]):
			assert_int(int(event["floor_min"])).is_equal(1)
			assert_int(int(event["floor_max"])).is_equal(3)
			var order: Array = event["choices"].map(func(choice: Dictionary) -> String: return choice["id"])
			assert_array(order).is_equal(SHARED_CHOICES[event["id"]])
	var floor_two := catalog.filter(func(entry: Dictionary) -> bool:
		return int(entry["floor_min"]) == 2 and int(entry["floor_max"]) == 2
	)
	var floor_three := catalog.filter(func(entry: Dictionary) -> bool:
		return int(entry["floor_min"]) == 3 and int(entry["floor_max"]) == 3
	)
	assert_int(floor_two.size()).is_greater_equal(1)
	assert_int(floor_three.size()).is_greater_equal(1)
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
	# 目录随切片增长，按当前条数裁到门槛以下，保持「条目不足」这条断言的原始意图。
	while (data["events"] as Array).size() >= EventCatalog.MIN_EVENTS:
		(data["events"] as Array).pop_back()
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


func test_reachable_history_rejects_total_count_passing_but_exhausted_floor() -> void:
	# 总量 12、每层都 ≥2，却存在「前层先抽走 a、b 后第二层只剩 1 条」的可达历史。
	var data := _data()
	var events: Array = _shared_only(12)
	data["events"] = events
	for index in 8:
		events[index]["floor_min"] = 1
		events[index]["floor_max"] = 1
	for index in [0, 1]:
		events[index]["floor_max"] = 2
	events[8]["floor_min"] = 2
	events[8]["floor_max"] = 2
	for index in [9, 10, 11]:
		events[index]["floor_min"] = 3
		events[index]["floor_max"] = 3
	var errors := _errors(data)
	assert_int(events.size()).is_equal(12)
	assert_str(errors).contains("floor 2 can be exhausted")
	assert_str(errors).contains("requires at least 2")


func test_reachable_history_accepts_three_floor_exclusive_and_current_mixed_catalog() -> void:
	# 三层各自专属 4/4/4 恰好可走完：每层抽完两层，下一层仍有整层可用。
	var data := _data()
	var events: Array = _shared_only(12)
	data["events"] = events
	for index in 12:
		if index < 4:
			events[index]["floor_min"] = 1
			events[index]["floor_max"] = 1
		elif index < 8:
			events[index]["floor_min"] = 2
			events[index]["floor_max"] = 2
		else:
			events[index]["floor_min"] = 3
			events[index]["floor_max"] = 3
	assert_str(_errors(data)).is_empty()
	# 正式目录的初始池和旧局池也应通过。
	assert_str(_errors(_data())).is_empty()


func test_accepts_registered_minigame_choice_with_fallback_and_top_tier() -> void:
	var data := _with_minigame()
	assert_str(_errors(data)).is_empty()
	var choice: Dictionary = _event(data, "lost_knife")["choices"][1]
	assert_int(EventCatalog.minigame_tier_index(choice, 0)).is_equal(0)
	assert_int(EventCatalog.minigame_tier_index(choice, 3)).is_equal(1)
	assert_int(EventCatalog.minigame_tier_index(choice, 99)).is_equal(2)
	assert_int(EventCatalog.minigame_top_cash(choice)).is_equal(40)


func test_rejects_unregistered_minigame_and_bad_tier_configuration() -> void:
	var data := _with_minigame()
	_minigame(data)["id"] = "ghost_game"
	assert_str(_errors(data)).contains("is not a registered minigame")

	data = _with_minigame()
	(_minigame(data)["tiers"] as Array)[0]["min_score"] = 1
	assert_str(_errors(data)).contains("must be 0 for the fallback tier")

	data = _with_minigame()
	(_minigame(data)["tiers"] as Array)[1]["min_score"] = 0
	assert_str(_errors(data)).contains("must strictly increase")

	data = _with_minigame()
	(_minigame(data)["tiers"] as Array)[2]["min_score"] = 2
	assert_str(_errors(data)).contains("must strictly increase")


func test_rejects_top_tier_over_40_gold_or_wrong_contract_value() -> void:
	var data := _with_minigame()
	_minigame(data)["tiers"][2]["top"]["cash"] = 41
	assert_str(_errors(data)).contains("cash must be an integer in 1 through 40")

	data = _with_minigame()
	_minigame(data)["tiers"][2]["top"]["contract"] = 40
	assert_str(_errors(data)).contains("must equal the 36 G nominal value")

	data = _with_minigame()
	_minigame(data)["tiers"][2]["top"]["extra"] = 10
	assert_str(_errors(data)).contains("unknown field extra")


func test_rejects_misplaced_duplicate_or_missing_top_tier_and_tier_rewards_over_40() -> void:
	var data := _with_minigame()
	_minigame(data)["tiers"][1]["result"]["currency"] = 41
	assert_str(_errors(data)).contains("reward exceeds 40 G")

	data = _with_minigame()
	var tiers: Array = _minigame(data)["tiers"]
	var top: Dictionary = tiers[2]
	tiers[2] = tiers[1]
	tiers[1] = top
	assert_str(_errors(data)).contains("top tier must be the last tier")

	data = _with_minigame()
	_minigame(data)["tiers"].append({"min_score": 9, "top": {"cash": 40, "contract": 36}})
	assert_str(_errors(data)).contains("allows only one top tier")

	data = _with_minigame()
	_minigame(data)["tiers"].pop_back()
	assert_str(_errors(data)).contains("requires a top tier")


func test_rejects_minigame_with_cost_outcomes_multiplier_or_as_free_exit() -> void:
	var data := _with_minigame()
	_event(data, "lost_knife")["choices"][1]["cost"] = {"currency": 5}
	assert_str(_errors(data)).contains("minigame choice cannot consume resources")

	data = _with_minigame()
	_event(data, "lost_knife")["choices"][1]["outcomes"] = [{"weight": 1, "result": {}}]
	assert_str(_errors(data)).contains("cannot combine outcomes with minigame")

	data = _with_minigame()
	_minigame(data)["tiers"][1]["score_multiplier"] = 2
	assert_str(_errors(data)).contains("unknown field score_multiplier")

	data = _with_minigame()
	_event(data, "lost_knife")["choices"][1]["is_free"] = true
	assert_str(_errors(data)).contains("minigame choice cannot be the free exit")


func _interval_entries(intervals: Array) -> Array:
	var entries: Array = []
	for index in intervals.size():
		var span: Vector2i = intervals[index]
		entries.append({"id": "evt_%d" % index, "floor_min": span.x, "floor_max": span.y})
	return entries


func _available_ids(entries: Array, floor_number: int) -> Array:
	var ids: Array = []
	for entry: Dictionary in entries:
		if int(entry["floor_min"]) <= floor_number and floor_number <= int(entry["floor_max"]):
			ids.append(entry["id"])
	return ids


## 穷举 H_{f-1} 的参考实现：返回 `min_{U ∈ H_{f-1}} |A_f \ U|`；无可达历史时返回 -1。
func _brute_min_unseen(entries: Array, floor_number: int) -> int:
	var histories: Array = [[]]
	for prior in range(1, floor_number):
		var available := _available_ids(entries, prior)
		var next: Array = []
		for seen: Array in histories:
			var unseen: Array = available.filter(func(id: String) -> bool: return not seen.has(id))
			for first in unseen.size():
				for second in range(first + 1, unseen.size()):
					var merged: Array = seen.duplicate()
					merged.append(unseen[first])
					merged.append(unseen[second])
					merged.sort()
					if not next.has(merged):
						next.append(merged)
		histories = next
	if histories.is_empty():
		return -1
	var target := _available_ids(entries, floor_number)
	var minimum := 1 << 30
	for seen: Array in histories:
		var count := 0
		for event_id: String in target:
			if not seen.has(event_id):
				count += 1
		minimum = mini(minimum, count)
	return minimum


func test_counting_anti_stall_is_equivalent_to_reachable_history_brute_force() -> void:
	# 连续楼层区间只有 6 种；按区间计数的最坏重叠必须与可达历史穷举逐项一致。
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261210
	var compared := 0
	for _round in 60:
		var intervals: Array = []
		for _index in rng.randi_range(0, 9):
			var first := rng.randi_range(1, EventCatalog.FLOOR_COUNT)
			intervals.append(Vector2i(first, rng.randi_range(first, EventCatalog.FLOOR_COUNT)))
		var entries := _interval_entries(intervals)
		for floor_number in range(1, EventCatalog.FLOOR_COUNT + 1):
			var brute := _brute_min_unseen(entries, floor_number)
			if brute < 0:
				continue
			compared += 1
			assert_int(EventCatalog.min_unseen_for_floor(entries, floor_number)).is_equal(brute)
	assert_int(compared).is_greater(20)


func test_counting_anti_stall_rejects_count_passing_but_exhausted_layer() -> void:
	# 总量 12、每层都 >=2 的经典反例：前层抽走 a、b 后第二层只剩 1 条。
	var intervals: Array = []
	for _index in 6:
		intervals.append(Vector2i(1, 1))
	intervals.append(Vector2i(1, 2))
	intervals.append(Vector2i(1, 2))
	intervals.append(Vector2i(2, 2))
	for _index in 3:
		intervals.append(Vector2i(3, 3))
	var entries := _interval_entries(intervals)
	assert_int(entries.size()).is_equal(12)
	assert_int(EventCatalog.min_unseen_for_floor(entries, 2)).is_equal(1)
	assert_int(EventCatalog.min_unseen_for_floor(entries, 3)).is_equal(3)


func test_event_packs_and_minigame_unlocks_across_all_floors() -> void:
	var entries := EventCatalog.events()
	assert_int(entries.size()).is_equal(31)
	var counts := {}
	var reused := {}
	for entry: Dictionary in entries:
		var node := int(entry.get("unlock_node", -1))
		if node in [7, 8, 16] and RunContent.LEGACY_EVENTS.has(entry.id):
			reused[node] = reused.get(node, 0) + 1
			assert_array([int(entry.floor_min), int(entry.floor_max)]).is_equal(RunContent.LEGACY_EVENTS[entry.id])
		counts[node] = counts.get(node, 0) + 1
		if entry.id in SHARED_IDS:
			assert_int(node).is_zero()
	assert_dict(reused).is_equal({7: 1, 8: 1, 16: 2})
	assert_dict(counts).is_equal({0: 13, 7: 4, 8: 4, 9: 1, 10: 1, 11: 1, 12: 1, 16: 6})
	var games := {"stack_sort_stall": 0, "buried_wire": 9, "klotski_box": 10, "dealer_corner": 11, "card_rack": 12}
	for id: String in games:
		var event := EventCatalog.find(id)
		var unlocked := RunContent.opening([] if games[id] == 0 else [games[id]])
		for level in [1, 2, 3]:
			assert_bool(EventCatalog.in_pool(event, level, RunContent.opening())).is_equal(games[id] == 0)
			assert_bool(EventCatalog.in_pool(event, level, unlocked)).is_true()
			assert_bool(EventCatalog.in_pool(event, level, RunContent.legacy())).is_equal(level >= (3 if id == "buried_wire" else 2))
	var archive := EventCatalog.find("seed_archive")
	assert_bool(archive.is_empty()).is_false()
	if not archive.is_empty():
		assert_bool(EventCatalog.in_pool(archive, 2, RunContent.opening())).is_false()
		assert_bool(EventCatalog.in_pool(archive, 2, RunContent.opening([16]))).is_true()
		assert_str(archive.choices[0].minigame.id).is_equal("stack_sort")
		assert_array(archive.choices[0].minigame.tiers).is_not_equal(EventCatalog.find("stack_sort_stall").choices[0].minigame.tiers)


func test_locked_entries_cannot_rescue_a_short_or_exhausted_opening_pool() -> void:
	var data := _data()
	for index in 2:
		data.events[index].unlock_node = 7
	assert_str(_errors(data)).contains("stage6 requires at least 12")
	data = _data()
	for index in 8:
		data.events[index].floor_max = 2
	# 初始池的 5 个跨层事件可被前两层抽掉 4 个，全开时却有余量。
	assert_str(_errors(data)).contains("stage6 floor 3 can be exhausted")
	data = _data()
	for index in 10:
		data.events[index].id = "replacement_%d" % index
	assert_str(_errors(data)).contains("stage5_compat requires at least 12")


func test_every_unlock_subset_and_legacy_keep_two_unseen_events_per_floor() -> void:
	var nodes := [7, 8, 9, 10, 11, 12, 16]
	var entries := EventCatalog.events()
	var snapshots := [RunContent.legacy()]
	for mask in (1 << nodes.size()):
		var unlocked := []
		for bit in nodes.size():
			if mask & (1 << bit):
				unlocked.append(nodes[bit])
		snapshots.append(RunContent.opening(unlocked))
	for snapshot: Dictionary in snapshots:
		var pool := []
		var per_floor := [0, 0, 0]
		for event: Dictionary in entries:
			var levels := []
			for level in [1, 2, 3]:
				if EventCatalog.in_pool(event, level, snapshot):
					levels.append(level)
					per_floor[level - 1] += 1
			if not levels.is_empty():
				pool.append({"id": event.id, "floor_min": levels.front(), "floor_max": levels.back()})
		if snapshot.content_mode == RunContent.LEGACY:
			assert_int(pool.size()).is_equal(21)
			for event: Dictionary in pool:
				assert_array([event.floor_min, event.floor_max]).is_equal(RunContent.LEGACY_EVENTS[event.id])
		else:
			var expected := 13
			for node in snapshot.unlocked_gameplay_nodes:
				expected += {7: 4, 8: 4, 16: 6}.get(node, 1)
			assert_int(pool.size()).is_equal(expected)
		for level in [1, 2, 3]:
			# 两个模式均含 12 条共享事件，前面每层抽走两条共享事件即可达到下界。
			var minimum := EventCatalog.min_unseen_for_floor(pool, level)
			assert_int(minimum).is_equal(per_floor[level - 1] - 2 * (level - 1))
			assert_int(minimum).is_greater_equal(2)
