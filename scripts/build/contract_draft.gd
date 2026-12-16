class_name ContractDraft
extends RefCounted

## 契约目录的加载校验与三选一抽取。概率与怜悯偏移均以万分比整数存储。

const CATALOG_PATH := "res://data/contracts/vertical_slice_2.json"
const CATALOG_VERSION := 2
const COUNTERPART_FILE := "weapon_counterparts.json"
const COUNTERPART_PATH := "res://data/contracts/" + COUNTERPART_FILE
const DEFAULT_WEAPON := "longsword"
const WEAPONS: Array[String] = ["longsword", "dual_blades", "bow", "staff"]
const DRAW_SIZE := 3
const MIN_PER_RARITY := DRAW_SIZE
const RARITIES: Array[String] = ["common", "rare", "epic"]
const KINDS: Array[String] = ["general", "longsword", "dual_blades", "bow", "staff"]
const BASIC_EFFECTS: Array[String] = [
	"player.attack_damage", "player.attack_anticipation_ticks", "player.attack_recovery_ticks",
	"player.attack_box", "player.crit_chance", "player.attack_move_speed",
]
const MECHANICS := {
	"heavy_slash": {"weapon": "longsword", "group": "", "upgrade": "damage_scale",
		"params": ["damage_scale", "windup_scale"]},
	"blade_wave": {"weapon": "longsword", "group": "", "upgrade": "range_pixels",
		"params": ["range_pixels", "melee_damage_scale"]},
	"guard_barrier": {"weapon": "longsword", "group": "", "upgrade": "barrier_hp",
		"params": ["barrier_hp", "recovery_scale"]},
	"bleeding_slash": {"weapon": "longsword", "group": "", "upgrade": "bleed_damage",
		"params": ["bleed_ticks", "bleed_damage", "first_hit_scale"]},
	"cleave_arc": {"weapon": "longsword", "group": "", "upgrade": "sweep_scale",
		"params": ["sweep_scale", "sweep_radius_pixels", "main_damage_scale"]},
	"execution": {"weapon": "longsword", "group": "", "upgrade": "execute_damage_scale",
		"params": ["execute_threshold_ratio", "execute_damage_scale", "healthy_damage_scale"]},
	"combo_haste": {"weapon": "dual_blades", "group": "", "upgrade": "haste_ratio",
		"params": ["haste_ratio", "miss_recovery_scale"]},
	"backstab": {"weapon": "dual_blades", "group": "", "upgrade": "crit_ratio",
		"params": ["crit_ratio", "front_damage_scale"]},
	"aerial_followup": {"weapon": "dual_blades", "group": "", "upgrade": "air_damage_scale",
		"params": ["air_damage_scale", "ground_damage_scale"]},
	"shadow_leech": {"weapon": "dual_blades", "group": "", "upgrade": "heal_ratio",
		"params": ["heal_ratio", "miss_hp"]},
	"whirl_blades": {"weapon": "dual_blades", "group": "", "upgrade": "sweep_scale",
		"params": ["sweep_scale", "sweep_radius_pixels", "main_damage_scale"]},
	"overdrive": {"weapon": "dual_blades", "group": "", "upgrade": "damage_bonus_scale",
		"params": ["damage_bonus_scale", "heal_ratio", "self_damage"]},
	"rapid_shot": {"weapon": "bow", "group": "", "upgrade": "bonus_damage_scale",
		"params": ["shots_per_bonus", "bonus_damage_scale"]},
	"scatter_shot": {"weapon": "bow", "group": "", "upgrade": "arrow_count",
		"params": ["arrow_count", "spread_degrees", "light_interval_scale"]},
	"heavy_shot": {"weapon": "bow", "group": "", "upgrade": "perfect_damage_scale",
		"params": ["perfect_damage_scale", "charge_rate_scale", "held_move_scale"]},
	"repeat_shot": {"weapon": "bow", "group": "", "upgrade": "repeat_damage_scale",
		"params": ["repeat_count", "repeat_interval_ticks", "repeat_damage_scale", "light_damage_scale"]},
	"sky_shot": {"weapon": "bow", "group": "", "upgrade": "air_damage_scale",
		"params": ["air_damage_scale", "ground_damage_scale"]},
	"bloom_shot": {"weapon": "bow", "group": "", "upgrade": "heal_ratio",
		"params": ["heal_ratio", "move_scale"]},
	"accelerando": {"weapon": "staff", "group": "overheat", "upgrade": "heat_limit_ticks",
		"params": ["min_interval_ticks", "speed_step_ticks", "heat_limit_ticks", "heat_decay_per_tick", "lockout_ticks"]},
	"sweeping_ray": {"weapon": "staff", "group": "", "upgrade": "pulse_damage_scale",
		"params": ["range_pixels", "pulse_interval_ticks", "pulse_damage_scale"]},
	"super_beam": {"weapon": "staff", "group": "charge", "upgrade": "beam_damage_scale",
		"params": ["charge_hp", "range_pixels", "beam_damage_scale", "held_move_scale", "held_jump_height_scale"]},
	"electrodynamics": {"weapon": "staff", "group": "", "upgrade": "chain_radius_pixels",
		"params": ["max_targets", "chain_radius_pixels", "slow_ratio", "slow_ticks", "interval_scale"]},
	"bloodfire": {"weapon": "staff", "group": "", "upgrade": "burn_damage",
		"params": ["zone_ticks", "zone_radius_pixels", "slow_ratio", "burn_damage", "burn_interval_ticks", "extra_damage"]},
	"time_distortion": {"weapon": "staff", "group": "charge", "upgrade": "radius_pixels",
		"params": ["radius_pixels", "half_angle_degrees", "bullet_speed_scale", "charge_ticks", "perfect_start_ratio", "perfect_end_ratio"]},
	"petrification": {"weapon": "staff", "group": "charge", "upgrade": "radius_pixels",
		"params": ["charge_hp", "radius_pixels", "petrify_ticks", "received_slow_duration_scale"]},
	"cold_current": {"weapon": "staff", "group": "", "upgrade": "barrier_ratio",
		"params": ["barrier_ratio", "move_scale"]},
	"ice_lance": {"weapon": "staff", "group": "charge", "upgrade": "snowball_damage_scale",
		"params": ["charge_hp", "window_ticks", "snowball_damage_scale", "permanent_slow_ratio"]},
	"hailstorm": {"weapon": "staff", "group": "", "upgrade": "shielded_damage_scale",
		"params": ["shielded_damage_scale", "unshielded_kill_hp"]},
	"blast_shot": {"weapon": "bow", "group": "", "upgrade": "splash_scale",
		"params": ["splash_scale", "splash_radius_pixels", "splash_max_targets", "charge_damage_scale"]},
	"hunter_mark": {"weapon": "bow", "group": "", "upgrade": "marked_damage_scale",
		"params": ["marked_damage_scale", "mark_ticks", "unmarked_damage_scale"]},
	"frost_nova": {"weapon": "staff", "group": "", "upgrade": "splash_scale",
		"params": ["splash_scale", "splash_radius_pixels", "splash_max_targets", "slow_ratio",
			"slow_ticks", "direct_damage_scale"]},
	"siphon_orb": {"weapon": "staff", "group": "", "upgrade": "heal_ratio",
		"params": ["heal_ratio", "barrier_ratio", "direct_damage_scale"]},
	"first_edge": {"weapon": "longsword", "group": "", "upgrade": "damage_scale", "trigger": "fresh",
		"params": ["damage_scale", "direct_damage_scale"]},
	"ambush": {"weapon": "dual_blades", "group": "", "upgrade": "damage_scale", "trigger": "opener",
		"params": ["damage_scale", "direct_damage_scale"]},
	"long_draw": {"weapon": "bow", "group": "", "upgrade": "damage_scale", "trigger": "far",
		"params": ["damage_scale", "direct_damage_scale"]},
	"iron_oath": {"weapon": "longsword", "group": "", "upgrade": "barrier_ratio", "trigger": "healthy",
		"params": ["barrier_ratio", "direct_damage_scale"]},
	"cross_guard": {"weapon": "dual_blades", "group": "", "upgrade": "barrier_ratio", "trigger": "first",
		"params": ["barrier_ratio", "direct_damage_scale"]},
	"close_guard": {"weapon": "bow", "group": "", "upgrade": "barrier_ratio", "trigger": "near",
		"params": ["barrier_ratio", "direct_damage_scale"]},
	"red_return": {"weapon": "longsword", "group": "", "upgrade": "heal_ratio", "trigger": "wounded",
		"params": ["heal_ratio", "direct_damage_scale"]},
	"second_wind": {"weapon": "dual_blades", "group": "", "upgrade": "heal_ratio", "trigger": "second",
		"params": ["heal_ratio", "direct_damage_scale"]},
	"quick_drain": {"weapon": "bow", "group": "", "upgrade": "heal_ratio", "trigger": "tap",
		"params": ["heal_ratio", "direct_damage_scale"]},
	"bell_strike": {"weapon": "longsword", "group": "", "upgrade": "echo_ratio", "trigger": "shield",
		"params": ["echo_ratio", "direct_damage_scale"]},
	"twin_echo": {"weapon": "dual_blades", "group": "", "upgrade": "echo_ratio", "trigger": "second",
		"params": ["echo_ratio", "direct_damage_scale"]},
	"split_echo": {"weapon": "bow", "group": "", "upgrade": "echo_ratio", "trigger": "hold",
		"params": ["echo_ratio", "direct_damage_scale"]},
	"ankle_cut": {"weapon": "longsword", "group": "", "upgrade": "slow_ratio", "trigger": "injured",
		"params": ["slow_ratio", "direct_damage_scale"]},
	"frost_fang": {"weapon": "dual_blades", "group": "", "upgrade": "slow_ratio", "trigger": "first",
		"params": ["slow_ratio", "direct_damage_scale"]},
	"pin_shot": {"weapon": "bow", "group": "", "upgrade": "slow_ratio", "trigger": "fresh",
		"params": ["slow_ratio", "direct_damage_scale"]},
	"last_stand": {"weapon": "longsword", "group": "", "upgrade": "damage_scale", "trigger": "wounded",
		"params": ["damage_scale", "direct_damage_scale"]},
	"blood_chase": {"weapon": "dual_blades", "group": "", "upgrade": "damage_scale", "trigger": "injured",
		"params": ["damage_scale", "direct_damage_scale"]},
	"finisher": {"weapon": "bow", "group": "", "upgrade": "damage_scale", "trigger": "weakened",
		"params": ["damage_scale", "direct_damage_scale"]},
	"iron_echo": {"weapon": "longsword", "group": "", "upgrade": "echo_ratio", "trigger": "healthy",
		"params": ["echo_ratio", "direct_damage_scale"]},
	"blade_vault": {"weapon": "dual_blades", "group": "", "upgrade": "barrier_ratio", "trigger": "second",
		"params": ["barrier_ratio", "direct_damage_scale"]},
	"mana_shell": {"weapon": "staff", "group": "", "upgrade": "barrier_ratio", "trigger": "tap",
		"params": ["barrier_ratio", "direct_damage_scale"]},
	"ward_break": {"weapon": "longsword", "group": "", "upgrade": "damage_scale", "trigger": "shield",
		"params": ["damage_scale", "direct_damage_scale"]},
	"fatal_dance": {"weapon": "dual_blades", "group": "", "upgrade": "damage_scale", "trigger": "second",
		"params": ["damage_scale", "direct_damage_scale"]},
	"pulse_echo": {"weapon": "staff", "group": "", "upgrade": "echo_ratio", "trigger": "cast",
		"params": ["echo_ratio", "direct_damage_scale"]},
}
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
	"player.crit_damage",
	"player.opening_strike",
	"player.hitstun_ticks",
	"player.low_guard",
	"player.slow_strength",
	"player.knockback_speed",
]
const WEIGHT_TOTAL := 10000
const INITIAL_OFFSET_PERMILLE := -500
const RARITY_WEIGHTS_PERMILLE := {"common": 6000, "rare": 3700, "epic": 300}
const OFFSET_STEP_PERMILLE := 50
const OFFSET_CAP_PERMILLE := 2000


static var _mechanics_by_id := {}
static var _mechanics_by_mark := {}
static var _paired_ids := {}


static func load_catalog(path: String) -> Array:
	var data: Variant = _read_json(path)
	if not data is Dictionary or (data.get("version") != 1 and data.get("version") != CATALOG_VERSION) \
			or not data.get("contracts") is Array:
		push_error("契约目录缺少有效 version 或 contracts 数组：%s" % path)
		return []
	var catalog: Array = data["contracts"]
	if data["version"] == 1:
		for entry: Variant in catalog:
			normalize_contract(entry)
	var errors := validate(catalog)
	for message in errors:
		push_error("%s：%s" % [path, message])
	if not errors.is_empty():
		return []
	if data["version"] == CATALOG_VERSION and load_counterparts(catalog, path.get_base_dir().path_join(COUNTERPART_FILE)).is_empty():
		return []
	return catalog


static func load_counterparts(catalog: Array, path: String = COUNTERPART_PATH) -> Dictionary:
	var data: Variant = _read_json(path)
	if not data is Dictionary or data.get("version") != 1 or not data.get("mappings") is Dictionary:
		push_error("对位表缺少 version=1 或 mappings 对象：%s" % path)
		return {}
	var mappings: Dictionary = data["mappings"]
	var errors := validate_counterparts(catalog, mappings)
	if mappings.is_empty():
		errors.append("对位表为空")
	for message in errors:
		push_error("%s：%s" % [path, message])
	return mappings if errors.is_empty() else {}


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("数据文件不存在：%s" % path)
		return null
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK:
		push_error("%s JSON line %d：%s" % [path, parser.get_error_line(), parser.get_error_message()])
		return null
	return parser.data


static func normalize_mark(mark: Variant) -> void:
	if mark is Dictionary and mark.get("kind") == "sword":
		mark["kind"] = DEFAULT_WEAPON


static func normalize_contract(contract: Variant) -> void:
	if contract is Dictionary:
		normalize_mark(contract.get("mark"))
		normalize_mark(contract.get("negative_mark"))


static func is_weapon(value: Variant) -> bool:
	return value is String and value in WEAPONS


static func is_available(contract: Dictionary, weapon_id: String) -> bool:
	var mark: Variant = contract.get("mark")
	if not mark is Dictionary:
		return false
	var kind: Variant = mark.get("kind")
	return kind == "general" or kind == weapon_id or (kind == "sword" and weapon_id == DEFAULT_WEAPON)


static func _index_mechanics() -> void:
	if not _mechanics_by_id.is_empty():
		return
	var catalog := load_catalog(CATALOG_PATH)
	_paired_ids = load_counterparts(catalog)
	for entry: Dictionary in catalog:
		if entry.has("mechanic_id"):
			_mechanics_by_id[entry.id] = entry
			_mechanics_by_mark[entry.mark.id] = entry
			_mechanics_by_mark[entry.negative_mark.id] = entry


static func mechanic_for_mark(mark: Dictionary) -> Dictionary:
	_index_mechanics()
	var entry: Dictionary = _mechanics_by_mark.get(mark.get("id"), {})
	if entry.is_empty() or "mechanic." + str(entry.mechanic_id) != mark.get("effect"):
		return {}
	return entry


## 同组映射对称且可传递。只要本局可抽到组内来源，过层后就能继承目标。
## 旧局只认冻结目录，不借当前节点或新增对位扩大范围。
static func can_hold_mechanic(mark: Dictionary, opening: Dictionary, floors_cleared: int) -> bool:
	var entry := mechanic_for_mark(mark)
	if entry.is_empty() or mark.get("source_contract_id", entry.id) != entry.id:
		return false
	if in_pool(entry, mark.kind, opening):
		return true
	if floors_cleared < 1 or opening.content_mode != RunContent.CURRENT:
		return false
	for source in _paired_ids[entry.id].values():
		if source != null and RunContent.includes(_mechanics_by_id[source], opening):
			return true
	return false


static func in_pool(contract: Dictionary, weapon_id: String, snapshot: Dictionary) -> bool:
	if not is_available(contract, weapon_id):
		return false
	if snapshot.get("content_mode") == RunContent.LEGACY:
		return contract.id in RunContent.LEGACY_CONTRACTS
	# 旧候选可能没有节点字段。不能用存档自报的节点给锁定机制放行。
	if contract.has("mechanic_id") and snapshot.get("content_mode") == RunContent.CURRENT:
		_index_mechanics()
		var canonical: Dictionary = _mechanics_by_id.get(contract.id, {})
		if canonical.is_empty() or canonical.mechanic_id != contract.mechanic_id:
			return false
		return RunContent.includes(canonical, snapshot)
	return RunContent.includes(contract, snapshot)


static func validate(catalog: Array) -> Array[String]:
	var errors := DataValidator.validate_unique_ids(catalog, "contracts")
	var counts := {}
	var seen_mechanics := {}
	for kind: String in KINDS:
		counts[kind] = {"common": 0, "rare": 0, "epic": 0}
	for index in catalog.size():
		var entry: Variant = catalog[index]
		if not entry is Dictionary:
			continue
		var where := DataValidator.entry_where(entry, "contracts", index)
		var entry_errors := validate_contract(entry, where)
		errors.append_array(entry_errors)
		if not entry_errors.is_empty():
			continue
		if entry.has("mechanic_id"):
			var mechanic: String = entry["mechanic_id"]
			if seen_mechanics.has(mechanic):
				errors.append("%s mechanic_id 重复：%s" % [where, mechanic])
			seen_mechanics[mechanic] = true
		counts[entry["mark"]["kind"]][entry["rarity"]] += 1
	for weapon: String in WEAPONS:
		for rarity in RARITIES:
			var count: int = counts["general"][rarity] + counts[weapon][rarity]
			if count < MIN_PER_RARITY:
				errors.append("武器 %s 稀有度 %s 只有 %d 条，至少需要 %d 条" % [
					weapon, rarity, count, MIN_PER_RARITY,
				])
	return errors


static func validate_contract(entry: Dictionary, where: String) -> Array[String]:
	var errors := DataValidator.validate_required_fields(entry, ["id", "rarity", "mark", "negative_mark"], where)
	if not DataValidator.is_non_empty_string(entry.get("id")):
		errors.append("%s.id 非法" % where)
	if not RunContent.valid_unlock(entry.get("unlock_node", 0)):
		errors.append("%s.unlock_node 非法" % where)
	var rarity: Variant = entry.get("rarity")
	if not rarity is String or rarity not in RARITIES:
		errors.append("%s 的稀有度非法：%s" % [where, rarity])
	var effects: Array[String] = EFFECTS
	if entry.has("mechanic_id"):
		errors.append_array(_validate_mechanic(entry, where))
		effects = ["mechanic." + str(entry["mechanic_id"])]
	else:
		for key in ["params", "enhanced", "exclusive_group"]:
			if entry.has(key):
				errors.append("%s.%s 需要 mechanic_id" % [where, key])
	errors.append_array(DataValidator.validate_mark_pair(
		entry.get("mark"), entry.get("negative_mark"), where, KINDS, effects
	))
	errors.append_array(DataValidator.validate_no_floor_multipliers(entry, where))
	return errors


static func _validate_mechanic(entry: Dictionary, where: String) -> Array[String]:
	var mechanic: Variant = entry["mechanic_id"]
	if not mechanic is String or not MECHANICS.has(mechanic):
		return ["%s.mechanic_id 未注册" % where]
	var definition: Dictionary = MECHANICS[mechanic]
	var errors: Array[String] = []
	if entry.get("rarity") not in ["rare", "epic"]:
		errors.append("%s 的机制稀有度非法" % where)
	var group: Variant = entry.get("exclusive_group")
	if (definition["group"].is_empty() and entry.has("exclusive_group")) \
			or (not definition["group"].is_empty() and group != definition["group"]):
		errors.append("%s.exclusive_group 非法" % where)
	for key in ["mark", "negative_mark"]:
		var mark: Variant = entry.get(key)
		var amount := 0.5 if key == "mark" else -0.5
		if not mark is Dictionary or mark.get("kind") != definition["weapon"] \
				or mark.get("amount") != amount or not DataValidator.is_non_empty_string(mark.get("description")):
			errors.append("%s.%s 机制印记非法" % [where, key])
	var params: Variant = entry.get("params")
	var fields: Array = definition["params"]
	if not params is Dictionary or params.size() != fields.size() \
			or not fields.all(func(key: String) -> bool: return DataValidator.is_mechanic_parameter(key, params.get(key))):
		errors.append("%s.params 非法" % where)
		return errors
	if mechanic == "time_distortion" and params["perfect_start_ratio"] >= params["perfect_end_ratio"]:
		errors.append("%s.params 完美窗口非法" % where)
	var enhanced: Variant = entry.get("enhanced")
	var upgrade: String = definition["upgrade"]
	if not enhanced is Dictionary or enhanced.size() != 1 \
			or not DataValidator.is_mechanic_parameter(upgrade, enhanced.get(upgrade)) \
			or enhanced[upgrade] <= params[upgrade]:
		errors.append("%s.enhanced 强化覆写非法" % where)
	return errors


## 对位以整份契约为单位，正负栏分别继承。每一行显式列其余三把武器，null 表示盈余。
## catalog 传入已通过 validate 的目录。
static func validate_counterparts(catalog: Array, mappings: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var by_id := {}
	var basic_slots := {}
	for entry: Dictionary in catalog:
		var weapon: String = entry["mark"]["kind"]
		if weapon == "general":
			continue
		by_id[entry["id"]] = entry
		if not entry.has("mechanic_id"):
			var slot := [weapon, entry["mark"]["effect"], entry["rarity"]]
			if not slot[1] in BASIC_EFFECTS or basic_slots.has(slot):
				errors.append("%s 基础对位槽冲突" % entry["id"])
			basic_slots[slot] = entry["id"]
	for weapon: String in WEAPONS:
		for effect: String in BASIC_EFFECTS:
			for rarity: String in RARITIES:
				if not basic_slots.has([weapon, effect, rarity]):
					errors.append("缺少基础对位：%s / %s / %s" % [weapon, effect, rarity])
	for id: Variant in mappings:
		if not by_id.has(id):
			errors.append("%s 对位来源不存在或为通用契约" % id)
	var slot_sources := {}
	for id: String in by_id:
		var entry: Dictionary = by_id[id]
		var weapon: String = entry["mark"]["kind"]
		var targets: Variant = mappings.get(id)
		if not targets is Dictionary or targets.size() != WEAPONS.size() - 1 or targets.has(weapon):
			errors.append("%s 对位行必须正好列出其余三把武器" % id)
			continue
		for target_weapon: String in WEAPONS:
			if target_weapon == weapon:
				continue
			if not targets.has(target_weapon):
				errors.append("%s 缺少武器 %s 的对位字段" % [id, target_weapon])
				continue
			var target_id: Variant = targets[target_weapon]
			if target_id == null and entry.has("mechanic_id"):
				continue
			if not target_id is String or not by_id.has(target_id):
				errors.append("%s 对位目标不存在：%s" % [id, target_id])
				continue
			var target: Dictionary = by_id[target_id]
			if target["mark"]["kind"] != target_weapon or not _compatible_counterparts(entry, target):
				errors.append("%s 与 %s 对位归属、档位或极性不一致" % [id, target_id])
				continue
			var reverse: Variant = mappings.get(target_id)
			if not reverse is Dictionary or reverse.get(weapon) != id:
				errors.append("%s -> %s 对位不对称" % [id, target_id])
				continue
			for third: String in WEAPONS:
				if third != weapon and third != target_weapon and reverse.get(third) != targets.get(third):
					errors.append("%s -> %s 在 %s 的对位有歧义" % [id, target_id, third])
			if target.has("exclusive_group"):
				var slot := [weapon, target_weapon, target["exclusive_group"]]
				var token: String = entry.get("exclusive_group", id)
				if slot_sources.has(slot) and slot_sources[slot] != token:
					errors.append("%s -> %s 的互斥槽冲突" % [id, target_id])
				slot_sources[slot] = token
	return errors


static func _compatible_counterparts(entry: Dictionary, target: Dictionary) -> bool:
	if entry["rarity"] != target["rarity"] or entry.has("mechanic_id") != target.has("mechanic_id"):
		return false
	var negative: Variant = entry["negative_mark"]
	var target_negative: Variant = target["negative_mark"]
	if (negative == null) != (target_negative == null):
		return false
	if signf(entry["mark"]["amount"]) != signf(target["mark"]["amount"]):
		return false
	if negative != null and signf(negative["amount"]) != signf(target_negative["amount"]):
		return false
	return entry.has("mechanic_id") or entry["mark"]["effect"] == target["mark"]["effect"] \
		and (negative == null or negative["effect"] == target_negative["effect"])


## 数值印记在来源组内按幅度升档。旧快照无来源时按同 kind、同 id 查找。
static func next_mark_contract(catalog: Array, mark: Dictionary) -> Dictionary:
	var mark_id: Variant = mark.get("id")
	var kind: Variant = mark.get("kind")
	var source := str(mark.get("source_contract_id", ""))
	var family := tier_family(source)
	var minimum := absf(float(mark.get("amount", 0.0))) + 0.0001
	var best_amount := INF
	var best: Dictionary = {}
	for contract: Dictionary in catalog:
		var candidate: Dictionary = contract["mark"]
		if candidate["id"] != mark_id or candidate["kind"] != kind:
			continue
		if contract.has("mechanic_id"):
			if contract["id"] == source and not mark.get("enhanced", false):
				var upgraded := contract.duplicate(true)
				upgraded["params"].merge(contract["enhanced"], true)
				upgraded["mark"]["amount"] = 1.0
				upgraded["mark"]["description"] = candidate.get("enhanced_description", "强化 " + candidate["description"])
				return upgraded
			continue
		if not source.is_empty() and tier_family(contract["id"]) != family:
			continue
		var amount := absf(float(candidate["amount"]))
		if amount > minimum and amount < best_amount:
			best = contract
			best_amount = amount
	return best


static func tier_family(contract_id: String) -> String:
	for rarity: String in RARITIES:
		if contract_id.ends_with("_" + rarity):
			return contract_id.trim_suffix("_" + rarity)
	return contract_id


## 每个选项先按偏移权重独立掷稀有度，再从该档尚未抽中的契约里等概率取一份。
static func draw(
	catalog: Array, offset_permille: int, rng: RandomNumberGenerator, weapon_id: String = DEFAULT_WEAPON,
	snapshot: Dictionary = {},
) -> Array:
	if not is_weapon(weapon_id):
		return []
	var table := weights(offset_permille)
	var pools := {}
	for rarity in RARITIES:
		pools[rarity] = []
	for contract: Dictionary in catalog:
		if in_pool(contract, weapon_id, snapshot):
			pools[contract["rarity"]].append(contract)
	for pool: Array in pools.values():
		if pool.size() < DRAW_SIZE:
			return []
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
