class_name ContractDraft
extends RefCounted

## 契约目录的加载校验与三选一抽取。概率与怜悯偏移均以万分比整数存储。

const CATALOG_PATH := "res://data/contracts/vertical_slice_2.json"
const CATALOG_VERSION := 1
const DRAW_SIZE := 3
const MIN_PER_RARITY := DRAW_SIZE
const RARITIES: Array[String] = ["common", "rare", "epic"]
const KINDS: Array[String] = ["general", "sword"]
## 已注册、能在 Player/RoomCombat 中真实结算的契约效果键。
const EFFECTS: Array[String] = [
	"player.max_speed",
	"player.jump_speed",
	"player.attack_move_speed",
	"player.fall_gravity",
	"player.coyote_window_ticks",
	"player.attack_damage",
	"player.attack_anticipation_ticks",
	"player.attack_recovery_ticks",
	"player.attack_box",
	"player.crit_chance",
	"player.invulnerability_ticks",
	"player.max_health",
]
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


## 用通用 DataValidator 做结构、唯一性、区间与正负一致性校验。
static func validate(catalog: Array) -> Array[String]:
	var errors := DataValidator.validate_unique_ids(catalog, "contracts")
	var counts := {}
	for rarity in RARITIES:
		counts[rarity] = 0
	for index in catalog.size():
		var entry: Variant = catalog[index]
		var where := DataValidator.entry_where(entry, "contracts", index)
		if not entry is Dictionary:
			continue
		errors.append_array(DataValidator.validate_required_fields(
			entry, ["id", "rarity", "mark", "negative_mark"], where
		))
		var rarity: Variant = entry.get("rarity")
		if rarity is String and RARITIES.has(rarity):
			counts[rarity] += 1
		elif entry.has("rarity"):
			errors.append("%s 的稀有度非法：%s" % [where, rarity])
		errors.append_array(DataValidator.validate_mark_pair(
			entry.get("mark"), entry.get("negative_mark"), where, KINDS, EFFECTS
		))
		errors.append_array(DataValidator.validate_no_floor_multipliers(entry, where))
	for rarity in RARITIES:
		if counts[rarity] < MIN_PER_RARITY:
			errors.append("稀有度 %s 只有 %d 条，至少需要 %d 条" % [rarity, counts[rarity], MIN_PER_RARITY])
	return errors


## 同 id 按效果幅度升档；相同幅度的候选保留目录中的第一项。
static func next_mark_contract(catalog: Array, mark: Dictionary) -> Dictionary:
	var mark_id: Variant = mark.get("id")
	var minimum := absf(float(mark.get("amount", 0.0))) + 0.0001
	var best_amount := INF
	var best: Dictionary = {}
	for contract: Dictionary in catalog:
		var candidate: Dictionary = contract["mark"]
		var amount := absf(float(candidate["amount"]))
		if candidate["id"] == mark_id and amount > minimum and amount < best_amount:
			best = contract
			best_amount = amount
	return best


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
