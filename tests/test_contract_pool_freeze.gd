extends GdUnitTestSuite

## 阶段 5 G1-C Q2 冻结回归锁。
##
## 用户裁定：阶段 5 扩池以既有 96 条专属对位行（基础 72 条 + 阶段 4 机制 24 条）、
## `0.8` 盈余折算率与第 1/2 层 `16/24` 点上限作为对照基线。本套件把这四项写成
## 只读快照断言：扩池只能新增行，不能改写、删除或重定向既有行与折算参数。

const FROZEN_COUNTERPARTS := "res://tests/fixtures/contract_pool/stage4_counterparts.json"
const FROZEN_ROW_COUNT := 96
const FROZEN_BASIC_ROWS := 72
const FROZEN_MECHANIC_ROWS := 24
## 96 行 × 3 方向 = 288 个方向，其中 50 个在阶段 4 就显式填 `null`。
const FROZEN_NULL_DIRECTIONS := 50


func _frozen_mappings() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(FROZEN_COUNTERPARTS))
	if not data is Dictionary or not data.get("mappings") is Dictionary:
		return {}
	return data["mappings"]


func _catalog_by_id() -> Dictionary:
	var by_id := {}
	for contract: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		by_id[contract["id"]] = contract
	return by_id


func test_frozen_stage4_snapshot_has_the_expected_shape() -> void:
	var frozen := _frozen_mappings()
	assert_int(frozen.size()).is_equal(FROZEN_ROW_COUNT)
	for id: String in frozen:
		assert_int((frozen[id] as Dictionary).size()).is_equal(ContractDraft.WEAPONS.size() - 1)


func test_every_frozen_stage4_counterpart_row_is_unchanged() -> void:
	var catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var current := ContractDraft.load_counterparts(catalog)
	assert_array(ContractDraft.validate_counterparts(catalog, current)).is_empty()
	assert_int(current.size()).is_greater_equal(FROZEN_ROW_COUNT)
	var frozen := _frozen_mappings()
	var changed := []
	for id: String in frozen:
		if not current.has(id) or current[id] != frozen[id]:
			changed.append(id)
	assert_array(changed).override_failure_message(
		"阶段 4 冻结对位行被改写或删除：%s" % str(changed)
	).is_empty()


func test_frozen_stage4_rows_keep_the_basic_and_mechanic_split() -> void:
	var by_id := _catalog_by_id()
	var basic := 0
	var mechanic := 0
	var basic_slots := {}
	for id: String in _frozen_mappings():
		var contract: Dictionary = by_id.get(id, {})
		assert_dict(contract).override_failure_message("冻结对位来源契约不存在：%s" % id).is_not_empty()
		if contract.is_empty():
			continue
		if contract.has("mechanic_id"):
			mechanic += 1
		else:
			basic += 1
			basic_slots[[contract["mark"]["kind"], contract["mark"]["effect"], contract["rarity"]]] = id
	assert_int(basic).is_equal(FROZEN_BASIC_ROWS)
	assert_int(mechanic).is_equal(FROZEN_MECHANIC_ROWS)
	assert_int(basic_slots.size()).is_equal(FROZEN_BASIC_ROWS)


func test_frozen_stage4_non_null_directions_stay_symmetric() -> void:
	var by_id := _catalog_by_id()
	var frozen := _frozen_mappings()
	var non_null := 0
	for id: String in frozen:
		var source: Dictionary = by_id[id]
		var source_weapon: String = source["mark"]["kind"]
		for target_weapon: String in frozen[id]:
			var target: Variant = frozen[id][target_weapon]
			if target == null:
				continue
			non_null += 1
			assert_bool(by_id.has(target)).override_failure_message(
				"冻结对位目标契约不存在：%s -> %s" % [id, target]
			).is_true()
			if not by_id.has(target):
				continue
			assert_str(by_id[target]["mark"]["kind"]).is_equal(target_weapon)
			var reverse: Variant = frozen.get(target)
			assert_bool(reverse is Dictionary).is_true()
			if not reverse is Dictionary:
				continue
			assert_str((reverse as Dictionary).get(source_weapon, "")).is_equal(id)
			for third: String in frozen[id]:
				if third != source_weapon and third != target_weapon:
					assert_bool(frozen[target].get(third) == frozen[id][third]).is_true()
	assert_int(non_null + FROZEN_NULL_DIRECTIONS).is_equal(FROZEN_ROW_COUNT * 3)


func test_carryover_rate_and_floor_caps_are_frozen() -> void:
	var rules := WeaponCarryover.load_rules()
	assert_dict(rules).is_not_empty()
	assert_int(int(rules["rate_percent"])).is_equal(80)
	assert_float(float(rules["rate_percent"]) / 100.0).is_equal_approx(0.8, 0.0001)
	var caps: Array = rules["floor_caps"]
	assert_int(caps.size()).is_equal(2)
	assert_int(int(caps[0])).is_equal(16)
	assert_int(int(caps[1])).is_equal(24)
	var prices: Dictionary = rules["prices"]
	assert_int(int(prices["common"])).is_equal(4)
	assert_int(int(prices["rare"])).is_equal(8)
	assert_int(int(prices["epic"])).is_equal(12)
	assert_int(int(rules["enhanced_bonus"])).is_equal(2)
