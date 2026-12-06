class_name ContractDraft
extends RefCounted

## 契约目录的加载校验与三选一抽取。概率与怜悯偏移均以万分比整数存储。

const CATALOG_PATH := "res://data/contracts/vertical_slice_2.json"
const CATALOG_VERSION := 1
const DRAW_SIZE := 3
const MIN_PER_RARITY := DRAW_SIZE
const RARITIES: Array[String] = ["common", "rare", "epic"]
const KINDS: Array[String] = ["general", "sword"]
const WEIGHT_TOTAL := 10000
const INITIAL_OFFSET_PERMILLE := -500
const RARITY_WEIGHTS_PERMILLE := {"common": 6000, "rare": 3700, "epic": 300}
const OFFSET_STEP_PERMILLE := 50
const OFFSET_CAP_PERMILLE := 2000


static func load_catalog(path: String) -> Array:
	if not FileAccess.file_exists(path):
		push_error("契约目录不存在：%s" % path)
		return []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("契约目录不是 JSON 对象：%s" % path)
		return []
	if data.get("version") != CATALOG_VERSION or not data.get("contracts") is Array:
		push_error("契约目录缺少 version=%d 或 contracts 数组：%s" % [CATALOG_VERSION, path])
		return []
	var catalog: Array = data["contracts"]
	var errors := validate(catalog)
	for message in errors:
		push_error("%s：%s" % [path, message])
	return [] if not errors.is_empty() else catalog


static func validate(catalog: Array) -> Array[String]:
	var errors: Array[String] = []
	var seen_ids := {}
	var counts := {}
	for rarity in RARITIES:
		counts[rarity] = 0
	for index in catalog.size():
		var entry: Variant = catalog[index]
		var where := "contracts[%d]" % index
		if not entry is Dictionary:
			errors.append("%s 不是对象" % where)
			continue
		for field in ["id", "rarity", "mark", "negative_mark"]:
			if not entry.has(field):
				errors.append("%s 缺少字段 %s" % [where, field])
		var id: Variant = entry.get("id")
		if not _is_non_empty_string(id):
			errors.append("%s 的 id 必须是非空字符串" % where)
		elif seen_ids.has(id):
			errors.append("%s 的 id 重复：%s" % [where, id])
		else:
			seen_ids[id] = true
		var rarity: Variant = entry.get("rarity")
		if rarity is String and RARITIES.has(rarity):
			counts[rarity] += 1
		elif entry.has("rarity"):
			errors.append("%s 的稀有度非法：%s" % [where, rarity])
		if entry.has("mark"):
			errors.append_array(_validate_mark(entry["mark"], where + ".mark"))
		var negative: Variant = entry.get("negative_mark")
		if negative != null:
			errors.append_array(_validate_mark(negative, where + ".negative_mark"))
			if entry.get("mark") is Dictionary and negative is Dictionary \
					and entry["mark"].get("kind") != negative.get("kind"):
				errors.append("%s 的正负印记 kind 不一致" % where)
	for rarity in RARITIES:
		if counts[rarity] < MIN_PER_RARITY:
			errors.append("稀有度 %s 只有 %d 条，至少需要 %d 条" % [rarity, counts[rarity], MIN_PER_RARITY])
	return errors


## 每个选项先按偏移权重独立掷稀有度，再从该档尚未抽中的契约里等概率取一份。
static func draw(catalog: Array, offset_permille: int, rng: RandomNumberGenerator) -> Array:
	var table := weights(offset_permille)
	var pools := {}
	for rarity in RARITIES:
		pools[rarity] = []
	for contract in catalog:
		pools[contract["rarity"]].append(contract)
	var drawn := []
	for _slot in DRAW_SIZE:
		var pool: Array = pools[_roll_rarity(table, rng)]
		drawn.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	return drawn


static func next_offset(offset_permille: int, drawn: Array) -> int:
	for contract in drawn:
		if contract["rarity"] == "epic":
			return INITIAL_OFFSET_PERMILLE
	return mini(offset_permille + drawn.size() * OFFSET_STEP_PERMILLE, OFFSET_CAP_PERMILLE)


## 负偏移不改变权重；正偏移把普通档份额转给稀有档，普通档最低为 0。
static func weights(offset_permille: int) -> Dictionary:
	var common: int = RARITY_WEIGHTS_PERMILLE["common"]
	var shift := mini(clampi(offset_permille, 0, OFFSET_CAP_PERMILLE), common)
	return {
		"common": common - shift,
		"rare": RARITY_WEIGHTS_PERMILLE["rare"],
		"epic": RARITY_WEIGHTS_PERMILLE["epic"] + shift,
	}


static func _roll_rarity(table: Dictionary, rng: RandomNumberGenerator) -> String:
	var roll := rng.randi_range(0, WEIGHT_TOTAL - 1)
	for rarity in RARITIES:
		roll -= table[rarity]
		if roll < 0:
			return rarity
	return RARITIES[-1]


static func _validate_mark(mark: Variant, where: String) -> Array[String]:
	var errors: Array[String] = []
	if not mark is Dictionary:
		errors.append("%s 必须是对象" % where)
		return errors
	for field in ["id", "kind", "effect", "amount"]:
		if not mark.has(field):
			errors.append("%s 缺少字段 %s" % [where, field])
	if mark.has("id") and not _is_non_empty_string(mark["id"]):
		errors.append("%s.id 必须是非空字符串" % where)
	if mark.has("kind") and not (mark["kind"] is String and KINDS.has(mark["kind"])):
		errors.append("%s.kind 非法：%s" % [where, mark["kind"]])
	if mark.has("effect") and not _is_non_empty_string(mark["effect"]):
		errors.append("%s.effect 必须是非空字符串" % where)
	if mark.has("amount"):
		var amount: Variant = mark["amount"]
		if not (amount is float or amount is int) or is_zero_approx(float(amount)):
			errors.append("%s.amount 必须是非零数值" % where)
	return errors


static func _is_non_empty_string(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()
